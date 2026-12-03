package com.supermemo.ui.extras

import com.supermemo.data.FileWrite
import com.supermemo.data.TwoPhaseCommit
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  样式表编辑器（uStylesheetEditor 15h）的纯逻辑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 落盘位置（与 `uStylesheetEditor.pas` 完全一致，不是另起炉灶）：
 *   · CSS 文本 → `<集合>\styles\<名字>.css`
 *   · 当前样式 → `collection.ini` 的 `[Stylesheet]` 段
 *       `Current=<名字>` + `<名字>.File` / `.FontSize` / `.FontColor` /
 *       `.BgColor` / `.FontName`
 *   · 没有打开集合时落到本应用目录 `<settings>\styles\`（Pascal 的
 *     `ExtractFilePath(ParamStr(0)) + styles` 等价物）。
 *
 * 原版还从 `registry\Style.*` 族读成员名；本机 EXT 集合里该族是 0 字节空族，
 * 所以这里只扫 `styles\*.css`，并保留 .lfm 里那 12 个默认样式名作为候选
 * （`uStylesheetEditor.lfm` 的 ComboBox1.Items.Strings）。
 *
 * [CssStyle.buildCss] 的输出格式逐行照 Pascal 的 `BuildCss`；
 * [CssStyle.parse] 也照 `LoadStyleFromFile` 的「逐行 key: value、后出现的覆盖」
 * 口径 —— 它不假装是完整的 CSS 解析器。
 */
data class CssStyle(
    val fontName: String = "Tahoma",
    val fontSizePx: Int = 12,
    /** Delphi TColor int（低字节红） */
    val fontColor: Int = TColorUtil.BLACK,
    val backgroundColor: Int = TColorUtil.WHITE
) {
    fun normalized(): CssStyle = copy(
        fontName = if (fontName.isBlank()) "Tahoma" else fontName.trim(),
        fontSizePx = fontSizePx.coerceIn(6, 96)
    )

    /** Pascal `BuildCss` 的逐行等价输出。 */
    fun buildCss(): String {
        val s = normalized()
        return buildString {
            append("/* SuperMemo 19 stylesheet written by the rebuilt StylesheetEditor */\n")
            append("body {\n")
            append("  background-color: ").append(s.backgroundColor).append(";\n")
            append("  color: ").append(s.fontColor).append(";\n")
            append("  font-family: \"").append(s.fontName).append("\";\n")
            append("  font-size: ").append(s.fontSizePx).append("px;\n")
            append("}\n")
            append("\n")
            append(".question, .text {\n")
            append("  color: ").append(s.fontColor).append(";\n")
            append("  font-family: \"").append(s.fontName).append("\";\n")
            append("  font-size: ").append(s.fontSizePx).append("px;\n")
            append("}\n")
        }
    }

    /** 供 UI 预览用的 CSS 描述（与 buildCss 相同）。 */
    fun previewText(): String = buildCss()

    companion object {
        /**
         * 解析 CSS 文本：按 `;` 切成声明，找每条里的 `key: value`，去掉 `;` 和引号，
         * 后出现的覆盖前面的。认得的键：font-family / font-size / color / background-color。
         *
         * 比 Pascal 的逐行实现稍宽一点：支持 `body { color: 1; }` 这种一行多声明
         * 的写法（UI 里允许手改 CSS），但语义仍是「后出现的覆盖」，不假装是完整解析器。
         */
        fun parse(css: String, fallback: CssStyle = CssStyle()): CssStyle {
            var s = fallback
            for (raw in css.lineSequence()) {
                val line = raw.trim()
                if (line.isEmpty() || line.startsWith("/*") || line.startsWith("*") ||
                    line.startsWith("//") || line == "{" || line == "}"
                ) {
                    continue
                }
                for (segment in line.split(';')) {
                    val p = segment.indexOf(':')
                    if (p <= 0) continue
                    var key = segment.substring(0, p).trim().lowercase()
                    // "body { color" -> "color"；避免把选择器当成属性名
                    key = key.substringAfterLast('{').trim()
                    if (key.startsWith(".") || key.startsWith("[") || key.contains('{')) continue
                    val valueText = segment.substring(p + 1).trim()
                    val value = valueText.replace("\"", "").replace("'", "").trim()
                    when (key) {
                        "font-family" -> if (value.isNotEmpty()) s = s.copy(fontName = value)
                        "font-size" -> value.removeSuffix("px").trim().toIntOrNull()?.let {
                            s = s.copy(fontSizePx = it)
                        }
                        "color" -> value.toIntOrNull()?.let { s = s.copy(fontColor = it) }
                        "background-color" -> value.toIntOrNull()?.let { s = s.copy(backgroundColor = it) }
                        else -> Unit
                    }
                }
            }
            return s.normalized()
        }
    }
}

data class StyleEntry(val name: String, val file: File, val exists: Boolean)

class StylesheetStore(
    val collectionRoot: File?,
    val prefs: ExtrasPrefs? = null,
    /** 没有集合时的样式目录（默认 `%APPDATA%\SuperMemoKotlin`）。 */
    val settingsDir: File = com.supermemo.engine.DefaultSettingsStore.defaultDir()
) {
    val styleDir: File =
        if (collectionRoot != null && collectionRoot.isDirectory) File(collectionRoot, "styles")
        else File(settingsDir, "styles")

    private val iniFile: File? =
        if (collectionRoot != null && collectionRoot.isDirectory) {
            File(collectionRoot, "collection.ini")
        } else null

    /** 候选样式名：磁盘上的 *.css + .lfm 里的 12 个默认名 + 当前名。 */
    fun listStyles(): List<StyleEntry> {
        val names = LinkedHashSet<String>()
        names += DEFAULT_NAMES
        names += currentName()
        val dir = styleDir
        if (dir.isDirectory) {
            (dir.listFiles() ?: emptyArray())
                .filter { it.isFile && it.extension.equals("css", ignoreCase = true) }
                .sortedBy { it.name.lowercase() }
                .forEach { names += it.nameWithoutExtension }
        }
        return names.map { StyleEntry(it, fileOf(it), fileOf(it).isFile) }
    }

    fun fileOf(name: String): File = File(styleDir, sanitize(name) + ".css")

    fun exists(name: String): Boolean = fileOf(name).isFile

    fun cssText(name: String): String? {
        val f = fileOf(name)
        return if (f.isFile) runCatching { f.readText(Charsets.UTF_8) }.getOrNull() else null
    }

    /** 读样式；文件不存在返回 null（UI 显示「尚未创建」）。 */
    fun load(name: String): CssStyle? = cssText(name)?.let { CssStyle.parse(it) }

    /** 写 CSS 文件 + 把当前样式名记到 collection.ini / 本应用设置。 */
    fun save(name: String, style: CssStyle): StyleSaveResult {
        val n = sanitize(name)
        if (n.isBlank()) return StyleSaveResult(false, "样式名不能为空", null)
        val file = fileOf(n)
        runCatching { file.parentFile?.mkdirs() }
        val css = style.buildCss()
        val ok = commitFile(file, css.toByteArray(Charsets.UTF_8))
        if (!ok) return StyleSaveResult(false, "写不进 $file", file)
        val iniOk = writeCollectionIni(n, style, file)
        rememberCurrent(n)
        val msg = buildString {
            append("已写入 ").append(file).append("（").append(css.toByteArray(Charsets.UTF_8).size)
            append(" 字节）")
            if (iniFile != null && !iniOk) append("；但 collection.ini 写失败")
        }
        return StyleSaveResult(true, msg, file)
    }

    /** 删除；只删 CSS 文件，并把当前指针改成 default。 */
    fun delete(name: String): Boolean {
        val f = fileOf(name)
        if (!f.isFile) return false
        val ok = runCatching { f.delete() }.getOrDefault(false)
        if (ok && currentName().equals(sanitize(name), ignoreCase = true)) {
            val ini = iniFile
            if (ini != null) {
                val data = runCatching { if (ini.isFile) ini.readBytes() else ByteArray(0) }
                    .getOrDefault(ByteArray(0))
                val next = IniText.deleteKey(data, SECTION, "Current")
                if (next.isNotEmpty()) commitFile(ini, next)
            }
            prefs?.let {
                runCatching {
                    it.put("stylesheet.current", DEFAULT_NAME)
                    it.save()
                }
            }
        }
        return ok
    }

    fun currentName(): String {
        val ini = iniFile
        if (ini != null && ini.isFile) {
            val data = runCatching { ini.readBytes() }.getOrNull()
            if (data != null) {
                val v = IniText.readString(data, SECTION, "Current", "")
                if (v.isNotBlank()) return sanitize(v)
            }
        }
        return prefs?.getString("stylesheet.current", DEFAULT_NAME) ?: DEFAULT_NAME
    }

    private fun rememberCurrent(name: String) {
        prefs?.let {
            runCatching {
                it.put("stylesheet.current", name)
                it.save()
            }
        }
    }

    private fun writeCollectionIni(name: String, style: CssStyle, file: File): Boolean {
        val ini = iniFile ?: return true
        var data = runCatching { if (ini.isFile) ini.readBytes() else ByteArray(0) }
            .getOrDefault(ByteArray(0))
        data = IniText.writeString(data, SECTION, "Current", name)
        data = IniText.writeString(data, SECTION, "$name.File", file.path)
        data = IniText.writeString(data, SECTION, "$name.FontSize", style.fontSizePx.toString())
        data = IniText.writeString(data, SECTION, "$name.FontColor", style.fontColor.toString())
        data = IniText.writeString(data, SECTION, "$name.BgColor", style.backgroundColor.toString())
        data = IniText.writeString(data, SECTION, "$name.FontName", style.fontName)
        return runCatching {
            TwoPhaseCommit.commit(listOf(FileWrite(ini, data))).ok
        }.getOrDefault(false)
    }

    private fun sanitize(raw: String): String =
        raw.trim().replace(Regex("""[\\/:*?"<>|]"""), "_").take(80)

    companion object {
        const val SECTION = "Stylesheet"
        const val DEFAULT_NAME = "default"

        /** `uStylesheetEditor.lfm` ComboBox1.Items.Strings（原文）。 */
        val DEFAULT_NAMES = listOf(
            "Cloze", "Clozed", "Extract", "Headers", "Highlight", "Ignore",
            "Reference", "RefText", "SearchHighlight", "SearchHighlight1",
            "Text", "TableLabel"
        )
    }
}

data class StyleSaveResult(val ok: Boolean, val message: String, val file: File?)

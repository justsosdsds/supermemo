package com.supermemo.ui.extras

import com.supermemo.data.FileWrite
import com.supermemo.data.TwoPhaseCommit
import com.supermemo.engine.DefaultSettingsStore
import java.io.File
import java.nio.charset.Charset
import java.util.Properties

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  R 模块（最后 10 个窗体）的公共小工具
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 1. [ExtrasPrefs] —— 这些窗体的**本应用**参数（Mercy 默认值、计划参数、
 *    热区颜色、拼写用户词典路径等）。原版把这类参数写在
 *    `sm19settings.ini` 的各个段（[Mercy]/[PlanParams]/[HitEditor]）里；
 *    本工程不接管原版安装目录，统一落在
 *    `%APPDATA%\SuperMemoKotlin\extras.properties`（UTF-8 properties，
 *    tmp → rename 原子替换）。**只存本应用自己的设置，不写集合、不写原版目录。**
 *
 * 2. [IniText] —— 字节保真的 INI 字符串键读写。给 `collection.ini` 的
 *    `[Stylesheet] Current=<名字>` 用：只替换/追加目标键，其余行、注释、
 *    换行风格原样保留；编码与 `CollectionIniFormat` 相同（ISO-8859-1 1:1）。
 *    （`CollectionIniFormat` 只有 `writeInt`，样式名是字符串，所以补这一个。）
 */
class ExtrasPrefs(val file: File = defaultFile()) {

    private val props = Properties()

    init {
        if (file.isFile) {
            runCatching { file.reader(Charsets.UTF_8).use { props.load(it) } }
        }
    }

    fun getString(key: String, def: String = ""): String =
        props.getProperty(key)?.trim()?.takeIf { it.isNotEmpty() } ?: def

    fun getInt(key: String, def: Int): Int =
        props.getProperty(key)?.trim()?.toIntOrNull() ?: def

    fun getBool(key: String, def: Boolean): Boolean =
        when (props.getProperty(key)?.trim()?.lowercase()) {
            "true", "1", "yes", "on" -> true
            "false", "0", "no", "off" -> false
            else -> def
        }

    fun put(key: String, value: String) {
        props.setProperty(key, value)
    }

    fun put(key: String, value: Int) = put(key, value.toString())

    fun put(key: String, value: Boolean) = put(key, value.toString())

    /** 原子保存；失败抛 [IllegalStateException]（UI 层 runCatching 显示错误）。 */
    fun save() {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, "${file.name}.tmp")
        try {
            tmp.outputStream().writer(Charsets.UTF_8).use { w ->
                props.store(w, "SuperMemo Kotlin extras (R module)")
            }
            val result = TwoPhaseCommit.commit(listOf(FileWrite(file, tmp.readBytes())))
            if (!result.ok) throw IllegalStateException(result.error)
        } finally {
            runCatching { if (tmp.isFile) tmp.delete() }
        }
    }

    fun keys(): Set<String> = props.stringPropertyNames()

    companion object {
        const val FILE_NAME = "extras.properties"

        fun defaultFile(): File = File(DefaultSettingsStore.defaultDir(), FILE_NAME)
    }
}

/**
 * `collection.ini` 的字节保真字符串键读写（只做 `section` + `key` 的最小操作）。
 *
 * ⚠ 与 `CollectionIniFormat` 同一编码口径：ISO-8859-1 逐字节 1:1。
 * 只用于我们自己引入的 `[Stylesheet]` 段（原版这一段的键名没有实测证据，
 * 见 uStylesheetEditor.pas 头部说明）。
 */
object IniText {

    private val LATIN1: Charset = Charsets.ISO_8859_1

    fun decode(data: ByteArray): String = String(data, LATIN1)

    fun encode(text: String): ByteArray = text.toByteArray(LATIN1)

    /** 读字符串键（section/key 大小写不敏感）；找不到返回 [default]。 */
    fun readString(data: ByteArray, section: String, key: String, default: String = ""): String {
        if (data.isEmpty()) return default
        val text = decode(data)
        var inSection = false
        for (raw in splitLines(text)) {
            val line = raw.first
            val t = line.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                inSection = t.substring(1, t.length - 1).trim().equals(section, ignoreCase = true)
                continue
            }
            if (!inSection || t.isEmpty() || t.startsWith(";")) continue
            val eq = line.indexOf('=')
            if (eq < 0) continue
            if (!line.substring(0, eq).trim().equals(key, ignoreCase = true)) continue
            return line.substring(eq + 1).trim()
        }
        return default
    }

    /**
     * 写字符串键：section 不存在就追加；键不存在就插在该 section 最后一个
     * 非空行之后；其余字节不动。换行风格沿用文件里第一个出现的换行。
     */
    fun writeString(data: ByteArray, section: String, key: String, value: String): ByteArray {
        val text = if (data.isEmpty()) "" else decode(data)
        val eol = when {
            text.contains("\r\n") -> "\r\n"
            text.contains("\n") -> "\n"
            text.contains("\r") -> "\r"
            else -> "\r\n"
        }
        val lines = splitLines(text).toMutableList()

        var sectionHeader = -1
        var sectionEnd = lines.size
        var cur = ""
        for (i in lines.indices) {
            val t = lines[i].first.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                if (cur.equals(section, ignoreCase = true) && sectionHeader >= 0) {
                    sectionEnd = i
                    break
                }
                cur = t.substring(1, t.length - 1).trim()
                if (cur.equals(section, ignoreCase = true)) sectionHeader = i
            }
        }

        if (sectionHeader < 0) {
            if (lines.isNotEmpty() && lines.last().first.isNotEmpty()) lines.add("" to eol)
            lines.add("[$section]" to eol)
            lines.add("$key=$value" to eol)
        } else {
            var keyLine = -1
            for (i in sectionHeader + 1 until sectionEnd) {
                val content = lines[i].first
                val t = content.trim()
                if (t.isEmpty() || t.startsWith(";")) continue
                val eq = content.indexOf('=')
                if (eq < 0) continue
                if (content.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                    keyLine = i
                    break
                }
            }
            if (keyLine >= 0) {
                lines[keyLine] = "$key=$value" to lines[keyLine].second
            } else {
                var insertAt = sectionHeader + 1
                var i = sectionHeader + 1
                while (i < sectionEnd) {
                    if (lines[i].first.trim().isNotEmpty()) insertAt = i + 1
                    i++
                }
                lines.add(insertAt, "$key=$value" to eol)
            }
        }

        val sb = StringBuilder()
        for ((content, ending) in lines) {
            sb.append(content).append(ending)
        }
        return encode(sb.toString())
    }

    /** 删除某个键（不存在则原样返回）。 */
    fun deleteKey(data: ByteArray, section: String, key: String): ByteArray {
        if (data.isEmpty()) return data
        val text = decode(data)
        val lines = splitLines(text)
        var inSection = false
        val keep = ArrayList<Pair<String, String>>(lines.size)
        for (line in lines) {
            val t = line.first.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                inSection = t.substring(1, t.length - 1).trim().equals(section, ignoreCase = true)
                keep += line
                continue
            }
            if (inSection && t.isNotEmpty() && !t.startsWith(";")) {
                val eq = line.first.indexOf('=')
                if (eq >= 0 && line.first.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                    continue
                }
            }
            keep += line
        }
        val sb = StringBuilder()
        for ((content, ending) in keep) sb.append(content).append(ending)
        return encode(sb.toString())
    }

    /** (内容, 行尾) 列表；最后一段没有行尾时用 ""。 */
    private fun splitLines(text: String): List<Pair<String, String>> {
        val out = ArrayList<Pair<String, String>>()
        var start = 0
        var i = 0
        while (i < text.length) {
            if (text[i] == '\r' || text[i] == '\n') {
                val end = i
                var eol = text.substring(i, i + 1)
                if (text[i] == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
                    eol = "\r\n"
                    i++
                }
                out.add(text.substring(start, end) to eol)
                start = i + 1
            }
            i++
        }
        if (start < text.length) out.add(text.substring(start) to "")
        return out
    }
}

/** 原子写一个文件（两阶段提交）；给样式表 / 任务清单这类单文件写回用。 */
fun commitFile(target: File, data: ByteArray): Boolean =
    runCatching {
        TwoPhaseCommit.commit(listOf(FileWrite(target, data))).ok
    }.getOrDefault(false)

/**
 * Delphi `TColor` ⇄ 常见颜色表示。
 *
 * Delphi 的 `TColor` 是 **0x00BBGGRR**（低字节是红）。样式表 / 热区颜色都用
 * 这个整数落盘（与原版 ini 里存 Integer(TColor) 一致），UI 再转 Compose 的 ARGB。
 */
object TColorUtil {
    const val RED = 0x0000FF          // clRed
    const val GREEN = 0x008000        // clGreen
    const val BLUE = 0xFF0000         // clBlue
    const val WHITE = 0xFFFFFF        // clWhite
    const val BLACK = 0x000000        // clBlack
    const val WINDOW = 0xF0F0F0       // clWindow 近似（Delphi 主题色因系统而异）

    fun red(c: Int): Int = c and 0xFF
    fun green(c: Int): Int = (c ushr 8) and 0xFF
    fun blue(c: Int): Int = (c ushr 16) and 0xFF

    fun fromRgb(r: Int, g: Int, b: Int): Int =
        (r.coerceIn(0, 255)) or (g.coerceIn(0, 255) shl 8) or (b.coerceIn(0, 255) shl 16)

    /** Compose `Color(0xAARRGGBB)` 用的 Long。 */
    fun toArgb(c: Int): Long =
        0xFF000000L or (red(c).toLong() shl 16) or (green(c).toLong() shl 8) or blue(c).toLong()

    fun toHex(c: Int): String =
        String.format(java.util.Locale.ROOT, "#%02X%02X%02X", red(c), green(c), blue(c))

    /** 解析 `#RRGGBB` / `RRGGBB` / 十进制 TColor；失败返回 null。 */
    fun parse(text: String): Int? {
        val t = text.trim()
        if (t.isEmpty()) return null
        if (t.startsWith("#")) {
            val hex = t.substring(1)
            if (hex.length == 6) {
                val v = hex.toIntOrNull(16) ?: return null
                return fromRgb((v ushr 16) and 0xFF, (v ushr 8) and 0xFF, v and 0xFF)
            }
            return null
        }
        return t.toIntOrNull()
    }
}

package com.supermemo.engine

import com.supermemo.core.AppSettings
import com.supermemo.core.SettingsStore
import com.supermemo.data.FileWrite
import com.supermemo.data.TwoPhaseCommit
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Properties

/**
 * ═══════════════════════════════════════════════════════════════
 *  `SettingsStore` 的实现 —— 应用设置 + `collection.ini` 桥
 * ═══════════════════════════════════════════════════════════════
 *
 * ── 两层存储，职责分开 ────────────────────────────────────────────────
 *  1. **本应用设置**（[save] / [load]）
 *     `%APPDATA%\SuperMemoKotlin\settings.properties`（UTF-8 properties）。
 *     和 `ui/AppController.kt` 的 `UiSettings` 一样是「用户级、只属于本机」的设置，
 *     不依赖任何集合；集合没打开时也能读能写。
 *     写入走 `settings.properties.tmp → rename`，半路失败不会留下半个文件。
 *
 *  2. **集合里的设置**（[writeToCollection] / [readFromCollection]）
 *     只动 `collection.ini` 里**语义已经实测**的键，复用阶段 2 的
 *     [CollectionIni]（ANSI/Latin-1 字节保真：只替换 `=` 后面的值，
 *     键名大小写、行序、注释、换行风格一个字节都不动）。
 *
 * ── 哪些 `collection.ini` 键是「确定」的（证据）───────────────────────
 * | AppSettings 字段            | ini 键                          | 证据 |
 * |-----------------------------|---------------------------------|------|
 * | defaultForgettingIndex      | `[Learning] Forgetting index`   | `uOptions.pas` OPT_MAP: Ctrl FI → okInt |
 * | autoPostponeEnabled         | `[Learning] Auto-postpone`      | `smpriority.pas`：`ReadInteger(...) <> 0` 当开关 |
 * | autoSortQueue               | `[Learning] Auto-sort`          | `smpriority.pas` 注释：`Auto-sort=1` 是开关 |
 *
 * ⚠ **故意不写**的键（语义没把握 / 参数根本不在 collection.ini）：
 *   · `newItemAF` / `topicAFAnchor` —— 学习算法常量，原版 ini 无对应键；
 *   · Auto-postpone 的 delay%/min/max —— 原版参数在 `postpone.ini`，不在 collection.ini；
 *   · theme / uiFont / language / 阅读器参数 / 备份参数 —— 本应用自己的设置，
 *     原版 ini 里没有一一对应的稳定键。
 *   宁可少写，不要写错：写错一个键会直接改坏用户集合。
 *
 * ── 线程 ──────────────────────────────────────────────────────────────
 * 进程内单线程使用（UI 线程）；[save] 内部加锁，避免两个线程同时写坏文件。
 */
class DefaultSettingsStore(
    /** 设置目录；默认 `%APPDATA%\SuperMemoKotlin`（见 [defaultDir]）。测试可传临时目录。 */
    val baseDir: File = defaultDir()
) : SettingsStore {

    /** 设置文件本体。 */
    val file: File = File(baseDir, FILE_NAME)

    private val lock = Any()

    // ══════════════════════════════════════════════════════════════
    //  应用设置：load / save
    // ══════════════════════════════════════════════════════════════

    /** 读应用设置；文件不存在 / 损坏 / 单键解析失败时用默认值（**绝不抛异常**）。 */
    override fun load(): AppSettings {
        val defaults = AppSettings()
        if (!file.isFile) return defaults
        val p = Properties()
        val ok = runCatching {
            file.reader(Charsets.UTF_8).use { p.load(it) }
        }.isSuccess
        if (!ok) return defaults

        fun str(key: String): String? = p.getProperty(key)?.trim()?.takeIf { it.isNotEmpty() }
        fun int(key: String, def: Int): Int = str(key)?.toIntOrNull() ?: def
        fun double(key: String, def: Double): Double =
            str(key)?.toDoubleOrNull()?.takeIf { it.isFinite() } ?: def
        fun float(key: String, def: Float): Float =
            str(key)?.toFloatOrNull()?.takeIf { it.isFinite() } ?: def
        fun bool(key: String, def: Boolean): Boolean =
            when (str(key)?.lowercase()) {
                "true", "1", "yes", "on" -> true
                "false", "0", "no", "off" -> false
                else -> def
            }

        return AppSettings(
            defaultForgettingIndex = int(KEY_FI, defaults.defaultForgettingIndex).coerceIn(0, 100),
            newItemAF = double(KEY_NEW_AF, defaults.newItemAF).coerceIn(1.0, 20.0),
            topicAFAnchor = double(KEY_TOPIC_AF, defaults.topicAFAnchor).coerceIn(0.1, 10.0),
            autoPostponeEnabled = bool(KEY_AUTO_POSTPONE, defaults.autoPostponeEnabled),
            autoPostponeDelayPercent = int(KEY_AP_DELAY, defaults.autoPostponeDelayPercent).coerceIn(0, 500),
            autoPostponeMinInterval = int(KEY_AP_MIN, defaults.autoPostponeMinInterval).coerceAtLeast(1),
            autoPostponeMaxInterval = int(KEY_AP_MAX, defaults.autoPostponeMaxInterval).coerceAtLeast(1),
            autoSortQueue = bool(KEY_AUTO_SORT, defaults.autoSortQueue),
            learnTopicAndItemMixed = bool(KEY_MIXED, defaults.learnTopicAndItemMixed),
            readerFontSizePx = int(KEY_READER_SIZE, defaults.readerFontSizePx).coerceIn(8, 48),
            readerLineHeight = float(KEY_READER_LH, defaults.readerLineHeight).coerceIn(1.0f, 3.0f),
            readerMaxWidthPx = int(KEY_READER_WIDTH, defaults.readerMaxWidthPx).coerceIn(300, 4000),
            theme = normaliseTheme(str(KEY_THEME) ?: defaults.theme),
            uiFont = str(KEY_UI_FONT) ?: defaults.uiFont,
            uiFontScale = float(KEY_UI_SCALE, defaults.uiFontScale).coerceIn(0.5f, 3.0f),
            language = str(KEY_LANGUAGE) ?: defaults.language,
            backupOnExit = bool(KEY_BACKUP_ON_EXIT, defaults.backupOnExit),
            backupKeepCount = int(KEY_BACKUP_KEEP, defaults.backupKeepCount).coerceIn(1, 1000),
            verifyOnOpen = bool(KEY_VERIFY_ON_OPEN, defaults.verifyOnOpen)
        )
    }

    /**
     * 写应用设置。先写 `settings.properties.tmp` 再原子替换；
     * 失败抛 [IllegalStateException]（UI 层用 runCatching 显示错误，不假装成功）。
     */
    override fun save(s: AppSettings) {
        synchronized(lock) {
            baseDir.mkdirs()
            val props = Properties()
            props.setProperty(KEY_FI, s.defaultForgettingIndex.toString())
            props.setProperty(KEY_NEW_AF, s.newItemAF.toString())
            props.setProperty(KEY_TOPIC_AF, s.topicAFAnchor.toString())
            props.setProperty(KEY_AUTO_POSTPONE, s.autoPostponeEnabled.toString())
            props.setProperty(KEY_AP_DELAY, s.autoPostponeDelayPercent.toString())
            props.setProperty(KEY_AP_MIN, s.autoPostponeMinInterval.toString())
            props.setProperty(KEY_AP_MAX, s.autoPostponeMaxInterval.toString())
            props.setProperty(KEY_AUTO_SORT, s.autoSortQueue.toString())
            props.setProperty(KEY_MIXED, s.learnTopicAndItemMixed.toString())
            props.setProperty(KEY_READER_SIZE, s.readerFontSizePx.toString())
            props.setProperty(KEY_READER_LH, s.readerLineHeight.toString())
            props.setProperty(KEY_READER_WIDTH, s.readerMaxWidthPx.toString())
            props.setProperty(KEY_THEME, s.theme)
            props.setProperty(KEY_UI_FONT, s.uiFont)
            props.setProperty(KEY_UI_SCALE, s.uiFontScale.toString())
            props.setProperty(KEY_LANGUAGE, s.language)
            props.setProperty(KEY_BACKUP_ON_EXIT, s.backupOnExit.toString())
            props.setProperty(KEY_BACKUP_KEEP, s.backupKeepCount.toString())
            props.setProperty(KEY_VERIFY_ON_OPEN, s.verifyOnOpen.toString())

            val tmp = File(baseDir, "$FILE_NAME.tmp")
            try {
                tmp.outputStream().writer(Charsets.UTF_8).use { w ->
                    props.store(w, "SuperMemo Kotlin application settings (UTF-8)")
                }
                try {
                    Files.move(
                        tmp.toPath(), file.toPath(),
                        StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE
                    )
                } catch (e: Exception) {
                    Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
                }
            } catch (t: Throwable) {
                runCatching { if (tmp.isFile) tmp.delete() }
                throw IllegalStateException("could not save $file: ${t.message}", t)
            }
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  集合设置：writeToCollection / readFromCollection
    // ══════════════════════════════════════════════════════════════

    /**
     * 把能确定语义的 3 个设置写回 `collection.ini`（**只改值**，其他字节不动）。
     *
     * ⚠ 只更新**文件里已经存在**的键：缺键时不新建（不改变文件布局）。
     * 原版 `TIniFile.WriteInteger` 会顺手补键，但本任务的安全约定是「只改值、不重排」，
     * 所以缺失的键直接跳过 —— 该值仍然保存在应用设置里，下次打开集合不会丢。
     *
     * @return true = 文件存在且提交成功（值没变 / 缺键跳过时也返回 true，不写盘）
     */
    override fun writeToCollection(root: String, s: AppSettings): Boolean {
        val dir = File(root)
        val ini = File(dir, CollectionIniFormat.FILE)
        if (!dir.isDirectory || !ini.isFile) return false
        return runCatching {
            val old = ini.readBytes()
            var next = old
            next = setExisting(
                next, "Learning", "Forgetting index",
                s.defaultForgettingIndex.coerceIn(0, 100)
            )
            next = setExisting(
                next, "Learning", "Auto-postpone",
                if (s.autoPostponeEnabled) 1 else 0
            )
            next = setExisting(
                next, "Learning", "Auto-sort",
                if (s.autoSortQueue) 1 else 0
            )
            if (next.contentEquals(old)) return@runCatching true
            val result = TwoPhaseCommit.commit(listOf(FileWrite(ini, next)))
            result.ok
        }.getOrDefault(false)
    }

    /** 只改已存在的键；不存在就原样返回（不 append、不改布局）。 */
    private fun setExisting(
        data: ByteArray,
        section: String,
        key: String,
        value: Int
    ): ByteArray =
        if (SettingsIni.hasKey(data, section, key)) {
            CollectionIni.setInteger(data, section, key, value)
        } else {
            data
        }

    /**
     * 从 `collection.ini` 读设置。只覆盖有确定映射的 3 个字段，
     * 其余字段全部用默认值（= 任务书的「能读到几个算几个」）。
     *
     * @return null = 集合没有 `collection.ini`
     */
    override fun readFromCollection(root: String): AppSettings? {
        val ini = File(File(root), CollectionIniFormat.FILE)
        if (!ini.isFile) return null
        val data = runCatching { ini.readBytes() }.getOrNull() ?: return null
        val d = AppSettings()
        return AppSettings(
            defaultForgettingIndex = SettingsIni.int(
                data, "Learning", "Forgetting index", d.defaultForgettingIndex
            ).coerceIn(0, 100),
            autoPostponeEnabled = SettingsIni.bool(
                data, "Learning", "Auto-postpone", d.autoPostponeEnabled
            ),
            autoSortQueue = SettingsIni.bool(data, "Learning", "Auto-sort", d.autoSortQueue)
            // 其他字段：原版 collection.ini 没有稳定映射，保持默认值
        )
    }

    companion object {
        const val FILE_NAME = "settings.properties"

        /** `%APPDATA%\SuperMemoKotlin`（拿不到 APPDATA 时退回用户目录）。 */
        fun defaultDir(): File {
            val appData = System.getenv("APPDATA")?.trim()
            val home = System.getProperty("user.home") ?: "."
            val base = if (!appData.isNullOrEmpty()) File(appData) else File(home, "AppData/Roaming")
            return File(base, "SuperMemoKotlin")
        }

        /** `[section]` 的全部键值（键名保持文件里的大小写；给诊断 / 测试用）。 */
        fun readSection(root: String, section: String): Map<String, String> {
            val ini = File(File(root), CollectionIniFormat.FILE)
            if (!ini.isFile) return emptyMap()
            val data = runCatching { ini.readBytes() }.getOrNull() ?: return emptyMap()
            return SettingsIni.section(data, section)
        }

        private fun normaliseTheme(v: String): String =
            when (v.trim().uppercase()) {
                "SYSTEM", "LIGHT", "DARK" -> v.trim().uppercase()
                else -> AppSettings().theme
            }

        // properties 键（稳定 id，不要改：改了就丢用户设置）
        private const val KEY_FI = "learning.defaultForgettingIndex"
        private const val KEY_NEW_AF = "learning.newItemAF"
        private const val KEY_TOPIC_AF = "learning.topicAFAnchor"
        private const val KEY_AUTO_POSTPONE = "learning.autoPostponeEnabled"
        private const val KEY_AP_DELAY = "learning.autoPostponeDelayPercent"
        private const val KEY_AP_MIN = "learning.autoPostponeMinInterval"
        private const val KEY_AP_MAX = "learning.autoPostponeMaxInterval"
        private const val KEY_AUTO_SORT = "queue.autoSortQueue"
        private const val KEY_MIXED = "queue.learnTopicAndItemMixed"
        private const val KEY_READER_SIZE = "reader.fontSizePx"
        private const val KEY_READER_LH = "reader.lineHeight"
        private const val KEY_READER_WIDTH = "reader.maxWidthPx"
        private const val KEY_THEME = "ui.theme"
        private const val KEY_UI_FONT = "ui.font"
        private const val KEY_UI_SCALE = "ui.fontScale"
        private const val KEY_LANGUAGE = "ui.language"
        private const val KEY_BACKUP_ON_EXIT = "data.backupOnExit"
        private const val KEY_BACKUP_KEEP = "data.backupKeepCount"
        private const val KEY_VERIFY_ON_OPEN = "data.verifyOnOpen"
    }
}

/**
 * `collection.ini` 的**只读**小工具（ISO-8859-1 1:1 解码，与 [CollectionIni] 同一口径）。
 *
 * 只用来「读」：写必须走 [CollectionIni] / [CollectionIniFormat]，它们保证字节保真。
 */
internal object SettingsIni {

    fun section(data: ByteArray, section: String): Map<String, String> {
        if (data.isEmpty()) return emptyMap()
        val text = String(data, Charsets.ISO_8859_1)
        val out = LinkedHashMap<String, String>()
        var inSection = false
        for (line in splitLines(text)) {
            val t = line.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                inSection = t.substring(1, t.length - 1).trim().equals(section, ignoreCase = true)
                continue
            }
            if (!inSection || t.isEmpty() || t.startsWith(";")) continue
            val eq = line.indexOf('=')
            if (eq < 0) continue
            out[line.substring(0, eq).trim()] = line.substring(eq + 1).trim()
        }
        return out
    }

    /** 整数键；找不到 / 不是整数时返回 [default]。 */
    fun int(data: ByteArray, section: String, key: String, default: Int): Int =
        section(data, section).entries
            .firstOrNull { it.key.equals(key, ignoreCase = true) }
            ?.value?.toIntOrNull() ?: default

    /** 该 section 里是否存在这个键（大小写不敏感，和 TIniFile 一致）。 */
    fun hasKey(data: ByteArray, section: String, key: String): Boolean =
        section(data, section).keys.any { it.equals(key, ignoreCase = true) }

    /** 布尔键：原版把开关存成 0/1（也接受 true/false）。 */
    fun bool(data: ByteArray, section: String, key: String, default: Boolean): Boolean {
        val v = section(data, section).entries
            .firstOrNull { it.key.equals(key, ignoreCase = true) }
            ?.value ?: return default
        return when (v.trim().lowercase()) {
            "1", "true", "yes", "on" -> true
            "0", "false", "no", "off" -> false
            else -> default
        }
    }

    private fun splitLines(text: String): List<String> {
        val out = ArrayList<String>()
        var start = 0
        var i = 0
        while (i < text.length) {
            if (text[i] == '\r' || text[i] == '\n') {
                out.add(text.substring(start, i))
                if (text[i] == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++
                start = i + 1
            }
            i++
        }
        if (start <= text.length) out.add(text.substring(start))
        return out
    }
}

package com.supermemo.ui.settings

import com.supermemo.core.AppSettings
import com.supermemo.ui.theme.UiFonts

/**
 * ═══════════════════════════════════════════════════════════════
 *  选项分组定义 —— `AppSettings` 字段 → 控件描述
 * ═══════════════════════════════════════════════════════════════
 *
 * 这里只放**纯数据**：字段 id / 分组 / 控件类型 / 是否可编辑 / 取值与写值函数。
 * 对话框（[OptionsDialog]）只负责按这份目录画控件，不写死任何字段。
 *
 * ── 「可编辑」的判定标准 ─────────────────────────────────────────────
 *   [OptionStatus.LIVE]     已接线：保存到本应用设置，且写回 `collection.ini`
 *                           有实测键（3 个：Forgetting index / Auto-postpone /
 *                           Auto-sort）或宿主会立即应用的界面项（theme/uiFont/scale）。
 *   [OptionStatus.NOT_WIRED] 字段语义清楚，但当前没有读取方 / 没有落盘位置。
 *                            **灰显**，tooltip 说明缺哪一段接线 —— 不假装能生效。
 *   [OptionStatus.UNSURE]    原版行为 / ini 映射还没确定。**灰显**，绝不写假键。
 *
 * 注：任务书要求「14 个字段」，`AppSettings` 实际有 19 个；这里一个不漏地列出，
 * 不可编辑的也保留只读展示，方便验收时看到全貌。
 */
enum class OptionsGroup(val label: String, val subtitle: String) {
    LEARNING("学习", "调度参数与 Auto-postpone"),
    QUEUE("队列", "队列排序与 Topic/Item 混合"),
    READING("阅读", "正文阅读器排版"),
    INTERFACE("界面", "主题、字体、语言"),
    DATA("数据", "备份与打开集合时的一致性检查")
}

/** 控件类型。 */
enum class OptionKind { BOOL, INT, DOUBLE, FLOAT, TEXT, CHOICE }

/** 字段状态（决定是否灰显）。 */
enum class OptionStatus(val label: String, val editable: Boolean) {
    LIVE("已接线", true),
    NOT_WIRED("未接线", false),
    UNSURE("未确定", false)
}

/**
 * 一个选项字段。[get] / [set] 都用字符串做中转（对话框里就是文本框 / 开关 / 下拉），
 * [set] 返回 null 表示输入不合法、本次不写回 draft。
 */
data class OptionSpec(
    val id: String,
    val group: OptionsGroup,
    val label: String,
    val kind: OptionKind,
    val status: OptionStatus,
    /** 灰显时的 tooltip / 详细说明。 */
    val help: String,
    val choices: List<String> = emptyList(),
    val unit: String = "",
    val rangeHint: String = "",
    val choiceLabel: (String) -> String = { it },
    val get: (AppSettings) -> String,
    val set: (AppSettings, String) -> AppSettings?
) {
    val editable: Boolean get() = status.editable
    val isIniBacked: Boolean get() = id in INI_BACKED_IDS

    companion object {
        /** 会写回 `collection.ini` 的字段（[OptionsDialog] 顶栏据此显示数量）。 */
        val INI_BACKED_IDS = setOf("defaultForgettingIndex", "autoPostponeEnabled", "autoSortQueue")
    }
}

/** 字段目录。 */
object OptionsCatalog {

    private fun bool(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        getter: (AppSettings) -> Boolean,
        setter: (AppSettings, Boolean) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.BOOL, status = status, help = help,
        get = { if (getter(it)) "true" else "false" },
        set = { s, v ->
            when (v.trim().lowercase()) {
                "true", "1", "yes", "on" -> setter(s, true)
                "false", "0", "no", "off" -> setter(s, false)
                else -> null
            }
        }
    )

    private fun int(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        range: IntRange,
        unit: String = "",
        getter: (AppSettings) -> Int,
        setter: (AppSettings, Int) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.INT, status = status, help = help,
        unit = unit, rangeHint = "${range.first}..${range.last}",
        get = { getter(it).toString() },
        set = { s, v -> v.trim().toIntOrNull()?.let { setter(s, it.coerceIn(range.first, range.last)) } }
    )

    private fun dbl(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        range: ClosedFloatingPointRange<Double>,
        getter: (AppSettings) -> Double,
        setter: (AppSettings, Double) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.DOUBLE, status = status, help = help,
        rangeHint = "${range.start}..${range.endInclusive}",
        get = { formatDouble(getter(it)) },
        set = { s, v ->
            v.trim().toDoubleOrNull()?.takeIf { it.isFinite() }?.let {
                val c = it.coerceIn(range.start, range.endInclusive)
                setter(s, c)
            }
        }
    )

    private fun flt(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        range: ClosedFloatingPointRange<Float>,
        getter: (AppSettings) -> Float,
        setter: (AppSettings, Float) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.FLOAT, status = status, help = help,
        rangeHint = "${range.start}..${range.endInclusive}",
        get = { trimFloat(getter(it)) },
        set = { s, v ->
            v.trim().toFloatOrNull()?.takeIf { it.isFinite() }?.let {
                setter(s, it.coerceIn(range.start, range.endInclusive))
            }
        }
    )

    private fun text(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        getter: (AppSettings) -> String,
        setter: (AppSettings, String) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.TEXT, status = status, help = help,
        get = getter,
        set = { s, v -> setter(s, v.trim()) }
    )

    private fun choice(
        id: String,
        group: OptionsGroup,
        label: String,
        status: OptionStatus,
        help: String,
        choices: List<String>,
        choiceLabel: (String) -> String = { it },
        getter: (AppSettings) -> String,
        setter: (AppSettings, String) -> AppSettings
    ): OptionSpec = OptionSpec(
        id = id, group = group, label = label, kind = OptionKind.CHOICE, status = status, help = help,
        choices = choices, choiceLabel = choiceLabel,
        get = getter,
        set = { s, v -> if (v in choices) setter(s, v) else null }
    )

    private fun themeLabel(v: String): String = when (v.uppercase()) {
        "SYSTEM" -> "跟随系统"
        "LIGHT" -> "浅色"
        "DARK" -> "深色"
        else -> v
    }

    val fields: List<OptionSpec> = listOf(
        // ── 学习 ──────────────────────────────────────────────────────
        int(
            "defaultForgettingIndex", OptionsGroup.LEARNING, "默认遗忘指数（Forgetting index）",
            OptionStatus.LIVE,
            "写回 collection.ini [Learning] Forgetting index。原版 uOptions.pas 的 FI 控件就是这个键。",
            0..100, unit = "%", getter = { it.defaultForgettingIndex },
            setter = { s, v -> s.copy(defaultForgettingIndex = v) }
        ),
        dbl(
            "newItemAF", OptionsGroup.LEARNING, "新 Item 的 A-Factor",
            OptionStatus.UNSURE,
            "A-Factor 默认值是学习算法里的常量；原版 collection.ini 没有对应键，当前学习模块也未读取该设置。",
            1.0..20.0, getter = { it.newItemAF }, setter = { s, v -> s.copy(newItemAF = v) }
        ),
        dbl(
            "topicAFAnchor", OptionsGroup.LEARNING, "Topic 的 A-Factor 锚点",
            OptionStatus.UNSURE,
            "同上：没有实测过的 ini 键，也没有读取方；灰显以免给出假开关。",
            0.1..10.0, getter = { it.topicAFAnchor }, setter = { s, v -> s.copy(topicAFAnchor = v) }
        ),
        bool(
            "autoPostponeEnabled", OptionsGroup.LEARNING, "启用 Auto-postpone",
            OptionStatus.LIVE,
            "写回 collection.ini [Learning] Auto-postpone（0/1）。原版 smpriority.ReadAutoPostponeState 就是这么读的。",
            { it.autoPostponeEnabled }, { s, v -> s.copy(autoPostponeEnabled = v) }
        ),
        int(
            "autoPostponeDelayPercent", OptionsGroup.LEARNING, "Auto-postpone：推迟百分比",
            OptionStatus.NOT_WIRED,
            "原版 Auto-postpone 的 delay% / min / max 存在 postpone.ini（smautopostpone.AutoPostponeParamsFromIni），不在 collection.ini；本应用目前没有读取方。",
            0..500, unit = "%", getter = { it.autoPostponeDelayPercent },
            setter = { s, v -> s.copy(autoPostponeDelayPercent = v) }
        ),
        int(
            "autoPostponeMinInterval", OptionsGroup.LEARNING, "Auto-postpone：最小间隔",
            OptionStatus.NOT_WIRED,
            "只保存在本应用设置里；推迟功能尚未读取（G 模块用自己的 POSTPONE 参数）。",
            1..36500, unit = " 天", getter = { it.autoPostponeMinInterval },
            setter = { s, v -> s.copy(autoPostponeMinInterval = v) }
        ),
        int(
            "autoPostponeMaxInterval", OptionsGroup.LEARNING, "Auto-postpone：最大间隔",
            OptionStatus.NOT_WIRED,
            "只保存在本应用设置里；推迟功能尚未读取。",
            1..36500, unit = " 天", getter = { it.autoPostponeMaxInterval },
            setter = { s, v -> s.copy(autoPostponeMaxInterval = v) }
        ),

        // ── 队列 ──────────────────────────────────────────────────────
        bool(
            "autoSortQueue", OptionsGroup.QUEUE, "自动排序学习队列（Auto-sort）",
            OptionStatus.LIVE,
            "写回 collection.ini [Learning] Auto-sort（0/1）。原版 smpriority.pas 注释明确它和 Auto-postpone 是平行的开关。",
            { it.autoSortQueue }, { s, v -> s.copy(autoSortQueue = v) }
        ),
        bool(
            "learnTopicAndItemMixed", OptionsGroup.QUEUE, "Topic 与 Item 混合学习",
            OptionStatus.UNSURE,
            "原版由 [Learning] Learning mode 等一组状态共同决定，单一布尔映射未确定；不写假键。",
            { it.learnTopicAndItemMixed }, { s, v -> s.copy(learnTopicAndItemMixed = v) }
        ),

        // ── 阅读 ──────────────────────────────────────────────────────
        int(
            "readerFontSizePx", OptionsGroup.READING, "正文字号",
            OptionStatus.NOT_WIRED,
            "ReaderView 目前用 UiSettings.readingScale（0.8–1.8）缩放，不读取 AppSettings 的像素字号；接入前灰显。",
            8..48, unit = " px", getter = { it.readerFontSizePx },
            setter = { s, v -> s.copy(readerFontSizePx = v) }
        ),
        flt(
            "readerLineHeight", OptionsGroup.READING, "正文行高倍数",
            OptionStatus.NOT_WIRED,
            "阅读器当前固定 1.75 倍行高（theme.readingTextStyle），尚未读取该设置。",
            1.0f..3.0f, getter = { it.readerLineHeight }, setter = { s, v -> s.copy(readerLineHeight = v) }
        ),
        int(
            "readerMaxWidthPx", OptionsGroup.READING, "正文最大宽度",
            OptionStatus.NOT_WIRED,
            "阅读器当前按窗口宽度铺满，没有最大宽度限制；尚未读取该设置。",
            300..4000, unit = " px", getter = { it.readerMaxWidthPx },
            setter = { s, v -> s.copy(readerMaxWidthPx = v) }
        ),

        // ── 界面 ──────────────────────────────────────────────────────
        choice(
            "theme", OptionsGroup.INTERFACE, "主题",
            OptionStatus.LIVE,
            "保存到本应用设置；宿主把它映射到 ThemeMode 后立即生效（与 C 模块 UiSettings.theme 同源）。不写 collection.ini 的 Theme 键（取值体系不同）。",
            listOf("SYSTEM", "LIGHT", "DARK"), ::themeLabel,
            { it.theme }, { s, v -> s.copy(theme = v) }
        ),
        choice(
            "uiFont", OptionsGroup.INTERFACE, "界面字体",
            OptionStatus.LIVE,
            "保存到本应用设置；宿主把它映射到 UiSettings.uiFont 后立即生效。",
            UiFonts.choices, getter = { it.uiFont }, setter = { s, v -> s.copy(uiFont = v) }
        ),
        flt(
            "uiFontScale", OptionsGroup.INTERFACE, "界面字号缩放",
            OptionStatus.LIVE,
            "保存到本应用设置；宿主把它映射到 UiSettings.uiFontScale 后立即生效。",
            0.80f..1.60f, getter = { it.uiFontScale }, setter = { s, v -> s.copy(uiFontScale = v) }
        ),
        text(
            "language", OptionsGroup.INTERFACE, "语言 / 本地化",
            OptionStatus.NOT_WIRED,
            "本地化系统尚未接入；原版 [Language] 是一整组翻译设置，不是单个字符串。",
            { it.language }, { s, v -> s.copy(language = v) }
        ),

        // ── 数据 ──────────────────────────────────────────────────────
        bool(
            "backupOnExit", OptionsGroup.DATA, "退出时自动备份",
            OptionStatus.NOT_WIRED,
            "BackupService 已存在，但退出流程还没有调用它；接入前灰显。",
            { it.backupOnExit }, { s, v -> s.copy(backupOnExit = v) }
        ),
        int(
            "backupKeepCount", OptionsGroup.DATA, "备份保留份数",
            OptionStatus.NOT_WIRED,
            "备份轮转尚未读取该值；当前 BackupService 保留策略由调用方决定。",
            1..1000, unit = " 份", getter = { it.backupKeepCount },
            setter = { s, v -> s.copy(backupKeepCount = v) }
        ),
        bool(
            "verifyOnOpen", OptionsGroup.DATA, "打开集合时做一致性检查",
            OptionStatus.NOT_WIRED,
            "打开流程尚未调用 RegistryAdmin.verify()；目前只能在注册表面板手动运行。",
            { it.verifyOnOpen }, { s, v -> s.copy(verifyOnOpen = v) }
        )
    )

    val byGroup: Map<OptionsGroup, List<OptionSpec>> =
        OptionsGroup.values().associateWith { g -> fields.filter { it.group == g } }

    fun field(id: String): OptionSpec? = fields.firstOrNull { it.id == id }

    /** 写回 collection.ini 的字段列表（给对话框/报告显示）。 */
    val iniBackedFields: List<OptionSpec> = fields.filter { it.isIniBacked }

    fun formatDouble(v: Double): String {
        val s = v.toString()
        return if (s.endsWith(".0")) s.dropLast(2) else s
    }

    fun trimFloat(v: Float): String {
        val s = v.toString()
        return if (s.endsWith(".0")) s.dropLast(2) else s
    }
}

package com.supermemo.core

/**
 * ═══════════════════════════════════════════════════════════════
 *  契约扩展 3 —— 阶段 3（补齐编辑器 / 优先级 / 设置 / 注册表 / 计划）
 * ═══════════════════════════════════════════════════════════════
 *
 * 只新增，不改 Contracts.kt / Contracts2.kt 里已有的签名。
 *
 * 分工（阶段 3）：
 *   J(editor)          → engine/Editor.kt + engine/Formatter.kt + ui/editor/ 目录
 *   K(priority-queue)  → engine/PriorityManager.kt + ui/priority/ 目录
 *   L(settings-registry) → engine/SettingsStore.kt + engine/RegistryAdmin.kt
 *                          + ui/settings/ + ui/registry/
 *   M(webimport-plan)  → engine/WebImporter.kt + engine/Planner.kt
 *                          + ui/webimport/ + ui/plan/
 *   lead               → core/Contracts3.kt（本文件）+ 集成 + 验收
 */

// ══════════════════════════════════════════════════════════════
// 1. 组件编辑（J 实现，txscope2 提供写入原语）
// ══════════════════════════════════════════════════════════════

/** 一个组件（`info/compon.dat`） */
data class ComponentInfo(
    val slot: Int,              // 所属元素槽位
    val position: Int,          // 在组件组里的序号（0-based）
    val type: Int,              // 1=HTML 2=Image 3=Sound 4=Video 5=OLE ...
    val registryId: Int,        // 指向注册表成员（-1 = 无）
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
    val displayAt: Int          // 0=问题面 1=答案面（Cloze 用）
) {
    val isHtml: Boolean get() = type == 1
}

/** 组件编辑能力。所有写操作走事务。 */
interface ComponentEditor {
    fun components(slot: Int): List<ComponentInfo>

    /** 加一个 HTML 组件（正文） */
    fun addHtmlComponent(slot: Int, html: String, displayAt: Int = 0): Int

    /** 加一个图片组件（引用 `registry/Image.*` 成员） */
    fun addImageComponent(slot: Int, registryId: Int, displayAt: Int = 0): Int

    /** 删除组件（重排组内序号） */
    fun removeComponent(slot: Int, position: Int): Boolean

    /** 调整顺序（position 移到 newPosition） */
    fun reorderComponent(slot: Int, position: Int, newPosition: Int): Boolean

    /** 改几何（L/T/W/H） */
    fun setComponentGeometry(slot: Int, position: Int, left: Int, top: Int, width: Int, height: Int): Boolean

    /** 改某组件的正文（HTML 组件） */
    fun setComponentHtml(slot: Int, position: Int, html: String): Boolean
}

// ══════════════════════════════════════════════════════════════
// 2. 正文格式化（J 实现）
// ══════════════════════════════════════════════════════════════

/**
 * 格式命令。对应原版 Edit 菜单的格式项。
 *
 * ⚠ 实现方式：在正文 HTML 里插入/移除对应标签（行为等价、字节不同 ——
 *   原版把格式存在组件的 format 结构里，我们没解出那部分）。
 */
enum class FormatCommand {
    BOLD, ITALIC, UNDERLINE, STRIKE,
    SUBSCRIPT, SUPERSCRIPT,
    ALIGN_LEFT, ALIGN_CENTER, ALIGN_RIGHT, ALIGN_JUSTIFY,
    BULLET_LIST, NUMBER_LIST, INDENT, OUTDENT,
    FONT_SIZE_UP, FONT_SIZE_DOWN,
    FONT_COLOR, BACKGROUND_COLOR,
    HIGHLIGHT, CLEAR_FORMAT,
    HEADING_1, HEADING_2, HEADING_3, PARAGRAPH,
    INSERT_LINK, INSERT_IMAGE, INSERT_HR,
    CASE_UPPER, CASE_LOWER, CASE_SENTENCE,
    REMOVE_SPAN        // 去掉指定区间的所有 SPAN
}

data class FormatRequest(
    val slot: Int,
    val startChar: Int,         // 纯文本字符偏移；-1 = 当前光标/无选区
    val endChar: Int,
    val command: FormatCommand,
    val argument: String = ""   // 颜色值 / 链接 URL / 字号等
)

interface Formatter {
    /** 应用一个格式命令，返回新的正文 HTML */
    fun apply(req: FormatRequest): String?
    /** 正文里有没有指定 class 的 SPAN（给工具栏按钮高亮状态用） */
    fun hasSpan(html: String, cssClass: String): Boolean
}

// ══════════════════════════════════════════════════════════════
// 3. 优先级与队列管理（K 实现）
// ══════════════════════════════════════════════════════════════

data class PriorityEntry(
    val slot: Int,
    val title: String,
    val type: Int,
    val position: Int,          // priority.sub 里的下标（0-based）
    val percent: Double,        // 100 × (n-1-position)/(n-1)
    val isDue: Boolean
)

/** 优先级调整方式 */
enum class PriorityAction {
    SET_POSITION,       // 直接设位置
    SPREAD,             // 按原区间展开（uSpreadPrioritiesDlg）
    CHANGE,             // 相对增减（uPriorityDlg）
    MOVE_BEFORE,        // 移到另一个元素之前
    MOVE_AFTER,
    MOVE_TO_TOP,
    MOVE_TO_BOTTOM
}

data class PriorityChange(
    val slots: List<Int>,
    val action: PriorityAction,
    val argument: Int = 0,      // 位置 / 百分比 / 参照槽位
    val spreadFrom: Double = 0.0,
    val spreadTo: Double = 100.0
)

interface PriorityManager {
    /** 当前队列（按 priority.sub 顺序） */
    fun queue(): List<PriorityEntry>
    /** 某元素的优先级信息 */
    fun entryOf(slot: Int): PriorityEntry?
    /** 批量调整（一次性写回 priority.sub） */
    fun applyChange(change: PriorityChange): Int
    /** 把元素加入/移出学习队列（pending 状态） */
    fun setPending(slot: Int, pending: Boolean): Boolean
    /** 队列自检并修复（缺的补队尾、失效的删掉） */
    fun repairQueue(): Int
}

// ══════════════════════════════════════════════════════════════
// 4. 设置（L 实现）
// ══════════════════════════════════════════════════════════════

/**
 * 应用设置。对应原版 `uOptions` 的 32 个选项 + `collection.ini` 里的一些键。
 *
 * 只迁移**能确定语义**的项；原版里我们对语义没有把握的，标 `@Deprecated`
 * 或干脆不放进来（宁可少做不假做）。
 */
data class AppSettings(
    // 学习
    val defaultForgettingIndex: Int = 10,
    val newItemAF: Double = 3.92,
    val topicAFAnchor: Double = 1.01,
    val autoPostponeEnabled: Boolean = true,
    val autoPostponeDelayPercent: Int = 50,
    val autoPostponeMinInterval: Int = 1,
    val autoPostponeMaxInterval: Int = 36500,
    // 队列
    val autoSortQueue: Boolean = false,
    val learnTopicAndItemMixed: Boolean = true,
    // 阅读
    val readerFontSizePx: Int = 16,
    val readerLineHeight: Float = 1.6f,
    val readerMaxWidthPx: Int = 900,
    // 界面
    val theme: String = "SYSTEM",
    val uiFont: String = "SYSTEM",
    val uiFontScale: Float = 1.0f,
    val language: String = "zh-CN",
    // 数据
    val backupOnExit: Boolean = false,
    val backupKeepCount: Int = 10,
    val verifyOnOpen: Boolean = true
)

interface SettingsStore {
    fun load(): AppSettings
    fun save(s: AppSettings)
    /** 写回集合的 `collection.ini`（只有部分项有对应键） */
    fun writeToCollection(root: String, s: AppSettings): Boolean
    /** 从集合的 `collection.ini` 读（覆盖内存里的默认值） */
    fun readFromCollection(root: String): AppSettings?
}

// ══════════════════════════════════════════════════════════════
// 5. 通用注册表管理（L 实现）
// ══════════════════════════════════════════════════════════════

/** 注册表族的名字 */
enum class RegistryFamily(val fileName: String, val liveByRtxOffset: Boolean) {
    TEXT("Text", false),
    IMAGE("Image", false),
    SOUND("Sound", false),
    VIDEO("Video", false),
    TEMPLATE("Template", false),
    // ⚠ 这三个族的活记录 linkType 就是 0，判活要看 rtxOffset != 0
    LINK("Link", true),
    REFERENCE("Reference", true),
    CONCEPT("Concept", true)
}

data class RegistryMember(
    val memberId: Int,          // 1-based
    val family: RegistryFamily,
    val useCount: Int,
    val linkType: Int,
    val rtxOffset: Int,
    val rtxLength: Int,
    val fileSlot: Int,
    val ownerElement: Int,
    val text: String,           // rtx 里的文本部分
    val isLive: Boolean
)

interface RegistryAdmin {
    fun members(family: RegistryFamily): List<RegistryMember>
    fun member(family: RegistryFamily, memberId: Int): RegistryMember?
    /** 新建成员（返回 memberId） */
    fun addMember(family: RegistryFamily, text: String, ownerElement: Int = 0): Int
    fun updateMemberText(family: RegistryFamily, memberId: Int, text: String): Boolean
    /** 删除（清成 tombstone，不物理删除） */
    fun deleteMember(family: RegistryFamily, memberId: Int): Boolean
    /** 哪些元素用了这个成员 */
    fun owners(family: RegistryFamily, memberId: Int): List<Int>
    /** 一致性检查（ptr 顺序 / lst 链 / 偏移） */
    fun verify(): List<String>
}

// ══════════════════════════════════════════════════════════════
// 6. 网页导入与计划（M 实现）
// ══════════════════════════════════════════════════════════════

data class WebArticle(
    val url: String,
    val title: String,
    val html: String,
    val charCount: Int
)

data class WebImportRequest(
    val parentSlot: Int,
    val urls: List<String>,
    /** 只取正文（去掉导航/广告） */
    val extractMainText: Boolean = true,
    /** 下载图片到 registry/Image + elements/ */
    val downloadImages: Boolean = false,
    val makeTopic: Boolean = true
)

data class WebImportReport(
    val ok: Boolean,
    val fetched: Int,
    val created: Int,
    val failed: List<String>,
    val newSlots: List<Int>,
    val messages: List<String>
)

interface WebImporter {
    /** 抓取（不写盘），给预览用 */
    fun fetch(url: String): WebArticle?
    /** 抓取 + 建元素 */
    fun importWeb(req: WebImportRequest): WebImportReport
}

// ── 计划与任务 ────────────────────────────────────────────────

data class PlanEntry(
    val id: Int,
    val date: String,
    val slot: Int,
    val activity: String,
    val minutes: Int,
    val done: Boolean
)

data class TaskEntry(
    val slot: Int,
    val title: String,
    val dueDate: String,
    val priority: Int,
    val done: Boolean
)

interface Planner {
    fun plans(fromDate: String, toDate: String): List<PlanEntry>
    fun addPlan(entry: PlanEntry): Int
    fun updatePlan(entry: PlanEntry): Boolean
    fun deletePlan(id: Int): Boolean

    fun tasks(): List<TaskEntry>
    fun addTask(title: String, dueDate: String, priority: Int): Int
    fun completeTask(slot: Int): Boolean
    /** 计划 vs 实际：某个日期区间做了多少分钟 */
    fun actualMinutes(fromDate: String, toDate: String): Map<String, Int>
}

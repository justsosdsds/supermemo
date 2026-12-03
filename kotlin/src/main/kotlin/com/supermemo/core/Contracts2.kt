package com.supermemo.core

/**
 * ═══════════════════════════════════════════════════════════════
 *  契约扩展 —— 阶段 2（补齐功能组 4/6/7/11/12/13/14/15/16）
 * ═══════════════════════════════════════════════════════════════
 *
 * 与 Contracts.kt 的关系：那个文件定义核心（阶段 1 已验证通过的），
 * 这个文件只**新增**，不改动已有签名。
 *
 * 分工（阶段 2）：
 *   E(learning-flow)   → engine/Session.kt + engine/ItemReview.kt
 *                        （Item Q/A 翻面、学习会话、队列遍历）
 *   F(knowledge-org)   → engine/References.kt + engine/Links.kt + engine/Concepts.kt
 *                        + ui/browser/ + ui/concept/
 *   G(stats-workload)  → engine/Statistics.kt + engine/Postpone.kt
 *                        + ui/stats/ + ui/workload/
 *   H(import-export)   → engine/Importer.kt + engine/Exporter.kt
 *                        + ui/import/
 *   lead               → core/Contracts2.kt（本文件）+ 集成 + 验收
 */

// ══════════════════════════════════════════════════════════════
// 1. TxScope 扩展（A 实现）
// ══════════════════════════════════════════════════════════════

/**
 * 阶段 2 需要的写操作。实现方 = `engine/CollectionWriter.kt` 的 `TxScopeImpl`。
 *
 * **A 模块（data-core）来实现这些方法**，其他模块只用。
 */
interface TxScope2 {
    /**
     * 整条队列写回（`priority.sub`）。
     * B 报告 Open-4：`Priority` / `Session` 需要重排队列时用这个。
     * 长度必须 = 活元素数（否则实现方应拒绝并抛异常）。
     */
    fun putQueueOrder(ids: List<Int>)

    /**
     * 写 `elements/<slot>.HTM`（原版的元素正文快照）。
     *
     * ⚠ 语义是**原样写入**：传进来是什么就落什么盘，不做段落转换。
     *   要「正文 → HTM」的转换请用 [putBody]（它会自己转）。
     *   2026-12-03 修：之前这里会二次转换，破坏 `<P>` 段落标签。
     */
    fun putElementHtml(slot: Int, html: String)

    /**
     * 阅读点（`info/compon.dat` 的组件参数块：+24 Start / +28 Length /
     * +30 Component / +35 ScrollTop）。
     */
    fun putReadPoint(slot: Int, start: Int, length: Int, component: Int, scrollTop: Int)

    /** 清阅读点（全部置 0） */
    fun clearReadPoint(slot: Int)

    /**
     * 高亮写回：把选中区间在正文里包上 `<SPAN class=highlight>`，
     * 同时把正文写进注册表 + `+2`（titleTextId 不动，只改正文记录）。
     *
     * 说明：原版的高亮存在组件的 **format** 里，我们没有完整解出 format 结构。
     * 这里退化成「在正文 HTML 里加 SPAN」——**行为等价但字节不同**，
     * 记录为已知偏差。
     */
    fun putHighlight(slot: Int, startChar: Int, endChar: Int, color: String = "yellow")

    /**
     * 写推迟计数（`+49` TotalPostpones / `+53` RecentPostpones）。
     * 原版 Auto-postpone 会改这两个字段。
     */
    fun putPostponeCounters(slot: Int, total: Int, recent: Int)

    /**
     * 写 `info/Outstanding*.sub` 三个文件（全量）。
     * 原版在跨天/评分/Done 后会重建；B 报告 Open：之前没接。
     */
    fun putOutstanding(topics: List<Int>, items: List<Int>)

    /**
     * 写 `info/Outstanding day`（`collection.ini` 的 `[Learning] Outstanding day`）。
     * 原版用它判断缓存是否过期。
     */
    fun putOutstandingDay(dayIndex: Int)
}

// ══════════════════════════════════════════════════════════════
// 2. 学习会话（E 实现）
// ══════════════════════════════════════════════════════════════

/** 学习会话里的一张卡 */
data class SessionCard(
    val slot: Int,
    val type: Int,
    val title: String,
    val question: String,      // 显示给用户的一面（Cloze 问题区 / 普通正文）
    val answer: String,        // 翻面后显示（Cloze 答案区 / 与正文相同）
    val hasSeparateAnswer: Boolean
)

/** 会话进度 */
data class SessionProgress(
    val done: Int,
    val remaining: Int,
    val total: Int,
    val currentIndex: Int
)

/**
 * 学习会话：按 `priority.sub` 顺序遍历到期元素。
 *
 * 原版语义：
 *  - Topic：显示正文 → 「Next repetition」推进（没有评分）
 *  - Item：显示问题 → 翻面 → 五档评分
 *  - 一个会话做完的元素会挪到队列尾部
 */
interface LearningSession {
    /** 用哪些元素开会话（默认 = 今天的到期元素） */
    fun start(slots: List<Int>): Boolean
    fun current(): SessionCard?
    fun progress(): SessionProgress

    /** Item：翻面 */
    fun revealAnswer(): Boolean

    /** 推进到下一张（Item 打完分 / Topic 按了 Next 之后自动调） */
    fun advance(): Boolean
    fun isFinished(): Boolean
}

// ══════════════════════════════════════════════════════════════
// 3. 知识组织：Reference / Link / Concept（F 实现）
// ══════════════════════════════════════════════════════════════

/** 一条来源引用（`registry/reference.dat`，32 字节） */
data class ReferenceItem(
    val index: Int,
    val title: String,
    val author: String,
    val date: String,
    val source: String,
    val email: String,
    val link: String,
    val comment: String
)

/** 一条元素链接（`registry/Link.*` + 元素 `+73`） */
data class ElementLink(
    val fromSlot: Int,
    val toSlot: Int,
    val label: String
)

/** 概念 */
data class ConceptItem(
    val slot: Int,
    val name: String,
    val memberCount: Int
)

interface KnowledgeOrganizer {
    // Reference
    fun references(ofSlot: Int): List<ReferenceItem>
    fun addReference(slot: Int, ref: ReferenceItem): Int
    fun updateReference(slot: Int, index: Int, ref: ReferenceItem): Boolean
    fun removeReference(slot: Int, index: Int): Boolean

    // Link（元素链接，不是正文超链接）
    fun linksOf(slot: Int): List<ElementLink>
    fun addLink(fromSlot: Int, toSlot: Int, label: String = ""): Boolean
    fun removeLink(fromSlot: Int, toSlot: Int): Boolean

    // Concept
    fun allConcepts(): List<ConceptItem>
    fun elementsOfConcept(conceptSlot: Int): List<Int>
    fun setConcept(slot: Int, conceptSlot: Int): Boolean
    fun defaultConcept(): Int
    fun setDefaultConcept(conceptSlot: Int): Boolean
}

// ══════════════════════════════════════════════════════════════
// 4. 统计与负载（G 实现）
// ══════════════════════════════════════════════════════════════

/** 一天的负载 */
data class DayLoad(
    val dayIndex: Int,
    val date: String,
    val items: Int,
    val topics: Int
) {
    val total: Int get() = items + topics
}

/** 复习历史一行 */
data class HistoryRow(
    val row: Int,
    val slot: Int,
    val reps: Int,
    val lapses: Int,
    val whenDate: String,
    val grade: Int,
    val newIntervalMs: Int
)

data class StatsSummary(
    val liveElements: Int,
    val memorized: Int,
    val outstanding: Int,
    val burden: Int,              // Σ(1/interval) × 1000
    val itemBurden: Int,
    val topicBurden: Int,
    val retentionPercent: Double,
    val averageInterval: Double
)

/** 推迟模式 */
enum class PostponeMode { ORIGINAL, FSRS }

data class PostponeParams(
    val delayPercent: Int = 50,
    val minInterval: Int = 1,
    val maxInterval: Int = 36500,
    val priorityLimit: Int = 0,      // 跳过 priority.sub 前 N 个
    val dilute: Boolean = false,
    val mode: PostponeMode = PostponeMode.ORIGINAL,
    val simulate: Boolean = true
)

data class PostponeStats(
    val changed: Int,
    val total: Int,
    val maxChange: Int,
    val burdenBefore: Int,
    val burdenAfter: Int,
    val loadBefore: List<DayLoad>,
    val loadAfter: List<DayLoad>
)

interface StatsAndWorkload {
    fun summary(): StatsSummary
    fun load(days: Int = 30): List<DayLoad>
    fun historyOf(slot: Int): List<HistoryRow>
    fun recentHistory(limit: Int = 100): List<HistoryRow>
    fun scheduleForecast(days: Int = 30): List<DayLoad>
    fun autoPostpone(params: PostponeParams): PostponeStats
}

// ══════════════════════════════════════════════════════════════
// 5. 导入导出（H 实现）
// ══════════════════════════════════════════════════════════════

enum class ImportKind { TEXT, HTML, MARKDOWN, QAFOLDER }

data class ImportRequest(
    val parentSlot: Int,
    val kind: ImportKind,
    val sources: List<String>,      // 文件或目录路径
    val makeTopic: Boolean = true,
    val splitByParagraph: Boolean = false,
    val applyTemplate: String = ""
)

data class ImportReport(
    val ok: Boolean,
    val created: Int,
    val skipped: Int,
    val failed: Int,
    val newSlots: List<Int>,
    val messages: List<String>
)

data class ExportRequest(
    val slots: List<Int>,
    val targetDir: String,
    val format: String,             // "html" / "text" / "xml"
    val includeChildren: Boolean = true
)

data class ExportReport(
    val ok: Boolean,
    val written: Int,
    val targetDir: String,
    val messages: List<String>
)

interface ImportExport {
    fun importItems(req: ImportRequest): ImportReport
    fun exportItems(req: ExportRequest): ExportReport
}

// ══════════════════════════════════════════════════════════════
// 6. 备份与恢复（H 实现）
// ══════════════════════════════════════════════════════════════

data class BackupInfo(
    val path: String,
    val createdAt: Long,
    val sizeBytes: Long,
    val fileCount: Int
)

interface BackupService {
    /** 整集合快照到 [targetDir]（带时间戳子目录） */
    fun backup(targetDir: String): BackupInfo?
    fun listBackups(dir: String): List<BackupInfo>
    /** 从备份恢复（先备份当前状态到 .before-restore） */
    fun restore(backupDir: String): Boolean
    /** 校验集合完整性（contents 自洽 / 注册表链 / 历史行号） */
    fun verify(): List<String>
}

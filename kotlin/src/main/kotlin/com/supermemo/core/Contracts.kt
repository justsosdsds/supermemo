package com.supermemo.core

import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  共享契约 —— 所有模块都对着这些接口写，避免互相等待
 * ═══════════════════════════════════════════════════════════════
 *
 * 分工（写作用域不重叠）：
 *   A(data-core)    → data/  + engine/Collection.kt + engine/CollectionWriter.kt + engine/Registry.kt
 *   B(learning)     → engine/Scheduler.kt + engine/Commands.kt + engine/Extractor.kt
 *                     + engine/Clozer.kt + engine/Priority.kt + engine/Workload.kt
 *   C(desktop-ui)   → ui/   （除 reader/）
 *   D(reader)       → reader/
 *
 * 契约只在本文件里定义。任何一方需要新方法，先在这里加，不要私自改别人的文件。
 */

// ══════════════════════════════════════════════════════════════
// 1. 数据模型（A 负责实现，B/C/D 只读消费）
// ══════════════════════════════════════════════════════════════

/** 元素类型（+0） */
object ElementType {
    const val TOPIC = 0
    const val ITEM = 1
    const val TASK = 2
    const val CONCEPT = 4
}

/** 状态字节（+1） */
object ElementState {
    const val PENDING = 0
    const val SCHEDULED = 1
    const val RETIRED = 2   // Done 之后
    const val FREE = 3
}

/** 只读的元素快照（给 UI 用，不持有原始字节） */
data class ElementView(
    val slot: Int,
    val type: Int,
    val state: Int,
    val title: String,
    val body: String,
    val reps: Int,
    val interval: Int,
    val af: Double,
    val lastRep: Double,        // TDateTime
    val nextRep: Double,        // lastRep + interval
    val forgettingIndex: Int,
    val ordinal: Double,
    val isRetired: Boolean
) {
    val isTopic: Boolean get() = type == ElementType.TOPIC
    val isItem: Boolean get() = type == ElementType.ITEM
}

/** 树节点（给知识树用） */
data class TreeNode(
    val slot: Int,
    val title: String,
    val type: Int,
    val childCount: Int,
    val children: List<TreeNode>
) {
    val isTopic: Boolean get() = type == ElementType.TOPIC
}

/** 队列统计（给状态栏/Workload 用） */
data class QueueStats(
    val liveElements: Int,
    val queueLength: Int,
    val dueTopics: Int,
    val dueItems: Int,
    val todayBurden: Int,
    val dayNumber: Int
)

// ══════════════════════════════════════════════════════════════
// 2. 集合访问接口（A 实现）
// ══════════════════════════════════════════════════════════════

/**
 * 只读集合视图。线程不安全，只在 UI 线程用。
 */
interface CollectionReader {
    val root: String
    val loaded: Boolean
    fun load(): Boolean

    fun element(slot: Int): ElementView?
    fun allSlots(): List<Int>
    fun buildTree(rootSlot: Int = 1): TreeNode
    fun childrenOf(slot: Int): List<Int>
    fun title(slot: Int): String
    fun body(slot: Int): String

    /** 到期元素（按 priority.sub 顺序） */
    fun dueSlots(dayNumber: Int): List<Int>

    /** 队列顺序（priority.sub） */
    fun queue(): List<Int>

    /** 集合第 0 天（TDateTime） */
    fun dayZero(): Double

    /** 今天 = 第几天（0 基，与 workload.dat 一致） */
    fun todayDayIndex(): Int

    fun stats(): QueueStats
}

/**
 * 可写集合。**所有写操作必须走 [transaction]**，保证两阶段提交。
 */
interface CollectionWriter : CollectionReader {
    /**
     * 开一个事务。块内可以多次 put*，块正常结束才落盘；
     * 抛异常则全部回滚（原文件不动）。
     */
    fun <T> transaction(block: TxScope.() -> T): T
}

/** 事务内可用的写操作（对应 Pascal 的 smwrite / smtextreg / smcomponwr） */
interface TxScope {
    /** 读当前事务里的元素原始字节（118 字节） */
    fun elementBytes(slot: Int): ByteArray?
    /** 写元素原始字节 */
    fun putElementBytes(slot: Int, bytes: ByteArray)

    /**
     * 新建元素（对应 smwrite.NewElementRecord + InsertAsLastChild）
     * @return 新槽位；失败返回 0
     */
    fun createElement(
        parentSlot: Int,
        type: Int,
        title: String,
        body: String,
        af: Double = 0.0,
        ordinal: Double = -1.0
    ): Int

    /** 写标题（Text 注册表） */
    fun putTitle(slot: Int, title: String)

    /** 写正文（组件 + Text 注册表） */
    fun putBody(slot: Int, body: String)

    /** 追加历史记录（RepetitionHistory.dat，39 字节） */
    fun appendHistory(
        slot: Int,
        reps: Int,
        lapses: Int,
        whenTdt: Double,
        af: Double,
        grade: Int,
        newIntervalMs: Int
    ): Int   // 返回新的行号（1-based）

    /** 写调度字段 */
    fun putSchedule(slot: Int, reps: Int, interval: Int, af: Double, ratio: Double,
                    lastRep: Double, lastHistoryRow: Int)

    /** 写状态字节 */
    fun putState(slot: Int, state: Int)

    /** repetitions.dat[slot-1] */
    fun putRepetitions(slot: Int, value: Int)

    /** workload.dat 第 dayIndex 天加减 */
    fun bumpWorkload(dayIndex: Int, delta: Int, type: Int)

    /** 把槽位移到 priority.sub 队尾 */
    fun moveToQueueTail(slot: Int)

    /** 确保 priority.sub 与活元素一致（修缺口） */
    fun ensureQueueConsistent()

    /** 标记退役（Done） */
    fun retireElement(slot: Int)

    /**
     * **物理删除**（彻底移除）。
     *
     * 与 [retireElement] 的区别：
     *   · retire   → 只把状态改成 2，数据全留着，可以恢复
     *   · purge    → 从 contents 子链摘下 + 标成死行 + 槽位置空（titleTextId=-1, state=3），
     *                队列里一并移除。**不可恢复**。
     *
     * 不会自动处理子元素 —— 调用方要先决定子元素挂到哪里（[TreeOps] 里做）。
     */
    fun purgeElement(slot: Int)
}

// ══════════════════════════════════════════════════════════════
// 3. 学习操作接口（B 实现）
// ══════════════════════════════════════════════════════════════

/** 一次学习操作的结果 */
data class LearnResult(
    val ok: Boolean,
    val slot: Int,
    val message: String,
    val oldInterval: Int = 0,
    val newInterval: Int = 0,
    val oldAF: Double = 0.0,
    val newAF: Double = 0.0,
    val newSlot: Int = 0        // Extract/Cloze 时的新元素
)

/** 评分档（对应原版五档） */
object Grade {
    const val BAD = 1
    const val FAIL = 2
    const val PASS = 3
    const val GOOD = 4
    const val BRIGHT = 5
}

interface LearningEngine {
    /** Topic 的 Next repetition */
    fun nextRepetition(slot: Int): LearnResult

    /** Item 评分 */
    fun gradeItem(slot: Int, grade: Int): LearnResult

    /** Topic Done（退役） */
    fun doneTopic(slot: Int): LearnResult

    /** Remember：纳入学习，指定初始间隔 */
    fun remember(slot: Int, intervalDays: Int): LearnResult

    /** Reschedule：只改间隔 */
    fun reschedule(slot: Int, intervalDays: Int): LearnResult

    /** Queue：标记 pending */
    fun queue(slot: Int): LearnResult

    /**
     * Extract：把选中的文字摘录成子元素
     * @param selection 正文纯文本的字符偏移（0-based，含头不含尾）
     */
    fun extract(slot: Int, startOffset: Int, endOffset: Int): LearnResult

    /**
     * Cloze：把选中词挖空成 Item 子元素
     */
    fun cloze(slot: Int, startOffset: Int, endOffset: Int): LearnResult
}

// ══════════════════════════════════════════════════════════════
// 4. 阅读器接口（D 实现，C 消费）
// ══════════════════════════════════════════════════════════════

/** 阅读器里的选区（已换算成纯文本字符偏移） */
data class Selection(
    val startChar: Int,
    val endChar: Int,
    val text: String
)

/** 阅读器回调 */
interface ReaderCallbacks {
    fun onSelectionChanged(sel: Selection?)
    fun onLinkClicked(href: String)
    fun onBodyEdited(newBody: String)
}

// ══════════════════════════════════════════════════════════════
// 5. 应用级服务定位（C 实现，把 A/B/D 串起来）
// ══════════════════════════════════════════════════════════════

data class AppState(
    val collectionPath: String?,
    val reader: CollectionWriter?,
    val engine: LearningEngine?,
    val currentSlot: Int,
    val selection: Selection?,
    val statusMessage: String,
    val theme: ThemeMode
)

enum class ThemeMode { LIGHT, DARK, SYSTEM }

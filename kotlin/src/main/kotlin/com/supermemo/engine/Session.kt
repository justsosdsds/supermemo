package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.Grade
import com.supermemo.core.LearnResult
import com.supermemo.core.LearningEngine
import com.supermemo.core.LearningSession
import com.supermemo.core.SessionCard
import com.supermemo.core.SessionProgress
import kotlin.math.floor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  DefaultLearningSession —— 学习会话（Topic + Item 混排，按 priority.sub 出队）
 *  从 uLearnForm.pas 的 SelectDueElements / SortCandidates / LearnSessionStart /
 *  LrnAdvance 与 smelwindlearn.pas 的 LearnSession* 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 队列怎么建（原版 uLearnForm.SelectDueElements，2026-12-03 P10 定稿） ──
 *  1. 只收 **Topic / Item**，跳过空槽、退役（+1 = 2）、旧式 Done（reps=0 且
 *     interval=0 且 +1 <> 0）。新元素（reps = 0、+1 = 0）**收**（AIncludeNew=True）。
 *  2. 到期判据：`dayIndex(lastRep) + interval <= today`；`lastRep = 0` 视为「现在到期」。
 *     注意：这里**不**按到期时间排序 —— 原版 Learn 队列的主键是 priority.sub。
 *  3. 排序（SortCandidates）：priority 位置（不在表里排最后）→ Contents 深度优先序
 *     → reps 多的先 → 槽位小的先。所以 Topic 与 Item 是**混排**的。
 *
 * ── 一张卡的生命周期 ────────────────────────────────────────────────────
 *  · Topic：显示正文 → `nextRepetition()`（Next repetition）/ `doneTopic()`（Done）
 *           → 引擎写盘并把元素挪到 priority.sub 队尾 → 自动 advance。
 *           没有翻面，也没有五档评分。
 *  · Item ：显示问题面 → `revealAnswer()` → 五档 `gradeCurrent(1..5)` →
 *           引擎 `gradeItem()` 写盘 → 自动 advance。
 *  · `skipCurrent()`：只前进、不写数据（原版没有给 Item 的跳过；本移植只给 Topic
 *    的「跳过」入口，语义是「这次先不看，元素仍留在到期队列里」）。
 *
 * ── 与契约的对应 ────────────────────────────────────────────────────────
 *  [start] / [current] / [progress] / [revealAnswer] / [advance] / [isFinished]
 *  来自 `core/Contracts2.kt` 的 [LearningSession]；其余是 UI 需要的扩展方法
 *  （`gradeCurrent` / `nextRepetition` / `doneTopic` / `stats` …）。
 *
 * ── 队列重排（待补） ────────────────────────────────────────────────────
 *  `TxScope2.putQueueOrder` 尚未实现（2026-12-03 时点），所以本类**不重排队列**，
 *  只依赖 `LearningEngine` 内部已有的 `moveToQueueTail`（与 Commands 一致）。
 *  等 A 模块接上 putQueueOrder 后，可以在 endSession 时把「未做的卡」放回队尾。
 *
 * @param clock 毫秒时钟（用时统计 / 测试注入）
 */
class DefaultLearningSession(
    private val reader: CollectionReader,
    private val engine: LearningEngine,
    private val clock: () -> Long = { System.currentTimeMillis() }
) : LearningSession {

    // ── 会话快照（start 时固定，之后不再读 priority.sub） ──
    private var queue: List<Int> = emptyList()
    private var index = 0
    private val reviews = HashMap<Int, ItemReview>()
    private var treeOrderCache: Map<Int, Int>? = null

    // ── 统计 ──
    private var started = false
    private var startedAtMs = 0L
    private var finishedAtMs = 0L
    private var reviewed = 0
    private var skipped = 0
    private var answersShown = 0
    private var topicNextCount = 0
    private var topicDoneCount = 0
    private val gradeCounts = IntArray(Grade.BRIGHT + 1)

    private var lastMessage: String = ""

    // ══════════════════════════════════════════════════════════════════════
    //  LearningSession
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 开会话。[slots] 为空 = 扫全集合的今天的到期元素；非空 = 只保留其中到期的
     * （未到期的会被剔除，见测试 1）。
     *
     * @return true = 至少有一张卡；false = 集合未加载 / 没有到期元素
     */
    override fun start(slots: List<Int>): Boolean {
        resetState()
        if (!reader.loaded) {
            started = false
            lastMessage = "集合未加载，无法开始学习会话"
            return false
        }

        val dayZero = runCatching { reader.dayZero() }.getOrDefault(0.0)
        val today = runCatching { reader.todayDayIndex() }.getOrDefault(0)
        val pool = if (slots.isEmpty()) {
            runCatching { reader.allSlots() }.getOrDefault(emptyList())
        } else {
            slots
        }

        val seen = HashSet<Int>()
        val picked = ArrayList<Int>(pool.size)
        val repsOf = HashMap<Int, Int>()
        for (slot in pool) {
            if (slot <= 0 || !seen.add(slot)) continue
            val view = runCatching { reader.element(slot) }.getOrNull() ?: continue
            if (!isDue(view, dayZero, today)) continue
            picked += slot
            repsOf[slot] = view.reps
        }

        val priorityPos = HashMap<Int, Int>()
        runCatching { reader.queue() }.getOrDefault(emptyList()).forEachIndexed { i, slot ->
            if (!priorityPos.containsKey(slot)) priorityPos[slot] = i + 1
        }
        val treePos = treeOrder()

        queue = picked.sortedWith(
            compareBy<Int> { priorityPos[it] ?: Int.MAX_VALUE }
                .thenBy { treePos[it] ?: Int.MAX_VALUE }
                .thenByDescending { repsOf[it] ?: 0 }
                .thenBy { it }
        )
        index = 0
        started = true
        startedAtMs = clock()
        finishedAtMs = 0L

        if (queue.isEmpty()) {
            finishedAtMs = startedAtMs
            lastMessage = "今天没有到期的元素"
            return false
        }
        lastMessage = "会话开始：${queue.size} 张卡（Topic + Item 混排，按 priority.sub 顺序）"
        return true
    }

    override fun current(): SessionCard? = currentReview()?.card()

    override fun progress(): SessionProgress {
        val total = queue.size
        val done = index.coerceAtMost(total)
        return SessionProgress(
            done = done,
            remaining = (total - done).coerceAtLeast(0),
            total = total,
            currentIndex = index
        )
    }

    /**
     * Item 翻面。Topic 返回 false（没有答案面）；重复调用返回 false。
     */
    override fun revealAnswer(): Boolean {
        val review = currentReview() ?: return false
        if (!review.reveal()) return false
        answersShown++
        return true
    }

    /**
     * 推进到下一张。返回 true = 已经站在新卡上；false = 会话结束（或本来就没卡）。
     * 评分 / Next repetition / Done 成功后会自动调用本方法。
     */
    override fun advance(): Boolean = advanceInternal()

    override fun isFinished(): Boolean = index >= queue.size

    // ══════════════════════════════════════════════════════════════════════
    //  扩展：会话动作（UI 按钮直接调这些，全部真的走 LearningEngine）
    // ══════════════════════════════════════════════════════════════════════

    /** 当前卡是否已经翻面 */
    fun isRevealed(): Boolean = currentReview()?.revealed ?: false

    /** 当前卡是否已经评过分（正常流程下评分即前进，所以通常为 false） */
    fun isGraded(): Boolean = currentReview()?.graded ?: false

    /** 会话是否开始过（start 被调用） */
    fun isStarted(): Boolean = started

    /**
     * Item 五档评分。必须先 [revealAnswer]；成功后自动 [advance]。
     * 失败时返回 `ok=false` 且会话不动（可以重试）。
     */
    fun gradeCurrent(grade: Int): LearnResult {
        val review = currentReview()
            ?: return LearnResult(false, 0, "没有当前卡片（会话已结束或未开始）")
        if (review.type != ElementType.ITEM) {
            return LearnResult(
                false, review.slot,
                "槽位 ${review.slot} 是 Topic；请用 Next repetition / Done，五档评分只给 Item"
            )
        }
        val result = review.grade(engine, grade)
        if (result.ok) {
            gradeCounts[grade] = gradeCounts[grade] + 1
            reviewed++
            lastMessage = result.message
            advanceInternal()
        } else {
            lastMessage = result.message
        }
        return result
    }

    /**
     * Topic 的 Next repetition。成功后自动 advance。
     * Item 调用会被拒绝（原版方向也一样：Item 走评分）。
     */
    fun nextRepetition(): LearnResult {
        val review = currentReview()
            ?: return LearnResult(false, 0, "没有当前卡片（会话已结束或未开始）")
        if (review.type != ElementType.TOPIC) {
            return LearnResult(
                false, review.slot,
                "槽位 ${review.slot} 是 Item；请先显示答案再五档评分"
            )
        }
        val result = engine.nextRepetition(review.slot)
        if (result.ok) {
            topicNextCount++
            reviewed++
            lastMessage = result.message
            advanceInternal()
        } else {
            lastMessage = result.message
        }
        return result
    }

    /** Topic 的 Done（退役）。成功后自动 advance。 */
    fun doneTopic(): LearnResult {
        val review = currentReview()
            ?: return LearnResult(false, 0, "没有当前卡片（会话已结束或未开始）")
        if (review.type != ElementType.TOPIC) {
            return LearnResult(
                false, review.slot,
                "槽位 ${review.slot} 是 Item；Done 只用于 Topic（Item 请用 Retire/Queue，未迁）"
            )
        }
        val result = engine.doneTopic(review.slot)
        if (result.ok) {
            topicDoneCount++
            reviewed++
            lastMessage = result.message
            advanceInternal()
        } else {
            lastMessage = result.message
        }
        return result
    }

    /**
     * 跳过当前卡：只前进，**不碰数据**。元素仍然到期，下次会话还会出现。
     * 原版没有这个按钮（Item 必须评分或 Cancel 结束）；本移植只把它放在 Topic 上。
     */
    fun skipCurrent(): Boolean {
        if (isFinished()) return false
        val slot = currentSlot()
        skipped++
        lastMessage = "已跳过槽位 $slot（不改数据，下次仍会到期）"
        advanceInternal()
        return true
    }

    // ══════════════════════════════════════════════════════════════════════
    //  只读视图（UI 用）
    // ══════════════════════════════════════════════════════════════════════

    fun currentSlot(): Int = queue.getOrNull(index) ?: 0

    fun total(): Int = queue.size

    /** 会话当前的槽位顺序（快照，供 UI / 报告查看） */
    fun queue(): List<Int> = queue.toList()

    fun message(): String = lastMessage

    fun stats(): SessionStats {
        val now = if (finishedAtMs > 0L) finishedAtMs else clock()
        val elapsed = if (!started) 0L else (now - startedAtMs).coerceAtLeast(0L)
        return SessionStats(
            total = queue.size,
            reviewed = reviewed,
            skipped = skipped,
            answersShown = answersShown,
            topicNext = topicNextCount,
            topicDone = topicDoneCount,
            gradeCounts = (Grade.BAD..Grade.BRIGHT).associateWith { gradeCounts[it] },
            elapsedMs = elapsed,
            finished = isFinished()
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  内部
    // ══════════════════════════════════════════════════════════════════════

    private fun resetState() {
        queue = emptyList()
        index = 0
        reviews.clear()
        treeOrderCache = null
        started = false
        startedAtMs = 0L
        finishedAtMs = 0L
        reviewed = 0
        skipped = 0
        answersShown = 0
        topicNextCount = 0
        topicDoneCount = 0
        gradeCounts.fill(0)
        lastMessage = ""
    }

    private fun advanceInternal(): Boolean {
        if (index >= queue.size) return false
        index++
        if (index >= queue.size) {
            finishedAtMs = clock()
            lastMessage = "本次学习会话结束：复习 $reviewed 张，跳过 $skipped 张"
            return false
        }
        return true
    }

    /** 当前卡的 [ItemReview]（带缓存，翻面状态存在里面） */
    private fun currentReview(): ItemReview? {
        val slot = queue.getOrNull(index) ?: return null
        reviews[slot]?.let { return it }
        val view = runCatching { reader.element(slot) }.getOrNull() ?: return null
        val body = runCatching { reader.body(slot) }.getOrDefault("")
        return ItemReview.of(view, body).also { reviews[slot] = it }
    }

    /**
     * Contents 深度优先序（与原版 `FlattenTree` 同口径）：不在树里的元素排最后。
     * 只在 priority.sub 缺元素时用作第二排序键，计算一次。
     */
    private fun treeOrder(): Map<Int, Int> {
        treeOrderCache?.let { return it }
        val order = HashMap<Int, Int>()
        val visited = HashSet<Int>()
        var next = 0
        val root = runCatching {
            when {
                reader.element(1) != null -> 1
                else -> reader.allSlots().firstOrNull() ?: 0
            }
        }.getOrDefault(0)

        if (root > 0) {
            val stack = ArrayDeque<Int>()
            stack.addLast(root)
            while (stack.isNotEmpty()) {
                val slot = stack.removeLast()
                if (slot <= 0 || !visited.add(slot)) continue
                order[slot] = next++
                val kids = runCatching { reader.childrenOf(slot) }.getOrDefault(emptyList())
                for (i in kids.indices.reversed()) stack.addLast(kids[i])
            }
        }
        // 不在树里的元素：按槽位升序补在后面（原版 treeIdx 的 fallback 同理）
        for (slot in runCatching { reader.allSlots() }.getOrDefault(emptyList())) {
            if (!visited.contains(slot)) order[slot] = next++
        }
        treeOrderCache = order
        return order
    }

    companion object {
        private const val DAY_EPS = 1e-9

        /**
         * 原版 `SelectDueElements` 的过滤条件（纯函数，测试直接可用）：
         *  · 类型必须是 Topic / Item；
         *  · 退役（+1 = 2）不收；
         *  · 旧式 Done（reps = 0 且 interval = 0 且 +1 <> 0）不收；
         *  · 到期 = `dayIndex(lastRep) + interval <= today`（lastRep = 0 → 现在到期）。
         *
         * @param dayZero 集合第 0 天（TDateTime）
         * @param todayIndex 今天（0 基，与 workload.dat 一致）
         */
        fun isDue(view: ElementView, dayZero: Double, todayIndex: Int): Boolean {
            if (view.type != ElementType.TOPIC && view.type != ElementType.ITEM) return false
            if (view.isRetired || view.state == ElementState.RETIRED) return false
            if (view.reps <= 0 && view.interval <= 0 && view.state != ElementState.PENDING) {
                return false
            }
            if (view.lastRep <= 0.0) return true
            val lastDay = floor(view.lastRep + DAY_EPS).toInt() -
                floor(dayZero + DAY_EPS).toInt()
            return lastDay + view.interval <= todayIndex
        }
    }
}

/**
 * 一次会话结束后的统计（界面「结束时显示统计」用）。
 *
 * @param reviewed 真正写盘成功的卡数（评分 / Next repetition / Done）
 * @param skipped  跳过（不写盘）的卡数
 * @param answersShown 翻面次数（原版 FAnswersShown）
 * @param gradeCounts 每档评分的张数（键 1..5）
 */
data class SessionStats(
    val total: Int,
    val reviewed: Int,
    val skipped: Int,
    val answersShown: Int,
    val topicNext: Int,
    val topicDone: Int,
    val gradeCounts: Map<Int, Int>,
    val elapsedMs: Long,
    val finished: Boolean
) {
    fun count(grade: Int): Int = gradeCounts[grade] ?: 0

    val bad: Int get() = count(Grade.BAD)
    val fail: Int get() = count(Grade.FAIL)
    val pass: Int get() = count(Grade.PASS)
    val good: Int get() = count(Grade.GOOD)
    val bright: Int get() = count(Grade.BRIGHT)

    /** 五档加起来（应当 = reviewed − topicNext − topicDone） */
    val gradedTotal: Int get() = gradeCounts.values.sum()
}

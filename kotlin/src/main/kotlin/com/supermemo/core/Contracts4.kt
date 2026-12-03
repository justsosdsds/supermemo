package com.supermemo.core

/**
 * ═══════════════════════════════════════════════════════════════
 *  契约扩展 4 —— FSRS 记忆调度层
 * ═══════════════════════════════════════════════════════════════
 *
 * **为什么单独一层**：用户给的三层标准里，第一层「记忆算法」由 FSRS 替代，
 * 而不是替代整个 SuperMemo 学习系统。所以：
 *
 *   第一层 Item 复习间隔 / 稳定性 S / 难度 D / 可提取性 R / 参数优化 → **FSRS**
 *   第二层 Topic 阅读调度 / 阅读完成与退役 / 优先级 / Ordinal / 混合队列 → **原版规则**
 *   第三层 学习管理（Remember/Schedule/Queue/Extract/Cloze）→ **原版业务语义**
 *
 * 阶段 1-5 把原版 SM 的 Item 公式（`AF' = 1.2 + (AF−1.2)×F(grade)`）忠实复刻了，
 * 那是第二层/第三层需要的行为对照。本层是在它**之上**再加一个可切换的 FSRS 实现，
 * 用 `SchedulerMode` 决定 Item 走哪套 —— 原版实现保留不删。
 */

/** Item 走哪套记忆算法 */
enum class SchedulerMode {
    /** 原版 SuperMemo：AF 递推 + ceil(old × AF) */
    SM_ORIGINAL,
    /** FSRS-6：S/D/R 三状态 + 目标保留率反推间隔 */
    FSRS
}

/** FSRS 的卡片状态（21 个参数之外的每卡状态） */
data class FsrsCard(
    val slot: Int,
    /** 稳定性（天）—— 遗忘曲线的时间尺度 */
    val stability: Double,
    /** 难度 [1, 10] —— 越大越难记 */
    val difficulty: Double,
    /** 复习次数（不含首次学习） */
    val reps: Int,
    /** 遗忘次数（评分为 Fail/Bad 的次数） */
    val lapses: Int,
    /** 上次复习的集合日号（0-based，与 workload.dat 一致） */
    val lastReviewDay: Int,
    /** 上次评分的档位 1..4（FSRS 用 1=Again 2=Hard 3=Good 4=Easy） */
    val lastGrade: Int
) {
    val isNew: Boolean get() = reps == 0 && stability <= 0.0
}

/**
 * FSRS 参数集（w[0..20]，FSRS-6 共 21 个）。
 *
 * ⚠ **衰减口径别搞混**（2026-12-03 我在这上面判断错过一次，记下来）：
 *
 * | 版本 | DECAY | FACTOR | 特征 |
 * |---|---|---|---|
 * | **FSRS-6（本工程采用）** | `−w[20]`（默认 −0.1542） | `0.9^(−1/w[20]) − 1` = **0.980346** | 衰减**可训练** |
 * | FSRS-4.5 / 5（旧） | −0.5（固定） | 19/81 = **0.234568** | 衰减固定 |
 *
 * 两套都满足 `R(S, S) = 0.9`，所以**只看这一个性质区分不出来** ——
 * 我就是拿它当唯一判据才判反的。区分方法：看 w[20] 是否参与曲线。
 *
 * 现有 `engine/Priority.kt` 里已经是 FSRS-6 口径：
 * ```
 * const val FSRS_DECAY = -0.1542
 * val FSRS_FACTOR: Double = 0.9.pow(1.0 / FSRS_DECAY) - 1.0   // 0.980346
 * fun fsrsRetrievability(stability, days) = (1 + FSRS_FACTOR * days / stability)^FSRS_DECAY
 * ```
 * 所以 Item 的 FSRS 和 Auto-postpone 的 FSRS 必须用同一套，否则两条路径会漂移。
 *
 * 另外 FSRS-6 与 4.5/5 还有两处差异（本工程按 6 实现）：
 * - **难度更新有线性阻尼**：`D* = D + ΔD·(10−D)/9`（4.5/5 无阻尼）
 * - **同日复习用短时项** w[17]、w[18]、w[19]
 */
data class FsrsParams(val w: DoubleArray) {
    init {
        require(w.size == 21) { "FSRS-6 needs exactly 21 parameters, got ${w.size}" }
    }

    override fun equals(other: Any?): Boolean =
        this === other || (other is FsrsParams && w.contentEquals(other.w))

    override fun hashCode(): Int = w.contentHashCode()

    companion object {
        /** FSRS-6 默认参数（来自 FSRS 官方仓库的 w[0..20]） */
        val DEFAULT = FsrsParams(
            doubleArrayOf(
                0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001,
                1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014,
                1.8729, 0.5425, 0.0912, 0.0658, 0.1542
            )
        )
    }
}

/** 一次复习的结果 */
data class FsrsReview(
    val card: FsrsCard,
    /** 下一次的间隔（天，≥1） */
    val intervalDays: Int,
    /** 复习后的可提取性（0..1） */
    val retrievabilityBefore: Double,
    /** 是否算一次遗忘 */
    val lapsed: Boolean
)

/**
 * FSRS 记忆调度器。
 *
 * 实现在 `engine/Fsrs.kt`（纯函数）+ `engine/FsrsScheduler.kt`（接存储）。
 */
interface FsrsEngine {
    val params: FsrsParams
    /** 目标保留率，默认 0.9 */
    val desiredRetention: Double

    /** 新卡首次学习后的状态（评分 1..4） */
    fun initialCard(slot: Int, grade: Int, todayDay: Int): FsrsCard

    /** 复习一张已有卡，返回新状态 + 间隔 */
    fun review(card: FsrsCard, grade: Int, todayDay: Int): FsrsReview

    /** 可提取性 R(t, S) */
    fun retrievability(stability: Double, elapsedDays: Double): Double

    /** 给定稳定性 + 目标保留率，反推间隔 */
    fun intervalForRetention(stability: Double, retention: Double = desiredRetention): Int

    /** 按当前状态预测「今天复习能记住的概率」（给 UI 显示） */
    fun currentRetrievability(card: FsrsCard, todayDay: Int): Double
}

/** FSRS 状态的持久化（独立文件，不污染原版 118 字节记录） */
interface FsrsStore {
    fun load(slot: Int): FsrsCard?
    fun loadAll(): Map<Int, FsrsCard>
    fun save(card: FsrsCard)
    fun saveAll(cards: Collection<FsrsCard>)
    fun delete(slot: Int)
}

/** 参数优化结果 */
data class FsrsFitReport(
    val ok: Boolean,
    /** 参与拟合的复习记录条数 */
    val reviews: Int,
    /** 参与拟合的卡片数 */
    val cards: Int,
    val beforeLoss: Double,
    val afterLoss: Double,
    /** 拟合出的参数（不 ok 时是原参数） */
    val params: FsrsParams,
    val messages: List<String>
) {
    val improved: Boolean get() = ok && afterLoss < beforeLoss
}

/** 参数拟合器：从复习历史反推 w[0..20] */
interface FsrsOptimizer {
    /**
     * 从集合的 `RepetitionHistory.dat` 拟合参数。
     *
     * @param maxIterations 迭代上限（0 = 用默认上限）
     * @param dryRun true = 只算不写盘
     */
    fun fit(maxIterations: Int = 0, dryRun: Boolean = true): FsrsFitReport
}

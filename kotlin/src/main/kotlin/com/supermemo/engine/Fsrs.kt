package com.supermemo.engine

import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsEngine
import com.supermemo.core.FsrsParams
import com.supermemo.core.FsrsReview
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToLong

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Fsrs —— FSRS-6 记忆算法核心（纯函数，不碰 IO）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 版本：**FSRS-6**（21 个参数 w[0..20]）。
 *
 * 参考来源（2026-12 核对）：
 *   · open-spaced-repetition/fsrs-rs `src/model_v6.rs`（逐函数对照的权威实现）
 *     https://github.com/open-spaced-repetition/fsrs-rs/blob/main/src/model_v6.rs
 *   · fsrs4anki wiki《The Algorithm》FSRS-6 一节
 *     https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm
 *   · ts-fsrs `docs/.../fsrs-6.mdx`（公式与"same-day"分支的说明）
 *
 * ── 口径说明（重要，与任务书原稿的差异） ─────────────────────────────────
 *
 *  1. **衰减是可训练参数，不是常数 −0.5。**
 *     FSRS-6 官方：R(t,S) = (1 + F·t/S)^(−w[20])，F = 0.9^(−1/w[20]) − 1。
 *     默认 w[20] = 0.1542，所以默认 DECAY = −0.1542、FACTOR = 0.980346…
 *     任务书原稿写的 "DECAY=-0.5, FACTOR=19/81" 是 **FSRS-4.5/5 的固定衰减**
 *     （fsrs-rs 里对应 `FSRS5_DEFAULT_DECAY`）。两者都满足 R(S,S)=0.9，
 *     差别只在 t≠S 的曲线上（例：R(2S,S)：FSRS-6 = 0.8459，FSRS-4.5 = 0.818）。
 *     本实现按官方 FSRS-6：w[20] 参与参数拟合，可调。
 *     旧口径常量保留为 [LEGACY_FIXED_DECAY] / [LEGACY_FIXED_FACTOR]，只作对照。
 *
 *  2. **D 更新带线性阻尼（FSRS-6 新增）。**
 *     ΔD = −w[6]·(G−3)；D* = D + ΔD·(10−D)/9；
 *     D' = w[7]·D0(4) + (1−w[7])·D*；最后 clamp 到 [1,10]。
 *     任务书原稿给的 D' = D − w[6](G−3) 是 FSRS-4.5/5 的无阻尼版。
 *
 *  3. **遗忘时的稳定性上限**是 S / e^(w[17]·w[18])（FSRS-6 官方），
 *     不是简单的 min(S', S)。因为 w[17]·w[18] > 0，这个上限天然 < S。
 *
 *  4. **同日复习**（elapsed = 0）走 w[17..19] 的短时公式（FSRS-6 新增）；
 *     [FsrsEngineImpl.enableShortTerm] = false 时退化为"R=1 → S 不变"的旧行为。
 *
 *  5. **R 的连续性**：参考实现 `power_forgetting_curve_scalar` 会先把 t 四舍五入
 *     到整天；本类的 [retrievability] 保持连续定义（测试/UI 需要），
 *     调度路径（[review]）传入的 elapsed 本来就是整数天，所以两者结果一致。
 *
 *  6. **难度均值回归的目标**用**未 clamp 的** D0(4)（参考实现如此），
 *     最终结果才 clamp 到 [1,10]。默认参数下 D0(4) ≈ −4.77。
 *
 *  7. **单位**：S 以"天"为单位；R ∈ (0,1]；D ∈ [1,10]；
 *     间隔取整后 clamp 到 [1, 36500]（参考实现的 S_MAX = 36500）。
 *
 * ── 参数含义 ─────────────────────────────────────────────────────────────
 * ```
 *   w[0..3]   初始稳定性 S0(G)，G=1..4（Again/Hard/Good/Easy）
 *   w[4], w[5] 初始难度 D0(G) = w[4] − e^(w[5]·(G−1)) + 1
 *   w[6]      难度增量系数
 *   w[7]      难度均值回归权重（回归到 D0(4)）
 *   w[8..10]  成功复习的稳定性增长
 *   w[11..14] 遗忘后的稳定性（lapse）
 *   w[15]     Hard 惩罚（G=2）
 *   w[16]     Easy 奖励（G=4）
 *   w[17],w[18],w[19]  同日复习的短时项 + 遗忘稳定性上限
 *   w[20]     遗忘曲线的衰减幅度（本实现 DECAY = −w[20]）
 * ```
 */
object Fsrs {

    /** 算法版本标签（写进报告/日志用） */
    const val ALGORITHM = "FSRS-6"

    /** FSRS-6 的参数个数 */
    const val PARAM_COUNT = 21

    // ── 数值边界（fsrs-rs `simulation.rs` 的 S_MIN / S_MAX / D_MIN / D_MAX） ──
    const val STABILITY_MIN = 0.001
    const val STABILITY_MAX = 36500.0
    const val DIFFICULTY_MIN = 1.0
    const val DIFFICULTY_MAX = 10.0

    // ── 间隔边界（任务书：Round 后 clamp 到 [1, 36500]） ────────────────────
    const val INTERVAL_MIN = 1
    const val INTERVAL_MAX = 36500

    /** FSRS-6 默认的衰减幅度（= 默认参数的 w[20]） */
    const val DEFAULT_DECAY_MAGNITUDE = 0.1542

    /**
     * FSRS-4.5/5 的固定衰减（**旧口径**，仅作对照）。
     * 对应 FACTOR = 0.9^(1/−0.5) − 1 = 19/81。
     */
    const val LEGACY_FIXED_DECAY = -0.5

    /** FSRS-4.5/5 的固定缩放因子 = 19/81 ≈ 0.2345679 */
    val LEGACY_FIXED_FACTOR: Double = 0.9.pow(1.0 / LEGACY_FIXED_DECAY) - 1.0

    // ══════════════════════════════════════════════════════════════════════
    //  遗忘曲线
    // ══════════════════════════════════════════════════════════════════════

    /** 带符号的衰减指数：DECAY = −w[20]（负数） */
    fun decay(params: FsrsParams = FsrsParams.DEFAULT): Double = -params.w[20]

    /** 衰减幅度（正数）：w[20]；供 UI/报告显示 */
    fun decayMagnitude(params: FsrsParams = FsrsParams.DEFAULT): Double = params.w[20]

    /**
     * 缩放因子 F = 0.9^(1/DECAY) − 1，其中 DECAY = −w[20]。
     * 该定义保证 R(S,S) = 0.9（FSRS 的定义性质）。
     */
    fun factor(params: FsrsParams = FsrsParams.DEFAULT): Double {
        val d = decay(params)
        require(d < 0.0) {
            "FSRS-6 decay must be negative (w[20] > 0), got w[20]=${params.w[20]}"
        }
        return 0.9.pow(1.0 / d) - 1.0
    }

    /**
     * 可提取性 R(t, S) = (1 + F·t/S)^DECAY。
     *
     * - t ≤ 0 → 1.0（刚复习完）
     * - S 先 clamp 到 [S_MIN, S_MAX]（与官方 max(S_MIN) 一致；官方另有 S_MAX 夹取）
     * - NaN 输入返回 0.0（防御性；调度路径不会出现）
     *
     * 注意：这里**不把 t 取整**（连续定义，便于 UI 与反函数互验）；
     * 官方参考实现会 Round(t)，但调度路径的 t 本来就是整数天，等价。
     */
    fun retrievability(
        stability: Double,
        elapsedDays: Double,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        if (stability.isNaN() || elapsedDays.isNaN()) return 0.0
        if (elapsedDays <= 0.0) return 1.0
        val s = clampStability(stability)
        return (1.0 + factor(params) * elapsedDays / s).pow(decay(params))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  初始状态
    // ══════════════════════════════════════════════════════════════════════

    /** S0(G) = clamp(w[G−1], S_MIN, S_MAX)，G ∈ 1..4 */
    fun initialStability(
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        requireGrade(grade)
        return params.w[grade - 1].coerceIn(STABILITY_MIN, STABILITY_MAX)
    }

    /**
     * 未 clamp 的初始难度：D0(G) = w[4] − e^(w[5]·(G−1)) + 1。
     * 均值回归用它当目标（参考实现不先 clamp）。
     */
    fun initialDifficultyRaw(
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        requireGrade(grade)
        return params.w[4] - exp(params.w[5] * (grade - 1).toDouble()) + 1.0
    }

    /** 初始难度（clamp 到 [1,10]），G ∈ 1..4 */
    fun initialDifficulty(
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double = initialDifficultyRaw(grade, params).coerceIn(DIFFICULTY_MIN, DIFFICULTY_MAX)

    // ══════════════════════════════════════════════════════════════════════
    //  难度更新（FSRS-6：带线性阻尼 + 均值回归）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * D' = clamp( w[7]·D0(4) + (1−w[7])·D*, 1, 10 )
     *   ΔD = −w[6]·(G−3)
     *   D* = D + ΔD·(10−D)/9          ← FSRS-6 的线性阻尼
     */
    fun nextDifficulty(
        difficulty: Double,
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        requireGrade(grade)
        val d = if (difficulty.isNaN()) DIFFICULTY_MIN
        else difficulty.coerceIn(DIFFICULTY_MIN, DIFFICULTY_MAX)

        val deltaD = -params.w[6] * (grade - 3).toDouble()
        val damped = d + (10.0 - d) / 9.0 * deltaD
        val target = initialDifficultyRaw(4, params)      // 官方：未 clamp 的 D0(4)
        val reverted = params.w[7] * target + (1.0 - params.w[7]) * damped
        return reverted.coerceIn(DIFFICULTY_MIN, DIFFICULTY_MAX)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  稳定性更新
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 成功复习（G ≥ 2）：
     *   S' = S·(1 + e^w[8]·(11−D)·S^(−w[9])·(e^(w[10]·(1−R))−1)·H·E)
     *   H = w[15] if G==2 else 1；E = w[16] if G==4 else 1
     * 结果 clamp 到 [S_MIN, S_MAX]。
     */
    fun stabilityAfterSuccess(
        stability: Double,
        retrievability: Double,
        difficulty: Double,
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        requireGrade(grade)
        require(grade >= 2) { "stabilityAfterSuccess needs grade >= 2 (Got $grade)" }
        val s = clampStability(stability)
        val r = retrievability.coerceIn(0.0, 1.0)
        val d = difficulty.coerceIn(DIFFICULTY_MIN, DIFFICULTY_MAX)

        val hardPenalty = if (grade == 2) params.w[15] else 1.0
        val easyBonus = if (grade == 4) params.w[16] else 1.0
        val increase = exp(params.w[8]) *
            (11.0 - d) *
            s.pow(-params.w[9]) *
            (exp(params.w[10] * (1.0 - r)) - 1.0) *
            hardPenalty * easyBonus
        return (s * (1.0 + increase)).coerceIn(STABILITY_MIN, STABILITY_MAX)
    }

    /**
     * 遗忘（G == 1）：
     *   S_f = w[11]·D^(−w[12])·((S+1)^w[13] − 1)·e^(w[14]·(1−R))
     *   上限 C = S / e^(w[17]·w[18])（FSRS-6 官方；天然 < S）
     *   S' = clamp(min(S_f, C), S_MIN, S_MAX)
     */
    fun stabilityAfterFailure(
        stability: Double,
        retrievability: Double,
        difficulty: Double,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        val s = clampStability(stability)
        val r = retrievability.coerceIn(0.0, 1.0)
        val d = difficulty.coerceIn(DIFFICULTY_MIN, DIFFICULTY_MAX)

        val cap = s / exp(params.w[17] * params.w[18])
        val raw = params.w[11] *
            d.pow(-params.w[12]) *
            ((s + 1.0).pow(params.w[13]) - 1.0) *
            exp(params.w[14] * (1.0 - r))
        return minOf(raw, cap).coerceIn(STABILITY_MIN, STABILITY_MAX)
    }

    /**
     * 同日复习（elapsed = 0，FSRS-6 短时项）：
     *   s_inc = S^(−w[19])·e^(w[17]·(G−3+w[18]))
     *   m = s_inc (G=1) / max(s_inc, 1) (G≥2)
     *   S' = clamp(S·m, S_MIN, S_MAX)
     */
    fun stabilityAfterSameDay(
        stability: Double,
        grade: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        requireGrade(grade)
        val s = clampStability(stability)
        val sinc = exp(params.w[17] * (grade - 3 + params.w[18])) * s.pow(-params.w[19])
        val m = if (grade >= 2) maxOf(sinc, 1.0) else sinc
        return (s * m).coerceIn(STABILITY_MIN, STABILITY_MAX)
    }

    /**
     * 统一入口：按 elapsedDays 选择分支。
     *
     * elapsedDays 先按参考实现四舍五入到整天（负数按 0）：
     *   · t == 0 且 enableShortTerm → [stabilityAfterSameDay]
     *   · G == 1 → [stabilityAfterFailure]
     *   · G ≥ 2 → [stabilityAfterSuccess]
     */
    fun nextStability(
        stability: Double,
        difficulty: Double,
        grade: Int,
        retrievability: Double,
        params: FsrsParams = FsrsParams.DEFAULT,
        elapsedDays: Double = 1.0,
        enableShortTerm: Boolean = true
    ): Double {
        requireGrade(grade)
        val t = if (elapsedDays.isNaN() || elapsedDays <= 0.0) 0L
        else elapsedDays.roundToLong()
        return when {
            enableShortTerm && t == 0L ->
                stabilityAfterSameDay(stability, grade, params)
            grade == 1 ->
                stabilityAfterFailure(stability, retrievability, difficulty, params)
            else ->
                stabilityAfterSuccess(stability, retrievability, difficulty, grade, params)
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  间隔反推
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 连续反函数：I(S, r) = S/F·(r^(1/DECAY) − 1)。
     * 与 [retrievability] 严格互逆（r=0.9 时 I=S）。
     */
    fun intervalExactForRetention(
        stability: Double,
        retention: Double = 0.9,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        require(retention > 0.0 && retention < 1.0) {
            "target retention must be in (0,1), got $retention"
        }
        val s = clampStability(stability)
        return s / factor(params) * (retention.pow(1.0 / decay(params)) - 1.0)
    }

    /**
     * 间隔（天） = Round(I(S, r))，clamp 到 [1, 36500]。
     * 官方参考实现保留小数由调度层取整；这里按任务书直接取整。
     */
    fun intervalForRetention(
        stability: Double,
        retention: Double = 0.9,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Int {
        val raw = intervalExactForRetention(stability, retention, params)
        if (raw.isNaN()) return INTERVAL_MIN
        if (raw <= INTERVAL_MIN.toDouble()) return INTERVAL_MIN
        if (raw >= INTERVAL_MAX.toDouble()) return INTERVAL_MAX
        return raw.roundToLong().toInt().coerceIn(INTERVAL_MIN, INTERVAL_MAX)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  一次复习 / 新卡
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 新卡首次学习后的状态。
     *
     * reps = 1（这是该卡的第一次 FSRS 复习；「首次学习」在本工程里由
     * Remember/Queue 等第三层命令承担，FSRS 只从第一次评分开始记状态）。
     */
    fun initialCard(
        slot: Int,
        grade: Int,
        todayDay: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): FsrsCard {
        requireGrade(grade)
        return FsrsCard(
            slot = slot,
            stability = initialStability(grade, params),
            difficulty = initialDifficulty(grade, params),
            reps = 1,
            lapses = if (grade == 1) 1 else 0,
            lastReviewDay = todayDay,
            lastGrade = grade
        )
    }

    /**
     * 纯函数：复习一张卡，返回新状态 + 间隔。
     *
     * @param grade FSRS 档位 1..4（Again/Hard/Good/Easy），**不是**原版 5 分制
     * @param todayDay 0-based 集合日号（与 workload.dat 一致）
     */
    fun review(
        card: FsrsCard,
        grade: Int,
        todayDay: Int,
        params: FsrsParams = FsrsParams.DEFAULT,
        desiredRetention: Double = 0.9,
        enableShortTerm: Boolean = true
    ): FsrsReview {
        requireGrade(grade)

        // 新卡（契约 isNew：reps == 0 && stability <= 0）
        if (card.isNew) {
            val fresh = initialCard(card.slot, grade, todayDay, params)
            return FsrsReview(
                card = fresh,
                intervalDays = intervalForRetention(fresh.stability, desiredRetention, params),
                retrievabilityBefore = 1.0,
                lapsed = grade == 1
            )
        }

        val elapsed = (todayDay - card.lastReviewDay).toDouble()
        val r = retrievability(card.stability, elapsed, params)
        val nextD = nextDifficulty(card.difficulty, grade, params)
        val nextS = nextStability(
            stability = card.stability,
            difficulty = card.difficulty,            // 用**复习前**的 D（官方如此）
            grade = grade,
            retrievability = r,
            params = params,
            elapsedDays = elapsed,
            enableShortTerm = enableShortTerm
        )
        val next = card.copy(
            stability = nextS,
            difficulty = nextD,
            reps = card.reps + 1,
            lapses = card.lapses + if (grade == 1) 1 else 0,
            lastReviewDay = todayDay,
            lastGrade = grade
        )
        return FsrsReview(
            card = next,
            intervalDays = intervalForRetention(nextS, desiredRetention, params),
            retrievabilityBefore = r,
            lapsed = grade == 1
        )
    }

    /** 预测「今天复习能记住的概率」；新卡没有 FSRS 状态，返回 0.0（UI 用 isNew 区分） */
    fun currentRetrievability(
        card: FsrsCard,
        todayDay: Int,
        params: FsrsParams = FsrsParams.DEFAULT
    ): Double {
        if (card.isNew) return 0.0
        return retrievability(card.stability, (todayDay - card.lastReviewDay).toDouble(), params)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  原版 5 分制 → FSRS 4 档
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 原版评分（Bad=1 / Fail=2 / Pass=3 / Good=4 / Bright=5）→ FSRS 1..4：
     *
     * ```
     *   1 Bad    → 1 Again   原版 Bad/Fail 都走 lapse 分支（R3_F2_JITTER_GRADE §2）
     *   2 Fail   → 1 Again
     *   3 Pass   → 2 Hard    成功但吃力
     *   4 Good   → 3 Good
     *   5 Bright → 4 Easy
     * ```
     *
     * 注意：原版历史行（RepetitionHistory +24）仍写 5 分制的原值；
     * 这里只决定 FSRS 的 S/D 更新用哪一档。
     */
    fun fromSmGrade(smGrade: Int): Int = when (smGrade) {
        1, 2 -> 1
        3 -> 2
        4 -> 3
        5 -> 4
        else -> throw IllegalArgumentException("SM grade must be 1..5, got $smGrade")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  内部工具
    // ══════════════════════════════════════════════════════════════════════

    private fun clampStability(stability: Double): Double {
        if (stability.isNaN()) return STABILITY_MIN
        return stability.coerceIn(STABILITY_MIN, STABILITY_MAX)
    }

    private fun requireGrade(grade: Int) {
        require(grade in 1..4) { "FSRS grade must be 1..4 (Again/Hard/Good/Easy), got $grade" }
    }
}

/**
 * FSRS 的 [FsrsEngine] 实现（纯计算，不依赖 IO；存储由 FsrsScheduler / FsrsStore 负责）。
 *
 * `params` / `desiredRetention` 是 `var`：参数拟合完成后可直接热更新，
 * 下一次 review 立即生效（无需重建对象）。
 */
class FsrsEngineImpl(
    override var params: FsrsParams = FsrsParams.DEFAULT,
    retention: Double = 0.9,
    /** FSRS-6 同日复习项（w[17..19]）；false = 关闭短时分支（t=0 时 S 不变） */
    var enableShortTerm: Boolean = true
) : FsrsEngine {

    override var desiredRetention: Double = retention
        set(value) {
            require(value > 0.0 && value < 1.0) {
                "desiredRetention must be in (0,1), got $value"
            }
            field = value
        }

    init {
        require(retention > 0.0 && retention < 1.0) {
            "desiredRetention must be in (0,1), got $retention"
        }
    }

    /** 当前遗忘曲线衰减（负） */
    fun decay(): Double = Fsrs.decay(params)

    /** 当前遗忘曲线缩放因子 F */
    fun factor(): Double = Fsrs.factor(params)

    override fun initialCard(slot: Int, grade: Int, todayDay: Int): FsrsCard =
        Fsrs.initialCard(slot, grade, todayDay, params)

    override fun review(card: FsrsCard, grade: Int, todayDay: Int): FsrsReview =
        Fsrs.review(
            card = card,
            grade = grade,
            todayDay = todayDay,
            params = params,
            desiredRetention = desiredRetention,
            enableShortTerm = enableShortTerm
        )

    override fun retrievability(stability: Double, elapsedDays: Double): Double =
        Fsrs.retrievability(stability, elapsedDays, params)

    override fun intervalForRetention(stability: Double, retention: Double): Int =
        Fsrs.intervalForRetention(stability, retention, params)

    override fun currentRetrievability(card: FsrsCard, todayDay: Int): Double =
        Fsrs.currentRetrievability(card, todayDay, params)
}

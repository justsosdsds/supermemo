package com.supermemo.engine

import com.supermemo.core.DayLoad
import com.supermemo.core.ElementType
import com.supermemo.core.PostponeMode
import com.supermemo.core.PostponeParams
import com.supermemo.core.TxScope
import kotlin.math.ceil
import kotlin.math.roundToLong
import kotlin.math.sqrt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  PostponeService —— Auto-postpone（ORIGINAL 原版公式 / FSRS 负载调平）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 模块边界：
 *   · [plan] / [planOriginal] / [planFsrs] —— **纯函数**，只吃 [Card] 列表，不读盘；
 *   · [applyToScope] —— 唯一写盘路径，全部在调用方的 `transaction { }` 里；
 *   · [StatsStore.autoPostpone] 负责读元素 + 组装 [Card] + 调 plan/apply。
 *
 * ── 卡数据的读取口径（⚠ 与本仓库写入器的一处落差） ─────────────────────────
 *  原版 `smautopostpone` 的 elapsed 用元素记录 `+0x12`（= 18，上次重复的集合日序号），
 *  FSRS_AUTOPOSTPONE.md §1.3 用「+18 == dayIndex(+20)+1」全覆盖验证过。
 *  但**本仓库的写入器不维护 +18**（`putSchedule` 只写 +12/+16/+28/+34/+20/+40，
 *  新建元素 +18=1、Done 才写 dayIndex+1），所以 Topic 重复过之后 +18 会滞后。
 *  因此读卡时取 **max(+18, dayNumber(+20))**（两者都是同一量的估计，取更近的一次）：
 *     · 纯原版数据里两者恒等 → 行为与原版逐值一致；
 *     · 我们自己写过的数据 +20 更新 → 不会被滞后的 +18 放大 elapsed。
 *  这是本模块唯一一处「偏离原版单字段」的地方，报告里记为已知差异。
 *
 * ── ORIGINAL（原版公式，AUTOPOSTPONE_BALANCE.md §2.5 逐指令核对） ─────────
 * ```
 *   elapsed = max(集合日 − 上次重复日号, +16 interval)        // 0 → 1
 *   d0      = Round(elapsed × (1 + delay%/100)) − elapsed
 *   delta   = clamp(Round(2 × d0 × Sqrt(prio%/100)), min, max)   ← 夹 delta，不是夹结果
 *   new     = elapsed + delta ; ratio = new / elapsed
 *   真推迟（simulate = false）时 delta 再叠一次 §2.7 抖动；Simulate 不加
 *   优先级% = 100 × queueIndex / (queueLength − 1)
 *   写盘：+16 = new、+34 = new/elapsed；不动 +12 / +20 / +18 / +28
 * ```
 *
 * ── FSRS（负载调平） ─────────────────────────────────────────────────────
 * ```
 *   每卡：d0 = max(1, 到期日 − 今天)          （相对今天的天数，1 = 明天）
 *         S  ≈ max(1, interval)                （缺 stability 时的代理，见报告）
 *         dmaxR = 二分求 R(d, S) ≥ RMin 的最大整数 d
 *         dMax  = min(dmaxR, ceil(d0 × (1 + delay%/100)), maxInterval)
 *   目标：min Σ(L_t − L̄)² + γ Σ(δ_i / d0_i)²
 *         δ_i = chosenDay − d0；固定水平线 H ⇒ 等价于 min Σ L_t² + γΣ(...)
 *   算法：① 贪心：按「可推空间 dMax − d0」从小到大，逐卡放到增量代价最小的那天；
 *         ② 局部下降 refine：逐卡尝试 [d0, dMax] 里其它天，接受让总目标下降的移动
 *            （永不上升 ⇒ 最多 #passes 轮必定收敛）
 *   写盘与 ORIGINAL 相同：+16 = daysSinceRep + chosenDay、+34 = new / elapsed（elapsed 口径）
 * ```
 *
 * ── 与优先推迟模块（B 的 [Priority]）的关系 ──────────────────────────────
 *  公式原语（roundHalfEven 语义的 Round / clamp / 抖动 LCG / FSRS 保留率曲线）
 *  全部复用 [Priority] 的实现，避免两套公式漂移；本模块只做「卡集合 → 决策」的
 *  编排与写盘，并把 Skip 条件收窄到 [PostponeParams] 能表达的那几条
 *  （契约里没有 skip interval / skip FI / skip AF / skip postpone 参数，
 *   这几个原版门限默认等于「不启用」，报告里记为已知差异）。
 *
 * ── 契约缺口（2026-12-03 已由 A 补上） ─────────────────────────────────
 *  `TxScope2.putPostponeCounters`（+49 TotalPostpones / +53 RecentPostpones）与
 *  `putOutstanding` / `putOutstandingDay` 都已实现，并有 engine 包内的
 *  `TxScope` 扩展桥（见 CollectionWriter.kt 末尾）。所以真推迟时写：
 *    +16 / +34 / +49 / +53 / repetitions.dat / workload.dat，
 *    外加调用方传进来的 Outstanding 三文件缓存 + `[Learning] Outstanding day`。
 */
object PostponeService {

    /** 契约没有 rMin 参数：FSRS 模式默认要求 R ≥ 0.9 */
    const val DEFAULT_R_MIN = 0.9

    /** 目标函数里「偏移惩罚」的权重 γ */
    const val DEFAULT_GAMMA = 1.0

    /** 局部下降最多跑几轮（每轮一定单调下降，所以必定收敛） */
    const val MAX_REFINE_PASSES = 16

    /** 二分求 dmax 的搜索上限（天）；真实业务上界由 maxInterval 再夹一次 */
    const val FSRS_DAY_CAP = 200_000

    /** 原版 delta > 200 只提示（不夹）；本实现只记录 */
    const val WARN_DELTA = 200

    /** 负载柱状图的默认宽度（天） */
    const val LOAD_DAYS = 30

    // ══════════════════════════════════════════════════════════════════════
    //  数据模型
    // ══════════════════════════════════════════════════════════════════════

    /** 一张候选卡（Auto-postpone 需要的字段，全部来自元素记录） */
    data class Card(
        val slot: Int,
        val type: Int,
        val reps: Int,
        val interval: Int,
        /** 上次重复的**集合日序号**（1-based，0 = 未知） */
        val lastRepDayNumber: Int,
        /** 下次到期日（1-based 绝对日号）= lastRepDayNumber + interval */
        val dueDayNumber: Int,
        val af: Double = 0.0,
        val forgettingIndex: Int = 10,
        val recentPostpones: Int = 0,
        /** priority.sub 里的 1-based 位置（0 = 不在队列） */
        val queuePosition: Int = 0,
        /** 今天是否 outstanding（dilute = false 时只推到期的） */
        val isOutstanding: Boolean = true
    ) {
        val isItem: Boolean get() = type == ElementType.ITEM
        val isTopic: Boolean get() = type == ElementType.TOPIC
    }

    /** 跳过原因（与 Priority.Skip 同名前缀，取值收窄到契约参数能表达的部分） */
    enum class Skip {
        NONE,
        NOT_ITEM_TOPIC,
        NOT_SCHEDULED,
        PRIORITY_LIMIT,
        NOT_DUE,
        NO_DELAY,
        INFEASIBLE
    }

    /** 一张卡的决策结果（纯数据，不写盘） */
    data class Plan(
        val slot: Int,
        val type: Int,
        val oldInterval: Int,
        val newInterval: Int,
        /** ORIGINAL: max(自上次重复以来的天数, interval)；FSRS: 同上（用于 ratio） */
        val elapsed: Int,
        /** ORIGINAL: d0；FSRS: 基线天数（相对今天，1 = 明天） */
        val d0: Int,
        /** 相对基线的推移量（天） */
        val deltaDays: Int,
        /** 目标到期日相对今天的偏移（0 = 今天，1 = 明天） */
        val chosenDay: Int,
        val prioPercent: Double,
        /** FSRS: R(chosenDay, S)；ORIGINAL 恒 1.0（不建模） */
        val retention: Double = 1.0,
        val changed: Boolean = false,
        val over200: Boolean = false,
        val skip: Skip = Skip.NONE,
        val reason: String = ""
    )

    /** ORIGINAL 单步拆解（测试逐项对照用） */
    data class OriginalStep(
        val elapsed: Int,
        val d0: Int,
        val rawDelta: Int,
        val delta: Int,
        val newInterval: Int,
        val ratio: Double
    )

    // ══════════════════════════════════════════════════════════════════════
    //  读卡（元素记录 → Card）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 上次重复的集合日序号：取 max(+18, dayNumber(+20))，都不可用时退回今天。
     * 口径见文件头「卡数据的读取口径」。
     */
    fun lastRepDayNumber(bytes: ByteArray, clock: Commands.Clock, todayDayNumber: Int): Int {
        if (bytes.size < ElementBytes.SIZE) return todayDayNumber
        val by18 = ElementBytes.u16(bytes, 18)
        val by20 = if (ElementBytes.f64(bytes, ElementBytes.OFF_LAST_REP) > 0.0) {
            clock.dayNumberOf(ElementBytes.f64(bytes, ElementBytes.OFF_LAST_REP))
        } else 0
        val a = if (by18 in 1..todayDayNumber) by18 else 0
        val b = if (by20 in 1..todayDayNumber) by20 else 0
        val best = maxOf(a, b)
        return if (best > 0) best else todayDayNumber
    }

    /** 从元素记录构造 [Card]；空槽 / 记录太短返回 null */
    fun cardOf(
        bytes: ByteArray,
        slot: Int,
        clock: Commands.Clock,
        queuePosition: Int = 0,
        todayDayNumber: Int = clock.todayDayNumber
    ): Card? {
        val f = ElementBytes.read(bytes, slot)
        if (f.error != null) return null
        val lastRepDay = lastRepDayNumber(bytes, clock, todayDayNumber)
        // 到期判定与 CollectionStore.dueSlots 同口径：用 +20 换算
        val dueDay = if (f.lastRep > 0.0) {
            clock.dayNumberOf(f.lastRep) + f.interval
        } else {
            todayDayNumber
        }
        return Card(
            slot = slot,
            type = f.type,
            reps = f.reps,
            interval = f.interval,
            lastRepDayNumber = lastRepDay,
            dueDayNumber = dueDay,
            af = f.af,
            forgettingIndex = f.forgettingIndex,
            recentPostpones = 0,
            queuePosition = queuePosition,
            isOutstanding = dueDay <= todayDayNumber
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  统一跳过条件
    // ══════════════════════════════════════════════════════════════════════

    fun skipReason(card: Card, params: PostponeParams, queueLength: Int): Skip {
        if (card.type != ElementType.ITEM && card.type != ElementType.TOPIC) {
            return Skip.NOT_ITEM_TOPIC
        }
        if (card.reps <= 0 && card.interval <= 0) return Skip.NOT_SCHEDULED
        // 契约语义：跳过 priority.sub 前 N 个（最高优先级的那些）
        if (params.priorityLimit > 0 && card.queuePosition in 1..params.priorityLimit) {
            return Skip.PRIORITY_LIMIT
        }
        if (!params.dilute && !card.isOutstanding) return Skip.NOT_DUE
        return Skip.NONE
    }

    fun skipText(skip: Skip, card: Card): String = when (skip) {
        Skip.NONE -> ""
        Skip.NOT_ITEM_TOPIC -> "not an item/topic"
        Skip.NOT_SCHEDULED -> "not scheduled (reps=0 interval=0)"
        Skip.PRIORITY_LIMIT -> "priority limit (position ${card.queuePosition})"
        Skip.NOT_DUE -> "not outstanding today (dilute=false)"
        Skip.NO_DELAY -> "no delay"
        Skip.INFEASIBLE -> "no feasible day under RMin / delay"
    }

    // ══════════════════════════════════════════════════════════════════════
    //  优先级百分比
    // ══════════════════════════════════════════════════════════════════════

    /** 优先级% = 100 × (queuePosition − 1) / (queueLength − 1)；队列只有 1 个时 0 */
    fun priorityPercent(card: Card, queueLength: Int): Double =
        if (card.queuePosition <= 0) 0.0
        else Priority.percentOfPosition(card.queuePosition, queueLength)

    // ══════════════════════════════════════════════════════════════════════
    //  ORIGINAL：纯公式
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 原版公式一步到底：elapsed → d0 → raw delta → 夹取 → new / ratio。
     *
     * 舍入用 [Scheduler.roundHalfEven]（= FreePascal 的 `Round`：`.5` 取偶），
     * 而不是 Kotlin 的 `roundToLong`（`.5` 向上）。二者只在**恰好 .5** 时不同：
     * 例如 elapsed=5、delay=30% → 6.5；FPC Round 给 6（有效），roundToLong 给 7。
     * [Priority.originalD0] 用的是 roundToLong，本模块刻意按 Pascal 语义实现。
     *
     * @param elapsedDays 已经过 max(集合日−上次重复日号, interval) 的 elapsed（≤0 按 1）
     * @param minDelta    delta 下界（夹的是 **delta**，不是 new）
     * @param maxDelta    delta 上界
     */
    fun originalStep(
        elapsedDays: Int,
        delayPercent: Double,
        priorityPercent: Double,
        minDelta: Int,
        maxDelta: Int = 36500
    ): OriginalStep {
        val elapsed = if (elapsedDays <= 0) 1 else elapsedDays
        val d0 = pascalRound(elapsed * (1.0 + delayPercent / 100.0)).toInt() - elapsed
        val p = priorityPercent.coerceIn(0.0, 100.0)
        val rawDelta = pascalRound(2.0 * d0 * sqrt(p / 100.0)).toInt()
        var delta = Priority.clampDelta(rawDelta, minDelta, maxDelta)
        if (delta < 1) delta = 1
        val newInterval = elapsed + delta
        val ratio = newInterval.toDouble() / elapsed
        return OriginalStep(elapsed, d0, rawDelta, delta, newInterval, ratio)
    }

    /** FreePascal `Round`：四舍六入、`.5` 取偶（[Scheduler.roundHalfEven] 的别名） */
    fun pascalRound(x: Double): Long = Scheduler.roundHalfEven(x)

    /**
     * ORIGINAL 决策（纯函数）。
     *
     * @param jitterSeed 非空 = 真推迟，叠 §2.7 抖动（确定性：seed 由调用方给）；
     *                   null = Simulate，**不加抖动**
     */
    fun planOriginal(
        cards: List<Card>,
        params: PostponeParams,
        todayDayNumber: Int,
        queueLength: Int,
        jitterSeed: Long? = null
    ): List<Plan> {
        val out = ArrayList<Plan>(cards.size)
        for (card in cards) {
            val prio = priorityPercent(card, queueLength)
            val skip = skipReason(card, params, queueLength)
            if (skip != Skip.NONE) {
                out.add(
                    Plan(
                        card.slot, card.type, card.interval, card.interval,
                        elapsed = 0, d0 = 0, deltaDays = 0, chosenDay = 0,
                        prioPercent = prio, retention = 1.0,
                        skip = skip, reason = skipText(skip, card)
                    )
                )
                continue
            }
            val elapsed = Priority.originalElapsed(
                todayDayNumber, card.lastRepDayNumber, card.interval
            )
            val step = originalStep(
                elapsed, params.delayPercent.toDouble(), prio,
                params.minInterval, params.maxInterval
            )
            var delta = step.delta
            if (jitterSeed != null && delta >= 1) {
                val (s1, r1) = Priority.delphiRandomNext(jitterSeed and 0xFFFFFFFFL)
                val (_, r2) = Priority.delphiRandomNext(s1)
                delta = Priority.jitterDelta(delta, r1, r2).coerceAtLeast(1)
            }
            val newInterval = elapsed + delta
            val daysSinceRep = (todayDayNumber - card.lastRepDayNumber).coerceAtLeast(0)
            val chosenDay = (newInterval - daysSinceRep).coerceAtLeast(1)
            val changed = newInterval > card.interval
            out.add(
                Plan(
                    slot = card.slot, type = card.type,
                    oldInterval = card.interval, newInterval = newInterval,
                    elapsed = elapsed, d0 = step.d0, deltaDays = delta, chosenDay = chosenDay,
                    prioPercent = prio, retention = 1.0,
                    changed = changed, over200 = delta > WARN_DELTA,
                    skip = if (changed) Skip.NONE else Skip.NO_DELAY,
                    reason = "original: elapsed $elapsed, d0 ${step.d0}, raw ${step.rawDelta}, " +
                        "delta $delta, interval ${card.interval} -> $newInterval, " +
                        "ratio ${"%.4f".format(step.ratio)}"
                )
            )
        }
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  FSRS：保留率曲线 / 二分 dmax
    // ══════════════════════════════════════════════════════════════════════

    /**
     * R(t, S) —— 复用 [Priority.fsrsRetrievability]（FSRS-6 参数：
     * DECAY = −0.1542、FACTOR = 0.9^(1/DECAY) − 1，即 R(S,S) = 0.9）。
     * t 单位＝天，S＝stability（本模块用 interval 代理，见报告）。
     */
    fun retrievability(days: Double, stability: Double): Double =
        Priority.fsrsRetrievability(stability, days)

    /** 二分求「R(d, S) ≥ rMin」的最大整数 d（R 单调递减） */
    fun fsrsMaxDays(stability: Double, rMin: Double): Int {
        if (stability <= 0.0 || stability.isNaN()) return 0
        if (rMin <= 0.0) return FSRS_DAY_CAP
        if (rMin >= 1.0) return 0
        if (retrievability(1.0, stability) < rMin) return 0

        // 指数探测找上界（hi 是第一个不满足的 d，或超过 CAP）
        var lo = 0
        var hi = 1
        while (hi <= FSRS_DAY_CAP && retrievability(hi.toDouble(), stability) >= rMin) {
            lo = hi
            if (hi > FSRS_DAY_CAP / 2) { hi = FSRS_DAY_CAP + 1; break }
            hi *= 2
        }
        if (hi > FSRS_DAY_CAP) {
            // 一直到 CAP 都满足
            if (lo >= FSRS_DAY_CAP || retrievability(FSRS_DAY_CAP.toDouble(), stability) >= rMin) {
                return FSRS_DAY_CAP
            }
            hi = FSRS_DAY_CAP
        }
        // 不变式：R(lo) ≥ rMin、R(hi) < rMin
        while (hi - lo > 1) {
            val mid = (lo + hi) / 2
            if (retrievability(mid.toDouble(), stability) >= rMin) lo = mid else hi = mid
        }
        return lo
    }

    /**
     * FSRS 调平决策（纯函数）。
     *
     * @param rMin  保留率下界（契约没暴露，默认 [DEFAULT_R_MIN]）
     * @param gamma 偏移惩罚权重
     * @param jitterSeed 非空时给真推迟加抖动（与 ORIGINAL 同一套 §2.7）
     */
    fun planFsrs(
        cards: List<Card>,
        params: PostponeParams,
        todayDayNumber: Int,
        queueLength: Int,
        rMin: Double = DEFAULT_R_MIN,
        gamma: Double = DEFAULT_GAMMA,
        jitterSeed: Long? = null
    ): List<Plan> {
        val n = cards.size
        val skips = Array(n) { skipReason(cards[it], params, queueLength) }
        val prios = DoubleArray(n) { priorityPercent(cards[it], queueLength) }

        // ── 基线负载：每张活卡按"当前到期日相对今天的天数"占位（逾期算今天） ──
        val load = HashMap<Int, Int>()
        fun baseOffset(c: Card): Int = (c.dueDayNumber - todayDayNumber).coerceAtLeast(0)
        for (c in cards) {
            if (c.type != ElementType.ITEM && c.type != ElementType.TOPIC) continue
            val k = baseOffset(c)
            load[k] = (load[k] ?: 0) + 1
        }

        data class Cand(
            val idx: Int,
            val card: Card,
            val d0: Int,
            val dMax: Int,
            val stability: Double,
            val prio: Double,
            var day: Int = 0
        )

        val plans = arrayOfNulls<Plan>(n)
        val cands = ArrayList<Cand>()

        for (i in 0 until n) {
            val card = cards[i]
            if (skips[i] != Skip.NONE) {
                plans[i] = Plan(
                    card.slot, card.type, card.interval, card.interval,
                    elapsed = 0, d0 = 0, deltaDays = 0, chosenDay = 0,
                    prioPercent = prios[i], retention = 1.0,
                    skip = skips[i], reason = skipText(skips[i], card)
                )
                continue
            }
            val base = baseOffset(card)
            // 候选卡从基线里撤出来，下面重新分配
            load[base] = (load[base] ?: 1) - 1

            val d0 = base.coerceAtLeast(1)                 // 1 = 明天
            val stability = card.interval.toDouble().coerceAtLeast(1.0)
            val dmaxR = fsrsMaxDays(stability, rMin)
            val dmaxDelay = ceil(d0 * (1.0 + params.delayPercent / 100.0)).toInt()
            var dMax = minOf(dmaxR, dmaxDelay, params.maxInterval)
            if (dMax < d0) {
                // 约束下无解：不动（逾期卡在 RMin=0.9 下常常到这一步）
                plans[i] = Plan(
                    card.slot, card.type, card.interval, card.interval,
                    elapsed = 0, d0 = d0, deltaDays = 0, chosenDay = d0,
                    prioPercent = prios[i], retention = retrievability(d0.toDouble(), stability),
                    skip = Skip.INFEASIBLE,
                    reason = "fsrs: dmaxR=$dmaxR, dmaxDelay=$dmaxDelay, d0=$d0 -> no feasible day"
                )
                continue
            }
            if (dMax > params.maxInterval) dMax = params.maxInterval
            cands.add(Cand(i, card, d0, dMax, stability, prios[i]))
        }

        // ── ① 贪心：可推空间（dMax − d0）小的先放，逐卡选增量代价最小的那天 ──
        val ordered = cands.sortedWith(compareBy({ it.dMax - it.d0 }, { it.card.slot }))
        for (c in ordered) {
            var bestDay = c.d0
            var bestCost = Double.MAX_VALUE
            var d = c.d0
            while (d <= c.dMax) {
                val l = load[d] ?: 0
                val cost = (2.0 * l + 1.0) + gamma * deviationPenalty(d, c.d0)
                if (cost < bestCost - 1e-12) {
                    bestCost = cost
                    bestDay = d
                }
                d++
            }
            c.day = bestDay
            load[bestDay] = (load[bestDay] ?: 0) + 1
        }

        // ── ② 局部下降 refine：逐卡在自己的 [d0, dMax] 里挪到更优的那天 ──
        var passes = 0
        var improved = true
        while (improved && passes < MAX_REFINE_PASSES) {
            improved = false
            passes++
            for (c in ordered) {
                val oldDay = c.day
                load[oldDay] = (load[oldDay] ?: 1) - 1     // 先把自己拿出去
                var bestDay = oldDay
                var bestCost = Double.MAX_VALUE
                var d = c.d0
                while (d <= c.dMax) {
                    val l = load[d] ?: 0
                    val cost = (2.0 * l + 1.0) + gamma * deviationPenalty(d, c.d0)
                    if (cost < bestCost - 1e-12) {
                        bestCost = cost
                        bestDay = d
                    }
                    d++
                }
                if (bestDay != oldDay) improved = true
                c.day = bestDay
                load[bestDay] = (load[bestDay] ?: 0) + 1
            }
        }

        // ── ③ 落成 Plan（newInterval = 自上次重复以来的天数 + chosenDay） ──
        for (c in cands) {
            val card = c.card
            var chosen = c.day
            val daysSinceRep = (todayDayNumber - card.lastRepDayNumber).coerceAtLeast(0)
            var newInterval = (daysSinceRep + chosen).coerceAtLeast(1)
            // 契约里的 minInterval 语义：delta 要么 0、要么 ≥ minInterval
            var delta = newInterval - card.interval
            if (delta in 1 until params.minInterval) {
                val bumped = card.interval + params.minInterval
                if (bumped - daysSinceRep <= c.dMax) {
                    chosen = bumped - daysSinceRep
                    newInterval = bumped
                    delta = params.minInterval
                } else {
                    chosen = daysSinceRep + card.interval
                    newInterval = card.interval
                    delta = 0
                }
            }
            if (jitterSeed != null && delta > 0) {
                val (s1, r1) = Priority.delphiRandomNext(jitterSeed and 0xFFFFFFFFL)
                val (_, r2) = Priority.delphiRandomNext(s1)
                val jd = Priority.jitterDelta(delta, r1, r2).coerceAtLeast(0)
                newInterval = card.interval + jd
                delta = jd
                chosen = (newInterval - daysSinceRep).coerceAtLeast(0)
            }
            val changed = newInterval > card.interval
            val retention = retrievability(chosen.toDouble(), c.stability)
            plans[c.idx] = Plan(
                slot = card.slot, type = card.type,
                oldInterval = card.interval, newInterval = newInterval,
                elapsed = maxOf(daysSinceRep, card.interval), d0 = c.d0,
                deltaDays = delta, chosenDay = chosen,
                prioPercent = c.prio, retention = retention,
                changed = changed, over200 = delta > WARN_DELTA,
                skip = if (changed) Skip.NONE else Skip.NO_DELAY,
                reason = "fsrs: d0=${c.d0}, dMax=${c.dMax}, chosen day $chosen, " +
                    "R=${"%.4f".format(retention)}, interval ${card.interval} -> $newInterval"
            )
        }
        return plans.mapIndexed { i, p ->
            p ?: Plan(
                cards[i].slot, cards[i].type, cards[i].interval, cards[i].interval,
                0, 0, 0, 0, prios[i], 1.0, skip = Skip.INFEASIBLE, reason = "fsrs: not planned"
            )
        }
    }

    private fun deviationPenalty(day: Int, d0: Int): Double {
        if (d0 <= 0) return 0.0
        val x = (day - d0).toDouble() / d0
        return x * x
    }

    // ══════════════════════════════════════════════════════════════════════
    //  统一入口
    // ══════════════════════════════════════════════════════════════════════

    /**
     * @param jitterSeed 非空 = 真推迟（叠抖动）；null = Simulate（不加抖动、不写盘）
     */
    fun plan(
        cards: List<Card>,
        params: PostponeParams,
        todayDayNumber: Int,
        queueLength: Int,
        rMin: Double = DEFAULT_R_MIN,
        gamma: Double = DEFAULT_GAMMA,
        jitterSeed: Long? = null
    ): List<Plan> = when (params.mode) {
        PostponeMode.ORIGINAL ->
            planOriginal(cards, params, todayDayNumber, queueLength, jitterSeed)

        PostponeMode.FSRS ->
            planFsrs(cards, params, todayDayNumber, queueLength, rMin, gamma, jitterSeed)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  统计（before / after）
    // ══════════════════════════════════════════════════════════════════════

    /** Σ(1/interval) × 1000（先加后取整）；[newIntervals] 里的槽位用新值替换 */
    fun burdenOf(cards: List<Card>, newIntervals: Map<Int, Int>): Int {
        var sum = 0.0
        for (c in cards) {
            if (c.type != ElementType.ITEM && c.type != ElementType.TOPIC) continue
            if (c.reps <= 0 && c.interval <= 0) continue
            val iv = newIntervals[c.slot] ?: c.interval
            if (iv < 1) continue
            sum += 1.0 / iv
        }
        return (sum * 1000.0).roundToLong().toInt()
    }

    /**
     * 未来 [days] 天的负载（Item / Topic 分开）。
     *
     * @param newIntervals 槽位 → 新间隔（缺省用卡自己的 interval）
     * @param todayDayNumber 今天的 1-based 日号
     */
    fun loadDays(
        cards: List<Card>,
        todayDayNumber: Int,
        firstDay: Double,
        days: Int = LOAD_DAYS,
        newIntervals: Map<Int, Int> = emptyMap()
    ): List<DayLoad> {
        if (days <= 0) return emptyList()
        val firstDayOnly = Workload.dayOnly(firstDay)
        val items = IntArray(days)
        val topics = IntArray(days)
        for (c in cards) {
            if (c.type != ElementType.ITEM && c.type != ElementType.TOPIC) continue
            if (c.reps <= 0 && c.interval <= 0) continue
            val iv = newIntervals[c.slot] ?: c.interval
            if (iv < 1) continue
            val lastRep = if (c.lastRepDayNumber > 0) c.lastRepDayNumber else todayDayNumber
            var off = (lastRep + iv) - todayDayNumber
            if (off < 0) off = 0
            if (off >= days) continue
            if (c.type == ElementType.ITEM) items[off]++ else topics[off]++
        }
        val todayAbs = firstDayOnly + todayDayNumber - 1
        return (0 until days).map { off ->
            DayLoad(
                dayIndex = todayDayNumber - 1 + off,
                date = Statistics.formatDate(todayAbs + off.toDouble()),
                items = items[off],
                topics = topics[off]
            )
        }
    }

    /** changed 的槽位 → 新间隔 */
    fun newIntervals(plans: List<Plan>): Map<Int, Int> =
        plans.filter { it.changed && it.newInterval > 0 }.associate { it.slot to it.newInterval }

    /**
     * 参与决策的卡数（通过 skip 过滤的那些）。
     * `NO_DELAY` 也算参与（只是算完发现推不动），只有被 skip 掉的不算。
     */
    fun eligibleCount(plans: List<Plan>): Int = plans.count {
        it.skip == Skip.NONE || it.skip == Skip.NO_DELAY
    }

    // ══════════════════════════════════════════════════════════════════════
    //  写盘（唯一副作用出口）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把 changed 的决策写回元素记录。调用方负责放在 `transaction { }` 里。
     *
     * 写的是（AUTOPOSTPONE_BALANCE.md §2.5 / §2.8）：
     *   `+16` = newInterval、`+34` = new/elapsed（ratio）
     *   `+49` TotalPostpones / `+53` RecentPostpones **各 +1**
     *       （`TxScope2.putPostponeCounters`，2026-12-03 由 A 补上）
     *   `repetitions.dat[slot-1]` = 上次重复日号 + newInterval（绝对到期日号）
     *   `workload.dat`：旧到期日 −1、新到期日 +1
     *   `Outstanding*.sub` + `collection.ini [Learning] Outstanding day`
     *       仅当调用方把 [outstanding] / [outstandingDayIndex] 传进来时写
     *       （原版推迟后重建三文件缓存；本层不自己算，避免和读侧口径分叉）
     * **不动**：+12 reps、+18、+20、+28 AF、+40。
     *
     * @param workloadDayCount workload.dat 现有天数；旧到期日超出文件时不 bump
     *                         （免得为历史日期把文件补长）。≤ 0 = 不检查。
     * @param outstanding   推迟之后当天的到期队列（items / topics 分开；null = 不写缓存）
     * @param outstandingDayIndex `collection.ini` 要写的缓存日号（0-based；< 0 = 不写）
     * @return 实际改动的元素数
     */
    fun applyToScope(
        tx: TxScope,
        plans: List<Plan>,
        clock: Commands.Clock,
        workloadDayCount: Int = -1,
        outstanding: Workload.Outstanding? = null,
        outstandingDayIndex: Int = -1
    ): Int {
        var affected = 0
        for (p in plans) {
            if (!p.changed || p.newInterval <= 0) continue
            val bytes = tx.elementBytes(p.slot) ?: continue
            val f = ElementBytes.read(bytes, p.slot)
            if (f.error != null) continue
            // 读到的 interval 与决策时不一致 = 有人改过，跳过（不覆盖别人的写）
            if (f.interval != p.oldInterval) continue
            val elapsed = if (p.elapsed > 0) p.elapsed else 1
            val ratio = p.newInterval.toDouble() / elapsed
            tx.putSchedule(
                slot = p.slot,
                reps = f.reps,
                interval = p.newInterval,
                af = f.af,
                ratio = ratio,
                lastRep = f.lastRep,          // 0 = 别动 +20
                lastHistoryRow = f.lastHistoryRow
            )

            // +49 / +53 推迟计数（原版 smautopostpone 每推一次两个计数都 +1）
            val total = ElementBytes.i32(bytes, OFF_TOTAL_POSTPONES)
            val recent = ElementBytes.i32(bytes, OFF_RECENT_POSTPONES)
            tx.putPostponeCounters(p.slot, total + 1, recent + 1)

            val lastRepDay = if (f.lastRep > 0.0) clock.dayNumberOf(f.lastRep) else clock.todayDayNumber
            tx.putRepetitions(p.slot, lastRepDay + p.newInterval)

            val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
            if (f.interval > 0 && oldDueIndex >= 0 &&
                (workloadDayCount <= 0 || oldDueIndex < workloadDayCount)
            ) {
                tx.bumpWorkload(oldDueIndex, -1, f.type)
            }
            tx.bumpWorkload(clock.todayDayIndex + p.newInterval, 1, f.type)
            affected++
        }
        if (outstanding != null) {
            tx.putOutstanding(outstanding.topics, outstanding.items)
        }
        if (outstandingDayIndex >= 0) {
            tx.putOutstandingDay(outstandingDayIndex)
        }
        return affected
    }

    /** ElementInfo 里 +49 / +53 的偏移（Commands.ElementBytes 没暴露这两个字段） */
    const val OFF_TOTAL_POSTPONES = 49
    const val OFF_RECENT_POSTPONES = 53
}

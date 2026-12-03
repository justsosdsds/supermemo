package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.math.sqrt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Priority —— 优先级队列 + Auto-postpone
 *  从 smpriority.pas + smautopostpone.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── priority.sub 是什么（PRIORITY_POSTPONE_REPORT.md） ────────────────────
 *   `info/priority.sub` = 4 字节小端 int32 数组，元素 id = 槽位号，成员 = 全部活元素：
 *     index 0 = 队首 = 最高优先级；Position = index + 1
 *     **Percent = 100 × index / (总数 − 1)**（总数 ≤ 1 时为 0）
 *   118 字节元素记录里没有优先级字段 —— 优先级就是这张有序表本身，
 *   百分比只是「表里位置 → [0,100]」的线性映射。
 *
 * ── Auto-postpone 两种模式 ───────────────────────────────────────────────
 *   [Mode.ORIGINAL] 原版公式（AUTOPOSTPONE_BALANCE.md §2.5，逐指令核对）：
 *       today   = 集合日序号（1-based）
 *       elapsed = max(today − 元素上次重复日序号, interval)；0 → 1
 *       d0      = Round(elapsed × (1 + delay%/100)) − elapsed
 *       delta   = Round(2 × d0 × Sqrt(优先级百分比 / 100))
 *       delta   = clamp(delta, Min, Max)          ← 夹的是 **delta**，不是结果
 *       delta < 1 → 1；new = elapsed + delta
 *       （原版 delta > 200 只提示不夹；本实现不做提示，只记录）
 *
 *   [Mode.FSRS] FSRS 负载调平（简化实现，见 [fsrsLevel]）：
 *       约束 (C1) R_i(d) ≥ RMin ⇒ d ≤ dmaxR（解析反函数）
 *            (C2) d ≤ ceil(d0 × (1 + delay%/100))
 *            (C3) d ≥ d0
 *       目标：把每天的到期量摊平（贪心：优先放到负载最低的可达日）
 *       写盘 newInterval = 距上次重复天数 + d（与 SM 的「上次 + interval」同构）
 *
 *   两种模式都只改 +16 与 +34，不追加历史、不动 +49/+53（任务书范围）。
 *   原版还会把被推迟元素移出 Outstanding*.sub 并写 postponed.sub —— 契约没有
 *   这两个文件入口，本模块不做（报告里记为已知差异）。
 */
object Priority {

    const val PRIORITY_FILE = "priority.sub"
    /** 原版 postpone 的硬上限（Interval 对话框上限 43800 天） */
    const val MAX_INTERVAL = 43800.0
    /** 原版 delta > 200 只提示（不夹） */
    const val WARN_DELTA = 200

    enum class Mode { ORIGINAL, FSRS }

    /** FSRS-6 的 forgetting-curve 参数（smfsrs：DECAY = −w[20], w[20]=0.1542） */
    const val FSRS_DECAY = -0.1542
    val FSRS_FACTOR: Double = 0.9.pow(1.0 / FSRS_DECAY) - 1.0

    // ══════════════════════════════════════════════════════════════════════
    //  队列位置 ↔ 百分比
    // ══════════════════════════════════════════════════════════════════════

    /** 槽位在队列里的 1-based 位置；不在队列里返回 0 */
    fun positionOf(ids: List<Int>, slot: Int): Int {
        val i = ids.indexOf(slot)
        return if (i < 0) 0 else i + 1
    }

    /** Percent = 100 × (position − 1) / (total − 1)；total ≤ 1 → 0 */
    fun percentOfPosition(position: Int, total: Int): Double {
        if (total <= 1) return 0.0
        val p = position.coerceIn(1, total)
        return 100.0 * (p - 1) / (total - 1)
    }

    /** 百分比 → 1-based 位置 */
    fun positionOfPercent(percent: Double, total: Int): Int {
        if (total <= 1) return 1
        val pct = percent.coerceIn(0.0, 100.0)
        val pos = (pct / 100.0 * (total - 1)).roundToLong().toInt() + 1
        return pos.coerceIn(1, total)
    }

    data class Info(val position: Int, val percent: Double, val total: Int)

    fun info(ids: List<Int>, slot: Int): Info? {
        val pos = positionOf(ids, slot)
        if (pos == 0) return null
        return Info(pos, percentOfPosition(pos, ids.size), ids.size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Spread / Increase / Decrease（纯函数：输入旧队列，输出新队列）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把 [slots] 这批元素在 [minPct, maxPct] 区间里按现有队列顺序均匀重排，
     * 其余元素的相对顺序不动。
     *
     * @return 新队列；参数不成立（成员不在队列 / 区间太窄）时返回 null
     */
    fun spread(
        ids: List<Int>,
        slots: List<Int>,
        minPct: Double,
        maxPct: Double
    ): List<Int>? {
        val n = ids.size
        if (n == 0) return null
        val members = slots.filter { positionOf(ids, it) > 0 }.sortedBy { positionOf(ids, it) }
        val m = members.size
        if (m == 0) return null
        val lo = minOf(minPct, maxPct)
        val hi = maxOf(minPct, maxPct)
        val targets = IntArray(m)
        if (m == 1) {
            targets[0] = positionOfPercent((lo + hi) / 2.0, n)
        } else {
            val span = (hi - lo) / (m - 1)
            for (i in 0 until m) targets[i] = positionOfPercent(lo + span * i, n)
        }
        for (i in 1 until m) if (targets[i] <= targets[i - 1]) targets[i] = targets[i - 1] + 1
        if (targets[m - 1] > n) return null
        return rebuild(ids, members, targets.toList())
    }

    /**
     * Increase / Decrease：把成员的优先级百分比乘上（或除以）[changePercent]，
     * 可选夹到 [minPct, maxPct]，再按新百分比重新落位。
     */
    fun change(
        ids: List<Int>,
        slots: List<Int>,
        increase: Boolean,
        changePercent: Double,
        minPct: Double,
        maxPct: Double,
        limitToRange: Boolean
    ): List<Int>? {
        val n = ids.size
        if (n == 0 || changePercent <= 0.0) return null
        val members = slots.filter { positionOf(ids, it) > 0 }.sortedBy { positionOf(ids, it) }
        val m = members.size
        if (m == 0) return null
        val lo = minOf(minPct, maxPct)
        val hi = maxOf(minPct, maxPct)
        val targets = IntArray(m)
        for (i in 0 until m) {
            var pct = percentOfPosition(positionOf(ids, members[i]), n)
            pct = if (increase) pct * changePercent else pct / changePercent
            pct = if (limitToRange) pct.coerceIn(lo, hi) else pct.coerceIn(0.0, 100.0)
            targets[i] = positionOfPercent(pct, n)
        }
        for (i in 1 until m) if (targets[i] <= targets[i - 1]) targets[i] = targets[i - 1] + 1
        if (targets[m - 1] > n) return null
        return rebuild(ids, members, targets.toList())
    }

    /** 把 [members] 依次放到 1-based 的 [targets] 位置上，其余元素保持相对顺序 */
    private fun rebuild(ids: List<Int>, members: List<Int>, targets: List<Int>): List<Int>? {
        val m = members.size
        if (m == 0 || targets.size != m) return null
        val memberSet = members.toHashSet()
        val out = ArrayList<Int>(ids.size)
        var pos = 0
        var mi = 0
        for (id in ids) {
            if (id in memberSet) continue
            pos++
            while (mi < m && targets[mi] == pos) {
                out.add(members[mi])
                mi++
                pos++
            }
            if (pos > ids.size) return null
            out.add(id)
        }
        pos++
        while (mi < m && targets[mi] == pos) {
            out.add(members[mi])
            mi++
            pos++
        }
        return if (mi == m) out else null
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Auto-postpone：设置 / 卡片 / 决策
    // ══════════════════════════════════════════════════════════════════════

    /** postpone.ini 的一整组设置；默认值 = 原版在没有 postpone.ini 时用的那组 */
    data class PostponeSettings(
        val itemDelay: Double = 20.0,
        val topicDelay: Double = 50.0,
        val itemMinInterval: Int = 1,
        val itemMaxInterval: Int = 50,
        val topicMinInterval: Int = 6,
        val topicMaxInterval: Int = 100,
        val skipItems: Boolean = false,
        val skipTopics: Boolean = false,
        val itemSkipInterval: Int = 500,
        val topicSkipInterval: Int = 800,
        val itemSkipFI: Int = 6,
        val topicSkipAF: Double = 1.01,
        val itemSkipPostpone: Int = 50,
        val topicSkipPostpone: Int = 100,
        val itemPriority: Double = 6.0,
        val topicPriority: Double = 3.0,
        val priorityFlag: Boolean = false,
        val priorityLimit: Int = 50,
        val dilute: Boolean = false,
        val itemModifyByFI: Boolean = true,
        val topicModifyByAF: Boolean = true
    )

    enum class Skip {
        NONE, NOT_ITEM_TOPIC, NOT_SCHEDULED, SKIP_ITEMS, SKIP_TOPICS,
        SKIP_INTERVAL, SKIP_FI, SKIP_AF, SKIP_POSTPONE, PRIORITY_LIMIT, NO_DELAY
    }

    /**
     * 一张候选卡（对应 smautopostpone.TSMAPCard 的必需字段）。
     *
     * @param lastRepDayNumber 上次重复的**收集日序号**（1-based；0 = 未知）
     * @param queuePosition    在 priority.sub 里的 1-based 位置（0 = 不在队列）
     */
    data class Card(
        val slot: Int,
        val type: Int,
        val reps: Int,
        val interval: Int,
        val lastRepDayNumber: Int,
        val af: Double = 0.0,
        val forgettingIndex: Int = 10,
        val recentPostpones: Int = 0,
        val queuePosition: Int = 0,
        val isOutstanding: Boolean = true
    )

    data class Decision(
        val slot: Int,
        val type: Int,
        val oldInterval: Int,
        val newInterval: Int,
        val elapsed: Int,
        val d0: Int,
        val deltaDays: Int,
        val chosenDay: Int,
        val prioPercent: Double,
        val over200: Boolean = false,
        val changed: Boolean = false,
        val skip: Skip = Skip.NONE,
        val reason: String = ""
    )

    // ── 原版纯函数（逐条可对拍） ─────────────────────────────────────────

    /** elapsed = max(today − lastRepDay, interval)；0 → 1 */
    fun originalElapsed(todayDayNumber: Int, lastRepDayNumber: Int, interval: Int): Int {
        var r = todayDayNumber - lastRepDayNumber
        if (r < interval) r = interval
        if (r == 0) r = 1
        return r
    }

    /** d0 = Round(elapsed × (1 + delay%/100)) − elapsed */
    fun originalD0(elapsed0: Int, delayPercent: Double): Int {
        val elapsed = if (elapsed0 <= 0) 1 else elapsed0
        return (elapsed * (1.0 + delayPercent / 100.0)).roundToLong().toInt() - elapsed
    }

    /** delta = Round(2 × d0 × Sqrt(prio%/100))，未夹取；返回 (delta, d0) */
    fun originalDeltaRaw(
        elapsed: Int,
        delayPercent: Double,
        priorityPercent: Double
    ): Pair<Int, Int> {
        val p = priorityPercent.coerceIn(0.0, 100.0)
        val d0 = originalD0(elapsed, delayPercent)
        val delta = (2.0 * d0 * sqrt(p / 100.0)).roundToLong().toInt()
        return delta to d0
    }

    /** 原版夹取顺序：先 > max 夹 max，再 < min 夹 min */
    fun clampDelta(delta: Int, minDelta: Int, maxDelta: Int): Int {
        var d = delta
        if (d > maxDelta) d = maxDelta
        if (d < minDelta) d = minDelta
        return d
    }

    /** §2.6 ReRun：delta = min + Round((max − min) × prio/100) */
    fun reRunDelta(priorityPercent: Double, minDelta: Int, maxDelta: Int): Int {
        val p = priorityPercent.coerceIn(0.0, 100.0)
        return minDelta + ((maxDelta - minDelta) * p / 100.0).roundToLong().toInt()
    }

    /** Delphi LCG（Random）：seed := seed × $08088405 + 1；返回 [0,1) */
    fun delphiRandomNext(seed: Long): Pair<Long, Double> {
        val s = (seed * 0x08088405L + 1L) and 0xFFFFFFFFL
        return s to s / 4294967296.0
    }

    /** §2.7 抖动：(a,b) = (delta×0.5, delta)，返回 Round(delta + a×n/50)，下限 1 */
    fun jitterDelta(delta: Int, random1: Double, random2: Double): Int {
        val c1 = 10.857763300760043
        val c2 = 1.9797936371453138
        val b = delta.toDouble()
        var x = random1.coerceIn(0.0, 0.999999) / 2.0
        if (x >= 0.5) x = 0.4999999
        var n = -c1 * kotlin.math.ln(1.0 - c2 * x)
        if (random2 > 0.5) n = -n
        var a = delta * 0.5
        if (a < 4.0) a = 1.0
        a = minOf(a, b + 4.0).coerceIn(0.0, 100.0)
        var res = b + a * n / 50.0
        if (res < 1.0) res = 1.0
        return res.roundToLong().toInt()
    }

    // ── FSRS 纯函数 ─────────────────────────────────────────────────────

    /** R(t,S) = (1 + FACTOR·t/S)^DECAY  */
    fun fsrsRetrievability(stability: Double, days: Double): Double {
        if (stability <= 0.0 || stability.isNaN() || days <= 0.0) return if (days <= 0.0) 1.0 else 0.0
        return (1.0 + FSRS_FACTOR * days / stability).pow(FSRS_DECAY)
    }

    /** R(d) = RMin 时的最大整数 d（解析反函数；R 单调递减） */
    fun fsrsDaysForRetrievability(stability: Double, retention: Double): Int {
        if (stability <= 0.0 || retention <= 0.0 || retention >= 1.0) return 0
        val d = stability / FSRS_FACTOR * (retention.pow(1.0 / FSRS_DECAY) - 1.0)
        if (d < 0.0 || d.isNaN()) return 0
        return ceil(d).toInt().coerceAtLeast(0)
    }

    // ── 决策：原版公式 ───────────────────────────────────────────────────

    /**
     * 原版公式对一张卡做决策（不写盘）。
     *
     * @param jitter 非空时应用 §2.7 抖动（真推迟才加；Simulate 不加）
     */
    fun decideOriginal(
        card: Card,
        settings: PostponeSettings,
        todayDayNumber: Int,
        queueLength: Int,
        jitter: Pair<Double, Double>? = null
    ): Decision {
        val prioPercent = if (card.queuePosition > 0) {
            percentOfPosition(card.queuePosition, queueLength)
        } else 0.0
        val skip = skipReason(card, settings, queueLength)
        if (skip != Skip.NONE) {
            return Decision(
                card.slot, card.type, card.interval, card.interval,
                elapsed = 0, d0 = 0, deltaDays = 0, chosenDay = 0,
                prioPercent = prioPercent, skip = skip, reason = skipText(skip, card)
            )
        }
        val isItem = card.type == ElementType.ITEM
        var pct = if (isItem) settings.itemDelay else settings.topicDelay
        if (isItem) {
            if (settings.itemModifyByFI) pct = pct * card.forgettingIndex / 10.0
        } else {
            if (settings.topicModifyByAF && card.af > 0.0) pct = pct * card.af / 1.2
        }
        val elapsed = originalElapsed(todayDayNumber, card.lastRepDayNumber, card.interval)
        val (rawDelta, d0) = originalDeltaRaw(elapsed, pct, prioPercent)
        val minD = if (isItem) settings.itemMinInterval else settings.topicMinInterval
        val maxD = if (isItem) settings.itemMaxInterval else settings.topicMaxInterval
        var delta = clampDelta(rawDelta, minD, maxD)
        val over200 = delta > WARN_DELTA
        if (jitter != null) delta = jitterDelta(delta, jitter.first, jitter.second)
        if (delta < 1) delta = 1
        val newInterval = elapsed + delta
        val daysSinceRep = (todayDayNumber - card.lastRepDayNumber).coerceAtLeast(0)
        val chosenDay = (newInterval - daysSinceRep).coerceAtLeast(1)
        val changed = newInterval > card.interval
        return Decision(
            slot = card.slot, type = card.type,
            oldInterval = card.interval, newInterval = newInterval,
            elapsed = elapsed, d0 = d0, deltaDays = delta, chosenDay = chosenDay,
            prioPercent = prioPercent, over200 = over200,
            changed = changed,
            skip = if (changed) Skip.NONE else Skip.NO_DELAY,
            reason = "original: elapsed $elapsed, d0 $d0, delta $delta -> interval $newInterval"
        )
    }

    // ── 决策：FSRS 负载调平 ──────────────────────────────────────────────

    /**
     * FSRS 调平（**简化实现**，文档里明说）：
     *
     *   1. 每张卡的基线 d0 = max(1, 到期日 − 今天)（到期日 = 上次重复日 + interval）
     *   2. 硬上界 dMax = min(dmaxR, ceil(d0 × (1 + delay%/100)))
     *        dmaxR 由 R(d) ≥ [rMin] 解析求出（S ≈ interval，与 smautopostpone 同口径）
     *   3. 目标：把每天的到期量摊平。贪心：按队列顺序，把卡放到
     *      「[d0, dMax] 里负载最小的那天」（同负载取最早）；
     *      容量 capacity > 0 时再加「负载 < capacity」的硬条件
     *   4. newInterval = 距上次重复天数 + d；delta = d − d0
     *
     * 为什么是贪心而不是 Pascal 的二次规划式解法：本移植不引入求解器，
     * 贪心是确定性的、可逐条对拍，而且约束（C1/C2/C3）与原版一致。
     * 与 Pascal 的差异（不是最优点、没算 γ 项）在报告里记为已知差异。
     */
    fun fsrsLevel(
        cards: List<Card>,
        settings: PostponeSettings,
        todayDayNumber: Int,
        queueLength: Int,
        rMin: Double = 0.9,
        capacity: Int = 0,
        jitter: Pair<Double, Double>? = null
    ): List<Decision> {
        val out = ArrayList<Decision>(cards.size)
        val loads = HashMap<Int, Int>()

        data class Pending(
            val idx: Int,
            val card: Card,
            val d0: Int,
            val dMax: Int,
            val delay: Double,
            val prioPercent: Double
        )

        val pending = ArrayList<Pending>()
        for (card in cards) {
            val prioPercent = if (card.queuePosition > 0) {
                percentOfPosition(card.queuePosition, queueLength)
            } else 0.0
            val skip = skipReason(card, settings, queueLength)
            if (skip != Skip.NONE) {
                out.add(
                    Decision(
                        card.slot, card.type, card.interval, card.interval,
                        elapsed = 0, d0 = 0, deltaDays = 0, chosenDay = 0,
                        prioPercent = prioPercent, skip = skip, reason = skipText(skip, card)
                    )
                )
                continue
            }
            val isItem = card.type == ElementType.ITEM
            val delay = if (isItem) settings.itemDelay else settings.topicDelay
            val dueDay = card.lastRepDayNumber + card.interval
            val d0 = (dueDay - todayDayNumber).coerceAtLeast(1)
            val stability = card.interval.toDouble().coerceAtLeast(1.0)
            val dmaxR = fsrsDaysForRetrievability(stability, rMin)
            val dmaxDelay = ceil(d0 * (1.0 + delay / 100.0)).toInt()
            var dMax = minOf(dmaxR, dmaxDelay)
            if (dMax < d0) dMax = d0
            pending.add(Pending(out.size, card, d0, dMax, delay, prioPercent))
            out.add(Decision(0, 0, 0, 0, 0, 0, 0, 0, 0.0))   // 占位，下面按 idx 回填
        }

        // 贪心摊平：按队列顺序（同队列位置 = 同一顺序）
        val ordered = pending.sortedWith(compareBy({ it.card.queuePosition }, { it.card.slot }))
        for (p in ordered) {
            var best = p.d0
            var bestLoad = loads.getOrDefault(best, 0)
            var d = p.d0 + 1
            while (d <= p.dMax) {
                val load = loads.getOrDefault(d, 0)
                if (capacity > 0 && load >= capacity) { d++; continue }
                if (load < bestLoad) { best = d; bestLoad = load }
                d++
            }
            if (capacity > 0 && bestLoad >= capacity && best == p.d0) {
                // 全都满了：退化成不动
                out[p.idx] = Decision(
                    p.card.slot, p.card.type, p.card.interval, p.card.interval,
                    elapsed = 0, d0 = p.d0, deltaDays = 0, chosenDay = p.d0,
                    prioPercent = p.prioPercent, skip = Skip.NO_DELAY,
                    reason = "fsrs: capacity $capacity is full at d0=${p.d0}"
                )
                continue
            }
            loads[best] = bestLoad + 1
            var delta = best - p.d0
            if (jitter != null && delta > 0) {
                delta = jitterDelta(delta, jitter.first, jitter.second).coerceAtLeast(0)
            }
            val day = p.d0 + delta
            val daysSinceRep = (todayDayNumber - p.card.lastRepDayNumber).coerceAtLeast(0)
            val newInterval = daysSinceRep + day
            val changed = newInterval > p.card.interval
            out[p.idx] = Decision(
                slot = p.card.slot, type = p.card.type,
                oldInterval = p.card.interval, newInterval = newInterval,
                elapsed = maxOf(daysSinceRep, p.card.interval), d0 = p.d0,
                deltaDays = delta, chosenDay = day,
                prioPercent = p.prioPercent, changed = changed,
                skip = if (changed) Skip.NONE else Skip.NO_DELAY,
                reason = "fsrs: baseline d0=${p.d0}, dMax=${p.dMax}, chosen day $day, " +
                    "interval ${p.card.interval} -> $newInterval"
            )
        }
        return out
    }

    /** 统一跳过条件（原版 + FSRS 共用） */
    fun skipReason(card: Card, settings: PostponeSettings, queueLength: Int): Skip {
        if (card.type != ElementType.ITEM && card.type != ElementType.TOPIC) {
            return Skip.NOT_ITEM_TOPIC
        }
        if (card.reps <= 0 && card.interval <= 0) return Skip.NOT_SCHEDULED
        val isItem = card.type == ElementType.ITEM
        if (isItem && settings.skipItems) return Skip.SKIP_ITEMS
        if (!isItem && settings.skipTopics) return Skip.SKIP_TOPICS
        if (settings.priorityFlag && card.queuePosition in 1..settings.priorityLimit) {
            return Skip.PRIORITY_LIMIT
        }
        if (!settings.dilute && !card.isOutstanding) return Skip.NOT_SCHEDULED
        if (isItem) {
            if (card.interval > settings.itemSkipInterval) return Skip.SKIP_INTERVAL
            if (card.forgettingIndex < settings.itemSkipFI) return Skip.SKIP_FI
            if (card.recentPostpones >= settings.itemSkipPostpone) return Skip.SKIP_POSTPONE
        } else {
            if (card.interval > settings.topicSkipInterval) return Skip.SKIP_INTERVAL
            if (card.af > 0.0 && card.af < settings.topicSkipAF) return Skip.SKIP_AF
            if (card.recentPostpones >= settings.topicSkipPostpone) return Skip.SKIP_POSTPONE
        }
        return Skip.NONE
    }

    fun skipText(skip: Skip, card: Card): String = when (skip) {
        Skip.NONE -> ""
        Skip.NOT_ITEM_TOPIC -> "not an item/topic"
        Skip.NOT_SCHEDULED -> "not scheduled / not outstanding"
        Skip.SKIP_ITEMS -> "Skip items=1"
        Skip.SKIP_TOPICS -> "Skip topics=1"
        Skip.SKIP_INTERVAL -> "interval ${card.interval} > skip interval"
        Skip.SKIP_FI -> "FI ${card.forgettingIndex} < item skip FI"
        Skip.SKIP_AF -> "A-Factor ${card.af} < topic skip AF"
        Skip.SKIP_POSTPONE -> "recent postpones ${card.recentPostpones} >= skip postpone"
        Skip.PRIORITY_LIMIT -> "priority limit (position ${card.queuePosition})"
        Skip.NO_DELAY -> "no delay"
    }

    /** 统计每天负载（决策后） */
    fun loadHistogram(decisions: List<Decision>): Map<Int, Int> {
        val load = HashMap<Int, Int>()
        for (d in decisions) {
            if (d.changed && d.chosenDay > 0) {
                load[d.chosenDay] = (load[d.chosenDay] ?: 0) + 1
            }
        }
        return load
    }

    /** 负载的总体方差（/N），报告用 */
    fun loadVariance(load: Map<Int, Int>): Double {
        if (load.isEmpty()) return 0.0
        val n = load.keys.max()
        val values = (1..n).map { load[it] ?: 0 }
        val mean = values.average()
        return values.sumOf { (it - mean) * (it - mean) } / values.size
    }

    // ══════════════════════════════════════════════════════════════════════
    //  执行：把决策写回（+16 / +34）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把 [decisions] 里 changed 的那些写回元素记录（+16 interval、+34 新 interval 倍率）。
     *
     * 原版 smautopostpone §2.8 说 +34 写的是**新 interval**（不是倍率），而
     * smpriority.PostponeOneElement 写的是 new/old 倍率 —— 这里按契约字段名
     * `putSchedule(ratio=...)` 的语义写**倍率**（= 与 Scheduler 的 ratio 一致）。
     *
     * @return 实际改动的元素数
     */
    fun applyPostpone(
        writer: CollectionWriter,
        decisions: List<Decision>,
        clock: Commands.Clock
    ): Int {
        var affected = 0
        for (d in decisions) {
            if (!d.changed || d.newInterval <= 0) continue
            if (d.newInterval.toDouble() > MAX_INTERVAL) continue
            try {
                writer.transaction {
                    val bytes = elementBytes(d.slot) ?: return@transaction
                    val f = ElementBytes.read(bytes, d.slot)
                    if (f.error != null) return@transaction
                    val ratio = if (f.interval > 0) d.newInterval.toDouble() / f.interval else 1.0
                    putSchedule(
                        slot = d.slot,
                        reps = f.reps,
                        interval = d.newInterval,
                        af = f.af,
                        ratio = ratio,
                        lastRep = f.lastRep,
                        lastHistoryRow = f.lastHistoryRow
                    )
                    val lastRepDay = if (f.lastRep > 0.0) {
                        clock.dayNumberOf(f.lastRep)
                    } else clock.todayDayNumber
                    putRepetitions(d.slot, lastRepDay + d.newInterval)
                    val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
                    if (f.interval > 0 && oldDueIndex >= 0) {
                        bumpWorkload(oldDueIndex, -1, f.type)
                    }
                    bumpWorkload(clock.todayDayIndex + d.newInterval, 1, f.type)
                    affected++
                }
            } catch (_: Exception) {
                // 单张失败不影响其余；调用方可以从返回值看出改了几张
            }
        }
        return affected
    }

    /**
     * 从元素记录构造调度用的 [Card]（读侧便捷函数）。
     *
     * @param queuePosition 1-based 位置，0 = 不在队列
     * @param clock 用来把 +20 的 TDateTime 换算成集合日序号（1-based）
     */
    fun cardOf(
        bytes: ByteArray,
        slot: Int,
        queuePosition: Int,
        clock: Commands.Clock,
        isOutstanding: Boolean = true,
        recentPostpones: Int = 0
    ): Card? {
        val f = ElementBytes.read(bytes, slot)
        if (f.error != null) return null
        return Card(
            slot = slot,
            type = f.type,
            reps = f.reps,
            interval = f.interval,
            lastRepDayNumber = if (f.lastRep > 0.0) clock.dayNumberOf(f.lastRep) else 0,
            af = f.af,
            forgettingIndex = f.forgettingIndex,
            recentPostpones = recentPostpones,
            queuePosition = queuePosition,
            isOutstanding = isOutstanding
        )
    }
}

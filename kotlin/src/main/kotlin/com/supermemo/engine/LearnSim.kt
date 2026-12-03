package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import com.supermemo.data.TDateTime
import kotlin.math.floor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  学习过程模拟（uSimDlg 25h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 「如果我每天按某个上限复习、每天再学 N 张新卡，未来 D 天每天的负担会怎样？」
 *
 * ── 和 Pascal 参考实现的关系（**诚实的偏差**）────────────────────────────
 * `uSimDlg.pas` 的模型用的是集合自带的 **alg17 稳定性矩阵**
 * （`Collection.StabilityIncrease(Ridx,Sidx,Didx)`，21×21×21 插值），
 * 不是 `Scheduler` 的两套公式。本工程没有解析出 alg17 矩阵，
 * 所以这里按**任务书要求**用真实 [Scheduler] 推进：
 *   · Item：`Scheduler.itemRepeat(interval, af, grade)`（AF 用评分前的值算间隔）
 *   · Topic：`Scheduler.topicRepeat(interval, af)`（J = +1，原版确定性口径）
 * 这不是逐位复刻 Pascal 的模拟曲线，报告里单列；但每一步都真的调用
 * 已经过 390 项基线验证的调度公式，不是自造模型。
 *
 * ── 输入 ─────────────────────────────────────────────────────────────────
 *   · days        模拟天数（原版 15 年 = 5475 天）
 *   · dailyLimit  每天最多复习/学习多少张（原版 `RepsPerDay`，默认 200）
 *   · newPerDay   每天补多少张新卡（原版策略「Learn new items」= 用剩余预算；
 *                 这里给显式上限，0 = 只复习已排程的）
 *   · gradeWeights 1..5 档的权重（如 1/1/3/4/1 = 10%/10%/30%/40%/10%）
 *   · explicitGrades 非空时直接循环使用这串评分（测试用，保证确定性）
 *
 * ── 输出 ─────────────────────────────────────────────────────────────────
 * 每一天：到期数 / 实复习数 / 新卡数 / 积压 / 总负担（= 复习 + 新卡）。
 * 模拟**纯内存**，不写集合一个字节。
 */
object LearnSim {

    /** 原版 `SIM_MAX`：模拟里最多建 20000 张卡。 */
    const val MAX_CARDS = 20_000

    /** 没有集合 / 没有元素时用的默认 A-Factor：两个默认值 (1.2 + 3.92) / 2。 */
    const val DEFAULT_AF = 2.56

    data class Params(
        val days: Int = 365,
        val dailyLimit: Int = 200,
        val newPerDay: Int = 0,
        /** grade 1..5 的权重；全 0 时按均分处理 */
        val gradeWeights: List<Int> = listOf(1, 1, 3, 4, 1),
        /** 非空时按顺序循环使用这些评分（测试用） */
        val explicitGrades: List<Int> = emptyList(),
        /** 新卡的起始 A-Factor；null = 用集合里活元素的平均 AF */
        val initialAf: Double? = null,
        val seed: Long = 19L
    ) {
        fun normalized(): Params = copy(
            days = days.coerceIn(1, 100_000),
            dailyLimit = dailyLimit.coerceIn(1, 100_000),
            newPerDay = newPerDay.coerceIn(0, 100_000),
            gradeWeights = (if (gradeWeights.size == 5) gradeWeights else listOf(1, 1, 3, 4, 1))
                .map { it.coerceAtLeast(0) },
            explicitGrades = explicitGrades.map { it.coerceIn(Grade.BAD, Grade.BRIGHT) }
        )
    }

    /** 模拟里的一张卡（可变；只在内存里）。 */
    data class Card(
        val slot: Int,
        val type: Int,
        var interval: Int,
        var af: Double,
        /** 0 基集合日号 */
        var dueDay: Int,
        /** 是否在模拟期间新学 */
        val isNew: Boolean = false
    )

    /** 一天的模拟结果。 */
    data class DayStats(
        val day: Int,
        /** 当天开始时应复习的卡（含积压） */
        val due: Int,
        /** 实际复习的卡（受 dailyLimit 限制） */
        val reviewed: Int,
        val newCards: Int,
        /** 排不下的到期卡数（顺延到明天） */
        val backlog: Int,
        /** 复习 + 新卡 */
        val burden: Int
    )

    data class Result(
        val params: Params,
        val days: List<DayStats>,
        val cards: Int,
        val totalReviews: Int,
        val totalNew: Int,
        /** grade 1..5 各出现多少次（下标 1..5 有效） */
        val gradeCounts: IntArray,
        val averageAf: Double,
        val messages: List<String>
    ) {
        val maxBurden: Int get() = days.maxOfOrNull { it.burden } ?: 0
        val totalBurden: Int get() = days.sumOf { it.burden }
        val averageDue: Double
            get() = if (days.isEmpty()) 0.0 else days.sumOf { it.due }.toDouble() / days.size
        val peakDay: Int get() = days.maxByOrNull { it.burden }?.day ?: 0
    }

    // ══════════════════════════════════════════════════════════════════════
    //  从集合取初始卡
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 集合里当前所有已排程的 Topic/Item → 模拟初始卡。
     * 逾期卡把 `dueDay` 夹到 0（今天），与原版「按到期日排队」一致。
     */
    fun fromCollection(reader: CollectionReader?): List<Card> {
        if (reader == null) return emptyList()
        val today = runCatching { reader.todayDayIndex() }.getOrDefault(0)
        val out = ArrayList<Card>()
        for (slot in reader.allSlots()) {
            val e = runCatching { reader.element(slot) }.getOrNull() ?: continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.isRetired) continue
            if (e.interval < 1) continue
            if (e.lastRep < 100.0) continue
            val dueDay = runCatching { TDateTime.dayIndex(e.lastRep, reader.dayZero()) + e.interval }
                .getOrDefault(0)
            out += Card(
                slot = slot,
                type = e.type,
                interval = e.interval,
                af = if (e.af > 0.0) e.af else defaultAf(e.type),
                dueDay = dueDay.coerceAtLeast(0)
            )
        }
        // 逾期久的先复习（模拟里与原版「按到期顺序」一致）
        out.sortWith(compareBy<Card> { it.dueDay }.thenBy { it.slot })
        return out
    }

    private fun defaultAf(type: Int): Double =
        if (type == ElementType.ITEM) Scheduler.ITEM_AF_BASE else Scheduler.TOPIC_DEFAULT_AF

    /** 集合里活元素的平均 AF（等价 uSimDlg.FormCreate 的 `FAf` 口径）。 */
    fun averageAf(reader: CollectionReader?): Double {
        if (reader == null) return DEFAULT_AF
        var sum = 0.0
        var n = 0
        for (slot in reader.allSlots()) {
            val e = runCatching { reader.element(slot) }.getOrNull() ?: continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.isRetired) continue
            if (e.af > 0.0) {
                sum += e.af
                n++
            }
        }
        return if (n > 0) sum / n else DEFAULT_AF
    }

    // ══════════════════════════════════════════════════════════════════════
    //  单步：用 Scheduler 推进一张卡
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 一次复习后的（interval, AF）。Item 用五档评分；Topic 没有评分，
     * `grade` 只用于记统计（公式走 `topicRepeat`，J = +1）。
     */
    fun review(type: Int, interval: Int, af: Double, grade: Int): Pair<Int, Double> {
        return if (type == ElementType.ITEM) {
            val r = Scheduler.itemRepeat(interval, af, grade)
            r.newInterval to r.newAF
        } else {
            val r = Scheduler.topicRepeat(interval, af, jitter = Scheduler.TOPIC_JITTER_MIN)
                ?: return interval to af
            r.newInterval to r.newAF
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  主循环
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 跑完整个模拟。纯内存，不碰磁盘。
     *
     * @param reader 传 null 时不能从集合取卡；此时 [cards] 必须自己给（测试用）。
     */
    fun simulate(
        reader: CollectionReader?,
        params: Params = Params(),
        cards: List<Card>? = null
    ): Result {
        val p = params.normalized()
        val working = ArrayList<Card>(cards ?: fromCollection(reader))
        val messages = ArrayList<String>()
        val avgAf = p.initialAf ?: averageAf(reader)
        messages += "初始卡 ${working.size} 张；每天上限 ${p.dailyLimit}；" +
            "新卡/天 ${p.newPerDay}；模拟 ${p.days} 天"
        messages += "新卡 A-Factor = ${"%.3f".format(avgAf)}（集合活元素均值，无元素时 $DEFAULT_AF）"
        messages += "公式：Item=itemRepeat / Topic=topicRepeat（真实 Scheduler，非 alg17 矩阵）"

        val picker = GradePicker(p)
        val gradeCounts = IntArray(6)
        val days = ArrayList<DayStats>(p.days)
        var totalReviews = 0
        var totalNew = 0

        for (day in 0 until p.days) {
            // 1) 到期卡：按（到期日, 槽位）排队 —— 逾期久的先做
            val due = working.filter { it.dueDay <= day }
                .sortedWith(compareBy<Card> { it.dueDay }.thenBy { it.slot })
            val reviewed = minOf(due.size, p.dailyLimit)
            for (i in 0 until reviewed) {
                val c = due[i]
                val grade = picker.next()
                val (iv, af) = review(c.type, c.interval, c.af, grade)
                c.interval = iv
                c.af = af
                c.dueDay = day + iv
                gradeCounts[grade]++
                totalReviews++
            }

            // 2) 新卡：用当天剩余预算（原版 Learn new items 策略）
            var newToday = 0
            if (p.newPerDay > 0) {
                val budget = (p.dailyLimit - reviewed).coerceAtLeast(0)
                val want = minOf(p.newPerDay, budget, MAX_CARDS - working.size)
                repeat(want) {
                    working += Card(
                        slot = MAX_CARDS + working.size + 1,
                        type = ElementType.ITEM,
                        interval = 1,
                        af = avgAf,
                        dueDay = day + 1,
                        isNew = true
                    )
                    newToday++
                }
                totalNew += newToday
            }

            days += DayStats(
                day = day,
                due = due.size,
                reviewed = reviewed,
                newCards = newToday,
                backlog = due.size - reviewed,
                burden = reviewed + newToday
            )
        }

        return Result(
            params = p,
            days = days,
            cards = working.size,
            totalReviews = totalReviews,
            totalNew = totalNew,
            gradeCounts = gradeCounts,
            averageAf = avgAf,
            messages = messages
        )
    }

    /**
     * 确定性评分发生器。
     *
     * 给了 [Params.explicitGrades] 就循环那串；否则按权重把
     * 「1 重复 w1 次、2 重复 w2 次 …」展开成一圈，每次取下一个。
     * 展开而不是随机：同样输入永远得到同样输出，便于测试与截图。
     */
    class GradePicker(params: Params) {
        private val p = params.normalized()
        private val cycle: List<Int> = if (p.explicitGrades.isNotEmpty()) {
            p.explicitGrades
        } else {
            val w = p.gradeWeights
            if (w.sum() <= 0) listOf(1, 2, 3, 4, 5)
            else buildList {
                for (g in 1..5) repeat(w[g - 1]) { add(g) }
            }
        }
        private var cursor = 0

        fun next(): Int {
            val g = cycle[cursor % cycle.size]
            cursor++
            return g.coerceIn(Grade.BAD, Grade.BRIGHT)
        }

        fun reset() {
            cursor = 0
        }

        /** 一个完整周期的评分分布（给 UI 展示「实际用了什么分布」）。 */
        fun cycleGrades(): List<Int> = cycle
    }

    /** 评分权重 → 百分比（UI 显示用；总权重 ≤ 0 时返回均分 20%）。 */
    fun gradePercents(weights: List<Int>): List<Double> {
        val w = if (weights.size == 5) weights.map { it.coerceAtLeast(0) } else listOf(1, 1, 3, 4, 1)
        val total = w.sum()
        return if (total <= 0) List(5) { 20.0 } else w.map { it * 100.0 / total }
    }
}

package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import kotlin.math.floor
import kotlin.math.roundToLong

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Workload —— 负载 / 到期队列
 *  从 smworkload.pas + smoutstanding.pas + smderived.pas + uWorkload.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── info/workload.dat（8 字节/天，无文件头） ──────────────────────────────
 * ```
 *   +0  u16  该日到期的 Item 数
 *   +2  u16  该日到期的 Topic 数
 *   +4  u32  未用/遗留（原版恒 0）
 * ```
 *   **第 0 条记录 = 集合首日**（= ElementInfo.dat 第 1 条记录的 `+20` 取整），
 *   所以第 d 条记录属于「首日 + d 天」。原版只在末尾增长、不足时补零。
 *   新鲜集合固定 72 字节 = 9 条。
 *
 * ── burden（uWorkload.pas，与 stats/burden.dat 逐值一致） ───────────────
 * ```
 *   itemBurden  = round(Σ 1/interval over live Items  × 1000)
 *   topicBurden = round(Σ 1/interval over live Topics × 1000)
 *   burden      = round((Σitem + Σtopic) × 1000)      ← 先加再取整
 * ```
 *   EXTEST 实测：1667 / 4667 / 6333（stats/burden.dat 逐值一致）。
 *   注意「先加再取整」与「两个已取整的值相加」会差 1，别写错。
 *
 * ── Outstanding 重建（smoutstanding.pas 的 IsOutstandingToday） ─────────
 *   live 元素、Topic/Item、**不是 Done**（status=2）、已排程（reps ≥ 1 或 interval ≥ 1）、
 *   且
 * ```
 *   nextDay = trunc(dayOnly(lastRep) − firstDay) + 1 + interval      (1-based 日号)
 *   lastRep <= 1（无日期）→ due today
 *   due  ⇔  nextDay <= 今天的日号
 * ```
 *   顺序 = priority.sub 顺序；priority.sub 里缺的活元素按槽位升序补到队尾
 *   （原版维护命令「Reset FI vs priority record」的行为）。
 *
 *   ⚠️ 原版还有一条「不早于 Last Day」的下界，本移植**故意不实现**：
 *   要求「到期材料一条都不漏」，对每天打开的集合与原版产出相同集合。
 *
 * ── 日号口径 ─────────────────────────────────────────────────────────────
 *   [ElementSchedule.lastRep] 是 Delphi TDateTime；[firstDay] 是集合首日 TDateTime。
 *   本文件里 `dayNumber` 一律是 **1-based 集合日号**（首日 = 1），
 *   而 `dayIndex`（workload.dat 的下标）是 **0-based**。两者差 1，函数名会写明。
 */
object Workload {

    const val DAY_SIZE = 8
    const val MIN_DAYS = 9
    const val MAX_COUNT = 65535
    private const val EPS = 1e-9

    /** 一条 workload.dat 记录 */
    data class Day(val items: Int, val topics: Int, val unused: Long = 0L) {
        val count: Int get() = items + topics

        companion object {
            val ZERO = Day(0, 0, 0L)
        }
    }

    /**
     * 一个元素里本模块需要的最小快照（免得 B 依赖 A 的 118 字节记录类）。
     *
     * @param lastRep 上次重复时刻（Delphi TDateTime；0 = 无）
     * @param state   Contracts.ElementState
     */
    data class ElementSchedule(
        val slot: Int,
        val type: Int,
        val state: Int,
        val reps: Int,
        val interval: Int,
        val lastRep: Double
    )

    data class Burden(val itemBurden: Int, val topicBurden: Int, val totalBurden: Int)

    data class PredictedDay(val dayIndex: Int, val items: Int, val topics: Int) {
        val count: Int get() = items + topics
    }

    data class Outstanding(val items: List<Int>, val topics: List<Int>) {
        val all: List<Int> get() = items + topics
        val count: Int get() = items.size + topics.size
    }

    data class DueCheck(val due: Boolean, val nextDayNumber: Int, val reason: String)

    // ══════════════════════════════════════════════════════════════════════
    //  日期换算
    // ══════════════════════════════════════════════════════════════════════

    /** TDateTime → 整数天（Delphi 的 Int()），带 1e-9 底噪容差 */
    fun dayOnly(tdt: Double): Int = floor(tdt + EPS).toInt()

    /** 0-based 天数：tdt 相对首日 */
    fun dayIndexOf(tdt: Double, firstDay: Double): Int = dayOnly(tdt) - dayOnly(firstDay)

    /** 1-based 集合日号：首日 = 1 */
    fun dayNumberOf(tdt: Double, firstDay: Double): Int = dayIndexOf(tdt, firstDay) + 1

    /** 今天的 1-based 日号（= smworkload.CollectionDayNumber 的公式，Midnight shift 归零） */
    fun collectionDayNumber(today: Double, firstDay: Double): Int =
        dayNumberOf(today, firstDay).coerceAtLeast(1)

    // ══════════════════════════════════════════════════════════════════════
    //  workload.dat 编解码
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 解析 workload.dat 字节流。
     * @return 记录列表；长度不是 8 的整数倍时返回 null（原版拒绝操作，不静默截断）
     */
    fun parse(bytes: ByteArray): List<Day>? {
        if (bytes.size % DAY_SIZE != 0) return null
        val n = bytes.size / DAY_SIZE
        return (0 until n).map { i ->
            val off = i * DAY_SIZE
            Day(
                items = u16(bytes, off),
                topics = u16(bytes, off + 2),
                unused = u32(bytes, off + 4)
            )
        }
    }

    fun encode(days: List<Day>): ByteArray {
        val out = ByteArray(days.size * DAY_SIZE)
        for (i in days.indices) {
            val off = i * DAY_SIZE
            putU16(out, off, days[i].items)
            putU16(out, off + 2, days[i].topics)
            putU32(out, off + 4, days[i].unused)
        }
        return out
    }

    /**
     * 给第 [dayIndex]（0-based）天的 Item/Topic 计数加 [delta]（可负）。
     * 天数不够时补零追加；计数夹在 [0, 65535]。纯内存。
     *
     * @param type 0 = Topic（落 +2），1 = Item（落 +0）
     */
    fun bump(days: MutableList<Day>, dayIndex: Int, delta: Int, type: Int) {
        if (delta == 0 || dayIndex < 0) return
        while (days.size <= dayIndex) days.add(Day.ZERO)
        val old = days[dayIndex]
        val isItem = type == ElementType.ITEM
        val v = (if (isItem) old.items else old.topics) + delta
        val clamped = v.coerceIn(0, MAX_COUNT)
        days[dayIndex] = if (isItem) old.copy(items = clamped) else old.copy(topics = clamped)
    }

    /** 今天那一条记录的计数（dayIndex 0-based） */
    fun todayCount(days: List<Day>, todayDayIndex: Int): Int =
        days.getOrNull(todayDayIndex)?.count ?: 0

    private fun u16(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or ((b[off + 1].toInt() and 0xFF) shl 8)

    private fun u32(b: ByteArray, off: Int): Long =
        (b[off].toLong() and 0xFF) or
            ((b[off + 1].toLong() and 0xFF) shl 8) or
            ((b[off + 2].toLong() and 0xFF) shl 16) or
            ((b[off + 3].toLong() and 0xFF) shl 24)

    private fun putU16(b: ByteArray, off: Int, v: Int) {
        val x = v.coerceIn(0, 0xFFFF)
        b[off] = (x and 0xFF).toByte()
        b[off + 1] = ((x ushr 8) and 0xFF).toByte()
    }

    private fun putU32(b: ByteArray, off: Int, v: Long) {
        for (i in 0..3) b[off + i] = ((v ushr (8 * i)) and 0xFF).toByte()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  burden
    // ══════════════════════════════════════════════════════════════════════

    /**
     * burden = Σ(1/interval) × 1000（Item / Topic 分开，总量先加再取整）。
     * 只统计：活元素（slot > 0）、Topic/Item、interval ≥ 1、已排程（reps ≥ 1 或 interval ≥ 1）。
     */
    fun burden(elements: List<ElementSchedule>): Burden {
        var sumItems = 0.0
        var sumTopics = 0.0
        for (e in elements) {
            if (e.slot <= 0) continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.interval < 1) continue
            if (e.reps <= 0 && e.interval <= 0) continue
            val w = 1.0 / e.interval
            if (e.type == ElementType.ITEM) sumItems += w else sumTopics += w
        }
        return Burden(
            itemBurden = (sumItems * 1000.0).roundToLong().toInt(),
            topicBurden = (sumTopics * 1000.0).roundToLong().toInt(),
            totalBurden = ((sumItems + sumTopics) * 1000.0).roundToLong().toInt()
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  未来负载预测
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 从元素自己算未来 [days] 天的负载（Pascal PredictWorkload 的等价物）：
     * `next = dayOnly(lastRep) + interval`，按「相对今天的天数」分桶。
     *
     * @param today 今天 TDateTime（0 = 用 firstDay？不，这里必须显式给）
     */
    fun predict(
        elements: List<ElementSchedule>,
        firstDay: Double,
        today: Double,
        days: Int
    ): List<PredictedDay> {
        if (days <= 0) return emptyList()
        val todayDay = dayOnly(if (today > 0.0) today else firstDay)
        val out = MutableList(days) { PredictedDay(it, 0, 0) }
        for (e in elements) {
            if (e.slot <= 0) continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.interval < 1) continue
            if (e.lastRep <= 0.0) continue
            val next = dayOnly(e.lastRep) + e.interval
            val off = next - todayDay
            if (off < 0 || off >= days) continue
            out[off] = if (e.type == ElementType.ITEM) {
                out[off].copy(items = out[off].items + 1)
            } else {
                out[off].copy(topics = out[off].topics + 1)
            }
        }
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  到期判定 / Outstanding 重建
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 一个元素在今天（[dayNumber]，1-based）是否 outstanding。
     * 判定顺序与 smoutstanding.EvaluateSlot 一致。
     */
    fun evaluateDue(e: ElementSchedule, firstDay: Double, dayNumber: Int): DueCheck {
        if (e.slot < 1) return DueCheck(false, 0, "out of range")
        if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) {
            return DueCheck(false, 0, "dropslot (element not a topic/item)")
        }
        if (e.state == ElementState.RETIRED) {
            return DueCheck(false, 0, "retired (status=2 Done)")
        }
        if (e.reps <= 0 && e.interval <= 0) {
            return DueCheck(
                false, 0,
                if (e.state == ElementState.PENDING) "pending (reps=0 interval=0 status=0)"
                else "retired (reps=0 interval=0)"
            )
        }
        val nextDay = if (e.lastRep < 1.0) 1 else {
            dayOnly(e.lastRep) - dayOnly(firstDay) + 1 + e.interval
        }
        return if (nextDay <= dayNumber) {
            DueCheck(true, nextDay, "due nextDay=$nextDay today=$dayNumber")
        } else {
            DueCheck(false, nextDay, "future nextDay=$nextDay today=$dayNumber")
        }
    }

    /**
     * 重建今天的到期队列（不写文件）。
     *
     * @param elements    全部元素快照（没有空槽）
     * @param priorityOrder priority.sub 的顺序（槽位列表；缺的活元素会被补到队尾）
     * @param dayNumber   今天的 1-based 日号
     */
    fun rebuildOutstanding(
        elements: List<ElementSchedule>,
        priorityOrder: List<Int>,
        firstDay: Double,
        dayNumber: Int
    ): Outstanding {
        val bySlot = elements.filter { it.slot > 0 }.associateBy { it.slot }
        val order = ArrayList<Int>(bySlot.size)
        val seen = HashSet<Int>()
        for (id in priorityOrder) {
            if (id in bySlot && seen.add(id)) order.add(id)
        }
        // priority.sub 里缺的活元素按槽位升序补到队尾
        bySlot.keys.sorted().forEach { if (seen.add(it)) order.add(it) }

        val items = ArrayList<Int>()
        val topics = ArrayList<Int>()
        for (slot in order) {
            val e = bySlot[slot] ?: continue
            if (evaluateDue(e, firstDay, dayNumber).due) {
                if (e.type == ElementType.ITEM) items.add(slot) else topics.add(slot)
            }
        }
        return Outstanding(items, topics)
    }

    /** 便捷：今天有多少 Item / Topic 到期 */
    fun dueCounts(
        elements: List<ElementSchedule>,
        priorityOrder: List<Int>,
        firstDay: Double,
        dayNumber: Int
    ): Pair<Int, Int> {
        val q = rebuildOutstanding(elements, priorityOrder, firstDay, dayNumber)
        return q.items.size to q.topics.size
    }

    // ══════════════════════════════════════════════════════════════════════
    //  汇总
    // ══════════════════════════════════════════════════════════════════════

    data class Summary(
        val liveElements: Int,
        val liveItems: Int,
        val liveTopics: Int,
        val burden: Burden,
        val dueItems: Int,
        val dueTopics: Int,
        val todayBurden: Int,
        val dayNumber: Int
    )

    /** 一次性把 burden / 到期数 / 今日 workload 汇总出来（状态栏用） */
    fun summarize(
        elements: List<ElementSchedule>,
        priorityOrder: List<Int>,
        workloadDays: List<Day>,
        firstDay: Double,
        todayDayNumber: Int
    ): Summary {
        val live = elements.filter { it.slot > 0 }
        val q = rebuildOutstanding(live, priorityOrder, firstDay, todayDayNumber)
        return Summary(
            liveElements = live.size,
            liveItems = live.count { it.type == ElementType.ITEM },
            liveTopics = live.count { it.type == ElementType.TOPIC },
            burden = burden(live),
            dueItems = q.items.size,
            dueTopics = q.topics.size,
            todayBurden = todayCount(workloadDays, todayDayNumber - 1),
            dayNumber = todayDayNumber
        )
    }
}

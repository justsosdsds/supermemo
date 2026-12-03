package com.supermemo.engine

import com.supermemo.core.DayLoad
import com.supermemo.core.ElementType
import com.supermemo.core.HistoryRow
import com.supermemo.data.TDateTime

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Statistics —— 统计读取 + 纯函数（不碰 UI、不写盘）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 数据来源（全部实测，见 WORKLOAD_QUEUE_REPORT.md §5 / R3_WORKLOAD_FINISH.md）：
 *
 * ── `stats/<name>.dat` = 按天 int32 数组，4 字节/天，index 0 = 集合第 0 天 ──
 * ```
 *   burden.dat        round(Σ1/interval over 活 Item+Topic) × 1000   （先加后取整）
 *   itemburden.dat    Item 侧 ×1000
 *   topicburden.dat   Topic 侧 ×1000
 *   memorized.dat     已记住元素数（累计）
 *   total.dat         元素总数
 *   outstanding.dat   未完成总数（按需增长；长度常常短于 burden.dat）
 *   retention.dat     当天保留率 ×**10000**（9000 = 0.9）—— 不是 ×1000
 *   time.dat          当天学习时间（4B/天 int32，单位未定；R3 未定论）
 *   time.tim          12B/条 (startUnixSec, endUnixSec, u32=0)
 *   fi.dat            遗忘指数 ×1000
 * ```
 *  ⚠ 本文件只**读**这些文件；burden 一律用元素记录现算（与 Pascal 侧逐值一致，
 *    EXTEST = 6333 = 1667 + 4667），`stats/` 下的 .dat 只作为历史序列读取。
 *
 * ── `info/RepetitionHistory.dat` = 39 字节/条 ───────────────────────────────
 * ```
 *   +0  i32 槽位号      +4 u16 reps        +6 u16 lapses      +8 u16 marker(1)
 *   +10 f64 when(TDateTime)                +18 6B AF(Real48)
 *   +24 u8  评分（Item 1..5 / Topic Next=10 / Done=11 / Forget=12）
 *   +25 u16 新间隔 ×1000（实测 EXTEST 里是 65535 = 未记录）
 *   +27 按元素固定的常量
 * ```
 *  槽位号为 0 的行是**空行**（追加过又清掉 / 模板残留），统计时跳过。
 *
 * ── `info/workload.dat` = 8 字节/天（编解码在 [Workload]） ────────────────
 *  记录 #0 = 集合第 0 天，记录 #d = 第 d 天（0-based）。文件长度就是"已记账的天数"，
 *  原版只在末尾增长、不足时补零。**它不是"从今天开始的未来 N 天"**：
 *  EXTEST 只有 9 条、而今天是第 11 天，所以 [workloadCalendar] 返回的是文件自己的
 *  日历窗口（9 条全部落在过去）。"未来 N 天"由 [forecast] 按元素间隔现算。
 */
object Statistics {

    /** `stats/<name>.dat` 一个值是 4 字节 int32 */
    const val STAT_VALUE_SIZE = 4

    /** 一条 RepetitionHistory 记录 39 字节 */
    const val HISTORY_ROW_SIZE = 39

    // RepetitionHistory 字段偏移
    const val HIST_SLOT = 0
    const val HIST_REPS = 4
    const val HIST_LAPSES = 6
    const val HIST_MARKER = 8
    const val HIST_WHEN = 10
    const val HIST_AF = 18
    const val HIST_GRADE = 24
    const val HIST_NEW_INTERVAL = 25
    const val HIST_FLAGS = 27

    /** retention.dat 的缩放：值 = round(R × 10000)（9000 = 0.9） */
    const val RETENTION_SCALE = 10000.0

    // ══════════════════════════════════════════════════════════════════════
    //  stats/<name>.dat
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 解析 `stats/<name>.dat`：小端 int32 数组，4 字节/天，index 0 = 集合第 0 天。
     * 尾部凑不满 4 字节时忽略那几个字节（原版也不会读到）。
     */
    fun parseStats(bytes: ByteArray): List<Int> {
        val n = bytes.size / STAT_VALUE_SIZE
        val out = ArrayList<Int>(n)
        for (i in 0 until n) out.add(i32(bytes, i * STAT_VALUE_SIZE))
        return out
    }

    /** 序列最后一个值（空序列 = 0）。官方语义：这是**最近一天**的快照。 */
    fun lastValue(series: List<Int>): Int = series.lastOrNull() ?: 0

    /** retention.dat → 0..100 的百分比（9000 → 90.0） */
    fun retentionPercent(series: List<Int>): Double =
        lastValue(series) / (RETENTION_SCALE / 100.0)

    // ══════════════════════════════════════════════════════════════════════
    //  burden / 平均间隔
    // ══════════════════════════════════════════════════════════════════════

    /**
     * burden = Σ(1/interval) × 1000，Item / Topic 分开、总量**先加后取整**。
     * 直接委托 [Workload.burden]（B 模块已与 Pascal 逐值对拍：EXTEST 1667/4667/6333）。
     */
    fun burden(elements: List<Workload.ElementSchedule>): Workload.Burden = Workload.burden(elements)

    /** 已排程的活 Topic+Item 的平均间隔（天）；没有元素时 0.0 */
    fun averageInterval(elements: List<Workload.ElementSchedule>): Double {
        var sum = 0L
        var n = 0
        for (e in elements) {
            if (e.slot <= 0) continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.interval < 1) continue
            sum += e.interval
            n++
        }
        return if (n == 0) 0.0 else sum.toDouble() / n
    }

    /** 记忆数（现算）：已排程的活 Topic+Item（reps ≥ 1 或 interval ≥ 1） */
    fun scheduledCount(elements: List<Workload.ElementSchedule>): Int =
        elements.count {
            it.slot > 0 &&
                (it.type == ElementType.TOPIC || it.type == ElementType.ITEM) &&
                (it.reps >= 1 || it.interval >= 1)
        }

    /**
     * 到期数（现算）：与 [Workload.rebuildOutstanding] 同口径
     * （活元素、Topic/Item、不是 Done、已排程、`dayIndex(lastRep)+interval ≤ 今天`）。
     *
     * 为什么不直接用 `stats/outstanding.dat`：那是**历史快照数组**，长度按需增长。
     * EXTEST 里它只有 2 天 [0, 5]，而今天实际到期 10 个 —— 两者不是同一个量。
     */
    fun outstandingCount(
        elements: List<Workload.ElementSchedule>,
        priorityOrder: List<Int>,
        firstDay: Double,
        todayDayNumber: Int
    ): Int = Workload.rebuildOutstanding(elements, priorityOrder, firstDay, todayDayNumber).count

    // ══════════════════════════════════════════════════════════════════════
    //  RepetitionHistory.dat
    // ══════════════════════════════════════════════════════════════════════

    /** 全部历史行（行号 1-based；空行也会返回，slot = 0） */
    fun historyRows(bytes: ByteArray): List<HistoryRow> {
        val n = bytes.size / HISTORY_ROW_SIZE
        val out = ArrayList<HistoryRow>(n)
        for (i in 0 until n) {
            val off = i * HISTORY_ROW_SIZE
            val whenTdt = f64(bytes, off + HIST_WHEN)
            out.add(
                HistoryRow(
                    row = i + 1,
                    slot = i32(bytes, off + HIST_SLOT),
                    reps = u16(bytes, off + HIST_REPS),
                    lapses = u16(bytes, off + HIST_LAPSES),
                    whenDate = if (whenTdt > 0.0) formatDateTime(whenTdt) else "",
                    grade = bytes[off + HIST_GRADE].toInt() and 0xFF,
                    // +25 原样：原版存 新间隔×1000；EXTEST 里 65535 = 未记录
                    newIntervalMs = u16(bytes, off + HIST_NEW_INTERVAL)
                )
            )
        }
        return out
    }

    /** 某个槽位的历史（行号保持文件里的原行号） */
    fun historyOf(rows: List<HistoryRow>, slot: Int): List<HistoryRow> =
        rows.filter { it.slot == slot }

    /** 最近 [limit] 条**非空行**（按行号升序返回，空行 slot = 0 不算） */
    fun recentHistory(rows: List<HistoryRow>, limit: Int): List<HistoryRow> {
        if (limit <= 0) return emptyList()
        val nonEmpty = rows.filter { it.slot > 0 }
        if (nonEmpty.size <= limit) return nonEmpty
        return nonEmpty.subList(nonEmpty.size - limit, nonEmpty.size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  workload.dat（文件自己的日历窗口）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把 `info/workload.dat` 读成 [DayLoad] 列表（**文件窗口**，不是"从今天起"）。
     *
     * `dayIndex` = 0-based 集合日号（= 文件里的记录下标），
     * `date` = dayZero + dayIndex。
     *
     * @param maxDays 最多取前多少条（≤ 0 = 全部）
     */
    fun workloadCalendar(bytes: ByteArray, firstDay: Double, maxDays: Int = 0): List<DayLoad> {
        val days = Workload.parse(bytes) ?: return emptyList()
        val n = if (maxDays <= 0) days.size else minOf(maxDays, days.size)
        val base = Workload.dayOnly(firstDay)
        return (0 until n).map { d ->
            DayLoad(
                dayIndex = d,
                date = formatDate(base + d.toDouble()),
                items = days[d].items,
                topics = days[d].topics
            )
        }
    }

    /**
     * 今天之后 [days] 天的负载预测（Pascal `PredictWorkload` 的等价物）：
     * `next = dayOnly(lastRep) + interval`，按"相对今天的天数"分桶。
     *
     * 逾期元素（next ≤ 今天）**全部落进 day 0**（今天必须学），
     * 这样柱状图的"今天"就是真实积压量 —— 这一点与 [Workload.predict] 不同
     * （那边直接把逾期元素丢掉，适合"未来新增负载"）。
     *
     * @param firstDay 集合第 0 天（TDateTime，取整）
     * @param today    今天（TDateTime；≤ 0 时退回 firstDay）
     */
    fun forecast(
        elements: List<Workload.ElementSchedule>,
        firstDay: Double,
        today: Double,
        days: Int
    ): List<DayLoad> {
        if (days <= 0) return emptyList()
        val firstDayOnly = Workload.dayOnly(firstDay)
        val todayDay = Workload.dayOnly(if (today > 0.0) today else firstDay)
        val todayIndex = todayDay - firstDayOnly
        val items = IntArray(days)
        val topics = IntArray(days)
        for (e in elements) {
            if (e.slot <= 0) continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.interval < 1) continue
            if (e.reps <= 0 && e.interval <= 0) continue
            val next = if (e.lastRep > 0.0) Workload.dayOnly(e.lastRep) + e.interval else todayDay
            var off = next - todayDay
            if (off < 0) off = 0
            if (off >= days) continue
            if (e.type == ElementType.ITEM) items[off]++ else topics[off]++
        }
        return (0 until days).map { off ->
            DayLoad(
                dayIndex = todayIndex + off,
                date = formatDate(firstDayOnly + todayIndex + off.toDouble()),
                items = items[off],
                topics = topics[off]
            )
        }
    }

    /**
     * 把一组"到期绝对日号"折成未来 [days] 天的负载直方图（postpone 的 before/after 用）。
     *
     * @param dueDays 1-based 绝对日号（可以重复、可以逾期）
     */
    fun histogram(dueDays: List<Int>, todayDayNumber: Int, firstDay: Double, days: Int): List<DayLoad> {
        if (days <= 0) return emptyList()
        val firstDayOnly = Workload.dayOnly(firstDay)
        val todayDay = firstDayOnly + todayDayNumber - 1
        val items = IntArray(days)
        for (due in dueDays) {
            var off = due - todayDayNumber
            if (off < 0) off = 0
            if (off >= days) continue
            items[off]++
        }
        return (0 until days).map { off ->
            DayLoad(
                dayIndex = (todayDayNumber - 1) + off,
                date = formatDate(todayDay + off.toDouble()),
                items = items[off],
                topics = 0
            )
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  日期格式化
    // ══════════════════════════════════════════════════════════════════════

    /** TDateTime → "yyyy-MM-dd"（无时间部分） */
    fun formatDate(tdt: Double): String {
        if (tdt <= 0.0) return ""
        return runCatching { TDateTime.toJavaDate(tdt).toLocalDate().toString() }.getOrDefault("")
    }

    /** TDateTime → "yyyy-MM-dd HH:mm" */
    fun formatDateTime(tdt: Double): String {
        if (tdt <= 0.0) return ""
        return runCatching {
            val dt = TDateTime.toJavaDate(tdt)
            String.format(
                "%04d-%02d-%02d %02d:%02d",
                dt.year, dt.monthValue, dt.dayOfMonth, dt.hour, dt.minute
            )
        }.getOrDefault("")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  小端读写
    // ══════════════════════════════════════════════════════════════════════

    fun i32(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or
            ((b[off + 1].toInt() and 0xFF) shl 8) or
            ((b[off + 2].toInt() and 0xFF) shl 16) or
            ((b[off + 3].toInt() and 0xFF) shl 24)

    fun u16(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or ((b[off + 1].toInt() and 0xFF) shl 8)

    fun f64(b: ByteArray, off: Int): Double = java.lang.Double.longBitsToDouble(
        (0 until 8).fold(0L) { acc, i -> acc or ((b[off + i].toLong() and 0xFF) shl (8 * i)) }
    )
}

package com.supermemo.engine

import com.supermemo.core.HistoryRow
import com.supermemo.data.TDateTime
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  RepHistory —— 复习历史 / 重复模拟 / 重复排序 / 时间日志的纯逻辑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 对应原版 4 个统计窗体：
 *   · `uRepHistoryForm`（12h）→ [parse] / [intervalSeries] / [spanOf]
 *   · `uMemForm`（15h）       → [spans]（记忆时间线：每个元素一条区间）
 *   · `uRepSimDlg`（7h）      → [simulate]（用 [Scheduler] 的真实公式）
 *   · `uRepGraphDlg`（5h）    → [repPoints]（间隔 vs 重复次数散点）
 *   · `uRepSortDlg`（9h）     → [sortRows]（按字段排序）
 *   · `uShowTimeDialog`（7h） → [TimeLog.parse]（`stats/time.tim` 表格化）
 *
 * ── 数据来源（全部实测，见 Statistics.kt 头注释）─────────────────────────
 * `info/RepetitionHistory.dat` = 39 字节/行：
 * ```
 *   +0  i32 槽位号        +4 u16 reps      +6 u16 lapses    +8 u16 marker
 *   +10 f64 when(TDateTime)
 *   +18 6B  AF（Real48，Real6 编码）
 *   +24 u8  评分（Item 1..5 / Topic Next=10 / Done=11 / Forget=12）
 *   +25 u16 新间隔 ×1000（EXTEST 里全是 65535 = 未记录）
 *   +27 4B  按元素固定的常量
 * ```
 * `stats/time.tim` = 12 字节/条：`(startUnixSec, endUnixSec, u32=0)`。
 *
 * ── 新间隔怎么来（重要，别编）────────────────────────────────────────────
 * 原版历史行里的 +25 在 EXTEST 全是 65535（未记录）。所以 [DetailRow.recordedIntervalDays]
 * 为 null 时，[intervalSeries] 按以下顺序取**可解释的真实值**：
 *   1. 同一槽位下一行的日期差（天）→ [IntervalSource.DATE_DELTA]；
 *   2. 最后一行 → 元素当前 +16 interval → [IntervalSource.CURRENT_ELEMENT]；
 *   3. 都拿不到 → 0 天，标 [IntervalSource.UNKNOWN]（UI 显示 —）。
 * 有记录值时一律优先用记录值（[IntervalSource.RECORDED]）。
 */
object RepHistory {

    /** 一行历史的详细视图（比 [HistoryRow] 多了 AF 与原始 TDateTime） */
    data class DetailRow(
        val row: Int,
        val slot: Int,
        val reps: Int,
        val lapses: Int,
        val whenTdt: Double,
        val whenDate: String,
        val grade: Int,
        val af: Double,
        /** +25 的原始 u16（65535 = 未记录） */
        val newIntervalRaw: Int,
        /** 记录的新间隔（天）；65535/0 = 没有记录 → null */
        val recordedIntervalDays: Int?
    ) {
        val hasRecordedInterval: Boolean get() = recordedIntervalDays != null
        val isNonEmpty: Boolean get() = slot > 0 && whenTdt > 0.0
    }

    /** 间隔值的来源，UI 用它决定显示 `Nd` / `Nd†` / `Nd*` / `—` */
    enum class IntervalSource { RECORDED, DATE_DELTA, CURRENT_ELEMENT, UNKNOWN }

    data class IntervalPoint(
        val row: Int,
        val slot: Int,
        val date: String,
        val days: Int,
        val source: IntervalSource
    )

    /** 一个元素的记忆区间（记忆时间线的一行） */
    data class ElementSpan(
        val slot: Int,
        val firstTdt: Double,
        val lastTdt: Double,
        val firstDay: Int,
        val lastDay: Int,
        val spanDays: Int,
        val reps: Int,
        val lapses: Int,
        val rows: Int,
        val firstDate: String,
        val lastDate: String
    ) {
        /** 单点（只复习过一次）的线长为 0 */
        val isPoint: Boolean get() = spanDays == 0
    }

    /** 重复模拟的一步 */
    data class SimStep(
        val index: Int,
        val grade: Int,
        val oldInterval: Int,
        val afBefore: Double,
        val newInterval: Int,
        val afAfter: Double,
        val ratio: Double
    )

    data class SimResult(
        val kind: SimKind,
        val initialAF: Double,
        val initialInterval: Int,
        val steps: List<SimStep>
    ) {
        val finalAF: Double get() = steps.lastOrNull()?.afAfter ?: initialAF
        val finalInterval: Int get() = steps.lastOrNull()?.newInterval ?: initialInterval
    }

    enum class SimKind { ITEM, TOPIC }

    /** 复习曲线的一个散点（当前元素状态：重复次数 vs 当前间隔） */
    data class RepPoint(
        val slot: Int,
        val title: String,
        val type: Int,
        val reps: Int,
        val interval: Int
    )

    /** 重复排序可选的字段 */
    enum class SortField(val label: String) {
        ROW("行号"),
        SLOT("槽位"),
        DATE("日期"),
        REPS("reps"),
        LAPSES("lapses"),
        GRADE("评分"),
        INTERVAL("新间隔")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  RepetitionHistory.dat
    // ══════════════════════════════════════════════════════════════════════

    /** 解析全部 39 字节记录（空行也返回，`isNonEmpty=false`） */
    fun parse(bytes: ByteArray): List<DetailRow> {
        val n = bytes.size / Statistics.HISTORY_ROW_SIZE
        val out = ArrayList<DetailRow>(n)
        for (i in 0 until n) {
            val off = i * Statistics.HISTORY_ROW_SIZE
            val whenTdt = Statistics.f64(bytes, off + Statistics.HIST_WHEN)
            val raw = Statistics.u16(bytes, off + Statistics.HIST_NEW_INTERVAL)
            val recorded = if (raw == 0xFFFF) null else raw / 1000
            out.add(
                DetailRow(
                    row = i + 1,
                    slot = Statistics.i32(bytes, off + Statistics.HIST_SLOT),
                    reps = Statistics.u16(bytes, off + Statistics.HIST_REPS),
                    lapses = Statistics.u16(bytes, off + Statistics.HIST_LAPSES),
                    whenTdt = whenTdt,
                    whenDate = Statistics.formatDateTime(whenTdt),
                    grade = bytes[off + Statistics.HIST_GRADE].toInt() and 0xFF,
                    af = Real6.decode(bytes, off + Statistics.HIST_AF),
                    newIntervalRaw = raw,
                    recordedIntervalDays = recorded
                )
            )
        }
        return out
    }

    /** 非空行（slot > 0 且有日期） */
    fun nonEmpty(rows: List<DetailRow>): List<DetailRow> = rows.filter { it.isNonEmpty }

    /** 某槽位的全部历史（原文件顺序） */
    fun forSlot(rows: List<DetailRow>, slot: Int): List<DetailRow> =
        rows.filter { it.slot == slot }

    /** 最近 [limit] 条非空行（按行号升序） */
    fun recent(rows: List<DetailRow>, limit: Int): List<DetailRow> {
        if (limit <= 0) return emptyList()
        val list = nonEmpty(rows)
        return if (list.size <= limit) list else list.subList(list.size - limit, list.size)
    }

    /** 出现过历史的槽位（升序） */
    fun slots(rows: List<DetailRow>): List<Int> =
        nonEmpty(rows).map { it.slot }.distinct().sorted()

    /**
     * 间隔序列。入参通常是**单个元素**的行；多元素时会按槽位分别排序后合并返回。
     *
     * @param currentInterval 元素当前 +16（最后一行没有记录值时用它）
     */
    fun intervalSeries(rows: List<DetailRow>, currentInterval: Int = 0): List<IntervalPoint> {
        val out = ArrayList<IntervalPoint>()
        val bySlot = nonEmpty(rows).groupBy { it.slot }
        for ((slot, list) in bySlot) {
            val sorted = list.sortedWith(compareBy({ it.whenTdt }, { it.row }))
            for (i in sorted.indices) {
                val r = sorted[i]
                val recorded = r.recordedIntervalDays
                if (recorded != null) {
                    out.add(IntervalPoint(r.row, slot, r.whenDate, recorded, IntervalSource.RECORDED))
                    continue
                }
                val next = sorted.getOrNull(i + 1)
                if (next != null) {
                    val delta = TDateTime.dayIndex(next.whenTdt, TDateTime.dayOnly(r.whenTdt))
                    out.add(
                        IntervalPoint(
                            row = r.row,
                            slot = slot,
                            date = r.whenDate,
                            days = max(0, delta),
                            source = IntervalSource.DATE_DELTA
                        )
                    )
                } else if (currentInterval > 0) {
                    out.add(
                        IntervalPoint(
                            r.row, slot, r.whenDate, currentInterval,
                            IntervalSource.CURRENT_ELEMENT
                        )
                    )
                } else {
                    out.add(IntervalPoint(r.row, slot, r.whenDate, 0, IntervalSource.UNKNOWN))
                }
            }
        }
        return out.sortedWith(compareBy({ it.slot }, { it.row }))
    }

    /**
     * 记忆时间线：每个元素 → 第一次到最后一次复习的区间（按 [dayZero] 折算成集合日号）。
     * 只统计非空行；每元素一行。
     */
    fun spans(rows: List<DetailRow>, dayZero: Double): List<ElementSpan> {
        val base = TDateTime.dayOnly(dayZero)
        val out = ArrayList<ElementSpan>()
        for ((slot, list0) in nonEmpty(rows).groupBy { it.slot }) {
            val list = list0.sortedWith(compareBy({ it.whenTdt }, { it.row }))
            val first = list.first()
            val last = list.last()
            val firstDay = TDateTime.dayIndex(first.whenTdt, base)
            val lastDay = TDateTime.dayIndex(last.whenTdt, base)
            out.add(
                ElementSpan(
                    slot = slot,
                    firstTdt = first.whenTdt,
                    lastTdt = last.whenTdt,
                    firstDay = firstDay,
                    lastDay = lastDay,
                    spanDays = max(0, lastDay - firstDay),
                    reps = list.maxOf { it.reps },
                    lapses = list.maxOf { it.lapses },
                    rows = list.size,
                    firstDate = Statistics.formatDate(first.whenTdt),
                    lastDate = Statistics.formatDate(last.whenTdt)
                )
            )
        }
        return out.sortedWith(compareBy({ it.firstDay }, { it.slot }))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  重复模拟（真实 Scheduler 公式）
    // ══════════════════════════════════════════════════════════════════════

    /** 解析评分序列，如 `"4,4,3,4,5"`；非 1..5 的 token 会被忽略（见 [invalidGradeTokens]） */
    fun parseGrades(text: String): List<Int> =
        text.split(',', '，', ';', '；', ' ', '\t', '\n', '\r')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .mapNotNull { it.toIntOrNull() }
            .filter { it in 1..5 }

    /** 输入里无法解释成 1..5 的 token（UI 显示错误用） */
    fun invalidGradeTokens(text: String): List<String> =
        text.split(',', '，', ';', '；', ' ', '\t', '\n', '\r')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .filter { it.toIntOrNull() == null || it.toInt() !in 1..5 }

    /**
     * 用 [Scheduler] 的真实公式模拟一串评分。
     *
     * - [SimKind.ITEM]：`interval = ceil(old × AF_before)`，Bad(1) 恒 1 天；
     *   `AF' = 1.2 + (AF − 1.2) × F(grade)`。
     * - [SimKind.TOPIC]：`Round(old × AF) + J`，AF 夹 [1.01, 3.0] 计算。
     *
     * 空序列返回空 steps（不抛异常）。
     */
    fun simulate(
        initialAF: Double,
        initialInterval: Int,
        grades: List<Int>,
        kind: SimKind = SimKind.ITEM,
        jitter: Int = 0
    ): SimResult {
        var af = when {
            initialAF.isNaN() || initialAF <= 0.0 ->
                if (kind == SimKind.ITEM) Scheduler.ITEM_AF_BASE else Scheduler.TOPIC_AF_ANCHOR
            else -> initialAF
        }
        var iv = if (initialInterval < 1) 1 else initialInterval
        val steps = ArrayList<SimStep>(grades.size)
        for ((index, grade) in grades.withIndex()) {
            val afBefore = af
            val oldIv = iv
            when (kind) {
                SimKind.ITEM -> {
                    val r = Scheduler.itemRepeat(oldIv, afBefore, grade, jitter)
                    steps.add(
                        SimStep(index + 1, grade, oldIv, afBefore, r.newInterval, r.newAF, r.ratio)
                    )
                    af = r.newAF
                    iv = r.newInterval
                }
                SimKind.TOPIC -> {
                    // Topic 的默认抖动是 +1 天（原版 Min=Max=1）；jitter=0 时按默认走
                    val j = if (jitter <= 0) Scheduler.TOPIC_JITTER_MIN else jitter
                    val r = Scheduler.topicRepeat(oldIv, afBefore, j) ?: break
                    steps.add(
                        SimStep(index + 1, grade, oldIv, afBefore, r.newInterval, r.newAF, r.ratio)
                    )
                    af = r.newAF
                    iv = r.newInterval
                }
            }
        }
        return SimResult(kind, initialAF, initialInterval, steps)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  复习曲线（间隔 vs 重复次数）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 当前所有已排程 Topic/Item 的 (reps, interval) 散点。
     * 只收 reps > 0 或 interval > 0 的元素（未学习的点没有意义）。
     */
    fun repPoints(
        schedules: List<Workload.ElementSchedule>,
        titles: Map<Int, String> = emptyMap()
    ): List<RepPoint> = schedules.asSequence()
        .filter { it.slot > 0 }
        .filter { it.type == com.supermemo.core.ElementType.TOPIC || it.type == com.supermemo.core.ElementType.ITEM }
        .filter { it.reps > 0 || it.interval > 0 }
        .map {
            RepPoint(
                slot = it.slot,
                title = titles[it.slot] ?: "",
                type = it.type,
                reps = it.reps,
                interval = it.interval
            )
        }
        .sortedWith(compareBy({ it.reps }, { it.slot }))
        .toList()

    // ══════════════════════════════════════════════════════════════════════
    //  重复排序
    // ══════════════════════════════════════════════════════════════════════

    /** 按字段排序；`INTERVAL` 的 null（未记录）永远排在最后 */
    fun sortRows(rows: List<DetailRow>, field: SortField, ascending: Boolean = true): List<DetailRow> {
        if (field == SortField.INTERVAL) {
            val has = rows.filter { it.recordedIntervalDays != null }
            val none = rows.filter { it.recordedIntervalDays == null }
            val cmp = compareBy<DetailRow> { it.recordedIntervalDays ?: 0 }
            val sorted = if (ascending) has.sortedWith(cmp) else has.sortedWith(cmp.reversed())
            return sorted + none
        }
        val cmp: Comparator<DetailRow> = when (field) {
            SortField.ROW -> compareBy { it.row }
            SortField.SLOT -> compareBy { it.slot }
            SortField.DATE -> compareBy { it.whenTdt }
            SortField.REPS -> compareBy { it.reps }
            SortField.LAPSES -> compareBy { it.lapses }
            SortField.GRADE -> compareBy { it.grade }
            SortField.INTERVAL -> compareBy { it.recordedIntervalDays ?: Int.MAX_VALUE }
        }
        return rows.sortedWith(if (ascending) cmp else cmp.reversed())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  stats/time.tim
    // ══════════════════════════════════════════════════════════════════════

    /** 一条学习时间记录 */
    data class TimeRecord(
        val index: Int,
        val startEpochSec: Long,
        val endEpochSec: Long,
        val start: String,
        val end: String,
        val date: String,
        val minutes: Double
    ) {
        val seconds: Long get() = (endEpochSec - startEpochSec).coerceAtLeast(0)
    }

    object TimeLog {

        const val RECORD_SIZE = 12

        private val TIME_FMT: DateTimeFormatter =
            DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss", Locale.ROOT)
        private val DATE_FMT: DateTimeFormatter =
            DateTimeFormatter.ofPattern("yyyy-MM-dd", Locale.ROOT)

        /** 解析 `stats/time.tim`；尾部不足 12 字节忽略，非法时间戳显示成空串但不崩 */
        fun parse(bytes: ByteArray): List<TimeRecord> {
            val n = bytes.size / RECORD_SIZE
            val out = ArrayList<TimeRecord>(n)
            for (i in 0 until n) {
                val off = i * RECORD_SIZE
                val start = u32(bytes, off)
                val end = u32(bytes, off + 4)
                val startText = format(start, TIME_FMT)
                val endText = format(end, TIME_FMT)
                out.add(
                    TimeRecord(
                        index = i + 1,
                        startEpochSec = start,
                        endEpochSec = end,
                        start = startText,
                        end = endText,
                        date = format(start, DATE_FMT),
                        minutes = (end - start).coerceAtLeast(0).toDouble() / 60.0
                    )
                )
            }
            return out
        }

        fun totalMinutes(records: List<TimeRecord>): Double = records.sumOf { it.minutes }

        fun totalSeconds(records: List<TimeRecord>): Long = records.sumOf { it.seconds }

        /** 按日期分组的分钟数（升序日期） */
        fun byDay(records: List<TimeRecord>): List<Pair<String, Double>> =
            records.groupBy { it.date }
                .mapValues { (_, v) -> v.sumOf { it.minutes } }
                .toSortedMap()
                .map { it.key to it.value }

        private fun u32(b: ByteArray, off: Int): Long =
            Statistics.i32(b, off).toLong() and 0xFFFFFFFFL

        private fun format(epochSec: Long, fmt: DateTimeFormatter): String {
            if (epochSec <= 0L || epochSec > 253_402_300_799L) return ""
            return runCatching {
                Instant.ofEpochSecond(epochSec).atZone(ZoneId.systemDefault()).format(fmt)
            }.getOrDefault("")
        }
    }
}

package com.supermemo.ui

import java.time.LocalDate
import java.time.LocalDateTime
import java.util.Locale
import kotlin.math.roundToLong

/** 显示层格式化工具（不参与任何写操作） */
object Fmt {

    private val DELPHI_EPOCH: LocalDate = LocalDate.of(1899, 12, 30)
    private const val EMPTY = "—"

    /** TDateTime → LocalDateTime（Delphi 纪元 1899-12-30） */
    fun tdtToDateTime(tdt: Double): LocalDateTime {
        val days = kotlin.math.floor(tdt).toLong()
        val fraction = tdt - days
        val date = DELPHI_EPOCH.plusDays(days)
        val nanos = (fraction * 86_400_000_000_000.0).toLong()
        return date.atStartOfDay().plusNanos(nanos)
    }

    /** 日期 yyyy-MM-dd；<=0 视为未设置 */
    fun date(tdt: Double): String {
        if (tdt <= 0.0) return EMPTY
        return runCatching { tdtToDateTime(tdt).toLocalDate().toString() }.getOrDefault(EMPTY)
    }

    /** 日期时间 yyyy-MM-dd HH:mm（时间为 0 时只显示日期） */
    fun dateTime(tdt: Double): String {
        if (tdt <= 0.0) return EMPTY
        return runCatching {
            val dt = tdtToDateTime(tdt)
            if (dt.hour == 0 && dt.minute == 0) dt.toLocalDate().toString()
            else String.format(Locale.ROOT, "%s %02d:%02d", dt.toLocalDate(), dt.hour, dt.minute)
        }.getOrDefault(EMPTY)
    }

    /** 相对今天的描述：逾期 3 天 / 今天 / 3 天后 / — */
    fun relative(nextTdt: Double, todayTdt: Double): String {
        if (nextTdt <= 0.0) return EMPTY
        if (todayTdt <= 0.0) return ""
        val diff = (nextTdt - todayTdt).roundToLong()
        return when {
            diff == 0L -> "今天"
            diff > 0L -> "$diff 天后"
            else -> "逾期 ${-diff} 天"
        }
    }

    fun af(v: Double): String =
        if (v.isNaN()) EMPTY else String.format(Locale.ROOT, "%.4f", v)

    fun days(n: Int): String = when {
        n <= 0 -> "0 天"
        else -> "$n 天"
    }

    fun percent(v: Int): String = "$v%"
}

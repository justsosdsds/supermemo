package com.supermemo.ui.extras

import com.supermemo.engine.LearnSim

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  学习模拟折线图的纯几何（uSimDlg 的 PaintBox 曲线）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版每 30 天取一个点画柱状图；这里按任务书要求改成**每天的折线**：
 * 三条曲线（到期 / 实复习 / 总负担），共用纵轴。
 * 纯函数，Composable 只负责把点连起来。
 */
object SimChart {

    /** 一个数据点（像素坐标，原点在左上角）。 */
    data class Point(val day: Int, val x: Float, val y: Float, val value: Int)

    enum class Series(val label: String) {
        DUE("到期"),
        REVIEWED("实复习"),
        BURDEN("总负担")
    }

    fun valueOf(day: LearnSim.DayStats, series: Series): Int = when (series) {
        Series.DUE -> day.due
        Series.REVIEWED -> day.reviewed
        Series.BURDEN -> day.burden
    }

    /** 纵轴上界（三条线的最大值，至少 1）。 */
    fun maxValue(days: List<LearnSim.DayStats>): Int =
        (days.maxOfOrNull { maxOf(it.due, it.reviewed, it.burden) } ?: 0).coerceAtLeast(1)

    /**
     * 把每天的值映射到像素坐标。
     *
     * @param width  绘图区宽度
     * @param height 绘图区高度
     * @param inset  上下左右留白（画坐标轴标签用）
     */
    fun points(
        days: List<LearnSim.DayStats>,
        series: Series,
        width: Float,
        height: Float,
        inset: Float = 0f,
        maxValue: Int = maxValue(days)
    ): List<Point> {
        if (days.isEmpty()) return emptyList()
        val w = (width - inset).coerceAtLeast(1f)
        val h = (height - inset).coerceAtLeast(1f)
        val max = if (maxValue <= 0) 1 else maxValue
        val lastIndex = (days.size - 1).coerceAtLeast(1)
        return days.mapIndexed { i, d ->
            val x = inset + w * i / lastIndex
            val v = valueOf(d, series)
            val y = inset + h - (h * v.toFloat() / max).coerceIn(0f, h)
            Point(d.day, x, y, v)
        }
    }

    /** 折线的 Canvas path 描述（测试用：返回 "M x y L x y ..."）。 */
    fun pathData(points: List<Point>): String {
        if (points.isEmpty()) return ""
        return buildString {
            points.forEachIndexed { i, p ->
                append(if (i == 0) "M" else "L")
                append(' ')
                append(String.format(java.util.Locale.ROOT, "%.2f", p.x))
                append(' ')
                append(String.format(java.util.Locale.ROOT, "%.2f", p.y))
                append(' ')
            }
        }.trim()
    }

    /** 折线图下方的摘要（真实统计，不编数）。 */
    fun summary(result: LearnSim.Result): List<Pair<String, String>> = listOf(
        "模拟天数" to result.days.size.toString(),
        "卡片总数" to result.cards.toString(),
        "总复习数" to result.totalReviews.toString(),
        "新卡数" to result.totalNew.toString(),
        "日均到期" to String.format(java.util.Locale.ROOT, "%.1f", result.averageDue),
        "峰值负担" to "${result.maxBurden}（第 ${result.peakDay} 天）",
        "平均 AF" to String.format(java.util.Locale.ROOT, "%.3f", result.averageAf)
    )
}

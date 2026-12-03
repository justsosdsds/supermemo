@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.supermemo.ui.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.RepHistory
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  单元素复习历史详情（`uRepHistoryForm` 12h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 与 `HistoryTable` 的区别：
 *   · 多了 **AF**（历史行 +18 的 Real48）与 **新间隔** 的来源标记；
 *   · 顶部是**间隔趋势折线图**（真实历史行的新间隔；未记录时按日期差/当前间隔推导）；
 *   · 可切换元素（只列出真正有历史行的槽位）。
 *
 * 所有值来自 `RepHistory.parse(historyBytes)` —— 不造数据。
 */
@Composable
fun HistoryDetailPanel(
    rows: List<RepHistory.DetailRow>,
    currentInterval: Map<Int, Int> = emptyMap(),
    titles: Map<Int, String> = emptyMap(),
    modifier: Modifier = Modifier,
    maxTableHeight: Dp = 280.dp
) {
    val colors = AppTheme.colors
    val slots = remember(rows) { RepHistory.slots(rows) }
    var selected by remember(slots) {
        mutableStateOf(
            slots.maxByOrNull { s -> RepHistory.forSlot(rows, s).size } ?: slots.firstOrNull() ?: 0
        )
    }
    if (slots.isEmpty()) {
        EmptyHint("RepetitionHistory.dat 里没有非空历史行")
        return
    }
    val detail = remember(rows, selected) { RepHistory.forSlot(rows, selected) }
    val interval = currentInterval[selected] ?: 0
    val points = remember(detail, interval) { RepHistory.intervalSeries(detail, interval) }
    val pointByRow = remember(points) { points.associateBy { it.row } }

    Column(modifier.fillMaxWidth()) {
        // 元素切换
        Row(
            Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            slots.forEach { s ->
                val active = s == selected
                Box(
                    Modifier
                        .background(
                            if (active) colors.selected else colors.surfaceAlt,
                            RoundedCornerShape(4.dp)
                        )
                        .clickable { selected = s }
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text(
                        "#$s ${titles[s]?.take(10) ?: ""}",
                        fontSize = 10.5.sp,
                        color = if (active) colors.textPrimary else colors.textSecondary,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                    )
                }
            }
        }
        Spacer(Modifier.height(Sp.s))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "槽位 #$selected · ${titles[selected] ?: "（无标题）"} · ${detail.size} 行",
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary
            )
            Spacer(Modifier.weight(1f))
            Text(
                "当前间隔 ${if (interval > 0) "$interval d" else "—"}",
                fontSize = 11.sp,
                color = colors.textSecondary
            )
        }
        Spacer(Modifier.height(Sp.xs))
        IntervalTrendChart(
            points = points,
            modifier = Modifier.fillMaxWidth(),
            height = 170.dp
        )
        Spacer(Modifier.height(2.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
            LegendDot(colors.success, "记录值 (+25×1000)")
            LegendDot(colors.warning, "日期差（+25 未记录）")
            LegendDot(colors.primary, "当前元素间隔")
            LegendDot(colors.textDisabled, "无法推导")
        }
        Spacer(Modifier.height(Sp.s))

        DetailHeaderRow()
        HLine()
        LazyColumn(Modifier.fillMaxWidth().heightIn(max = maxTableHeight)) {
            items(detail, key = { it.row }) { r -> DetailLine(r, pointByRow[r.row]) }
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            "新间隔：`Nd` = 历史行 +25 的记录值；`Nd†` = 与下一行的日期差；`Nd*` = 元素当前 +16；" +
                "`—` = 推不出来。AF = 历史行 +18 的 Real48 解码值。",
            fontSize = 10.sp,
            color = colors.textDisabled
        )
    }
}

private val W_ROW = 42.dp
private val W_SLOT = 52.dp
private val W_DATE = 128.dp
private val W_GRADE = 76.dp
private val W_REPS = 44.dp
private val W_LAPSES = 54.dp
private val W_AF = 62.dp
private val W_IV = 74.dp

@Composable
private fun DetailHeaderRow() {
    Row(
        Modifier.fillMaxWidth().background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.s, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        HeadCell("#", W_ROW, TextAlign.End)
        HeadCell("槽位", W_SLOT, TextAlign.End)
        HeadCell("日期", W_DATE)
        HeadCell("评分", W_GRADE)
        HeadCell("reps", W_REPS, TextAlign.End)
        HeadCell("lapses", W_LAPSES, TextAlign.End)
        HeadCell("AF", W_AF, TextAlign.End)
        HeadCell("新间隔", W_IV, TextAlign.End)
    }
}

@Composable
private fun HeadCell(text: String, width: Dp, align: TextAlign = TextAlign.Start) {
    Text(
        text,
        modifier = Modifier.width(width).padding(horizontal = 3.dp),
        fontSize = 10.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = AppTheme.colors.textSecondary,
        textAlign = align,
        maxLines = 1
    )
}

@Composable
private fun DetailLine(r: RepHistory.DetailRow, point: RepHistory.IntervalPoint?) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Cell(r.row.toString(), W_ROW, TextAlign.End, mono = true)
        Cell("#${r.slot}", W_SLOT, TextAlign.End, mono = true, color = colors.primary)
        Cell(r.whenDate.ifBlank { "—" }, W_DATE, TextAlign.Start, mono = true)
        GradeCell(r.grade, W_GRADE)
        Cell(r.reps.toString(), W_REPS, TextAlign.End, mono = true)
        Cell(
            r.lapses.toString(), W_LAPSES, TextAlign.End, mono = true,
            color = if (r.lapses > 0) colors.danger else colors.textSecondary
        )
        Cell(
            if (r.af > 0.0) String.format(java.util.Locale.ROOT, "%.3f", r.af) else "—",
            W_AF, TextAlign.End, mono = true
        )
        val (text, tint) = intervalText(r, point)
        Cell(text, W_IV, TextAlign.End, mono = true, color = tint)
    }
    HLine()
}

@Composable
private fun intervalText(
    r: RepHistory.DetailRow,
    point: RepHistory.IntervalPoint?
): Pair<String, Color> {
    val recorded = r.recordedIntervalDays
    return when {
        recorded != null -> "${recorded} d" to AppTheme.colors.success
        else -> when (point?.source) {
            RepHistory.IntervalSource.DATE_DELTA -> "${point.days} d†" to AppTheme.colors.warning
            RepHistory.IntervalSource.CURRENT_ELEMENT -> "${point.days} d*" to AppTheme.colors.primary
            else -> "—" to AppTheme.colors.textDisabled
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Cell(
    text: String,
    width: Dp,
    align: TextAlign = TextAlign.Start,
    mono: Boolean = false,
    color: Color = AppTheme.colors.textPrimary
) {
    Text(
        text,
        modifier = Modifier.width(width).padding(horizontal = 3.dp),
        fontSize = 11.sp,
        color = color,
        textAlign = align,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default
    )
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.GradeCell(grade: Int, width: Dp) {
    val (label, color) = gradeLabel(grade)
    Box(Modifier.width(width).padding(horizontal = 3.dp), contentAlignment = Alignment.CenterStart) {
        SmallPill(label, color)
    }
}

/** 间隔趋势折线图：X = 历史行（时间顺序），Y = 新间隔（天） */
@Composable
fun IntervalTrendChart(
    points: List<RepHistory.IntervalPoint>,
    modifier: Modifier = Modifier,
    height: Dp = 170.dp
) {
    val colors = AppTheme.colors
    val tm = rememberTextMeasurer()
    if (points.isEmpty()) {
        EmptyHint("没有可画的间隔点")
        return
    }
    Canvas(modifier.fillMaxWidth().height(height)) {
        val left = 44f
        val right = size.width - 12f
        val top = 10f
        val bottom = size.height - 24f
        if (right <= left + 4f || bottom <= top + 4f) return@Canvas
        val plotW = right - left
        val plotH = bottom - top
        val maxDays = (points.maxOf { it.days }).coerceAtLeast(1)
        val n = points.size

        // 网格 + Y 轴刻度
        val tickStyle = TextStyle(fontSize = 9.sp, color = colors.textDisabled)
        for (k in 0..2) {
            val frac = k / 2f
            val y = bottom - plotH * frac
            drawLine(
                colors.border.copy(alpha = 0.7f),
                Offset(left, y), Offset(right, y),
                strokeWidth = 1f
            )
            val v = (maxDays * frac).toInt()
            val laid = tm.measure(AnnotatedString("$v d"), tickStyle)
            drawText(laid, topLeft = Offset(left - laid.size.width - 4f, y - laid.size.height / 2f))
        }

        fun xAt(i: Int): Float = if (n == 1) left + plotW / 2f else left + plotW * i / (n - 1).toFloat()
        fun yAt(days: Int): Float = bottom - plotH * (days.coerceAtLeast(0).toFloat() / maxDays)

        // 面积
        val area = Path().apply {
            moveTo(xAt(0), bottom)
            for (i in 0 until n) lineTo(xAt(i), yAt(points[i].days))
            lineTo(xAt(n - 1), bottom)
            close()
        }
        drawPath(area, colors.primary.copy(alpha = 0.10f))

        // 折线
        val line = Path().apply {
            moveTo(xAt(0), yAt(points[0].days))
            for (i in 1 until n) lineTo(xAt(i), yAt(points[i].days))
        }
        drawPath(line, colors.primary, style = Stroke(width = 2.1f))

        // 点（按来源着色）
        for (i in points.indices) {
            val p = points[i]
            val tint = when (p.source) {
                RepHistory.IntervalSource.RECORDED -> colors.success
                RepHistory.IntervalSource.DATE_DELTA -> colors.warning
                RepHistory.IntervalSource.CURRENT_ELEMENT -> colors.primary
                RepHistory.IntervalSource.UNKNOWN -> colors.textDisabled
            }
            drawCircle(tint, radius = 3.6f, center = Offset(xAt(i), yAt(p.days)))
            drawCircle(Color.White, radius = 1.4f, center = Offset(xAt(i), yAt(p.days)))
        }

        // X 轴首尾日期
        val first = points.first().date.take(10)
        val last = points.last().date.take(10)
        val l1 = tm.measure(AnnotatedString(first.ifBlank { "行 ${points.first().row}" }), tickStyle)
        val l2 = tm.measure(AnnotatedString(last.ifBlank { "行 ${points.last().row}" }), tickStyle)
        drawText(l1, topLeft = Offset(left, bottom + 6f))
        drawText(l2, topLeft = Offset(right - l2.size.width, bottom + 6f))
    }
}

@Composable
private fun LegendDot(color: Color, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(7.dp).height(7.dp).background(color, RoundedCornerShape(999.dp)))
        Spacer(Modifier.width(4.dp))
        Text(text, fontSize = 9.5.sp, color = AppTheme.colors.textSecondary)
    }
}

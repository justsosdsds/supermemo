@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.supermemo.ui.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.RepHistory
import com.supermemo.engine.Statistics
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * ═══════════════════════════════════════════════════════════════
 *  记忆时间线（`uMemForm` 15h）
 * ═══════════════════════════════════════════════════════════════
 *
 * X 轴 = 日期（集合日号 → `dayZero + day`），Y 轴 = 元素，每个元素一条横线：
 * 从第一次复习到最后一次复习。单次复习的元素画成一个点。
 *
 * 自绘 Canvas；**只画可见范围**：
 *   · 横向：只画与当前时间窗口相交的区间；
 *   · 纵向：只画当前滚动窗口内的行（上千元素也不会一次画完）。
 *
 * 滚轮 = 上下滚动元素行；拖动 = 左右平移时间；按钮 = 缩放时间窗口。
 * 数据来自 [RepHistory.spans]（真实 RepetitionHistory.dat）。
 */
@Composable
fun MemoryTimelinePanel(
    spans: List<RepHistory.ElementSpan>,
    dayZero: Double,
    titles: Map<Int, String> = emptyMap(),
    modifier: Modifier = Modifier,
    height: Dp = 420.dp,
    onSelect: ((Int) -> Unit)? = null
) {
    val colors = AppTheme.colors
    val tm = rememberTextMeasurer()
    if (spans.isEmpty()) {
        EmptyHint("RepetitionHistory.dat 里没有可画的时间线")
        return
    }
    val minDay = remember(spans) { spans.minOf { it.firstDay } }
    val maxDay = remember(spans) { spans.maxOf { it.lastDay } }
    var startDay by remember(spans) { mutableStateOf(minDay.toFloat() - 1f) }
    var daySpan by remember(spans) { mutableStateOf(max(2f, (maxDay - minDay + 2).toFloat())) }
    var rowOffset by remember(spans) { mutableStateOf(0) }

    fun zoomBy(factor: Float) {
        val center = startDay + daySpan / 2f
        daySpan = (daySpan * factor).coerceIn(2f, (maxDay - minDay + 30).toFloat().coerceAtLeast(2f) * 4f)
        startDay = center - daySpan / 2f
    }

    fun fit() {
        startDay = minDay.toFloat() - 1f
        daySpan = max(2f, (maxDay - minDay + 2).toFloat())
        rowOffset = 0
    }

    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Sp.xs)
        ) {
            Text(
                "${spans.size} 个元素 · 窗口 ${fmtDay(startDay)} → ${fmtDay(startDay + daySpan)}" +
                    " · 行偏移 $rowOffset",
                fontSize = 11.sp,
                color = colors.textSecondary
            )
            Spacer(Modifier.weight(1f))
            SecondaryButton("放大", onClick = { zoomBy(0.7f) })
            SecondaryButton("缩小", onClick = { zoomBy(1.4f) })
            SecondaryButton("复位", onClick = { fit() })
        }
        Spacer(Modifier.height(Sp.xs))
        HLine()
        Canvas(
            Modifier
                .fillMaxWidth()
                .height(height)
                .background(colors.surface)
                .pointerInput(spans) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            if (event.type != PointerEventType.Scroll) continue
                            val change = event.changes.firstOrNull() ?: continue
                            val dy = change.scrollDelta.y
                            if (dy != 0f) {
                                rowOffset = (rowOffset + if (dy > 0f) 1 else -1)
                                    .coerceIn(0, max(0, spans.size - 1))
                                change.consume()
                            }
                        }
                    }
                }
                .pointerInput(spans) {
                    // 不要用 startDay/daySpan 做 key：拖动时它们每帧都变，
                    // 会让 pointerInput 重启并在拖动中途取消手势。闭包读的是 State 的当前值。
                    detectDragGestures { change, drag ->
                        change.consume()
                        val plotW = (size.width - LEFT_GUTTER).coerceAtLeast(1f)
                        startDay -= drag.x / plotW * daySpan
                    }
                }
        ) {
            val left = LEFT_GUTTER
            val right = size.width - 10f
            val top = 24f
            val bottom = size.height - 18f
            if (right <= left + 8f || bottom <= top + 8f) return@Canvas
            val plotW = right - left
            val plotH = bottom - top
            val rowH = (plotH / spans.size.coerceAtLeast(1)).coerceIn(16f, 26f)
            val visibleRows = max(1, (plotH / rowH).toInt())
            val maxOffset = max(0, spans.size - visibleRows)
            val offset = if (rowOffset > maxOffset) maxOffset else rowOffset

            fun xOf(day: Float): Float = left + (day - startDay) / daySpan * plotW

            // 时间轴刻度
            val tickCount = 7
            val step = max(1f, daySpan / tickCount)
            val tickStyle = TextStyle(fontSize = 9.sp, color = colors.textDisabled)
            var t = ceil((startDay / step).toInt().toFloat()) * step
            var guard = 0
            while (t <= startDay + daySpan && guard++ < 64) {
                val x = xOf(t)
                if (x in left..right) {
                    drawLine(
                        colors.border.copy(alpha = 0.65f),
                        Offset(x, top), Offset(x, bottom),
                        strokeWidth = 1f
                    )
                    val label = Statistics.formatDate(dayZero + t)
                    val laid = tm.measure(AnnotatedString(label), tickStyle)
                    drawText(
                        laid,
                        topLeft = Offset(
                            (x - laid.size.width / 2f).coerceIn(left, right - laid.size.width),
                            bottom + 4f
                        )
                    )
                }
                t += step
            }

            // 元素行
            val labelStyle = TextStyle(fontSize = 10.sp, color = colors.textSecondary)
            val end = min(spans.size, offset + visibleRows + 1)
            for (i in offset until end) {
                val span = spans[i]
                val y = top + (i - offset) * rowH + rowH / 2f
                // 只画与窗口相交的区间
                if (span.lastDay < startDay || span.firstDay > startDay + daySpan) continue
                val x1 = xOf(span.firstDay.toFloat()).coerceIn(left, right)
                val x2 = xOf(span.lastDay.toFloat()).coerceIn(left, right)
                val tint = if (span.isPoint) colors.warning else colors.topic
                drawLine(
                    color = colors.border.copy(alpha = 0.5f),
                    start = Offset(left, y),
                    end = Offset(right, y),
                    strokeWidth = 1f
                )
                drawLine(
                    color = tint,
                    start = Offset(x1, y),
                    end = Offset(max(x1 + 0.5f, x2), y),
                    strokeWidth = 5f
                )
                drawCircle(tint, radius = 3.2f, center = Offset(x1, y))
                if (span.spanDays > 0) {
                    drawCircle(tint, radius = 3.2f, center = Offset(x2, y))
                }
                // 左侧标签
                val title = titles[span.slot] ?: ""
                val label = "#${span.slot} " + title.ifBlank { "" }
                val short = if (label.length > 20) label.take(19) + "…" else label
                val laid = tm.measure(AnnotatedString(short), labelStyle)
                drawText(
                    laid,
                    topLeft = Offset(4f, (y - laid.size.height / 2f).coerceAtLeast(top))
                )
            }

            // 可视行数提示
            if (spans.size > visibleRows) {
                val hint = TextStyle(fontSize = 9.sp, color = colors.textDisabled)
                val laid = tm.measure(
                    AnnotatedString("滚轮翻行 ${offset + 1}–${min(spans.size, offset + visibleRows)} / ${spans.size}"),
                    hint
                )
                drawText(laid, topLeft = Offset(left, 4f))
            }
        }
        Text(
            "横条 = 第一次→最后一次复习；点 = 只复习过一次。滚轮上下翻元素，拖动左右平移。",
            fontSize = 10.sp,
            color = colors.textDisabled,
            modifier = Modifier.padding(top = Sp.xs)
        )
    }
}

private const val LEFT_GUTTER = 160f

private fun fmtDay(day: Float): String {
    val whole = day.toInt()
    return "第 $whole 天"
}

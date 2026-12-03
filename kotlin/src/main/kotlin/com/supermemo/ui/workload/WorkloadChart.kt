package com.supermemo.ui.workload

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.DayLoad
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════
 *  未来负载柱状图（Compose Canvas 自绘）
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据来自 [com.supermemo.core.StatsAndWorkload.scheduleForecast]（按当前 interval
 * 预测的每天到期数）或 Auto-postpone 的 `loadBefore / loadAfter`。
 *
 * 画法：
 *   · 柱 = 该天到期总数；下段 Topic（蓝）、上段 Item（紫），与原版统计配色同向；
 *   · [overlay] 非空时叠一条"推平前"折线（虚线感用细线 + 小圆点），
 *     这样同一个坐标系里能直接看出推迟把峰移到哪天；
 *   · 逾期（负偏移）的数据已经在 [DayLoad] 里折进第 0 天，所以"今天"那根柱子
 *     就是真实积压量，不会被丢掉。
 *
 * 纯自绘，不引入图表库；所有尺寸都是 dp，高 DPI 由 Compose 统一缩放。
 */
@Composable
fun WorkloadChart(
    days: List<DayLoad>,
    modifier: Modifier = Modifier,
    title: String = "负载",
    subtitle: String = "",
    overlay: List<DayLoad>? = null,
    overlayLabel: String = "推平前",
    barLabel: String = "推平后",
    height: Dp = 190.dp,
    showLegend: Boolean = true
) {
    val colors = AppTheme.colors
    val maxV = max(
        1,
        max(
            days.maxOfOrNull { it.total } ?: 0,
            overlay?.maxOfOrNull { it.total } ?: 0
        )
    )

    Column(modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                title,
                fontSize = 12.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary
            )
            if (subtitle.isNotBlank()) {
                Spacer(Modifier.width(Sp.s))
                Text(subtitle, fontSize = 10.5.sp, color = colors.textSecondary)
            }
            Spacer(Modifier.weight(1f))
            Text(
                "峰值 $maxV",
                fontSize = 10.5.sp,
                color = colors.textSecondary,
                fontFamily = FontFamily.Monospace
            )
        }
        Spacer(Modifier.height(Sp.s))

        if (days.isEmpty()) {
            EmptyHint("没有负载数据（workload.dat / 元素表为空）")
            return@Column
        }

        Row(Modifier.fillMaxWidth().height(height)) {
            // 纵轴刻度：max / max/2 / 0（用文本列对齐，避免在 Canvas 里排字）
            Column(
                Modifier.width(30.dp).height(height),
                verticalArrangement = Arrangement.SpaceBetween,
                horizontalAlignment = Alignment.End
            ) {
                AxisLabel(maxV.toString())
                AxisLabel((maxV / 2).toString())
                AxisLabel("0")
            }
            Spacer(Modifier.width(Sp.xs))
            Canvas(Modifier.weight(1f).height(height)) {
                val n = days.size
                val slotW = size.width / n
                val barW = max(1f, slotW * 0.62f)
                val gridColor = colors.border

                // 0 / 50% / 100% 三根水平网格线
                for (k in 0..2) {
                    val y = size.height * k / 2f
                    drawLine(
                        color = gridColor,
                        start = Offset(0f, y),
                        end = Offset(size.width, y),
                        strokeWidth = 1f
                    )
                }

                // 柱：Topic 在下、Item 在上（与原版 "先 Item 后 Topic" 的阅读顺序相反，
                // 但配色一致、视觉上更容易看总量）
                for (i in 0 until n) {
                    val d = days[i]
                    if (d.total <= 0) continue
                    val x = slotW * i + (slotW - barW) / 2f
                    val topicH = size.height * d.topics / maxV
                    val itemH = size.height * d.items / maxV
                    val totalH = topicH + itemH
                    val top = size.height - totalH
                    if (topicH > 0f) {
                        drawRect(
                            color = colors.topic.copy(alpha = 0.85f),
                            topLeft = Offset(x, top + itemH),
                            size = Size(barW, topicH)
                        )
                    }
                    if (itemH > 0f) {
                        drawRect(
                            color = colors.item.copy(alpha = 0.85f),
                            topLeft = Offset(x, top),
                            size = Size(barW, itemH)
                        )
                    }
                }

                // "今天"竖线（第 0 根柱子左缘）
                drawLine(
                    color = colors.primary.copy(alpha = 0.55f),
                    start = Offset(0.5f, 0f),
                    end = Offset(0.5f, size.height),
                    strokeWidth = 2f
                )

                // 叠加折线：推平前的分布
                overlay?.let { ov ->
                    if (ov.isEmpty()) return@let
                    val path = Path()
                    var last: Offset? = null
                    for (i in 0 until minOf(n, ov.size)) {
                        val v = ov[i].total
                        val x = slotW * i + slotW / 2f
                        val y = size.height - size.height * v / maxV
                        val p = Offset(x, y)
                        if (last == null) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
                        last = p
                    }
                    drawPath(
                        path = path,
                        color = colors.warning,
                        style = Stroke(width = 1.6f)
                    )
                    for (i in 0 until minOf(n, ov.size)) {
                        val v = ov[i].total
                        if (v <= 0) continue
                        val x = slotW * i + slotW / 2f
                        val y = size.height - size.height * v / maxV
                        drawCircle(
                            color = colors.warning,
                            radius = 2.4f,
                            center = Offset(x, y)
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(Sp.xs))
        // 横轴：首 / 中 / 末 三个日期
        Row(Modifier.fillMaxWidth()) {
            val mid = days.size / 2
            Text(shortDate(days.first().date), fontSize = 10.sp, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text(shortDate(days[mid].date), fontSize = 10.sp, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text(shortDate(days.last().date), fontSize = 10.sp, color = colors.textSecondary)
        }

        if (showLegend) {
            Spacer(Modifier.height(Sp.s))
            Row(verticalAlignment = Alignment.CenterVertically) {
                LegendDot(colors.item, "Item ${days.sumOf { it.items }}")
                Spacer(Modifier.width(Sp.m))
                LegendDot(colors.topic, "Topic ${days.sumOf { it.topics }}")
                if (overlay != null) {
                    Spacer(Modifier.width(Sp.m))
                    LegendLine(colors.warning, overlayLabel)
                    Spacer(Modifier.width(Sp.m))
                    LegendDot(colors.primary.copy(alpha = 0.55f), barLabel)
                }
                Spacer(Modifier.weight(1f))
                Text(
                    "合计 ${days.sumOf { it.total }}",
                    fontSize = 10.5.sp,
                    color = colors.textSecondary,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }
}

@Composable
private fun AxisLabel(text: String) {
    Text(
        text,
        fontSize = 9.5.sp,
        color = AppTheme.colors.textDisabled,
        fontFamily = FontFamily.Monospace
    )
}

@Composable
private fun LegendDot(color: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(8.dp)
                .background(color, RoundedCornerShape(Rad.s))
        )
        Spacer(Modifier.width(4.dp))
        Text(label, fontSize = 10.sp, color = AppTheme.colors.textSecondary)
    }
}

@Composable
private fun LegendLine(color: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .width(14.dp)
                .height(2.dp)
                .background(color, RoundedCornerShape(Rad.s))
        )
        Spacer(Modifier.width(4.dp))
        Text(label, fontSize = 10.sp, color = AppTheme.colors.textSecondary)
    }
}

/** "2026-12-03" → "12-03"（横轴用） */
private fun shortDate(date: String): String =
    if (date.length >= 10) date.substring(5) else date

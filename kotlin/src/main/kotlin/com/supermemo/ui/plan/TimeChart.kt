package com.supermemo.ui.plan

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════
 *  每天实际学习分钟 —— Canvas 自绘柱状图（M 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据来源：`stats/time.tim`（12 字节/条：startUnixSec, endUnixSec, u32=0），
 * 由 `PlanService.actualMinutes()` / `actualSeconds()` 汇总。
 *
 * 画法：
 *   · 每根柱 = 该天实际学习分钟（契约口径：秒数四舍五入到分钟）；
 *   · 柱子高度按**分钟**画，但 tooltip 行显示精确秒数 —— EXTEST 的真实数据只有
 *     51 秒（2007-04-09），分钟四舍五入是 1，图上不会假大空；
 *   · 全为 0 时显示「该区间没有学习记录」而不是一根都不画。
 *
 * 纯自绘，不引图表库；所有尺寸都是 dp，高 DPI 由 Compose 统一缩放。
 *
 * @param minutes   日期（yyyy-MM-dd）→ 分钟
 * @param seconds   日期 → 精确秒数（可选；给了就在底部显示合计秒）
 * @param planned   日期 → 计划分钟（可选；给了就叠一根淡色对比柱）
 */
@Composable
fun TimeChart(
    minutes: Map<String, Int>,
    modifier: Modifier = Modifier,
    seconds: Map<String, Long> = emptyMap(),
    planned: Map<String, Int> = emptyMap(),
    title: String = "每天实际学习分钟",
    subtitle: String = "stats/time.tim",
    height: Dp = 150.dp
) {
    val colors = AppTheme.colors
    val days = (minutes.keys + planned.keys).sorted()
    val maxV = max(
        1,
        max(
            minutes.values.maxOrNull() ?: 0,
            planned.values.maxOrNull() ?: 0
        )
    )
    val totalSec = seconds.values.sum()

    Column(modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
            if (subtitle.isNotBlank()) {
                Spacer(Modifier.width(Sp.s))
                Text(subtitle, fontSize = 10.sp, color = colors.textSecondary)
            }
            Spacer(Modifier.weight(1f))
            Text(
                if (totalSec > 0) "合计 ${totalSec}s / ${minutes.values.sum()} 分" else "合计 ${minutes.values.sum()} 分",
                fontSize = 10.sp,
                fontFamily = FontFamily.Monospace,
                color = colors.textSecondary
            )
        }
        Spacer(Modifier.height(Sp.s))

        if (days.isEmpty()) {
            EmptyHint("没有学习时间记录（stats/time.tim 不存在或为空）")
            return@Column
        }

        Row(Modifier.fillMaxWidth().height(height)) {
            // 纵轴：max / max/2 / 0（用文本列对齐，避免在 Canvas 里排字）
            Column(
                Modifier.width(34.dp).height(height),
                verticalArrangement = Arrangement.SpaceBetween,
                horizontalAlignment = Alignment.End
            ) {
                AxisLabel("$maxV 分")
                AxisLabel("${maxV / 2} 分")
                AxisLabel("0")
            }
            Spacer(Modifier.width(Sp.xs))
            Canvas(Modifier.weight(1f).height(height)) {
                val n = days.size
                val slotW = size.width / n
                val barW = max(2f, slotW * 0.55f)

                // 3 根水平网格线
                for (k in 0..2) {
                    val y = size.height * k / 2f
                    drawLine(
                        color = colors.border,
                        start = Offset(0f, y),
                        end = Offset(size.width, y),
                        strokeWidth = 1f
                    )
                }

                for (i in 0 until n) {
                    val d = days[i]
                    val x = slotW * i + (slotW - barW) / 2f
                    // 计划（对比柱）：淡色、靠左
                    val p = planned[d] ?: 0
                    if (p > 0) {
                        val h = size.height * p / maxV
                        drawRect(
                            color = colors.item.copy(alpha = 0.22f),
                            topLeft = Offset(x, size.height - h),
                            size = Size(barW, h)
                        )
                    }
                    val m = minutes[d] ?: 0
                    if (m > 0) {
                        val h = size.height * m / maxV
                        drawRect(
                            color = colors.primary.copy(alpha = 0.85f),
                            topLeft = Offset(x, size.height - h),
                            size = Size(barW, h)
                        )
                    }
                    // 0 值也给一个 2px 的底标，证明这一天被统计过
                    if (m == 0 && p == 0) {
                        drawRect(
                            color = colors.border,
                            topLeft = Offset(x, size.height - 2f),
                            size = Size(barW, 2f)
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(Sp.xs))
        Row(Modifier.fillMaxWidth()) {
            val mid = days.size / 2
            Text(shortDate(days.first()), fontSize = 9.5.sp, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text(shortDate(days[mid]), fontSize = 9.5.sp, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text(shortDate(days.last()), fontSize = 9.5.sp, color = colors.textSecondary)
        }

        if (minutes.isEmpty() && planned.isNotEmpty()) {
            Spacer(Modifier.height(2.dp))
            Text(
                "该区间没有 stats\\time.tim 的实际学习记录，柱状图只有计划柱（不是 0 分钟被隐藏）。",
                fontSize = 9.5.sp,
                color = colors.warning
            )
        }

        Spacer(Modifier.height(Sp.s))
        Row(verticalAlignment = Alignment.CenterVertically) {
            LegendDot(colors.primary, "实际")
            if (planned.isNotEmpty()) {
                Spacer(Modifier.width(Sp.m))
                LegendDot(colors.item.copy(alpha = 0.4f), "计划")
            }
            Spacer(Modifier.weight(1f))
            Text(
                "峰值 $maxV 分",
                fontSize = 10.sp,
                color = colors.textDisabled,
                fontFamily = FontFamily.Monospace
            )
        }
    }
}

@Composable
private fun AxisLabel(text: String) {
    Text(
        text,
        fontSize = 9.sp,
        color = AppTheme.colors.textDisabled,
        fontFamily = FontFamily.Monospace
    )
}

@Composable
private fun LegendDot(color: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(color, RoundedCornerShape(Rad.s)))
        Spacer(Modifier.width(4.dp))
        Text(label, fontSize = 10.sp, color = AppTheme.colors.textSecondary)
    }
}

/** "2026-12-05" → "12-05" */
private fun shortDate(date: String): String = if (date.length >= 10) date.substring(5) else date

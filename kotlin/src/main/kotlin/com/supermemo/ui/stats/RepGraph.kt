@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.supermemo.ui.stats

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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.engine.RepHistory
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.Sp
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════
 *  复习曲线（`uRepGraphDlg` 5h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 所有已排程 Topic/Item 的散点：**X = 重复次数（reps）**，**Y = 当前间隔（天）**。
 * 数据来自 `StatsStore.schedules()`（ElementInfo 现算），不是统计缓存文件。
 */
@Composable
fun RepGraphPanel(
    points: List<RepHistory.RepPoint>,
    modifier: Modifier = Modifier,
    height: Dp = 360.dp
) {
    val colors = AppTheme.colors
    val tm = rememberTextMeasurer()
    if (points.isEmpty()) {
        EmptyHint("没有已排程的 Topic/Item —— 先学习几张卡")
        return
    }
    val maxReps = points.maxOf { it.reps }.coerceAtLeast(1)
    val maxIv = points.maxOf { it.interval }.coerceAtLeast(1)

    Column(modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "${points.size} 个点 · reps 0..$maxReps · 间隔 0..$maxIv 天",
                fontSize = 11.sp,
                color = colors.textSecondary
            )
            Spacer(Modifier.weight(1f))
            LegendDotLocal(colors.item, "Item")
            Spacer(Modifier.width(Sp.s))
            LegendDotLocal(colors.topic, "Topic")
        }
        Spacer(Modifier.height(Sp.xs))
        Box(Modifier.fillMaxWidth().background(colors.surface, RoundedCornerShape(4.dp))) {
            Canvas(Modifier.fillMaxWidth().height(height)) {
                val left = 48f
                val right = size.width - 14f
                val top = 20f
                val bottom = size.height - 26f
                if (right <= left + 8f || bottom <= top + 8f) return@Canvas
                val plotW = right - left
                val plotH = bottom - top
                // Y 轴用 √ 比例：EXTEST 里 1..6 天的点挤在 0 附近，线性轴完全看不出层次；
                // 刻度仍然标真实天数，标题注明 √ 比例。
                val sqrtMax = kotlin.math.sqrt(maxIv.toDouble())
                fun xOf(reps: Int): Float = left + plotW * reps / maxReps.toFloat()
                fun yOf(iv: Int): Float =
                    bottom - plotH * (kotlin.math.sqrt(iv.coerceAtLeast(0).toDouble()) / sqrtMax).toFloat()

                val tick = TextStyle(fontSize = 9.sp, color = colors.textDisabled)
                // X 轴刻度
                val xTicks = niceTicks(maxReps)
                for (v in xTicks) {
                    val x = xOf(v)
                    drawLine(colors.border.copy(alpha = 0.55f), Offset(x, top), Offset(x, bottom), 1f)
                    val laid = tm.measure(AnnotatedString(v.toString()), tick)
                    drawText(laid, topLeft = Offset(x - laid.size.width / 2f, bottom + 4f))
                }
                // Y 轴刻度（√ 位置，真实天数标签）
                for (k in 0..4) {
                    val frac = k / 4.0
                    val v = (maxIv * frac * frac).toInt()
                    val y = bottom - plotH * frac.toFloat()
                    drawLine(colors.border.copy(alpha = 0.55f), Offset(left, y), Offset(right, y), 1f)
                    val laid = tm.measure(AnnotatedString("$v d"), tick)
                    drawText(laid, topLeft = Offset(left - laid.size.width - 4f, y - laid.size.height / 2f))
                }
                // 轴名（放在图内，避免与 Y 刻度标签重叠）
                val xName = tm.measure(AnnotatedString("reps"), TextStyle(fontSize = 10.sp, color = colors.textSecondary))
                drawText(xName, topLeft = Offset(right - xName.size.width, bottom + 11f))

                // 点：同坐标的多个元素叠成一簇，簇心标 ×N
                val grouped = points.groupBy { it.reps to it.interval }
                for ((key, list) in grouped) {
                    val base = Offset(xOf(key.first), yOf(key.second))
                    val tint = if (list.first().type == ElementType.ITEM) colors.item else colors.topic
                    if (list.size == 1) {
                        drawCircle(tint.copy(alpha = 0.28f), radius = 9f, center = base)
                        drawCircle(tint, radius = 5f, center = base)
                        drawCircle(Color.White, radius = 1.6f, center = base)
                        val label = tm.measure(AnnotatedString("#${list[0].slot}"), tick)
                        val lx = if (base.x + 6f + label.size.width > right) {
                            base.x - label.size.width - 6f
                        } else base.x + 6f
                        drawText(label, topLeft = Offset(lx, base.y - 5f))
                    } else {
                        drawCircle(tint.copy(alpha = 0.20f), radius = 12f, center = base)
                        drawCircle(tint, radius = 6.5f, center = base)
                        val label = tm.measure(AnnotatedString("×${list.size}"), TextStyle(fontSize = 9.sp, color = Color.White))
                        drawText(
                            label,
                            topLeft = Offset(base.x - label.size.width / 2f, base.y - label.size.height / 2f)
                        )
                    }
                }
            }
        }
        Text(
            "X = 重复次数（reps），Y = 当前间隔（√ 比例，刻度是真实天数）；同坐标多点标 ×N。只含 Topic/Item。",
            fontSize = 10.sp,
            color = colors.textDisabled,
            modifier = Modifier.padding(top = Sp.xs)
        )
    }
}

@Composable
private fun LegendDotLocal(color: Color, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(7.dp).height(7.dp).background(color, RoundedCornerShape(999.dp)))
        Spacer(Modifier.width(4.dp))
        Text(text, fontSize = 10.sp, color = AppTheme.colors.textSecondary)
    }
}

private fun niceTicks(maxValue: Int): List<Int> {
    val max = max(1, maxValue)
    val step = max(1, (max + 5) / 6)
    val out = ArrayList<Int>()
    var v = 0
    while (v <= max) {
        out.add(v)
        v += step
    }
    if (out.last() != max) out.add(max)
    return out
}

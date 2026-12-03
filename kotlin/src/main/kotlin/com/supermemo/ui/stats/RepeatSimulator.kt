@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.supermemo.ui.stats

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.OutlinedTextField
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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.RepHistory
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════
 *  重复模拟（`uRepSimDlg` 7h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 「如果我用这个评分序列学这张卡，未来的间隔会怎样？」
 *
 * 输入：初始 AF、初始间隔、评分序列（如 `4,4,3,4,5`）、Item/Topic。
 * 计算：**直接调用** [com.supermemo.engine.Scheduler] 的真实公式
 * （[RepHistory.simulate] 只是循环包装，不重写任何常数）。
 * 输出：每一步的 old interval / AF before / new interval / AF after / ratio，
 * 外加两条折线（间隔 & AF）。
 */
@Composable
fun RepeatSimulatorPanel(
    modifier: Modifier = Modifier,
    initialAF: Double = 3.92,
    initialInterval: Int = 4,
    initialGrades: String = "4,4,3,4,5"
) {
    val colors = AppTheme.colors
    var kind by remember { mutableStateOf(RepHistory.SimKind.ITEM) }
    var afText by remember { mutableStateOf(fmtAf(initialAF)) }
    var ivText by remember { mutableStateOf(initialInterval.toString()) }
    var gradesText by remember { mutableStateOf(initialGrades) }

    val af = afText.trim().toDoubleOrNull() ?: Double.NaN
    val iv = ivText.trim().toIntOrNull() ?: 0
    val grades = remember(gradesText) { RepHistory.parseGrades(gradesText) }
    val bad = remember(gradesText) { RepHistory.invalidGradeTokens(gradesText) }
    val result = remember(kind, af, iv, grades) {
        if (af.isNaN() || af <= 0.0 || iv < 1 || grades.isEmpty()) null
        else RepHistory.simulate(af, iv, grades, kind)
    }

    Column(modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
            SecondaryButton(
                text = if (kind == RepHistory.SimKind.ITEM) "Item 公式" else "Topic 公式",
                onClick = {
                    kind = if (kind == RepHistory.SimKind.ITEM) RepHistory.SimKind.TOPIC
                    else RepHistory.SimKind.ITEM
                }
            )
            Text(
                if (kind == RepHistory.SimKind.ITEM)
                    "Item：interval = ceil(old × AF_before)，Bad(1) 恒 1 天；AF′ = 1.2 + (AF−1.2)·F(grade)"
                else
                    "Topic：interval = Round(old × AF) + J；AF′ = AF + (AF−1.01)·r/(r+15)",
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
        }
        Spacer(Modifier.height(Sp.s))
        Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = afText,
                onValueChange = { afText = it },
                singleLine = true,
                label = { Text("初始 AF", fontSize = 10.5.sp) },
                modifier = Modifier.width(130.dp)
            )
            OutlinedTextField(
                value = ivText,
                onValueChange = { ivText = it },
                singleLine = true,
                label = { Text("初始间隔（天）", fontSize = 10.5.sp) },
                modifier = Modifier.width(140.dp)
            )
            OutlinedTextField(
                value = gradesText,
                onValueChange = { gradesText = it },
                singleLine = true,
                label = { Text("评分序列（1..5，逗号分隔）", fontSize = 10.5.sp) },
                modifier = Modifier.weight(1f)
            )
        }
        if (bad.isNotEmpty()) {
            Text(
                "忽略无法解析的评分：${bad.joinToString(" ")}",
                fontSize = 10.5.sp,
                color = colors.warning
            )
        }
        Spacer(Modifier.height(Sp.m))

        if (result == null) {
            EmptyHint("输入无效：AF > 0、间隔 ≥ 1、至少一个 1..5 的评分")
            return@Column
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Sp.m)) {
            CardPanel(Modifier.weight(1f)) {
                Column(Modifier.fillMaxWidth()) {
                    Text(
                        "间隔（天）",
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textSecondary
                    )
                    SimSeriesChart(
                        values = listOf(result.initialInterval.toDouble()) +
                            result.steps.map { it.newInterval.toDouble() },
                        color = colors.primary,
                        unit = "d",
                        modifier = Modifier.fillMaxWidth(),
                        height = 150.dp
                    )
                }
            }
            CardPanel(Modifier.weight(1f)) {
                Column(Modifier.fillMaxWidth()) {
                    Text(
                        "A-Factor",
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textSecondary
                    )
                    SimSeriesChart(
                        values = listOf(result.initialAF) + result.steps.map { it.afAfter },
                        color = colors.success,
                        unit = "",
                        modifier = Modifier.fillMaxWidth(),
                        height = 150.dp
                    )
                }
            }
        }
        Spacer(Modifier.height(Sp.s))
        Text(
            "结果：${result.steps.size} 步 · 间隔 ${result.initialInterval} → ${result.finalInterval} 天 · " +
                "AF ${fmtAf(result.initialAF)} → ${fmtAf(result.finalAF)}",
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary
        )
        Spacer(Modifier.height(Sp.xs))
        SimHeader()
        HLine()
        LazyColumn(Modifier.fillMaxWidth().heightIn(max = 260.dp)) {
            items(result.steps, key = { it.index }) { s -> SimLine(s) }
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            "每一步都用 Scheduler 的真实公式；jitter = 0（确定性分支），与原版默认 Topic J=+1 的差异仅限 Topic 模式。",
            fontSize = 10.sp,
            color = colors.textDisabled
        )
    }
}

private val SW_STEP = 44.dp
private val SW_GRADE = 84.dp
private val SW_OLD = 92.dp
private val SW_AFB = 92.dp
private val SW_NEW = 92.dp
private val SW_AFA = 92.dp
private val SW_RATIO = 72.dp

@Composable
private fun SimHeader() {
    Row(
        Modifier.fillMaxWidth().background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.s, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Head("步", SW_STEP, TextAlign.End)
        Head("评分", SW_GRADE)
        Head("旧间隔", SW_OLD, TextAlign.End)
        Head("AF before", SW_AFB, TextAlign.End)
        Head("新间隔", SW_NEW, TextAlign.End)
        Head("AF after", SW_AFA, TextAlign.End)
        Head("ratio", SW_RATIO, TextAlign.End)
    }
}

@Composable
private fun Head(text: String, width: Dp, align: TextAlign = TextAlign.Start) {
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
private fun SimLine(s: RepHistory.SimStep) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Cell(s.index.toString(), SW_STEP, TextAlign.End)
        Cell(gradeName(s.grade), SW_GRADE, TextAlign.Start, color = gradeColor(s.grade))
        Cell("${s.oldInterval} d", SW_OLD, TextAlign.End)
        Cell(fmtAf(s.afBefore), SW_AFB, TextAlign.End)
        Cell("${s.newInterval} d", SW_NEW, TextAlign.End, color = colors.primary)
        Cell(fmtAf(s.afAfter), SW_AFA, TextAlign.End, color = colors.success)
        Cell(String.format(java.util.Locale.ROOT, "%.3f", s.ratio), SW_RATIO, TextAlign.End)
    }
    HLine()
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Cell(
    text: String,
    width: Dp,
    align: TextAlign,
    color: Color = AppTheme.colors.textPrimary
) {
    Text(
        text,
        modifier = Modifier.width(width).padding(horizontal = 3.dp),
        fontSize = 11.sp,
        color = color,
        textAlign = align,
        maxLines = 1,
        fontFamily = FontFamily.Monospace
    )
}

@Composable
private fun gradeColor(grade: Int): Color = when (grade) {
    1, 2 -> AppTheme.colors.danger
    3 -> AppTheme.colors.warning
    4, 5 -> AppTheme.colors.success
    else -> AppTheme.colors.textSecondary
}

private fun gradeName(grade: Int): String = when (grade) {
    1 -> "1 Bad"
    2 -> "2 Fail"
    3 -> "3 Pass"
    4 -> "4 Good"
    5 -> "5 Bright"
    else -> grade.toString()
}

/** 一个简单折线图（带首尾与极值标签） */
@Composable
fun SimSeriesChart(
    values: List<Double>,
    color: Color,
    unit: String,
    modifier: Modifier = Modifier,
    height: Dp = 150.dp
) {
    val colors = AppTheme.colors
    val tm = rememberTextMeasurer()
    if (values.isEmpty()) {
        EmptyHint("没有数据")
        return
    }
    Canvas(modifier.height(height)) {
        val left = 38f
        val right = size.width - 10f
        val top = 12f
        val bottom = size.height - 18f
        if (right <= left + 4f || bottom <= top + 4f) return@Canvas
        val plotW = right - left
        val plotH = bottom - top
        val lo = values.minOrNull() ?: 0.0
        val hi = values.maxOrNull() ?: 0.0
        val span = if (hi - lo < 1e-9) 1.0 else hi - lo
        fun xAt(i: Int): Float =
            if (values.size == 1) left + plotW / 2f
            else left + plotW * i / (values.size - 1).toFloat()
        fun yAt(v: Double): Float = bottom - plotH * ((v - lo) / span).toFloat()

        val tick = TextStyle(fontSize = 9.sp, color = colors.textDisabled)
        val hiLaid = tm.measure(AnnotatedString(fmtVal(hi, unit)), tick)
        val loLaid = tm.measure(AnnotatedString(fmtVal(lo, unit)), tick)
        drawText(hiLaid, topLeft = Offset(left - hiLaid.size.width - 3f, top))
        drawText(loLaid, topLeft = Offset(left - loLaid.size.width - 3f, bottom - loLaid.size.height))
        drawLine(colors.border, Offset(left, bottom), Offset(right, bottom), strokeWidth = 1f)

        val path = Path().apply {
            moveTo(xAt(0), yAt(values[0]))
            for (i in 1 until values.size) lineTo(xAt(i), yAt(values[i]))
        }
        if (values.size > 1) drawPath(path, color, style = Stroke(width = 2f))
        for (i in values.indices) {
            drawCircle(color, radius = 3.2f, center = Offset(xAt(i), yAt(values[i])))
        }
        // 首尾数值
        val first = tm.measure(AnnotatedString(fmtVal(values.first(), unit)), tick)
        val last = tm.measure(AnnotatedString(fmtVal(values.last(), unit)), tick)
        drawText(first, topLeft = Offset(left, bottom + 4f))
        drawText(last, topLeft = Offset(right - last.size.width, bottom + 4f))
    }
}

private fun fmtVal(v: Double, unit: String): String {
    val s = if (v == v.toLong().toDouble()) v.toLong().toString()
    else String.format(java.util.Locale.ROOT, "%.2f", v)
    return if (unit.isEmpty()) s else "$s $unit"
}

private fun fmtAf(v: Double): String =
    if (v.isNaN() || v <= 0.0) "—" else String.format(java.util.Locale.ROOT, "%.4f", v)

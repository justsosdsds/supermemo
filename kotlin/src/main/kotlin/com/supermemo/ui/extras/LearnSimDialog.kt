package com.supermemo.ui.extras

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.core.CollectionReader
import com.supermemo.engine.LearnSim
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  学习过程模拟对话框（uSimDlg 25h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 布局照 uSimDlg.lfm：FI 滑块（这里换成输入的评分权重）、每天计划复习数、
 * 策略（只复习 / 学新卡）、Start、统计标签、曲线。
 *
 * 计算全走 [LearnSim]（真实 Scheduler），界面只负责参数与画图。
 * 「模拟」是纯内存的，写盘按钮不存在 —— 原版也没有。
 */
@Composable
fun LearnSimDialog(
    reader: CollectionReader?,
    onDismiss: () -> Unit = {},
    /** 截图/演示用：打开就跑一次模拟 */
    runOnStart: Boolean = false
) {
    val colors = AppTheme.colors
    var daysText by remember { mutableStateOf("365") }
    var limitText by remember { mutableStateOf("200") }
    var newText by remember { mutableStateOf("0") }
    var weights by remember { mutableStateOf(listOf("1", "1", "3", "4", "1")) }
    var learnNew by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<LearnSim.Result?>(null) }
    var message by remember { mutableStateOf<String?>(null) }

    fun currentParams(): LearnSim.Params = LearnSim.Params(
        days = daysText.trim().toIntOrNull() ?: 365,
        dailyLimit = limitText.trim().toIntOrNull() ?: 200,
        newPerDay = if (learnNew) (newText.trim().toIntOrNull() ?: 10) else 0,
        gradeWeights = weights.map { it.trim().toIntOrNull() ?: 0 }
    ).normalized()

    fun run() {
        if (reader == null) {
            message = "没有打开的集合：无法从集合取初始卡（仍可用测试数据跑引擎单测）"
            return
        }
        val p = currentParams()
        result = runCatching { LearnSim.simulate(reader, p) }.getOrElse {
            message = "模拟失败：${it.message}"
            null
        }
        message = result?.let { "模拟完成：${it.days.size} 天，${it.cards} 张卡，${it.totalReviews} 次复习" }
    }

    androidx.compose.runtime.LaunchedEffect(reader, runOnStart) {
        if (runOnStart) run()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Simulation of the learning process  学习模拟", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(
                Modifier.width(820.dp).heightIn(max = 580.dp).verticalScroll(rememberScrollState())
            ) {
                Text(
                    "用真实 Scheduler 公式（Item=itemRepeat / Topic=topicRepeat）推进未来 N 天；" +
                        "每天做完到期卡，超出每天上限的顺延到第二天。纯内存，不写集合。",
                    fontSize = 11.5.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.Bottom) {
                    SmallField("Days", daysText, 90.dp) { daysText = it }
                    SmallField("Planned repetitions/day", limitText, 150.dp) { limitText = it }
                    SmallField("New cards/day", newText, 120.dp) { newText = it }
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(bottom = 6.dp)) {
                        androidx.compose.material.Checkbox(checked = learnNew, onCheckedChange = {
                            learnNew = it
                            if (it && newText.trim() == "0") newText = "10"
                        })
                        Text("Learn new items", fontSize = 12.sp)
                    }
                }
                Spacer(Modifier.height(Sp.s))
                Text("Grade distribution（权重，1..5 档）", fontSize = 11.sp, color = colors.textSecondary)
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs), verticalAlignment = Alignment.CenterVertically) {
                    for (g in 1..5) {
                        Column {
                            Text("g$g", fontSize = 10.sp, color = colors.textDisabled)
                            OutlinedTextField(
                                value = weights[g - 1],
                                onValueChange = { txt ->
                                    if (txt.length <= 3) {
                                        weights = weights.toMutableList().also {
                                            it[g - 1] = txt.filter { c -> c.isDigit() }
                                        }
                                    }
                                },
                                singleLine = true,
                                modifier = Modifier.width(58.dp)
                            )
                        }
                    }
                    Spacer(Modifier.width(Sp.s))
                    val pct = LearnSim.gradePercents(weights.map { it.trim().toIntOrNull() ?: 0 })
                    Text(
                        "= " + pct.mapIndexed { i, p -> "g${i + 1} ${"%.0f".format(p)}%" }.joinToString(" / "),
                        fontSize = 10.5.sp, color = colors.textSecondary
                    )
                }
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    PrimaryButton("Start") { run() }
                    SecondaryButton("30 天") { daysText = "30"; run() }
                    SecondaryButton("90 天") { daysText = "90"; run() }
                    SecondaryButton("365 天") { daysText = "365"; run() }
                    SecondaryButton("15 年") { daysText = "5475"; run() }
                    GhostButton("Close") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.m))
                HLine()
                Spacer(Modifier.height(Sp.s))
                val r = result
                if (r == null) {
                    Text(
                        if (reader == null) "没有打开的集合" else "点 Start 开始模拟（例如 365 天 / 每天 200）",
                        fontSize = 11.5.sp, color = colors.textDisabled
                    )
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                        for ((k, v) in SimChart.summary(r)) StatChip(k, v, colors.primary)
                    }
                    Spacer(Modifier.height(Sp.s))
                    Row(horizontalArrangement = Arrangement.spacedBy(Sp.m)) {
                        Legend("到期（橙）", colors.warning)
                        Legend("实复习（蓝）", colors.primary)
                        Legend("总负担（绿）", colors.success)
                    }
                    Spacer(Modifier.height(Sp.xs))
                    SimLineChart(r, Modifier.fillMaxWidth().height(180.dp))
                    Spacer(Modifier.height(Sp.xs))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("day 0", fontSize = 9.5.sp, color = colors.textDisabled)
                        Text("day ${r.days.size - 1}", fontSize = 9.5.sp, color = colors.textDisabled)
                    }
                    Spacer(Modifier.height(Sp.s))
                    Text(
                        "评分统计：" + (1..5).joinToString("  ") {
                            "g$it=${r.gradeCounts[it]}"
                        },
                        fontSize = 11.sp, color = colors.textSecondary
                    )
                    Spacer(Modifier.height(Sp.xs))
                    for (line in r.messages) {
                        Text(line, fontSize = 10.5.sp, color = colors.textDisabled)
                    }
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.5.sp, color = colors.success)
                }
            }
        },
        confirmButton = {},
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
private fun SmallField(label: String, value: String, width: androidx.compose.ui.unit.Dp, onChange: (String) -> Unit) {
    Column {
        Text(label, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
        OutlinedTextField(
            value = value,
            onValueChange = { txt -> if (txt.length <= 8) onChange(txt.filter { it.isDigit() }) },
            singleLine = true,
            modifier = Modifier.width(width)
        )
    }
}

@Composable
private fun Legend(text: String, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.width(14.dp).height(8.dp)) {
            drawRect(color, size = androidx.compose.ui.geometry.Size(size.width, size.height))
        }
        Spacer(Modifier.width(4.dp))
        Text(text, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
    }
}

@Composable
private fun SimLineChart(result: LearnSim.Result, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    Canvas(modifier) {
        val inset = 18f
        val w = size.width
        val h = size.height
        drawLine(colors.border, Offset(inset, h), Offset(w, h), 1f)
        drawLine(colors.border, Offset(inset, 0f), Offset(inset, h), 1f)
        // 纵轴刻度（用短横线，不依赖字体绘制）
        val max = SimChart.maxValue(result.days)
        for (k in 0..4) {
            val y = h - (h * k / 4f)
            drawLine(colors.border.copy(alpha = 0.45f), Offset(inset - 4f, y), Offset(inset, y), 1f)
        }
        val seriesColors = listOf(colors.warning, colors.primary, colors.success)
        SimChart.Series.entries.forEachIndexed { si, series ->
            val pts = SimChart.points(result.days, series, w, h, inset, max)
            for (i in 1 until pts.size) {
                drawLine(
                    seriesColors[si].copy(alpha = 0.9f),
                    Offset(pts[i - 1].x, pts[i - 1].y),
                    Offset(pts[i].x, pts[i].y),
                    strokeWidth = 1.6f
                )
            }
        }
    }
}

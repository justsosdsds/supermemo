package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.engine.Analysis
import com.supermemo.engine.CollectionStore
import com.supermemo.ui.theme.AppTheme
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  知识库健康分析面板（`uAnalysisDlg` 36h 的 Q 模块交付）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 诚实说明（与 `engine/Analysis.kt` 文件头一致）：
 *   · 「重复 / 孤儿 / 过时 / 结构」这套**健康检查**是任务书要求的**新增**功能，
 *     原版 `uAnalysisDlg` 是学习统计图表窗口，没有这些检查；
 *   · 面板下方的 AF / 间隔 / 重复次数直方图 + 回忆曲线，才是从
 *     `uAnalysisDlg` 移植的口径（AnaAFHist / AnaIvalHist / AnaRepHist /
 *     AnaRecallCurve）。
 *
 * 每个问题行可点击 → 调 [onJump]（主界面拿它去跳元素）。
 * 「导出报告」/「导出 CSV」真的写文件（[Analysis.exportText] / [exportCsv]）。
 */
@Composable
fun AnalysisDialog(
    store: CollectionStore?,
    initialStaleDays: Int = 365,
    onJump: (Int) -> Unit = {},
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var staleDaysText by remember { mutableStateOf(initialStaleDays.toString()) }
    var tick by remember { mutableStateOf(0) }
    val staleDays = staleDaysText.toIntOrNull()?.coerceIn(1, 36500) ?: initialStaleDays

    val report = remember(store, staleDays, tick) {
        store?.let {
            runCatching {
                Analysis.analyze(it, Analysis.Options(staleDays = staleDays))
            }.getOrNull()
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("知识库健康分析 · Analysis", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                Spacer(Modifier.width(10.dp))
                Text("过时阈值", fontSize = 10.5.sp, color = colors.textSecondary)
                Spacer(Modifier.width(4.dp))
                Box(
                    Modifier.width(64.dp).height(26.dp)
                        .background(colors.surfaceAlt, RoundedCornerShape(5.dp))
                        .border(1.dp, colors.border, RoundedCornerShape(5.dp))
                        .padding(horizontal = 6.dp, vertical = 3.dp),
                    contentAlignment = Alignment.CenterStart
                ) {
                    BasicTextField(
                        value = staleDaysText,
                        onValueChange = { staleDaysText = it.filter { c -> c.isDigit() }.take(5) },
                        singleLine = true,
                        textStyle = TextStyle(
                            fontSize = 11.sp, fontFamily = FontFamily.Monospace,
                            color = colors.textPrimary
                        )
                    )
                }
                Spacer(Modifier.width(4.dp))
                Text("天", fontSize = 10.5.sp, color = colors.textSecondary)
            }
        },
        text = {
            if (store == null) {
                Text("没有打开的集合，无法分析。", fontSize = 12.sp, color = colors.danger)
            } else if (report == null) {
                Text("分析失败：集合数据读不出来。", fontSize = 12.sp, color = colors.danger)
            } else {
                AnalysisPanel(
                    report = report,
                    modifier = Modifier.widthIn(min = 920.dp).heightIn(max = 620.dp),
                    onJump = onJump,
                    onReanalyze = { tick++ }
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
fun AnalysisPanel(
    report: Analysis.Report,
    modifier: Modifier = Modifier,
    onJump: (Int) -> Unit = {},
    onReanalyze: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var filter by remember { mutableStateOf<Analysis.Kind?>(null) }
    var exportMsg by remember { mutableStateOf("") }
    var showStats by remember { mutableStateOf(true) }

    fun exportText() {
        val path = DialogPickers.saveFile(
            "导出健康分析报告",
            "analysis_${report.generatedAt.take(19).replace(':', '-').replace(' ', '_')}.txt",
            listOf("txt")
        ) ?: return
        val err = Analysis.exportText(report, path)
        exportMsg = if (err == null) "已导出：$path" else "导出失败：$err"
    }

    fun exportCsv() {
        val path = DialogPickers.saveFile(
            "导出分析 CSV",
            "analysis_${report.generatedAt.take(19).replace(':', '-').replace(' ', '_')}.csv",
            listOf("csv")
        ) ?: return
        val err = Analysis.exportCsv(report, path)
        exportMsg = if (err == null) "已导出：$path" else "导出失败：$err"
    }

    Column(modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
        // 顶部摘要
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(8.dp).background(
                    if (report.ok) colors.success else colors.danger,
                    RoundedCornerShape(4.dp)
                )
            )
            Spacer(Modifier.width(6.dp))
            Text(report.summary(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        }
        Text(
            "集合 ${report.root} · ${report.generatedAt}",
            fontSize = 10.sp, color = colors.textSecondary
        )
        Spacer(Modifier.height(4.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            DialogChip("全部 ${report.issues.size}", selected = filter == null) {
                filter = null
            }
            Analysis.Kind.values().forEach { k ->
                DialogChip("${k.label} ${report.count(k)}", selected = filter == k) {
                    filter = if (filter == k) null else k
                }
            }
            Spacer(Modifier.weight(1f))
            DialogButton("重新分析") { onReanalyze() }
            DialogButton("导出报告") { exportText() }
            DialogButton("导出 CSV") { exportCsv() }
        }
        if (exportMsg.isNotEmpty()) {
            Text(exportMsg, fontSize = 10.5.sp, color = colors.textSecondary)
        }

        // 计数卡
        DialogSection("集合统计")
        DialogCard {
            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                StatPill("活元素", report.stats.live.toString(), colors.primary)
                StatPill("Topic", report.stats.topics.toString(), colors.topic)
                StatPill("Item", report.stats.items.toString(), colors.item)
                StatPill("Task", report.stats.tasks.toString(), colors.task)
                StatPill("Concept", report.stats.concepts.toString(), colors.concept)
                StatPill("退役", report.stats.retired.toString(), colors.textSecondary)
                StatPill("未排程", report.stats.pending.toString(), colors.warning)
                StatPill("平均间隔", "${fmt(report.stats.averageInterval)} 天", colors.textSecondary)
                StatPill("burden", (report.stats.burdenPerMille / 1000.0).toString(), colors.textSecondary)
                StatPill("保留率", "${fmt(report.stats.retentionPercent)}%", colors.success)
            }
        }

        // 问题列表
        val shown = report.issues.filter { filter == null || it.kind == filter }
        DialogSection("问题（${shown.size}）")
        if (shown.isEmpty()) {
            Text("这一类没有问题。", fontSize = 11.sp, color = colors.textSecondary)
        } else {
            DialogCard {
                shown.take(400).forEach { issue ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable(enabled = issue.jumpSlot > 0) { onJump(issue.jumpSlot) }
                            .padding(vertical = 3.dp),
                        verticalAlignment = Alignment.Top
                    ) {
                        Text(
                            issue.kind.label,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            color = severityColor(issue.severity),
                            modifier = Modifier.width(64.dp)
                        )
                        Column(Modifier.weight(1f)) {
                            Text(issue.title, fontSize = 11.5.sp, lineHeight = 15.sp)
                            Text(
                                issue.detail, fontSize = 10.sp,
                                color = colors.textSecondary, lineHeight = 14.sp
                            )
                        }
                        if (issue.jumpSlot > 0) {
                            Text(
                                "跳转 #${issue.jumpSlot} →",
                                fontSize = 10.sp,
                                color = colors.primary,
                                modifier = Modifier.padding(start = 8.dp)
                            )
                        }
                    }
                }
                if (shown.size > 400) {
                    Text("… 其余 ${shown.size - 400} 条未显示", fontSize = 10.sp,
                        color = colors.textSecondary)
                }
            }
        }

        // 统计直方图（移植 uAnalysisDlg 的口径）
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 10.dp)) {
            Text("学习统计（移植 uAnalysisDlg）", fontSize = 11.sp, fontWeight = FontWeight.Bold,
                color = colors.textSecondary)
            Spacer(Modifier.width(8.dp))
            DialogChip(if (showStats) "收起" else "展开", selected = false) { showStats = !showStats }
        }
        if (showStats) {
            DialogCard {
                HistogramRow("AF 分布（AF×5 → 0..29 桶）", report.stats.afHistogram, colors.primary)
                HistogramRow("间隔分布（0..20 天）", report.stats.intervalHistogram, colors.item)
                HistogramRow("重复次数（0..20 次）", report.stats.repsHistogram, colors.concept)
                CurveRow("回忆曲线 R(t)=exp(-2.5t)", report.stats.recallCurve, colors.success)
                Text(
                    "口径来自 uAnalysisDlg.AnaAFHist / AnaIvalHist / AnaRepHist / AnaRecallCurve；" +
                        "3D 曲面与稳定化曲线需要原版 sm20alg 的模型，本工程不伪造。",
                    fontSize = 9.5.sp, color = colors.textSecondary, lineHeight = 13.sp
                )
            }
        }
    }
}

@Composable
private fun StatPill(label: String, value: String, accent: Color) {
    Column {
        Text(value, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = accent)
        Text(label, fontSize = 9.5.sp, color = DlgColors.secondary())
    }
}

@Composable
private fun HistogramRow(label: String, values: List<Int>, accent: Color) {
    val colors = AppTheme.colors
    val max = values.maxOrNull()?.coerceAtLeast(1) ?: 1
    Column(Modifier.padding(vertical = 3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, fontSize = 10.sp, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text("n=${values.sum()}", fontSize = 9.5.sp, color = colors.textDisabled)
        }
        Row(
            Modifier.fillMaxWidth().height(30.dp).padding(top = 2.dp),
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            values.forEach { v ->
                val h = if (max == 0) 0f else (v.toFloat() / max) * 26f
                Box(
                    Modifier
                        .width(8.dp)
                        .height(if (h < 1f) 1f.dp else h.dp)
                        .background(
                            if (v == 0) colors.border else accent.copy(alpha = 0.75f),
                            RoundedCornerShape(2.dp)
                        )
                )
            }
        }
    }
}

@Composable
private fun CurveRow(label: String, values: List<Double>, accent: Color) {
    val colors = AppTheme.colors
    Column(Modifier.padding(vertical = 3.dp)) {
        Text(label, fontSize = 10.sp, color = colors.textSecondary)
        Row(
            Modifier.fillMaxWidth().height(30.dp),
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            values.forEach { v ->
                Box(
                    Modifier
                        .width(10.dp)
                        .height(((v.coerceIn(0.0, 1.0)).toFloat() * 26f).coerceAtLeast(1f).dp)
                        .background(accent.copy(alpha = 0.7f), RoundedCornerShape(2.dp))
                )
            }
        }
    }
}

@Composable
private fun severityColor(s: Analysis.Severity): Color = when (s) {
    Analysis.Severity.ERROR -> AppTheme.colors.danger
    Analysis.Severity.WARNING -> AppTheme.colors.warning
    Analysis.Severity.INFO -> AppTheme.colors.textSecondary
}

private fun fmt(v: Double): String =
    if (v == Math.floor(v) && !v.isInfinite()) v.toLong().toString()
    else String.format(java.util.Locale.ROOT, "%.3f", v).trimEnd('0').trimEnd('.')

/** 便捷入口：直接分析并返回可复用的报告（给命令行/测试/截图程序用）。 */
fun analyzeCollection(root: String, options: Analysis.Options = Analysis.Options()): Analysis.Report? {
    val store = CollectionStore.open(root) ?: return null
    return runCatching { Analysis.analyze(store, options) }.getOrNull()
}

/** 报告导出的小工具（不依赖 UI，截图程序也能用）。 */
fun exportAnalysisReport(report: Analysis.Report, folder: String): Pair<File, File>? {
    val dir = File(folder)
    if (!dir.isDirectory) dir.mkdirs()
    val base = "analysis_" + report.generatedAt.take(19).replace(':', '-').replace(' ', '_')
    val txt = File(dir, "$base.txt")
    val csv = File(dir, "$base.csv")
    val e1 = Analysis.exportText(report, txt.path)
    val e2 = Analysis.exportCsv(report, csv.path)
    if (e1 != null || e2 != null) return null
    return txt to csv
}


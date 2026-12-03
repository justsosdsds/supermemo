package com.supermemo.ui.stats

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.DayLoad
import com.supermemo.core.HistoryRow
import com.supermemo.core.StatsAndWorkload
import com.supermemo.core.StatsSummary
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.workload.WorkloadChart

/**
 * ═══════════════════════════════════════════════════════════════
 *  统计面板（Statistics 功能组 G）
 * ═══════════════════════════════════════════════════════════════
 *
 * 只读界面：所有数字来自 [StatsAndWorkload]（真实集合文件），
 * 不产生任何副作用；自动推迟通过 [onRequestPostpone] 交给对话框。
 *
 * 布局：
 * ```
 *   标题 + 自动推迟按钮
 *   指标卡 ×8（活元素 / 已记忆 / 今天到期 / 平均间隔 / burden 三档 / 保留率）
 *   未来 30 天负载（按 interval 预测）           ← WorkloadChart
 *   workload.dat 历史日历（原版记账窗口）
 *   复习历史表（当前元素 或 最近 120 条）        ← HistoryTable
 * ```
 *
 * EXTEST 基线（2026-12-03）：11 活元素 / 10 已记忆 / 10 到期 / burden 6333
 * （item 1667 + topic 4667，先加后取整）/ 保留率 90.0% / 平均间隔 2.5 天。
 */
@Composable
fun StatsScreen(
    stats: StatsAndWorkload?,
    modifier: Modifier = Modifier,
    selectedSlot: Int? = null,
    refreshKey: Int = 0,
    onRequestPostpone: (() -> Unit)? = null
) {
    val colors = AppTheme.colors
    val summary: StatsSummary? = remember(stats, refreshKey) { stats?.summary() }
    val forecast: List<DayLoad> = remember(stats, refreshKey) {
        stats?.scheduleForecast(30) ?: emptyList()
    }
    val calendar: List<DayLoad> = remember(stats, refreshKey) {
        stats?.load(30) ?: emptyList()
    }
    val history: List<HistoryRow> = remember(stats, refreshKey, selectedSlot) {
        if (stats == null) {
            emptyList()
        } else if (selectedSlot != null && selectedSlot > 0) {
            stats.historyOf(selectedSlot)
        } else {
            stats.recentHistory(120)
        }
    }

    Column(
        modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(Sp.l)
    ) {
        // ── 标题 ──
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(
                "Statistics · 统计面板",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary
            )
            Spacer(Modifier.width(Sp.s))
            SmallPill("数据源：info/ + stats/", colors.textSecondary)
            Spacer(Modifier.weight(1f))
            if (onRequestPostpone != null) {
                SecondaryButton(text = "Auto-postpone…", onClick = onRequestPostpone)
            }
        }
        Spacer(Modifier.height(Sp.m))

        if (stats == null || summary == null) {
            CardPanel(Modifier.fillMaxWidth()) {
                EmptyHint("还没有打开集合 —— 统计只在真实集合上显示，不编造数据")
            }
            return@Column
        }

        // ── 指标卡 ──
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
            MetricCard("活元素", summary.liveElements.toString(), "个", colors.primary,
                "ElementInfo 里 titleId ≠ -1 的记录", Modifier.weight(1f))
            MetricCard("已记忆", summary.memorized.toString(), "个", colors.success,
                "stats/memorized.dat 末值", Modifier.weight(1f))
            MetricCard("今天到期", summary.outstanding.toString(), "个", colors.warning,
                "与 dueSlots 同口径现算", Modifier.weight(1f))
            MetricCard("平均间隔", fmt1(summary.averageInterval), "天", colors.topic,
                "已排程 Topic+Item 的均值", Modifier.weight(1f))
        }
        Spacer(Modifier.height(Sp.s))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
            MetricCard("总 burden", summary.burden.toString(), "‰", colors.primary,
                "Σ(1/interval)×1000，先加后取整", Modifier.weight(1f))
            MetricCard("Item burden", summary.itemBurden.toString(), "‰", colors.item,
                "Item 侧 Σ(1/interval)×1000", Modifier.weight(1f))
            MetricCard("Topic burden", summary.topicBurden.toString(), "‰", colors.topic,
                "Topic 侧 Σ(1/interval)×1000", Modifier.weight(1f))
            MetricCard("保留率", fmt1(summary.retentionPercent), "%", colors.success,
                "stats/retention.dat ÷100（值×10000）", Modifier.weight(1f))
        }

        // ── 负载预测 ──
        Spacer(Modifier.height(Sp.l))
        CardPanel(Modifier.fillMaxWidth()) {
            WorkloadChart(
                days = forecast,
                title = "未来 30 天负载（按当前 interval 预测）",
                subtitle = "逾期元素折进今天；柱 = Topic+Item 到期数",
                height = 180.dp
            )
        }

        // ── workload.dat 日历 ──
        Spacer(Modifier.height(Sp.m))
        CardPanel(Modifier.fillMaxWidth()) {
            WorkloadChart(
                days = calendar,
                title = "workload.dat 历史日历（原版记账窗口）",
                subtitle = "文件只有 ${calendar.size} 天：它是从集合第 0 天开始的账本，不是「未来 N 天」",
                height = 120.dp
            )
        }

        // ── 复习历史 ──
        Spacer(Modifier.height(Sp.l))
        CardPanel(Modifier.fillMaxWidth(), padding = Sp.cardPadding) {
            Column(Modifier.fillMaxWidth()) {
                SectionTitle(
                    if (selectedSlot != null && selectedSlot > 0) {
                        "复习历史 · 槽位 #$selectedSlot（${history.size} 行）"
                    } else {
                        "复习历史 · 最近 ${history.size} 行"
                    }
                )
                HLine()
                Spacer(Modifier.height(Sp.xs))
                HistoryTable(rows = history, maxHeight = 320.dp)
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "行号 = RepetitionHistory.dat 的 1-based 行号（元素 +40 指向它）；" +
                        "评分：Item 1..5 / Topic Next=10 / Done=11 / Forget=12",
                    fontSize = 10.5.sp,
                    color = colors.textSecondary
                )
            }
        }
    }
}

/** 指标卡：大数字 + 单位 + 一行口径说明 */
@Composable
private fun MetricCard(
    label: String,
    value: String,
    unit: String,
    tint: Color,
    hint: String,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    CardPanel(modifier, padding = androidx.compose.foundation.layout.PaddingValues(Sp.m)) {
        Column(Modifier.fillMaxWidth()) {
            Text(label, fontSize = 10.5.sp, color = colors.textSecondary)
            Spacer(Modifier.height(2.dp))
            Row(verticalAlignment = Alignment.Bottom) {
                Text(
                    value,
                    fontSize = 21.sp,
                    fontWeight = FontWeight.Bold,
                    color = tint,
                    fontFamily = FontFamily.Monospace
                )
                if (unit.isNotEmpty()) {
                    Spacer(Modifier.width(3.dp))
                    Text(
                        unit,
                        fontSize = 11.sp,
                        color = colors.textSecondary,
                        modifier = Modifier.padding(bottom = 3.dp)
                    )
                }
            }
            Spacer(Modifier.height(2.dp))
            Text(hint, fontSize = 9.5.sp, color = colors.textDisabled, maxLines = 2)
        }
    }
}

/** 一位小数（不带 locale 的千分位，界面里只用于比率） */
internal fun fmt1(x: Double): String = "%.1f".format(x)

/** 统计面板的占位（没打开集合时用，绝不显示假数据） */
@Composable
fun StatsScreenPlaceholder(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize().padding(Sp.l), contentAlignment = Alignment.TopStart) {
        EmptyHint("未打开集合：统计 / 负载 / Auto-postpone 都不可用")
    }
}

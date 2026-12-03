package com.supermemo.ui.stats

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Tab
import androidx.compose.material.TabRow
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.RepHistory
import com.supermemo.engine.StatsStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  统计细节（组 13 剩余 6 个窗体的统一入口）
 * ═══════════════════════════════════════════════════════════════
 *
 * 6 个 tab 对应 6 个原版窗体：
 * ```
 *   1 复习历史    uRepHistoryForm  → HistoryDetailPanel
 *   2 记忆时间线  uMemForm         → MemoryTimelinePanel
 *   3 重复模拟    uRepSimDlg       → RepeatSimulatorPanel
 *   4 复习曲线    uRepGraphDlg     → RepGraphPanel
 *   5 重复排序    uRepSortDlg      → RepSortPanel
 *   6 时间日志    uShowTimeDialog  → ShowTimePanel
 * ```
 *
 * 全部数据来自真实集合文件（`info/RepetitionHistory.dat`、`stats/time.tim`、
 * `info/ElementInfo.dat` 现算），没有任何缓存/硬编码数值。
 */
@Composable
fun StatsDetailScreen(
    store: StatsStore?,
    initialTab: Int = 0,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    var tab by remember { mutableStateOf(initialTab.coerceIn(0, TABS.size - 1)) }

    if (store == null) {
        Box(modifier.fillMaxSize().padding(Sp.l)) {
            EmptyHint("未打开集合：复习历史 / 记忆时间线 / 模拟 都不可用")
        }
        return
    }

    // 一次性读盘（只读）
    val historyRows = remember(store) {
        runCatching { RepHistory.parse(store.historyBytes()) }.getOrDefault(emptyList())
    }
    val schedules = remember(store) { runCatching { store.schedules() }.getOrDefault(emptyList()) }
    val intervals = remember(schedules) {
        schedules.associate { it.slot to it.interval }
    }
    val dayZero = remember(store) { runCatching { store.firstDay() }.getOrDefault(0.0) }
    val timeBytes = remember(store) {
        val f = File(store.root, "stats${File.separator}time.tim")
        if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }
    val timeRecords = remember(timeBytes) { RepHistory.TimeLog.parse(timeBytes) }
    val reader = remember(store) { runCatching { CollectionStore.open(store.root) }.getOrNull() }
    val titles = remember(reader, schedules) {
        val r = reader ?: return@remember emptyMap<Int, String>()
        schedules.associate { it.slot to runCatching { r.title(it.slot) }.getOrDefault("") }
    }
    val spans = remember(historyRows, dayZero) { RepHistory.spans(historyRows, dayZero) }
    val points = remember(schedules, titles) { RepHistory.repPoints(schedules, titles) }
    val nonEmpty = remember(historyRows) { RepHistory.nonEmpty(historyRows) }

    Column(modifier.fillMaxSize()) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.l, vertical = Sp.s),
            verticalAlignment = androidx.compose.ui.Alignment.CenterVertically
        ) {
            Text(
                "统计细节 · 组 13 剩余 6 窗体",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary
            )
            Spacer(Modifier.weight(1f))
            Text(
                "历史 ${nonEmpty.size} 行 · ${spans.size} 元素 · ${points.size} 散点 · 时间记录 ${timeRecords.size} 条",
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
        }
        HLine()
        TabRow(
            selectedTabIndex = tab,
            backgroundColor = colors.surface,
            contentColor = colors.primary
        ) {
            TABS.forEachIndexed { index, title ->
                Tab(
                    selected = tab == index,
                    onClick = { tab = index },
                    text = {
                        Text(
                            title,
                            fontSize = 12.sp,
                            fontWeight = if (tab == index) FontWeight.SemiBold else FontWeight.Normal
                        )
                    }
                )
            }
        }

        Box(Modifier.weight(1f).fillMaxWidth()) {
            when (tab) {
                0 -> Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Sp.l)
                ) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("单元素复习历史 · 日期 / 评分 / 新间隔 / AF / 累计 reps")
                            HistoryDetailPanel(
                                rows = historyRows,
                                currentInterval = intervals,
                                titles = titles
                            )
                        }
                    }
                }

                1 -> Column(Modifier.fillMaxSize().padding(Sp.l)) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("记忆时间线 · 第一次 → 最后一次复习")
                            MemoryTimelinePanel(
                                spans = spans,
                                dayZero = dayZero,
                                titles = titles
                            )
                        }
                    }
                }

                2 -> Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Sp.l)
                ) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("重复模拟 · 评分序列 → 未来间隔 / AF")
                            RepeatSimulatorPanel()
                        }
                    }
                }

                3 -> Column(Modifier.fillMaxSize().padding(Sp.l)) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("复习曲线 · 间隔 vs 重复次数（当前元素状态）")
                            RepGraphPanel(points = points)
                        }
                    }
                }

                4 -> Column(Modifier.fillMaxSize().padding(Sp.l)) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("重复排序 · 复习历史行")
                            RepSortPanel(rows = historyRows)
                        }
                    }
                }

                else -> Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Sp.l)
                ) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        Column(Modifier.fillMaxWidth()) {
                            SectionTitle("时间日志 · stats/time.tim")
                            ShowTimePanel(records = timeRecords)
                        }
                    }
                }
            }
        }
        HLine()
        Text(
            "数据：info/RepetitionHistory.dat（39B/行）、stats/time.tim（12B/条）、ElementInfo 现算。",
            fontSize = 9.5.sp,
            color = colors.textDisabled,
            modifier = Modifier.padding(horizontal = Sp.l, vertical = 4.dp)
        )
    }
}

private val TABS = listOf(
    "复习历史", "记忆时间线", "重复模拟", "复习曲线", "重复排序", "时间日志"
)

package com.supermemo.ui.stats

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
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.RepHistory
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  时间显示（`uShowTimeDialog` 7h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 把 `stats/time.tim`（12 字节/条：startUnixSec, endUnixSec, u32=0）表格化：
 * 每条的开始/结束本地时间、分钟数，加上按天汇总。
 */
@Composable
fun ShowTimePanel(
    records: List<RepHistory.TimeRecord>,
    modifier: Modifier = Modifier,
    maxHeight: Dp = 320.dp
) {
    val colors = AppTheme.colors
    val byDay = remember(records) { RepHistory.TimeLog.byDay(records) }
    val total = remember(records) { RepHistory.TimeLog.totalMinutes(records) }

    Column(modifier.fillMaxWidth()) {
        Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), modifier = Modifier.fillMaxWidth()) {
            TimeMetric("记录数", records.size.toString(), "条", colors.primary, Modifier.weight(1f))
            TimeMetric(
                "总时长",
                String.format(java.util.Locale.ROOT, "%.1f", total),
                "分钟", colors.success, Modifier.weight(1f)
            )
            TimeMetric("覆盖天数", byDay.size.toString(), "天", colors.topic, Modifier.weight(1f))
            TimeMetric(
                "首条",
                records.firstOrNull()?.date ?: "—",
                "", colors.textSecondary, Modifier.weight(1f)
            )
        }
        Spacer(Modifier.height(Sp.m))

        if (records.isEmpty()) {
            EmptyHint("stats/time.tim 为空（原版还没有学习时间记录）")
            return@Column
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Sp.m)) {
            CardPanel(Modifier.weight(2f)) {
                Column(Modifier.fillMaxWidth()) {
                    Text(
                        "逐条记录（stats/time.tim）",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textSecondary
                    )
                    Spacer(Modifier.height(Sp.xs))
                    TimeHeader()
                    HLine()
                    LazyColumn(Modifier.fillMaxWidth().heightIn(max = maxHeight)) {
                        items(records, key = { it.index }) { r -> TimeLine(r) }
                    }
                }
            }
            CardPanel(Modifier.weight(1f)) {
                Column(Modifier.fillMaxWidth()) {
                    Text(
                        "按天汇总",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textSecondary
                    )
                    Spacer(Modifier.height(Sp.xs))
                    if (byDay.isEmpty()) {
                        Text("—", fontSize = 11.sp, color = colors.textDisabled)
                    } else {
                        LazyColumn(Modifier.fillMaxWidth().heightIn(max = maxHeight)) {
                            items(byDay, key = { it.first }) { (date, minutes) ->
                                Row(
                                    Modifier.fillMaxWidth().padding(vertical = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        date.ifBlank { "（无效时间戳）" },
                                        fontSize = 11.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = colors.textPrimary,
                                        modifier = Modifier.weight(1f)
                                    )
                                    Text(
                                        String.format(java.util.Locale.ROOT, "%.1f 分钟", minutes),
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = colors.primary
                                    )
                                }
                                HLine()
                            }
                        }
                    }
                }
            }
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            "时间戳按本机时区转成 yyyy-MM-dd HH:mm:ss；u32 尾巴在原版里恒 0，不参与显示。",
            fontSize = 10.sp,
            color = colors.textDisabled
        )
    }
}

@Composable
private fun TimeMetric(
    label: String,
    value: String,
    unit: String,
    tint: Color,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    CardPanel(modifier) {
        Column(Modifier.fillMaxWidth()) {
            Text(label, fontSize = 10.5.sp, color = colors.textSecondary)
            Row(verticalAlignment = Alignment.Bottom) {
                Text(
                    value,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    color = tint,
                    fontFamily = FontFamily.Monospace
                )
                if (unit.isNotEmpty()) {
                    Spacer(Modifier.width(3.dp))
                    Text(unit, fontSize = 10.sp, color = colors.textSecondary)
                }
            }
        }
    }
}

private val TW_IDX = 42.dp
private val TW_DATE = 112.dp
private val TW_START = 148.dp
private val TW_END = 148.dp
private val TW_MIN = 86.dp

@Composable
private fun TimeHeader() {
    Row(
        Modifier.fillMaxWidth().background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.s, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        THead("#", TW_IDX, TextAlign.End)
        THead("日期", TW_DATE)
        THead("开始", TW_START)
        THead("结束", TW_END)
        THead("时长", TW_MIN, TextAlign.End)
    }
}

@Composable
private fun THead(text: String, width: Dp, align: TextAlign = TextAlign.Start) {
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
private fun TimeLine(r: RepHistory.TimeRecord) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        TCell(r.index.toString(), TW_IDX, TextAlign.End)
        TCell(r.date.ifBlank { "—" }, TW_DATE, TextAlign.Start)
        TCell(r.start.ifBlank { "—" }, TW_START, TextAlign.Start)
        TCell(r.end.ifBlank { "—" }, TW_END, TextAlign.Start)
        TCell(
            String.format(java.util.Locale.ROOT, "%.1f 分", r.minutes),
            TW_MIN, TextAlign.End, colors.primary
        )
    }
    HLine()
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.TCell(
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

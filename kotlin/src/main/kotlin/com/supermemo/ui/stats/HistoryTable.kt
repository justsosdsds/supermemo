package com.supermemo.ui.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.HistoryRow
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill

/**
 * ═══════════════════════════════════════════════════════════════
 *  复习历史表格（RepetitionHistory.dat）
 * ═══════════════════════════════════════════════════════════════
 *
 * 一行 = 一条 39 字节记录：
 * ```
 *   行号      文件里的 1-based 行号（+40 指针就是它）
 *   槽位      +0  槽位号（**不是** titleId，也不是 slot+1）
 *   reps      +4  u16
 *   lapses    +6  u16
 *   时间      +10 f64 TDateTime
 *   评分      +24 u8（Item 1..5 / Topic Next=10 / Done=11 / Forget=12）
 *   新间隔    +25 u16（原版存 新间隔×1000；65535 = 未记录）
 * ```
 *
 * 空行（槽位号 = 0 的残留行）由数据层过滤掉，不会出现在表里。
 */
@Composable
fun HistoryTable(
    rows: List<HistoryRow>,
    modifier: Modifier = Modifier,
    maxHeight: Dp = 300.dp,
    slotColumn: Boolean = true
) {
    Column(modifier) {
        Header(slotColumn)
        HLine()
        if (rows.isEmpty()) {
            EmptyHint("没有复习历史（RepetitionHistory.dat 为空，或该元素还没复习过）")
        } else {
            LazyColumn(Modifier.fillMaxWidth().heightIn(max = maxHeight)) {
                items(rows) { r -> HistoryLine(r, slotColumn) }
            }
        }
    }
}

// 列宽（dp）：所有行共用，保证表头与数据对齐
private val W_ROW = 44.dp
private val W_SLOT = 52.dp
private val W_REPS = 44.dp
private val W_LAPSES = 54.dp
private val W_WHEN = 128.dp
private val W_GRADE = 96.dp
private val W_NEWIV = 76.dp

@Composable
private fun Header(slotColumn: Boolean) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        HeadCell("#", W_ROW, TextAlign.End)
        if (slotColumn) HeadCell("槽位", W_SLOT, TextAlign.End)
        HeadCell("reps", W_REPS, TextAlign.End)
        HeadCell("lapses", W_LAPSES, TextAlign.End)
        HeadCell("时间", W_WHEN)
        HeadCell("评分", W_GRADE)
        HeadCell("新间隔", W_NEWIV, TextAlign.End)
    }
}

@Composable
private fun HeadCell(text: String, width: Dp, align: TextAlign = TextAlign.Start) {
    Text(
        text,
        modifier = Modifier.width(width).padding(horizontal = 4.dp),
        fontSize = 10.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = AppTheme.colors.textSecondary,
        textAlign = align,
        maxLines = 1
    )
}

@Composable
private fun HistoryLine(row: HistoryRow, slotColumn: Boolean) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Cell(row.row.toString(), W_ROW, TextAlign.End, mono = true)
        if (slotColumn) {
            Cell("#${row.slot}", W_SLOT, TextAlign.End, mono = true, color = AppTheme.colors.primary)
        }
        Cell(row.reps.toString(), W_REPS, TextAlign.End, mono = true)
        Cell(
            row.lapses.toString(), W_LAPSES, TextAlign.End, mono = true,
            color = if (row.lapses > 0) AppTheme.colors.danger else AppTheme.colors.textSecondary
        )
        Cell(row.whenDate.ifBlank { "—" }, W_WHEN, TextAlign.Start, mono = true)
        GradeCell(row.grade, W_GRADE)
        Cell(
            if (row.newIntervalMs == 0xFFFF) "—" else "${row.newIntervalMs / 1000} d",
            W_NEWIV, TextAlign.End, mono = true
        )
    }
    HLine()
}

@Composable
private fun RowScope.Cell(
    text: String,
    width: Dp,
    align: TextAlign = TextAlign.Start,
    mono: Boolean = false,
    color: Color = AppTheme.colors.textPrimary
) {
    Text(
        text,
        modifier = Modifier.width(width).padding(horizontal = 4.dp),
        fontSize = 11.5.sp,
        color = color,
        textAlign = align,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default
    )
}

@Composable
private fun RowScope.GradeCell(grade: Int, width: Dp) {
    val (label, color) = gradeLabel(grade)
    Box(Modifier.width(width).padding(horizontal = 4.dp), contentAlignment = Alignment.CenterStart) {
        SmallPill(label, color, Modifier)
    }
}

/** 评分码 → 显示名 + 颜色（与原版五档 + Topic 动作码一致） */
@Composable
fun gradeLabel(grade: Int): Pair<String, Color> {
    val colors = AppTheme.colors
    return when (grade) {
        1 -> "Bad 1" to colors.danger
        2 -> "Fail 2" to colors.danger
        3 -> "Pass 3" to colors.warning
        4 -> "Good 4" to colors.success
        5 -> "Bright 5" to colors.success
        10 -> "Next" to colors.topic
        11 -> "Done" to colors.textSecondary
        12 -> "Forget" to colors.warning
        else -> "码 $grade" to colors.textDisabled
    }
}

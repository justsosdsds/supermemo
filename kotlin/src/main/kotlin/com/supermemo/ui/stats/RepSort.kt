package com.supermemo.ui.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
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
import com.supermemo.engine.RepHistory
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  重复排序（`uRepSortDlg` 9h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 复习历史行的可排序列表：点表头切换字段，再点同字段切换升/降序。
 * 排序是纯函数 [RepHistory.sortRows]（单测覆盖）。
 *
 * 注意：`INTERVAL` 字段在 `+25 = 65535`（未记录）时是 null，**永远排在最后**。
 */
@Composable
fun RepSortPanel(
    rows: List<RepHistory.DetailRow>,
    modifier: Modifier = Modifier,
    maxHeight: Dp = 380.dp
) {
    val colors = AppTheme.colors
    val nonEmpty = remember(rows) { RepHistory.nonEmpty(rows) }
    var field by remember { mutableStateOf(RepHistory.SortField.DATE) }
    var ascending by remember { mutableStateOf(false) }

    val sorted = remember(nonEmpty, field, ascending) {
        RepHistory.sortRows(nonEmpty, field, ascending)
    }

    Column(modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "复习历史排序 · ${sorted.size} 行",
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary
            )
            Spacer(Modifier.weight(1f))
            Text("点表头切换字段 / 再点切换升降序", fontSize = 10.sp, color = colors.textDisabled)
        }
        Spacer(Modifier.height(Sp.xs))
        SortHeader(field, ascending) { f ->
            if (field == f) ascending = !ascending else {
                field = f
                ascending = f != RepHistory.SortField.DATE
            }
        }
        HLine()
        if (sorted.isEmpty()) {
            EmptyHint("没有可排序的历史行")
            return@Column
        }
        LazyColumn(Modifier.fillMaxWidth().heightIn(max = maxHeight)) {
            items(sorted, key = { it.row }) { r -> SortLine(r) }
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            "当前排序：${field.label} ${if (ascending) "↑ 升序" else "↓ 降序"}；" +
                "未记录的「新间隔」(65535) 永远排最后。",
            fontSize = 10.sp,
            color = colors.textDisabled
        )
    }
}

@Composable
private fun SortHeader(
    field: RepHistory.SortField,
    ascending: Boolean,
    onField: (RepHistory.SortField) -> Unit
) {
    Row(
        Modifier.fillMaxWidth().background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.s, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SortHead("行号", RepHistory.SortField.ROW, field, ascending, 42.dp, TextAlign.End, onField)
        SortHead("槽位", RepHistory.SortField.SLOT, field, ascending, 52.dp, TextAlign.End, onField)
        SortHead("日期", RepHistory.SortField.DATE, field, ascending, 128.dp, TextAlign.Start, onField)
        SortHead("评分", RepHistory.SortField.GRADE, field, ascending, 76.dp, TextAlign.Start, onField)
        SortHead("reps", RepHistory.SortField.REPS, field, ascending, 44.dp, TextAlign.End, onField)
        SortHead("lapses", RepHistory.SortField.LAPSES, field, ascending, 54.dp, TextAlign.End, onField)
        SortHead("AF", null, field, ascending, 62.dp, TextAlign.End, onField)
        SortHead("新间隔", RepHistory.SortField.INTERVAL, field, ascending, 74.dp, TextAlign.End, onField)
    }
}

@Composable
private fun SortHead(
    text: String,
    field: RepHistory.SortField?,
    current: RepHistory.SortField,
    ascending: Boolean,
    width: Dp,
    align: TextAlign,
    onField: (RepHistory.SortField) -> Unit
) {
    val active = field != null && field == current
    val label = if (active) text + if (ascending) " ↑" else " ↓" else text
    Text(
        label,
        modifier = Modifier
            .width(width)
            .padding(horizontal = 3.dp, vertical = 4.dp)
            .then(
                if (field != null) Modifier.clickable { onField(field) } else Modifier
            ),
        fontSize = 10.5.sp,
        fontWeight = if (active) FontWeight.Bold else FontWeight.SemiBold,
        color = if (active) AppTheme.colors.primary else AppTheme.colors.textSecondary,
        textAlign = align,
        maxLines = 1
    )
}

@Composable
private fun SortLine(r: RepHistory.DetailRow) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SCell(r.row.toString(), 42.dp, TextAlign.End)
        SCell("#${r.slot}", 52.dp, TextAlign.End, colors.primary)
        SCell(r.whenDate.ifBlank { "—" }, 128.dp, TextAlign.Start)
        val (gradeText, gradeTint) = gradeLabel(r.grade)
        Box(Modifier.width(76.dp).padding(horizontal = 3.dp)) {
            SmallPill(gradeText, gradeTint)
        }
        SCell(r.reps.toString(), 44.dp, TextAlign.End)
        SCell(
            r.lapses.toString(), 54.dp, TextAlign.End,
            if (r.lapses > 0) colors.danger else colors.textSecondary
        )
        SCell(
            if (r.af > 0) String.format(java.util.Locale.ROOT, "%.3f", r.af) else "—",
            62.dp, TextAlign.End
        )
        SCell(
            r.recordedIntervalDays?.let { "$it d" } ?: "—",
            74.dp, TextAlign.End,
            if (r.recordedIntervalDays != null) colors.success else colors.textDisabled
        )
    }
    HLine()
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.SCell(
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
        overflow = TextOverflow.Ellipsis,
        fontFamily = FontFamily.Monospace
    )
}

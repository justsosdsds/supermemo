package com.supermemo.ui.browser

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Checkbox
import androidx.compose.material.CheckboxDefaults
import androidx.compose.material.DropdownMenu
import androidx.compose.material.DropdownMenuItem
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.Search
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp

/**
 * 功能组 4 共用的小部件：筛选胶囊 / 字段选择 / 范围选择 / 高亮文本。
 *
 * 这些部件只出现在 `ui/browser/` 里（查找、替换、可视化浏览器），
 * 所以放在本文件而不是 `ui/theme/Components.kt`（那个文件不归本模块所有）。
 */

/** 筛选胶囊（与 BrowserScreen 的观感一致） */
@Composable
fun BrowserChip(label: String, selected: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .background(
                if (selected) AppTheme.colors.primaryBg else AppTheme.colors.surfaceAlt,
                RoundedCornerShape(Rad.pill)
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 4.dp)
    ) {
        Text(
            label,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) AppTheme.colors.primary else AppTheme.colors.textSecondary
        )
    }
}

/** 带标签的复选框一行（整行可点） */
@Composable
fun OptionToggle(label: String, checked: Boolean, enabled: Boolean = true, onToggle: () -> Unit) {
    Row(
        Modifier
            .clickable(enabled = enabled) { onToggle() }
            .padding(horizontal = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(
            checked = checked,
            onCheckedChange = null,
            enabled = enabled,
            colors = CheckboxDefaults.colors(checkedColor = AppTheme.colors.primary)
        )
        Text(
            label,
            fontSize = 11.5.sp,
            color = if (enabled) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled
        )
    }
}

/** 查询字段：标题 / 正文 / 两者 */
@Composable
fun FieldPicker(field: Search.Field, onChange: (Search.Field) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("字段", fontSize = 11.sp, color = AppTheme.colors.textSecondary)
        Spacer(Modifier.width(6.dp))
        for (f in Search.Field.choices) {
            BrowserChip(f.label, field == f) { onChange(f) }
            Spacer(Modifier.width(4.dp))
        }
    }
}

/** 查询范围：全部 / 当前子树 / 浏览器筛选结果 */
@Composable
fun ScopePicker(scope: Search.Scope, onChange: (Search.Scope) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("范围", fontSize = 11.sp, color = AppTheme.colors.textSecondary)
        Spacer(Modifier.width(6.dp))
        Box {
            BrowserChip(scope.label + " ▾", selected = true) { open = true }
            DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                for (s in Search.Scope.choices) {
                    DropdownMenuItem(onClick = {
                        onChange(s)
                        open = false
                    }) {
                        Text(
                            s.label + if (scope == s) "  ✓" else "",
                            fontSize = 12.sp
                        )
                    }
                }
            }
        }
    }
}

/** 把命中词画成高亮（matches 是码点区间） */
@Composable
fun HighlightedText(
    text: String,
    matches: List<Search.Match>,
    fontSize: TextUnit = 12.sp,
    color: Color = AppTheme.colors.textPrimary,
    maxLines: Int = 1,
    modifier: Modifier = Modifier
) {
    if (matches.isEmpty()) {
        Text(
            text,
            fontSize = fontSize,
            color = color,
            maxLines = maxLines,
            overflow = TextOverflow.Ellipsis,
            modifier = modifier
        )
        return
    }
    Text(
        annotatedWithMatches(text, matches),
        fontSize = fontSize,
        color = color,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
    )
}

/** 片段高亮：区间是片段字符串里的 UTF-16 下标 */
@Composable
fun HighlightedSnippet(
    text: String,
    highlight: Pair<Int, Int>?,
    fontSize: TextUnit = 11.sp,
    modifier: Modifier = Modifier
) {
    val annotated = if (highlight == null || highlight.second <= highlight.first) {
        AnnotatedString(text)
    } else {
        buildAnnotatedString {
            val s = highlight.first.coerceIn(0, text.length)
            val e = highlight.second.coerceIn(s, text.length)
            if (s > 0) append(text.substring(0, s))
            withStyle(highlightStyle()) { append(text.substring(s, e)) }
            if (e < text.length) append(text.substring(e))
        }
    }
    Text(
        annotated,
        fontSize = fontSize,
        color = AppTheme.colors.textSecondary,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
    )
}

@Composable
private fun highlightStyle(): SpanStyle = SpanStyle(
    background = AppTheme.colors.warning.copy(alpha = if (AppTheme.isDark) 0.35f else 0.25f),
    color = AppTheme.colors.textPrimary,
    fontWeight = FontWeight.SemiBold
)

@Composable
private fun annotatedWithMatches(text: String, matches: List<Search.Match>): AnnotatedString {
    val style = highlightStyle()
    return buildAnnotatedString {
        val ranges = matches
            .map { Search.charRangeOf(text, it) }
            .filter { it.first < it.second }
            .sortedBy { it.first }
        var cursor = 0
        for (r in ranges) {
            val s = r.first.coerceIn(cursor, text.length)
            val e = r.second.coerceIn(s, text.length)
            if (e <= s) continue
            if (s > cursor) append(text.substring(cursor, s))
            withStyle(style) { append(text.substring(s, e)) }
            cursor = e
        }
        if (cursor < text.length) append(text.substring(cursor))
    }
}

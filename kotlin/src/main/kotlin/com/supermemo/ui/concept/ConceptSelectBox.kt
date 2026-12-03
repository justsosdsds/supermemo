package com.supermemo.ui.concept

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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.DropdownMenu
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ConceptItem
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill

/**
 * ═══════════════════════════════════════════════════════════════
 *  概念选择框（`uConceptSelectBox` 的 Compose 版，可复用控件）
 * ═══════════════════════════════════════════════════════════════
 *
 * 一个**可搜索的下拉**：输入框过滤概念名 / 槽位号，点一行选中。
 * 供概念编辑器、链接面板、导入目标、过滤条件等界面复用。
 *
 * 数据来自 `KnowledgeStore.allConcepts()`（真实 Concept 注册表），
 * 本控件不读盘、不写盘，只是纯展示 + 回调。
 *
 * @param allowNone true 时列表第一项是「（无概念）」，回调 0
 * @param initiallyExpanded 截图/演示用：打开界面时直接展开
 */
@Composable
fun ConceptSelectBox(
    concepts: List<ConceptItem>,
    selectedSlot: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    label: String = "概念",
    enabled: Boolean = true,
    allowNone: Boolean = false,
    noneLabel: String = "（无概念）",
    initiallyExpanded: Boolean = false
) {
    val colors = AppTheme.colors
    var expanded by remember { mutableStateOf(initiallyExpanded) }
    var query by remember { mutableStateOf("") }

    val selected = concepts.firstOrNull { it.slot == selectedSlot }
    val selectedText = when {
        selected != null -> selected.name.ifBlank { "（未命名概念）" }
        allowNone && selectedSlot <= 0 -> noneLabel
        else -> "未选择概念"
    }
    val filtered = remember(concepts, query) {
        val q = query.trim()
        if (q.isEmpty()) {
            concepts
        } else {
            concepts.filter {
                it.name.contains(q, ignoreCase = true) || it.slot.toString().contains(q)
            }
        }
    }

    Box(modifier) {
        Row(
            Modifier
                .fillMaxWidth()
                .background(
                    if (enabled) colors.surface else colors.surfaceAlt,
                    RoundedCornerShape(4.dp)
                )
                .clickable(enabled = enabled) { expanded = true }
                .padding(horizontal = Sp.s, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(label, fontSize = 11.sp, color = colors.textSecondary, modifier = Modifier.width(56.dp))
            Text(
                selectedText,
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Medium,
                color = if (selected != null || (allowNone && selectedSlot <= 0)) colors.textPrimary
                else colors.textDisabled,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            if (selected != null) {
                Spacer(Modifier.width(4.dp))
                SmallPill("#${selected.slot}", colors.concept)
            }
            Spacer(Modifier.width(6.dp))
            Text(if (expanded) "▴" else "▾", fontSize = 11.sp, color = colors.textSecondary)
        }

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            modifier = Modifier.width(360.dp).background(colors.surface)
        ) {
            Column(Modifier.padding(horizontal = Sp.s)) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    label = { Text("搜索概念…", fontSize = 11.sp) },
                    modifier = Modifier.fillMaxWidth().padding(vertical = Sp.xs)
                )
                HLine()
                if (allowNone) {
                    ConceptMenuRow(
                        name = noneLabel,
                        slot = 0,
                        memberCount = 0,
                        selected = selectedSlot <= 0,
                        onClick = {
                            onSelect(0)
                            expanded = false
                        }
                    )
                }
                if (filtered.isEmpty()) {
                    Text(
                        "没有匹配的概念",
                        fontSize = 11.5.sp,
                        color = colors.textDisabled,
                        modifier = Modifier.padding(vertical = Sp.m)
                    )
                } else {
                    // ⚠ DropdownMenu 的弹出层会做 intrinsic measurement，LazyColumn 在里面会抛
                    // 「Asking for intrinsic measurements of SubcomposeLayout layouts is not supported」。
                    // 这里用普通可滚动 Column（概念数量是几十级，不需要虚拟化）。
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(max = 260.dp)
                            .verticalScroll(rememberScrollState())
                    ) {
                        for (c in filtered) {
                            ConceptMenuRow(
                                name = c.name.ifBlank { "（未命名概念）" },
                                slot = c.slot,
                                memberCount = c.memberCount,
                                selected = c.slot == selectedSlot,
                                onClick = {
                                    onSelect(c.slot)
                                    expanded = false
                                }
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ConceptMenuRow(
    name: String,
    slot: Int,
    memberCount: Int,
    selected: Boolean,
    onClick: () -> Unit
) {
    val colors = AppTheme.colors
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (selected) colors.selected else colors.surface,
                RoundedCornerShape(4.dp)
            )
            .clickable(onClick = onClick)
            .padding(horizontal = Sp.s, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (slot > 0) {
            SmallPill("#$slot", colors.concept)
        } else {
            SmallPill("—", colors.textDisabled)
        }
        Spacer(Modifier.width(7.dp))
        Text(
            name,
            fontSize = 12.sp,
            color = colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        if (slot > 0) {
            Spacer(Modifier.width(6.dp))
            Text("$memberCount 成员", fontSize = 10.sp, color = colors.textSecondary)
        }
        if (selected) {
            Spacer(Modifier.width(6.dp))
            Text("✓", fontSize = 12.sp, color = colors.primary)
        }
    }
    Spacer(Modifier.height(2.dp))
}

package com.supermemo.ui.browser

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.DropdownMenu
import androidx.compose.material.DropdownMenuItem
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.ui.AppController
import com.supermemo.ui.Fmt
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════
 *  元素浏览器（原版 Browser，功能组 4）
 * ═══════════════════════════════════════════════════════════════
 *
 * 一张表：槽位 / 类型 / 标题 / reps / 间隔 / 下次复习 / 优先级。
 *   · 筛选：全部 / Topic / Item / 已记 / 未记 / 到期   （[BrowserFilter]）
 *   · 排序：槽位 / 标题 / reps / 间隔 / 下次复习 / 优先级（[BrowserSort]）
 *   · 点击行 → [onOpenElement]（由宿主决定打开到哪里）
 *
 * 数据全部来自 [AppController.reader]（= 已实现的 `CollectionStore`），
 * 不读任何私有文件，也没有假数据分支。
 *
 * 用法（独立窗口 / 覆盖层）：
 * ```kotlin
 * BrowserScreen(controller = controller, onOpenElement = { controller.selectSlot(it) })
 * ```
 */
@Composable
fun BrowserScreen(
    controller: AppController,
    onOpenElement: (Int) -> Unit,
    modifier: Modifier = Modifier,
    onClose: (() -> Unit)? = null
) {
    val reader = controller.reader
    val revision = controller.revision
    val dueSlots = controller.dueSlots

    // 筛选/排序状态放在 [BrowserState]（查找/可视化浏览器共用同一份，
    // 见 BrowserState.kt 的说明）。这里只是把这几个字段绑到共享状态上。
    var filter by BrowserState.filterState
    var sort by BrowserState.sortState
    var descending by BrowserState.descendingState
    var query by BrowserState.queryState
    var sortMenuOpen by remember { mutableStateOf(false) }

    val allRows: List<ElementView> = remember(revision, reader) {
        val r = reader ?: return@remember emptyList()
        r.allSlots().mapNotNull { s -> runCatching { r.element(s) }.getOrNull() }
    }
    val priorityOf: Map<Int, Int> = remember(revision, reader) {
        val q = runCatching { reader?.queue() }.getOrNull() ?: return@remember emptyMap()
        q.withIndex().associate { (i, slot) -> slot to i + 1 }
    }

    val rows: List<ElementView> = remember(allRows, filter, sort, descending, query, dueSlots, priorityOf) {
        val q = query.trim()
        allRows
            .filter { filter.matches(it, it.slot in dueSlots) }
            .filter {
                q.isEmpty() || it.title.contains(q, ignoreCase = true) || it.slot.toString() == q
            }
            .sortedWith(sort.comparator { priorityOf[it] ?: Int.MAX_VALUE })
            .let { if (descending) it.reversed() else it }
    }

    Column(modifier.fillMaxSize().background(AppTheme.colors.background)) {
        // ── 顶栏 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "元素浏览器",
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = AppTheme.colors.textPrimary
            )
            Spacer(Modifier.width(Sp.s))
            Text(
                "${rows.size} / ${allRows.size} 个元素",
                fontSize = 11.sp,
                color = AppTheme.colors.textSecondary
            )
            Spacer(Modifier.weight(1f))
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                singleLine = true,
                textStyle = androidx.compose.ui.text.TextStyle(fontSize = 12.sp),
                placeholder = { Text("筛选标题 / 槽位", fontSize = 11.sp) },
                colors = TextFieldDefaults.outlinedTextFieldColors(
                    focusedBorderColor = AppTheme.colors.primary,
                    unfocusedBorderColor = AppTheme.colors.border,
                    backgroundColor = AppTheme.colors.surface
                ),
                modifier = Modifier.width(190.dp).height(40.dp)
            )
            Spacer(Modifier.width(Sp.s))
            SecondaryButton(
                text = "${sort.label}${if (descending) " ↓" else " ↑"}",
                onClick = { sortMenuOpen = true }
            )
            Box {
                DropdownMenu(expanded = sortMenuOpen, onDismissRequest = { sortMenuOpen = false }) {
                    for (s in BrowserSort.choices) {
                        DropdownMenuItem(onClick = {
                            if (sort == s) descending = !descending else {
                                sort = s
                                descending = false
                            }
                            sortMenuOpen = false
                        }) {
                            Text(
                                s.label + if (sort == s) (if (descending) "  ↓" else "  ↑") else "",
                                fontSize = 12.sp
                            )
                        }
                    }
                }
            }
            if (onClose != null) {
                Spacer(Modifier.width(Sp.xs))
                SecondaryButton(text = "关闭", onClick = onClose)
            }
        }

        // ── 筛选条 ──
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(Sp.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            for (f in BrowserFilter.choices) {
                FilterPill(
                    label = f.label,
                    selected = filter == f,
                    onClick = { filter = f }
                )
            }
        }
        Spacer(Modifier.height(Sp.xs))
        HLine()

        // ── 表头 ──
        TableHeader()

        if (rows.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                EmptyHint(
                    when {
                        !controller.hasCollection -> "未打开集合"
                        allRows.isEmpty() -> "集合里没有活元素"
                        else -> "当前筛选条件下没有元素"
                    },
                    modifier = Modifier.padding(top = 40.dp)
                )
            }
        } else {
            LazyColumn(Modifier.fillMaxSize()) {
                items(items = rows, key = { it.slot }) { view ->
                    BrowserRow(
                        view = view,
                        priority = priorityOf[view.slot] ?: 0,
                        due = view.slot in dueSlots,
                        selected = controller.currentSlot == view.slot,
                        onClick = { onOpenElement(view.slot) }
                    )
                }
            }
        }
    }
}

@Composable
private fun TableHeader() {
    Row(
        Modifier
            .fillMaxWidth()
            .background(AppTheme.colors.surfaceAlt)
            .padding(horizontal = Sp.m, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        HeadCell("槽位", 58.dp)
        HeadCell("类型", 78.dp)
        Box(Modifier.weight(1f)) { HeadText("标题") }
        HeadCell("reps", 52.dp)
        HeadCell("间隔", 60.dp)
        HeadCell("下次复习", 108.dp)
        HeadCell("优先级", 66.dp)
    }
}

@Composable
private fun HeadCell(text: String, width: androidx.compose.ui.unit.Dp) =
    Box(Modifier.width(width)) { HeadText(text) }

@Composable
private fun HeadText(text: String) {
    Text(
        text,
        fontSize = 10.5.sp,
        fontWeight = FontWeight.Bold,
        color = AppTheme.colors.textSecondary,
        maxLines = 1
    )
}

@Composable
private fun BrowserRow(
    view: ElementView,
    priority: Int,
    due: Boolean,
    selected: Boolean,
    onClick: () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(if (selected) AppTheme.colors.selected else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = Sp.m, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "#${view.slot}",
            fontSize = 11.5.sp,
            fontFamily = FontFamily.Monospace,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.width(58.dp)
        )
        Box(Modifier.width(78.dp)) { TypeBadge(view.type) }
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            Text(
                view.title.ifBlank { "（无标题）" },
                fontSize = 12.sp,
                color = AppTheme.colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false)
            )
            if (due) {
                Spacer(Modifier.width(6.dp))
                Text("到期", fontSize = 9.5.sp, color = AppTheme.colors.warning, fontWeight = FontWeight.SemiBold)
            }
            if (view.type == ElementType.CONCEPT) {
                Spacer(Modifier.width(6.dp))
                Text("概念", fontSize = 9.5.sp, color = AppTheme.colors.concept, fontWeight = FontWeight.SemiBold)
            }
        }
        NumCell(view.reps.toString(), 52.dp)
        NumCell("${view.interval}d", 60.dp)
        Box(Modifier.width(108.dp)) {
            Text(
                Fmt.date(view.nextRep),
                fontSize = 11.sp,
                color = if (due) AppTheme.colors.warning else AppTheme.colors.textSecondary,
                maxLines = 1
            )
        }
        Box(Modifier.width(66.dp)) {
            Text(
                if (priority > 0) "#$priority" else "—",
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace,
                color = AppTheme.colors.textSecondary
            )
        }
    }
    HLine(Modifier.padding(horizontal = Sp.m))
}

@Composable
private fun NumCell(text: String, width: androidx.compose.ui.unit.Dp) {
    Text(
        text,
        fontSize = 11.sp,
        fontFamily = FontFamily.Monospace,
        color = AppTheme.colors.textSecondary,
        modifier = Modifier.width(width),
        maxLines = 1
    )
}

@Composable
private fun FilterPill(label: String, selected: Boolean, onClick: () -> Unit) {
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

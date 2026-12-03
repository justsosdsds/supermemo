package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Icon
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Assignment
import androidx.compose.material.icons.outlined.HelpOutline
import androidx.compose.material.icons.outlined.Lightbulb
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.Sp
import java.awt.Cursor

// ═══════════════════════════════════════════════════════════════
//  左栏：Contents 知识树
//
//  · 懒加载：只有展开的节点才 childrenOf()，折叠的节点不读子节点
//  · 类型图标 / 到期小圆点 / 子元素计数
//  · 当前元素高亮
// ═══════════════════════════════════════════════════════════════

data class TreeRow(
    val slot: Int,
    val depth: Int,
    val title: String,
    val type: Int,
    val childCount: Int,
    val expanded: Boolean,
    val due: Boolean
)

@Composable
fun ContentsPanel(controller: AppController, modifier: Modifier = Modifier) {
    val expanded = controller.expanded
    val revision = controller.revision
    val rootSlot = controller.rootSlot
    val listState = rememberLazyListState()

    val rows = remember(controller.reader, revision, expanded, rootSlot) {
        flattenTree(controller)
    }

    Column(modifier.fillMaxHeight()) {
        // ── 面板头 ──
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = Sp.m, end = Sp.s, top = Sp.s, bottom = Sp.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "Contents",
                fontWeight = FontWeight.Bold,
                fontSize = 12.5.sp,
                color = AppTheme.colors.textPrimary
            )
            Spacer(Modifier.width(6.dp))
            Text("${rows.size} 项", fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
            Spacer(Modifier.weight(1f))
            IconAction(
                icon = Icons.Default.Refresh,
                tooltip = "刷新集合（F5）",
                enabled = controller.hasCollection,
                size = 26.dp,
                onClick = { controller.refreshCollection() }
            )
        }
        HLine()

        if (!controller.hasCollection) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("未打开集合", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
            }
            return@Column
        }

        // ── 树 ──
        Box(Modifier.weight(1f).fillMaxWidth()) {
            LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
                items(rows, key = { it.slot }) { row ->
                    TreeItemRow(
                        row = row,
                        selected = row.slot == controller.currentSlot,
                        onSelect = { controller.selectSlot(row.slot) },
                        onToggle = { controller.toggleExpanded(row.slot) }
                    )
                }
            }
        }

        HLine()
        // ── 面板脚 ──
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("到期 ${controller.dueSlots.size}", fontSize = 10.5.sp, color = AppTheme.colors.warning)
            Spacer(Modifier.weight(1f))
            Text(
                if (controller.readOnly) "只读" else "可写",
                fontSize = 10.5.sp,
                color = if (controller.readOnly) AppTheme.colors.textDisabled else AppTheme.colors.success
            )
        }
    }
}

private fun flattenTree(controller: AppController): List<TreeRow> {
    val root = controller.rootSlot
    if (root <= 0 || controller.reader == null) return emptyList()
    val out = ArrayList<TreeRow>(64)
    val seen = HashSet<Int>()

    fun visit(slot: Int, depth: Int) {
        if (depth > 24 || !seen.add(slot)) return
        val el = controller.elementOf(slot) ?: return
        val isOpen = controller.isExpanded(slot)
        // 只读当前这一层的子节点（懒加载：不展开就不会递归下去）
        val kids = controller.childrenOf(slot)
        out += TreeRow(
            slot = slot,
            depth = depth,
            title = el.title.ifBlank { "（无标题）" },
            type = el.type,
            childCount = kids.size,
            expanded = isOpen,
            due = controller.isDue(slot)
        )
        if (isOpen) for (k in kids) visit(k, depth + 1)
    }
    visit(root, 0)
    return out
}

@Composable
private fun TreeItemRow(
    row: TreeRow,
    selected: Boolean,
    onSelect: () -> Unit,
    onToggle: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        selected -> AppTheme.colors.selected
        hovered -> AppTheme.colors.hover
        else -> Color.Transparent
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(27.dp)
            .padding(horizontal = 2.dp, vertical = 1.dp)
            .background(bg, RoundedCornerShape(4.dp))
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onSelect() }
            .padding(start = (row.depth * 13).dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        // 展开/折叠箭头
        Box(
            modifier = Modifier.size(16.dp).clickable(enabled = row.childCount > 0) { onToggle() },
            contentAlignment = Alignment.Center
        ) {
            if (row.childCount > 0) {
                Icon(
                    if (row.expanded) Icons.Default.KeyboardArrowDown else Icons.Default.KeyboardArrowRight,
                    contentDescription = if (row.expanded) "折叠" else "展开",
                    tint = AppTheme.colors.textSecondary,
                    modifier = Modifier.size(15.dp)
                )
            }
        }

        Icon(
            imageVector = typeIcon(row.type),
            contentDescription = AppController.typeName(row.type),
            tint = typeColor(row.type),
            modifier = Modifier.size(13.dp)
        )
        Spacer(Modifier.width(5.dp))

        Text(
            row.title,
            fontSize = 12.sp,
            color = if (selected) AppTheme.colors.primaryVariant else AppTheme.colors.textPrimary,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        if (row.childCount > 0) {
            Text(
                row.childCount.toString(),
                fontSize = 9.5.sp,
                color = AppTheme.colors.textDisabled,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
        }
        if (row.due) {
            Box(Modifier.size(6.dp).background(AppTheme.colors.warning, RoundedCornerShape(3.dp)))
            Spacer(Modifier.width(6.dp))
        }
    }
}

private fun typeIcon(type: Int): ImageVector = when (type) {
    ElementType.TOPIC -> Icons.Outlined.MenuBook
    ElementType.ITEM -> Icons.Outlined.HelpOutline
    ElementType.TASK -> Icons.Outlined.Assignment
    ElementType.CONCEPT -> Icons.Outlined.Lightbulb
    else -> Icons.Outlined.HelpOutline
}

@Composable
private fun typeColor(type: Int): Color = when (type) {
    ElementType.TOPIC -> AppTheme.colors.topic
    ElementType.ITEM -> AppTheme.colors.item
    ElementType.TASK -> AppTheme.colors.task
    ElementType.CONCEPT -> AppTheme.colors.concept
    else -> AppTheme.colors.textSecondary
}

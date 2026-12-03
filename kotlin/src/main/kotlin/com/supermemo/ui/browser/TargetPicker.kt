package com.supermemo.ui.browser

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Icon
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Search
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import java.awt.Cursor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  选择目标（对应原版 `uTargetDlg`，14 个处理器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版在「把元素移到另一个元素下面」「建立链接」「移动节点」时弹一个模态，
 * 让用户在知识树里挑一个目标。这里：
 *
 *   · 模态：[TargetPickerDialog]（树 + 搜索框 + 选择/取消，返回选中槽位）
 *   · 内嵌：[TargetPickerBody]（只有树 + 搜索，给 `ui/concept/LinkPanel.kt`、
 *     知识树拖拽等复用；文件不动，接线由集成方决定）
 *
 * 树是**懒展开**的（只有展开的节点才 `childrenOf`），搜索是标题子串匹配
 * （中文按码点处理，不按字节切）。
 *
 * 用法：
 * ```kotlin
 * if (pickTarget) {
 *     TargetPickerDialog(
 *         controller = controller,
 *         title = "选择要链接的目标元素",
 *         excludeSlots = setOf(controller.currentSlot),
 *         onPick = { slot -> controller.note("目标 #$slot") },
 *         onDismiss = { pickTarget = false }
 *     )
 * }
 * ```
 */
@Composable
fun TargetPickerDialog(
    controller: AppController,
    onPick: (Int) -> Unit,
    onDismiss: () -> Unit,
    title: String = "选择目标元素",
    hint: String = "用于「移到另一个元素下面」「建立链接」等操作",
    preselect: Int = 0,
    excludeSlots: Set<Int> = emptySet(),
    allowSlots: (Int) -> Boolean = { true },
    confirmLabel: String = "选择",
    initialQuery: String = ""
) {
    var selected by remember { mutableStateOf(preselect) }

    fun confirm() {
        if (selected > 0 && selected !in excludeSlots && allowSlots(selected)) {
            onPick(selected)
            onDismiss()
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(820.dp).height(680.dp),
            color = AppTheme.colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = BorderStroke(1.dp, AppTheme.colors.border),
            elevation = 14.dp
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .padding(Sp.l)
                    .onPreviewKeyEvent { e ->
                        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (e.key) {
                            Key.Enter, Key.DirectionCenter -> {
                                confirm()
                                true
                            }

                            Key.Escape -> {
                                onDismiss()
                                true
                            }

                            else -> false
                        }
                    }
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        title,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = AppTheme.colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    Text("uTargetDlg", fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(2.dp))
                Text(hint, fontSize = 11.sp, color = AppTheme.colors.textSecondary)
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))

                TargetPickerBody(
                    controller = controller,
                    selectedSlot = selected,
                    onSelectSlot = { selected = it },
                    onDoubleClickSlot = { slot ->
                        selected = slot
                        confirm()
                    },
                    modifier = Modifier.weight(1f),
                    excludeSlots = excludeSlots,
                    allowSlots = allowSlots,
                    initialQuery = initialQuery
                )

                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        if (selected > 0) "已选：#$selected ${controller.titleOf(selected)}"
                        else "在树里点一个元素，或用搜索框过滤",
                        fontSize = 11.sp,
                        color = if (selected > 0) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    SecondaryButton(text = "取消", onClick = onDismiss)
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(
                        text = confirmLabel,
                        enabled = selected > 0 && selected !in excludeSlots && allowSlots(selected),
                        onClick = { confirm() }
                    )
                }
            }
        }
    }
}

/**
 * 可内嵌的选择器本体：搜索框 + 知识树。
 *
 * @param onDoubleClickSlot 双击回调（对话框用它直接确认；内嵌场景可传 null 只看单击）
 */
@Composable
fun TargetPickerBody(
    controller: AppController,
    selectedSlot: Int,
    onSelectSlot: (Int) -> Unit,
    modifier: Modifier = Modifier,
    onDoubleClickSlot: ((Int) -> Unit)? = null,
    excludeSlots: Set<Int> = emptySet(),
    allowSlots: (Int) -> Boolean = { true },
    initialQuery: String = ""
) {
    val revision = controller.revision
    val rootSlot = if (controller.rootSlot > 0) controller.rootSlot else 1
    var query by remember { mutableStateOf(initialQuery) }
    var expanded by remember(rootSlot) { mutableStateOf(setOf(rootSlot)) }

    fun allowed(slot: Int): Boolean = slot !in excludeSlots && allowSlots(slot)

    val trimmed = query.trim()
    val matches = remember(revision, trimmed, rootSlot) {
        if (trimmed.isEmpty()) {
            emptyList()
        } else {
            val r = controller.reader ?: return@remember emptyList()
            val lower = trimmed
            val out = ArrayList<Int>()
            for (slot in runCatching { r.allSlots() }.getOrDefault(emptyList())) {
                if (allowed(slot) &&
                    runCatching { r.title(slot) }.getOrDefault("").contains(lower, ignoreCase = true)
                ) {
                    out.add(slot)
                    if (out.size >= 200) break
                }
            }
            out
        }
    }

    val rows = remember(revision, expanded, rootSlot) {
        flattenTree(controller, rootSlot, expanded)
    }

    Column(modifier.fillMaxSize()) {
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            leadingIcon = {
                Icon(
                    Icons.Default.Search,
                    contentDescription = null,
                    tint = AppTheme.colors.textDisabled,
                    modifier = Modifier.size(16.dp)
                )
            },
            textStyle = TextStyle(fontSize = 12.sp),
            placeholder = { Text("按标题搜索（中文可用）", fontSize = 11.sp) },
            colors = TextFieldDefaults.outlinedTextFieldColors(
                focusedBorderColor = AppTheme.colors.primary,
                unfocusedBorderColor = AppTheme.colors.border,
                backgroundColor = AppTheme.colors.surface
            ),
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(Sp.s))

        when {
            trimmed.isNotEmpty() && matches.isEmpty() -> EmptyHint(
                "没有标题包含「$trimmed」的元素",
                modifier = Modifier.padding(top = 40.dp)
            )

            trimmed.isNotEmpty() -> LazyColumn(Modifier.fillMaxSize()) {
                items(items = matches, key = { it }) { slot ->
                    SearchResultRow(
                        controller = controller,
                        slot = slot,
                        selected = slot == selectedSlot,
                        onSelect = { onSelectSlot(slot) },
                        onDoubleClick = onDoubleClickSlot?.let { cb -> { cb(slot) } }
                    )
                }
            }

            else -> Box(Modifier.fillMaxSize()) {
                if (controller.reader == null) {
                    EmptyHint("未打开集合", modifier = Modifier.padding(top = 40.dp))
                } else {
                    LazyColumn(Modifier.fillMaxSize()) {
                        items(items = rows, key = { it.slot }) { row ->
                            TreePickRow(
                                row = row,
                                selected = row.slot == selectedSlot,
                                disabled = !allowed(row.slot),
                                onSelect = { if (allowed(row.slot)) onSelectSlot(row.slot) },
                                onDoubleClick = onDoubleClickSlot?.let { cb ->
                                    { if (allowed(row.slot)) cb(row.slot) }
                                },
                                onToggle = {
                                    expanded = if (row.slot in expanded) {
                                        expanded - row.slot
                                    } else {
                                        expanded + row.slot
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
    }
}

private data class PickRow(
    val slot: Int,
    val depth: Int,
    val title: String,
    val type: Int,
    val childCount: Int,
    val expanded: Boolean
)

private fun flattenTree(
    controller: AppController,
    rootSlot: Int,
    expanded: Set<Int>
): List<PickRow> {
    if (rootSlot <= 0 || controller.reader == null) return emptyList()
    val out = ArrayList<PickRow>(64)
    val seen = HashSet<Int>()

    fun visit(slot: Int, depth: Int) {
        if (depth > 32 || !seen.add(slot)) return
        val el = controller.elementOf(slot) ?: return
        val kids = controller.childrenOf(slot)
        val open = slot in expanded
        out.add(
            PickRow(
                slot = slot,
                depth = depth,
                title = el.title.ifBlank { "（无标题）" },
                type = el.type,
                childCount = kids.size,
                expanded = open
            )
        )
        if (open) for (k in kids) visit(k, depth + 1)
    }
    visit(rootSlot, 0)
    return out
}

@Composable
private fun TreePickRow(
    row: PickRow,
    selected: Boolean,
    disabled: Boolean,
    onSelect: () -> Unit,
    onDoubleClick: (() -> Unit)?,
    onToggle: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        selected -> AppTheme.colors.selected
        hovered && !disabled -> AppTheme.colors.hover
        else -> Color.Transparent
    }
    Row(
        Modifier
            .fillMaxWidth()
            .height(28.dp)
            .padding(horizontal = 2.dp, vertical = 1.dp)
            .background(bg, RoundedCornerShape(4.dp))
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .pointerInput(row.slot, disabled) {
                detectTapGestures(
                    onTap = { if (!disabled) onSelect() },
                    onDoubleTap = { if (!disabled) onDoubleClick?.invoke() }
                )
            }
            .padding(start = (row.depth * 14).dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier.size(16.dp).clickable(enabled = row.childCount > 0) { onToggle() },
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
        TypeBadge(row.type)
        Spacer(Modifier.width(6.dp))
        Text(
            row.title,
            fontSize = 12.sp,
            color = when {
                disabled -> AppTheme.colors.textDisabled
                selected -> AppTheme.colors.primaryVariant
                else -> AppTheme.colors.textPrimary
            },
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Text(
            "#${row.slot}",
            fontSize = 10.sp,
            fontFamily = FontFamily.Monospace,
            color = AppTheme.colors.textDisabled
        )
        if (disabled) {
            Spacer(Modifier.width(6.dp))
            Text("不可选", fontSize = 9.5.sp, color = AppTheme.colors.textDisabled)
        }
    }
}

@Composable
private fun SearchResultRow(
    controller: AppController,
    slot: Int,
    selected: Boolean,
    onSelect: () -> Unit,
    onDoubleClick: (() -> Unit)?
) {
    val view = controller.elementOf(slot)
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (selected) AppTheme.colors.selected else Color.Transparent,
                RoundedCornerShape(Rad.s)
            )
            .pointerInput(slot) {
                detectTapGestures(
                    onTap = { onSelect() },
                    onDoubleTap = { onDoubleClick?.invoke() }
                )
            }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "#$slot",
            fontSize = 11.sp,
            fontFamily = FontFamily.Monospace,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.width(52.dp)
        )
        Box(Modifier.width(76.dp)) { if (view != null) TypeBadge(view.type) }
        Text(
            view?.title?.ifBlank { "（无标题）" } ?: "",
            fontSize = 12.sp,
            color = AppTheme.colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
    }
    HLine(Modifier.padding(horizontal = Sp.xs))
}

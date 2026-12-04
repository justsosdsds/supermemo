package com.supermemo.ui.tree

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import com.supermemo.engine.TreeOps
import com.supermemo.ui.theme.AppTheme

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  TreeContextMenu —— 知识树右键菜单（自绘，不依赖 ContextMenuArea）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么不用 `ContextMenuArea`：Compose Desktop 1.6.11 还没有这个 API。
 * 这里用 `Popup` + 绝对像素坐标定位到鼠标位置；子菜单用同一个 Popup 内的
 * 第二列（`▶` 悬停展开），所以不会出现「点了父项子菜单就消失」的焦点问题。
 *
 * 菜单模型 [ContextMenuItem] 与 UI 无关，ContentsPanel 只负责把「这一项该干什么」
 * 翻译成 lambda；真正干活的是 `engine/TreeOps.kt`。
 */
data class ContextMenuItem(
    val label: String,
    val shortcut: String = "",
    val enabled: Boolean = true,
    val separatorBefore: Boolean = false,
    val hint: String = "",
    val children: List<ContextMenuItem> = emptyList(),
    val onClick: (() -> Unit)? = null
) {
    val hasSubmenu: Boolean get() = children.isNotEmpty()
}

/** 应用内剪贴板：存整棵子树的快照（不是系统文本剪贴板）。 */
object TreeClipboard {
    var snapshot by mutableStateOf<TreeOps.SubtreeSnapshot?>(null)
        private set

    fun put(s: TreeOps.SubtreeSnapshot) {
        snapshot = s
    }

    fun clear() {
        snapshot = null
    }
}

/** 固定像素位置（点击点）的 Popup 定位器；内容越界时往窗口内夹。 */
private class FixedPopupPosition(private val position: IntOffset) : PopupPositionProvider {
    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize
    ): IntOffset {
        var x = position.x
        var y = position.y
        if (x + popupContentSize.width > windowSize.width) {
            x = (windowSize.width - popupContentSize.width).coerceAtLeast(0)
        }
        if (y + popupContentSize.height > windowSize.height) {
            y = (windowSize.height - popupContentSize.height).coerceAtLeast(0)
        }
        return IntOffset(x.coerceAtLeast(0), y.coerceAtLeast(0))
    }
}

/**
 * @param x,y 窗口坐标（像素），来自 `LayoutCoordinates.localToWindow(点击点)`
 */
@Composable
fun TreeContextMenu(
    x: Int,
    y: Int,
    items: List<ContextMenuItem>,
    onDismiss: () -> Unit
) {
    var openIndex by remember { mutableStateOf(-1) }
    var openTop by remember { mutableStateOf(4.dp) }

    Popup(
        popupPositionProvider = FixedPopupPosition(IntOffset(x, y)),
        onDismissRequest = onDismiss,
        properties = PopupProperties(focusable = true, dismissOnClickOutside = true)
    ) {
        Row(Modifier.padding(2.dp)) {
            MenuColumn(
                items = items,
                modifier = Modifier.width(238.dp).menuCard(),
                onHoverItem = { index ->
                    if (index >= 0 && items.getOrNull(index)?.hasSubmenu == true) {
                        openIndex = index
                        // 子菜单 Y = 卡片上内边距 + 前面所有项的实际高度之和。
                        //
                        // ⚠ 2026-12-04 修 bug（用户截图反馈「子菜单位置偏移」）：
                        //   分隔符在 items 里是**独立的空标签项** `ContextMenuItem("", separatorBefore=true)`，
                        //   `MenuColumn` 渲染时画完 7dp 的分隔线就 `return@forEachIndexed` **不占 25dp 行**。
                        //   而原来这里对每一项都 `top += 25.dp`，把分隔符也当成整行，
                        //   于是每个分隔符多算 25dp —— Tools 前面有 4 个分隔符，就下漂了 100dp。
                        //
                        //   现在按渲染的真实高度算：
                        //     纯分隔项（空标签 + separatorBefore） → 只有 7dp
                        //     普通项                              → 25dp（若带 separatorBefore 再加 7dp）
                        var top = 4.dp
                        for (i in 0 until index) {
                            val it = items[i]
                            val pureSeparator = it.label.isEmpty() && it.separatorBefore
                            if (pureSeparator) {
                                top += 7.dp
                            } else {
                                top += 25.dp
                                if (it.separatorBefore) top += 7.dp
                            }
                        }
                        openTop = top
                    } else if (index >= 0) {
                        openIndex = -1
                    }
                },
                onActivate = { item ->
                    if (item.hasSubmenu) {
                        // 点击父项也展开（悬停已经展开）
                    } else {
                        item.onClick?.invoke()
                        onDismiss()
                    }
                }
            )
            val sub = items.getOrNull(openIndex)
            if (sub != null && sub.hasSubmenu) {
                Spacer(Modifier.width(2.dp))
                MenuColumn(
                    items = sub.children,
                    modifier = Modifier
                        .offset(y = openTop)
                        .width(224.dp)
                        .menuCard(),
                    onHoverItem = { _ -> },
                    onActivate = { item ->
                        item.onClick?.invoke()
                        onDismiss()
                    }
                )
            }
        }
    }
}

@Composable
private fun Modifier.menuCard(): Modifier = this
    .background(AppTheme.colors.surface, RoundedCornerShape(6.dp))
    .border(1.dp, AppTheme.colors.border, RoundedCornerShape(6.dp))
    .padding(vertical = 4.dp)

@Composable
private fun MenuColumn(
    items: List<ContextMenuItem>,
    modifier: Modifier,
    onHoverItem: (index: Int) -> Unit,
    onActivate: (ContextMenuItem) -> Unit
) {
    Column(modifier) {
        items.forEachIndexed { index, item ->
            if (item.separatorBefore) {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 6.dp, vertical = 3.dp)
                        .height(1.dp)
                        .background(AppTheme.colors.border)
                )
            }
            // 分隔线建模成「空标签 + separatorBefore」的项：画完线就跳过，不占一行
            if (item.label.isEmpty() && item.separatorBefore) return@forEachIndexed
            MenuRow(
                item = item,
                onHover = { onHoverItem(index) },
                onActivate = { onActivate(item) }
            )
        }
    }
}

@Composable
private fun MenuRow(
    item: ContextMenuItem,
    onHover: () -> Unit,
    onActivate: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val enabled = item.enabled
    val bg = when {
        hovered && enabled -> AppTheme.colors.hover
        else -> Color.Transparent
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(25.dp)
            .background(bg, RoundedCornerShape(4.dp))
            .hoverable(interaction)
            .clickable(enabled = enabled) { onActivate() }
            .padding(start = 10.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            item.label,
            fontSize = 12.sp,
            color = if (enabled) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled,
            fontWeight = if (item.hasSubmenu) FontWeight.Medium else FontWeight.Normal,
            maxLines = 1,
            modifier = Modifier.weight(1f)
        )
        if (item.hasSubmenu) {
            Text(
                "▶",
                fontSize = 9.sp,
                color = if (enabled) AppTheme.colors.textSecondary else AppTheme.colors.textDisabled,
                modifier = Modifier.padding(start = 8.dp)
            )
        } else if (item.shortcut.isNotEmpty()) {
            Text(
                item.shortcut,
                fontSize = 10.sp,
                color = AppTheme.colors.textDisabled,
                modifier = Modifier.padding(start = 12.dp)
            )
        }
    }
    // 悬停时通知父级打开 / 关闭子菜单
    androidx.compose.runtime.LaunchedEffect(hovered) {
        if (hovered && enabled) onHover()
    }
}

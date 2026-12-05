package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.Icon
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.TooltipWrap
import java.awt.Cursor

// ═══════════════════════════════════════════════════════════════
//  顶栏：集合名 | 搜索框 | 命令面板 | 主题切换 | 设置
// ═══════════════════════════════════════════════════════════════

@Composable
fun TopBar(
    controller: AppController,
    searchQuery: String,
    onSearchQueryChange: (String) -> Unit,
    onBrowse: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenPalette: () -> Unit
) {
    Column {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.colors.surface)
                .padding(horizontal = Sp.m, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            AppMark()
            Spacer(Modifier.width(8.dp))
            Column(Modifier.width(230.dp)) {
                Text(
                    controller.collectionName,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = AppTheme.colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    controller.collectionPath ?: "选择或打开一个 SuperMemo 集合",
                    fontSize = 10.sp,
                    color = AppTheme.colors.textDisabled,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Spacer(Modifier.width(Sp.m))
            SearchBox(searchQuery, onSearchQueryChange, enabled = controller.hasCollection)
            Spacer(Modifier.width(Sp.m))

            PaletteButton(onOpenPalette)
            Spacer(Modifier.width(Sp.xs))
            ThemePill(controller)
            Spacer(Modifier.width(Sp.xs))
            ZoomPill(controller)
            Spacer(Modifier.width(2.dp))
            IconAction(
                icon = Icons.Default.Settings,
                tooltip = "设置（Ctrl+,）",
                onClick = onOpenSettings
            )
            Spacer(Modifier.width(Sp.xs))
            PrimaryButton(text = "打开集合", onClick = onBrowse)
            if (controller.hasCollection) {
                Spacer(Modifier.width(Sp.xs))
                GhostButton(text = "关闭", onClick = { controller.closeCollection() })
            }
        }
        HLine()
    }
}

@Composable
private fun AppMark() {
    Box(
        Modifier
            .size(30.dp)
            .background(AppTheme.colors.primary, RoundedCornerShape(8.dp)),
        contentAlignment = Alignment.Center
    ) {
        Text("SM", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun SearchBox(query: String, onQueryChange: (String) -> Unit, enabled: Boolean) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        modifier = Modifier
            .width(360.dp)
            .height(32.dp)
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(8.dp))
            .hoverable(interaction, enabled = enabled)
            .padding(horizontal = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            Icons.Default.Search,
            contentDescription = null,
            tint = if (hovered) AppTheme.colors.primary else AppTheme.colors.textSecondary,
            modifier = Modifier.size(14.dp)
        )
        Spacer(Modifier.width(6.dp))
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            if (query.isEmpty()) {
                Text(
                    if (enabled) "搜索标题 / 正文…" else "未打开集合",
                    fontSize = 12.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
            BasicTextField(
                value = query,
                onValueChange = onQueryChange,
                enabled = enabled,
                singleLine = true,
                textStyle = TextStyle(fontSize = 12.5.sp, color = AppTheme.colors.textPrimary),
                cursorBrush = SolidColor(AppTheme.colors.primary),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (query.isNotEmpty()) {
            Box(
                Modifier.size(16.dp).pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
                    .clickable { onQueryChange("") },
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Default.Close, contentDescription = "清空", tint = AppTheme.colors.textDisabled, modifier = Modifier.size(13.dp))
            }
        } else {
            KeyCap("Enter")
        }
    }
}

@Composable
private fun PaletteButton(onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        modifier = Modifier
            .height(30.dp)
            .background(
                if (hovered) AppTheme.colors.hover else Color.Transparent,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() }
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Text("命令", fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
        KeyCap("Ctrl+K")
    }
}

@Composable
private fun ThemePill(controller: AppController) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val label = AppController.themeName(controller.settings.theme)
    Box(
        Modifier
            .height(30.dp)
            .background(
                if (hovered) AppTheme.colors.hover else Color.Transparent,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { controller.cycleTheme() }
            .padding(horizontal = 9.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
    }
}

// ── 页面缩放：− 100% + ──────────────────────────────────────────
//
// 缩放的是**阅读页面**（JCEF 里 Chromium 的原生缩放），不是界面字号。
// 界面字号在 设置 → 界面字体缩放。
@Composable
private fun ZoomPill(controller: AppController) {
    val zoom = controller.appZoom
    Row(
        Modifier
            .height(30.dp)
            .background(AppTheme.colors.hover.copy(alpha = 0.45f), RoundedCornerShape(6.dp))
            .padding(horizontal = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        ZoomStepButton("−", enabled = zoom > 0.25) { controller.zoomOut() }
        Box(
            Modifier
                .widthIn(min = 44.dp)
                .height(26.dp)
                .clickable { controller.resetAppZoom() }
                .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR))),
            contentAlignment = Alignment.Center
        ) {
            Text(
                (zoom * 100).toInt().toString() + "%",
                fontSize = 11.5.sp,
                color = if (zoom == 1.0) AppTheme.colors.textSecondary else AppTheme.colors.primary,
                fontWeight = if (zoom == 1.0) FontWeight.Normal else FontWeight.Medium
            )
        }
        ZoomStepButton("+", enabled = zoom < 5.0) { controller.zoomIn() }
    }
}

@Composable
private fun ZoomStepButton(label: String, enabled: Boolean, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Box(
        Modifier
            .size(22.dp)
            .background(
                if (hovered && enabled) AppTheme.colors.border else Color.Transparent,
                RoundedCornerShape(4.dp)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable(enabled = enabled) { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            color = if (enabled) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled
        )
    }
}

// ═══════════════════════════════════════════════════════════════
//  搜索结果显示（浮在内容区顶部）
// ═══════════════════════════════════════════════════════════════

@Composable
fun SearchOverlay(
    controller: AppController,
    query: String,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier
) {
    val hits = remember(query, controller.revision) { controller.search(query) }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(Color.Black.copy(alpha = 0.18f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { onDismiss() },
        contentAlignment = Alignment.TopCenter
    ) {
        Surface(
            modifier = Modifier.padding(top = Sp.s).width(560.dp),
            shape = RoundedCornerShape(10.dp),
            color = AppTheme.colors.surface,
            elevation = 12.dp,
            border = androidx.compose.foundation.BorderStroke(1.dp, AppTheme.colors.border)
        ) {
            Column {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        "搜索「$query」",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = AppTheme.colors.textPrimary
                    )
                    Spacer(Modifier.width(8.dp))
                    Text("${hits.size} 条", fontSize = 11.sp, color = AppTheme.colors.textDisabled)
                    Spacer(Modifier.weight(1f))
                    Text("Esc 关闭", fontSize = 10.sp, color = AppTheme.colors.textDisabled)
                }
                HLine()
                if (hits.isEmpty()) {
                    Box(Modifier.fillMaxWidth().padding(Sp.l), contentAlignment = Alignment.Center) {
                        Text("没有匹配的元素", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
                    }
                } else {
                    androidx.compose.foundation.lazy.LazyColumn(
                        Modifier.fillMaxWidth().height(360.dp)
                    ) {
                        items(hits) { hit ->
                            SearchHitRow(hit) {
                                controller.selectSlot(hit.slot)
                                onDismiss()
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SearchHitRow(hit: SearchHit, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (hovered) AppTheme.colors.hover else Color.Transparent)
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() }
            .padding(horizontal = Sp.m, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "#${hit.slot}",
            fontSize = 10.sp,
            color = AppTheme.colors.textDisabled,
            modifier = Modifier.width(42.dp)
        )
        Text(
            AppController.typeName(hit.type),
            fontSize = 10.sp,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.width(52.dp)
        )
        Column(Modifier.weight(1f)) {
            Text(
                hit.title.ifBlank { "（无标题）" },
                fontSize = 12.sp,
                color = AppTheme.colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (hit.snippet.isNotBlank()) {
                Text(
                    hit.snippet,
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (hit.fromBody) {
            Text("正文命中", fontSize = 9.5.sp, color = AppTheme.colors.textDisabled)
        }
    }
}

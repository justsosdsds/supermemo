@file:OptIn(ExperimentalFoundationApi::class)

package com.supermemo.ui.theme

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Button
import androidx.compose.material.ButtonDefaults
import androidx.compose.material.Divider
import androidx.compose.material.Icon
import androidx.compose.material.LocalContentColor
import androidx.compose.material.OutlinedButton
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Info
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import java.awt.Cursor

// ═══════════════════════════════════════════════════════════════
//  统一组件库 —— 卡片 / 按钮 / 标签 / 分隔线 / 拖拽分隔条
//  所有界面只用这里的封装，保证圆角、间距、悬停反馈一致。
// ═══════════════════════════════════════════════════════════════

/** 卡片：带边框和圆角的面板 */
@Composable
fun CardPanel(
    modifier: Modifier = Modifier,
    color: Color = AppTheme.colors.surface,
    padding: PaddingValues = Sp.cardPadding,
    content: @Composable () -> Unit
) {
    Surface(
        modifier = modifier,
        color = color,
        shape = RoundedCornerShape(Rad.m),
        border = androidx.compose.foundation.BorderStroke(1.dp, AppTheme.colors.border),
        elevation = 0.dp
    ) {
        Box(Modifier.padding(padding)) { content() }
    }
}

/** 面板区段标题（小写字母间距风格） */
@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: (@Composable () -> Unit)? = null) {
    Row(
        modifier = modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text,
            style = androidx.compose.material.MaterialTheme.typography.overline.copy(
                letterSpacing = 0.8.sp,
                fontWeight = FontWeight.Bold
            ),
            color = AppTheme.colors.textSecondary
        )
        Spacer(Modifier.weight(1f))
        trailing?.invoke()
    }
}

/** 横向分隔线 */
@Composable
fun HLine(modifier: Modifier = Modifier) {
    Divider(modifier = modifier, color = AppTheme.colors.border, thickness = 1.dp)
}

/** 纵向分隔线 */
@Composable
fun VLine(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxHeight().width(1.dp).background(AppTheme.colors.border))
}

/** 主按钮 */
@Composable
fun PrimaryButton(
    text: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    icon: ImageVector? = null,
    onClick: () -> Unit
) {
    Button(
        onClick = onClick,
        modifier = modifier.height(32.dp).pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR))),
        enabled = enabled,
        shape = RoundedCornerShape(Rad.s),
        colors = ButtonDefaults.buttonColors(
            backgroundColor = AppTheme.colors.primary,
            contentColor = Color.White,
            disabledBackgroundColor = AppTheme.colors.surfaceAlt,
            disabledContentColor = AppTheme.colors.textDisabled
        ),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = Sp.m),
        elevation = ButtonDefaults.elevation(0.dp, 0.dp, 0.dp)
    ) {
        if (icon != null) {
            Icon(icon, null, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(5.dp))
        }
        Text(text, fontSize = 12.5.sp, fontWeight = FontWeight.Medium)
    }
}

/** 次按钮（描边） */
@Composable
fun SecondaryButton(
    text: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    icon: ImageVector? = null,
    tint: Color = AppTheme.colors.primary,
    onClick: () -> Unit
) {
    OutlinedButton(
        onClick = onClick,
        modifier = modifier.height(32.dp).pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR))),
        enabled = enabled,
        shape = RoundedCornerShape(Rad.s),
        border = androidx.compose.foundation.BorderStroke(1.dp, if (enabled) tint.copy(alpha = 0.65f) else AppTheme.colors.border),
        colors = ButtonDefaults.outlinedButtonColors(
            contentColor = tint,
            disabledContentColor = AppTheme.colors.textDisabled
        ),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = Sp.m)
    ) {
        if (icon != null) {
            Icon(icon, null, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(5.dp))
        }
        Text(text, fontSize = 12.5.sp, fontWeight = FontWeight.Medium)
    }
}

/** 纯文字按钮 */
@Composable
fun GhostButton(
    text: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    TextButton(
        onClick = onClick,
        modifier = modifier.height(28.dp),
        enabled = enabled,
        colors = ButtonDefaults.textButtonColors(
            contentColor = AppTheme.colors.primary,
            disabledContentColor = AppTheme.colors.textDisabled
        ),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = Sp.s)
    ) {
        Text(text, fontSize = 12.sp)
    }
}

/** 图标按钮（带悬浮提示） */
@Composable
fun IconAction(
    icon: ImageVector,
    tooltip: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    tint: Color = AppTheme.colors.textSecondary,
    size: Dp = 30.dp,
    onClick: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    TooltipArea(
        tooltip = { TooltipBubble(tooltip) },
        delayMillis = 420,
        tooltipPlacement = TooltipPlacement.CursorPoint(androidx.compose.ui.unit.DpOffset(0.dp, 18.dp))
    ) {
        Box(
            modifier = modifier
                .size(size)
                .background(
                    if (hovered && enabled) AppTheme.colors.hover else Color.Transparent,
                    RoundedCornerShape(Rad.s)
                )
                .hoverable(interaction, enabled = enabled)
                .pointerHoverIcon(if (enabled) PointerIcon(Cursor(Cursor.HAND_CURSOR)) else PointerIcon.Default)
                .clickable(enabled = enabled) { onClick() },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                icon,
                contentDescription = tooltip,
                modifier = Modifier.size(size * 0.55f),
                tint = if (enabled) tint else AppTheme.colors.textDisabled
            )
        }
    }
}

/** 悬浮提示气泡 */
@Composable
fun TooltipBubble(text: String) {
    Surface(
        color = if (AppTheme.isDark) Color(0xFF283341) else Color(0xFF313D4A),
        shape = RoundedCornerShape(Rad.s),
        elevation = 6.dp
    ) {
        Text(
            text,
            color = Color(0xFFF2F6FA),
            fontSize = 11.5.sp,
            modifier = Modifier.padding(horizontal = Sp.s, vertical = 5.dp)
        )
    }
}

/** 类型徽章：Topic / Item / Task / Concept */
@Composable
fun TypeBadge(type: Int, modifier: Modifier = Modifier) {
    val (label, color) = when (type) {
        ElementType.TOPIC -> "Topic" to AppTheme.colors.topic
        ElementType.ITEM -> "Item" to AppTheme.colors.item
        ElementType.TASK -> "Task" to AppTheme.colors.task
        ElementType.CONCEPT -> "Concept" to AppTheme.colors.concept
        else -> "未知" to AppTheme.colors.textSecondary
    }
    SmallPill(label, color, modifier)
}

/** 状态徽章 */
@Composable
fun StateBadge(state: Int, retired: Boolean, modifier: Modifier = Modifier) {
    val (label, color) = when {
        retired || state == ElementState.RETIRED -> "已退役" to AppTheme.colors.success
        state == ElementState.PENDING -> "待学习" to AppTheme.colors.warning
        state == ElementState.SCHEDULED -> "已排期" to AppTheme.colors.primary
        state == ElementState.FREE -> "空闲" to AppTheme.colors.textSecondary
        else -> "状态 $state" to AppTheme.colors.textSecondary
    }
    SmallPill(label, color, modifier)
}

@Composable
fun SmallPill(text: String, color: Color, modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .background(color.copy(alpha = if (AppTheme.isDark) 0.22f else 0.12f), RoundedCornerShape(Rad.pill))
            .border(1.dp, color.copy(alpha = 0.35f), RoundedCornerShape(Rad.pill))
            .padding(horizontal = 7.dp, vertical = 2.dp)
    ) {
        Text(text, color = color, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** 键值一行（属性面板） */
@Composable
fun KeyValue(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    mono: Boolean = false,
    valueColor: Color = AppTheme.colors.textPrimary
) {
    Row(modifier = modifier.fillMaxWidth().padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 12.sp, color = AppTheme.colors.textSecondary, modifier = Modifier.width(96.dp))
        Text(
            value,
            fontSize = 12.5.sp,
            color = valueColor,
            fontWeight = FontWeight.Medium,
            fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default
        )
    }
}

/** 统计小卡片（状态栏 / 属性面板） */
@Composable
fun StatChip(label: String, value: String, tint: Color, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(Rad.s))
            .padding(horizontal = Sp.s, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
        Spacer(Modifier.width(6.dp))
        Text(value, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = tint)
    }
}

/** 空状态提示 */
@Composable
fun EmptyHint(text: String, modifier: Modifier = Modifier, icon: ImageVector = Icons.Default.Info) {
    Column(
        modifier = modifier.fillMaxWidth().padding(Sp.l),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Icon(icon, null, tint = AppTheme.colors.textDisabled, modifier = Modifier.size(22.dp))
        Spacer(Modifier.height(Sp.s))
        Text(text, fontSize = 12.sp, color = AppTheme.colors.textDisabled, lineHeight = 17.sp)
    }
}

/** 快捷键帽 */
@Composable
fun KeyCap(text: String) {
    Box(
        Modifier
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(Rad.s))
            .border(1.dp, AppTheme.colors.border, RoundedCornerShape(Rad.s))
            .padding(horizontal = 5.dp, vertical = 1.dp)
    ) {
        Text(text, fontSize = 10.sp, fontFamily = FontFamily.Monospace, color = AppTheme.colors.textSecondary)
    }
}

/**
 * 竖向拖拽分隔条：用于左右栏宽度调整。
 * 悬停变色 + E-W 光标，拖动时把像素增量回调给调用方（调用方用 dp 转换）。
 */
@Composable
fun VerticalSplitter(onDrag: (Float) -> Unit, modifier: Modifier = Modifier) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Box(
        modifier = modifier
            .fillMaxHeight()
            .width(5.dp)
            .background(if (hovered) AppTheme.colors.primary.copy(alpha = 0.30f) else Color.Transparent)
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.E_RESIZE_CURSOR)))
            .dragWide(onDrag)
    )
}

/** detectDragGestures 的薄封装，避免每个调用点重复样板 */
fun Modifier.dragWide(onDrag: (Float) -> Unit): Modifier =
    this.then(
        Modifier.pointerInput(Unit) {
            detectDragGestures { change, drag ->
                change.consume()
                onDrag(drag.x)
            }
        }
    )

/** 顶部工具条容器 */
@Composable
fun TopStrip(content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    Surface(color = AppTheme.colors.surface, elevation = 0.dp) {
        Column {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Sp.xs)
            ) { content() }
            HLine()
        }
    }
}

/** 让子内容拿到 LocalContentColor（方便复用 Text 默认色） */
@Composable
fun ContentColor(color: Color, content: @Composable () -> Unit) {
    androidx.compose.runtime.CompositionLocalProvider(LocalContentColor provides color) { content() }
}

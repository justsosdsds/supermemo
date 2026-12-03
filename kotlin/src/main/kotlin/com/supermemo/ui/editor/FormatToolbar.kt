@file:OptIn(ExperimentalFoundationApi::class)

package com.supermemo.ui.editor

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.FormatCommand
import com.supermemo.engine.FormatEngine
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TooltipBubble

/**
 * ═══════════════════════════════════════════════════════════════
 *  正文格式工具条（J 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 每个按钮都真的落盘：点击 → [onCommand] → `EditorState.applyFormat`
 * → `Formatter.apply`（在正文 HTML 里插/删标签）→
 * `CollectionWriter.transaction { putBody(slot, html) }`（新 Text 成员 + registryId +
 * `elements/<slot>.HTM` 同一次提交）→ 重读验证。
 *
 * ⚠ 这是**行为等价、字节不同**的降级实现：原版把格式存在组件的 format 结构里，
 * 我们没解出那部分（见 `engine/Formatter.kt` 的说明）。
 *
 * 工具条高亮状态（例如「高亮」按钮）用 [FormatEngine.hasSpan] 从当前 HTML 推断，
 * 不是从原版 format 结构读 —— 同样是降级形态的一部分。
 */
@Composable
fun FormatToolbar(
    html: String,
    enabled: Boolean,
    onCommand: (FormatCommand, String) -> Unit,
    onInsertLink: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    val hasHighlight = remember(html) { FormatEngine.hasSpan(html, FormatEngine.HIGHLIGHT_CLASS) }
    val hasBold = remember(html) { html.contains("<B>", ignoreCase = true) }
    val hasItalic = remember(html) { html.contains("<I>", ignoreCase = true) }

    Column(
        modifier
            .fillMaxWidth()
            .background(colors.surface)
            .padding(horizontal = Sp.s, vertical = 4.dp)
    ) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            ToolBtn("B", "粗体  <B>…</B>", active = hasBold, enabled = enabled) { onCommand(FormatCommand.BOLD, "") }
            ToolBtn("I", "斜体  <I>…</I>", active = hasItalic, enabled = enabled, italic = true) {
                onCommand(FormatCommand.ITALIC, "")
            }
            ToolBtn("U", "下划线  <U>…</U>", enabled = enabled, underline = true) {
                onCommand(FormatCommand.UNDERLINE, "")
            }
            ToolBtn("S", "删除线  <S>…</S>", enabled = enabled, strike = true) {
                onCommand(FormatCommand.STRIKE, "")
            }
            Sep()
            ToolBtn("x₂", "下标  <SUB>", enabled = enabled) { onCommand(FormatCommand.SUBSCRIPT, "") }
            ToolBtn("x²", "上标  <SUP>", enabled = enabled) { onCommand(FormatCommand.SUPERSCRIPT, "") }
            Sep()
            ToolBtn("H1", "一级标题（包 <H1>）", enabled = enabled) { onCommand(FormatCommand.HEADING_1, "") }
            ToolBtn("H2", "二级标题（包 <H2>）", enabled = enabled) { onCommand(FormatCommand.HEADING_2, "") }
            ToolBtn("H3", "三级标题（包 <H3>）", enabled = enabled) { onCommand(FormatCommand.HEADING_3, "") }
            ToolBtn("¶", "正文段落（包 <P>）", enabled = enabled) { onCommand(FormatCommand.PARAGRAPH, "") }
            Sep()
            ToolBtn("•", "项目符号列表（<UL><LI>）", enabled = enabled) {
                onCommand(FormatCommand.BULLET_LIST, "")
            }
            ToolBtn("1.", "编号列表（<OL><LI>）", enabled = enabled) {
                onCommand(FormatCommand.NUMBER_LIST, "")
            }
            ToolBtn("→", "增加缩进（<DIV class=indent>）", enabled = enabled) {
                onCommand(FormatCommand.INDENT, "")
            }
            ToolBtn("←", "减少缩进（去掉 indent 容器）", enabled = enabled) {
                onCommand(FormatCommand.OUTDENT, "")
            }
            Sep()
            ToolBtn("A-", "字号变小（<SPAN style=font-size:smaller>）", enabled = enabled) {
                onCommand(FormatCommand.FONT_SIZE_DOWN, "")
            }
            ToolBtn("A+", "字号变大（<SPAN style=font-size:larger>）", enabled = enabled) {
                onCommand(FormatCommand.FONT_SIZE_UP, "")
            }
            ToolBtn("▮", "高亮（<SPAN class=highlight>）", active = hasHighlight, enabled = enabled) {
                onCommand(FormatCommand.HIGHLIGHT, "")
            }
            Spacer(Modifier.width(Sp.xs))
        }
        Spacer(Modifier.height(3.dp))
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text("字色", fontSize = 10.5.sp, color = colors.textSecondary)
            for (c in TEXT_COLORS) ColorDot(c.second, "字体颜色 ${c.second}") {
                onCommand(FormatCommand.FONT_COLOR, c.second)
            }
            Sep()
            Text("底色", fontSize = 10.5.sp, color = colors.textSecondary)
            for (c in BACK_COLORS) ColorDot(c.second, "背景色 ${c.second}") {
                onCommand(FormatCommand.BACKGROUND_COLOR, c.second)
            }
            Sep()
            ToolBtn("⬅", "左对齐（<DIV ALIGN=left>）", enabled = enabled) {
                onCommand(FormatCommand.ALIGN_LEFT, "")
            }
            ToolBtn("⬛", "居中（<DIV ALIGN=center>）", enabled = enabled) {
                onCommand(FormatCommand.ALIGN_CENTER, "")
            }
            ToolBtn("➡", "右对齐（<DIV ALIGN=right>）", enabled = enabled) {
                onCommand(FormatCommand.ALIGN_RIGHT, "")
            }
            ToolBtn("⬌", "两端对齐（<DIV ALIGN=justify>）", enabled = enabled) {
                onCommand(FormatCommand.ALIGN_JUSTIFY, "")
            }
            Sep()
            ToolBtn("⌫", "清除格式（去掉区间内所有标签）", enabled = enabled) {
                onCommand(FormatCommand.CLEAR_FORMAT, "")
            }
            ToolBtn("⌫S", "去掉区间内的 SPAN", enabled = enabled) {
                onCommand(FormatCommand.REMOVE_SPAN, "")
            }
            Sep()
            ToolBtn("Aa", "全部大写", enabled = enabled) { onCommand(FormatCommand.CASE_UPPER, "") }
            ToolBtn("aa", "全部小写", enabled = enabled) { onCommand(FormatCommand.CASE_LOWER, "") }
            ToolBtn("Ab", "句首大写", enabled = enabled) { onCommand(FormatCommand.CASE_SENTENCE, "") }
            Sep()
            ToolBtn("🔗", "插入链接…", enabled = enabled) { onInsertLink() }
            ToolBtn("🖼", "插入图片 <IMG SRC=…>", enabled = enabled) {
                onCommand(FormatCommand.INSERT_IMAGE, "registry/Image.png")
            }
            ToolBtn("─", "插入分隔线 <HR>", enabled = enabled) { onCommand(FormatCommand.INSERT_HR, "") }
            Spacer(Modifier.width(Sp.xs))
        }
        Spacer(Modifier.height(3.dp))
        HLine()
    }
}

private val TEXT_COLORS = listOf(
    "红" to "#d32f2f",
    "橙" to "#ef6c00",
    "绿" to "#2e7d32",
    "蓝" to "#1976d2",
    "紫" to "#6a1b9a",
    "黑" to "#1d2733"
)

private val BACK_COLORS = listOf(
    "黄" to "#fff59d",
    "绿" to "#c8e6c9",
    "蓝" to "#bbdefb"
)

@Composable
private fun Sep() {
    Box(
        Modifier
            .size(width = 1.dp, height = 18.dp)
            .background(AppTheme.colors.border)
    )
    Spacer(Modifier.width(Sp.xs))
}

/** 一个工具按钮：悬停/激活底色 + 悬浮提示。 */
@Composable
private fun ToolBtn(
    label: String,
    tooltip: String,
    active: Boolean = false,
    enabled: Boolean = true,
    italic: Boolean = false,
    underline: Boolean = false,
    strike: Boolean = false,
    onClick: () -> Unit
) {
    val colors = AppTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        !enabled -> Color.Transparent
        active -> colors.selected
        hovered -> colors.hover
        else -> Color.Transparent
    }
    TooltipArea(
        tooltip = { TooltipBubble(tooltip) },
        delayMillis = 380,
        tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
    ) {
        Box(
            Modifier
                .size(width = 30.dp, height = 24.dp)
                .background(bg, RoundedCornerShape(Rad.s))
                .hoverable(interaction, enabled = enabled)
                .clickable(enabled = enabled) { onClick() },
            contentAlignment = Alignment.Center
        ) {
            Text(
                label,
                fontSize = 12.sp,
                fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
                textDecoration = when {
                    underline -> TextDecoration.Underline
                    strike -> TextDecoration.LineThrough
                    else -> null
                },
                color = if (enabled) colors.textPrimary else colors.textDisabled
            )
        }
    }
}

/** 颜色小圆点（字体色 / 底色）。 */
@Composable
private fun ColorDot(hex: String, tooltip: String, onClick: () -> Unit) {
    val color = remember(hex) { parseHexColor(hex) }
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    TooltipArea(
        tooltip = { TooltipBubble(tooltip) },
        delayMillis = 380,
        tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
    ) {
        Box(
            Modifier
                .padding(horizontal = 1.dp)
                .size(16.dp)
                .background(color, CircleShape)
                .hoverable(interaction)
                .clickable { onClick() },
            contentAlignment = Alignment.Center
        ) {
            if (hovered) {
                Box(Modifier.size(6.dp).background(Color.White.copy(alpha = 0.85f), CircleShape))
            }
        }
    }
}

private fun parseHexColor(hex: String): Color {
    val t = hex.removePrefix("#")
    return when (t.length) {
        6 -> Color(t.toLong(16) or 0xFF000000L)
        8 -> Color(t.toLong(16))
        else -> Color.Gray
    }
}

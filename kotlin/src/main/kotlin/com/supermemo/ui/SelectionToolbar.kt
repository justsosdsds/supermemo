package com.supermemo.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.size
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp

// ═══════════════════════════════════════════════════════════════
//  Extract / Cloze 浮出工具条
//
//  选中文字后从阅读区底部浮出。三个动作：
//    Extract  → LearningEngine.extract(slot, start, end)
//    Cloze    → LearningEngine.cloze(slot, start, end)
//    高亮      → UI 层标记（选中区间记到 controller.highlights）
//
//  偏移直接来自 ReaderCallbacks.onSelectionChanged 的 Selection，
//  与契约一致（正文纯文本 0-based，含头不含尾）。
// ═══════════════════════════════════════════════════════════════

@Composable
fun SelectionToolbar(controller: AppController, modifier: Modifier = Modifier) {
    val sel = controller.selection
    AnimatedVisibility(
        visible = sel != null,
        modifier = modifier,
        enter = fadeIn() + slideInVertically { it / 2 },
        exit = fadeOut() + slideOutVertically { it / 2 }
    ) {
        val current = controller.selection ?: return@AnimatedVisibility
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = AppTheme.colors.surface,
            border = BorderStroke(1.dp, AppTheme.colors.primary.copy(alpha = 0.35f)),
            elevation = 10.dp
        ) {
            Row(
                modifier = Modifier.padding(horizontal = Sp.s, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Sp.xs)
            ) {
                Text(
                    "选中 ${current.text.length} 字",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.width(76.dp)
                )
                Text(
                    // 只用于显示：D 提醒 Selection.text 可能含 &amp; 等实体/源空白，
                    // 统一过一遍 stripTags（Extract/Cloze 只用偏移，不用这段文本）。
                    "「${com.supermemo.reader.stripTags(current.text).replace(Regex("\\s+"), " ").take(28)}」",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.width(180.dp)
                )
                PrimaryButton(
                    text = "Extract",
                    enabled = controller.engineReady,
                    onClick = { controller.extractSelection() }
                )
                SecondaryButton(
                    text = "Cloze",
                    enabled = controller.engineReady,
                    onClick = { controller.clozeSelection() }
                )
                SecondaryButton(
                    text = "高亮",
                    tint = AppTheme.colors.warning,
                    onClick = { controller.highlightSelection() }
                )
                // 色板：改色 / 取消（点同色 = 换成该色；点「×」= 删掉覆盖当前位置的标记）
                HIGHLIGHT_COLORS.forEach { (hex, _) ->
                    Box(
                        Modifier
                            .size(14.dp)
                            .clip(RoundedCornerShape(50))
                            .background(parseColor(hex))
                            .clickable { controller.recolorCurrentHighlight(hex) }
                    )
                }
                SecondaryButton(
                    text = "取消高亮",
                    onClick = { controller.removeCurrentHighlight() }
                )
                Spacer(Modifier.width(2.dp))
                Text(
                    "${current.startChar}–${current.endChar}",
                    fontSize = 9.5.sp,
                    color = AppTheme.colors.textDisabled,
                    fontWeight = FontWeight.Normal
                )
            }
        }
    }
}

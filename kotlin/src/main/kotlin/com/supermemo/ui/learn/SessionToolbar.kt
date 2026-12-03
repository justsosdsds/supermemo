package com.supermemo.ui.learn

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import com.supermemo.core.SessionCard
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import java.awt.Cursor

/**
 * ═══════════════════════════════════════════════════════════════
 *  会话底部操作条
 *
 *  · Topic：Next repetition / Done / 跳过 / 结束
 *  · Item ：显示答案 → 五档评分 / 结束
 *
 *  每个按钮都直接落到 [com.supermemo.engine.DefaultLearningSession] 的
 *  方法上（最终调 LearningEngine），没有空实现。
 * ═══════════════════════════════════════════════════════════════
 */
@Composable
fun SessionToolbar(
    card: SessionCard?,
    revealed: Boolean,
    message: String,
    onReveal: () -> Unit,
    onGrade: (Int) -> Unit,
    onNextRepetition: () -> Unit,
    onDone: () -> Unit,
    onSkip: () -> Unit,
    onStop: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    val scroll = rememberScrollState()

    Column(modifier.fillMaxWidth()) {
        HLine()
        Row(
            modifier = Modifier.fillMaxWidth().background(colors.surface)
                .padding(horizontal = Sp.m, vertical = Sp.s),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f)) {
                Text(
                    hintFor(card, revealed),
                    fontSize = 11.5.sp,
                    color = colors.textSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                if (message.isNotBlank()) {
                    Text(
                        message,
                        fontSize = 10.5.sp,
                        color = colors.textDisabled,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            Spacer(Modifier.width(Sp.m))
            Row(
                modifier = Modifier.horizontalScroll(scroll),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Sp.xs)
            ) {
                when {
                    card == null -> Unit
                    card.type == ElementType.TOPIC -> {
                        PrimaryButton(text = "Next repetition", onClick = onNextRepetition)
                        SecondaryButton(text = "Done", onClick = onDone)
                        GhostButton(text = "跳过", onClick = onSkip)
                    }
                    !revealed -> {
                        PrimaryButton(text = "显示答案", onClick = onReveal)
                        KeyCap("Space")
                    }
                    else -> {
                        GradeButton(Grade.BAD, "Bad", Color(0xFFC62828), "1", onGrade)
                        GradeButton(Grade.FAIL, "Fail", Color(0xFFE65100), "2", onGrade)
                        GradeButton(Grade.PASS, "Pass", Color(0xFF546E7A), "3", onGrade)
                        GradeButton(Grade.GOOD, "Good", Color(0xFF2E7D32), "4", onGrade)
                        GradeButton(Grade.BRIGHT, "Bright", Color(0xFF1565C0), "5", onGrade)
                    }
                }
                Spacer(Modifier.width(Sp.xs))
                GhostButton(text = "结束", onClick = onStop)
                KeyCap("Esc")
            }
        }
    }
}

private fun hintFor(card: SessionCard?, revealed: Boolean): String = when {
    card == null -> "会话已结束"
    card.type == ElementType.TOPIC ->
        "Topic：Next repetition 推进（Space）；Done 退役；跳过不改数据，下次仍会到期"
    !revealed -> "Item：先看问题，按 Space 或点「显示答案」翻面；翻面后才能评分（1..5）"
    else -> "答案已显示：1 Bad · 2 Fail · 3 Pass · 4 Good · 5 Bright（Space = Good）"
}

@Composable
private fun GradeButton(
    grade: Int,
    label: String,
    color: Color,
    key: String,
    onGrade: (Int) -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        modifier = Modifier
            .height(32.dp)
            .background(
                if (hovered) color.copy(alpha = 0.16f) else AppTheme.colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .border(1.dp, color.copy(alpha = 0.55f), RoundedCornerShape(Rad.s))
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onGrade(grade) }
            .padding(horizontal = 9.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(key, fontSize = 10.sp, fontFamily = FontFamily.Monospace, color = color)
        Spacer(Modifier.width(4.dp))
        Text(label, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = color)
    }
}

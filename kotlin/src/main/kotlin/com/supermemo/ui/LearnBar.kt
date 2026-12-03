package com.supermemo.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.Grade
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TooltipBubble
import java.awt.Cursor

// ═══════════════════════════════════════════════════════════════
//  学习操作栏
//
//  Next repetition / 五档评分 / Done / Remember / Reschedule / Queue
//  每个按钮都直接调用 LearningEngine 的方法，结果写回状态栏。
// ═══════════════════════════════════════════════════════════════

@Composable
fun LearnBar(controller: AppController, modifier: Modifier = Modifier) {
    val enabled = controller.engineReady && controller.element != null
    val scroll = rememberScrollState()

    Column(modifier.fillMaxWidth()) {
        HLine()
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.colors.surface)
                .padding(horizontal = Sp.s, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            // 按钮多时横向滚动，避免挤压
            Row(
                modifier = Modifier.weight(1f).horizontalScroll(scroll),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Sp.xs)
            ) {
                TooltipWrap("Topic 的 Next repetition（快捷键 N）") {
                    PrimaryButton(
                        text = "Next repetition",
                        enabled = enabled,
                        onClick = { controller.nextRepetition() }
                    )
                }

                Divider()

                Text("评分", fontSize = 11.sp, color = AppTheme.colors.textSecondary)
                GradeButton(Grade.BAD, "Bad", Color(0xFFC62828), "1", enabled) { controller.grade(Grade.BAD) }
                GradeButton(Grade.FAIL, "Fail", Color(0xFFE65100), "2", enabled) { controller.grade(Grade.FAIL) }
                GradeButton(Grade.PASS, "Pass", Color(0xFF546E7A), "3", enabled) { controller.grade(Grade.PASS) }
                GradeButton(Grade.GOOD, "Good", Color(0xFF2E7D32), "4", enabled) { controller.grade(Grade.GOOD) }
                GradeButton(Grade.BRIGHT, "Bright", Color(0xFF1565C0), "5", enabled) { controller.grade(Grade.BRIGHT) }

                Divider()

                TooltipWrap("Done：退役这个 Topic（快捷键 Del）") {
                    SecondaryButton(text = "Done", enabled = enabled, onClick = { controller.done() })
                }
                TooltipWrap("Remember：纳入学习并设定初始间隔") {
                    SecondaryButton(text = "Remember", enabled = enabled, onClick = { controller.askRemember() })
                }
                TooltipWrap("Reschedule：只改间隔，不动 AF / reps") {
                    SecondaryButton(text = "Reschedule", enabled = enabled, onClick = { controller.askReschedule() })
                }
                TooltipWrap("Queue：标记为待学习，排到队列尾部") {
                    SecondaryButton(text = "Queue", enabled = enabled, onClick = { controller.queueElement() })
                }
            }
            Spacer(Modifier.width(Sp.s))
            EngineStatus(controller)
        }
    }
}

@Composable
private fun Divider() {
    Box(Modifier.height(20.dp).width(1.dp).background(AppTheme.colors.border))
}

@Composable
private fun GradeButton(
    grade: Int,
    label: String,
    color: Color,
    key: String,
    enabled: Boolean,
    onClick: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val active = enabled && hovered
    TooltipWrap("评分 $key：$label（快捷键 $key）") {
        Row(
            modifier = Modifier
                .height(32.dp)
                .background(
                    if (active) color.copy(alpha = 0.16f) else AppTheme.colors.surfaceAlt,
                    RoundedCornerShape(4.dp)
                )
                .border(
                    1.dp,
                    if (enabled) color.copy(alpha = 0.45f) else AppTheme.colors.border,
                    RoundedCornerShape(4.dp)
                )
                .hoverable(interaction, enabled = enabled)
                .pointerHoverIcon(if (enabled) PointerIcon(Cursor(Cursor.HAND_CURSOR)) else PointerIcon.Default)
                .clickable(enabled = enabled, onClick = onClick)
                .padding(horizontal = 9.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                key,
                fontSize = 10.sp,
                fontFamily = FontFamily.Monospace,
                color = if (enabled) color else AppTheme.colors.textDisabled
            )
            Spacer(Modifier.width(4.dp))
            Text(
                label,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = if (enabled) color else AppTheme.colors.textDisabled
            )
        }
    }
}

@Composable
private fun EngineStatus(controller: AppController) {
    val ok = controller.engineReady
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(7.dp)
                .background(
                    when {
                        ok -> AppTheme.colors.success
                        controller.hasCollection -> AppTheme.colors.warning
                        else -> AppTheme.colors.textDisabled
                    },
                    RoundedCornerShape(4.dp)
                )
        )
        Spacer(Modifier.width(5.dp))
        Text(
            when {
                ok -> "引擎已接入"
                controller.hasCollection -> "引擎未接入"
                else -> "未打开集合"
            },
            fontSize = 10.5.sp,
            color = AppTheme.colors.textSecondary
        )
        Spacer(Modifier.width(6.dp))
        KeyCap("N")
        Spacer(Modifier.width(2.dp))
        KeyCap("1-5")
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TooltipWrap(text: String, content: @Composable () -> Unit) {
    TooltipArea(
        tooltip = { TooltipBubble(text) },
        delayMillis = 450,
        tooltipPlacement = TooltipPlacement.CursorPoint(androidx.compose.ui.unit.DpOffset(0.dp, 18.dp))
    ) { content() }
}

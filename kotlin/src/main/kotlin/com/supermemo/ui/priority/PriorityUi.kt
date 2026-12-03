package com.supermemo.ui.priority

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Slider
import androidx.compose.material.SliderDefaults
import androidx.compose.material.Surface
import androidx.compose.material.Switch
import androidx.compose.material.SwitchDefaults
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════
 *  K 模块（优先级与队列）界面共用的小组件
 * ═══════════════════════════════════════════════════════════════
 *
 * 4 个界面（队列面板 / 优先级 / 展开 / pending）共用同一套外壳与行构件，
 * 保证圆角、间距、配色与其它模块一致。所有组件都是 `internal`，
 * 不对外暴露实现细节（对外的只有 4 个 Composable 入口）。
 */

/** 对话框外壳：遮罩 + 卡片 + 标题栏 + 可滚动内容区 */
@Composable
internal fun PrioDialogFrame(
    title: String,
    subtitle: String? = null,
    pill: String? = null,
    width: Dp = 820.dp,
    maxHeight: Dp = 920.dp,
    onDismiss: () -> Unit,
    content: @Composable ColumnScope.() -> Unit
) {
    val colors = AppTheme.colors
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.30f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(width).heightIn(max = maxHeight),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = BorderStroke(1.dp, colors.border),
            elevation = 14.dp
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(Sp.l)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        title,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary
                    )
                    if (pill != null) {
                        Spacer(Modifier.width(Sp.s))
                        SmallPill(pill, colors.primary)
                    }
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                if (!subtitle.isNullOrEmpty()) {
                    Spacer(Modifier.height(Sp.xs))
                    Text(subtitle, fontSize = 11.sp, color = colors.textSecondary, lineHeight = 16.sp)
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.m))
                content()
            }
        }
    }
}

/** 区段标题 */
@Composable
internal fun PrioSection(text: String) {
    Text(
        text,
        fontSize = 11.sp,
        fontWeight = FontWeight.Bold,
        color = AppTheme.colors.textSecondary,
        modifier = Modifier.padding(top = Sp.m, bottom = Sp.xs)
    )
}

/** 小块按钮（与 SmallPill 同一视觉族，用于工具条） */
@Composable
internal fun PrioButton(
    text: String,
    primary: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    if (primary) PrimaryButton(text = text, enabled = enabled, onClick = onClick)
    else SecondaryButton(text = text, enabled = enabled, onClick = onClick)
}

/** 可选中的小胶囊（动作/模式选择） */
@Composable
internal fun PrioChip(
    text: String,
    selected: Boolean = false,
    enabled: Boolean = true,
    tint: Color = AppTheme.colors.primary,
    onClick: () -> Unit
) {
    val colors = AppTheme.colors
    val fg = when {
        !enabled -> colors.textDisabled
        selected -> Color.White
        else -> colors.textSecondary
    }
    Box(
        Modifier
            .background(if (selected) tint else colors.surfaceAlt, RoundedCornerShape(Rad.pill))
            .border(
                1.dp,
                if (selected) tint else colors.border,
                RoundedCornerShape(Rad.pill)
            )
            .clickable(enabled = enabled) { onClick() }
            .padding(horizontal = 10.dp, vertical = 5.dp)
    ) {
        Text(text, fontSize = 11.5.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, color = fg)
    }
}

/** 单行开关（标签 + 说明 + Switch） */
@Composable
internal fun PrioSwitchRow(
    label: String,
    hint: String = "",
    checked: Boolean,
    enabled: Boolean = true,
    onChange: (Boolean) -> Unit
) {
    val colors = AppTheme.colors
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Text(label, fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(150.dp))
        if (hint.isNotEmpty()) {
            Text(hint, fontSize = 11.sp, color = colors.textPrimary, modifier = Modifier.weight(1f))
        } else {
            Spacer(Modifier.weight(1f))
        }
        Switch(
            checked = checked,
            enabled = enabled,
            onCheckedChange = onChange,
            colors = SwitchDefaults.colors(checkedThumbColor = colors.primary)
        )
    }
}

/** 单行滑杆（标签 + 滑杆 + 等宽数值） */
@Composable
internal fun PrioSliderRow(
    label: String,
    value: Int,
    range: IntRange,
    suffix: String,
    enabled: Boolean = true,
    onValue: (Int) -> Unit
) {
    val colors = AppTheme.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(150.dp))
        Slider(
            value = value.toFloat(),
            onValueChange = { onValue(it.roundToInt().coerceIn(range.first, range.last)) },
            valueRange = range.first.toFloat()..range.last.toFloat(),
            enabled = enabled,
            modifier = Modifier.weight(1f).padding(horizontal = Sp.s),
            colors = SliderDefaults.colors(
                thumbColor = colors.primary,
                activeTrackColor = colors.primary
            )
        )
        Text(
            "$value$suffix",
            fontSize = 12.sp,
            color = colors.textPrimary,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier.width(72.dp)
        )
    }
}

/** 百分比条：队首 = 满格（契约口径，100% = 最高优先级） */
@Composable
internal fun PrioPercentBar(percent: Double, due: Boolean, width: Dp = 110.dp) {
    val colors = AppTheme.colors
    val tint = if (due) colors.warning else colors.primary
    val fraction = (percent.coerceIn(0.0, 100.0) / 100.0).toFloat()
    Box(
        Modifier
            .width(width)
            .height(6.dp)
            .background(colors.surfaceAlt, RoundedCornerShape(Rad.pill))
    ) {
        Box(
            Modifier
                .fillMaxWidth(fraction)
                .height(6.dp)
                .background(tint, RoundedCornerShape(Rad.pill))
        )
    }
}

/** 状态提示行（成功 / 普通） */
@Composable
internal fun PrioMessage(text: String?, ok: Boolean = false) {
    if (text.isNullOrEmpty()) return
    Text(
        text,
        fontSize = 11.sp,
        color = if (ok) AppTheme.colors.success else AppTheme.colors.textSecondary,
        lineHeight = 16.sp
    )
}

/** 等宽小字 */
@Composable
internal fun PrioMono(text: String, color: Color = AppTheme.colors.textPrimary, size: Float = 11.5f) {
    Text(text, fontSize = size.sp, color = color, fontFamily = FontFamily.Monospace)
}

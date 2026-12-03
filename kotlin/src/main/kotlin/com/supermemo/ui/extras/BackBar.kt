package com.supermemo.ui.extras

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  返回历史工具条（uBack 8h）— Compose 组件
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 语义在 [BackStack]（纯逻辑，单测覆盖）；这里只画前进/后退按钮 + 当前槽位。
 * 接主窗口：`onNavigate` 里调 AppController.selectSlot(栈顶)，并让
 * AppController 的所有 selectSlot 调用走 `stack.push(...)`（否则历史不完整）。
 *
 * ⚠ uBack.pas 本身是空窗体（只有一个 TImage），没有可转译的处理器 ——
 * 本组件是按任务书要求补的导航语义，报告里单列。
 */
@Composable
fun BackForwardBar(
    stack: BackStack,
    onNavigate: (Int) -> Unit,
    modifier: Modifier = Modifier,
    showTrail: Boolean = true
) {
    val colors = AppTheme.colors
    Row(modifier, verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        IconAction(
            icon = Icons.AutoMirrored.Filled.ArrowBack,
            tooltip = "后退（${stack.backDepth}）",
            enabled = stack.canGoBack
        ) {
            stack.back()?.let(onNavigate)
        }
        IconAction(
            icon = Icons.AutoMirrored.Filled.ArrowForward,
            tooltip = "前进（${stack.forwardDepth}）",
            enabled = stack.canGoForward
        ) {
            stack.forward()?.let(onNavigate)
        }
        if (showTrail) {
            Spacer(Modifier.width(Sp.xs))
            Text(
                "历史 ${stack.backDepth} 步 · 当前 #${stack.current}",
                fontSize = 10.sp,
                color = colors.textSecondary
            )
        }
    }
}

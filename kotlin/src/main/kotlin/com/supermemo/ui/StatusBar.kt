package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp

// ═══════════════════════════════════════════════════════════════
//  状态栏：槽位 | 到期数 | 选中字数 | 今天负载 | 操作结果
// ═══════════════════════════════════════════════════════════════

@Composable
fun StatusBar(controller: AppController, modifier: Modifier = Modifier) {
    val el = controller.element
    val sel = controller.selection
    val stats = controller.stats
    val msgColor = when (controller.statusLevel) {
        StatusLevel.INFO -> AppTheme.colors.statusBarText
        StatusLevel.OK -> Color(0xFF9CE8A8)
        StatusLevel.WARN -> Color(0xFFFFD54F)
        StatusLevel.ERROR -> Color(0xFFFF9E95)
    }

    Surface(color = AppTheme.colors.statusBarBg, modifier = modifier) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            StatusCell("槽位", if (el != null) "#${el.slot}" else "—")
            StatusSep()
            StatusCell("到期", controller.dueSlots.size.toString())
            StatusSep()
            StatusCell("选中", "${sel?.text?.length ?: 0} 字")
            StatusSep()
            StatusCell("今天负载", stats?.todayBurden?.toString() ?: "—")
            StatusSep()
            StatusCell("第几天", stats?.dayNumber?.toString() ?: "—")
            StatusSep()

            Text(
                controller.status,
                fontSize = 11.sp,
                color = msgColor,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(horizontal = 4.dp)
            )

            Text(
                buildString {
                    append(if (controller.engineReady) "引擎✓" else "引擎✗")
                    append(" · ")
                    append(if (controller.readOnly) "只读" else "可写")
                    if (controller.hasCollection) {
                        append(" · ")
                        append(controller.collectionName)
                    }
                    // 构建时间：用来核对「我打开的是不是最新版」
                    append(" · ")
                    append(BuildInfo.shortLabel)
                },
                fontSize = 10.sp,
                color = AppTheme.colors.statusBarText.copy(alpha = 0.75f),
                maxLines = 1
            )
        }
    }
}

@Composable
private fun StatusCell(label: String, value: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 10.sp, color = AppTheme.colors.statusBarText.copy(alpha = 0.65f))
        Spacer(Modifier.width(4.dp))
        Text(value, fontSize = 11.sp, color = Color.White, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun StatusSep() {
    Box(
        Modifier
            .padding(horizontal = 8.dp)
            .width(1.dp)
            .height(11.dp)
            .background(AppTheme.colors.statusBarText.copy(alpha = 0.25f))
    )
}

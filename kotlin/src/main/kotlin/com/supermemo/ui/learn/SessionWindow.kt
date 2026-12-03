package com.supermemo.ui.learn

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme

/**
 * ═══════════════════════════════════════════════════════════════
 *  学习会话的独立窗口入口
 *
 *  MainScreen 集成方式（lead 侧一行）：
 *  ```kotlin
 *  if (sessionOpen) {
 *      LearningSessionWindow(controller) {
 *          sessionOpen = false
 *          controller.refreshCollection()   // 会话写过盘 → 刷新树 / 统计
 *      }
 *  }
 *  ```
 *
 *  为什么单独给一个 Window 而不直接塞进 MainScreen 的布局：会话是「全屏一次
 *  只做一件事」的原版交互（原版 ULearnForm 是独立窗体）；独立窗口也方便在
 *  不改 MainScreen 的前提下联调 / 截图。
 * ═══════════════════════════════════════════════════════════════
 */
@Composable
fun LearningSessionWindow(controller: AppController, onClose: () -> Unit) {
    Window(
        onCloseRequest = onClose,
        title = "SuperMemo · 学习会话（Kotlin 迁移版）",
        state = rememberWindowState(
            position = WindowPosition(90.dp, 40.dp),
            size = DpSize(1040.dp, 820.dp)
        )
    ) {
        AppTheme(
            mode = controller.settings.theme,
            uiFont = controller.settings.uiFont,
            fontScale = controller.settings.uiFontScale
        ) {
            SessionScreen(
                controller = controller,
                modifier = Modifier.fillMaxSize(),
                onExit = onClose
            )
        }
    }
}

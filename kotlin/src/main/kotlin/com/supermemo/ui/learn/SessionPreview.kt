package com.supermemo.ui.learn

import androidx.compose.runtime.remember
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ThemeMode
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts

/**
 * ═══════════════════════════════════════════════════════════════
 *  学习会话的独立预览入口（开发 / 截图用，不是正式主程序）
 *
 *  用法：
 *  ```
 *  java -cp <runtime classpath> com.supermemo.ui.learn.SessionPreviewKt C:\path\to\collection
 *  ```
 *  也可以只设环境变量 `SM_COLLECTION`。
 *
 *  与正式入口的区别：这里直接构造 AppController + 打开集合，不经过主窗口；
 *  评分 / Next repetition 仍然会真的写集合，所以预览一定指向**副本**。
 * ═══════════════════════════════════════════════════════════════
 */
fun main(args: Array<String>) = application {
    val path = remember {
        args.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }
            ?: System.getenv("SM_COLLECTION")?.trim()?.takeIf { it.isNotEmpty() }
    }
    if (path == null) {
        System.err.println("SessionPreview: 需要集合路径（参数或 SM_COLLECTION）；不写 C:\\supermemo\\systems\\")
    }
    val controller = remember {
        AppController().also { c ->
            if (path != null) c.openCollection(path)
        }
    }

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · 学习会话（Kotlin 迁移版 · 预览）",
        state = rememberWindowState(
            position = WindowPosition(90.dp, 40.dp),
            size = DpSize(1040.dp, 820.dp)
        )
    ) {
        AppTheme(
            mode = ThemeMode.LIGHT,
            uiFont = UiFonts.SYSTEM,
            fontScale = 1.0f
        ) {
            SessionScreen(
                controller = controller,
                onExit = ::exitApplication
            )
        }
    }
}

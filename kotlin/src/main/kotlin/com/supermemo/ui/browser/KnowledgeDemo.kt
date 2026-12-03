package com.supermemo.ui.browser

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.WindowState
import androidx.compose.ui.window.application
import com.supermemo.ui.AppController
import com.supermemo.ui.concept.KnowledgeTabs
import com.supermemo.ui.theme.AppTheme

/**
 * 独立演示窗口（不依赖 MainScreen / 不改 C 模块的任何文件）：
 *   左边 = 元素浏览器（功能组 4），右边 = 引用 / 链接 / 概念三个 tab（功能组 14）。
 *
 * 用于截图与手动验收：
 * ```
 * $env:SM_COLLECTION = "C:\sm19probe\KT_KNOWLEDGE_DEMO"
 * java -cp "<runtime classpath>" com.supermemo.ui.browser.KnowledgeDemo
 * ```
 */
object KnowledgeDemo {
    @JvmStatic
    fun main(args: Array<String>) {
        val path = System.getenv("SM_COLLECTION")?.trim()
            ?: System.getProperty("sm.collection")?.trim()
        val controller = AppController()
        if (!path.isNullOrEmpty()) {
            controller.openCollection(path)
            if (controller.currentSlot <= 0) {
                controller.reader?.allSlots()?.firstOrNull()?.let { controller.selectSlot(it) }
            }
        } else {
            controller.note("KnowledgeDemo：请用 SM_COLLECTION 指定一个集合副本")
        }
        val state = WindowState(
            position = WindowPosition(40.dp, 40.dp),
            size = DpSize(1380.dp, 880.dp)
        )

        application {
            Window(
                onCloseRequest = ::exitApplication,
                title = "Knowledge Org (F) — Browser + Reference/Link/Concept",
                state = state
            ) {
                AppTheme(
                    mode = controller.settings.theme,
                    uiFont = controller.settings.uiFont,
                    fontScale = controller.settings.uiFontScale
                ) {
                    Row(Modifier.fillMaxSize()) {
                        BrowserScreen(
                            controller = controller,
                            onOpenElement = { controller.selectSlot(it) },
                            modifier = Modifier.weight(1f).fillMaxHeight(),
                            onClose = { exitApplication() }
                        )
                        KnowledgeTabs(
                            controller = controller,
                            modifier = Modifier.width(430.dp).fillMaxHeight(),
                            initialTab = System.getenv("SM_DEMO_TAB")?.toIntOrNull() ?: 0
                        )
                    }
                }
            }
        }
    }
}

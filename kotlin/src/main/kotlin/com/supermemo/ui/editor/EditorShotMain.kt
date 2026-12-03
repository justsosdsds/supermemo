package com.supermemo.ui.editor

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ThemeMode
import com.supermemo.engine.CollectionStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  J 模块界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * 主窗口（`MainScreen.kt`，C 模块所有）还没把编辑器接进菜单，所以这里起一个独立窗口，
 * 在**真实集合副本**上把工具条 / 正文编辑 / 组件面板全部跑起来。
 *
 * ```
 *   java -cp <classes+compose> com.supermemo.ui.editor.EditorShotMainKt [slot] [demo]
 * ```
 *   · 第 1 个参数 = 初始槽位（默认 7）
 *   · 出现 `demo` = 启动后自动对前 3 个字做「粗体 + 高亮」（Formatter → putBody 写盘 → 重读校验）
 *
 * 数据来源：把 `%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制一份到
 * `%SM19_PROBE%\KT_J_SHOT_<pid>`，所有操作只在这份副本上做 ——
 * **绝不写 `C:\supermemo\systems\`**。
 */
fun main(args: Array<String>) = application {
    val slot = args.firstOrNull { it.toIntOrNull() != null }?.toInt() ?: 7
    val autoDemo = args.any { it == "demo" }

    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(File(probeRoot, "kt_runs"), "KT_J_SHOT_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        dest.parentFile?.mkdirs()
        src.copyRecursively(dest, overwrite = true)
    }
    val store = CollectionStore.open(dest.path)
    println("J shot: root=${dest.path} store=${store != null} slot=$slot demo=$autoDemo")

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin J 正文编辑与格式化",
        state = rememberWindowState(
            position = WindowPosition(10.dp, 10.dp),
            size = DpSize(1500.dp, 980.dp)
        )
    ) {
        LaunchedEffect(Unit) {
            window.minimumSize = java.awt.Dimension(1100, 700)
        }
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            EditorScreen(
                store = store,
                modifier = Modifier.fillMaxSize(),
                initialSlot = slot,
                autoDemo = autoDemo
            )
        }
    }
}

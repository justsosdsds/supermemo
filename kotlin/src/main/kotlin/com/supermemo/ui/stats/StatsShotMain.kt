package com.supermemo.ui.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.PostponeParams
import com.supermemo.core.ThemeMode
import com.supermemo.engine.StatsStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import com.supermemo.ui.workload.PostponeDialog
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  G 模块界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * 为什么单独有一个 main：本模块的两个界面（统计面板 / 推迟对话框）挂在
 * `ui/stats` 与 `ui/workload` 目录里，主窗口（`MainScreen.kt`，C 模块所有）
 * 还没把它们接进菜单。为了能**在真实数据上**截图验收，这里起一个独立窗口：
 *
 * ```
 *   java -cp <classes+compose> com.supermemo.ui.stats.StatsShotMainKt stats
 *   java -cp <classes+compose> com.supermemo.ui.stats.StatsShotMainKt history
 *   java -cp <classes+compose> com.supermemo.ui.stats.StatsShotMainKt postpone
 * ```
 *
 * 数据来源：把 `%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制一份到
 * `%SM19_PROBE%\KT_G_SHOT_<pid>`，所有操作只在这份副本上做 ——
 * **绝不写 `C:\supermemo\systems\`**。
 */
fun main(args: Array<String>) = application {
    val mode = args.firstOrNull() ?: "stats"
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_G_SHOT_${mode}_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val store = StatsStore.open(dest.path)
    println("G shot: mode=$mode root=${dest.path} store=${store != null}")

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin G 统计与负载",
        state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1500.dp, 1000.dp)
        )
    ) {
        LaunchedEffect(Unit) {
            window.minimumSize = java.awt.Dimension(900, 600)
        }
        ShotRoot(store = store, mode = mode)
    }
}

@Composable
private fun ShotRoot(store: StatsStore?, mode: String) {
    var dialog by remember { mutableStateOf(mode == "postpone") }
    var refresh by remember { mutableStateOf(0) }

    AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
            if (mode == "history") {
                HistoryOnlyScreen(store)
            } else {
                StatsScreen(
                    stats = store,
                    modifier = Modifier.fillMaxSize(),
                    selectedSlot = null,
                    refreshKey = refresh,
                    onRequestPostpone = { dialog = true }
                )
            }
            if (dialog) {
                PostponeDialog(
                    store = store,
                    initial = PostponeParams(),
                    runPreviewOnStart = true,
                    onApply = { refresh++ },
                    onDismiss = { dialog = false }
                )
            }
        }
    }
}

/**
 * 演示用：只画「复习历史」一张卡（截图时能把 11 行历史一次拍全）。
 * 生产界面用 [StatsScreen]，它把这张表放在页面底部。
 */
@Composable
private fun HistoryOnlyScreen(store: StatsStore?) {
    val rows = remember(store) { store?.recentHistory(200) ?: emptyList() }
    Column(Modifier.fillMaxSize().padding(Sp.l)) {
        Text(
            "复习历史 · RepetitionHistory.dat（最近 ${rows.size} 行，空行已过滤）",
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            color = AppTheme.colors.textPrimary
        )
        Spacer(Modifier.height(Sp.m))
        CardPanel(Modifier.fillMaxSize()) {
            HistoryTable(rows = rows, maxHeight = 860.dp)
        }
    }
}

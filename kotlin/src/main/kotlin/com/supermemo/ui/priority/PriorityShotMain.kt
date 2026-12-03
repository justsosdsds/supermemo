package com.supermemo.ui.priority

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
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
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.ThemeMode
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  K 模块界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * 与 G 模块的 `StatsShotMain` 同一套路：主窗口（C 模块）还没把优先级界面接进菜单，
 * 这里起一个独立窗口，在**真实 EXTEST 副本**上跑 [DefaultPriorityManager]：
 *
 * ```
 *   java -cp <classes+compose> com.supermemo.ui.priority.PriorityShotMainKt queue
 *   java -cp <classes+compose> com.supermemo.ui.priority.PriorityShotMainKt priority
 *   java -cp <classes+compose> com.supermemo.ui.priority.PriorityShotMainKt spread
 *   java -cp <classes+compose> com.supermemo.ui.priority.PriorityShotMainKt pending
 *   java -cp <classes+compose> com.supermemo.ui.priority.PriorityShotMainKt applied
 * ```
 *
 * 数据来源：把 `%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制一份到
 * `%SM19_PROBE%\KT_K_SHOT_<mode>_<pid>`，所有操作只在这份副本上做 ——
 * **绝不写 `C:\supermemo\systems\`**。
 *
 * `applied` 模式会先真的执行一次 `applyChange(CHANGE +30)` 再截图，用来证明
 * 「界面 → 引擎 → priority.sub 写盘」这条链路是通的。
 */
fun main(args: Array<String>) = application {
    val mode = args.firstOrNull() ?: "queue"
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_K_SHOT_${mode}_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val store = CollectionStore.open(dest.path)
    val manager = store?.let { DefaultPriorityManager(it) }
    println("K shot: mode=$mode root=${dest.path} store=${store != null} manager=${manager != null}")
    if (manager != null) {
        val q = manager.queue()
        println("queue(${q.size}) = " + q.joinToString(" ") { "#${it.slot}" })
        println("percent      = " + q.joinToString(" ") { "%.1f".format(it.percent) })
        println("due          = " + q.filter { it.isDue }.joinToString(" ") { "#${it.slot}" })
        println("pendingSize  = ${manager.pendingSize()}")
    }
    if (mode == "applied" && manager != null) {
        val before = manager.queue().map { it.slot }
        val affected = manager.applyChange(PriorityChange(listOf(3), PriorityAction.CHANGE, 30))
        val after = manager.queue().map { it.slot }
        println("applied CHANGE +30 on slot 3: affected=$affected")
        println("queue before = $before")
        println("queue after  = $after")
    }

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin K 优先级与队列",
        state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1440.dp, 980.dp)
        )
    ) {
        ShotRoot(manager = manager, mode = mode)
    }
}


@Composable
private fun ShotRoot(manager: DefaultPriorityManager?, mode: String) {
    var selected by remember { mutableStateOf(emptySet<Int>()) }
    var refresh by remember { mutableStateOf(0) }
    var dialog by remember { mutableStateOf(mode == "priority" || mode == "spread" || mode == "pending") }

    AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
            Column(Modifier.fillMaxSize().padding(Sp.l)) {
                Text(
                    "K · 优先级与队列 —— ${mode}（真实 EXTEST 副本，PriorityManager 驱动）",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = AppTheme.colors.textPrimary
                )
                Spacer(Modifier.height(Sp.s))
                CardPanel(Modifier.fillMaxWidth()) {
                    QueuePanel(
                        manager = manager,
                        selected = selected,
                        onSelectionChange = { selected = it },
                        refreshKey = refresh,
                        onOpenPriority = { dialog = true },
                        onOpenSpread = { dialog = true },
                        onOpenPending = { dialog = true }
                    )
                }
                Spacer(Modifier.height(Sp.s))
                Text(
                    "拖 ≡ 可上下调序（SET_POSITION）；工具条按钮走 MOVE_TO_TOP / MOVE_TO_BOTTOM / SET_POSITION；" +
                        "改完立刻写回 info/priority.sub。",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
            if (dialog) {
                when (mode) {
                    "priority" -> PriorityDialog(
                        manager = manager,
                        slots = selected.toList().ifEmpty { listOf(3) },
                        runPreviewOnStart = true,
                        onApplied = { refresh++ },
                        onDismiss = { dialog = false }
                    )
                    "spread" -> SpreadDialog(
                        manager = manager,
                        slots = selected.toList().ifEmpty { listOf(9, 10, 11) },
                        runPreviewOnStart = true,
                        onApplied = { refresh++ },
                        onDismiss = { dialog = false }
                    )
                    "pending" -> PendingDialog(
                        manager = manager,
                        slots = selected.toList(),
                        runPreviewOnStart = true,
                        onApplied = { refresh++ },
                        onDismiss = { dialog = false }
                    )
                    else -> Unit
                }
            }
        }
    }
}

package com.supermemo.ui.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ElementType
import com.supermemo.core.ThemeMode
import com.supermemo.data.TDateTime
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultLearningEngine
import com.supermemo.engine.StatsStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  P 模块（统计细节）演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * ```
 *   java -cp <classes+jars> com.supermemo.ui.stats.PStatsShotMainKt history
 *   ... timeline | sim | graph | sort | time
 * ```
 *
 * 数据准备：复制一份 EXTEST 到 `%SM19_PROBE%\KT_P_STAT_<mode>_<pid>`，
 * 然后用**真实引擎**（[DefaultLearningEngine.gradeItem] + [Scheduler] 公式）
 * 对第一张 Item 连打 5 次评分（4,4,3,5,4，时间分散在过去 10 天），
 * 于是 RepetitionHistory.dat 里就有了多条**真实**的历史行（间隔/日期/AF 都是引擎写的）。
 * 绝不手写假历史，也绝不碰 `C:\supermemo\systems\`。
 */
fun main(args: Array<String>) = application {
    val mode = args.firstOrNull() ?: "history"
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_P_STAT_${mode}_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    println("P stats shot: mode=$mode root=${dest.path} seed=${seedRealHistory(dest)}")

    val store = StatsStore.readOnly(dest.path)

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin P 统计细节 · $mode",
        alwaysOnTop = true,
        state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1500.dp, 1000.dp)
        )
    ) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                StatsDetailScreen(store = store, initialTab = tabOf(mode))
            }
        }
    }
}

private fun tabOf(mode: String): Int = when (mode) {
    "timeline" -> 1
    "sim" -> 2
    "graph" -> 3
    "sort" -> 4
    "time" -> 5
    else -> 0
}

/**
 * 用真实引擎给第一张 Item 打 5 次分（时间分散在过去 10 天）。
 * 这样复习历史 / 时间线 / 排序 / 时间日志里都有真实的多行数据。
 */
private fun seedRealHistory(root: File): String {
    val store = CollectionStore.open(root.path) ?: return "CollectionStore.open failed"
    val table = store.elementTable()
    // 选间隔最小的 Item：它的间隔序列会落在 16 位 +25（×1000）的 65 天范围内，
    // 这样截图里的「新间隔」全部是真实记录值，而不是 65535 哨兵。
    val slot = table.liveSlots()
        .mapNotNull { table.info(it) }
        .filter { it.elementType == ElementType.ITEM && it.interval >= 1 }
        .minByOrNull { it.interval }
        ?.slot ?: return "no live Item"
    val engine = DefaultLearningEngine(store)
    val grades = listOf(4, 4, 3, 5, 4)
    val base = TDateTime.today()
    val n = grades.size
    var ok = 0
    for ((i, g) in grades.withIndex()) {
        val t = base - (n - 1 - i) * 2.5
        engine.nowProvider = { t }
        val r = engine.gradeItem(slot, g)
        if (r.ok) ok++
        println("  seed grade slot=$slot grade=$g when=$t ok=${r.ok} ${r.message}")
    }
    return "slot $slot graded $ok/${grades.size}"
}

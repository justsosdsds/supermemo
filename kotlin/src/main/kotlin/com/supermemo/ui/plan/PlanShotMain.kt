package com.supermemo.ui.plan

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.PlanEntry
import com.supermemo.core.ThemeMode
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.PlanService
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.io.File
import java.time.LocalDate
import java.time.YearMonth

/**
 * ═══════════════════════════════════════════════════════════════
 *  M 模块 · 计划与任务 界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * 为什么单独有 main：主窗口菜单属 C 模块，M 模块不改 `MainScreen.kt`。
 * 为了能在**真实集合**上截图验收，这里起一个独立窗口：
 *
 * ```
 *   java -cp <runtimeCp> com.supermemo.ui.plan.PlanShotMainKt
 * ```
 *
 * 数据来源：把 `%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制到
 * `%SM19_PROBE%\KT_M_SHOT_plan_<pid>`，**所有写入只在这份副本上** ——
 * 绝不写 `C:\supermemo\systems\`。
 *
 * 演示数据（只在副本里、只在新副本上创建）：
 *   · 4 个任务（一个已逾期、一个已完成）—— EXTEST 原集合里没有 Task 元素；
 *   · 两个计划文件 —— 原版 `C:\supermemo\plans` 是**空目录**，没有真实样本可读，
 *     所以按 `uPlanDlg.pas` 的格式写两个示例（日期名日程 + 普通名字日程），
 *     用来演示日历格子和拖拽源。**截图里的计划数字是演示数据**，报告里已注明。
 */
fun main(args: Array<String>) {
    val monthArg = args.firstOrNull { it.startsWith("--month=") }?.substringAfter('=')
    val initialMonth = monthArg?.let { runCatching { YearMonth.parse(it) }.getOrNull() }
        ?: YearMonth.now()
    // --no-seed：不造演示数据，只显示集合里的真实文件（看 EXTEST 的真实 stats/time.tim 用）
    val seed = args.none { it == "--no-seed" }
    val service = prepareService(seed = seed)
    println("M plan shot: month=$initialMonth seed=$seed")
    application {
        Window(
            onCloseRequest = ::exitApplication,
            title = "SuperMemo · Kotlin M 计划与任务",
            state = rememberWindowState(
                position = WindowPosition(20.dp, 10.dp),
                size = DpSize(1500.dp, 940.dp)
            )
        ) {
            LaunchedEffect(Unit) {
                window.minimumSize = java.awt.Dimension(1200, 760)
            }
            ShotRoot(service, initialMonth)
        }
    }
}

private fun prepareService(seed: Boolean): PlanService? {
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_M_SHOT_plan_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val store = CollectionStore.open(dest.path)
    val service = store?.let { PlanService(it) }
    println("M plan shot: root=${dest.path} store=${store != null}")
    if (service != null && seed) seedDemoData(service)
    return service
}

@Composable
private fun ShotRoot(service: PlanService?, initialMonth: YearMonth) {
    AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background).padding(Sp.l)) {
            PlanDashboard(
                service = service,
                modifier = Modifier.fillMaxSize(),
                initialMonth = initialMonth
            )
        }
    }
}

/** 只在**临时副本**里造演示数据；已有数据时不覆盖。 */
private fun seedDemoData(service: PlanService) {
    val today = LocalDate.now()

    if (service.tasks().isEmpty()) {
        val overdue = service.addTask("整理 EXTEST 探针脚本", today.minusDays(5).toString(), 3)
        val done = service.addTask("读 uTaskManager.pas 的 57 字节记录", today.minusDays(2).toString(), 6)
        service.addTask("写阶段 3 的 M 模块报告", today.plusDays(3).toString(), 8)
        service.addTask("复习 Kotlin 迁移 checklist", today.plusDays(9).toString(), 5)
        if (done > 0) service.completeTask(done)
        println("M plan shot: seeded tasks (overdue=$overdue done=$done)")
    }

    val planDir = service.planWriteDir()
    planDir.mkdirs()
    val month = YearMonth.now()
    if (planDir.listFiles().orEmpty().none { it.extension.equals("txt", true) }) {
        File(planDir, "Default schedule.txt").writeText(
            "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
                "Activity1=0 08:00 晨间阅读\r\n" +
                "Activity2=0 09:00 写报告\r\n" +
                "Activity3=0 11:00 代码审查\r\n" +
                "Activity4=0 14:00 复习\r\n",
            Charsets.UTF_8
        )
        val d1 = month.atDay(minOf(5, month.lengthOfMonth())).toString()
        val d2 = month.atDay(minOf(12, month.lengthOfMonth())).toString()
        File(planDir, "$d1.txt").writeText(
            "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
                "Activity1=0 09:00 迁移笔记：WebImporter\r\n" +
                "Activity2=0 10:30 迁移笔记：Planner\r\n",
            Charsets.UTF_8
        )
        File(planDir, "$d2.txt").writeText(
            "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
                "Activity1=0 09:00 阶段 3 集成验收\r\n",
            Charsets.UTF_8
        )
        println("M plan shot: seeded plans d1=$d1 d2=$d2 " +
            "readBack=${service.plans(d1, d1).size} schedules=${service.schedules().map { it.name }}")
        val id = service.addPlan(PlanEntry(0, d2, 0, "复盘任务记录格式", 30, false))
        println("M plan shot: addPlan on $d2 -> id=$id")
    }
}

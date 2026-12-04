package com.supermemo

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyShortcut
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.MenuBar
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.Grade
import com.supermemo.core.ThemeMode
import com.supermemo.ui.AppController
import com.supermemo.ui.FileDialogs
import com.supermemo.ui.MainScreen
import java.awt.Dimension

/**
 * 入口。窗口 + 原生菜单栏 + MainScreen。
 *
 * 原生菜单直接把原版的主菜单搬到桌面标题栏下，
 * 和 Ctrl+K 命令面板共用同一批 AppController 方法。
 */
/**
 * 命令行开关（与 Pascal 版对齐，也给自动化截图/测试用）：
 *   --open=<集合路径>   启动时打开集合
 *   --slot=<N>          打开后选中第 N 个元素
 *   --view=reader|browser|stats   启动视图
 */
fun argOpt(name: String): String? {
    val prefix = "--" + name + "="
    val all = System.getProperty("sm19.args").orEmpty()
    // 路径里可能有空格，所以按 "--" 分段而不是按空格
    return all.split("--")
        .firstOrNull { it.startsWith(name + "=") }
        ?.substring(name.length + 1)
        ?.trim()
        ?.takeIf { it.isNotEmpty() }
}

fun main(args: Array<String>) {
    // 把 args 传给 argOpt
    System.setProperty("sm19.args", args.joinToString(" "))

    // ── 宿主选择 ──────────────────────────────────────────────
    // Chromium 后端必须用 JFrame 外壳（重量级 JCEF 组件无法放进 Compose 树），
    // Compose 后端仍走原来的 Compose Window。两条路共享同一个 AppController。
    //
    // 命令行 --reader 优先；没给就按**持久化偏好**决定
    // （默认 CHROMIUM —— 高保真是主路径，Compose 是备用）。
    val shell = argOpt("reader")?.lowercase() ?: readPersistedReaderBackend()
    if (shell == "chromium") {
        runChromiumShell()
        return
    }
    runComposeShell()
}

/**
 * 读持久化的阅读后端偏好（与 AppController.loadReaderBackend 同一个存储）。
 * 为啥在 main() 里也要读：外壳要按后端二选一，而 AppController 在壳内部才创建。
 */
private fun readPersistedReaderBackend(): String = runCatching {
    java.util.prefs.Preferences
        .userNodeForPackage(Class.forName("com.supermemo.ui.AppController"))
        .node("reader")
        .get("backend", "CHROMIUM")
}.getOrDefault("CHROMIUM").lowercase()

/** A 方案：JFrame 外壳 + JCEF 阅读区 + ComposePanel 侧栏 */
private fun runChromiumShell() {
    val controller = AppController()
    argOpt("open")?.takeIf { it.isNotBlank() }?.let { controller.openCollection(it) }
    argOpt("slot")?.toIntOrNull()?.let { if (it > 0) controller.selectSlot(it) }
    controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.CHROMIUM)
    // 诊断：--stress-switch=N 连续切换 N 次并校验（0 = 关闭）
    val stress = argOpt("stress-switch")?.toIntOrNull() ?: 0
    val rapid = argOpt("stress-rapid")?.toIntOrNull() ?: 0
    val e2e = argOpt("e2e-reading")?.toIntOrNull() ?: 0
    val openDialog = argOpt("open-dialog") ?: ""
    val fidelity = argOpt("fidelity-shot") ?: ""
    com.supermemo.ui.AppShell.launch(
        controller, stressSwitch = stress, rapidSwitch = rapid,
        e2eReadingSlot = e2e, openDialog = openDialog, fidelityShots = fidelity
    )
}

/** 原 Compose 外壳（保留，作为降级与对照路径） */
private fun runComposeShell() = application {
    val controller = remember { AppController() }

    LaunchedEffect(Unit) {
        argOpt("open")?.takeIf { it.isNotBlank() }?.let { controller.openCollection(it) }
        argOpt("slot")?.toIntOrNull()?.let { if (it > 0) controller.selectSlot(it) }
        when (argOpt("view")) {
            "browser" -> controller.view = com.supermemo.ui.MainView.BROWSER
            "stats" -> controller.view = com.supermemo.ui.MainView.STATS
            "queue" -> controller.view = com.supermemo.ui.MainView.QUEUE
            "plan" -> controller.view = com.supermemo.ui.MainView.PLAN
        }
        when (argOpt("reader")) {
            "chromium" -> controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.CHROMIUM)
            "compose" -> controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.COMPOSE)
        }
    }

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin 迁移版（Compose Desktop）",
        state = rememberWindowState(
            position = WindowPosition(30.dp, 20.dp),
            size = DpSize(1480.dp, 920.dp)
        )
    ) {
        LaunchedEffect(Unit) {
            window.minimumSize = Dimension(1120, 700)
        }

        MenuBar {
            Menu("文件") {
                Item("打开集合…", shortcut = KeyShortcut(Key.O, ctrl = true)) {
                    FileDialogs.chooseCollection(
                        window,
                        controller.collectionPath?.let { java.io.File(it).parent }
                    )?.let { controller.openCollection(it) }
                }
                Item(
                    "关闭集合",
                    enabled = controller.hasCollection,
                    shortcut = KeyShortcut(Key.W, ctrl = true)
                ) { controller.closeCollection() }
                Item("刷新集合", shortcut = KeyShortcut(Key.F5)) { controller.refreshCollection() }
                Separator()
                Item(
                    "从网页导入…",
                    enabled = controller.writer != null,
                    shortcut = KeyShortcut(Key.I, ctrl = true, shift = true)
                ) { controller.webImportVisible = true }
                Item("导入文件…", enabled = controller.writer != null) {
                    controller.importVisible = true
                }
                Item("导出…", enabled = controller.hasCollection) { controller.exportVisible = true }
                Item("备份与恢复…", enabled = controller.hasCollection) {
                    controller.backupVisible = true
                }
                Separator()
                Item("选项…", enabled = controller.hasCollection) { controller.optionsVisible = true }
                Item(
                    "注册表管理器…",
                    enabled = controller.registryAdmin != null
                ) { controller.registryVisible = true }
                Separator()
                Item("设置…", shortcut = KeyShortcut(Key.Comma, ctrl = true)) {
                    controller.settingsVisible = true
                }
                Separator()
                Item("退出", shortcut = KeyShortcut(Key.Q, ctrl = true)) { exitApplication() }
            }

            Menu("学习") {
                Item("Next repetition", shortcut = KeyShortcut(Key.N)) { controller.nextRepetition() }
                Separator()
                Item("Bad（1）", shortcut = KeyShortcut(Key.One)) { controller.grade(Grade.BAD) }
                Item("Fail（2）", shortcut = KeyShortcut(Key.Two)) { controller.grade(Grade.FAIL) }
                Item("Pass（3）", shortcut = KeyShortcut(Key.Three)) { controller.grade(Grade.PASS) }
                Item("Good（4）", shortcut = KeyShortcut(Key.Four)) { controller.grade(Grade.GOOD) }
                Item("Bright（5）", shortcut = KeyShortcut(Key.Five)) { controller.grade(Grade.BRIGHT) }
                Separator()
                Item("Done", shortcut = KeyShortcut(Key.Delete)) { controller.done() }
                Item("Remember…") { controller.askRemember() }
                Item("Reschedule…") { controller.askReschedule() }
                Item("Queue") { controller.queueElement() }
                Separator()
                Item("Extract（选中文字）", shortcut = KeyShortcut(Key.E, ctrl = true)) {
                    controller.extractSelection()
                }
                Item("Cloze（选中文字）", shortcut = KeyShortcut(Key.C, ctrl = true, shift = true)) {
                    controller.clozeSelection()
                }
                Item("高亮选中文字") { controller.highlightSelection() }
                Item("清除高亮") { controller.clearHighlights() }
            }

            Menu("阅读") {
                Item("跳到下一个到期元素") { controller.selectNextDue() }
                Item("跳到队列第一个元素") { controller.selectFromQueue() }
                Separator()
                Item("展开知识树") { controller.expandAll() }
                Item("折叠知识树") { controller.collapseAll() }
                Item("回到根节点") { controller.selectSlot(controller.rootSlot) }
            }

            Menu("视图") {
                Item("命令面板", shortcut = KeyShortcut(Key.K, ctrl = true)) {
                    controller.paletteVisible = true
                }
                Separator()
                Item("阅读", enabled = controller.hasCollection) {
                    controller.view = com.supermemo.ui.MainView.READER
                }
                Item("浏览器", enabled = controller.hasCollection) {
                    controller.view = com.supermemo.ui.MainView.BROWSER
                }
                Item("队列", enabled = controller.hasCollection) {
                    controller.view = com.supermemo.ui.MainView.QUEUE
                }
                Item("统计", enabled = controller.hasCollection) {
                    controller.view = com.supermemo.ui.MainView.STATS
                }
                Item("计划与任务", enabled = controller.hasCollection) {
                    controller.view = com.supermemo.ui.MainView.PLAN
                }
                Separator()
                Item("展开优先级…", enabled = controller.priorityManager != null) {
                    controller.spreadVisible = true
                }
                Item("自动推迟…", enabled = controller.statsStore != null) {
                    controller.postponeVisible = true
                }
                Item("学习会话…", enabled = controller.engine != null) {
                    val slots = controller.dueSlotsForSession()
                    if (slots.isEmpty()) {
                        controller.setStatus("今天没有到期元素", com.supermemo.ui.StatusLevel.WARN)
                    } else {
                        controller.startSession(slots)
                    }
                }
                Separator()
                Item("阅读器：Chromium 高保真", enabled = controller.hasCollection) {
                    controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.CHROMIUM)
                }
                Item("阅读器：Compose 渲染", enabled = controller.hasCollection) {
                    controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.COMPOSE)
                }
                Separator()
                Item("显示 FSRS 面板（右栏）") {
                    if (controller.rightTab == com.supermemo.ui.RightTab.FSRS) {
                        controller.rightTab = com.supermemo.ui.RightTab.PROPERTIES
                    } else {
                        controller.rightTab = com.supermemo.ui.RightTab.FSRS
                    }
                }
                Separator()
                Item("主题：跟随系统") { controller.setTheme(ThemeMode.SYSTEM) }
                Item("主题：浅色") { controller.setTheme(ThemeMode.LIGHT) }
                Item("主题：深色") { controller.setTheme(ThemeMode.DARK) }
            }

            Menu("工具") {
                Item("返回上一个元素", enabled = controller.hasCollection) { controller.goBack() }
                Item("前进", enabled = controller.hasCollection) { controller.goForward() }
                Separator()
                Item("仁慈重排…", enabled = controller.writer != null) {
                    controller.mercyVisible = true
                }
                Item("学习模拟…", enabled = controller.hasCollection) {
                    controller.learnSimVisible = true
                }
                Item("任务列表编辑…", enabled = controller.hasCollection) {
                    controller.tasklistVisible = true
                }
                Item("计划参数…", enabled = controller.planner != null) {
                    controller.planParamVisible = true
                }
                Separator()
                Item("样式表编辑…", enabled = controller.hasCollection) {
                    controller.stylesheetVisible = true
                }
                Item("命中区编辑…", enabled = controller.currentSlot > 0) {
                    controller.hitEditorVisible = true
                }
                Item("拼写检查…", enabled = controller.currentSlot > 0) {
                    controller.spellTargetText = controller.bodyHtml
                    controller.spellVisible = true
                }
                Separator()
                Item("知识库分析…", enabled = controller.hasCollection) {
                    controller.analysisVisible = true
                }
                Item("脚本编辑器…", enabled = controller.hasCollection) {
                    controller.scriptVisible = true
                }
                Item("文件浏览器…") { controller.fileBrowserVisible = true }
                Item("邮件导入（.eml）…", enabled = controller.writer != null) {
                    controller.mailImportVisible = true
                }
                Separator()
                Item("布局管理…", enabled = controller.hasCollection) {
                    controller.layoutVisible = true
                }
                Item("本地化…", enabled = controller.hasCollection) {
                    controller.localizationVisible = true
                }
                Separator()
                Item("FSRS 记忆算法…", enabled = controller.hasCollection) {
                    controller.fsrsPanelVisible = true
                }
            }

            Menu("帮助") {
                Item("关于 SuperMemo") { controller.aboutVisible = true }
                Item("快捷键说明") { controller.settingsVisible = true }
            }
        }

        MainScreen(
            controller = controller,
            window = window,
            smoke = System.getenv("SM19_SMOKE") == "1",
            onSmokeDone = { exitApplication() }
        )
    }
}

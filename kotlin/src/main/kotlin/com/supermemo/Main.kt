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
/**
 * 布尔开关：`--flag` 或 `--flag=1` 都算开，`--flag=0/false/no` 算关。
 *
 * 为什么单独写一个：`argOpt` 只认 `--name=value`，
 * 直接写 `--auto-fold` 会返回 null（实测踩过，参数静默失效）。
 */
fun argFlag(name: String): Boolean {
    val all = System.getProperty("sm19.args").orEmpty()
    return all.split("--").any { seg ->
        val s = seg.trim()
        if (s == name) return@any true
        if (s.startsWith("$name=")) {
            val v = s.substringAfter('=').trim().lowercase()
            return@any !(v == "0" || v == "false" || v == "no" || v.isEmpty())
        }
        false
    }
}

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

    // ── 单实例锁 ─────────────────────────────────────────────
    // 两个实例同时跑会各自占一份 CEF（7 个 helper 进程）、两个窗口、
    // 两份 collection 缓存 —— 实测过：连开 = 2 窗口 / 4 进程 / 7 helper。
    // 这里用一个文件锁挡住第二个实例（便携版会被启动器重定向到包内，互不干扰）。
    if (!acquireSingleInstanceLock()) {
        val running = readRunningInstanceInfo()
        val msg = if (running.isBlank()) {
            "SuperMemo 已经在运行。\n请切换到已打开的窗口。"
        } else {
            "SuperMemo 已经在运行。\n\n$running\n\n请切换到已打开的窗口。"
        }
        println("[SINGLE] " + msg.replace('\n', ' '))
        // 用**自动关闭**的对话框：用户能看到原因，但不会有进程卡在模态等待里
        // （模态对话框会留下一个僵持的进程，实测过：第二个实例一直不退出）。
        runCatching {
            val dlg = javax.swing.JOptionPane(
                msg, javax.swing.JOptionPane.INFORMATION_MESSAGE,
                javax.swing.JOptionPane.DEFAULT_OPTION
            )
            val win = javax.swing.JDialog()
            win.isUndecorated = true
            win.contentPane.add(dlg)
            win.pack()
            win.setLocationRelativeTo(null)
            win.isVisible = true
            Thread {
                Thread.sleep(2600)
                javax.swing.SwingUtilities.invokeLater { win.dispose() }
            }.apply { isDaemon = true }.start()
            win.isVisible = true
        }
        return
    }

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
    // --auto-fold  启动即开启「摘录后自动折叠」（脚本化验证用）
    if (argFlag("auto-fold")) controller.autoFoldAfterExtract = true

    // --zoom=1.5  启动时设定整体缩放（也方便脚本化截图验证）
    argOpt("zoom")?.toDoubleOrNull()?.let { if (it > 0) controller.applyAppZoom(it) }

    // --import-epub=<path>  无界面导入一本 EPUB 后退出（脚本化验证 / 批量导入用）
    // 集合由 --open 指定。走的是和 GUI 完全相同的路径：splitDepth = -1 → 整本一个元素。
    argOpt("import-epub")?.takeIf { it.isNotBlank() }?.let { epubPath ->
        val epub = java.io.File(epubPath)
        println("[IMPORT] 开始导入 " + epub.absolutePath + " -> " + controller.collectionPath)
        if (!epub.isFile) {
            println("[IMPORT] EPUB 不存在")
            Runtime.getRuntime().halt(2)
        }
        val before = runCatching { controller.reader?.allSlots()?.size ?: 0 }.getOrDefault(0)
        controller.importSourceFile(epub)
        // 等后台导入线程跑完（最多 60 秒）
        var waited = 0
        while (controller.epubImportBusy != null && waited < 60_000) {
            Thread.sleep(200); waited += 200
        }
        Thread.sleep(1500)
        val after = runCatching { controller.reader?.allSlots()?.size ?: 0 }.getOrDefault(0)
        println("[IMPORT] 元素数 " + before + " -> " + after + "（新增 " + (after - before) + "）")
        println("[IMPORT] 状态: " + controller.status)
        Runtime.getRuntime().halt(if (after > before) 0 else 3)
    }
    controller.applyReaderBackend(com.supermemo.ui.ReaderBackendChoice.CHROMIUM)
    // 诊断：--stress-switch=N 连续切换 N 次并校验（0 = 关闭）
    val stress = argOpt("stress-switch")?.toIntOrNull() ?: 0
    val rapid = argOpt("stress-rapid")?.toIntOrNull() ?: 0
    val e2e = argOpt("e2e-reading")?.toIntOrNull() ?: 0
    val openDialog = argOpt("open-dialog") ?: ""
    val fidelity = argOpt("fidelity-shot") ?: ""
    com.supermemo.ui.AppShell.launch(
        controller, stressSwitch = stress, rapidSwitch = rapid,
        e2eReadingSlot = e2e, openDialog = openDialog, fidelityShots = fidelity,
        regionRect = (argOpt("region-rect") ?: "")
    )
}

/** 原 Compose 外壳（保留，作为降级与对照路径） */
private fun runComposeShell() = application {
    val controller = remember { AppController() }

    LaunchedEffect(Unit) {
        argOpt("open")?.takeIf { it.isNotBlank() }?.let { controller.openCollection(it) }
        argOpt("slot")?.toIntOrNull()?.let { if (it > 0) controller.selectSlot(it) }
    // --auto-fold  启动即开启「摘录后自动折叠」（脚本化验证用）
    if (argFlag("auto-fold")) controller.autoFoldAfterExtract = true

    // --zoom=1.5  启动时设定整体缩放（也方便脚本化截图验证）
    argOpt("zoom")?.toDoubleOrNull()?.let { if (it > 0) controller.applyAppZoom(it) }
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
                // EPUB 走专用导入器（SourceLibrary + EpubImporter），
                // 不复用 ImportDialog —— 那条路只处理 html/txt/md。
                Item("导入 EPUB…", enabled = controller.writer != null) {
                    controller.pickAndImportEpub()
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

// ── 单实例：文件锁 ─────────────────────────────────────────────
private var instanceLock: java.nio.channels.FileLock? = null
private var instanceChannel: java.nio.channels.FileChannel? = null

private fun lockFile(): java.io.File {
    val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
        ?: System.getProperty("java.io.tmpdir")
    val dir = java.io.File(base, "SuperMemoKotlin")
    dir.mkdirs()
    return java.io.File(dir, "app.lock")
}

/**
 * 尝试取单实例锁。拿到返回 true；已被别的实例占用返回 false。
 *
 * 用 `FileLock.tryLock()`：进程崩溃时操作系统会自动释放，不会留下死锁。
 */
private fun acquireSingleInstanceLock(): Boolean {
    return runCatching {
        val f = lockFile()
        val ch = java.io.RandomAccessFile(f, "rw").channel
        val lock = ch.tryLock()
        if (lock == null) {
            ch.close()
            return false
        }
        instanceChannel = ch
        instanceLock = lock
        // 写入当前进程信息，便于第二个实例提示
        runCatching {
            ch.truncate(0)
            ch.write(java.nio.ByteBuffer.wrap(
                ("pid=" + ProcessHandle.current().pid() + " 目录=" + System.getProperty("user.dir"))
                    .toByteArray(Charsets.UTF_8)
            ))
            ch.force(true)
        }
        // 退出时释放（正常退出走这里；异常退出由 OS 释放）
        Runtime.getRuntime().addShutdownHook(Thread {
            runCatching { instanceLock?.release() }
            runCatching { instanceChannel?.close() }
        })
        true
    }.getOrDefault(true)      // 锁机制本身出错时**放行**，不要因为锁坏掉而无法启动
}

/** 读已运行实例写进去的信息（可能为空） */
private fun readRunningInstanceInfo(): String = runCatching {
    val f = lockFile()
    if (!f.exists()) return@runCatching ""
    f.readText(Charsets.UTF_8).trim()
}.getOrDefault("")

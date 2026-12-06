package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.awt.ComposePanel
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.supermemo.reader.jcef.JcefReaderBackend
import com.supermemo.reader.jcef.ReaderStatus
import com.supermemo.reader.jcef.ReaderStatusEvent
import com.supermemo.ui.browser.BrowserScreen
import com.supermemo.ui.priority.QueuePanel
import com.supermemo.ui.stats.StatsScreen
import com.supermemo.ui.dialogs.AppZoomScope
import com.supermemo.ui.theme.AppTheme
import java.awt.BorderLayout
import java.awt.Dimension
import java.awt.event.KeyEvent
import java.awt.event.WindowAdapter
import java.awt.event.WindowEvent
import java.io.File
import javax.swing.JDialog
import javax.swing.JFrame
import javax.swing.JPanel
import javax.swing.KeyStroke
import javax.swing.SwingUtilities
import javax.swing.UIManager

/**
 * ═══════════════════════════════════════════════════════════════════
 *  A 方案宿主：JFrame（Swing）为外壳，Compose 用 ComposePanel 分块嵌入，
 *  阅读区直接交给 JCEF 的重量级组件。
 * ═══════════════════════════════════════════════════════════════════
 *
 * 为什么必须这样做（2026-12-04 实测）：
 *   · Compose 的 `SwingPanel` 承载 JCEF → 白屏且收不到输入
 *   · `JFrame` 直接容纳 JCEF → 渲染、点击、滚轮、拖选、缩放全部正常
 *   逐级验证见 `C:\sm19probe\jcefhybrid`（stage 0…4 全部 PASS）。
 *
 * 约束落实：
 *   1. **共享状态**：整个 shell 只有一个 [AppController]，所有 ComposePanel 共用；
 *      跨面板的临时状态（搜索词等）也由 shell 持有同一份 snapshot state。
 *   2. **线程边界**：EDT 只做 Swing 操作；CEF 初始化在后台线程；
 *      CEF 回调一律经 [SwingUtilities.invokeLater] 回到 EDT。
 *   3. **焦点/快捷键**：`KeyboardFocusManager` 全局分发，先于 JCEF 与 Compose 拿到按键。
 *   4. **复用浏览器**：章节切换只调 `load()`，不重建 CefBrowser。
 *   5. **渲染器无关**：核业务层只看到 [AppController]；JCEF 对象不出现在这里以外。
 *   8. **真实状态**：窗口标题与状态栏读 [ReaderStatusEvent]，不猜。
 */
object AppShell {

    private const val LEFT_W = 276
    private const val RIGHT_W = 340

    /** 跨面板共享的临时状态（必须由 shell 持有，不能在各自面板里 remember） */
    private var searchQuery by mutableStateOf("")

    private var frame: JFrame? = null
    private var overlayDialog: JDialog? = null
    private var readerBackendRef: JcefReaderBackend? = null
    private var readerSession: ReaderSession? = null

    /** 启动参数：切换压测次数（0 = 关闭）。诊断用，不影响正常运行 */
    private var stressSwitches = 0

    /** 启动参数：快速切换压测次数（0 = 关闭） */
    private var rapidSwitches = 0

    /** 启动参数：增量阅读闭环端到端（0 = 关闭；>0 = 章节点） */
    private var e2eChapterSlot = 0

    /** 启动参数：还原度批量截图目录（空 = 关闭） */
    private var fidelityShotDir = ""
    private var openDialog = ""

    /** 外壳是否还在跑（浮层监控线程的循环条件，不能用 frame.isDisplayable 判断） */
    @Volatile private var shellRunning = true

    /** 主窗口引用（浮层居中 / 焦点归还用） */
    @Volatile private var shellFrame: JFrame? = null

    // ── 整体缩放要同时改「AWT 面板尺寸」 ──
    // Compose 内部靠 AppZoomScope 覆盖 density 缩放；但顶栏/底栏是 BorderLayout 的
    // NORTH/SOUTH，高度来自 preferredSize，**不会跟着 Compose 缩放走**。
    // 不一起改的话，150% 时顶栏第二排会被裁掉（实测）。
    @Volatile private var shellTopPanel: java.awt.Component? = null
    @Volatile private var shellBottomPanel: java.awt.Component? = null
    private const val BASE_TOP_H = 96
    private const val BASE_BOTTOM_H = 30

    fun launch(
        controller: AppController,
        stressSwitch: Int = 0,
        rapidSwitch: Int = 0,
        e2eReadingSlot: Int = 0,
        openDialog: String = "",
        fidelityShots: String = "",
        regionRect: String = ""
    ) {
        fidelityShotDir = fidelityShots
        rapidSwitches = rapidSwitch
        e2eChapterSlot = e2eReadingSlot
        shellRunning = true
        SwingUtilities.invokeLater {
            val f = JFrame("SuperMemo · Kotlin 迁移版")
            frame = f
            f.defaultCloseOperation = JFrame.DO_NOTHING_ON_CLOSE
            f.layout = BorderLayout()

            val onBrowse: () -> Unit = {
                FileDialogs.chooseCollection(f, controller.collectionPath?.let { File(it).parent })
                    ?.let { controller.openCollection(it) }
            }

            // ── 顶部：TopBar + ViewSwitcher ──
            val topPanel = ComposePanel().apply {
                setContent {
                    AppZoomScope(controller.appZoom.toFloat()) {
                    AppTheme(
                        mode = controller.settings.theme,
                        uiFont = controller.settings.uiFont,
                        fontScale = controller.settings.uiFontScale
                    ) {
                        Column(Modifier.background(AppTheme.colors.background)) {
                            TopBar(
                                controller = controller,
                                searchQuery = searchQuery,
                                onSearchQueryChange = { searchQuery = it },
                                onBrowse = onBrowse,
                                onOpenSettings = { controller.settingsVisible = true },
                                onOpenPalette = { controller.paletteVisible = true }
                            )
                            ViewSwitcher(controller)
                        }
                    }
                    }
                }
                preferredSize = Dimension(100, 96)
            }

            // ── 左：知识树 ──
            val leftPanel = ComposePanel().apply {
                setContent {
                    AppZoomScope(controller.appZoom.toFloat()) {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            // 必须自己涂背景：ComposePanel 默认是白的，
                        // 不涂的话深色主题下「浅字 + 白底」几乎看不清（实测）
                        androidx.compose.foundation.layout.Box(
                            Modifier.fillMaxSize()
                                .background(AppTheme.colors.background)
                        ) {
                            ContentsPanel(controller, Modifier.fillMaxSize())
                        }
                        }
                    }
                }
                preferredSize = Dimension(LEFT_W, 100)
                minimumSize = Dimension(180, 100)
            }

            // ── 右：属性 / 学习栏 ──
            val rightPanel = ComposePanel().apply {
                setContent {
                    AppZoomScope(controller.appZoom.toFloat()) {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            Column(
                                Modifier.fillMaxSize()
                                    .background(AppTheme.colors.background)
                            ) {
                                RightPanel(controller, RIGHT_W.dp, Modifier.weight(1f))
                                LearnBar(controller)
                            }
                        }
                    }
                }
                preferredSize = Dimension(RIGHT_W, 100)
                minimumSize = Dimension(260, 100)
            }

            // ── 底：状态栏 ──
            val bottomPanel = ComposePanel().apply {
                setContent {
                    AppZoomScope(controller.appZoom.toFloat()) {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            StatusBar(controller, Modifier.fillMaxSize())
                        }
                    }
                }
                preferredSize = Dimension(100, 30)
            }

            // ── 中：阅读区（JCEF 或 Compose，按后端切换）──
            // 裸 JFrame 不会自动带菜单栏（Compose 的 Window{MenuBar{}} 才有），
            // 这里补一个等效的 Swing 菜单 —— 否则「文件 → 导入 EPUB…」这类入口用户根本看不到。
            f.jMenuBar = AwtMenuBar.build(controller, f)

            val centerHost = JPanel(BorderLayout())
            shellTopPanel = topPanel
            shellBottomPanel = bottomPanel
            f.add(topPanel, BorderLayout.NORTH)
            f.add(leftPanel, BorderLayout.WEST)
            f.add(rightPanel, BorderLayout.EAST)
            f.add(bottomPanel, BorderLayout.SOUTH)
            f.add(centerHost, BorderLayout.CENTER)
            shellFrame = f

            // 中心区要跟着 controller.view 走（阅读/浏览器/统计/队列/计划）：
            // 之前只按 readerBackend 装，导致点视图标签时高亮变了、内容不变 ——
            // 用户看到的就是「这一排按钮失效」。
            shellLeftPanel = leftPanel
            shellRightPanel = rightPanel
            shellCenterHost = centerHost
            installCenterForView(controller, centerHost, f, leftPanel, rightPanel)

            // ── 弹层：独立 JDialog（重量级 JCEF 会盖住轻量 Compose 浮层）──
            overlayDialog = JDialog(f, "SuperMemo 对话框", false).apply {
                layout = BorderLayout()
                val cp = ComposePanel().apply {
                    setContent {
                        AppZoomScope(controller.appZoom.toFloat()) {
                            AppTheme(
                                mode = controller.settings.theme,
                                uiFont = controller.settings.uiFont,
                                fontScale = controller.settings.uiFontScale
                            ) {
                                AppOverlays(controller = controller, onBrowse = onBrowse)
                            }
                        }
                    }
                }
                add(cp, BorderLayout.CENTER)
                setSize(980, 720)
                setLocationRelativeTo(f)
                isVisible = false
                // 用户用窗口 X 关掉浮层时，必须把所有 *Visible 标志复位，
                // 否则 anyOverlayVisible() 恒为 true，下一个浮层再也弹不出来（实测踩过）。
                defaultCloseOperation = JDialog.HIDE_ON_CLOSE
                addWindowListener(object : WindowAdapter() {
                    override fun windowClosing(e: WindowEvent) {
                        runCatching { controller.dismissAllOverlays() }
                        isVisible = false
                    }
                })
            }
            startOverlayWatcher(controller)
            startViewWatcher(controller, f)
            startMenuZoomWatcher(controller, f)

            // ── 全局快捷键分发（先于 JCEF / Compose）──
            installShortcuts(controller, f)

            f.setSize(1280, 860)
            f.setLocationRelativeTo(null)
            f.isVisible = true
            // 原生装饰跟随主题：标题栏 + Swing 菜单栏
            runCatching {
                val dark = controller.isDarkTheme
                NativeTheme.applyDarkTitleBar(f, dark)
                f.jMenuBar?.let { NativeTheme.themeMenuBar(it, dark) }
            }

            f.addWindowListener(object : WindowAdapter() {
                override fun windowClosing(e: WindowEvent) {
                    shutdown(f)
                }
            })

            if (stressSwitch > 0) startSwitchStress(controller, stressSwitch)
            if (rapidSwitches > 0) startRapidStress(controller, rapidSwitches)
            if (e2eChapterSlot > 0) startReadingE2e(controller, e2eChapterSlot)
            if (fidelityShotDir.isNotBlank()) {
                val outDir = System.getProperty("sm19.fidelityOut") ?: "C:\\sm19probe\\shots_fidelity"
                startFidelityShots(controller, f, outDir)
            }
            // 诊断：启动后直接打开某个浮层，便于截图核验（notes / highlights）
            if (openDialog.isNotBlank()) {
                Thread {
                    Thread.sleep(6000)
                    SwingUtilities.invokeLater {
                        when (openDialog) {
                            "notes" -> controller.notesVisible = true
                            "highlights" -> controller.highlightsVisible = true
                            // 诊断：直接弹系统文件/目录对话框，用于核验「是不是原生对话框」
                            "epub-import" -> controller.pickAndImportEpub()
                            "open-collection" -> onBrowse()
                            // 诊断：直接进入区域框选模式（脚本化验证用）
                            "region" -> controller.startRegionExtract()
                            "region-drag" -> {
                                controller.startRegionExtract()
                                val p = regionRect.split(",").mapNotNull { it.trim().toIntOrNull() }
                                if (p.size == 4) {
                                    Thread {
                                        runCatching { Thread.sleep(1500) }
                                        SwingUtilities.invokeLater {
                                            runCatching { controller.debugRegionDrag(p[0], p[1], p[2], p[3]) }
                                        }
                                    }.apply { isDaemon = true }.start()
                                }
                            }
                            "fold" -> controller.toggleFoldMode()
                        }
                        println("[SHELL] 打开浮层: " + openDialog)
                    }
                }.apply { isDaemon = true }.start()
            }
        }
    }

    /**
     * 章节连续切换压测（诊断）。
     *
     * 每次切换都校验四件事：
     *   1. 目标槽位**真的加载完成**（`lastLoadedSlot` 到位）—— 防白屏
     *   2. 加载完成次数单调递增 —— 防「事件丢了但看起来正常」
     *   3. `CefBrowser` 实例身份不变 —— 防每次切换重建引擎
     *   4. `jcef_helper` 进程数稳定 —— 防泄漏
     */
    private fun startSwitchStress(controller: AppController, total: Int) {
        Thread {
            // 等 CEF 就绪
            var guard = 0
            while (readerSession == null && guard < 600) {
                Thread.sleep(200); guard++
            }
            val sess = readerSession
            if (sess == null) {
                println("[STRESS] 阅读会话未就绪，放弃")
                return@Thread
            }

            val slots = runCatching { collectSlots(controller) }.getOrDefault(emptyList())
            if (slots.isEmpty()) {
                println("[STRESS] 没找到可切换的元素")
                return@Thread
            }
            println("[STRESS] 开始：$total 次切换，候选槽位 ${slots.size} 个 = $slots")

            val browserId0 = sess.browserIdentity
            var ok = 0
            var timeout = 0
            var lost = 0
            val t0 = System.currentTimeMillis()

            for (i in 0 until total) {
                val slot = slots[i % slots.size]
                val before = sess.loadedCount

                SwingUtilities.invokeLater { runCatching { controller.selectSlot(slot, quiet = true) } }

                // 等这次加载完成（最多 6 秒）
                var waited = 0
                while (waited < 6000) {
                    if (sess.loadedCount > before && sess.lastLoadedSlot == slot) break
                    Thread.sleep(25); waited += 25
                }

                if (sess.loadedCount > before && sess.lastLoadedSlot == slot) {
                    ok++
                } else if (sess.loadedCount > before) {
                    lost++          // 完成了，但完成的是另一个槽位 → 内容错乱
                    println("[STRESS] #${i + 1} 内容错乱：要 $slot 实际 ${sess.lastLoadedSlot}")
                } else {
                    timeout++
                    println("[STRESS] #${i + 1} 超时：slot=$slot （可能白屏）")
                }

                if ((i + 1) % 25 == 0) {
                    val helpers = countHelpers()
                    println(
                        "[STRESS] #${i + 1}/$total ok=$ok timeout=$timeout mismatch=$lost " +
                            "browserSame=${sess.browserIdentity == browserId0} helpers=$helpers " +
                            "elapsed=${(System.currentTimeMillis() - t0)}ms"
                    )
                }
            }

            val dt = System.currentTimeMillis() - t0
            println(
                "[STRESS] 完成 $total 次：成功=$ok 超时=$timeout 错乱=$lost " +
                    "耗时=${dt}ms 平均=${dt / total}ms/次"
            )
            println("[STRESS] 浏览器实例未重建 = ${sess.browserIdentity == browserId0}")
            println("[STRESS] 加载完成总次数 = ${sess.loadedCount} ｜ 竞态丢弃 = ${sess.droppedCount}")
            println("[STRESS] jcef_helper 进程 = ${countHelpers()}（应恒定为 CEF 的固定几个）")
            println("[STRESS] RESULT=" + if (ok == total && lost == 0) "PASS" else "FAIL")
        }.apply { isDaemon = true; name = "switch-stress" }.start()
    }

    /**
     * 快速切换压测：**不等加载完成**，连续发起 N 次切换（间隔 30 ms），
     * 然后等稳定，检查最终显示的槽位是否等于**最后一次请求**的槽位。
     *
     * 这是竞态保护的核心验证：`ReaderSession.generation` 必须让旧页面
     * 的异步加载结果被丢弃，而不是覆盖新页面。
     */
    private fun startRapidStress(controller: AppController, total: Int) {
        Thread {
            var guard = 0
            while (readerSession == null && guard < 600) {
                Thread.sleep(200); guard++
            }
            val sess = readerSession ?: run {
                println("[RAPID] 阅读会话未就绪"); return@Thread
            }
            val slots = runCatching { collectSlots(controller) }.getOrDefault(emptyList())
            if (slots.isEmpty()) { println("[RAPID] 无候选槽位"); return@Thread }

            println("[RAPID] 开始：连续 ${total} 次快速切换（不等加载），候选 ${slots.size} 个")

            var lastRequested = -1
            for (i in 0 until total) {
                val slot = slots[i % slots.size]
                lastRequested = slot
                SwingUtilities.invokeLater { runCatching { controller.selectSlot(slot, quiet = true) } }
                Thread.sleep(30)          // 远小于加载耗时 → 必然产生竞态
            }

            // 等稳定（最多 8 秒）
            var waited = 0
            var prev = -1L
            var stableFor = 0
            while (waited < 8000) {
                Thread.sleep(100); waited += 100
                if (sess.loadedCount == prev) stableFor += 100 else stableFor = 0
                prev = sess.loadedCount
                if (stableFor >= 1200 && waited > 2000) break
            }

            val finalSlot = sess.lastLoadedSlot
            println("[RAPID] 最后一次请求 = $lastRequested")
            println("[RAPID] 最终实际显示 = $finalSlot")
            println("[RAPID] 加载完成次数 = ${sess.loadedCount}（< $total 说明旧加载被正确丢弃）")
            println("[RAPID] 竞态丢弃次数 = ${sess.droppedCount}")
            println("[RAPID] RESULT=" + if (finalSlot == lastRequested) "PASS" else "FAIL(旧页面覆盖了新页面)")
        }.apply { isDaemon = true; name = "rapid-stress" }.start()
    }

    /** 增量阅读闭环端到端驱动 */
    private fun startReadingE2e(controller: AppController, chapterSlot: Int) {
        Thread {
            var guard = 0
            while (readerSession == null && guard < 600) { Thread.sleep(200); guard++ }
            val sess = readerSession
            val be = readerBackendRef
            if (sess == null || be == null) {
                println("[E2E] 阅读会话未就绪")
                return@Thread
            }
            Thread.sleep(2500)   // 等首屏稳定
            val ok = runCatching { ReadingE2e(controller, be, sess).run(chapterSlot) }
                .getOrElse { e ->
                    println("[E2E] 异常: " + e.javaClass.simpleName + ": " + e.message)
                    e.printStackTrace()
                    false
                }
            println("[E2E] 完成 ok=" + ok)
        }.apply { isDaemon = true; name = "reading-e2e" }.start()
    }

    /**
     * 还原度批量截图：把目录下（递归）的 xhtml/html 依次加载进阅读区，
     * 每张等渲染稳定后用 `java.awt.Robot` 截当前窗口，存到 `outDir`。
     *
     * 诊断用，不参与产品功能。
     */
    private fun startFidelityShots(controller: AppController, f: JFrame, outDir: String) {
        Thread {
            var guard = 0
            while (readerSession == null && guard < 600) { Thread.sleep(200); guard++ }
            val sess = readerSession ?: run {
                println("[FIDELITY] 阅读会话未就绪"); return@Thread
            }
            Thread.sleep(3000)

            val pages = walkPages(File(fidelityShotDir))
            val root = File(outDir)
            root.mkdirs()
            println("[FIDELITY] 找到 " + pages.size + " 个页面")

            val robot = runCatching { java.awt.Robot() }.getOrNull()
            if (robot == null) { println("[FIDELITY] Robot 不可用"); return@Thread }

            var i = 0
            for (p in pages) {
                i++
                val name = p.nameWithoutExtension.replace(Regex("[^A-Za-z0-9_-]"), "_")
                // 不同书的章节页同名（都是 pages/ch1.xhtml），必须带源 ID 才不互相覆盖
                val parent = p.parentFile?.parentFile?.name
                    ?.replace(Regex("[^A-Za-z0-9_-]"), "_") ?: "x"
                println("[FIDELITY] (" + i + "/" + pages.size + ") " + p.name)
                sess.loadExternal("file:///" + p.absolutePath.replace('\\', '/'))
                Thread.sleep(2600)   // 等渲染 + 图片/字体
                SwingUtilities.invokeLater {
                    runCatching {
                        val loc = f.locationOnScreen
                        val rect = java.awt.Rectangle(
                            loc.x + 276 + 2, loc.y + 96 + 2,
                            (f.width - 276 - 340 - 6).coerceAtLeast(200),
                            (f.height - 96 - 34 - 6).coerceAtLeast(200)
                        )
                        val img = robot.createScreenCapture(rect)
                        javax.imageio.ImageIO.write(
                            img, "png", File(root, "$parent" + "__" + name + ".png")
                        )
                    }.onFailure { e -> println("[FIDELITY] 截图失败: " + e.message) }
                }
                Thread.sleep(700)
            }
            println("[FIDELITY] 完成，输出目录: " + root.absolutePath)
        }.apply { isDaemon = true; name = "fidelity-shot" }.start()
    }

    private fun walkPages(dir: File): List<File> {
        val out = ArrayList<File>()
        fun walk(d: File) {
            val kids = d.listFiles() ?: return
            for (k in kids) {
                if (k.isDirectory) walk(k)
                else if (k.name.endsWith(".xhtml", true) || k.name.endsWith(".html", true)) out.add(k)
            }
        }
        walk(dir)
        out.sortBy { it.absolutePath }
        return out
    }

    private fun collectSlots(controller: AppController): List<Int> {
        val out = LinkedHashSet<Int>()
        val root = controller.rootSlot
        if (root <= 0) return emptyList()
        val stack = ArrayDeque<Int>()
        stack.add(root)
        var guard = 0
        while (stack.isNotEmpty() && guard < 5000) {
            guard++
            val s = stack.removeFirst()
            if (!out.add(s)) continue
            runCatching { controller.childrenOf(s) }.getOrDefault(emptyList())
                .filter { it > 0 }.forEach { stack.add(it) }
        }
        // 只保留**有正文**的槽位：没有正文的元素（如根节点、纯容器）
        // switchTo 会正确地拒绝加载，压测里混进来会被误判成「内容错乱」。
        return out.filter { slot ->
            runCatching { controller.bodyHtmlOf(slot).isNotBlank() }.getOrDefault(false)
        }
    }

    private fun countHelpers(): Int = runCatching {
        ProcessHandle.allProcesses()
            .filter { it.info().command().orElse("").contains("jcef_helper", ignoreCase = true) }
            .count().toInt()
    }.getOrDefault(-1)

    /** 应用级快捷键的统一处理（AWT 分发器 与 页内桥 共用同一套语义） */
    private fun dispatchShortcut(controller: AppController, f: JFrame, key: String) {
        println("[SHORTCUT] " + key)
        when (key) {
            "highlight" -> controller.highlightSelection()
            "extract" -> controller.extractSelection()
            "cloze" -> controller.clozeSelection()
            "nextRepetition" -> controller.nextRepetition()
            "palette" -> controller.paletteVisible = true
            "backToOrigin" -> controller.jumpToSourceOrigin()
            "zoomIn" -> controller.zoomIn()
            "zoomOut" -> controller.zoomOut()
            "zoomReset" -> controller.resetAppZoom()
            "prevChapter" -> controller.prevChapter()
            "nextChapter" -> controller.nextChapter()
            "toggleBackend" -> {
                val next = if (controller.readerBackend == ReaderBackendChoice.CHROMIUM)
                    ReaderBackendChoice.COMPOSE else ReaderBackendChoice.CHROMIUM
                controller.applyReaderBackend(next)
                findCenterHost(f)?.let { host -> installCenter(controller, host, f) }
            }
        }
    }

    /** 中部区域：按后端类型装入 JCEF 或 Compose 阅读区 */
    // ── 视图驱动的中心区 ────────────────────────────────────────
    @Volatile private var shellLeftPanel: javax.swing.JComponent? = null
    @Volatile private var shellRightPanel: javax.swing.JComponent? = null
    @Volatile private var shellCenterHost: JPanel? = null
    @Volatile private var lastInstalledView: String? = null
    @Volatile private var shellViewRunning = false

    /**
     * 按 `controller.view` 装配中心区。
     *
     * · READER          → 阅读区（JCEF 或 Compose）
     * · BROWSER/QUEUE/PLAN/STATS → 对应的 Compose 面板
     *
     * 非阅读视图时把左右栏藏起来（与 MainScreen 的布局一致：
     * 那些视图是整块占满的，不带知识树和属性面板）。
     */
    private fun installCenterForView(
        controller: AppController, host: JPanel, f: JFrame,
        left: javax.swing.JComponent, right: javax.swing.JComponent
    ) {
        val isReader = controller.view == MainView.READER
        left.isVisible = isReader
        right.isVisible = isReader
        if (isReader) {
            installCenter(controller, host, f)
        } else {
            installComposeView(controller, host, f)
        }
        lastInstalledView = controller.view.name
        f.revalidate()
        f.repaint()
    }

    /** 装一个整块的 Compose 视图（浏览器/队列/计划/统计） */
    private fun installComposeView(controller: AppController, host: JPanel, f: JFrame) {
        // 阅读会话停掉，但**不要动 CEF 内核** —— 切回阅读时直接复用
        readerSession?.let { runCatching { it.shutdown() } }
        readerSession = null
        controller.onHighlightsChanged = null

        host.removeAll()
        val cp = ComposePanel().apply {
            setContent {
                AppTheme(
                    mode = controller.settings.theme,
                    uiFont = controller.settings.uiFont,
                    fontScale = controller.settings.uiFontScale
                ) {
                    when (controller.view) {
                        MainView.BROWSER -> BrowserScreen(
                            controller = controller,
                            onOpenElement = { slot ->
                                controller.selectSlot(slot)
                                controller.view = MainView.READER
                            },
                            modifier = Modifier.fillMaxSize(),
                            onClose = { controller.view = MainView.READER }
                        )
                        MainView.QUEUE -> QueuePanel(
                            manager = controller.priorityManager,
                            modifier = Modifier.fillMaxSize(),
                            refreshKey = controller.statsRefresh,
                            onOpenPriority = { controller.priorityManager?.let { } },
                            onOpenSpread = { controller.spreadVisible = true }
                        )
                        MainView.PLAN -> SimplePlanView(controller)
                        MainView.STATS -> StatsScreen(
                            stats = controller.statsStore,
                            modifier = Modifier.fillMaxSize(),
                            selectedSlot = controller.currentSlot.takeIf { it > 0 },
                            refreshKey = controller.statsRefresh,
                            onRequestPostpone = { controller.postponeVisible = true }
                        )
                        else -> Box(Modifier.fillMaxSize())
                    }
                }
            }
        }
        host.add(cp, BorderLayout.CENTER)
        host.revalidate()
        host.repaint()
        println("[SHELL] 中心区切到视图 " + controller.view)
    }

    /** 轮询 controller.view，变了就重装中心区 */
    private fun startViewWatcher(controller: AppController, f: JFrame) {
        if (shellViewRunning) return
        shellViewRunning = true
        Thread {
            while (shellViewRunning) {
                runCatching { Thread.sleep(180) }
                val host = shellCenterHost ?: continue
                val left = shellLeftPanel ?: continue
                val right = shellRightPanel ?: continue
                val cur = runCatching { controller.view.name }.getOrNull() ?: continue
                if (cur != lastInstalledView) {
                    SwingUtilities.invokeLater {
                        runCatching { installCenterForView(controller, host, f, left, right) }
                            .onFailure { println("[SHELL] 切换视图失败: " + it) }
                    }
                    runCatching { Thread.sleep(260) }   // 等这次装完再继续
                }
            }
        }.apply { isDaemon = true; name = "shell-view-watcher" }.start()
    }

    private fun installCenter(controller: AppController, host: JPanel, f: JFrame) {
        // 切换前先把旧的阅读会话与监听拆干净，避免两份同时活着
        // （否则切到 Compose 后 JCEF 的加载事件还会往状态栏写）
        readerSession?.let { runCatching { it.shutdown() } }
        readerSession = null
        controller.onHighlightsChanged = null

        host.removeAll()
        when (controller.readerBackend) {
            ReaderBackendChoice.CHROMIUM -> {
                // 若内核还活着并且拿到了组件，**直接复用**（同一个 CefBrowser），
                // 不重建 —— 后端切换不该重走初始化。
                val existing = readerBackendRef
                val existingComp = existing?.hostComponent
                if (existing != null && existingComp != null) {
                    println("[SHELL] 复用已有 CEF 内核与浏览器")
                    host.add(existingComp, BorderLayout.CENTER)
                    host.revalidate()
                    host.repaint()
                    val sess = ReaderSession(controller, existing, f)
                    readerSession = sess
                    sess.start()
                    return
                }

                val backend = JcefReaderBackend()
                backend.onSelection = { sel -> controller.onBrowserSelection(sel) }
                backend.onStatus = { ev -> SwingUtilities.invokeLater { applyReaderStatus(controller, f, ev) } }
                // 页内快捷键（阅读区有焦点时 AWT 收不到按键，必须走这条）
                backend.onShortcut = { key ->
                    SwingUtilities.invokeLater { dispatchShortcut(controller, f, key) }
                }
                readerBackendRef = backend

                // 先放一个占位，CEF 在后台初始化
                val placeholder = ComposePanel().apply {
                    setContent {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            ReaderPlaceholder(controller)
                        }
                    }
                }
                host.add(placeholder, BorderLayout.CENTER)
                host.revalidate()

                Thread {
                    val ok = backend.initialize()
                    SwingUtilities.invokeLater {
                        if (!ok) return@invokeLater
                        val comp = backend.hostComponent ?: return@invokeLater
                        host.removeAll()
                        host.add(comp, BorderLayout.CENTER)
                        host.revalidate()
                        host.repaint()
                        val sess = ReaderSession(controller, backend, f)
                        readerSession = sess
                        sess.start()
                    }
                }.apply { isDaemon = true; name = "cef-init" }.start()
            }

            ReaderBackendChoice.COMPOSE -> {
                // **刻意不 dispose CEF**：切到 Compose 只是把 JCEF 组件从容器里摘掉，
                // 内核保持存活 —— 切回来立刻可用，也不用重新走 310MB 的检查。
                // 真正释放只发生在应用退出（shutdown）。
                val cp = ComposePanel().apply {
                    setContent {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            ComposeReaderRegion(controller)
                        }
                    }
                }
                host.add(cp, BorderLayout.CENTER)
                host.revalidate()
            }
        }
    }

    /** 浏览器状态 → 状态栏 + 窗口标题（只反映真实状态） */
    private fun applyReaderStatus(controller: AppController, f: JFrame, ev: ReaderStatusEvent) {
        val text = when (ev.status) {
            ReaderStatus.IDLE -> "内核未启动"
            ReaderStatus.INITIALIZING -> ev.message.ifBlank { "正在初始化内核" }
            ReaderStatus.READY -> "内核就绪 · 等待文档"
            ReaderStatus.LOADING -> "正在加载${if (ev.message.isBlank()) "" else "：" + ev.message}"
            ReaderStatus.LOADED -> "已加载${if (ev.detail.isBlank()) "" else "（" + ev.detail + "）"}"
            ReaderStatus.FAILED -> "内核/加载失败：" + ev.message + (if (ev.detail.isBlank()) "" else " · " + ev.detail)
            ReaderStatus.DISPOSED -> "内核已释放"
        }
        controller.readerStatusText = text
        if (ev.status == ReaderStatus.LOADED) {
            // 页面真正加载完 → 应用高亮、恢复阅读点
            readerSession?.onPageLoaded()
        }
        if (ev.status == ReaderStatus.FAILED) controller.readerStatusFailed = true
        if (ev.status == ReaderStatus.LOADED || ev.status == ReaderStatus.READY) {
            controller.readerStatusFailed = false
        }
        f.title = "SuperMemo · Kotlin 迁移版 —— $text"
    }

    /** 弹层可见性 → JDialog 显示/隐藏 */
    private fun startOverlayWatcher(controller: AppController) {
        val t = Thread {
            var last = false
            // 注意：不能用 frame.isDisplayable 作循环条件 ——
            // 这里是在 setVisible(true) **之前**启动的，那时 isDisplayable 还是 false，
            // 线程会立刻退出，导致浮层永远不弹（实测踩过）。
            while (shellRunning) {
                Thread.sleep(120)
                val any = runCatching { controller.anyOverlayVisible() }.getOrDefault(false)
                if (any != last) {
                    last = any
                    println("[SHELL] 浮层可见性 -> $any")
                    SwingUtilities.invokeLater {
                        overlayDialog?.let { d ->
                            if (any) {
                                if (!d.isVisible) {
                                    // ⚠ 每次显示都**重新居中**：
                                    //   对话框是在主窗口完成布局之前 setLocationRelativeTo 的，
                                    //   之后主窗口被移动/改尺寸，弹层就停在旧位置（实测偏移 530x250px）。
                                    d.setLocationRelativeTo(shellFrame)
                                    d.setVisible(true)
                                    d.toFront()
                                    d.requestFocus()
                                }
                            } else {
                                d.isVisible = false
                                // 关掉弹层后把焦点还给主窗口
                                shellFrame?.toFront()
                                shellFrame?.requestFocus()
                            }
                        }
                    }
                }
            }
        }
        t.isDaemon = true
        t.name = "overlay-watch"
        t.start()
    }

    // ── Swing 菜单栏跟随整体缩放 ────────────────────────────────
    //
    // Compose 部分靠覆盖 LocalDensity 缩放；Swing 的 JMenuBar 不受影响，
    // 所以这里按同样的倍率重设字号，保证整窗一致。
    @Volatile private var lastMenuZoom = 1.0
    @Volatile private var lastMenuDark: Boolean? = null

    private fun startMenuZoomWatcher(controller: AppController, f: JFrame) {
        val t = Thread {
            while (shellRunning) {
                Thread.sleep(240)
                // 主题变化 → 原生标题栏 + 菜单栏配色
                val dark = runCatching { controller.isDarkTheme }.getOrDefault(false)
                if (dark != lastMenuDark) {
                    lastMenuDark = dark
                    SwingUtilities.invokeLater {
                        runCatching {
                            shellFrame?.let { NativeTheme.applyDarkTitleBar(it, dark) }
                            overlayDialog?.let { NativeTheme.applyDarkTitleBar(it, dark) }
                            shellFrame?.jMenuBar?.let { NativeTheme.themeMenuBar(it, dark) }
                        }
                    }
                }

                val z = runCatching { controller.appZoom }.getOrDefault(1.0)
                if (kotlin.math.abs(z - lastMenuZoom) > 1e-3) {
                    lastMenuZoom = z
                    SwingUtilities.invokeLater {
                        runCatching {
                            f.jMenuBar?.let { bar -> rescaleMenuBar(bar, z) }
                            rescalePanels(z)
                        }
                    }
                }
            }
        }
        t.isDaemon = true
        t.name = "menu-zoom-watch"
        t.start()
    }

    /**
     * 整体缩放时，同步调整 AWT 面板的**外部尺寸**。
     *
     * 顶栏/底栏高度写死在 preferredSize 里，不跟 Compose 的 density 缩放走，
     * 放大会把第二排裁掉；左/右栏宽度同理，不跟着长会让树挤成一列。
     */
    private fun rescalePanels(zoom: Double) {
        val z = zoom.coerceIn(0.5, 2.0)
        (shellTopPanel as? javax.swing.JComponent)?.preferredSize =
            java.awt.Dimension(100, (BASE_TOP_H * z).toInt())
        (shellBottomPanel as? javax.swing.JComponent)?.preferredSize =
            java.awt.Dimension(100, (BASE_BOTTOM_H * z).toInt())
        (shellLeftPanel as? javax.swing.JComponent)?.preferredSize =
            java.awt.Dimension((LEFT_W * z).toInt(), 100)
        (shellRightPanel as? javax.swing.JComponent)?.preferredSize =
            java.awt.Dimension((RIGHT_W * z).toInt(), 100)
        shellFrame?.revalidate()
        shellFrame?.repaint()
    }

    /** 按倍率重设菜单栏及所有菜单项的字号 */
    private fun rescaleMenuBar(bar: javax.swing.JMenuBar, zoom: Double) {
        val base = UIManager.getFont("Menu.font")?.size2D ?: 12f
        val size = (base * zoom).toFloat().coerceIn(8f, 28f)
        val font = (UIManager.getFont("Menu.font")
            ?: java.awt.Font("Segoe UI", java.awt.Font.PLAIN, 12)).deriveFont(size)
        bar.font = font
        for (i in 0 until bar.menuCount) {
            val m = bar.getMenu(i) ?: continue
            m.font = font
            rescaleMenuItems(m, font)
        }
    }

    private fun rescaleMenuItems(menu: javax.swing.JMenu, font: java.awt.Font) {
        for (i in 0 until menu.itemCount) {
            val mi = menu.getItem(i) ?: continue
            mi.font = font
            if (mi is javax.swing.JMenu) rescaleMenuItems(mi, font)
        }
    }

    /**
     * 全局快捷键：挂在 `KeyboardFocusManager` 上，**在事件到达 JCEF/Compose 之前**拦截。
     * 只处理应用级组合键，其余原样放行，保证阅读区里的 Ctrl+C 等仍然有效。
     */
    private fun installShortcuts(controller: AppController, f: JFrame) {
        java.awt.KeyboardFocusManager.getCurrentKeyboardFocusManager()
            .addKeyEventDispatcher { e ->
                if (e.id != KeyEvent.KEY_PRESSED) return@addKeyEventDispatcher false
                val ctrl = e.isControlDown
                val shift = e.isShiftDown
                // 诊断：Ctrl 或 Ctrl+Shift 组合都打一行，便于确认按键有没有到达分发器
                if (ctrl && (shift || e.keyCode == KeyEvent.VK_L)) {
                    println("[KEY] ctrl=$ctrl shift=$shift code=${e.keyCode} src=${e.source?.javaClass?.simpleName}")
                }
                val handled = when {
                    ctrl && !shift && e.keyCode == KeyEvent.VK_K -> { controller.paletteVisible = true; true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_COMMA -> { controller.settingsVisible = true; true }
                    // ── 阅读/学习快捷键（与原文语义对齐）──
                    // 章节导航：Ctrl+PageUp / Ctrl+PageDown
                    ctrl && !shift && e.keyCode == KeyEvent.VK_PAGE_UP -> { controller.prevChapter(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_PAGE_DOWN -> { controller.nextChapter(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_H -> { controller.highlightSelection(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_E -> { controller.extractSelection(); true }
                    // Ctrl+Shift+O：跳回摘录的原文位置
                    ctrl && shift && e.keyCode == KeyEvent.VK_O -> { controller.jumpToSourceOrigin(); true }
                    ctrl && shift && e.keyCode == KeyEvent.VK_C -> { controller.clozeSelection(); true }
                    // Next repetition：Ctrl+Enter（学习队列推进）
                    ctrl && !shift && e.keyCode == KeyEvent.VK_ENTER -> { controller.nextRepetition(); true }
                    // 导入 EPUB：菜单加速键在 Compose 面板有焦点时收不到，这里兜一层
                    ctrl && shift && e.keyCode == KeyEvent.VK_E -> { controller.pickAndImportEpub(); true }
                    // 页面缩放：Ctrl+= / Ctrl+- / Ctrl+0（与浏览器一致）
                    ctrl && !shift && e.keyCode == KeyEvent.VK_EQUALS -> { controller.zoomIn(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_PLUS -> { controller.zoomIn(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_ADD -> { controller.zoomIn(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_MINUS -> { controller.zoomOut(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_SUBTRACT -> { controller.zoomOut(); true }
                    ctrl && !shift && e.keyCode == KeyEvent.VK_0 -> { controller.resetAppZoom(); true }
                    ctrl && shift && e.keyCode == KeyEvent.VK_L -> {
                        controller.applyReaderBackend(
                            if (controller.readerBackend == ReaderBackendChoice.CHROMIUM)
                                ReaderBackendChoice.COMPOSE
                            else ReaderBackendChoice.CHROMIUM
                        )
                        frame?.let { fr ->
                            val host = findCenterHost(fr) ?: return@addKeyEventDispatcher false
                            installCenter(controller, host, fr)
                        }
                        true
                    }
                    else -> false
                }
                handled
            }
    }

    private fun findCenterHost(f: JFrame): JPanel? {
        var found: JPanel? = null
        fun walk(c: java.awt.Container) {
            for (child in c.components) {
                if (child is JPanel && child.layout is BorderLayout &&
                    child.components.any { it is ComposePanel || it.javaClass.name.contains("Cef") }
                ) { found = child }
                if (child is java.awt.Container) walk(child)
            }
        }
        walk(f)
        return found
    }

    fun shutdown(f: JFrame? = null) {
        shellRunning = false
        val target = f ?: frame
        readerSession?.let { runCatching { it.shutdown() } }
        readerSession = null
        readerBackendRef?.let { runCatching { it.dispose() } }
        readerBackendRef = null
        overlayDialog?.let { runCatching { it.dispose() } }
        overlayDialog = null
        frame = null
        target?.let { runCatching { it.dispose() } }
        // JCEF 需要显式 dispose CefApp，否则 jcef_helper 会残留
        runCatching { org.cef.CefApp.getInstance().dispose() }
    }
}

/**
 * 把当前元素的 HTML 写进临时文件交给 JCEF。
 * **复用同一个 CefBrowser**：切章节只是再次 load，不重建浏览器。
 */
/** CEF 初始化期间的占位（显示真实的初始化状态） */
@Composable
private fun ReaderPlaceholder(controller: AppController) {
    val colors = AppTheme.colors
    Column(
        Modifier.fillMaxSize().background(colors.surface),
        horizontalAlignment = androidx.compose.ui.Alignment.CenterHorizontally,
        verticalArrangement = androidx.compose.foundation.layout.Arrangement.Center
    ) {
        androidx.compose.material.Text(
            text = controller.readerStatusText,
            color = if (controller.readerStatusFailed) colors.danger else colors.textPrimary,
            fontSize = androidx.compose.ui.unit.TextUnit(13f, androidx.compose.ui.unit.TextUnitType.Sp)
        )
        androidx.compose.material.Text(
            text = "首次使用需要准备 Chromium 运行时（约 310 MB）",
            color = colors.textSecondary,
            fontSize = androidx.compose.ui.unit.TextUnit(11f, androidx.compose.ui.unit.TextUnitType.Sp)
        )
    }
}

/** Compose 后端的阅读区（保留原能力，作为降级路径） */
@Composable
private fun ComposeReaderRegion(controller: AppController) {
    // 原文 Topic 的正文只是引用标记；Compose 读者看到的是标记 → 一片空白。
    // 这里把标记解析成真正的原文页 HTML 再交给阅读器，
    // 与 JCEF 后端显示同一份文本（偏移口径也因此一致）。
    val displayHtml = remember(controller.bodyHtml, controller.collectionPath) {
        val root = controller.collectionPath
        if (root != null) {
            com.supermemo.reader.SourceResolver.htmlOf(java.io.File(root), controller.bodyHtml)
                ?: controller.bodyHtml
        } else {
            controller.bodyHtml
        }
    }

    androidx.compose.foundation.layout.Box(Modifier.fillMaxSize()) {
        ReaderHost(
            html = displayHtml,
            modifier = Modifier.fillMaxSize(),
            callbacks = rememberReaderCallbacks(controller),
            slot = controller.currentSlot,
            collectionRoot = controller.collectionPath,
            writer = controller.writer,
            title = controller.element?.title.orEmpty(),
            subtitle = controller.collectionName,
            backend = ReaderBackendChoice.COMPOSE
        )
        // Compose 后端没有重量级组件遮挡，选区工具条可以直接浮在场景里
        SelectionToolbar(
            controller = controller,
            modifier = Modifier
                .align(androidx.compose.ui.Alignment.BottomCenter)
                .padding(bottom = 12.dp)
        )
    }
}

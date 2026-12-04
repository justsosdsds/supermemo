package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.awt.ComposePanel
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.supermemo.reader.jcef.JcefReaderBackend
import com.supermemo.reader.jcef.ReaderStatus
import com.supermemo.reader.jcef.ReaderStatusEvent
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

    fun launch(controller: AppController) {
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
                preferredSize = Dimension(100, 96)
            }

            // ── 左：知识树 ──
            val leftPanel = ComposePanel().apply {
                setContent {
                    AppTheme(
                        mode = controller.settings.theme,
                        uiFont = controller.settings.uiFont,
                        fontScale = controller.settings.uiFontScale
                    ) {
                        ContentsPanel(controller, Modifier.fillMaxSize())
                    }
                }
                preferredSize = Dimension(LEFT_W, 100)
                minimumSize = Dimension(180, 100)
            }

            // ── 右：属性 / 学习栏 ──
            val rightPanel = ComposePanel().apply {
                setContent {
                    AppTheme(
                        mode = controller.settings.theme,
                        uiFont = controller.settings.uiFont,
                        fontScale = controller.settings.uiFontScale
                    ) {
                        Column(Modifier.fillMaxSize()) {
                            RightPanel(controller, RIGHT_W.dp, Modifier.weight(1f))
                            LearnBar(controller)
                        }
                    }
                }
                preferredSize = Dimension(RIGHT_W, 100)
                minimumSize = Dimension(260, 100)
            }

            // ── 底：状态栏 ──
            val bottomPanel = ComposePanel().apply {
                setContent {
                    AppTheme(
                        mode = controller.settings.theme,
                        uiFont = controller.settings.uiFont,
                        fontScale = controller.settings.uiFontScale
                    ) {
                        StatusBar(controller, Modifier.fillMaxSize())
                    }
                }
                preferredSize = Dimension(100, 30)
            }

            // ── 中：阅读区（JCEF 或 Compose，按后端切换）──
            val centerHost = JPanel(BorderLayout())
            f.add(topPanel, BorderLayout.NORTH)
            f.add(leftPanel, BorderLayout.WEST)
            f.add(rightPanel, BorderLayout.EAST)
            f.add(bottomPanel, BorderLayout.SOUTH)
            f.add(centerHost, BorderLayout.CENTER)

            installCenter(controller, centerHost, f)

            // ── 弹层：独立 JDialog（重量级 JCEF 会盖住轻量 Compose 浮层）──
            overlayDialog = JDialog(f, "SuperMemo 对话框", false).apply {
                layout = BorderLayout()
                val cp = ComposePanel().apply {
                    setContent {
                        AppTheme(
                            mode = controller.settings.theme,
                            uiFont = controller.settings.uiFont,
                            fontScale = controller.settings.uiFontScale
                        ) {
                            AppOverlays(controller = controller, onBrowse = onBrowse)
                        }
                    }
                }
                add(cp, BorderLayout.CENTER)
                setSize(980, 720)
                setLocationRelativeTo(f)
                isVisible = false
            }
            startOverlayWatcher(controller)

            // ── 全局快捷键分发（先于 JCEF / Compose）──
            installShortcuts(controller, f)

            f.setSize(1280, 860)
            f.setLocationRelativeTo(null)
            f.isVisible = true

            f.addWindowListener(object : WindowAdapter() {
                override fun windowClosing(e: WindowEvent) {
                    shutdown(f)
                }
            })
        }
    }

    /** 中部区域：按后端类型装入 JCEF 或 Compose 阅读区 */
    private fun installCenter(controller: AppController, host: JPanel, f: JFrame) {
        host.removeAll()
        when (controller.readerBackend) {
            ReaderBackendChoice.CHROMIUM -> {
                val backend = JcefReaderBackend()
                backend.onSelection = { sel -> controller.onBrowserSelection(sel) }
                backend.onStatus = { ev -> SwingUtilities.invokeLater { applyReaderStatus(controller, f, ev) } }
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
                readerBackendRef?.let { runCatching { it.dispose() } }
                readerBackendRef = null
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
            while (frame != null && frame!!.isDisplayable) {
                Thread.sleep(120)
                val any = runCatching { controller.anyOverlayVisible() }.getOrDefault(false)
                if (any != last) {
                    last = any
                    SwingUtilities.invokeLater {
                        overlayDialog?.let { d ->
                            if (any) {
                                controller.overlayWidthHint?.let { w ->
                                    if (w > 800) d.setSize(w, d.height) 
                                }
                                if (!d.isVisible) d.setVisible(true)
                            } else {
                                d.isVisible = false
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
                val handled = when {
                    ctrl && e.keyCode == KeyEvent.VK_K -> { controller.paletteVisible = true; true }
                    ctrl && e.keyCode == KeyEvent.VK_COMMA -> { controller.settingsVisible = true; true }
                    // ── 阅读/学习快捷键（与原文语义对齐）──
                    ctrl && e.keyCode == KeyEvent.VK_H -> { controller.highlightSelection(); true }
                    ctrl && e.keyCode == KeyEvent.VK_E -> { controller.extractSelection(); true }
                    ctrl && shift && e.keyCode == KeyEvent.VK_C -> { controller.clozeSelection(); true }
                    // Next repetition：Ctrl+Enter（学习队列推进）
                    ctrl && e.keyCode == KeyEvent.VK_ENTER -> { controller.nextRepetition(); true }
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
    ReaderHost(
        html = controller.bodyHtml,
        modifier = Modifier.fillMaxSize(),
        callbacks = rememberReaderCallbacks(controller),
        slot = controller.currentSlot,
        collectionRoot = controller.collectionPath,
        writer = controller.writer,
        title = controller.element?.title.orEmpty(),
        subtitle = controller.collectionName,
        backend = ReaderBackendChoice.COMPOSE
    )
}

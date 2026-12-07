package com.supermemo.reader.jcef

import com.supermemo.core.DomSelection
import com.supermemo.core.HighlightMark
import com.supermemo.core.ReaderBackend
import com.supermemo.core.ReaderBackendKind
import com.supermemo.core.ReaderCapabilities
import com.supermemo.core.SelectionOffsets
import me.friwi.jcefmaven.CefAppBuilder
import me.friwi.jcefmaven.MavenCefAppHandlerAdapter
import org.cef.CefApp
import org.cef.CefApp.CefAppState
import org.cef.CefClient
import org.cef.browser.CefBrowser
import org.cef.browser.CefFrame
import org.cef.browser.CefMessageRouter
import org.cef.callback.CefQueryCallback
import org.cef.handler.CefDisplayHandlerAdapter
import org.cef.handler.CefFocusHandlerAdapter
import org.cef.handler.CefLoadHandler
import org.cef.handler.CefResourceRequestHandlerAdapter
import org.cef.handler.CefLifeSpanHandlerAdapter
import org.cef.handler.CefLoadHandlerAdapter
import org.cef.handler.CefMessageRouterHandlerAdapter
import org.cef.handler.CefRequestHandlerAdapter
import org.cef.misc.BoolRef
import org.cef.network.CefRequest
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import javax.swing.SwingUtilities

/**
 * 阅读器的真实生命周期状态。**状态栏只能根据这个显示**，
 * 不能因为「用户选了 Chromium 后端」就说「高保真就绪」。
 */
enum class ReaderStatus {
    IDLE,           // 还没开始
    INITIALIZING,   // 正在初始化内核（可能在下 natives）
    READY,          // 内核就绪，还没有文档
    LOADING,        // 正在加载文档
    LOADED,         // 文档已加载完成
    FAILED,         // 失败（带原因）
    DISPOSED        // 已释放
}

data class ReaderStatusEvent(
    val status: ReaderStatus,
    val message: String = "",
    val detail: String = ""
)

/**
 * Chromium 阅读后端（JCEF）。
 *
 * ── 配置口径（2026-12-04 实测，详见 hybrid 探针报告）──────────────────
 *   1. `windowless_rendering_enabled = false` —— **必须显式设置**。
 *      jcefmaven 默认 true(OSR)；与 windowed 浏览器不匹配时页面能渲染却收不到输入。
 *   2. `createBrowser(url, osr=false, transparent=false)` —— 第 2 参是 osr。
 *   3. 焦点处理（CefFocusHandlerAdapter + setFocus）不能省。
 *   4. 不加自定义 Chromium flag。
 *
 * ── 安全（EPUB / HTML 视为不可信输入）──────────────────────────────
 *   · 只允许 `file:` 与 `about:` 导航，其它一律**在 onBeforeBrowse 里取消**
 *   · 禁止弹出新窗口（onBeforePopup 返回 true）
 *   · JS 桥只接受一条消息形状（选区 JSON），长度上限 64 KB，解析失败即丢弃
 *   · 页面无法通过桥触发任何本地能力（桥里没有文件/网络/命令接口）
 *
 * ── 线程 ──────────────────────────────────────────────────────────
 *   · `initialize()` 阻塞，**必须在后台线程调用**
 *   · `load()` / `evaluate*` 可以任意线程调（CFE 内部投递）
 *   · 状态回调经 [onStatus] 投递，调用方自行切到 UI 线程
 */
class JcefReaderBackend(
    private val installDir: File? = null
) : ReaderBackend {

    override val kind: ReaderBackendKind = ReaderBackendKind.CHROMIUM

    override val capabilities = ReaderCapabilities(
        richRendering = true,
        editing = false,
        selection = true,
        highlight = true,
        images = true,
        math = true,
        footnotes = true,
        epub = true
    )

    @Volatile override var currentDocId: String? = null
        private set

    /** 状态回调（可能在 CEF 线程触发） */
    @Volatile var onStatus: ((ReaderStatusEvent) -> Unit)? = null

    /** 选区回调（默认实现见 [selectionParser]） */
    @Volatile var onSelection: ((DomSelection) -> Unit)? = null

    /** 最近一次上报的阅读位置（槽位 + 顶端码点 + 滚动值） */
    data class ReadingInfo(val slot: Int, val top: Int, val scrollTop: Int)

    @Volatile var lastReading: ReadingInfo? = null
        private set

    /**
     * 阅读位置回调（页面经桥上报 `kind:'reading'` 时触发）。
     *
     * 为什么必须用回调：`saveReadPoint` 是「发 JS 请求 → 等页面算 → 上报」的
     * 异步链路。发完请求立刻读 [lastReading] 拿到的是**上一次**的值（甚至为空），
     * 会把阅读点存成 0（实测踩过）。
     */
    @Volatile var onReading: ((ReadingInfo) -> Unit)? = null

    /** evalNumber 的等待者（一次只服务一个调用） */
    @Volatile private var numWaiter: ((Double) -> Unit)? = null

    /**
     * 同步取一个 JS 数值表达式的结果（内部用「页面经桥回报 + 等待」实现）。
     *
     * 为什么要这样：JCEF 的 `executeJavaScript` 是异步的，拿不到返回值。
     * 这里让页面把结果通过 cefQuery 送回来，调用方最多等 [timeoutMs]。
     */
    fun evalNumber(expr: String, timeoutMs: Long = 3000): Double? {
        val b = browser ?: return null
        val latch = java.util.concurrent.CountDownLatch(1)
        val holder = java.util.concurrent.atomic.AtomicReference<Double?>(null)
        numWaiter = { v -> holder.set(v); latch.countDown() }
        b.executeJavaScript(
            "(function(){ try { var v = ($expr); if (typeof window.cefQuery === 'function') " +
                "window.cefQuery({request: JSON.stringify({kind:'num', v: v}), " +
                "onSuccess:function(){}, onFailure:function(){}}); } catch(e){} })()",
            "", 0
        )
        val ok = latch.await(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)
        numWaiter = null
        return if (ok) holder.get() else null
    }

    /** 暴露浏览器实例给宿主做 JS 调用（**不要外泄到业务层**） */
    fun browserOrNull(): CefBrowser? = browser

    // ── 页面缩放 ────────────────────────────────────────────────
    //
    // 用 Chromium 的**原生缩放**（CefBrowser.setZoomLevel），
    // 和浏览器里按 Ctrl +/- 是同一个机制：布局、图片、表格一起等比缩放，
    // 不是简单地改字号（改字号会破坏固定版式和表格列宽）。

    /** 当前的缩放层级（Chromium 语义：0 = 100%，每级约 ×1.2） */
    /**
     * 阅读区深色模式：往页面注入 / 移除一段覆盖用的 CSS。
     *
     * 只改背景、文字、链接、表格线；**图片和 SVG 不动** ——
     * 用 `filter: invert(1)` 会把照片和公式一起反掉，内容就毁了。
     */
    fun setReaderDark(on: Boolean) {
        lastDark = on
        val b = browser ?: return
        runCatching {
            b.executeJavaScript(
                "window.smSetDark && window.smSetDark(" + on + ");", "", 0
            )
        }
        println("[DARK] reader dark = " + on)
    }

    /** 记住深色状态：新页面加载完要重新注入 */
    @Volatile private var lastDark = false
    fun isReaderDark(): Boolean = lastDark

    fun zoomLevel(): Double = runCatching { browser?.zoomLevel ?: 0.0 }.getOrDefault(0.0)

    /**
     * 按**倍率**设置缩放（1.0 = 100%）。
     *
     * Chromium 的层级是 1.2^n，所以这里换算：
     *   level = ln(factor) / ln(1.2)
     */
    fun setZoomFactor(factor: Double) {
        val f = factor.coerceIn(MIN_PAGE_ZOOM, MAX_PAGE_ZOOM)
        val level = if (f <= 0.0) 0.0 else (Math.log(f) / Math.log(1.2))
        runCatching { browser?.zoomLevel = level }
            .onFailure { println("[ZOOM] 设置失败: " + it.message) }
        println("[ZOOM] factor=" + f + " level=" + String.format("%.3f", level))
    }

    /**
     * 页面内捕获到应用级快捷键（Ctrl+H / Ctrl+E / Ctrl+Shift+L ...）。
     *
     * 为什么不由 AWT 的 KeyEventDispatcher 处理：
     * JCEF 是重量级原生子窗口，键盘事件直接进 Chromium，
     * KeyboardFocusManager 根本收不到（实测日志为空）。
     * 所以阅读区有焦点时，由页内 JS 捕获后经这条桥上报。
     */
    @Volatile var onShortcut: ((String) -> Unit)? = null

    /** 目录侧栏点击了某一章（id 来自 manifest.chapters） */
    @Volatile var onGotoChapter: ((String) -> Unit)? = null

    // ── 区域框选（矩形摘录） ────────────────────────────────────

    /** 框选完成：payload 是整条 JSON（含 png dataURL / 比例坐标 / 页码） */
    @Volatile var onRegionExtract: ((String) -> Unit)? = null
    @Volatile var onRegionCancel: (() -> Unit)? = null
    @Volatile var onRegionFail: ((String) -> Unit)? = null

    /** 进入矩形框选模式（页面出现十字光标 + 拖拽选框） */
    fun startRegionMode() {
        val b = browser ?: return
        runCatching {
            b.executeJavaScript(
                "window.smRegionMode ? window.smRegionMode(true) : " +
                    "console.log('[REGION] \u811A\u672C\u672A\u5C31\u7EEA');", "", 0
            )
        }
        println("[REGION] 进入框选模式")
    }

    // ── 折页 ────────────────────────────────────────────────────

    /** PDF/图片的纵向区间折叠变化（page / ry / rh） */
    @Volatile var onBandFoldChanged: ((String) -> Unit)? = null

    /** 折叠状态切换（展开 ↔ 折叠） */
    @Volatile var onBandToggled: ((String) -> Unit)? = null
    /** 右键菜单「删除折叠」 */
    @Volatile var onBandDeleted: ((String) -> Unit)? = null
    /** 用户点了折缝条要展开某一条 */
    @Volatile var onBandUnfolded: ((String) -> Unit)? = null

    /** 折叠状态变化（index / folded / 文本前缀） */
    @Volatile var onFoldChanged: ((String) -> Unit)? = null

    /** 进入 / 退出「点段落即折」模式；返回可折叠块数量 */
    fun setFoldMode(on: Boolean) {
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                "console.log('[FOLD] blocks=' + (window.smFoldMode ? window.smFoldMode(" + on + ") : -1));",
                "", 0
            )
        }
        println("[FOLD] 折叠模式=" + on)
    }

    /** 应用已保存的折叠（items 是 JSON 数组：{index, folded, text}） */
    fun applyFolds(itemsJson: String) {
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                "window.smApplyFolds && window.smApplyFolds(" + itemsJson + ");", "", 0
            )
        }
    }

    /** 按文本前缀折叠某个块（「摘录后自动折叠」用） */
    fun foldByText(text: String) {
        if (text.isBlank()) return
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                "window.smFoldByText && window.smFoldByText(" + jsStr(text.take(40)) + ");", "", 0
            )
        }
    }

    fun unfoldAll() {
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                "window.smUnfoldAll && window.smUnfoldAll();" +
                    "window.smPdfUnfoldBands && window.smPdfUnfoldBands(0);" +
                    "window.smUnfoldBands && window.smUnfoldBands();", "", 0
            )
        }
    }

    /** PDF/图片：折叠一段纵向区间（比例） */
    fun foldBand(pageNum: Int, ry: Double, rh: Double, folded: Boolean = true) {
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                // page>0 = PDF，走分段渲染（页面真的变矮）；page=0 = 图片，用遮盖条
                (if (pageNum > 0)
                    (if (folded) "window.smPdfFoldBand && window.smPdfFoldBand("
                     else "window.smPdfAddExpanded && window.smPdfAddExpanded(")
                 else "window.smFoldBand && window.smFoldBand(") + pageNum + "," + ry + "," + rh + ");",
                "", 0
            )
        }
    }

    /** 在原页上画出已摘录区域的彩色边框（items 是 JSON 数组） */
    fun showRegions(itemsJson: String) {
        val br = browser ?: return
        runCatching {
            br.executeJavaScript(
                "window.smShowRegions && window.smShowRegions(" + itemsJson + ");", "", 0
            )
        }
    }

    /** 点击某个区域边框 → 跳到对应元素 */
    @Volatile var onGotoRegionSlot: ((Int) -> Unit)? = null

    /**
     * 诊断：向 JCEF 的 AWT 组件派发一次真实的鼠标拖拽（按下→拖动→抬起）。
     *
     * 为什么不用 JS 合成 MouseEvent：那条路在实测中没能触发页面上的
     * mousedown（dragging 没置位，onUp 直接 return）。
     * 直接派发 AWT 事件走的是和真鼠标完全相同的链路
     * （Component → JCEF MouseHandler → Chromium）。
     *
     * 坐标是**页内 viewport 坐标**（= JCEF 组件坐标）。
     */
    fun dispatchRegionDrag(x1: Int, y1: Int, x2: Int, y2: Int) {
        val br = browser ?: return
        val comp = br.uiComponent ?: return
        javax.swing.SwingUtilities.invokeLater {
            runCatching {
                comp.requestFocusInWindow()
                val now = System.currentTimeMillis()
                fun send(id: Int, x: Int, y: Int, mods: Int, button: Int) {
                    comp.dispatchEvent(
                        java.awt.event.MouseEvent(
                            comp, id, now, mods, x, y, 1, false, button
                        )
                    )
                }
                val down = java.awt.event.InputEvent.BUTTON1_DOWN_MASK
                send(java.awt.event.MouseEvent.MOUSE_PRESSED, x1, y1, down, java.awt.event.MouseEvent.BUTTON1)
                // 中间几个点，让页面的 mousemove 有轨迹
                send(java.awt.event.MouseEvent.MOUSE_DRAGGED, (x1 + x2) / 2, (y1 + y2) / 2, down, java.awt.event.MouseEvent.NOBUTTON)
                send(java.awt.event.MouseEvent.MOUSE_DRAGGED, x2, y2, down, java.awt.event.MouseEvent.NOBUTTON)
                send(java.awt.event.MouseEvent.MOUSE_RELEASED, x2, y2, 0, java.awt.event.MouseEvent.BUTTON1)
            }
        }
        // 先确认页面上的状态（console 转发不可靠，直接问页面）
        val hasMode = evalNumber("window.smRegionMode ? 1 : 0")
        val hasOv = evalNumber("document.getElementById(\"sm-region-overlay\") ? 1 : 0")
        println(
            "[REGION] AWT 派发拖拽 ($x1,$y1)->($x2,$y2) " +
                "mode=$hasMode overlay=$hasOv comp=${comp.width}x${comp.height}"
        )
    }
    /**
     * 把目录数据交给页面渲染侧栏。
     *
     * @param itemsJson 形如 `[{"id":"ch1","title":"第一章","depth":0},...]`
     * @param currentId 当前章节 id（高亮）
     */
    fun setToc(itemsJson: String, currentId: String) {
        val b = browser ?: return
        runCatching {
            b.executeJavaScript(
                "window.smSetToc(" + itemsJson + ", " + jsStr(currentId) + ");", "", 0
            )
        }
    }

    /** 只更新当前章节高亮 */
    fun setTocCurrent(currentId: String) {
        val b = browser ?: return
        runCatching {
            b.executeJavaScript("window.smSetTocCurrent(" + jsStr(currentId) + ");", "", 0)
        }
    }

    fun toggleToc() {
        val b = browser ?: return
        runCatching { b.executeJavaScript("window.smToggleToc();", "", 0) }
    }

    fun hideToc() {
        val b = browser ?: return
        runCatching { b.executeJavaScript("window.smToggleToc(false);", "", 0) }
    }

    /**
     * 滚到页面内锚点。
     *
     * 用于「同一页里的不同小节」—— 整本书压在一个 XHTML 里时，
     * 目录的大部分条目都指向同一页的不同 `#fragment`，
     * 这时**不该重载页面**（会把阅读点、滚动位置都冲掉）。
     */
    fun scrollToAnchor(anchor: String) {
        val b = browser ?: return
        if (anchor.isBlank()) return
        runCatching {
            b.executeJavaScript(
                "(function(){" +
                    "var e=document.getElementById(" + jsStr(anchor) + ");" +
                    "if(e){e.scrollIntoView({block:'start'});}" +
                    "})();", "", 0
            )
        }
    }

    // ── PDF ────────────────────────────────────────────────────

    /**
     * 给当前页面装上内置 PDF 阅读器。
     *
     * 三步：
     *   1. 告诉页面 PDF.js 资源在哪（绝对 file:// 前缀）
     *   2. 插 <script src=.../pdf.min.js>（浏览器从磁盘加载，不经过 jar）
     *   3. 等它加载完，注入 viewer 脚本把页面渲染起来
     *
     * 为什么脚本要分开注入：pdf.min.js 有 313 KB，塞进 executeJavaScript
     * 的字符串里既慢又危险；用 <script src> 让浏览器自己按需加载最稳。
     */
    fun installPdfViewer() {
        val b = browser ?: return
        val base = com.supermemo.reader.pdf.PdfAssets.baseUrl()
        if (base == null) {
            println("[PDFJS] 资源不可用，无法安装阅读器")
            runCatching {
                b.executeJavaScript(
                    "(function(){var r=document.getElementById('sm-pdf-root');" +
                        "if(r)r.innerHTML='<div style=\"padding:24px;color:#ff9e95;font:14px sans-serif\">" +
                        "PDF.js 资源缺失，无法显示 PDF</div>';})();", "", 0
                )
            }
            return
        }
        runCatching {
            b.executeJavaScript("window.__SM_PDFJS_BASE = " + jsStr(base) + ";", "", 0)
            b.executeJavaScript(
                "(function(){if(document.getElementById('sm-pdfjs-lib'))return;" +
                    "var s=document.createElement('script');s.id='sm-pdfjs-lib';" +
                    "s.src=" + jsStr(base + "pdf.min.js") + ";" +
                    "(document.head||document.documentElement).appendChild(s);})();", "", 0
            )
        }
        val viewer = loadResourceText("/reader/pdf_viewer.js")
        if (viewer == null) {
            println("[PDFJS] 找不到 reader/pdf_viewer.js")
            return
        }
        Thread {
            // 等 pdf.min.js 落地（本地文件，通常几十毫秒）
            runCatching { Thread.sleep(500) }
            SwingUtilities.invokeLater {
                runCatching { b.executeJavaScript(viewer, "", 0) }
                println("[PDFJS] 已注入阅读器脚本")
            }
        }.apply { isDaemon = true; name = "pdf-install" }.start()
    }

    /** 跳到 PDF 第 n 页（1 基）；非 PDF 页面调用无副作用 */
    fun pdfGotoPage(n: Int) {
        val b = browser ?: return
        runCatching {
            b.executeJavaScript(
                "window.smPdfGotoPage && window.smPdfGotoPage(" + n + ");", "", 0
            )
        }
    }

    fun pdfZoom(factor: Double) {
        val b = browser ?: return
        runCatching {
            b.executeJavaScript("window.smPdfZoom && window.smPdfZoom(" + factor + ");", "", 0)
        }
    }

    /** 读 classpath 上的文本资源（脚本随 jar 打包） */
    private fun loadResourceText(path: String): String? = runCatching {
        JcefReaderBackend::class.java.getResourceAsStream(path)?.use {
            it.readBytes().toString(Charsets.UTF_8)
        }
    }.getOrNull()

    /** Kotlin 字符串 → JS 字符串字面量（转义引号/反斜杠/换行） */
    private fun jsStr(s: String): String {
        val sb = StringBuilder(s.length + 2)
        sb.append('"')
        for (ch in s) {
            when (ch) {
                '\\' -> sb.append("\\\\")
                '"' -> sb.append("\\\"")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> if (ch < ' ') sb.append(' ') else sb.append(ch)
            }
        }
        sb.append('"')
        return sb.toString()
    }

    /** 选区被清空（用户点了别处 / 空选区） */
    @Volatile var onSelectionCleared: (() -> Unit)? = null

    /** 最近一次选区在页面内的矩形（CSS 像素，相对视口左上角） */
    @Volatile var lastSelectionRect: SelectionRect? = null
        private set

    private fun clearSelectionRect() { lastSelectionRect = null }

    /** 最近一次收到的原始选区 JSON（诊断） */
    @Volatile var lastRawSelection: String? = null
        private set

    private var app: CefApp? = null
    private var client: CefClient? = null
    private var browser: CefBrowser? = null

    /** 渲染器自己的宿主组件（Swing 用）。核心业务层不得依赖其具体类型。 */
    @Volatile var hostComponent: java.awt.Component? = null
        private set

    private val disposed = AtomicBoolean(false)

    /**
     * 待加载的地址。
     *
     * 为什么需要：`createBrowser()` 只是登记，原生浏览器要等组件被显示后才真正创建。
     * 在那之前调 `loadURL()`，请求会被丢掉（页面一直空白）。
     * 所以先存起来，等 `CefLifeSpanHandler.onAfterCreated` 再真正加载。
     */
    @Volatile private var pendingUrl: String? = null

    /** 原生浏览器是否已创建（onAfterCreated 之后为 true） */
    @Volatile private var nativeReady = false

    private fun emit(status: ReaderStatus, message: String = "", detail: String = "") {
        onStatus?.invoke(ReaderStatusEvent(status, message, detail))
    }

    /** 初始化 CEF（**阻塞**，必须在后台线程调用） */
    fun initialize(): Boolean {
        if (disposed.get()) return false
        emit(ReaderStatus.INITIALIZING, "正在初始化 Chromium 内核", "首次使用需下载约 310 MB")
        return runCatching {
            val dir = installDir ?: defaultInstallDir()
            dir.mkdirs()

            val builder = CefAppBuilder()
            builder.setInstallDir(dir)
            // ★ windowed 模式必须显式关掉 OSR
            builder.getCefSettings().windowless_rendering_enabled = false
            // PDF.js 要用 XHR 读**本地** PDF；Chromium 默认禁止 file:// 之间的
            // 跨文件读取（origin 是 opaque），必须显式放开，否则 PDF 打不开。
            // 只开这一项 —— 不关 web security，保持其余同源策略不变。
            builder.addJcefArgs("--allow-file-access-from-files")
            builder.setAppHandler(object : MavenCefAppHandlerAdapter() {
                override fun stateHasChanged(state: CefAppState?) {
                    if (state == CefAppState.TERMINATED) emit(ReaderStatus.DISPOSED, "内核已终止")
                }
            })
            // 不加任何自定义 Chromium flag

            val a = builder.build()
            app = a
            val c = a.createClient()
            client = c

            // ── JS 桥（唯一入口，严格限形）──
            val router = CefMessageRouter.create()
            router.addHandler(object : CefMessageRouterHandlerAdapter() {
                override fun onQuery(
                    browser: CefBrowser?, frame: CefFrame?, queryId: Long,
                    request: String?, persistent: Boolean, callback: CefQueryCallback?
                ): Boolean {
                    // 区域摘录要回传 PNG（dataURL 可达几 MB），单独放宽；
                    // 其余消息保持 64 KB 上限，防止不可信页面把内存打爆。
                    val isRegion = request != null && request.contains("\"kind\":\"region")
                    val limit = if (isRegion) MAX_REGION_BYTES else MAX_BRIDGE_BYTES
                    if (request == null || request.length > limit) {
                        callback?.failure(-1, "rejected")
                        return true
                    }
                    val kind = runCatching {
                        // 注意：必须允许大写字母 —— 'gotoChapter' 这种驼峰 kind
                        // 用 [a-z]+ 会只截到 "goto"，然后掉进 else 分支当选区处理（实测踩过）
                        Regex("\"kind\"\\s*:\\s*\"([A-Za-z]+)\"").find(request)?.groupValues?.get(1)
                    }.getOrNull()

                    when (kind) {
                        "clear" -> {
                            clearSelectionRect()
                            onSelectionCleared?.invoke()
                            callback?.success("ok")
                            return true
                        }
                        "ready" -> {
                            emit(ReaderStatus.LOADED, "页面就绪")
                            callback?.success("ok")
                            return true
                        }
                        "num" -> {
                            val v = Regex("\"v\"\\s*:\\s*(-?[0-9.]+)")
                                .find(request)?.groupValues?.get(1)?.toDoubleOrNull()
                            if (v != null) numWaiter?.invoke(v)
                            callback?.success("ok")
                            return true
                        }
                        "reading" -> {
                            runCatching { parseReading(request) }.getOrNull()?.let {
                                lastReading = it
                                onReading?.invoke(it)
                            }
                            callback?.success("ok")
                            return true
                        }
                        "bandToggled" -> {
                            onBandToggled?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "bandDeleted" -> {
                            onBandDeleted?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "bandUnfolded" -> {
                            onBandUnfolded?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "bandFoldChanged" -> {
                            onBandFoldChanged?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "foldChanged" -> {
                            onFoldChanged?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "gotoRegionSlot" -> {
                            val n = Regex("\"slot\"\\s*:\\s*(\\d+)")
                                .find(request)?.groupValues?.get(1)?.toIntOrNull()
                            if (n != null && n > 0) onGotoRegionSlot?.invoke(n)
                            callback?.success("ok")
                            return true
                        }
                        "regionExtract" -> {
                            onRegionExtract?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "regionCancel" -> {
                            onRegionCancel?.invoke()
                            callback?.success("ok")
                            return true
                        }
                        "regionFail" -> {
                            onRegionFail?.invoke(request)
                            callback?.success("ok")
                            return true
                        }
                        "pdfOpened" -> {
                            // PDF.js 报来真实页数（manifest 里导入时还不知道）
                            val pages = Regex("\"pages\"\\s*:\\s*(\\d+)")
                                .find(request)?.groupValues?.get(1)?.toIntOrNull()
                            if (pages != null) println("[PDF] 文档共 " + pages + " 页")
                            callback?.success("ok")
                            return true
                        }
                        "gotoChapter" -> {
                            // 目录侧栏点了某一章：把 id 交回上层去换页
                            val id = Regex("\"id\"\\s*:\\s*\"([^\"]+)\"")
                                .find(request)?.groupValues?.get(1)
                            if (id != null) onGotoChapter?.invoke(id)
                            callback?.success("ok")
                            return true
                        }
                        "shortcut" -> {
                            val k = Regex("\"key\"\\s*:\\s*\"([a-zA-Z]+)\"").find(request)
                                ?.groupValues?.get(1)
                            if (k != null) onShortcut?.invoke(k)
                            callback?.success("ok")
                            return true
                        }
                        else -> { /* selection，走下面 */ }
                    }

                    lastRawSelection = request
                    val sel = runCatching { parseSelection(request) }.getOrNull()
                    if (sel == null) {
                        callback?.failure(-2, "bad payload")
                        return true
                    }
                    // 选区矩形（宿主用来定位浮动工具条）
                    runCatching { parseRect(request) }.getOrNull()?.let { lastSelectionRect = it }
                    onSelection?.invoke(sel)
                    callback?.success("ok")
                    return true
                }
            }, true)
            c.addMessageRouter(router)

            // ── 焦点 ──
            c.addFocusHandler(object : CefFocusHandlerAdapter() {
                override fun onGotFocus(b: CefBrowser?) { b?.setFocus(true) }
            })

            // ── 生命周期：禁止弹窗（EPUB 不可信）──
            c.addLifeSpanHandler(object : CefLifeSpanHandlerAdapter() {
                override fun onBeforePopup(
                    browser: CefBrowser?, frame: CefFrame?, targetUrl: String?,
                    targetFrameName: String?
                ): Boolean {
                    // 返回 true = 取消弹窗（EPUB 视为不可信输入）
                    return true
                }

                override fun onAfterCreated(b: CefBrowser?) {
                    nativeReady = true
                    // 真正可以 loadURL 的时刻
                    pendingUrl?.let { u ->
                        pendingUrl = null
                        b?.loadURL(u)
                    }
                }

                override fun onBeforeClose(b: CefBrowser?) {
                    nativeReady = false
                }
            })

            // ── 请求：只允许本地 ──
            c.addRequestHandler(object : CefRequestHandlerAdapter() {
                override fun onBeforeBrowse(
                    browser: CefBrowser?, frame: CefFrame?, request: CefRequest?,
                    userGesture: Boolean, isRedirect: Boolean
                ): Boolean {
                    val url = request?.url ?: return false
                    return !isAllowedUrl(url)   // true = 取消
                }

                override fun getResourceRequestHandler(
                    browser: CefBrowser?, frame: CefFrame?, request: CefRequest?,
                    isNavigation: Boolean, isDownload: Boolean, requestInitiator: String?,
                    disableDefaultHandling: BoolRef?
                ): org.cef.handler.CefResourceRequestHandler? {
                    val url = request?.url ?: return null
                    // 允许本地 / data:；其它（http/https/ws/...）交给拦截器取消
                    if (isAllowedUrl(url) || url.startsWith("data:") || url.startsWith("blob:")) {
                        return null
                    }
                    return blockedResourceHandler
                }
            })

            // ── 真实加载状态 ──
            c.addLoadHandler(object : CefLoadHandlerAdapter() {
                override fun onLoadStart(b: CefBrowser?, f: CefFrame?, transitionType: CefRequest.TransitionType?) {
                    if (f?.isMain == true) emit(ReaderStatus.LOADING, "正在加载页面")
                }

                override fun onLoadEnd(b: CefBrowser?, f: CefFrame?, httpStatusCode: Int) {
                    if (f?.isMain == true) {
                        // 注入页内桥（选区偏移 / 高亮 / 滚动位置）
                        bridgeScript()?.let { js ->
                            b?.executeJavaScript(js, "", 0)
                        }
                        // 区域框选脚本：每个新文档的 JS 环境都是空的，必须重新注入
                        regionScript()?.let { js ->
                            b?.executeJavaScript(js, "", 0)
                        }
                        // 折页脚本
                        foldScript()?.let { js ->
                            b?.executeJavaScript(js, "", 0)
                        }
                        emit(ReaderStatus.LOADED, "页面加载完成", "HTTP $httpStatusCode")
                    }
                }

                override fun onLoadError(
                    b: CefBrowser?, f: CefFrame?, errorCode: CefLoadHandler.ErrorCode?,
                    errorText: String?, failedUrl: String?
                ) {
                    if (f?.isMain == true) {
                        emit(ReaderStatus.FAILED, "页面加载失败", "${errorText ?: errorCode} @ $failedUrl")
                    }
                }
            })

            // ── 标题转发（上层可用于状态栏/窗口标题）──
            // 页内 console → 宿主日志（诊断 JS 用：区域框选/折叠都靠它排查）
            c.addDisplayHandler(object : CefDisplayHandlerAdapter() {
                override fun onConsoleMessage(
                    b: CefBrowser?, level: org.cef.CefSettings.LogSeverity?,
                    message: String?, source: String?, line: Int
                ): Boolean {
                    if (!message.isNullOrBlank()) println("[JS] $message")
                    return false
                }
            })
            c.addDisplayHandler(object : CefDisplayHandlerAdapter() {
                override fun onTitleChange(b: CefBrowser?, title: String?) {
                    onTitle?.invoke(title ?: "")
                }
            })

            val b = c.createBrowser("about:blank", false, false)
            browser = b
            hostComponent = b.uiComponent
            emit(ReaderStatus.READY, "内核就绪")
            true
        }.getOrElse { e ->
            emit(ReaderStatus.FAILED, "内核初始化失败", "${e::class.java.simpleName}: ${e.message}")
            false
        }
    }

    @Volatile var onTitle: ((String) -> Unit)? = null

    /**
     * 加载/切换文档。**复用同一个 CefBrowser**（不做创建/销毁），
     * 普通章节切换只是 `loadURL`。
     */
    override fun load(docId: String, source: String, baseDir: String?) {
        val b = browser ?: run {
            emit(ReaderStatus.FAILED, "加载失败", "浏览器尚未创建")
            return
        }
        if (!isAllowedUrl(source)) {
            emit(ReaderStatus.FAILED, "拒绝加载非本地地址", source)
            return
        }
        currentDocId = docId
        emit(ReaderStatus.LOADING, "正在加载 $docId")
        if (nativeReady) {
            b.loadURL(source)
        } else {
            // 原生浏览器还没就绪：排队，等 onAfterCreated
            pendingUrl = source
        }
    }

    override fun evaluate(script: String, onResult: (String?) -> Unit) {
        browser?.executeJavaScript(script, "", 0)
        onResult(null)
    }

    override fun selectionToOffsets(sel: DomSelection): SelectionOffsets {
        val len = sel.endCodepoint - sel.startCodepoint
        val textLen = sel.text.codePointCount(0, sel.text.length)
        val ok = len == textLen && textLen > 0
        return SelectionOffsets(
            startChar = sel.startCodepoint,
            endChar = sel.endCodepoint,
            text = sel.text,
            verified = ok,
            warning = if (ok) "" else "选区码点数($len) ≠ 文本码点数($textLen)"
        )
    }

    override fun applyHighlights(marks: List<HighlightMark>) {
        val json = marks.joinToString(",") { m ->
            """{"s":${m.startCodepoint},"e":${m.endCodepoint},"c":"${m.color.replace("\"", "")}"}"""
        }
        browser?.executeJavaScript("window.smApplyHighlights && window.smApplyHighlights([$json]);", "", 0)
    }

    override fun clearHighlights() {
        browser?.executeJavaScript("window.smClearHighlights && window.smClearHighlights();", "", 0)
    }

    override fun scrollToCodepoint(offset: Int) {
        browser?.executeJavaScript("window.smScrollTo && window.smScrollTo($offset);", "", 0)
    }

    override fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        hostComponent = null
        nativeReady = false
        pendingUrl = null
        runCatching { browser?.close(true) }
        browser = null
        runCatching { CefApp.getInstance().dispose() }
        app = null
        client = null
        emit(ReaderStatus.DISPOSED, "已释放")
    }

    companion object {
        /** 页面缩放的合法区间（0.25x ~ 5x，与 Chromium 自己的上下限一致） */
        const val MIN_PAGE_ZOOM = 0.25
        const val MAX_PAGE_ZOOM = 5.0

        /** 选区矩形（CSS 像素，相对页面视口） */
        data class SelectionRect(val x: Int, val y: Int, val w: Int, val h: Int)

        /** 桥脚本缓存（从 classpath 的 reader/sm_bridge.js 读一次） */
        @Volatile private var bridgeCache: String? = null
        @Volatile private var bridgeTried = false

        /** 区域框选脚本缓存（reader/region_select.js） */
        @Volatile private var regionCache: String? = null
        @Volatile private var regionTried = false

        /** 折页脚本缓存（reader/fold.js） */
        @Volatile private var foldCache: String? = null
        @Volatile private var foldTried = false

        fun foldScript(): String? {
            if (foldTried) return foldCache
            synchronized(this) {
                if (foldTried) return foldCache
                foldTried = true
                foldCache = runCatching {
                    JcefReaderBackend::class.java.classLoader
                        ?.getResourceAsStream("reader/fold.js")
                        ?.bufferedReader(Charsets.UTF_8)
                        ?.use { it.readText() }
                }.getOrNull()
                println("[FOLD] 脚本 " + (foldCache?.length ?: 0) + " 字节")
                return foldCache
            }
        }

        fun regionScript(): String? {
            if (regionTried) return regionCache
            synchronized(this) {
                if (regionTried) return regionCache
                regionTried = true
                regionCache = runCatching {
                    JcefReaderBackend::class.java.classLoader
                        ?.getResourceAsStream("reader/region_select.js")
                        ?.bufferedReader(Charsets.UTF_8)
                        ?.use { it.readText() }
                }.getOrNull()
                println("[REGION] 脚本 " + (regionCache?.length ?: 0) + " 字节")
                return regionCache
            }
        }

        fun bridgeScript(): String? {
            if (bridgeTried) return bridgeCache
            synchronized(this) {
                if (bridgeTried) return bridgeCache
                bridgeTried = true
                bridgeCache = runCatching {
                    JcefReaderBackend::class.java.classLoader
                        ?.getResourceAsStream("reader/sm_bridge.js")
                        ?.bufferedReader(Charsets.UTF_8)
                        ?.use { it.readText() }
                }.getOrNull()
                return bridgeCache
            }
        }

        /** 从桥 payload 里取阅读位置 */
        fun parseReading(json: String): ReadingInfo? {
            fun n(k: String): Int? =
                Regex("\"$k\"\\s*:\\s*(-?\\d+)").find(json)?.groupValues?.get(1)?.toIntOrNull()
            val slot = n("slot") ?: return null
            return ReadingInfo(slot, n("top") ?: 0, n("scrollTop") ?: 0)
        }

        /** 从桥 payload 里取选区矩形 */
        fun parseRect(json: String): SelectionRect? {
            val i = json.indexOf("\"rect\"")
            if (i < 0) return null
            fun f(k: String): Int? =
                Regex("\"$k\"\\s*:\\s*(-?\\d+)").find(json.substring(i))?.groupValues?.get(1)?.toIntOrNull()
            val x = f("x") ?: return null
            val y = f("y") ?: return null
            return SelectionRect(x, y, f("w") ?: 0, f("h") ?: 0)
        }

        /**
         * 拦截非本地子资源请求（http/https 图片、字体、脚本等）。
         * `onBeforeResourceLoad` 返回 true = 取消请求，页面拿不到内容。
         */
        private val blockedResourceHandler: CefResourceRequestHandlerAdapter =
            object : CefResourceRequestHandlerAdapter() {
                override fun onBeforeResourceLoad(
                    browser: CefBrowser?, frame: CefFrame?, request: CefRequest?
                ): Boolean {
                    val url = request?.url ?: return true
                    return !(isAllowedUrl(url) || url.startsWith("data:") || url.startsWith("blob:"))
                }
            }

        /** JS 桥单条消息上限 */
        const val MAX_BRIDGE_BYTES = 64 * 1024

        /** 区域摘录的载荷上限（PNG dataURL，几 MB 属正常） */
        const val MAX_REGION_BYTES = 24 * 1024 * 1024

        /** 只允许本地与 about: —— EPUB/HTML 视为不可信输入 */
        fun isAllowedUrl(url: String): Boolean {
            val u = url.trim().lowercase()
            return u.startsWith("file:") || u == "about:blank" || u.startsWith("about:blank#") ||
                u.startsWith("data:text/html")
        }

        /**
         * CEF 运行时的安装目录。
         *
         * 查找顺序（**便携包优先**，这样 exe 可以直接双击）：
         *   1. 程序自己所在目录下的 `localappdata/SuperMemoKotlin/cef`
         *      —— 便携包里预置了 CEF，靠这条实现「双击 exe 就能用」，
         *         不需要启动脚本去改 LOCALAPPDATA 环境变量
         *   2. `%LOCALAPPDATA%\SuperMemoKotlin\cef`（常规安装 / 首次运行自动下载）
         */
        fun defaultInstallDir(): File {
            appDir()?.let { dir ->
                val bundled = File(dir, "localappdata/SuperMemoKotlin/cef")
                if (bundled.isDirectory) return bundled
            }
            val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
                ?: System.getProperty("user.home")
            return File(base, "SuperMemoKotlin/cef")
        }

        /** 可执行文件（或 jar）所在目录；取不到返回 null */
        fun appDir(): File? = runCatching {
            // jpackage 生成的启动器会设置这个属性，指向 SuperMemoKotlin.exe
            val appPath = System.getProperty("jpackage.app-path")
            if (!appPath.isNullOrBlank()) {
                return File(appPath).parentFile
            }
            // 退化：当前进程的可执行文件路径
            val cmd = ProcessHandle.current().info().command().orElse(null)
            if (!cmd.isNullOrBlank()) {
                val f = File(cmd)
                // 开发模式跑的是 java.exe，不是我们的程序目录，直接放弃
                if (!f.name.equals("java.exe", true) && !f.name.equals("javaw.exe", true)) {
                    return f.parentFile
                }
            }
            null
        }.getOrNull()

        /**
         * 解析选区 JSON。**只认这一种形状**，其它一律返回 null。
         * 字段：text / start / end / html / nodePath / offset / cfi
         */
        fun parseSelection(json: String): DomSelection? {
            fun str(key: String): String? {
                val k = "\"$key\""
                val i = json.indexOf(k)
                if (i < 0) return null
                val colon = json.indexOf(':', i + k.length)
                if (colon < 0) return null
                var j = colon + 1
                while (j < json.length && json[j].isWhitespace()) j++
                if (j >= json.length || json[j] != '"') return null
                j++
                val sb = StringBuilder()
                while (j < json.length) {
                    val c = json[j]
                    if (c == '\\' && j + 1 < json.length) {
                        val n = json[j + 1]
                        when (n) {
                            'n' -> sb.append('\n'); 't' -> sb.append('\t'); 'r' -> sb.append('\r')
                            'b' -> sb.append('\b'); 'f' -> sb.append('\u000C')
                            '"' -> sb.append('"'); '\\' -> sb.append('\\'); '/' -> sb.append('/')
                            'u' -> {
                                if (j + 5 < json.length) {
                                    val hex = json.substring(j + 2, j + 6)
                                    hex.toIntOrNull(16)?.let { sb.append(it.toChar()) }
                                    j += 6; continue
                                }
                            }
                            else -> sb.append(n)
                        }
                        j += 2
                        continue
                    }
                    if (c == '"') break
                    sb.append(c)
                    j++
                }
                return sb.toString()
            }

            fun num(key: String): Int? {
                val k = "\"$key\""
                val i = json.indexOf(k)
                if (i < 0) return null
                val colon = json.indexOf(':', i + k.length)
                if (colon < 0) return null
                return Regex("""-?\d+""").find(json, colon)?.value?.toIntOrNull()
            }

            val text = str("text") ?: return null
            val start = num("start") ?: return null
            val end = num("end") ?: return null
            if (text.length > MAX_BRIDGE_BYTES) return null
            return DomSelection(
                text = text,
                startCodepoint = start,
                endCodepoint = end,
                html = str("html").orEmpty(),
                startNodePath = str("nodePath").orEmpty(),
                startOffsetInNode = num("offset") ?: 0,
                cfi = str("cfi").orEmpty()
            )
        }
    }
}

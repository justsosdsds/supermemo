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
import org.cef.handler.CefMessageRouterHandlerAdapter
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Chromium 阅读后端（JCEF）。
 *
 * ── 配置口径（2026-12-04 实测确定，别改错）─────────────────────────────
 * 官方 jcefsampleapp 验证过的最小可用组合：
 *
 *   1. `builder.getCefSettings().windowless_rendering_enabled = false`
 *      ← **必须显式设置**。jcefmaven 默认是 `true`（OSR），
 *        但我们要创建的是 windowed 浏览器；两者不一致时页面能渲染却收不到输入
 *        （我为此浪费了很久）。
 *   2. `client.createBrowser(url, osr = false, transparent = false)`
 *      ← 第 2 个参数是 osr，第 3 个是 transparent。别把顺序搞反。
 *   3. **焦点处理不能省**：`CefFocusHandlerAdapter` + `clearGlobalFocusOwner()`
 *      + `browser.setFocus(true)`。
 *   4. 不要随手加 `--disable-gpu` / `--disable-web-security` 这类 flag。
 *
 * ── 线程约束 ──────────────────────────────────────────────────────
 *   · CEF 初始化很慢（首次要下载 natives），**绝不能放在 Compose 主线程**
 *   · `executeJavaScript` 的回调在 CEF 线程，回传 UI 时自己切线程
 */
class JcefReaderBackend(
    /** CEF natives 安装目录；null = 用用户缓存目录 */
    private val installDir: File? = null,
    /** 本地 JS 桥脚本（注入到每个页面） */
    private val injectScripts: List<String> = emptyList()
) : ReaderBackend {

    override val kind: ReaderBackendKind = ReaderBackendKind.CHROMIUM

    override val capabilities = ReaderCapabilities(
        richRendering = true,
        editing = false,        // 编辑仍走 Compose 侧（Tiptap 未接入）
        selection = true,
        highlight = true,
        images = true,
        math = true,
        footnotes = true,
        epub = true
    )

    @Volatile override var currentDocId: String? = null
        private set

    private var app: CefApp? = null
    private var client: CefClient? = null
    private var browser: CefBrowser? = null

    /** JCEF 的 AWT 组件；Compose 侧用 SwingPanel 承载它 */
    @Volatile var uiComponent: java.awt.Component? = null
        private set

    /** JS → Kotlin 的选区回调 */
    @Volatile var onSelection: ((DomSelection) -> Unit)? = null

    /** 最近一次收到的原始选区 JSON（诊断用） */
    @Volatile var lastRawSelection: String? = null
        private set

    private val ready = CountDownLatch(1)
    private val disposed = AtomicBoolean(false)

    /** 初始化 CEF（**阻塞**，必须在线程池里调） */
    fun initialize(timeoutSec: Long = 300): Boolean {
        val dir = installDir ?: defaultInstallDir()
        dir.mkdirs()
        val builder = CefAppBuilder()
        builder.setInstallDir(dir)
        // ★ 关键：windowed 模式必须显式关掉 OSR
        builder.getCefSettings().windowless_rendering_enabled = false
        builder.setAppHandler(object : MavenCefAppHandlerAdapter() {
            override fun stateHasChanged(state: CefAppState?) {
                if (state == CefAppState.TERMINATED) disposed.set(true)
            }
        })
        // 不添加任何自定义 Chromium flag

        val a = builder.build()
        app = a
        val c = a.createClient()
        client = c

        // JS 桥：页面调 window.cefQuery({request: json, ...}) 时进这里
        val router = CefMessageRouter.create()
        router.addHandler(object : CefMessageRouterHandlerAdapter() {
            override fun onQuery(
                browser: CefBrowser?,
                frame: CefFrame?,
                queryId: Long,
                request: String?,
                persistent: Boolean,
                callback: CefQueryCallback?
            ): Boolean {
                lastRawSelection = request
                selectionParser?.let { parse ->
                    runCatching { parse(request.orEmpty()) }.getOrNull()?.let { sel ->
                        onSelection?.invoke(sel)
                    }
                }
                callback?.success("ok")
                return true
            }
        }, true)
        c.addMessageRouter(router)

        // 焦点处理（官方示例要求，缺了会拿不到键盘）
        c.addFocusHandler(object : CefFocusHandlerAdapter() {
            override fun onGotFocus(b: CefBrowser?) {
                b?.setFocus(true)
            }
        })

        val b = c.createBrowser("about:blank", false, false)
        browser = b
        uiComponent = b.uiComponent
        ready.countDown()
        return true
    }

    /** 选区 JSON 解析器（由上层注入，避免这里依赖具体格式） */
    @Volatile var selectionParser: ((String) -> DomSelection?)? = null

    override fun load(docId: String, source: String, baseDir: String?) {
        val b = browser ?: error("JCEF 未初始化")
        currentDocId = docId
        b.loadURL(source)
        // 注入桥脚本（等页面加载完）
        injectScripts.forEach { js ->
            Thread {
                Thread.sleep(1200)
                b.executeJavaScript(js, "", 0)
            }.start()
        }
    }

    override fun evaluate(script: String, onResult: (String?) -> Unit) {
        val b = browser
        if (b == null) { onResult(null); return }
        // executeJavaScript 自带返回值是异步的，用 cefQuery 传回太绕；
        // 这里用「注入一段把结果写进 document.title」的约定由上层读取 —— 见 evaluateText
        b.executeJavaScript(script, b.url ?: "", 0)
        onResult(null)
    }

    /**
     * 需要拿返回值时用这个：把 JS 结果写进 `document.title`，
     * 由 `CefDisplayHandler.onTitleChange` 侧读走。
     */
    fun evaluateText(script: String, timeoutMs: Long = 4000): String? {
        val b = browser ?: return null
        val latch = CountDownLatch(1)
        val result = AtomicReference<String?>(null)
        titleWaiter = { t -> result.set(t); latch.countDown() }
        b.executeJavaScript(
            "(function(){ try { var r = $script; document.title = 'SMRES:' + String(r); } " +
                "catch(e) { document.title = 'SMERR:' + e.message; } })()",
            "", 0
        )
        latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        titleWaiter = null
        return result.get()
    }

    @Volatile private var titleWaiter: ((String) -> Unit)? = null

    /** 供 CefDisplayHandler 调用：标题变化时回调 */
    fun dispatchTitle(title: String) {
        titleWaiter?.invoke(title)
    }

    override fun selectionToOffsets(sel: DomSelection): SelectionOffsets {
        // JS 侧已经按码点算好；这里做一次自检（文本长度必须对得上）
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
        val b = browser ?: return
        val json = marks.joinToString(",") { m ->
            """{"s":${m.startCodepoint},"e":${m.endCodepoint},"c":"${m.color}"}"""
        }
        b.executeJavaScript("window.smApplyHighlights && window.smApplyHighlights([$json]);", "", 0)
    }

    override fun clearHighlights() {
        browser?.executeJavaScript("window.smClearHighlights && window.smClearHighlights();", "", 0)
    }

    override fun scrollToCodepoint(offset: Int) {
        browser?.executeJavaScript("window.smScrollTo && window.smScrollTo($offset);", "", 0)
    }

    override fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        runCatching { browser?.close(true) }
        runCatching { CefApp.getInstance().dispose() }
        app = null
        client = null
        browser = null
        uiComponent = null
    }

    companion object {
        /** 默认 natives 目录：%LOCALAPPDATA%\SuperMemoKotlin\cef */
        fun defaultInstallDir(): File {
            val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
                ?: System.getProperty("user.home")
            return File(base, "SuperMemoKotlin/cef")
        }
    }
}

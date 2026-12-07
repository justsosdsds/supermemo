package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.awt.ComposePanel
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.reader.jcef.JcefReaderBackend
import com.supermemo.reader.jcef.ReaderStatus
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import java.awt.Dimension
import java.awt.Point
import java.io.File
import javax.swing.JFrame
import javax.swing.JWindow
import javax.swing.SwingUtilities

/**
 * 一次阅读会话：把 JCEF 后端、当前元素、阅读点、选区工具条串起来。
 *
 * ── 章节切换 ──────────────────────────────────────────────────
 *   · 轮询 `controller.currentSlot`，变化就切
 *   · **复用同一个 CefBrowser**（只 loadURL，不重建）
 *   · `generation` 计数防竞态：快速连点时，旧页面的 load 事件不会覆盖新页面
 *
 * ── 阅读点 ────────────────────────────────────────────────────
 *   · 切走前从页面取 `smTopCodepoint()`，用 `putReadPoint` 落盘
 *   · 切回来后用 `smScrollTo(cp)` 恢复
 *
 * ── 选区工具条 ────────────────────────────────────────────────
 *   · 重量级 JCEF 会盖住轻量 Compose 浮层，所以用一个独立 `JWindow`
 *   · 位置来自页内桥上报的选区矩形
 */
internal class ReaderSession(
    private val controller: AppController,
    private val backend: JcefReaderBackend,
    private val frame: JFrame
) {
    @Volatile private var running = true

    /** 每次切换 +1；异步回调据此判断是否已过期 */
    @Volatile private var generation = 0

    @Volatile private var currentSlot = -1

    /** 已请求但尚未加载完成的目标槽位（竞态判定用） */
    @Volatile private var pendingSlot = -1

    // ── 压测/诊断用的可观测点 ──────────────────────────────────
    /** 最近一次**成功加载完成**的槽位（0 = 还没有） */
    @Volatile var lastLoadedSlot: Int = 0
        private set

    /** 加载完成次数（用于确认每次切换都真的走完了加载） */
    @Volatile var loadedCount: Long = 0
        private set

    /** 加载失败/被竞态丢弃的次数 */
    @Volatile var droppedCount: Long = 0
        private set

    /** CefBrowser 实例身份（压测用来确认**没有重建浏览器**） */
    val browserIdentity: Int get() = System.identityHashCode(backend.browserOrNull())

    /** 本会话里打开的文档（槽位 → 临时文件） */
    private val docs = mutableMapOf<Int, String>()

    private var popup: JWindow? = null

    fun start() {
        // 页面缩放：倍率一变就应用到当前页面（并且每次加载后要重新应用，
        // 因为 Chromium 的 zoom 是按「域」记的，file: 页切换后不一定保留）
        controller.onAppZoomChanged = { f ->
            runCatching { backend.setZoomFactor(f) }
        }
        controller.onThemeChanged = {
            runCatching { backend.setReaderDark(controller.isDarkTheme) }
        }
        // 工具栏「目录」按钮 → 展开/收起页面侧栏
        controller.onToggleToc = { toggleToc() }
        // 工具栏「区域摘录」→ 进入页面框选模式
        controller.onStartRegionMode = { runCatching { backend.startRegionMode() } }
        controller.onDebugRegionDrag = { ax, ay, bx2, by2 ->
            runCatching { backend.dispatchRegionDrag(ax, ay, bx2, by2) }
        }
        // 折页
        controller.onFoldMode = { on -> runCatching { backend.setFoldMode(on) } }
        controller.onUnfoldAll = { runCatching { backend.unfoldAll() } }
        controller.onApplyFolds = { json -> runCatching { backend.applyFolds(json) } }
        controller.onAutoFold = { text -> runCatching { backend.foldByText(text) } }
        backend.onFoldChanged = { payload -> controller.handleFoldChanged(payload) }
        backend.onBandFoldChanged = { payload -> controller.handleBandFoldChanged(payload) }
        backend.onBandUnfolded = { payload -> controller.handleBandUnfolded(payload) }
        backend.onBandToggled = { payload -> controller.handleBandToggled(payload) }
        backend.onBandDeleted = { payload -> controller.handleBandDeleted(payload) }
        controller.onFoldBandState = { page, ry, rh, folded ->
            runCatching { backend.foldBand(page, ry, rh, folded) }
        }
        controller.onFoldBand = { page, ry, rh -> runCatching { backend.foldBand(page, ry, rh) } }
        controller.onRefreshRegions = {
            runCatching { applyRegionMarkers(currentSlot) }
        }
        backend.onRegionExtract = { payload -> controller.handleRegionExtract(payload) }
        backend.onGotoRegionSlot = { target ->
            SwingUtilities.invokeLater { runCatching { controller.selectSlot(target) } }
        }
        backend.onRegionCancel = { controller.setStatus("已取消区域摘录") }
        backend.onRegionFail = { reason -> controller.setStatus("区域摘录失败：$reason", StatusLevel.WARN) }
        // 选区 → 控制器
        backend.onSelection = { sel ->
            SwingUtilities.invokeLater {
                controller.onBrowserSelection(sel)
                showSelectionPopup()
            }
        }
        backend.onSelectionCleared = {
            SwingUtilities.invokeLater {
                controller.clearBrowserSelection()
                hideSelectionPopup()
            }
        }

        // 阅读位置回报 → 落盘
        backend.onReading = { info -> handleReading(info) }

        // 目录侧栏点了某一项 → 在当前元素里移动（不切槽位）
        backend.onGotoChapter = { itemId ->
            jumpToc(itemId)
        }

        // 高亮变化 → 重画当前页
        controller.onHighlightsChanged = { slot ->
            if (slot == currentSlot) applyHighlightsToPage(slot)
        }

        // 槽位轮询
        val t = Thread {
            while (running) {
                val s = runCatching { controller.currentSlot }.getOrDefault(-1)
                if (s > 0 && s != currentSlot) {
                    switchTo(s)
                }
                runCatching { Thread.sleep(120) }
            }
        }
        t.isDaemon = true
        t.name = "reader-slot-watch"
        t.start()

        // 首次加载
        val s0 = runCatching { controller.currentSlot }.getOrDefault(0)
        if (s0 > 0) switchTo(s0)
    }

    /** 切到某个槽位：保存旧阅读点 → 写新文档 → 加载 → 恢复阅读点 */
    private fun switchTo(slot: Int) {
        val previous = currentSlot
        if (previous > 0 && previous != slot) {
            saveReadPoint(previous)
        }

        generation += 1
        val myGen = generation
        pendingSlot = slot
        currentSlot = slot

        // 内容快照必须在调用线程拿（Compose state 读取安全）
        val html = runCatching { controller.bodyHtml }.getOrDefault("")
        val docId = "slot:$slot"

        Thread {
            val page = writeDoc(slot, html)
            SwingUtilities.invokeLater {
                if (myGen != generation) {
                    droppedCount += 1          // 已被更新的切换取代（竞态保护生效）
                    return@invokeLater
                }
                if (page == null) {
                    droppedCount += 1
                    controller.readerStatusText = "元素 $slot 无正文"
                    return@invokeLater
                }
                docs[slot] = page
                backend.load(docId, page, controller.collectionPath)
                // 高亮与阅读点的应用交给 onPageLoaded()（由真实 LOADED 事件驱动），
                // 这里不再用固定延迟猜时间。
            }
        }.apply { isDaemon = true; name = "reader-switch" }.start()
    }

    /**
     * 把正文写成临时 HTML（带高亮样式 + 基线 CSS）。
     *
     * **两种文档来源**：
     *   1. 普通元素：正文就是 HTML，写临时文件
     *   2. EPUB 原文 Topic：正文只有一个引用标记
     *      `<div data-sm-source="src1/ch1" data-sm-page="pages/ch1.xhtml"></div>`
     *      → 直接加载 `sources/src1/pages/ch1.xhtml`，**不复制、不改写原文**
     */
    private fun writeDoc(slot: Int, html: String): String? {
        if (html.isBlank()) return null

        // 先看是不是原文引用
        resolveSourcePage(html)?.let { return it }

        return runCatching {
            val dir = File(System.getProperty("java.io.tmpdir"), "sm19-reader")
            dir.mkdirs()
            val f = File(dir, "slot_$slot.html")
            f.writeText(
                withReaderChrome(paragraphizeIfPlainText(resolveRegionImages(html))),
                Charsets.UTF_8
            )
            "file:///" + f.absolutePath.replace('\\', '/')
        }.getOrNull()
    }

    /**
     * 解析 `data-sm-source` / `data-sm-page` 标记，返回原文页的 file URL。
     * 找不到或文件不存在时返回 null（退回普通 HTML 渲染）。
     */
    private fun resolveSourcePage(html: String): String? {
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return null
        // 标记形状：data-sm-source="src1/ch2"（源 id + 章 id）
        val ref = Regex("""data-sm-source\s*=\s*"([^"]+)"""").find(html)?.groupValues?.get(1)
            ?: return null
        val srcId = ref.substringBefore('/')
        val chapterId = ref.substringAfter('/', "")
        if (srcId.isBlank()) return null

        val page = Regex("""data-sm-page\s*=\s*"([^"]+)"""").find(html)?.groupValues?.get(1)

        // page 可能带 #锚点；没写 page 时按约定推 pages/<章 id>.xhtml
        val pagePath = (page ?: if (chapterId.isNotBlank()) "pages/$chapterId.xhtml" else return null)
            .substringBefore('#')

        val f = File(File(File(root, "sources"), srcId), pagePath)
        if (!f.exists()) return null
        return "file:///" + f.absolutePath.replace('\\', '/')
    }

    /**
     * 把区域摘录里的 `data-sm-region="src1/regions/x.png"` 换成绝对 file:// URL。
     *
     * 为什么要换：子元素正文是普通 HTML，会被写到 %TEMP%/slot_N.html 再加载，
     * 相对路径以临时目录为基准必然找不到图。正文里存**相对集合的路径**
     * （而不是绝对路径）是为了让集合能整体搬走 / 恢复；
     * 绝对 URL 只在渲染这一刻算出来。
     */
    private fun resolveRegionImages(html: String): String {
        if (!html.contains("data-sm-region")) return html
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return html
        val base = File(root, "sources").absolutePath.replace('\\', '/')
        val out = StringBuilder(html.length + 256)
        var i = 0
        while (i < html.length) {
            val idx = html.indexOf("data-sm-region=\"", i)
            if (idx < 0) { out.append(html, i, html.length); break }
            val vStart = idx + "data-sm-region=\"".length
            val vEnd = html.indexOf('"', vStart)
            if (vEnd < 0) { out.append(html, i, html.length); break }
            // 把这段"data-sm-region=..."整体换成 src="file:///..."
            val rel = html.substring(vStart, vEnd)
            // 回退到属性名之前，丢掉 data-sm-region 前缀
            val attrStart = idx
            out.append(html, i, attrStart)
            out.append("src=\"file:///").append(base).append('/').append(rel).append("\"")
            i = vEnd + 1
        }
        return out.toString()
    }

    /** 注入阅读样式：保证高亮、图片、表格在阅读区里好看且不越界 */
    /**
     * 裸文本 → 段落化。
     *
     * 为什么需要：普通 Topic 的正文常常是**纯文本**（没有 <p>）。
     * 这样的页面里 fold.js 的 collectBlocks() 收集到 0 个块，
     * 折叠功能整体失效（实测：console 报 `[FOLD] blocks=0`）。
     * 这里把裸文本按空行/换行包成 <p>，既让折叠可用，
     * 又不改变文本内容（textContent 只多出换行，码点偏移规则不受影响 ——
     * 因为纯文本元素本来就没有原文页锚点）。
     */
    private fun paragraphizeIfPlainText(html: String): String {
        val lower = html.lowercase()
        // 已含块级标签就不动
        if (Regex("<(p|div|section|article|li|h[1-6]|table|blockquote|pre)[\\s>]").containsMatchIn(lower)) {
            return html
        }
        // 纯文本：按空行分段
        val text = html.replace("\r\n", "\n")
        if (!text.contains('\n')) {
            return if (text.isBlank()) html else "<p>" + text.trim() + "</p>"
        }
        val paras = text.split(Regex("\n\\s*\n"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }
        if (paras.isEmpty()) return html
        return paras.joinToString("\n") { "<p>" + it.replace("\n", "<br/>") + "</p>" }
    }

    private fun withReaderChrome(html: String): String {
        val style = """
<style id="sm-reader-style">
  html, body { max-width: 100%; overflow-x: hidden; }
  img, svg, video { max-width: 100%; height: auto; }
  table { max-width: 100%; }
  .highlight, span.highlight { background: #ffe082 !important; border-radius: 2px; }
  ::selection { background: #90caf9; }
  body { -webkit-user-select: text; user-select: text; }
</style>
""".trimIndent()

        // 有 <head> 就插进去，否则包一层
        return if (html.contains("<head", ignoreCase = true)) {
            html.replaceFirst(
                Regex("<head[^>]*>", RegexOption.IGNORE_CASE),
                "<head><meta charset=\"utf-8\">$style"
            )
        } else {
            "<html><head><meta charset=\"utf-8\">$style</head><body>$html</body></html>"
        }
    }

    /** 等待保存阅读点的槽位（-1 = 无） */
    @Volatile private var pendingSaveSlot = -1

    /**
     * 保存阅读点：让页面算出当前顶端码点并上报，
     * 真正的写盘在 [onReading] 回调里完成（异步链路，不能发完就立刻读值）。
     */
    private fun saveReadPoint(slot: Int) {
        if (slot <= 0) return
        if (runCatching { controller.writer }.getOrNull() == null) return
        val browser = runCatching { backend.browserOrNull() }.getOrNull() ?: return
        pendingSaveSlot = slot
        browser.executeJavaScript(
            """
            (function(){
              try {
                if (typeof window.cefQuery !== 'function') return;
                window.cefQuery({
                  request: JSON.stringify({
                    kind: 'reading',
                    slot: $slot,
                    top: (window.smTopCodepoint ? window.smTopCodepoint() : 0),
                    scrollTop: Math.round(window.scrollY || 0)
                  }),
                  onSuccess: function(){}, onFailure: function(){}
                });
              } catch(e) {}
            })()
            """.trimIndent(), "", 0
        )
    }

    /** 页面回报阅读位置 → 落盘 */
    private fun handleReading(info: JcefReaderBackend.ReadingInfo) {
        val want = pendingSaveSlot
        if (want <= 0 || info.slot != want) return
        pendingSaveSlot = -1
        val w = runCatching { controller.writer }.getOrNull() ?: return
        runCatching {
            com.supermemo.reader.saveReadPoint(
                w, info.slot,
                com.supermemo.reader.ReadPoint(
                    start = info.top, length = 0, component = 1, scrollTop = info.scrollTop
                )
            )
            println("[READPT] slot=" + info.slot + " top=" + info.top + " scroll=" + info.scrollTop)
        }
    }

    /**
     * 页面**真正**加载完成后调用（由 AppShell 在收到 LOADED 时触发）。
     * 应用高亮 + 恢复阅读点；带一次重试，防桥脚本注入时序。
     */
    fun onPageLoaded() {
        val slot = currentSlot
        if (slot <= 0) return
        lastLoadedSlot = slot
        loadedCount += 1
        val gen = generation
        applyHighlightsToPage(slot)
        val anchor = pendingAnchor
        pendingAnchor = null
        if (anchor.isNullOrBlank()) {
            restoreReadPoint(slot)
        } else {
            // 跨页跳到某个小节：等桥脚本就绪后滚过去，**不要**恢复阅读点（会打架）
            val a = anchor
            Thread {
                runCatching { Thread.sleep(600) }
                SwingUtilities.invokeLater { runCatching { backend.scrollToAnchor(a) } }
            }.apply { isDaemon = true }.start()
        }
        // 每次加载完都重新应用缩放（Chromium 的 zoom 不保证跟着新文档走）
        runCatching { backend.setZoomFactor(controller.appZoom) }
        // 阅读区深色：跟随应用主题（深色主题 → 页面也用深色）
        runCatching { backend.setReaderDark(controller.isDarkTheme) }
        // 目录侧栏：每次加载完重新发布（章节列表来自 manifest）
        publishToc(slot)
        // PDF：页面只是壳，需要把 PDF.js 阅读器装进去（按需渲染）
        if (sourceKindOf(slot) == com.supermemo.core.SourceKind.PDF) {
            runCatching { backend.installPdfViewer() }
        }
        // 已摘录区域的彩色边框
        applyRegionMarkers(slot)
        // 已保存的折页状态
        controller.applySavedFolds()
        // PDF 的页是异步创建的：折叠必须等 PDF.js 就绪后再应用，
        // 否则 smPdfFoldBand 找不到页面对象（实测：页面不会被压缩）
        if (sourceKindOf(slot) == com.supermemo.core.SourceKind.PDF) {
            Thread {
                runCatching { Thread.sleep(2200) }
                SwingUtilities.invokeLater { controller.applySavedBands() }
            }.apply { isDaemon = true }.start()
        } else {
            controller.applySavedBands()
        }
        // 页面重载会丢掉折叠模式（JS 环境是新的），这里恢复
        if (controller.foldModeOn) runCatching { backend.setFoldMode(true) }
        handlePendingJump(slot)
        // 桥脚本注入有几百毫秒延迟，重试一次
        Thread {
            runCatching { Thread.sleep(900) }
            if (gen == generation && slot == currentSlot) {
                applyHighlightsToPage(slot)
            }
        }.apply { isDaemon = true; name = "reader-reapply" }.start()
    }

    /**
     * 加载任意本地 HTML（诊断/还原度对照用）。
     * 不走槽位，直接让浏览器打开一个文件。
     */
    fun loadExternal(url: String) {
        generation += 1
        val myGen = generation
        pendingSlot = -1
        // 关键：把 currentSlot 同步成 controller 当前槽位，
        // 否则槽位轮询线程会立刻判定「槽位变了」并切回来，外部页面根本显示不出来。
        currentSlot = runCatching { controller.currentSlot }.getOrDefault(-1)
        SwingUtilities.invokeLater {
            if (myGen != generation) return@invokeLater
            backend.load("external", url, null)
        }
    }

    /**
     * 处理「跳回原文」：若 [AppController.pendingJumpTo] 指向刚加载的槽位，
     * 就把对应码点区间选中并滚动过去。
     */
    private fun handlePendingJump(slot: Int) {
        val pend = runCatching { controller.pendingJumpTo }.getOrNull() ?: return
        if (pend.first != slot) return
        val (from, to) = pend.second
        controller.pendingJumpTo = null
        val b = backend.browserOrNull() ?: return
        // 延迟一点，等页面布局完成（与阅读点恢复同样的时序问题）
        b.executeJavaScript(
            "(function(){[400,1100].forEach(function(d){setTimeout(function(){" +
                "try{ window.smSelectRange && window.smSelectRange($from, $to); }catch(e){}" +
                "}, d);});})()",
            "", 0
        )
        println("[JUMP] 已下发跳转 slot=" + slot + " [" + from + "," + to + ")")
    }

    // ══════════════════════════════════════════════════════════════
    //  目录（整本书一个元素时，章节切换靠这里）
    // ══════════════════════════════════════════════════════════════

    /** 当前元素指向的原文 id / 章节 id（用于目录高亮与跳转） */
    @Volatile private var tocSrcId: String = ""
    @Volatile private var tocChapterId: String = ""

    /** 当前高亮的目录项 id（形如 t12 或 c3） */
    @Volatile private var tocCurrentId: String = ""

    /** 待跳转的页面内锚点：跨页跳转时加载完再滚过去 */
    @Volatile private var pendingAnchor: String? = null

    /** 当前元素对应的原文类型（PDF / IMAGE / EPUB / HTML），换元素时失效 */
    @Volatile private var kindSlot: Int = -1
    @Volatile private var kindValue: com.supermemo.core.SourceKind? = null

    /** 取当前元素原文的类型；取不到返回 null */
    private fun sourceKindOf(slot: Int): com.supermemo.core.SourceKind? {
        if (kindSlot == slot) return kindValue
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return null
        val html = runCatching { controller.bodyHtml }.getOrDefault("")
        val ref = com.supermemo.reader.SourceResolver.parseRef(html) ?: return null
        val kind = runCatching {
            com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
                .source(ref.first)?.kind
        }.getOrNull()
        kindSlot = slot
        kindValue = kind
        return kind
    }

    /** 目录是否已经发布过（同一本书不重复渲染，避免滚动位置被打回顶部） */
    @Volatile private var tocPublished: Boolean = false

    /** 上次发布的目录 JSON —— 页面重载后 JS 状态清零，用它重发 */
    @Volatile private var tocJsonCache: String = ""

    /** 目录高亮所属的槽位。换了元素才允许用标记里的章节覆盖 */
    @Volatile private var tocSlot: Int = -1

    /** 从正文标记里取章节 id（`data-sm-source="src1/ch2"` → ch2） */
    private fun chapterIdOf(html: String): String {
        val ref = Regex("""data-sm-source\s*=\s*"([^"]+)"""").find(html)
            ?.groupValues?.get(1) ?: return ""
        return ref.substringAfter('/', "")
    }

    /**
     * 把这本书的目录交给页面侧栏。
     *
     * **目录来源必须是 `manifest.toc`，不是 `manifest.chapters`。**
     *   实测教训：一本中文书的 spine 只有 2 个 XHTML（整本书压在一个大文件里），
     *   但它的 NCX 目录有 563 条，每条指向 `item1.xhtml#nav_point_N`。
     *   早先用 chapters 当目录 → 界面只显示 2 条，用户一眼看出不对。
     *
     * 目录条目 id 约定：
     *   `t<下标>` → manifest.toc[下标]
     *   `c<下标>` → manifest.chapters[下标]（书没有 NCX 时的退路）
     */
    private fun publishToc(slot: Int = currentSlot) {
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return
        val html = runCatching { controller.bodyHtml }.getOrDefault("")
        val ref = com.supermemo.reader.SourceResolver.parseRef(html)
        if (ref == null) {
            runCatching { backend.hideToc() }
            return
        }
        val srcId = ref.first
        val markerChapter = chapterIdOf(html)

        // 图片没有目录概念；PDF 的目录由页内 PDF.js 从 outline 生成后自己喂给面板。
        // 这两种情况都不要用 manifest 的（空）目录去覆盖，否则会显示
        // 「这本书没有可用的目录」并把内容挡住。
        when (sourceKindOf(slot)) {
            com.supermemo.core.SourceKind.IMAGE -> {
                runCatching { backend.hideToc() }
                return
            }
            com.supermemo.core.SourceKind.PDF -> {
                // 先收起，等 PDF.js 把 outline 送上来再展开由用户点开
                runCatching { backend.hideToc() }
                return
            }
            else -> { }
        }
        // 换了元素/换了书才重建目录；同一本书内翻页只更新高亮 ——
        // 否则每翻一次页列表都重新渲染，563 条的滚动位置会被打回顶部（实测）
        val newElement = tocSlot != slot || tocSrcId != srcId
        tocSrcId = srcId
        tocSlot = slot
        if (!newElement && tocPublished) {
            // 为什么重发整份 JSON 而不是只 update 高亮：
            //   跨页跳转会**重新加载页面**，新页面的 JS 状态是空的（smTocItems=[]），
            //   这时只调 smSetTocCurrent 会在空白页上渲染出「没有可用的目录」（实测 bug）。
            //   重发是幂等的，JS 侧还会保留滚动位置。
            val cur = tocCurrentId
            val cached = tocJsonCache
            SwingUtilities.invokeLater {
                runCatching {
                    if (cached.isNotEmpty() && cached != "[]") backend.setToc(cached, cur)
                    else backend.setTocCurrent(cur)
                }
            }
            return
        }
        if (newElement) {
            tocCurrentId = ""
            // 换元素时用标记里的章节做基准，否则「同页」判断永远失败
            tocChapterId = markerChapter
        }

        Thread {
            val payload = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
                val doc = lib.source(srcId) ?: return@runCatching "[]" to ""
                // 目录来自 manifest.toc（NCX/nav），不是 chapters ——
                // 有的书 spine 只有 2 个文件，但 NCX 有几百条指向页内锚点
                val toc = lib.tocOf(srcId)
                val entries: List<Triple<String, String, Int>>    // id, title, depth
                entries = if (toc.isNotEmpty()) {
                    toc.mapIndexed { i, t ->
                        Triple("t$i", t.title.ifBlank { t.chapterId }, t.depth)
                    }
                } else {
                    doc.chapters.mapIndexed { i, ch ->
                        Triple("c$i", ch.title.ifBlank { ch.id }, ch.depth)
                    }
                }
                if (entries.size <= 1) return@runCatching "[]" to ""

                // 换元素时，高亮定位到「标记所指章节」对应的第一个目录项
                val wanted = if (newElement || tocCurrentId.isBlank()) {
                    if (toc.isNotEmpty()) {
                        val idx = toc.indexOfFirst { it.chapterId == markerChapter }
                        if (idx >= 0) "t$idx" else ""
                    } else {
                        val idx = doc.chapters.indexOfFirst { it.id == markerChapter }
                        if (idx >= 0) "c$idx" else ""
                    }
                } else tocCurrentId

                val json = buildString {
                    append('[')
                    entries.forEachIndexed { i, e ->
                        if (i > 0) append(',')
                        append("{\"id\":\"").append(jsEscape(e.first)).append("\",")
                        append("\"title\":\"").append(jsEscape(e.second)).append("\",")
                        append("\"depth\":").append(e.third).append('}')
                    }
                    append(']')
                }
                json to wanted
            }.getOrDefault("[]" to "")
            val (json, wanted) = payload
            SwingUtilities.invokeLater {
                tocCurrentId = wanted
                tocPublished = json != "[]"
                if (json != "[]") tocJsonCache = json
                runCatching { backend.setToc(json, wanted) }
                println("[TOC] 发布 " + (json.count { it == '{' }) + " 条, 高亮=" + wanted)
            }
        }.apply { isDaemon = true; name = "toc-publish" }.start()
    }

    /** JSON 字符串转义（只处理最小必要集） */
    private fun jsEscape(s: String): String {
        val sb = StringBuilder(s.length + 8)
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
        return sb.toString()
    }

    /**
     * 点目录里的某一项：**不换槽位**，只移动阅读区的位置。
     *
     * 两种情况：
     *   · 目标在本页 → 直接 `scrollToAnchor`，不重载（保住阅读点/滚动位置）
     *   · 目标在别的页 → 加载该页，加载完再滚到锚点（`pendingAnchor`）
     */
    fun jumpToc(itemId: String) {
        if (itemId.isBlank()) return
        // PDF 目录项：id = p<页码>，交给页内的 PDF.js 滚动
        if (itemId.startsWith("p") && sourceKindOf(currentSlot) == com.supermemo.core.SourceKind.PDF) {
            val page = itemId.drop(1).toIntOrNull()
            if (page != null && page > 0) {
                tocCurrentId = itemId
                runCatching { backend.pdfGotoPage(page) }
                println("[PDF] 跳页 -> " + page)
                return
            }
        }
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return
        val ref = com.supermemo.reader.SourceResolver.parseRef(
            runCatching { controller.bodyHtml }.getOrDefault("")
        ) ?: return
        val srcId = ref.first

        Thread {
            val resolved = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
                val doc = lib.source(srcId) ?: return@runCatching null
                val toc = lib.tocOf(srcId)
                // 解析 id → (章节, 锚点)
                val chapterId: String
                val fragment: String
                val idx = itemId.drop(1).toIntOrNull() ?: return@runCatching null
                if (itemId.startsWith("t")) {
                    val node = toc.getOrNull(idx) ?: return@runCatching null
                    chapterId = node.chapterId
                    fragment = node.fragment
                } else {
                    val ch = doc.chapters.getOrNull(idx) ?: return@runCatching null
                    chapterId = ch.id
                    fragment = ""
                }
                val ch = doc.chapters.firstOrNull { it.id == chapterId }
                    ?: return@runCatching null
                val f = File(File(File(File(root), "sources"), srcId), ch.renderPath)
                if (!f.isFile) return@runCatching null
                Triple(chapterId, fragment, f)
            }.getOrNull()

            if (resolved == null) {
                println("[TOC] 无法定位目录项: " + itemId)
                return@Thread
            }
            val (chapterId, fragment, page) = resolved
            SwingUtilities.invokeLater {
                tocCurrentId = itemId
                if (chapterId == tocChapterId && fragment.isNotBlank()) {
                    // 同页：只滚动
                    runCatching { backend.scrollToAnchor(fragment) }
                    runCatching { backend.setTocCurrent(itemId) }
                    println("[TOC] 同页滚动 -> #$fragment")
                } else {
                    tocChapterId = chapterId
                    pendingAnchor = fragment
                    val url = "file:///" + page.absolutePath.replace('\\', '/')
                    println("[TOC] 换页 -> $srcId/$chapterId#$fragment")
                    backend.load("book:$srcId:$chapterId:$fragment", url, controller.collectionPath)
                }
            }
        }.apply { isDaemon = true; name = "toc-jump" }.start()
    }

    /** 保留给旧调用点：按章节 id 跳（等价于在该章第一个目录项上跳） */
    fun switchChapter(chapterId: String) {
        Thread {
            val root = runCatching { controller.collectionPath }.getOrNull() ?: return@Thread
            val ref = com.supermemo.reader.SourceResolver.parseRef(
                runCatching { controller.bodyHtml }.getOrDefault("")
            ) ?: return@Thread
            val srcId = ref.first
            val id = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
                val doc = lib.source(srcId) ?: return@runCatching ""
                val toc = lib.tocOf(srcId)
                if (toc.isNotEmpty()) {
                    val i = toc.indexOfFirst { it.chapterId == chapterId }
                    if (i >= 0) "t$i" else ""
                } else {
                    val i = doc.chapters.indexOfFirst { it.id == chapterId }
                    if (i >= 0) "c$i" else ""
                }
            }.getOrDefault("")
            if (id.isNotBlank()) jumpToc(id)
        }.apply { isDaemon = true; name = "toc-switch" }.start()
    }

    /**
     * 在原页上画出「已摘录区域」的彩色边框。
     *
     * 数据来自 manifest 的 extra["regions"]（见 SourceLibraryImpl.addRegionMarker），
     * 坐标是比例，所以缩放/换设备后仍对齐。
     *
     * PDF 页面是异步创建的（PDF.js 要先建 .sm-pdf-page），所以延迟一点再画；
     * 时机不对画不上去也不会报错，下一次翻页/重载还会再试。
     */
    private fun applyRegionMarkers(slot: Int) {
        val root = runCatching { controller.collectionPath }.getOrNull() ?: return
        val html = runCatching { controller.bodyHtml }.getOrDefault("")
        val ref = com.supermemo.reader.SourceResolver.parseRef(html) ?: return
        val srcId = ref.first
        val isPdf = sourceKindOf(slot) == com.supermemo.core.SourceKind.PDF
        Thread {
            val json = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
                val list = lib.regionsOf(srcId)
                if (list.isEmpty()) return@runCatching ""
                val palette = listOf("#4fc3f7", "#ffb74d", "#81c784", "#ba68c8", "#e57373", "#ffd54f")
                buildString {
                    append('[')
                    list.forEachIndexed { i, m ->
                        if (i > 0) append(',')
                        append("{\"slot\":").append(m.slot)
                        append(",\"page\":").append(m.page)
                        append(",\"rx\":").append(m.rx)
                        append(",\"ry\":").append(m.ry)
                        append(",\"rw\":").append(m.rw)
                        append(",\"rh\":").append(m.rh)
                        append(",\"color\":\"").append(palette[i % palette.size]).append("\"")
                        append(",\"title\":\"区域摘录 #").append(m.slot).append("\"}")
                    }
                    append(']')
                }
            }.getOrDefault("")
            if (json.isBlank()) return@Thread
            if (isPdf) runCatching { Thread.sleep(1800) }
            SwingUtilities.invokeLater {
                runCatching { backend.showRegions(json) }
                println("[REGION] 已画 " + json.count { it == '{' } + " 个区域边框")
            }
        }.apply { isDaemon = true; name = "region-markers" }.start()
    }

    /** 工具栏「目录」按钮：展开/收起 */
    fun toggleToc() {
        runCatching { backend.toggleToc() }
    }

    // ══════════════════════════════════════════════════════════════
    //  原文定位
    // ══════════════════════════════════════════════════════════════

    /** 把该槽位已存的高亮画到页面上 */
    private fun applyHighlightsToPage(slot: Int) {
        if (slot <= 0) return
        val marks = runCatching { controller.highlightsOf(slot) }.getOrDefault(emptyList())
        val json = marks.joinToString(",") { m ->
            """{"s":${m.start},"e":${m.end},"c":"${m.color.replace("\"", "")}"}"""
        }
        backend.browserOrNull()?.executeJavaScript(
            "setTimeout(function(){ window.smApplyHighlights && window.smApplyHighlights([$json]); }, 80);",
            "", 0
        )
    }

    /**
     * 恢复阅读点。
     *
     * 两层保证：
     *   1. 按**码点**定位（跨不同视口尺寸也准），延迟 500ms 等布局完成；
     *   2. 再补一次按**滚动值**兜底（同一页同一视口下像素级准确）。
     * 各做两次，覆盖「首屏 layout 还没算完」的时序问题（实测会滚不动）。
     */
    private fun restoreReadPoint(slot: Int) {
        val rp = runCatching { controller.readingPointOf(slot) }.getOrNull() ?: return
        val cp = rp.first
        val scroll = rp.second
        if (cp <= 0 && scroll <= 0) return

        val b = backend.browserOrNull() ?: return
        val js = buildString {
            append("(function(){")
            if (cp > 0) {
                append("[500,1500].forEach(function(d){")
                append("setTimeout(function(){ try{ window.smScrollTo && window.smScrollTo($cp); }catch(e){} }, d);")
                append("});")
            }
            if (scroll > 0) {
                // 兜底：码点定位失效（或本来就只存了滚动值）时按像素恢复
                append("[900,1900].forEach(function(d){")
                append("setTimeout(function(){")
                append(" if ((window.scrollY||0) === 0) window.scrollTo(0, $scroll);")
                append("}, d);")
                append("});")
            }
            append("})();")
        }
        b.executeJavaScript(js, "", 0)
    }

    // ── 选区工具条 ─────────────────────────────────────────────

    private fun showSelectionPopup() {
        val sel = controller.selection ?: return
        if (sel.startChar >= sel.endChar) return
        val rect = backend.lastSelectionRect ?: return

        val f = frame
        val loc = f.locationOnScreen
        val centerInset = runCatching { backend.hostComponent?.locationOnScreen }.getOrNull()

        // 页面坐标 → 屏幕坐标
        val baseX = centerInset?.x ?: (loc.x + 280)
        val baseY = centerInset?.y ?: (loc.y + 120)
        val x = baseX + rect.x
        val y = baseY + rect.y + rect.h + 8

        val w = popup ?: JWindow(f).apply {
            val cp = ComposePanel()
            cp.setContent { SelectionActions(controller) }
            add(cp)
            popup = this
        }
        w.setSize(Dimension(430, 52))
        // 别超出屏幕右边
        val maxX = java.awt.Toolkit.getDefaultToolkit().screenSize.width - 440
        w.setLocation(Point(minOf(x, maxX).coerceAtLeast(0), y.coerceAtLeast(0)))
        w.isVisible = true
    }

    private fun hideSelectionPopup() {
        popup?.isVisible = false
    }

    fun shutdown() {
        running = false
        saveReadPoint(currentSlot)
        popup?.let { runCatching { it.dispose() } }
        popup = null
    }
}

/** 选区浮动工具条（放在 JWindow 里，避开 JCEF 的遮挡） */
@Composable
internal fun SelectionActions(controller: AppController) {
    val colors = AppTheme.colors
    val sel = controller.selection ?: return
    Row(
        Modifier.background(colors.surface).padding(horizontal = Sp.s, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(Sp.xs),
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically
    ) {
        Text(
            "选中 ${sel.text.codePointCount(0, sel.text.length)} 字",
            fontSize = 10.sp,
            color = colors.textSecondary
        )
        SmallAction("Extract") { controller.extractSelection() }
        SmallAction("Cloze") { controller.clozeSelection() }
        SmallAction("高亮", Color(0xFFF9A825)) { controller.highlightSelection() }
        SmallAction("笔记") { controller.notesVisible = true }
        Text(
            "${sel.startChar}–${sel.endChar}",
            fontSize = 9.sp,
            color = colors.textDisabled
        )
    }
}

@Composable
private fun SmallAction(label: String, tint: Color? = null, onClick: () -> Unit) {
    val colors = AppTheme.colors
    androidx.compose.material.Button(
        onClick = onClick,
        modifier = Modifier.padding(0.dp),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(
            horizontal = 10.dp, vertical = 4.dp
        ),
        colors = androidx.compose.material.ButtonDefaults.buttonColors(
            backgroundColor = tint ?: colors.primary
        ),
        elevation = null
    ) {
        Text(label, fontSize = 10.sp, color = Color.White)
    }
}

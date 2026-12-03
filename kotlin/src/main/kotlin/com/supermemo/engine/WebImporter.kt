package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.TxScope2
import com.supermemo.core.WebArticle
import com.supermemo.core.WebImportReport
import com.supermemo.core.WebImportRequest
import com.supermemo.core.WebImporter
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Web Import —— 网页抓取 + 建元素（M 模块）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 转译来源（Pascal 侧只有「导入方向」的证据，抓取方向是新写的）：
 *   · `uBrImp.pas`   …… 批量导入窗口：文档清单 → 模式（text/link/html/parse/images/ignore）
 *                        → `smbatchimp.ImportDocuments` 一次性建元素；标题用
 *                        `DocumentTitleOf`（`<title>` → `<h1>` → 文件名）。
 *   · `uWebDlg.pas`  …… 「Web articles available」清单 → 勾选 → Import pages。
 *                        原版这两张表都从 **IE 标签页**采集文章，本版没有浏览器进程通道，
 *                        所以改成「用户给 URL / 本地 HTML → 抓取预览 → 确认导入」。
 *   · `smbatchimp.pas` …… 两阶段落盘（本模块复用 `CollectionWriter.transaction`）。
 *
 * ── 与原版的差异（如实记录，不假装）───────────────────────────────────────
 *   1. **抓取是新增能力**：原版没有 HTTP 客户端（它读 IE 已打开的标签页）。这里用
 *      JDK 自带 `HttpURLConnection`，超时 15 秒，UA 伪装成浏览器；**不新增任何依赖**。
 *   2. **正文清洗是启发式**：去掉 script/style/nav/aside/header/footer 等，再取
 *      `<article>`（够长时）或「文字最多的 `<div>/<section>/<main>`」。原版用 IE 的
 *      DOM 取正文，规则不可考，所以这里明说：**行为近似，字节不同**。
 *   3. **正文写入方式**：`TxScope.createElement` 把正文原样写进 Text 注册表；
 *      `elements/<slot>.HTM` 用 `TxScope2.putElementHtml` 在**同一个事务**里写
 *      （H 模块的 Import 是提交后补写，因为它要二次转换段落；本模块的正文本来就是
 *      HTML，必须原样落盘，不能过 `BodyToElementHtml`）。
 *   4. `WebImportRequest.downloadImages` 需要图片注册表 + `registry/Image.*` 写接口，
 *      当前 `TxScope` 没有；**不假装支持**：为 true 时只在 messages 里说明未实现，
 *      正文里的 `<img>` 原样保留（不下载、不改写）。
 *   5. 原版网页导入建出的 Topic **不进学习队列**（`smbatchimp` 注释：新 Topic 不排程）；
 *      本版 `createElement` 会按 `smwrite.QueueAfterAddingSlot` 把新元素补进
 *      `priority.sub`（与 A 模块的既有语义一致），因此**会**在队列里。这是 A 层的
 *      既定行为，不是本模块偷偷加的。
 *
 * ── 测试约定 ──────────────────────────────────────────────────────────────
 *   · 测试**绝不联网**：用 [fetchFromString] / [fetchFromBytes]（纯解析）或
 *     `file:` URL / 本地路径（[fetch] 会走本地文件分支，不碰 socket）。
 *   · 需要「网络失败」用例时用一个必然连不上的本地端口（127.0.0.1:1）。
 */
class WebImportService(private val writer: CollectionWriter) : WebImporter {

    // ══════════════════════════════════════════════════════════════════════
    //  抓取（不写盘，给预览用）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 抓一个 URL 并做正文清洗（预览用）。网络/解析任何一步失败都返回 null，**不抛异常**。
     *
     * 支持三种来源：
     *   · `http(s)://…`  真正的 HTTP GET（15 秒超时）
     *   · `file:///…`    本地文件（测试用；不联网）
     *   · 普通路径        本地文件（同上）
     */
    override fun fetch(url: String): WebArticle? = fetch(url, extractMainText = true)

    /** 同 [fetch]，但可以选「只取正文」还是「原样 HTML」。 */
    fun fetch(url: String, extractMainText: Boolean): WebArticle? = try {
        val loaded = load(url)
        if (loaded == null) null else articleFromBytes(loaded.first, url, loaded.second, extractMainText)
    } catch (e: Throwable) {
        // 契约要求「抓不到返回 null」：DNS 失败 / 超时 / 证书 / IO 全在这里收口
        if (e is InterruptedException) Thread.currentThread().interrupt()
        null
    }

    /**
     * 从内存里的 HTML 字符串建文章（**测试入口，不联网**）。
     *
     * @param url 只用于回填 [WebArticle.url]，不参与 IO
     */
    fun fetchFromString(
        html: String,
        url: String = "about:local",
        extractMainText: Boolean = true
    ): WebArticle? = articleFromText(html, url, extractMainText)

    /**
     * 从内存里的字节建文章（**测 GBK/GB2312 编码用，不联网**）。
     * 编码识别与真实抓取完全同一条路径（[decodeHtml]）。
     */
    fun fetchFromBytes(
        bytes: ByteArray,
        url: String = "about:local",
        contentType: String? = null,
        extractMainText: Boolean = true
    ): WebArticle? = articleFromBytes(bytes, url, contentType, extractMainText)

    // ══════════════════════════════════════════════════════════════════════
    //  抓取 + 建元素（整批一个事务）
    // ══════════════════════════════════════════════════════════════════════

    override fun importWeb(req: WebImportRequest): WebImportReport {
        if (!writer.loaded) {
            return WebImportReport(
                ok = false,
                fetched = 0,
                created = 0,
                failed = req.urls,
                newSlots = emptyList(),
                messages = listOf("collection is not loaded: ${writer.root}")
            )
        }
        val urls = req.urls.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (urls.isEmpty()) {
            return WebImportReport(false, 0, 0, emptyList(), emptyList(), listOf("no URL given"))
        }

        // 1) 先把所有 URL 抓完（不碰集合）；失败的进 failed，成功的一起进事务
        val failed = ArrayList<String>()
        val articles = ArrayList<WebArticle>(urls.size)
        for (url in urls) {
            val a = fetch(url, req.extractMainText)
            if (a == null) failed += url else articles += a
        }
        return importFetched(
            parentSlot = req.parentSlot,
            articles = articles,
            makeTopic = req.makeTopic,
            downloadImages = req.downloadImages,
            failed = failed,
            requested = urls.size
        )
    }

    /**
     * 用**已经抓好的文章**建元素 —— 事务语义与 [importWeb] 完全一样。
     *
     * 存在的意义：UI 的「先预览、再确认」流程里，写盘必须写**用户看到的那几篇**，
     * 不能重新抓一遍（网络内容随时会变，重复抓还会翻倍耗时）。
     *
     * @param articles   预览里用户勾选保留的文章
     * @param failed     抓取阶段失败的 URL（原样回填进报告）
     * @param requested  原始 URL 数（只用于 messages 里的「N/M」）
     */
    fun importFetched(
        parentSlot: Int,
        articles: List<WebArticle>,
        makeTopic: Boolean = true,
        downloadImages: Boolean = false,
        failed: List<String> = emptyList(),
        requested: Int = articles.size + failed.size
    ): WebImportReport {
        if (!writer.loaded) {
            return WebImportReport(
                ok = false,
                fetched = 0,
                created = 0,
                failed = failed,
                newSlots = emptyList(),
                messages = listOf("collection is not loaded: ${writer.root}")
            )
        }
        val messages = ArrayList<String>()
        if (failed.isNotEmpty()) {
            messages += "${failed.size}/$requested URL(s) could not be fetched " +
                "(recorded in failed; no exception thrown)"
        }
        if (articles.isEmpty()) {
            messages += "nothing to import"
            return WebImportReport(false, 0, 0, failed, emptyList(), messages)
        }

        // 2) 父元素：0 = 集合根（第一个活元素），与 H 模块的 Import 同口径
        val parent = resolveParent(parentSlot)
        if (parent <= 0) {
            messages += "invalid parent slot $parentSlot " +
                "(must be a live element, or 0 = collection root)"
            return WebImportReport(false, articles.size, 0, failed, emptyList(), messages)
        }

        if (downloadImages) {
            messages += "downloadImages=true was not performed: the image registry writer " +
                "(registry/Image.*) is not part of TxScope; <img> tags are kept as-is"
        }

        val type = if (makeTopic) ElementType.TOPIC else ElementType.ITEM
        val slots: List<Int> = try {
            // 3) 整批一个事务：任何一步抛异常 → 整批回滚（TxScopeImpl.discard）
            writer.transaction {
                val created = ArrayList<Int>(articles.size)
                for (a in articles) {
                    val slot = createElement(parent, type, a.title, a.html)
                    if (slot <= 0) {
                        error("createElement returned slot $slot for \"${a.title}\"")
                    }
                    // 原版批量导入用 DerivedSetRepetitionsQuiet 给新元素写 1
                    putRepetitions(slot, 1)
                    // 正文显示缓存：同一事务里原样写，避免 BodyToElementHtml 二次转换
                    if (this is TxScope2) putElementHtml(slot, a.html)
                    created += slot
                }
                created
            }
        } catch (e: Exception) {
            messages += "batch rolled back: ${e.javaClass.simpleName}: ${e.message}"
            return WebImportReport(false, articles.size, 0, failed, emptyList(), messages)
        }

        val kind = if (makeTopic) "Topic" else "Item"
        messages += "created ${slots.size} $kind(s) under slot $parent: ${slots.joinToString(",")}"
        for (i in slots.indices) {
            messages += "  #${slots[i]} ${articles[i].title} (${articles[i].charCount} chars) " +
                "<- ${articles[i].url}"
        }
        return WebImportReport(
            ok = true,
            fetched = articles.size,
            created = slots.size,
            failed = failed,
            newSlots = slots,
            messages = messages
        )
    }

    private fun resolveParent(requested: Int): Int {
        if (requested > 0) return if (writer.element(requested) != null) requested else 0
        return writer.allSlots().firstOrNull() ?: 0
    }

    // ══════════════════════════════════════════════════════════════════════
    //  加载：本地文件 / HTTP
    // ══════════════════════════════════════════════════════════════════════

    /** @return (bytes, contentType) 或 null */
    private fun load(url: String): Pair<ByteArray, String?>? {
        localFile(url)?.let { f ->
            if (!f.isFile) return null
            val bytes = f.readBytes()
            return (if (bytes.size > MAX_BYTES) bytes.copyOf(MAX_BYTES) else bytes) to null
        }
        if (!url.startsWith("http://", true) && !url.startsWith("https://", true)) return null
        return httpGet(url)
    }

    /**
     * 把 `file:///…` / 普通路径解析成本地文件；不是本地来源返回 null。
     *
     * `file:` URI 用 [File] 的 URI 构造器解析（正确处理 `%20` 和 `/`），
     * 失败再退回手工去前缀（容错 `file://C:/x` 这种少斜杠的写法）。
     */
    private fun localFile(url: String): File? {
        val u = url.trim()
        if (u.isEmpty()) return null
        if (!u.startsWith("file:", ignoreCase = true)) {
            if (u.contains("://")) return null
            return File(u)
        }
        runCatching { return File(URI(u)) }
        var p = u.substring(5)
        while (p.startsWith("/") || p.startsWith("\\")) p = p.substring(1)
        return if (p.isEmpty()) null else File(p)
    }

    private fun httpGet(url: String): Pair<ByteArray, String?>? {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = TIMEOUT_MS
            conn.readTimeout = TIMEOUT_MS
            conn.instanceFollowRedirects = true
            conn.requestMethod = "GET"
            conn.setRequestProperty("User-Agent", USER_AGENT)
            conn.setRequestProperty(
                "Accept",
                "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
            )
            conn.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
            val code = conn.responseCode
            if (code !in 200..299) return null
            val bytes = readLimited(conn.inputStream)
            return bytes to conn.contentType
        } finally {
            conn.disconnect()
        }
    }

    private fun readLimited(input: InputStream): ByteArray {
        val out = java.io.ByteArrayOutputStream(64 * 1024)
        val buf = ByteArray(16 * 1024)
        var total = 0
        while (total < MAX_BYTES) {
            val n = input.read(buf)
            if (n <= 0) break
            val keep = minOf(n, MAX_BYTES - total)
            out.write(buf, 0, keep)
            total += keep
        }
        return out.toByteArray()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  文章构造
    // ══════════════════════════════════════════════════════════════════════

    private fun articleFromBytes(
        bytes: ByteArray,
        url: String,
        contentType: String?,
        extractMainText: Boolean
    ): WebArticle? {
        if (bytes.isEmpty()) return null
        return articleFromText(decodeHtml(bytes, contentType), url, extractMainText)
    }

    private fun articleFromText(rawHtml: String, url: String, extractMainText: Boolean): WebArticle? {
        if (rawHtml.isBlank()) return null
        val html = if (extractMainText) HtmlExtract.mainHtml(rawHtml) else rawHtml
        if (html.isBlank()) return null
        // 字符数按「去掉 script/style/导航/广告后的纯文本」算：
        // extractMainText=true 时 html 已经洗过，再洗一次是幂等的；
        // false 时至少不会把脚本源码算进正文长度。
        val plain = ImportText.htmlToPlain(HtmlExtract.dropNoise(html))
        val title = ImportText.capTitle(HtmlExtract.title(rawHtml))
            .ifBlank { ImportText.capTitle(HtmlExtract.title(html)) }
            .ifBlank { ImportText.capTitle(ImportText.firstLine(plain)) }
            .ifBlank { fallbackTitle(url) }
        if (extractMainText && plain.isBlank()) return null
        return WebArticle(url = url, title = title, html = html.trim(), charCount = plain.length)
    }

    /** URL 兜底标题：最后一段路径 / 主机名 */
    private fun fallbackTitle(url: String): String {
        val afterHost = url.substringAfter("://", url)
        val path = afterHost.substringAfter('/', "")
        val last = path.substringAfterLast('/', "").substringBefore('?').substringBefore('#')
        return if (last.isNotBlank()) last else afterHost.ifBlank { "Untitled" }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  编码识别（UTF-8 / GBK / GB2312 / UTF-16 BOM / big5）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 字节 → 文本。识别顺序：
     *
     *   1. BOM（UTF-8 / UTF-16LE / UTF-16BE）
     *   2. HTTP `Content-Type: …; charset=xxx`
     *   3. HTML 里的 `<meta charset=…>` / `<meta http-equiv=Content-Type …>`
     *      / XML 声明 `encoding=…`（只看前 8 KB）
     *   4. 严格 UTF-8 解码成功 → UTF-8
     *   5. 严格 GB18030（GBK/GB2312 的超集）解码成功 → 按 GB18030
     *   6. 都不行 → UTF-8 带替换符（不让一个坏字节毁掉整次导入）
     *
     * ⚠ `gb2312` / `gbk` 一律按 **GB18030** 解：GB2312 是 GBK 的子集，GBK 是 GB18030
     *   的子集，用超集解码不会解错，只会多认字。
     */
    fun decodeHtml(bytes: ByteArray, contentType: String? = null): String {
        if (bytes.isEmpty()) return ""
        if (bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()
        ) {
            return String(bytes, 3, bytes.size - 3, Charsets.UTF_8)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        }

        val declared = charsetFromContentType(contentType) ?: charsetFromMeta(bytes)
        if (declared != null) {
            charsetOf(declared)?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        }
        strictDecode(bytes, Charsets.UTF_8)?.let { return it }
        GB18030?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        return String(bytes, Charsets.UTF_8)
    }

    private fun charsetFromContentType(contentType: String?): String? {
        if (contentType.isNullOrBlank()) return null
        val m = Regex("""(?i)charset\s*=\s*["']?([A-Za-z0-9_\-:.]+)""").find(contentType) ?: return null
        return m.groupValues[1]
    }

    /**
     * 从 HTML 头部找编码声明。**按 Latin-1 读前 8 KB** —— 声明本身一定是 ASCII，
     * 这样不会因为正文还是乱码而错过声明。
     */
    fun charsetFromMeta(bytes: ByteArray): String? {
        val head = String(bytes, 0, minOf(bytes.size, 8192), Charsets.ISO_8859_1)
        Regex("""(?is)<meta[^>]+charset\s*=\s*["']?\s*([A-Za-z0-9_\-:.]+)""")
            .find(head)?.let { return it.groupValues[1] }
        Regex("""(?i)<\?xml[^>]+encoding\s*=\s*["']([A-Za-z0-9_\-:.]+)["']""")
            .find(head)?.let { return it.groupValues[1] }
        return null
    }

    /** 别名归一；JDK 里不认识的编码返回 null（调用方继续嗅探）。 */
    private fun charsetOf(name: String): Charset? {
        val n = name.trim().trim('"', '\'').lowercase()
        if (n.isEmpty()) return null
        val canonical = when (n) {
            "gb2312", "gbk", "x-gbk", "gb18030", "gb_2312-80", "cp936", "windows-936" -> "GB18030"
            "utf8", "utf-8" -> "UTF-8"
            "big5", "big-5" -> "Big5"
            "iso-8859-1", "latin1", "latin-1", "windows-1252" -> "ISO-8859-1"
            else -> n
        }
        return runCatching { Charset.forName(canonical) }.getOrNull()
    }

    private fun strictDecode(bytes: ByteArray, cs: Charset): String? = runCatching {
        cs.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes))
            .toString()
    }.getOrNull()

    private companion object {
        /** 连接/读取超时（任务书：15 秒） */
        const val TIMEOUT_MS = 15_000

        /** 单页上限 8 MB，防止把内存吃光 */
        const val MAX_BYTES = 8 * 1024 * 1024

        /** 浏览器 UA（不少站点对默认 JDK UA 直接 403） */
        const val USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

        val GB18030: Charset? = runCatching { Charset.forName("GB18030") }.getOrNull()
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  HTML 清洗 —— 纯函数（测试可直接调用）
// ══════════════════════════════════════════════════════════════════════════

/**
 * 极简 HTML 清洗器。**不是**完整解析器，只做「取正文」需要的那几件事：
 *
 *   · [dropElement]  删掉整段元素（含内容）：script/style/nav/…
 *   · [dropNoise]    上面那些 + 广告/分享/评论容器
 *   · [mainHtml]     取 `<article>` 或「文字最多的块」
 *   · [title]        `<title>` → `<h1>` → `og:title`
 *
 * 所有扫描都按标签名的**大小写不敏感**比较，属性里的 `>` 不会提前截断标签。
 */
object HtmlExtract {

    /** 整段丢掉的元素（任务书点名的 + 明显不是正文的） */
    val DROP_WITH_CONTENT = listOf(
        "script", "style", "nav", "aside", "header", "footer", "noscript",
        "iframe", "form", "svg", "canvas", "template"
    )

    /** 广告 / 侧栏 / 分享 / 评论这类容器的 class/id 提示词（子串匹配，转小写比较） */
    val AD_HINTS = listOf(
        "advert", "adsbygoogle", "ad-slot", "ad-slot", "ad_container", "ad-container",
        "ad_banner", "ad-banner", "banner", "sponsor", "promo", "sidebar", "side-bar",
        "share", "social", "newsletter", "subscribe", "cookie", "breadcrumb",
        "navbar", "menu-", "comment", "related", "recommend", "popup", "modal"
    )

    /** 参与「文字最多」竞争的块级元素 */
    private val BLOCK_CANDIDATES = setOf("div", "section", "main", "td")

    /** 广告容器候选标签 */
    private val AD_TAGS = setOf("div", "section", "aside", "ul", "ol", "table", "ins", "center")

    /** 去脚本/样式/导航/页脚/广告（不含正文抽取） */
    fun dropNoise(html: String): String {
        var s = html
        for (tag in DROP_WITH_CONTENT) s = dropElement(s, tag)
        return dropAdElements(s)
    }

    /**
     * 取正文 HTML。
     *
     * 1. [dropNoise] 去掉脚本/样式/导航/页脚/广告块；
     * 2. 有 `<article>` 且文字够长（≥ 120 字或 ≥ 全页 30%）→ 用它的**内部**；
     * 3. 否则用「文字最多的 `<div>/<section>/<main>/<td>`」的内部；
     * 4. 再不行用 `<body>` 内部，最后退回整段。
     *
     * 单遍扫描维护嵌套栈，复杂度 O(n)，大页面也不会炸。
     */
    fun mainHtml(html: String): String {
        if (html.isBlank()) return ""
        val s = dropNoise(html)
        if (s.isBlank()) return ""

        val total = countText(s, 0, s.length)
        firstInner(s, "article")?.let { article ->
            val len = countText(article, 0, article.length)
            if (len >= 120 && len * 10 >= total * 3) return article.trim()
        }
        widestBlock(s)?.let { if (it.isNotBlank()) return it.trim() }
        firstInner(s, "body")?.let { return it.trim() }
        return s.trim()
    }

    /** 标题：`<title>` → `<h1>` → `og:title`；都空返回 ""。 */
    fun title(html: String): String {
        if (html.isBlank()) return ""
        Regex("""(?is)<title[^>]*>(.*?)</title>""").find(html)?.let { m ->
            val t = ImportText.capTitle(ImportText.htmlToPlain(m.groupValues[1]))
            if (t.isNotBlank()) return t
        }
        Regex("""(?is)<h1[^>]*>(.*?)</h1>""").find(html)?.let { m ->
            val t = ImportText.capTitle(ImportText.htmlToPlain(m.groupValues[1]))
            if (t.isNotBlank()) return t
        }
        Regex("""(?is)<meta[^>]+property\s*=\s*["']og:title["'][^>]*>""").find(html)?.let { m ->
            attribute(m.value, "content")?.let { v ->
                val t = ImportText.capTitle(ImportText.htmlToPlain(v))
                if (t.isNotBlank()) return t
            }
        }
        return ""
    }

    // ── 元素级操作 ─────────────────────────────────────────────────────

    /**
     * 删掉所有 `<tag>…</tag>`（含内容，大小写不敏感，处理嵌套）。
     * 没有闭合标签时删到文末（宁可少一段，也别让 script 漏进正文）。
     */
    fun dropElement(html: String, tag: String): String {
        if (html.isEmpty()) return html
        val lower = tag.lowercase()
        val sb = StringBuilder(html.length)
        var i = 0
        while (i < html.length) {
            val open = indexOfOpenTag(html, lower, i)
            if (open < 0) {
                sb.append(html, i, html.length)
                break
            }
            sb.append(html, i, open)
            val close = matchClose(html, open, lower)
            i = if (close == null) html.length else close.second
        }
        return sb.toString()
    }

    /**
     * 删掉 class/id 命中 [AD_HINTS] 的容器（div/section/aside/ul/table…）。
     *
     * 命中后整段删（含内容）；从后往前删，避免前面的删除影响后面的下标。
     */
    fun dropAdElements(html: String): String {
        if (html.isEmpty()) return html
        val hits = ArrayList<IntRange>()
        var i = 0
        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) break
            if (html.startsWith("<!--", lt)) {
                val e = html.indexOf("-->", lt + 4)
                i = if (e < 0) html.length else e + 3
                continue
            }
            val end = tagEndAt(html, lt)
            if (end < 0) break
            val raw = html.substring(lt + 1, end)
            i = end + 1
            val body = raw.trim()
            if (body.isEmpty() || body.startsWith("/") || body.startsWith("!") || body.startsWith("?")) continue
            val name = tagName(raw)
            if (name !in AD_TAGS) continue
            if (!looksLikeAd(raw)) continue
            val close = matchClose(html, lt, name)
            val range = lt until (if (close == null) html.length else close.second)
            hits += range
            i = range.last + 1
        }
        if (hits.isEmpty()) return html
        var out = html
        for (r in hits.asReversed()) {
            if (r.first >= out.length) continue
            out = out.removeRange(r.first, minOf(r.last + 1, out.length))
        }
        return out
    }

    private fun looksLikeAd(rawOpenTag: String): Boolean {
        val cls = attribute(rawOpenTag, "class").orEmpty().lowercase()
        val id = attribute(rawOpenTag, "id").orEmpty().lowercase()
        val both = "$cls $id"
        if (both.isBlank()) return false
        return AD_HINTS.any { both.contains(it) }
    }

    // ── 单遍扫描：文字最多的块 ──────────────────────────────────────────

    private class Frame(val name: String, val innerStart: Int, val textAtOpen: Int)

    private fun widestBlock(html: String): String? {
        val stack = ArrayList<Frame>()
        var textLen = 0
        var i = 0
        var bestStart = -1
        var bestEnd = -1
        var bestLen = -1

        fun offer(len: Int, start: Int, stop: Int) {
            if (len <= 0 || stop <= start) return
            if (len > bestLen || (len == bestLen && start < bestStart)) {
                bestLen = len
                bestStart = start
                bestEnd = stop
            }
        }

        fun closeFrame(name: String, closeTagStart: Int) {
            var k = stack.size - 1
            while (k >= 0 && stack[k].name != name) k--
            if (k < 0) return
            // 没有闭合的子块按当前位置一起收口（容忍坏 HTML）
            while (stack.size - 1 > k) {
                val f = stack.removeAt(stack.size - 1)
                offer(textLen - f.textAtOpen, f.innerStart, closeTagStart)
            }
            val f = stack.removeAt(stack.size - 1)
            offer(textLen - f.textAtOpen, f.innerStart, closeTagStart)
        }

        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) {
                textLen += countText(html, i, html.length)
                break
            }
            if (lt > i) textLen += countText(html, i, lt)
            if (html.startsWith("<!--", lt)) {
                val e = html.indexOf("-->", lt + 4)
                i = if (e < 0) html.length else e + 3
                continue
            }
            if (html.startsWith("<!", lt) || html.startsWith("<?", lt)) {
                val e = html.indexOf('>', lt + 2)
                i = if (e < 0) html.length else e + 1
                continue
            }
            val end = tagEndAt(html, lt)
            if (end < 0) {
                textLen += countText(html, lt, html.length)
                break
            }
            val raw = html.substring(lt + 1, end)
            val body = raw.trim()
            val closing = body.startsWith("/")
            val name = tagName(raw)
            val selfClosing = body.endsWith("/")
            val innerStart = end + 1

            if (name in BLOCK_CANDIDATES && !closing && !selfClosing) {
                stack.add(Frame(name, innerStart, textLen))
            } else if (closing && name in BLOCK_CANDIDATES) {
                closeFrame(name, lt)
            }
            i = innerStart
        }
        // 收尾：没闭合的帧
        for (f in stack) {
            val len = textLen - f.textAtOpen
            offer(len, f.innerStart, html.length)
        }
        if (bestStart < 0 || bestEnd <= bestStart) return null
        return html.substring(bestStart, bestEnd)
    }

    // ── 底层标签扫描 ────────────────────────────────────────────────────

    /** `lt` 处的 `<` 对应的 `>` 下标（引号内的 `>` 不算）；找不到返回 -1。 */
    private fun tagEndAt(html: String, lt: Int): Int {
        var quote: Char? = null
        var j = lt + 1
        while (j < html.length) {
            val c = html[j]
            if (quote != null) {
                if (c == quote) quote = null
            } else {
                when (c) {
                    '"', '\'' -> quote = c
                    '>' -> return j
                }
            }
            j++
        }
        return -1
    }

    /** 标签名（转小写）；`</div>` 也返回 "div"。 */
    private fun tagName(raw: String): String {
        var s = raw.trim()
        if (s.startsWith("/")) s = s.substring(1).trim()
        return s.takeWhile { it.isLetterOrDigit() || it == ':' || it == '-' }.lowercase()
    }

    /** 从 [from] 起找下一个**开标签** `<tag`（标签名必须完全相等，避免 `<divx>` 误判）。 */
    private fun indexOfOpenTag(html: String, tag: String, from: Int): Int {
        var i = from
        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) return -1
            if (html.startsWith("<!--", lt)) {
                val e = html.indexOf("-->", lt + 4)
                i = if (e < 0) html.length else e + 3
                continue
            }
            val end = tagEndAt(html, lt)
            if (end < 0) return -1
            val raw = html.substring(lt + 1, end)
            if (!raw.trim().startsWith("/") && tagName(raw) == tag) return lt
            i = end + 1
        }
        return -1
    }

    /**
     * [openStart] 处开标签的匹配闭标签范围 `(开标签 '<' 下标, 闭标签 '>' 之后的下标)`。
     * 处理同名嵌套、注释、引号、自闭合；不闭合返回 null。
     */
    private fun matchClose(html: String, openStart: Int, tag: String): Pair<Int, Int>? {
        val firstEnd = tagEndAt(html, openStart)
        if (firstEnd < 0) return null
        var depth = 1
        var i = firstEnd + 1
        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) return null
            if (html.startsWith("<!--", lt)) {
                val e = html.indexOf("-->", lt + 4)
                i = if (e < 0) html.length else e + 3
                continue
            }
            val end = tagEndAt(html, lt)
            if (end < 0) return null
            val raw = html.substring(lt + 1, end)
            val body = raw.trim()
            if (tagName(body) == tag) {
                if (body.startsWith("/")) {
                    depth--
                    if (depth == 0) return lt to (end + 1)
                } else if (!body.endsWith("/")) {
                    depth++
                }
            }
            i = end + 1
        }
        return null
    }

    /** 某个元素的**内部** HTML（第一个开标签到它的闭标签之间）；没有返回 null。 */
    fun firstInner(html: String, tag: String): String? {
        val lower = tag.lowercase()
        val open = indexOfOpenTag(html, lower, 0)
        if (open < 0) return null
        val openEnd = tagEndAt(html, open)
        if (openEnd < 0) return null
        val close = matchClose(html, open, lower)
        val innerEnd = if (close == null) html.length else close.first
        if (innerEnd <= openEnd + 1) return ""
        return html.substring(openEnd + 1, innerEnd)
    }

    private fun attribute(rawOpenTag: String, name: String): String? {
        val re = Regex("""(?is)(?:^|\s)$name\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")
        val m = re.find(rawOpenTag) ?: return null
        return m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
    }

    /** 文本段的可读字符数（空白不算） */
    private fun countText(html: String, from: Int, to: Int): Int {
        var n = 0
        var i = from
        while (i < to) {
            if (!html[i].isWhitespace()) n++
            i++
        }
        return n
    }
}

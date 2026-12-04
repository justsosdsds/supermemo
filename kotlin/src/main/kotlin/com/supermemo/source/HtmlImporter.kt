package com.supermemo.source

import com.supermemo.core.AssetLocalizeReport
import com.supermemo.core.HtmlSourceImporter
import com.supermemo.core.SourceChapter
import com.supermemo.core.SourceDocument
import com.supermemo.core.SourceKind
import com.supermemo.core.SourceLibrary
import com.supermemo.engine.HtmlExtract
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.nio.file.Files
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  HtmlImporter —— HTML 高保真导入（`HtmlSourceImporter` 的实现）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 落地布局（与 `SourceDocument` 契约一致）：
 *
 * ```
 * sources/<id>/
 *     original.html          原始文件逐字节副本 —— **永不改写**
 *     pages/index.html       渲染页（资源引用已改写为 ../assets/…）
 *     pages/index.clean.html 正文净化副本（仅 sanitize=true 时；不覆盖上面两个）
 *     assets/…                CSS / 图片 / SVG / 字体 / 音视频
 *     manifest.json          由 SourceLibrary 的 registerSource 写
 * ```
 *
 * 两种模式：
 *   · `sanitize=false`（默认，原版排版）：pages/index.html = 原 HTML + 资源本地化，
 *     文档结构、表格、公式（MathML/SVG）、脚注、代码块、中文排版全部保留。
 *   · `sanitize=true`：**额外**写 pages/index.clean.html（去导航/广告/侧栏），
 *     pages/index.html 与 original.html 一个字节都不动。
 *
 * 与 SourceLibrary 的接线（由 epub-module 提供，**不属于冻结契约**）：
 *   [SourceRegistrar] 是 `SourceLibraryImpl` 额外实现的注册侧接口。本模块先
 *   `allocateSourceId()` → 自己写 pages/、assets/ → `registerSource(...)` 写
 *   manifest。这样 `source(id)` / `verify()` 看到的是真实章节与真实资源统计。
 *   如果调用方只给了 `SourceLibrary` 接口（拿不到 [SourceRegistrar]），退化为
 *   `importSource(file, HTML)` + 覆盖返回的 `SourceDocument` 描述；文件仍完整，
 *   但 manifest 不会刷新（会记一条 warning，绝不假装持久化成功）。
 *
 * 安全：
 *   · `<script src>` / 内联 `<script>` 一律删除且**从不下载**（隔离外部脚本）；
 *   · `<iframe>` / `<object>` / `<embed>` 直接删除（不加载外部文档）；
 *   · 资源路径穿越（`..` 越过站点/文件系统根）拒绝并记录；
 *   · 本地测试服务器只绑 127.0.0.1；生产抓取走 [UrlAssetFetcher]。
 */
class HtmlImporter(
    private val library: SourceLibrary,
    /** 注册侧能力（`SourceLibraryImpl` 实现了它）；为空时走 importSource 退化路径。 */
    private val registrar: SourceRegistrar? = library as? SourceRegistrar,
    private val options: AssetOptions = AssetOptions(),
    private val fetcher: AssetFetcher = UrlAssetFetcher(options)
) : HtmlSourceImporter {

    /** 最近一次失败的明确原因（给 UI 提示；契约的返回值仍是 null）。 */
    var lastError: String? = null
        private set

    // ══════════════════════════════════════════════════════════════════
    //  导入
    // ══════════════════════════════════════════════════════════════════

    override fun importHtml(
        urlOrPath: String,
        parentSlot: Int,
        sanitize: Boolean,
        downloadImages: Boolean
    ): SourceDocument? {
        lastError = null
        val loaded = loadDocument(urlOrPath) ?: return null
        val staged = stageOriginal(loaded)
        try {
            val reg = registrar
            return if (reg != null) {
                importRegistered(reg, loaded, staged.file, parentSlot, sanitize, downloadImages)
            } else {
                importViaImportSource(loaded, staged.file, sanitize, downloadImages)
            }
        } finally {
            staged.release()
        }
    }

    private fun importRegistered(
        reg: SourceRegistrar,
        loaded: LoadedHtml,
        originalFile: File,
        parentSlot: Int,
        sanitize: Boolean,
        downloadImages: Boolean
    ): SourceDocument? {
        val id = reg.allocateSourceId()
        val dir = reg.sourceDir(id)
        if (!dir.exists() && !dir.mkdirs()) {
            lastError = "cannot create source directory: ${dir.absolutePath}"
            return null
        }
        val warnings = ArrayList<String>()
        val pagesDir = File(dir, "pages")
        val assetsDir = File(dir, "assets")
        pagesDir.mkdirs()
        assetsDir.mkdirs()

        val opts = options.copy(downloadImages = downloadImages)
        val localizer = AssetLocalizer(assetsDir, pagesDir, loaded.url, opts, fetcher)
        val result = try {
            localizer.rewrite(loaded.html)
        } catch (e: Exception) {
            lastError = "asset localization failed: ${e.javaClass.simpleName}: ${e.message}"
            dir.deleteRecursively()
            return null
        }

        val pageFile = File(pagesDir, "index.html")
        val pageHtml = normalizeForUtf8Page(result.html)
        try {
            pageFile.writeText(pageHtml, Charsets.UTF_8)
        } catch (e: Exception) {
            lastError = "cannot write ${pageFile.absolutePath}: ${e.message}"
            dir.deleteRecursively()
            return null
        }

        var cleanFile: File? = null
        if (sanitize) {
            cleanFile = File(pagesDir, "index.clean.html")
            try {
                cleanFile.writeText(buildCleanPage(pageHtml), Charsets.UTF_8)
            } catch (e: Exception) {
                lastError = "cannot write ${cleanFile.absolutePath}: ${e.message}"
                dir.deleteRecursively()
                return null
            }
            warnings += "sanitize=true: wrote pages/index.clean.html; " +
                "pages/index.html and original.* are untouched"
        }

        warnings += result.report.messages
        if (loaded.note != null) warnings += loaded.note

        val title = loaded.title.ifBlank { "Untitled" }
        val pages = ArrayList<SourcePage>(2)
        pages += SourcePage("pages/index.html", loaded.name)
        cleanFile?.let { pages += SourcePage("pages/index.clean.html", loaded.name) }

        val doc = reg.registerSource(
            kind = SourceKind.HTML,
            originalFile = originalFile,
            sourceId = id,
            title = title,
            chapters = listOf(SourceChapter(id = "ch1", title = title, renderPath = "pages/index.html", depth = 0)),
            pages = pages,
            warnings = warnings,
            extra = linkedMapOf(
                "importer" to "HtmlImporter",
                "sourceUrl" to loaded.url,
                "mode" to if (sanitize) "clean+original" else "original",
                "localizedAssets" to result.report.localized.toString(),
                "failedAssets" to result.report.failed.size.toString()
            )
        )
        if (doc == null) {
            lastError = "registerSource failed" + reg.let { (it as? SourceLibraryImpl)?.lastError?.let { e -> ": $e" } ?: "" }
            dir.deleteRecursively()
            return null
        }

        var finalDoc = doc
        if (parentSlot > 0) {
            val slot = library.importChapterAsTopic(doc.sourceId, "ch1", parentSlot)
            if (slot != null && slot > 0) {
                finalDoc = library.source(doc.sourceId) ?: doc
            } else {
                finalDoc = doc.copy(
                    warnings = doc.warnings + "chapter was not materialized as a Topic " +
                        "(parentSlot=$parentSlot): " +
                        ((library as? SourceLibraryImpl)?.lastError ?: "importChapterAsTopic returned null")
                )
            }
        }
        return finalDoc
    }

    /**
     * 退化路径：只有 `SourceLibrary` 接口（无 [SourceRegistrar]）时，先在原文库里
     * 建条目，再把自己的 pages/assets 写进去。**manifest 不会刷新**——如实记
     * warning，不假装 `source(id)` 能看到新页面。
     */
    private fun importViaImportSource(
        loaded: LoadedHtml,
        originalFile: File,
        sanitize: Boolean,
        downloadImages: Boolean
    ): SourceDocument? {
        val base = library.importSource(originalFile, SourceKind.HTML)
        if (base == null) {
            lastError = "SourceLibrary.importSource returned null (no SourceRegistrar available)"
            return null
        }
        val dir = File(base.originalPath).parentFile
        if (dir == null) {
            lastError = "cannot derive source directory from ${base.originalPath}"
            return null
        }
        val pagesDir = File(dir, "pages")
        val assetsDir = File(dir, "assets")
        pagesDir.mkdirs()
        assetsDir.mkdirs()

        val opts = options.copy(downloadImages = downloadImages)
        val localizer = AssetLocalizer(assetsDir, pagesDir, loaded.url, opts, fetcher)
        val result = localizer.rewrite(loaded.html)
        val pageFile = File(pagesDir, "index.html")
        val pageHtml = normalizeForUtf8Page(result.html)
        pageFile.writeText(pageHtml, Charsets.UTF_8)
        if (sanitize) {
            File(pagesDir, "index.clean.html").writeText(buildCleanPage(pageHtml), Charsets.UTF_8)
        }
        val title = loaded.title.ifBlank { "Untitled" }
        val warnings = ArrayList<String>()
        warnings += base.warnings
        warnings += result.report.messages
        warnings += "SourceLibrary has no SourceRegistrar: manifest was NOT refreshed " +
            "(pages/index.html exists on disk but source(id) may still describe the minimal import)"
        val assetFiles = assetsDir.walkTopDown().filter { it.isFile }.toList()
        return base.copy(
            kind = SourceKind.HTML,
            title = title,
            chapters = listOf(
                SourceChapter(id = "ch1", title = title, renderPath = "pages/index.html", depth = 0)
            ),
            assetCount = assetFiles.size,
            assetBytes = assetFiles.sumOf { it.length() },
            warnings = warnings
        )
    }

    // ══════════════════════════════════════════════════════════════════
    //  预览（只统计，不写盘）
    // ══════════════════════════════════════════════════════════════════

    override fun previewAssets(urlOrPath: String): AssetLocalizeReport {
        val loaded = loadDocument(urlOrPath)
        if (loaded == null) {
            val reason = lastError ?: "could not load document"
            return AssetLocalizeReport(
                ok = false,
                localized = 0,
                inlined = 0,
                failed = mapOf(urlOrPath to reason),
                missing = listOf(urlOrPath),
                outputDir = "",
                messages = listOf("previewAssets failed: $reason (nothing was written)")
            )
        }
        // 占位目录只用于 report.outputDir；preview 不创建任何文件/目录
        val probe = File(System.getProperty("java.io.tmpdir") ?: ".", "sm-preview-assets")
        val localizer = AssetLocalizer(probe, probe, loaded.url, options, fetcher)
        return localizer.preview(loaded.html)
    }

    // ══════════════════════════════════════════════════════════════════
    //  加载文档（URL / 本地文件）
    // ══════════════════════════════════════════════════════════════════

    private data class LoadedHtml(
        val bytes: ByteArray,
        val html: String,
        /** 绝对 URL（file: 或 http(s):），资源相对它解析 */
        val url: String,
        val title: String,
        /** 原始文件名（用于 original 扩展名和 SourcePage.src） */
        val name: String,
        val contentType: String?,
        val note: String? = null
    )

    private fun loadDocument(urlOrPath: String): LoadedHtml? {
        lastError = null
        val raw = urlOrPath.trim()
        if (raw.isEmpty()) {
            lastError = "empty URL/path"
            return null
        }
        val isHttp = raw.startsWith("http://", ignoreCase = true) ||
            raw.startsWith("https://", ignoreCase = true)
        return try {
            if (isHttp) loadHttp(raw) else loadLocal(raw)
        } catch (e: Exception) {
            lastError = "cannot load $raw: ${e.javaClass.simpleName}: ${e.message}"
            null
        }
    }

    private fun loadLocal(input: String): LoadedHtml? {
        val f = localFileOf(input)
        if (f == null) {
            lastError = "not an existing local file or supported URL: $input"
            return null
        }
        if (!f.isFile) {
            lastError = "file not found: ${f.absolutePath}"
            return null
        }
        if (f.length() > MAX_PAGE_BYTES) {
            lastError = "page too large: ${f.length()} bytes (limit $MAX_PAGE_BYTES)"
            return null
        }
        val bytes = f.readBytes()
        if (bytes.isEmpty()) {
            lastError = "empty file: ${f.absolutePath}"
            return null
        }
        val html = TextDecode.decodeHtml(bytes, null)
        val title = HtmlExtract.title(html).ifBlank { f.nameWithoutExtension }
        return LoadedHtml(
            bytes = bytes,
            html = html,
            url = f.absoluteFile.toURI().toString(),
            title = title,
            name = f.name,
            contentType = null,
            note = "source: local file ${f.absolutePath}"
        )
    }

    private fun loadHttp(url: String): LoadedHtml? {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = options.timeoutMs
            conn.readTimeout = options.timeoutMs
            conn.instanceFollowRedirects = true
            conn.requestMethod = "GET"
            conn.setRequestProperty("User-Agent", options.userAgent)
            conn.setRequestProperty(
                "Accept",
                "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
            )
            conn.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
            val code = conn.responseCode
            if (code !in 200..299) {
                lastError = "HTTP $code for $url"
                return null
            }
            val declared = conn.contentLengthLong
            if (declared > MAX_PAGE_BYTES) {
                lastError = "page too large: $declared bytes (limit $MAX_PAGE_BYTES)"
                return null
            }
            val bytes = readLimited(conn.inputStream, MAX_PAGE_BYTES)
            if (bytes.isEmpty()) {
                lastError = "empty response body: $url"
                return null
            }
            val contentType = conn.contentType
            val finalUrl = conn.url?.toString() ?: url
            val html = TextDecode.decodeHtml(bytes, contentType)
            val name = fileNameFromUrl(finalUrl, contentType)
            val title = HtmlExtract.title(html).ifBlank { name.substringBeforeLast('.') }
            return LoadedHtml(
                bytes = bytes,
                html = html,
                url = finalUrl,
                title = title,
                name = name,
                contentType = contentType
            )
        } finally {
            conn.disconnect()
        }
    }

    /** 临时落地一份原文件给 `registerSource` 复制；本地文件直接传原路径（不改动它）。 */
    private class Staged(val file: File, private val cleaner: () -> Unit) {
        fun release() = cleaner()
    }

    private fun stageOriginal(loaded: LoadedHtml): Staged {
        // 本地输入：直接把用户的文件交给原文库复制（绝不修改/移动用户文件）
        localFileOf(loaded.url)?.let { src ->
            if (src.isFile) return Staged(src) { }
        }
        val dir = try {
            Files.createTempDirectory("sm-html-import-").toFile()
        } catch (e: Exception) {
            // 极端情况下退到系统临时目录下的固定名字目录
            File(System.getProperty("java.io.tmpdir") ?: ".", "sm-html-import-${System.nanoTime()}")
                .apply { mkdirs() }
        }
        val f = File(dir, safeFileName(loaded.name))
        f.writeBytes(loaded.bytes)
        return Staged(f) { runCatching { dir.deleteRecursively() } }
    }

    private fun localFileOf(s: String): File? {
        val u = s.trim()
        if (u.isEmpty()) return null
        if (!u.startsWith("file:", ignoreCase = true)) {
            if (u.contains("://")) return null
            return File(u)
        }
        val fromUri = runCatching { File(URI(u)) }.getOrNull()
        if (fromUri != null) return fromUri
        var p = u.substring(5)
        while (p.startsWith("/") || p.startsWith("\\")) p = p.substring(1)
        return if (p.isEmpty()) null else File(p)
    }

    private fun fileNameFromUrl(url: String, contentType: String?): String {
        val path = runCatching { URI(url).path }.getOrNull().orEmpty()
        var name = path.substringAfterLast('/').ifBlank { "page.html" }
        name = runCatching { java.net.URLDecoder.decode(name, "UTF-8") }.getOrDefault(name)
        name = name.substringBefore('?').substringBefore('#')
        val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        if (ext !in setOf("html", "htm", "xhtml")) {
            name = if (name.contains('.')) "$name.html" else "$name.html"
        }
        return safeFileName(name)
    }

    private fun safeFileName(name: String): String {
        var s = name.map { ch ->
            when {
                ch.code < 0x20 -> '_'
                ch in "<>:\"/\\|?*" -> '_'
                else -> ch
            }
        }.joinToString("").trim().trimEnd('.', ' ')
        if (s.isEmpty()) s = "page.html"
        if (s.length > 100) {
            val dot = s.lastIndexOf('.')
            s = if (dot in 1 until s.length - 1) {
                s.substring(0, 80) + s.substring(dot)
            } else {
                s.take(100)
            }
        }
        return s
    }

    private fun readLimited(input: InputStream, limit: Long): ByteArray {
        val out = ByteArrayOutputStream(64 * 1024)
        val buf = ByteArray(16 * 1024)
        var total = 0L
        try {
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > limit) throw IllegalStateException("response too large: >$limit bytes")
                out.write(buf, 0, n)
            }
        } finally {
            runCatching { input.close() }
        }
        return out.toByteArray()
    }

    // ══════════════════════════════════════════════════════════════════
    //  渲染页收尾：统一 UTF-8 声明
    // ══════════════════════════════════════════════════════════════════

    /**
     * 我们把页面写成 UTF-8，所以原来的 `<meta charset=gbk>` / XML 声明必须改掉，
     * 否则浏览器会拿 GBK 去解 UTF-8 字节（中文全乱）。同时补一个 charset
     * 声明（本地 file:// 页面没有 HTTP 头可依赖）。
     */
    private fun normalizeForUtf8Page(html: String): String {
        var s = html.removePrefix("\uFEFF")
        s = Regex("""(?is)<meta[^>]+charset\s*=\s*["']?[^"'\s>/]+["']?[^>]*>""")
            .replace(s, "<meta charset=\"utf-8\">")
        s = Regex("""(?is)<\?xml[^>]*encoding\s*=\s*["'][^"']*["']""")
            .replace(s, "<?xml version=\"1.0\" encoding=\"UTF-8\"")
        if (!Regex("(?i)<meta[^>]+charset").containsMatchIn(s)) {
            val head = Regex("(?is)<head\b[^>]*>").find(s)
            s = if (head != null) {
                s.substring(0, head.range.last + 1) + "\n<meta charset=\"utf-8\">" +
                    s.substring(head.range.last + 1)
            } else {
                s
            }
        }
        return s
    }

    // ══════════════════════════════════════════════════════════════════
    //  正文净化模式（**只写副本**）
    // ══════════════════════════════════════════════════════════════════

    /**
     * 从「已本地化」的原版页面生成净化副本：
     *   · 去掉 nav/aside/header/footer/form/noscript/iframe/object/embed/script；
     *   · 去掉 class/id 命中广告/侧栏/分享等提示词的容器（`HtmlExtract.dropAdElements`）；
     *   · 优先取 `<article>`（其次 `<main>`，最后整个 body）；
     *   · head 里的本地 `<link rel=stylesheet>`/`<style>` 全部保留（字体/表格/公式样式不丢）。
     *
     * 明确**不删**内联 `<svg>`：数学公式、示意图经常以 SVG 内联，净化不该吃掉它。
     */
    private fun buildCleanPage(pageHtml: String): String {
        val title = HtmlExtract.title(pageHtml).ifBlank { "Untitled" }
        var body = HtmlExtract.firstInner(pageHtml, "body") ?: pageHtml
        for (tag in CLEAN_DROP_TAGS) {
            body = HtmlExtract.dropElement(body, tag)
        }
        body = HtmlExtract.dropAdElements(body)
        val content = HtmlExtract.firstInner(body, "article")?.takeIf { plainLength(it) > 0 }
            ?: HtmlExtract.firstInner(body, "main")?.takeIf { plainLength(it) > 0 }
            ?: body

        val head = HtmlExtract.firstInner(pageHtml, "head").orEmpty()
        val styles = Regex("""(?is)<link\b[^>]*>|<style\b[^>]*>.*?</style>""")
            .findAll(head)
            .map { it.value }
            .filterNot { it.contains("http://", ignoreCase = true) || it.contains("https://", ignoreCase = true) }
            .joinToString("\n")

        return buildString(content.length + 1024) {
            append("<!DOCTYPE html>\n<html>\n<head>\n")
            append("<meta charset=\"utf-8\">\n")
            append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n")
            append("<title>").append(escapeHtml(title)).append("</title>\n")
            append("<style>\n")
            append(":root{color-scheme:light dark;}\n")
            append(
                "body{max-width:46em;margin:2em auto;padding:0 1em;line-height:1.75;" +
                    "font-family:-apple-system,\"Segoe UI\",\"Noto Sans SC\",\"Microsoft YaHei\",sans-serif;}\n"
            )
            append("img,svg,video{max-width:100%;height:auto;}\n")
            append("pre,code{font-family:Consolas,\"Cascadia Code\",\"Noto Sans Mono\",monospace;}\n")
            append("table{border-collapse:collapse;}td,th{border:1px solid #888;padding:.25em .5em;}\n")
            append("</style>\n")
            if (styles.isNotBlank()) append(styles).append('\n')
            append("</head>\n<body class=\"sm-clean\">\n")
            append(content)
            append("\n</body>\n</html>\n")
        }
    }

    private fun plainLength(html: String): Int {
        val text = Regex("<[^>]*>").replace(html, " ")
        return text.count { !it.isWhitespace() }
    }

    private fun escapeHtml(s: String): String = s
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")

    private companion object {
        /** 单页 HTML 上限 32MB（资源另有 20MB/个的独立上限）。 */
        const val MAX_PAGE_BYTES = 32L * 1024 * 1024

        val CLEAN_DROP_TAGS = listOf(
            "script", "iframe", "object", "embed", "nav", "aside",
            "header", "footer", "form", "noscript"
        )
    }
}

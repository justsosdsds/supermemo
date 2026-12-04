package com.supermemo.source

import com.supermemo.core.AssetLocalizeReport
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.security.MessageDigest
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  AssetLocalizer —— HTML 资源本地化（高保真导入的底座）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 职责：把一份 HTML 里引用的**所有外部资源**抓下来、落到 `assets/`、把引用改成
 * 相对路径。对外只有两个入口：
 *
 *   · [rewrite]  —— 真正下载 + 写盘 + 重写 HTML
 *   · [preview]  —— 只扫描引用、不写盘（给「导入前预览资源统计」用）
 *
 * 覆盖的资源类型见 [AssetKind] 与 [com.supermemo.source.HtmlImporter] 的文件头。
 * 不属于资源的引用（`<a href>`、`#anchor`、`mailto:`、`data:`）一律**不动**：
 * 它们不会被离线阅读自动加载，改掉反而破坏原文。
 *
 * 设计取舍（如实记录）：
 *   1. **不用第三方 HTML/CSS 解析器**：本工程零新增依赖（JDK 自带即可编译）。
 *      重写是按「标签 + 属性」扫描完成的，容忍坏 HTML；`<script>`/`<style>` 这类
 *      raw-text 元素单独处理，属性里的 `>` 也不会截断标签。
 *   2. **同 URL 只下一次**：以去掉 fragment 的绝对 URL 为键；CSS 里的相对
 *      `url()` 相对 **CSS 文件自己的 URL** 解析（不是相对文档），这与浏览器一致。
 *   3. **路径穿越防护分三层**：引用层面（`..` 越过站点/文件系统根就拒绝）、
 *      文件名层面（段里的 `..` 拒绝 + 非法字符替换）、写盘层面（canonical path
 *      必须仍在 assets/ 内）。
 *   4. **离线保证**：本地化失败的资源会被替换成空属性/内联占位符，而不是留下
 *      外网 URL；`<script>`/`<iframe>`/`<object>`/`<embed>` 直接删除。
 *   5. **字符编码**：BOM → Content-Type charset → `<meta charset>`/XML 声明 →
 *      严格 UTF-8 → GB18030 兜底（见 [TextDecode]）。CSS 用 `@charset` 同理。
 *
 * 线程模型：实例无共享可变状态，每次 [rewrite]/[preview] 创建一个 [Job]，
 * 因此可以并发调用（不同线程需要各自的实例，或同一个实例也可以——状态不串）。
 */
class AssetLocalizer(
    private val assetDir: File,
    private val pageDir: File,
    private val documentUrl: String,
    private val options: AssetOptions = AssetOptions(),
    private val fetcher: AssetFetcher = UrlAssetFetcher(options)
) {

    /** 本地化并重写 HTML。 */
    fun rewrite(html: String): LocalizedHtml =
        Job(fetcher, options, assetDir, pageDir, documentUrl, dryRun = false).run(html)

    /**
     * 只做引用扫描（不下载、不写盘）。给 [HtmlSourceImporter.previewAssets] 用。
     *
     * 注意：不抓取外部 CSS，所以 `@import` 链里更深层的资源统计不到——预览值
     * 是**下界**，准确值以 [rewrite] 的报告为准。
     */
    fun preview(html: String): AssetLocalizeReport =
        Job(fetcher, options, assetDir, pageDir, documentUrl, dryRun = true).run(html).report

    /** 一份 HTML 本地化后的结果：重写后的 HTML + 报告 + 资源总字节数。 */
    data class LocalizedHtml(
        val html: String,
        val report: AssetLocalizeReport,
        val assetBytes: Long
    )
}

/** 资源本地化的开关。 */
data class AssetOptions(
    /** 是否下载图片。false 时图片引用会被移除（保证离线），只记 message。 */
    val downloadImages: Boolean = true,
    /** 单个资源上限（任务书：视频/音频超过 20MB 跳过并记 warning）。 */
    val maxBytesPerAsset: Long = 20L * 1024 * 1024,
    /** CSS `@import` 递归深度上限（防环之外的硬上限）。 */
    val maxCssImportDepth: Int = 5,
    /** HTTP 连接/读取超时。 */
    val timeoutMs: Int = 15_000,
    /** 单页资源引用数上限，防止病态页面把磁盘写满。 */
    val maxAssets: Int = 2000,
    val userAgent: String = DEFAULT_USER_AGENT
) {
    companion object {
        const val DEFAULT_USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    }
}

/** 资源大类（用于统计和报告）。 */
enum class AssetKind { IMAGE, MEDIA, CSS, FONT, ASSET }

/** 一次抓取的结果。 */
data class FetchedResource(
    val bytes: ByteArray,
    val contentType: String?,
    /** 跟随重定向后的最终 URL（相对 `url()` 的解析基准） */
    val finalUrl: String
)

/** 可注入的资源抓取器（生产用 [UrlAssetFetcher]，测试可用内存桩）。 */
fun interface AssetFetcher {
    /** @throws IOException 任何失败（网络、404、超大）都要抛这个 */
    fun fetch(url: String): FetchedResource
}

/** 抓取失败（附原因，会进 report.failed）。 */
class AssetFetchException(message: String) : IOException(message)

// ══════════════════════════════════════════════════════════════════════════
//  默认抓取器：http(s) + file:// + 本地路径
// ══════════════════════════════════════════════════════════════════════════

class UrlAssetFetcher(private val options: AssetOptions = AssetOptions()) : AssetFetcher {

    override fun fetch(url: String): FetchedResource {
        val u = url.trim()
        if (u.startsWith("file:", ignoreCase = true)) {
            val f = runCatching { File(URI(u)) }.getOrElse {
                throw AssetFetchException("invalid file URI: ${it.message}")
            }
            if (!f.isFile) throw AssetFetchException("local file not found: ${f.path}")
            if (f.length() > options.maxBytesPerAsset) {
                throw AssetFetchException(
                    "local file too large: ${f.length()} bytes " +
                        "(limit ${options.maxBytesPerAsset})"
                )
            }
            val bytes = f.readBytes()
            if (bytes.size > options.maxBytesPerAsset) {
                throw AssetFetchException("local file too large: ${bytes.size} bytes")
            }
            return FetchedResource(bytes, contentTypeOf(f.name), f.toURI().toString())
        }
        if (!u.startsWith("http://", ignoreCase = true) &&
            !u.startsWith("https://", ignoreCase = true)
        ) {
            throw AssetFetchException("unsupported scheme (not downloaded): $u")
        }
        val conn = URL(u).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = options.timeoutMs
            conn.readTimeout = options.timeoutMs
            conn.instanceFollowRedirects = true
            conn.requestMethod = "GET"
            conn.setRequestProperty("User-Agent", options.userAgent)
            conn.setRequestProperty("Accept", "*/*")
            conn.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8")
            val code = conn.responseCode
            if (code !in 200..299) throw AssetFetchException("HTTP $code")
            val declared = conn.contentLengthLong
            if (declared > options.maxBytesPerAsset) {
                throw AssetFetchException(
                    "too large: $declared bytes (limit ${options.maxBytesPerAsset})"
                )
            }
            val bytes = readLimited(conn.inputStream, options.maxBytesPerAsset)
            val finalUrl = conn.url?.toString() ?: u
            return FetchedResource(bytes, conn.contentType, finalUrl)
        } finally {
            conn.disconnect()
        }
    }

    private fun readLimited(input: InputStream, limit: Long): ByteArray {
        val out = ByteArrayOutputStream(32 * 1024)
        val buf = ByteArray(16 * 1024)
        var total = 0L
        try {
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > limit) {
                    throw AssetFetchException("response too large: >$limit bytes")
                }
                out.write(buf, 0, n)
            }
        } finally {
            runCatching { input.close() }
        }
        return out.toByteArray()
    }

    private fun contentTypeOf(name: String): String? = when (name.substringAfterLast('.', "").lowercase()) {
        "css" -> "text/css"
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "gif" -> "image/gif"
        "svg" -> "image/svg+xml"
        "webp" -> "image/webp"
        "avif" -> "image/avif"
        "ico" -> "image/x-icon"
        "woff2" -> "font/woff2"
        "woff" -> "font/woff"
        "ttf" -> "font/ttf"
        "otf" -> "font/otf"
        "eot" -> "application/vnd.ms-fontobject"
        "mp4" -> "video/mp4"
        "webm" -> "video/webm"
        "mp3" -> "audio/mpeg"
        "ogg" -> "audio/ogg"
        "js" -> "text/javascript"
        "html", "htm", "xhtml" -> "text/html"
        else -> null
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  本地化任务（每次 rewrite/preview 一个实例，状态不共享）
// ══════════════════════════════════════════════════════════════════════════

private class Job(
    private val fetcher: AssetFetcher,
    private val options: AssetOptions,
    private val assetDir: File,
    private val pageDir: File,
    documentUrl: String,
    private val dryRun: Boolean
) {
    private val documentUrl: String = documentUrl
    private val pageFile: File = File(pageDir, "index.html")

    private val failed = LinkedHashMap<String, String>()
    private val missing = LinkedHashSet<String>()
    private val messages = ArrayList<String>()
    private val urlToFile = HashMap<String, File>()
    private val usedPaths = HashSet<String>()
    private val inProgress = HashSet<String>()
    private val discovered = LinkedHashMap<String, Int>()
    private var localized = 0
    private var inlined = 0
    private var assetBytes = 0L
    private var refCount = 0
    private var scriptCount = 0
    private var skippedFrames = 0

    fun run(html: String): AssetLocalizer.LocalizedHtml {
        val (base, withoutBaseTag) = applyBase(html)
        val processed = process(withoutBaseTag, base)
        val ok = failed.isEmpty()
        val msgs = ArrayList<String>(messages.size + 4)
        msgs += messages
        msgs += summary()
        val report = AssetLocalizeReport(
            ok = ok,
            localized = localized,
            inlined = inlined,
            failed = LinkedHashMap(failed),
            missing = missing.toList(),
            outputDir = assetDir.absolutePath,
            messages = msgs
        )
        return AssetLocalizer.LocalizedHtml(processed, report, assetBytes)
    }

    // ── 顶层 <base>：只用来解析，随后删掉（所有引用都会被改写，留着反而危险） ──

    private fun applyBase(html: String): Pair<String, String> {
        val re = Regex("""(?is)<base\b[^>]*>""")
        val m = re.find(html) ?: return documentUrl to html
        val stripped = html.removeRange(m.range)
        val href = attrValue(m.value, "href")
        if (href.isNullOrBlank()) return documentUrl to stripped
        val resolved = runCatching {
            URI(documentUrl).resolve(href.trim().replace(" ", "%20")).toASCIIString()
        }.getOrNull()
        if (resolved == null) {
            messages += "ignored invalid <base href=\"$href\">"
            return documentUrl to stripped
        }
        messages += "URL base taken from <base href>: $resolved (tag removed)"
        return resolved to stripped
    }

    // ── HTML 扫描 ──────────────────────────────────────────────────────

    private fun process(html: String, base: String): String {
        val out = StringBuilder(html.length + 256)
        var i = 0
        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) {
                out.append(html, i, html.length)
                break
            }
            out.append(html, i, lt)
            if (html.startsWith("<!--", lt)) {
                val close = html.indexOf("-->", lt + 4)
                val stop = if (close < 0) html.length else close + 3
                out.append(html, lt, stop)
                i = stop
                continue
            }
            if (html.startsWith("<![CDATA[", lt)) {
                val close = html.indexOf("]]>", lt + 9)
                val stop = if (close < 0) html.length else close + 3
                out.append(html, lt, stop)
                i = stop
                continue
            }
            if (html.startsWith("<!", lt) || html.startsWith("<?", lt)) {
                val gt = html.indexOf('>', lt + 2)
                val stop = if (gt < 0) html.length else gt + 1
                out.append(html, lt, stop)
                i = stop
                continue
            }
            val end = tagEnd(html, lt)
            if (end < 0) {
                out.append(html, lt, html.length)
                break
            }
            val raw = html.substring(lt, end + 1)
            val name = tagName(raw)
            val closing = raw.length > 1 && raw[1] == '/'
            val selfClosing = raw.trimEnd().endsWith("/>")

            if (closing) {
                // script/style 的闭标签由下面的整段处理消费，不会走到这里
                out.append(raw)
                i = end + 1
                continue
            }

            when (name) {
                "script" -> {
                    // 安全要求：外部/内联脚本一律不执行、不下载，整段删除
                    val src = attrValue(raw, "src")
                    scriptCount++
                    if (!src.isNullOrBlank()) {
                        messages += "removed <script src=\"${short(src)}\"> (never downloaded)"
                    } else {
                        messages += "removed inline <script> (${raw.length} bytes of tag)"
                    }
                    val stop = indexOfCloseElement(html, end + 1, "script")
                    i = if (stop < 0) html.length else stop
                    continue
                }
                "style" -> {
                    val closeStart = indexOfCloseStart(html, end + 1, "style")
                    if (closeStart < 0) {
                        out.append(raw)
                        i = end + 1
                        continue
                    }
                    val content = html.substring(end + 1, closeStart)
                    val rewritten = localizeCss(content, base, pageFile, depth = 1)
                    out.append(raw)
                    out.append(rewritten)
                    val closeEnd = html.indexOf('>', closeStart)
                    if (closeEnd < 0) {
                        out.append("</style>")
                        i = html.length
                    } else {
                        out.append(html, closeStart, closeEnd + 1)
                        i = closeEnd + 1
                    }
                    continue
                }
                "iframe", "object", "embed" -> {
                    val src = attrValue(raw, "src") ?: attrValue(raw, "data")
                    skippedFrames++
                    messages += "skipped <$name> (not downloaded for safety)" +
                        if (src.isNullOrBlank()) "" else ": ${short(src)}"
                    if (selfClosing || name == "embed") {
                        i = end + 1
                    } else {
                        val stop = indexOfCloseElement(html, end + 1, name)
                        i = if (stop < 0) html.length else stop
                    }
                    continue
                }
            }

            val rewritten = rewriteTag(raw, name, base) ?: run {
                i = end + 1
                null
            }
            if (rewritten != null) {
                out.append(rewritten)
                i = end + 1
            }
        }
        return out.toString()
    }

    /** 重写一个开标签；返回 null 表示删除这个标签。 */
    private fun rewriteTag(raw: String, name: String, base: String): String? {
        var tag = raw
        when (name) {
            "link" -> {
                val rel = attrValue(tag, "rel")?.lowercase(Locale.ROOT).orEmpty()
                val href = attrValue(tag, "href")
                val isIcon = rel.contains("icon")
                val isPreload = rel.contains("preload")
                val asAttr = attrValue(tag, "as")?.lowercase(Locale.ROOT)
                val isCss = rel.contains("stylesheet") || (isPreload && asAttr == "style")
                val wanted = isCss || isIcon || isPreload
                if (!href.isNullOrBlank() && wanted) {
                    if (isIcon && !options.downloadImages) {
                        messages += "dropped icon link (downloadImages=false): ${short(href)}"
                        return null
                    }
                    val kind = if (isCss) AssetKind.CSS else AssetKind.IMAGE
                    when (val r = localizeRef(href, base, pageFile, kind, 1)) {
                        is RefResult.Rewrite -> tag = replaceAttr(tag, "href", r.value)
                        is RefResult.Keep -> {}
                        RefResult.Failed -> return null
                    }
                }
            }
            "img" -> tag = rewriteImageLike(tag, base, name)
            "source" -> tag = rewriteImageLike(tag, base, name)
            "input" -> {
                if (attrValue(tag, "type")?.equals("image", ignoreCase = true) == true) {
                    tag = rewriteAttrResource(tag, "src", base, AssetKind.IMAGE, 0)
                }
            }
            "video" -> {
                tag = rewriteAttrResource(tag, "src", base, AssetKind.MEDIA, 0)
                tag = rewriteAttrResource(tag, "poster", base, AssetKind.IMAGE, 0)
            }
            "audio" -> tag = rewriteAttrResource(tag, "src", base, AssetKind.MEDIA, 0)
            "track" -> tag = rewriteAttrResource(tag, "src", base, AssetKind.ASSET, 0)
            "body", "table", "td", "th", "tr" -> {
                if (attrValue(tag, "background") != null) {
                    tag = rewriteAttrResource(tag, "background", base, AssetKind.IMAGE, 0)
                }
            }
            "image" -> {
                tag = rewriteAttrResource(tag, "href", base, AssetKind.IMAGE, 0)
                tag = rewriteAttrResource(tag, "xlink:href", base, AssetKind.IMAGE, 0)
            }
            "use" -> {
                tag = rewriteAttrResource(tag, "href", base, AssetKind.ASSET, 0)
                tag = rewriteAttrResource(tag, "xlink:href", base, AssetKind.ASSET, 0)
            }
        }
        // 任意标签上的 style="...url(...)"（含内联 SVG）
        val style = attrValue(tag, "style")
        if (style != null && style.contains("url(", ignoreCase = true)) {
            tag = replaceAttr(tag, "style", localizeCss(style, base, pageFile, depth = 1))
        }
        return tag
    }

    private fun rewriteImageLike(tag: String, base: String, name: String): String {
        var out = tag
        val src = attrValue(out, "src")
        if (name == "img" || name == "source") {
            if (src != null) {
                if (!options.downloadImages) {
                    out = removeAttr(out, "src")
                    messages += "removed image (downloadImages=false): ${short(src)}"
                } else {
                    when (val r = localizeRef(src, base, pageFile, AssetKind.IMAGE, 0)) {
                        is RefResult.Rewrite -> out = replaceAttr(out, "src", r.value)
                        is RefResult.Keep -> {}
                        RefResult.Failed -> out = removeAttr(out, "src")
                    }
                }
            }
            val srcset = attrValue(out, "srcset")
            if (srcset != null) {
                if (!options.downloadImages) {
                    out = removeAttr(out, "srcset")
                } else {
                    val rewritten = rewriteSrcset(srcset, base)
                    out = if (rewritten.isNullOrBlank()) removeAttr(out, "srcset")
                    else replaceAttr(out, "srcset", rewritten)
                }
            }
        }
        return out
    }

    private fun rewriteAttrResource(
        tag: String,
        attr: String,
        base: String,
        kind: AssetKind,
        depth: Int
    ): String {
        val v = attrValue(tag, attr) ?: return tag
        if (v.isBlank()) return tag
        return when (val r = localizeRef(v, base, pageFile, kind, depth)) {
            is RefResult.Rewrite -> replaceAttr(tag, attr, r.value)
            is RefResult.Keep -> tag
            RefResult.Failed -> removeAttr(tag, attr)
        }
    }

    /** `srcset="a.png 1x, b.png 2x"`：逐个下载；全失败就删属性。 */
    private fun rewriteSrcset(srcset: String, base: String): String? {
        if (srcset.contains("data:", ignoreCase = true)) {
            inlined++
            return srcset.trim()
        }
        val parts = srcset.split(',').map { it.trim() }.filter { it.isNotEmpty() }
        val kept = ArrayList<String>(parts.size)
        for (part in parts) {
            val bits = part.split(Regex("\\s+"), limit = 2)
            val url = bits[0]
            when (val r = localizeRef(url, base, pageFile, AssetKind.IMAGE, 0)) {
                is RefResult.Rewrite -> kept += if (bits.size > 1) "${r.value} ${bits[1]}" else r.value
                is RefResult.Keep -> kept += part
                RefResult.Failed -> {}
            }
        }
        return if (kept.isEmpty()) null else kept.joinToString(", ")
    }

    // ── CSS ─────────────────────────────────────────────────────────────

    private fun localizeCss(css: String, cssUrl: String, fromFile: File, depth: Int): String {
        var out = css
        if (out.contains("@import", ignoreCase = true)) {
            out = processImports(out, cssUrl, fromFile, depth)
        }
        if (out.contains("url(", ignoreCase = true)) {
            out = processCssUrls(out, cssUrl, fromFile, depth)
        }
        return out
    }

    private fun processImports(css: String, cssUrl: String, fromFile: File, depth: Int): String {
        val re = Regex(
            """(?is)@import\s+(?:url\(\s*)?(["']?)([^"')\s;]+)\1\s*\)?\s*([^;]*);"""
        )
        return re.replace(css) { m ->
            val target = m.groupValues[2]
            val media = m.groupValues[3].trim()
            if (depth >= options.maxCssImportDepth) {
                messages += "dropped @import deeper than ${options.maxCssImportDepth} levels: ${short(target)}"
                return@replace ""
            }
            when (val r = localizeRef(target, cssUrl, fromFile, AssetKind.CSS, depth)) {
                is RefResult.Rewrite -> {
                    val tail = if (media.isEmpty()) "" else " $media"
                    "@import url(\"${escapeCss(r.value)}\")$tail;"
                }
                is RefResult.Keep -> m.value
                RefResult.Failed -> ""
            }
        }
    }

    private fun processCssUrls(css: String, cssUrl: String, fromFile: File, depth: Int): String {
        val re = Regex("""(?is)url\(\s*(?:"([^"]*)"|'([^']*)'|([^)'"\s][^)"]*?))\s*\)""")
        return re.replace(css) { m ->
            val ref = m.groupValues[1]
                .ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
            if (ref.isBlank()) return@replace m.value
            when (val r = localizeRef(ref, cssUrl, fromFile, AssetKind.ASSET, depth)) {
                is RefResult.Rewrite -> "url(\"${escapeCss(r.value)}\")"
                is RefResult.Keep -> m.value
                RefResult.Failed -> "url(\"$PLACEHOLDER_GIF\")"
            }
        }
    }

    // ── 单个引用：解析 + 去重 + 下载 + 写盘 ─────────────────────────────

    private sealed interface RefResult {
        data class Keep(val original: String) : RefResult
        data class Rewrite(val value: String) : RefResult
        object Failed : RefResult
    }

    private fun localizeRef(
        rawRef: String?,
        base: String,
        fromFile: File,
        kind: AssetKind,
        depth: Int
    ): RefResult {
        if (rawRef == null) return RefResult.Keep("")
        val original = rawRef
        val ref = decodeEntities(rawRef.trim())
        if (ref.isEmpty() || ref.startsWith("#")) return RefResult.Keep(original)
        val lower = ref.lowercase(Locale.ROOT)
        if (lower.startsWith("data:")) {
            inlined++
            return RefResult.Keep(original)
        }
        if (lower.startsWith("javascript:") || lower.startsWith("mailto:") ||
            lower.startsWith("tel:") || lower.startsWith("about:")
        ) {
            return RefResult.Keep(original)
        }
        if (lower.startsWith("blob:")) {
            messages += "left blob: reference untouched (not downloadable): ${short(ref)}"
            return RefResult.Keep(original)
        }

        traversalReason(ref, base)?.let { reason ->
            failed[ref] = reason
            missing += ref
            messages += "rejected reference ${short(ref)}: $reason"
            return RefResult.Failed
        }

        val resolved = try {
            URI(base).resolve(ref.replace(" ", "%20"))
        } catch (e: Exception) {
            val reason = "invalid URL: ${e.javaClass.simpleName}: ${e.message}"
            failed[ref] = reason
            missing += ref
            messages += "rejected reference ${short(ref)}: $reason"
            return RefResult.Failed
        }
        val scheme = resolved.scheme?.lowercase(Locale.ROOT)
        if (scheme != "http" && scheme != "https" && scheme != "file") {
            messages += "left unsupported scheme untouched: ${short(ref)}"
            return RefResult.Keep(original)
        }

        if (++refCount > options.maxAssets) {
            val reason = "asset limit exceeded (${options.maxAssets})"
            failed[ref] = reason
            missing += ref
            messages += "stopped localizing: $reason"
            return RefResult.Failed
        }

        val ascii = runCatching { resolved.toASCIIString() }.getOrElse { resolved.toString() }
        val fragment = resolved.fragment
        val key = ascii.substringBefore('#')

        if (dryRun) {
            discovered[kind.name] = (discovered[kind.name] ?: 0) + 1
            return RefResult.Keep(original)
        }

        urlToFile[key]?.let { existing ->
            return RefResult.Rewrite(relativeRef(fromFile, existing, fragment))
        }
        if (inProgress.contains(key)) {
            // 环（CSS A → B → A）：文件还没落盘，但路径已分配，直接引用
            return RefResult.Rewrite(relativeRef(fromFile, urlToFile[key] ?: pageFile, fragment))
        }

        val fetched = try {
            fetcher.fetch(key)
        } catch (e: Exception) {
            val reason = e.message ?: e.javaClass.simpleName
            failed[key] = reason
            missing += key
            messages += "failed to fetch ${short(key)}: $reason"
            return RefResult.Failed
        }
        if (fetched.bytes.size > options.maxBytesPerAsset) {
            val reason = "too large: ${fetched.bytes.size} bytes (limit ${options.maxBytesPerAsset})"
            failed[key] = reason
            missing += key
            messages += "skipped ${short(key)}: $reason"
            return RefResult.Failed
        }

        val rel = try {
            allocateAssetPath(key, fetched.contentType)
        } catch (e: Exception) {
            val reason = e.message ?: "invalid asset path"
            failed[key] = reason
            missing += key
            messages += "rejected asset path for ${short(key)}: $reason"
            return RefResult.Failed
        }
        val file = File(assetDir, rel)
        if (!isInside(file, assetDir)) {
            val reason = "path traversal rejected (target outside assets/)"
            failed[key] = reason
            missing += key
            messages += "rejected asset path for ${short(key)}: $reason"
            return RefResult.Failed
        }

        val isCss = kind == AssetKind.CSS ||
            fetched.contentType?.substringBefore(';')?.trim()
                ?.equals("text/css", ignoreCase = true) == true ||
            URI(key).path.orEmpty().endsWith(".css", ignoreCase = true)

        // 重定向后 CSS 里的相对 url() 要相对**最终** URL 解析
        val finalKey = runCatching { URI(fetched.finalUrl).toASCIIString() }
            .getOrElse { fetched.finalUrl }
            .substringBefore('#')
            .ifBlank { key }

        urlToFile[key] = file
        if (finalKey != key) urlToFile[finalKey] = file
        inProgress += key
        try {
            file.parentFile?.mkdirs()
            if (isCss) {
                val decoded = TextDecode.decodeCss(fetched.bytes, fetched.contentType)
                val rewritten = localizeCss(decoded, finalKey, file, depth + 1)
                val text = withUtf8CssCharset(rewritten)
                file.writeText(text, Charsets.UTF_8)
                assetBytes += text.toByteArray(Charsets.UTF_8).size
            } else {
                file.writeBytes(fetched.bytes)
                assetBytes += fetched.bytes.size
            }
            localized++
        } catch (e: Exception) {
            val reason = "write/copy failed: ${e.javaClass.simpleName}: ${e.message}"
            failed[key] = reason
            missing += key
            messages += "failed to save ${short(key)}: $reason"
            urlToFile.remove(key)
            return RefResult.Failed
        } finally {
            inProgress -= key
        }
        return RefResult.Rewrite(relativeRef(fromFile, file, fragment))
    }

    // ── 输出路径 ────────────────────────────────────────────────────────

    /**
     * URL → `assets/` 内的相对路径。保留有意义的目录结构（`/css/site.css` →
     * `css/site.css`），但同时：
     *   · 段里的 `..`/`.` 直接拒绝（写盘前还有 canonical 校验兜底）
     *   · 非法字符替换成 `_`，Windows 保留名加前缀
     *   · 超长名截断（保留扩展名），query 参与 hash 防止 `?v=1`/`?v=2` 互相覆盖
     *   · 同路径不同 URL 时追加 `-2`、`-3`… 去重
     */
    private fun allocateAssetPath(urlKey: String, contentType: String?): String {
        val uri = URI(urlKey)
        val segments = assetUrlPath(uri).split('/').filter { it.isNotEmpty() }.map { percentDecode(it) }
        if (segments.any { it == ".." || it == "." }) {
            throw AssetFetchException("path traversal rejected in URL path")
        }
        val dirs = segments.dropLast(1).map { sanitizeSegment(it, 48) }
        val rawLast = segments.lastOrNull().orEmpty()
        val dot = rawLast.lastIndexOf('.')
        var baseName: String
        var ext: String
        if (dot > 0) {
            baseName = rawLast.substring(0, dot)
            ext = rawLast.substring(dot + 1)
        } else {
            baseName = rawLast
            ext = ""
        }
        baseName = sanitizeSegment(baseName.ifBlank { "index" }, 80)
        ext = ext.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }.take(12)
        if (ext.isEmpty()) ext = extensionFor(contentType)
        if (ext.isEmpty()) ext = "bin"

        val query = uri.query
        if (!query.isNullOrEmpty()) baseName = "$baseName-${hash8(query)}"

        var rel = (dirs + "$baseName.$ext").joinToString("/")
        var n = 2
        while (usedPaths.contains(rel)) {
            rel = (dirs + "$baseName-$n.$ext").joinToString("/")
            n++
            if (n > 99) {
                rel = (dirs + "$baseName-${hash8(urlKey)}.$ext").joinToString("/")
                break
            }
        }
        usedPaths += rel
        return rel
    }

    /**
     * 本地 `file:` 资源的输出路径：相对**文档所在目录**保留结构（`img/a.png`），
     * 而不是把 `F:/…` 整条绝对路径塞进 assets/。越出文档目录的仍退回绝对路径。
     */
    private fun assetUrlPath(uri: URI): String {
        val path = uri.path.orEmpty()
        if (!uri.scheme.equals("file", ignoreCase = true)) return path
        val docFile = runCatching { File(URI(documentUrl)) }.getOrNull() ?: return path
        val target = runCatching { File(uri) }.getOrNull() ?: return path
        val docDir = docFile.absoluteFile.normalize().parentFile ?: return path
        val rel = runCatching {
            docDir.toPath().normalize()
                .relativize(target.absoluteFile.normalize().toPath())
                .toString()
        }.getOrNull() ?: return path
        if (rel.isBlank() || rel.startsWith("..")) return path
        return "/" + rel.replace('\\', '/')
    }

    private fun sanitizeSegment(raw: String, maxLen: Int): String {
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            sb.append(
                when {
                    ch.code < 0x20 -> '_'
                    ch in "<>:\"/\\|?*" -> '_'
                    else -> ch
                }
            )
        }
        var s = sb.toString().trim().trimEnd('.', ' ')
        if (s.isEmpty() || s == "." || s == "..") s = "_"
        val upper = s.uppercase(Locale.ROOT)
        val reserved = upper in RESERVED_NAMES
        if (reserved) s = "_$s"
        if (s.length > maxLen) {
            val dot = s.lastIndexOf('.')
            s = if (dot in 1 until maxLen - 4) {
                s.substring(0, maxLen - (s.length - dot)) + s.substring(dot)
            } else {
                s.take(maxLen)
            }
        }
        return s
    }

    private fun extensionFor(contentType: String?): String {
        val ct = contentType?.substringBefore(';')?.trim()?.lowercase(Locale.ROOT) ?: return ""
        return when (ct) {
            "text/css" -> "css"
            "image/png" -> "png"
            "image/jpeg" -> "jpg"
            "image/gif" -> "gif"
            "image/svg+xml" -> "svg"
            "image/webp" -> "webp"
            "image/avif" -> "avif"
            "image/x-icon", "image/vnd.microsoft.icon" -> "ico"
            "font/woff2", "application/font-woff2" -> "woff2"
            "font/woff", "application/font-woff" -> "woff"
            "font/ttf", "application/x-font-ttf" -> "ttf"
            "font/otf" -> "otf"
            "application/vnd.ms-fontobject" -> "eot"
            "video/mp4" -> "mp4"
            "video/webm" -> "webm"
            "audio/mpeg" -> "mp3"
            "audio/ogg" -> "ogg"
            "text/javascript", "application/javascript" -> "js"
            else -> ""
        }
    }

    private fun isInside(file: File, dir: File): Boolean {
        val target = runCatching { file.canonicalFile }.getOrElse { file.absoluteFile }
        val root = runCatching { dir.canonicalFile }.getOrElse { dir.absoluteFile }
        val rootPath = root.path.trimEnd(File.separatorChar)
        return target.path == root.path || target.path.startsWith(rootPath + File.separator)
    }

    private fun relativeRef(fromFile: File, target: File, fragment: String?): String {
        val fromDir = fromFile.absoluteFile.normalize().parentFile ?: pageDir
        val base = fromDir.toPath().normalize()
        val t = target.absoluteFile.normalize().toPath()
        val rel = runCatching { base.relativize(t).toString() }.getOrElse { target.name }
        val path = rel.replace('\\', '/')
        return if (fragment.isNullOrEmpty()) path else "$path#$fragment"
    }

    // ── 路径穿越 ────────────────────────────────────────────────────────

    /**
     * 相对引用里的 `..` 如果爬得比文档所在目录还高，就等于在「越过站点/文件系统
     * 根」。RFC 3986 的 resolve 会悄悄把它夹回根（`/dir/../../etc` → `/etc`），
     * 如果只信结果就丢了攻击意图，所以这里先按**原始引用**数 `..`。
     *
     * 合法的 `../img/a.png`（爬 1 层，文档在 1 层深）不受影响。
     */
    private fun traversalReason(ref: String, base: String): String? {
        if (ref.contains("://") || ref.startsWith("//")) return null
        if (ref.indexOf('\u0000') >= 0) return "NUL character in reference"
        val decoded = percentDecode(ref).replace('\\', '/')
        val climbs = decoded.split('/').count { it == ".." }
        if (climbs == 0) return null
        val depth = baseDirDepth(base)
        return if (climbs > depth) {
            "reference climbs above the document root ($climbs \"..\" vs depth $depth)"
        } else {
            null
        }
    }

    private fun baseDirDepth(base: String): Int {
        val uri = runCatching { URI(base) }.getOrNull() ?: return 0
        if (uri.scheme.equals("file", ignoreCase = true)) {
            val f = runCatching { File(uri) }.getOrNull() ?: return 0
            return f.absoluteFile.parentFile?.toPath()?.nameCount ?: 0
        }
        val path = uri.path.orEmpty().trimStart('/')
        val segs = path.split('/').filter { it.isNotEmpty() }
        return maxOf(0, segs.size - 1)
    }

    private fun percentDecode(s: String): String {
        if (!s.contains('%')) return s
        val out = ByteArrayOutputStream(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c == '%' && i + 2 < s.length) {
                val hi = Character.digit(s[i + 1], 16)
                val lo = Character.digit(s[i + 2], 16)
                if (hi >= 0 && lo >= 0) {
                    out.write(hi * 16 + lo)
                    i += 3
                    continue
                }
            }
            val bytes = c.toString().toByteArray(Charsets.UTF_8)
            out.write(bytes, 0, bytes.size)
            i++
        }
        return out.toString(Charsets.UTF_8)
    }

    // ── 小工具 ──────────────────────────────────────────────────────────

    private fun summary(): List<String> {
        if (dryRun) {
            val total = discovered.values.sum()
            val byKind = discovered.entries.joinToString(", ") { "${it.key}=${it.value}" }
            return listOf(
                "preview only: no files written",
                "found $total external resource reference(s)" +
                    if (byKind.isEmpty()) "" else " ($byKind)",
                "inlined data: URI reference(s): $inlined",
                "note: external CSS is not fetched in preview, so @import chains are not counted"
            )
        }
        val out = ArrayList<String>()
        out += "localized $localized asset(s), ${assetBytes} byte(s); " +
            "inlined $inlined data: URI reference(s); ${failed.size} failure(s)"
        if (scriptCount > 0) out += "removed $scriptCount <script> element(s)"
        if (skippedFrames > 0) out += "skipped $skippedFrames <iframe/object/embed> element(s)"
        return out
    }

    private fun short(s: String): String = if (s.length <= 120) s else s.take(117) + "..."

    private fun hash8(s: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        val d = md.digest(s.toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(8)
        for (i in 0 until 4) sb.append(String.format(Locale.ROOT, "%02x", d[i].toInt() and 0xFF))
        return sb.toString()
    }

    private fun withUtf8CssCharset(css: String): String {
        var body = css
        val re = Regex("""(?is)^\uFEFF?\s*@charset\s+["'][^"']*["']\s*;""")
        body = re.replace(body, "")
        return "@charset \"UTF-8\";\n" + body
    }

    // ── 属性 / 标签扫描 ─────────────────────────────────────────────────

    private fun attrValue(tag: String, name: String): String? {
        val re = Regex(
            """(?is)(?:^|\s)""" + Regex.escape(name) +
                """\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"""
        )
        val m = re.find(tag) ?: return null
        return m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
    }

    private fun replaceAttr(tag: String, name: String, value: String): String {
        val re = Regex(
            """(?is)(?:^|\s)""" + Regex.escape(name) +
                """\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"""
        )
        val m = re.find(tag) ?: return tag
        val prefix = m.value.substring(0, m.value.length - m.value.trimStart().length)
        return tag.replaceRange(m.range, "$prefix$name=\"${escapeAttr(value)}\"")
    }

    private fun removeAttr(tag: String, name: String): String {
        val re = Regex(
            """(?is)(?:^|\s)""" + Regex.escape(name) +
                """\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"""
        )
        val m = re.find(tag) ?: return tag
        return tag.removeRange(m.range)
    }

    /** `lt` 处 `<` 对应的 `>`（引号里的 `>` 不算）；找不到返回 -1。 */
    private fun tagEnd(html: String, lt: Int): Int {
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

    private fun tagName(raw: String): String {
        var i = 1
        while (i < raw.length && raw[i].isWhitespace()) i++
        val start = i
        while (i < raw.length && (raw[i].isLetterOrDigit() || raw[i] == ':' || raw[i] == '-')) i++
        return raw.substring(start, i).lowercase(Locale.ROOT)
    }

    /** 找 `</tag` 的位置（大小写不敏感，标签名后必须是空白或 `>`）。 */
    private fun indexOfCloseStart(html: String, from: Int, tag: String): Int {
        val needle = "</$tag"
        var i = from
        while (true) {
            val idx = html.indexOf(needle, i, ignoreCase = true)
            if (idx < 0) return -1
            val after = idx + needle.length
            if (after >= html.length || html[after] == '>' || html[after].isWhitespace()) return idx
            i = after
        }
    }

    /** 闭标签之后的下标；没有闭标签返回 -1。 */
    private fun indexOfCloseElement(html: String, from: Int, tag: String): Int {
        val start = indexOfCloseStart(html, from, tag)
        if (start < 0) return -1
        val gt = html.indexOf('>', start)
        return if (gt < 0) -1 else gt + 1
    }

    private fun decodeEntities(s: String): String {
        if (!s.contains('&')) return s
        val out = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c != '&') {
                out.append(c)
                i++
                continue
            }
            val semi = s.indexOf(';', i + 1)
            if (semi < 0 || semi - i > 12) {
                out.append(c)
                i++
                continue
            }
            val ent = s.substring(i + 1, semi)
            val rep: String? = when {
                ent == "amp" -> "&"
                ent == "lt" -> "<"
                ent == "gt" -> ">"
                ent == "quot" -> "\""
                ent == "apos" -> "'"
                ent == "nbsp" -> "\u00A0"
                ent.startsWith("#x", ignoreCase = true) ->
                    ent.substring(2).toIntOrNull(16)?.let { codePointToString(it) }
                ent.startsWith("#") -> ent.substring(1).toIntOrNull()?.let { codePointToString(it) }
                else -> null
            }
            if (rep != null) {
                out.append(rep)
                i = semi + 1
            } else {
                out.append(c)
                i++
            }
        }
        return out.toString()
    }

    private fun codePointToString(code: Int): String? =
        if (Character.isValidCodePoint(code) && code != 0) String(Character.toChars(code)) else null

    private fun escapeAttr(s: String): String = s
        .replace("&", "&amp;")
        .replace("\"", "&quot;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")

    private fun escapeCss(s: String): String = s.replace("\\", "\\\\").replace("\"", "\\\"")

    private companion object {
        /** 1×1 透明 GIF：下载失败时占位，保证 CSS 里不残留外网 URL。 */
        const val PLACEHOLDER_GIF =
            "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"

        val RESERVED_NAMES: Set<String> = buildSet {
            add("CON"); add("PRN"); add("AUX"); add("NUL")
            for (i in 1..9) { add("COM$i"); add("LPT$i") }
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  字符编码 —— HTML / CSS 共用
// ══════════════════════════════════════════════════════════════════════════

/**
 * 字节 → 文本。识别顺序与 `engine/WebImporter.decodeHtml` 保持一致：
 *
 *   1. BOM（UTF-8 / UTF-16LE / UTF-16BE）
 *   2. 显式 charset（HTTP `Content-Type`，CSS 的 `@charset`）
 *   3. HTML `<meta charset>` / `<meta http-equiv=Content-Type>` / XML 声明
 *   4. 严格 UTF-8
 *   5. 严格 GB18030（GBK/GB2312 的超集）
 *   6. 都不行 → UTF-8 带替换符（不让坏字节毁掉整次导入）
 */
internal object TextDecode {

    private val GB18030: Charset? = runCatching { Charset.forName("GB18030") }.getOrNull()

    fun decodeHtml(bytes: ByteArray, contentType: String? = null): String {
        if (bytes.isEmpty()) return ""
        bomDecode(bytes)?.let { return it }
        val declared = charsetFromContentType(contentType) ?: charsetFromMeta(bytes)
        if (declared != null) {
            charsetOf(declared)?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        }
        strictDecode(bytes, Charsets.UTF_8)?.let { return it }
        GB18030?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        return String(bytes, Charsets.UTF_8).removePrefix("\uFEFF")
    }

    fun decodeCss(bytes: ByteArray, contentType: String? = null): String {
        if (bytes.isEmpty()) return ""
        bomDecode(bytes)?.let { return it }
        val declared = charsetFromContentType(contentType) ?: charsetFromCss(bytes)
        if (declared != null) {
            charsetOf(declared)?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        }
        strictDecode(bytes, Charsets.UTF_8)?.let { return it }
        GB18030?.let { cs -> strictDecode(bytes, cs)?.let { return it } }
        return String(bytes, Charsets.UTF_8)
    }

    private fun bomDecode(bytes: ByteArray): String? {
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
        return null
    }

    fun charsetFromContentType(contentType: String?): String? {
        if (contentType.isNullOrBlank()) return null
        val m = Regex("""(?i)charset\s*=\s*["']?([A-Za-z0-9_\-:.]+)""").find(contentType)
            ?: return null
        return m.groupValues[1]
    }

    /** 从 HTML 头部（前 8KB，按 Latin-1 读）找编码声明。 */
    fun charsetFromMeta(bytes: ByteArray): String? {
        val head = String(bytes, 0, minOf(bytes.size, 8192), Charsets.ISO_8859_1)
        Regex("""(?is)<meta[^>]+charset\s*=\s*["']?\s*([A-Za-z0-9_\-:.]+)""")
            .find(head)?.let { return it.groupValues[1] }
        Regex("""(?i)<\?xml[^>]+encoding\s*=\s*["']([A-Za-z0-9_\-:.]+)["']""")
            .find(head)?.let { return it.groupValues[1] }
        return null
    }

    /** CSS `@charset "xxx";`（必须在文件最前面，按 ASCII 读）。 */
    fun charsetFromCss(bytes: ByteArray): String? {
        val head = String(bytes, 0, minOf(bytes.size, 1024), Charsets.ISO_8859_1)
        val m = Regex("""(?i)^\uFEFF?\s*@charset\s+["']([A-Za-z0-9_\-:.]+)["']\s*;""").find(head)
            ?: return null
        return m.groupValues[1]
    }

    fun charsetOf(name: String): Charset? {
        val n = name.trim().trim('"', '\'').lowercase(Locale.ROOT)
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
            .removePrefix("\uFEFF")
    }.getOrNull()
}

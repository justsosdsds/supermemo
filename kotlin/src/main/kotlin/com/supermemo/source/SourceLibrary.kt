package com.supermemo.source

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.SourceAnchor
import com.supermemo.core.SourceChapter
import com.supermemo.core.SourceDocument
import com.supermemo.core.SourceKind
import com.supermemo.core.SourceLibrary
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════
 *  原文库 —— `SourceLibrary` 的唯一实现（EPUB / HTML 共用）
 * ═══════════════════════════════════════════════════════════════
 *
 * 设计原则（用户 2026-12-04：「原文与学习内容分离，不要把整本书压成简化 HTML」）：
 *
 *   · `original.*`  **逐字节**复制用户给的原文件，永不改写。
 *   · `pages/`      渲染用的页面（EPUB 解出的 XHTML，资源引用重写为 `../assets/...`）。
 *   · `assets/`     CSS / 图片 / SVG / 字体，**保留 EPUB 内部目录结构**
 *                   （相对 OPF 目录解析后的路径，如 `Images/a.png`）。
 *   · `manifest.json` 资源清单 + 章节结构 + 元素关联（`SourceAnchor`）。
 *
 * 为什么不把正文塞进 Topic：
 *   Topic 的正文（Text 注册表 / `elements/<slot>.HTM`）是 SuperMemo 自己的富文本格式，
 *   把一整章 HTML 塞进去等于做了一次**有损再序列化**（样式、脚注、字体全部丢失），
 *   正是用户明令禁止的做法。所以 Topic 正文只放一个**引用标记**：
 *
 *   ```
 *   <div data-sm-source="src1/ch2" data-sm-page="pages/ch2.xhtml"></div>
 *   ```
 *
 *   阅读器看到 `data-sm-source` 就知道原文页在 `sources/src1/pages/ch2.xhtml`，
 *   用 JCEF 加载原始页面；`SourceAnchor` 记录摘录/挖空在原文中的码点位置。
 *   这样原文库可以整体搬走、重新导入，Topic 仍能通过 manifest 找回来。
 *
 * ── 给 HTML 导入模块的接口（另一个 agent 会用）──────────────────────
 *
 *   ```kotlin
 *   val lib = SourceLibraryImpl(collectionRoot = File("C:\\collection"))
 *   // 方式 A：直接用本类的 importSource 做「最小 HTML 落地」
 *   val doc = lib.importSource(File("C:\\x\\page.html"))
 *   // 方式 B（推荐 HTML 高保真导入）：自己把 pages/assets 落地后注册
 *   val id = lib.allocateSourceId()
 *   // ... 写 sources/<id>/pages/... 与 assets/...
 *   val doc = lib.registerSource(
 *       kind = SourceKind.HTML,
 *       originalFile = File("C:\\x\\page.html"),
 *       sourceId = id,
 *       title = "标题",
 *       chapters = listOf(SourceChapter("ch1", "标题", "pages/ch1.html", 0)),
 *       pages = listOf(SourcePage("pages/ch1.html", "page.html")),
 *       warnings = listOf(...)
 *   )
 *   ```
 *
 *   `registerSource` 会逐字节复制原文件、扫描 assets/ 统计真实资源数、写 manifest.json。
 *   章节号 / 页面路径由调用方决定，本类只做校验与持久化。
 *
 * 构造：
 *   `SourceLibraryImpl(collectionRoot: File, writer: CollectionWriter? = null)`
 *   `writer` 为空时 `importChapterAsTopic` 返回 null 并给出 `lastError`（不假装成功）。
 */

/**
 * 原文库的**注册侧**接口（不属于冻结契约，HTML 高保真导入用）。
 *
 * `SourceLibrary` 契约只给了 `importSource`；HTML 导入模块需要自己把
 * `pages/` + `assets/` 落地后再登记，所以额外提供本接口。
 * `SourceLibraryImpl` 同时实现 [SourceLibrary] 与 [SourceRegistrar]：
 *
 * ```kotlin
 * val lib = SourceLibraryImpl(collectionRoot, writer)   // 生产接线
 * val id = (lib as SourceRegistrar).allocateSourceId()
 * // …把 pages/ 与 assets/ 写进 lib.sourceDir(id)…
 * (lib as SourceRegistrar).registerSource(
 *     kind = SourceKind.HTML, originalFile = html, sourceId = id,
 *     title = title, chapters = chapters, pages = pages, warnings = warnings)
 * ```
 *
 * 只拿 `SourceLibrary` 接口的调用方可以 `lib as? SourceRegistrar` 做能力探测
 * （接口判断，不是反射）。
 */
interface SourceRegistrar {
    /** 分配未被占用的 sourceId（`src1`、`src2`…），不建目录。 */
    fun allocateSourceId(): String

    /** `sources/<sourceId>` 目录。 */
    fun sourceDir(sourceId: String): File

    /** 把已经落地好的原文登记进 manifest（会逐字节复制原文件 + 扫描 assets/）。 */
    fun registerSource(
        kind: SourceKind,
        originalFile: File,
        sourceId: String? = null,
        title: String = originalFile.nameWithoutExtension,
        chapters: List<SourceChapter>,
        assets: List<SourceAsset>? = null,
        pages: List<SourcePage> = emptyList(),
        warnings: List<String> = emptyList(),
        extra: Map<String, String> = emptyMap()
    ): SourceDocument?
}

class SourceLibraryImpl(
    /** 集合根目录（与 CollectionStore.root 同一个目录） */
    val collectionRoot: File,
    /** 建 Topic 用的事务入口（UI 线程的 CollectionStore）；可为空 */
    var writer: CollectionWriter? = null
) : SourceLibrary, SourceRegistrar {

    /** 最近一次失败/拒绝的原因（给 UI 明确提示用，绝不静默丢失） */
    var lastError: String? = null
        private set

    /** 原文根目录：`<collection>/sources` */
    val sourcesDir: File get() = File(collectionRoot, SOURCES_DIR)

    // ══════════════════════════════════════════════════════════════
    //  导入
    // ══════════════════════════════════════════════════════════════

    override fun importSource(file: java.io.File, kind: SourceKind?): SourceDocument? {
        lastError = null
        if (!file.isFile) {
            lastError = "原文文件不存在：${file.absolutePath}"
            return null
        }
        if (file.length() == 0L) {
            lastError = "原文文件为空：${file.name}"
            return null
        }
        val k = kind ?: detectKind(file)
        return try {
            when (k) {
                SourceKind.EPUB -> importEpubFile(file)
                SourceKind.HTML -> importHtmlFile(file)
                SourceKind.PDF -> importPdfFile(file)
                SourceKind.IMAGE -> importImageFile(file)
                else -> {
                    lastError = "不支持的原文格式：$k（当前支持 EPUB / HTML / PDF / 图片；Markdown / 纯文本请先转成 HTML）"
                    null
                }
            }
        } catch (e: EpubImportException) {
            lastError = e.message ?: "EPUB 导入失败"
            null
        } catch (e: Exception) {
            lastError = "导入失败（${k}）：${e.message}"
            null
        }
    }

    /**
     * EPUB 导入：先解析（DRM/结构错误在这里明确失败，不落地半成品），
     * 再复制原文件 → 解页面/资源 → 写 manifest。
     */
    /**
     * PDF 导入：只复制原文件 + 生成一个**极轻量的壳页面**。
     *
     * 刻意不做的事（用户明确要求）：
     *   · 不把 PDF 预先转成图片 —— 整本几百页转图既慢又占空间
     *   · 不改动原文件 —— `original.pdf` 是逐字节副本
     *
     * 页面里只有一句 `<div data-pdf="../original.pdf">`，
     * 真正的渲染由 PDF.js 在阅读时**按需**完成（只画当前可视页）。
     * 壳页面本身是机器无关的相对路径，换机器/挪集合都能用。
     */
    private fun importPdfFile(pdf: File): SourceDocument? {
        val (sourceId, dir) = newSourceDir()
        try {
            val original = File(dir, "original.pdf")
            pdf.copyTo(original, overwrite = true)
            val sha = sha256(original)

            val pagesDir = File(dir, "pages")
            pagesDir.mkdirs()
            val pageName = "p1.xhtml"
            File(pagesDir, pageName).writeText(pdfShellPage(pdf.nameWithoutExtension), Charsets.UTF_8)

            val chapter = SourceChapter(
                id = "pdf",
                title = pdf.nameWithoutExtension.ifBlank { "PDF 文档" },
                renderPath = "pages/$pageName",
                depth = 0,
                cfi = ""
            )
            val doc = SourceDocument(
                sourceId = sourceId,
                kind = SourceKind.PDF,
                originalName = pdf.name,
                originalPath = original.absolutePath,
                title = pdf.nameWithoutExtension.ifBlank { pdf.name },
                chapters = listOf(chapter),
                assetCount = 0,
                assetBytes = pdf.length(),
                warnings = emptyList()
            )
            val extra = linkedMapOf(
                "importer" to "PdfImporter",
                "originalFile" to "original.pdf",
                "sha256" to sha,
                "pageCount" to "0",          // 阅读时由 PDF.js 回报真实页数
                "renderedBy" to "pdfjs"
            )
            saveManifest(doc, emptyList(), emptyList(), emptyList(), extra, emptyList())
            return doc
        } catch (e: Exception) {
            runCatching { dir.deleteRecursively() }
            throw e
        }
    }

    /** PDF 壳页面：只有一个容器，渲染交给注入的 PDF.js */
    private fun pdfShellPage(title: String): String = """
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" lang="zh-CN">
<head>
<meta charset="utf-8" />
<title>${title.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")}</title>
<style type="text/css">
  html, body { margin: 0; padding: 0; background: #1c1f24; color: #d7dbe0;
    font-family: system-ui, "Segoe UI", "Microsoft YaHei", sans-serif; overflow-x: hidden; }
  #sm-pdf-root { width: 100%; }
</style>
</head>
<body>
<div id="sm-pdf-root" data-pdf="../original.pdf" />
</body>
</html>
""".trimIndent()

    /**
     * 图片导入（JPG / PNG / WebP）：同样只保留原文件 + 壳页面。
     *
     * 图片不重编码 —— 原文件即权威副本；页面里直接引用它，
     * 缩放时由浏览器按原图像素重采样，不做二次压缩。
     */
    private fun importImageFile(img: File): SourceDocument? {
        val (sourceId, dir) = newSourceDir()
        try {
            val ext = img.extension.lowercase()
            val safeExt = when (ext) {
                "jpg", "jpeg", "png", "webp" -> ext
                else -> "png"
            }
            val original = File(dir, "original.$safeExt")
            img.copyTo(original, overwrite = true)
            val sha = sha256(original)

            val pagesDir = File(dir, "pages")
            pagesDir.mkdirs()
            val pageName = "p1.xhtml"
            File(pagesDir, pageName).writeText(
                imageShellPage(img.nameWithoutExtension, safeExt), Charsets.UTF_8
            )

            val chapter = SourceChapter(
                id = "img",
                title = img.nameWithoutExtension.ifBlank { img.name },
                renderPath = "pages/$pageName",
                depth = 0,
                cfi = ""
            )
            val doc = SourceDocument(
                sourceId = sourceId,
                kind = SourceKind.IMAGE,
                originalName = img.name,
                originalPath = original.absolutePath,
                title = img.nameWithoutExtension.ifBlank { img.name },
                chapters = listOf(chapter),
                assetCount = 1,
                assetBytes = img.length(),
                warnings = emptyList()
            )
            val extra = linkedMapOf(
                "importer" to "ImageImporter",
                "originalFile" to "original.$safeExt",
                "sha256" to sha,
                "renderedBy" to "html"
            )
            saveManifest(doc, emptyList(), emptyList(), emptyList(), extra, emptyList())
            return doc
        } catch (e: Exception) {
            runCatching { dir.deleteRecursively() }
            throw e
        }
    }

    private fun imageShellPage(title: String, ext: String): String = """
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" lang="zh-CN">
<head>
<meta charset="utf-8" />
<title>${title.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")}</title>
<style type="text/css">
  html, body { margin: 0; padding: 0; background: #1c1f24; }
  #sm-img-root { min-height: 100vh; display: flex; align-items: flex-start;
    justify-content: center; padding: 8px; box-sizing: border-box; }
  #sm-img-root img { max-width: 100%; height: auto; display: block;
    box-shadow: 0 2px 16px rgba(0,0,0,0.45); }
</style>
</head>
<body>
<div id="sm-img-root">
  <img src="../original.${ext}" alt="" />
</div>
</body>
</html>
""".trimIndent()

    private fun importEpubFile(epub: File): SourceDocument? {
        val (sourceId, dir) = newSourceDir()
        try {
            // 1) 解包（内部先 parse，DRM 直接抛 EpubImportException；不会留下半成品）
            val extracted = EpubExtractor.extract(epub, dir)

            // 2) 原文件逐字节复制（唯一权威副本）
            val original = File(dir, "original.epub")
            epub.copyTo(original, overwrite = true)
            val sha = sha256(original)

            // 3) 描述 + manifest
            val doc = SourceDocument(
                sourceId = sourceId,
                kind = SourceKind.EPUB,
                originalName = epub.name,
                originalPath = original.absolutePath,
                title = extracted.title,
                chapters = extracted.chapters,
                assetCount = extracted.assets.size,
                assetBytes = extracted.assets.sumOf { it.bytes },
                warnings = extracted.warnings
            )
            val extra = linkedMapOf(
                "importer" to "EpubImporterImpl",
                "epubVersion" to extracted.version,
                "tocSource" to extracted.tocSource,
                "fixedLayout" to extracted.fixedLayout.toString(),
                "originalFile" to "original.epub",
                "sha256" to sha
            )
            saveManifest(doc, extracted.assets, extracted.pages, emptyList(), extra, extracted.tocNodes)
            return doc
        } catch (e: Exception) {
            // 失败不留半成品目录（verify() 不会被残缺目录污染）
            runCatching { dir.deleteRecursively() }
            throw e
        }
    }

    /**
     * HTML 的最小落地（高保真版本由 HTML 导入模块负责：
     * 它应自己写 pages/assets，然后调用 [registerSource]）。
     *
     * 这里做的是「保底可用」：
     *   · 原文件逐字节复制；
     *   · 页面原样复制到 pages/ch1.html（**不改写正文**）；
     *   · 同目录下被相对引用的本地资源复制到 assets/（保留相对结构）；
     *   · 引用重写为 `../assets/...`；
     *   · 外链（http/https/data）不下载，只记 warning。
     */
    private fun importHtmlFile(html: File): SourceDocument? {
        val id = allocateSourceId()
        val dir = sourceDir(id)
        if (!dir.mkdirs() && !dir.isDirectory) {
            lastError = "无法创建原文目录：${dir.absolutePath}"
            return null
        }
        val ext = html.extension.lowercase(Locale.ROOT).ifEmpty { "html" }
        val original = File(dir, "original.$ext")
        html.copyTo(original, overwrite = true)

        val pagesDir = File(dir, "pages").apply { mkdirs() }
        val assetsDir = File(dir, "assets").apply { mkdirs() }
        val pageName = "ch1.$ext"
        val pageOut = File(pagesDir, pageName)

        val htmlBytes = html.readBytes()
        val decoded = TextCodec.decode(htmlBytes)
        val warnings = LinkedHashSet<String>()
        val missing = LinkedHashSet<String>()

        // 收集本地相对资源 → assets/<相对路径>（相对 HTML 所在目录），并记录映射
        val baseDir = html.parentFile ?: File(".")
        val assetMap = LinkedHashMap<String, String>()
        val assetFiles = LinkedHashMap<String, File>()
        collectLocalRefs(decoded.text).forEach { ref ->
            if (isExternalRef(ref)) {
                warnings.add("外部资源未下载：$ref")
                return@forEach
            }
            val pathPart = ref.substringBefore('#').substringBefore('?')
            if (pathPart.isBlank()) return@forEach
            val resolved = resolveDiskPath(baseDir, pathPart)
            if (resolved == null || !resolved.isFile) {
                missing.add(ref)
                return@forEach
            }
            val rel = resolved.relativeTo(baseDir).invariantSeparatorsPath
            if (rel.startsWith("..")) {
                missing.add(ref)
                return@forEach
            }
            assetMap[rel] = rel
            assetFiles[rel] = resolved
        }
        assetFiles.forEach { (rel, src) ->
            val out = File(assetsDir, rel.replace('/', File.separatorChar))
            out.parentFile?.mkdirs()
            runCatching { src.copyTo(out, overwrite = true) }
                .onFailure { missing.add(rel) }
        }

        val rewritten = RefRewriter.rewrite(decoded.text, "index.$ext", emptyMap(), assetMap, missing)
        // 引用改写后再汇总缺失（两轮都会往 missing 里加）
        missing.forEach { warnings.add("页面引用了缺失的本地资源：$it（已保留原引用，加载时可能 404）") }
        pageOut.writeBytes(TextCodec.encode(decoded, rewritten))

        val doc = SourceDocument(
            sourceId = id,
            kind = SourceKind.HTML,
            originalName = html.name,
            originalPath = original.absolutePath,
            title = HtmlText.title(decoded.text) ?: html.nameWithoutExtension,
            chapters = listOf(
                SourceChapter(
                    id = "ch1",
                    title = HtmlText.title(decoded.text) ?: html.nameWithoutExtension,
                    renderPath = "pages/$pageName",
                    depth = 0
                )
            ),
            assetCount = assetFiles.size,
            assetBytes = assetFiles.values.sumOf { runCatching { it.length() }.getOrDefault(0L) },
            warnings = warnings.toList()
        )
        // 真正落盘的文件数（复制失败的已剔除）
        val assets = assetFiles.keys.filter { File(assetsDir, it.replace('/', File.separatorChar)).isFile }
            .map { rel ->
                val f = File(assetsDir, rel.replace('/', File.separatorChar))
                SourceAsset(rel, f.length(), mediaTypeOf(rel), categoryOf(mediaTypeOf(rel), rel))
            }
        saveManifest(
            doc.copy(assetCount = assets.size, assetBytes = assets.sumOf { it.bytes }),
            assets,
            listOf(SourcePage("pages/$pageName", "index.$ext")),
            emptyList(),
            linkedMapOf(
                "importer" to "SourceLibraryImpl/html-minimal",
                "originalFile" to original.name,
                "sha256" to sha256(original)
            )
        )
        return source(id)
    }

    // ══════════════════════════════════════════════════════════════
    //  查询
    // ══════════════════════════════════════════════════════════════

    override fun sources(): List<SourceDocument> {
        val dirs = sourcesDir.listFiles { f -> f.isDirectory } ?: return emptyList()
        return dirs
            .mapNotNull { dir ->
                val mf = readManifest(dir) ?: return@mapNotNull null
                if (mf.removed) null else toDocument(dir, mf)
            }
            .sortedBy { idNumber(it.sourceId) }
    }

    override fun source(sourceId: String): SourceDocument? {
        val dir = sourceDirOrNull(sourceId) ?: return null
        val mf = readManifest(dir) ?: return null
        if (mf.removed) return null
        return toDocument(dir, mf)
    }

    /** 某份原文的 manifest 原始结构（HTML 模块可用来确认章节/资源）。 */
    internal fun manifestOf(sourceId: String): SourceManifest? {
        val dir = sourceDirOrNull(sourceId) ?: return null
        return readManifest(dir)
    }

    // ══════════════════════════════════════════════════════════════
    //  Topic 关联
    // ══════════════════════════════════════════════════════════════

    /**
     * 把一章建成 Topic。
     *
     * 正文只写引用标记，**不复制原文**（理由见类注释）。
     * 同时写一条 0..0 的 [SourceAnchor]，让 `anchorOf(slot)` 立刻能查回来。
     */
    /**
     * 把**整本书**建成一个 Topic（不拆章节）。
     *
     * 与 [importChapterAsTopic] 的区别：
     *   · 标题用**书名**（manifest.title），不是章节标题
     *   · 正文标记指向**第一章**的页面 —— 阅读器打开就是第一章
     *   · 不再为后续章节建任何元素；章节切换靠阅读器里的目录侧栏
     *
     * 目录数据不落在这里：阅读器在打开时会从 manifest.chapters 现取，
     * 这样重新导入/换机器也不会出现「目录和数据不同步」。
     */
    fun importBookAsTopic(sourceId: String, parentSlot: Int): Int? {
        lastError = null
        val dir = sourceDirOrNull(sourceId) ?: run {
            lastError = "原文不存在：$sourceId"
            return null
        }
        val mf = readManifest(dir) ?: run {
            lastError = "原文 manifest 读取失败：$sourceId"
            return null
        }
        val w = writer ?: run {
            lastError = "原文库未绑定 CollectionWriter，无法建 Topic"
            return null
        }
        val first = mf.chapters.firstOrNull { !it.renderPath.isNullOrBlank() } ?: run {
            lastError = "原文没有可读章节：$sourceId"
            return null
        }
        if (!File(dir, first.renderPath).isFile) {
            lastError = "页面缺失：sources/$sourceId/${first.renderPath}"
            return null
        }
        val title = mf.title.ifBlank { mf.originalName }.ifBlank { sourceId }
        // 标记里额外带 data-sm-book="1"，UI 用它判断「这是一个书籍元素」
        val marker = "<div data-sm-source=\"$sourceId/${first.id}\" " +
            "data-sm-page=\"${xmlEscape(first.renderPath)}\" data-sm-book=\"1\"></div>"
        return try {
            var created = 0
            w.transaction {
                created = createElement(parentSlot, ElementType.TOPIC, title, marker)
            }
            if (created <= 0) {
                lastError = "建书籍 Topic 失败：createElement 返回 0"
                return null
            }
            // 和 importChapterAsTopic 一样记下「槽位 → 原文」：
            //   chapters[0].topicSlot = 槽位（slotsOfSource 靠它）
            //   anchors += 一条 slot → sourceId/chapterId（摘录回原文靠它）
            val newChapters = mf.chapters.map {
                if (it.id == first.id) it.copy(topicSlot = created) else it
            }
            val newAnchors = mf.anchors.filterNot { it.slot == created } +
                SourceAnchor(
                    sourceId = sourceId,
                    chapterId = first.id,
                    startCodepoint = 0,
                    endCodepoint = 0,
                    slot = created,
                    cfi = first.cfi
                )
            writeManifest(dir, mf.copy(chapters = newChapters, anchors = newAnchors))
            created
        } catch (e: Exception) {
            lastError = "建书籍 Topic 失败：${e.message}"
            null
        }
    }

    override fun importChapterAsTopic(sourceId: String, chapterId: String, parentSlot: Int): Int? {
        lastError = null
        val dir = sourceDirOrNull(sourceId) ?: run {
            lastError = "原文不存在：$sourceId"
            return null
        }
        val mf = readManifest(dir) ?: run {
            lastError = "原文 manifest 读取失败：$sourceId"
            return null
        }
        val chapter = mf.chapters.firstOrNull { it.id == chapterId } ?: run {
            lastError = "章节不存在：$sourceId/$chapterId"
            return null
        }
        val w = writer ?: run {
            lastError = "原文库未绑定 CollectionWriter，无法建 Topic（先用 writer = ... 绑定集合）"
            return null
        }
        if (!chapter.renderPath.isNullOrBlank() && !File(dir, chapter.renderPath).isFile) {
            lastError = "章节页面缺失：sources/$sourceId/${chapter.renderPath}"
            return null
        }

        val title = chapter.title.ifBlank { chapterId }
        val marker = "<div data-sm-source=\"$sourceId/$chapterId\" " +
            "data-sm-page=\"${xmlEscape(chapter.renderPath)}\"></div>"
        val slot: Int = try {
            var created = 0
            w.transaction {
                created = createElement(parentSlot, ElementType.TOPIC, title, marker)
            }
            created
        } catch (e: Exception) {
            lastError = "建 Topic 失败：${e.message}"
            return null
        }
        if (slot <= 0) {
            lastError = "建 Topic 失败：createElement 返回 0（parentSlot=$parentSlot 非法？）"
            return null
        }

        val newChapters = mf.chapters.map { if (it.id == chapterId) it.copy(topicSlot = slot) else it }
        val newAnchors = mf.anchors.filterNot { it.slot == slot } +
            SourceAnchor(
                sourceId = sourceId,
                chapterId = chapterId,
                startCodepoint = 0,
                endCodepoint = 0,
                slot = slot,
                cfi = chapter.cfi
            )
        val newMf = mf.copy(chapters = newChapters, anchors = newAnchors)
        writeManifest(dir, newMf)
        return slot
    }

    // ══════════════════════════════════════════════════════════════
    //  目录 / 小节级 Topic（EPUB 的「小节加入增量阅读队列」）
    // ══════════════════════════════════════════════════════════════

    // ══════════════════════════════════════════════════════════════
    //  区域摘录标记（在原文页上画彩色边框）
    // ══════════════════════════════════════════════════════════════

    /**
     * 记录一条区域摘录标记。
     *
     * 存进 manifest 的 extra["regions"]（JSON 数组），而不是单独文件：
     *   · manifest 本来就随集合备份，不用改备份逻辑
     *   · 一条区域只有 6 个数字，几百条也就几十 KB
     *
     * 坐标是**比例**（0..1），与缩放无关。
     */
    fun addRegionMarker(
        sourceId: String,
        slot: Int,
        page: Int,
        rx: Double,
        ry: Double,
        rw: Double,
        rh: Double
    ): Boolean {
        val dir = sourceDirOrNull(sourceId) ?: return false
        val mf = readManifest(dir) ?: return false
        val list = parseRegions(mf.extra["regions"])
            .filterNot { it.slot == slot } + RegionMarker(slot, page, rx, ry, rw, rh)
        val json = list.joinToString(",", "[", "]") { m ->
            "{\"slot\":" + m.slot + ",\"page\":" + m.page +
                ",\"rx\":" + fmt6(m.rx) + ",\"ry\":" + fmt6(m.ry) +
                ",\"rw\":" + fmt6(m.rw) + ",\"rh\":" + fmt6(m.rh) + "}"
        }
        val extra = LinkedHashMap(mf.extra)
        extra["regions"] = json
        runCatching { writeManifest(dir, mf.copy(extra = extra)) }.getOrElse { return false }
        return true
    }

    // ── 折页状态（独立持久化，原文一个字节都不改） ────────────

    /**
     * 记录 / 取消一条折叠。
     *
     * 存 manifest 的 extra["folds"]：`[{"slot":14,"index":3,"text":"..."}]`
     *  · 按 slot 分开：同一个原文页上，不同元素可以有不同的折叠
     *  · 带 text 前缀：页面结构变化导致索引漂移时，可以按文本重新定位
     */
    fun setFold(sourceId: String, slot: Int, index: Int, folded: Boolean, text: String): Boolean {
        val dir = sourceDirOrNull(sourceId) ?: return false
        val mf = readManifest(dir) ?: return false
        val list = parseFolds(mf.extra["folds"]).toMutableList()
        list.removeAll { it.slot == slot && it.index == index }
        if (folded) list.add(FoldMarker(slot, index, text.take(80)))
        val json = list.joinToString(",", "[", "]") { m ->
            "{\"slot\":" + m.slot + ",\"index\":" + m.index +
                ",\"text\":\"" + jsonEsc(m.text) + "\"}"
        }
        val extra = LinkedHashMap(mf.extra)
        if (list.isEmpty()) extra.remove("folds") else extra["folds"] = json
        runCatching { writeManifest(dir, mf.copy(extra = extra)) }.getOrElse { return false }
        return true
    }

    fun foldsOf(sourceId: String): List<FoldMarker> {
        val dir = sourceDirOrNull(sourceId) ?: return emptyList()
        val mf = readManifest(dir) ?: return emptyList()
        return parseFolds(mf.extra["folds"])
    }

    private fun jsonEsc(s: String): String {
        val sb = StringBuilder(s.length + 8)
        for (c in s) {
            when (c) {
                '\\' -> sb.append("\\\\"); '"' -> sb.append("\\\"")
                '\n' -> sb.append("\\n"); '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> if (c < ' ') sb.append(' ') else sb.append(c)
            }
        }
        return sb.toString()
    }

    private fun parseFolds(json: String?): List<FoldMarker> {
        if (json.isNullOrBlank()) return emptyList()
        val out = ArrayList<FoldMarker>()
        for (m in Regex("\\{[^}]*\\}").findAll(json)) {
            val t = m.value
            val slot = Regex("\"slot\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull() ?: continue
            val idx = Regex("\"index\"\\s*:\\s*(-?\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull() ?: 0
            val text = Regex("\"text\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"").find(t)?.groupValues?.get(1).orEmpty()
            out.add(FoldMarker(slot, idx, text))
        }
        return out
    }

    /** 记录一条 PDF/图片的纵向区间折叠 */
    fun setBandFold(
        sourceId: String,
        slot: Int,
        page: Int,
        ry: Double,
        rh: Double,
        folded: Boolean = true
    ): Boolean {
        val dir = sourceDirOrNull(sourceId) ?: return false
        val mf = readManifest(dir) ?: return false
        val cur = mf.extra["bandfolds"] ?: "[]"
        // 同一条折叠（同 slot/page/ry）只保留一份，替换它的 folded 状态
        val kept = Regex("\\{[^}]*\\}").findAll(cur).map { it.value }.filter { t ->
            val s = Regex("\"slot\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull()
            val pg = Regex("\"page\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull()
            val r = Regex("\"ry\"\\s*:\\s*(-?[0-9.eE+-]+)").find(t)?.groupValues?.get(1)?.toDoubleOrNull()
            !(s == slot && pg == page && r != null && Math.abs(r - ry) <= 0.0005)
        }.toList()
        val entry = "{\"slot\":" + slot + ",\"page\":" + page +
            ",\"ry\":" + fmt6(ry) + ",\"rh\":" + fmt6(rh) +
            ",\"folded\":" + (if (folded) "true" else "false") + "}"
        val merged = (kept + entry).joinToString(",", "[", "]")
        val extra = LinkedHashMap(mf.extra)
        extra["bandfolds"] = merged
        runCatching { writeManifest(dir, mf.copy(extra = extra)) }.getOrElse { return false }
        return true
    }

    /** 移除一条区间折叠（用户点「展开」时调用） */
    fun removeBandFold(sourceId: String, slot: Int, ry: Double): Boolean {
        val dir = sourceDirOrNull(sourceId) ?: return false
        val mf = readManifest(dir) ?: return false
        val cur = mf.extra["bandfolds"] ?: return true
        val kept = Regex("\\{[^}]*\\}").findAll(cur).map { it.value }.filter { t ->
            val s = Regex("\"slot\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull()
            val r = Regex("\"ry\"\\s*:\\s*(-?[0-9.eE+-]+)").find(t)?.groupValues?.get(1)?.toDoubleOrNull()
            if (s != slot || r == null) true else Math.abs(r - ry) > 0.0001
        }.toList()
        val extra = LinkedHashMap(mf.extra)
        if (kept.isEmpty()) extra.remove("bandfolds") else extra["bandfolds"] = kept.joinToString(",", "[", "]")
        return runCatching { writeManifest(dir, mf.copy(extra = extra)) }.isSuccess
    }

    /** 某元素的所有区间折叠（只在打开该元素时应用） */
    fun bandsOf(sourceId: String, slot: Int): List<DoubleArray> {
        val dir = sourceDirOrNull(sourceId) ?: return emptyList()
        val mf = readManifest(dir) ?: return emptyList()
        val json = mf.extra["bandfolds"] ?: return emptyList()
        return Regex("\\{[^}]*\\}").findAll(json).mapNotNull { m ->
            val t = m.value
            val s = Regex("\"slot\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull() ?: return@mapNotNull null
            if (s != slot) return@mapNotNull null
            val page = Regex("\"page\"\\s*:\\s*(\\d+)").find(t)?.groupValues?.get(1)?.toIntOrNull() ?: 0
            val ry = Regex("\"ry\"\\s*:\\s*(-?[0-9.eE+-]+)").find(t)?.groupValues?.get(1)?.toDoubleOrNull() ?: 0.0
            val rh = Regex("\"rh\"\\s*:\\s*(-?[0-9.eE+-]+)").find(t)?.groupValues?.get(1)?.toDoubleOrNull() ?: 0.0
            // 第 4 位：1 = 折叠中，0 = 已展开（展开后仍要画细标记，供再折叠/删除）
            val folded = if (t.contains("\"folded\":false")) 0.0 else 1.0
            doubleArrayOf(page.toDouble(), ry, rh, folded)
        }.toList()
    }
    /** 某份原文上所有区域摘录标记 */
    fun regionsOf(sourceId: String): List<RegionMarker> {
        val dir = sourceDirOrNull(sourceId) ?: return emptyList()
        val mf = readManifest(dir) ?: return emptyList()
        return parseRegions(mf.extra["regions"])
    }

    private fun fmt6(d: Double): String = String.format(java.util.Locale.ROOT, "%.6f", d)

    private fun parseRegions(json: String?): List<RegionMarker> {
        if (json.isNullOrBlank()) return emptyList()
        val out = ArrayList<RegionMarker>()
        val re = Regex("\\{[^}]*\\}")
        for (m in re.findAll(json)) {
            val t = m.value
            fun num(k: String): Double? =
                Regex("\"" + k + "\"\\s*:\\s*(-?[0-9.eE+-]+)")
                    .find(t)?.groupValues?.get(1)?.toDoubleOrNull()
            fun int(k: String): Int? = num(k)?.toInt()
            val slot = int("slot") ?: continue
            out.add(
                RegionMarker(
                    slot = slot,
                    page = int("page") ?: 1,
                    rx = num("rx") ?: 0.0,
                    ry = num("ry") ?: 0.0,
                    rw = num("rw") ?: 0.0,
                    rh = num("rh") ?: 0.0
                )
            )
        }
        return out
    }

    /** 目录节点（含同一 XHTML 内的小节）。索引与 [importTocNodeAsTopic] 的 tocIndex 对应。 */
    fun tocOf(sourceId: String): List<SourceTocNode> {
        val dir = sourceDirOrNull(sourceId) ?: return emptyList()
        return readManifest(dir)?.toc ?: emptyList()
    }

    /**
     * 把目录里的「小节」建成独立 Topic（同一 XHTML 内的 `#fragment`）。
     *
     * 与 [importChapterAsTopic] 的区别：正文标记带 `#fragment`，
     * 阅读器可定位到小节；锚点仍归到所属章节，CFI 沿用章节起点（精确到段的
     * CFI 由 J-bridge 渲染时生成）。
     */
    fun importTocNodeAsTopic(sourceId: String, tocIndex: Int, parentSlot: Int): Int? {
        lastError = null
        val dir = sourceDirOrNull(sourceId) ?: run {
            lastError = "原文不存在：$sourceId"
            return null
        }
        val mf = readManifest(dir) ?: run {
            lastError = "原文 manifest 读取失败：$sourceId"
            return null
        }
        val node = mf.toc.getOrNull(tocIndex) ?: run {
            lastError = "目录节点不存在：$sourceId#$tocIndex（共 ${mf.toc.size} 个）"
            return null
        }
        val chapter = mf.chapters.firstOrNull { it.id == node.chapterId } ?: run {
            lastError = "目录节点指向的章节不存在：${node.chapterId}"
            return null
        }
        val w = writer ?: run {
            lastError = "原文库未绑定 CollectionWriter，无法建 Topic（先用 writer = ... 绑定集合）"
            return null
        }
        if (chapter.renderPath.isBlank() || !File(dir, chapter.renderPath).isFile) {
            lastError = "章节页面缺失：sources/$sourceId/${chapter.renderPath}"
            return null
        }

        val title = node.title.ifBlank { chapter.title }
        val ref = if (node.fragment.isBlank()) {
            "$sourceId/${node.chapterId}"
        } else {
            "$sourceId/${node.chapterId}#${node.fragment}"
        }
        val marker = "<div data-sm-source=\"${xmlEscape(ref)}\" " +
            "data-sm-page=\"${xmlEscape(chapter.renderPath)}\"></div>"
        val slot: Int = try {
            var created = 0
            w.transaction {
                created = createElement(parentSlot, ElementType.TOPIC, title, marker)
            }
            created
        } catch (e: Exception) {
            lastError = "建 Topic 失败：${e.message}"
            return null
        }
        if (slot <= 0) {
            lastError = "建 Topic 失败：createElement 返回 0（parentSlot=$parentSlot 非法？）"
            return null
        }

        val newToc = mf.toc.mapIndexed { i, n -> if (i == tocIndex) n.copy(topicSlot = slot) else n }
        val newAnchors = mf.anchors.filterNot { it.slot == slot } +
            SourceAnchor(
                sourceId = sourceId,
                chapterId = node.chapterId,
                startCodepoint = 0,
                endCodepoint = 0,
                slot = slot,
                cfi = node.cfi
            )
        writeManifest(dir, mf.copy(toc = newToc, anchors = newAnchors))
        return slot
    }

    override fun bindAnchor(anchor: SourceAnchor) {
        lastError = null
        val dir = sourceDirOrNull(anchor.sourceId) ?: run {
            lastError = "原文不存在：${anchor.sourceId}"
            return
        }
        val mf = readManifest(dir) ?: run {
            lastError = "原文 manifest 读取失败：${anchor.sourceId}"
            return
        }
        if (mf.chapters.none { it.id == anchor.chapterId }) {
            lastError = "章节不存在：${anchor.sourceId}/${anchor.chapterId}"
            return
        }
        // 一个元素只有一个「原文来源」：同 slot 覆盖
        val anchors = mf.anchors.filterNot { it.slot == anchor.slot } + anchor
        writeManifest(dir, mf.copy(anchors = anchors))
    }

    override fun anchorOf(slot: Int): SourceAnchor? {
        val dirs = sourcesDir.listFiles { f -> f.isDirectory } ?: return null
        for (dir in dirs.sortedBy { idNumber(it.name) }) {
            val mf = readManifest(dir) ?: continue
            if (mf.removed) continue
            mf.anchors.firstOrNull { it.slot == slot }?.let { return it }
        }
        return null
    }

    override fun slotsOfSource(sourceId: String): List<Int> {
        val dir = sourceDirOrNull(sourceId) ?: return emptyList()
        val mf = readManifest(dir) ?: return emptyList()
        val slots = LinkedHashSet<Int>()
        mf.chapters.forEach { if (it.topicSlot > 0) slots.add(it.topicSlot) }
        mf.toc.forEach { if (it.topicSlot > 0) slots.add(it.topicSlot) }
        mf.anchors.forEach { slots.add(it.slot) }
        return slots.toList().sorted()
    }

    // ══════════════════════════════════════════════════════════════
    //  删除 / 校验
    // ══════════════════════════════════════════════════════════════

    override fun removeSource(sourceId: String, deleteFiles: Boolean): Boolean {
        lastError = null
        val dir = sourceDirOrNull(sourceId) ?: run {
            lastError = "原文不存在：$sourceId"
            return false
        }
        return try {
            if (deleteFiles) {
                dir.deleteRecursively()
            } else {
                // 保留文件但标记移除：已摘录的元素（Topic/Item）一个都不动
                val mf = readManifest(dir) ?: run {
                    lastError = "原文 manifest 读取失败：$sourceId"
                    return false
                }
                writeManifest(dir, mf.copy(removed = true))
            }
            true
        } catch (e: Exception) {
            lastError = "删除原文失败：${e.message}"
            false
        }
    }

    override fun verify(): List<String> {
        val problems = ArrayList<String>()
        val dirs = sourcesDir.listFiles { f -> f.isDirectory } ?: return problems
        for (dir in dirs.sortedBy { it.name }) {
            val mf = readManifest(dir)
            if (mf == null) {
                // 有目录没 manifest：半成品/损坏
                problems.add("${dir.name}: 缺少或无法解析 manifest.json")
                continue
            }
            if (mf.removed) continue
            val original = storedOriginal(dir, mf)
            if (original == null || !original.isFile) {
                problems.add("${mf.sourceId}: 原始文件缺失（${dir.name}/original.*）")
            } else {
                val sha = mf.extra["sha256"]
                if (!sha.isNullOrBlank() && sha256(original) != sha) {
                    problems.add("${mf.sourceId}: 原始文件被改动（SHA-256 与导入时不一致）")
                }
            }
            // 页面
            mf.chapters.forEach { ch ->
                if (ch.renderPath.isBlank()) {
                    problems.add("${mf.sourceId}: 章节 ${ch.id} 没有 renderPath")
                } else if (!File(dir, ch.renderPath).isFile) {
                    problems.add("${mf.sourceId}: 章节页面缺失 ${ch.renderPath}（章节 ${ch.id}）")
                }
            }
            // 资源数量
            val assetsDir = File(dir, "assets")
            val actual = assetsDir.walkTopDown().filter { it.isFile }.toList()
            if (actual.size != mf.assetCount) {
                problems.add(
                    "${mf.sourceId}: 资源数量不符（manifest=${mf.assetCount}，磁盘=${actual.size}）"
                )
            }
            if (mf.assets.size != mf.assetCount) {
                problems.add("${mf.sourceId}: manifest 资源清单条数(${mf.assets.size})与 assetCount(${mf.assetCount})不一致")
            }
            mf.assets.forEach { a ->
                val f = File(assetsDir, a.path.replace('/', File.separatorChar))
                if (!f.isFile) {
                    problems.add("${mf.sourceId}: 资源缺失 ${a.path}")
                } else if (a.bytes > 0 && f.length() != a.bytes) {
                    problems.add("${mf.sourceId}: 资源大小变化 ${a.path}（${a.bytes} → ${f.length()}）")
                }
            }
        }
        return problems
    }

    // ══════════════════════════════════════════════════════════════
    //  扩展 API（HTML 模块 / 其它导入器用）
    // ══════════════════════════════════════════════════════════════

    /**
     * 分配一个未被占用的 sourceId（`src1`、`src2`…）。
     * 只分配名字，不建目录。
     */
    override fun allocateSourceId(): String {
        val used = sourcesDir.listFiles()?.mapNotNull { idNumberOrNull(it.name) }?.toSet() ?: emptySet()
        var n = 1
        while (n in used || sourceDirOrNull("src$n")?.exists() == true) n++
        return "src$n"
    }

    /** `sources/<sourceId>` 目录（名字非法返回 null）。 */
    override fun sourceDir(sourceId: String): File = File(sourcesDir, sourceId)

    /**
     * 注册一份「已经自己落地好」的原文（HTML 高保真导入用）。
     *
     * @param assets 为空时扫描 `assets/` 目录得到真实清单
     * @param pages  页面源 → pages/ 文件映射（仅记录，便于溯源）
     * @param sourceId 为空则自动分配
     */
    override fun registerSource(
        kind: SourceKind,
        originalFile: File,
        sourceId: String?,
        title: String,
        chapters: List<SourceChapter>,
        assets: List<SourceAsset>?,
        pages: List<SourcePage>,
        warnings: List<String>,
        extra: Map<String, String>
    ): SourceDocument? {
        lastError = null
        if (!originalFile.isFile) {
            lastError = "原始文件不存在：${originalFile.absolutePath}"
            return null
        }
        if (chapters.isEmpty()) {
            lastError = "至少需要一个章节（HTML 单章也要给一条）"
            return null
        }
        val id = sourceId?.takeIf { isValidSourceId(it) } ?: allocateSourceId()
        val dir = sourceDir(id)
        if (!dir.exists() && !dir.mkdirs()) {
            lastError = "无法创建原文目录：${dir.absolutePath}"
            return null
        }
        val ext = originalFile.extension.lowercase(Locale.ROOT).ifEmpty { "bin" }
        val original = File(dir, "original.$ext")
        // 若调用方已经复制到目标位置，避免 copyTo 自我覆盖
        if (original.canonicalFile != originalFile.canonicalFile) {
            runCatching { originalFile.copyTo(original, overwrite = true) }.onFailure {
                lastError = "复制原始文件失败：${it.message}"
                return null
            }
        }
        val assetsDir = File(dir, "assets")
        assetsDir.mkdirs()
        val realAssets = assets ?: scanAssets(assetsDir)
        val ex = LinkedHashMap<String, String>()
        ex.putAll(extra)
        ex["importer"] = extra["importer"] ?: "registerSource"
        ex["originalFile"] = original.name
        ex["sha256"] = sha256(original)
        val doc = SourceDocument(
            sourceId = id,
            kind = kind,
            originalName = originalFile.name,
            originalPath = original.absolutePath,
            title = title,
            chapters = chapters,
            assetCount = realAssets.size,
            assetBytes = realAssets.sumOf { it.bytes },
            warnings = warnings
        )
        saveManifest(doc, realAssets, pages, emptyList(), ex)
        return source(id)
    }

    // ══════════════════════════════════════════════════════════════
    //  manifest 持久化（最小 JSON，无第三方依赖）
    // ══════════════════════════════════════════════════════════════

    private fun newSourceDir(): Pair<String, File> {
        while (true) {
            val id = allocateSourceId()
            val dir = sourceDir(id)
            if (dir.mkdirs() || dir.isDirectory) return id to dir
            // 并发撞车：换下一个
        }
    }

    private fun saveManifest(
        doc: SourceDocument,
        assets: List<SourceAsset>,
        pages: List<SourcePage>,
        anchors: List<SourceAnchor>,
        extra: Map<String, String>,
        toc: List<SourceTocNode> = emptyList()
    ) {
        val dir = sourceDir(doc.sourceId)
        val mf = SourceManifest(
            sourceId = doc.sourceId,
            kind = doc.kind,
            originalName = doc.originalName,
            title = doc.title,
            assetCount = assets.size,
            assetBytes = assets.sumOf { it.bytes },
            warnings = doc.warnings,
            chapters = doc.chapters,
            anchors = anchors,
            assets = assets,
            pages = pages,
            toc = toc,
            extra = extra,
            removed = false
        )
        writeManifest(dir, mf)
    }

    private fun writeManifest(dir: File, mf: SourceManifest) {
        if (!dir.isDirectory) dir.mkdirs()
        val tmp = File(dir, MANIFEST_NAME + ".tmp")
        tmp.writeText(MiniJson.stringify(toJsonMap(mf), pretty = true), Charsets.UTF_8)
        val target = File(dir, MANIFEST_NAME)
        // 覆盖：File.renameTo 在 Windows 上目标存在会失败，先删
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
    }

    private fun readManifest(dir: File): SourceManifest? {
        val f = File(dir, MANIFEST_NAME)
        if (!f.isFile) return null
        val root = runCatching {
            @Suppress("UNCHECKED_CAST")
            MiniJson.parse(f.readText(Charsets.UTF_8)) as? Map<String, Any?>
        }.getOrNull() ?: return null
        return runCatching { fromJsonMap(dir.name, root) }.getOrNull()
    }

    private fun toDocument(dir: File, mf: SourceManifest): SourceDocument {
        val original = storedOriginal(dir, mf)
        return SourceDocument(
            sourceId = mf.sourceId,
            kind = mf.kind,
            originalName = mf.originalName,
            originalPath = original?.absolutePath ?: File(dir, "original.*").absolutePath,
            title = mf.title,
            chapters = mf.chapters,
            assetCount = mf.assetCount,
            assetBytes = mf.assetBytes,
            warnings = mf.warnings
        )
    }

    private fun storedOriginal(dir: File, mf: SourceManifest): File? {
        val name = mf.extra["originalFile"]
        if (!name.isNullOrBlank()) {
            val f = File(dir, name)
            if (f.isFile) return f
        }
        return dir.listFiles()?.firstOrNull { it.isFile && it.name.startsWith("original.") }
    }

    private fun sourceDirOrNull(sourceId: String): File? {
        if (!isValidSourceId(sourceId)) return null
        val dir = File(sourcesDir, sourceId)
        return if (dir.isDirectory) dir else null
    }

    private fun idNumber(sourceId: String): Int = idNumberOrNull(sourceId) ?: Int.MAX_VALUE

    private fun idNumberOrNull(name: String): Int? {
        if (!name.startsWith("src")) return null
        return name.removePrefix("src").toIntOrNull()
    }

    private fun scanAssets(assetsDir: File): List<SourceAsset> {
        if (!assetsDir.isDirectory) return emptyList()
        return assetsDir.walkTopDown()
            .filter { it.isFile }
            .sortedBy { it.relativeTo(assetsDir).invariantSeparatorsPath }
            .map { f ->
                val rel = f.relativeTo(assetsDir).invariantSeparatorsPath
                val mt = mediaTypeOf(rel)
                SourceAsset(rel, f.length(), mt, categoryOf(mt, rel))
            }
            .toList()
    }

    // ══════════════════════════════════════════════════════════════
    //  JSON 映射
    // ══════════════════════════════════════════════════════════════

    private fun toJsonMap(mf: SourceManifest): Map<String, Any?> = linkedMapOf(
        "format" to 1,
        "sourceId" to mf.sourceId,
        "kind" to mf.kind.name,
        "originalName" to mf.originalName,
        "title" to mf.title,
        "assetCount" to mf.assetCount,
        "assetBytes" to mf.assetBytes,
        "removed" to mf.removed,
        "warnings" to mf.warnings,
        "chapters" to mf.chapters.map { ch ->
            linkedMapOf(
                "id" to ch.id,
                "title" to ch.title,
                "renderPath" to ch.renderPath,
                "depth" to ch.depth,
                "cfi" to ch.cfi,
                "topicSlot" to ch.topicSlot
            )
        },
        "anchors" to mf.anchors.map { a ->
            linkedMapOf(
                "chapterId" to a.chapterId,
                "start" to a.startCodepoint,
                "end" to a.endCodepoint,
                "slot" to a.slot,
                "cfi" to a.cfi
            )
        },
        "assets" to mf.assets.map { a ->
            linkedMapOf(
                "path" to a.path,
                "bytes" to a.bytes,
                "mediaType" to a.mediaType,
                "category" to a.category
            )
        },
        "pages" to mf.pages.map { p ->
            linkedMapOf("page" to p.page, "src" to p.src)
        },
        "toc" to mf.toc.map { t ->
            linkedMapOf(
                "title" to t.title,
                "chapterId" to t.chapterId,
                "fragment" to t.fragment,
                "depth" to t.depth,
                "cfi" to t.cfi,
                "topicSlot" to t.topicSlot
            )
        },
        "extra" to mf.extra
    )

    private fun fromJsonMap(dirName: String, m: Map<String, Any?>): SourceManifest {
        val sourceId = m.str("sourceId")?.takeIf { it.isNotBlank() } ?: dirName
        val kind = runCatching { SourceKind.valueOf(m.str("kind") ?: "EPUB") }.getOrDefault(SourceKind.EPUB)
        val assets = m.arr("assets").mapNotNull { raw ->
            val a = raw as? Map<*, *> ?: return@mapNotNull null
            val path = a.str("path") ?: return@mapNotNull null
            val mt = a.str("mediaType") ?: mediaTypeOf(path)
            SourceAsset(
                path = path,
                bytes = a.long("bytes"),
                mediaType = mt,
                category = a.str("category") ?: categoryOf(mt, path)
            )
        }
        val pages = m.arr("pages").mapNotNull { raw ->
            val p = raw as? Map<*, *> ?: return@mapNotNull null
            val page = p.str("page") ?: return@mapNotNull null
            SourcePage(page, p.str("src") ?: "")
        }
        val toc = m.arr("toc").mapNotNull { raw ->
            val t = raw as? Map<*, *> ?: return@mapNotNull null
            val chapterId = t.str("chapterId") ?: return@mapNotNull null
            SourceTocNode(
                title = t.str("title") ?: chapterId,
                chapterId = chapterId,
                fragment = t.str("fragment") ?: "",
                depth = t.int("depth"),
                cfi = t.str("cfi") ?: "",
                topicSlot = t.int("topicSlot")
            )
        }
        val chapters = m.arr("chapters").mapNotNull { raw ->
            val c = raw as? Map<*, *> ?: return@mapNotNull null
            val id = c.str("id") ?: return@mapNotNull null
            SourceChapter(
                id = id,
                title = c.str("title") ?: id,
                renderPath = c.str("renderPath") ?: "",
                depth = c.int("depth"),
                cfi = c.str("cfi") ?: "",
                topicSlot = c.int("topicSlot")
            )
        }
        val anchors = m.arr("anchors").mapNotNull { raw ->
            val a = raw as? Map<*, *> ?: return@mapNotNull null
            val chapterId = a.str("chapterId") ?: return@mapNotNull null
            SourceAnchor(
                sourceId = sourceId,
                chapterId = chapterId,
                startCodepoint = a.int("start"),
                endCodepoint = a.int("end"),
                slot = a.int("slot"),
                cfi = a.str("cfi") ?: ""
            )
        }
        val extra = LinkedHashMap<String, String>()
        (m["extra"] as? Map<*, *>)?.forEach { (k, v) ->
            if (k is String && v != null) extra[k] = v.toString()
        }
        return SourceManifest(
            sourceId = sourceId,
            kind = kind,
            originalName = m.str("originalName") ?: "$sourceId.epub",
            title = m.str("title") ?: sourceId,
            assetCount = m.int("assetCount"),
            assetBytes = m.long("assetBytes"),
            warnings = m.arr("warnings").mapNotNull { it?.toString() },
            chapters = chapters,
            anchors = anchors,
            assets = assets,
            pages = pages,
            toc = toc,
            extra = extra,
            removed = m["removed"] == true
        )
    }

    companion object {
        const val SOURCES_DIR = "sources"
        const val MANIFEST_NAME = "manifest.json"

        /** 按扩展名 + 文件头识别原文类型（EPUB 认 zip 魔数 + mimetype 条目）。 */
        fun detectKind(file: File): SourceKind {
            val name = file.name.lowercase(Locale.ROOT)
            if (name.endsWith(".epub")) return SourceKind.EPUB
            if (name.endsWith(".html") || name.endsWith(".htm") || name.endsWith(".xhtml")) return SourceKind.HTML
            if (name.endsWith(".md") || name.endsWith(".markdown")) return SourceKind.MARKDOWN
            if (name.endsWith(".txt")) return SourceKind.PLAIN
            if (name.endsWith(".pdf")) return SourceKind.PDF
            if (name.endsWith(".jpg") || name.endsWith(".jpeg") ||
                name.endsWith(".png") || name.endsWith(".webp")
            ) return SourceKind.IMAGE
            val head = runCatching {
                file.inputStream().use { ins ->
                    val b = ByteArray(1024)
                    val n = ins.read(b)
                    if (n <= 0) ByteArray(0) else b.copyOf(n)
                }
            }.getOrDefault(ByteArray(0))
            if (head.size >= 4 && head[0] == 0x50.toByte() && head[1] == 0x4B.toByte() &&
                (head[2] == 0x03.toByte() || head[2] == 0x05.toByte()) && head[3] == 0x04.toByte()
            ) {
                return SourceKind.EPUB
            }
            // %PDF-1.x
            if (head.size >= 5 && head[0] == 0x25.toByte() && head[1] == 0x50.toByte() &&
                head[2] == 0x44.toByte() && head[3] == 0x46.toByte()
            ) {
                return SourceKind.PDF
            }
            // 图片魔数：PNG / JPEG / WebP
            if (head.size >= 8 &&
                head[0] == 0x89.toByte() && head[1] == 0x50.toByte() &&
                head[2] == 0x4E.toByte() && head[3] == 0x47.toByte()
            ) return SourceKind.IMAGE
            if (head.size >= 3 && head[0] == 0xFF.toByte() && head[1] == 0xD8.toByte() &&
                head[2] == 0xFF.toByte()
            ) return SourceKind.IMAGE
            if (head.size >= 12 && String(head, 0, 4, Charsets.US_ASCII) == "RIFF" &&
                String(head, 8, 4, Charsets.US_ASCII) == "WEBP"
            ) return SourceKind.IMAGE
            val text = String(head, Charsets.UTF_8).lowercase(Locale.ROOT)
            if (text.contains("<!doctype html") || text.contains("<html") || text.contains("<head")) {
                return SourceKind.HTML
            }
            return SourceKind.PLAIN
        }

        fun isValidSourceId(id: String): Boolean =
            id.isNotEmpty() && id.length <= 64 && id.all { it.isLetterOrDigit() || it == '_' || it == '-' || it == '.' } &&
                id != "." && id != ".."

        fun sha256(file: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { ins ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = ins.read(buf)
                    if (n <= 0) break
                    md.update(buf, 0, n)
                }
            }
            return md.digest().joinToString("") { String.format(Locale.ROOT, "%02x", it.toInt() and 0xFF) }
        }

        /** 按扩展名猜 media-type（用于统计与提示）。 */
        fun mediaTypeOf(path: String): String {
            val ext = path.substringAfterLast('.', "").lowercase(Locale.ROOT)
            return when (ext) {
                "css" -> "text/css"
                "png" -> "image/png"
                "jpg", "jpeg" -> "image/jpeg"
                "gif" -> "image/gif"
                "webp" -> "image/webp"
                "svg" -> "image/svg+xml"
                "bmp" -> "image/bmp"
                "woff" -> "font/woff"
                "woff2" -> "font/woff2"
                "ttf" -> "font/ttf"
                "otf" -> "font/otf"
                "eot" -> "application/vnd.ms-fontobject"
                "mp3" -> "audio/mpeg"
                "m4a", "aac" -> "audio/mp4"
                "mp4" -> "video/mp4"
                "webm" -> "video/webm"
                "js" -> "application/javascript"
                "xhtml", "html", "htm" -> "application/xhtml+xml"
                "ncx" -> "application/x-dtbncx+xml"
                "json" -> "application/json"
                else -> "application/octet-stream"
            }
        }

        /** 资源分类：css / image / font / audio / video / other。 */
        fun categoryOf(mediaType: String, path: String): String {
            val mt = mediaType.lowercase(Locale.ROOT)
            return when {
                mt.startsWith("text/css") -> "css"
                mt.startsWith("image/") -> "image"
                mt.startsWith("font/") || mt == "application/vnd.ms-fontobject" ||
                    mt.startsWith("application/font") || mt.startsWith("application/x-font") -> "font"
                mt.startsWith("audio/") -> "audio"
                mt.startsWith("video/") -> "video"
                else -> when (path.substringAfterLast('.', "").lowercase(Locale.ROOT)) {
                    "css" -> "css"
                    "png", "jpg", "jpeg", "gif", "webp", "svg", "bmp" -> "image"
                    "woff", "woff2", "ttf", "otf", "eot" -> "font"
                    "mp3", "m4a", "aac", "ogg" -> "audio"
                    "mp4", "webm" -> "video"
                    else -> "other"
                }
            }
        }

    }
}

// ══════════════════════════════════════════════════════════════════
//  内部模型
// ══════════════════════════════════════════════════════════════════

/** assets/ 下的一个真实资源（保留相对 OPF / HTML 的目录结构）。 */
data class SourceAsset(
    val path: String,
    val bytes: Long,
    val mediaType: String,
    val category: String
)

/** 页面源 → pages/ 文件的映射（仅溯源用）。 */
data class SourcePage(val page: String, val src: String)

/**
 * 目录里的一个「章节/小节」节点。
 *
 * 章节 = spine 文件（[SourceChapter]）；小节 = 同一 XHTML 内的 `#fragment`，
 * 小节也能单独建成 Topic（[SourceLibraryImpl.importTocNodeAsTopic]）。
 */
/**
 * 一条区域摘录标记：哪个元素、在原文的哪一页、哪个比例矩形。
 *
 * 坐标是 0..1 的比例（不是像素）—— 所以应用缩放、PDF 缩放、窗口大小变化、
 * 换机器之后，重新定位到同一块内容仍然准确。
 */
data class RegionMarker(
    val slot: Int,
    val page: Int,
    val rx: Double,
    val ry: Double,
    val rw: Double,
    val rh: Double
)

/**
 * 一条折叠记录：哪个元素、折了第几个块、以及该块的文本前缀
 * （索引漂移时用文本重新定位）。
 */
data class FoldMarker(
    val slot: Int,
    val index: Int,
    val text: String
)

data class SourceTocNode(
    val title: String,
    val chapterId: String,
    /** 页面内锚点（如 `s1`），空 = 章节本身 */
    val fragment: String,
    val depth: Int,
    val cfi: String,
    /** 建成 Topic 后回填 */
    val topicSlot: Int = 0
)

internal data class SourceManifest(
    val sourceId: String,
    val kind: SourceKind,
    val originalName: String,
    val title: String,
    val assetCount: Int,
    val assetBytes: Long,
    val warnings: List<String>,
    val chapters: List<SourceChapter>,
    val anchors: List<SourceAnchor>,
    val assets: List<SourceAsset>,
    val pages: List<SourcePage>,
    val toc: List<SourceTocNode>,
    val extra: Map<String, String>,
    val removed: Boolean
)

// ══════════════════════════════════════════════════════════════════
//  最小 JSON（不引 Gson/Jackson；够 manifest 用）
// ══════════════════════════════════════════════════════════════════

internal object MiniJson {

    fun stringify(value: Any?, pretty: Boolean = true): String {
        val sb = StringBuilder()
        write(value, sb, 0, pretty)
        return sb.toString()
    }

    fun parse(text: String): Any? {
        val p = Parser(text)
        val v = p.value()
        p.ws()
        if (!p.done()) throw IllegalArgumentException("JSON 尾部有多余内容 @${p.pos}")
        return v
    }

    private fun write(v: Any?, sb: StringBuilder, indent: Int, pretty: Boolean) {
        when (v) {
            null -> sb.append("null")
            is String -> quote(v, sb)
            is Boolean -> sb.append(if (v) "true" else "false")
            is Int -> sb.append(v)
            is Long -> sb.append(v)
            is Double -> if (v.isFinite() && v == Math.floor(v) && Math.abs(v) < 1e15) {
                sb.append(v.toLong())
            } else {
                sb.append(v)
            }
            is Float -> write(v.toDouble(), sb, indent, pretty)
            is Map<*, *> -> {
                if (v.isEmpty()) {
                    sb.append("{}"); return
                }
                sb.append('{')
                val entries = v.entries.toList()
                entries.forEachIndexed { i, e ->
                    if (pretty) newline(sb, indent + 1)
                    quote(e.key?.toString() ?: "null", sb)
                    sb.append(':')
                    if (pretty) sb.append(' ')
                    write(e.value, sb, indent + 1, pretty)
                    if (i != entries.lastIndex) sb.append(',')
                }
                if (pretty) newline(sb, indent)
                sb.append('}')
            }
            is Iterable<*> -> {
                val list = v.toList()
                if (list.isEmpty()) {
                    sb.append("[]"); return
                }
                sb.append('[')
                list.forEachIndexed { i, e ->
                    if (pretty) newline(sb, indent + 1)
                    write(e, sb, indent + 1, pretty)
                    if (i != list.lastIndex) sb.append(',')
                }
                if (pretty) newline(sb, indent)
                sb.append(']')
            }
            is Array<*> -> write(v.toList(), sb, indent, pretty)
            else -> quote(v.toString(), sb)
        }
    }

    private fun newline(sb: StringBuilder, indent: Int) {
        sb.append('\n')
        repeat(indent) { sb.append("  ") }
    }

    private fun quote(s: String, sb: StringBuilder) {
        sb.append('"')
        for (c in s) {
            when (c) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                else -> if (c < ' ') {
                    sb.append("\\u").append(String.format(Locale.ROOT, "%04x", c.code))
                } else {
                    sb.append(c)
                }
            }
        }
        sb.append('"')
    }

    private class Parser(val s: String) {
        var pos = 0
        fun done() = pos >= s.length
        fun ws() {
            while (pos < s.length && s[pos].isWhitespace()) pos++
        }

        fun value(): Any? {
            ws()
            if (done()) throw IllegalArgumentException("JSON 意外结束")
            return when (s[pos]) {
                '{' -> obj()
                '[' -> arr()
                '"' -> str()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> num()
            }
        }

        private fun literal(word: String, v: Any?): Any? {
            if (!s.startsWith(word, pos)) throw IllegalArgumentException("JSON 非法字面量 @$pos")
            pos += word.length
            return v
        }

        private fun obj(): Map<String, Any?> {
            pos++ // {
            val m = LinkedHashMap<String, Any?>()
            ws()
            if (peek() == '}') { pos++; return m }
            while (true) {
                ws()
                val k = str()
                ws()
                if (peek() != ':') throw IllegalArgumentException("JSON 期望 ':' @$pos")
                pos++
                m[k] = value()
                ws()
                when (peek()) {
                    ',' -> { pos++; continue }
                    '}' -> { pos++; return m }
                    else -> throw IllegalArgumentException("JSON 期望 ',' 或 '}' @$pos")
                }
            }
        }

        private fun arr(): List<Any?> {
            pos++ // [
            val list = ArrayList<Any?>()
            ws()
            if (peek() == ']') { pos++; return list }
            while (true) {
                list.add(value())
                ws()
                when (peek()) {
                    ',' -> { pos++; continue }
                    ']' -> { pos++; return list }
                    else -> throw IllegalArgumentException("JSON 期望 ',' 或 ']' @$pos")
                }
            }
        }

        private fun str(): String {
            if (peek() != '"') throw IllegalArgumentException("JSON 期望字符串 @$pos")
            pos++
            val sb = StringBuilder()
            while (true) {
                if (done()) throw IllegalArgumentException("JSON 字符串未结束")
                val c = s[pos++]
                when (c) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (done()) throw IllegalArgumentException("JSON 转义未结束")
                        when (val e = s[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > s.length) throw IllegalArgumentException("JSON \\u 不完整")
                                val hex = s.substring(pos, pos + 4)
                                pos += 4
                                sb.append(hex.toInt(16).toChar())
                            }
                            else -> throw IllegalArgumentException("JSON 非法转义 \\$e")
                        }
                    }
                    else -> sb.append(c)
                }
            }
        }

        private fun num(): Any {
            val start = pos
            if (peek() == '-') pos++
            while (!done() && (s[pos].isDigit() || s[pos] == '.' || s[pos] == 'e' || s[pos] == 'E' || s[pos] == '+' || s[pos] == '-')) pos++
            val txt = s.substring(start, pos)
            if (txt.isEmpty() || txt == "-") throw IllegalArgumentException("JSON 非法数字 @$start")
            return if (!txt.contains('.') && !txt.contains('e') && !txt.contains('E')) {
                txt.toLongOrNull() ?: txt.toDouble()
            } else {
                txt.toDouble()
            }
        }

        private fun peek(): Char = if (pos < s.length) s[pos] else '\u0000'
    }
}

// ── Map 读取小工具 ────────────────────────────────────────────────

private fun Map<*, *>.str(key: String): String? = this[key]?.toString()

private fun Map<*, *>.int(key: String): Int = when (val v = this[key]) {
    is Number -> v.toInt()
    is String -> v.toIntOrNull() ?: 0
    else -> 0
}

private fun Map<*, *>.long(key: String): Long = when (val v = this[key]) {
    is Number -> v.toLong()
    is String -> v.toLongOrNull() ?: 0L
    else -> 0L
}

private fun Map<*, *>.arr(key: String): List<Any?> = (this[key] as? List<*>)?.toList() ?: emptyList()

// ══════════════════════════════════════════════════════════════════
//  编码检测（UTF-8 / UTF-16 BOM / XML 声明）
// ══════════════════════════════════════════════════════════════════

internal data class DecodedText(
    val text: String,
    val charset: java.nio.charset.Charset,
    val bom: ByteArray
)

internal object TextCodec {

    private val BOM_UTF8 = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte())
    private val BOM_UTF16LE = byteArrayOf(0xFF.toByte(), 0xFE.toByte())
    private val BOM_UTF16BE = byteArrayOf(0xFE.toByte(), 0xFF.toByte())

    fun detectCharset(bytes: ByteArray): java.nio.charset.Charset {
        if (startsWith(bytes, BOM_UTF8)) return Charsets.UTF_8
        if (startsWith(bytes, BOM_UTF16LE)) return Charsets.UTF_16LE
        if (startsWith(bytes, BOM_UTF16BE)) return Charsets.UTF_16BE
        // XML 声明：只看前 512 字节（此时按 ASCII 解码安全，声明本身必须是 ASCII）
        val head = String(bytes, 0, minOf(bytes.size, 512), Charsets.ISO_8859_1)
        val m = Regex("""encoding\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(head)
        if (m != null) {
            val name = m.groupValues[1]
            runCatching { return java.nio.charset.Charset.forName(name) }
        }
        // 无声明：先**严格**试 UTF-8，失败再回退 GB18030。
        // 直接默认 UTF-8 会让未声明的 GB18030 页面整段乱码（实测：正文变 U+FFFD）。
        if (isValidUtf8(bytes)) return Charsets.UTF_8
        return runCatching { java.nio.charset.Charset.forName("GB18030") }
            .getOrDefault(Charsets.UTF_8)
    }

    /** 严格 UTF-8 校验（遇到非法字节即 false，不做替换） */
    private fun isValidUtf8(bytes: ByteArray): Boolean = runCatching {
        val dec = Charsets.UTF_8.newDecoder()
            .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
            .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
        dec.decode(java.nio.ByteBuffer.wrap(bytes))
        true
    }.getOrDefault(false)

    fun decode(bytes: ByteArray): DecodedText {
        val bom = when {
            startsWith(bytes, BOM_UTF8) -> BOM_UTF8
            startsWith(bytes, BOM_UTF16LE) -> BOM_UTF16LE
            startsWith(bytes, BOM_UTF16BE) -> BOM_UTF16BE
            else -> ByteArray(0)
        }
        val body = if (bom.isEmpty()) bytes else bytes.copyOfRange(bom.size, bytes.size)
        val charset = detectCharset(bytes)
        // UTF-16 无 BOM 的字节若被当 UTF-8 解会碎：由 XML 声明兜底
        return DecodedText(String(body, charset), charset, bom)
    }

    fun encode(src: DecodedText, text: String): ByteArray {
        val body = text.toByteArray(src.charset)
        if (src.bom.isEmpty()) return body
        val out = ByteArray(src.bom.size + body.size)
        System.arraycopy(src.bom, 0, out, 0, src.bom.size)
        System.arraycopy(body, 0, out, src.bom.size, body.size)
        return out
    }

    private fun startsWith(bytes: ByteArray, prefix: ByteArray): Boolean {
        if (bytes.size < prefix.size) return false
        for (i in prefix.indices) if (bytes[i] != prefix[i]) return false
        return true
    }
}

// ══════════════════════════════════════════════════════════════════
//  页面内引用重写（EPUB pages / HTML 共用）
// ══════════════════════════════════════════════════════════════════

internal object RefRewriter {

    private val ATTR = Regex(
        """(?i)\b(src|href|poster|data-src|data-original|xlink:href|srcset)\s*=\s*(?:"([^"]*)"|'([^']*)')"""
    )
    private val CSS_URL = Regex("""url\(\s*(['"]?)([^'")]*)\1\s*\)""")
    private val SCHEME = Regex("""^[A-Za-z][A-Za-z0-9+.\-]*:""")

    /**
     * 把页面里的资源引用改写到 `../assets/...`（资源保留原目录结构），
     * 页面间链接改成 `pages/` 内的扁平文件名。
     *
     * @param pageZipPath 页面在 EPUB 内的路径（且其所在目录就是相对引用的基准）
     * @param pageMap     原路径 → pages/ 文件名
     * @param assetMap    原路径 → assets/ 相对路径
     * @param missing     收集缺失引用（由调用方汇总成 warnings）
     */
    fun rewrite(
        text: String,
        pageZipPath: String,
        pageMap: Map<String, String>,
        assetMap: Map<String, String>,
        missing: MutableSet<String>
    ): String {
        var out = ATTR.replace(text) { m ->
            val name = m.groupValues[1]
            val dq = m.groupValues[2]
            val sq = m.groupValues[3]
            val single = dq.isEmpty() && sq.isNotEmpty()
            val raw = if (single) sq else dq
            if (name.equals("srcset", ignoreCase = true)) {
                val rewritten = rewriteSrcset(raw, pageZipPath, pageMap, assetMap, missing)
                val q = if (single) "'" else "\""
                return@replace "$name=$q${escapeAttr(rewritten)}$q"
            }
            val mapped = mapRef(raw, pageZipPath, pageMap, assetMap, missing) ?: return@replace m.value
            val q = if (single) "'" else "\""
            "$name=$q${escapeAttr(mapped)}$q"
        }
        // <style> / style="" 里的 url(...)
        out = CSS_URL.replace(out) { m ->
            val quote = m.groupValues[1]
            val raw = m.groupValues[2]
            val mapped = mapRef(raw, pageZipPath, pageMap, assetMap, missing) ?: return@replace m.value
            "url($quote${escapeAttr(mapped)}$quote)"
        }
        return out
    }

    /**
     * 页面里所有需要解析的引用（属性 + CSS url），已去重。
     * 只做提取，不含外链过滤（调用方自己判断）。
     */
    fun allRefs(text: String): List<String> {
        val out = LinkedHashSet<String>()
        for (m in ATTR.findAll(text)) {
            val name = m.groupValues[1]
            val v = m.groupValues[2].ifEmpty { m.groupValues[3] }.trim()
            if (v.isEmpty()) continue
            if (name.equals("srcset", ignoreCase = true)) {
                v.split(',').forEach { c ->
                    val u = c.trim().substringBefore(' ').trim()
                    if (u.isNotEmpty()) out.add(u)
                }
            } else {
                out.add(v)
            }
        }
        for (m in CSS_URL.findAll(text)) {
            val v = m.groupValues[2].trim()
            if (v.isNotEmpty()) out.add(v)
        }
        return out.toList()
    }

    private fun rewriteSrcset(
        raw: String,
        pageZipPath: String,
        pageMap: Map<String, String>,
        assetMap: Map<String, String>,
        missing: MutableSet<String>
    ): String {
        return raw.split(',').joinToString(", ") { candidate ->
            val trimmed = candidate.trim()
            if (trimmed.isEmpty()) return@joinToString trimmed
            val sp = trimmed.indexOfFirst { it == ' ' || it == '\t' }
            if (sp < 0) {
                mapRef(trimmed, pageZipPath, pageMap, assetMap, missing) ?: trimmed
            } else {
                val url = trimmed.substring(0, sp)
                val desc = trimmed.substring(sp)
                (mapRef(url, pageZipPath, pageMap, assetMap, missing) ?: url) + desc
            }
        }
    }

    /** 返回改写后的引用；null = 不改（外链/锚点/空/缺失）。 */
    fun mapRef(
        raw: String,
        pageZipPath: String,
        pageMap: Map<String, String>,
        assetMap: Map<String, String>,
        missing: MutableSet<String>
    ): String? {
        var v = raw.trim()
        if (v.isEmpty()) return null
        if (v.startsWith("#")) return null
        if (v.startsWith("//")) {
            // 协议相对外链：同样不能静默
            missing.add(raw.trim())
            return null
        }
        if (SCHEME.containsMatchIn(v)) {
            // 远程资源：**不静默保留**，记进 missing 让上层产出 warning。
            // 引用本身不改写（保留可追溯性），运行时网络请求由 CEF 侧拦截。
            missing.add(raw.trim())
            return null
        }
        v = v.replace("&amp;", "&").replace("&#38;", "&").replace("&#x26;", "&")

        val hashIdx = v.indexOf('#')
        val frag = if (hashIdx >= 0) v.substring(hashIdx) else ""
        val beforeFrag = if (hashIdx >= 0) v.substring(0, hashIdx) else v
        val qIdx = beforeFrag.indexOf('?')
        val query = if (qIdx >= 0) beforeFrag.substring(qIdx) else ""
        val path = if (qIdx >= 0) beforeFrag.substring(0, qIdx) else beforeFrag
        if (path.isEmpty()) return null

        val decoded = uriDecode(path)
        val resolved = resolveZipPath(dirOf(pageZipPath), decoded) ?: run {
            missing.add(raw.trim())
            return null
        }
        pageMap[resolved]?.let { return it + query + frag }
        assetMap[resolved]?.let { return "../assets/" + urlEncodePath(it) + query + frag }
        // 缺失：保留原引用（浏览器会显式 404，不静默伪造）
        missing.add(raw.trim())
        return null
    }

    private fun escapeAttr(s: String): String =
        s.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;")

    fun dirOf(path: String): String {
        val i = path.lastIndexOf('/')
        return if (i < 0) "" else path.substring(0, i)
    }

    /** 在 EPUB 内部路径空间里解析 `../Images/a.png`（不逃出根目录）。 */
    fun resolveZipPath(baseDir: String, rel: String): String? {
        val raw = when {
            rel.startsWith("/") -> rel.substring(1)
            baseDir.isEmpty() -> rel
            else -> "$baseDir/$rel"
        }
        if (raw.startsWith("/")) return null
        val parts = ArrayList<String>()
        for (seg in raw.split('/')) {
            when (seg) {
                "", "." -> Unit
                ".." -> {
                    if (parts.isEmpty()) return null
                    parts.removeAt(parts.size - 1)
                }
                else -> parts.add(seg)
            }
        }
        if (parts.isEmpty()) return null
        return parts.joinToString("/")
    }

    fun uriDecode(s: String): String {
        if (!s.contains('%')) return s
        val out = ByteArrayOutputStream()
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c == '%' && i + 2 < s.length) {
                val hi = Character.digit(s[i + 1], 16)
                val lo = Character.digit(s[i + 2], 16)
                if (hi >= 0 && lo >= 0) {
                    out.write((hi shl 4) or lo)
                    i += 3
                    continue
                }
            }
            out.write(c.toString().toByteArray(Charsets.UTF_8))
            i++
        }
        return String(out.toByteArray(), Charsets.UTF_8)
    }

    fun urlEncodePath(p: String): String {
        val sb = StringBuilder()
        val safe = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/"
        for (b in p.toByteArray(Charsets.UTF_8)) {
            val c = (b.toInt() and 0xFF).toChar()
            if (c in safe) {
                sb.append(c)
            } else {
                sb.append('%').append(String.format(Locale.ROOT, "%02X", b.toInt() and 0xFF))
            }
        }
        return sb.toString()
    }
}

// ══════════════════════════════════════════════════════════════════
//  HTML 文本小工具（标题抽取 / 去标签），HTML 模块也可复用
// ══════════════════════════════════════════════════════════════════

internal object HtmlText {

    private val TAG = Regex("(?is)<[^>]+>")
    private val WS = Regex("\\s+")
    private val TITLE = Regex("(?is)<title[^>]*>(.*?)</title>")
    private val H1 = Regex("(?is)<h1[^>]*>(.*?)</h1>")

    fun title(html: String): String? =
        clean(TITLE.find(html)?.groupValues?.get(1)) ?: clean(H1.find(html)?.groupValues?.get(1))

    fun h1(html: String): String? = clean(H1.find(html)?.groupValues?.get(1))

    fun clean(raw: String?): String? {
        if (raw == null) return null
        val noTags = TAG.replace(raw, " ")
        return unescape(noTags).replace(WS, " ").trim().takeIf { it.isNotEmpty() }
    }

    fun unescape(s: String): String {
        if (!s.contains('&')) return s
        return s
            .replace("&nbsp;", " ")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&apos;", "'")
            .replace("&#39;", "'")
            .replace("&amp;", "&")
            .replace(Regex("&#(\\d+);")) { m ->
                runCatching { m.groupValues[1].toInt().toChar().toString() }.getOrDefault(m.value)
            }
            .replace(Regex("&#x([0-9a-fA-F]+);")) { m ->
                runCatching { m.groupValues[1].toInt(16).toChar().toString() }.getOrDefault(m.value)
            }
    }
}

// ══════════════════════════════════════════════════════════════════
//  杂项
// ══════════════════════════════════════════════════════════════════

private fun xmlEscape(s: String): String =
    s.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;").replace(">", "&gt;")

/** HTML 里所有需要本地化的相对引用（去重，保持出现顺序）。 */
private fun collectLocalRefs(html: String): List<String> {
    val refs = LinkedHashSet<String>()
    val attr = Regex("""(?i)\b(src|href|poster|data-src|data-original)\s*=\s*(?:"([^"]*)"|'([^']*)')""")
    for (m in attr.findAll(html)) {
        val v = m.groupValues[2].ifEmpty { m.groupValues[3] }.trim()
        if (v.isNotEmpty()) refs.add(v)
    }
    return refs.toList()
}

private fun isExternalRef(ref: String): Boolean {
    val v = ref.trim()
    if (v.startsWith("#") || v.startsWith("//")) return true
    return Regex("""^[A-Za-z][A-Za-z0-9+.\-]*:""").containsMatchIn(v)
}

/** 把相对路径解析成磁盘文件（防目录逃逸；允许兄弟目录内）。 */
private fun resolveDiskPath(baseDir: File, rel: String): File? {
    val decoded = RefRewriter.uriDecode(rel.substringBefore('#').substringBefore('?'))
    if (decoded.isBlank()) return null
    if (decoded.startsWith("/")) return null
    val f = File(baseDir, decoded.replace('/', File.separatorChar))
    return runCatching { f.canonicalFile }.getOrNull()
}

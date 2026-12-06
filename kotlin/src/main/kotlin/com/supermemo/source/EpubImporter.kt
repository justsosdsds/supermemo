package com.supermemo.source

import com.supermemo.core.CollectionWriter
import com.supermemo.core.SourceChapter
import com.supermemo.core.SourceDocument
import com.supermemo.core.SourceKind
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.ByteArrayInputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import javax.xml.parsers.DocumentBuilderFactory

/**
 * ═══════════════════════════════════════════════════════════════
 *  EPUB 容器解析（EPUB 2 + EPUB 3，纯 JDK，无第三方依赖）
 * ═══════════════════════════════════════════════════════════════
 *
 * 解析链：
 * ```
 * META-INF/container.xml  →  rootfile full-path  →  <opf>.opf
 *   <metadata>  dc:title / rendition:layout（固定版式）
 *   <manifest>  id / href（相对 OPF 目录）/ media-type / properties="nav"
 *   <spine>     itemref idref（阅读顺序） + toc="ncxId"（EPUB2）
 * EPUB3 目录：properties="nav" 的 XHTML 里 <nav epub:type="toc"><ol><li><a>
 * EPUB2 目录：<spine toc> 指向的 .ncx 里 <navMap><navPoint>
 * ```
 *
 * 关键行为（用户要求）：
 *   · **不转换正文**：XHTML 原样复制到 `pages/`，只重写资源引用
 *     （`../Images/a.png` → `../assets/Images/a.png`）。
 *   · `assets/` 保留 EPUB 内部目录结构（相对 OPF 目录），CSS 里的
 *     `url(...)` 不用改就能用。
 *   · `original.epub` 在 [SourceLibraryImpl] 里逐字节复制。
 *   · DRM / 固定版式 / 缺失资源 / 不支持格式都进 `warnings`，
 *     DRM 直接失败并说明原因（不静默跳过）。
 *   · 编码：UTF-8 / UTF-16 BOM / XML 声明；页面按原编码写回（BOM 保留）。
 *
 * EPUB 2 与 3 的差异处理：
 *   · 目录：EPUB3 优先 `nav`，EPUB2 用 NCX；两者都有时 EPUB3 用 nav、
 *     EPUB2 用 NCX（版本号 + 存在性决定，见 [EpubParser]）。
 *   · 目录层级：两种格式都按嵌套 `ol` / `navPoint` 递归，depth 从 0 起。
 *   · 固定版式：EPUB3 `rendition:layout`，EPUB2/Kobo `fixed-layout` /
 *     `book-type=comic`，统一识别成 `fixedLayout`。
 *   · 封面/脚本等其它资源：EPUB2 `meta name="cover"`、EPUB3
 *     `properties="cover-image"` 都按普通资源保存，不丢。
 */
class EpubImporterImpl(
    /** 原文库（导入/章节化都落在这里） */
    val library: SourceLibraryImpl
) : com.supermemo.core.EpubImporter {

    constructor(collectionRoot: File) : this(SourceLibraryImpl(collectionRoot))

    constructor(collectionRoot: File, writer: CollectionWriter?) :
        this(SourceLibraryImpl(collectionRoot, writer))

    /** 最近一次失败的明确原因（DRM / 结构错误 / 不支持）。 */
    var lastError: String? = null
        private set

    /** 失败时的结构化诊断（validate 的等价内容，给日志/UI 展开用）。 */
    var lastDiagnostics: List<String> = emptyList()
        private set

    // ══════════════════════════════════════════════════════════════
    //  inspect：只解析，不落盘
    // ══════════════════════════════════════════════════════════════

    override fun inspect(epubFile: File): SourceDocument? {
        lastError = null
        lastDiagnostics = emptyList()
        val book = try {
            EpubParser.parse(epubFile)
        } catch (e: EpubImportException) {
            lastError = e.message
            lastDiagnostics = e.details
            return null
        } catch (e: Exception) {
            lastError = "EPUB 解析失败：${e.message}"
            return null
        }
        if (book.drm) {
            lastError = "此书有 DRM，无法导入（${book.drmReason}）"
            lastDiagnostics = listOf(lastError!!) + book.warnings
            return null
        }
        val id = "inspect-" + SourceLibraryImpl.sha256(epubFile).take(8)
        return SourceDocument(
            sourceId = id,
            kind = SourceKind.EPUB,
            originalName = epubFile.name,
            originalPath = epubFile.absolutePath,
            title = book.title,
            chapters = book.chapters,
            assetCount = book.assets.size,
            assetBytes = book.assets.sumOf { it.size },
            warnings = book.warnings
        )
    }

    // ══════════════════════════════════════════════════════════════
    //  importEpub：原文件 + 解包 + 按章节建 Topic
    // ══════════════════════════════════════════════════════════════

    override fun importEpub(epubFile: File, parentSlot: Int, splitDepth: Int): SourceDocument? {
        lastError = null
        lastDiagnostics = emptyList()
        val doc = library.importSource(epubFile, SourceKind.EPUB) ?: run {
            lastError = library.lastError ?: "EPUB 导入失败"
            lastDiagnostics = listOfNotNull(lastError)
            return null
        }
        createTopics(doc, parentSlot, splitDepth)
        return library.source(doc.sourceId) ?: doc
    }

    /**
     * 按层级建 Topic：
     *   splitDepth = 0  → 只建顶层章；-1 → 全部章；N → depth ≤ N。
     * 深层章挂在「最近的已建祖先」下面；没有则挂 parentSlot。
     *
     * 每章正文只写引用标记（见 SourceLibraryImpl 类注释），不复制原文。
     */
    private fun createTopics(doc: SourceDocument, parentSlot: Int, splitDepth: Int) {
        // splitDepth < 0 = **整本一个元素**（用户 2026-12-06 的选择）：
        // 一本书只产生一个 Topic，标题是书名，章节切换靠阅读器里的目录侧栏。
        // 这样做的好处：知识树不会被 30 个并列章节撑爆，书还是「一本书」。
        if (splitDepth < 0) {
            val slot = library.importBookAsTopic(doc.sourceId, parentSlot)
            if (slot == null) {
                lastDiagnostics = lastDiagnostics +
                    (library.lastError ?: "建书籍元素失败")
            }
            return
        }
        val selected = doc.chapters.filter { it.depth <= splitDepth }
        if (selected.isEmpty()) return
        val stack = ArrayList<Pair<Int, Int>>()   // depth → topicSlot
        for (ch in selected) {
            val parent = stack.lastOrNull { it.first < ch.depth }?.second ?: parentSlot
            val slot = library.importChapterAsTopic(doc.sourceId, ch.id, parent)
            if (slot == null) {
                lastDiagnostics = lastDiagnostics + (library.lastError ?: "章节 ${ch.id} 建 Topic 失败")
                continue
            }
            while (stack.isNotEmpty() && stack.last().first >= ch.depth) {
                stack.removeAt(stack.size - 1)
            }
            stack.add(ch.depth to slot)
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  validate：结构 / DRM / 固定版式 / 缺失资源
    // ══════════════════════════════════════════════════════════════

    override fun validate(epubFile: File): List<String> {
        if (!epubFile.isFile) return listOf("文件不存在：${epubFile.absolutePath}")
        val book = try {
            EpubParser.parse(epubFile)
        } catch (e: EpubImportException) {
            return listOf("结构错误：${e.message}") + e.details
        } catch (e: Exception) {
            return listOf("解析失败：${e.message}")
        }
        val msgs = ArrayList<String>()
        if (book.drm) {
            msgs.add("DRM：此书有 DRM，无法导入（${book.drmReason}）")
        } else {
            msgs.add(
                "结构：EPUB ${book.version}，${book.chapters.size} 章，" +
                    "${book.assets.size} 个资源，目录来源=${book.tocSource}"
            )
        }
        if (book.fixedLayout) msgs.add("固定版式：rendition:layout=pre-paginated（按原样渲染，不重排）")
        if (book.chapters.isEmpty()) msgs.add("错误：spine 里没有可读章节")
        msgs.addAll(book.warnings)
        return msgs
    }
}

// ══════════════════════════════════════════════════════════════════
//  导入失败（DRM / 结构损坏 / spine 为空）
// ══════════════════════════════════════════════════════════════════

class EpubImportException(
    message: String,
    val details: List<String> = emptyList()
) : Exception(message)

// ══════════════════════════════════════════════════════════════════
//  ZIP 内文件清单
// ══════════════════════════════════════════════════════════════════

internal data class EpubManifestItem(
    val id: String,
    val zipPath: String,
    val href: String,
    val mediaType: String,
    val properties: String
)

internal data class EpubTocEntry(
    val title: String,
    val zipPath: String,
    val depth: Int,
    /** 同一 XHTML 内的小节锚点（如 `ch3.xhtml#s1` 的 `s1`） */
    val fragment: String = ""
)

internal data class EpubPageRef(
    val zipPath: String,
    val pageName: String
)

internal data class EpubAssetRef(
    val zipPath: String,
    val relPath: String,
    val mediaType: String,
    val category: String,
    val size: Long
)

internal data class EpubBook(
    val version: String,
    val title: String,
    val language: String,
    val identifier: String,
    val opfPath: String,
    val opfDir: String,
    val fixedLayout: Boolean,
    val drm: Boolean,
    val drmReason: String,
    val fontObfuscated: Boolean,
    val chapters: List<SourceChapter>,
    val pages: List<EpubPageRef>,
    val assets: List<EpubAssetRef>,
    val warnings: List<String>,
    val tocSource: String,
    /** 目录里的「章节 + 小节」节点（小节可单独建成 Topic） */
    val tocNodes: List<SourceTocNode>
)

// ══════════════════════════════════════════════════════════════════
//  解析器
// ══════════════════════════════════════════════════════════════════

internal object EpubParser {

    private val XHTML_EXT = setOf("xhtml", "html", "htm")
    private val XHTML_TYPES = setOf("application/xhtml+xml", "text/html")
    private val REMOTE = Regex("""^(https?:)?//""", RegexOption.IGNORE_CASE)
    private val SCHEME = Regex("""^[A-Za-z][A-Za-z0-9+.\-]*:""")

    fun parse(file: File): EpubBook {
        if (!file.isFile) throw EpubImportException("EPUB 文件不存在：${file.absolutePath}")
        val zip = try {
            ZipFile(file)
        } catch (e: Exception) {
            throw EpubImportException("不是有效的 EPUB/ZIP 文件：${e.message}")
        }
        zip.use { z ->
            val entries = LinkedHashMap<String, ZipEntry>()
            val en = z.entries()
            while (en.hasMoreElements()) {
                val e = en.nextElement()
                if (!e.isDirectory) entries[e.name] = e
            }
            if (entries.isEmpty()) throw EpubImportException("EPUB 是空 ZIP：${file.name}")

            val warnings = LinkedHashSet<String>()

            // ── mimetype（非致命：很多老书 mimetype 压缩方式不标准）──
            val mimetype = entries["mimetype"]?.let { readText(z, it) }
            if (mimetype == null) {
                warnings.add("缺少 mimetype 条目（非标准 EPUB，继续按 container.xml 解析）")
            } else if (mimetype.trim() != "application/epub+zip") {
                warnings.add("mimetype 不是 application/epub+zip（实际：${mimetype.trim().take(40)}）")
            }

            // ── DRM / 字体混淆 ──
            var drm = false
            var drmReason = ""
            var fontObfuscated = false
            if (entries.containsKey("META-INF/rights.xml") || entries.containsKey("META-INF/sinf.xml")) {
                drm = true
                drmReason = "存在 META-INF/rights.xml / META-INF/sinf.xml（Adobe DRM）"
            }
            entries["META-INF/encryption.xml"]?.let { entry ->
                val res = analyzeEncryption(readBytes(z, entry))
                when {
                    res.onlyFontObfuscation -> {
                        fontObfuscated = true
                        warnings.add("字体使用 IDPF/Adobe 混淆（非 DRM），已原样保留；直接渲染可能字体不生效")
                    }
                    res.isDrm -> {
                        drm = true
                        drmReason = res.reason
                    }
                }
            }

            // ── container.xml → OPF ──
            val containerEntry = entries["META-INF/container.xml"]
                ?: throw EpubImportException("缺少 META-INF/container.xml，不是有效 EPUB")
            val containerDoc = parseXmlBytes(readBytes(z, containerEntry), "META-INF/container.xml")
            val rootfile = elements(containerDoc, "rootfile").firstOrNull()
                ?: throw EpubImportException("container.xml 里没有 <rootfile>")
            val fullPath = rootfile.getAttribute("full-path").trim()
            if (fullPath.isEmpty()) throw EpubImportException("container.xml 的 rootfile 缺少 full-path")
            val opfPath = RefRewriter.resolveZipPath("", RefRewriter.uriDecode(fullPath))
                ?: throw EpubImportException("container.xml 指向的 OPF 路径非法：$fullPath")
            val opfEntry = entries[opfPath]
                ?: throw EpubImportException("container.xml 指向的 OPF 不存在：$opfPath")
            val opfDoc = parseXmlBytes(readBytes(z, opfEntry), opfPath)
            val opfDir = RefRewriter.dirOf(opfPath)

            // ── metadata ──
            val version = opfDoc.documentElement?.getAttribute("version")?.trim().orEmpty().ifEmpty { "2.0" }
            val title = elements(opfDoc, "title").firstOrNull()?.textContent?.trim()
                ?.takeIf { it.isNotEmpty() } ?: file.nameWithoutExtension
            val language = elements(opfDoc, "language").firstOrNull()?.textContent?.trim().orEmpty()
            val identifier = elements(opfDoc, "identifier").firstOrNull()?.textContent?.trim().orEmpty()
            val metaEls = elements(opfDoc, "meta")
            val fixedLayout = metaEls.any { el ->
                val prop = el.getAttribute("property").trim().lowercase()
                val name = el.getAttribute("name").trim().lowercase()
                val content = el.getAttribute("content").trim().lowercase()
                val text = el.textContent.trim().lowercase()
                (prop == "rendition:layout" && text == "pre-paginated") ||
                    (name == "rendition:layout" && (content == "pre-paginated" || text == "pre-paginated")) ||
                    (name == "fixed-layout" && content == "true") ||
                    (name == "book-type" && (content == "comic" || content == "manga"))
            }
            if (fixedLayout) {
                warnings.add("固定版式（pre-paginated）EPUB：页面按原排版渲染，不做重排")
            }

            // ── manifest ──
            val manifestEl = elements(opfDoc, "manifest").firstOrNull()
                ?: throw EpubImportException("OPF 缺少 <manifest>")
            val items = ArrayList<EpubManifestItem>()
            for (el in childElements(manifestEl, "item")) {
                val id = el.getAttribute("id").trim()
                val href = el.getAttribute("href").trim()
                val mediaType = el.getAttribute("media-type").trim()
                val props = el.getAttribute("properties").trim()
                if (id.isEmpty() || href.isEmpty()) continue
                if (isRemote(href)) {
                    warnings.add("远程资源不下载（manifest item ${id}：$href），已跳过")
                    continue
                }
                val decoded = RefRewriter.uriDecode(href.substringBefore('#'))
                val zipPath = RefRewriter.resolveZipPath(opfDir, decoded)
                if (zipPath == null) {
                    warnings.add("manifest item $id 的路径逃出 EPUB 根目录：$href，已跳过")
                    continue
                }
                if (!entries.containsKey(zipPath)) {
                    warnings.add("manifest item $id 指向的文件不存在：$zipPath")
                    continue
                }
                items.add(EpubManifestItem(id, zipPath, href, mediaType, props))
            }
            val byId = LinkedHashMap<String, EpubManifestItem>()
            val byPath = LinkedHashMap<String, EpubManifestItem>()
            items.forEach { i ->
                byId.putIfAbsent(i.id, i)
                byPath.putIfAbsent(i.zipPath, i)
            }

            // ── spine ──
            val spineEl = elements(opfDoc, "spine").firstOrNull()
                ?: throw EpubImportException("OPF 缺少 <spine>（没有阅读顺序）")
            val tocId = spineEl.getAttribute("toc").trim()
            val itemrefs = childElements(spineEl, "itemref")
            if (itemrefs.isEmpty()) throw EpubImportException("OPF 的 <spine> 为空，没有可读章节")

            // ── 页面清单：ZIP 里所有 XHTML/HTML + manifest 标注的 XHTML ──
            val pagePaths = LinkedHashSet<String>()
            entries.keys.sorted().forEach { p ->
                if (p.startsWith("META-INF/")) return@forEach
                val ext = p.substringAfterLast('.', "").lowercase()
                val item = byPath[p]
                if (ext in XHTML_EXT || item?.mediaType in XHTML_TYPES) pagePaths.add(p)
            }
            items.forEach { i ->
                if (i.mediaType in XHTML_TYPES && entries.containsKey(i.zipPath)) pagePaths.add(i.zipPath)
            }
            val pageNameByPath = buildPageNames(pagePaths, byPath)

            // 页面文本（标题抽取 + 缺失资源扫描）
            val pageText = LinkedHashMap<String, String>()
            pagePaths.forEach { p ->
                val e = entries[p] ?: return@forEach
                pageText[p] = TextCodec.decode(readBytes(z, e)).text
            }

            // ── TOC ──
            val navItem = items.firstOrNull {
                it.properties.split(Regex("\\s+")).any { prop -> prop.equals("nav", true) }
            }
            val ncxItem = byId[tocId]
                ?: items.firstOrNull { it.mediaType == "application/x-dtbncx+xml" || it.zipPath.endsWith(".ncx", true) }
            val tocSource: String
            val tocEntries: List<EpubTocEntry>
            when {
                version.startsWith("3") && navItem != null -> {
                    tocSource = "nav"
                    tocEntries = parseNav(entries, z, navItem.zipPath, warnings)
                }
                ncxItem != null -> {
                    tocSource = "ncx"
                    tocEntries = parseNcx(entries, z, ncxItem.zipPath, warnings)
                }
                navItem != null -> {
                    tocSource = "nav"
                    tocEntries = parseNav(entries, z, navItem.zipPath, warnings)
                }
                else -> {
                    tocSource = "none"
                    tocEntries = emptyList()
                    warnings.add("没有目录（EPUB3 nav / EPUB2 NCX 都未找到），章节标题回退到页面 <title>/<h1>")
                }
            }
            val tocByPath = LinkedHashMap<String, EpubTocEntry>()
            tocEntries.forEach { t -> tocByPath.putIfAbsent(t.zipPath, t) }

            // ── 章节（按 spine 顺序）──
            val chapters = ArrayList<SourceChapter>()
            val usedChapterIds = HashSet<String>()
            // zipPath → 章节 id / 章节 CFI（给 TOC 小节节点挂靠用）
            val chapterIdByPath = LinkedHashMap<String, String>()
            val chapterCfiById = LinkedHashMap<String, String>()
            itemrefs.forEachIndexed { idx, ref ->
                val idref = ref.getAttribute("idref").trim()
                val item = byId[idref]
                if (item == null) {
                    warnings.add("spine 引用了不存在的 manifest item id：$idref（第 ${idx + 1} 项），已跳过")
                    return@forEachIndexed
                }
                val pageName = pageNameByPath[item.zipPath]
                if (pageName == null) {
                    warnings.add(
                        "spine 第 ${idx + 1} 项不是可渲染的 XHTML（id=$idref，media-type=${item.mediaType}），" +
                            "原始资源已保留但未作为章节"
                    )
                    return@forEachIndexed
                }
                val text = pageText[item.zipPath].orEmpty()
                val toc = tocByPath[item.zipPath]
                val chTitle = toc?.title?.takeIf { it.isNotBlank() }
                    ?: HtmlText.title(text)
                    ?: HtmlText.h1(text)
                    ?: item.id
                var cid = item.id
                if (!usedChapterIds.add(cid)) {
                    var n = 2
                    while (!usedChapterIds.add("$cid-$n")) n++
                    cid = "$cid-$n"
                }
                // 近似 CFI：spine 第 idx 项（步长 2）。用于「章节起点」定位，
                // 精确到段落/字符的 CFI 由 J-bridge 在渲染时生成。
                val chapterCfi = "epubcfi(/6/${(idx + 1) * 2}!)"
                chapters.add(
                    SourceChapter(
                        id = cid,
                        title = chTitle,
                        renderPath = "pages/$pageName",
                        depth = toc?.depth ?: 0,
                        cfi = chapterCfi
                    )
                )
                chapterIdByPath[item.zipPath] = cid
                chapterCfiById[cid] = chapterCfi
            }
            if (chapters.isEmpty()) {
                throw EpubImportException("EPUB 的 spine 里没有可读的 XHTML 章节")
            }

            // ── 目录节点（含小节）──
            // 小节（如 ch3.xhtml#s1）不是独立 spine 文件，但用户要能把「小节」建成
            // 独立 Topic，所以把 TOC 里能挂到某章的条目单独存一份。
            val tocNodes = tocEntries.mapNotNull { t ->
                val cid = chapterIdByPath[t.zipPath] ?: return@mapNotNull null
                SourceTocNode(
                    title = t.title,
                    chapterId = cid,
                    fragment = t.fragment,
                    depth = t.depth,
                    cfi = chapterCfiById[cid] ?: ""
                )
            }

            // ── 资源：除页面 / OPF / 容器元数据外的所有文件，全部保留 ──
            val assets = ArrayList<EpubAssetRef>()
            val unsupported = LinkedHashMap<String, MutableList<String>>()
            entries.keys.sorted().forEach { p ->
                if (p.equals("mimetype", true)) return@forEach
                if (p.startsWith("META-INF/")) return@forEach
                if (p == opfPath) return@forEach
                if (p in pagePaths) return@forEach
                val rel = relPathTo(opfDir, p)
                if (rel == null) {
                    warnings.add("资源路径非法（可能逃出目录）：$p，已跳过")
                    return@forEach
                }
                val e = entries[p] ?: return@forEach
                val item = byPath[p]
                val mt = item?.mediaType?.takeIf { it.isNotBlank() }
                    ?: SourceLibraryImpl.mediaTypeOf(p)
                val category = SourceLibraryImpl.categoryOf(mt, p)
                val size = if (e.size >= 0) e.size else runCatching { readBytes(z, e).size.toLong() }.getOrDefault(0L)
                assets.add(EpubAssetRef(p, rel, mt, category, size))
                // 音视频：保留但明确提示不保证播放；其它只有真正未知的才提示
                if (category == "audio" || category == "video") {
                    unsupported.getOrPut(category) { ArrayList() }.add(rel)
                } else if (category == "other" && mt.isBlankOrOctet()) {
                    unsupported.getOrPut("other") { ArrayList() }.add(rel)
                }
            }
            unsupported["audio"]?.let {
                warnings.add("包含 ${it.size} 个音频资源（如 ${it.first()}），已原样保留；当前阅读器不保证播放")
            }
            unsupported["video"]?.let {
                warnings.add("包含 ${it.size} 个视频资源（如 ${it.first()}），已原样保留；当前阅读器不保证播放")
            }
            unsupported["other"]?.let {
                warnings.add(
                    "包含 ${it.size} 个未识别类型的资源（如 ${it.take(3).joinToString("、")}），" +
                        "已原样保留但不保证能渲染"
                )
            }

            // ── 缺失资源扫描（inspect 也要提示，不等到导入）──
            val allPaths = entries.keys
            for ((pagePath, text) in pageText) {
                for (raw in RefRewriter.allRefs(text)) {
                    val v = raw.trim()
                    if (v.isEmpty() || v.startsWith("#") || v.startsWith("//") || SCHEME.containsMatchIn(v)) continue
                    val pathPart = RefRewriter.uriDecode(v.substringBefore('#').substringBefore('?').replace("&amp;", "&"))
                    if (pathPart.isEmpty()) continue
                    val resolved = RefRewriter.resolveZipPath(RefRewriter.dirOf(pagePath), pathPart)
                    if (resolved == null || resolved !in allPaths) {
                        warnings.add("页面引用了缺失资源：$v")
                    }
                }
            }

            return EpubBook(
                version = version,
                title = title,
                language = language,
                identifier = identifier,
                opfPath = opfPath,
                opfDir = opfDir,
                fixedLayout = fixedLayout,
                drm = drm,
                drmReason = drmReason,
                fontObfuscated = fontObfuscated,
                chapters = chapters,
                pages = pagePaths.map { EpubPageRef(it, pageNameByPath.getValue(it)) },
                assets = assets,
                warnings = warnings.toList(),
                tocSource = tocSource,
                tocNodes = tocNodes
            )
        }
    }

    // ── 页面文件名（扁平化到 pages/；冲突加 -2）──────────────
    private fun buildPageNames(
        pagePaths: Collection<String>,
        byPath: Map<String, EpubManifestItem>
    ): Map<String, String> {
        val used = HashSet<String>()
        val out = LinkedHashMap<String, String>()
        for (p in pagePaths) {
            val item = byPath[p]
            val rawBase = item?.id?.takeIf { it.isNotBlank() }
                ?: p.substringAfterLast('/').substringBeforeLast('.').ifBlank { "page" }
            var base = sanitizeName(rawBase)
            val ext = p.substringAfterLast('.', "").lowercase().let { if (it in XHTML_EXT) it else "xhtml" }
            var name = "$base.$ext"
            var n = 2
            while (!used.add(name)) {
                name = "$base-$n.$ext"
                n++
            }
            out[p] = name
        }
        return out
    }

    private fun sanitizeName(raw: String): String {
        val sb = StringBuilder()
        for (c in raw) {
            if (c.isLetterOrDigit() || c == '_' || c == '-' || c == '.') sb.append(c) else sb.append('_')
        }
        val s = sb.toString().trim('.', '_', '-')
        return s.take(64).ifEmpty { "page" }
    }

    private fun relPathTo(opfDir: String, zipPath: String): String? {
        val rel = if (opfDir.isNotEmpty() && zipPath.startsWith("$opfDir/")) {
            zipPath.removePrefix("$opfDir/")
        } else {
            zipPath
        }
        if (rel.isEmpty() || rel.startsWith("/") || rel.split('/').any { it == ".." || it.isEmpty() }) return null
        return rel
    }

    // ── EPUB3 nav ────────────────────────────────────────────
    private fun parseNav(
        entries: Map<String, ZipEntry>,
        z: ZipFile,
        navPath: String,
        warnings: MutableSet<String>
    ): List<EpubTocEntry> {
        val entry = entries[navPath] ?: return emptyList()
        val doc = runCatching { parseXmlBytes(readBytes(z, entry), navPath) }.getOrElse {
            warnings.add("导航文档解析失败（$navPath）：${it.message}")
            return emptyList()
        }
        val navs = elements(doc, "nav")
        if (navs.isEmpty()) {
            warnings.add("导航文档里没有 <nav>（$navPath）")
            return emptyList()
        }
        val tocNav = navs.firstOrNull { nav ->
            val type = nav.getAttributeNS(OPS_NS, "type").ifBlank { nav.getAttribute("epub:type") }
            type.split(Regex("\\s+")).any { it.equals("toc", true) }
        } ?: navs.first()
        val roots = childElements(tocNav, "ol")
        val out = ArrayList<EpubTocEntry>()
        roots.forEach { walkNavOl(it, 0, navPath, out) }
        return out
    }

    private fun walkNavOl(
        ol: Element,
        depth: Int,
        navPath: String,
        out: MutableList<EpubTocEntry>
    ) {
        for (li in childElements(ol, "li")) {
            val a = childElements(li, "a").firstOrNull()
            val span = childElements(li, "span").firstOrNull()
            val label = HtmlText.clean(a?.textContent ?: span?.textContent).orEmpty()
            val href = a?.getAttribute("href")?.trim().orEmpty()
            if (href.isNotEmpty()) {
                val resolved = resolveHref(navPath, href)
                if (resolved != null) {
                    out.add(
                        EpubTocEntry(
                            title = label.ifBlank { resolved.zipPath.substringAfterLast('/') },
                            zipPath = resolved.zipPath,
                            depth = depth,
                            fragment = resolved.fragment
                        )
                    )
                }
            }
            childElements(li, "ol").forEach { walkNavOl(it, depth + 1, navPath, out) }
        }
    }

    // ── EPUB2 NCX ────────────────────────────────────────────
    private fun parseNcx(
        entries: Map<String, ZipEntry>,
        z: ZipFile,
        ncxPath: String,
        warnings: MutableSet<String>
    ): List<EpubTocEntry> {
        val entry = entries[ncxPath] ?: return emptyList()
        val doc = runCatching { parseXmlBytes(readBytes(z, entry), ncxPath) }.getOrElse {
            warnings.add("NCX 目录解析失败（$ncxPath）：${it.message}")
            return emptyList()
        }
        val navMap = elements(doc, "navMap").firstOrNull() ?: run {
            warnings.add("NCX 里没有 <navMap>（$ncxPath）")
            return emptyList()
        }
        val out = ArrayList<EpubTocEntry>()
        walkNavPoints(navMap, 0, ncxPath, out)
        return out
    }

    private fun walkNavPoints(
        parent: Element,
        depth: Int,
        ncxPath: String,
        out: MutableList<EpubTocEntry>
    ) {
        for (np in childElements(parent, "navPoint")) {
            val label = childElements(np, "navLabel").firstOrNull()
                ?.let { childElements(it, "text").firstOrNull()?.textContent }
                ?.let { HtmlText.clean(it) }.orEmpty()
            val src = childElements(np, "content").firstOrNull()?.getAttribute("src")?.trim().orEmpty()
            if (src.isNotEmpty()) {
                val resolved = resolveHref(ncxPath, src)
                if (resolved != null) {
                    out.add(
                        EpubTocEntry(
                            title = label.ifBlank { resolved.zipPath.substringAfterLast('/') },
                            zipPath = resolved.zipPath,
                            depth = depth,
                            fragment = resolved.fragment
                        )
                    )
                }
            }
            walkNavPoints(np, depth + 1, ncxPath, out)
        }
    }

    // ── 工具 ─────────────────────────────────────────────────

    private data class TocTarget(val zipPath: String, val fragment: String)

    private fun resolveHref(basePath: String, href: String): TocTarget? {
        if (isRemote(href)) return null
        if (SCHEME.containsMatchIn(href) && !href.startsWith("file:", true)) return null
        val hash = href.indexOf('#')
        val noFrag = if (hash >= 0) href.substring(0, hash).trim() else href.trim()
        val fragment = if (hash >= 0) href.substring(hash + 1).trim() else ""
        if (noFrag.isEmpty()) return null
        val decoded = RefRewriter.uriDecode(noFrag)
        val path = RefRewriter.resolveZipPath(RefRewriter.dirOf(basePath), decoded) ?: return null
        return TocTarget(path, fragment)
    }

    private fun isRemote(href: String): Boolean =
        REMOTE.containsMatchIn(href) || SCHEME.containsMatchIn(href)

    private data class EncInfo(
        val isDrm: Boolean,
        val onlyFontObfuscation: Boolean,
        val reason: String
    )

    private val FONT_ALGS = setOf(
        "http://www.idpf.org/2008/embedding",
        "http://ns.adobe.com/pdf/enc#RC"
    )

    private fun analyzeEncryption(bytes: ByteArray): EncInfo {
        val doc = runCatching { parseXmlBytes(bytes, "META-INF/encryption.xml") }.getOrElse {
            // 加密清单坏了：无法确认是否 DRM → 按 DRM 处理（宁可明确拒绝，不静默导入）
            return EncInfo(true, false, "META-INF/encryption.xml 无法解析，无法确认加密类型")
        }
        val encrypted = elements(doc, "EncryptedData")
        if (encrypted.isEmpty()) {
            return EncInfo(true, false, "META-INF/encryption.xml 存在但内容为空/无法识别")
        }
        val methods = encrypted.mapNotNull { ed ->
            elements(ed, "EncryptionMethod").firstOrNull()?.getAttribute("Algorithm")?.trim()
                ?.takeIf { it.isNotEmpty() }
        }
        val allFonts = methods.isNotEmpty() && methods.all { it in FONT_ALGS }
        return if (allFonts) {
            EncInfo(false, true, "")
        } else {
            EncInfo(
                true,
                false,
                "META-INF/encryption.xml 声明资源加密（Algorithm=${methods.firstOrNull() ?: "未声明"}）"
            )
        }
    }

    private fun readBytes(z: ZipFile, entry: ZipEntry): ByteArray =
        z.getInputStream(entry).use { it.readBytes() }

    private fun readText(z: ZipFile, entry: ZipEntry): String =
        String(readBytes(z, entry), Charsets.UTF_8)

    // ── DOM 工具 ─────────────────────────────────────────────
    private fun elements(root: Document, localName: String): List<Element> = elements(root as Node, localName)

    private fun elements(root: Node, localName: String): List<Element> {
        val out = ArrayList<Element>()
        fun walk(n: Node) {
            if (n is Element) {
                val ln = n.localName ?: n.tagName.substringAfter(':')
                if (ln.equals(localName, true)) out.add(n)
            }
            var c = n.firstChild
            while (c != null) {
                walk(c)
                c = c.nextSibling
            }
        }
        walk(root)
        return out
    }

    private fun childElements(parent: Element, localName: String): List<Element> {
        val out = ArrayList<Element>()
        var c = parent.firstChild
        while (c != null) {
            if (c is Element) {
                val ln = c.localName ?: c.tagName.substringAfter(':')
                if (ln.equals(localName, true)) out.add(c)
            }
            c = c.nextSibling
        }
        return out
    }

    private fun parseXmlBytes(bytes: ByteArray, what: String): Document {
        val decoded = TextCodec.decode(bytes)
        var text = decoded.text
        // 命名实体（&nbsp; 等）在 XML 里未声明会直接致命：统一翻成数字实体
        if (text.contains('&')) {
            text = text
                .replace("&nbsp;", "&#160;")
                .replace("&copy;", "&#169;")
                .replace("&reg;", "&#174;")
                .replace("&mdash;", "&#8212;")
                .replace("&ndash;", "&#8211;")
                .replace("&hellip;", "&#8230;")
                .replace("&lsquo;", "&#8216;")
                .replace("&rsquo;", "&#8217;")
                .replace("&ldquo;", "&#8220;")
                .replace("&rdquo;", "&#8221;")
                .replace("&trade;", "&#8482;")
        }
        // 重新编码成 UTF-8，声明里的 encoding 要改，否则解析器会按旧编码读
        text = text.replace(
            Regex("""encoding\s*=\s*["'][^"']*["']""", RegexOption.IGNORE_CASE),
            "encoding=\"UTF-8\""
        )
        try {
            val factory = DocumentBuilderFactory.newInstance()
            factory.isNamespaceAware = true
            factory.isExpandEntityReferences = false
            runCatching { factory.setFeature("http://xml.org/sax/features/external-general-entities", false) }
            runCatching { factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
            runCatching { factory.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false) }
            val builder = factory.newDocumentBuilder()
            // 不联外网（XXE / 远程 DTD 一律拒绝）
            builder.setEntityResolver { _, _ -> org.xml.sax.InputSource(java.io.StringReader("")) }
            return builder.parse(ByteArrayInputStream(text.toByteArray(Charsets.UTF_8)))
        } catch (e: Exception) {
            throw EpubImportException("XML 解析失败（$what）：${e.message}")
        }
    }

    private const val OPS_NS = "http://www.idpf.org/2007/ops"
}

private fun String.isBlankOrOctet(): Boolean =
    isBlank() || equals("application/octet-stream", ignoreCase = true)

// ══════════════════════════════════════════════════════════════════
//  解包：pages/ + assets/（XHTML 原样复制，只重写资源引用）
// ══════════════════════════════════════════════════════════════════

internal data class ExtractedBook(
    val title: String,
    val version: String,
    val tocSource: String,
    val fixedLayout: Boolean,
    val chapters: List<SourceChapter>,
    val tocNodes: List<SourceTocNode>,
    val assets: List<SourceAsset>,
    val pages: List<SourcePage>,
    val warnings: List<String>
)

internal object EpubExtractor {

    /**
     * 把 [epub] 解到 [destDir]（目录必须已存在）。
     * 解析 → 检查 DRM → 写 assets → 写 pages（重写引用）→ 汇总 warning。
     * 任何一步失败抛 [EpubImportException]，由调用方删掉半成品目录。
     */
    fun extract(epub: File, destDir: File): ExtractedBook {
        val book = EpubParser.parse(epub)
        if (book.drm) {
            throw EpubImportException(
                "此书有 DRM，无法导入（${book.drmReason}）",
                book.warnings
            )
        }
        if (book.chapters.isEmpty()) throw EpubImportException("EPUB 的 spine 里没有可读章节")

        val pagesDir = File(destDir, "pages").apply { mkdirs() }
        val assetsDir = File(destDir, "assets").apply { mkdirs() }
        val warnings = LinkedHashSet(book.warnings)
        val missing = LinkedHashSet<String>()

        val pageMap = book.pages.associate { it.zipPath to it.pageName }
        val assetMap = book.assets.associate { it.zipPath to it.relPath }
        val writtenAssets = ArrayList<SourceAsset>()
        val writtenPages = ArrayList<SourcePage>()

        ZipFile(epub).use { z ->
            // 1) 资源：逐个复制（保留相对 OPF 的目录结构）
            for (a in book.assets) {
                val entry = z.getEntry(a.zipPath)
                if (entry == null) {
                    warnings.add("资源在 ZIP 中消失：${a.zipPath}")
                    continue
                }
                val out = safeTarget(assetsDir, a.relPath)
                if (out == null) {
                    warnings.add("资源路径非法，已跳过：${a.zipPath}")
                    continue
                }
                out.parentFile?.mkdirs()
                z.getInputStream(entry).use { input ->
                    out.outputStream().use { output -> input.copyTo(output) }
                }
                writtenAssets.add(
                    SourceAsset(
                        path = a.relPath,
                        bytes = out.length(),
                        mediaType = a.mediaType,
                        category = a.category
                    )
                )
            }

            // 2) 页面：解码 → 重写引用 → 按原编码写回（BOM 保留）
            for (p in book.pages) {
                val entry = z.getEntry(p.zipPath)
                if (entry == null) {
                    warnings.add("页面在 ZIP 中消失：${p.zipPath}")
                    continue
                }
                val decoded = TextCodec.decode(z.getInputStream(entry).use { it.readBytes() })
                val rewritten = RefRewriter.rewrite(decoded.text, p.zipPath, pageMap, assetMap, missing)
                File(pagesDir, p.pageName).writeBytes(TextCodec.encode(decoded, rewritten))
                writtenPages.add(SourcePage("pages/${p.pageName}", p.zipPath))
            }
        }

        missing.forEach { warnings.add("页面引用了缺失资源：$it（保留原引用，加载时可能 404）") }

        // 3) 章节页面必须真的解出来了（否则是 bug / 磁盘问题，明确报错）
        book.chapters.forEach { ch ->
            if (!File(destDir, ch.renderPath).isFile) {
                throw EpubImportException("章节页面未能写出：${ch.renderPath}（章节 ${ch.id}）")
            }
        }

        return ExtractedBook(
            title = book.title,
            version = book.version,
            tocSource = book.tocSource,
            fixedLayout = book.fixedLayout,
            chapters = book.chapters,
            tocNodes = book.tocNodes,
            assets = writtenAssets,
            pages = writtenPages,
            warnings = warnings.toList()
        )
    }

    /** 防目录逃逸：目标必须落在 [base] 下。 */
    private fun safeTarget(base: File, rel: String): File? {
        if (rel.isEmpty() || rel.startsWith("/") || rel.contains('\\')) {
            // 允许 Windows 反斜杠？EPUB 里不应该有；有也不安全
            if (rel.isEmpty() || rel.startsWith("/")) return null
        }
        val parts = rel.replace('\\', '/').split('/')
        if (parts.any { it == ".." || it.isEmpty() }) return null
        val f = File(base, parts.joinToString(File.separator))
        val baseCanon = base.canonicalFile
        val fCanon = f.canonicalFile
        return if (fCanon.path.startsWith(baseCanon.path + File.separator)) f else null
    }
}

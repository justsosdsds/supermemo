package com.supermemo.source

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.QueueStats
import com.supermemo.core.SourceAnchor
import com.supermemo.core.SourceKind
import com.supermemo.core.TreeNode
import com.supermemo.core.TxScope
import org.junit.After
import org.junit.Before
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * EPUB 模块测试：样本全部在测试里用 ZipOutputStream 现造（不依赖外部文件）。
 *
 * 覆盖：
 *   1. EPUB3：container + OPF + 3 章 + nav（嵌套目录）+ css + png
 *   2. EPUB2：NCX 目录
 *   3. 原文件逐字节保留（SHA-256）
 *   4. 相对路径 `../Images/a.png` → assets/Images/a.png
 *   5. DRM 明确失败
 *   6. 缺失资源进 warnings，不崩
 *   7. importChapterAsTopic + SourceAnchor 可查回
 *   8. verify() 正常为空 / 删资源后报错
 *   9. UTF-16 BOM 页面正确解析并重写
 *  10. 固定版式在 warnings 标注
 *  11. importEpub 的 splitDepth 层级建 Topic
 */
class EpubTest {

    private lateinit var tmp: File
    private lateinit var root: File

    @Before
    fun setUp() {
        tmp = File(System.getProperty("java.io.tmpdir"), "sm-epub-${UUID.randomUUID()}")
        tmp.mkdirs()
        root = File(tmp, "collection")
        root.mkdirs()
    }

    @After
    fun tearDown() {
        runCatching { tmp.deleteRecursively() }
    }

    // ══════════════════════════════════════════════════════════════
    //  1. EPUB3 inspect：3 章 + nav 层级 + 资源统计
    // ══════════════════════════════════════════════════════════════

    @Test
    fun epub3InspectReadsSpineAndNavHierarchy() {
        val epub = epub3File()
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val doc = assertNotNull(importer.inspect(epub), "inspect 应成功：${importer.lastError}")
        assertEquals(SourceKind.EPUB, doc.kind)
        assertEquals("三章样书", doc.title)
        assertEquals(3, doc.chapters.size, "spine 有 3 章")
        assertEquals(listOf("第一章", "第二章", "第三章"), doc.chapters.map { it.title })
        // nav 里第二章嵌在第一章下 → depth=1；第一/三章 depth=0
        assertEquals(listOf(0, 1, 0), doc.chapters.map { it.depth })
        assertEquals(listOf("ch1", "ch2", "ch3"), doc.chapters.map { it.id })
        doc.chapters.forEach { ch ->
            assertTrue(ch.renderPath.startsWith("pages/"), "renderPath 必须相对 pages/：${ch.renderPath}")
            assertTrue(ch.cfi.startsWith("epubcfi("), "EPUB 章节应有 CFI：${ch.cfi}")
        }
        // 资源：1 css + 1 png（nav/ch1/ch2/ch3 是页面，不算资源）
        assertEquals(2, doc.assetCount)
        assertEquals((CSS.length + PNG.size).toLong(), doc.assetBytes)
        assertTrue(doc.warnings.none { it.contains("缺失") }, "正常样本不应有缺失资源警告：${doc.warnings}")
        // 不写盘
        assertFalse(File(lib.sourcesDir, doc.sourceId).exists(), "inspect 不应创建原文目录")
    }

    // ══════════════════════════════════════════════════════════════
    //  2/3/4. 导入：原文件逐字节 + 相对路径 + 引用重写
    // ══════════════════════════════════════════════════════════════

    @Test
    fun epub3ImportExtractsPagesAndAssetsPreservingOriginal() {
        val epub = epub3File()
        val sourceSha = sha256(epub)
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val doc = assertNotNull(importer.importEpub(epub, parentSlot = 0, splitDepth = 0), importer.lastError)
        assertEquals(3, doc.chapters.size, "导入后 manifest 仍保留 3 章")

        val dir = File(lib.sourcesDir, doc.sourceId)
        // 原文件逐字节
        val original = File(dir, "original.epub")
        assertTrue(original.isFile, "original.epub 必须存在")
        assertEquals(sourceSha, sha256(original), "original.epub 必须与源文件逐字节一致")
        assertEquals(original.absolutePath, doc.originalPath)

        // 相对路径：OPF 在 OEBPS/，图片在根 Images/ → assets/Images/a.png
        val img = File(dir, "assets/Images/a.png")
        assertTrue(img.isFile, "../Images/a.png 应解析并复制到 assets/Images/a.png")
        assertEquals(PNG.toList(), img.readBytes().toList())

        // assets 保留 EPUB 内部结构；CSS 一字不改（url 相对路径天然有效）
        val css = File(dir, "assets/Styles/main.css")
        assertTrue(css.isFile)
        assertEquals(CSS, css.readText(Charsets.UTF_8))

        // 页面：CSS/图片重写为 ../assets/...，页面间链接扁平化
        val page1 = File(dir, "pages/ch1.xhtml").readText(Charsets.UTF_8)
        assertTrue(page1.contains("../assets/Styles/main.css"), "ch1 的 CSS 引用应重写：$page1")
        assertTrue(page1.contains("../assets/Images/a.png"), "ch1 的图片引用应重写：$page1")
        val page2 = File(dir, "pages/ch2.xhtml").readText(Charsets.UTF_8)
        assertTrue(page2.contains("../assets/Styles/main.css"), "ch2（子目录）的 CSS 引用应重写")
        assertTrue(page2.contains("../assets/Images/a.png"), "ch2 的 ../../Images 应解析到 assets/Images")
        assertTrue(page2.contains("ch1.xhtml#s1"), "页面间链接应扁平化到 pages/：$page2")

        // manifest.json 存在且可读回
        assertTrue(File(dir, "manifest.json").isFile)
        assertEquals(doc.sourceId, lib.source(doc.sourceId)?.sourceId)
        assertEquals(emptyList(), lib.verify(), "正常库 verify() 必须为空：${lib.verify()}")
    }

    // ══════════════════════════════════════════════════════════════
    //  5. DRM：明确失败
    // ══════════════════════════════════════════════════════════════

    @Test
    fun drmBookFailsWithClearMessage() {
        val epub = drmFile()
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val validate = importer.validate(epub)
        assertTrue(validate.any { it.contains("DRM") }, "validate 必须明确报 DRM：$validate")

        assertNull(importer.inspect(epub), "DRM 书 inspect 必须失败")
        assertTrue(importer.lastError.orEmpty().contains("DRM"), "lastError 必须说明 DRM：${importer.lastError}")

        assertNull(lib.importSource(epub), "DRM 书 importSource 必须失败")
        assertTrue(lib.lastError.orEmpty().contains("DRM"), "库 lastError 必须说明 DRM：${lib.lastError}")
        // 不留半成品目录
        assertTrue(lib.sources().isEmpty(), "DRM 失败后不能留下源记录")
        val dirs = lib.sourcesDir.listFiles()?.filter { it.isDirectory }.orEmpty()
        assertTrue(dirs.isEmpty(), "DRM 失败后不能留下半成品目录：$dirs")
    }

    // ══════════════════════════════════════════════════════════════
    //  6. 缺资源：warning，不崩
    // ══════════════════════════════════════════════════════════════

    @Test
    fun missingResourceBecomesWarningAndImportStillSucceeds() {
        val epub = epub3File(missingImage = true)
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val inspected = assertNotNull(importer.inspect(epub), importer.lastError)
        assertTrue(
            inspected.warnings.any { it.contains("nope.png") },
            "inspect 的 warnings 必须记录缺失图片：${inspected.warnings}"
        )

        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
        assertTrue(
            doc.warnings.any { it.contains("nope.png") },
            "导入后的 warnings 必须记录缺失图片：${doc.warnings}"
        )
        val page = File(lib.sourcesDir, "${doc.sourceId}/pages/ch1.xhtml").readText(Charsets.UTF_8)
        assertTrue(page.contains("nope.png"), "缺失引用必须保留原样（不伪造成功）")
        assertEquals(emptyList(), lib.verify(), "缺一个页面引用不等于库损坏")
    }

    // ══════════════════════════════════════════════════════════════
    //  7. importChapterAsTopic + SourceAnchor
    // ══════════════════════════════════════════════════════════════

    @Test
    fun importChapterAsTopicCreatesTopicAndAnchor() {
        val epub = epub3File()
        val writer = FakeWriter()
        val lib = SourceLibraryImpl(root, writer)
        val importer = EpubImporterImpl(lib)
        val doc = assertNotNull(
            lib.importSource(epub, SourceKind.EPUB)?.let { lib.source(it.sourceId) },
            lib.lastError
        )

        val slot = assertNotNull(lib.importChapterAsTopic(doc.sourceId, "ch1", parentSlot = 0), lib.lastError)
        assertEquals("第一章", writer.titles[slot])
        assertEquals(ElementType.TOPIC, writer.types[slot])
        // 正文只放引用标记，不塞原文
        val body = writer.bodies[slot].orEmpty()
        assertTrue(body.contains("data-sm-source=\"${doc.sourceId}/ch1\""), "Topic 正文应含原文引用标记：$body")
        assertFalse(body.contains("正文一"), "Topic 正文不得复制原文（有损转换被禁止）")
        assertTrue(body.length < 200, "引用标记应该很短：$body")

        // 章节回填 topicSlot
        assertEquals(slot, lib.source(doc.sourceId)!!.chapters.first { it.id == "ch1" }.topicSlot)
        // SourceAnchor 立刻可查回
        val a0 = assertNotNull(lib.anchorOf(slot), "anchorOf 应能查回导入时写的锚点")
        assertEquals("ch1", a0.chapterId)
        assertEquals(doc.sourceId, a0.sourceId)

        // 记录精确摘录位置后覆盖同一 slot
        lib.bindAnchor(SourceAnchor(doc.sourceId, "ch1", 10, 20, slot, "epubcfi(/6/2!/4/2)"))
        val a1 = assertNotNull(lib.anchorOf(slot))
        assertEquals(10, a1.startCodepoint)
        assertEquals(20, a1.endCodepoint)
        assertEquals("epubcfi(/6/2!/4/2)", a1.cfi)
        assertTrue(lib.slotsOfSource(doc.sourceId).contains(slot))

        // 不存在的章节明确失败
        assertNull(lib.importChapterAsTopic(doc.sourceId, "nope", 0))
        assertTrue(lib.lastError.orEmpty().contains("章节不存在"), lib.lastError)
    }

    // ══════════════════════════════════════════════════════════════
    //  7b. 小节（TOC 里同文件 #fragment）也能建成独立 Topic
    // ══════════════════════════════════════════════════════════════

    @Test
    fun tocSectionBecomesIndependentTopic() {
        val epub = epub3File()
        val writer = FakeWriter()
        val lib = SourceLibraryImpl(root, writer)
        val importer = EpubImporterImpl(lib)
        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)

        val toc = lib.tocOf(doc.sourceId)
        val idx = toc.indexOfFirst { it.title == "3.1 小节" }
        assertTrue(idx >= 0, "TOC 里的小节必须保留下来（章节或小节加入增量阅读队列）：$toc")
        assertEquals("ch3", toc[idx].chapterId)
        assertEquals("s1", toc[idx].fragment)
        assertEquals(1, toc[idx].depth)

        val slot = assertNotNull(lib.importTocNodeAsTopic(doc.sourceId, idx, parentSlot = 0), lib.lastError)
        assertEquals("3.1 小节", writer.titles[slot])
        assertTrue(
            writer.bodies[slot].orEmpty().contains("${doc.sourceId}/ch3#s1"),
            "小节 Topic 必须带 #fragment：${writer.bodies[slot]}"
        )
        val anchor = assertNotNull(lib.anchorOf(slot), "小节 Topic 也要能查回原文位置")
        assertEquals("ch3", anchor.chapterId)
        assertEquals(slot, lib.tocOf(doc.sourceId)[idx].topicSlot, "小节 topicSlot 必须回填")
        assertTrue(lib.slotsOfSource(doc.sourceId).contains(slot))
        // 章节结构本身不受影响（仍是 3 章，不把小节塞成假章节）
        assertEquals(3, lib.source(doc.sourceId)!!.chapters.size)

        assertNull(lib.importTocNodeAsTopic(doc.sourceId, 999, 0))
        assertTrue(lib.lastError.orEmpty().contains("目录节点不存在"), lib.lastError)
    }

    // ══════════════════════════════════════════════════════════════
    //  8. verify：删资源必须报错
    // ══════════════════════════════════════════════════════════════

    @Test
    fun verifyDetectsDeletedAssetAndMissingOriginal() {
        val epub = epub3File()
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)
        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
        val dir = File(lib.sourcesDir, doc.sourceId)

        assertEquals(emptyList(), lib.verify())

        val img = File(dir, "assets/Images/a.png")
        assertTrue(img.delete(), "测试前提：删掉资源")
        val problems = lib.verify()
        assertTrue(problems.isNotEmpty(), "删了 assets 后 verify 必须报错")
        assertTrue(
            problems.any { it.contains("资源缺失") || it.contains("数量不符") || it.contains("a.png") },
            "verify 错误应指出资源问题：$problems"
        )

        // 恢复资源，再删原文件
        img.writeBytes(PNG)
        assertEquals(emptyList(), lib.verify())
        assertTrue(File(dir, "original.epub").delete())
        assertTrue(lib.verify().any { it.contains("原始文件") }, "原文件缺失必须报错：${lib.verify()}")
    }

    // ══════════════════════════════════════════════════════════════
    //  9. UTF-16 BOM
    // ══════════════════════════════════════════════════════════════

    @Test
    fun utf16BomPageParsedAndRewritten() {
        val epub = epub3File(utf16Chapter = true)
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
        val pageBytes = File(lib.sourcesDir, "${doc.sourceId}/pages/ch1.xhtml").readBytes()
        assertTrue(pageBytes.size >= 2)
        assertEquals(0xFF.toByte(), pageBytes[0], "UTF-16LE BOM 必须保留")
        assertEquals(0xFE.toByte(), pageBytes[1], "UTF-16LE BOM 必须保留")
        val text = String(pageBytes.copyOfRange(2, pageBytes.size), Charsets.UTF_16LE)
        assertTrue(text.contains("正文一"), "UTF-16 正文必须正确解码：$text")
        assertTrue(text.contains("../assets/Images/a.png"), "UTF-16 页面里的引用也要重写：$text")
        assertTrue(text.contains("../assets/Styles/main.css"), "UTF-16 页面里的 CSS 也要重写")
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    // 10. 固定版式 / 不支持格式提示
    // ══════════════════════════════════════════════════════════════

    @Test
    fun fixedLayoutIsDetectedAndWarned() {
        val epub = epub3File(fixedLayout = true)
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)
        val doc = assertNotNull(importer.inspect(epub), importer.lastError)
        assertTrue(
            doc.warnings.any { it.contains("固定版式") || it.contains("pre-paginated") },
            "固定版式必须进 warnings：${doc.warnings}"
        )
        assertTrue(importer.validate(epub).any { it.contains("固定版式") }, importer.validate(epub).toString())
    }

    // ══════════════════════════════════════════════════════════════
    // 11. splitDepth 层级建 Topic
    // ══════════════════════════════════════════════════════════════

    @Test
    fun importEpubSplitDepthBuildsNestedTopics() {
        val epub = epub3File()

        // splitDepth = 0：只建顶层章（ch1、ch3；ch2 是 depth 1）
        run {
            val writer = FakeWriter()
            val lib = SourceLibraryImpl(root, writer)
            val importer = EpubImporterImpl(lib)
            val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
            assertEquals(setOf("第一章", "第三章"), writer.titles.values.toSet(), "只建顶层章")
            assertEquals(2, lib.slotsOfSource(doc.sourceId).size)
        }

        // splitDepth = 99：全部建（负数现在表示「整本一个元素」，见下一个用例）
        run {
            val root2 = File(tmp, "collection2")
            root2.mkdirs()
            val writer = FakeWriter()
            val lib = SourceLibraryImpl(root2, writer)
            val importer = EpubImporterImpl(lib)
            val doc = assertNotNull(importer.importEpub(epub, 0, 99), importer.lastError)
            assertEquals(setOf("第一章", "第二章", "第三章"), writer.titles.values.toSet())
            assertEquals(3, lib.slotsOfSource(doc.sourceId).size)
            val ch1Slot = writer.titles.entries.first { it.value == "第一章" }.key
            val ch2Slot = writer.titles.entries.first { it.value == "第二章" }.key
            val ch3Slot = writer.titles.entries.first { it.value == "第三章" }.key
            assertTrue(writer.childrenOf(ch1Slot).contains(ch2Slot), "第二章（depth1）应挂在第一章下")
            assertFalse(writer.childrenOf(ch1Slot).contains(ch3Slot), "第三章是顶层章，不能挂第一章下")
        }
    }

    /**
     * splitDepth < 0 = **整本书一个元素**（用户 2026-12-06 的要求）。
     *
     * 一本书只产生 1 个 Topic，标题是**书名**，正文标记指向**第一章**；
     * 章节切换靠阅读器里的目录侧栏，不在知识树里铺开。
     */
    @Test
    fun importEpubAsWholeBookCreatesSingleTopic() {
        val epub = epub3File()
        val root3 = File(tmp, "collection-book")
        root3.mkdirs()
        val writer = FakeWriter()
        val lib = SourceLibraryImpl(root3, writer)
        val importer = EpubImporterImpl(lib)

        val doc = assertNotNull(importer.importEpub(epub, 0, -1), importer.lastError)

        assertEquals(1, lib.slotsOfSource(doc.sourceId).size, "整本模式只应建 1 个元素")
        val only = writer.titles.values.single()
        assertFalse(
            only.startsWith("第"),
            "标题应当是书名而不是章节名，实际=$only"
        )

        // 正文标记必须指向第一章，且带 data-sm-book 供 UI 识别
        val body = writer.bodies.values.single()
        assertTrue(body.contains("data-sm-source"), "标记里要有 data-sm-source，实际=$body")
        assertTrue(body.contains("data-sm-book"), "标记里要有 data-sm-book，实际=$body")
        assertTrue(
            body.contains(doc.chapters.first().id),
            "标记应指向第一章 ${doc.chapters.first().id}，实际=$body"
        )
    }

    // ══════════════════════════════════════════════════════════════
    // 12. EPUB2 NCX
    // ══════════════════════════════════════════════════════════════

    @Test
    fun epub2InspectUsesNcxTocAndImportWorks() {
        val epub = epub2File()
        val lib = SourceLibraryImpl(root)
        val importer = EpubImporterImpl(lib)

        val doc = assertNotNull(importer.inspect(epub), importer.lastError)
        assertEquals("两章样书", doc.title)
        assertEquals(2, doc.chapters.size)
        assertEquals(listOf("第一章", "第二章"), doc.chapters.map { it.title })
        assertEquals(listOf(0, 1), doc.chapters.map { it.depth }, "EPUB2 NCX 嵌套 navPoint → 层级")
        assertEquals(2, doc.assetCount, "EPUB2 样本：CSS + 保留下来的 NCX 目录文件")
        assertTrue(importer.validate(epub).any { it.contains("EPUB 2") || it.contains("2.0") }, importer.validate(epub).toString())

        val imported = assertNotNull(importer.importEpub(epub, 0, -1), importer.lastError)
        val dir = File(lib.sourcesDir, imported.sourceId)
        assertTrue(File(dir, "pages/ch1.xhtml").isFile)
        assertTrue(File(dir, "pages/ch2.xhtml").isFile)
        assertTrue(File(dir, "assets/Styles/main.css").isFile)
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    // 13. importSource 类型识别（HTML 单章也要能走）
    // ══════════════════════════════════════════════════════════════

    @Test
    fun importSourceDetectsHtmlAndSingleChapterWorks() {
        val html = File(tmp, "page.html")
        val png = File(tmp, "pic.png")
        png.writeBytes(PNG)
        html.writeText(
            """<!DOCTYPE html>
<html><head><title>网页标题</title></head>
<body><h1>网页标题</h1><p>正文</p><img src="pic.png"/></body></html>""",
            Charsets.UTF_8
        )

        val lib = SourceLibraryImpl(root)
        assertEquals(SourceKind.HTML, SourceLibraryImpl.detectKind(html))
        val doc = assertNotNull(lib.importSource(html), lib.lastError)
        assertEquals(SourceKind.HTML, doc.kind)
        assertEquals("网页标题", doc.title)
        assertEquals(1, doc.chapters.size, "HTML 只有一章")
        assertEquals("pages/ch1.html", doc.chapters[0].renderPath)
        assertEquals(1, doc.assetCount)
        assertEquals(emptyList(), lib.verify(), lib.verify().toString())

        val page = File(lib.sourcesDir, "${doc.sourceId}/pages/ch1.html").readText(Charsets.UTF_8)
        assertTrue(page.contains("../assets/pic.png"), "HTML 本地资源引用应重写：$page")

        // 不支持的格式：明确失败，不静默
        val md = File(tmp, "note.md")
        md.writeText("# hi", Charsets.UTF_8)
        assertEquals(SourceKind.MARKDOWN, SourceLibraryImpl.detectKind(md))
        assertNull(lib.importSource(md))
        assertTrue(lib.lastError.orEmpty().contains("不支持"), lib.lastError)
    }

    // ══════════════════════════════════════════════════════════════
    //  样本构造
    // ══════════════════════════════════════════════════════════════

    private fun epub3File(
        missingImage: Boolean = false,
        fixedLayout: Boolean = false,
        utf16Chapter: Boolean = false
    ): File {
        val opf = buildString {
            append("""<?xml version="1.0" encoding="UTF-8"?>""").append('\n')
            append("""<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">""")
            append('\n')
            append("""  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">""")
            append("""<dc:title>三章样书</dc:title><dc:language>zh</dc:language>""")
            append("""<dc:identifier id="bookid">urn:uuid:epub3-sample</dc:identifier>""")
            append("""<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>""")
            if (fixedLayout) append("""<meta property="rendition:layout">pre-paginated</meta>""")
            append("</metadata>\n  <manifest>\n")
            append("""    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>""")
            append('\n')
            append("""    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>""").append('\n')
            append("""    <item id="ch2" href="Text/ch2.xhtml" media-type="application/xhtml+xml"/>""").append('\n')
            append("""    <item id="ch3" href="Text/ch3.xhtml" media-type="application/xhtml+xml"/>""").append('\n')
            append("""    <item id="css" href="Styles/main.css" media-type="text/css"/>""").append('\n')
            if (!missingImage) {
                append("""    <item id="pic" href="../Images/a.png" media-type="image/png"/>""").append('\n')
            } else {
                // 清单里也不存在：页面引用了缺失图片（模拟真实破损书）
                append("""    <item id="pic" href="../Images/nope.png" media-type="image/png"/>""").append('\n')
            }
            append("  </manifest>\n  <spine>\n")
            append("""    <itemref idref="ch1"/>""").append('\n')
            append("""    <itemref idref="ch2"/>""").append('\n')
            append("""    <itemref idref="ch3"/>""").append('\n')
            append("  </spine>\n</package>")
        }

        val nav = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>目录</title></head>
<body>
  <nav epub:type="toc"><h1>目录</h1>
    <ol>
      <li><a href="ch1.xhtml">第一章</a>
        <ol><li><a href="Text/ch2.xhtml">第二章</a></li></ol>
      </li>
      <li><a href="Text/ch3.xhtml">第三章</a>
        <ol><li><a href="Text/ch3.xhtml#s1">3.1 小节</a></li></ol>
      </li>
    </ol>
  </nav>
</body>
</html>"""

        val imgRef = if (missingImage) "../Images/nope.png" else "../Images/a.png"
        val ch1 = pageXml(
            "第一章",
            """<h1>第一章 起</h1>
<link rel="stylesheet" href="Styles/main.css" type="text/css"/>
<p>正文一</p>
<p><img src="$imgRef" alt="pic"/></p>
<p><a href="Text/ch2.xhtml#s1">跳到第二章</a></p>""",
            utf16 = utf16Chapter
        )
        val ch2 = pageXml(
            "第二章",
            """<h1>第二章</h1>
<link rel="stylesheet" href="../Styles/main.css" type="text/css"/>
<p>正文二</p>
<p><img src="../../Images/a.png" alt="pic"/></p>
<p><a href="../ch1.xhtml#s1">回第一章</a></p>"""
        )
        val ch3 = pageXml(
            "第三章",
            """<h1 id="s1">第三章</h1><p>正文三</p>"""
        )

        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(containerXml("OEBPS/content.opf"))
        entries += "OEBPS/content.opf" to t(opf)
        entries += "OEBPS/nav.xhtml" to t(nav)
        entries += "OEBPS/ch1.xhtml" to ch1
        entries += "OEBPS/Text/ch2.xhtml" to ch2
        entries += "OEBPS/Text/ch3.xhtml" to ch3
        entries += "OEBPS/Styles/main.css" to t(CSS)
        if (!missingImage) entries += "Images/a.png" to PNG

        val f = File(tmp, "sample3.epub")
        writeEpub(f, entries)
        return f
    }

    private fun epub2File(): File {
        val opf = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="bookid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>两章样书</dc:title>
    <dc:language>zh</dc:language>
    <dc:identifier id="bookid">urn:uuid:epub2-sample</dc:identifier>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="Styles/main.css" media-type="text/css"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>"""

        val ncx = """<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="urn:uuid:epub2-sample"/></head>
  <docTitle><text>两章样书</text></docTitle>
  <navMap>
    <navPoint id="n1" playOrder="1">
      <navLabel><text>第一章</text></navLabel>
      <content src="ch1.xhtml"/>
      <navPoint id="n2" playOrder="2">
        <navLabel><text>第二章</text></navLabel>
        <content src="ch2.xhtml"/>
      </navPoint>
    </navPoint>
  </navMap>
</ncx>"""

        val ch1 = pageXml(
            "第一章",
            """<h1>第一章</h1><link rel="stylesheet" href="Styles/main.css" type="text/css"/><p>EPUB2 正文一</p>"""
        )
        val ch2 = pageXml("第二章", """<h1>第二章</h1><p>EPUB2 正文二</p>""")

        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(containerXml("OEBPS/content.opf"))
        entries += "OEBPS/content.opf" to t(opf)
        entries += "OEBPS/toc.ncx" to t(ncx)
        entries += "OEBPS/ch1.xhtml" to ch1
        entries += "OEBPS/ch2.xhtml" to ch2
        entries += "OEBPS/Styles/main.css" to t(CSS)

        val f = File(tmp, "sample2.epub")
        writeEpub(f, entries)
        return f
    }

    private fun drmFile(): File {
        val opf = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>加密书</dc:title>
    <dc:identifier id="bookid">urn:uuid:drm</dc:identifier>
  </metadata>
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="ch1"/></spine>
</package>"""

        val encryption = """<?xml version="1.0" encoding="UTF-8"?>
<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
            xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
  <enc:EncryptedData>
    <enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>
    <enc:CipherData><enc:CipherReference URI="OEBPS/ch1.xhtml"/></enc:CipherData>
  </enc:EncryptedData>
</encryption>"""

        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(containerXml("OEBPS/content.opf"))
        entries += "META-INF/encryption.xml" to t(encryption)
        entries += "OEBPS/content.opf" to t(opf)
        entries += "OEBPS/ch1.xhtml" to pageXml("第一章", "<h1>第一章</h1><p>看不到</p>")

        val f = File(tmp, "drm.epub")
        writeEpub(f, entries)
        return f
    }

    private fun containerXml(opfPath: String) = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="$opfPath" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"""

    private fun pageXml(title: String, body: String, utf16: Boolean = false): ByteArray {
        val enc = if (utf16) "UTF-16" else "UTF-8"
        val xml = """<?xml version="1.0" encoding="$enc"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>$title</title></head>
<body>
$body
</body>
</html>"""
        return if (utf16) {
            // BOM + UTF-16LE（Windows/Java 常见的 BOM 编码）
            byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + xml.toByteArray(Charsets.UTF_16LE)
        } else {
            xml.toByteArray(Charsets.UTF_8)
        }
    }

    private fun writeEpub(file: File, entries: List<Pair<String, ByteArray>>) {
        file.parentFile?.mkdirs()
        ZipOutputStream(file.outputStream().buffered()).use { zos ->
            val mt = "application/epub+zip".toByteArray(Charsets.US_ASCII)
            val e = ZipEntry("mimetype").apply {
                method = ZipEntry.STORED
                size = mt.size.toLong()
                compressedSize = mt.size.toLong()
                crc = CRC32().apply { update(mt) }.value
            }
            zos.putNextEntry(e)
            zos.write(mt)
            zos.closeEntry()
            for ((name, bytes) in entries) {
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }
        }
    }

    private fun t(s: String): ByteArray = s.toByteArray(Charsets.UTF_8)

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val digest = md.digest(file.readBytes())
        return digest.joinToString("") { "%02x".format(it.toInt() and 0xFF) }
    }

    // ══════════════════════════════════════════════════════════════
    //  测试替身：内存 CollectionWriter（不碰磁盘）
    // ══════════════════════════════════════════════════════════════

    private class FakeWriter : CollectionWriter {
        override val root: String = "fake"
        override val loaded: Boolean = true
        val titles = LinkedHashMap<Int, String>()
        val bodies = LinkedHashMap<Int, String>()
        val types = LinkedHashMap<Int, Int>()
        val parents = HashMap<Int, Int>()
        val childrenMap = HashMap<Int, MutableList<Int>>()
        private var nextSlot = 1

        override fun load(): Boolean = true
        override fun element(slot: Int): ElementView? = null
        override fun allSlots(): List<Int> = titles.keys.sorted()
        override fun buildTree(rootSlot: Int): TreeNode = TreeNode(1, "root", ElementType.TOPIC, 0, emptyList())
        override fun childrenOf(slot: Int): List<Int> = childrenMap[slot]?.toList() ?: emptyList()
        override fun title(slot: Int): String = titles[slot] ?: ""
        override fun body(slot: Int): String = bodies[slot] ?: ""
        override fun dueSlots(dayNumber: Int): List<Int> = emptyList()
        override fun queue(): List<Int> = emptyList()
        override fun dayZero(): Double = 0.0
        override fun todayDayIndex(): Int = 0
        override fun stats(): QueueStats = QueueStats(0, 0, 0, 0, 0, 0)

        override fun <T> transaction(block: TxScope.() -> T): T = block(FakeTx(this))

        private class FakeTx(private val w: FakeWriter) : TxScope {
            override fun elementBytes(slot: Int): ByteArray? = null
            override fun putElementBytes(slot: Int, bytes: ByteArray) = Unit
            override fun createElement(
                parentSlot: Int,
                type: Int,
                title: String,
                body: String,
                af: Double,
                ordinal: Double
            ): Int {
                val slot = w.nextSlot++
                w.titles[slot] = title
                w.bodies[slot] = body
                w.types[slot] = type
                w.parents[slot] = parentSlot
                if (parentSlot > 0) w.childrenMap.getOrPut(parentSlot) { ArrayList() }.add(slot)
                return slot
            }

            override fun putTitle(slot: Int, title: String) {
                w.titles[slot] = title
            }

            override fun putBody(slot: Int, body: String) {
                w.bodies[slot] = body
            }

            override fun appendHistory(
                slot: Int, reps: Int, lapses: Int, whenTdt: Double,
                af: Double, grade: Int, newIntervalMs: Int
            ): Int = 0

            override fun putSchedule(
                slot: Int, reps: Int, interval: Int, af: Double, ratio: Double,
                lastRep: Double, lastHistoryRow: Int
            ) = Unit

            override fun putState(slot: Int, state: Int) = Unit
            override fun putRepetitions(slot: Int, value: Int) = Unit
            override fun bumpWorkload(dayIndex: Int, delta: Int, type: Int) = Unit
            override fun moveToQueueTail(slot: Int) = Unit
            override fun ensureQueueConsistent() = Unit
            override fun retireElement(slot: Int) = Unit
            override fun purgeElement(slot: Int) = Unit
        }
    }

    companion object {
        private const val CSS = """body { font-family: serif; background: url("../Images/a.png"); }
p { text-indent: 2em; }"""

        /** 8 字节 PNG 签名 + 一点数据（不解析图片，只验证逐字节复制） */
        private val PNG: ByteArray = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52
        )
    }
}

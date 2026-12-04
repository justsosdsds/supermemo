package com.supermemo.corpus

import com.supermemo.core.SourceKind
import com.supermemo.source.EpubImporterImpl
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import java.nio.charset.Charset
import java.util.Locale
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════
 *  EPUB 还原度测试集（工具生成的真实文档，不是临时拼的字符串）
 * ═══════════════════════════════════════════════════════════════════
 *
 * 文档由 `tools/corpus/gen_corpus.py` 生成到 `testdata/corpus/`。
 * 每个测试都断言：
 *   · 章节数 / 标题 / 层级（TOC 来源 nav 或 NCX）
 *   · 资源全部落地，且与 EPUB 内原始条**逐字节**一致
 *   · original.epub 的 SHA-256 与 corpus 源文件一致，导入后源文件也没被改
 *   · 渲染页/resource CSS 里没有残留外链，本地引用都能落到磁盘（离线可读）
 *   · 不支持/固定版式/缺资源/音频等明确进 warnings（不静默丢失）
 *
 * 覆盖：01 EPUB3、02 EPUB2、03 固定版式、04 竖排、05 注音、06 内嵌字体、
 *       07 复杂表格、08 MathML、10 SVG、11 脚注/跨章链接、13 长章节、
 *       14 36 章大书（含加载耗时）、15 恶劣输入（三种编码/缺资源/超长行/深嵌套）。
 */
class CorpusFidelityTest {

    private lateinit var fixture: CorpusFixture
    private lateinit var lib: SourceLibraryImpl

    @BeforeTest
    fun setUp() {
        fixture = CorpusFixture()
        lib = fixture.library()
    }

    @AfterTest
    fun tearDown() {
        fixture.cleanup()
    }

    // ══════════════════════════════════════════════════════════════
    //  0. corpus 本身完整、未被手改（生成器幂等的守卫）
    // ══════════════════════════════════════════════════════════════

    @Test
    fun corpusManifestMatchesDiskAndAllDocumentsExist() {
        assertTrue(File(Corpus.root, "corpus_manifest.json").isFile, "corpus 清单缺失：${Corpus.root}")
        CORPUS_NAMES.forEach { name ->
            assertTrue(Corpus.file(name).exists(), "第 $name 号文档缺失（先运行 gen_corpus.py）")
        }
        val text = File(Corpus.root, "corpus_manifest.json").readText(Charsets.UTF_8)
        val entries = Regex(
            """"path"\s*:\s*"([^"]+)"\s*,\s*"bytes"\s*:\s*(\d+)\s*,\s*"sha256"\s*:\s*"([0-9a-f]{64})""""
        ).findAll(text).map {
            Triple(it.groupValues[1], it.groupValues[2].toLong(), it.groupValues[3])
        }.toList()
        assertEquals(19, entries.size, "corpus 清单文件数（15 个文档共 19 个文件）")
        for ((path, bytes, sha) in entries) {
            val f = File(Corpus.root, path)
            assertTrue(f.isFile, "清单里的文件不存在：$path")
            assertEquals(bytes, f.length(), "corpus 文件大小与清单不符：$path")
            assertEquals(sha, sha256(f), "corpus 文件 SHA-256 与清单不符（被手改？）：$path")
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  1. EPUB3 流式：nav 多级目录 / 层级 / 小节节点 / 导入
    // ══════════════════════════════════════════════════════════════

    @Test
    fun epub3NavHierarchyTocNodesAndAssets() {
        val epub = Corpus.file("01_epub3_flow.epub")
        val importer = EpubImporterImpl(lib)

        val inspected = assertNotNull(importer.inspect(epub), "inspect 失败：${importer.lastError}")
        assertEquals(SourceKind.EPUB, inspected.kind)
        assertEquals("古诗十九首选·测试集（EPUB3）", inspected.title)
        assertEquals(3, inspected.chapters.size, "spine 有 3 章")
        assertEquals(
            listOf("第一章 静夜思", "第二章 登鹳雀楼", "第三章 春晓"),
            inspected.chapters.map { it.title }
        )
        assertEquals(listOf(0, 1, 2), inspected.chapters.map { it.depth }, "nav 3 级目录 → depth 0/1/2")
        assertEquals(listOf("ch1", "ch2", "ch3"), inspected.chapters.map { it.id })
        inspected.chapters.forEach {
            assertTrue(it.renderPath.startsWith("pages/"), "renderPath 必须相对 pages/：${it.renderPath}")
            assertTrue(it.cfi.startsWith("epubcfi("), "EPUB 章节应有 CFI：${it.cfi}")
        }
        assertEquals(3, inspected.assetCount, "样式 + PNG + SVG 共 3 个资源")
        assertTrue(
            importer.validate(epub).any { it.contains("目录来源=nav") },
            "validate 应说明目录来自 nav：${importer.validate(epub)}"
        )

        val doc = assertNotNull(importer.importEpub(epub, parentSlot = 0, splitDepth = 0), importer.lastError)
        val toc = lib.tocOf(doc.sourceId)
        assertEquals(4, toc.size, "nav 里 3 章 + 1 个同页小节：$toc")
        val section = toc.first { it.title == "3.1 江雪（同页小节）" }
        assertEquals("ch3", section.chapterId)
        assertEquals("s1", section.fragment)
        assertEquals(3, section.depth)
    }

    @Test
    fun epub3ImportKeepsOriginalAssetsAndFootnoteMarkup() {
        val epub = Corpus.file("01_epub3_flow.epub")
        val sourceSha = sha256(epub)
        val doc = assertNotNull(
            EpubImporterImpl(lib).importEpub(epub, 0, 0),
            "导入失败"
        )
        val dir = sourceDir(lib, doc)

        // 原文件逐字节；corpus 源文件也不得被改
        assertEquals(sourceSha, sha256(File(dir, "original.epub")), "original.epub 必须与源文件逐字节一致")
        assertEquals(sourceSha, sha256(epub), "导入器不得改动 corpus 源文件")

        // 资源逐字节落地
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Images/cover.png"),
            File(dir, "assets/Images/cover.png").readBytes(),
            "cover.png 必须逐字节复制"
        )
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Images/diagram.svg"),
            File(dir, "assets/Images/diagram.svg").readBytes(),
            "diagram.svg 必须逐字节复制"
        )
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Styles/book.css"),
            File(dir, "assets/Styles/book.css").readBytes(),
            "CSS 必须原样保留（assets 保留内部目录结构）"
        )

        // 页面：引用重写、脚注与章节标记保留
        val p1 = decodePage(pageFile(lib, doc, 0))
        assertTrue(p1.contains("../assets/Styles/book.css"), "CSS 引用未重写：$p1")
        assertTrue(p1.contains("../assets/Images/cover.png"), "图片引用未重写：$p1")
        assertTrue(p1.contains("aside epub:type=\"footnote\""), "脚注 aside 丢失：$p1")
        assertTrue(p1.contains("id=\"fn1\"") && p1.contains("id=\"fnref1\""), "脚注锚点丢失")
        assertTrue(p1.contains("href=\"ch2.xhtml\""), "章节间链接应扁平化到 pages/：$p1")
        assertTrue(decodePage(pageFile(lib, doc, 1)).contains("../assets/Images/diagram.svg"))

        assertEquals(emptyList(), lib.verify(), "正常 corpus 的 verify() 必须为空")
        assertNoExternalResourceRefs(dir)
        assertAllRefsResolve(dir)
    }

    // ══════════════════════════════════════════════════════════════
    //  2. EPUB2 流式：NCX 目录
    // ══════════════════════════════════════════════════════════════

    @Test
    fun epub2NcxDrivesNestedHierarchy() {
        val epub = Corpus.file("02_epub2_flow.epub")
        val importer = EpubImporterImpl(lib)
        val inspected = assertNotNull(importer.inspect(epub), "inspect 失败：${importer.lastError}")
        assertEquals("古诗十九首选·测试集（EPUB2）", inspected.title)
        assertEquals(3, inspected.chapters.size)
        assertEquals(listOf(0, 1, 2), inspected.chapters.map { it.depth }, "NCX 嵌套 navPoint → depth 0/1/2")
        val validate = importer.validate(epub)
        assertTrue(validate.any { it.contains("EPUB 2") || it.contains("2.0") }, "$validate")
        assertTrue(validate.any { it.contains("目录来源=ncx") }, "$validate")
        assertEquals(4, inspected.assetCount, "NCX + CSS + PNG + SVG")

        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
        val dir = sourceDir(lib, doc)
        assertTrue(File(dir, "assets/toc.ncx").isFile, "EPUB2 的 NCX 目录文件必须保留")
        assertTrue(File(dir, "pages/ch2.xhtml").isFile)
        assertEquals(emptyList(), lib.verify())
        assertNoExternalResourceRefs(dir)
        assertAllRefsResolve(dir)
    }

    // ══════════════════════════════════════════════════════════════
    //  3. 固定版式：识别 + 标注
    // ══════════════════════════════════════════════════════════════

    @Test
    fun fixedLayoutIsDetectedWarnedAndRecordedInManifest() {
        val epub = Corpus.file("03_fixed_layout.epub")
        val importer = EpubImporterImpl(lib)
        val inspected = assertNotNull(importer.inspect(epub), "inspect 失败：${importer.lastError}")
        assertEquals(2, inspected.chapters.size)
        assertTrue(
            inspected.warnings.any { it.contains("固定版式") || it.contains("pre-paginated") },
            "固定版式必须进 warnings：${inspected.warnings}"
        )
        assertTrue(
            importer.validate(epub).any { it.contains("固定版式") },
            "validate 必须明确说明固定版式：${importer.validate(epub)}"
        )

        val doc = assertNotNull(importer.importEpub(epub, 0, 0), importer.lastError)
        val mf = manifestText(lib, doc)
        assertTrue(mf.contains("\"fixedLayout\": \"true\""), "manifest 必须记录 fixedLayout=true：$mf")
        assertEquals(3, doc.assetCount, "固定版式页：CSS + 2 张整页图")
        assertTrue(File(sourceDir(lib, doc), "assets/Images/page1.png").isFile)
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  4. 中文竖排
    // ══════════════════════════════════════════════════════════════

    @Test
    fun verticalWritingModeCssIsPreserved() {
        val epub = Corpus.file("04_vertical_cn.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val dir = sourceDir(lib, doc)
        val css = File(dir, "assets/Styles/vertical.css").readText(Charsets.UTF_8)
        assertTrue(css.contains("writing-mode: vertical-rl"), "竖排 CSS 丢失：$css")
        assertTrue(css.contains("-epub-writing-mode: vertical-rl"), "EPUB 前缀竖排属性丢失：$css")
        assertTrue(css.contains("text-orientation: upright"), "text-orientation 丢失")
        val p1 = decodePage(pageFile(lib, doc, 0))
        assertTrue(p1.contains("../assets/Styles/vertical.css"), "页面 CSS 引用未指向 assets：$p1")
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  5. 注音
    // ══════════════════════════════════════════════════════════════

    @Test
    fun rubyMarkupIsPreservedVerbatim() {
        val epub = Corpus.file("05_ruby.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val p1 = decodePage(pageFile(lib, doc, 0))
        assertTrue(p1.contains("<ruby>漢<rt>かん</rt></ruby>"), "ruby/rt 注音结构丢失：$p1")
        assertTrue(p1.contains("<ruby>字<rt>じ</rt></ruby>"))
        val p2 = decodePage(pageFile(lib, doc, 1))
        assertTrue(
            p2.contains("<ruby><rb>東京</rb><rp>(</rp><rt>とうきょう</rt><rp>)</rp></ruby>"),
            "rb/rp/rt 注音结构丢失：$p2"
        )
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  6. 内嵌字体
    // ══════════════════════════════════════════════════════════════

    @Test
    fun embeddedFontLandsByteForByteAndFontFaceCssKept() {
        val epub = Corpus.file("06_embedded_font.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val dir = sourceDir(lib, doc)
        val font = File(dir, "assets/Fonts/smc.ttf")
        assertTrue(font.isFile, "内嵌字体未落地：${font.absolutePath}")
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Fonts/smc.ttf"),
            font.readBytes(),
            "字体必须逐字节复制"
        )
        val header = font.readBytes()
        assertEquals(0x00, header[0].toInt() and 0xFF, "TTF sfnt 版本首字节")
        assertEquals(0x01, header[1].toInt() and 0xFF, "TTF sfnt 版本次字节")
        assertTrue(font.length() > 300, "合成 TTF 应有完整表目录：${font.length()} 字节")

        val css = File(dir, "assets/Styles/font.css").readText(Charsets.UTF_8)
        assertTrue(css.contains("@font-face"), "@font-face 丢失：$css")
        assertTrue(css.contains("url(\"../Fonts/smc.ttf\")"), "字体相对路径被破坏：$css")
        val mf = manifestText(lib, doc)
        assertTrue(mf.contains("\"category\": \"font\""), "manifest 未把字体归类为 font")
        assertTrue(mf.contains("\"mediaType\": \"font/ttf\""), "manifest 未保留 font/ttf")
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  7. 复杂表格
    // ══════════════════════════════════════════════════════════════

    @Test
    fun complexTableMarkupIsPreserved() {
        val epub = Corpus.file("07_complex_table.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val page = decodePage(pageFile(lib, doc, 0))
        assertTrue(page.contains("<caption>"), "表格 caption 丢失")
        assertTrue(page.contains("rowspan=\"2\""), "rowspan 丢失")
        assertTrue(page.contains("colspan=\"2\""), "colspan=2 丢失")
        assertTrue(page.contains("colspan=\"3\""), "colspan=3 丢失")
        assertEquals(2, Regex("<table\\b").findAll(page).count(), "外层表 + 嵌套表应共 2 个")
        assertTrue(page.contains("<thead>") && page.contains("<tfoot>"), "表头/表尾丢失")
        assertTrue(page.contains("<th>"), "表头单元格丢失")
    }

    // ══════════════════════════════════════════════════════════════
    //  8. MathML
    // ══════════════════════════════════════════════════════════════

    @Test
    fun mathmlTagsArePreservedNotStripped() {
        val epub = Corpus.file("08_mathml.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val page = decodePage(pageFile(lib, doc, 0))
        assertTrue(page.contains("<math xmlns=\"http://www.w3.org/1998/Math/MathML\""), "MathML 根标签丢失")
        assertTrue(page.contains("<mfrac>"), "分式 mfrac 丢失")
        assertTrue(page.contains("<msqrt>"), "根号 msqrt 丢失")
        assertTrue(page.contains("<msup>"), "上标 msup 丢失")
        assertTrue(page.contains("<msubsup>"), "上下标 msubsup 丢失")
        assertTrue(page.contains("<munderover>"), "求和 munderover 丢失")
        assertTrue(page.contains("</math>"), "MathML 闭合标签丢失（被 strip？）")
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  10. SVG：内联 + 外部文件
    // ══════════════════════════════════════════════════════════════

    @Test
    fun inlineAndExternalSvgArePreserved() {
        val epub = Corpus.file("10_svg.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val dir = sourceDir(lib, doc)
        val page = decodePage(pageFile(lib, doc, 0))
        assertTrue(page.contains("<svg xmlns=\"http://www.w3.org/2000/svg\""), "内联 SVG 丢失")
        assertTrue(page.contains("<linearGradient"), "内联 SVG 渐变丢失")
        assertTrue(page.contains("<circle"), "内联 SVG 圆形丢失")
        assertTrue(page.contains("<text x="), "内联 SVG 文字丢失")
        assertTrue(page.contains("../assets/Images/diagram.svg"), "外部 SVG 引用未重写：$page")
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Images/diagram.svg"),
            File(dir, "assets/Images/diagram.svg").readBytes(),
            "外部 SVG 必须逐字节保留"
        )
        assertEqualsBytes(
            zipBytes(epub, "OEBPS/Images/pixel.png"),
            File(dir, "assets/Images/pixel.png").readBytes(),
            "PNG 必须逐字节保留"
        )
        val mf = manifestText(lib, doc)
        assertTrue(mf.contains("\"mediaType\": \"image/svg+xml\""), "manifest 未保留 SVG media-type")
        assertEquals(emptyList(), lib.verify())
    }

    // ══════════════════════════════════════════════════════════════
    //  11. 脚注与跨章节链接
    // ══════════════════════════════════════════════════════════════

    @Test
    fun footnotesAndCrossChapterLinksAreRewritten() {
        val epub = Corpus.file("11_footnotes_links.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val dir = sourceDir(lib, doc)
        val p1 = decodePage(pageFile(lib, doc, 0))
        // 章间链接：Text/part2/ch2.xhtml#sec → pages/ch2.xhtml#sec
        assertTrue(p1.contains("href=\"ch2.xhtml#sec\""), "跨章链接未扁平化：$p1")
        assertFalse(p1.contains("part2/ch2.xhtml"), "跨章链接仍指向旧目录：$p1")
        // 章内脚注：锚点必须原样
        assertTrue(p1.contains("href=\"#fn1\""), "脚注 href 被改写：$p1")
        assertTrue(p1.contains("id=\"fn1\"") && p1.contains("id=\"fn2\""), "脚注锚点丢失")
        assertTrue(p1.contains("id=\"fnref1\"") && p1.contains("id=\"fnref2\""), "脚注回链 id 丢失")
        // 目标章节的小节锚点仍在
        val p2 = decodePage(pageFile(lib, doc, 1))
        assertTrue(p2.contains("id=\"sec\""), "目标小节 id=sec 丢失")
        assertTrue(p2.contains("../assets/Styles/book.css"), "子目录页面的 CSS 引用未重写")
        assertEquals(emptyList(), lib.verify())
        assertAllRefsResolve(dir)
    }

    // ══════════════════════════════════════════════════════════════
    //  13. 长章节（≥ 200 KB）
    // ══════════════════════════════════════════════════════════════

    @Test
    fun longChapterIsCompleteAndAtLeast200KB() {
        val epub = Corpus.file("13_long_chapter.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        assertEquals(1, doc.chapters.size)
        val pageFile = pageFile(lib, doc, 0)
        assertTrue(pageFile.length() >= 200L * 1024, "长章节页面不足 200 KB：${pageFile.length()}")
        val page = pageFile.readText(Charsets.UTF_8)
        assertTrue(page.contains("第001段"), "长章节开头丢失")
        assertTrue(page.contains("第260段"), "长章节末尾段落丢失（截断？）")
        assertTrue(page.contains("【长章节结尾标记】"), "长章节结尾标记丢失（截断？）")
        assertEquals(emptyList(), lib.verify())
        assertNoExternalResourceRefs(sourceDir(lib, doc))
    }

    // ══════════════════════════════════════════════════════════════
    //  14. 大型电子书（36 章）+ 加载/切换耗时
    // ══════════════════════════════════════════════════════════════

    @Test
    fun largeBookLoadsAll36ChaptersAndReportsTiming() {
        val epub = Corpus.file("14_large_book.epub")
        val importer = EpubImporterImpl(lib)

        val t0 = System.nanoTime()
        val doc = assertNotNull(importer.importEpub(epub, 0, 0), "导入失败")
        val importMs = (System.nanoTime() - t0) / 1_000_000

        val expectedTitles = (1..36).map { String.format(Locale.ROOT, "第 %02d 章 自制测试章节", it) }
        val t1 = System.nanoTime()
        val reloaded = assertNotNull(lib.source(doc.sourceId), "manifest 读回失败")
        val reloadMs = (System.nanoTime() - t1) / 1_000_000
        assertEquals(36, reloaded.chapters.size, "必须导入 36 章")
        assertEquals(expectedTitles, reloaded.chapters.map { it.title })
        assertEquals((1..36).map { String.format(Locale.ROOT, "ch%02d", it) }, reloaded.chapters.map { it.id })
        val dir = sourceDir(lib, doc)
        reloaded.chapters.forEach {
            assertTrue(File(dir, it.renderPath).isFile, "章节页面缺失：${it.renderPath}")
        }

        // “切换章节”最常走的路径：读正文文件 + 读下一个链接
        val t2 = System.nanoTime()
        var bytes = 0L
        reloaded.chapters.forEach { bytes += File(dir, it.renderPath).length() }
        val scanMs = (System.nanoTime() - t2) / 1_000_000

        assertEquals(2, reloaded.assetCount, "大书资源共享：CSS + 封面")
        assertEquals(emptyList(), lib.verify())
        println(
            "[corpus] 14_large_book: import=${importMs}ms, manifest reload=${reloadMs}ms, " +
                "read ${reloaded.chapters.size} pages (${bytes} bytes)=${scanMs}ms"
        )
        // 宽松上限：只防灾难性退化，不做脆弱的毫秒级断言
        assertTrue(importMs < 120_000, "导入 36 章耗时异常：${importMs}ms")
        assertTrue(reloadMs < 30_000, "manifest 读回耗时异常：${reloadMs}ms")
    }

    // ══════════════════════════════════════════════════════════════
    //  15. 恶劣输入：编码混杂 / 缺 CSS / 坏图片 / 超长行 / 深嵌套
    // ══════════════════════════════════════════════════════════════

    @Test
    fun hostileInputKeepsEncodingsAndReportsEveryProblem() {
        val epub = Corpus.file("15_hostile.epub")
        val doc = assertNotNull(EpubImporterImpl(lib).importEpub(epub, 0, 0), "导入失败")
        val dir = sourceDir(lib, doc)

        assertEquals(4, doc.chapters.size)
        assertEquals(listOf(0, 0, 0, 0), doc.chapters.map { it.depth })
        val warnings = doc.warnings.joinToString("\n")
        assertTrue(warnings.contains("missing.css"), "缺失 CSS 未进 warnings：$warnings")
        assertTrue(warnings.contains("broken.png"), "缺失图片未进 warnings：$warnings")
        assertTrue(warnings.contains("音频") || warnings.contains("audio"), "音频资源未提示：$warnings")
        assertEquals(3, doc.assetCount, "可用 CSS + 中文名 PNG + MP3")

        // 1) GB18030（XML 声明）
        val ch1Bytes = pageFile(lib, doc, 0).readBytes()
        val ch1 = String(ch1Bytes, Charset.forName("GB18030"))
        assertTrue(ch1.contains("GB18030-中文-第一章"), "GB18030 章节解码错误")
        assertTrue(ch1.contains("../Styles/missing.css"), "缺失 CSS 引用被静默删除：$ch1")
        assertTrue(ch1.contains("../Images/broken.png"), "缺失图片引用被静默删除：$ch1")
        assertTrue(ch1.contains("assets/Images/"), "中文名图片引用未改写：$ch1")

        // 2) UTF-16LE BOM 保留
        val ch2 = pageFile(lib, doc, 1).readBytes()
        assertEquals(0xFF.toByte(), ch2[0], "UTF-16LE BOM 丢失")
        assertEquals(0xFE.toByte(), ch2[1], "UTF-16LE BOM 丢失")
        assertTrue(
            String(ch2, 2, ch2.size - 2, Charsets.UTF_16LE).contains("UTF16LE-第二章"),
            "UTF-16LE 正文解码错误"
        )

        // 3) UTF-8 BOM 保留
        val ch3 = pageFile(lib, doc, 2).readBytes()
        assertEquals(0xEF.toByte(), ch3[0], "UTF-8 BOM 丢失")
        assertEquals(0xBB.toByte(), ch3[1], "UTF-8 BOM 丢失")
        assertEquals(0xBF.toByte(), ch3[2], "UTF-8 BOM 丢失")
        assertTrue(String(ch3, 3, ch3.size - 3, Charsets.UTF_8).contains("UTF8BOM-第三章"))

        // 4) 超长单行 + 300 层嵌套 + 结尾标记
        val ch4File = pageFile(lib, doc, 3)
        assertTrue(ch4File.length() >= 100L * 1024, "超长行页面不足 100 KB：${ch4File.length()}")
        val ch4 = ch4File.readText(Charsets.UTF_8)
        assertEquals(300, Regex("<div class=\"nest\">").findAll(ch4).count(), "深层嵌套层数丢失")
        assertTrue(ch4.contains("HOSTILE-END"), "章节结尾标记丢失（截断？）")
        assertTrue(ch4.contains("超长行测试文本。"), "超长行内容丢失")

        // 资源：中文 + 空格文件名逐字节落地；坏引用不伪造文件；音频保留
        assertTrue(File(dir, "assets/Images/图 片.png").isFile, "中文/空格文件名资源未落地")
        assertTrue(File(dir, "assets/Media/sample.mp3").isFile, "音频资源未保留")
        assertFalse(File(dir, "assets/Images/broken.png").exists(), "坏图片引用不应伪造出文件")
        assertEquals(emptyList(), lib.verify())
        assertNoExternalResourceRefs(dir)
        assertAllRefsResolve(
            dir,
            allowMissing = setOf("../Styles/missing.css", "../Images/broken.png")
        )
    }
}

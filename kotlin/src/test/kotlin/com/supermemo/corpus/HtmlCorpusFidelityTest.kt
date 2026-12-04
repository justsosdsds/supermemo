package com.supermemo.corpus

import com.supermemo.source.HtmlImporter
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════
 *  HTML 还原度测试集（本地 HTML + MathJax CDN 页面）
 * ═══════════════════════════════════════════════════════════════════
 *
 * 09：LaTeX 公式页。MathJax CDN 的 `<script src>` 必须被删除且**不下载**，
 *     页内 `requires-network` 标注保留 —— 离线时公式退化为 LaTeX 源文本，
 *     这是“需要网络”，测试断言它被明确标注而不是静默失败。
 * 12：HTML + CSS + PNG + SVG + TTF 全相对路径目录。断言全部资源落地、
 *     引用改成 ../assets/…、原文件 SHA-256 不变、无外链、离线引用全可解析。
 */
class HtmlCorpusFidelityTest {

    private lateinit var fixture: CorpusFixture
    private lateinit var lib: SourceLibraryImpl
    private lateinit var importer: HtmlImporter

    @BeforeTest
    fun setUp() {
        fixture = CorpusFixture()
        lib = fixture.library()
        importer = HtmlImporter(lib)
    }

    @AfterTest
    fun tearDown() {
        fixture.cleanup()
    }

    // ══════════════════════════════════════════════════════════════
    //  09. LaTeX / MathJax CDN：需要网络被明确标注、脚本删除
    // ══════════════════════════════════════════════════════════════

    @Test
    fun mathjaxPageMarksNetworkDependencyAndNeverFetchesScript() {
        val html = Corpus.file("09_mathjax_latex.html")
        val sourceSha = sha256(html)
        val doc = assertNotNull(
            importer.importHtml(html.absolutePath, parentSlot = 0),
            "导入失败：${importer.lastError}"
        )
        val dir = sourceDir(lib, doc)
        assertEquals("MathJax 公式测试（需要网络）", doc.title)

        // 原文件逐字节；corpus 源文件不被改动
        assertEquals(sourceSha, sha256(File(dir, "original.html")), "original.html 必须逐字节一致")
        assertEquals(sourceSha, sha256(html), "导入器不得改动 corpus 源文件")

        val page = File(dir, "pages/index.html").readText(Charsets.UTF_8)
        // “需要网络”标注必须保留（meta + 可见文字 + data 属性）
        assertTrue(page.contains("requires-network"), "requires-network 标注丢失：$page")
        assertTrue(page.contains("data-requires-network=\"mathjax-cdn\""), "data 标注丢失")
        assertTrue(page.contains("需要网络"), "可见的“需要网络”提示丢失")
        // LaTeX 源文本保留（离线时这就是可读内容）
        assertTrue(page.contains("\\(E = mc^2\\)"), "行内 LaTeX 丢失：$page")
        assertTrue(page.contains("\\frac{a+b}{2}"), "分式 LaTeX 丢失：$page")
        assertTrue(page.contains("\\sqrt{x^2+y^2}"), "根号 LaTeX 丢失：$page")

        // 外部脚本必须删除且从未下载
        assertFalse(page.contains("<script", ignoreCase = true), "script 标签残留：$page")
        assertFalse(page.contains("cdn.jsdelivr.net"), "CDN URL 残留：$page")
        val warnings = doc.warnings.joinToString("\n")
        assertTrue(warnings.contains("removed <script src="), "脚本删除未记录：$warnings")
        assertTrue(warnings.contains("mathjax"), "被删脚本未指明是 MathJax：$warnings")

        assertEquals(emptyList(), lib.verify())
        assertNoExternalResourceRefs(dir)
        assertAllRefsResolve(dir)
    }

    // ══════════════════════════════════════════════════════════════
    //  12. HTML 本地关联资源：CSS / PNG / SVG / TTF 全部落地
    // ══════════════════════════════════════════════════════════════

    @Test
    fun htmlBundleLocalizesEveryRelativeAssetOffline() {
        val index = Corpus.file("12_html_bundle/index.html")
        val sourceSha = sha256(index)
        val doc = assertNotNull(
            importer.importHtml(index.absolutePath, parentSlot = 0),
            "导入失败：${importer.lastError}"
        )
        val dir = sourceDir(lib, doc)
        assertEquals("HTML 本地关联资源测试", doc.title)
        assertEquals(sourceSha, sha256(File(dir, "original.html")), "original.html 必须逐字节一致")
        assertEquals(sourceSha, sha256(index), "导入器不得改动 corpus 源文件")
        assertEquals(4, doc.assetCount, "CSS + PNG + SVG + TTF 共 4 个资源")

        val expected = listOf(
            "assets/css/book.css",
            "assets/img/pic.png",
            "assets/img/icon.svg",
            "assets/fonts/smc.ttf"
        )
        expected.forEach { rel ->
            assertTrue(File(dir, rel).isFile, "本地资源未落地：$rel")
        }
        // 逐字节
        assertEqualsBytes(
            Corpus.file("12_html_bundle/img/pic.png").readBytes(),
            File(dir, "assets/img/pic.png").readBytes(),
            "PNG 必须逐字节复制"
        )
        assertEqualsBytes(
            Corpus.file("12_html_bundle/img/icon.svg").readBytes(),
            File(dir, "assets/img/icon.svg").readBytes(),
            "SVG 必须逐字节复制"
        )
        assertEqualsBytes(
            Corpus.file("12_html_bundle/fonts/smc.ttf").readBytes(),
            File(dir, "assets/fonts/smc.ttf").readBytes(),
            "TTF 必须逐字节复制"
        )
        val ttf = File(dir, "assets/fonts/smc.ttf").readBytes()
        assertEquals(0x00, ttf[0].toInt() and 0xFF, "TTF sfnt 版本首字节")
        assertEquals(0x01, ttf[1].toInt() and 0xFF, "TTF sfnt 版本次字节")

        // 页面引用改写
        val page = File(dir, "pages/index.html").readText(Charsets.UTF_8)
        assertTrue(page.contains("../assets/css/book.css"), "CSS 引用未改写：$page")
        assertTrue(page.contains("../assets/img/pic.png"), "图片引用未改写：$page")
        assertTrue(page.contains("../assets/img/icon.svg"), "SVG 引用未改写：$page")

        // CSS 里的 @font-face 与相对字体路径保留（相对 CSS 自身可解析）
        val css = File(dir, "assets/css/book.css").readText(Charsets.UTF_8)
        assertTrue(css.contains("@font-face"), "@font-face 丢失：$css")
        assertTrue(css.contains("../fonts/smc.ttf"), "字体相对路径错误：$css")

        assertEquals(emptyList(), lib.verify())
        assertNoExternalResourceRefs(dir)
        assertAllRefsResolve(dir)
    }
}

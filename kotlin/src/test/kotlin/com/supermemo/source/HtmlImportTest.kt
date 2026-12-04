package com.supermemo.source

import com.supermemo.core.SourceDocument
import com.supermemo.core.SourceKind
import com.supermemo.core.SourceLibrary
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.net.InetSocketAddress
import java.nio.charset.Charset
import java.nio.file.Files
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * HTML 高保真导入回归测试。
 *
 * 全部用 **JDK 自带 `com.sun.net.httpserver.HttpServer`**，只绑 `127.0.0.1`
 * （端口 0 随机），**绝不联网**。每个测试用独立临时集合根，互不污染。
 *
 * 覆盖任务书的 9 条验收点 + 资源预览不写盘 + 真实 SourceLibrary 集成。
 */
class HtmlImportTest {

    // ══════════════════════════════════════════════════════════════════
    //  Fixture
    // ══════════════════════════════════════════════════════════════════

    private lateinit var site: TestSite
    private lateinit var root: File
    private lateinit var library: SourceLibraryImpl
    private lateinit var importer: HtmlImporter

    @BeforeTest
    fun setUp() {
        site = TestSite()
        root = Files.createTempDirectory("sm-html-import-test-").toFile()
        library = SourceLibraryImpl(collectionRoot = root)
        importer = HtmlImporter(library = library)
    }

    @AfterTest
    fun tearDown() {
        site.stop()
        runCatching { root.deleteRecursively() }
    }

    // ══════════════════════════════════════════════════════════════════
    //  1. 全类型资源 + 无残留外链
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun downloadsAllAssetKindsAndLeavesNoExternalUrls() {
        val page = """
            <!DOCTYPE html>
            <html lang="zh-CN"><head>
            <meta charset="utf-8">
            <title>高保真测试：中文排版</title>
            <link rel="stylesheet" href="/css/main.css">
            <style>body{background:url('/img/bg.png') no-repeat;}</style>
            </head><body>
            <nav>导航链接</nav>
            <article>
              <h1>标题：中文 &amp; 排版</h1>
              <p style="background-image:url('/img/inline.png')">正文，包含中文标点：“引号”、顿号、破折号。</p>
              <table><tr><th>列一</th><td>值</td></tr><tr><th>列二</th><td>2</td></tr></table>
              <math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi><mo>=</mo><mn>1</mn></math>
              <p>脚注<sup><a href="#fn1">1</a></sup></p>
              <pre><code>println("hi")</code></pre>
              <svg width="10" height="10"><image href="/img/svgpic.png" width="10" height="10"/></svg>
              <img src="/img/logo.png" srcset="/img/logo.png 1x, /img/logo2x.png 2x" alt="logo">
              <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" alt="inline-data">
            </article>
            </body></html>
        """.trimIndent()
        site.route("/article/page.html", page)
        site.route("/css/main.css", """
            @font-face{font-family:TestFont;src:url('/fonts/test.woff2') format('woff2');}
            body{font-family:TestFont;background:url('/img/cssbg.png') no-repeat;}
        """.trimIndent(), "text/css; charset=utf-8")
        site.routeBytes("/img/logo.png", png(), "image/png")
        site.routeBytes("/img/logo2x.png", png(), "image/png")
        site.routeBytes("/img/inline.png", png(), "image/png")
        site.routeBytes("/img/bg.png", png(), "image/png")
        site.routeBytes("/img/cssbg.png", png(), "image/png")
        site.routeBytes("/img/svgpic.png", png(), "image/png")
        site.routeBytes("/fonts/test.woff2", intBytes(0x77, 0x4F, 0x46, 0x32), "font/woff2")

        val doc = importer.importHtml("${site.baseUrl}/article/page.html", parentSlot = 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        assertEquals(SourceKind.HTML, doc.kind)

        val dir = sourceDir(doc)
        val pageFile = File(dir, "pages/index.html")
        assertTrue(pageFile.isFile, "pages/index.html missing")
        assertTrue(File(dir, "original.html").isFile, "original.html missing")

        // 资源全部落盘
        for (rel in listOf(
            "assets/css/main.css",
            "assets/img/logo.png",
            "assets/img/logo2x.png",
            "assets/img/inline.png",
            "assets/img/bg.png",
            "assets/img/cssbg.png",
            "assets/img/svgpic.png",
            "assets/fonts/test.woff2"
        )) {
            assertTrue(File(dir, rel).isFile, "missing localized asset: $rel")
        }

        // 原始文件逐字节一致
        assertEquals(sha256(site.body("/article/page.html")), sha256(File(dir, "original.html").readBytes()))

        // 页面里没有外部资源 URL；表格/公式/SVG/代码块/中文都保留
        val html = pageFile.readText(Charsets.UTF_8)
        assertNoExternalResourceRefs(html, "pages/index.html")
        assertTrue(html.contains("<table"), "complex table lost")
        assertTrue(html.contains("<math"), "MathML lost")
        assertTrue(html.contains("<svg"), "inline SVG lost")
        assertTrue(html.contains("<pre><code>"), "code block lost")
        assertTrue(html.contains("“引号”"), "Chinese typography lost")
        assertTrue(html.contains("href=\"../assets/css/main.css\""), "stylesheet not rewritten: $html")
        assertTrue(
            html.contains("data:image/gif;base64,R0lGODlhAQABAAAAACw="),
            "data: URI should be left untouched (inlined)"
        )

        // 资源本地化报告进 warnings，且没有任何失败
        assertTrue(
            doc.warnings.any { it.contains("failure(s)") && it.contains("0 failure") },
            "unexpected warnings: ${doc.warnings}"
        )
        assertTrue(
            doc.warnings.any { it.contains("inlined 1 data: URI") },
            "data: URI not counted as inlined: ${doc.warnings}"
        )
        // manifest 与磁盘一致（registerSource 扫描了真实 assets/）
        val problems = library.verify()
        assertTrue(problems.isEmpty(), "verify() problems:\n" + problems.joinToString("\n"))
    }

    // ══════════════════════════════════════════════════════════════════
    //  2. CSS url() + @import 递归
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun cssImportsAndUrlReferencesAreDownloadedRecursively() {
        site.route("/page2.html", """
            <html><head><link rel="stylesheet" href="/css/site.css"></head>
            <body><p>css test</p></body></html>
        """.trimIndent())
        site.route("/css/site.css", """
            @import "sub/theme.css";
            @import url("/css/extra.css") screen;
            @import "cycle-a.css";
            body{background:url("../img/bg.png") no-repeat;}
        """.trimIndent(), "text/css")
        site.route("/css/extra.css", "p{color:#333}", "text/css")
        site.route("/css/cycle-a.css", "@import 'cycle-b.css'; .a{color:red}", "text/css")
        site.route("/css/cycle-b.css", "@import 'cycle-a.css'; .b{color:blue}", "text/css")
        site.route("/css/sub/theme.css", """
            @font-face{font-family:F;src:url("../../fonts/f.woff2") format("woff2");}
            .x{background:url('../img/theme.png');}
        """.trimIndent(), "text/css")
        site.routeBytes("/img/bg.png", png(), "image/png")
        site.routeBytes("/css/img/theme.png", png(), "image/png")
        site.routeBytes("/fonts/f.woff2", intBytes(1, 2, 3, 4), "font/woff2")

        val doc = importer.importHtml("${site.baseUrl}/page2.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val dir = sourceDir(doc)
        for (rel in listOf(
            "assets/css/site.css",
            "assets/css/extra.css",
            "assets/css/sub/theme.css",
            "assets/css/cycle-a.css",
            "assets/css/cycle-b.css",
            "assets/img/bg.png",
            "assets/css/img/theme.png",
            "assets/fonts/f.woff2"
        )) {
            assertTrue(File(dir, rel).isFile, "missing recursively localized asset: $rel")
        }
        val siteCss = File(dir, "assets/css/site.css").readText(Charsets.UTF_8)
        assertFalse(siteCss.contains("http://", true), "site.css still has external URL:\n$siteCss")
        assertTrue(siteCss.contains("sub/theme.css"), "relative @import not rewritten:\n$siteCss")
        assertTrue(siteCss.contains("extra.css"), "@import url(...) not rewritten:\n$siteCss")
        val themeCss = File(dir, "assets/css/sub/theme.css").readText(Charsets.UTF_8)
        assertFalse(themeCss.contains("http://", true), "theme.css still has external URL:\n$themeCss")
        assertTrue(themeCss.contains("../../fonts/f.woff2"), "font url not relative to CSS:\n$themeCss")
        // CSS 环：a → b → a 不得无限递归
        val cycleB = File(dir, "assets/css/cycle-b.css").readText(Charsets.UTF_8)
        assertTrue(cycleB.contains("cycle-a.css"), "cycle import not rewritten:\n$cycleB")
        assertFalse(cycleB.contains("http://", true), "cycle CSS still has external URL")
    }

    // ══════════════════════════════════════════════════════════════════
    //  3. script 删除且从不下载
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun scriptTagsAreRemovedAndNeverDownloaded() {
        site.route("/scripted.html", """
            <html><head>
            <script src="/js/app.js"></script>
            </head><body>
            <p>正文</p>
            <script>alert('inline')</script>
            </body></html>
        """.trimIndent())
        site.route("/js/app.js", "alert('external')", "text/javascript")

        val doc = importer.importHtml("${site.baseUrl}/scripted.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val html = File(sourceDir(doc), "pages/index.html").readText(Charsets.UTF_8)
        assertFalse(html.contains("<script", ignoreCase = true), "script tag survived:\n$html")
        assertFalse(html.contains("alert('inline')"), "inline script body survived")
        assertFalse(
            site.requests.any { it == "/js/app.js" },
            "external script was fetched (security violation): ${site.requests}"
        )
        assertTrue(
            doc.warnings.any { it.contains("removed <script src=") },
            "script removal not recorded: ${doc.warnings}"
        )
    }

    // ══════════════════════════════════════════════════════════════════
    //  4. ../ 相对路径解析
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun parentRelativePathsResolveAgainstDocumentUrl() {
        site.route("/docs/deep/page.html", """
            <html><body>
            <img src="../img/pic.png" alt="parent">
            <img src="./local.png" alt="sibling">
            </body></html>
        """.trimIndent())
        site.routeBytes("/docs/img/pic.png", png(), "image/png")
        site.routeBytes("/docs/deep/local.png", png(), "image/png")

        val doc = importer.importHtml("${site.baseUrl}/docs/deep/page.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val dir = sourceDir(doc)
        assertTrue(File(dir, "assets/docs/img/pic.png").isFile, "../ resolved to wrong path")
        assertTrue(File(dir, "assets/docs/deep/local.png").isFile, "./ resolved to wrong path")
        val html = File(dir, "pages/index.html").readText(Charsets.UTF_8)
        assertTrue(html.contains("../assets/docs/img/pic.png"), "rewritten ../ path wrong:\n$html")
        assertNoExternalResourceRefs(html, "pages/index.html")
    }

    // ══════════════════════════════════════════════════════════════════
    //  5. 路径穿越拒绝
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun pathTraversalIsRejected() {
        site.route("/dir/page.html", """
            <html><body>
            <img src="../../etc/passwd" alt="evil">
            <img src="%2e%2e/%2e%2e/etc/encoded" alt="evil2">
            <img src="/img/ok.png" alt="ok">
            </body></html>
        """.trimIndent())
        site.routeBytes("/img/ok.png", png(), "image/png")

        val doc = importer.importHtml("${site.baseUrl}/dir/page.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val dir = sourceDir(doc)

        assertTrue(
            doc.warnings.any { it.contains("rejected reference") && it.contains("passwd") },
            "traversal not recorded: ${doc.warnings}"
        )
        assertFalse(
            site.requests.any { it.contains("etc/passwd") || it.contains("etc/encoded") },
            "traversal reference was fetched: ${site.requests}"
        )
        val escaped = dir.walkTopDown().filter { it.isFile && it.name == "passwd" }.toList()
        assertTrue(escaped.isEmpty(), "traversal wrote outside assets/: $escaped")
        assertTrue(File(dir, "assets/img/ok.png").isFile, "legit asset after traversal not localized")
    }

    // ══════════════════════════════════════════════════════════════════
    //  6. GBK / GB18030 解码
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun gbkPagesAreDecodedAndReencodedAsUtf8() {
        val gbk = Charset.forName("GBK")
        // A) 编码来自 HTTP Content-Type
        val pageA = "<html><head><title>中文标题：测试</title></head><body><p>这是中文正文。</p></body></html>"
        site.routeBytes("/gbk-header.html", pageA.toByteArray(gbk), "text/html; charset=gbk")
        // B) 编码来自 <meta charset>（HTTP 头不带 charset）
        val pageB = "<html><head><meta charset=\"gbk\"><title>元声明标题</title></head>" +
            "<body><p>元声明正文</p></body></html>"
        site.routeBytes("/gbk-meta.html", pageB.toByteArray(gbk), "text/html")

        val docA = importer.importHtml("${site.baseUrl}/gbk-header.html", 0)
        assertNotNull(docA, "import A returned null: ${importer.lastError}")
        val htmlA = File(sourceDir(docA), "pages/index.html").readText(Charsets.UTF_8)
        assertTrue(htmlA.contains("中文标题：测试"), "header charset not decoded:\n$htmlA")
        assertTrue(htmlA.contains("这是中文正文。"), "body not decoded from GBK")
        assertFalse(htmlA.contains("charset=\"gbk\"", ignoreCase = true), "stale GBK meta kept")

        val docB = importer.importHtml("${site.baseUrl}/gbk-meta.html", 0)
        assertNotNull(docB, "import B returned null: ${importer.lastError}")
        val htmlB = File(sourceDir(docB), "pages/index.html").readText(Charsets.UTF_8)
        assertTrue(htmlB.contains("元声明标题"), "<meta charset> not decoded:\n$htmlB")
        assertTrue(htmlB.contains("元声明正文"), "<meta charset> body not decoded")
    }

    // ══════════════════════════════════════════════════════════════════
    //  7. sanitize：两份页面 + 原文件 SHA 不变
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun sanitizeWritesCleanCopyAndNeverOverwritesOriginal() {
        val page = """
            <html><head><title>净化测试</title><link rel="stylesheet" href="/s.css"></head>
            <body>
              <nav>NAVLINK-导航</nav>
              <div class="advert">BUY-NOW 广告</div>
              <article><h1>正文标题</h1><p>正文内容保留。</p></article>
              <footer>FOOTER-页脚</footer>
            </body></html>
        """.trimIndent()
        site.route("/sanitize.html", page)
        site.route("/s.css", "article{color:#222}", "text/css")

        val sourceBytes = site.body("/sanitize.html")
        val doc = importer.importHtml("${site.baseUrl}/sanitize.html", 0, sanitize = true)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val dir = sourceDir(doc)

        val original = File(dir, "original.html")
        val index = File(dir, "pages/index.html")
        val clean = File(dir, "pages/index.clean.html")
        assertTrue(original.isFile, "original.html missing")
        assertTrue(index.isFile, "index.html missing")
        assertTrue(clean.isFile, "index.clean.html missing (sanitize=true)")

        // 原始文件逐字节不变
        assertEquals(sha256(sourceBytes), sha256(original.readBytes()), "original.html was overwritten")

        val indexHtml = index.readText(Charsets.UTF_8)
        val cleanHtml = clean.readText(Charsets.UTF_8)
        assertTrue(indexHtml.contains("NAVLINK-导航"), "original layout must keep nav")
        assertTrue(indexHtml.contains("BUY-NOW 广告"), "original layout must keep ad")
        assertFalse(cleanHtml.contains("NAVLINK-导航"), "clean copy still has nav")
        assertFalse(cleanHtml.contains("BUY-NOW 广告"), "clean copy still has ad")
        assertFalse(cleanHtml.contains("FOOTER-页脚"), "clean copy still has footer")
        assertTrue(cleanHtml.contains("正文内容保留。"), "clean copy lost article body")
        assertTrue(cleanHtml.contains("<link"), "clean copy lost localized stylesheet")
    }

    // ══════════════════════════════════════════════════════════════════
    //  8. 404 资源：记录失败，不崩，其它资源照常
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun missing404IsRecordedAndOtherAssetsStillLocalize() {
        site.route("/mixed.html", """
            <html><body>
            <img src="/img/ok.png" alt="ok">
            <img src="/img/missing.png" alt="404">
            <link rel="stylesheet" href="/css/ok.css">
            </body></html>
        """.trimIndent())
        site.routeBytes("/img/ok.png", png(), "image/png")
        site.route("/css/ok.css", "p{color:red}", "text/css")
        // /img/missing.png 故意不注册 → 服务器返回 404

        val doc = importer.importHtml("${site.baseUrl}/mixed.html", 0)
        assertNotNull(doc, "import crashed on 404 asset: ${importer.lastError}")
        val dir = sourceDir(doc)
        assertTrue(File(dir, "pages/index.html").isFile, "page not written after 404")
        assertTrue(File(dir, "assets/img/ok.png").isFile, "good image lost")
        assertTrue(File(dir, "assets/css/ok.css").isFile, "good css lost")
        assertFalse(File(dir, "assets/img/missing.png").exists(), "404 asset should not exist")

        assertTrue(
            doc.warnings.any { it.contains("missing.png") && it.contains("failed to fetch") },
            "404 not recorded in warnings: ${doc.warnings}"
        )
        val html = File(dir, "pages/index.html").readText(Charsets.UTF_8)
        assertFalse(html.contains("/img/missing.png"), "failed src should be removed")

        // manifest 仍自洽
        assertTrue(library.verify().isEmpty(), library.verify().joinToString("\n"))
    }

    // ══════════════════════════════════════════════════════════════════
    //  9. 离线：停掉服务器后所有本地引用都能从磁盘读到
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun offlineRenderingResolvesEveryReferenceFromDisk() {
        site.route("/offline.html", """
            <html><head>
            <link rel="stylesheet" href="/css/off.css">
            <style>.hero{background:url('/img/hero.png')}</style>
            </head><body>
            <img src="/img/a.png" srcset="/img/a.png 1x, /img/b.png 2x">
            <svg><use href="/img/sprite.svg#icon"></use></svg>
            </body></html>
        """.trimIndent())
        site.route("/css/off.css", "@font-face{src:url('/fonts/o.woff2')} .c{background:url('../img/css.png')}", "text/css")
        site.routeBytes("/img/a.png", png(), "image/png")
        site.routeBytes("/img/b.png", png(), "image/png")
        site.routeBytes("/img/hero.png", png(), "image/png")
        site.routeBytes("/img/css.png", png(), "image/png")
        site.routeBytes("/img/sprite.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\"><symbol id=\"icon\"/></svg>".toByteArray(), "image/svg+xml")
        site.routeBytes("/fonts/o.woff2", intBytes(9, 9, 9), "font/woff2")

        val doc = importer.importHtml("${site.baseUrl}/offline.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")
        val dir = sourceDir(doc)
        val pagesDir = File(dir, "pages")

        // 断开服务器（之后任何网络引用都会失败）
        site.stop()

        val html = File(pagesDir, "index.html").readText(Charsets.UTF_8)
        assertNoExternalResourceRefs(html, "pages/index.html")
        assertRefsResolve(html, pagesDir, "pages/index.html")

        // 每个 CSS 文件里的 url()/@import 也都要能落到磁盘
        dir.walkTopDown().filter { it.isFile && it.extension.equals("css", true) }.forEach { css ->
            assertNoExternalResourceRefs(css.readText(Charsets.UTF_8), css.name)
            assertRefsResolve(css.readText(Charsets.UTF_8), css.parentFile!!, css.name)
        }
    }

    // ══════════════════════════════════════════════════════════════════
    //  10. previewAssets：只统计，不写盘
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun previewAssetsCountsWithoutWritingAnything() {
        site.route("/preview.html", """
            <html><head><link rel="stylesheet" href="/p.css"></head>
            <body><img src="/img/p.png"><p style="background:url('/img/q.png')">x</p></body></html>
        """.trimIndent())
        site.route("/p.css", "p{color:red}", "text/css")
        site.routeBytes("/img/p.png", png(), "image/png")
        site.routeBytes("/img/q.png", png(), "image/png")

        val report = importer.previewAssets("${site.baseUrl}/preview.html")
        assertTrue(report.ok, "preview failed: ${report.messages}")
        assertEquals(0, report.localized, "preview must not download assets")
        assertTrue(report.messages.any { it.contains("preview only") }, "preview message missing")
        assertTrue(report.messages.any { it.contains("external resource") }, "no resource count in preview")
        assertFalse(File(root, "sources").exists(), "preview wrote to disk")
    }

    // ══════════════════════════════════════════════════════════════════
    //  11. SourceLibrary 集成（manifest 持久化）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun registrationPersistsManifestSoSourceLookupSeesRenderedPage() {
        site.route("/persist.html", """
            <html><head><title>持久化测试</title><link rel="stylesheet" href="/d.css"></head>
            <body><p>持久化正文</p><img src="/img/d.png"></body></html>
        """.trimIndent())
        site.route("/d.css", "p{color:blue}", "text/css")
        site.routeBytes("/img/d.png", png(), "image/png")

        val doc = importer.importHtml("${site.baseUrl}/persist.html", 0)
        assertNotNull(doc, "import returned null: ${importer.lastError}")

        val reloaded = library.source(doc.sourceId)
        assertNotNull(reloaded, "source(id) returned null after import")
        assertEquals("pages/index.html", reloaded.chapters.single().renderPath)
        assertEquals("持久化测试", reloaded.title)
        assertTrue(reloaded.assetCount >= 2, "manifest assetCount not refreshed: ${reloaded.assetCount}")
        assertTrue(reloaded.assetBytes > 0, "manifest assetBytes not refreshed")
        assertTrue(library.verify().isEmpty(), library.verify().joinToString("\n"))

        val listed = library.sources().map { it.sourceId }
        assertTrue(doc.sourceId in listed, "imported source not listed: $listed")
    }

    // ══════════════════════════════════════════════════════════════════
    //  12. 本地文件导入（urlOrPath 的另一半）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun localFileImportLocalizesSiblingAssets() {
        val pageDir = Files.createTempDirectory("sm-local-page-").toFile()
        try {
            File(pageDir, "img").mkdirs()
            File(pageDir, "css").mkdirs()
            val pageFile = File(pageDir, "page.html")
            pageFile.writeText(
                """
                <html><head><link rel="stylesheet" href="css/local.css"></head>
                <body><img src="img/local.png" alt="local"></body></html>
                """.trimIndent(),
                Charsets.UTF_8
            )
            File(pageDir, "css/local.css").writeText(
                "body{background:url('../img/local.png')}",
                Charsets.UTF_8
            )
            File(pageDir, "img/local.png").writeBytes(png())

            val doc = importer.importHtml(pageFile.absolutePath, 0)
            assertNotNull(doc, "local import returned null: ${importer.lastError}")
            val dir = sourceDir(doc)
            assertTrue(File(dir, "assets/css/local.css").isFile, "local CSS not localized")
            assertTrue(File(dir, "assets/img/local.png").isFile, "local image not localized")
            assertEquals(
                sha256(pageFile.readBytes()),
                sha256(File(dir, "original.html").readBytes()),
                "local original was modified"
            )
            val html = File(dir, "pages/index.html").readText(Charsets.UTF_8)
            assertNoExternalResourceRefs(html, "pages/index.html (local)")
            assertRefsResolve(html, File(dir, "pages"), "pages/index.html (local)")
        } finally {
            pageDir.deleteRecursively()
        }
    }
}

// ══════════════════════════════════════════════════════════════════════
//  测试服务器（只绑 127.0.0.1，端口 0）
// ══════════════════════════════════════════════════════════════════════

private data class TestResponse(val body: ByteArray, val contentType: String)

private class TestSite {
    private val server: HttpServer = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    private val routes = LinkedHashMap<String, TestResponse>()
    val requests = CopyOnWriteArrayList<String>()
    private var stopped = false

    val baseUrl: String get() = "http://127.0.0.1:${server.address.port}"

    init {
        server.executor = Executors.newFixedThreadPool(4)
        server.createContext("/") { exchange ->
            try {
                val path = exchange.requestURI.path
                requests += path
                val r = routes[path]
                if (r == null) {
                    val body = "404 not found: $path".toByteArray(Charsets.UTF_8)
                    exchange.responseHeaders.set("Content-Type", "text/plain; charset=utf-8")
                    exchange.sendResponseHeaders(404, body.size.toLong())
                    exchange.responseBody.use { it.write(body) }
                } else {
                    exchange.responseHeaders.set("Content-Type", r.contentType)
                    exchange.sendResponseHeaders(200, r.body.size.toLong())
                    exchange.responseBody.use { it.write(r.body) }
                }
            } catch (_: Exception) {
                // 客户端提前断开等；测试进程不因服务器线程异常而挂
            } finally {
                runCatching { exchange.close() }
            }
        }
        server.start()
    }

    fun route(path: String, body: String, contentType: String = "text/html; charset=utf-8") {
        routes[path] = TestResponse(body.toByteArray(Charsets.UTF_8), contentType)
    }

    fun routeBytes(path: String, body: ByteArray, contentType: String) {
        routes[path] = TestResponse(body, contentType)
    }

    fun body(path: String): ByteArray =
        routes[path]?.body ?: error("test route not registered: $path")

    fun stop() {
        if (stopped) return
        stopped = true
        runCatching { server.stop(0) }
    }
}

// ══════════════════════════════════════════════════════════════════════
//  断言小工具
// ══════════════════════════════════════════════════════════════════════

private fun sourceDir(doc: SourceDocument): File =
    File(doc.originalPath).parentFile ?: error("no parent dir for ${doc.originalPath}")

private fun sha256(bytes: ByteArray): String {
    val md = MessageDigest.getInstance("SHA-256")
    return md.digest(bytes).joinToString("") { String.format("%02x", it.toInt() and 0xFF) }
}

private fun png(): ByteArray = intBytes(
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
    0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54,
    0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01,
    0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
    0xAE, 0x42, 0x60, 0x82
)

private fun intBytes(vararg values: Int): ByteArray = values.map { it.toByte() }.toByteArray()

/** HTML / CSS 里能被浏览器**自动加载**的引用（不含 `<a href>` 也可以——这里全收）。 */
private fun resourceRefs(html: String): List<String> {
    val refs = ArrayList<String>()
    Regex("""(?is)\b(?:src|href|poster|background)\s*=\s*["']([^"']+)["']""").findAll(html)
        .forEach { refs += it.groupValues[1] }
    Regex("""(?is)\bsrcset\s*=\s*["']([^"']+)["']""").findAll(html).forEach { m ->
        m.groupValues[1].split(',').map { it.trim() }.filter { it.isNotEmpty() }.forEach { part ->
            refs += part.split(Regex("\\s+"))[0]
        }
    }
    Regex("""(?is)url\(\s*(?:"([^"]*)"|'([^']*)'|([^)'"]*?))\s*\)""").findAll(html).forEach { m ->
        refs += m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
    }
    return refs
}

private fun assertNoExternalResourceRefs(html: String, where: String) {
    val bad = resourceRefs(html).filter {
        it.startsWith("http://", ignoreCase = true) || it.startsWith("https://", ignoreCase = true)
    }
    assertTrue(bad.isEmpty(), "$where still contains external references: $bad")
}

private fun assertRefsResolve(html: String, baseDir: File, where: String) {
    for (raw in resourceRefs(html)) {
        val ref = raw.trim()
        if (ref.isEmpty()) continue
        val lower = ref.lowercase()
        if (ref.startsWith("#") || lower.startsWith("data:") || lower.startsWith("javascript:") ||
            lower.startsWith("mailto:") || lower.startsWith("tel:")
        ) {
            continue
        }
        assertFalse(
            lower.startsWith("http://") || lower.startsWith("https://"),
            "$where: external reference survived offline import: $ref"
        )
        val path = ref.substringBefore('#').substringBefore('?')
        if (path.isEmpty()) continue
        val f = File(baseDir, path.replace('/', File.separatorChar))
        assertTrue(f.isFile, "$where: reference \"$ref\" does not resolve to a file (${f.absolutePath})")
    }
}

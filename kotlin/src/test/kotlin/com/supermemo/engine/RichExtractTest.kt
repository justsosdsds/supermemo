package com.supermemo.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 富文本摘录回归。
 *
 * 用户明确要求「摘录内容保留图片、公式、表格、链接和必要样式」。
 * `plan()` 切的是 stripTags 之后的纯文本，会把标签全丢掉；
 * `planRich()` 切 HTML，保留标签。
 */
class RichExtractTest {

    // ── 基本：标签保留 ────────────────────────────────────────

    @Test
    fun imageIsPreserved() {
        val body = "<p>前文<img src=\"pic.png\" alt=\"图\"/>后文</p>"
        // 可见文本 = 前文 + 后文 = 4 个字符
        val plan = Extractor.planRich(body, 0, 4)
        assertNotNull(plan, "应当能算出富文本切片")
        assertTrue(plan.html.contains("<img"), "图片标签必须保留，实际=${plan.html}")
        assertTrue(plan.html.contains("pic.png"), "src 必须保留")
    }

    @Test
    fun mathIsPreserved() {
        val body = "<p>公式 <math><mfrac><mi>a</mi><mi>b</mi></mfrac></math> 结束</p>"
        val total = Extractor.visibleLength(body)
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("<math"), "MathML 必须保留，实际=${plan.html}")
        assertTrue(plan.html.contains("mfrac"), "公式结构必须保留")
    }

    @Test
    fun tableIsPreserved() {
        val body = "<table><tr><td>甲</td><td>乙</td></tr></table>"
        val total = Extractor.visibleLength(body)      // 2
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("<table"), "表格必须保留，实际=${plan.html}")
        assertTrue(plan.html.contains("<td"), "单元格必须保留")
    }

    @Test
    fun linkIsPreserved() {
        val body = "<p>见 <a href=\"ch2.xhtml#sec\">第二章</a> 说明</p>"
        val total = Extractor.visibleLength(body)
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("<a "), "链接必须保留，实际=${plan.html}")
        assertTrue(plan.html.contains("href="), "href 必须保留")
    }

    @Test
    fun inlineStyleIsPreserved() {
        val body = "<p>普通 <span style=\"color:red\">红字</span> 结束</p>"
        val total = Extractor.visibleLength(body)
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("style="), "内联样式必须保留，实际=${plan.html}")
    }

    // ── 纯文本正文：行为与以前一致 ─────────────────────────────

    @Test
    fun plainTextBodyStaysPlain() {
        val body = "AAA first paragraph\nBBB second paragraph\nCCC third paragraph"
        val plan = Extractor.planRich(body, 0, 62)
        assertNotNull(plan)
        assertTrue(!plan.html.contains("<"), "纯文本正文不该凭空出现标签，实际=${plan.html}")
        assertTrue(plan.html.contains("AAA first paragraph"))
    }

    // ── 标签平衡 ──────────────────────────────────────────────

    @Test
    fun unbalancedTagsAreClosed() {
        // 选区落在 <b> 内部 → 切片里有 <b> 没有 </b>
        val body = "<p>前<b>加粗文字</b>后</p>"
        // 可见文本 = 前(1) 加粗文字(4) 后(1) = 6
        val plan = Extractor.planRich(body, 1, 6)
        assertNotNull(plan)
        val open = Regex("<b[ >]").findAll(plan.html).count()
        val close = Regex("</b>").findAll(plan.html).count()
        assertEquals(open, close, "开闭标签必须配平，实际=${plan.html}")
    }

    @Test
    fun nestedTagsAreBalanced() {
        val body = "<div><p>甲<b>乙<i>丙</i>丁</b>戊</p></div>"
        val total = Extractor.visibleLength(body)     // 5
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        for (tag in listOf("div", "p", "b", "i")) {
            val open = Regex("<$tag[ >]").findAll(plan.html).count()
            val close = Regex("</$tag>").findAll(plan.html).count()
            assertEquals(open, close, "<$tag> 必须配平，实际=${plan.html}")
        }
    }

    // ── 边界 ─────────────────────────────────────────────────

    @Test
    fun emptySelectionReturnsNull() {
        assertNull(Extractor.planRich("<p>abc</p>", 1, 1))
        assertNull(Extractor.planRich("", 0, 5))
    }

    @Test
    fun outOfRangeClamps() {
        val plan = Extractor.planRich("<p>abc</p>", -5, 999)
        assertNotNull(plan, "越界应当被夹紧而不是失败")
        assertEquals(0, plan.startChar)
        assertEquals(3, plan.endChar)
    }

    // ── 偏移映射 ──────────────────────────────────────────────

    @Test
    fun htmlIndexSkipsTags() {
        val html = "<p>ab</p><p>cd</p>"
        assertEquals(0, Extractor.htmlIndexOfChar(html, 0))
        // 第 1 个可见字符是 'a'（下标 3）
        // 第 1 个可见字符是 'b'（下标 4）；第 3 个是 'd'（下标 13）
        assertEquals(4, Extractor.htmlIndexOfChar(html, 1))
        assertEquals(13, Extractor.htmlIndexOfChar(html, 3))
    }

    @Test
    fun entityCountsAsItsLiteralLength() {
        val html = "<p>a&amp;b</p>"
        // stripTags 不解码实体 → `a&amp;b` = 1 + 5 + 1 = 7 个字符
        // （这是跨模块既定口径，htmlIndexOfChar 必须与之一致，否则偏移错位）
        assertEquals(7, Extractor.visibleLength(html))
        val plan = Extractor.planRich(html, 0, 7)
        assertNotNull(plan)
        assertTrue(plan.html.contains("&amp;"), "实体必须原样保留，实际=${plan.html}")
    }

    // ── 与纯文本口径对照 ──────────────────────────────────────

    // ── 定位精度：emoji / 跨段落 / 实体 ─────────────────────────

    /**
     * emoji 是**代理对**（UTF-16 占 2 个单元），但浏览器与 Kotlin 都按**码点**计数。
     * 偏移映射若按 UTF-16 单元推进，含 emoji 的正文会整体错位。
     */
    @Test
    fun emojiCountsAsOneCodepoint() {
        val html = "<p>a😀b</p>"
        // 可见 = a + 😀 + b = 3 个码点
        assertEquals(3, Extractor.visibleLength(html))
        // 第 1 个码点（😀）在 HTML 里的起始下标 = 4（跳过 `<p>` 与 'a'）
        assertEquals(4, Extractor.htmlIndexOfChar(html, 1))
        // 第 2 个码点（b）的起始下标 = 6（😀 占两个 UTF-16 单元）
        assertEquals(6, Extractor.htmlIndexOfChar(html, 2))
    }

    @Test
    fun emojiSliceKeepsEmojiIntact() {
        val html = "<p>前缀😀后缀</p>"
        val total = Extractor.visibleLength(html)      // 2 + 1 + 2 = 5
        assertEquals(5, total)
        val plan = Extractor.planRich(html, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("😀"), "emoji 必须完整保留，不能被截半，实际=${plan.html}")
    }

    @Test
    fun sliceCharsIsCodepointAware() {
        val s = "a😀b"
        assertEquals("😀", Extractor.sliceChars(s, 1, 2))
        assertEquals("b", Extractor.sliceChars(s, 2, 3))
        assertEquals("a😀", Extractor.sliceChars(s, 0, 2))
    }

    /** 跨段落选区：包含多个块级元素时都要保留。 */
    @Test
    fun crossParagraphSelection() {
        val body = "<p>第一段</p><p>第二段</p><p>第三段</p>"
        val total = Extractor.visibleLength(body)      // 9
        assertEquals(9, total)
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("第一段"), "实际=${plan.html}")
        assertTrue(plan.html.contains("第二段"), "跨段落必须保留中间段，实际=${plan.html}")
        assertTrue(plan.html.contains("第三段"), "实际=${plan.html}")
        // 三个 <p> 必须配平
        assertEquals(3, Regex("<p[ >]").findAll(plan.html).count())
        assertEquals(3, Regex("</p>").findAll(plan.html).count())
    }

    /** 跨段落但只选中间一段的一部分。 */
    @Test
    fun partialCrossParagraph() {
        val body = "<p>AA</p><p>BB</p>"
        // 可见 = A A B B = 4
        val plan = Extractor.planRich(body, 1, 3)
        assertNotNull(plan)
        assertTrue(plan.html.contains("A"), "开头那个 A 应在切片里，实际=${plan.html}")
        assertTrue(plan.html.contains("B"), "结尾那个 B 应在切片里，实际=${plan.html}")
        assertTrue(!plan.html.contains("<p>AA</p>"), "不该把整段都拿进来，实际=${plan.html}")
    }

    /** HTML 实体：`&nbsp;` / `&#x4E2D;` 等按字面长度计（与 stripTags 一致）。 */
    @Test
    fun entitiesKeepLiteralLength() {
        val html = "<p>x&nbsp;y&#x4E2D;z</p>"
        val total = Extractor.visibleLength(html)
        // x(1) + &nbsp;(6) + y(1) + &#x4E2D;(8) + z(1) = 17
        assertEquals(17, total)
        val plan = Extractor.planRich(html, 0, total)
        assertNotNull(plan)
        assertTrue(plan.html.contains("&nbsp;"), "实体必须原样保留，实际=${plan.html}")
        assertTrue(plan.html.contains("&#x4E2D;"), "十六进制实体必须原样保留，实际=${plan.html}")
    }

    /** 复杂嵌套：表格里套列表再套强调。 */
    @Test
    fun deeplyNestedStructureBalanced() {
        val body = "<table><tr><td><ul><li><b>深</b></li></ul></td></tr></table>"
        val total = Extractor.visibleLength(body)      // 1
        val plan = Extractor.planRich(body, 0, total)
        assertNotNull(plan)
        for (tag in listOf("table", "tr", "td", "ul", "li", "b")) {
            val open = Regex("<$tag[ >]").findAll(plan.html).count()
            val close = Regex("</$tag>").findAll(plan.html).count()
            assertEquals(open, close, "<$tag> 必须配平，实际=${plan.html}")
        }
    }
}

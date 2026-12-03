package com.supermemo.reader

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * HtmlText 单测 —— 保证 D 模块（阅读器）与 B 模块（Extractor）共用的纯文本偏移定义可回归。
 *
 * 偏移约定：UTF-16 char index，0-based，[start, end)，相对 [stripTags] 的输出。
 */
class HtmlTextStripTest {

    @Test
    fun basicParagraph() {
        assertEquals("你好 世界", stripTags("<p>你好 <b>世界</b></p>"))
        assertEquals("你好 世界！", stripTags("<p>你好 <b>世界</b>！</p>"))
    }

    @Test
    fun emptyAndWhitespaceOnly() {
        assertEquals("", stripTags(""))
        assertEquals("", stripTags("   \n\t  "))
        assertEquals("", stripTags("<html><body></body></html>"))
    }

    @Test
    fun blocksBecomeSingleNewline() {
        assertEquals("第一段\n第二段", stripTags("<div>第一段</div><div>第二段</div>"))
        assertEquals("a\nb", stripTags("<p>a</p>\n\n  <p>b</p>"))
        assertEquals("a\nb", stripTags("<p>a<br>b</p>"))
        assertEquals("a\nb", stripTags("<p>a<br/></p><p>b</p>"))
    }

    @Test
    fun headingAndQuote() {
        assertEquals("标题\n正文", stripTags("<h2>标题</h2><p>正文</p>"))
        assertEquals("引用\n正文", stripTags("<blockquote>引用</blockquote><p>正文</p>"))
    }

    @Test
    fun tablesAndLists() {
        assertEquals(
            "A\nB\nC",
            stripTags("<table><tr><td>A</td><td>B</td></tr><tr><td>C</td></tr></table>")
        )
        assertEquals("一\n二", stripTags("<ul><li>一</li><li>二</li></ul>"))
    }

    @Test
    fun entitiesAreDecoded() {
        assertEquals(
            "a & b < c > d \" e 中 文 f",
            stripTags("<p>a &amp; b &lt; c &gt; d &quot; e &#20013; &#x6587; &nbsp;f</p>")
        )
        // 无法识别的实体原样保留
        assertEquals("&unknown;", stripTags("&unknown;"))
        // 未以分号结束的 & 按普通字符
        assertEquals("a & b", stripTags("a & b"))
    }

    @Test
    fun scriptStyleHeadSkipped() {
        assertEquals(
            "正文",
            stripTags(
                "<head><title>t</title></head>" +
                    "<style>p{color:red}</style>" +
                    "<p>正文</p>" +
                    "<script>alert(1)</script>"
            )
        )
    }

    @Test
    fun prePreservesWhitespaceAndNormalizesCrlf() {
        assertEquals("a\n  b", stripTags("<pre>a\n  b</pre>"))
        assertEquals("a\nb", stripTags("<pre>a\r\nb</pre>"))
    }

    @Test
    fun whitespaceNormalization() {
        assertEquals("a b c", stripTags("<p>  a   b\tc  </p>"))
        assertEquals("a", stripTags("  <p>  a  </p>  "))
        assertEquals("中文 test", stripTags("中文\u00A0test"))
    }

    @Test
    fun malformedHtmlDoesNotCrash() {
        // 未闭合的行内标签
        assertEquals("未闭合 粗", stripTags("<p>未闭合 <b>粗"))
        // 未闭合的尖括号当普通文本
        assertEquals("a<b", stripTags("a<b"))
        // 孤立闭标签
        assertEquals("a", stripTags("a</b></p>"))
        // 属性里带 '>' 的标签
        assertEquals("x", stripTags("<p title=\"a>b\">x</p>"))
    }

    @Test
    fun imgDoesNotEnterPlainText() {
        assertEquals("前后", stripTags("<p>前<img src=\"x.png\" alt=\"图\">后</p>"))
    }

    @Test
    fun bomDropped() {
        assertEquals("a", stripTags("\uFEFF<p>a</p>"))
    }
}

class HtmlStyleTest {

    @Test
    fun boldItalicLinkRanges() {
        val doc = parseHtml(
            "<p><b>粗体</b>与<i>斜体</i> <a href=\"https://example.com/a?x=1&amp;y=2\">链接</a></p>"
        )
        assertEquals("粗体与斜体 链接", doc.text)

        val bold = doc.spans.filter { it.style == HtmlStyle.BOLD }
        assertEquals(listOf(HtmlSpan(0, 2, HtmlStyle.BOLD)), bold)

        val italic = doc.spans.filter { it.style == HtmlStyle.ITALIC }
        assertEquals(listOf(HtmlSpan(3, 5, HtmlStyle.ITALIC)), italic)

        val link = doc.links.single()
        assertEquals(6, link.start)
        assertEquals(8, link.end)
        // 属性里的实体也要解码
        assertEquals("https://example.com/a?x=1&y=2", link.href)
        assertEquals("链接", doc.text.substring(link.start, link.end))
    }

    @Test
    fun headingSpanCarriesLevel() {
        val doc = parseHtml("<h2>标题</h2><p>正文</p>")
        val heading = doc.spans.single { it.style == HtmlStyle.HEADING }
        assertEquals(2, heading.level)
        assertEquals(0, heading.start)
        assertEquals(2, heading.end)
    }

    @Test
    fun nestedInlineSpans() {
        val doc = parseHtml("<b>a<i>b</i>c</b>")
        assertEquals("abc", doc.text)
        assertEquals(listOf(HtmlSpan(0, 3, HtmlStyle.BOLD)), doc.spans.filter { it.style == HtmlStyle.BOLD })
        assertEquals(listOf(HtmlSpan(1, 2, HtmlStyle.ITALIC)), doc.spans.filter { it.style == HtmlStyle.ITALIC })
    }

    @Test
    fun emptyLinkProducesNoLinkRange() {
        val doc = parseHtml("<p>a<a href=\"\">b</a></p>")
        assertEquals("ab", doc.text)
        assertTrue(doc.links.isEmpty())
    }
}

class HtmlOffsetTest {

    @Test
    fun charOffsetToHtmlIndexWithEmoji() {
        val html = "<p>甲😀乙</p>"
        val text = stripTags(html)
        assertEquals("甲😀乙", text)
        // UTF-16：emoji 占 2 个 char
        assertEquals(4, text.length)

        assertEquals(3, charOffsetToHtmlIndex(html, 0))   // '甲'
        assertEquals(4, charOffsetToHtmlIndex(html, 1))   // emoji high surrogate
        assertEquals(5, charOffsetToHtmlIndex(html, 2))   // emoji low surrogate
        assertEquals(6, charOffsetToHtmlIndex(html, 3))   // '乙'
        assertEquals(html.length, charOffsetToHtmlIndex(html, 4))
        assertEquals(0, charOffsetToHtmlIndex(html, -1))
    }

    @Test
    fun htmlIndexToCharOffset() {
        val html = "<p>甲😀乙</p>"
        assertEquals(0, htmlIndexToCharOffset(html, 0))
        assertEquals(0, htmlIndexToCharOffset(html, 1))   // 标签内部 → 第一个内容字符
        assertEquals(0, htmlIndexToCharOffset(html, 3))
        assertEquals(3, htmlIndexToCharOffset(html, 6))   // '乙'
        assertEquals(4, htmlIndexToCharOffset(html, 7))   // 文末 '</p>'
        assertEquals(4, htmlIndexToCharOffset(html, html.length))
    }

    @Test
    fun textSliceMatchesSourceSlice() {
        val html = "<p>甲乙丙丁</p>"
        val text = stripTags(html)
        assertEquals("甲乙丙丁", text)
        assertEquals("乙丙", text.substring(1, 3))

        val sourceStart = charOffsetToHtmlIndex(html, 1)
        val sourceEnd = charOffsetToHtmlIndex(html, 3)
        assertEquals("乙丙", html.substring(sourceStart, sourceEnd))
    }

    @Test
    fun entityCharMapsToEntityStart() {
        val html = "a&amp;b"
        val text = stripTags(html)
        assertEquals("a&b", text)

        val ampIndex = charOffsetToHtmlIndex(html, 1)
        assertEquals('&', html[ampIndex])
        assertEquals(6, charOffsetToHtmlIndex(html, 2))   // 'b'
        assertEquals(1, htmlIndexToCharOffset(html, 1))
    }

    @Test
    fun renderedSliceNormalizesAndClamps() {
        val html = "<p>abcd</p>"
        val doc = parseHtml(html)
        assertEquals("bc", doc.slice(3, 1))                    // 反向区间交换
        assertEquals("bc", doc.slice(1, 3))
        assertNull(doc.slice(2, 2))                            // 空区间 → null
        assertNull(doc.slice(-5, -1))                          // 夹到空区间 → null
        assertEquals("abcd", doc.slice(-5, 99))                // 越界夹取
    }

    @Test
    fun offsetsAreMonotonicAndExactForContentChars() {
        val html = "<h1>标题</h1><p>正文 <b>重点</b> &amp; 尾</p>"
        val doc = parseHtml(html)
        assertTrue(doc.text.isNotEmpty())

        var previous = -1
        for (i in doc.text.indices) {
            val index = doc.htmlIndexOfChar(i)
            assertTrue(index >= previous, "html 下标必须单调不减: i=$i index=$index previous=$previous")
            assertTrue(index < html.length)
            previous = index
        }

        // 内容字符（非块边界换行 / 非空白 / 非实体解码）在原文中逐字相同，且能反查回来
        for (i in doc.text.indices) {
            val index = doc.htmlIndexOfChar(i)
            val txt = doc.text[i]
            if (txt == '\n' || txt == ' ' || html[index] == '&') continue
            assertEquals(txt, html[index], "text[$i] 应等于 html[$index]")
            assertEquals(i, doc.charIndexOfHtml(index), "html[$index] 应反查到 text[$i]")
        }
    }
}

class OffsetBridgeTest {

    private fun bridge(html: String) = ExtractionTextBridge(html, parseHtml(html))

    @Test
    fun paragraphSelectionMapsToExtractorOffsets() {
        val html = "<p>AAA first paragraph</p><p>BBB second paragraph</p><p>CCC third paragraph</p>"
        val doc = parseHtml(html)
        assertEquals(
            "AAA first paragraph\nBBB second paragraph\nCCC third paragraph",
            doc.text
        )

        val sel = bridge(html).selection(20, 40)
        assertTrue(sel != null)
        // 渲染文本在段落之间有 '\n'，B 口径没有分隔符，所以协议偏移比渲染偏移小 1
        assertEquals(19, sel!!.startChar)
        assertEquals(39, sel.endChar)
        assertEquals("BBB second paragraph", sel.text)
    }

    @Test
    fun entitySelectionKeepsEncodedForm() {
        val html = "<p>a &amp; b</p>"
        val b = bridge(html)
        assertEquals("a & b", b.renderedText)

        val whole = b.selection(0, 5)
        assertEquals(0, whole!!.startChar)
        assertEquals(9, whole.endChar)
        assertEquals("a &amp; b", whole.text)

        // 只选渲染里的 '&'：协议侧对应实体原文 "&amp;"
        val amp = b.selection(2, 3)
        assertEquals(2, amp!!.startChar)
        assertEquals(7, amp.endChar)
        assertEquals("&amp;", amp.text)
    }

    @Test
    fun nonBmpCharUsesCodePointOffsets() {
        val html = "<p>甲😀乙</p>"
        val b = bridge(html)
        assertEquals("甲😀乙", b.renderedText)
        assertEquals(4, b.renderedText.length) // UTF-16：emoji 占 2

        // 渲染坐标 [1,3) 正好是 emoji（2 个 UTF-16 char）
        val sel = b.selection(1, 3)!!
        assertEquals(1, sel.startChar)  // 协议：码点偏移，emoji 只占 1
        assertEquals(2, sel.endChar)
        assertEquals("😀", sel.text)
    }

    @Test
    fun selectionClampsOutOfRange() {
        val html = "<p>abcd</p>"
        val b = bridge(html)
        assertNull(b.selection(2, 2))
        assertNull(b.selection(-5, -1))
        assertEquals("abcd", b.selection(-5, 99)!!.text)
        assertEquals(0, b.selection(-5, 99)!!.startChar)
    }

    @Test
    fun extractorPlanAcceptsBridgedOffsets() {
        val body = "<p>AAA first paragraph</p><p>BBB second paragraph</p><p>CCC third paragraph</p>"
        val sel = bridge(body).selection(20, 40)!!
        val plan = com.supermemo.engine.Extractor.plan(body, sel.startChar, sel.endChar)
        assertTrue(plan.ok, "Extractor.plan 应当接受桥接后的偏移: ${plan.error}")
        assertEquals("BBB second paragraph", plan.plan!!.selectedText)
        assertEquals("BBB second paragraph", plan.plan.title)
    }
}

class PlainTextToHtmlTest {

    @Test
    fun escapeHtmlBasics() {
        assertEquals("a&amp;b&lt;c&gt;d&quot;e&#39;f", escapeHtml("a&b<c>d\"e'f"))
    }

    @Test
    fun roundTripThroughHtml() {
        assertEquals("<p>第一段</p>\n<p>第二段</p>", plainTextToHtml("第一段\n\n第二段"))
        assertEquals("第一段\n第二段", stripTags(plainTextToHtml("第一段\n\n第二段")))
        assertEquals("a\nb", stripTags(plainTextToHtml("a\nb")))
        assertEquals("a&b<c", stripTags(plainTextToHtml("a&b<c")))
        assertEquals("", plainTextToHtml(""))
    }

    @Test
    fun blankLinesCollapse() {
        // Level C 编辑的固有限制：连续空行折叠为单个换行
        assertEquals("a\nb", stripTags(plainTextToHtml("a\n\n\n\nb")))
    }
}

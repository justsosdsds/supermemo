package com.supermemo.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Extract 纯函数单测 —— 任务书第 5 组：
 *   stripTags / visibleLength / sliceChars / markSelection / titleTextOf
 * 外加 bodyToElementHtml、字符↔字节偏移、plan() 的越界截断/空选区。
 *
 * 样本取自 smextract.pas 单元头的实测数据：
 *   body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
 *   选中 [21, 41)  →  "BBB second paragraph"
 */
class ExtractorTest {

    private val body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"

    // ══════════════════════════════════════════════════════════════════════
    //  stripTags / visibleLength / sliceChars
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun stripTagsRemovesMarkup() {
        assertEquals("你好 世界", Extractor.stripTags("<p>你好 <b>世界</b></p>"))
        assertEquals("abc", Extractor.stripTags("abc"))
        assertEquals("", Extractor.stripTags(""))
        // 未配对的 '<' 当普通字符保留
        assertEquals("a < b", Extractor.stripTags("a < b"))
        assertEquals("5 > 3", Extractor.stripTags("5 > 3"))
        // 不展开 HTML 实体（正文池里存的是纯文本，没有实体）
        assertEquals("a &amp; b", Extractor.stripTags("a &amp; b"))
        // 嵌套标签
        assertEquals("xy", Extractor.stripTags("<div><span>x</span>y</div>"))
    }

    @Test
    fun visibleLengthCountsCharactersNotBytes() {
        assertEquals(62, Extractor.visibleLength(body))
        assertEquals(0, Extractor.visibleLength(""))
        assertEquals(3, Extractor.visibleLength("<p>abc</p>"), "去标签后是 abc = 3 个字符")
        // 中文按字符（码点）算，不按 UTF-8 字节算
        assertEquals(4, Extractor.visibleLength("你好世界"))
        assertEquals(62, Extractor.visibleLength("<p>$body</p>"), "标签不计入可见长度")
    }

    @Test
    fun sliceCharsUsesCharacterOffsets() {
        assertEquals("BBB second paragraph", Extractor.sliceChars(body, 21, 41))
        assertEquals("AAA first paragraph", Extractor.sliceChars(body, 0, 19))
        assertEquals("好世", Extractor.sliceChars("你好世界", 1, 3))
        // 越界截断
        assertEquals("paragraph\r\nCCC third paragraph", Extractor.sliceChars(body, 32, 999))
        // 空/反向区间
        assertEquals("", Extractor.sliceChars(body, 5, 5))
        assertEquals("", Extractor.sliceChars(body, 9, 3))
        assertEquals("", Extractor.sliceChars(body, -3, 2))
        // 到末尾
        assertEquals("third paragraph", Extractor.sliceChars(body, 47, 62))
        assertEquals("CCC third paragraph", Extractor.sliceChars(body, 43, 62))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  markSelection
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun markSelectionInsertsTheExtractSpan() {
        val expected = "AAA first paragraph\r\n" +
            "<SPAN class=extract>BBB second paragraph</SPAN>" +
            "\r\nCCC third paragraph"
        assertEquals(expected, Extractor.markSelection(body, 21, 41))
    }

    @Test
    fun markSelectionKeepsTagsOutsideTheSelection() {
        // 选中 "bc"（[1,3)）：<p> 与 </p> 都在标记外面
        assertEquals(
            "<p>a<SPAN class=extract>bc</SPAN>d</p>",
            Extractor.markSelection("<p>abcd</p>", 1, 3)
        )
        // 选中的最后一个字符之后紧跟的标签留在标记外
        assertEquals(
            "<p><SPAN class=extract>ab</SPAN></p>",
            Extractor.markSelection("<p>ab</p>", 0, 2)
        )
    }

    @Test
    fun markSelectionClampsAndIgnoresEmptyRanges() {
        // 空区间：原样返回
        assertEquals(body, Extractor.markSelection(body, 5, 5))
        assertEquals(body, Extractor.markSelection(body, 41, 21))
        // 起点越界：夹到末尾 → 空区间 → 原样
        assertEquals(body, Extractor.markSelection(body, 999, 1000))
        // 终点越界：截断到末尾
        val marked = Extractor.markSelection(body, 43, 999)
        assertTrue(marked.endsWith("<SPAN class=extract>CCC third paragraph</SPAN>"))
    }

    @Test
    fun markSelectionUsesCustomClass() {
        assertEquals(
            "<SPAN class=cloze>x</SPAN>",
            Extractor.markSelection("x", 0, 1, "cloze")
        )
        // 空 class → 回落到 extract
        assertEquals("<SPAN class=extract>x</SPAN>", Extractor.markSelection("x", 0, 1, ""))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  titleTextOf / bodyToElementHtml
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun titleTextOfFoldsAllLineEndingsToSingleSpaces() {
        assertEquals("a b c d", Extractor.titleTextOf("a\r\nb\rc\nd"))
        assertEquals("", Extractor.titleTextOf(""))
        assertEquals("single line", Extractor.titleTextOf("single line"))
        // 连续两次换行 → 两个空格（原版就是逐字节替换，不折叠）
        assertEquals("a  b", Extractor.titleTextOf("a\r\n\r\nb"))
        assertEquals("x y", Extractor.titleTextOf("x\ny"))
        // 标题样本：选中段 → 单行
        assertEquals(
            "BBB second paragraph",
            Extractor.titleTextOf(Extractor.sliceChars(body, 21, 41))
        )
    }

    @Test
    fun bodyToElementHtmlWrapsParagraphs() {
        assertEquals("a</P>\r\n<P>b", Extractor.bodyToElementHtml("a\r\nb"))
        assertEquals("a</P>\r\n<P>b</P>\r\n<P>c", Extractor.bodyToElementHtml("a\r\nb\r\nc"))
        assertEquals("a</P>\n<P>b", Extractor.bodyToElementHtml("a\nb"))
        assertEquals("a</P>\r<P>b", Extractor.bodyToElementHtml("a\rb"))
        assertEquals("", Extractor.bodyToElementHtml(""))
        assertEquals("plain", Extractor.bodyToElementHtml("plain"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  字符 ↔ UTF-8 字节偏移
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun charAndByteOffsetsConvert() {
        assertEquals(0, Extractor.charToByteOffset("你好a", 0))
        assertEquals(3, Extractor.charToByteOffset("你好a", 1))
        assertEquals(6, Extractor.charToByteOffset("你好a", 2))
        assertEquals(7, Extractor.charToByteOffset("你好a", 3))

        assertEquals(0, Extractor.byteToCharOffset("你好a", 0))
        assertEquals(1, Extractor.byteToCharOffset("你好a", 2))
        assertEquals(2, Extractor.byteToCharOffset("你好a", 6))
        assertEquals(3, Extractor.byteToCharOffset("你好a", 7))

        // 用字节偏移做标记，等价于用字符偏移
        val html = "<p>你好世界</p>"
        val byByte = Extractor.markSelectionByteOffsets(html, 6, 12, "extract") // "世界"
        val byChar = Extractor.markSelection(html, 2, 4, "extract")
        assertEquals(byChar, byByte)
    }

    @Test
    fun utf8LengthOfCodePoints() {
        assertEquals(1, Extractor.utf8Length('a'.code))
        assertEquals(2, Extractor.utf8Length('é'.code))
        assertEquals(3, Extractor.utf8Length('中'.code))
        assertEquals(4, Extractor.utf8Length(0x1F600))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  plan()：越界截断 / 空选区报错
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun planBuildsTheWholeWriteSet() {
        val r = Extractor.plan(body, 21, 41)
        assertTrue(r.ok, r.error ?: "")
        val p = assertNotNull(r.plan)
        assertEquals(21, p.startChar)
        assertEquals(41, p.endChar)
        assertEquals("BBB second paragraph", p.selectedText)
        assertEquals("BBB second paragraph", p.title)
        assertTrue(p.markedBody.contains("<SPAN class=extract>BBB second paragraph</SPAN>"))
    }

    @Test
    fun planTruncatesOverflowButRejectsEmptySelection() {
        // 越界截断（任务书口径）
        val truncated = Extractor.plan(body, 43, 999)
        assertTrue(truncated.ok, truncated.error ?: "")
        assertEquals("CCC third paragraph", truncated.plan!!.selectedText)

        // 空选区报错
        val empty = Extractor.plan(body, 21, 21)
        assertFalse(empty.ok)
        assertTrue(empty.error!!.contains("empty selection"), empty.error)

        // 起点越界 → 夹到末尾 → 空
        val past = Extractor.plan(body, 62, 70)
        assertFalse(past.ok)

        // 空正文
        assertFalse(Extractor.plan("", 0, 1).ok)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  HTML 下标 → 纯文本偏移（给 D 模块做选区换算）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun rawCharOffsetOfHtmlIndexSkipsTags() {
        val html = "<p>ab</p><p>cd</p>"
        assertEquals(0, Extractor.rawCharOffsetOfHtmlIndex(html, 0))
        assertEquals(0, Extractor.rawCharOffsetOfHtmlIndex(html, 3))   // 'a'
        assertEquals(1, Extractor.rawCharOffsetOfHtmlIndex(html, 4))   // 'b'
        assertEquals(2, Extractor.rawCharOffsetOfHtmlIndex(html, 10))  // 'c'
        assertEquals(4, Extractor.rawCharOffsetOfHtmlIndex(html, 999))
    }
}

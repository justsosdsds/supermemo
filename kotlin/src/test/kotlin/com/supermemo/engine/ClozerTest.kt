package com.supermemo.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Cloze 纯函数单测 —— 任务书第 6 组：
 *   markClozeQuestion / markClozeAnswer / clozeTitleText / 单正文形态
 *
 * 样本取自 smcloze.pas 单元头（EXTEST 实测）：
 *   body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
 *   挖掉 [25, 31) = "second"
 */
class ClozerTest {

    private val body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"

    @Test
    fun questionAreaReplacesWordWithClozeSpan() {
        val expected = "AAA first paragraph\r\n" +
            "BBB <SPAN class=cloze>[...]</SPAN> paragraph\r\n" +
            "CCC third paragraph"
        assertEquals(expected, Clozer.markClozeQuestion(body, 25, 31))
        // 纯 [...] 形态（EXTEST registry 里的实测形态）
        assertEquals(
            "AAA first paragraph\r\nBBB [...] paragraph\r\nCCC third paragraph",
            Clozer.markClozeQuestionEx(body, 25, 31, withSpan = false)
        )
    }

    @Test
    fun answerAreaWrapsOnlyTheWord() {
        val expected = "AAA first paragraph\r\n" +
            "BBB <SPAN class=clozed>second</SPAN> paragraph\r\n" +
            "CCC third paragraph"
        assertEquals(expected, Clozer.markClozeAnswer(body, 25, 31))
        // P11：答案区只取那个词（不是整篇正文）
        assertEquals("second", Clozer.markClozeAnswerEx(body, 25, 31, withSpan = false))
    }

    @Test
    fun clozeTitleIsSingleLineWithDotDeletion() {
        assertEquals(
            "AAA first paragraph BBB [.] paragraph CCC third paragraph",
            Clozer.clozeTitleText(body, 25, 31)
        )
        // 标题永远是纯文本：不继承正文里的任何标签
        assertEquals(
            "BBB [.] paragraph",
            Clozer.clozeTitleText("<p>BBB <b>second</b> paragraph</p>", 4, 10)
        )
    }

    @Test
    fun cutPointsLandOnVisibleCharacterBoundaries() {
        val (a, b) = Clozer.cutPoints(body, 25, 31)
        assertEquals(25, a)   // 无标签的正文里下标就是字符下标
        assertEquals(31, b)
        assertEquals('s', body[a])

        // 带标签时切点落在标签外面
        val html = "<p>BBB <b>second</b> paragraph</p>"
        val (ca, cb) = Clozer.cutPoints(html, 4, 10)
        assertEquals(10, ca)
        assertEquals(16, cb)
        assertEquals("second", html.substring(ca, cb))
    }

    @Test
    fun tagsInsideSelectionStayBalanced() {
        assertEquals(
            "<p>BBB <b><SPAN class=cloze>[...]</SPAN></b> paragraph</p>",
            Clozer.markClozeQuestion("<p>BBB <b>second</b> paragraph</p>", 4, 10)
        )
        assertEquals(
            "<p>BBB <b><SPAN class=clozed>second</SPAN></b> paragraph</p>",
            Clozer.markClozeAnswer("<p>BBB <b>second</b> paragraph</p>", 4, 10)
        )
    }

    @Test
    fun emptyOrClampedRangesReturnTheInput() {
        assertEquals(body, Clozer.markClozeQuestion(body, 31, 25))
        assertEquals(body, Clozer.markClozeQuestion(body, 5, 5))
        assertEquals(body, Clozer.markClozeAnswer(body, 100, 200))
        // 终点越界：截断到最后
        val q = Clozer.markClozeQuestion(body, 47, 999)
        assertTrue(q.endsWith("<SPAN class=cloze>[...]</SPAN>"), q)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  单正文形态（Q + A 同一条；见 Clozer 单元头）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun itemBodyCarriesBothMarkers() {
        val itemBody = Clozer.markClozeItemBody(body, 25, 31)
        assertEquals(
            "AAA first paragraph\r\n" +
                "BBB <SPAN class=cloze>[...]</SPAN><SPAN class=clozed>second</SPAN> paragraph\r\n" +
                "CCC third paragraph",
            itemBody
        )
        assertEquals("second", Clozer.clozeWordOf(itemBody))
        // 问题视图 = 去掉答案标记
        assertEquals(Clozer.markClozeQuestion(body, 25, 31), Clozer.questionViewOf(itemBody))
        // 答案视图 = 去掉挖空占位
        assertEquals(Clozer.markClozeAnswer(body, 25, 31), Clozer.answerViewOf(itemBody))
        // 答案视图能还原成原正文（问题视图里词被 [...] 顶替，还原不回原词）
        assertEquals(body, Extractor.stripTags(Clozer.answerViewOf(itemBody)))
        assertTrue(Extractor.stripTags(Clozer.questionViewOf(itemBody)).contains("[...]"))
    }

    @Test
    fun clozeWordOfReturnsNullWithoutMarker() {
        assertNull(Clozer.clozeWordOf(body))
        assertNull(Clozer.clozeWordOf("<SPAN class=cloze>[...]</SPAN>"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  plan()
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun planBuildsItemWriteSet() {
        val r = Clozer.plan(body, 25, 31)
        assertTrue(r.ok, r.error ?: "")
        val p = assertNotNull(r.plan)
        assertEquals(25, p.startChar)
        assertEquals(31, p.endChar)
        assertEquals("second", p.word)
        assertEquals("AAA first paragraph BBB [.] paragraph CCC third paragraph", p.title)
        assertEquals("second", p.answerText)
        assertTrue(p.questionText.contains("<SPAN class=cloze>[...]</SPAN>"))
        assertTrue(p.itemBody.contains("<SPAN class=clozed>second</SPAN>"))
        assertEquals(3.92, Clozer.CLOZE_AF, 0.0)
    }

    @Test
    fun planRejectsEmptySelectionAndTruncatesOverflow() {
        assertFalse(Clozer.plan(body, 25, 25).ok)
        assertFalse(Clozer.plan("", 0, 1).ok)

        val truncated = Clozer.plan(body, 47, 999)
        assertTrue(truncated.ok, truncated.error ?: "")
        assertEquals("third paragraph", truncated.plan!!.word)
    }

    @Test
    fun chineseWordIsHandledByCharacterOffsets() {
        val zh = "第一章 超级记忆\r\n第二章 增量阅读"
        // "超级记忆" 是 [4, 8)
        assertEquals(
            "第一章 <SPAN class=cloze>[...]</SPAN>\r\n第二章 增量阅读",
            Clozer.markClozeQuestion(zh, 4, 8)
        )
        assertEquals("超级记忆", Clozer.markClozeAnswerEx(zh, 4, 8, withSpan = false))
        assertEquals("第一章 [.] 第二章 增量阅读", Clozer.clozeTitleText(zh, 4, 8))
    }
}

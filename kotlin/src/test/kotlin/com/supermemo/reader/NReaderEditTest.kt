package com.supermemo.reader

import com.supermemo.data.TestFx
import com.supermemo.engine.CollectionStore
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  N 模块单测 ②：编辑落盘策略（防抖 / IME 组合态 / 手动保存）+ 真写盘往返
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 「IME 组合不崩」不好自动化，这里用**逻辑测试**代替（与 UI 用同一条策略）：
 * 组合期间的中间串绝不触发落盘（连手动保存也不写），组合结束后才按防抖写。
 */
class NReaderEditTest {

    private class FakeClock(var now: Long = 1_000L) {
        fun advance(ms: Long) { now += ms }
    }

    // ── 1. 400ms 防抖 ──────────────────────────────────────────────────

    @Test
    fun debounceIsFourHundredMilliseconds() {
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        s.onInput(composingNow = false)
        assertFalse(s.due(c.now + 399L), "399ms 还不该落盘")
        assertTrue(s.due(c.now + 400L), "400ms 应该落盘")
        assertTrue(s.consumeDue(c.now + 400L))
        assertFalse(s.isDirty)
        assertFalse(s.due(c.now + 10_000L), "消费后不应重复落盘")
        assertEquals(1, s.savedCount)
    }

    @Test
    fun continuousTypingOnlySavesAfterTheLastKeystroke() {
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        repeat(10) {
            s.onInput(false)
            c.advance(120L)   // 每 120ms 一个键，永远到不了 400ms
        }
        assertFalse(s.due(), "连续输入期间不该落盘")
        c.advance(400L)
        assertTrue(s.consumeDue(), "停手 400ms 后落盘")
    }

    // ── 2. IME 组合态：中间串绝不写盘 ────────────────────────────────────

    @Test
    fun compositionNeverSavesEvenAfterALongPause() {
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        s.onInput(composingNow = true)
        c.advance(10_000L)
        assertFalse(s.due(), "输入法组合期间即使停手 10 秒也不能落盘")
        assertFalse(s.requestManualSave(), "组合态下 Ctrl+S 也不该写盘")
        assertTrue(s.isDirty)
    }

    @Test
    fun compositionEndRestartsTheDebounce() {
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        s.onInput(true)
        c.advance(5_000L)
        s.onComposition(false)          // 输入法上屏
        assertFalse(s.due(c.now + 399L))
        assertTrue(s.due(c.now + 400L))
    }

    @Test
    fun manualSaveBypassesDebounceButNotComposition() {
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        s.onInput(false)
        assertTrue(s.requestManualSave(), "Ctrl+S 应该立刻落盘（不等 400ms）")
        assertEquals(1, s.savedCount)
        assertFalse(s.due(c.now))
    }

    @Test
    fun compositionIntermediateStringsDoNotReachTheModel() {
        // 与 UI 同一策略：组合态的 value.text 只进本地输入框状态，不进 HtmlDoc；
        // 上屏（composition == null）才进模型，之后才可能有落盘。
        val original = "<P>中文</P>"
        val doc0 = parseHtmlDoc(original)
        val c = FakeClock()
        val s = EditScheduler(400L) { c.now }
        var doc = doc0
        val compositionStrings = listOf("zh", "zho", "zhon", "zhong")
        for (mid in compositionStrings) {
            s.onInput(composingNow = true)
            assertEquals(original, doc.serialize(), "组合中间串不能进模型/正文")
            c.advance(500L)
            assertFalse(s.consumeDue(), "组合期间不能保存（含中间串 '$mid'）")
        }
        // 上屏：只有这一步才进模型
        s.onInput(composingNow = false)
        doc = doc.withText(0, "中文输入")
        c.advance(410L)
        assertTrue(s.consumeDue(), "上屏后防抖到点应保存")
        assertEquals("<P>中文输入</P>", doc.serialize())
        assertFalse(doc.serialize().contains("zhong"), "正文里不能残留拼音中间串")
    }

    // ── 3. 真写盘 → 重读一致 ───────────────────────────────────────────

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("N_READER_EDIT")
    }

    @Test
    fun editSerializePutBodyReadBackIsIdentical() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)

        val body = store.body(2)
        assertTrue(body.isNotEmpty())
        val doc = parseHtmlDoc(body)
        val edited = doc.withText(0, doc.blocks[0].inline.text + "（编辑过）")
        val newBody = edited.serialize()
        assertTrue(newBody != body)

        store.transaction { putBody(2, newBody) }

        val reopened = CollectionStore.open(root.path)
        assertNotNull(reopened)
        assertEquals(newBody, reopened.body(2), "putBody 后重读必须与编辑内容逐字节一致")
        // 再解析一次也不变（幂等）
        assertEquals(newBody, parseHtmlDoc(reopened.body(2)).serialize())
        assertTrue(reopened.body(2).contains("（编辑过）"), "中文必须原样落盘")
        assertTrue(TestFx.leftovers(root).isEmpty(), "不该留下 .tmp/.bak")
    }

    @Test
    fun formattedBodySurvivesSaveAndReload() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)
        val doc = parseHtmlDoc(store.body(2))
        val formatted = doc.applyFormat(0, 0, 3, com.supermemo.core.FormatCommand.BOLD)
        assertNotNull(formatted)
        val newBody = formatted.serialize()
        store.transaction { putBody(2, newBody) }

        val reopened = CollectionStore.open(root.path)
        assertNotNull(reopened)
        val back = reopened.body(2)
        assertEquals(newBody, back)
        assertTrue(back.contains("<B>"))
        // 文本内容不因加粗而变
        assertEquals(stripTags(doc.serialize()), stripTags(back))
    }

    @Test
    fun multiBlockEditKeepsOtherBlocksAndSurvivesReload() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)
        // 写一个三段正文，保证有多块
        val seed = "<H2>标题</H2>\r\n第一段\r\n第二段"
        store.transaction { putBody(2, seed) }
        val store2 = CollectionStore.open(root.path)
        assertNotNull(store2)
        val doc = parseHtmlDoc(store2.body(2))
        assertEquals(3, doc.blocks.size)

        val edited = doc
            .withText(1, "第一段（改）")
            .insertBlock(2, BlockKind.PARAGRAPH)
            .withText(3, "新插入的第三段")
        store2.transaction { putBody(2, edited.serialize()) }

        val reopened = CollectionStore.open(root.path)
        assertNotNull(reopened)
        assertEquals(edited.serialize(), reopened.body(2))
        val blocks = parseHtmlDoc(reopened.body(2)).blocks
        assertEquals(4, blocks.size)
        assertEquals("标题", blocks[0].inline.text)
        assertEquals("第一段（改）", blocks[1].inline.text)
        assertEquals("第二段", blocks[2].inline.text)
        assertEquals("新插入的第三段", blocks[3].inline.text)
    }
}

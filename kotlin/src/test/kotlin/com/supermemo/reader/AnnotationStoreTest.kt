package com.supermemo.reader

import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 笔记与高亮存储的读写/持久化回归。
 *
 * 这两份数据都存在 `<集合>/info/` 下（notes.json / highlights.json），
 * 与 SuperMemo 自己的数据文件并存，且**不修改原文**。
 */
class AnnotationStoreTest {

    private val dirs = mutableListOf<File>()

    @AfterTest
    fun cleanup() {
        dirs.forEach { runCatching { it.deleteRecursively() } }
        dirs.clear()
    }

    private fun newRoot(): File {
        val d = Files.createTempDirectory("sm_anno_").toFile()
        File(d, "info").mkdirs()
        dirs.add(d)
        return d
    }

    @Test
    fun noteRoundTrip() {
        val root = newRoot()
        val n = NoteStore.add(root, slot = 12, start = 10, end = 39, text = "第一条笔记", quote = "认知科学")
        assertEquals(1L, n.id)
        assertEquals(1, NoteStore.load(root, 12).size)
        assertEquals("第一条笔记", NoteStore.load(root, 12)[0].text)

        // 重新读盘（模拟重启）
        val reread = NoteStore.loadAll(root)
        assertEquals(1, reread.size)
        assertEquals(10, reread[0].start)
        assertEquals(39, reread[0].end)
        assertEquals("认知科学", reread[0].quote)
    }

    @Test
    fun noteUpdateAndDelete() {
        val root = newRoot()
        val a = NoteStore.add(root, 12, 10, 39, "原始文字", "引用", "#fff59d")
        val b = NoteStore.add(root, 12, 50, 60, "第二条", "", "#fff59d")
        assertEquals(2, NoteStore.load(root, 12).size)

        assertTrue(NoteStore.update(root, a.id, "改过的文字", null))
        assertEquals("改过的文字", NoteStore.load(root, 12).first { it.id == a.id }.text)

        assertTrue(NoteStore.delete(root, b.id))
        assertEquals(1, NoteStore.load(root, 12).size)

        // 只删本元素的
        NoteStore.add(root, 99, 1, 2, "别的元素", "", "#fff59d")
        val removed = NoteStore.deleteForSlot(root, 12)
        assertEquals(1, removed)
        assertEquals(0, NoteStore.load(root, 12).size)
        assertEquals(1, NoteStore.load(root, 99).size)
    }

    @Test
    fun noteTextWithSpecialCharsSurvives() {
        val root = newRoot()
        val tricky = "换行\n引号\"反斜杠\\制表\t结束"
        NoteStore.add(root, 5, 0, 3, tricky, "引用\"", "#fff59d")
        val back = NoteStore.load(root, 5)
        assertEquals(1, back.size)
        assertEquals(tricky, back[0].text)
    }

    @Test
    fun highlightRoundTripAndRecolor() {
        val root = newRoot()
        HighlightStore.add(root, 12, HighlightStore.Mark(10, 39, "#ffe082"))
        assertEquals(1, HighlightStore.load(root, 12).size)
        assertEquals("#ffe082", HighlightStore.load(root, 12)[0].color)

        // 改色
        HighlightStore.recolorAt(root, 12, 20, "#a5d6a7")
        assertEquals("#a5d6a7", HighlightStore.load(root, 12)[0].color)

        // 重新读盘
        assertEquals(1, HighlightStore.loadAll(root).size)
    }

    @Test
    fun highlightRemoveAndClear() {
        val root = newRoot()
        HighlightStore.add(root, 12, HighlightStore.Mark(10, 39))
        HighlightStore.add(root, 12, HighlightStore.Mark(50, 60))

        // 按区间删（与 [10,39) 有交叠的都删）
        HighlightStore.removeRange(root, 12, 10, 39)
        val left = HighlightStore.load(root, 12)
        assertEquals(1, left.size)
        assertEquals(50, left[0].start)

        HighlightStore.clearSlot(root, 12)
        assertEquals(0, HighlightStore.load(root, 12).size)
    }

    @Test
    fun storesAreIndependent() {
        val root = newRoot()
        HighlightStore.add(root, 12, HighlightStore.Mark(10, 39))
        NoteStore.add(root, 12, 10, 39, "同一段的笔记", "", "#fff59d")

        // 删高亮不影响笔记，反之亦然
        HighlightStore.clearSlot(root, 12)
        assertEquals(0, HighlightStore.load(root, 12).size)
        assertEquals(1, NoteStore.load(root, 12).size)

        NoteStore.deleteForSlot(root, 12)
        assertEquals(0, NoteStore.load(root, 12).size)
    }

    @Test
    fun missingFilesYieldEmpty() {
        val root = newRoot()
        assertEquals(0, NoteStore.load(root, 12).size)
        assertEquals(0, HighlightStore.load(root, 12).size)
    }
}

package com.supermemo.safety

import com.supermemo.core.SourceKind
import com.supermemo.engine.CollectionStore
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  8. 大量章节切换（100 次）—— 不崩、不漏、不写盘
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 连续 100 次在 EPUB 章节页与集合元素正文之间切换读取：
 *   · 任何一次都不允许抛异常；
 *   · 读取是只读操作，集合文件哈希必须一个字节不变；
 *   · GC 后堆占用相对基线不出现「暴涨」（本测试给 256 MB 余量）。
 */
class StressTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    private fun usedHeap(): Long {
        val rt = Runtime.getRuntime()
        return rt.totalMemory() - rt.freeMemory()
    }

    @Test
    fun hundredChapterSwitchesAreStableAndReadOnly() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val epub = SafetyTestSupport.writeEpubFixture(srcDir)
        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(lib.importSource(epub, SourceKind.EPUB), "EPUB 导入失败：${lib.lastError}")
        val sourceDir = lib.sourceDir(doc.sourceId)
        val pages = doc.chapters.map { File(sourceDir, it.renderPath.replace('/', File.separatorChar)) }
        assertTrue(pages.size >= 2)
        pages.forEach { assertTrue(it.isFile, "章节页缺失：${it.path}") }

        val store = assertNotNull(CollectionStore.open(root.path))
        val slots = store.allSlots()
        assertTrue(slots.isNotEmpty())
        val before = SafetyTestSupport.collectionHashes(root)

        // 先把缓存/类加载等一次性开销跑掉，再量基线
        store.buildTree()
        System.gc()
        Thread.sleep(50)
        val base = usedHeap()
        var chars = 0L

        repeat(100) { i ->
            // 切换章节页
            val page = pages[i % pages.size].readText(Charsets.UTF_8)
            assertTrue(page.contains("第${i % pages.size + 1}章"), "第 $i 次切换读到的章节不对")
            chars += page.length

            // 切换集合元素正文/标题
            val slot = slots[i % slots.size]
            val body = store.body(slot)
            val title = store.title(slot)
            chars += body.length + title.length

            // 每 10 次重建一次树（模拟 UI 刷新）
            if (i % 10 == 9) {
                val tree = store.buildTree()
                assertTrue(tree.slot == 1)
                chars += tree.children.size
            }
        }

        System.gc()
        Thread.sleep(50)
        val after = usedHeap()
        val growthMb = (after - base) / (1024.0 * 1024.0)
        assertTrue(
            growthMb < 256.0,
            "100 次切换后堆增长 ${"%.1f".format(growthMb)} MB（基线 ${base / 1048576} MB，结束 ${after / 1048576} MB）"
        )
        assertTrue(chars > 0, "读取内容长度不应为 0")

        assertEquals(before, SafetyTestSupport.collectionHashes(root), "纯读取不允许写集合")
        assertTrue(SafetyTestSupport.leftovers(root).isEmpty(), "纯读取不许留下 .tmp/.bak")
        assertEquals(11, assertNotNull(CollectionStore.open(root.path)).elementTable().liveCount())
    }
}

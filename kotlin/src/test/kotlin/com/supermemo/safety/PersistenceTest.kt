package com.supermemo.safety

import com.supermemo.core.ElementType
import com.supermemo.core.FormatCommand
import com.supermemo.data.ElementTypeValues
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.Extractor
import com.supermemo.engine.FormatEngine
import com.supermemo.engine.putHighlight
import com.supermemo.engine.putReadPoint
import com.supermemo.reader.ReadPoint
import com.supermemo.reader.ReadPointCodec
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  3. 阅读位置 / 高亮 / 摘录的持久化
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 每个用例都在独立副本上写盘，然后**重新打开集合**（新 [CollectionStore]，
 * 缓存全部丢掉）读取，证明数据确实落进了 `info/compon.dat` / Text 注册表 /
 * `info/contents.dat`，而不是只活在内存里。
 *
 * 偏移口径：全部是 `Extractor.stripTags()` 之后的 **Unicode 码点**偏移
 * （中文 1 个码点、emoji 1 个码点，不是 UTF-16 char 数）。
 */
class PersistenceTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    private fun open(root: File): CollectionStore =
        assertNotNull(CollectionStore.open(root.path), "CollectionStore.open(${root.path})")

    @Test
    fun readPointSurvivesReopen() {
        val root = SafetyTestSupport.freshCopy()
        val store = open(root)
        val slot = 2 // EXTEST 的 slot 2 已有组件组与旧阅读点
        val componBefore = File(root, "info${File.separator}compon.dat").readBytes()

        val rp = ReadPoint(start = 123, length = 4, component = 1, scrollTop = 77)
        store.transaction { putReadPoint(slot, rp.start, rp.length, rp.component, rp.scrollTop) }

        // 关掉重开：只从磁盘读
        val reopened = open(root)
        assertEquals(11, reopened.elementTable().liveCount(), "写阅读点不应改变活元素数")
        val onDisk = assertNotNull(
            ReadPointCodec.readFromDisk(root, slot),
            "重开后读不到 slot $slot 的阅读点"
        )
        assertEquals(rp.start, onDisk.start, "阅读点 Start 必须持久化")
        assertEquals(rp.length, onDisk.length, "阅读点 Length 必须持久化")
        assertEquals(rp.component, onDisk.component, "阅读点 Component 必须持久化")
        assertEquals(rp.scrollTop, onDisk.scrollTop, "阅读点 ScrollTop 必须持久化")
        assertEquals(1, onDisk.scaled, "Scaled 保持原版的 1")
        assertEquals(componBefore.size, File(root, "info${File.separator}compon.dat").length().toInt(),
            "阅读点原地覆盖，组长度不变")
    }

    @Test
    fun highlightSurvivesReopenAndCanBeRemoved() {
        val root = SafetyTestSupport.freshCopy()
        val store = open(root)
        // emoji 在 UTF-16 里占 2 个 char、码点里占 1 个：专门验证偏移口径
        val original = "A😀B 中文高亮"
        val slot = store.transaction {
            createElement(parentSlot = 7, type = ElementType.TOPIC, title = "高亮测试", body = original)
        }

        store.transaction { putHighlight(slot, 1, 2) } // 只高亮 emoji

        val reopened = open(root)
        val marked = reopened.body(slot)
        assertEquals(
            "A<SPAN class=highlight>😀</SPAN>B 中文高亮",
            marked,
            "高亮必须按码点包住 emoji，且写进正文"
        )
        assertTrue(FormatEngine.hasSpan(marked, FormatEngine.HIGHLIGHT_CLASS))
        assertEquals(
            marked,
            reopened.elementHtml(slot),
            "elements/$slot.HTM 快照必须与正文一致"
        )

        // 删除高亮：REMOVE_SPAN → putBody → 重开
        val cleaned = assertNotNull(
            FormatEngine.apply(marked, 1, 2, FormatCommand.REMOVE_SPAN),
            "REMOVE_SPAN 应可用于已高亮区间"
        )
        assertEquals(original, cleaned, "删除高亮后应回到原文")
        reopened.transaction { putBody(slot, cleaned) }

        val again = open(root)
        assertEquals(original, again.body(slot), "删除后的正文必须持久化")
        assertFalse(FormatEngine.hasSpan(again.body(slot), FormatEngine.HIGHLIGHT_CLASS),
            "重开后不应残留 highlight 标记")
    }

    @Test
    fun extractChildSurvivesReopenWithParentLink() {
        val root = SafetyTestSupport.freshCopy()
        val store = open(root)
        val parentBody = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
        val parent = store.transaction {
            createElement(parentSlot = 7, type = ElementType.TOPIC, title = "摘录父元素", body = parentBody)
        }

        // [21, 41) 正好是 "BBB second paragraph"（含 CRLF 的 stripTags 口径）
        val result = Extractor.extract(store, parent, 21, 41)
        assertTrue(result.ok, "extract 失败：${result.message}")
        val child = result.newSlot
        assertTrue(child > 0)

        val reopened = open(root)
        assertEquals(11 + 2, reopened.elementTable().liveCount(), "父元素 + 摘录子元素都应在")
        assertEquals("BBB second paragraph", reopened.body(child), "子元素正文 = 选中的那一段")
        assertEquals("BBB second paragraph", reopened.title(child), "子元素标题 = 选中段折成单行")
        assertEquals(ElementTypeValues.TOPIC, reopened.info(child)!!.elementType, "摘录默认建 Topic")
        assertTrue(reopened.childrenOf(parent).contains(child), "contents 里必须有父 → 子引用")
        assertTrue(reopened.childrenOf(7).contains(parent), "父元素本身仍挂在 7 下")
        assertTrue(reopened.queue().contains(child), "新子元素必须进 priority.sub")
        assertTrue(
            reopened.body(parent).contains("<SPAN class=extract>BBB second paragraph</SPAN>"),
            "父元素正文的 extract 标记必须持久化：${reopened.body(parent)}"
        )
        assertTrue(File(root, "elements${File.separator}$parent.HTM").isFile,
            "父元素正文写回后应有 elements/$parent.HTM 快照")

        // 再重开一次，仍然一致（不是一次性的缓存效果）
        val third = open(root)
        assertEquals(reopened.childrenOf(parent), third.childrenOf(parent))
        assertEquals(reopened.body(child), third.body(child))
    }
}

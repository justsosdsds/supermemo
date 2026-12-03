package com.supermemo.data

import com.supermemo.engine.CollectionStore
import org.junit.Assume.assumeTrue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 从原版集合 EXTEST 读出来的实测值（只读，不写 `C:\supermemo\systems\`）。
 *
 * EXTEST 的已知形态（2026-12-03 复核）：
 *   ElementInfo.dat = 1534 字节 = **13 条**记录
 *   其中 **11 条活元素**（titleTextId <> -1：slot 1..11）
 *   另外 2 条是空槽（slot 12/13，titleTextId = -1、状态 3、contents flags = 1）
 *   contents.dat = 13 行；priority.sub = [8,9,10,11,7,6,5,3,4,2,1]
 *   集合第 0 天 = 46348（2026-11-22）
 */
class ExtestReadTest {

    private fun openStore(): CollectionStore {
        assumeTrue("EXTEST not found at ${TestFx.extest} (read-only fixture)", TestFx.available())
        val store = CollectionStore.open(TestFx.extest.path)
        assertNotNull(store, "CollectionStore.open must succeed on EXTEST")
        return store
    }

    @Test
    fun elementCounts() {
        val store = openStore()
        val table = store.elementTable()
        assertEquals(13, table.rows, "ElementInfo.dat records")
        assertEquals(11, table.liveCount(), "live elements")
        assertEquals(2, table.countFree(), "free slots")
        assertEquals((1..11).toList(), store.allSlots(), "live slots are 1..11")
    }

    @Test
    fun freeSlotIsTheFirstEmptyRecord() {
        val store = openStore()
        val table = store.elementTable()
        // 1..11 全活，第一个空槽是 12
        assertEquals(12, table.findFreeSlot())
    }

    @Test
    fun rootAndTitles() {
        val store = openStore()
        assertEquals("EXTEST", store.title(1))
        assertEquals(
            "AAA first paragraph BBB second paragraph CCC third paragraph",
            store.title(2)
        )
        // root 是 Concept 元素（type = 4）
        assertEquals(4, store.info(1)!!.elementType)
        assertEquals("", store.title(12), "free slot has no title")
    }

    @Test
    fun bodiesComeFromTheFirstHtmlComponentOfThatSlot() {
        val store = openStore()
        val body2 = store.body(2)
        assertTrue(body2.startsWith("AAA first paragraph"), "body(2) = $body2")
        assertTrue(body2.contains("CCC third paragraph"), "body(2) = $body2")
        // slot3 / slot9 共用同一个 Text 成员（原版 titleId=3 重复），正文因此相同
        assertEquals(store.body(3), store.body(9))
        // slot4 / slot8 共用成员 2
        assertEquals(store.body(4), store.body(8))
        // 但 slot2 与 slot3 必须是不同的正文（按 titleId 找会串到 slot3）
        assertTrue(store.body(2) != store.body(3), "body(2) must differ from body(3)")
        assertEquals("", store.body(1), "root has componPos = -1 -> empty body")
    }

    @Test
    fun treeShape() {
        val store = openStore()
        assertEquals(listOf(2, 7), store.childrenOf(1))
        assertEquals(listOf(3, 4, 5, 6), store.childrenOf(2))
        assertEquals(listOf(8, 9, 10, 11), store.childrenOf(7))
        assertEquals(emptyList(), store.childrenOf(3))

        val tree = store.buildTree(1)
        assertEquals(1, tree.slot)
        assertEquals("EXTEST", tree.title)
        assertEquals(2, tree.childCount)
        assertEquals(2, tree.children.size)
        val child2 = tree.children.first { it.slot == 2 }
        assertEquals(4, child2.childCount)
        assertEquals(listOf(3, 4, 5, 6), child2.children.map { it.slot })
    }

    @Test
    fun queueAndDueSlots() {
        val store = openStore()
        assertEquals(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1), store.queue())

        // 第 0 天：所有 interval >= 1，一个都不到期
        assertEquals(emptyList(), store.dueSlots(0))
        // 第 1 天：interval == 1 的元素到期（slot 2/5/6/7/8），按 priority.sub 顺序
        assertEquals(listOf(8, 7, 6, 5, 2), store.dueSlots(1))
        // 第 11 天（今天 2026-12-03）：除 root（Concept、iv=0）外全部到期，10 个
        assertEquals(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2), store.dueSlots(11))
    }

    @Test
    fun dayZeroAndStats() {
        val store = openStore()
        assertEquals(46348.0, store.dayZero(), 0.0)
        assertTrue(store.todayDayIndex() >= 6, "clock is at least 2026-11-28")
        val stats = store.stats()
        assertEquals(11, stats.liveElements)
        assertEquals(11, stats.queueLength)
        assertEquals(store.todayDayIndex() + 1, stats.dayNumber, "dayNumber is 1-based")
        assertEquals(7, stats.dueTopics)
        assertEquals(3, stats.dueItems)
    }

    @Test
    fun intervalsAndFactorOfReferenceElements() {
        val store = openStore()
        val expectedInterval = mapOf(2 to 1, 3 to 6, 4 to 3, 5 to 1, 6 to 1, 7 to 1, 8 to 1, 9 to 4, 10 to 4, 11 to 3)
        for ((slot, iv) in expectedInterval) {
            val e = store.info(slot)!!
            assertEquals(iv, e.interval, "slot $slot interval (+16)")
            assertEquals(1, e.reps, "slot $slot reps (+12)")
            assertEquals(10, e.forgettingIndex, "slot $slot FI (+48)")
            assertEquals(1, e.lastAction, "slot $slot action (+18)")
        }
        // A-Factor 实测值（Real48 解码）
        assertEquals(1.1905, store.info(2)!!.af, 1e-9)
        assertEquals(1.683575, store.info(3)!!.af, 1e-6)
        assertEquals(3.92, store.info(4)!!.af, 1e-9)
        // ordinal
        assertEquals(1.0, store.info(2)!!.ordinal, 1e-9)
        assertEquals(10.0, store.info(11)!!.ordinal, 1e-9)
    }

    @Test
    fun readingNeverChangesTheReferenceCollection() {
        assumeTrue(TestFx.available())
        val before = TestFx.snapshot(TestFx.extest)
        val store = CollectionStore.open(TestFx.extest.path)!!
        store.allSlots()
        store.buildTree(1)
        store.dueSlots(11)
        store.stats()
        assertEquals(before, TestFx.snapshot(TestFx.extest), "EXTEST must stay byte-identical")
    }
}

package com.supermemo.data

import com.supermemo.engine.CollectionStore
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 写事务（CollectionWriter.transaction）的测试。
 *
 * 全部在 `C:\sm19probe\KT_DATA_CORE` 的 EXTEST 副本上做；每个用例自己准备一份干净副本。
 * 断言里既有「写对了」，也有「失败时原文件一个字节不动」。
 */
class CollectionStoreWriteTest {

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("KT_DATA_CORE")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    // ══════════════════════════════════════════════════════════════════
    //  新建元素
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun createElementGivesACleanUnreviewedRecord() {
        val root = probe()
        val store = open(root)
        val beforeRows = store.elementTable().rows
        assertEquals(13, beforeRows)

        val slot = store.transaction {
            createElement(
                parentSlot = 7,
                type = 1,
                title = "KT child title",
                body = "<P>KT child body</P>"
            )
        }

        assertEquals(12, slot, "first free slot of EXTEST is 12")
        assertEquals(13, store.elementTable().rows, "row 12 is reused, no new row needed")
        assertEquals(12, store.elementTable().liveCount())

        val e = store.info(slot)
        assertNotNull(e)
        assertEquals(1, e.elementType)
        assertEquals(1, e.state, "+1 = 1 (scheduled child)")
        assertEquals(1, e.reps, "new element reps = 1")
        assertEquals(1, e.interval, "new element interval = 1")
        assertEquals(1, e.lastAction, "new element +18 = 1")
        assertEquals(0, e.lastHistoryRow, "+40 = 0 (no history yet)")
        assertEquals(1.0, e.ratio, 1e-9, "+34 ratio = 1.0")
        assertEquals(3.92, e.af, 1e-9, "Item default A-Factor = 3.92")
        assertEquals(10011.0, e.ordinal, 1e-6, "ordinal = 10000 + live elements (11 before create)")
        assertEquals(10, e.forgettingIndex, "FI inherited from template (10)")
        assertTrue(e.lastRep > 46348.0, "+20 = creation time")

        // 标题 / 正文
        assertEquals("KT child title", store.title(slot))
        assertEquals("<P>KT child body</P>", store.body(slot))

        // contents：成了 slot 7 的最后一个子元素
        assertEquals(listOf(8, 9, 10, 11, 12), store.childrenOf(7))
        val cont = store.contentsBuffer()
        assertEquals(5, cont.word(7, CT.CHILD_COUNT), "child count +1")
        assertEquals(5, cont.word(7, CT.DESC), "descendant count +1")
        assertEquals(11, cont.word(1, CT.DESC), "root descendant count +1")
        assertEquals(12, cont.word(7, CT.LAST))
        assertEquals(0, cont.word(12, CT.FLAGS), "reused free slot must not keep flags=1")
        val report = cont.verify(skipDeadRows = true)
        assertTrue(report.ok, "contents self-check: ${report.errors}")

        // priority.sub：新元素进队列（队尾）
        assertEquals(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1, 12), store.queue())

        // 注册表：标题 + 正文各一条新成员（16 -> 18）
        val text = store.textRegistry()
        assertEquals(18, text.memory.size / Reg.MEM_REC)

        // 组件：compon.dat 末尾追加了一组
        val g = ComponCodec.parseGroup(store.componData(), e.componPos)
        assertNotNull(g, "new element has a component group at +6")
        assertEquals(1, g.count)
        assertTrue(g.firstHtmlRegistryId > 0)
        assertEquals("<P>KT child body</P>", text.memberText(g.firstHtmlRegistryId))

        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")
    }

    @Test
    fun createElementRejectsInvalidParent() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        val slot = store.transaction { createElement(parentSlot = 99, type = 1, title = "x", body = "y") }
        assertEquals(0, slot, "invalid parent -> 0")
        // 事务里什么都没改，提交时也没有文件被写
        assertEquals(before, TestFx.snapshot(root))
    }

    @Test
    fun createElementHonoursExplicitAfAndOrdinal() {
        val root = probe()
        val store = open(root)
        val slot = store.transaction {
            createElement(2, 0, "Topic with AF", "body", af = 5.5, ordinal = 4242.0)
        }
        assertEquals(12, slot)
        val e = store.info(slot)!!
        assertEquals(0, e.elementType, "type 0 = Topic")
        assertEquals(5.5, e.af, 1e-9)
        assertEquals(4242.0, e.ordinal, 1e-9)
    }

    // ══════════════════════════════════════════════════════════════════
    //  标题 / 正文
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putTitleAppendsANewMemberAndRepointsTheRecord() {
        val root = probe()
        val store = open(root)
        val beforeMembers = store.textRegistry().memory.size / Reg.MEM_REC
        val beforeTitleIds = store.allSlots().associateWith { store.info(it)!!.titleId }

        store.transaction { putTitle(2, "Renamed") }

        assertEquals("Renamed", store.title(2))
        val text = store.textRegistry()
        assertEquals(beforeMembers + 1, text.memory.size / Reg.MEM_REC)
        val newId = store.info(2)!!.titleId
        assertTrue(newId > beforeMembers, "new member id must be a fresh one")
        assertEquals("Renamed", text.memberTitle(newId))
        // 旧成员原样保留（可能被别的元素共用：EXTEST 的 titleId=3 被 slot3/slot9 共用）
        assertEquals(beforeTitleIds[3], store.info(3)!!.titleId)
        assertEquals("BBB second paragraph", store.title(3))
    }

    @Test
    fun putBodyPatchesTheFirstHtmlComponentInPlace() {
        val root = probe()
        val store = open(root)
        val componBefore = store.componData().size
        val posBefore = store.info(2)!!.componPos

        store.transaction { putBody(2, "<P>edited body</P>") }

        assertEquals("<P>edited body</P>", store.body(2))
        assertEquals(componBefore, store.componData().size, "component group length unchanged")
        assertEquals(posBefore, store.info(2)!!.componPos)
    }

    @Test
    fun putBodyAddsAComponentWhenTheElementHasNone() {
        val root = probe()
        val store = open(root)
        // slot 1（root, Concept）没有组件
        assertEquals(-1, store.info(1)!!.componPos)
        store.transaction { putBody(1, "<P>root body</P>") }
        assertTrue(store.info(1)!!.componPos >= 0, "+6 must point at the new group")
        assertEquals("<P>root body</P>", store.body(1))
    }

    @Test
    fun putTitleOnFreeSlotIsRejected() {
        val root = probe()
        val store = open(root)
        assertFailsWith<IllegalArgumentException> {
            store.transaction { putTitle(12, "cannot title a free slot") }
        }
        assertNull(store.info(12), "slot 12 must stay free")
        assertTrue(TestFx.leftovers(root).isEmpty())
    }

    // ══════════════════════════════════════════════════════════════════
    //  历史 / 调度 / 退役
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun appendHistoryWrites39BytesAndUpdatesHistoryRow() {
        val root = probe()
        val store = open(root)
        assertEquals(15, store.repetitionHistory().size / 39, "EXTEST has 15 history rows")
        val whenTdt = 46359.5

        val row = store.transaction { appendHistory(4, 2, 0, whenTdt, 3.92, 5, 4000) }

        assertEquals(16, row, "new row number is 1-based")
        val hist = store.repetitionHistory()
        assertEquals(16 * 39, hist.size)
        val rec = hist.copyOfRange(15 * 39, 16 * 39)
        assertEquals(4, ByteIO.i32(rec, 0), "+0 is the slot itself")
        assertEquals(2, ByteIO.u16(rec, 4), "+4 reps")
        assertEquals(0, ByteIO.u16(rec, 6), "+6 lapses")
        assertEquals(1, ByteIO.u16(rec, 8), "+8 marker = 1")
        assertEquals(whenTdt, ByteIO.f64(rec, 10), 1e-6, "+10 when")
        assertEquals(3.92, Real48.decodeAF(rec, 18), 1e-9, "+18 AF")
        assertEquals(5, ByteIO.u8(rec, 24), "+24 grade")
        assertEquals(4000, ByteIO.u16(rec, 25), "+25 new interval x1000")
        // +27 按元素固定：必须从该元素上一条历史继承（slot 4 的历史 +27 = 2）
        assertEquals(2, ByteIO.i32(rec, 27), "+27 inherited from the element's own template")

        assertEquals(16, store.info(4)!!.lastHistoryRow, "+40 points at the new row")
    }

    @Test
    fun appendHistoryOnAOneOffElementUsesAZeroTemplate() {
        val root = probe()
        val store = open(root)
        val slot = store.transaction { createElement(6, 1, "fresh", "body") }
        val row = store.transaction { appendHistory(slot, 1, 0, 46359.5, 3.92, 5, 3000) }
        val rec = store.repetitionHistory().copyOfRange((row - 1) * 39, row * 39)
        assertEquals(slot, ByteIO.i32(rec, 0))
        // 这个元素还从来没有历史 -> +27 写 0，绝不抄别的元素
        assertEquals(0, ByteIO.i32(rec, 27))
    }

    @Test
    fun putScheduleWritesTheFiveScheduleFields() {
        val root = probe()
        val store = open(root)
        val before = store.info(2)!!
        store.transaction {
            putSchedule(
                slot = 2,
                reps = 3,
                interval = 7,
                af = 1.5,
                ratio = 2.333333,
                lastRep = 46359.25,
                lastHistoryRow = 16
            )
        }
        val after = store.info(2)!!
        assertEquals(3, after.reps)
        assertEquals(7, after.interval)
        assertEquals(1.5, after.af, 1e-9)
        assertEquals(2.333333, after.ratio, 1e-6)
        assertEquals(46359.25, after.lastRep, 1e-6)
        assertEquals(16, after.lastHistoryRow)
        // 别的字段一个都不许动
        assertEquals(before.elementType, after.elementType)
        assertEquals(before.titleId, after.titleId)
        assertEquals(before.componPos, after.componPos)
        assertEquals(before.forgettingIndex, after.forgettingIndex)
        assertEquals(before.ordinal, after.ordinal, 0.0)
    }

    @Test
    fun putScheduleWithZeroLastRepKeepsTheCreationTime() {
        val root = probe()
        val store = open(root)
        val created = store.info(2)!!.lastRep
        val hrowBefore = store.info(2)!!.lastHistoryRow
        store.transaction { putSchedule(2, 1, 1, 1.2, 1.0, lastRep = 0.0, lastHistoryRow = -1) }
        val e = store.info(2)!!
        assertEquals(created, e.lastRep, 0.0, "+20 must stay untouched when lastRep = 0")
        assertEquals(hrowBefore, e.lastHistoryRow, "+40 must stay untouched when lastHistoryRow < 0")
    }

    @Test
    fun retireElementMatchesTheOriginalDoneDiff() {
        val root = probe()
        val store = open(root)
        store.transaction { retireElement(7) }
        val e = store.info(7)!!
        assertEquals(2, e.state, "+1 = 2")
        assertEquals(0, e.reps, "+12 = 0")
        assertEquals(0, e.interval, "+16 = 0")
        assertEquals(0.0, e.ratio, 0.0, "+34 = 6x00")
        // +18 = dayIndex(+20) + 1；EXTEST 的 +20 就在第 0 天 -> 1
        assertEquals(1, e.lastAction, "+18 = dayIndex(+20)+1")
        assertTrue(!e.isQueueable, "retired element leaves the queue")
        // AF 逐字节不动（P0_SECTION：Done 不改 +28）
        assertEquals(1.181475, e.af, 1e-6)
    }

    @Test
    fun putStateAndRepetitionsAndWorkload() {
        val root = probe()
        val store = open(root)

        store.transaction {
            putState(2, 0)
            putRepetitions(4, 7)
            bumpWorkload(11, 1, 1) // day 11, +1 Item
            bumpWorkload(11, 2, 0) // day 11, +2 Topic
        }

        assertEquals(0, store.info(2)!!.state)

        val reps = store.repetitions()
        assertEquals(13 * 4, reps.size, "13 int32 records")
        assertEquals(7, ByteIO.i32(reps, 3 * 4))

        val wl = store.workload()
        // 第 11 天需要 12 条记录（96 字节）；原始文件只有 9 条（72 字节），按整记录补零
        assertEquals(12, wl.size / WorkloadFile.DAY_SIZE)
        assertEquals(1, WorkloadFile.itemCount(wl, 11))
        assertEquals(2, WorkloadFile.topicCount(wl, 11))
        // 负 delta 夹到 0
        store.transaction { bumpWorkload(11, -5, 1) }
        assertEquals(0, WorkloadFile.itemCount(store.workload(), 11))
    }

    // ══════════════════════════════════════════════════════════════════
    //  队列
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun moveToQueueTailRepairsAndMoves() {
        val root = probe()
        val store = open(root)
        assertEquals(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1), store.queue())

        store.transaction { moveToQueueTail(5) }

        assertEquals(listOf(8, 9, 10, 11, 7, 6, 3, 4, 2, 1, 5), store.queue())
    }

    @Test
    fun ensureQueueConsistentFillsTheGap() {
        val root = probe()
        // 手工把 priority.sub 砍掉两条（模拟「新元素没进队列」的缺口）
        val q = File(root, "info/priority.sub")
        q.writeBytes(Int32ArrayFile.encode(listOf(8, 9, 10, 11, 7)))

        val store = open(root)
        assertEquals(listOf(8, 9, 10, 11, 7), store.queue())

        store.transaction { ensureQueueConsistent() }

        // 原顺序保留，缺的按槽位升序补
        assertEquals(listOf(8, 9, 10, 11, 7, 1, 2, 3, 4, 5, 6), store.queue())
    }

    // ══════════════════════════════════════════════════════════════════
    //  数据安全
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun exceptionInBlockLeavesTheCollectionByteIdentical() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        val boom = assertFailsWith<IllegalStateException> {
            store.transaction {
                createElement(7, 1, "will be rolled back", "body")
                appendHistory(4, 9, 0, 46359.5, 3.92, 5, 1000)
                putTitle(2, "also rolled back")
                error("simulated failure inside the transaction")
            }
        }
        assertTrue(boom.message!!.contains("simulated failure"))

        assertEquals(before, TestFx.snapshot(root), "not a single byte may change on rollback")
        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")

        // 重新打开也还是原样
        val again = open(root)
        assertEquals(11, again.elementTable().liveCount())
        assertEquals(15, again.repetitionHistory().size / 39)
        assertEquals("AAA first paragraph BBB second paragraph CCC third paragraph", again.title(2))
    }

    @Test
    fun emptyTransactionTouchesNothing() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        store.transaction { /* nothing */ }
        assertEquals(before, TestFx.snapshot(root), "a no-op transaction must not write files")
    }

    @Test
    fun multipleWritesInOneTransactionLandTogether() {
        val root = probe()
        val store = open(root)
        val newSlot = store.transaction {
            val slot = createElement(2, 1, "multi", "body")
            putSchedule(slot, 0, 0, 3.92, 1.0, 0.0, -1)
            appendHistory(slot, 1, 0, 46359.5, 3.92, 5, 2000)
            putRepetitions(slot, 2)
            bumpWorkload(11, 1, 1)
            slot
        }
        val e = store.info(newSlot)!!
        assertEquals(0, e.reps)
        assertEquals(store.repetitionHistory().size / 39, e.lastHistoryRow, "+40 points at the appended row")
        assertEquals(2, ByteIO.i32(store.repetitions(), (newSlot - 1) * 4))
        assertEquals(1, WorkloadFile.itemCount(store.workload(), 11))
        assertFalse(TestFx.leftovers(root).any { it.endsWith(".tmp") })
    }
}

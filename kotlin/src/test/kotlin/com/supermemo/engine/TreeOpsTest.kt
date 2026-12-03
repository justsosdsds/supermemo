package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.data.CT
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.FileWrite
import com.supermemo.data.TestFx
import com.supermemo.data.TwoPhaseCommit
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * `TreeOps` 的验收测试（9 组，全部在 `C:\sm19probe\kt_runs\KT_KT_TREE_*` 副本上跑）。
 *
 * 不碰 `C:\supermemo\systems\`：夹具只读复制。
 */
class TreeOpsTest {

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("KT_TREE")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    private fun ops(store: CollectionStore) = TreeOps(store, store)

    // ══════════════════════════════════════════════════════════════════
    //  1. createChild 四种类型
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun createChildBuildsAllFourElementTypesAsLastChild() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)
        val parent = 2
        val beforeLive = store.stats().liveElements
        val beforeKids = store.childrenOf(parent).size

        val topic = ops.createChild(parent, ElementType.TOPIC, "topic child")
        val item = ops.createChild(parent, ElementType.ITEM, "item child")
        val task = ops.createChild(parent, ElementType.TASK, "task child")
        val concept = ops.createChild(parent, ElementType.CONCEPT, "concept child")

        assertNotNull(topic)
        assertNotNull(item)
        assertNotNull(task)
        assertNotNull(concept)

        assertEquals(ElementType.TOPIC, store.element(topic)!!.type)
        assertEquals(ElementType.ITEM, store.element(item)!!.type)
        assertEquals(ElementType.TASK, store.element(task)!!.type)
        assertEquals(ElementType.CONCEPT, store.element(concept)!!.type)

        val kids = store.childrenOf(parent)
        assertEquals(beforeKids + 4, kids.size)
        assertTrue(kids.containsAll(listOf(topic, item, task, concept)))
        assertEquals(beforeLive + 4, store.stats().liveElements, "live element count +4")

        assertEquals("topic child", store.title(topic))
        assertTrue(store.contentsBuffer().verify(skipDeadRows = true).ok, "contents chain self-check")
    }

    // ══════════════════════════════════════════════════════════════════
    //  2. rename 重读
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun renameIsVerifiedByReReadingTheTitle() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)
        val slot = ops.createChild(2, ElementType.TOPIC, "before rename")!!
        val newTitle = "重命名后的标题 · renamed ✓"

        assertTrue(ops.rename(slot, newTitle), "rename returns true only when re-read matches")
        assertEquals(newTitle, store.title(slot))
        assertEquals(newTitle, store.element(slot)!!.title)

        // 再开一个实例读盘，确认真的落了字节，不是只改缓存
        val reopened = open(root)
        assertEquals(newTitle, reopened.title(slot))
    }

    // ══════════════════════════════════════════════════════════════════
    //  3. copySubtree + pasteSubtree
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun copyAndPasteRebuildTheWholeSubtree() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val parent = ops.createChild(2, ElementType.TOPIC, "copy root")!!
        val child = ops.createChild(parent, ElementType.ITEM, "child")!!
        val grand = ops.createChild(child, ElementType.TOPIC, "grand")!!
        store.transaction { putBody(parent, "<P>body of copy root</P>") }

        val snap = ops.copySubtree(parent)
        assertEquals(3, snap.size, "snapshot must contain parent + child + grandchild")

        val beforeLive = store.stats().liveElements
        val created = ops.pasteSubtree(2, snap)
        assertEquals(3, created.size, "paste creates 3 new elements")
        assertEquals(beforeLive + 3, store.stats().liveElements)

        val newRoot = created[0]
        val newChild = created[1]
        val newGrand = created[2]

        assertTrue(store.title(newRoot).endsWith(" (copy)"), "root title keeps the copy suffix")
        assertTrue(store.title(newChild).endsWith(" (copy)"))
        assertTrue(store.title(newGrand).endsWith(" (copy)"))
        assertEquals("copy root (copy)", store.title(newRoot))
        assertEquals("<P>body of copy root</P>", store.body(newRoot))

        // contents 链：新根挂到槽位 2 下，子 / 孙依次挂好
        assertTrue(store.childrenOf(2).contains(newRoot))
        assertEquals(listOf(newChild), store.childrenOf(newRoot))
        assertEquals(listOf(newGrand), store.childrenOf(newChild))
        assertTrue(store.contentsBuffer().verify(skipDeadRows = true).ok, "contents chain self-check")

        // 槽位全部是新的
        assertTrue(created.none { it == parent || it == child || it == grand })
    }

    // ══════════════════════════════════════════════════════════════════
    //  4. retire(wholeBranch = true)
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun retireWholeBranchMarksEveryElementAsRetired() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val parent = ops.createChild(2, ElementType.TOPIC, "retire root")!!
        val child = ops.createChild(parent, ElementType.ITEM, "retire child")!!
        val grand = ops.createChild(child, ElementType.TOPIC, "retire grand")!!
        val sibling = ops.createChild(2, ElementType.ITEM, "untouched sibling")!!

        val beforeLive = store.stats().liveElements
        val n = ops.retire(parent, wholeBranch = true)
        assertEquals(3, n, "self + child + grandchild")

        for (s in listOf(parent, child, grand)) {
            assertEquals(2, store.element(s)!!.state, "slot $s must be +1=2 (retired)")
            assertTrue(store.element(s)!!.isRetired)
        }
        assertEquals(1, store.element(sibling)!!.state, "sibling must stay untouched")
        assertEquals(beforeLive, store.stats().liveElements, "retire is logical, not physical")
    }

    // ══════════════════════════════════════════════════════════════════
    //  5. learn 进 priority.sub
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun learnMovesTheElementToTheQueueTail() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val slot = ops.createChild(2, ElementType.ITEM, "learn me")!!
        val n = ops.learn(slot, wholeBranch = false)
        assertEquals(1, n)

        val queue = store.queue()
        assertTrue(queue.contains(slot), "priority.sub must contain the learned slot")
        assertEquals(slot, queue.last(), "learn moves the element to the queue tail")

        val e = store.element(slot)!!
        assertEquals(0, e.state, "Queue -> pending (+1 = 0)")
        assertEquals(0, e.reps, "Queue -> reps = 0")
        assertEquals(0, e.interval, "Queue -> interval = 0")
    }

    // ══════════════════════════════════════════════════════════════════
    //  6. descendants（深度 3）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun descendantsReturnsDepthFirstOrderForThreeLevels() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val a = ops.createChild(2, ElementType.TOPIC, "level-1")!!
        val b = ops.createChild(a, ElementType.TOPIC, "level-2")!!
        val c = ops.createChild(b, ElementType.ITEM, "level-3")!!

        assertEquals(listOf(b, c), ops.descendants(a))
        assertEquals(listOf(c), ops.descendants(b))
        assertTrue(ops.descendants(c).isEmpty())
        assertEquals(listOf(a, b, c), ops.descendants(2).filter { it in listOf(a, b, c) })
        assertEquals(listOf(a, b, c), ops.branchSlots(a))
    }

    // ══════════════════════════════════════════════════════════════════
    //  7. repairBranch
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun repairBranchRebuildsBrokenCountsAndSiblingPointers() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val parent = ops.createChild(2, ElementType.TOPIC, "repair root")!!
        val c1 = ops.createChild(parent, ElementType.TOPIC, "child 1")!!
        val c2 = ops.createChild(parent, ElementType.ITEM, "child 2")!!
        val g1 = ops.createChild(c2, ElementType.TOPIC, "grandchild")!!

        // 人为破坏：子数 / 子孙数 / lastChild / c2.parent / c2.prev
        val contFile = File(root, "info${File.separator}contents.dat")
        val buf = ContentsBuffer(contFile.readBytes())
        buf.setWord(parent, CT.CHILD_COUNT, 9)
        buf.setWord(parent, CT.DESC, 77)
        buf.setWord(parent, CT.LAST, 0)
        buf.setWord(c2, CT.PARENT, 0)
        buf.setWord(c2, CT.PREV, 0)
        val commit = TwoPhaseCommit.commit(listOf(FileWrite(contFile, buf.bytes)))
        assertTrue(commit.ok)
        store.reloadFromDisk()

        assertFalse(
            store.contentsBuffer().verify(skipDeadRows = true).ok,
            "corrupted contents must fail verification before repair"
        )

        val rows = ops.repairBranch(parent)
        assertTrue(rows >= 4, "at least the branch rows must be rewritten, got $rows")

        val report = store.contentsBuffer().verify(skipDeadRows = true)
        assertTrue(report.ok, "contents must verify after repair: ${report.errors}")

        assertEquals(listOf(c1, c2), store.childrenOf(parent))
        assertEquals(2, store.contentsBuffer().word(parent, CT.CHILD_COUNT))
        assertEquals(3, store.contentsBuffer().word(parent, CT.DESC), "2 children + 1 grandchild")
        assertEquals(c2, store.contentsBuffer().word(parent, CT.LAST))
        assertEquals(parent, store.contentsBuffer().word(c2, CT.PARENT))
        assertEquals(listOf(g1), store.childrenOf(c2))
    }

    // ══════════════════════════════════════════════════════════════════
    //  8. postponeBranch
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun postponeBranchOnlyTouchesElementsInsideTheBranch() {
        val root = probe()
        val store = open(root)
        val ops = ops(store)

        val aRoot = ops.createChild(2, ElementType.TOPIC, "postpone branch A")!!
        val aChild = ops.createChild(aRoot, ElementType.ITEM, "postpone A child")!!
        val bRoot = ops.createChild(2, ElementType.TOPIC, "postpone branch B")!!
        val bChild = ops.createChild(bRoot, ElementType.ITEM, "postpone B child")!!

        assertEquals(1, store.element(aRoot)!!.interval)
        assertEquals(1, store.element(aChild)!!.interval)

        val changed = ops.postponeBranch(aRoot, delayPercent = 50)
        assertTrue(changed > 0, "at least one branch element must be postponed")

        assertTrue(store.element(aRoot)!!.interval > 1, "+16 changed on branch root")
        assertTrue(store.element(aChild)!!.interval > 1, "+16 changed on branch child")

        assertEquals(1, store.element(bRoot)!!.interval, "element outside the branch must not change")
        assertEquals(1, store.element(bChild)!!.interval, "element outside the branch must not change")
    }

    // ══════════════════════════════════════════════════════════════════
    //  9. 事务回滚
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun failedTransactionLeavesEveryCollectionFileByteIdentical() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        assertFailsWith<IllegalArgumentException> {
            store.transaction {
                putTitle(2, "this must be rolled back")
                putTitle(999_999, "invalid slot -> throws")
            }
        }

        assertEquals(before, TestFx.snapshot(root), "a failed transaction must not change any file")
        assertEquals("", store.title(999_999))
        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")
    }
}

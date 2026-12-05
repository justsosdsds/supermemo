package com.supermemo.engine

import com.supermemo.data.ByteIO
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.EI
import com.supermemo.safety.SafetyTestSupport
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 「彻底删除」（物理移除）回归。
 *
 * 破坏性操作必须验证不会把集合改坏：
 *   · 被删槽位从活元素列表里消失
 *   · contents 里对应行标成死行（flags = 1），并从父链摘下
 *   · **删完还能重新加载**、contents 一致性校验通过（最关键的两条）
 *   · 原始母本哈希不变
 */
class PurgeElementTest {

    private val toClean = ArrayList<File>()

    @AfterTest
    fun cleanup() {
        toClean.forEach { runCatching { SafetyTestSupport.cleanup(it) } }
        toClean.clear()
    }

    private fun freshStore(name: String): Pair<File, CollectionStore> {
        SafetyTestSupport.requireMasterAvailable()
        val copy = SafetyTestSupport.freshCopy(name).also { toClean.add(it) }
        val st = CollectionStore(copy.absolutePath)
        assertTrue(st.load(), "集合应当能加载")
        return copy to st
    }

    /** 找一个叶子元素（没有子节点），物理删除它最安全 */
    private fun leaf(store: CollectionStore): Int {
        val v = store.allSlots().firstOrNull { store.childrenOf(it).isEmpty() }
        assertNotNull(v, "需要至少一个叶子元素")
        return v
    }

    // ── 1. 删完槽位不再是活元素 ──────────────────────────────

    @Test
    fun purgeRemovesFromLiveSlots() {
        val (root, st) = freshStore("PURGE")
        val victim = leaf(st)
        val n = st.transaction { purgeElement(victim); 1 }
        assertEquals(1, n)

        val st2 = CollectionStore(root.absolutePath)
        assertTrue(st2.load(), "删完必须还能加载")
        assertFalse(st2.allSlots().contains(victim), "被删槽位不该再出现在活元素列表里")
    }

    // ── 2. contents：从父链摘下 + 标死行 ─────────────────────

    @Test
    fun purgeDetachesFromParentAndMarksDead() {
        val (root, st) = freshStore("PURGEDET")
        val victim = leaf(st)

        val contentsFile = File(root, "info/contents.dat")
        val cb0 = ContentsBuffer(contentsFile.readBytes())
        val parent = cb0.parentOf(victim)
        val siblingsBefore = if (parent > 0) cb0.childrenOf(parent).size else 0

        st.transaction { purgeElement(victim) }

        val cb = ContentsBuffer(contentsFile.readBytes())
        assertTrue(cb.isDeadRow(victim), "contents 行应当标成死行（flags=1）")
        if (parent > 0) {
            assertFalse(cb.childrenOf(parent).contains(victim), "不该还挂在父链上")
            assertEquals(siblingsBefore - 1, cb.childrenOf(parent).size, "父元素子数应当减 1")
        }
    }

    // ── 3. ElementInfo：槽位置空 + 调度清零 ──────────────────

    @Test
    fun purgeFreesSlotInElementInfo() {
        val (root, st) = freshStore("PURGEFREE")
        val victim = leaf(st)
        st.transaction { purgeElement(victim) }

        // 直接读字节确认（不依赖 element() 的过滤逻辑）
        val info = File(root, "info/ElementInfo.dat").readBytes()
        val rows = info.size / com.supermemo.data.EI.SIZE
        assertTrue(victim in 1..rows)
        val rec = info.copyOfRange(
            (victim - 1) * com.supermemo.data.EI.SIZE,
            victim * com.supermemo.data.EI.SIZE
        )
        assertEquals(EI.FREE_TITLE_ID, ByteIO.i32(rec, EI.TITLE_ID), "titleTextId 应当是 -1（空槽）")
        assertEquals(3, ByteIO.u8(rec, EI.STATE), "状态应当是 3（空槽）")
        assertEquals(0, ByteIO.u16(rec, EI.REPS), "reps 应当清零")
        assertEquals(0, ByteIO.u16(rec, EI.INTERVAL), "interval 应当清零")
    }

    // ── 4. 删整棵子树后集合仍然可用（最关键）─────────────────

    @Test
    fun purgeBranchKeepsCollectionConsistent() {
        val (root, st) = freshStore("PURGEBR")
        // 根节点不能删（contents 必须保留根行），挑一个**非根**的有子节点元素
        val rootRow = ContentsBuffer(File(root, "info/contents.dat").readBytes()).rootRow()
        val topic = st.allSlots().firstOrNull { it != rootRow && st.childrenOf(it).isNotEmpty() }
        assertNotNull(topic, "需要一个非根、且有子元素的节点")

        val ops = TreeOps(st, st)
        val n = ops.purge(topic, wholeBranch = true)
        assertTrue(n > 0, "应当删掉至少一个元素，实际=$n")

        val st2 = CollectionStore(root.absolutePath)
        assertTrue(st2.load(), "删掉整棵子树后必须还能加载")

        val cb = ContentsBuffer(File(root, "info/contents.dat").readBytes())
        val rep = cb.verify(skipDeadRows = true)
        assertTrue(rep.ok, "contents 一致性校验必须通过，实际错误=${rep.errors.take(5)}")

        // 被删的槽位一个都不该还在活元素里
        val live = st2.allSlots().toSet()
        assertFalse(live.contains(topic), "被删的根不该还在")
    }

    // ── 5. 母本不得被碰 ──────────────────────────────────────

    @Test
    fun purgeDoesNotTouchMaster() {
        val before = SafetyTestSupport.masterHash()
        val (_, st) = freshStore("PURGEM")
        val victim = leaf(st)
        st.transaction { purgeElement(victim) }
        assertEquals(before, SafetyTestSupport.masterHash(), "母本哈希必须不变")
    }
}

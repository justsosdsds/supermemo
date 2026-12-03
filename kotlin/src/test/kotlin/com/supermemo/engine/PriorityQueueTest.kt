package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * K 模块（优先级与队列管理）单测。
 *
 * 夹具：`TestFx.freshProbe("K_PRIO_*")` —— 每次跑都复制一份**唯一**的 EXTEST 临时副本
 * （`C:\sm19probe\kt_runs\KT_K_PRIO_*_<pid>_<seq>`），所有写操作只落在这份副本上；
 * `C:\supermemo\systems\` 一个字节都不会被碰。
 *
 * EXTEST 基线（2026-12-03 复核，见 ExtestReadTest / PRIORITY_POSTPONE_REPORT.md §2）：
 * ```
 *   ElementInfo.dat  13 条 = 11 活元素（slot 1..11）+ 2 空槽（12/13）
 *   priority.sub = [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]（11 条，队首 = slot 8）
 *   集合第 0 天 = 46348（2026-11-22）
 * ```
 *
 * 覆盖任务书的 8 条要求：
 *   1. `queue()` 对 EXTEST：长度 11、percent 100 → 0、队首 slot 8
 *   2. `SET_POSITION` 移动一个元素 → `priority.sub` 字节正确
 *   3. `MOVE_BEFORE` / `MOVE_AFTER` → 相对位置正确
 *   4. `SPREAD` 把 3 个元素展开到 10%..40% → 百分比单调、相对顺序不变
 *   5. `CHANGE` 相对增减 → 位置变化符合预期（+20 再 −20 回到原队列）
 *   6. `setPending(true)` → 状态改 0、队列 −1；`setPending(false)` → 回到队尾
 *   7. `repairQueue()` 对人为破坏的队列（删一个 / 加一个游离 / 重复）→ 修复正确
 *   8. 事务回滚：块内抛异常 → 集合 SHA-256 不变
 *
 * 另加两条证据：`preview()` 绝对不写盘；`repairQueue()` 对自洽队列不写盘。
 */
class PriorityQueueTest {

    // ══════════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════════

    private class Ctx(val dir: File, val store: CollectionStore, val mgr: DefaultPriorityManager)

    private fun ctx(name: String): Ctx {
        assumeTrue("EXTEST not found at ${TestFx.extest} (read-only fixture)", TestFx.available())
        val dir = TestFx.freshProbe(name)
        val store = CollectionStore.open(dir.path)
        assertNotNull(store, "CollectionStore.open must succeed on the fresh EXTEST copy")
        return Ctx(dir, store, DefaultPriorityManager(store))
    }

    /** EXTEST 的原始队列 */
    private val base = listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1)

    private fun queueIds(c: Ctx): List<Int> = c.mgr.queue().map { it.slot }

    private fun prioritySubBytes(c: Ctx): ByteArray = TestFx.readRel(c.dir, "info/priority.sub")

    // ══════════════════════════════════════════════════════════════════════
    //  1. queue() / entryOf()：EXTEST 基线
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun queueMatchesPrioritySubWithContractPercent() {
        val c = ctx("K_PRIO_QUEUE")
        val q = c.mgr.queue()

        assertEquals(11, q.size, "EXTEST 有 11 个活元素，全部在 priority.sub 里")
        assertEquals(base, q.map { it.slot }, "顺序必须与 priority.sub 逐条一致")
        assertEquals(8, q.first().slot, "队首 = slot 8")
        assertEquals(0, q.first().position, "契约的 position 是 0 基下标")
        assertEquals(100.0, q.first().percent, 1e-9, "契约口径：队首 = 100%")
        assertEquals(0.0, q.last().percent, 1e-9, "契约口径：队尾 = 0%")
        assertEquals(10, q.last().position)

        // 100, 90, 80 … 0（n = 11 → 步长 10）
        val expected = (0..10).map { 100.0 - 10.0 * it }
        for ((i, entry) in q.withIndex()) {
            assertEquals(expected[i], entry.percent, 1e-9, "第 $i 项的百分比")
            if (i > 0) assertTrue(entry.percent < q[i - 1].percent, "百分比必须严格递减")
        }

        // 标题 / 类型来自元素记录本身
        assertEquals("EXTEST", q.first { it.slot == 1 }.title, "slot 1 的标题")
        assertEquals(1, q.first { it.slot == 8 }.type, "slot 8 是 Item")

        // 到期：slot 8（interval 1、首日复习）早于今天；root 是 Concept 不算到期
        assertTrue(q.first { it.slot == 8 }.isDue, "slot 8 应判到期")
        assertFalse(q.first { it.slot == 1 }.isDue, "Concept 根元素不进学习队列，不算到期")

        // entryOf：单条查询；不在队列 / 空槽都返回 null
        val e8 = assertNotNull(c.mgr.entryOf(8))
        assertEquals(0, e8.position)
        assertEquals(100.0, e8.percent, 1e-9)
        assertEquals(0.0, assertNotNull(c.mgr.entryOf(1)).percent, 1e-9)
        assertNull(c.mgr.entryOf(99), "越界槽位返回 null")
        assertNull(c.mgr.entryOf(12), "空槽（titleTextId = -1）返回 null")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. SET_POSITION
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun setPositionMovesElementAndWritesPrioritySubBytes() {
        val c = ctx("K_PRIO_SETPOS")

        // slot 1（队尾）→ 位置 0（队首）
        val affected = c.mgr.applyChange(
            PriorityChange(slots = listOf(1), action = PriorityAction.SET_POSITION, argument = 0)
        )
        assertEquals(1, affected, "只有一个元素在队列里")
        val expected = listOf(1, 8, 9, 10, 11, 7, 6, 5, 3, 4, 2)
        assertEquals(expected, c.store.queue(), "priority.sub 的顺序")
        assertEquals(expected, queueIds(c), "queue() 反映写回后的顺序")

        // 字节级：priority.sub = 4 字节小端 int32 数组
        assertTrue(
            Int32ArrayFile.encode(expected).contentEquals(prioritySubBytes(c)),
            "info/priority.sub 必须逐字节等于 $expected"
        )

        // 刷新后的位置/百分比
        assertEquals(0, assertNotNull(c.mgr.entryOf(1)).position)
        assertEquals(100.0, assertNotNull(c.mgr.entryOf(1)).percent, 1e-9)
        assertEquals(10, assertNotNull(c.mgr.entryOf(2)).position, "被顺移的元素位置 +1")

        // 越界下标夹取：99 → 队尾
        c.mgr.applyChange(PriorityChange(listOf(1), PriorityAction.SET_POSITION, 99))
        assertEquals(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1), c.store.queue(), "越界下标夹到队尾")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. MOVE_BEFORE / MOVE_AFTER
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun moveBeforeAndAfterAreRelativeToTheReferenceSlot() {
        val before = ctx("K_PRIO_MOVE_BEFORE")
        assertEquals(
            1,
            before.mgr.applyChange(
                PriorityChange(listOf(1), PriorityAction.MOVE_BEFORE, argument = 9)
            )
        )
        assertEquals(
            listOf(8, 1, 9, 10, 11, 7, 6, 5, 3, 4, 2),
            before.store.queue(),
            "slot 1 应紧挨在 slot 9 之前"
        )

        val after = ctx("K_PRIO_MOVE_AFTER")
        assertEquals(
            1,
            after.mgr.applyChange(
                PriorityChange(listOf(1), PriorityAction.MOVE_AFTER, argument = 9)
            )
        )
        assertEquals(
            listOf(8, 9, 1, 10, 11, 7, 6, 5, 3, 4, 2),
            after.store.queue(),
            "slot 1 应紧挨在 slot 9 之后"
        )

        // 参照槽位不存在 / 参照就在选中的块里 → 不写盘、返回 0
        val snapshot = TestFx.snapshot(after.dir)
        assertEquals(
            0,
            after.mgr.applyChange(PriorityChange(listOf(1), PriorityAction.MOVE_BEFORE, argument = 99))
        )
        assertEquals(
            0,
            after.mgr.applyChange(PriorityChange(listOf(1), PriorityAction.MOVE_BEFORE, argument = 1))
        )
        assertEquals(snapshot, TestFx.snapshot(after.dir), "参数不成立时一个字节都不写")
    }

    @Test
    fun multiSelectionKeepsRelativeOrderForTopBottomAndPosition() {
        val top = ctx("K_PRIO_MOVE_TOP")
        assertEquals(
            2,
            top.mgr.applyChange(PriorityChange(listOf(4, 2), PriorityAction.MOVE_TO_TOP))
        )
        assertEquals(
            listOf(4, 2, 8, 9, 10, 11, 7, 6, 5, 3, 1),
            top.store.queue(),
            "多选整块移到队首，块内按队列里的原先后（4 在 2 之前，不是入参顺序）"
        )

        val bottom = ctx("K_PRIO_MOVE_BOTTOM")
        assertEquals(
            2,
            bottom.mgr.applyChange(PriorityChange(listOf(9, 8), PriorityAction.MOVE_TO_BOTTOM))
        )
        assertEquals(
            listOf(10, 11, 7, 6, 5, 3, 4, 2, 1, 8, 9),
            bottom.store.queue(),
            "多选整块移到队尾，块内 8 在 9 之前"
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. SPREAD：3 个元素展开到 10%..40%
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun spreadLaysMembersOverTheRangeKeepingTheirOrder() {
        val c = ctx("K_PRIO_SPREAD")
        val slots = listOf(11, 9, 10) // 入参乱序：按队列里的先后（9,10,11）铺开

        val affected = c.mgr.applyChange(
            PriorityChange(
                slots = slots,
                action = PriorityAction.SPREAD,
                spreadFrom = 10.0,
                spreadTo = 40.0
            )
        )
        assertEquals(3, affected)

        val expected = listOf(8, 7, 6, 5, 3, 4, 9, 2, 10, 11, 1)
        assertEquals(expected, c.store.queue())
        assertEquals(expected, queueIds(c))

        // 百分比单调 + 都落在 [10, 40] 区间里
        val q = c.mgr.queue()
        val p9 = q.first { it.slot == 9 }.percent
        val p10 = q.first { it.slot == 10 }.percent
        val p11 = q.first { it.slot == 11 }.percent
        assertEquals(40.0, p9, 1e-9)
        assertEquals(20.0, p10, 1e-9)
        assertEquals(10.0, p11, 1e-9)
        assertTrue(p9 > p10 && p10 > p11, "展开后的百分比必须单调：$p9 / $p10 / $p11")
        for (p in listOf(p9, p10, p11)) assertTrue(p in 10.0..40.0, "百分比 $p 落在 10%..40%")

        // 相对顺序：9 在 10 之前、10 在 11 之前（原版 Spread 保持成员顺序）
        val order = q.map { it.slot }
        assertTrue(order.indexOf(9) < order.indexOf(10) && order.indexOf(10) < order.indexOf(11))
        // 非成员的相对顺序也不动
        assertEquals(listOf(8, 7, 6, 5, 3, 4, 2, 1), order.filter { it !in setOf(9, 10, 11) })
    }

    @Test
    fun spreadPreviewDoesNotTouchTheDisk() {
        val c = ctx("K_PRIO_PREVIEW")
        val change = PriorityChange(
            slots = listOf(9, 10, 11),
            action = PriorityAction.SPREAD,
            spreadFrom = 90.0,
            spreadTo = 10.0
        )
        val snapshot = TestFx.snapshot(c.dir)

        val previewIds = assertNotNull(c.mgr.preview(change), "预览必须算出结果")
        assertEquals(snapshot, TestFx.snapshot(c.dir), "preview() 一个字节都不能写")
        assertEquals(base, c.store.queue(), "预览不改内存里的队列")

        val affected = c.mgr.applyChange(change)
        assertEquals(3, affected)
        assertEquals(previewIds, c.store.queue(), "applyChange 写出的顺序必须与 preview 一致")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. CHANGE：相对增减
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun changeMovesByPercentagePointsAndIsReversible() {
        val c = ctx("K_PRIO_CHANGE")

        // slot 3 原来在 0 基下标 7 = 30%
        assertEquals(30.0, assertNotNull(c.mgr.entryOf(3)).percent, 1e-9)

        // +20 个百分点 → 50% → 0 基下标 5
        assertEquals(
            1,
            c.mgr.applyChange(PriorityChange(listOf(3), PriorityAction.CHANGE, argument = 20))
        )
        assertEquals(
            listOf(8, 9, 10, 11, 7, 3, 6, 5, 4, 2, 1),
            c.store.queue(),
            "slot 3 提到第 6 位（50%）"
        )
        assertEquals(5, assertNotNull(c.mgr.entryOf(3)).position)
        assertEquals(50.0, assertNotNull(c.mgr.entryOf(3)).percent, 1e-9)

        // −20 个百分点 → 回到 30% → 回到原来的第 8 位
        assertEquals(
            1,
            c.mgr.applyChange(PriorityChange(listOf(3), PriorityAction.CHANGE, argument = -20))
        )
        assertEquals(base, c.store.queue(), "+20 再 −20 必须回到原队列")
        assertEquals(30.0, assertNotNull(c.mgr.entryOf(3)).percent, 1e-9)

        // 夹到 100%：队首再 +50 还是队首
        assertEquals(
            1,
            c.mgr.applyChange(PriorityChange(listOf(8), PriorityAction.CHANGE, argument = 50))
        )
        assertEquals(100.0, assertNotNull(c.mgr.entryOf(8)).percent, 1e-9)
        assertEquals(base, c.store.queue(), "已经是 100% 的元素再提高仍是队首")

        // 多选整体增减：整块保持内部顺序
        val multi = ctx("K_PRIO_CHANGE_MULTI")
        assertEquals(
            2,
            multi.mgr.applyChange(PriorityChange(listOf(3, 4), PriorityAction.CHANGE, argument = 50))
        )
        val order = multi.store.queue()
        assertTrue(order.indexOf(3) < order.indexOf(4), "块内 3 仍在 4 之前")
        assertTrue(order.indexOf(3) < base.indexOf(3), "整块确实往前挪了")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. setPending
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun setPendingFlipsStateAndQueueMembership() {
        val c = ctx("K_PRIO_PENDING")
        assertEquals(11, c.mgr.queue().size)
        assertEquals(11, c.mgr.pendingSize())
        assertTrue(c.mgr.pendingSlots().isEmpty())

        // ── 设为 pending：+1 = 0、学习队列 −1（priority.sub 里仍保留位置） ──
        assertTrue(c.mgr.setPending(4, true))
        assertEquals(ElementState.PENDING, c.store.element(4)!!.state, "+1 状态字节必须写成 0")
        assertEquals(10, c.mgr.queue().size, "学习队列 -1")
        assertNull(c.mgr.entryOf(4), "pending 元素不在学习队列视图里")
        assertEquals(listOf(4), c.mgr.pendingSlots())
        assertEquals(1, c.mgr.pendingEntries().size)
        assertEquals(11, c.store.queue().size, "物理上仍是 11 条（putQueueOrder 的成员护栏要求）")
        assertEquals(base, c.store.queue(), "pending 不改 priority.sub 的顺序")

        // ── 取消 pending：+1 = 1、加回队尾 ──
        assertTrue(c.mgr.setPending(4, false))
        assertEquals(ElementState.SCHEDULED, c.store.element(4)!!.state)
        assertEquals(11, c.mgr.queue().size, "学习队列恢复")
        assertEquals(
            listOf(8, 9, 10, 11, 7, 6, 5, 3, 2, 1, 4),
            c.store.queue(),
            "unpending 把元素加到队尾"
        )
        assertEquals(4, c.mgr.queue().last().slot)
        assertEquals(0.0, c.mgr.queue().last().percent, 1e-9)
        assertTrue(c.mgr.pendingSlots().isEmpty())

        // 幂等 / 非法槽位
        assertTrue(c.mgr.setPending(4, false), "已是已排程状态 → 直接返回 true")
        assertFalse(c.mgr.setPending(99, true), "越界槽位返回 false")
        assertFalse(c.mgr.setPending(12, true), "空槽返回 false")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. repairQueue
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun repairQueueFixesMissingAndStrayIds() {
        val c = ctx("K_PRIO_REPAIR")
        val queueFile = File(c.dir, "info/priority.sub")

        // 人为破坏：删掉 slot 1（活元素缺口）+ 塞一个死槽 12（空槽）
        queueFile.writeBytes(
            Int32ArrayFile.encode(listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 12))
        )
        c.store.reloadFromDisk()
        assertEquals(11, c.store.queue().size, "破坏后的队列条数仍 11（1 缺 + 1 多）")
        assertEquals(2, c.mgr.repairQueue(), "修复条数 = 删掉 1 个死槽 + 补上 1 个缺口")
        assertEquals(base, c.store.queue(), "修复后必须是全部活元素的一个排列")
        assertTrue(
            Int32ArrayFile.encode(base).contentEquals(prioritySubBytes(c)),
            "修复结果要真的落盘"
        )

        // 重复项也归位：8 出现两次、1 缺失 → 去重 + 补队尾
        queueFile.writeBytes(Int32ArrayFile.encode(listOf(8, 8, 9, 10, 11, 7, 6, 5, 3, 4, 2)))
        c.store.reloadFromDisk()
        assertEquals(2, c.mgr.repairQueue(), "1 个重复 + 1 个缺口")
        assertEquals(base, c.store.queue())

        // 自洽队列：0 条修复，且一个字节都不写
        val snapshot = TestFx.snapshot(c.dir)
        assertEquals(0, c.mgr.repairQueue())
        assertEquals(snapshot, TestFx.snapshot(c.dir), "队列已自洽时 repairQueue 不写盘")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 事务回滚
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun transactionRollbackLeavesTheCollectionByteIdentical() {
        val c = ctx("K_PRIO_ROLLBACK")
        val snapshot = TestFx.snapshot(c.dir)

        try {
            c.store.transaction {
                putQueueOrder(listOf(2, 1, 8, 9, 10, 11, 7, 6, 5, 3, 4))
                throw IllegalStateException("boom")
            }
            fail("块内抛异常必须让事务失败")
        } catch (e: IllegalStateException) {
            assertEquals("boom", e.message, "异常要原样抛回调用方")
        }

        assertEquals(snapshot, TestFx.snapshot(c.dir), "回滚后整个集合的 SHA-256 必须与事务前一致")
        assertTrue(TestFx.leftovers(c.dir).isEmpty(), "两阶段提交失败不能留下 .tmp / .bak")
        assertEquals(base, c.store.queue(), "内存里的队列也没变")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：百分比 ↔ 下标
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun percentAndPositionAreInverse() {
        val mgr = ctx("K_PRIO_PCT").mgr
        assertEquals(100.0, mgr.percentAt(0, 11), 1e-9)
        assertEquals(0.0, mgr.percentAt(10, 11), 1e-9)
        assertEquals(50.0, mgr.percentAt(5, 11), 1e-9)
        assertEquals(100.0, mgr.percentAt(0, 1), 1e-9, "n = 1 时 percent 固定 100")
        assertEquals(0, mgr.positionForPercent(100.0, 11))
        assertEquals(10, mgr.positionForPercent(0.0, 11))
        assertEquals(5, mgr.positionForPercent(50.0, 11))
        assertEquals(0, mgr.positionForPercent(999.0, 11), "越界百分比夹到 100%")
        assertEquals(10, mgr.positionForPercent(-999.0, 11), "越界百分比夹到 0%")
        for (pos in 0..10) {
            assertEquals(pos, mgr.positionForPercent(mgr.percentAt(pos, 11), 11), "第 $pos 位往返一致")
        }
    }
}

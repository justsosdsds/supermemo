package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.QueueStats
import com.supermemo.core.TreeNode
import com.supermemo.core.TxScope
import kotlin.math.floor

/**
 * 测试用的内存集合（不碰磁盘）。
 *
 * 实现 [CollectionWriter] 的全部读方法 + 一个**直接生效**的 TxScope：
 * 测试只关心「命令写了哪些字段」，所以事务不做回滚模拟（正常路径不抛异常）。
 * 元素记录仍是真实的 118 字节布局，走 [Real6] 编解码 —— 这样测试真的在验证
 * 字节级写法，而不是绕过它。
 */

// ── 118 字节记录的原始写入小工具（文件级，测试与 TxScope 共用） ──────────
private const val RECORD_SIZE = 118

private fun blankRecord(): ByteArray = ByteArray(RECORD_SIZE)

private fun putU16(b: ByteArray, off: Int, v: Int) {
    b[off] = (v and 0xFF).toByte()
    b[off + 1] = ((v ushr 8) and 0xFF).toByte()
}

private fun putI32(b: ByteArray, off: Int, v: Int) {
    for (i in 0..3) b[off + i] = ((v ushr (8 * i)) and 0xFF).toByte()
}

private fun putF64(b: ByteArray, off: Int, v: Double) {
    val bits = java.lang.Double.doubleToLongBits(v)
    for (i in 0..7) b[off + i] = ((bits ushr (8 * i)) and 0xFF).toByte()
}

class FakeCollection(
    val firstDayTdt: Double = 45900.0,
    var todayDayIndex: Int = 0
) : CollectionWriter {

    override val root: String = "fake-collection"
    override val loaded: Boolean = true
    override fun load(): Boolean = true

    /** slot -> 118 字节记录 */
    val records = sortedMapOf<Int, ByteArray>()
    val titles = mutableMapOf<Int, String>()
    val bodies = mutableMapOf<Int, String>()
    val children = mutableMapOf<Int, MutableList<Int>>()
    /** priority.sub 的顺序 */
    val priorityIds = mutableListOf<Int>()
    val historyRows = mutableListOf<HistoryRow>()
    /** slot -> repetitions.dat 的值 */
    val repetitions = mutableMapOf<Int, Int>()
    /** dayIndex(0-based) -> (items, topics) */
    val workload = mutableMapOf<Int, Pair<Int, Int>>()

    var commits = 0
    var nextSlot = 1

    data class HistoryRow(
        val slot: Int,
        val reps: Int,
        val lapses: Int,
        val whenTdt: Double,
        val af: Double,
        val grade: Int,
        val newIntervalMs: Int
    )

    /** 当前时刻（TDateTime）：首日 + todayDayIndex */
    fun nowTdt(): Double = firstDayTdt + todayDayIndex

    // ══════════════════════════════════════════════════════════════════════
    //  造数据
    // ══════════════════════════════════════════════════════════════════════

    companion object {
        const val SIZE = 118
    }

    /**
     * 造一个活元素。
     * @return 槽位
     */
    fun addElement(
        type: Int = ElementType.TOPIC,
        title: String = "element",
        body: String = "",
        af: Double = 1.2,
        interval: Int = 0,
        reps: Int = 0,
        lastRep: Double = firstDayTdt,
        state: Int = if (interval > 0 || reps > 0) ElementState.SCHEDULED else ElementState.PENDING
    ): Int {
        val slot = nextSlot++
        val rec = blankRecord()
        rec[ElementBytes.OFF_TYPE] = type.toByte()
        rec[ElementBytes.OFF_STATE] = state.toByte()
        putI32(rec, ElementBytes.OFF_TITLE_ID, 100 + slot)
        putU16(rec, ElementBytes.OFF_REPS, reps)
        putU16(rec, ElementBytes.OFF_INTERVAL, interval)
        putF64(rec, ElementBytes.OFF_LAST_REP, lastRep)
        Real6.encode(af).copyInto(rec, ElementBytes.OFF_AF)
        Real6.encode(if (interval > 0) 1.0 else 0.0).copyInto(rec, ElementBytes.OFF_RATIO)
        putI32(rec, ElementBytes.OFF_HISTORY_ROW, 0)
        rec[ElementBytes.OFF_FI] = 10
        Real6.encodeOrdinal(10000.0 + slot).copyInto(rec, ElementBytes.OFF_ORDINAL)

        records[slot] = rec
        titles[slot] = title
        bodies[slot] = body
        children.getOrPut(slot) { mutableListOf() }
        priorityIds.add(slot)
        return slot
    }

    // ══════════════════════════════════════════════════════════════════════
    //  CollectionReader
    // ══════════════════════════════════════════════════════════════════════

    override fun element(slot: Int): ElementView? {
        val raw = records[slot] ?: return null
        val f = ElementBytes.read(raw, slot)
        return ElementView(
            slot = slot,
            type = f.type,
            state = f.state,
            title = titles[slot] ?: "",
            body = bodies[slot] ?: "",
            reps = f.reps,
            interval = f.interval,
            af = f.af,
            lastRep = f.lastRep,
            nextRep = f.lastRep + f.interval,
            forgettingIndex = f.forgettingIndex,
            ordinal = f.ordinal,
            isRetired = f.state == ElementState.RETIRED
        )
    }

    override fun allSlots(): List<Int> = records.keys.toList()

    override fun buildTree(rootSlot: Int): TreeNode = treeNode(rootSlot)

    private fun treeNode(slot: Int): TreeNode {
        val v = element(slot)
        return TreeNode(
            slot = slot,
            title = v?.title ?: "",
            type = v?.type ?: ElementType.TOPIC,
            childCount = children[slot]?.size ?: 0,
            children = (children[slot] ?: emptyList()).map { treeNode(it) }
        )
    }

    override fun childrenOf(slot: Int): List<Int> = children[slot] ?: emptyList()

    override fun title(slot: Int): String = titles[slot] ?: ""

    override fun body(slot: Int): String = bodies[slot] ?: ""

    override fun dueSlots(dayNumber: Int): List<Int> =
        priorityIds.filter { s ->
            val v = element(s) ?: return@filter false
            if (v.isTopic || v.isItem) {
                (v.lastRep + v.interval) <= (firstDayTdt + dayNumber - 1) + 1e-9
            } else false
        }

    override fun queue(): List<Int> = priorityIds.toList()

    override fun dayZero(): Double = firstDayTdt

    override fun todayDayIndex(): Int = todayDayIndex

    override fun stats(): QueueStats {
        val live = records.keys
        return QueueStats(
            liveElements = live.size,
            queueLength = priorityIds.size,
            dueTopics = live.count { records[it]?.get(0)?.toInt() == ElementType.TOPIC },
            dueItems = live.count { records[it]?.get(0)?.toInt() == ElementType.ITEM },
            todayBurden = workload[todayDayIndex]?.let { it.first + it.second } ?: 0,
            dayNumber = todayDayIndex + 1
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  CollectionWriter
    // ══════════════════════════════════════════════════════════════════════

    override fun <T> transaction(block: TxScope.() -> T): T {
        val scope = FakeTx(this)
        val result = scope.block()
        commits++
        return result
    }

    /** 读一个元素字段的小工具（测试断言用） */
    fun fields(slot: Int): ElementFields? {
        val raw = records[slot] ?: return null
        return ElementBytes.read(raw, slot)
    }

    fun historyFor(slot: Int): List<HistoryRow> = historyRows.filter { it.slot == slot }

    fun workloadOf(dayIndex: Int): Pair<Int, Int> = workload[dayIndex] ?: (0 to 0)

    // ══════════════════════════════════════════════════════════════════════
    //  TxScope 实现
    // ══════════════════════════════════════════════════════════════════════

    private class FakeTx(private val c: FakeCollection) : TxScope {

        override fun elementBytes(slot: Int): ByteArray? = c.records[slot]?.copyOf()

        override fun putElementBytes(slot: Int, bytes: ByteArray) {
            c.records[slot] = bytes.copyOf()
        }

        override fun createElement(
            parentSlot: Int,
            type: Int,
            title: String,
            body: String,
            af: Double,
            ordinal: Double
        ): Int {
            val slot = c.nextSlot++
            val rec = blankRecord()
            rec[ElementBytes.OFF_TYPE] = type.toByte()
            rec[ElementBytes.OFF_STATE] = ElementState.PENDING.toByte()
            putI32(rec, ElementBytes.OFF_TITLE_ID, 100 + slot)
            putU16(rec, ElementBytes.OFF_REPS, 0)
            putU16(rec, ElementBytes.OFF_INTERVAL, 0)
            putF64(rec, ElementBytes.OFF_LAST_REP, c.nowTdt())
            val afv = if (af > 0.0) af else {
                if (type == ElementType.ITEM) Scheduler.ITEM_AF_DEFAULT else Scheduler.TOPIC_DEFAULT_AF
            }
            Real6.encode(afv).copyInto(rec, ElementBytes.OFF_AF)
            Real6.encode(0.0).copyInto(rec, ElementBytes.OFF_RATIO)
            putI32(rec, ElementBytes.OFF_HISTORY_ROW, 0)
            rec[ElementBytes.OFF_FI] = 10
            val ord = if (ordinal < 0.0) c.records.values.maxOfOrNull {
                Real6.decodeOrdinal(it, ElementBytes.OFF_ORDINAL)
            } ?: 0.0 else ordinal
            val ordValue = if (ordinal < 0.0) ord + 1.0 else ord
            Real6.encodeOrdinal(ordValue).copyInto(rec, ElementBytes.OFF_ORDINAL)

            c.records[slot] = rec
            c.titles[slot] = title
            c.bodies[slot] = body
            c.children.getOrPut(slot) { mutableListOf() }
            // 新元素挂成父元素的最后一个子元素
            if (parentSlot > 0) c.children.getOrPut(parentSlot) { mutableListOf() }.add(slot)
            // 新元素进队列（smpriority.QueueAfterAddingSlot 的语义）
            c.priorityIds.add(slot)
            return slot
        }

        override fun putTitle(slot: Int, title: String) {
            c.titles[slot] = title
        }

        override fun putBody(slot: Int, body: String) {
            c.bodies[slot] = body
        }

        override fun appendHistory(
            slot: Int,
            reps: Int,
            lapses: Int,
            whenTdt: Double,
            af: Double,
            grade: Int,
            newIntervalMs: Int
        ): Int {
            c.historyRows.add(
                FakeCollection.HistoryRow(slot, reps, lapses, whenTdt, af, grade, newIntervalMs)
            )
            return c.historyRows.size
        }

        override fun putSchedule(
            slot: Int,
            reps: Int,
            interval: Int,
            af: Double,
            ratio: Double,
            lastRep: Double,
            lastHistoryRow: Int
        ) {
            val rec = c.records[slot] ?: return
            putU16(rec, ElementBytes.OFF_REPS, reps)
            putU16(rec, ElementBytes.OFF_INTERVAL, interval)
            Real6.encode(af).copyInto(rec, ElementBytes.OFF_AF)
            Real6.encode(ratio).copyInto(rec, ElementBytes.OFF_RATIO)
            putF64(rec, ElementBytes.OFF_LAST_REP, lastRep)
            putI32(rec, ElementBytes.OFF_HISTORY_ROW, lastHistoryRow)
        }

        override fun putState(slot: Int, state: Int) {
            c.records[slot]?.set(ElementBytes.OFF_STATE, state.toByte())
        }

        override fun putRepetitions(slot: Int, value: Int) {
            c.repetitions[slot] = value
        }

        override fun bumpWorkload(dayIndex: Int, delta: Int, type: Int) {
            if (dayIndex < 0 || delta == 0) return
            val (items, topics) = c.workload[dayIndex] ?: (0 to 0)
            c.workload[dayIndex] = if (type == ElementType.ITEM) {
                (items + delta).coerceAtLeast(0) to topics
            } else {
                items to (topics + delta).coerceAtLeast(0)
            }
        }

        override fun moveToQueueTail(slot: Int) {
            c.priorityIds.remove(slot)
            c.priorityIds.add(slot)
        }

        override fun ensureQueueConsistent() {
            val live = c.records.keys.filter { c.records[it] != null }
            c.priorityIds.removeAll { it !in live }
            for (s in live.sorted()) if (s !in c.priorityIds) c.priorityIds.add(s)
        }

        override fun purgeElement(slot: Int) { retireElement(slot) }  // fake：物理删除不实现


        override fun retireElement(slot: Int) {
            putState(slot, ElementState.RETIRED)
        }
    }
}

/** 测试里常用：把 TDateTime 的第 N 天转成集合日号 */
fun dayNumberOf(firstDay: Double, tdt: Double): Int =
    floor(tdt).toInt() - floor(firstDay).toInt() + 1

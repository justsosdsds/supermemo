package com.supermemo.engine

import com.supermemo.core.TxScope
import com.supermemo.data.ByteIO
import com.supermemo.data.CommitResult
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.EI
import com.supermemo.data.ElementTable
import com.supermemo.data.ElementTypeValues
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.NewElementSpec
import com.supermemo.data.QueueOrder
import com.supermemo.data.Real48
import com.supermemo.data.TDateTime
import com.supermemo.data.WorkloadFile
import java.io.File

/**
 * `TxScope` 的实现 —— 一次事务内的所有写操作。
 *
 * 转译来源（逐函数对照）：
 *   createElement   ← smbatchimp.CreateElement（= smwrite.NewElementRecord + InsertAsLastChild
 *                     + smtextreg.AddTextLinked + smcomponwr.BuildBlock/AppendBlock
 *                     + smwrite.QueueAfterAddingSlot）
 *   putTitle        ← uContents.RenameElement（追加新 Text 成员，+2 改指向新成员）
 *   putBody         ← smelwindfmt.FmtWriteBody（追加新 Text 成员，第一个 HTML 组件的
 *                     registryId 改指新成员；组件组长度不变 => 原地覆盖）
 *   appendHistory   ← smsched.BuildHistoryRecord + smelwindlearn.LrnCommitWithHistory
 *   putSchedule     ← smsched.WriteSchedInfo（只动 +12/+16/+28/+34，另加显式 +20/+40）
 *   putState        ← smelwindlearn（+1 状态字节）
 *   putRepetitions  ← smderived.DerivedApplyRepetition
 *   bumpWorkload    ← smderived.DerivedApplyWorkloadDelta
 *   moveToQueueTail ← smcommands.MoveToQueueTail（+ smwrite.QueueAfterAddingSlot 修缺口）
 *   ensureQueueConsistent ← smwrite.QueueAfterAddingSlot
 *   retireElement   ← smelwindlearn.LrnTopicDone（P0_SCHED_WRITEBACK.md §1.1 的 6 字节 diff）
 *
 * 所有改动先落在内存，[commit] 一次两阶段提交；[discard] 丢弃（块抛异常时）。
 */
internal class TxScopeImpl(rootDir: File) : TxScope {

    private val files = TxFiles(rootDir)
    private val text = TxRegistry(files, "Text")

    private var elements: ElementTable? = null
    private var contents: ContentsBuffer? = null
    private var queueIds: MutableList<Int>? = null
    private var workloadBytes: ByteArray? = null
    private var historyBytes: ByteArray? = null
    private var repetitionsBytes: ByteArray? = null
    private var componBytes: ByteArray? = null
    private var dayZeroCache: Double? = null

    // ── 懒加载 ──

    private fun table(): ElementTable {
        elements?.let { return it }
        val t = ElementTable(files.read(P_INFO))
        elements = t
        return t
    }

    private fun cont(): ContentsBuffer {
        contents?.let { return it }
        val c = ContentsBuffer(files.read(P_CONTENTS))
        contents = c
        return c
    }

    private fun queueList(): MutableList<Int> {
        queueIds?.let { return it }
        val q = Int32ArrayFile.parse(files.read(P_QUEUE)).toMutableList()
        queueIds = q
        return q
    }

    private fun workload(): ByteArray {
        workloadBytes?.let { return it }
        val w = files.read(P_WORKLOAD)
        workloadBytes = w
        return w
    }

    private fun history(): ByteArray {
        historyBytes?.let { return it }
        val h = files.read(P_HISTORY)
        historyBytes = h
        return h
    }

    private fun repetitions(): ByteArray {
        repetitionsBytes?.let { return it }
        val r = files.read(P_REPS)
        repetitionsBytes = r
        return r
    }

    private fun compon(): ByteArray {
        componBytes?.let { return it }
        val c = files.read(P_COMPON)
        componBytes = c
        return c
    }

    private fun dayZero(): Double {
        dayZeroCache?.let { return it }
        val first = table().infoOrNull(1)?.lastRep ?: 0.0
        val d = if (first < 1.0) TDateTime.today() else TDateTime.dayOnly(first)
        dayZeroCache = d
        return d
    }

    // ── 回写（把内存状态塞进事务文件层，最后统一提交）──

    private fun storeElements() {
        elements?.let { files.write(P_INFO, it.bytes) }
    }

    private fun storeContents() {
        contents?.let { files.write(P_CONTENTS, it.bytes) }
    }

    private fun storeQueue() {
        queueIds?.let { files.write(P_QUEUE, Int32ArrayFile.encode(it)) }
    }

    private fun storeWorkload() {
        workloadBytes?.let { files.write(P_WORKLOAD, it) }
    }

    private fun storeHistory() {
        historyBytes?.let { files.write(P_HISTORY, it) }
    }

    private fun storeRepetitions() {
        repetitionsBytes?.let { files.write(P_REPS, it) }
    }

    private fun storeCompon() {
        componBytes?.let { files.write(P_COMPON, it) }
    }

    /** 提交（两阶段）。 */
    fun commit(): CommitResult = files.commit()

    /** 丢弃所有内存改动。 */
    fun discard() {
        elements = null
        contents = null
        queueIds = null
        workloadBytes = null
        historyBytes = null
        repetitionsBytes = null
        componBytes = null
        dayZeroCache = null
        files.discard()
    }

    // ══════════════════════════════════════════════════════════════════
    //  TxScope
    // ══════════════════════════════════════════════════════════════════

    override fun elementBytes(slot: Int): ByteArray? {
        val t = table()
        if (slot !in 1..t.rows) return null
        return t.record(slot)
    }

    override fun putElementBytes(slot: Int, bytes: ByteArray) {
        require(bytes.size == EI.SIZE) { "element record must be ${EI.SIZE} bytes, got ${bytes.size}" }
        table().put(slot, bytes.copyOf())
        storeElements()
    }

    /**
     * 新建元素（对应 smbatchimp.CreateElement / smwrite.NewElementRecord + InsertAsLastChild）。
     *
     * 新元素的状态是**干净的未复习状态**（P0_SCHED_WRITEBACK.md，2026-12-03 实测）：
     *   reps = 1、interval = 1、+20 = 现在、+34 = 1.0、+40 = 0、+18 = 1
     * AF 默认按类型（Topic/Concept 1.2、Item 3.92）；ordinal 默认 10000 + 活元素数。
     *
     * @return 新槽位；parentSlot 非法 / 类型非法时返回 0（不改任何东西）
     */
    override fun createElement(
        parentSlot: Int,
        type: Int,
        title: String,
        body: String,
        af: Double,
        ordinal: Double
    ): Int {
        if (type != ElementTypeValues.TOPIC && type != ElementTypeValues.ITEM &&
            type != ElementTypeValues.TASK && type != ElementTypeValues.CONCEPT
        ) {
            return 0
        }
        val t = table()
        if (parentSlot != 0 && !cont().contains(parentSlot)) return 0
        if (parentSlot != 0 && t.rows > 0 && !t.isLive(parentSlot)) return 0

        var slot = t.findFreeSlot()
        if (slot == 0) slot = t.rows + 1

        // 1. 标题先落 Text 池（文本 ID = mem 的一基行号）
        val titleId = text.addText(title, slot)

        // 2. 正文：Text 成员 + 一个 HTML 组件组
        var componPos = EI.NO_COMPON
        if (body.isNotEmpty()) {
            val bodyId = text.addText(body, slot)
            val block = ComponCodec.buildBlock(
                slot,
                listOf(Compon.GEO_SINGLE),
                listOf(bodyId),
                Compon.standardReserved()
            )
            val (data, pos) = ComponCodec.appendBlock(compon(), block)
            componBytes = data
            componPos = pos
            storeCompon()
        }

        // 3. 模板：优先同类型的活元素，其次父元素，最后第 1 条记录
        var tmplSlot = t.firstLiveOfType(type)
        if (tmplSlot == 0) tmplSlot = parentSlot
        if (tmplSlot < 1 || tmplSlot > t.rows) tmplSlot = if (t.rows >= 1) 1 else 0
        val template = if (tmplSlot >= 1) t.record(tmplSlot) else defaultTemplate()

        val rec = ElementTable.newElementRecord(
            t, template,
            NewElementSpec(
                elementType = type,
                titleId = titleId,
                componPos = componPos,
                af = af,
                ordinal = ordinal
            ),
            TDateTime.now()
        )
        t.put(slot, rec)
        storeElements()

        // 4. contents：作为父元素的最后一个子元素插入
        if (parentSlot >= 1) {
            val c = cont()
            c.insertAsLastChild(parentSlot, slot)
            // 复用空槽时原槽位的残留 flags=1 要清掉，否则会被当成「已删除残留」
            c.clearFlags(slot)
            storeContents()
        }

        // 5. priority.sub：新元素必须进队列，否则永远不出现在阅读队列里
        queueIds = QueueOrder.afterAddingSlot(t, queueList(), slot).toMutableList()
        storeQueue()

        return slot
    }

    override fun putTitle(slot: Int, title: String) {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is a free slot (titleId = -1); create the element first" }

        // 追加一个新 Text 成员，再把 +2 指过去（= uContents.RenameElement）。
        // 旧成员一个字节不动：它可能被别的元素共用（EXTEST 里 titleId=3 被 slot3/9 共用）。
        val newId = text.addText(title, slot)
        val rec = t.record(slot)
        ByteIO.putI32(rec, EI.TITLE_ID, newId)
        t.put(slot, rec)
        storeElements()
    }

    override fun putBody(slot: Int, body: String) {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is a free slot (titleId = -1); create the element first" }

        // 追加一个新 Text 成员（= smelwindfmt.FmtWriteBody 第 1 步）
        val newId = text.addText(body, slot)

        val comp = compon()
        if (e.componPos >= 0 && ComponCodec.setFirstHtmlRegistryId(comp, e.componPos, newId)) {
            // 组件组长度不变 => 只改 4 字节（原版就是这么做的）
            componBytes = comp
            storeCompon()
        } else {
            // 元素还没有组件：补一个 HTML 组件组，并把 +6 指向它
            val block = ComponCodec.buildBlock(
                slot,
                listOf(Compon.GEO_SINGLE),
                listOf(newId),
                Compon.standardReserved()
            )
            val (data, pos) = ComponCodec.appendBlock(comp, block)
            componBytes = data
            val rec = t.record(slot)
            ByteIO.putI32(rec, EI.COMPON_POS, pos)
            t.put(slot, rec)
            storeCompon()
            storeElements()
        }
    }

    /**
     * 追加一条历史记录（39 字节）。
     *
     *   +0  i32 **槽位号本身**（不是 titleTextId，也不是 slot+1）
     *   +4  u16 reps        +6 u16 lapses      +8 u16 marker（= 1）
     *   +10 f64 when        +18 6B AF（Real48）
     *   +24 u8  评分/动作码（Item 1..5；Topic Next=10；Done/Forget=11/12）
     *   +25 u16 新间隔×1000
     *   +27 i32 **按元素固定的常量** —— 从模板（该元素上一条历史）继承，绝不写
     *
     * 同一次调用里把元素 +40 指到新行号（原版 LrnCommitWithHistory 就是同一次提交）。
     *
     * @param newIntervalMs 新间隔 × 1000（字段就是这么存的）；越界夹到 0..65535
     * @return 新的行号（1-based）
     */
    override fun appendHistory(
        slot: Int,
        reps: Int,
        lapses: Int,
        whenTdt: Double,
        af: Double,
        grade: Int,
        newIntervalMs: Int
    ): Int {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is a free slot (titleId = -1)" }

        val h = history()
        val rows = h.size / HIST_SIZE
        val template = historyTemplate(h, rows, slot, e.lastHistoryRow)
        val rec = template.copyOf(HIST_SIZE)

        ByteIO.putI32(rec, 0, slot)
        ByteIO.putU16(rec, 4, reps.coerceIn(0, 65535))
        ByteIO.putU16(rec, 6, lapses.coerceIn(0, 65535))
        ByteIO.putU16(rec, 8, 1)
        ByteIO.putF64(rec, 10, whenTdt)
        Real48.encodeInto(rec, 18, af)
        ByteIO.putU8(rec, 24, grade and 0xFF)
        ByteIO.putU16(rec, 25, newIntervalMs.coerceIn(0, 65535))
        // +27 保留模板原字节（同一元素上四种评分的 +27 完全相同，与评分无关）

        val newRow = rows + 1
        historyBytes = ByteIO.concat(h, rec)
        storeHistory()

        val rec2 = t.record(slot)
        ByteIO.putI32(rec2, EI.HISTORY_ROW, newRow)
        t.put(slot, rec2)
        storeElements()
        return newRow
    }

    /**
     * 写调度字段。只动 +12 reps / +16 interval / +28 AF / +34 ratio / +40 历史行号，
     * 以及**显式给出时**的 +20 最后重复时刻。
     *
     * +20 用 `lastRep > 0` 当开关：原版只在「真的重复了一次」时改它，
     * 传 0 表示「别动」（保留元素创建时刻）。
     * lastHistoryRow < 0 表示「别动 +40」。
     *
     * ⚠ 本层**不做** AF / interval 的业务夹取（那是学习模块的公式范围），
     * 只做字段宽度限制：interval 夹到 0..65535，AF 直接编码（Real48 越界才抛）。
     */
    override fun putSchedule(
        slot: Int,
        reps: Int,
        interval: Int,
        af: Double,
        ratio: Double,
        lastRep: Double,
        lastHistoryRow: Int
    ) {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is a free slot (titleId = -1)" }

        val rec = t.record(slot)
        ByteIO.putU16(rec, EI.REPS, reps.coerceIn(0, 65535))
        ByteIO.putU16(rec, EI.INTERVAL, interval.coerceIn(0, 65535))
        Real48.encodeInto(rec, EI.AF, af)
        Real48.encodeInto(rec, EI.RATIO, ratio)
        if (lastRep > 0.0) ByteIO.putF64(rec, EI.LAST_REP, lastRep)
        if (lastHistoryRow >= 0) ByteIO.putI32(rec, EI.HISTORY_ROW, lastHistoryRow)
        t.put(slot, rec)
        storeElements()
    }

    override fun putState(slot: Int, state: Int) {
        val t = table()
        require(slot in 1..t.rows) { "element slot $slot out of range (rows=${t.rows})" }
        val rec = t.record(slot)
        ByteIO.putU8(rec, EI.STATE, state)
        t.put(slot, rec)
        storeElements()
    }

    override fun putRepetitions(slot: Int, value: Int) {
        require(slot >= 1) { "slot must be >= 1, got $slot" }
        val cur = repetitions()
        val need = slot * 4
        var data = cur
        if (data.size < need) data = data.copyOf(need) // 补零
        ByteIO.putI32(data, (slot - 1) * 4, value)
        repetitionsBytes = data
        storeRepetitions()
    }

    /**
     * workload.dat 第 dayIndex 天加减（**0-based**；Item 落 +0，Topic 落 +2）。
     * Concept / Task 不计入 workload（原版只统计 Item 与 Topic）。
     */
    override fun bumpWorkload(dayIndex: Int, delta: Int, type: Int) {
        require(dayIndex >= 0) { "workload day index must be >= 0, got $dayIndex" }
        workloadBytes = WorkloadFile.applyDelta(workload(), dayIndex, delta, type)
        storeWorkload()
    }

    override fun moveToQueueTail(slot: Int) {
        val t = table()
        require(t.isLive(slot)) { "element slot $slot is not live" }
        queueIds = QueueOrder.moveToTail(t, queueList(), slot).toMutableList()
        storeQueue()
    }

    override fun ensureQueueConsistent() {
        queueIds = QueueOrder.afterAddingSlot(table(), queueList(), 0).toMutableList()
        storeQueue()
    }

    /**
     * 标记退役（Topic Done）。P0_SCHED_WRITEBACK.md §1.1 的 6 字节 diff：
     *   +1 = 2、+12 = 0、+16 = 0、+18 = dayIndex(+20)+1、+34 = 6×0（+40 由调用方给）。
     *
     * 队列挪尾与 repetitions.dat = 0 属于学习模块的落盘点，本方法不动（保持单一职责）。
     */
    override fun retireElement(slot: Int) {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is a free slot (titleId = -1)" }

        val rec = t.record(slot)
        ByteIO.putU8(rec, EI.STATE, 2) // 退役 / 忽略
        ByteIO.putU16(rec, EI.REPS, 0)
        ByteIO.putU16(rec, EI.INTERVAL, 0)
        for (i in 0 until Real48.SIZE) rec[EI.RATIO + i] = 0
        val lastRep = ByteIO.f64(rec, EI.LAST_REP)
        ByteIO.putU16(rec, EI.LAST_ACTION, TDateTime.dayIndex(lastRep, dayZero()) + 1)
        t.put(slot, rec)
        storeElements()
    }

    // ── 内部小工具 ──

    /** 空集合（还没有任何记录）时的底稿：只把 +48 Forgetting index 设成默认 10。 */
    private fun defaultTemplate(): ByteArray {
        val rec = ByteArray(EI.SIZE)
        ByteIO.putU8(rec, EI.FORGETTING_INDEX, 10)
        return rec
    }

    /**
     * 历史记录的模板：**该元素自己的**上一条历史（+27 是按元素固定的常量，
     * 绝不能从别的元素抄）；这个元素还没有历史时用全 0 记录。
     */
    private fun historyTemplate(h: ByteArray, rows: Int, slot: Int, lastHistoryRow: Int): ByteArray {
        if (rows == 0) return ByteArray(HIST_SIZE)
        if (lastHistoryRow in 1..rows) {
            val off = (lastHistoryRow - 1) * HIST_SIZE
            if (ByteIO.i32(h, off) == slot) return h.copyOfRange(off, off + HIST_SIZE)
        }
        var i = rows
        while (i >= 1) {
            val off = (i - 1) * HIST_SIZE
            if (ByteIO.i32(h, off) == slot) return h.copyOfRange(off, off + HIST_SIZE)
            i--
        }
        return ByteArray(HIST_SIZE)
    }

    private companion object {
        const val HIST_SIZE = 39

        const val P_INFO = "info/ElementInfo.dat"
        const val P_CONTENTS = "info/contents.dat"
        const val P_COMPON = "info/compon.dat"
        const val P_QUEUE = "info/priority.sub"
        const val P_WORKLOAD = "info/workload.dat"
        const val P_HISTORY = "info/RepetitionHistory.dat"
        const val P_REPS = "info/repetitions.dat"
    }
}

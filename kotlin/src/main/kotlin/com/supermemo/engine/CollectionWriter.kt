package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.TxScope
import com.supermemo.core.TxScope2
import com.supermemo.data.ByteIO
import com.supermemo.data.CommitResult
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.EI
import com.supermemo.data.ElementInfo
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
 * 事务块的完整接收者：阶段 1 的 [TxScope] + 阶段 2 的 [TxScope2]。
 *
 * ⚠ 为什么需要这个接口（而不是直接把 `TxScope2` 当 receiver）：
 * `core/Contracts.kt` 的 `CollectionWriter.transaction` 签名是 `TxScope.() -> T`，
 * 契约已冻结、不能改。`CollectionStore` 于是同时提供两个 `transaction`：
 *   · `override fun transaction(block: TxScope.() -> T)`（接口实现，对调用方隐藏）；
 *   · `fun transaction(block: CollectionTxScope.() -> T)`（具体类型调用走这个）。
 * 这样 `store.transaction { putQueueOrder(...) ; createElement(...) }` 一个块里
 * 两侧方法都能用，同时 `CollectionWriter.transaction { }`（接口静态视图）继续兼容。
 *
 * 实现 = [TxScopeImpl]（内部类）。调用方不要自己造事务对象，只经由
 * [CollectionStore.transaction] 拿。
 */
interface CollectionTxScope : TxScope, TxScope2

/**
 * `CollectionTxScope` 的实现 —— 一次事务内的所有写操作。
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
 * 阶段 2 新增（TxScope2）：
 *   putQueueOrder   ← 整条 priority.sub 写回（SMPWriteQueue 的成员护栏）
 *   putElementHtml  ← smelwindcomp.ElWindWriteComponentsEx 的 WriteBody 分支（**原样**写 .HTM）
 *   putBody         ← smelwindfmt.FmtWriteBody：正文经 BodyToElementHtml 转段落后再写 .HTM
 *   putReadPoint    ← smelwindedit.EdReadPointSet + smcomponwr.SetReadPointInReserved
 *   clearReadPoint  ← smelwindedit.EdReadPointClear
 *   putHighlight    ← smelwindedit.EdWrapSelection 的**降级**形态（见方法注释）
 *   putPostponeCounters ← smautopostpone（+49 / +53）
 *   putOutstanding  ← smoutstanding.WriteCache（三个 .sub）
 *   putOutstandingDay ← smoutstanding.SetCacheDay
 *
 * 所有改动先落在内存，[commit] 一次两阶段提交；[discard] 丢弃（块抛异常时）。
 */
internal class TxScopeImpl(rootDir: File) : CollectionTxScope {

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

    /**
     * 写正文（= smelwindfmt.FmtWriteBody）：
     *   1. 追加一个新 Text 成员（旧成员一个字节不动）；
     *   2. 第一个 HTML 组件的 registryId 指向新成员（组长度不变 => 原地改 4 字节），
     *      元素还没有组件时补一个 HTML 组件组并把 +6 指过去；
     *   3. 同步 `elements/<slot>.HTM`（= ElWindWriteComponentsEx 的 WriteBody 分支）。
     *
     * ⚠ 第 3 步是阶段 2 补的：阶段 1 的 putBody 不写这个镜像文件
     * （KOTLIN_A_DATA_CORE.md §10 第 18 条记录的已知缺口），原版一直会写。
     * 现在 putBody / putHighlight 共用这一条路径。
     */
    override fun putBody(slot: Int, body: String) {
        writeBody(slot, body)
    }

    private fun writeBody(slot: Int, body: String) {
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

        // elements/<slot>.HTM：正文快照（这里做 BodyToElementHtml 的段落转换）
        writeElementHtmlFromBody(slot, body)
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

    /**
     * **物理删除**一个元素（彻底移除，不可恢复）。
     *
     * 落盘点：
     *   1. `info/contents.dat`：先从父链摘下（修好两端指针与计数），再标成死行
     *   2. `info/ElementInfo.dat`：titleTextId = -1（空槽）、state = 3、reps/interval/AF 清零
     *   3. `info/priority.sub`：把该槽位从学习队列里移除
     *
     * 队列那一步失败不会回滚前两步（contents/ElementInfo 已经落盘），
     * 但会抛出去让上层报告 —— 后续可以用 `ensureQueueConsistent()` 修。
     */
    override fun purgeElement(slot: Int) {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "slot $slot is already a free slot (titleId = -1)" }

        // 1) contents：摘下来 + 标死行
        val cb = cont()
        cb.detachRow(slot)
        cb.markRowDead(slot, keepParent = false)
        storeContents()

        // 2) ElementInfo：变成空槽
        val rec = t.record(slot)
        ByteIO.putI32(rec, EI.TITLE_ID, EI.FREE_TITLE_ID)
        ByteIO.putU8(rec, EI.STATE, 3)            // 3 = 空槽
        ByteIO.putU16(rec, EI.REPS, 0)
        ByteIO.putU16(rec, EI.INTERVAL, 0)
        for (i in 0 until Real48.SIZE) rec[EI.RATIO + i] = 0
        t.put(slot, rec)
        storeElements()

        // 3) 队列：移除该槽位
        runCatching {
            val cur = queueIds ?: Int32ArrayFile.parse(files.read(P_QUEUE)).toMutableList()
            if (cur != null) {
                val next = cur.filter { it != slot }
                // 直接写，不走 putQueueOrder 的「长度必须等于活元素数」校验：
                // 此时 ElementInfo 已经少了一个活元素，而队列文件还是老长度，
                // 用 putQueueOrder 会抛；这里按新长度落盘。
                queueIds = next.toMutableList()
                storeQueue()
            }
        }.onFailure { println("[PURGE] 队列更新失败: " + it.message) }
    }

    // ══════════════════════════════════════════════════════════════════
    //  TxScope2（阶段 2 的新写入能力）
    // ══════════════════════════════════════════════════════════════════

    /**
     * 整条队列写回 `info/priority.sub`（= SMPWriteQueue 的成员护栏）。
     *
     * 校验（不通过就抛异常，事务整体回滚）：
     *   · 长度必须 = 活元素数（空槽 / 死槽不占位）；
     *   · 每个 id 必须是活元素；
     *   · 不许重复（三条合起来 = 活元素的一个排列）。
     */
    override fun putQueueOrder(ids: List<Int>) {
        val t = table()
        val live = t.liveCount()
        require(ids.size == live) {
            "queue order must list all $live live elements, got ${ids.size}"
        }
        val seen = HashSet<Int>(ids.size * 2)
        for ((position, id) in ids.withIndex()) {
            require(id in 1..t.rows) {
                "queue position $position refers to slot $id, outside 1..${t.rows}"
            }
            require(!t.isFree(id)) {
                "queue position $position refers to slot $id, which is not a live element"
            }
            require(seen.add(id)) { "queue order lists slot $id more than once" }
        }
        queueIds = ids.toMutableList()
        storeQueue()
    }

    /**
     * 写 `elements/<slot>.HTM`（原版的正文显示快照）—— **原样写入**。
     *
     * 语义按 `core/Contracts2.kt`：传进来是什么就落什么盘（UTF-8），
     * 不做任何段落转换。要「正文 → HTM」的转换请用 [putBody]（它会自己转）。
     * 这样导入模块可以把**已经是 HTML 形态**的正文直接写成快照，不会被二次转换破坏
     * `<P>` 段落（import-export 报告的问题：`<P>a</P></P>\r\n<P><P>b</P>`）。
     * 槽位没有对应文件时直接新建。
     */
    override fun putElementHtml(slot: Int, html: String) {
        liveElement(slot, "putElementHtml")
        writeElementHtmlRaw(slot, html)
    }

    /**
     * 写阅读点（= smelwindedit.EdReadPointSet → smcomponwr.SetReadPointInReserved）。
     *
     * 偏移都在**组件组的参数块**里（组头 11 字节之后、组件之前），不是相对组起点；
     * 字段宽度按 smcompon.pas 的 TSMReadPoint：+23 Scaled(u8) / +24 Start(i32) /
     * +28 Length(u16) / +30 Component(u8) / +35 ScrollTop(i32)。
     * 长度与组件号按原版夹取（Length 夹到 0..65535，Component 夹到 0..255）。
     */
    override fun putReadPoint(slot: Int, start: Int, length: Int, component: Int, scrollTop: Int) {
        require(start >= 0) { "read point start must be >= 0, got $start" }
        writeReadPoint(slot, start, length, component, scrollTop)
    }

    /**
     * 清阅读点：四个数据字段全部置 0，Scaled(+23) 保持原版的 1。
     * （原版 EdReadPointClear 用「Component = 0」表示没有阅读点。）
     */
    override fun clearReadPoint(slot: Int) {
        writeReadPoint(slot, 0, 0, 0, 0)
    }

    /**
     * 高亮写回（降级实现）。
     *
     * ⚠ **已知偏差（行为等价、字节不同）**：原版把高亮存在组件的 **format** 结构里，
     * 我们没有解出 format 的结构。这里退化成「在正文 HTML 里给 [startChar, endChar)
     * 包上 `<SPAN class=highlight>`」，再走和 [putBody] **完全相同**的写回路径：
     * Text 新成员 + 第一个 HTML 组件的 registryId + `elements/<slot>.HTM`。
     * 后果：正文与正文文件里多了 SPAN 标记，组件 format 一个字节不动。
     *
     * 偏移口径 = **可见字符（Unicode 码点）偏移**，与 extract / cloze 一致
     * （只跳过 `<...>` 标签，不折叠空白、不解码实体；标记不会插进标签内部）。
     *
     * @param color 接口兼容保留：原版颜色在 format 里，降级形态没有可写的位置，
     *              当前固定写 `class=highlight`（= 默认黄色高亮），颜色不落盘。
     */
    override fun putHighlight(slot: Int, startChar: Int, endChar: Int, color: String) {
        require(startChar >= 0) { "highlight startChar must be >= 0, got $startChar" }
        val e = liveElement(slot, "putHighlight")
        val bodyId = if (e.componPos >= 0) {
            ComponCodec.firstHtmlRegistryId(compon(), e.componPos)
        } else {
            0
        }
        require(bodyId > 0) { "putHighlight: element $slot has no HTML body component" }
        val body = text.text(bodyId)
        require(body.isNotEmpty()) { "putHighlight: element $slot has an empty body" }
        val marked = Extractor.markSelection(body, startChar, endChar, HIGHLIGHT_CLASS)
        writeBody(slot, marked)
    }

    /**
     * 写推迟计数：元素记录 +49 TotalPostpones / +53 RecentPostpones（i32）。
     * 原版 Auto-postpone 改的就是这两个字段（smautopostpone.pas）。
     */
    override fun putPostponeCounters(slot: Int, total: Int, recent: Int) {
        liveElement(slot, "putPostponeCounters")
        val t = table()
        val rec = t.record(slot)
        ByteIO.putI32(rec, EI.TOTAL_POSTPONES, total)
        ByteIO.putI32(rec, EI.RECENT_POSTPONES, recent)
        t.put(slot, rec)
        storeElements()
    }

    /**
     * 全量写 `info/Outstanding*.sub` 三个文件（= smoutstanding.WriteCache）：
     *   · `OutstandingTopics.sub` = topics
     *   · `OutstandingItems.sub`  = items
     *   · `Outstanding.sub`       = **items ++ topics**（实测顺序：先 items 后 topics）
     * 三个文件同一次两阶段提交（要么全换、要么全不动）。
     */
    override fun putOutstanding(topics: List<Int>, items: List<Int>) {
        requireLiveSlots("putOutstanding topics", topics)
        requireLiveSlots("putOutstanding items", items)
        files.write(P_OUT_TOPICS, Int32ArrayFile.encode(topics))
        files.write(P_OUT_ITEMS, Int32ArrayFile.encode(items))
        files.write(P_OUT_ALL, Int32ArrayFile.encode(items + topics))
    }

    /**
     * 写 `collection.ini` 的 `[Learning] Outstanding day`（= smoutstanding.SetCacheDay）。
     * 字节保真：只替换该键的值，键名大小写与整个文件布局都不动（见 [CollectionIni]）。
     */
    override fun putOutstandingDay(dayIndex: Int) {
        require(dayIndex >= 0) { "outstanding day index must be >= 0, got $dayIndex" }
        files.write(P_INI, CollectionIni.setInteger(files.read(P_INI), "Learning", "Outstanding day", dayIndex))
    }

    // ── 内部小工具 ──

    /** 取活元素记录；越界 / 空槽都抛异常（事务回滚）。 */
    private fun liveElement(slot: Int, what: String): ElementInfo {
        val t = table()
        val e = t.infoOrNull(slot)
            ?: throw IllegalArgumentException("$what: element slot $slot is beyond ElementInfo.dat (rows=${t.rows})")
        require(!e.isFree) { "$what: slot $slot is a free slot (titleId = -1)" }
        return e
    }

    /**
     * `elements/<slot>.HTM`：**原样**写调用方给的 HTML，不做任何转换，UTF-8。
     *
     * ⚠ 2026-12-03 修 bug（import-export 模块报告）：
     *   原来这个方法内部会调 `Extractor.bodyToElementHtml(body)`，
     *   于是 `putElementHtml(slot, html)` 传进来的**已经是 HTM 形态**的字符串
     *   会被再转换一次 —— `<P>` 段落会被破坏成 `<P>a</P></P>\r\n<P><P>b</P>`。
     *
     *   现在职责分开：
     *     · `putBody`        → 传**原始正文**，由它自己先 bodyToElementHtml 再调本方法
     *     · `putElementHtml` → 传**成品 HTML**，本方法原样落盘
     */
    private fun writeElementHtmlRaw(slot: Int, html: String) {
        files.write(P_ELEMENTS + slot + ".HTM", html.toByteArray(Charsets.UTF_8))
    }

    /** 正文 → HTM（走 BodyToElementHtml 的段落转换）。只给 putBody 用。 */
    private fun writeElementHtmlFromBody(slot: Int, body: String) {
        writeElementHtmlRaw(slot, Extractor.bodyToElementHtml(body))
    }

    /**
     * 写参数块里的阅读点（原版 SetReadPointInReserved）：长度不变 => compon.dat 原地覆盖。
     */
    private fun writeReadPoint(slot: Int, start: Int, length: Int, component: Int, scrollTop: Int) {
        val e = liveElement(slot, "putReadPoint")
        require(e.componPos >= 0) {
            "putReadPoint: element $slot has no component group (+6 = -1); write a body first"
        }
        val data = compon().copyOf()
        val group = ComponCodec.parseGroup(data, e.componPos)
            ?: throw IllegalArgumentException(
                "putReadPoint: no parsable component group for element $slot at +6 = ${e.componPos}"
            )
        require(group.skip >= READ_POINT_MIN_RESERVED) {
            "putReadPoint: element $slot has a ${group.skip}-byte parameter block, " +
                "need at least $READ_POINT_MIN_RESERVED"
        }
        val off = group.pos + GROUP_RESERVED_OFF
        ByteIO.putU8(data, off + Compon.RP_SCALED, 1)
        ByteIO.putI32(data, off + Compon.RP_START, start)
        ByteIO.putU16(data, off + Compon.RP_LENGTH, length.coerceIn(0, 0xFFFF))
        ByteIO.putU8(data, off + Compon.RP_COMPONENT, component.coerceIn(0, 0xFF))
        ByteIO.putI32(data, off + Compon.RP_SCROLL, scrollTop)
        componBytes = data
        storeCompon()
    }

    /** 检查一组槽位都是活元素（写 Outstanding*.sub 前的护栏）。 */
    private fun requireLiveSlots(what: String, ids: List<Int>) {
        val t = table()
        for (id in ids) {
            require(id in 1..t.rows && !t.isFree(id)) {
                "$what: slot $id is not a live element (rows=${t.rows})"
            }
        }
    }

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

        /** 组头 11 字节之后的参数块起点（= smelwindedit.SME_GROUP_RES_OFF） */
        const val GROUP_RESERVED_OFF = 11

        /** 参数块至少要有这么多字节才放得下阅读点（= SME_RES_MIN = RP_SCROLL + 4） */
        const val READ_POINT_MIN_RESERVED = 39

        /** 高亮用的 CSS class（降级形态固定写这个） */
        const val HIGHLIGHT_CLASS = "highlight"

        const val P_ELEMENTS = "elements/"
        const val P_INI = "collection.ini"
        const val P_OUT_ALL = "info/Outstanding.sub"
        const val P_OUT_ITEMS = "info/OutstandingItems.sub"
        const val P_OUT_TOPICS = "info/OutstandingTopics.sub"

        const val P_INFO = "info/ElementInfo.dat"
        const val P_CONTENTS = "info/contents.dat"
        const val P_COMPON = "info/compon.dat"
        const val P_QUEUE = "info/priority.sub"
        const val P_WORKLOAD = "info/workload.dat"
        const val P_HISTORY = "info/RepetitionHistory.dat"
        const val P_REPS = "info/repetitions.dat"
    }
}

// ══════════════════════════════════════════════════════════════════════
//  TxScope2 桥：只有 CollectionWriter / TxScope 静态视图的调用方
// ══════════════════════════════════════════════════════════════════════

/**
 * 把 [TxScope] 视图升级成 [TxScope2]。
 *
 * 为什么需要：`CollectionWriter.transaction { }` 的 receiver 静态类型是 `TxScope`
 * （核心契约冻结），看不到阶段 2 的新方法。这几个扩展函数让
 * `writer.transaction { putQueueOrder(ids) }` 在 **engine 包内** 直接可用
 * （同包扩展无需 import；其他包请 `import com.supermemo.engine.putQueueOrder`）。
 *
 * 运行时要求底层事务对象实现了 [TxScope2]（`CollectionStore.transaction` 满足）；
 * 只实现了 [TxScope] 的测试替身调用这些扩展会抛 [UnsupportedOperationException]。
 */
val TxScope.tx2: TxScope2
    get() = this as? TxScope2
        ?: throw UnsupportedOperationException(
            "transaction scope ${this.javaClass.name} does not implement TxScope2"
        )

fun TxScope.putQueueOrder(ids: List<Int>) = tx2.putQueueOrder(ids)

fun TxScope.putElementHtml(slot: Int, html: String) = tx2.putElementHtml(slot, html)

fun TxScope.putReadPoint(slot: Int, start: Int, length: Int, component: Int, scrollTop: Int) =
    tx2.putReadPoint(slot, start, length, component, scrollTop)

fun TxScope.clearReadPoint(slot: Int) = tx2.clearReadPoint(slot)

fun TxScope.putHighlight(slot: Int, startChar: Int, endChar: Int, color: String = "yellow") =
    tx2.putHighlight(slot, startChar, endChar, color)

fun TxScope.putPostponeCounters(slot: Int, total: Int, recent: Int) =
    tx2.putPostponeCounters(slot, total, recent)

fun TxScope.putOutstanding(topics: List<Int>, items: List<Int>) = tx2.putOutstanding(topics, items)

fun TxScope.putOutstandingDay(dayIndex: Int) = tx2.putOutstandingDay(dayIndex)

/**
 * `collection.ini` 的**字节保真**小改器（只改一个整数值）。
 *
 * 为什么不用「读出来重写整个 ini」：原版 `TIniFile.WriteInteger` 会重排 / 丢注释；
 * 阶段 2 的要求是「键名大小写保持原样，只改值，不要重排整个文件」。
 * 实现按 ISO-8859-1（Latin-1）**1:1 往返**，任何 ANSI 字节都原样保留。
 */
internal object CollectionIni {

    private data class Line(val text: String, val eol: String)

    fun setInteger(bytes: ByteArray, section: String, key: String, value: Int): ByteArray {
        val text = String(bytes, Charsets.ISO_8859_1)
        val lines = splitLines(text)
        val eol = if (text.contains("\r\n")) "\r\n" else "\n"
        val valueText = value.toString()

        val secIndex = lines.indexOfFirst { sectionNameOf(it.text)?.equals(section, ignoreCase = true) == true }
        if (secIndex < 0) {
            // 没有这个 section：按 TIniFile 的兜底追加到文件末尾
            if (lines.isNotEmpty() && lines.last().eol.isEmpty()) {
                lines[lines.size - 1] = lines.last().copy(eol = eol)
            }
            lines.add(Line("[$section]", eol))
            lines.add(Line("$key=$valueText", eol))
            return render(lines).toByteArray(Charsets.ISO_8859_1)
        }

        // section 的结束行 = 下一个 section 头（或文件尾）
        var secEnd = lines.size
        for (i in secIndex + 1 until lines.size) {
            if (sectionNameOf(lines[i].text) != null) {
                secEnd = i
                break
            }
        }

        for (i in secIndex + 1 until secEnd) {
            val line = lines[i]
            val eq = line.text.indexOf('=')
            if (eq < 0) continue
            if (!line.text.substring(0, eq).trim().equals(key, ignoreCase = true)) continue
            // 只替换 '=' 之后的值：键名大小写 / 行首排版原样保留
            lines[i] = line.copy(text = line.text.substring(0, eq + 1) + valueText)
            return render(lines).toByteArray(Charsets.ISO_8859_1)
        }

        // 键不存在：插到 section 末尾（保持原有换行风格）
        val insertAt = secEnd
        if (insertAt > 0 && lines[insertAt - 1].eol.isEmpty()) {
            lines[insertAt - 1] = lines[insertAt - 1].copy(eol = eol)
        }
        lines.add(insertAt, Line("$key=$valueText", eol))
        return render(lines).toByteArray(Charsets.ISO_8859_1)
    }

    private fun splitLines(s: String): MutableList<Line> {
        val out = ArrayList<Line>()
        var i = 0
        while (i < s.length) {
            val start = i
            while (i < s.length && s[i] != '\r' && s[i] != '\n') i++
            val body = s.substring(start, i)
            var eol = ""
            if (i < s.length) {
                if (s[i] == '\r' && i + 1 < s.length && s[i + 1] == '\n') {
                    eol = "\r\n"
                    i += 2
                } else {
                    eol = s[i].toString()
                    i += 1
                }
            }
            out.add(Line(body, eol))
        }
        return out
    }

    private fun render(lines: List<Line>): String = buildString {
        for (line in lines) append(line.text).append(line.eol)
    }

    private fun sectionNameOf(line: String): String? {
        val t = line.trim()
        if (t.length < 2 || t[0] != '[' || t[t.length - 1] != ']') return null
        return t.substring(1, t.length - 1).trim()
    }
}

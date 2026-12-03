package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.PriorityEntry
import com.supermemo.core.PriorityManager
import com.supermemo.data.TDateTime
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  DefaultPriorityManager —— `PriorityManager` 的实现（K 模块）
 *  从 smpriority.pas / uPriorityDlg.pas / uSpreadPrioritiesDlg.pas /
 *  uOrderEditor.pas / uSetPendingDlg.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 优先级是什么（PRIORITY_POSTPONE_REPORT.md §3.1） ───────────────────────
 *   `info/priority.sub` = 4 字节小端 int32 数组，元素 id = 槽位号，成员 = 全部活元素。
 *   **优先级就是这张有序表里的位置**，118 字节元素记录里没有优先级字段。
 *   `index 0 = 队首 = 最高优先级`；位置 ↔ 百分比只是线性映射。
 *
 * ── 本实现采用的百分比口径（⚠ 与原版界面显示相反，见下） ────────────────
 *   契约 `PriorityEntry.percent` 的公式是
 *      `percent = 100 × (n − 1 − position) / (n − 1)`（position 是 0 基下标）
 *   ⇒ **队首 = 100%，队尾 = 0%**，n = 1 时固定 100。
 *   原版 `uOrderEditor` / 状态栏显示的是反过来的（队首 0%、队尾 100%，
 *   见 smpriority.pas 的 `SMPQueuePercentOfPosition`），`engine/Priority.kt` 里的
 *   `percentOfPosition` 也是原版口径。**契约优先**：本类对外（`queue()` /
 *   `entryOf()` / `spreadFrom..spreadTo` / `CHANGE` 的增减量）一律用
 *   「队首 = 100%」；内部调用 `Priority.spread`（原版口径）时做 `100 − p` 换算。
 *   两套口径的换算点只有一个私有函数 [toEnginePercent]（契约口径 → 引擎口径）；
 *   反方向不需要换算 —— `percentAt` 直接按契约公式算。
 *
 * ── 六种 PriorityAction 的落位规则 ────────────────────────────────────────
 *   SET_POSITION   slots 作为一个整体落到 argument 指定的 0 基下标（越界夹取）
 *   SPREAD         按 `spreadFrom..spreadTo` 百分比区间展开：**队列里靠前的成员
 *                  拿较高的百分比**（= 更靠前），区间端点无序；非成员相对顺序不动
 *   CHANGE         相对增减：每成员 `新% = 当前% + argument`（夹 0..100），再重新落位
 *   MOVE_BEFORE    整体插到参照槽位（argument）之前
 *   MOVE_AFTER     整体插到参照槽位之后
 *   MOVE_TO_TOP    整体挪到队首
 *   MOVE_TO_BOTTOM 整体挪到队尾
 *   **所有动作都保持被选多选元素之间的相对顺序**（原版行为，`RebuildQueue` 同一算法）。
 *
 * ── CHANGE 的口径说明（与原版 uSpreadPrioritiesDlg 的差异） ───────────────
 *   原版 Modify Priorities 的 `Change (%)` 是**乘数**（Priority=2%、Change=50% → 1%）。
 *   契约把 `argument` 定义成「百分比变化量」的整数，本实现按**百分点的增量**
 *   （`+10` = 提高 10 个百分点）解释：位置本身就是线性百分比，增量语义在
 *   [0,100] 两端仍然单调可控，而乘数语义在 0% / 100% 附近会退化（0 × 任何数 = 0）。
 *   需要原版乘数语义时可直接用 `Priority.change(ids, slots, increase, changePercent, …)`。
 *   报告里记为已知差异。
 *
 * ── 写盘 ─────────────────────────────────────────────────────────────────
 *   `applyChange` / `setPending(false)` / `repairQueue` 都只做**一次**
 *   `putQueueOrder`（= 整条 `priority.sub` 写回），事务块里的其它写（`putState`）
 *   与它在**同一次两阶段提交**里落盘。`TxScope2.putQueueOrder` 的成员护栏要求
 *   `ids` 恰是全部活元素的一个排列（不重、不漏、不含空槽），所以所有写路径
 *   先过一个内存归一化 [normalizedQueue]：丢掉死槽/重复项、缺的活元素按槽位升序补队尾。
 *   归一化本身不额外写盘 —— 与动作合成同一次提交。
 *
 * ── pending 的物理约束（为什么 `queue()` 要过滤 `+1 = 0`） ────────────────
 *   任务书写「pending = 状态改 0 并从队列移除」，但 `putQueueOrder`（以及原版
 *   `SMPWriteQueue`）的成员护栏要求队列 = 全部活元素的排列，pending 元素仍是活元素
 *   （titleTextId ≠ −1），**物理上不能从 priority.sub 删掉**。原版也是这么做的：
 *   `priority.sub` 里本来就包含 pending 元素（REMEMBER_SCHEDULE_QUEUE.md §5.4）。
 *   所以本实现把「从队列移除」落在**视图层**：`queue()` / `entryOf()` 过滤 `+1 = 0`
 *   的元素（它们仍占着 `priority.sub` 里的位置，`rawQueue()` 能看到）；
 *   `setPending(false)` 才真的重排队列（挪到队尾）。
 *
 * ── 已解锁的接口面（UI 用，不在契约里） ─────────────────────────────────
 *   [rawQueue]     priority.sub 原样（含 pending、未归一化）
 *   [pendingSlots] 处于 pending 的槽位
 *   [preview]      算出某次调整**将会写出**的队列，不写盘（Spread 预览用）
 *   [entriesOf]    把任意 id 序列变成条目列表（预览用）
 *   [percentAt] / [positionForPercent] 百分比 ↔ 0 基下标的纯函数
 */
class DefaultPriorityManager(
    private val store: CollectionWriter
) : PriorityManager {

    companion object {
        /** 集合里所有元素都是「不需要学习」时，队列也允许为空 */
        const val MIN_QUEUE_FOR_PERCENT = 1

        /**
         * 便捷入口：打开的集合（`CollectionStore` 已 load）直接交给本类。
         * 与其它模块的 `Xxx.open(...)` 习惯一致。
         */
        fun open(store: CollectionWriter): DefaultPriorityManager = DefaultPriorityManager(store)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  百分比 ↔ 0 基下标（契约口径：队首 = 100%，队尾 = 0%）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * `percent = 100 × (n − 1 − position) / (n − 1)`；n ≤ 1 时固定 100。
     * @param position 0 基下标（`priority.sub` 里的下标）
     * @param total    队列条目数（含 pending）
     */
    fun percentAt(position: Int, total: Int): Double {
        if (total <= MIN_QUEUE_FOR_PERCENT) return 100.0
        val p = position.coerceIn(0, total - 1)
        return 100.0 * (total - 1 - p) / (total - 1)
    }

    /** 百分比 → 0 基下标（四舍五入，越界夹取）；n ≤ 1 时固定 0。 */
    fun positionForPercent(percent: Double, total: Int): Int {
        if (total <= MIN_QUEUE_FOR_PERCENT) return 0
        val pct = percent.coerceIn(0.0, 100.0)
        return ((100.0 - pct) / 100.0 * (total - 1)).roundToInt().coerceIn(0, total - 1)
    }

    /** 契约口径 → 原版口径（`Priority.spread` / `Priority.change` 用） */
    private fun toEnginePercent(uiPercent: Double): Double = 100.0 - uiPercent.coerceIn(0.0, 100.0)

    // ══════════════════════════════════════════════════════════════════════
    //  读：队列 / 单条 / 额外视图
    // ══════════════════════════════════════════════════════════════════════

    /** `priority.sub` 的原始顺序（含 pending 元素，不做归一化） */
    fun rawQueue(): List<Int> = store.queue()

    /** 队列条目数（原版 `uSetPendingDlg` 的 Pending size = `priority.sub` 长度） */
    fun pendingSize(): Int = store.queue().size

    /** 处于 pending（`+1 = 0`）的槽位，按 `priority.sub` 顺序 */
    fun pendingSlots(): List<Int> = store.queue().filter { slot ->
        val e = store.element(slot) ?: return@filter false
        e.state == ElementState.PENDING
    }

    /**
     * 当前队列（按 `priority.sub` 顺序，0 = 队首 = 最高优先级）。
     * pending（`+1 = 0`）元素不列出 —— 它们不参与学习队列（见类注释）。
     */
    override fun queue(): List<PriorityEntry> = entriesOf(store.queue())

    /**
     * pending（`+1 = 0`）元素条目，按 `priority.sub` 顺序。
     * 它们仍占着队列里的位置，只是不在 [queue] 视图里（`uSetPendingDlg` 要显示）。
     */
    fun pendingEntries(): List<PriorityEntry> {
        val ids = store.queue()
        if (ids.isEmpty()) return emptyList()
        val today = store.todayDayIndex()
        val dayZero = store.dayZero()
        val out = ArrayList<PriorityEntry>()
        for ((position, slot) in ids.withIndex()) {
            val e = store.element(slot) ?: continue
            if (e.state != ElementState.PENDING) continue
            out.add(entryOf(e, position, ids.size, today, dayZero))
        }
        return out
    }

    /** 任意槽位的标题（空槽 / 越界返回 ""；pending 元素也能取到） */
    fun titleOf(slot: Int): String = store.title(slot)

    /** 某元素的条目；不在 `priority.sub` / 空槽 / pending 时返回 null */
    override fun entryOf(slot: Int): PriorityEntry? {
        val ids = store.queue()
        val position = ids.indexOf(slot)
        if (position < 0) return null
        val e = store.element(slot) ?: return null
        if (e.state == ElementState.PENDING) return null
        return entryOf(e, position, ids.size)
    }

    /**
     * 把任意 id 序列变成条目列表（预览用；pending 同样被过滤）。
     * 百分比按**给定序列**的 n 计算，所以预览能直接显示「改之后大家会是几 %」。
     */
    fun entriesOf(ids: List<Int>): List<PriorityEntry> {
        if (ids.isEmpty()) return emptyList()
        val today = store.todayDayIndex()
        val dayZero = store.dayZero()
        val out = ArrayList<PriorityEntry>(ids.size)
        for ((position, slot) in ids.withIndex()) {
            val e = store.element(slot) ?: continue
            if (e.state == ElementState.PENDING) continue
            out.add(entryOf(e, position, ids.size, today, dayZero))
        }
        return out
    }

    private fun entryOf(
        e: ElementView,
        position: Int,
        total: Int,
        today: Int = store.todayDayIndex(),
        dayZero: Double = store.dayZero()
    ): PriorityEntry = PriorityEntry(
        slot = e.slot,
        title = e.title,
        type = e.type,
        position = position,
        percent = percentAt(position, total),
        isDue = isDue(e, today, dayZero)
    )

    /**
     * 到期判定：`dayIndex(+20) + interval <= today`（0 基，与
     * `CollectionReader.dueSlots` / workload.dat 同一套日号）。
     *
     * 额外过滤掉「本来就不进学习队列」的元素（`ElementInfo.isQueueable` 同口径）：
     * Concept / Task / 退役（`+1 = 2`）/ 从未排程（reps = 0 且 interval = 0）。
     * 不加这层过滤的话 EXTEST 的根元素（Concept、interval 0）会被判成「到期」，
     * 与 `CollectionStore.dueSlots` / 状态栏的到期数对不上。
     */
    private fun isDue(e: ElementView, today: Int, dayZero: Double): Boolean {
        if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) return false
        if (e.isRetired) return false
        if (e.reps == 0 && e.interval == 0) return false
        val dueDay = TDateTime.dayIndex(e.lastRep, dayZero) + e.interval
        return dueDay <= today
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯计划（不写盘）：applyChange 与 preview 共用
    // ══════════════════════════════════════════════════════════════════════

    private data class Plan(val queue: List<Int>, val affected: Int)

    /**
     * 预览：算出某次调整**将会写出**的队列（不写盘）。
     * @return 写回后的队列（`priority.sub` 的完整排列）；参数不成立时 null
     */
    fun preview(change: PriorityChange): List<Int>? = planOf(change)?.queue

    /**
     * 核心：把一次调整算成新队列。**只读**，不碰磁盘。
     *
     * @return 新队列 + 受影响元素数；参数不成立（没有成员在队列里 / 区间太窄 /
     *         参照槽位不存在）时 null
     */
    private fun planOf(change: PriorityChange): Plan? {
        val ids = normalizedQueue()
        if (ids.isEmpty()) return null
        val n = ids.size

        // 多选：去重 + 只留队列里的；保持队列里的先后（原版 SortMembersByQueuePosition）
        val selected = change.slots.distinct().filter { it in ids }
        if (selected.isEmpty()) return null
        val members = selected.sortedBy { ids.indexOf(it) }
        val m = members.size

        val newQueue: List<Int> = when (change.action) {
            PriorityAction.SET_POSITION -> moveBlock(ids, members, change.argument)

            PriorityAction.MOVE_TO_TOP -> moveBlock(ids, members, 0)

            PriorityAction.MOVE_TO_BOTTOM -> moveBlock(ids, members, n - m)

            PriorityAction.MOVE_BEFORE -> {
                val ref = change.argument
                if (ref !in ids || ref in members) return null
                val rest = ids.filter { it !in members }
                moveBlock(ids, members, rest.indexOf(ref))
            }

            PriorityAction.MOVE_AFTER -> {
                val ref = change.argument
                if (ref !in ids || ref in members) return null
                val rest = ids.filter { it !in members }
                moveBlock(ids, members, rest.indexOf(ref) + 1)
            }

            PriorityAction.SPREAD -> spread(ids, members, change.spreadFrom, change.spreadTo)

            PriorityAction.CHANGE -> changeBy(ids, members, change.argument)
        } ?: return null

        // 不变量：写回前必须仍是全部活元素的一个排列（putQueueOrder 的护栏）
        if (newQueue.size != n) return null
        return Plan(newQueue, m)
    }

    /**
     * 把 [block] 整体插到 0 基下标 [insertIndex] 处（其余元素保持相对顺序）。
     * 多选元素之间的相对顺序不变。
     */
    private fun moveBlock(ids: List<Int>, block: List<Int>, insertIndex: Int): List<Int> {
        val blockSet = block.toHashSet()
        val rest = ids.filter { it !in blockSet }
        val at = insertIndex.coerceIn(0, rest.size)
        val out = ArrayList<Int>(ids.size)
        out.addAll(rest.subList(0, at))
        out.addAll(block)
        out.addAll(rest.subList(at, rest.size))
        return out
    }

    /**
     * SPREAD：把成员按「现在队列里的先后」铺到 [from]..[to] 百分比区间。
     *
     * 契约口径里百分比越大越靠前，所以**第一个成员拿区间上端**、最后一个拿下端
     * （这样多选元素的相对顺序不变）；区间端点无序（10..40 与 40..10 等价）。
     * 落位用原版算法 [Priority.spread]（它吃的是「队首 = 0%」的原版口径）。
     *
     * @return 新队列；区间对 m 个成员太窄（最后一个目标位置超出队尾）时 null
     */
    private fun spread(ids: List<Int>, members: List<Int>, from: Double, to: Double): List<Int>? {
        val uiLo = minOf(from, to).coerceIn(0.0, 100.0)
        val uiHi = maxOf(from, to).coerceIn(0.0, 100.0)
        // 成员 1 拿 uiHi（= 原版口径的最小百分比 = 更靠前）
        return Priority.spread(ids, members, toEnginePercent(uiHi), toEnginePercent(uiLo))
    }

    /**
     * CHANGE：每个成员 `新% = 当前% + delta`（夹 0..100），再按新百分比落位。
     * 成员之间的先后由原队列顺序决定（目标下标强制严格递增）。
     *
     * @return 新队列；结果放不进队列时 null
     */
    private fun changeBy(ids: List<Int>, members: List<Int>, delta: Int): List<Int>? {
        val n = ids.size
        val targets = ArrayList<Int>(members.size)
        for (slot in members) {
            val position = ids.indexOf(slot)
            val pct = (percentAt(position, n) + delta).coerceIn(0.0, 100.0)
            var target = positionForPercent(pct, n)
            if (targets.isNotEmpty() && target <= targets[targets.size - 1]) {
                target = targets[targets.size - 1] + 1 // 同一位置放不下两个成员
            }
            if (target > n - 1) return null
            targets.add(target)
        }
        return rebuildQueue(ids, members, targets)
    }

    /**
     * 把 [members] 依次放到 0 基的 [targets]（严格递增）位置，其余元素保持相对顺序。
     * 与 `Priority.rebuild` / Pascal `RebuildQueue` 同一算法，只是这里用 0 基下标。
     */
    private fun rebuildQueue(ids: List<Int>, members: List<Int>, targets: List<Int>): List<Int>? {
        val m = members.size
        if (m == 0 || targets.size != m) return null
        val memberSet = members.toHashSet()
        val out = ArrayList<Int>(ids.size)
        var mi = 0
        var pos = 0
        for (id in ids) {
            if (id in memberSet) continue
            while (mi < m && targets[mi] == pos) {
                out.add(members[mi])
                mi++
                pos++
            }
            out.add(id)
            pos++
        }
        while (mi < m && targets[mi] == pos) {
            out.add(members[mi])
            mi++
            pos++
        }
        return if (mi == m && out.size == ids.size) out else null
    }

    // ══════════════════════════════════════════════════════════════════════
    //  写：applyChange / setPending / repairQueue
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 批量调整优先级。**一次事务、一次 `putQueueOrder`**。
     *
     * @return 受影响的元素数（真正在队列里、且被这个动作挪动的成员数）；
     *         参数不成立 / 空选择时返回 0（不写盘）
     */
    override fun applyChange(change: PriorityChange): Int {
        val plan = planOf(change) ?: return 0
        writeQueue(plan.queue)
        return plan.affected
    }

    /**
     * 把元素加入 / 移出学习队列（pending 状态）。
     *
     *   pending = true  → `+1 = 0`；元素从 [queue] 视图消失（物理上仍占 `priority.sub`
     *                     的位置，见类注释），不额外重排队列
     *   pending = false → `+1 = 1` + 挪到队尾（一次事务里写 `+1` 与整条 `priority.sub`）
     *
     * 完整语义的「打回 pending」（reps / interval / ratio / +40 全部清零、写
     * `info/intact.dat`）属于学习模块的 `LearningEngine.queue(slot)`，本方法只管
     * 队列成员身份，避免两处重置逻辑漂移。
     *
     * @return false = 槽位不存在 / 空槽；true = 已是目标状态或已写入
     */
    override fun setPending(slot: Int, pending: Boolean): Boolean {
        if (slot < 1) return false
        val e = store.element(slot) ?: return false

        if (pending) {
            // ⚠ 2026-12-03 修：原来只写 +1=0，不重置排程，导致
            //   `CollectionStore.dueSlots` 仍把它算成到期 —— 因为原版的
            //   `IsOutstandingToday`（smoutstanding.pas:384）只按
            //   「reps=0 且 interval=0」排除，状态字节只用来区分
            //   pending / retired 的**文字标签**。
            //
            //   原版「重置为 pending」的真实写法（smcommands.pas:36）：
            //     +1=0、reps=0、interval=0、ratio=0
            //
            //   所以这里必须同时清排程，否则 pending 只是「视图里藏起来」，
            //   学习会话照样会把它排进去。
            if (e.state == ElementState.PENDING && e.reps == 0 && e.interval == 0) {
                return true
            }
            store.transaction {
                putState(slot, ElementState.PENDING)
                putSchedule(
                    slot = slot,
                    reps = 0,
                    interval = 0,
                    af = e.af,              // AF 保留：原版 Remember 也保留 AF
                    ratio = 0.0,
                    lastRep = 0.0,        // 哨兵：0.0 = 不改（保留上次重复时刻）
                    lastHistoryRow = -1   // 哨兵：-1 = 不改（保留历史行号）
                )
            }
            return true
        }

        // unpending：状态 → 已排程 + 给一个初始排程（reps=1/interval=1，
        // 与新建元素一致）+ 挪到队尾。
        //
        // 为什么必须同时给排程：`isQueueable` 要求 `reps/iv` 不全为 0，
        // 只把 +1 改回 1 会让它变成「活元素但永远不在任何队列里」。
        val ids = normalizedQueue()
        val newQueue = ids.filter { it != slot } + slot
        val needSchedule = e.reps == 0 && e.interval == 0
        store.transaction {
            putState(slot, ElementState.SCHEDULED)
            if (needSchedule) {
                putSchedule(
                    slot = slot,
                    reps = 1,
                    interval = 1,
                    af = e.af,
                    ratio = 1.0,
                    lastRep = 0.0,        // 哨兵：0.0 = 不改
                    lastHistoryRow = -1   // 哨兵：-1 = 不改
                )
            }
            putQueueOrder(newQueue)
        }
        return true
    }

    /**
     * 队列自检并修复（对应原版 `RepairQueue`）：
     *   · 死槽 / 越界 / 重复的 id → 删掉
     *   · 活元素里缺的 → 按槽位升序补到队尾
     *   · pending 元素照旧保留（它们是活元素，只是不在 [queue] 视图里）
     *
     * @return 修复条数（删掉的 + 补上的）；0 = 队列本来就自洽（此时不写盘）
     */
    override fun repairQueue(): Int {
        val raw = store.queue()
        val ids = normalizedQueue()
        val live = store.allSlots().toHashSet()

        var fixes = 0
        val kept = HashSet<Int>(raw.size * 2)
        for (id in raw) {
            if (id in live && kept.add(id)) continue
            fixes++ // 死槽 / 越界 / 重复
        }
        fixes += ids.size - kept.size // 缺的活元素（按槽位升序补队尾）
        if (ids != raw) writeQueue(ids)
        return fixes
    }

    /**
     * `priority.sub` 的内存归一化：活元素的一个干净排列。
     *
     * 步骤（与 `QueueOrder.afterAddingSlot` 同口径）：
     *   1. 丢掉不再是活元素的 id（死槽 / 越界）与重复项；
     *   2. 保留其余原顺序；
     *   3. 缺的活元素按槽位升序补到队尾。
     */
    private fun normalizedQueue(): List<Int> {
        val raw = store.queue()
        val liveSlots = store.allSlots()
        val live = liveSlots.toHashSet()
        val out = ArrayList<Int>(live.size)
        val seen = HashSet<Int>(live.size * 2)
        for (id in raw) {
            if (id in live && seen.add(id)) out.add(id)
        }
        for (id in liveSlots) {
            if (seen.add(id)) out.add(id)
        }
        return out
    }

    /** 整条队列写回（一次两阶段提交）；与内存里的顺序相同则不写盘。 */
    private fun writeQueue(ids: List<Int>) {
        if (ids == store.queue()) return
        store.transaction { putQueueOrder(ids) }
    }
}

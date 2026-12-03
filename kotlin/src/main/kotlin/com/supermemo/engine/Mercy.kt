package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.TxScope
import com.supermemo.data.TDateTime
import kotlin.math.floor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Mercy 重排（uMercyForm 25h + uMercyOptions 15h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版语义（`sm19src/units/uMercyForm.pas` 头部 + `uMercyOptions.pas`）：
 * 积压太多时，把一批「已经到期 / 即将到期」的 Topic·Item 摊到未来
 * `Resched` 天里，每天最多复习 `Items` 个，让每天的负担降下来。
 *
 * ── 候选（CollectCandidates）─────────────────────────────────────────────
 * 原版：type ∈ {Topic, Item}、非空槽、`+20` 在 [100, 100000]、且
 * `+20 <= 今天 + 窗口`，窗口 = Resched（勾「考虑未来重复」时 = max(Gather, Resched)）。
 *
 * ⚠ 字段口径的修正（**与 Pascal 复刻不同，报告里单列**）：
 *   `+20` 是**上一次重复时刻**（SCHEDULING_ENGINE_LEDGER.md §字段表、
 *   P0_SCHED_WRITEBACK.md §2 两处实测），下次复习日 = `+20 + interval(+16)`。
 *   uMercyForm.pas 把 `+20` 当「下次复习日」读，又把 `Trunc(Date)` 写进 `+20`
 *   —— 按真实格式那会把「上次重复时间」改成未来，语义就错了。
 *   这里按真实格式来：
 *     · 候选判据 = `dayOf(+20) + interval <= 今天 + 窗口`；
 *     · 分配时**只改 +16**（任务书要求），令 `+20 + 新 interval = 目标日`。
 *   这样「间隔被缩短 → 提前出现」与任务书描述一致。
 *
 * ── 分配（Reschedule）────────────────────────────────────────────────────
 * 受影响的条数 = min(候选数, Items × Resched)。第 i 条（0 基）：
 *     目标日偏移 = i / Items + 1   （1 = 明天）
 *     新 interval = 目标日 - dayOf(+20)，夹 [1, 65535]
 * 与原版「每天 Items 个、铺满 Resched 天」的节奏相同。
 *
 * ── 预览 / 写盘分离 ──────────────────────────────────────────────────────
 * [plan] 是**纯读**：一个字节都不写（模拟模式）。[apply] 才在
 * `CollectionWriter.transaction { }` 里写 `+16`，两阶段提交失败则原文件不动。
 *
 * 原版还会把参数写进设置文件的 [Mercy] 段 —— 那是 uMercyOptions 的职责，
 * 见 `ui/extras/MercyDialog.kt` 的 [MercyWeights] 持久化。
 */
object MercyService {

    /** 原版 `+20` 的合法范围（uMercyForm: `if (next_ < 100) or (next_ > 100000)`）。 */
    const val MIN_LAST_REP = 100.0
    const val MAX_LAST_REP = 100000.0

    /** `+16` 是 Word，写回上界 65535（原版 `Word(Min(newDays, 65535))`）。 */
    const val MAX_INTERVAL = 65535

    /**
     * 重排参数（uMercyForm 的三个输入框 + 一个复选框）。
     *
     * @param itemsPerDay  Resched 期间每天复习几个（原版 `Items`，1..100000）
     * @param reschedDays  重排周期（原版 `Resched`）
     * @param gatherDays   收集周期（原版 `Gather`，只在 considerFuture 时生效）
     */
    data class Params(
        val itemsPerDay: Int = 20,
        val reschedDays: Int = 7,
        val gatherDays: Int = 14,
        val considerFuture: Boolean = false
    ) {
        /** 非法输入按原版 `ReadCount` 的口径还原到合法值（1..100000）。 */
        fun normalized(): Params = Params(
            itemsPerDay = itemsPerDay.coerceIn(1, 100_000),
            reschedDays = reschedDays.coerceIn(1, 100_000),
            gatherDays = gatherDays.coerceIn(1, 100_000),
            considerFuture = considerFuture
        )

        /** 收集窗口：勾「考虑未来重复」时取 max(Gather, Resched)。 */
        val windowDays: Int
            get() {
                val p = normalized()
                return if (p.considerFuture) maxOf(p.gatherDays, p.reschedDays) else p.reschedDays
            }
    }

    /** 一个候选元素（plan 阶段用的只读快照）。 */
    data class Candidate(
        val slot: Int,
        val type: Int,
        /** `+20` 的天号（floor 后的 TDateTime） */
        val lastRepDay: Int,
        /** 原到期日 = lastRepDay + interval */
        val dueDay: Int,
        val interval: Int
    )

    /** 一条重排决定。 */
    data class Entry(
        val slot: Int,
        val type: Int,
        val lastRepDay: Int,
        val oldInterval: Int,
        val oldDueDay: Int,
        /** 目标到期日（相对集合第 0 天的 0 基天号） */
        val newDueDay: Int,
        /** 写回 +16 的新间隔 */
        val newInterval: Int,
        /** 目标日 = 今天 + dayOffset（dayOffset ≥ 1） */
        val dayOffset: Int
    )

    /** 预览里的一天。 */
    data class DayLoad(val dayOffset: Int, val before: Int, val after: Int)

    /**
     * 一份重排计划。[load] 只统计窗口内的 Topic/Item（窗口 = [Params.windowDays] 天），
     * `dayOffset = 0` 表示今天（把逾期都并到今天）。
     */
    data class Plan(
        val today: Double,
        val params: Params,
        val outstanding: Int,
        val affected: Int,
        val candidates: List<Candidate>,
        val entries: List<Entry>,
        val load: List<DayLoad>,
        val skipped: Int,
        val note: String
    ) {
        val maxBefore: Int get() = load.maxOfOrNull { it.before } ?: 0
        val maxAfter: Int get() = load.maxOfOrNull { it.after } ?: 0
        val totalBefore: Int get() = load.sumOf { it.before }
        val totalAfter: Int get() = load.sumOf { it.after }

        /** 计划里实际会被缩短间隔的条数（new < old）。 */
        val shortened: Int get() = entries.count { it.newInterval < it.oldInterval }
        val lengthened: Int get() = entries.count { it.newInterval > it.oldInterval }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  候选
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 「今天该 mercy 哪些元素」——纯读，不写盘。
     *
     * 判据（按集合真实字段口径）：
     *   · 活元素、type = Topic 或 Item、未退役；
     *   · `interval >= 1`（从未排程的 pending 元素不参与，原版注释同义）；
     *   · `+20` 在 [100, 100000]（原版同一范围）；
     *   · `dayOf(+20) + interval <= dayOf(today) + windowDays`。
     *
     * 结果按（到期日, 槽位）升序 —— 和原版按 `ElementInfo.dat` 行号顺序收集后再重排的
     * 结果一致（原版不排序；这里排序只为让预览稳定可测）。
     */
    fun collectCandidates(
        reader: CollectionReader,
        params: Params,
        today: Double = TDateTime.today()
    ): List<Candidate> {
        val p = params.normalized()
        val todayDay = floor(today).toInt()
        val limitDay = todayDay + p.windowDays
        val out = ArrayList<Candidate>()
        for (slot in reader.allSlots()) {
            val e = runCatching { reader.element(slot) }.getOrNull() ?: continue
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            if (e.isRetired) continue
            if (e.interval < 1) continue
            val lastRep = e.lastRep
            if (lastRep < MIN_LAST_REP || lastRep > MAX_LAST_REP) continue
            val lastRepDay = floor(lastRep).toInt()
            val dueDay = lastRepDay + e.interval
            if (dueDay > limitDay) continue
            out += Candidate(slot, e.type, lastRepDay, dueDay, e.interval)
        }
        out.sortWith(compareBy<Candidate> { it.dueDay }.thenBy { it.slot })
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  计划
    // ══════════════════════════════════════════════════════════════════════

    /** 算一份重排计划。**纯读，不写盘**（模拟模式）。 */
    fun plan(
        reader: CollectionReader,
        params: Params,
        today: Double = TDateTime.today()
    ): Plan {
        val p = params.normalized()
        val candidates = collectCandidates(reader, p, today)
        return planFromCandidates(candidates, p, today, reader)
    }

    /**
     * 由候选直接算计划（纯函数，测试与 UI 都可以用）。
     *
     * @param reader 传入时用真实元素表统计窗口负载；传 null 时只按候选统计
     *               （`before` 只数候选，`after` 也只数候选）。
     */
    fun planFromCandidates(
        candidates: List<Candidate>,
        params: Params,
        today: Double = TDateTime.today(),
        reader: CollectionReader? = null
    ): Plan {
        val p = params.normalized()
        val todayDay = floor(today).toInt()
        val outstanding = candidates.size
        val affected = minOf(outstanding, p.itemsPerDay * p.reschedDays)
        val entries = ArrayList<Entry>(affected)
        for ((i, c) in candidates.take(affected).withIndex()) {
            val dayOffset = i / p.itemsPerDay + 1
            val newDueDay = todayDay + dayOffset
            val rawInterval = newDueDay - c.lastRepDay
            val newInterval = rawInterval.coerceIn(1, MAX_INTERVAL)
            entries += Entry(
                slot = c.slot,
                type = c.type,
                lastRepDay = c.lastRepDay,
                oldInterval = c.interval,
                oldDueDay = c.dueDay,
                newDueDay = c.lastRepDay + newInterval,
                newInterval = newInterval,
                dayOffset = dayOffset
            )
        }
        val skipped = outstanding - affected
        val window = p.windowDays
        val load = buildLoad(reader, candidates, entries, todayDay, window)
        val note = buildString {
            append("窗口 ").append(window).append(" 天：候选 ").append(outstanding)
            append("，将重排 ").append(affected)
            if (skipped > 0) append("，超出预算跳过 ").append(skipped)
            append("（每天 ").append(p.itemsPerDay).append(" 个 × ")
            append(p.reschedDays).append(" 天）")
        }
        return Plan(today, p, outstanding, affected, candidates, entries, load, skipped, note)
    }

    /**
     * 窗口内的每日负载 before/after。
     *
     * `dayOffset = 0` 是今天：所有逾期元素都归到今天（与原版 Outstanding 的
     * 「今天该做的」口径一致）。`after` = before 减去被移走的，加上被移入的。
     */
    private fun buildLoad(
        reader: CollectionReader?,
        candidates: List<Candidate>,
        entries: List<Entry>,
        todayDay: Int,
        window: Int
    ): List<DayLoad> {
        val n = window + 1
        val before = IntArray(n)
        if (reader != null) {
            for (slot in reader.allSlots()) {
                val e = runCatching { reader.element(slot) }.getOrNull() ?: continue
                if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
                if (e.isRetired || e.interval < 1) continue
                val lastRep = e.lastRep
                if (lastRep < MIN_LAST_REP || lastRep > MAX_LAST_REP) continue
                val dueOffset = (floor(lastRep).toInt() + e.interval) - todayDay
                if (dueOffset > window) continue
                val idx = dueOffset.coerceAtLeast(0)
                before[idx]++
            }
        } else {
            for (c in candidates) {
                val idx = (c.dueDay - todayDay).coerceIn(0, window)
                before[idx]++
            }
        }
        val after = before.copyOf()
        for (e in entries) {
            val oldIdx = (e.oldDueDay - todayDay).coerceIn(0, window)
            if (after[oldIdx] > 0) after[oldIdx]--
            val newIdx = e.dayOffset.coerceIn(0, window)
            if (newIdx != oldIdx) after[newIdx]++
        }
        return (0..window).map { DayLoad(it, before[it], after[it]) }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  写盘
    // ══════════════════════════════════════════════════════════════════════

    /** 应用一份计划。返回真正写入的元素数。 */
    fun apply(writer: CollectionWriter, plan: Plan): Int = applyEntries(writer, plan.entries)

    /**
     * 只写 `+16`（interval），`+20` 保持原值（见类注释的字段口径修正）。
     *
     * 整个写回在**一个** `transaction { }` 里：任一条记录读失败就跳过，
     * 抛异常则调用方的两阶段提交回滚，磁盘上一个字节都不动。
     */
    fun applyEntries(writer: CollectionWriter, entries: List<Entry>): Int {
        if (entries.isEmpty()) return 0
        var written = 0
        writer.transaction {
            for (e in entries) {
                val raw = elementBytes(e.slot) ?: continue
                if (raw.size < ElementBytes.SIZE) continue
                putU16(raw, ElementBytes.OFF_INTERVAL, e.newInterval)
                putElementBytes(e.slot, raw)
                written++
            }
        }
        return written
    }

    // ── 原始字节小工具（ElementBytes 只有读，没有写） ───────────────────
    private fun putU16(b: ByteArray, off: Int, v: Int) {
        val x = v.coerceIn(0, 0xFFFF)
        b[off] = (x and 0xFF).toByte()
        b[off + 1] = ((x ushr 8) and 0xFF).toByte()
    }
}

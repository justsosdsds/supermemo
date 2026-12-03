package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.DayLoad
import com.supermemo.core.ElementType
import com.supermemo.core.HistoryRow
import com.supermemo.core.PostponeParams
import com.supermemo.core.PostponeStats
import com.supermemo.core.StatsAndWorkload
import com.supermemo.core.StatsSummary
import com.supermemo.data.ElementTable
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TDateTime
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  StatsStore —— [StatsAndWorkload] 的唯一实现（读侧 + Auto-postpone 写回）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 读：直接读集合的文件（`info/` 与 `stats/`），不依赖 CollectionStore 的私有缓存，
 *     这样：① 只读场景不需要打开写事务；② 事务提交后的新字节立刻可见
 *     （本类**不做磁盘缓存**，每个调用都重读；集合规模下这是毫秒级）。
 * 写：[autoPostpone] 且 `simulate = false` 时走 [CollectionWriter.transaction]，
 *     整批推迟是一次两阶段提交 —— 要么全写进去，要么一个字节不动。
 *
 * ── 汇总字段的数据来源（报告里逐条列了为什么这么选） ────────────────────
 * ```
 *   liveElements      ElementInfo.dat 现算（活槽 = titleId ≠ -1）        EXTEST = 11
 *   memorized         stats/memorized.dat 末值（文件缺 → 现算已排程数）  EXTEST = 10
 *   outstanding       现算（与 dueSlots 同口径；stats/outstanding.dat 是
 *                     按需增长的历史数组，EXTEST 只有 2 天 [0,5]，不是今天到期数）
 *   burden/item/topic Workload.burden 现算（先加后取整）                 EXTEST = 6333/1667/4667
 *   retentionPercent  stats/retention.dat 末值 ÷100（**×10000** 缩放）    EXTEST = 90.0
 *   averageInterval   已排程 Topic+Item 的 interval 均值                 EXTEST = 2.5
 * ```
 *
 * ── 写回字段（Auto-postpone，一次两阶段提交） ──────────────────────────
 *   `+16` interval、`+34` ratio(=new/elapsed)、`+49`/`+53` 推迟计数各 +1、
 *   `repetitions.dat`、`workload.dat`，以及推迟后的
 *   `Outstanding{Topics,Items,}.sub` + `collection.ini [Learning] Outstanding day`
 *   —— 与原版 smautopostpone + smoutstanding 的行为对齐。
 *   （2026-12-03 A 补齐了 `TxScope2.putPostponeCounters / putOutstanding / putOutstandingDay`）
 */
class StatsStore(
    /** 集合根目录（含 info/ 与 stats/） */
    val root: String,
    /** 可写句柄；只读汇总可以传 null，`simulate = false` 的推迟必须非空 */
    private val writer: CollectionWriter? = null,
    /** 「现在」的来源；测试可替换成固定 TDateTime */
    private val nowProvider: () -> Double = { TDateTime.now() }
) : StatsAndWorkload {

    // ══════════════════════════════════════════════════════════════════════
    //  原始文件读取（无缓存）
    // ══════════════════════════════════════════════════════════════════════

    private fun readFile(rel: String): ByteArray {
        val f = File(root, rel.replace('/', File.separatorChar))
        if (!f.isFile) return ByteArray(0)
        return runCatching { f.readBytes() }.getOrDefault(ByteArray(0))
    }

    /** info/ElementInfo.dat 整表（文件缺失/长度不整时返回空表，不抛） */
    fun elementTable(): ElementTable {
        val bytes = readFile(P_INFO)
        if (bytes.isEmpty()) return ElementTable(ByteArray(0))
        return runCatching { ElementTable(bytes) }.getOrDefault(ElementTable(ByteArray(0)))
    }

    /** 全部活元素快照（槽位升序） */
    fun schedules(): List<Workload.ElementSchedule> {
        val table = elementTable()
        val out = ArrayList<Workload.ElementSchedule>(table.rows)
        for (slot in table.liveSlots()) {
            val e = table.info(slot) ?: continue
            out.add(
                Workload.ElementSchedule(
                    slot = slot,
                    type = e.elementType,
                    state = e.state,
                    reps = e.reps,
                    interval = e.interval,
                    lastRep = e.lastRep
                )
            )
        }
        return out
    }

    /** info/workload.dat 原始字节 */
    fun workloadBytes(): ByteArray = readFile(P_WORKLOAD)

    /** info/workload.dat 解析（长度不整返回空列表） */
    fun workloadDays(): List<Workload.Day> = Workload.parse(workloadBytes()) ?: emptyList()

    /** info/RepetitionHistory.dat 原始字节 */
    fun historyBytes(): ByteArray = readFile(P_HISTORY)

    /** info/priority.sub 解析 */
    fun queueOrder(): List<Int> = Int32ArrayFile.parse(readFile(P_QUEUE))

    /** stats/<name>.dat 整条序列（缺失 = 空列表） */
    fun statsSeries(name: String): List<Int> =
        Statistics.parseStats(readFile("stats/$name.dat"))

    /** 集合第 0 天（TDateTime）= ElementInfo 第 1 条记录的 +20（取整） */
    fun firstDay(): Double {
        val first = elementTable().infoOrNull(1)?.lastRep ?: 0.0
        return if (first < 1.0) TDateTime.today() else TDateTime.dayOnly(first)
    }

    /** 今天相对首日的 0-based 天数（= workload.dat 下标） */
    fun todayDayIndex(): Int = TDateTime.dayIndex(nowProvider(), firstDay())

    /** 今天的 1-based 集合日号（= 元素 +18 / repetitions.dat 口径） */
    fun todayDayNumber(): Int = todayDayIndex() + 1

    /** 一次操作用的时钟（与 Commands.Clock 同口径） */
    fun clock(): Commands.Clock = Commands.Clock(
        now = nowProvider(),
        firstDay = firstDay(),
        todayDayIndex = todayDayIndex()
    )

    /** Auto-postpone 的全部候选卡（活 Topic/Item；含优先级位置与到期状态） */
    fun cards(clock: Commands.Clock = clock()): List<PostponeService.Card> {
        val table = elementTable()
        val queue = queueOrder()
        val pos = HashMap<Int, Int>(queue.size * 2)
        for (i in queue.indices) {
            val slot = queue[i]
            if (!pos.containsKey(slot)) pos[slot] = i + 1
        }
        val out = ArrayList<PostponeService.Card>()
        for (slot in table.liveSlots()) {
            val e = table.info(slot) ?: continue
            if (e.elementType != ElementType.TOPIC && e.elementType != ElementType.ITEM) continue
            val rec = runCatching { table.record(slot) }.getOrNull() ?: continue
            val card = PostponeService.cardOf(
                bytes = rec,
                slot = slot,
                clock = clock,
                queuePosition = pos[slot] ?: 0,
                todayDayNumber = clock.todayDayNumber
            ) ?: continue
            out.add(card.copy(recentPostpones = e.recentPostpones))
        }
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  StatsAndWorkload
    // ══════════════════════════════════════════════════════════════════════

    override fun summary(): StatsSummary {
        val table = elementTable()
        val schedules = schedules()
        val burden = Statistics.burden(schedules)
        val todayNumber = todayDayNumber()

        val memorizedSeries = statsSeries("memorized")
        val memorized = if (memorizedSeries.isEmpty()) {
            Statistics.scheduledCount(schedules)
        } else {
            Statistics.lastValue(memorizedSeries)
        }

        val retentionSeries = statsSeries("retention")
        val retention = if (retentionSeries.isEmpty()) {
            0.0
        } else {
            Statistics.retentionPercent(retentionSeries)
        }

        return StatsSummary(
            liveElements = table.liveCount(),
            memorized = memorized,
            outstanding = Statistics.outstandingCount(
                schedules, queueOrder(), firstDay(), todayNumber
            ),
            burden = burden.totalBurden,
            itemBurden = burden.itemBurden,
            topicBurden = burden.topicBurden,
            retentionPercent = retention,
            averageInterval = Statistics.averageInterval(schedules)
        )
    }

    /**
     * `info/workload.dat` 的**文件日历窗口**（最多 [days] 条）。
     *
     * ⚠ 语义说明：workload.dat 是从集合第 0 天开始记账的日历表，**不是**
     * "从今天开始的未来 N 天"（EXTEST 只有 9 条、而今天是第 11 天）。所以这个方法
     * 返回的是文件里真实存在的那几条（EXTEST = 9 条，全部落在今天之前）；
     * "未来 N 天"请用 [scheduleForecast]（按元素间隔现算）。
     */
    override fun load(days: Int): List<DayLoad> =
        Statistics.workloadCalendar(workloadBytes(), firstDay(), days)

    override fun historyOf(slot: Int): List<HistoryRow> =
        Statistics.historyOf(Statistics.historyRows(historyBytes()), slot)

    override fun recentHistory(limit: Int): List<HistoryRow> =
        Statistics.recentHistory(Statistics.historyRows(historyBytes()), limit)

    override fun scheduleForecast(days: Int): List<DayLoad> =
        Statistics.forecast(schedules(), firstDay(), nowProvider(), days)

    /**
     * Auto-postpone。
     *
     * `simulate = true` 时**一个字节都不写**：只算 [PostponeService.Plan] 并回传统计，
     * 界面拿 `loadBefore / loadAfter` 画「推平前 / 后」。
     *
     * `simulate = false` 时整批写进**一次**事务：
     * `+16 / +34 / +49 / +53 / repetitions.dat / workload.dat` +
     * `Outstanding*.sub` 与 `[Learning] Outstanding day`（推迟后的当天队列）。
     * 写失败抛异常且回滚，不会留下半套状态。
     */
    override fun autoPostpone(params: PostponeParams): PostponeStats {
        val clock = clock()
        val cards = cards(clock)
        val queueLength = queueOrder().size
        val plans = PostponeService.plan(
            cards = cards,
            params = params,
            todayDayNumber = clock.todayDayNumber,
            queueLength = queueLength,
            jitterSeed = if (params.simulate) null else jitterSeed(clock)
        )
        val newIntervals = PostponeService.newIntervals(plans)

        val burdenBefore = PostponeService.burdenOf(cards, emptyMap())
        val burdenAfter = PostponeService.burdenOf(cards, newIntervals)
        val loadBefore = PostponeService.loadDays(cards, clock.todayDayNumber, clock.firstDay)
        val loadAfter = PostponeService.loadDays(
            cards, clock.todayDayNumber, clock.firstDay,
            newIntervals = newIntervals
        )

        val changed = plans.count { it.changed }
        val maxChange = plans.filter { it.changed }
            .maxOfOrNull { it.newInterval - it.oldInterval } ?: 0
        val eligible = PostponeService.eligibleCount(plans)

        if (!params.simulate) {
            val w = writer ?: throw IllegalStateException(
                "autoPostpone: simulate=false needs an open CollectionWriter (root=$root)"
            )
            val dayCount = Workload.parse(workloadBytes())?.size ?: 0
            // 推迟后的当天到期队列：用「新间隔」重算（原版推迟后会重建三个 .sub 缓存）
            val outstanding = outstandingAfter(plans, clock)
            w.transaction {
                PostponeService.applyToScope(
                    tx = this,
                    plans = plans,
                    clock = clock,
                    workloadDayCount = dayCount,
                    outstanding = outstanding,
                    outstandingDayIndex = clock.todayDayIndex
                )
            }
        }

        return PostponeStats(
            changed = changed,
            total = eligible,
            maxChange = maxChange,
            burdenBefore = burdenBefore,
            burdenAfter = burdenAfter,
            loadBefore = loadBefore,
            loadAfter = loadAfter
        )
    }

    /**
     * 把 [plans] 的新间隔套回元素表，重算「今天到期」的队列
     * （= 推迟之后 `Outstanding*.sub` 应该是什么）。
     */
    fun outstandingAfter(plans: List<PostponeService.Plan>, clock: Commands.Clock): Workload.Outstanding {
        val newIntervals = PostponeService.newIntervals(plans)
        val table = elementTable()
        val schedules = ArrayList<Workload.ElementSchedule>(table.rows)
        for (slot in table.liveSlots()) {
            val e = table.info(slot) ?: continue
            schedules.add(
                Workload.ElementSchedule(
                    slot = slot,
                    type = e.elementType,
                    state = e.state,
                    reps = e.reps,
                    interval = newIntervals[slot] ?: e.interval,
                    lastRep = e.lastRep
                )
            )
        }
        return Workload.rebuildOutstanding(
            schedules, queueOrder(), clock.firstDay, clock.todayDayNumber
        )
    }

    /**
     * 真推迟的抖动种子：按「今天」确定性生成（同一天同一批卡可复现，
     * 换一天会变）。Simulate 不用它。
     */
    private fun jitterSeed(clock: Commands.Clock): Long =
        (clock.todayDayIndex.toLong() * 7919L + 13L) and 0x7FFFFFFFL

    companion object {
        private const val P_INFO = "info/ElementInfo.dat"
        private const val P_WORKLOAD = "info/workload.dat"
        private const val P_HISTORY = "info/RepetitionHistory.dat"
        private const val P_QUEUE = "info/priority.sub"

        /** 打开集合（读 + 可写），失败返回 null */
        @JvmStatic
        fun open(root: String): StatsStore? {
            val store = CollectionStore.open(root) ?: return null
            return StatsStore(store.root, store)
        }

        /** 已有一个写句柄时直接包一层（UI 用这个，避免重复 load） */
        @JvmStatic
        fun create(writer: CollectionWriter): StatsStore = StatsStore(writer.root, writer)

        /** 纯只读（不需要事务）：读汇总 / 历史 / 负载 */
        @JvmStatic
        fun readOnly(root: String): StatsStore = StatsStore(root, null)
    }
}

package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.core.PostponeMode
import com.supermemo.core.PostponeParams
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * G 模块（统计 / 负载预测 / Auto-postpone）单测。
 *
 * 夹具：`TestFx.freshProbe("G_STATS")` —— 每次跑都复制一份**唯一**的 EXTEST 临时副本
 * （`C:\sm19probe\kt_runs\KT_G_STATS_*`），所有写操作只落在这份副本上；
 * `C:\supermemo\systems\` 一个字节都不会被碰。
 *
 * 时钟：固定成 **46359.0 = 2026-12-03**（集合第 0 天 46348 = 2026-11-22 ⇒ todayDayIndex = 11），
 * 这样断言与"测试当天是几号"脱钩。
 *
 * EXTEST 基线（2026-12-03 复核，见 WORKLOAD_QUEUE_REPORT.md §2.2 / §5）：
 * ```
 *   ElementInfo.dat  13 条 = 11 活 + 2 空槽
 *   Item  间隔 1,3,3        → Σ1/iv = 1.666667 → itemburden 1667
 *   Topic 间隔 1,1,1,1,4,4,6 → Σ1/iv = 4.666667 → topicburden 4667
 *   burden = round((1.666667+4.666667)×1000) = 6333    ← 先加后取整
 *   workload.dat 72B = 9 条；第 11 天时除 root 外 10 个全到期
 *   RepetitionHistory.dat 585B = 15 行（11 行非空，slot 2..11）
 * ```
 */
class StatsTest {

    /** 固定"现在"：2026-12-03 00:00（TDateTime） */
    private val fixedNow = 46359.0
    private val firstDay = 46348.0

    private class Ctx(val dir: File, val store: StatsStore)

    private fun ctx(): Ctx {
        assumeTrue("EXTEST not found at ${TestFx.extest} (read-only fixture)", TestFx.available())
        val dir = TestFx.freshProbe("G_STATS")
        val writer = CollectionStore.open(dir.path)
        assertNotNull(writer, "CollectionStore.open must succeed on the fresh copy")
        return Ctx(dir, StatsStore(dir.path, writer) { fixedNow })
    }

    private fun card(
        slot: Int,
        type: Int = ElementType.ITEM,
        reps: Int = 1,
        interval: Int = 10,
        lastRepDayNumber: Int,
        dueDayNumber: Int,
        queuePosition: Int = 0,
        outstanding: Boolean = true
    ) = PostponeService.Card(
        slot = slot,
        type = type,
        reps = reps,
        interval = interval,
        lastRepDayNumber = lastRepDayNumber,
        dueDayNumber = dueDayNumber,
        af = 3.92,
        forgettingIndex = 10,
        recentPostpones = 0,
        queuePosition = queuePosition,
        isOutstanding = outstanding
    )

    // ══════════════════════════════════════════════════════════════════════
    //  1. summary()：与 Pascal 侧逐值对照
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun summaryMatchesThePascalSide() {
        val c = ctx()
        val s = c.store.summary()
        assertEquals(11, s.liveElements, "活元素 = 11（ElementInfo 13 条 - 2 空槽）")
        assertEquals(1667, s.itemBurden, "Item burden（stats/itemburden.dat = 1667）")
        assertEquals(4667, s.topicBurden, "Topic burden（stats/topicburden.dat = 4667）")
        assertEquals(6333, s.burden, "burden = round((Σitem+Σtopic)×1000) = 6333")
        // ⚠ 先加后取整：6334 = 1667 + 4667，而真值是 6333
        assertNotEquals(s.itemBurden + s.topicBurden, s.burden, "burden 必须先加再取整")
        assertEquals(10, s.memorized, "stats/memorized.dat 末值 = 10")
        assertEquals(90.0, s.retentionPercent, 1e-9, "stats/retention.dat = 9000（×10000）→ 90.0")
        assertEquals(2.5, s.averageInterval, 1e-12, "(1+6+3+1+1+1+1+4+4+3)/10")
        assertEquals(10, s.outstanding, "第 11 天：除 root（Concept）外 10 个全到期")
    }

    @Test
    fun statsFilesAreReadWithTheDocumentedScale() {
        val c = ctx()
        val burden = c.store.statsSeries("burden")
        assertEquals(10, burden.size, "40 字节 = 10 天")
        assertEquals(6333, Statistics.lastValue(burden))
        assertEquals(90.0, Statistics.retentionPercent(c.store.statsSeries("retention")), 1e-9)
        assertEquals(10000.0, Statistics.RETENTION_SCALE, 0.0)

        val bytes = File(c.dir, "stats${File.separator}burden.dat").readBytes()
        assertEquals(10, Statistics.parseStats(bytes).size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. load()：workload.dat 文件日历
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun loadReadsNineWorkloadDays() {
        val c = ctx()
        val days = c.store.load(30)
        assertEquals(9, days.size, "EXTEST workload.dat = 72 字节 = 9 天")
        // 文件里的实测值（见 WORKLOAD_QUEUE_REPORT §2.1）
        assertEquals(0, days[0].items)
        assertEquals(0, days[0].topics)
        assertEquals(1, days[1].items)
        assertEquals(4, days[1].topics)
        assertEquals(2, days[3].items)
        assertEquals(2, days[4].topics)
        assertEquals(1, days[6].topics)
        assertEquals(10, days.sumOf { it.total }, "9 天合计 10 个到期元素")
        assertTrue(days[0].date.startsWith("2026-11-22"), "day0 日期 = ${days[0].date}")
        assertEquals(1, days[1].dayIndex, "dayIndex 是 0-based 文件下标")
        // 限制条数
        assertEquals(3, c.store.load(3).size)
    }

    @Test
    fun scheduleForecastPutsTheOverdueBacklogOnToday() {
        val c = ctx()
        val f = c.store.scheduleForecast(30)
        assertEquals(30, f.size)
        assertEquals(10, f[0].total, "第 11 天时 10 个元素全部逾期 → 全落今天")
        assertEquals(0, f[1].total)
        assertEquals(10, f.sumOf { it.total })
        assertTrue(f[0].date.startsWith("2026-12-03"), "今天 = ${f[0].date}")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 复习历史
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun historyRowsCarrySlotAndGrade() {
        val c = ctx()
        val rows = Statistics.historyRows(c.store.historyBytes())
        assertEquals(15, rows.size, "585 字节 = 15 行")
        val nonEmpty = rows.filter { it.slot > 0 }
        assertEquals(11, nonEmpty.size, "其中 11 行非空（slot 2..11）")
        for (r in nonEmpty) {
            assertTrue(r.slot in 1..11, "行 ${r.row}: +0 槽位号 = ${r.slot}")
            assertTrue(r.grade in 1..12, "行 ${r.row}: +24 评分 = ${r.grade}")
            assertTrue(r.whenDate.isNotBlank(), "行 ${r.row}: +10 有日期")
        }
        // 槽位过滤 + 行号保持原文件行号
        val h2 = c.store.historyOf(2)
        assertEquals(2, h2.size, "slot 2 有 2 行（第 3、4 行）")
        assertTrue(h2.all { it.slot == 2 })
        assertEquals(listOf(3, 4), h2.map { it.row })

        // recentHistory 只返回非空行的最后 N 条
        val recent = c.store.recentHistory(5)
        assertEquals(5, recent.size)
        assertTrue(recent.all { it.slot > 0 })
        assertEquals(rows.filter { it.slot > 0 }.takeLast(5), recent)
        // 空行不算
        assertEquals(11, c.store.recentHistory(100).size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. ORIGINAL：逐项对公式
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun originalFormulaStepByStep() {
        // elapsed=10, delay=50% → d0 = Round(15) − 10 = 5
        val a = PostponeService.originalStep(10, 50.0, 100.0, 1, 36500)
        assertEquals(10, a.elapsed)
        assertEquals(5, a.d0)
        assertEquals(10, a.rawDelta, "Round(2×5×√1.0) = 10")
        assertEquals(10, a.delta)
        assertEquals(20, a.newInterval, "new = elapsed + delta")
        assertEquals(2.0, a.ratio, 1e-12, "ratio = new/elapsed")

        // prio 50% → 2×5×√0.5 = 7.071 → 7
        val b = PostponeService.originalStep(10, 50.0, 50.0, 1, 36500)
        assertEquals(5, b.d0)
        assertEquals(7, b.rawDelta)
        assertEquals(17, b.newInterval)

        // prio 0% → delta 被夹到 min
        val z = PostponeService.originalStep(10, 50.0, 0.0, 1, 36500)
        assertEquals(0, z.rawDelta)
        assertEquals(1, z.delta, "delta < min → min")
        assertEquals(11, z.newInterval)

        // 夹的是 delta（不是结果）：max=8 → new = 10 + 8 = 18
        val clamped = PostponeService.originalStep(10, 100.0, 100.0, 1, 8)
        assertEquals(10, clamped.d0, "Round(20) − 10 = 10")
        assertEquals(20, clamped.rawDelta)
        assertEquals(8, clamped.delta, "delta 被夹到 max=8")
        assertEquals(18, clamped.newInterval, "new = elapsed + 夹过的 delta（不是把 new 夹到 8）")

        // min 夹取
        val minClamped = PostponeService.originalStep(6, 0.0, 0.0, 6, 100)
        assertEquals(0, minClamped.d0, "delay 0 → d0 = 0")
        assertEquals(6, minClamped.delta, "delta 被抬到 min=6")
        assertEquals(12, minClamped.newInterval)

        // FPC 的 Round 是「.5 取偶」：5×1.3 = 6.5 → 6（不是 7）
        val tie = PostponeService.originalStep(5, 30.0, 0.0, 1, 36500)
        assertEquals(1, tie.d0, "Round(6.5) − 5 = 6 − 5 = 1（.5 取偶）")
        assertEquals(2L, PostponeService.pascalRound(2.5), "2.5 → 2（取偶）")
        assertEquals(2L, PostponeService.pascalRound(1.5), "1.5 → 2（取偶）")
        assertEquals(4L, PostponeService.pascalRound(3.5), "3.5 → 4（取偶）")
        assertEquals(7L, PostponeService.pascalRound(6.6), "非 .5 时正常四舍五入")
    }

    @Test
    fun originalPlanForOneCard() {
        // 队列第 5 / 共 10 → prio% = 100×4/9 = 44.4444
        val cards = listOf(
            card(3, ElementType.TOPIC, interval = 10, lastRepDayNumber = 90,
                dueDayNumber = 100, queuePosition = 5)
        )
        val params = PostponeParams(
            delayPercent = 50, minInterval = 1, maxInterval = 36500,
            mode = PostponeMode.ORIGINAL, simulate = true
        )
        val plans = PostponeService.plan(cards, params, todayDayNumber = 100, queueLength = 10)
        assertEquals(1, plans.size)
        val p = plans.single()
        assertEquals(PostponeService.Skip.NONE, p.skip, p.reason)
        assertEquals(44.4444, p.prioPercent, 1e-4)
        assertEquals(10, p.elapsed)
        assertEquals(5, p.d0)
        // Round(2×5×√0.444444) = Round(6.6667) = 7
        assertEquals(7, p.deltaDays)
        assertEquals(17, p.newInterval)
        assertEquals(7, p.chosenDay, "new − daysSinceRep = 17 − 10")
        assertTrue(p.changed)
    }

    @Test
    fun originalSkipsAndDilute() {
        val due = card(1, interval = 5, lastRepDayNumber = 95, dueDayNumber = 100, queuePosition = 2)
        val future = card(
            2, interval = 5, lastRepDayNumber = 100, dueDayNumber = 105,
            queuePosition = 1, outstanding = false
        )
        val params = PostponeParams(simulate = true, mode = PostponeMode.ORIGINAL)
        val keepDueOnly = PostponeService.plan(listOf(due, future), params, 100, 2)
        assertEquals(PostponeService.Skip.NOT_DUE, keepDueOnly[1].skip)
        assertTrue(!keepDueOnly[1].changed)

        // dilute = true → 未到期的一起推
        val diluted = PostponeService.plan(listOf(due, future), params.copy(dilute = true), 100, 2)
        assertEquals(PostponeService.Skip.NONE, diluted[1].skip, diluted[1].reason)

        // priorityLimit = 1 → 跳过位置 1
        val limited = PostponeService.plan(
            listOf(due, future), params.copy(priorityLimit = 1), 100, 2
        )
        assertEquals(PostponeService.Skip.PRIORITY_LIMIT, limited[1].skip)

        // 未排程的不推
        val unscheduled = card(3, reps = 0, interval = 0, lastRepDayNumber = 100, dueDayNumber = 100)
        assertEquals(
            PostponeService.Skip.NOT_SCHEDULED,
            PostponeService.plan(listOf(unscheduled), params, 100, 1)[0].skip
        )
        // Concept 不推
        val concept = card(4, type = ElementType.CONCEPT, lastRepDayNumber = 100, dueDayNumber = 100)
        assertEquals(
            PostponeService.Skip.NOT_ITEM_TOPIC,
            PostponeService.plan(listOf(concept), params, 100, 1)[0].skip
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. FSRS：摊平 + 保留率约束 + simulate 不写盘
    // ══════════════════════════════════════════════════════════════════════

    private fun squareSum(days: List<com.supermemo.core.DayLoad>): Double =
        days.sumOf { it.total.toDouble() * it.total.toDouble() }

    @Test
    fun fsrsLevelsTheLoadAndKeepsRetentionConstraint() {
        val today = 100
        val cards = (1..10).map { i ->
            card(i, interval = 10, lastRepDayNumber = today - 10, dueDayNumber = today, queuePosition = i)
        }
        val params = PostponeParams(
            delayPercent = 100, minInterval = 1, maxInterval = 36500,
            mode = PostponeMode.FSRS, simulate = true
        )
        val rMin = 0.8
        val plans = PostponeService.planFsrs(cards, params, today, 10, rMin = rMin)
        assertEquals(10, plans.size)
        assertEquals(10, plans.count { it.changed }, "10 张都推得动")

        val before = PostponeService.loadDays(cards, today, firstDay, 30)
        val after = PostponeService.loadDays(
            cards, today, firstDay, 30, PostponeService.newIntervals(plans)
        )
        assertEquals(10, before[0].total, "推平前 10 张全压在今天")
        assertEquals(10, after.sumOf { it.total })
        assertTrue(after[0].total < before[0].total, "今天应被摊薄")
        assertTrue(squareSum(after) < squareSum(before), "ΣL² 必须下降：${squareSum(before)} → ${squareSum(after)}")

        for (p in plans) {
            val stability = p.oldInterval.toDouble().coerceAtLeast(1.0)
            val r = Priority.fsrsRetrievability(stability, p.chosenDay.toDouble())
            assertTrue(r >= rMin - 1e-12, "slot ${p.slot}: R=${r} < RMin=$rMin（chosenDay=${p.chosenDay}）")
            assertEquals(r, p.retention, 1e-12, "Plan.retention 必须是 R(chosenDay)")
            assertTrue(p.chosenDay in p.d0..p.d0 + 30, "chosenDay 应在约束范围内")
            assertTrue(p.newInterval >= p.oldInterval, "FSRS 只推后不缩短")
        }
    }

    @Test
    fun fsrsRespectsRMinOnTheRealCollection() {
        val c = ctx()
        val params = PostponeParams(
            delayPercent = 100, minInterval = 1, maxInterval = 36500,
            mode = PostponeMode.FSRS, simulate = true
        )
        val clock = c.store.clock()
        val cards = c.store.cards(clock)
        val plans = PostponeService.plan(cards, params, clock.todayDayNumber, c.store.queueOrder().size, rMin = 0.9)
        assertTrue(plans.count { it.changed } > 0, "EXTEST 上总有能推的卡")
        for (p in plans.filter { it.changed }) {
            val stability = p.oldInterval.toDouble().coerceAtLeast(1.0)
            val r = Priority.fsrsRetrievability(stability, p.chosenDay.toDouble())
            assertTrue(r >= 0.9 - 1e-12, "slot ${p.slot}: R=$r < 0.9")
        }
    }

    @Test
    fun simulateWritesNotASingleByte() {
        val c = ctx()
        val before = TestFx.snapshot(c.dir)
        for (mode in listOf(PostponeMode.ORIGINAL, PostponeMode.FSRS)) {
            val stats = c.store.autoPostpone(
                PostponeParams(delayPercent = 50, mode = mode, simulate = true)
            )
            assertTrue(stats.changed > 0, "$mode: 先要有能推的卡，才谈得上「没写盘」")
            assertEquals(
                stats.loadBefore.sumOf { it.total },
                stats.loadAfter.sumOf { it.total },
                "$mode: 推平前后总卡数不变"
            )
            assertEquals(PostponeService.LOAD_DAYS, stats.loadBefore.size)
            assertEquals(PostponeService.LOAD_DAYS, stats.loadAfter.size)
        }
        assertEquals(before, TestFx.snapshot(c.dir), "simulate=true 必须一个字节都不写")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 真写盘：+16 / +34 / +49 / +53 / repetitions / workload / Outstanding
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun applyWritesTheOriginalPostponeFields() {
        val c = ctx()
        val writer = CollectionStore.open(c.dir.path)!!
        val clock = Commands.Clock(now = fixedNow, firstDay = firstDay, todayDayIndex = 11)
        val slot = 3
        val before = writer.info(slot)!!
        assertEquals(6, before.interval)
        val afBefore = before.af
        val repsBefore = before.reps
        val lastRepBefore = before.lastRep
        val actionBefore = before.lastAction
        val historyBefore = before.lastHistoryRow
        assertEquals(listOf(9, 10, 7, 6, 5, 3, 2), c.store.outstandingAfter(emptyList(), clock).topics)

        // 手写一个确定的决策（不走抖动）：6 → 20，elapsed=10 → ratio=2.0
        // 新到期日 = 上次重复日(1) + 20 = 21 > 今天(12) → 它必须从 Outstanding 里消失
        val plan = PostponeService.Plan(
            slot = slot, type = ElementType.TOPIC,
            oldInterval = 6, newInterval = 20,
            elapsed = 10, d0 = 5, deltaDays = 14, chosenDay = 19,
            prioPercent = 70.0, retention = 1.0, changed = true
        )
        val afterOutstanding = c.store.outstandingAfter(listOf(plan), clock)
        assertEquals(9, afterOutstanding.count, "推迟后今天只剩 9 个到期")
        assertEquals(listOf(9, 10, 7, 6, 5, 2), afterOutstanding.topics, "slot3 被推出今天")
        assertEquals(listOf(8, 11, 4), afterOutstanding.items)

        val dayCount = Workload.parse(c.store.workloadBytes())!!.size
        val affected = writer.transaction {
            PostponeService.applyToScope(
                tx = this,
                plans = listOf(plan),
                clock = clock,
                workloadDayCount = dayCount,
                outstanding = afterOutstanding,
                outstandingDayIndex = clock.todayDayIndex
            )
        }
        assertEquals(1, affected)

        val after = writer.info(slot)!!
        assertEquals(20, after.interval, "+16 新 interval")
        assertEquals(2.0, after.ratio, 1e-6, "+34 ratio = new/elapsed")
        assertEquals(repsBefore, after.reps, "+12 reps 不动")
        assertEquals(lastRepBefore, after.lastRep, 0.0, "+20 不动")
        assertEquals(afBefore, after.af, 0.0, "+28 AF 不动")
        assertEquals(actionBefore, after.lastAction, "+18 不动")
        assertEquals(historyBefore, after.lastHistoryRow, "+40 不动（不追加历史）")
        assertEquals(1, after.totalPostpones, "+49 TotalPostpones +1")
        assertEquals(1, after.recentPostpones, "+53 RecentPostpones +1")

        // repetitions.dat[slot-1] = 上次重复日号(1) + 20 = 21
        assertTrue(c.store.workloadDays().isNotEmpty())
        val repBytes = File(c.dir, "info${File.separator}repetitions.dat").readBytes()
        assertEquals(21, readI32(repBytes, (slot - 1) * 4))

        // workload.dat：旧到期日（index 0+6）−1、新到期日（11+20）+1
        val wl = Workload.parse(File(c.dir, "info${File.separator}workload.dat").readBytes())!!
        assertEquals(0, wl[6].topics, "旧到期日 day6 的 topic 被减掉")
        assertEquals(32, wl.size, "新到期日 index 31 → 文件补到 32 条")
        assertEquals(1, wl[31].topics)
        assertEquals(0, wl[31].items)

        // Outstanding 三文件 + collection.ini 缓存日号
        val topics = readI32List(File(c.dir, "info${File.separator}OutstandingTopics.sub"))
        val items = readI32List(File(c.dir, "info${File.separator}OutstandingItems.sub"))
        val all = readI32List(File(c.dir, "info${File.separator}Outstanding.sub"))
        assertEquals(listOf(9, 10, 7, 6, 5, 2), topics)
        assertEquals(listOf(8, 11, 4), items)
        assertEquals(items + topics, all, "Outstanding.sub = items ++ topics")
        val ini = File(c.dir, "collection.ini").readText()
        assertTrue(
            Regex("Outstanding day\\s*=\\s*11").containsMatchIn(ini),
            "collection.ini 的 [Learning] Outstanding day 应变成 11"
        )
    }

    @Test
    fun realAutoPostponeChangesTheCopy() {
        val c = ctx()
        val beforeSnap = TestFx.snapshot(c.dir)
        val beforeIntervals = (1..11).associateWith { c.store.elementTable().info(it)?.interval ?: 0 }
        val preview = c.store.autoPostpone(
            PostponeParams(delayPercent = 50, mode = PostponeMode.ORIGINAL, simulate = true)
        )
        assertTrue(preview.changed > 0)
        assertEquals(beforeSnap, TestFx.snapshot(c.dir), "预览不写盘")

        val real = c.store.autoPostpone(
            PostponeParams(delayPercent = 50, mode = PostponeMode.ORIGINAL, simulate = false)
        )
        assertTrue(real.changed > 0, "真推迟必须真的改了几张")
        val afterSnap = TestFx.snapshot(c.dir)
        assertNotEquals(beforeSnap, afterSnap, "simulate=false 必须写盘")
        assertTrue(afterSnap.containsKey("info${File.separator}ElementInfo.dat"))

        // 重新打开：interval 只增不减，且确实有元素变长
        val reopened = StatsStore(c.dir.path)
        val table = reopened.elementTable()
        var increased = 0
        for (slot in 1..11) {
            val e = table.info(slot) ?: continue
            if (e.elementType != ElementType.ITEM && e.elementType != ElementType.TOPIC) continue
            val old = beforeIntervals[slot] ?: 0
            assertTrue(e.interval >= old, "slot $slot: interval $old -> ${e.interval} 不应缩短")
            if (e.interval > old) increased++
        }
        assertEquals(real.changed, increased, "changed 数 = 真的变长的元素数")
        // 抖动只在真推迟时加，所以真跑出来的 newInterval 与预览可以不同：
        // 这里只断言方向（都变长），逐值由 planOriginal 的单测覆盖。
        assertTrue(real.maxChange > 0)
        assertTrue(real.total in 1..11, "参与决策的卡数 = ${real.total}")
        assertTrue(real.burdenBefore > 0 && real.burdenAfter > 0)
        assertEquals(PostponeService.LOAD_DAYS, real.loadBefore.size)
        assertEquals(PostponeService.LOAD_DAYS, real.loadAfter.size)

        // +49 / +53：每张被推的卡两个计数都 +1（原版 smautopostpone）
        var counters = 0
        for (slot in 1..11) {
            val e = table.info(slot) ?: continue
            if (e.elementType != ElementType.ITEM && e.elementType != ElementType.TOPIC) continue
            if (e.totalPostpones == 1 && e.recentPostpones == 1) counters++
            else assertEquals(0, e.totalPostpones, "slot $slot 没被推时 +49 应为 0")
        }
        assertEquals(real.changed, counters, "+49/+53 只写在被推的卡上")

        // Outstanding 缓存：推迟后当天队列里不该再有被推走的卡
        val afterOutstanding = readI32List(File(c.dir, "info${File.separator}OutstandingTopics.sub")) +
            readI32List(File(c.dir, "info${File.separator}OutstandingItems.sub"))
        assertEquals(10 - real.changed, afterOutstanding.size, "到期队列应减少 changed 个")
        assertTrue(
            Regex("Outstanding day\\s*=\\s*11")
                .containsMatchIn(File(c.dir, "collection.ini").readText()),
            "collection.ini 缓存日号 = 今天（11）"
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 边界
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun boundaryAllDue() {
        val today = 100
        val cards = (1..6).map { i ->
            card(i, interval = 3, lastRepDayNumber = today - 3, dueDayNumber = today, queuePosition = i)
        }
        val params = PostponeParams(delayPercent = 50, minInterval = 1, maxInterval = 50,
            mode = PostponeMode.ORIGINAL, simulate = true)
        val plans = PostponeService.plan(cards, params, today, 6)
        assertEquals(6, PostponeService.eligibleCount(plans))
        assertEquals(6, plans.count { it.changed }, "全部到期时全部可推")
        val before = PostponeService.loadDays(cards, today, firstDay, 30)
        assertEquals(6, before[0].total)
        val after = PostponeService.loadDays(cards, today, firstDay, 30, PostponeService.newIntervals(plans))
        assertTrue(after[0].total < before[0].total, "推平后今天不再堆满")
        assertEquals(6, after.sumOf { it.total })
    }

    @Test
    fun boundarySingleCard() {
        val today = 100
        val cards = listOf(card(1, interval = 10, lastRepDayNumber = 90, dueDayNumber = today, queuePosition = 1))
        val params = PostponeParams(delayPercent = 50, mode = PostponeMode.ORIGINAL, simulate = true)
        // 队列只有 1 个 → prio% = 0 → raw delta = 0 → 夹到 minInterval
        val plans = PostponeService.plan(cards, params, today, 1)
        val p = plans.single()
        assertEquals(0.0, p.prioPercent, 0.0)
        assertEquals(5, p.d0, "elapsed=10, delay=50% → d0 = 15 − 10 = 5")
        assertEquals(1, p.deltaDays, "prio 0% → delta = minInterval = 1")
        assertEquals(11, p.newInterval)
        assertTrue(p.changed)

        // FSRS 单卡同样安全
        val fsrs = PostponeService.planFsrs(
            cards, params.copy(mode = PostponeMode.FSRS, delayPercent = 100), today, 1, rMin = 0.5
        )
        assertEquals(1, fsrs.size)
        assertTrue(fsrs[0].changed)
        assertTrue(fsrs[0].retention >= 0.5 - 1e-12)
    }

    @Test
    fun boundaryRMinVeryHigh() {
        val today = 100
        val cards = (1..5).map { i ->
            card(i, interval = 10, lastRepDayNumber = 90, dueDayNumber = today, queuePosition = i)
        }
        val params = PostponeParams(delayPercent = 100, mode = PostponeMode.FSRS, simulate = true)
        // RMin = 0.999 ⇒ 每卡的 dmaxR 都在 d0 之前 → 无解 → 一张都不动、也不抛
        val plans = PostponeService.planFsrs(cards, params, today, 5, rMin = 0.999)
        assertEquals(0, plans.count { it.changed }, "RMin 极高时没有任何卡能推")
        assertTrue(plans.all { it.skip == PostponeService.Skip.INFEASIBLE })
        assertTrue(plans.none { it.changed })

        // RMin 边界值本身也不炸
        for (r in listOf(0.0, 0.5, 0.9, 0.99, 1.0)) {
            val p = PostponeService.planFsrs(cards, params, today, 5, rMin = r)
            assertEquals(5, p.size, "rMin=$r")
        }
        // fsrsMaxDays 的单调性 + 二分正确性（R(S,S) = 0.9 恰好落在边界上，留 1 天容差）
        val s = 10.0
        val d90 = PostponeService.fsrsMaxDays(s, 0.9)
        assertTrue(d90 in 9..11, "S=10 时 R(d)≥0.9 的最大 d 应当 ≈ 10：$d90")
        assertTrue(PostponeService.retrievability(d90.toDouble(), s) >= 0.9 - 1e-12)
        assertTrue(PostponeService.retrievability(d90 + 3.0, s) < 0.9, "dmax 之后必须不满足")
        assertTrue(PostponeService.fsrsMaxDays(s, 0.99) < d90)
        assertEquals(0, PostponeService.fsrsMaxDays(s, 1.0))
    }

    @Test
    fun burdenOfShowsTheLevelingEffect() {
        val cards = listOf(
            card(1, interval = 10, lastRepDayNumber = 90, dueDayNumber = 100),
            card(2, interval = 10, lastRepDayNumber = 90, dueDayNumber = 100)
        )
        assertEquals(200, PostponeService.burdenOf(cards, emptyMap()), "Σ1/10 ×1000 ×2 = 200")
        assertEquals(100, PostponeService.burdenOf(cards, mapOf(1 to 20, 2 to 20)))
    }

    // ── 小工具 ──
    private fun readI32(b: ByteArray, off: Int): Int =
        if (off + 4 <= b.size) Statistics.i32(b, off) else Int.MIN_VALUE

    private fun readI32List(f: File): List<Int> {
        if (!f.isFile) return emptyList()
        val b = f.readBytes()
        return (0 until b.size / 4).map { Statistics.i32(b, it * 4) }
    }
}

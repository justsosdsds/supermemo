package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Workload / Priority 单测（任务书第 5 组之外的补充证据）：
 *   · workload.dat 8 字节/天的编解码 + 补零 + 夹取
 *   · burden = Σ(1/interval) × 1000（Item/Topic 分开，总量先加再取整）
 *   · 到期判定 nextDay = lastRepDayIndex + 1 + interval
 *   · priority.sub 位置 ↔ 百分比、Spread / Increase
 *   · Auto-postpone 两种模式（原版 delta 公式 / FSRS 调平）
 */
class WorkloadPriorityTest {

    private val firstDay = 45900.0

    // ══════════════════════════════════════════════════════════════════════
    //  workload.dat 编解码
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun workloadDayRecordIsEightBytes() {
        val days = listOf(
            Workload.Day(3, 4, 0),
            Workload.Day(0, 7, 0),
            Workload.Day(65535, 0, 0)
        )
        val bytes = Workload.encode(days)
        assertEquals(24, bytes.size, "8 字节/天，无文件头")
        assertEquals(days, Workload.parse(bytes))
        // 每条 8 字节：+0 u16 items, +2 u16 topics, +4 u32 unused
        assertEquals(3, bytes[0].toInt() and 0xFF)          // day0 items 低字节
        assertEquals(0, bytes[1].toInt() and 0xFF)          // day0 items 高字节
        assertEquals(4, bytes[2].toInt() and 0xFF)          // day0 topics
        assertEquals(0, bytes[3].toInt() and 0xFF)
        assertEquals(0, bytes[4].toInt() and 0xFF)          // +4 unused 恒 0
        assertEquals(7, bytes[10].toInt() and 0xFF)         // day1 topics（8+2）
        assertEquals(255, bytes[16 + 1].toInt() and 0xFF)   // day2 items 高字节 0xFF
    }

    @Test
    fun workloadFileLengthMustBeMultipleOf8() {
        assertNull(Workload.parse(ByteArray(7)))
        assertEquals(0, Workload.parse(ByteArray(0))!!.size)
        assertEquals(9, Workload.parse(ByteArray(72))!!.size, "72 字节 = 新鲜集合的 9 条")
    }

    @Test
    fun bumpGrowsTheFileAndClampsCounts() {
        val days = mutableListOf(Workload.Day(0, 0))
        Workload.bump(days, 5, +1, ElementType.TOPIC)
        assertEquals(6, days.size, "不够长时补零到那一天")
        assertEquals(Workload.Day(0, 1), days[5])
        assertEquals(Workload.Day(0, 0), days[1])

        Workload.bump(days, 5, +2, ElementType.ITEM)
        assertEquals(Workload.Day(2, 1), days[5])

        // 夹在 [0, 65535]
        Workload.bump(days, 5, -99, ElementType.TOPIC)
        assertEquals(0, days[5].topics)
        Workload.bump(days, 5, 70000, ElementType.ITEM)
        assertEquals(65535, days[5].items)

        // dayIndex < 0 不写
        Workload.bump(days, -1, 1, ElementType.ITEM)
        assertEquals(6, days.size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  burden
    // ══════════════════════════════════════════════════════════════════════

    private fun sched(
        slot: Int,
        type: Int,
        interval: Int,
        reps: Int = 1,
        lastRep: Double = firstDay,
        state: Int = ElementState.SCHEDULED
    ) = Workload.ElementSchedule(slot, type, state, reps, interval, lastRep)

    @Test
    fun burdenSumsInverseIntervals() {
        val elements = listOf(
            sched(1, ElementType.ITEM, 2),      // 0.5
            sched(2, ElementType.ITEM, 4),      // 0.25
            sched(3, ElementType.TOPIC, 1),     // 1.0
            sched(4, ElementType.TOPIC, 5)      // 0.2
        )
        val b = Workload.burden(elements)
        assertEquals(750, b.itemBurden)
        assertEquals(1200, b.topicBurden)
        assertEquals(1950, b.totalBurden)
    }

    @Test
    fun burdenRoundsAfterSummingBothTypes() {
        // 两个 1/3：分开取整合计 666，先加再取整是 667 —— 原版是后者
        val elements = listOf(
            sched(1, ElementType.ITEM, 3),
            sched(2, ElementType.TOPIC, 3)
        )
        val b = Workload.burden(elements)
        assertEquals(333, b.itemBurden)
        assertEquals(333, b.topicBurden)
        assertEquals(667, b.totalBurden, "burden = round((Σitem + Σtopic) × 1000)")
        assertTrue(b.totalBurden != b.itemBurden + b.topicBurden)
    }

    @Test
    fun burdenSkipsUnscheduledAndNonLearning() {
        val elements = listOf(
            sched(1, ElementType.ITEM, 0),                              // 无 interval
            sched(2, ElementType.ITEM, 2, reps = 0),                    // reps=0 但 interval>=1 → 算
            Workload.ElementSchedule(3, ElementType.CONCEPT, ElementState.SCHEDULED, 1, 2, firstDay),
            sched(4, ElementType.ITEM, 2)
        )
        val b = Workload.burden(elements)
        // slot2 与 slot4：1/2 + 1/2 = 1.0 → 1000
        assertEquals(1000, b.itemBurden)
        assertEquals(0, b.topicBurden)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  预测 / 到期
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun predictBucketsNextRepetitionDays() {
        val elements = listOf(
            sched(1, ElementType.ITEM, 3),      // 首日 + 3
            sched(2, ElementType.ITEM, 3),
            sched(3, ElementType.TOPIC, 1),     // 首日 + 1
            sched(4, ElementType.TOPIC, 9)      // 超出窗口
        )
        val w = Workload.predict(elements, firstDay, firstDay, days = 5)
        assertEquals(5, w.size)
        assertEquals(0, w[0].count)
        assertEquals(1, w[1].topics)
        assertEquals(2, w[3].items)
        assertEquals(0, w[4].count)
    }

    @Test
    fun dueRuleIsLastRepDayPlusInterval() {
        // nextDay = (lastRep 相对首日的天数) + 1 + interval
        val e = sched(1, ElementType.TOPIC, 3, lastRep = firstDay)
        assertEquals(4, Workload.evaluateDue(e, firstDay, 3).nextDayNumber)
        assertTrue(!Workload.evaluateDue(e, firstDay, 3).due, "第 3 天还没到期")
        assertTrue(Workload.evaluateDue(e, firstDay, 4).due, "第 4 天到期")
        assertTrue(Workload.evaluateDue(e, firstDay, 99).due, "逾期仍算到期")

        // 无日期 → 当天到期
        val noDate = sched(2, ElementType.ITEM, 1, lastRep = 0.0)
        assertTrue(Workload.evaluateDue(noDate, firstDay, 1).due)

        // Done（status=2）永远不算
        val retired = sched(3, ElementType.TOPIC, 3, state = ElementState.RETIRED)
        assertTrue(!Workload.evaluateDue(retired, firstDay, 99).due)

        // pending（reps=0 interval=0 status=0）不算
        val pending = sched(4, ElementType.TOPIC, 0, reps = 0, state = ElementState.PENDING)
        assertTrue(!Workload.evaluateDue(pending, firstDay, 99).due)
        assertTrue(Workload.evaluateDue(pending, firstDay, 99).reason.contains("pending"))

        // Concept 不算
        val concept = Workload.ElementSchedule(5, ElementType.CONCEPT,
            ElementState.SCHEDULED, 1, 2, firstDay)
        assertTrue(!Workload.evaluateDue(concept, firstDay, 99).due)
    }

    @Test
    fun rebuildOutstandingKeepsPriorityOrderAndAppendsMissingLiveElements() {
        val elements = listOf(
            sched(1, ElementType.TOPIC, 1),
            sched(2, ElementType.ITEM, 1),
            sched(3, ElementType.TOPIC, 1),
            sched(4, ElementType.ITEM, 30)      // 未来
        )
        // priority.sub 里只写了 [3, 2]；1 缺 → 补到队尾 → 候选顺序 = 3, 2, 1, 4
        val q = Workload.rebuildOutstanding(elements, listOf(3, 2), firstDay, dayNumber = 2)
        assertEquals(listOf(2), q.items)
        assertEquals(listOf(3, 1), q.topics, "topic 按 priority.sub 顺序：3 先 1 后")
        assertEquals(listOf(2, 3, 1), q.all, "all = items ++ topics")
    }

    @Test
    fun summarizeAggregatesEverything() {
        val elements = listOf(
            sched(1, ElementType.TOPIC, 2),     // 1/2
            sched(2, ElementType.ITEM, 1)       // 1/1
        )
        val days = listOf(Workload.Day(0, 0), Workload.Day(1, 0), Workload.Day(1, 1))
        val s = Workload.summarize(elements, listOf(1, 2), days, firstDay, todayDayNumber = 3)
        assertEquals(2, s.liveElements)
        assertEquals(1, s.liveItems)
        assertEquals(1, s.liveTopics)
        assertEquals(1500, s.burden.totalBurden)
        assertEquals(1, s.dueItems, "item iv=1 → 第 2 天到期")
        assertEquals(1, s.dueTopics, "topic iv=2 → 第 3 天到期")
        assertEquals(2, s.todayBurden, "workload.dat 第 3 天（index 2）= 1 item + 1 topic")
        assertEquals(3, s.dayNumber)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Priority：位置 ↔ 百分比
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun percentIsLinearOverTheQueue() {
        assertEquals(0.0, Priority.percentOfPosition(1, 5), 0.0)
        assertEquals(50.0, Priority.percentOfPosition(3, 5), 0.0)
        assertEquals(100.0, Priority.percentOfPosition(5, 5), 0.0)
        assertEquals(0.0, Priority.percentOfPosition(1, 1), 0.0)

        assertEquals(1, Priority.positionOfPercent(0.0, 5))
        assertEquals(3, Priority.positionOfPercent(50.0, 5))
        assertEquals(5, Priority.positionOfPercent(100.0, 5))
        assertEquals(1, Priority.positionOfPercent(0.0, 1))
        // 越界夹取
        assertEquals(5, Priority.positionOfPercent(999.0, 5))
        assertEquals(1, Priority.positionOfPercent(-50.0, 5))
    }

    @Test
    fun infoOfSlot() {
        val ids = listOf(8, 9, 10, 11)
        val info = assertNotNull(Priority.info(ids, 10))
        assertEquals(3, info.position)
        assertEquals(2.0 / 3.0 * 100.0, info.percent, 1e-12)
        assertEquals(4, info.total)
        assertNull(Priority.info(ids, 99))
    }

    @Test
    fun spreadMovesMembersIntoTheRange() {
        val ids = listOf(1, 2, 3, 4, 5)
        // 成员 2/4 铺到 0%..100%，其余保持相对顺序
        assertEquals(listOf(2, 1, 3, 5, 4), Priority.spread(ids, listOf(2, 4), 0.0, 100.0))
        // 成员顺序按「队列里现在的先后」，不按调用方给的顺序
        assertEquals(listOf(2, 1, 3, 5, 4), Priority.spread(ids, listOf(4, 2), 0.0, 100.0))
        // 没有成员 / 空队列
        assertNull(Priority.spread(ids, listOf(99), 0.0, 100.0))
        assertNull(Priority.spread(emptyList(), listOf(1), 0.0, 100.0))
    }

    @Test
    fun increaseMultipliesThePercent() {
        val ids = listOf(1, 2, 3, 4, 5)
        // 3 号在 50%，×2 → 100% → 挪到队尾
        assertEquals(
            listOf(1, 2, 4, 5, 3),
            Priority.change(ids, listOf(3), increase = true, changePercent = 2.0,
                minPct = 0.0, maxPct = 100.0, limitToRange = false)
        )
        // 除以 2 → 25% → 位置 2
        assertEquals(
            listOf(1, 3, 2, 4, 5),
            Priority.change(ids, listOf(3), increase = false, changePercent = 2.0,
                minPct = 0.0, maxPct = 100.0, limitToRange = false)
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Auto-postpone：原版公式
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun originalPureFunctions() {
        assertEquals(6, Priority.originalElapsed(todayDayNumber = 6, lastRepDayNumber = 1, interval = 6))
        assertEquals(5, Priority.originalElapsed(6, 1, 3))
        assertEquals(1, Priority.originalElapsed(0, 0, 0))

        // d0 = Round(elapsed × (1 + delay%/100)) − elapsed
        assertEquals(4, Priority.originalD0(6, 70.15))   // round(10.209) − 6
        assertEquals(1, Priority.originalD0(5, 20.0))    // round(6.0) − 5

        // delta = Round(2 × d0 × Sqrt(prio%/100))
        val (delta, d0) = Priority.originalDeltaRaw(6, 70.15, 100.0)
        assertEquals(4, d0)
        assertEquals(8, delta)

        // 原版夹取顺序：先 max、再 min
        assertEquals(100, Priority.clampDelta(999, 6, 100))
        assertEquals(6, Priority.clampDelta(1, 6, 100))
        assertEquals(8, Priority.clampDelta(8, 6, 100))

        // ReRun：min + Round((max−min) × prio/100)
        assertEquals(6, Priority.reRunDelta(0.0, 6, 100))
        assertEquals(100, Priority.reRunDelta(100.0, 6, 100))
    }

    @Test
    fun originalDecisionForTopic() {
        val settings = Priority.PostponeSettings()   // topic: delay 50%, AF 缩放, min 6 / max 100
        val card = Priority.Card(
            slot = 7, type = ElementType.TOPIC, reps = 2, interval = 6,
            lastRepDayNumber = 1, af = 1.6836, queuePosition = 3
        )
        val d = Priority.decideOriginal(card, settings, todayDayNumber = 6, queueLength = 3)
        assertEquals(Priority.Skip.NONE, d.skip, d.reason)
        assertEquals(6, d.elapsed)
        assertEquals(4, d.d0)
        // pct = 50 × 1.6836/1.2 = 70.15 → delta = 8 → new = 14
        assertEquals(8, d.deltaDays)
        assertEquals(14, d.newInterval)
        assertEquals(9, d.chosenDay, "new − daysSinceRep = 14 − 5")
        assertTrue(d.changed)
    }

    @Test
    fun originalDecisionForItem() {
        val settings = Priority.PostponeSettings()
        val card = Priority.Card(
            slot = 3, type = ElementType.ITEM, reps = 1, interval = 1,
            lastRepDayNumber = 1, af = 3.92, forgettingIndex = 10, queuePosition = 1
        )
        val d = Priority.decideOriginal(card, settings, todayDayNumber = 2, queueLength = 1)
        // 单项队列 → prio 0% → delta = 0 → 被夹到 min 1
        assertEquals(1, d.elapsed)
        assertEquals(1, d.deltaDays)
        assertEquals(2, d.newInterval)
        assertTrue(d.changed)
    }

    @Test
    fun skipConditionsCoverTheOriginalSet() {
        val settings = Priority.PostponeSettings()
        fun card(vararg pair: Pair<String, Any>): Priority.Card {
            val map = pair.toMap()
            return Priority.Card(
                slot = map["slot"] as? Int ?: 1,
                type = map["type"] as? Int ?: ElementType.ITEM,
                reps = map["reps"] as? Int ?: 1,
                interval = map["interval"] as? Int ?: 10,
                lastRepDayNumber = map["lastRepDay"] as? Int ?: 1,
                af = map["af"] as? Double ?: 3.92,
                forgettingIndex = map["fi"] as? Int ?: 10,
                recentPostpones = map["postpones"] as? Int ?: 0,
                queuePosition = map["pos"] as? Int ?: 2
            )
        }

        assertEquals(Priority.Skip.SKIP_INTERVAL,
            Priority.decideOriginal(card("interval" to 600), settings, 10, 5).skip)
        assertEquals(Priority.Skip.SKIP_FI,
            Priority.decideOriginal(card("fi" to 3), settings, 10, 5).skip)
        assertEquals(Priority.Skip.SKIP_AF,
            Priority.decideOriginal(card("type" to ElementType.TOPIC, "af" to 1.005), settings, 10, 5).skip)
        assertEquals(Priority.Skip.SKIP_POSTPONE,
            Priority.decideOriginal(card("postpones" to 60), settings, 10, 5).skip)
        assertEquals(Priority.Skip.PRIORITY_LIMIT,
            Priority.decideOriginal(card(), settings.copy(priorityFlag = true, priorityLimit = 3), 10, 5).skip)
        assertEquals(Priority.Skip.NOT_SCHEDULED,
            Priority.decideOriginal(card("reps" to 0, "interval" to 0), settings, 10, 5).skip)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Auto-postpone：FSRS 调平
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun fsrsRetrievabilityIsConsistent() {
        // R(S) = 0.9（S 的定义）
        assertEquals(0.9, Priority.fsrsRetrievability(10.0, 10.0), 1e-9)
        // 早复习 → 保留率高
        assertTrue(Priority.fsrsRetrievability(10.0, 1.0) > 0.9)
        // 晚复习 → 保留率低
        assertTrue(Priority.fsrsRetrievability(10.0, 20.0) < 0.9)
        // dmaxR 的解析反函数自洽
        val dmax = Priority.fsrsDaysForRetrievability(10.0, 0.9)
        assertTrue(dmax in 10..12, "R(d) ≥ 0.9 的最大整数天应当 ≈ interval：$dmax")
        assertEquals(0, Priority.fsrsDaysForRetrievability(10.0, 1.0))
    }

    @Test
    fun fsrsLevelSpreadsCardsOverFeasibleDays() {
        val settings = Priority.PostponeSettings(itemDelay = 100.0, topicDelay = 100.0)
        val cards = (1..3).map { i ->
            Priority.Card(
                slot = i, type = ElementType.ITEM, reps = 1, interval = 10,
                lastRepDayNumber = 1, af = 3.92, forgettingIndex = 10,
                queuePosition = i
            )
        }
        val decisions = Priority.fsrsLevel(
            cards, settings, todayDayNumber = 1, queueLength = 3,
            rMin = 0.5, capacity = 0
        )
        assertEquals(3, decisions.size)
        // d0 = 到期日(11) − 今天(1) = 10；三张卡摊到 10 / 11 / 12
        assertEquals(listOf(10, 11, 12), decisions.map { it.chosenDay })
        assertEquals(2, decisions.count { it.changed }, "后两张才真的被推迟")
        // 约束：chosenDay ∈ [d0, dMax]，且 newInterval = 距上次重复 + chosenDay
        for (d in decisions) {
            assertTrue(d.chosenDay >= d.d0, "${d.slot}: ${d.chosenDay} < d0 ${d.d0}")
            assertTrue(d.newInterval >= d.oldInterval, "${d.slot} 不应缩短间隔")
        }
    }

    @Test
    fun fsrsLevelRespectsCapacity() {
        val settings = Priority.PostponeSettings(itemDelay = 100.0, topicDelay = 100.0)
        val cards = (1..4).map { i ->
            Priority.Card(
                slot = i, type = ElementType.ITEM, reps = 1, interval = 10,
                lastRepDayNumber = 1, af = 3.92, queuePosition = i
            )
        }
        val decisions = Priority.fsrsLevel(
            cards, settings, todayDayNumber = 1, queueLength = 4,
            rMin = 0.5, capacity = 1
        )
        // 每天最多 1 张，且不能超过 dMax
        val byDay = decisions.filter { it.changed }.groupingBy { it.chosenDay }.eachCount()
        for ((_, n) in byDay) assertEquals(1, n, "capacity=1 时每天最多一张：$byDay")
    }

    @Test
    fun loadHistogramAndVariance() {
        val decisions = listOf(
            Priority.Decision(1, ElementType.ITEM, 1, 3, 1, 1, 2, 3, 0.0, changed = true),
            Priority.Decision(2, ElementType.ITEM, 1, 3, 1, 1, 2, 3, 0.0, changed = true),
            Priority.Decision(3, ElementType.ITEM, 1, 2, 1, 1, 1, 2, 0.0, changed = false)
        )
        val h = Priority.loadHistogram(decisions)
        assertEquals(2, h[3])
        // 1..3 天的负载是 [0, 0, 2] → 方差 0.888…
        assertEquals(8.0 / 9.0, Priority.loadVariance(h), 1e-12)
    }
}

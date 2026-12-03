package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.data.ByteIO
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * P 模块（概念图 / 概念编辑数据层 + 统计细节）单测。
 *
 * 夹具：`TestFx.freshProbe("P_CONCEPT_STATS")` —— 每次跑都复制一份**唯一**的 EXTEST
 * 临时副本（`C:\sm19probe\kt_runs\KT_P_CONCEPT_STATS_*`）；所有断言只读，
 * 绝不写 `C:\supermemo\systems\`。
 *
 * EXTEST 基线（2026-12-03）：
 * ```
 *   13 条 ElementInfo = 11 活 + 2 空槽
 *   Concept 元素：slot 1（title "EXTEST"，type=4，state=2）
 *   contents 直接子元素：children(1) = [2, 7]；children(2) = [3,4,5,6]；children(7)=[8,9,10,11]
 *   registry/Link.* 全空 → 概念图 3 节点 / 2 条 contents 边
 *   RepetitionHistory.dat 585B = 15 行（11 非空；slot 2 有 2 行；+25 全是 65535）
 *   stats/time.tim 144B = 12 条
 * ```
 */
class ConceptStatsTest {

    private val c: CollectionStore by lazy {
        val dir = TestFx.freshProbe("P_CONCEPT_STATS")
        val store = CollectionStore.open(dir.path)
        assertNotNull(store, "CollectionStore.open must succeed on the fresh copy")
        store
    }

    private val reader get() = c

    private fun assumeFixture() {
        assumeTrue("EXTEST not found at ${TestFx.extest} (read-only fixture)", TestFx.available())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  1. 概念图：EXTEST 节点数 = 概念数 + 成员数，边数正确
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun conceptGraphMatchesExtest() {
        assumeFixture()
        val concepts = reader.allSlots().filter {
            reader.element(it)?.type == ElementType.CONCEPT
        }
        val members = concepts.flatMap { reader.childrenOf(it) }.filter { it != 0 }.distinct()
        val graph = ConceptGraph.build(reader)

        assertEquals(listOf(1), concepts, "EXTEST 只有一个 Concept 元素（slot 1 = Root: EXTEST）")
        assertEquals(listOf(2, 7), members, "概念 1 的直接子元素是 2、7")
        assertEquals(
            concepts.size + members.size,
            graph.nodes.size,
            "节点数 = 概念数 + 成员数（3）"
        )
        assertEquals(listOf(1, 2, 7), graph.nodes.map { it.slot })
        assertEquals(2, graph.edges.size, "contents 边 = 2（1→2、1→7），Link 族为空")
        assertEquals(2, graph.edges.count { it.label == ConceptGraph.EDGE_CONTAINS })
        assertTrue(graph.edgeCount(1, 2) == 1 && graph.edgeCount(1, 7) == 1)
        assertEquals(ElementType.CONCEPT, graph.node(1)?.type)
        assertEquals(ElementType.TOPIC, graph.node(2)?.type)
        assertEquals(ElementType.TOPIC, graph.node(7)?.type)
        assertTrue(graph.nodes.all { it.label.isNotBlank() }, "节点标签取元素标题，不能为空")
        assertEquals(listOf(2, 7), graph.neighbors(1))
    }

    @Test
    fun conceptGraphHonoursInjectedLinkEdges() {
        // 不依赖 registry 文件：注入一条 Link 边，验证「另一端补成节点 + 边入图」
        val extra = listOf(ConceptGraph.GraphEdge(3, 7, "link-label"))
        val graph = ConceptGraph.build(reader, extraLinkEdges = extra)
        assertTrue(graph.node(3) != null, "Link 一端在概念成员里 → 另一端 3 要补进图")
        assertEquals(1, graph.edges.count { it.label == "link-label" })
        assertTrue(graph.nodes.size >= 4)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 布局：不重叠 / 坐标有界 / 确定性
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun layoutIsBoundedAndDoesNotOverlap() {
        assumeFixture()
        val graph = ConceptGraph.build(reader)
        assertTrue(
            ConceptGraph.bounded(
                graph.nodes,
                ConceptGraph.DEFAULT_WIDTH,
                ConceptGraph.DEFAULT_HEIGHT
            ),
            "坐标必须有限且落在画布内：${graph.nodes}"
        )
        val gap = ConceptGraph.minPairDistance(graph.nodes)
        assertTrue(gap >= 40.0, "3 个节点迭代后不重叠，最小中心距 = $gap")

        // 同一输入、同一 seed → 逐位一致
        val again = ConceptGraph.layout(graph.nodes, graph.edges)
        assertTrue(ConceptGraph.samePositions(graph.nodes, again), "布局必须确定性可复现")
    }

    @Test
    fun syntheticLayoutForEightNodesStaysReadable() {
        val nodes = (1..8).map {
            ConceptGraph.GraphNode(
                slot = it,
                label = "节点$it",
                type = if (it % 3 == 0) ElementType.CONCEPT else ElementType.TOPIC
            )
        }
        val edges = (1 until 8).map { ConceptGraph.GraphEdge(it, it + 1) }
        val laid = ConceptGraph.layout(
            nodes, edges, width = 800.0, height = 600.0, iterations = 200
        )
        assertTrue(ConceptGraph.bounded(laid, 800.0, 600.0))
        val gap = ConceptGraph.minPairDistance(laid)
        assertTrue(gap >= 40.0, "8 节点最小中心距 = $gap")
        // 拖动一个节点后局部重排：被拖的节点固定，其余有限
        val moved = ConceptGraph.relaxAround(
            laid, edges, draggedSlot = 4, x = 500.0, y = 300.0,
            width = 800.0, height = 600.0
        )
        assertEquals(500.0, moved.first { it.slot == 4 }.x, 1e-9)
        assertEquals(300.0, moved.first { it.slot == 4 }.y, 1e-9)
        assertTrue(ConceptGraph.bounded(moved, 800.0, 600.0))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 复习历史：全部历史行 + 间隔序列单调性
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun historyRowsParseAndSlot2SeriesIsExplained() {
        assumeFixture()
        val rows = RepHistory.parse(c.repetitionHistory())
        assertEquals(15, rows.size, "585 字节 = 15 行")
        assertEquals(11, RepHistory.nonEmpty(rows).size, "11 行非空（slot 2..11）")

        val slot2 = RepHistory.forSlot(rows, 2)
        assertEquals(listOf(3, 4), slot2.map { it.row })
        assertTrue(slot2.all { it.whenDate.isNotBlank() })
        assertEquals(11, slot2.first().grade, "slot 2 的第 3 行是 Done(11)")
        assertEquals(9, slot2.last().grade, "slot 2 的第 4 行是原版评分码 9")
        assertTrue(slot2.all { it.af.isFinite() && !it.af.isNaN() })

        val currentIv = reader.element(2)?.interval ?: 0
        assertEquals(1, currentIv)
        val points = RepHistory.intervalSeries(slot2, currentIv)
        assertEquals(2, points.size)
        assertEquals(
            listOf(RepHistory.IntervalSource.DATE_DELTA, RepHistory.IntervalSource.CURRENT_ELEMENT),
            points.map { it.source },
            "+25 在 EXTEST 全是 65535 → 第一行按日期差、最后一行按当前 +16"
        )
        assertEquals(1, points[0].days, "46347 → 46348 的日期差 = 1 天")
        assertEquals(1, points[1].days, "元素当前 +16 = 1 天")
    }

    @Test
    fun intervalSeriesWithRecordedValuesIsMonotonic() {
        val base = 46_000.0
        val raw = listOf(1_000, 4_000, 7_000, 12_000, 17_000)
        val whens = listOf(0.0, 4.0, 11.0, 23.0, 40.0).map { base + it }
        val grades = listOf(4, 4, 4, 5, 4)
        val afs = listOf(2.5, 2.7, 3.0, 3.1, 3.3)
        val bytes = buildHistory(
            whens.indices.map { i ->
                historyRecord(
                    slot = 7,
                    reps = i + 1,
                    lapses = 0,
                    whenTdt = whens[i],
                    af = afs[i],
                    grade = grades[i],
                    newIntervalMs = raw[i]
                )
            }
        )
        val rows = RepHistory.parse(bytes)
        assertEquals(5, rows.size)
        assertEquals(listOf(1, 4, 7, 12, 17), rows.map { it.recordedIntervalDays })
        assertEquals(2.5, rows[0].af, 1e-9, "AF 6 字节 Real48 往返")
        assertEquals(3.3, rows[4].af, 1e-9)

        val points = RepHistory.intervalSeries(rows, currentInterval = 99)
        assertEquals(listOf(1, 4, 7, 12, 17), points.map { it.days })
        assertTrue(points.all { it.source == RepHistory.IntervalSource.RECORDED })
        // 单调性：一条只升不降的复习序列
        for (i in 1 until points.size) {
            assertTrue(points[i].days >= points[i - 1].days, "间隔序列应单调不降：$points")
        }
    }

    @Test
    fun unrecordedIntervalFallsBackToDateDeltaAndCurrentValue() {
        val base = 46_000.0
        val bytes = buildHistory(
            listOf(
                historyRecord(3, 1, 0, base, 2.5, 4, 0xFFFF),
                historyRecord(3, 2, 0, base + 3.0, 2.6, 4, 0xFFFF)
            )
        )
        val rows = RepHistory.parse(bytes)
        assertNull(rows[0].recordedIntervalDays)
        val points = RepHistory.intervalSeries(rows, currentInterval = 25)
        assertEquals(RepHistory.IntervalSource.DATE_DELTA, points[0].source)
        assertEquals(3, points[0].days)
        assertEquals(RepHistory.IntervalSource.CURRENT_ELEMENT, points[1].source)
        assertEquals(25, points[1].days)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 重复模拟：给定 4,4,3,4,5 + 已知 AF → 与 Scheduler 逐项对照
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun simulatorMatchesSchedulerStepByStep() {
        val grades = listOf(4, 4, 3, 4, 5)
        val sim = RepHistory.simulate(3.92, 4, grades, RepHistory.SimKind.ITEM)

        // 独立用 Scheduler 再跑一遍（不是调用模拟器内部）
        var iv = 4
        var af = 3.92
        val expectedIntervals = ArrayList<Int>()
        val expectedAFs = ArrayList<Double>()
        for (g in grades) {
            val r = Scheduler.itemRepeat(iv, af, g)
            expectedIntervals.add(r.newInterval)
            expectedAFs.add(r.newAF)
            iv = r.newInterval
            af = r.newAF
        }
        assertEquals(expectedIntervals, sim.steps.map { it.newInterval })
        for (i in sim.steps.indices) {
            assertEquals(expectedAFs[i], sim.steps[i].afAfter, 1e-12, "step ${i + 1} AF")
        }

        // 第一档硬编码锚点：ceil(4 × 3.92) = 16；AF = 1.2 + 2.72 × F(4)
        assertEquals(16, sim.steps[0].newInterval)
        assertEquals(2.587325294896, sim.steps[0].afAfter, 1e-9)
        assertEquals(3.92, sim.steps[0].afBefore, 1e-15)
        assertEquals(4, sim.steps[0].oldInterval)
        assertEquals(16.0 / 4.0, sim.steps[0].ratio, 1e-12)
        assertEquals(sim.finalInterval, sim.steps.last().newInterval)
        assertEquals(sim.finalAF, sim.steps.last().afAfter)
        for (i in 1 until sim.steps.size) {
            assertEquals(sim.steps[i - 1].newInterval, sim.steps[i].oldInterval)
            assertEquals(sim.steps[i - 1].afAfter, sim.steps[i].afBefore, 1e-12)
        }
        assertTrue(sim.steps.all { it.newInterval >= 1 })
        assertTrue(RepHistory.simulate(3.92, 4, emptyList()).steps.isEmpty())
    }

    @Test
    fun topicSimulatorUsesTopicFormula() {
        val sim = RepHistory.simulate(1.2, 1, listOf(4, 4, 4), RepHistory.SimKind.TOPIC)
        var iv = 1
        var af = 1.2
        for (s in sim.steps) {
            val r = Scheduler.topicRepeat(iv, af)!!
            assertEquals(r.newInterval, s.newInterval)
            assertEquals(r.newAF, s.afAfter, 1e-15)
            iv = s.newInterval
            af = s.afAfter
        }
        assertEquals(3, sim.steps.size, "Topic 首重复链 1 → 2 → 3 → 5")
        assertEquals(listOf(2, 3, 5), sim.steps.map { it.newInterval })
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. 记忆时间线：区间计算
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun memoryTimelineSpansAreCorrect() {
        val base = 46_100.0
        val bytes = buildHistory(
            listOf(
                historyRecord(3, 1, 0, base, 2.5, 4, 1_000),
                historyRecord(3, 2, 0, base + 5.5, 2.6, 4, 6_000),
                historyRecord(3, 3, 1, base + 10.0, 2.4, 5, 10_000),
                historyRecord(9, 1, 0, base + 2.0, 1.8, 4, 2_000)
            )
        )
        val spans = RepHistory.spans(RepHistory.parse(bytes), dayZero = base)
        assertEquals(2, spans.size, "两个元素 = 两条时间线")
        val s3 = spans.first { it.slot == 3 }
        assertEquals(0, s3.firstDay)
        assertEquals(10, s3.lastDay)
        assertEquals(10, s3.spanDays, "first→last = 10 天")
        assertEquals(3, s3.rows)
        assertEquals(3, s3.reps)
        assertEquals(1, s3.lapses)
        assertTrue(s3.firstDate < s3.lastDate)
        val s9 = spans.first { it.slot == 9 }
        assertEquals(0, s9.spanDays, "只复习一次的区间长度 = 0（画成点）")
        assertTrue(s9.isPoint)
    }

    @Test
    fun extestSpansCoverAllElevenRows() {
        assumeFixture()
        val rows = RepHistory.parse(c.repetitionHistory())
        val spans = RepHistory.spans(rows, dayZero = reader.dayZero())
        assertEquals(10, spans.size, "11 行非空但 slot 2 占两行 → 10 个元素")
        assertEquals((2..11).toList(), spans.map { it.slot }.sorted())
        val s2 = spans.first { it.slot == 2 }
        assertEquals(2, s2.rows)
        assertEquals(1, s2.spanDays, "46347 → 46348")
        assertTrue(spans.all { it.firstDay <= it.lastDay })
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 复习曲线 / 排序 / 时间日志
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun repPointsComeFromLiveSchedules() {
        assumeFixture()
        val store = StatsStore(c.root)
        val schedules = store.schedules()
        val points = RepHistory.repPoints(schedules)
        assertTrue(points.isNotEmpty())
        assertEquals(10, points.size, "10 个已排程 Topic/Item（root 是 Concept 不算）")
        assertTrue(points.all { it.reps >= 1 && it.interval >= 1 })
        assertEquals(points, points.sortedWith(compareBy({ it.reps }, { it.slot })))
    }

    @Test
    fun sortRowsHandlesFieldsAndNullIntervals() {
        val base = 46_000.0
        val rows = RepHistory.parse(
            buildHistory(
                listOf(
                    historyRecord(5, 2, 0, base + 1, 2.5, 4, 3_000),
                    historyRecord(5, 3, 1, base + 2, 2.5, 5, 0xFFFF),
                    historyRecord(4, 1, 0, base + 3, 2.5, 3, 1_000)
                )
            )
        )
        val byGradeDesc = RepHistory.sortRows(rows, RepHistory.SortField.GRADE, ascending = false)
        assertEquals(listOf(5, 4, 3), byGradeDesc.map { it.grade })
        val bySlot = RepHistory.sortRows(rows, RepHistory.SortField.SLOT)
        assertEquals(listOf(4, 5, 5), bySlot.map { it.slot })
        val byInterval = RepHistory.sortRows(rows, RepHistory.SortField.INTERVAL)
        assertEquals(listOf(1, 3, null), byInterval.map { it.recordedIntervalDays })
        assertEquals(2, byInterval.last().row, "null（未记录）永远最后")
    }

    @Test
    fun timeTimIsTableReady() {
        assumeFixture()
        val bytes = File(c.root, "stats${File.separator}time.tim").readBytes()
        val records = RepHistory.TimeLog.parse(bytes)
        assertEquals(12, records.size, "144 字节 / 12 = 12 条")
        assertTrue(records.all { it.seconds >= 0 && it.minutes >= 0.0 })
        assertTrue(records.all { it.start.isNotBlank() && it.end.isNotBlank() })
        assertTrue(records.all { it.date.length == 10 })
        assertEquals(RepHistory.TimeLog.totalMinutes(records), records.sumOf { it.minutes }, 1e-12)
        val byDay = RepHistory.TimeLog.byDay(records)
        assertTrue(byDay.isNotEmpty())
        assertEquals(
            RepHistory.TimeLog.totalMinutes(records),
            byDay.sumOf { it.second },
            1e-9,
            "按天汇总的分钟数总和 = 总分钟数"
        )
    }

    @Test
    fun timeTimSyntheticRecordIsExact() {
        val b = ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN)
        b.putInt(1_700_000_000)
        b.putInt(1_700_003_600)
        b.putInt(0)
        val rec = RepHistory.TimeLog.parse(b.array()).single()
        assertEquals(3600L, rec.seconds)
        assertEquals(60.0, rec.minutes, 0.0)
        assertEquals(1_700_000_000L, rec.startEpochSec)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 边界：空集合 / 单元素 / 全是概念没有成员
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun boundaryEmptyCollection() {
        val fake = FakeCollection()
        val graph = ConceptGraph.build(fake)
        assertTrue(graph.isEmpty)
        assertEquals(0, graph.nodes.size)
        assertEquals(0, graph.edges.size)
        assertTrue(ConceptGraph.layout(emptyList(), emptyList()).isEmpty())
        assertTrue(ConceptGraph.bounded(emptyList(), 100.0, 100.0))

        assertTrue(RepHistory.parse(ByteArray(0)).isEmpty())
        assertTrue(RepHistory.intervalSeries(emptyList()).isEmpty())
        assertTrue(RepHistory.spans(emptyList(), 0.0).isEmpty())
        assertTrue(RepHistory.repPoints(emptyList()).isEmpty())
        assertTrue(RepHistory.simulate(3.92, 1, emptyList()).steps.isEmpty())
        assertTrue(RepHistory.TimeLog.parse(ByteArray(0)).isEmpty())
        assertEquals(0.0, RepHistory.TimeLog.totalMinutes(emptyList()), 0.0)
        assertTrue(RepHistory.sortRows(emptyList(), RepHistory.SortField.DATE).isEmpty())
    }

    @Test
    fun boundarySingleConceptWithoutMembers() {
        val fake = FakeCollection()
        fake.addElement(type = ElementType.CONCEPT, title = "唯一概念")
        val graph = ConceptGraph.build(fake)
        assertEquals(1, graph.nodes.size)
        assertEquals(0, graph.edges.size)
        val laid = ConceptGraph.layout(graph.nodes, graph.edges)
        assertEquals(1, laid.size)
        assertTrue(laid[0].x.isFinite() && laid[0].y.isFinite())
        assertTrue(ConceptGraph.bounded(laid, ConceptGraph.DEFAULT_WIDTH, ConceptGraph.DEFAULT_HEIGHT))
        assertEquals(0.0, ConceptGraph.minPairDistance(laid), 0.0)
    }

    @Test
    fun boundaryAllConceptsWithoutMembers() {
        val fake = FakeCollection()
        repeat(3) { i -> fake.addElement(type = ElementType.CONCEPT, title = "概念$i") }
        val graph = ConceptGraph.build(fake)
        assertEquals(3, graph.nodes.size, "3 个 Concept 元素、没有成员")
        assertEquals(0, graph.edges.size)
        assertTrue(graph.nodes.all { it.isConcept })
        val laid = ConceptGraph.layout(graph.nodes, graph.edges, iterations = 200)
        assertTrue(ConceptGraph.bounded(laid, ConceptGraph.DEFAULT_WIDTH, ConceptGraph.DEFAULT_HEIGHT))
        assertTrue(ConceptGraph.minPairDistance(laid) >= 30.0, "无边的纯概念图也不能重叠")
    }

    @Test
    fun boundaryGradeParsing() {
        assertEquals(listOf(4, 4, 3, 4, 5), RepHistory.parseGrades("4,4,3,4,5"))
        assertEquals(listOf(4, 3), RepHistory.parseGrades(" 4 , x , 9 , 3 "))
        assertEquals(listOf("x", "9"), RepHistory.invalidGradeTokens("4,x,9,3"))
        assertTrue(RepHistory.parseGrades("").isEmpty())
        assertTrue(RepHistory.invalidGradeTokens("").isEmpty())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  小工具：造 39 字节 RepetitionHistory 记录
    // ══════════════════════════════════════════════════════════════════════

    private fun historyRecord(
        slot: Int,
        reps: Int,
        lapses: Int,
        whenTdt: Double,
        af: Double,
        grade: Int,
        newIntervalMs: Int
    ): ByteArray {
        val b = ByteArray(Statistics.HISTORY_ROW_SIZE)
        ByteIO.putI32(b, Statistics.HIST_SLOT, slot)
        ByteIO.putU16(b, Statistics.HIST_REPS, reps)
        ByteIO.putU16(b, Statistics.HIST_LAPSES, lapses)
        ByteIO.putU16(b, Statistics.HIST_MARKER, 1)
        ByteIO.putF64(b, Statistics.HIST_WHEN, whenTdt)
        Real6.encode(af).copyInto(b, Statistics.HIST_AF)
        b[Statistics.HIST_GRADE] = grade.toByte()
        ByteIO.putU16(b, Statistics.HIST_NEW_INTERVAL, newIntervalMs)
        ByteIO.putI32(b, Statistics.HIST_FLAGS, 0)
        return b
    }

    private fun buildHistory(records: List<ByteArray>): ByteArray {
        val out = ByteArray(records.size * Statistics.HISTORY_ROW_SIZE)
        for ((i, r) in records.withIndex()) {
            System.arraycopy(r, 0, out, i * Statistics.HISTORY_ROW_SIZE, r.size)
        }
        return out
    }
}

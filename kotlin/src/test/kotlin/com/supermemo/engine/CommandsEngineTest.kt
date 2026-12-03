package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * LearningEngine / 三命令 / 评分的集成单测（内存集合，不碰磁盘）。
 *
 * 验证的是「命令到底写了哪些字段」—— 字段断言直接读 118 字节记录，
 * 所以 Real6 编解码、repetitions.dat、workload.dat、priority.sub、历史行号
 * 都在真实的字节路径上被检查。
 */
class CommandsEngineTest {

    private val firstDay = 45900.0

    private fun newEngine(fake: FakeCollection): DefaultLearningEngine {
        val e = DefaultLearningEngine(fake)
        e.nowProvider = { firstDay + fake.todayDayIndex }
        return e
    }

    private fun newFake(today: Int = 0) = FakeCollection(firstDayTdt = firstDay, todayDayIndex = today)

    // ══════════════════════════════════════════════════════════════════════
    //  Remember
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun rememberWritesTheWholeSchedule() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.TOPIC, af = 1.2, interval = 0, reps = 0,
            state = ElementState.PENDING, body = "topic body"
        )
        val r = newEngine(fake).remember(slot, 5)
        assertTrue(r.ok, r.message)

        val f = fake.fields(slot)!!
        assertEquals(ElementState.SCHEDULED, f.state, "+1 状态 → 1")
        assertEquals(1, f.reps, "+12 reps → 1")
        assertEquals(5, f.interval, "+16 interval → 5")
        assertEquals(1.2, f.af, 1e-9, "AF 不动")
        assertEquals(5.0, f.ratio, 1e-9, "+34 ratio = days")
        assertEquals(firstDay, f.lastRep, 1e-9, "+20 = now")
        assertEquals(1, f.lastHistoryRow, "+40 = 新历史行号")

        // 历史：1 条，grade=5（Great）
        val hist = fake.historyFor(slot)
        assertEquals(1, hist.size)
        assertEquals(5, hist[0].grade)
        assertEquals(1, hist[0].reps)
        assertEquals(0, hist[0].lapses)
        assertEquals(firstDay, hist[0].whenTdt, 1e-9)
        assertEquals(5000, hist[0].newIntervalMs)

        // repetitions.dat = 到期绝对日号 = 今天日号(1) + 5
        assertEquals(6, fake.repetitions[slot])

        // workload：到期日（dayIndex 5）的 Topic 计数 +1
        assertEquals(0 to 1, fake.workloadOf(5))

        // priority.sub：队尾
        assertEquals(slot, fake.priorityIds.last())
        assertEquals(1, fake.commits, "整条命令只提交一次事务")
    }

    @Test
    fun rememberOnScheduledElementResetsThenSchedules() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.ITEM, af = 3.0, interval = 9, reps = 4,
            lastRep = firstDay - 9, state = ElementState.SCHEDULED
        )
        val r = newEngine(fake).remember(slot, 3)
        assertTrue(r.ok, r.message)
        val f = fake.fields(slot)!!
        assertEquals(ElementState.SCHEDULED, f.state)
        assertEquals(1, f.reps, "已排程元素先重置再排程 → reps = 1")
        assertEquals(3, f.interval)
        assertEquals(3.0, f.af, 1e-9, "AF 全程不动")
        // Item 的 workload 落在 +0
        assertEquals(1 to 0, fake.workloadOf(0 + 3))
    }

    @Test
    fun rememberRejectsOutOfRangeIntervals() {
        val fake = newFake()
        val slot = fake.addElement(type = ElementType.TOPIC)
        for (bad in listOf(0, -1, 1826, 9999)) {
            val r = newEngine(fake).remember(slot, bad)
            assertFalse(r.ok, "interval=$bad 必须被拒绝")
            assertTrue(r.message.contains("outside the original dialog range"), r.message)
        }
        // 校验在事务内先跑（事务照开但一个字段都不写）
        assertEquals(0, fake.historyRows.size, "校验失败时不该追加历史")
        assertEquals(ElementState.PENDING, fake.fields(slot)!!.state)
        assertEquals(0, fake.fields(slot)!!.interval)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Reschedule / Queue
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun rescheduleOnlyChangesInterval() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.TOPIC, af = 1.4, interval = 3, reps = 2,
            lastRep = firstDay, state = ElementState.SCHEDULED
        )
        val r = newEngine(fake).reschedule(slot, 10)
        assertTrue(r.ok, r.message)

        val f = fake.fields(slot)!!
        assertEquals(10, f.interval, "+16 → 10")
        assertEquals(10.0, f.ratio, 1e-9, "+34 → 10")
        assertEquals(1.4, f.af, 1e-9, "AF 不动")
        assertEquals(2, f.reps, "reps 不动")
        assertEquals(firstDay, f.lastRep, 1e-9, "+20 不动")
        assertEquals(0, f.lastHistoryRow, "+40 不动")
        assertEquals(0, fake.historyRows.size, "Reschedule 不追加历史")
        assertEquals(11, fake.repetitions[slot], "上次复习日号(1) + 10")
        assertEquals(ElementState.SCHEDULED, f.state)
        assertEquals(slot, fake.priorityIds.last(), "队尾")
    }

    @Test
    fun rescheduleRejectsOutOfRange() {
        val fake = newFake()
        val slot = fake.addElement(type = ElementType.TOPIC, interval = 3, reps = 1)
        assertFalse(newEngine(fake).reschedule(slot, 0).ok)
        assertFalse(newEngine(fake).reschedule(slot, 43801).ok)
        assertEquals(3, fake.fields(slot)!!.interval, "拒绝时 interval 不动")
        assertEquals(0, fake.historyRows.size)
    }

    @Test
    fun queueMarksPendingAndKeepsAF() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.TOPIC, af = 1.4, interval = 3, reps = 2,
            lastRep = firstDay, state = ElementState.SCHEDULED
        )
        val r = newEngine(fake).queue(slot)
        assertTrue(r.ok, r.message)

        val f = fake.fields(slot)!!
        assertEquals(ElementState.PENDING, f.state, "+1 → 0")
        assertEquals(0, f.reps, "+12 → 0")
        assertEquals(0, f.interval, "+16 → 0")
        assertEquals(0.0, f.ratio, 0.0, "+34 → 0")
        assertEquals(0, f.lastHistoryRow, "+40 → 0")
        assertEquals(1.4, f.af, 1e-9, "+28 AF 不动")
        assertEquals(0, fake.historyRows.size, "不追加历史")
        assertTrue(fake.repetitions.isEmpty(), "不写 repetitions.dat")
        assertTrue(fake.workload.isEmpty(), "不写 workload.dat")
        assertEquals(slot, fake.priorityIds.last())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Topic Next repetition / Done
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun topicNextRepetitionFollowsTheChain() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.TOPIC, af = 1.181475, interval = 1, reps = 1,
            lastRep = firstDay, state = ElementState.SCHEDULED
        )
        fake.workload[1] = 0 to 1     // 旧到期日的计数先置 1
        val engine = newEngine(fake)

        val r1 = engine.nextRepetition(slot)
        assertTrue(r1.ok, r1.message)
        assertEquals(2, r1.newInterval)
        assertEquals(1.201648529413, r1.newAF, 1e-8)
        var f = fake.fields(slot)!!
        assertEquals(2, f.interval)
        assertEquals(2, f.reps)
        assertEquals(firstDay, f.lastRep, 1e-9, "上次重复 → now")
        assertEquals(1, f.lastHistoryRow)
        assertEquals(10, fake.historyRows[0].grade, "Topic Next repetition 的动作码 = 10")
        // smderived.DerivedApplyRepetition: v := dayBase(1) + interval(2) = 3
        assertEquals(3, fake.repetitions[slot], "今天日号(1) + interval(2) = 3")
        assertEquals(0 to 0, fake.workloadOf(1), "旧到期日 −1")
        assertEquals(0 to 1, fake.workloadOf(2), "新到期日 +1")

        // 时间前进到第 2 天，再点一次 → 3
        fake.todayDayIndex = 1
        val r2 = engine.nextRepetition(slot)
        assertTrue(r2.ok, r2.message)
        assertEquals(3, r2.newInterval)
        f = fake.fields(slot)!!
        assertEquals(3, f.interval)
    }

    @Test
    fun topicNextRepetitionRejectsItems() {
        val fake = newFake()
        val slot = fake.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1)
        val r = newEngine(fake).nextRepetition(slot)
        assertFalse(r.ok)
        assertTrue(r.message.contains("not a Topic"), r.message)
    }

    @Test
    fun doneTopicRetiresAndKeepsAF() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.TOPIC, af = 1.3, interval = 4, reps = 3,
            lastRep = firstDay, state = ElementState.SCHEDULED
        )
        fake.workload[4] = 0 to 1
        val r = newEngine(fake).doneTopic(slot)
        assertTrue(r.ok, r.message)

        val f = fake.fields(slot)!!
        assertEquals(ElementState.RETIRED, f.state, "+1 → 2（退役）")
        assertEquals(0, f.reps)
        assertEquals(0, f.interval)
        assertEquals(0.0, f.ratio, 0.0)
        assertEquals(1.3, f.af, 1e-9, "Done 不动 AF")
        assertEquals(0, fake.repetitions[slot], "退役 → repetitions.dat = 0")
        assertEquals(0 to 0, fake.workloadOf(4), "旧到期日 −1")
        assertEquals(11, fake.historyRows.last().grade, "Done 的动作码 = 11")
        assertEquals(1, fake.historyRows.size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Item 评分
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun gradeItemUpdatesAFAndInterval() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1,
            lastRep = firstDay, state = ElementState.SCHEDULED
        )
        fake.workload[1] = 1 to 0
        val r = newEngine(fake).gradeItem(slot, Grade.BRIGHT)
        assertTrue(r.ok, r.message)

        val f = fake.fields(slot)!!
        assertEquals(2, f.reps)
        assertEquals(4, f.interval, "ceil(1 × 3.92) = 4")
        assertEquals(3.9247559743671, f.af, 1e-9, "Great(5) 的 AF'")
        assertEquals(4.0, f.ratio, 1e-9)
        assertEquals(5, fake.historyRows[0].grade)
        assertEquals(0, fake.historyRows[0].lapses)
        assertEquals(5, fake.repetitions[slot], "今天日号(1) + 4")
        assertEquals(0 to 0, fake.workloadOf(1), "旧到期日 −1")
        assertEquals(1 to 0, fake.workloadOf(4), "新到期日 +1（Item 落 +0）")
    }

    @Test
    fun gradeItemBadResetsToOneDay() {
        val fake = newFake()
        val slot = fake.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 6, reps = 3,
            lastRep = firstDay - 6, state = ElementState.SCHEDULED
        )
        val r = newEngine(fake).gradeItem(slot, Grade.BAD)
        assertTrue(r.ok, r.message)
        val f = fake.fields(slot)!!
        assertEquals(1, f.interval, "Bad → 恒 1 天")
        assertEquals(1.608, f.af, 1e-9)
        assertEquals(1, fake.historyRows[0].lapses, "Bad/Fail 记一次 lapse")
    }

    @Test
    fun gradeItemRejectsTopicsAndBadGrades() {
        val fake = newFake()
        val topic = fake.addElement(type = ElementType.TOPIC, interval = 1, reps = 1)
        assertFalse(newEngine(fake).gradeItem(topic, Grade.PASS).ok)

        val item = fake.addElement(type = ElementType.ITEM, interval = 1, reps = 1)
        assertFalse(newEngine(fake).gradeItem(item, 0).ok)
        assertFalse(newEngine(fake).gradeItem(item, 6).ok)
        assertEquals(1, fake.fields(item)!!.interval, "拒绝时 interval 不动")
        assertEquals(0, fake.historyRows.size, "拒绝时不追加历史")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Extract / Cloze（引擎入口，端到端）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun extractCreatesChildTopicWithSelectedTextAndMarksParent() {
        val body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
        val fake = newFake()
        val parent = fake.addElement(
            type = ElementType.TOPIC, af = 1.2, interval = 3, reps = 2,
            lastRep = firstDay, body = body
        )
        val engine = newEngine(fake)
        val r = engine.extract(parent, 21, 41)
        assertTrue(r.ok, r.message)
        assertTrue(r.newSlot > parent, "新槽位应当被分配：${r.newSlot}")

        // 子元素正文 = 选中的那段（P3 修复的关键，不是整篇）
        assertEquals("BBB second paragraph", fake.body(r.newSlot))
        assertEquals("BBB second paragraph", fake.title(r.newSlot))
        // 子元素是 Topic、AF 默认 1.2、pending
        val child = fake.fields(r.newSlot)!!
        assertEquals(ElementType.TOPIC, child.type)
        assertEquals(ElementState.PENDING, child.state)
        assertEquals(1.2, child.af, 1e-9)
        assertTrue(child.ordinal > 10000.0, "ordinal 应当被分配（10000+ 带）：${child.ordinal}")

        // 父元素正文带 extract 标记
        val marked = fake.body(parent)
        assertTrue(marked.contains("<SPAN class=extract>BBB second paragraph</SPAN>"), marked)
        // contents：挂成父元素的最后一个子元素
        assertEquals(r.newSlot, fake.children[parent]!!.last())
        // priority.sub：新槽位进队列
        assertTrue(r.newSlot in fake.priorityIds)
        assertEquals(1, fake.commits)
    }

    @Test
    fun extractRejectsEmptySelection() {
        val fake = newFake()
        val parent = fake.addElement(
            type = ElementType.TOPIC, interval = 3, reps = 2,
            lastRep = firstDay, body = "hello"
        )
        val r = newEngine(fake).extract(parent, 2, 2)
        assertFalse(r.ok)
        assertTrue(r.message.contains("empty selection"), r.message)
        assertEquals(0, fake.commits)
    }

    @Test
    fun clozeCreatesItemAtDefaultAF() {
        val body = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
        val fake = newFake()
        val parent = fake.addElement(
            type = ElementType.TOPIC, af = 1.2, interval = 3, reps = 2,
            lastRep = firstDay, body = body
        )
        val r = newEngine(fake).cloze(parent, 25, 31)
        assertTrue(r.ok, r.message)

        val item = fake.fields(r.newSlot)!!
        assertEquals(ElementType.ITEM, item.type, "Cloze 建的是 Item")
        assertEquals(3.92, item.af, 1e-9, "Cloze Item 初始 AF = 3.92")
        assertEquals(ElementState.PENDING, item.state)
        assertTrue(fake.body(r.newSlot).contains("<SPAN class=cloze>[...]</SPAN>"))
        assertTrue(fake.body(r.newSlot).contains("<SPAN class=clozed>second</SPAN>"))
        assertEquals(
            "AAA first paragraph BBB [.] paragraph CCC third paragraph",
            fake.title(r.newSlot)
        )
        // 父元素换成问题区形态
        assertEquals(Clozer.markClozeQuestion(body, 25, 31), fake.body(parent))
        assertTrue(r.newSlot in fake.priorityIds)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  构造器 / 工厂（C 模块反射用）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun reflectionConstructorIsAvailable() {
        val fake = newFake()
        val cls = Class.forName("com.supermemo.engine.DefaultLearningEngine")
        val ctor = cls.getConstructor(com.supermemo.core.CollectionWriter::class.java)
        val inst = ctor.newInstance(fake)
        assertTrue(inst is com.supermemo.core.LearningEngine)
        // 伴生工厂等价
        assertTrue(DefaultLearningEngine.create(fake) is com.supermemo.core.LearningEngine)
    }
}

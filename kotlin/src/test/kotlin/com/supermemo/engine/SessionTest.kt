package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 学习会话（DefaultLearningSession / ItemReview）的单元测试。
 *
 * 全部跑在 [FakeCollection] 上（真实 118 字节记录 + 真实 DefaultLearningEngine），
 * 不碰磁盘。日期口径：集合第 0 天 = [firstDay]，今天 = 第 [todayIndex] 天，
 * 所以 `lastRep = firstDay`、`interval <= todayIndex` 的元素就是今天到期。
 *
 * 覆盖任务书的 7 条要求：
 *   1. 只收到期元素；
 *   2. 顺序 = priority.sub；
 *   3. Topic 没有五档 / 没有翻面；
 *   4. Item 必须先翻面才能评分；
 *   5. 评分自动前进、进度递增；
 *   6. 全部做完 isFinished；
 *   7. Cloze 答案面只有那个词。
 */
class SessionTest {

    private val firstDay = 45900.0
    private val todayIndex = 10

    private fun fake() = FakeCollection(firstDayTdt = firstDay, todayDayIndex = todayIndex)

    private fun engine(f: FakeCollection): DefaultLearningEngine =
        DefaultLearningEngine(f).also { it.nowProvider = { f.nowTdt() } }

    private fun session(
        f: FakeCollection,
        clock: () -> Long = { 0L }
    ): DefaultLearningSession = DefaultLearningSession(f, engine(f), clock)

    // ══════════════════════════════════════════════════════════════════════
    //  1. 只收到期元素
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun sessionOnlyIncludesDueElements() {
        val f = fake()
        val dueTopic = f.addElement(
            type = ElementType.TOPIC, interval = 3, reps = 2,
            lastRep = firstDay, body = "topic due"
        )
        val dueItem = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 2, reps = 2,
            lastRep = firstDay, body = "item due"
        )
        val futureItem = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 50, reps = 5,
            lastRep = firstDay, body = "item not due"
        )

        val s = session(f)
        assertTrue(s.start(emptyList()), "有到期元素时会话应当开始")
        assertEquals(setOf(dueTopic, dueItem), s.queue().toSet())
        assertFalse(s.queue().contains(futureItem), "未到期元素不能进会话")

        // 显式把未到期元素传进来，也必须被剔除（start 的语义是「这些里面今天到期的」）
        val s2 = session(f)
        assertTrue(s2.start(listOf(futureItem, dueTopic)))
        assertEquals(listOf(dueTopic), s2.queue())
    }

    @Test
    fun newPendingElementIsDueNowAndIncluded() {
        val f = fake()
        // 新建还没学的元素：reps=0 / interval=0 / +1=0（pending）→ 原版 AIncludeNew=True 会收
        val fresh = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 0, reps = 0,
            state = ElementState.PENDING, body = "brand new"
        )
        val s = session(f)
        assertTrue(s.start(emptyList()))
        assertTrue(fresh in s.queue(), "新元素今天就算到期（原版 Learn 会带新卡）")
    }

    @Test
    fun sessionIgnoresRetiredAndNonLearningTypes() {
        val f = fake()
        f.addElement(
            type = ElementType.TOPIC, interval = 1, reps = 1,
            state = ElementState.RETIRED, body = "retired topic"
        )
        f.addElement(type = ElementType.CONCEPT, interval = 1, reps = 1, body = "concept")
        val live = f.addElement(type = ElementType.TOPIC, interval = 1, reps = 1, body = "live")

        val s = session(f)
        assertTrue(s.start(emptyList()))
        assertEquals(listOf(live), s.queue(), "退役元素 / Concept 不进 Learn 队列")
    }

    @Test
    fun emptyDueSetDoesNotStartASession() {
        val f = fake()
        f.addElement(type = ElementType.ITEM, af = 3.92, interval = 99, reps = 3, lastRep = firstDay)
        val s = session(f)
        assertFalse(s.start(emptyList()))
        assertTrue(s.isFinished())
        assertNull(s.current())
        assertEquals(0, s.progress().total)
        assertEquals("今天没有到期的元素", s.message())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 顺序 = priority.sub（不是到期时间）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun sessionOrderFollowsPrioritySubNotDueDate() {
        val f = fake()
        val a = f.addElement(type = ElementType.TOPIC, interval = 10, reps = 1, lastRep = firstDay, body = "a")
        val b = f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "b")
        val c = f.addElement(type = ElementType.TOPIC, interval = 5, reps = 1, lastRep = firstDay, body = "c")
        // 三个都到期（今天 = 第 10 天），但 priority.sub 的顺序是 c, b, a
        f.priorityIds.clear()
        f.priorityIds.addAll(listOf(c, b, a))

        val s = session(f)
        assertTrue(s.start(emptyList()))
        assertEquals(listOf(c, b, a), s.queue(), "按 priority.sub 出队，Topic/Item 混排")

        // 显式传入乱序也会被重新排成 priority 顺序
        val s2 = session(f)
        assertTrue(s2.start(listOf(a, c, b)))
        assertEquals(listOf(c, b, a), s2.queue())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. Topic：没有翻面、没有五档评分
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun topicHasNoFlipAndNoFiveGradeEntry() {
        val f = fake()
        val topic = f.addElement(
            type = ElementType.TOPIC, af = 1.2, interval = 3, reps = 2,
            lastRep = firstDay, body = "<html><body>Topic body</body></html>"
        )
        val e = engine(f)
        val s = DefaultLearningSession(f, e, { 0L })
        assertTrue(s.start(listOf(topic)))

        val card = s.current()!!
        assertEquals(ElementType.TOPIC, card.type)
        assertFalse(card.hasSeparateAnswer, "Topic 卡没有独立答案面")
        assertFalse(s.revealAnswer(), "Topic 没有「翻面」概念")

        val refused = s.gradeCurrent(Grade.PASS)
        assertFalse(refused.ok)
        assertTrue(refused.message.contains("Topic"), refused.message)
        assertEquals(3, f.fields(topic)!!.interval, "拒绝评分时一个字段都不写")
        assertEquals(0, f.historyRows.size)

        // 阶段 1 实测的引擎报错原样保留
        val direct = e.gradeItem(topic, Grade.PASS)
        assertFalse(direct.ok)
        assertTrue(direct.message.contains("not an Item"), direct.message)

        // ItemReview 本身也拒绝 Topic
        val review = ItemReview.of(f.element(topic)!!, f.body(topic))
        assertFalse(review.reveal())
        assertFalse(review.grade(e, Grade.PASS).ok)

        // Topic 的正确推进方式
        val next = s.nextRepetition()
        assertTrue(next.ok, next.message)
        assertTrue(s.isFinished())
        assertEquals(1, s.stats().topicNext)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. Item 必须先 revealAnswer 才能评分
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun itemMustBeRevealedBeforeGrading() {
        val f = fake()
        val item = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1,
            lastRep = firstDay, body = "question side"
        )
        val s = session(f)
        assertTrue(s.start(listOf(item)))
        val repsBefore = f.fields(item)!!.reps

        val refused = s.gradeCurrent(Grade.GOOD)
        assertFalse(refused.ok)
        assertTrue(refused.message.contains("显示答案"), refused.message)
        assertFalse(s.isRevealed())
        assertEquals(repsBefore, f.fields(item)!!.reps, "没翻面不能写 reps")
        assertTrue(f.historyFor(item).isEmpty(), "没翻面不能追加历史")
        assertEquals(0, f.commits, "没翻面不能提交事务")

        assertTrue(s.revealAnswer())
        assertTrue(s.isRevealed())
        assertEquals(1, s.stats().answersShown, "revealAnswer 计数")

        val graded = s.gradeCurrent(Grade.GOOD)
        assertTrue(graded.ok, graded.message)
        assertEquals(Grade.GOOD, f.historyFor(item).single().grade)
        assertEquals(repsBefore + 1, f.fields(item)!!.reps)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. 评分后自动 advance、进度递增
    //
    //  注：任务书说「做完的元素由 LearningEngine 内部挪到队尾」，但阶段 1 的
    //  Commands.gradeItem / topicNextRepetition 并没有调用 moveToQueueTail
    //  （只有 remember / reschedule / queue 会），而 Session 侧也没有重排入口
    //  （TxScope2.putQueueOrder 尚未实现）。所以这里只断言会话自身的进度，
    //  「挪队尾」记录为待补，见 KOTLIN_E_SESSION.md。
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun gradingAutoAdvancesAndProgressIncrements() {
        val f = fake()
        val first = f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "first")
        val second = f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "second")
        f.priorityIds.clear()
        f.priorityIds.addAll(listOf(first, second))

        val s = session(f)
        assertTrue(s.start(emptyList()))
        assertEquals(0, s.progress().done)
        assertEquals(2, s.progress().total)
        assertEquals(first, s.current()!!.slot)
        // 会话队列是 start 时的快照：之后引擎怎么动 priority.sub 都不影响本会话顺序
        assertEquals(listOf(first, second), s.queue())

        assertTrue(s.revealAnswer())
        assertTrue(s.gradeCurrent(Grade.PASS).ok)

        assertEquals(1, s.progress().done, "评分后进度 +1")
        assertEquals(1, s.progress().remaining)
        assertEquals(second, s.current()!!.slot, "评分后自动前进到下一张")
        assertFalse(s.isRevealed(), "新卡回到问题面")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 全部做完 → isFinished
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun everyCardGradedFinishesTheSession() {
        val f = fake()
        f.addElement(type = ElementType.TOPIC, interval = 2, reps = 1, lastRep = firstDay, body = "topic")
        f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "item1")
        f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "item2")

        val s = session(f)
        assertTrue(s.start(emptyList()))
        var guard = 0
        while (!s.isFinished() && guard++ < 10) {
            val card = s.current()!!
            if (card.type == ElementType.TOPIC) {
                assertTrue(s.nextRepetition().ok)
            } else {
                assertTrue(s.revealAnswer())
                assertTrue(s.gradeCurrent(Grade.GOOD).ok)
            }
        }

        assertTrue(s.isFinished(), "三张都做完后会话结束")
        assertNull(s.current())
        val progress = s.progress()
        assertEquals(3, progress.done)
        assertEquals(0, progress.remaining)
        assertEquals(3, progress.total)

        val stats = s.stats()
        assertEquals(3, stats.total)
        assertEquals(3, stats.reviewed)
        assertEquals(2, stats.gradedTotal)
        assertEquals(1, stats.topicNext)
        assertTrue(stats.finished)
    }

    @Test
    fun topicDoneRetiresAndAdvances() {
        val f = fake()
        val t1 = f.addElement(type = ElementType.TOPIC, interval = 2, reps = 1, lastRep = firstDay, body = "t1")
        val t2 = f.addElement(type = ElementType.TOPIC, interval = 2, reps = 1, lastRep = firstDay, body = "t2")
        f.priorityIds.clear()
        f.priorityIds.addAll(listOf(t1, t2))

        val s = session(f)
        assertTrue(s.start(emptyList()))
        val done = s.doneTopic()
        assertTrue(done.ok, done.message)
        assertEquals(ElementState.RETIRED, f.fields(t1)!!.state)
        assertEquals(t2, s.current()!!.slot)
        assertEquals(1, s.stats().topicDone)
        assertEquals(1, s.progress().done)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. Cloze 的答案面只有那个词
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun clozeCardAnswerIsOnlyTheWord() {
        val source = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
        // 与 Clozer 主流程完全同一条正文形态（Q + A 标记写在同一段里）
        val itemBody = Clozer.markClozeItemBody(source, 25, 31)
        assertTrue(itemBody.contains("<SPAN class=clozed>second</SPAN>"), itemBody)

        val f = fake()
        val item = f.addElement(
            type = ElementType.ITEM, af = Clozer.CLOZE_AF, interval = 1, reps = 1,
            lastRep = firstDay, body = itemBody
        )
        val s = session(f)
        assertTrue(s.start(listOf(item)))

        val card = s.current()!!
        assertTrue(card.hasSeparateAnswer, "Cloze 有独立答案面")
        assertEquals("second", card.answer, "答案面只有那个词（不是整篇正文，P11）")
        assertFalse(card.question.contains("second"), "问题面不能泄题")
        assertTrue(card.question.contains("[...]"), "问题面保留挖空占位")

        val review = ItemReview.of(f.element(item)!!, itemBody)
        assertTrue(review.isCloze)
        assertEquals(Clozer.questionViewOf(itemBody), review.questionHtml)
        assertEquals(Clozer.answerViewOf(itemBody), review.answerHtml)
        assertTrue(review.answerHtml.contains("second"), review.answerHtml)
        assertTrue(review.answerHtml.contains("paragraph"), review.answerHtml)
        assertTrue(
            review.answerHtml.length > card.answer.length,
            "整段上下文保留在 ItemReview.answerHtml，SessionCard.answer 才是那个词"
        )

        // Cloze 也是 Item：翻面后五档评分
        assertTrue(s.revealAnswer())
        val graded = s.gradeCurrent(Grade.BRIGHT)
        assertTrue(graded.ok, graded.message)
        assertEquals(Grade.BRIGHT, f.historyFor(item).single().grade)
    }

    @Test
    fun plainItemFlipsToTheSameBody() {
        val f = fake()
        val item = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1,
            lastRep = firstDay, body = "plain question and answer"
        )
        val s = session(f)
        assertTrue(s.start(listOf(item)))
        val card = s.current()!!
        assertFalse(card.hasSeparateAnswer, "普通 Item 没有独立答案区")
        assertEquals(card.question, card.answer, "普通 Item 翻面后显示同一段正文")
        assertTrue(s.revealAnswer(), "普通 Item 仍然有「翻面」动作（显示同一段正文）")
        assertTrue(s.gradeCurrent(Grade.PASS).ok)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  跳过 / 统计
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun skipAdvancesWithoutWritingAnything() {
        val f = fake()
        f.addElement(type = ElementType.TOPIC, interval = 2, reps = 1, lastRep = firstDay, body = "t1")
        val t2 = f.addElement(type = ElementType.TOPIC, interval = 2, reps = 1, lastRep = firstDay, body = "t2")
        val s = session(f)
        assertTrue(s.start(emptyList()))

        assertTrue(s.skipCurrent())
        assertEquals(1, s.progress().done)
        assertEquals(t2, s.current()!!.slot)
        assertEquals(0, f.commits, "跳过不提交事务")
        assertEquals(0, f.historyRows.size, "跳过不追加历史")
        assertEquals(1, s.stats().skipped)
        assertEquals(0, s.stats().reviewed)
    }

    @Test
    fun statsTrackAnswersGradesAndElapsed() {
        val f = fake()
        val item = f.addElement(
            type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1,
            lastRep = firstDay, body = "q"
        )
        var now = 1_000L
        val s = DefaultLearningSession(f, engine(f)) { now }
        assertTrue(s.start(listOf(item)))
        assertTrue(s.revealAnswer())
        now += 2_500L
        assertTrue(s.gradeCurrent(Grade.BRIGHT).ok)

        val stats = s.stats()
        assertEquals(1, stats.total)
        assertEquals(1, stats.reviewed)
        assertEquals(1, stats.answersShown)
        assertEquals(1, stats.bright)
        assertEquals(0, stats.bad)
        assertEquals(1, stats.gradedTotal)
        assertEquals(2_500L, stats.elapsedMs)
        assertTrue(stats.finished)
    }

    @Test
    fun restartingResetsTheSessionState() {
        val f = fake()
        val item = f.addElement(type = ElementType.ITEM, af = 3.92, interval = 1, reps = 1, lastRep = firstDay, body = "q")
        val s = session(f)
        assertTrue(s.start(listOf(item)))
        assertTrue(s.revealAnswer())
        assertEquals(1, s.stats().answersShown)

        // 再次 start：统计/索引全部归零（队列按当时的数据重算）
        // 这里故意不评分：评分会把元素推到未来，下次 start 就不该再收它
        assertTrue(s.start(listOf(item)))
        assertEquals(0, s.progress().done)
        assertEquals(0, s.stats().reviewed)
        assertEquals(0, s.stats().answersShown)
        assertFalse(s.isRevealed())
    }
}

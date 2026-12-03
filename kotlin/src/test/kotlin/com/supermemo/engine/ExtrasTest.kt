package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.TxScope
import com.supermemo.ui.extras.AncestorsModel
import com.supermemo.ui.extras.BackStack
import com.supermemo.ui.extras.CssStyle
import com.supermemo.ui.extras.ExtrasPrefs
import com.supermemo.ui.extras.FitTransform
import com.supermemo.ui.extras.HitAreaModel
import com.supermemo.ui.extras.HitGeometry
import com.supermemo.ui.extras.HitGeometryFit
import com.supermemo.ui.extras.HitMode
import com.supermemo.ui.extras.HitPoint
import com.supermemo.ui.extras.IniText
import com.supermemo.ui.extras.MercyChart
import com.supermemo.ui.extras.MercyWeights
import com.supermemo.ui.extras.MercyWeightsCodec
import com.supermemo.ui.extras.PlanChoiceMethod
import com.supermemo.ui.extras.PlanParams
import com.supermemo.ui.extras.PlanParamsStore
import com.supermemo.ui.extras.SimChart
import com.supermemo.ui.extras.StylesheetStore
import com.supermemo.ui.extras.TColorUtil
import com.supermemo.ui.extras.TasklistCodec
import com.supermemo.ui.extras.TasklistRecord
import com.supermemo.ui.extras.TasklistStore
import java.io.File
import java.nio.charset.Charset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * R 模块（最后 10 个窗体）单测。
 *
 * 覆盖任务书的 7 类要求：
 *   1. Mercy：候选选择 / 改后负载下降 / 模拟不写盘 / 写回 +16 / 事务回滚
 *   2. 学习模拟：到期数符合 Scheduler 公式 / 每天上限与积压 / 新卡
 *   3. 拼写：找出人为错词、不误报常用词、建议来自真实词典
 *   4. 祖先链：根到当前的祖先序列与子树计数
 *   5. 返回栈：push / back / forward 行为
 *   6. UI 组件逻辑：Mercy 权重百分比、热区几何、样式表、任务清单、计划参数、
 *      图表几何、设置存取
 *   7. 事务回滚：写一半抛异常时元素记录逐字节还原
 *
 * 碰盘的测试一律在 `%SM19_PROBE%\kt_runs\KT_<name>_<pid>_<seq>_<nano>` 下的
 * 唯一目录里，绝不写 `C:\supermemo\systems\`。
 */
class ExtrasTest {

    // ================================================================
    //  1. Mercy
    // ================================================================

    private fun mercyFixture(): FakeCollection {
        val fc = FakeCollection()
        // 1: Topic，已逾期（上次 6 天前，interval 5 -> 到期 -1）
        fc.addElement(
            type = ElementType.TOPIC, title = "overdue topic", interval = 5,
            lastRep = fc.firstDayTdt - 6, reps = 3, af = 1.3
        )
        // 2: Item，明天到期（上次 1 天前，interval 2 -> 到期 +1）
        fc.addElement(
            type = ElementType.ITEM, title = "tomorrow item", interval = 2,
            lastRep = fc.firstDayTdt - 1, reps = 2, af = 2.0
        )
        // 3: Item，+29 天到期（窗口外）
        fc.addElement(
            type = ElementType.ITEM, title = "far item", interval = 30,
            lastRep = fc.firstDayTdt - 1, reps = 2, af = 2.5
        )
        // 4: 从未排程的 pending
        fc.addElement(type = ElementType.TOPIC, title = "fresh", interval = 0, reps = 0)
        // 5: 已退役
        fc.addElement(
            type = ElementType.ITEM, title = "retired", interval = 5,
            lastRep = fc.firstDayTdt - 6, reps = 3, state = ElementState.RETIRED
        )
        // 6: Concept（不是学习元素）
        fc.addElement(
            type = ElementType.CONCEPT, title = "concept", interval = 5,
            lastRep = fc.firstDayTdt - 6, reps = 3
        )
        // 7: Topic，+15 天到期（只在 considerFuture + gather=20 时进窗口）
        fc.addElement(
            type = ElementType.TOPIC, title = "gather topic", interval = 16,
            lastRep = fc.firstDayTdt - 1, reps = 2, af = 1.25
        )
        return fc
    }

    @Test
    fun mercyCollectsOverdueAndSoonOnly() {
        val fc = mercyFixture()
        val params = MercyService.Params(itemsPerDay = 4, reschedDays = 7, gatherDays = 14)
        val c = MercyService.collectCandidates(fc, params, today = fc.firstDayTdt)
        assertEquals(listOf(1, 2), c.map { it.slot }, "只收窗口内、未退役、已排程的 Topic/Item")

        val future = params.copy(considerFuture = true, gatherDays = 20)
        val c2 = MercyService.collectCandidates(fc, future, today = fc.firstDayTdt)
        assertEquals(listOf(1, 2, 7), c2.map { it.slot }, "考虑未来重复时窗口扩到 Gather")
    }

    @Test
    fun mercyPlanSpreadsPerDayAndDropsPeak() {
        val fc = FakeCollection()
        for (i in 1..12) {
            fc.addElement(
                type = ElementType.ITEM, title = "due $i", interval = 10,
                lastRep = fc.firstDayTdt - 10, reps = 1, af = 2.0
            )
        }
        val p = MercyService.Params(itemsPerDay = 4, reschedDays = 3)
        val plan = MercyService.plan(fc, p, today = fc.firstDayTdt)
        assertEquals(12, plan.outstanding)
        assertEquals(12, plan.affected)
        assertEquals(0, plan.skipped)
        assertEquals(listOf(1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3), plan.entries.map { it.dayOffset })
        assertEquals(12, plan.load.first { it.dayOffset == 0 }.before)
        assertEquals(0, plan.load.first { it.dayOffset == 0 }.after)
        assertEquals(listOf(4, 4, 4), (1..3).map { d -> plan.load.first { it.dayOffset == d }.after })
        assertTrue(plan.maxAfter < plan.maxBefore, "峰值必须下降: ${plan.maxBefore} -> ${plan.maxAfter}")
        assertTrue(plan.entries.all { it.oldInterval == 10 })
        // 上次复习在 10 天前：目标第 1/2/3 天 -> interval 11/12/13
        assertEquals(
            listOf(11, 11, 11, 11, 12, 12, 12, 12, 13, 13, 13, 13),
            plan.entries.map { it.newInterval }
        )
    }

    @Test
    fun mercyPlanLimitsToBudget() {
        val fc = FakeCollection()
        for (i in 1..20) {
            fc.addElement(
                type = ElementType.TOPIC, title = "t$i", interval = 7,
                lastRep = fc.firstDayTdt - 7, reps = 1, af = 1.2
            )
        }
        val plan = MercyService.plan(
            fc, MercyService.Params(itemsPerDay = 3, reschedDays = 2), today = fc.firstDayTdt
        )
        assertEquals(20, plan.outstanding)
        assertEquals(6, plan.affected)
        assertEquals(14, plan.skipped)
        assertEquals(6, plan.entries.size)
    }

    @Test
    fun mercySimulationWritesNothing() {
        val fc = mercyFixture()
        val before = fc.records.mapValues { it.value.copyOf() }
        val commitsBefore = fc.commits
        repeat(3) {
            MercyService.plan(
                fc, MercyService.Params(itemsPerDay = 2, reschedDays = 5), today = fc.firstDayTdt
            )
        }
        assertEquals(before.keys, fc.records.keys)
        for ((slot, bytes) in before) {
            assertTrue(bytes.contentEquals(fc.records[slot]), "模拟模式不能改槽位 $slot 的字节")
        }
        assertEquals(commitsBefore, fc.commits, "模拟模式不能开事务")
    }

    @Test
    fun mercyApplyWritesOnlyInterval() {
        val fc = mercyFixture()
        val plan = MercyService.plan(
            fc, MercyService.Params(itemsPerDay = 4, reschedDays = 3), today = fc.firstDayTdt
        )
        val beforeLastRep = fc.records.mapValues {
            ElementBytes.f64(it.value, ElementBytes.OFF_LAST_REP)
        }
        val beforeInterval = fc.records.mapValues {
            ElementBytes.u16(it.value, ElementBytes.OFF_INTERVAL)
        }
        val beforeBytes = fc.records.mapValues { it.value.copyOf() }
        val written = MercyService.apply(fc, plan)
        assertEquals(plan.entries.size, written)
        assertEquals(1, fc.commits, "写回要走一次事务")

        for (e in plan.entries) {
            val f = fc.fields(e.slot)!!
            assertEquals(e.newInterval, f.interval, "槽位 ${e.slot} 的 +16")
            assertEquals(beforeLastRep[e.slot]!!, f.lastRep, 0.0, "只改 +16，+20 不动")
            // 到期日 = dayOf(+20) + new interval（绝对天号）
            assertEquals(e.newDueDay, Math.floor(f.lastRep).toInt() + f.interval)
            val afterBytes = fc.records[e.slot]!!
            val oldBytes = beforeBytes[e.slot]!!
            for (i in oldBytes.indices) {
                if (i == ElementBytes.OFF_INTERVAL || i == ElementBytes.OFF_INTERVAL + 1) continue
                assertEquals(oldBytes[i], afterBytes[i], "槽位 ${e.slot} 字节 $i 不该变")
            }
            assertEquals(beforeInterval[e.slot], e.oldInterval)
        }
        // 非候选槽位（3: +29 天、4: pending、5: 退役、6: concept、7: +15 天）一个字节都不动
        for (slot in listOf(3, 4, 5, 6, 7)) {
            assertTrue(beforeBytes[slot]!!.contentEquals(fc.records[slot]!!), "非候选槽位 $slot 不能动")
        }
    }

    @Test
    fun mercyApplyRollsBackOnFailure() {
        val fc = FakeCollection()
        for (i in 1..4) {
            fc.addElement(
                type = ElementType.ITEM, title = "x$i", interval = 10,
                lastRep = fc.firstDayTdt - 10, reps = 1, af = 2.0
            )
        }
        val plan = MercyService.plan(
            fc, MercyService.Params(itemsPerDay = 2, reschedDays = 2), today = fc.firstDayTdt
        )
        val before = fc.records.mapValues { it.value.copyOf() }
        val failing: CollectionWriter = FailingWriter(fc, failAfter = 1)

        val thrown = assertFailsWith<IllegalStateException> {
            MercyService.apply(failing, plan)
        }
        assertEquals("boom", thrown.message)
        for ((slot, bytes) in before) {
            assertTrue(bytes.contentEquals(fc.records[slot]), "事务失败后槽位 $slot 必须还原")
        }
        assertEquals(0, fc.commits, "失败的事务不提交")
    }

    @Test
    fun mercyParamsNormalizeAndWindow() {
        val bad = MercyService.Params(itemsPerDay = 0, reschedDays = -3, gatherDays = 0)
        val p = bad.normalized()
        assertEquals(1, p.itemsPerDay)
        assertEquals(1, p.reschedDays)
        assertEquals(1, p.gatherDays)
        assertEquals(5, MercyService.Params(reschedDays = 5, gatherDays = 20).windowDays)
        assertEquals(
            20,
            MercyService.Params(reschedDays = 5, gatherDays = 20, considerFuture = true).windowDays
        )
    }

    @Test
    fun mercyChartScalesBarsToSameAxis() {
        val load = listOf(
            MercyService.DayLoad(0, 10, 2),
            MercyService.DayLoad(1, 4, 4)
        )
        val max = MercyChart.maxValue(load)
        assertEquals(10, max)
        val bars = MercyChart.bars(load, max, 100f)
        assertEquals(100f, bars[0].before, 0.001f)
        assertEquals(20f, bars[0].after, 0.001f)
        assertEquals(40f, bars[1].before, 0.001f)
        assertEquals(40f, bars[1].after, 0.001f)
    }

    // ================================================================
    //  2. LearnSim
    // ================================================================

    private fun itemCard(slot: Int, interval: Int, af: Double, due: Int): LearnSim.Card =
        LearnSim.Card(slot, ElementType.ITEM, interval, af, due)

    private fun topicCard(slot: Int, interval: Int, af: Double, due: Int): LearnSim.Card =
        LearnSim.Card(slot, ElementType.TOPIC, interval, af, due)

    @Test
    fun simItemDueFollowsSchedulerFormula() {
        val card = itemCard(1, interval = 10, af = 2.0, due = 0)
        val params = LearnSim.Params(days = 40, dailyLimit = 200, explicitGrades = listOf(4))
        val r = LearnSim.simulate(null, params, cards = listOf(card))

        // interval = ceil(10 * 2.0) = 20；AF' = 1.2 + 0.8 * F(4)
        val expected = Scheduler.itemRepeat(10, 2.0, 4)
        assertEquals(20, expected.newInterval)
        assertEquals(expected.newAF, Scheduler.itemNextAF(2.0, 4), 1e-12)

        assertEquals(1, r.days[0].reviewed)
        assertEquals(0, r.days[0].backlog)
        for (d in 1 until 20) assertEquals(0, r.days[d].due, "第 $d 天没有到期")
        assertEquals(1, r.days[20].due)
        assertEquals(1, r.days[20].reviewed)
        assertEquals(2, r.totalReviews)
        assertEquals(0, r.totalNew)
        // 第 20 天又复习了一次：最终 interval/AF 必须等于 Scheduler 的第二次结果
        val second = Scheduler.itemRepeat(20, expected.newAF, 4)
        assertEquals(second.newInterval, card.interval)
        assertEquals(second.newAF, card.af, 1e-12)
        assertEquals(20 + second.newInterval, card.dueDay)
    }

    @Test
    fun simTopicUsesTopicFormula() {
        val card = topicCard(2, interval = 10, af = 1.2, due = 0)
        val params = LearnSim.Params(days = 20, dailyLimit = 100)
        val r = LearnSim.simulate(null, params, cards = listOf(card))
        // topicNominalInterval(10, 1.2) = Round(12) + J(1) = 13
        assertEquals(13, Scheduler.topicNominalInterval(10, 1.2))
        assertEquals(1, r.days[0].reviewed)
        assertEquals(0, r.days[12].due)
        assertEquals(1, r.days[13].due)
        // 第 13 天第二次复习后：interval = topicNominalInterval(13, AF')
        val first = Scheduler.topicRepeat(10, 1.2)!!
        assertEquals(13, first.newInterval)
        val second = Scheduler.topicRepeat(13, first.newAF)!!
        assertEquals(second.newInterval, card.interval)
        assertEquals(second.newAF, card.af, 1e-12)
    }

    @Test
    fun simDailyLimitCreatesBacklog() {
        val cards = (1..10).map { itemCard(it, interval = 5, af = 1.5, due = 0) }
        val params = LearnSim.Params(days = 3, dailyLimit = 4, explicitGrades = listOf(4))
        val r = LearnSim.simulate(null, params, cards = cards)
        assertEquals(listOf(10, 6, 2), r.days.map { it.due })
        assertEquals(listOf(4, 4, 2), r.days.map { it.reviewed })
        assertEquals(listOf(6, 2, 0), r.days.map { it.backlog })
        assertEquals(10, r.totalReviews)
    }

    @Test
    fun simNewCardsUseRemainingBudget() {
        val params = LearnSim.Params(
            days = 2, dailyLimit = 200, newPerDay = 5, explicitGrades = listOf(4)
        )
        val r = LearnSim.simulate(null, params, cards = emptyList())
        assertEquals(5, r.days[0].newCards)
        assertEquals(0, r.days[0].due)
        assertEquals(5, r.days[1].due, "新卡第一天学、第二天到期")
        assertEquals(5, r.days[1].reviewed)
        assertEquals(5, r.days[1].newCards)
        assertEquals(10, r.totalNew)
    }

    @Test
    fun simGradePickerFollowsWeights() {
        val picker = LearnSim.GradePicker(LearnSim.Params(gradeWeights = listOf(1, 1, 3, 4, 1)))
        val cycle = picker.cycleGrades()
        assertEquals(10, cycle.size)
        assertEquals(1, cycle.count { it == 1 })
        assertEquals(1, cycle.count { it == 2 })
        assertEquals(3, cycle.count { it == 3 })
        assertEquals(4, cycle.count { it == 4 })
        assertEquals(1, cycle.count { it == 5 })
        val pct = LearnSim.gradePercents(listOf(1, 1, 3, 4, 1))
        assertEquals(10.0, pct[0], 1e-9)
        assertEquals(40.0, pct[3], 1e-9)
        assertEquals(100.0, pct.sum(), 1e-9)
    }

    @Test
    fun simFromCollectionUsesRealDueDay() {
        val fc = FakeCollection()
        val s = fc.addElement(type = ElementType.ITEM, interval = 5, lastRep = fc.firstDayTdt - 2)
        val cards = LearnSim.fromCollection(fc)
        assertEquals(1, cards.size)
        // dayIndex(lastRep) = -2；到期 = -2 + 5 = 3
        assertEquals(3, cards[0].dueDay)
        assertEquals(s, cards[0].slot)
    }

    @Test
    fun simClampsOverdueToToday() {
        val fc = FakeCollection()
        fc.addElement(type = ElementType.TOPIC, interval = 5, lastRep = fc.firstDayTdt - 30)
        val cards = LearnSim.fromCollection(fc)
        assertEquals(0, cards[0].dueDay, "逾期卡夹到今天")
    }

    @Test
    fun simChartGeometryStaysInsideCanvas() {
        val cards = (1..3).map { itemCard(it, 5, 2.0, 0) }
        val r = LearnSim.simulate(
            null, LearnSim.Params(days = 10, dailyLimit = 2, explicitGrades = listOf(4)), cards
        )
        val max = SimChart.maxValue(r.days)
        assertTrue(max >= 1)
        val pts = SimChart.points(r.days, SimChart.Series.BURDEN, width = 200f, height = 100f, inset = 10f)
        assertEquals(10, pts.size)
        assertEquals(10f, pts.first().x, 1e-4f)
        assertEquals(200f, pts.last().x, 1e-4f)
        assertTrue(pts.all { it.y in 0f..100f })
        assertTrue(SimChart.pathData(pts).startsWith("M "))
        assertTrue(SimChart.summary(r).any { it.first == "模拟天数" && it.second == "10" })
    }

    // ================================================================
    //  3. SpellCheck
    // ================================================================

    @Test
    fun spellFindsInjectedTypos() {
        val d = SpellCheck.Dictionary()
        val report = d.analyze("<p>This sentense has teh recieve speling mistakes.</p>")
        val unknown = report.unknownWords
        assertTrue("teh" in unknown, "teh 应被标出: $unknown")
        assertTrue("recieve" in unknown, "recieve 应被标出: $unknown")
        assertTrue("speling" in unknown, "speling 应被标出: $unknown")
        assertTrue("sentense" in unknown, "sentense 应被标出: $unknown")
        assertFalse("this" in unknown)
        assertFalse("mistakes" in unknown)
    }

    @Test
    fun spellDoesNotFlagCommonWords() {
        val d = SpellCheck.Dictionary()
        val report = d.analyze(
            "<p>The quick brown fox jumps over the lazy dog.</p>" +
                "<p>Question: What is the capital of France?</p><p>Answer: Paris.</p>"
        )
        assertEquals(emptyList(), report.unknownWords, "常用词/预览文本不能误报")
        assertTrue(report.scanned >= 15)
    }

    @Test
    fun spellIgnoresTagsEntitiesAndUrls() {
        val d = SpellCheck.Dictionary()
        val report = d.analyze(
            """<span class="xyzzy">the dog</span> &nbsp; http://example.com/xyzzy """
        )
        assertEquals(emptyList(), report.unknownWords, "标签名/实体/URL 不参与检查")
    }

    @Test
    fun spellSuggestsRealDictionaryWords() {
        val d = SpellCheck.Dictionary()
        assertTrue("receive" in d.suggestions("recieve"), "建议必须来自真实词典")
        assertTrue("the" in d.suggestions("teh"))
    }

    @Test
    fun spellCollectionWordsExpandDictionary() {
        val fc = FakeCollection()
        fc.addElement(title = "Zorkmid", body = "<p>The zorkmid protocol.</p>")
        val d = SpellCheck.Dictionary.fromCollection(fc)
        assertTrue(d.contains("zorkmid"), "集合正文里的词应进索引")
        assertEquals(emptyList(), d.analyze("the zorkmid").unknownWords)
    }

    @Test
    fun spellApplyReplacementsUsesOffsets() {
        val html = "<p>teh dog and teh cat</p>"
        val first = SpellCheck.tokenizeVisible(html).first { it.word == "teh" }
        val out = SpellCheck.applyReplacements(html, listOf(Triple(first.start, first.end, "the")))
        assertEquals("<p>the dog and teh cat</p>", out)
        val toks = SpellCheck.tokenizeVisible(html).filter { it.word == "teh" }
        val all = SpellCheck.applyReplacements(html, toks.map { Triple(it.start, it.end, "the") })
        assertEquals("<p>the dog and the cat</p>", all)
    }

    @Test
    fun spellUserDictionaryPersists() {
        val file = File(tempDir("spell"), "spell-user.txt")
        val d = SpellCheck.Dictionary.loadUserDictionary(file)
        assertTrue(d.add("zorkmid"))
        d.saveUserDictionary(file)
        assertTrue(file.isFile)
        val reloaded = SpellCheck.Dictionary.loadUserDictionary(file)
        assertTrue(reloaded.contains("zorkmid"))
        assertEquals(listOf("zorkmid"), reloaded.userDictionary())
    }

    @Test
    fun spellSkipsAcronymsAndChinese() {
        val d = SpellCheck.Dictionary()
        val report = d.analyze("<p>HTML SMP URL 这是中文 the end</p>")
        assertEquals(emptyList(), report.unknownWords)
    }

    // ================================================================
    //  4. Ancestors
    // ================================================================

    private fun ancestorFixture(): FakeCollection {
        val fc = FakeCollection()
        val a = fc.addElement(title = "Root")
        val b = fc.addElement(title = "Chapter")
        val c = fc.addElement(title = "Section")
        val d = fc.addElement(title = "Leaf")
        val e = fc.addElement(title = "Sibling")
        fc.children[a] = mutableListOf(b)
        fc.children[b] = mutableListOf(c, e)
        fc.children[c] = mutableListOf(d)
        return fc
    }

    @Test
    fun ancestorChainRootToCurrent() {
        val fc = ancestorFixture()
        val chain = AncestorsModel.chain(fc, slot = 4)
        assertEquals(listOf(1, 2, 3, 4), chain.map { it.slot }, "根 -> 当前")
        assertEquals(listOf("Root", "Chapter", "Section", "Leaf"), chain.map { it.title })
        assertTrue(chain.last().isCurrent)
        assertFalse(chain.dropLast(1).any { it.isCurrent })
        assertEquals(listOf(5, 4, 2, 1), chain.map { it.subtree })
        assertEquals(listOf(1, 2, 1, 0), chain.map { it.childCount })
        assertTrue(chain.last().label().contains("<current>"))
    }

    @Test
    fun ancestorBreadcrumbAndMiddle() {
        val fc = ancestorFixture()
        val chain = AncestorsModel.chain(fc, slot = 4)
        assertEquals("Root \u203A Chapter \u203A Section \u203A Leaf", AncestorsModel.breadcrumb(chain))
        assertEquals(listOf(2, 3), AncestorsModel.middle(chain).map { it.slot })
        assertEquals(2, AncestorsModel.indexOf(chain, 3))
        assertEquals(-1, AncestorsModel.indexOf(chain, 99))
    }

    @Test
    fun ancestorUnknownOrRootSlot() {
        val fc = ancestorFixture()
        assertEquals(emptyList(), AncestorsModel.chain(fc, slot = 999))
        assertEquals(emptyList(), AncestorsModel.chain(fc, slot = 0))
        val root = AncestorsModel.chain(fc, slot = 1)
        assertEquals(listOf(1), root.map { it.slot })
        assertEquals(5, root[0].subtree)
    }

    // ================================================================
    //  5. BackStack
    // ================================================================

    @Test
    fun backStackPushBackForward() {
        val s = BackStack(initial = 1)
        assertFalse(s.canGoBack)
        assertTrue(s.push(2))
        assertTrue(s.push(3))
        assertEquals(3, s.current)
        assertEquals(listOf(1, 2), s.backHistory())
        assertEquals(2, s.back())
        assertEquals(1, s.back())
        assertNull(s.back(), "到头了")
        assertTrue(s.canGoForward)
        assertEquals(2, s.forward())
        assertEquals(3, s.forward())
        assertNull(s.forward())
    }

    @Test
    fun backStackSameSlotIsNotRecorded() {
        val s = BackStack(initial = 5)
        assertFalse(s.push(5))
        assertEquals(0, s.backDepth)
        assertEquals(5, s.current)
    }

    @Test
    fun backStackPushClearsForward() {
        val s = BackStack(initial = 1)
        s.push(2)
        s.push(3)
        s.back()
        assertTrue(s.canGoForward)
        s.push(9)
        assertFalse(s.canGoForward, "新跳转清空前进栈")
        assertEquals(listOf(1, 2), s.backHistory())
        assertEquals(9, s.current)
    }

    @Test
    fun backStackCapacityKeepsRecent() {
        val s = BackStack(initial = 0, capacity = 3)
        for (i in 1..5) s.push(i)
        assertEquals(3, s.backDepth)
        assertEquals(listOf(2, 3, 4), s.backHistory())
        assertEquals(5, s.current)
    }

    @Test
    fun backStackResetClearsHistory() {
        val s = BackStack(initial = 1)
        s.push(2)
        s.push(3)
        s.reset(42)
        assertEquals(42, s.current)
        assertFalse(s.canGoBack)
        assertFalse(s.canGoForward)
        assertEquals(listOf(42), s.trail())
    }

    // ================================================================
    //  6. UI 组件逻辑
    // ================================================================

    @Test
    fun mercyWeightsPercentages() {
        val w = MercyWeights(priority = 10, lateness = 0, investment = 0, easiness = 0, recency = 0)
        assertEquals(100.0, w.percents()[0], 1e-9)
        assertEquals(listOf(0.0, 0.0, 0.0, 0.0), w.percents().drop(1))
        assertEquals("100.0%", w.percentText(0))
        val zero = MercyWeights(0, 0, 0, 0, 0)
        assertEquals(List(5) { 0.0 }, zero.percents())
        assertEquals(0, zero.total)
        val defaults = MercyWeights.defaults()
        assertTrue(defaults.percents().all { kotlin.math.abs(it - 20.0) < 1e-9 })
        assertEquals(MercyWeights(), defaults.reset())
        assertEquals(4, MercyWeights.MODES.size)
        assertTrue(defaults.modeLabel().isNotBlank())
    }

    @Test
    fun mercyWeightsCodecRoundTrip() {
        val root = tempDir("mercyini")
        File(root, "collection.ini").writeText(
            "; keep me\r\n[Learning]\r\nForgetting index=10\r\n", Charsets.ISO_8859_1
        )
        val prefsFile = File(root, "extras.properties")
        val w = MercyWeights(priority = 7, lateness = 3, investment = 5, easiness = 8, recency = 1, mode = 2)
        assertTrue(MercyWeightsCodec.save(root, ExtrasPrefs(prefsFile), w))
        val loaded = MercyWeightsCodec.load(root, ExtrasPrefs(prefsFile))
        assertEquals(w, loaded)
        val text = String(File(root, "collection.ini").readBytes(), Charsets.ISO_8859_1)
        assertTrue(text.contains("; keep me"))
        assertTrue(text.contains("[Learning]"))
        assertTrue(text.contains("Forgetting index=10"))
        assertTrue(text.contains("Priority=7"))
        val noRoot = MercyWeightsCodec.load(null, ExtrasPrefs(prefsFile))
        assertEquals(w, noRoot)
    }

    @Test
    fun hitAreaCommandAndParse() {
        val m = HitAreaModel(mode = HitMode.DRAG_MATCH)
        m.add(10, 20)
        m.add(30, 40)
        m.add(50, 60)
        assertEquals("DragMatch(10,20,30,40,50,60)", m.commandText())
        assertEquals("10,20 30,40 50,60", m.coordinateText())
        assertTrue(m.close())
        assertTrue(m.canClose)
        assertEquals(3, m.size)

        val parsed = HitAreaModel.parseCoordinates("HitTest(10,20 30,40 50,60)")
        assertNotNull(parsed)
        assertEquals(3, parsed!!.size)
        assertEquals(HitPoint(30, 40), parsed[1])
        assertEquals(HitMode.HIT_TEST, HitAreaModel.parseMode("HitTest(1,2,3,4)"))
        assertNull(HitAreaModel.parseCoordinates("10,20 30"))
        assertNull(HitAreaModel.parseCoordinates("nothing here"))

        val box = m.boundingBox()
        assertEquals(10, box!!.left)
        assertEquals(60, box.bottom)
        m.undo()
        assertEquals(2, m.size)
        assertFalse(m.canClose)
    }

    @Test
    fun hitPointInPolygonAndDistance() {
        val square = listOf(HitPoint(0, 0), HitPoint(100, 0), HitPoint(100, 100), HitPoint(0, 100))
        assertTrue(HitGeometry.pointInPolygon(square, 50, 50))
        assertFalse(HitGeometry.pointInPolygon(square, 150, 50))
        assertTrue(HitGeometry.pointInPolygon(square, 100, 50), "边界算命中")
        assertFalse(HitGeometry.pointInPolygon(square.take(2), 50, 50), "少于 3 点不成区")
        assertEquals(0.0, HitGeometry.distanceToBoundary(square, 100, 50), 1e-9)
        assertEquals(10.0, HitGeometry.distanceToBoundary(square, 110, 50), 1e-9)
    }

    @Test
    fun hitFitTransformMapsClicksToImagePixels() {
        val t: FitTransform = HitGeometryFit.fit(800, 600, 400f, 400f)
        assertEquals(0.5f, t.scale, 1e-6f)
        assertEquals(0f, t.offsetX, 1e-6f)
        assertEquals(50f, t.offsetY, 1e-6f)
        assertEquals(HitPoint(0, 0), t.toImage(0f, 50f, 800, 600))
        assertEquals(HitPoint(400, 300), t.toImage(200f, 200f, 800, 600))
        assertEquals(200f, t.toViewX(400), 1e-6f)
    }

    @Test
    fun stylesheetBuildAndParseRoundTrip() {
        val style = CssStyle(
            fontName = "Arial", fontSizePx = 14, fontColor = TColorUtil.RED,
            backgroundColor = TColorUtil.WHITE
        )
        val css = style.buildCss()
        assertTrue(css.contains("font-family: \"Arial\";"))
        assertTrue(css.contains("font-size: 14px;"))
        assertTrue(css.contains(".question, .text {"))
        val parsed = CssStyle.parse(css)
        assertEquals(style, parsed)
        val overridden = CssStyle.parse("body { color: 255; }\n.text { color: 65280; font-size: 20px; }")
        assertEquals(65280, overridden.fontColor)
        assertEquals(20, overridden.fontSizePx)
    }

    @Test
    fun stylesheetStoreSavesCssAndCollectionIni() {
        val root = tempDir("style")
        File(root, "collection.ini").writeText(
            "; ini\r\n[Learning]\r\nForgetting index=10\r\n", Charsets.ISO_8859_1
        )
        val prefs = ExtrasPrefs(File(root, "extras.properties"))
        val store = StylesheetStore(root, prefs)
        val style = CssStyle(
            fontName = "Georgia", fontSizePx = 16,
            fontColor = TColorUtil.BLACK, backgroundColor = 0x00FFFF
        )
        val result = store.save("Cloze", style)
        assertTrue(result.ok, result.message)
        val cssFile = File(File(root, "styles"), "Cloze.css")
        assertTrue(cssFile.isFile)
        assertTrue(cssFile.readText(Charsets.UTF_8).contains("Georgia"))

        val ini = File(root, "collection.ini").readBytes()
        assertEquals("Cloze", IniText.readString(ini, "Stylesheet", "Current"))
        assertEquals("Georgia", IniText.readString(ini, "Stylesheet", "Cloze.FontName"))
        assertEquals("16", IniText.readString(ini, "Stylesheet", "Cloze.FontSize"))
        assertEquals("Cloze", store.currentName())
        assertEquals(style, store.load("Cloze"))
        assertTrue(store.listStyles().any { it.name == "Cloze" && it.exists })

        assertTrue(store.delete("Cloze"))
        assertFalse(cssFile.isFile)
        assertEquals(StylesheetStore.DEFAULT_NAME, store.currentName())
        val text = String(File(root, "collection.ini").readBytes(), Charsets.ISO_8859_1)
        assertTrue(text.contains("Forgetting index=10"))
    }

    @Test
    fun iniTextPreservesUnrelatedLines() {
        val original =
            "; comment\r\n[Learning]\r\nForgetting index=10\r\n\r\n[Mercy]\r\nPriority=5\r\n"
                .toByteArray(Charsets.ISO_8859_1)
        val updated = IniText.writeString(original, "Mercy", "Priority", "9")
        val text = IniText.decode(updated)
        assertTrue(text.contains("Priority=9"))
        assertTrue(text.contains("; comment"))
        assertTrue(text.contains("[Learning]"))
        assertTrue(text.contains("Forgetting index=10"))
        assertEquals("9", IniText.readString(updated, "Mercy", "Priority"))
        val appended = IniText.writeString(updated, "Stylesheet", "Current", "Cloze")
        assertEquals("Cloze", IniText.readString(appended, "Stylesheet", "Current"))
        val removed = IniText.deleteKey(appended, "Stylesheet", "Current")
        assertEquals("", IniText.readString(removed, "Stylesheet", "Current"))
    }

    @Test
    fun tasklistStoreReadsAndWritesValueTime() {
        val root = tempDir("tasklist")
        val registry = File(root, "registry")
        registry.mkdirs()
        val rec = TasklistRecord(1, 0, 100.0, 1.0, ByteArray(5))
        val data = TasklistCodec.encode(listOf(rec))
        File(registry, "tasklist.dat").writeBytes(data)
        val rtx = "Tasks".toByteArray(Charset.forName("GB18030")) +
            byteArrayOf(0) + byteArrayOf(1, 0, 0, 0) + byteArrayOf(1)
        File(registry, "Tasklist.rtx").writeBytes(rtx)

        val store = TasklistStore(root)
        val state = store.read()
        assertTrue(state.exists)
        assertEquals("Tasks", state.name)
        assertEquals(1, state.records.size)
        assertEquals(100.0, state.records[0].value, 0.0)
        assertEquals("100", store.priorityText(100.0, 1.0))
        assertEquals("max", store.priorityText(0.0, 1.0))
        assertEquals("60", store.priorityText(120.0, 2.0))

        val before = File(registry, "tasklist.dat").readBytes()
        val outcome = store.save(0, 120.0, 2.0)
        assertTrue(outcome.ok, outcome.message)
        val after = File(registry, "tasklist.dat").readBytes()
        assertEquals(before.size, after.size)
        assertTrue(before.copyOfRange(0, 8).contentEquals(after.copyOfRange(0, 8)))
        assertTrue(before.copyOfRange(24, before.size).contentEquals(after.copyOfRange(24, after.size)))
        assertEquals(120.0, TasklistCodec.at(after, 0).value, 0.0)
        assertEquals(2.0, TasklistCodec.at(after, 0).time, 0.0)
        assertEquals(120.0, store.read().records[0].value, 0.0)
    }

    @Test
    fun tasklistCodecPatchesOnlyValueTime() {
        val rec = TasklistRecord(7, 3, 1.5, 0.25, byteArrayOf(1, 2, 3, 4, 5))
        val bytes = TasklistCodec.encode(listOf(rec))
        val patched = TasklistCodec.patchValueTime(bytes, 0, 9.0, 3.0)
        assertEquals(7, TasklistCodec.i32(patched, 0))
        assertEquals(3, TasklistCodec.i32(patched, 4))
        assertEquals(9.0, TasklistCodec.at(patched, 0).value, 0.0)
        assertEquals(3.0, TasklistCodec.at(patched, 0).time, 0.0)
        assertTrue(patched.copyOfRange(24, 29).contentEquals(bytes.copyOfRange(24, 29)))
    }

    @Test
    fun planParamsStoreRoundTrip() {
        val dir = tempDir("plan")
        val prefsFile = File(dir, "extras.properties")
        val store = PlanParamsStore(ExtrasPrefs(prefsFile))
        assertEquals(PlanParams(60, 5, PlanChoiceMethod.BY_DAY), store.load())
        assertTrue(store.save(PlanParams(45, 10, PlanChoiceMethod.RANDOM)))
        val loaded = PlanParamsStore(ExtrasPrefs(prefsFile)).load()
        assertEquals(PlanParams(45, 10, PlanChoiceMethod.RANDOM), loaded)
        assertEquals(50, loaded.effectiveLengthMin(), "ceil(45 * 1.10) = 50")
        assertEquals(PlanChoiceMethod.RANDOM, PlanChoiceMethod.of("random"))
        assertEquals(listOf(PlanChoiceMethod.RANDOM, PlanChoiceMethod.BY_DAY), PlanChoiceMethod.ORDER)
        val rows = PlanParamsStore.activityRows("Today", listOf("09:00" to "Read", "10:00" to "Write"))
        assertEquals(2, rows.size)
        assertEquals("Read", rows[0].text)
        assertEquals("Activity Options - Today", PlanParamsStore.header("Today"))
    }

    @Test
    fun extrasPrefsRoundTrip() {
        val file = File(tempDir("prefs"), "extras.properties")
        val p = ExtrasPrefs(file)
        p.put("a.int", 42)
        p.put("a.bool", true)
        p.put("a.str", "hello")
        p.save()
        val q = ExtrasPrefs(file)
        assertEquals(42, q.getInt("a.int", 0))
        assertTrue(q.getBool("a.bool", false))
        assertEquals("hello", q.getString("a.str"))
        assertEquals("fallback", q.getString("missing", "fallback"))
        assertEquals(7, q.getInt("missing", 7))
        assertTrue(q.keys().contains("a.int"))
    }

    @Test
    fun tColorRoundTrip() {
        assertEquals("#FF0000", TColorUtil.toHex(TColorUtil.RED))
        assertEquals(0x0000FF, TColorUtil.parse("#FF0000"))
        assertEquals(0x0000FF, TColorUtil.parse("255"))
        assertNull(TColorUtil.parse("#GGGGGG"))
        assertEquals(0x00FF00, TColorUtil.fromRgb(0, 255, 0))
        assertEquals(0xFFFF0000L, TColorUtil.toArgb(TColorUtil.RED))
        assertEquals(0xFF0000, TColorUtil.BLUE)
    }

    // ================================================================
    //  测试夹具
    // ================================================================

    /**
     * 包一层 transaction：在第 failAfter + 1 次 putElementBytes 时抛异常，
     * 并按快照还原 FakeCollection —— 模拟真实两阶段提交的回滚。
     */
    private class FailingWriter(
        private val base: FakeCollection,
        private val failAfter: Int
    ) : CollectionWriter by base {
        override fun <T> transaction(block: TxScope.() -> T): T {
            val snapshot = base.records.mapValues { it.value.copyOf() }
            try {
                return base.transaction {
                    val real = this
                    var n = 0
                    val wrapper = object : TxScope by real {
                        override fun putElementBytes(slot: Int, bytes: ByteArray) {
                            if (n++ >= failAfter) throw IllegalStateException("boom")
                            real.putElementBytes(slot, bytes)
                        }
                    }
                    wrapper.block()
                }
            } catch (t: Throwable) {
                base.records.clear()
                snapshot.forEach { (k, v) -> base.records[k] = v.copyOf() }
                throw t
            }
        }
    }

    companion object {
        private val probeRoot: File = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
        private val seq = java.util.concurrent.atomic.AtomicInteger(0)

        /** `C:\sm19probe\kt_runs\KT_<name>_<pid>_<seq>_<nano>`（唯一目录）。 */
        fun tempDir(name: String): File {
            val runRoot = File(probeRoot, "kt_runs")
            runRoot.mkdirs()
            val dir = File(
                runRoot,
                "KT_${name}_${ProcessHandle.current().pid()}_" +
                    "${seq.incrementAndGet()}_${System.nanoTime()}"
            )
            dir.mkdirs()
            return dir
        }
    }
}

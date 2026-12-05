package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsParams
import com.supermemo.core.TxScope
import com.supermemo.data.ByteIO
import com.supermemo.data.TwoPhaseCommit
import java.io.File
import java.io.IOException
import java.nio.file.Files
import kotlin.math.pow
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * FSRS-6 核心 / 存储 / 调度器接线测试。
 *
 * 覆盖任务书 1..10 组：
 *   1. R(t,S) 单调 + 定义性质 R(0)=1、R(S,S)=0.9
 *   2. 初始 S/D 的单调性与值域
 *   3. D 的线性阻尼 + 均值回归
 *   4. 成功复习 S 按 G=4>3>2>S 增长
 *   5. 遗忘后 S 下降
 *   6. intervalForRetention 与 retrievability 互逆
 *   7. review 出的整数 interval 代回 R ≈ 目标保留率
 *   8. 边界：S 很小/很大、t=0、grade 越界、空 store
 *   9. FsrsStore 往返 + 文件不存在
 *  10. 两阶段提交失败 → 原文件字节不变
 *
 * 外加 lead 要求的交叉验证：与 `Priority.fsrsRetrievability` 逐点一致。
 */
class FsrsTest {

    private val params = FsrsParams.DEFAULT

    private fun card(
        slot: Int = 1,
        s: Double = 5.0,
        d: Double = 5.0,
        reps: Int = 3,
        lapses: Int = 0,
        lastDay: Int = 0,
        lastGrade: Int = 3
    ) = FsrsCard(slot, s, d, reps, lapses, lastDay, lastGrade)

    private fun withTemp(block: (File) -> Unit) {
        val dir = Files.createTempDirectory("sm_fsrs_test_").toFile()
        try {
            block(dir)
        } finally {
            dir.deleteRecursively()
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  1. 遗忘曲线
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun retrievabilityIsMonotoneAndMatchesFsrsDefinition() {
        val s = 10.0
        assertEquals(1.0, Fsrs.retrievability(s, 0.0), 0.0, "R(0,S) must be 1")
        assertEquals(0.9, Fsrs.retrievability(s, s), 1e-9, "R(S,S) must be 0.9")

        var previous = 1.0
        for (t in listOf(1.0, 2.0, 5.0, 10.0, 20.0, 40.0, 100.0, 1000.0)) {
            val r = Fsrs.retrievability(s, t)
            assertTrue(r < previous, "R must strictly decrease: t=$t r=$r prev=$previous")
            assertTrue(r > 0.0, "R must stay positive: t=$t r=$r")
            previous = r
        }

        // R(2S,S) 由 w[20] 唯一决定：FSRS-6 默认 0.8459…（FSRS-4.5 的 -0.5 口径是 0.818）
        val decay = Fsrs.decay(params)
        val expected = (2.0 * 0.9.pow(1.0 / decay) - 1.0).pow(decay)
        assertEquals(expected, Fsrs.retrievability(s, 2.0 * s), 1e-12)
        assertTrue(Fsrs.retrievability(s, 2.0 * s) in 0.84..0.85)
    }

    /**
     * lead 要求的交叉验证：本实现与 `Priority.kt` 已有的 FSRS-6 曲线**逐点一致**。
     * 若哪天两边漂移，这条测试先红。
     */
    @Test
    fun retrievabilityMatchesPriorityFsrsCurve() {
        assertEquals(-0.1542, Fsrs.decay(params), 1e-15)
        assertEquals(0.9.pow(1.0 / -0.1542) - 1.0, Fsrs.factor(params), 1e-15)

        for (s in listOf(0.1, 0.5, 1.0, 3.0, 10.0, 100.0, 36500.0)) {
            for (t in listOf(0.0, 0.25, 1.0, 2.0, 10.0, 365.0)) {
                assertEquals(
                    Priority.fsrsRetrievability(s, t),
                    Fsrs.retrievability(s, t),
                    1e-12,
                    "Priority vs Fsrs disagree at S=$s t=$t"
                )
            }
        }

        // 反推路径：整数 S + targetR=0.9 时两边给同一个整数（ceil(S) 与 round(S)=S 重合）
        for (s in listOf(1.0, 2.0, 5.0, 10.0, 100.0)) {
            assertEquals(
                Priority.fsrsDaysForRetrievability(s, 0.9),
                Fsrs.intervalForRetention(s, 0.9),
                "days disagreement at S=$s"
            )
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 初始状态
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun initialStabilityIsIncreasingAndInitialDifficultyIsDecreasing() {
        val s0 = (1..4).map { Fsrs.initialStability(it) }
        for (i in 1 until s0.size) {
            assertTrue(s0[i] > s0[i - 1], "S0 must increase with grade: $s0")
        }
        assertEquals(0.212, s0[0], 1e-12)
        assertEquals(8.2956, s0[3], 1e-12)

        val d0 = (1..4).map { Fsrs.initialDifficulty(it) }
        for (i in 1 until d0.size) {
            assertTrue(d0[i] < d0[i - 1], "D0 must decrease with grade: $d0")
        }
        assertEquals(6.4133, d0[0], 1e-9, "D0(1) = w[4] + 1 - e^0 = 6.4133")
        assertEquals(1.0, d0[3], 1e-12, "D0(4) must clamp to 1")

        for (v in s0) assertTrue(v in Fsrs.STABILITY_MIN..Fsrs.STABILITY_MAX)
        for (v in d0) assertTrue(v in Fsrs.DIFFICULTY_MIN..Fsrs.DIFFICULTY_MAX)
        // 未 clamp 的 D0(4) 才是均值回归目标（默认参数下约 -4.77）
        assertTrue(Fsrs.initialDifficultyRaw(4) < 0.0)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 难度：线性阻尼 + 均值回归
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun difficultyRisesAfterAgainButNeverExceedsTen() {
        var d = 5.0
        for (i in 0 until 60) d = Fsrs.nextDifficulty(d, 1)
        assertTrue(d > 5.0, "repeated Again must raise D, got $d")
        assertTrue(d <= Fsrs.DIFFICULTY_MAX, "D must never exceed 10, got $d")

        // 单步也要有阻尼：无阻尼版是 5 + 2·w[6] ≈ 11.04，阻尼版必须更小
        val one = Fsrs.nextDifficulty(5.0, 1)
        assertTrue(one < 5.0 + 2.0 * params.w[6], "linear damping missing: $one")
    }

    @Test
    fun difficultyFallsAfterEasy() {
        var d = 5.0
        for (i in 0 until 20) d = Fsrs.nextDifficulty(d, 4)
        assertTrue(d < 5.0, "repeated Easy must lower D, got $d")
        assertTrue(d >= Fsrs.DIFFICULTY_MIN, "D must stay >= 1, got $d")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4/5. 稳定性：成功增长、遗忘下降
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun successfulReviewGrowsStabilityInGradeOrder() {
        val s = 10.0
        val d = 5.0
        val r = 0.9
        val sHard = Fsrs.stabilityAfterSuccess(s, r, d, 2)
        val sGood = Fsrs.stabilityAfterSuccess(s, r, d, 3)
        val sEasy = Fsrs.stabilityAfterSuccess(s, r, d, 4)
        assertTrue(sHard > s, "Hard must increase S: $sHard")
        assertTrue(sGood > sHard, "Good > Hard: $sGood vs $sHard")
        assertTrue(sEasy > sGood, "Easy > Good: $sEasy vs $sGood")

        // 走 review 入口（elapsed=10 → R=0.9）也应同序
        val base = card(s = s, d = d, reps = 5, lastDay = 0)
        val rHard = Fsrs.review(base, 2, 10).card.stability
        val rGood = Fsrs.review(base, 3, 10).card.stability
        val rEasy = Fsrs.review(base, 4, 10).card.stability
        assertTrue(rHard > s && rGood > rHard && rEasy > rGood, "$rHard/$rGood/$rEasy")
    }

    @Test
    fun forgettingShrinksStability() {
        val s = 10.0
        val after = Fsrs.stabilityAfterFailure(s, 0.7, 5.0)
        assertTrue(after < s, "failure must shrink S: $after")
        assertTrue(after > 0.0)

        val review = Fsrs.review(card(s = s, d = 5.0, reps = 4, lastDay = 0), 1, 5)
        assertTrue(review.lapsed)
        assertTrue(review.card.stability < s, "review Again must shrink S")
        assertEquals(1, review.card.lapses)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6/7. 间隔反推 ↔ 正算
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun intervalAndRetrievabilityAreInverses() {
        for (s in listOf(0.5, 1.0, 2.5, 10.0, 100.0, 1000.0)) {
            for (target in listOf(0.7, 0.8, 0.9, 0.95)) {
                val exact = Fsrs.intervalExactForRetention(s, target)
                assertEquals(
                    target,
                    Fsrs.retrievability(s, exact),
                    1e-9,
                    "continuous inverse failed at S=$s target=$target"
                )
                val i = Fsrs.intervalForRetention(s, target)
                assertTrue(i in 1..36500, "interval out of range: $i")
                if (exact >= 1.0) {
                    // 整数取整最多让 I 偏 0.5 天，R 的误差远小于 0.02
                    assertEquals(
                        target,
                        Fsrs.retrievability(s, i.toDouble()),
                        0.02,
                        "rounded interval missed target at S=$s target=$target i=$i"
                    )
                }
            }
        }
        assertEquals(10, Fsrs.intervalForRetention(10.0, 0.9))
        // 目标保留率更高 → 间隔更短
        assertTrue(Fsrs.intervalForRetention(10.0, 0.95) < Fsrs.intervalForRetention(10.0, 0.8))
    }

    @Test
    fun reviewIntervalRoundTripsThroughRetrievability() {
        val review = Fsrs.review(card(s = 5.0, d = 5.0, reps = 5, lastDay = 0), 3, 5)
        val s2 = review.card.stability
        val exact = Fsrs.intervalExactForRetention(s2, 0.9)
        assertEquals(0.9, Fsrs.retrievability(s2, exact), 1e-9)
        assertEquals(
            0.9,
            Fsrs.retrievability(s2, review.intervalDays.toDouble()),
            0.02,
            "review interval ${review.intervalDays} does not correspond to target R"
        )
        assertEquals(review.intervalDays, Fsrs.intervalForRetention(s2, 0.9))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 边界
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun boundaryStabilitiesAndInvalidGrades() {
        assertEquals(1.0, Fsrs.retrievability(0.0, 0.0), 0.0)
        assertTrue(Fsrs.retrievability(0.0, 1.0) in 0.0..1.0)
        assertTrue(Fsrs.retrievability(1e9, 1.0) > 0.999, "huge S must keep R near 1")
        assertEquals(1, Fsrs.intervalForRetention(0.0, 0.9), "tiny S clamps to 1 day")
        assertEquals(36500, Fsrs.intervalForRetention(1e9, 0.9))
        assertEquals(36500, Fsrs.intervalForRetention(36500.0, 0.9))

        assertFailsWith<IllegalArgumentException> { Fsrs.review(card(), 0, 1) }
        assertFailsWith<IllegalArgumentException> { Fsrs.review(card(), 5, 1) }
        assertFailsWith<IllegalArgumentException> { Fsrs.initialCard(1, 0, 0) }
        assertFailsWith<IllegalArgumentException> { Fsrs.initialCard(1, 5, 0) }
        assertFailsWith<IllegalArgumentException> { Fsrs.intervalForRetention(1.0, 1.0) }
        assertFailsWith<IllegalArgumentException> { Fsrs.intervalForRetention(1.0, 0.0) }
        assertFailsWith<IllegalArgumentException> { Fsrs.fromSmGrade(0) }
        assertFailsWith<IllegalArgumentException> { Fsrs.fromSmGrade(6) }
    }

    @Test
    fun newCardInitializationAndSameDayShortTerm() {
        val fresh = FsrsCard(9, 0.0, 0.0, 0, 0, 0, 0)
        assertTrue(fresh.isNew)
        val initialized = Fsrs.review(fresh, 4, 0)
        assertEquals(8.2956, initialized.card.stability, 1e-12)
        assertEquals(1.0, initialized.card.difficulty, 1e-12)
        assertEquals(1, initialized.card.reps)
        assertEquals(0, initialized.card.lapses)
        assertEquals(4, initialized.card.lastGrade)
        assertEquals(1.0, initialized.retrievabilityBefore, 0.0)
        assertFalse(initialized.lapsed)
        assertEquals(8, initialized.intervalDays)

        // 同日（elapsed=0）：Easy 增长、Again 下降
        val c = card(s = 5.0, d = 5.0, reps = 3, lastDay = 7)
        val easy = FsrsEngineImpl().review(c, 4, 7)
        val again = FsrsEngineImpl().review(c, 1, 7)
        assertTrue(easy.card.stability > 5.0, "same-day Easy must grow S")
        assertTrue(again.card.stability < 5.0, "same-day Again must shrink S")
        assertTrue(again.lapsed)

        // 关闭短时项：t=0 且 R=1 → S 不变（旧行为）
        val off = FsrsEngineImpl(enableShortTerm = false).review(c, 4, 7)
        assertEquals(5.0, off.card.stability, 1e-12)
    }

    @Test
    fun smGradesMapToFsrsFourPointScale() {
        assertEquals(1, Fsrs.fromSmGrade(1))
        assertEquals(1, Fsrs.fromSmGrade(2))   // 原版 Bad/Fail 都走 lapse
        assertEquals(2, Fsrs.fromSmGrade(3))
        assertEquals(3, Fsrs.fromSmGrade(4))
        assertEquals(4, Fsrs.fromSmGrade(5))
    }

    @Test
    fun currentRetrievabilityHandlesNewAndElapsedCards() {
        val engine = FsrsEngineImpl()
        assertEquals(0.0, engine.currentRetrievability(card(s = 0.0, reps = 0), 5), 0.0)
        val c = card(s = 10.0, d = 5.0, reps = 3, lastDay = 10)
        assertEquals(1.0, engine.currentRetrievability(c, 10), 0.0)
        assertEquals(0.9, engine.currentRetrievability(c, 20), 1e-9)
        assertEquals(1.0, engine.currentRetrievability(c, 5), 0.0, "future lastReviewDay → elapsed 0")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  9. 存储往返 / 缺文件
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun storeRoundTripsCardsAndWritesDocumentedHeader() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            assertTrue(store.loadAll().isEmpty(), "missing file must read as empty")
            assertNull(store.load(1))
            assertNull(store.loadParams())

            val c1 = card(slot = 1, s = 5.5, d = 4.25, reps = 3, lapses = 1, lastDay = 12, lastGrade = 2)
            val c2 = card(slot = 7, s = 0.123456789, d = 9.75, reps = 0, lapses = 0, lastDay = 0, lastGrade = 4)
            store.save(c1)
            store.saveAll(listOf(c2))

            val fresh = FsrsStoreImpl(root).loadAll()
            assertEquals(2, fresh.size)
            assertEquals(c1, fresh[1])
            assertEquals(c2, fresh[7])

            val bytes = store.cardsFile.readBytes()
            assertEquals(16 + 2 * 32, bytes.size, "16-byte header + 32 bytes/record")
            assertEquals("FSRS", String(bytes, 0, 4, Charsets.US_ASCII))
            assertEquals(1, ByteIO.u16(bytes, 4))
            assertEquals(32, ByteIO.u16(bytes, 6))
            assertEquals(2, ByteIO.i32(bytes, 8))
            assertEquals(0, ByteIO.i32(bytes, 12))
            // 第一条记录 = slot 1，按 slot 升序写
            assertEquals(1, ByteIO.i32(bytes, 16))
            assertEquals(5.5, ByteIO.f64(bytes, 20), 0.0)
            assertEquals(4.25, ByteIO.f64(bytes, 28), 0.0)
            assertEquals(3, ByteIO.u16(bytes, 36))
            assertEquals(1, ByteIO.u16(bytes, 38))
            assertEquals(12, ByteIO.i32(bytes, 40))
            assertEquals(2, ByteIO.u16(bytes, 44))

            store.delete(1)
            assertEquals(setOf(7), FsrsStoreImpl(root).loadAll().keys)
        }
    }

    @Test
    fun storeIgnoresCorruptOrTruncatedFiles() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            store.cardsFile.parentFile!!.mkdirs()

            store.cardsFile.writeBytes(ByteArray(15))
            assertTrue(store.loadAll().isEmpty())

            store.cardsFile.writeBytes("FSRS".toByteArray(Charsets.US_ASCII) + ByteArray(12))
            assertTrue(store.loadAll().isEmpty(), "version 0 must be rejected")

            // 声明 3 条、实际只有 1 条：读 1 条，不越界
            val one = ByteArray(16 + 32)
            val header = "FSRS".toByteArray(Charsets.US_ASCII)
            System.arraycopy(header, 0, one, 0, 4)
            ByteIO.putU16(one, 4, 1)
            ByteIO.putU16(one, 6, 32)
            ByteIO.putI32(one, 8, 3)
            ByteIO.putI32(one, 16, 5)
            ByteIO.putF64(one, 20, 2.0)
            ByteIO.putF64(one, 28, 5.0)
            store.cardsFile.writeBytes(one)
            assertEquals(1, store.loadAll().size)
        }
    }

    @Test
    fun storeParamsRoundTripAndMissingFile() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            assertNull(store.loadParamsMeta())
            val fitted = FsrsParams(params.w.copyOf().also { it[20] = 0.2 })
            assertTrue(store.saveParams(fitted, fittedAt = 46348.5, reviewCount = 42))

            val meta = assertNotNull(FsrsStoreImpl(root).loadParamsMeta())
            assertEquals(fitted, meta.params)
            assertEquals(46348.5, meta.fittedAt, 0.0)
            assertEquals(42, meta.reviewCount)
            assertEquals(200L, store.paramsFile.length(), "32-byte header + 21×8")

            assertTrue(store.deleteParams())
            assertNull(FsrsStoreImpl(root).loadParams())
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  10. 两阶段提交失败 → 原文件一字节不动
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun storeCommitFailureLeavesOriginalBytesUntouched() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            store.save(card(slot = 1, s = 5.0, d = 5.0, reps = 2, lapses = 0, lastDay = 3, lastGrade = 3))
            val before = store.cardsFile.readBytes()

            val failing = FsrsStoreImpl(
                root,
                commitOverride = { files ->
                    TwoPhaseCommit.commit(
                        files,
                        writeHook = { _, _ -> throw IOException("injected write failure") }
                    )
                }
            )
            assertFailsWith<IOException> {
                failing.save(card(slot = 1, s = 99.0, d = 9.0, reps = 9, lapses = 9, lastDay = 99, lastGrade = 1))
            }

            assertContentEquals(before, store.cardsFile.readBytes(), "file bytes must not change")
            assertEquals(5.0, FsrsStoreImpl(root).load(1)!!.stability, 0.0)
            assertFalse(File(root, "info/fsrs.dat.tmp").exists(), "no leftover .tmp")
            assertFalse(File(root, "info/fsrs.dat.bak").exists(), "no leftover .bak")
        }
    }

    @Test
    fun storeRejectsNonFiniteCardState() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            assertFailsWith<IllegalArgumentException> {
                store.save(card(slot = 1, s = Double.NaN, d = 5.0))
            }
            assertFalse(store.cardsFile.exists(), "failed validation must not create the file")
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  11. 端到端写回：FsrsScheduler.gradeItem → 原版字段 / 历史 / 派生缓存
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun schedulerWritesFsrsResultIntoOriginalFields() {
        withTemp { root ->
            val store = FsrsStoreImpl(root)
            val scheduler = FsrsScheduler(store)
            val firstDay = 45900.0
            val now = firstDay + 10.5          // 第 10 天（0-based）中午
            val clock = Commands.Clock(now = now, firstDay = firstDay, todayDayIndex = 10)

            val record = ByteArray(ElementBytes.SIZE)
            record[ElementBytes.OFF_TYPE] = ElementType.ITEM.toByte()
            record[ElementBytes.OFF_STATE] = ElementState.SCHEDULED.toByte()
            ByteIO.putI32(record, ElementBytes.OFF_TITLE_ID, 5)          // 活槽位
            ByteIO.putU16(record, ElementBytes.OFF_REPS, 3)
            ByteIO.putU16(record, ElementBytes.OFF_INTERVAL, 7)
            ByteIO.putF64(record, ElementBytes.OFF_LAST_REP, firstDay + 2.0)
            val tx = FakeTx(record)

            val result = scheduler.gradeItem(tx, 1, 4, clock)   // SM Good(4) → FSRS Good(3)
            assertTrue(result.ok, result.message)
            assertEquals(7, result.oldInterval)
            assertEquals(2, result.newInterval)                 // round(S0(3)=2.3065) = 2

            val schedule = assertNotNull(tx.lastSchedule)
            assertEquals(1, schedule.slot)
            assertEquals(4, schedule.reps)                      // +12: 3 → 4
            assertEquals(2, schedule.interval)                  // +16
            assertEquals(now, schedule.lastRep, 0.0)            // +20
            assertEquals(7, schedule.lastHistoryRow)            // +40
            assertEquals(0.0, schedule.af, 0.0, "+28 必须原值回写")
            assertEquals(0.0, schedule.ratio, 0.0, "+34 必须原值回写")

            assertEquals(ElementState.SCHEDULED, tx.state)
            assertEquals(13, tx.repetitions[1]!!)                // dayNumber(now)=11，+2
            assertEquals(2, tx.workload.size)
            assertEquals(Triple(9, -1, ElementType.ITEM), tx.workload[0], "旧到期日 −1")
            assertEquals(Triple(12, 1, ElementType.ITEM), tx.workload[1], "新到期日 +1")

            val history = assertNotNull(tx.lastHistory)
            assertEquals(4, history.reps)
            assertEquals(0, history.lapses)                     // Good 不是 lapse
            assertEquals(4, history.grade, "历史行写原版 5 分制")
            assertEquals(2000, history.newIntervalMs)

            val card = assertNotNull(store.load(1))
            assertEquals(Fsrs.initialStability(3), card.stability, 1e-12)
            assertEquals(Fsrs.initialDifficulty(3), card.difficulty, 1e-12)
            assertEquals(1, card.reps)
            assertEquals(10, card.lastReviewDay)
            assertEquals(3, card.lastGrade)
        }
    }

    // ── 最小的 TxScope 假实现：只记录调度器实际用到的那几个写操作 ──────────

    private data class ScheduleCall(
        val slot: Int,
        val reps: Int,
        val interval: Int,
        val af: Double,
        val ratio: Double,
        val lastRep: Double,
        val lastHistoryRow: Int
    )

    private data class HistoryCall(
        val slot: Int,
        val reps: Int,
        val lapses: Int,
        val whenTdt: Double,
        val af: Double,
        val grade: Int,
        val newIntervalMs: Int
    )

    private class FakeTx(record: ByteArray) : TxScope {
        private val bytes = record.copyOf()
        var lastSchedule: ScheduleCall? = null
        var lastHistory: HistoryCall? = null
        var state: Int = -1
        val repetitions = HashMap<Int, Int>()
        val workload = ArrayList<Triple<Int, Int, Int>>()

        override fun elementBytes(slot: Int): ByteArray = bytes
        override fun putElementBytes(slot: Int, bytes: ByteArray) {
            bytes.copyInto(this.bytes, 0, 0, minOf(bytes.size, this.bytes.size))
        }

        override fun createElement(
            parentSlot: Int,
            type: Int,
            title: String,
            body: String,
            af: Double,
            ordinal: Double
        ): Int = 0

        override fun putTitle(slot: Int, title: String) {}
        override fun putBody(slot: Int, body: String) {}

        override fun appendHistory(
            slot: Int,
            reps: Int,
            lapses: Int,
            whenTdt: Double,
            af: Double,
            grade: Int,
            newIntervalMs: Int
        ): Int {
            lastHistory = HistoryCall(slot, reps, lapses, whenTdt, af, grade, newIntervalMs)
            return 7
        }

        override fun putSchedule(
            slot: Int,
            reps: Int,
            interval: Int,
            af: Double,
            ratio: Double,
            lastRep: Double,
            lastHistoryRow: Int
        ) {
            lastSchedule = ScheduleCall(slot, reps, interval, af, ratio, lastRep, lastHistoryRow)
        }

        override fun putState(slot: Int, state: Int) {
            this.state = state
        }

        override fun putRepetitions(slot: Int, value: Int) {
            repetitions[slot] = value
        }

        override fun bumpWorkload(dayIndex: Int, delta: Int, type: Int) {
            workload.add(Triple(dayIndex, delta, type))
        }

        override fun moveToQueueTail(slot: Int) {}
        override fun ensureQueueConsistent() {}
        override fun purgeElement(slot: Int) { retireElement(slot) }  // fake：物理删除不实现

        override fun retireElement(slot: Int) {}
    }
}

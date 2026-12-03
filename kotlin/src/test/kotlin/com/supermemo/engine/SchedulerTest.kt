package com.supermemo.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Scheduler 单测 —— 任务书要求的第 1..4 组：
 *   1. Topic 链 1→2→3→5→7→10→14（用实测 AF 值）
 *   2. AF 夹取（计算夹 3.0 / 写回夹 6.0）
 *   3. interval 上界（old=32766, AF=6.0 → 44530 + J）
 *   4. Item 五档（AF=3.92 + 五档评分）
 * 外加 [Real6] 编解码的逐字节样本。
 *
 * 期望值来源：
 *   · TOPIC_INTERVAL_RULE.md §实测表（1.201648529413 / 1.219071122547 / 链）
 *   · ITEM_SCHEDULING_REPORT.md §2.2（3.92 的四组实测 AF'）
 *   · TOPIC_INTERVAL_UPPER_BOUND.md / TOPIC_UPPER_BOUND_STATIC.md（44530）
 *   · smnumcodec.pas 的自测固定样本（AF 编码字节）
 */
class SchedulerTest {

    // ══════════════════════════════════════════════════════════════════════
    //  1. Topic 首重复链：1 → 2 → 3 → 5 → 7 → 10 → 14
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun topicChainIsTheMeasuredSequence() {
        var interval = 1
        var af = 1.181475            // 实测起点（slot7，reps=1, iv=1）
        val intervals = mutableListOf<Int>()
        val afs = mutableListOf<Double>()

        repeat(6) {
            val r = Scheduler.topicRepeat(interval, af)!!
            intervals += r.newInterval
            afs += r.newAF
            interval = r.newInterval
            af = r.newAF
        }

        assertEquals(
            listOf(2, 3, 5, 7, 10, 14), intervals,
            "Topic 首重复链必须是 1→2→3→5→7→10→14（TOPIC_INTERVAL_RULE.md）"
        )
        // 实测 AF 点（Real48 量化到 12 位，容差 1e-8 足够）
        assertEquals(1.201648529413, afs[0], 1e-8, "2/1 得到的 AF'")
        assertEquals(1.219071122547, afs[1], 1e-8, "3/2 得到的 AF'（TIVX_A_R01）")

        // 链上 AF 严格单调递增，且没碰到 6.0 写回上界
        for (i in 1 until afs.size) {
            assertTrue(afs[i] > afs[i - 1], "AF 必须单调递增：$afs")
        }
        assertTrue(afs.all { it < Scheduler.TOPIC_AF_MAX }, "链上 AF 不应触 6.0：$afs")
    }

    @Test
    fun measuredSingleStepsMatch() {
        // 单步对拍（TOPIC_INTERVAL_RULE.md §C 表）
        val step1 = Scheduler.topicRepeat(1, 1.181475)!!
        assertEquals(2, step1.newInterval)
        assertEquals(2.0, step1.ratio, 0.0)

        val step2 = Scheduler.topicRepeat(2, 1.201648529)!!
        assertEquals(3, step2.newInterval)
        assertEquals(1.5, step2.ratio, 1e-12)

        val step3 = Scheduler.topicRepeat(3, 1.219071122547)!!
        assertEquals(5, step3.newInterval)

        val step5 = Scheduler.topicRepeat(5, 1.240078234633)!!
        assertEquals(7, step5.newInterval)

        val step7 = Scheduler.topicRepeat(7, 1.259719060251)!!
        assertEquals(10, step7.newInterval)

        val step10 = Scheduler.topicRepeat(10, 1.281433761135)!!
        assertEquals(14, step10.newInterval)
    }

    @Test
    fun topicUsesRoundNotCeil() {
        // smrealfactor.pas: old=10, AF=1.647422 → 16（Round）；Ceil 会给 17
        // 该样本的 J = 0，所以显式给 jitter=0 对照「名义值」
        assertEquals(16, Scheduler.topicNominalInterval(10, 1.647422, jitter = 0))
        // 默认 J=+1 时是 17 —— 说明 J 与 Round 是两步，别混
        assertEquals(17, Scheduler.topicNominalInterval(10, 1.647422))
    }

    @Test
    fun halfEvenRoundingFollowsFreePascal() {
        // FPC 的 Round 是 .5 取偶：2.5→2、3.5→4
        assertEquals(2L, Scheduler.roundHalfEven(2.5))
        assertEquals(4L, Scheduler.roundHalfEven(3.5))
        assertEquals(3L, Scheduler.roundHalfEven(2.6))
        assertEquals(2L, Scheduler.roundHalfEven(2.4))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. AF 夹取：计算时 3.0、写回时 6.0
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun computationClampsAFTo3() {
        // AF=200 与 AF=6.0 与 AF=3.0 必须算出**同一个** interval（都用 3.0）
        val with200 = Scheduler.topicNominalInterval(10, 200.0, jitter = 0)
        val with6 = Scheduler.topicNominalInterval(10, 6.0, jitter = 0)
        val with3 = Scheduler.topicNominalInterval(10, 3.0, jitter = 0)
        assertEquals(30, with3, "10 × 3.0")
        assertEquals(30, with6, "AF=6.0 计算时也只能用 3.0（静态 0xa8e7e3）")
        assertEquals(30, with200, "AF=200 计算时必须夹到 3.0")
        assertEquals(31, Scheduler.topicNominalInterval(10, 200.0), "默认 J=+1")

        // 反例（防止有人把上界改回 6.0）：AF=6.0 若真按 6.0 算会是 60
        assertTrue(with6 != 60, "计算用 6.0 会得到 60，与实测不符")
    }

    @Test
    fun writeBackClampsAFTo6() {
        // 55 样本实测：把 AF 写成 200 / 400 / ... / 14000，原版一律写回 6.0
        assertEquals(6.0, Scheduler.topicNextAF(200.0, 1.5), 0.0)
        assertEquals(6.0, Scheduler.topicNextAF(14000.0, 2.0), 0.0)
        assertEquals(6.0, Scheduler.topicNextAF(6.0, 100.0), 0.0)

        // 下界是锚点 1.01，不是 1.2
        assertEquals(1.01, Scheduler.topicNextAF(1.0, 1.0), 1e-12)
        assertEquals(Scheduler.TOPIC_AF_ANCHOR, Scheduler.topicNextAF(Double.NaN, 1.0), 0.0)

        // 普通情形不夹：2.0 + 0.99×1/16 = 2.061875
        assertEquals(2.061875, Scheduler.topicNextAF(2.0, 1.0), 1e-12)
    }

    @Test
    fun topicAFComputeHelper() {
        assertEquals(3.0, Scheduler.topicAFForCompute(200.0), 0.0)
        assertEquals(1.01, Scheduler.topicAFForCompute(0.0), 0.0)
        assertEquals(1.181475, Scheduler.topicAFForCompute(1.181475), 0.0)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. interval 上界：old=32766, AF=6.0 → 44530 + J
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun intervalUpperBoundIs44530BeforeJitter() {
        // 32766 × 3.0 = 98298 → Round → 夹 44530 → 加 J
        assertEquals(44530, Scheduler.topicNominalInterval(32766, 6.0, jitter = 0))
        assertEquals(44531, Scheduler.topicNominalInterval(32766, 6.0, jitter = 1))
        assertEquals(44529, Scheduler.topicNominalInterval(32766, 6.0, jitter = -1))
    }

    @Test
    fun jitterIsNotClampedAfterwards() {
        // 原版顺序「夹 44530 → 加抖动 → Round」，所以峰值可以超过 44530
        assertEquals(44533, Scheduler.topicNominalInterval(32766, 6.0, jitter = 3))
        assertTrue(
            Scheduler.topicNominalInterval(32766, 6.0, jitter = 3) > Scheduler.TOPIC_INTERVAL_MAX,
            "抖动之后不该再夹 44530（实测峰值 44603）"
        )
        // 实测 17 个样本的观测上界（44437..44603）里，44530 只是名义值夹取点
        assertEquals(44530, Scheduler.TOPIC_INTERVAL_MAX)
    }

    @Test
    fun dayNumberIsSigned16SoOldNeverExceeds32766() {
        // 日号 signed-16：day=32767 能提交、32768 Range check error
        // ⇒ 能重复到的 old ≤ 32766。这不是 interval 的上限（原版能存 44.5k）。
        assertEquals(32767, Short.MAX_VALUE.toInt())
        val maxOld = 32766
        val newIv = Scheduler.topicNominalInterval(maxOld, 1.5)
        assertEquals(44531, newIv, "32766 × 1.5 = 49149 → 夹 44530 → +1")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. Item 五档：AF = 3.92 的实测 AF'
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun itemFiveGradesMatchMeasuredAF() {
        val af = 3.92
        // ITEM_SCHEDULING_REPORT.md §2.2 的四组实测 + F(2) 内插
        assertEquals(3.9247559743671, Scheduler.itemNextAF(af, 5), 1e-9, "Great(5)")
        assertEquals(2.5873252948950, Scheduler.itemNextAF(af, 4), 1e-9, "Good(4)")
        assertEquals(2.3104222043221, Scheduler.itemNextAF(af, 3), 1e-9, "Pass(3)")
        assertEquals(1.9592111028, Scheduler.itemNextAF(af, 2), 1e-9, "Fail(2) 内插")
        assertEquals(1.6080000000002, Scheduler.itemNextAF(af, 1), 1e-9, "Bad(1)")
    }

    @Test
    fun itemGradeFactorTable() {
        assertEquals(0.1500000000000, Scheduler.gradeFactor(1), 0.0)
        assertEquals(0.2791217290000, Scheduler.gradeFactor(2), 0.0)
        assertEquals(0.4082434574716, Scheduler.gradeFactor(3), 0.0)
        assertEquals(0.5100460643000, Scheduler.gradeFactor(4), 0.0)
        assertEquals(1.0017485199886, Scheduler.gradeFactor(5), 0.0)
        // 未知评分不改 AF
        assertEquals(1.0, Scheduler.gradeFactor(0), 0.0)
        assertEquals(1.0, Scheduler.gradeFactor(9), 0.0)
    }

    @Test
    fun itemIntervalRules() {
        // Bad 恒 1 天
        assertEquals(1, Scheduler.itemNominalInterval(1, 3.92, 1))
        assertEquals(1, Scheduler.itemNominalInterval(25, 3.92, 1))

        // 其余档：ceil(old × AF_before)，与评分档无关（评分只改 AF）
        assertEquals(4, Scheduler.itemNominalInterval(1, 3.92, 5))
        assertEquals(4, Scheduler.itemNominalInterval(1, 3.92, 4))
        assertEquals(4, Scheduler.itemNominalInterval(1, 3.92, 3))
        assertEquals(6, Scheduler.itemNominalInterval(2, 2.587325, 3))

        // Real48 底噪保护：解码回来的 1.2 是 1.2000000000007276，
        // 10 × 它 = 12.000000000007276，裸 Ceil 会得到 13（原版实测是 12）
        val afFromReal48 = Real6.decode(Real6.encode(1.2))
        assertTrue(afFromReal48 > 1.2, "Real48 量化后的 1.2 应当略大于 1.2")
        assertEquals(12, Scheduler.itemNominalInterval(10, afFromReal48, 4))
        assertEquals(12, Scheduler.itemNominalInterval(10, 1.2, 4))

        // 首次复习（old < 1）按 smrealfactor 的 `iv := 1.0` 参与，再 ceil → 1
        assertEquals(1, Scheduler.itemNominalInterval(0, 3.92, 4))
    }

    @Test
    fun itemRepeatAgreesWithSchedApplyReview() {
        val r = Scheduler.itemRepeat(oldInterval = 1, afBefore = 3.92, grade = 5)
        assertEquals(4, r.newInterval)
        assertEquals(3.9247559743671, r.newAF, 1e-9)
        assertEquals(4.0, r.ratio, 0.0)

        val bad = Scheduler.itemRepeat(oldInterval = 7, afBefore = 2.6, grade = 1)
        assertEquals(1, bad.newInterval, "Bad 重置到 1 天")
        assertEquals(1.2 + (2.6 - 1.2) * 0.15, bad.newAF, 1e-12)
    }

    @Test
    fun itemAFStaysWithinWriteBackRange() {
        // 极大 AF 也被夹到 6.0；未初始化（0）保持 0
        assertEquals(6.0, Scheduler.itemNextAF(50.0, 5), 0.0)
        assertEquals(1.2, Scheduler.itemNextAF(1.2, 1), 0.0)
        assertEquals(0.0, Scheduler.itemNextAF(0.0, 4), 0.0)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Real6 编解码（AF / ratio / ordinal 的 6 字节字段）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun real6EncodesTheKnownBytes() {
        // smnumcodec.pas 自测的固定样本：值 → sm19.exe 实际写出的 6 字节
        assertBytes(hexBytes("81 9A 99 99 99 19"), Real6.encode(1.2), "AF 默认值")
        assertBytes(hexBytes("82 14 AE 47 E1 7A"), Real6.encode(3.92), "Item 默认 AF")
        assertBytes(hexBytes("83 00 00 00 00 40"), Real6.encode(6.0), "AF 上界")
        assertBytes(hexBytes("81 00 00 00 00 00"), Real6.encode(1.0), "整数 1")
        assertBytes(hexBytes("00 00 00 00 00 00"), Real6.encode(0.0), "未初始化")
    }

    @Test
    fun real6RoundTripsAFValues() {
        for (v in listOf(1.01, 1.181475, 1.2, 2.0, 3.0, 3.92, 4.5, 6.0)) {
            assertEquals(v, Real6.decode(Real6.encode(v)), 1e-11, "AF 往返 $v")
        }
        // 负 AF 也要能编码（符号位在 +5 的 bit7），虽然业务上不该出现
        val neg = Real6.encode(-2.0)
        assertEquals(-2.0, Real6.decode(neg), 1e-12)
        assertEquals(0x80, neg[5].toInt() and 0x80)
    }

    @Test
    fun ordinalCodecMatchesSamples() {
        // smnumcodec 的 ORD_CASES
        assertBytes(hexBytes("81 00 00 00 00 00"), Real6.encodeOrdinal(1.0), "ordinal 1")
        assertBytes(hexBytes("82 00 00 00 00 40"), Real6.encodeOrdinal(3.0), "ordinal 3")
        assertBytes(hexBytes("83 00 00 00 00 10"), Real6.encodeOrdinal(4.5), "ordinal 4.5")
        assertBytes(hexBytes("88 00 00 00 00 00"), Real6.encodeOrdinal(128.0), "ordinal 128")
        assertEquals(12345.6789, Real6.decodeOrdinal(Real6.encodeOrdinal(12345.6789)), 1e-6)
        assertTrue(runCatching { Real6.encodeOrdinal(-1.0) }.isFailure, "负序号必须被拒绝")
    }

    /** "81 9A 99 99 99 19" → 6 字节 */
    private fun hexBytes(s: String): ByteArray =
        s.split(" ").filter { it.isNotEmpty() }.map { it.toInt(16).toByte() }.toByteArray()

    private fun assertBytes(expected: ByteArray, actual: ByteArray, what: String) {
        assertEquals(expected.size, actual.size, "$what 长度")
        for (i in expected.indices) {
            assertEquals(
                expected[i].toInt() and 0xFF, actual[i].toInt() and 0xFF,
                "$what 第 $i 字节（期望 ${hex(expected)}，实际 ${hex(actual)}）"
            )
        }
    }

    private fun hex(b: ByteArray): String =
        b.joinToString(" ") { String.format("%02X", it.toInt() and 0xFF) }
}

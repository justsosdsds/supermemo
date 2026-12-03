package com.supermemo.engine

import com.supermemo.core.FsrsParams
import com.supermemo.data.ByteIO
import com.supermemo.data.TDateTime
import java.io.File
import java.nio.file.Files
import kotlin.math.abs
import kotlin.math.pow
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * FsrsOptimizer 单测（U 模块）。
 *
 * 覆盖任务书要求的 5 组：
 *   1. 合成数据：已知 w 生成复习日志 → 拟回 → 参数接近（相对误差 < 30%）
 *   2. 样本不足（< 200）→ ok=false + 精确消息
 *   3. 拟合后 loss 下降
 *   4. 参数越界保护（极端输入 / clampParams）
 *   5. dryRun 不写盘
 *
 * 数据用 `info/RepetitionHistory.dat` 的真实 39 字节格式写进临时目录，
 * 走的是和 UI 完全相同的读盘路径（FsrsOptimizerImpl(root)），没有内存旁路。
 */
class FsrsFitTest {

    // ══════════════════════════════════════════════════════════════════════
    //  合成数据生成
    // ══════════════════════════════════════════════════════════════════════

    private data class Row(val slot: Int, val day: Int, val grade: Int)

    /** 用已知 w 生成 [cards] 张卡、每张 [steps] 次复习的日志，写入 root。 */
    private fun generate(
        root: File,
        trueW: DoubleArray,
        cards: Int,
        steps: Int,
        seed: Int
    ): Int {
        val rng = Random(seed)
        val rows = ArrayList<Row>(cards * steps)
        for (c in 0 until cards) {
            val slot = 1000 + c
            var day = 0
            var rating = pickRating(rng)
            var s = FsrsMath6.initialStability(trueW, rating)
            var d = FsrsMath6.initialDifficulty(trueW, rating)
            rows.add(Row(slot, day, gradeOf(rating)))
            for (k in 1 until steps) {
                val target = 0.85 + rng.nextDouble() * 0.10
                val iv = intervalDays(trueW, s, target).coerceIn(1, 365)
                day += iv
                val r = FsrsMath6.retrievability(trueW, s, iv.toDouble())
                val success = rng.nextDouble() < r
                rating = if (!success) 1 else {
                    val u = rng.nextDouble()
                    when {
                        u < 0.70 -> 3
                        u < 0.85 -> 2
                        else -> 4
                    }
                }
                rows.add(Row(slot, day, gradeOf(rating)))
                val out = DoubleArray(2)
                FsrsMath6.reviewInto(trueW, s, d, iv.toDouble(), rating, out)
                s = out[0]
                d = out[1]
            }
        }
        writeHistory(root, rows)
        return rows.size
    }

    private fun pickRating(rng: Random): Int = when {
        rng.nextDouble() < 0.10 -> 1
        rng.nextDouble() < 0.15 -> 2
        rng.nextDouble() < 0.85 -> 3
        else -> 4
    }

    private fun gradeOf(rating: Int): Int = when (rating) {
        1 -> 1
        2 -> 3
        3 -> 4
        else -> 5
    }

    private fun intervalDays(w: DoubleArray, s: Double, retention: Double): Int {
        val f = FsrsMath6.factor(w)
        val decay = FsrsMath6.decay(w)
        val days = s / f * (retention.pow(1.0 / decay) - 1.0)
        return if (days.isFinite() && days >= 1.0) days.toInt() else 1
    }

    /** 按 39 字节/条的真实格式写 `info/RepetitionHistory.dat`。 */
    private fun writeHistory(root: File, rows: List<Row>) {
        val info = File(root, "info")
        info.mkdirs()
        val bytes = ByteArray(rows.size * FsrsOptimizerImpl.HISTORY_ROW_SIZE)
        val reps = HashMap<Int, Int>()
        val lapses = HashMap<Int, Int>()
        rows.forEachIndexed { i, row ->
            val off = i * FsrsOptimizerImpl.HISTORY_ROW_SIZE
            val r = (reps[row.slot] ?: 0) + 1
            reps[row.slot] = r
            val l = (lapses[row.slot] ?: 0) + if (row.grade < 3) 1 else 0
            lapses[row.slot] = l
            ByteIO.putI32(bytes, off, row.slot)
            ByteIO.putU16(bytes, off + 4, r)
            ByteIO.putU16(bytes, off + 6, l)
            ByteIO.putU16(bytes, off + 8, 1)
            ByteIO.putF64(bytes, off + 10, BASE_TDT + row.day + 0.5)
            // +18 AF（Real48）与优化器无关，留 0；评分才是拟合的输入
            ByteIO.putU8(bytes, off + 24, row.grade)
            ByteIO.putU16(bytes, off + 25, 0xFFFF)
        }
        File(info, "RepetitionHistory.dat").writeBytes(bytes)
    }

    private fun tempRoot(): File = Files.createTempDirectory("fsrs-fit-test").toFile()

    /** 按 118 字节/条写 ElementInfo 的 +0 类型字节（只写这一字节，其余为零）。 */
    private fun writeElementTypes(root: File, types: List<Int>) {
        val info = File(root, "info")
        info.mkdirs()
        val bytes = ByteArray(types.size * 118)
        types.forEachIndexed { i, type ->
            bytes[i * 118] = (type and 0xFF).toByte()
        }
        File(info, "ElementInfo.dat").writeBytes(bytes)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  1. 合成数据 → 拟回
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun syntheticDataRecoversKnownWeights() {
        val root = tempRoot()
        val trueW = FsrsParams.DEFAULT.w.copyOf()
        // 只明显改动几个被数据反复触发的参数，其余保持默认 —— 这是可辨识的合成场景
        trueW[2] = 3.2      // 初始稳定性（Good）
        trueW[8] = 2.6      // 记得时的稳定性增长基
        trueW[10] = 0.6     // 可提取性灵敏度
        trueW[20] = 0.22    // 遗忘曲线衰减（w[20]）

        val n = generate(root, trueW, cards = 250, steps = 6, seed = 20261203)
        assertEquals(1500, n)

        val optimizer = FsrsOptimizerImpl(root, port = InMemoryFsrsParamsPort())
        assertEquals(1500, optimizer.countReviews())

        val report = optimizer.fit(maxIterations = 40, dryRun = true)
        println("synthetic report: ok=${report.ok} reviews=${report.reviews} " +
            "loss=${report.beforeLoss} -> ${report.afterLoss}")
        println("true   = " + trueW.toList())
        println("fitted = " + report.params.w.toList())

        assertTrue(report.ok, "拟合应成功：${report.messages}")
        assertTrue(report.afterLoss < report.beforeLoss, "loss 必须下降")
        assertTrue(report.improved)
        assertContains(report.messages.joinToString(" "), "loss")

        // 检查被数据反复触发的参数（全部 21 个在 2000 条二值样本下不可能都唯一可辨识，
        // 这里按合成场景的真实可辨识性挑出参与的参数）
        val mustRecover = intArrayOf(2, 8, 10, 20)
        for (i in mustRecover) {
            val rel = abs(report.params.w[i] - trueW[i]) / abs(trueW[i])
            println("w[$i] true=${trueW[i]} fitted=${report.params.w[i]} relErr=${rel * 100}%")
            assertTrue(rel < 0.30, "w[$i] 相对误差 ${rel * 100}% >= 30%")
        }
        // 所有参数都必须落在界内
        assertTrue(FsrsMath6.paramsInBounds(report.params.w), "拟合参数必须全部在界内")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 样本不足
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun tooFewReviewsAreRejectedWithExactMessage() {
        val root = tempRoot()
        val rows = ArrayList<Row>()
        for (i in 0 until 120) rows.add(Row(1 + i / 10, i % 10, if (i % 4 == 0) 1 else 3))
        writeHistory(root, rows)

        val optimizer = FsrsOptimizerImpl(root, port = InMemoryFsrsParamsPort())
        val report = optimizer.fit(maxIterations = 5, dryRun = true)

        assertFalse(report.ok)
        assertEquals(120, report.reviews)
        assertEquals(
            listOf("样本太少（120 < 200），用默认参数"),
            report.messages
        )
        assertEquals(FsrsParams.DEFAULT, report.params)
    }

    @Test
    fun missingHistoryMeansZeroSamples() {
        val root = tempRoot()
        val optimizer = FsrsOptimizerImpl(root, port = InMemoryFsrsParamsPort())
        val report = optimizer.fit(dryRun = true, maxIterations = 5)
        assertFalse(report.ok)
        assertEquals(0, report.reviews)
        assertContains(report.messages.first(), "样本太少（0 < 200）")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. loss 下降
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun lossDropsAfterFit() {
        val root = tempRoot()
        val trueW = FsrsParams.DEFAULT.w.copyOf()
        trueW[2] = 3.4
        trueW[8] = 2.9
        trueW[20] = 0.22
        generate(root, trueW, cards = 200, steps = 6, seed = 7)

        val optimizer = FsrsOptimizerImpl(root, port = InMemoryFsrsParamsPort())
        val report = optimizer.fit(maxIterations = 30, dryRun = true)

        assertTrue(report.ok, "应接受拟合：${report.messages}")
        assertTrue(report.improved, "improved 必须为 true")
        assertTrue(report.afterLoss < report.beforeLoss, "afterLoss 必须低于 beforeLoss")
        val dropPct = (report.beforeLoss - report.afterLoss) / report.beforeLoss * 100.0
        assertTrue(dropPct >= 1.0, "改善必须 >= 1%，实际 $dropPct%")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 参数越界保护
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun wildInputsNeverProduceOutOfBoundsParams() {
        val root = tempRoot()
        // 极端数据：超长间隔、全是 Again、以及同一天连续复习
        val rows = ArrayList<Row>()
        for (card in 0 until 80) {
            rows.add(Row(100 + card, 0, 1))
            rows.add(Row(100 + card, 0, 1))
            rows.add(Row(100 + card, 100000, 1))
            rows.add(Row(100 + card, 200000, 5))
        }
        writeHistory(root, rows)

        val optimizer = FsrsOptimizerImpl(root, maxSamples = 320, port = InMemoryFsrsParamsPort())
        val report = optimizer.fit(maxIterations = 15, dryRun = true)
        // ok 与否都行，但参数必须有限且全部在界内
        assertTrue(FsrsMath6.paramsInBounds(report.params.w), "参数越界：${report.params.w.toList()}")
        for (i in report.params.w.indices) {
            assertTrue(report.params.w[i].isFinite(), "w[$i] 非有限")
        }
    }

    @Test
    fun clampParamsReplacesNaNInfAndClampsToBounds() {
        val wild = DoubleArray(21) { Double.NaN }
        wild[0] = Double.POSITIVE_INFINITY
        wild[1] = Double.NEGATIVE_INFINITY
        wild[2] = 1.0e9
        wild[4] = -50.0
        wild[8] = 1.0e9
        wild[20] = 0.0
        val fixed = FsrsMath6.clampParams(wild)
        for (i in 0 until 21) {
            assertTrue(fixed[i].isFinite(), "w[$i] 非有限")
            assertTrue(fixed[i] >= FsrsMath6.W_MIN[i], "w[$i]=${fixed[i]} < ${FsrsMath6.W_MIN[i]}")
            assertTrue(fixed[i] <= FsrsMath6.W_MAX[i], "w[$i]=${fixed[i]} > ${FsrsMath6.W_MAX[i]}")
        }
        assertEquals(FsrsMath6.W_MAX[2], fixed[2])
        assertEquals(FsrsMath6.W_MAX[8], fixed[8])
        assertEquals(FsrsMath6.W_MIN[4], fixed[4])
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. dryRun 不写盘
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun dryRunDoesNotWriteAnything() {
        val root = tempRoot()
        val trueW = FsrsParams.DEFAULT.w.copyOf()
        trueW[2] = 3.3
        trueW[8] = 2.7
        generate(root, trueW, cards = 200, steps = 6, seed = 99)

        val port = InMemoryFsrsParamsPort()
        val optimizer = FsrsOptimizerImpl(root, clock = { "2026-12-03" }, port = port)
        val report = optimizer.fit(maxIterations = 20, dryRun = true)

        assertTrue(report.ok, "这个数据集应能拟合成功：${report.messages}")
        assertEquals(0, port.saveCount, "dryRun 不允许调用 save")
        assertEquals(null, port.value, "dryRun 后不应有已保存参数")
        assertFalse(File(root, "info/fsrs_params.dat").exists(), "dryRun 不应产生参数文件")
        assertEquals(FsrsParams.DEFAULT, optimizer.effectiveParams(), "dryRun 后生效参数仍是默认")

        // 非 dryRun 必须真的写（落到注入的端口）
        val written = optimizer.fit(maxIterations = 20, dryRun = false)
        assertTrue(written.ok)
        assertEquals(1, port.saveCount)
        val stored = port.value ?: error("非 dryRun 后应有已保存参数")
        assertEquals(written.params, stored.params)
        assertEquals(written.reviews, stored.reviewCount)
        assertEquals("2026-12-03", stored.fittedAt)
        assertEquals(written.params, optimizer.effectiveParams(), "写盘后 effectiveParams 应返回拟合值")
    }

    @Test
    fun resetToDefaultClearsStoredParams() {
        val root = tempRoot()
        val custom = FsrsParams.DEFAULT.w.copyOf()
        custom[2] = 2.4
        val port = InMemoryFsrsParamsPort(
            StoredFsrsParams(FsrsParams(custom), "2026-12-01", 1234)
        )
        val optimizer = FsrsOptimizerImpl(root, port = port)
        assertEquals(FsrsParams(custom), optimizer.effectiveParams())
        assertTrue(optimizer.resetToDefault())
        assertEquals(FsrsParams.DEFAULT, optimizer.effectiveParams())
        assertEquals(null, optimizer.stored())
    }

    @Test
    fun fittedParamsRoundTripThroughFsrsCoreStore() {
        val root = tempRoot()
        val trueW = FsrsParams.DEFAULT.w.copyOf()
        trueW[2] = 3.3
        trueW[8] = 2.8
        generate(root, trueW, cards = 200, steps = 6, seed = 4242)

        // 生产路径：FsrsOptimizerImpl 默认 port 就是 FsrsStoreImpl 的 info/fsrs_params.dat
        val store = FsrsStoreImpl.open(root)
        val optimizer = FsrsOptimizerImpl(
            root,
            clock = { "2026-12-03" },
            port = FsrsCoreParamsPort(store)
        )
        val report = optimizer.fit(maxIterations = 20, dryRun = false)
        assertTrue(report.ok, "生产持久化路径应拟合成功：${report.messages}")

        val meta = store.loadParamsMeta()
        assertNotNull(meta, "fsrs_params.dat 应能被 FsrsStoreImpl 读回")
        assertEquals("2026-12-03", TDateTime.toJavaDate(meta.fittedAt).toLocalDate().toString())
        assertEquals(report.params.w.size, meta.params.w.size)
        for (i in 0 until 21) {
            assertEquals(report.params.w[i], meta.params.w[i], 1e-12, "w[$i] 未原样落盘")
        }
        assertEquals(report.reviews, meta.reviewCount)

        // 调度器视角（FsrsStoreImpl.loadParams）也能拿到同一份参数
        assertEquals(report.params, store.loadParams())

        // 恢复默认 = 删参数文件
        assertTrue(optimizer.resetToDefault())
        assertNull(store.loadParams())
        assertEquals(FsrsParams.DEFAULT, optimizer.effectiveParams())
    }

    @Test
    fun onlyItemGrades1to5AreUsed() {
        val root = tempRoot()
        // 元素类型：slot1 = Topic(0)，slot2..251 = Item(1)
        writeElementTypes(root, listOf(0) + List(250) { 1 })

        val rows = ArrayList<Row>()
        // Topic 的 grade=5（Topic 重复在某些写入路径里也是 5）必须排除
        for (i in 0 until 50) rows.add(Row(1, i, 5))
        // 真实 EXTEST 里出现过的动作码 8..11（不是 Item 评分）必须排除
        for (i in 0 until 20) rows.add(Row(2 + i, i, 8))
        // 250 条真正的 Item 评分
        for (i in 0 until 250) rows.add(Row(2 + i, 10 + i, 3))
        writeHistory(root, rows)

        val optimizer = FsrsOptimizerImpl(root, port = InMemoryFsrsParamsPort())
        assertEquals(250, optimizer.countReviews(), "只应统计 Item 且评分 1..5 的行")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 与 fsrs-core 的正推交叉验证（两份实现不许漂移）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun forwardModelMatchesFsrsCore() {
        val params = FsrsParams.DEFAULT
        val grades = intArrayOf(1, 2, 3, 4)
        val stabilities = doubleArrayOf(0.5, 2.3, 13.8, 100.0, 2000.0)
        val difficulties = doubleArrayOf(1.0, 2.1, 5.5, 9.9)
        val elapsedDays = intArrayOf(0, 1, 3, 10, 30)
        var checked = 0
        for (g in grades) {
            for (s in stabilities) {
                for (d in difficulties) {
                    for (e in elapsedDays) {
                        val rMine = FsrsMath6.retrievability(params.w, s, e.toDouble())
                        val rCore = Fsrs.retrievability(s, e.toDouble(), params)
                        assertEquals(rCore, rMine, 1e-12, "R g=$g s=$s d=$d e=$e")

                        val out = DoubleArray(2)
                        FsrsMath6.reviewInto(params.w, s, d, e.toDouble(), g, out)
                        val wantS = Fsrs.nextStability(
                            s, d, g, rCore, params, e.toDouble(), enableShortTerm = true
                        )
                        val wantD = Fsrs.nextDifficulty(d, g, params)
                        assertEquals(wantS, out[0], 1e-9, "S g=$g s=$s d=$d e=$e")
                        assertEquals(wantD, out[1], 1e-9, "D g=$g s=$s d=$d e=$e")
                        checked++
                    }
                }
            }
        }
        assertEquals(4 * 5 * 4 * 5, checked)
    }

    companion object {
        /** 2026-11-30 左右的 Delphi TDateTime（只用于制造整数天间隔） */
        private const val BASE_TDT = 46000.0
    }
}

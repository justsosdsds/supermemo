package com.supermemo.engine

import com.supermemo.core.FsrsFitReport
import com.supermemo.core.FsrsOptimizer
import com.supermemo.core.FsrsParams
import com.supermemo.data.ByteIO
import java.io.File
import java.time.LocalDate
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  FSRS 个性化参数拟合（w[0..20]）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 数据源：`info/RepetitionHistory.dat`（39 字节/条，Item 评分为 1..5 的行）。
 *   +0  i32 槽位号        +4 u16 reps      +6 u16 lapses     +8  u16 marker
 *   +10 f64 when          +18 6B AF        +24 u8  评分      +25 u16 新间隔×1000
 *
 * 只取评分 1..5 的 Item 行。按槽位分组、按时间排序，得到：
 *   (slot, reviewDay, grade)
 * 其中 reviewDay = floor(when)（TDateTime 的整数天，Delphi 1899-12-30 纪元）。
 *
 * 目标函数：二元交叉熵（与官方 FSRS 优化器一致）
 *   loss = -Σ [ y·ln(R) + (1-y)·ln(1-R) ]
 *   y    = 1 if grade >= 3 else 0
 *   R    = R(elapsed, S) —— 用当前参数从每张卡的第一条记录起**正推**状态。
 *
 * 算法：坐标下降 + 逐参数网格搜索（21 个参数 × 5 个倍率 × 最多 100 轮）。
 *   w[i] 试 {0.9, 0.95, 1.0, 1.05, 1.1}×，取 loss 最小者；整轮无改进提前退出。
 *   每次评估都要重放抽样后的复习序列，所以用抽样上限 2000 条控制时间。
 *
 * 安全阈值：
 *   · 复习记录 < 200 → 拒绝拟合，返回 ok=false；
 *   · 拟合后 loss 必须比拟合前低至少 1%，否则拒绝采用；
 *   · 每个参数都夹在 [MIN_W, MAX_W] 内，防止发散；
 *   · dryRun=true 只算不写盘。
 *
 * 参数持久化：`info/fsrs_params.dat`（文本，UTF-8）。**不碰 fsrs.dat**，
 * 那是 FsrsStore 的卡片状态文件。这个文件由本模块独占。
 *
 * 正推公式与 `sm19src/units/smfsrs.pas`（py-fsrs 6.3.4 的逐条移植）一致：
 *   DECAY  = -w[20]
 *   FACTOR = 0.9^(1/DECAY) - 1
 *   R(t,S) = (1 + FACTOR·t/S)^DECAY
 *   S0(G)  = clamp(w[G-1], 0.001, ∞)
 *   D0(G)  = clamp(w[4] - e^(w[5]·(G-1)) + 1, 1, 10)
 *   D'     = clamp(w[7]·D0(4) + (1-w[7])·(D + (10-D)·(-w[6]·(G-3))/9), 1, 10)
 *   记得：S' = S·(1 + e^w[8]·(11-D)·S^(-w[9])·(e^((1-R)·w[10])-1)·hard·easy)
 *   遗忘：S' = min(w[11]·D^(-w[12])·((S+1)^w[13]-1)·e^((1-R)·w[14]), S/e^(w[17]·w[18]))
 *   短时：S' = S·e^(w[17]·(G-3+w[18]))·S^(-w[19])（G>=2 时倍率下限 1）
 *
 * 评分映射（SM 五档 → FSRS 四档）：
 *   1 Bad   → 1 Again      2 Fail → 2 Hard
 *   3 Pass  → 3 Good       4 Good → 3 Good      5 Bright → 4 Easy
 * 这与 Anki 的 Again/Hard/Good/Easy 映射同构，且 y 只关心 grade >= 3。
 */
object FsrsMath6 {

    const val PARAM_COUNT = 21

    /** 稳定性下限（py-fsrs 的 STABILITY_MIN） */
    const val S_MIN = 0.001

    /** 难度范围 */
    const val D_MIN = 1.0
    const val D_MAX = 10.0

    /** 正推时给 S 的数值上限：只防溢出，正常拟合到不了 */
    private const val S_NUMERIC_MAX = 1.0e9

    /** 参数的搜索上下界（任务书给定）。 */
    val W_MIN: DoubleArray = doubleArrayOf(
        0.01, 0.01, 0.01, 0.01,          // w[0..3] 初始稳定性
        1.0,                             // w[4] 初始难度基值
        0.0, 0.0, 0.0,                   // w[5..7]
        -1.0, -1.0, -1.0,                // w[8..10]
        -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, // w[11..16]
        -1.0, -1.0, -1.0, -1.0           // w[17..20]
    )

    val W_MAX: DoubleArray = doubleArrayOf(
        100.0, 100.0, 100.0, 100.0,      // w[0..3]
        10.0,                            // w[4]
        5.0, 5.0, 5.0,                   // w[5..7]
        10.0, 10.0, 10.0,                // w[8..10]
        10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, // w[11..16]
        5.0, 5.0, 5.0, 5.0               // w[17..20]
    )

    /** SM 的 1..5 档 → FSRS 的 1..4 档 */
    fun rating(grade: Int): Int = when (grade) {
        1 -> 1
        2 -> 2
        3 -> 3
        4 -> 3
        else -> 4
    }

    fun decay(w: DoubleArray): Double = -w[20]

    fun factor(w: DoubleArray): Double {
        val d = decay(w)
        if (!d.isFinite() || d == 0.0) return Double.NaN
        return 0.9.pow(1.0 / d) - 1.0
    }

    fun clampStability(s: Double): Double = when {
        s.isNaN() -> S_MIN
        s < S_MIN -> S_MIN
        s > S_NUMERIC_MAX -> S_NUMERIC_MAX
        else -> s
    }

    fun clampDifficulty(d: Double): Double = when {
        d.isNaN() -> D_MIN
        d < D_MIN -> D_MIN
        d > D_MAX -> D_MAX
        else -> d
    }

    /** 可提取性 R(t,S) */
    fun retrievability(w: DoubleArray, stability: Double, elapsedDays: Double): Double {
        if (stability <= 0.0 || !stability.isFinite()) return 0.0
        val t = max(0.0, elapsedDays)
        val f = factor(w)
        val d = decay(w)
        if (!f.isFinite() || !d.isFinite() || d == 0.0) return 0.0
        val r = (1.0 + f * t / stability).pow(d)
        return if (r.isFinite()) r.coerceIn(0.0, 1.0) else 0.0
    }

    fun initialStability(w: DoubleArray, rating: Int): Double =
        clampStability(w[(rating.coerceIn(1, 4)) - 1])

    fun initialDifficulty(w: DoubleArray, rating: Int): Double =
        clampDifficulty(w[4] - exp(w[5] * (rating.coerceIn(1, 4) - 1)) + 1.0)

    /** 初始难度 D0(4) 的**未截断**值（难度均值回归用） */
    fun initialDifficultyEasyRaw(w: DoubleArray): Double = w[4] - exp(w[5] * 3.0) + 1.0

    /**
     * 一次复习后的 (S, D)。elapsedDays 从上次复习算起；< 1 走短时记忆公式。
     * 结果写进 [out]（out[0]=S, out[1]=D），避免每次分配对象。
     */
    fun reviewInto(
        w: DoubleArray,
        s0: Double,
        d0: Double,
        elapsedDays: Double,
        rating: Int,
        out: DoubleArray
    ) {
        var s = clampStability(s0)
        var d = clampDifficulty(d0)
        val r = retrievability(w, s, elapsedDays)
        if (elapsedDays < 1.0) {
            var inc = exp(w[17] * ((rating - 3) + w[18])) * s.pow(-w[19])
            if (rating != 1 && inc < 1.0) inc = 1.0
            s = s * inc
        } else if (rating == 1) {
            val longTerm = w[11] * d.pow(-w[12]) * ((s + 1.0).pow(w[13]) - 1.0) *
                exp((1.0 - r) * w[14])
            val shortTerm = s / exp(w[17] * w[18])
            s = minOf(longTerm, shortTerm)
        } else {
            val hardPenalty = if (rating == 2) w[15] else 1.0
            val easyBonus = if (rating == 4) w[16] else 1.0
            val growth = exp(w[8]) * (11.0 - d) * s.pow(-w[9]) *
                (exp((1.0 - r) * w[10]) - 1.0) * hardPenalty * easyBonus
            s = s * (1.0 + growth)
        }
        d = nextDifficulty(w, d, rating)
        out[0] = clampStability(s)
        out[1] = d
    }

    fun nextDifficulty(w: DoubleArray, d: Double, rating: Int): Double {
        val delta = -(w[6] * (rating - 3))
        val dPrime = d + (10.0 - d) * delta / 9.0
        val reverted = w[7] * initialDifficultyEasyRaw(w) + (1.0 - w[7]) * dPrime
        return clampDifficulty(reverted)
    }

    /** 把任意 w 夹进搜索范围（用于读盘 / 拟合结果的最后一道保险）。 */
    fun clampParams(w: DoubleArray): DoubleArray {
        require(w.size == PARAM_COUNT) { "FSRS-6 needs 21 params, got ${w.size}" }
        val out = DoubleArray(PARAM_COUNT)
        for (i in 0 until PARAM_COUNT) {
            val v = w[i]
            out[i] = if (v.isNaN() || !v.isFinite()) FsrsParams.DEFAULT.w[i]
            else v.coerceIn(W_MIN[i], W_MAX[i])
        }
        return out
    }

    /** 全部参数都在界内且有限 */
    fun paramsInBounds(w: DoubleArray): Boolean {
        if (w.size != PARAM_COUNT) return false
        for (i in 0 until PARAM_COUNT) {
            if (!w[i].isFinite()) return false
            if (w[i] < W_MIN[i] || w[i] > W_MAX[i]) return false
        }
        return true
    }
}

/** 拟合参数的元数据（拟合日期 + 样本数，给 UI 显示来源）。 */
data class StoredFsrsParams(
    val params: FsrsParams,
    /** `yyyy-MM-dd`；未知时为空串 */
    val fittedAt: String,
    /** 参与拟合的复习记录条数 */
    val reviewCount: Int
)

/**
 * 参数持久化的最小端口。
 *
 * 生产环境由 `FsrsCoreParamsPort` 接到 fsrs-core 的 `FsrsStoreImpl`
 * （`info/fsrs_params.dat` 是 fsrs-core 的文件，本模块**不写自己的格式**）。
 * 测试可以注入 [InMemoryFsrsParamsPort]，避免任何磁盘副作用。
 */
interface FsrsParamsPort {
    fun load(): StoredFsrsParams?
    fun save(record: StoredFsrsParams): Boolean
    fun clear(): Boolean
}

/** 测试用：纯内存参数端口。 */
class InMemoryFsrsParamsPort(initial: StoredFsrsParams? = null) : FsrsParamsPort {
    var value: StoredFsrsParams? = initial
        private set
    var saveCount: Int = 0
        private set

    override fun load(): StoredFsrsParams? = value
    override fun save(record: StoredFsrsParams): Boolean {
        value = StoredFsrsParams(
            FsrsParams(FsrsMath6.clampParams(record.params.w)),
            record.fittedAt,
            record.reviewCount
        )
        saveCount++
        return true
    }

    override fun clear(): Boolean {
        value = null
        return true
    }
}

/**
 * 兜底实现：`info/fsrs_params.dat` 的文本格式（仅在注入不到 fsrs-core 时用）。
 *
 * ⚠ 与 fsrs-core 的二进制格式**冲突**，默认构造不会用它；测试/离线场景才用。
 */
class TextFsrsParamsPort(root: File) : FsrsParamsPort {

    val file: File = File(root, "info/fsrs_params.dat")

    override fun load(): StoredFsrsParams? {
        if (!file.isFile) return null
        val text = runCatching { file.readText(Charsets.UTF_8) }.getOrNull() ?: return null
        return parse(text)
    }

    override fun save(record: StoredFsrsParams): Boolean {
        return runCatching {
            require(record.params.w.size == FsrsMath6.PARAM_COUNT)
            val dir = file.parentFile
            if (dir != null && !dir.isDirectory) dir.mkdirs()
            val sb = StringBuilder(512)
            sb.append("FSRS-PARAMS 1\n")
            sb.append("fittedAt=").append(record.fittedAt).append('\n')
            sb.append("reviews=").append(record.reviewCount).append('\n')
            for (i in 0 until FsrsMath6.PARAM_COUNT) {
                sb.append("w").append(i).append('=').append(record.params.w[i]).append('\n')
            }
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(sb.toString(), Charsets.UTF_8)
            if (file.exists() && !file.delete()) error("cannot replace ${file.absolutePath}")
            if (!tmp.renameTo(file)) error("cannot write ${file.absolutePath}")
            true
        }.getOrDefault(false)
    }

    override fun clear(): Boolean = runCatching {
        if (file.exists()) file.delete() else true
    }.getOrDefault(false)

    companion object {
        const val HEADER = "FSRS-PARAMS 1"

        fun parse(text: String): StoredFsrsParams? {
            val lines = text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList()
            if (lines.isEmpty() || lines[0] != HEADER) return null
            var fittedAt = ""
            var reviews = 0
            val w = DoubleArray(FsrsMath6.PARAM_COUNT) { Double.NaN }
            var seen = 0
            for (line in lines.drop(1)) {
                val eq = line.indexOf('=')
                if (eq <= 0) return null
                val key = line.substring(0, eq)
                val value = line.substring(eq + 1)
                when {
                    key == "fittedAt" -> fittedAt = value
                    key == "reviews" -> reviews = value.toIntOrNull() ?: return null
                    key.startsWith("w") -> {
                        val idx = key.drop(1).toIntOrNull() ?: return null
                        if (idx !in 0 until FsrsMath6.PARAM_COUNT) return null
                        val v = value.toDoubleOrNull() ?: return null
                        if (!v.isFinite()) return null
                        w[idx] = v
                        seen++
                    }
                    else -> return null
                }
            }
            if (seen != FsrsMath6.PARAM_COUNT) return null
            if (reviews < 0) return null
            if (!FsrsMath6.paramsInBounds(w)) return null
            return StoredFsrsParams(FsrsParams(w), fittedAt, reviews)
        }
    }
}

/**
 * 默认实现：直接读集合的 `info/RepetitionHistory.dat`。
 *
 * @param root 集合根目录（含 info/）
 * @param maxSamples 抽样上限（默认 2000 条；测试可调小以加速）
 * @param port 参数持久化端口。默认 `TextFsrsParamsPort`（兜底）；
 *             fsrs-core 落盘后由 lead/fsrs-core 在构造时注入
 *             `FsrsCoreParamsPort(FsrsStoreImpl.open(root))`，与调度器共用同一份参数。
 */
class FsrsOptimizerImpl(
    root: File,
    private val maxSamples: Int = 2000,
    /** 拟合日期的来源；测试可固定 */
    private val clock: () -> String = { LocalDate.now().toString() },
    private val port: FsrsParamsPort = TextFsrsParamsPort(root)
) : FsrsOptimizer {

    val root: File = root

    /** 当前集合里可用于拟合的 Item 复习记录条数（评分 1..5）。 */
    fun countReviews(): Int = readEvents().size

    /** 已保存的拟合参数；没有则 null。 */
    fun stored(): StoredFsrsParams? = port.load()

    /** 当前生效参数：有拟合参数就用，否则默认。 */
    fun effectiveParams(): FsrsParams = port.load()?.params ?: FsrsParams.DEFAULT

    /** 恢复默认：删除参数文件。 */
    fun resetToDefault(): Boolean = port.clear()

    override fun fit(maxIterations: Int, dryRun: Boolean): FsrsFitReport {
        val events = readEvents()
        val currentRecord = store.load()
        val current = currentRecord?.params ?: FsrsParams.DEFAULT
        val n = events.size

        if (n < MIN_REVIEWS) {
            return FsrsFitReport(
                ok = false,
                reviews = n,
                cards = events.map { it.slot }.distinct().size,
                beforeLoss = 0.0,
                afterLoss = 0.0,
                params = current,
                messages = listOf("样本太少（$n < $MIN_REVIEWS），用默认参数")
            )
        }

        val plans = buildPlans(events, maxSamples)
        val used = plans.sumOf { it.ratings.size }
        val cards = plans.size
        val beforeLoss = loss(current.w, plans)

        val iterations = when {
            maxIterations <= 0 -> DEFAULT_ITERATIONS
            else -> maxIterations.coerceAtMost(MAX_ITERATIONS)
        }
        val start = FsrsMath6.clampParams(current.w)
        val fitted = coordinateDescent(start, plans, iterations)
        val afterLoss = loss(fitted.w, plans)

        val improvement = if (beforeLoss > 0.0) (beforeLoss - afterLoss) / beforeLoss else 0.0
        val messages = ArrayList<String>(4)
        messages.add(
            "用 $used 条复习记录（$cards 张卡）拟合${if (used < n) "（从 $n 条中抽样）" else ""}"
        )
        messages.add("loss 从 ${fmt(beforeLoss)} 降到 ${fmt(afterLoss)}（改善 ${fmt(improvement * 100)}%）")

        if (!(improvement >= MIN_IMPROVEMENT)) {
            messages.add("改善不足 1%，拒绝采用拟合参数，保留原参数")
            return FsrsFitReport(
                ok = false,
                reviews = used,
                cards = cards,
                beforeLoss = beforeLoss,
                afterLoss = afterLoss,
                params = current,
                messages = messages
            )
        }

        val stamped = StoredFsrsParams(FsrsParams(fitted), clock(), used)
        if (!dryRun) {
            runCatching { store.save(stamped) }
                .onSuccess { messages.add("已写入 ${store.file.path}") }
                .onFailure { messages.add("写盘失败：${it.message ?: it.javaClass.simpleName}") }
        } else {
            messages.add("dryRun：未写盘")
        }
        return FsrsFitReport(
            ok = true,
            reviews = used,
            cards = cards,
            beforeLoss = beforeLoss,
            afterLoss = afterLoss,
            params = stamped.params,
            messages = messages
        )
    }

    // ── 读盘 ────────────────────────────────────────────────────────────

    private data class RawEvent(
        val slot: Int,
        val row: Int,
        val day: Int,
        val whenTdt: Double,
        val grade: Int
    )

    private fun readEvents(): List<RawEvent> {
        val f = File(root, "info/RepetitionHistory.dat")
        if (!f.isFile) return emptyList()
        val bytes = runCatching { f.readBytes() }.getOrNull() ?: return emptyList()
        val rows = bytes.size / HISTORY_ROW_SIZE
        if (rows <= 0) return emptyList()
        val out = ArrayList<RawEvent>(rows)
        for (i in 0 until rows) {
            val off = i * HISTORY_ROW_SIZE
            val slot = ByteIO.i32(bytes, off)
            val whenTdt = ByteIO.f64(bytes, off + 10)
            val grade = ByteIO.u8(bytes, off + 24)
            if (slot <= 0 || !whenTdt.isFinite() || whenTdt <= 0.0) continue
            if (grade !in 1..5) continue
            val day = Math.floor(whenTdt).toInt()
            out.add(RawEvent(slot, i + 1, day, whenTdt, grade))
        }
        return out
    }

    private class SeqPlan(
        /** FSRS 评分（1..4），与 [RawEvent] 一一对应 */
        val ratings: IntArray,
        /** elapsedDays[k] = day(k) - day(k-1)；第 0 个位置无意义 */
        val elapsedDays: IntArray
    )

    /**
     * 按槽位分组、按时间排序，取前 [maxSamples] 条（按槽位升序整段取，
     * 只截尾部，保证被保留的序列前缀仍然从该卡第一次复习开始）。
     */
    private fun buildPlans(events: List<RawEvent>, maxSamples: Int): List<SeqPlan> {
        val bySlot = events.groupBy { it.slot }.toSortedMap()
        val plans = ArrayList<SeqPlan>()
        var used = 0
        for (list in bySlot.values) {
            if (used >= maxSamples) break
            val sorted = list.sortedWith(compareBy<RawEvent>({ it.whenTdt }, { it.row }))
            val remaining = maxSamples - used
            if (remaining < 2) break
            val take = minOf(sorted.size, remaining)
            if (take < 2) continue
            val ratings = IntArray(take)
            val elapsed = IntArray(take)
            for (k in 0 until take) {
                ratings[k] = FsrsMath6.rating(sorted[k].grade)
                elapsed[k] = if (k == 0) 0 else (sorted[k].day - sorted[k - 1].day).coerceAtLeast(0)
            }
            plans.add(SeqPlan(ratings, elapsed))
            used += take
        }
        return plans
    }

    // ── 目标函数 ────────────────────────────────────────────────────────

    private fun loss(w: DoubleArray, plans: List<SeqPlan>): Double {
        val f = FsrsMath6.factor(w)
        val decay = FsrsMath6.decay(w)
        if (!f.isFinite() || !decay.isFinite() || decay == 0.0 || f <= 0.0) return Double.POSITIVE_INFINITY
        val scratch = DoubleArray(2)
        var total = 0.0
        for (plan in plans) {
            var s = FsrsMath6.initialStability(w, plan.ratings[0])
            var d = FsrsMath6.initialDifficulty(w, plan.ratings[0])
            for (k in 1 until plan.ratings.size) {
                val elapsed = plan.elapsedDays[k].toDouble()
                var r = (1.0 + f * elapsed / s).pow(decay)
                if (!r.isFinite()) r = 0.0
                r = r.coerceIn(1e-6, 1.0 - 1e-6)
                val y = if (plan.ratings[k] >= 3) 1.0 else 0.0
                total -= if (y > 0.5) ln(r) else ln(1.0 - r)
                FsrsMath6.reviewInto(w, s, d, elapsed, plan.ratings[k], scratch)
                s = scratch[0]
                d = scratch[1]
            }
        }
        return if (total.isFinite()) total else Double.POSITIVE_INFINITY
    }

    private fun coordinateDescent(
        start: DoubleArray,
        plans: List<SeqPlan>,
        iterations: Int
    ): DoubleArray {
        val w = start.copyOf()
        var bestLoss = loss(w, plans)
        if (!bestLoss.isFinite()) return FsrsMath6.clampParams(start)
        val factors = doubleArrayOf(0.9, 0.95, 1.0, 1.05, 1.1)
        for (iter in 0 until iterations) {
            var improvedAny = false
            for (i in 0 until FsrsMath6.PARAM_COUNT) {
                var bestValue = w[i]
                var bestLocal = bestLoss
                for (factor in factors) {
                    val candidate = (w[i] * factor).coerceIn(FsrsMath6.W_MIN[i], FsrsMath6.W_MAX[i])
                    if (candidate == w[i]) continue
                    val trial = w.copyOf()
                    trial[i] = candidate
                    val l = loss(trial, plans)
                    if (l < bestLocal - LOSS_EPS) {
                        bestLocal = l
                        bestValue = candidate
                    }
                }
                if (bestLocal < bestLoss - LOSS_EPS) {
                    w[i] = bestValue
                    bestLoss = bestLocal
                    improvedAny = true
                }
            }
            if (!improvedAny) break
        }
        return FsrsMath6.clampParams(w)
    }

    private fun fmt(v: Double): String = when {
        !v.isFinite() -> v.toString()
        v == 0.0 -> "0"
        kotlin.math.abs(v) >= 1000 -> String.format(java.util.Locale.ROOT, "%.1f", v)
        else -> String.format(java.util.Locale.ROOT, "%.4f", v).trimEnd('0').trimEnd('.')
    }

    companion object {
        /** 一条 RepetitionHistory 记录 39 字节 */
        const val HISTORY_ROW_SIZE = 39

        const val MIN_REVIEWS = 200
        const val DEFAULT_ITERATIONS = 100
        const val MAX_ITERATIONS = 1000
        const val MIN_IMPROVEMENT = 0.01

        private const val LOSS_EPS = 1e-10
    }
}

/**
 * 给 UI 的单次拟合计时/进度用的小包装：在后台线程跑，UI 只拿最终报告。
 * （Compose 侧用 withContext(Dispatchers.Default) 调用即可，不需要额外线程池。）
 */
object FsrsFitter {
    /** 从集合根目录构造优化器；路径为空或不是目录时返回 null。 */
    fun forRoot(rootPath: String?): FsrsOptimizerImpl? {
        if (rootPath.isNullOrBlank()) return null
        val dir = File(rootPath)
        if (!dir.isDirectory) return null
        return FsrsOptimizerImpl(dir)
    }

    /** 大致的损失下降百分比（0..100）；before<=0 时返回 0。 */
    fun improvementPercent(before: Double, after: Double): Double {
        if (!before.isFinite() || before <= 0.0) return 0.0
        if (!after.isFinite()) return 0.0
        return ((before - after) / before * 100.0).coerceAtLeast(0.0)
    }

    /** 默认参数下，给定 S/D/elapsed 的 R（UI 预览用，不依赖 Fsrs.kt）。 */
    fun defaultRetrievability(stability: Double, elapsedDays: Double): Double =
        FsrsMath6.retrievability(FsrsParams.DEFAULT.w, stability, elapsedDays)

    /** 目标保留率对应的间隔（天，向上取整，至少 1） */
    fun intervalForRetention(stability: Double, retention: Double): Int {
        val w = FsrsParams.DEFAULT.w
        val f = FsrsMath6.factor(w)
        val d = FsrsMath6.decay(w)
        if (!f.isFinite() || f <= 0.0 || !d.isFinite() || d == 0.0) return 1
        val r = retention.coerceIn(0.05, 0.99)
        val days = stability / f * (r.pow(1.0 / d) - 1.0)
        if (!days.isFinite() || days <= 0.0) return 1
        return days.roundToInt().coerceAtLeast(1)
    }
}

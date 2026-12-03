package com.supermemo.engine

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  调度公式 —— 从 smrealfactor.pas / smsched.pas / smitem.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 两层算法，别混：
 *
 *  ── 第一层：Item（记忆卡片，SM-17/FSRS 方向） ──────────────────────────
 *      AF'      = 1.2 + (AF − 1.2) × F(grade)                 F 见 [gradeFactor]
 *      interval = ceil(old × AF_before)；grade=Bad(1) → 恒 1 天
 *      证据：ITEM_SCHEDULING_REPORT.md §2.2（AF 逐位到 1e-12）
 *
 *  ── 第二层：Topic（阅读材料，另一套公式，千万别拿 Item 的套） ──────────
 *      new  = Round(old × AF_before) + J                      J 默认 +1（Min=Max=1）
 *      AF'  = AF + (AF − 1.01) × r/(r+15)                     r = new/old
 *      ★ 计算时 AF 夹到 [1.01, 3.0]（静态 0xa8e7e3）
 *      ★ 写回 +28 时 AF 夹到 [1.01, 6.0]（55 样本实测）
 *      ★ 名义值（加 J 之前）夹到 44530（f32 @0xa8e9a8）
 *      ★ 加 J 之后**不再**夹 44530 —— 原版顺序如此，实测峰值 44603
 *      ★ 不实现「保增长 new ≥ old+1」（静态有，实测样本与之抵触，
 *        见 smrealfactor.pas 的说明；触发条件仍是 Open 项）
 *      ★ 日号是 signed-16：day ≤ 32767，所以可重复的 old ≤ 32766
 *
 *  Topic 首重复链（实测可验证）：1 → 2 → 3 → 5 → 7 → 10 → 14
 *
 *  另外提供 [Real6]：ElementInfo 里 +28(AF) / +34(ratio) / +103(ordinal) 用的
 *  6 字节 Real48 编解码（指数在前、尾数小端）。B 模块只通过 TxScope 拿原始字节，
 *  所以需要自己解这两个字段；算法照 smnumcodec.pas 逐位实现。
 */
object Scheduler {

    // ── Topic 常量（smrealfactor.pas） ─────────────────────────────────────
    /** Topic AF 的下界，也是 AF 更新的不动点（**不是** Item 的 1.2） */
    const val TOPIC_AF_ANCHOR = 1.01
    /** 写回 +28 的上界（55 样本实测：AF 写成 200 / 14000 一律回 6.0） */
    const val TOPIC_AF_MAX = 6.0
    /** 计算 interval 时用的 AF 上界（静态 FUN_00a8e788 @0xa8e7e3） */
    const val TOPIC_AF_COMPUTE_MAX = 3.0
    /** 名义 interval 的夹取点（f32 @0xa8e9a8，夹在加抖动之前） */
    const val TOPIC_INTERVAL_MAX = 44530
    /** Topic 抖动范围。R3-A 实测 11/11 全 +1，默认 Min=Max=1（确定性） */
    const val TOPIC_JITTER_MIN = 1
    const val TOPIC_JITTER_MAX = 1
    /** 原版给新 Topic 的默认 A-Factor（smnumcodec.AF_DEFAULT_TOPIC） */
    const val TOPIC_DEFAULT_AF = 1.2

    // ── Item 常量（smrealfactor.pas / smitem.pas） ────────────────────────
    /** Item AF 的下界与不动点 */
    const val ITEM_AF_BASE = 1.2
    /** 原版给新 Item 的默认 A-Factor（Cloze 用 3.92） */
    const val ITEM_AF_DEFAULT = 3.92
    /** Item AF 写回上界（smitem.SMITEM_AF_MAX） */
    const val ITEM_AF_MAX = 6.0

    /** 提交层统一夹取（smsched.SM_SCHED_INTERVAL_MAX，0xa79d2d cmp 0xC350） */
    const val SCHED_INTERVAL_MAX = 50000
    /** Item 计算函数自己的上界（f32 @0x943f64，Item / Reschedule 对话路径） */
    const val ITEM_INTERVAL_MAX = 43800

    // ══════════════════════════════════════════════════════════════════════
    //  舍入：FPC 的 Round 是「四舍六入、.5 取偶」；Kotlin 的 roundToInt 是 .5 向上
    // ══════════════════════════════════════════════════════════════════════

    /** 复刻 FreePascal `Round`（banker's rounding，.5 取偶）。仅用于非负量。 */
    fun roundHalfEven(x: Double): Long {
        if (x.isNaN() || x.isInfinite()) return 0L
        val f = floor(x)
        val d = x - f
        return when {
            d < 0.5 -> f.toLong()
            d > 0.5 -> (f + 1.0).toLong()
            else -> if ((f.toLong() and 1L) == 0L) f.toLong() else (f + 1.0).toLong()
        }
    }

    /**
     * FPC `Ceil` 的噪声保护版。
     *
     * 原版 smrealfactor 写的是 `iv := iv * (1.0 + 1e-9); Ceil(iv)`，注释说是为了
     * 抹掉 Real48 解回的 1e-13 底噪（`10 * 1.2000000000000002` 会 Ceil 成 13）。
     * 但数学上乘 (1+1e-9) **不能**把 12.000000000000002 变回 12 —— 它只会把
     * 12.000000012 变成 13。真正能实现该注释意图的是「先用相对容差把近整数拉回整数」，
     * 这里就按注释的意图实现：近似整数按整数算，否则向上取整。
     */
    fun ceilNoiseGuarded(raw: Double): Int {
        if (raw.isNaN()) return 1
        val eps = 1e-9 * maxOf(1.0, abs(raw))
        val v = raw - eps
        val c = ceil(v)
        if (c.isInfinite() || c > 1e9) return SCHED_INTERVAL_MAX
        return c.toInt().coerceAtLeast(1)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Topic
    // ══════════════════════════════════════════════════════════════════════

    /** 计算 interval 时用的 AF：NaN→锚点，再夹 [1.01, 3.0]（**不是** 6.0） */
    fun topicAFForCompute(afBefore: Double): Double {
        var af = afBefore
        if (af.isNaN()) af = TOPIC_AF_ANCHOR
        if (af < TOPIC_AF_ANCHOR) af = TOPIC_AF_ANCHOR
        if (af > TOPIC_AF_COMPUTE_MAX) af = TOPIC_AF_COMPUTE_MAX
        return af
    }

    /**
     * Topic 名义间隔：`Round(old × AF) + J`。
     *
     * 顺序严格照原版：算 AF（夹 3.0）→ 乘 → Round → 夹 44530 → 加 J → 下限 1。
     * 抖动之后**不再**夹 44530（所以 `jitter = +3` 时结果可以是 44533）。
     *
     * @param jitter 默认 +1（原版 Min=Max=1 的确定性行为）
     */
    fun topicNominalInterval(
        oldInterval: Int,
        afBefore: Double,
        jitter: Int = TOPIC_JITTER_MIN
    ): Int {
        val af = topicAFForCompute(afBefore)
        val raw = if (oldInterval < 1) af * 1.0 else oldInterval * af
        var result = roundHalfEven(raw).toInt()
        if (result > TOPIC_INTERVAL_MAX) result = TOPIC_INTERVAL_MAX
        result += jitter
        if (result < 1) result = 1
        return result
    }

    /** Topic AF 更新：`AF + (AF − 1.01) × r/(r+15)`，结果夹 [1.01, 6.0] */
    fun topicNextAF(af: Double, ratio: Double): Double {
        if (af.isNaN()) return TOPIC_AF_ANCHOR
        var r = ratio
        if (r.isNaN() || r <= 0.0) r = 1.0

        var result = af + (af - TOPIC_AF_ANCHOR) * r / (r + 15.0)
        if (result < TOPIC_AF_ANCHOR) result = TOPIC_AF_ANCHOR
        if (result > TOPIC_AF_MAX) result = TOPIC_AF_MAX
        return result
    }

    /** 一次完整 Topic 重复的结果 */
    data class TopicRepeatResult(
        val newInterval: Int,
        val newAF: Double,
        val ratio: Double
    )

    /**
     * 完整的一次 Topic 重复：一次算出 new interval / new AF / ratio。
     *
     * @param afBefore 本次重复**之前**的 +28（AF 为 0 表示未初始化，调用方应自己
     *                 换成 [TOPIC_DEFAULT_AF]；这里按原版把 0 当 <1.01 处理）
     * @return 输入无效（间隔为负 / AF 为 NaN）时返回 null
     */
    fun topicRepeat(
        oldInterval: Int,
        afBefore: Double,
        jitter: Int = TOPIC_JITTER_MIN
    ): TopicRepeatResult? {
        if (oldInterval < 0 || afBefore.isNaN()) return null

        val oldIv = if (oldInterval < 1) 1 else oldInterval
        val newIv = topicNominalInterval(oldIv, afBefore, jitter)
        val ratio = newIv.toDouble() / oldIv
        val newAF = topicNextAF(afBefore, ratio)
        return TopicRepeatResult(newIv, newAF, ratio)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Item
    // ══════════════════════════════════════════════════════════════════════

    /** Item 评分 → AF 修正乘子 F(grade)。F(2) 未实测，是线性内插。 */
    fun gradeFactor(grade: Int): Double = when (grade) {
        1 -> 0.1500000000000      // Bad
        2 -> 0.2791217290000      // Fail（未实测，F(1)..F(3) 内插）
        3 -> 0.4082434574716      // Pass
        4 -> 0.5100460643000      // Good
        5 -> 1.0017485199886      // Bright / Great
        else -> 1.0               // 未知评分：不改 AF
    }

    /**
     * Item AF 更新：`AF' = 1.2 + (AF − 1.2) × F(grade)`，写回夹 [1.2, 6.0]。
     * AF ≤ 0 视为未初始化，原值返回（smsrealfactor.NextAF 的行为）。
     */
    fun itemNextAF(af: Double, grade: Int): Double {
        if (af <= 0.0) return af
        var result = ITEM_AF_BASE + (af - ITEM_AF_BASE) * gradeFactor(grade)
        if (result < ITEM_AF_BASE) result = ITEM_AF_BASE
        if (result > ITEM_AF_MAX) result = ITEM_AF_MAX
        return result
    }

    /**
     * Item 名义间隔：`ceil(old × AF_before)`；Bad(1) → 恒 1 天。
     *
     * `old < 1` 时按原版 `iv := 1.0`（首次重复）。
     * 加 [ceilNoiseGuarded] 的容差，避免 `10 × 1.2000000000000002` 变成 13。
     */
    fun itemNominalInterval(
        oldInterval: Int,
        afBefore: Double,
        grade: Int,
        jitter: Int = 0
    ): Int {
        if (grade == 1) return 1
        var iv = if (oldInterval < 1) 1.0 else oldInterval * afBefore
        if (iv.isNaN()) iv = 1.0
        if (iv < 1.0) iv = 1.0
        var result = ceilNoiseGuarded(iv)
        if (jitter > 0) result += randomInclusive(jitter)
        if (result < 1) result = 1
        if (result > SCHED_INTERVAL_MAX) result = SCHED_INTERVAL_MAX
        return result
    }

    /** 一次完整 Item 评分的结果 */
    data class ItemRepeatResult(
        val newInterval: Int,
        val newAF: Double,
        val ratio: Double
    )

    /**
     * 完整的一次 Item 评分（等价 smsched.ApplyReview 的公式部分）：
     * AF 用**评分前**的值算 interval，再更新 AF。
     *
     * @param afBefore AF ≤ 0 时按 1.2 起步（原版未初始化口径）
     * @param oldInterval 元素当前 +16；0 表示首次
     * @param grade 1..5
     */
    fun itemRepeat(
        oldInterval: Int,
        afBefore: Double,
        grade: Int,
        jitter: Int = 0
    ): ItemRepeatResult {
        val af = if (afBefore <= 0.0) ITEM_AF_BASE else afBefore
        val newIv = itemNominalInterval(oldInterval, af, grade, jitter)
        val newAF = if (afBefore <= 0.0) af else itemNextAF(afBefore, grade)
        val ratio = if (oldInterval > 0) newIv.toDouble() / oldInterval else 0.0
        return ItemRepeatResult(newIv, newAF, ratio)
    }

    // ── 随机（默认关闭；只有 jitter > 0 才用到，测试永远走确定性分支） ──
    private val rng = java.util.Random(19L)

    private fun randomInclusive(max: Int): Int = if (max <= 0) 0 else rng.nextInt(max + 1)

    /** 供测试复位 RNG（jitter 分支只影响显式开启 jitter 的调用） */
    fun reseedRandom(seed: Long) {
        rng.setSeed(seed)
    }
}

/**
 * ElementInfo.dat 里 6 字节实数字段的编解码（AF / ratio / ordinal）。
 *
 * 布局（smnumcodec.pas 实测定死，与教材里的 Real48 不同）：
 * ```
 *   +0    E          指数字节，偏置 129（E=129 → 2^0）
 *   +1..5 f0..f4     39 位尾数，小端（+1 是最低字节）
 *                    AF 的 bit39 是符号位，落在 +5 的 bit7
 *   value = (-1)^sign × (1 + f/2^39) × 2^(E−129)
 * ```
 * 全 0 六字节 = 0.0（字段从未初始化）。
 * 解码用「乘/除 2 的整数次幂」，不经 Power/Exp，保证与 Pascal/Python 侧逐位一致。
 */
object Real6 {

    const val SIZE = 6
    const val EXP_BIAS = 129
    const val FRAC_BITS = 39
    const val FRAC_ONE = 549755813888.0          // 2^39
    const val FRAC_MASK = 0x7FFFFFFFFFL          // 39 位
    const val SIGN_BIT = 0x8000000000L           // bit39

    private fun scale2(x: Double, e0: Int): Double {
        var v = x
        var e = e0
        while (e > 0) { v *= 2.0; e-- }
        while (e < 0) { v *= 0.5; e++ }
        return v
    }

    private fun readMant40(raw: ByteArray, off: Int): Long {
        var m = 0L
        for (i in 5 downTo 1) {
            m = (m shl 8) or (raw[off + i].toLong() and 0xFF)
        }
        return m
    }

    /** 解 AF / ratio（同编码）。数据不足 6 字节时返回 0.0。 */
    fun decode(raw: ByteArray, off: Int = 0): Double {
        if (raw.size < off + SIZE) return 0.0
        var allZero = true
        for (i in 0 until SIZE) if (raw[off + i] != 0.toByte()) { allZero = false; break }
        if (allZero) return 0.0

        val exp = raw[off].toInt() and 0xFF
        val mant = readMant40(raw, off)
        val sign = if ((mant and SIGN_BIT) != 0L) -1.0 else 1.0
        val frac = (mant and FRAC_MASK).toDouble() / FRAC_ONE
        return sign * (1.0 + frac) * scale2(1.0, exp - EXP_BIAS)
    }

    /** 编 AF / ratio。0 或 NaN → 全 0（字段未初始化）；超范围时钳到 [1e-30, 1e30]。 */
    fun encode(value: Double): ByteArray {
        val out = ByteArray(SIZE)
        if (value == 0.0 || value.isNaN()) return out

        val neg = value < 0.0
        var x = abs(value)
        if (x.isInfinite()) x = 1e30
        var exp = EXP_BIAS
        while (x >= 2.0) { x *= 0.5; exp++ }
        while (x < 1.0) { x *= 2.0; exp-- }
        if (exp < 0) { exp = 0; x = 1.0 }
        if (exp > 255) { exp = 255; x = 1.0 }

        var mant = ((x - 1.0) * FRAC_ONE + 0.5).toLong()
        if (mant >= SIGN_BIT) { mant = 0; exp++ }
        if (neg) mant = mant or SIGN_BIT

        out[0] = (exp and 0xFF).toByte()
        var m = mant
        for (i in 1..5) {
            out[i] = (m and 0xFF).toByte()
            m = m ushr 8
        }
        return out
    }

    /** 解码 ordinal（+103，40 位**无符号**尾数，没有符号位） */
    fun decodeOrdinal(raw: ByteArray, off: Int = 0): Double {
        if (raw.size < off + SIZE) return 0.0
        var m = 0L
        for (i in 5 downTo 1) m = (m shl 8) or (raw[off + i].toLong() and 0xFF)
        val exp = raw[off].toInt() and 0xFF
        if (exp == 0 && m == 0L) return 0.0
        return (1.0 + m.toDouble() / FRAC_ONE) * scale2(1.0, exp - EXP_BIAS)
    }

    /** 编 ordinal；负值抛 IllegalArgumentException（原版也拒绝负序号） */
    fun encodeOrdinal(value: Double): ByteArray {
        require(value >= 0.0 && !value.isNaN()) { "negative ordinal rejected: $value" }
        val out = ByteArray(SIZE)
        if (value == 0.0) return out
        var x = value
        var exp = EXP_BIAS
        while (x >= 2.0) { x *= 0.5; exp++ }
        while (x < 1.0) { x *= 2.0; exp-- }
        if (exp < 0) { exp = 0; x = 1.0 }
        if (exp > 255) { exp = 255; x = 1.0 }
        var mant = ((x - 1.0) * FRAC_ONE + 0.5).toLong()
        if (mant >= SIGN_BIT) { mant = 0; exp++ }
        out[0] = (exp and 0xFF).toByte()
        var m = mant
        for (i in 1..5) {
            out[i] = (m and 0xFF).toByte()
            m = m ushr 8
        }
        return out
    }
}

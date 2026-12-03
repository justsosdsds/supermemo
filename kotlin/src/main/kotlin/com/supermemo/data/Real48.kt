package com.supermemo.data

/**
 * Delphi 6 字节实数（Real48 / MBF-40，指数在前）编解码。
 *
 * 转译来源：`sm19src/units/smnumcodec.pas`（逐行对照，公式与舍入规则未改）。
 *
 * ── 两种变体 ─────────────────────────────────────────────────────────
 *   AF / ratio（有符号，+28 / +34）
 *     +0  E         指数字节，偏置 129
 *     +1..+5        39 位尾数，小端（+1 最低字节）
 *                   其中 bit39 是**符号位**，落在 +5 的 bit7
 *     value = (-1)^sign * (1 + f / 2^39) * 2^(E-129)
 *
 *   ordinal（无符号，+103）
 *     同上布局，但整 40 位都是尾数（没有符号位），负数被拒绝。
 *     value = (1 + M / 2^39) * 2^(E-129)
 *
 *   全 0 六字节 = 0.0（字段从未初始化）。
 *
 * ── 为什么不能直接用 Double ───────────────────────────────────────────
 *   这是 Borland Real48 的「指数在前 + 尾数小端」换位版，不是教材里
 *   「5 字节尾数 + 指数在最后」的布局。判据（smnumcodec.pas 的实测记录）：
 *     * 未动过的元素都是 81 9A 99 99 99 19 == 1.2（SM-19 默认 A-Factor）
 *     * 新建 Item 都是 82 14 AE 47 E1 7A == 3.92
 *     * +34 用同一编码：81 00 00 00 00 00 / 82 00 00 00 00 00 /
 *       82 00 00 00 00 40 / 83 00 00 00 00 00 == 1 / 2 / 3 / 4
 *       尾数全 0 解成 1.0 同时钉死了偏置 129 与「隐含前导 1」。
 *
 * ── 精度 ─────────────────────────────────────────────────────────────
 *   解码用整数乘 2 的整数次幂（[scale2]，只用 *2 与 *0.5，都是精确运算），
 *   不经过 `pow/exp/ln`，所以与 Pascal/Python 侧逐位一致；
 *   编码按「39 位尾数、四舍五入（.5 向上）」实现，与 sm19.exe 写出的字节相同。
 */
object Real48 {

    /** 字段长度 */
    const val SIZE = 6

    /** 指数偏置：E = 129 表示 2^0 */
    const val EXP_BIAS = 129

    /** 尾数有效位数 */
    const val FRAC_BITS = 39

    /** 2^39，尾数分数的分母；Double 能精确表示 */
    const val FRAC_ONE = 549755813888.0

    /** 尾数 39 位的掩码（$7F FF FF FF FF） */
    const val FRAC_MASK = 0x7FFFFFFFFFL

    /** 符号位（$80 00 00 00 00） */
    const val SIGN_BIT = 0x8000000000L

    // ── 元素记录里的偏移 ────────────────────────────────────────────────
    const val OFFSET_AF = 28
    const val OFFSET_RATIO = 34
    const val OFFSET_ORDINAL = 103

    /** 原版新建元素时的默认 A-Factor */
    const val AF_DEFAULT_TOPIC = 1.2
    const val AF_DEFAULT_ITEM = 3.92

    private fun allZero(raw: ByteArray, off: Int): Boolean {
        for (i in 0 until SIZE) if (raw[off + i] != 0.toByte()) return false
        return true
    }

    /** 把 raw[off+1 .. off+5] 拼成 40 位无符号整数（小端）。 */
    fun readMant40(raw: ByteArray, off: Int): Long {
        var m = 0L
        for (i in 5 downTo 1) {
            m = (m shl 8) or (raw[off + i].toLong() and 0xFFL)
        }
        return m
    }

    private fun writeMant40(dst: ByteArray, off: Int, mant0: Long) {
        var mant = mant0
        for (i in 1..5) {
            dst[off + i] = (mant and 0xFFL).toByte()
            mant = mant ushr 8
        }
    }

    /** 乘 / 除以 2 的整数次幂。只用 *2 与 *0.5（精确的 2 的幂），不引入舍入误差。 */
    private fun scale2(x0: Double, e0: Int): Double {
        var x = x0
        var e = e0
        while (e > 0) {
            x *= 2.0
            e--
        }
        while (e < 0) {
            x *= 0.5
            e++
        }
        return x
    }

    /**
     * 有符号 6 字节实数（AF / ratio）。
     * 越界（off + 6 > raw.size）抛 [IllegalArgumentException]。
     */
    fun decode(raw: ByteArray, off: Int = 0): Double {
        require(off >= 0 && off + SIZE <= raw.size) {
            "Real48.decode needs $SIZE bytes at $off, buffer is ${raw.size}"
        }
        if (allZero(raw, off)) return 0.0
        val exp = raw[off].toInt() and 0xFF
        val mant = readMant40(raw, off)
        val sign = if (mant and SIGN_BIT != 0L) -1.0 else 1.0
        val frac = (mant and FRAC_MASK).toDouble() / FRAC_ONE
        return sign * (1.0 + frac) * scale2(1.0, exp - EXP_BIAS)
    }

    /** 有符号编码。Value = 0 或 NaN 返回全 0（= 字段未初始化）。 */
    fun encode(value: Double): ByteArray {
        val out = ByteArray(SIZE)
        if (value == 0.0 || value.isNaN()) return out // 全 0

        val neg = value < 0.0
        var x = if (neg) -value else value
        var exp = EXP_BIAS
        while (x >= 2.0) {
            x *= 0.5
            exp++
        }
        while (x < 1.0) {
            x *= 2.0
            exp--
        }
        // 尾数四舍五入（.5 向上）。x-1 与 2^39 都是精确运算。
        var mant = ((x - 1.0) * FRAC_ONE + 0.5).toLong()
        if (mant >= SIGN_BIT) { // 进位到下一个 2 的幂
            mant = 0L
            exp++
        }
        require(exp in 0..255) { "A-Factor out of Real48 range: $value" }
        if (neg) mant = mant or SIGN_BIT
        out[0] = exp.toByte()
        writeMant40(out, 0, mant)
        return out
    }

    /** 把编码后的 6 字节写进 dst[off..off+5] */
    fun encodeInto(dst: ByteArray, off: Int, value: Double) {
        val b = encode(value)
        System.arraycopy(b, 0, dst, off, SIZE)
    }

    // ── AF / ratio：就是有符号变体，别名只为让调用点自解释 ──────────────

    fun decodeAF(raw: ByteArray, off: Int = 0): Double = decode(raw, off)
    fun encodeAF(value: Double): ByteArray = encode(value)

    fun decodeRatio(raw: ByteArray, off: Int = 0): Double = decode(raw, off)
    fun encodeRatio(value: Double): ByteArray = encode(value)

    /** 无符号变体（ordinal）。全 0 = 0.0。 */
    fun decodeOrdinal(raw: ByteArray, off: Int = 0): Double {
        require(off >= 0 && off + SIZE <= raw.size) {
            "Real48.decodeOrdinal needs $SIZE bytes at $off, buffer is ${raw.size}"
        }
        if (allZero(raw, off)) return 0.0
        val exp = raw[off].toInt() and 0xFF
        val mant = readMant40(raw, off)
        return (1.0 + mant.toDouble() / FRAC_ONE) * scale2(1.0, exp - EXP_BIAS)
    }

    /**
     * ordinal 编码。Value = 0 返回全 0；负数抛 [IllegalArgumentException]
     * （原版也拒绝负序号）。
     */
    fun encodeOrdinal(value: Double): ByteArray {
        require(!value.isNaN() && Math.abs(value) <= 1.0E300) { "ordinal must be a finite number" }
        require(value >= 0.0) { "negative ordinal rejected: $value" }
        val out = ByteArray(SIZE)
        if (value == 0.0) return out

        var x = value
        var exp = EXP_BIAS
        while (x >= 2.0) {
            x *= 0.5
            exp++
        }
        while (x < 1.0) {
            x *= 2.0
            exp--
        }
        var mant = ((x - 1.0) * FRAC_ONE + 0.5).toLong()
        if (mant >= SIGN_BIT) {
            mant = 0L
            exp++
        }
        require(exp in 0..255) { "ordinal out of 6-byte range: $value" }
        out[0] = exp.toByte()
        writeMant40(out, 0, mant)
        return out
    }

    fun encodeOrdinalInto(dst: ByteArray, off: Int, value: Double) {
        val b = encodeOrdinal(value)
        System.arraycopy(b, 0, dst, off, SIZE)
    }

    /** 单行十六进制（大写、空格分隔），日志/断言用。 */
    fun hex(raw: ByteArray, off: Int = 0, len: Int = raw.size): String {
        val end = minOf(off + len, raw.size)
        val sb = StringBuilder((end - off) * 3)
        for (i in off until end) {
            if (i > off) sb.append(' ')
            sb.append(String.format("%02X", raw[i].toInt() and 0xFF))
        }
        return sb.toString()
    }
}

package com.supermemo.data

/**
 * 小端字节读写 / 拼接工具。
 *
 * 转译来源：`smwrite.pas`、`smtextreg.pas`、`smcomponwr.pas` 里各自重复的那一组
 * `GetU16 / PutU16 / GetI32 / PutI32`。这里集中一份，避免每个单元漂移。
 *
 * 约定：所有偏移都是 **0 基**；越界一律抛 [IndexOutOfBoundsException]（不静默截断），
 * 因为静默截断在写回路径上会悄悄写坏集合。
 */
object ByteIO {

    fun u8(b: ByteArray, off: Int): Int = b[off].toInt() and 0xFF

    fun u16(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or ((b[off + 1].toInt() and 0xFF) shl 8)

    fun i16(b: ByteArray, off: Int): Int = u16(b, off).toShort().toInt()

    fun i32(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or
            ((b[off + 1].toInt() and 0xFF) shl 8) or
            ((b[off + 2].toInt() and 0xFF) shl 16) or
            ((b[off + 3].toInt() and 0xFF) shl 24)

    fun u32(b: ByteArray, off: Int): Long = i32(b, off).toLong() and 0xFFFFFFFFL

    fun f64(b: ByteArray, off: Int): Double {
        var bits = 0L
        for (i in 7 downTo 0) {
            bits = (bits shl 8) or (b[off + i].toLong() and 0xFFL)
        }
        return Double.fromBits(bits)
    }

    fun putU8(b: ByteArray, off: Int, value: Int) {
        b[off] = (value and 0xFF).toByte()
    }

    fun putU16(b: ByteArray, off: Int, value: Int) {
        b[off] = (value and 0xFF).toByte()
        b[off + 1] = ((value ushr 8) and 0xFF).toByte()
    }

    fun putI32(b: ByteArray, off: Int, value: Int) {
        b[off] = (value and 0xFF).toByte()
        b[off + 1] = ((value ushr 8) and 0xFF).toByte()
        b[off + 2] = ((value ushr 16) and 0xFF).toByte()
        b[off + 3] = ((value ushr 24) and 0xFF).toByte()
    }

    fun putU32(b: ByteArray, off: Int, value: Long) = putI32(b, off, value.toInt())

    fun putF64(b: ByteArray, off: Int, value: Double) {
        var bits = value.toRawBits()
        for (i in 0 until 8) {
            b[off + i] = (bits and 0xFFL).toByte()
            bits = bits ushr 8
        }
    }

    fun zeros(n: Int): ByteArray = ByteArray(n)

    fun concat(a: ByteArray, b: ByteArray): ByteArray {
        if (b.isEmpty()) return a.copyOf()
        if (a.isEmpty()) return b.copyOf()
        val out = ByteArray(a.size + b.size)
        System.arraycopy(a, 0, out, 0, a.size)
        System.arraycopy(b, 0, out, a.size, b.size)
        return out
    }

    /** 把 ins 插到 src 的 at 处（0..src.size）；at 越界抛异常。 */
    fun insert(src: ByteArray, ins: ByteArray, at: Int): ByteArray {
        require(at in 0..src.size) { "insert position $at out of bounds (length ${src.size})" }
        val out = ByteArray(src.size + ins.size)
        System.arraycopy(src, 0, out, 0, at)
        System.arraycopy(ins, 0, out, at, ins.size)
        System.arraycopy(src, at, out, at + ins.size, src.size - at)
        return out
    }

    fun bytesEqual(a: ByteArray, b: ByteArray): Boolean = a.contentEquals(b)

    /** 单次左到右扫描，把 pattern 的非重叠出现替换成单字节 rep。 */
    fun replacePattern(src: ByteArray, pattern: ByteArray, rep: Byte): ByteArray {
        if (pattern.isEmpty()) return src.copyOf()
        val out = ByteArray(src.size)
        var n = 0
        var i = 0
        while (i < src.size) {
            var match = i + pattern.size <= src.size
            if (match) {
                for (j in pattern.indices) {
                    if (src[i + j] != pattern[j]) {
                        match = false
                        break
                    }
                }
            }
            if (match) {
                out[n++] = rep
                i += pattern.size
            } else {
                out[n++] = src[i]
                i++
            }
        }
        return out.copyOf(n)
    }

    /** 无符号字节序比较（与 Python 的 bytes 比较一致：前缀相同则短的更小）。 */
    fun compare(a: ByteArray, b: ByteArray): Int {
        val n = minOf(a.size, b.size)
        for (i in 0 until n) {
            val x = a[i].toInt() and 0xFF
            val y = b[i].toInt() and 0xFF
            if (x != y) return if (x < y) -1 else 1
        }
        return when {
            a.size == b.size -> 0
            a.size < b.size -> -1
            else -> 1
        }
    }

    fun hex(b: ByteArray, from: Int = 0, len: Int = b.size - from): String {
        val end = minOf(from + len, b.size)
        val sb = StringBuilder((end - from) * 2)
        for (i in from until end) sb.append(String.format("%02X", b[i].toInt() and 0xFF))
        return sb.toString()
    }

    /** 把一段字节按 UTF-8 解码（原版把文本按字节存，We 侧一律 UTF-8）。 */
    fun utf8(b: ByteArray, from: Int = 0, len: Int = b.size - from): String {
        if (len <= 0) return ""
        return String(b, from, minOf(len, b.size - from), Charsets.UTF_8)
    }
}

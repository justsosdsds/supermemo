package com.supermemo.data

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * Real48 编解码的锚点测试。
 *
 * 4 个锚点是任务书给的、由 sm19.exe 真实写出的字节，必须逐字节相等：
 *   1.2        = 81 9A 99 99 99 19   （AF，原版默认 Topic A-Factor）
 *   3.92       = 82 14 AE 47 E1 7A   （AF，原版默认 Item A-Factor）
 *   4.5        = 83 00 00 00 00 10   （ordinal）
 *   12345.6789 = 8E 90 31 B7 E6 40   （ordinal）
 */
class Real48Test {

    private fun b(vararg v: Int) = ByteArray(v.size) { v[it].toByte() }

    private fun hexOf(a: ByteArray) = Real48.hex(a)

    @Test
    fun afAnchor1_2() {
        val want = b(0x81, 0x9A, 0x99, 0x99, 0x99, 0x19)
        assertContentEquals(want, Real48.encodeAF(1.2), "encodeAF(1.2) -> ${hexOf(Real48.encodeAF(1.2))}")
        assertTrue(abs(Real48.decodeAF(want) - 1.2) < 1e-12, "decodeAF -> ${Real48.decodeAF(want)}")
    }

    @Test
    fun afAnchor3_92() {
        val want = b(0x82, 0x14, 0xAE, 0x47, 0xE1, 0x7A)
        assertContentEquals(want, Real48.encodeAF(3.92), "encodeAF(3.92) -> ${hexOf(Real48.encodeAF(3.92))}")
        // 39 位尾数只有 ~1.8e-12 的分辨率；解码回来允许 1 LSB 级的舍入
        assertTrue(abs(Real48.decodeAF(want) - 3.92) < 1e-10, "decodeAF -> ${Real48.decodeAF(want)}")
    }

    @Test
    fun ordinalAnchor4_5() {
        val want = b(0x83, 0x00, 0x00, 0x00, 0x00, 0x10)
        assertContentEquals(
            want, Real48.encodeOrdinal(4.5),
            "encodeOrdinal(4.5) -> ${hexOf(Real48.encodeOrdinal(4.5))}"
        )
        assertEquals(4.5, Real48.decodeOrdinal(want), 1e-12)
    }

    @Test
    fun ordinalAnchor12345_6789() {
        val want = b(0x8E, 0x90, 0x31, 0xB7, 0xE6, 0x40)
        assertContentEquals(
            want, Real48.encodeOrdinal(12345.6789),
            "encodeOrdinal(12345.6789) -> ${hexOf(Real48.encodeOrdinal(12345.6789))}"
        )
        val got = Real48.decodeOrdinal(want)
        assertTrue(abs(got - 12345.6789) < 12345.6789 * 1e-12, "decodeOrdinal -> $got")
    }

    /** 解码 -> 重编码必须还原同样的字节（证明两个方向用的是同一个约定）。 */
    @Test
    fun reEncodeIsStable() {
        val samples = listOf(
            b(0x81, 0x9A, 0x99, 0x99, 0x99, 0x19), // 1.2
            b(0x82, 0x14, 0xAE, 0x47, 0xE1, 0x7A), // 3.92
            b(0x81, 0xF2, 0xD2, 0x4D, 0x62, 0x18), // 1.1905（EXTEST slot2 实测 AF）
            b(0x83, 0x00, 0x00, 0x00, 0x00, 0x00), // 4
            b(0x8E, 0x00, 0x00, 0x00, 0xE4, 0x40) // 12345
        )
        for (raw in samples) {
            val again = Real48.encodeAF(Real48.decodeAF(raw))
            assertContentEquals(raw, again, "AF re-encode ${hexOf(raw)} -> ${hexOf(again)}")
        }
        val ords = listOf(
            b(0x81, 0x00, 0x00, 0x00, 0x00, 0x00), // 1
            b(0x82, 0x00, 0x00, 0x00, 0x00, 0x40), // 3
            b(0x84, 0x00, 0x00, 0x00, 0x00, 0x20), // 8 + 2^5/2^39*8 ~ 8.000000000466
            b(0x8E, 0x90, 0x31, 0xB7, 0xE6, 0x40) // 12345.6789
        )
        for (raw in ords) {
            val again = Real48.encodeOrdinal(Real48.decodeOrdinal(raw))
            assertContentEquals(raw, again, "ordinal re-encode ${hexOf(raw)} -> ${hexOf(again)}")
        }
    }

    /** 全 0 六字节 = 0.0（字段从未初始化） */
    @Test
    fun allZeroIsZero() {
        val zero = ByteArray(6)
        assertEquals(0.0, Real48.decodeAF(zero))
        assertEquals(0.0, Real48.decodeOrdinal(zero))
        assertContentEquals(zero, Real48.encodeAF(0.0))
        assertContentEquals(zero, Real48.encodeOrdinal(0.0))
    }

    /** 负 AF 要能编码：符号位在 +5 的 bit7 */
    @Test
    fun negativeAFUsesSignBit() {
        val neg = Real48.encodeAF(-2.0)
        assertEquals(0x82, neg[0].toInt() and 0xFF)
        assertEquals(0x80, neg[5].toInt() and 0x80)
        assertEquals(-2.0, Real48.decodeAF(neg), 1e-12)
    }

    /** 负 ordinal 必须被拒绝（原版也拒绝负序号） */
    @Test
    fun negativeOrdinalRejected() {
        assertFailsWith<IllegalArgumentException> { Real48.encodeOrdinal(-1.0) }
    }

    /** 往返精度：39 位尾数，量程内相对误差应 < 1e-11 */
    @Test
    fun roundTripPrecision() {
        var v = 1.0
        while (v <= 6.0) {
            val back = Real48.decodeAF(Real48.encodeAF(v))
            assertTrue(abs(back - v) / v < 1e-11, "AF roundtrip $v -> $back")
            v += 0.000137
        }
        var o = 0.0
        while (o <= 200000.0) {
            val back = Real48.decodeOrdinal(Real48.encodeOrdinal(o))
            if (o == 0.0) {
                assertEquals(0.0, back)
            } else {
                assertTrue(abs(back - o) / o < 1e-11, "ordinal roundtrip $o -> $back")
            }
            o += 1.0
        }
    }

    /** 用元素记录里的真实字节读：EXTEST 的 slot2 AF = 81 F2 D2 4D 62 18 = 1.1905 */
    @Test
    fun extestAfBytes() {
        val raw = byteArrayOf(
            0x81.toByte(), 0xF2.toByte(), 0xD2.toByte(), 0x4D, 0x62, 0x18
        )
        assertEquals(1.1905, Real48.decodeAF(raw), 1e-12)
    }
}

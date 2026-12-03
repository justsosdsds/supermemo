package com.supermemo.reader

import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ComponentGeometry
import com.supermemo.data.TestFx
import com.supermemo.engine.CollectionStore
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  N 模块单测 ③：阅读点（ReadPoint）字节级读写
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 字段（参数块 +23..+38，参数块 = 组头 11 字节之后；见 READING_POSITION_RE.md）：
 *   +23 u8 Scaled / +24 i32 Start / +28 u16 Length / +30 u8 Component / +35 i32 ScrollTop
 *
 * 断言分两层：
 *   · 纯字节层（[ReadPointCodec]）：写入只动这 16 个字节里的确定位置，其它字节一个不动；
 *   · 集合层（`TxScope2.putReadPoint` 两阶段提交）：写盘后重读 == 写入值（字节级）。
 */
class NReaderReadPointTest {

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("N_READER_RP")
    }

    // ── 1. 纯字节编解码 ────────────────────────────────────────────────

    @Test
    fun writeIntoChangesOnlyTheReadPointBytes() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.extest
        val compon = File(root, "info${File.separator}compon.dat").readBytes()
        val pos = ReadPointCodec.componPosOf(root, 2)
        assertTrue(pos > 0, "元素 2 应有组件组")

        val rp = ReadPoint(start = 123, length = 7, component = 1, scrollTop = 456)
        val out = ReadPointCodec.writeInto(compon, pos, rp)
        assertNotNull(out)
        assertEquals(compon.size, out.size, "参数块原地覆盖，组长度不变")

        val base = pos + ReadPointCodec.RESERVED_OFFSET
        val allowed = IntRange(base + Compon.RP_SCALED, base + Compon.RP_SCROLL + 3)
        for (i in compon.indices) {
            if (i in allowed) continue
            assertEquals(compon[i], out[i], "参数块之外的字节 $i 不该变")
        }
        // 明确断言字段编码
        assertEquals(1, ByteIO.u8(out, base + Compon.RP_SCALED))
        assertEquals(123, ByteIO.i32(out, base + Compon.RP_START))
        assertEquals(7, ByteIO.u16(out, base + Compon.RP_LENGTH))
        assertEquals(1, ByteIO.u8(out, base + Compon.RP_COMPONENT))
        assertEquals(456, ByteIO.i32(out, base + Compon.RP_SCROLL))

        val back = ReadPointCodec.read(out, pos)
        assertNotNull(back)
        assertEquals(rp.start, back.start)
        assertEquals(rp.length, back.length)
        assertEquals(rp.component, back.component)
        assertEquals(rp.scrollTop, back.scrollTop)
        assertEquals(1, back.scaled)
    }

    @Test
    fun writeIntoClampsFieldWidths() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.extest
        val compon = File(root, "info${File.separator}compon.dat").readBytes()
        val pos = ReadPointCodec.componPosOf(root, 2)
        val out = ReadPointCodec.writeInto(
            compon, pos,
            ReadPoint(start = 65_000, length = 70_000, component = 300, scrollTop = -1)
        )
        assertNotNull(out)
        val back = ReadPointCodec.read(out, pos)
        assertNotNull(back)
        assertEquals(65_000, back.start)
        assertEquals(0xFFFF, back.length, "Length 是 u16，夹到 65535")
        assertEquals(0xFF, back.component, "Component 是 u8，夹到 255")
        assertEquals(-1, back.scrollTop)
    }

    @Test
    fun shortReservedBlockIsRejected() {
        // 参数块只有 20 字节 → 装不下 +35 的 ScrollTop，必须拒绝（返回 null，不写坏数据）
        val block = ComponCodec.buildBlock(
            slotNo = 5,
            geometries = listOf(Compon.GEO_SINGLE),
            registryIds = listOf(0),
            reserved = ByteArray(20)
        )
        val buf = block.copyOf()
        assertNotNull(ComponCodec.parseGroup(buf, 0))
        assertNull(ReadPointCodec.writeInto(buf, 0, ReadPoint(start = 1, component = 1)))
        assertNull(ReadPointCodec.read(buf, 0))
    }

    @Test
    fun emptyReservedBlockHasNoReadPoint() {
        val block = ComponCodec.buildBlock(
            slotNo = 6,
            geometries = listOf(Compon.GEO_SINGLE),
            registryIds = listOf(0),
            reserved = ByteArray(0)
        )
        assertNull(ReadPointCodec.read(block, 0))
    }

    @Test
    fun standardReservedBlockIsAllZeroWithScaledOne() {
        // 干净集合（EXTEST_base 口径）：Start/Length/Component/ScrollTop 全 0，Scaled=1
        val reserved = Compon.standardReserved()
        assertEquals(Compon.RESERVED_SIZE, reserved.size)
        val block = ComponCodec.buildBlock(
            slotNo = 2,
            geometries = listOf(Compon.GEO_SINGLE),
            registryIds = listOf(7),
            reserved = reserved
        )
        val rp = ReadPointCodec.read(block, 0)
        assertNotNull(rp)
        assertFalse(rp.isSet, "标准参数块 = 没有阅读点")
        assertEquals(1, rp.scaled)
        assertEquals(0, rp.start)
        assertEquals(0, rp.component)
    }

    // ── 2. 集合层：putReadPoint → 重读（字节级） ────────────────────────

    @Test
    fun putReadPointThenReopenMatchesBytes() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)

        val pos = ReadPointCodec.componPosOf(root, 2)
        assertTrue(pos > 0)
        val beforeBytes = File(root, "info${File.separator}compon.dat").readBytes()

        val rp = ReadPoint(start = 12, length = 3, component = 1, scrollTop = 77)
        store.transaction { putReadPoint(2, rp.start, rp.length, rp.component, rp.scrollTop) }

        val afterBytes = File(root, "info${File.separator}compon.dat").readBytes()
        assertEquals(beforeBytes.size, afterBytes.size, "写阅读点不该改变 compon.dat 长度")

        // 1) 纯字节断言
        val base = pos + ReadPointCodec.RESERVED_OFFSET
        assertEquals(1, ByteIO.u8(afterBytes, base + Compon.RP_SCALED))
        assertEquals(12, ByteIO.i32(afterBytes, base + Compon.RP_START))
        assertEquals(3, ByteIO.u16(afterBytes, base + Compon.RP_LENGTH))
        assertEquals(1, ByteIO.u8(afterBytes, base + Compon.RP_COMPONENT))
        assertEquals(77, ByteIO.i32(afterBytes, base + Compon.RP_SCROLL))
        // 2) 只动了阅读点所在的那一小段
        val allowed = IntRange(base + Compon.RP_SCALED, base + Compon.RP_SCROLL + 3)
        for (i in beforeBytes.indices) {
            if (i in allowed) continue
            assertEquals(beforeBytes[i], afterBytes[i], "compon.dat 字节 $i 不该被 putReadPoint 改动")
        }

        // 3) 重开集合再读 == 写入值
        val reopened = CollectionStore.open(root.path)
        assertNotNull(reopened)
        val fromDisk = ReadPointCodec.readFromDisk(root, 2)
        assertNotNull(fromDisk)
        assertEquals(normalize(rp), normalize(fromDisk))
        assertTrue(fromDisk.isSet)
        assertTrue(fromDisk.isSelection, "length=3 > 1 应判定为选区")
        assertTrue(TestFx.leftovers(root).isEmpty(), "不该留下 .tmp/.bak")
    }

    @Test
    fun clearReadPointZeroesTheFieldsAndKeepsScaled() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)
        store.transaction { putReadPoint(2, 40, 5, 1, 300) }
        var rp = ReadPointCodec.readFromDisk(root, 2)
        assertNotNull(rp)
        assertTrue(rp.isSet)

        val ok = clearReadPoint(store, 2)
        assertTrue(ok)
        rp = ReadPointCodec.readFromDisk(root, 2)
        assertNotNull(rp)
        assertEquals(0, rp.start)
        assertEquals(0, rp.length)
        assertEquals(0, rp.component)
        assertEquals(0, rp.scrollTop)
        assertEquals(1, rp.scaled, "Scaled 保持 1（原版 EdReadPointClear 的行为）")
        assertFalse(rp.isSet)
    }

    @Test
    fun saveReadPointHelperReportsFailureWithoutComponentGroup() {
        val root = probe()
        val store = CollectionStore.open(root.path)
        assertNotNull(store)
        // 空槽位（EXTEST 的自由槽位 12/13）没有组件组 → 必须返回 false，而不是写坏 compon.dat
        val before = File(root, "info${File.separator}compon.dat").readBytes()
        val ok = saveReadPoint(store, 12, ReadPoint(start = 5, component = 1))
        assertFalse(ok, "没有组件组的元素不能写阅读点")
        val after = File(root, "info${File.separator}compon.dat").readBytes()
        assertTrue(before.contentEquals(after), "失败时 compon.dat 一个字节都不该变")
    }

    @Test
    fun readFromDiskOnElementWithoutComponentGroupIsNull() {
        assumeTrue("EXTEST not found", TestFx.available())
        assertEquals(-1, ReadPointCodec.componPosOf(TestFx.extest, 12))
        assertNull(ReadPointCodec.readFromDisk(TestFx.extest, 12))
        assertNull(ReadPointCodec.readFromDisk(File("C:\\definitely_missing_collection"), 1))
    }

    private fun normalize(rp: ReadPoint): ReadPoint = rp.copy(scaled = 1)
}

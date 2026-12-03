package com.supermemo.data

import com.supermemo.engine.RegistrySnapshot
import org.junit.Assume.assumeTrue
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 文本注册表（registry/Text.*）与组件（info/compon.dat）的读取实测。
 *
 * EXTEST 的已知形态：
 *   Text.mem = 480 字节 = 16 个成员；Text.ptr = 16 个 int32
 *   .ptr 顺序（按成员文本排序键）= [9,16,13,2,6,10,15,12,7,11,4,3,1,5,8,14]
 *   compon.dat = 3861 字节 = 35 个组件组，首尾相接铺满
 */
class RegistryComponTest {

    private fun skipIfMissing() = assumeTrue("EXTEST not found", TestFx.available())

    @Test
    fun textRegistryMembersAndPtrOrder() {
        skipIfMissing()
        val reg = RegistrySnapshot.load(TestFx.extest, "Text")
        assertEquals(16, reg.memory.size / Reg.MEM_REC)
        assertEquals(
            listOf(9, 16, 13, 2, 6, 10, 15, 12, 7, 11, 4, 3, 1, 5, 8, 14),
            reg.ptrIds(),
            "Text.ptr must reproduce the original member order"
        )
        assertEquals("EXTEST", reg.memberText(1))
        assertEquals("EXTEST", reg.memberTitle(1))
        assertEquals("BBB second paragraph", reg.memberText(3))
        assertEquals(
            "AAA first paragraph BBB second paragraph CCC third paragraph",
            reg.memberTitle(4)
        )
        // member 9 是带 CRLF 的正文
        assertTrue(reg.memberText(9).contains("\r\n"), "member 9 keeps its CRLF")
    }

    @Test
    fun componentGroupsTileTheFile() {
        skipIfMissing()
        val compon = TestFx.readRel(TestFx.extest, "info/compon.dat")
        assertEquals(3861, compon.size)
        val groups = ComponCodec.scanGroups(compon)
        assertEquals(35, groups.size, "35 component groups")
        assertEquals(compon.size, groups.sumOf { it.span }, "groups tile the whole file")
        assertTrue(groups.all { it.layout != "truncated" }, "no truncated group")
        assertTrue(groups.all { it.layout != "inconsistent" }, "no inconsistent group")
        // 槽位 2 的组（首组带 slot = 2）有 2 个 HTML 组件
        val g = groups.first { it.slot == 2 && it.count == 2 }
        assertEquals(2, g.components.size)
        assertTrue(g.components.all { it.isHtml })
        assertEquals(43, g.skip)
    }

    @Test
    fun firstHtmlRegistryIdPerSlot() {
        skipIfMissing()
        val compon = TestFx.readRel(TestFx.extest, "info/compon.dat")
        // (componPos, 期望的 registryId)
        val cases = listOf(
            2493 to 9, // slot 2
            2578 to 3, // slot 3
            2748 to 2, // slot 4
            2864 to 9, // slot 5
            2949 to 6, // slot 6
            3034 to 16, // slot 7
            3204 to 2, // slot 8
            3320 to 3, // slot 9
            3405 to 14, // slot 10
            3575 to 13 // slot 11
        )
        for ((pos, rid) in cases) {
            assertEquals(rid, ComponCodec.firstHtmlRegistryId(compon, pos), "componPos $pos")
        }
        assertEquals(0, ComponCodec.firstHtmlRegistryId(compon, -1), "no component -> 0")
    }

    @Test
    fun addTextLinkedMaintainsAllFourFiles() {
        val reg = RegistryBuffers.empty()
        val id1 = reg.addTextLinked("b second".toByteArray(), refSlot = 4)
        val id2 = reg.addTextLinked("a first".toByteArray(), refSlot = 5)

        assertEquals(2, reg.memberCount)
        assertEquals(2, reg.lstNodes)
        // ptr 按排序键升序：a first(2) 在 b second(1) 前
        assertEquals(listOf(id2, id1), reg.ptrIds())
        assertEquals("a first", reg.memberText(id2))
        assertEquals("b second", reg.memberText(id1))
        assertTrue(reg.verifyChains().isEmpty(), "chains must match useCount: ${reg.verifyChains()}")

        // mem 的关键字段
        val m = reg.memRecord(id1)!!
        assertEquals(1, m.useCount)
        assertEquals(Reg.LINK_INLINE, m.linkType)
        assertEquals(1, m.rtxOffset)
        assertEquals("b second".length + Reg.RTX_TRAIL, m.rtxLength)
        assertEquals(1, m.lstRelated)
        assertEquals(listOf(4), reg.chainSlots(m.lstRelated))

        // rtx 记录尾巴：<text> 00 <i32 成员号> 01
        val rtx = reg.rtx
        val textLen = "b second".length
        assertEquals(0, rtx[textLen].toInt())
        assertEquals(id1, ByteIO.i32(rtx, textLen + 1))
        assertEquals(1, rtx[textLen + 5].toInt())
    }

    /** ptr 排序键：挖空标记 [...] 替换成 0xFF 后，挖空文本排在原文之后。 */
    @Test
    fun ptrSortKeyPutsClozeMarkerAfterPlainText() {
        val plain = RegCodec.ptrSortKey("AAA second".toByteArray())
        val cloze = RegCodec.ptrSortKey("AAA [...]".toByteArray())
        assertTrue(ByteIO.compare(plain, cloze) < 0, "\"AAA second\" sorts before \"AAA [...]\"")

        val reg = RegistryBuffers.empty()
        val clozeId = reg.addTextLinked("AAA [...]".toByteArray(), 3)
        val plainId = reg.addTextLinked("AAA second".toByteArray(), 3)
        assertEquals(listOf(plainId, clozeId), reg.ptrIds())
    }

    @Test
    fun tombstoneClearsMemberAndDropsPtr() {
        val reg = RegistryBuffers.empty()
        val id = reg.addTextLinked("dead text".toByteArray(), 7)
        reg.tombstone(id, slotValue = 0)

        val m = reg.memRecord(id)
        assertNotNull(m)
        assertEquals(0, m.useCount)
        assertEquals(0, m.linkType)
        assertEquals(0, m.rtxOffset)
        assertEquals(0, m.lstRelated)
        // rtxLength 保留（原版删除时不清零）
        assertTrue(m.rtxLength > 0)
        assertTrue(reg.ptrIds().isEmpty(), "ptr must drop the tombstoned member")
        assertTrue(!reg.isLive(id))
    }

    /** Link / Reference 族：活记录的 linkType 就是 0，判活必须看 rtxOffset。 */
    @Test
    fun linkFamilyLivenessUsesRtxOffset() {
        val reg = RegistryBuffers.empty()
        val id = reg.addTextLinked("element title".toByteArray(), 8, linkType = 0)
        assertTrue(reg.isLive(id, useRtxOffset = true), "live Link member has linkType 0 + offset > 0")
        assertTrue(!reg.isLive(id, useRtxOffset = false), "linkType 0 looks dead to the Text rule")
        reg.tombstone(id, slotValue = 0)
        assertTrue(!reg.isLive(id, useRtxOffset = true), "tombstoned -> offset 0")
    }

    @Test
    fun buildBlockRoundTrips() {
        val reserved = Compon.standardReserved()
        assertEquals(43, reserved.size)
        assertEquals(0x01, reserved[Compon.RP_SCALED].toInt())

        val block = ComponCodec.buildBlock(
            slotNo = 12,
            geometries = listOf(Compon.GEO_SINGLE),
            registryIds = listOf(77),
            reserved = reserved
        )
        // length = 11 + 43 + 31 - 4 = 81；整组占 4 + length = 85 字节
        assertEquals(85, block.size)
        assertEquals(81, ByteIO.u16(block, 2))

        val (data, pos) = ComponCodec.appendBlock(ByteArray(10), block)
        assertEquals(10, pos)
        assertEquals(95, data.size)
        val g = ComponCodec.parseGroup(data, pos)
        assertNotNull(g)
        assertEquals(12, g.slot)
        assertEquals(1, g.count)
        assertEquals("agree", g.layout)
        assertEquals(77, g.firstHtmlRegistryId)
        assertEquals(43, g.skip)
    }
}

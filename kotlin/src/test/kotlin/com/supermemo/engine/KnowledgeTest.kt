package com.supermemo.engine

import com.supermemo.core.ReferenceItem
import com.supermemo.data.ByteIO
import com.supermemo.data.EI
import com.supermemo.data.RegCodec
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════
 *  F 模块（知识组织）单测 —— Reference / Link / Concept + 事务回滚
 * ═══════════════════════════════════════════════════════════════
 *
 * 全部在 `C:\sm19probe\kt_runs\KT_KNOWLEDGE_<pid>_<seq>_<nano>` 的 EXTEST
 * **唯一名副本**上做；原版集合 `C:\supermemo\systems\` 只读。
 *
 * 覆盖任务书 5 项：
 *   1. 读 EXTEST 的 references（有原版数据就比对条数）
 *   2. 新建 reference → 重读验证 7 个字段
 *   3. 建元素链接 → Link.mem/rtx/ptr 字节 + 元素 `+73`
 *   4. 设置元素概念 → 元素 `+65/+69` + Concept.lst 链
 *   5. 事务回滚：抛异常后集合哈希不变
 */
class KnowledgeTest {

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("KNOWLEDGE")
    }

    private fun open(root: File): KnowledgeStore {
        val s = KnowledgeStore.open(root.path)
        assertNotNull(s, "KnowledgeStore.open(${root.path})")
        return s
    }

    private fun i32(bytes: ByteArray, off: Int): Int = ByteIO.i32(bytes, off)

    // ══════════════════════════════════════════════════════════════════
    //  1. 读：EXTEST（无引用）+ 原版有数据的历史集合（只读比对）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun readsReferencesFromExtestAndFromKnownOriginalProbes() {
        val root = probe()
        val store = open(root)

        // EXTEST 本身没有任何引用（Reference.* 全是 0 字节）
        assertTrue(TestFx.readRel(root, "registry/Reference.mem").isEmpty())
        assertTrue(store.references(1).isEmpty(), "EXTEST root has no reference")
        for (slot in store.collection.allSlots()) {
            assertTrue(store.references(slot).isEmpty(), "EXTEST slot $slot unexpectedly has a reference")
        }

        // 原版实测过的历史探针（只读打开，不写）：有数据就逐条比对
        val r3c = File("C:\\sm19probe\\R3C_REF1")
        if (File(r3c, "info${File.separator}ElementInfo.dat").isFile) {
            val s = KnowledgeStore.open(r3c.path)
            assertNotNull(s, "open R3C_REF1")
            val refs7 = s.references(7)
            assertEquals(1, refs7.size, "R3C_REF1 slot 7 has exactly 1 reference")
            assertEquals(1, refs7[0].index)
            assertTrue(refs7[0].title.contains("Title:"), "title = original memo text: ${refs7[0].title}")
            assertTrue(s.references(14).isEmpty(), "R3C_REF1 slot 14's reference was deleted (+44=0)")
        }

        val r10 = File("C:\\sm19probe\\R10_REFADD")
        if (File(r10, "info${File.separator}ElementInfo.dat").isFile) {
            val s = KnowledgeStore.open(r10.path)
            assertNotNull(s, "open R10_REFADD")
            val refs = s.references(2)
            assertEquals(1, refs.size)
            assertEquals("Title:R10Ref", refs[0].title)
        }
    }

    @Test
    fun readsExistingElementLinksFromOriginalProbe() {
        val link4 = File("C:\\sm19probe\\LINK4")
        if (!File(link4, "info${File.separator}ElementInfo.dat").isFile) return
        val s = KnowledgeStore.open(link4.path)
        assertNotNull(s, "open LINK4")
        val links7 = s.linksOf(7)
        assertEquals(1, links7.size, "LINK4 slot 7 links to slot 8")
        assertEquals(8, links7[0].toSlot)
        assertEquals(s.collection.info(7)?.linkNo ?: -1, s.collection.info(8)?.linkNo ?: -2, "both elements point at the same Link member")
    }

    // ══════════════════════════════════════════════════════════════════
    //  2. 新建引用 → 重读验证 7 个字段（+ update/delete）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun createsUpdatesAndDeletesAReference() {
        val root = probe()
        val store = open(root)
        val slot = 2
        val beforeRaw = TestFx.readRel(root, "info/ElementInfo.dat")

        val ref = ReferenceItem(
            index = 0,
            title = "KT Source Title",
            author = "KT Author",
            date = "2026-12-03",
            source = "KT Source",
            email = "kt@example.com",
            link = "https://example.com/kt",
            comment = "KT comment"
        )
        val index = store.addReference(slot, ref)
        assertTrue(index > 0, "addReference returns the new 1-based ReferenceNo")

        // 元素 +44 / 标题（原版怪癖：引用标题就是元素标题）
        val e = store.collection.info(slot)
        assertNotNull(e)
        assertEquals(index, e.referenceNo, "element +44 = ReferenceNo")
        assertEquals("KT Source Title", store.collection.title(slot), "reference title becomes element title")

        // 重读 7 个字段
        val reread = store.references(slot)
        assertEquals(1, reread.size)
        val r = reread[0]
        assertEquals(index, r.index)
        assertEquals(ref.title, r.title)
        assertEquals(ref.author, r.author)
        assertEquals(ref.date, r.date)
        assertEquals(ref.source, r.source)
        assertEquals(ref.email, r.email)
        assertEquals(ref.link, r.link)
        assertEquals(ref.comment, r.comment)

        // reference.dat：32 字节/条，7 个 Text id 全部非 0 且内容正确
        val dat = TestFx.readRel(root, "registry/reference.dat")
        assertEquals(index * RefFormat.RECORD_SIZE, dat.size)
        assertEquals(0, i32(dat, RefFormat.offsetOf(index) + RefFormat.OFF_FLAG), "+0 恒 0")
        val ids = RefFormat.idsAt(dat, index)
        assertTrue(ids.all { it > 0 }, "all 7 Text ids are set: ${ids.toList()}")
        val text = store.collection.textRegistry()
        assertEquals(ref.title, text.memberText(ids[0]))
        assertEquals(ref.author, text.memberText(ids[1]))
        assertEquals(ref.comment, text.memberText(ids[6]))

        // Reference 注册表：活记录 linkType=0、use=1、ptr 有成员、链上挂 slot
        val snap = RegistrySnapshot.load(root, RefFormat.FAMILY)
        assertTrue(snap.isLive(index, useRtxOffset = true))
        val mem = assertNotNull(RegCodec.memRecord(snap.memory, index))
        assertEquals(0, mem.linkType, "Reference 族活记录 linkType = 0")
        assertEquals(1, mem.useCount)
        assertEquals(1, mem.rtxOffset)
        assertEquals(listOf(index), RegCodec.ptrIds(snap.ptr))
        assertEquals(listOf(slot), RegCodec.chainSlots(snap.lst, mem.lstRelated))
        assertTrue(snap.memberText(index).startsWith("Title: KT Source Title"), snap.memberText(index))

        // 标题文本进 Text 注册表两次（原版 use=2，链 [slot, slot]）
        val titleMember = assertNotNull(RegCodec.memRecord(text.memory, ids[0]))
        assertEquals(2, titleMember.useCount, "reference title is registered twice (title + reference data)")
        assertEquals(listOf(slot, slot), text.chainSlots(titleMember.lstRelated))

        // 更新：只改 reference.dat 的 8 个 int32，不新增 Reference 成员
        val updated = ref.copy(title = "KT Title 2", author = "KT Author 2")
        assertTrue(store.updateReference(slot, index, updated))
        val r2 = store.references(slot)[0]
        assertEquals("KT Title 2", r2.title)
        assertEquals("KT Author 2", r2.author)
        assertEquals("KT Source", r2.source)
        assertEquals("KT Title 2", store.collection.title(slot))
        val snapAfterUpdate = RegistrySnapshot.load(root, RefFormat.FAMILY)
        assertEquals(1, snapAfterUpdate.memory.size / 30, "update must not append a new Reference member")
        val dat2 = TestFx.readRel(root, "registry/reference.dat")
        assertEquals(index * 32, dat2.size, "update must not append a reference.dat row")

        // 删除：+44=0、dat 行清零、成员墓碑化、元素标题保留
        assertTrue(store.removeReference(slot, index))
        assertEquals(0, store.collection.info(slot)?.referenceNo)
        assertTrue(store.references(slot).isEmpty())
        assertEquals("KT Title 2", store.collection.title(slot), "removeReference keeps the element title")
        val dat3 = TestFx.readRel(root, "registry/reference.dat")
        assertTrue(RefFormat.isBlankRecord(dat3, index), "reference.dat row is zeroed, not removed")
        assertEquals(index * 32, dat3.size, "row count preserved")
        assertFalse(RegistrySnapshot.load(root, RefFormat.FAMILY).isLive(index, useRtxOffset = true))

        // 只读断言：原文件确实被改过（说明真的写盘了）
        assertFalse(beforeRaw.contentEquals(TestFx.readRel(root, "info/ElementInfo.dat")))
    }

    // ══════════════════════════════════════════════════════════════════
    //  3. 建元素链接 → 三文件字节 + 元素 +73
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun createsAnElementLinkAndWritesLinkRegistryAndPlus73() {
        val root = probe()
        val store = open(root)
        val from = 2
        val to = 3
        val beforeRaw = TestFx.readRel(root, "info/ElementInfo.dat")
        assertEquals(0, i32(beforeRaw, (from - 1) * EI.SIZE + EI.LINK_NO))
        assertEquals(0, i32(beforeRaw, (to - 1) * EI.SIZE + EI.LINK_NO))

        assertTrue(store.addLink(from, to, "KT link"))
        val e1 = store.collection.info(from)
        val e2 = store.collection.info(to)
        assertNotNull(e1)
        assertNotNull(e2)
        assertTrue(e1.linkNo > 0, "+73 set on from")
        assertEquals(e1.linkNo, e2.linkNo, "both ends point at the same Link member")

        // 元素记录里 +73 真的变了（其余 117 字节不动）
        val afterRaw = TestFx.readRel(root, "info/ElementInfo.dat")
        val fromRec = afterRaw.copyOfRange((from - 1) * EI.SIZE, from * EI.SIZE)
        val beforeRec = beforeRaw.copyOfRange((from - 1) * EI.SIZE, from * EI.SIZE)
        assertEquals(e1.linkNo, ByteIO.i32(fromRec, EI.LINK_NO))
        for (i in 0 until EI.SIZE) {
            if (i == EI.LINK_NO) continue
            assertEquals(beforeRec[i], fromRec[i], "element $from byte +$i must not change")
        }

        // Link.mem：30B / use=2 / linkType=0 / owner=from
        val memBytes = TestFx.readRel(root, "registry/Link.mem")
        assertEquals(30, memBytes.size)
        val member = assertNotNull(RegCodec.memRecord(memBytes, e1.linkNo))
        assertEquals(2, member.useCount, "link group has 2 elements")
        assertEquals(0, member.linkType, "Link 族活记录 linkType = 0")
        assertEquals(1, member.rtxOffset)
        assertEquals(from, member.unknown, "+26 ownerElement = creator slot")
        assertEquals(2, member.lstRelated, "chain head is the newly prepended node (to)")

        // Link.rtx：<title> 00 <i32 memberId> 01
        val rtx = TestFx.readRel(root, "registry/Link.rtx")
        val titleBytes = store.collection.title(from).toByteArray(Charsets.UTF_8)
        assertEquals(titleBytes.size + 6, rtx.size)
        assertEquals(titleBytes.size + 6, member.rtxLength)
        assertTrue(rtx.copyOfRange(0, titleBytes.size).contentEquals(titleBytes))
        assertEquals(0, rtx[titleBytes.size].toInt())
        assertEquals(e1.linkNo, ByteIO.i32(rtx, titleBytes.size + 1))
        assertEquals(1, rtx[titleBytes.size + 5].toInt())

        // Link.lst：两个节点，链头是后加的 to
        val lst = TestFx.readRel(root, "registry/Link.lst")
        assertEquals(16, lst.size)
        assertEquals(listOf(to, from), RegCodec.chainSlots(lst, member.lstRelated))

        // Link.ptr：成员号按文本排序
        val ptr = TestFx.readRel(root, "registry/Link.ptr")
        assertEquals(listOf(e1.linkNo), RegCodec.ptrIds(ptr))

        // API 读回
        val back = store.linksOf(from)
        assertEquals(1, back.size)
        assertEquals(to, back[0].toSlot)
        assertEquals(store.collection.title(from), back[0].label)

        // 解除：目标 +73=0，组仍保留 from
        assertTrue(store.removeLink(from, to))
        assertEquals(0, store.collection.info(to)?.linkNo)
        assertEquals(e1.linkNo, store.collection.info(from)?.linkNo)
        val lst2 = TestFx.readRel(root, "registry/Link.lst")
        val mem2 = assertNotNull(RegCodec.memRecord(TestFx.readRel(root, "registry/Link.mem"), e1.linkNo))
        assertEquals(1, mem2.useCount)
        assertEquals(listOf(from), RegCodec.chainSlots(lst2, mem2.lstRelated))
    }

    // ══════════════════════════════════════════════════════════════════
    //  4. 设置元素概念 → 元素 +65/+69 + Concept.lst 链
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun setsAndClearsElementConcept() {
        val root = probe()
        val store = open(root)
        val slot = 4
        val conceptSlot = 1
        val conceptDatBefore = TestFx.readRel(root, "registry/concept.dat")
        val before = store.collection.info(slot)
        assertNotNull(before)
        assertEquals(0, before.conceptId)
        assertEquals(0, before.conceptNo)

        assertTrue(store.setConcept(slot, conceptSlot))
        val after = store.collection.info(slot)
        assertNotNull(after)
        assertEquals(4, after.elementType, "SetConceptNo 同时把 +0 改成 4 (Concept)")
        assertEquals(conceptSlot, after.conceptId, "+65 conceptId = 概念元素槽位")
        val member = after.conceptNo
        assertEquals(1, member, "root concept member = 1")
        assertEquals(conceptSlot, store.conceptOf(slot))

        // Concept 注册表：member 1 链上多了 slot
        val snap = RegistrySnapshot.load(root, ConceptFormat.FAMILY)
        assertTrue(snap.isLive(member, useRtxOffset = true))
        val mem = assertNotNull(RegCodec.memRecord(snap.memory, member))
        assertEquals(0, mem.linkType, "Concept 族活记录 linkType = 0")
        assertEquals(2, mem.useCount)
        assertEquals(listOf(slot, conceptSlot), RegCodec.chainSlots(snap.lst, mem.lstRelated))
        assertEquals(conceptSlot, mem.unknown, "+26 owner = root element")
        assertTrue(store.elementsOfConcept(conceptSlot).contains(slot))

        // concept.dat 只读：65 字节统计块一个字节都不动
        assertTrue(conceptDatBefore.contentEquals(TestFx.readRel(root, "registry/concept.dat")))
        assertEquals(1, store.conceptStats().size)

        // 默认概念：collection.ini [Concepts] Current Concept=1 -> 元素槽位 1
        assertEquals(conceptSlot, store.defaultConcept())
        assertTrue(store.setDefaultConcept(conceptSlot))
        assertEquals(
            conceptSlot,
            CollectionIniFormat.readInt(
                TestFx.readRel(root, "collection.ini"),
                CollectionIniFormat.CONCEPT_SECTION,
                CollectionIniFormat.DEFAULT_CONCEPT_KEY,
                0
            )
        )

        // 解除
        assertTrue(store.setConcept(slot, 0))
        val cleared = store.collection.info(slot)
        assertNotNull(cleared)
        assertEquals(0, cleared.elementType, "解除后 +0 回到 0 (Topic)")
        assertEquals(0, cleared.conceptId)
        assertEquals(0, cleared.conceptNo)
        val snap2 = RegistrySnapshot.load(root, ConceptFormat.FAMILY)
        val mem2 = assertNotNull(RegCodec.memRecord(snap2.memory, member))
        assertEquals(1, mem2.useCount)
        assertEquals(listOf(conceptSlot), RegCodec.chainSlots(snap2.lst, mem2.lstRelated))
        assertFalse(store.elementsOfConcept(conceptSlot).contains(slot))
    }

    // ══════════════════════════════════════════════════════════════════
    //  5. 事务回滚：任何异常都不能在磁盘上留下半个事务
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun transactionRollsBackEverythingWhenBlockThrows() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        val ex = assertFailsWith<IllegalStateException> {
            store.transaction {
                // 元素记录 + 两个注册表族 + 新文件都先落内存
                val rec = elementBytes(2)
                assertNotNull(rec)
                ByteIO.putI32(rec, EI.REFERENCE_NO, 99)
                putElementBytes(2, rec)

                refs.addMember("KT ROLLBACK REF", listOf(2), linkType = 0)
                links.addMember("KT ROLLBACK LINK", listOf(2), linkType = 0, owner = 2)
                concepts.addMember("KT ROLLBACK CONCEPT", listOf(1), linkType = 0, owner = 1)
                putRefRecord(1, IntArray(7) { 77 })
                putIni(
                    CollectionIniFormat.writeInt(
                        readFile(CollectionIniFormat.FILE),
                        CollectionIniFormat.CONCEPT_SECTION,
                        CollectionIniFormat.DEFAULT_CONCEPT_KEY,
                        12345
                    )
                )
                throw IllegalStateException("rollback please")
            }
        }
        assertEquals("rollback please", ex.message)
        assertEquals(before, TestFx.snapshot(root), "collection must be byte-identical after rollback")
        assertEquals(emptyList(), TestFx.leftovers(root), "no .tmp/.bak may survive a rollback")
        assertEquals(0, store.collection.info(2)?.referenceNo, "in-memory store must not see the discarded write")
    }
}

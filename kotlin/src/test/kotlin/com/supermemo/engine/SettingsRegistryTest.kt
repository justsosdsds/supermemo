package com.supermemo.engine

import com.supermemo.core.AppSettings
import com.supermemo.core.RegistryFamily
import com.supermemo.data.ByteIO
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════
 *  L 模块单测 —— SettingsStore + RegistryAdmin（9 个任务点）
 * ═══════════════════════════════════════════════════════════════
 *
 * 全部在 `C:\sm19probe\kt_runs\KT_*` 的**唯一名副本**上做；
 * 原版 `C:\supermemo\systems\EXTEST` 只读（[TestFx] 只提供 readBytes 级别读取）。
 */
class SettingsRegistryTest {

    private val seq = java.util.concurrent.atomic.AtomicInteger(0)

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("SETTINGSREG")
    }

    private fun uniqueDir(name: String): File {
        TestFx.probeRoot.mkdirs()
        val runRoot = File(TestFx.probeRoot, "kt_runs")
        runRoot.mkdirs()
        return File(runRoot, "KT_L_${name}_${ProcessHandle.current().pid()}_${seq.incrementAndGet()}_${System.nanoTime()}")
            .also { it.mkdirs() }
    }

    private fun admin(root: File) = RegistryAdminImpl(root.path)

    private fun i32(bytes: ByteArray, off: Int = 0): Int = ByteIO.i32(bytes, off)

    private fun textBytes(root: File, family: String): ByteArray =
        TestFx.readRel(root, "registry/$family.rtx")

    // ══════════════════════════════════════════════════════════════════
    //  1. 设置往返：save → load == 原值
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun settingsRoundTripThroughApplicationProperties() {
        assertTrue(
            DefaultSettingsStore.defaultDir().path.endsWith("SuperMemoKotlin"),
            "default location must be %APPDATA%\\SuperMemoKotlin: ${DefaultSettingsStore.defaultDir()}"
        )
        val store = DefaultSettingsStore(uniqueDir("SETTINGS_RT"))
        val s = AppSettings(
            defaultForgettingIndex = 17,
            newItemAF = 4.5,
            topicAFAnchor = 1.25,
            autoPostponeEnabled = false,
            autoPostponeDelayPercent = 75,
            autoPostponeMinInterval = 2,
            autoPostponeMaxInterval = 1200,
            autoSortQueue = true,
            learnTopicAndItemMixed = false,
            readerFontSizePx = 19,
            readerLineHeight = 1.85f,
            readerMaxWidthPx = 1234,
            theme = "DARK",
            uiFont = "微软雅黑",
            uiFontScale = 1.25f,
            language = "en-US",
            backupOnExit = true,
            backupKeepCount = 33,
            verifyOnOpen = false
        )
        assertFalse(store.file.isFile)
        store.save(s)
        assertTrue(store.file.isFile, "settings.properties created at ${store.file}")
        assertEquals(s, store.load(), "every AppSettings field must survive save→load")

        // 再改一次，确认覆盖写（tmp → rename）也正常
        val s2 = s.copy(defaultForgettingIndex = 23, theme = "LIGHT", uiFontScale = 0.9f)
        store.save(s2)
        assertEquals(s2, store.load())
        assertTrue(store.baseDir.listFiles().orEmpty().none { it.name.endsWith(".tmp") }, "no .tmp left behind")
    }

    // ══════════════════════════════════════════════════════════════════
    //  2. writeToCollection：只改目标键，其他字节完全不变
    // ══════════════════════════════════════════════════════════════════

    private val iniBackedKeys = setOf("Forgetting index", "Auto-postpone", "Auto-sort")

    /** 去掉 [Learning] 里 3 个目标键后的行序列（用来证明其他内容一个字节都没动）。 */
    private fun filteredIniLines(bytes: ByteArray): List<String> {
        val text = String(bytes, Charsets.ISO_8859_1)
        val lines = text.split("\r\n", "\n", "\r")
        var inLearning = false
        return lines.filter { line ->
            val t = line.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                inLearning = t.substring(1, t.length - 1).trim().equals("Learning", ignoreCase = true)
            }
            if (!inLearning) return@filter true
            val eq = line.indexOf('=')
            val key = if (eq >= 0) line.substring(0, eq).trim() else return@filter true
            iniBackedKeys.none { it.equals(key, ignoreCase = true) }
        }
    }

    @Test
    fun writeToCollectionChangesOnlyTheMappedValues() {
        val root = probe()
        val store = DefaultSettingsStore(uniqueDir("SETTINGS_INI"))
        val ini = File(root, "collection.ini")
        val before = ini.readBytes()
        assertTrue(String(before, Charsets.ISO_8859_1).contains("[Learning]\r\nOutstanding day=10"))

        val target = AppSettings(
            defaultForgettingIndex = 15,   // EXTEST 没有这个键 → 按安全约定跳过，不新建
            autoPostponeEnabled = true,
            autoSortQueue = false
        )
        assertTrue(store.writeToCollection(root.path, target), "writeToCollection must succeed")

        val after = ini.readBytes()
        // 逐字节：只有 Auto-sort 的 1→0、Auto-postpone 的 0→1 两个字符变化
        assertEquals(before.size, after.size, "missing Forgetting index must NOT be appended")
        assertEquals(-1, CollectionIniFormat.readInt(after, "Learning", "Forgetting index", -1),
            "absent key stays absent (no layout change)")
        assertEquals(1, CollectionIniFormat.readInt(after, "Learning", "Auto-postpone", -1))
        assertEquals(0, CollectionIniFormat.readInt(after, "Learning", "Auto-sort", -1))
        val changed = before.indices.filter { before[it] != after[it] }
        assertEquals(2, changed.size, "only the two existing values may change")
        assertEquals(filteredIniLines(before), filteredIniLines(after), "all other lines stay byte-identical")

        val beforeText = String(before, Charsets.ISO_8859_1)
        val expected = beforeText
            .replace("\r\nAuto-sort=1\r\n", "\r\nAuto-sort=0\r\n")
            .replace("\r\nAuto-postpone=0\r\n", "\r\nAuto-postpone=1\r\n")
        assertEquals(expected, String(after, Charsets.ISO_8859_1), "strict byte-level replacement")
        assertTrue(String(after, Charsets.ISO_8859_1).contains("Auto-sort=0"), "key case preserved")
        assertFalse(String(after, Charsets.ISO_8859_1).contains("AUTO-SORT"), "must not rename keys")
        assertTrue(TestFx.leftovers(root).isEmpty(), "two-phase commit left no .tmp/.bak")

        // 值没变时不写盘（内容相同）
        assertTrue(store.writeToCollection(root.path, target))
        assertTrue(ini.readBytes().contentEquals(after))

        // 如果集合里本来就有 Forgetting index，就正常改它（只改值）
        val withFi = probe()
        val fiIni = File(withFi, "collection.ini")
        val seeded = CollectionIniFormat.writeInt(
            fiIni.readBytes(), "Learning", "Forgetting index", 10
        )
        fiIni.writeBytes(seeded)
        assertTrue(store.writeToCollection(withFi.path, target))
        assertEquals(15, CollectionIniFormat.readInt(fiIni.readBytes(), "Learning", "Forgetting index", -1))
    }

    // ══════════════════════════════════════════════════════════════════
    //  3. readFromCollection：EXTEST 已知键
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun readFromCollectionReadsKnownExtestKeys() {
        val root = probe()
        val store = DefaultSettingsStore(uniqueDir("SETTINGS_READ"))

        val keys = DefaultSettingsStore.readSection(root.path, "Learning")
        assertEquals("10", keys["Outstanding day"], "known key: [Learning] Outstanding day")
        assertEquals("1", keys["Auto-sort"])
        assertEquals("0", keys["Auto-postpone"])
        assertTrue(keys.containsKey("Learning mode"))

        val s = assertNotNull(store.readFromCollection(root.path), "EXTEST has collection.ini")
        assertTrue(s.autoSortQueue, "Auto-sort=1 → autoSortQueue=true")
        assertFalse(s.autoPostponeEnabled, "Auto-postpone=0 → autoPostponeEnabled=false")
        assertEquals(10, s.defaultForgettingIndex, "missing Forgetting index → default value")
        // 其他字段保持 AppSettings 默认（没有稳定 ini 映射）
        assertEquals(AppSettings().readerFontSizePx, s.readerFontSizePx)
        assertEquals(AppSettings().theme, s.theme)

        // 没有 collection.ini → null
        assertNull(store.readFromCollection(uniqueDir("SETTINGS_NOINI").path))

        // writeToCollection 不会给缺失的键补行；再读仍然是默认值
        assertTrue(store.writeToCollection(root.path, s.copy(defaultForgettingIndex = 15)))
        assertEquals(10, store.readFromCollection(root.path)?.defaultForgettingIndex,
            "absent Forgetting index must stay absent (conservative byte-faithful write)")
    }

    // ══════════════════════════════════════════════════════════════════
    //  4. members(Text) 对 EXTEST：16 个成员，ptr 顺序与文件一致
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun textRegistryMembersFollowPtrOrder() {
        val root = probe()
        val a = admin(root)
        val members = a.members(RegistryFamily.TEXT)
        assertEquals(16, members.size, "EXTEST Text.mem has 16 records")

        val ptrIds = RegCodec.ptrIds(TestFx.readRel(root, "registry/Text.ptr"))
        assertEquals(ptrIds, members.map { it.memberId }, "members() order must equal .ptr order")
        assertTrue(members.all { it.isLive }, "EXTEST Text records all have linkType != 0")

        fun text(id: Int) = members.first { it.memberId == id }.text
        assertEquals("EXTEST", text(1))
        assertEquals("second", text(8))
        assertEquals("supermemo", text(14))
        assertEquals("HTML: <P>&nbsp;</P>", text(5))
        assertEquals(1, members.first { it.memberId == 1 }.useCount)
        assertEquals(4, members.first { it.memberId == 3 }.useCount)
    }

    // ══════════════════════════════════════════════════════════════════
    //  5. Link / Reference / Concept：判活必须用 rtxOffset != 0
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun linkReferenceConceptLivenessUsesRtxOffset() {
        val root = probe()
        val a = admin(root)

        // EXTEST 里 Link / Reference 为空；Concept 有 1 条活记录（linkType=0，off>0）
        assertTrue(a.members(RegistryFamily.LINK).isEmpty())
        assertTrue(a.members(RegistryFamily.REFERENCE).isEmpty())
        val concept = a.members(RegistryFamily.CONCEPT)
        assertEquals(1, concept.size)
        val c = concept.first()
        assertEquals("Root: EXTEST", c.text)
        assertEquals(0, c.linkType, "Concept live record linkType is 0")
        assertTrue(c.rtxOffset > 0)
        assertTrue(c.isLive, "must be live by rtxOffset, not by linkType")
        assertEquals(1, c.ownerElement, "Concept +26 = concept element slot")

        // 新建 Link / Reference 成员：linkType 仍然是 0，但 rtxOffset > 0
        val linkId = a.addMember(RegistryFamily.LINK, "KT Link label", ownerElement = 2)
        assertTrue(linkId > 0, "addMember(Link) returns a new 1-based id")
        val lm = assertNotNull(a.member(RegistryFamily.LINK, linkId))
        assertEquals(0, lm.linkType)
        assertTrue(lm.rtxOffset > 0)
        assertTrue(lm.isLive, "Link member is live because rtxOffset != 0")
        assertEquals("KT Link label", lm.text)
        assertEquals(1, lm.useCount)
        assertEquals(2, lm.ownerElement)
        assertTrue(a.owners(RegistryFamily.LINK, linkId).contains(2))

        val refId = a.addMember(RegistryFamily.REFERENCE, "Title: KT Reference", ownerElement = 2)
        assertTrue(refId > 0)
        val rm = assertNotNull(a.member(RegistryFamily.REFERENCE, refId))
        assertEquals(0, rm.linkType)
        assertTrue(rm.rtxOffset > 0)
        assertTrue(rm.isLive)

        // 用错误的 linkType<>0 规则会把这些活成员当成死记录
        assertFalse(lm.linkType != 0)
        assertFalse(rm.linkType != 0)

        // 新成员不影响四件套一致性
        assertTrue(a.verify().isEmpty(), "adding Link/Reference members must keep verify() clean")
    }

    // ══════════════════════════════════════════════════════════════════
    //  6. addMember(Text) → 新 id / rtx 追加 / ptr 重排 / 重读一致
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun addTextMemberAppendsRtxAndReSortsPtr() {
        val root = probe()
        val a = admin(root)
        val oldIds = a.members(RegistryFamily.TEXT).map { it.memberId }
        val oldMem = TestFx.readRel(root, "registry/Text.mem")
        val oldRtx = TestFx.readRel(root, "registry/Text.rtx")
        val oldPtr = TestFx.readRel(root, "registry/Text.ptr")

        val newText = "ZZZ KT settings registry member"
        val id = a.addMember(RegistryFamily.TEXT, newText)
        assertEquals(17, id, "new id = .mem row count + 1")
        assertEquals(oldMem.size + Reg.MEM_REC, TestFx.readRel(root, "registry/Text.mem").size)
        assertEquals(oldRtx.size + newText.toByteArray(Charsets.UTF_8).size + Reg.RTX_TRAIL,
            TestFx.readRel(root, "registry/Text.rtx").size)

        val m = assertNotNull(a.member(RegistryFamily.TEXT, id))
        assertEquals(newText, m.text)
        assertTrue(m.isLive)
        assertEquals(0, m.useCount, "ownerElement=0 → no reference chain")
        assertEquals(0, m.ownerElement)
        assertEquals(Reg.LINK_INLINE, m.linkType)

        // ptr 条目 +1，并且整体仍然按排序键非降序
        val newPtr = RegCodec.ptrIds(TestFx.readRel(root, "registry/Text.ptr"))
        assertEquals(oldPtr.size + Reg.PTR_REC, TestFx.readRel(root, "registry/Text.ptr").size)
        assertEquals(17, newPtr.size)
        assertTrue(id in newPtr)
        assertEquals((oldIds + id).toSet(), newPtr.toSet())
        for ((x, y) in newPtr.zipWithNext()) {
            val kx = RegCodec.ptrSortKey(a.member(RegistryFamily.TEXT, x)!!.text.toByteArray(Charsets.UTF_8))
            val ky = RegCodec.ptrSortKey(a.member(RegistryFamily.TEXT, y)!!.text.toByteArray(Charsets.UTF_8))
            assertTrue(ByteIO.compare(kx, ky) <= 0, "ptr must be sorted: $x before $y")
        }

        // 重读（新的实例）一致
        val fresh = admin(root)
        assertEquals(newText, fresh.member(RegistryFamily.TEXT, id)!!.text)
        assertEquals(17, fresh.members(RegistryFamily.TEXT).size)
        assertTrue(fresh.verify().isEmpty(), "adding a Text member must keep verify() clean")

        // 改已有成员文本（更长）→ 后面所有成员的 rtxOffset 平移，但文本不变
        val beforeTexts = fresh.members(RegistryFamily.TEXT)
            .filter { it.memberId != 4 }
            .associate { it.memberId to it.text }
        val longText = "AAA first paragraph BBB second paragraph CCC third paragraph (KT updated, longer)"
        assertTrue(fresh.updateMemberText(RegistryFamily.TEXT, 4, longText))
        assertEquals(longText, fresh.member(RegistryFamily.TEXT, 4)!!.text)
        for ((mid, txt) in beforeTexts) {
            assertEquals(txt, fresh.member(RegistryFamily.TEXT, mid)!!.text, "member $mid text must not change")
        }
        assertTrue(fresh.verify().isEmpty(), "rtx offset rebuild must keep verify() clean")
    }

    // ══════════════════════════════════════════════════════════════════
    //  7. deleteMember → tombstone，其他成员不受影响
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun deleteMemberWritesTombstoneWithoutTouchingOthers() {
        val root = probe()
        val a = admin(root)
        val id = a.addMember(RegistryFamily.TEXT, "KT member to delete")
        assertTrue(id > 0)

        val memBefore = TestFx.readRel(root, "registry/Text.mem")
        val rtxBefore = TestFx.readRel(root, "registry/Text.rtx")
        val recOff = (id - 1) * Reg.MEM_REC
        val oldOff = i32(memBefore, recOff + Reg.MEM_RTX_OFFSET)
        val oldLen = i32(memBefore, recOff + Reg.MEM_RTX_LENGTH)
        assertTrue(oldOff > 0 && oldLen > 0)

        val beforeOthers = a.members(RegistryFamily.TEXT)
            .filter { it.memberId != id }
            .associate { it.memberId to (it.text to it.isLive) }

        assertTrue(a.deleteMember(RegistryFamily.TEXT, id))

        val m = assertNotNull(a.member(RegistryFamily.TEXT, id))
        assertFalse(m.isLive, "tombstoned member is not live")
        assertEquals(0, m.useCount)
        assertEquals(0, m.linkType)
        assertEquals(0, m.rtxOffset)
        assertEquals(oldLen, m.rtxLength, "rtxLength is kept on tombstone (original behaviour)")

        // rtx 段整整 oldLen 字节填 0x02
        val rtxAfter = TestFx.readRel(root, "registry/Text.rtx")
        assertEquals(rtxBefore.size, rtxAfter.size)
        for (i in 0 until oldLen) {
            assertEquals(0x02.toByte(), rtxAfter[oldOff - 1 + i], "rtx byte ${oldOff + i} must be tombstone fill")
        }
        // 其他成员的 rtx 字节一个都没动
        for (i in rtxBefore.indices) {
            if (i in (oldOff - 1) until (oldOff - 1 + oldLen)) continue
            assertEquals(rtxBefore[i], rtxAfter[i], "rtx byte $i outside the tombstone must not change")
        }

        // mem：除了该成员 30 字节，其他记录完全一致
        val memAfter = TestFx.readRel(root, "registry/Text.mem")
        assertEquals(memBefore.size, memAfter.size)
        for (i in memBefore.indices) {
            if (i in recOff until (recOff + Reg.MEM_REC)) continue
            assertEquals(memBefore[i], memAfter[i], "mem byte $i outside member $id must not change")
        }

        // ptr 摘除成员号，其他条目顺序不变
        val ptr = RegCodec.ptrIds(TestFx.readRel(root, "registry/Text.ptr"))
        assertFalse(id in ptr)
        assertEquals(16, ptr.size)

        // 其他成员的文本 / 存活状态不变
        val afterOthers = a.members(RegistryFamily.TEXT)
            .filter { it.memberId != id }
            .associate { it.memberId to (it.text to it.isLive) }
        assertEquals(beforeOthers, afterOthers)

        // 墓碑成员仍出现在 members() 末尾（可以看到），verify 仍然干净
        val all = a.members(RegistryFamily.TEXT)
        assertEquals(17, all.size)
        assertEquals(id, all.last().memberId)
        assertTrue(a.verify().isEmpty(), "a tombstone must not break verify()")

        // 再删一次 → 已经死了，返回 false
        assertFalse(a.deleteMember(RegistryFamily.TEXT, id))
    }

    // ══════════════════════════════════════════════════════════════════
    //  8. verify() 对 EXTEST → 无问题
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun verifyIsCleanOnExtestAndDetectsBrokenPtrOrder() {
        val root = probe()
        val a = admin(root)
        val problems = a.verify()
        assertTrue(problems.isEmpty(), "EXTEST must be consistent, got: $problems")

        // 反证：把 .ptr 前两项交换，verify 必须报「排序违约」
        val bad = probe()
        val ptrFile = File(bad, "registry/Text.ptr")
        val ptr = ptrFile.readBytes()
        val first = ByteIO.i32(ptr, 0)
        val second = ByteIO.i32(ptr, Reg.PTR_REC)
        val broken = ptr.copyOf()
        ByteIO.putI32(broken, 0, second)
        ByteIO.putI32(broken, Reg.PTR_REC, first)
        ptrFile.writeBytes(broken)
        val badProblems = admin(bad).verify()
        assertTrue(badProblems.any { it.contains(".ptr") && it.contains("order") },
            "verify must report the swapped ptr order, got: $badProblems")

        // 反证：rtxOffset 越界
        val badOff = probe()
        val memFile = File(badOff, "registry/Text.mem")
        val mem = memFile.readBytes()
        ByteIO.putI32(mem, Reg.MEM_RTX_OFFSET, 999999) // member #1
        memFile.writeBytes(mem)
        val offProblems = admin(badOff).verify()
        assertTrue(offProblems.any { it.contains("rtxOffset=999999") && it.contains("beyond") },
            "verify must report the out-of-range rtxOffset, got: $offProblems")

        // 反证：lst 链自环
        val badLst = probe()
        val lstFile = File(badLst, "registry/Text.lst")
        val lst = lstFile.readBytes()
        ByteIO.putI32(lst, 4, 1) // node #1 的 next = 1 自己
        lstFile.writeBytes(lst)
        val lstProblems = admin(badLst).verify()
        assertTrue(lstProblems.any { it.contains(".lst") && it.contains("cycle") },
            "verify must report the lst cycle, got: $lstProblems")
    }

    // ══════════════════════════════════════════════════════════════════
    //  9. 事务回滚：块内抛异常 → 集合 SHA-256 不变
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun transactionRollbackLeavesCollectionBytesUntouched() {
        val root = probe()
        val before = TestFx.snapshot(root)
        val a = admin(root)

        assertFailsWith<IllegalStateException> {
            a.transaction {
                add(RegistryFamily.TEXT, "KT rollback member", 2)
                updateText(RegistryFamily.TEXT, 4, "KT rollback changed text (longer than the original)")
                remove(RegistryFamily.TEXT, 8)
                error("KT rollback test")
            }
        }

        assertEquals(before, TestFx.snapshot(root), "exception inside the block must leave every file byte-identical")
        assertTrue(TestFx.leftovers(root).isEmpty(), "rollback must not leave .tmp/.bak files")
    }

    // ══════════════════════════════════════════════════════════════════
    //  附加：owners() 扫 ElementInfo / compon.dat
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun ownersScanElementFieldsAndComponentRegistryIds() {
        val root = probe()
        val a = admin(root)
        // slot1 是概念根，titleId = 1（Text 成员 #1 = "EXTEST"），conceptNo = 1
        assertTrue(a.owners(RegistryFamily.TEXT, 1).contains(1), "root element title uses Text #1")
        // slot2 的 titleId = 4（"AAA first paragraph ..."，清单见报告）
        assertTrue(a.owners(RegistryFamily.TEXT, 4).contains(2), "slot2 title uses Text #4")
        assertTrue(a.owners(RegistryFamily.CONCEPT, 1).contains(1), "root element +69 points at Concept #1")
    }
}

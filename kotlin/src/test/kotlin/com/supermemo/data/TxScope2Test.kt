package com.supermemo.data

import com.supermemo.core.CollectionWriter
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.putQueueOrder
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 阶段 2 · `TxScope2`（写入层扩展）的测试。
 *
 * 每个用例一份**唯一**的 EXTEST 临时副本（[TestFx.freshProbe]：`C:\sm19probe\kt_runs\
 * KT_<name>_<pid>_<seq>_<nano>`），断言全部落在**字节**上（读回文件逐字节比对），
 * 另外覆盖「块里抛异常 → 原文件一个字节不动」。
 *
 * 断言口径说明（与原版 Pascal 对照）：
 *   · 阅读点在**组件组参数块**里的偏移：+23 Scaled / +24 Start(i32) / +28 Length(u16) /
 *     +30 Component(u8) / +35 ScrollTop(i32)（smcompon.pas 的 RP_* 常量）。
 *   · `Outstanding.sub` = items ++ topics（先 items 后 topics）。
 *   · `elements/<slot>.HTM`：`\r\n` → `</P>\r\n<P>`（smextract.BodyToElementHtml）。
 */
class TxScope2Test {

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("KT_TXSCOPE2")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    /** EXTEST 的 11 个活槽位（12 / 13 是空槽）。 */
    private val liveOrder = listOf(8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1)

    // ══════════════════════════════════════════════════════════════════
    //  1. putQueueOrder
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putQueueOrderWritesPrioritySubByteForByte() {
        val root = probe()
        val store = open(root)
        assertEquals(liveOrder, store.queue())

        val reordered = listOf(3, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11)
        store.transaction { putQueueOrder(reordered) }

        // 字节级：int32 数组、无文件头
        assertContentEquals(
            Int32ArrayFile.encode(reordered),
            TestFx.readRel(root, "info/priority.sub")
        )
        assertEquals(reordered, store.queue())

        // 关掉重开也一致
        assertEquals(reordered, open(root).queue())
    }

    @Test
    fun putQueueOrderRejectsWrongLengthDuplicatesAndDeadSlots() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        // 长度不对
        assertFailsWith<IllegalArgumentException> {
            store.transaction { putQueueOrder(liveOrder.dropLast(1)) }
        }
        // 重复
        assertFailsWith<IllegalArgumentException> {
            store.transaction { putQueueOrder(liveOrder.dropLast(1) + liveOrder.first()) }
        }
        // 空槽 12
        assertFailsWith<IllegalArgumentException> {
            store.transaction { putQueueOrder(liveOrder.dropLast(1) + 12) }
        }
        // 越界
        assertFailsWith<IllegalArgumentException> {
            store.transaction { putQueueOrder(liveOrder.dropLast(1) + 99) }
        }

        assertEquals(before, TestFx.snapshot(root), "拒绝写时一个字节都不能动")
        assertTrue(TestFx.leftovers(root).isEmpty())
    }

    /**
     * 只有 `CollectionWriter` 静态视图的调用方：`writer.transaction { putQueueOrder(...) }`
     * 走 engine 包的 [putQueueOrder] 桥（真实事务对象是 TxScopeImpl，实现了 TxScope2）。
     */
    @Test
    fun collectionWriterViewCanUseTheTxScope2Bridge() {
        val root = probe()
        val store = open(root)
        val writer: CollectionWriter = store
        val reordered = listOf(2, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11)

        writer.transaction { putQueueOrder(reordered) }

        assertContentEquals(
            Int32ArrayFile.encode(reordered),
            TestFx.readRel(root, "info/priority.sub")
        )
    }

    /**
     * `CollectionStore.transaction { }` 的 receiver 同时暴露 TxScope + TxScope2
     * （同一个块里 createElement / putQueueOrder / putElementHtml 混用）。
     */
    @Test
    fun transactionBlockExposesBothTxScopes() {
        val root = probe()
        val store = open(root)

        val slot = store.transaction {
            val created = createElement(7, 1, "both scopes", "body") // TxScope
            putQueueOrder((1..created).toList())                    // TxScope2（12 个活槽位）
            putElementHtml(created, "html\r\nbody")                  // TxScope2
            created
        }

        assertEquals(12, slot)
        assertEquals((1..12).toList(), store.queue())
        assertEquals("html\r\nbody", store.elementHtml(slot)) // putElementHtml 原样写
        assertEquals(12, store.elementTable().liveCount())
    }

    // ══════════════════════════════════════════════════════════════════
    //  2. putElementHtml / elementHtml
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putElementHtmlWritesTheGivenHtmlVerbatim() {
        val root = probe()
        val store = open(root)

        // EXTEST 的 elements/ 里没有 7.HTM —— 直接新建
        assertNull(store.elementHtml(7), "slot 7 has no elements/7.HTM yet")

        // 契约语义（core/Contracts2.kt）：原样写入，不做段落转换
        store.transaction { putElementHtml(7, "AAA\r\nBBB\nCCC\rDDD") }

        assertContentEquals(
            "AAA\r\nBBB\nCCC\rDDD".toByteArray(Charsets.UTF_8),
            TestFx.readRel(root, "elements/7.HTM")
        )
        assertEquals("AAA\r\nBBB\nCCC\rDDD", store.elementHtml(7))

        // 已经是 HTM 形态的正文不能被二次转换破坏（import-export 报告的问题）
        val preformatted = "<P>a</P>\r\n<P>b</P>"
        store.transaction { putElementHtml(7, preformatted) }
        assertContentEquals(
            preformatted.toByteArray(Charsets.UTF_8),
            TestFx.readRel(root, "elements/7.HTM")
        )

        // UTF-8 中文按字节原样落盘
        store.transaction { putElementHtml(7, "第一章\r\n第二章") }
        assertContentEquals(
            "第一章\r\n第二章".toByteArray(Charsets.UTF_8),
            TestFx.readRel(root, "elements/7.HTM")
        )
    }

    /**
     * 分工：`putBody` = 正文（自己套 BodyToElementHtml 再写 `.HTM`）；
     * `putElementHtml` = 成品 HTML 原样写。见 core/Contracts2.kt。
     */
    @Test
    fun putBodyConvertsParagraphsButPutElementHtmlDoesNot() {
        val root = probe()
        val store = open(root)

        store.transaction { putBody(2, "AAA\r\nBBB") }
        assertEquals("AAA</P>\r\n<P>BBB", store.elementHtml(2), "putBody 负责正文 → HTM 转换")

        store.transaction { putElementHtml(2, "AAA\r\nBBB") }
        assertEquals("AAA\r\nBBB", store.elementHtml(2), "putElementHtml 原样写")
    }

    @Test
    fun elementHtmlReturnsNullWhenTheFileIsMissing() {
        val root = probe()
        val store = open(root)

        assertNull(store.elementHtml(7))
        assertNull(store.elementHtml(0))
        assertNull(store.elementHtml(-3))
        assertEquals(
            String(TestFx.readRel(root, "elements/2.HTM"), Charsets.UTF_8),
            store.elementHtml(2)
        )
    }

    // ══════════════════════════════════════════════════════════════════
    //  3. putReadPoint / 4. clearReadPoint
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putReadPointWritesTheReservedParameterBlockInPlace() {
        val root = probe()
        val store = open(root)
        val pos = store.info(2)!!.componPos
        assertTrue(pos >= 0)
        val before = TestFx.readRel(root, "info/compon.dat")

        store.transaction { putReadPoint(2, 123, 45, 1, 7) }

        val after = TestFx.readRel(root, "info/compon.dat")
        assertEquals(before.size, after.size, "compon.dat 长度不变（原地覆盖）")

        val reserved = pos + 11 // 组头 11 字节之后是参数块
        assertEquals(123, ByteIO.i32(after, reserved + Compon.RP_START), "+24 Start(i32)")
        assertEquals(45, ByteIO.u16(after, reserved + Compon.RP_LENGTH), "+28 Length(u16)")
        assertEquals(1, ByteIO.u8(after, reserved + Compon.RP_COMPONENT), "+30 Component(u8)")
        assertEquals(7, ByteIO.i32(after, reserved + Compon.RP_SCROLL), "+35 ScrollTop(i32)")
        assertEquals(1, ByteIO.u8(after, reserved + Compon.RP_SCALED), "+23 Scaled 保持 1")

        // 字节级：参数块（+23..+38 的读点区）之外一个字节都不许变
        for (i in before.indices) {
            if (i in (reserved + 23)..(reserved + 38)) continue
            assertEquals(before[i], after[i], "compon.dat byte $i changed outside the read-point fields")
        }

        // 解析器视角也一致
        val g = ComponCodec.parseGroup(after, pos)
        assertNotNull(g)
        assertEquals(123, ByteIO.i32(g.reserved, Compon.RP_START))
    }

    @Test
    fun clearReadPointZeroesTheFourFields() {
        val root = probe()
        val store = open(root)
        val pos = store.info(2)!!.componPos
        // EXTEST slot2 本来有阅读点（start=40 / length=1 / component=1）
        assertEquals(40, ByteIO.i32(TestFx.readRel(root, "info/compon.dat"), pos + 11 + Compon.RP_START))
        val before = TestFx.readRel(root, "info/compon.dat")

        store.transaction { clearReadPoint(2) }

        val after = TestFx.readRel(root, "info/compon.dat")
        assertEquals(before.size, after.size)
        val reserved = pos + 11
        assertEquals(0, ByteIO.i32(after, reserved + Compon.RP_START))
        assertEquals(0, ByteIO.u16(after, reserved + Compon.RP_LENGTH))
        assertEquals(0, ByteIO.u8(after, reserved + Compon.RP_COMPONENT))
        assertEquals(0, ByteIO.i32(after, reserved + Compon.RP_SCROLL))
        assertEquals(1, ByteIO.u8(after, reserved + Compon.RP_SCALED), "Scaled 保持原版的 1")
    }

    // ══════════════════════════════════════════════════════════════════
    //  5. putHighlight（降级实现）
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putHighlightWrapsTheVisibleRangeAndRewritesBodyAndHtm() {
        val root = probe()
        val store = open(root)
        val slot = store.transaction { createElement(7, 1, "hl", "hello world") }
        val componSize = store.componData().size
        val membersBefore = store.textRegistry().memory.size / Reg.MEM_REC

        store.transaction { putHighlight(slot, 0, 5) }

        val body = store.body(slot)
        assertEquals("<SPAN class=highlight>hello</SPAN> world", body)

        // 走的是 putBody 同一条路径：新 Text 成员 + 首 HTML 组件 registryId + .HTM
        assertEquals(membersBefore + 1, store.textRegistry().memory.size / Reg.MEM_REC)
        val pos = store.info(slot)!!.componPos
        val rid = ComponCodec.firstHtmlRegistryId(store.componData(), pos)
        assertEquals(body, store.textRegistry().memberText(rid))
        assertEquals(body, store.elementHtml(slot))
        assertEquals(componSize, store.componData().size, "组件组长度不变（只改 registryId）")
    }

    @Test
    fun putHighlightNeverInsertsInsideATag() {
        val root = probe()
        val store = open(root)
        val slot = store.transaction { createElement(7, 1, "hl2", "a<b>x</b>y") }

        store.transaction { putHighlight(slot, 1, 2) }

        assertEquals("a<b><SPAN class=highlight>x</SPAN></b>y", store.body(slot))
        assertEquals("a<b><SPAN class=highlight>x</SPAN></b>y", store.elementHtml(slot))
    }

    // ══════════════════════════════════════════════════════════════════
    //  6. putPostponeCounters
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putPostponeCountersWritesTheTwoI32FieldsByteForByte() {
        val root = probe()
        val store = open(root)
        val before = TestFx.readRel(root, "info/ElementInfo.dat")

        store.transaction { putPostponeCounters(2, 7, 3) }

        val after = TestFx.readRel(root, "info/ElementInfo.dat")
        assertEquals(before.size, after.size, "记录条数不变")

        val off = EI.SIZE // slot 2 的 +0（0-based 记录号 1）
        assertEquals(7, ByteIO.i32(after, off + EI.TOTAL_POSTPONES), "+49 TotalPostpones")
        assertEquals(3, ByteIO.i32(after, off + EI.RECENT_POSTPONES), "+53 RecentPostpones")

        // 逐字节：只允许 +49..+56 变化
        val changed = (before.indices).filter { before[it] != after[it] }
        assertTrue(changed.isNotEmpty(), "values must actually change")
        assertTrue(
            changed.all { it in (off + EI.TOTAL_POSTPONES)..(off + EI.RECENT_POSTPONES + 3) },
            "only +49/+53 may change, got offsets $changed"
        )

        val e = store.info(2)!!
        assertEquals(7, e.totalPostpones)
        assertEquals(3, e.recentPostpones)
    }

    // ══════════════════════════════════════════════════════════════════
    //  7. putOutstanding
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putOutstandingWritesThreeArrayFilesInItemsThenTopicsOrder() {
        val root = probe()
        val store = open(root)
        val items = listOf(4, 8, 11)
        val topics = listOf(2, 3, 5, 6, 7, 9, 10)

        store.transaction { putOutstanding(topics, items) }

        assertContentEquals(
            Int32ArrayFile.encode(items),
            TestFx.readRel(root, "info/OutstandingItems.sub")
        )
        assertContentEquals(
            Int32ArrayFile.encode(topics),
            TestFx.readRel(root, "info/OutstandingTopics.sub")
        )
        // 实测顺序：先 items 后 topics
        assertContentEquals(
            Int32ArrayFile.encode(items + topics),
            TestFx.readRel(root, "info/Outstanding.sub")
        )
    }

    @Test
    fun putOutstandingRejectsNonLiveSlotsAndRollsBackAllThreeFiles() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        assertFailsWith<IllegalArgumentException> {
            store.transaction { putOutstanding(listOf(9), listOf(12)) } // 12 = 空槽
        }
        assertEquals(before, TestFx.snapshot(root), "三个 .sub 都不许动")
    }

    // ══════════════════════════════════════════════════════════════════
    //  8. putOutstandingDay
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun putOutstandingDayPatchesOnlyTheValueBytes() {
        val root = probe()
        val store = open(root)
        val before = TestFx.readRel(root, "collection.ini")
        val beforeText = String(before, Charsets.ISO_8859_1)
        assertTrue(beforeText.contains("[Learning]\r\nOutstanding day=10"), "fixture precondition")

        store.transaction { putOutstandingDay(37) }

        val after = TestFx.readRel(root, "collection.ini")
        val expected = beforeText.replace(
            "[Learning]\r\nOutstanding day=10",
            "[Learning]\r\nOutstanding day=37"
        )
        assertContentEquals(expected.toByteArray(Charsets.ISO_8859_1), after)
        assertEquals(before.size, after.size, "'10' -> '37' 同长度")
        val changed = before.indices.filter { before[it] != after[it] }
        assertEquals(2, changed.size, "只改了两个数字字节")

        // 更短的值：整个文件只少 1 字节，其它行不动
        store.transaction { putOutstandingDay(5) }
        val after2 = TestFx.readRel(root, "collection.ini")
        assertContentEquals(
            beforeText.replace("Outstanding day=10", "Outstanding day=5").toByteArray(Charsets.ISO_8859_1),
            after2
        )
        assertEquals(before.size - 1, after2.size)
    }

    @Test
    fun putOutstandingDayKeepsKeyCaseAndAnsiBytes() {
        val root = probe()
        val ini = File(root, "collection.ini")
        // 手工把键名换成不同大小写/空格，再追加一段非 ASCII（ANSI）字节
        val base = String(ini.readBytes(), Charsets.ISO_8859_1)
            .replace("Outstanding day=10", "Outstanding DAY = 10")
        val ansiTail = "; \u00E9\u00FF \u00A9\r\n"
        ini.writeBytes(base.toByteArray(Charsets.ISO_8859_1) + ansiTail.toByteArray(Charsets.ISO_8859_1))

        val store = open(root)
        store.transaction { putOutstandingDay(3) }

        val out = String(ini.readBytes(), Charsets.ISO_8859_1)
        assertTrue(out.contains("Outstanding DAY =3"), "键名大小写/空格原样保留：$out")
        assertTrue(out.contains("; \u00E9\u00FF \u00A9"), "非 ASCII 字节必须原样保留")
        assertTrue(out.endsWith("; \u00E9\u00FF \u00A9\r\n"), "文件尾部布局不动")
    }

    // ══════════════════════════════════════════════════════════════════
    //  事务回滚
    // ══════════════════════════════════════════════════════════════════

    @Test
    fun exceptionInsideTheBlockLeavesEveryFileByteIdentical() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)

        val boom = assertFailsWith<IllegalStateException> {
            store.transaction {
                putQueueOrder(liveOrder)
                putElementHtml(7, "x\r\ny")
                putReadPoint(2, 1, 2, 1, 3)
                putPostponeCounters(2, 9, 9)
                putOutstanding(listOf(9), listOf(8))
                putOutstandingDay(42)
                val slot = createElement(7, 1, "rolled back", "body")
                putHighlight(slot, 0, 2)
                error("simulated failure inside the TxScope2 transaction")
            }
        }
        assertTrue(boom.message!!.contains("simulated failure"))

        assertEquals(before, TestFx.snapshot(root), "回滚后一个字节都不许变")
        assertTrue(TestFx.leftovers(root).isEmpty(), "不许留下 .tmp/.bak")

        // 重新打开：所有新能力都没落盘
        val again = open(root)
        assertEquals(11, again.elementTable().liveCount())
        assertNull(again.elementHtml(7))
        assertEquals(40, ByteIO.i32(again.componData(), again.info(2)!!.componPos + 11 + Compon.RP_START))
        assertEquals(10, iniValue(root, "Outstanding day"))
    }

    private fun iniValue(root: File, key: String): Int {
        val text = String(TestFx.readRel(root, "collection.ini"), Charsets.ISO_8859_1)
        val line = text.lineSequence().first { it.trim().startsWith(key) }
        return line.substringAfter('=').trim().toInt()
    }
}

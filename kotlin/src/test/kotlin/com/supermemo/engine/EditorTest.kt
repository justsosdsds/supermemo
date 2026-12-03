package com.supermemo.engine

import com.supermemo.core.ComponentInfo
import com.supermemo.core.FormatCommand
import com.supermemo.core.FormatRequest
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ComponentGroup
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * J 模块（正文编辑与格式化）单测 —— 任务书要求的 7 组：
 *   1. 读 EXTEST 元素的组件列表（数量 / 类型 / registryId）
 *   2. 加一个 HTML 组件 → 重读验证 + `+6` 偏移正确 + 后续组偏移也正确
 *   3. 删组件 → 组件数 -1，后续组偏移修正（含删到 0 个 → `+6 = -1`）
 *   4. 改几何 → 重读字节一致（原文/原始字节都验）
 *   5. Formatter：BOLD / HIGHLIGHT / CLEAR_FORMAT / 颜色 / **中文偏移**
 *   6. 格式化后 `putBody` 写盘 → 重读 == 返回值（且 `.HTM` 同步）
 *   7. 事务回滚：块内抛异常 → 集合 SHA-256 不变（两个提交层都验）
 *
 * 夹具：`TestFx.freshProbe("J_EDITOR")` —— 每次跑都复制一份**唯一**的 EXTEST 临时副本
 * （`C:\sm19probe\kt_runs\KT_J_EDITOR_<pid>_<seq>_<nano>`），所有写操作只落在这份副本上；
 * `C:\supermemo\systems\` 一个字节都不会被碰。
 *
 * EXTEST 基线（2026-12-03 复核，probe 脚本 `C:\sm19probe\kt_editor_probe.py`）：
 * ```
 *   compon.dat 3861B = 35 组首尾相接 0 残留
 *   slot 2  组 @2493 span 85  n=1 html rid=9   L100 T200 W9700 H9300 disp=255
 *   slot 4  组 @2748 span 116 n=2 html rid=2/8 (disp 255/223)
 *   后续组：slot3 @2578 / slot5 @2864 / slot6 @2949 / slot7 @3034
 *           slot8 @3204 / slot9 @3320 / slot10 @3405 / slot11 @3575
 *   Text 注册表 16 个成员 → 新增正文成员 = 17
 * ```
 */
class EditorTest {

    // ══════════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════════

    private fun probe(name: String): File {
        assumeTrue("EXTEST not found at ${TestFx.extest}", TestFx.available())
        return TestFx.freshProbe(name)
    }

    private fun openStore(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    private fun group(store: CollectionStore, pos: Int): ComponentGroup {
        val g = ComponCodec.parseGroup(store.componData(), pos)
        assertNotNull(g, "compon.dat @$pos 应能解析成组件组")
        return g
    }

    /** 组必须首尾相接精确铺满整个文件（原版不变量）。 */
    private fun assertTiled(store: CollectionStore) {
        val detail = ComponCodec.verifyTiling(store.componData())
        assertTrue(
            detail.last().startsWith("tiled exactly"),
            "组件组没有精确铺满 compon.dat: ${detail.joinToString(" | ")}"
        )
    }

    private fun infoBytes(root: File): ByteArray =
        File(root, "info${File.separator}ElementInfo.dat").readBytes()

    private fun elementHtmlBytes(root: File, slot: Int): ByteArray =
        File(root, "elements${File.separator}$slot.HTM").readBytes()

    // ══════════════════════════════════════════════════════════════════════
    //  1. 读组件列表
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun readsExtestComponentList() {
        val root = probe("J_EDIT_READ")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        val c2 = ed.components(2)
        assertEquals(1, c2.size, "slot 2 有 1 个组件")
        val c = c2[0]
        assertEquals(2, c.slot)
        assertEquals(0, c.position)
        assertEquals(ComponentTypes.HTML, c.type, "type = 1 = HTML")
        assertTrue(c.isHtml)
        assertEquals(9, c.registryId, "slot 2 的正文 = Text 成员 9")
        assertEquals(100, c.left)
        assertEquals(200, c.top)
        assertEquals(9700, c.width)
        assertEquals(9300, c.height)
        assertEquals(255, c.displayAt, "单面组件 = 255")

        // slot 4 是 Cloze 双组件：问题面 255 + 答案面 223
        val c4 = ed.components(4)
        assertEquals(2, c4.size)
        assertEquals(listOf(ComponentTypes.HTML, ComponentTypes.HTML), c4.map { it.type })
        assertEquals(listOf(2, 8), c4.map { it.registryId })
        assertEquals(listOf(0, 1), c4.map { it.position })
        assertEquals(listOf(255, 223), c4.map { it.displayAt })
        assertEquals(listOf(7848, 1495), c4.map { it.height })

        // 概念根元素没有组件组；越界 / 空槽都是空列表
        assertTrue(ed.components(1).isEmpty(), "slot 1 的 +6 = -1")
        assertTrue(ed.components(12).isEmpty(), "slot 12 是空槽")
        assertTrue(ed.components(99).isEmpty(), "越界")
        assertTrue(ed.components(0).isEmpty())

        // +6 与原始文件偏移一致
        assertEquals(2493, ed.componPos(2))
        assertEquals(2578, ed.componPos(3))
        assertEquals(2748, ed.componPos(4))
        assertEquals(3575, ed.componPos(11))
        assertEquals(-1, ed.componPos(1))

        // 组件类型表自检
        assertEquals(Compon.HTML, ComponentTypes.headerOf(ComponentTypes.HTML))
        assertEquals(Compon.IMAGE, ComponentTypes.headerOf(ComponentTypes.IMAGE))
        assertEquals(ComponentTypes.TEXT, ComponentTypes.idOf(Compon.TEXT))
        assertEquals(ComponentTypes.UNKNOWN, ComponentTypes.idOf(0x1234))
        assertEquals("HTML", ComponentTypes.nameOf(ComponentTypes.HTML))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 加组件：重建组 + 后续偏移平移
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun addHtmlComponentRebuildsGroupAndShiftsLaterOffsets() {
        val root = probe("J_EDIT_ADD")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        val before = store.componData()
        assertEquals(3861, before.size, "EXTEST 的 compon.dat 基线")
        val beforeFirstRid = ComponCodec.firstHtmlRegistryId(before, 2493)
        assertEquals(9, beforeFirstRid)

        val pos = ed.addHtmlComponent(2, "<P>KT 新组件</P>")
        assertEquals(1, pos, "返回新组件在组内的位置（0-based）")

        val after = store.componData()
        assertEquals(3861 + 31, after.size, "加一个 HTML 组件 = +31 字节")

        val g = group(store, 2493)
        assertEquals(2, g.count)
        assertEquals(43, g.skip, "参数块长度保持 43（阅读点还在里面）")
        assertEquals(2, g.slot, "组头 dummy 低字节 = 槽位号 2")
        assertEquals(beforeFirstRid, g.firstHtmlRegistryId, "第一个 HTML 组件（正文）没有变")
        val newRid = g.components[1].registryId
        assertEquals(17, newRid, "EXTEST 有 16 个 Text 成员 → 新成员 = 17")
        assertEquals("<P>KT 新组件</P>", store.textRegistry().memberText(newRid), "新组件正文进了 Text 池")
        assertEquals(1, ComponentTypes.idOf(g.components[1].typeHeader))

        // 后续组偏移：全部 +31（slot 2 之后的组都往下挪了）
        val expected = mapOf(
            3 to 2609, 4 to 2779, 5 to 2895, 6 to 2980, 7 to 3065,
            8 to 3235, 9 to 3351, 10 to 3436, 11 to 3606
        )
        for ((slot, off) in expected) {
            assertEquals(off, store.info(slot)!!.componPos, "slot $slot 的 +6 应平移 +31")
        }
        assertEquals(2493, store.info(2)!!.componPos, "被改元素自己的 +6 不变")

        // 每个 +6 都还能解析出组，且整文件精确铺满
        for (slot in store.elementTable().liveSlots()) {
            val p = store.info(slot)!!.componPos
            if (p >= 0) assertNotNull(ComponCodec.parseGroup(after, p), "slot $slot 的 +6 = $p 应能解析")
        }
        assertTiled(store)

        // 正文（第一个 HTML）没变；元素快照没被无谓重写
        assertEquals(store.textRegistry().memberText(beforeFirstRid), store.body(2))
        assertEquals(2, ed.components(2).size)
        assertEquals(1, ed.components(2)[1].position)
        assertTrue(TestFx.leftovers(root).isEmpty(), "没有 .tmp/.bak 残留")
    }

    @Test
    fun addHtmlComponentToElementWithoutGroupAppendsAtEnd() {
        val root = probe("J_EDIT_ADD_NEW")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        // slot 1 = Concept 根，+6 = -1：追加一个新组到文件末尾
        assertEquals(0, ed.addHtmlComponent(1, "<P>概念正文</P>"))
        assertEquals(3861 + 85, store.componData().size, "单组件 HTML 组 = 85 字节")
        assertEquals(3861, ed.componPos(1))
        val g = group(store, 3861)
        assertEquals(1, g.count)
        assertEquals(1, g.slot)
        assertEquals("<P>概念正文</P>", store.body(1))
        assertEquals(Extractor.bodyToElementHtml("<P>概念正文</P>"), store.elementHtml(1))
        // 其他元素偏移一个都不动
        assertEquals(2493, ed.componPos(2))
        assertEquals(3575, ed.componPos(11))
        assertTiled(store)

        // 再加一个 → 变成组内第 2 个
        assertEquals(1, ed.addHtmlComponent(1, "<P>第二段</P>"))
        assertEquals(2, ed.components(1).size)
        assertEquals(3861 + 85 + 31, store.componData().size)
        assertEquals(3861, ed.componPos(1))
        assertTiled(store)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 删组件
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun removeComponentRebuildsAndShiftsLaterOffsets() {
        val root = probe("J_EDIT_DEL")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)
        assertEquals(3861, store.componData().size)

        assertTrue(ed.removeComponent(4, 0), "删 slot 4 的第 0 个组件")
        assertEquals(1, ed.components(4).size)
        assertEquals(8, ed.components(4)[0].registryId, "剩下的是原来第 1 个（rid 8）")
        assertEquals(3861 - 31, store.componData().size, "少一个 HTML 组件 = -31 字节")
        assertEquals(2748, ed.componPos(4), "组还是从同一偏移开始")

        val expected = mapOf(
            5 to 2833, 6 to 2918, 7 to 3003, 8 to 3173,
            9 to 3289, 10 to 3374, 11 to 3544
        )
        for ((slot, off) in expected) {
            assertEquals(off, store.info(slot)!!.componPos, "slot $slot 的 +6 应平移 -31")
        }
        // 第一个 HTML 从 rid 2 变成 rid 8 → body() 变了，快照同步
        assertEquals(store.textRegistry().memberText(8), store.body(4))
        assertEquals(Extractor.bodyToElementHtml(store.textRegistry().memberText(8)), store.elementHtml(4))
        assertTiled(store)

        // 越界 / 非法返回值
        assertFalse(ed.removeComponent(4, 5))
        assertFalse(ed.removeComponent(4, -1))
        assertFalse(ed.removeComponent(99, 0))
    }

    @Test
    fun removingLastComponentDropsTheGroupAndFixesOffsets() {
        val root = probe("J_EDIT_DEL_ALL")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        assertTrue(ed.removeComponent(2, 0), "slot 2 只有 1 个组件")
        assertTrue(ed.components(2).isEmpty())
        assertEquals(-1, ed.componPos(2), "删到 0 个 → +6 = -1")
        assertEquals(3861 - 85, store.componData().size, "整组（85B）从文件里摘除")
        assertEquals("", store.body(2))
        assertEquals("", store.elementHtml(2))

        val expected = mapOf(
            3 to 2493, 4 to 2663, 5 to 2779, 6 to 2864, 7 to 2949,
            8 to 3119, 9 to 3235, 10 to 3320, 11 to 3490
        )
        for ((slot, off) in expected) {
            assertEquals(off, store.info(slot)!!.componPos, "slot $slot 的 +6 应平移 -85")
        }
        assertTiled(store)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 几何 / 排序
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun setComponentGeometryRoundTripsThroughRawBytes() {
        val root = probe("J_EDIT_GEO")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        val componSize = store.componData().size
        val infoBefore = infoBytes(root)
        val htmBefore = elementHtmlBytes(root, 2)

        assertTrue(ed.setComponentGeometry(2, 0, 12, 34, 5600, 7800))
        val c = ed.components(2)[0]
        assertEquals(12, c.left)
        assertEquals(34, c.top)
        assertEquals(5600, c.width)
        assertEquals(7800, c.height)

        // 原始字节也真的改了（不是只改缓存）
        val raw = group(store, 2493).components[0]
        assertEquals(12, raw.left)
        assertEquals(34, raw.top)
        assertEquals(5600, raw.width)
        assertEquals(7800, raw.height)

        // 组长度不变 → 文件长度 / 元素 +6 / 正文快照都不动
        assertEquals(componSize, store.componData().size)
        assertEquals(2493, ed.componPos(2))
        assertTrue(infoBefore.contentEquals(infoBytes(root)), "几何不改 +6，ElementInfo.dat 应逐字节不变")
        assertTrue(htmBefore.contentEquals(elementHtmlBytes(root, 2)), "几何不该重写 elements/2.HTM")
        assertTiled(store)

        // 越界位置 → false；数值夹到 SmallInt 范围
        assertFalse(ed.setComponentGeometry(2, 5, 1, 2, 3, 4))
        assertTrue(ed.setComponentGeometry(2, 0, -99999, 99999, 1, 2))
        assertEquals(-32768, ed.components(2)[0].left)
        assertEquals(32767, ed.components(2)[0].top)
    }

    @Test
    fun reorderComponentKeepsSpanAndOffsets() {
        val root = probe("J_EDIT_ORDER")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        val sizeBefore = store.componData().size
        val infoBefore = infoBytes(root)
        assertEquals(listOf(2, 8), ed.components(4).map { it.registryId })

        assertTrue(ed.reorderComponent(4, 0, 1))
        assertEquals(listOf(8, 2), ed.components(4).map { it.registryId })
        assertEquals(sizeBefore, store.componData().size, "排序不改变组长度")
        assertEquals(2748, ed.componPos(4))
        assertTrue(infoBefore.contentEquals(infoBytes(root)), "排序不改 +6")
        assertEquals(listOf(223, 255), ed.components(4).map { it.displayAt }, "几何跟着组件一起挪")
        assertTiled(store)

        assertFalse(ed.reorderComponent(4, 0, 0), "位置没变 → false")
        assertFalse(ed.reorderComponent(4, 0, 9))
        assertFalse(ed.reorderComponent(2, 0, 1), "slot 2 只有一个组件")
    }

    @Test
    fun setComponentHtmlPointsTheComponentAtANewTextMember() {
        val root = probe("J_EDIT_SETHTML")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)

        val ridBefore = ed.components(2)[0].registryId
        assertEquals(9, ridBefore)
        assertTrue(ed.setComponentHtml(2, 0, "<P>改过的正文</P>"))
        val ridAfter = ed.components(2)[0].registryId
        assertEquals(17, ridAfter, "新 Text 成员 = 16 + 1")
        assertEquals("<P>改过的正文</P>", store.textRegistry().memberText(ridAfter))
        assertEquals("<P>改过的正文</P>", store.body(2))
        assertEquals(Extractor.bodyToElementHtml("<P>改过的正文</P>"), store.elementHtml(2))
        assertEquals(3861, store.componData().size, "换 registryId 不改变组长度")

        // 非 HTML / 越界 → false
        assertFalse(ed.setComponentHtml(2, 1, "x"))
        assertFalse(ed.setComponentHtml(2, -1, "x"))
        assertFalse(ed.setComponentHtml(99, 0, "x"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. Formatter（纯函数）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun formatterWrapsInlineFormattingExactly() {
        assertEquals("<p>a<B>bc</B>d</p>", FormatEngine.apply("<p>abcd</p>", 1, 3, FormatCommand.BOLD))
        assertEquals("<p><I>ab</I>c</p>", FormatEngine.apply("<p>abc</p>", 0, 2, FormatCommand.ITALIC))
        assertEquals("<p><U>ab</U>c</p>", FormatEngine.apply("<p>abc</p>", 0, 2, FormatCommand.UNDERLINE))
        assertEquals("<p><S>ab</S>c</p>", FormatEngine.apply("<p>abc</p>", 0, 2, FormatCommand.STRIKE))
        assertEquals("<p><SUB>a</SUB>bc</p>", FormatEngine.apply("<p>abc</p>", 0, 1, FormatCommand.SUBSCRIPT))
        assertEquals("<p><SUP>a</SUP>bc</p>", FormatEngine.apply("<p>abc</p>", 0, 1, FormatCommand.SUPERSCRIPT))

        // 内部已有标签：整段原样包住（不破坏嵌套）
        assertEquals("<B>a<b>x</b>y</B>", FormatEngine.apply("a<b>x</b>y", 0, 3, FormatCommand.BOLD))
        // 选区完全落在一个已有标签内部：新标签插在它的开标签之后、闭标签之前
        assertEquals("<p><b><B>a</B></b>x</p>", FormatEngine.apply("<p><b>a</b>x</p>", 0, 1, FormatCommand.BOLD))

        // 空选区 = 光标：插入一对空标签（之后输入即带格式）
        assertEquals("<p>ab<B></B>c</p>", FormatEngine.apply("<p>abc</p>", 2, 2, FormatCommand.BOLD))
        // 越界截断
        assertEquals("<p><B>abc</B></p>", FormatEngine.apply("<p>abc</p>", 0, 99, FormatCommand.BOLD))
        assertEquals("<p>a<B>bc</B></p>", FormatEngine.apply("<p>abc</p>", 1, 99, FormatCommand.BOLD))
        assertNull(FormatEngine.apply("", 0, 1, FormatCommand.BOLD), "空正文 → null")
    }

    @Test
    fun formatterUsesExtractorCharacterOffsetsForChineseAndEmoji() {
        // 中文：你好世界，ABC —— [2,4) = "世界"
        val zh = "<P>你好世界，ABC</P>"
        assertEquals("<P>你好<B>世界</B>，ABC</P>", FormatEngine.apply(zh, 2, 4, FormatCommand.BOLD))
        // 码点 ↔ HTML 下标双向换算
        assertEquals(5, FormatEngine.htmlStartOfChar(zh, 2))
        assertEquals(7, FormatEngine.htmlEndOfChar(zh, 4))
        assertEquals(2, FormatEngine.charOffsetOfHtmlIndex(zh, 5))
        assertEquals(4, FormatEngine.charOffsetOfHtmlIndex(zh, 7))
        assertEquals(8, Extractor.visibleLength(zh), "你好世界，ABC = 8 个码点")

        // emoji 占 1 个码点（不是 2 个 UTF-16 char）：😀ab — [1,3) = "ab"
        val emoji = "<P>😀ab</P>"
        assertEquals("<P>😀<B>ab</B></P>", FormatEngine.apply(emoji, 1, 3, FormatCommand.BOLD))
        assertEquals(3, Extractor.visibleLength(emoji))
        assertEquals(1, FormatEngine.charOffsetOfHtmlIndex(emoji, emoji.indexOf('a')), "😀 算 1 个码点")

        // 与 Extractor 口径同源：stripTags 后切片就是被包裹的文字
        val bold = FormatEngine.apply(zh, 2, 4, FormatCommand.BOLD)!!
        assertEquals("世界", Extractor.sliceChars(Extractor.stripTags(bold), 2, 4))
    }

    @Test
    fun formatterHighlightAndColors() {
        val hl = FormatEngine.apply("<p>abcd</p>", 1, 3, FormatCommand.HIGHLIGHT)!!
        assertEquals("<p>a<SPAN class=highlight>bc</SPAN>d</p>", hl)
        assertTrue(FormatEngine.hasSpan(hl, "highlight"))
        assertFalse(FormatEngine.hasSpan(hl, "cloze"))
        assertTrue(FormatEngine.hasSpan("<SPAN class=\"highlight big\">x</SPAN>", "highlight"))
        assertTrue(FormatEngine.hasSpan("<SPAN CLASS='HIGHLIGHT'>x</SPAN>", "highlight"))
        assertFalse(FormatEngine.hasSpan("<SPAN class=cloze-highlight>x</SPAN>", "highlight"), "不能子串误判")

        assertEquals(
            "<p>a<SPAN style=\"color:#ff0000\">b</SPAN>cd</p>",
            FormatEngine.apply("<p>abcd</p>", 1, 2, FormatCommand.FONT_COLOR, "#ff0000")
        )
        assertEquals(
            "<p>a<SPAN style=\"color:red\">b</SPAN>cd</p>",
            FormatEngine.apply("<p>abcd</p>", 1, 2, FormatCommand.FONT_COLOR, " red ")
        )
        assertEquals(
            "<p>a<SPAN style=\"background-color:yellow\">b</SPAN>cd</p>",
            FormatEngine.apply("<p>abcd</p>", 1, 2, FormatCommand.BACKGROUND_COLOR, "yellow")
        )
        assertNull(FormatEngine.apply("<p>abcd</p>", 1, 2, FormatCommand.FONT_COLOR, ""), "空颜色 → null")
        assertNull(
            FormatEngine.apply("<p>abcd</p>", 1, 2, FormatCommand.FONT_COLOR, "\"><script>x"),
            "非法颜色 → null（防注入）"
        )
    }

    @Test
    fun formatterClearFormatRemovesTags() {
        // 中文选区的两端标签一起清（<B>/</B> 都算区间内）
        assertEquals(
            "<P>粗体普通</P>",
            FormatEngine.apply("<P><B>粗体</B>普通</P>", 0, 2, FormatCommand.CLEAR_FORMAT)
        )
        assertEquals(
            "<P>abc</P>",
            FormatEngine.apply("<P><SPAN class=highlight>abc</SPAN></P>", 0, 3, FormatCommand.CLEAR_FORMAT)
        )
        // 块级标签保留（只清行内）
        assertEquals(
            "<P>粗体</P>",
            FormatEngine.apply("<P><B>粗</B>体</P>", 0, 2, FormatCommand.CLEAR_FORMAT)
        )
        // 没有标签 → 原样
        assertEquals("abc", FormatEngine.apply("abc", 0, 3, FormatCommand.CLEAR_FORMAT))
        // REMOVE_SPAN 只去 SPAN，保留 B
        assertEquals(
            "<P><B>a</B>b</P>",
            FormatEngine.apply("<P><B><SPAN style=\"color:red\">a</SPAN></B>b</P>", 0, 1, FormatCommand.REMOVE_SPAN)
        )
    }

    @Test
    fun formatterBlockCommandsInsertBlockTags() {
        val h1 = FormatEngine.apply("<p>abc</p>", 0, 3, FormatCommand.HEADING_1)!!
        assertTrue(h1.contains("<H1>") && h1.contains("</H1>"), h1)
        assertEquals("abc", Extractor.stripTags(h1).trim())

        val h2 = FormatEngine.apply("abc", 0, 3, FormatCommand.HEADING_2)!!
        assertEquals("<H2>abc</H2>", h2)

        val align = FormatEngine.apply("<p>abc</p>", 0, 3, FormatCommand.ALIGN_CENTER)!!
        assertTrue(align.contains("<DIV ALIGN=center>") && align.contains("</DIV>"), align)

        val ul = FormatEngine.apply("abc", 0, 3, FormatCommand.BULLET_LIST)!!
        assertTrue(ul.contains("<UL>") && ul.contains("<LI>") && ul.contains("</UL>"), ul)

        val ol = FormatEngine.apply("abc", 0, 3, FormatCommand.NUMBER_LIST)!!
        assertTrue(ol.contains("<OL>") && ol.contains("<LI>"), ol)

        val para = FormatEngine.apply("hello", 0, 5, FormatCommand.PARAGRAPH)!!
        assertEquals("<P>hello</P>", para)

        // 缩进 / 反缩进
        val indented = FormatEngine.apply("abc", 0, 3, FormatCommand.INDENT)!!
        assertTrue(indented.contains("<DIV class=indent>"), indented)
        assertEquals("abc", FormatEngine.apply(indented, 0, 3, FormatCommand.OUTDENT))

        // 插入类
        val link = FormatEngine.apply("<p>abc</p>", 0, 3, FormatCommand.INSERT_LINK, "https://example.com")!!
        assertTrue(link.contains("<A HREF=\"https://example.com\">abc</A>"), link)
        assertTrue(FormatEngine.apply("<p>abc</p>", 1, 1, FormatCommand.INSERT_HR)!!.contains("<HR>"))
        assertTrue(
            FormatEngine.apply("<p>abc</p>", 1, 1, FormatCommand.INSERT_IMAGE, "a.png")!!
                .contains("<IMG SRC=\"a.png\">")
        )

        // 大小写
        assertEquals("ABC", FormatEngine.apply("abc", 0, 3, FormatCommand.CASE_UPPER))
        assertEquals("abc", FormatEngine.apply("ABC", 0, 3, FormatCommand.CASE_LOWER))
        assertEquals("Hello world. Foo", FormatEngine.apply("hello world. foo", 0, 16, FormatCommand.CASE_SENTENCE))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 格式化 → putBody 落盘 → 重读一致
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun formatThroughPutBodySurvivesReload() {
        val root = probe("J_EDIT_WRITE")
        val store = openStore(root)
        val formatter = HtmlFormatter(store)

        val body = store.body(7)
        assertEquals("AAA", Extractor.sliceChars(Extractor.stripTags(body), 0, 3))
        val plainBefore = Extractor.stripTags(body)

        // 走 Formatter 接口（读 store.body → FormatEngine）
        val formatted = assertNotNull(
            formatter.apply(FormatRequest(slot = 7, startChar = 0, endChar = 3, command = FormatCommand.BOLD)),
            "HtmlFormatter.apply(7, BOLD[0,3))"
        )
        assertTrue(formatted.startsWith("<B>AAA</B>"), formatted)
        assertEquals(plainBefore, Extractor.stripTags(formatted), "格式化不改变可见文本")

        // 落盘走 CollectionWriter.transaction { putBody }（阶段 2 会自动同步 .HTM）
        store.transaction { putBody(7, formatted) }

        assertEquals(formatted, store.body(7), "重读 == 返回值")
        assertEquals(Extractor.bodyToElementHtml(formatted), store.elementHtml(7), "elements/7.HTM 已同步")
        assertEquals(plainBefore, Extractor.stripTags(store.body(7)))

        // 再走一遍 HIGHLIGHT，验证 hasSpan 状态查询
        val hl = assertNotNull(
            formatter.apply(FormatRequest(7, 0, 3, FormatCommand.HIGHLIGHT))
        )
        store.transaction { putBody(7, hl) }
        assertEquals(hl, store.body(7))
        assertTrue(formatter.hasSpan(store.body(7), "highlight"))
        assertEquals(1, CollectionComponentEditor(store).components(7).size, "正文写入不改组件数")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 事务回滚
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun editorTransactionRollsBackOnException() {
        val root = probe("J_EDIT_ROLLBACK")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)
        val before = TestFx.snapshot(root)

        assertFailsWith<IllegalStateException> {
            ed.transaction {
                // 真的改了三处（组件字节 / Text 注册表 / .HTM），然后抛异常
                putCompon(compon() + ByteArray(16))
                text.addText("回滚测试", 2)
                writeFile("elements/2.HTM", "rollback".toByteArray(Charsets.UTF_8))
                throw IllegalStateException("boom")
            }
        }
        assertEquals(before, TestFx.snapshot(root), "块内抛异常 → 集合 SHA-256 一个字节都不能变")
        assertTrue(TestFx.leftovers(root).isEmpty(), "回滚后不能留下 .tmp/.bak")

        // 同一个事务里先做成功写入再抛异常，也必须整体回滚
        assertFailsWith<IllegalStateException> {
            ed.transaction {
                putCompon(compon().copyOf(compon().size + 100))
                throw IllegalStateException("commit 之前炸")
            }
        }
        assertEquals(before, TestFx.snapshot(root))
    }

    @Test
    fun collectionWriterTransactionStillRollsBack() {
        val root = probe("J_EDIT_ROLLBACK2")
        val store = openStore(root)
        val before = TestFx.snapshot(root)

        assertFailsWith<IllegalStateException> {
            store.transaction {
                putBody(7, "<P>不该留下</P>")
                putTitle(7, "不该改的标题")
                throw IllegalStateException("boom")
            }
        }
        assertEquals(before, TestFx.snapshot(root), "CollectionWriter.transaction 回滚")
        assertEquals(
            "AAA first paragraph \r\nBBB second paragraph\r\nCCC third paragraph\r\nsupermemo",
            store.body(7)
        )
    }

    @Test
    fun failedComponentApiLeavesCollectionUntouched() {
        val root = probe("J_EDIT_FAIL")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)
        val before = TestFx.snapshot(root)

        // 全部非法参数：返回失败值，且不写盘（内容没变 → 两阶段提交一个文件都不写）
        assertEquals(-1, ed.addHtmlComponent(0, "x"))
        assertEquals(-1, ed.addHtmlComponent(-3, "x"))
        assertFalse(ed.removeComponent(2, 99))
        assertFalse(ed.setComponentGeometry(2, 99, 1, 2, 3, 4))
        assertFalse(ed.setComponentHtml(2, 99, "x"))
        assertEquals(before, TestFx.snapshot(root))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  补充：组件类型 / 读接口的边界
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun componentInfoIsAPlainSnapshot() {
        val root = probe("J_EDIT_INFO")
        val store = openStore(root)
        val ed = CollectionComponentEditor(store)
        val list: List<ComponentInfo> = ed.components(4)
        assertEquals(2, list.size)
        assertEquals(list, ed.components(4), "纯快照，两次读一致")
        assertEquals(4, list[0].slot)
        assertEquals(1, list[1].position)
        assertEquals(0x1C0D, Compon.HTML)
        assertEquals(31, Compon.componentSize(Compon.HTML))
        assertEquals(28, Compon.componentSize(Compon.IMAGE))
    }
}

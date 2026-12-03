package com.supermemo.reader

import com.supermemo.core.FormatCommand
import com.supermemo.engine.Extractor
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  N 模块单测 ①：块级模型 / 行内标记 / 序列化 / 协议偏移
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 这一组不碰磁盘写入、不碰 Compose，只验证「所见即所得的数据层」：
 *   · 未改动的正文 → parse → serialize **字节级恒等**（真实 EXTEST 正文 + 各种 HTML 形态）
 *   · 改一块不碰别的块（别的块原文照存）
 *   · 行内标记随文本编辑平移；标签/中文/emoji 都保住
 *   · 块级增删 / 移动 / 改类型 / 拆分 / 合并后 HTML 结构正确
 *   · 块内选区 ↔ Extractor 协议偏移（码点）双向一致
 *   · 格式化走 `engine/Formatter.FormatEngine`（不是自己拼标签）
 */
class NReaderBlocksTest {

    private fun extestBody(slot: Int): String? {
        val fx = com.supermemo.data.TestFx
        if (!fx.available()) return null
        val store = com.supermemo.engine.CollectionStore.open(fx.extest.path) ?: return null
        return runCatching { store.body(slot) }.getOrNull()
    }

    // ── 1. 字节级往返 ───────────────────────────────────────────────────

    @Test
    fun sampleBodiesRoundTripByteIdentical() {
        val samples = mutableListOf(
            "AAA first paragraph \r\nBBB [...] paragraph\r\nCCC third paragraph",
            "<P>第一段</P>\r\n<P>第二段 <B>粗体</B> 与 <I>斜体</I></P>",
            "<H2>标题</H2>\r\n正文第一行\r\n正文第二行",
            "<BLOCKQUOTE><P>引用内容</P></BLOCKQUOTE>\r\n普通段落",
            "<UL>\r\n<LI>列表一</LI>\r\n<LI>列表二</LI>\r\n</UL>",
            "<OL>\r\n<LI>第一</LI>\r\n</OL>",
            "<PRE>a&lt;b\r\n第二行</PRE>",
            "行内 <A HREF=\"https://example.com/x?a=1&amp;b=2\">链接</A> 与 <SPAN class=extract>摘录</SPAN>",
            "实体 &amp; 与 emoji 😀 与中文",
            "<HR>",
            ""
        )
        // 真实集合的正文（EXTEST 是 SuperMemo 原版数据）
        for (slot in 1..11) {
            extestBody(slot)?.let { if (it.isNotEmpty()) samples.add(it) }
        }
        for (body in samples) {
            val doc = parseHtmlDoc(body)
            assertEquals(body, doc.serialize(), "字节级往返失败: ${body.take(60)}")
            // 再解析一次也稳定
            assertEquals(body, parseHtmlDoc(doc.serialize()).serialize(), "二次往返不稳定: ${body.take(60)}")
        }
    }

    @Test
    fun editingOneBlockKeepsOtherBlocksByteExact() {
        val body = "<P>第一段</P>\r\n第二段原文\r\n<P>第三段 <B>粗</B></P>"
        val doc = parseHtmlDoc(body)
        assertEquals(3, doc.blocks.size)
        val edited = doc.withText(1, "第二段改过了")
        val out = edited.serialize()
        assertTrue(out.startsWith("<P>第一段</P>\r\n"), "前一块必须原文照存: $out")
        assertTrue(out.endsWith("<P>第三段 <B>粗</B></P>"), "后一块必须原文照存: $out")
        assertTrue(out.contains("第二段改过了"))
        // 未改的块 raw 依然是原文
        assertEquals("<P>第一段</P>", edited.blocks[0].raw)
        assertEquals("<P>第三段 <B>粗</B></P>", edited.blocks[2].raw)
    }

    // ── 2. 中文 + 行内标签 ──────────────────────────────────────────────

    @Test
    fun chineseAndInlineTagsSurviveEditing() {
        val body = "<P>中文 <B>粗体</B> 与 <SPAN class=highlight>高亮</SPAN></P>"
        val doc = parseHtmlDoc(body)
        assertEquals("中文 粗体 与 高亮", doc.blocks[0].inline.text)
        val bold = doc.blocks[0].inline.marksOf(MarkKind.BOLD).single()
        assertEquals(Mark(MarkKind.BOLD, 3, 5), bold)
        assertTrue(doc.blocks[0].inline.marksOf(MarkKind.HIGHLIGHT).isNotEmpty())

        // 在段首插入「前缀」：标记整体右移
        val edited = doc.withText(0, "前缀：" + doc.blocks[0].inline.text)
        val out = edited.serialize()
        assertTrue(out.contains("<B>粗体</B>"), "粗体标签丢了: $out")
        assertTrue(out.contains("<SPAN class=highlight>高亮</SPAN>"), "高亮标签丢了: $out")
        assertEquals("前缀：中文 粗体 与 高亮", parseHtmlDoc(out).blocks[0].inline.text)
    }

    @Test
    fun emojiAndExtractMarkerRoundTrip() {
        val body = "<P>甲😀乙 <SPAN class=extract>摘录句</SPAN></P>"
        val doc = parseHtmlDoc(body)
        val inline = doc.blocks[0].inline
        assertEquals("甲😀乙 摘录句", inline.text)
        assertEquals(1, inline.marksOf(MarkKind.EXTRACT).size)

        val out = doc.withText(0, inline.text + "！").serialize()
        assertTrue(out.contains("<SPAN class=extract>摘录句</SPAN>"), "摘录标记丢了: $out")
        // 摘录标记区间必须仍盖住「摘录句」
        val re = parseHtmlDoc(out).blocks[0].inline
        val m = re.marksOf(MarkKind.EXTRACT).single()
        assertEquals("摘录句", re.text.substring(m.start, m.end))
    }

    @Test
    fun inlineEditAdjustsMarksForInsertDeleteReplace() {
        // 粗体覆盖 [2,4)，等价于 "abcd" 里的 "cd"
        val base = InlineText("abcd", listOf(Mark(MarkKind.BOLD, 2, 4)))
        // 中间插入（在粗体区间**起点之前**插入的字符不属于粗体，与 Android Spannable 一致）
        val ins = base.edit("abXcd")
        assertEquals(
            "cd",
            ins.text.substring(ins.marksOf(MarkKind.BOLD).single().start, ins.marksOf(MarkKind.BOLD).single().end)
        )
        // 删除粗体前一个字符
        val del = base.edit("acd")
        val dm = del.marksOf(MarkKind.BOLD).single()
        assertEquals("cd", del.text.substring(dm.start, dm.end))
        // 整体替换
        val rep = base.edit("中文")
        assertTrue(rep.marks.isEmpty() || rep.marks.all { it.end <= rep.text.length })
        // 末尾追加不改变原区间
        val app = base.edit("abcdX")
        val am = app.marksOf(MarkKind.BOLD).single()
        assertEquals("cd", app.text.substring(am.start, am.end))
    }

    // ── 3. 块级增删 / 移动 / 改类型 ─────────────────────────────────────

    @Test
    fun insertDeleteMoveChangeKindProduceValidStructure() {
        val doc = parseHtmlDoc("第一段\r\n第二段\r\n第三段")
        assertEquals(3, doc.blocks.size)

        val inserted = doc.insertBlock(0, BlockKind.PARAGRAPH)
        assertEquals(4, inserted.blocks.size)
        assertEquals("第一段", inserted.blocks[0].inline.text)
        assertEquals("", inserted.blocks[1].inline.text)
        assertEquals("第二段", inserted.blocks[2].inline.text)

        val deleted = inserted.deleteBlock(1)
        assertEquals("第一段\r\n第二段\r\n第三段", deleted.serialize())

        val moved = doc.moveBlock(2, -1)
        assertEquals(
            listOf("第一段", "第三段", "第二段"),
            moved.blocks.map { it.inline.text }
        )

        val heading = doc.changeKind(0, BlockKind.HEADING, 2)
        assertTrue(heading.serialize().startsWith("<H2>第一段</H2>"), heading.serialize())
        val list = doc.changeKind(1, BlockKind.LIST, ordered = true)
        val listHtml = list.serialize()
        assertTrue(listHtml.contains("<OL>"), listHtml)
        assertTrue(listHtml.contains("<LI>第二段</LI>"), listHtml)
        val pre = doc.changeKind(0, BlockKind.CODE)
        assertTrue(pre.serialize().contains("<PRE>第一段</PRE>"), pre.serialize())
    }

    @Test
    fun splitAndMergeAreInverseForPlainParagraph() {
        val doc = parseHtmlDoc("前半后半")
        val split = doc.splitBlock(0, 2)
        assertEquals(2, split.blocks.size)
        assertEquals("前半", split.blocks[0].inline.text)
        assertEquals("后半", split.blocks[1].inline.text)
        assertTrue(split.serialize().contains("\r\n"))

        val merged = split.mergeWithPrevious(1)
        assertNotNull(merged)
        val (back, caret) = merged
        assertEquals(1, back.blocks.size)
        assertEquals("前半后半", back.blocks[0].inline.text)
        assertEquals(2, caret)
    }

    @Test
    fun headingSplitProducesParagraphBlock() {
        val doc = parseHtmlDoc("<H2>标题正文</H2>")
        val split = doc.splitBlock(0, 2)
        assertEquals(BlockKind.HEADING, split.blocks[0].kind)
        assertEquals(BlockKind.PARAGRAPH, split.blocks[1].kind)
        assertEquals("标题", split.blocks[0].inline.text)
        assertEquals("正文", split.blocks[1].inline.text)
    }

    @Test
    fun listBlockItemsAreEditable() {
        val doc = parseHtmlDoc("<UL>\r\n<LI>一</LI>\r\n<LI>二</LI>\r\n</UL>")
        val b = doc.blocks[0]
        assertEquals(BlockKind.LIST, b.kind)
        assertEquals(listOf("一", "二"), b.items.map { it.text })

        val edited = doc.setListItemText(0, 1, "二改")
        assertTrue(edited.serialize().contains("<LI>二改</LI>"), edited.serialize())
        val added = edited.addListItem(0)
        assertEquals(3, added.blocks[0].items.size)
        val removed = added.removeListItem(0, 0)
        assertEquals(2, removed.blocks[0].items.size)
    }

    @Test
    fun rawContainersArePreservedAndExplicitlyConvertible() {
        val body = "<TABLE><TR><TD>甲</TD><TD>乙</TD></TR></TABLE>\r\n正文"
        val doc = parseHtmlDoc(body)
        assertEquals(BlockKind.RAW, doc.blocks[0].kind)
        assertTrue(!doc.blocks[0].isEditable)
        assertEquals(body, doc.serialize(), "RAW 块必须原文照存")

        val converted = doc.convertRawToParagraph(0)
        assertEquals(BlockKind.PARAGRAPH, converted.blocks[0].kind)
        // 表格单元格之间保留一个换行（与 stripTags 的块边界口径一致）
        assertEquals("甲\n乙", converted.blocks[0].inline.text)
        assertTrue(!converted.serialize().contains("<TABLE>"))
    }

    // ── 4. 协议偏移（Extractor 码点） ──────────────────────────────────

    @Test
    fun protocolOffsetsMatchExtractorForPlainAndTaggedBodies() {
        val bodies = listOf(
            "AAA first paragraph \r\nBBB second paragraph",
            "<P>AAA</P>\r\n<P>BBB</P>",
            "中文第一行\r\n中文第二行"
        )
        for (body in bodies) {
            val doc = parseHtmlDoc(body)
            val starts = doc.protocolStarts()
            val total = Extractor.visibleLength(body)
            assertEquals(total, doc.protocolLength(), "总长必须等于 stripTags 的码点数: $body")
            var acc = Extractor.visibleLength(doc.leading)
            for ((i, b) in doc.blocks.withIndex()) {
                acc += Extractor.visibleLength(b.sepBefore)
                assertEquals(acc, starts[i], "块 $i 的协议起点不对（正文 $body）")
                // 块首/块尾的协议偏移必须与块内文本下标 0/length 对应
                assertEquals(starts[i], doc.protocolOf(i, 0), "块 $i 起始偏移不对")
                assertEquals(
                    starts[i] + Extractor.visibleLength(renderBlock(b)),
                    doc.protocolOf(i, b.inline.text.length),
                    "块 $i 结束偏移不对（正文 $body）"
                )
                acc += Extractor.visibleLength(renderBlock(b))
            }
            assertEquals(total, acc + Extractor.visibleLength(doc.trailing), "尾部偏移不对（正文 $body）")
        }
    }

    @Test
    fun locateProtocolRoundTripsToBlockAndTextIndex() {
        val doc = parseHtmlDoc("AAA\r\nBBB\r\n中文")
        val starts = doc.protocolStarts()
        assertEquals(0, starts[0])
        assertEquals(5, starts[1], "AAA(3) + CRLF(2)")
        val hit = doc.locateProtocol(5)
        assertNotNull(hit)
        assertEquals(1, hit.blockIndex)
        assertEquals(0, hit.textIndex)
        // 块内每个位置往返
        for (i in doc.blocks.indices) {
            val text = doc.blocks[i].inline.text
            for (txtIdx in 0..text.length) {
                val proto = doc.protocolOf(i, txtIdx)
                val back = doc.locateProtocol(proto)
                assertNotNull(back)
                assertEquals(i, back.blockIndex, "协议偏移 $proto 应回到块 $i")
                assertEquals(txtIdx, back.textIndex, "块 $i 文本下标 $txtIdx 往返失败")
            }
        }
    }

    @Test
    fun sourceLocatorFindsBlockAndLink() {
        val body = "第一段\r\n含 <A HREF=\"https://example.com/x\">链接文字</A> 的段落"
        val doc = parseHtmlDoc(body)
        // 用块坐标算出协议偏移，再交给 SourceLocator
        val idx = 1
        val localStart = doc.blocks[idx].inline.text.indexOf("链接文字")
        assertTrue(localStart >= 0)
        val protoStart = doc.protocolOf(idx, localStart)
        val loc = SourceLocator.locate(doc, protoStart, protoStart + 4)
        assertNotNull(loc)
        assertEquals(idx, loc.blockIndex)
        assertEquals("链接文字", loc.text)
        assertEquals("https://example.com/x", loc.href)
        assertTrue(loc.describe().contains("第 2 块"))
    }

    // ── 5. 格式化复用 FormatEngine ─────────────────────────────────────

    @Test
    fun boldViaFormatEngineKeepsTextAndAddsSemanticTag() {
        val doc = parseHtmlDoc("中文粗体测试")
        val out = doc.applyFormat(0, 2, 4, FormatCommand.BOLD)
        assertNotNull(out)
        val html = out.serialize()
        assertTrue(html.contains("<B>粗体</B>"), "期望 <B>粗体</B>，实际: $html")
        assertEquals("中文粗体测试", stripTags(html))
        // 再切换回来（工具条的 B 是 toggle）
        val back = out.toggleMark(0, MarkKind.BOLD, 2, 4)
        assertEquals("中文粗体测试", stripTags(back.serialize()))
        assertTrue(!back.serialize().contains("<B>"))
    }

    @Test
    fun highlightViaFormatEngineUsesSharedMarkerForm() {
        val doc = parseHtmlDoc("<P>高亮这一段</P>")
        val out = doc.applyFormat(0, 2, 4, FormatCommand.HIGHLIGHT)
        assertNotNull(out)
        assertTrue(
            out.serialize().contains("<SPAN class=highlight>这一</SPAN>"),
            "高亮形态必须与 putHighlight 一致: ${out.serialize()}"
        )
    }

    @Test
    fun italicOnWrappedBlockKeepsWrapper() {
        val doc = parseHtmlDoc("<H2>标题斜体</H2>")
        val out = doc.applyFormat(0, 2, 4, FormatCommand.ITALIC)
        assertNotNull(out)
        val html = out.serialize()
        assertTrue(html.startsWith("<H2>"), html)
        assertTrue(html.endsWith("</H2>"), html)
        assertTrue(html.contains("<I>斜体</I>"), html)
    }

    // ── 6. 行内序列化器：重叠区间不产生坏 HTML ──────────────────────────

    @Test
    fun overlappingMarksSerializeToWellFormedHtml() {
        val inline = InlineText(
            "abcdef",
            listOf(
                Mark(MarkKind.BOLD, 0, 4),
                Mark(MarkKind.ITALIC, 2, 6)
            )
        )
        val html = serializeInlineHtml(inline)
        // 重新解析必须得到同样的文本与标记覆盖
        val re = parseInlineHtml(html)
        assertEquals("abcdef", re.text)
        assertTrue(re.covers(MarkKind.BOLD, 0, 4), "粗体覆盖丢了: $html")
        assertTrue(re.covers(MarkKind.ITALIC, 2, 6), "斜体覆盖丢了: $html")
    }

    @Test
    fun unknownInlineTagsArePreservedAsRawMarks() {
        val inline = parseInlineHtml("前 <FONT color=\"#ff0000\">红</FONT> 后")
        assertEquals("前 红 后", inline.text)
        val raw = inline.marksOf(MarkKind.RAW).single()
        assertTrue(raw.arg.contains("FONT"))
        val html = serializeInlineHtml(inline)
        // 未知标签原文照存（闭标签保留原始大小写）
        assertTrue(html.contains("<FONT color=\"#ff0000\">红</FONT>"), html)
    }

    // ── 7. 真实集合：正文解析后不改一个字节 ─────────────────────────────

    @Test
    fun realExtestBodiesAreByteStable() {
        assumeTrue("EXTEST not found", com.supermemo.data.TestFx.available())
        val store = com.supermemo.engine.CollectionStore.open(com.supermemo.data.TestFx.extest.path)
        assertNotNull(store)
        var checked = 0
        for (slot in 1..11) {
            val body = runCatching { store!!.body(slot) }.getOrNull() ?: continue
            if (body.isEmpty()) continue
            assertEquals(body, parseHtmlDoc(body).serialize(), "EXTEST slot $slot 正文往返不稳定")
            checked++
        }
        assertTrue(checked >= 3, "至少应检查 3 个正文，实际 $checked")
    }

    @Test
    fun blankAndWhitespaceBodiesStayBlank() {
        for (body in listOf("", "   ", "\r\n", "\r\n\r\n  ")) {
            assertEquals(body, parseHtmlDoc(body).serialize(), "空白正文往返失败: ${body.length}")
        }
        assertTrue(parseHtmlDoc("").blocks.isEmpty())
    }

    /** 供调试：把 HTM 快照里的段落表也顺手验证一下（不写盘）。 */
    @Test
    fun elementHtmlSnapshotIsParseableHtml() {
        assumeTrue("EXTEST not found", com.supermemo.data.TestFx.available())
        val fx = com.supermemo.data.TestFx
        val file = File(fx.extest, "elements${File.separator}2.HTM")
        assumeTrue("elements/2.HTM missing", file.isFile)
        val html = file.readText(Charsets.UTF_8)
        assertTrue(html.contains("<P>"), "HTM 快照应包含段落标签: $html")
        val doc = parseHtmlDoc(html)
        assertEquals(html, doc.serialize())
    }
}

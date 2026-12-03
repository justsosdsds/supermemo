package com.supermemo.engine

import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.data.TestFx
import com.supermemo.ui.tools.AlignEngine
import com.supermemo.ui.tools.CompSizeEngine
import com.supermemo.ui.tools.EmlParser
import com.supermemo.ui.tools.ImageDownModel
import com.supermemo.ui.tools.ImageSizeEngine
import com.supermemo.ui.tools.LayoutStore
import com.supermemo.ui.tools.MailImport
import com.supermemo.ui.tools.TextImport
import com.supermemo.ui.tools.TextImportEngine
import com.supermemo.ui.tools.TileEngine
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
 * 阶段 4 · Q 模块（脚本编辑器 / 分析 / 导入 / 小工具）的测试。
 *
 * 纯内存的解析/几何/分析用假数据源；碰盘的地方一律在 `C:\sm19probe\kt_runs\`
 * 的 EXTEST 副本上做（[TestFx.freshProbe]），绝不写 `C:\supermemo\systems\`。
 */
class ToolsTest {

    // ══════════════════════════════════════════════════════════════════════
    //  1. 脚本引擎
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun scriptVariablesSubstitute() {
        val r = ScriptEngine.execute(
            """
            Set ${'$'}who = "World"
            Message Hello ${'$'}who
            """.trimIndent()
        )
        assertTrue(r.ok, "errors=${r.errors}")
        assertEquals("Hello World", r.previewText())
        assertEquals("World", r.variables["who"])
    }

    @Test
    fun scriptIfElseBranches() {
        val big = ScriptEngine.execute(
            """
            Set ${'$'}n = 2
            If ${'$'}n > 1
              Message big
            Else
              Message small
            EndIf
            """.trimIndent()
        )
        assertTrue(big.ok, "errors=${big.errors}")
        assertEquals("big", big.previewText())

        val small = ScriptEngine.execute(
            """
            Set ${'$'}n = 0
            If ${'$'}n > 1
              Message big
            Else
              Message small
            EndIf
            """.trimIndent()
        )
        assertTrue(small.ok, "errors=${small.errors}")
        assertEquals("small", small.previewText())
    }

    @Test
    fun scriptWhileAndForLoops() {
        val w = ScriptEngine.execute(
            """
            Set ${'$'}i = 0
            While ${'$'}i < 3
              Message line
              Set ${'$'}i = ${'$'}i + 1
            EndWhile
            """.trimIndent()
        )
        assertTrue(w.ok, "errors=${w.errors}")
        assertEquals(3, w.outputs.size, w.previewText())
        assertEquals("line\nline\nline", w.previewText())

        val f = ScriptEngine.execute(
            """
            For ${'$'}i = 1 To 3
              TextOut 1 第${'$'}i行
            Next
            """.trimIndent()
        )
        assertTrue(f.ok, "errors=${f.errors}")
        assertEquals(3, f.outputs.size, f.previewText())
        assertTrue(f.outputs[0].text.contains("第1行"), f.outputs[0].text)
    }

    @Test
    fun scriptPlaceholdersExpandFromElement() {
        val e = ElementView(
            slot = 7, type = ElementType.ITEM, state = 1,
            title = "Capital of France", body = "<P>Paris</P>",
            reps = 3, interval = 10, af = 2.5, lastRep = 45900.0, nextRep = 45910.0,
            forgettingIndex = 10, ordinal = 10007.0, isRetired = false
        )
        val ctx = ScriptEngine.forElement(e, todayDayIndex = 11, source = "Wikipedia")
        val r = ScriptEngine.execute("Message %Title% / %Source% / %Slot% / %BodyText%", ctx)
        assertTrue(r.ok, "errors=${r.errors}")
        assertEquals("Capital of France / Wikipedia / 7 / Paris", r.previewText())

        val unknown = ScriptEngine.execute("Message %NoSuchField%", ctx)
        assertTrue(unknown.ok)
        assertEquals("%NoSuchField%", unknown.previewText())
        assertTrue(unknown.warnings.any { it.message.contains("NoSuchField") })
    }

    @Test
    fun scriptUnsupportedSyntaxIsReported() {
        val unknownCommand = ScriptEngine.parse("Frobnicate 1 2 3")
        assertFalse(unknownCommand.ok)
        assertTrue(
            unknownCommand.errors.any { it.message.contains("不支持的命令") },
            unknownCommand.errors.toString()
        )

        val noArgWithArg = ScriptEngine.parse("Dismiss everything")
        assertFalse(noArgWithArg.ok, "Dismiss 是原版无参命令")

        val missingEndIf = ScriptEngine.parse("If 1\nMessage x")
        assertFalse(missingEndIf.ok)

        val pascal = ScriptEngine.parse("begin\n  writeln('x');\nend")
        assertFalse(pascal.ok, "Pascal 片段不支持")

        // 语法错时 execute 不执行
        val r = ScriptEngine.execute("Frobnicate")
        assertFalse(r.ok)
        assertEquals(0, r.outputs.size)
    }

    @Test
    fun scriptGotoLabelWorks() {
        val r2 = ScriptEngine.execute(
            """
            Set ${'$'}n = 0
            Label top
            Set ${'$'}n = ${'$'}n + 1
            Message ${'$'}n
            If ${'$'}n < 2
              Goto top
            EndIf
            """.trimIndent()
        )
        assertTrue(r2.ok, "errors=${r2.errors}")
        assertEquals("1\n2", r2.previewText())
    }

    @Test
    fun scriptStepLimitStopsEndlessLoop() {
        val r = ScriptEngine.execute(
            """
            Label again
            Goto again
            """.trimIndent(),
            ScriptEngine.ScriptContext(maxSteps = 500)
        )
        assertFalse(r.ok)
        assertEquals(0, r.outputs.size)
        assertTrue(r.errors.isNotEmpty())
        assertTrue(r.stoppedReason.contains("步数") || r.stoppedReason.contains("死循环"))
    }

    @Test
    fun scriptCommandTableMatchesOriginalEditor() {
        // 原版 uScriptEditor 右键菜单 32 条命令 + ';' 注释 = 33 项
        assertEquals(33, ScriptEngine.commands.size, ScriptEngine.commands.joinToString { it.name })
        val names = ScriptEngine.commands.map { it.name }.toSet()
        for (required in listOf(
            "Element", "Goto", "Label", "Message", "Mailto", "URL", "Dismiss", "Learn",
            "Frame", "Play", "Start", "Stop", "UPlay", "Wait", "WaitFrame", "Display",
            "Font", "Hide", "Move", "Show", "TextOut", "Toggle", "Translate", "Level",
            "Mode", "Status", "Tips", "DragMatchM", "DragMatchS", "DragTextMode",
            "HitTest", "WaitGrade", ";"
        )) {
            assertTrue(required in names, "缺少原版命令 $required")
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 分析引擎（内存数据源）
    // ══════════════════════════════════════════════════════════════════════

    private class FakeSource(
        val elems: MutableMap<Int, ElementView> = linkedMapOf(),
        val parents: MutableMap<Int, Int> = linkedMapOf(),
        val kids: MutableMap<Int, List<Int>> = linkedMapOf(),
        val deadRows: Set<Int> = emptySet(),
        var rows: Int = 0,
        var queue: List<Int> = emptyList(),
        var today: Int = 0,
        var historyRows: Int = 0,
        val childrenField: MutableMap<Int, Int> = mutableMapOf(),
        val descField: MutableMap<Int, Int> = mutableMapOf(),
        val histRowOf: MutableMap<Int, Int> = mutableMapOf()
    ) : Analysis.AnalysisSource {
        override val root: String = "fake"
        override fun liveSlots(): List<Int> = elems.keys.sorted()
        override fun element(slot: Int): ElementView? = elems[slot]
        override fun queue(): List<Int> = queue
        override fun childrenOf(slot: Int): List<Int> =
            kids[slot] ?: elems.keys.filter { parents[it] == slot }.sorted()

        override fun parentOf(row: Int): Int = parents[row] ?: 0
        override fun firstChildOf(row: Int): Int = (kids[row] ?: emptyList()).firstOrNull() ?: 0
        override fun nextSiblingOf(row: Int): Int {
            val p = parents[row] ?: return 0
            val list = kids[p] ?: return 0
            val i = list.indexOf(row)
            return if (i >= 0 && i + 1 < list.size) list[i + 1] else 0
        }

        override fun childCountField(row: Int): Int =
            childrenField[row] ?: (kids[row]?.size ?: 0)

        override fun descendantCountField(row: Int): Int = descField[row] ?: 0
        override fun contentsRows(): Int = rows
        override fun isDeadRow(row: Int): Boolean = row in deadRows
        override fun historyRowOf(slot: Int): Int = histRowOf[slot] ?: 0
        override fun historyRowCount(): Int = historyRows
        override fun todayDayIndex(): Int = today
        override fun dayZero(): Double = 45900.0
        override fun statsSeries(name: String): List<Int> = emptyList()
    }

    private fun view(
        slot: Int,
        type: Int = ElementType.TOPIC,
        title: String = "e$slot",
        body: String = "",
        reps: Int = 0,
        interval: Int = 0,
        lastRep: Double = 45900.0,
        retired: Boolean = false
    ): ElementView = ElementView(
        slot = slot, type = type, state = if (retired) 2 else 1, title = title, body = body,
        reps = reps, interval = interval, af = 1.2, lastRep = lastRep,
        nextRep = lastRep + interval, forgettingIndex = 10, ordinal = 10000.0 + slot,
        isRetired = retired
    )

    @Test
    fun analysisFindsTwoIdenticalBodies() {
        val body = "<P>This is exactly the same paragraph of text used twice in the collection.</P>"
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT, title = "root"),
                2 to view(2, body = body),
                3 to view(3, body = body)
            ),
            parents = linkedMapOf(1 to 0, 2 to 1, 3 to 1),
            kids = linkedMapOf(1 to listOf(2, 3)),
            rows = 3,
            queue = listOf(1, 2, 3)
        )
        val rep = Analysis.analyze(src)
        assertTrue(rep.duplicates.any { it.slots == listOf(2, 3) && it.exact },
            "duplicates=${rep.duplicates}")
        assertTrue(rep.issues.any { it.kind == Analysis.Kind.DUPLICATE && it.slots.contains(2) })
        assertEquals(1, rep.count(Analysis.Kind.DUPLICATE))
    }

    @Test
    fun analysisFindsOrphanElement() {
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT, title = "root"),
                2 to view(2, title = "child"),
                9 to view(9, title = "orphan")
            ),
            parents = linkedMapOf(1 to 0, 2 to 1),
            kids = linkedMapOf(1 to listOf(2)),
            rows = 2,                       // 槽位 9 在 contents.dat 里没有行
            queue = listOf(1, 2)            // 也不在队列里
        )
        val rep = Analysis.analyze(src)
        val orphans = rep.issues.filter { it.kind == Analysis.Kind.ORPHAN }
        assertEquals(1, orphans.size, rep.issues.toString())
        assertEquals(9, orphans[0].jumpSlot)
        assertTrue(orphans[0].severity == Analysis.Severity.WARNING)
    }

    @Test
    fun analysisFindsContentsCycle() {
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT, title = "root"),
                2 to view(2, title = "a"),
                3 to view(3, title = "b")
            ),
            parents = linkedMapOf(1 to 0, 2 to 3, 3 to 2),   // 2 ↔ 3 成环
            kids = linkedMapOf(1 to emptyList(), 2 to listOf(3), 3 to listOf(2)),
            rows = 3,
            queue = listOf(1, 2, 3)
        )
        val rep = Analysis.analyze(src)
        val cycles = rep.issues.filter {
            it.kind == Analysis.Kind.STRUCTURE && it.title.contains("成环")
        }
        assertTrue(cycles.isNotEmpty(), rep.issues.toString())
        assertTrue(cycles.any { it.severity == Analysis.Severity.ERROR })
        assertTrue(cycles.any { it.slots.contains(2) && it.slots.contains(3) })
    }

    @Test
    fun analysisFindsCountMismatchAndHistoryOverflow() {
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT),
                2 to view(2, interval = 5, reps = 2)
            ),
            parents = linkedMapOf(1 to 0, 2 to 1),
            kids = linkedMapOf(1 to listOf(2)),
            rows = 2,
            queue = listOf(1, 2),
            childrenField = mutableMapOf(1 to 7),        // 实际 1 个，字段说 7
            descField = mutableMapOf(1 to 99),           // 实际 1 个，字段说 99
            historyRows = 3,
            histRowOf = mutableMapOf(2 to 12)            // 越界
        )
        val rep = Analysis.analyze(src)
        assertTrue(rep.issues.any { it.title.contains("children 计数不符") }, rep.issues.toString())
        assertTrue(rep.issues.any { it.title.contains("子孙计数不符") })
        assertTrue(rep.issues.any { it.title.contains("历史行号越界") })
        assertEquals(2, rep.stats.afHistogram.sum())
        assertEquals(21, rep.stats.recallCurve.size)
    }

    @Test
    fun analysisFindsStaleTopics() {
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT),
                2 to view(2, lastRep = 46000.0, interval = 30, reps = 2),   // 10 天前
                3 to view(3, lastRep = 45800.0, interval = 30, reps = 2)    // 210 天前
            ),
            parents = linkedMapOf(1 to 0, 2 to 1, 3 to 1),
            kids = linkedMapOf(1 to listOf(2, 3)),
            rows = 3,
            queue = listOf(1, 2, 3),
            today = 110
        )
        val rep = Analysis.analyze(src, Analysis.Options(staleDays = 60))
        val stale = rep.issues.filter { it.kind == Analysis.Kind.STALE }
        assertEquals(1, stale.size, rep.issues.toString())
        assertEquals(3, stale[0].jumpSlot)
    }

    @Test
    fun analysisExportsTextAndCsv() {
        val src = FakeSource(
            elems = linkedMapOf(
                1 to view(1, type = ElementType.CONCEPT),
                2 to view(2, body = "<P>duplicate body long enough to be reported by analysis</P>"),
                3 to view(3, body = "<P>duplicate body long enough to be reported by analysis</P>")
            ),
            parents = linkedMapOf(1 to 0, 2 to 1, 3 to 1),
            kids = linkedMapOf(1 to listOf(2, 3)),
            rows = 3,
            queue = listOf(1, 2, 3)
        )
        val rep = Analysis.analyze(src)
        val dir = File(System.getProperty("java.io.tmpdir"), "sm19_analysis_${System.nanoTime()}")
        assertNull(Analysis.exportText(rep, File(dir, "report.txt").path))
        assertNull(Analysis.exportCsv(rep, File(dir, "report.csv").path))
        val txt = File(dir, "report.txt").readText(Charsets.UTF_8)
        assertTrue(txt.contains("[duplicates]"))
        assertTrue(txt.contains("[af_histogram]"))
        val csv = File(dir, "report.csv").readText(Charsets.UTF_8)
        assertTrue(csv.contains("[repetition_histogram]"))
        dir.deleteRecursively()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 真集合：分析冒烟 + 事务回滚
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun analysisRunsOnRealCollectionCopy() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.freshProbe("KT_Q_ANALYSIS")
        val store = CollectionStore.open(root.path)
        assertNotNull(store, "open ${root.path}")
        val rep = Analysis.analyze(store)
        assertTrue(rep.stats.live > 0, "live=${rep.stats.live}")
        assertTrue(rep.stats.topics + rep.stats.items > 0)
        // EXTEST 已知有死行；这里只要求不崩、能给出结构结论
        val text = rep.toText()
        assertTrue(text.contains("[duplicates]"))
        assertTrue(text.contains("[af_histogram]"))
    }

    @Test
    fun transactionRollsBackWhenBlockThrows() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.freshProbe("KT_Q_ROLLBACK")
        val before = TestFx.snapshot(root)
        val store = CollectionStore.open(root.path)
        assertNotNull(store, "open ${root.path}")
        val liveBefore = store.allSlots().size

        assertFailsWith<IllegalStateException> {
            store.transaction {
                createElement(parentSlot = 1, type = ElementType.ITEM, title = "rollback", body = "<P>x</P>")
                throw IllegalStateException("故意失败，必须回滚")
            }
        }
        val after = TestFx.snapshot(root)
        assertEquals(before, after, "事务抛异常后磁盘必须一个字节都不变")
        assertEquals(liveBefore, store.allSlots().size)
        assertTrue(TestFx.leftovers(root).isEmpty(), "不应留下 .tmp/.bak")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 邮件导入（.eml）
    // ══════════════════════════════════════════════════════════════════════

    private fun sampleEml(): ByteArray = (
        "Subject: Test subject\r\n" +
            "From: sender@example.com\r\n" +
            "To: receiver@example.com\r\n" +
            "Date: Mon, 01 Jan 2024 10:00:00 +0800\r\n" +
            "Content-Type: text/plain; charset=utf-8\r\n" +
            "Content-Transfer-Encoding: quoted-printable\r\n" +
            "\r\n" +
            "Hello=2C world!\r\n" +
            "This is the body.\r\n"
        ).toByteArray(Charsets.UTF_8)

    @Test
    fun emlParsesHeadersAndBody() {
        val parsed = EmlParser.parse(sampleEml(), "fallback-name")
        assertNull(parsed.error)
        val m = parsed.message
        assertNotNull(m)
        assertEquals("Test subject", m.subject)
        assertEquals("sender@example.com", m.from)
        assertEquals("receiver@example.com", m.to)
        assertTrue(m.body.contains("Hello, world!"), m.body)
        assertTrue(m.body.contains("This is the body."), m.body)
    }

    @Test
    fun emlDecodesRfc2047AndMultipart() {
        val raw = (
            "Subject: =?UTF-8?B?5L2g5aW9?=\r\n" +
                "From: =?UTF-8?Q?Andr=C3=A9?= <a@b.c>\r\n" +
                "Content-Type: multipart/alternative; boundary=\"XYZ\"\r\n" +
                "\r\n" +
                "--XYZ\r\n" +
                "Content-Type: text/plain; charset=utf-8\r\n" +
                "\r\n" +
                "plain body wins\r\n" +
                "--XYZ\r\n" +
                "Content-Type: text/html; charset=utf-8\r\n" +
                "\r\n" +
                "<HTML><BODY><P>html body</P></BODY></HTML>\r\n" +
                "--XYZ--\r\n"
            ).toByteArray(Charsets.UTF_8)
        val m = EmlParser.parse(raw, "fallback").message
        assertNotNull(m)
        assertEquals("你好", m.subject)
        assertTrue(m.from.contains("André"), m.from)
        assertEquals("plain body wins", m.body)
    }

    @Test
    fun emlRejectsOutlookMsg() {
        val ole2 = byteArrayOf(
            0xD0.toByte(), 0xCF.toByte(), 0x11, 0xE0.toByte(),
            0xA1.toByte(), 0xB1.toByte(), 0x1A, 0xE1.toByte(),
            0, 0, 0, 0
        )
        val parsed = EmlParser.parse(ole2, "x")
        assertNull(parsed.message)
        assertTrue(parsed.error!!.contains(".msg"))
        assertTrue(parsed.error.contains("OLE2"))
    }

    @Test
    fun mailImportCreatesElementWithSubjectAsTitle() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.freshProbe("KT_Q_MAIL")
        val store = CollectionStore.open(root.path)
        assertNotNull(store, "open ${root.path}")

        val mailDir = File(System.getProperty("java.io.tmpdir"), "sm19_mail_${System.nanoTime()}")
        mailDir.mkdirs()
        val eml = File(mailDir, "mail1.eml")
        eml.writeBytes(sampleEml())

        val items = MailImport.scanFolder(mailDir)
        assertEquals(1, items.size)
        val item = items[0]
        assertNull(item.error)
        assertEquals("Test subject", item.subject)

        val archive = File(mailDir, "archive")
        val r = MailImport.importOne(store, item, 1, archive)
        assertTrue(r.ok, r.messages.toString())
        assertTrue(r.slot > 0)
        assertEquals("Test subject", store.title(r.slot))
        val body = store.body(r.slot)
        assertTrue(body.contains("This is the body."), body)
        assertTrue(body.contains("Subject:"), body)
        assertTrue(!eml.exists(), "导入后应移进 archive")
        assertTrue(File(archive, "mail1.eml").isFile)

        // .msg 明确拒绝
        val msg = File(mailDir, "bad.msg")
        msg.writeBytes(
            byteArrayOf(0xD0.toByte(), 0xCF.toByte(), 0x11, 0xE0.toByte(),
                0xA1.toByte(), 0xB1.toByte(), 0x1A, 0xE1.toByte(), 0, 0)
        )
        val badItem = MailImport.scanFolder(mailDir).first { it.file.name == "bad.msg" }
        assertNotNull(badItem.error)
        val bad = MailImport.importOne(store, badItem, 1)
        assertFalse(bad.ok)

        mailDir.deleteRecursively()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. 文本导入
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun textImportParsesQaRecordsAndUtf8() {
        val options = TextImport.Options(
            encoding = TextImport.Encoding.AUTO,
            delimiter = TextImport.Delimiter.BLANK_LINE,
            titleSource = TextImport.TitleSource.QUESTION,
            makeTopic = false
        )
        val records = TextImport.parseText(
            "Q: 2+2?\nA: 4\n\nQ: 3+3?\nA: 6\n",
            options,
            "file"
        )
        assertEquals(2, records.size, records.toString())
        assertEquals("2+2?", records[0].question)
        assertEquals("4", records[0].answer)
        assertEquals("3+3?", records[1].question)

        assertTrue(TextImport.isValidUtf8("中文内容".toByteArray(Charsets.UTF_8)))
        assertFalse(TextImport.isValidUtf8(byteArrayOf(0xC3.toByte(), 0x28)))
        assertFalse(TextImport.isValidUtf8(byteArrayOf(0xED.toByte(), 0xA0.toByte(), 0x80.toByte())))
    }

    @Test
    fun textImportWritesElementsInOneTransaction() {
        assumeTrue("EXTEST not found", TestFx.available())
        val root = TestFx.freshProbe("KT_Q_TXT")
        val store = CollectionStore.open(root.path)
        assertNotNull(store, "open ${root.path}")
        val src = File(root, "_import.txt")
        src.writeText("Q: 1+1?\nA: 2\n\nQ: 2+2?\nA: 4\n", Charsets.UTF_8)

        val engine = TextImportEngine(store)
        val options = TextImport.Options(
            titleSource = TextImport.TitleSource.QUESTION,
            makeTopic = false
        )
        val preview = engine.plan(listOf(src.path), options)
        assertEquals(2, preview.planned, preview.warnings.toString())

        val before = store.allSlots().size
        val result = engine.apply(listOf(src.path), 1, options)
        assertTrue(result.ok, result.messages.toString())
        assertEquals(2, result.created)
        assertEquals(before + 2, store.allSlots().size)
        assertEquals("1+1?", store.title(result.slots[0]))
        assertTrue(store.body(result.slots[0]).contains("2"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 小工具：布局 / 对齐 / 平铺 / 组件尺寸 / 图片尺寸
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun layoutStoreReadsWritesCollectionIni() {
        val dir = File(System.getProperty("java.io.tmpdir"), "sm19_layout_${System.nanoTime()}")
        dir.mkdirs()
        val ini = File(dir, "collection.ini")
        ini.writeText(
            """
            [Layouts]
            Default=Study
            Study=0,0,1000,700
            [Other]
            Key=Value
            """.trimIndent(),
            Charsets.UTF_8
        )
        val snap = LayoutStore.loadFrom(ini)
        assertEquals("Study", snap.defaultName)
        assertEquals(LayoutStore.Geometry(0, 0, 1000, 700), snap.geometryOf("Study"))

        // 新增 Wide、删掉 Study、Default 指向 Wide
        val updated = LayoutStore.Snapshot(
            layouts = mapOf("Wide" to LayoutStore.Geometry(10, 20, 800, 600)),
            defaultName = "Wide"
        )
        assertNull(LayoutStore.store(ini, updated))
        val reload = LayoutStore.loadFrom(ini)
        assertEquals("Wide", reload.defaultName)
        assertNull(reload.geometryOf("Study"))
        assertEquals(LayoutStore.Geometry(10, 20, 800, 600), reload.geometryOf("Wide"))
        val text = ini.readText(Charsets.UTF_8)
        assertTrue(text.contains("[Other]") && text.contains("Key=Value"), "其它节必须保留")

        // 几何解析（非法值不瞎猜）
        assertNull(LayoutStore.Geometry.parse("1,2,3"))
        assertNull(LayoutStore.Geometry.parse("1,2,0,4"))
        assertEquals(
            LayoutStore.Geometry(1, 2, 3, 4),
            LayoutStore.Geometry.parse("1, 2, 3, 4")
        )
        dir.deleteRecursively()
    }

    @Test
    fun alignEngineAlignsAndSpaces() {
        val boxes = listOf(
            AlignEngine.Box(100, 100, 50, 50),
            AlignEngine.Box(300, 120, 60, 40)
        )
        val left = AlignEngine.align(boxes, AlignEngine.Horizontal.LEFT)
        assertEquals(listOf(100, 100), left.boxes.map { it.left })
        assertEquals(1, left.changed)

        val top = AlignEngine.align(boxes, AlignEngine.Horizontal.NONE, AlignEngine.Vertical.TOP)
        assertEquals(listOf(100, 100), top.boxes.map { it.top })

        val right = AlignEngine.align(boxes, AlignEngine.Horizontal.RIGHT)
        assertEquals(listOf(310, 300), right.boxes.map { it.left })

        val centered = AlignEngine.align(
            boxes, AlignEngine.Horizontal.NONE, AlignEngine.Vertical.WINDOW_CENTER
        )
        // 包围盒 100..160 → 中心 130；移到 5000 → dy=4870
        assertEquals(listOf(4970, 4990), centered.boxes.map { it.top })

        val spaced = AlignEngine.align(
            listOf(
                AlignEngine.Box(0, 0, 100, 50),
                AlignEngine.Box(200, 0, 100, 50),
                AlignEngine.Box(500, 0, 100, 50)
            ),
            AlignEngine.Horizontal.SPACE
        )
        assertEquals(listOf(0, 250, 500), spaced.boxes.map { it.left })
    }

    @Test
    fun tileAndCompSizeEnginesComputeGeometry() {
        val boxes = TileEngine.tile(4, 2, 2)
        assertEquals(4, boxes.size)
        assertEquals(AlignEngine.Box(0, 0, 5000, 5000), boxes[0])
        assertEquals(AlignEngine.Box(5000, 0, 5000, 5000), boxes[1])
        assertEquals(AlignEngine.Box(0, 5000, 5000, 5000), boxes[2])
        assertEquals(4, TileEngine.defaultRowsCols(4).first * TileEngine.defaultRowsCols(4).second)
        assertNotNull(TileEngine.validate(4, 0, 2))

        val src = listOf(
            AlignEngine.Box(0, 0, 10, 10),
            AlignEngine.Box(20, 0, 10, 10),
            AlignEngine.Box(40, 0, 10, 10)
        )
        val (out, changed) = CompSizeEngine.apply(
            src, listOf(0, 2), CompSizeEngine.Change(x = 5, w = 30)
        )
        assertEquals(2, changed)
        assertEquals(AlignEngine.Box(5, 0, 30, 10), out[0])
        assertEquals(src[1], out[1])
        assertEquals(AlignEngine.Box(5, 0, 30, 10), out[2])
        assertNull(CompSizeEngine.parseField("", "X"))
        assertNull(CompSizeEngine.parseField("no change", "X"))
        assertEquals(7, CompSizeEngine.parseField("7", "X"))
    }

    @Test
    fun imageSizeEngineCropsScalesAndSaves() {
        val src = java.awt.image.BufferedImage(200, 100, java.awt.image.BufferedImage.TYPE_INT_RGB)
        val g = src.createGraphics()
        g.color = java.awt.Color.RED
        g.fillRect(0, 0, 200, 100)
        g.dispose()

        val plan = ImageSizeEngine.Plan(
            crop = ImageSizeEngine.Crop(10.0, 90.0, 0.0, 100.0),
            scalePercent = 50,
            qualityPercent = 90
        )
        assertNull(plan.validate())
        val rect = plan.crop.rect(200, 100)
        assertEquals(ImageSizeEngine.Rect(20, 0, 160, 100), rect)
        assertEquals(80 to 50, plan.targetSize(200, 100))

        val out = ImageSizeEngine.render(src, plan)
        assertEquals(80, out.width)
        assertEquals(50, out.height)

        val dir = File(System.getProperty("java.io.tmpdir"), "sm19_img_${System.nanoTime()}")
        dir.mkdirs()
        val png = File(dir, "scaled.png")
        assertNull(ImageSizeEngine.save(out, png, 90))
        val back = javax.imageio.ImageIO.read(png)
        assertNotNull(back)
        assertEquals(80, back.width)
        assertEquals(50, back.height)

        // 非法裁剪必须报错
        val bad = ImageSizeEngine.Plan(
            crop = ImageSizeEngine.Crop(80.0, 20.0, 0.0, 100.0)
        )
        assertNotNull(bad.validate())
        dir.deleteRecursively()
    }

    @Test
    fun imageDownModelExtractsImgSources() {
        val html = """
            <P><IMG SRC="http://example.com/a.jpg"><img src='b.png'><img src="a.jpg"></P>
        """.trimIndent()
        val refs = ImageDownModel.refsFromHtml(html)
        // 按 URL 去重：http://example.com/a.jpg / b.png / a.jpg 是三个不同 URL
        assertEquals(3, refs.size, refs.toString())
        assertEquals("a.jpg", refs[0].name)
        assertEquals("b.png", refs[1].name)
        assertFalse(refs[0].isLocal)
        assertTrue(refs[1].isLocal, "相对路径算本地")
        assertTrue(ImageDownModel.refsFromHtml("<img src=\"C:\\\\pics\\\\x.png\">")[0].isLocal)
        assertTrue(ImageDownModel.targetName("http://x/y/z.png?x=1") == "z.png")
    }
}

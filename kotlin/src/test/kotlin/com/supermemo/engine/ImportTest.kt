package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.core.ExportRequest
import com.supermemo.core.ImportKind
import com.supermemo.core.ImportRequest
import com.supermemo.data.ElementTypeValues
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import java.nio.charset.Charset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * H 模块（导入 / 导出 / 备份恢复）的端到端测试。
 *
 * 安全约定（与其它模块一致）：
 *   · 只读 `C:\supermemo\systems\EXTEST`；
 *   · 所有写测试都在 `C:\sm19probe\kt_runs\KT_H_IMPORT_*` 的唯一副本上做；
 *   · 源文件也建在 `C:\sm19probe\h_import_src\*` 下，测试之间互不干扰。
 *
 * 覆盖任务书的 8 条验收：
 *   1. 导入 3 个 txt → 活元素 +3、正文正确、标题非空、进 priority.sub
 *   2. 导入 1 个 html → 正文保留 HTML 标签
 *   3. splitByParagraph=true → 段落数 = 元素数
 *   4. Q/A 文件夹 → 建出 Item，问题/答案分开
 *   5. 导出 HTML → 文件数对、内容含正文
 *   6. 备份 → 目录存在、文件数与原集合一致（排除 temp/recover）
 *   7. 恢复 → 集合哈希回到备份时状态
 *   8. verify() 对 EXTEST → 无问题
 */
class ImportTest {

    // ══════════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════════

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("H_IMPORT")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    private fun tempDir(name: String): File {
        val base = File(TestFx.probeRoot, "h_import_src")
        base.mkdirs()
        val d = File(base, "${name}_${ProcessHandle.current().pid()}_${System.nanoTime()}")
        assertTrue(d.mkdirs(), "cannot create ${d.path}")
        return d
    }

    private fun writeUtf8(file: File, text: String) {
        file.parentFile?.mkdirs()
        file.writeText(text, Charsets.UTF_8)
    }

    /** 只比较集合数据文件：排除 temp/、recover/、备份元数据与 .Kno */
    private fun snapshotFiltered(root: File): Map<String, String> {
        return TestFx.snapshot(root).filterKeys { rel ->
            val r = rel.replace('\\', '/')
            !(r.startsWith("temp/") || r.startsWith("recover/") ||
                r == DefaultBackupService.METADATA_NAME || r.endsWith(".Kno", ignoreCase = true))
        }
    }

    private fun countCollectionFiles(root: File): Int {
        return root.walkTopDown().filter { it.isFile }.count { f ->
            val rel = f.relativeTo(root).invariantSeparatorsPath
            !(rel.startsWith("temp/") || rel.startsWith("recover/") ||
                rel == DefaultBackupService.METADATA_NAME || f.extension.equals("Kno", true))
        }
    }

    private fun importText(
        store: CollectionStore,
        sources: List<String>,
        parent: Int = 7,
        splitByParagraph: Boolean = false,
        makeTopic: Boolean = true
    ): com.supermemo.core.ImportReport = Importer(store).importItems(
        ImportRequest(
            parentSlot = parent,
            kind = ImportKind.TEXT,
            sources = sources,
            makeTopic = makeTopic,
            splitByParagraph = splitByParagraph
        )
    )

    // ══════════════════════════════════════════════════════════════════════
    //  1. 纯文本导入
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun importsThreeTextFilesAsTopics() {
        val root = probe()
        val store = open(root)
        val src = tempDir("three")
        val bodies = listOf(
            "First article headline\nFirst article body.",
            "第二篇文章标题\n这是第二篇的正文。",
            "Third article headline\nThird body line."
        )
        val files = bodies.mapIndexed { i, text ->
            File(src, "doc$i.txt").also { writeUtf8(it, text) }
        }

        val liveBefore = store.elementTable().liveCount()
        val queueBefore = store.queue().size
        val childrenBefore = store.childrenOf(7).size

        val report = importText(store, files.map { it.path })

        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(3, report.created)
        assertEquals(0, report.failed)
        assertEquals(0, report.skipped)
        assertEquals(3, report.newSlots.size)
        assertEquals(liveBefore + 3, store.elementTable().liveCount())
        assertEquals(queueBefore + 3, store.queue().size)
        assertEquals(childrenBefore + 3, store.childrenOf(7).size)

        report.newSlots.forEachIndexed { i, slot ->
            val info = store.info(slot)
            assertNotNull(info, "slot $slot must be live")
            assertEquals(ElementTypeValues.TOPIC, info.elementType)
            assertEquals(1, info.reps, "new element reps = 1")
            assertEquals(1, info.interval, "new element interval = 1")
            assertTrue(store.title(slot).isNotBlank(), "title must not be blank")
            assertEquals(bodies[i].lineSequence().first().trim(), store.title(slot))
            assertTrue(store.body(slot).contains(bodies[i].lineSequence().first()),
                "body of slot $slot = ${store.body(slot)}")
            assertTrue(store.queue().contains(slot), "slot $slot must be in priority.sub")
            assertTrue(store.childrenOf(7).contains(slot), "slot $slot must be a child of 7")
            assertTrue(File(root, "elements${File.separatorChar}$slot.HTM").isFile,
                "elements/$slot.HTM snapshot should be written")
        }

        // 正文是 <P> 段落形态（纯文本导入的约定）
        assertTrue(store.body(report.newSlots[0]).startsWith("<P>"),
            "text import body must be paragraph HTML: ${store.body(report.newSlots[0])}")
        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "collection must still be self-consistent after import")
    }

    @Test
    fun importsGbkEncodedText() {
        val root = probe()
        val store = open(root)
        val src = tempDir("gbk")
        val text = "中文标题第一行\n第二行正文内容"
        val file = File(src, "gbk.txt")
        file.writeBytes(text.toByteArray(Charset.forName("GBK")))

        val report = importText(store, listOf(file.path))
        assertTrue(report.ok, report.messages.joinToString("\n"))
        val slot = report.newSlots.single()
        assertEquals("中文标题第一行", store.title(slot))
        assertTrue(store.body(slot).contains("第二行正文内容"), store.body(slot))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. HTML 导入
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun importsHtmlKeepingTags() {
        val root = probe()
        val store = open(root)
        val src = tempDir("html")
        val html = """
            <html><head><title>HTML Article</title></head>
            <body><H1>Heading</H1><P>Hello <B>bold</B> and <I>italic</I>.</P></body></html>
        """.trimIndent()
        val file = File(src, "article.html").also { writeUtf8(it, html) }

        val report = Importer(store).importItems(
            ImportRequest(parentSlot = 7, kind = ImportKind.HTML, sources = listOf(file.path))
        )
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(1, report.created)
        val slot = report.newSlots.single()
        assertEquals("HTML Article", store.title(slot))
        val body = store.body(slot)
        assertTrue(body.contains("<H1>Heading</H1>"), "HTML body must keep tags: $body")
        assertTrue(body.contains("<B>bold</B>"), "HTML body must keep tags: $body")
        assertTrue(body.contains("<I>italic</I>"), "HTML body must keep tags: $body")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 按段落分块
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun splitByParagraphCreatesOneElementPerParagraph() {
        val root = probe()
        val store = open(root)
        val src = tempDir("paragraphs")
        val paragraphs = listOf(
            "Paragraph one headline\nparagraph one body",
            "Paragraph two headline\nparagraph two body",
            "Paragraph three headline\nparagraph three body",
            "Paragraph four headline\nparagraph four body"
        )
        val file = File(src, "many.txt").also { writeUtf8(it, paragraphs.joinToString("\n\n")) }

        val report = importText(store, listOf(file.path), parent = 0, splitByParagraph = true)
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(paragraphs.size, report.created, "paragraph count must equal element count")
        assertEquals(paragraphs.size, report.newSlots.size)
        report.newSlots.forEachIndexed { i, slot ->
            assertEquals(paragraphs[i].lineSequence().first(), store.title(slot))
            assertTrue(store.body(slot).contains(paragraphs[i].lineSequence().last()))
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. Q/A 文件夹
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun qaFolderCreatesItemsWithSeparateQuestionAndAnswer() {
        val root = probe()
        val store = open(root)
        val dir = tempDir("qa")

        // a) 原版 Q:/A: 文本（一个文件一对）
        writeUtf8(File(dir, "capital.txt"), "Q: What is the capital of France?\nA: Paris\n")
        // b) 任务书的成对格式：<问题>.txt + <问题>.ans
        writeUtf8(File(dir, "光合作用.txt"), "什么是光合作用？")
        writeUtf8(File(dir, "光合作用.ans"), "植物把光能转成化学能。")
        // c) 另一个 Q:/A:，验证多对
        writeUtf8(File(dir, "two.txt"), "Q: 2 + 2?\nA: 4\n\nQ: 3 + 4?\nA: 7\n")

        val report = Importer(store).importItems(
            ImportRequest(parentSlot = 7, kind = ImportKind.QAFOLDER, sources = listOf(dir.path))
        )
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(4, report.created)
        assertEquals(0, report.failed)

        val slots = report.newSlots
        assertEquals(4, slots.size)
        for (slot in slots) {
            val info = store.info(slot)
            assertNotNull(info)
            assertEquals(ElementTypeValues.ITEM, info.elementType, "Q/A pair must become an Item")
            assertEquals(ElementType.ITEM, info.elementType)
        }

        val byTitle = slots.associateBy { store.title(it) }
        assertEquals(
            "植物把光能转成化学能。",
            stripParagraph(store.body(byTitle.getValue("什么是光合作用？"))).trim()
        )
        assertTrue(store.body(byTitle.getValue("What is the capital of France?")).contains("Paris"))
        assertTrue(store.body(byTitle.getValue("2 + 2?")).contains("4"))

        // 问题 / 答案是分开的两块：正文里不应该出现问题本身
        for ((question, slot) in byTitle) {
            assertFalse(store.body(slot).contains(question),
                "answer body must not repeat the question: ${store.body(slot)}")
        }

        // 没有 Q:/A: 也没有 .ans 的 txt 不应悄悄消失
        writeUtf8(File(dir, "orphan.txt"), "just a sentence with no answer")
        val second = Importer(store).importItems(
            ImportRequest(parentSlot = 7, kind = ImportKind.QAFOLDER, sources = listOf(dir.path))
        )
        assertFalse(second.messages.none { it.contains("orphan.txt") },
            "a txt without pairs must be reported as skipped: ${second.messages}")
    }

    private fun stripParagraph(html: String): String =
        html.replace(Regex("(?i)</?p>"), "").replace(Regex("(?i)<br\\s*/?>"), "\n")

    // ══════════════════════════════════════════════════════════════════════
    //  5. 导出
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun exportsHtmlOneFilePerElement() {
        val root = probe()
        val store = open(root)
        val out = tempDir("export_html")

        val report = Exporter(store).exportItems(
            ExportRequest(
                slots = listOf(2, 4),
                targetDir = out.path,
                format = "html",
                includeChildren = false
            )
        )
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(2, report.written)

        val files = out.listFiles()!!.filter { it.extension.equals("html", true) }
        assertEquals(2, files.size, "one .html per element")
        assertTrue(files.all { it.length() > 0 })
        assertTrue(files.all { it.name.substringBefore('_') in setOf("2", "4") },
            "file names start with <slot>_: ${files.map { it.name }}")

        val slot2Page = files.single { it.name.startsWith("2_") }.readText(Charsets.UTF_8)
        assertTrue(slot2Page.contains("<!DOCTYPE html>"))
        assertTrue(slot2Page.contains("AAA first paragraph"), "exported page must contain the body")
        assertTrue(slot2Page.contains("<style>"), "simple style block")
    }

    @Test
    fun exportsPlainTextAndXml() {
        val root = probe()
        val store = open(root)

        val textOut = tempDir("export_text")
        val textReport = Exporter(store).exportItems(
            ExportRequest(slots = listOf(2, 4), targetDir = textOut.path, format = "text",
                includeChildren = false)
        )
        assertTrue(textReport.ok, textReport.messages.joinToString("\n"))
        assertEquals(2, textReport.written)
        val txts = textOut.listFiles()!!.filter { it.extension.equals("txt", true) }
        assertEquals(2, txts.size)
        assertTrue(txts.any { it.readText(Charsets.UTF_8).contains("AAA first paragraph") })
        assertTrue(txts.none { it.readText(Charsets.UTF_8).contains("<") },
            "plain text export must have no tags: ${txts.map { it.readText() }}")

        val xmlOut = tempDir("export_xml")
        val xmlReport = Exporter(store).exportItems(
            ExportRequest(slots = listOf(1), targetDir = xmlOut.path, format = "xml",
                includeChildren = true)
        )
        assertTrue(xmlReport.ok, xmlReport.messages.joinToString("\n"))
        assertEquals(1, xmlReport.written, "XML export is one tree file")
        val xmlFile = xmlOut.listFiles()!!.single { it.extension.equals("xml", true) }
        val xml = xmlFile.readText(Charsets.UTF_8)
        assertTrue(xml.startsWith("<?xml version=\"1.0\" encoding=\"utf-8\"?>"))
        assertTrue(xml.contains("<supermemo-export"))
        assertTrue(xml.contains("<element slot=\"1\""))
        assertTrue(xml.contains("<children>"), "includeChildren=true must nest children")
        assertTrue(xml.contains("<question>"))
        assertTrue(xml.contains("<answer>"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6/7. 备份与恢复
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun backupCopiesCollectionAndWritesMetadata() {
        val root = probe()
        val backupTarget = tempDir("backups")
        val service = DefaultBackupService(root.path)

        val info = service.backup(backupTarget.path)
        assertNotNull(info, "backup() must return info")

        val dest = File(info.path)
        assertTrue(dest.isDirectory, "backup folder must exist: ${dest.path}")
        assertTrue(File(dest, DefaultBackupService.METADATA_NAME).isFile, "backup.json must exist")
        assertTrue(File(dest, "${root.name}.Kno").isFile, "sibling <name>.Kno must be copied")

        val expectedCount = countCollectionFiles(root)
        val expectedBytes = root.walkTopDown().filter { it.isFile }.filter { f ->
            val rel = f.relativeTo(root).invariantSeparatorsPath
            !(rel.startsWith("temp/") || rel.startsWith("recover/"))
        }.sumOf { it.length() }

        assertEquals(expectedCount, info.fileCount, "metadata fileCount = collection files (no temp/recover)")
        assertEquals(expectedBytes, info.sizeBytes, "metadata sizeBytes")
        assertEquals(expectedCount, countCollectionFiles(dest), "backed-up file count")
        assertFalse(File(dest, "temp").exists(), "temp/ must not be backed up")
        assertFalse(File(dest, "recover").exists(), "recover/ must not be backed up")
        assertTrue(TestFx.leftovers(dest).isEmpty(), "no .tmp leftovers after rename")

        // listBackups 扫得到，且 tmp 半成品不算
        val listed = service.listBackups(backupTarget.path)
        assertEquals(1, listed.size)
        assertEquals(info.path, listed.single().path)
        assertEquals(info.fileCount, listed.single().fileCount)

        // 第二次备份：同秒也要拿到独立目录
        val second = service.backup(backupTarget.path)
        assertNotNull(second)
        assertNotEquals(info.path, second.path)
        assertEquals(2, service.listBackups(backupTarget.path).size)
    }

    @Test
    fun restoreReturnsCollectionToBackupState() {
        val root = probe()
        val store = open(root)
        val before = snapshotFiltered(root)

        val backupTarget = tempDir("restore_backups")
        val service = DefaultBackupService(root.path)
        val info = assertNotNull(service.backup(backupTarget.path))

        // 改动集合：导入 2 个元素（会写 info/*、registry/*、elements/*.HTM）
        val src = tempDir("restore_src")
        writeUtf8(File(src, "a.txt"), "Restore test A")
        writeUtf8(File(src, "b.txt"), "Restore test B")
        val report = importText(store, listOf(src.path))
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(2, report.created)
        assertNotEquals(before, snapshotFiltered(root), "collection must have changed before restore")

        // 恢复
        assertTrue(service.restore(info.path), "restore() must succeed")
        assertEquals(before, snapshotFiltered(root), "collection hash must return to the backup state")

        val beforeRestore = File(root.parentFile, "${root.name}_before-restore")
        assertTrue(beforeRestore.isDirectory, "before-restore snapshot must exist")
        assertTrue(File(beforeRestore, DefaultBackupService.METADATA_NAME).isFile)

        // 重新打开：还是 11 个活元素，新元素不在了
        val again = open(root)
        assertEquals(11, again.elementTable().liveCount())
        assertEquals(11, again.queue().size)
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "restored collection must be self-consistent")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. verify()
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun verifyFindsNothingOnExtest() {
        val root = probe()
        val problems = DefaultBackupService(root.path).verify()
        assertTrue(problems.isEmpty(),
            "EXTEST copy should be clean (dead contents rows 12/13 are tolerated):\n" +
                problems.joinToString("\n"))
    }

    @Test
    fun verifyDetectsBrokenFileSizes() {
        val root = probe()
        // 把一个 4 字节记录文件截成 3 字节
        val reps = File(root, "info${File.separatorChar}repetitions.dat")
        reps.writeBytes(reps.readBytes().copyOf(3))
        val problems = DefaultBackupService(root.path).verify()
        assertTrue(problems.any { it.contains("repetitions.dat") && it.contains("multiple of 4") },
            problems.joinToString("\n"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  事务 / 预览 / 纯函数
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun invalidParentRollsBackTheWholeBatch() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        val src = tempDir("rollback")
        writeUtf8(File(src, "x.txt"), "should not be imported")

        val report = importText(store, listOf(File(src, "x.txt").path), parent = 9999)
        assertFalse(report.ok)
        assertEquals(0, report.created)
        assertEquals(before, TestFx.snapshot(root), "a rejected import must not touch the collection")
        assertTrue(TestFx.leftovers(root).isEmpty())
    }

    @Test
    fun previewDoesNotWriteAndCountsElements() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        val src = tempDir("preview")
        writeUtf8(File(src, "p1.txt"), "Preview one")
        writeUtf8(File(src, "p2.txt"), "Preview two")

        val preview = Importer(store).preview(
            ImportRequest(
                parentSlot = 7,
                kind = ImportKind.TEXT,
                sources = listOf(src.path),
                splitByParagraph = false
            )
        )
        assertEquals(2, preview.planned)
        assertEquals(2, preview.items.size)
        assertTrue(preview.items.all { it.title.isNotBlank() })
        assertEquals("Preview one", preview.items[0].title)
        assertTrue(preview.items[0].bodyPreview.contains("Preview one"))
        assertEquals(before, TestFx.snapshot(root), "preview must not write")
    }

    @Test
    fun textHelpersBehave() {
        // 分段
        assertEquals(listOf("a", "b", "c"), ImportText.splitParagraphs("a\n\nb\n\nc"))
        assertEquals(listOf("a\nb", "c"), ImportText.splitParagraphs("a\nb\n\r\nc"))
        // 纯文本 → 段落 HTML
        assertEquals("<P>a<BR>b</P>\r\n<P>c</P>", ImportText.plainToHtml("a\nb\n\nc"))
        // 去标签 + 解实体
        assertEquals("a < b & c", ImportText.htmlToPlain("<P>a &lt; b &amp; c</P>"))
        assertEquals("a\nb", ImportText.htmlToPlain("<P>a</P><P>b</P>"))
        // HTML 嗅探
        assertTrue(ImportText.looksLikeHtml("<p>x</p>"))
        assertTrue(ImportText.looksLikeHtml("  \n<HTML>"))
        assertFalse(ImportText.looksLikeHtml("< 3"))
        assertFalse(ImportText.looksLikeHtml("plain text"))
        // 标题
        assertEquals("标题", ImportText.titleOfHtml(
            "<html><head><title>标题</title></head><body>x</body></html>", "fallback"))
        assertEquals("Heading", ImportText.titleOfHtml("<H1>Heading</H1>", "fallback"))
        assertEquals("first line", ImportText.titleOfPlain("first line\nsecond", "fallback"))
        assertEquals("fallback", ImportText.titleOfPlain("\n\n", "fallback"))
        // Q:/A: 解析
        val pairs = ImportText.parseQaDocument("Q: Q1\nA: A1\n\nQ: Q2\nA: A2")
        assertEquals(2, pairs.size)
        assertEquals("Q1", pairs[0].question)
        assertEquals("A1", pairs[0].answer)
        // 无前缀：首行问题，其余答案
        val plain = ImportText.parseQaDocument("question here\nline 1\nline 2")
        assertEquals("question here", plain.single().question)
        assertEquals("line 1\nline 2", plain.single().answer)
        // Markdown
        val md = ImportText.markdownToHtml("# Title\n\nSome **bold** and `code`.\n\n- one\n- two")
        assertTrue(md.contains("<H1>Title</H1>"), md)
        assertTrue(md.contains("<B>bold</B>"), md)
        assertTrue(md.contains("<CODE>code</CODE>"), md)
        assertTrue(md.contains("<LI>one</LI>"), md)
        // 编码：UTF-8 / GBK
        assertEquals("你好", ImportText.decode("你好".toByteArray(Charsets.UTF_8)))
        assertEquals("你好", ImportText.decode("你好".toByteArray(Charset.forName("GB18030"))))
        // BOM
        val bom = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + "abc".toByteArray()
        assertEquals("abc", ImportText.decode(bom))
        // 文件名清洗
        assertEquals("untitled", Exporter(store0ForCleanup()).sanitizeFilePart("   "))
        assertFalse(Exporter(store0ForCleanup()).sanitizeFilePart("a/b:c*d?e\"f<g>h|i").contains('/'))
    }

    /**
     * 只给文件名清洗单测用的轻量 reader：`Exporter` 的 sanitize 是纯函数，
     * 但构造器需要 reader。这里用一个已打开的 EXTEST 副本即可（不写盘）。
     */
    private fun store0ForCleanup(): CollectionStore {
        assumeTrue("EXTEST not found", TestFx.available())
        val s = CollectionStore.open(TestFx.extest.path)
        assertNotNull(s, "read-only EXTEST open")
        return s
    }
}

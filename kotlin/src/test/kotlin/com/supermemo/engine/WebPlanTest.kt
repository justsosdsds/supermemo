package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.PlanEntry
import com.supermemo.core.TxScope
import com.supermemo.core.WebImportRequest
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import java.nio.charset.Charset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * M 模块（网页导入 + 计划/任务）测试。
 *
 * 安全约定（与其它模块一致）：
 *   · 只读 `C:\supermemo\systems\EXTEST`；
 *   · 所有写测试都在 `C:\sm19probe\kt_runs\KT_M_*` 的唯一副本上做；
 *   · **绝不联网**：HTML 解析走 `fetchFromString` / `fetchFromBytes`，
 *     抓取走 `file:` URL；唯一的「网络」用例连 `127.0.0.1:1`（必然拒绝），
 *     用来验证「失败不抛异常」。
 *
 * 覆盖任务书的 8 条验收：
 *   1. `fetchFromString` → title / 正文 / charCount 正确
 *   2. GB2312/GBK 编码（`<meta charset=gb2312>` 的字节串）正确解析
 *   3. `importWeb` 用本地文件 URL → 建出 Topic、正文正确、进 priority.sub
 *   4. 网络失败不抛异常，`failed` 列表有记录
 *   5. `tasks()` 读 type=2 元素
 *   6. `addTask` → 建出 type=2 元素 + 57 字节任务记录
 *   7. `actualMinutes` 用 `stats/time.tim` 的真实数据
 *   8. 事务回滚（第二个元素写入抛异常 → 整个批次一个字节都不落盘）
 *
 * 额外补了计划文件格式（`plans` 目录下的 `*.txt`）的解析/写回测试 —— 这一块是
 * 「有格式证据但没有真实样本」的部分，必须让代码自己证明能往返。
 */
class WebPlanTest {

    // ══════════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════════

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("M_WEBPLAN")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    private fun tempDir(name: String): File {
        val base = File(TestFx.probeRoot, "m_src")
        base.mkdirs()
        val d = File(base, "${name}_${ProcessHandle.current().pid()}_${System.nanoTime()}")
        assertTrue(d.mkdirs(), "cannot create ${d.path}")
        return d
    }

    private fun writeUtf8(f: File, text: String) {
        f.parentFile?.mkdirs()
        f.writeText(text, Charsets.UTF_8)
    }

    /** 一段「有导航/脚本/样式/页脚/广告」的文章页；正文都在 `<div class="article">` 里。 */
    private val articleHtml = """
        <html><head><title>网页文章标题</title>
        <style>body{color:red}</style>
        <script>var hacked = true;</script></head><body>
        <header><h1>站点名</h1></header>
        <nav><a href="/">首页</a><a href="/news">新闻</a></nav>
        <div class="article">
        <p>网页正文第一段。</p>
        <p>网页正文第二段。</p>
        </div>
        <div class="sidebar ad-banner"><p>广告：买买买</p></div>
        <footer>版权所有</footer>
        </body></html>
    """.trimIndent()

    // ══════════════════════════════════════════════════════════════════════
    //  1. HTML 解析（title / 正文 / charCount）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun parsesTitleBodyAndCharCount() {
        val root = probe()
        val svc = WebImportService(open(root))

        // 正文里块级标签之间不能有换行，否则纯文本会多出空行 —— 这里刻意紧凑写
        val html = "<html><head><title>测试文章标题</title></head><body>" +
            "<nav><a href=\"/\">首页</a></nav>" +
            "<script>var x = 1;</script>" +
            "<style>body{color:red}</style>" +
            "<div class=\"article\"><p>第一段正文。</p><p>第二段正文。</p></div>" +
            "<footer>页脚</footer></body></html>"

        val a = assertNotNull(svc.fetchFromString(html, "http://example.com/post/1"))
        assertEquals("测试文章标题", a.title)
        assertTrue(a.html.contains("第一段正文。"), a.html)
        assertTrue(a.html.contains("第二段正文。"), a.html)
        assertFalse(a.html.contains("页脚"), "footer must be dropped: ${a.html}")
        assertFalse(a.html.contains("首页"), "nav must be dropped: ${a.html}")
        assertFalse(a.html.contains("var x"), "script must be dropped: ${a.html}")
        assertFalse(a.html.contains("color:red"), "style must be dropped: ${a.html}")
        // 纯文本 = "第一段正文。\n第二段正文。"（6 + 1 + 6 = 13）
        assertEquals(13, a.charCount, "plain text = ${ImportText.htmlToPlain(a.html)}")

        // extractMainText=false：原样返回，脚本/导航都还在
        val raw = assertNotNull(svc.fetchFromString(html, "http://example.com/post/1", false))
        assertTrue(raw.html.contains("<script>"), "raw mode must keep script")
        assertTrue(raw.html.contains("首页"), "raw mode must keep nav")

        // 没有 <title> 时退回 <h1>
        val h1Only = svc.fetchFromString("<body><h1>只有一级标题</h1><p>正文</p></body>")
        assertEquals("只有一级标题", assertNotNull(h1Only).title)

        // 没有 <title> 也没有 <h1> → 用正文第一行（原版 DocumentTitleOf 的口径）
        val bare = svc.fetchFromString("<p>只有正文</p>", "http://example.com/a/b/c.html")
        assertEquals("只有正文", assertNotNull(bare).title)

        // 正文里一个字都没有（只有脚本）时 → 用 URL 最后一段兜底
        val urlOnly = svc.fetchFromString(
            "<script>var x = 1;</script>",
            "http://example.com/a/b/c.html",
            extractMainText = false
        )
        assertEquals("c.html", assertNotNull(urlOnly).title)

        // 空 HTML / 只有广告 → null（不抛异常）
        assertNull(svc.fetchFromString("   "))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. GB2312 / GBK 编码
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun decodesGbkAndGb2312Pages() {
        val root = probe()
        val svc = WebImportService(open(root))

        val html = "<html><head><meta charset=\"gb2312\"><title>中文标题</title></head>" +
            "<body><p>这是 GBK 编码的正文。</p></body></html>"
        val gbkBytes = html.toByteArray(Charset.forName("GBK"))

        // (a) 从 meta 识别（gb2312 按 GB18030 超集解）
        val a = assertNotNull(svc.fetchFromBytes(gbkBytes, "http://example.com/gbk"))
        assertEquals("中文标题", a.title)
        assertTrue(a.html.contains("这是 GBK 编码的正文。"), a.html)

        // (b) 从 Content-Type 识别（去掉 meta 也能解）
        val noMeta = "<html><head><title>只有 Header</title></head><body><p>内容用 GBK。</p></body></html>"
            .toByteArray(Charset.forName("GBK"))
        val b = assertNotNull(
            svc.fetchFromBytes(noMeta, "http://example.com/gbk2", "text/html; charset=gb2312")
        )
        assertEquals("只有 Header", b.title)
        assertTrue(b.html.contains("内容用 GBK。"), b.html)

        // (c) 既没有 meta 也没有 Content-Type：严格 UTF-8 失败 → 自动按 GB18030 解
        val silent = "<html><head><title>无声明</title></head><body><p>中文照样要能读。</p></body></html>"
            .toByteArray(Charset.forName("GBK"))
        val c = assertNotNull(svc.fetchFromBytes(silent, "http://example.com/gbk3"))
        assertEquals("无声明", c.title)
        assertTrue(c.html.contains("中文照样要能读。"), c.html)

        // (d) 纯 UTF-8 不能被误判成 GBK
        val utf8 = assertNotNull(
            svc.fetchFromBytes(
                "<html><head><title>UTF8</title></head><body><p>UTF-8 正文。</p></body></html>"
                    .toByteArray(Charsets.UTF_8)
            )
        )
        assertEquals("UTF8", utf8.title)
        assertTrue(utf8.html.contains("UTF-8 正文。"), utf8.html)

        // (e) UTF-8 BOM
        val bom = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) +
            "<html><head><title>BOM</title></head><body><p>x</p></body></html>"
                .toByteArray(Charsets.UTF_8)
        assertEquals("BOM", assertNotNull(svc.fetchFromBytes(bom)).title)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. importWeb（本地文件 URL）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun importsLocalFileUrlAsTopic() {
        val root = probe()
        val store = open(root)
        val svc = WebImportService(store)

        val dir = tempDir("web")
        val file = File(dir, "article.html").also { writeUtf8(it, articleHtml) }
        val fileUrl = file.toURI().toString()
        assertTrue(fileUrl.startsWith("file:/"), fileUrl)

        val parent = 7
        val childrenBefore = store.childrenOf(parent).size
        val queueBefore = store.queue().size
        val liveBefore = store.elementTable().liveCount()

        val report = svc.importWeb(
            WebImportRequest(
                parentSlot = parent,
                urls = listOf(fileUrl),
                extractMainText = true,
                downloadImages = false,
                makeTopic = true
            )
        )
        assertTrue(report.ok, report.messages.joinToString("\n"))
        assertEquals(1, report.fetched)
        assertEquals(1, report.created)
        assertTrue(report.failed.isEmpty(), "no fetch should fail: ${report.failed}")
        val slot = report.newSlots.single()

        val info = assertNotNull(store.info(slot), "new slot $slot must be live")
        assertEquals(ElementType.TOPIC, info.elementType, "makeTopic=true must create a Topic")
        assertEquals("网页文章标题", store.title(slot))
        assertEquals(liveBefore + 1, store.elementTable().liveCount())
        assertEquals(childrenBefore + 1, store.childrenOf(parent).size)
        assertEquals(queueBefore + 1, store.queue().size)
        assertTrue(store.queue().contains(slot), "new Topic must be in priority.sub")
        assertTrue(store.childrenOf(parent).contains(slot))

        val body = store.body(slot)
        assertTrue(body.contains("网页正文第一段。"), "body = $body")
        assertTrue(body.contains("网页正文第二段。"), body)
        assertFalse(body.contains("版权所有"), "footer must not leak into the body: $body")
        assertFalse(body.contains("买买买"), "ad block must not leak into the body: $body")

        // 正文显示缓存 elements/<slot>.HTM 在同一个事务里写好，且是**原样 HTML**
        val htm = File(root, "elements${File.separatorChar}$slot.HTM")
        assertTrue(htm.isFile, "elements/$slot.HTM should be written")
        val htmText = htm.readText(Charsets.UTF_8)
        assertTrue(htmText.contains("<p>网页正文第一段。</p>"), "HTM snapshot = $htmText")
        assertTrue(htmText.contains("</p>"), "HTM must stay HTML, not double-converted: $htmText")

        // 再跑一次 makeTopic=false → Item，且父 = 0（集合根）
        val report2 = svc.importWeb(
            WebImportRequest(parentSlot = 0, urls = listOf(fileUrl), makeTopic = false)
        )
        assertTrue(report2.ok, report2.messages.joinToString("\n"))
        val slot2 = report2.newSlots.single()
        assertEquals(ElementType.ITEM, assertNotNull(store.info(slot2)).elementType)

        // 集合仍自洽
        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "collection must stay self-consistent after web import")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 网络失败：不抛异常，进 failed
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun networkFailureIsReportedNotThrown() {
        val root = probe()
        val store = open(root)
        val svc = WebImportService(store)

        // 127.0.0.1:1 必然拒绝（不是外部网络；不访问任何真实站点）
        val bad = "http://127.0.0.1:1/definitely-not-listening"
        val before = TestFx.snapshot(root)

        assertNull(svc.fetch(bad), "fetch() must return null on connection failure")
        val report = svc.importWeb(WebImportRequest(parentSlot = 7, urls = listOf(bad)))
        assertFalse(report.ok)
        assertEquals(0, report.created)
        assertEquals(0, report.fetched)
        assertEquals(1, report.failed.size)
        assertEquals(bad, report.failed.single())
        assertTrue(report.messages.any { it.contains("could not be fetched") },
            report.messages.joinToString("\n"))
        assertEquals(before, TestFx.snapshot(root), "a failed fetch must not touch the collection")

        // 本地不存在的文件 URL 同样进 failed
        val missing = File(tempDir("missing"), "nope.html").toURI().toString()
        assertNull(svc.fetch(missing))
        val report2 = svc.importWeb(WebImportRequest(parentSlot = 7, urls = listOf(missing)))
        assertFalse(report2.ok)
        assertEquals(missing, report2.failed.single())

        // 非 http/file 的 scheme 直接 null（不抛）
        assertNull(svc.fetch("ftp://example.com/a.html"))
        assertNull(svc.fetch(""))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. tasks() 读 type=2 元素
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun tasksReadsTaskTypedElements() {
        val root = probe()
        val store = open(root)
        val svc = PlanService(store)

        // EXTEST 里没有 type=2 元素（13 条记录 = 1 Concept + 9 Topic + 3 Item，
        // 其中 2 条是空槽）。先断言「读出来的集合 == 元素表里 type=2 的集合」，
        // 这样空与非空两种情况都被覆盖。
        val fromTable = store.elementTable().liveSlots()
            .filter { store.info(it)?.elementType == 2 }
            .sorted()
        assertEquals(fromTable, svc.tasks().map { it.slot }.sorted())
        assertTrue(svc.tasks().isEmpty(), "EXTEST has no Task element: ${svc.tasks()}")

        // 造一个 Task 元素（直接走事务，不经过 addTask，验证 tasks() 只看 type）
        val taskSlot = store.transaction {
            createElement(7, ElementType.TASK, "手工 Task", "")
        }
        assertEquals(2, assertNotNull(store.info(taskSlot)).elementType)
        val tasks = svc.tasks()
        assertEquals(listOf(taskSlot), tasks.map { it.slot })
        assertEquals("手工 Task", tasks.single().title)
        assertEquals("", tasks.single().dueDate, "no task record -> no due date")
        assertFalse(tasks.single().done)

        // 非 Task 元素永远不出现
        assertTrue(tasks.none { store.info(it.slot)?.elementType != 2 })
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. addTask / completeTask
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun addTaskCreatesTaskElementAndRecord() {
        val root = probe()
        val store = open(root)
        val svc = PlanService(store)

        val liveBefore = store.elementTable().liveCount()
        val slot = svc.addTask("写周报", "2026-12-05", 7)
        assertTrue(slot > 0, "addTask failed: ${svc.messages.joinToString("\n")}")

        val info = assertNotNull(store.info(slot))
        assertEquals(ElementType.TASK, info.elementType, "addTask must create a type=2 element")
        assertEquals(liveBefore + 1, store.elementTable().liveCount())

        // 57 字节记录
        assertEquals(TaskRecordCodec.SIZE, 57)
        val file = svc.taskFile()
        assertTrue(file.isFile, "tasks/Tasks.dat must exist: ${file.path}")
        assertEquals(57, file.length().toInt())
        val rec = svc.taskRecords().single()
        assertEquals(slot, rec.elementNo)
        assertEquals(7.0, rec.value)
        assertEquals(1.0, rec.timeHours)
        assertEquals("2026-12-05", svc.formatDate(rec.deadline))
        assertTrue(rec.introduced > 40000.0, "introduced must be a real TDateTime")

        // 记录 → TaskEntry 映射
        val entry = svc.tasks().single { it.slot == slot }
        assertEquals("写周报", entry.title)
        assertEquals("2026-12-05", entry.dueDate)
        assertEquals(7, entry.priority)
        assertFalse(entry.done)

        // 第二条：按到期日排序（12-01 在 12-05 前）
        val earlierSlot = svc.addTask("更早的任务", "2026-12-01", 3)
        assertTrue(earlierSlot > 0)
        val ordered = svc.tasks().map { it.slot }
        assertEquals(listOf(earlierSlot, slot), ordered, "tasks must be sorted by due date")
        assertEquals(114, file.length().toInt(), "two 57-byte records")

        // 完成 = 元素退役（+1 = 2），记录保留
        assertTrue(svc.completeTask(slot), "completeTask must succeed on a live Task")
        assertEquals(2, assertNotNull(store.info(slot)).state)
        assertTrue(svc.tasks().single { it.slot == slot }.done)
        assertEquals(114, file.length().toInt(), "completing a task keeps its record")

        // 可逆
        assertTrue(svc.reopenTask(slot))
        assertFalse(svc.tasks().single { it.slot == slot }.done)

        // 非 Task / 不存在的槽位：false，不抛
        assertFalse(svc.completeTask(7), "slot 7 is a Topic, not a Task")
        assertFalse(svc.completeTask(9999))
        assertFalse(svc.completeTask(0))

        // 空标题被拒绝
        assertEquals(0, svc.addTask("   ", "", 0))

        // .ptr 是 [1..n] 的恒等序列（AddTaskRecord 口径）
        val ptr = svc.taskPtrFile()
        assertTrue(ptr.isFile)
        assertEquals(8, ptr.length().toInt(), "2 records -> 2 int32")
        val ptrIds = Int32ArrayFile.parse(ptr.readBytes())
        assertEquals(listOf(1, 2), ptrIds)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. actualMinutes（真实 stats/time.tim）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun actualMinutesReadsTimeTim() {
        val root = probe()
        val store = open(root)
        val svc = PlanService(store)

        val timeFile = File(File(root, "stats"), "time.tim")
        assumeTrue("stats/time.tim not found", timeFile.isFile)
        assertEquals(144, timeFile.length().toInt(), "EXTEST time.tim = 12 records x 12 bytes")

        val recs = svc.timeRecords()
        assertEquals(12, recs.size)
        assertTrue(recs.all { it.endSec >= it.startSec }, "every record must have end >= start")
        assertTrue(recs.all { it.reserved == 0L }, "third u32 is 0 in EXTEST")
        // 独立算一遍总秒数：51
        val totalSec = recs.sumOf { (it.endSec - it.startSec).toLong() }
        assertEquals(51L, totalSec)

        val all = svc.actualMinutes("", "")
        assertEquals(setOf("2007-04-09"), all.keys, "EXTEST records are all on 2007-04-09 (local time)")
        // 51 秒 → 四舍五入到最近分钟 = 1
        assertEquals(1, all["2007-04-09"])
        assertEquals(51L, svc.actualSeconds("", "")["2007-04-09"])

        // 区间过滤（闭区间，ISO 字符串比较）
        assertTrue(svc.actualMinutes("2020-01-01", "2020-12-31").isEmpty())
        assertEquals(1, svc.actualMinutes("2007-04-01", "2007-04-09")["2007-04-09"])
        assertTrue(svc.actualMinutes("2007-04-10", "2007-12-31").isEmpty())

        // 不存在的集合没有 time.tim → 空 map + 一条 message，不抛
        val emptyRoot = tempDir("empty_coll")
        val emptySvc = PlanService(
            object : CollectionWriter by store {
                override val root: String get() = emptyRoot.path
            }
        )
        assertTrue(emptySvc.actualMinutes("", "").isEmpty())
        assertTrue(emptySvc.actualSeconds("", "").isEmpty())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 事务回滚
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 让第 2 次 `createElement` 抛异常的写入器包装：
     * 内部仍然走真实的 `CollectionStore.transaction`（两阶段提交 + discard），
     * 所以断言「集合一个字节都没动」是真的回滚，不是提前 return。
     */
    private class FailOnSecondCreate(private val inner: CollectionWriter) :
        CollectionWriter by inner {
        var attempts = 0

        override fun <T> transaction(block: TxScope.() -> T): T = inner.transaction {
            val self = this
            val proxy = object : TxScope by self {
                override fun createElement(
                    parentSlot: Int,
                    type: Int,
                    title: String,
                    body: String,
                    af: Double,
                    ordinal: Double
                ): Int {
                    attempts++
                    if (attempts > 1) {
                        throw IllegalStateException("simulated failure on element #$attempts")
                    }
                    return self.createElement(parentSlot, type, title, body, af, ordinal)
                }
            }
            proxy.block()
        }
    }

    @Test
    fun aFailingSecondElementRollsBackTheWholeBatch() {
        val root = probe()
        val store = open(root)
        val dir = tempDir("rollback")
        val a = File(dir, "a.html").also { writeUtf8(it, articleHtml) }
        val b = File(dir, "b.html").also {
            writeUtf8(it, "<html><head><title>第二篇</title></head><body><p>第二篇正文。</p></body></html>")
        }

        val failing = FailOnSecondCreate(store)
        val svc = WebImportService(failing)
        val before = TestFx.snapshot(root)

        val report = svc.importWeb(
            WebImportRequest(parentSlot = 7, urls = listOf(a.toURI().toString(), b.toURI().toString()))
        )
        assertFalse(report.ok, "the batch must fail")
        assertEquals(2, report.fetched, "both URLs were fetched")
        assertEquals(0, report.created, "nothing may be reported as created")
        assertTrue(report.newSlots.isEmpty())
        assertEquals(2, failing.attempts, "the second createElement was attempted")
        assertTrue(report.messages.any { it.contains("batch rolled back") },
            report.messages.joinToString("\n"))

        // 真实回滚：集合里每个文件 SHA-256 不变，也没有 .tmp 残留
        assertEquals(before, TestFx.snapshot(root), "a rolled-back batch must not write anything")
        assertTrue(TestFx.leftovers(root).isEmpty(), "no .tmp/.bak leftovers")
        assertEquals(11, store.elementTable().liveCount(), "no element may survive the rollback")
        assertTrue(DefaultBackupService(root.path).verify().isEmpty())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  9. 计划文件格式（plans/*.txt）—— 有格式证据，没有真实样本
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun planFileFormatParsesAndRenders() {
        val text = "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
            "Activity1=0 00:00 阅读\r\nActivity2=0 01:30 写作\r\n" +
            "[Custom]\r\nNote=keep me\r\n"
        val sched = PlanFileCodec.parse(text, "Default schedule")
        assertEquals("Default schedule", sched.name)
        assertEquals(16, sched.hours)
        assertEquals(2, sched.activities.size)
        assertEquals(0, sched.activities[0].startMin)
        assertEquals("阅读", sched.activities[0].text)
        assertEquals(90, sched.activities[1].startMin, "01:30 = 90")
        assertEquals("01:30", sched.activities[1].startHhMm())
        // 时长：下一条开始 − 本条开始；最后一条 = Hours*60 − 开始
        assertEquals(90, sched.durationMinutesOf(0))
        assertEquals(16 * 60 - 90, sched.durationMinutesOf(1))
        assertEquals(16 * 60, sched.totalMinutes())
        // 未知键原样保留（未知 section 头与原版一样被吃掉）
        assertTrue(sched.extras.contains("Note=keep me"), sched.extras.toString())

        val rendered = PlanFileCodec.render(sched)
        assertTrue(rendered.contains("[Length]\r\nHours=16\r\n[Schedule]"), rendered)
        assertTrue(rendered.contains("Activity2=0 01:30 写作"), rendered)
        assertTrue(rendered.contains("Note=keep me"), rendered)
        // 往返稳定
        val again = PlanFileCodec.parse(rendered, "Default schedule")
        assertEquals(sched.activities, again.activities)
        assertEquals(sched.hours, again.hours)

        // 边界：非法小时数 / 非法时刻 / 空文件
        assertEquals(16, PlanFileCodec.parse("[Length]\nHours=99\n", "x").hours)
        assertEquals(16, PlanFileCodec.parse("", "x").hours)
        val bad = PlanFileCodec.parse("[Schedule]\nActivity1=0 nope 没有时刻\n", "x")
        assertEquals(0, bad.activities.single().startMin)
        assertEquals("没有时刻", bad.activities.single().text)
        assertEquals(-1, PlanFileCodec.parseHhMm("25:00"))
        assertEquals(-1, PlanFileCodec.parseHhMm("12:61"))
        assertEquals(1439, PlanFileCodec.parseHhMm("23:59"))
    }

    @Test
    fun plansAddUpdateDeleteOnDatedSchedule() {
        val root = probe()
        val store = open(root)
        val svc = PlanService(store)

        // 造两个日程：一个日期名（2026-12-05），一个普通名字（没有日期概念）
        val planDir = File(root, "plans")
        planDir.mkdirs()
        writeUtf8(
            File(planDir, "2026-12-05.txt"),
            "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
                "Activity1=0 09:00 写报告\r\nActivity2=0 10:00 复习\r\n"
        )
        writeUtf8(
            File(planDir, "Default schedule.txt"),
            "[Length]\r\nHours=16\r\n[Schedule]\r\nActivity1=0 08:00 晨读\r\n"
        )

        // schedules() 含无日期日程；plans() 只返回日期名日程
        assertEquals(2, svc.schedules().size)
        val all = svc.plans("", "")
        assertEquals(2, all.size, "only dated schedules appear in plans(): ${all.map { it.date }}")
        assertEquals("2026-12-05", all[0].date)
        assertEquals("写报告", all[0].activity)
        assertEquals(60, all[0].minutes)
        assertEquals("复习", all[1].activity)
        assertEquals(16 * 60 - 600, all[1].minutes)

        // 区间过滤（闭区间）
        assertTrue(svc.plans("2026-12-01", "2026-12-04").isEmpty())
        assertEquals(2, svc.plans("2026-12-05", "2026-12-05").size)
        assertEquals(2, svc.plans("2026-12-01", "2026-12-31").size)

        // addPlan：追加到日期名日程末尾（开始时刻 = 现有最晚结束 = 16:00）
        val id = svc.addPlan(PlanEntry(id = 0, date = "2026-12-05", slot = 0, activity = "新活动", minutes = 30, done = false))
        assertTrue(id > 0, "addPlan failed: ${svc.messages.joinToString("\n")}")
        val afterAdd = svc.plans("2026-12-05", "2026-12-05")
        assertEquals(3, afterAdd.size)
        val added = afterAdd.single { it.activity == "新活动" }
        // 追加位置 = 现有最晚结束时刻 16:00
        val addedSched = PlanFileCodec.parse(
            File(planDir, "2026-12-05.txt").readText(Charsets.UTF_8), "2026-12-05"
        )
        assertEquals(960, addedSched.activities.last().startMin, "append at 16:00")

        // updatePlan：改文本 + 时长（最后一条 → 调 Hours，小时粒度）
        assertTrue(svc.updatePlan(added.copy(activity = "改名后的活动", minutes = 45)))
        assertEquals("改名后的活动", svc.plans("2026-12-05", "2026-12-05").single { it.id == added.id }.activity)
        assertTrue(File(planDir, "2026-12-05.txt").readText(Charsets.UTF_8).contains("改名后的活动"))

        // 第一条的时长变化把后续活动一起平移
        val first = svc.plans("2026-12-05", "2026-12-05").first { it.activity == "写报告" }
        assertTrue(svc.updatePlan(first.copy(minutes = 90)))
        val shifted = svc.plans("2026-12-05", "2026-12-05")
        assertEquals(90, shifted.single { it.activity == "写报告" }.minutes)
        // 复习原来 10:00 开始，平移 +30 分钟 → 10:30
        val fileText = File(planDir, "2026-12-05.txt").readText(Charsets.UTF_8)
        assertTrue(fileText.contains("10:30 复习"), fileText)

        // deletePlan
        assertTrue(svc.deletePlan(added.id))
        assertEquals(2, svc.plans("2026-12-05", "2026-12-05").size)
        assertFalse(svc.deletePlan(9999), "unknown id must fail, not throw")
        assertFalse(svc.updatePlan(PlanEntry(9999, "2026-12-05", 0, "x", 1, false)))

        // 原版全局目录没有被写（我们只写集合自己的 plans/）
        val globalTouched = PlanService.GLOBAL_PLAN_DIR.isDirectory &&
            PlanService.GLOBAL_PLAN_DIR.listFiles().orEmpty().any { it.name.contains("2026-12-05") }
        assertFalse(globalTouched, "must never write the original plans directory")
    }

    @Test
    fun planDateHelpersBehave() {
        val root = probe()
        val svc = PlanService(open(root))
        assertEquals(0.0, svc.parseDate(""))
        assertEquals(0.0, svc.parseDate("not a date"))
        assertEquals(0.0, svc.parseDate("2026-13-05"))
        val tdt = svc.parseDate("2026-12-05")
        assertTrue(tdt > 40000.0, "TDateTime for 2026 must be > 40000")
        assertEquals("2026-12-05", svc.formatDate(tdt))
        assertEquals("2026-12-05", svc.formatDate(svc.parseDate("2026/12/05")))
        assertEquals("2026-01-02", PlanService.isoDateOrNull("2026-1-2"))
        assertNull(PlanService.isoDateOrNull("Default schedule"))
        assertNull(PlanService.isoDateOrNull(""))
    }
}

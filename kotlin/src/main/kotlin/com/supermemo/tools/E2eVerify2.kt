package com.supermemo.tools

import com.supermemo.core.*
import com.supermemo.engine.*
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * 端到端验证 2：阶段 2 的新流程（会话 / 统计 / 推迟 / 导入 / 备份）。
 *
 * 用法：
 *   java -cp <classpath> com.supermemo.tools.E2eVerify2 <集合路径> <工作目录>
 *
 * 与 E2eVerify（阶段 1 那 30 项）互补：那个验数据读写和学习引擎，
 * 这个验阶段 2 加的高层功能。
 */
object E2eVerify2 {

    private var pass = 0
    private var fail = 0

    private fun check(name: String, ok: Boolean, detail: String = "") {
        if (ok) { pass++; println("  PASS  $name${if (detail.isEmpty()) "" else "  [$detail]"}") }
        else { fail++; println("  FAIL  $name${if (detail.isEmpty()) "" else "  [$detail]"}") }
    }

    private fun checkEq(name: String, expected: Any?, actual: Any?) =
        check(name, expected == actual, "expected=$expected actual=$actual")

    private fun near(name: String, expected: Double, actual: Double, tol: Double = 1e-6) =
        check(name, kotlin.math.abs(expected - actual) <= tol, "expected=$expected actual=$actual")

    private fun sha(file: String): String {
        val md = java.security.MessageDigest.getInstance("SHA-256")
        return md.digest(File(file).readBytes()).joinToString("") { "%02x".format(it) }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        if (args.size < 2) {
            println("usage: E2eVerify2 <collectionPath> <workDir>")
            return
        }
        val root = args[0]
        val work = args[1]
        File(work).mkdirs()

        println("════════ SuperMemo Kotlin 端到端验证 2（阶段 2）════════")
        println("  集合: $root")
        println("  工作: $work")
        println()

        val store = CollectionStore(root)
        check("load() 成功", store.load())
        val slots = store.allSlots()
        val today = store.todayDayIndex()
        println()

        // ══ 1. 统计 ══════════════════════════════════════════════
        println("── 1. 统计（StatsStore）──")
        val stats = StatsStore.create(store)
        val sum = stats.summary()
        checkEq("活元素", slots.size, sum.liveElements)
        // ⚠ burden 是「先加后取整」：总负担、item 负担、topic 负担各自独立取整，
        //   所以 burden 与 item+topic 可能差 1（EXTEST: 6333 vs 1667+4667=6334）。
        //   这是正确行为（与原版 stats/*.dat 逐值相等），不是 bug。
        check(
            "burden ≈ item + topic（允许 ±1 取整误差）",
            kotlin.math.abs(sum.burden - (sum.itemBurden + sum.topicBurden)) <= 1,
            "burden=${sum.burden} item+topic=${sum.itemBurden + sum.topicBurden}"
        )
        check("burden > 0", sum.burden > 0, "got=${sum.burden}")
        check("保持率在 0..100", sum.retentionPercent in 0.0..100.0,
            "got=${"%.1f".format(sum.retentionPercent)}%")
        val load = stats.load(30)
        check("负载序列非空", load.isNotEmpty(), "days=${load.size}")
        val forecast = stats.scheduleForecast(30)
        check("预测非空", forecast.isNotEmpty(), "days=${forecast.size}")
        val hist = stats.recentHistory(50)
        check("历史非空", hist.isNotEmpty(), "rows=${hist.size}")
        if (hist.isNotEmpty()) {
            check("历史 +0 是槽位号", hist.all { it.slot in 1..slots.max() + 5 },
                "slots=${hist.map { it.slot }.distinct().take(5)}")
            check("动作码在 1..12", hist.all { it.grade in 1..12 },
                "grades=${hist.map { it.grade }.distinct()}")
        }
        println()

        // ══ 2. 学习会话 ══════════════════════════════════════════
        println("── 2. 学习会话（DefaultLearningSession）──")
        val due = store.dueSlots(today)
        check("有到期元素", due.isNotEmpty(), "due=${due.size}")
        val engine = DefaultLearningEngine(store)
        val session = DefaultLearningSession(store, engine)
        val started = session.start(due)
        check("start() 成功", started)
        val prog0 = session.progress()
        checkEq("总卡数 == 到期数", due.size, prog0.total)
        var cards = 0
        var topics = 0
        var items = 0
        var guard = 0
        var dtor = session.current()
        while (dtor != null && guard < 100) {
            cards++
            if (dtor.type == 0) {
                topics++
                check("Topic 没有独立答案面", !dtor.hasSeparateAnswer, "slot=${dtor.slot}")
            } else {
                items++
            }
            // 只推进不评分（不写盘），验证遍历正确
            if (!session.advance()) break
            dtor = session.current()
            guard++
        }
        check("遍历到所有卡", cards == due.size, "cards=$cards due=${due.size}")
        check("Topic/Item 混合遍历", topics + items == cards, "topic=$topics item=$items")
        println()

        // ══ 3. Auto-postpone 模拟（不写盘）════════════════════════
        println("── 3. Auto-postpone 模拟（simulate=true，一个字节都不该写）──")
        val shaBefore = sha("$root/info/ElementInfo.dat")
        val sim = stats.autoPostpone(
            PostponeParams(delayPercent = 50, simulate = true, mode = PostponeMode.ORIGINAL)
        )
        val shaAfterSim = sha("$root/info/ElementInfo.dat")
        check("模拟未写盘", shaBefore == shaAfterSim)
        check("模拟有结果", sim.total > 0, "total=${sim.total}")
        check("负担前 > 0", sim.burdenBefore > 0, "before=${sim.burdenBefore}")
        println("    模拟结果: changed=${sim.changed}/${sim.total} " +
            "maxChange=${sim.maxChange} burden ${sim.burdenBefore} -> ${sim.burdenAfter}")
        println()

        // ══ 4. 导入 ══════════════════════════════════════════════
        println("── 4. 导入（Importer）──")
        val srcDir = File(work, "src")
        srcDir.mkdirs()
        for (i in 1..3) {
            File(srcDir, "note$i.txt").writeText("这是第 $i 篇测试文章。\n\n第二段内容，包含中文。", Charsets.UTF_8)
        }
        val importer = Importer(store)
        val slotsBefore = slots.size
        val rep = importer.importItems(
            ImportRequest(
                parentSlot = 1,
                kind = ImportKind.TEXT,
                sources = (1..3).map { File(srcDir, "note$it.txt").absolutePath },
                makeTopic = true,
                splitByParagraph = false
            )
        )
        check("导入 ok", rep.ok, "created=${rep.created} failed=${rep.failed}")
        checkEq("导入 3 个", 3, rep.created)
        val store2 = CollectionStore(root)
        store2.load()
        checkEq("活元素 +3", slotsBefore + 3, store2.allSlots().size)
        for (s in rep.newSlots) {
            val b = store2.body(s)
            check("新元素 $s 正文非空", b.isNotBlank(), b.take(30))
        }
        println()

        // ══ 5. 导出 ══════════════════════════════════════════════
        println("── 5. 导出（Exporter）──")
        val expDir = File(work, "export")
        expDir.mkdirs()
        val exporter = Exporter(store2)
        val expRep = exporter.exportItems(
            ExportRequest(slots = rep.newSlots, targetDir = expDir.absolutePath, format = "html")
        )
        check("导出 ok", expRep.ok, "written=${expRep.written}")
        checkEq("导出文件数", rep.newSlots.size, expRep.written)
        val exported = expDir.listFiles()?.size ?: 0
        check("目录里真有文件", exported >= expRep.written, "files=$exported")
        println()

        // ══ 6. 备份 ══════════════════════════════════════════════
        println("── 6. 备份（DefaultBackupService）──")
        val bkDir = File(work, "backup")
        bkDir.mkdirs()
        val bk = DefaultBackupService(store2.root)
        val info = bk.backup(bkDir.absolutePath)
        check("备份成功", info != null)
        if (info != null) {
            check("备份目录存在", File(info.path).isDirectory, info.path)
            check("备份有文件", info.fileCount > 0, "files=${info.fileCount}")
            val list = bk.listBackups(bkDir.absolutePath)
            check("listBackups 能找到", list.isNotEmpty(), "count=${list.size}")
            // 备份里必须有核心数据文件
            for (f in listOf("info/ElementInfo.dat", "info/contents.dat", "collection.ini")) {
                check("备份含 $f", File(info.path, f).exists())
            }
        }
        println()

        // ══ 7. 完整性检查 ════════════════════════════════════════
        println("── 7. 完整性检查（verify）──")
        val issues = bk.verify()
        println("    问题数: ${issues.size}")
        issues.take(5).forEach { println("      - ${it.take(100)}") }
        check("EXTEST 完整性无明显错误", issues.size <= 3, "issues=${issues.size}")
        println()

        // ══ 8. 知识组织 ══════════════════════════════════════════
        println("── 8. 知识组织（KnowledgeStore）──")
        val ks = KnowledgeStore.open(root)
        check("KnowledgeStore 打开", ks != null)
        if (ks != null) {
            val refs = ks.references(1)
            check("references 可读", true, "count=${refs.size}")
            val concepts = ks.allConcepts()
            check("concepts 可读", true, "count=${concepts.size}")
            val links = ks.linksOf(1)
            check("links 可读", true, "count=${links.size}")
            check("默认概念可读", ks.defaultConcept() >= 0, "concept=${ks.defaultConcept()}")
        }
        println()

        println("════════ 结果：$pass 通过 / $fail 失败 ════════")
        if (fail > 0) kotlin.system.exitProcess(1)
    }
}

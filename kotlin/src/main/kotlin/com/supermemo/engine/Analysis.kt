package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.data.CT
import com.supermemo.data.TDateTime
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Analysis —— 知识库健康分析 + 学习统计直方图
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 先说清一件事（诚实原则）─────────────────────────────────────────────────
 * 原版 `uAnalysisDlg.pas` **不是**「知识库健康分析」。它是一张学习统计图表窗口：
 * AF / 间隔 / 重复次数直方图、稳定化曲线、3D 曲面、保留率矩阵、时间序列
 * （见该文件里的 AnaAFHist / AnaIvalHist / AnaRepHist / AnaStabCurve /
 * AnaRecallCurve / AnaExportCsv）。任务书里描述的「重复/孤儿/过时/结构」检查
 * 在原版里没有对应窗体 —— 那是**本工程新增**的健康检查，不是移植。
 *
 * 因此本文件分两部分，报告里逐项标注来源：
 *   A. [health]  —— **新增**：重复正文 / 孤儿元素 / 过时 Topic / 结构自洽检查；
 *   B. [stats]   —— **移植**：uAnalysisDlg 的 AF×5→30 桶、间隔→21 桶、
 *                   重复次数直方图、R(t)=exp(-2.5t) 回忆曲线、CSV 导出格式。
 *
 * ── 数据来源 ───────────────────────────────────────────────────────────────
 * 全部走 [AnalysisSource]：生产环境用 [CollectionStoreSource] 适配
 * `CollectionStore`（contents.dat / ElementInfo.dat / priority.sub /
 * RepetitionHistory.dat），测试可以喂内存实现 —— 见 ToolsTest。
 *
 * ── 纯函数 ─────────────────────────────────────────────────────────────────
 * 不写盘（导出除外，导出目标由调用方指定）、不弹 UI、可重入。
 */
object Analysis {

    // ══════════════════════════════════════════════════════════════════════
    //  1. 数据源
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 分析需要的最小集合视图。
     *
     * `contents.dat` 的行号 = 槽位号（1-based）；没有这一行的元素算「不在树里」。
     */
    interface AnalysisSource {
        val root: String
        fun liveSlots(): List<Int>
        fun element(slot: Int): ElementView?
        fun queue(): List<Int>

        /** contents 里的直接子元素（沿 first/next 链，越界安全） */
        fun childrenOf(slot: Int): List<Int>
        fun parentOf(row: Int): Int
        fun firstChildOf(row: Int): Int
        fun nextSiblingOf(row: Int): Int
        fun childCountField(row: Int): Int
        fun descendantCountField(row: Int): Int
        fun contentsRows(): Int
        fun isDeadRow(row: Int): Boolean

        /** 元素 +40（最后一条 RepetitionHistory 行号，0 = 无） */
        fun historyRowOf(slot: Int): Int
        fun historyRowCount(): Int
        fun todayDayIndex(): Int
        fun dayZero(): Double

        /** `stats/<name>.dat`（retention / burden / memorized …），没有返回空 */
        fun statsSeries(name: String): List<Int>
    }

    /** `CollectionStore` → [AnalysisSource]。 */
    class CollectionStoreSource(private val store: CollectionStore) : AnalysisSource {
        override val root: String get() = store.root
        override fun liveSlots(): List<Int> = store.allSlots()
        override fun element(slot: Int): ElementView? = store.element(slot)
        override fun queue(): List<Int> = store.queueRaw()
        override fun childrenOf(slot: Int): List<Int> = store.childrenOf(slot)

        private fun cont() = store.contentsBuffer()
        override fun parentOf(row: Int): Int = cont().parentOf(row)
        override fun firstChildOf(row: Int): Int =
            if (row in 1..cont().rows) cont().word(row, CT.FIRST) else 0

        override fun nextSiblingOf(row: Int): Int =
            if (row in 1..cont().rows) cont().word(row, CT.NEXT) else 0

        override fun childCountField(row: Int): Int =
            if (row in 1..cont().rows) cont().word(row, CT.CHILD_COUNT) else 0

        override fun descendantCountField(row: Int): Int =
            if (row in 1..cont().rows) cont().word(row, CT.DESC) else 0

        override fun contentsRows(): Int = cont().rows
        override fun isDeadRow(row: Int): Boolean = cont().isDeadRow(row)
        override fun historyRowOf(slot: Int): Int = store.info(slot)?.lastHistoryRow ?: 0
        override fun historyRowCount(): Int =
            store.repetitionHistory().size / Statistics.HISTORY_ROW_SIZE

        override fun todayDayIndex(): Int = store.todayDayIndex()
        override fun dayZero(): Double = store.dayZero()

        override fun statsSeries(name: String): List<Int> {
            val f = File(store.root, "stats${File.separator}$name.dat")
            if (!f.isFile) return emptyList()
            return runCatching { Statistics.parseStats(f.readBytes()) }.getOrDefault(emptyList())
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 结果模型
    // ══════════════════════════════════════════════════════════════════════

    enum class Kind(val label: String) {
        DUPLICATE("重复内容"),
        ORPHAN("孤儿元素"),
        STALE("过时元素"),
        STRUCTURE("结构问题")
    }

    enum class Severity(val label: String) { INFO("提示"), WARNING("警告"), ERROR("错误") }

    data class Issue(
        val kind: Kind,
        val severity: Severity,
        val title: String,
        val detail: String,
        val slots: List<Int> = emptyList()
    ) {
        /** 点击跳转用：优先第一个槽位 */
        val jumpSlot: Int get() = slots.firstOrNull() ?: 0
    }

    /** 一组重复正文 */
    data class DuplicateGroup(
        val exact: Boolean,
        val slots: List<Int>,
        val sample: String,
        val chars: Int
    )

    data class Options(
        val staleDays: Int = 365,
        val minDuplicateChars: Int = 40,
        val prefixChars: Int = 160,
        /** 公共前缀 / 较长长度 ≥ 这个值算「高度相似」 */
        val similarity: Double = 0.85,
        val checkDuplicates: Boolean = true,
        val checkOrphans: Boolean = true,
        val checkStale: Boolean = true,
        val checkStructure: Boolean = true
    )

    data class Stats(
        val live: Int,
        val topics: Int,
        val items: Int,
        val tasks: Int,
        val concepts: Int,
        val retired: Int,
        val pending: Int,
        val afHistogram: List<Int>,
        val intervalHistogram: List<Int>,
        val repsHistogram: List<Int>,
        val recallCurve: List<Double>,
        val retentionPercent: Double,
        val burdenPerMille: Long,
        val averageInterval: Double,
        val collectionDay: Int
    )

    data class Report(
        val root: String,
        val generatedAt: String,
        val options: Options,
        val issues: List<Issue>,
        val duplicates: List<DuplicateGroup>,
        val stats: Stats
    ) {
        fun byKind(): Map<Kind, List<Issue>> =
            issues.groupBy { it.kind }.mapValues { it.value }

        fun count(kind: Kind): Int = issues.count { it.kind == kind }

        val ok: Boolean get() = issues.none { it.severity == Severity.ERROR }

        fun summary(): String {
            if (issues.isEmpty()) return "知识库健康：没有发现问题（${stats.live} 个活元素）"
            val parts = Kind.values().mapNotNull { k ->
                val n = count(k)
                if (n == 0) null else "${k.label} $n"
            }
            return "共 ${issues.size} 个问题：" + parts.joinToString("，")
        }

        /** 纯文本报告（「导出报告」按钮用，也方便贴进任务报告） */
        fun toText(): String {
            val sb = StringBuilder()
            sb.appendLine("# SuperMemo 知识库健康分析")
            sb.appendLine("# collection=$root")
            sb.appendLine("# generated=$generatedAt")
            sb.appendLine("# 活元素=${stats.live}  Topic=${stats.topics}  Item=${stats.items}  " +
                "Task=${stats.tasks}  Concept=${stats.concepts}  退役=${stats.retired}  " +
                "未排程=${stats.pending}")
            sb.appendLine("# 平均间隔=${fmt(stats.averageInterval)} 天  burden/1000=${stats.burdenPerMille}  " +
                "保留率=${fmt(stats.retentionPercent)}%  集合第 ${stats.collectionDay} 天")
            sb.appendLine()
            sb.appendLine("[duplicates]")
            sb.appendLine("kind\tslots\tchars\tsample")
            duplicates.forEach { g ->
                sb.appendLine(
                    (if (g.exact) "exact" else "similar") + "\t" +
                        g.slots.joinToString(",") + "\t" + g.chars + "\t" +
                        g.sample.replace('\t', ' ').replace('\n', ' ')
                )
            }
            sb.appendLine()
            Kind.values().forEach { k ->
                val list = issues.filter { it.kind == k }
                if (list.isEmpty()) return@forEach
                sb.appendLine("[${k.name.lowercase()}]")
                sb.appendLine("severity\tslots\ttitle\tdetail")
                list.forEach { i ->
                    sb.appendLine(
                        i.severity.name + "\t" + i.slots.joinToString(",") + "\t" +
                            i.title.replace('\t', ' ') + "\t" +
                            i.detail.replace('\t', ' ').replace('\n', ' ')
                    )
                }
                sb.appendLine()
            }
            sb.appendLine("[af_histogram]")
            sb.appendLine((0 until stats.afHistogram.size).joinToString("\n") {
                fmt(it / 5.0) + "\t" + stats.afHistogram[it]
            })
            sb.appendLine()
            sb.appendLine("[interval_histogram]")
            sb.appendLine((0 until stats.intervalHistogram.size).joinToString("\n") {
                "$it\t" + stats.intervalHistogram[it]
            })
            sb.appendLine()
            sb.appendLine("[reps_histogram]")
            sb.appendLine((0 until stats.repsHistogram.size).joinToString("\n") {
                "$it\t" + stats.repsHistogram[it]
            })
            sb.appendLine()
            sb.appendLine("[recall_curve]")
            sb.appendLine((0 until stats.recallCurve.size).joinToString("\n") {
                "$it\t" + fmt(stats.recallCurve[it])
            })
            return sb.toString()
        }

        /**
         * CSV 导出。分节格式与 `uAnalysisDlg.AnaExportCsv` 一致
         * （`[elements]` 段因为本报告不保留逐元素明细而省略，其余节照搬）。
         */
        fun toCsv(): String {
            val sb = StringBuilder()
            sb.appendLine("# SuperMemo 19 reconstruction — analysis dump")
            sb.appendLine("# collection=$root")
            sb.appendLine("# generated=$generatedAt")
            sb.appendLine()
            sb.appendLine("[health]")
            sb.appendLine("kind,severity,slots,title,detail")
            issues.forEach { i ->
                sb.appendLine(
                    i.kind.name + "," + i.severity.name + ",\"" +
                        i.slots.joinToString(" ") + "\",\"" +
                        i.title.replace("\"", "'") + "\",\"" +
                        i.detail.replace("\"", "'").replace('\n', ' ') + "\""
                )
            }
            sb.appendLine()
            sb.appendLine("[duplicates]")
            sb.appendLine("exact,slots,chars,sample")
            duplicates.forEach { g ->
                sb.appendLine(
                    g.exact.toString() + ",\"" + g.slots.joinToString(" ") + "\"," + g.chars +
                        ",\"" + g.sample.replace("\"", "'").replace('\n', ' ') + "\""
                )
            }
            sb.appendLine()
            sb.appendLine("[repetition_histogram]")
            sb.appendLine("reps,count")
            for (i in stats.repsHistogram.indices) sb.appendLine("$i,${stats.repsHistogram[i]}")
            sb.appendLine()
            sb.appendLine("[af_histogram]")
            sb.appendLine("af,count")
            for (i in stats.afHistogram.indices) {
                sb.appendLine(fmt(i / 5.0) + "," + stats.afHistogram[i])
            }
            sb.appendLine()
            sb.appendLine("[interval_histogram]")
            sb.appendLine("interval_days,count")
            for (i in stats.intervalHistogram.indices) {
                sb.appendLine("$i,${stats.intervalHistogram[i]}")
            }
            sb.appendLine()
            sb.appendLine("[recall_curve]")
            sb.appendLine("t,recall")
            for (i in stats.recallCurve.indices) sb.appendLine("$i," + fmt(stats.recallCurve[i]))
            return sb.toString()
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 主入口
    // ══════════════════════════════════════════════════════════════════════

    fun analyze(store: CollectionStore, options: Options = Options()): Report =
        analyze(CollectionStoreSource(store), options)

    fun analyze(source: AnalysisSource, options: Options = Options()): Report {
        val issues = ArrayList<Issue>()
        val duplicates = ArrayList<DuplicateGroup>()

        val live = source.liveSlots()
        val elements = HashMap<Int, ElementView>()
        for (s in live) source.element(s)?.let { elements[s] = it }

        val queue = source.queue()
        val queueSet = queue.toHashSet()

        // ── 重复内容 ──────────────────────────────────────────────────
        if (options.checkDuplicates) {
            duplicates.addAll(findDuplicates(elements, options))
            for (g in duplicates) {
                issues.add(
                    Issue(
                        kind = Kind.DUPLICATE,
                        severity = Severity.WARNING,
                        title = if (g.exact) "正文完全相同（${g.slots.size} 个元素）"
                        else "正文高度相似（${g.slots.size} 个元素）",
                        detail = "槽位 ${g.slots.joinToString(", ")}；" +
                            "正文 ${g.chars} 字：${g.sample}",
                        slots = g.slots
                    )
                )
            }
        }

        // ── 孤儿元素 ──────────────────────────────────────────────────
        if (options.checkOrphans) {
            issues.addAll(findOrphans(source, elements, queueSet))
        }

        // ── 过时元素 ──────────────────────────────────────────────────
        if (options.checkStale) {
            issues.addAll(findStale(elements, source, options))
        }

        // ── 结构问题 ──────────────────────────────────────────────────
        if (options.checkStructure) {
            issues.addAll(findStructural(source, elements, queue, queueSet))
        }

        val stats = buildStats(source, elements)
        return Report(
            root = source.root,
            generatedAt = TDateTime.toJavaDate(TDateTime.now()).toString(),
            options = options,
            issues = issues.sortedWith(
                compareBy({ it.kind.ordinal }, { -it.severity.ordinal }, { it.jumpSlot })
            ),
            duplicates = duplicates.sortedByDescending { it.slots.size },
            stats = stats
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 重复内容
    // ══════════════════════════════════════════════════════════════════════

    /** 正文归一化：去 HTML 标签 + 解实体 + 压缩空白 + 小写。 */
    fun normalize(text: String): String {
        if (text.isEmpty()) return ""
        val noTags = ScriptEngine.stripHtml(text)
        return noTags.lowercase().replace(Regex("\\s+"), " ").trim()
    }

    /**
     * 找重复正文。
     *
     * 两个层次：
     *   1. **exact**：归一化后完全相同（且长度 ≥ minDuplicateChars）。
     *   2. **similar**：归一化后前 [Options.prefixChars] 字相同，且
     *      公共前缀 / 较长正文 ≥ [Options.similarity]。
     *
     * 只比较 Topic / Item（Task / Concept 的正文不是学习内容；硬要查会把
     * 概念说明误报成重复）。空正文 / 太短正文直接跳过。
     */
    fun findDuplicates(
        elements: Map<Int, ElementView>,
        options: Options = Options()
    ): List<DuplicateGroup> {
        val norm = LinkedHashMap<Int, String>()
        for ((slot, e) in elements) {
            if (e.type != ElementType.TOPIC && e.type != ElementType.ITEM) continue
            val n = normalize(e.body)
            if (n.length < options.minDuplicateChars) continue
            norm[slot] = n
        }
        val groups = ArrayList<DuplicateGroup>()

        // 1) exact
        val byExact = norm.entries.groupBy { it.value }
        val exactSlots = HashSet<Int>()
        for ((text, entries) in byExact) {
            if (entries.size < 2) continue
            val slots = entries.map { it.key }.sorted()
            exactSlots.addAll(slots)
            groups.add(
                DuplicateGroup(
                    exact = true,
                    slots = slots,
                    sample = snippet(text),
                    chars = text.length
                )
            )
        }

        // 2) similar（跳过已经 exact 的元素）
        if (options.similarity > 0.0 && options.prefixChars > 0) {
            val rest = norm.filterKeys { it !in exactSlots }
            val byPrefix = rest.entries.groupBy {
                it.value.take(options.prefixChars.coerceAtMost(it.value.length))
            }
            for ((_, entries) in byPrefix) {
                if (entries.size < 2 || entries.size > 200) continue
                val used = HashSet<Int>()
                for (i in entries.indices) {
                    val a = entries[i]
                    if (a.key in used) continue
                    val cluster = mutableListOf(a.key to a.value)
                    for (j in i + 1 until entries.size) {
                        val b = entries[j]
                        if (b.key in used) continue
                        if (similarity(a.value, b.value) >= options.similarity) {
                            cluster.add(b.key to b.value)
                        }
                    }
                    if (cluster.size >= 2) {
                        // 一簇里可能还有更远的元素逐个并进来
                        var added = true
                        while (added) {
                            added = false
                            for (e2 in entries) {
                                if (e2.key in used || cluster.any { it.first == e2.key }) continue
                                if (cluster.any { similarity(it.second, e2.value) >= options.similarity }) {
                                    cluster.add(e2.key to e2.value)
                                    added = true
                                }
                            }
                        }
                        cluster.forEach { used.add(it.first) }
                        val slots = cluster.map { it.first }.sorted()
                        groups.add(
                            DuplicateGroup(
                                exact = false,
                                slots = slots,
                                sample = snippet(cluster.first().second),
                                chars = cluster.minOf { it.second.length }
                            )
                        )
                    } else {
                        used.add(a.key)
                    }
                }
            }
        }
        return groups
    }

    /** 公共前缀占比 */
    private fun similarity(a: String, b: String): Double {
        if (a.isEmpty() && b.isEmpty()) return 1.0
        val n = minOf(a.length, b.length)
        var i = 0
        while (i < n && a[i] == b[i]) i++
        val prefix = i.toDouble()
        return prefix / maxOf(a.length, b.length)
    }

    private fun snippet(s: String): String {
        val t = s.replace('\n', ' ')
        return if (t.length <= 90) t else t.take(90) + "…"
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. 孤儿元素
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 孤儿 = 活元素，满足：
     *   · 不在 contents 树里（行不存在 / 是死行 / 从根走不到），**并且**
     *   · 不在 priority.sub 队列里。
     *
     * 「从根走不到」用 contents 的 childrenOf 做 BFS；根 = 第一个
     * parent=0 的活行。跟队列无关的「树里没父」单独算结构问题，不重复报。
     */
    fun findOrphans(
        source: AnalysisSource,
        elements: Map<Int, ElementView>,
        queueSet: Set<Int>
    ): List<Issue> {
        val rows = source.contentsRows()
        val rootRow = findRootRow(source, elements.keys)
        val reachable = HashSet<Int>()
        if (rootRow > 0) {
            val dq = ArrayDeque<Int>()
            dq.add(rootRow)
            reachable.add(rootRow)
            var guard = 0
            val limit = rows.coerceAtLeast(1) + 1
            while (dq.isNotEmpty() && guard < limit * 4) {
                val cur = dq.removeFirst()
                guard++
                for (c in source.childrenOf(cur)) {
                    if (c in 1..rows && reachable.add(c)) dq.add(c)
                }
            }
        }

        val out = ArrayList<Issue>()
        for ((slot, e) in elements) {
            if (e.isRetired) continue
            if (slot in queueSet) continue
            val inTree = slot in 1..rows && !source.isDeadRow(slot) && slot in reachable
            if (inTree) continue
            val why = when {
                slot !in 1..rows -> "contents.dat 里没有这一行"
                source.isDeadRow(slot) -> "contents 行是死行（flags<>0）"
                else -> "从根元素走不到（父链断开）"
            }
            out.add(
                Issue(
                    Kind.ORPHAN,
                    Severity.WARNING,
                    "孤儿元素 #$slot「${e.title.take(60)}」",
                    "$why，也不在 priority.sub 队列里（不会出现在学习/浏览队列）",
                    listOf(slot)
                )
            )
        }
        return out
    }

    private fun findRootRow(source: AnalysisSource, liveSlots: Collection<Int>): Int {
        val rows = source.contentsRows()
        for (s in liveSlots.sorted()) {
            if (s in 1..rows && !source.isDeadRow(s) && source.parentOf(s) == 0) return s
        }
        return 0
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 过时元素
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 过时 Topic：活、未退役、最近一次重复在 [Options.staleDays] 天以前。
     * 用集合日号算天数（TDateTime 只留日期），不拿系统时区抖。
     */
    fun findStale(
        elements: Map<Int, ElementView>,
        source: AnalysisSource,
        options: Options
    ): List<Issue> {
        val today = source.dayZero() + source.todayDayIndex()
        val out = ArrayList<Issue>()
        for ((slot, e) in elements) {
            if (e.type != ElementType.TOPIC) continue
            if (e.isRetired) continue
            if (e.lastRep <= 0.0) continue
            val days = (Math.floor(today) - Math.floor(e.lastRep)).toInt()
            if (days <= options.staleDays) continue
            out.add(
                Issue(
                    Kind.STALE,
                    Severity.INFO,
                    "过时 Topic #$slot「${e.title.take(60)}」",
                    "上次重复在 $days 天前（阈值 ${options.staleDays} 天），间隔 ${e.interval} 天，" +
                        "重复 ${e.reps} 次",
                    listOf(slot)
                )
            )
        }
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 结构问题
    // ══════════════════════════════════════════════════════════════════════

    fun findStructural(
        source: AnalysisSource,
        elements: Map<Int, ElementView>,
        queue: List<Int>,
        queueSet: Set<Int>
    ): List<Issue> {
        val out = ArrayList<Issue>()
        val rows = source.contentsRows()

        // 1) 父链成环
        for (slot in elements.keys.sorted()) {
            val cycle = parentCycle(source, slot, rows)
            if (cycle != null) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.ERROR,
                        "contents 父链成环（起点 #$slot）",
                        "父链：" + cycle.joinToString(" → "),
                        cycle
                    )
                )
            }
        }

        // 2) 子链成环 / 子链越界
        for (row in 1..rows) {
            if (source.isDeadRow(row)) continue
            val seen = HashSet<Int>()
            var cur = source.firstChildOf(row)
            var steps = 0
            while (cur in 1..rows) {
                if (!seen.add(cur)) {
                    out.add(
                        Issue(
                            Kind.STRUCTURE,
                            Severity.ERROR,
                            "contents 子链成环（父 #$row）",
                            "子链在第 $steps 步回到 #$cur",
                            listOf(row, cur)
                        )
                    )
                    break
                }
                if (steps++ > rows) {
                    out.add(
                        Issue(
                            Kind.STRUCTURE,
                            Severity.ERROR,
                            "contents 子链过长（父 #$row）",
                            "沿 nextSibling 走了超过 ${rows} 步仍未到链尾",
                            listOf(row)
                        )
                    )
                    break
                }
                cur = source.nextSiblingOf(cur)
            }
        }

        // 3) 直接子数 / 子孙数不一致
        for (slot in elements.keys.sorted()) {
            val kids = source.childrenOf(slot)
            val field = source.childCountField(slot)
            if (kids.size != field) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.WARNING,
                        "children 计数不符 #$slot",
                        "contents +25 = $field，实际子链 = ${kids.size}（原版会少画/多画展开框）",
                        listOf(slot)
                    )
                )
            }
            val actual = subtreeSize(source, slot, rows)
            val descField = source.descendantCountField(slot)
            if (actual >= 0 && actual != descField) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.WARNING,
                        "子孙计数不符 #$slot",
                        "contents +21 = $descField，实际子孙 = $actual",
                        listOf(slot)
                    )
                )
            }
        }

        // 4) 死行还挂着子元素
        for (row in 1..rows) {
            if (!source.isDeadRow(row)) continue
            val f = source.firstChildOf(row)
            if (f != 0) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.ERROR,
                        "死行还有子元素 #$row",
                        "flags<>0 的行 firstChild=$f（原版会忽略它，子元素变孤儿）",
                        listOf(row)
                    )
                )
            }
        }

        // 5) 多个根
        val roots = elements.keys.filter {
            it in 1..rows && !source.isDeadRow(it) && source.parentOf(it) == 0
        }.sorted()
        if (roots.size > 1) {
            out.add(
                Issue(
                    Kind.STRUCTURE,
                    Severity.WARNING,
                    "多个根元素（${roots.size} 个）",
                    "parent=0 的活元素：${roots.joinToString(", ")}；原版只认第一个当根",
                    roots
                )
            )
        }

        // 6) 历史行号越界
        val histRows = source.historyRowCount()
        for ((slot, e) in elements) {
            val h = source.historyRowOf(slot)
            if (h > histRows || h < 0) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.WARNING,
                        "历史行号越界 #$slot",
                        "元素 +40 = $h，RepetitionHistory 只有 $histRows 行",
                        listOf(slot)
                    )
                )
            }
        }

        // 7) 队列问题
        val liveSet = elements.keys
        for (s in queue) {
            if (s !in liveSet) {
                out.add(
                    Issue(
                        Kind.STRUCTURE,
                        Severity.WARNING,
                        "队列里有非活元素 #$s",
                        "priority.sub 里出现空槽/已删除元素（原版队列写入会被整体拒绝）",
                        listOf(s)
                    )
                )
            }
        }
        val missing = liveSet.filter { it !in queueSet }.sorted()
        if (missing.isNotEmpty()) {
            out.add(
                Issue(
                    Kind.STRUCTURE,
                    Severity.WARNING,
                    "活元素不在队列里（${missing.size} 个）",
                    "priority.sub 缺：${missing.joinToString(", ")}；新元素不会进学习队列",
                    missing
                )
            )
        }
        return out
    }

    /** 沿 parent 链向上，发现重复行则返回环的路径；无环返回 null。 */
    private fun parentCycle(source: AnalysisSource, startSlot: Int, rows: Int): List<Int>? {
        val path = ArrayList<Int>()
        val index = HashMap<Int, Int>()
        var cur = startSlot
        var guard = 0
        val limit = rows + 2
        while (cur in 1..rows && guard++ <= limit) {
            val seenAt = index[cur]
            if (seenAt != null) {
                return path.subList(seenAt, path.size) + cur
            }
            index[cur] = path.size
            path.add(cur)
            cur = source.parentOf(cur)
        }
        return null
    }

    /** 子树大小；检测到环返回 -1。 */
    private fun subtreeSize(source: AnalysisSource, slot: Int, rows: Int): Int {
        val visited = HashSet<Int>()
        val stack = ArrayDeque<Int>()
        stack.addLast(slot)
        visited.add(slot)
        var count = 0
        var guard = 0
        val limit = rows * 2 + 4
        while (stack.isNotEmpty()) {
            if (guard++ > limit) return -1
            val cur = stack.removeLast()
            for (c in source.childrenOf(cur)) {
                if (c !in 1..rows) continue
                if (!visited.add(c)) return -1
                count++
                stack.addLast(c)
            }
        }
        return count
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 统计（移植 uAnalysisDlg 的直方图口径）
    // ══════════════════════════════════════════════════════════════════════

    const val AF_BINS = 30        // AF×5 → 0..29（uAnalysisDlg.AnaAFHist）
    const val INTERVAL_BINS = 21  // 间隔天数 0..20（AnaIvalHist）
    const val REPS_BINS = 21      // 重复次数（AnaHist，uAnalysisDlg 的 AnaBuildHist 也是 21）
    const val CURVE_POINTS = 21   // 回忆曲线 0..20（AnaRecallCurve）

    private fun buildStats(source: AnalysisSource, elements: Map<Int, ElementView>): Stats {
        val reps = IntArray(REPS_BINS)
        val intervals = IntArray(INTERVAL_BINS)
        val afs = IntArray(AF_BINS)
        var burden = 0.0
        var intervalSum = 0L
        var intervalN = 0
        var retired = 0
        var pending = 0

        for (e in elements.values) {
            if (e.isRetired) retired++
            else if (e.reps == 0 && e.interval == 0) pending++

            reps[e.reps.coerceIn(0, REPS_BINS - 1)]++
            intervals[e.interval.coerceIn(0, INTERVAL_BINS - 1)]++
            afs[(e.af * 5).toInt().coerceIn(0, AF_BINS - 1)]++

            if (!e.isRetired && (e.type == ElementType.TOPIC || e.type == ElementType.ITEM)) {
                if (e.interval > 0) {
                    burden += 1.0 / e.interval
                    intervalSum += e.interval
                    intervalN++
                }
            }
        }

        val retention = source.statsSeries("retention")
        val retentionPercent = if (retention.isEmpty()) 0.0
        else retention.last() / (Statistics.RETENTION_SCALE / 100.0)

        val curve = (0 until CURVE_POINTS).map { i ->
            Math.exp(-2.5 * (i.toDouble() / (CURVE_POINTS - 1)))
        }

        return Stats(
            live = elements.size,
            topics = elements.values.count { it.type == ElementType.TOPIC },
            items = elements.values.count { it.type == ElementType.ITEM },
            tasks = elements.values.count { it.type == ElementType.TASK },
            concepts = elements.values.count { it.type == ElementType.CONCEPT },
            retired = retired,
            pending = pending,
            afHistogram = afs.toList(),
            intervalHistogram = intervals.toList(),
            repsHistogram = reps.toList(),
            recallCurve = curve,
            retentionPercent = retentionPercent,
            burdenPerMille = Math.round(burden * 1000.0),
            averageInterval = if (intervalN == 0) 0.0 else intervalSum.toDouble() / intervalN,
            collectionDay = source.todayDayIndex()
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  9. 导出
    // ══════════════════════════════════════════════════════════════════════

    /** 写纯文本报告（UTF-8，覆盖）。失败返回错误信息，成功返回 null。 */
    fun exportText(report: Report, path: String): String? = runCatching {
        val f = File(path)
        f.parentFile?.mkdirs()
        f.writeText(report.toText(), Charsets.UTF_8)
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }

    /** 写 CSV（UTF-8，覆盖）。 */
    fun exportCsv(report: Report, path: String): String? = runCatching {
        val f = File(path)
        f.parentFile?.mkdirs()
        f.writeText(report.toCsv(), Charsets.UTF_8)
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }

    private fun fmt(v: Double): String =
        if (v == Math.floor(v) && !v.isInfinite()) v.toLong().toString()
        else String.format(java.util.Locale.ROOT, "%.4f", v).trimEnd('0').trimEnd('.')
}

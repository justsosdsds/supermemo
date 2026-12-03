package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementView
import com.supermemo.core.QueueStats
import com.supermemo.core.TreeNode
import com.supermemo.core.TxScope
import com.supermemo.data.ComponCodec
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.ElementInfo
import com.supermemo.data.ElementTable
import com.supermemo.data.ElementTypeValues
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TDateTime
import com.supermemo.data.WorkloadFile
import java.io.File
import kotlin.jvm.JvmName

/**
 * 集合存储 —— `CollectionReader` + `CollectionWriter` 的唯一实现。
 *
 * 转译来源：
 *   · 读侧：`smcollection.pas`（ElementInfo / contents / 文本池 / 组件 / 历史 / 队列）
 *   · 写侧：`smwrite.pas` + `smtextreg.pas` + `smcomponwr.pas` + `smextract.CommitFiles`
 *
 * ── 用法 ──────────────────────────────────────────────────────────────
 * ```kotlin
 * val store = CollectionStore.open("C:\\collection") ?: return   // 构造 + load
 * val tree = store.buildTree()
 * store.transaction {
 *     val slot = createElement(parentSlot = 2, type = 1, title = "Q", body = "A")
 *     putSchedule(slot, reps = 1, interval = 1, af = 3.92, ratio = 1.0,
 *                 lastRep = TDateTime.now(), lastHistoryRow = 0)
 * }
 * ```
 *
 * ── 线程 ──────────────────────────────────────────────────────────────
 * 非线程安全，所有调用放在同一个线程（UI 线程）。
 *
 * ── 磁盘约定 ──────────────────────────────────────────────────────────
 * 本类**从不**在两阶段提交之外写文件；每次写都把相关文件放进同一次
 * [com.supermemo.data.TwoPhaseCommit] 提交，失败时原文件一个字节不动。
 */
class CollectionStore(override val root: String) : CollectionWriter {

    /** 集合根目录 */
    val rootDir: File = File(root)

    override var loaded: Boolean = false
        private set

    // ── 读侧缓存（load() 时填，写事务提交后失效重载） ──
    private var elementsCache: ElementTable? = null
    private var contentsCache: ContentsBuffer? = null
    private var textCache: RegistrySnapshot? = null
    private var componCache: ByteArray? = null
    private var queueCache: List<Int>? = null
    private var workloadCache: ByteArray? = null
    private var historyCache: ByteArray? = null
    private var repetitionsCache: ByteArray? = null
    private var dayZeroCache: Double? = null

    // ══════════════════════════════════════════════════════════════════
    //  加载
    // ══════════════════════════════════════════════════════════════════

    override fun load(): Boolean {
        val infoFile = File(rootDir, "info${File.separator}ElementInfo.dat")
        if (!infoFile.isFile) {
            loaded = false
            return false
        }
        return try {
            reloadFromDisk()
            loaded = true
            true
        } catch (e: Exception) {
            loaded = false
            false
        }
    }

    /** 丢掉所有缓存，重新从磁盘读（事务提交后调用）。 */
    fun reloadFromDisk(): Boolean {
        elementsCache = null
        contentsCache = null
        textCache = null
        componCache = null
        queueCache = null
        workloadCache = null
        historyCache = null
        repetitionsCache = null
        dayZeroCache = null

        val info = readFile("info/ElementInfo.dat")
        if (info.isEmpty()) {
            loaded = false
            return false
        }
        val table = runCatching { ElementTable(info.copyOf()) }.getOrElse {
            loaded = false
            return false
        }
        val cont = readFile("info/contents.dat")
        val contents = runCatching { ContentsBuffer(cont.copyOf()) }.getOrElse {
            loaded = false
            return false
        }
        elementsCache = table
        contentsCache = contents
        loaded = true
        return true
    }

    private fun readFile(rel: String): ByteArray {
        val f = File(rootDir, rel.replace('/', File.separatorChar))
        return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }

    private fun ensureLoaded() {
        if (!loaded) {
            check(load()) { "collection not loaded: $root" }
        }
        if (elementsCache == null) {
            check(reloadFromDisk()) { "collection not loaded: $root" }
        }
    }

    // ── 懒加载的几块数据 ──

    /** ElementInfo 整表 */
    fun elementTable(): ElementTable {
        ensureLoaded()
        elementsCache?.let { return it }
        val t = ElementTable(readFile("info/ElementInfo.dat"))
        elementsCache = t
        return t
    }

    /** contents 整表 */
    fun contentsBuffer(): ContentsBuffer {
        ensureLoaded()
        contentsCache?.let { return it }
        val c = ContentsBuffer(readFile("info/contents.dat"))
        contentsCache = c
        return c
    }

    /** Text 注册表快照 */
    fun textRegistry(): RegistrySnapshot {
        ensureLoaded()
        textCache?.let { return it }
        val s = RegistrySnapshot.load(rootDir, "Text")
        textCache = s
        return s
    }

    /** compon.dat 字节 */
    fun componData(): ByteArray {
        ensureLoaded()
        componCache?.let { return it }
        val d = readFile("info/compon.dat")
        componCache = d
        return d
    }

    /** priority.sub（原始顺序） */
    fun queueRaw(): List<Int> {
        ensureLoaded()
        queueCache?.let { return it }
        val q = Int32ArrayFile.parse(readFile("info/priority.sub"))
        queueCache = q
        return q
    }

    /** workload.dat */
    fun workload(): ByteArray {
        ensureLoaded()
        workloadCache?.let { return it }
        val w = readFile("info/workload.dat")
        workloadCache = w
        return w
    }

    /** RepetitionHistory.dat */
    fun repetitionHistory(): ByteArray {
        ensureLoaded()
        historyCache?.let { return it }
        val h = readFile("info/RepetitionHistory.dat")
        historyCache = h
        return h
    }

    /** repetitions.dat */
    fun repetitions(): ByteArray {
        ensureLoaded()
        repetitionsCache?.let { return it }
        val r = readFile("info/repetitions.dat")
        repetitionsCache = r
        return r
    }

    // ══════════════════════════════════════════════════════════════════
    //  CollectionReader
    // ══════════════════════════════════════════════════════════════════

    override fun element(slot: Int): ElementView? {
        val e = elementTable().info(slot) ?: return null
        val nextRep = if (e.interval > 0) TDateTime.dayOnly(e.lastRep) + e.interval else e.lastRep
        return ElementView(
            slot = slot,
            type = e.elementType,
            state = e.state,
            title = title(slot),
            body = body(slot),
            reps = e.reps,
            interval = e.interval,
            af = e.af,
            lastRep = e.lastRep,
            nextRep = nextRep,
            forgettingIndex = e.forgettingIndex,
            ordinal = e.ordinal,
            isRetired = e.isRetired
        )
    }

    /** 原始元素快照（未解字段也在，给需要字节的模块用） */
    fun info(slot: Int): ElementInfo? = elementTable().info(slot)

    /** 所有活元素槽位（1-based，升序） */
    override fun allSlots(): List<Int> = elementTable().liveSlots()

    /** 直接子元素槽位（按 contents 兄弟链顺序） */
    override fun childrenOf(slot: Int): List<Int> = contentsBuffer().childrenOf(slot)

    override fun title(slot: Int): String {
        val e = elementTable().info(slot) ?: return ""
        val id = e.titleId
        if (id <= 0) return ""
        return textRegistry().memberTitle(id)
    }

    /** 正文纯文本（含 HTML 标签，原样） */
    override fun body(slot: Int): String = bodyHtml(slot)

    /**
     * 正文（含 HTML 标签）。路径与原版一致：
     *   槽位 -> componPos -> 第一个 HTML 组件的 registryId -> Text 池成员。
     *
     * ⚠ 不能按 titleId 找正文：EXTEST 里 titleId=3 同时出现在 slot3 与 slot9，
     * 按 titleId 找会返回 slot3 的正文（smcollection.ElementBodyBySlot 的注释）。
     */
    fun bodyHtml(slot: Int): String {
        val e = elementTable().info(slot) ?: return ""
        if (e.componPos < 0) return ""
        val rid = ComponCodec.firstHtmlRegistryId(componData(), e.componPos)
        if (rid <= 0) return ""
        return textRegistry().memberText(rid)
    }

    /**
     * `elements/<slot>.HTM` —— 原版的正文显示快照（= smextract.BodyToElementHtml 形态，
     * 即正文的换行已换成 `</P>\r\n<P>`）。给 UI / 阅读器直接显示用。
     *
     * @return 文件内容（UTF-8）；文件不存在 / 读失败 / slot 非法返回 null
     */
    fun elementHtml(slot: Int): String? {
        if (slot < 1) return null
        val f = File(rootDir, "elements${File.separator}$slot.HTM")
        if (!f.isFile) return null
        return runCatching { String(f.readBytes(), Charsets.UTF_8) }.getOrNull()
    }

    /** 知识树（rootSlot 默认 1） */
    override fun buildTree(rootSlot: Int): TreeNode {
        val visited = HashSet<Int>()
        return buildTreeNode(rootSlot, visited, 0)
    }

    private fun buildTreeNode(slot: Int, visited: MutableSet<Int>, depth: Int): TreeNode {
        val e = elementTable().info(slot)
        val ttl = if (e != null) title(slot) else ""
        val kids: List<TreeNode> = if (depth > 512 || !visited.add(slot)) {
            emptyList()
        } else {
            childrenOf(slot).filter { it != slot }.map { buildTreeNode(it, visited, depth + 1) }
        }
        return TreeNode(
            slot = slot,
            title = ttl,
            type = e?.elementType ?: -1,
            childCount = kids.size,
            children = kids
        )
    }

    /**
     * 到期元素（按 priority.sub 顺序）。
     *
     * @param dayNumber **0-based** 集合日号（与 workload.dat 一致；
     *                  今天用 [todayDayIndex]）。1-based 的 +18 不要混进来。
     *
     * 到期判据：`dayIndex(lastRep) + interval <= dayNumber`
     * 过滤：空槽 / 非 Topic·Item / 退役(+1=2) / 从未排程(reps=0 且 interval=0)。
     */
    override fun dueSlots(dayNumber: Int): List<Int> {
        val table = elementTable()
        val out = ArrayList<Int>()
        val seen = HashSet<Int>()
        for (slot in queueRaw()) {
            if (!seen.add(slot)) continue
            val e = table.info(slot) ?: continue
            if (!e.isQueueable) continue
            val dueDay = TDateTime.dayIndex(e.lastRep, dayZero()) + e.interval
            if (dueDay <= dayNumber) out.add(slot)
        }
        // priority.sub 里没有、但确实到期的活元素：按槽位升序补（队列缺口自愈）
        for (slot in table.liveSlots()) {
            if (seen.contains(slot)) continue
            val e = table.info(slot) ?: continue
            if (!e.isQueueable) continue
            val dueDay = TDateTime.dayIndex(e.lastRep, dayZero()) + e.interval
            if (dueDay <= dayNumber) out.add(slot)
        }
        return out
    }

    /** 队列顺序（priority.sub 原样，不做过滤） */
    override fun queue(): List<Int> = queueRaw()

    /** 集合第 0 天（TDateTime，只留日期部分；= ElementInfo.dat 第 0 条 +20） */
    override fun dayZero(): Double {
        dayZeroCache?.let { return it }
        val table = elementTable()
        val first = table.infoOrNull(1)?.lastRep ?: 0.0
        val d = if (first < 1.0) TDateTime.today() else TDateTime.dayOnly(first)
        dayZeroCache = d
        return d
    }

    /** 今天 = 第几天（**0-based**，与 workload.dat 一致） */
    override fun todayDayIndex(): Int = TDateTime.dayIndex(TDateTime.now(), dayZero())

    /** 今天 = 第几天（1-based，元素 +18 / repetitions.dat 用） */
    fun todayDayNumber(): Int = todayDayIndex() + 1

    override fun stats(): QueueStats {
        val table = elementTable()
        val today = todayDayIndex()
        val due = dueSlots(today)
        var topics = 0
        var items = 0
        for (slot in due) {
            when (table.info(slot)?.elementType) {
                ElementTypeValues.ITEM -> items++
                ElementTypeValues.TOPIC -> topics++
            }
        }
        val wl = workload()
        val burden = WorkloadFile.itemCount(wl, today) + WorkloadFile.topicCount(wl, today)
        return QueueStats(
            liveElements = table.liveCount(),
            queueLength = queueRaw().size,
            dueTopics = topics,
            dueItems = items,
            todayBurden = burden,
            dayNumber = today + 1
        )
    }

    // ══════════════════════════════════════════════════════════════════
    //  写事务
    // ══════════════════════════════════════════════════════════════════

    /**
     * 开一个事务。块内可以多次 put*，块正常结束才落盘（两阶段提交）；
     * 抛异常则全部丢弃，磁盘上的文件一个字节不动。
     *
     * 两个重载（原因见 [CollectionTxScope]）：
     *   · 本函数 = `CollectionWriter` 接口签名（`TxScope.() -> T`）。对 Kotlin 调用方
     *     **隐藏**（[DeprecationLevel.HIDDEN]），但仍是真正的 override —— 拿
     *     `CollectionWriter` / `CollectionReader` 引用的阶段 1 代码照旧工作。
     *   · [transaction]（下一函数，receiver = [CollectionTxScope]）是具体类型调用时
     *     实际选中的那个，块里同时能调 TxScope + TxScope2 的方法。
     */
    @Deprecated(
        "接口签名；具体类型请用 CollectionTxScope 重载（见 CollectionTxScope 的注释）",
        level = DeprecationLevel.HIDDEN
    )
    override fun <T> transaction(block: TxScope.() -> T): T = runTransaction { tx -> tx.block() }

    /**
     * 事务重载：receiver 同时暴露 `TxScope` + `TxScope2`。
     *
     * `@JvmName` 只用来避开与上面 override 的 JVM 签名冲突（擦除后同为
     * `transaction(Function1)`）；Kotlin 侧两个都叫 `transaction`。
     */
    @JvmName("transactionWithTxScope2")
    fun <T> transaction(block: CollectionTxScope.() -> T): T = runTransaction { tx -> tx.block() }

    /** 两个重载的共同实现：内存事务 → 两阶段提交 → 重载缓存。 */
    private fun <T> runTransaction(block: (CollectionTxScope) -> T): T {
        ensureLoaded()
        val tx = TxScopeImpl(rootDir)
        val result = try {
            block(tx)
        } catch (e: Throwable) {
            tx.discard()
            throw e
        }
        val commit = tx.commit()
        if (!commit.ok) {
            throw IllegalStateException("transaction commit failed: ${commit.error}")
        }
        reloadFromDisk()
        return result
    }

    companion object {
        /** 构造 + load；失败返回 null（给「拿不到就降级只读 UI」的场景用）。 */
        fun open(root: String): CollectionStore? {
            val store = CollectionStore(root)
            return if (store.load()) store else null
        }
    }

    /** 便于调试：把当前内存状态说清楚 */
    override fun toString(): String =
        "CollectionStore(root=$root, loaded=$loaded, rows=${elementsCache?.rows ?: 0})"
}

package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.PostponeMode
import com.supermemo.core.PostponeParams
import com.supermemo.core.TxScope
import com.supermemo.data.ByteIO
import com.supermemo.data.CT
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.EI
import com.supermemo.data.FileWrite
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TDateTime
import com.supermemo.data.TwoPhaseCommit
import java.io.File
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  TreeOps —— 知识树（Contents）右键菜单真正干活的一层
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 只依赖 `CollectionReader` / `CollectionWriter`，不碰 `AppController`，
 * 所以 UI（`ui/ContentsPanel.kt`）只是把用户点的菜单项翻译成这里的一次调用，
 * 测试（`TreeOpsTest.kt`）也可以直接驱动同一批函数。
 *
 * ── 写盘口径 ─────────────────────────────────────────────────────────────
 *   · 元素记录 / 文本池 / 组件 / 队列 / 调度字段：全部走
 *     `writer.transaction { }`（两阶段提交，失败回滚）；
 *   · 只改 contents 树的操作（Move / Insert sibling / Repair / Arrange folders）：
 *     `TxScope` 没有 contents 写原语（契约冻结），因此用**同一个**提交层
 *     `TxFiles` / `TwoPhaseCommit` 对 `info/contents.dat` 做一次原子替换，
 *     然后让 `CollectionStore` 重新读盘。这是已知的写层缺口，报告里记为偏差；
 *   · 导出 / 子集这类**报告文件**：直接写目标路径（不进集合事务）。
 *
 * ── 与 Pascal 的对应（uContents.pas）───────────────────────────────────────
 *   createChild       ← MIAddItemClick / MIAddTopicClick / MIAddElementClick / MIFolderClick
 *   createSibling     ← MIInsertElementClick
 *   duplicate         ← MIDuplicateClick
 *   rename            ← MIRenameClick / MINameNodeClick / RenameDialog
 *   copySubtree       ← MICopyClick（原版写纯文本剪贴板；这里保留完整子树快照）
 *   pasteSubtree      ← MIPasteClick（插到选中元素下）
 *   retire            ← MIDismissElementClick / DeleteClick（+1=2，逻辑退役）
 *   learn             ← LearnClick / MILearn2Click（smcommands.QueueElement）
 *   repairBranch      ← 原版 R15Verify / VerifyContents 的修复侧
 *   postponeBranch    ← Postpone 菜单（分支级）
 *   setConcept        ← MIConvertToConceptClick / ConceptEditor
 *   moveTo            ← MIMoveElementClick / smelementops.MoveElement
 *   arrangeFolders    ← MIRegroupInFoldersClick / MIArrangeFoldersClick
 */
class TreeOps(
    val reader: CollectionReader,
    val writer: CollectionWriter?
) {

    // ══════════════════════════════════════════════════════════════════════
    //  快照（应用内剪贴板）
    // ══════════════════════════════════════════════════════════════════════

    data class SnapshotNode(
        val type: Int,
        val title: String,
        val body: String,
        val children: List<SnapshotNode> = emptyList()
    )

    data class SubtreeSnapshot(val root: SnapshotNode) {
        val size: Int get() = count(root)

        private fun count(n: SnapshotNode): Int =
            1 + n.children.sumOf { count(it) }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  新建
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 在 [parent] 下新建一个子元素。模板结构没有 TxScope 写入口，
     * 因此 [templateId] > 0 时只写元素记录 `+61`（模板注册表成员号），
     * 标题/正文按普通新元素建；这是「From Template」的降级形态。
     *
     * @return 新槽位；失败返回 null
     */
    fun createChild(parent: Int, type: Int, title: String, templateId: Int = -1): Int? {
        val w = writer ?: return null
        if (parent < 1 && parent != 0) return null
        val slot = try {
            w.transaction {
                val s = createElement(parent, type, title, "")
                if (s > 0 && templateId > 0) {
                    val rec = elementBytes(s)
                    if (rec != null) {
                        ByteIO.putU16(rec, EI.TEMPLATE_ID, templateId and 0xFFFF)
                        putElementBytes(s, rec)
                    }
                }
                s
            }
        } catch (t: Throwable) {
            return null
        }
        if (slot <= 0) return null
        refreshReader()
        return slot
    }

    /**
     * 在 [afterSlot] **之后**插入一个同级元素（= MIInsertElementClick）。
     * 选中根元素时，新元素成为根的第一个子元素。
     */
    fun createSibling(afterSlot: Int, type: Int, title: String): Int? {
        if (writer == null) return null
        if (afterSlot < 1) return null
        val parent = parentOf(afterSlot)
        val newSlot = createChild(if (parent > 0) parent else afterSlot, type, title) ?: return null
        if (parent > 0) {
            val kids = reader.childrenOf(parent)
            val idx = kids.indexOf(afterSlot)
            val before = if (idx >= 0) kids.getOrNull(idx + 1) ?: -1 else -1
            moveTo(newSlot, parent, before)
        } else {
            // 根元素：原版 parSlot := slot; after := 0 -> 根的第一个子元素
            moveTo(newSlot, afterSlot, 0)
        }
        return newSlot
    }

    /**
     * 复制一个元素（= MIDuplicateClick）：保留类型 / 正文，标题加 [suffix]，
     * 插到源元素之后（源是根时成为根的最后子元素）。
     */
    fun duplicate(slot: Int, suffix: String = " (copy)"): Int? {
        val w = writer ?: return null
        val view = reader.element(slot) ?: return null
        val parent = parentOf(slot)
        val targetParent = if (parent > 0) parent else slot
        val title = reader.title(slot) + suffix
        val body = reader.body(slot)
        val newSlot = try {
            w.transaction { createElement(targetParent, view.type, title, body) }
        } catch (t: Throwable) {
            return null
        }
        if (newSlot <= 0) return null
        refreshReader()
        if (parent > 0) {
            val kids = reader.childrenOf(parent)
            val idx = kids.indexOf(slot)
            val before = if (idx >= 0) kids.getOrNull(idx + 1) ?: -1 else -1
            moveTo(newSlot, parent, before)
        }
        return newSlot
    }

    // ══════════════════════════════════════════════════════════════════════
    //  重命名
    // ══════════════════════════════════════════════════════════════════════

    /** 改标题；提交后**重读**校验标题真的落盘。 */
    fun rename(slot: Int, newTitle: String): Boolean {
        val w = writer ?: return false
        if (slot < 1) return false
        return try {
            w.transaction { putTitle(slot, newTitle) }
            refreshReader()
            reader.title(slot) == newTitle
        } catch (t: Throwable) {
            false
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  复制 / 粘贴
    // ══════════════════════════════════════════════════════════════════════

    /** 把 [slot] 的整棵子树读成内存快照（应用内剪贴板的载荷）。 */
    fun copySubtree(slot: Int): SubtreeSnapshot {
        fun snap(s: Int, depth: Int, seen: MutableSet<Int>): SnapshotNode? {
            if (depth > 64 || !seen.add(s)) return null
            val view = reader.element(s) ?: return null
            val kids = reader.childrenOf(s)
                .filter { it != s }
                .mapNotNull { snap(it, depth + 1, seen) }
            return SnapshotNode(
                type = view.type,
                title = reader.title(s),
                body = reader.body(s),
                children = kids
            )
        }
        val root = snap(slot, 0, HashSet())
            ?: SnapshotNode(ElementType.TOPIC, reader.title(slot), reader.body(slot))
        return SubtreeSnapshot(root)
    }

    /**
     * 把快照粘到 [parent] 下（= MIPasteClick）：每个节点新建记录、标题加 [suffix]，
     * 子树用 `createElement` 的 parent 参数挂进 contents 链。
     *
     * @return 新建的槽位（先父后子，深度优先）
     */
    fun pasteSubtree(parent: Int, snap: SubtreeSnapshot, suffix: String = " (copy)"): List<Int> {
        val w = writer ?: return emptyList()
        val created = ArrayList<Int>(snap.size)
        try {
            w.transaction {
                fun insert(parentSlot: Int, node: SnapshotNode) {
                    val s = createElement(parentSlot, node.type, node.title + suffix, node.body)
                    if (s <= 0) return
                    created += s
                    for (c in node.children) insert(s, c)
                }
                insert(parent, snap.root)
            }
        } catch (t: Throwable) {
            return emptyList()
        }
        refreshReader()
        return created
    }

    // ══════════════════════════════════════════════════════════════════════
    //  退役 / 学习 / 推迟 / 修复
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 标记退役（`+1 = 2`，= Dismiss / Delete 的数据层动作）。
     * [wholeBranch] = true 时含全部子孙。
     *
     * @return 实际处理的元素数
     */
    fun retire(slot: Int, wholeBranch: Boolean): Int {
        val w = writer ?: return 0
        val targets = if (wholeBranch) branchSlots(slot) else listOf(slot)
        if (targets.isEmpty()) return 0
        return try {
            w.transaction {
                var n = 0
                for (s in targets) {
                    val rec = elementBytes(s)
                    if (rec != null && ByteIO.i32(rec, EI.TITLE_ID) != EI.FREE_TITLE_ID) {
                        retireElement(s)
                        n++
                    }
                }
                n
            }
        } catch (t: Throwable) {
            0
        }
    }

    /**
     * **物理删除**（彻底移除，不可恢复）。
     *
     * 与 [retire] 的区别：
     *   · [retire] 只把状态改成 2 —— 数据全留着，视图 → 显示已退役元素 能找回来
     *   · [purge]  把 contents 行标死、槽位置空（titleTextId=-1, state=3）、
     *              从学习队列移除 —— **真的没了**
     *
     * 删除范围：[wholeBranch] = true 时整棵子树一起删。
     * 顺序是**后序**（先子孙后自己），否则父先没了子元素会变孤儿。
     *
     * @return 实际删除的元素数
     */
    fun purge(slot: Int, wholeBranch: Boolean): Int {
        val w = writer ?: return 0
        // 根节点绝对不能删：contents 必须保留一个「没有父」的根行，
        // 删掉它整个集合的树结构就断了（实测：verify 报 no root row）。
        val rootSlot = runCatching {
            (reader as? CollectionStore)?.contentsBuffer()?.rootRow() ?: 0
        }.getOrNull() ?: 0
        if (slot == rootSlot) {
            println("[PURGE] 拒绝删除根节点 slot=" + slot)
            return 0
        }
        val targets = if (wholeBranch) branchSlots(slot) else listOf(slot)
        if (targets.isEmpty()) return 0
        return try {
            w.transaction {
                var n = 0
                // branchSlots 是前序（自己在前），反过来就是「先删子孙」
                for (s in targets.reversed()) {
                    runCatching { purgeElement(s) }
                        .onSuccess { n++ }
                        .onFailure { println("[PURGE] 槽位 $s 删除失败: " + it.message) }
                }
                n
            }
        } catch (t: Throwable) {
            println("[PURGE] 事务失败: " + t.message)
            0
        }
    }

    /**
     * Learn = `smcommands.QueueElement` 等价：reps/interval 清零、状态 pending、
     * 排到 `priority.sub` 队尾（与 `DefaultLearningEngine.queue` 同一条路径）。
     */
    fun learn(slot: Int, wholeBranch: Boolean): Int {
        val w = writer ?: return 0
        val targets = if (wholeBranch) branchSlots(slot) else listOf(slot)
        if (targets.isEmpty()) return 0
        return try {
            w.transaction {
                var n = 0
                for (s in targets) {
                    val r = Commands.queue(this, s)
                    if (r.ok) n++
                }
                n
            }
        } catch (t: Throwable) {
            0
        }
    }

    /**
     * 对整个分支跑一次 Auto-postpone（ORIGINAL 公式，dilute = true：不等到期）。
     * 只改分支内元素，分支外一个字节不动。
     *
     * @return 实际改了 `+16` 的元素数
     */
    fun postponeBranch(slot: Int, delayPercent: Int = 50): Int {
        val w = writer ?: return 0
        val targets = branchSlots(slot)
        if (targets.isEmpty()) return 0
        val queue = runCatching { reader.queue() }.getOrDefault(emptyList())
        val clock = Commands.Clock(
            now = TDateTime.now(),
            firstDay = reader.dayZero(),
            todayDayIndex = reader.todayDayIndex()
        )
        val params = PostponeParams(
            delayPercent = delayPercent.coerceIn(1, 500),
            mode = PostponeMode.ORIGINAL,
            dilute = true
        )
        return try {
            val changed = w.transaction {
                val cards = targets.mapNotNull { s ->
                    val bytes = elementBytes(s) ?: return@mapNotNull null
                    PostponeService.cardOf(
                        bytes = bytes,
                        slot = s,
                        clock = clock,
                        queuePosition = queue.indexOf(s) + 1,
                        todayDayNumber = clock.todayDayNumber
                    )
                }
                val plans = PostponeService.plan(
                    cards = cards,
                    params = params,
                    todayDayNumber = clock.todayDayNumber,
                    queueLength = queue.size,
                    jitterSeed = null
                )
                PostponeService.applyToScope(this, plans, clock)
            }
            if (changed > 0) refreshReader()
            changed
        } catch (t: Throwable) {
            0
        }
    }

    /**
     * 修复分支的 contents 链：沿 first/next 链重建 parent/first/last/prev/next、
     * 直接子数 +25 和子孙总数 +21。链上不可达的兄弟无法凭空找回（原版同样不可能）。
     *
     * @return 重写的行数；0 = 无法修复
     */
    fun repairBranch(slot: Int): Int {
        val rootDir = File(reader.root)
        val file = File(rootDir, "info${File.separator}contents.dat")
        if (!file.isFile || slot < 1) return 0
        val buf = ContentsBuffer(file.readBytes())
        if (!buf.contains(slot) || reader.element(slot) == null) return 0

        class Node(val slot: Int) {
            val children = ArrayList<Node>()
        }

        val seen = HashSet<Int>()
        fun build(s: Int, depth: Int): Node? {
            if (depth > 128 || !seen.add(s)) return null
            if (reader.element(s) == null || buf.isDeadRow(s)) return null
            val node = Node(s)
            for (k in buf.childrenOf(s)) {
                if (k == s) continue
                build(k, depth + 1)?.let { node.children.add(it) }
            }
            return node
        }

        val tree = build(slot, 0) ?: return 0
        var rows = 0

        fun apply(n: Node, parent: Int): Int {
            var desc = 0
            for ((i, c) in n.children.withIndex()) {
                buf.setWord(c.slot, CT.PARENT, n.slot)
                buf.setWord(c.slot, CT.PREV, if (i == 0) 0 else n.children[i - 1].slot)
                buf.setWord(c.slot, CT.NEXT, if (i == n.children.size - 1) 0 else n.children[i + 1].slot)
                desc += 1 + apply(c, n.slot)
            }
            buf.setWord(n.slot, CT.PARENT, parent)
            buf.setWord(n.slot, CT.FIRST, n.children.firstOrNull()?.slot ?: 0)
            buf.setWord(n.slot, CT.LAST, n.children.lastOrNull()?.slot ?: 0)
            buf.setWord(n.slot, CT.CHILD_COUNT, n.children.size)
            buf.setWord(n.slot, CT.DESC, desc.coerceIn(0, 0xFFFF))
            rows++
            return desc
        }

        val oldParent = buf.parentOf(slot)
        apply(tree, if (oldParent in 0..buf.rows) oldParent else 0)
        val result = TwoPhaseCommit.commit(listOf(FileWrite(file, buf.bytes)))
        if (!result.ok) return 0
        refreshReader()
        return rows
    }

    // ══════════════════════════════════════════════════════════════════════
    //  概念 / 类型
    // ══════════════════════════════════════════════════════════════════════

    /** 把元素链到概念（0 = 解除）；走 `KnowledgeStore` 自己的两阶段提交。 */
    fun setConcept(slot: Int, conceptSlot: Int): Boolean {
        if (slot < 1) return false
        val ok = try {
            val knowledge = KnowledgeStore.open(reader.root) ?: return false
            knowledge.setConcept(slot, if (conceptSlot > 0) conceptSlot else 0)
        } catch (t: Throwable) {
            false
        }
        if (ok) refreshReader()
        return ok
    }

    /** 把元素类型改成 Concept（`+0 = 4`，= MIConvertToConceptClick）。 */
    fun convertToConcept(slot: Int): Boolean {
        val w = writer ?: return false
        if (slot < 1) return false
        return try {
            w.transaction {
                val rec = elementBytes(slot) ?: return@transaction false
                if (ByteIO.i32(rec, EI.TITLE_ID) == EI.FREE_TITLE_ID) return@transaction false
                ByteIO.putU8(rec, EI.TYPE, ElementType.CONCEPT)
                putElementBytes(slot, rec)
                true
            }.also { if (it) refreshReader() }
        } catch (t: Throwable) {
            false
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  移动 / 文件夹
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 换父级（= smelementops.MoveElement）。[beforeSlot] = -1 追加为最后子元素，
     * 0 = 第一个子元素，>0 = 插到该兄弟之前。
     */
    fun moveTo(slot: Int, targetParent: Int, beforeSlot: Int = -1): Boolean {
        if (writer == null || slot < 1 || targetParent < 1) return false
        if (slot == targetParent || targetParent in descendants(slot)) return false
        return editContents { buf ->
            val kids = buf.childrenOf(targetParent)
            if (kids.isEmpty() && reader.element(targetParent) == null) return@editContents false
            buf.detachRow(slot)
            when {
                beforeSlot == 0 -> buf.insertAfterSibling(targetParent, 0, slot)
                beforeSlot > 0 && beforeSlot in kids -> {
                    val prev = buf.word(beforeSlot, CT.PREV)
                    buf.insertAfterSibling(targetParent, prev, slot)
                }
                else -> buf.insertAsLastChild(targetParent, slot)
            }
            true
        }
    }

    /**
     * 按首字母把 [parent] 的直接子元素分到 Concept 文件夹（= MIRegroupInFolders /
     * MIArrangeFolders）。[flatten] = true 时先把已有 Concept 文件夹的子元素提回父级。
     *
     * @return 移动过的元素数
     */
    fun arrangeFolders(parent: Int, flatten: Boolean): Int {
        val p = if (parent > 0) parent else parentOf(parent)
        if (p < 1) return 0
        if (flatten) {
            for (kid in reader.childrenOf(p).toList()) {
                val v = reader.element(kid) ?: continue
                if (v.type != ElementType.CONCEPT) continue
                for (g in reader.childrenOf(kid).toList()) moveTo(g, p, -1)
            }
        }
        val kids = reader.childrenOf(p).toList()
        val folders = LinkedHashMap<String, Int>()
        var moved = 0
        for (kid in kids) {
            val v = reader.element(kid) ?: continue
            if (v.type == ElementType.CONCEPT) continue
            val title = reader.title(kid).trim()
            val letter = if (title.isEmpty()) "#" else title[0].uppercaseChar().toString()
            val folder = folders.getOrPut(letter) {
                createChild(p, ElementType.CONCEPT, "Folder $letter") ?: -1
            }
            if (folder > 0 && moveTo(kid, folder, -1)) moved++
        }
        return moved
    }

    // ══════════════════════════════════════════════════════════════════════
    //  树结构读取
    // ══════════════════════════════════════════════════════════════════════

    /** 全部子孙（深度优先，不含自己）。 */
    fun descendants(slot: Int): List<Int> {
        val out = ArrayList<Int>()
        val seen = HashSet<Int>()
        fun walk(s: Int, depth: Int) {
            if (depth > 64) return
            for (k in reader.childrenOf(s)) {
                if (k == s) continue
                if (!seen.add(k)) continue
                out += k
                walk(k, depth + 1)
            }
        }
        walk(slot, 0)
        return out
    }

    /** 自己 + 全部子孙（深度优先）。 */
    fun branchSlots(slot: Int): List<Int> {
        if (slot < 1) return emptyList()
        if (reader.element(slot) == null) return emptyList()
        return listOf(slot) + descendants(slot)
    }

    /** 父槽位；根 / 不存在返回 0。 */
    fun parentOf(slot: Int): Int {
        if (slot < 1) return 0
        (reader as? CollectionStore)?.let { store ->
            return runCatching { store.contentsBuffer().parentOf(slot) }.getOrDefault(0)
        }
        for (s in reader.allSlots()) {
            if (slot in reader.childrenOf(s)) return s
        }
        return 0
    }

    /** 在分支内按标题 / 正文找第一个命中（= MISearchBranchClick）。 */
    fun findInBranch(slot: Int, term: String, startAfter: Int = -1): Int? {
        val q = term.trim()
        if (q.isEmpty()) return null
        val slots = branchSlots(slot)
        val start = slots.indexOf(startAfter)
        val ordered = if (start >= 0) {
            slots.subList(start + 1, slots.size) + slots.subList(0, start + 1)
        } else slots
        for (s in ordered) {
            val title = reader.title(s)
            if (title.contains(q, ignoreCase = true)) return s
            val body = runCatching { reader.body(s) }.getOrDefault("")
            if (body.contains(q, ignoreCase = true)) return s
        }
        return null
    }

    // ══════════════════════════════════════════════════════════════════════
    //  导出（报告文件，不写集合事务）
    // ══════════════════════════════════════════════════════════════════════

    /** Export→Document：单文件文本大纲（= ExportTreeText）。 */
    fun exportDocumentText(rootSlot: Int, target: File): Boolean {
        val lines = treeLines(rootSlot)
        if (lines.isEmpty()) return false
        val sb = StringBuilder()
        sb.append("Contents tree - ").append(collectionName()).append("\r\n")
        sb.append("slots=").append(reader.allSlots().size)
            .append("  nodes=").append(lines.size).append("\r\n\r\n")
        sb.append("slot  level  text\r\n----  -----  ----\r\n")
        for (n in lines) {
            sb.append(String.format(Locale.ROOT, "%4d  %5d  %s%s\r\n",
                n.slot, n.depth, "  ".repeat(n.depth), n.title))
        }
        sb.append("\r\ntotal ").append(lines.size).append(" node(s)\r\n")
        return writeUtf8(target, sb.toString(), bom = true)
    }

    /** Export→HTML：单文件 HTML 大纲（= ExportTreeHtml）。 */
    fun exportDocumentHtml(rootSlot: Int, target: File): Boolean {
        val lines = treeLines(rootSlot)
        if (lines.isEmpty()) return false
        val sb = StringBuilder()
        sb.append("<!DOCTYPE html>\r\n<html><head><meta charset=\"utf-8\">\r\n")
        sb.append("<title>Contents - ").append(esc(collectionName())).append("</title>\r\n")
        sb.append("<style>body{font-family:\"Segoe UI\",Arial,sans-serif;font-size:13px;")
        sb.append("margin:16px;color:#222}h1{font-size:18px;margin:0 0 4px 0}")
        sb.append(".meta{color:#777;font-size:12px;margin-bottom:12px}")
        sb.append(".n{white-space:pre;line-height:1.55}.slot{color:#999;font-size:11px}")
        sb.append("</style></head><body>\r\n")
        sb.append("<h1>Contents tree - ").append(esc(collectionName())).append("</h1>\r\n")
        sb.append("<div class=\"meta\">slots=").append(reader.allSlots().size)
            .append(" nodes=").append(lines.size).append("</div>\r\n")
        for (n in lines) {
            sb.append("<div class=\"n\" style=\"padding-left:").append(n.depth * 18)
                .append("px\"><span class=\"slot\">[").append(n.slot).append("]</span> ")
                .append(esc(n.title)).append("</div>\r\n")
        }
        sb.append("<div class=\"meta\">total ").append(lines.size).append(" node(s)</div>\r\n")
        sb.append("</body></html>\r\n")
        return writeUtf8(target, sb.toString(), bom = false)
    }

    /** Export→Q&A text file：只导出 Item，Q = 标题，A = 正文单行化。 */
    fun exportQaText(rootSlot: Int, target: File): Int {
        val slots = branchSlots(rootSlot).filter { reader.element(it)?.type == ElementType.ITEM }
        if (slots.isEmpty()) return 0
        val sb = StringBuilder()
        for (s in slots) {
            val body = reader.body(s).replace("\r\n", " ").replace('\n', ' ').replace('\r', ' ')
            sb.append("Q: ").append(reader.title(s)).append("\r\n")
            sb.append("A: ").append(body).append("\r\n\r\n")
        }
        return if (writeUtf8(target, sb.toString(), bom = true)) slots.size else 0
    }

    /** Export→Source code：每个元素的正文原样放进一个 HTML（= ExportSourceCodeClick）。 */
    fun exportSourceCode(rootSlot: Int, target: File): Int {
        val slots = branchSlots(rootSlot)
        if (slots.isEmpty()) return 0
        val sb = StringBuilder()
        sb.append("<!DOCTYPE html>\r\n<html><head><meta charset=\"utf-8\"><title>")
            .append(esc(collectionName())).append(" source</title></head><body>\r\n")
        for (s in slots) {
            sb.append("<hr />\r\n<h3>").append(esc(reader.title(s))).append("</h3>\r\n")
            sb.append("<pre>").append(esc(reader.body(s))).append("</pre>\r\n")
        }
        sb.append("</body></html>\r\n")
        return if (writeUtf8(target, sb.toString(), bom = false)) slots.size else 0
    }

    /** Export→Learning data：分支内元素的复习历史 CSV（= R15ExportLearning）。 */
    fun exportLearningCsv(rootSlot: Int, target: File): Int {
        val slots = branchSlots(rootSlot).toHashSet()
        if (slots.isEmpty()) return 0
        val historyFile = File(reader.root, "info${File.separator}RepetitionHistory.dat")
        if (!historyFile.isFile) return 0
        val rows = runCatching { RepHistory.parse(historyFile.readBytes()) }.getOrDefault(emptyList())
        val sb = StringBuilder()
        sb.append("elementId,slot,title,reps,lapses,when,grade,newIntervalX1000,fixed\r\n")
        var n = 0
        for (r in rows) {
            if (r.slot !in slots) continue
            val title = reader.title(r.slot).replace("\"", "\"\"")
            sb.append(r.slot).append(',').append(r.slot).append(",\"")
                .append(title).append("\",")
                .append(r.reps).append(',').append(r.lapses).append(",\"")
                .append(r.whenDate).append("\",")
                .append(r.grade).append(',')
                .append(String.format(Locale.ROOT, "%.3f", r.newIntervalRaw / 1000.0))
                .append(",0\r\n")
            n++
        }
        return if (writeUtf8(target, sb.toString(), bom = true)) n else 0
    }

    /**
     * Export→Subset：写 `subsets/<name>.sub`。
     * 格式 = 4 字节小端 int32 数组（元素槽位），与 `uRotateForm` 的读取口径一致。
     */
    fun saveSubset(rootSlot: Int, name: String): Pair<Boolean, String> {
        val slots = branchSlots(rootSlot)
        if (slots.isEmpty()) return false to "分支为空"
        val safe = sanitizeName(name.ifBlank { "subset" })
        val dir = File(reader.root, "subsets")
        val target = File(dir, "$safe.sub")
        val data = Int32ArrayFile.encode(slots)
        val res = runCatching { TwoPhaseCommit.commit(listOf(FileWrite(target, data))) }
            .getOrNull()
        return if (res?.ok == true) true to (target.absolutePath + " · ${slots.size} slots")
        else false to "写入失败：${target.absolutePath}"
    }

    // ══════════════════════════════════════════════════════════════════════
    //  内部小工具
    // ══════════════════════════════════════════════════════════════════════

    data class TreeLine(val slot: Int, val depth: Int, val title: String)

    private fun treeLines(rootSlot: Int): List<TreeLine> {
        val out = ArrayList<TreeLine>()
        val seen = HashSet<Int>()
        fun walk(s: Int, depth: Int) {
            if (depth > 64 || !seen.add(s)) return
            val v = reader.element(s) ?: return
            out += TreeLine(s, depth, reader.title(s).ifBlank { "(untitled)" })
            for (k in reader.childrenOf(s)) if (k != s) walk(k, depth + 1)
        }
        if (rootSlot > 0) walk(rootSlot, 0)
        return out
    }

    private fun collectionName(): String =
        File(reader.root).name.ifBlank { "collection" }

    private fun editContents(block: (ContentsBuffer) -> Boolean): Boolean {
        val file = File(reader.root, "info${File.separator}contents.dat")
        if (!file.isFile) return false
        val buf = ContentsBuffer(file.readBytes())
        if (!block(buf)) return false
        val res = TwoPhaseCommit.commit(listOf(FileWrite(file, buf.bytes)))
        if (!res.ok) return false
        refreshReader()
        return true
    }

    private fun refreshReader() {
        (reader as? CollectionStore)?.reloadFromDisk()
    }

    private fun writeUtf8(target: File, text: String, bom: Boolean): Boolean = runCatching {
        target.parentFile?.mkdirs()
        val body = text.toByteArray(Charsets.UTF_8)
        val data = if (bom) {
            byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + body
        } else body
        target.writeBytes(data)
        true
    }.getOrDefault(false)

    private fun esc(s: String): String = buildString(s.length + 16) {
        for (ch in s) when (ch) {
            '&' -> append("&amp;")
            '<' -> append("&lt;")
            '>' -> append("&gt;")
            '"' -> append("&quot;")
            else -> append(ch)
        }
    }

    private fun sanitizeName(raw: String): String {
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            val bad = ch.code < 32 || ch in "\\/:*?\"<>|"
            sb.append(if (bad) '_' else ch)
        }
        return sb.toString().trim().trim('.').ifEmpty { "subset" }.take(60)
    }
}

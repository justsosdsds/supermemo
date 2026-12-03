package com.supermemo.engine

import com.supermemo.core.ConceptItem
import com.supermemo.core.ElementLink
import com.supermemo.core.KnowledgeOrganizer
import com.supermemo.core.ReferenceItem
import com.supermemo.data.ByteIO
import com.supermemo.data.EI
import com.supermemo.data.ElementTable
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.RegMemRecord
import com.supermemo.data.RegistryBuffers
import com.supermemo.data.TwoPhaseCommit
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  `KnowledgeOrganizer` 的实现 —— Reference / Link / Concept
 * ═══════════════════════════════════════════════════════════════
 *
 * 读：走 [CollectionStore]（元素 / Text 注册表）+ [RegistrySnapshot]（Reference/Link/Concept 族）。
 * 写：**一个事务里一个两阶段提交**，同时覆盖
 *   `info/ElementInfo.dat`、`registry/{Text,Reference,Link,Concept}.{mem,rtx,lst,ptr}`、
 *   `registry/reference.dat`、`collection.ini`。
 *
 * ── 为什么不直接用 `CollectionWriter.transaction { }` ──────────────────
 * 阶段 1 的 `TxScope`（12 个方法）与阶段 2 的 `TxScope2`（9 个方法）都**没有**
 * 「注册表族写入 / reference.dat / collection.ini」的入口；而 Reference/Link/Concept
 * 的落盘天生是「元素记录 + 注册表四件套 + dat + ini」跨文件的一次提交。
 * 如果拆成两个事务，第二次失败会在磁盘上留下半套数据（与原版两阶段提交语义不符）。
 *
 * 所以本类复用**完全相同**的提交层（[TxFiles] + [TwoPhaseCommit]，`CollectionWriter`
 * 内部用的就是这两个类），把上述所有文件放进同一次 `.tmp → rename` 提交；
 * 块内抛异常 = `files.discard()`，磁盘一个字节不动 —— 与 `CollectionWriter.transaction`
 * 的语义逐条一致。这是阶段 2 写层的一个真实缺口，已记入报告 Open 清单。
 *
 * ── 线程 ──────────────────────────────────────────────────────────────
 * 与 [CollectionStore] 一样非线程安全，只在 UI 线程（或测试单线程）用。
 */
class KnowledgeStore private constructor(
    val root: String,
    private val store: CollectionStore
) : KnowledgeOrganizer {

    val rootDir: File = File(root)

    /**
     * 底层只读集合视图（元素快照 / 标题 / Text 注册表）。
     * 写仍然只能走本类的 [KnowledgeOrganizer] 方法或 [transaction]。
     */
    val collection: CollectionStore get() = store

    // ══════════════════════════════════════════════════════════════
    //  打开 / 刷新
    // ══════════════════════════════════════════════════════════════

    fun refresh() {
        store.reloadFromDisk()
    }

    /** 当前内存里看到的集合是否已加载。 */
    val loaded: Boolean get() = store.loaded

    // ══════════════════════════════════════════════════════════════
    //  事务
    // ══════════════════════════════════════════════════════════════

    /**
     * 一个知识组织事务：块内所有写先落在 [TxFiles] 内存层，正常结束才一次两阶段提交；
     * 抛异常则全部丢弃，磁盘不动。
     */
    internal fun <T> transaction(block: KnowledgeTx.() -> T): T {
        val files = TxFiles(rootDir)
        val tx = KnowledgeTx(files)
        val result = try {
            tx.block()
        } catch (t: Throwable) {
            files.discard()
            throw t
        }
        val commit = files.commit()
        if (!commit.ok) {
            throw IllegalStateException("knowledge transaction commit failed: ${commit.error}")
        }
        store.reloadFromDisk()
        return result
    }

    // ══════════════════════════════════════════════════════════════
    //  Reference
    // ══════════════════════════════════════════════════════════════

    /**
     * 读元素的引用。元素 `+44 = 0` 或引用成员已墓碑化时返回空列表。
     * 原版一个元素只挂一条引用（`+44` 单值），所以结果最多一条。
     */
    override fun references(ofSlot: Int): List<ReferenceItem> {
        val e = store.info(ofSlot) ?: return emptyList()
        val no = e.referenceNo
        if (no <= 0) return emptyList()
        val snap = RegistrySnapshot.load(rootDir, RefFormat.FAMILY)
        if (!snap.isLive(no, useRtxOffset = true)) return emptyList()
        val dat = readFile(RefFormat.DATA_FILE)
        val item = RefFormat.read(dat, no) { id -> textOf(id) }
            ?: ReferenceItem(no, "", "", "", "", "", "", "")
        return listOf(item)
    }

    /**
     * 新增一条引用。
     * - 元素已有活引用时按原版「Edit」语义**原地更新**，返回原引用号（不会新建第二条）。
     * - 新引用号 = `Reference.mem` 成员号 = `reference.dat` 记录号（1 基）。
     * - 原版怪癖：Title 非空时把它同时写成元素标题（`+2`），Text 成员 useCount=2。
     *
     * @return 引用号；失败返回 0（参数非法 / 元素是空槽 / 文本含 NUL）
     */
    override fun addReference(slot: Int, ref: ReferenceItem): Int {
        if (slot < 1) return 0
        if (RefFormat.fieldsOf(ref).any { it.contains('\u0000') }) return 0
        return runCatching { transaction { addReferenceTx(slot, ref) } }.getOrDefault(0)
    }

    /**
     * 修改一条已有引用：只改 `reference.dat` 的 8 个 int32（7 个字段 + 标志）。
     * 不删记录、不新建 Reference 注册表成员（原版「Edit」也不更新 rtx/mem）。
     */
    override fun updateReference(slot: Int, index: Int, ref: ReferenceItem): Boolean {
        if (slot < 1) return false
        if (RefFormat.fieldsOf(ref).any { it.contains('\u0000') }) return false
        return runCatching { transaction { updateReferenceTx(slot, index, ref) } }.getOrDefault(false)
    }

    /**
     * 删除引用：元素 `+44 = 0`、`reference.dat` 该行清零、
     * Reference 成员墓碑化（rtx 段填 0x02、len 保留、ptr 摘除）。
     * 元素标题保持不动（原版实测）。
     */
    override fun removeReference(slot: Int, index: Int): Boolean =
        runCatching { transaction { removeReferenceTx(slot, index) } }.getOrDefault(false)

    // ══════════════════════════════════════════════════════════════
    //  Link
    // ══════════════════════════════════════════════════════════════

    /** 当前元素所在链接组里的其它元素（`label` = Link 注册表成员文本）。 */
    override fun linksOf(slot: Int): List<ElementLink> {
        val e = store.info(slot) ?: return emptyList()
        val no = e.linkNo
        if (no <= 0) return emptyList()
        val snap = RegistrySnapshot.load(rootDir, LinkFormat.FAMILY)
        if (!snap.isLive(no, useRtxOffset = true)) return emptyList()
        val label = snap.memberText(no)
        val m = RegCodec.memRecord(snap.memory, no) ?: return emptyList()
        val chain = RegCodec.chainSlots(snap.lst, m.lstRelated)
        val out = ArrayList<ElementLink>(chain.size)
        for (s in chain) {
            if (s == slot || s < 1) continue
            if (store.info(s) == null) continue
            out.add(ElementLink(fromSlot = slot, toSlot = s, label = label))
        }
        return out
    }

    /**
     * 建/并一个元素链接。
     *
     * 原版路径 = `Create link`（建成员，成员文本 = 元素标题，`+73` 指过去）+
     * `Link element`（两组并成一个成员，被并掉的成员墓碑化）。
     * 本方法一次完成两者：
     *   - 两边都没有组 → 新建成员，两边进链；
     *   - 一边有组 → 另一边并入；两边都有不同组 → 合并到 `fromSlot` 的组。
     */
    override fun addLink(fromSlot: Int, toSlot: Int, label: String): Boolean {
        if (fromSlot < 1 || toSlot < 1 || fromSlot == toSlot) return false
        return runCatching { transaction { addLinkTx(fromSlot, toSlot, label) } }.getOrDefault(false)
    }

    /**
     * 把 [toSlot] 从链接组里摘掉（`+73 = 0`、链节点删除）；组空了就墓碑化成员。
     * 只影响 [toSlot] 的归属，[fromSlot] 的链接组保留其余成员。
     */
    override fun removeLink(fromSlot: Int, toSlot: Int): Boolean {
        if (fromSlot < 1 || toSlot < 1 || fromSlot == toSlot) return false
        return runCatching { transaction { removeLinkTx(fromSlot, toSlot) } }.getOrDefault(false)
    }

    // ══════════════════════════════════════════════════════════════
    //  Concept
    // ══════════════════════════════════════════════════════════════

    /**
     * 概念列表：每个活 Concept 注册表成员一条。
     * `slot` = 成员 `+26` 指向的概念元素；`memberCount` = 概念组里的元素数
     * （`+65` 指向该概念的元素 ∪ 成员链上的概念元素）。
     */
    override fun allConcepts(): List<ConceptItem> {
        val snap = RegistrySnapshot.load(rootDir, ConceptFormat.FAMILY)
        val out = ArrayList<ConceptItem>()
        for (m in RegCodec.parseMem(snap.memory)) {
            if (!snap.isLive(m.member, useRtxOffset = true)) continue
            val owner = m.unknown
            val name = snap.memberTitle(m.member)
            val count = if (owner > 0) elementsOfConcept(owner).size else 0
            out.add(ConceptItem(slot = owner, name = name, memberCount = count))
        }
        return out.sortedWith(compareBy({ it.slot <= 0 }, { it.slot }, { it.name }))
    }

    /**
     * 概念组里的元素：`+65 conceptId == conceptSlot` 的活元素，
     * 加上该概念成员链上的元素（兼容原版只写 `+69` 的旧数据）。
     */
    override fun elementsOfConcept(conceptSlot: Int): List<Int> {
        if (conceptSlot <= 0) return emptyList()
        val table = store.elementTable()
        val out = LinkedHashSet<Int>()
        for (slot in table.liveSlots()) {
            val e = table.info(slot) ?: continue
            if (e.conceptId > 0 && e.conceptId == conceptSlot) out.add(slot)
        }
        val snap = RegistrySnapshot.load(rootDir, ConceptFormat.FAMILY)
        for (m in RegCodec.parseMem(snap.memory)) {
            if (!snap.isLive(m.member, useRtxOffset = true)) continue
            if (m.unknown != conceptSlot) continue
            for (s in RegCodec.chainSlots(snap.lst, m.lstRelated)) {
                if (s >= 1 && table.info(s) != null) out.add(s)
            }
        }
        return out.sorted()
    }

    /**
     * 把元素 [slot] 链到概念 [conceptSlot]（`SetConceptNo` 语义）：
     *   `+69 = 概念成员号`、`+0 = 4`、`+65 = conceptSlot`，并维护 Concept.lst 链。
     * `conceptSlot = 0` 表示解除（`+69/+65 = 0`、`+0 = 0`）。
     *
     * 概念元素 [conceptSlot] 还没有 Concept 注册表成员时，会先建一个
     * （名字 = 元素标题、owner = conceptSlot），保证注册表与元素字段自洽。
     */
    override fun setConcept(slot: Int, conceptSlot: Int): Boolean {
        if (slot < 1) return false
        return runCatching { transaction { setConceptTx(slot, conceptSlot) } }.getOrDefault(false)
    }

    /**
     * 默认概念（`collection.ini [Concepts] Current Concept`）。
     *
     * 原版存的是**注册表记录号**；本 API 返回该成员 `+26` 指向的**概念元素槽位**
     * （UI 用槽位选择，写回时再换回成员号）。0 = 未设置 / 记录号无效。
     */
    override fun defaultConcept(): Int {
        val n = CollectionIniFormat.readInt(
            readFile(CollectionIniFormat.FILE),
            CollectionIniFormat.CONCEPT_SECTION,
            CollectionIniFormat.DEFAULT_CONCEPT_KEY,
            0
        )
        if (n <= 0) return 0
        val snap = RegistrySnapshot.load(rootDir, ConceptFormat.FAMILY)
        if (!snap.isLive(n, useRtxOffset = true)) return 0
        return ConceptFormat.ownerOf(snap.memory, n)
    }

    /** 把 [conceptSlot] 对应的概念注册表成员号写进 `[Concepts] Current Concept`。 */
    override fun setDefaultConcept(conceptSlot: Int): Boolean {
        if (conceptSlot <= 0) return false
        return runCatching {
            transaction {
                val snap = RegistrySnapshot.load(rootDir, ConceptFormat.FAMILY)
                val member = conceptMemberOf(conceptSlot, snap)
                if (member <= 0) return@transaction false
                val ini = readFile(CollectionIniFormat.FILE)
                val next = CollectionIniFormat.writeInt(
                    ini,
                    CollectionIniFormat.CONCEPT_SECTION,
                    CollectionIniFormat.DEFAULT_CONCEPT_KEY,
                    member
                )
                writeFile(CollectionIniFormat.FILE, next)
                true
            }
        }.getOrDefault(false)
    }

    /** 元素当前属于哪个概念（`+65`，回退到 `+69` 成员的 owner）。0 = 无。 */
    fun conceptOf(slot: Int): Int {
        val e = store.info(slot) ?: return 0
        if (e.conceptId > 0) return e.conceptId
        val no = e.conceptNo
        if (no <= 0) return 0
        val snap = RegistrySnapshot.load(rootDir, ConceptFormat.FAMILY)
        if (!snap.isLive(no, useRtxOffset = true)) return 0
        return ConceptFormat.ownerOf(snap.memory, no)
    }

    /** 元素的 ConceptNo（注册表成员号，0 = 无）；给面板显示细节用。 */
    fun conceptNoOf(slot: Int): Int = store.info(slot)?.conceptNo ?: 0

    /** `registry/concept.dat` 的只读统计块（65 字节/条，不参与写路径）。 */
    fun conceptStats(): List<ConceptFormat.ConceptStats> =
        ConceptFormat.parseStats(readFile(ConceptFormat.DATA_FILE))

    // ══════════════════════════════════════════════════════════════
    //  读文件小工具
    // ══════════════════════════════════════════════════════════════

    private fun readFile(rel: String): ByteArray {
        val f = File(rootDir, rel.replace('/', File.separatorChar))
        return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }

    private fun textOf(id: Int): String =
        if (id <= 0) "" else runCatching { store.textRegistry().memberText(id) }.getOrDefault("")

    /** 找 owner = conceptSlot 的活 Concept 成员号；没有返回 0。 */
    private fun conceptMemberOf(conceptSlot: Int, snap: RegistrySnapshot): Int {
        for (m in RegCodec.parseMem(snap.memory)) {
            if (!snap.isLive(m.member, useRtxOffset = true)) continue
            if (m.unknown == conceptSlot) return m.member
        }
        return 0
    }

    // ══════════════════════════════════════════════════════════════
    //  事务内实现
    // ══════════════════════════════════════════════════════════════

    private fun KnowledgeTx.liveRecord(slot: Int): ByteArray? {
        if (slot < 1) return null
        val rec = runCatching { elements.record(slot) }.getOrNull() ?: return null
        if (ByteIO.i32(rec, EI.TITLE_ID) == EI.FREE_TITLE_ID) return null
        return rec
    }

    private fun KnowledgeTx.addReferenceTx(slot: Int, ref: ReferenceItem): Int {
        val raw = liveRecord(slot) ?: return 0
        val existing = ByteIO.i32(raw, EI.REFERENCE_NO)
        if (existing > 0 && refs.isLive(existing)) {
            return if (updateReferenceTx(slot, existing, ref)) existing else 0
        }

        // 1) Reference 注册表成员（成员文本 = 可读的整条引用）
        val canonical = RefFormat.canonicalText(ref).ifBlank { "Reference #$slot" }
        val member = refs.addMember(canonical, listOf(slot), linkType = 0, owner = 0)

        // 2) 7 个字段的 Text 成员
        val ids = IntArray(7)
        val titleText = RefFormat.titleText(ref)
        if (titleText.isNotEmpty()) {
            val id = text.addMember(
                titleText,
                List(RefFormat.TITLE_USE_COUNT) { slot },
                linkType = Reg.LINK_INLINE
            )
            ids[0] = id
            ByteIO.putI32(raw, EI.TITLE_ID, id)
        }
        val fields = RefFormat.fieldsOf(ref)
        for (i in 1 until 7) {
            val v = fields[i].trim()
            if (v.isEmpty()) continue
            ids[i] = text.addMember(v, listOf(slot), linkType = Reg.LINK_INLINE)
        }

        // 3) 元素 +44（+2 已在上面改过）
        ByteIO.putI32(raw, EI.REFERENCE_NO, member)
        elements.put(slot, raw)
        storeElements()

        // 4) reference.dat 第 member 行（不删行，按成员号补 0）
        putRefRecord(member, ids)
        return member
    }

    private fun KnowledgeTx.updateReferenceTx(slot: Int, index: Int, ref: ReferenceItem): Boolean {
        val raw = liveRecord(slot) ?: return false
        val no = if (index > 0) index else ByteIO.i32(raw, EI.REFERENCE_NO)
        if (no <= 0 || ByteIO.i32(raw, EI.REFERENCE_NO) != no) return false
        if (!refs.isLive(no)) return false

        val dat = refData()
        if (RefFormat.offsetOf(no) + RefFormat.RECORD_SIZE > dat.size) return false
        val oldIds = RefFormat.idsAt(dat, no)
        val newIds = oldIds.copyOf()
        val fields = RefFormat.fieldsOf(ref)
        var elementRec = raw

        fun currentText(id: Int): String = if (id > 0) text.text(id) else ""

        // Title（field 0）：原版会让元素标题跟着引用标题走
        val oldTitle = oldIds[0]
        val newTitle = fields[0].trim()
        if (newTitle != currentText(oldTitle).trim()) {
            if (newTitle.isEmpty()) {
                newIds[0] = 0
                dropTextUses(oldTitle, slot, 1)
            } else {
                val id = text.addMember(
                    newTitle,
                    List(RefFormat.TITLE_USE_COUNT) { slot },
                    linkType = Reg.LINK_INLINE
                )
                newIds[0] = id
                val titleWasElementTitle = ByteIO.i32(raw, EI.TITLE_ID) == oldTitle
                ByteIO.putI32(elementRec, EI.TITLE_ID, id)
                dropTextUses(oldTitle, slot, if (titleWasElementTitle) 2 else 1)
            }
        }

        for (i in 1 until 7) {
            val v = fields[i].trim()
            if (v == currentText(oldIds[i]).trim()) continue
            if (v.isEmpty()) {
                newIds[i] = 0
                dropTextUses(oldIds[i], slot, 1)
            } else {
                newIds[i] = text.addMember(v, listOf(slot), linkType = Reg.LINK_INLINE)
                dropTextUses(oldIds[i], slot, 1)
            }
        }

        elements.put(slot, elementRec)
        storeElements()
        putRefRecord(no, newIds)
        return true
    }

    private fun KnowledgeTx.removeReferenceTx(slot: Int, index: Int): Boolean {
        val raw = liveRecord(slot) ?: return false
        val no = if (index > 0) index else ByteIO.i32(raw, EI.REFERENCE_NO)
        if (no <= 0 || ByteIO.i32(raw, EI.REFERENCE_NO) != no) return false
        if (!refs.isLive(no)) return false

        val dat = refData()
        if (RefFormat.offsetOf(no) + RefFormat.RECORD_SIZE > dat.size) return false
        val ids = RefFormat.idsAt(dat, no)
        // 标题成员少一次引用（元素标题继续用着它）；其余字段直接掉到 0
        dropTextUses(ids[0], slot, 1)
        for (i in 1 until 7) dropTextUses(ids[i], slot, 1)

        putRefRecord(no, IntArray(7)) // 行保留、内容清零
        refs.tombstone(no)            // rtx 段填 0x02、len 保留、ptr 摘除
        ByteIO.putI32(raw, EI.REFERENCE_NO, 0)
        elements.put(slot, raw)
        storeElements()
        return true
    }

    private fun KnowledgeTx.addLinkTx(fromSlot: Int, toSlot: Int, label: String): Boolean {
        val fromRaw = liveRecord(fromSlot) ?: return false
        val toRaw = liveRecord(toSlot) ?: return false
        var fromRec = fromRaw
        var toRec = toRaw

        val fromMember = liveLinkMember(ByteIO.i32(fromRec, EI.LINK_NO))
        val toMember = liveLinkMember(ByteIO.i32(toRec, EI.LINK_NO))

        if (fromMember > 0 && fromMember == toMember) {
            // 已在同一组：把 to 补进链（修旧数据缺口）
            if (!links.chain(fromMember).contains(toSlot)) links.addChainNode(fromMember, toSlot)
            ByteIO.putI32(toRec, EI.LINK_NO, fromMember)
            elements.put(toSlot, toRec)
            storeElements()
            return true
        }

        if (fromMember <= 0 && toMember <= 0) {
            val display = LinkFormat.displayText(text.title(ByteIO.i32(fromRec, EI.TITLE_ID)), label, fromSlot)
            val member = links.addMember(display, listOf(fromSlot), linkType = 0, owner = fromSlot)
            ByteIO.putI32(fromRec, EI.LINK_NO, member)
            ByteIO.putI32(toRec, EI.LINK_NO, member)
            links.addChainNode(member, toSlot)
            elements.put(fromSlot, fromRec)
            elements.put(toSlot, toRec)
            storeElements()
            return true
        }

        if (fromMember <= 0) {
            links.addChainNode(toMember, fromSlot)
            ByteIO.putI32(fromRec, EI.LINK_NO, toMember)
            elements.put(fromSlot, fromRec)
            storeElements()
            return true
        }

        if (toMember <= 0) {
            links.addChainNode(fromMember, toSlot)
            ByteIO.putI32(toRec, EI.LINK_NO, fromMember)
            elements.put(toSlot, toRec)
            storeElements()
            return true
        }

        // 两组并组：to 组全部并进 from 组，to 成员墓碑化
        val targetChain = links.chain(fromMember).toMutableSet()
        val sourceChain = links.chain(toMember)
        for (s in sourceChain) {
            if (s < 1 || s == fromSlot) continue
            val rec = liveRecord(s) ?: continue
            if (targetChain.add(s)) links.addChainNode(fromMember, s)
            ByteIO.putI32(rec, EI.LINK_NO, fromMember)
            elements.put(s, rec)
        }
        if (targetChain.add(toSlot)) links.addChainNode(fromMember, toSlot)
        ByteIO.putI32(toRec, EI.LINK_NO, fromMember)
        elements.put(toSlot, toRec)
        if (links.ownerOf(fromMember) <= 0) links.setOwner(fromMember, fromSlot)
        links.tombstone(toMember)
        storeElements()
        return true
    }

    private fun KnowledgeTx.removeLinkTx(fromSlot: Int, toSlot: Int): Boolean {
        val fromRaw = liveRecord(fromSlot) ?: return false
        val toRec = liveRecord(toSlot) ?: return false
        val member = liveLinkMember(ByteIO.i32(fromRaw, EI.LINK_NO))
        if (member <= 0) return false
        if (ByteIO.i32(toRec, EI.LINK_NO) != member) return false
        if (!links.chain(member).contains(toSlot)) return false

        links.removeChainSlot(member, toSlot)
        ByteIO.putI32(toRec, EI.LINK_NO, 0)
        elements.put(toSlot, toRec)

        if (links.useCount(member) <= 0) {
            links.tombstone(member)
            val fromRec = liveRecord(fromSlot) ?: fromRaw
            ByteIO.putI32(fromRec, EI.LINK_NO, 0)
            elements.put(fromSlot, fromRec)
        } else {
            // 摘掉的是 owner 时把 owner 挪到链上第一个元素
            if (links.ownerOf(member) == toSlot) {
                val head = links.chain(member).firstOrNull { it >= 1 }
                if (head != null) links.setOwner(member, head)
            }
        }
        storeElements()
        return true
    }

    private fun KnowledgeTx.setConceptTx(slot: Int, conceptSlot: Int): Boolean {
        liveRecord(slot) ?: return false

        if (conceptSlot <= 0) return unlinkConceptTx(slot)
        if (store.info(conceptSlot) == null) return false

        val member = ensureConceptMember(conceptSlot)
        if (member <= 0) return false
        if (conceptSlot != slot) ensureConceptElement(conceptSlot, member)

        val raw = liveRecord(slot) ?: return false
        val oldMember = ByteIO.i32(raw, EI.CONCEPT_NO)
        if (oldMember > 0 && oldMember != member) {
            concepts.removeChainSlot(oldMember, slot)
            if (concepts.useCount(oldMember) <= 0) concepts.tombstone(oldMember)
        }
        if (!concepts.chain(member).contains(slot)) concepts.addChainNode(member, slot)

        ByteIO.putI32(raw, EI.CONCEPT_NO, member)
        // +65 是概念组（元素所属概念元素槽位）；概念元素自身不属于自己 -> 0
        ByteIO.putI32(raw, EI.CONCEPT_ID, if (slot == conceptSlot) 0 else conceptSlot)
        ByteIO.putU8(raw, EI.TYPE, ConceptFormat.TYPE_CONCEPT)
        elements.put(slot, raw)
        storeElements()
        return true
    }

    private fun KnowledgeTx.unlinkConceptTx(slot: Int): Boolean {
        val raw = liveRecord(slot) ?: return false
        val oldMember = ByteIO.i32(raw, EI.CONCEPT_NO)
        if (oldMember > 0) {
            concepts.removeChainSlot(oldMember, slot)
            if (concepts.useCount(oldMember) <= 0) concepts.tombstone(oldMember)
        }
        ByteIO.putI32(raw, EI.CONCEPT_NO, 0)
        ByteIO.putI32(raw, EI.CONCEPT_ID, 0)
        ByteIO.putU8(raw, EI.TYPE, ConceptFormat.TYPE_TOPIC)
        elements.put(slot, raw)
        storeElements()
        return true
    }

    /** 找 owner = conceptSlot 的活成员；没有就按元素标题建一个（链只有概念元素自己）。 */
    private fun KnowledgeTx.ensureConceptMember(conceptSlot: Int): Int {
        for (m in concepts.memRecords()) {
            if (!concepts.isLive(m.member)) continue
            if (m.unknown == conceptSlot) return m.member
        }
        val rec = liveRecord(conceptSlot) ?: return 0
        val title = text.title(ByteIO.i32(rec, EI.TITLE_ID)).ifBlank { "Concept #$conceptSlot" }
        return concepts.addMember(title, listOf(conceptSlot), linkType = 0, owner = conceptSlot)
    }

    /** 概念元素自身必须是 type=4、`+69` 指向成员、`+65 = 0`。 */
    private fun KnowledgeTx.ensureConceptElement(slot: Int, member: Int) {
        val rec = liveRecord(slot) ?: return
        val changed = ByteIO.i32(rec, EI.CONCEPT_NO) != member ||
            ByteIO.u8(rec, EI.TYPE) != ConceptFormat.TYPE_CONCEPT ||
            ByteIO.i32(rec, EI.CONCEPT_ID) != 0
        if (!changed) return
        ByteIO.putI32(rec, EI.CONCEPT_NO, member)
        ByteIO.putU8(rec, EI.TYPE, ConceptFormat.TYPE_CONCEPT)
        ByteIO.putI32(rec, EI.CONCEPT_ID, 0)
        elements.put(slot, rec)
        storeElements()
    }

    private fun KnowledgeTx.liveLinkMember(member: Int): Int =
        if (member > 0 && links.isLive(member)) member else 0

    /** 文本成员少一次引用（最多 [max] 次同槽位）；useCount 归 0 时墓碑化。 */
    private fun KnowledgeTx.dropTextUses(member: Int, slot: Int, max: Int) {
        if (member <= 0 || max <= 0) return
        var removed = 0
        while (removed < max) {
            if (!text.removeChainSlot(member, slot)) break
            removed++
        }
        if (removed > 0 && text.useCount(member) <= 0) text.tombstone(member)
    }

    // ══════════════════════════════════════════════════════════════
    //  事务内文件层
    // ══════════════════════════════════════════════════════════════

    /**
     * 事务内的知识组织写作用域。
     *
     * 元素记录用 [ElementTable]（整条 118B 底稿，只覆盖已知字段），
     * 注册表族用 [RegFamily]，`reference.dat` / `collection.ini` 用整文件字节。
     */
    internal class KnowledgeTx(private val files: TxFiles) {

        val elements: ElementTable by lazy {
            ElementTable(files.read("info/ElementInfo.dat"))
        }

        val text: RegFamily by lazy { RegFamily(files, "Text") }
        val refs: RegFamily by lazy { RegFamily(files, RefFormat.FAMILY) }
        val links: RegFamily by lazy { RegFamily(files, LinkFormat.FAMILY) }
        val concepts: RegFamily by lazy { RegFamily(files, ConceptFormat.FAMILY) }

        private var refDataCache: ByteArray? = null
        private var iniCache: ByteArray? = null

        fun elementBytes(slot: Int): ByteArray? =
            if (slot in 1..elements.rows) elements.record(slot) else null

        fun putElementBytes(slot: Int, bytes: ByteArray) {
            elements.put(slot, bytes)
            storeElements()
        }

        fun storeElements() {
            files.write("info/ElementInfo.dat", elements.bytes)
        }

        fun refData(): ByteArray =
            refDataCache ?: files.read(RefFormat.DATA_FILE).also { refDataCache = it }

        fun putRefRecord(index: Int, ids: IntArray) {
            val next = RefFormat.withRecord(refData(), index, ids)
            refDataCache = next
            files.write(RefFormat.DATA_FILE, next)
        }

        fun readFile(rel: String): ByteArray =
            files.read(rel)

        fun writeFile(rel: String, data: ByteArray) {
            files.write(rel, data)
        }

        fun ini(): ByteArray = iniCache ?: readFile(CollectionIniFormat.FILE).also { iniCache = it }

        fun putIni(data: ByteArray) {
            iniCache = data
            writeFile(CollectionIniFormat.FILE, data)
        }
    }

    /**
     * 一族注册表在事务里的读写口。
     *
     * 所有方法都是「先算好再赋值」；每次改完立刻回写 [TxFiles]，
     * 于是同一事务里后续的读能看到前面的写。
     */
    internal class RegFamily(private val files: TxFiles, val family: String) {

        private var buf: RegistryBuffers? = null

        private val useRtxOffset = family == RefFormat.FAMILY ||
            family == LinkFormat.FAMILY ||
            family == ConceptFormat.FAMILY

        private fun b(): RegistryBuffers {
            buf?.let { return it }
            val v = RegistryBuffers(
                mem = files.read("registry/$family.mem"),
                rtx = files.read("registry/$family.rtx"),
                lst = files.read("registry/$family.lst"),
                ptr = files.read("registry/$family.ptr")
            )
            buf = v
            return v
        }

        fun flush() {
            val v = b()
            files.write("registry/$family.mem", v.mem)
            files.write("registry/$family.rtx", v.rtx)
            files.write("registry/$family.lst", v.lst)
            files.write("registry/$family.ptr", v.ptr)
        }

        fun memberCount(): Int = b().memberCount

        fun memRecords(): List<RegMemRecord> = RegCodec.parseMem(b().mem)

        fun isLive(member: Int): Boolean = b().isLive(member, useRtxOffset)

        fun text(member: Int): String = b().memberText(member)

        fun title(member: Int): String = b().memberTitle(member)

        fun useCount(member: Int): Int = b().memRecord(member)?.useCount ?: 0

        fun ownerOf(member: Int): Int = b().memRecord(member)?.unknown ?: 0

        fun chain(member: Int): List<Int> {
            val m = b().memRecord(member) ?: return emptyList()
            return RegCodec.chainSlots(b().lst, m.lstRelated)
        }

        /** 追加一个成员；[linkSlots] 每个元素一个 lst 节点（可重复 = 多次引用）。 */
        fun addMember(
            textValue: String,
            linkSlots: List<Int>,
            linkType: Int,
            fileSlot: Int = 0,
            owner: Int = 0
        ): Int {
            require(linkSlots.isNotEmpty()) { "new registry member needs at least one link slot" }
            require(linkSlots.all { it >= 1 }) { "link slots must be 1-based: $linkSlots" }
            val bytes = textValue.toByteArray(Charsets.UTF_8)
            require(bytes.none { it == 0.toByte() }) { "registry text must not contain 0x00" }

            val v = b()
            require(v.mem.size % Reg.MEM_REC == 0) { ".mem size ${v.mem.size} is not a multiple of 30" }
            require(v.lst.size % Reg.LST_NODE == 0) { ".lst size ${v.lst.size} is not a multiple of 8" }
            require(v.ptr.size % Reg.PTR_REC == 0) { ".ptr size ${v.ptr.size} is not a multiple of 4" }

            val newId = v.memberCount + 1
            val offset = v.rtx.size + 1
            val blob = ByteArray(bytes.size + Reg.RTX_TRAIL)
            System.arraycopy(bytes, 0, blob, 0, bytes.size)
            blob[bytes.size] = 0
            ByteIO.putI32(blob, bytes.size + 1, newId)
            blob[bytes.size + 5] = 1

            var newLst = v.lst
            var head = 0
            for (slot in linkSlots) {
                newLst = ByteIO.concat(newLst, LinkFormat.node(slot, head))
                head = newLst.size / Reg.LST_NODE
            }

            val memRec = RegCodec.encodeMemRecord(
                offset = offset,
                length = blob.size,
                useCount = linkSlots.size,
                lstRelated = head,
                linkType = linkType
            )
            ByteIO.putI32(memRec, Reg.MEM_FILE_SLOT, fileSlot)
            ByteIO.putI32(memRec, Reg.MEM_UNKNOWN, owner)

            val insertAt = RegCodec.ptrInsertPosition(
                v.ptr,
                RegCodec.parseMem(v.mem),
                v.rtx,
                bytes
            )
            v.rtx = ByteIO.concat(v.rtx, blob)
            v.mem = ByteIO.concat(v.mem, memRec)
            v.lst = newLst
            v.ptr = ByteIO.insert(v.ptr, LinkFormat.ptrEntry(newId), insertAt)
            flush()
            return newId
        }

        /** 新节点前插：`(slot, 旧链头)`，mem+18 指新节点，useCount +1。 */
        fun addChainNode(member: Int, slot: Int) {
            val v = b()
            val m = v.memRecord(member) ?: return
            val newNode = v.lstNodes + 1
            v.lst = ByteIO.concat(v.lst, LinkFormat.node(slot, m.lstRelated))
            val base = (member - 1) * Reg.MEM_REC
            ByteIO.putI32(v.mem, base + Reg.MEM_LST_RELATED, newNode)
            ByteIO.putI32(v.mem, base + Reg.MEM_USE_COUNT, m.useCount + 1)
            flush()
        }

        /** 从链上摘掉一个 [slot] 节点；找不到返回 false。链头摘除只挪 mem+18，节点字节不动。 */
        fun removeChainSlot(member: Int, slot: Int): Boolean {
            val v = b()
            val m = v.memRecord(member) ?: return false
            var node = m.lstRelated
            var prev = 0
            var guard = 0
            while (node >= 1 && node <= v.lstNodes && guard < 10000) {
                val base = (node - 1) * Reg.LST_NODE
                val nodeSlot = ByteIO.i32(v.lst, base)
                val next = ByteIO.i32(v.lst, base + 4)
                if (nodeSlot == slot) {
                    if (prev == 0) {
                        ByteIO.putI32(v.mem, (member - 1) * Reg.MEM_REC + Reg.MEM_LST_RELATED, next)
                    } else {
                        ByteIO.putI32(v.lst, (prev - 1) * Reg.LST_NODE + 4, next)
                    }
                    val newUse = (m.useCount - 1).coerceAtLeast(0)
                    ByteIO.putI32(v.mem, (member - 1) * Reg.MEM_REC + Reg.MEM_USE_COUNT, newUse)
                    flush()
                    return true
                }
                prev = node
                node = next
                guard++
            }
            return false
        }

        fun setOwner(member: Int, owner: Int) {
            val v = b()
            if (member < 1 || (member - 1) * Reg.MEM_REC + Reg.MEM_REC > v.mem.size) return
            ByteIO.putI32(v.mem, (member - 1) * Reg.MEM_REC + Reg.MEM_UNKNOWN, owner)
            flush()
        }

        /** 墓碑化：use/linkType/offset/lst 清零、rtx 段填 0x02（len 保留）、ptr 摘除。 */
        fun tombstone(member: Int) {
            val v = b()
            v.tombstone(member, slotValue = 0)
            flush()
        }
    }

    companion object {
        /** 构造 + load；失败返回 null。 */
        fun open(root: String): KnowledgeStore? {
            val store = CollectionStore.open(root) ?: return null
            return KnowledgeStore(root, store)
        }
    }

    override fun toString(): String =
        "KnowledgeStore(root=$root, loaded=$loaded, elementRows=${runCatching { store.elementTable().rows }.getOrDefault(0)})"
}

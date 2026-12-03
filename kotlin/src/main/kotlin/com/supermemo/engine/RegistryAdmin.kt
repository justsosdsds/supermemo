package com.supermemo.engine

import com.supermemo.core.RegistryAdmin
import com.supermemo.core.RegistryFamily
import com.supermemo.core.RegistryMember
import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ElementTable
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.RegMemRecord
import com.supermemo.data.RegistryBuffers
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  `RegistryAdmin` 的实现 —— 8 个注册表族的通用管理
 * ═══════════════════════════════════════════════════════════════
 *
 * 覆盖 `Text / Image / Sound / Video / Template / Link / Reference / Concept`，
 * 每族四件套（`.mem` 30B/条、`.rtx` 变长记录、`.lst` 8B/节点、`.ptr` i32 数组）。
 *
 * ── 判活（⚠ 两套规则，按族选）──────────────────────────────────────────
 *   `Link / Reference / Concept`：活记录的 `linkType` 就是 0，只能看 `rtxOffset != 0`
 *   （[RegistryFamily.liveByRtxOffset]）。
 *   其余族：`linkType != 0`。
 *   证据：`smregistryops.RegIsLiveMember` + R12 实测。
 *
 * ── 写盘 ──────────────────────────────────────────────────────────────
 * 完全复用阶段 2 的 [TxFiles] + [TwoPhaseCommit]（[KnowledgeStore] 同一套）：
 *   1. 块内所有改动先落在内存；
 *   2. 正常结束才一次 `.tmp → rename` 提交；
 *   3. 块内抛异常 → `discard()`，磁盘一个字节不动。
 * 每个写方法都先算好新缓冲区再整体赋值，失败时四个缓冲区保持一致。
 *
 * ── 与 Pascal 的对应 ──────────────────────────────────────────────────
 *   `members`          ← `smtextreg.ParseMem` / `smregistryops.RegReadFamily`
 *   `addMember`        ← `RegAddTextMember`（ownerElement = 0 时 useCount=0、无 lst 节点；
 *                        ownerElement >= 1 时追加一个 lst 节点、useCount=1）
 *   `updateMemberText` ← `uRegistryForm` 模板 Rename：rtx 变长后重建后续成员的偏移
 *   `deleteMember`     ← `RegTombstone`（rtx 段填 0x02、`+14 rtxLength` 保留、
 *                        `.ptr` 摘除成员号；**不物理删除**）
 *   `owners`           ← 元素 `+2 / +44 / +69 / +73`、`+61`，以及 compon.dat 的 registryId
 *   `verify`           ← 四件套一致性检查
 *
 * ── 线程 ──────────────────────────────────────────────────────────────
 * 非线程安全；只在 UI 线程（或测试单线程）用。每次调用都从磁盘重读，不做缓存。
 */
class RegistryAdminImpl(val root: String) : RegistryAdmin {

    val rootDir: File = File(root)

    // ══════════════════════════════════════════════════════════════
    //  事务
    // ══════════════════════════════════════════════════════════════

    /**
     * 一个注册表事务：块内可连续调用 [RegistryTx.add] / [RegistryTx.updateText] /
     * [RegistryTx.remove]；正常结束一次两阶段提交，抛异常则全部丢弃。
     */
    fun <T> transaction(block: RegistryTx.() -> T): T {
        val files = TxFiles(rootDir)
        val tx = RegistryTx(files)
        val result = try {
            tx.block()
        } catch (t: Throwable) {
            files.discard()
            throw t
        }
        val commit = files.commit()
        if (!commit.ok) {
            throw IllegalStateException("registry transaction commit failed: ${commit.error}")
        }
        return result
    }

    /**
     * 事务内的一族注册表读写口。
     *
     * 所有写方法都是「先算好再赋值」，最后 [flush] 回 [TxFiles]；
     * 因此同一个事务里后续的读能看到前面写的结果。
     */
    class RegistryTx internal constructor(private val files: TxFiles) {

        private val cache = HashMap<RegistryFamily, RegistryBuffers>()

        fun buffersOf(family: RegistryFamily): RegistryBuffers =
            cache.getOrPut(family) {
                RegistryBuffers(
                    mem = files.read(path(family, "mem")),
                    rtx = files.read(path(family, "rtx")),
                    lst = files.read(path(family, "lst")),
                    ptr = files.read(path(family, "ptr"))
                )
            }

        fun flush(family: RegistryFamily) {
            val b = cache[family] ?: return
            files.write(path(family, "mem"), b.mem)
            files.write(path(family, "rtx"), b.rtx)
            files.write(path(family, "lst"), b.lst)
            files.write(path(family, "ptr"), b.ptr)
        }

        /**
         * 追加一个成员，返回新成员号（1 基）；参数非法 / 含 NUL 时抛异常（事务回滚）。
         * [ownerElement] = 0 表示「还没有元素引用它」（useCount=0、lstRelated=0）。
         */
        fun add(family: RegistryFamily, text: String, ownerElement: Int = 0): Int {
            require(ownerElement >= 0) { "ownerElement must be >= 0, got $ownerElement" }
            val bytes = text.toByteArray(Charsets.UTF_8)
            require(bytes.none { it == 0.toByte() }) { "registry text must not contain 0x00" }

            val b = buffersOf(family)
            require(b.mem.size % Reg.MEM_REC == 0) {
                ".mem size ${b.mem.size} is not a multiple of ${Reg.MEM_REC} (truncated file)"
            }
            require(b.lst.size % Reg.LST_NODE == 0) {
                ".lst size ${b.lst.size} is not a multiple of ${Reg.LST_NODE} (truncated file)"
            }
            require(b.ptr.size % Reg.PTR_REC == 0) {
                ".ptr size ${b.ptr.size} is not a multiple of ${Reg.PTR_REC} (truncated file)"
            }

            val newId = b.memberCount + 1
            val offset = b.rtx.size + 1
            val blobLen = bytes.size + Reg.RTX_TRAIL
            require(newId >= 1 && offset >= 1) { "registry too large (member id / rtx offset overflow)" }

            // rtx 记录：<文本> 0x00 <i32 成员号> 0x01
            val blob = ByteArray(blobLen)
            System.arraycopy(bytes, 0, blob, 0, bytes.size)
            blob[bytes.size] = 0
            ByteIO.putI32(blob, bytes.size + 1, newId)
            blob[bytes.size + 5] = 1

            // lst：只有明确给了 ownerElement 才建引用节点（否则按原版 RegAddTextMember：
            // useCount=0、lstRelated=0）
            var newLst = b.lst
            var useCount = 0
            var head = 0
            if (ownerElement >= 1) {
                newLst = ByteIO.concat(newLst, LinkFormat.node(ownerElement, 0))
                useCount = 1
                head = newLst.size / Reg.LST_NODE
            }

            // mem 记录：+22 = Template 用 -1（无组件组）表示「没有内容」，其余族为 0；
            // +26 = ownerElement（Link = 创建者元素，Concept = 概念元素槽位）。
            val rec = RegCodec.encodeMemRecord(
                offset = offset,
                length = blobLen,
                useCount = useCount,
                lstRelated = head,
                linkType = defaultLinkType(family)
            )
            ByteIO.putI32(rec, Reg.MEM_FILE_SLOT, if (family == RegistryFamily.TEMPLATE) -1 else 0)
            ByteIO.putI32(rec, Reg.MEM_UNKNOWN, ownerElement)

            // ptr：按成员文本排序键插入（与 smtextreg 完全一致）
            val insertAt = RegCodec.ptrInsertPosition(b.ptr, b.memRecords(), b.rtx, bytes)
            val ptrEntry = ByteArray(Reg.PTR_REC)
            ByteIO.putI32(ptrEntry, 0, newId)

            b.rtx = ByteIO.concat(b.rtx, blob)
            b.mem = ByteIO.concat(b.mem, rec)
            b.lst = newLst
            b.ptr = ByteIO.insert(b.ptr, ptrEntry, insertAt)
            flush(family)
            return newId
        }

        /**
         * 改成员文本。rtx 是变长记录：新长度与旧长度不同时，**所有排在它后面的成员**
         * 的 `+10 rtxOffset` 都要平移 delta；`.ptr` 摘掉旧条目后按新文本重新插入。
         *
         * 墓碑（rtxOffset=0）不允许改文本，返回 false。
         */
        fun updateText(family: RegistryFamily, memberId: Int, text: String): Boolean {
            val bytes = text.toByteArray(Charsets.UTF_8)
            if (bytes.any { it == 0.toByte() }) return false
            val b = buffersOf(family)
            val m = b.memRecord(memberId) ?: return false
            if (m.rtxOffset < 1 || m.rtxLength < Reg.RTX_TRAIL) return false
            val oldOff = m.rtxOffset
            val oldLen = m.rtxLength
            if (oldOff - 1 + oldLen > b.rtx.size) return false

            val newLen = bytes.size + Reg.RTX_TRAIL
            val blob = ByteArray(newLen)
            System.arraycopy(bytes, 0, blob, 0, bytes.size)
            blob[bytes.size] = 0
            ByteIO.putI32(blob, bytes.size + 1, memberId)
            blob[bytes.size + 5] = 1

            // 新 rtx = 前缀 + 新 blob + 后缀
            val suffixStart = oldOff - 1 + oldLen
            val newRtx = ByteArray(b.rtx.size - oldLen + newLen)
            System.arraycopy(b.rtx, 0, newRtx, 0, oldOff - 1)
            System.arraycopy(blob, 0, newRtx, oldOff - 1, newLen)
            System.arraycopy(b.rtx, suffixStart, newRtx, oldOff - 1 + newLen, b.rtx.size - suffixStart)

            // 后续成员的偏移平移（先读快照，再改 mem 字节）
            val delta = newLen - oldLen
            if (delta != 0) {
                for (other in b.memRecords()) {
                    if (other.member == memberId) continue
                    if (other.rtxOffset > oldOff) {
                        ByteIO.putI32(
                            b.mem,
                            (other.member - 1) * Reg.MEM_REC + Reg.MEM_RTX_OFFSET,
                            other.rtxOffset + delta
                        )
                    }
                }
            }
            ByteIO.putI32(
                b.mem,
                (memberId - 1) * Reg.MEM_REC + Reg.MEM_RTX_LENGTH,
                newLen
            )

            b.rtx = newRtx
            b.ptr = reinsertPtr(b, memberId, bytes)
            flush(family)
            return true
        }

        /**
         * 墓碑化（不物理删除）：rtx 段填 0x02、`+14 rtxLength` 故意保留、ptr 摘除。
         * Template 走 `scrubNameOnly`（保留记录尾部 6 字节，顺序解析才走得下去）。
         */
        fun remove(family: RegistryFamily, memberId: Int): Boolean {
            val b = buffersOf(family)
            val m = b.memRecord(memberId) ?: return false
            if (!isLive(family, m)) return false
            val slotValue = if (family == RegistryFamily.TEMPLATE) -1 else 0
            b.tombstone(memberId, slotValue, scrubNameOnly = family == RegistryFamily.TEMPLATE)
            flush(family)
            return true
        }

        private fun reinsertPtr(b: RegistryBuffers, memberId: Int, newText: ByteArray): ByteArray {
            val others = b.ptrIds().filter { it != memberId }
            val key = RegCodec.ptrSortKey(newText)
            var insertAt = others.size
            for ((i, otherId) in others.withIndex()) {
                val otherText = if (otherId in 1..b.memberCount) b.memberTextBytes(otherId) else ByteArray(0)
                if (ByteIO.compare(key, RegCodec.ptrSortKey(otherText)) < 0) {
                    insertAt = i
                    break
                }
            }
            val out = ByteArray((others.size + 1) * Reg.PTR_REC)
            var k = 0
            for (i in 0 until insertAt) {
                ByteIO.putI32(out, k++ * Reg.PTR_REC, others[i])
            }
            ByteIO.putI32(out, k++ * Reg.PTR_REC, memberId)
            for (i in insertAt until others.size) {
                ByteIO.putI32(out, k++ * Reg.PTR_REC, others[i])
            }
            return out
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  读
    // ══════════════════════════════════════════════════════════════

    /** 读一族四件套（不存在 = 空数组）。 */
    fun readFamily(family: RegistryFamily): RegistryBuffers {
        val files = TxFiles(rootDir)
        return RegistryBuffers(
            mem = files.read(path(family, "mem")),
            rtx = files.read(path(family, "rtx")),
            lst = files.read(path(family, "lst")),
            ptr = files.read(path(family, "ptr"))
        )
    }

    /** 注册表显示顺序 = `.ptr` 顺序（按成员文本排序键），后面再补 ptr 里没有的成员（墓碑）。 */
    override fun members(family: RegistryFamily): List<RegistryMember> {
        val b = runCatching { readFamily(family) }.getOrNull() ?: return emptyList()
        val recs = runCatching { b.memRecords() }.getOrElse { return emptyList() }
        val byId = recs.associateBy { it.member }
        val seen = HashSet<Int>(recs.size * 2)
        val order = ArrayList<Int>(recs.size)
        for (id in b.ptrIds()) {
            if (id in byId && seen.add(id)) order.add(id)
        }
        for (r in recs) {
            if (seen.add(r.member)) order.add(r.member)
        }
        return order.map { id -> toMember(family, b, byId.getValue(id)) }
    }

    override fun member(family: RegistryFamily, memberId: Int): RegistryMember? {
        if (memberId < 1) return null
        val b = runCatching { readFamily(family) }.getOrNull() ?: return null
        val rec = b.memRecord(memberId) ?: return null
        return toMember(family, b, rec)
    }

    private fun toMember(family: RegistryFamily, b: RegistryBuffers, rec: RegMemRecord): RegistryMember =
        RegistryMember(
            memberId = rec.member,
            family = family,
            useCount = rec.useCount,
            linkType = rec.linkType,
            rtxOffset = rec.rtxOffset,
            rtxLength = rec.rtxLength,
            fileSlot = rec.fileSlot,
            ownerElement = rec.unknown,
            text = b.memberText(rec.member),
            isLive = isLive(family, rec)
        )

    // ══════════════════════════════════════════════════════════════
    //  写（每个方法 = 一个独立事务；失败返回 0 / false，不抛异常）
    // ══════════════════════════════════════════════════════════════

    override fun addMember(family: RegistryFamily, text: String, ownerElement: Int): Int =
        runCatching { transaction { add(family, text, ownerElement) } }.getOrDefault(0)

    override fun updateMemberText(family: RegistryFamily, memberId: Int, text: String): Boolean =
        runCatching { transaction { updateText(family, memberId, text) } }.getOrDefault(false)

    override fun deleteMember(family: RegistryFamily, memberId: Int): Boolean =
        runCatching { transaction { remove(family, memberId) } }.getOrDefault(false)

    // ══════════════════════════════════════════════════════════════
    //  引用者
    // ══════════════════════════════════════════════════════════════

    /**
     * 哪些元素引用了这个成员。两条来源取并集：
     *   · `ElementInfo` 里的直接字段（Text `+2`、Template `+61`、Reference `+44`、
     *     Concept `+69`、Link `+73`）；
     *   · `compon.dat` 组件的 registryId（Text 族的正文组件；Image/Sound/Video 族）；
     *   · 注册表自己的 `.lst` 链（`useCount` 对应的槽位）。
     * 只返回仍在使用的元素槽位（空槽 / 越界槽位过滤掉）。
     */
    override fun owners(family: RegistryFamily, memberId: Int): List<Int> {
        if (memberId < 1) return emptyList()
        val info = readFile("info/ElementInfo.dat")
        if (info.isEmpty()) return emptyList()
        val table = runCatching { ElementTable(info) }.getOrNull() ?: return emptyList()
        val compon = readFile("info/compon.dat")
        val out = java.util.TreeSet<Int>()

        for (slot in table.liveSlots()) {
            val e = table.infoOrNull(slot) ?: continue
            val hit = when (family) {
                RegistryFamily.TEXT -> e.titleId == memberId ||
                    componentHits(compon, e.componPos, memberId, setOf(Compon.IMAGE, Compon.SOUND, Compon.VIDEO))

                RegistryFamily.IMAGE -> componentHits(compon, e.componPos, memberId, setOf(Compon.IMAGE))
                RegistryFamily.SOUND -> componentHits(compon, e.componPos, memberId, setOf(Compon.SOUND))
                RegistryFamily.VIDEO -> componentHits(compon, e.componPos, memberId, setOf(Compon.VIDEO))
                RegistryFamily.TEMPLATE -> e.templateId == memberId
                RegistryFamily.LINK -> e.linkNo == memberId
                RegistryFamily.REFERENCE -> e.referenceNo == memberId
                RegistryFamily.CONCEPT -> e.conceptNo == memberId
            }
            if (hit) out.add(slot)
        }

        // .lst 链：注册表自己记录的引用者槽位
        val b = runCatching { readFamily(family) }.getOrNull()
        val rec = b?.memRecord(memberId)
        if (b != null && rec != null && rec.lstRelated != 0) {
            for (s in b.chainSlots(rec.lstRelated)) {
                if (s in 1..table.rows && !table.isFree(s)) out.add(s)
            }
        }
        return out.toList()
    }

    // ══════════════════════════════════════════════════════════════
    //  一致性检查
    // ══════════════════════════════════════════════════════════════

    /**
     * 8 个族全查，返回问题清单（空 = 全部一致）。每条都带「文件 + 行号/成员号」，
     * 方便 [com.supermemo.ui.registry.RegistryVerify] 直接定位。
     *
     * 检查项：文件长度对齐、rtx 偏移/长度越界、rtx 记录尾部结构、
     * .ptr 成员号有效/不重复/引用活成员/按排序键有序、.lst 链越界/成环/长度=useCount。
     *
     * 注意：**孤儿 `.lst` 节点不报错**。原版改文本时会追加新记录、旧链节点留在文件里
     * （EXTEST Text.lst 48 个节点里只有 24 个可达），这是原版行为，不是损坏。
     */
    override fun verify(): List<String> {
        val problems = ArrayList<String>()
        for (family in RegistryFamily.values()) {
            val read = runCatching { readFamily(family) }
            val b = read.getOrNull()
            if (b == null) {
                problems.add("${family.fileName}: cannot read registry files (${read.exceptionOrNull()?.message})")
                continue
            }
            verifyFamily(family, b, problems)
        }
        return problems
    }

    private fun verifyFamily(family: RegistryFamily, b: RegistryBuffers, out: MutableList<String>) {
        val name = family.fileName
        var aligned = true
        if (b.mem.size % Reg.MEM_REC != 0) {
            out.add("$name.mem: size ${b.mem.size} is not a multiple of ${Reg.MEM_REC}")
            aligned = false
        }
        if (b.lst.size % Reg.LST_NODE != 0) {
            out.add("$name.lst: size ${b.lst.size} is not a multiple of ${Reg.LST_NODE}")
            aligned = false
        }
        if (b.ptr.size % Reg.PTR_REC != 0) {
            out.add("$name.ptr: size ${b.ptr.size} is not a multiple of ${Reg.PTR_REC}")
            aligned = false
        }
        if (!aligned) return

        val recs = runCatching { b.memRecords() }.getOrElse {
            out.add("$name.mem: cannot parse records (${it.message})")
            return
        }
        val byId = recs.associateBy { it.member }
        val nodeCount = b.lstNodes

        // ── mem / rtx ──
        for (m in recs) {
            val line = m.member
            if (m.rtxOffset != 0) {
                if (m.rtxOffset < 1 || m.rtxOffset - 1 > b.rtx.size) {
                    out.add("$name.mem line $line (member ${m.member}): rtxOffset=${m.rtxOffset} beyond $name.rtx (size ${b.rtx.size})")
                } else if (m.rtxLength < Reg.RTX_TRAIL || m.rtxOffset - 1 + m.rtxLength > b.rtx.size) {
                    out.add(
                        "$name.mem line $line (member ${m.member}): rtxOffset=${m.rtxOffset} + " +
                            "rtxLength=${m.rtxLength} runs past $name.rtx (size ${b.rtx.size})"
                    )
                } else {
                    val end = m.rtxOffset - 1 + m.rtxLength
                    val sep = b.rtx[end - Reg.RTX_TRAIL].toInt() and 0xFF
                    val embedded = ByteIO.i32(b.rtx, end - Reg.RTX_TRAIL + 1)
                    val tail = b.rtx[end - 1].toInt() and 0xFF
                    if (sep != 0) {
                        out.add("$name.rtx (member ${m.member}): text/NUL separator byte is 0x%02X, expected 0x00".format(sep))
                    }
                    if (embedded != m.member) {
                        out.add("$name.rtx (member ${m.member}): record carries member id $embedded, expected ${m.member}")
                    }
                    if (tail != 1) {
                        out.add("$name.rtx (member ${m.member}): record terminator is 0x%02X, expected 0x01".format(tail))
                    }
                }
            }

            // ── lst 链 ──
            if (m.lstRelated == 0) {
                if (m.useCount != 0) {
                    out.add("$name.mem line $line (member ${m.member}): useCount=${m.useCount} but lstRelated=0 (no chain)")
                }
            } else {
                val chain = ArrayList<Int>()
                val seen = HashSet<Int>()
                var cur = m.lstRelated
                var broken = false
                while (cur != 0) {
                    if (cur < 1 || cur > nodeCount) {
                        out.add("$name.lst (member ${m.member}): chain points at node $cur, outside 1..$nodeCount")
                        broken = true
                        break
                    }
                    if (!seen.add(cur)) {
                        out.add("$name.lst (member ${m.member}): chain has a cycle at node $cur")
                        broken = true
                        break
                    }
                    val off = (cur - 1) * Reg.LST_NODE
                    chain.add(ByteIO.i32(b.lst, off))
                    cur = ByteIO.i32(b.lst, off + 4)
                }
                if (!broken && chain.size != m.useCount) {
                    out.add("$name.mem line $line (member ${m.member}): useCount=${m.useCount} but chain length=${chain.size}")
                }
            }
        }

        // ── ptr ──
        val ids = runCatching { b.ptrIds() }.getOrElse { emptyList() }
        val ptrSeen = HashSet<Int>(ids.size * 2)
        for ((index, id) in ids.withIndex()) {
            if (id < 1 || id > recs.size) {
                out.add("$name.ptr line ${index + 1}: member $id is outside 1..${recs.size}")
                continue
            }
            if (!ptrSeen.add(id)) {
                out.add("$name.ptr line ${index + 1}: member $id listed more than once")
            }
            val rec = byId[id]
            if (rec != null && !isLive(family, rec)) {
                out.add("$name.ptr line ${index + 1}: member $id is dead (tombstone) but still listed in .ptr")
            }
        }
        // 排序：相邻两项的排序键必须非降
        var prevKey: ByteArray? = null
        var prevId = 0
        for (id in ids) {
            val rec = byId[id] ?: continue
            val key = RegCodec.ptrSortKey(b.memberTextBytes(id))
            val p = prevKey
            if (p != null && ByteIO.compare(p, key) > 0) {
                out.add(
                    "$name.ptr: order violation between member $prevId and member $id " +
                        "(member ${b.memberText(id).take(40)})"
                )
            }
            prevKey = key
            prevId = id
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  小工具
    // ══════════════════════════════════════════════════════════════

    private fun readFile(rel: String): ByteArray {
        val f = File(rootDir, rel.replace('/', File.separatorChar))
        return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }

    private fun componentHits(
        compon: ByteArray,
        componPos: Int,
        memberId: Int,
        excludedTypes: Set<Int>
    ): Boolean {
        if (componPos < 0 || compon.isEmpty()) return false
        val group = ComponCodec.parseGroup(compon, componPos) ?: return false
        return group.components.any {
            it.registryId == memberId && it.typeHeader !in excludedTypes
        }
    }

    companion object {
        /** 注册表四件套的相对路径（`/` 分隔）。 */
        fun path(family: RegistryFamily, ext: String): String = "registry/${family.fileName}.$ext"

        /**
         * 新建成员的 linkType（原版按族固定）：
         *   Text / Template = 3（内联文本 / 模板记录）
         *   Image / Sound / Video = 2（媒体成员；内容文件由媒体导入流程另建，本方法只登记名字）
         *   Link / Reference / Concept = 0（这三族活记录就是 0，判活看 rtxOffset）
         */
        fun defaultLinkType(family: RegistryFamily): Int = when (family) {
            RegistryFamily.TEXT, RegistryFamily.TEMPLATE -> Reg.LINK_INLINE
            RegistryFamily.IMAGE, RegistryFamily.SOUND, RegistryFamily.VIDEO -> 2
            RegistryFamily.LINK, RegistryFamily.REFERENCE, RegistryFamily.CONCEPT -> 0
        }

        /** 判活：按族选判据（见类注释）。 */
        fun isLive(family: RegistryFamily, m: RegMemRecord): Boolean =
            if (family.liveByRtxOffset) m.rtxOffset > 0 else m.linkType != 0
    }
}

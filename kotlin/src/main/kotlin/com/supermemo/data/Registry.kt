package com.supermemo.data

/**
 * 注册表族（registry/<族>.mem / .rtx / .lst / .ptr）—— 通用字节层。
 *
 * 转译来源：
 *   · `smtextreg.pas`（Text 族的完整读写，含 ptr 排序键与 AddTextLinked）
 *   · `smregistryops.pas`（族名参数化版本 + RegIsLiveMember 的按族判活 + 墓碑化）
 *   · `smcomponwr.pas` 里对注册表的引用方式
 *
 * ── 四件套布局（所有族一样）──────────────────────────────────────────
 *   .mem  30 字节/条
 *     +0   i32  useCount      引用次数
 *     +4   byte linkType      文本/媒体族：<> 0 表示活（Text 内联 = 3，媒体 = 2）
 *                             **Link / Reference 族的活记录 linkType 就是 0**
 *     +10  i32  rtxOffset     Text.rtx 里的一基偏移
 *     +14  i32  rtxLength     文本字节 + 1(NUL) + 4(成员号) + 1(0x01) = 文本 + 6
 *     +18  i32  lstRelated    引用链起始「节点号」（一基），0 = 无引用链
 *     +22  i32  fileSlot / componPos
 *     +26  i32  unknown
 *   文本 ID = mem 的一基行号（第 1 条记录 id = 1）。
 *
 *   .rtx  记录 = <文本字节> 0x00 <i32 成员号> 0x01；空洞/墓碑整段填 0x02
 *   .lst  8 字节/节点：(引用者槽位, 下一节点号)，节点号一基，0 = 链尾
 *   .ptr  i32 成员号数组，按成员文本的排序键字节序排列
 *
 * ── 判活（⚠ 按族选判据，见 smregistryops.RegIsLiveMember）────────────
 *   useRtxOffset = true  -> 看 rtxOffset(+10) > 0   （Link / Reference 族）
 *   useRtxOffset = false -> 看 linkType(+4) <> 0    （Text / 媒体 / Template 等）
 *   对 Link/Reference 族误用 linkType<>0 会把**刚建好的成员**当成死记录。
 *
 * ── ptr 排序键（EXTEST 16 个成员 16/16 复现原版顺序）──────────────────
 *   把挖空标记 `[...]` 与 `[.]` 各替换成单字节 0xFF，再按无符号字节序比较。
 *   含义是「挖空文本排在原文之后」——不这么做的话 `... second`(0x73)
 *   会排在 `... [...]`(0x5B) 后面，与实测相反。
 */
object Reg {
    const val MEM_REC = 30
    const val LST_NODE = 8
    const val PTR_REC = 4
    const val RTX_TRAIL = 6

    /** 墓碑 / 空洞填充字节（smregistryops.SM_REG_FILL） */
    const val FILL = 0x02

    /** 挖空标记在 **ptr 排序键**里的替换字节（smtextreg.SM_PTR_KEY_MARK）—— 注意不是 0x02 */
    const val PTR_KEY_MARK = 0xFF

    const val LINK_INLINE = 3

    // .mem 字段偏移
    const val MEM_USE_COUNT = 0
    const val MEM_LINK_TYPE = 4
    const val MEM_RTX_OFFSET = 10
    const val MEM_RTX_LENGTH = 14
    const val MEM_LST_RELATED = 18
    const val MEM_FILE_SLOT = 22
    const val MEM_UNKNOWN = 26
}

/** 一条 .mem 记录。 */
data class RegMemRecord(
    val member: Int,
    val useCount: Int,
    val linkType: Int,
    val rtxOffset: Int,
    val rtxLength: Int,
    val lstRelated: Int,
    val fileSlot: Int,
    val unknown: Int
)

/** 纯函数层（无状态）：解析 / 排序键 / 插入位置 / 编码。 */
object RegCodec {

    fun parseMem(data: ByteArray): List<RegMemRecord> {
        val n = data.size / Reg.MEM_REC
        val out = ArrayList<RegMemRecord>(n)
        for (i in 0 until n) {
            val off = i * Reg.MEM_REC
            out.add(
                RegMemRecord(
                    member = i + 1,
                    useCount = ByteIO.i32(data, off + Reg.MEM_USE_COUNT),
                    linkType = ByteIO.u8(data, off + Reg.MEM_LINK_TYPE),
                    rtxOffset = ByteIO.i32(data, off + Reg.MEM_RTX_OFFSET),
                    rtxLength = ByteIO.i32(data, off + Reg.MEM_RTX_LENGTH),
                    lstRelated = ByteIO.i32(data, off + Reg.MEM_LST_RELATED),
                    fileSlot = ByteIO.i32(data, off + Reg.MEM_FILE_SLOT),
                    unknown = ByteIO.i32(data, off + Reg.MEM_UNKNOWN)
                )
            )
        }
        return out
    }

    fun memRecord(data: ByteArray, member: Int): RegMemRecord? {
        if (member < 1) return null
        val base = (member - 1) * Reg.MEM_REC
        if (base + Reg.MEM_REC > data.size) return null
        return RegMemRecord(
            member = member,
            useCount = ByteIO.i32(data, base + Reg.MEM_USE_COUNT),
            linkType = ByteIO.u8(data, base + Reg.MEM_LINK_TYPE),
            rtxOffset = ByteIO.i32(data, base + Reg.MEM_RTX_OFFSET),
            rtxLength = ByteIO.i32(data, base + Reg.MEM_RTX_LENGTH),
            lstRelated = ByteIO.i32(data, base + Reg.MEM_LST_RELATED),
            fileSlot = ByteIO.i32(data, base + Reg.MEM_FILE_SLOT),
            unknown = ByteIO.i32(data, base + Reg.MEM_UNKNOWN)
        )
    }

    /**
     * 取成员文本字节。越界截断（Python 的 rtx[start:start+n] 语义），不报错。
     */
    fun memberText(rtx: ByteArray, m: RegMemRecord): ByteArray {
        if (m.rtxOffset < 1 || m.rtxLength < Reg.RTX_TRAIL) return ByteArray(0)
        val start = m.rtxOffset - 1
        var n = m.rtxLength - Reg.RTX_TRAIL
        if (n <= 0 || start >= rtx.size) return ByteArray(0)
        if (start + n > rtx.size) n = rtx.size - start
        return rtx.copyOfRange(start, start + n)
    }

    fun memberText(mem: ByteArray, rtx: ByteArray, member: Int): ByteArray {
        val m = memRecord(mem, member) ?: return ByteArray(0)
        return memberText(rtx, m)
    }

    /** 排序键：把 [...] / [.] 各替换成 0xFF（先 5 字节，再 3 字节，顺序与参考实现一致）。 */
    fun ptrSortKey(text: ByteArray): ByteArray {
        val dots = byteArrayOf(0x5B, 0x2E, 0x2E, 0x2E, 0x5D) // "[...]"
        val dot = byteArrayOf(0x5B, 0x2E, 0x5D) // "[.]"
        var key = ByteIO.replacePattern(text, dots, Reg.PTR_KEY_MARK.toByte())
        key = ByteIO.replacePattern(key, dot, Reg.PTR_KEY_MARK.toByte())
        return key
    }

    /** .ptr 里的成员号，按文件顺序。 */
    fun ptrIds(ptr: ByteArray): List<Int> {
        val n = ptr.size / Reg.PTR_REC
        val out = ArrayList<Int>(n)
        for (i in 0 until n) out.add(ByteIO.i32(ptr, i * Reg.PTR_REC))
        return out
    }

    /**
     * 新文本在 ptr 里的插入字节偏移。
     * 严格小于才插到它前面：键相同的成员保持「新条目排在后面」，与稳定排序一致。
     * excludeMember 用于「已有成员换内容后重新定位」（跳过它自己的旧条目）。
     */
    fun ptrInsertPosition(
        ptr: ByteArray,
        memRecords: List<RegMemRecord>,
        rtx: ByteArray,
        newText: ByteArray,
        excludeMember: Int = 0
    ): Int {
        val key = ptrSortKey(newText)
        var i = 0
        while (i + Reg.PTR_REC <= ptr.size) {
            val otherId = ByteIO.i32(ptr, i)
            if (excludeMember != 0 && otherId == excludeMember) {
                i += Reg.PTR_REC
                continue
            }
            val other = if (otherId in 1..memRecords.size) {
                memberText(rtx, memRecords[otherId - 1])
            } else {
                ByteArray(0)
            }
            if (ByteIO.compare(key, ptrSortKey(other)) < 0) return i
            i += Reg.PTR_REC
        }
        return ptr.size
    }

    /** 从 start 节点沿 next 走出引用链，返回槽位列表（节点号非法或成环提前停）。 */
    fun chainSlots(lst: ByteArray, startNode: Int): List<Int> {
        val out = ArrayList<Int>()
        val count = lst.size / Reg.LST_NODE
        var cur = startNode
        var guard = 0
        while (cur in 1..count && guard < 1000) {
            val off = (cur - 1) * Reg.LST_NODE
            out.add(ByteIO.i32(lst, off))
            cur = ByteIO.i32(lst, off + 4)
            guard++
        }
        return out
    }

    /** mem 记录编码：只写已验证的五个字段，其余字节留 0。 */
    fun encodeMemRecord(offset: Int, length: Int, useCount: Int, lstRelated: Int, linkType: Int): ByteArray {
        val rec = ByteArray(Reg.MEM_REC)
        ByteIO.putI32(rec, Reg.MEM_USE_COUNT, useCount)
        ByteIO.putU8(rec, Reg.MEM_LINK_TYPE, linkType)
        ByteIO.putI32(rec, Reg.MEM_RTX_OFFSET, offset)
        ByteIO.putI32(rec, Reg.MEM_RTX_LENGTH, length)
        ByteIO.putI32(rec, Reg.MEM_LST_RELATED, lstRelated)
        return rec
    }
}

/**
 * 一族注册表的四个缓冲区（可增长、可变）。所有写方法都先在内存里算完再提交；
 * 校验失败抛异常，四个缓冲区一个字节不动（对应 smtextreg.AddTextLinked 的约定）。
 */
class RegistryBuffers(
    var mem: ByteArray = ByteArray(0),
    var rtx: ByteArray = ByteArray(0),
    var lst: ByteArray = ByteArray(0),
    var ptr: ByteArray = ByteArray(0)
) {
    val memberCount: Int get() = mem.size / Reg.MEM_REC
    val lstNodes: Int get() = lst.size / Reg.LST_NODE
    val ptrCount: Int get() = ptr.size / Reg.PTR_REC

    fun memRecord(member: Int): RegMemRecord? = RegCodec.memRecord(mem, member)

    fun memRecords(): List<RegMemRecord> = RegCodec.parseMem(mem)

    /** 成员文本原始字节（含 0x02 填充，不含 6 字节尾巴）。 */
    fun memberTextBytes(member: Int): ByteArray {
        val m = memRecord(member) ?: return ByteArray(0)
        return RegCodec.memberText(rtx, m)
    }

    /**
     * 成员文本（显示用）：按 UTF-8 解码并去掉富文本控制字符 0x02。
     * 原版把 0x02 当格式标记（smcollection.TextPool 也是直接过滤），
     * 否则正文前面会出现一长串不可见字符。
     */
    fun memberText(member: Int): String {
        val raw = memberTextBytes(member)
        if (raw.isEmpty()) return ""
        val cleaned = raw.filter { it != 0x02.toByte() }.toByteArray()
        return ByteIO.utf8(cleaned)
    }

    /** 标题形态：去掉开头的控制字符（< 32）再 Trim，与 smcollection.ElementText 一致。 */
    fun memberTitle(member: Int): String {
        var s = memberText(member)
        var start = 0
        while (start < s.length && s[start].code < 32) start++
        return s.substring(start).trim()
    }

    /** 成员是否活。useRtxOffset = true 时按 rtxOffset 判（Link / Reference 族）。 */
    fun isLive(member: Int, useRtxOffset: Boolean = false): Boolean {
        val m = memRecord(member) ?: return false
        return if (useRtxOffset) m.rtxOffset > 0 else m.linkType != 0
    }

    fun chainSlots(startNode: Int): List<Int> = RegCodec.chainSlots(lst, startNode)

    fun ptrIds(): List<Int> = RegCodec.ptrIds(ptr)

    fun ptrPositionOf(member: Int): Int {
        var i = 0
        while (i + Reg.PTR_REC <= ptr.size) {
            if (ByteIO.i32(ptr, i) == member) return i / Reg.PTR_REC
            i += Reg.PTR_REC
        }
        return -1
    }

    /**
     * 追加一条文本并维护四个文件，返回新的成员号（= mem 行号）。
     * useCount = 1、引用链只有一个节点（refSlot）。
     */
    fun addTextLinked(text: ByteArray, refSlot: Int, linkType: Int = Reg.LINK_INLINE): Int {
        require(refSlot >= 1) { "RefSlot 必须是一基元素槽位（>=1），实际 $refSlot" }
        require(mem.size % Reg.MEM_REC == 0) {
            ".mem 长度 ${mem.size} 不是 ${Reg.MEM_REC} 的整数倍（文件被截断）"
        }
        require(lst.size % Reg.LST_NODE == 0) {
            ".lst 长度 ${lst.size} 不是 ${Reg.LST_NODE} 的整数倍（文件被截断）"
        }
        require(ptr.size % Reg.PTR_REC == 0) {
            ".ptr 长度 ${ptr.size} 不是 ${Reg.PTR_REC} 的整数倍（文件被截断）"
        }
        for (i in text.indices) {
            require(text[i] != 0.toByte()) { "文本里不允许出现 0x00（会撞上 rtx 记录分隔符）" }
        }

        val newId = memberCount + 1
        val newNode = lstNodes + 1
        val offset = rtx.size + 1
        val blobLen = text.size + Reg.RTX_TRAIL
        require(newId >= 1 && newNode >= 1 && offset >= 1) { "成员号/偏移溢出，注册表过大" }

        // rtx 记录：<文本> 0x00 <i32 成员号> 0x01
        val blob = ByteArray(blobLen)
        System.arraycopy(text, 0, blob, 0, text.size)
        blob[text.size] = 0
        ByteIO.putI32(blob, text.size + 1, newId)
        blob[text.size + 5] = 1

        // mem 记录：一条新链，useCount=1，链头就是新节点
        val rec = RegCodec.encodeMemRecord(offset, blobLen, 1, newNode, linkType)

        // lst 节点：指向本元素槽位，next=0 结束
        val node = ByteArray(Reg.LST_NODE)
        ByteIO.putI32(node, 0, refSlot)
        ByteIO.putI32(node, 4, 0)

        // ptr：按排序键找插入位置
        val memParsed = RegCodec.parseMem(mem)
        val insertAt = RegCodec.ptrInsertPosition(ptr, memParsed, rtx, text)
        val ptrEntry = ByteArray(Reg.PTR_REC)
        ByteIO.putI32(ptrEntry, 0, newId)

        // 一次性提交（先全部算好，再赋值）
        val nRtx = ByteIO.concat(rtx, blob)
        val nMem = ByteIO.concat(mem, rec)
        val nLst = ByteIO.concat(lst, node)
        val nPtr = ByteIO.insert(ptr, ptrEntry, insertAt)
        rtx = nRtx
        mem = nMem
        lst = nLst
        ptr = nPtr
        return newId
    }

    /**
     * 墓碑化一个成员（原地改 mem/rtx/ptr）。
     * slotValue：写进 +22 的值（Text/媒体 = 0，Template = -1）。
     * scrubNameOnly：true = 只把名字字节填 0x02（Template，顺序解析要尾巴）。
     * +14 rtxLength 故意保留：原版删除时不清零。
     */
    fun tombstone(member: Int, slotValue: Int, scrubNameOnly: Boolean = false) {
        val base = (member - 1) * Reg.MEM_REC
        if (member < 1 || base + Reg.MEM_REC > mem.size) return
        val off = ByteIO.i32(mem, base + Reg.MEM_RTX_OFFSET)
        val len = ByteIO.i32(mem, base + Reg.MEM_RTX_LENGTH)

        if (off >= 1 && len > 0) {
            var scrubLen = len
            if (scrubNameOnly) scrubLen = (len - Reg.RTX_TRAIL).coerceAtLeast(0)
            if (off - 1 + scrubLen > rtx.size) scrubLen = rtx.size - (off - 1)
            if (scrubLen > 0) {
                for (i in 0 until scrubLen) rtx[off - 1 + i] = Reg.FILL.toByte()
            }
        }

        ByteIO.putI32(mem, base + Reg.MEM_USE_COUNT, 0)
        mem[base + Reg.MEM_LINK_TYPE] = 0
        ByteIO.putI32(mem, base + Reg.MEM_RTX_OFFSET, 0)
        ByteIO.putI32(mem, base + Reg.MEM_LST_RELATED, 0)
        ByteIO.putI32(mem, base + Reg.MEM_FILE_SLOT, slotValue)
        ByteIO.putI32(mem, base + Reg.MEM_UNKNOWN, 0)

        // .ptr 去掉这个成员号，其余顺序不变
        val out = java.io.ByteArrayOutputStream()
        var i = 0
        while (i + Reg.PTR_REC <= ptr.size) {
            val id = ByteIO.i32(ptr, i)
            if (id != member) out.write(ptr, i, Reg.PTR_REC)
            i += Reg.PTR_REC
        }
        ptr = out.toByteArray()
    }

    /** 校验：每个成员的链长是否等于 useCount。空列表 = 全部一致。 */
    fun verifyChains(): List<String> {
        val problems = ArrayList<String>()
        for (m in memRecords()) {
            val chain = if (m.lstRelated != 0) chainSlots(m.lstRelated) else emptyList()
            if (chain.size != m.useCount) {
                problems.add("member ${m.member}: useCount=${m.useCount} but chain=$chain")
            }
        }
        return problems
    }

    fun copy(): RegistryBuffers =
        RegistryBuffers(mem.copyOf(), rtx.copyOf(), lst.copyOf(), ptr.copyOf())

    companion object {
        fun empty(): RegistryBuffers = RegistryBuffers()
    }
}

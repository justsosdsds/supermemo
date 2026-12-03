package com.supermemo.engine

import com.supermemo.data.ByteIO
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.RegMemRecord

/**
 * ═══════════════════════════════════════════════════════════════
 *  Link（元素↔元素链接）—— `registry/Link.*` + 元素 `+73`
 * ═══════════════════════════════════════════════════════════════
 *
 * 转译来源（实测 + Ghidra，见 `R12_LINKS_REPORT.md`）：
 *
 * ── Link.mem 30 字节/条 ───────────────────────────────────────────────
 * ```
 * +0   i32 useCount      链接组里的元素个数
 * +4   u8  linkType      **活记录就是 0**（Link / Reference / Concept 三族同一约定）
 * +10  i32 rtxOffset     Link.rtx 里的 1 基偏移；**0 = 墓碑**（判活看这个）
 * +14  i32 rtxLength     blob 总长（text + NUL + i32 成员号 + 0x01）；删除时保留
 * +18  i32 lstRelated    Link.lst 链头（1 基节点号）
 * +22  i32 fileSlot      0
 * +26  i32 ownerElement  创建该成员的元素的 1 基槽位
 * ```
 *
 * ── Link.rtx ──────────────────────────────────────────────────────────
 * `<成员文本> 0x00 <i32 成员号> 0x01`，成员文本 = 创建者元素的标题
 * （R12 实测 `AAA first paragraph … (6)`）。
 *
 * ── Link.lst 8 字节/节点 ──────────────────────────────────────────────
 * `(元素槽位, 下一节点号)`，1 基；新节点**前插**（新节点 next = 旧链头，
 * mem+18 指向新节点）。链上槽位就是该链接组里的元素。
 *
 * ── Link.ptr ──────────────────────────────────────────────────────────
 * 4 字节成员号数组，按成员文本排序键（`RegCodec.ptrSortKey`）排列。
 *
 * ── 元素侧 ────────────────────────────────────────────────────────────
 * `ElementInfo +73` = LinkNo（0 = 没有链接；N = Link.mem 第 N 号成员）。
 * 同组元素 `+73` 指向**同一个成员**；`Link element` 是把两个成员并组
 * （被并掉的成员墓碑化）。
 */
object LinkFormat {

    const val FAMILY = "Link"

    const val MEM_RECORD_SIZE = 30
    const val LST_NODE_SIZE = 8
    const val PTR_RECORD_SIZE = 4

    const val OFF_USE_COUNT = 0
    const val OFF_LINK_TYPE = 4
    const val OFF_RTX_OFFSET = 10
    const val OFF_RTX_LENGTH = 14
    const val OFF_LST_RELATED = 18
    const val OFF_FILE_SLOT = 22
    const val OFF_OWNER_ELEMENT = 26

    /** Link / Reference / Concept 族的活记录 linkType 都是 0。 */
    const val LIVE_LINK_TYPE = 0

    fun member(mem: ByteArray, memberNo: Int): RegMemRecord? = RegCodec.memRecord(mem, memberNo)

    fun memberCount(mem: ByteArray): Int = mem.size / MEM_RECORD_SIZE

    /** 判活：Link 族必须看 `rtxOffset > 0`，不能看 linkType。 */
    fun isLive(mem: ByteArray, memberNo: Int): Boolean =
        (member(mem, memberNo)?.rtxOffset ?: 0) > 0

    /** 成员文本（原样，去掉 `text` 后面的 6 字节尾巴）。 */
    fun text(mem: ByteArray, rtx: ByteArray, memberNo: Int): String {
        val m = member(mem, memberNo) ?: return ""
        if (m.rtxOffset < 1 || m.rtxLength < Reg.RTX_TRAIL) return ""
        return ByteIO.utf8(rtx, m.rtxOffset - 1, m.rtxLength - Reg.RTX_TRAIL)
    }

    /** 成员 `+26`（Link 族 = ownerElement；Reference = 0；Concept = 概念元素槽位）。 */
    fun ownerOf(mem: ByteArray, memberNo: Int): Int = member(mem, memberNo)?.unknown ?: 0

    /** 链头（`+18`）；0 = 空链。 */
    fun chainHead(mem: ByteArray, memberNo: Int): Int = member(mem, memberNo)?.lstRelated ?: 0

    /** 沿 `Link.lst` 走出槽位列表。 */
    fun chain(mem: ByteArray, lst: ByteArray, memberNo: Int): List<Int> =
        RegCodec.chainSlots(lst, chainHead(mem, memberNo))

    /** 链长（`useCount` 与之一致才算自洽）。 */
    fun useCount(mem: ByteArray, memberNo: Int): Int = member(mem, memberNo)?.useCount ?: 0

    /** `Link.rtx` 的一条成员 blob：`<text> 0x00 <i32 成员号> 0x01`。 */
    fun blob(text: String, memberNo: Int): ByteArray {
        require(memberNo >= 1) { "member number must be >= 1, got $memberNo" }
        val bytes = text.toByteArray(Charsets.UTF_8)
        require(bytes.none { it == 0.toByte() }) { "link text must not contain 0x00" }
        val out = ByteArray(bytes.size + Reg.RTX_TRAIL)
        System.arraycopy(bytes, 0, out, 0, bytes.size)
        out[bytes.size] = 0
        ByteIO.putI32(out, bytes.size + 1, memberNo)
        out[bytes.size + 5] = 1
        return out
    }

    /** `Link.lst` 的一个节点：`(slot, next)`。 */
    fun node(slot: Int, next: Int): ByteArray {
        require(slot >= 1) { "link chain slot must be >= 1, got $slot" }
        val out = ByteArray(LST_NODE_SIZE)
        ByteIO.putI32(out, 0, slot)
        ByteIO.putI32(out, 4, next)
        return out
    }

    /** `.ptr` 里一个成员号。 */
    fun ptrEntry(memberNo: Int): ByteArray {
        val out = ByteArray(PTR_RECORD_SIZE)
        ByteIO.putI32(out, 0, memberNo)
        return out
    }

    /**
     * 把 7 个字段的空引用（或空字符串）变成可显示的链接显示名。
     * 原版成员文本就是元素标题；标题为空时才退回 label / 占位。
     */
    fun displayText(elementTitle: String, label: String, fromSlot: Int): String {
        val t = elementTitle.trim()
        if (t.isNotEmpty()) return t
        val l = label.trim()
        if (l.isNotEmpty()) return l
        return "Link #$fromSlot"
    }
}

package com.supermemo.engine

import com.supermemo.core.ReferenceItem
import com.supermemo.data.ByteIO
import com.supermemo.data.Reg

/**
 * ═══════════════════════════════════════════════════════════════
 *  Reference（来源引用）—— `registry/reference.dat` 32 字节/条
 * ═══════════════════════════════════════════════════════════════
 *
 * 转译来源（全部实测，见 `R3_REFERENCES_FORMAT.md` / `R8B_REFERENCES_REPORT.md`）：
 *
 * ── reference.dat ─────────────────────────────────────────────────────
 * ```
 * +0   i32  恒 0（标志位，本轮所有实测都是 0）
 * +4   i32  Title    Text 注册表成员号
 * +8   i32  Author   Text 注册表成员号
 * +0xC i32  Date     Text 注册表成员号
 * +0x10 i32 Source   Text 注册表成员号
 * +0x14 i32 E-mail   Text 注册表成员号
 * +0x18 i32 Link     Text 注册表成员号
 * +0x1C i32 Comment  Text 注册表成员号
 * ```
 * 记录号（1 基）= `registry/Reference.mem` 的成员号 = 元素记录 `+44` ReferenceNo。
 * 删除引用时**不删行**：整条 32B 清零，行号继续保留（R3C_REF1 实测 rec2 全 0）。
 *
 * ── Reference 注册表族（四件套）──────────────────────────────────────
 *   `Reference.mem` 30B/条：useCount / linkType（**活记录 = 0**）/ rtxOffset /
 *   rtxLength / lstRelated / fileSlot(=0) / owner(=0)；判活必须看 `rtxOffset > 0`。
 *   `Reference.rtx`：`<text> 0x00 <i32 成员号> 0x01`，文本是整条引用的可读形式
 *   （`Title: … Author: … Date: … Source: … E-mail: … Link: … Comment: …`）。
 *   `Reference.lst` 8B/节点 `(元素槽位, 下一节点)`；`Reference.ptr` 4B 成员号，
 *   按成员文本的排序键排列。
 *
 * ── 元素侧 ────────────────────────────────────────────────────────────
 *   `ElementInfo +44` = ReferenceNo（0 = 无引用）。
 *   原版建/改引用时还会把「引用文本」写进 Text 注册表并让 `+2`(titleTextId) 指过去
 *   （怪癖，R3 §2.7 实测）；本实现只在 Title 字段非空时复刻该行为。
 */
object RefFormat {

    const val FAMILY = "Reference"

    /** `registry/reference.dat`（注意文件名全小写） */
    const val DATA_FILE = "registry/reference.dat"

    const val RECORD_SIZE = 32

    const val OFF_FLAG = 0
    const val OFF_TITLE = 4
    const val OFF_AUTHOR = 8
    const val OFF_DATE = 0xC
    const val OFF_SOURCE = 0x10
    const val OFF_EMAIL = 0x14
    const val OFF_LINK = 0x18
    const val OFF_COMMENT = 0x1C

    /** 7 个字段的偏移，顺序与原版组件菜单一致（Title/Author/Date/Source/E-mail/Link/Comment）。 */
    val FIELD_OFFSETS = intArrayOf(OFF_TITLE, OFF_AUTHOR, OFF_DATE, OFF_SOURCE, OFF_EMAIL, OFF_LINK, OFF_COMMENT)

    val FIELD_LABELS = arrayOf("Title", "Author", "Date", "Source", "E-mail", "Link", "Comment")

    fun recordCount(dat: ByteArray): Int = dat.size / RECORD_SIZE

    fun offsetOf(index: Int): Int = (index - 1) * RECORD_SIZE

    /** 读第 [index]（1 基）条记录的 7 个 Text 成员号；越界/缺文件时返回 7 个 0。 */
    fun idsAt(dat: ByteArray, index: Int): IntArray {
        val out = IntArray(7)
        if (index < 1) return out
        val base = offsetOf(index)
        if (base + RECORD_SIZE > dat.size) return out
        for (i in 0 until 7) out[i] = ByteIO.i32(dat, base + FIELD_OFFSETS[i])
        return out
    }

    /** 编一条 32B 记录；`+0` 恒 0，7 个字段依次写。 */
    fun encode(ids: IntArray): ByteArray {
        require(ids.size == 7) { "reference needs 7 Text ids, got ${ids.size}" }
        val rec = ByteArray(RECORD_SIZE)
        for (i in 0 until 7) ByteIO.putI32(rec, FIELD_OFFSETS[i], ids[i])
        return rec
    }

    /** 把第 [index] 条记录改成 [ids]；文件不够长时补 0 到该行。 */
    fun withRecord(dat: ByteArray, index: Int, ids: IntArray): ByteArray {
        require(index >= 1) { "reference index must be >= 1, got $index" }
        val need = index * RECORD_SIZE
        val out = if (dat.size < need) dat.copyOf(need) else dat.copyOf()
        System.arraycopy(encode(ids), 0, out, offsetOf(index), RECORD_SIZE)
        return out
    }

    /** 删除引用的落盘语义：记录不删，整条清零（保留行号）。 */
    fun clearRecord(dat: ByteArray, index: Int): ByteArray = withRecord(dat, index, IntArray(7))

    /** 第 [index] 条记录是否全 0（= 已被删除或从未写过）。 */
    fun isBlankRecord(dat: ByteArray, index: Int): Boolean {
        val ids = idsAt(dat, index)
        return ids.all { it == 0 }
    }

    /**
     * 读一条引用。[textOf] 通常是 `CollectionStore.textRegistry().memberText(id)`。
     * 记录存在但字段全 0 时返回一个字段全空、index 正确的 [ReferenceItem]。
     */
    fun read(dat: ByteArray, index: Int, textOf: (Int) -> String): ReferenceItem? {
        if (index < 1) return null
        if (offsetOf(index) + RECORD_SIZE > dat.size) return null
        val ids = idsAt(dat, index)
        fun t(i: Int): String = if (ids[i] > 0) textOf(ids[i]) else ""
        return ReferenceItem(
            index = index,
            title = t(0),
            author = t(1),
            date = t(2),
            source = t(3),
            email = t(4),
            link = t(5),
            comment = t(6)
        )
    }

    /** 7 个字段按原版顺序取出（给保存逻辑复用）。 */
    fun fieldsOf(ref: ReferenceItem): Array<String> =
        arrayOf(ref.title, ref.author, ref.date, ref.source, ref.email, ref.link, ref.comment)

    fun withFields(ref: ReferenceItem, fields: Array<String>): ReferenceItem = ReferenceItem(
        index = ref.index,
        title = fields[0],
        author = fields[1],
        date = fields[2],
        source = fields[3],
        email = fields[4],
        link = fields[5],
        comment = fields[6]
    )

    /** 引用在 Reference 注册表里的可读文本（`Title: … Author: … …`）。 */
    fun canonicalText(ref: ReferenceItem): String {
        val sb = StringBuilder()
        val fields = fieldsOf(ref)
        for (i in 0 until 7) {
            val v = fields[i].trim()
            if (v.isEmpty()) continue
            if (sb.isNotEmpty()) sb.append(' ')
            sb.append(FIELD_LABELS[i]).append(": ").append(v)
        }
        return sb.toString()
    }

    /** 新建引用时写进 Text 注册表的标题文本（与原版一致：引用标题 = 元素标题）。 */
    fun titleText(ref: ReferenceItem): String = ref.title.trim()

    /**
     * 引用文本进 Text 注册表时的 useCount：
     * 原版 `T18 use=2`（元素标题 + 引用数据各注册一次，链是 `[slot, slot]`）。
     */
    const val TITLE_USE_COUNT = 2

    /** Text 族内联文本的 linkType（`Reg.LINK_INLINE` = 3）。 */
    const val TEXT_LINK_TYPE = Reg.LINK_INLINE
}

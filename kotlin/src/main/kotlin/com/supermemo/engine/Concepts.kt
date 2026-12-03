package com.supermemo.engine

import com.supermemo.data.ByteIO
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.RegMemRecord

/**
 * ═══════════════════════════════════════════════════════════════
 *  Concept（概念）
 * ═══════════════════════════════════════════════════════════════
 *
 * 三块东西，别混：
 *
 * 1. **`registry/Concept.*`**：概念注册表，与 Link/Reference 同一套通用四件套。
 *    活记录 `linkType = 0`（判活看 `rtxOffset > 0`），成员文本 = 概念名
 *    （EXTEST 根概念：`Root: EXTEST`），`+26` = 概念所属元素槽位（owner）。
 *    `Concept.lst` 链上挂着「链到这个概念的**概念元素**」。
 *
 * 2. **`registry/concept.dat`**：**65 字节/条**的统计块（16 × int32 + 1 字节，尾部语义未定）。
 *    实测它不参与 Link/Unlink 的落盘，所以本模块**只读不写**（改它没有证据，会破坏原版数据）。
 *
 * 3. **`collection.ini` 的 `[Concepts] Current Concept`**：默认/当前概念的
 *    **注册表记录号**（READING_POSITION_RE.md 实测；所有 EXTEST 系集合都是 1）。
 *    这是「默认概念」的唯一落盘位置，不在 `concept.dat` 里。
 *
 * ── 元素侧字段（Ghidra `SetConceptNo` + 字节实测，见 `R12_N_THIRD_BATCH_REPORT.md`）──
 * ```
 * +0  u8   elementType     链概念 -> 4 (Concept)；解除 -> 0 (Topic)
 * +65 i32  conceptId       概念组（元素所属的概念元素槽位；ABC 集合里普通元素全是 1）
 * +69 i32  ConceptNo       概念注册表成员号（0 = 不属于任何概念）
 * +65..68 与 +69..72 不重叠：ConceptId 是 4 字节，ConceptNo 是紧随其后的 4 字节
 * ```
 *
 * 原版 `SetConceptNo(element, N)`：
 *   `+69 = N`、`+0 = (N != 0) ? 4 : 0`，再把元素从旧成员的 Concept.lst 链摘掉、
 *   加进新成员的链。**它不动 `+65`**；本实现在设置概念时额外把 `+65` 写成概念元素槽位，
 *   让「概念组」和 ABC 集合的布局自洽（见报告 Known Deviation）。
 */
object ConceptFormat {

    const val FAMILY = "Concept"

    /** `registry/concept.dat`（**小写**，65 字节/条统计块，只读） */
    const val DATA_FILE = "registry/concept.dat"

    const val STAT_RECORD_SIZE = 65
    const val STAT_INT_COUNT = 16

    const val MEM_RECORD_SIZE = 30

    /** `+26`：概念注册表成员对应的元素槽位。 */
    const val OFF_OWNER_ELEMENT = 26

    /** 概念元素类型 */
    const val TYPE_CONCEPT = 4
    const val TYPE_TOPIC = 0

    fun member(mem: ByteArray, memberNo: Int): RegMemRecord? = RegCodec.memRecord(mem, memberNo)

    fun isLive(mem: ByteArray, memberNo: Int): Boolean =
        (member(mem, memberNo)?.rtxOffset ?: 0) > 0

    fun ownerOf(mem: ByteArray, memberNo: Int): Int = member(mem, memberNo)?.unknown ?: 0

    fun text(mem: ByteArray, rtx: ByteArray, memberNo: Int): String {
        val m = member(mem, memberNo) ?: return ""
        if (m.rtxOffset < 1 || m.rtxLength < Reg.RTX_TRAIL) return ""
        return ByteIO.utf8(rtx, m.rtxOffset - 1, m.rtxLength - Reg.RTX_TRAIL)
    }

    fun chain(mem: ByteArray, lst: ByteArray, memberNo: Int): List<Int> =
        RegCodec.chainSlots(lst, member(mem, memberNo)?.lstRelated ?: 0)

    /**
     * 一条 `concept.dat` 记录：16 个 int32 + 1 字节尾部。
     * 字段语义未定，原样暴露前几个值供诊断/截图，不参与写路径。
     */
    data class ConceptStats(
        val index: Int,
        val values: IntArray,
        val tail: Int
    ) {
        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is ConceptStats) return false
            return index == other.index && values.contentEquals(other.values) && tail == other.tail
        }

        override fun hashCode(): Int = (index * 31 + values.contentHashCode()) * 31 + tail
    }

    fun statRecordCount(dat: ByteArray): Int = dat.size / STAT_RECORD_SIZE

    fun parseStats(dat: ByteArray): List<ConceptStats> {
        val n = statRecordCount(dat)
        val out = ArrayList<ConceptStats>(n)
        for (i in 1..n) {
            val base = (i - 1) * STAT_RECORD_SIZE
            val values = IntArray(STAT_INT_COUNT) { k -> ByteIO.i32(dat, base + k * 4) }
            out.add(ConceptStats(i, values, ByteIO.u8(dat, base + STAT_INT_COUNT * 4)))
        }
        return out
    }
}

/**
 * `collection.ini` 的保守读写：**只改一个键的值**，其余字节（顺序/空白/换行/大小写）
 * 全部原样保留。用 ISO-8859-1 做 1:1 字节映射，任何字节都能安全往返。
 */
object CollectionIniFormat {

    const val FILE = "collection.ini"
    const val CONCEPT_SECTION = "Concepts"
    const val DEFAULT_CONCEPT_KEY = "Current Concept"

    private const val LATIN1 = "ISO-8859-1"

    fun decode(data: ByteArray): String = String(data, charset(LATIN1))

    fun encode(text: String): ByteArray = text.toByteArray(charset(LATIN1))

    /** 读整数键；section/key 大小写不敏感。找不到返回 [default]。 */
    fun readInt(data: ByteArray, section: String, key: String, default: Int = 0): Int {
        if (data.isEmpty()) return default
        val text = decode(data)
        val lines = splitLines(text)
        var cur = ""
        var inSection = false
        for ((content, _) in lines) {
            val t = content.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                cur = t.substring(1, t.length - 1).trim()
                inSection = cur.equals(section, ignoreCase = true)
                continue
            }
            if (!inSection || t.isEmpty() || t.startsWith(";")) continue
            val eq = content.indexOf('=')
            if (eq < 0) continue
            val k = content.substring(0, eq).trim()
            if (!k.equals(key, ignoreCase = true)) continue
            val v = content.substring(eq + 1).trim()
            return v.toIntOrNull() ?: default
        }
        return default
    }

    /**
     * 写整数键。section 不存在就追加；键不存在就插在该 section 的最后一个非空行之后。
     * 换行风格沿用文件里第一个出现的换行（没有就用 CRLF）。
     */
    fun writeInt(data: ByteArray, section: String, key: String, value: Int): ByteArray {
        val text = if (data.isEmpty()) "" else decode(data)
        val eol = when {
            text.contains("\r\n") -> "\r\n"
            text.contains("\n") -> "\n"
            text.contains("\r") -> "\r"
            else -> "\r\n"
        }
        val lines = splitLines(text).toMutableList()
        val valueText = value.toString()

        var sectionHeader = -1
        var sectionEnd = lines.size
        var cur = ""
        for (i in lines.indices) {
            val t = lines[i].first.trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                if (cur.equals(section, ignoreCase = true) && sectionHeader >= 0) {
                    sectionEnd = i
                    break
                }
                cur = t.substring(1, t.length - 1).trim()
                if (cur.equals(section, ignoreCase = true)) sectionHeader = i
            }
        }

        if (sectionHeader < 0) {
            if (lines.isNotEmpty() && lines.last().first.isNotEmpty()) {
                lines.add("" to eol)
            }
            lines.add("[$section]" to eol)
            lines.add("$key=$valueText" to eol)
        } else {
            var keyLine = -1
            for (i in sectionHeader + 1 until sectionEnd) {
                val content = lines[i].first
                val t = content.trim()
                if (t.isEmpty() || t.startsWith(";")) continue
                val eq = content.indexOf('=')
                if (eq < 0) continue
                if (content.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                    keyLine = i
                    break
                }
            }
            if (keyLine >= 0) {
                lines[keyLine] = "$key=$valueText" to lines[keyLine].second
            } else {
                // 插在该 section 最后一个非空行之后
                var insertAt = sectionHeader + 1
                var i = sectionHeader + 1
                while (i < sectionEnd) {
                    if (lines[i].first.trim().isNotEmpty()) insertAt = i + 1
                    i++
                }
                lines.add(insertAt, "$key=$valueText" to eol)
            }
        }

        val sb = StringBuilder()
        for ((content, ending) in lines) {
            sb.append(content)
            if (ending.isNotEmpty()) sb.append(ending)
        }
        return encode(sb.toString())
    }

    /** 按原文件换行切行，每行带上它自己的换行符；最后一行可能没有换行。 */
    private fun splitLines(text: String): List<Pair<String, String>> {
        val out = ArrayList<Pair<String, String>>()
        var i = 0
        while (i < text.length) {
            val start = i
            while (i < text.length && text[i] != '\n' && text[i] != '\r') i++
            val content = text.substring(start, i)
            var ending = ""
            if (i < text.length) {
                if (text[i] == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
                    ending = "\r\n"
                    i += 2
                } else {
                    ending = text[i].toString()
                    i++
                }
            }
            out.add(content to ending)
        }
        if (text.isEmpty()) out.add("" to "")
        return out
    }
}

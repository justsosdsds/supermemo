package com.supermemo.reader

import java.io.File

/**
 * 高亮存储。
 *
 * 为什么要单独存而不是写进正文：
 *   · **EPUB 原文页是只读资产**，用户明确要求「不得修改或破坏原始 EPUB 文件」
 *   · 原文页的正文不在 Text 注册表里，`putHighlight` 写不进去
 *
 * 因此高亮按「槽位」存在集合的 `info/highlights.json` 里：
 *      { "12": [ {"s":10,"e":39,"c":"#ffe082"}, ... ] }
 *
 * 说明：
 *   · 原版 SuperMemo 不认识这个文件（不会因此报错，也不会读）
 *   · 普通元素的 `putHighlight`（写进正文 `<SPAN class=highlight>`）仍然保留，
 *     两条路互不干扰：写正文的走原版口径，这里存的是「渲染层标注」
 */
object HighlightStore {

    private const val FILE_NAME = "highlights.json"

    data class Mark(val start: Int, val end: Int, val color: String = "#ffe082")

    fun fileOf(collectionRoot: File): File = File(File(collectionRoot, "info"), FILE_NAME)

    /** 读全部（槽位 → 标记列表） */
    fun loadAll(collectionRoot: File): Map<Int, List<Mark>> {
        val f = fileOf(collectionRoot)
        if (!f.exists()) return emptyMap()
        return runCatching { parse(f.readText(Charsets.UTF_8)) }.getOrDefault(emptyMap())
    }

    fun load(collectionRoot: File, slot: Int): List<Mark> = loadAll(collectionRoot)[slot].orEmpty()

    /** 加一条；返回新的完整列表 */
    fun add(collectionRoot: File, slot: Int, mark: Mark): List<Mark> {
        val all = loadAll(collectionRoot).toMutableMap()
        val cur = all[slot].orEmpty().toMutableList()
        // 去重（同区间同色不重复加）
        if (cur.none { it.start == mark.start && it.end == mark.end && it.color == mark.color }) {
            cur.add(mark)
        }
        all[slot] = cur
        saveAll(collectionRoot, all)
        return cur
    }

    /** 删掉覆盖某位置的高亮（点在高亮上 = 取消） */
    fun removeAt(collectionRoot: File, slot: Int, offset: Int): List<Mark> {
        val all = loadAll(collectionRoot).toMutableMap()
        val cur = all[slot].orEmpty().filterNot { offset in it.start until it.end }.toMutableList()
        all[slot] = cur
        saveAll(collectionRoot, all)
        return cur
    }

    fun clearSlot(collectionRoot: File, slot: Int): List<Mark> {
        val all = loadAll(collectionRoot).toMutableMap()
        all[slot] = emptyList()
        saveAll(collectionRoot, all)
        return emptyList()
    }

    /** 改颜色：把与 [start,end) 有交叠的标记换成新颜色 */
    fun recolorAt(collectionRoot: File, slot: Int, offset: Int, color: String): List<Mark> {
        val all = loadAll(collectionRoot).toMutableMap()
        val cur = all[slot].orEmpty().map { m ->
            if (offset in m.start until m.end) m.copy(color = color) else m
        }
        all[slot] = cur
        saveAll(collectionRoot, all)
        return cur
    }

    /** 删掉与 [start,end) 有交叠的全部标记（按区间取消） */
    fun removeRange(collectionRoot: File, slot: Int, start: Int, end: Int): List<Mark> {
        val all = loadAll(collectionRoot).toMutableMap()
        val cur = all[slot].orEmpty().filterNot { it.start < end && start < it.end }
        all[slot] = cur
        saveAll(collectionRoot, all)
        return cur
    }

    fun saveAll(collectionRoot: File, all: Map<Int, List<Mark>>) {
        runCatching {
            val f = fileOf(collectionRoot)
            f.parentFile?.mkdirs()
            f.writeText(serialize(all), Charsets.UTF_8)
        }
    }

    // ── 极简 JSON（不引第三方库）────────────────────────────────

    private fun serialize(all: Map<Int, List<Mark>>): String {
        val sb = StringBuilder()
        sb.append("{\n")
        val entries = all.entries.filter { it.value.isNotEmpty() }
        entries.forEachIndexed { i, (slot, marks) ->
            sb.append("  \"$slot\": [")
            sb.append(marks.joinToString(",") { m ->
                "{\"s\":${m.start},\"e\":${m.end},\"c\":\"${esc(m.color)}\"}"
            })
            sb.append("]")
            if (i != entries.lastIndex) sb.append(",")
            sb.append("\n")
        }
        sb.append("}\n")
        return sb.toString()
    }

    private fun esc(s: String): String =
        s.replace("\\", "\\\\").replace("\"", "\\\"")

    private fun parse(text: String): Map<Int, List<Mark>> {
        val out = LinkedHashMap<Int, List<Mark>>()
        // 槽位块： "12": [ ... ]
        val blockRe = Regex("\"(\\d+)\"\\s*:\\s*\\[(.*?)\\]", RegexOption.DOT_MATCHES_ALL)
        for (m in blockRe.findAll(text)) {
            val slot = m.groupValues[1].toIntOrNull() ?: continue
            val body = m.groupValues[2]
            val markRe = Regex(
                "\\{\\s*\"s\"\\s*:\\s*(-?\\d+)\\s*,\\s*\"e\"\\s*:\\s*(-?\\d+)\\s*,\\s*\"c\"\\s*:\\s*\"([^\"]*)\"\\s*\\}"
            )
            val marks = markRe.findAll(body).mapNotNull { mm ->
                val s = mm.groupValues[1].toIntOrNull() ?: return@mapNotNull null
                val e = mm.groupValues[2].toIntOrNull() ?: return@mapNotNull null
                if (e <= s) return@mapNotNull null
                Mark(s, e, mm.groupValues[3].ifBlank { "#ffe082" })
            }.toList()
            if (marks.isNotEmpty()) out[slot] = marks
        }
        return out
    }
}

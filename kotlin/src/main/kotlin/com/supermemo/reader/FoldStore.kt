package com.supermemo.reader

import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  FoldStore —— 折叠状态的**集合级**存储
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么不能只用源文档 manifest：
 *   折叠信息原先存在 `sources/<id>/manifest.json` 的 extra 里。
 *   但**普通 Topic 没有源文档**（正文是自己写的 HTML），没有 manifest，
 *   于是它在页面上折的段落关掉再打开就丢了 —— 实测发现的真实缺口。
 *
 * 设计：
 *   · 文件放在集合根目录 `reader_folds.json`，按**槽位**索引：
 *       { "14": [{"index":3,"text":"段落开头..."}], "2": [...] }
 *   · 属于集合的一部分 → 现有备份/恢复天然覆盖
 *   · 与原文页完全解耦：原文文件一个字节都不改
 *   · 按槽位而不是按源：同一份原文被多个元素打开时，各自的折叠互不干扰
 *
 * 坐标/索引稳定性：
 *   块索引在页面结构变化时会漂移，所以同时存 `text`（块开头若干字），
 *   页面加载时先按索引匹配，匹配不到再按文本前缀找 —— 见 fold.js 的 smApplyFolds。
 */
object FoldStore {

    const val FILE_NAME = "reader_folds.json"

    private fun fileOf(root: File) = File(root, FILE_NAME)

    /** 读某个槽位的折叠记录 */
    fun foldsOf(root: File, slot: Int): List<FoldEntry> {
        val f = fileOf(root)
        if (!f.isFile) return emptyList()
        val text = runCatching { f.readText(Charsets.UTF_8) }.getOrDefault("")
        if (text.isBlank()) return emptyList()
        val body = extractSlotArray(text, slot) ?: return emptyList()
        return parseEntries(body)
    }

    /**
     * 记录 / 取消一条折叠。
     *
     * @param index 块索引；**-1 表示按文本前缀匹配**（自动折叠用，因为它不知道索引）
     */
    fun setFold(root: File, slot: Int, index: Int, folded: Boolean, text: String): Boolean {
        val all = readAll(root).toMutableMap()
        val list = (all[slot] ?: emptyList()).toMutableList()
        list.removeAll { it.index == index }
        if (folded) list.add(FoldEntry(index, text.take(80)))
        if (list.isEmpty()) all.remove(slot) else all[slot] = list
        return writeAll(root, all)
    }

    /** 清掉某槽位的全部折叠（「展开全部」用） */
    fun clearSlot(root: File, slot: Int): Boolean {
        val all = readAll(root).toMutableMap()
        if (all.remove(slot) == null) return true
        return writeAll(root, all)
    }

    data class FoldEntry(val index: Int, val text: String)

    // ── 极简 JSON 读写（只处理自己产出的结构，不引第三方库） ─────

    private fun readAll(root: File): Map<Int, List<FoldEntry>> {
        val f = fileOf(root)
        if (!f.isFile) return emptyMap()
        val text = runCatching { f.readText(Charsets.UTF_8) }.getOrDefault("")
        if (text.isBlank()) return emptyMap()
        val out = LinkedHashMap<Int, List<FoldEntry>>()
        // 顶层形如 {"14":[...],"2":[...]}
        val re = Regex("\"(\\d+)\"\\s*:\\s*\\[([^\\]]*)\\]")
        for (m in re.findAll(text)) {
            val slot = m.groupValues[1].toIntOrNull() ?: continue
            out[slot] = parseEntries(m.groupValues[2])
        }
        return out
    }

    private fun extractSlotArray(json: String, slot: Int): String? {
        val m = Regex("\"" + slot + "\"\\s*:\\s*\\[([^\\]]*)\\]").find(json) ?: return null
        return m.groupValues[1]
    }

    private fun parseEntries(body: String): List<FoldEntry> {
        if (body.isBlank()) return emptyList()
        val out = ArrayList<FoldEntry>()
        for (m in Regex("\\{[^}]*\\}").findAll(body)) {
            val t = m.value
            val idx = Regex("\"index\"\\s*:\\s*(-?\\d+)").find(t)
                ?.groupValues?.get(1)?.toIntOrNull() ?: continue
            val text = Regex("\"text\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")
                .find(t)?.groupValues?.get(1).orEmpty()
            out.add(FoldEntry(idx, unescape(text)))
        }
        return out
    }

    private fun writeAll(root: File, all: Map<Int, List<FoldEntry>>): Boolean = runCatching {
        val sb = StringBuilder()
        sb.append("{\n")
        var first = true
        for ((slot, list) in all) {
            if (list.isEmpty()) continue
            if (!first) sb.append(",\n")
            first = false
            sb.append("  \"").append(slot).append("\": [")
            list.forEachIndexed { i, e ->
                if (i > 0) sb.append(", ")
                sb.append("{\"index\":").append(e.index)
                    .append(",\"text\":\"").append(escape(e.text)).append("\"}")
            }
            sb.append("]")
        }
        sb.append("\n}\n")
        val f = fileOf(root)
        val tmp = File(root, FILE_NAME + ".tmp")
        tmp.writeText(sb.toString(), Charsets.UTF_8)
        if (f.exists()) f.delete()
        tmp.renameTo(f)
    }.getOrDefault(false)

    private fun escape(s: String): String {
        val sb = StringBuilder(s.length + 8)
        for (c in s) {
            when (c) {
                '\\' -> sb.append("\\\\")
                '"' -> sb.append("\\\"")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> if (c < ' ') sb.append(' ') else sb.append(c)
            }
        }
        return sb.toString()
    }

    private fun unescape(s: String): String {
        val sb = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c == '\\' && i + 1 < s.length) {
                when (s[i + 1]) {
                    'n' -> sb.append('\n'); 'r' -> sb.append('\r'); 't' -> sb.append('\t')
                    '"' -> sb.append('"'); '\\' -> sb.append('\\'); '/' -> sb.append('/')
                    else -> sb.append(s[i + 1])
                }
                i += 2
            } else { sb.append(c); i++ }
        }
        return sb.toString()
    }
}

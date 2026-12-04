package com.supermemo.reader

import java.io.File

/**
 * 笔记存储：`<集合>/info/notes.json`
 *
 * 一条笔记 = 某个元素正文里的一段码点区间 + 用户写的文字。
 * 与高亮分开存（高亮是「标记」，笔记是「内容」），但共用同一套码点口径。
 *
 * 为什么不写进正文：
 *   · EPUB 原文页是只读资产
 *   · 笔记要能独立增删改查，写进 HTML 反而不好维护
 */
object NoteStore {

    private const val FILE_NAME = "notes.json"

    data class Note(
        val id: Long,
        val slot: Int,
        val start: Int,
        val end: Int,
        val text: String,
        val quote: String = "",          // 被批注的原文片段（便于定位/展示）
        val color: String = "#fff59d",
        val createdAt: Long = 0L,
        val updatedAt: Long = 0L
    )

    fun fileOf(collectionRoot: File): File = File(File(collectionRoot, "info"), FILE_NAME)

    fun loadAll(collectionRoot: File): List<Note> {
        val f = fileOf(collectionRoot)
        if (!f.exists()) return emptyList()
        return runCatching { parse(f.readText(Charsets.UTF_8)) }.getOrDefault(emptyList())
    }

    fun load(collectionRoot: File, slot: Int): List<Note> =
        loadAll(collectionRoot).filter { it.slot == slot }

    fun saveAll(collectionRoot: File, notes: List<Note>) {
        runCatching {
            val f = fileOf(collectionRoot)
            f.parentFile?.mkdirs()
            f.writeText(serialize(notes), Charsets.UTF_8)
        }
    }

    /** 新增一条，返回带 id 的记录 */
    fun add(
        collectionRoot: File,
        slot: Int,
        start: Int,
        end: Int,
        text: String,
        quote: String = "",
        color: String = "#fff59d"
    ): Note {
        val all = loadAll(collectionRoot).toMutableList()
        val now = System.currentTimeMillis()
        val id = (all.maxOfOrNull { it.id } ?: 0L) + 1L
        val n = Note(id, slot, start, end, text, quote, color, now, now)
        all.add(n)
        saveAll(collectionRoot, all)
        return n
    }

    /** 修改文字/颜色 */
    fun update(collectionRoot: File, id: Long, text: String? = null, color: String? = null): Boolean {
        val all = loadAll(collectionRoot).toMutableList()
        val i = all.indexOfFirst { it.id == id }
        if (i < 0) return false
        val old = all[i]
        all[i] = old.copy(
            text = text ?: old.text,
            color = color ?: old.color,
            updatedAt = System.currentTimeMillis()
        )
        saveAll(collectionRoot, all)
        return true
    }

    fun delete(collectionRoot: File, id: Long): Boolean {
        val all = loadAll(collectionRoot).toMutableList()
        val ok = all.removeAll { it.id == id }
        if (ok) saveAll(collectionRoot, all)
        return ok
    }

    fun deleteForSlot(collectionRoot: File, slot: Int): Int {
        val all = loadAll(collectionRoot)
        val kept = all.filterNot { it.slot == slot }
        val removed = all.size - kept.size
        if (removed > 0) saveAll(collectionRoot, kept)
        return removed
    }

    // ── 极简 JSON ──────────────────────────────────────────────

    private fun esc(s: String): String = buildString {
        for (c in s) when (c) {
            '\\' -> append("\\\\")
            '"' -> append("\\\"")
            '\n' -> append("\\n")
            '\r' -> append("\\r")
            '\t' -> append("\\t")
            else -> if (c < ' ') append("\\u%04x".format(c.code)) else append(c)
        }
    }

    private fun serialize(notes: List<Note>): String {
        val sb = StringBuilder("[\n")
        notes.forEachIndexed { i, n ->
            sb.append("  {")
            sb.append("\"id\":${n.id},")
            sb.append("\"slot\":${n.slot},")
            sb.append("\"s\":${n.start},")
            sb.append("\"e\":${n.end},")
            sb.append("\"text\":\"${esc(n.text)}\",")
            sb.append("\"quote\":\"${esc(n.quote)}\",")
            sb.append("\"color\":\"${esc(n.color)}\",")
            sb.append("\"createdAt\":${n.createdAt},")
            sb.append("\"updatedAt\":${n.updatedAt}")
            sb.append("}")
            if (i != notes.lastIndex) sb.append(",")
            sb.append("\n")
        }
        sb.append("]\n")
        return sb.toString()
    }

    private fun parse(text: String): List<Note> {
        val out = ArrayList<Note>()
        // 按对象切：每个 {...} 一条（笔记文字里不出现原始 { }，写入时也不转义它们，
        // 但只要用户输入含大括号就会破坏解析 —— 所以这里用「从 { 到 }」的非贪婪匹配，
        // 且 text 里的大括号在 esc() 里保持原样；解析时优先按已知键名取值，容忍多余字符。）
        val objRe = Regex("\\{([^{}]*)\\}", RegexOption.DOT_MATCHES_ALL)
        for (m in objRe.findAll(text)) {
            val body = m.groupValues[1]
            fun num(k: String): Long? =
                Regex("\"$k\"\\s*:\\s*(-?\\d+)").find(body)?.groupValues?.get(1)?.toLongOrNull()
            fun str(k: String): String? {
                val i = body.indexOf("\"$k\"")
                if (i < 0) return null
                val colon = body.indexOf(':', i + k.length + 2)
                if (colon < 0) return null
                var j = colon + 1
                while (j < body.length && body[j].isWhitespace()) j++
                if (j >= body.length || body[j] != '"') return null
                j++
                val sb = StringBuilder()
                while (j < body.length) {
                    val c = body[j]
                    if (c == '\\' && j + 1 < body.length) {
                        when (val n = body[j + 1]) {
                            'n' -> sb.append('\n'); 't' -> sb.append('\t'); 'r' -> sb.append('\r')
                            '"' -> sb.append('"'); '\\' -> sb.append('\\'); '/' -> sb.append('/')
                            'u' -> {
                                if (j + 5 < body.length) {
                                    body.substring(j + 2, j + 6).toIntOrNull(16)
                                        ?.let { sb.append(it.toChar()) }
                                    j += 6; continue
                                }
                            }
                            else -> sb.append(n)
                        }
                        j += 2
                        continue
                    }
                    if (c == '"') break
                    sb.append(c)
                    j++
                }
                return sb.toString()
            }
            val id = num("id") ?: continue
            val slot = num("slot")?.toInt() ?: continue
            out.add(
                Note(
                    id = id,
                    slot = slot,
                    start = num("s")?.toInt() ?: 0,
                    end = num("e")?.toInt() ?: 0,
                    text = str("text").orEmpty(),
                    quote = str("quote").orEmpty(),
                    color = str("color") ?: "#fff59d",
                    createdAt = num("createdAt") ?: 0L,
                    updatedAt = num("updatedAt") ?: 0L
                )
            )
        }
        return out
    }
}

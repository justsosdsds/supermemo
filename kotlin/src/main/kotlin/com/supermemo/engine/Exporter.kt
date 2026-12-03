package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementType
import com.supermemo.core.ExportReport
import com.supermemo.core.ExportRequest
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Export —— 导出（H 模块）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 三种格式，对应原版的三个入口：
 *
 *   html  ← `uSMMain.R7ExportCollection`（File ▸ Export ▸ Document / HTML export）
 *           每元素一个文件：`<slot>_<sanitized title>.html`；正文原样嵌入，
 *           带 `uHTMLForm` / R7 的同一套极简样式（Segoe UI / 900px 版心）。
 *   text  ← `uBrowser.ExportQAText` 的「去标签」思路；每元素一个 `.txt`，
 *           正文是块级标签变换行后的纯文本。
 *   xml   ← `uBrowser.ExportQaXml` 的元素 + Q/A 口径，但按任务书要求输出
 *           **元素树**（`<element slot=…><question/><answer/><children/></element>`），
 *           不是原版 schema（原版 XML schema 未解，不假装复刻）。
 *
 * `includeChildren = true` 时递归导出子孙（按 contents 兄弟链顺序，去重）。
 *
 * 文件名清洗：Windows 非法字符 `\ / : * ? " < > |` 与控制字符 → `_`；
 * 每个文件名都带槽位前缀，所以重名不可能撞车。
 */
class Exporter(private val reader: CollectionReader) {

    /** 上报的逐元素错误最多几条 */
    private val messageLimit = 40

    // ══════════════════════════════════════════════════════════════════════
    //  入口
    // ══════════════════════════════════════════════════════════════════════

    fun export(req: ExportRequest): ExportReport = exportItems(req)

    fun exportItems(req: ExportRequest): ExportReport {
        val format = req.format.trim().lowercase()
        val target = req.targetDir.trim()
        if (target.isEmpty()) {
            return ExportReport(false, 0, "", listOf("target directory is empty"))
        }
        val dir = File(target)
        val slots = collectSlots(req)
        if (slots.isEmpty()) {
            return ExportReport(false, 0, dir.absolutePath, listOf("no element to export"))
        }
        if (!dir.isDirectory && !dir.mkdirs()) {
            return ExportReport(false, 0, dir.absolutePath,
                listOf("cannot create target directory: ${dir.absolutePath}"))
        }
        return when (format) {
            "html", "htm" -> exportHtml(slots, dir)
            "text", "txt", "plain" -> exportText(slots, dir)
            "xml" -> exportXml(slots, dir)
            else -> ExportReport(false, 0, dir.absolutePath,
                listOf("unknown format \"${req.format}\" (expected html / text / xml)"))
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  元素范围
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 请求的槽位 + （可选）全部子孙。空 [ExportRequest.slots] = 全部活元素。
     * 顺序：先按请求顺序做深度优先，父在前、子在后。
     */
    private fun collectSlots(req: ExportRequest): List<Int> {
        val base = if (req.slots.isNotEmpty()) req.slots.filter { it > 0 } else reader.allSlots()
        val visited = HashSet<Int>()
        val out = ArrayList<Int>()

        fun add(slot: Int, depth: Int) {
            if (slot < 1 || depth > 512) return
            if (!visited.add(slot)) return
            if (reader.element(slot) == null) return
            out += slot
            if (req.includeChildren) {
                for (child in reader.childrenOf(slot)) add(child, depth + 1)
            }
        }

        for (slot in base) add(slot, 0)
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  HTML
    // ══════════════════════════════════════════════════════════════════════

    private fun exportHtml(slots: List<Int>, dir: File): ExportReport {
        val messages = ArrayList<String>()
        var written = 0
        var failed = 0
        for (slot in slots) {
            val view = reader.element(slot)
            if (view == null) {
                failed++
                note(messages, "slot $slot: not a live element")
                continue
            }
            val title = view.title.ifBlank { "(untitled)" }
            val rawBody = reader.body(slot)
            val bodyHtml = if (ImportText.looksLikeHtml(rawBody)) {
                rawBody
            } else {
                ImportText.plainToHtml(rawBody)
            }
            val page = htmlPage(slot, title, view.type, bodyHtml)
            val file = File(dir, fileName(slot, title, "html"))
            try {
                file.writeText(page, Charsets.UTF_8)
                written++
            } catch (e: Exception) {
                failed++
                note(messages, "slot $slot: ${e.message}")
            }
        }
        messages += "HTML export: $written file(s) -> ${dir.absolutePath}"
        return ExportReport(failed == 0 && written > 0, written, dir.absolutePath, messages)
    }

    private fun htmlPage(slot: Int, title: String, type: Int, bodyHtml: String): String {
        val escTitle = ImportText.escapeHtml(title)
        val sb = StringBuilder(bodyHtml.length + 512)
        sb.append("<!DOCTYPE html>\r\n")
        sb.append("<html><head><meta charset=\"utf-8\">\r\n")
        sb.append("<title>").append(escTitle).append("</title>\r\n")
        sb.append("<style>")
        sb.append("body{font-family:\"Segoe UI\",Arial,sans-serif;max-width:900px;")
        sb.append("margin:24px auto;padding:0 16px;color:#222}")
        sb.append(".meta{color:#888;font-size:12px;margin:0 0 18px}")
        sb.append("</style>\r\n")
        sb.append("</head><body>\r\n")
        sb.append("<h1>").append(escTitle).append("</h1>\r\n")
        sb.append("<p class=\"meta\">slot ").append(slot).append(" · ")
            .append(typeName(type)).append("</p>\r\n")
        if (bodyHtml.isBlank()) {
            sb.append("<p><i>(no text body)</i></p>\r\n")
        } else {
            sb.append("<div class=\"body\">").append(bodyHtml).append("</div>\r\n")
        }
        sb.append("</body></html>\r\n")
        return sb.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯文本
    // ══════════════════════════════════════════════════════════════════════

    private fun exportText(slots: List<Int>, dir: File): ExportReport {
        val messages = ArrayList<String>()
        var written = 0
        var failed = 0
        for (slot in slots) {
            val view = reader.element(slot)
            if (view == null) {
                failed++
                note(messages, "slot $slot: not a live element")
                continue
            }
            val title = view.title.ifBlank { "(untitled)" }
            val rawBody = reader.body(slot)
            val plain = if (ImportText.looksLikeHtml(rawBody)) {
                ImportText.htmlToPlain(rawBody)
            } else {
                rawBody.replace("\r\n", "\n").replace('\r', '\n').trim()
            }
            val file = File(dir, fileName(slot, title, "txt"))
            try {
                file.writeText(plain + "\n", Charsets.UTF_8)
                written++
            } catch (e: Exception) {
                failed++
                note(messages, "slot $slot: ${e.message}")
            }
        }
        messages += "text export: $written file(s) -> ${dir.absolutePath}"
        return ExportReport(failed == 0 && written > 0, written, dir.absolutePath, messages)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  XML（元素树）
    // ══════════════════════════════════════════════════════════════════════

    private fun exportXml(slots: List<Int>, dir: File): ExportReport {
        val messages = ArrayList<String>()
        val requested = slots.toHashSet()

        // 如果某个请求槽位已经被另一个请求槽位的子孙链覆盖，就不要再当根写一遍
        val nested = HashSet<Int>()
        if (requested.size > 1) {
            for (slot in slots) {
                val seen = HashSet<Int>()
                fun scan(s: Int, depth: Int) {
                    if (depth > 512 || !seen.add(s)) return
                    for (child in reader.childrenOf(s)) {
                        if (child in requested && child != slot) nested += child
                        scan(child, depth + 1)
                    }
                }
                scan(slot, 0)
            }
        }
        val roots = slots.filter { it !in nested }

        val collectionName = File(reader.root).name.ifBlank { "collection" }
        val sb = StringBuilder(4096)
        sb.append("<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n")
        sb.append("<!-- Kotlin migration export: element tree, not the original SuperMemo XML schema. -->\r\n")
        sb.append("<supermemo-export collection=\"").append(xmlEscape(collectionName))
            .append("\" count=\"").append(slots.size)
            .append("\" format=\"tree\">\r\n")

        val visited = HashSet<Int>()
        var emitted = 0

        fun writeElement(slot: Int, depth: Int) {
            if (depth > 512 || !visited.add(slot)) return
            val view = reader.element(slot) ?: return
            val indent = "  ".repeat(depth + 1)
            sb.append(indent)
                .append("<element slot=\"").append(slot)
                .append("\" type=\"").append(typeName(view.type))
                .append("\" state=\"").append(view.state)
                .append("\" reps=\"").append(view.reps)
                .append("\" interval=\"").append(view.interval)
                .append("\" af=\"").append(formatAf(view.af))
                .append("\" title=\"").append(xmlEscape(view.title)).append("\">\r\n")
            sb.append(indent).append("  <question>").append(xmlEscape(view.title))
                .append("</question>\r\n")
            val rawBody = reader.body(slot)
            val plain = if (ImportText.looksLikeHtml(rawBody)) {
                ImportText.htmlToPlain(rawBody)
            } else {
                rawBody.replace("\r\n", "\n").replace('\r', '\n').trim()
            }
            sb.append(indent).append("  <answer>").append(xmlEscape(plain))
                .append("</answer>\r\n")
            val kids = reader.childrenOf(slot).filter { reader.element(it) != null }
            if (kids.isNotEmpty()) {
                sb.append(indent).append("  <children>\r\n")
                for (k in kids) writeElement(k, depth + 2)
                sb.append(indent).append("  </children>\r\n")
            }
            sb.append(indent).append("</element>\r\n")
            emitted++
        }

        for (slot in roots) writeElement(slot, 0)
        sb.append("</supermemo-export>\r\n")

        val name = sanitizeFilePart(collectionName) + ".xml"
        val file = File(dir, name)
        return try {
            file.writeText(sb.toString(), Charsets.UTF_8)
            messages += "XML export: $emitted element(s) -> ${file.absolutePath}"
            ExportReport(true, 1, dir.absolutePath, messages)
        } catch (e: Exception) {
            ExportReport(false, 0, dir.absolutePath,
                messages + "cannot write ${file.absolutePath}: ${e.message}")
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  小工具
    // ══════════════════════════════════════════════════════════════════════

    private fun fileName(slot: Int, title: String, ext: String): String =
        "${slot}_${sanitizeFilePart(title)}.$ext"

    /** Windows 安全文件名：非法字符/控制字符 → `_`；去首尾点与空格；限长 60。 */
    fun sanitizeFilePart(raw: String, max: Int = 60): String {
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            val bad = ch.code < 32 || ch == '\\' || ch == '/' || ch == ':' || ch == '*' ||
                ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|'
            sb.append(if (bad) '_' else ch)
        }
        var s = sb.toString().replace(Regex("\\s+"), " ").trim().trim('.', ' ')
        if (s.isEmpty()) s = "untitled"
        if (s.length > max) {
            var end = max
            if (end > 0 && Character.isHighSurrogate(s[end - 1])) end--
            s = s.substring(0, end).trim()
            if (s.isEmpty()) s = "untitled"
        }
        return s
    }

    private fun typeName(type: Int): String = when (type) {
        ElementType.TOPIC -> "topic"
        ElementType.ITEM -> "item"
        ElementType.TASK -> "task"
        ElementType.CONCEPT -> "concept"
        else -> "type$type"
    }

    private fun xmlEscape(s: String): String {
        val sb = StringBuilder(s.length + 8)
        for (ch in s) {
            when (ch) {
                '&' -> sb.append("&amp;")
                '<' -> sb.append("&lt;")
                '>' -> sb.append("&gt;")
                '"' -> sb.append("&quot;")
                '\'' -> sb.append("&apos;")
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    /** AF 用 3 位小数（与 uBrowser.ExportQaXml 的 FormatFloat('0.###') 一致）。 */
    private fun formatAf(af: Double): String =
        java.lang.String.format(java.util.Locale.ROOT, "%.3f", af)
            .trimEnd('0').trimEnd('.').ifEmpty { "0" }

    private fun note(messages: MutableList<String>, line: String) {
        if (messages.size < messageLimit) messages += line
        else if (messages.size == messageLimit) messages += "… more errors suppressed"
    }
}

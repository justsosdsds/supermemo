package com.supermemo.ui.tools

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.ui.theme.AppTheme
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  文本导入（`uImportTXTDlg` 18h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uImportTXTDlg` 的做法（`ParseRecords`，逐行对照）：
 *   · 记录之间用**空行**分隔；
 *   · 支持 `Q:` / `QUESTION:` 与 `A:` / `ANSWER:` 前缀（大小写不敏感）；
 *   · `+` / `-` 开头的行是 MCT 选项，原样进答案；
 *   · 没有前缀时：第一条非空行 = 问题，其余 = 答案；
 *   · "Decode UTF-8" 勾上时文件必须是合法 UTF-8（自己实现的校验器）；
 *   · 两组模板单选落盘到 `[ImportTXT] QATemplate / MCTTemplate`。
 *
 * 本文件把这套解析做成纯函数（可测），并在 [TextImportEngine] 里用
 * `CollectionWriter.transaction` 一次建元素（任一步失败整批回滚）。
 *
 * 比 `ui/import/ImportDialog.kt` 多的选项：**编码选择**、**记录分隔符**、
 * **标题来源**。原版的模板单选需要模板注册表写接口（当前 `TxScope` 没有），
 * 所以这里**不做**模板应用，界面上也不放假的模板下拉框 —— 报告里记为降级。
 */
object TextImport {

    /** 记录分隔符 */
    enum class Delimiter(val label: String) {
        BLANK_LINE("空行"),
        HORIZONTAL_RULE("---（单独一行）"),
        THREE_HASH("###（单独一行）")
    }

    /** 标题来源 */
    enum class TitleSource(val label: String) {
        FIRST_LINE("首行"),
        QUESTION("Q: 行（没有则首行）"),
        FILENAME("文件名")
    }

    enum class Encoding(val label: String) {
        AUTO("自动（先 UTF-8，再 GBK）"),
        UTF8("UTF-8"),
        GBK("GBK / GB18030"),
        LATIN1("ISO-8859-1")
    }

    data class Options(
        val encoding: Encoding = Encoding.AUTO,
        val delimiter: Delimiter = Delimiter.BLANK_LINE,
        val titleSource: TitleSource = TitleSource.QUESTION,
        val makeTopic: Boolean = false,
        val requireValidUtf8: Boolean = false
    )

    /** 一条 Q/A 记录 */
    data class Record(
        val question: String,
        val answer: String,
        val options: List<String>,
        val fullText: String
    ) {
        fun title(source: TitleSource, fileName: String): String = when (source) {
            TitleSource.QUESTION -> question.ifBlank { fileName }
            TitleSource.FIRST_LINE -> fullText.lineSequence().firstOrNull { it.isNotBlank() }
                ?.trim() ?: fileName
            TitleSource.FILENAME -> fileName
        }
    }

    data class ParseResult(
        val records: List<Record>,
        val encodingUsed: String,
        val warnings: List<String>,
        val error: String? = null
    )

    // ── 编码 ─────────────────────────────────────────────────────────────

    /**
     * UTF-8 合法性校验（移植原版 `IsValidUtf8`：拒绝过长编码和代理区）。
     */
    fun isValidUtf8(bytes: ByteArray, from: Int = 0, to: Int = bytes.size): Boolean {
        var i = from
        while (i < to) {
            val b = bytes[i].toInt() and 0xFF
            if (b < 0x80) { i++; continue }
            val follow: Int
            var cp: Int
            when {
                (b and 0xE0) == 0xC0 -> { follow = 1; cp = b and 0x1F }
                (b and 0xF0) == 0xE0 -> { follow = 2; cp = b and 0x0F }
                (b and 0xF8) == 0xF0 -> { follow = 3; cp = b and 0x07 }
                else -> return false
            }
            if (i + follow >= to) return false
            for (k in 1..follow) {
                val c = bytes[i + k].toInt() and 0xFF
                if ((c and 0xC0) != 0x80) return false
                cp = (cp shl 6) or (c and 0x3F)
            }
            if (cp > 0x10FFFF || (cp in 0xD800..0xDFFF)) return false
            // 过长编码
            if ((follow == 1 && cp < 0x80) || (follow == 2 && cp < 0x800) ||
                (follow == 3 && cp < 0x10000)
            ) return false
            i += follow + 1
        }
        return true
    }

    private fun charsetOf(name: String): Charset? = runCatching { Charset.forName(name) }.getOrNull()

    /** 按选项解码；返回 (文本, 实际编码, 错误) */
    fun decode(bytes: ByteArray, encoding: Encoding): Triple<String, String, String?> {
        fun strict(cs: Charset): String? = runCatching {
            cs.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes)).toString()
        }.getOrNull()

        return when (encoding) {
            Encoding.UTF8 -> {
                val t = charsetOf("UTF-8")?.let { strict(it) }
                if (t == null) Triple("", "UTF-8", "文件不是合法 UTF-8") else Triple(t, "UTF-8", null)
            }
            Encoding.GBK -> {
                val cs = charsetOf("GB18030") ?: charsetOf("GBK")
                if (cs == null) Triple("", "GBK", "JVM 不支持 GBK/GB18030")
                else Triple(String(bytes, cs), cs.name(), null)
            }
            Encoding.LATIN1 -> Triple(String(bytes, Charsets.ISO_8859_1), "ISO-8859-1", null)
            Encoding.AUTO -> {
                if (isValidUtf8(bytes)) {
                    Triple(String(bytes, Charsets.UTF_8), "UTF-8", null)
                } else {
                    val cs = charsetOf("GB18030") ?: charsetOf("GBK")
                    if (cs == null) {
                        Triple(String(bytes, Charsets.ISO_8859_1), "ISO-8859-1", null)
                    } else {
                        Triple(String(bytes, cs), cs.name(), null)
                    }
                }
            }
        }
    }

    // ── 解析 ─────────────────────────────────────────────────────────────

    private fun peel(prefix: String, s: String): String? =
        if (s.length >= prefix.length && s.substring(0, prefix.length).equals(prefix, true)) {
            s.substring(prefix.length).trim()
        } else null

    /** 按分隔符切记录（空行 / --- / ###） */
    private fun splitRecords(text: String, delimiter: Delimiter): List<String> {
        val norm = text.replace("\r\n", "\n").replace('\r', '\n')
        val chunks = ArrayList<String>()
        when (delimiter) {
            Delimiter.BLANK_LINE -> {
                val cur = StringBuilder()
                for (line in norm.split('\n')) {
                    if (line.isBlank()) {
                        if (cur.isNotBlank()) {
                            chunks.add(cur.toString().trim()); cur.setLength(0)
                        }
                    } else {
                        cur.append(line).append('\n')
                    }
                }
                if (cur.isNotBlank()) chunks.add(cur.toString().trim())
            }
            Delimiter.HORIZONTAL_RULE, Delimiter.THREE_HASH -> {
                val marker = if (delimiter == Delimiter.HORIZONTAL_RULE) "---" else "###"
                val cur = StringBuilder()
                for (line in norm.split('\n')) {
                    if (line.trim() == marker) {
                        if (cur.isNotBlank()) {
                            chunks.add(cur.toString().trim()); cur.setLength(0)
                        }
                    } else {
                        cur.append(line).append('\n')
                    }
                }
                if (cur.isNotBlank()) chunks.add(cur.toString().trim())
            }
        }
        return chunks
    }

    /** 解析一段文本（纯函数，不碰盘）。 */
    fun parseText(text: String, options: Options, fileName: String): List<Record> {
        val out = ArrayList<Record>()
        for (chunk in splitRecords(text, options.delimiter)) {
            var question = ""
            val answer = StringBuilder()
            val opts = ArrayList<String>()
            var sawQ = false
            for (raw in chunk.split('\n')) {
                val line = raw.trim()
                if (line.isEmpty()) continue
                val q = peel("QUESTION:", line) ?: peel("Q:", line)
                val a = peel("ANSWER:", line) ?: peel("A:", line)
                when {
                    q != null -> {
                        if (sawQ && question.isNotBlank()) {
                            // 新出现的 Q: 属于下一条：上一个残留当独立记录
                            out.add(Record(question, answer.toString().trim(), opts.toList(), chunk.trim()))
                            question = ""
                            answer.setLength(0)
                            opts.clear()
                        }
                        question = q
                        sawQ = true
                    }
                    a != null -> answer.append(a).append('\n')
                    line.startsWith("+") || line.startsWith("-") -> {
                        opts.add(line)
                        answer.append(line).append('\n')
                    }
                    question.isBlank() -> question = line
                    else -> answer.append(line).append('\n')
                }
            }
            if (question.isNotBlank()) {
                out.add(
                    Record(
                        question = question.trim(),
                        answer = answer.toString().trim(),
                        options = opts.toList(),
                        fullText = chunk.trim()
                    )
                )
            }
        }
        return out
    }

    fun parseFile(file: File, options: Options): ParseResult {
        if (!file.isFile) return ParseResult(emptyList(), "", emptyList(), "文件不存在：${file.path}")
        val bytes = runCatching { file.readBytes() }.getOrElse {
            return ParseResult(emptyList(), "", emptyList(), "读取失败：${it.message}")
        }
        val (text, encodingUsed, decodeErr) = decode(bytes, options.encoding)
        if (decodeErr != null) {
            return ParseResult(emptyList(), encodingUsed, emptyList(), decodeErr)
        }
        if (options.requireValidUtf8 && !isValidUtf8(bytes)) {
            return ParseResult(emptyList(), encodingUsed, emptyList(),
                "勾了「必须是合法 UTF-8」，但文件不是合法 UTF-8")
        }
        val warnings = ArrayList<String>()
        if (text.isEmpty()) warnings.add("文件是空的")
        val records = parseText(text, options, file.nameWithoutExtension)
        if (records.isEmpty() && text.isNotBlank()) warnings.add("没有解析出任何记录（检查分隔符选项）")
        return ParseResult(records, encodingUsed, warnings)
    }

    // ── 写入集合 ─────────────────────────────────────────────────────────

    data class ApplyResult(
        val ok: Boolean,
        val created: Int,
        val slots: List<Int>,
        val messages: List<String>
    )

    /** 把纯文本转成 `<P>` 段落（与原版 PlainToElementHtml 同形）。 */
    fun toHtmlParagraphs(text: String): String {
        val norm = text.replace("\r\n", "\n").replace('\r', '\n').trim()
        if (norm.isEmpty()) return ""
        val sb = StringBuilder()
        for (para in norm.split(Regex("\n\\s*\n"))) {
            val lines = para.split('\n').filter { it.isNotBlank() }
            if (lines.isEmpty()) continue
            sb.append("<P>")
            sb.append(lines.joinToString("<BR>") { escapeHtml(it.trim()) })
            sb.append("</P>")
        }
        return sb.toString()
    }

    fun escapeHtml(s: String): String = s
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
}

/**
 * 文本导入的写盘器：一次 `transaction` 建所有元素，失败整批回滚。
 *
 * 元素形态（与原版 ImportDocuments 的可观测结果一致）：
 *   · title = 选项决定的标题来源；
 *   · body  = Q/A 记录里答非空 → `<P>Q…</P><P>A…</P>`；否则整段 `<P>` 化；
 *   · type  = makeTopic ? Topic : Item；
 *   · repetitions = 1（原版 smderived.DerivedSetRepetitionsQuiet）。
 */
class TextImportEngine(private val writer: CollectionWriter) {

    data class PreviewItem(val title: String, val bodyPreview: String, val typeName: String)

    data class Preview(
        val planned: Int,
        val encodingUsed: String,
        val items: List<PreviewItem>,
        val warnings: List<String>,
        val error: String? = null
    )

    fun plan(files: List<String>, options: TextImport.Options): Preview {
        val warnings = ArrayList<String>()
        val items = ArrayList<PreviewItem>()
        var encodingUsed = ""
        for (path in files) {
            val f = File(path)
            val res = TextImport.parseFile(f, options)
            if (res.error != null) {
                warnings.add("$path：${res.error}")
                continue
            }
            if (res.encodingUsed.isNotEmpty()) encodingUsed = res.encodingUsed
            warnings.addAll(res.warnings.map { "$path：$it" })
            for (r in res.records) {
                val title = r.title(options.titleSource, f.nameWithoutExtension)
                val body = bodyOf(r)
                items.add(
                    PreviewItem(
                        title = title,
                        bodyPreview = ScriptEngineTextPreview.of(body),
                        typeName = if (options.makeTopic) "Topic" else "Item"
                    )
                )
            }
        }
        return Preview(items.size, encodingUsed, items, warnings)
    }

    fun apply(
        files: List<String>,
        parentSlot: Int,
        options: TextImport.Options
    ): TextImport.ApplyResult {
        if (!writer.loaded) {
            return TextImport.ApplyResult(false, 0, emptyList(), listOf("集合不可写"))
        }
        // 先把所有文件解析完（解析失败不写盘）
        val planned = ArrayList<Pair<String, String>>()   // title to body
        val messages = ArrayList<String>()
        for (path in files) {
            val res = TextImport.parseFile(File(path), options)
            if (res.error != null) {
                messages.add("$path：${res.error}")
                continue
            }
            messages.addAll(res.warnings.map { "$path：$it" })
            for (r in res.records) {
                val title = r.title(options.titleSource, File(path).nameWithoutExtension)
                planned.add(title to bodyOf(r))
            }
        }
        if (planned.isEmpty()) {
            return TextImport.ApplyResult(false, 0, emptyList(), messages + "没有可导入的记录")
        }
        val type = if (options.makeTopic) ElementType.TOPIC else ElementType.ITEM
        return try {
            val slots = writer.transaction {
                val created = ArrayList<Int>()
                for ((title, body) in planned) {
                    val slot = createElement(parentSlot, type, title, body)
                    if (slot <= 0) error("createElement 返回 $slot（标题：$title）")
                    putRepetitions(slot, 1)
                    created.add(slot)
                }
                created
            }
            writeSnapshots(slots, planned.map { it.second }, messages)
            TextImport.ApplyResult(true, slots.size, slots, messages +
                "已创建 ${slots.size} 个元素：${slots.joinToString(",")}")
        } catch (e: Exception) {
            TextImport.ApplyResult(
                false, 0, emptyList(),
                messages + "整批回滚：${e.javaClass.simpleName}: ${e.message}"
            )
        }
    }

    private fun bodyOf(r: TextImport.Record): String {
        val sb = StringBuilder()
        if (r.question.isNotBlank()) sb.append("<P>").append(TextImport.escapeHtml(r.question))
            .append("</P>")
        if (r.answer.isNotBlank()) {
            sb.append(TextImport.toHtmlParagraphs(r.answer))
        }
        if (sb.isEmpty()) sb.append(TextImport.toHtmlParagraphs(r.fullText))
        return sb.toString()
    }

    private fun writeSnapshots(slots: List<Int>, bodies: List<String>, messages: MutableList<String>) {
        val dir = File(writer.root, "elements")
        if (!dir.isDirectory && !dir.mkdirs()) return
        for (i in slots.indices) {
            runCatching { File(dir, "${slots[i]}.HTM").writeText(bodies[i], Charsets.UTF_8) }
                .onFailure { messages.add("elements/${slots[i]}.HTM 写入失败：${it.message}") }
        }
    }
}

private object ScriptEngineTextPreview {
    fun of(html: String): String {
        val t = com.supermemo.engine.ScriptEngine.stripHtml(html)
        return if (t.length <= 110) t else t.take(110) + "…"
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框
// ══════════════════════════════════════════════════════════════════════════

/**
 * 文本导入对话框。按键全部真调引擎：
 *   选择文件 → JFileChooser；预览 → [TextImportEngine.plan]；
 *   导入 → [TextImportEngine.apply]。
 */
@Composable
fun TextImportDialog(
    writer: CollectionWriter?,
    initialParentSlot: Int = 1,
    initialFiles: List<String> = emptyList(),
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var filesText by remember { mutableStateOf(initialFiles.joinToString("\n")) }
    var parentText by remember { mutableStateOf(initialParentSlot.toString()) }
    var encoding by remember { mutableStateOf(TextImport.Encoding.AUTO) }
    var delimiter by remember { mutableStateOf(TextImport.Delimiter.BLANK_LINE) }
    var titleSource by remember { mutableStateOf(TextImport.TitleSource.QUESTION) }
    var makeTopic by remember { mutableStateOf(false) }
    var validUtf8 by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf<TextImportEngine.Preview?>(null) }
    var result by remember { mutableStateOf<TextImport.ApplyResult?>(null) }
    var message by remember { mutableStateOf("") }

    fun files(): List<String> = filesText.replace('\r', '\n').split('\n', ';')
        .map { it.trim() }.filter { it.isNotEmpty() }

    fun options() = TextImport.Options(
        encoding = encoding,
        delimiter = delimiter,
        titleSource = titleSource,
        makeTopic = makeTopic,
        requireValidUtf8 = validUtf8
    )

    fun doPreview() {
        if (files().isEmpty()) { message = "先选至少一个文件"; return }
        val engine = writer?.let { TextImportEngine(it) } ?: run {
            message = "没有打开的集合"; return
        }
        val p = engine.plan(files(), options())
        preview = p
        result = null
        message = p.error ?: "将创建 ${p.planned} 个元素" +
            (if (p.items.isEmpty()) "（解析不出记录，检查编码/分隔符）" else "")
    }

    fun doImport() {
        val parent = parentText.toIntOrNull() ?: run { message = "父元素槽位要是数字"; return }
        val engine = writer?.let { TextImportEngine(it) } ?: run {
            message = "没有打开的集合"; return
        }
        val r = engine.apply(files(), parent, options())
        result = r
        preview = null
        message = if (r.ok) "导入完成：新建 ${r.created} 个元素" else
            r.messages.lastOrNull() ?: "导入失败"
        onStatus(message)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("导入文本 · Import Text", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(
                Modifier.widthIn(min = 760.dp).heightIn(max = 600.dp)
                    .verticalScroll(rememberScrollState())
            ) {
                DialogCaption(
                    "原版 uImportTXTDlg：记录之间空行分隔，支持 Q:/A: 前缀与 +/- MCT 选项，" +
                        "「Decode UTF-8」做严格校验。本对话框额外给了编码/分隔符/标题来源选项。"
                )
                DialogSection("文件")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("选择文件…") {
                        val picked = DialogPickers.files("选择要导入的文本", listOf("txt", "text", "md", "csv"))
                        if (picked.isNotEmpty()) {
                            filesText = (filesText.trimEnd() + "\n" + picked.joinToString("\n")).trim()
                            preview = null
                        }
                    }
                    DialogButton("清空") { filesText = ""; preview = null; result = null }
                    Spacer(Modifier.weight(1f))
                    Text("${files().size} 个文件", fontSize = 10.5.sp, color = colors.textSecondary)
                }
                BasicTextField(
                    value = filesText,
                    onValueChange = { filesText = it; preview = null },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 46.dp, max = 90.dp)
                        .padding(top = 4.dp),
                    textStyle = TextStyle(
                        fontSize = 11.sp, fontFamily = FontFamily.Monospace,
                        color = colors.textPrimary
                    )
                )

                DialogSection("编码")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TextImport.Encoding.values().forEach { e ->
                        DialogChip(e.label, selected = encoding == e) { encoding = e; preview = null }
                    }
                }
                DialogSwitchRow(
                    "必须是合法 UTF-8",
                    "对应原版 DecodeUTFBox：勾上时文件不是合法 UTF-8 就拒绝导入",
                    validUtf8
                ) { validUtf8 = it; preview = null }

                DialogSection("记录分隔符")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TextImport.Delimiter.values().forEach { d ->
                        DialogChip(d.label, selected = delimiter == d) { delimiter = d; preview = null }
                    }
                }

                DialogSection("标题来源")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TextImport.TitleSource.values().forEach { t ->
                        DialogChip(t.label, selected = titleSource == t) { titleSource = t; preview = null }
                    }
                }
                DialogSwitchRow(
                    "建成 Topic", "关闭 = Item（Q/A 卡片）；打开 = Topic（文章）",
                    makeTopic
                ) { makeTopic = it; preview = null }

                DialogSection("父元素")
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("槽位", fontSize = 12.sp, modifier = Modifier.width(36.dp))
                    BasicTextField(
                        value = parentText,
                        onValueChange = { parentText = it.filter { c -> c.isDigit() }.take(5) },
                        singleLine = true,
                        modifier = Modifier.width(80.dp).height(26.dp)
                            .padding(horizontal = 4.dp, vertical = 4.dp),
                        textStyle = TextStyle(
                            fontSize = 12.sp, fontFamily = FontFamily.Monospace,
                            color = colors.textPrimary
                        )
                    )
                    Text("0 = 集合根", fontSize = 10.5.sp, color = colors.textSecondary)
                }

                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    DialogButton("预览") { doPreview() }
                    DialogButton("执行导入", primary = true, enabled = writer?.loaded == true) { doImport() }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 11.sp, color = colors.textSecondary, lineHeight = 15.sp)
                }

                preview?.let { p ->
                    DialogSection("预览（${p.planned} 条）")
                    DialogCard {
                        if (p.encodingUsed.isNotEmpty()) {
                            Text("解析编码：${p.encodingUsed}", fontSize = 10.5.sp,
                                color = colors.textSecondary)
                        }
                        p.warnings.take(8).forEach {
                            Text("· $it", fontSize = 10.sp, color = colors.warning, lineHeight = 14.sp)
                        }
                        p.items.take(12).forEachIndexed { i, it ->
                            Text(
                                "${i + 1}. [${it.typeName}] ${it.title}",
                                fontSize = 11.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis
                            )
                            Text(it.bodyPreview, fontSize = 10.sp, color = colors.textSecondary,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        if (p.items.size > 12) {
                            Text("… 其余 ${p.items.size - 12} 条未显示", fontSize = 10.sp,
                                color = colors.textSecondary)
                        }
                    }
                }

                result?.let { r ->
                    DialogSection("结果")
                    DialogCard(
                        borderColor = if (r.ok) colors.success else colors.danger,
                        background = if (r.ok) colors.successBg else colors.dangerBg
                    ) {
                        Text(
                            if (r.ok) "成功：新建 ${r.created} 个元素"
                            else "失败：整批已回滚",
                            fontSize = 12.sp, fontWeight = FontWeight.SemiBold
                        )
                        if (r.slots.isNotEmpty()) {
                            Text("新槽位：${r.slots.joinToString(", ")}", fontSize = 10.5.sp)
                        }
                        r.messages.take(12).forEach {
                            Text("· $it", fontSize = 10.sp, color = colors.textSecondary,
                                lineHeight = 14.sp)
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

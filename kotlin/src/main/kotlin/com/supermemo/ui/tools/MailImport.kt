package com.supermemo.ui.tools

import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.engine.ScriptEngine
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.ui.theme.AppTheme
import java.io.File
import java.nio.charset.Charset
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  邮件导入（`uImportMailDlg` 19h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版做法（`uImportMailDlg.pas` 的 MailHeaderValue / MailBodyOf / MailParseFile）：
 *   · 扫目录里的 `.eml` / `.txt` / `.msg`，读前 4MB；
 *   · 头部解析支持 **折行续行**（行首空格/Tab 续到上一行）；
 *   · 正文 = 第一个空行之后的内容；若含 `<html` 就转纯文本；
 *   · Subject 为空时用文件名（去扩展名）；
 *   · 导入后元素标题 = Subject，正文 = 规范化头部块（Subject/From/To/Date）+ 邮件正文；
 *   · 导入成功的文件移到 archive 文件夹（inbox 真的会清空）。
 *
 * ── 本工程的诚实边界 ───────────────────────────────────────────────────────
 *   · **`.eml` / `.txt` 支持**：RFC822 头 + MIME（multipart、base64、quoted-printable、
 *     charset、RFC2047 编码字）。
 *   · **`.msg` 不支持**：Outlook 的 `.msg` 是 OLE2 复合文档（magic `D0 CF 11 E0 …`），
 *     不是 RFC822 文本。原版只是把它当文本硬读（结果必然是乱码）。本工程
 *     **明确拒绝**并给出可操作的提示：「请用 Outlook 另存为 .eml」。
 *   · 不连 IMAP/POP3（原版也没有邮件客户端，只有本地文件夹）。
 *   · 不写元素 reference 字段（Author/Date）：头部信息写进正文头部块，
 *     与原版一致（见 uImportMailDlg 头注释）。
 */
object EmlParser {

    /** Outlook .msg 的 OLE2 复合文档签名 */
    private val OLE2_MAGIC = byteArrayOf(
        0xD0.toByte(), 0xCF.toByte(), 0x11, 0xE0.toByte(),
        0xA1.toByte(), 0xB1.toByte(), 0x1A, 0xE1.toByte()
    )

    data class Message(
        val subject: String,
        val from: String,
        val to: String,
        val date: String,
        val body: String,
        val contentType: String,
        val warnings: List<String>
    )

    data class Parsed(val message: Message?, val error: String?)

    fun isOutlookMsg(bytes: ByteArray): Boolean =
        bytes.size >= OLE2_MAGIC.size &&
            OLE2_MAGIC.indices.all { bytes[it] == OLE2_MAGIC[it] }

    fun parseFile(file: File): Parsed {
        if (!file.isFile) return Parsed(null, "文件不存在：${file.path}")
        val bytes = runCatching { file.readBytes() }.getOrElse {
            return Parsed(null, "读取失败：${it.message ?: it.javaClass.simpleName}")
        }
        return parse(bytes, file.nameWithoutExtension)
    }

    fun parse(raw: ByteArray, fallbackSubject: String): Parsed {
        if (isOutlookMsg(raw)) {
            return Parsed(
                null,
                "这是 Outlook .msg（OLE2 复合文档），本工程不解该二进制格式；" +
                    "请在 Outlook 里「另存为 .eml」后再导入"
            )
        }
        if (raw.isEmpty()) return Parsed(null, "空文件")
        val limited = if (raw.size > 4 * 1024 * 1024) raw.copyOf(4 * 1024 * 1024) else raw
        val split = splitHeaderBody(limited)
        val headerText = String(split.first, Charsets.ISO_8859_1)
        val bodyBytes = split.second
        val headers = parseHeaders(headerText)
        val warnings = ArrayList<String>()

        val ctype = headers["content-type"]?.firstOrNull().orEmpty()
        val cte = headers["content-transfer-encoding"]?.firstOrNull().orEmpty()
        val subjectRaw = headers["subject"]?.firstOrNull().orEmpty()
        val subject = decodeHeaderWords(subjectRaw).ifBlank { fallbackSubject }

        val body = extractBody(bodyBytes, ctype, cte, warnings)
        return Parsed(
            Message(
                subject = subject,
                from = decodeHeaderWords(headers["from"]?.firstOrNull().orEmpty()),
                to = decodeHeaderWords(headers["to"]?.firstOrNull().orEmpty()),
                date = decodeHeaderWords(headers["date"]?.firstOrNull().orEmpty()),
                body = body,
                contentType = ctype,
                warnings = warnings
            ),
            null
        )
    }

    // ── 头/体切分 ──────────────────────────────────────────────────────────

    private fun splitHeaderBody(bytes: ByteArray): Pair<ByteArray, ByteArray> {
        // \r\n\r\n
        var i = 0
        while (i + 3 < bytes.size) {
            if (bytes[i] == '\r'.code.toByte() && bytes[i + 1] == '\n'.code.toByte() &&
                bytes[i + 2] == '\r'.code.toByte() && bytes[i + 3] == '\n'.code.toByte()
            ) {
                return bytes.copyOfRange(0, i) to bytes.copyOfRange(i + 4, bytes.size)
            }
            i++
        }
        // \n\n
        i = 0
        while (i + 1 < bytes.size) {
            if (bytes[i] == '\n'.code.toByte() && bytes[i + 1] == '\n'.code.toByte()) {
                return bytes.copyOfRange(0, i) to bytes.copyOfRange(i + 2, bytes.size)
            }
            i++
        }
        // \r\r
        i = 0
        while (i + 1 < bytes.size) {
            if (bytes[i] == '\r'.code.toByte() && bytes[i + 1] == '\r'.code.toByte()) {
                return bytes.copyOfRange(0, i) to bytes.copyOfRange(i + 2, bytes.size)
            }
            i++
        }
        return bytes to ByteArray(0)
    }

    /** 头字段：小写名 → 值列表；支持折行续行（与原版 MailHeaderValue 同语义）。 */
    fun parseHeaders(headerText: String): Map<String, List<String>> {
        val out = LinkedHashMap<String, MutableList<String>>()
        var curName: String? = null
        val curValue = StringBuilder()
        fun flush() {
            val n = curName
            if (n != null) {
                out.getOrPut(n.lowercase(Locale.ROOT)) { mutableListOf() }
                    .add(curValue.toString().trim())
            }
            curName = null
            curValue.setLength(0)
        }
        for (line in headerText.replace("\r\n", "\n").replace('\r', '\n').split('\n')) {
            if (line.isEmpty()) { flush(); continue }
            if (line[0] == ' ' || line[0] == '\t') {
                if (curName != null) curValue.append(' ').append(line.trim())
                continue
            }
            val colon = line.indexOf(':')
            if (colon <= 0) continue
            flush()
            curName = line.substring(0, colon).trim()
            curValue.append(line.substring(colon + 1).trim())
        }
        flush()
        return out
    }

    // ── 正文 ───────────────────────────────────────────────────────────────

    fun extractBody(
        bodyBytes: ByteArray,
        contentType: String,
        transferEncoding: String,
        warnings: MutableList<String>
    ): String {
        if (bodyBytes.isEmpty()) return ""
        val ctypeLower = contentType.lowercase(Locale.ROOT)
        val boundary = paramOf(contentType, "boundary")
        if (ctypeLower.startsWith("multipart/") && boundary != null) {
            val latin1 = String(bodyBytes, Charsets.ISO_8859_1)
            val parts = latin1.split("--$boundary")
            var plain: String? = null
            var html: String? = null
            for (p in parts) {
                val t = p.trimStart('\r', '\n')
                if (t.isEmpty() || t.startsWith("--")) continue
                val sp = splitHeaderBody(t.toByteArray(Charsets.ISO_8859_1))
                val ph = parseHeaders(String(sp.first, Charsets.ISO_8859_1))
                val pct = ph["content-type"]?.firstOrNull().orEmpty().lowercase(Locale.ROOT)
                val cte = ph["content-transfer-encoding"]?.firstOrNull().orEmpty()
                val decoded = decodePart(sp.second, cte, ph["content-type"]?.firstOrNull().orEmpty())
                when {
                    pct.startsWith("multipart/") -> {
                        val nested = extractBody(
                            sp.second, ph["content-type"]?.firstOrNull().orEmpty(),
                            ph["content-transfer-encoding"]?.firstOrNull().orEmpty(), warnings
                        )
                        if (nested.isNotBlank()) plain = plain ?: nested
                    }
                    pct.startsWith("text/plain") -> plain = plain ?: decoded
                    pct.startsWith("text/html") -> html = html ?: stripHtml(decoded)
                    pct.isEmpty() && decoded.isNotBlank() -> plain = plain ?: decoded
                }
            }
            if (plain != null) return plain.trim()
            if (html != null) return html.trim()
            warnings.add("multipart 里没有 text/plain 或 text/html 段")
            return ""
        }
        return decodePart(bodyBytes, transferEncoding, contentType).let {
            if (ctypeLower.startsWith("text/html")) stripHtml(it) else it
        }.trim()
    }

    private fun stripHtml(html: String): String = ScriptEngine.stripHtml(html)

    private fun decodePart(bytes: ByteArray, cte: String, contentType: String): String {
        val decoded = when (cte.trim().lowercase(Locale.ROOT)) {
            "base64" -> runCatching {
                java.util.Base64.getMimeDecoder().decode(
                    String(bytes, Charsets.ISO_8859_1).filter { !it.isWhitespace() }
                )
            }.getOrElse { bytes }
            "quoted-printable" -> decodeQuotedPrintable(bytes)
            else -> bytes
        }
        val charset = paramOf(contentType, "charset")
        return decodeCharset(decoded, charset)
    }

    fun decodeCharset(bytes: ByteArray, charsetName: String?): String {
        val name = charsetName?.trim()?.trim('"', '\'')
        if (!name.isNullOrBlank()) {
            runCatching { Charset.forName(name) }.getOrNull()?.let { cs ->
                runCatching { String(bytes, cs) }.getOrNull()?.let { return it }
            }
        }
        if (TextImport.isValidUtf8(bytes)) return String(bytes, Charsets.UTF_8)
        runCatching { Charset.forName("GB18030") }.getOrNull()?.let { cs ->
            return String(bytes, cs)
        }
        return String(bytes, Charsets.ISO_8859_1)
    }

    /** quoted-printable：`=XX` 十六进制 + 软换行 `=\r\n`。 */
    fun decodeQuotedPrintable(bytes: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream(bytes.size)
        var i = 0
        while (i < bytes.size) {
            val b = bytes[i].toInt() and 0xFF
            if (b == '='.code) {
                // 软换行
                if (i + 1 < bytes.size && (bytes[i + 1] == '\r'.code.toByte() || bytes[i + 1] == '\n'.code.toByte())) {
                    i += if (i + 1 < bytes.size && bytes[i + 1] == '\r'.code.toByte() &&
                        i + 2 < bytes.size && bytes[i + 2] == '\n'.code.toByte()
                    ) 3 else 2
                    continue
                }
                if (i + 2 < bytes.size) {
                    val h = hexVal(bytes[i + 1])
                    val l = hexVal(bytes[i + 2])
                    if (h >= 0 && l >= 0) {
                        out.write((h shl 4) or l)
                        i += 3
                        continue
                    }
                }
            }
            out.write(b)
            i++
        }
        return out.toByteArray()
    }

    private fun hexVal(b: Byte): Int = when (val c = b.toInt().toChar()) {
        in '0'..'9' -> c - '0'
        in 'a'..'f' -> c - 'a' + 10
        in 'A'..'F' -> c - 'A' + 10
        else -> -1
    }

    /** `charset=utf-8` / `boundary="abc"` 之类的参数抽取（大小写不敏感）。 */
    fun paramOf(headerValue: String, name: String): String? {
        if (headerValue.isEmpty()) return null
        val re = Regex("(?i)(?:^|;)\\s*" + Regex.escape(name) + "\\s*=\\s*(\"[^\"]*\"|[^;\\s]+)")
        val m = re.find(headerValue) ?: return null
        return m.groupValues[1].trim().trim('"')
    }

    // ── RFC 2047 编码字 ────────────────────────────────────────────────────

    private val encodedWord = Regex("=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=")

    fun decodeHeaderWords(value: String): String {
        if (!value.contains("=?")) return repairRawUtf8(value.trim())
        val sb = StringBuilder()
        var last = 0
        var prevWasWord = false
        for (m in encodedWord.findAll(value)) {
            val gap = value.substring(last, m.range.first)
            if (!(prevWasWord && gap.isBlank())) sb.append(gap)
            val charset = m.groupValues[1].substringBefore('*')
            val enc = m.groupValues[2].lowercase(Locale.ROOT)
            val payload = m.groupValues[3]
            val bytes = when (enc) {
                "b" -> runCatching { java.util.Base64.getMimeDecoder().decode(payload) }
                    .getOrDefault(ByteArray(0))
                else -> decodeQuotedPrintable(
                    payload.replace('_', ' ').toByteArray(Charsets.ISO_8859_1)
                )
            }
            sb.append(decodeCharset(bytes, charset))
            last = m.range.last + 1
            prevWasWord = true
        }
        sb.append(value.substring(last))
        return repairRawUtf8(sb.toString().trim())
    }

    /**
     * 修复「头部直接放了 UTF-8 字节、却没有 RFC2047 编码」的常见脏数据：
     * 解析器按 ISO-8859-1 读头部（1:1 字节），这里把 latin1 字符串还原成字节，
     * 若是合法 UTF-8 就用 UTF-8 重新解。合法 RFC2047 解出来的 CJK 字符
     * （码点 > 0xFF）原样返回，不会被这条启发式影响。
     */
    private fun repairRawUtf8(s: String): String {
        if (s.all { it.code < 0x80 }) return s
        if (s.any { it.code > 0xFF }) return s
        val bytes = s.toByteArray(Charsets.ISO_8859_1)
        if (TextImport.isValidUtf8(bytes)) return String(bytes, Charsets.UTF_8)
        runCatching { Charset.forName("GB18030") }.getOrNull()?.let { cs ->
            val t = runCatching {
                cs.newDecoder()
                    .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
                    .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
                    .decode(java.nio.ByteBuffer.wrap(bytes)).toString()
            }.getOrNull()
            if (t != null && t != s) return t
        }
        return s
    }
}

/**
 * 邮件 → 元素的转换 + 写盘。
 *
 * 正文形态（与原版一致）：
 * ```
 * <P><B>Subject:</B> …<BR><B>From:</B> …<BR><B>To:</B> …<BR><B>Date:</B> …</P>
 * <P>正文第一段</P><P>正文第二段</P>
 * ```
 */
object MailImport {

    data class Item(
        val file: File,
        val subject: String,
        val from: String,
        val to: String,
        val date: String,
        val body: String,
        val error: String? = null
    )

    fun scanFolder(dir: File): List<Item> {
        if (!dir.isDirectory) return emptyList()
        val out = ArrayList<Item>()
        dir.listFiles()?.sortedBy { it.name }?.forEach { f ->
            if (!f.isFile) return@forEach
            when (f.extension.lowercase(Locale.ROOT)) {
                "eml", "txt" -> {
                    val parsed = EmlParser.parseFile(f)
                    val m = parsed.message
                    if (m == null) {
                        out.add(Item(f, f.nameWithoutExtension, "", "", "", "", parsed.error))
                    } else {
                        out.add(Item(f, m.subject, m.from, m.to, m.date, m.body))
                    }
                }
                "msg" -> {
                    val bytes = runCatching { f.readBytes() }.getOrNull()
                    val err = if (bytes != null && EmlParser.isOutlookMsg(bytes)) {
                        "Outlook .msg（OLE2）不支持，请另存为 .eml"
                    } else {
                        "扩展名是 .msg，但内容不是可识别的邮件的文本格式"
                    }
                    out.add(Item(f, f.nameWithoutExtension, "", "", "", "", err))
                }
            }
        }
        return out
    }

    /** 元素标题 + 正文 HTML */
    fun elementContent(item: Item): Pair<String, String> {
        val sb = StringBuilder()
        sb.append("<P>")
        val header = StringBuilder()
        header.append("<B>Subject:</B> ").append(TextImport.escapeHtml(item.subject))
        if (item.from.isNotBlank()) header.append("<BR><B>From:</B> ").append(TextImport.escapeHtml(item.from))
        if (item.to.isNotBlank()) header.append("<BR><B>To:</B> ").append(TextImport.escapeHtml(item.to))
        if (item.date.isNotBlank()) header.append("<BR><B>Date:</B> ").append(TextImport.escapeHtml(item.date))
        sb.append(header)
        sb.append("</P>")
        sb.append(TextImport.toHtmlParagraphs(item.body))
        return item.subject to sb.toString()
    }

    data class ApplyResult(
        val ok: Boolean,
        val slot: Int,
        val title: String,
        val messages: List<String>
    )

    /**
     * 导入一封邮件（一个事务建元素；成功后把文件移进 [archiveDir]）。
     *
     * @param archiveDir null = 不移文件（测试用）
     */
    fun importOne(
        writer: CollectionWriter,
        item: Item,
        parentSlot: Int,
        archiveDir: File? = null
    ): ApplyResult {
        val messages = ArrayList<String>()
        if (item.error != null) {
            return ApplyResult(false, 0, item.subject, listOf(item.error))
        }
        if (!writer.loaded) return ApplyResult(false, 0, item.subject, listOf("集合不可写"))
        val (title, body) = elementContent(item)
        val slot = try {
            writer.transaction {
                val s = createElement(parentSlot, ElementType.ITEM, title, body)
                if (s <= 0) error("createElement 返回 $s")
                putRepetitions(s, 1)
                s
            }
        } catch (e: Exception) {
            return ApplyResult(
                false, 0, title,
                listOf("导入回滚：${e.javaClass.simpleName}: ${e.message}")
            )
        }
        messages.add("已创建元素 #$slot，标题「$title」")
        val dir = File(writer.root, "elements")
        if (dir.isDirectory || dir.mkdirs()) {
            runCatching { File(dir, "$slot.HTM").writeText(body, Charsets.UTF_8) }
                .onFailure { messages.add("elements/$slot.HTM 写入失败：${it.message}") }
        }
        if (archiveDir != null) {
            val moveErr = moveToArchive(item.file, archiveDir)
            if (moveErr != null) messages.add("归档失败：$moveErr") else
                messages.add("已归档到 $archiveDir")
        }
        return ApplyResult(true, slot, title, messages)
    }

    /**
     * 把已导入的邮件移进 archive 目录；目标同名时加时间戳（不覆盖）。
     * @return null = 成功
     */
    fun moveToArchive(file: File, archiveDir: File): String? {
        return runCatching {
        if (!archiveDir.isDirectory && !archiveDir.mkdirs()) {
            return "无法创建归档目录 ${archiveDir.path}"
        }
        var dest = File(archiveDir, file.name)
        if (dest.exists()) {
            val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.ROOT).format(Date())
            dest = File(archiveDir, "${file.nameWithoutExtension}_$stamp.${file.extension}")
        }
        if (!file.renameTo(dest)) {
            file.copyTo(dest, overwrite = false)
            if (!file.delete()) return "复制成功但删除原文件失败：${file.path}"
        }
            null
        }.getOrElse { it.message ?: it.javaClass.simpleName }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框
// ══════════════════════════════════════════════════════════════════════════

@Composable
fun MailImportDialog(
    writer: CollectionWriter?,
    initialFolder: String? = null,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var folder by remember { mutableStateOf(initialFolder ?: "") }
    var archive by remember { mutableStateOf("") }
    var items by remember {
        mutableStateOf(
            (initialFolder ?: "").takeIf { it.isNotBlank() }
                ?.let { MailImport.scanFolder(File(it)) } ?: emptyList()
        )
    }
    var parentText by remember { mutableStateOf("1") }
    var selectedIndex by remember { mutableStateOf(
        if (items.isEmpty()) -1 else items.indexOfFirst { it.error == null }.let { if (it < 0) 0 else it }
    ) }
    var message by remember { mutableStateOf("") }
    var lastSlot by remember { mutableStateOf(0) }

    fun rescan() {
        val dir = File(folder)
        items = if (dir.isDirectory) MailImport.scanFolder(dir) else emptyList()
        selectedIndex = items.indexOfFirst { it.error == null && it.subject.isNotBlank() }
            .let { if (it < 0 && items.isNotEmpty()) 0 else it }
        message = if (folder.isBlank()) "先选一个邮件文件夹（.eml / .txt）"
        else "扫描到 ${items.size} 个文件（.eml/.txt 可导入；.msg 不支持）"
    }

    fun importAt(index: Int) {
        if (index !in items.indices) return
        val item = items[index]
        val parent = parentText.toIntOrNull() ?: 1
        val w = writer ?: run { message = "没有打开的集合"; return }
        val ar = archive.takeIf { it.isNotBlank() }?.let { File(it) }
        val r = MailImport.importOne(w, item, parent, ar)
        lastSlot = r.slot
        message = r.messages.joinToString("；")
        onStatus(message)
        if (r.ok && folder.isNotBlank()) {
            // 已归档的文件从列表里去掉（重新扫盘，读真实状态）
            items = MailImport.scanFolder(File(folder))
            selectedIndex = items.indexOfFirst { it.error == null }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("导入邮件 · Import Mail", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(
                Modifier.widthIn(min = 820.dp).heightIn(max = 600.dp)
                    .verticalScroll(rememberScrollState())
            ) {
                DialogCaption(
                    "原版 uImportMailDlg 扫本地文件夹里的 .eml/.txt/.msg，解析 RFC822 头 + 正文，" +
                        "导入后把文件移到 archive。本工程解 .eml/.txt（含 multipart/base64/QP/RFC2047）；" +
                        "Outlook .msg 是 OLE2 二进制，明确不支持（请另存为 .eml）。"
                )
                DialogSection("文件夹")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    DialogButton("收件箱…") {
                        DialogPickers.directory("选择邮件文件夹（.eml）")?.let {
                            folder = it; rescan()
                        }
                    }
                    DialogButton("归档目录…") {
                        DialogPickers.directory("选择导入后归档的目录")?.let { archive = it }
                    }
                    DialogButton("重新扫描") { rescan() }
                    Spacer(Modifier.weight(1f))
                    Text("${items.size} 封", fontSize = 10.5.sp, color = colors.textSecondary)
                }
                if (folder.isNotBlank()) {
                    Text(folder, fontSize = 10.sp, fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                        color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                if (archive.isNotBlank()) {
                    Text("archive → $archive", fontSize = 10.sp, color = colors.textSecondary,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }

                DialogSection("邮件（点一行预览）")
                if (items.isEmpty()) {
                    Text("（没有扫描到邮件）", fontSize = 11.sp, color = colors.textSecondary)
                } else {
                    DialogCard {
                        items.take(80).forEachIndexed { idx, it ->
                            Row(
                                Modifier.fillMaxWidth()
                                    .clickable { selectedIndex = idx }
                                    .height(20.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    if (it.error != null) "✗" else if (idx == selectedIndex) "●" else "·",
                                    fontSize = 11.sp,
                                    color = if (it.error != null) colors.danger else
                                        if (idx == selectedIndex) colors.primary else colors.textDisabled,
                                    modifier = Modifier.width(16.dp)
                                )
                                Text(
                                    it.subject.ifBlank { it.file.name },
                                    fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    if (it.error != null) "不支持" else it.from.take(28),
                                    fontSize = 9.5.sp, color = colors.textSecondary,
                                    maxLines = 1, modifier = Modifier.width(180.dp)
                                )
                            }
                        }
                        if (items.size > 80) {
                            Text("… 其余 ${items.size - 80} 封未显示", fontSize = 10.sp,
                                color = colors.textSecondary)
                        }
                    }
                }

                selectedIndex.takeIf { it in items.indices }?.let { idx ->
                    val it = items[idx]
                    DialogSection("预览：${it.subject}")
                    DialogCard {
                        if (it.error != null) {
                            Text(it.error, fontSize = 11.sp, color = colors.danger)
                        } else {
                            Text("From: ${it.from}", fontSize = 10.5.sp, maxLines = 2,
                                overflow = TextOverflow.Ellipsis)
                            Text("To: ${it.to}", fontSize = 10.5.sp, maxLines = 2,
                                overflow = TextOverflow.Ellipsis)
                            Text("Date: ${it.date}", fontSize = 10.5.sp, color = colors.textSecondary)
                            Spacer(Modifier.height(4.dp))
                            Text(
                                MailImport.elementContent(it).second.let {
                                    com.supermemo.engine.ScriptEngine.stripHtml(it)
                                },
                                fontSize = 11.sp, lineHeight = 15.sp, maxLines = 12,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }

                DialogSection("导入")
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("父元素槽位", fontSize = 12.sp)
                    Spacer(Modifier.width(6.dp))
                    BasicTextInput(parentText) {
                        parentText = it.filter { c -> c.isDigit() }.take(5)
                    }
                    Spacer(Modifier.width(10.dp))
                    DialogButton("导入选中", primary = true,
                        enabled = writer?.loaded == true && selectedIndex in items.indices &&
                            items.getOrNull(selectedIndex)?.error == null
                    ) { importAt(selectedIndex) }
                    DialogButton("导入全部", enabled = writer?.loaded == true && items.isNotEmpty()) {
                        var ok = 0
                        var fail = 0
                        items.forEachIndexed { i, it ->
                            if (it.error != null) { fail++; return@forEachIndexed }
                            val r = MailImport.importOne(
                                writer!!, it, parentText.toIntOrNull() ?: 1,
                                archive.takeIf { a -> a.isNotBlank() }?.let { a -> File(a) }
                            )
                            if (r.ok) ok++ else fail++
                        }
                        lastSlot = 0
                        message = "批量导入：成功 $ok，失败 $fail"
                        onStatus(message)
                        if (folder.isNotBlank()) items = MailImport.scanFolder(File(folder))
                    }
                    Spacer(Modifier.width(8.dp))
                    if (lastSlot > 0) {
                        Text("最近新建元素 #$lastSlot", fontSize = 10.5.sp, color = colors.primary)
                    }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary, lineHeight = 15.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 一个小号单行输入框（避免每个对话框都写一遍 BasicTextField 参数）。 */
@Composable
internal fun BasicTextInput(
    value: String,
    modifier: Modifier = Modifier,
    onChange: (String) -> Unit
) {
    val colors = AppTheme.colors
    androidx.compose.foundation.text.BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        modifier = modifier.width(70.dp).height(24.dp)
            .padding(horizontal = 4.dp, vertical = 3.dp),
        textStyle = androidx.compose.ui.text.TextStyle(
            fontSize = 12.sp,
            fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
            color = colors.textPrimary
        )
    )
}

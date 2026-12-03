package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.ExportReport
import com.supermemo.core.ExportRequest
import com.supermemo.core.ImportExport
import com.supermemo.core.ImportKind
import com.supermemo.core.ImportReport
import com.supermemo.core.ImportRequest
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Import —— 批量导入（H 模块）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 转译来源：
 *   · `smbatchimp.pas` ……… 批量文档 → 元素（ReadDocumentSource / DocumentTitleOf /
 *                          HtmlToPlain / PlainToElementHtml / CreateElement /
 *                          ImportDocuments 的两阶段落盘）
 *   · `smimport.pas`  ……… Q:/A: 文本 → Item
 *   · `uImportTXTDlg.pas` … 记录之间用空行分隔；支持 Q:/A: 前缀；
 *                          没有前缀时「首行 = 问题，其余 = 答案」
 *   · `uSMMain.pas` (MIFoldersClick) … 文件夹导入 = 逐个 *.txt 走 ImportQAInto
 *
 * ── 与原版的差异（如实记录，不假装）───────────────────────────────────────
 *   1. 原版 `ImportDocuments` 把正文**原始纯文本**写进 Text 池，`elements/<slot>.HTM`
 *      才是 `<P>` 化后的显示缓存。本版引擎的 `body` 字段就是 HTML（契约
 *      `CollectionWriter.body()` 返回含标签的正文），所以纯文本导入时正文本身
 *      就转成 `<P>` 段落。行为等价，字节不同（已记录在报告里）。
 *   2. 原版一次提交 7 个文件 + N 个 .HTM。本版 `elements/<slot>.HTM` 走
 *      `TxScope2.putElementHtml`（Contract2 由 A 实现）；当前 A 的 TxScopeImpl
 *      还没实现 TxScope2，所以退化为**事务提交成功后**补写缓存文件。
 *      元素数据本身仍在同一个 `CollectionWriter.transaction` 里，任何一步失败整批回滚。
 *   3. `ImportRequest.applyTemplate` 需要模板注册表写接口（原版 smelwindtmpl），
 *      当前 TxScope 没有；非空时只在 messages 里说明「未应用」，不假装成功。
 *   4. QAFOLDER 的两种真实格式都支持：
 *        a) 文件夹里每个 `*.txt` 是 Q:/A: 文本（= 原版 File ▸ Import ▸ Files and folders）
 *        b) `问题.txt` + 同名 `问题.ans` / `问题.html` 成对（任务书给出的目录结构；
 *           原版没有这个入口，作为兼容扩展实现）
 *      两种都建成 **Item**；问题写标题、答案写正文（原版 Item 是两个文本组件，
 *      但 `TxScope.createElement` 只建一个 HTML 组件，见报告「已知偏差」）。
 */
class Importer(private val writer: CollectionWriter) : ImportExport {

    /** 预览最多列几条（完整数量在 [ImportPreview.planned] 里） */
    private val previewLimit = 10

    /** 上报的 skipped 明细最多几条，其余折叠 */
    private val messageLimit = 40

    // ══════════════════════════════════════════════════════════════════════
    //  ImportExport
    // ══════════════════════════════════════════════════════════════════════

    override fun importItems(req: ImportRequest): ImportReport = execute(req)

    /** Exporter 也实现了同一套导出逻辑；这里直接委托，保证两个入口行为一致。 */
    override fun exportItems(req: ExportRequest): ExportReport = Exporter(writer).exportItems(req)

    // ══════════════════════════════════════════════════════════════════════
    //  预览（UI 必须先预览、用户确认后才写盘）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 只读预演：读源文件、算标题/正文，**不碰集合**。
     * 返回「将创建 N 个元素」+ 前几条标题，供对话框确认。
     */
    fun preview(req: ImportRequest): ImportPreview {
        val plan = plan(req)
        val items = plan.items.take(previewLimit).map { p ->
            ImportPreviewItem(
                title = p.title,
                type = p.type,
                source = p.source,
                bodyPreview = ImportText.previewOf(p.body)
            )
        }
        return ImportPreview(
            planned = plan.items.size,
            items = items,
            skipped = plan.skipped.size,
            messages = plan.messages
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  执行
    // ══════════════════════════════════════════════════════════════════════

    private fun execute(req: ImportRequest): ImportReport {
        if (!writer.loaded) {
            return ImportReport(false, 0, 0, 0, emptyList(),
                listOf("collection is not loaded: ${writer.root}"))
        }

        val plan = plan(req)
        val messages = plan.messages.toMutableList()
        for (s in plan.skipped.take(messageLimit)) messages += "skipped: $s"
        if (plan.skipped.size > messageLimit) {
            messages += "… +${plan.skipped.size - messageLimit} more skipped source(s)"
        }

        if (plan.items.isEmpty()) {
            messages += "nothing to import (no usable source)"
            return ImportReport(false, 0, plan.skipped.size, 0, emptyList(), messages)
        }

        val parent = resolveParent(req.parentSlot)
        if (parent <= 0) {
            messages += "invalid parent slot ${req.parentSlot} " +
                "(slot must be a live element, or 0 = collection root)"
            return ImportReport(false, 0, plan.skipped.size, plan.items.size, emptyList(), messages)
        }

        // elements/<slot>.HTM 是正文显示缓存。A 模块的 createElement 只写正文，不写 HTM；
        // putBody / putElementHtml 会写，但都会先套一次 BodyToElementHtml（换行 → </P><P>）。
        // 本模块的正文已经就是 HTML（纯文本导入时已转成 <P> 段落），再套一次会把段落
        // 标签弄坏（`<P>a</P>\r\n<P>b</P>` → `<P>a</P></P>…`）。所以缓存文件在事务
        // 提交后按 body 原样写；元素数据本身仍是一次两阶段提交。
        val slots: List<Int> = try {
            writer.transaction {
                val created = ArrayList<Int>(plan.items.size)
                for (p in plan.items) {
                    val slot = createElement(parent, p.type, p.title, p.body)
                    if (slot <= 0) {
                        error("createElement returned slot $slot for \"${p.title}\"")
                    }
                    // 原版 smbatchimp 用 smderived.DerivedSetRepetitionsQuiet 给新元素写 1
                    putRepetitions(slot, 1)
                    created += slot
                }
                created
            }
        } catch (e: Exception) {
            messages += "batch rolled back: ${e.javaClass.simpleName}: ${e.message}"
            return ImportReport(false, 0, plan.skipped.size, plan.items.size, emptyList(), messages)
        }

        writeHtmlSnapshots(plan.items, slots, messages)

        messages += "created ${slots.size} element(s) under slot $parent: ${slots.joinToString(",")}"
        return ImportReport(true, slots.size, plan.skipped.size, 0, slots, messages)
    }

    /**
     * 写 `elements/<slot>.HTM`（原版的正文显示缓存），内容 = 元素的 body 原样。
     *
     * 为什么不走 `TxScope2.putElementHtml`：它把参数当**纯文本正文**，
     * 会把换行再换一遍 `</P>\r\n<P>`；本模块的 body 已经是 HTML，二次套会把段落标签
     * 弄坏（`<P>a</P>\r\n<P>b</P>` → `<P>a</P></P>…`）。缓存文件不是集合数据源，
     * 写失败只记 message，不推翻已提交的元素。
     */
    private fun writeHtmlSnapshots(
        items: List<PlannedImport>,
        slots: List<Int>,
        messages: MutableList<String>
    ) {
        val dir = File(writer.root, "elements")
        if (!dir.isDirectory && !dir.mkdirs()) {
            messages += "elements/ not writable: ${dir.path}; .HTM snapshots skipped"
            return
        }
        var ok = 0
        for (i in slots.indices) {
            try {
                File(dir, "${slots[i]}.HTM").writeText(items[i].body, Charsets.UTF_8)
                ok++
            } catch (e: Exception) {
                messages += "elements/${slots[i]}.HTM write failed: ${e.message}"
            }
        }
        if (ok > 0) {
            messages += "wrote $ok elements/<slot>.HTM snapshot(s) (post-commit cache write)"
        }
    }

    private fun resolveParent(requested: Int): Int {
        if (requested > 0) return if (writer.element(requested) != null) requested else 0
        // parentSlot = 0 -> 根元素（= 第一个活元素；EXTEST 是 slot 1）
        return writer.allSlots().firstOrNull() ?: 0
    }

    // ══════════════════════════════════════════════════════════════════════
    //  计划（只读）
    // ══════════════════════════════════════════════════════════════════════

    private data class Plan(
        val items: List<PlannedImport>,
        val skipped: List<String>,
        val messages: List<String>
    )

    private fun plan(req: ImportRequest): Plan {
        val items = ArrayList<PlannedImport>()
        val skipped = ArrayList<String>()
        val messages = ArrayList<String>()

        when (req.kind) {
            ImportKind.QAFOLDER -> planQaFolder(req, items, skipped, messages)
            ImportKind.TEXT, ImportKind.HTML, ImportKind.MARKDOWN ->
                planDocuments(req, items, skipped, messages)
        }

        if (req.applyTemplate.isNotBlank()) {
            messages += "applyTemplate=\"${req.applyTemplate}\" was not applied: " +
                "the template registry writer (smelwindtmpl) is not part of TxScope yet"
        }
        if (!req.makeTopic && req.kind != ImportKind.QAFOLDER) {
            messages += "makeTopic=false -> each source becomes an Item " +
                "(title = first line, body = content)"
        }
        return Plan(items, skipped, messages)
    }

    private fun planDocuments(
        req: ImportRequest,
        items: MutableList<PlannedImport>,
        skipped: MutableList<String>,
        messages: MutableList<String>
    ) {
        val type = if (req.makeTopic) ElementType.TOPIC else ElementType.ITEM
        val files = expandSources(req.kind, req.sources, skipped)
        if (files.isEmpty()) {
            if (skipped.isEmpty()) skipped += "no source files for ${req.kind}"
            return
        }

        for (file in files) {
            val bytes = try {
                file.readBytes()
            } catch (e: Exception) {
                skipped += "cannot read ${file.path}: ${e.message}"
                continue
            }
            val text = ImportText.decode(bytes)
            if (text.isBlank()) {
                skipped += "empty file ${file.path}"
                continue
            }
            val fallbackTitle = ImportText.fileStem(file)
            when (req.kind) {
                ImportKind.HTML -> {
                    val title = ImportText.titleOfHtml(text, fallbackTitle)
                    items += PlannedImport(
                        title = title,
                        body = text.trim(),
                        type = type,
                        source = file.path
                    )
                }

                ImportKind.MARKDOWN -> {
                    val title = ImportText.titleOfMarkdown(text, fallbackTitle)
                    items += PlannedImport(
                        title = title,
                        body = ImportText.markdownToHtml(text),
                        type = type,
                        source = file.path
                    )
                }

                else -> {
                    val blocks = if (req.splitByParagraph) {
                        ImportText.splitParagraphs(text)
                    } else {
                        listOf(text)
                    }
                    if (blocks.isEmpty()) {
                        skipped += "no paragraph in ${file.path}"
                        continue
                    }
                    for (block in blocks) {
                        val body = ImportText.plainToHtml(block)
                        if (body.isBlank()) continue
                        items += PlannedImport(
                            title = ImportText.titleOfPlain(block, fallbackTitle),
                            body = body,
                            type = type,
                            source = file.path
                        )
                    }
                }
            }
        }
        if (items.isNotEmpty()) {
            messages += "planned ${items.size} element(s) from ${files.size} file(s)"
        }
    }

    /**
     * Q/A 文件夹导入。两种格式：
     *   a) `*.txt` 里的 `Q:` / `A:` 记录（原版 smimport.ReadQAFile + uSMMain.MIFoldersClick）
     *   b) `<问题>.txt` + 同名 `<问题>.ans` / `<问题>.html`（任务书格式，兼容扩展）
     */
    private fun planQaFolder(
        req: ImportRequest,
        items: MutableList<PlannedImport>,
        skipped: MutableList<String>,
        messages: MutableList<String>
    ) {
        for (raw in req.sources) {
            val src = raw.trim()
            if (src.isEmpty()) continue
            val f = File(src)
            if (!f.exists()) {
                skipped += "source not found: $src"
                continue
            }
            if (f.isFile) {
                planQaTextFile(f, items, skipped)
                continue
            }
            val files = (f.listFiles() ?: emptyArray())
                .filter { it.isFile }
                .sortedBy { it.name.lowercase() }
            if (files.isEmpty()) {
                skipped += "no file in folder $src"
                continue
            }

            val handled = HashSet<File>()
            val txts = files.filter { ImportText.extOf(it) in setOf("txt", "text") }

            // b) 先配对 <问题>.txt + <问题>.ans/.html
            for (q in txts) {
                val stem = q.nameWithoutExtension.lowercase()
                if (stem.isEmpty()) continue
                val answer = files.firstOrNull { a ->
                    a.nameWithoutExtension.lowercase() == stem &&
                        ImportText.extOf(a) in setOf("ans", "html", "htm")
                } ?: continue
                val qBytes = try {
                    q.readBytes()
                } catch (e: Exception) {
                    skipped += "cannot read ${q.path}: ${e.message}"
                    handled += q
                    handled += answer
                    continue
                }
                val aBytes = try {
                    answer.readBytes()
                } catch (e: Exception) {
                    skipped += "cannot read ${answer.path}: ${e.message}"
                    handled += q
                    handled += answer
                    continue
                }
                handled += q
                handled += answer
                val question = ImportText.singleLine(ImportText.decode(qBytes))
                if (question.isBlank()) {
                    skipped += "empty question: ${q.path}"
                    continue
                }
                val answerText = ImportText.decode(aBytes)
                val answerBody = if (ImportText.extOf(answer) in setOf("html", "htm")) {
                    answerText.trim()
                } else {
                    ImportText.plainToHtml(answerText)
                }
                items += PlannedImport(
                    title = ImportText.capTitle(question),
                    body = answerBody,
                    type = ElementType.ITEM,
                    source = q.path
                )
            }

            // a) 其余 *.txt 走 Q:/A: 文本解析
            for (q in txts) {
                if (q in handled) continue
                planQaTextFile(q, items, skipped)
            }

            // 只有 .ans/.html 没有同名 .txt 的：明确记一笔
            for (a in files) {
                if (ImportText.extOf(a) !in setOf("ans", "html", "htm")) continue
                if (a in handled) continue
                val stem = a.nameWithoutExtension.lowercase()
                val hasQ = txts.any { it.nameWithoutExtension.lowercase() == stem }
                if (!hasQ) skipped += "answer without a question .txt: ${a.path}"
            }
        }
        if (items.isNotEmpty()) {
            messages += "planned ${items.size} Item(s) from Q/A source(s)"
        }
    }

    private fun planQaTextFile(
        file: File,
        items: MutableList<PlannedImport>,
        skipped: MutableList<String>
    ) {
        val text = try {
            ImportText.decode(file.readBytes())
        } catch (e: Exception) {
            skipped += "cannot read ${file.path}: ${e.message}"
            return
        }
        val pairs = ImportText.parseQaStrict(text)
        if (pairs.isEmpty()) {
            skipped += "no Q:/A: pair in ${file.path}"
            return
        }
        for (pair in pairs) {
            val question = ImportText.capTitle(pair.question)
            if (question.isBlank()) {
                skipped += "empty question in ${file.path}"
                continue
            }
            items += PlannedImport(
                title = question,
                body = ImportText.plainToHtml(pair.answer),
                type = ElementType.ITEM,
                source = file.path
            )
        }
    }

    // ── 源文件展开 ──

    private fun expandSources(
        kind: ImportKind,
        sources: List<String>,
        skipped: MutableList<String>
    ): List<File> {
        val exts = extensionsFor(kind)
        if (exts.isEmpty()) return emptyList()
        val out = ArrayList<File>()
        for (raw in sources) {
            val s = raw.trim()
            if (s.isEmpty()) continue
            val f = File(s)
            if (!f.exists()) {
                skipped += "source not found: $s"
                continue
            }
            if (f.isDirectory) {
                val found = f.walkTopDown()
                    .filter { it.isFile && ImportText.extOf(it) in exts }
                    .sortedBy { it.path }
                    .toList()
                if (found.isEmpty()) skipped += "no ${kindName(kind)} file under $s"
                out += found
            } else {
                if (ImportText.extOf(f) in exts) {
                    out += f
                } else {
                    skipped += "extension .${f.extension} is not a ${kindName(kind)} source: $s"
                }
            }
        }
        return out.distinctBy { it.absolutePath }
    }

    private fun extensionsFor(kind: ImportKind): Set<String> = when (kind) {
        ImportKind.TEXT -> setOf("txt", "text")
        ImportKind.HTML -> setOf("html", "htm", "xhtml", "shtml")
        ImportKind.MARKDOWN -> setOf("md", "markdown", "mdown", "txt")
        ImportKind.QAFOLDER -> emptySet()
    }

    private fun kindName(kind: ImportKind): String = when (kind) {
        ImportKind.TEXT -> "text"
        ImportKind.HTML -> "HTML"
        ImportKind.MARKDOWN -> "Markdown"
        ImportKind.QAFOLDER -> "Q/A folder"
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  数据类（UI / 测试可见）
// ══════════════════════════════════════════════════════════════════════════

/** 一条 Q/A 对 */
data class QaPair(val question: String, val answer: String)

/** 计划里的一条待建元素（只存在于内存，写盘前） */
data class PlannedImport(
    val title: String,
    val body: String,
    val type: Int,
    val source: String
)

/** 预览里的一条（标题 = 将要写入的标题） */
data class ImportPreviewItem(
    val title: String,
    val type: Int,
    val source: String,
    val bodyPreview: String
) {
    val typeName: String
        get() = when (type) {
            ElementType.TOPIC -> "Topic"
            ElementType.ITEM -> "Item"
            ElementType.TASK -> "Task"
            ElementType.CONCEPT -> "Concept"
            else -> "Type$type"
        }
}

/** 导入预演结果：数量 + 前几条 + 跳过明细 */
data class ImportPreview(
    val planned: Int,
    val items: List<ImportPreviewItem>,
    val skipped: Int,
    val messages: List<String>
) {
    val ok: Boolean get() = planned > 0
}

// ══════════════════════════════════════════════════════════════════════════
//  纯函数：编码识别 / 标题 / HTML 转换 / Markdown / Q:/A: 解析
// ══════════════════════════════════════════════════════════════════════════

/**
 * 源文本处理。全部是纯函数（除了 [decode] 的编码对象），测试可直接调用。
 *
 * 编码规则（对应原版 uImportTXTDlg 的「Decode UTF-8」+ 任务书的 UTF-8/GBK 自动识别）：
 *   1. 有 BOM（UTF-8 / UTF-16LE / UTF-16BE）→ 按 BOM
 *   2. 严格 UTF-8 解码成功 → UTF-8
 *   3. 严格 GB18030（CP936 超集）解码成功 → GBK
 *   4. 都不行 → UTF-8 带替换符（不让一个坏字节把整批导入搞死）
 */
object ImportText {

    /** 标题上限（原版 DocumentTitleOf 截 200 个字符） */
    const val TITLE_MAX = 200

    private val GB18030: Charset? = runCatching { Charset.forName("GB18030") }.getOrNull()

    private val BLOCK_TAGS = setOf(
        "p", "br", "div", "tr", "li", "td", "th", "h1", "h2", "h3", "h4", "h5", "h6",
        "blockquote", "pre", "ul", "ol", "table", "hr", "section", "article", "header", "footer"
    )

    // ── 编码 ──

    fun decode(bytes: ByteArray): String {
        if (bytes.isEmpty()) return ""
        if (bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()
        ) {
            return String(bytes, 3, bytes.size - 3, Charsets.UTF_8)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        }
        strictDecode(bytes, Charsets.UTF_8)?.let { return it }
        if (GB18030 != null) strictDecode(bytes, GB18030)?.let { return it }
        return String(bytes, Charsets.UTF_8)
    }

    private fun strictDecode(bytes: ByteArray, cs: Charset): String? = runCatching {
        val decoder = cs.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        decoder.decode(ByteBuffer.wrap(bytes)).toString()
    }.getOrNull()

    fun extOf(f: File): String = f.extension.lowercase()

    /**
     * 内容嗅探（`smbatchimp.LooksLikeHtml`）：跳过 BOM/空白后第一个非空字符是 `<`，
     * 并且紧跟着字母、`/`、`!`、`?`（`< 3` 这种数学符号不算 HTML）。
     */
    fun looksLikeHtml(raw: String): Boolean {
        if (raw.isEmpty()) return false
        var i = 0
        if (raw.length >= 1 && raw[0] == '\uFEFF') i = 1
        while (i < raw.length && raw[i].code <= 32) i++
        if (i >= raw.length || raw[i] != '<') return false
        i++
        if (i >= raw.length) return false
        val c = raw[i]
        return c.isLetter() || c == '/' || c == '!' || c == '?'
    }

    fun fileStem(f: File): String = f.nameWithoutExtension.ifBlank { f.name }

    // ── 文本块 ──

    /** 按**空行**分段（`uImportTXTDlg` 的记录分隔口径）。段内单个换行保留。 */
    fun splitParagraphs(text: String): List<String> {
        val norm = normalizeNewlines(text)
        if (norm.isBlank()) return emptyList()
        return norm.split(Regex("\\n[ \\t]*\\n+"))
            .map { it.trim() }
            .filter { it.isNotBlank() }
    }

    /** 第一段非空行 */
    fun firstLine(text: String): String {
        for (line in normalizeNewlines(text).split('\n')) {
            val t = line.trim()
            if (t.isNotEmpty()) return t
        }
        return ""
    }

    private fun normalizeNewlines(s: String): String = s.replace("\r\n", "\n").replace('\r', '\n')

    // ── 纯文本 → 元素正文 ──

    /**
     * 纯文本 → HTML 段落。空行分段，段内换行 `<BR>`，段落之间 `\r\n`。
     * 例：`"a\nb\n\nc"` → `"<P>a<BR>b</P>\r\n<P>c</P>"`
     */
    fun plainToHtml(text: String): String {
        val paragraphs = splitParagraphs(text)
        if (paragraphs.isEmpty()) return ""
        return paragraphs.joinToString("\r\n") { p ->
            "<P>" + escapeHtml(p).replace("\n", "<BR>") + "</P>"
        }
    }

    fun escapeHtml(s: String): String {
        var needs = false
        for (ch in s) {
            if (ch == '&' || ch == '<' || ch == '>') {
                needs = true
                break
            }
        }
        if (!needs) return s
        val sb = StringBuilder(s.length + 16)
        for (ch in s) {
            when (ch) {
                '&' -> sb.append("&amp;")
                '<' -> sb.append("&lt;")
                '>' -> sb.append("&gt;")
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    // ── HTML → 纯文本（块级标签变换行；解基本实体）──

    fun htmlToPlain(html: String): String {
        if (html.isEmpty()) return ""
        val sb = StringBuilder(html.length)
        var i = 0
        while (i < html.length) {
            val c = html[i]
            if (c == '<') {
                val j = html.indexOf('>', i)
                if (j > i) {
                    var name = html.substring(i + 1, j).trim()
                    if (name.startsWith("/")) name = name.substring(1).trim()
                    name = name.substringBefore(' ').substringBefore('\t')
                        .substringBefore('\r').substringBefore('\n').trimEnd('/').lowercase()
                    if (name in BLOCK_TAGS && sb.isNotEmpty() && sb.last() != '\n') {
                        sb.append('\n')
                    }
                    i = j + 1
                    continue
                }
            }
            if (c == '&') {
                val ent = decodeEntity(html, i)
                if (ent != null) {
                    sb.append(ent.first)
                    i = ent.second
                    continue
                }
            }
            sb.append(c)
            i++
        }
        return normalizePlain(sb.toString())
    }

    private fun decodeEntity(s: String, at: Int): Pair<String, Int>? {
        val end = s.indexOf(';', at + 1)
        if (end < 0 || end - at > 12) return null
        val body = s.substring(at + 1, end)
        if (body.isEmpty()) return null
        val lower = body.lowercase()
        val simple = when (lower) {
            "amp" -> "&"
            "lt" -> "<"
            "gt" -> ">"
            "quot" -> "\""
            "apos" -> "'"
            "nbsp" -> " "
            else -> null
        }
        if (simple != null) return simple to (end + 1)
        if (lower.startsWith("#")) {
            val cp = try {
                if (lower.startsWith("#x")) lower.substring(2).toInt(16) else lower.substring(1).toInt()
            } catch (e: NumberFormatException) {
                null
            }
            if (cp != null && cp in 1..0x10FFFF) {
                return String(Character.toChars(cp)) to (end + 1)
            }
        }
        return null
    }

    private fun normalizePlain(s: String): String {
        val lines = normalizeNewlines(s).split('\n').map { it.trimEnd() }
        val out = ArrayList<String>(lines.size)
        var blanks = 0
        for (line in lines) {
            if (line.isBlank()) {
                blanks++
                continue
            }
            if (out.isNotEmpty() && blanks > 0) out.add("")
            blanks = 0
            out.add(line)
        }
        return out.joinToString("\n").trim()
    }

    // ── 标题 ──

    /** 单行化：任意控制字符（CR/LF/TAB/NUL）压成一个空格，不重复，去首尾空白。 */
    fun singleLine(s: String): String {
        if (s.isEmpty()) return ""
        val sb = StringBuilder(s.length)
        var lastSpace = true
        var i = 0
        while (i < s.length) {
            val cp = s.codePointAt(i)
            val n = Character.charCount(cp)
            val ch = if (cp < 32) ' ' else null
            if (ch != null) {
                if (!lastSpace) {
                    sb.append(' ')
                    lastSpace = true
                }
            } else {
                sb.append(s, i, i + n)
                lastSpace = false
            }
            i += n
        }
        return sb.toString().trim()
    }

    /** 标题截断（不劈开代理对） */
    fun capTitle(s: String, max: Int = TITLE_MAX): String {
        val line = singleLine(s)
        if (line.length <= max) return line
        var end = max
        if (end > 0 && Character.isHighSurrogate(line[end - 1])) end--
        return line.substring(0, end).trim()
    }

    fun titleOfPlain(text: String, fallback: String): String {
        val t = capTitle(firstLine(text))
        return if (t.isNotBlank()) t else fallback
    }

    /** 原版 DocumentTitleOf：`<title>` → `<h1>` → `<h2>` → 第一行文本 → 文件名 */
    fun titleOfHtml(html: String, fallback: String): String {
        val patterns = listOf(
            Regex("(?is)<title[^>]*>(.*?)</title>"),
            Regex("(?is)<h1[^>]*>(.*?)</h1>"),
            Regex("(?is)<h2[^>]*>(.*?)</h2>")
        )
        for (p in patterns) {
            val m = p.find(html) ?: continue
            val t = capTitle(htmlToPlain(m.groupValues[1]))
            if (t.isNotBlank()) return t
        }
        val t = capTitle(firstLine(htmlToPlain(html)))
        return if (t.isNotBlank()) t else fallback
    }

    fun titleOfMarkdown(md: String, fallback: String): String {
        val line = firstLine(md)
        val stripped = line.trimStart('#', ' ', '\t', '-', '*', '>').trim()
        val t = capTitle(stripped)
        return if (t.isNotBlank()) t else fallback
    }

    // ── Markdown → HTML（最小可用子集）──

    /**
     * 支持：`#` 标题、段落、`-`/`*`/`+` 无序列表、`1.` 有序列表、
     * ``` 代码块、`>` 引用、`<HR>`、行内 `**粗**` `__粗__` `*斜*` `` `代码` `` `[链接](url)`。
     */
    fun markdownToHtml(md: String): String {
        val lines = normalizeNewlines(md).split('\n')
        val out = StringBuilder()
        var i = 0
        var listTag: String? = null
        val para = ArrayList<String>()

        fun flushParagraph() {
            if (para.isEmpty()) return
            val body = para.joinToString("<BR>") { inlineMarkdown(it) }
            out.append("<P>").append(body).append("</P>\r\n")
            para.clear()
        }

        fun closeList() {
            val tag = listTag ?: return
            out.append("</").append(tag).append(">\r\n")
            listTag = null
        }

        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()

            if (trimmed.startsWith("```")) {
                flushParagraph()
                closeList()
                val code = ArrayList<String>()
                i++
                while (i < lines.size && !lines[i].trim().startsWith("```")) {
                    code.add(lines[i])
                    i++
                }
                if (i < lines.size) i++
                out.append("<PRE>").append(escapeHtml(code.joinToString("\n"))).append("</PRE>\r\n")
                continue
            }

            if (trimmed.isEmpty()) {
                flushParagraph()
                closeList()
                i++
                continue
            }

            val heading = Regex("^(#{1,6})\\s+(.*)$").find(trimmed)
            if (heading != null) {
                flushParagraph()
                closeList()
                val level = heading.groupValues[1].length
                out.append("<H").append(level).append(">")
                    .append(inlineMarkdown(heading.groupValues[2]))
                    .append("</H").append(level).append(">\r\n")
                i++
                continue
            }

            if (Regex("^(\\*\\*\\*|---|___)$").matches(trimmed)) {
                flushParagraph()
                closeList()
                out.append("<HR>\r\n")
                i++
                continue
            }

            val quote = Regex("^>\\s?(.*)$").find(trimmed)
            if (quote != null) {
                flushParagraph()
                closeList()
                out.append("<BLOCKQUOTE><P>")
                    .append(inlineMarkdown(quote.groupValues[1]))
                    .append("</P></BLOCKQUOTE>\r\n")
                i++
                continue
            }

            val bullet = Regex("^[-*+]\\s+(.*)$").find(trimmed)
            val ordered = Regex("^\\d+[.)]\\s+(.*)$").find(trimmed)
            if (bullet != null || ordered != null) {
                flushParagraph()
                val wantTag = if (bullet != null) "UL" else "OL"
                if (listTag != wantTag) {
                    closeList()
                    out.append("<").append(wantTag).append(">\r\n")
                    listTag = wantTag
                }
                val item = (bullet ?: ordered)!!.groupValues[1]
                out.append("<LI>").append(inlineMarkdown(item)).append("</LI>\r\n")
                i++
                continue
            }

            para += trimmed
            i++
        }
        flushParagraph()
        closeList()
        return out.toString().trim()
    }

    private fun inlineMarkdown(text: String): String {
        var s = escapeHtml(text)
        s = Regex("`([^`]+)`").replace(s) { "<CODE>" + it.groupValues[1] + "</CODE>" }
        s = Regex("\\*\\*(.+?)\\*\\*").replace(s) { "<B>" + it.groupValues[1] + "</B>" }
        s = Regex("__(.+?)__").replace(s) { "<B>" + it.groupValues[1] + "</B>" }
        s = Regex("(?<!\\*)\\*([^*]+?)\\*(?!\\*)").replace(s) { "<I>" + it.groupValues[1] + "</I>" }
        s = Regex("(?<!_)_([^_]+?)_(?!_)").replace(s) { "<I>" + it.groupValues[1] + "</I>" }
        s = Regex("\\[([^\\]]+)]\\(([^)\\s]+)\\)").replace(s) {
            "<A href=\"" + it.groupValues[2] + "\">" + it.groupValues[1] + "</A>"
        }
        return s
    }

    // ── Q:/A: 文本解析 ──

    /**
     * **原版 Q/A 文件夹口径**（`smimport.ReadQAFile` 逐行转译）：
     * 只认行首的 `Q:` / `A:`；空行跳过；没有前缀的行一律忽略；
     * `A:` 必须已经见过 `Q:`；问题和答案都是**单行**。
     * `uSMMain.MIFoldersClick` 扫文件夹里的 `*.txt` 走的就是这条。
     */
    fun parseQaStrict(text: String): List<QaPair> {
        val pairs = ArrayList<QaPair>()
        var pendingQ = ""
        var hasQ = false
        for (raw in normalizeNewlines(text).split('\n')) {
            val s = raw.trim()
            if (s.isEmpty()) continue
            val lower = s.lowercase()
            if (s.length > 2 && lower.startsWith("q:")) {
                pendingQ = s.substring(2).trim()
                hasQ = true
            } else if (s.length > 2 && lower.startsWith("a:") && hasQ) {
                pairs += QaPair(pendingQ, s.substring(2).trim())
                hasQ = false
            }
        }
        return pairs
    }

    /**
     * 宽松口径（`uImportTXTDlg.ParseRecords`，File ▸ Import ▸ Text 的记录分隔格式）：
     * 记录之间用空行分隔；每段支持：
     *   · `Q: 问题` / `A: 答案`（大小写不敏感；也接受 `QUESTION:` / `ANSWER:`）
     *   · 没有前缀时：第一段非空行 = 问题，其余行 = 答案
     * 不是 QAFOLDER 的默认口径（那个用 [parseQaStrict]，与原版一致）。
     */
    fun parseQaDocument(text: String): List<QaPair> {
        val pairs = ArrayList<QaPair>()
        var q = StringBuilder()
        var a = StringBuilder()
        var has = false

        fun flush() {
            val question = singleLine(q.toString())
            val answer = a.toString().trim()
            if (has && question.isNotBlank()) pairs += QaPair(question, answer)
            q = StringBuilder()
            a = StringBuilder()
            has = false
        }

        for (raw in normalizeNewlines(text).split('\n')) {
            val t = raw.trim()
            if (t.isEmpty()) {
                flush()
                continue
            }
            val lower = t.lowercase()
            when {
                lower.startsWith("question:") -> {
                    if (has && q.isNotBlank()) flush()
                    q.append(t.substring(9))
                    has = true
                }

                lower.startsWith("q:") -> {
                    if (has && q.isNotBlank()) flush()
                    q.append(t.substring(2))
                    has = true
                }

                lower.startsWith("answer:") -> {
                    if (a.isNotEmpty()) a.append('\n')
                    a.append(t.substring(7))
                    has = true
                }

                lower.startsWith("a:") -> {
                    if (a.isNotEmpty()) a.append('\n')
                    a.append(t.substring(2))
                    has = true
                }

                q.isBlank() -> {
                    q.append(t)
                    has = true
                }

                else -> {
                    if (a.isNotEmpty()) a.append('\n')
                    a.append(t)
                    has = true
                }
            }
        }
        flush()
        return pairs
    }

    // ── 预览 ──

    /** 正文的纯文本缩略（预览显示用） */
    fun previewOf(bodyHtml: String, max: Int = 140): String {
        val plain = htmlToPlain(bodyHtml).replace(Regex("\\s+"), " ").trim()
        if (plain.length <= max) return plain
        var end = max
        if (end > 0 && Character.isHighSurrogate(plain[end - 1])) end--
        return plain.substring(0, end) + "…"
    }
}

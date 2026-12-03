package com.supermemo.reader

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  HTML → 纯文本 + 偏移映射（D 模块 · 阅读器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ⚠️ 这里有两个**不同**的纯文本口径，别混：
 *
 *   A. 渲染口径（本文件，[HtmlDocument.text] / [stripTags]）
 *      · 偏移单位：**UTF-16 char index**（Kotlin `String` 的自然下标；emoji/扩展 B 区汉字占 2）。
 *      · 归一化：空白折叠、块级标签→单个 '\n'、实体解码、script/style/head 丢弃、首尾 trim。
 *      · 用途：Compose 里排版绘制；`ReaderView` 的拖选/双击都在这套坐标里。
 *
 *   B. 协议口径（learning-core 的 `com.supermemo.engine.Extractor`，见其 KDoc）
 *      · 偏移单位：**Unicode 码点**（对齐 Pascal 侧的 UTF-8 码点；emoji 算 1）。
 *      · 归一化：只去掉 `<...>`；不折叠空白、不解码实体、不跳过 script/style。
 *      · 用途：`LearningEngine.extract/cloze(slot, startOffset, endOffset)` 的入参。
 *
 *   两者通过 **HTML 下标**中转（[ExtractionTextBridge]）：
 *     渲染偏移 → [HtmlDocument.htmlIndexOfChar](HTML 下标) → `Extractor.rawCharOffsetOfHtmlIndex`(协议偏移)
 *
 *   所以：[ReaderCallbacks.onSelectionChanged] 回调里的 `Selection.startChar/endChar`
 *   是 **B 口径（码点）**；`Selection.text` 是 B 口径的切片（可能保留实体/源空白），
 *   而屏幕上高亮的是 A 口径的干净文本。
 *
 * 归一化规则（渲染口径的确定性定义）：
 *   1. `<script> / <style> / <head> / <title> / <noscript> / <template>` 的内容整段丢弃；
 *      HTML 注释、`<![CDATA[...]]>`、`<!DOCTYPE ...>`、处理指令也丢弃。
 *   2. 块级标签（p/div/br/li/h1..h6/table/tr/td/…）在边界处产生**一个** `'\n'`；
 *      连续块边界不会产生连续换行（去重），因此段落之间是单个换行，不是空行。
 *   3. 行内空白（空格/Tab/换行）折叠成一个 ASCII 空格；行首空格、换行前的空格被丢弃。
 *   4. `<pre>` 内部保留原始空白与换行（CRLF 归一为 LF）。
 *   5. HTML 实体（`&amp;` / `&#20013;` / `&#x6587;` …）解码为对应字符；
 *      无法识别的实体原样保留。
 *   6. 首尾的空白/换行被裁掉（`trim`），因此空 HTML → 空字符串。
 *   7. `<img>` 不进入纯文本（alt 也不进），但 `<img>` 前后的文本仍正常连接。
 *
 * 反查函数 [charOffsetToHtmlIndex] / [htmlIndexToCharOffset] 用于把渲染偏移映射回原 HTML。
 *
 * 与 B 模块的集成约定：**Extract/Cloze 的偏移一律走 [ExtractionTextBridge]**；
 * B 的 Extractor 保持它自己的 stripTags 口径不动。详见报告 KOTLIN_D_READER.md。
 */
object TextOffsetConvention {
    /** 渲染口径：相对 [HtmlDocument.text] 的 UTF-16 下标 */
    const val RENDERED = "UTF-16 char index in HtmlDocument.text (rendered), 0-based, end-exclusive"
    /** 协议口径：相对 Extractor.stripTags(html) 的码点下标 */
    const val EXTRACTOR = "code point index in Extractor.stripTags(html), 0-based, end-exclusive"
}

// ═══════════════════════════════════════════════════════════════════════════
// 公开数据模型
// ═══════════════════════════════════════════════════════════════════════════

/** 解析出的行内样式类别（渲染层映射成 Compose 的 SpanStyle） */
enum class HtmlStyle {
    BOLD,
    ITALIC,
    UNDERLINE,
    STRIKETHROUGH,
    CODE,
    QUOTE,
    HEADING,
    LINK
}

/**
 * 一段样式区间（纯文本坐标）。
 * @param level 仅 [HtmlStyle.HEADING] 使用：1..6，对应 h1..h6
 */
data class HtmlSpan(
    val start: Int,
    val end: Int,
    val style: HtmlStyle,
    val level: Int = 0
)

/** 一段超链接区间（纯文本坐标） */
data class HtmlLink(
    val start: Int,
    val end: Int,
    val href: String
)

/**
 * HTML 解析结果：纯文本 + 每字符到原 HTML 的映射 + 行内样式/链接。
 *
 * @property text 去标签后的纯文本（偏移即以它为基准）
 * @property spans 行内样式区间
 * @property links 链接区间
 * @property sourceLength 原始 HTML 长度
 */
class HtmlDocument internal constructor(
    val text: String,
    private val sourceIndices: IntArray,
    val spans: List<HtmlSpan>,
    val links: List<HtmlLink>,
    val sourceLength: Int
) {
    /**
     * 纯文本字符偏移 → 原 HTML 下标（指向该字符在 HTML 里的起始字符；实体解码字符指向 `&`）。
     * 越界会被夹取：offset < 0 → 0；offset >= text.length → sourceLength（文本为空时也是 sourceLength）。
     */
    fun htmlIndexOfChar(charOffset: Int): Int {
        if (charOffset < 0) return 0
        if (charOffset >= text.length) return sourceLength
        return sourceIndices[charOffset]
    }

    /**
     * 原 HTML 下标 → 纯文本字符偏移（第一个映射到 >= htmlIndex 的字符）。
     * HTML 标签内的下标会落回该标签之后第一个字符的位置。
     */
    fun charIndexOfHtml(htmlIndex: Int): Int {
        if (htmlIndex <= 0) return 0
        if (htmlIndex >= sourceLength) return text.length
        var lo = 0
        var hi = sourceIndices.size - 1
        var ans = text.length
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (sourceIndices[mid] >= htmlIndex) {
                ans = mid
                hi = mid - 1
            } else {
                lo = mid + 1
            }
        }
        return ans
    }

    /**
     * 渲染口径的区间切片（越界夹取、反向交换）；空区间返回 null。
     * 注意：返回的 [String] 是**渲染文本**，不是 Extract 协议文本 —— 协议切片请用 [ExtractionTextBridge]。
     */
    fun slice(startChar: Int, endChar: Int): String? {
        val s = minOf(startChar, endChar).coerceIn(0, text.length)
        val e = maxOf(startChar, endChar).coerceIn(0, text.length)
        if (e <= s) return null
        return text.substring(s, e)
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// 公开 API
// ═══════════════════════════════════════════════════════════════════════════

/** 解析 HTML，得到纯文本 + 偏移映射 + 行内样式/链接。解析是纯函数，可安全并发调用。 */
fun parseHtml(html: String): HtmlDocument = HtmlParser(html).parse()

/**
 * HTML → 纯文本（去标签）。偏移定义见 [TextOffsetConvention]。
 *
 * ```
 * stripTags("<p>你好 <b>世界</b></p>") == "你好 世界"
 * ```
 */
fun stripTags(html: String): String = parseHtml(html).text

/** 纯文本字符偏移 → 原 HTML 下标。见 [HtmlDocument.htmlIndexOfChar]。 */
fun charOffsetToHtmlIndex(html: String, charOffset: Int): Int = parseHtml(html).htmlIndexOfChar(charOffset)

/** 原 HTML 下标 → 纯文本字符偏移。见 [HtmlDocument.charIndexOfHtml]。 */
fun htmlIndexToCharOffset(html: String, htmlIndex: Int): Int = parseHtml(html).charIndexOfHtml(htmlIndex)

/** HTML 转义：`& < > " '` */
fun escapeHtml(text: String): String {
    if (text.isEmpty()) return text
    val sb = StringBuilder(text.length + 16)
    for (c in text) {
        when (c) {
            '&' -> sb.append("&amp;")
            '<' -> sb.append("&lt;")
            '>' -> sb.append("&gt;")
            '"' -> sb.append("&quot;")
            '\'' -> sb.append("&#39;")
            else -> sb.append(c)
        }
    }
    return sb.toString()
}

/**
 * 纯文本 → 最小 HTML（编辑模式的 Level C 回写用）。
 *
 * 规则：空行分段 → `<p>`；段内换行 → `<br>`。不保留原 HTML 的任何格式（Level C 的固有限制）。
 * `stripTags(plainTextToHtml(t)) == 把 t 的连续空行折叠成单个 '\n' 并 trim 后的结果`。
 */
fun plainTextToHtml(text: String): String {
    if (text.isEmpty()) return ""
    val normalized = text.replace("\r\n", "\n").replace('\r', '\n')
    val blocks = normalized.split(Regex("\n{2,}"))
    return blocks.joinToString("\n") { block ->
        if (block.isEmpty()) "" else "<p>" + escapeHtml(block).replace("\n", "<br>") + "</p>"
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// 实现：单遍状态机
// ═══════════════════════════════════════════════════════════════════════════

private class HtmlParser(private val html: String) {

    private data class StyleFrame(
        val style: HtmlStyle,
        val level: Int,
        val start: Int,
        val href: String?
    )

    private val text = StringBuilder()
    private val indices = ArrayList<Int>(html.length)

    /** 待补的空格（行内空白折叠） */
    private var pendingSpace = false
    private var pendingSpaceIndex = 0

    /** <pre> 嵌套深度 */
    private var preDepth = 0

    private val frames = ArrayList<StyleFrame>()
    private val spans = ArrayList<HtmlSpan>()
    private val links = ArrayList<HtmlLink>()

    fun parse(): HtmlDocument {
        var i = 0
        while (i < html.length) {
            val lt = html.indexOf('<', i)
            if (lt < 0) {
                appendRawText(i, html.length)
                break
            }
            if (lt > i) appendRawText(i, lt)
            i = lt

            // 注释 / CDATA / DOCTYPE / 处理指令
            if (html.startsWith("<!--", i)) {
                val end = html.indexOf("-->", i + 4)
                i = if (end < 0) html.length else end + 3
                continue
            }
            if (html.startsWith("<![CDATA[", i)) {
                val end = html.indexOf("]]>", i + 9)
                i = if (end < 0) html.length else end + 3
                continue
            }
            if (html.startsWith("<!", i) || html.startsWith("<?", i)) {
                val end = html.indexOf('>', i + 2)
                i = if (end < 0) html.length else end + 1
                continue
            }

            val tagEnd = findTagEnd(i + 1)
            if (tagEnd < 0) {
                // 未闭合的 '<'：当普通文本
                appendRawText(i, html.length)
                break
            }
            val rawTag = html.substring(i + 1, tagEnd)
            val tagStart = i
            i = tagEnd + 1
            val skipTo = processTag(rawTag, tagStart)
            if (skipTo != null) i = skipTo
        }

        // 未闭合的行内标签：补到文末
        for (k in frames.indices.reversed()) {
            val f = frames[k]
            addSpan(f, text.length)
        }
        frames.clear()

        // 裁掉尾部换行
        while (text.isNotEmpty() && text.last() == '\n') {
            text.setLength(text.length - 1)
            indices.removeAt(indices.size - 1)
        }

        return HtmlDocument(
            text = text.toString(),
            sourceIndices = indices.toIntArray(),
            spans = spans.toList(),
            links = links.toList(),
            sourceLength = html.length
        )
    }

    // ── 文本写入 ──────────────────────────────────────────────────────────

    private fun appendRawText(from: Int, to: Int) {
        var j = from
        while (j < to) {
            val c = html[j]
            when {
                c == '&' -> {
                    val semi = html.indexOf(';', j)
                    if (semi in (j + 1)..(j + 12) && semi < to) {
                        val decoded = decodeEntity(html.substring(j + 1, semi))
                        if (decoded != null) {
                            for (dc in decoded) {
                                when {
                                    preDepth > 0 -> emitRawPreserving(dc, j)
                                    isInlineWhitespace(dc) -> whitespace(j)
                                    else -> emit(dc, j)
                                }
                            }
                            j = semi + 1
                            continue
                        }
                    }
                    emit('&', j)
                    j++
                }

                c == '\r' -> {
                    val crIndex = j
                    if (j + 1 < to && html[j + 1] == '\n') j++ // CRLF 已吃掉 \n
                    if (preDepth > 0) emitRawPreserving('\n', crIndex) else whitespace(crIndex)
                    j++
                }

                isInlineWhitespace(c) -> {
                    if (preDepth > 0) emitRawPreserving(if (c == '\n') '\n' else c, j) else whitespace(j)
                    j++
                }

                c == '\uFEFF' -> j++ // BOM 丢弃

                else -> {
                    emit(c, j)
                    j++
                }
            }
        }
    }

    /** 普通字符：先补待定空格，再写入 */
    private fun emit(c: Char, sourceIndex: Int) {
        flushPendingSpace()
        text.append(c)
        indices.add(sourceIndex)
    }

    /** <pre> 内保留原始空白 */
    private fun emitRawPreserving(c: Char, sourceIndex: Int) {
        text.append(c)
        indices.add(sourceIndex)
    }

    private fun whitespace(sourceIndex: Int) {
        if (preDepth > 0) {
            emitRawPreserving(' ', sourceIndex)
            return
        }
        if (!pendingSpace) {
            pendingSpace = true
            pendingSpaceIndex = sourceIndex
        }
    }

    private fun flushPendingSpace() {
        if (!pendingSpace) return
        pendingSpace = false
        if (text.isNotEmpty() && text.last() != '\n') {
            text.append(' ')
            indices.add(pendingSpaceIndex)
        }
    }

    /** 块边界：保证恰好一个换行 */
    private fun newline(sourceIndex: Int) {
        pendingSpace = false
        if (text.isEmpty()) return
        if (text.last() == '\n') return
        text.append('\n')
        indices.add(sourceIndex)
    }

    // ── 标签处理 ──────────────────────────────────────────────────────────

    private fun findTagEnd(from: Int): Int {
        var quote: Char? = null
        var j = from
        while (j < html.length) {
            val c = html[j]
            if (quote != null) {
                if (c == quote) quote = null
            } else {
                when (c) {
                    '"', '\'' -> quote = c
                    '>' -> return j
                }
            }
            j++
        }
        return -1
    }

    /**
     * @return 若该标签需要跳过内容（script/style/head/…），返回内容结束后的下标；否则 null
     */
    private fun processTag(raw: String, tagStart: Int): Int? {
        var body = raw.trim()
        if (body.isEmpty()) return null
        if (body.startsWith("!") || body.startsWith("?")) return null

        val closing = body.startsWith("/")
        if (closing) body = body.substring(1).trim()

        val name = body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
        if (name.isEmpty()) return null

        if (!closing && name in SKIP_CONTENT_TAGS) {
            val contentStart = tagStart + 1 + raw.length + 1 // '>' 之后
            val close = indexOfIgnoreCase("</$name", contentStart)
            if (close < 0) return html.length
            val gt = html.indexOf('>', close)
            return if (gt < 0) html.length else gt + 1
        }

        if (closing) closeTag(name, raw, tagStart) else openTag(name, raw, tagStart)
        return null
    }

    private fun openTag(name: String, raw: String, tagStart: Int) {
        when (name) {
            "br", "hr", "wbr" -> newline(tagStart)

            "pre" -> {
                newline(tagStart)
                preDepth++
            }

            "h1", "h2", "h3", "h4", "h5", "h6" -> {
                newline(tagStart)
                pushFrame(HtmlStyle.HEADING, name.substring(1).toInt(), null)
            }

            "b", "strong" -> pushFrame(HtmlStyle.BOLD, 0, null)
            "i", "em", "cite", "var", "dfn" -> pushFrame(HtmlStyle.ITALIC, 0, null)
            "u", "ins" -> pushFrame(HtmlStyle.UNDERLINE, 0, null)
            "s", "strike", "del" -> pushFrame(HtmlStyle.STRIKETHROUGH, 0, null)
            "code", "kbd", "samp", "tt" -> pushFrame(HtmlStyle.CODE, 0, null)

            "blockquote" -> {
                newline(tagStart)
                pushFrame(HtmlStyle.QUOTE, 0, null)
            }

            "a" -> pushFrame(HtmlStyle.LINK, 0, attribute(raw, "href"))

            else -> if (name in BLOCK_TAGS) newline(tagStart)
        }
    }

    private fun closeTag(name: String, raw: String, tagStart: Int) {
        when (name) {
            "pre" -> {
                if (preDepth > 0) preDepth--
                newline(tagStart)
            }

            "h1", "h2", "h3", "h4", "h5", "h6" -> {
                closeFrame(HtmlStyle.HEADING, name.substring(1).toInt())
                newline(tagStart)
            }

            "b", "strong" -> closeFrame(HtmlStyle.BOLD)
            "i", "em", "cite", "var", "dfn" -> closeFrame(HtmlStyle.ITALIC)
            "u", "ins" -> closeFrame(HtmlStyle.UNDERLINE)
            "s", "strike", "del" -> closeFrame(HtmlStyle.STRIKETHROUGH)
            "code", "kbd", "samp", "tt" -> closeFrame(HtmlStyle.CODE)

            "blockquote" -> {
                closeFrame(HtmlStyle.QUOTE)
                newline(tagStart)
            }

            "a" -> closeFrame(HtmlStyle.LINK)

            else -> if (name in BLOCK_TAGS) newline(tagStart)
        }
    }

    private fun pushFrame(style: HtmlStyle, level: Int, href: String?) {
        // 先落定待补空格：行内样式/链接不应把前导空格纳入区间
        flushPendingSpace()
        frames.add(StyleFrame(style, level, text.length, href))
    }

    /** 从栈顶向下找第一个同类帧（容忍 HTML 嵌套错误） */
    private fun closeFrame(style: HtmlStyle, level: Int? = null) {
        for (k in frames.indices.reversed()) {
            val f = frames[k]
            if (f.style == style && (level == null || f.level == level)) {
                frames.removeAt(k)
                addSpan(f, text.length)
                return
            }
        }
        // 没有对应开标签：忽略孤立的闭标签
    }

    private fun addSpan(frame: StyleFrame, end: Int) {
        if (end <= frame.start) return
        if (frame.style == HtmlStyle.LINK) {
            val href = frame.href
            if (!href.isNullOrBlank()) links.add(HtmlLink(frame.start, end, href))
        } else {
            spans.add(HtmlSpan(frame.start, end, frame.style, frame.level))
        }
    }

    // ── 工具 ──────────────────────────────────────────────────────────────

    private fun attribute(raw: String, name: String): String? {
        val re = Regex(
            """(?:^|\s)$name\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""",
            RegexOption.IGNORE_CASE
        )
        val m = re.find(raw) ?: return null
        val value = m.groupValues[1].ifEmpty {
            m.groupValues[2].ifEmpty { m.groupValues[3] }
        }
        return decodeEntitiesPlain(value)
    }

    private fun decodeEntity(body: String): String? {
        if (body.isEmpty()) return null
        if (body[0] == '#') {
            return try {
                val cp = if (body.length > 1 && (body[1] == 'x' || body[1] == 'X')) {
                    body.substring(2).toInt(16)
                } else {
                    body.substring(1).toInt()
                }
                if (cp in 0..0x10FFFF) String(Character.toChars(cp)) else null
            } catch (_: NumberFormatException) {
                null
            }
        }
        return NAMED_ENTITIES[body.lowercase()]
    }

    private fun decodeEntitiesPlain(value: String): String {
        if ('&' !in value) return value
        val sb = StringBuilder(value.length)
        var j = 0
        while (j < value.length) {
            val c = value[j]
            if (c == '&') {
                val semi = value.indexOf(';', j)
                if (semi in (j + 1)..(j + 12)) {
                    val decoded = decodeEntity(value.substring(j + 1, semi))
                    if (decoded != null) {
                        sb.append(decoded)
                        j = semi + 1
                        continue
                    }
                }
            }
            sb.append(c)
            j++
        }
        return sb.toString()
    }

    private fun indexOfIgnoreCase(needle: String, from: Int): Int {
        if (needle.isEmpty() || from >= html.length) return -1
        val end = html.length - needle.length
        var j = from.coerceAtLeast(0)
        while (j <= end) {
            if (html.regionMatches(j, needle, 0, needle.length, ignoreCase = true)) return j
            j++
        }
        return -1
    }

    private fun isInlineWhitespace(c: Char): Boolean =
        c == ' ' || c == '\t' || c == '\n' || c == '\u000C' || c == '\u000B' || c == '\u00A0'
}

// 块级标签：在边界产生换行
private val BLOCK_TAGS: Set<String> = setOf(
    "address", "article", "aside", "blockquote", "caption", "center", "dd", "details",
    "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer",
    "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "li", "main",
    "menu", "nav", "ol", "p", "pre", "section", "summary", "table", "tbody", "td",
    "tfoot", "th", "thead", "tr", "ul"
)

// 内容整段丢弃的标签
private val SKIP_CONTENT_TAGS: Set<String> = setOf(
    "script", "style", "head", "title", "noscript", "template"
)

// 常用命名实体（覆盖中文排版/正文里最常见的那些；其余走数字实体）
private val NAMED_ENTITIES: Map<String, String> = buildMap {
    put("amp", "&"); put("lt", "<"); put("gt", ">"); put("quot", "\"")
    put("apos", "'"); put("nbsp", "\u00A0"); put("ensp", "\u2002"); put("emsp", "\u2003")
    put("thinsp", "\u2009"); put("zwnj", "\u200C"); put("zwj", "\u200D")
    put("ndash", "\u2013"); put("mdash", "\u2014"); put("hellip", "\u2026")
    put("lsquo", "\u2018"); put("rsquo", "\u2019"); put("ldquo", "\u201C"); put("rdquo", "\u201D")
    put("sbquo", "\u201A"); put("bdquo", "\u201E"); put("bull", "\u2022"); put("middot", "\u00B7")
    put("copy", "\u00A9"); put("reg", "\u00AE"); put("trade", "\u2122")
    put("deg", "\u00B0"); put("plusmn", "\u00B1"); put("times", "\u00D7"); put("divide", "\u00F7")
    put("laquo", "\u00AB"); put("raquo", "\u00BB"); put("sect", "\u00A7"); put("para", "\u00B6")
    put("dagger", "\u2020"); put("Dagger", "\u2021"); put("permil", "\u2030")
    put("euro", "\u20AC"); put("pound", "\u00A3"); put("yen", "\u00A5"); put("cent", "\u00A2")
    put("frac12", "\u00BD"); put("frac14", "\u00BC"); put("frac34", "\u00BE")
    put("sup1", "\u00B9"); put("sup2", "\u00B2"); put("sup3", "\u00B3"); put("micro", "\u00B5")
    put("agrave", "\u00E0"); put("aacute", "\u00E1"); put("acirc", "\u00E2"); put("atilde", "\u00E3")
    put("auml", "\u00E4"); put("aring", "\u00E5"); put("aelig", "\u00E6"); put("ccedil", "\u00E7")
    put("egrave", "\u00E8"); put("eacute", "\u00E9"); put("ecirc", "\u00EA"); put("euml", "\u00EB")
    put("igrave", "\u00EC"); put("iacute", "\u00ED"); put("icirc", "\u00EE"); put("iuml", "\u00EF")
    put("ntilde", "\u00F1"); put("ograve", "\u00F2"); put("oacute", "\u00F3"); put("ocirc", "\u00F4")
    put("otilde", "\u00F5"); put("ouml", "\u00F6"); put("oslash", "\u00F8"); put("ugrave", "\u00F9")
    put("uacute", "\u00FA"); put("ucirc", "\u00FB"); put("uuml", "\u00FC"); put("yacute", "\u00FD")
    put("yuml", "\u00FF"); put("szlig", "\u00DF")
}

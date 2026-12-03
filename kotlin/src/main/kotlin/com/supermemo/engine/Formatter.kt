package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.FormatCommand
import com.supermemo.core.FormatRequest
import com.supermemo.core.Formatter

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Formatter —— 正文格式化（`FormatRequest` → 新 HTML）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── ⚠ 这是「行为等价、字节不同」的降级实现 ─────────────────────────────────
 * 原版（`smelwindfmt.pas` / `smelwindedit.pas` 的 EdWrapSelection）把粗体 / 斜体 /
 * 颜色 / 对齐…存进**组件记录里的 format 结构**（`info/compon.dat` 组件头的
 * `+11..+27` 一段未公开数据）。我们**没有解出**那个结构（见
 * `F:\Projects\逆向\ELWIND_REMAINING_REPORT.md` 与 `TOOLBAR_REVERSE.md` 的已知缺口），
 * 所以这里退化成：**在正文 HTML 里插入 / 移除对应标签**，再走 `putBody` 落盘。
 *
 *   后果：正文 HTML 与 `elements/<slot>.HTM` 里会多出标签；组件 format 一个字节不动。
 *   渲染结果等价（阅读器 / 浏览器 / 原版都能识别这些标准标签），但**字节不等价** ——
 *   与原版集合做 diff 时这部分一定会不同。这是本模块最重要的已知偏差。
 *
 * ── 偏移口径（与 Extractor.plan 完全一致，别混 reader 的渲染口径）──────────
 *   `startChar` / `endChar` = `Extractor.stripTags(body)` 之后的**Unicode 码点**偏移，
 *   0-based、左闭右开。
 *   · 只去掉 `<...>`，**不折叠空白、不解码实体**（`&amp;` 算 5 个字符）；
 *   · 中文按 1 个码点算（不是 UTF-8 字节）；emoji / 扩展 B 汉字按 1 个码点算。
 *
 *   ⚠ reader 的 `HtmlText.charOffsetToHtmlIndex` 是**渲染口径**（折叠空白、块级标签→\n、
 *   实体解码），与这里**不等价**，不能拿来当桥。本文件自己实现两个方向的换算：
 *     [htmlStartOfChar] / [htmlEndOfChar] / [charOffsetOfHtmlIndex]
 *   其中 [charOffsetOfHtmlIndex] 直接复用 `Extractor.rawCharOffsetOfHtmlIndex`，
 *   保证与 [Extractor] 的口径永远同源。
 *
 * ── 标签形态选择（注明）───────────────────────────────────────────────────
 *   粗体 `<B>`、斜体 `<I>`、下划线 `<U>`、删除线 `<S>`、上下标 `<SUB>/<SUP>`：
 *   用**语义标签**而不是 `<SPAN style=...>`。理由：
 *     1. `reader/HtmlText.parseHtml` 已经识别 b/i/u/s → 阅读器能立刻渲染；
 *     2. 与 EXTEST 里已有的正文风格一致（原版正文用的就是 `<P>` / `<B>` 这类标签）；
 *     3. 字节更短。颜色 / 高亮 / 字号仍然必须用 `<SPAN style=...>`（没有等价语义标签）。
 *   高亮固定写 `<SPAN class=highlight>`（与 TxScope2.putHighlight 的降级形态**同一形态**，
 *   这样两条写高亮的路径不会产出两种标记）。
 *
 * ── 块级命令（对齐 / 列表 / 标题 / 段落 / 缩进）─────────────────────────────
 *   先把选区**扩到行/块边界**（`\r\n`、`\n`、`</P>`、`<BR>`、块级开标签之前），
 *   再包块级标签。这是「最小可用」实现：不做嵌套块折叠，也不重排段落。
 */
object FormatEngine {

    const val HIGHLIGHT_CLASS = "highlight"

    /**
     * 工具条高亮状态查询用。
     *
     * 按 **class 属性里的空格分隔词** 匹配（大小写不敏感），不是子串匹配 ——
     * `class=cloze-highlight` 不算含 `highlight`，`class="big highlight"` 才算。
     * class 值带引号 / 不带引号都支持（原版自己的标记就不带引号）。
     */
    fun hasSpan(html: String, cssClass: String): Boolean {
        if (html.isEmpty() || cssClass.isEmpty()) return false
        val attr = Regex("""class\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""", RegexOption.IGNORE_CASE)
        for (m in attr.findAll(html)) {
            val raw = m.value.substringAfter('=', "").trim()
            val value = raw.trim('"', '\'')
            val tokens = value.split(' ', '\t', '\r', '\n').filter { it.isNotEmpty() }
            if (tokens.any { it.equals(cssClass, ignoreCase = true) }) return true
        }
        return false
    }

    // ══════════════════════════════════════════════════════════════════════
    //  偏移换算：字符（码点）偏移 ↔ HTML 下标
    // ══════════════════════════════════════════════════════════════════════

    /** 从 `at`（指向 '<'）找配对的 '>'；找不到 / 不合法返回 -1（此时 '<' 当普通字符）。 */
    private fun tagEnd(html: String, at: Int): Int {
        val j = html.indexOf('>', at)
        return if (j > at) j else -1
    }

    /**
     * 第 [charOffset] 个可见字符的**起始** HTML 下标。
     *
     * 语义与 `Extractor.markSelection` 的「开标签插在可见字符之前、但它前面的标签已经搬过去」
     * 一致：`<P>abc</P>` 的 offset 0 → 3（`a` 的位置，不是 0）。
     * 越界 → `html.length`。
     */
    fun htmlStartOfChar(html: String, charOffset: Int): Int {
        if (html.isEmpty()) return 0
        val target = if (charOffset < 0) 0 else charOffset
        var vis = 0
        var i = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    i = j + 1
                    continue
                }
            }
            if (vis == target) return i
            i += Character.charCount(html.codePointAt(i))
            vis++
        }
        return html.length
    }

    /**
     * 第 [charOffset] 个可见字符**之后**的 HTML 下标（紧跟在最后一个选中字符后面，
     * 不会被它后面的标签吃掉）。`charOffset <= 0` → 0；越界 → `html.length`。
     *
     * `htmlEndOfChar("<P>abc</P>", 3)` = 6（`</P>` 之前），不是 10。
     */
    fun htmlEndOfChar(html: String, charOffset: Int): Int {
        if (html.isEmpty() || charOffset <= 0) return 0
        var vis = 0
        var i = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    i = j + 1
                    continue
                }
            }
            i += Character.charCount(html.codePointAt(i))
            vis++
            if (vis == charOffset) return i
        }
        return html.length
    }

    /**
     * HTML 下标 → 字符（码点）偏移。
     *
     * 直接复用 [Extractor.rawCharOffsetOfHtmlIndex]，**只此一条路径**，
     * 这样阅读器选区（HTML 下标）喂给格式化 / Extract / Cloze 时口径永远同源。
     */
    fun charOffsetOfHtmlIndex(html: String, htmlIndex: Int): Int =
        Extractor.rawCharOffsetOfHtmlIndex(html, htmlIndex)

    // ══════════════════════════════════════════════════════════════════════
    //  主入口（纯函数，不碰磁盘）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 应用一个格式命令，返回**新的正文 HTML**。
     *
     * @return null = 不可应用（空正文 / 参数非法 / 块级命令没有可包裹的块）
     *         返回 `html` 本身 = 合法但无变化（例如空选区的块级命令）
     *
     * 区间先 clamp 到 `[0, visibleLength]`；`end <= start` 视为「无选区/光标」。
     */
    fun apply(
        html: String,
        startChar: Int,
        endChar: Int,
        command: FormatCommand,
        argument: String = ""
    ): String? {
        if (html.isEmpty()) return null

        val total = Extractor.visibleLength(html)
        var s = startChar
        var e = endChar
        if (s < 0) {
            // -1 = 当前光标：endChar 当光标位置（也允许 -1 = 文档开头）
            s = if (e >= 0) e else 0
            e = s
        }
        if (s > total) s = total
        if (e > total) e = total
        if (e < s) e = s

        return when (command) {
            FormatCommand.BOLD -> wrapInline(html, s, e, "<B>", "</B>")
            FormatCommand.ITALIC -> wrapInline(html, s, e, "<I>", "</I>")
            FormatCommand.UNDERLINE -> wrapInline(html, s, e, "<U>", "</U>")
            FormatCommand.STRIKE -> wrapInline(html, s, e, "<S>", "</S>")
            FormatCommand.SUBSCRIPT -> wrapInline(html, s, e, "<SUB>", "</SUB>")
            FormatCommand.SUPERSCRIPT -> wrapInline(html, s, e, "<SUP>", "</SUP>")

            FormatCommand.HIGHLIGHT ->
                wrapInline(html, s, e, "<SPAN class=$HIGHLIGHT_CLASS>", "</SPAN>")

            FormatCommand.FONT_COLOR -> {
                val color = validColor(argument) ?: return null
                wrapInline(html, s, e, "<SPAN style=\"color:$color\">", "</SPAN>")
            }

            FormatCommand.BACKGROUND_COLOR -> {
                val color = validColor(argument) ?: return null
                wrapInline(html, s, e, "<SPAN style=\"background-color:$color\">", "</SPAN>")
            }

            FormatCommand.FONT_SIZE_UP -> wrapInline(html, s, e, "<SPAN style=\"font-size:larger\">", "</SPAN>")
            FormatCommand.FONT_SIZE_DOWN -> wrapInline(html, s, e, "<SPAN style=\"font-size:smaller\">", "</SPAN>")

            FormatCommand.ALIGN_LEFT -> wrapBlock(html, s, e, "<DIV ALIGN=left>", "</DIV>")
            FormatCommand.ALIGN_CENTER -> wrapBlock(html, s, e, "<DIV ALIGN=center>", "</DIV>")
            FormatCommand.ALIGN_RIGHT -> wrapBlock(html, s, e, "<DIV ALIGN=right>", "</DIV>")
            FormatCommand.ALIGN_JUSTIFY -> wrapBlock(html, s, e, "<DIV ALIGN=justify>", "</DIV>")

            FormatCommand.BULLET_LIST ->
                wrapBlock(html, s, e, "<UL>\r\n<LI>", "</LI>\r\n</UL>")
            FormatCommand.NUMBER_LIST ->
                wrapBlock(html, s, e, "<OL>\r\n<LI>", "</LI>\r\n</OL>")

            FormatCommand.INDENT -> wrapBlock(html, s, e, "<DIV class=indent>", "</DIV>")
            FormatCommand.OUTDENT -> outdent(html, s, e)

            FormatCommand.HEADING_1 -> wrapBlock(html, s, e, "<H1>", "</H1>")
            FormatCommand.HEADING_2 -> wrapBlock(html, s, e, "<H2>", "</H2>")
            FormatCommand.HEADING_3 -> wrapBlock(html, s, e, "<H3>", "</H3>")
            FormatCommand.PARAGRAPH -> wrapBlock(html, s, e, "<P>", "</P>")

            FormatCommand.CLEAR_FORMAT -> clearFormat(html, s, e)
            FormatCommand.REMOVE_SPAN -> removeTags(html, s, e, setOf("span"))

            FormatCommand.INSERT_LINK -> {
                val href = safeAttr(argument.ifBlank { "#" })
                wrapInline(html, s, e, "<A HREF=\"$href\">", "</A>")
            }

            FormatCommand.INSERT_IMAGE -> {
                val src = safeAttr(argument.ifBlank { "#" })
                insertAtCaret(html, s, "<IMG SRC=\"$src\">")
            }

            FormatCommand.INSERT_HR -> insertAtCaret(html, s, "<HR>")

            FormatCommand.CASE_UPPER -> mapTextInRange(html, s, e) { it.uppercase() }
            FormatCommand.CASE_LOWER -> mapTextInRange(html, s, e) { it.lowercase() }
            FormatCommand.CASE_SENTENCE -> mapTextInRange(html, s, e) { sentenceCase(it) }
        }
    }

    /** 在字符偏移 [charOffset] 处插入一段成品 HTML（不改动其它字符）。 */
    fun insertHtmlAt(html: String, charOffset: Int, snippet: String): String {
        val si = htmlStartOfChar(html, charOffset)
        return html.substring(0, si) + snippet + html.substring(si)
    }

    /** 属性值转义（`& " < >`）—— 给 UI 拼 `<A HREF>` / `<IMG SRC>` 用。 */
    fun escapeAttr(v: String): String =
        v.replace("&", "&amp;")
            .replace("\"", "&quot;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")

    /** 正文可见字符数（Extractor 口径）。 */
    fun visibleLength(html: String): Int = Extractor.visibleLength(html)

    // ══════════════════════════════════════════════════════════════════════
    //  行内包裹
    // ══════════════════════════════════════════════════════════════════════

    private fun wrapInline(html: String, s: Int, e: Int, open: String, close: String): String {
        val si = htmlStartOfChar(html, s)
        val ei = htmlEndOfChar(html, e)
        if (ei <= si) {
            // 空选区：插入一对空标签（光标处开始输入即带格式）
            return html.substring(0, si) + open + close + html.substring(si)
        }
        return html.substring(0, si) + open + html.substring(si, ei) + close + html.substring(ei)
    }

    private fun insertAtCaret(html: String, s: Int, tag: String): String {
        val si = htmlStartOfChar(html, s)
        return html.substring(0, si) + tag + html.substring(si)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  块级包裹（选区先扩到行/块边界）
    // ══════════════════════════════════════════════════════════════════════

    /** 块级命令：把选区扩到整行/整块，再包标签。 */
    private fun wrapBlock(html: String, s: Int, e: Int, open: String, close: String): String {
        val si = htmlStartOfChar(html, s)
        val ei = htmlEndOfChar(html, e)
        val bs = blockStart(html, si)
        val be = blockEnd(html, ei)
        if (be <= bs) return html
        return html.substring(0, bs) + open + html.substring(bs, be) + close + html.substring(be)
    }

    /** 退格缩进：去掉包住当前块的那一对 `<DIV class=indent>`；没有则原样返回。 */
    private fun outdent(html: String, s: Int, e: Int): String {
        val si = htmlStartOfChar(html, s)
        val ei = htmlEndOfChar(html, e)
        val openTag = "<DIV class=indent>"
        val openAt = html.lastIndexOf(openTag, (si - 1).coerceAtLeast(0))
        if (openAt < 0) return html
        val closeAt = html.indexOf("</DIV>", ei)
        if (closeAt < 0) return html
        // 只移除这一对，中间内容原样保留
        return html.substring(0, openAt) +
            html.substring(openAt + openTag.length, closeAt) +
            html.substring(closeAt + "</DIV>".length)
    }

    private val BLOCK_CLOSE_RE = Regex(
        """</(?:p|div|li|ul|ol|h[1-6]|table|tr|td|th|blockquote)\s*>""",
        RegexOption.IGNORE_CASE
    )

    private val BLOCK_OPEN_RE = Regex(
        """<(?:p|div|ul|ol|li|h[1-6]|table|tr|td|th|blockquote|br|hr)\b[^>]*>""",
        RegexOption.IGNORE_CASE
    )

    /**
     * 块起点 = 以下三者中最后一个（都不存在则 0）：
     *   · 最近一个换行之后（`\r\n` / `\n` / `\r`）；
     *   · 最近一个**块级闭标签** / `<BR>` / `<HR>` 之后；
     *   · 最近一个**块级开标签**之后（`<P>` / `<DIV>` / `<Hn>` …）。
     * 结果一定 <= [si]。
     */
    private fun blockStart(html: String, si: Int): Int {
        var base = 0
        val nl = maxOf(
            html.lastIndexOf("\r\n", si - 1),
            html.lastIndexOf('\n', si - 1),
            html.lastIndexOf('\r', si - 1)
        )
        if (nl >= 0) base = nl + if (html.startsWith("\r\n", nl)) 2 else 1

        for (m in BLOCK_CLOSE_RE.findAll(html)) {
            val end = m.range.last + 1
            if (end > si) break
            if (end > base) base = end
        }
        var lastOpenEnd = -1
        for (m in BLOCK_OPEN_RE.findAll(html)) {
            val end = m.range.last + 1
            if (end > si) break
            lastOpenEnd = end
        }
        if (lastOpenEnd > base) base = lastOpenEnd
        return base.coerceAtMost(si)
    }

    /** 块终点 = 以下三者中最早（都不存在则 `html.length`）：换行处 / 下一个块级开标签 / 下一个块级闭标签。 */
    private fun blockEnd(html: String, ei: Int): Int {
        var end = html.length
        val cr = html.indexOf('\r', ei)
        val lf = html.indexOf('\n', ei)
        val nl = listOf(cr, lf).filter { it >= 0 }.minOrNull()
        if (nl != null) end = nl
        BLOCK_OPEN_RE.find(html, ei)?.let { if (it.range.first < end) end = it.range.first }
        BLOCK_CLOSE_RE.find(html, ei)?.let { if (it.range.first < end) end = it.range.first }
        return end.coerceAtLeast(ei)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  清除格式 / 去掉指定标签
    // ══════════════════════════════════════════════════════════════════════

    /** 行内标签集：清除格式时，选区两端紧贴这些标签也一起清掉（不碰块级标签）。 */
    private val INLINE_TAGS = setOf(
        "b", "strong", "i", "em", "u", "ins", "s", "strike", "del", "sub", "sup",
        "span", "font", "a", "code", "kbd", "samp", "tt", "cite", "var", "dfn", "small", "big", "mark"
    )

    /**
     * CLEAR_FORMAT：去掉区间内的所有标签。
     *
     * 规则（写成可验证的确定性行为）：
     *   1. 区间两端各向外吃掉**紧贴的**行内标签（`<B>选中</B>` 的 `<B>`/`</B>` 都算区间内）；
     *   2. 只删除**整对都在区间内**的标签对，以及完全落在区间内的单标签（`<BR>` 等）；
     *   3. 跨越区间边界、只删一半会破坏嵌套的标签**保留**（宁可少删，不制造坏 HTML）。
     */
    private fun clearFormat(html: String, s: Int, e: Int): String {
        var si = htmlStartOfChar(html, s)
        var ei = htmlEndOfChar(html, e)
        if (ei <= si) return html
        while (true) {
            val prev = inlineTagEndingAt(html, si) ?: break
            if (prev.second !in INLINE_TAGS) break
            si = prev.first
        }
        while (true) {
            val next = inlineTagStartingAt(html, ei) ?: break
            if (next.second !in INLINE_TAGS) break
            ei = next.first
        }
        return removeTagsIn(html, si, ei, null)
    }

    /** REMOVE_SPAN：与 CLEAR_FORMAT 同规则，但只处理指定标签名（默认 span）。 */
    private fun removeTags(html: String, s: Int, e: Int, names: Set<String>): String {
        var si = htmlStartOfChar(html, s)
        var ei = htmlEndOfChar(html, e)
        if (ei <= si) return html
        while (true) {
            val prev = inlineTagEndingAt(html, si) ?: break
            if (prev.second !in names) break
            si = prev.first
        }
        while (true) {
            val next = inlineTagStartingAt(html, ei) ?: break
            if (next.second !in names) break
            ei = next.first
        }
        return removeTagsIn(html, si, ei, names)
    }

    /** 若 `at` 之前紧挨着一个标签，返回 (标签起始下标, 标签名)；否则 null。 */
    private fun inlineTagEndingAt(html: String, at: Int): Pair<Int, String>? {
        if (at <= 0 || at > html.length) return null
        if (html[at - 1] != '>') return null
        val lt = html.lastIndexOf('<', at - 2)
        if (lt < 0) return null
        val name = tagNameOf(html, lt, at)
        return if (name.isEmpty()) null else lt to name
    }

    /** 若 `at` 处紧接着一个标签，返回 (标签之后的边界下标, 标签名)；否则 null。 */
    private fun inlineTagStartingAt(html: String, at: Int): Pair<Int, String>? {
        if (at < 0 || at >= html.length || html[at] != '<') return null
        val gt = html.indexOf('>', at)
        if (gt <= at) return null
        val name = tagNameOf(html, at, gt + 1)
        return if (name.isEmpty()) null else (gt + 1) to name
    }

    /** 从 `<` 到（不含）`to` 之间取标签名（小写）；不是标签返回 ""。 */
    private fun tagNameOf(html: String, lt: Int, to: Int): String {
        if (lt < 0 || lt >= html.length || html[lt] != '<') return ""
        var i = lt + 1
        if (i < to && html[i] == '/') i++
        val start = i
        while (i < to && (html[i].isLetterOrDigit() || html[i] == ':')) i++
        return if (i == start) "" else html.substring(start, i).lowercase()
    }

    /**
     * 删除 `[si, ei)` 内**整对**的标签（`names = null` 时所有标签）。
     * 配对用栈：只有开闭标签都在区间内的那一对才删。
     */
    private fun removeTagsIn(html: String, si: Int, ei: Int, names: Set<String>?): String {
        if (ei <= si) return html

        data class Tok(val start: Int, val end: Int, val name: String, val closing: Boolean, val selfClosing: Boolean)

        val toks = ArrayList<Tok>()
        var i = si
        while (i < ei) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0 && j + 1 <= ei) {
                    val raw = html.substring(i + 1, j).trim()
                    val closing = raw.startsWith("/")
                    val body = if (closing) raw.substring(1).trim() else raw
                    val name = body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
                    val selfClosing = body.endsWith("/") || name in setOf("br", "hr", "img", "wbr")
                    if (name.isNotEmpty() && (names == null || name in names)) {
                        toks.add(Tok(i, j + 1, name, closing, selfClosing))
                    }
                    i = j + 1
                    continue
                }
            }
            i += Character.charCount(html.codePointAt(i))
        }
        if (toks.isEmpty()) return html

        // 栈配对（同名标签）
        val drop = BooleanArray(toks.size)
        val stack = ArrayList<Int>()
        for ((k, t) in toks.withIndex()) {
            if (t.selfClosing) {
                drop[k] = true
            } else if (!t.closing) {
                stack.add(k)
            } else {
                // 从栈顶找第一个同名开标签
                var pick = -1
                for (x in stack.indices.reversed()) {
                    if (toks[stack[x]].name == t.name) {
                        pick = stack[x]
                        stack.removeAt(x)
                        break
                    }
                }
                if (pick >= 0) {
                    drop[pick] = true
                    drop[k] = true
                }
                // 找不到开标签 = 孤立闭标签：不删（可能跨区间，删了反而坏）
            }
        }
        // 未闭合的开标签：如果它后面没有任何闭标签，删掉是安全的
        for (k in stack) drop[k] = true

        val sb = StringBuilder(html.length)
        sb.append(html, 0, si)
        var cursor = si
        for ((k, t) in toks.withIndex()) {
            if (!drop[k]) continue
            if (t.start > cursor) sb.append(html, cursor, t.start)
            cursor = t.end
        }
        if (cursor < html.length) sb.append(html, cursor, html.length)
        return sb.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  大小写转换（只改可见字符，标签原样）
    // ══════════════════════════════════════════════════════════════════════

    private fun mapTextInRange(html: String, s: Int, e: Int, f: (String) -> String): String {
        val si = htmlStartOfChar(html, s)
        val ei = htmlEndOfChar(html, e)
        if (ei <= si) return html
        val sb = StringBuilder(html.length + 16)
        sb.append(html, 0, si)
        var i = si
        var textStart = si
        fun flush(upto: Int) {
            if (upto > textStart) sb.append(f(html.substring(textStart, upto)))
        }
        while (i < ei) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    flush(i)
                    sb.append(html, i, j + 1)
                    i = j + 1
                    textStart = i
                    continue
                }
            }
            i += Character.charCount(html.codePointAt(i))
        }
        flush(ei)
        sb.append(html, ei, html.length)
        return sb.toString()
    }

    /** 句子大小写：句首字母大写，其余小写；句末标点保持。 */
    private fun sentenceCase(s: String): String {
        if (s.isEmpty()) return s
        val out = StringBuilder(s.length)
        var startOfSentence = true
        for (c in s) {
            when {
                startOfSentence && c.isLetter() -> {
                    out.append(c.uppercaseChar())
                    startOfSentence = false
                }
                c == '.' || c == '!' || c == '?' || c == '\n' || c == '\r' || c == '。' || c == '！' || c == '？' -> {
                    out.append(c)
                    startOfSentence = true
                }
                else -> out.append(c.lowercaseChar())
            }
        }
        return out.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  小工具
    // ══════════════════════════════════════════════════════════════════════

    /** 颜色值白名单：`#rgb` / `#rrggbb` / `#rrggbbaa` / 纯字母颜色名。防注入。 */
    private fun validColor(v: String): String? {
        val t = v.trim()
        if (t.isEmpty()) return null
        if (Regex("^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$").matches(t)) return t
        if (Regex("^[a-zA-Z]{3,20}$").matches(t)) return t
        return null
    }

    /** 属性值转义（引号 / 尖括号 / &）。 */
    private fun safeAttr(v: String): String = escapeAttr(v)
}

/**
 * [Formatter] 的默认实现：读 [reader] 里该槽位的正文，套 [FormatEngine]，返回新 HTML。
 *
 * **只算不写**：落盘由调用方走 `CollectionWriter.transaction { putBody(slot, html) }`
 * （`putBody` 会自动同步 `elements/<slot>.HTM`，阶段 2 已实现）。
 */
class HtmlFormatter(private val reader: CollectionReader) : Formatter {

    override fun apply(req: FormatRequest): String? {
        if (req.slot < 1) return null
        val body = runCatching { reader.body(req.slot) }.getOrNull() ?: return null
        if (body.isEmpty()) return null
        return FormatEngine.apply(body, req.startChar, req.endChar, req.command, req.argument)
    }

    override fun hasSpan(html: String, cssClass: String): Boolean =
        FormatEngine.hasSpan(html, cssClass)
}

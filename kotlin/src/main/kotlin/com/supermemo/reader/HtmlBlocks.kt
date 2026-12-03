package com.supermemo.reader

import com.supermemo.core.FormatCommand
import com.supermemo.engine.Extractor
import com.supermemo.engine.FormatEngine

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  块级所见即所得模型（N 模块 · 阅读器编辑）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么不是「一个 BasicTextField 模拟阅读器」：
 *   SuperMemo 的正文（Text 注册表成员）是一段 HTML 片段，段落之间用 CRLF 分隔，
 *   段内可能有 `<B>/<I>/<U>/<SPAN class=extract>/<A HREF>` 这类行内标记。
 *   本文件把它解析成**块**（段落 / 标题 / 引用 / 列表 / 代码 / 图片 / 分隔线 / 只读原文），
 *   每块保留自己的**原文片段**（含包装标签）与行内标记；编辑只重写被改的块，未改的块
 *   字节原样输出。因此「编辑 → 序列化 → 重读」对没碰过的块是**字节级恒等**的。
 *
 * 三层模型：
 *
 *   1. [InlineText]  —— 行内：解码后的纯文本 + [Mark] 区间（粗体/斜体/高亮/链接/…）。
 *                      编辑时按「公共前缀/后缀」把区间平移（见 [InlineText.edit]），
 *                      因此逐键输入不会丢格式，也不需要重建 HTML。
 *
 *   2. [Block]       —— 块：[BlockKind] + 行内内容 + 包装标签（[BlockStyle]）+ 原文 + 前置分隔符。
 *                      块级增删/移动/改类型/拆分/合并都在这里做（纯函数）。
 *
 *   3. [HtmlDoc]     —— 整篇：块序列 + 首尾原文 + 默认样式；[HtmlDoc.serialize] 拼回正文 HTML；
 *                      [HtmlDoc.protocolOf] / [HtmlDoc.locateProtocol] 把块坐标与
 *                      **Extractor 协议偏移**（`stripTags` 之后的 Unicode 码点）互相换算，
 *                      阅读点、Extract/Cloze 全部走这套坐标。
 *
 * 偏移口径（全篇统一，别混）：
 *   · UI / Compose / 本文件的 `text` 下标：**UTF-16 char index**（Kotlin String 自然下标）。
 *   · 对外（`core/Selection`、阅读点、Extractor）：**Unicode 码点**，相对 `Extractor.stripTags(body)`。
 *   · 块内「文本下标 ↔ 协议偏移」通过**原文 HTML 下标**中转（[RenderedMap]）：
 *     `textIndex → htmlIndex`（解码实体 / 折叠 CRLF / 跳过标签）`→ Extractor.rawCharOffsetOfHtmlIndex`。
 *     这是本文件里唯一与 Extractor 口径同源的路径。
 *
 * 已知降级（报告「已知限制」有完整清单）：
 *   · 含块级子元素的 `DIV` / `TABLE` / 未知容器 → [BlockKind.RAW]：原文照存、只读显示；
 *     用户显式点「转成段落」才会丢标签（不静默丢数据）。
 *   · 行内未知标签 → [MarkKind.RAW] 标记（原文照存，随文本平移）。
 *   · 未改动的块：`raw` 原样输出（字节级保真）；改动过的块按规范形态重写。
 */

// ═══════════════════════════════════════════════════════════════════════════
//  1. 行内模型
// ═══════════════════════════════════════════════════════════════════════════

/** 行内标记类别。除 [RAW]/[IMAGE] 外都有规范的开闭标签。 */
enum class MarkKind {
    BOLD, ITALIC, UNDERLINE, STRIKE, CODE, SUP, SUB,
    HIGHLIGHT, EXTRACT, LINK, COLOR, RAW, IMAGE
}

/**
 * 一段行内标记（区间是**解码文本**的 UTF-16 下标，左闭右开）。
 *
 * @param arg LINK 的 href；COLOR 的 `style` 文本；RAW 的 `open\u0001close`；IMAGE 的完整标签原文
 */
data class Mark(
    val kind: MarkKind,
    val start: Int,
    val end: Int,
    val arg: String = ""
) {
    init {
        require(start <= end) { "mark start > end: $start > $end ($kind)" }
    }

    val isZeroWidth: Boolean get() = start == end

    fun shifted(delta: Int): Mark = copy(start = start + delta, end = end + delta)
}

/**
 * 一块的行内内容：解码文本 + 标记。
 *
 * 不变式（[normalize] 保证）：区间夹在 `[0, text.length]`、按 (start, end, kind) 排序、
 * 同 kind+arg 的重叠/相邻区间已合并。
 */
data class InlineText(
    val text: String = "",
    val marks: List<Mark> = emptyList()
) {
    val isEmpty: Boolean get() = text.isEmpty()

    /** 夹取 + 排序 + 合并同 kind+arg（UI 与序列化器都直接用）。 */
    fun normalize(): InlineText {
        if (marks.isEmpty()) return this
        val clamped = ArrayList<Mark>(marks.size)
        for (m in marks) {
            val s = m.start.coerceIn(0, text.length)
            val e = m.end.coerceIn(0, text.length)
            if (e < s) continue
            if (m.isZeroWidth) {
                if (m.kind == MarkKind.IMAGE) clamped.add(m.copy(start = s, end = s))
                continue
            }
            clamped.add(m.copy(start = s, end = e))
        }
        clamped.sortWith(compareBy({ it.start }, { it.end }, { it.kind.ordinal }, { it.arg }))
        val merged = ArrayList<Mark>(clamped.size)
        for (m in clamped) {
            val last = merged.lastOrNull()
            if (last != null && last.kind == m.kind && last.arg == m.arg &&
                m.start <= last.end && last.start <= m.start && last.end <= m.end
            ) {
                merged[merged.size - 1] = last.copy(end = m.end)
            } else {
                merged.add(m)
            }
        }
        return InlineText(text, merged)
    }

    /** 文本被整体替换为新串（输入法 / 粘贴 / 删除通用）：按公共前后缀平移标记。 */
    fun edit(newText: String): InlineText {
        if (newText == text) return this
        if (text.isEmpty()) {
            return InlineText(newText, marks.map {
                val p = if (it.isZeroWidth) it.start.coerceIn(0, newText.length) else 0
                it.copy(start = p, end = p)
            }).normalize()
        }
        val old = text
        val maxCommon = minOf(old.length, newText.length)
        var prefix = 0
        while (prefix < maxCommon && old[prefix] == newText[prefix]) prefix++
        var suffix = 0
        while (suffix < maxCommon - prefix &&
            old[old.length - 1 - suffix] == newText[newText.length - 1 - suffix]
        ) suffix++

        val oldMidEnd = old.length - suffix          // 被替换区间 [prefix, oldMidEnd)
        val inserted = newText.length - prefix - suffix
        val delta = newText.length - old.length

        val out = ArrayList<Mark>(marks.size)
        for (m in marks) {
            if (m.isZeroWidth) {
                val pos = when {
                    m.start <= prefix -> m.start
                    m.start >= oldMidEnd -> m.start + delta
                    else -> prefix
                }.coerceIn(0, newText.length)
                out.add(m.copy(start = pos, end = pos))
                continue
            }
            val s: Int
            val e: Int
            if (m.end <= prefix) {
                s = m.start; e = m.end
            } else if (m.start >= oldMidEnd) {
                s = m.start + delta; e = m.end + delta
            } else {
                s = if (m.start <= prefix) m.start else prefix
                e = if (m.end >= oldMidEnd) m.end + delta else prefix + inserted
            }
            val cs = s.coerceIn(0, newText.length)
            val ce = e.coerceIn(0, newText.length)
            if (ce > cs) out.add(m.copy(start = cs, end = ce))
        }
        return InlineText(newText, out)
    }

    /** 加一段标记（同 kind+arg 的重叠会被 [normalize] 合并）。 */
    fun withMark(kind: MarkKind, start: Int, end: Int, arg: String = ""): InlineText {
        val s = start.coerceIn(0, text.length)
        val e = end.coerceIn(0, text.length)
        if (e < s) return this
        if (e == s && kind != MarkKind.IMAGE) return this
        return InlineText(text, marks + Mark(kind, s, e, arg)).normalize()
    }

    /** 去掉 `[start, end)` 内的某类标记（支持把跨界标记切成两段）。 */
    fun withoutMark(kind: MarkKind, start: Int, end: Int, arg: String? = null): InlineText {
        if (marks.isEmpty()) return this
        val s = start.coerceIn(0, text.length)
        val e = end.coerceIn(0, text.length)
        if (e <= s) return this
        val out = ArrayList<Mark>(marks.size + 2)
        for (m in marks) {
            if (m.kind != kind) { out.add(m); continue }
            if (arg != null && m.arg != arg) { out.add(m); continue }
            if (m.end <= s || m.start >= e) { out.add(m); continue }
            if (m.start < s) out.add(m.copy(end = s))
            if (m.end > e) out.add(m.copy(start = e))
        }
        return InlineText(text, out)
    }

    /** 选择区间是否已被 kind+arg 完全覆盖。 */
    fun covers(kind: MarkKind, start: Int, end: Int, arg: String? = null): Boolean {
        if (end <= start) return false
        val covered = BooleanArray(end - start)
        for (m in marks) {
            if (m.kind != kind) continue
            if (arg != null && m.arg != arg) continue
            val s = maxOf(m.start, start)
            val e = minOf(m.end, end)
            for (i in s until e) covered[i - start] = true
        }
        return covered.all { it }
    }

    fun marksOf(kind: MarkKind): List<Mark> = marks.filter { it.kind == kind }

    fun firstMarkCovering(index: Int, kind: MarkKind? = null): Mark? =
        marks.firstOrNull { (kind == null || it.kind == kind) && index >= it.start && index < it.end }

    override fun toString(): String = "InlineText(len=${text.length}, marks=${marks.size})"
}

/** 把 [inline] 在 [caret]（UTF-16）处切成左右两半，标记按区间裁剪。 */
fun splitInline(inline: InlineText, caret: Int): Pair<InlineText, InlineText> {
    val c = caret.coerceIn(0, inline.text.length)
    val leftText = inline.text.substring(0, c)
    val rightText = inline.text.substring(c)
    val left = ArrayList<Mark>()
    val right = ArrayList<Mark>()
    for (m in inline.marks) {
        if (m.isZeroWidth) {
            val p = m.start.coerceIn(0, inline.text.length)
            if (p <= c) left.add(m.copy(start = p, end = p))
            else right.add(m.copy(start = p - c, end = p - c))
            continue
        }
        val s = m.start
        val e = m.end
        if (e <= c) left.add(m)
        else if (s >= c) right.add(m.copy(start = s - c, end = e - c))
        else {
            if (c > s) left.add(m.copy(start = s, end = c))
            if (e > c) right.add(m.copy(start = 0, end = e - c))
        }
    }
    return InlineText(leftText, left).normalize() to InlineText(rightText, right).normalize()
}

/** 拼接两段行内内容（后段标记整体右移）。 */
fun concatInline(a: InlineText, b: InlineText): InlineText {
    if (b.text.isEmpty()) return a
    if (a.text.isEmpty()) return b
    return InlineText(a.text + b.text, a.marks + b.marks.map { it.shifted(a.text.length) }).normalize()
}

/** 取 `[start, end)` 的行内内容（供复制等）。 */
fun sliceInline(inline: InlineText, start: Int, end: Int): InlineText {
    val s = start.coerceIn(0, inline.text.length)
    val e = end.coerceIn(0, inline.text.length)
    if (e <= s) return InlineText("")
    val txt = inline.text.substring(s, e)
    val out = ArrayList<Mark>()
    for (m in inline.marks) {
        if (m.isZeroWidth) {
            if (m.start in s until e) out.add(m.copy(start = m.start - s, end = m.start - s))
            continue
        }
        val ms = maxOf(m.start, s)
        val me = minOf(m.end, e)
        if (me > ms) out.add(m.copy(start = ms - s, end = me - s))
    }
    return InlineText(txt, out).normalize()
}

// ═══════════════════════════════════════════════════════════════════════════
//  2. 实体解码 / 文本转义
// ═══════════════════════════════════════════════════════════════════════════

/** 常用命名实体（与 `HtmlText` 的表同一子集；未知实体原样保留）。 */
internal val INLINE_NAMED_ENTITIES: Map<String, String> = buildMap {
    put("amp", "&"); put("lt", "<"); put("gt", ">"); put("quot", "\"")
    put("apos", "'"); put("nbsp", "\u00A0"); put("ensp", "\u2002"); put("emsp", "\u2003")
    put("thinsp", "\u2009"); put("zwnj", "\u200C"); put("zwj", "\u200D")
    put("ndash", "\u2013"); put("mdash", "\u2014"); put("hellip", "\u2026")
    put("lsquo", "\u2018"); put("rsquo", "\u2019"); put("ldquo", "\u201C"); put("rdquo", "\u201D")
    put("bull", "\u2022"); put("middot", "\u00B7"); put("copy", "\u00A9"); put("reg", "\u00AE")
    put("trade", "\u2122"); put("deg", "\u00B0"); put("plusmn", "\u00B1"); put("times", "\u00D7")
    put("divide", "\u00F7"); put("laquo", "\u00AB"); put("raquo", "\u00BB"); put("sect", "\u00A7")
    put("para", "\u00B6"); put("euro", "\u20AC"); put("pound", "\u00A3"); put("yen", "\u00A5")
    put("cent", "\u00A2"); put("frac12", "\u00BD"); put("frac14", "\u00BC"); put("frac34", "\u00BE")
    put("sup1", "\u00B9"); put("sup2", "\u00B2"); put("sup3", "\u00B3"); put("micro", "\u00B5")
    put("auml", "\u00E4"); put("ouml", "\u00F6"); put("uuml", "\u00FC"); put("szlig", "\u00DF")
    put("eacute", "\u00E9"); put("egrave", "\u00E8"); put("agrave", "\u00E0"); put("ccedil", "\u00E7")
}

/** 解码一个 `&…;` 实体（[body] 是 `&` 与 `;` 之间的部分）。无法识别返回 null。 */
fun decodeHtmlEntity(body: String): String? {
    if (body.isEmpty()) return null
    if (body[0] == '#') {
        return try {
            val cp = if (body.length > 1 && (body[1] == 'x' || body[1] == 'X')) {
                body.substring(2).toInt(16)
            } else {
                body.substring(1).toInt()
            }
            if (cp in 0..0x10FFFF && (cp < 0xD800 || cp > 0xDFFF)) String(Character.toChars(cp)) else null
        } catch (_: NumberFormatException) {
            null
        }
    }
    return INLINE_NAMED_ENTITIES[body.lowercase()]
}

/**
 * 正文文本 → 可写回 HTML 的文本。
 *
 * 只转义**必须**转义的字符，尽量保住原文字节（SuperMemo 的正文多是半纯文本，
 * 把 `&`/`>` 全转义会改变 Extractor 的可见字符数，进而让旧阅读点 / 摘录标记偏移）：
 *   · `<` 一律 → `&lt;`（否则读回来会被当成标签）；
 *   · `&` 只在其后看起来是一个**会被解码的实体**时才转义；
 *   · `>` 不转义（渲染口径把它当普通文本）。
 */
fun escapeBareText(s: String): String {
    if (s.isEmpty()) return s
    val sb = StringBuilder(s.length + 8)
    for (i in s.indices) sb.append(escapedCharAt(s, i))
    return sb.toString()
}

/** 转义 [s] 第 [i] 个字符（`&` 的判定要看后文，所以需要整串上下文）。 */
internal fun escapedCharAt(s: String, i: Int): String {
    val c = s[i]
    return when (c) {
        '<' -> "&lt;"
        '&' -> {
            val semi = s.indexOf(';', i + 1)
            if (semi in (i + 2)..(i + 12) && looksLikeDecodableEntity(s, i + 1, semi)) "&amp;" else "&"
        }
        else -> c.toString()
    }
}

private fun looksLikeDecodableEntity(s: String, from: Int, semi: Int): Boolean {
    if (from >= semi) return false
    val body = s.substring(from, semi)
    if (body[0] == '#') return decodeHtmlEntity(body) != null
    return INLINE_NAMED_ENTITIES[body.lowercase()] != null
}

/** 代码块（`<PRE>` 内）用完整转义。 */
internal fun escapeCodeText(s: String): String = buildString(s.length + 8) {
    for (c in s) {
        when (c) {
            '&' -> append("&amp;")
            '<' -> append("&lt;")
            '>' -> append("&gt;")
            else -> append(c)
        }
    }
}

/** 属性值转义。 */
fun escapeAttrValue(v: String): String =
    v.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;").replace(">", "&gt;")

// ═══════════════════════════════════════════════════════════════════════════
//  3. 行内 HTML ↔ InlineText
// ═══════════════════════════════════════════════════════════════════════════

private fun inlineKindOf(name: String): MarkKind = when (name) {
    "b", "strong" -> MarkKind.BOLD
    "i", "em", "cite", "var", "dfn" -> MarkKind.ITALIC
    "u", "ins" -> MarkKind.UNDERLINE
    "s", "strike", "del" -> MarkKind.STRIKE
    "code", "kbd", "samp", "tt" -> MarkKind.CODE
    "sub" -> MarkKind.SUB
    "sup" -> MarkKind.SUP
    "mark" -> MarkKind.HIGHLIGHT
    "a" -> MarkKind.LINK
    else -> MarkKind.RAW
}

/** 解析一段**行内** HTML 片段 → [InlineText]。 */
fun parseInlineHtml(html: String): InlineText {
    if (html.isEmpty()) return InlineText("")
    val text = StringBuilder(html.length)
    val marks = ArrayList<Mark>()

    class Frame(
        val name: String,
        val kind: MarkKind,
        val open: String,
        val close: String,
        val arg: String,
        val start: Int
    ) {
        /** 匹配到的闭标签原文（保留原始大小写）；未匹配到就是 null → 用规范形态 */
        var closeRaw: String? = null
    }

    val stack = ArrayList<Frame>()

    fun closeFrame(f: Frame) {
        val arg = if (f.kind == MarkKind.RAW) {
            f.open + "\u0001" + (f.closeRaw ?: f.close)
        } else {
            f.arg
        }
        if (text.length > f.start) marks.add(Mark(f.kind, f.start, text.length, arg))
    }

    fun closeTop(name: String, rawCloseTag: String) {
        for (k in stack.indices.reversed()) {
            if (stack[k].name == name) {
                while (stack.size > k) {
                    val f = stack.removeAt(stack.size - 1)
                    if (stack.size == k) f.closeRaw = rawCloseTag
                    closeFrame(f)
                }
                return
            }
        }
    }

    var i = 0
    while (i < html.length) {
        val c = html[i]
        if (c == '<') {
            if (html.startsWith("<!--", i)) {
                val e = html.indexOf("-->", i + 4)
                i = if (e < 0) html.length else e + 3
                continue
            }
            if (html.startsWith("<![CDATA[", i)) {
                val e = html.indexOf("]]>", i + 9)
                i = if (e < 0) html.length else e + 3
                continue
            }
            if (html.startsWith("<!", i) || html.startsWith("<?", i)) {
                val e = html.indexOf('>', i + 2)
                i = if (e < 0) html.length else e + 1
                continue
            }
            val te = findTagEnd(html, i)
            if (te < 0) { text.append('<'); i++; continue }
            val rawTag = html.substring(i, te + 1)
            val bodyRaw = html.substring(i + 1, te).trim()
            if (bodyRaw.isEmpty()) { i = te + 1; continue }

            val closing = bodyRaw.startsWith("/")
            val body = if (closing) bodyRaw.substring(1).trim() else bodyRaw
            val name = body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
            if (name.isEmpty()) { i = te + 1; continue }

            if (closing) {
                closeTop(name, rawTag)
                i = te + 1
                continue
            }

            val selfClosing = body.trimEnd().endsWith("/") || name in SELF_CLOSING
            when (name) {
                "br" -> { text.append('\n'); i = te + 1; continue }
                "wbr" -> { i = te + 1; continue }
                "hr", "img" -> {
                    marks.add(Mark(MarkKind.IMAGE, text.length, text.length, rawTag))
                    i = te + 1
                    continue
                }
                "script", "style", "head", "title", "noscript", "template" -> {
                    val close = indexOfIgnoreCase(html, "</$name", te + 1)
                    if (close < 0) { i = html.length; continue }
                    val gt = html.indexOf('>', close)
                    i = if (gt < 0) html.length else gt + 1
                    continue
                }
            }

            var kind = inlineKindOf(name)
            var arg = ""
            var openTag = rawTag
            var closeTag = "</$name>"
            if (name == "span") {
                val cls = attributeOf(bodyRaw, "class")
                val style = attributeOf(bodyRaw, "style")
                if (cls != null && hasClassToken(cls, FormatEngine.HIGHLIGHT_CLASS)) {
                    kind = MarkKind.HIGHLIGHT
                    openTag = "<SPAN class=${FormatEngine.HIGHLIGHT_CLASS}>"
                    closeTag = "</SPAN>"
                } else if (cls != null && hasClassToken(cls, Extractor.EXTRACT_CLASS)) {
                    kind = MarkKind.EXTRACT
                    openTag = "<SPAN class=${Extractor.EXTRACT_CLASS}>"
                    closeTag = "</SPAN>"
                } else if (style != null && style.isNotBlank()) {
                    kind = MarkKind.COLOR
                    arg = style.trim()
                } else {
                    kind = MarkKind.RAW
                }
            }
            if (name == "a") {
                arg = attributeOf(bodyRaw, "href") ?: ""
            }
            if (selfClosing) {
                marks.add(Mark(MarkKind.IMAGE, text.length, text.length, rawTag))
                i = te + 1
                continue
            }
            stack.add(Frame(name, kind, openTag, closeTag, arg, text.length))
            i = te + 1
            continue
        }

        if (c == '&') {
            val semi = html.indexOf(';', i + 1)
            if (semi in (i + 2)..(i + 12)) {
                val decoded = decodeHtmlEntity(html.substring(i + 1, semi))
                if (decoded != null) {
                    text.append(decoded)
                    i = semi + 1
                    continue
                }
            }
            text.append('&')
            i++
            continue
        }

        if (c == '\r') {
            text.append('\n')
            i += if (i + 1 < html.length && html[i + 1] == '\n') 2 else 1
            continue
        }
        text.append(c)
        i++
    }

    while (stack.isNotEmpty()) closeFrame(stack.removeAt(stack.size - 1))
    return InlineText(text.toString(), marks).normalize()
}

private fun markOpen(m: Mark): String = when (m.kind) {
    MarkKind.BOLD -> "<B>"
    MarkKind.ITALIC -> "<I>"
    MarkKind.UNDERLINE -> "<U>"
    MarkKind.STRIKE -> "<S>"
    MarkKind.CODE -> "<CODE>"
    MarkKind.SUP -> "<SUP>"
    MarkKind.SUB -> "<SUB>"
    MarkKind.HIGHLIGHT -> "<SPAN class=${FormatEngine.HIGHLIGHT_CLASS}>"
    MarkKind.EXTRACT -> "<SPAN class=${Extractor.EXTRACT_CLASS}>"
    MarkKind.LINK -> "<A HREF=\"${escapeAttrValue(m.arg)}\">"
    MarkKind.COLOR -> "<SPAN style=\"${escapeAttrValue(m.arg)}\">"
    MarkKind.RAW -> m.arg.substringBefore('\u0001')
    MarkKind.IMAGE -> m.arg
}

private fun markClose(m: Mark): String = when (m.kind) {
    MarkKind.BOLD -> "</B>"
    MarkKind.ITALIC -> "</I>"
    MarkKind.UNDERLINE -> "</U>"
    MarkKind.STRIKE -> "</S>"
    MarkKind.CODE -> "</CODE>"
    MarkKind.SUP -> "</SUP>"
    MarkKind.SUB -> "</SUB>"
    MarkKind.HIGHLIGHT, MarkKind.EXTRACT, MarkKind.COLOR -> "</SPAN>"
    MarkKind.LINK -> "</A>"
    MarkKind.RAW -> m.arg.substringAfter('\u0001', "")
    MarkKind.IMAGE -> ""
}

/**
 * 行内内容 → HTML。
 *
 * @param newlineAs 文本里的 `'\n'` 输出成什么：无包装的段落用 `"\r\n"`（换行/新段落），
 *                  带包装标签的块用 `"<BR>"`（保持块内换行）
 */
fun serializeInlineHtml(inline: InlineText, newlineAs: String = "<BR>"): String {
    val norm = inline.normalize()
    val t = norm.text
    val active = norm.marks.filter { it.end > it.start || it.isZeroWidth }
    if (t.isEmpty() && active.none { it.isZeroWidth }) return ""
    if (active.isEmpty() && !t.contains('<') && !t.contains('&') && !t.contains('\n')) return t

    fun coveringAt(pos: Int): List<Mark> = active.filter { m ->
        if (m.isZeroWidth) m.start == pos else pos >= m.start && pos < m.end
    }.sortedWith(compareBy({ it.start }, { -it.end }, { it.kind.ordinal }, { it.arg }))

    val sb = StringBuilder(t.length + 32)
    val stack = ArrayList<Mark>()
    var pos = 0
    while (true) {
        val want = coveringAt(pos)
        var common = 0
        while (common < stack.size && common < want.size &&
            stack[common].kind == want[common].kind &&
            stack[common].start == want[common].start &&
            stack[common].end == want[common].end &&
            stack[common].arg == want[common].arg
        ) common++
        while (stack.size > common) {
            val m = stack.removeAt(stack.size - 1)
            sb.append(markClose(m))
        }
        for (k in common until want.size) {
            val m = want[k]
            sb.append(markOpen(m))
            if (!m.isZeroWidth) stack.add(m)
        }
        if (pos >= t.length) break
        val c = t[pos]
        if (c == '\n') sb.append(newlineAs) else sb.append(escapedCharAt(t, pos))
        pos++
    }
    return sb.toString()
}

// ═══════════════════════════════════════════════════════════════════════════
//  4. 块模型
// ═══════════════════════════════════════════════════════════════════════════

enum class BlockKind { PARAGRAPH, HEADING, QUOTE, LIST, CODE, IMAGE, HR, RAW }

/** 块的包装标签（原文原样；新块用规范形态）。 */
data class BlockStyle(val open: String = "", val close: String = "") {
    val isPlain: Boolean get() = open.isEmpty()
}

/**
 * 一个块。
 *
 * @property raw 原文片段（含包装标签）；未改动时原样输出，保证字节级往返
 * @property sepBefore 与上一块之间的原文分隔符（通常 `"\r\n"`）；首块时属于文档前导
 * @property dirty 是否被改过（改过的块按 [inline]/[items] 重新生成 HTML）
 */
data class Block(
    val id: Int,
    val kind: BlockKind,
    val inline: InlineText = InlineText(""),
    val level: Int = 0,
    val ordered: Boolean = false,
    val items: List<InlineText> = emptyList(),
    val attrs: Map<String, String> = emptyMap(),
    val raw: String = "",
    val sepBefore: String = "",
    val dirty: Boolean = false,
    val style: BlockStyle = BlockStyle()
) {
    val text: String
        get() = if (kind == BlockKind.LIST) items.joinToString("\n") { it.text } else inline.text

    val isEditable: Boolean get() = kind != BlockKind.RAW

    /** 只读块（RAW）的可见文本。 */
    fun rawText(): String = if (kind == BlockKind.RAW) stripTags(raw) else text
}

/** 一块的「渲染形态」：未改动时是原文，改动后按模型重新生成。 */
fun renderBlock(block: Block): String {
    if (!block.dirty && block.raw.isNotEmpty()) return block.raw
    return when (block.kind) {
        BlockKind.PARAGRAPH, BlockKind.HEADING, BlockKind.QUOTE -> {
            val newlineAs = if (block.style.isPlain) "\r\n" else "<BR>"
            block.style.open + serializeInlineHtml(block.inline, newlineAs) + block.style.close
        }
        BlockKind.CODE -> {
            val open = block.style.open.ifEmpty { "<PRE>" }
            val close = block.style.close.ifEmpty { "</PRE>" }
            open + escapeCodeText(block.inline.text).replace("\n", "\r\n") + close
        }
        BlockKind.LIST -> {
            val open = block.style.open.ifEmpty { if (block.ordered) "<OL>" else "<UL>" }
            val close = block.style.close.ifEmpty { if (block.ordered) "</OL>" else "</UL>" }
            val items = block.items.joinToString("\r\n") { "<LI>" + serializeInlineHtml(it) + "</LI>" }
            open + "\r\n" + items + "\r\n" + close
        }
        BlockKind.IMAGE -> block.style.open.ifEmpty {
            buildString {
                append("<IMG SRC=\"").append(escapeAttrValue(block.attrs["src"] ?: "")).append('"')
                for (k in listOf("alt", "width", "height")) {
                    val v = block.attrs[k]
                    if (!v.isNullOrBlank()) {
                        append(' ').append(k.uppercase()).append("=\"").append(escapeAttrValue(v)).append('"')
                    }
                }
                append('>')
            }
        }
        BlockKind.HR -> block.style.open.ifEmpty { "<HR>" }
        BlockKind.RAW -> block.raw
    }
}

// ═══════════════════════════════════════════════════════════════════════════
//  5. 整篇文档
// ═══════════════════════════════════════════════════════════════════════════

class HtmlDoc internal constructor(
    val blocks: List<Block>,
    val leading: String,
    val trailing: String,
    val nextId: Int,
    val defaultSep: String,
    val defaultParagraphStyle: BlockStyle,
    /** 解析时的原始正文（只读参考） */
    val source: String
) {

    val isEmpty: Boolean get() = blocks.isEmpty()
    val editableCount: Int get() = blocks.count { it.isEditable }

    // ── 序列化 ──────────────────────────────────────────────────────────

    fun serialize(): String {
        if (blocks.isEmpty()) return leading + trailing
        val sb = StringBuilder(source.length.coerceAtLeast(32) + 64)
        sb.append(leading)
        for (b in blocks) {
            sb.append(b.sepBefore)
            sb.append(renderBlock(b))
        }
        sb.append(trailing)
        return sb.toString()
    }

    // ── 重建工具 ────────────────────────────────────────────────────────

    private fun copyWith(
        blocks: List<Block> = this.blocks,
        leading: String = this.leading,
        trailing: String = this.trailing,
        nextId: Int = this.nextId
    ): HtmlDoc = HtmlDoc(blocks, leading, trailing, nextId, defaultSep, defaultParagraphStyle, source)

    fun blockIndexById(id: Int): Int = blocks.indexOfFirst { it.id == id }

    fun blockAt(index: Int): Block? = blocks.getOrNull(index)

    // ── 文本 / 标记编辑 ─────────────────────────────────────────────────

    fun withText(index: Int, newText: String): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (!b.isEditable) return this
        if (newText == b.inline.text) return this
        val list = blocks.toMutableList()
        list[index] = b.copy(inline = b.inline.edit(newText), dirty = true)
        return copyWith(blocks = list)
    }

    fun withInline(index: Int, inline: InlineText): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (!b.isEditable) return this
        val list = blocks.toMutableList()
        list[index] = b.copy(inline = inline.normalize(), dirty = true)
        return copyWith(blocks = list)
    }

    fun replaceBlock(index: Int, block: Block): HtmlDoc {
        if (index !in blocks.indices) return this
        val list = blocks.toMutableList()
        list[index] = block
        return copyWith(blocks = list)
    }

    /** 切换行内标记；已完全覆盖则去掉，否则加上。 */
    fun toggleMark(index: Int, kind: MarkKind, startUtf16: Int, endUtf16: Int, arg: String = ""): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (!b.isEditable) return this
        val s = minOf(startUtf16, endUtf16)
        val e = maxOf(startUtf16, endUtf16)
        if (e <= s) return this
        val matchArg = if (kind == MarkKind.LINK || kind == MarkKind.COLOR) arg else null
        val inline = if (b.inline.covers(kind, s, e, matchArg)) {
            b.inline.withoutMark(kind, s, e, matchArg)
        } else {
            b.inline.withoutMark(kind, s, e).withMark(kind, s, e, arg)
        }
        return withInline(index, inline)
    }

    /**
     * 用 `engine/Formatter.FormatEngine` 对块内选区套格式化命令（**复用 B 模块实现**）。
     *
     * 走 FormatEngine 而不是自己拼标签的原因：它已处理「标签不插进标签内部 / 实体边界」，
     * 且与工具条 / `putHighlight` 用同一套标记形态（`<SPAN class=highlight>`）。
     * 做法：把块**单独**当成一段正文，用块内选区换算出 FormatEngine 要的码点偏移，
     * 套命令，再把结果解析回 [InlineText]。
     *
     * @return null = 命令不适用
     */
    fun applyFormat(
        index: Int,
        startUtf16: Int,
        endUtf16: Int,
        command: FormatCommand,
        argument: String = ""
    ): HtmlDoc? {
        val b = blocks.getOrNull(index) ?: return null
        if (!b.isEditable) return null
        val formatted = BlockFormat.apply(b, startUtf16, endUtf16, command, argument) ?: return null
        return withInline(index, formatted)
    }

    // ── 块级操作 ────────────────────────────────────────────────────────

    fun insertBlock(afterIndex: Int, kind: BlockKind, level: Int = 0, ordered: Boolean = false): HtmlDoc {
        val block = Block(
            id = nextId,
            kind = kind,
            inline = InlineText(""),
            level = level,
            ordered = ordered,
            items = if (kind == BlockKind.LIST) listOf(InlineText("")) else emptyList(),
            style = defaultStyleFor(kind, level, ordered),
            sepBefore = if (blocks.isEmpty()) "" else defaultSep,
            dirty = true
        )
        val list = blocks.toMutableList()
        val at = (afterIndex + 1).coerceIn(0, list.size)
        list.add(at, block)
        return copyWith(blocks = list, nextId = nextId + 1)
    }

    fun deleteBlock(index: Int): HtmlDoc {
        if (index !in blocks.indices) return this
        val list = blocks.toMutableList()
        val removed = list.removeAt(index)
        if (list.isEmpty()) {
            return copyWith(blocks = list, leading = leading + removed.sepBefore)
        }
        if (index == 0) {
            // 删的是首块：它的前置分隔符并入文档前导，新首块不再需要分隔符
            val n = list[0]
            list[0] = n.copy(sepBefore = "")
            return copyWith(blocks = list, leading = leading + removed.sepBefore)
        }
        if (index < list.size) {
            // 中段：边界分隔符沿用后一块的（为空才退回被删块的），避免多出空行
            val n = list[index]
            if (n.sepBefore.isEmpty()) list[index] = n.copy(sepBefore = removed.sepBefore)
            return copyWith(blocks = list)
        }
        return copyWith(blocks = list, trailing = removed.sepBefore + trailing)
    }

    fun moveBlock(index: Int, delta: Int): HtmlDoc {
        val to = index + delta
        if (index !in blocks.indices || to !in blocks.indices) return this
        val list = blocks.toMutableList()
        val b = list.removeAt(index)
        list.add(to, b)
        return copyWith(blocks = list)
    }

    fun changeKind(index: Int, kind: BlockKind, level: Int = 0, ordered: Boolean = false): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind == kind && b.level == level && b.ordered == ordered) return this
        val items = if (kind == BlockKind.LIST) {
            if (b.items.isNotEmpty()) b.items else listOf(b.inline)
        } else emptyList()
        val list = blocks.toMutableList()
        list[index] = b.copy(
            kind = kind, level = level, ordered = ordered,
            style = defaultStyleFor(kind, level, ordered),
            inline = if (kind == BlockKind.LIST) InlineText("") else b.inline,
            items = items, dirty = true
        )
        return copyWith(blocks = list)
    }

    /** 在 [caret] 处把一块拆成两块（Enter 的语义：标题拆出来的是段落）。 */
    fun splitBlock(index: Int, caretUtf16: Int): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (!b.isEditable || b.kind == BlockKind.LIST || b.kind == BlockKind.IMAGE ||
            b.kind == BlockKind.HR || b.kind == BlockKind.RAW
        ) return this
        val (left, right) = splitInline(b.inline, caretUtf16)
        val list = blocks.toMutableList()
        list[index] = b.copy(inline = left, dirty = true)
        val kind2 = if (b.kind == BlockKind.HEADING) BlockKind.PARAGRAPH else b.kind
        val nb = Block(
            id = nextId,
            kind = kind2,
            inline = right,
            style = if (kind2 == b.kind) b.style else defaultStyleFor(kind2),
            sepBefore = defaultSep,
            dirty = true
        )
        list.add(index + 1, nb)
        return copyWith(blocks = list, nextId = nextId + 1)
    }

    /** 把 [index] 合进前一块（Backspace 在块首的语义）：返回 (新文档, 合并后光标)。 */
    fun mergeWithPrevious(index: Int): Pair<HtmlDoc, Int>? {
        if (index <= 0 || index >= blocks.size) return null
        val prev = blocks[index - 1]
        val cur = blocks[index]
        if (!prev.isEditable || !cur.isEditable) return null
        if (prev.kind == BlockKind.LIST || cur.kind == BlockKind.LIST ||
            prev.kind == BlockKind.IMAGE || cur.kind == BlockKind.IMAGE ||
            prev.kind == BlockKind.HR || cur.kind == BlockKind.HR
        ) return null
        val caret = prev.inline.text.length
        val list = blocks.toMutableList()
        list[index - 1] = prev.copy(inline = concatInline(prev.inline, cur.inline), dirty = true)
        list.removeAt(index)
        return copyWith(blocks = list) to caret
    }

    fun setListItems(index: Int, items: List<InlineText>): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind != BlockKind.LIST) return this
        val list = blocks.toMutableList()
        list[index] = b.copy(items = items.map { it.normalize() }, dirty = true)
        return copyWith(blocks = list)
    }

    fun setListItemText(index: Int, itemIndex: Int, text: String): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind != BlockKind.LIST || itemIndex !in b.items.indices) return this
        if (b.items[itemIndex].text == text) return this
        val items = b.items.toMutableList()
        items[itemIndex] = items[itemIndex].edit(text)
        return setListItems(index, items)
    }

    fun addListItem(index: Int): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind != BlockKind.LIST) return this
        return setListItems(index, b.items + InlineText(""))
    }

    fun removeListItem(index: Int, itemIndex: Int): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind != BlockKind.LIST || itemIndex !in b.items.indices) return this
        val items = b.items.toMutableList()
        items.removeAt(itemIndex)
        if (items.isEmpty()) items.add(InlineText(""))
        return setListItems(index, items)
    }

    /** 只读原文块 → 普通段落（显式操作：丢弃原标签，保留可见文本）。 */
    fun convertRawToParagraph(index: Int): HtmlDoc {
        val b = blocks.getOrNull(index) ?: return this
        if (b.kind != BlockKind.RAW) return this
        val list = blocks.toMutableList()
        list[index] = b.copy(
            kind = BlockKind.PARAGRAPH,
            inline = InlineText(stripTags(b.raw).trim()),
            style = defaultParagraphStyle,
            dirty = true
        )
        return copyWith(blocks = list)
    }

    /** 用 [kind]/[level] 生成默认包装（新块用；尽量贴近本文档已有风格）。 */
    fun defaultStyleFor(kind: BlockKind, level: Int = 0, ordered: Boolean = false): BlockStyle =
        when (kind) {
            BlockKind.PARAGRAPH -> defaultParagraphStyle
            BlockKind.HEADING -> BlockStyle("<H${level.coerceIn(1, 6)}>", "</H${level.coerceIn(1, 6)}>")
            BlockKind.QUOTE -> if (defaultParagraphStyle.isPlain) {
                BlockStyle("<BLOCKQUOTE>", "</BLOCKQUOTE>")
            } else {
                BlockStyle("<BLOCKQUOTE><P>", "</P></BLOCKQUOTE>")
            }
            BlockKind.CODE -> BlockStyle("<PRE>", "</PRE>")
            BlockKind.LIST -> if (ordered) BlockStyle("<OL>", "</OL>") else BlockStyle("<UL>", "</UL>")
            BlockKind.IMAGE -> BlockStyle("<IMG SRC=\"\">", "")
            BlockKind.HR -> BlockStyle("<HR>", "")
            BlockKind.RAW -> BlockStyle("", "")
        }

    // ── 协议偏移（Extractor 码点）───────────────────────────────────────

    /** 每块正文内容在 `Extractor.stripTags(body)` 里的起始偏移（与 [blocks] 同序）。 */
    fun protocolStarts(): IntArray {
        val starts = IntArray(blocks.size)
        var acc = Extractor.visibleLength(leading)
        for ((i, b) in blocks.withIndex()) {
            acc += Extractor.visibleLength(b.sepBefore)
            starts[i] = acc
            acc += Extractor.visibleLength(renderBlock(b))
        }
        return starts
    }

    /** 整篇的协议字符总长（= `Extractor.visibleLength(serialize())`）。 */
    fun protocolLength(): Int = Extractor.visibleLength(serialize())

    /**
     * 协议偏移 → (块下标, 块内 UTF-16 下标)。
     * 落在块之间的分隔符里时归到下一块开头。
     */
    fun locateProtocol(protocolOffset: Int): ProtocolHit? {
        if (blocks.isEmpty()) return null
        val starts = protocolStarts()
        var chosen = blocks.size - 1
        for (i in blocks.indices) {
            if (protocolOffset < starts[i]) { chosen = (i - 1).coerceAtLeast(0); break }
            chosen = i
        }
        val b = blocks[chosen]
        val rendered = renderBlock(b)
        val localVisible = (protocolOffset - starts[chosen]).coerceIn(0, Extractor.visibleLength(rendered))
        val htmlIndex = htmlIndexOfVisibleOffset(rendered, localVisible)
        val textIndex = RenderedMap(rendered).textIndexAtHtmlIndex(htmlIndex)
        return ProtocolHit(chosen, textIndex, b.id)
    }

    /** 块内 UTF-16 下标 → 协议偏移（经原文 HTML 下标精确换算）。 */
    fun protocolOf(index: Int, textIndexUtf16: Int): Int {
        val b = blocks.getOrNull(index) ?: return 0
        val starts = protocolStarts()
        val rendered = renderBlock(b)
        val map = RenderedMap(rendered)
        val htmlIndex = map.htmlIndexAtTextIndex(textIndexUtf16)
        return starts[index] + Extractor.rawCharOffsetOfHtmlIndex(rendered, htmlIndex)
    }

    /** 选区（块内 UTF-16）→ (协议 start, 协议 end)。 */
    fun protocolRange(index: Int, startUtf16: Int, endUtf16: Int): Pair<Int, Int> {
        val s = minOf(startUtf16, endUtf16)
        val e = maxOf(startUtf16, endUtf16)
        return protocolOf(index, s) to protocolOf(index, e)
    }

    data class ProtocolHit(val blockIndex: Int, val textIndex: Int, val blockId: Int)
}

// ═══════════════════════════════════════════════════════════════════════════
//  6. 解析
// ═══════════════════════════════════════════════════════════════════════════

/** 块级容器标签（出现处会断开当前文本段）。 */
internal val BLOCK_CONTAINER_TAGS: Set<String> = setOf(
    "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre",
    "ul", "ol", "li", "table", "thead", "tbody", "tfoot", "tr", "td", "th",
    "section", "article", "header", "footer", "main", "nav", "aside", "figure",
    "figcaption", "dl", "dt", "dd", "form", "fieldset", "address", "center",
    "details", "summary", "caption", "hgroup", "menu", "dir", "iframe"
)

private val SELF_CLOSING: Set<String> = setOf(
    "br", "hr", "img", "wbr", "input", "meta", "link", "col", "area", "base", "source"
)

internal fun isSepChar(c: Char): Boolean =
    c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\u000C' || c == '\u000B'

/** 从 [at]（'<'）找配对的 '>'（跳过引号里的）。找不到返回 -1。 */
internal fun findTagEnd(html: String, at: Int): Int {
    var quote: Char? = null
    var j = at + 1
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

internal fun indexOfIgnoreCase(html: String, needle: String, from: Int): Int {
    if (needle.isEmpty() || from >= html.length) return -1
    val last = html.length - needle.length
    var j = from.coerceAtLeast(0)
    while (j <= last) {
        if (html.regionMatches(j, needle, 0, needle.length, ignoreCase = true)) return j
        j++
    }
    return -1
}

/** 标签名（小写）；不是标签返回 ""。 */
internal fun tagNameOf(bodyRaw: String): String {
    var body = bodyRaw.trim()
    if (body.startsWith("/")) body = body.substring(1).trim()
    return body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
}

internal fun attributeOf(tagBody: String, name: String): String? {
    val re = Regex(
        """(?:^|\s)$name\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""",
        RegexOption.IGNORE_CASE
    )
    val m = re.find(tagBody) ?: return null
    val raw = m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }
    return decodeEntitiesDeep(raw)
}

internal fun hasClassToken(value: String, token: String): Boolean =
    value.split(' ', '\t', '\r', '\n').any { it.equals(token, ignoreCase = true) }

internal fun decodeEntitiesDeep(s: String): String {
    if ('&' !in s) return s
    val sb = StringBuilder(s.length)
    var i = 0
    while (i < s.length) {
        val c = s[i]
        if (c == '&') {
            val semi = s.indexOf(';', i + 1)
            if (semi in (i + 2)..(i + 12)) {
                val decoded = decodeHtmlEntity(s.substring(i + 1, semi))
                if (decoded != null) { sb.append(decoded); i = semi + 1; continue }
            }
        }
        sb.append(c)
        i++
    }
    return sb.toString()
}

/** 找 `</name>` 的配对闭标签（同名嵌套计数）。返回 (contentEnd, closeTagEnd)；找不到返回 null。 */
internal fun findMatchingClose(html: String, name: String, from: Int): Pair<Int, Int>? {
    var i = from
    var depth = 0
    while (i < html.length) {
        val lt = html.indexOf('<', i)
        if (lt < 0) return null
        if (html.startsWith("<!--", lt)) {
            val e = html.indexOf("-->", lt + 4)
            i = if (e < 0) html.length else e + 3
            continue
        }
        val te = findTagEnd(html, lt)
        if (te < 0) return null
        val bodyRaw = html.substring(lt + 1, te).trim()
        if (bodyRaw.isEmpty()) { i = te + 1; continue }
        val closing = bodyRaw.startsWith("/")
        val body = if (closing) bodyRaw.substring(1).trim() else bodyRaw
        val n = body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
        if (n == name) {
            if (closing) {
                if (depth == 0) return lt to te + 1
                depth--
            } else if (!body.trimEnd().endsWith("/") && n !in SELF_CLOSING) {
                depth++
            }
        }
        i = te + 1
    }
    return null
}

/** 内容里是否有块级标签（`BR/HR/IMG` 等自闭合除外）。 */
internal fun containsBlockTag(content: String): Boolean {
    var i = 0
    while (i < content.length) {
        val lt = content.indexOf('<', i)
        if (lt < 0) return false
        val te = findTagEnd(content, lt)
        if (te < 0) return false
        val bodyRaw = content.substring(lt + 1, te).trim()
        val body = bodyRaw.removePrefix("/").trim()
        val n = body.takeWhile { it.isLetterOrDigit() || it == ':' }.lowercase()
        if (n in BLOCK_CONTAINER_TAGS && n !in SELF_CLOSING && !bodyRaw.trimEnd().endsWith("/")) return true
        i = te + 1
    }
    return false
}

private fun attrsOf(tag: String): Map<String, String> {
    val out = LinkedHashMap<String, String>()
    val re = Regex("""([a-zA-Z_:][a-zA-Z0-9_:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""")
    for (m in re.findAll(tag)) {
        val key = m.groupValues[1].lowercase()
        val v = m.groupValues[2].ifEmpty { m.groupValues[3].ifEmpty { m.groupValues[4] } }
        out[key] = decodeEntitiesDeep(v)
    }
    return out
}

/**
 * 解析正文 HTML → [HtmlDoc]。
 *
 * 顶层规则：
 *   · 空白（空格 / Tab / CR / LF）→ 块间分隔符（原样保存）；
 *   · 以块级标签开头 → 一个块（P / H1..6 / BLOCKQUOTE / PRE / UL / OL）；
 *   · 其余连续文本（可带行内标签）到行尾或下一个块级标签 → 一个普通段落块；
 *   · 图片 / 分隔线 → IMAGE / HR 块；
 *   · 复杂容器（含块级子元素的 DIV / TABLE / 未知）→ RAW 块（原文照存，只读）。
 */
fun parseHtmlDoc(html: String): HtmlDoc {
    if (html.isEmpty()) {
        return HtmlDoc(emptyList(), "", "", 1, "\r\n", BlockStyle("", ""), html)
    }
    val blocks = ArrayList<Block>()
    val pendingSep = StringBuilder()
    var leading = ""
    var id = 1
    var pos = 0

    fun addBlock(b: Block) {
        val sep = pendingSep.toString()
        pendingSep.setLength(0)
        if (blocks.isEmpty()) leading = sep
        blocks.add(if (sep.isEmpty()) b else b.copy(sepBefore = sep))
    }

    fun addRaw(source: String) {
        if (source.isNotEmpty()) addBlock(Block(id = id++, kind = BlockKind.RAW, raw = source))
    }

    /** 读一个普通文本段：从 pos 到行尾或深度 0 的块级标签。返回是否推进了 pos。 */
    fun readParagraph(): Boolean {
        val start = pos
        var i = pos
        var depth = 0
        while (i < html.length) {
            val c = html[i]
            if (c == '<') {
                val te = findTagEnd(html, i)
                if (te < 0) { i++; continue }
                val body = html.substring(i + 1, te).trim()
                if (body.isEmpty() || body.startsWith("!") || body.startsWith("?")) { i = te + 1; continue }
                val closing = body.startsWith("/")
                val nm = tagNameOf(body)
                if (!closing && nm in BLOCK_CONTAINER_TAGS) break
                if (closing && depth == 0) break
                if (closing) depth-- else if (nm !in SELF_CLOSING) depth++
                i = te + 1
                continue
            }
            if ((c == '\r' || c == '\n') && depth == 0) break
            i++
        }
        if (i == start) return false
        val content = html.substring(start, i)
        pos = i
        if (content.isBlank()) { pendingSep.append(content); return true }
        addBlock(
            Block(
                id = id++, kind = BlockKind.PARAGRAPH,
                inline = parseInlineHtml(content), raw = content
            )
        )
        return true
    }

    while (pos < html.length) {
        if (isSepChar(html[pos])) { pendingSep.append(html[pos]); pos++; continue }
        if (html[pos] != '<') {
            if (readParagraph()) continue
            pos++
            continue
        }
        if (html.startsWith("<!--", pos)) {
            val e = html.indexOf("-->", pos + 4)
            val end = if (e < 0) html.length else e + 3
            addRaw(html.substring(pos, end))
            pos = end
            continue
        }
        if (html.startsWith("<![CDATA[", pos)) {
            val e = html.indexOf("]]>", pos + 9)
            val end = if (e < 0) html.length else e + 3
            addRaw(html.substring(pos, end))
            pos = end
            continue
        }
        if (html.startsWith("<!", pos) || html.startsWith("<?", pos)) {
            val e = html.indexOf('>', pos + 2)
            val end = if (e < 0) html.length else e + 1
            addRaw(html.substring(pos, end))
            pos = end
            continue
        }

        val te = findTagEnd(html, pos)
        if (te < 0) {
            if (readParagraph()) continue
            pos++
            continue
        }
        val rawTag = html.substring(pos, te + 1)
        val bodyRaw = html.substring(pos + 1, te).trim()
        val closing = bodyRaw.startsWith("/")
        val name = tagNameOf(bodyRaw)
        if (name.isEmpty()) { addRaw(rawTag); pos = te + 1; continue }
        if (closing) { addRaw(rawTag); pos = te + 1; continue }
        if (name == "br" || name == "wbr") { pendingSep.append("\r\n"); pos = te + 1; continue }
        if (name == "hr") {
            addBlock(Block(id = id++, kind = BlockKind.HR, raw = rawTag, style = BlockStyle(rawTag, "")))
            pos = te + 1
            continue
        }
        if (name == "img") {
            addBlock(
                Block(
                    id = id++, kind = BlockKind.IMAGE, attrs = attrsOf(bodyRaw),
                    raw = rawTag, style = BlockStyle(rawTag, "")
                )
            )
            pos = te + 1
            continue
        }
        if (name !in BLOCK_CONTAINER_TAGS) {
            if (readParagraph()) continue
            pos = te + 1
            continue
        }

        // ── 块级容器 ──
        val close = findMatchingClose(html, name, te + 1)
        val contentStart = te + 1
        val contentEnd = close?.first ?: html.length
        val fullEnd = close?.second ?: html.length
        val content = html.substring(contentStart, contentEnd)
        val rawFull = html.substring(pos, fullEnd)
        val style = if (close == null) {
            BlockStyle(html.substring(pos, contentStart), "")
        } else {
            BlockStyle(html.substring(pos, contentStart), html.substring(contentEnd, fullEnd))
        }

        val block: Block? = when {
            name == "p" && !containsBlockTag(content) ->
                Block(id = id++, kind = BlockKind.PARAGRAPH, inline = parseInlineHtml(content),
                    raw = rawFull, style = style)

            name.length == 2 && name[0] == 'h' && name[1] in '1'..'6' && !containsBlockTag(content) ->
                Block(id = id++, kind = BlockKind.HEADING, level = name[1] - '0',
                    inline = parseInlineHtml(content), raw = rawFull, style = style)

            name == "pre" ->
                Block(id = id++, kind = BlockKind.CODE,
                    inline = InlineText(decodeEntitiesDeep(content).replace("\r\n", "\n").replace('\r', '\n')),
                    raw = rawFull, style = style)

            name == "blockquote" -> parseQuoteBlock(id, content, rawFull, style)?.also { id++ }

            name == "ul" || name == "ol" -> parseListBlock(id, content, name == "ol", rawFull, style)?.also { id++ }

            name == "li" -> Block(id = id++, kind = BlockKind.PARAGRAPH,
                inline = parseInlineHtml(content), raw = rawFull, style = style)

            name == "div" && !containsBlockTag(content) -> Block(id = id++, kind = BlockKind.PARAGRAPH,
                inline = parseInlineHtml(content), raw = rawFull, style = style)

            else -> Block(id = id++, kind = BlockKind.RAW, raw = rawFull)
        }
        if (block != null) addBlock(block)
        pos = fullEnd
    }

    val trailing = pendingSep.toString()
    val defaultPara = blocks.firstOrNull { it.kind == BlockKind.PARAGRAPH }?.style ?: BlockStyle("", "")
    return HtmlDoc(
        blocks = blocks,
        leading = leading,
        trailing = trailing,
        nextId = id,
        defaultSep = "\r\n",
        defaultParagraphStyle = defaultPara,
        source = html
    )
}

private fun parseQuoteBlock(id: Int, content: String, rawFull: String, style: BlockStyle): Block? {
    val trimmed = content.trim()
    if (trimmed.isEmpty()) {
        return Block(id = id, kind = BlockKind.QUOTE, inline = InlineText(""), raw = rawFull, style = style)
    }
    val lead = content.indexOf(trimmed)
    // <BLOCKQUOTE><P>x</P></BLOCKQUOTE>：内层 P 的包装一起算进块样式
    if (trimmed.startsWith("<p", ignoreCase = true)) {
        val te = findTagEnd(trimmed, 0) ?: return null
        val innerOpen = trimmed.substring(0, te + 1)
        val innerClose = findMatchingClose(trimmed, "p", te + 1) ?: return null
        if (innerClose.second != trimmed.length) return null
        val innerContent = trimmed.substring(te + 1, innerClose.first)
        if (containsBlockTag(innerContent)) return null
        val innerCloseTag = trimmed.substring(innerClose.first, innerClose.second)
        val open = style.open + content.substring(0, lead) + innerOpen
        val close = innerCloseTag + content.substring(lead + trimmed.length) + style.close
        return Block(
            id = id, kind = BlockKind.QUOTE,
            inline = parseInlineHtml(innerContent), raw = rawFull,
            style = BlockStyle(open, close)
        )
    }
    if (containsBlockTag(trimmed)) return null
    return Block(
        id = id, kind = BlockKind.QUOTE, inline = parseInlineHtml(trimmed), raw = rawFull, style = style
    )
}

private fun parseListBlock(
    id: Int,
    content: String,
    ordered: Boolean,
    rawFull: String,
    style: BlockStyle
): Block? {
    if (content.contains("<ul", ignoreCase = true) || content.contains("<ol", ignoreCase = true)) return null
    val items = ArrayList<InlineText>()
    var i = 0
    while (i < content.length) {
        val lt = content.indexOf('<', i)
        if (lt < 0) break
        val te = findTagEnd(content, lt) ?: break
        val body = content.substring(lt + 1, te).trim()
        val name = tagNameOf(body)
        if (name == "li" && !body.startsWith("/")) {
            val close = findMatchingClose(content, "li", te + 1) ?: break
            items.add(parseInlineHtml(content.substring(te + 1, close.first)))
            i = close.second
        } else {
            i = te + 1
        }
    }
    if (items.isEmpty()) return null
    return Block(
        id = id, kind = BlockKind.LIST, ordered = ordered, items = items,
        raw = rawFull, style = style
    )
}

// ═══════════════════════════════════════════════════════════════════════════
//  7. 文本 ↔ 原文 HTML 下标映射
// ═══════════════════════════════════════════════════════════════════════════

/**
 * 把一段**块内容原文**映射成「解码文本 + 每个字符对应的原文区间」。
 *
 * 与 [parseInlineHtml] 的解码规则一致：
 *   `<BR>` → 一个 `'\n'`；实体 → 解码后的字符；CRLF / CR / LF → 一个 `'\n'`；
 *   其它标签跳过；其它字符一对一。
 *
 * 用途：`text 下标 → html 下标 → Extractor 协议偏移` 的唯一通路。
 */
class RenderedMap(private val html: String) {
    val text: String
    private val charHtmlStart: IntArray
    private val charHtmlEnd: IntArray

    init {
        val t = StringBuilder(html.length)
        val starts = ArrayList<Int>(html.length)
        val ends = ArrayList<Int>(html.length)

        fun emit(ch: Char, hs: Int, he: Int) {
            t.append(ch); starts.add(hs); ends.add(he)
        }

        var i = 0
        while (i < html.length) {
            val c = html[i]
            if (c == '<') {
                val te = findTagEnd(html, i)
                if (te < 0) { emit('<', i, i + 1); i++; continue }
                val body = html.substring(i + 1, te).trim()
                if (body.startsWith("!") || body.startsWith("?")) { i = te + 1; continue }
                val name = tagNameOf(body)
                if (!body.startsWith("/") && name == "br") emit('\n', i, te + 1)
                i = te + 1
                continue
            }
            if (c == '&') {
                val semi = html.indexOf(';', i + 1)
                if (semi in (i + 2)..(i + 12)) {
                    val decoded = decodeHtmlEntity(html.substring(i + 1, semi))
                    if (decoded != null) {
                        for (dc in decoded) emit(dc, i, semi + 1)
                        i = semi + 1
                        continue
                    }
                }
                emit('&', i, i + 1)
                i++
                continue
            }
            if (c == '\r') {
                val he = if (i + 1 < html.length && html[i + 1] == '\n') i + 2 else i + 1
                emit('\n', i, he)
                i = he
                continue
            }
            emit(c, i, i + 1)
            i++
        }
        text = t.toString()
        charHtmlStart = starts.toIntArray()
        charHtmlEnd = ends.toIntArray()
    }

    /** 文本下标 → 原文 HTML 下标（末尾 = 最后一个字符的 end；空文本 = html.length）。 */
    fun htmlIndexAtTextIndex(textIndex: Int): Int {
        if (charHtmlStart.isEmpty()) return html.length
        if (textIndex <= 0) return charHtmlStart[0]
        if (textIndex >= text.length) return charHtmlEnd[charHtmlEnd.size - 1]
        return charHtmlStart[textIndex]
    }

    /** 原文 HTML 下标 → 文本下标（落在标签/实体内部时归到该字符的起点）。 */
    fun textIndexAtHtmlIndex(htmlIndex: Int): Int {
        if (charHtmlStart.isEmpty()) return 0
        var lo = 0
        var hi = charHtmlEnd.size - 1
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (charHtmlEnd[mid] <= htmlIndex) lo = mid + 1 else hi = mid - 1
        }
        return lo
    }

    fun length(): Int = charHtmlStart.size
}

/** 原文里「第 [visibleOffset] 个可见字符」的 HTML 下标（标签不算字符，实体按原文逐字符算）。 */
internal fun htmlIndexOfVisibleOffset(html: String, visibleOffset: Int): Int {
    if (visibleOffset <= 0) {
        var i = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val te = findTagEnd(html, i)
                if (te > 0) { i = te + 1; continue }
            }
            return i
        }
        return html.length
    }
    var vis = 0
    var i = 0
    while (i < html.length) {
        if (html[i] == '<') {
            val te = findTagEnd(html, i)
            if (te > 0) { i = te + 1; continue }
        }
        if (vis == visibleOffset) return i
        i += Character.charCount(html.codePointAt(i))
        vis++
    }
    return html.length
}

// ═══════════════════════════════════════════════════════════════════════════
//  8. 用 FormatEngine 做块级格式化（复用 B 模块实现）
// ═══════════════════════════════════════════════════════════════════════════

object BlockFormat {

    /**
     * 对块内 `[startUtf16, endUtf16)` 应用一个 [FormatCommand]。
     * @return 新的行内内容；命令不可用返回 null
     */
    fun apply(
        block: Block,
        startUtf16: Int,
        endUtf16: Int,
        command: FormatCommand,
        argument: String = ""
    ): InlineText? {
        if (!block.isEditable) return null
        val inner = serializeInlineHtml(block.inline, if (block.style.isPlain) "\r\n" else "<BR>")
        val blockHtml = block.style.open + inner + block.style.close
        val map = RenderedMap(inner)
        val s = minOf(startUtf16, endUtf16).coerceIn(0, block.inline.text.length)
        val e = maxOf(startUtf16, endUtf16).coerceIn(0, block.inline.text.length)
        if (e < s) return null
        val htmlStart = map.htmlIndexAtTextIndex(s)
        val htmlEnd = map.htmlIndexAtTextIndex(e)
        val cpStart = Extractor.rawCharOffsetOfHtmlIndex(blockHtml, block.style.open.length + htmlStart)
        val cpEnd = Extractor.rawCharOffsetOfHtmlIndex(blockHtml, block.style.open.length + htmlEnd)

        val result = FormatEngine.apply(blockHtml, cpStart, cpEnd, command, argument) ?: return null
        if (result == blockHtml) return block.inline

        var resultInner = result
        val style = block.style
        if (style.open.isNotEmpty() && resultInner.startsWith(style.open)) {
            resultInner = resultInner.substring(style.open.length)
        }
        if (style.close.isNotEmpty() && resultInner.endsWith(style.close)) {
            resultInner = resultInner.substring(0, resultInner.length - style.close.length)
        }
        return parseInlineHtml(resultInner)
    }
}

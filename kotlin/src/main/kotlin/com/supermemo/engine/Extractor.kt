package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.LearnResult

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Extract —— 摘录，从 smextract.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 语义（EXTEST 实测，见 smextract.pas 单元头 + KOTLIN_B_LEARNING.md）：
 *
 *   父元素正文（registry 文本）：
 *     `AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph`
 *   选中纯文本区间 [21, 41)（= "BBB second paragraph"）之后：
 *     · 父元素正文 = `AAA first paragraph\r\n<SPAN class=extract>BBB second paragraph</SPAN>\r\nCCC third paragraph`
 *     · **子元素正文 = 选中的那一段本身**（不是整篇！P3 修复的关键）
 *     · 子元素标题 = 选中区间折成单行（CRLF → 单个空格）
 *     · 子元素类型 = Topic、AF 默认 1.2、ordinal = MaxOrdinal + 1
 *     · 子元素挂成父元素的最后一个子元素，并进入 priority.sub
 *
 * ── 偏移口径（重要，跨模块约定） ──────────────────────────────────────────
 *   偏移是「[stripTags] 之后的纯文本」的**字符**偏移，0-based、左闭右开。
 *   这里的 [stripTags] 照 smextract.pas：**只去掉 `<...>`，不折叠空白、不解码实体**，
 *   所以 `\r\n` 算 2 个字符（实测样本正是按这个口径量的 [21, 41)）。
 *   字符按 **Unicode 码点**数（Pascal 侧是 UTF-8 码点）。
 *
 *   ⚠️ D 模块（reader）的 stripTags 会把空白折叠、块级标签换成一个 `\n`，两套口径
 *   对含 CRLF 的正文**不等价**。集成时必须先统一：推荐用
 *   [rawCharOffsetOfHtmlIndex] 把阅读器的 HTML 下标换算成这里的偏移（见报告）。
 *
 * ── 写入流程 ─────────────────────────────────────────────────────────────
 *   1. 校验选区（越界截断、空选区报错）
 *   2. 在父元素正文里插入 `<SPAN class=extract>...</SPAN>`
 *   3. 事务内：createElement(子元素, 正文=选中段) + putBody(父元素, 带标记正文)
 *      + ensureQueueConsistent()（新元素并进 priority.sub、修队列缺口）
 *   4. 整个事务一次提交（两阶段由 A 模块的 CollectionWriter 保证）
 */
object Extractor {

    /** 原版标记：class 值不带引号 */
    const val EXTRACT_CLASS = "extract"
    /** 组件组 dummy 的低字节是槽位号，所以单次新建最大槽位是 255 */
    const val MAX_SLOT = 255
    const val HTM_PARA_CLOSE = "</P>"
    const val HTM_PARA_OPEN = "<P>"

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：标签剥离 / 长度 / 切片
    // ══════════════════════════════════════════════════════════════════════

    /** 从 `at`（指向 '<'）开始找配对的 '>'；找不到返回 -1（此时 '<' 当普通字符） */
    private fun tagEnd(s: String, at: Int): Int {
        val j = s.indexOf('>', at)
        return if (j < 0) -1 else j
    }

    /**
     * 去掉所有 `<...>`。没有配对的 '<' 当普通字符保留；
     * **不**展开 HTML 实体（正文池里存的是纯文本，没有实体）。
     */
    fun stripTags(html: String): String {
        if (html.isEmpty()) return ""
        val out = StringBuilder(html.length)
        var i = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    i = j + 1
                    continue
                }
            }
            val cp = html.codePointAt(i)
            val n = Character.charCount(cp)
            out.append(html, i, i + n)
            i += n
        }
        return out.toString()
    }

    /** 去标签后的字符（Unicode 码点）数 */
    fun visibleLength(html: String): Int {
        if (html.isEmpty()) return 0
        var count = 0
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
            count++
        }
        return count
    }

    /**
     * 按码点偏移取子串（越界自动截断；`end <= start` 返回空串）。
     * 输入应当已是纯文本（不跳过标签）—— 与 Pascal 的 SliceChars 一致。
     */
    fun sliceChars(s: String, start: Int, end: Int): String {
        if (s.isEmpty() || start < 0 || end <= start) return ""
        var from = -1
        var vis = 0
        var i = 0
        while (i < s.length) {
            if (vis == start) from = i
            if (vis == end) {
                return if (from >= 0) s.substring(from, i) else ""
            }
            i += Character.charCount(s.codePointAt(i))
            vis++
        }
        return if (from >= 0) s.substring(from) else ""
    }

    /** 字符串的码点个数 */
    fun codePointLength(s: String): Int = s.codePointCount(0, s.length)

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：选区标记
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 在 [html] 里按纯文本字符偏移插入 `<SPAN class=...>...</SPAN>`。
     *
     * * 标签原样保留，标记不会插进标签内部；
     * * 区间先 clamp 到 [0, [visibleLength]]；`end <= start` 时原样返回；
     * * 选中最后一个字符之后**立刻**收口：紧跟其后的标签（`</P>` 之类）
     *   留在标记外面（与 smextract.pas 一致）。
     */
    fun markSelection(
        html: String,
        startChar: Int,
        endChar: Int,
        cssClass: String = EXTRACT_CLASS
    ): String {
        if (html.isEmpty()) return ""
        val total = visibleLength(html)
        var s = startChar
        var e = endChar
        if (s < 0) s = 0
        if (s > total) s = total
        if (e > total) e = total
        if (e < s) e = s
        if (e <= s) return html

        val cls = if (cssClass.isEmpty()) EXTRACT_CLASS else cssClass
        val openTag = "<SPAN class=$cls>"
        val closeTag = "</SPAN>"

        val out = StringBuilder(html.length + openTag.length + closeTag.length)
        var i = 0
        var vis = 0
        var opened = false
        var closed = false
        while (i < html.length) {
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    out.append(html, i, j + 1)   // 标签整段原样搬过去
                    i = j + 1
                    continue
                }
            }
            if (!opened && vis == s) {
                out.append(openTag)
                opened = true
            }
            val cp = html.codePointAt(i)
            val n = Character.charCount(cp)
            out.append(html, i, i + n)
            i += n
            vis++
            if (opened && !closed && vis == e) {
                out.append(closeTag)
                closed = true
            }
        }
        if (opened && !closed) out.append(closeTag)
        return out.toString()
    }

    /** 同上，但入参是 [stripTags] 结果的 **UTF-8 字节**偏移（界面控件给的那种） */
    fun markSelectionByteOffsets(
        html: String,
        startByte: Int,
        endByte: Int,
        cssClass: String = EXTRACT_CLASS
    ): String {
        val plain = stripTags(html)
        val s = byteToCharOffset(plain, startByte)
        val e = byteToCharOffset(plain, endByte)
        return markSelection(html, s, e, cssClass)
    }

    /**
     * 标题用的单行形态：CRLF / CR / LF 都换成**单个**空格。
     * 原版就是这么存标题的（EXTEST 成员 4 = 正文的 CRLF 换空格版）。
     */
    fun titleTextOf(s: String): String {
        if (s.isEmpty()) return ""
        val out = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            when (s[i]) {
                '\r' -> {
                    out.append(' ')
                    if (i + 1 < s.length && s[i + 1] == '\n') i++
                }
                '\n' -> out.append(' ')
                else -> out.append(s[i])
            }
            i++
        }
        return out.toString()
    }

    /**
     * 正文的 `elements/<slot>.HTM` 形态：`\r\n` → `</P>\r\n<P>`。
     * EXTEST_base\elements\2.HTM 正是这样换出来的。
     */
    fun bodyToElementHtml(body: String): String {
        if (body.isEmpty()) return ""
        val out = StringBuilder(body.length + 16)
        var i = 0
        while (i < body.length) {
            when {
                body[i] == '\r' -> {
                    if (i + 1 < body.length && body[i + 1] == '\n') {
                        out.append(HTM_PARA_CLOSE).append("\r\n").append(HTM_PARA_OPEN)
                        i += 2
                    } else {
                        out.append(HTM_PARA_CLOSE).append('\r').append(HTM_PARA_OPEN)
                        i++
                    }
                }
                body[i] == '\n' -> {
                    out.append(HTM_PARA_CLOSE).append('\n').append(HTM_PARA_OPEN)
                    i++
                }
                else -> {
                    out.append(body[i])
                    i++
                }
            }
        }
        return out.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：字符 ↔ 字节偏移（UTF-8）
    // ══════════════════════════════════════════════════════════════════════

    /** 码点偏移 → UTF-8 字节偏移（越界截断到字符串长度） */
    fun charToByteOffset(s: String, charOffset: Int): Int {
        if (charOffset <= 0 || s.isEmpty()) return 0
        var vis = 0
        var bytes = 0
        var i = 0
        while (i < s.length && vis < charOffset) {
            val cp = s.codePointAt(i)
            bytes += utf8Length(cp)
            i += Character.charCount(cp)
            vis++
        }
        return bytes
    }

    /** UTF-8 字节偏移 → 码点偏移（落在多字节字符中间时返回该字符**之后**的位置） */
    fun byteToCharOffset(s: String, byteOffset: Int): Int {
        if (byteOffset <= 0 || s.isEmpty()) return 0
        var vis = 0
        var bytes = 0
        var i = 0
        while (i < s.length && bytes < byteOffset) {
            val cp = s.codePointAt(i)
            bytes += utf8Length(cp)
            i += Character.charCount(cp)
            vis++
        }
        return vis
    }

    /** 单个码点的 UTF-8 字节数 */
    fun utf8Length(codePoint: Int): Int = when {
        codePoint < 0x80 -> 1
        codePoint < 0x800 -> 2
        codePoint < 0x10000 -> 3
        else -> 4
    }

    /**
     * 把「原 HTML 下标」换算成本模块的纯文本字符偏移（第一个 >= htmlIndex 的可见字符）。
     * 给 D 模块的阅读器做选区换算用：`htmlIndexToCharOffset` (D) → 本函数 → extract()。
     */
    fun rawCharOffsetOfHtmlIndex(html: String, htmlIndex: Int): Int {
        if (htmlIndex <= 0) return 0
        var vis = 0
        var i = 0
        val target = minOf(htmlIndex, html.length)
        while (i < html.length) {
            if (i >= target) return vis
            if (html[i] == '<') {
                val j = tagEnd(html, i)
                if (j > 0) {
                    if (target <= j) return vis
                    i = j + 1
                    continue
                }
            }
            i += Character.charCount(html.codePointAt(i))
            vis++
        }
        return vis
    }

    // ══════════════════════════════════════════════════════════════════════
    //  计划（纯函数，好测 / 好显示预览）
    // ══════════════════════════════════════════════════════════════════════

    data class ExtractPlan(
        val startChar: Int,
        val endChar: Int,
        val selectedText: String,
        val title: String,
        val markedBody: String
    )

    data class PlanResult(val plan: ExtractPlan?, val error: String? = null) {
        val ok: Boolean get() = plan != null
    }

    /**
     * 校验选区并算出要写的内容（不碰磁盘）。
     * 越界**截断**（任务书口径），空选区报错。
     */
    fun plan(body: String, startOffset: Int, endOffset: Int): PlanResult {
        if (body.isEmpty()) return PlanResult(null, "body is empty")
        val total = visibleLength(body)
        var s = startOffset
        var e = endOffset
        if (s < 0) s = 0
        if (s > total) s = total
        if (e > total) e = total
        if (e < s) e = s
        if (e <= s) {
            return PlanResult(null,
                "empty selection: [$startOffset, $endOffset) clamps to [$s, $e) " +
                    "(body has $total characters)")
        }
        val plain = stripTags(body)
        val selected = sliceChars(plain, s, e)
        if (selected.isEmpty()) {
            return PlanResult(null, "selection resolved to empty text")
        }
        val title = titleTextOf(selected)
        val marked = markSelection(body, s, e, EXTRACT_CLASS)
        if (!marked.contains("<SPAN class=$EXTRACT_CLASS>")) {
            return PlanResult(null, "markup was not inserted")
        }
        return PlanResult(ExtractPlan(s, e, selected, title, marked))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  富文本摘录：按 HTML 切片，保留图片 / 公式 / 表格 / 链接 / 内联样式
    // ══════════════════════════════════════════════════════════════════════
    //
    //  为什么需要单独一条路：
    //    [plan] 的 `selected` 是 [stripTags] 之后的**纯文本**，
    //    拿它当子元素正文会把 <img>、<math>、<table>、<a> 全丢掉。
    //    用户明确要求「摘录内容保留图片、公式、表格、链接和必要样式」。
    //
    //  口径：
    //    [stripTags] 只去掉 `<...>`、不折叠空白、不解码实体，
    //    所以「可见字符偏移」就是「跳过标签后的字符计数」——
    //    据此可以把 [startOffset, endOffset) 映射回 HTML 下标。

    /** 富文本摘录方案 */
    data class RichPlan(
        val startChar: Int,
        val endChar: Int,
        val title: String,
        /** **保留标签**的 HTML 片段（子元素正文用它） */
        val html: String,
        /** 父元素带 `<SPAN class=extract>` 标记的正文 */
        val markedBody: String
    )

    /**
     * 富文本摘录计划。纯文本正文（没有标签）时结果与 [plan] 等价。
     */
    fun planRich(body: String, startOffset: Int, endOffset: Int): RichPlan? {
        if (body.isEmpty()) return null
        val total = visibleLength(body)
        if (total <= 0) return null
        var s = startOffset.coerceIn(0, total)
        var e = endOffset.coerceIn(0, total)
        if (e < s) e = s
        if (e <= s) return null

        val plain = stripTags(body)
        val selected = sliceChars(plain, s, e)
        if (selected.isEmpty()) return null

        val htmlStart = htmlIndexOfChar(body, s)
        val htmlEnd = htmlIndexOfChar(body, e)
        val slice = body.substring(htmlStart.coerceAtLeast(0), htmlEnd.coerceAtMost(body.length))
        val balanced = balanceTags(slice.trim())
        if (balanced.isBlank()) return null

        val marked = markSelection(body, s, e, EXTRACT_CLASS)
        if (!marked.contains("<SPAN class=$EXTRACT_CLASS>")) return null

        return RichPlan(s, e, titleTextOf(selected), balanced, marked)
    }

    /**
     * 可见字符偏移 → HTML 下标。
     *
     * 走一遍 HTML：遇到 `<...>` 整段跳过（不计数），遇到 `&entity;` 整体算 **1** 个字符
     * （与 [stripTags] 的口径一致），其它字符各算 1。
     */
    fun htmlIndexOfChar(html: String, charOffset: Int): Int {
        if (charOffset <= 0) return 0
        var count = 0
        var i = 0
        val n = html.length
        while (i < n) {
            val c = html[i]
            if (c == '<') {
                val close = html.indexOf('>', i)
                if (close < 0) return n          // 标签没闭合，剩余都算标签
                i = close + 1
                continue
            }
            if (count >= charOffset) return i
            // 注意 1：**不**把 `&amp;` 当一个字符。
            // [stripTags] 只去掉 `<...>`、不解码实体，所以 `&amp;` 占 5 个字符；
            // 这里必须沿用同一口径，否则偏移会错位（实测踩过）。
            // 注意 2：必须按**码点**推进。emoji（如 😀 = U+1F600）在 UTF-16 里占 2 个单元，
            // 而浏览器侧的 `Array.from(...).length` 与 Kotlin 的 codePointCount 都算 1 个。
            // 若这里按 UTF-16 单元 +1，含 emoji 的正文会整体错位。
            val cp = html.codePointAt(i)
            count += 1
            i += Character.charCount(cp)
        }
        return n
    }

    /**
     * 修补切片边界上的不完整标签：
     *   · 起始处若有从中间开始的内容，直接把开头不完整标签丢掉（由 [htmlIndexOfChar] 保证不发生）
     *   · 结尾处补上未闭合标签的闭合（`<b>` → `</b>`），否则整个页面会被后面的内容吞掉
     */
    fun balanceTags(slice: String): String {
        if (slice.isEmpty()) return slice
        var s = slice
        // 去掉首尾不完整的标签片段
        val firstLt = s.indexOf('<')
        if (firstLt > 0) {
            val firstGt = s.indexOf('>')
            if (firstGt in 0 until firstLt) s = s.substring(firstGt + 1)
        }
        val lastLt = s.lastIndexOf('<')
        val lastGt = s.lastIndexOf('>')
        if (lastLt > lastGt) s = s.substring(0, lastLt)   // 结尾标签没闭合，砍掉

        val VOID = setOf(
            "br", "img", "hr", "meta", "link", "input", "area", "base", "col", "embed",
            "param", "source", "track", "wbr"
        )
        val stack = ArrayDeque<String>()
        val out = StringBuilder(s.length + 32)

        var i = 0
        while (i < s.length) {
            val lt = s.indexOf('<', i)
            if (lt < 0) {
                out.append(s, i, s.length)
                break
            }
            out.append(s, i, lt)
            if (s.startsWith("<!--", lt)) {
                val endc = s.indexOf("-->", lt)
                if (endc < 0) break
                out.append(s, lt, endc + 3)
                i = endc + 3
                continue
            }
            val gt = s.indexOf('>', lt)
            if (gt < 0) break
            val raw = s.substring(lt + 1, gt).trim()
            val tagText = s.substring(lt, gt + 1)
            i = gt + 1
            if (raw.isEmpty() || raw.startsWith("!")) { out.append(tagText); continue }

            if (raw.startsWith("/")) {
                val name = raw.drop(1).trim().substringBefore(' ').lowercase()
                val idx = stack.indexOfLast { it == name }
                if (idx >= 0) {
                    // 先把「夹在中间、还没闭合」的标签补上（不含目标本身）
                    while (stack.size > idx + 1) {
                        out.append("</").append(stack.removeLast()).append(">")
                    }
                    stack.removeLast()          // 弹掉目标标签
                    out.append(tagText)         // 再写这个闭合标签本身
                }
                // idx < 0 = 孤立闭合标签（选区从标签内部开始），**直接丢弃**，
                // 否则会破坏宿主容器的结构（实测：切片以 `加粗文字</b>后` 开头时配不平）。
                continue
            }

            out.append(tagText)
            if (raw.endsWith("/")) continue          // 显式自闭合
            val name = raw.substringBefore(' ').substringBefore('\t').lowercase()
            if (name in VOID) continue
            stack.addLast(name)
        }

        while (stack.isNotEmpty()) {
            out.append("</").append(stack.removeLast()).append(">")
        }
        return out.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  主流程
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Extract 主流程：选中的那段 → 父元素的子 Topic。
     *
     * @param startOffset 正文纯文本字符偏移（[stripTags] 之后），0-based、含头不含尾
     */
    /**
     * **区域摘录**：把选中矩形（已经由页内脚本抽成 PNG）建成子元素。
     *
     * 与 [extract] 的关系：流程骨架一样（transaction + createElement + LearnResult），
     * 区别只是子元素正文换成一张图片，而不是文字切片。
     *
     * @param regionRelPath PNG 相对 `sources/` 的路径，例如 `src1/regions/r1.png`
     *                      放在集合里 → 现有备份/恢复天然覆盖到
     * @param meta          来源元数据（页码、比例坐标），写进正文的 data-* 属性
     *                      —— 正文里存**比例**而不是像素，缩放/换设备后仍能定位
     */
    fun extractRegion(
        writer: CollectionWriter,
        slot: Int,
        title: String,
        regionRelPath: String,
        page: Int,
        rx: Double,
        ry: Double,
        rw: Double,
        rh: Double,
        /** 有文字版就一并存下来（HTML/EPUB 区域能拿到文本时） */
        ocrText: String = ""
    ): LearnResult {
        if (!writer.loaded) {
            return LearnResult(false, slot, "extractRegion: collection is not loaded")
        }
        val view = writer.element(slot)
            ?: return LearnResult(false, slot, "extractRegion: slot $slot is an empty slot")
        if (!view.isTopic && !view.isItem) {
            return LearnResult(false, slot, "extractRegion: slot $slot is not a topic/item")
        }
        val body = buildString {
            append("<div class=\"sm-region\">")
            append("<img data-sm-region=\"").append(xmlEscapeAttr(regionRelPath)).append("\"")
            append(" data-sm-page=\"").append(page).append("\"")
            append(" data-sm-rx=\"").append(fmt(rx)).append("\"")
            append(" data-sm-ry=\"").append(fmt(ry)).append("\"")
            append(" data-sm-rw=\"").append(fmt(rw)).append("\"")
            append(" data-sm-rh=\"").append(fmt(rh)).append("\"")
            append(" alt=\"区域摘录\" />")
            if (ocrText.isNotBlank()) {
                append("<div class=\"sm-region-text\">")
                append(xmlEscape(ocrText.take(2000)))
                append("</div>")
            }
            append("</div>")
        }
        return try {
            writer.transaction {
                val newSlot = createElement(
                    parentSlot = slot,
                    type = ElementType.TOPIC,
                    title = title.ifBlank { "区域摘录" },
                    body = body,
                    af = Scheduler.TOPIC_DEFAULT_AF,
                    ordinal = -1.0
                )
                if (newSlot <= 0) {
                    LearnResult(false, slot, "extractRegion: createElement returned $newSlot")
                } else {
                    LearnResult(true, slot, "区域摘录成功", newSlot = newSlot)
                }
            }
        } catch (ex: Exception) {
            LearnResult(false, slot, "extractRegion 失败：${ex.message}")
        }
    }

    private fun fmt(d: Double): String = String.format(java.util.Locale.ROOT, "%.5f", d)

    private fun xmlEscapeAttr(s: String): String = s
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    private fun xmlEscape(s: String): String = s
        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

    fun extract(
        writer: CollectionWriter,
        slot: Int,
        startOffset: Int,
        endOffset: Int,
        /**
         * 基准正文。**非空 = 用这份文本切片，而不是 `writer.body(slot)`**。
         *
         * 用于 EPUB 原文 Topic：它的正文只是一行 `data-sm-source` 引用标记，
         * 而用户在阅读器里看到的、选区偏移所依据的是真正的原文页。
         * 传 null（默认）走原版口径 `writer.body(slot)`。
         *
         * 传了 baseHtml 时**不会**把 `<SPAN class=extract>` 写回父元素正文 ——
         * 那会把引用标记覆盖成原文，破坏「原文与学习内容分离」。
         */
        baseHtml: String? = null
    ): LearnResult {
        if (!writer.loaded) {
            return LearnResult(false, slot, "extract: collection is not loaded")
        }
        val view = writer.element(slot)
            ?: return LearnResult(false, slot, "extract: slot $slot is an empty slot")
        if (!view.isTopic && !view.isItem) {
            return LearnResult(false, slot, "extract: slot $slot is not a topic/item")
        }
        val fromSource = !baseHtml.isNullOrBlank()
        val body = if (fromSource) baseHtml!! else writer.body(slot)
        if (body.isEmpty()) {
            return LearnResult(false, slot, "extract: slot $slot has an empty body")
        }

        val planResult = plan(body, startOffset, endOffset)
        val plan = planResult.plan
            ?: return LearnResult(false, slot, "extract: ${planResult.error}")

        // 子元素正文优先用**保留标签**的 HTML 切片，
        // 这样图片 / 公式 / 表格 / 链接 / 内联样式都不会丢。
        // 切不出来（比如纯文本正文）就退回原来的纯文本，行为与以前完全一致。
        val rich = runCatching { planRich(body, plan.startChar, plan.endChar) }.getOrNull()
        val childBody = rich?.html?.takeIf { it.isNotBlank() } ?: plan.selectedText

        return try {
            writer.transaction {
                val newSlot = createElement(
                    parentSlot = slot,
                    type = ElementType.TOPIC,
                    title = plan.title,
                    // ★ P3：子元素正文 = 选中的那一段，不是整篇
                    body = childBody,
                    af = Scheduler.TOPIC_DEFAULT_AF,
                    ordinal = -1.0          // 负数 = MaxOrdinal + 1
                )
                if (newSlot <= 0) {
                    return@transaction LearnResult(
                        false, slot,
                        "extract: createElement returned slot $newSlot (A 模块未就绪？)"
                    )
                }
                // 父元素正文保留阅读上下文（带 <SPAN class=extract> 标记）。
                // 原文 Topic 的情况**不写回** —— 正文是引用标记，不能覆盖成原文。
                if (!fromSource) putBody(slot, plan.markedBody)
                // 新元素并进 priority.sub，并顺手修队列缺口（P1 + P6）
                ensureQueueConsistent()

                LearnResult(
                    ok = true, slot = slot,
                    message = "extract ok: parent $slot -> new slot $newSlot " +
                        "(chars [${plan.startChar}, ${plan.endChar}), " +
                        "${plan.selectedText.length} chars; title=\"${plan.title}\")",
                    oldInterval = view.interval,
                    newInterval = view.interval,
                    oldAF = view.af,
                    newAF = view.af,
                    newSlot = newSlot
                )
            }
        } catch (e: Exception) {
            LearnResult(false, slot, "extract: ${e.javaClass.simpleName}: ${e.message}")
        }
    }
}

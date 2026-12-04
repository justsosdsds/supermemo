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
    //  主流程
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Extract 主流程：选中的那段 → 父元素的子 Topic。
     *
     * @param startOffset 正文纯文本字符偏移（[stripTags] 之后），0-based、含头不含尾
     */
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

        return try {
            writer.transaction {
                val newSlot = createElement(
                    parentSlot = slot,
                    type = ElementType.TOPIC,
                    title = plan.title,
                    // ★ P3：子元素正文 = 选中的那一段，不是整篇
                    body = plan.selectedText,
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

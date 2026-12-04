package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.LearnResult

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Cloze —— 挖空，从 smcloze.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版语义（EXTEST 实测）：
 *   父元素正文 `AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph`
 *   挖掉 [25, 31)（= "second"）之后：
 *
 *   · 父元素正文（问题区，多行）
 *     `AAA first paragraph\r\nBBB <SPAN class=cloze>[...]</SPAN> paragraph\r\nCCC third paragraph`
 *   · 子元素 = **Item**、AF = **3.92**、ordinal = MaxOrdinal + 1
 *   · 子元素标题（单行）→ `AAA first paragraph BBB [.] paragraph CCC third paragraph`
 *   · 答案区**只有那个词**（不是整篇正文 —— P11：完整正文进答案区等于背面泄题，
 *     原版 EXTEST 的 slot4/slot8 答案组件指向的就是成员 8 = "second"）
 *
 * ── 单正文 vs 原版双组件（本移植的取舍，必须说清楚） ─────────────────────
 *   原版给 Item 建**两个** HTML 组件：GEO_CLOZE_Q（问题）和 GEO_CLOZE_A（答案），
 *   注册表里因此有两条正文记录。但 B 模块只能通过 `TxScope.createElement(...body)` /
 *   `putBody` 写**一条**正文，契约没有第二个正文入口。
 *
 *   所以这里把 Q / A 两个标记都写进同一条正文（顺序固定）：
 *     `... <SPAN class=cloze>[...]</SPAN><SPAN class=clozed>second</SPAN> ...`
 *   渲染侧规则：
 *     · 问题视图：隐藏 `.clozed`（或调用 [questionViewOf] 把它删掉）
 *     · 答案视图：隐藏 `.cloze`（或调用 [answerViewOf] 把它删掉）
 *   这样答案词不会丢，也不需要契约里没有的第二个正文入口。
 *   单条正文的 [markClozeQuestion] / [markClozeAnswer] 两个纯函数仍是逐字对齐原版的，
 *   供将来 A 模块支持多组件时直接切回去。
 *
 * ── 偏移口径 ─────────────────────────────────────────────────────────────
 *   与 [Extractor] 完全一致：`[stripTags] 后纯文本`的字符（码点）偏移，0-based、左闭右开。
 */
object Clozer {

    /** 原版标记：class 值不带引号。问题区 cloze，答案区 clozed（带 d） */
    const val CLOZE_Q_CLASS = "cloze"
    const val CLOZE_A_CLASS = "clozed"
    /** 多行正文里的挖空占位 */
    const val DELETION = "[...]"
    /** 单行标题里的挖空占位 */
    const val TITLE_DELETION = "[.]"
    /** Item 的默认 A-Factor（smcloze.SM_CLOZE_AF） */
    const val CLOZE_AF = 3.92
    const val MAX_SLOT = 255

    private const val Q_OPEN = "<SPAN class=$CLOZE_Q_CLASS>"
    private const val Q_CLOSE = "</SPAN>"
    private const val A_OPEN = "<SPAN class=$CLOZE_A_CLASS>"
    private const val A_CLOSE = "</SPAN>"

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：切割点 / 区间夹取
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 按「可见字符」数出区间两端的字节（String 下标）位置：
     *  `cutA` = 第 StartOffset 个可见字符的起始下标；
     *  `cutB` = 第 EndOffset-1 个可见字符**之后**的下标（cutB 起是后缀）。
     *  找不到时两者都是 `html.length`。
     */
    fun cutPoints(html: String, startOffset: Int, endOffset: Int): Pair<Int, Int> {
        val n = html.length
        var cutA = n
        var cutB = n
        var i = 0
        var vis = 0
        while (i < n) {
            if (html[i] == '<') {
                val j = html.indexOf('>', i)
                if (j >= 0) {
                    i = j + 1
                    continue
                }
            }
            if (vis == startOffset) cutA = i
            val cp = html.codePointAt(i)
            val len = Character.charCount(cp)
            if (vis == endOffset - 1) {
                cutB = i + len
                break
            }
            i += len
            vis++
        }
        return cutA to cutB
    }

    /** 把区间夹到合法值；返回 false 表示「空区间 / 全越界」（调用方原样返回） */
    private fun clampRange(html: String, s0: Int, e0: Int): Pair<Int, Int>? {
        val total = Extractor.visibleLength(html)
        var s = s0
        var e = e0
        if (s < 0) s = 0
        if (s > total) s = total
        if (e > total) e = total
        if (e < s) e = s
        if (html.isEmpty() || e <= s) return null
        return s to e
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：问题区 / 答案区 / 标题
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 问题区：把可见字符区间 [start, end) 换成 `<SPAN class=cloze>[...]</SPAN>`。
     * 区段内部原有的标签（例如上一次挖空留下的 `<SPAN>`）随被删字符一起消失。
     */
    fun markClozeQuestion(html: String, startOffset: Int, endOffset: Int): String =
        markClozeQuestionEx(html, startOffset, endOffset, withSpan = true)

    /** `withSpan = false` 时只写纯 `[...]`（EXTEST registry 里的实测形态） */
    fun markClozeQuestionEx(
        html: String,
        startOffset: Int,
        endOffset: Int,
        withSpan: Boolean
    ): String {
        if (html.isEmpty()) return ""
        val (s, e) = clampRange(html, startOffset, endOffset) ?: return html
        val (cutA, cutB) = cutPoints(html, s, e)
        val mark = if (withSpan) Q_OPEN + DELETION + Q_CLOSE else DELETION
        return html.substring(0, cutA) + mark + html.substring(cutB)
    }

    /**
     * 答案区：把可见字符区间换成 `<SPAN class=clozed>那个词</SPAN>`。
     * 真实词永远从去标签后的纯文本取（不从带标记的正文里猜）。
     */
    fun markClozeAnswer(html: String, startOffset: Int, endOffset: Int): String =
        markClozeAnswerEx(html, startOffset, endOffset, withSpan = true)

    /**
     * `withSpan = false` 表示「答案只有词本身」（EXTEST 的成员 8 = "second"）。
     * 这也是 [cloze] 主流程采用的形态（P11）。
     */
    fun markClozeAnswerEx(
        html: String,
        startOffset: Int,
        endOffset: Int,
        withSpan: Boolean
    ): String {
        if (html.isEmpty()) return ""
        val (s, e) = clampRange(html, startOffset, endOffset) ?: return html
        val word = Extractor.sliceChars(Extractor.stripTags(html), s, e)
        if (!withSpan) return word
        val (cutA, cutB) = cutPoints(html, s, e)
        val mark = A_OPEN + word + A_CLOSE
        return html.substring(0, cutA) + mark + html.substring(cutB)
    }

    /**
     * 单行标题形态：先把挖空词换成 `[...]`（不带 SPAN），再折成一行，
     * 最后把 `[...]` 收成 `[.]`。与 EXTEST 成员 7 的形态一致。
     */
    fun clozeTitleText(html: String, startOffset: Int, endOffset: Int): String {
        if (html.isEmpty()) return ""
        val plain = Extractor.stripTags(html)
        val total = Extractor.codePointLength(plain)
        var s = startOffset
        var e = endOffset
        if (s < 0) s = 0
        if (s > total) s = total
        if (e > total) e = total
        if (e < s) e = s
        if (e <= s) {
            return Extractor.titleTextOf(plain.replace(DELETION, TITLE_DELETION))
        }
        val raw = Extractor.sliceChars(plain, 0, s) + DELETION +
            Extractor.sliceChars(plain, e, total)
        val folded = Extractor.titleTextOf(raw)
        return folded.replace(DELETION, TITLE_DELETION)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：单正文形态（Q + A 同一条，见单元头）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Item 的正文（本移植的单正文形态）：
     * 问题标记后面紧跟答案标记 —— `<SPAN class=cloze>[...]</SPAN><SPAN class=clozed>word</SPAN>`。
     * 答案词只取那个词（P11）。
     */
    fun markClozeItemBody(html: String, startOffset: Int, endOffset: Int): String {
        if (html.isEmpty()) return ""
        val (s, e) = clampRange(html, startOffset, endOffset) ?: return html
        val word = Extractor.sliceChars(Extractor.stripTags(html), s, e)
        val (cutA, cutB) = cutPoints(html, s, e)
        val mark = Q_OPEN + DELETION + Q_CLOSE + A_OPEN + word + A_CLOSE
        return html.substring(0, cutA) + mark + html.substring(cutB)
    }

    /** 从单正文形态里取回答案词；没有 `clozed` 标记时返回 null */
    fun clozeWordOf(itemBody: String): String? {
        val start = itemBody.indexOf(A_OPEN)
        if (start < 0) return null
        val from = start + A_OPEN.length
        val end = itemBody.indexOf(A_CLOSE, from)
        if (end < 0) return null
        return itemBody.substring(from, end)
    }

    /** 问题视图：删掉 `.clozed` 那一段（答案词不显示） */
    fun questionViewOf(itemBody: String): String = removeTagged(itemBody, A_OPEN, A_CLOSE)

    /** 答案视图：删掉 `.cloze` 占位（露出 `.clozed` 里的真实词） */
    fun answerViewOf(itemBody: String): String = removeTagged(itemBody, Q_OPEN, Q_CLOSE)

    private fun removeTagged(s: String, open: String, close: String): String {
        val start = s.indexOf(open)
        if (start < 0) return s
        val end = s.indexOf(close, start + open.length)
        if (end < 0) return s
        return s.substring(0, start) + s.substring(end + close.length)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  计划
    // ══════════════════════════════════════════════════════════════════════

    data class ClozePlan(
        val startChar: Int,
        val endChar: Int,
        val word: String,
        val title: String,
        val questionText: String,
        val itemBody: String,
        val answerText: String
    )

    data class PlanResult(val plan: ClozePlan?, val error: String? = null) {
        val ok: Boolean get() = plan != null
    }

    /** 校验选区并算出要写的内容（不碰磁盘）。越界截断，空选区报错。 */
    fun plan(body: String, startOffset: Int, endOffset: Int): PlanResult {
        if (body.isEmpty()) return PlanResult(null, "body is empty")
        val total = Extractor.visibleLength(body)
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
        val plain = Extractor.stripTags(body)
        val word = Extractor.sliceChars(plain, s, e)
        if (word.isEmpty()) return PlanResult(null, "selection resolved to empty text")

        val question = markClozeQuestion(body, s, e)
        if (!question.contains(DELETION)) {
            return PlanResult(null, "cloze marker was not inserted")
        }
        val itemBody = markClozeItemBody(body, s, e)
        val answer = markClozeAnswerEx(body, s, e, withSpan = false)
        return PlanResult(
            ClozePlan(
                startChar = s, endChar = e, word = word,
                title = clozeTitleText(body, s, e),
                questionText = question,
                itemBody = itemBody,
                answerText = answer
            )
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  主流程
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Cloze 主流程：选中的词 → 父元素的 Item 子元素（AF=3.92）。
     */
    fun cloze(
        writer: CollectionWriter,
        slot: Int,
        startOffset: Int,
        endOffset: Int,
        /**
         * 基准正文。**非空 = 用这份文本切片**，而不是 `writer.body(slot)`。
         * 用于 EPUB 原文 Topic（正文是引用标记，真实文本在原文页）。
         * 传了 baseHtml 时**不写回父元素正文**（避免覆盖引用标记）。
         */
        baseHtml: String? = null
    ): LearnResult {
        if (!writer.loaded) {
            return LearnResult(false, slot, "cloze: collection is not loaded")
        }
        val view = writer.element(slot)
            ?: return LearnResult(false, slot, "cloze: slot $slot is an empty slot")
        if (!view.isTopic && !view.isItem) {
            return LearnResult(false, slot, "cloze: slot $slot is not a topic/item")
        }
        val fromSource = !baseHtml.isNullOrBlank()
        val body = if (fromSource) baseHtml!! else writer.body(slot)
        if (body.isEmpty()) {
            return LearnResult(false, slot, "cloze: slot $slot has an empty body")
        }
        val planResult = plan(body, startOffset, endOffset)
        val plan = planResult.plan
            ?: return LearnResult(false, slot, "cloze: ${planResult.error}")

        return try {
            writer.transaction {
                val newSlot = createElement(
                    parentSlot = slot,
                    type = ElementType.ITEM,
                    title = plan.title,
                    body = plan.itemBody,
                    af = CLOZE_AF,          // 3.92
                    ordinal = -1.0          // 负数 = MaxOrdinal + 1
                )
                if (newSlot <= 0) {
                    return@transaction LearnResult(
                        false, slot,
                        "cloze: createElement returned slot $newSlot (A 模块未就绪？)"
                    )
                }
                // 父元素正文换成问题区形态（原版：父元素的第一个 HTML 组件指向 Q 正文）。
                // 原文 Topic 不写回 —— 正文是引用标记，覆盖掉就丢了原文关联。
                if (!fromSource) putBody(slot, plan.questionText)
                ensureQueueConsistent()

                LearnResult(
                    ok = true, slot = slot,
                    message = "cloze ok: parent $slot -> new item slot $newSlot " +
                        "(chars [${plan.startChar}, ${plan.endChar}), word=\"${plan.word}\"; " +
                        "AF=$CLOZE_AF; answer area = keyword only)",
                    oldInterval = view.interval,
                    newInterval = 0,
                    oldAF = view.af,
                    newAF = CLOZE_AF,
                    newSlot = newSlot
                )
            }
        } catch (e: Exception) {
            LearnResult(false, slot, "cloze: ${e.javaClass.simpleName}: ${e.message}")
        }
    }
}

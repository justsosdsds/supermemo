package com.supermemo.reader

import com.supermemo.core.Selection
import com.supermemo.engine.Extractor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  渲染口径 ↔ Extract 协议口径 的桥（D 模块 · 阅读器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 两套纯文本口径（详见 [TextOffsetConvention] 与 HtmlText.kt 文件头）：
 *
 *   A. 渲染口径：本模块 [HtmlDocument.text] / [stripTags]。
 *      UTF-16 char index；空白折叠、块级标签→'\n'、实体解码、script/style/head 丢弃。
 *      → Compose 绘制、鼠标选区坐标都在这里。
 *
 *   B. 协议口径：learning-core `com.supermemo.engine.Extractor`。
 *      **Unicode 码点**偏移；只去 `<...>`，不折叠空白、不解码实体。
 *      → `LearningEngine.extract/cloze(slot, startOffset, endOffset)` 的入参。
 *
 * 桥接方式：用 **HTML 下标**做中转（两边都能从 HTML 下标交叉验证）：
 *
 * ```
 * 渲染偏移 --HtmlDocument.htmlIndexOfChar--> HTML 下标 --Extractor.rawCharOffsetOfHtmlIndex--> 协议偏移
 * ```
 *
 * 为什么必须桥接：B 模块（Extractor）是按 Pascal smextract.pas 的口径实现的，
 * 其单元测试/EXTEST 样本（`[21, 41)`）以「只去掉标签、CRLF 算 2 个字符、码点计数」为准；
 * D 的渲染文本做了空白折叠，直接拿渲染偏移喂 extract() 会切错位置。
 *
 * 已知口径差异（只在选区**跨过**这些区域时才会出现）：
 *   · `<script>/<style>/<head>` 的内容：渲染口径丢弃，B 口径算正文 → 协议区间可能包含它们；
 *   · 实体：渲染口径解码成 1 个字符，B 口径保留 `&amp;` 原样 → 协议切片里是实体原文；
 *   · `<img>`：渲染口径不产生字符，B 口径也不产生（标签被去掉），一致。
 * SuperMemo 的正文本体（纯文本 + `<SPAN class=extract>` 标记）不涉及前两类差异。
 */
class ExtractionTextBridge(
    private val html: String,
    private val document: HtmlDocument
) {
    /** B 口径的纯文本（缓存；[Extractor.stripTags] 是纯函数） */
    private val rawPlain: String by lazy { Extractor.stripTags(html) }

    /** 渲染文本（= [document] 的 text，即屏幕上实际排版的字符串） */
    val renderedText: String get() = document.text

    /** B 口径纯文本（含源空白/实体），供调试或按协议偏移做二次切片 */
    val protocolText: String get() = rawPlain

    /**
     * 渲染偏移 → 协议偏移（码点）。
     * 越界夹取规则沿用 [HtmlDocument.htmlIndexOfChar]（<0 → 0；>=length → 源 HTML 末尾）。
     */
    fun toExtractorOffset(renderedOffset: Int): Int =
        Extractor.rawCharOffsetOfHtmlIndex(html, document.htmlIndexOfChar(renderedOffset))

    /**
     * 渲染口径区间 → [Selection]（**B 口径偏移 + B 口径切片**），越界夹取、反向交换。
     *
     * 空区间或映射后为空返回 null —— ReaderView 的「没有选区回调 null」即走这里。
     */
    fun selection(renderedStart: Int, renderedEnd: Int): Selection? {
        val s = minOf(renderedStart, renderedEnd).coerceIn(0, document.text.length)
        val e = maxOf(renderedStart, renderedEnd).coerceIn(0, document.text.length)
        if (e <= s) return null

        val protocolStart = toExtractorOffset(s)
        val protocolEnd = toExtractorOffset(e)
        if (protocolEnd <= protocolStart) return null

        return Selection(
            startChar = protocolStart,
            endChar = protocolEnd,
            text = Extractor.sliceChars(rawPlain, protocolStart, protocolEnd)
        )
    }

    /** 渲染口径区间切片（给 UI 展示 / 自检用；不是协议切片） */
    fun renderedSlice(renderedStart: Int, renderedEnd: Int): String? =
        document.slice(renderedStart, renderedEnd)
}

// ═══════════════════════════════════════════════════════════════════════════
//  反方向：协议偏移 → 渲染偏移（阅读点恢复用）
// ═══════════════════════════════════════════════════════════════════════════

/**
 * Extractor 协议偏移（`stripTags(html)` 的码点下标）→ 原 HTML 下标。
 *
 * 与 [Extractor.rawCharOffsetOfHtmlIndex] 严格互逆：只跳过 `<...>`，实体按**原文**
 * 逐字符计数（不展开），因此 `"a&amp;b"` 里协议偏移 2 落在 `'m'` 上而不是解码后的 `&`。
 */
fun protocolOffsetToHtmlIndex(html: String, protocolOffset: Int): Int {
    if (protocolOffset <= 0 || html.isEmpty()) return 0
    var vis = 0
    var i = 0
    while (i < html.length) {
        if (html[i] == '<') {
            val te = com.supermemo.reader.findTagEnd(html, i)
            if (te > 0) { i = te + 1; continue }
        }
        if (vis == protocolOffset) return i
        i += Character.charCount(html.codePointAt(i))
        vis++
    }
    return html.length
}

/**
 * 协议偏移 → **渲染口径**偏移（[HtmlDocument.text] 的 UTF-16 下标）。
 *
 * 阅读点存的是协议偏移（`ReadPointStart`：正文纯文本码点，CRLF 参与计数）；
 * 要在 Compose 里恢复光标/选区，需要渲染文本坐标 —— 这里经 HTML 下标中转，
 * 与读取选区时（[ExtractionTextBridge.selection]）完全同一套映射的反方向。
 * 越界返回渲染文本长度。
 */
fun protocolOffsetToRendered(html: String, document: HtmlDocument, protocolOffset: Int): Int {
    val htmlIndex = protocolOffsetToHtmlIndex(html, protocolOffset)
    return document.charIndexOfHtml(htmlIndex)
}

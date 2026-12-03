package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  查找 / 替换引擎（原版 `uMyFindDlg` 22h + `uMyReplaceDlg` 18h 的底层）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 设计要点
 * ────────
 * 1. **范围**（[Scope]）
 *      · ALL         全部活元素（`CollectionReader.allSlots()`）
 *      · SUBTREE     当前子树（从 rootSlot 沿 `childrenOf` 递归，防环 + 深度上限）
 *      · BROWSER_FILTER  浏览器筛选结果（由界面把 [com.supermemo.ui.browser.BrowserState]
 *                   当前筛出来的槽位传进来 —— 引擎不依赖 UI 包）
 *
 * 2. **字段**（[Field]）标题 / 正文 / 两者。`TITLE` 模式**完全不读正文**；
 *    `BODY` / `BOTH` 才读正文。这就是任务书说的「先按标题过滤，需要时再读正文」：
 *    正文走 `registry/Text.*`，是共享大文本，绝不在只查标题时读它。
 *
 * 3. **偏移口径**（与 [Extractor] 一致，跨模块约定）
 *    所有 [Match] 的 start/end 都是 **`Extractor.stripTags(html)` 之后纯文本的
 *    Unicode 码点偏移**，0-based、左闭右开。所以可以直接喂给
 *    [Extractor.sliceChars] 切出命中词，也可以喂给 `LearningEngine.extract/cloze`。
 *    界面用 [charRangeOf] 换算成 UTF-16 下标再画高亮。
 *
 * 4. **替换只动纯文本、不动标签**
 *    替换不是简单 `String.replace`：先按 HTML 走一遍，跳过 `<...>`，
 *    只把落在命中码点区间里的可见字符换掉，标签原样搬过去
 *    （[replaceInHtml]）。跨标签的命中（`foo<span>bar</span>` 里搜 `foobar`）
 *    也能处理：输出 `X<span></span>`，标签结构不被破坏。
 *
 * 5. **先预览、后写盘**
 *    [planReplace] 只读；[applyReplace] 才写，而且整批走
 *    `CollectionWriter.transaction { putBody(...) }` —— 一次两阶段提交，
 *    中途抛异常全部丢弃（原文件一个字节不动）。预览不写盘由测试
 *    `previewDoesNotTouchDisk` 用整集合 SHA-256 断言。
 *
 * 6. **中文友好**
 *    全程按 Unicode 码点处理，不按字节切；大小写不敏感用
 *    `RegexOption.IGNORE_CASE`；「全词匹配」不用 `\b`（对 CJK 无效），
 *    用「命中两侧都不是字母/数字/下划线」判定。
 */
object Search {

    // ══════════════════════════════════════════════════════════════════════
    //  范围 / 字段 / 查询
    // ══════════════════════════════════════════════════════════════════════

    /** 查找范围 */
    enum class Scope(val label: String) {
        ALL("全部"),
        SUBTREE("当前子树"),
        BROWSER_FILTER("浏览器筛选结果");

        companion object {
            val choices: List<Scope> = values().toList()
        }
    }

    /** 查找字段 */
    enum class Field(val label: String) {
        TITLE("标题"),
        BODY("正文"),
        BOTH("两者");

        companion object {
            val choices: List<Field> = values().toList()
        }
    }

    /**
     * 一次查询。字段名与界面开关一一对应。
     *
     * @param text          查询文本（正则模式下是正则源码）
     * @param field         标题 / 正文 / 两者
     * @param caseSensitive 区分大小写
     * @param wholeWord     全词匹配（CJK 也能用：两侧不能是字母/数字/下划线）
     * @param regex         把 [text] 当正则
     */
    data class Query(
        val text: String,
        val field: Field = Field.BOTH,
        val caseSensitive: Boolean = false,
        val wholeWord: Boolean = false,
        val regex: Boolean = false
    ) {
        val isBlank: Boolean get() = text.isEmpty()
        val searchesTitle: Boolean get() = this.field != Field.BODY
        val searchesBody: Boolean get() = this.field != Field.TITLE
        val optionsLabel: String
            get() = buildString {
                if (caseSensitive) append("Aa ")
                if (wholeWord) append("整词 ")
                if (regex) append(".* ")
            }.trim()
    }

    /** 纯文本里的一个命中（Unicode 码点，左闭右开） */
    data class Match(val start: Int, val end: Int) {
        val length: Int get() = end - start
    }

    /** 一个搜索结果 */
    data class Hit(
        val slot: Int,
        val type: Int,
        val title: String,
        val isRetired: Boolean,
        val titleMatches: List<Match>,
        val bodyMatches: List<Match>,
        /** 正文命中片段（去标签、空白折叠） */
        val snippet: String,
        /** 片段里高亮区间的 **UTF-16** 下标（给 Compose AnnotatedString 用） */
        val snippetHighlight: Pair<Int, Int>?,
        /** 片段起点在纯文本里的码点下标 */
        val snippetFrom: Int,
        /** 第一个正文命中（码点）；标题命中时为 null */
        val bodyMatch: Match?
    ) {
        val inTitle: Boolean get() = titleMatches.isNotEmpty()
        val inBody: Boolean get() = bodyMatches.isNotEmpty()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  匹配（纯函数，好测）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 校验查询；返回错误说明，没问题返回 null。
     * 界面在点「查找」前先调它，避免正则语法错误炸到用户脸上。
     */
    fun validate(query: Query): String? {
        if (query.isBlank) return "请输入要查找的文字"
        if (query.regex) {
            val e = runCatching { buildRegex(query) }.exceptionOrNull()
            if (e != null) return "正则无效：${e.message ?: e.javaClass.simpleName}"
        }
        return null
    }

    private fun buildRegex(query: Query): Regex {
        val pattern = if (query.regex) query.text else Regex.escape(query.text)
        val opts = if (query.caseSensitive) emptySet() else setOf(RegexOption.IGNORE_CASE)
        return Regex(pattern, opts)
    }

    /**
     * 在纯文本里找全部命中（**不重叠**，空匹配跳过）。
     *
     * @return 码点区间，按出现顺序
     */
    fun findInText(text: String, query: Query): List<Match> {
        if (text.isEmpty() || query.isBlank) return emptyList()
        val re = runCatching { buildRegex(query) }.getOrNull() ?: return emptyList()
        val out = ArrayList<Match>()
        var cursor = 0
        // 用 while 而不是 for/break-in-lambda：Kotlin 2.0 在内联 lambda 里的
        // break/continue 会编译失败（阶段 3 已经踩过）。
        while (cursor <= text.length) {
            val m = re.find(text, cursor) ?: break
            val s = m.range.first
            val e = m.range.last + 1
            if (e <= s) {
                // 空匹配：前进一个码点，避免死循环
                cursor = if (s >= text.length) text.length + 1
                else s + Character.charCount(text.codePointAt(s))
                continue
            }
            if (!query.wholeWord || wordBoundaryOk(text, s, e)) {
                out.add(Match(text.codePointCount(0, s), text.codePointCount(0, e)))
            }
            cursor = e
        }
        return out
    }

    private fun isWordChar(cp: Int): Boolean =
        Character.isLetterOrDigit(cp) || cp == '_'.code

    private fun wordBoundaryOk(text: String, start: Int, end: Int): Boolean {
        val before = if (start > 0) Character.codePointBefore(text, start) else -1
        val after = if (end < text.length) text.codePointAt(end) else -1
        val leftOk = before < 0 || !isWordChar(before)
        val rightOk = after < 0 || !isWordChar(after)
        return leftOk && rightOk
    }

    /** 码点区间 → UTF-16 下标（Compose 的 String 下标） */
    fun charRangeOf(text: String, match: Match): Pair<Int, Int> {
        val s = text.offsetByCodePoints(0, match.start.coerceIn(0, text.length))
        val e = text.offsetByCodePoints(0, match.end.coerceIn(0, text.length))
        return s to e
    }

    // ══════════════════════════════════════════════════════════════════════
    //  正文纯文本 / 片段
    // ══════════════════════════════════════════════════════════════════════

    /** 正文纯文本（= 去标签、保留空白与实体；与 [Extractor] 同口径） */
    fun plainText(bodyHtml: String): String = Extractor.stripTags(bodyHtml)

    /** 空白按「一段 → 一个空格」折叠（码点级，不切坏代理对） */
    fun collapseWhitespace(s: String): String {
        if (s.isEmpty()) return ""
        val out = StringBuilder(s.length)
        var i = 0
        var lastSpace = false
        while (i < s.length) {
            val cp = s.codePointAt(i)
            val n = Character.charCount(cp)
            if (Character.isWhitespace(cp)) {
                if (!lastSpace) {
                    out.append(' ')
                    lastSpace = true
                }
            } else {
                out.append(s, i, i + n)
                lastSpace = false
            }
            i += n
        }
        return out.toString()
    }

    data class Snippet(
        val text: String,
        val highlight: Pair<Int, Int>?,
        val from: Int
    )

    /**
     * 造一段「命中词在中间」的片段：前后各取若干字符，空白折叠。
     * 高亮下标是片段字符串里的 UTF-16 下标。
     */
    fun snippetOf(plain: String, match: Match, contextBefore: Int = 30, contextAfter: Int = 44): Snippet {
        val total = Extractor.codePointLength(plain)
        val from = (match.start - contextBefore).coerceAtLeast(0)
        val to = (match.end + contextAfter).coerceAtMost(total)
        // 不 trim：collapseWhitespace 已经保证「原来有空白就是一个空格」，
        // trim 掉会把 "first paragraph" 拼成 "firstparagraph"。
        val prefix0 = collapseWhitespace(Extractor.sliceChars(plain, from, match.start))
        val mid = Extractor.sliceChars(plain, match.start, match.end)
        val suffix0 = collapseWhitespace(Extractor.sliceChars(plain, match.end, to))
        val prefix = if (from > 0) "…$prefix0" else prefix0
        val suffix = if (to < total) "$suffix0…" else suffix0
        val text = prefix + mid + suffix
        return Snippet(
            text = text,
            highlight = prefix.length to (prefix.length + mid.length),
            from = from
        )
    }

    /**
     * 卡片用的正文摘要：去标签 → 折叠空白 → 截前 [maxChars] 个码点。
     * 用于可视化浏览器「正文前 200 字」。
     */
    fun previewOf(bodyHtml: String, maxChars: Int = 200): String {
        if (bodyHtml.isEmpty()) return ""
        val plain = collapseWhitespace(Extractor.stripTags(bodyHtml)).trim()
        if (plain.isEmpty()) return ""
        val n = Extractor.codePointLength(plain)
        if (n <= maxChars) return plain
        val cut = Extractor.sliceChars(plain, 0, maxChars).trimEnd()
        return "$cut…"
    }

    // ══════════════════════════════════════════════════════════════════════
    //  槽位范围
    // ══════════════════════════════════════════════════════════════════════

    /** 按范围取槽位列表（SUBTREE / BROWSER_FILTER 需要调用方给上下文） */
    fun slotsFor(
        reader: CollectionReader,
        scope: Scope,
        rootSlot: Int = 1,
        filteredSlots: List<Int> = emptyList()
    ): List<Int> = when (scope) {
        Scope.ALL -> runCatching { reader.allSlots() }.getOrDefault(emptyList())
        Scope.SUBTREE -> subtreeSlots(reader, rootSlot)
        Scope.BROWSER_FILTER -> filteredSlots.distinct()
    }

    /** 从 rootSlot 起沿 childrenOf 递归（含 root），防环 + 深度上限 256 */
    fun subtreeSlots(reader: CollectionReader, rootSlot: Int): List<Int> {
        if (rootSlot <= 0) return emptyList()
        // 根不存在（越界 / 空槽）时返回空，而不是凭空返回一个 [99] 这种幻影槽位
        if (meta(reader, rootSlot) == null) return emptyList()
        val out = ArrayList<Int>()
        val seen = HashSet<Int>()
        val stack = ArrayDeque<Int>()
        val depth = HashMap<Int, Int>()
        stack.addLast(rootSlot)
        depth[rootSlot] = 0
        while (stack.isNotEmpty()) {
            val slot = stack.removeLast()
            if (!seen.add(slot)) continue
            out.add(slot)
            val d = depth[slot] ?: 0
            if (d >= 256) continue
            val kids = runCatching { reader.childrenOf(slot) }.getOrDefault(emptyList())
            // 逆序压栈，保证输出顺序 = 树的先序
            for (k in kids.asReversed()) {
                if (k == slot || seen.contains(k)) continue
                depth.putIfAbsent(k, d + 1)
                stack.addLast(k)
            }
        }
        return out
    }

    // ══════════════════════════════════════════════════════════════════════
    //  查找
    // ══════════════════════════════════════════════════════════════════════

    private data class Meta(val type: Int, val retired: Boolean, val title: String)

    /**
     * 元素元信息。
     *
     * 为什么不用 `reader.element(slot)`：`ElementView` 里带 `body`，而
     * `CollectionStore.element()` 会真的把整篇正文读出来 —— 只查标题时读正文
     * 正是任务书要求避免的浪费。A 层实现可直接拿 [CollectionStore.info]（只读
     * ElementInfo 一行）；其他实现退回 `element()`（集合小，无所谓）。
     */
    private fun meta(reader: CollectionReader, slot: Int): Meta? {
        val title = runCatching { reader.title(slot) }.getOrDefault("")
        val store = reader as? CollectionStore
        if (store != null) {
            val info = runCatching { store.info(slot) }.getOrNull()
            if (info != null) return Meta(info.elementType, info.isRetired, title)
        }
        val view = runCatching { reader.element(slot) }.getOrNull() ?: return null
        return Meta(view.type, view.isRetired, view.title)
    }

    /**
     * 查找。
     *
     * @param onlyLive   只找未退役（默认 true）
     * @param limit      最多返回多少条（默认 1000；界面用 500）
     */
    fun search(
        reader: CollectionReader,
        query: Query,
        scope: Scope = Scope.ALL,
        rootSlot: Int = 1,
        filteredSlots: List<Int> = emptyList(),
        onlyLive: Boolean = true,
        limit: Int = 1000
    ): List<Hit> {
        if (query.isBlank) return emptyList()
        val slots = slotsFor(reader, scope, rootSlot, filteredSlots)
        val hits = ArrayList<Hit>()
        for (slot in slots) {
            if (hits.size >= limit) break
            val meta = meta(reader, slot) ?: continue
            if (onlyLive && meta.retired) continue

            // 标题先查（不读正文）
            val titleMatches = if (query.searchesTitle) findInText(meta.title, query) else emptyList()

            // 正文只在需要时才读
            var bodyMatches: List<Match> = emptyList()
            var snippet = ""
            var snippetHighlight: Pair<Int, Int>? = null
            var snippetFrom = 0
            if (query.searchesBody) {
                val html = runCatching { reader.body(slot) }.getOrDefault("")
                if (html.isNotEmpty()) {
                    val plain = plainText(html)
                    bodyMatches = findInText(plain, query)
                    if (bodyMatches.isNotEmpty()) {
                        val s = snippetOf(plain, bodyMatches.first())
                        snippet = s.text
                        snippetHighlight = s.highlight
                        snippetFrom = s.from
                    }
                }
            }

            if (titleMatches.isEmpty() && bodyMatches.isEmpty()) continue
            hits.add(
                Hit(
                    slot = slot,
                    type = meta.type,
                    title = meta.title,
                    isRetired = meta.retired,
                    titleMatches = titleMatches,
                    bodyMatches = bodyMatches,
                    snippet = snippet,
                    snippetHighlight = snippetHighlight,
                    snippetFrom = snippetFrom,
                    bodyMatch = bodyMatches.firstOrNull()
                )
            )
        }
        // 标题命中排在前面（原版 Find 的观感：标题更像「就是它」），同组按槽位
        return hits.sortedWith(compareBy({ if (it.inTitle) 0 else 1 }, { it.slot }))
    }

    /** 只统计命中数（不造片段，给「全部替换」的快速计数用） */
    fun countHits(
        reader: CollectionReader,
        query: Query,
        scope: Scope = Scope.ALL,
        rootSlot: Int = 1,
        filteredSlots: List<Int> = emptyList(),
        onlyLive: Boolean = true
    ): Int = search(reader, query, scope, rootSlot, filteredSlots, onlyLive).sumOf {
        it.titleMatches.size + it.bodyMatches.size
    }

    // ══════════════════════════════════════════════════════════════════════
    //  替换（HTML 安全）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 在 HTML 里按纯文本码点区间替换，**标签一个字节都不动**。
     *
     * 做法：走一遍 HTML，`<...>` 整段原样搬；只有落在命中区间里的可见码点被
     * 跳过（替换文本在区间起点处插入一次）。所以跨标签的命中也能安全处理：
     * `foo<span>bar</span>` 里把 `foobar` 换成 `X` → `X<span></span>`。
     */
    fun replaceInHtml(html: String, matches: List<Match>, replacement: String): String {
        if (html.isEmpty() || matches.isEmpty()) return html
        val sorted = matches.sortedBy { it.start }
        val clean = ArrayList<Match>(sorted.size)
        var lastEnd = -1
        for (m in sorted) {
            if (m.end <= m.start) continue
            if (m.start < lastEnd) continue          // 重叠区间只保留先出现的
            clean.add(m)
            lastEnd = m.end
        }
        if (clean.isEmpty()) return html

        val out = StringBuilder(html.length + 16)
        var i = 0
        var vis = 0
        var ri = 0
        while (i < html.length) {
            if (html[i] == '<') {
                val j = html.indexOf('>', i)
                if (j > 0) {
                    out.append(html, i, j + 1)       // 标签整段原样搬过去
                    i = j + 1
                    continue
                }
            }
            while (ri < clean.size && vis > clean[ri].end - 1) ri++
            val m = if (ri < clean.size) clean[ri] else null
            if (m != null && vis == m.start) out.append(replacement)
            if (m != null && vis >= m.start && vis < m.end) {
                vis++
                i += Character.charCount(html.codePointAt(i))
                continue
            }
            val cp = html.codePointAt(i)
            val n = Character.charCount(cp)
            out.append(html, i, i + n)
            i += n
            vis++
        }
        // 命中区间一直延伸到正文末尾时，替换文本在上面已经插过了，这里不再补
        return out.toString()
    }

    /** 纯文本替换（标题用；不涉及标签） */
    fun replaceInText(text: String, matches: List<Match>, replacement: String): String {
        if (matches.isEmpty()) return text
        val clean = matches.filter { it.end > it.start }.sortedBy { it.start }
        if (clean.isEmpty()) return text
        val out = StringBuilder(text.length + 8)
        var cursor = 0
        for (m in clean) {
            val s = text.offsetByCodePoints(0, m.start.coerceIn(0, text.length))
            val e = text.offsetByCodePoints(0, m.end.coerceIn(0, text.length))
            if (s < cursor) continue
            out.append(text, cursor, s)
            out.append(replacement)
            cursor = e
        }
        out.append(text, cursor, text.length)
        return out.toString()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  替换预览 / 写盘
    // ══════════════════════════════════════════════════════════════════════

    /** 预览：一处命中的「改前 / 改后」上下文 */
    data class PreviewPair(val before: String, val after: String)

    /** 一个元素上的替换计划 */
    data class ReplaceEntry(
        val slot: Int,
        val type: Int,
        val title: String,
        val isRetired: Boolean,
        val titleMatches: List<Match>,
        val bodyMatches: List<Match>,
        /** 勾选「同时替换标题」时才有值 */
        val titleAfter: String?,
        /** 有正文命中时才有值 */
        val bodyAfter: String?,
        val previews: List<PreviewPair>
    ) {
        val titleCount: Int get() = titleMatches.size
        val bodyCount: Int get() = bodyMatches.size
        /** 全部命中数（含不替换的标题命中） */
        val occurrences: Int get() = titleCount + bodyCount
        /** 真正会被改写的处数 */
        val replacements: Int
            get() = bodyCount + (if (titleAfter != null) titleCount else 0)
        val hasChanges: Boolean
            get() = (bodyAfter != null && bodyCount > 0) || (titleAfter != null && titleCount > 0)
    }

    /** 替换计划（预览结果，绝不写盘） */
    data class ReplacePlan(
        val query: Query,
        val replacement: String,
        val entries: List<ReplaceEntry>,
        val replaceTitles: Boolean
    ) {
        val totalHits: Int get() = entries.sumOf { it.occurrences }
        val totalReplacements: Int get() = entries.sumOf { it.replacements }
        val isEmpty: Boolean get() = entries.isEmpty()
        val slots: Int get() = entries.size
    }

    private fun previewPair(plain: String, m: Match, replacement: String, around: Int = 34): PreviewPair {
        val total = Extractor.codePointLength(plain)
        val from = (m.start - around).coerceAtLeast(0)
        val to = (m.end + around).coerceAtMost(total)
        val prefix0 = collapseWhitespace(Extractor.sliceChars(plain, from, m.start))
        val hit = Extractor.sliceChars(plain, m.start, m.end)
        val suffix0 = collapseWhitespace(Extractor.sliceChars(plain, m.end, to))
        val prefix = if (from > 0) "…$prefix0" else prefix0
        val suffix = if (to < total) "$suffix0…" else suffix0
        return PreviewPair(
            before = prefix + hit + suffix,
            after = prefix + replacement + suffix
        )
    }

    /**
     * 算出替换计划（**只读**）。
     *
     * @param replaceTitles 是否同时替换标题（默认 false：标题是注册表共享成员，
     *                      原版 Find&Replace 也是可选）
     * @param previewSamples 每个元素最多生成几组改前/改后对照
     */
    fun planReplace(
        reader: CollectionReader,
        query: Query,
        replacement: String,
        scope: Scope = Scope.ALL,
        rootSlot: Int = 1,
        filteredSlots: List<Int> = emptyList(),
        onlyLive: Boolean = true,
        replaceTitles: Boolean = false,
        previewSamples: Int = 3,
        limit: Int = 5000
    ): ReplacePlan {
        if (query.isBlank) return ReplacePlan(query, replacement, emptyList(), replaceTitles)
        val slots = slotsFor(reader, scope, rootSlot, filteredSlots)
        val entries = ArrayList<ReplaceEntry>()
        var seen = 0
        for (slot in slots) {
            if (seen >= limit) break
            val meta = meta(reader, slot) ?: continue
            if (onlyLive && meta.retired) continue

            val titleMatches = if (query.searchesTitle) findInText(meta.title, query) else emptyList()
            val html = if (query.searchesBody) runCatching { reader.body(slot) }.getOrDefault("") else ""
            val plain = plainText(html)
            val bodyMatches = if (query.searchesBody) findInText(plain, query) else emptyList()

            if (titleMatches.isEmpty() && bodyMatches.isEmpty()) continue
            seen++

            val previews = ArrayList<PreviewPair>()
            if (previewSamples > 0) {
                for (m in titleMatches) {
                    if (previews.size >= previewSamples) break
                    previews.add(previewPair(meta.title, m, replacement))
                }
                for (m in bodyMatches) {
                    if (previews.size >= previewSamples) break
                    previews.add(previewPair(plain, m, replacement))
                }
            }

            entries.add(
                ReplaceEntry(
                    slot = slot,
                    type = meta.type,
                    title = meta.title,
                    isRetired = meta.retired,
                    titleMatches = titleMatches,
                    bodyMatches = bodyMatches,
                    titleAfter = if (replaceTitles && titleMatches.isNotEmpty()) {
                        replaceInText(meta.title, titleMatches, replacement)
                    } else null,
                    bodyAfter = if (bodyMatches.isNotEmpty()) {
                        replaceInHtml(html, bodyMatches, replacement)
                    } else null,
                    previews = previews
                )
            )
        }
        return ReplacePlan(query, replacement, entries, replaceTitles)
    }

    /** 写盘结果 */
    data class ReplaceReport(
        val ok: Boolean,
        val slotsChanged: Int,
        val occurrences: Int,
        val message: String,
        val changedSlots: List<Int> = emptyList(),
        val error: String? = null
    )

    /**
     * 真正写盘：整批一次事务。
     *
     * @param acceptedSlots 只写这些槽位（「逐个确认」/ 勾选）；null = 全部
     */
    fun applyReplace(
        writer: CollectionWriter,
        plan: ReplacePlan,
        acceptedSlots: Set<Int>? = null
    ): ReplaceReport {
        val chosen = plan.entries.filter { acceptedSlots == null || it.slot in acceptedSlots }
        val work = chosen.filter { it.replacements > 0 }
        if (work.isEmpty()) {
            return ReplaceReport(true, 0, 0, "没有要写入的替换")
        }
        return try {
            writer.transaction {
                for (e in work) {
                    // 先正文后标题；同一个事务里两阶段提交
                    if (e.bodyCount > 0 && e.bodyAfter != null) putBody(e.slot, e.bodyAfter)
                    if (e.titleCount > 0 && e.titleAfter != null) putTitle(e.slot, e.titleAfter)
                }
            }
            ReplaceReport(
                ok = true,
                slotsChanged = work.size,
                occurrences = work.sumOf { it.replacements },
                message = "已替换 ${work.size} 个元素、${work.sumOf { it.replacements }} 处",
                changedSlots = work.map { it.slot }
            )
        } catch (t: Throwable) {
            ReplaceReport(
                ok = false,
                slotsChanged = 0,
                occurrences = 0,
                message = "替换失败，事务已回滚（原文件未改动）",
                error = "${t.javaClass.simpleName}: ${t.message}"
            )
        }
    }

    /** 只写一个元素（「逐个确认」里的单步） */
    fun applyReplaceOne(writer: CollectionWriter, plan: ReplacePlan, slot: Int): ReplaceReport =
        applyReplace(writer, plan, setOf(slot))
}

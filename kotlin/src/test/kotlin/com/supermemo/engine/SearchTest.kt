package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.TxScope
import com.supermemo.data.ElementTypeValues
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 查找 / 替换引擎（`engine/Search.kt`）的测试。
 *
 * 分两层：
 *   · **纯函数**（`findInText` / `replaceInHtml` / `snippetOf` / …）—— 不碰磁盘；
 *   · **真实集合**（`CollectionStore` 的 EXTEST 副本）—— 写盘 / 预览不写盘 / 事务回滚。
 *
 * 所有写操作只在 `C:\sm19probe\kt_runs\KT_Search_<pid>_<seq>_<nanotime>` 副本上；
 * **绝不写 `C:\supermemo\systems\`**。
 */
class SearchTest {

    // ══════════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════════

    private fun probe(): File {
        assumeTrue("EXTEST not found", TestFx.available())
        return TestFx.freshProbe("Search")
    }

    private fun open(root: File): CollectionStore {
        val s = CollectionStore.open(root.path)
        assertNotNull(s, "CollectionStore.open(${root.path})")
        return s
    }

    /** 事务里真实写一次的 CollectionWriter；块执行完再抛异常 → 验证回滚 */
    private class ThrowingWriter(private val inner: CollectionWriter) : CollectionWriter by inner {
        override fun <T> transaction(block: TxScope.() -> T): T {
            return inner.transaction {
                block()
                throw IllegalStateException("rollback probe")
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  1. 标题搜索（中文）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun chineseTitleSearchCountsExactly() {
        val c = FakeCollection()
        val s1 = c.addElement(title = "中文标题：搜索测试")
        val s2 = c.addElement(title = "另一个中文标题")
        val s3 = c.addElement(title = "English title only")

        val q = Search.Query("中文", Search.Field.TITLE)
        val hits = Search.search(c, q)
        assertEquals(listOf(s1, s2), hits.map { it.slot }, "只有前两个标题含「中文」")
        assertTrue(hits.all { it.inTitle }, "标题命中必须标 inTitle")
        assertTrue(hits.all { it.titleMatches.isNotEmpty() })

        // 精确到「搜索」两个字
        val only = Search.search(c, Search.Query("搜索", Search.Field.TITLE))
        assertEquals(listOf(s1), only.map { it.slot })

        // 命中数统计（标题）
        assertEquals(2, Search.countHits(c, Search.Query("中文", Search.Field.TITLE)))
        // 中文没有大小写概念：勾了大小写敏感也照样命中 2 个
        assertEquals(2, Search.countHits(c, Search.Query("中文", Search.Field.TITLE, caseSensitive = true)))

        // 英文标题也能命中（不区分大小写）
        assertEquals(listOf(s3), Search.search(c, Search.Query("english", Search.Field.TITLE)).map { it.slot })
        assertEquals(emptyList<Int>(), Search.search(c, Search.Query("english", Search.Field.TITLE, caseSensitive = true)).map { it.slot })
    }

    @Test
    fun titleOnlySearchNeverNeedsBody() {
        val c = FakeCollection()
        val slot = c.addElement(title = "无匹配的标题", body = "<P>正文里有 needle 这个词</P>")
        assertEquals(0, Search.search(c, Search.Query("needle", Search.Field.TITLE)).size,
            "Field.TITLE 不能去正文里找")
        val bodyHits = Search.search(c, Search.Query("needle", Search.Field.BODY))
        assertEquals(listOf(slot), bodyHits.map { it.slot })
        assertEquals(1, bodyHits.first().bodyMatches.size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  2. 正文搜索 & 偏移口径
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun bodySearchOffsetsSliceWithExtractor() {
        val root = probe()
        val store = open(root)
        val newSlot = store.transaction {
            createElement(
                parentSlot = 7,
                type = ElementTypeValues.TOPIC,
                title = "偏移口径测试",
                body = "<P>中文正文前缀 supermemo 后缀</P>"
            )
        }
        assertTrue(newSlot > 0)
        store.reloadFromDisk()

        val body = store.body(newSlot)
        val plain = Search.plainText(body)
        assertEquals("中文正文前缀 supermemo 后缀", plain)

        val hits = Search.search(store, Search.Query("supermemo", Search.Field.BODY))
        val hit = hits.firstOrNull { it.slot == newSlot }
        assertNotNull(hit, "正文里应当命中 supermemo")
        val m = assertNotNull(hit.bodyMatch)
        assertEquals("supermemo", Extractor.sliceChars(plain, m.start, m.end),
            "返回的偏移必须能被 Extractor.sliceChars 切出命中词")
        assertTrue(m.start > 0, "命中前面有中文，码点偏移不可能是 0（按字节/UTF-16 会切错）")
        // 命中词是 ASCII，但前缀是中文：「中文正文前缀 」= 6 个汉字 + 1 个空格
        assertEquals(7, m.start)
        assertEquals(16, m.end, "supermemo 是 9 个码点：7 + 9 = 16")
        assertTrue(hit.snippet.contains("supermemo"))
        val (hs, he) = assertNotNull(hit.snippetHighlight)
        assertEquals("supermemo", hit.snippet.substring(hs, he))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 正则
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun regexSearchFindsChineseAndAscii() {
        val text = "第 12 天，supermemo 19 与 中文 混排"
        val q = Search.Query("supermemo\\s*\\d+", Search.Field.BODY, regex = true)
        val matches = Search.findInText(text, q)
        assertEquals(1, matches.size)
        assertEquals("supermemo 19", Extractor.sliceChars(text, matches[0].start, matches[0].end))

        val cn = Search.findInText(text, Search.Query("[\\u4e00-\\u9fff]{2}", regex = true))
        assertEquals(listOf("中文", "混排"), cn.map { Extractor.sliceChars(text, it.start, it.end) })

        // 正文里的正则（真实集合）
        val root = probe()
        val store = open(root)
        val slot = store.transaction {
            createElement(
                parentSlot = 7,
                type = 0,
                title = "正则正文",
                body = "<P>版本 supermemo 19 发布</P>"
            )
        }
        store.reloadFromDisk()
        val hits = Search.search(store, Search.Query("supermemo\\s*\\d+", Search.Field.BODY, regex = true))
        val hit = hits.firstOrNull { it.slot == slot }
        assertNotNull(hit)
        val m = assertNotNull(hit.bodyMatch)
        assertEquals("supermemo 19", Extractor.sliceChars(Search.plainText(store.body(slot)), m.start, m.end))
    }

    @Test
    fun invalidRegexIsRejectedWithoutThrowing() {
        val q = Search.Query("([unclosed", Search.Field.BODY, regex = true)
        assertNotNull(Search.validate(q), "坏正则要在 validate 里报错")
        assertEquals(emptyList<Search.Match>(), Search.findInText("anything", q), "findInText 不能抛异常")
        assertNull(Search.validate(Search.Query("ok")), "合法查询 validate 返回 null")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 大小写 / 全词
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun caseSensitiveAndInsensitiveDiffer() {
        val text = "Alpha alpha ALPHA"
        val insensitive = Search.Query("alpha", Search.Field.BODY)
        val sensitive = Search.Query("alpha", Search.Field.BODY, caseSensitive = true)
        assertEquals(3, Search.findInText(text, insensitive).size)
        assertEquals(1, Search.findInText(text, sensitive).size)
        assertEquals(listOf("alpha"), Search.findInText(text, sensitive).map { Extractor.sliceChars(text, it.start, it.end) })

        // 真实集合上同样成立
        val root = probe()
        val store = open(root)
        val slot = store.transaction {
            createElement(parentSlot = 7, type = 0, title = "大小写", body = "<P>Alpha alpha ALPHA</P>")
        }
        store.reloadFromDisk()
        val all = Search.search(store, insensitive).firstOrNull { it.slot == slot }
        val one = Search.search(store, sensitive).firstOrNull { it.slot == slot }
        assertEquals(3, assertNotNull(all).bodyMatches.size)
        assertEquals(1, assertNotNull(one).bodyMatches.size)
    }

    @Test
    fun wholeWordRejectsInnerSubstring() {
        val text = "中文 中华人民共和国 SuperMemo super"
        assertEquals(1, Search.findInText(text, Search.Query("中文", wholeWord = true)).size)
        assertEquals(0, Search.findInText(text, Search.Query("中", wholeWord = true)).size,
            "「中」在「中华人民共和国」里，不是整词")
        assertEquals(1, Search.findInText(text, Search.Query("super", wholeWord = true, caseSensitive = true)).size)
        assertEquals(2, Search.findInText(text, Search.Query("super")).size,
            "不勾整词时 Super 也算（不区分大小写）")

        // 正则 + 整词：「SuperMemo」「super」两侧都是空格/结尾，都属于整词
        val re = Search.Query("supermemo", regex = true, wholeWord = true)
        assertEquals(1, Search.findInText(text, re).size)
        // `super\\w*` 同时命中 SuperMemo 和末尾的 super；两个都是整词
        assertEquals(2, Search.findInText(text, Search.Query("super\\w*", regex = true, wholeWord = true)).size)
        // 不勾整词时 `super` 同时命中 SuperMemo 和末尾的 super
        assertEquals(2, Search.findInText(text, Search.Query("super", wholeWord = false)).size)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. HTML 安全的替换（纯函数）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun replaceInHtmlKeepsTags() {
        val html = "<P>AAA <SPAN class=extract>BBB</SPAN> CCC</P>"
        val plain = Search.plainText(html)
        val matches = Search.findInText(plain, Search.Query("BBB"))
        assertEquals(listOf("BBB"), matches.map { Extractor.sliceChars(plain, it.start, it.end) })

        val out = Search.replaceInHtml(html, matches, "ZZZ")
        assertEquals("<P>AAA <SPAN class=extract>ZZZ</SPAN> CCC</P>", out)
        assertEquals(1, Regex("<SPAN class=extract>").findAll(out).count(), "SPAN 开标签不能丢")
        assertEquals(1, Regex("</SPAN>").findAll(out).count(), "SPAN 闭标签不能丢")
        assertEquals("AAA ZZZ CCC", Search.plainText(out))
    }

    @Test
    fun replaceAcrossTagBoundaryKeepsTags() {
        val html = "foo<span>bar</span>"
        val plain = Search.plainText(html)
        assertEquals("foobar", plain)
        val matches = Search.findInText(plain, Search.Query("foobar"))
        assertEquals(1, matches.size)
        val out = Search.replaceInHtml(html, matches, "X")
        assertEquals("X<span></span>", out, "跨标签命中也不能把标签吞掉")
        assertTrue(out.contains("<span>") && out.contains("</span>"))
    }

    @Test
    fun replaceInTextHandlesDollarAndBackslash() {
        val text = "价格 \$5 与 \\ 反斜杠"
        val matches = Search.findInText(text, Search.Query("\$5"))
        assertEquals(1, matches.size)
        // 替换文本里的 $ / \ 不能被当成正则分组引用
        assertEquals("价格 [替换] 与 \\ 反斜杠", Search.replaceInText(text, matches, "[替换]"))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 片段 / 高亮 / 摘要
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun snippetHighlightPointsAtTheWord() {
        val plain = "0123456789".repeat(8) + " needle " + "abcdefghij".repeat(8)
        val m = Search.findInText(plain, Search.Query("needle")).single()
        val s = Search.snippetOf(plain, m)
        val (hs, he) = assertNotNull(s.highlight)
        assertEquals("needle", s.text.substring(hs, he))
        assertTrue(s.text.startsWith("…"), "前面被截断时要有省略号：${s.text.take(8)}")
        assertTrue(s.text.endsWith("…"), "后面被截断时要有省略号：${s.text.takeLast(8)}")
    }

    @Test
    fun charRangeOfHandlesSurrogatePairs() {
        val text = "😀中文"
        val m = Search.findInText(text, Search.Query("中文")).single()
        assertEquals(1, m.start, "码点下标：😀 占 1 个码点")
        assertEquals(3, m.end)
        val (s, e) = Search.charRangeOf(text, m)
        assertEquals(2, s, "UTF-16 下标：😀 占 2 个 char")
        assertEquals(4, e)
        assertEquals("中文", text.substring(s, e))
    }

    @Test
    fun previewOfIsPlainTextAndTruncated() {
        val body = "<P>" + "字".repeat(300) + "</P>"
        val preview = Search.previewOf(body, 200)
        assertTrue(preview.endsWith("…"))
        assertEquals(200, preview.length - 1, "200 个字符 + 一个省略号")
        assertFalse(preview.contains("<P>"), "摘要不能带标签")
        assertFalse(preview.contains("</P>"))

        assertEquals("短文本", Search.previewOf("<P>短文本</P>", 200))
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 单元素替换（真写盘）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun singleElementReplaceWritesDiskCorrectly() {
        val root = probe()
        val store = open(root)
        val slot = store.transaction {
            createElement(
                parentSlot = 7,
                type = ElementTypeValues.TOPIC,
                title = "替换测试",
                body = "<P>AAA <SPAN class=extract>BBB</SPAN> CCC</P>"
            )
        }
        store.reloadFromDisk()
        assertEquals("<P>AAA <SPAN class=extract>BBB</SPAN> CCC</P>", store.body(slot))

        val plan = Search.planReplace(
            reader = store,
            query = Search.Query("BBB", Search.Field.BODY),
            replacement = "ZZZ",
            scope = Search.Scope.SUBTREE,
            rootSlot = slot,
            replaceTitles = false
        )
        assertEquals(1, plan.slots)
        assertEquals(1, plan.totalReplacements)

        val report = Search.applyReplace(store.writerRef(), plan, setOf(slot))
        assertTrue(report.ok, "写盘失败：${report.error}")
        assertEquals(1, report.occurrences)

        // 重新从磁盘打开，确认真的落盘了
        val reopened = open(root)
        assertEquals("<P>AAA <SPAN class=extract>ZZZ</SPAN> CCC</P>", reopened.body(slot),
            "正文被替换，HTML 标签一个都不能坏")
        assertEquals("AAA ZZZ CCC", Search.plainText(reopened.body(slot)))
        assertEquals("替换测试", reopened.title(slot), "没勾替换标题时标题不动")

        // elements/<slot>.HTM 也要能读到新正文（putBody 的镜像文件）
        val htm = File(root, "elements${File.separator}$slot.HTM")
        assertTrue(htm.isFile, "elements/$slot.HTM 不存在")
        val htmText = htm.readText(Charsets.UTF_8)
        assertTrue(htmText.contains("ZZZ"), "elements/$slot.HTM 里没有替换后的文本：$htmText")
        assertTrue(htmText.contains("<SPAN class=extract>"), "镜像文件里的标签被破坏了：$htmText")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 全部替换：命中数 == 改动数
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun replaceAllCountMatchesOccurrences() {
        val root = probe()
        val store = open(root)
        val query = Search.Query("paragraph", Search.Field.BODY)
        val plan = Search.planReplace(store, query, "PARAGRAPH", Search.Scope.ALL)
        assertTrue(plan.totalReplacements > 0, "EXTEST 正文里应当有 paragraph")
        val expected = plan.totalReplacements

        // 先确认「预览前后集合没变」——这是下一条测试的正题，这里顺带断言
        val report = Search.applyReplace(store.writerRef(), plan)
        assertTrue(report.ok, "写盘失败：${report.error}")
        assertEquals(expected, report.occurrences, "改动数必须等于预览里的命中数")
        assertEquals(plan.slots, report.slotsChanged)

        // 重新打开：大写命中数 == 原命中数，小写 0
        val reopened = open(root)
        val upper = Search.search(reopened, Search.Query("PARAGRAPH", Search.Field.BODY))
        assertEquals(expected, upper.sumOf { it.bodyMatches.size },
            "替换后 PARAGRAPH 的命中数应等于替换前的 paragraph 命中数")
        val lower = Search.search(reopened, Search.Query("paragraph", Search.Field.BODY, caseSensitive = true))
        assertEquals(0, lower.sumOf { it.bodyMatches.size }, "小写 paragraph 应当一个不剩")

        // 标题没被改（replaceTitles = false）
        assertTrue(reopened.title(2).contains("paragraph"), "标题不该被改：${reopened.title(2)}")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  9. 预览不写盘（整集合 SHA-256 不变）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun previewDoesNotTouchDisk() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        val bodyBefore = store.body(2)

        val plan = Search.planReplace(store, Search.Query("paragraph", Search.Field.BODY), "PARAGRAPH", Search.Scope.ALL)
        assertTrue(plan.totalReplacements > 0)
        assertTrue(plan.entries.all { it.bodyAfter != null && it.bodyAfter != store.body(it.slot) })

        val after = TestFx.snapshot(root)
        assertEquals(before, after, "预览必须一个字节都不写（整集合 SHA-256 逐文件相同）")
        assertEquals(bodyBefore, store.body(2))
        assertTrue(TestFx.leftovers(root).isEmpty(), "不该留下 .tmp/.bak")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  10. 事务回滚
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun transactionFailureRollsBackReplace() {
        val root = probe()
        val store = open(root)
        val before = TestFx.snapshot(root)
        val bodyBefore = store.body(2)
        val plan = Search.planReplace(store, Search.Query("paragraph", Search.Field.BODY), "PARAGRAPH", Search.Scope.ALL)
        assertTrue(plan.totalReplacements > 0)

        val throwing = ThrowingWriter(store)
        val report = Search.applyReplace(throwing, plan)
        assertFalse(report.ok, "事务抛异常时报告必须失败")
        assertTrue(report.error?.contains("rollback probe") == true, "错误信息里应有原始异常：${report.error}")

        // 磁盘一个字节不动
        assertEquals(before, TestFx.snapshot(root), "回滚后整集合 SHA-256 必须与写前完全相同")
        val reopened = open(root)
        assertEquals(bodyBefore, reopened.body(2))
        val plainHits = Search.search(
            reopened,
            Search.Query("PARAGRAPH", Search.Field.BODY, caseSensitive = true)
        ).firstOrNull { it.slot == 2 }
        assertNull(plainHits, "回滚后不应该出现 PARAGRAPH")
        assertTrue(TestFx.leftovers(root).isEmpty(), "回滚后不该留下 .tmp/.bak")
    }

    // ══════════════════════════════════════════════════════════════════════
    //  11. 范围（子树 / 浏览器筛选结果）
    // ══════════════════════════════════════════════════════════════════════

    @Test
    fun scopeSubtreeAndBrowserFilterAreHonoured() {
        val root = probe()
        val store = open(root)

        assertEquals(listOf(7, 8, 9, 10, 11), Search.subtreeSlots(store, 7))
        assertEquals(listOf(2, 3, 4, 5, 6), Search.subtreeSlots(store, 2))
        assertEquals(emptyList<Int>(), Search.subtreeSlots(store, 0))
        assertEquals(emptyList<Int>(), Search.subtreeSlots(store, 99))

        // 子树范围：只有 2..6 里的正文能被找到
        val subHits = Search.search(
            store,
            Search.Query("paragraph", Search.Field.BODY),
            scope = Search.Scope.SUBTREE,
            rootSlot = 2
        )
        assertTrue(subHits.isNotEmpty())
        assertTrue(subHits.all { it.slot in 2..6 }, "子树范围越界：${subHits.map { it.slot }}")

        // 「浏览器筛选结果」= 调用方给的槽位
        val filtered = Search.search(
            store,
            Search.Query("paragraph", Search.Field.BODY),
            scope = Search.Scope.BROWSER_FILTER,
            filteredSlots = listOf(2, 3)
        )
        assertEquals(listOf(2, 3), filtered.map { it.slot })

        // 只找未退役：root 是 Concept +1=2（退役语义上 isRetired=false），
        // 但 11 个活元素都该出现，槽位 12/13 是空槽（不在 allSlots 里）
        val all = Search.slotsFor(store, Search.Scope.ALL)
        assertEquals(store.allSlots(), all)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  小工具
    // ══════════════════════════════════════════════════════════════════════

    /**
     * `CollectionWriter` 视图：`Search.applyReplace` 的入参是接口类型。
     * CollectionStore 本身就是 CollectionWriter，这里只是显式转换一下，
     * 让测试代码与应用代码（`controller.writer`）走同一条路径。
     */
    private fun CollectionStore.writerRef(): CollectionWriter = this
}

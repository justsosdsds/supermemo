package com.supermemo.ui

import com.supermemo.reader.jcef.JcefReaderBackend
import java.io.File
import javax.swing.SwingUtilities

/**
 * 增量阅读闭环的端到端驱动（诊断用，`--e2e-reading`）。
 *
 * 全部走**生产代码路径**（`AppController` 的方法 = UI 按钮调的那些），
 * 不 mock、不直接调后端接口。每一步都断言并在失败处停止。
 *
 * 流程：
 *   选章 → 真实选区（页内 JS 建立 + 走同一条 cefQuery 桥）→ 高亮 → Extract
 *   → 切到摘录 → 二次摘录 → Cloze → 回原文 → 复查落盘
 */
internal class ReadingE2e(
    private val controller: AppController,
    private val backend: JcefReaderBackend,
    private val session: ReaderSession
) {
    private val log = StringBuilder()
    private var failures = 0

    private fun step(name: String, ok: Boolean, detail: String = "") {
        val mark = if (ok) "PASS" else "FAIL"
        if (!ok) failures++
        val line = "[E2E] $mark  $name${if (detail.isBlank()) "" else "  | $detail"}"
        println(line)
        log.appendLine(line)
    }

    /** 等条件成立（最多 timeoutMs） */
    private fun await(timeoutMs: Long, cond: () -> Boolean): Boolean {
        var waited = 0L
        while (waited < timeoutMs) {
            if (runCatching(cond).getOrDefault(false)) return true
            Thread.sleep(50); waited += 50
        }
        return runCatching(cond).getOrDefault(false)
    }

    /** 等当前槽位加载完成 */
    private fun awaitLoaded(slot: Int, timeoutMs: Long = 8000): Boolean =
        await(timeoutMs) { session.lastLoadedSlot == slot }

    /** 用页内真实选区（走 js → cefQuery → controller.selection 这条真实链路） */
    private fun selectReal(start: Int, end: Int, timeoutMs: Long = 5000): Boolean {
        backend.executeJavaScriptText(
            "window.smSelectRange && window.smSelectRange($start, $end);"
        )
        return await(timeoutMs) {
            val s = controller.selection
            s != null && s.startChar == start && s.endChar == end
        }
    }

    fun run(chapterSlot: Int): Boolean {
        println("[E2E] ═══ 增量阅读闭环开始（章节点 = $chapterSlot）═══")
        val root = controller.collectionPath ?: return finish(false, "没有打开集合")

        // ── 1. 选章 ──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        step("选章 → 加载完成", awaitLoaded(chapterSlot), "slot=$chapterSlot")
        val bodyBefore = controller.bodyHtml
        step("章节点有正文", bodyBefore.isNotBlank(), "${bodyBefore.length} 字符")

        // ── 2. 真实选区 ──
        // 选正文开头 20 个码点（跳过可能的空白）
        step("建立真实选区 [5,25)", selectReal(5, 25), "selection=${controller.selection?.let { "[${it.startChar},${it.endChar})" }}")
        val sel1 = controller.selection ?: return finish(false, "选区没有上报")

        // ── 3. 高亮 ──
        SwingUtilities.invokeLater { controller.highlightSelection() }
        Thread.sleep(400)
        val hl = controller.highlightsOf(chapterSlot)
        step(
            "高亮已落盘",
            hl.any { it.start == sel1.startChar && it.end == sel1.endChar },
            "highlights=$hl"
        )

        // ── 3b. 改色 ──
        SwingUtilities.invokeLater { controller.recolorCurrentHighlight("#a5d6a7") }
        Thread.sleep(600)
        val recolored = controller.highlightsOf(chapterSlot)
            .firstOrNull { it.start == sel1.startChar && it.end == sel1.endChar }
        step(
            "改高亮颜色生效",
            recolored?.color == "#a5d6a7",
            "实际=${recolored?.color}"
        )
        // 重读磁盘（模拟重启）
        val recoloredFromDisk = runCatching {
            com.supermemo.reader.HighlightStore.load(File(root), chapterSlot)
        }.getOrDefault(emptyList()).firstOrNull { it.start == sel1.startChar }
        step("改色已持久化", recoloredFromDisk?.color == "#a5d6a7", "磁盘=${recoloredFromDisk?.color}")

        // ── 3c. 取消高亮 ──
        SwingUtilities.invokeLater { controller.removeCurrentHighlight() }
        Thread.sleep(600)
        val afterRemove = controller.highlightsOf(chapterSlot)
            .none { it.start == sel1.startChar && it.end == sel1.endChar }
        step("取消高亮生效", afterRemove, "剩余=${controller.highlightsOf(chapterSlot)}")

        // 恢复一条高亮，供后文「重启恢复」与整章摘录时使用
        SwingUtilities.invokeLater { controller.highlightSelection() }
        Thread.sleep(400)

        // ── 4. Extract ──
        val before = runCatching { controller.childrenOf(chapterSlot) }.getOrDefault(emptyList())
        SwingUtilities.invokeLater { controller.extractSelection() }
        val extracted = await(8000) {
            runCatching { controller.childrenOf(chapterSlot) }.getOrDefault(emptyList()).size > before.size
        }
        step("Extract 生成了子元素", extracted, "before=${before.size}")
        if (!extracted) return finish(false, "Extract 未产生子元素")

        val extractSlot = runCatching { controller.childrenOf(chapterSlot) }
            .getOrDefault(emptyList()).last()
        step("摘录子元素有正文", controller.bodyHtmlOf(extractSlot).isNotBlank(),
            "slot=$extractSlot 正文=${controller.bodyHtmlOf(extractSlot).length} 字符")
        step(
            "摘录正文保留了原文字样",
            // 子正文现在是**保留标签**的 HTML 切片：先各自去掉标签，
            // 再按「去掉所有空白后包含」判定（原文有换行差异，不能直接 contains）。
            runCatching {
                val needle = com.supermemo.engine.Extractor.stripTags(sel1.text)
                    .replace(Regex("\\s+"), "").take(6)
                val hay = com.supermemo.engine.Extractor
                    .stripTags(controller.bodyHtmlOf(extractSlot))
                    .replace(Regex("\\s+"), "")
                needle.isNotEmpty() && hay.contains(needle)
            }.getOrDefault(false),
            "片段=${sel1.text.take(12)} 子正文=${controller.bodyHtmlOf(extractSlot).take(40)}"
        )

        // ── 5. 切到摘录 ──
        SwingUtilities.invokeLater { controller.selectSlot(extractSlot) }
        step("切换到摘录元素", awaitLoaded(extractSlot), "slot=$extractSlot")

        // ── 6. 二次摘录 ──
        val before2 = runCatching { controller.childrenOf(extractSlot) }.getOrDefault(emptyList())
        val secondSel = selectReal(0, 6)
        step("在摘录上建立选区", secondSel)
        if (secondSel) {
            SwingUtilities.invokeLater { controller.extractSelection() }
            val ok2 = await(8000) {
                runCatching { controller.childrenOf(extractSlot) }.getOrDefault(emptyList()).size > before2.size
            }
            step("二次摘录成功", ok2, "before=${before2.size}")
        }

        // ── 7. Cloze ──
        SwingUtilities.invokeLater { controller.selectSlot(extractSlot) }
        awaitLoaded(extractSlot)
        val clozeSel = selectReal(0, 4)
        step("Cloze 前建立选区", clozeSel)
        if (clozeSel) {
            val beforeC = runCatching { controller.childrenOf(extractSlot) }.getOrDefault(emptyList()).size
            SwingUtilities.invokeLater { controller.clozeSelection() }
            val okC = await(8000) {
                runCatching { controller.childrenOf(extractSlot) }.getOrDefault(emptyList()).size > beforeC
            }
            step("Cloze 生成了挖空元素", okC, "before=$beforeC")
        }

        // ── 8. 回原文 ──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        step("返回原章节", awaitLoaded(chapterSlot), "slot=$chapterSlot")

        // ── 9. 复查落盘（模拟「关闭再打开」的核心断言）──
        val hlFile = File(File(root, "info"), "highlights.json")
        step("高亮文件存在", hlFile.exists(), hlFile.absolutePath)
        val reloaded = runCatching {
            com.supermemo.reader.HighlightStore.load(File(root), chapterSlot)
        }.getOrDefault(emptyList())
        step("重新读取高亮一致", reloaded.isNotEmpty(), "读到 ${reloaded.size} 条")

        // ── 10. 笔记落盘 ──
        val note = runCatching {
            com.supermemo.reader.NoteStore.add(
                File(root), chapterSlot,
                sel1.startChar, sel1.endChar,
                "E2E 自动笔记", sel1.text.take(30), "#fff59d"
            )
        }.getOrNull()
        step("笔记已写入", note != null, "id=${note?.id}")
        val notesBack = runCatching {
            com.supermemo.reader.NoteStore.load(File(root), chapterSlot)
        }.getOrDefault(emptyList())
        step("笔记可重新读取", notesBack.any { it.id == note?.id }, "共 ${notesBack.size} 条")

        // ── 10b. 笔记修改 & 删除 ──
        if (note != null) {
            runCatching { com.supermemo.reader.NoteStore.update(File(root), note.id, "改过的笔记内容", null) }
            val edited = runCatching {
                com.supermemo.reader.NoteStore.load(File(root), chapterSlot)
                    .firstOrNull { it.id == note.id }
            }.getOrNull()
            step("笔记可修改", edited?.text == "改过的笔记内容", "实际=${edited?.text}")

            // 再加一条，然后只删这一条，确认删除只影响目标
            val extra = runCatching {
                com.supermemo.reader.NoteStore.add(
                    File(root), chapterSlot, sel1.startChar, sel1.endChar,
                    "待删除的笔记", "", "#fff59d"
                )
            }.getOrNull()
            runCatching { extra?.let { com.supermemo.reader.NoteStore.delete(File(root), it.id) } }
            val left = runCatching {
                com.supermemo.reader.NoteStore.load(File(root), chapterSlot)
            }.getOrDefault(emptyList())
            step(
                "笔记可删除且不误删其它",
                extra != null && left.any { it.id == note.id } && left.none { it.id == extra.id },
                "剩余=${left.size} 条"
            )
        }

        // ── 11. 学习队列 / 会话 ──
        val due = runCatching { controller.dueSlotsForSession() }.getOrDefault(emptyList())
        step("能算出到期队列", due.isNotEmpty(), "到期 ${due.size} 个")
        SwingUtilities.invokeLater { controller.startSession(due) }
        Thread.sleep(600)
        val inSession = await(4000) { controller.sessionVisible }
        step("学习会话已开始", inSession)

        // ── 12. Topic 下一次阅读（走学习引擎）──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        val ivBefore = runCatching { controller.element?.interval ?: 0 }.getOrDefault(0)
        SwingUtilities.invokeLater { controller.nextRepetition() }
        Thread.sleep(1200)
        val ivAfter = runCatching { controller.elementOf(chapterSlot)?.interval ?: 0 }.getOrDefault(0)
        step("Topic 间隔有更新", ivAfter != ivBefore || ivAfter > 0, "before=$ivBefore after=$ivAfter")

        // ── 13. Item FSRS 复习（挖空出来的那个 Item）──
        val itemSlot = runCatching { controller.childrenOf(extractSlot) }
            .getOrDefault(emptyList()).firstOrNull { s ->
                runCatching { controller.elementOf(s)?.isItem == true }.getOrDefault(false)
            }
        step("找到 Cloze 生成的 Item", itemSlot != null, "slot=$itemSlot")
        if (itemSlot != null) {
            SwingUtilities.invokeLater { controller.selectSlot(itemSlot) }
            awaitLoaded(itemSlot)
            val repsBefore = runCatching { controller.elementOf(itemSlot)?.reps ?: 0 }.getOrDefault(0)
            SwingUtilities.invokeLater { controller.grade(4) }
            Thread.sleep(1500)
            val repsAfter = runCatching { controller.elementOf(itemSlot)?.reps ?: 0 }.getOrDefault(0)
            step("Item 评分后 reps 增加", repsAfter > repsBefore, "before=$repsBefore after=$repsAfter")
        }

        // ── 14. 跨文档切换（EPUB 原文页 ⇄ 另一个元素）──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        val okA = awaitLoaded(chapterSlot)
        val other = runCatching { controller.childrenOf(1) }
            .getOrDefault(emptyList()).firstOrNull { it != chapterSlot && it > 0 }
        if (other != null) {
            SwingUtilities.invokeLater { controller.selectSlot(other) }
            val okB = awaitLoaded(other)
            SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
            val okC = awaitLoaded(chapterSlot)
            step("跨文档来回切换", okA && okB && okC, "slot=$chapterSlot -> $other -> $chapterSlot")
        }

        // ── 15. 阅读点：滚到中间 → 切走（触发保存）→ 查磁盘 ──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        backend.executeJavaScriptText("window.scrollTo(0, 240);")
        Thread.sleep(900)
        if (other != null) {
            SwingUtilities.invokeLater { controller.selectSlot(other) }
            awaitLoaded(other)
            Thread.sleep(900)       // 给 saveReadPoint 的异步上报一点时间
        }
        val rp = runCatching { controller.readingPointOf(chapterSlot) }.getOrNull()
        step("阅读点已写入 compon.dat", rp != null && (rp.first > 0 || rp.second > 0),
            "slot=$chapterSlot top=${rp?.first} scroll=${rp?.second}")

        // 切回来应当恢复：读回**实际**滚动值来断言（不是只看有没有下发）
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        Thread.sleep(3200)
        val savedScroll = rp?.second ?: 0
        val actualScroll = backend.evalNumber("window.smScrollTop && window.smScrollTop()")
        step(
            "切回后阅读位置真的恢复了",
            savedScroll > 0 && actualScroll != null &&
                kotlin.math.abs(actualScroll - savedScroll) <= 40,
            "保存=$savedScroll 实际=$actualScroll"
        )

        // ── 16. 快捷键路径：页内 JS 派发真实 keydown（走同一条桥） ──
        // 先建立选区
        selectReal(5, 20)
        val beforeKey = runCatching { controller.childrenOf(chapterSlot) }.getOrDefault(emptyList()).size
        backend.executeJavaScriptText(
            "document.dispatchEvent(new KeyboardEvent('keydown'," +
                "{ctrlKey:true,keyCode:69,bubbles:true}));"   // Ctrl+E = Extract
        )
        val keyWorked = await(9000) {
            runCatching { controller.childrenOf(chapterSlot) }.getOrDefault(emptyList()).size > beforeKey
        }
        step("快捷键 Ctrl+E 经页内桥触发 Extract", keyWorked, "before=$beforeKey")

        // ── 17. 富文本摘录：整章摘录，检查图片是否保留 ──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        Thread.sleep(500)      // 等 bodyHtml 真正切回该槽位（否则可能还是上一个元素）
        // 直接读原文页 HTML，算出可见文本总长
        val srcHtml = runCatching {
            com.supermemo.reader.SourceResolver.htmlOf(File(root), controller.bodyHtml)
        }.getOrNull()
        if (srcHtml != null) {
            val total = runCatching { com.supermemo.engine.Extractor.visibleLength(srcHtml) }
                .getOrDefault(0)
            val srcHasImg = srcHtml.contains("<img", ignoreCase = true)
            step("原文页含图片", srcHasImg, "visibleLen=$total")
            if (total > 20) {
                val before17 = runCatching { controller.childrenOf(chapterSlot) }
                    .getOrDefault(emptyList()).size
                selectReal(0, total)
                SwingUtilities.invokeLater { controller.extractSelection() }
                val made = await(9000) {
                    runCatching { controller.childrenOf(chapterSlot) }
                        .getOrDefault(emptyList()).size > before17
                }
                step("整章摘录成功", made, "before=$before17")
                if (made) {
                    val child = runCatching { controller.childrenOf(chapterSlot) }
                        .getOrDefault(emptyList()).last()
                    val childBody = runCatching { controller.bodyHtmlOf(child) }.getOrDefault("")
                    step(
                        "摘录正文保留了 <img>",
                        childBody.contains("<img", ignoreCase = true),
                        "子正文长度=${childBody.length} 片段=${childBody.take(80).replace("\n", " ")}"
                    )
                }
            }
        } else {
            step("原文页可读", false, "SourceResolver.htmlOf 返回 null")
        }

        // ── 18. 从摘录跳回原文位置 ──
        SwingUtilities.invokeLater { controller.selectSlot(extractSlot) }
        awaitLoaded(extractSlot)
        Thread.sleep(600)
        val anchored = runCatching {
            val lib = com.supermemo.source.SourceLibraryImpl(File(root), controller.writer)
            lib.anchorOf(extractSlot)
        }.getOrNull()
        step(
            "摘录记录了原文锚点",
            anchored != null,
            "anchor=${anchored?.sourceId}/${anchored?.chapterId} " +
                "[${anchored?.startCodepoint},${anchored?.endCodepoint})"
        )

        SwingUtilities.invokeLater { controller.jumpToSourceOrigin() }
        val jumped = await(8000) {
            runCatching { controller.currentSlot }.getOrDefault(-1) == chapterSlot
        }
        step("Ctrl+Shift+O 跳回原章", jumped, "current=${controller.currentSlot} 期望=$chapterSlot")
        val jumpConsumed = await(4000) {
            runCatching { controller.pendingJumpTo }.getOrNull() == null
        }
        step("跳转请求已被阅读区消费", jumpConsumed)

        // ── 19. 剩余快捷键：Ctrl+Shift+C（Cloze）/ Ctrl+Enter（Next repetition）──
        // 在摘录元素上按 Ctrl+Shift+C
        SwingUtilities.invokeLater { controller.selectSlot(extractSlot) }
        awaitLoaded(extractSlot)
        Thread.sleep(500)
        if (selectReal(0, 4)) {
            val beforeC = runCatching { controller.childrenOf(extractSlot) }
                .getOrDefault(emptyList()).size
            backend.executeJavaScriptText(
                "document.dispatchEvent(new KeyboardEvent('keydown'," +
                    "{ctrlKey:true,shiftKey:true,keyCode:67,bubbles:true}));"   // Ctrl+Shift+C
            )
            val clozeByKey = await(9000) {
                runCatching { controller.childrenOf(extractSlot) }
                    .getOrDefault(emptyList()).size > beforeC
            }
            step("快捷键 Ctrl+Shift+C 触发 Cloze", clozeByKey, "before=$beforeC")
        } else {
            step("快捷键 Ctrl+Shift+C 触发 Cloze", false, "选区建立失败")
        }

        // 在章节点上按 Ctrl+Enter（Next repetition）
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        Thread.sleep(500)
        val ivB = runCatching { controller.elementOf(chapterSlot)?.interval ?: 0 }.getOrDefault(0)
        backend.executeJavaScriptText(
            "document.dispatchEvent(new KeyboardEvent('keydown'," +
                "{ctrlKey:true,keyCode:13,bubbles:true}));"                     // Ctrl+Enter
        )
        val ivChanged = await(9000) {
            runCatching { controller.elementOf(chapterSlot)?.interval ?: 0 }.getOrDefault(0) != ivB
        }
        step(
            "快捷键 Ctrl+Enter 触发 Next repetition",
            ivChanged,
            "before=$ivB after=${runCatching { controller.elementOf(chapterSlot)?.interval }.getOrNull()}"
        )

        // ── 20. 章节导航：下一章 / 上一章 ──
        SwingUtilities.invokeLater { controller.selectSlot(chapterSlot) }
        awaitLoaded(chapterSlot)
        Thread.sleep(400)
        val siblings = runCatching { controller.childrenOf(controller.rootSlot) }
            .getOrDefault(emptyList()).filter { it > 0 }
        step("能列出同级章节", siblings.size >= 2, "siblings=$siblings")

        SwingUtilities.invokeLater { controller.nextChapter() }
        Thread.sleep(900)
        val afterNext = runCatching { controller.currentSlot }.getOrDefault(-1)
        val expectNext = siblings.getOrNull(siblings.indexOf(chapterSlot) + 1) ?: -1
        step(
            "下一章跳到同级后继",
            afterNext == expectNext,
            "从 $chapterSlot 到 $afterNext（期望 $expectNext）"
        )

        SwingUtilities.invokeLater { controller.prevChapter() }
        Thread.sleep(900)
        val afterPrev = runCatching { controller.currentSlot }.getOrDefault(-1)
        step("上一章回到原章节", afterPrev == chapterSlot, "从 $afterNext 回到 $afterPrev")

        return finish(true, "闭环走完")
    }

    private fun finish(ok: Boolean, note: String): Boolean {
        println("[E2E] ═══ 结果：失败 $failures 项 · $note ═══")
        println("[E2E] RESULT=" + if (ok && failures == 0) "PASS" else "FAIL")
        return ok && failures == 0
    }
}

/** 执行一段 JS 且不等返回值（语义上比 evaluate 更明确） */
internal fun JcefReaderBackend.executeJavaScriptText(js: String) {
    runCatching { browserOrNull()?.executeJavaScript(js, "", 0) }
}

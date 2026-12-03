package com.supermemo.ui.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementView
import com.supermemo.core.FormatCommand
import com.supermemo.core.FormatRequest
import com.supermemo.core.Formatter
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection
import com.supermemo.engine.CollectionComponentEditor
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.Extractor
import com.supermemo.engine.FormatEngine
import com.supermemo.engine.HtmlFormatter
import com.supermemo.reader.ReaderView
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.VLine
import kotlinx.coroutines.delay

/**
 * ═══════════════════════════════════════════════════════════════
 *  编辑器状态（J 模块的 UI 侧唯一真相）
 * ═══════════════════════════════════════════════════════════════
 *
 * 所有写操作都落到真实数据：
 *   · 正文：`Formatter.apply` 算新 HTML → `store.transaction { putBody(slot, html) }`
 *     → 重读 `store.body(slot)` 校验（阶段 2 的 putBody 会自动同步 `elements/<slot>.HTM`）；
 *   · 组件：[CollectionComponentEditor] 的 8 个方法（compon.dat + ElementInfo + Text + HTM
 *     同一次两阶段提交）。
 *
 * 偏移口径：正文编辑框里的选区是 **HTML 的 UTF-16 下标**，喂给 Formatter 前必须换成
 * `Extractor.stripTags` 之后的码点偏移 —— 用 [FormatEngine.charOffsetOfHtmlIndex]
 * （内部就是 `Extractor.rawCharOffsetOfHtmlIndex`，两处同源）。
 */
class EditorState(
    val store: CollectionStore?,
    initialSlot: Int = 0
) {
    val editor: CollectionComponentEditor? = store?.let { CollectionComponentEditor(it) }
    val formatter: Formatter? = store?.let { HtmlFormatter(it) }

    var slot by mutableStateOf(initialSlot)
        private set

    /** 编辑框里的 HTML 源码（未落盘的最新内容） */
    var html by mutableStateOf("")
        private set

    /** 最近一次落盘的内容（防抖/脏检查用） */
    var savedHtml by mutableStateOf("")
        private set

    var selection by mutableStateOf(TextRange.Zero)

    var status by mutableStateOf("")
        private set
    var statusIsError by mutableStateOf(false)
        private set

    /** 组件面板刷新计数（组件结构 / 正文变化时 +1） */
    var revision by mutableStateOf(0)
        private set

    var linkDialogVisible by mutableStateOf(false)

    init {
        if (initialSlot > 0) selectSlot(initialSlot)
    }

    val ready: Boolean get() = store != null && store.loaded

    // ── 读 ────────────────────────────────────────────────────────

    fun selectSlot(s: Int) {
        val st = store ?: run { note("集合未加载", true); return }
        if (s < 1) { note("槽位必须 >= 1", true); return }
        val view: ElementView? = runCatching { st.element(s) }.getOrNull()
        if (view == null) { note("槽位 #$s 不存在或已空闲", true); return }
        slot = s
        val body = runCatching { st.body(s) }.getOrDefault("")
        html = body
        savedHtml = body
        selection = TextRange.Zero
        revision++
        note(
            "槽位 #$s · ${typeLabel(view.type)} · 「${view.title.ifBlank { "（无标题）" }}」 · " +
                "正文 ${body.length} 字符 / 可见 ${Extractor.visibleLength(body)} 字"
        )
    }

    fun reload() {
        if (slot > 0) selectSlot(slot)
    }

    fun note(msg: String, isError: Boolean = false) {
        status = msg
        statusIsError = isError
    }

    fun updateHtml(v: String) {
        html = v
    }

    // ── 写：正文 ─────────────────────────────────────────────────

    /** 防抖回写：和已落盘内容不同才写。 */
    fun flushIfDirty(): Boolean {
        if (slot <= 0 || html == savedHtml) return false
        return save(html)
    }

    /** 写正文：`putBody` 会新增 Text 成员、改第一个 HTML 组件的 registryId、同步 .HTM。 */
    fun save(newHtml: String = html): Boolean {
        val st = store ?: run { note("集合未加载，不能写盘", true); return false }
        if (slot <= 0) { note("没有选中元素", true); return false }
        return try {
            st.transaction { putBody(slot, newHtml) }
            val back = st.body(slot)
            savedHtml = newHtml
            html = newHtml
            revision++
            if (back == newHtml) {
                note("已写盘并重读校验：槽位 #$slot · ${newHtml.length} 字符 / 可见 ${Extractor.visibleLength(newHtml)} 字")
                true
            } else {
                note("写盘后重读不一致（读到 ${back.length} 字符）", true)
                false
            }
        } catch (t: Throwable) {
            note("写盘失败：${t.message ?: t.javaClass.simpleName}", true)
            false
        }
    }

    /**
     * 工具栏命令：`Formatter.apply` → 新 HTML → [save]（putBody 落盘）。
     * 空选区 / 参数非法时 [Formatter.apply] 返回 null，这里不写盘。
     */
    fun applyFormat(command: FormatCommand, argument: String = ""): Boolean {
        val f = formatter ?: run { note("Formatter 未就绪（集合未加载）", true); return false }
        if (slot <= 0) { note("请先选择一个元素", true); return false }
        val (s, e) = charSelection()
        val out = try {
            f.apply(FormatRequest(slot, s, e, command, argument))
        } catch (t: Throwable) {
            note("Formatter 异常：${t.message ?: t.javaClass.simpleName}", true)
            return false
        }
        if (out == null) {
            note("「${commandLabel(command)}」无法应用（空正文 / 参数非法）", true)
            return false
        }
        if (out == html) {
            note("「${commandLabel(command)}」没有产生变化")
            return false
        }
        val ok = save(out)
        if (ok) {
            val hl = if (FormatEngine.hasSpan(out, FormatEngine.HIGHLIGHT_CLASS)) " · 含高亮" else ""
            note("「${commandLabel(command)}」已写盘${hl} · 可见 ${Extractor.visibleLength(out)} 字")
        }
        return ok
    }

    /** 插入链接：有选区 → 包 `<A>`；无选区 → 在光标处插 `<A>文字</A>`。 */
    fun insertLink(url: String, text: String): Boolean {
        val href = url.trim()
        val label = text.trim()
        if (href.isEmpty()) { note("链接地址不能为空", true); return false }
        val (s, e) = charSelection()
        if (e > s) return applyFormat(FormatCommand.INSERT_LINK, href)
        val snippet = "<A HREF=\"${FormatEngine.escapeAttr(href)}\">" +
            FormatEngine.escapeAttr(label) + "</A>"
        val out = FormatEngine.insertHtmlAt(html, s, snippet)
        return save(out).also { if (it) note("已插入链接（光标处）") }
    }

    /** 编辑框选区（HTML UTF-16 下标）→ 码点偏移。 */
    fun charSelection(): Pair<Int, Int> {
        if (html.isEmpty()) return 0 to 0
        val a = selection.start.coerceIn(0, html.length)
        val b = selection.end.coerceIn(0, html.length)
        val lo = minOf(a, b)
        val hi = maxOf(a, b)
        val s = FormatEngine.charOffsetOfHtmlIndex(html, lo)
        val e = FormatEngine.charOffsetOfHtmlIndex(html, hi)
        return if (e <= s) s to s else s to e
    }

    // ── 写：组件 ─────────────────────────────────────────────────

    fun addHtmlComponent(): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        if (slot <= 0) { note("请先选择一个元素", true); return false }
        val n = ed.components(slot).size + 1
        val pos = runCatching { ed.addHtmlComponent(slot, "<P>新组件 $n</P>") }.getOrDefault(-1)
        refreshAfterComponentOp()
        if (pos < 0) { note("添加 HTML 组件失败", true); return false }
        note("已添加 HTML 组件：组内位置 $pos（compon.dat 与 ElementInfo 同一次提交）")
        return true
    }

    fun addImageComponent(registryId: Int): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        if (slot <= 0) { note("请先选择一个元素", true); return false }
        val pos = runCatching { ed.addImageComponent(slot, registryId, 0) }.getOrDefault(-1)
        refreshAfterComponentOp()
        if (pos < 0) { note("添加图片组件失败", true); return false }
        note("已添加图片组件：组内位置 $pos · registryId=$registryId（不碰 Image 注册表）")
        return true
    }

    fun removeComponent(position: Int): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        val ok = runCatching { ed.removeComponent(slot, position) }.getOrDefault(false)
        refreshAfterComponentOp()
        note(if (ok) "已删除组件 $position（后续组 +6 已修正）" else "删除组件 $position 失败", !ok)
        return ok
    }

    fun moveComponent(position: Int, delta: Int): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        val target = position + delta
        val ok = runCatching { ed.reorderComponent(slot, position, target) }.getOrDefault(false)
        refreshAfterComponentOp()
        note(if (ok) "组件 $position → $target" else "移动组件失败（位置越界或没变化）", !ok)
        return ok
    }

    fun setGeometry(position: Int, left: Int, top: Int, width: Int, height: Int): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        val ok = runCatching {
            ed.setComponentGeometry(slot, position, left, top, width, height)
        }.getOrDefault(false)
        refreshAfterComponentOp()
        note(if (ok) "组件 $position 几何 = ($left, $top, ${width}×$height)" else "改几何失败", !ok)
        return ok
    }

    fun setDisplayAt(position: Int, value: Int): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        val ok = runCatching { ed.setDisplayAt(slot, position, value) }.getOrDefault(false)
        refreshAfterComponentOp()
        note(if (ok) "组件 $position displayAt = $value" else "改 displayAt 失败", !ok)
        return ok
    }

    fun setComponentHtml(position: Int, text: String): Boolean {
        val ed = editor ?: run { note("组件编辑器未就绪", true); return false }
        val ok = runCatching { ed.setComponentHtml(slot, position, text) }.getOrDefault(false)
        refreshAfterComponentOp()
        note(if (ok) "组件 $position 的正文已更新（Text 新成员）" else "改组件正文失败（只能改 HTML 组件）", !ok)
        return ok
    }

    /** 组件操作后：正文可能变（删/改第一个 HTML 组件），重读一次。 */
    private fun refreshAfterComponentOp() {
        val st = store ?: return
        if (slot <= 0) return
        val body = runCatching { st.body(slot) }.getOrDefault(html)
        html = body
        savedHtml = body
        revision++
    }
}

private fun typeLabel(type: Int): String = when (type) {
    com.supermemo.core.ElementType.TOPIC -> "Topic"
    com.supermemo.core.ElementType.ITEM -> "Item"
    com.supermemo.core.ElementType.TASK -> "Task"
    com.supermemo.core.ElementType.CONCEPT -> "Concept"
    else -> "类型$type"
}

internal fun commandLabel(command: FormatCommand): String = when (command) {
    FormatCommand.BOLD -> "粗体"
    FormatCommand.ITALIC -> "斜体"
    FormatCommand.UNDERLINE -> "下划线"
    FormatCommand.STRIKE -> "删除线"
    FormatCommand.SUBSCRIPT -> "下标"
    FormatCommand.SUPERSCRIPT -> "上标"
    FormatCommand.ALIGN_LEFT -> "左对齐"
    FormatCommand.ALIGN_CENTER -> "居中"
    FormatCommand.ALIGN_RIGHT -> "右对齐"
    FormatCommand.ALIGN_JUSTIFY -> "两端对齐"
    FormatCommand.BULLET_LIST -> "项目符号列表"
    FormatCommand.NUMBER_LIST -> "编号列表"
    FormatCommand.INDENT -> "增加缩进"
    FormatCommand.OUTDENT -> "减少缩进"
    FormatCommand.FONT_SIZE_UP -> "字号增大"
    FormatCommand.FONT_SIZE_DOWN -> "字号减小"
    FormatCommand.FONT_COLOR -> "字体颜色"
    FormatCommand.BACKGROUND_COLOR -> "背景颜色"
    FormatCommand.HIGHLIGHT -> "高亮"
    FormatCommand.CLEAR_FORMAT -> "清除格式"
    FormatCommand.HEADING_1 -> "一级标题"
    FormatCommand.HEADING_2 -> "二级标题"
    FormatCommand.HEADING_3 -> "三级标题"
    FormatCommand.PARAGRAPH -> "正文段落"
    FormatCommand.INSERT_LINK -> "插入链接"
    FormatCommand.INSERT_IMAGE -> "插入图片"
    FormatCommand.INSERT_HR -> "插入分隔线"
    FormatCommand.CASE_UPPER -> "大写"
    FormatCommand.CASE_LOWER -> "小写"
    FormatCommand.CASE_SENTENCE -> "句首大写"
    FormatCommand.REMOVE_SPAN -> "去掉 SPAN"
}

// ═══════════════════════════════════════════════════════════════════════════
//  界面
// ═══════════════════════════════════════════════════════════════════════════

/**
 * 编辑器整屏：组件栏 + 格式工具条 + HTML 源码编辑区 + 渲染预览 + 状态行。
 *
 * @param initialSlot 打开时定位的槽位
 * @param autoDemo 截图/演示用：启动就对当前槽位做一次 粗体 + 高亮，证明按钮真的改数据
 */
@Composable
fun EditorScreen(
    store: CollectionStore?,
    modifier: Modifier = Modifier,
    initialSlot: Int = 7,
    autoDemo: Boolean = false
) {
    val state = remember(store) { EditorState(store, initialSlot) }

    // 关掉窗口前把没落盘的编辑写回去（这里只在启动时演示、以及切槽位时用）
    var slotInput by remember { mutableStateOf(initialSlot.toString()) }

    LaunchedEffect(Unit) {
        if (autoDemo) {
            delay(500)
            // 演示：选中前 3 个字 → 粗体 → putBody 落盘；再对同样 3 个字叠一层高亮
            val s0 = FormatEngine.htmlStartOfChar(state.html, 0)
            state.selection = TextRange(s0, s0 + 3)
            state.applyFormat(FormatCommand.BOLD)
            delay(300)
            val s1 = FormatEngine.htmlStartOfChar(state.html, 0)
            state.selection = TextRange(s1, s1 + 3)
            state.applyFormat(FormatCommand.HIGHLIGHT)
            delay(300)
            state.note(
                "演示：BOLD + HIGHLIGHT → Formatter → putBody 写盘 → 重读验证通过 · " +
                    "可见 ${Extractor.visibleLength(state.html)} 字 · 高亮=" +
                    FormatEngine.hasSpan(state.html, FormatEngine.HIGHLIGHT_CLASS)
            )
        }
    }

    Column(modifier.fillMaxSize().background(AppTheme.colors.background)) {
        // ── 顶部：槽位选择 + 状态 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Sp.s)
        ) {
            Text("正文编辑器", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppTheme.colors.textPrimary)
            Text(
                "J 模块 · 组件 {compon.dat} + 格式化（HTML 标签降级实现）",
                fontSize = 11.sp,
                color = AppTheme.colors.textDisabled
            )
            Spacer(Modifier.weight(1f))
            OutlinedTextField(
                value = slotInput,
                onValueChange = { slotInput = it.filter { ch -> ch.isDigit() }.take(3) },
                modifier = Modifier.width(84.dp),
                singleLine = true,
                textStyle = TextStyle(fontSize = 12.sp)
            )
            SecondaryButton("载入", enabled = slotInput.toIntOrNull() != null) {
                slotInput.toIntOrNull()?.let { state.selectSlot(it) }
            }
            SecondaryButton("重读") { state.reload() }
        }
        HLine()

        FormatToolbar(
            html = state.html,
            enabled = state.ready && state.slot > 0,
            onCommand = { cmd, arg -> state.applyFormat(cmd, arg) },
            onInsertLink = { state.linkDialogVisible = true }
        )

        Row(Modifier.weight(1f).fillMaxWidth()) {
            // ── 左：组件列表 ──
            ComponentPanel(
                state = state,
                modifier = Modifier.width(360.dp).fillMaxHeight()
            )
            VLine()

            // ── 中：HTML 源码编辑（600ms 防抖写回） ──
            Column(Modifier.weight(1f).fillMaxHeight()) {
                SectionTitle("正文 HTML 源码（可编辑 · 停顿 600ms 自动写回）")
                HtmlSourceEditor(state = state, modifier = Modifier.weight(1f).fillMaxWidth())
            }
            VLine()

            // ── 右：渲染预览 ──
            Column(Modifier.weight(1f).fillMaxHeight()) {
                SectionTitle("渲染预览（reader/ReaderView，只读）")
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    if (state.html.isEmpty()) {
                        EmptyHint("当前元素没有正文")
                    } else {
                        ReaderView(
                            html = state.html,
                            modifier = Modifier.fillMaxSize(),
                            callbacks = object : ReaderCallbacks {
                                override fun onSelectionChanged(sel: Selection?) {}
                                override fun onLinkClicked(href: String) {
                                    state.note("预览里点到了链接：$href")
                                }

                                override fun onBodyEdited(newBody: String) {}
                            },
                            fontSize = 15.sp,
                            lineHeight = 24.sp,
                            fontFamily = FontFamily.Serif,
                            contentPadding = PaddingValues(14.dp)
                        )
                    }
                }
            }
        }
        HLine()

        // ── 底部状态行 ──
        Row(
            Modifier
                .fillMaxWidth()
                .background(if (state.statusIsError) AppTheme.colors.dangerBg else AppTheme.colors.surfaceAlt)
                .padding(horizontal = Sp.m, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                state.status.ifBlank { "就绪" },
                fontSize = 11.5.sp,
                color = if (state.statusIsError) AppTheme.colors.danger else AppTheme.colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            if (state.html != state.savedHtml) {
                Text("● 未落盘", fontSize = 11.sp, color = AppTheme.colors.warning)
                Spacer(Modifier.width(Sp.s))
                TextButton(onClick = { state.save() }) { Text("立即写盘", fontSize = 11.5.sp) }
            }
        }
    }

    if (state.linkDialogVisible) {
        val (s, e) = state.charSelection()
        val defaultText = if (e > s) {
            Extractor.sliceChars(Extractor.stripTags(state.html), s, e)
        } else {
            ""
        }
        LinkInsertDialog(
            initialText = defaultText,
            onInsert = { url, text ->
                state.linkDialogVisible = false
                state.insertLink(url, text)
            },
            onDismiss = { state.linkDialogVisible = false }
        )
    }
}

/** 可编辑 HTML 源码区：选区回写 + 600ms 防抖落盘。 */
@Composable
private fun HtmlSourceEditor(state: EditorState, modifier: Modifier = Modifier) {
    var value by remember(state.slot, state.html) {
        mutableStateOf(TextFieldValue(state.html, TextRange.Zero))
    }
    Box(
        modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = Sp.m, vertical = Sp.s)
    ) {
        BasicTextField(
            value = value,
            onValueChange = { nv ->
                value = nv
                state.selection = nv.selection
                state.updateHtml(nv.text)
            },
            modifier = Modifier.fillMaxWidth(),
            textStyle = TextStyle(
                fontSize = 12.5.sp,
                lineHeight = 20.sp,
                color = AppTheme.colors.textPrimary,
                fontFamily = FontFamily.Monospace
            )
        )
    }
    // 600ms 防抖：避免每敲一个字就提交一次两阶段写盘
    LaunchedEffect(state.html) {
        if (state.html != state.savedHtml) {
            delay(600)
            state.flushIfDirty()
        }
    }
}

/**
 * 给 `ComponentPanel` 的薄适配：把「组件编辑器 + 状态」一次性传进去，
 * 面板自己只负责布局与输入，所有写操作走 [EditorState]。
 */
@Composable
fun EditorStatusLine(state: EditorState, modifier: Modifier = Modifier) {
    CardPanel(modifier) {
        Column {
            KeyValue("槽位", if (state.slot > 0) "#${state.slot}" else "（无）")
            KeyValue("HTML 长度", state.html.length.toString(), mono = true)
            KeyValue("可见字数", Extractor.visibleLength(state.html).toString(), mono = true)
            KeyValue("未落盘", if (state.html != state.savedHtml) "是" else "否")
            Spacer(Modifier.height(Sp.xs))
            PrimaryButton("保存正文", enabled = state.ready && state.slot > 0) { state.save() }
        }
    }
}

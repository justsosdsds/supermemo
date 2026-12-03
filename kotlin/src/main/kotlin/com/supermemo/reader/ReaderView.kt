package com.supermemo.reader

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.supermemo.core.FormatCommand
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection
import com.supermemo.engine.Extractor
import kotlinx.coroutines.delay

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ReaderView —— 桌面阅读器（Level D：块级所见即所得）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 两种模式：
 *
 *  · **阅读模式**（`editable = false`，默认）：沿用 D 模块的 Level C+ 实现 ——
 *    `HtmlDocument.text`（渲染口径纯文本）→ `AnnotatedString` + 行内样式；
 *    自绘选区（拖选 / 双击选词 / 高亮绘制）、链接点击、Ctrl+C。
 *    回调 [ReaderCallbacks.onSelectionChanged] 输出的是 **Extractor 协议口径**
 *    （码点偏移 + `Extractor.stripTags(html)` 切片），可直接喂 `extract/cloze`。
 *
 *  · **编辑模式**（`editable = true`）：**块级所见即所得**，不是「一个 TextField 模拟阅读器」：
 *    正文先解析成块（段落 / 标题 / 引用 / 列表 / 代码 / 图片 / 分隔线 / 只读原文），
 *    每块一个 `BasicTextField`，**样式用 VisualTransformation 绘制**（粗体/斜体/高亮/链接
 *    在输入时就能看见），块间可增删 / 移动 / 改类型 / 拆分（Enter）/ 合并（Backspace）；
 *    改过的块重新生成 HTML，未改的块原文照存 → [HtmlDoc] 字节级往返。
 *    落盘：400ms 防抖 + Ctrl+S 手动保存 + **IME 组合期间不落盘**（[EditScheduler]），
 *    保存走 [ReaderCallbacks.onBodyEdited]（调用方 `putBody` 写盘）。
 *    格式化按钮复用 `engine/Formatter.FormatEngine`（见 [BlockFormat]）。
 *
 * 阅读点（第三件事）：[readPoint] 给出时，打开即恢复滚动位置 + 选中区间；
 * 用户滚动 / 改选区后 500ms 防抖回调 [onReadPointChange]，调用方用
 * `TxScope2.putReadPoint` 写盘（`reader/ReadPoint.kt` 里的 `saveReadPoint`）。
 *
 * 图片（第二件事）：[images] 由 [ReaderImages.load]（组件 + `registry/Image.mem` +
 * `elements/<fileSlot>.<ext>`）解析，显示在正文下方；解不出的显示占位 + 原因。
 */
@Composable
fun ReaderView(
    html: String,
    modifier: Modifier = Modifier,
    callbacks: ReaderCallbacks,
    editable: Boolean = false,
    fontSize: TextUnit = 15.sp,
    lineHeight: TextUnit = 24.sp,
    fontFamily: FontFamily = FontFamily.Serif,
    contentPadding: PaddingValues = PaddingValues(16.dp),
    scrollable: Boolean = true,
    /** 组件的图片（[ReaderImages.load]）；空 = 这个元素没有图片组件 */
    images: List<ReaderImage> = emptyList(),
    /** 打开元素时的阅读点（null / [ReadPoint.NONE] = 没有） */
    readPoint: ReadPoint? = null,
    /** 阅读点变化（防抖后）→ 调用方写盘；null = 不关心 */
    onReadPointChange: ((ReadPoint) -> Unit)? = null,
    /** 编辑模式的状态行（"已保存 / 正在输入…"），可接到状态栏 */
    onEditorStatus: ((String) -> Unit)? = null,
    /** Ctrl+点击链接 → 打开浏览器（null = 不处理，仍走 [ReaderCallbacks.onLinkClicked]） */
    onOpenLink: ((String) -> Unit)? = null
) {
    Surface(modifier = modifier, color = MaterialTheme.colors.surface) {
        Column(Modifier.fillMaxSize()) {
            if (editable) {
                WysiwygMode(
                    html = html,
                    fontSize = fontSize,
                    lineHeight = lineHeight,
                    fontFamily = fontFamily,
                    contentPadding = contentPadding,
                    callbacks = callbacks,
                    readPoint = readPoint,
                    onReadPointChange = onReadPointChange,
                    onEditorStatus = onEditorStatus,
                    modifier = Modifier.weight(1f)
                )
            } else {
                ReadMode(
                    html = html,
                    fontSize = fontSize,
                    lineHeight = lineHeight,
                    fontFamily = fontFamily,
                    contentPadding = contentPadding,
                    scrollable = scrollable,
                    callbacks = callbacks,
                    readPoint = readPoint,
                    onReadPointChange = onReadPointChange,
                    onOpenLink = onOpenLink,
                    modifier = Modifier.weight(1f)
                )
            }
            if (images.isNotEmpty()) {
                ImageStrip(
                    images = images,
                    readOnly = !editable,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════
//  只读模式：自绘选区 + 链接点击 + 复制 + 阅读点恢复
// ═══════════════════════════════════════════════════════════════════════════

private data class PlainRange(val start: Int, val end: Int) {
    init {
        require(start <= end) { "PlainRange start > end: $start > $end" }
    }

    val isCollapsed: Boolean get() = start == end
}

@Composable
private fun ReadMode(
    html: String,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    contentPadding: PaddingValues,
    scrollable: Boolean,
    callbacks: ReaderCallbacks,
    readPoint: ReadPoint?,
    onReadPointChange: ((ReadPoint) -> Unit)?,
    onOpenLink: ((String) -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    val document = remember(html) { parseHtml(html) }
    val annotated = remember(document, fontSize, lineHeight) { document.toAnnotatedString() }
    val bridge = remember(html, document) { ExtractionTextBridge(html, document) }
    val latestCallbacks by rememberUpdatedState(callbacks)
    val latestOnRp by rememberUpdatedState(onReadPointChange)
    val latestOnOpenLink by rememberUpdatedState(onOpenLink)

    var layout by remember(document) { mutableStateOf<TextLayoutResult?>(null) }
    var selected by remember(document) { mutableStateOf<PlainRange?>(null) }
    var lastReported by remember(html) { mutableStateOf<Selection?>(null) }
    var lastStartProtocol by remember(html) {
        mutableStateOf((readPoint?.takeIf { it.isSet }?.start ?: 0))
    }
    var lastReportedRp by remember { mutableStateOf(readPoint) }
    var interactionSeen by remember(html) { mutableStateOf(false) }
    val ctrlDown = remember { mutableStateOf(false) }

    val clipboard = LocalClipboardManager.current
    val focusRequester = remember { FocusRequester() }
    val scroll = rememberScrollState()
    val highlightColor = Color(0x401565C0)

    fun reportSelection(range: PlainRange?) {
        val sel = if (range == null) null else bridge.selection(range.start, range.end)
        if (sel == lastReported) return
        lastReported = sel
        latestCallbacks.onSelectionChanged(sel)
        if (sel != null) lastStartProtocol = sel.startChar
    }

    // 换文章时清掉旧选区
    LaunchedEffect(html) {
        if (lastReported != null) {
            lastReported = null
            latestCallbacks.onSelectionChanged(null)
        }
    }

    // 阅读点恢复（一次）：滚动位置 + 选中区间
    var restored by remember { mutableStateOf(false) }
    LaunchedEffect(document, layout, readPoint) {
        if (restored) return@LaunchedEffect
        val l = layout ?: return@LaunchedEffect
        val rp = readPoint
        if (rp == null || !rp.isSet) { restored = true; return@LaunchedEffect }
        val rs = protocolOffsetToRendered(html, document, rp.start)
        val re = protocolOffsetToRendered(html, document, rp.start + rp.length.coerceAtLeast(0))
        if (re > rs) {
            selected = PlainRange(rs, re)
            lastReported = bridge.selection(rs, re)
            latestCallbacks.onSelectionChanged(lastReported)
        }
        lastStartProtocol = rp.start
        if (rp.scrollTop > 0) {
            scroll.scrollTo(rp.scrollTop)
        } else if (rs in 0 until document.text.length) {
            runCatching { scroll.scrollTo(l.getBoundingBox(rs).top.toInt().coerceAtLeast(0)) }
        }
        restored = true
    }

    // 阅读点上报（500ms 防抖；只在用户真的操作过之后）
    LaunchedEffect(selected, scroll.value, restored) {
        if (!restored || !interactionSeen) return@LaunchedEffect
        delay(500)
        val rp = ReadPoint(
            start = selected?.start?.let { bridge.toExtractorOffset(it) } ?: lastStartProtocol,
            length = selected?.let {
                if (it.isCollapsed) 0 else bridge.toExtractorOffset(it.end) - bridge.toExtractorOffset(it.start)
            } ?: 0,
            component = ReaderReadPoint.COMPONENT,
            scrollTop = scroll.value
        )
        if (rp != lastReportedRp) {
            lastReportedRp = rp
            latestOnRp?.invoke(rp)
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .then(if (scrollable) Modifier.verticalScroll(scroll) else Modifier)
            .padding(contentPadding)
    ) {
        Text(
            text = annotated,
            modifier = Modifier
                .fillMaxWidth()
                .onPreviewKeyEvent { event ->
                    if (event.key == Key.CtrlLeft || event.key == Key.CtrlRight) {
                        ctrlDown.value = event.type == KeyEventType.KeyDown
                        return@onPreviewKeyEvent false
                    }
                    if (event.type == KeyEventType.KeyDown && event.isCtrlPressed && event.key == Key.C) {
                        val range = selected
                        if (range != null && !range.isCollapsed) {
                            val copyStart = range.start.coerceIn(0, document.text.length)
                            val copyEnd = range.end.coerceIn(0, document.text.length)
                            if (copyEnd > copyStart) {
                                clipboard.setText(AnnotatedString(document.text.substring(copyStart, copyEnd)))
                                return@onPreviewKeyEvent true
                            }
                        }
                    }
                    false
                }
                .focusRequester(focusRequester)
                .focusable()
                .drawBehind {
                    val range = selected
                    val layoutResult = layout
                    if (range != null && layoutResult != null && !range.isCollapsed) {
                        drawPath(
                            path = layoutResult.getPathForRange(range.start, range.end),
                            color = highlightColor
                        )
                    }
                }
                .pointerInput(document) {
                    var lastDownTime = 0L
                    var lastDownPosition = Offset.Zero
                    awaitPointerEventScope {
                        while (true) {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            val layoutResult = layout
                            if (layoutResult == null) {
                                down.consume()
                                continue
                            }
                            val downOffset = layoutResult.getOffsetForPosition(down.position)
                            val isDoubleClick =
                                down.uptimeMillis - lastDownTime < 400L &&
                                    (down.position - lastDownPosition).getDistance() < 4f
                            lastDownTime = down.uptimeMillis
                            lastDownPosition = down.position

                            var anchor = downOffset
                            var current = downOffset
                            var moved = false
                            var lastPosition = down.position
                            down.consume()

                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id }
                                if (change == null || !change.pressed) break
                                if (!moved && (change.position - lastPosition).getDistance() > 2f) {
                                    moved = true
                                }
                                if (moved) {
                                    current = layoutResult.getOffsetForPosition(change.position)
                                    val range = normalizeSelection(anchor, current)
                                    selected = range
                                    reportSelection(range)
                                    change.consume()
                                }
                                lastPosition = change.position
                            }

                            if (moved) {
                                interactionSeen = true
                                reportSelection(selected)
                                focusRequester.requestFocus()
                            } else if (isDoubleClick) {
                                val word = layoutResult.getWordBoundary(downOffset)
                                if (word.end > word.start) {
                                    val range = PlainRange(word.start, word.end)
                                    selected = range
                                    interactionSeen = true
                                    reportSelection(range)
                                    focusRequester.requestFocus()
                                }
                            } else {
                                interactionSeen = true
                                val link = document.links.firstOrNull {
                                    downOffset >= it.start && downOffset < it.end
                                }
                                if (link != null) {
                                    if (ctrlDown.value) latestOnOpenLink?.invoke(link.href)
                                    else latestCallbacks.onLinkClicked(link.href)
                                } else {
                                    selected = null
                                    reportSelection(null)
                                }
                                focusRequester.requestFocus()
                            }
                        }
                    }
                },
            style = TextStyle(
                fontSize = fontSize,
                lineHeight = lineHeight,
                color = MaterialTheme.colors.onSurface,
                fontFamily = fontFamily
            ),
            onTextLayout = { layout = it }
        )
    }
}

/** 鼠标拖选的两次偏移 → 规范化区间；空区间返回 null（不显示选区） */
private fun normalizeSelection(a: Int, b: Int): PlainRange? {
    val start = minOf(a, b)
    val end = maxOf(a, b)
    return if (end <= start) null else PlainRange(start, end)
}

// ═══════════════════════════════════════════════════════════════════════════
//  图片（组件）
// ═══════════════════════════════════════════════════════════════════════════

/**
 * 图片组件条。原版按虚拟画布（0..10000）绝对定位；本层按组件顺序竖排，
 * 宽度占满、高度按组件几何（W/H）或位图比例限制，避免一张竖图把正文顶走。
 */
@Composable
private fun ImageStrip(images: List<ReaderImage>, readOnly: Boolean, modifier: Modifier = Modifier) {
    Column(
        modifier
            .background(Color(0xFFF7F8FA))
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        for (img in images) {
            Column(Modifier.fillMaxWidth()) {
                val bmp = img.bitmap
                if (bmp != null) {
                    val shape = RoundedCornerShape(4.dp)
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(max = 340.dp)
                            .clip(shape)
                            .border(1.dp, Color(0xFFD0D4DA), shape),
                        contentAlignment = Alignment.Center
                    ) {
                        Image(
                            painter = BitmapPainter(bmp),
                            contentDescription = "图片组件 #${img.componentNo}",
                            modifier = Modifier
                                .widthIn(max = 900.dp)
                                .aspectRatio(img.aspect, matchHeightConstraintsFirst = false)
                        )
                    }
                } else {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .height(56.dp)
                            .clip(RoundedCornerShape(4.dp))
                            .background(Color(0xFFFFF8E1))
                            .border(1.dp, Color(0xFFE0C97A), RoundedCornerShape(4.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            "图片组件 #${img.componentNo}（格式未解）· ${img.note}",
                            fontSize = 11.5.sp,
                            color = Color(0xFF8D6E00)
                        )
                    }
                }
                Text(
                    "图片组件 #${img.componentNo} · registryId=${img.registryId}" +
                        (img.fileName?.let { " · $it" } ?: "") +
                        (if (readOnly) "" else " · displayAt=${img.displayAt}"),
                    fontSize = 9.5.sp,
                    color = Color(0xFF8A9099),
                    modifier = Modifier.padding(top = 2.dp)
                )
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════
//  编辑模式：块级所见即所得
// ═══════════════════════════════════════════════════════════════════════════

/** 编辑命令（工具条 / 快捷键） */
private enum class ReaderCmd {
    BOLD, ITALIC, UNDERLINE, STRIKE, HIGHLIGHT, EXTRACT,
    H1, H2, PARAGRAPH, QUOTE, BULLET, NUMBER, CODE,
    INSERT_PARAGRAPH, MOVE_UP, MOVE_DOWN, DELETE_BLOCK, RAW_TO_PARAGRAPH
}

@Composable
private fun WysiwygMode(
    html: String,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    contentPadding: PaddingValues,
    callbacks: ReaderCallbacks,
    readPoint: ReadPoint?,
    onReadPointChange: ((ReadPoint) -> Unit)?,
    onEditorStatus: ((String) -> Unit)?,
    modifier: Modifier = Modifier
) {
    var doc by remember { mutableStateOf(parseHtmlDoc(html)) }
    val scheduler = remember { EditScheduler(400L) }
    val latestCallbacks by rememberUpdatedState(callbacks)
    val latestOnRp by rememberUpdatedState(onReadPointChange)
    val latestStatus by rememberUpdatedState(onEditorStatus)

    var composing by remember { mutableStateOf(false) }
    var activeBlockId by remember { mutableStateOf(-1) }
    var activeSel by remember { mutableStateOf(TextRange.Zero) }
    var focusBlockId by remember { mutableStateOf(-1) }
    var pendingSelection by remember { mutableStateOf<Pair<Int, TextRange>?>(null) }
    var touched by remember { mutableStateOf(false) }
    var restored by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf("") }
    var lastReportedRp by remember { mutableStateOf(readPoint) }
    var scrollToApply by remember { mutableStateOf(readPoint?.scrollTop ?: 0) }
    /** 我们最近一次保存出去的正文：用来识别「保存回显」，不要因此重建编辑器。 */
    var lastEmitted by remember { mutableStateOf<String?>(null) }
    var documentKey by remember { mutableStateOf(html) }
    val scroll = rememberScrollState()

    val latestDoc by rememberUpdatedState(doc)
    val latestActiveId by rememberUpdatedState(activeBlockId)
    val latestActiveSel by rememberUpdatedState(activeSel)

    // 外部换文章（打开另一个元素 / 别人改了正文）才重建；自己保存后的回显只更新 documentKey。
    LaunchedEffect(html) {
        if (html == documentKey) return@LaunchedEffect
        documentKey = html
        if (lastEmitted != null && html == lastEmitted) return@LaunchedEffect
        lastEmitted = null
        doc = parseHtmlDoc(html)
        scheduler.reset()
        composing = false
        touched = false
        restored = false
        activeBlockId = -1
        activeSel = TextRange.Zero
        focusBlockId = -1
        pendingSelection = null
        lastReportedRp = readPoint
        scrollToApply = readPoint?.scrollTop ?: 0
        status = ""
    }

    fun currentReadPoint(): ReadPoint {
        val idx = doc.blockIndexById(activeBlockId)
        if (idx >= 0 && doc.blocks[idx].isEditable) {
            val (ps, pe) = doc.protocolRange(idx, activeSel.start, activeSel.end)
            val start = minOf(ps, pe)
            val length = (maxOf(ps, pe) - start).coerceAtLeast(0)
            return ReadPoint(start, length, ReaderReadPoint.COMPONENT, scroll.value)
        }
        return ReadPoint(lastReportedRp?.start ?: 0, 0, ReaderReadPoint.COMPONENT, scroll.value)
    }

    fun doSave(reason: String) {
        val body = doc.serialize()
        lastEmitted = body
        runCatching { latestCallbacks.onBodyEdited(body) }
        scheduler.markSaved(body)
        val msg = "已保存（$reason）· ${body.length} 字符"
        status = msg
        latestStatus?.invoke(msg)
    }

    // 400ms 防抖自动保存；IME 组合期间绝对不写盘
    LaunchedEffect(doc, composing) {
        if (!scheduler.isDirty || composing) return@LaunchedEffect
        delay(scheduler.debounceMs + 10)
        if (scheduler.consumeDue()) doSave("防抖 ${scheduler.debounceMs}ms")
    }

    // 打开元素：恢复阅读点（滚动 + 选中块）
    LaunchedEffect(html, readPoint) {
        if (restored) return@LaunchedEffect
        val rp = readPoint ?: run { restored = true; return@LaunchedEffect }
        if (rp.isSet) {
            val hit = doc.locateProtocol(rp.start)
            if (hit != null) {
                val b = doc.blocks[hit.blockIndex]
                if (b.isEditable) {
                    val endHit = doc.locateProtocol(rp.start + rp.length.coerceAtLeast(0))
                    val selStart = hit.textIndex
                    val selEnd = if (endHit != null && endHit.blockIndex == hit.blockIndex) endHit.textIndex else selStart
                    focusBlockId = b.id
                    pendingSelection = b.id to TextRange(minOf(selStart, selEnd), maxOf(selStart, selEnd))
                    activeBlockId = b.id
                    activeSel = TextRange(minOf(selStart, selEnd), maxOf(selStart, selEnd))
                }
            }
        }
        scrollToApply = rp.scrollTop
        restored = true
    }

    LaunchedEffect(scrollToApply) {
        if (scrollToApply > 0) {
            runCatching { scroll.scrollTo(scrollToApply) }
            scrollToApply = 0
        }
    }

    // 阅读点上报（500ms 防抖）
    LaunchedEffect(doc, activeBlockId, activeSel, scroll.value, restored) {
        if (!restored || !touched) return@LaunchedEffect
        delay(500)
        val rp = currentReadPoint()
        if (rp != lastReportedRp) {
            lastReportedRp = rp
            latestOnRp?.invoke(rp)
        }
    }

    // 选区 → core.Selection（Extractor 协议口径），供 Extract / Cloze / 高亮
    LaunchedEffect(doc, activeBlockId, activeSel) {
        val idx = doc.blockIndexById(activeBlockId)
        if (idx < 0 || !doc.blocks[idx].isEditable) {
            if (activeBlockId == -1) latestCallbacks.onSelectionChanged(null)
            return@LaunchedEffect
        }
        val s = minOf(activeSel.start, activeSel.end)
        val e = maxOf(activeSel.start, activeSel.end)
        if (e <= s) {
            latestCallbacks.onSelectionChanged(null)
            return@LaunchedEffect
        }
        val (ps, pe) = doc.protocolRange(idx, s, e)
        if (pe <= ps) {
            latestCallbacks.onSelectionChanged(null)
            return@LaunchedEffect
        }
        val plain = Extractor.stripTags(doc.serialize())
        latestCallbacks.onSelectionChanged(
            Selection(ps, pe, Extractor.sliceChars(plain, ps, pe))
        )
    }

    // 离开元素：把还没落盘的内容和阅读点各写一次（尽力而为）
    DisposableEffect(html) {
        onDispose {
            val body = latestDoc.serialize()
            if (scheduler.isDirty && !scheduler.composing) {
                runCatching { latestCallbacks.onBodyEdited(body) }
            }
            runCatching {
                val d = latestDoc
                val idx = d.blockIndexById(latestActiveId)
                if (idx >= 0) {
                    val sel = latestActiveSel
                    val (ps, pe) = d.protocolRange(idx, sel.start, sel.end)
                    latestOnRp?.invoke(
                        ReadPoint(
                            minOf(ps, pe),
                            (maxOf(ps, pe) - minOf(ps, pe)).coerceAtLeast(0),
                            ReaderReadPoint.COMPONENT,
                            scroll.value
                        )
                    )
                }
            }
        }
    }

    fun applyCommand(cmd: ReaderCmd) {
        val idx = doc.blockIndexById(activeBlockId)
        if (idx < 0) {
            status = "先点一下要编辑的块"
            latestStatus?.invoke(status)
            return
        }
        val block = doc.blocks[idx]
        val s = minOf(activeSel.start, activeSel.end)
        val e = maxOf(activeSel.start, activeSel.end)
        fun hasMark(kind: MarkKind): Boolean = block.inline.covers(kind, s, e)
        val next: HtmlDoc = when (cmd) {
            ReaderCmd.BOLD -> if (hasMark(MarkKind.BOLD)) doc.toggleMark(idx, MarkKind.BOLD, s, e)
                else doc.applyFormat(idx, s, e, FormatCommand.BOLD) ?: doc
            ReaderCmd.ITALIC -> if (hasMark(MarkKind.ITALIC)) doc.toggleMark(idx, MarkKind.ITALIC, s, e)
                else doc.applyFormat(idx, s, e, FormatCommand.ITALIC) ?: doc
            ReaderCmd.UNDERLINE -> if (hasMark(MarkKind.UNDERLINE)) doc.toggleMark(idx, MarkKind.UNDERLINE, s, e)
                else doc.applyFormat(idx, s, e, FormatCommand.UNDERLINE) ?: doc
            ReaderCmd.STRIKE -> if (hasMark(MarkKind.STRIKE)) doc.toggleMark(idx, MarkKind.STRIKE, s, e)
                else doc.applyFormat(idx, s, e, FormatCommand.STRIKE) ?: doc
            ReaderCmd.HIGHLIGHT -> if (hasMark(MarkKind.HIGHLIGHT)) doc.toggleMark(idx, MarkKind.HIGHLIGHT, s, e)
                else doc.applyFormat(idx, s, e, FormatCommand.HIGHLIGHT) ?: doc
            // 摘录标记：与 extract 写回同一形态（<SPAN class=extract>）
            ReaderCmd.EXTRACT -> doc.toggleMark(idx, MarkKind.EXTRACT, s, e)
            ReaderCmd.H1 -> doc.changeKind(idx, BlockKind.HEADING, 1)
            ReaderCmd.H2 -> doc.changeKind(idx, BlockKind.HEADING, 2)
            ReaderCmd.PARAGRAPH -> doc.changeKind(idx, BlockKind.PARAGRAPH)
            ReaderCmd.QUOTE -> doc.changeKind(idx, BlockKind.QUOTE)
            ReaderCmd.BULLET -> doc.changeKind(idx, BlockKind.LIST, ordered = false)
            ReaderCmd.NUMBER -> doc.changeKind(idx, BlockKind.LIST, ordered = true)
            ReaderCmd.CODE -> doc.changeKind(idx, BlockKind.CODE)
            ReaderCmd.INSERT_PARAGRAPH -> {
                val newId = doc.nextId
                val d = doc.insertBlock(idx, BlockKind.PARAGRAPH)
                focusBlockId = newId
                pendingSelection = newId to TextRange.Zero
                d
            }
            ReaderCmd.MOVE_UP -> doc.moveBlock(idx, -1)
            ReaderCmd.MOVE_DOWN -> doc.moveBlock(idx, +1)
            ReaderCmd.DELETE_BLOCK -> doc.deleteBlock(idx)
            ReaderCmd.RAW_TO_PARAGRAPH -> doc.convertRawToParagraph(idx)
        }
        if (next !== doc) {
            doc = next
            scheduler.onInput(false)
            touched = true
        }
    }

    fun splitAt(index: Int, caret: Int) {
        val newId = doc.nextId
        val next = doc.splitBlock(index, caret)
        if (next === doc) return
        doc = next
        scheduler.onInput(false)
        touched = true
        focusBlockId = newId
        pendingSelection = newId to TextRange.Zero
    }

    fun mergeBack(index: Int) {
        val result = doc.mergeWithPrevious(index)
        if (result == null) return
        val (next, caret) = result
        val prevId = next.blocks.getOrNull(index - 1)?.id ?: return
        doc = next
        scheduler.onInput(false)
        touched = true
        focusBlockId = prevId
        pendingSelection = prevId to TextRange(caret, caret)
    }

    Column(modifier.fillMaxSize()) {
        // ── 工具条 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            ToolButton("B", "粗体", bold = true) { applyCommand(ReaderCmd.BOLD) }
            ToolButton("I", "斜体", italic = true) { applyCommand(ReaderCmd.ITALIC) }
            ToolButton("U", "下划线", underline = true) { applyCommand(ReaderCmd.UNDERLINE) }
            ToolButton("S", "删除线", strike = true) { applyCommand(ReaderCmd.STRIKE) }
            ToolButton("高亮", "高亮") { applyCommand(ReaderCmd.HIGHLIGHT) }
            ToolButton("摘录", "摘录标记") { applyCommand(ReaderCmd.EXTRACT) }
            Text("│", color = Color(0xFFC0C4CC), fontSize = 12.sp)
            ToolButton("H1", "一级标题") { applyCommand(ReaderCmd.H1) }
            ToolButton("H2", "二级标题") { applyCommand(ReaderCmd.H2) }
            ToolButton("段", "普通段落") { applyCommand(ReaderCmd.PARAGRAPH) }
            ToolButton("引", "引用") { applyCommand(ReaderCmd.QUOTE) }
            ToolButton("•", "无序列表") { applyCommand(ReaderCmd.BULLET) }
            ToolButton("1.", "有序列表") { applyCommand(ReaderCmd.NUMBER) }
            ToolButton("代码", "代码块") { applyCommand(ReaderCmd.CODE) }
        }
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 0.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            ToolButton("+段落", "在这一块后面插入段落") { applyCommand(ReaderCmd.INSERT_PARAGRAPH) }
            ToolButton("↑", "上移块") { applyCommand(ReaderCmd.MOVE_UP) }
            ToolButton("↓", "下移块") { applyCommand(ReaderCmd.MOVE_DOWN) }
            ToolButton("删块", "删除这一块") { applyCommand(ReaderCmd.DELETE_BLOCK) }
            ToolButton("原文→段", "只读原文块转成段落（丢原标签）") { applyCommand(ReaderCmd.RAW_TO_PARAGRAPH) }
            Spacer(Modifier.weight(1f))
            Text(
                status.ifEmpty { "Ctrl+S 保存 · Enter 拆段 · Shift+Enter 换行 · Backspace 块首合并" },
                fontSize = 10.sp,
                color = Color(0xFF8A9099),
                maxLines = 1
            )
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(Color(0xFFE0E3E8)))

        // ── 块列表 ──
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(scroll)
                .padding(contentPadding)
                .onPreviewKeyEvent { event ->
                    if (event.type != KeyEventType.KeyDown || !event.isCtrlPressed) return@onPreviewKeyEvent false
                    when (event.key) {
                        Key.S -> {
                            if (scheduler.requestManualSave()) doSave("Ctrl+S")
                            true
                        }
                        Key.B -> { applyCommand(ReaderCmd.BOLD); true }
                        Key.I -> { applyCommand(ReaderCmd.ITALIC); true }
                        Key.U -> { applyCommand(ReaderCmd.UNDERLINE); true }
                        else -> false
                    }
                }
        ) {
            for ((index, block) in doc.blocks.withIndex()) {
                BlockRow(
                    block = block,
                    index = index,
                    fontSize = fontSize,
                    lineHeight = lineHeight,
                    fontFamily = fontFamily,
                    focusBlockId = focusBlockId,
                    pendingSelection = pendingSelection,
                    onFocusConsumed = {
                        focusBlockId = -1
                        pendingSelection = null
                    },
                    onFocus = {
                        activeBlockId = block.id
                        touched = true
                    },
                    onActive = { id, sel ->
                        activeBlockId = id
                        activeSel = sel
                        touched = true
                    },
                    onComposing = { c ->
                        composing = c
                        scheduler.onComposition(c)
                        if (c) {
                            if (status.isEmpty()) {
                                status = "输入法组合中（不落盘，Ctrl+S 也等上屏）"
                                latestStatus?.invoke(status)
                            }
                        } else if (status.startsWith("输入法组合中")) {
                            status = ""
                        }
                    },
                    onTextChange = { newText ->
                        doc = doc.withText(index, newText)
                        scheduler.onInput(composing)
                        touched = true
                    },
                    onListItemChange = { itemIndex, newText ->
                        doc = doc.setListItemText(index, itemIndex, newText)
                        scheduler.onInput(composing)
                        touched = true
                    },
                    onAddItem = {
                        doc = doc.addListItem(index)
                        scheduler.onInput(false)
                        touched = true
                    },
                    onRemoveItem = { itemIndex ->
                        doc = doc.removeListItem(index, itemIndex)
                        scheduler.onInput(false)
                        touched = true
                    },
                    onSplit = { caret -> splitAt(index, caret) },
                    onMergeBack = { mergeBack(index) },
                    onDelete = {
                        doc = doc.deleteBlock(index)
                        scheduler.onInput(false)
                        touched = true
                        activeBlockId = -1
                    },
                    onConvertRaw = {
                        doc = doc.convertRawToParagraph(index)
                        scheduler.onInput(false)
                        touched = true
                    }
                )
            }
            if (doc.blocks.isEmpty()) {
                Text("（这个元素没有正文；点「+段落」开始写）", fontSize = 12.sp, color = Color(0xFF9AA0A6))
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun ToolButton(
    label: String,
    tooltip: String,
    bold: Boolean = false,
    italic: Boolean = false,
    underline: Boolean = false,
    strike: Boolean = false,
    onClick: () -> Unit
) {
    TextButton(
        onClick = onClick,
        contentPadding = PaddingValues(horizontal = 6.dp, vertical = 0.dp),
        modifier = Modifier.height(26.dp)
    ) {
        Text(
            label,
            fontSize = 11.sp,
            fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
            fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
            textDecoration = when {
                underline -> TextDecoration.Underline
                strike -> TextDecoration.LineThrough
                else -> null
            },
            maxLines = 1
        )
    }
}

/**
 * 一个块：[BlockKind.RAW] 只读显示；列表按项渲染；其余一个 `BasicTextField`。
 */
@Composable
private fun BlockRow(
    block: Block,
    index: Int,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    focusBlockId: Int,
    pendingSelection: Pair<Int, TextRange>?,
    onFocusConsumed: () -> Unit,
    onFocus: () -> Unit,
    onActive: (Int, TextRange) -> Unit,
    onComposing: (Boolean) -> Unit,
    onTextChange: (String) -> Unit,
    onListItemChange: (Int, String) -> Unit,
    onAddItem: () -> Unit,
    onRemoveItem: (Int) -> Unit,
    onSplit: (Int) -> Unit,
    onMergeBack: () -> Unit,
    onDelete: () -> Unit,
    onConvertRaw: () -> Unit
) {
    val focusRequester = remember(block.id) { FocusRequester() }

    LaunchedEffect(focusBlockId) {
        if (focusBlockId == block.id) {
            runCatching { focusRequester.requestFocus() }
            onFocusConsumed()
        }
    }

    Row(Modifier.fillMaxWidth().padding(vertical = 1.dp)) {
        // 块类型标记（左边栏）
        Text(
            blockMarker(block),
            fontSize = 9.5.sp,
            color = Color(0xFFB0B6BE),
            modifier = Modifier.width(26.dp).padding(top = 4.dp)
        )
        Column(Modifier.weight(1f)) {
            when {
                block.kind == BlockKind.RAW -> {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stripTags(block.raw).ifBlank { "（原文块，无可见文本）" },
                            fontSize = fontSize,
                            lineHeight = lineHeight,
                            fontFamily = FontFamily.Monospace,
                            color = Color(0xFF6B7078),
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = onConvertRaw, contentPadding = PaddingValues(horizontal = 4.dp)) {
                            Text("转成段落", fontSize = 10.sp)
                        }
                    }
                    Text(
                        "只读原文块（含块级子元素 / 未知容器）：${block.raw.length} 字节原文照存",
                        fontSize = 9.5.sp,
                        color = Color(0xFF9AA0A6)
                    )
                }

                block.kind == BlockKind.IMAGE -> {
                    Text(
                        "内联图片 <IMG SRC=\"${block.attrs["src"] ?: ""}\">（原样保留；" +
                            "SuperMemo 的图片通常是独立组件，见下方图片区）",
                        fontSize = 11.sp,
                        color = Color(0xFF8A9099)
                    )
                }

                block.kind == BlockKind.HR -> {
                    Box(Modifier.fillMaxWidth().padding(vertical = 6.dp).height(1.dp).background(Color(0xFFD0D4DA)))
                }

                block.kind == BlockKind.LIST -> {
                    var itemValues by remember(block.id) { mutableStateOf<List<TextFieldValue>>(emptyList()) }
                    LaunchedEffect(block.items) {
                        itemValues = block.items.mapIndexed { i, it ->
                            val old = itemValues.getOrNull(i)
                            if (old != null && old.composition != null) old
                            else if (old != null && old.text == it.text) old
                            else TextFieldValue(it.text, TextRange(it.text.length))
                        }
                    }
                    for ((itemIndex, item) in block.items.withIndex()) {
                        val value = itemValues.getOrNull(itemIndex) ?: TextFieldValue(item.text)
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                            Text(
                                if (block.ordered) "${itemIndex + 1}." else "•",
                                fontSize = fontSize,
                                color = Color(0xFF9AA0A6),
                                modifier = Modifier.width(22.dp).padding(top = 2.dp)
                            )
                            BasicTextField(
                                value = value,
                                onValueChange = { nv ->
                                    val list = itemValues.toMutableList()
                                    while (list.size <= itemIndex) list.add(TextFieldValue(""))
                                    list[itemIndex] = nv
                                    itemValues = list
                                    onActive(block.id, nv.selection)
                                    onComposing(nv.composition != null)
                                    if (nv.composition == null) onListItemChange(itemIndex, nv.text)
                                },
                                modifier = Modifier.weight(1f).focusRequester(focusRequester),
                                textStyle = blockTextStyle(block, fontSize, lineHeight, fontFamily),
                                cursorBrush = SolidColor(MaterialTheme.colors.primary)
                            )
                            if (block.items.size > 1) {
                                Text(
                                    "×",
                                    fontSize = 12.sp,
                                    color = Color(0xFFB0B6BE),
                                    modifier = Modifier
                                        .clickable { onRemoveItem(itemIndex) }
                                        .padding(horizontal = 6.dp, vertical = 4.dp)
                                )
                            }
                        }
                    }
                    TextButton(
                        onClick = onAddItem,
                        contentPadding = PaddingValues(horizontal = 4.dp),
                        modifier = Modifier.height(22.dp)
                    ) {
                        Text("+ 列表项", fontSize = 10.sp)
                    }
                }

                else -> {
                    EditableTextBlock(
                        block = block,
                        fontSize = fontSize,
                        lineHeight = lineHeight,
                        fontFamily = fontFamily,
                        focusRequester = focusRequester,
                        forcedSelection = pendingSelection?.takeIf { it.first == block.id }?.second,
                        onFocus = onFocus,
                        onActive = onActive,
                        onComposing = onComposing,
                        onTextChange = onTextChange,
                        onSplit = onSplit,
                        onMergeBack = onMergeBack,
                        onDelete = onDelete
                    )
                }
            }
        }
    }
}

/** 单行/多行文本块（自带 IME 安全的本地状态 + 样式 VisualTransformation）。 */
@Composable
private fun EditableTextBlock(
    block: Block,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    focusRequester: FocusRequester,
    forcedSelection: TextRange?,
    onFocus: () -> Unit,
    onActive: (Int, TextRange) -> Unit,
    onComposing: (Boolean) -> Unit,
    onTextChange: (String) -> Unit,
    onSplit: (Int) -> Unit,
    onMergeBack: () -> Unit,
    onDelete: () -> Unit
) {
    var value by remember(block.id) {
        mutableStateOf(TextFieldValue(block.inline.text, TextRange(block.inline.text.length)))
    }

    // 外部改动（格式化 / 合并 / 恢复阅读点）后同步；IME 组合期间不动，避免打断输入法
    LaunchedEffect(block.inline.text) {
        if (value.composition == null && value.text != block.inline.text) {
            val len = block.inline.text.length
            value = TextFieldValue(
                block.inline.text,
                TextRange(value.selection.start.coerceIn(0, len), value.selection.end.coerceIn(0, len))
            )
        }
    }
    LaunchedEffect(forcedSelection, block.inline.text) {
        val sel = forcedSelection ?: return@LaunchedEffect
        val len = block.inline.text.length
        value = TextFieldValue(
            block.inline.text,
            TextRange(sel.start.coerceIn(0, len), sel.end.coerceIn(0, len))
        )
    }

    BasicTextField(
        value = value,
        onValueChange = { nv ->
            value = nv
            onActive(block.id, nv.selection)
            onComposing(nv.composition != null)
            // 文本**总是**进模型（否则组合态下模型落后于屏幕，退出时可能丢一次输入）；
            // 「组合期间不落盘」由 EditScheduler 保证，不是靠这里丢弃文本。
            onTextChange(nv.text)
        },
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focusRequester)
            .onFocusChanged { if (!it.isFocused) onComposing(false) }
            .onPreviewKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                if (value.composition != null) return@onPreviewKeyEvent false // 输入法确认键交还给 IME
                when {
                    event.key == Key.Enter && !event.isShiftPressed -> {
                        onSplit(value.selection.start)
                        true
                    }
                    event.key == Key.Backspace && value.selection.collapsed &&
                        value.selection.start == 0 -> {
                        onMergeBack()
                        true
                    }
                    event.isCtrlPressed && event.key == Key.Delete -> {
                        onDelete()
                        true
                    }
                    else -> false
                }
            },
        textStyle = blockTextStyle(block, fontSize, lineHeight, fontFamily),
        visualTransformation = BlockVisualTransformation(block.inline.marks),
        cursorBrush = SolidColor(MaterialTheme.colors.primary),
        decorationBox = { inner ->
            Box {
                if (value.text.isEmpty()) {
                    Text(
                        emptyHint(block),
                        fontSize = fontSize,
                        color = Color(0xFFB9BEC6),
                        fontFamily = fontFamily,
                        modifier = Modifier.padding(top = 1.dp)
                    )
                }
                inner()
            }
        }
    )
}

private fun emptyHint(block: Block): String = when (block.kind) {
    BlockKind.HEADING -> "标题"
    BlockKind.QUOTE -> "引用"
    BlockKind.CODE -> "代码"
    else -> "输入正文…"
}

private fun blockMarker(block: Block): String = when (block.kind) {
    BlockKind.PARAGRAPH -> "¶"
    BlockKind.HEADING -> "H${block.level}"
    BlockKind.QUOTE -> "❝"
    BlockKind.LIST -> if (block.ordered) "1." else "•"
    BlockKind.CODE -> "</>"
    BlockKind.IMAGE -> "IMG"
    BlockKind.HR -> "—"
    BlockKind.RAW -> "RAW"
}

/** 块的文字样式（标题字号 / 代码等宽 / 引用斜体）。 */
@Composable
private fun blockTextStyle(
    block: Block,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily
): TextStyle {
    val base = when (block.kind) {
        BlockKind.HEADING -> fontSize * headingScale(block.level)
        BlockKind.CODE -> (fontSize.value * 0.94f).sp
        else -> fontSize
    }
    val weight = if (block.kind == BlockKind.HEADING) FontWeight.Bold else FontWeight.Normal
    val family = if (block.kind == BlockKind.CODE) FontFamily.Monospace else fontFamily
    val color = when (block.kind) {
        BlockKind.QUOTE -> Color(0xFF5F6368)
        BlockKind.CODE -> Color(0xFFB71C1C)
        else -> MaterialTheme.colors.onSurface
    }
    return TextStyle(
        fontSize = base,
        lineHeight = if (block.kind == BlockKind.CODE) base * 1.5 else lineHeight,
        fontWeight = weight,
        fontFamily = family,
        color = color,
        fontStyle = if (block.kind == BlockKind.QUOTE) FontStyle.Italic else FontStyle.Normal
    )
}

private fun headingScale(level: Int): Float = when (level) {
    1 -> 1.60f
    2 -> 1.42f
    3 -> 1.28f
    4 -> 1.16f
    5 -> 1.08f
    else -> 1.0f
}

/**
 * 编辑时的「所见即所得」：把块的行内标记设成 [SpanStyle]。
 *
 * 用 VisualTransformation 而不是直接给 `TextFieldValue` 一个 AnnotatedString：
 *   · 输入框内部状态始终是**纯文本**（偏移与 IME 组合串一致），不会因为样式区间
 *     和输入法组合串长度不一致而崩；
 *   · 样式每帧从模型重新算，格式化按钮改模型立刻可见；
 *   · `OffsetMapping.Identity`：文本长度不变，光标坐标不用换算。
 */
private class BlockVisualTransformation(
    private val marks: List<Mark>
) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        val len = text.text.length
        if (marks.isEmpty() || len == 0) return TransformedText(text, OffsetMapping.Identity)
        val builder = AnnotatedString.Builder(text.text)
        for (m in marks) {
            if (m.kind == MarkKind.IMAGE) continue
            val s = m.start.coerceIn(0, len)
            val e = m.end.coerceIn(0, len)
            if (e <= s) continue
            builder.addStyle(markSpanStyle(m), s, e)
        }
        return TransformedText(builder.toAnnotatedString(), OffsetMapping.Identity)
    }
}

/** 标记 → Compose SpanStyle（阅读模式与编辑模式共用同一套视觉）。 */
private fun markSpanStyle(m: Mark): SpanStyle = when (m.kind) {
    MarkKind.BOLD -> SpanStyle(fontWeight = FontWeight.Bold)
    MarkKind.ITALIC -> SpanStyle(fontStyle = FontStyle.Italic)
    MarkKind.UNDERLINE -> SpanStyle(textDecoration = TextDecoration.Underline)
    MarkKind.STRIKE -> SpanStyle(textDecoration = TextDecoration.LineThrough)
    MarkKind.CODE -> SpanStyle(
        fontFamily = FontFamily.Monospace,
        background = Color(0xFFF1F3F4),
        color = Color(0xFFB71C1C)
    )
    MarkKind.SUP -> SpanStyle(baselineShift = BaselineShift.Superscript, fontSize = 0.8.em)
    MarkKind.SUB -> SpanStyle(baselineShift = BaselineShift.Subscript, fontSize = 0.8.em)
    MarkKind.HIGHLIGHT -> SpanStyle(background = Color(0xFFFFF176))
    MarkKind.EXTRACT -> SpanStyle(background = Color(0xFFDDEEFF))
    MarkKind.LINK -> SpanStyle(color = Color(0xFF1565C0), textDecoration = TextDecoration.Underline)
    MarkKind.COLOR -> spanStyleOfCss(m.arg)
    MarkKind.RAW, MarkKind.IMAGE -> SpanStyle()
}

/** 极简 `style="color:#...; background-color:..."` 解析（只为显示；值不合法就忽略）。 */
private fun spanStyleOfCss(style: String): SpanStyle {
    var color: Color? = null
    var bg: Color? = null
    for (part in style.split(';')) {
        val kv = part.split(':', limit = 2)
        if (kv.size != 2) continue
        val key = kv[0].trim().lowercase()
        val v = kv[1].trim()
        val c = parseCssColor(v) ?: continue
        if (key == "color") color = c
        if (key == "background-color") bg = c
    }
    return SpanStyle(color = color ?: Color.Unspecified, background = bg ?: Color.Unspecified)
}

private fun parseCssColor(v: String): Color? {
    val t = v.trim()
    if (t.startsWith("#")) {
        val hex = t.substring(1)
        return runCatching {
            when (hex.length) {
                3 -> Color(
                    0xFF,
                    (hex[0].digitToInt(16) * 17),
                    (hex[1].digitToInt(16) * 17),
                    (hex[2].digitToInt(16) * 17)
                )
                6 -> Color(0xFF000000 or hex.toLong(16))
                8 -> Color(hex.toLong(16))
                else -> null
            }
        }.getOrNull()
    }
    return when (t.lowercase()) {
        "red" -> Color(0xFFD32F2F)
        "green" -> Color(0xFF388E3C)
        "blue" -> Color(0xFF1976D2)
        "yellow" -> Color(0xFFF9A825)
        "gray", "grey" -> Color(0xFF757575)
        "black" -> Color(0xFF000000)
        "white" -> Color(0xFFFFFFFF)
        else -> null
    }
}

// ═══════════════════════════════════════════════════════════════════════════
//  阅读渲染（只读模式）
// ═══════════════════════════════════════════════════════════════════════════

private fun HtmlDocument.toAnnotatedString(): AnnotatedString {
    val builder = AnnotatedString.Builder(text)
    for (span in spans) {
        if (span.end <= span.start) continue
        val style: SpanStyle = when (span.style) {
            HtmlStyle.BOLD -> SpanStyle(fontWeight = FontWeight.Bold)
            HtmlStyle.ITALIC -> SpanStyle(fontStyle = FontStyle.Italic)
            HtmlStyle.UNDERLINE -> SpanStyle(textDecoration = TextDecoration.Underline)
            HtmlStyle.STRIKETHROUGH -> SpanStyle(textDecoration = TextDecoration.LineThrough)
            HtmlStyle.CODE -> SpanStyle(
                fontFamily = FontFamily.Monospace,
                background = Color(0xFFF1F3F4),
                color = Color(0xFFB71C1C)
            )
            HtmlStyle.QUOTE -> SpanStyle(fontStyle = FontStyle.Italic, color = Color(0xFF616161))
            HtmlStyle.HEADING -> SpanStyle(
                fontWeight = FontWeight.Bold,
                fontSize = headingScale(span.level).em
            )
            HtmlStyle.LINK -> continue
        }
        builder.addStyle(style, span.start, span.end)
    }
    for (link in links) {
        if (link.end <= link.start) continue
        builder.addStyle(
            SpanStyle(color = Color(0xFF1565C0), textDecoration = TextDecoration.Underline),
            link.start,
            link.end
        )
    }
    return builder.toAnnotatedString()
}

/** 阅读点指向的组件号（本层只渲染第一个 HTML 组件，按原版口径是组件 1）。 */
object ReaderReadPoint {
    const val COMPONENT = 1
}

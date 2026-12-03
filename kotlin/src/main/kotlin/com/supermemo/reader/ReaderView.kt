package com.supermemo.reader

import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection
import kotlinx.coroutines.delay

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ReaderView —— 桌面阅读器 + 富文本选区（D 模块）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 实际实现层级：**Level C+**
 *   · 渲染：纯文本（[stripTags] 的输出）→ [AnnotatedString] + 行内样式
 *     （粗体 / 斜体 / 下划线 / 删除线 / 等宽 / 标题字号 / 引用 / 链接色）。
 *     无外部依赖，不引入 JCEF / JavaFX（评估见 KOTLIN_D_READER.md）。
 *   · 选区：Compose 1.6.11 里**受控** `SelectionContainer(selection, onSelectionChange)`
 *     是 internal（实测编译报错 `Cannot access data class Selection: it is internal`），
 *     且 build.gradle.kts 不归 D 模块改，不能升级 Compose。
 *     因此这里用 `TextLayoutResult` 自绘选区：
 *       - `getOffsetForPosition(pos)` 把鼠标位置换算成**字符偏移**（Compose 原生同一套算法）；
 *       - 拖选 → [PlainRange]；双击 → `getWordBoundary`；单击空白 → 清除；
 *       - 高亮用 `drawBehind + getPathForRange` 绘制，**不重建文本**，因此
 *         `AnnotatedString.text === HtmlDocument.text`，偏移天然一一对应；
 *       - Ctrl+C 复制（选区存在时）。
 *   · 链接：点击落在 [HtmlDocument.links] 区间内 → [ReaderCallbacks.onLinkClicked]。
 *   · 编辑（可选，`editable = true`）：`BasicTextField` + [TextFieldValue]，
 *     选区来自 `TextFieldValue.selection`，回写走 [plainTextToHtml]
 *     （Level C 固有限制：会丢掉原 HTML 的格式，只保留段落/换行）。
 *
 * 偏移约定：阅读器内部拖选是「渲染口径」（[HtmlDocument.text]，UTF-16 char index）；
 * 但回调 [ReaderCallbacks.onSelectionChanged] 输出的是 **B 模块 Extractor 的协议口径**
 * ——Unicode 码点偏移 + `Extractor.stripTags(html)` 的文本切片，可直接喂
 * `LearningEngine.extract(slot, sel.startChar, sel.endChar)`。
 * 换算见 [ExtractionTextBridge]。这是刻意的：B 的 Extractor 按 smextract.pas 口径
 * （只去标签、不折叠空白、码点计数），两套文本必须经 HTML 下标桥接。
 *
 * @param html 元素正文 HTML 原文（SuperMemo 的 Text 组件内容）
 * @param modifier 外部布局修饰符
 * @param callbacks 选区 / 链接 / 编辑回传
 * @param editable 是否进入纯文本编辑模式（默认关闭 = 只读阅读器）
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
    scrollable: Boolean = true
) {
    val document = remember(html) { parseHtml(html) }
    val annotated = remember(document, fontSize, lineHeight) {
        document.toAnnotatedString()
    }
    val latestCallbacks by rememberUpdatedState(callbacks)
    val bridge = remember(document) { ExtractionTextBridge(html, document) }

    var lastReported by remember(html) { mutableStateOf<Selection?>(null) }

    /** 统一出口：渲染区间 → B 口径 [Selection]（码点偏移 + Extractor 口径切片），去重 */
    fun reportSelection(range: PlainRange?) {
        val sel = if (range == null) null else bridge.selection(range.start, range.end)
        if (sel == lastReported) return
        lastReported = sel
        latestCallbacks.onSelectionChanged(sel)
    }

    // 换文章时清掉旧选区
    LaunchedEffect(html) {
        if (lastReported != null) {
            lastReported = null
            latestCallbacks.onSelectionChanged(null)
        }
    }

    Surface(modifier = modifier, color = MaterialTheme.colors.surface) {
        if (editable) {
            EditMode(
                document = document,
                fontSize = fontSize,
                lineHeight = lineHeight,
                fontFamily = fontFamily,
                contentPadding = contentPadding,
                scrollable = scrollable,
                onSelectionChanged = { start, end ->
                    reportSelection(PlainRange(minOf(start, end), maxOf(start, end)))
                },
                onBodyEdited = { newText -> latestCallbacks.onBodyEdited(plainTextToHtml(newText)) }
            )
        } else {
            ReadMode(
                document = document,
                annotated = annotated,
                fontSize = fontSize,
                lineHeight = lineHeight,
                fontFamily = fontFamily,
                contentPadding = contentPadding,
                scrollable = scrollable,
                onSelectionChanged = ::reportSelection,
                onLinkClicked = { href -> latestCallbacks.onLinkClicked(href) }
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// 只读模式：自绘选区 + 链接点击 + 复制
// ═══════════════════════════════════════════════════════════════════════════

private data class PlainRange(val start: Int, val end: Int) {
    init {
        require(start <= end) { "PlainRange start > end: $start > $end" }
    }

    val isCollapsed: Boolean get() = start == end
}

@Composable
private fun ReadMode(
    document: HtmlDocument,
    annotated: AnnotatedString,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    contentPadding: PaddingValues,
    scrollable: Boolean,
    onSelectionChanged: (PlainRange?) -> Unit,
    onLinkClicked: (String) -> Unit
) {
    var layout by remember(document) { mutableStateOf<TextLayoutResult?>(null) }
    var selected by remember(document) { mutableStateOf<PlainRange?>(null) }

    val clipboard = LocalClipboardManager.current
    val focusRequester = remember { FocusRequester() }
    val highlightColor = Color(0x401565C0)

    val latestOnSelection by rememberUpdatedState(onSelectionChanged)
    val latestOnLink by rememberUpdatedState(onLinkClicked)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .then(if (scrollable) Modifier.verticalScroll(rememberScrollState()) else Modifier)
            .padding(contentPadding)
    ) {
        Text(
            text = annotated,
            modifier = Modifier
                .fillMaxWidth()
                .onPreviewKeyEvent { event ->
                    if (
                        event.type == KeyEventType.KeyDown &&
                        event.isCtrlPressed &&
                        event.key == Key.C
                    ) {
                        val range = selected
                        if (range != null && !range.isCollapsed) {
                            val copyStart = range.start.coerceIn(0, document.text.length)
                            val copyEnd = range.end.coerceIn(0, document.text.length)
                            if (copyEnd > copyStart) {
                                clipboard.setText(
                                    AnnotatedString(document.text.substring(copyStart, copyEnd))
                                )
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
                                // 布局尚未就绪：等下一个按下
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
                                    latestOnSelection(range)
                                    change.consume()
                                }
                                lastPosition = change.position
                            }

                            if (moved) {
                                // 拖选结束：把最终区间再确认一次
                                latestOnSelection(selected)
                                focusRequester.requestFocus()
                            } else if (isDoubleClick) {
                                val word = layoutResult.getWordBoundary(downOffset)
                                if (word.end > word.start) {
                                    val range = PlainRange(word.start, word.end)
                                    selected = range
                                    latestOnSelection(range)
                                    focusRequester.requestFocus()
                                }
                            } else {
                                val link = document.links.firstOrNull {
                                    downOffset >= it.start && downOffset < it.end
                                }
                                if (link != null) {
                                    latestOnLink(link.href)
                                } else {
                                    selected = null
                                    latestOnSelection(null)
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
// 可选：编辑模式（Level C 的 BasicTextField 方案）
// ═══════════════════════════════════════════════════════════════════════════

@Composable
private fun EditMode(
    document: HtmlDocument,
    fontSize: TextUnit,
    lineHeight: TextUnit,
    fontFamily: FontFamily,
    contentPadding: PaddingValues,
    scrollable: Boolean,
    onSelectionChanged: (Int, Int) -> Unit,
    onBodyEdited: (String) -> Unit
) {
    var value by remember(document) { mutableStateOf(TextFieldValue(document.text)) }
    val latestOnBodyEdited by rememberUpdatedState(onBodyEdited)
    val latestOnSelection by rememberUpdatedState(onSelectionChanged)

    // 400ms 防抖：避免每次按键都触发一次落盘
    LaunchedEffect(value.text) {
        if (value.text == document.text) return@LaunchedEffect
        delay(400)
        latestOnBodyEdited(value.text)
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .then(if (scrollable) Modifier.verticalScroll(rememberScrollState()) else Modifier)
            .padding(contentPadding)
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            BasicTextField(
                value = value,
                onValueChange = { newValue ->
                    value = newValue
                    val sel = newValue.selection
                    latestOnSelection(sel.start, sel.end)
                },
                modifier = Modifier.fillMaxWidth(),
                textStyle = TextStyle(
                    fontSize = fontSize,
                    lineHeight = lineHeight,
                    color = MaterialTheme.colors.onSurface,
                    fontFamily = fontFamily
                )
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════
// HtmlDocument → AnnotatedString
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
            HtmlStyle.QUOTE -> SpanStyle(
                fontStyle = FontStyle.Italic,
                color = Color(0xFF616161)
            )
            HtmlStyle.HEADING -> SpanStyle(
                fontWeight = FontWeight.Bold,
                fontSize = headingFontSize(span.level)
            )
            HtmlStyle.LINK -> continue
        }
        builder.addStyle(style, span.start, span.end)
    }

    // 链接样式放最后，覆盖正文颜色
    for (link in links) {
        if (link.end <= link.start) continue
        builder.addStyle(
            SpanStyle(
                color = Color(0xFF1565C0),
                textDecoration = TextDecoration.Underline
            ),
            link.start,
            link.end
        )
    }
    return builder.toAnnotatedString()
}

/** h1..h6 → 相对字号（em 相对于 base font size） */
private fun headingFontSize(level: Int): TextUnit = when (level) {
    1 -> 1.60.em
    2 -> 1.42.em
    3 -> 1.28.em
    4 -> 1.16.em
    5 -> 1.08.em
    else -> 1.00.em
}

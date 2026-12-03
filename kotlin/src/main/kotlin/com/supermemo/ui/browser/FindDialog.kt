package com.supermemo.ui.browser

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Icon
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.Search
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  查找（对应原版 `uMyFindDlg`，22 个处理器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * · 范围：全部 / 当前子树 / 浏览器筛选结果（[BrowserState] 的当前筛选）
 * · 字段：标题 / 正文 / 两者   · 选项：区分大小写 / 全词 / 正则 / 只找未退役
 * · 结果：槽位 / 类型 / 标题（标题命中高亮）/ 正文片段（命中词高亮）
 * · 双击行 → 打开该元素（宿主回调 [onOpenElement]）；Esc / 关闭按钮退出
 *
 * 底层 = [Search.search]：标题先查、正文按需读（`Field.TITLE` 完全不读正文），
 * 命中偏移是 Extractor 口径的码点偏移，可以原样切片验证。
 *
 * 用法（覆盖层）：
 * ```kotlin
 * if (findVisible) FindDialog(controller, onDismiss = { findVisible = false })
 * ```
 */
@Composable
fun FindDialog(
    controller: AppController,
    onDismiss: () -> Unit,
    onOpenElement: (Int) -> Unit = { controller.selectSlot(it) },
    initialQuery: String = "",
    initialField: Search.Field = Search.Field.BOTH,
    initialScope: Search.Scope = Search.Scope.ALL,
    runOnStart: Boolean = false
) {
    val reader = controller.reader
    val dueSlots = controller.dueSlots

    var query by remember { mutableStateOf(initialQuery) }
    var field by remember { mutableStateOf(initialField) }
    var scope by remember { mutableStateOf(initialScope) }
    var caseSensitive by remember { mutableStateOf(false) }
    var wholeWord by remember { mutableStateOf(false) }
    var regex by remember { mutableStateOf(false) }
    var onlyLive by remember { mutableStateOf(true) }
    var hits by remember { mutableStateOf<List<Search.Hit>>(emptyList()) }
    var selectedSlot by remember { mutableStateOf(0) }
    var message by remember { mutableStateOf("") }
    var searched by remember { mutableStateOf(false) }

    fun currentQuery() = Search.Query(
        text = query,
        field = field,
        caseSensitive = caseSensitive,
        wholeWord = wholeWord,
        regex = regex
    )

    fun runSearch() {
        val r = reader
        if (r == null) {
            hits = emptyList()
            message = "未打开集合"
            return
        }
        val q = currentQuery()
        val err = Search.validate(q)
        if (err != null) {
            hits = emptyList()
            searched = true
            message = err
            return
        }
        val filtered = if (scope == Search.Scope.BROWSER_FILTER) {
            BrowserState.filteredSlots(r, dueSlots)
        } else emptyList()
        val root = if (scope == Search.Scope.SUBTREE) {
            if (controller.currentSlot > 0) controller.currentSlot else controller.rootSlot
        } else 1
        val result = runCatching {
            Search.search(
                reader = r,
                query = q,
                scope = scope,
                rootSlot = root,
                filteredSlots = filtered,
                onlyLive = onlyLive,
                limit = 500
            )
        }.getOrElse {
            hits = emptyList()
            searched = true
            message = "查找失败：${it.message ?: it.javaClass.simpleName}"
            return
        }
        hits = result
        searched = true
        selectedSlot = result.firstOrNull()?.slot ?: 0
        message = if (result.isEmpty()) {
            "没有找到「${query}」"
        } else {
            val occurrences = result.sumOf { it.titleMatches.size + it.bodyMatches.size }
            "命中 ${result.size} 个元素 · $occurrences 处（标题 ${result.count { it.inTitle }} / 正文 ${result.count { it.inBody }}）"
        }
    }

    fun open(slot: Int) {
        if (slot <= 0) return
        onOpenElement(slot)
        onDismiss()
    }

    LaunchedEffect(runOnStart) {
        if (runOnStart && query.isNotEmpty()) runSearch()
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(1000.dp).height(700.dp),
            color = AppTheme.colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = BorderStroke(1.dp, AppTheme.colors.border),
            elevation = 14.dp
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .padding(Sp.l)
                    .onPreviewKeyEvent { e ->
                        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (e.key) {
                            Key.Enter, Key.DirectionCenter -> {
                                runSearch()
                                true
                            }

                            Key.Escape -> {
                                onDismiss()
                                true
                            }

                            else -> false
                        }
                    }
            ) {
                // ── 标题条 ──
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        Icons.Default.Search,
                        contentDescription = null,
                        tint = AppTheme.colors.primary,
                        modifier = Modifier.width(18.dp)
                    )
                    Spacer(Modifier.width(Sp.s))
                    Text(
                        "查找",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = AppTheme.colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    Text(
                        "uMyFindDlg · 范围：${scope.label} · 字段：${field.label}",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.m))

                // ── 查询行 ──
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        singleLine = true,
                        textStyle = TextStyle(fontSize = 13.sp),
                        placeholder = { Text("要查找的文字 / 正则（支持中文）", fontSize = 11.5.sp) },
                        colors = TextFieldDefaults.outlinedTextFieldColors(
                            focusedBorderColor = AppTheme.colors.primary,
                            unfocusedBorderColor = AppTheme.colors.border,
                            backgroundColor = AppTheme.colors.surface
                        ),
                        modifier = Modifier.weight(1f)
                    )
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(text = "查找 (Enter)", onClick = { runSearch() })
                }
                Spacer(Modifier.height(Sp.s))

                // ── 选项行 ──
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Sp.s)
                ) {
                    FieldPicker(field) { field = it }
                    Spacer(Modifier.width(Sp.s))
                    ScopePicker(scope) { scope = it }
                    Spacer(Modifier.weight(1f))
                }
                Spacer(Modifier.height(2.dp))
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Sp.xs)
                ) {
                    OptionToggle("区分大小写", caseSensitive) { caseSensitive = !caseSensitive }
                    OptionToggle("全词匹配", wholeWord) { wholeWord = !wholeWord }
                    OptionToggle("正则", regex) { regex = !regex }
                    OptionToggle("只找未退役", onlyLive) { onlyLive = !onlyLive }
                }
                Spacer(Modifier.height(Sp.s))

                // ── 结果计数 ──
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        message.ifBlank {
                            "输入关键字后回车；正文可能很大，`Field.TITLE` 模式完全不读正文"
                        },
                        fontSize = 11.sp,
                        color = if (hits.isEmpty() && searched) AppTheme.colors.warning else AppTheme.colors.textSecondary,
                        modifier = Modifier.weight(1f)
                    )
                    if (hits.isNotEmpty()) {
                        Text(
                            "${hits.size} 个结果",
                            fontSize = 11.sp,
                            color = AppTheme.colors.textDisabled
                        )
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                HLine()

                // ── 结果列表 ──
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    when {
                        hits.isEmpty() && !searched -> EmptyHint(
                            "输入关键字后按 Enter 或点「查找」",
                            modifier = Modifier.padding(top = 60.dp)
                        )

                        hits.isEmpty() -> EmptyHint(
                            message.ifBlank { "没有命中" },
                            modifier = Modifier.padding(top = 60.dp)
                        )

                        else -> LazyColumn(Modifier.fillMaxSize()) {
                            items(items = hits, key = { it.slot }) { hit ->
                                FindResultRow(
                                    hit = hit,
                                    selected = hit.slot == selectedSlot,
                                    onSelect = { selectedSlot = hit.slot },
                                    onOpen = { open(hit.slot) }
                                )
                            }
                        }
                    }
                }

                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "双击行直接跳转；Esc 关闭",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                    Spacer(Modifier.weight(1f))
                    SecondaryButton(
                        text = "打开选中",
                        enabled = selectedSlot > 0,
                        onClick = { open(selectedSlot) }
                    )
                    Spacer(Modifier.width(Sp.s))
                    SecondaryButton(text = "关闭", onClick = onDismiss)
                }
            }
        }
    }
}

@Composable
private fun FindResultRow(
    hit: Search.Hit,
    selected: Boolean,
    onSelect: () -> Unit,
    onOpen: () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (selected) AppTheme.colors.selected else Color.Transparent,
                RoundedCornerShape(Rad.s)
            )
            .pointerInput(hit.slot) {
                detectTapGestures(
                    onTap = { onSelect() },
                    onDoubleTap = { onOpen() }
                )
            }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "#${hit.slot}",
            fontSize = 11.sp,
            fontFamily = FontFamily.Monospace,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.width(52.dp)
        )
        Box(Modifier.width(76.dp)) { TypeBadge(hit.type) }
        Column(Modifier.weight(1f)) {
            HighlightedText(
                text = hit.title.ifBlank { "（无标题）" },
                matches = hit.titleMatches,
                fontSize = 12.sp,
                maxLines = 1
            )
            if (hit.inBody && hit.snippet.isNotEmpty()) {
                Spacer(Modifier.height(2.dp))
                HighlightedSnippet(
                    text = hit.snippet,
                    highlight = hit.snippetHighlight,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
        Spacer(Modifier.width(Sp.s))
        Text(
            when {
                hit.inTitle && hit.inBody -> "标题+正文 · ${hit.bodyMatches.size} 处"
                hit.inTitle -> "标题命中"
                else -> "正文 ${hit.bodyMatches.size} 处"
            },
            fontSize = 10.sp,
            color = AppTheme.colors.textDisabled,
            maxLines = 1
        )
        if (hit.isRetired) {
            Spacer(Modifier.width(6.dp))
            Text("已退役", fontSize = 9.5.sp, color = AppTheme.colors.textDisabled)
        }
    }
    HLine(Modifier.padding(horizontal = Sp.xs))
}

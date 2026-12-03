package com.supermemo.ui.browser

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.DropdownMenu
import androidx.compose.material.DropdownMenuItem
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.engine.Search
import com.supermemo.ui.AppController
import com.supermemo.ui.Fmt
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  可视化浏览器（对应原版 `uVBrowser`，15 个处理器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版是按内容的可视化浏览（缩略图 / 卡片网格）；这里做成卡片网格：
 *
 *   · 每卡：**类型色条** + 标题 + 正文前 200 字 + 类型徽章 + 到期状态 / 下次复习
 *   · 顶部筛选/排序**复用** [BrowserFilter] / [BrowserSort]（不重写），
 *     并与 [BrowserScreen] 共享 [BrowserState]（切视图不丢筛选）
 *   · 点击卡片 → 打开（宿主回调）
 *
 * 正文按需读：卡片进入组合时才 `reader.body(slot)`，读一次进缓存
 * （`remember(revision)` 失效），所以大集合不会因为网格把所有正文全读一遍。
 */
@Composable
fun VisualBrowser(
    controller: AppController,
    onOpenElement: (Int) -> Unit,
    modifier: Modifier = Modifier,
    columns: Int = 3,
    onClose: (() -> Unit)? = null
) {
    val reader = controller.reader
    val revision = controller.revision
    val dueSlots = controller.dueSlots

    var filter by BrowserState.filterState
    var sort by BrowserState.sortState
    var descending by BrowserState.descendingState
    var query by BrowserState.queryState
    var sortMenuOpen by remember { mutableStateOf(false) }

    val filtered: List<ElementView> = remember(revision, reader, filter, query, dueSlots) {
        BrowserState.filteredElements(reader, dueSlots)
    }
    val priorityOf: Map<Int, Int> = remember(revision, reader) {
        val q = runCatching { reader?.queue() }.getOrNull() ?: return@remember emptyMap()
        q.withIndex().associate { (i, slot) -> slot to i + 1 }
    }
    val cards: List<ElementView> = remember(filtered, sort, descending, priorityOf) {
        filtered
            .sortedWith(sort.comparator { priorityOf[it] ?: Int.MAX_VALUE })
            .let { if (descending) it.reversed() else it }
    }
    // slot -> 正文前 200 字（按 revision 失效）
    val bodyCache = remember(revision) { mutableStateMapOf<Int, String>() }

    Column(modifier.fillMaxSize().background(AppTheme.colors.background)) {
        // ── 顶栏 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "可视化浏览器",
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = AppTheme.colors.textPrimary
            )
            Spacer(Modifier.width(Sp.s))
            Text(
                "${cards.size} / ${runCatching { reader?.allSlots()?.size }.getOrNull() ?: 0} 张卡片",
                fontSize = 11.sp,
                color = AppTheme.colors.textSecondary
            )
            Spacer(Modifier.weight(1f))
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                singleLine = true,
                textStyle = TextStyle(fontSize = 12.sp),
                placeholder = { Text("筛选标题 / 槽位", fontSize = 11.sp) },
                colors = TextFieldDefaults.outlinedTextFieldColors(
                    focusedBorderColor = AppTheme.colors.primary,
                    unfocusedBorderColor = AppTheme.colors.border,
                    backgroundColor = AppTheme.colors.surface
                ),
                modifier = Modifier.width(190.dp).height(40.dp)
            )
            Spacer(Modifier.width(Sp.s))
            SecondaryButton(
                text = "${sort.label}${if (descending) " ↓" else " ↑"}",
                onClick = { sortMenuOpen = true }
            )
            Box {
                DropdownMenu(expanded = sortMenuOpen, onDismissRequest = { sortMenuOpen = false }) {
                    for (s in BrowserSort.choices) {
                        DropdownMenuItem(onClick = {
                            if (sort == s) descending = !descending else {
                                sort = s
                                descending = false
                            }
                            sortMenuOpen = false
                        }) {
                            Text(
                                s.label + if (sort == s) (if (descending) "  ↓" else "  ↑") else "",
                                fontSize = 12.sp
                            )
                        }
                    }
                }
            }
            if (onClose != null) {
                Spacer(Modifier.width(Sp.xs))
                SecondaryButton(text = "关闭", onClick = onClose)
            }
        }

        // ── 筛选条（复用 BrowserFilter）──
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(Sp.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            for (f in BrowserFilter.choices) {
                BrowserChip(f.label, filter == f) { filter = f }
            }
        }
        Spacer(Modifier.height(Sp.xs))
        HLine()

        if (cards.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                EmptyHint(
                    when {
                        !controller.hasCollection -> "未打开集合"
                        else -> "当前筛选条件下没有元素"
                    },
                    modifier = Modifier.padding(top = 48.dp)
                )
            }
            return@Column
        }

        LazyVerticalGrid(
            columns = GridCells.Fixed(columns.coerceAtLeast(1)),
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(Sp.m),
            verticalArrangement = Arrangement.spacedBy(Sp.s),
            horizontalArrangement = Arrangement.spacedBy(Sp.s)
        ) {
            items(items = cards, key = { it.slot }) { view ->
                VisualCard(
                    view = view,
                    due = view.slot in dueSlots,
                    selected = view.slot == controller.currentSlot,
                    body = bodyCache[view.slot],
                    onEnsureBody = {
                        if (bodyCache[view.slot] == null) {
                            val html = runCatching { reader?.body(view.slot) ?: "" }.getOrDefault("")
                            bodyCache[view.slot] = Search.previewOf(html, 200)
                        }
                    },
                    onClick = { onOpenElement(view.slot) }
                )
            }
        }
    }
}

@Composable
private fun VisualCard(
    view: ElementView,
    due: Boolean,
    selected: Boolean,
    body: String?,
    onEnsureBody: () -> Unit,
    onClick: () -> Unit
) {
    // 卡片进入组合时再读正文（每张卡只读一次）
    LaunchedEffect(view.slot) { if (body == null) onEnsureBody() }

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .height(186.dp)
            .clickable(onClick = onClick),
        color = if (selected) AppTheme.colors.selected else AppTheme.colors.surface,
        shape = RoundedCornerShape(Rad.m),
        border = BorderStroke(1.dp, AppTheme.colors.border),
        elevation = 0.dp
    ) {
        Row(Modifier.fillMaxSize()) {
            // 类型色条
            Box(
                Modifier
                    .width(6.dp)
                    .fillMaxHeight()
                    .background(typeColor(view.type))
            )
            Column(Modifier.fillMaxSize().padding(Sp.s)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        view.title.ifBlank { "（无标题）" },
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = AppTheme.colors.textPrimary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Spacer(Modifier.width(Sp.xs))
                    Text(
                        "#${view.slot}",
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace,
                        color = AppTheme.colors.textDisabled
                    )
                }
                Spacer(Modifier.height(4.dp))
                Text(
                    when {
                        body == null -> "读取正文…"
                        body.isBlank() -> "（正文为空）"
                        else -> body
                    },
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp,
                    color = if (body.isNullOrBlank()) AppTheme.colors.textDisabled else AppTheme.colors.textSecondary,
                    maxLines = 6,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                Spacer(Modifier.height(4.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    TypeBadge(view.type)
                    Spacer(Modifier.width(6.dp))
                    if (due) {
                        Text(
                            "到期",
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = AppTheme.colors.warning
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(
                        "下次 ${Fmt.date(view.nextRep)}",
                        fontSize = 9.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                    Spacer(Modifier.weight(1f))
                    Text(
                        "${view.reps} reps",
                        fontSize = 9.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = AppTheme.colors.textDisabled
                    )
                }
            }
        }
    }
}

@Composable
private fun typeColor(type: Int): Color = when (type) {
    ElementType.TOPIC -> AppTheme.colors.topic
    ElementType.ITEM -> AppTheme.colors.item
    ElementType.TASK -> AppTheme.colors.task
    ElementType.CONCEPT -> AppTheme.colors.concept
    else -> AppTheme.colors.textSecondary
}

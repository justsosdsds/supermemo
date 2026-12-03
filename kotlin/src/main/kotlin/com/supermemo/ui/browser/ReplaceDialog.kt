package com.supermemo.ui.browser

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.material.Checkbox
import androidx.compose.material.CheckboxDefaults
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.Search
import com.supermemo.ui.AppController
import com.supermemo.ui.StatusLevel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  替换（对应原版 `uMyReplaceDlg`，18 个处理器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 流程是**预览 → 确认 → 写盘**（原版也是这个顺序，任务书明确要求）：
 *
 *   1. 填「查找 / 替换为」+ 选项 → 点「预览（不写盘）」：
 *      [Search.planReplace] 只读，列出「哪些元素的哪一段会变成什么」；
 *   2. 预览表里逐元素勾选；点「全部替换（写盘）」→ 一次事务写回
 *      （`CollectionWriter.transaction { putBody(...) }`）；
 *   3. 或者点「逐个确认」：一次只看一个元素，「接受」= 单独一次事务。
 *
 * 正文替换是 **HTML 安全**的：只换标签之间的可见字符，`<P>`/`<SPAN>` 原样保留
 * （[Search.replaceInHtml]；测试 `replaceSingleKeepsHtmlTags` 断言）。
 *
 * 只读集合（没有 CollectionWriter）时预览可用、写盘按钮禁用。
 */
@Composable
fun ReplaceDialog(
    controller: AppController,
    onDismiss: () -> Unit,
    initialQuery: String = "",
    initialReplacement: String = "",
    initialField: Search.Field = Search.Field.BODY,
    initialScope: Search.Scope = Search.Scope.ALL,
    autoPreview: Boolean = false
) {
    val reader = controller.reader
    val writer = controller.writer
    val dueSlots = controller.dueSlots

    var query by remember { mutableStateOf(initialQuery) }
    var replacement by remember { mutableStateOf(initialReplacement) }
    var field by remember { mutableStateOf(initialField) }
    var scope by remember { mutableStateOf(initialScope) }
    var caseSensitive by remember { mutableStateOf(false) }
    var wholeWord by remember { mutableStateOf(false) }
    var regex by remember { mutableStateOf(false) }
    var onlyLive by remember { mutableStateOf(true) }
    var replaceTitles by remember { mutableStateOf(false) }

    var plan by remember { mutableStateOf<Search.ReplacePlan?>(null) }
    var checked by remember { mutableStateOf<Set<Int>>(emptySet()) }
    var stepMode by remember { mutableStateOf(false) }
    var stepIndex by remember { mutableStateOf(0) }
    var applied by remember { mutableStateOf(false) }
    var appliedCount by remember { mutableStateOf(0) }
    var message by remember { mutableStateOf("") }

    fun currentQuery() = Search.Query(
        text = query,
        field = field,
        caseSensitive = caseSensitive,
        wholeWord = wholeWord,
        regex = regex
    )

    fun runPreview() {
        val r = reader
        if (r == null) {
            plan = null
            message = "未打开集合"
            return
        }
        val q = currentQuery()
        val err = Search.validate(q)
        if (err != null) {
            plan = null
            message = err
            return
        }
        if (replacement == query && !regex) {
            message = "替换文本与查找文本相同，没有可替换的内容"
        }
        val filtered = if (scope == Search.Scope.BROWSER_FILTER) {
            BrowserState.filteredSlots(r, dueSlots)
        } else emptyList()
        val root = if (scope == Search.Scope.SUBTREE) {
            if (controller.currentSlot > 0) controller.currentSlot else controller.rootSlot
        } else 1
        val p = runCatching {
            Search.planReplace(
                reader = r,
                query = q,
                replacement = replacement,
                scope = scope,
                rootSlot = root,
                filteredSlots = filtered,
                onlyLive = onlyLive,
                replaceTitles = replaceTitles,
                previewSamples = 3,
                limit = 500
            )
        }.getOrElse {
            plan = null
            message = "预览失败：${it.message ?: it.javaClass.simpleName}"
            return
        }
        plan = p
        checked = p.entries.filter { it.replacements > 0 }.map { it.slot }.toSet()
        stepMode = false
        stepIndex = 0
        applied = false
        appliedCount = 0
        message = if (p.isEmpty) {
            "没有命中「${query}」"
        } else {
            "预览：${p.slots} 个元素 / ${p.totalReplacements} 处将被改写" +
                if (p.totalHits > p.totalReplacements) {
                    "（另有 ${p.totalHits - p.totalReplacements} 处标题命中，未勾选替换标题）"
                } else ""
        }
    }

    fun applyNow(slots: Set<Int>?) {
        val p = plan ?: return
        val w = writer
        if (w == null) {
            message = "集合只读：写接口未接入，未写盘"
            return
        }
        val report = Search.applyReplace(w, p, slots)
        if (report.ok) {
            applied = true
            appliedCount += report.occurrences
            message = "${report.message}（事务已提交）"
            controller.refreshCollection()
            controller.note("替换：${report.message}", StatusLevel.OK)
        } else {
            message = "${report.message} · ${report.error ?: ""}"
            controller.note("替换失败：${report.error ?: report.message}", StatusLevel.ERROR)
        }
    }

    fun applyStep(accept: Boolean) {
        val p = plan ?: return
        val entry = p.entries.getOrNull(stepIndex) ?: return
        if (accept) {
            val w = writer
            if (w == null) {
                message = "集合只读：写接口未接入"
                return
            }
            val report = Search.applyReplaceOne(w, p, entry.slot)
            if (!report.ok) {
                message = "槽位 #${entry.slot} 替换失败：${report.error ?: report.message}"
                return
            }
            appliedCount += report.occurrences
            controller.refreshCollection()
            message = "已接受 #${entry.slot}（${report.occurrences} 处）"
        } else {
            message = "已跳过 #${entry.slot}"
        }
        stepIndex++
        if (stepIndex >= p.entries.size) {
            stepMode = false
            applied = true
            message = "逐个确认完成：共改写 $appliedCount 处（每步一次事务）"
            controller.note("替换完成：$appliedCount 处", StatusLevel.OK)
        }
    }

    LaunchedEffect(autoPreview) {
        if (autoPreview && query.isNotEmpty()) runPreview()
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(1040.dp).height(800.dp),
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
                        if (e.key == Key.Escape) {
                            onDismiss()
                            true
                        } else false
                    }
            ) {
                // ── 标题条 ──
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "替换",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = AppTheme.colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("必须先预览", AppTheme.colors.warning)
                    Spacer(Modifier.width(Sp.s))
                    Text(
                        "uMyReplaceDlg · 正文替换只动纯文本，HTML 标签原样保留",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.m))

                // ── 输入 ──
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    label = { Text("查找", fontSize = 10.5.sp) },
                    textStyle = TextStyle(fontSize = 13.sp),
                    colors = fieldColors(),
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(Sp.s))
                OutlinedTextField(
                    value = replacement,
                    onValueChange = { replacement = it },
                    singleLine = true,
                    label = { Text("替换为（可以是空 = 删除）", fontSize = 10.5.sp) },
                    textStyle = TextStyle(fontSize = 13.sp),
                    colors = fieldColors(),
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(Sp.s))

                // ── 选项 ──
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
                    OptionToggle("同时替换标题", replaceTitles) {
                        replaceTitles = !replaceTitles
                    }
                }
                Spacer(Modifier.height(Sp.s))

                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        message.ifBlank { "点「预览（不写盘）」看改前 / 改后，再决定是否写入" },
                        fontSize = 11.sp,
                        color = if (applied) AppTheme.colors.success else AppTheme.colors.textSecondary,
                        modifier = Modifier.weight(1f)
                    )
                    if (plan != null && !applied) {
                        Text(
                            "已勾选 ${checked.size} / ${plan?.entries?.size ?: 0}",
                            fontSize = 10.5.sp,
                            color = AppTheme.colors.textDisabled
                        )
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                HLine()

                // ── 预览表 ──
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    val p = plan
                    when {
                        p == null -> EmptyHint(
                            "还没有预览。预览只读，不会写盘。",
                            modifier = Modifier.padding(top = 60.dp)
                        )

                        p.isEmpty -> EmptyHint(
                            message.ifBlank { "没有命中" },
                            modifier = Modifier.padding(top = 60.dp)
                        )

                        stepMode -> {
                            val entry = p.entries.getOrNull(stepIndex)
                            if (entry == null) {
                                EmptyHint(
                                    "逐个确认已结束。需要再改请重新预览。",
                                    modifier = Modifier.padding(top = 60.dp)
                                )
                            } else {
                                StepEntry(
                                    entry = entry,
                                    index = stepIndex,
                                    total = p.entries.size,
                                    onAccept = { applyStep(true) },
                                    onSkip = { applyStep(false) }
                                )
                            }
                        }

                        else -> LazyColumn(Modifier.fillMaxSize()) {
                            items(items = p.entries, key = { it.slot }) { entry ->
                                PreviewEntryRow(
                                    entry = entry,
                                    replacement = p.replacement,
                                    checked = entry.slot in checked,
                                    enabled = !applied,
                                    onToggle = {
                                        checked = if (entry.slot in checked) {
                                            checked - entry.slot
                                        } else {
                                            checked + entry.slot
                                        }
                                    }
                                )
                            }
                        }
                    }
                }

                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "只读集合也能预览；写盘走 CollectionWriter.transaction（失败全部回滚）",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                    Spacer(Modifier.weight(1f))
                    SecondaryButton(text = "预览（不写盘）", onClick = { runPreview() })
                    Spacer(Modifier.width(Sp.s))
                    SecondaryButton(
                        text = "逐个确认",
                        enabled = plan != null && !applied && writer != null && plan!!.entries.isNotEmpty(),
                        onClick = {
                            stepMode = true
                            stepIndex = 0
                            appliedCount = 0
                            applied = false
                        }
                    )
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(
                        text = if (applied) "已写入 $appliedCount 处" else "全部替换（写盘）",
                        enabled = plan != null && !applied && writer != null &&
                            checked.isNotEmpty() && checked.any { slot -> plan?.entries?.any { it.slot == slot && it.replacements > 0 } == true },
                        onClick = { applyNow(checked) }
                    )
                    Spacer(Modifier.width(Sp.s))
                    SecondaryButton(text = "关闭", onClick = onDismiss)
                }
            }
        }
    }
}

@Composable
private fun fieldColors() = TextFieldDefaults.outlinedTextFieldColors(
    focusedBorderColor = AppTheme.colors.primary,
    unfocusedBorderColor = AppTheme.colors.border,
    backgroundColor = AppTheme.colors.surface
)

@Composable
private fun PreviewEntryRow(
    entry: Search.ReplaceEntry,
    replacement: String,
    checked: Boolean,
    enabled: Boolean,
    onToggle: () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (checked) AppTheme.colors.primaryBg.copy(alpha = 0.45f) else Color.Transparent,
                RoundedCornerShape(Rad.s)
            )
            .clickable(enabled = enabled) { onToggle() }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.Top
    ) {
        Checkbox(
            checked = checked,
            onCheckedChange = null,
            enabled = enabled,
            colors = CheckboxDefaults.colors(checkedColor = AppTheme.colors.primary)
        )
        Spacer(Modifier.width(Sp.xs))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "#${entry.slot}",
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    color = AppTheme.colors.textSecondary
                )
                Spacer(Modifier.width(6.dp))
                TypeBadge(entry.type)
                Spacer(Modifier.width(6.dp))
                Text(
                    entry.title.ifBlank { "（无标题）" },
                    fontSize = 12.sp,
                    color = AppTheme.colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    "${entry.replacements} 处",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = AppTheme.colors.primary
                )
            }
            for (pv in entry.previews) {
                Spacer(Modifier.height(3.dp))
                Text(
                    "改前：${pv.before}",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textDisabled,
                    textDecoration = TextDecoration.LineThrough,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    "改后：${pv.after}",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.success,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
            if (entry.replacements == 0) {
                Spacer(Modifier.height(3.dp))
                Text(
                    "只有标题命中；勾选「同时替换标题」才会改动",
                    fontSize = 10.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
        }
    }
    HLine(Modifier.padding(horizontal = Sp.xs))
}

/** 逐个确认：一次只看一个元素 */
@Composable
private fun StepEntry(
    entry: Search.ReplaceEntry,
    index: Int,
    total: Int,
    onAccept: () -> Unit,
    onSkip: () -> Unit
) {
    Column(Modifier.fillMaxSize().padding(Sp.m)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "逐个确认 ${index + 1} / $total",
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = AppTheme.colors.textPrimary
            )
            Spacer(Modifier.width(Sp.s))
            SmallPill("#${entry.slot}", AppTheme.colors.primary)
            Spacer(Modifier.width(6.dp))
            TypeBadge(entry.type)
            Spacer(Modifier.width(6.dp))
            Text(
                entry.title.ifBlank { "（无标题）" },
                fontSize = 12.sp,
                color = AppTheme.colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            Text("${entry.replacements} 处", fontSize = 11.sp, color = AppTheme.colors.primary)
        }
        Spacer(Modifier.height(Sp.s))
        HLine()
        Spacer(Modifier.height(Sp.s))
        Column(Modifier.weight(1f).fillMaxWidth()) {
            for (pv in entry.previews) {
                Text(
                    "改前：${pv.before}",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textDisabled,
                    textDecoration = TextDecoration.LineThrough
                )
                Spacer(Modifier.height(2.dp))
                Text("改后：${pv.after}", fontSize = 11.sp, color = AppTheme.colors.success)
                Spacer(Modifier.height(Sp.s))
            }
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                if (entry.replaceTitlesPreview()) "正文 + 标题都会被改写" else "只改写正文（标题未勾选）",
                fontSize = 10.5.sp,
                color = AppTheme.colors.textDisabled,
                modifier = Modifier.weight(1f)
            )
            SecondaryButton(text = "跳过", onClick = onSkip)
            Spacer(Modifier.width(Sp.s))
            PrimaryButton(text = "接受并下一项", onClick = onAccept)
        }
    }
}

private fun Search.ReplaceEntry.replaceTitlesPreview(): Boolean =
    titleAfter != null && titleCount > 0

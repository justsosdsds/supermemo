@file:OptIn(ExperimentalFoundationApi::class)

package com.supermemo.ui.settings

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Icon
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Switch
import androidx.compose.material.SwitchDefaults
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Info
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.AppSettings
import com.supermemo.core.SettingsStore
import com.supermemo.engine.DefaultSettingsStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TooltipBubble
import java.awt.Cursor

/**
 * ═══════════════════════════════════════════════════════════════
 *  选项对话框 —— 学习 / 队列 / 阅读 / 界面 / 数据 五组
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据流：
 *   `SettingsStore.load()` → 可编辑 draft →（保存）`SettingsStore.save()`
 *   「写入 collection.ini」额外调用 `writeToCollection(root, draft)`（只动 3 个确定键）。
 *
 * 不能确定语义 / 尚未接线的字段由 [OptionsCatalog] 标成灰显，tooltip 说明原因 ——
 * **不提供点了没效果的假开关**。
 *
 * @param store          设置存储；默认 `%APPDATA%\SuperMemoKotlin\settings.properties`
 * @param collectionRoot 当前集合根目录；非空时启用「从集合读取 / 写入 collection.ini」
 * @param onApplied      保存成功后回调（宿主机在这里把 theme/uiFont/uiFontScale 映射到
 *                       `UiSettings` 并立即生效）
 */
@Composable
fun OptionsDialog(
    store: SettingsStore = DefaultSettingsStore(),
    collectionRoot: String? = null,
    initialGroup: OptionsGroup = OptionsGroup.LEARNING,
    onApplied: (AppSettings) -> Unit = {},
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var draft by remember(store, collectionRoot) {
        // 有集合时以 collection.ini 的 3 个确定键为准（与 uOptions 打开即读 ini 的语义一致），
        // 其余字段用应用设置。
        val base = runCatching { store.load() }.getOrDefault(AppSettings())
        val fromIni = collectionRoot?.let { runCatching { store.readFromCollection(it) }.getOrNull() }
        mutableStateOf(
            if (fromIni == null) base
            else base.copy(
                defaultForgettingIndex = fromIni.defaultForgettingIndex,
                autoPostponeEnabled = fromIni.autoPostponeEnabled,
                autoSortQueue = fromIni.autoSortQueue
            )
        )
    }
    var group by remember(initialGroup) { mutableStateOf(initialGroup) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageIsError by remember { mutableStateOf(false) }
    val edits = remember { mutableStateMapOf<String, String>() }

    fun resetEdits() = edits.clear()

    fun persist(writeCollection: Boolean) {
        val snapshot = draft
        val saveError = runCatching { store.save(snapshot) }.exceptionOrNull()
        if (saveError != null) {
            message = "保存失败：${saveError.message}"
            messageIsError = true
            return
        }
        var extra = ""
        var failed = false
        if (writeCollection) {
            val root = collectionRoot
            if (root == null) {
                extra = " · 没有打开集合，未写 collection.ini"
            } else {
                val ok = runCatching { store.writeToCollection(root, snapshot) }.getOrDefault(false)
                extra = if (ok) " · 已写回 collection.ini（只改已存在的键）" else " · collection.ini 写入失败"
                failed = !ok
            }
        }
        onApplied(snapshot)
        resetEdits()
        message = "已保存应用设置$extra"
        messageIsError = failed
    }

    fun loadFromCollection() {
        val root = collectionRoot ?: return
        val fromIni = runCatching { store.readFromCollection(root) }.getOrNull()
        if (fromIni == null) {
            message = "读取失败：集合里没有 collection.ini"
            messageIsError = true
            return
        }
        // 只覆盖 collection.ini 有确定映射的 3 个字段
        draft = draft.copy(
            defaultForgettingIndex = fromIni.defaultForgettingIndex,
            autoPostponeEnabled = fromIni.autoPostponeEnabled,
            autoSortQueue = fromIni.autoSortQueue
        )
        resetEdits()
        message = "已从 collection.ini 读取 3 个确定键（其余字段保持应用设置）"
        messageIsError = false
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(900.dp).heightIn(max = 860.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 16.dp
        ) {
            Column(Modifier.fillMaxWidth().padding(Sp.l)) {
                // ── 标题栏 ──
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text("选项", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("可写回 collection.ini 的键：${OptionsCatalog.iniBackedFields.size} 个（只改已存在的）", colors.success)
                    Spacer(Modifier.weight(1f))
                    Text(
                        (store as? DefaultSettingsStore)?.file?.path ?: "应用设置",
                        fontSize = 10.5.sp,
                        color = colors.textDisabled,
                        fontFamily = FontFamily.Monospace
                    )
                    Spacer(Modifier.width(Sp.s))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                Text(
                    if (collectionRoot != null)
                        "已从 collection.ini 读取 3 个确定键；保存时只改已存在的键，其他字节不动。"
                    else
                        "未打开集合：只能保存到应用设置（theme/uiFont/uiFontScale 由宿主立即应用）。",
                    fontSize = 11.sp, color = colors.textSecondary, lineHeight = 16.sp
                )
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "「已接线」的项会立即保存并生效；灰显项要么原版映射未确定，要么当前没有读取方 —— " +
                        "hover 看原因，不提供假开关。",
                    fontSize = 11.sp, color = colors.textSecondary, lineHeight = 16.sp
                )
                Spacer(Modifier.height(Sp.m))
                HLine()

                // ── 左导航 + 右内容 ──
                Row(Modifier.fillMaxWidth().heightIn(max = 640.dp)) {
                    Column(Modifier.width(178.dp).padding(vertical = Sp.s)) {
                        OptionsGroup.values().forEach { g ->
                            GroupNavItem(
                                label = g.label,
                                count = OptionsCatalog.byGroup[g].orEmpty().size,
                                selected = group == g
                            ) { group = g }
                        }
                    }
                    Box(Modifier.width(1.dp).fillMaxHeight().background(colors.border))
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .verticalScroll(rememberScrollState())
                            .padding(start = Sp.l, end = Sp.xs, top = Sp.s, bottom = Sp.s)
                    ) {
                        Text(
                            group.label,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.textPrimary
                        )
                        Text(group.subtitle, fontSize = 10.5.sp, color = colors.textDisabled)
                        Spacer(Modifier.height(Sp.s))
                        OptionsCatalog.byGroup[group].orEmpty().forEach { field ->
                            OptionRow(
                                field = field,
                                draft = draft,
                                editText = edits[field.id],
                                onTextChange = { value ->
                                    edits[field.id] = value
                                    field.set(draft, value)?.let { draft = it }
                                },
                                onBoolChange = { v -> field.set(draft, v.toString())?.let { draft = it } },
                                onChoiceChange = { v -> field.set(draft, v)?.let { draft = it } }
                            )
                        }
                        Spacer(Modifier.height(Sp.m))
                        Text(
                            "提示：Auto-postpone 的 delay% / min / max 在原版是 postpone.ini 参数，" +
                                "不在 collection.ini —— 所以这里不会写它们。",
                            fontSize = 10.5.sp, color = colors.textDisabled, lineHeight = 15.sp
                        )
                    }
                }
                HLine()

                // ── 底部状态 + 按钮 ──
                Spacer(Modifier.height(Sp.s))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    val msg = message
                    if (msg != null) {
                        Text(
                            msg,
                            fontSize = 11.sp,
                            color = if (messageIsError) colors.danger else colors.success,
                            modifier = Modifier.weight(1f)
                        )
                    } else {
                        Text(
                            if (collectionRoot == null) "未打开集合：只能保存应用设置"
                            else "集合：$collectionRoot",
                            fontSize = 10.5.sp,
                            color = colors.textDisabled,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Spacer(Modifier.width(Sp.s))
                    TextButton(onClick = {
                        draft = AppSettings()
                        resetEdits()
                        message = "已恢复默认值（尚未保存）"
                        messageIsError = false
                    }) {
                        Text("恢复默认", color = colors.textSecondary, fontSize = 12.sp)
                    }
                    Spacer(Modifier.width(Sp.xs))
                    SecondaryButton(
                        text = "从集合读取",
                        enabled = collectionRoot != null,
                        onClick = { loadFromCollection() }
                    )
                    Spacer(Modifier.width(Sp.xs))
                    SecondaryButton(
                        text = "写入 collection.ini",
                        enabled = collectionRoot != null,
                        onClick = { persist(writeCollection = true) }
                    )
                    Spacer(Modifier.width(Sp.xs))
                    PrimaryButton(text = "保存") { persist(writeCollection = false) }
                    Spacer(Modifier.width(Sp.xs))
                    TextButton(onClick = onDismiss) {
                        Text("取消", color = colors.textSecondary, fontSize = 12.sp)
                    }
                }
            }
        }
    }
}

// ══════════════════════════════════════════════════════════════════
//  行控件
// ══════════════════════════════════════════════════════════════════

@Composable
private fun GroupNavItem(label: String, count: Int, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 1.dp, horizontal = 4.dp)
            .background(
                when {
                    selected -> colors.primaryBg
                    hovered -> colors.hover
                    else -> Color.Transparent
                },
                RoundedCornerShape(Rad.s)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() }
            .padding(horizontal = Sp.s, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            label,
            fontSize = 12.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) colors.primary else colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
        Text("$count", fontSize = 10.5.sp, color = colors.textDisabled, fontFamily = FontFamily.Monospace)
    }
}

@Composable
private fun OptionRow(
    field: OptionSpec,
    draft: AppSettings,
    editText: String?,
    onTextChange: (String) -> Unit,
    onBoolChange: (Boolean) -> Unit,
    onChoiceChange: (String) -> Unit
) {
    val colors = AppTheme.colors
    val enabled = field.editable
    val statusColor = when (field.status) {
        OptionStatus.LIVE -> colors.success
        OptionStatus.NOT_WIRED -> colors.textDisabled
        OptionStatus.UNSURE -> colors.warning
    }

    val content: @Composable () -> Unit = {
        Column(
            Modifier
                .fillMaxWidth()
                .alpha(if (enabled) 1f else 0.55f)
                .padding(vertical = 6.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(field.label, fontSize = 12.5.sp, color = colors.textPrimary)
                        Spacer(Modifier.width(6.dp))
                        SmallPill(field.status.label, statusColor)
                        if (field.isIniBacked) {
                            Spacer(Modifier.width(4.dp))
                            SmallPill("ini", colors.primary)
                        }
                    }
                    Text(
                        // 灰显项只显示一句摘要；完整原因在 hover tooltip 里，避免把滚动区撑爆
                        if (enabled || field.help.length <= 54) field.help
                        else field.help.take(54) + "…",
                        fontSize = 10.sp,
                        color = if (enabled) colors.textDisabled else colors.textSecondary,
                        lineHeight = 14.sp
                    )
                }
                Spacer(Modifier.width(Sp.m))
                when (field.kind) {
                    OptionKind.BOOL -> Switch(
                        checked = field.get(draft) == "true",
                        onCheckedChange = onBoolChange,
                        enabled = enabled,
                        colors = SwitchDefaults.colors(checkedThumbColor = colors.primary)
                    )

                    OptionKind.INT, OptionKind.DOUBLE, OptionKind.FLOAT -> Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(
                            value = editText ?: field.get(draft),
                            onValueChange = { onTextChange(it.filter { c -> c.isDigit() || c == '.' || c == '-' }) },
                            enabled = enabled,
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(
                                keyboardType = if (field.kind == OptionKind.INT) KeyboardType.Number else KeyboardType.Decimal
                            ),
                            textStyle = androidx.compose.ui.text.TextStyle(
                                fontSize = 12.sp,
                                fontFamily = FontFamily.Monospace,
                                color = colors.textPrimary
                            ),
                            modifier = Modifier.width(118.dp)
                        )
                        if (field.unit.isNotEmpty()) {
                            Spacer(Modifier.width(4.dp))
                            Text(field.unit, fontSize = 10.5.sp, color = colors.textDisabled)
                        }
                    }

                    OptionKind.CHOICE -> Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        val selected = field.get(draft)
                        field.choices.forEach { choice ->
                            val fontOk = field.id != "uiFont" ||
                                androidx.compose.runtime.remember(choice) { com.supermemo.ui.theme.UiFonts.available(choice) }
                            OptChip(
                                label = field.choiceLabel(choice),
                                selected = choice == selected,
                                enabled = enabled && fontOk
                            ) { onChoiceChange(choice) }
                        }
                    }

                    OptionKind.TEXT -> OutlinedTextField(
                        value = editText ?: field.get(draft),
                        onValueChange = onTextChange,
                        enabled = enabled,
                        singleLine = true,
                        textStyle = androidx.compose.ui.text.TextStyle(
                            fontSize = 12.sp,
                            color = colors.textPrimary
                        ),
                        modifier = Modifier.width(170.dp)
                    )
                }
            }
            if (field.rangeHint.isNotEmpty()) {
                Text(
                    "范围 ${field.rangeHint}",
                    fontSize = 9.5.sp,
                    color = colors.textDisabled
                )
            }
        }
    }

    if (enabled) {
        content()
    } else {
        TooltipArea(
            tooltip = { TooltipBubble("${field.status.label}：${field.help}") },
            delayMillis = 260,
            tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
        ) {
            content()
        }
    }
}

@Composable
private fun OptChip(label: String, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Box(
        Modifier
            .height(28.dp)
            .background(
                when {
                    selected -> colors.primaryBg
                    hovered && enabled -> colors.hover
                    else -> colors.surfaceAlt
                },
                RoundedCornerShape(6.dp)
            )
            .border(
                1.dp,
                if (selected) colors.primary.copy(alpha = 0.6f) else colors.border,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction, enabled = enabled)
            .pointerHoverIcon(if (enabled) PointerIcon(Cursor(Cursor.HAND_CURSOR)) else PointerIcon.Default)
            .clickable(enabled = enabled) { onClick() }
            .padding(horizontal = 9.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) colors.primary else colors.textSecondary
        )
    }
}

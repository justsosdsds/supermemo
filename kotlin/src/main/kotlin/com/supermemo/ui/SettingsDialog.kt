package com.supermemo.ui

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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Slider
import androidx.compose.material.SliderDefaults
import androidx.compose.material.Switch
import androidx.compose.material.SwitchDefaults
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ThemeMode
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.awt.Cursor
import kotlin.math.roundToInt

// ═══════════════════════════════════════════════════════════════
//  设置对话框：主题 / 字体 / 字号 / 快捷键
//  全部写入 Preferences，重启后保留。
// ═══════════════════════════════════════════════════════════════

@Composable
fun SettingsDialog(controller: AppController) {
    val s = controller.settings
    val scroll = rememberScrollState()

    AlertDialog(
        onDismissRequest = { controller.settingsVisible = false },
        title = {
            Text("设置", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
        },
        text = {
            Column(
                Modifier
                    .heightIn(max = 480.dp)
                    .widthIn(min = 420.dp)
                    .verticalScroll(scroll)
            ) {
                // ── 主题 ──
                GroupLabel("主题")
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                    ThemeMode.values().forEach { mode ->
                        ChoiceChip(
                            label = AppController.themeName(mode),
                            selected = s.theme == mode,
                            onClick = { controller.setTheme(mode) }
                        )
                    }
                }

                Spacer(Modifier.height(Sp.m))
                GroupLabel("界面字体")
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                    UiFonts.choices.take(3).forEach { font ->
                        val ok = remember(font) { UiFonts.available(font) }
                        ChoiceChip(
                            label = font,
                            selected = s.uiFont == font,
                            enabled = ok,
                            onClick = { controller.updateSettings { it.copy(uiFont = font) } }
                        )
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                    UiFonts.choices.drop(3).forEach { font ->
                        val ok = remember(font) { UiFonts.available(font) }
                        ChoiceChip(
                            label = font,
                            selected = s.uiFont == font,
                            enabled = ok,
                            onClick = { controller.updateSettings { it.copy(uiFont = font) } }
                        )
                    }
                }
                Spacer(Modifier.height(Sp.s))

                // ── 字号 ──
                SliderRow(
                    label = "界面字号",
                    valueText = "${(s.uiFontScale * 100).roundToInt()}%",
                    value = s.uiFontScale,
                    range = 0.85f..1.35f,
                    onChange = { v -> controller.updateSettings { it.copy(uiFontScale = v) } }
                )
                SliderRow(
                    label = "阅读字号",
                    valueText = "${(s.readingScale * 100).roundToInt()}%",
                    value = s.readingScale,
                    range = 0.80f..1.80f,
                    onChange = { v -> controller.updateSettings { it.copy(readingScale = v) } }
                )

                Spacer(Modifier.height(Sp.m))
                GroupLabel("交互")
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("单键快捷键", fontSize = 12.5.sp, color = AppTheme.colors.textPrimary)
                        Text(
                            "1–5 评分 · N 下一次 · Del 退役（在输入框里不会触发）",
                            fontSize = 10.5.sp,
                            color = AppTheme.colors.textDisabled
                        )
                    }
                    Switch(
                        checked = s.singleKeyShortcuts,
                        onCheckedChange = { v -> controller.updateSettings { it.copy(singleKeyShortcuts = v) } },
                        colors = SwitchDefaults.colors(checkedThumbColor = AppTheme.colors.primary)
                    )
                }

                Spacer(Modifier.height(Sp.m))
                GroupLabel("快捷键")
                ShortcutRow("Ctrl+K", "命令面板")
                ShortcutRow("Ctrl+O", "打开集合")
                ShortcutRow("Ctrl+W", "关闭集合")
                ShortcutRow("Ctrl+,", "设置")
                ShortcutRow("F5", "刷新集合")
                ShortcutRow("1–5", "评分 Bad / Fail / Pass / Good / Bright")
                ShortcutRow("N", "Next repetition")
                ShortcutRow("Del", "Done")
                ShortcutRow("Esc", "关闭浮层")

                Spacer(Modifier.height(Sp.m))
                GroupLabel("当前接入")
                Text(
                    "集合：${controller.collectionPath ?: "未打开"}\n" +
                        "实现：${ServiceLocator.diagnostic}\n" +
                        "学习引擎：" + (if (controller.engineReady) "已接入 DefaultLearningEngine" else "未接入"),
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textDisabled,
                    lineHeight = 16.sp
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { controller.settingsVisible = false }) {
                Text("完成", color = AppTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        dismissButton = {
            TextButton(onClick = {
                controller.updateSettings {
                    it.copy(
                        theme = ThemeMode.SYSTEM,
                        uiFont = UiFonts.SYSTEM,
                        uiFontScale = 1f,
                        readingScale = 1f,
                        singleKeyShortcuts = true
                    )
                }
                controller.note("已恢复默认设置（最近集合保留）")
            }) {
                Text("恢复默认", color = AppTheme.colors.textSecondary)
            }
        },
        shape = RoundedCornerShape(Rad.l),
        backgroundColor = AppTheme.colors.surface,
        contentColor = AppTheme.colors.textPrimary
    )
}

@Composable
private fun GroupLabel(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            text,
            fontSize = 10.5.sp,
            fontWeight = FontWeight.Bold,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.padding(vertical = 4.dp)
        )
        Spacer(Modifier.width(6.dp))
        Box(Modifier.weight(1f).height(1.dp).background(AppTheme.colors.border))
    }
}

@Composable
private fun ChoiceChip(
    label: String,
    selected: Boolean,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        selected -> AppTheme.colors.primaryBg
        hovered -> AppTheme.colors.hover
        else -> AppTheme.colors.surfaceAlt
    }
    Box(
        Modifier
            .height(28.dp)
            .background(bg, RoundedCornerShape(6.dp))
            .border(
                1.dp,
                if (selected) AppTheme.colors.primary.copy(alpha = 0.6f) else AppTheme.colors.border,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction, enabled = enabled)
            .pointerHoverIcon(if (enabled) PointerIcon(Cursor(Cursor.HAND_CURSOR)) else PointerIcon.Default)
            .clickable(enabled = enabled) { onClick() }
            .padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 11.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = when {
                !enabled -> AppTheme.colors.textDisabled
                selected -> AppTheme.colors.primary
                else -> AppTheme.colors.textSecondary
            }
        )
    }
}

@Composable
private fun SliderRow(
    label: String,
    valueText: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    onChange: (Float) -> Unit
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 12.sp, color = AppTheme.colors.textPrimary, modifier = Modifier.width(76.dp))
        Slider(
            value = value,
            onValueChange = onChange,
            valueRange = range,
            modifier = Modifier.weight(1f),
            colors = SliderDefaults.colors(thumbColor = AppTheme.colors.primary)
        )
        Spacer(Modifier.width(Sp.s))
        Text(valueText, fontSize = 11.sp, color = AppTheme.colors.textSecondary, modifier = Modifier.width(46.dp))
    }
}

@Composable
private fun ShortcutRow(keys: String, text: String) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        KeyCap(keys)
        Spacer(Modifier.width(Sp.s))
        Text(text, fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
    }
}

// ══════════════════════════════════════════════════════════════
//  Remember / Reschedule 的间隔输入
// ══════════════════════════════════════════════════════════════

@Composable
fun IntervalPromptDialog(
    request: IntervalRequest,
    onConfirm: (Int) -> Unit,
    onDismiss: () -> Unit
) {
    var text by remember(request) { mutableStateOf(request.defaultDays.toString()) }
    val title = if (request.kind == IntervalRequest.Kind.REMEMBER) "Remember" else "Reschedule"

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text("$title · 槽位 #${request.slot}", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        },
        text = {
            Column {
                Text(request.hint, fontSize = 12.sp, color = AppTheme.colors.textSecondary)
                Spacer(Modifier.height(Sp.m))
                OutlinedTextField(
                    value = text,
                    onValueChange = { v -> text = v.filter { it.isDigit() }.take(6) },
                    singleLine = true,
                    label = { Text("间隔（天）") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.width(180.dp)
                )
                Spacer(Modifier.height(Sp.xs))
                Text(
                    if (request.kind == IntervalRequest.Kind.REMEMBER)
                        "Remember 会创建新的学习记录并把元素纳入调度。"
                    else
                        "Reschedule 只改 interval，reps / AF 不动。",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val d = text.toIntOrNull()
                    if (d == null) onDismiss() else onConfirm(d)
                }
            ) { Text("确定", color = AppTheme.colors.primary) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消", color = AppTheme.colors.textSecondary) }
        },
        shape = RoundedCornerShape(Rad.l),
        backgroundColor = AppTheme.colors.surface,
        contentColor = AppTheme.colors.textPrimary
    )
}

// ══════════════════════════════════════════════════════════════
//  关于
// ══════════════════════════════════════════════════════════════

@Composable
fun AboutDialog(controller: AppController) {
    AlertDialog(
        onDismissRequest = { controller.aboutVisible = false },
        title = { Text("SuperMemo · Kotlin 迁移版", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column {
                Text(
                    "现代化桌面界面（C 模块）\n" +
                        "Compose Desktop 1.6.11 · Kotlin 2.0 · JVM 17",
                    fontSize = 11.5.sp,
                    color = AppTheme.colors.textSecondary,
                    lineHeight = 17.sp
                )
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Text(
                    "模块分工：\n" +
                        "  A data-core     集合读写 / 两阶段提交\n" +
                        "  B learning-core 调度 / Extract / Cloze / 优先级\n" +
                        "  C desktop-ui    本界面（三栏 + 顶栏 + 状态栏）\n" +
                        "  D reader        ReaderView 渲染与选区",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textSecondary,
                    lineHeight = 17.sp
                )
                Spacer(Modifier.height(Sp.s))
                Text(
                    "所有按钮直连 LearningEngine / CollectionReader，\n没有假数据：未打开集合时只显示空态。",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { controller.aboutVisible = false }) {
                Text("关闭", color = AppTheme.colors.primary)
            }
        },
        shape = RoundedCornerShape(Rad.l),
        backgroundColor = AppTheme.colors.surface,
        contentColor = AppTheme.colors.textPrimary
    )
}

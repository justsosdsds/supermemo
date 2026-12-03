package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.Icon
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.Grade
import com.supermemo.core.ThemeMode
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.Sp
import java.awt.Cursor

// ═══════════════════════════════════════════════════════════════
//  命令面板（Ctrl+K）
//
//  对应原版菜单的「所有命令」，搜索 + ↑↓ 选择 + Enter 执行。
//  每条命令都绑定到 AppController 里真实的方法。
// ═══════════════════════════════════════════════════════════════

data class PaletteCommand(
    val title: String,
    val group: String,
    val shortcut: String? = null,
    val enabled: Boolean = true,
    val action: () -> Unit
)

fun buildPaletteCommands(controller: AppController, onBrowse: () -> Unit): List<PaletteCommand> {
    val has = controller.hasCollection
    val engine = controller.engineReady
    val hasElement = controller.element != null
    val hasSel = controller.selection != null

    fun learn(title: String, shortcut: String?, action: () -> Unit) =
        PaletteCommand(title, "学习", shortcut, engine && hasElement, action)

    return listOf(
        // 文件
        PaletteCommand("打开集合…", "文件", "Ctrl+O", true, onBrowse),
        PaletteCommand("关闭集合", "文件", "Ctrl+W", has, controller::closeCollection),
        PaletteCommand("刷新集合", "文件", "F5", has, controller::refreshCollection),
        PaletteCommand("设置…", "文件", "Ctrl+,", true) { controller.settingsVisible = true },

        // 学习
        learn("Next repetition（Topic 复习）", "N") { controller.nextRepetition() },
        learn("评分 Bad（1）", "1") { controller.grade(Grade.BAD) },
        learn("评分 Fail（2）", "2") { controller.grade(Grade.FAIL) },
        learn("评分 Pass（3）", "3") { controller.grade(Grade.PASS) },
        learn("评分 Good（4）", "4") { controller.grade(Grade.GOOD) },
        learn("评分 Bright（5）", "5") { controller.grade(Grade.BRIGHT) },
        learn("Done（退役 Topic）", "Del") { controller.done() },
        learn("Remember…（设定初始间隔）", null) { controller.askRemember() },
        learn("Reschedule…（只改间隔）", null) { controller.askReschedule() },
        learn("Queue（加入学习队列）", null) { controller.queueElement() },
        PaletteCommand("Extract（摘录选中文字）", "学习", null, engine && hasSel, controller::extractSelection),
        PaletteCommand("Cloze（挖空选中文字）", "学习", null, engine && hasSel, controller::clozeSelection),
        PaletteCommand("高亮选中文字", "学习", null, hasSel, controller::highlightSelection),
        PaletteCommand("清除全部高亮", "学习", null, controller.highlights.isNotEmpty(), controller::clearHighlights),

        // 导航
        PaletteCommand("跳到下一个到期元素", "导航", null, has, controller::selectNextDue),
        PaletteCommand("跳到队列第一个元素", "导航", null, has, controller::selectFromQueue),
        PaletteCommand("展开知识树（到第 4 层）", "导航", null, has, controller::expandAll),
        PaletteCommand("折叠知识树", "导航", null, has, controller::collapseAll),
        PaletteCommand("回到根节点", "导航", null, has && controller.rootSlot > 0) {
            controller.selectSlot(controller.rootSlot)
        },

        // 视图
        PaletteCommand("切换主题", "视图", null, true, controller::cycleTheme),
        PaletteCommand("主题：跟随系统", "视图", null, true) { controller.setTheme(ThemeMode.SYSTEM) },
        PaletteCommand("主题：浅色", "视图", null, true) { controller.setTheme(ThemeMode.LIGHT) },
        PaletteCommand("主题：深色", "视图", null, true) { controller.setTheme(ThemeMode.DARK) },

        // 帮助
        PaletteCommand("关于 SuperMemo（Kotlin 迁移版）", "帮助", null, true) { controller.aboutVisible = true },
        PaletteCommand("快捷键说明", "帮助", null, true) { controller.settingsVisible = true }
    )
}

@Composable
fun CommandPalette(controller: AppController, onBrowse: () -> Unit) {
    val commands = buildPaletteCommands(controller, onBrowse)
    var query by remember { mutableStateOf("") }
    var index by remember { mutableStateOf(0) }
    val focus = remember { FocusRequester() }

    val q = query.trim()
    val filtered = remember(q, commands.size, controller.revision) {
        if (q.isEmpty()) commands
        else commands.filter { it.title.contains(q, true) || it.group.contains(q, true) }
    }
    val safeIndex = if (filtered.isEmpty()) 0 else index.coerceIn(0, filtered.size - 1)

    LaunchedEffect(Unit) { focus.requestFocus() }
    LaunchedEffect(q) { index = 0 }

    fun run(cmd: PaletteCommand) {
        if (!cmd.enabled) return
        controller.paletteVisible = false
        cmd.action()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.34f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { controller.paletteVisible = false },
        contentAlignment = Alignment.TopCenter
    ) {
        Surface(
            modifier = Modifier.padding(top = 80.dp).width(620.dp),
            shape = RoundedCornerShape(12.dp),
            color = AppTheme.colors.surface,
            elevation = 20.dp,
            border = androidx.compose.foundation.BorderStroke(1.dp, AppTheme.colors.border)
        ) {
            Column {
                // ── 输入行 ──
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.s),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Default.Search,
                        null,
                        tint = AppTheme.colors.textSecondary,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(Sp.s))
                    Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                        if (query.isEmpty()) {
                            Text("输入命令名，例如「评分」「主题」「打开」", fontSize = 13.sp, color = AppTheme.colors.textDisabled)
                        }
                        BasicTextField(
                            value = query,
                            onValueChange = { query = it },
                            singleLine = true,
                            textStyle = TextStyle(fontSize = 13.sp, color = AppTheme.colors.textPrimary),
                            cursorBrush = SolidColor(AppTheme.colors.primary),
                            modifier = Modifier
                                .fillMaxWidth()
                                .focusRequester(focus)
                                .onPreviewKeyEvent { e ->
                                    if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                    when (e.key) {
                                        Key.DirectionDown -> {
                                            if (filtered.isNotEmpty()) index = (safeIndex + 1).coerceAtMost(filtered.size - 1)
                                            true
                                        }

                                        Key.DirectionUp -> {
                                            if (filtered.isNotEmpty()) index = (safeIndex - 1).coerceAtLeast(0)
                                            true
                                        }

                                        Key.DirectionCenter, Key.Enter -> {
                                            filtered.getOrNull(safeIndex)?.let { run(it) }
                                            true
                                        }

                                        Key.Escape -> {
                                            controller.paletteVisible = false
                                            true
                                        }

                                        else -> false
                                    }
                                }
                        )
                    }
                    Text("${filtered.size} 条", fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
                }
                HLine()

                if (filtered.isEmpty()) {
                    Box(Modifier.fillMaxWidth().padding(Sp.l), contentAlignment = Alignment.Center) {
                        Text("没有匹配的命令", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
                    }
                } else {
                    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 380.dp)) {
                        itemsIndexed(filtered) { i, cmd ->
                            PaletteRow(
                                cmd = cmd,
                                selected = i == safeIndex,
                                onClick = { run(cmd) }
                            )
                        }
                    }
                }

                HLine()
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Sp.xs)
                ) {
                    KeyCap("↑↓")
                    Text("选择", fontSize = 10.sp, color = AppTheme.colors.textDisabled)
                    KeyCap("Enter")
                    Text("执行", fontSize = 10.sp, color = AppTheme.colors.textDisabled)
                    KeyCap("Esc")
                    Text("关闭", fontSize = 10.sp, color = AppTheme.colors.textDisabled)
                    Spacer(Modifier.weight(1f))
                    Text("按 Esc 或点空白处退出", fontSize = 10.sp, color = AppTheme.colors.textDisabled)
                }
            }
        }
    }
}

@Composable
private fun PaletteRow(cmd: PaletteCommand, selected: Boolean, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        selected -> AppTheme.colors.selected
        hovered -> AppTheme.colors.hover
        else -> Color.Transparent
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(bg)
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable(enabled = cmd.enabled, onClick = onClick)
            .padding(horizontal = Sp.m, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            cmd.title,
            fontSize = 12.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (cmd.enabled) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled,
            modifier = Modifier.weight(1f)
        )
        Text(cmd.group, fontSize = 10.sp, color = AppTheme.colors.textDisabled)
        Spacer(Modifier.width(Sp.s))
        if (cmd.shortcut != null) KeyCap(cmd.shortcut)
    }
}

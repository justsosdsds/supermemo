package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Text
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
import androidx.compose.foundation.focusable
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import com.supermemo.ui.theme.VerticalSplitter
import com.supermemo.ui.theme.uiFontFamily
import java.awt.Component

// ═══════════════════════════════════════════════════════════════
//  主窗口
//
//  ┌──────────────────────────────────────────────┐
//  │ 顶栏：集合名 | 搜索 | 命令 | 主题 | 设置        │
//  ├────────┬──────────────────────┬──────────────┤
//  │ 知识树  │  阅读 / 编辑区        │  学习属性     │
//  │        │  + 选中浮出工具条     │              │
//  ├────────┴──────────────────────┴──────────────┤
//  │ 学习操作栏                                    │
//  ├──────────────────────────────────────────────┤
//  │ 状态栏：槽位 | 到期 | 选中 | 负载 | 结果        │
//  └──────────────────────────────────────────────┘
//
//  左右栏可拖拽调宽（VerticalSplitter），全部 dp，高 DPI 自适应。
// ═══════════════════════════════════════════════════════════════

@Composable
fun MainScreen(controller: AppController, window: Component? = null) {
    val settings = controller.settings
    var searchQuery by remember { mutableStateOf("") }
    var leftWidth by remember { mutableStateOf(282.dp) }
    var rightWidth by remember { mutableStateOf(320.dp) }
    val rootFocus = remember { FocusRequester() }
    val density = LocalDensity.current

    val onBrowse: () -> Unit = {
        FileDialogs.chooseCollection(window, controller.collectionPath?.let { java.io.File(it).parent })?.let {
            controller.openCollection(it)
        }
    }

    AppTheme(
        mode = settings.theme,
        uiFont = settings.uiFont,
        fontScale = settings.uiFontScale
    ) {
        androidx.compose.runtime.CompositionLocalProvider(
            LocalReaderStyle provides ReaderStyle(
                scale = settings.readingScale,
                family = uiFontFamily(settings.uiFont)
            )
        ) {
            val colors = AppTheme.colors

            Box(Modifier.fillMaxSize().background(colors.background)) {
                Column(
                    Modifier
                        .fillMaxSize()
                        .focusRequester(rootFocus)
                        .focusable()
                        .onKeyEvent { e ->
                            handleShortcut(
                                e = e,
                                controller = controller,
                                searchQuery = searchQuery,
                                clearSearch = { searchQuery = "" },
                                onBrowse = onBrowse
                            )
                        }
                ) {
                    TopBar(
                        controller = controller,
                        searchQuery = searchQuery,
                        onSearchQueryChange = { searchQuery = it },
                        onBrowse = onBrowse,
                        onOpenSettings = { controller.settingsVisible = true },
                        onOpenPalette = { controller.paletteVisible = true }
                    )

                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        if (controller.hasCollection) {
                            Row(Modifier.fillMaxSize()) {
                                ContentsPanel(
                                    controller = controller,
                                    modifier = Modifier
                                        .width(leftWidth)
                                        .fillMaxHeight()
                                        .background(colors.surface)
                                )
                                VerticalSplitter(
                                    onDrag = { dx ->
                                        leftWidth = (leftWidth + with(density) { dx.toDp() })
                                            .coerceIn(180.dp, 560.dp)
                                    }
                                )
                                Column(Modifier.weight(1f).fillMaxHeight()) {
                                    ElementHeader(controller)
                                    Box(Modifier.weight(1f).fillMaxWidth().background(colors.surface)) {
                                        ReaderHost(
                                            html = controller.bodyHtml,
                                            modifier = Modifier.fillMaxSize(),
                                            callbacks = rememberReaderCallbacks(controller)
                                        )
                                        SelectionToolbar(
                                            controller = controller,
                                            modifier = Modifier
                                                .align(Alignment.BottomCenter)
                                                .padding(bottom = Sp.m)
                                        )
                                    }
                                    LearnBar(controller)
                                }
                                VerticalSplitter(
                                    onDrag = { dx ->
                                        rightWidth = (rightWidth - with(density) { dx.toDp() })
                                            .coerceIn(240.dp, 520.dp)
                                    }
                                )
                                PropertiesPanel(
                                    controller = controller,
                                    modifier = Modifier
                                        .width(rightWidth)
                                        .fillMaxHeight()
                                        .background(colors.surface)
                                )
                            }
                        } else {
                            WelcomeScreen(controller = controller, onBrowse = onBrowse)
                        }

                        if (searchQuery.isNotBlank() && controller.hasCollection) {
                            SearchOverlay(
                                controller = controller,
                                query = searchQuery,
                                onDismiss = { searchQuery = "" }
                            )
                        }
                    }

                    StatusBar(controller)
                }

                // ── 浮层：命令面板 / 设置 / 关于 / 间隔输入 ──
                if (controller.paletteVisible) {
                    CommandPalette(controller = controller, onBrowse = onBrowse)
                }
                if (controller.settingsVisible) {
                    SettingsDialog(controller)
                }
                if (controller.aboutVisible) {
                    AboutDialog(controller)
                }
                controller.intervalRequest?.let { req ->
                    IntervalPromptDialog(
                        request = req,
                        onConfirm = { controller.confirmInterval(it) },
                        onDismiss = { controller.cancelInterval() }
                    )
                }
            }

            LaunchedEffect(Unit) { rootFocus.requestFocus() }
        }
    }
}

@Composable
private fun rememberReaderCallbacks(controller: AppController): ReaderCallbacks =
    remember(controller) {
        object : ReaderCallbacks {
            override fun onSelectionChanged(sel: Selection?) {
                controller.onSelectionChanged(sel)
            }

            override fun onLinkClicked(href: String) {
                val slot = Regex("(\\d+)").find(href)?.groupValues?.get(1)?.toIntOrNull()
                if (slot != null && controller.elementOf(slot) != null) {
                    controller.selectSlot(slot)
                } else {
                    controller.note("链接：$href（不是元素链接，未处理）")
                }
            }

            override fun onBodyEdited(newBody: String) {
                controller.saveBody(newBody)
            }
        }
    }

/** 阅读区上方的标题条 */
@Composable
private fun ElementHeader(controller: AppController) {
    val el = controller.element
    Column {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.l, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (el == null) {
                Text("未选择元素", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
            } else {
                TypeBadge(el.type)
                Spacer(Modifier.width(8.dp))
                Text(
                    el.title.ifBlank { "（无标题）" },
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = AppTheme.colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                if (controller.isDue(el.slot)) {
                    SmallPill("今天到期", AppTheme.colors.warning)
                    Spacer(Modifier.width(8.dp))
                }
                Text(
                    "reps ${el.reps} · 间隔 ${el.interval} 天 · AF ${Fmt.af(el.af)}",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textSecondary
                )
            }
        }
        HLine()
    }
}

/**
 * 根节点快捷键（冒泡阶段：输入框先消费，没被消费的才到这里，
 * 所以打字时不会误触评分）。
 */
private fun handleShortcut(
    e: KeyEvent,
    controller: AppController,
    searchQuery: String,
    clearSearch: () -> Unit,
    onBrowse: () -> Unit
): Boolean {
    if (e.type != KeyEventType.KeyDown) return false
    // 对话框 / 命令面板有焦点时，按键交给它们自己处理
    if (controller.paletteVisible || controller.settingsVisible || controller.intervalRequest != null) return false

    val ctrl = e.isCtrlPressed
    val shift = e.isShiftPressed
    val single = controller.settings.singleKeyShortcuts

    if (ctrl) {
        return when (e.key) {
            Key.K -> {
                controller.paletteVisible = true
                true
            }

            Key.O -> {
                onBrowse()
                true
            }

            Key.W -> {
                controller.closeCollection()
                true
            }

            Key.Comma -> {
                controller.settingsVisible = true
                true
            }

            Key.E -> {
                controller.extractSelection()
                true
            }

            Key.C -> if (shift) {
                controller.clozeSelection()
                true
            } else false

            else -> false
        }
    }

    return when (e.key) {
        Key.Escape -> if (searchQuery.isNotEmpty()) {
            clearSearch()
            true
        } else false

        Key.F5 -> {
            controller.refreshCollection()
            true
        }

        Key.N -> if (single) {
            controller.nextRepetition(); true
        } else false

        Key.One, Key.Two, Key.Three, Key.Four, Key.Five -> {
            if (!single) return false
            val grade = when (e.key) {
                Key.One -> 1
                Key.Two -> 2
                Key.Three -> 3
                Key.Four -> 4
                else -> 5
            }
            controller.grade(grade)
            true
        }

        Key.Delete -> if (single) {
            controller.done(); true
        } else false

        else -> false
    }
}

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
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import com.supermemo.ui.theme.VerticalSplitter
import com.supermemo.ui.theme.uiFontFamily
import java.awt.Component

import com.supermemo.ui.FsrsTab
import com.supermemo.ui.settings.FsrsPanel
import com.supermemo.ui.extras.MercyDialog
import com.supermemo.ui.extras.LearnSimDialog
import com.supermemo.ui.extras.TasklistEditorDialog
import com.supermemo.ui.extras.HitEditorDialog
import com.supermemo.ui.extras.StylesheetEditorDialog
import com.supermemo.ui.extras.SpellDialog
import com.supermemo.ui.extras.PlanParamDialog
import com.supermemo.ui.extras.AncestorsBar
import com.supermemo.ui.extras.BackForwardBar
import com.supermemo.ui.tools.AnalysisDialog
import com.supermemo.ui.tools.ScriptEditorDialog
import com.supermemo.ui.tools.FileBrowserDialog
import com.supermemo.ui.tools.MailImportDialog
import com.supermemo.ui.tools.LayoutDialog
import com.supermemo.ui.tools.LocalizationDialog
import com.supermemo.ui.editor.FormatToolbar
import com.supermemo.ui.editor.LinkInsertDialog
import com.supermemo.ui.editor.ComponentPanel
import com.supermemo.ui.editor.EditorState
import com.supermemo.ui.priority.QueuePanel
import com.supermemo.ui.priority.SpreadDialog
import com.supermemo.ui.settings.OptionsDialog
import com.supermemo.ui.registry.RegistryBrowser
import com.supermemo.ui.webimport.WebImportDialog
import com.supermemo.core.FormatCommand
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.shape.RoundedCornerShape
import com.supermemo.ui.browser.BrowserScreen
import com.supermemo.ui.stats.StatsScreen
import com.supermemo.ui.learn.SessionScreen
import com.supermemo.ui.workload.PostponeDialog
import com.supermemo.ui.import.ImportDialog
import com.supermemo.ui.import.ExportDialog
import com.supermemo.ui.import.BackupDialog
import com.supermemo.ui.concept.ReferencePanel
import com.supermemo.ui.concept.LinkPanel
import com.supermemo.ui.concept.ConceptPanel
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Spacer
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
fun MainScreen(
    controller: AppController,
    window: Component? = null,
    smoke: Boolean = false,
    onSmokeDone: () -> Unit = {}
) {
    var smokeDone by remember { mutableStateOf(false) }
    LaunchedEffect(smokeDone) { if (smokeDone) onSmokeDone() }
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

                    // ── 视图切换条（阶段 2）──
                    if (controller.hasCollection) {
                        ViewSwitcher(controller)
                    }

                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        if (controller.hasCollection && controller.view == MainView.BROWSER) {
                            BrowserScreen(
                                controller = controller,
                                onOpenElement = { slot ->
                                    controller.selectSlot(slot)
                                    controller.view = MainView.READER
                                },
                                modifier = Modifier.fillMaxSize(),
                                onClose = { controller.view = MainView.READER }
                            )
                        } else if (controller.hasCollection && controller.view == MainView.QUEUE) {
                            QueuePanel(
                                manager = controller.priorityManager,
                                modifier = Modifier.fillMaxSize(),
                                refreshKey = controller.statsRefresh,
                                onOpenPriority = { controller.priorityManager?.let { } },
                                onOpenSpread = { controller.spreadVisible = true }
                            )
                        } else if (controller.hasCollection && controller.view == MainView.PLAN) {
                            SimplePlanView(controller)
                        } else if (controller.hasCollection && controller.view == MainView.STATS) {
                            StatsScreen(
                                stats = controller.statsStore,
                                modifier = Modifier.fillMaxSize(),
                                selectedSlot = controller.currentSlot.takeIf { it > 0 },
                                refreshKey = controller.statsRefresh,
                                onRequestPostpone = { controller.postponeVisible = true }
                            )
                        } else if (controller.hasCollection) {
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
                                    // 导航：面包屑（uAncestors）+ 返回/前进（uBack）
                                    if (controller.hasCollection) {
                                        AncestorsBar(
                                            nodes = controller.ancestors(),
                                            onOpen = { controller.selectSlot(it) }
                                        )
                                    }
                                    ElementHeader(controller)
                                    FormatToolbar(
                                        html = controller.bodyHtml,
                                        enabled = controller.writer != null,
                                        onCommand = { cmd, arg -> controller.applyFormat(cmd, arg) },
                                        onInsertLink = { controller.formatLinkVisible = true }
                                    )
                                    Box(Modifier.weight(1f).fillMaxWidth().background(colors.surface)) {
                                        ReaderHost(
                                            html = controller.bodyHtml,
                                            modifier = Modifier.fillMaxSize(),
                                            callbacks = rememberReaderCallbacks(controller),
                                            slot = controller.currentSlot,
                                            collectionRoot = controller.collectionPath,
                                            writer = controller.writer,
                                            title = controller.element?.title.orEmpty(),
                                            subtitle = controller.collectionName,
                                            backend = controller.readerBackend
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
                                RightPanel(
                                    controller = controller,
                                    width = rightWidth,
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

                // ── 阶段 2 浮层 ──
                if (controller.sessionVisible) {
                    SessionScreen(
                        controller = controller,
                        initialSlots = controller.sessionSlots,
                        onExit = {
                            controller.sessionVisible = false
                            controller.bumpStatsRefresh()
                        }
                    )
                }
                if (controller.importVisible) {
                    ImportDialog(
                        writer = controller.writer,
                        initialParentSlot = controller.currentSlot.takeIf { it > 0 } ?: 1,
                        onDismiss = { controller.importVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }
                if (controller.exportVisible) {
                    ExportDialog(
                        reader = controller.reader,
                        initialSlots = listOfNotNull(controller.currentSlot.takeIf { it > 0 }),
                        onDismiss = { controller.exportVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }
                if (controller.backupVisible) {
                    BackupDialog(
                        service = controller.backup,
                        collectionRoot = controller.collectionPath ?: "",
                        onDismiss = { controller.backupVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }
                // ── 阶段 5：15 个工具浮层（对应原版 10 个 PENDING 窗体 + Q 模块工具）──
                if (controller.mercyVisible) {
                    MercyDialog(
                        reader = controller.reader,
                        writer = controller.writer,
                        collectionRoot = controller.collectionPath?.let { java.io.File(it) },
                        prefs = controller.extrasPrefs,
                        onApplied = { n ->
                            controller.setStatus("仁慈重排：调整了 $n 个元素", StatusLevel.OK)
                            controller.bumpStatsRefresh()
                            controller.refreshCollection()
                        },
                        onDismiss = { controller.mercyVisible = false }
                    )
                }
                if (controller.learnSimVisible) {
                    LearnSimDialog(
                        reader = controller.reader,
                        onDismiss = { controller.learnSimVisible = false }
                    )
                }
                if (controller.tasklistVisible) {
                    TasklistEditorDialog(
                        collectionRoot = controller.collectionPath?.let { java.io.File(it) },
                        onDismiss = { controller.tasklistVisible = false }
                    )
                }
                if (controller.hitEditorVisible) {
                    HitEditorDialog(
                        collectionRoot = controller.collectionPath?.let { java.io.File(it) },
                        slot = controller.currentSlot,
                        prefs = controller.extrasPrefs,
                        onDismiss = { controller.hitEditorVisible = false }
                    )
                }
                if (controller.stylesheetVisible) {
                    StylesheetEditorDialog(
                        collectionRoot = controller.collectionPath?.let { java.io.File(it) },
                        prefs = controller.extrasPrefs,
                        onDismiss = { controller.stylesheetVisible = false }
                    )
                }
                if (controller.spellVisible) {
                    SpellDialog(
                        reader = controller.reader,
                        originalText = controller.spellTargetText,
                        onReplace = { fixed ->
                            controller.writer?.let { w ->
                                runCatching {
                                    w.transaction { putBody(controller.currentSlot, fixed) }
                                }.onSuccess {
                                    controller.setStatus("拼写检查：正文已更新", StatusLevel.OK)
                                    controller.refreshCollection()
                                }.onFailure { e ->
                                    controller.setStatus("拼写替换失败：${e.message}", StatusLevel.ERROR)
                                }
                            }
                            controller.spellVisible = false
                        },
                        onDismiss = { controller.spellVisible = false }
                    )
                }
                if (controller.planParamVisible) {
                    PlanParamDialog(
                        planner = controller.planner as? com.supermemo.engine.PlanService,
                        prefs = controller.extrasPrefs,
                        onDismiss = { controller.planParamVisible = false }
                    )
                }
                if (controller.analysisVisible) {
                    AnalysisDialog(
                        store = controller.opened?.reader as? com.supermemo.engine.CollectionStore,
                        onJump = { slot ->
                            controller.selectSlot(slot)
                            controller.analysisVisible = false
                        },
                        onDismiss = { controller.analysisVisible = false }
                    )
                }
                if (controller.scriptVisible) {
                    ScriptEditorDialog(
                        initialText = controller.bodyHtml,
                        onDismiss = { controller.scriptVisible = false }
                    )
                }
                if (controller.fileBrowserVisible) {
                    FileBrowserDialog(
                        initialDir = controller.collectionPath,
                        onPick = { picked ->
                            controller.setStatus("已选择：$picked", StatusLevel.OK)
                            controller.fileBrowserVisible = false
                        },
                        onDismiss = { controller.fileBrowserVisible = false }
                    )
                }
                if (controller.mailImportVisible) {
                    MailImportDialog(
                        writer = controller.writer,
                        onDismiss = { controller.mailImportVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }
                if (controller.layoutVisible) {
                    LayoutDialog(
                        root = controller.collectionPath,
                        onDismiss = { controller.layoutVisible = false }
                    )
                }
                if (controller.localizationVisible) {
                    LocalizationDialog(
                        collectionRoot = controller.collectionPath,
                        onDismiss = { controller.localizationVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }

                if (controller.formatLinkVisible) {
                    LinkInsertDialog(
                        onInsert = { url, text -> controller.insertLink(url, text) },
                        onDismiss = { controller.cancelInsertLink() }
                    )
                }
                if (controller.optionsVisible) {
                    OptionsDialog(
                        store = controller.settingsStore,
                        collectionRoot = controller.collectionPath,
                        onApplied = { s ->
                            controller.settingsStore.save(s)
                            controller.setStatus("设置已保存", StatusLevel.OK)
                        },
                        onDismiss = { controller.optionsVisible = false }
                    )
                }
                if (controller.fsrsPanelVisible) {
                    FsrsPanel(
                        rootPath = controller.collectionPath,
                        optimizer = com.supermemo.engine.FsrsFitter.forRoot(controller.collectionPath),
                        engine = controller.fsrsScheduler,
                        modifier = Modifier.fillMaxWidth(),
                        onModeChanged = { controller.applySchedulerMode(it) },
                        onRetentionChanged = { v -> controller.applyDesiredRetention(v) },
                        onParamsApplied = { p ->
                            runCatching { (controller.fsrsScheduler?.engine)?.params = p }
                            controller.setStatus("FSRS 参数已应用", StatusLevel.OK)
                        }
                    )
                }
                if (controller.registryVisible) {
                    val admin = controller.registryAdmin
                    if (admin != null) {
                        RegistryWindow(admin) { controller.registryVisible = false }
                    }
                }
                if (controller.webImportVisible) {
                    WebImportDialog(
                        writer = controller.writer,
                        initialParentSlot = controller.currentSlot.takeIf { it > 0 } ?: 1,
                        onDismiss = { controller.webImportVisible = false },
                        onStatus = { controller.setStatus(it, StatusLevel.OK) }
                    )
                }
                if (controller.spreadVisible) {
                    SpreadDialog(
                        manager = controller.priorityManager,
                        slots = controller.sessionSlots,
                        onApplied = { n ->
                            controller.setStatus("优先级已展开：$n 个元素", StatusLevel.OK)
                            controller.bumpStatsRefresh()
                        },
                        onDismiss = { controller.spreadVisible = false }
                    )
                }
                if (controller.postponeVisible) {
                    PostponeDialog(
                        store = controller.statsStore,
                        onApply = { params ->
                            val store = controller.statsStore
                            if (store != null) {
                                val st = runCatching { store.autoPostpone(params.copy(simulate = false)) }.getOrNull()
                                if (st != null) {
                                    controller.setStatus(
                                        "推迟完成：改动 ${st.changed}/${st.total}，负担 ${st.burdenBefore} -> ${st.burdenAfter}",
                                        StatusLevel.OK
                                    )
                                    controller.bumpStatsRefresh()
                                    controller.refreshCollection()
                                } else {
                                    controller.setStatus("推迟失败（引擎异常）", StatusLevel.ERROR)
                                }
                            }
                            controller.postponeVisible = false
                        },
                        onDismiss = { controller.postponeVisible = false }
                    )
                }
            }

            // ── 自检模式（--smoke）：逐个打开浮层，捕获异常 ──
            LaunchedEffect(Unit) {
                if (!smoke) return@LaunchedEffect
                val targets = controller.smokeTargets()
                for ((i, t) in targets.withIndex()) {
                    kotlinx.coroutines.delay(700)
                    controller.closeAllOverlays()
                    controller.smokeIndex = i
                    try {
                        t.second()
                        kotlinx.coroutines.delay(900)
                        controller.smokeLog += "${i + 1}/${targets.size} ${t.first} OK"
                    } catch (e: Throwable) {
                        controller.smokeLog += "${i + 1}/${targets.size} ${t.first} FAIL: ${e::class.simpleName}: ${e.message}"
                    }
                    controller.closeAllOverlays()
                }
                controller.smokeIndex = -2
                controller.smokeLog.forEach { println("[SMOKE] " + it) }
                val ok = controller.smokeLog.count { it.endsWith("OK") }
                val bad = controller.smokeLog.count { it.contains("FAIL") }
                println("[SMOKE] DONE ok=" + ok + " fail=" + bad)
                smokeDone = true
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


// ══════════════════════════════════════════════════════════════
//  阶段 2 集成组件
// ══════════════════════════════════════════════════════════════

/** 主视图切换条：阅读 / 浏览器 / 统计 + 学习会话 + 导入导出备份 */
@Composable
private fun ViewSwitcher(controller: AppController) {
    val colors = AppTheme.colors
    Row(
        Modifier
            .fillMaxWidth()
            .height(38.dp)
            .background(colors.surface)
            .padding(horizontal = Sp.m),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Sp.s)
    ) {
        MainView.entries.forEach { v ->
            val active = controller.view == v
            Text(
                v.label,
                fontSize = 12.sp,
                fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                color = if (active) colors.primary else colors.textSecondary,
                modifier = Modifier
                    .clip(RoundedCornerShape(Rad.s))
                    .background(if (active) colors.primary.copy(alpha = 0.10f) else Color.Transparent)
                    .clickable { controller.view = v }
                    .padding(horizontal = Sp.m, vertical = 4.dp)
            )
        }

        Spacer(Modifier.width(Sp.m))
        Box(Modifier.width(1.dp).height(18.dp).background(colors.border))

        ActionChip("← 返回", enabled = controller.hasCollection) { controller.goBack() }
        ActionChip("前进 →", enabled = controller.hasCollection) { controller.goForward() }

        // 学习会话（按 priority.sub 取到期元素）
        ActionChip(
            label = "学习会话",
            enabled = controller.engine != null,
            onClick = {
                val slots = controller.dueSlotsForSession()
                if (slots.isEmpty()) {
                    controller.setStatus("今天没有到期元素", StatusLevel.WARN)
                } else {
                    controller.startSession(slots)
                }
            }
        )
        ActionChip(
            label = "导入",
            enabled = controller.writer != null,
            onClick = { controller.importVisible = true }
        )
        ActionChip(
            label = "导出",
            enabled = controller.hasCollection,
            onClick = { controller.exportVisible = true }
        )
        ActionChip(
            label = "备份",
            enabled = controller.hasCollection,
            onClick = { controller.backupVisible = true }
        )
        ActionChip(
            label = "推迟",
            enabled = controller.statsStore != null,
            onClick = { controller.postponeVisible = true }
        )
    }
}

@Composable
private fun ActionChip(label: String, enabled: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label,
        fontSize = 12.sp,
        color = if (enabled) colors.textPrimary else colors.textDisabled,
        modifier = Modifier
            .clip(RoundedCornerShape(Rad.s))
            .then(if (enabled) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = Sp.m, vertical = 4.dp)
    )
}

/** 右栏：属性 / 来源 / 链接 / 概念 四个 tab */
@Composable
private fun RightPanel(
    controller: AppController,
    width: androidx.compose.ui.unit.Dp,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    Column(modifier) {
        // tab 头
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = Sp.s, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            RightTab.entries.forEach { tab ->
                val active = controller.rightTab == tab
                Text(
                    tab.label,
                    fontSize = 11.sp,
                    fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                    color = if (active) colors.primary else colors.textSecondary,
                    modifier = Modifier
                        .clip(RoundedCornerShape(Rad.s))
                        .background(if (active) colors.primary.copy(alpha = 0.10f) else Color.Transparent)
                        .clickable { controller.rightTab = tab }
                        .padding(horizontal = Sp.s, vertical = 3.dp)
                )
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(colors.border))
        Box(Modifier.weight(1f).fillMaxWidth()) {
            when (controller.rightTab) {
                RightTab.PROPERTIES -> PropertiesPanel(
                    controller = controller,
                    modifier = Modifier.fillMaxSize()
                )
                RightTab.REFERENCE -> ReferencePanel(
                    controller = controller,
                    modifier = Modifier.fillMaxSize()
                )
                RightTab.LINK -> LinkPanel(
                    controller = controller,
                    modifier = Modifier.fillMaxSize()
                )
                RightTab.CONCEPT -> ConceptPanel(
                    controller = controller,
                    modifier = Modifier.fillMaxSize()
                )
                RightTab.COMPONENTS -> {
                    // EditorState 是普通类（不是 @Composable），用 remember 按槽位缓存
                    val edState = remember(controller.currentSlot) {
                        EditorState(
                            store = controller.opened?.reader as? com.supermemo.engine.CollectionStore,
                            initialSlot = controller.currentSlot
                        )
                    }
                    ComponentPanel(state = edState, modifier = Modifier.fillMaxSize())
                }
                RightTab.FSRS -> FsrsTab(
                    card = controller.fsrsCard(),
                    nextRepTdt = controller.element?.nextRep ?: 0.0,
                    todayTdt = controller.todayTdt,
                    engine = controller.fsrsScheduler,
                    modifier = Modifier.fillMaxSize(),
                    todayDay = controller.dayIndex,
                    desiredRetention = controller.desiredRetention
                )
            }
        }
    }
}


// ══════════════════════════════════════════════════════════════
//  阶段 3 的集成包装（把各模块的复杂签名包成控制器友好的形式）
// ══════════════════════════════════════════════════════════════

/** 计划视图：任务 + 实际时长图表（计划的月历部分需要 PlanScreen 的完整参数，先给简化版） */
@Composable
private fun SimplePlanView(controller: AppController) {
    val colors = AppTheme.colors
    val planner = controller.planner
    if (planner == null) {
        Box(Modifier.fillMaxSize().background(colors.background), contentAlignment = Alignment.Center) {
            Text("计划服务未接入", fontSize = 13.sp, color = colors.textSecondary)
        }
        return
    }
    var tasks by remember(controller.statsRefresh) {
        mutableStateOf(runCatching { planner.tasks() }.getOrElse { emptyList() })
    }
    var minutes by remember(controller.statsRefresh) {
        mutableStateOf(runCatching { planner.actualMinutes("2000-01-01", "2099-12-31") }
            .getOrElse { emptyMap() })
    }
    Column(
        Modifier.fillMaxSize().background(colors.background).verticalScroll(rememberScrollState())
            .padding(Sp.m),
        verticalArrangement = Arrangement.spacedBy(Sp.m)
    ) {
        Text("计划与任务", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
        com.supermemo.ui.plan.TimeChart(minutes = minutes)
        com.supermemo.ui.plan.TaskList(
            tasks = tasks,
            onComplete = { t ->
                runCatching { planner.completeTask(t.slot) }
                controller.bumpStatsRefresh()
            },
            onAdd = { title, due, prio ->
                runCatching { planner.addTask(title, due, prio) }
                controller.bumpStatsRefresh()
            }
        )
    }
}

/** 注册表浏览器独立窗口（RegistryBrowser 需要 RegistryAdmin，宽度大，用 Dialog 更合适） */
@Composable
private fun RegistryWindow(admin: com.supermemo.core.RegistryAdmin, onDismiss: () -> Unit) {
    androidx.compose.ui.window.Dialog(
        onDismissRequest = onDismiss,
        properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            Modifier.fillMaxSize(0.92f)
                .background(AppTheme.colors.background)
                .padding(Sp.l)
        ) {
            Column(Modifier.fillMaxSize()) {
                Row(
                    Modifier.fillMaxWidth().padding(bottom = Sp.s),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("注册表管理器", fontSize = 15.sp, fontWeight = FontWeight.Bold,
                        color = AppTheme.colors.textPrimary)
                    Text("关闭", fontSize = 12.sp, color = AppTheme.colors.primary,
                        modifier = Modifier.clickable { onDismiss() })
                }
                com.supermemo.ui.registry.RegistryBrowser(admin = admin, modifier = Modifier.fillMaxSize())
            }
        }
    }
}

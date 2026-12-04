package com.supermemo.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.supermemo.ui.browser.ReplaceDialog
import com.supermemo.ui.concept.ConceptPanel
import com.supermemo.ui.concept.LinkPanel
import com.supermemo.ui.concept.ReferencePanel
import com.supermemo.ui.editor.LinkInsertDialog
import com.supermemo.ui.extras.HitEditorDialog
import com.supermemo.ui.extras.LearnSimDialog
import com.supermemo.ui.extras.MercyDialog
import com.supermemo.ui.extras.PlanParamDialog
import com.supermemo.ui.extras.SpellDialog
import com.supermemo.ui.extras.StylesheetEditorDialog
import com.supermemo.ui.extras.TasklistEditorDialog
import com.supermemo.ui.import.BackupDialog
import com.supermemo.ui.import.ExportDialog
import com.supermemo.ui.import.ImportDialog
import com.supermemo.ui.learn.SessionScreen
import com.supermemo.ui.priority.SpreadDialog
import com.supermemo.ui.registry.RegistryBrowser
import com.supermemo.ui.settings.FsrsPanel
import com.supermemo.ui.settings.OptionsDialog
import com.supermemo.ui.stats.StatsScreen
import com.supermemo.ui.tools.AnalysisDialog
import com.supermemo.ui.tools.FileBrowserDialog
import com.supermemo.ui.tools.LayoutDialog
import com.supermemo.ui.tools.LocalizationDialog
import com.supermemo.ui.tools.MailImportDialog
import com.supermemo.ui.tools.ScriptEditorDialog
import com.supermemo.ui.webimport.WebImportDialog
import com.supermemo.ui.workload.PostponeDialog

/**
 * 应用的全部浮层（26 个对话框 / 面板）。
 *
 * 为什么单独抽出来：
 *   · Compose 后端：作为 `Box` 里的覆盖层直接渲染（和以前一样）
 *   · JCEF 后端：**重量级组件会盖住轻量 Compose 内容**，所以这些浮层必须放进
 *     独立的 `JDialog`（见 `AppShell`），否则会被阅读区挡住。
 * 两种宿主复用同一份浮层定义，避免行为分叉。
 */
@Composable
fun AppOverlays(
    controller: AppController,
    onBrowse: () -> Unit = {}
) {
    if (controller.notesVisible) {
        NotesDialog(controller) { controller.notesVisible = false }
    }
    if (controller.highlightsVisible) {
        HighlightsDialog(controller) { controller.highlightsVisible = false }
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

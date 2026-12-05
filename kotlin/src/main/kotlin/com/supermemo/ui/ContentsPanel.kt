package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.material.TextFieldDefaults
import androidx.compose.material.Icon
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Assignment
import androidx.compose.material.icons.outlined.HelpOutline
import androidx.compose.material.icons.outlined.Lightbulb
import androidx.compose.material.icons.outlined.MenuBook
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerButton
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.PointerKeyboardModifiers
import androidx.compose.ui.input.pointer.isCtrlPressed
import androidx.compose.ui.input.pointer.isShiftPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogWindow
import androidx.compose.ui.window.rememberDialogState
import com.supermemo.core.ElementType
import com.supermemo.core.ExportRequest
import com.supermemo.core.RegistryFamily
import com.supermemo.engine.Exporter
import com.supermemo.engine.CollectionStore
import com.supermemo.ui.dialogs.AppDialogWindow
import com.supermemo.ui.dialogs.DialogCard
import com.supermemo.engine.TreeOps
import com.supermemo.ui.browser.FindDialog
import com.supermemo.ui.concept.ConceptMapPanel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.tree.ContextMenuItem
import com.supermemo.ui.tree.TreeClipboard
import com.supermemo.ui.tree.TreeContextMenu
import kotlinx.coroutines.launch
import java.awt.Cursor
import java.io.File
import javax.swing.JFileChooser

// ═══════════════════════════════════════════════════════════════
//  左栏：Contents 知识树
//
//  · 懒加载：只有展开的节点才 childrenOf()，折叠的节点不读子节点
//  · 类型图标 / 到期小圆点 / 子元素计数
//  · 当前元素高亮
//  · 右键菜单：结构与 uContents.lfm 的 PopupMenu1 对齐，动作全部交给
//    engine/TreeOps.kt（真调集合层，不是假按钮）
// ═══════════════════════════════════════════════════════════════

data class TreeRow(
    val slot: Int,
    val depth: Int,
    val title: String,
    val type: Int,
    val childCount: Int,
    val expanded: Boolean,
    val due: Boolean,
    val retired: Boolean = false
)

private data class TreeMenuState(val slot: Int, val x: Int, val y: Int)

private data class TextPrompt(
    val title: String,
    val hint: String,
    val initial: String,
    val confirmLabel: String = "OK",
    val onConfirm: (String) -> Unit
)

private data class BranchPrompt(val action: Int, val slot: Int, val count: Int) {
    companion object {
        const val LEARN = 0
        const val DISMISS = 1
    }
}

private data class BrowseState(val title: String, val slots: List<Int>)

private data class InfoState(val title: String, val body: String)

private data class AddChildState(val parent: Int)

@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun ContentsPanel(controller: AppController, modifier: Modifier = Modifier) {
    val expanded = controller.expanded
    val revision = controller.revision
    val rootSlot = controller.rootSlot
    val listState = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val panelFocus = remember { FocusRequester() }
    val density = LocalDensity.current

    // ── 树根（Concept → Set root 是本窗口的视图根，不写集合）──
    var rootOverride by remember { mutableStateOf<Int?>(null) }
    val effectiveRoot: Int = rootOverride?.takeIf { it > 0 } ?: rootSlot

    // ── 右键菜单 / 对话框状态 ──
    var menu by remember { mutableStateOf<TreeMenuState?>(null) }
    var prompt by remember { mutableStateOf<TextPrompt?>(null) }
    var deleteTarget by remember { mutableStateOf<Int?>(null) }
    var purgeTarget by remember { mutableStateOf<Int?>(null) }
    var branchPrompt by remember { mutableStateOf<BranchPrompt?>(null) }
    var addChild by remember { mutableStateOf<AddChildState?>(null) }
    var browse by remember { mutableStateOf<BrowseState?>(null) }
    var info by remember { mutableStateOf<InfoState?>(null) }
    var historyTarget by remember { mutableStateOf<Int?>(null) }
    var findVisible by remember { mutableStateOf(false) }
    var findScopeBranch by remember { mutableStateOf(false) }
    var mapVisible by remember { mutableStateOf(false) }
    var lastFindTerm by remember { mutableStateOf("") }
    var lastFindSlot by remember { mutableStateOf(-1) }
    var treeFontSize by remember {
        mutableStateOf(controller.extrasPrefs.getInt("tree.fontSize", 12).coerceIn(9, 24))
    }

    val rows = remember(controller.reader, revision, expanded, effectiveRoot) {
        flattenTree(controller, effectiveRoot)
    }

    // ══════════════════════════════════════════════════════════════
    //  小工具
    // ══════════════════════════════════════════════════════════════

    fun ops(): TreeOps? = controller.reader?.let { TreeOps(it, controller.writer) }

    fun noteOk(text: String) = controller.note(text, StatusLevel.OK)

    fun noteWarn(text: String) = controller.note(text, StatusLevel.WARN)

    fun mutate(label: String, selectSlot: Int = -1, block: (TreeOps) -> String) {
        val o = ops()
        if (o == null) {
            noteWarn("$label：集合未打开")
            return
        }
        if (controller.writer == null) {
            noteWarn("$label：集合是只读的（写接口未接入）")
            return
        }
        try {
            val msg = block(o)
            controller.refreshCollection()
            if (selectSlot > 0) controller.selectSlot(selectSlot, quiet = true)
            noteOk("$label · $msg")
        } catch (t: Throwable) {
            controller.note("$label 失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    fun expandedAncestorChain(slot: Int): List<Int> {
        val chain = ArrayList<Int>()
        val o = ops() ?: return chain
        var cur = slot
        var guard = 0
        while (cur > 0 && guard++ < 512) {
            chain.add(cur)
            val p = o.parentOf(cur)
            if (p == cur) break
            cur = p
        }
        return chain.reversed()
    }

    fun revealSlot(slot: Int) {
        if (slot <= 0) return
        for (a in expandedAncestorChain(slot)) {
            if (!controller.isExpanded(a)) controller.toggleExpanded(a)
        }
        controller.selectSlot(slot, quiet = true)
        val idx = rows.indexOfFirst { it.slot == slot }
        if (idx >= 0) scope.launch { listState.animateScrollToItem(idx) }
    }

    fun chooseDirectory(): String? = runCatching {
        val chooser = JFileChooser().apply {
            dialogTitle = "选择导出目录"
            fileSelectionMode = JFileChooser.DIRECTORIES_ONLY
            isAcceptAllFileFilterUsed = false
            val start = controller.collectionPath?.let { File(it).parentFile }
            if (start != null && start.isDirectory) currentDirectory = start
        }
        if (chooser.showOpenDialog(null) == JFileChooser.APPROVE_OPTION) {
            chooser.selectedFile?.absolutePath
        } else null
    }.getOrNull()

    fun exportFile(fileName: String, block: (File) -> Int) {
        val dir = chooseDirectory() ?: return
        val target = File(dir, fileName)
        try {
            val n = block(target)
            if (n > 0) noteOk("已导出 $n 个元素 → ${target.absolutePath}")
            else noteWarn("没有可导出的元素（分支为空或没有 Item）")
        } catch (t: Throwable) {
            controller.note("导出失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    fun exportWithEngine(fileName: String, format: String) {
        val dir = chooseDirectory() ?: return
        val r = controller.reader ?: run { noteWarn("集合未打开"); return }
        try {
            val report = Exporter(r).export(
                ExportRequest(
                    slots = listOf(controller.currentSlot),
                    targetDir = dir,
                    format = format,
                    includeChildren = true
                )
            )
            if (report.ok) noteOk("已导出 ${report.written} 个文件 → ${report.targetDir}")
            else controller.note("导出失败：${report.messages.joinToString(" · ")}", StatusLevel.ERROR)
        } catch (t: Throwable) {
            controller.note("导出失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    fun copyCurrent(slot: Int) {
        val o = ops() ?: run { noteWarn("复制不可用：集合未打开"); return }
        try {
            val snap = o.copySubtree(slot)
            TreeClipboard.put(snap)
            noteOk("已复制 ${snap.size} 个元素")
        } catch (t: Throwable) {
            controller.note("复制失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    fun pasteCurrent(slot: Int) {
        val snap = TreeClipboard.snapshot ?: run { noteWarn("剪贴板为空"); return }
        val o = ops() ?: run { noteWarn("粘贴不可用：集合未打开"); return }
        try {
            val created = o.pasteSubtree(slot, snap)
            controller.refreshCollection()
            if (created.isNotEmpty()) controller.selectSlot(created.first(), quiet = true)
            noteOk("已粘贴 ${created.size} 个元素（槽位 ${created.joinToString(",")}）")
        } catch (t: Throwable) {
            controller.note("粘贴失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    /**
     * 批量退役（多选时用）。逐个 retire，汇总结果。
     */
    fun retireMany(slots: Set<Int>) {
        if (slots.isEmpty()) return
        val o = ops() ?: return
        val parentOfFirst = o.parentOf(slots.first())
        mutate("Delete / Dismiss") {
            var total = 0
            var failed = 0
            for (s in slots) {
                val n = runCatching { it.retire(s, true) }.getOrElse { failed++; 0 }
                total += n
            }
            if (failed > 0) {
                "已退役 $total 个元素（$failed 项失败）"
            } else {
                "已退役 $total 个元素（共 ${slots.size} 项，+1=2，可在浏览器里找回）"
            }
        }
        controller.clearMultiSelection()
        if (parentOfFirst > 0) controller.selectSlot(parentOfFirst, quiet = true)
    }

    /**
     * 「退役」确认框。
     *
     * ⚠ 为什么用 Swing 的 JOptionPane 而不是 Compose 的 AlertDialog：
     *   Compose 的 AlertDialog 放在知识树这个 ComposePanel（约 276px 宽）里时，
     *   会被渲染成**面板内部**的图层并被裁剪 —— 弹窗挤在左下角、文字被切断，
     *   用户根本注意不到，表现就是「点了删除没反应」（实测截图确认）。
     *   Swing 对话框是独立的原生窗口，尺寸/位置/置顶都正常。
     */
    fun confirmRetire(slot: Int) {
        val targets = controller.selectedSlots.ifEmpty { setOf(slot) }
        val n = targets.size
        val branch = controller.branchSlotsOf(slot).size
        val msg = buildString {
            append("把槽位 ").append(slot)
            if (branch > 1) append(" 及其 ").append(branch - 1).append(" 个子元素")
            append(" 标记为退役？\n\n")
            if (n > 1) append("当前多选了 ").append(n).append(" 项，会一起退役。\n\n")
            append("· 数据全部保留，只把状态改成 2\n")
            append("· 树里默认不再显示，可在「视图 → 显示已退役元素」找回来")
        }
        val ok = javax.swing.JOptionPane.showConfirmDialog(
            null, msg, "退役（可恢复）",
            javax.swing.JOptionPane.OK_CANCEL_OPTION,
            javax.swing.JOptionPane.QUESTION_MESSAGE
        ) == javax.swing.JOptionPane.OK_OPTION
        if (ok) retireMany(targets)
    }

    /** 「彻底删除」确认框（物理移除，不可恢复）。用 Swing 的原因同上。 */
    fun confirmPurge(slot: Int) {
        val branch = controller.branchSlotsOf(slot).size
        val isRoot = runCatching {
            (controller.reader as? CollectionStore)?.contentsBuffer()?.rootRow() == slot
        }.getOrDefault(false)
        if (isRoot) {
            javax.swing.JOptionPane.showMessageDialog(
                null,
                "根节点不能删除 ——\ncontents.dat 必须保留一个没有父节点的根行，\n" +
                    "删掉它整棵知识树的结构就断了。",
                "不能删除根节点",
                javax.swing.JOptionPane.WARNING_MESSAGE
            )
            return
        }
        val msg = buildString {
            append("将【物理删除】槽位 ").append(slot)
            if (branch > 1) append(" 及其 ").append(branch - 1).append(" 个子元素")
            append("，共 ").append(branch).append(" 个元素。\n\n")
            append("落盘动作：\n")
            append("· contents.dat：从父链摘下，整行标为死行\n")
            append("· ElementInfo.dat：槽位置空（titleTextId = -1）\n")
            append("· priority.sub：从学习队列移除\n\n")
            append("⚠ 这一步不能撤销。只是不想再看到它的话，用「退役」就够了。")
        }
        val ok = javax.swing.JOptionPane.showConfirmDialog(
            null, msg, "彻底删除（不可恢复）· " + branch + " 个元素",
            javax.swing.JOptionPane.OK_CANCEL_OPTION,
            javax.swing.JOptionPane.WARNING_MESSAGE
        ) == javax.swing.JOptionPane.OK_OPTION
        if (ok) {
            mutate("彻底删除") {
                val cnt = it.purge(slot, wholeBranch = true)
                "已物理删除 $cnt 个元素（不可恢复）"
            }
            controller.clearMultiSelection()
        }
    }

    fun retireNow(slot: Int, wholeBranch: Boolean) {
        val o = ops() ?: return
        val parent = o.parentOf(slot)
        mutate("Delete / Dismiss") {
            val n = it.retire(slot, wholeBranch)
            if (parent > 0) controller.selectSlot(parent, quiet = true)
            "已退役 $n 个元素（+1=2，可在浏览器里找回）"
        }
        if (parent > 0) controller.selectSlot(parent, quiet = true)
    }

    fun executeBranchAction(action: Int, slot: Int, wholeBranch: Boolean) {
        when (action) {
            BranchPrompt.LEARN -> mutate(if (wholeBranch) "Learn branch" else "Learn") {
                val n = it.learn(slot, wholeBranch)
                "已把 $n 个元素加入学习队列（priority.sub 队尾）"
            }
            BranchPrompt.DISMISS -> retireNow(slot, wholeBranch)
        }
    }

    fun startBranchAction(action: Int, slot: Int) {
        val kids = controller.childrenOf(slot)
        if (kids.isEmpty()) {
            executeBranchAction(action, slot, wholeBranch = false)
        } else {
            branchPrompt = BranchPrompt(action, slot, kids.size + 1)
        }
    }

    fun findNext() {
        val term = lastFindTerm.trim()
        if (term.isEmpty()) {
            findVisible = true
            return
        }
        val r = controller.reader ?: return
        val slots = runCatching { r.allSlots() }.getOrDefault(emptyList())
        if (slots.isEmpty()) return
        val start = slots.indexOf(lastFindSlot)
        val ordered = if (start >= 0) slots.subList(start + 1, slots.size) + slots.subList(0, start + 1)
        else slots
        for (s in ordered) {
            val title = controller.titleOf(s)
            val body = runCatching { r.body(s) }.getOrDefault("")
            if (title.contains(term, ignoreCase = true) || body.contains(term, ignoreCase = true)) {
                lastFindSlot = s
                revealSlot(s)
                noteOk("找到：槽位 $s · ${title.ifBlank { "（无标题）" }}")
                return
            }
        }
        noteWarn("没有找到「$term」")
    }

    fun openBrowse(title: String, slots: List<Int>) {
        val live = slots.filter { it > 0 && controller.elementOf(it) != null }
        if (live.isEmpty()) {
            noteWarn("$title：没有元素")
        } else {
            browse = BrowseState(title, live)
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  右键菜单（结构 = uContents.lfm PopupMenu1 的可见部分）
    // ══════════════════════════════════════════════════════════════

    fun buildMenu(slot: Int): List<ContextMenuItem> {
        val element = controller.elementOf(slot)
        val type = element?.type ?: ElementType.TOPIC
        val canWrite = controller.writer != null
        val has = controller.hasCollection

        val newMenu = ContextMenuItem(
            "New",
            enabled = canWrite,
            children = listOf(
                ContextMenuItem("Item", enabled = canWrite) {
                    val ns = ops()?.createChild(slot, ElementType.ITEM, "New item")
                    if (ns != null) {
                        controller.refreshCollection()
                        controller.selectSlot(ns, quiet = true)
                        noteOk("New → Item：槽位 $ns")
                    }
                },
                ContextMenuItem("Topic", enabled = canWrite) {
                    val ns = ops()?.createChild(slot, ElementType.TOPIC, "New topic")
                    if (ns != null) {
                        controller.refreshCollection()
                        controller.selectSlot(ns, quiet = true)
                        noteOk("New → Topic：槽位 $ns")
                    }
                },
                ContextMenuItem("Add child", enabled = canWrite) {
                    addChild = AddChildState(slot)
                },
                ContextMenuItem("Insert sibling", shortcut = "Ins", enabled = canWrite) {
                    prompt = TextPrompt(
                        title = "Insert sibling",
                        hint = "新元素标题（插到槽位 $slot 之后，同父级、同类型）",
                        initial = "New element"
                    ) { title ->
                        val ns = ops()?.createSibling(slot, type, title)
                        if (ns != null) {
                            controller.refreshCollection()
                            controller.selectSlot(ns, quiet = true)
                            noteOk("Insert sibling：槽位 $ns")
                        } else noteWarn("Insert sibling 失败")
                    }
                },
                ContextMenuItem("Duplicate", shortcut = "Alt+D", enabled = canWrite) {
                    val ns = ops()?.duplicate(slot)
                    if (ns != null) {
                        controller.refreshCollection()
                        controller.selectSlot(ns, quiet = true)
                        noteOk("Duplicate：槽位 $ns")
                    } else noteWarn("Duplicate 失败")
                },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Folder", enabled = canWrite) {
                    val ns = ops()?.createChild(slot, ElementType.CONCEPT, "New folder")
                    if (ns != null) {
                        controller.refreshCollection()
                        controller.selectSlot(ns, quiet = true)
                        noteOk("New → Folder：槽位 $ns（type=4 Concept）")
                    }
                }
            )
        )

        val viewMenu = ContextMenuItem(
            "View",
            enabled = has,
            children = listOf(
                ContextMenuItem("Element", shortcut = "Shift+Enter") {
                    revealSlot(slot)
                    noteOk("View → Element：槽位 $slot")
                },
                ContextMenuItem("Branch") {
                    openBrowse("Branch of $slot", (ops()?.branchSlots(slot) ?: emptyList()))
                },
                ContextMenuItem("Descendants", shortcut = "Ctrl+Space") {
                    openBrowse("Descendants of $slot", (ops()?.descendants(slot) ?: emptyList()))
                },
                ContextMenuItem("Selection") {
                    openBrowse("Selection", listOf(controller.currentSlot))
                },
                ContextMenuItem("Children") {
                    openBrowse("Children of $slot", controller.childrenOf(slot))
                },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Map") { mapVisible = true },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Parent", shortcut = "Ctrl+Up", enabled = ops()?.parentOf(slot)?.let { it > 0 } ?: false) {
                    val p = ops()?.parentOf(slot) ?: 0
                    if (p > 0) revealSlot(p) else noteWarn("已经是根元素")
                },
                ContextMenuItem("First child", enabled = controller.childrenOf(slot).isNotEmpty()) {
                    controller.childrenOf(slot).firstOrNull()?.let { revealSlot(it) }
                },
                ContextMenuItem("Last child", shortcut = "Ctrl+Down", enabled = controller.childrenOf(slot).isNotEmpty()) {
                    controller.childrenOf(slot).lastOrNull()?.let { revealSlot(it) }
                },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Collapse", shortcut = "Ctrl+Alt+Enter") {
                    if (controller.isExpanded(slot)) controller.toggleExpanded(slot)
                    else controller.toggleExpanded(slot)
                }
            )
        )

        val searchMenu = ContextMenuItem(
            "Search",
            enabled = has,
            children = listOf(
                ContextMenuItem("Find") {
                    findScopeBranch = false
                    findVisible = true
                },
                ContextMenuItem("Find next", shortcut = "F3") { findNext() },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Search branch", shortcut = "Ctrl+F") {
                    findScopeBranch = true
                    findVisible = true
                }
            )
        )

        val conceptMenu = ContextMenuItem(
            "Concept",
            enabled = has,
            children = listOf(
                ContextMenuItem("Create", shortcut = "Ctrl+K", enabled = canWrite) {
                    mutate("Concept → Create", selectSlot = slot) {
                        if (it.convertToConcept(slot)) "槽位 $slot 已转成 Concept（+0=4）"
                        else "转换失败"
                    }
                },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Set root") {
                    rootOverride = slot
                    if (!controller.isExpanded(slot)) controller.toggleExpanded(slot)
                    controller.selectSlot(slot, quiet = true)
                    noteOk("Set root：树视图根 = 槽位 $slot（只影响本窗口，不写集合）")
                },
                ContextMenuItem("Set hook") {
                    info = InfoState(
                        "Concept → Set hook",
                        "原版 MIMakeHookClick 是 DispatchAction('MIMakeHookClick')，" +
                            "sm19src 里没有实现，collection.ini 也找不到可写的 hook 键。\n\n" +
                            "本实现不伪造落盘：当前元素 = 槽位 $slot。\n" +
                            "概念链（.lst）的 hook 只读展示见 概念编辑器 / 概念图。"
                    )
                }
            )
        )

        val exportMenu = ContextMenuItem(
            "Export",
            enabled = has,
            children = listOf(
                ContextMenuItem("Transfer elements", shortcut = "Ctrl+Shift+T") {
                    info = InfoState(
                        "Export → Transfer elements",
                        "原版 MITransferClick 是 DispatchAction('MITransferClick')，未实现。\n\n" +
                            "跨集合转移需要「导出可导入目录 + 目标集合导入」两段；\n" +
                            "本轮的 Importer/Exporter 还不是同一种磁盘格式，所以不做假动作。\n" +
                            "可用 Export → HTML/XML 先把分支导出到目录（报告记为 Open）。"
                    )
                },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Document") {
                    exportFile("contents_tree.txt") { target ->
                        if (ops()?.exportDocumentText(slot, target) == true) 1 else 0
                    }
                },
                ContextMenuItem("Q&A text file") {
                    exportFile("qa-branch.txt") { ops()?.exportQaText(slot, it) ?: 0 }
                },
                ContextMenuItem("XML", shortcut = "F8") { exportWithEngine("collection.xml", "xml") },
                ContextMenuItem("HTML") { exportWithEngine("branch", "html") },
                ContextMenuItem("", separatorBefore = true),
                ContextMenuItem("Source code") {
                    exportFile("source-branch.html") { ops()?.exportSourceCode(slot, it) ?: 0 }
                },
                ContextMenuItem("Subset") {
                    prompt = TextPrompt(
                        title = "Save as subset",
                        hint = "子集名（写到 <集合>\\subsets\\<name>.sub，int32 槽位数组）",
                        initial = "subset-" + System.currentTimeMillis()
                    ) { name ->
                        val r = ops()?.saveSubset(slot, name)
                        if (r?.first == true) noteOk("Subset：${r.second}") else noteWarn(r?.second ?: "写入失败")
                    }
                },
                ContextMenuItem("Learning data") {
                    exportFile("learning-branch.csv") { ops()?.exportLearningCsv(slot, it) ?: 0 }
                }
            )
        )

        val toolsMenu = ContextMenuItem(
            "Tools",
            enabled = has,
            children = listOf(
                ContextMenuItem("Name node", enabled = canWrite) {
                    prompt = TextPrompt(
                        "Name node",
                        "槽位 $slot 的新标题",
                        controller.titleOf(slot)
                    ) { title ->
                        mutate("Name node", selectSlot = slot) {
                            if (it.rename(slot, title)) "标题已写入并重读校验：$title" else "重命名失败"
                        }
                    }
                },
                ContextMenuItem("Regroup in folders", enabled = canWrite) {
                    mutate("Regroup in folders") {
                        val n = it.arrangeFolders(slot, flatten = true)
                        "已把 $n 个直接子元素按首字母分到 Concept 文件夹"
                    }
                },
                ContextMenuItem("Arrange in folders", enabled = canWrite) {
                    mutate("Arrange in folders") {
                        val n = it.arrangeFolders(slot, flatten = false)
                        "已把 $n 个直接子元素按首字母分到 Concept 文件夹"
                    }
                },
                ContextMenuItem("Random test", shortcut = "F11") {
                    val slots = ops()?.branchSlots(slot) ?: emptyList()
                    if (slots.isEmpty()) noteWarn("分支为空")
                    else {
                        val pick = slots.random()
                        revealSlot(pick)
                        noteOk("Random test：槽位 $pick · ${controller.titleOf(pick)}")
                    }
                }
            )
        )

        val fontMenu = ContextMenuItem("Font", onClick = {
            prompt = TextPrompt(
                "Font",
                "树字号（9–24，存 %APPDATA%\\SuperMemoKotlin\\extras.properties 的 tree.fontSize）",
                treeFontSize.toString()
            ) { text ->
                val n = text.trim().toIntOrNull()
                if (n == null) noteWarn("字号必须是整数")
                else {
                    treeFontSize = n.coerceIn(9, 24)
                    controller.extrasPrefs.put("tree.fontSize", treeFontSize)
                    runCatching { controller.extrasPrefs.save() }
                    noteOk("Font：树字号 = $treeFontSize")
                }
            }
        })

        return listOfNotNull(
            newMenu,
            viewMenu,
            ContextMenuItem("Rename", enabled = canWrite) {
                prompt = TextPrompt("Rename", "槽位 $slot 的新标题", controller.titleOf(slot)) { title ->
                    val o = ops()
                    if (o != null) {
                        try {
                            val ok = o.rename(slot, title)
                            controller.refreshCollection()
                            if (ok) noteOk("Rename：重读标题 = ${controller.titleOf(slot)}")
                            else noteWarn("Rename 失败（重读不一致）")
                        } catch (t: Throwable) {
                            controller.note("Rename 失败：${t.message}", StatusLevel.ERROR)
                        }
                    }
                }
            },
            ContextMenuItem("", separatorBefore = true),
            ContextMenuItem("Copy", onClick = { copyCurrent(slot) }),
            ContextMenuItem("Paste", enabled = canWrite && TreeClipboard.snapshot != null, onClick = { pasteCurrent(slot) }),
            /* 退役：只标记 +1=2，数据留着，可恢复（= 原版 SuperMemo 的 Delete 行为） */
                        ContextMenuItem("退役（可恢复）", enabled = canWrite) {
                            confirmRetire(slot)
                        },
                        /* 彻底删除：物理移除，不可恢复 */
                        ContextMenuItem("彻底删除…", enabled = canWrite) {
                            confirmPurge(slot)
                        },
            ContextMenuItem("Move", shortcut = "Ctrl+Shift+V", enabled = canWrite) {
                prompt = TextPrompt(
                    "Move element",
                    "目标父槽位（不能是它自己或自己的子孙）",
                    (ops()?.parentOf(slot)?.toString() ?: "1")
                ) { text ->
                    val target = text.trim().toIntOrNull()
                    if (target == null) noteWarn("请输入整数槽位")
                    else {
                        val ok = ops()?.moveTo(slot, target, -1) == true
                        if (ok) {
                            controller.refreshCollection()
                            revealSlot(target)
                            noteOk("Move：槽位 $slot → 父级 $target")
                        } else noteWarn("Move 失败（目标非法或 contents 链异常）")
                    }
                }
            },
            ContextMenuItem("", separatorBefore = true),
            ContextMenuItem("Learn", shortcut = "Ctrl+L") { startBranchAction(BranchPrompt.LEARN, slot) },
            ContextMenuItem("Dismiss", shortcut = "Ctrl+D") { startBranchAction(BranchPrompt.DISMISS, slot) },
            // 历史记录之前**只有 Ctrl+Shift+H** 一个入口，而 Ctrl+Shift 在中文 Windows 上
            // 常被输入法当成切换热键吞掉（实测：按键连 AWT 分发器都到不了）。
            // 补一个菜单入口，保证不依赖那个组合键也能打开。
            ContextMenuItem("Repetition history…", shortcut = "Ctrl+Shift+H") {
                historyTarget = slot
            },
            searchMenu,
            ContextMenuItem("", separatorBefore = true),
            conceptMenu,
            exportMenu,
            toolsMenu,
            ContextMenuItem("", separatorBefore = true),
            fontMenu,
            ContextMenuItem("", separatorBefore = true),
            ContextMenuItem(
                "Process branch",
                enabled = has,
                children = listOf(
                    ContextMenuItem("Learn all") {
                        mutate("Process branch → Learn all") {
                            "已把 ${it.learn(slot, true)} 个元素加入学习队列"
                        }
                    },
                    ContextMenuItem("Dismiss all") {
                        retireNow(slot, true)
                    },
                    ContextMenuItem("Repair all") {
                        mutate("Process branch → Repair all") {
                            "修复了 ${it.repairBranch(slot)} 行 contents 链"
                        }
                    },
                    ContextMenuItem("Postpone all") {
                        mutate("Process branch → Postpone all") {
                            "推迟了 ${it.postponeBranch(slot, 50)} 个元素（+16）"
                        }
                    }
                )
            ),
            ContextMenuItem("", separatorBefore = true),
            ContextMenuItem("Close", shortcut = "Ctrl+F4") {
                rootOverride = null
                val r = controller.rootSlot
                if (r > 0) controller.selectSlot(r, quiet = true)
                noteOk("Close：回到根槽位 $r")
            }
        )
    }

    // ══════════════════════════════════════════════════════════════
    //  键盘快捷键（原版 Invisible 菜单的可见入口；面板获得焦点时生效）
    // ══════════════════════════════════════════════════════════════

    fun handleKey(e: androidx.compose.ui.input.key.KeyEvent): Boolean {
        if (e.type != KeyEventType.KeyDown) return false
        val slot = controller.currentSlot
        val ctrl = e.isCtrlPressed
        val shift = e.isShiftPressed
        return when {
            ctrl && shift && e.key == Key.H -> {
                if (slot > 0) historyTarget = slot
                true
            }
            ctrl && shift && e.key == Key.K -> {
                info = InfoState(
                    "Link member",
                    "原版 Invisible → Link member（Linkmember1Click）走 registry/Link 成员链。\n" +
                        "当前右栏「链接」页已能查看/增删元素链接；从树直接绑定成员需要选成员的目标对话框，" +
                        "本轮没有做，记为 Open。"
                )
                true
            }
            ctrl && shift && e.key == Key.X -> {
                val parent = ops()?.parentOf(slot) ?: 0
                if (parent > 0) revealSlot(parent) else noteWarn("已经是根元素")
                true
            }
            ctrl && e.key == Key.G -> {
                prompt = TextPrompt("Go to", "跳到槽位号", slot.toString()) { text ->
                    val target = text.trim().toIntOrNull()
                    if (target == null || controller.elementOf(target) == null) noteWarn("槽位不存在")
                    else revealSlot(target)
                }
                true
            }
            ctrl && shift && e.key == Key.A -> {
                controller.webImportVisible = true
                true
            }
            ctrl && shift && e.key == Key.T -> {
                info = InfoState("Transfer elements", "原版 MITransferClick 未实现（DispatchAction）；见 Export 菜单说明。")
                true
            }
            ctrl && e.key == Key.L -> {
                if (slot > 0) startBranchAction(BranchPrompt.LEARN, slot)
                true
            }
            ctrl && e.key == Key.D -> {
                if (slot > 0) startBranchAction(BranchPrompt.DISMISS, slot)
                true
            }
            ctrl && e.key == Key.F -> {
                if (slot > 0) findScopeBranch = true
                findVisible = true
                true
            }
            ctrl && e.key == Key.K -> {
                if (slot > 0) mutate("Concept → Create", selectSlot = slot) {
                    if (it.convertToConcept(slot)) "槽位 $slot 已转成 Concept（+0=4）" else "转换失败"
                }
                true
            }
            ctrl && e.key == Key.Insert -> {
                if (slot > 0) copyCurrent(slot)
                true
            }
            ctrl && e.key == Key.F4 -> {
                rootOverride = null
                val r = controller.rootSlot
                if (r > 0) controller.selectSlot(r, quiet = true)
                true
            }
            e.key == Key.F3 -> { findNext(); true }
            e.key == Key.F8 -> { if (slot > 0) exportWithEngine("collection.xml", "xml"); true }
            e.key == Key.F11 -> {
                val slots = ops()?.branchSlots(slot) ?: emptyList()
                if (slots.isNotEmpty()) {
                    val pick = slots.random()
                    revealSlot(pick)
                    noteOk("Random test：槽位 $pick")
                }
                true
            }
            e.isAltPressed && e.key == Key.P -> {
                controller.view = MainView.QUEUE
                true
            }
            e.key == Key.Escape -> {
                menu = null
                prompt = null
                true
            }
            else -> false
        }
    }

    // ══════════════════════════════════════════════════════════════
    //  界面
    // ══════════════════════════════════════════════════════════════

    // 面板实际宽度（dp）—— 右键菜单要按它收敛宽度，否则面板拖窄时菜单会被裁
    var panelWidthDp by remember { mutableStateOf(276f) }

    Column(
        modifier
            .fillMaxHeight()
            .onGloballyPositioned { c ->
                runCatching {
                    panelWidthDp = c.size.width / density.density
                }
            }
            .focusRequester(panelFocus)
            .focusable()
            .onPreviewKeyEvent { handleKey(it) }
    ) {
        // ── 面板头 ──
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = Sp.m, end = Sp.s, top = Sp.s, bottom = Sp.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "Contents",
                fontWeight = FontWeight.Bold,
                fontSize = 12.5.sp,
                color = AppTheme.colors.textPrimary
            )
            Spacer(Modifier.width(6.dp))
            Text("${rows.size} 项", fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
            if (rootOverride != null) {
                Spacer(Modifier.width(6.dp))
                Text("root=${effectiveRoot}", fontSize = 10.sp, color = AppTheme.colors.warning)
            }
            Spacer(Modifier.weight(1f))
            IconAction(
                icon = Icons.Default.Refresh,
                tooltip = "刷新集合（F5）",
                enabled = controller.hasCollection,
                size = 26.dp,
                onClick = { controller.refreshCollection() }
            )
        }
        HLine()

        if (!controller.hasCollection) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("未打开集合", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
            }
            return@Column
        }

        // 可见顺序（Shift 范围选择用：范围是「视觉范围」不是数据顺序）
        val visibleOrder = rows.map { it.slot }

        // ── 树 ──
        Box(Modifier.weight(1f).fillMaxWidth()) {
            LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
                items(rows, key = { it.slot }) { row ->
                    TreeItemRow(
                        row = row,
                        selected = row.slot == controller.currentSlot,
                        multiSelected = controller.isMultiSelected(row.slot),
                        retired = row.retired,
                        fontSize = treeFontSize,
                        onSelect = { ctrl, shift ->
                            when {
                                shift -> controller.rangeSelectTo(row.slot, visibleOrder)
                                ctrl -> controller.toggleMultiSelect(row.slot)
                                else -> controller.selectSingle(row.slot)
                            }
                            panelFocus.requestFocus()
                        },
                        onToggle = { controller.toggleExpanded(row.slot) },
                        onContextMenu = { slot, wx, wy ->
                            controller.selectSlot(slot, quiet = true)
                            panelFocus.requestFocus()
                            menu = TreeMenuState(slot, wx, wy)
                        }
                    )
                }
            }
        }

        HLine()
        // ── 面板脚 ──
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("到期 ${controller.dueSlots.size}", fontSize = 10.5.sp, color = AppTheme.colors.warning)
            Spacer(Modifier.weight(1f))
            Text(
                if (controller.readOnly) "只读" else "可写",
                fontSize = 10.5.sp,
                color = if (controller.readOnly) AppTheme.colors.textDisabled else AppTheme.colors.success
            )
        }
    }

    // ── 右键菜单 ──
    menu?.let { state ->
        TreeContextMenu(
            x = state.x,
            y = state.y,
            items = buildMenu(state.slot),
            // 菜单宽度 = min(238dp, 面板宽 - 8dp)，面板拖到 180px 也不会被裁
            maxWidthDp = (panelWidthDp - 8f).coerceAtLeast(120f),
            onDismiss = { menu = null }
        )
    }

    AppDialogWindow(
        visible = prompt != null,
        title = prompt?.title ?: "输入",
        width = 640, height = 340,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { prompt = null }
    ) {
        // ── 文本输入（Rename / Insert sibling / Name node / Subset / Move / Font）──
        prompt?.let { p ->
            var text by remember(p) { mutableStateOf(p.initial) }
            DialogCard(
                onDismissRequest = { prompt = null },
                title = { Text(p.title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
                text = {
                    Column {
                        Text(p.hint, fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
                        Spacer(Modifier.height(Sp.s))
                        OutlinedTextField(
                            value = text,
                            onValueChange = { text = it },
                            singleLine = true,
                            textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp),
                            colors = TextFieldDefaults.outlinedTextFieldColors(
                                focusedBorderColor = AppTheme.colors.primary,
                                unfocusedBorderColor = AppTheme.colors.border
                            ),
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                },
                confirmButton = {
                    TextButton(onClick = {
                        val v = text
                        prompt = null
                        p.onConfirm(v)
                    }) { Text(p.confirmLabel, color = AppTheme.colors.primary) }
                },
                dismissButton = {
                    TextButton(onClick = { prompt = null }) { Text("取消", color = AppTheme.colors.textSecondary) }
                }
            )
        }
    }

    AppDialogWindow(
        visible = branchPrompt != null,
        title = branchPrompt?.let { if (it.action == BranchPrompt.LEARN) "Learn · 分支级" else "Dismiss · 分支级" } ?: "确认",
        width = 640, height = 330,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { branchPrompt = null }
    ) {
        // ── Learn / Dismiss 分支级确认 ──
        branchPrompt?.let { bp ->
            DialogCard(
                onDismissRequest = { branchPrompt = null },
                title = {
                    Text(
                        if (bp.action == BranchPrompt.LEARN) "Learn · 分支级" else "Dismiss · 分支级",
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 15.sp
                    )
                },
                text = {
                    Text(
                        "选中元素有子树（共 ${bp.count} 个元素）。\n\n" +
                            "只处理这个元素，还是整个分支？",
                        fontSize = 12.sp
                    )
                },
                confirmButton = {
                    TextButton(onClick = {
                        branchPrompt = null
                        executeBranchAction(bp.action, bp.slot, wholeBranch = false)
                    }) { Text("只处理这个", color = AppTheme.colors.primary) }
                },
                dismissButton = {
                    TextButton(onClick = {
                        branchPrompt = null
                        executeBranchAction(bp.action, bp.slot, wholeBranch = true)
                    }) { Text("整个分支", color = AppTheme.colors.warning) }
                }
            )
        }
    }

    AppDialogWindow(
        visible = addChild != null,
        title = "Add child · 类型",
        width = 600, height = 460,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { addChild = null }
    ) {
        // ── New → Add child：类型选择（原版取工具栏当前类型；这里让用户选）──
        addChild?.let { ac ->
            DialogCard(
                onDismissRequest = { addChild = null },
                title = { Text("Add child · 类型", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
                text = {
                    Column {
                        Text("在槽位 ${ac.parent} 下新建子元素：", fontSize = 12.sp)
                        Spacer(Modifier.height(Sp.s))
                        listOf(
                            "Topic" to ElementType.TOPIC,
                            "Item" to ElementType.ITEM,
                            "Task" to ElementType.TASK,
                            "Concept" to ElementType.CONCEPT
                        ).forEach { (label, type) ->
                            TextButton(onClick = {
                                addChild = null
                                val ns = ops()?.createChild(ac.parent, type, "New ${label.lowercase()}")
                                if (ns != null) {
                                    controller.refreshCollection()
                                    controller.selectSlot(ns, quiet = true)
                                    noteOk("Add child → $label：槽位 $ns")
                                } else noteWarn("Add child 失败")
                            }) { Text("$label（type=$type）", fontSize = 12.sp, color = AppTheme.colors.primary) }
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = { addChild = null }) { Text("取消", color = AppTheme.colors.textSecondary) }
                }
            )
        }
    }

    AppDialogWindow(
        visible = historyTarget != null,
        title = historyTarget?.let { "Repetition history · 槽位 $it" } ?: "Repetition history",
        width = 760, height = 580,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { historyTarget = null }
    ) {
        // ── Repetition history ──
        historyTarget?.let { slot ->
            val history = remember(slot, controller.statsStore, controller.revision) {
                runCatching { controller.statsStore?.historyOf(slot) ?: emptyList() }.getOrDefault(emptyList())
            }
            DialogCard(
                onDismissRequest = { historyTarget = null },
                title = { Text("Repetition history · 槽位 $slot", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
                text = {
                    Column(Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState())) {
                        if (history.isEmpty()) {
                            Text("没有历史记录（或统计服务未接入）", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
                        } else {
                            for (h in history) {
                                Text(
                                    "#${h.row}  ${h.whenDate}  reps=${h.reps}  lapses=${h.lapses}  " +
                                        "grade=${h.grade}  newInterval=${h.newIntervalMs}ms",
                                    fontSize = 11.sp,
                                    color = AppTheme.colors.textPrimary
                                )
                            }
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = { historyTarget = null }) { Text("关闭", color = AppTheme.colors.primary) }
                }
            )
        }
    }

    AppDialogWindow(
        visible = browse != null,
        title = browse?.title ?: "浏览",
        width = 760, height = 620,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { browse = null }
    ) {
        // ── View → Branch / Descendants / Selection / Children ──
        browse?.let { b ->
            DialogCard(
                onDismissRequest = { browse = null },
                title = { Text(b.title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
                text = {
                    Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                        Text("${b.slots.size} 个元素（点击跳到树里）", fontSize = 11.sp, color = AppTheme.colors.textDisabled)
                        Spacer(Modifier.height(Sp.xs))
                        for (s in b.slots) {
                            val v = controller.elementOf(s)
                            Text(
                                "[$s] ${v?.let { AppController.typeName(it.type) } ?: "?"} · " +
                                    controller.titleOf(s).ifBlank { "（无标题）" },
                                fontSize = 12.sp,
                                color = AppTheme.colors.textPrimary,
                                modifier = Modifier.fillMaxWidth().clickable {
                                    browse = null
                                    revealSlot(s)
                                }.padding(vertical = 2.dp)
                            )
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = { browse = null }) { Text("关闭", color = AppTheme.colors.primary) }
                }
            )
        }
    }

    AppDialogWindow(
        visible = info != null,
        title = info?.title ?: "说明",
        width = 680, height = 380,
        themeMode = { controller.settings.theme },
        uiFont = { controller.settings.uiFont },
        fontScale = { controller.settings.uiFontScale },
        onCloseRequest = { info = null }
    ) {
        // ── 只读说明（Set hook / Transfer / 未实现项）──
        info?.let { i ->
            DialogCard(
                onDismissRequest = { info = null },
                title = { Text(i.title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
                text = {
                    Text(
                        i.body,
                        fontSize = 12.sp,
                        color = AppTheme.colors.textPrimary
                    )
                },
                confirmButton = {
                    TextButton(onClick = { info = null }) { Text("知道了", color = AppTheme.colors.primary) }
                }
            )
        }
    }

    // ── Find（复用 ui/browser/FindDialog.kt，只读引用）──
    if (findVisible) {
        DialogWindow(
            onCloseRequest = { findVisible = false },
            state = rememberDialogState(size = DpSize(1000.dp, 700.dp)),
            title = if (findScopeBranch) "Search branch · Find" else "Find"
        ) {
            AppTheme(
                mode = controller.settings.theme,
                uiFont = controller.settings.uiFont,
                fontScale = controller.settings.uiFontScale
            ) {
                Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                    FindDialog(
                        controller = controller,
                        onDismiss = { findVisible = false },
                        initialScope = if (findScopeBranch)
                            com.supermemo.engine.Search.Scope.SUBTREE
                        else com.supermemo.engine.Search.Scope.ALL
                    )
                }
            }
        }
    }

    // ── View → Map（概念图；已有 ui/concept/ConceptMap.kt）──
    if (mapVisible) {
        DialogWindow(
            onCloseRequest = { mapVisible = false },
            state = rememberDialogState(size = DpSize(980.dp, 720.dp)),
            title = "Concept map"
        ) {
            AppTheme(
                mode = controller.settings.theme,
                uiFont = controller.settings.uiFont,
                fontScale = controller.settings.uiFontScale
            ) {
                Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                    ConceptMapPanel(controller = controller, modifier = Modifier.fillMaxSize())
                }
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════
//  树的扁平化 / 行
// ═══════════════════════════════════════════════════════════════

private fun flattenTree(controller: AppController, root: Int): List<TreeRow> {
    if (root <= 0 || controller.reader == null) return emptyList()
    val out = ArrayList<TreeRow>(64)
    val seen = HashSet<Int>()

    fun visit(slot: Int, depth: Int) {
        if (depth > 24 || !seen.add(slot)) return
        val el = controller.elementOf(slot) ?: return
        val isOpen = controller.isExpanded(slot)
        // 只读当前这一层的子节点（懒加载：不展开就不会递归下去）
        val kids = controller.childrenOf(slot)
        // 退役（Dismiss/Delete）的元素：默认不在树里显示。
        // 之前 Dismiss 之后行还留在树里、又没有任何视觉标记，
        // 用户会以为「删不掉」（实测踩过）。
        val show = !el.isRetired || controller.showRetired
        if (show) {
            out += TreeRow(
                slot = slot,
                depth = depth,
                title = el.title.ifBlank { "（无标题）" },
                type = el.type,
                childCount = kids.size,
                expanded = isOpen,
                due = controller.isDue(slot),
                retired = el.isRetired
            )
        }
        // 即使本节点被隐藏，也要往下走：退役节点下面可能还有活元素
        if (isOpen || el.isRetired) {
            for (k in kids) visit(k, if (show) depth + 1 else depth)
        }
    }
    visit(root, 0)
    return out
}

@OptIn(ExperimentalComposeUiApi::class)
@Composable
private fun TreeItemRow(
    row: TreeRow,
    selected: Boolean,
    multiSelected: Boolean,
    retired: Boolean = false,
    fontSize: Int,
    onSelect: (ctrl: Boolean, shift: Boolean) -> Unit,
    onToggle: () -> Unit,
    onContextMenu: (slot: Int, windowX: Int, windowY: Int) -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val bg = when {
        selected -> AppTheme.colors.selected
        // 多选项用浅一档的同色，和「焦点项」区分开
        multiSelected -> AppTheme.colors.selected.copy(alpha = 0.45f)
        hovered -> AppTheme.colors.hover
        else -> Color.Transparent
    }
    var coords by remember { mutableStateOf<LayoutCoordinates?>(null) }
    // Ctrl / Shift 状态：Compose Desktop 从 WindowInfo 读
    val windowInfo = LocalWindowInfo.current

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height((fontSize * 1.55f + 8f).dp)
            .padding(horizontal = 2.dp, vertical = 1.dp)
            .background(bg, RoundedCornerShape(4.dp))
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .onGloballyPositioned { coords = it }
            .pointerInput(row.slot) {
                awaitPointerEventScope {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        if (event.type != PointerEventType.Press) continue
                        if (event.button != PointerButton.Secondary) continue
                        val p = event.changes.firstOrNull()?.position ?: continue
                        val win = coords?.localToWindow(p) ?: Offset(p.x, p.y)
                        event.changes.forEach { it.consume() }
                        onContextMenu(row.slot, win.x.toInt(), win.y.toInt())
                    }
                }
            }
            .clickable {
                val mods = windowInfo.keyboardModifiers
                onSelect(mods.isCtrlPressed, mods.isShiftPressed)
            }
            .padding(start = (row.depth * 13).dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        // 展开/折叠箭头
        Box(
            modifier = Modifier.size(16.dp).clickable(enabled = row.childCount > 0) { onToggle() },
            contentAlignment = Alignment.Center
        ) {
            if (row.childCount > 0) {
                Icon(
                    if (row.expanded) Icons.Default.KeyboardArrowDown else Icons.Default.KeyboardArrowRight,
                    contentDescription = if (row.expanded) "折叠" else "展开",
                    tint = AppTheme.colors.textSecondary,
                    modifier = Modifier.size(15.dp)
                )
            }
        }

        Icon(
            imageVector = typeIcon(row.type),
            contentDescription = AppController.typeName(row.type),
            tint = typeColor(row.type),
            modifier = Modifier.size(13.dp)
        )
        Spacer(Modifier.width(5.dp))

        Text(
            row.title,
            fontSize = fontSize.sp,
            color = when {
                retired -> AppTheme.colors.textDisabled
                selected || multiSelected -> AppTheme.colors.primaryVariant
                else -> AppTheme.colors.textPrimary
            },
            fontWeight = if (selected || multiSelected) FontWeight.SemiBold else FontWeight.Normal,
            textDecoration = if (retired) androidx.compose.ui.text.style.TextDecoration.LineThrough else null,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        if (row.childCount > 0) {
            Text(
                row.childCount.toString(),
                fontSize = 9.5.sp,
                color = AppTheme.colors.textDisabled,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
        }
        if (row.due) {
            Box(Modifier.size(6.dp).background(AppTheme.colors.warning, RoundedCornerShape(3.dp)))
            Spacer(Modifier.width(6.dp))
        }
    }
}

private fun typeIcon(type: Int): ImageVector = when (type) {
    ElementType.TOPIC -> Icons.Outlined.MenuBook
    ElementType.ITEM -> Icons.Outlined.HelpOutline
    ElementType.TASK -> Icons.Outlined.Assignment
    ElementType.CONCEPT -> Icons.Outlined.Lightbulb
    else -> Icons.Outlined.HelpOutline
}

@Composable
private fun typeColor(type: Int): Color = when (type) {
    ElementType.TOPIC -> AppTheme.colors.topic
    ElementType.ITEM -> AppTheme.colors.item
    ElementType.TASK -> AppTheme.colors.task
    ElementType.CONCEPT -> AppTheme.colors.concept
    else -> AppTheme.colors.textSecondary
}

package com.supermemo.ui

import com.supermemo.core.Grade
import com.supermemo.core.ThemeMode
import java.awt.event.InputEvent
import java.awt.event.KeyEvent
import javax.swing.JCheckBoxMenuItem
import javax.swing.JFrame
import javax.swing.JMenu
import javax.swing.JMenuBar
import javax.swing.JMenuItem
import javax.swing.JSeparator
import javax.swing.KeyStroke

/**
 * JFrame 外壳的菜单栏。
 *
 * 为什么需要它：Compose 版的菜单是用 `Window { MenuBar { … } }` 装的 ——
 * 那个 `MenuBar` 由 Compose 的 Window 组合式函数给原生窗口挂 Swing 菜单。
 * 我们的外壳是**裸 JFrame**（不走 `Window`），所以根本没有菜单栏，
 * 用户在界面上找不到「文件 → 导入 EPUB…」这类入口。
 *
 * 这里用 Swing 复刻同一套菜单项，动作全部转给 [AppController]，
 * 保证两条外壳（Compose Window / JFrame）功能一致。
 */
object AwtMenuBar {

    fun build(controller: AppController, frame: JFrame): JMenuBar {
        val bar = JMenuBar()
        bar.add(fileMenu(controller, frame))
        bar.add(learnMenu(controller))
        bar.add(readMenu(controller))
        bar.add(viewMenu(controller))
        bar.add(toolMenu(controller))
        bar.add(helpMenu(controller))
        return bar
    }

    // ── 小工具 ──────────────────────────────────────────────
    private fun item(
        menu: JMenu, label: String, enabled: Boolean = true,
        key: Int = 0, mods: Int = 0, action: () -> Unit
    ): JMenuItem {
        val mi = JMenuItem(label)
        mi.isEnabled = enabled
        if (key != 0) mi.accelerator = KeyStroke.getKeyStroke(key, mods)
        mi.addActionListener { runCatching { action() } }
        menu.add(mi)
        return mi
    }

    private fun check(
        menu: JMenu, label: String, checked: Boolean, action: () -> Unit
    ): JCheckBoxMenuItem {
        val mi = JCheckBoxMenuItem(label, checked)
        mi.addActionListener { runCatching { action() } }
        menu.add(mi)
        return mi
    }

    private fun sep(menu: JMenu) { menu.add(JSeparator()) }

    private val CTRL = InputEvent.CTRL_DOWN_MASK
    private val CTRL_SHIFT = InputEvent.CTRL_DOWN_MASK or InputEvent.SHIFT_DOWN_MASK

    // ── 文件 ────────────────────────────────────────────────
    private fun fileMenu(c: AppController, frame: JFrame): JMenu {
        val m = JMenu("文件")
        item(m, "打开集合…", key = KeyEvent.VK_O, mods = CTRL) {
            FileDialogs.chooseCollection(frame, c.collectionPath?.let { java.io.File(it).parent })
                ?.let { c.openCollection(it) }
        }
        item(m, "关闭集合", c.hasCollection, KeyEvent.VK_W, mods = CTRL) { c.closeCollection() }
        item(m, "刷新集合", key = KeyEvent.VK_F5) { c.refreshCollection() }
        sep(m)
        item(m, "从网页导入…", c.writer != null, KeyEvent.VK_I, mods = CTRL_SHIFT) {
            c.webImportVisible = true
        }
        item(m, "导入文件…", c.writer != null) { c.importVisible = true }
        // ★ EPUB 入口：Compose 版菜单里有，JFrame 外壳缺了它用户就导不进 EPUB
        item(m, "导入文档…（EPUB/PDF/图片）", c.writer != null, key = KeyEvent.VK_E, mods = CTRL_SHIFT) { c.pickAndImportAny() }
        item(m, "导出…", c.hasCollection) { c.exportVisible = true }
        item(m, "备份与恢复…", c.hasCollection) { c.backupVisible = true }
        sep(m)
        item(m, "选项…", c.hasCollection) { c.optionsVisible = true }
        item(m, "注册表管理器…", c.registryAdmin != null) { c.registryVisible = true }
        sep(m)
        item(m, "设置…", key = KeyEvent.VK_COMMA, mods = CTRL) { c.settingsVisible = true }
        sep(m)
        item(m, "退出", key = KeyEvent.VK_Q, mods = CTRL) { frame.dispose(); System.exit(0) }
        return m
    }

    // ── 学习 ────────────────────────────────────────────────
    private fun learnMenu(c: AppController): JMenu {
        val m = JMenu("学习")
        item(m, "Next repetition", key = KeyEvent.VK_N) { c.nextRepetition() }
        sep(m)
        item(m, "Bad（1）", key = KeyEvent.VK_1) { c.grade(Grade.BAD) }
        item(m, "Fail（2）", key = KeyEvent.VK_2) { c.grade(Grade.FAIL) }
        item(m, "Pass（3）", key = KeyEvent.VK_3) { c.grade(Grade.PASS) }
        item(m, "Good（4）", key = KeyEvent.VK_4) { c.grade(Grade.GOOD) }
        item(m, "Bright（5）", key = KeyEvent.VK_5) { c.grade(Grade.BRIGHT) }
        sep(m)
        item(m, "Done", key = KeyEvent.VK_DELETE) { c.done() }
        item(m, "Remember…") { c.askRemember() }
        item(m, "Reschedule…") { c.askReschedule() }
        item(m, "Queue") { c.queueElement() }
        sep(m)
        item(m, "Extract（选中文字）", key = KeyEvent.VK_E, mods = CTRL) { c.extractSelection() }
        item(m, "Cloze（选中文字）", key = KeyEvent.VK_C, mods = CTRL_SHIFT) { c.clozeSelection() }
        item(m, "高亮选中文字") { c.highlightSelection() }
        item(m, "清除高亮") { c.clearHighlights() }
        return m
    }

    // ── 阅读 ────────────────────────────────────────────────
    private fun readMenu(c: AppController): JMenu {
        val m = JMenu("阅读")
        item(m, "跳到下一个到期元素") { c.selectNextDue() }
        item(m, "跳到队列第一个元素") { c.selectFromQueue() }
        sep(m)
        item(m, "上一章", c.hasCollection) { c.prevChapter() }
        item(m, "下一章", c.hasCollection) { c.nextChapter() }
        sep(m)
        item(m, "展开知识树") { c.expandAll() }
        item(m, "折叠知识树") { c.collapseAll() }
        item(m, "回到根节点") { c.selectSlot(c.rootSlot) }
        return m
    }

    // ── 视图 ────────────────────────────────────────────────
    private fun viewMenu(c: AppController): JMenu {
        val m = JMenu("视图")
        item(m, "命令面板", key = KeyEvent.VK_K, mods = CTRL) { c.paletteVisible = true }
        sep(m)
        item(m, "阅读", c.hasCollection) { c.view = MainView.READER }
        item(m, "浏览器", c.hasCollection) { c.view = MainView.BROWSER }
        item(m, "队列", c.hasCollection) { c.view = MainView.QUEUE }
        item(m, "统计", c.hasCollection) { c.view = MainView.STATS }
        item(m, "计划与任务", c.hasCollection) { c.view = MainView.PLAN }
        sep(m)
        item(m, "展开优先级…", c.priorityManager != null) { c.spreadVisible = true }
        item(m, "自动推迟…", c.statsStore != null) { c.postponeVisible = true }
        item(m, "学习会话…", c.engine != null) {
            val slots = c.dueSlotsForSession()
            if (slots.isEmpty()) {
                c.setStatus("今天没有到期元素", StatusLevel.WARN)
            } else {
                c.startSession(slots)
            }
        }
        sep(m)
        item(m, "阅读器：Chromium 高保真", c.hasCollection) {
            c.applyReaderBackend(ReaderBackendChoice.CHROMIUM)
        }
        item(m, "阅读器：Compose 渲染", c.hasCollection) {
            c.applyReaderBackend(ReaderBackendChoice.COMPOSE)
        }
        sep(m)
        // ── 页面缩放（阅读区，不是界面字号）──
        item(m, "放大界面（整体）", key = KeyEvent.VK_EQUALS, mods = CTRL) { c.zoomIn() }
        item(m, "缩小界面（整体）", key = KeyEvent.VK_MINUS, mods = CTRL) { c.zoomOut() }
        item(m, "重置缩放（100%）", key = KeyEvent.VK_0, mods = CTRL) { c.resetAppZoom() }
        sep(m)
        item(m, "显示 FSRS 面板（右栏）") {
            c.rightTab = if (c.rightTab == RightTab.FSRS) RightTab.PROPERTIES else RightTab.FSRS
        }
        sep(m)
        check(m, "显示已退役元素", c.showRetired) { c.showRetired = !c.showRetired }
        sep(m)
        item(m, "主题：跟随系统") { c.setTheme(ThemeMode.SYSTEM) }
        item(m, "主题：浅色") { c.setTheme(ThemeMode.LIGHT) }
        item(m, "主题：深色") { c.setTheme(ThemeMode.DARK) }
        return m
    }

    // ── 工具 ────────────────────────────────────────────────
    private fun toolMenu(c: AppController): JMenu {
        val m = JMenu("工具")
        item(m, "返回上一个元素", c.hasCollection) { c.goBack() }
        item(m, "前进", c.hasCollection) { c.goForward() }
        sep(m)
        item(m, "仁慈重排…", c.writer != null) { c.mercyVisible = true }
        item(m, "学习模拟…", c.hasCollection) { c.learnSimVisible = true }
        item(m, "任务列表编辑…", c.hasCollection) { c.tasklistVisible = true }
        item(m, "计划参数…", c.planner != null) { c.planParamVisible = true }
        sep(m)
        item(m, "样式表编辑…", c.hasCollection) { c.stylesheetVisible = true }
        item(m, "命中区编辑…", c.currentSlot > 0) { c.hitEditorVisible = true }
        item(m, "拼写检查…", c.currentSlot > 0) {
            c.spellTargetText = c.bodyHtml
            c.spellVisible = true
        }
        sep(m)
        item(m, "知识库分析…", c.hasCollection) { c.analysisVisible = true }
        item(m, "脚本编辑器…", c.hasCollection) { c.scriptVisible = true }
        item(m, "文件浏览器…") { c.fileBrowserVisible = true }
        item(m, "邮件导入（.eml）…", c.writer != null) { c.mailImportVisible = true }
        sep(m)
        item(m, "布局管理…", c.hasCollection) { c.layoutVisible = true }
        item(m, "本地化…", c.hasCollection) { c.localizationVisible = true }
        sep(m)
        item(m, "FSRS 记忆算法…", c.hasCollection) { c.fsrsPanelVisible = true }
        return m
    }

    // ── 帮助 ────────────────────────────────────────────────
    private fun helpMenu(c: AppController): JMenu {
        val m = JMenu("帮助")
        item(m, "关于 SuperMemo") { c.aboutVisible = true }
        item(m, "快捷键说明") { c.settingsVisible = true }
        return m
    }
}

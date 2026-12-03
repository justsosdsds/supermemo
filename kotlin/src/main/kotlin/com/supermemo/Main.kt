package com.supermemo

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyShortcut
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.MenuBar
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.Grade
import com.supermemo.core.ThemeMode
import com.supermemo.ui.AppController
import com.supermemo.ui.FileDialogs
import com.supermemo.ui.MainScreen
import java.awt.Dimension

/**
 * 入口。窗口 + 原生菜单栏 + MainScreen。
 *
 * 原生菜单直接把原版的主菜单搬到桌面标题栏下，
 * 和 Ctrl+K 命令面板共用同一批 AppController 方法。
 */
fun main() = application {
    val controller = remember { AppController() }

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin 迁移版（Compose Desktop）",
        state = rememberWindowState(
            position = WindowPosition(30.dp, 20.dp),
            size = DpSize(1480.dp, 920.dp)
        )
    ) {
        LaunchedEffect(Unit) {
            window.minimumSize = Dimension(1120, 700)
        }

        MenuBar {
            Menu("文件") {
                Item("打开集合…", shortcut = KeyShortcut(Key.O, ctrl = true)) {
                    FileDialogs.chooseCollection(
                        window,
                        controller.collectionPath?.let { java.io.File(it).parent }
                    )?.let { controller.openCollection(it) }
                }
                Item(
                    "关闭集合",
                    enabled = controller.hasCollection,
                    shortcut = KeyShortcut(Key.W, ctrl = true)
                ) { controller.closeCollection() }
                Item("刷新集合", shortcut = KeyShortcut(Key.F5)) { controller.refreshCollection() }
                Separator()
                Item("设置…", shortcut = KeyShortcut(Key.Comma, ctrl = true)) {
                    controller.settingsVisible = true
                }
                Separator()
                Item("退出", shortcut = KeyShortcut(Key.Q, ctrl = true)) { exitApplication() }
            }

            Menu("学习") {
                Item("Next repetition", shortcut = KeyShortcut(Key.N)) { controller.nextRepetition() }
                Separator()
                Item("Bad（1）", shortcut = KeyShortcut(Key.One)) { controller.grade(Grade.BAD) }
                Item("Fail（2）", shortcut = KeyShortcut(Key.Two)) { controller.grade(Grade.FAIL) }
                Item("Pass（3）", shortcut = KeyShortcut(Key.Three)) { controller.grade(Grade.PASS) }
                Item("Good（4）", shortcut = KeyShortcut(Key.Four)) { controller.grade(Grade.GOOD) }
                Item("Bright（5）", shortcut = KeyShortcut(Key.Five)) { controller.grade(Grade.BRIGHT) }
                Separator()
                Item("Done", shortcut = KeyShortcut(Key.Delete)) { controller.done() }
                Item("Remember…") { controller.askRemember() }
                Item("Reschedule…") { controller.askReschedule() }
                Item("Queue") { controller.queueElement() }
                Separator()
                Item("Extract（选中文字）", shortcut = KeyShortcut(Key.E, ctrl = true)) {
                    controller.extractSelection()
                }
                Item("Cloze（选中文字）", shortcut = KeyShortcut(Key.C, ctrl = true, shift = true)) {
                    controller.clozeSelection()
                }
                Item("高亮选中文字") { controller.highlightSelection() }
                Item("清除高亮") { controller.clearHighlights() }
            }

            Menu("阅读") {
                Item("跳到下一个到期元素") { controller.selectNextDue() }
                Item("跳到队列第一个元素") { controller.selectFromQueue() }
                Separator()
                Item("展开知识树") { controller.expandAll() }
                Item("折叠知识树") { controller.collapseAll() }
                Item("回到根节点") { controller.selectSlot(controller.rootSlot) }
            }

            Menu("视图") {
                Item("命令面板", shortcut = KeyShortcut(Key.K, ctrl = true)) {
                    controller.paletteVisible = true
                }
                Separator()
                Item("主题：跟随系统") { controller.setTheme(ThemeMode.SYSTEM) }
                Item("主题：浅色") { controller.setTheme(ThemeMode.LIGHT) }
                Item("主题：深色") { controller.setTheme(ThemeMode.DARK) }
            }

            Menu("帮助") {
                Item("关于 SuperMemo") { controller.aboutVisible = true }
                Item("快捷键说明") { controller.settingsVisible = true }
            }
        }

        MainScreen(controller = controller, window = window)
    }
}

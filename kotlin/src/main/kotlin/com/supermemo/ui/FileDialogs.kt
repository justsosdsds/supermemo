package com.supermemo.ui

import java.awt.Component
import java.io.File
import javax.swing.JFileChooser
import javax.swing.filechooser.FileSystemView

// ═══════════════════════════════════════════════════════════════
//  原生目录选择（Swing JFileChooser）
//
//  Compose Desktop 里没有内置的目录选择器，用 Swing 的 JFileChooser 最稳。
//  只在点击时调用，不参与组合，失败一律返回 null（不弹假路径）。
// ═══════════════════════════════════════════════════════════════

object FileDialogs {

    /** 让用户选一个 SuperMemo 集合根目录；取消/异常返回 null */
    fun chooseCollection(parent: Component?, startDir: String? = null): String? = runCatching {
        val chooser = JFileChooser().apply {
            dialogTitle = "选择 SuperMemo 集合目录（需包含 info/ElementInfo.dat）"
            fileSelectionMode = JFileChooser.DIRECTORIES_ONLY
            isAcceptAllFileFilterUsed = false
            val start = startDir?.let { File(it) }
            if (start != null && start.isDirectory) {
                currentDirectory = start
            } else {
                currentDirectory = defaultRoot()
            }
        }
        val ret = chooser.showOpenDialog(parent)
        if (ret == JFileChooser.APPROVE_OPTION) chooser.selectedFile?.absolutePath else null
    }.getOrNull()

    /** 有 C:\supermemo\systems 就直接定位过去，方便测试 */
    private fun defaultRoot(): File {
        val candidates = listOf(
            File("C:\\supermemo\\systems"),
            FileSystemView.getFileSystemView().homeDirectory
        )
        return candidates.firstOrNull { it.isDirectory } ?: File(".")
    }
}

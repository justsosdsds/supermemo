package com.supermemo.ui

import com.sun.jna.Library
import com.sun.jna.Native
import com.sun.jna.Pointer
import com.sun.jna.Structure
import com.sun.jna.WString
import java.awt.Frame
import java.awt.FileDialog
import java.io.File
import javax.swing.JFileChooser

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  NativeFile —— 用 **Windows 系统自带**的文件/目录对话框
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么：
 *   `javax.swing.JFileChooser` 是 Java 自己画的对话框 —— 风格和系统不一致，
 *   中文路径排序、快捷访问栏、最近位置、高分屏表现都和资源管理器不一样。
 *   用户明确要求「用系统自带的」。
 *
 * 做法：
 *   · 打开 / 保存文件 → `java.awt.FileDialog`（Windows 上就是系统的 OpenFile 对话框）
 *   · 选择目录       → JNA 调 `shell32.SHBrowseForFolderW`（系统「浏览文件夹」框）
 *                     JNA 不可用时退回 JFileChooser，保证功能不丢
 *
 * 注意（FileDialog 在 Windows 上的两个行为）：
 *   · 扩展名过滤靠 `setFile("*.ext")` —— Windows 会把它填到文件名框里当过滤器
 *   · 多选要 `setMultipleMode(true)`，结果在 `getFiles()`
 */
object NativeFile {

    private val isWindows: Boolean =
        System.getProperty("os.name").orEmpty().lowercase().contains("win")

    /** 当前活动的父窗口（没有就 null，系统会用桌面做父窗口） */
    private fun ownerFrame(): Frame? =
        runCatching {
            java.awt.KeyboardFocusManager.getCurrentKeyboardFocusManager()
                .activeWindow as? Frame
        }.getOrNull()

    // ── 打开文件 ──────────────────────────────────────────────

    fun openFiles(
        title: String,
        extensions: List<String> = emptyList(),
        startDir: String? = null,
        multi: Boolean = false
    ): List<File> {
        // 先试**新版** Explorer 风格对话框（IFileOpenDialog）；
        // 返回 null = COM 不可用或出错 → 退回经典 FileDialog，功能不丢
        ModernFileDialog.openFiles(title, extensions, multi)?.let { return it }

        return runCatching {
            val dlg = FileDialog(ownerFrame(), title, FileDialog.LOAD)
            if (!startDir.isNullOrBlank()) {
                runCatching { dlg.directory = startDir }
            }
            // Windows：把 *.ext 放进文件名框，等价于「只显示这类文件」
            if (extensions.isNotEmpty()) dlg.file = "*." + extensions.first()
            dlg.isMultipleMode = multi
            dlg.isVisible = true
            val f = dlg.file
            if (f == null) {
                // 用户取消
                emptyList()
            } else if (multi) {
                (dlg.files ?: emptyArray()).map { File(dlg.directory, it.name) }
            } else {
                listOf(File(dlg.directory, f))
            }
        }.getOrDefault(emptyList())
    }

    fun openFile(
        title: String,
        extensions: List<String> = emptyList(),
        startDir: String? = null
    ): File? = openFiles(title, extensions, startDir, multi = false).firstOrNull()

    // ── 保存文件 ──────────────────────────────────────────────

    fun saveFile(
        title: String,
        defaultName: String,
        extensions: List<String> = emptyList()
    ): File? {
        // 新版优先，失败退回经典
        ModernFileDialog.saveFile(title, defaultName, extensions)?.let { return it }
        return runCatching {
            val dlg = FileDialog(ownerFrame(), title, FileDialog.SAVE)
            if (defaultName.isNotBlank()) dlg.file = defaultName
            dlg.isVisible = true
            val f = dlg.file ?: return@runCatching null
            var out = File(dlg.directory, f)
            // 用户没写扩展名时补上第一个（避免存成无后缀文件）
            if (extensions.isNotEmpty()) {
                val ext = extensions.first()
                if (!out.name.contains('.')) out = File(out.absolutePath + "." + ext)
            }
            out
        }.getOrNull()
    }

    // ── 选择目录（系统 SHBrowseForFolder） ──────────────────────

    private interface Shell32 : Library {
        fun SHBrowseForFolderW(lpbi: BrowseInfoW): Pointer?
        fun SHGetPathFromIDListW(pidl: Pointer, pszPath: CharArray): Boolean
    }

    private val shell32: Shell32? by lazy {
        if (!isWindows) null
        else runCatching { Native.load("shell32", Shell32::class.java) }.getOrNull()
    }

    /** Win32 BROWSEINFOW；字段顺序必须和 C 头文件一致 */
    @Structure.FieldOrder(
        "hwndOwner", "pidlRoot", "pszDisplayName",
        "lpszTitle", "ulFlags", "lpfn", "lParam", "iImage"
    )
    class BrowseInfoW : Structure() {
        @JvmField var hwndOwner: Pointer? = null
        @JvmField var pidlRoot: Pointer? = null
        @JvmField var pszDisplayName: Pointer? = null
        @JvmField var lpszTitle: Pointer? = null
        @JvmField var ulFlags: Int = 0
        @JvmField var lpfn: Pointer? = null
        @JvmField var lParam: Pointer? = null
        @JvmField var iImage: Int = 0
    }

    private const val BIF_RETURNONLYFSDIRS = 0x0001
    private const val BIF_NEWDIALOGSTYLE = 0x0040      // 可调整大小 + 新建文件夹
    private const val BIF_EDITBOX = 0x0010
    private const val MAX_PATH = 260

    /**
     * 选目录。系统 SHBrowseForFolder 不可用时退回 JFileChooser，
     * 保证在非 Windows / JNA 加载失败时功能不会丢。
     */
    fun chooseDirectory(title: String, startDir: String? = null): File? {
        val s = shell32
        if (s == null) return fallbackChooseDirectory(title, startDir)
        // 用 JNA 调系统「浏览文件夹」框
        val viaShell = runCatching {
            val bi = BrowseInfoW()
            bi.ulFlags = BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE or BIF_EDITBOX
            // 标题和显示缓冲区必须是本进程持有的内存，否则会被 GC 掉导致乱码/崩溃
            val titleMem = NativeWide.toWideChar(title)
            val nameBuf = com.sun.jna.Memory((MAX_PATH * 2).toLong())
            bi.pszDisplayName = nameBuf
            bi.lpszTitle = titleMem
            bi.hwndOwner = null
            bi.write()
            val pidl = s.SHBrowseForFolderW(bi) ?: return@runCatching null   // 取消
            val pathBuf = CharArray(MAX_PATH)
            if (!s.SHGetPathFromIDListW(pidl, pathBuf)) return@runCatching null
            val p = String(pathBuf).trimEnd('\u0000')
            if (p.isBlank()) null else File(p)
        }.getOrNull()
        return viaShell ?: fallbackChooseDirectory(title, startDir)
    }

    /** 兜底：Swing 目录选择器（非 Windows 或 JNA 失败时用） */
    fun fallbackChooseDirectory(title: String, startDir: String? = null): File? = runCatching {
        val chooser = JFileChooser().apply {
            dialogTitle = title
            fileSelectionMode = JFileChooser.DIRECTORIES_ONLY
            isAcceptAllFileFilterUsed = false
            val st = startDir?.let { File(it) }
            if (st != null && st.isDirectory) currentDirectory = st
        }
        if (chooser.showOpenDialog(null) == JFileChooser.APPROVE_OPTION) {
            chooser.selectedFile
        } else null
    }.getOrNull()
}

/** 宽字符转换的小工具（JNA 的 WString 在结构体里不能直接用，要自己管内存） */
private object NativeWide {
    fun toWideChar(s: String): Pointer {
        val bytes = (s.length + 1) * 2
        val mem = com.sun.jna.Memory(bytes.toLong())
        var off = 0L
        for (ch in s) {
            mem.setShort(off, ch.code.toShort())
            off += 2
        }
        mem.setShort(off, 0)
        return mem
    }
}

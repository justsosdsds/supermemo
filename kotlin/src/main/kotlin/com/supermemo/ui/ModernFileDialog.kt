package com.supermemo.ui

import com.sun.jna.Function
import com.sun.jna.Memory
import com.sun.jna.Native
import com.sun.jna.Pointer
import com.sun.jna.Structure
import com.sun.jna.platform.win32.Guid
import com.sun.jna.platform.win32.Ole32
import com.sun.jna.ptr.IntByReference
import com.sun.jna.ptr.PointerByReference
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ModernFileDialog —— 新版 Windows「打开/保存」对话框（Explorer 风格）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么不用 `java.awt.FileDialog`：
 *   它走的是老的 `GetOpenFileName` Win32 API，弹出来是**经典样式**
 *   （没有面包屑、没有搜索框、没有「组织/新建文件夹」、不跟深色主题）。
 *   用户截图里的新版是 **Common Item Dialog**：`IFileOpenDialog` COM 接口。
 *
 * 做法：
 *   JNA 拿 COM 接口指针，按 **vtable 下标**直接调方法。
 *   只调需要的几个（SetOptions / SetFileTypes / SetTitle / Show / GetResult），
 *   不把 IFileDialog 那 26 个方法全声明一遍 —— 声明越多，越容易顺序写错，
 *   写错一次就是 JVM 硬崩。
 *
 *   vtable 下标（0 基，来自 Windows SDK 头文件）：
 *     IUnknown        0 QueryInterface  1 AddRef  2 Release
 *     IModalWindow    3 Show
 *     IFileDialog     4 SetFileTypes    9 SetOptions  17 SetTitle
 *                     15 SetFileName    20 GetResult
 *     IFileOpenDialog 27 GetResults
 *     IShellItem      5 GetDisplayName
 *     IShellItemArray 7 GetCount        8 GetItemAt
 *
 * 安全策略：
 *   任何一步返回非 S_OK 或抛异常 → 返回 null，调用方退回 `NativeFile`
 *   （经典 FileDialog 或 JFileChooser）。**功能不会因为样式升级而丢**。
 */
object ModernFileDialog {

    private const val CLSCTX_INPROC_SERVER = 1
    private const val S_OK = 0
    private const val S_FALSE = 1
    private const val ERROR_CANCELLED = 0x800704C7.toInt()

    // FOS_*（IFileDialog::SetOptions）
    private const val FOS_OVERWRITEPROMPT = 0x00000002
    private const val FOS_STRICTFILETYPES = 0x00000004
    private const val FOS_NOCHANGEDIR = 0x00000008
    private const val FOS_PICKFOLDERS = 0x00000020
    private const val FOS_FORCEFILESYSTEM = 0x00000040
    private const val FOS_ALLOWMULTISELECT = 0x00000200
    private const val FOS_PATHMUSTEXIST = 0x00000800
    private const val FOS_FILEMUSTEXIST = 0x00001000
    private const val FOS_DONTADDTORECENT = 0x02000000

    // SIGDN（IShellItem::GetDisplayName）
    private const val SIGDN_FILESYSPATH = 0x80058000.toInt()

    private val CLSID_FileOpenDialog =
        Guid.GUID("{DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7}")
    private val CLSID_FileSaveDialog =
        Guid.GUID("{C0B4E2F3-BA21-4773-8DBA-593EC946EB8B}")
    private val IID_IFileOpenDialog =
        Guid.GUID("{D57C7288-D4AD-4768-BE02-9D969532D960}")
    private val IID_IFileSaveDialog =
        Guid.GUID("{84BCCD23-5FDE-4CDB-AEA4-AF64B83D78AB}")

    private val isWindows: Boolean =
        System.getProperty("os.name").orEmpty().lowercase().contains("win")

    /** COMDLG_FILTERSPEC { LPCWSTR pszName; LPCWSTR pszSpec; } */
    @Structure.FieldOrder("pszName", "pszSpec")
    class FilterSpec : Structure() {
        @JvmField var pszName: Pointer? = null
        @JvmField var pszSpec: Pointer? = null
    }

    // ── vtable 直调 ────────────────────────────────────────────

    /** 取 COM 对象 vtable 里第 index 个方法 */
    private fun method(ptr: Pointer, index: Int): Function =
        Function.getFunction(
            ptr.getPointer(0L).getPointer(index.toLong() * Native.POINTER_SIZE),
            Function.ALT_CONVENTION
        )

    private fun release(ptr: Pointer?) {
        if (ptr == null) return
        runCatching { method(ptr, 2).invokeInt(arrayOf<Any>(ptr)) }
    }

    private fun wide(s: String): Pointer {
        val mem = Memory(((s.length + 1) * 2).toLong())
        var off = 0L
        for (ch in s) {
            mem.setShort(off, ch.code.toShort())
            off += 2
        }
        mem.setShort(off, 0)
        return mem
    }

    // ── 公共 API ───────────────────────────────────────────────

    /**
     * 新版「打开」对话框。
     *
     * @return 选中的文件；用户取消返回**空列表**；COM 不可用返回 **null**（让调用方降级）
     */
    fun openFiles(
        title: String,
        extensions: List<String> = emptyList(),
        multi: Boolean = false,
        defaultName: String? = null
    ): List<File>? {
        if (!isWindows) return null
        return runCatching { showImpl(title, extensions, multi, defaultName, save = false) }
            .getOrElse {
                println("[MODERN-DLG] 失败，降级: " + it.message)
                null
            }
    }

    /** 新版「保存」对话框。语义同上。 */
    fun saveFile(
        title: String,
        defaultName: String,
        extensions: List<String> = emptyList()
    ): File? {
        if (!isWindows) return null
        val list = runCatching { showImpl(title, extensions, false, defaultName, save = true) }
            .getOrElse {
                println("[MODERN-DLG] 失败，降级: " + it.message)
                null
            } ?: return null
        return list.firstOrNull()
    }

    // ── 实现 ───────────────────────────────────────────────────

    private fun showImpl(
        title: String,
        extensions: List<String>,
        multi: Boolean,
        defaultName: String?,
        save: Boolean
    ): List<File>? {
        val ole = Ole32.INSTANCE
        // 已经初始化过会返回 S_FALSE，同样是「可用」，不需要配对 CoUninitialize
        val hrInit = ole.CoInitializeEx(null, 2 /* COINIT_APARTMENTTHREADED */)
        if (hrInit.toInt() != S_OK && hrInit.toInt() != S_FALSE) {
            println("[MODERN-DLG] CoInitializeEx 失败 hr=" + hrInit.toInt())
            return null
        }

        val cls = if (save) CLSID_FileSaveDialog else CLSID_FileOpenDialog
        val iid = if (save) IID_IFileSaveDialog else IID_IFileOpenDialog
        val out = PointerByReference()
        val hrCreate = ole.CoCreateInstance(cls, null, CLSCTX_INPROC_SERVER, iid, out)
        if (hrCreate.toInt() != S_OK) {
            println("[MODERN-DLG] CoCreateInstance 失败 hr=" + hrCreate.toInt())
            return null
        }
        val dlg = out.value ?: return null
        // 保持宽字符串与结构体存活，防止被 GC
        val keepAlive = ArrayList<Any>()
        try {
            // 1) 选项
            var opts = FOS_FORCEFILESYSTEM or FOS_PATHMUSTEXIST
            if (save) {
                opts = opts or FOS_OVERWRITEPROMPT
            } else {
                opts = opts or FOS_FILEMUSTEXIST
                if (multi) opts = opts or FOS_ALLOWMULTISELECT
            }
            val hrOpt = method(dlg, 9).invokeInt(arrayOf<Any>(dlg, opts))
            if (hrOpt != S_OK) println("[MODERN-DLG] SetOptions hr=" + hrOpt)

            // 2) 文件类型过滤
            if (extensions.isNotEmpty()) {
                val n = extensions.size
                val arr = FilterSpec().toArray(n) as Array<FilterSpec>
                extensions.forEachIndexed { i, ext ->
                    val namePtr = wide(ext.uppercase() + " 文件 (*." + ext + ")")
                    val specPtr = wide("*." + ext)
                    keepAlive.add(namePtr)
                    keepAlive.add(specPtr)
                    arr[i].pszName = namePtr
                    arr[i].pszSpec = specPtr
                    arr[i].write()
                }
                val hrType = method(dlg, 4)
                    .invokeInt(arrayOf<Any>(dlg, n, arr[0].pointer))
                if (hrType != S_OK) println("[MODERN-DLG] SetFileTypes hr=" + hrType)
            }

            // 3) 标题
            val titlePtr = wide(title)
            keepAlive.add(titlePtr)
            runCatching { method(dlg, 17).invokeInt(arrayOf<Any>(dlg, titlePtr)) }

            // 4) 默认文件名（保存时用）
            if (!defaultName.isNullOrBlank()) {
                val namePtr = wide(defaultName)
                keepAlive.add(namePtr)
                runCatching { method(dlg, 15).invokeInt(arrayOf<Any>(dlg, namePtr)) }
            }

            // 5) 显示
            val hrShow = method(dlg, 3).invokeInt(arrayOf<Any?>(dlg, null))
            if (hrShow == ERROR_CANCELLED) return emptyList()
            if (hrShow != S_OK) {
                println("[MODERN-DLG] Show hr=" + hrShow)
                return null
            }

            // 6) 取结果
            if (multi) return collectMulti(dlg, ole)

            val itemRef = PointerByReference()
            val hrRes = method(dlg, 20).invokeInt(arrayOf<Any>(dlg, itemRef))
            if (hrRes != S_OK) {
                println("[MODERN-DLG] GetResult hr=" + hrRes)
                return null
            }
            val item = itemRef.value ?: return null
            try {
                val path = displayName(item, ole) ?: return null
                return listOf(File(path))
            } finally {
                release(item)
            }
        } finally {
            release(dlg)
        }
    }

    /** IFileOpenDialog::GetResults → IShellItemArray → 逐个取路径 */
    private fun collectMulti(dlg: Pointer, ole: Ole32): List<File> {
        val arrRef = PointerByReference()
        val hr = method(dlg, 27).invokeInt(arrayOf<Any>(dlg, arrRef))
        if (hr != S_OK) {
            println("[MODERN-DLG] GetResults hr=" + hr)
            return emptyList()
        }
        val arr = arrRef.value ?: return emptyList()
        try {
            val cnt = IntByReference()
            val hrCnt = method(arr, 7).invokeInt(arrayOf<Any>(arr, cnt))
            if (hrCnt != S_OK) return emptyList()
            val out = ArrayList<File>(cnt.value)
            for (i in 0 until cnt.value) {
                val itemRef = PointerByReference()
                val hrItem = method(arr, 8).invokeInt(arrayOf<Any>(arr, i, itemRef))
                if (hrItem != S_OK) continue
                val item = itemRef.value ?: continue
                try {
                    displayName(item, ole)?.let { out.add(File(it)) }
                } finally {
                    release(item)
                }
            }
            return out
        } finally {
            release(arr)
        }
    }

    /** IShellItem::GetDisplayName(SIGDN_FILESYSPATH) → 自己转成 String 并 CoTaskMemFree */
    private fun displayName(item: Pointer, ole: Ole32): String? {
        val strRef = PointerByReference()
        val hr = method(item, 5).invokeInt(arrayOf<Any>(item, SIGDN_FILESYSPATH, strRef))
        if (hr != S_OK) {
            println("[MODERN-DLG] GetDisplayName hr=" + hr)
            return null
        }
        val p = strRef.value ?: return null
        return try {
            p.getWideString(0)
        } finally {
            runCatching { ole.CoTaskMemFree(p) }
        }
    }
}

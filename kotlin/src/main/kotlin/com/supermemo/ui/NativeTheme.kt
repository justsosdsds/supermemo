package com.supermemo.ui

import com.sun.jna.Library
import com.sun.jna.Native
import com.sun.jna.Pointer
import com.sun.jna.ptr.IntByReference

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  NativeTheme —— 让**原生窗口装饰**也跟着应用主题变深/变浅
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么需要这个文件：
 *   JFrame 的**标题栏**是操作系统画的，Compose 和 Swing 都管不到。
 *   深色主题下它仍然是白的，和整个界面割裂（用户截图反馈）。
 *
 * 标题栏：Windows 10 2004+ 提供 `DwmSetWindowAttribute` 的
 *   `DWMWA_USE_IMMERSIVE_DARK_MODE`（属性号 20；更老的 Win10 是 19）。
 *   Java 没有内置入口，这里用 JNA 直接调 dwmapi.dll。
 *
 * 菜单栏：Swing 的 JMenuBar 配色来自 Look&Feel，深色主题下也是白的。
 *   这里直接给 JMenuBar / JMenu / JMenuItem 设置背景前景色。
 *
 * 高 DPI / 缩放：本文件不涉及 —— 只改颜色属性，不动尺寸。
 */
object NativeTheme {

    // ── DWM ────────────────────────────────────────────────────
    private interface Dwmapi : Library {
        fun DwmSetWindowAttribute(
            hwnd: Pointer?,
            dwAttribute: Int,
            pvAttribute: IntByReference?,
            cbAttribute: Int
        ): Int
    }

    private interface User32 : Library {
        fun SetWindowPos(
            hWnd: Pointer?,
            hWndInsertAfter: Pointer?,
            X: Int, Y: Int, cx: Int, cy: Int,
            uFlags: Int
        ): Boolean
    }

    private val dwm: Dwmapi? by lazy {
        runCatching { Native.load("dwmapi", Dwmapi::class.java) }.getOrNull()
    }
    private val user32: User32? by lazy {
        runCatching { Native.load("user32", User32::class.java) }.getOrNull()
    }

    private const val DWMWA_USE_IMMERSIVE_DARK_MODE = 20
    private const val DWMWA_USE_IMMERSIVE_DARK_MODE_OLD = 19
    private const val SWP_NOSIZE = 0x0001
    private const val SWP_NOMOVE = 0x0002
    private const val SWP_NOZORDER = 0x0004
    private const val SWP_NOACTIVATE = 0x0010
    private const val SWP_FRAMECHANGED = 0x0020

    /** 最近一次设置过的深色状态（避免重复调 DWM） */
    @Volatile private var lastWindowDark: Boolean? = null

    /**
     * 设置窗口标题栏的深/浅色。
     *
     * @return 是否成功（非 Windows / 老系统 / 取不到 HWND 时返回 false）
     */
    fun applyDarkTitleBar(window: java.awt.Window, dark: Boolean): Boolean {
        val d = dwm ?: return false
        val hwnd = runCatching { Native.getWindowPointer(window) }.getOrNull() ?: return false
        val value = IntByReference(if (dark) 1 else 0)
        val hr = runCatching {
            d.DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, value, 4)
        }.getOrDefault(-1)
        val ok = if (hr != 0) {
            runCatching {
                d.DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE_OLD, value, 4)
            }.getOrDefault(-1) == 0
        } else true

        // 必须让 DWM 重画一次非客户区，否则要等窗口失去/获得焦点才变色
        runCatching {
            user32?.SetWindowPos(
                hwnd, null, 0, 0, 0, 0,
                SWP_NOSIZE or SWP_NOMOVE or SWP_NOZORDER or SWP_NOACTIVATE or SWP_FRAMECHANGED
            )
        }
        lastWindowDark = dark
        println("[THEME] title bar dark=" + dark + " ok=" + ok)
        return ok
    }

    /** 对多个窗口一起应用（主窗口 + 弹层宿主） */
    fun applyDarkTitleBarAll(windows: Iterable<java.awt.Window?>, dark: Boolean) {
        windows.forEach { w -> if (w != null) runCatching { applyDarkTitleBar(w, dark) } }
    }

    // ── Swing 菜单栏 / 弹出菜单配色 ──────────────────────────────

    /** 深色下的配色（与 Compose 主题里的 surface / textPrimary 对齐） */
    private val DARK_BG = java.awt.Color(0x1E, 0x21, 0x27)
    private val DARK_FG = java.awt.Color(0xD8, 0xDC, 0xE2)
    private val DARK_SEL = java.awt.Color(0x2B, 0x4C, 0x7E)

    private val LIGHT_BG = java.awt.Color(0xF4, 0xF5, 0xF7)
    private val LIGHT_FG = java.awt.Color(0x1F, 0x23, 0x28)
    private val LIGHT_SEL = java.awt.Color(0xD6, 0xE4, 0xF7)

    /**
     * 给 JMenuBar 及其所有菜单项上色。
     *
     * 注意：`JPopupMenu` 的配色来自 UIManager，创建后改 UIManager 不生效，
     * 所以这里直接遍历每个 JMenu / JMenuItem 设背景 —— 弹出层会沿用菜单自己的
     * 背景（isOpaque = true 时）。
     */
    fun themeMenuBar(bar: javax.swing.JMenuBar, dark: Boolean) {
        // 弹出层的高亮色只能通过 UIManager 影响（创建后再改属性不生效）
        runCatching {
            javax.swing.UIManager.put("MenuItem.selectionBackground", if (dark) DARK_SEL else LIGHT_SEL)
            javax.swing.UIManager.put("MenuItem.selectionForeground", if (dark) DARK_FG else LIGHT_FG)
            javax.swing.UIManager.put("Menu.selectionBackground", if (dark) DARK_SEL else LIGHT_SEL)
        }
        val bg = if (dark) DARK_BG else LIGHT_BG
        val fg = if (dark) DARK_FG else LIGHT_FG
        val sel = if (dark) DARK_SEL else LIGHT_SEL

        bar.isOpaque = true
        bar.background = bg
        bar.foreground = fg

        for (i in 0 until bar.menuCount) {
            val m = bar.getMenu(i) ?: continue
            themeMenu(m, bg, fg, sel)
        }
        bar.repaint()
        println("[THEME] menu bar dark=" + dark)
    }

    private fun themeMenu(
        menu: javax.swing.JMenu,
        bg: java.awt.Color,
        fg: java.awt.Color,
        sel: java.awt.Color
    ) {
        menu.isOpaque = true
        menu.background = bg
        menu.foreground = fg
        runCatching {
            menu.popupMenu?.let { pu ->
                pu.isOpaque = true
                pu.background = bg
                pu.foreground = fg
            }
        }
        for (i in 0 until menu.itemCount) {
            val mi = menu.getItem(i) ?: continue
            mi.isOpaque = true
            mi.background = bg
            mi.foreground = fg
            if (mi is javax.swing.JMenu) themeMenu(mi, bg, fg, sel)
        }
    }
}

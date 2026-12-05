package com.supermemo.ui.dialogs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.awt.ComposePanel
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ThemeMode
import com.supermemo.ui.theme.AppTheme
import java.awt.BorderLayout
import java.awt.Dimension
import java.awt.KeyboardFocusManager
import java.awt.Window
import javax.swing.JDialog
import javax.swing.SwingUtilities

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  AppDialogWindow —— 应用级对话框宿主（JDialog + ComposePanel）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 为什么需要这个文件 ────────────────────────────────────────────────────
 *
 * 当前架构是 JFrame 外壳 + 多个 ComposePanel（顶栏 / 左树 / 右栏 / 底栏）+ JCEF 中区。
 *
 * `androidx.compose.ui.window.Dialog` / Material `AlertDialog` 在**独立 Window**
 * 里会创建真正的原生窗口；但我们的 Compose 内容跑在 `ComposePanel` 里，
 * 此时 Dialog 会被渲染成**该面板内部的图层，并被面板边界裁剪**：
 *
 *   · 左树面板宽 276px（可拖到 180px）→ 对话框挤在左下角、文字被切断
 *   · 用户根本注意不到弹窗 → 表现为「点了按钮没反应」
 *
 * 实测踩过三次（浮层弹不出、右键子菜单被裁、退役确认框看不见），
 * 所以这里统一用一个**独立的 JDialog + ComposePanel** 承载，
 * 面板内只负责把「要显示什么」传给这里。
 *
 * ── 关键实现细节 ─────────────────────────────────────────────────────────
 *
 * 1. **内容用 mutableState 间接持有**，不要在每次重组时 `setContent`。
 *    `ComposePanel.setContent` 会重建整个 composition，正在输入的文本框会丢焦点/丢内容。
 *    改用 `content.value`，让 JDialog 里的 composition **重组成同样的结构**，
 *    从而保住内部的 `remember`（光标、滚动位置、局部状态）。
 *
 * 2. **不用模态**。`JDialog.isModal = true` 会在 EDT 上阻塞，
 *    Compose 的绘制也在 EDT 上 → 主窗口会整片冻结。
 *    非模态 + `isAlwaysOnTop` 既挡在 JCEF 之上，又不会锁死界面。
 *
 * 3. **父窗口**从 `KeyboardFocusManager` 取当前活动窗口，取不到就退化为顶级窗口。
 *    位置用 `setLocationRelativeTo(owner)`，天然居中；之后不再自动移动
 *    （用户拖动过的位置要保留）。
 *
 * 4. **主题/字体**：内容在 [AppDialogWindow] 内部包一层 [AppTheme]，
 *    与主界面同源，深/浅色切换立刻生效。
 *
 * 5. **高 DPI**：ComposePanel 自带缩放，不需要额外处理；尺寸用 dp→px 由 Compose 负责，
 *    JDialog 的像素尺寸只决定窗口外框。
 */
@Composable
fun AppDialogWindow(
    visible: Boolean,
    title: String,
    width: Int = 560,
    height: Int = 360,
    resizable: Boolean = false,
    // ⚠ 这三个必须是 **lambda**，不能是值。
    //   对话框的 ComposePanel 只 setContent 一次，如果传的是值，
    //   主题就永远停在创建对话框那一刻（实测：主窗口切深色后对话框仍是浅色）。
    //   传 lambda 后，对话框自己的 composition 里读 controller.settings，
    //   而 settings 是 mutableStateOf → 主题一变就会重组。
    themeMode: () -> ThemeMode = { ThemeMode.SYSTEM },
    uiFont: () -> String = { "" },
    fontScale: () -> Float = { 1f },
    onCloseRequest: () -> Unit,
    content: @Composable () -> Unit
) {
    // 内容持有者：JDialog 里的 composition 读它，避免每次重组重建 composition
    val holder = remember { mutableStateOf<(@Composable () -> Unit)?>(null) }
    holder.value = content

    // JDialog 与它的 ComposePanel 只创建一次
    val dialog = remember { createDialog(title, width, height, resizable, onCloseRequest) }
    val panel = remember {
        ComposePanel().apply {
            setContent {
                // 在**对话框自己的** composition 里读，才会跟随变化
                val mode = themeMode()
                val font = uiFont()
                val scale = fontScale()
                AppTheme(
                    mode = mode,
                    uiFont = font,
                    fontScale = scale
                ) {
                    Box(
                        Modifier.fillMaxSize().background(AppTheme.colors.background),
                        contentAlignment = Alignment.Center
                    ) {
                        holder.value?.invoke()
                    }
                }
            }
        }
    }

    // 标题变化同步（用户可能复用同一个 dialog 显示不同标题）
    LaunchedEffect(title) { if (dialog.title != title) dialog.title = title }

    // 显示 / 隐藏
    DisposableEffect(visible) {
        if (visible) {
            if (dialog.contentPane.componentCount == 0) {
                dialog.add(panel, BorderLayout.CENTER)
            }
            dialog.setSize(width, height)
            dialog.setLocationRelativeTo(dialog.owner ?: activeWindow())
            dialog.isAlwaysOnTop = true
            dialog.isVisible = true
            dialog.toFront()
            dialog.requestFocus()
            SwingUtilities.invokeLater { dialog.toFront() }
        } else {
            dialog.isVisible = false
        }
        onDispose { /* 保持 dialog 复用；真正销毁在窗口关闭时 */ }
    }

    // 组件真正离开组合时销毁窗口
    DisposableEffect(Unit) {
        onDispose { runCatching { dialog.isVisible = false; dialog.dispose() } }
    }
}

/** 创建（但不显示）一个承载 Compose 内容的 JDialog。 */
private fun createDialog(
    title: String,
    width: Int,
    height: Int,
    resizable: Boolean,
    onClose: () -> Unit
): JDialog {
    val owner = activeWindow()
    val dlg = JDialog(owner as? java.awt.Frame, title, false)   // 非模态：模态会冻住 EDT
    dlg.defaultCloseOperation = JDialog.DISPOSE_ON_CLOSE
    dlg.isResizable = resizable
    dlg.layout = BorderLayout()
    dlg.minimumSize = Dimension(320, 200)
    dlg.addWindowListener(object : java.awt.event.WindowAdapter() {
        override fun windowClosing(e: java.awt.event.WindowEvent) {
            runCatching { onClose() }
        }
    })
    return dlg
}

/** 当前活动窗口（用来做父窗口 → 居中的参照） */
private fun activeWindow(): Window? =
    runCatching { KeyboardFocusManager.getCurrentKeyboardFocusManager().activeWindow }.getOrNull()

/**
 * 对话框卡片外观 —— 复刻 Material `AlertDialog` 的视觉（标题 / 正文 / 按钮行），
 * 但**不带自己的 Dialog**，用来放进 [AppDialogWindow]。
 */
@Composable
fun DialogCard(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    title: @Composable () -> Unit,
    text: @Composable () -> Unit,
    confirmButton: @Composable () -> Unit,
    dismissButton: (@Composable () -> Unit)? = null
) {
    Box(
        modifier
            .widthIn(min = 320.dp, max = 720.dp)
            .background(AppTheme.colors.surface, RoundedCornerShape(10.dp))
            .border(1.dp, AppTheme.colors.border, RoundedCornerShape(10.dp))
            .padding(horizontal = 20.dp, vertical = 16.dp)
    ) {
        Column(Modifier.fillMaxWidth()) {
            title()
            Spacer(Modifier.height(12.dp))
            text()
            Spacer(Modifier.height(16.dp))
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically
            ) {
                dismissButton?.invoke()
                if (dismissButton != null) Spacer(Modifier.padding(4.dp))
                confirmButton()
            }
        }
    }
}

/**
 * 对话框正文容器：内容超长时滚动（数据安全：不裁剪、不静默丢内容）。
 */
@Composable
fun DialogBody(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Box(modifier.height(360.dp).verticalScroll(rememberScrollState())) { content() }
}

/** 颜色快捷方式，避免各调用点重复写 alpha */
internal val DialogScrim: Color get() = Color(0x66000000)

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  AppZoomScope —— 整体缩放（整个应用窗口一起放大/缩小）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 实现方式：覆盖 [LocalDensity]，把 `density` 乘以缩放倍率。
 *
 * 为什么这样能缩放「整体」：
 *   Compose 里所有尺寸（`dp`、`sp`、圆角、间距、图标大小）最终都按
 *   `density` 换算成像素。把 density 乘上倍率，**布局和文字会一起等比缩放** ——
 *   这正是浏览器对整个页面按 Ctrl+/- 的效果。
 *
 * 为什么不用 `fontScale`：
 *   `fontScale` 只影响 `sp`（纯文字），间距、图标、面板宽度都不变，
 *   结果是「字变大了但排版挤成一团」。整体缩放必须动 density。
 *
 * 注意：
 *   · 必须在 [AppTheme] **外层**使用，保证主题里的尺寸也走新的 density。
 *   · JCEF（原生子窗口）不受 Compose density 影响，要另外调
 *     `setZoomFactor`；见 ReaderSession。
 *   · Swing 菜单栏也不受影响，由 AppShell 单独按倍率重设字号。
 */
@Composable
fun AppZoomScope(zoom: Float, content: @Composable () -> Unit) {
    val base = androidx.compose.ui.platform.LocalDensity.current
    val z = zoom.coerceIn(0.5f, 2.0f)
    val scaled = androidx.compose.runtime.remember(base, z) {
        androidx.compose.ui.unit.Density(base.density * z, base.fontScale)
    }
    androidx.compose.runtime.CompositionLocalProvider(
        androidx.compose.ui.platform.LocalDensity provides scaled
    ) {
        content()
    }
}

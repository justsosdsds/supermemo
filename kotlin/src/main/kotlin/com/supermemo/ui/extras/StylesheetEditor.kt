package com.supermemo.ui.extras

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  样式表编辑器（uStylesheetEditor 15h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 存储与解析见 [StylesheetStore] / [CssStyle]：
 *   `<集合>\styles\<名字>.css` + `collection.ini [Stylesheet] Current=<名字>`。
 *
 * 界面：样式下拉、字体/字号/颜色/背景色、CSS 文本（可手改）、实时预览。
 * 预览用 Compose 的 Text 按解析出的颜色/字号画（字体名仍原样写进 CSS，
 * 预览里用系统默认字族 —— 这是本复刻的简化，报告单列）。
 */
@Composable
fun StylesheetEditorDialog(
    collectionRoot: File?,
    prefs: ExtrasPrefs = remember { ExtrasPrefs() },
    onSaved: (String) -> Unit = {},
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    val store = remember(collectionRoot) { StylesheetStore(collectionRoot, prefs) }
    var styles by remember(collectionRoot) { mutableStateOf(store.listStyles()) }
    var current by remember(collectionRoot) { mutableStateOf(store.currentName()) }
    var style by remember(collectionRoot) {
        mutableStateOf(store.load(store.currentName()) ?: CssStyle())
    }
    var cssText by remember(collectionRoot) {
        mutableStateOf(store.cssText(store.currentName()) ?: CssStyle().buildCss())
    }
    var message by remember { mutableStateOf<String?>(null) }
    var armedDelete by remember { mutableStateOf(false) }

    // 手改 CSS 时实时解析（不存在的键保留上一次的值，与 Pascal 的逐行解析一致）
    val preview = remember(cssText) { CssStyle.parse(cssText, style) }

    fun select(name: String) {
        current = name
        style = store.load(name) ?: CssStyle()
        cssText = store.cssText(name) ?: style.buildCss()
        armedDelete = false
    }

    fun syncFromControls(s: CssStyle) {
        style = s
        cssText = s.buildCss()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("SuperMemo Stylesheet  样式表", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.width(860.dp).heightIn(max = 640.dp).verticalScroll(rememberScrollState())) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    Text("样式：", fontSize = 11.sp, color = colors.textSecondary)
                    for (s in styles.take(8)) {
                        SecondaryButton(
                            s.name + if (s.name == current) " ✓" else "",
                            tint = if (s.name == current) colors.primary else colors.textSecondary
                        ) { select(s.name) }
                    }
                    if (styles.size > 8) {
                        Text("…共 ${styles.size} 个", fontSize = 10.sp, color = colors.textDisabled)
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = current,
                        onValueChange = { current = it },
                        singleLine = true,
                        label = { Text("MemberName", fontSize = 10.sp) },
                        modifier = Modifier.width(200.dp)
                    )
                    Spacer(Modifier.width(Sp.s))
                    Text(
                        "File: ${store.fileOf(current).path}" + if (store.exists(current)) "" else "（尚未创建）",
                        fontSize = 9.5.sp, color = colors.textDisabled, fontFamily = FontFamily.Monospace,
                        modifier = Modifier.width(600.dp)
                    )
                }
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.Bottom) {
                    Column {
                        Text("Font", fontSize = 10.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = style.fontName,
                            onValueChange = { syncFromControls(style.copy(fontName = it)) },
                            singleLine = true,
                            modifier = Modifier.width(200.dp)
                        )
                    }
                    Column {
                        Text("Size (px)", fontSize = 10.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = style.fontSizePx.toString(),
                            onValueChange = { txt ->
                                txt.trim().toIntOrNull()?.let { syncFromControls(style.copy(fontSizePx = it)) }
                            },
                            singleLine = true,
                            modifier = Modifier.width(100.dp)
                        )
                    }
                    Column {
                        Text("Font color (#RRGGBB)", fontSize = 10.sp, color = colors.textSecondary)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            OutlinedTextField(
                                value = TColorUtil.toHex(style.fontColor),
                                onValueChange = { txt ->
                                    TColorUtil.parse(txt)?.let { syncFromControls(style.copy(fontColor = it)) }
                                },
                                singleLine = true,
                                modifier = Modifier.width(130.dp)
                            )
                            Spacer(Modifier.width(4.dp))
                            Box(Modifier.width(22.dp).height(22.dp)
                                .background(Color(TColorUtil.toArgb(style.fontColor)), RoundedCornerShape(4.dp)))
                        }
                    }
                    Column {
                        Text("Background color", fontSize = 10.sp, color = colors.textSecondary)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            OutlinedTextField(
                                value = TColorUtil.toHex(style.backgroundColor),
                                onValueChange = { txt ->
                                    TColorUtil.parse(txt)?.let { syncFromControls(style.copy(backgroundColor = it)) }
                                },
                                singleLine = true,
                                modifier = Modifier.width(130.dp)
                            )
                            Spacer(Modifier.width(4.dp))
                            Box(Modifier.width(22.dp).height(22.dp)
                                .background(Color(TColorUtil.toArgb(style.backgroundColor)), RoundedCornerShape(4.dp)))
                        }
                    }
                }
                Spacer(Modifier.height(Sp.m))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.m)) {
                    // 实时预览
                    Column(Modifier.width(400.dp)) {
                        Text("Preview（实时，按解析出的 CSS）", fontSize = 10.5.sp, color = colors.textSecondary)
                        Box(
                            Modifier.fillMaxWidth().height(150.dp)
                                .background(Color(TColorUtil.toArgb(preview.backgroundColor)), RoundedCornerShape(6.dp))
                                .border(1.dp, colors.border, RoundedCornerShape(6.dp))
                                .padding(Sp.m)
                        ) {
                            Text(
                                "The quick brown fox jumps over the lazy dog.\n\n" +
                                    "Question: What is the capital of France?\nAnswer: Paris.",
                                fontSize = preview.fontSizePx.sp,
                                color = Color(TColorUtil.toArgb(preview.fontColor))
                            )
                        }
                    }
                    Column(Modifier.width(400.dp)) {
                        Text("CSS（可手改；点 Apply CSS 解析）", fontSize = 10.5.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = cssText,
                            onValueChange = { cssText = it },
                            modifier = Modifier.fillMaxWidth().height(150.dp),
                            textStyle = androidx.compose.ui.text.TextStyle(
                                fontFamily = FontFamily.Monospace, fontSize = 10.sp
                            )
                        )
                    }
                }
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    PrimaryButton("OK 保存") {
                        val result = store.save(current, style)
                        message = result.message
                        if (result.ok) {
                            styles = store.listStyles()
                            onSaved(current)
                        }
                    }
                    SecondaryButton("Apply CSS") {
                        val parsed = CssStyle.parse(cssText, style)
                        style = parsed
                        message = "已解析：${parsed.fontName} ${parsed.fontSizePx}px"
                    }
                    SecondaryButton(if (armedDelete) "确认 Delete" else "Delete") {
                        if (!store.exists(current)) {
                            message = "该样式还没有 CSS 文件"
                        } else if (!armedDelete) {
                            armedDelete = true
                            message = "再点一次确认删除 ${store.fileOf(current).name}"
                        } else {
                            val ok = store.delete(current)
                            message = if (ok) "已删除 ${store.fileOf(current)}" else "删除失败"
                            armedDelete = false
                            styles = store.listStyles()
                            select(StylesheetStore.DEFAULT_NAME)
                        }
                    }
                    SecondaryButton("View / Edit") {
                        val f = store.fileOf(current)
                        if (!f.isFile) {
                            message = "文件还不存在，先点 OK 保存"
                        } else {
                            message = runCatching {
                                java.awt.Desktop.getDesktop().open(f)
                                "已交给系统默认程序打开 ${f.name}"
                            }.getOrElse { "打不开 ${f.path}：${it.message}" }
                        }
                    }
                    GhostButton("Close") { onDismiss() }
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.sp, color = colors.primary)
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "落盘：<集合>\\styles\\<名字>.css + collection.ini [Stylesheet] Current；" +
                        "当前样式：" + store.currentName(),
                    fontSize = 9.5.sp, color = colors.textDisabled
                )
            }
        },
        confirmButton = {},
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

package com.supermemo.ui.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.engine.FormatEngine
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  插入链接对话框
 * ═══════════════════════════════════════════════════════════════
 *
 * 两种行为（由调用方 `EditorState.insertLink` 决定）：
 *   · 有选区 → 把选区包成 `<A HREF="url">选中文字</A>`（显示文字取选区）；
 *   · 无选区 → 在光标处插入 `<A HREF="url">显示文字</A>`。
 *
 * 地址 / 文字都做属性转义（`& " < >`），空地址直接禁用插入 ——
 * 拼 HTML 的地方一律走 `FormatEngine.escapeAttr`，不手写字符串拼接。
 */
@Composable
fun LinkInsertDialog(
    initialUrl: String = "https://",
    initialText: String = "",
    onInsert: (url: String, text: String) -> Unit,
    onDismiss: () -> Unit
) {
    var url by remember { mutableStateOf(initialUrl) }
    var text by remember { mutableStateOf(initialText) }
    val colors = AppTheme.colors

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text("插入链接", fontSize = 15.sp, fontWeight = FontWeight.Bold)
        },
        text = {
            Column(Modifier.fillMaxWidth()) {
                Text(
                    "正文里的超链接 = `<A HREF=\"…\">文字</A>`（原版存在 Text 池的 HTML 里）。",
                    fontSize = 11.sp,
                    color = colors.textSecondary,
                    lineHeight = 16.sp
                )
                Spacer(Modifier.height(Sp.s))
                OutlinedTextField(
                    value = url,
                    onValueChange = { url = it },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    label = { Text("链接地址（HREF）", fontSize = 11.sp) },
                    textStyle = TextStyle(fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                )
                Spacer(Modifier.height(Sp.s))
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = false,
                    label = { Text("显示文字（光标处插入时使用；有选区时用选区文字）", fontSize = 11.sp) },
                    textStyle = TextStyle(fontSize = 12.sp)
                )
                Spacer(Modifier.height(Sp.s))
                Row(Modifier.fillMaxWidth()) {
                    Text("将写入：", fontSize = 10.5.sp, color = colors.textSecondary)
                    Text(
                        "<A HREF=\"${FormatEngine.escapeAttr(url)}\">" +
                            FormatEngine.escapeAttr(text.ifBlank { "…" }) + "</A>",
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = colors.primary,
                        modifier = Modifier
                            .background(colors.surfaceAlt, RoundedCornerShape(Rad.s))
                            .padding(horizontal = 4.dp, vertical = 2.dp)
                    )
                }
            }
        },
        confirmButton = {
            TextButton(
                enabled = url.isNotBlank() && url.trim() != "https://",
                onClick = { onInsert(url.trim(), text.trim()) }
            ) { Text("插入") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消") }
        },
        backgroundColor = colors.surface,
        shape = RoundedCornerShape(Rad.m)
    )
}

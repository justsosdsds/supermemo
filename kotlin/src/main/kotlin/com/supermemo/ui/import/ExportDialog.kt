package com.supermemo.ui.import

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.LocalTextStyle
import androidx.compose.material.MaterialTheme
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.CollectionReader
import com.supermemo.core.ExportReport
import com.supermemo.core.ExportRequest
import com.supermemo.engine.Exporter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * ═══════════════════════════════════════════════════════════════
 *  导出对话框（H 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 选元素范围（全部活元素 / 指定槽位）→ 选格式（HTML / 纯文本 / XML）→ 选目录 → 执行。
 * HTML：每元素一个 `<slot>_<标题>.html`；纯文本：每元素一个 `.txt`；
 * XML：一个元素树文件（`includeChildren` 时递归）。
 */
@Composable
fun ExportDialog(
    reader: CollectionReader?,
    initialSlots: List<Int> = emptyList(),
    initialTargetDir: String = "",
    initialFormat: String = "html",
    autoRun: Boolean = false,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text("导出 · Export", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        },
        text = {
            ExportDialogBody(
                reader = reader,
                initialSlots = initialSlots,
                initialTargetDir = initialTargetDir,
                initialFormat = initialFormat,
                autoRun = autoRun,
                onStatus = onStatus
            )
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = MaterialTheme.colors.surface,
        contentColor = MaterialTheme.colors.onSurface
    )
}

/** 对话框主体（独立出来给 demo / 嵌入使用）。 */
@Composable
fun ExportDialogBody(
    reader: CollectionReader?,
    initialSlots: List<Int> = emptyList(),
    initialTargetDir: String = "",
    initialFormat: String = "html",
    autoRun: Boolean = false,
    onStatus: (String) -> Unit = {}
) {
    val scope = rememberCoroutineScope()
    var format by remember { mutableStateOf(initialFormat.lowercase()) }
    var scopeAll by remember { mutableStateOf(initialSlots.isEmpty()) }
    var slotsText by remember { mutableStateOf(initialSlots.joinToString(", ")) }
    var includeChildren by remember { mutableStateOf(true) }
    var targetDir by remember { mutableStateOf(initialTargetDir) }
    var report by remember { mutableStateOf<ExportReport?>(null) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var slotCount by remember { mutableStateOf(0) }

    // 只用于「全部活元素」时的显示（读一次，不参与导出决策）
    LaunchedEffect(reader) {
        slotCount = runCatching { reader?.allSlots()?.size ?: 0 }.getOrDefault(0)
    }

    fun parseSlots(text: String): List<Int> {
        val out = ArrayList<Int>()
        for (token in text.split(',', ';', ' ', '\n', '\t')) {
            val t = token.trim()
            if (t.isEmpty()) continue
            val dash = t.indexOf('-')
            if (dash > 0) {
                val a = t.substring(0, dash).trim().toIntOrNull() ?: continue
                val b = t.substring(dash + 1).trim().toIntOrNull() ?: continue
                if (a > 0 && b >= a && b - a <= 5000) {
                    for (i in a..b) out += i
                }
            } else {
                t.toIntOrNull()?.let { if (it > 0) out += it }
            }
        }
        return out.distinct()
    }

    fun doExport() {
        if (reader == null) {
            message = "没有打开的集合"
            return
        }
        if (targetDir.isBlank()) {
            message = "请选择目标目录"
            return
        }
        val slots = if (scopeAll) emptyList() else parseSlots(slotsText)
        if (!scopeAll && slots.isEmpty()) {
            message = "指定的槽位为空（例：2, 4, 7-9）"
            return
        }
        val exporter = Exporter(reader)
        val req = ExportRequest(
            slots = slots,
            targetDir = targetDir,
            format = format,
            includeChildren = includeChildren
        )
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { exporter.exportItems(req) } }
            busy = false
            result.onSuccess { rep ->
                report = rep
                message = if (rep.ok) {
                    "导出完成：${rep.written} 个文件 → ${rep.targetDir}"
                } else {
                    "导出失败：${rep.messages.firstOrNull() ?: "未知错误"}"
                }
                onStatus(message)
            }.onFailure {
                message = "导出异常：${it.message ?: it.javaClass.simpleName}"
                onStatus(message)
            }
        }
    }

    LaunchedEffect(Unit) {
        if (autoRun) doExport()
    }

    Column(
        Modifier
            .widthIn(min = 640.dp)
            .heightIn(max = 560.dp)
            .verticalScroll(rememberScrollState())
    ) {
        Text(
            "把一个或多个元素导出到磁盘。includeChildren 打开时递归导出全部子孙。",
            fontSize = 11.sp,
            color = DlgColors.secondary()
        )

        DialogSection("格式")
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("html" to "HTML（每元素一页）", "text" to "纯文本（.txt）", "xml" to "XML（元素树）")
                .forEach { (id, label) ->
                    DialogChip(label, selected = format == id) {
                        format = id
                        report = null
                    }
                }
        }

        DialogSection("元素范围")
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            DialogChip("全部活元素", selected = scopeAll) {
                scopeAll = true
                report = null
            }
            DialogChip("指定槽位", selected = !scopeAll) {
                scopeAll = false
                report = null
            }
            if (scopeAll) {
                Text("（$slotCount 个）", fontSize = 10.5.sp, color = DlgColors.secondary())
            }
        }
        if (!scopeAll) {
            Spacer(Modifier.height(6.dp))
            OutlinedTextField(
                value = slotsText,
                onValueChange = { slotsText = it; report = null },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 12.sp, fontFamily = FontFamily.Monospace),
                placeholder = { Text("2, 4, 7-9", fontSize = 11.sp, color = DlgColors.disabled()) }
            )
        }
        Spacer(Modifier.height(4.dp))
        DialogSwitchRow(
            label = "包含子元素（includeChildren）",
            hint = "递归导出全部子孙，按 contents 兄弟链顺序",
            checked = includeChildren
        ) { includeChildren = it; report = null }

        DialogSection("目标目录")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            OutlinedTextField(
                value = targetDir,
                onValueChange = { targetDir = it; report = null },
                modifier = Modifier.weight(1f),
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace),
                placeholder = { Text("C:\\export\\out", fontSize = 11.sp, color = DlgColors.disabled()) }
            )
            DialogButton("选择目录…") {
                val dir = DialogPickers.directory("选择导出目录", targetDir.ifBlank { null })
                if (dir != null) {
                    targetDir = dir
                    report = null
                }
            }
        }

        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            DialogButton("执行导出", primary = true, enabled = !busy) { doExport() }
            if (busy) Text("导出中…", fontSize = 11.sp, color = DlgColors.secondary())
        }

        if (message.isNotBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(
                message,
                fontSize = 11.sp,
                color = if (report?.ok == true) MaterialTheme.colors.primary else DlgColors.secondary()
            )
        }

        report?.let { r ->
            DialogSection("结果")
            DialogCard(
                borderColor = if (r.ok) MaterialTheme.colors.primary.copy(alpha = 0.35f)
                else MaterialTheme.colors.error.copy(alpha = 0.45f),
                background = if (r.ok) DlgColors.okBg() else DlgColors.warnBg()
            ) {
                Text(
                    if (r.ok) "成功：写入 ${r.written} 个文件" else "失败：未写入",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    "targetDir = ${r.targetDir}",
                    fontSize = 10.5.sp,
                    color = DlgColors.secondary(),
                    fontFamily = FontFamily.Monospace
                )
                Spacer(Modifier.height(4.dp))
                r.messages.forEach { line ->
                    Text("· $line", fontSize = 10.sp, color = DlgColors.secondary(), lineHeight = 14.sp)
                }
            }
        }

        Spacer(Modifier.height(4.dp))
        Text(
            "格式：html = 每元素一个 .html；text = 去标签后的 .txt；xml = 一个 supermemo-export 元素树文件。",
            fontSize = 10.sp,
            color = DlgColors.secondary(),
            lineHeight = 14.sp
        )
    }
}

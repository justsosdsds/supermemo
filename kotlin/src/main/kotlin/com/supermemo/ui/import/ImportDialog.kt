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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ImportKind
import com.supermemo.core.ImportReport
import com.supermemo.core.ImportRequest
import com.supermemo.engine.ImportPreview
import com.supermemo.engine.Importer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * ═══════════════════════════════════════════════════════════════
 *  导入对话框（H 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 流程（与任务书一致，**必须预览**）：
 *   1. 选类型（TEXT / HTML / MARKDOWN / QAFOLDER）
 *   2. 选文件或目录（可以多选、可以一行一个路径）
 *   3. 选父元素（0 = 集合根）
 *   4. 选项（建 Topic / 按段落拆分）
 *   5. 点「预览」→ 显示「将创建 N 个元素」+ 前几条标题
 *   6. 用户确认 → 「执行导入」才写盘
 *
 * 引擎侧保证：整个批次一个 `CollectionWriter.transaction`，任何一步失败整批回滚。
 */
@Composable
fun ImportDialog(
    writer: CollectionWriter?,
    initialParentSlot: Int = 1,
    initialSources: List<String> = emptyList(),
    initialKind: ImportKind = ImportKind.TEXT,
    autoPreview: Boolean = false,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text("导入 · Import", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        },
        text = {
            ImportDialogBody(
                writer = writer,
                initialParentSlot = initialParentSlot,
                initialSources = initialSources,
                initialKind = initialKind,
                autoPreview = autoPreview,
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
fun ImportDialogBody(
    writer: CollectionWriter?,
    initialParentSlot: Int = 1,
    initialSources: List<String> = emptyList(),
    initialKind: ImportKind = ImportKind.TEXT,
    autoPreview: Boolean = false,
    maxHeight: androidx.compose.ui.unit.Dp = 600.dp,
    onStatus: (String) -> Unit = {}
) {
    val scope = rememberCoroutineScope()
    var kind by remember { mutableStateOf(initialKind) }
    var sourcesText by remember { mutableStateOf(initialSources.joinToString("\n")) }
    var parentText by remember { mutableStateOf(initialParentSlot.toString()) }
    var makeTopic by remember { mutableStateOf(true) }
    var splitByParagraph by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf<ImportPreview?>(null) }
    var report by remember { mutableStateOf<ImportReport?>(null) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    val importer = remember(writer) { writer?.let { Importer(it) } }

    fun sourcePaths(): List<String> =
        sourcesText.replace('\r', '\n').split('\n', ';')
            .map { it.trim() }
            .filter { it.isNotEmpty() }

    fun buildRequest(): ImportRequest? {
        val parent = parentText.trim().toIntOrNull() ?: return null
        val list = sourcePaths()
        if (list.isEmpty()) return null
        return ImportRequest(
            parentSlot = parent,
            kind = kind,
            sources = list,
            makeTopic = makeTopic,
            splitByParagraph = splitByParagraph
        )
    }

    fun validate(): ImportRequest? {
        if (writer == null || !writer.loaded) {
            message = "没有打开的集合（集合不可写）"
            return null
        }
        val req = buildRequest()
        if (req == null) {
            message = "请填写父元素槽位（0 = 根）和至少一个源文件 / 目录路径"
            return null
        }
        return req
    }

    fun invalidate() {
        preview = null
        report = null
    }

    fun doPreview() {
        val req = validate() ?: return
        val imp = importer ?: run { message = "没有可用的 Importer"; return }
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { imp.preview(req) } }
            busy = false
            result.onSuccess { p ->
                preview = p
                report = null
                message = if (p.planned > 0) {
                    "预览：将创建 ${p.planned} 个元素，跳过 ${p.skipped} 个源。确认后点「执行导入」。"
                } else {
                    "没有可导入的内容（跳过 ${p.skipped} 个源）"
                }
            }.onFailure {
                preview = null
                message = "预览失败：${it.message ?: it.javaClass.simpleName}"
            }
        }
    }

    fun doImport() {
        val req = validate() ?: return
        val imp = importer ?: run { message = "没有可用的 Importer"; return }
        if (preview == null) {
            message = "请先点「预览」，确认将创建的元素后再执行导入"
            return
        }
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { imp.importItems(req) } }
            busy = false
            result.onSuccess { rep ->
                report = rep
                preview = null
                message = if (rep.ok) {
                    "导入完成：新建 ${rep.created} 个元素，跳过 ${rep.skipped}，失败 ${rep.failed}"
                } else {
                    "导入失败：${rep.messages.firstOrNull() ?: "未知错误"}"
                }
                onStatus(message)
            }.onFailure {
                message = "导入异常：${it.message ?: it.javaClass.simpleName}"
                onStatus(message)
            }
        }
    }

    LaunchedEffect(Unit) {
        if (autoPreview) doPreview()
    }

    Column(
        Modifier
            .widthIn(min = 680.dp)
            .heightIn(max = maxHeight)
            .verticalScroll(rememberScrollState())
    ) {
        Text(
            "把文本 / HTML / Markdown 文件或 Q/A 文件夹建成集合元素。先预览，确认后再写盘。",
            fontSize = 11.sp,
            color = DlgColors.secondary()
        )

        DialogSection("导入类型")
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            ImportKind.values().forEach { k ->
                DialogChip(kindLabel(k), selected = kind == k) {
                    kind = k
                    invalidate()
                }
            }
        }

        DialogSection("来源（文件或目录，一行一个）")
        OutlinedTextField(
            value = sourcesText,
            onValueChange = { sourcesText = it; invalidate() },
            modifier = Modifier.fillMaxWidth().heightIn(min = 76.dp, max = 132.dp),
            textStyle = LocalTextStyle.current.copy(
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace
            ),
            placeholder = {
                Text("C:\\path\\to\\article.txt", fontSize = 11.sp, color = DlgColors.disabled())
            }
        )
        Spacer(Modifier.height(6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            DialogButton("添加文件…") {
                val picked = DialogPickers.files("选择要导入的文件", extensionsFor(kind))
                if (picked.isNotEmpty()) {
                    sourcesText = appendPaths(sourcesText, picked)
                    invalidate()
                }
            }
            DialogButton("添加目录…") {
                val dir = DialogPickers.directory("选择要导入的目录")
                if (dir != null) {
                    sourcesText = appendPaths(sourcesText, listOf(dir))
                    invalidate()
                }
            }
            Spacer(Modifier.weight(1f))
            Text(
                "${sourcePaths().size} 个源",
                fontSize = 10.5.sp,
                color = DlgColors.secondary(),
                modifier = Modifier.align(Alignment.CenterVertically)
            )
        }

        DialogSection("父元素")
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("槽位", fontSize = 12.sp, modifier = Modifier.width(36.dp))
            OutlinedTextField(
                value = parentText,
                onValueChange = { v ->
                    parentText = v.filter { it.isDigit() }.take(5)
                    invalidate()
                },
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 12.sp),
                modifier = Modifier.width(100.dp)
            )
            Spacer(Modifier.width(10.dp))
            Text("0 = 集合根元素（EXTEST 根是 1）", fontSize = 10.5.sp, color = DlgColors.secondary())
        }

        DialogSection("选项")
        DialogSwitchRow(
            label = "建成 Topic",
            hint = "关闭 = 每条源建 Item（标题 = 首行，正文 = 内容）；Q/A 文件夹恒为 Item",
            checked = makeTopic,
            enabled = kind != ImportKind.QAFOLDER
        ) { makeTopic = it; invalidate() }
        DialogSwitchRow(
            label = "按段落拆分",
            hint = "空行分段：每段一个元素（仅 TEXT / Markdown）",
            checked = splitByParagraph,
            enabled = kind == ImportKind.TEXT || kind == ImportKind.MARKDOWN
        ) { splitByParagraph = it; invalidate() }

        Spacer(Modifier.height(10.dp))
        // EPUB 不走这条导入器（它有独立的 SourceLibrary + 分章逻辑），
        // 菜单在 文件 → 导入 EPUB…。这里给个提示，免得用户以为不支持。
        Text(
            "EPUB 电子书请用菜单「文件 → 导入 EPUB…」（会按章节建 Topic）。",
            fontSize = 11.sp,
            color = DlgColors.secondary()
        )
        Spacer(Modifier.height(6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            DialogButton("预览", enabled = !busy) { doPreview() }
            DialogButton("执行导入", primary = true, enabled = !busy && preview != null) { doImport() }
            if (busy) {
                Text("处理中…", fontSize = 11.sp, color = DlgColors.secondary())
            }
        }

        if (message.isNotBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(
                message,
                fontSize = 11.sp,
                color = if (report?.ok == true) MaterialTheme.colors.primary else DlgColors.secondary()
            )
        }

        preview?.let { p ->
            DialogSection("预览")
            DialogCard(
                borderColor = MaterialTheme.colors.primary.copy(alpha = 0.35f),
                background = DlgColors.okBg()
            ) {
                Text(
                    "将创建 ${p.planned} 个元素" +
                        if (p.skipped > 0) "（跳过 ${p.skipped} 个源）" else "",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Spacer(Modifier.height(6.dp))
                p.items.forEachIndexed { i, item ->
                    Text(
                        "${i + 1}. [${item.typeName}] ${item.title}",
                        fontSize = 11.5.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        item.bodyPreview.ifBlank { "(空正文)" },
                        fontSize = 10.5.sp,
                        color = DlgColors.secondary(),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                if (p.planned > p.items.size) {
                    Text("… 其余 ${p.planned - p.items.size} 个未显示", fontSize = 10.5.sp, color = DlgColors.secondary())
                }
                if (p.messages.isNotEmpty()) {
                    Spacer(Modifier.height(6.dp))
                    p.messages.forEach { line ->
                        Text("· $line", fontSize = 10.sp, color = DlgColors.secondary(), lineHeight = 14.sp)
                    }
                }
            }
        }

        report?.let { r ->
            DialogSection("结果")
            DialogCard(
                borderColor = if (r.ok) MaterialTheme.colors.primary.copy(alpha = 0.35f)
                else MaterialTheme.colors.error.copy(alpha = 0.45f),
                background = if (r.ok) DlgColors.okBg() else DlgColors.warnBg()
            ) {
                Text(
                    if (r.ok) "成功：新建 ${r.created} 个元素" else "失败：${r.failed} 个元素未创建（整批已回滚）",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    "created=${r.created}  skipped=${r.skipped}  failed=${r.failed}",
                    fontSize = 10.5.sp,
                    color = DlgColors.secondary()
                )
                if (r.newSlots.isNotEmpty()) {
                    Text("新槽位：${r.newSlots.joinToString(", ")}", fontSize = 10.5.sp)
                }
                Spacer(Modifier.height(4.dp))
                r.messages.forEach { line ->
                    Text("· $line", fontSize = 10.sp, color = DlgColors.secondary(), lineHeight = 14.sp)
                }
            }
        }
    }
}

private fun kindLabel(kind: ImportKind): String = when (kind) {
    ImportKind.TEXT -> "纯文本"
    ImportKind.HTML -> "HTML"
    ImportKind.MARKDOWN -> "Markdown"
    ImportKind.QAFOLDER -> "Q/A 文件夹"
}

private fun extensionsFor(kind: ImportKind): List<String> = when (kind) {
    ImportKind.TEXT -> listOf("txt", "text")
    ImportKind.HTML -> listOf("html", "htm", "xhtml", "shtml")
    ImportKind.MARKDOWN -> listOf("md", "markdown", "mdown", "txt")
    ImportKind.QAFOLDER -> emptyList()
}

private fun appendPaths(current: String, add: List<String>): String {
    val head = current.trimEnd()
    return if (head.isEmpty()) add.joinToString("\n") else head + "\n" + add.joinToString("\n")
}

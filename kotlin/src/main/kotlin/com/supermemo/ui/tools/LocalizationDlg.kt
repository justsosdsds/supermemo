package com.supermemo.ui.tools

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  本地化（`uLocalizationDlg` 12h）与翻译（`uTranslationDlg` 10h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── uLocalizationDlg ───────────────────────────────────────────────────────
 * 原版：两张 StringGrid（原文 / 译文）+ Import / Export / Delete / Font + OK/Cancel；
 * 翻译表存在 `<集合>\localization.txt`，一行一条 `<原文><TAB><译文>`；
 * 原文一侧在启动时**从正在运行的窗体里真实采集**（遍历 Screen.Forms 的
 * Caption），不是写死的字符串表。
 *
 * 本工程的差异（如实记录）：Compose 没有「枚举所有已打开窗口的控件文本」的
 * 运行时反射通道，所以原文一侧改用 [LocalizationTable.suggestedOriginals]
 * —— **本工程真实用到的界面标签清单**，外加 Import TSV 可以灌进任意原文。
 * 译文的读/写、Import/Export、Delete 全部真做（同一 `localization.txt`）。
 *
 * ── uTranslationDlg ────────────────────────────────────────────────────────
 * 原版两个 Memo（原文 / 译文）。它的译文存储族**没有实测出来**
 * （uTranslationDlg.pas 头注释：注册表里没有 Translation 族），所以原版自己
 * 也**不落盘**。这里保持同样的诚实边界：译文可编辑、可复制，但不发明格式。
 */
object LocalizationTable {

    const val FILE_NAME = "localization.txt"

    data class Row(val original: String, val translation: String = "")

    data class Table(val rows: List<Row>) {
        val translatedCount: Int get() = rows.count { it.translation.isNotBlank() }
        fun translationOf(original: String): String =
            rows.firstOrNull { it.original == original }?.translation ?: ""

        fun withTranslation(original: String, translation: String): Table =
            Table(
                rows.map { if (it.original == original) it.copy(translation = translation) else it }
            )
    }

    /**
     * 本工程**真实使用**的界面标签（菜单/按钮/对话框标题）。
     * 原版从 Screen.Forms 采集；这里退化为这份清单 + TSV 导入。
     */
    val suggestedOriginals: List<String> = listOf(
        "File", "Edit", "View", "Search", "Learn", "Tools", "Help",
        "Open collection…", "Close", "Save", "Cancel", "OK", "Apply", "Delete",
        "Next repetition", "Done", "Forget", "Dismiss", "Remember", "Reschedule",
        "Extract", "Cloze", "Priority", "Contents", "Browser", "Statistics",
        "Plan", "Task manager", "Workload", "Postpone", "Import", "Export",
        "Backup", "Restore", "Options", "Registry", "Analysis", "Script Editor",
        "Layouts", "Localization", "Translation", "Commander", "Import Text",
        "Import Mail", "File Browser", "Image Scaling", "Download Images",
        "Component Tile", "Alignment and Size", "Change Component Size",
        "Topic", "Item", "Task", "Concept", "Title", "Body", "Question",
        "Answer", "Source", "References", "Links", "Concepts"
    )

    fun parseTsv(text: String): Table {
        val rows = ArrayList<Row>()
        val seen = HashSet<String>()
        for (raw in text.replace("\r\n", "\n").replace('\r', '\n').split('\n')) {
            if (raw.isBlank()) continue
            val tab = raw.indexOf('\t')
            val original = if (tab < 0) raw.trim() else raw.substring(0, tab).trim()
            val translation = if (tab < 0) "" else raw.substring(tab + 1).trim()
            if (original.isEmpty() || !seen.add(original)) continue
            rows.add(Row(original, translation))
        }
        return Table(rows)
    }

    fun toTsv(table: Table): String = table.rows
        .filter { it.original.isNotBlank() && it.translation.isNotBlank() }
        .joinToString("\n") {
            it.original.replace('\t', ' ').replace('\n', ' ') + "\t" +
                it.translation.replace('\t', ' ').replace('\n', ' ')
        }

    fun load(root: String?): Table =
        loadFrom(root?.takeIf { it.isNotBlank() }?.let { File(it, FILE_NAME) })

    fun loadFrom(file: File?): Table {
        if (file == null || !file.isFile) return Table(emptyList())
        val text = runCatching { file.readText(Charsets.UTF_8) }.getOrDefault("")
        return parseTsv(text)
    }

    /** 合并：建议清单在前，文件里有但清单没有的追加在后。 */
    fun merged(loaded: Table): Table {
        val out = ArrayList<Row>()
        val byOriginal = loaded.rows.associateBy { it.original }
        for (s in suggestedOriginals) out.add(Row(s, byOriginal[s]?.translation ?: ""))
        for (r in loaded.rows) if (r.original !in suggestedOriginals) out.add(r)
        return Table(out)
    }

    /** 写 `<集合>\localization.txt`（UTF-8，只写有译文的行；原子替换）。 */
    fun saveTo(file: File, table: Table): String? = runCatching {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(toTsv(table), Charsets.UTF_8)
        if (!tmp.renameTo(file)) {
            java.nio.file.Files.move(
                tmp.toPath(), file.toPath(),
                java.nio.file.StandardCopyOption.REPLACE_EXISTING
            )
        }
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }

    fun deleteFile(root: String?): String? {
        val f = root?.takeIf { it.isNotBlank() }?.let { File(it, FILE_NAME) } ?: return null
        return runCatching {
            if (f.isFile && !f.delete()) "删除失败：${f.path}" else null
        }.getOrElse { it.message }
    }
}

@Composable
fun LocalizationDialog(
    collectionRoot: String?,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    val file = collectionRoot?.takeIf { it.isNotBlank() }?.let { File(it, LocalizationTable.FILE_NAME) }
    var table by remember(file) { mutableStateOf(LocalizationTable.merged(LocalizationTable.loadFrom(file))) }
    var message by remember { mutableStateOf("") }
    var filter by remember { mutableStateOf("") }

    val shown = table.rows.filter {
        filter.isBlank() || it.original.contains(filter, true) ||
            it.translation.contains(filter, true)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("本地化 · Localization", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 860.dp).heightIn(max = 620.dp)) {
                DialogCaption(
                    "存储：集合\\localization.txt，一行一条「原文<TAB>译文」。" +
                        "原版原文从已打开窗体采集；本工程的原文是本工程真实用到的界面标签清单" +
                        "（${LocalizationTable.suggestedOriginals.size} 条），可用 Import 灌入任意原文。"
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("过滤", fontSize = 10.5.sp, color = colors.textSecondary)
                    Spacer(Modifier.width(4.dp))
                    DialogDraft("原文或译文包含…", filter, Modifier.width(200.dp)) { filter = it }
                    Spacer(Modifier.width(8.dp))
                    Text(
                        "已翻译 ${table.translatedCount} / ${table.rows.size}",
                        fontSize = 10.5.sp, color = colors.textSecondary
                    )
                }
                Row(Modifier.fillMaxWidth().weight(1f).heightIn(min = 320.dp)) {
                    // 两个「表格」：左原文、右译文
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
                        Text("原文", fontSize = 10.5.sp, fontWeight = FontWeight.Bold,
                            color = colors.textSecondary)
                        shown.forEach { r ->
                            Text(
                                r.original,
                                fontSize = 11.sp,
                                color = colors.textPrimary,
                                modifier = Modifier.fillMaxWidth().height(24.dp)
                                    .padding(vertical = 4.dp)
                            )
                        }
                    }
                    Spacer(Modifier.width(6.dp))
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
                        Text("译文（可编辑）", fontSize = 10.5.sp, fontWeight = FontWeight.Bold,
                            color = colors.textSecondary)
                        shown.forEach { r ->
                            Box(
                                Modifier.fillMaxWidth().height(24.dp)
                                    .padding(vertical = 2.dp)
                            ) {
                                DialogDraft(
                                    "（未翻译）",
                                    r.translation,
                                    Modifier.fillMaxWidth()
                                ) { v ->
                                    table = table.withTranslation(r.original, v)
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("Import…") {
                        val p = DialogPickers.file("导入本地化 TSV", listOf("txt", "tsv")) ?: return@DialogButton
                        val loaded = runCatching {
                            LocalizationTable.parseTsv(File(p).readText(Charsets.UTF_8))
                        }.getOrNull()
                        if (loaded == null) message = "导入失败：读不出 $p" else {
                            table = LocalizationTable.merged(loaded)
                            message = "已导入 ${loaded.rows.size} 行（写入仍未发生，点 OK 才落盘）"
                        }
                    }
                    DialogButton("Export…") {
                        val p = DialogPickers.saveFile("导出本地化 TSV", "localization.txt",
                            listOf("txt", "tsv")) ?: return@DialogButton
                        val err = runCatching {
                            File(p).writeText(LocalizationTable.toTsv(table), Charsets.UTF_8)
                        }.exceptionOrNull()
                        message = if (err == null) "已导出：$p" else "导出失败：${err.message}"
                    }
                    DialogButton("Delete…") {
                        val err = LocalizationTable.deleteFile(collectionRoot)
                        if (err == null) {
                            table = LocalizationTable.merged(LocalizationTable.loadFrom(file))
                            message = "已删除 localization.txt（并清空译文）"
                        } else message = err
                    }
                    Spacer(Modifier.weight(1f))
                    DialogButton("OK（写盘）", primary = true, enabled = file != null) {
                        val f = file ?: return@DialogButton
                        val err = LocalizationTable.saveTo(f, table)
                        message = if (err == null) "已写入 ${f.path}（${table.translatedCount} 条译文）"
                        else "写入失败：$err"
                        onStatus(message)
                    }
                    DialogButton("Cancel") { onDismiss() }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary, lineHeight = 15.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/**
 * 翻译窗口：原文 / 译文对照。
 *
 * ⚠ 译文**不落盘**（与原版一致）：译文注册表族在原版里也没解出来，
 * 本工程不发明一种原版读不懂的格式。
 */
@Composable
fun TranslationDialog(
    original: String,
    initialTranslation: String = "",
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var translation by remember(original) { mutableStateOf(initialTranslation) }
    var message by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("翻译 · Translation", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 720.dp).heightIn(max = 540.dp)) {
                DialogCaption(
                    "原版两个 Memo（原文 / 译文）。译文存储族没有实测出来（注册表里没有 " +
                        "Translation 族），所以这里**不落盘**，只做对照编辑与复制。"
                )
                Row(Modifier.fillMaxWidth().weight(1f).heightIn(min = 300.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text("原文", fontSize = 10.5.sp, fontWeight = FontWeight.Bold,
                            color = colors.textSecondary)
                        Box(
                            Modifier.fillMaxWidth().heightIn(min = 200.dp)
                                .verticalScroll(rememberScrollState())
                        ) {
                            Text(original, fontSize = 11.5.sp, lineHeight = 16.sp)
                        }
                    }
                    Spacer(Modifier.width(8.dp))
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("译文", fontSize = 10.5.sp, fontWeight = FontWeight.Bold,
                                color = colors.textSecondary)
                            Spacer(Modifier.weight(1f))
                            DialogButton("把原文复制到译文") { translation = original }
                        }
                        Box(
                            Modifier.fillMaxWidth().heightIn(min = 200.dp)
                                .background(colors.surfaceAlt, RoundedCornerShape(4.dp))
                                .padding(4.dp)
                        ) {
                            androidx.compose.foundation.text.BasicTextField(
                                value = translation,
                                onValueChange = { translation = it },
                                textStyle = androidx.compose.ui.text.TextStyle(
                                    fontSize = 11.5.sp,
                                    lineHeight = 16.sp,
                                    color = colors.textPrimary
                                )
                            )
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("复制译文") {
                        copyToClipboard(translation)
                        message = "译文已复制到剪贴板（未落盘）"
                    }
                    DialogButton("复制原文") { copyToClipboard(original); message = "原文已复制" }
                    if (message.isNotBlank()) {
                        Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

package com.supermemo.ui.import

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.BackupInfo
import com.supermemo.core.BackupService
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * ═══════════════════════════════════════════════════════════════
 *  备份 / 恢复对话框（H 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 列出备份目录里所有含 `backup.json` 的子目录；支持：
 *   · 新建备份（时间戳子目录，先写 `.tmp` 再改名）
 *   · 完整性检查（文件长度 / 队列 / contents 树 / 注册表链 / 历史行号）
 *   · 恢复选中备份 —— **二次确认**，明确提示「会覆盖当前集合」；
 *     引擎在覆盖前会自动把当前状态备份到 `<集合名>_before-restore/`，
 *     并且备份自身校验不过时拒绝恢复。
 */
@Composable
fun BackupDialog(
    service: BackupService?,
    collectionRoot: String,
    initialBackupDir: String = defaultBackupDir(collectionRoot),
    autoRefresh: Boolean = true,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("备份 / 恢复 · Backup", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            BackupDialogBody(
                service = service,
                collectionRoot = collectionRoot,
                initialBackupDir = initialBackupDir,
                autoRefresh = autoRefresh,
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
fun BackupDialogBody(
    service: BackupService?,
    collectionRoot: String,
    initialBackupDir: String = defaultBackupDir(collectionRoot),
    initialSelectedPath: String? = null,
    showRestoreConfirm: Boolean = false,
    autoRefresh: Boolean = true,
    onStatus: (String) -> Unit = {}
) {
    val scope = rememberCoroutineScope()
    var dirText by remember { mutableStateOf(initialBackupDir) }
    var backups by remember { mutableStateOf<List<BackupInfo>>(emptyList()) }
    var selectedPath by remember { mutableStateOf(initialSelectedPath) }
    var problems by remember { mutableStateOf<List<String>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var confirming by remember {
        mutableStateOf(showRestoreConfirm && !initialSelectedPath.isNullOrBlank())
    }

    fun refresh() {
        val svc = service
        if (svc == null) {
            message = "没有可用的 BackupService"
            return
        }
        val dir = dirText.trim()
        if (dir.isEmpty()) {
            backups = emptyList()
            message = "请选择备份目录"
            return
        }
        busy = true
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { svc.listBackups(dir) } }
            busy = false
            result.onSuccess { list ->
                backups = list
                if (selectedPath != null && list.none { it.path == selectedPath }) selectedPath = null
                message = if (list.isEmpty()) {
                    "该目录下没有备份（必须含 backup.json 的子目录才算）"
                } else {
                    "找到 ${list.size} 个备份"
                }
            }.onFailure {
                message = "读取备份列表失败：${it.message ?: it.javaClass.simpleName}"
            }
        }
    }

    fun newBackup() {
        val svc = service ?: return
        val dir = dirText.trim()
        if (dir.isEmpty()) {
            message = "请选择备份目录"
            return
        }
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { svc.backup(dir) } }
            busy = false
            result.onSuccess { info ->
                if (info == null) {
                    message = "备份失败：集合不存在或备份目录不可写"
                } else {
                    message = "备份完成：${info.fileCount} 个文件 / ${formatBytes(info.sizeBytes)} → ${info.path}"
                    onStatus(message)
                    refresh()
                }
            }.onFailure {
                message = "备份异常：${it.message ?: it.javaClass.simpleName}"
            }
        }
    }

    fun checkIntegrity() {
        val svc = service ?: return
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { svc.verify() } }
            busy = false
            result.onSuccess { list ->
                problems = list
                message = if (list.isEmpty()) "完整性检查通过：未发现问题" else "完整性检查发现 ${list.size} 个问题"
            }.onFailure {
                message = "完整性检查失败：${it.message ?: it.javaClass.simpleName}"
            }
        }
    }

    fun restore() {
        val svc = service ?: return
        val target = selectedPath ?: return
        busy = true
        message = ""
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { svc.restore(target) } }
            busy = false
            confirming = false
            result.onSuccess { ok ->
                message = if (ok) {
                    "恢复完成：集合已回到备份状态（覆盖前的快照在 <集合名>_before-restore/）"
                } else {
                    "恢复失败：备份校验不通过或写入失败，当前集合没有被覆盖"
                }
                onStatus(message)
                if (ok) refresh()
            }.onFailure {
                message = "恢复异常：${it.message ?: it.javaClass.simpleName}"
            }
        }
    }

    LaunchedEffect(service) {
        if (autoRefresh) refresh()
    }

    Column(
        Modifier
            .widthIn(min = 680.dp)
            .heightIn(max = 620.dp)
            .verticalScroll(rememberScrollState())
    ) {
        Text(
            "集合：$collectionRoot",
            fontSize = 10.5.sp,
            fontFamily = FontFamily.Monospace,
            color = DlgColors.secondary()
        )

        DialogSection("备份目录")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            OutlinedTextField(
                value = dirText,
                onValueChange = { dirText = it },
                modifier = Modifier.weight(1f),
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace)
            )
            DialogButton("选择目录…") {
                val picked = DialogPickers.directory("选择备份目录", dirText.ifBlank { null })
                if (picked != null) {
                    dirText = picked
                    refresh()
                }
            }
            DialogButton("刷新") { refresh() }
        }

        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            DialogButton("新建备份", primary = true, enabled = !busy) { newBackup() }
            DialogButton("完整性检查", enabled = !busy) { checkIntegrity() }
            DialogButton("恢复选中备份…", enabled = !busy && selectedPath != null) {
                confirming = true
            }
            if (busy) Text("处理中…", fontSize = 11.sp, color = DlgColors.secondary())
        }

        if (message.isNotBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(message, fontSize = 11.sp, color = DlgColors.secondary())
        }

        DialogSection("已有备份（${backups.size}）")
        DialogCard {
            if (backups.isEmpty()) {
                Text(
                    "还没有备份。点「新建备份」会在该目录下建 <集合名>_<yyyyMMdd_HHmmss>/。",
                    fontSize = 11.sp,
                    color = DlgColors.secondary()
                )
            } else {
                backups.forEach { info ->
                    val selected = info.path == selectedPath
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .background(
                                if (selected) MaterialTheme.colors.primary.copy(alpha = 0.10f) else Color.Transparent,
                                RoundedCornerShape(6.dp)
                            )
                            .clickable { selectedPath = if (selected) null else info.path }
                            .padding(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                formatTime(info.createdAt),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                "${info.fileCount} 个文件 · ${formatBytes(info.sizeBytes)}",
                                fontSize = 10.5.sp,
                                color = DlgColors.secondary()
                            )
                            Text(
                                info.path,
                                fontSize = 9.5.sp,
                                fontFamily = FontFamily.Monospace,
                                color = DlgColors.disabled(),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Text(
                            if (selected) "已选" else "选择",
                            fontSize = 10.5.sp,
                            color = if (selected) MaterialTheme.colors.primary else DlgColors.secondary()
                        )
                    }
                }
            }
        }

        if (confirming && selectedPath != null) {
            DialogSection("确认恢复")
            DialogCard(
                borderColor = MaterialTheme.colors.error.copy(alpha = 0.5f),
                background = DlgColors.warnBg()
            ) {
                Text(
                    "⚠ 恢复会覆盖当前集合！",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = DlgColors.warn()
                )
                Text(
                    "覆盖前会自动把当前状态备份到 <集合名>_before-restore/；\n" +
                        "如果备份本身校验不过，引擎会拒绝恢复、当前集合一个字节不动。",
                    fontSize = 10.5.sp,
                    color = DlgColors.secondary(),
                    lineHeight = 15.sp
                )
                Text(
                    "备份：$selectedPath",
                    fontSize = 10.sp,
                    fontFamily = FontFamily.Monospace,
                    color = DlgColors.secondary(),
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    DialogButton("确认覆盖并恢复", primary = true, enabled = !busy) { restore() }
                    DialogButton("取消", enabled = !busy) { confirming = false }
                }
            }
        }

        if (problems.isNotEmpty()) {
            DialogSection("完整性问题（${problems.size}）")
            DialogCard(borderColor = MaterialTheme.colors.error.copy(alpha = 0.45f)) {
                problems.take(40).forEach { line ->
                    Text("· $line", fontSize = 10.sp, color = DlgColors.secondary(), lineHeight = 14.sp)
                }
                if (problems.size > 40) {
                    Text("… 其余 ${problems.size - 40} 条未显示", fontSize = 10.sp, color = DlgColors.secondary())
                }
            }
        } else if (problems.isEmpty() && message.startsWith("完整性检查通过")) {
            DialogSection("完整性")
            DialogCard(borderColor = MaterialTheme.colors.primary.copy(alpha = 0.35f), background = DlgColors.okBg()) {
                Text("ElementInfo / contents / 历史 / repetitions / priority.sub / 注册表链 全部通过", fontSize = 10.5.sp)
            }
        }

        Spacer(Modifier.height(6.dp))
        Text(
            "备份 = 集合目录副本（排除 temp/、recover/）+ 同级 <集合名>.Kno + backup.json 元数据。",
            fontSize = 10.sp,
            color = DlgColors.secondary(),
            lineHeight = 14.sp
        )
    }
}

// ══════════════════════════════════════════════════════════════════════
//  显示小工具
// ══════════════════════════════════════════════════════════════════════

private fun defaultBackupDir(collectionRoot: String): String {
    val root = File(collectionRoot)
    val parent = root.parentFile ?: return File(root, "backups").path
    return File(parent, "backups").path
}

private val TIME_FMT: DateTimeFormatter =
    DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")

private fun formatTime(epochMs: Long): String =
    Instant.ofEpochMilli(epochMs).atZone(ZoneId.systemDefault()).format(TIME_FMT)

private fun formatBytes(bytes: Long): String {
    if (bytes < 1024) return "$bytes B"
    val kb = bytes / 1024.0
    if (kb < 1024) return String.format(Locale.ROOT, "%.1f KB", kb)
    val mb = kb / 1024.0
    if (mb < 1024) return String.format(Locale.ROOT, "%.2f MB", mb)
    return String.format(Locale.ROOT, "%.2f GB", mb / 1024.0)
}

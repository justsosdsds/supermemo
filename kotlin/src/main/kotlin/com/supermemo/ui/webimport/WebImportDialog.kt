package com.supermemo.ui.webimport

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
import androidx.compose.material.Checkbox
import androidx.compose.material.CheckboxDefaults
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
import com.supermemo.core.CollectionWriter
import com.supermemo.core.WebArticle
import com.supermemo.core.WebImportReport
import com.supermemo.engine.WebImportService
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * ═══════════════════════════════════════════════════════════════
 *  网页导入对话框（M 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 流程（与任务书、H 模块 ImportDialog 同一个原则：**必须先预览再写盘**）：
 *
 *   1. 一行一个 URL（也接受 `file:` / 本地路径 —— 测试和离线场景用）
 *   2. 选项：只取正文 / 建成 Topic（关掉 = Item）/ 父元素槽位
 *   3. 点「抓取预览」→ 每篇显示标题 + 字符数 + 前 500 字
 *   4. 勾选要保留的篇目 → 点「确认导入」才**真正写集合**
 *
 * 关键保证：
 *   · 预览阶段 `fetch()` 只读不写；抓不到只记在失败列表里，不抛异常。
 *   · 写盘走 `WebImportService.importFetched()`：写进去的就是**预览里看到的那些
 *     文章对象**（不重新抓取，不会出现「预览 A 写入 B」）。
 *   · 全部元素在**一个事务**里创建，任何一步失败整批回滚。
 *   · 改 URL 或选项会清空预览，逼用户重新确认（防呆）。
 */
@Composable
fun WebImportDialog(
    writer: CollectionWriter?,
    initialUrls: String = "",
    initialParentSlot: Int = 1,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("网页导入 · Web Import", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            WebImportDialogBody(
                writer = writer,
                initialUrls = initialUrls,
                initialParentSlot = initialParentSlot,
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

/** 对话框主体（独立成 composable，方便 demo / 嵌入 / 截图）。 */
@Composable
fun WebImportDialogBody(
    writer: CollectionWriter?,
    initialUrls: String = "",
    initialParentSlot: Int = 1,
    maxHeight: androidx.compose.ui.unit.Dp = 620.dp,
    autoPreview: Boolean = false,
    onStatus: (String) -> Unit = {}
) {
    val scope = rememberCoroutineScope()
    val importer = remember(writer) { writer?.let { WebImportService(it) } }

    var urlsText by remember { mutableStateOf(initialUrls) }
    var parentText by remember { mutableStateOf(initialParentSlot.toString()) }
    var extractMainText by remember { mutableStateOf(true) }
    var makeTopic by remember { mutableStateOf(true) }
    var downloadImages by remember { mutableStateOf(false) }

    var previews by remember { mutableStateOf<List<WebArticle>>(emptyList()) }
    var previewFailed by remember { mutableStateOf<List<String>>(emptyList()) }
    var deselected by remember { mutableStateOf<Set<String>>(emptySet()) }
    var previewKey by remember { mutableStateOf("") }
    var report by remember { mutableStateOf<WebImportReport?>(null) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }

    fun urls(): List<String> = urlsText.replace('\r', '\n').split('\n', ';', ' ')
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .distinct()

    /** 当前设置下的预览指纹：设置或 URL 变了，旧预览就不能用了 */
    fun key(): String = urls().joinToString("\n") + "|extract=$extractMainText"

    fun invalidatePreview() {
        previews = emptyList()
        previewFailed = emptyList()
        deselected = emptySet()
        previewKey = ""
        report = null
    }

    fun doPreview(auto: Boolean = false) {
        val urls = urls()
        if (writer == null || !writer.loaded) {
            message = "没有打开的集合（集合不可写）"
            return
        }
        if (urls.isEmpty()) {
            message = "请先填至少一个 URL（一行一个，也接受 file: / 本地路径）"
            return
        }
        val svc = importer ?: run { message = "没有可用的 WebImportService"; return }
        busy = true
        message = if (auto) "自动抓取预览…" else "抓取中（超时 15 秒/条）…"
        val extract = extractMainText
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                val ok = ArrayList<WebArticle>()
                val bad = ArrayList<String>()
                for (u in urls) {
                    val a = svc.fetch(u, extract)
                    if (a == null) bad += u else ok += a
                }
                ok to bad
            }
            busy = false
            previews = result.first
            previewFailed = result.second
            deselected = emptySet()
            previewKey = key()
            report = null
            message = when {
                previews.isEmpty() -> "抓取失败：${previewFailed.size} 个 URL 都没有内容（不会写盘）"
                previewFailed.isEmpty() -> "预览：${previews.size} 篇文章，确认后点「确认导入」"
                else -> "预览：${previews.size} 篇成功 / ${previewFailed.size} 篇失败（失败的不会写盘）"
            }
        }
    }

    fun doImport() {
        val svc = importer ?: run { message = "没有可用的 WebImportService"; return }
        if (writer == null || !writer.loaded) {
            message = "没有打开的集合（集合不可写）"
            return
        }
        if (previews.isEmpty() || previewKey != key()) {
            message = "请先点「抓取预览」并确认要导入的文章"
            return
        }
        val parent = parentText.trim().toIntOrNull() ?: 0
        val chosen = previews.filter { it.url !in deselected }
        if (chosen.isEmpty()) {
            message = "至少勾选一篇文章"
            return
        }
        busy = true
        message = "写入中…"
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    svc.importFetched(
                        parentSlot = parent,
                        articles = chosen,
                        makeTopic = makeTopic,
                        downloadImages = downloadImages,
                        failed = previewFailed,
                        requested = urls().size
                    )
                }
            }
            busy = false
            result.onSuccess { rep ->
                report = rep
                previews = emptyList()
                previewKey = ""
                message = if (rep.ok) {
                    "导入完成：新建 ${rep.created} 个元素" +
                        if (rep.failed.isNotEmpty()) "，${rep.failed.size} 个 URL 失败" else ""
                } else {
                    "导入失败（整批回滚）：${rep.messages.firstOrNull() ?: "未知错误"}"
                }
                onStatus(message)
            }.onFailure {
                message = "导入异常：${it.message ?: it.javaClass.simpleName}"
                onStatus(message)
            }
        }
    }

    if (autoPreview) {
        LaunchedEffect(Unit) { doPreview(auto = true) }
    }

    if (writer == null || !writer.loaded) {
        EmptyHint(
            "没有可写的集合。先在主窗口打开一个集合，再回来做网页导入。\n" +
                "（网页导入直接写 info/ElementInfo.dat + registry/Text.*，只读模式不可用）"
        )
        return
    }

    Column(
        Modifier
            .widthIn(min = 720.dp)
            .heightIn(max = maxHeight)
            .verticalScroll(rememberScrollState())
    ) {
        Text(
            "把网页正文建成集合元素。先抓取预览、勾选确认，再写盘；整个批次一个事务。",
            fontSize = 11.sp,
            color = AppTheme.colors.textSecondary
        )

        Section("网址（一行一个；也接受 file: / 本地路径）")
        OutlinedTextField(
            value = urlsText,
            onValueChange = { urlsText = it; invalidatePreview() },
            modifier = Modifier.fillMaxWidth().heightIn(min = 72.dp, max = 120.dp),
            textStyle = LocalTextStyle.current.copy(fontSize = 12.sp, fontFamily = FontFamily.Monospace),
            placeholder = {
                Text(
                    "https://example.com/article\nhttps://example.com/post/2",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textDisabled
                )
            }
        )
        Spacer(Modifier.height(4.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("${urls().size} 个网址", fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Ghost("清空") { urlsText = ""; invalidatePreview() }
        }

        Section("选项")
        OptionRow(
            label = "只取正文",
            hint = "去掉 script/style/nav/aside/header/footer 和广告块，正文取 <article> 或文字最多的块",
            checked = extractMainText
        ) { extractMainText = it; invalidatePreview() }
        OptionRow(
            label = "建成 Topic",
            hint = "关闭 = 每条网页建 Item（标题 = 网页标题，正文 = 清洗后的 HTML）",
            checked = makeTopic
        ) { makeTopic = it; invalidatePreview() }
        OptionRow(
            label = "下载图片",
            hint = "当前未实现：图片注册表写接口（registry/Image.*）不在 TxScope 里，<img> 原样保留",
            checked = downloadImages,
            enabled = false
        ) { downloadImages = it }

        Section("父元素")
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("槽位", fontSize = 12.sp, modifier = Modifier.width(36.dp))
            OutlinedTextField(
                value = parentText,
                onValueChange = { v -> parentText = v.filter { it.isDigit() }.take(5) },
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 12.sp),
                modifier = Modifier.width(100.dp)
            )
            Spacer(Modifier.width(10.dp))
            Text(
                "0 = 集合根元素（EXTEST 根是 1）",
                fontSize = 10.5.sp,
                color = AppTheme.colors.textSecondary
            )
        }

        Spacer(Modifier.height(Sp.m))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            PrimaryButton("抓取预览", enabled = !busy) { doPreview() }
            PrimaryButton("确认导入（${previews.count { it.url !in deselected }} 篇）",
                enabled = !busy && previews.isNotEmpty() && previewKey == key()) {
                doImport()
            }
            if (busy) Text("处理中…", fontSize = 11.sp, color = AppTheme.colors.warning)
        }

        if (message.isNotBlank()) {
            Spacer(Modifier.height(6.dp))
            Text(
                message,
                fontSize = 11.sp,
                color = if (report?.ok == true) AppTheme.colors.success
                else if (report != null) AppTheme.colors.danger
                else AppTheme.colors.textSecondary
            )
        }

        if (previews.isNotEmpty()) {
            Section("预览 · ${previews.size} 篇（取消勾选 = 不导入）")
            for ((i, a) in previews.withIndex()) {
                ArticlePreview(
                    article = a,
                    cleaned = extractMainText,
                    selected = a.url !in deselected,
                    onToggle = {
                        deselected = if (a.url in deselected) deselected - a.url else deselected + a.url
                    }
                )
                if (i != previews.lastIndex) Spacer(Modifier.height(Sp.s))
            }
        }

        if (previewFailed.isNotEmpty()) {
            Section("抓取失败（${previewFailed.size} 个，不会写盘）")
            Column(
                Modifier
                    .fillMaxWidth()
                    .background(AppTheme.colors.dangerBg, RoundedCornerShape(Rad.s))
                    .padding(Sp.s)
            ) {
                previewFailed.forEach { u ->
                    Text(
                        "· $u",
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = AppTheme.colors.danger
                    )
                }
            }
        }

        report?.let { r ->
            Section("结果")
            Column(
                Modifier
                    .fillMaxWidth()
                    .background(
                        if (r.ok) AppTheme.colors.successBg else AppTheme.colors.dangerBg,
                        RoundedCornerShape(Rad.s)
                    )
                    .padding(Sp.s)
            ) {
                Text(
                    if (r.ok) "成功：新建 ${r.created} 个元素" else "失败：整批已回滚，0 个元素创建",
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (r.ok) AppTheme.colors.success else AppTheme.colors.danger
                )
                Text(
                    "fetched=${r.fetched}  created=${r.created}  failed=${r.failed.size}",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.textSecondary
                )
                if (r.newSlots.isNotEmpty()) {
                    Text("新槽位：${r.newSlots.joinToString(", ")}", fontSize = 10.5.sp)
                }
                Spacer(Modifier.height(4.dp))
                r.messages.forEach { line ->
                    Text(
                        "· $line",
                        fontSize = 10.sp,
                        color = AppTheme.colors.textSecondary,
                        lineHeight = 14.sp
                    )
                }
            }
        }
    }
}

@Composable
private fun Section(text: String) {
    Spacer(Modifier.height(Sp.m))
    Text(
        text,
        fontSize = 10.5.sp,
        fontWeight = FontWeight.Bold,
        color = AppTheme.colors.textSecondary,
        modifier = Modifier.padding(bottom = 3.dp)
    )
}

@Composable
private fun OptionRow(
    label: String,
    hint: String,
    checked: Boolean,
    enabled: Boolean = true,
    onChange: (Boolean) -> Unit
) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(
            checked = checked,
            onCheckedChange = { onChange(it) },
            enabled = enabled,
            colors = CheckboxDefaults.colors(checkedColor = AppTheme.colors.primary)
        )
        Column(Modifier.weight(1f)) {
            Text(
                label,
                fontSize = 12.sp,
                color = if (enabled) AppTheme.colors.textPrimary else AppTheme.colors.textDisabled
            )
            Text(hint, fontSize = 10.sp, color = AppTheme.colors.textDisabled, lineHeight = 13.sp)
        }
    }
}

@Composable
private fun Ghost(text: String, onClick: () -> Unit) {
    TextButton(onClick = onClick, contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 6.dp)) {
        Text(text, fontSize = 11.sp, color = AppTheme.colors.primary)
    }
}

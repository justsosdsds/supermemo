package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import java.io.File
import java.util.Locale
import javax.imageio.ImageIO

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  文件浏览器（`uFileBrowser` 24h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uFileBrowser.pas` 的真实现面子：目录列表 + 盘符下拉 + 文件列表 +
 * 过滤器 + 隐藏文件开关 + 搜索 + 文本/图片/二进制预览 + Stretch 缩放 +
 * View/Edit（外部程序打开）+ Delete（先确认）+ Rename + 媒体播放。
 *
 * 本文件把**可确定的部分**做成纯模型（[FileBrowserModel]，可测、无 UI）：
 *   · 目录/文件列举、盘符枚举、过滤器（`*.txt;*.htm` 或 `All files`）；
 *   · 隐藏文件开关；
 *   · 预览类型识别（文本 / HTML / 图片 / 二进制），文本按 UTF-8→GBK 自动解码；
 *   · 图片宽高（走 JDK 的 ImageIO，不引第三方库）；
 *   · 递归搜索（限深度 + 条数）。
 * 不做（原版有、这里没有运行时支撑）：媒体播放（原版用 MCI）、
 * View/Edit 调外部程序（不同机器行为不可控）—— 界面上不放假按钮。
 *
 * 这个对话框给「导入/导出/备份」复用：导入对话框的「选择文件」也可以换成它。
 */
object FileBrowserModel {

    /** 文件预览类型 */
    enum class PreviewKind(val label: String) {
        TEXT("文本"), HTML("HTML"), IMAGE("图片"), BINARY("二进制"), EMPTY("空")
    }

    data class Entry(
        val file: File,
        val name: String,
        val isDir: Boolean,
        val size: Long,
        val modified: Long
    )

    data class Listing(
        val dir: File?,
        val dirs: List<Entry>,
        val files: List<Entry>,
        val error: String? = null
    )

    data class Preview(
        val kind: PreviewKind,
        val text: String,
        val note: String = "",
        val fileSize: Long = 0
    )

    /** 盘符（Windows）/ 挂载点（其它系统） */
    fun drives(): List<File> = File.listRoots()?.toList() ?: emptyList()

    /** `*.txt;*.htm` / `All files` → 小写扩展名列表（空 = 不过滤） */
    fun parseFilter(text: String): List<String> {
        val t = text.trim()
        if (t.isEmpty() || t.equals("all files", true) || t == "*.*" || t == "*") return emptyList()
        return t.split(';', ',').mapNotNull { part ->
            val p = part.trim().lowercase(Locale.ROOT)
            when {
                p.isEmpty() -> null
                p.startsWith("*.") -> p.removePrefix("*.")
                p.startsWith(".") -> p.removePrefix(".")
                p.contains('*') -> p.replace("*", "")
                else -> p
            }
        }.filter { it.isNotEmpty() }
    }

    fun matchesFilter(name: String, extensions: List<String>): Boolean {
        if (extensions.isEmpty()) return true
        val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        return extensions.any { it == ext }
    }

    fun list(dir: File?, filter: List<String>, showHidden: Boolean): Listing {
        if (dir == null || !dir.isDirectory) {
            return Listing(dir, emptyList(), emptyList(), "不是有效目录")
        }
        return runCatching {
            val all = dir.listFiles()?.toList() ?: emptyList()
            val visible = all.filter { f ->
                showHidden || !f.name.startsWith(".")
            }
            val dirs = visible.filter { it.isDirectory }
                .sortedBy { it.name.lowercase(Locale.ROOT) }
                .map { Entry(it, it.name, true, 0, it.lastModified()) }
            val files = visible.filter { it.isFile && matchesFilter(it.name, filter) }
                .sortedBy { it.name.lowercase(Locale.ROOT) }
                .map { Entry(it, it.name, false, it.length(), it.lastModified()) }
            Listing(dir, dirs, files)
        }.getOrElse { Listing(dir, emptyList(), emptyList(), it.message ?: "无法列出目录") }
    }

    /** 猜预览类型（扩展名优先，不读内容） */
    fun kindOf(file: File): PreviewKind {
        if (!file.isFile || file.length() == 0L) return PreviewKind.EMPTY
        return when (file.extension.lowercase(Locale.ROOT)) {
            "txt", "text", "md", "markdown", "csv", "tsv", "ini", "log", "json", "xml",
            "pas", "kt", "kts", "java", "js", "ts", "py", "c", "h", "cpp", "cs", "ps1",
            "bat", "cmd", "yml", "yaml", "toml", "gradle", "sql", "eml" -> PreviewKind.TEXT
            "htm", "html", "xhtml", "shtml" -> PreviewKind.HTML
            "png", "jpg", "jpeg", "gif", "bmp", "webp" -> PreviewKind.IMAGE
            else -> PreviewKind.BINARY
        }
    }

    /**
     * 预览：文本读前 [maxChars] 字符（UTF-8 → GBK 自动），图片读宽高，
     * 二进制只给大小/头几个字节的十六进制。
     */
    fun preview(file: File, maxChars: Int = 20_000): Preview {
        if (!file.isFile) return Preview(PreviewKind.EMPTY, "", "文件不存在")
        val size = file.length()
        return when (val kind = kindOf(file)) {
            PreviewKind.EMPTY -> Preview(kind, "", "空文件", size)
            PreviewKind.TEXT, PreviewKind.HTML -> {
                val bytes = runCatching { file.readBytes() }.getOrElse {
                    return Preview(kind, "", "读取失败：${it.message}", size)
                }
                val slice = if (bytes.size > 512 * 1024) bytes.copyOf(512 * 1024) else bytes
                val (text, enc, err) = TextImport.decode(slice, TextImport.Encoding.AUTO)
                if (err != null) return Preview(kind, "", err, size)
                val shown = if (text.length > maxChars) {
                    text.substring(0, maxChars) + "\n…（只显示前 $maxChars 字符）"
                } else text
                Preview(kind, shown, "编码：$enc", size)
            }
            PreviewKind.IMAGE -> {
                val dim = runCatching {
                    ImageIO.createImageInputStream(file)?.use { input ->
                        val readers = ImageIO.getImageReaders(input)
                        if (readers.hasNext()) {
                            val r = readers.next()
                            try {
                                r.input = input
                                "${r.getWidth(0)} × ${r.getHeight(0)}"
                            } finally {
                                r.dispose()
                            }
                        } else null
                    }
                }.getOrNull()
                Preview(kind, dim ?: "", if (dim == null) "ImageIO 解不出尺寸" else "尺寸 $dim", size)
            }
            PreviewKind.BINARY -> {
                val head = runCatching { file.inputStream().use { it.readNBytes(32) } }
                    .getOrDefault(ByteArray(0))
                val hex = head.joinToString(" ") { String.format(Locale.ROOT, "%02X", it) }
                Preview(kind, hex, "二进制，只显示前 ${head.size} 字节", size)
            }
        }
    }

    /** 递归搜索文件名（忽略大小写），限深度与条数。 */
    fun search(root: File, query: String, maxDepth: Int = 6, limit: Int = 500): List<File> {
        val q = query.trim().lowercase(Locale.ROOT)
        if (q.isEmpty() || !root.isDirectory) return emptyList()
        val out = ArrayList<File>()
        fun walk(dir: File, depth: Int) {
            if (depth > maxDepth || out.size >= limit) return
            val kids = runCatching { dir.listFiles()?.toList() }.getOrNull() ?: return
            for (f in kids.sortedBy { it.name.lowercase(Locale.ROOT) }) {
                if (out.size >= limit) return
                if (f.name.lowercase(Locale.ROOT).contains(q)) out.add(f)
                if (f.isDirectory && !f.name.startsWith(".")) walk(f, depth + 1)
            }
        }
        walk(root, 0)
        return out
    }

    fun humanSize(bytes: Long): String {
        if (bytes < 1024) return "$bytes B"
        val units = listOf("KB", "MB", "GB", "TB")
        var v = bytes.toDouble() / 1024.0
        var i = 0
        while (v >= 1024.0 && i < units.size - 1) { v /= 1024.0; i++ }
        return String.format(Locale.ROOT, "%.1f %s", v, units[i])
    }

    fun parentOf(dir: File?): File? {
        val d = dir ?: return null
        return runCatching { d.absoluteFile.parentFile }.getOrNull()
    }

    /** 路径栏分段（面包屑） */
    fun crumbs(dir: File?): List<File> {
        val out = ArrayList<File>()
        var cur = dir?.absoluteFile
        while (cur != null) {
            out.add(0, cur)
            cur = parentOf(cur)
        }
        return out
    }
}

/**
 * 通用文件浏览器对话框。
 *
 * @param mode `OPEN_FILE` / `OPEN_DIR` / `SAVE_FILE`
 */
enum class FileBrowserMode { OPEN_FILE, OPEN_DIR, SAVE_FILE }

@Composable
fun FileBrowserDialog(
    initialDir: String? = null,
    initialName: String = "",
    mode: FileBrowserMode = FileBrowserMode.OPEN_FILE,
    filterText: String = "All files",
    title: String = "文件浏览器",
    onPick: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var cwd by remember {
        mutableStateOf(
            initialDir?.let { File(it) }?.takeIf { it.isDirectory }
                ?: File(System.getProperty("user.home") ?: ".")
        )
    }
    var filter by remember { mutableStateOf(filterText) }
    var showHidden by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf(initialName) }
    var searchQuery by remember { mutableStateOf("") }
    var preview by remember { mutableStateOf<FileBrowserModel.Preview?>(null) }
    var selectedFile by remember { mutableStateOf<File?>(null) }
    var listing by remember { mutableStateOf(FileBrowserModel.list(cwd, emptyList(), false)) }
    var message by remember { mutableStateOf("") }

    fun refresh() {
        listing = FileBrowserModel.list(cwd, FileBrowserModel.parseFilter(filter), showHidden)
    }

    LaunchedEffect(cwd, filter, showHidden) { refresh() }

    fun choose() {
        when (mode) {
            FileBrowserMode.OPEN_DIR -> onPick(cwd.absolutePath)
            FileBrowserMode.OPEN_FILE -> {
                val f = selectedFile ?: return
                if (f.isFile) onPick(f.absolutePath) else { cwd = f; name = "" }
            }
            FileBrowserMode.SAVE_FILE -> {
                if (name.isBlank()) { message = "请输入文件名"; return }
                onPick(File(cwd, name).absolutePath)
            }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 900.dp).heightIn(max = 620.dp)) {
                // 盘符 + 路径栏
                Row(verticalAlignment = Alignment.CenterVertically) {
                    FileBrowserModel.drives().take(8).forEach { d ->
                        DialogChip(
                            d.path.removeSuffix("\\"),
                            selected = cwd.absolutePath.startsWith(d.absolutePath)
                        ) { cwd = d; selectedFile = null; name = "" }
                        Spacer(Modifier.width(3.dp))
                    }
                    DialogButton("上一层") {
                        FileBrowserModel.parentOf(cwd)?.let { cwd = it; selectedFile = null }
                    }
                    DialogButton("刷新") { refresh() }
                }
                Spacer(Modifier.height(4.dp))
                Text(
                    cwd.absolutePath,
                    fontSize = 10.5.sp,
                    fontFamily = FontFamily.Monospace,
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                // 过滤器 + 搜索 + 隐藏
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("过滤", fontSize = 10.5.sp, color = colors.textSecondary)
                    Spacer(Modifier.width(4.dp))
                    DialogDraftInput(filter, Modifier.width(150.dp)) { filter = it }
                    Spacer(Modifier.width(10.dp))
                    Text("搜索", fontSize = 10.5.sp, color = colors.textSecondary)
                    Spacer(Modifier.width(4.dp))
                    DialogDraftInput(searchQuery, Modifier.width(140.dp)) { searchQuery = it }
                    DialogButton("搜当前目录") {
                        val hits = FileBrowserModel.search(cwd, searchQuery)
                        message = "找到 ${hits.size} 个匹配项" +
                            (hits.firstOrNull()?.let { "，第一个：${it.absolutePath}" } ?: "")
                    }
                    Spacer(Modifier.width(10.dp))
                    DialogSwitchRow("显示隐藏", "", showHidden) { showHidden = it }
                }

                Row(Modifier.fillMaxWidth().weight(1f).heightIn(min = 300.dp)) {
                    // 目录 + 文件
                    Column(Modifier.weight(1.3f).fillMaxHeight().verticalScroll(rememberScrollState())) {
                        listing.error?.let {
                            Text("读取失败：$it", fontSize = 10.5.sp, color = colors.danger)
                        }
                        listing.dirs.forEach { e ->
                            Row(
                                Modifier.fillMaxWidth().clickable { cwd = e.file; selectedFile = null }
                                    .padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("📁", fontSize = 11.sp, modifier = Modifier.width(18.dp))
                                Text(e.name, fontSize = 11.5.sp)
                            }
                        }
                        listing.files.forEach { e ->
                            val on = selectedFile?.absolutePath == e.file.absolutePath
                            Row(
                                Modifier.fillMaxWidth()
                                    .background(
                                        if (on) colors.primaryBg else colors.surface,
                                        RoundedCornerShape(3.dp)
                                    )
                                    .clickable {
                                        selectedFile = e.file
                                        name = e.name
                                        preview = FileBrowserModel.preview(e.file)
                                    }
                                    .padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    kindGlyph(FileBrowserModel.kindOf(e.file)),
                                    fontSize = 10.5.sp, modifier = Modifier.width(18.dp),
                                    color = colors.textSecondary
                                )
                                Text(
                                    e.name, fontSize = 11.5.sp,
                                    modifier = Modifier.weight(1f),
                                    maxLines = 1, overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    FileBrowserModel.humanSize(e.size),
                                    fontSize = 9.5.sp, color = colors.textSecondary,
                                    modifier = Modifier.width(72.dp)
                                )
                            }
                        }
                        if (listing.dirs.isEmpty() && listing.files.isEmpty() && listing.error == null) {
                            Text("（没有匹配的目录或文件）", fontSize = 10.5.sp, color = colors.textSecondary)
                        }
                    }
                    Spacer(Modifier.width(8.dp))
                    // 预览
                    Column(Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState())) {
                        Text("预览", fontSize = 10.5.sp, fontWeight = FontWeight.Bold,
                            color = colors.textSecondary)
                        val p = preview
                        if (p == null) {
                            Text("点一个文件看预览", fontSize = 10.5.sp, color = colors.textSecondary)
                        } else {
                            Text("${p.kind.label} · ${FileBrowserModel.humanSize(p.fileSize)} ${p.note}",
                                fontSize = 9.5.sp, color = colors.textSecondary)
                            Box(
                                Modifier.fillMaxWidth().heightIn(min = 160.dp, max = 300.dp)
                                    .background(colors.surfaceAlt, RoundedCornerShape(4.dp))
                                    .padding(6.dp)
                            ) {
                                Text(
                                    if (p.text.isBlank() && p.kind != FileBrowserModel.PreviewKind.IMAGE)
                                        "（无文本内容）" else p.text,
                                    fontSize = 10.sp,
                                    fontFamily = FontFamily.Monospace,
                                    lineHeight = 13.sp
                                )
                            }
                        }
                    }
                }

                Spacer(Modifier.height(4.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("文件名", fontSize = 10.5.sp, color = colors.textSecondary)
                    Spacer(Modifier.width(4.dp))
                    DialogDraftInput(name, Modifier.width(240.dp)) { name = it }
                    Spacer(Modifier.weight(1f))
                    if (message.isNotBlank()) {
                        Text(message, fontSize = 10.sp, color = colors.textSecondary, maxLines = 1)
                    }
                }
            }
        },
        confirmButton = {
            Row {
                TextButton(onClick = { choose() }) {
                    Text(
                        when (mode) {
                            FileBrowserMode.OPEN_DIR -> "选择此目录"
                            FileBrowserMode.SAVE_FILE -> "保存到此"
                            FileBrowserMode.OPEN_FILE -> "打开"
                        },
                        color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium
                    )
                }
                TextButton(onClick = onDismiss) { Text("取消") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
private fun DialogDraftInput(
    value: String,
    modifier: Modifier,
    onChange: (String) -> Unit
) {
    val colors = AppTheme.colors
    Box(
        modifier.height(26.dp)
            .background(colors.surfaceAlt, RoundedCornerShape(4.dp))
            .border(1.dp, colors.border, RoundedCornerShape(4.dp))
            .padding(horizontal = 5.dp, vertical = 4.dp),
        contentAlignment = Alignment.CenterStart
    ) {
        BasicTextField(
            value = value,
            onValueChange = onChange,
            singleLine = true,
            textStyle = TextStyle(
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace,
                color = colors.textPrimary
            )
        )
    }
}

private fun kindGlyph(kind: FileBrowserModel.PreviewKind): String = when (kind) {
    FileBrowserModel.PreviewKind.TEXT -> "T"
    FileBrowserModel.PreviewKind.HTML -> "H"
    FileBrowserModel.PreviewKind.IMAGE -> "I"
    FileBrowserModel.PreviewKind.BINARY -> "B"
    FileBrowserModel.PreviewKind.EMPTY -> "·"
}

/** 过滤器的常见预设（给调用方用） */
object FileFilters {
    const val ALL = "All files"
    const val TEXT = "*.txt;*.text;*.md"
    const val HTML = "*.htm;*.html;*.xhtml"
    const val IMAGE = "*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.webp"
    const val EMAIL = "*.eml;*.txt"
    const val BACKUP = "*.zip;*.7z"
}

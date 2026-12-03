package com.supermemo.ui.tools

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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import java.awt.RenderingHints
import java.awt.image.BufferedImage
import java.io.File
import java.util.Locale
import javax.imageio.IIOImage
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  图片工具：缩放/裁剪（`uImgScaler`）、图片下载/本地化（`uImgDown`）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uImgScaler.pas`：Scale/Quality/Size 三个滑块 + Left/Right/Top/Bottom
 * 四条裁剪边（百分比，0/100 = 整幅）+ Original/OK/Cancel，OK 按当前裁剪与缩放
 * 重采样并写回元素图片文件（JPEG 走 CompressionQuality）。
 *
 * 原版 `uImgDown.pas`：列元素正文里的 `<img src>`，可插入本地图片；Localize
 * 真的下载 URL（urlmon）/复制作本地文件，走 smmedia.AddMedia(mkImage) 进
 * Image 注册表；Delete 删条目并删集合媒体；重命名改落盘文件名。
 *
 * ── 本工程的诚实边界 ───────────────────────────────────────────────────────
 *   · 缩放/裁剪/另存：**全部真做**（JDK ImageIO + Graphics2D，无第三方库），
 *     支持 PNG/JPG/BMP/GIF 读出，按扩展名写 PNG/JPG/BMP。
 *   · 图片文件定位：原版靠 `smimage.ImgFindTarget` 从组件找到 Image 注册表成员
 *     再定位 `elements\<fileSlot>.<ext>`。这段注册表→文件槽位链路本工程未移植，
 *     所以对话框让用户**直接选图片文件**（默认目录 = 集合的 elements/），
 *     不猜。
 *   · 下载：用 `java.net.URL`（不引第三方）；失败如实报错，绝不假装下载成功。
 *   · Image 注册表登记：当前引擎没有 `smmedia.AddMedia` 的 Kotlin 对应物，
 *     本地化只**复制文件到 elements/ 下**，并在结果里说明「未登记到 Image 注册表」。
 */
object ImageSizeEngine {

    /** 裁剪边：可见区域的百分比边界（0/100 = 整幅） */
    data class Crop(
        val leftPercent: Double = 0.0,
        val rightPercent: Double = 100.0,
        val topPercent: Double = 0.0,
        val bottomPercent: Double = 100.0
    ) {
        fun normalize(): Crop = Crop(
            leftPercent.coerceIn(0.0, 100.0),
            rightPercent.coerceIn(0.0, 100.0),
            topPercent.coerceIn(0.0, 100.0),
            bottomPercent.coerceIn(0.0, 100.0)
        )

        fun rect(srcWidth: Int, srcHeight: Int): Rect {
            val c = normalize()
            val l = (c.leftPercent / 100.0 * srcWidth).roundToInt().coerceIn(0, srcWidth - 1)
            val r = (c.rightPercent / 100.0 * srcWidth).roundToInt().coerceIn(l + 1, srcWidth)
            val t = (c.topPercent / 100.0 * srcHeight).roundToInt().coerceIn(0, srcHeight - 1)
            val b = (c.bottomPercent / 100.0 * srcHeight).roundToInt().coerceIn(t + 1, srcHeight)
            return Rect(l, t, r - l, b - t)
        }

        fun validate(): String? {
            val c = normalize()
            if (c.rightPercent <= c.leftPercent) return "裁剪：右边界必须大于左边界"
            if (c.bottomPercent <= c.topPercent) return "裁剪：下边界必须大于上边界"
            return null
        }
    }

    data class Rect(val x: Int, val y: Int, val width: Int, val height: Int)

    data class Plan(
        val crop: Crop = Crop(),
        val scalePercent: Int = 100,
        val qualityPercent: Int = 100
    ) {
        fun validate(): String? {
            crop.validate()?.let { return it }
            if (scalePercent < 1 || scalePercent > 400) return "缩放必须在 1%..400%"
            if (qualityPercent < 1 || qualityPercent > 100) return "质量必须在 1%..100%"
            return null
        }

        /** 目标尺寸（裁剪后的像素 × 缩放百分比） */
        fun targetSize(srcWidth: Int, srcHeight: Int): Pair<Int, Int> {
            val r = crop.rect(srcWidth, srcHeight)
            val w = (r.width * scalePercent / 100.0).roundToInt().coerceAtLeast(1)
            val h = (r.height * scalePercent / 100.0).roundToInt().coerceAtLeast(1)
            return w to h
        }
    }

    fun load(file: File): BufferedImage? =
        runCatching { ImageIO.read(file) }.getOrNull()

    /** 先按裁剪矩形取子图，再用双三次插值缩放到目标尺寸。 */
    fun render(src: BufferedImage, plan: Plan): BufferedImage {
        val r = plan.crop.rect(src.width, src.height)
        val cropped = src.getSubimage(r.x, r.y, r.width, r.height)
        val (tw, th) = plan.targetSize(src.width, src.height)
        val dst = BufferedImage(tw, th, BufferedImage.TYPE_INT_RGB)
        val g = dst.createGraphics()
        try {
            g.setRenderingHint(
                RenderingHints.KEY_INTERPOLATION,
                RenderingHints.VALUE_INTERPOLATION_BICUBIC
            )
            g.setRenderingHint(RenderingHints.KEY_RENDERING, RenderingHints.VALUE_RENDER_QUALITY)
            g.drawImage(cropped, 0, 0, tw, th, null)
        } finally {
            g.dispose()
        }
        return dst
    }

    /**
     * 保存图片。按扩展名选编码：png / jpg(jpeg) / bmp。
     * JPEG 质量按 [Plan.qualityPercent]（对应原版 Quality 滑块）。
     * @return null = 成功；否则错误文本
     */
    fun save(image: BufferedImage, file: File, qualityPercent: Int): String? {
        return runCatching {
        file.parentFile?.mkdirs()
        val fmt = when (file.extension.lowercase(Locale.ROOT)) {
            "jpg", "jpeg" -> "jpeg"
            "png" -> "png"
            "bmp" -> "bmp"
            else -> return "不支持的输出格式 .${file.extension}（支持 png/jpg/bmp）"
        }
        if (fmt == "jpeg") {
            val writers = ImageIO.getImageWritersByFormatName("jpeg")
            if (!writers.hasNext()) return "JVM 没有 JPEG 编码器"
            val w = writers.next()
            try {
                ImageIO.createImageOutputStream(file)?.use { out ->
                    w.output = out
                    val param = w.defaultWriteParam
                    param.compressionMode = ImageWriteParam.MODE_EXPLICIT
                    param.compressionQuality = (qualityPercent.coerceIn(1, 100)) / 100f
                    w.write(null, IIOImage(image, null, null), param)
                } ?: return "无法创建输出流：${file.path}"
            } finally {
                w.dispose()
            }
        } else {
            if (!ImageIO.write(image, fmt, file)) return "没有 $fmt 编码器"
        }
            null
        }.getOrElse { it.message ?: it.javaClass.simpleName }
    }

    /** 一步到位：读 → 裁剪/缩放 → 写。 */
    fun process(srcFile: File, dstFile: File, plan: Plan): String? {
        plan.validate()?.let { return it }
        val src = load(srcFile) ?: return "读不出图片：${srcFile.path}"
        val out = render(src, plan)
        return save(out, dstFile, plan.qualityPercent)
    }
}

object ImageDownModel {

    data class Ref(
        val url: String,
        val name: String,
        val isLocal: Boolean,
        val checked: Boolean = true,
        val status: String = "待处理",
        val localPath: String = ""
    )

    private val imgSrc = Regex(
        """<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["']""",
        RegexOption.IGNORE_CASE
    )

    /** 从正文 HTML 里抽 `<img src>`（去重、保序）。 */
    fun refsFromHtml(html: String): List<Ref> {
        val seen = HashSet<String>()
        val out = ArrayList<Ref>()
        for (m in imgSrc.findAll(html)) {
            val url = m.groupValues[1].trim()
            if (url.isEmpty() || !seen.add(url)) continue
            out.add(
                Ref(
                    url = url,
                    name = targetName(url),
                    isLocal = isLocalPath(url)
                )
            )
        }
        return out
    }

    fun isLocalPath(s: String): Boolean =
        s.startsWith("file:", true) || s.startsWith("\\\\") ||
            (s.length > 2 && s[1] == ':' && (s[2] == '\\' || s[2] == '/')) ||
            (!s.contains("://") && !s.startsWith("//") && !s.startsWith("http", true))

    fun targetName(url: String): String {
        val clean = url.substringBefore('?').substringBefore('#')
        val last = clean.substringAfterLast('/').substringAfterLast('\\')
        val name = last.ifBlank { "image_" + Math.abs(url.hashCode()) }
        // 去掉 Windows 不允许的字符
        return name.replace(Regex("[\\\\/:*?\"<>|]"), "_").take(120)
    }

    fun localFileOf(url: String): File? {
        val p = when {
            url.startsWith("file:", true) -> runCatching {
                File(java.net.URI(url))
            }.getOrNull()
            else -> File(url)
        }
        return p?.takeIf { it.isFile }
    }

    /**
     * 下载一个 URL 到目标文件。
     * @return null = 成功；否则错误文本
     */
    fun download(url: String, dest: File, timeoutMs: Int = 15_000): String? {
        return runCatching {
        val conn = java.net.URL(url).openConnection()
        conn.connectTimeout = timeoutMs
        conn.readTimeout = timeoutMs
        conn.setRequestProperty("User-Agent", "SuperMemo19-Kotlin/0.1")
        conn.getInputStream().use { input ->
            dest.parentFile?.mkdirs()
            dest.outputStream().use { out -> input.copyTo(out) }
        }
            if (!dest.isFile || dest.length() == 0L) return "下载到 0 字节：$url"
            null
        }.getOrElse { "下载失败（${it.javaClass.simpleName}）：${it.message}" }
    }

    data class LocalizeResult(
        val copied: Int,
        val failed: Int,
        val files: List<String>,
        val messages: List<String>,
        val registryNote: String = "已复制到 elements/；未登记到 Image 注册表（引擎暂无 AddMedia 的 Kotlin 对应物）"
    )

    /**
     * 把选中的图片复制/下载进集合的 `elements/`。
     *
     * @param root 集合根目录
     * @param refs 选中的条目
     * @param rename 每条的落盘文件名（默认 = name）
     */
    fun localize(
        root: String,
        refs: List<Ref>,
        rename: Map<String, String> = emptyMap(),
        downloader: (String, File) -> String? = { u, f -> download(u, f) }
    ): LocalizeResult {
        val dir = File(root, "elements")
        if (!dir.isDirectory && !dir.mkdirs()) {
            return LocalizeResult(0, refs.size, emptyList(), listOf("无法创建 elements 目录"))
        }
        val files = ArrayList<String>()
        val messages = ArrayList<String>()
        var copied = 0
        var failed = 0
        for (ref in refs) {
            val name = rename[ref.url]?.takeIf { it.isNotBlank() } ?: ref.name
            val dest = File(dir, name)
            val err: String? = if (ref.isLocal) {
                val src = localFileOf(ref.url)
                if (src == null) "本地文件不存在：${ref.url}"
                else if (src.absolutePath == dest.absolutePath) null
                else runCatching {
                    src.copyTo(dest, overwrite = true); null
                }.getOrElse { it.message }
            } else {
                if (!ref.url.startsWith("http://", true) && !ref.url.startsWith("https://", true)) {
                    "不支持的协议：${ref.url}"
                } else downloader(ref.url, dest)
            }
            if (err == null) { copied++; files.add(dest.path) } else {
                failed++; messages.add("${ref.url} → $err")
            }
        }
        return LocalizeResult(copied, failed, files, messages)
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框：图片缩放 / 裁剪
// ══════════════════════════════════════════════════════════════════════════

@Composable
fun ImageScalerDialog(
    initialFile: String? = null,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var path by remember { mutableStateOf(initialFile ?: "") }
    var left by remember { mutableStateOf("0") }
    var right by remember { mutableStateOf("100") }
    var top by remember { mutableStateOf("0") }
    var bottom by remember { mutableStateOf("100") }
    var scale by remember { mutableStateOf("100") }
    var quality by remember { mutableStateOf("100") }
    var message by remember { mutableStateOf("") }

    val srcFile = path.takeIf { it.isNotBlank() }?.let { File(it) }
    val image = remember(srcFile) { srcFile?.let { ImageSizeEngine.load(it) } }
    val plan = runCatching {
        ImageSizeEngine.Plan(
            crop = ImageSizeEngine.Crop(
                left.toDoubleOrNull() ?: 0.0,
                right.toDoubleOrNull() ?: 100.0,
                top.toDoubleOrNull() ?: 0.0,
                bottom.toDoubleOrNull() ?: 100.0
            ),
            scalePercent = scale.toIntOrNull() ?: 100,
            qualityPercent = quality.toIntOrNull() ?: 100
        )
    }.getOrNull()
    val planError = plan?.validate()

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("图片缩放 · Image Scaling", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 640.dp).heightIn(max = 540.dp)
                .verticalScroll(rememberScrollState())) {
                DialogCaption(
                    "原版 uImgScaler：四条裁剪边按百分比（0/100 = 整幅），再加 Scale/Quality。" +
                        "OK 会按当前参数重采样并写回；本对话框默认「另存为」，也可覆盖原文件。"
                )
                DialogSection("图片")
                Row(verticalAlignment = Alignment.CenterVertically) {
                    DialogButton("选择图片…") {
                        DialogPickers.file("选择图片", listOf("png", "jpg", "jpeg", "bmp", "gif"))?.let {
                            path = it; message = ""
                        }
                    }
                    Spacer(Modifier.width(8.dp))
                    Text(
                        srcFile?.name ?: "（未选择）",
                        fontSize = 11.sp, color = colors.textSecondary,
                        maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.width(260.dp)
                    )
                }
                if (srcFile != null) {
                    if (image == null) {
                        Text("读不出这张图片（格式不支持或文件损坏）", fontSize = 11.sp, color = colors.danger)
                    } else {
                        Text(
                            "原始尺寸 ${image.width} × ${image.height}",
                            fontSize = 11.sp, color = colors.textSecondary
                        )
                        plan?.let { p ->
                            val (w, h) = p.targetSize(image.width, image.height)
                            val cropped = p.crop.rect(image.width, image.height)
                            val croppedText = cropped.width.toString() + "×" + cropped.height
                            Text(
                                "裁剪后 " + croppedText + " → 目标 " + w + " × " + h +
                                    "（缩放 " + p.scalePercent + "%）",
                                fontSize = 11.sp, color = colors.primary
                            )
                        }
                    }
                }

                DialogSection("裁剪（百分比）")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumField("左", left) { left = it }
                    NumField("右", right) { right = it }
                    NumField("上", top) { top = it }
                    NumField("下", bottom) { bottom = it }
                }
                DialogSection("缩放 / 质量")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    NumField("Scale %", scale) { scale = it }
                    NumField("Quality %", quality) { quality = it }
                    DialogButton("Original") {
                        left = "0"; right = "100"; top = "0"; bottom = "100"
                        scale = "100"; quality = "100"
                    }
                }
                planError?.let { Text(it, fontSize = 10.5.sp, color = colors.danger) }

                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    DialogButton("另存为…", primary = true,
                        enabled = srcFile != null && image != null && planError == null
                    ) {
                        val src = srcFile ?: return@DialogButton
                        val dst = DialogPickers.saveFile(
                            "另存缩放后的图片",
                            "${src.nameWithoutExtension}_scaled.png",
                            listOf("png", "jpg", "bmp")
                        ) ?: return@DialogButton
                        val err = ImageSizeEngine.process(src, File(dst), plan!!)
                        message = if (err == null) "已保存：$dst" else "失败：$err"
                        onStatus(message)
                    }
                    DialogButton("覆盖原文件",
                        enabled = srcFile != null && image != null && planError == null
                    ) {
                        val src = srcFile ?: return@DialogButton
                        val err = ImageSizeEngine.process(src, src, plan!!)
                        message = if (err == null) "已覆盖：${src.path}" else "失败：$err"
                        onStatus(message)
                    }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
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

@Composable
private fun NumField(label: String, value: String, onChange: (String) -> Unit) {
    Column {
        Text(label, fontSize = 10.sp, color = DlgColors.secondary())
        DialogDraft("0", value, Modifier.width(64.dp)) {
            onChange(it.filter { c -> c.isDigit() || c == '.' }.take(6))
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框：图片下载 / 本地化
// ══════════════════════════════════════════════════════════════════════════

@Composable
fun ImageDownDialog(
    collectionRoot: String?,
    initialHtml: String = "",
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var refs by remember(initialHtml) { mutableStateOf(ImageDownModel.refsFromHtml(initialHtml)) }
    var message by remember { mutableStateOf("") }
    var html by remember { mutableStateOf(initialHtml) }
    var showSource by remember { mutableStateOf(false) }

    fun localize(selectedOnly: Boolean) {
        val root = collectionRoot
        if (root.isNullOrBlank()) { message = "没有打开的集合"; return }
        val list = if (selectedOnly) refs.filter { it.checked } else refs
        if (list.isEmpty()) { message = "没有选中的图片"; return }
        val r = ImageDownModel.localize(root, list)
        message = "复制 ${r.copied} 个，失败 ${r.failed} 个。" + r.registryNote +
            if (r.messages.isNotEmpty()) "；" + r.messages.first() else ""
        onStatus(message)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("图片下载 · Download Images", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 720.dp).heightIn(max = 560.dp)
                .verticalScroll(rememberScrollState())) {
                DialogCaption(
                    "原版 uImgDown：列元素正文里的 <img src>，Insert 加本地文件，Localize 下载/复制进集合 " +
                        "(smmedia.AddMedia)，Delete 删集合媒体。本工程下载走 JDK URL；复制到 elements/，" +
                        "不登记 Image 注册表（引擎暂无对应接口）。"
                )
                DialogSection("来源")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("从正文重新提取") {
                        refs = ImageDownModel.refsFromHtml(html)
                        message = "从正文提取到 ${refs.size} 个 <img src>"
                    }
                    DialogButton("插入本地图片…") {
                        val picked = DialogPickers.files(
                            "插入本地图片", listOf("png", "jpg", "jpeg", "bmp", "gif", "webp")
                        )
                        if (picked.isNotEmpty()) {
                            refs = refs + picked.map {
                                ImageDownModel.Ref(
                                    url = it,
                                    name = ImageDownModel.targetName(it),
                                    isLocal = true,
                                    localPath = it
                                )
                            }
                            message = "已加入 ${picked.size} 个本地图片"
                        }
                    }
                    DialogButton(if (showSource) "隐藏正文" else "粘贴正文…") { showSource = !showSource }
                }
                if (showSource) {
                    DialogDraft("把正文 HTML 粘贴到这里，再点「从正文重新提取」", html,
                        Modifier.fillMaxWidth().heightIn(min = 40.dp)) { html = it }
                }

                DialogSection("条目（${refs.size}）")
                if (refs.isEmpty()) {
                    Text("没有图片引用。可以从正文提取，或插入本地图片。", fontSize = 11.sp,
                        color = colors.textSecondary)
                } else {
                    refs.forEachIndexed { i, r ->
                        Row(
                            Modifier.fillMaxWidth().padding(vertical = 1.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            DialogChip(if (r.checked) "☑" else "☐", selected = r.checked) {
                                refs = refs.toMutableList().also { it[i] = r.copy(checked = !r.checked) }
                            }
                            Text(
                                if (r.isLocal) "本地" else "远程",
                                fontSize = 9.5.sp, color = colors.textSecondary,
                                modifier = Modifier.width(30.dp)
                            )
                            Text(
                                r.url, fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                                maxLines = 1, overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    DialogButton("全部选中") {
                        refs = refs.map { it.copy(checked = true) }
                    }
                    DialogButton("全不选") { refs = refs.map { it.copy(checked = false) } }
                    DialogButton("本地化选中", primary = true,
                        enabled = collectionRoot != null && refs.any { it.checked }
                    ) { localize(true) }
                    DialogButton("本地化全部", enabled = collectionRoot != null && refs.isNotEmpty()) {
                        localize(false)
                    }
                    DialogButton("清空列表") { refs = emptyList() }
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

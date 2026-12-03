package com.supermemo.ui.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Icon
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection
import com.supermemo.reader.ReaderImage
import com.supermemo.reader.ReaderImages
import com.supermemo.reader.ReaderView
import com.supermemo.reader.ReadPoint
import com.supermemo.reader.ReadPointCodec
import com.supermemo.reader.SourceLocation
import com.supermemo.reader.SourceLocator
import com.supermemo.reader.parseHtmlDoc
import com.supermemo.reader.saveReadPoint
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import java.io.File
import java.net.URI

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  阅读器界面（N 模块）—— 阅读 / 所见即所得编辑 / 图片 / 阅读点 / 来源定位
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 这是「把三件事接到一起」的那一层，`reader/` 里的纯逻辑不碰 UI：
 *   · **编辑**：切到「编辑」后正文变成块级所见即所得（[ReaderView] `editable = true`），
 *     400ms 防抖 + Ctrl+S 保存，经 [ReaderCallbacks.onBodyEdited] 交给调用方 `putBody`。
 *   · **图片**：[ReaderImages.load] 读 `registry/Image.mem` + `elements/<slot>.<ext>`，
 *     显示在正文下方；解不出的显示占位 + 原因。
 *   · **阅读点**：打开时 [ReadPointCodec.readFromDisk] 恢复；滚动/选区变化后
 *     回调 → [saveReadPoint]（`TxScope2.putReadPoint`，两阶段提交）。
 *   · **来源定位**：选区变化时 [SourceLocator.locate] 给出「第几块 / 块内位置 /
 *     HTML 下标 / 协议偏移 / 链接」；标题栏下方显示，网页导入的元素还显示来源 URL
 *     （[SourceLocator.sourceLinks]，读 `registry/reference.dat`）。
 *   · **链接**：普通点击 → [ReaderCallbacks.onLinkClicked]（原地显示目标）；
 *     **Ctrl+点击 → 系统浏览器打开**（http/https/mailto）。
 *
 * 集成方式（C 模块的 `ReaderHost` 只要改成调这个函数）：
 * ```
 * ReaderPane(html = controller.bodyHtml, slot = controller.currentSlot,
 *            collectionRoot = File(controller.collectionPath!!), writer = controller.writer,
 *            callbacks = rememberReaderCallbacks(controller), title = controller.element?.title ?: "")
 * ```
 */
@Composable
fun ReaderPane(
    html: String,
    modifier: Modifier = Modifier,
    slot: Int = 0,
    collectionRoot: File? = null,
    writer: CollectionWriter? = null,
    callbacks: ReaderCallbacks,
    startEditable: Boolean = false,
    title: String = "",
    subtitle: String = "",
    fontSize: TextUnit = 16.sp,
    lineHeight: TextUnit = 27.sp,
    fontFamily: FontFamily = FontFamily.Serif,
    contentPadding: PaddingValues = PaddingValues(start = Sp.xl, end = Sp.xl, top = Sp.s, bottom = Sp.xl)
) {
    var editable by remember { mutableStateOf(startEditable) }
    var images by remember { mutableStateOf<List<ReaderImage>>(emptyList()) }
    var readPoint by remember { mutableStateOf<ReadPoint?>(null) }
    var status by remember { mutableStateOf("") }
    var linkTarget by remember { mutableStateOf("") }
    var sourceLinks by remember { mutableStateOf<List<String>>(emptyList()) }
    var location by remember { mutableStateOf<SourceLocation?>(null) }
    var selectionText by remember { mutableStateOf("") }

    val latestHtml by rememberUpdatedState(html)

    // 读图片组件 / 阅读点 / 来源链接（换元素时重读；编辑保存回显不该重读，故 key 用 slot+root）
    LaunchedEffect(collectionRoot, slot) {
        val root = collectionRoot
        if (root != null && slot > 0) {
            images = runCatching { ReaderImages.load(root, slot) }.getOrDefault(emptyList())
            readPoint = runCatching { ReadPointCodec.readFromDisk(root, slot) }.getOrNull()
            sourceLinks = runCatching { SourceLocator.sourceLinks(root, slot) }.getOrDefault(emptyList())
            val rp = readPoint
            status = if (rp != null && rp.isSet) {
                "阅读点已恢复：start=${rp.start} len=${rp.length} scroll=${rp.scrollTop}"
            } else {
                "没有阅读点（滚到底部 / 选中文字后会自动记录）"
            }
        }
    }

    fun persistReadPoint(rp: ReadPoint) {
        readPoint = rp
        val w = writer
        status = if (w != null && slot > 0) {
            val ok = saveReadPoint(w, slot, rp)
            if (ok) "阅读点已保存 · start=${rp.start} len=${rp.length} scroll=${rp.scrollTop}"
            else "阅读点写盘失败（元素没有组件组？）"
        } else {
            "阅读点（未接写入）· start=${rp.start} len=${rp.length} scroll=${rp.scrollTop}"
        }
    }

    fun openExternal(href: String): Boolean {
        val h = href.trim()
        val ok = h.startsWith("http://", true) || h.startsWith("https://", true) || h.startsWith("mailto:", true)
        if (!ok) return false
        return runCatching {
            if (java.awt.Desktop.isDesktopSupported()) {
                java.awt.Desktop.getDesktop().browse(URI(h)); true
            } else false
        }.getOrDefault(false)
    }

    val wrapped = remember(callbacks) {
        object : ReaderCallbacks {
            override fun onSelectionChanged(sel: Selection?) {
                callbacks.onSelectionChanged(sel)
                if (sel == null) {
                    selectionText = ""
                    location = null
                } else {
                    selectionText = sel.text
                    location = runCatching {
                        SourceLocator.locate(parseHtmlDoc(latestHtml), sel.startChar, sel.endChar)
                    }.getOrNull()
                }
            }

            override fun onLinkClicked(href: String) {
                linkTarget = href
                callbacks.onLinkClicked(href)
            }

            override fun onBodyEdited(newBody: String) {
                callbacks.onBodyEdited(newBody)
            }
        }
    }

    Column(modifier.fillMaxSize().background(AppTheme.colors.surface)) {
        // ── 标题条 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.l, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f)) {
                Text(
                    title.ifBlank { "（无标题）" },
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = AppTheme.colors.textPrimary,
                    maxLines = 1
                )
                val sub = buildString {
                    if (slot > 0) append("槽位 #$slot")
                    if (subtitle.isNotBlank()) { if (isNotEmpty()) append(" · "); append(subtitle) }
                    if (images.isNotEmpty()) { if (isNotEmpty()) append(" · "); append("${images.size} 个图片组件") }
                    if (isNotEmpty()) append(" · ")
                    append(if (editable) "编辑模式（所改即所存）" else "阅读模式")
                }
                Text(sub, fontSize = 10.sp, color = AppTheme.colors.textSecondary, maxLines = 1)
            }
            ModeButton("阅读", !editable, Icons.Filled.MenuBook) { editable = false }
            Spacer(Modifier.width(4.dp))
            ModeButton("编辑", editable, Icons.Filled.Edit) { editable = true }
        }
        HLine()

        // ── 正文（阅读 / 编辑） ──
        ReaderView(
            html = html,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            callbacks = wrapped,
            editable = editable,
            fontSize = fontSize,
            lineHeight = lineHeight,
            fontFamily = fontFamily,
            contentPadding = contentPadding,
            images = images,
            readPoint = readPoint,
            onReadPointChange = { persistReadPoint(it) },
            onEditorStatus = { status = it },
            onOpenLink = { href ->
                val opened = openExternal(href)
                status = if (opened) "已用系统浏览器打开：$href" else "外链未打开（不是 http/https/mailto）：$href"
                linkTarget = href
            }
        )

        HLine()

        // ── 信息条：保存状态 / 选区定位 / 链接 / 来源 ──
        Column(Modifier.fillMaxWidth().padding(horizontal = Sp.l, vertical = 5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(status, fontSize = 10.sp, color = AppTheme.colors.textSecondary, maxLines = 1,
                    modifier = Modifier.weight(1f))
                if (linkTarget.isNotBlank()) {
                    Text("链接：$linkTarget", fontSize = 10.sp, color = AppTheme.colors.primary, maxLines = 1)
                }
            }
            val loc = location
            if (loc != null || selectionText.isNotBlank()) {
                val desc = loc?.describe() ?: ""
                Text(
                    (if (desc.isNotEmpty()) desc else "") +
                        (if (selectionText.isNotBlank()) " · 选中「${selectionText.take(40)}」" else ""),
                    fontSize = 10.sp,
                    color = AppTheme.colors.textDisabled,
                    maxLines = 1
                )
            }
            if (sourceLinks.isNotEmpty()) {
                Text(
                    "原文来源：" + sourceLinks.joinToString("  |  "),
                    fontSize = 10.sp,
                    color = AppTheme.colors.primary,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun ModeButton(
    label: String,
    active: Boolean,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    onClick: () -> Unit
) {
    TextButton(
        onClick = onClick,
        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 0.dp),
        modifier = Modifier
            .height(28.dp)
            .clip(RoundedCornerShape(Rad.s))
            .background(if (active) AppTheme.colors.primary.copy(alpha = 0.12f) else AppTheme.colors.surfaceAlt)
    ) {
        Icon(icon, contentDescription = null, modifier = Modifier.height(14.dp).width(14.dp),
            tint = if (active) AppTheme.colors.primary else AppTheme.colors.textSecondary)
        Spacer(Modifier.width(4.dp))
        Text(label, fontSize = 11.sp,
            color = if (active) AppTheme.colors.primary else AppTheme.colors.textSecondary)
    }
}

/** 一个空的占位（调用方拿不到集合时也能显示提示而不是白屏）。 */
@Composable
fun ReaderPanePlaceholder(text: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(text, fontSize = 12.sp, color = AppTheme.colors.textDisabled)
    }
}

/** 给外部（工具条/状态栏）用：元素对应的图片数量。 */
fun imageComponentCount(collectionRoot: File?, slot: Int): Int =
    if (collectionRoot == null || slot <= 0) 0
    else runCatching { ReaderImages.load(collectionRoot, slot).size }.getOrDefault(0)

/** 高度为 1 的竖直分隔线（信息条与正文之间）。 */
@Composable
fun VLine(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxHeight().width(1.dp).background(AppTheme.colors.border))
}

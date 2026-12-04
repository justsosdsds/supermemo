package com.supermemo.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ReaderCallbacks
import com.supermemo.ui.reader.ReaderPane
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import java.io.File

/** 阅读区样式（字号缩放 / 字体），由 MainScreen 通过 CompositionLocal 注入 */
data class ReaderStyle(val scale: Float = 1f, val family: FontFamily = FontFamily.SansSerif)

val LocalReaderStyle = compositionLocalOf { ReaderStyle() }

/**
 * 阅读区入口 —— 全应用只在这里碰「渲染器」。
 *
 * 2026-12-03 阶段 4：从 D 模块的只读 `ReaderView` 切到 N 模块的 `ReaderPane`，
 * 换来三件事：
 *   1. **块级所见即所得编辑**（`reader/HtmlBlocks.kt`，不是「一个 TextField 模拟阅读器」）
 *   2. **图片组件真实显示**（Image 组件 → registry/Image.mem → elements/<fileSlot>.<ext>）
 *   3. **阅读点保存/恢复 + 原文来源定位**（`reader/SourceLocator.kt`）
 *
 * 写入能力从 [writer] 来：没有 writer（只读打开）时 ReaderPane 会禁用编辑与阅读点写盘。
 */
@Composable
fun ReaderHost(
    html: String,
    modifier: Modifier = Modifier,
    callbacks: ReaderCallbacks,
    slot: Int = 0,
    collectionRoot: String? = null,
    writer: CollectionWriter? = null,
    title: String = "",
    subtitle: String = "",
    backend: ReaderBackendChoice = ReaderBackendChoice.COMPOSE
) {
    // Chromium 后端：交给 JCEF（高保真）；失败时它自己会显示原因，不会静默
    if (backend == ReaderBackendChoice.CHROMIUM && html.isNotBlank()) {
        com.supermemo.ui.reader.ChromiumReaderPane(
            docId = "slot:$slot",
            html = html,
            baseDir = collectionRoot,
            modifier = modifier
        )
        return
    }

    val style = LocalReaderStyle.current
    Column(modifier.fillMaxSize()) {
        if (html.isBlank()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    "（这个元素没有正文）",
                    color = AppTheme.colors.textDisabled,
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center
                )
            }
        } else {
            ReaderPane(
                html = html,
                modifier = Modifier.fillMaxSize(),
                slot = slot,
                collectionRoot = collectionRoot?.let { File(it) },
                writer = writer,
                callbacks = callbacks,
                title = title,
                subtitle = subtitle,
                fontSize = (15.5f * style.scale).sp,
                lineHeight = (15.5f * style.scale * 1.8f).sp,
                fontFamily = style.family,
                contentPadding = PaddingValues(
                    start = Sp.xl, end = Sp.xl, top = Sp.s, bottom = Sp.xl
                )
            )
        }
    }
}

package com.supermemo.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ReaderCallbacks
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp

/** 阅读区样式（字号缩放 / 字体），由 MainScreen 通过 CompositionLocal 注入 */
data class ReaderStyle(val scale: Float = 1f, val family: FontFamily = FontFamily.SansSerif)

val LocalReaderStyle = compositionLocalOf { ReaderStyle() }

/**
 * 阅读区入口 —— 全应用只在这里碰「渲染器」。
 *
 * 实现已经切到 D 模块的 `reader/ReaderView.kt`（自绘选区 + HTML 排版）。
 * D 的签名是 `ReaderView(html, modifier, callbacks, editable, fontSize, ...)`，
 * 后面的参数都有默认值，所以这里按位置传前三个即可，多传的只是样式。
 *
 * 如果 D 的实现需要整体替换，改这一个函数体就够，MainScreen / 工具条 / 学习栏都不动。
 */
@Composable
fun ReaderHost(html: String, modifier: Modifier = Modifier, callbacks: ReaderCallbacks) {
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
            com.supermemo.reader.ReaderView(
                html = html,
                modifier = Modifier.fillMaxSize(),
                callbacks = callbacks,
                fontSize = (15.5f * style.scale).sp,
                lineHeight = (15.5f * style.scale * 1.8f).sp,
                fontFamily = style.family,
                contentPadding = androidx.compose.foundation.layout.PaddingValues(
                    start = Sp.xl, end = Sp.xl, top = Sp.s, bottom = Sp.xl
                )
            )
        }
    }
}

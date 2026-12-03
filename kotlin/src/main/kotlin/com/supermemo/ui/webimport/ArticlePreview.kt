package com.supermemo.ui.webimport

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.WebArticle
import com.supermemo.engine.ImportText
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill

/**
 * ═══════════════════════════════════════════════════════════════
 *  网页文章预览卡片（M 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 显示抓取结果的**只读**视图：标题 / 字符数 / 前 500 字。
 *
 * 为什么一定要先预览（同 H 模块的 ImportDialog）：网页抓取是外部输入，
 * 正文清洗又是启发式 —— 用户必须能看到「到底要写进集合的是什么」再确认。
 * 本组件只读，不写盘。
 *
 * @param article      `WebImporter.fetch()` 的结果
 * @param previewChars 预览字数（任务书要求 500）
 * @param cleaned      是否经过正文清洗（决定是否显示「已清洗」标记）
 * @param selected     勾选状态（null = 不显示勾选框）
 */
@Composable
fun ArticlePreview(
    article: WebArticle,
    modifier: Modifier = Modifier,
    previewChars: Int = 500,
    cleaned: Boolean = true,
    selected: Boolean? = null,
    onToggle: (() -> Unit)? = null,
    maxBodyHeight: Dp = 132.dp,
    onOpenUrl: ((String) -> Unit)? = null
) {
    val colors = AppTheme.colors
    val plain = remember(article.html) { ImportText.htmlToPlain(article.html) }
    val snippet = remember(plain, previewChars) { cap(plain, previewChars) }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.surfaceAlt, RoundedCornerShape(Rad.m))
            .padding(Sp.m),
        verticalAlignment = Alignment.Top
    ) {
        if (selected != null && onToggle != null) {
            CheckBoxSquare(selected = selected, onClick = onToggle)
            Spacer(Modifier.width(Sp.s))
        }
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    article.title.ifBlank { "(untitled)" },
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textPrimary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (cleaned) {
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("已清洗正文", colors.success)
                }
            }
            Spacer(Modifier.height(3.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Stat("字符数", article.charCount.toString())
                Spacer(Modifier.width(Sp.m))
                Stat("纯文本", "${plain.length} 字")
                Spacer(Modifier.width(Sp.m))
                Stat("HTML", "${article.html.length} B")
            }
            Spacer(Modifier.height(3.dp))
            Text(
                article.url,
                fontSize = 10.5.sp,
                fontFamily = FontFamily.Monospace,
                color = colors.primary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = if (onOpenUrl != null) {
                    Modifier.clickable { onOpenUrl(article.url) }
                } else {
                    Modifier
                }
            )

            Spacer(Modifier.height(Sp.s))
            Box(
                Modifier
                    .fillMaxWidth()
                    .heightIn(max = maxBodyHeight)
                    .background(colors.surface, RoundedCornerShape(Rad.s))
                    .padding(horizontal = Sp.s, vertical = 6.dp)
            ) {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Text(
                        snippet.ifBlank { "（正文为空）" },
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                        color = colors.textPrimary
                    )
                }
            }
            if (snippet.length < plain.length) {
                Spacer(Modifier.height(3.dp))
                Text(
                    "… 共 ${plain.length} 字，此处显示前 $previewChars 字",
                    fontSize = 10.5.sp,
                    color = colors.textDisabled
                )
            }
        }
    }
}

/** 极简勾选框（和主题同色，不引 checkbox 的动画开销） */
@Composable
fun CheckBoxSquare(selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Box(
        Modifier
            .padding(top = 2.dp)
            .width(16.dp)
            .height(16.dp)
            .background(
                if (selected) colors.primary else colors.surface,
                RoundedCornerShape(Rad.s)
            )
            .clickable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        if (selected) {
            Text("✓", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color.White)
        }
    }
}

@Composable
private fun Stat(key: String, value: String) {
    Text(key, fontSize = 10.sp, color = AppTheme.colors.textDisabled)
    Spacer(Modifier.width(4.dp))
    Text(
        value,
        fontSize = 11.sp,
        fontFamily = FontFamily.Monospace,
        color = AppTheme.colors.textSecondary
    )
}

/** 截断到 [max] 个字符（不劈开代理对），超出加省略号 */
private fun cap(s: String, max: Int): String {
    val clean = s.trim()
    if (clean.length <= max) return clean
    var end = max
    if (end > 0 && Character.isHighSurrogate(clean[end - 1])) end--
    return clean.substring(0, end) + "…"
}

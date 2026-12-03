package com.supermemo.ui.learn

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.core.SessionCard
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════
 *  学习会话里的「一张卡」
 *
 *  问题面永远显示；翻面后追加答案面（不同底色）。Topic 没有答案面。
 *
 *  正文渲染：SuperMemo 的正文是 HTML（Extract/Cloze 的标记都在里面）。
 *  这里用一个轻量解析把标签去掉、保留段落换行，并按原版 Learn 面板的
 *  配色把 Cloze 标记上色：
 *    .cloze  → 红（问题里的 [...]）
 *    .clozed → 绿（答案词）
 *  （原版 uLearnForm.LearnTextToHtml 的 CSS 就是 #C00000 / #006400。）
 * ═══════════════════════════════════════════════════════════════
 */
@Composable
fun SessionCardView(
    card: SessionCard,
    revealed: Boolean,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    val isItem = card.type == ElementType.ITEM
    val showAnswer = isItem && revealed
    val clozeColor = colors.danger
    val clozedColor = colors.success
    val question = remember(card.question, clozeColor, clozedColor) {
        sessionHtml(card.question, clozeColor, clozedColor, colors.textPrimary)
    }
    val answer = remember(card.answer, clozeColor, clozedColor) {
        sessionHtml(card.answer, clozeColor, clozedColor, colors.textPrimary)
    }

    Column(modifier.fillMaxSize()) {
        // ── 卡头：类型 / 标题 / 槽位 ──
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Sp.l, vertical = Sp.s),
            verticalAlignment = Alignment.CenterVertically
        ) {
            TypeBadge(card.type)
            Spacer(Modifier.width(Sp.s))
            Text(
                card.title.ifBlank { "（无标题）" },
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary,
                maxLines = 1
            )
            Spacer(Modifier.weight(1f))
            SmallPill("槽位 #${card.slot}", colors.textSecondary)
            if (card.hasSeparateAnswer) {
                Spacer(Modifier.width(Sp.xs))
                SmallPill("Cloze", colors.item)
            }
        }
        HLine()

        // ── 正文（可滚动） ──
        Column(
            modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                .padding(Sp.l),
            verticalArrangement = Arrangement.spacedBy(Sp.m)
        ) {
            if (card.type == ElementType.TOPIC) {
                FacePanel(
                    label = "阅读材料",
                    hint = "Topic：只有 Next repetition / Done，没有五档评分",
                    background = colors.surfaceAlt,
                    border = colors.border,
                    text = question,
                    busy = false
                )
            } else {
                FacePanel(
                    label = "问题",
                    hint = if (revealed) null else "先按 Space 或点「显示答案」，翻面后才能评分",
                    background = colors.surfaceAlt,
                    border = colors.border,
                    text = question,
                    busy = false
                )
                if (showAnswer) {
                    FacePanel(
                        label = "答案",
                        hint = if (card.hasSeparateAnswer) "Cloze 的答案区 = 被挖掉的那个词" else null,
                        background = colors.successBg,
                        border = colors.success.copy(alpha = 0.45f),
                        text = answer,
                        busy = true
                    )
                }
            }
        }
    }
}

@Composable
private fun FacePanel(
    label: String,
    hint: String?,
    background: Color,
    border: Color,
    text: AnnotatedString,
    busy: Boolean
) {
    val colors = AppTheme.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(background, RoundedCornerShape(Rad.m))
            .border(1.dp, border, RoundedCornerShape(Rad.m))
            .padding(Sp.l)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                label,
                fontSize = 10.5.sp,
                fontWeight = FontWeight.Bold,
                color = if (busy) colors.success else colors.textSecondary
            )
            if (hint != null) {
                Spacer(Modifier.width(Sp.s))
                Text(hint, fontSize = 10.5.sp, color = colors.textDisabled)
            }
        }
        Spacer(Modifier.height(Sp.s))
        if (text.text.isBlank()) {
            Text("（空）", fontSize = 13.sp, color = colors.textDisabled)
        } else {
            Text(
                text = text,
                fontSize = if (busy && text.text.length <= 24) 20.sp else 15.sp,
                lineHeight = 24.sp,
                color = colors.textPrimary
            )
        }
    }
}

// ═══════════════════════════════════════════════════════════════
//  轻量 HTML → AnnotatedString
// ═══════════════════════════════════════════════════════════════

/**
 * 去掉标签、保留换行，并给 Cloze 标记上色。
 * 纯函数（无 Compose 状态），方便将来单独测试。
 */
internal fun sessionHtml(
    html: String,
    clozeColor: Color,
    clozedColor: Color,
    defaultColor: Color
): AnnotatedString {
    if (html.isBlank()) return AnnotatedString("")
    val base = SpanStyle(color = defaultColor)
    val cloze = SpanStyle(color = clozeColor, fontWeight = FontWeight.Bold)
    val clozed = SpanStyle(color = clozedColor, fontWeight = FontWeight.Bold)

    return buildAnnotatedString {
        val styles = ArrayList<SpanStyle>()
        fun current(): SpanStyle = styles.lastOrNull() ?: base

        var i = 0
        val n = html.length
        while (i < n) {
            val c = html[i]
            if (c == '<') {
                val end = html.indexOf('>', i)
                if (end < 0) {
                    appendPlain(html.substring(i), current())
                    break
                }
                val tag = html.substring(i + 1, end).trim().lowercase()
                when {
                    tag.startsWith("br") -> append("\n")
                    tag.startsWith("/p") || tag.startsWith("/div") || tag.startsWith("/tr") ||
                        tag.startsWith("/li") || tag.startsWith("/h") -> append("\n")
                    tag.startsWith("span") -> {
                        val style = when {
                            tag.contains("clozed") -> clozed
                            tag.contains("cloze") -> cloze
                            else -> current()
                        }
                        styles.add(style)
                    }
                    tag.startsWith("/span") -> {
                        if (styles.isNotEmpty()) styles.removeAt(styles.size - 1)
                    }
                    // 其它标签（b/i/u/a/img/…）忽略，文字照常输出
                }
                i = end + 1
                continue
            }
            val next = html.indexOf('<', i).let { if (it < 0) n else it }
            appendPlain(html.substring(i, next), current())
            i = next
        }
    }
}

private fun AnnotatedString.Builder.appendPlain(raw: String, style: SpanStyle) {
    var s = raw.replace("\r\n", "\n").replace('\r', '\n')
    // 不把连续空行堆成一大片
    while (s.contains("\n\n\n")) s = s.replace("\n\n\n", "\n\n")
    var i = 0
    while (i < s.length) {
        val c = s[i]
        if (c == '&') {
            val semi = s.indexOf(';', i + 1)
            if (semi in (i + 1)..(i + 10)) {
                val entity = s.substring(i + 1, semi)
                val decoded = decodeEntity(entity)
                if (decoded != null) {
                    appendStyled(decoded, style)
                    i = semi + 1
                    continue
                }
            }
        }
        appendStyled(c.toString(), style)
        i++
    }
}

/** Builder 只有 append(String)/append(Char)，样式要追加后用 addStyle 打区间。 */
private fun AnnotatedString.Builder.appendStyled(text: String, style: SpanStyle) {
    if (text.isEmpty()) return
    val start = length
    append(text)
    addStyle(style, start, length)
}

private fun decodeEntity(entity: String): String? = when {
    entity.equals("amp", true) -> "&"
    entity.equals("lt", true) -> "<"
    entity.equals("gt", true) -> ">"
    entity.equals("quot", true) -> "\""
    entity.equals("apos", true) -> "'"
    entity.equals("nbsp", true) -> " "
    entity.startsWith("#x", true) -> entity.substring(2).toIntOrNull(16)
        ?.let { runCatching { String(Character.toChars(it)) }.getOrNull() }
    entity.startsWith("#") -> entity.substring(1).toIntOrNull()
        ?.let { runCatching { String(Character.toChars(it)) }.getOrNull() }
    else -> null
}

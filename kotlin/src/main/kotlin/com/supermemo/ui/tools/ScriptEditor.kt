package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.unit.sp
import com.supermemo.engine.ScriptEngine
import com.supermemo.ui.theme.AppTheme

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  脚本编辑器（`uScriptEditor` 46h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版是一个 `TMemo` + 右键插入命令模板 + 保存到 `registry\Script.*` 的窗口；
 * 原版**没有**语法高亮（F1 帮助里明说 `TMemo has no syntax highlighting`），
 * 也**没有**执行器。本界面在诚实的前提下补两件原版没有的东西：
 *   1. 三色语法高亮（关键字 / 字符串 / 注释）——用 [VisualTransformation] 做，
 *      不改文本，只加 SpanStyle；
 *   2. 实时预览 —— 用当前元素数据跑一遍 [ScriptEngine]，右侧显示生成结果。
 *
 * 所有按钮都真的调引擎：[运行预览] 调 `ScriptEngine.execute`，
 * [插入命令] 用 `ScriptEngine.commands` 的模板，[保存] 把文本交给调用方。
 *
 * 解不出的语法不会假装支持：`ScriptEngine` 解析期就报「不支持的命令」，
 * 界面把错误逐行显示出来。
 */
@Composable
fun ScriptEditorDialog(
    initialText: String = "",
    context: ScriptEngine.ScriptContext = ScriptEngine.ScriptContext(),
    onSave: (String) -> Unit = {},
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("脚本编辑器 · Script", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                Spacer(Modifier.width(10.dp))
                Text(
                    "原版存储位置 registry\\Script.* · 本工程不写注册表（由调用方保存）",
                    fontSize = 10.5.sp, color = colors.textSecondary
                )
            }
        },
        text = {
            ScriptEditorPanel(
                initialText = initialText,
                context = context,
                modifier = Modifier.widthIn(min = 900.dp).heightIn(max = 620.dp),
                onSave = onSave
            )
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
 * 编辑器主体（也可以脱离对话框嵌进别的面板 / demo）。
 */
@Composable
fun ScriptEditorPanel(
    initialText: String = "",
    context: ScriptEngine.ScriptContext = ScriptEngine.ScriptContext(),
    modifier: Modifier = Modifier,
    onSave: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var value by remember { mutableStateOf(TextFieldValue(initialText)) }
    var showHelp by remember { mutableStateOf(false) }
    var saveMsg by remember { mutableStateOf("") }
    var runTick by remember { mutableStateOf(0) }

    val palette = HighlightPalette(
        comment = colors.textDisabled,
        string = colors.success,
        keyword = colors.primary,
        command = colors.item,
        placeholder = colors.concept,
        number = colors.warning
    )

    // 实时预览：文本或上下文变了就重新跑一遍（脚本很小，同步执行没问题）
    val result = remember(value.text, context, runTick) {
        ScriptEngine.execute(value.text, context)
    }
    val lineCount = remember(value.text) { value.text.count { it == '\n' } + 1 }

    fun insertTemplate(template: String) {
        val sel = value.selection
        val start = sel.min.coerceIn(0, value.text.length)
        val end = sel.max.coerceIn(start, value.text.length)
        val before = value.text.substring(0, start)
        val needsLeading = before.isNotEmpty() && !before.endsWith("\n")
        val text = (if (needsLeading) "\n" else "") + template + "\n"
        val newText = value.text.replaceRange(start, end, text)
        val caret = start + text.length
        value = TextFieldValue(newText, TextRange(caret.coerceIn(0, newText.length)))
    }

    Row(modifier.fillMaxWidth()) {
        // ── 左：编辑器 ──────────────────────────────────────────────
        Column(Modifier.weight(1.4f).fillMaxHeight()) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                DialogButton("运行预览") { runTick++ }
                DialogButton("保存") {
                    runCatching { onSave(value.text) }
                        .onSuccess { saveMsg = "已提交保存（${value.text.length} 字符）" }
                        .onFailure { saveMsg = "保存失败：${it.message ?: it.javaClass.simpleName}" }
                }
                DialogButton("帮助") { showHelp = !showHelp }
                DialogButton("复制结果") {
                    copyToClipboard(result.previewText())
                    saveMsg = "已复制 ${result.outputs.size} 行预览结果"
                }
                Spacer(Modifier.weight(1f))
                Text("$lineCount 行 · ${value.text.length} 字符",
                    fontSize = 10.5.sp, color = colors.textSecondary)
            }
            if (saveMsg.isNotEmpty()) {
                Text(saveMsg, fontSize = 10.5.sp, color = colors.textSecondary)
            }

            // 命令模板条（原版右键菜单的 34 项）
            Row(
                Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                ScriptEngine.commands.forEach { cmd ->
                    DialogChip(cmd.name, selected = false) { insertTemplate(cmd.template()) }
                }
            }

            Box(
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .heightIn(min = 260.dp)
                    .background(colors.surfaceAlt, RoundedCornerShape(6.dp))
                    .border(1.dp, colors.border, RoundedCornerShape(6.dp))
            ) {
                Row(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(6.dp)
                ) {
                    // 行号（与正文同一行高，所以能对齐）
                    Column(Modifier.widthIn(min = 26.dp)) {
                        for (n in 1..lineCount) {
                            Text(
                                n.toString(),
                                fontSize = 11.sp,
                                lineHeight = 17.sp,
                                fontFamily = FontFamily.Monospace,
                                color = colors.textDisabled
                            )
                        }
                    }
                    Spacer(Modifier.width(6.dp))
                    BasicTextField(
                        value = value,
                        onValueChange = { value = it },
                        modifier = Modifier.fillMaxWidth().weight(1f),
                        textStyle = TextStyle(
                            fontSize = 12.sp,
                            lineHeight = 17.sp,
                            fontFamily = FontFamily.Monospace,
                            color = colors.textPrimary
                        ),
                        cursorBrush = SolidColor(colors.primary),
                        visualTransformation = ScriptHighlightTransformation(palette)
                    )
                }
            }
        }

        Spacer(Modifier.width(10.dp))

        // ── 右：实时预览 ────────────────────────────────────────────
        Column(
            Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState())
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("实时预览", fontSize = 11.sp, fontWeight = FontWeight.Bold,
                    color = colors.textSecondary)
                Spacer(Modifier.width(8.dp))
                Text(
                    if (result.ok) "OK" else "有错误",
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (result.ok) colors.success else colors.danger
                )
            }
            Text(result.summary(), fontSize = 10.5.sp, color = colors.textSecondary)
            Spacer(Modifier.height(6.dp))

            DialogCard(
                borderColor = if (result.ok) colors.border else colors.danger,
                background = if (result.ok) colors.surface else colors.dangerBg
            ) {
                if (result.outputs.isEmpty() && result.errors.isEmpty()) {
                    Text("（脚本没有产出文本；Message / TextOut 才会出现在这里）",
                        fontSize = 10.5.sp, color = colors.textSecondary)
                }
                result.errors.take(12).forEach { e ->
                    Text("✗ $e", fontSize = 10.5.sp, color = colors.danger, lineHeight = 15.sp)
                }
                result.outputs.take(200).forEach { o ->
                    Row {
                        Text(
                            "${if (o.kind == "TEXTOUT") "T" else "M"}${o.line}",
                            fontSize = 9.5.sp, color = colors.textDisabled,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.width(34.dp)
                        )
                        Text(o.text, fontSize = 11.sp, lineHeight = 15.sp)
                    }
                }
                if (result.outputs.size > 200) {
                    Text("… 其余 ${result.outputs.size - 200} 行未显示", fontSize = 10.sp,
                        color = colors.textSecondary)
                }
            }

            if (result.warnings.isNotEmpty()) {
                DialogSection("警告")
                result.warnings.take(20).forEach {
                    Text("· $it", fontSize = 10.sp, color = colors.warning, lineHeight = 14.sp)
                }
            }

            val actions = result.trace.filter { !it.executed }
            if (actions.isNotEmpty()) {
                DialogSection("动作（未执行）")
                DialogCaption("原版 33 命令里的媒体/界面动作没有运行时；这里逐条列出，不假装执行。")
                actions.take(60).forEach { t ->
                    Text(
                        "· 第${t.line}行 ${t.command} ${t.arg}".trim(),
                        fontSize = 10.sp,
                        color = colors.textSecondary,
                        lineHeight = 14.sp
                    )
                }
                if (actions.size > 60) {
                    Text("… 其余 ${actions.size - 60} 条未显示", fontSize = 10.sp,
                        color = colors.textSecondary)
                }
            }

            if (result.variables.isNotEmpty()) {
                DialogSection("变量")
                Text(
                    result.variables.entries.joinToString("  ") { "${'$'}${it.key}=${it.value}" },
                    fontSize = 10.sp, fontFamily = FontFamily.Monospace, lineHeight = 14.sp
                )
            }

            if (showHelp) {
                DialogSection("语法速查")
                DialogCard(background = colors.primaryBg) {
                    Text(
                        ScriptEngine.syntaxHelp,
                        fontSize = 10.sp,
                        lineHeight = 14.sp,
                        fontFamily = FontFamily.Monospace
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "支持的占位符：" + ScriptEngine.elementPlaceholders.joinToString(" ") {
                            "%${it.first}%"
                        },
                        fontSize = 9.5.sp,
                        color = colors.textSecondary,
                        lineHeight = 13.sp
                    )
                }
            }
        }
    }
}

/** 调色板（VisualTransformation 不是 @Composable，颜色只能外面算好传进来） */
private data class HighlightPalette(
    val comment: androidx.compose.ui.graphics.Color,
    val string: androidx.compose.ui.graphics.Color,
    val keyword: androidx.compose.ui.graphics.Color,
    val command: androidx.compose.ui.graphics.Color,
    val placeholder: androidx.compose.ui.graphics.Color,
    val number: androidx.compose.ui.graphics.Color
)

/**
 * 三色语法高亮（关键字 / 字符串 / 注释）+ 命令名/占位符。
 * 只加样式、不改字符，所以 OffsetMapping.Identity 成立。
 */
private class ScriptHighlightTransformation(
    private val palette: HighlightPalette
) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        return TransformedText(highlightScript(text.text, palette), OffsetMapping.Identity)
    }
}

private val SCRIPT_KEYWORDS = setOf(
    "set", "if", "then", "else", "endif", "while", "endwhile",
    "for", "to", "next", "endfor", "label", "goto"
)

private val SCRIPT_COMMANDS: Set<String> =
    ScriptEngine.commands.map { it.name.lowercase() }.toSet()

private fun highlightScript(src: String, palette: HighlightPalette): AnnotatedString {
    val builder = AnnotatedString.Builder(src)
    var lineStart = 0
    while (lineStart <= src.length) {
        val nl = src.indexOf('\n', lineStart)
        val lineEnd = if (nl < 0) src.length else nl
        val trimmed = src.substring(lineStart, lineEnd).trimStart()
        if (trimmed.startsWith(";")) {
            builder.addStyle(
                SpanStyle(color = palette.comment, fontStyle = FontStyle.Italic),
                lineStart, lineEnd
            )
        } else {
            var i = lineStart
            while (i < lineEnd) {
                val c = src[i]
                when {
                    c == '"' || c == '\'' -> {
                        val close = src.indexOf(c, i + 1).let {
                            if (it < 0 || it > lineEnd) lineEnd else it
                        }
                        builder.addStyle(SpanStyle(color = palette.string), i, close + 1)
                        i = close + 1
                    }
                    c == '%' -> {
                        val close = src.indexOf('%', i + 1)
                        if (close in (i + 1) until lineEnd) {
                            builder.addStyle(SpanStyle(color = palette.placeholder), i, close + 1)
                            i = close + 1
                        } else i++
                    }
                    c.isDigit() -> {
                        val start = i
                        while (i < lineEnd && (src[i].isDigit() || src[i] == '.')) i++
                        builder.addStyle(SpanStyle(color = palette.number), start, i)
                    }
                    c.isLetter() || c == '_' -> {
                        val start = i
                        while (i < lineEnd && (src[i].isLetterOrDigit() || src[i] == '_')) i++
                        val word = src.substring(start, i).lowercase()
                        when {
                            word in SCRIPT_KEYWORDS ->
                                builder.addStyle(
                                    SpanStyle(color = palette.keyword, fontWeight = FontWeight.Bold),
                                    start, i
                                )
                            word in SCRIPT_COMMANDS ->
                                builder.addStyle(SpanStyle(color = palette.command), start, i)
                        }
                    }
                    else -> i++
                }
            }
        }
        if (nl < 0) break
        lineStart = nl + 1
    }
    return builder.toAnnotatedString()
}

/** 复制到系统剪贴板（headless / 无剪贴板时静默失败，不崩）。 */
internal fun copyToClipboard(text: String) {
    runCatching {
        java.awt.Toolkit.getDefaultToolkit().systemClipboard
            .setContents(java.awt.datatransfer.StringSelection(text), null)
    }
}

package com.supermemo.ui.extras

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.core.CollectionReader
import com.supermemo.engine.SpellCheck
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  拼写检查对话框（uSpellDlg 12h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 词源见 [SpellCheck]：集合里已有的英文词 + 内置常用词表 + 用户词典
 * （`%APPDATA%\SuperMemoKotlin\spell-user.txt`）。
 *
 * 原版对话框只有「显示待查词 / 替换 / 忽略」三个动作，查词由调用方提供；
 * 这里把查词接到 [SpellCheck.Dictionary]，所以按钮全部有真实效果：
 *   · Change：把当前词的区间替换成 ReplaceEdit 的内容（更新 working 文本）；
 *   · Ignore：跳过这个词（本次）；
 *   · Add to dictionary：写进用户词典并保存；
 *   · Close：把最终文本通过 [onReplace] 交回调用方（AppController.saveBody）。
 */
@Composable
fun SpellDialog(
    reader: CollectionReader?,
    originalText: String,
    onReplace: (String) -> Unit,
    onDismiss: () -> Unit = {},
    userDictionaryFile: File = defaultUserDictionary()
) {
    val colors = AppTheme.colors
    var working by remember(originalText) { mutableStateOf(originalText) }
    var dictionary by remember(reader, originalText) {
        mutableStateOf(SpellCheck.Dictionary.loadUserDictionary(userDictionaryFile, SpellCheck.BUILTIN_WORDS))
    }
    var report by remember { mutableStateOf(dictionary.analyze(working)) }
    var selected by remember { mutableStateOf(0) }
    var replacement by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    var ignored by remember { mutableStateOf(emptySet<String>()) }

    fun rescan() {
        report = dictionary.analyze(working)
        selected = 0
        message = "扫描完成：${report.scanned} 个词，疑似 ${report.counts} 个"
    }

    // 打开即扫一次（原版由调用方驱动；这里等价于「扫当前元素」）
    androidx.compose.runtime.LaunchedEffect(reader, originalText) { rescan() }

    val suspects = report.suspects
    val cur = suspects.getOrNull(selected)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Spelling  拼写检查", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.width(760.dp).heightIn(max = 620.dp).verticalScroll(rememberScrollState())) {
                Text(
                    "词源：集合已有英文词 + 内置常用词（${SpellCheck.BUILTIN_WORDS.size} 个）+ 用户词典；" +
                        "不引入 Hunspell / 外部词典。",
                    fontSize = 11.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    StatChip("扫过", report.scanned.toString(), colors.primary)
                    StatChip("疑似", report.counts.toString(), if (report.counts > 0) colors.warning else colors.success)
                    StatChip("词典", dictionary.size.toString(), colors.textSecondary)
                    StatChip("忽略", ignored.size.toString(), colors.textSecondary)
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(Modifier.fillMaxWidth()) {
                    // 左：疑似词列表
                    Column(Modifier.width(260.dp)) {
                        Text("Not in dictionary:", fontSize = 10.5.sp, color = colors.textSecondary)
                        Column(Modifier.height(240.dp).verticalScroll(rememberScrollState())) {
                            suspects.forEachIndexed { i, s ->
                                val active = i == selected
                                Row(
                                    Modifier.fillMaxWidth()
                                        .background(
                                            if (active) colors.primaryBg else colors.surface,
                                            RoundedCornerShape(4.dp)
                                        )
                                        .clickable {
                                            selected = i
                                            replacement = s.word
                                        }
                                        .padding(horizontal = 6.dp, vertical = 3.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        s.word + (if (s.word in ignored) "（已忽略）" else ""),
                                        fontSize = 11.5.sp,
                                        color = if (s.word in ignored) colors.textDisabled else colors.textPrimary,
                                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                                    )
                                    Spacer(Modifier.weight(1f))
                                    Text("@${s.start}", fontSize = 9.sp, color = colors.textDisabled)
                                }
                            }
                            if (suspects.isEmpty()) {
                                Text("没有疑似错词 ✓", fontSize = 11.5.sp, color = colors.success)
                            }
                        }
                    }
                    Spacer(Modifier.width(Sp.m))
                    // 右：替换 + 建议
                    Column(Modifier.width(440.dp)) {
                        Text("Replace with:", fontSize = 10.5.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = replacement,
                            onValueChange = { replacement = it },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Spacer(Modifier.height(Sp.xs))
                        Text("Suggestions:", fontSize = 10.5.sp, color = colors.textSecondary)
                        Column(Modifier.height(120.dp).verticalScroll(rememberScrollState())) {
                            val suggestions = cur?.suggestions ?: emptyList()
                            if (suggestions.isEmpty()) {
                                Text("（无建议：词典里找不到编辑距离 ≤ 2 的词）", fontSize = 10.5.sp,
                                    color = colors.textDisabled)
                            }
                            suggestions.forEach { sug ->
                                Text(
                                    sug,
                                    fontSize = 11.5.sp,
                                    color = colors.primary,
                                    modifier = Modifier.fillMaxWidth()
                                        .clickable { replacement = sug }
                                        .padding(vertical = 2.dp)
                                )
                            }
                        }
                        Spacer(Modifier.height(Sp.s))
                        Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                            PrimaryButton("Change", enabled = cur != null) {
                                val s = cur
                                if (s == null) {
                                    message = "没有待替换的词"
                                } else if (replacement.isBlank()) {
                                    message = "先填/选一个替换词（原版同样拒绝空替换）"
                                } else {
                                    working = SpellCheck.applyReplacements(
                                        working, listOf(Triple(s.start, s.end, replacement))
                                    )
                                    rescan()
                                    message = "已把 \"${s.word}\" 换成 \"$replacement\""
                                }
                            }
                            SecondaryButton("Ignore", enabled = cur != null) {
                                cur?.let {
                                    ignored = ignored + it.word
                                    message = "本次忽略 \"${it.word}\""
                                    selected = (selected + 1).coerceAtMost((suspects.size - 1).coerceAtLeast(0))
                                }
                            }
                            SecondaryButton("Add to dictionary", enabled = cur != null) {
                                cur?.let {
                                    val added = dictionary.add(it.word)
                                    dictionary.saveUserDictionary(userDictionaryFile)
                                    message = if (added) "已加入用户词典：${it.word}" else "词典里已有 ${it.word}"
                                    rescan()
                                }
                            }
                            SecondaryButton("Rescan") { rescan() }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Text("替换后的文本预览（前 400 字）：", fontSize = 10.5.sp, color = colors.textSecondary)
                Text(
                    SpellCheck.replaceHtmlPreview(working, 400),
                    fontSize = 10.5.sp, color = colors.textPrimary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    PrimaryButton("Close 并交回") {
                        onReplace(working)
                        onDismiss()
                    }
                    GhostButton("取消（不交回）") { onDismiss() }
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.sp, color = colors.primary)
                }
                Spacer(Modifier.height(Sp.xs))
                Text("用户词典：${userDictionaryFile.path}", fontSize = 9.5.sp, color = colors.textDisabled)
            }
        },
        confirmButton = {},
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 默认用户词典路径。 */
fun defaultUserDictionary(): File =
    File(com.supermemo.engine.DefaultSettingsStore.defaultDir(), "spell-user.txt")

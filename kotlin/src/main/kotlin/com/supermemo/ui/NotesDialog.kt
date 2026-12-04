package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.reader.HighlightStore
import com.supermemo.reader.NoteStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import java.io.File

/** 高亮可选颜色 */
val HIGHLIGHT_COLORS: List<Pair<String, String>> = listOf(
    "#ffe082" to "黄",
    "#a5d6a7" to "绿",
    "#90caf9" to "蓝",
    "#f48fb1" to "粉",
    "#ce93d8" to "紫",
    "#ffab91" to "橙"
)

/** "#rrggbb" -> Compose Color */
fun parseColor(hex: String): Color {
    val h = hex.removePrefix("#")
    val v = runCatching { h.toLong(16) }.getOrDefault(0xFFFFE082L)
    return if (h.length == 6) Color(0xFF000000L or v) else Color(v)
}

@Composable
internal fun NotesChip(label: String, tint: Color, bg: Color, onClick: () -> Unit) {
    Box(
        Modifier
            .clip(RoundedCornerShape(6.dp))
            .background(bg)
            .clickable(onClick = onClick)
            .padding(horizontal = Sp.m, vertical = 5.dp)
    ) {
        Text(label, fontSize = 10.5.sp, color = tint)
    }
}

/**
 * 笔记对话框：列出当前元素的笔记；新增（带当前选区文字）、改文字、删除。
 * 数据保存在 `info/notes.json`，原文文件不动。
 */
@Composable
fun NotesDialog(controller: AppController, onDismiss: () -> Unit) {
    val colors = AppTheme.colors
    val slot = controller.currentSlot
    val rootPath = controller.collectionPath
    val root = if (rootPath == null) null else File(rootPath)
    val sel = controller.selection

    val notes = remember(slot, rootPath) {
        mutableStateOf(if (root == null) emptyList<NoteStore.Note>() else NoteStore.load(root, slot))
    }
    val draft = remember { mutableStateOf("") }
    val editing = remember { mutableStateOf(-1L) }

    Box(
        Modifier.fillMaxSize().background(Color(0x88000000)),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                .width(620.dp)
                .height(520.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(colors.surface)
                .border(1.dp, colors.border, RoundedCornerShape(12.dp))
                .padding(Sp.l),
            verticalArrangement = Arrangement.spacedBy(Sp.s)
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(
                    "笔记 · 槽位 #$slot（${notes.value.size} 条）",
                    fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary
                )
                NotesChip("关闭", colors.textSecondary, colors.background, onDismiss)
            }

            val quote = if (sel == null) "" else sel.text.replace(Regex("\\s+"), " ").take(60)
            if (quote.isNotEmpty()) {
                Text("原文：「$quote」", fontSize = 10.5.sp, color = colors.textSecondary)
            }

            OutlinedTextField(
                value = draft.value,
                onValueChange = { draft.value = it },
                modifier = Modifier.fillMaxWidth().height(88.dp),
                placeholder = { Text("写点笔记…", fontSize = 11.sp) },
                textStyle = TextStyle(fontSize = 12.sp)
            )

            Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                NotesChip(
                    if (editing.value < 0) "新增笔记" else "保存修改",
                    colors.primary, colors.primaryBg
                ) {
                    val body = draft.value
                    if (root != null && body.isNotBlank()) {
                        if (editing.value < 0) {
                            NoteStore.add(
                                root, slot,
                                if (sel == null) 0 else sel.startChar,
                                if (sel == null) 0 else sel.endChar,
                                body,
                                quote,
                                "#fff59d"
                            )
                        } else {
                            NoteStore.update(root, editing.value, body, null)
                            editing.value = -1L
                        }
                        draft.value = ""
                        notes.value = NoteStore.load(root, slot)
                        controller.bumpRevision()
                    }
                }
                if (editing.value >= 0) {
                    NotesChip("取消编辑", colors.textSecondary, colors.background) {
                        editing.value = -1L
                        draft.value = ""
                    }
                }
                NotesChip("删除全部", colors.danger, colors.dangerBg) {
                    if (root != null) {
                        NoteStore.deleteForSlot(root, slot)
                        notes.value = NoteStore.load(root, slot)
                        controller.bumpRevision()
                    }
                }
            }

            Column(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(Sp.xs)
            ) {
                val snapshot = notes.value
                for (i in snapshot.indices) {
                    val n = snapshot[i]
                    Row(
                        Modifier.fillMaxWidth()
                            .clip(RoundedCornerShape(6.dp))
                            .background(colors.background)
                            .padding(Sp.s),
                        verticalAlignment = Alignment.Top,
                        horizontalArrangement = Arrangement.spacedBy(Sp.s)
                    ) {
                        Box(
                            Modifier.size(10.dp).clip(CircleShape).background(parseColor(n.color))
                        )
                        Column(Modifier.weight(1f)) {
                            if (n.quote.isNotEmpty()) {
                                Text(
                                    "「${n.quote.take(50)}」",
                                    fontSize = 9.5.sp, color = colors.textDisabled
                                )
                            }
                            Text(n.text, fontSize = 11.5.sp, color = colors.textPrimary)
                            Text(
                                "[${n.start},${n.end}) · #${n.id}",
                                fontSize = 9.sp, color = colors.textDisabled
                            )
                        }
                        NotesChip("改", colors.primary, colors.primaryBg) {
                            editing.value = n.id
                            draft.value = n.text
                        }
                        NotesChip("删", colors.danger, colors.dangerBg) {
                            if (root != null) {
                                NoteStore.delete(root, n.id)
                                notes.value = NoteStore.load(root, slot)
                                controller.bumpRevision()
                            }
                        }
                    }
                }
            }

            Text(
                "笔记保存在 info/notes.json；原文文件不会被修改。",
                fontSize = 9.5.sp, color = colors.textDisabled
            )
        }
    }
}

/** 高亮管理：列出当前元素高亮，可改色、可删除 */
@Composable
fun HighlightsDialog(controller: AppController, onDismiss: () -> Unit) {
    val colors = AppTheme.colors
    val slot = controller.currentSlot
    val rootPath = controller.collectionPath
    val root = if (rootPath == null) null else File(rootPath)

    val marks = remember(slot, rootPath) {
        mutableStateOf(
            if (root == null) emptyList<HighlightStore.Mark>() else HighlightStore.load(root, slot)
        )
    }

    Box(
        Modifier.fillMaxSize().background(Color(0x88000000)),
        contentAlignment = Alignment.Center
    ) {
        Column(
            Modifier
                .width(560.dp)
                .height(460.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(colors.surface)
                .border(1.dp, colors.border, RoundedCornerShape(12.dp))
                .padding(Sp.l),
            verticalArrangement = Arrangement.spacedBy(Sp.s)
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(
                    "高亮 · 槽位 #$slot（${marks.value.size} 条）",
                    fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary
                )
                NotesChip("关闭", colors.textSecondary, colors.background, onDismiss)
            }

            Column(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(Sp.xs)
            ) {
                val snapshot = marks.value
                for (i in snapshot.indices) {
                    val m = snapshot[i]
                    Row(
                        Modifier.fillMaxWidth()
                            .clip(RoundedCornerShape(6.dp))
                            .background(parseColor(m.color).copy(alpha = 0.35f))
                            .padding(Sp.s),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Sp.xs)
                    ) {
                        Text("[${m.start},${m.end})", fontSize = 10.sp, color = colors.textSecondary)
                        Box(Modifier.weight(1f))
                        HIGHLIGHT_COLORS.forEach { pair ->
                            Box(
                                Modifier
                                    .size(14.dp)
                                    .clip(CircleShape)
                                    .background(parseColor(pair.first))
                                    .clickable {
                                        if (root != null) {
                                            HighlightStore.recolorAt(root, slot, m.start, pair.first)
                                            marks.value = HighlightStore.load(root, slot)
                                            controller.onHighlightsChanged?.invoke(slot)
                                        }
                                    }
                            )
                        }
                        NotesChip("删除", colors.danger, colors.dangerBg) {
                            if (root != null) {
                                HighlightStore.removeRange(root, slot, m.start, m.end)
                                marks.value = HighlightStore.load(root, slot)
                                controller.onHighlightsChanged?.invoke(slot)
                            }
                        }
                    }
                }
            }

            Text(
                "高亮保存在 info/highlights.json；EPUB 原文件不会被修改。",
                fontSize = 9.5.sp, color = colors.textDisabled
            )
        }
    }
}

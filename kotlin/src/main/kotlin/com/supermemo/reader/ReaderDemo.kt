package com.supermemo.reader

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Button
import androidx.compose.material.Divider
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ReaderCallbacks
import com.supermemo.core.Selection

/**
 * 手动验收用的阅读器示例页（可选，不参与生产调用）。
 *
 * 用法：临时把 MainScreen 的内容换成 `ReaderDemo()`（或在 debug 菜单里挂一个入口），然后：
 *   1. 鼠标拖选一段中文 → 底部显示 Extractor 协议偏移（码点）+ 协议切片，
 *      确认 startChar/endChar 可按 `LearningEngine.extract(slot, start, end)` 直接使用；
 *   2. 双击某个词 → 走 `getWordBoundary`，偏移仍应正确；
 *   3. 点蓝色链接 → 显示 `onLinkClicked` 收到的 href；
 *   4. 点「自检映射」→ 逐字符把渲染文本偏移映射回 HTML 并比对，全部通过才显示 OK。
 *
 * 这里故意放了：中文、粗体/斜体、HTML 实体（`&amp;`）、emoji（UTF-16 占 2 个 char、码点占 1）、链接。
 */
@Composable
fun ReaderDemo() {
    val html = """
        <h2>中文排版与选区</h2>
        <p>这是一段用于验收的<strong>正文</strong>，里面有 <em>行内样式</em>、实体 &amp; 符号，
        以及 emoji 😀 来验证 UTF-16 偏移。</p>
        <p>第二段：<a href="https://en.wikipedia.org/wiki/Incremental_reading">外部链接</a>
        和更长的中文内容，用来测试自动换行与拖选。</p>
        <blockquote>引用：选区偏移必须是纯文本字符偏移。</blockquote>
        <pre>preformatted:  保留  空白
第二行</pre>
    """.trimIndent()

    var selection by remember { mutableStateOf<Selection?>(null) }
    var lastHref by remember { mutableStateOf("") }
    var checkResult by remember { mutableStateOf("") }

    val callbacks = remember {
        object : ReaderCallbacks {
            override fun onSelectionChanged(sel: Selection?) {
                selection = sel
            }

            override fun onLinkClicked(href: String) {
                lastHref = href
            }

            override fun onBodyEdited(newBody: String) {
                // 演示页只读，不处理编辑
            }
        }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(8.dp),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text("ReaderDemo · Level C+（自绘选区）", fontSize = 13.sp)
            Button(onClick = { checkResult = runOffsetSelfCheck(html) }) {
                Text("自检映射", fontSize = 12.sp)
            }
        }

        Divider()

        ReaderView(
            html = html,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            callbacks = callbacks
        )

        Divider()

        Column(modifier = Modifier.fillMaxWidth().padding(8.dp)) {
            val sel = selection
            if (sel == null) {
                Text("选区：无（拖选正文，或双击选词）", fontSize = 12.sp)
            } else {
                Text(
                    "选区（Extractor 协议口径：码点，可直接喂 extract）：" +
                        "startChar=${sel.startChar} endChar=${sel.endChar} " +
                        "len=${sel.endChar - sel.startChar}",
                    fontSize = 12.sp
                )
                Spacer(Modifier.height(2.dp))
                Text("text=「${sel.text}」", fontSize = 12.sp)
            }
            if (lastHref.isNotEmpty()) {
                Spacer(Modifier.height(2.dp))
                Text("链接回调：$lastHref", fontSize = 12.sp)
            }
            if (checkResult.isNotEmpty()) {
                Spacer(Modifier.height(2.dp))
                Text(checkResult, fontSize = 12.sp)
            }
        }
    }
}

/**
 * 自检：把纯文本每个字符偏移映射回 HTML，校验内容字符逐字一致、映射单调不减。
 * 纯 UI 演示用；权威回归在 `src/test/kotlin/com/supermemo/reader/HtmlTextTest.kt`。
 */
fun runOffsetSelfCheck(html: String): String {
    val doc = parseHtml(html)
    if (doc.text.isEmpty()) return "自检失败：纯文本为空"
    var previous = -1
    for (i in doc.text.indices) {
        val index = doc.htmlIndexOfChar(i)
        if (index < previous) return "自检失败：偏移非单调 i=$i"
        previous = index
        val textChar = doc.text[i]
        if (textChar == '\n' || textChar == ' ' || html[index] == '&') continue
        if (textChar != html[index]) {
            return "自检失败：text[$i]='${textChar}' ≠ html[$index]='${html[index]}'"
        }
    }
    return "自检 OK：${doc.text.length} 个字符、${doc.spans.size} 个样式区间、${doc.links.size} 个链接"
}

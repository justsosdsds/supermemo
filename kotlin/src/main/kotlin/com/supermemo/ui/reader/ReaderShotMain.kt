package com.supermemo.ui.reader

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ThemeMode
import com.supermemo.engine.CollectionStore
import com.supermemo.reader.ReadPoint
import com.supermemo.reader.saveReadPoint
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  N 模块界面演示 / 截图入口（不参与主程序；Main.kt 不动）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ```
 *   java -cp <classes+compose> com.supermemo.ui.reader.ReaderShotMainKt <root> <slot> <mode>
 * ```
 *   mode：
 *     · `read`      只读阅读（恢复已存在的阅读点 → 见蓝色选中）
 *     · `edit`      所见即所得编辑（工具条 + 块标记 + 行内样式）
 *     · `rich`      往副本的 slot 写一段**富文本样张**（中文/粗体/斜体/高亮/摘录/链接/
 *                   标题/列表/emoji），再用编辑模式打开 —— 用来验收渲染，不改原集合
 *     · `readpoint` 用 `saveReadPoint` 真写阅读点（start=20 len=19），重新打开恢复选中
 *
 * 所有写操作都在 **副本**（`%SM19_PROBE%\kt_runs\KT_N_<pid>`）上做，
 * 绝不写 `C:\supermemo\systems\`。
 */
fun main(args: Array<String>) = application {
    val positional = args.filter { !it.startsWith("--") }
    val srcPath = positional.getOrNull(0)
        ?: System.getenv("SM19_EXTEST")
        ?: "C:\\supermemo\\systems\\EXTEST"
    val slot = positional.getOrNull(1)?.toIntOrNull() ?: 2
    val mode = positional.getOrNull(2)?.lowercase() ?: "read"

    val src = File(srcPath)
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    val dest = File(File(probeRoot, "kt_runs"), "KT_N_${mode}_${ProcessHandle.current().pid()}")
    require(src.isDirectory) { "collection not found: $src" }
    dest.parentFile?.mkdirs()
    src.copyRecursively(dest, overwrite = true)
    val kno = File(src.parentFile, src.name + ".Kno")
    if (kno.isFile) runCatching { kno.copyTo(File(dest.parentFile, dest.name + ".Kno"), overwrite = true) }

    var store = CollectionStore.open(dest.path)
    println("N shot: src=${src.path} copy=${dest.path} store=${store != null} slot=$slot mode=$mode")

    if (store != null) {
        when (mode) {
            "rich" -> {
                val body = richSample()
                runCatching {
                    store.transaction {
                        putBody(slot, body)
                        putTitle(slot, "所见即所得编辑 · N 模块样张")
                    }
                }.onFailure { println("seed rich failed: ${it.message}") }
                store = CollectionStore.open(dest.path)
                println("seeded rich body: ${store?.body(slot)?.length} chars")
            }
            "readpoint" -> {
                // 在正文里找一个确定的句子，把它的协议偏移写成阅读点（plain body：HTML 下标 == 协议偏移）
                val body = store.body(slot)
                val needle = "BBB second paragraph"
                val at = body.indexOf(needle).coerceAtLeast(0)
                val rp = ReadPoint(start = at, length = needle.length, component = 1, scrollTop = 0)
                val ok = saveReadPoint(store, slot, rp)
                println("write read point: ok=$ok rp=$rp (body.indexOf(\"$needle\")=$at, bodyLen=${body.length})")
                store = CollectionStore.open(dest.path)
            }
        }
    }

    val finalStore = store
    val html = finalStore?.body(slot) ?: ""
    val title = finalStore?.title(slot) ?: ""
    val editable = mode == "edit" || mode == "rich"

    Window(
        onCloseRequest = ::exitApplication,
        title = "Kotlin N Reader · 所见即所得 · $mode",
        state = rememberWindowState(
            position = WindowPosition(20.dp, 20.dp),
            size = DpSize(1180.dp, 880.dp)
        )
    ) {
        LaunchedEffect(Unit) { window.minimumSize = java.awt.Dimension(900, 640) }
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            ReaderPane(
                html = html,
                modifier = Modifier.fillMaxSize(),
                slot = slot,
                collectionRoot = dest,
                writer = finalStore,
                callbacks = object : com.supermemo.core.ReaderCallbacks {
                    override fun onSelectionChanged(sel: com.supermemo.core.Selection?) {
                        println("selection: ${sel?.startChar}..${sel?.endChar} 「${sel?.text?.take(24)}」")
                    }

                    override fun onLinkClicked(href: String) {
                        println("link clicked: $href")
                    }

                    override fun onBodyEdited(newBody: String) {
                        val w = finalStore
                        if (w == null) {
                            println("body NOT saved: no writer")
                            return
                        }
                        val ok = runCatching { w.transaction { putBody(slot, newBody) } }.isSuccess
                        println("body saved: ok=$ok chars=${newBody.length}")
                    }
                },
                startEditable = editable,
                title = title,
                subtitle = "N 模块 · 块级所见即所得"
            )
        }
    }
}

/** 富文本样张：覆盖 WYSIWYG 需要证明的每一种块 / 行内标记。 */
private fun richSample(): String = buildString {
    append("<H2>所见即所得编辑（Level D）</H2>")
    append("\r\n")
    append("这一段验证<B>粗体</B>、<I>斜体</I>、<U>下划线</U>、<S>删除线</S>、")
    append("<SPAN class=highlight>高亮</SPAN>与<SPAN class=extract>摘录标记</SPAN>。")
    append("\r\n")
    append("第二段：行内链接 <A HREF=\"https://example.com/wysiwyg\">示例链接</A>、")
    append("等宽 <CODE>putBody</CODE>、上下标 H<SUB>2</SUB>O 与 emoji 😀 一起验证码点偏移。")
    append("\r\n")
    append("<BLOCKQUOTE><P>引用块：选中文字后按 Ctrl+B / Ctrl+I，或点上方工具条。</P></BLOCKQUOTE>")
    append("\r\n")
    append("<UL>\r\n<LI>列表项一（块内编辑、可增删项）</LI>\r\n<LI>列表项二：中文输入法与防抖落盘</LI>\r\n</UL>")
    append("\r\n")
    append("<PRE>// 代码块：等宽显示，编辑后仍写回 &lt;PRE&gt;\nval body = doc.serialize()</PRE>")
    append("\r\n")
    append("最后一段：Enter 拆段、Shift+Enter 换行、块首 Backspace 合并、Ctrl+S 手动保存。")
}

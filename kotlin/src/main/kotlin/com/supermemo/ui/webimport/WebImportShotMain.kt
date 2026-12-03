package com.supermemo.ui.webimport

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ThemeMode
import com.supermemo.engine.CollectionStore
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.io.File
import java.nio.charset.Charset

/**
 * ═══════════════════════════════════════════════════════════════
 *  M 模块 · 网页导入 界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * ```
 *   java -cp <runtimeCp> com.supermemo.ui.webimport.WebImportShotMainKt
 * ```
 *
 * **完全不联网**：预填的 URL 是两个 `file:` 地址，指向本程序在
 * `%SM19_PROBE%\m_shot_src\` 里现写的 HTML（一个 UTF-8、一个 GB2312）。
 * 这样截图展示的就是真实的「抓取 + 编码识别 + 正文清洗 + 预览」链路。
 *
 * 集合同样拷一份到 `%SM19_PROBE%\KT_M_SHOT_web_<pid>`，绝不写原版集合。
 */
fun main(args: Array<String>) {
    val (store, urls) = prepare()
    application {
        Window(
            onCloseRequest = ::exitApplication,
            title = "SuperMemo · Kotlin M 网页导入",
            state = rememberWindowState(
                position = WindowPosition(20.dp, 10.dp),
                size = DpSize(1000.dp, 1010.dp)
            )
        ) {
            LaunchedEffect(Unit) {
                window.minimumSize = java.awt.Dimension(820, 700)
            }
            ShotRoot(store, urls)
        }
    }
}

private fun prepare(): Pair<CollectionStore?, String> {
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_M_SHOT_web_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val store = CollectionStore.open(dest.path)

    val srcDir = File(probeRoot, "m_shot_src")
    srcDir.mkdirs()
    val utf8Page = File(srcDir, "webimport_utf8.html")
    utf8Page.writeText(
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <title>增量阅读：把网页变成复习材料</title>
        <style>body{font-family:sans-serif}</style>
        <script>console.log("should be removed")</script>
        </head><body>
        <header><h1>示例站点</h1></header>
        <nav><a href="/">首页</a><a href="/archive">归档</a></nav>
        <article>
        <h2>增量阅读的三个前提</h2>
        <p>增量阅读（incremental reading）把长文章拆成可以按复习计划处理的片段。本文用一个真实例子说明网页导入这条链路：抓取、识别编码、清洗正文、建元素、进入学习队列。</p>
        <p>第一步是抓取。JDK 自带 HttpURLConnection 就够了，不需要任何第三方依赖；超时设成 15 秒，User-Agent 伪装成浏览器，避免被站点直接拒绝。</p>
        <p>第二步是正文清洗。去掉脚本、样式、导航、页眉页脚和广告容器之后，取 &lt;article&gt; 或者文字最多的那个块。这是启发式，不是完整解析器，所以必须先把结果给用户看一眼。</p>
        <aside class="sidebar ad-banner"><p>广告：本段不应该出现在正文里</p></aside>
        <p>第三步才是写盘：整批元素放进一个事务，任何一步失败整批回滚，正文以 HTML 原样写进 Text 注册表。</p>
        </article>
        <footer>版权所有 © 示例站点</footer>
        </body></html>
        """.trimIndent(),
        Charsets.UTF_8
    )
    val gbkPage = File(srcDir, "webimport_gbk.html")
    gbkPage.writeBytes(
        ("<html><head><meta charset=\"gb2312\"><title>GBK 编码的旧页面</title></head><body>" +
            "<div class=\"content\"><p>这个页面用 GB2312 编码保存，抓取时必须按 meta 声明解码，否则整段正文都是乱码。</p>" +
            "<p>解码顺序：BOM → Content-Type → meta → 严格 UTF-8 → GB18030。</p></div>" +
            "</body></html>").toByteArray(Charset.forName("GBK"))
    )

    val urls = listOf(utf8Page.toURI().toString(), gbkPage.toURI().toString()).joinToString("\n")
    println("M web shot: root=${dest.path} store=${store != null}\n$urls")
    return store to urls
}

@Composable
private fun ShotRoot(store: CollectionStore?, initialUrls: String) {
    AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background).padding(Sp.l)) {
            Column(
                Modifier
                    .background(AppTheme.colors.surface, RoundedCornerShape(12.dp))
                    .border(1.dp, AppTheme.colors.border, RoundedCornerShape(12.dp))
                    .padding(Sp.l)
            ) {
                Text(
                    "网页导入 · Web Import",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = AppTheme.colors.textPrimary
                )
                Text(
                    "URL 一行一个（预填的两个是本地 file: 地址，演示不联网）",
                    fontSize = 10.5.sp,
                    fontFamily = FontFamily.Monospace,
                    color = AppTheme.colors.textDisabled
                )
                Spacer(Modifier.height(Sp.s))
                WebImportDialogBody(
                    writer = store,
                    initialUrls = initialUrls,
                    initialParentSlot = 7,
                    autoPreview = true,
                    maxHeight = 880.dp
                )
            }
        }
    }
}

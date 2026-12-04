package com.supermemo.ui.reader

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.awt.SwingPanel
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.reader.jcef.JcefReaderBackend
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Chromium 阅读区（Compose 宿主）。
 *
 * 架构：`JcefReaderBackend` 在 IO 线程初始化 CEF（**不能阻塞 Compose 主线程**，
 * 否则窗口会在下载 natives 时卡死 70+ 秒），就绪后把 JCEF 的 AWT 组件
 * 通过 `SwingPanel` 放进 Compose 树。
 *
 * 已知：Compose 的 `SwingPanel` 对**轻量** Swing 组件的事件转发是正常的
 * （用 JButton / JPanel 验证过）。JCEF 用的是重量级原生子窗口，
 * 输入是否通取决于配置 —— `windowless_rendering_enabled` 必须与实际模式一致。
 */
@Composable
fun ChromiumReaderPane(
    docId: String,
    html: String,
    baseDir: String?,
    modifier: Modifier = Modifier,
    installDir: File? = null,
    onBackendReady: (JcefReaderBackend) -> Unit = {},
    onSelectionJson: (String) -> Unit = {}
) {
    var status by remember { mutableStateOf("正在初始化 Chromium 内核…") }
    var detail by remember { mutableStateOf("首次使用需下载约 310 MB 的 CEF 运行时，请稍候") }
    var backend by remember { mutableStateOf<JcefReaderBackend?>(null) }
    var failed by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        // ★ CEF 初始化丢到 IO 线程
        val r = withContext(Dispatchers.IO) {
            runCatching {
                val b = JcefReaderBackend(installDir = installDir)
                b.selectionParser = { json -> parseDomSelection(json) }
                b.onSelection = { sel -> onSelectionJson(sel.text) }
                b.initialize()
                b
            }
        }
        r.onSuccess { b ->
            backend = b
            status = "Chromium 已就绪"
            detail = ""
            onBackendReady(b)
            // 加载文档：用内联 HTML（data URL 过长，写临时文件更稳）
            withContext(Dispatchers.IO) {
                runCatching {
                    val tmp = File.createTempFile("sm_read_", ".html")
                    tmp.writeText(html, Charsets.UTF_8)
                    b.load(docId, "file:///" + tmp.absolutePath.replace('\\', '/'), baseDir)
                }
            }
        }.onFailure { e ->
            failed = true
            status = "Chromium 初始化失败"
            detail = "${e::class.java.simpleName}: ${e.message}"
        }
    }

    DisposableEffect(Unit) {
        onDispose { runCatching { backend?.dispose() } }
    }

    Column(modifier.fillMaxSize()) {
        if (failed || backend == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(status, fontSize = 14.sp, color = AppTheme.colors.textPrimary)
                    if (detail.isNotEmpty()) {
                        Text(
                            detail,
                            fontSize = 11.sp,
                            color = if (failed) AppTheme.colors.danger else AppTheme.colors.textSecondary,
                            modifier = Modifier.padding(top = Sp.s)
                        )
                    }
                }
            }
        } else {
            val ui = backend?.uiComponent
            if (ui != null) {
                SwingPanel(
                    factory = { ui },
                    modifier = Modifier.weight(1f).fillMaxWidth()
                )
            } else {
                Text(status, fontSize = 12.sp, modifier = Modifier.padding(Sp.m))
            }
        }
    }
}

/** 把 JS 桥传来的 JSON 解析成 DomSelection（自己写最小解析，不引 JSON 库） */
private fun parseDomSelection(json: String): com.supermemo.core.DomSelection? {
    fun str(key: String): String? {
        val k = "\"$key\""
        val i = json.indexOf(k)
        if (i < 0) return null
        val colon = json.indexOf(':', i + k.length)
        if (colon < 0) return null
        var j = colon + 1
        while (j < json.length && json[j].isWhitespace()) j++
        if (j >= json.length || json[j] != '"') return null
        j++
        val sb = StringBuilder()
        while (j < json.length) {
            val c = json[j]
            if (c == '\\' && j + 1 < json.length) {
                val n = json[j + 1]
                sb.append(
                    when (n) {
                        'n' -> '\n'; 't' -> '\t'; 'r' -> '\r'
                        '"' -> '"'; '\\' -> '\\'; '/' -> '/'
                        'u' -> { j += 4; ' ' }
                        else -> n
                    }
                )
                j += 2
                continue
            }
            if (c == '"') break
            sb.append(c)
            j++
        }
        return sb.toString()
    }

    fun num(key: String): Int? {
        val k = "\"$key\""
        val i = json.indexOf(k)
        if (i < 0) return null
        val colon = json.indexOf(':', i + k.length)
        if (colon < 0) return null
        val m = Regex("""-?\d+""").find(json, colon)
        return m?.value?.toIntOrNull()
    }

    val text = str("text") ?: return null
    val start = num("start") ?: return null
    val end = num("end") ?: return null
    return com.supermemo.core.DomSelection(
        text = text,
        startCodepoint = start,
        endCodepoint = end,
        html = str("html").orEmpty(),
        startNodePath = str("nodePath").orEmpty(),
        startOffsetInNode = num("offset") ?: 0,
        cfi = str("cfi").orEmpty()
    )
}

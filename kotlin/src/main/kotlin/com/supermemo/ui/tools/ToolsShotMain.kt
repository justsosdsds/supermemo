package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.ElementType
import com.supermemo.core.ThemeMode
import com.supermemo.engine.Analysis
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.CollectionComponentEditor
import com.supermemo.engine.ScriptEngine
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts
import kotlinx.coroutines.delay
import java.awt.Rectangle
import java.awt.Robot
import java.awt.Window as AwtWindow
import java.io.File
import javax.imageio.ImageIO
import org.jetbrains.skia.EncodedImageFormat

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Q 模块截图入口（不参与主程序；只给验收/报告用）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 用法：
 * ```
 * java -cp <runtimeCp> com.supermemo.ui.tools.ToolsShotMainKt --page=script \
 *      --out=C:\sm19probe\shots_kotlin
 * ```
 * 打开一个窗口 → 显示对应对话框 → 2 秒后用 [Robot] 把**对话框窗口**截图存 PNG
 * → 自动退出。数据全部来自 `C:\sm19probe\kt_runs\` 里的 EXTEST 副本，
 * 绝不写 `C:\supermemo\systems\`。
 *
 * 支持的 page：script / analysis / file / text / mail / layout / align / tile /
 * compsize / image / imgdown / localization / translation / commander /
 * url / choices / checks / input / info
 */
fun main(args: Array<String>) {
    val page = args.firstOrNull { it.startsWith("--page=") }?.substringAfter('=') ?: "script"
    val outDir = File(
        args.firstOrNull { it.startsWith("--out=") }?.substringAfter('=')
            ?: "C:\\sm19probe\\shots_kotlin"
    )
    val holdMs = args.firstOrNull { it.startsWith("--hold=") }?.substringAfter('=')?.toIntOrNull()
        ?: 2200
    outDir.mkdirs()

    val env = runCatching { ShotEnv.build() }.getOrElse {
        println("Q shot: env build failed: ${it.message}")
        null
    }
    println("Q shot: page=$page root=${env?.root?.path}")

    // 离屏渲染模式：完全不依赖窗口/屏幕，避免被别的进程窗口遮挡
    if (args.any { it == "--offscreen" }) {
        if (env == null) {
            println("Q shot: FAIL no env")
            return
        }
        runCatching { renderOffscreen(page, env, outDir, holdMs) }
            .onSuccess { println("Q shot: OK (offscreen) ${it.path} ${it.length()} bytes") }
            .onFailure { println("Q shot: FAIL offscreen ${it.message ?: it.javaClass.simpleName}") }
        return
    }

    application {
        val state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1360.dp, 900.dp)
        )
        Window(
            onCloseRequest = ::exitApplication,
            title = "SuperMemo · Kotlin Q 工具 · $page",
            state = state
        ) {
            AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
                Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                    if (env == null) {
                        androidx.compose.material.Text("EXTEST 不可用，无法截图")
                    } else {
                        ShotPage(page, env)
                    }
                }
            }
            LaunchedEffect(page) {
                delay(holdMs.toLong())
                bringDialogToFront()
                delay(350)
                val file = File(outDir, "q_${page}.png")
                val err = captureTopDialog(file)
                println(
                    if (err == null) "Q shot: OK ${file.path} ${file.length()} bytes"
                    else "Q shot: FAIL page=$page $err"
                )
                delay(250)
                exitApplication()
            }
        }
    }
}

@Composable
private fun ShotPage(page: String, env: ShotEnv) {
    when (page) {
        "script" -> ScriptEditorDialog(
            initialText = SHOT_SCRIPT,
            context = env.scriptContext(),
            onDismiss = {}
        )

        "analysis" -> AnalysisDialog(
            store = env.store,
            initialStaleDays = 60,
            onJump = {},
            onDismiss = {}
        )

        "file" -> FileBrowserDialog(
            initialDir = env.root.path,
            mode = FileBrowserMode.OPEN_FILE,
            filterText = "*.txt;*.htm",
            title = "文件浏览器（q_file）",
            onPick = {},
            onDismiss = {}
        )

        "text" -> TextImportDialog(
            writer = env.store,
            initialParentSlot = 1,
            initialFiles = listOf(env.sampleText.path),
            onDismiss = {}
        )

        "mail" -> MailImportDialog(
            writer = env.store,
            initialFolder = env.mailDir.path,
            onDismiss = {}
        )

        "layout" -> LayoutDialog(
            root = env.root.path,
            currentGeometry = { LayoutStore.Geometry(120, 80, 1180, 780) },
            onApply = {},
            onDismiss = {}
        )

        "align" -> AlignDialog(env.editor, env.slot, onDismiss = {})
        "tile" -> TileDialog(env.editor, env.slot, onDismiss = {})
        "compsize" -> ChangeCompSizeDialog(env.editor, env.slot, onDismiss = {})

        "image" -> ImageScalerDialog(initialFile = env.sampleImage.path, onDismiss = {})

        "imgdown" -> ImageDownDialog(
            collectionRoot = env.root.path,
            initialHtml = SHOT_IMG_HTML,
            onDismiss = {}
        )

        "localization" -> LocalizationDialog(collectionRoot = env.root.path, onDismiss = {})

        "translation" -> TranslationDialog(
            original = SHOT_TRANSLATION_ORIGINAL,
            initialTranslation = "",
            onDismiss = {}
        )

        "commander" -> CommanderDialog(
            iniFile = File(env.root, "sm19settings.ini"),
            onExecute = { cmd -> "已执行：$cmd" },
            onDismiss = {}
        )

        "url" -> UrlOpenDialog(
            bodyHtml = SHOT_IMG_HTML + "<a href=\"https://example.com/article\">article</a>",
            collectionRoot = env.root.path,
            onDismiss = {}
        )

        "choices" -> ChoicesDialog(
            message = "选择要导入的模板",
            choices = listOf("Article", "Item", "Item Picture", "Multiple Choice"),
            initialIndex = 0,
            onPick = { _, _ -> },
            onDismiss = {}
        )

        "checks" -> ChecksDialog(
            message = "选择要导出 CSV 的分析项",
            choices = listOf("重复内容", "孤儿元素", "过时元素", "结构问题"),
            initiallyChecked = setOf(0, 1),
            onConfirm = {},
            onDismiss = {}
        )

        "input" -> InputDialog(
            prompt = "输入新的元素标题（对应 uInputDlg）",
            initialText = "Kotlin 迁移阶段 4 · Q 模块",
            iniFile = File(env.root, "sm19settings.ini"),
            onConfirm = {},
            onDismiss = {}
        )

        "info" -> InfoDialog(
            message = "导入完成：新建 12 个元素。查看报告 https://example.com/report",
            kind = MsgKind.INFO,
            title = "SuperMemo · 信息",
            buttons = listOf("OK", "Copy"),
            onButton = {},
            onDismiss = {}
        )

        else -> androidx.compose.material.Text("未知 page：$page")
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  截图环境
// ══════════════════════════════════════════════════════════════════════════

private class ShotEnv(
    val root: File,
    val store: CollectionStore?,
    val editor: CollectionComponentEditor?,
    val slot: Int,
    val sampleText: File,
    val mailDir: File,
    val sampleImage: File
) {
    fun scriptContext(): ScriptEngine.ScriptContext {
        val s = store ?: return ScriptEngine.ScriptContext()
        val slotId = s.allSlots().firstOrNull {
            val e = s.element(it)
            e != null && (e.type == ElementType.TOPIC || e.type == ElementType.ITEM) && e.title.isNotBlank()
        } ?: return ScriptEngine.ScriptContext()
        val view = s.element(slotId) ?: return ScriptEngine.ScriptContext()
        return ScriptEngine.forElement(
            view,
            todayDayIndex = s.todayDayIndex(),
            source = "Wikipedia · Kotlin 迁移验收"
        )
    }

    companion object {
        fun build(): ShotEnv {
            val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
            require(src.isDirectory) { "EXTEST not found at $src" }
            val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
            val runRoot = File(probeRoot, "kt_runs")
            runRoot.mkdirs()
            val dest = File(
                runRoot,
                "KT_Q_SHOT_${ProcessHandle.current().pid()}_${System.nanoTime()}"
            )
            src.copyRecursively(dest, overwrite = true)
            val store = CollectionStore.open(dest.path)
            val editor = store?.let { CollectionComponentEditor.open(it) }
            var slot = 1
            if (store != null && editor != null) {
                val withComps = store.allSlots().firstOrNull { editor.components(it).size >= 2 }
                if (withComps != null) slot = withComps
            }

            // 文本导入样例（3 条 Q/A）
            val sampleText = File(dest, "_shot_q_import.txt")
            sampleText.writeText(
                """
                Q: Kotlin 迁移阶段 4 的 Q 模块是什么？
                A: 脚本编辑器、分析对话框、文件浏览器、导入类与小工具对话框。

                Q: 脚本引擎支持哪些扩展语法？
                A: Set 变量、If/Else/EndIf、While/EndWhile、For/Next，以及 %Title% 占位符。

                Q: 原版 uScriptEditor 执行脚本吗？
                A: 不执行。源码头注释写明没有解释器；本工程的执行模型是自造的。
                """.trimIndent(),
                Charsets.UTF_8
            )

            // 邮件样例
            val mailDir = File(dest, "_shot_q_mail")
            mailDir.mkdirs()
            File(mailDir, "kotlin_stage4_q.eml").writeBytes(
                (
                    "Subject: Kotlin 迁移阶段 4 · Q 模块\n" +
                        "From: lead@example.com\n" +
                        "To: agent@example.com\n" +
                        "Date: Wed, 03 Dec 2026 22:00:00 +0800\n" +
                        "Content-Type: text/plain; charset=utf-8\n" +
                        "\n" +
                        "Q 模块包含脚本编辑器、知识库健康分析、文件浏览器与导入类对话框。\n" +
                        "本邮件用于截图验收：标题取 Subject，正文取这里。\n"
                    ).toByteArray(Charsets.UTF_8)
            )
            File(mailDir, "outlook_binary.msg").writeBytes(
                byteArrayOf(
                    0xD0.toByte(), 0xCF.toByte(), 0x11, 0xE0.toByte(),
                    0xA1.toByte(), 0xB1.toByte(), 0x1A, 0xE1.toByte(), 0, 0, 0, 0
                )
            )

            // 图片样例（给 ImageScaler 截图；生成一张渐变图）
            val sampleImage = File(dest, "_shot_q_image.png")
            writeSampleImage(sampleImage)

            // 布局样例：EXTEST 的 collection.ini 只有 [Layouts] Default=Contents，
            // 没有对应几何。演示数据只写进这份**副本**，不碰原集合。
            runCatching {
                val iniFile = File(dest, "collection.ini")
                val ini = MiniIni.load(iniFile)
                if (ini.entries("Layouts").none { !it.first.equals("Default", true) }) {
                    ini.set("Layouts", "Contents", "0,0,1280,800")
                    ini.set("Layouts", "Study", "100,80,1180,780")
                    ini.set("Layouts", "Default", "Contents")
                    ini.save(iniFile)
                }
            }

            return ShotEnv(dest, store, editor, slot, sampleText, mailDir, sampleImage)
        }

        private fun writeSampleImage(file: File) {
            val w = 480
            val h = 300
            val img = java.awt.image.BufferedImage(w, h, java.awt.image.BufferedImage.TYPE_INT_RGB)
            val g = img.createGraphics()
            for (y in 0 until h) {
                val c = java.awt.Color(
                    (40 + 180 * y / h),
                    (90 + 100 * y / h),
                    (200 - 120 * y / h)
                )
                g.color = c
                g.drawLine(0, y, w, y)
            }
            g.color = java.awt.Color.WHITE
            g.font = java.awt.Font("SansSerif", java.awt.Font.BOLD, 28)
            g.drawString("SuperMemo · Q", 110, h / 2)
            g.dispose()
            ImageIO.write(img, "png", file)
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  离屏渲染（首选：不弹窗口、不受其它进程遮挡）
// ══════════════════════════════════════════════════════════════════════════

private fun renderOffscreen(page: String, env: ShotEnv, outDir: File, holdMs: Int): File {
    System.setProperty("skiko.renderApi", "SOFTWARE")
    val width = 1500
    val height = 1000
    val scene = ImageComposeScene(width, height, Density(1f)) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                ShotPage(page, env)
            }
        }
    }
    try {
        // 多渲染几帧，等布局/字体/弹层稳定（AlertDialog 的 popup 层也在同一 scene 里）
        var img = scene.render(0L)
        var t = 0L
        val frames = 6
        for (i in 0 until frames) {
            t += 16_000_000L
            img = scene.render(t)
        }
        // 让协程/LaunchedEffect（如果有）有机会跑完
        Thread.sleep(holdMs.toLong().coerceAtMost(800))
        t += 16_000_000L
        img = scene.render(t)
        val data = img.encodeToData(EncodedImageFormat.PNG)
            ?: error("skia PNG 编码失败")
        val file = File(outDir, "q_${page}.png")
        file.writeBytes(data.bytes)
        return file
    } finally {
        scene.close()
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  截图
// ══════════════════════════════════════════════════════════════════════════

/** Compose 的 AlertDialog 是独立的 AWT Dialog；把它抬到最前、摆到屏幕左上。 */
private fun bringDialogToFront() {
    runCatching {
        AwtWindow.getWindows().forEach {
            println(
                "Q shot window: ${it.javaClass.name} showing=${it.isShowing} " +
                    "bounds=${it.bounds} title=${runCatching { (it as? java.awt.Frame)?.title }.getOrNull()}"
            )
        }
        val dialogs = AwtWindow.getWindows().filterIsInstance<java.awt.Dialog>()
            .filter { it.isShowing && it.width > 200 && it.height > 150 }
        val dlg = dialogs.maxByOrNull { it.width.toLong() * it.height } ?: return
        val screen = java.awt.Toolkit.getDefaultToolkit().screenSize
        val maxW = (screen.width - 120).coerceAtLeast(640)
        val maxH = (screen.height - 120).coerceAtLeast(480)
        val w = dlg.width.coerceAtMost(maxW)
        val h = dlg.height.coerceAtMost(maxH)
        dlg.setSize(w, h)
        dlg.setLocation(70, 40)
        dlg.isAlwaysOnTop = true
        dlg.toFront()
        dlg.requestFocus()
        println("Q shot dialog: ${dlg.javaClass.name} bounds=${dlg.bounds} screen=$screen")
    }
}

/** 截「最上层对话框」的屏幕区域；没有对话框时退化为截整个主窗口。 */
private fun captureTopDialog(file: File): String? {
    return runCatching {
    val dialogs = AwtWindow.getWindows().filterIsInstance<java.awt.Dialog>()
        .filter { it.isShowing && it.width > 200 && it.height > 150 }
        val target = dialogs.maxByOrNull { it.width.toLong() * it.height }
            ?: return "没有找到对话框窗口（AWT Dialog）"
        val b: Rectangle = target.bounds
        val img = Robot().createScreenCapture(b)
        ImageIO.write(img, "png", file)
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }
}

// ══════════════════════════════════════════════════════════════════════════
//  截图用样例文本
// ══════════════════════════════════════════════════════════════════════════

private val SHOT_SCRIPT = """
    ; Q 模块脚本编辑器演示：用当前元素的数据跑一遍
    Set ${'$'}n = 1
    Label again
    If ${'$'}n <= 2
      Message 第${'$'}n 遍：%Title%
    Else
      Message 完成（%Type%，第 ${'$'}n 遍）
    EndIf
    Set ${'$'}n = ${'$'}n + 1
    If ${'$'}n < 4
      Goto again
    EndIf
    TextOut 1 来源：%Source%
    For ${'$'}i = 1 To 2
      Message 循环 ${'$'}i：%BodyText%
    Next
""".trimIndent()

private const val SHOT_IMG_HTML =
    "<P>正文示例：<IMG SRC=\"http://example.com/diagram.png\"> " +
        "<img src=\"C:\\\\sm19probe\\\\shots_kotlin\\\\q_image.png\"></P>"

private const val SHOT_TRANSLATION_ORIGINAL =
    "A-Factor 决定间隔增长的倍率；遗忘指数（Forgetting index）是允许遗忘的百分比。\n" +
        "Topic 的默认 AF 锚点是 1.01，Item 的默认 AF 是 3.92。"

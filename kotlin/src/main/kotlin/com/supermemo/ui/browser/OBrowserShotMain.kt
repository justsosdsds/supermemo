package com.supermemo.ui.browser

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.WindowState
import androidx.compose.ui.window.application
import com.supermemo.core.ElementType
import com.supermemo.core.ThemeMode
import com.supermemo.engine.Search
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  O 模块界面演示 / 截图入口（独立 `main`，不参与主程序）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 与 K / M 模块的 `*ShotMain` 同一套路：主窗口还没把这些对话框接进菜单，
 * 这里起一个独立窗口，在**真实 EXTEST 副本**上跑查找 / 替换 / 可视化 / 选目标。
 *
 * ```
 *   java -cp <runtime classpath> com.supermemo.ui.browser.OBrowserShotMainKt find
 *   java ... findcn | replace | applied | visual | target
 * ```
 *
 * 数据来源：`%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制到
 * `%SM19_PROBE%\KT_O_SHOT_<mode>_<pid>`；所有写操作只在这份副本上做 ——
 * **绝不写 `C:\supermemo\systems\`**。
 *
 * 窗口标题里带 `Kotlin O` 标记，截图脚本按它 find 窗口。
 *
 * 控制台会打印引擎证据（命中数 / 预览处数 / 写盘结果），截图脚本把 stdout
 * 存到 `work/ocheck/shot_<mode>.log`。
 */
object OBrowserShotMain {

    @JvmStatic
    fun main(args: Array<String>) {
        val mode = args.firstOrNull() ?: "find"
        val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
        val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
        probeRoot.mkdirs()
        val dest = File(probeRoot, "KT_O_SHOT_${mode}_${ProcessHandle.current().pid()}")
        if (!dest.isDirectory) {
            require(src.isDirectory) { "EXTEST not found at $src" }
            src.copyRecursively(dest, overwrite = true)
            val kno = File(src.parentFile, src.name + ".Kno")
            if (kno.isFile) kno.copyTo(File(dest.parentFile, dest.name + ".Kno"), overwrite = true)
        }

        val controller = AppController()
        controller.openCollection(dest.path)
        println("O shot: mode=$mode root=${dest.path} reader=${controller.reader != null} writer=${controller.writer != null}")

        // 造一个中文元素（只在副本上），让中文查找/替换有真实命中
        seedChinese(controller)

        // 引擎证据（截图脚本会存 stdout 作为日志）
        run {
            val query = Search.Query(text = "paragraph", field = Search.Field.BODY)
            val hits = Search.search(controller.reader!!, query, Search.Scope.ALL)
            println("FIND \"paragraph\": elements=${hits.size} occurrences=${hits.sumOf { it.titleMatches.size + it.bodyMatches.size }}")
            println("FIND slots=" + hits.joinToString(" ") { "#${it.slot}(${it.bodyMatches.size})" })
        }
        run {
            val query = Search.Query(text = "paragraph", field = Search.Field.BODY, caseSensitive = true)
            val hits = Search.search(controller.reader!!, query, Search.Scope.ALL)
            println("FIND case-sensitive \"paragraph\": elements=${hits.size}")
        }
        run {
            val query = Search.Query(text = "中文", field = Search.Field.BOTH)
            val hits = Search.search(controller.reader!!, query, Search.Scope.ALL)
            println("FIND \"中文\": elements=${hits.size} titles=" +
                hits.count { it.inTitle } + " bodies=" + hits.count { it.inBody } +
                " slots=" + hits.joinToString(" ") { "#${it.slot}" })
        }
        run {
            val query = Search.Query(text = "paragraph", field = Search.Field.BODY)
            val plan = Search.planReplace(controller.reader!!, query, "PARAGRAPH", Search.Scope.ALL)
            println("PLAN paragraph->PARAGRAPH: slots=${plan.slots} replacements=${plan.totalReplacements}")
            for (e in plan.entries) {
                println("  #${e.slot} \"${e.title.take(30)}\" body=${e.bodyCount} -> sample: " +
                    (e.previews.firstOrNull()?.let { "${it.before} ==> ${it.after}" } ?: ""))
            }
            if (mode == "applied") {
                val report = Search.applyReplace(controller.writer!!, plan)
                println("APPLY: ok=${report.ok} slots=${report.slotsChanged} occurrences=${report.occurrences} " +
                    "msg=${report.message} err=${report.error}")
                controller.refreshCollection()
                val again = Search.search(
                    controller.reader!!,
                    Search.Query(text = "PARAGRAPH", field = Search.Field.BODY),
                    Search.Scope.ALL
                )
                println("AFTER find \"PARAGRAPH\": elements=${again.size} " +
                    "occurrences=${again.sumOf { it.bodyMatches.size }}")
            }
        }

        val state = WindowState(
            position = WindowPosition(30.dp, 20.dp),
            size = DpSize(1260.dp, 900.dp)
        )
        application {
            Window(
                onCloseRequest = ::exitApplication,
                title = "SuperMemo · Kotlin O · 查找 / 替换 / 可视化 / 选目标 (${mode})",
                state = state
            ) {
                AppTheme(
                    mode = ThemeMode.LIGHT,
                    uiFont = controller.settings.uiFont,
                    fontScale = 1.0f
                ) {
                    Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                        when (mode) {
                            "find" -> FindDialog(
                                controller = controller,
                                onDismiss = ::exitApplication,
                                initialQuery = "paragraph",
                                runOnStart = true
                            )

                            "findcn" -> FindDialog(
                                controller = controller,
                                onDismiss = ::exitApplication,
                                initialQuery = "中文",
                                initialField = Search.Field.BOTH,
                                runOnStart = true
                            )

                            "replace" -> ReplaceDialog(
                                controller = controller,
                                onDismiss = ::exitApplication,
                                initialQuery = "paragraph",
                                initialReplacement = "PARAGRAPH",
                                initialField = Search.Field.BODY,
                                autoPreview = true
                            )

                            "visual" -> VisualBrowser(
                                controller = controller,
                                onOpenElement = { controller.selectSlot(it) },
                                columns = 3,
                                onClose = ::exitApplication
                            )

                            "target" -> TargetPickerDialog(
                                controller = controller,
                                title = "选择要链接的目标元素",
                                hint = "树 + 搜索；双击直接确认。供 LinkPanel / 知识树拖拽复用。",
                                excludeSlots = setOf(1),
                                onPick = { slot -> controller.note("已选目标 #$slot") },
                                onDismiss = ::exitApplication
                            )

                            "targetsearch" -> TargetPickerDialog(
                                controller = controller,
                                title = "选择要链接的目标元素",
                                hint = "搜索框里输入「BBB」→ 只留标题命中的元素。",
                                excludeSlots = setOf(1),
                                initialQuery = "BBB",
                                onPick = { slot -> controller.note("已选目标 #$slot") },
                                onDismiss = ::exitApplication
                            )

                            "browser" -> BrowserScreen(
                                controller = controller,
                                onOpenElement = { controller.selectSlot(it) },
                                onClose = ::exitApplication
                            )

                            "applied" -> FindDialog(
                                controller = controller,
                                onDismiss = ::exitApplication,
                                initialQuery = "PARAGRAPH",
                                runOnStart = true
                            )

                            else -> FindDialog(
                                controller = controller,
                                onDismiss = ::exitApplication,
                                initialQuery = "paragraph",
                                runOnStart = true
                            )
                        }
                    }
                }
            }
        }
    }

    /** 在副本上造一个中文元素 + 中文正文（走事务，仅供演示/截图） */
    private fun seedChinese(controller: AppController) {
        val w = controller.writer ?: return
        if (controller.reader?.allSlots()?.any { controller.titleOf(it).contains("中文检索示例") } == true) {
            return
        }
        runCatching {
            w.transaction {
                createElement(
                    parentSlot = 7,
                    type = ElementType.TOPIC,
                    title = "中文检索示例：可视化浏览器与目标选择",
                    body = "<P>这是正文里的中文关键词 supermemo，用来验证查找与替换的偏移与标签安全。</P>"
                )
            }
            controller.refreshCollection()
            println("seed: created Chinese demo element, slots=" + controller.reader?.allSlots())
        }.onFailure { println("seed failed: ${it.message}") }
    }
}

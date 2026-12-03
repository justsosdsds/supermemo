package com.supermemo.ui.import

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.lightColors
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultBackupService
import java.io.File

/**
 * H 模块的独立演示 / 截图入口。
 *
 * 不依赖 `MainScreen` / `AppController`（那两处由别的模块持有），所以 H 的界面
 * 可以单独编译、单独跑、单独截图；集成时 lead 只要把三个 `*Dialog(...)` 接到菜单上。
 *
 * ```
 * java -cp <runtimeClasspath> com.supermemo.ui.import.ImportExportDemoKt import  C:\coll
 * java -cp <runtimeClasspath> com.supermemo.ui.import.ImportExportDemoKt export  C:\coll
 * java -cp <runtimeClasspath> com.supermemo.ui.import.ImportExportDemoKt backup  C:\coll
 * ```
 *
 * 参数 2 省略时用 `C:\sm19probe\ui_collections\H_ui\EXTEST_H`（EXTEST 的副本，
 * 演示会真的写这个副本；**绝不**碰 `C:\supermemo\systems\` 原集合）。
 */
fun main(args: Array<String>) = application {
    val mode = (args.getOrNull(0) ?: "import").removePrefix("--").lowercase()
    val root = args.getOrNull(1) ?: "C:\\sm19probe\\ui_collections\\H_ui\\EXTEST_H"
    val store = remember { CollectionStore.open(root) }
    val demoRoot = remember { File("C:\\sm19probe\\H_demo").apply { mkdirs() } }
    val backupService = remember { store?.let { DefaultBackupService.forReader(it) } }
    val backupDir = remember { File(demoRoot, "backups").apply { mkdirs() }.path }

    // 演示数据只写 C:\sm19probe\H_demo\*，不进仓库
    val importFiles = remember {
        val dir = File(demoRoot, "import_src").apply { mkdirs() }
        listOf(
            "demo_01.txt" to "Incremental reading\nIncremental reading turns articles into questions.\n" +
                "It is a core SuperMemo technique.",
            "demo_02.txt" to "间隔重复\n间隔重复（spaced repetition）把复习安排在遗忘临界点。\n\n" +
                "第二段：这篇演示文档会按段落拆成两个元素。",
            "demo_03.txt" to "Cloze deletion\nA cloze deletion hides a word [...] and asks you to recall it."
        ).map { (name, text) ->
            File(dir, name).also { if (!it.isFile) it.writeText(text, Charsets.UTF_8) }
        }
    }
    val exportDir = remember { File(demoRoot, "export_out").apply { mkdirs() }.path }

    // backup 模式：准备两个真实备份，列表才有内容可看
    remember {
        if (mode == "backup" && backupService != null &&
            backupService.listBackups(backupDir).isEmpty()
        ) {
            backupService.backup(backupDir)
            backupService.backup(backupDir)
        }
        true
    }

    Window(
        onCloseRequest = ::exitApplication,
        title = "H Demo · 导入导出 / 备份恢复 · $mode",
        state = rememberWindowState(
            position = androidx.compose.ui.window.WindowPosition(0.dp, 0.dp),
            width = 1040.dp,
            height = 1000.dp
        )
    ) {
        MaterialTheme(
            colors = lightColors(
                primary = Color(0xFF1976D2),
                primaryVariant = Color(0xFF0D47A1),
                secondary = Color(0xFF00897B),
                background = Color(0xFFF4F6F9),
                surface = Color.White,
                error = Color(0xFFC62828),
                onPrimary = Color.White,
                onSecondary = Color.White,
                onBackground = Color(0xFF1D2733),
                onSurface = Color(0xFF1D2733),
                onError = Color.White
            )
        ) {
            Surface(color = MaterialTheme.colors.background) {
                Column(Modifier.fillMaxSize().padding(20.dp)) {
                    Text(
                        "H 模块 · 导入 / 导出 / 备份恢复",
                        fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colors.onBackground
                    )
                    Text(
                        "模式 = $mode    集合 = $root",
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = MaterialTheme.colors.onBackground.copy(alpha = 0.55f)
                    )
                    Spacer(Modifier.height(12.dp))
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .weight(1f)
                            .background(MaterialTheme.colors.surface, RoundedCornerShape(12.dp))
                            .border(1.dp, MaterialTheme.colors.onSurface.copy(alpha = 0.14f), RoundedCornerShape(12.dp))
                            .padding(18.dp)
                    ) {
                        when (mode) {
                            "export" -> ExportDialogBody(
                                reader = store,
                                initialSlots = listOf(2, 4),
                                initialTargetDir = exportDir,
                                initialFormat = "html",
                                autoRun = true
                            )

                            "backup" -> BackupDialogBody(
                                service = backupService,
                                collectionRoot = root,
                                initialBackupDir = backupDir,
                                initialSelectedPath = backupService?.listBackups(backupDir)?.firstOrNull()?.path,
                                showRestoreConfirm = true,
                                autoRefresh = true
                            )

                            else -> ImportDialogBody(
                                writer = store,
                                initialParentSlot = 7,
                                initialSources = importFiles.map { it.path },
                                initialKind = com.supermemo.core.ImportKind.TEXT,
                                autoPreview = true,
                                maxHeight = 760.dp
                            )
                        }
                    }
                }
            }
        }
    }
}

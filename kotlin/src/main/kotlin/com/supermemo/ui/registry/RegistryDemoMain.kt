package com.supermemo.ui.registry

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.RegistryFamily
import com.supermemo.core.ThemeMode
import com.supermemo.engine.DefaultSettingsStore
import com.supermemo.engine.RegistryAdminImpl
import com.supermemo.ui.settings.OptionsCatalog
import com.supermemo.ui.settings.OptionsDialog
import com.supermemo.ui.settings.OptionsGroup
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  L 模块界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════
 *
 * 主窗口（`MainScreen.kt` / `ui/SettingsDialog.kt`）属于 C 模块，L 模块无权改；
 * 为了能在**真实 EXTEST 数据**上验收两个新界面，这里起一个独立窗口：
 *
 * ```
 *   java -cp <runtimeCp> com.supermemo.ui.registry.RegistryDemoMainKt options LEARNING
 *   java -cp <runtimeCp> com.supermemo.ui.registry.RegistryDemoMainKt options INTERFACE
 *   java -cp <runtimeCp> com.supermemo.ui.registry.RegistryDemoMainKt registry TEXT
 *   java -cp <runtimeCp> com.supermemo.ui.registry.RegistryDemoMainKt verify
 * ```
 *
 * 数据来源：把 `%SM19_EXTEST%`（默认 `C:\supermemo\systems\EXTEST`）复制到
 * `%SM19_PROBE%\kt_runs\KT_L_DEMO_<pid>_<nano>`，所有读写只在这份副本上做 ——
 * **绝不写 `C:\supermemo\systems\`**。
 */
object RegistryDemoMain {
    @JvmStatic
    fun main(args: Array<String>) {
        val mode = args.getOrNull(0)?.lowercase() ?: "options"
        val arg2 = args.getOrNull(1)
        val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
        val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
        val runRoot = File(probeRoot, "kt_runs")
        runRoot.mkdirs()
        val dest = File(runRoot, "KT_L_DEMO_${mode}_${ProcessHandle.current().pid()}_${System.nanoTime()}")
        if (!dest.isDirectory) {
            require(src.isDirectory) { "EXTEST not found at $src" }
            src.copyRecursively(dest, overwrite = true)
        }
        val settingsDir = File(runRoot, "KT_L_SETTINGS_${ProcessHandle.current().pid()}_${System.nanoTime()}")
        val admin = RegistryAdminImpl(dest.path)
        val store = DefaultSettingsStore(settingsDir)

        val family = RegistryFamily.values().firstOrNull { it.fileName.equals(arg2, ignoreCase = true) }
            ?: RegistryFamily.TEXT
        val group = OptionsGroup.values().firstOrNull { it.name.equals(arg2, ignoreCase = true) }
            ?: OptionsGroup.LEARNING

        println("L demo: mode=$mode group=$group family=${family.fileName} root=${dest.path}")
        println("settings file: ${store.file}")
        println("ini-backed options: " + OptionsCatalog.iniBackedFields.joinToString { it.id })
        val fromIni = store.readFromCollection(dest.path)
        println(
            "readFromCollection: fi=${fromIni?.defaultForgettingIndex} " +
                "autoPostpone=${fromIni?.autoPostponeEnabled} autoSort=${fromIni?.autoSortQueue}"
        )
        println("Learning keys: " + DefaultSettingsStore.readSection(dest.path, "Learning"))
        for (f in RegistryFamily.values()) {
            val ms = admin.members(f)
            println("registry ${f.fileName}: total=${ms.size} live=${ms.count { it.isLive }}")
        }
        val problems = admin.verify()
        println("verify problems=${problems.size}" + if (problems.isEmpty()) "" else ": ${problems.take(8)}")

        application {
            Window(
                onCloseRequest = ::exitApplication,
                title = "SuperMemo · Kotlin L 设置与注册表",
                state = rememberWindowState(
                    position = WindowPosition(20.dp, 10.dp),
                    size = DpSize(1480.dp, 960.dp)
                )
            ) {
                AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
                    DemoRoot(
                        mode = mode,
                        group = group,
                        family = family,
                        admin = admin,
                        store = store,
                        collectionRoot = dest.path,
                        onExit = { exitApplication() }
                    )
                }
            }
        }
    }
}

@Composable
private fun DemoRoot(
    mode: String,
    group: OptionsGroup,
    family: RegistryFamily,
    admin: RegistryAdminImpl,
    store: DefaultSettingsStore,
    collectionRoot: String,
    onExit: () -> Unit
) {
    Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
        if (mode == "registry" || mode == "verify" || mode == "member") {
            RegistryBrowser(
                admin = admin,
                modifier = Modifier.fillMaxSize(),
                initialFamily = family
            )
        }
        // options 模式：背景保持纯色，遮罩下的层次由对话框本身制造（截图更干净）
        if (mode == "options" || mode == "settings") {
            OptionsDialog(
                store = store,
                collectionRoot = collectionRoot,
                initialGroup = group,
                onApplied = { println("saved settings: $it") },
                onDismiss = onExit
            )
        }
        if (mode == "verify") {
            RegistryVerify(admin = admin, onDismiss = onExit)
        }
        if (mode == "member") {
            val member = remember(admin) { admin.member(RegistryFamily.TEXT, 4) }
            if (member != null) {
                MemberEditor(
                    admin = admin,
                    family = RegistryFamily.TEXT,
                    member = member,
                    onSaved = { ok, text -> println("member editor saved=$ok: $text") },
                    onDismiss = onExit
                )
            }
        }
    }
}

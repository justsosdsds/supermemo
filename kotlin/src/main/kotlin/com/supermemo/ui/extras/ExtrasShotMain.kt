package com.supermemo.ui.extras

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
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
import com.supermemo.engine.PlanService
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  R 模块（最后 10 个窗体）界面演示 / 截图入口（不参与主程序）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 与 K/M/Q 的 ShotMain 同一套路：把 `%SM19_EXTEST%`（默认
 * `C:\supermemo\systems\EXTEST`）复制到
 * `%SM19_PROBE%\kt_runs\KT_R_SHOT_<mode>_<pid>`，所有读取/写入只在这份副本上做
 * —— **绝不写 `C:\supermemo\systems\`**。
 *
 * 用法：
 * ```
 *   java -cp <classes+compose> com.supermemo.ui.extras.ExtrasShotMainKt mercy
 *   ... mercyopt | sim | tasklist | hit | stylesheet | spell | plan | nav
 * ```
 */
fun main(args: Array<String>) = application {
    val mode = args.firstOrNull() ?: "mercy"
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    val runRoot = File(probeRoot, "kt_runs")
    runRoot.mkdirs()
    val dest = File(runRoot, "KT_R_SHOT_${mode}_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST 不存在：$src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val store = CollectionStore.open(dest.path)
    val prefs = ExtrasPrefs(File(dest, "extras-demo.properties"))
    // 让 Mercy 预览图能看出「峰值下降」：演示参数 4/天 × 3 天
    if (mode == "mercy") {
        prefs.put("mercyForm.items", 4)
        prefs.put("mercyForm.resched", 3)
        prefs.put("mercyForm.gather", 10)
        prefs.save()
    }
    // 演示数据（只写副本）：计划日程 + 一份已保存的样式表
    if (mode == "plan") {
        val plans = File(dest, "plans")
        plans.mkdirs()
        File(plans, "Demo schedule.txt").writeText(
            "[Length]\r\nHours=16\r\n[Schedule]\r\n" +
                "Activity1=0 09:00 Read a book\r\n" +
                "Activity2=0 10:30 Write report\r\n" +
                "Activity3=0 14:00 Review cards\r\n",
            Charsets.UTF_8
        )
    }
    if (mode == "stylesheet") {
        val demo = StylesheetStore(dest, prefs)
        demo.save(
            "Cloze",
            CssStyle(
                fontName = "Georgia", fontSizePx = 15,
                fontColor = 0x800000, backgroundColor = 0xE0F8FF
            )
        )
    }
    println("R shot: mode=$mode root=${dest.path} store=${store != null}")

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin R 最后 10 窗体 —— $mode",
        state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1500.dp, 1000.dp)
        )
    ) {
        ShotRoot(store, dest, prefs, mode)
    }
}

@Composable
private fun ShotRoot(
    store: CollectionStore?,
    root: File,
    prefs: ExtrasPrefs,
    mode: String
) {
    var slot by remember {
        // 选一个有父元素/正文的槽位（EXTEST 里 1 是根，9/10/11 常见子元素）
        mutableStateOf(store?.allSlots()?.firstOrNull { it !in listOf(1, 2) } ?: 1)
    }
    val planner = remember(store) { store?.let { PlanService(it) } }
    val ancestors = remember(store, slot) {
        store?.let { runCatching { AncestorsModel.chain(it, slot) }.getOrDefault(emptyList()) }
            ?: emptyList()
    }
    val back = remember {
        BackStack(initial = 1).also {
            it.push(3); it.push(9); it.push(slot)
        }
    }

    AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
            Column(Modifier.fillMaxSize().padding(Sp.l)) {
                Text(
                    "R · 最后 10 个窗体 —— ${mode}（真实 EXTEST 副本；${store?.allSlots()?.size ?: 0} 个元素）",
                    fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppTheme.colors.textPrimary
                )
                Spacer(Modifier.height(Sp.s))
                CardPanel(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(Sp.s)) {
                        Text("字段口径：+20 = 上次重复，下次到期 = +20 + +16 interval",
                            fontSize = 11.sp, color = AppTheme.colors.textSecondary)
                        Spacer(Modifier.height(Sp.xs))
                        if (mode == "nav") {
                            Text("Ancestors（uAncestors）：slot #$slot 的祖先链", fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium)
                            AncestorsBar(nodes = ancestors, onOpen = { t -> slot = t })
                            Spacer(Modifier.height(Sp.s))
                            Text("Back（uBack）：前进/后退栈", fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium)
                            BackForwardBar(stack = back, onNavigate = { s -> slot = s })
                        } else {
                            Text("演示模式 $mode：对话框见下方", fontSize = 11.5.sp,
                                color = AppTheme.colors.textSecondary)
                        }
                    }
                }
            }

            when (mode) {
                "mercy" -> MercyDialog(
                    reader = store,
                    writer = store,
                    collectionRoot = root,
                    prefs = prefs,
                    onDismiss = {}
                )
                "mercyopt" -> MercyOptionsDialog(
                    collectionRoot = root, prefs = prefs, onDismiss = {}
                )
                "sim" -> LearnSimDialog(reader = store, onDismiss = {}, runOnStart = true)
                "tasklist" -> TasklistEditorDialog(collectionRoot = root, onDismiss = {})
                "hit" -> HitEditorDialog(
                    collectionRoot = root, slot = slot, prefs = prefs,
                    initialPoints = listOf(
                        HitPoint(90, 70), HitPoint(420, 60),
                        HitPoint(470, 250), HitPoint(140, 280)
                    ),
                    onDismiss = {}
                )
                "stylesheet" -> StylesheetEditorDialog(collectionRoot = root, prefs = prefs, onDismiss = {})
                "spell" -> SpellDialog(
                    reader = store,
                    originalText = "<p>The quick brown fox jumps over the lazy dog. " +
                        "This sentense has teh recieve speling mistakes.</p>",
                    onReplace = {},
                    onDismiss = {},
                    userDictionaryFile = File(root, "spell-user-demo.txt")
                )
                "plan" -> PlanParamDialog(planner = planner, prefs = prefs, onDismiss = {})
                else -> Unit
            }
        }
    }
}

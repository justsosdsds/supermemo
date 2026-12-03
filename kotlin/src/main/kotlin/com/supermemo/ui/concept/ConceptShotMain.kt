package com.supermemo.ui.concept

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowPosition
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import com.supermemo.core.RegistryFamily
import com.supermemo.core.ThemeMode
import com.supermemo.engine.KnowledgeStore
import com.supermemo.engine.RegistryAdminImpl
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.UiFonts
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════
 *  概念图 / 概念编辑器 演示截图入口（P 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * ```
 *   java -cp <classes+jars> com.supermemo.ui.concept.ConceptShotMainKt map|editor|select
 * ```
 *
 * 数据：复制 EXTEST 到 `%SM19_PROBE%\KT_P_CONCEPT_<mode>_<pid>`，然后**用真实
 * KnowledgeStore 写操作**在副本上建两层概念（slot 2 / 7 各自成为概念，挂上自己的
 * 子元素），再把概念名改成中文（RegistryAdmin → Concept 成员文本）。
 * 这样截图里的图与成员列表都是真实引擎写出来的，不是界面假数据。
 */
fun main(args: Array<String>) = application {
    val mode = args.firstOrNull() ?: "map"
    val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
    val probeRoot = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")
    probeRoot.mkdirs()
    val dest = File(probeRoot, "KT_P_CONCEPT_${mode}_${ProcessHandle.current().pid()}")
    if (!dest.isDirectory) {
        require(src.isDirectory) { "EXTEST not found at $src" }
        src.copyRecursively(dest, overwrite = true)
    }
    val seed = seedConcepts(dest, withLink = mode == "link")
    println("P concept shot: mode=$mode root=${dest.path} seed=$seed")

    val controller = remember {
        AppController().also { c ->
            c.openCollection(dest.path)
            if (mode == "link") c.selectSlot(2)
        }
    }

    Window(
        onCloseRequest = ::exitApplication,
        title = "SuperMemo · Kotlin P 概念图 · $mode",
        alwaysOnTop = true,
        state = rememberWindowState(
            position = WindowPosition(20.dp, 10.dp),
            size = DpSize(1500.dp, 1000.dp)
        )
    ) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                when (mode) {
                    "editor" -> ConceptEditorPanel(controller, Modifier.fillMaxSize())
                    "select" -> SelectDemo(controller)
                    "link" -> LinkParamPanel(controller, Modifier.fillMaxSize())
                    else -> ConceptMapPanel(controller, Modifier.fillMaxSize())
                }
            }
        }
    }
}

@androidx.compose.runtime.Composable
private fun SelectDemo(controller: AppController) {
    val concepts = remember(controller.revision) {
        runCatching { controller.knowledge?.allConcepts() }.getOrNull().orEmpty()
    }
    Column(Modifier.fillMaxSize().padding(Sp.xl)) {
        SectionTitle("概念选择框 · 可搜索下拉（uConceptSelectBox）")
        Spacer(Modifier.height(Sp.s))
        CardPanel(Modifier.fillMaxWidth()) {
            Column(Modifier.fillMaxWidth()) {
                ConceptSelectBox(
                    concepts = concepts,
                    selectedSlot = concepts.getOrNull(1)?.slot ?: 0,
                    onSelect = {},
                    allowNone = true,
                    noneLabel = "（无概念）",
                    initiallyExpanded = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Spacer(Modifier.height(Sp.m))
                androidx.compose.material.Text(
                    "输入框按概念名 / 槽位过滤；第一项可选的「（无概念）」返回槽位 0。" +
                        "数据来自 KnowledgeStore.allConcepts()（真实 Concept 注册表）。",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textSecondary
                )
            }
        }
    }
}

/** 用真实引擎在副本上建两层概念并改中文名 */
private fun seedConcepts(root: File, withLink: Boolean = false): String {
    val store = KnowledgeStore.open(root.path) ?: return "KnowledgeStore.open failed"
    val ops = listOf(
        2 to 2, 3 to 2, 4 to 2,
        7 to 7, 8 to 7, 9 to 7, 10 to 7, 11 to 7
    )
    var ok = 0
    for ((slot, concept) in ops) {
        if (store.setConcept(slot, concept)) ok++
    }
    val admin = RegistryAdminImpl(root.path)
    fun rename(owner: Int, name: String): Boolean {
        val m = admin.members(RegistryFamily.CONCEPT)
            .firstOrNull { it.isLive && it.ownerElement == owner } ?: return false
        return admin.updateMemberText(RegistryFamily.CONCEPT, m.memberId, name)
    }
    val r1 = rename(2, "第二段概念")
    val r2 = rename(7, "第三段概念")
    val linked = if (withLink) store.addLink(2, 9, "段落 ↔ 第三段") else false
    return "concepts=$ok/${ops.size} rename2=$r1 rename7=$r2 link=$linked"
}

package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  窗口布局（`uLayoutDlg` 15h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uLayoutDlg.pas` 的真相：不是「组件对齐/分布」，而是**元素窗口的几何
 * 布局预设**，存在集合的 `collection.ini`：
 *
 * ```ini
 * [Layouts]
 * Default=Contents
 * Contents=0,0,800,600
 * Study=100,80,1200,800
 * ```
 * 原版行为（逐条对照）：
 *   · DoShow 读 `[Layouts]` 列出全部布局，两个标签显示 Default / Current；
 *   · Apply：把元素窗口摆到该几何；
 *   · Save：问名字，把**当前**元素窗口几何写进去；
 *   · Default：把 `Default` 改成选中项；
 *   · Delete：先确认再删键；
 *   · UseEsc：勾着时按 Esc = 应用默认布局并关闭。
 *
 * 本文件实现能确定的部分：[LayoutStore] 读写 `collection.ini` 的 `[Layouts]`
 * （值格式 `Left,Top,Width,Height`；`Default` 是布局名而不是几何）。
 * 「当前元素窗口几何」在 Compose 里由调用方提供（[currentGeometry] 回调）——
 * 对话框不猜窗口尺寸。
 */
object LayoutStore {

    const val SECTION = "Layouts"
    const val DEFAULT_KEY = "Default"

    data class Geometry(val left: Int, val top: Int, val width: Int, val height: Int) {
        fun serialize(): String = "$left,$top,$width,$height"

        companion object {
            /** 解析 `Left,Top,Width,Height`；不合法返回 null（不瞎猜）。 */
            fun parse(s: String): Geometry? {
                val parts = s.split(',').map { it.trim() }
                if (parts.size != 4) return null
                val n = parts.map { it.toIntOrNull() ?: return null }
                if (n[2] <= 0 || n[3] <= 0) return null
                return Geometry(n[0], n[1], n[2], n[3])
            }
        }
    }

    data class Snapshot(
        val layouts: Map<String, Geometry>,
        val defaultName: String
    ) {
        fun geometryOf(name: String): Geometry? = layouts[name]
        val names: List<String> get() = layouts.keys.sorted()
    }

    fun load(root: String?): Snapshot =
        loadFrom(if (root.isNullOrBlank()) null else File(root, "collection.ini"))

    fun loadFrom(file: File?): Snapshot {
        if (file == null) return Snapshot(emptyMap(), "")
        val ini = MiniIni.load(file)
        val out = LinkedHashMap<String, Geometry>()
        var def = ini.get(SECTION, DEFAULT_KEY, "")
        for ((k, v) in ini.entries(SECTION)) {
            if (k.equals(DEFAULT_KEY, ignoreCase = true)) continue
            val g = Geometry.parse(v) ?: continue     // 不是几何的键原样留着、不当布局
            out[k] = g
        }
        if (def.isBlank() && out.isNotEmpty()) def = out.keys.first()
        return Snapshot(out, def)
    }

    /**
     * 存回 `collection.ini` 的 `[Layouts]`：
     *   · 更新/新增 snapshot 里的全部布局；
     *   · 删掉文件里有、snapshot 里没有的布局键；
     *   · `Default` 指向 defaultName；
     *   · 其它节、其它键原样保留。
     *
     * @return null = 成功；否则错误文本
     */
    fun store(file: File, snapshot: Snapshot): String? {
        val ini = MiniIni.load(file)
        val existing = ini.entries(SECTION)
            .map { it.first }
            .filter { !it.equals(DEFAULT_KEY, ignoreCase = true) }
        for (name in existing) {
            if (!snapshot.layouts.containsKey(name)) ini.remove(SECTION, name)
        }
        for ((name, g) in snapshot.layouts) ini.set(SECTION, name, g.serialize())
        ini.set(SECTION, DEFAULT_KEY, snapshot.defaultName)
        return ini.save(file)
    }

    /** 「Default」按钮的语义：只是改指针，不改几何。 */
    fun withDefault(snapshot: Snapshot, name: String): Snapshot =
        if (!snapshot.layouts.containsKey(name)) snapshot else snapshot.copy(defaultName = name)

    /** Apply 的语义：取几何；布局不存在返回 null。 */
    fun geometryOrDefault(snapshot: Snapshot, name: String): Geometry? =
        snapshot.geometryOf(name) ?: snapshot.geometryOf(snapshot.defaultName)
}

/**
 * 布局对话框。
 *
 * @param root 集合根目录（`collection.ini` 所在）；null = 只读展示
 * @param currentGeometry 读「当前元素窗口几何」；null = 没有打开的窗口，Save 会提示
 * @param onApply 用户点 Apply / 双击 / Esc(UseEsc) 时回调，调用方去摆窗口
 */
@Composable
fun LayoutDialog(
    root: String?,
    currentGeometry: (() -> LayoutStore.Geometry?)? = null,
    onApply: (LayoutStore.Geometry) -> Unit = {},
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    val iniFile = root?.takeIf { it.isNotBlank() }?.let { File(it, "collection.ini") }
    var snapshot by remember(iniFile) { mutableStateOf(LayoutStore.loadFrom(iniFile)) }
    var selected by remember { mutableStateOf(snapshot.names.firstOrNull()) }
    var useEsc by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var newName by remember { mutableStateOf("") }

    fun reload(msg: String = "") {
        snapshot = LayoutStore.loadFrom(iniFile)
        if (selected == null || !snapshot.layouts.containsKey(selected)) {
            selected = snapshot.names.firstOrNull()
        }
        message = msg
    }

    fun store(msg: String) {
        val f = iniFile ?: run { message = "没有集合目录，无法保存 layout"; return }
        val err = LayoutStore.store(f, snapshot)
        message = if (err == null) msg else "保存失败：$err"
    }

    fun addLayout() {
        val name = newName.trim()
        if (name.isEmpty()) { message = "先填布局名"; return }
        if (name.equals(LayoutStore.DEFAULT_KEY, true)) { message = "Default 是保留键"; return }
        val g = currentGeometry?.invoke() ?: run {
            message = "没有当前元素窗口，拿不到几何（原版这里读元素窗口位置）"
            return
        }
        snapshot = snapshot.copy(layouts = snapshot.layouts + (name to g))
        if (snapshot.defaultName.isBlank()) snapshot = snapshot.copy(defaultName = name)
        selected = name
        newName = ""
        store("已保存布局「$name」= ${g.serialize()}")
    }

    fun deleteLayout() {
        val name = selected ?: return
        snapshot = snapshot.copy(
            layouts = snapshot.layouts - name,
            defaultName = if (snapshot.defaultName == name)
                (snapshot.layouts - name).keys.firstOrNull() ?: "" else snapshot.defaultName
        )
        selected = snapshot.names.firstOrNull()
        store("已删除布局「$name」")
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("窗口布局 · Layouts", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                Spacer(Modifier.width(10.dp))
                Text(
                    "存于 collection.ini [Layouts]；值 = Left,Top,Width,Height",
                    fontSize = 10.5.sp, color = colors.textSecondary
                )
            }
        },
        text = {
            Column(Modifier.widthIn(min = 700.dp).heightIn(max = 520.dp)) {
                Row {
                    Column(Modifier.weight(1f).heightIn(min = 260.dp).verticalScroll(rememberScrollState())) {
                        if (snapshot.layouts.isEmpty()) {
                            Text(
                                "集合里还没有布局。先在下面输入名字，再点「保存当前几何」。",
                                fontSize = 11.sp, color = colors.textSecondary
                            )
                        }
                        snapshot.names.forEach { name ->
                            val on = name == selected
                            Row(
                                Modifier.fillMaxWidth()
                                    .androidClick { selected = name }
                                    .padding(vertical = 3.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    if (on) "●" else "·",
                                    fontSize = 11.sp, modifier = Modifier.width(14.dp),
                                    color = if (on) colors.primary else colors.textDisabled
                                )
                                Text(
                                    name, fontSize = 12.sp, modifier = Modifier.weight(1f),
                                    fontWeight = if (name == snapshot.defaultName) FontWeight.Bold
                                    else FontWeight.Normal
                                )
                                Text(
                                    snapshot.layouts[name]?.serialize() ?: "",
                                    fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                                    color = colors.textSecondary
                                )
                                if (name == snapshot.defaultName) {
                                    Text("  Default", fontSize = 9.5.sp, color = colors.success)
                                }
                            }
                        }
                    }
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        DialogSection("当前")
                        Text(
                            "Default：${snapshot.defaultName.ifBlank { "（未设置）" }}",
                            fontSize = 11.sp
                        )
                        val cur = currentGeometry?.invoke()
                        Text(
                            "当前元素窗口：" + (cur?.serialize() ?: "（没有打开的窗口）"),
                            fontSize = 11.sp, color = colors.textSecondary
                        )
                        DialogSection("新建 / 保存")
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            DialogDraft("布局名，例如 Study", newName, Modifier.weight(1f)) { newName = it }
                            Spacer(Modifier.width(6.dp))
                            DialogButton("保存当前几何", primary = true) { addLayout() }
                        }
                        Spacer(Modifier.height(6.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            DialogButton("Apply") {
                                val g = LayoutStore.geometryOrDefault(snapshot, selected ?: "")
                                if (g == null) message = "没有可应用的布局" else {
                                    onApply(g); message = "已应用 ${g.serialize()}"
                                }
                            }
                            DialogButton("设为 Default") {
                                val name = selected ?: return@DialogButton
                                snapshot = LayoutStore.withDefault(snapshot, name)
                                store("Default → $name")
                            }
                            DialogButton("删除", enabled = selected != null) { deleteLayout() }
                        }
                        DialogSwitchRow(
                            "Esc = 应用 Default 并关闭",
                            "对应原版 UseEsc（.lfm 里默认灰，这里补启用）",
                            useEsc
                        ) { useEsc = it }
                        if (useEsc) {
                            DialogButton("应用 Default 并关闭") {
                                LayoutStore.geometryOrDefault(snapshot, snapshot.defaultName)?.let {
                                    onApply(it)
                                }
                                onDismiss()
                            }
                        }
                    }
                }
                if (message.isNotBlank()) {
                    Spacer(Modifier.height(4.dp))
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 文本小输入框（布局名等） */
@Composable
internal fun DialogDraft(
    hint: String,
    value: String,
    modifier: Modifier = Modifier,
    onChange: (String) -> Unit
) {
    val colors = AppTheme.colors
    androidx.compose.foundation.layout.Box(
        modifier.height(26.dp)
            .background(colors.surfaceAlt, RoundedCornerShape(4.dp))
            .padding(horizontal = 6.dp, vertical = 4.dp)
    ) {
        androidx.compose.foundation.text.BasicTextField(
            value = value,
            onValueChange = onChange,
            singleLine = true,
            textStyle = androidx.compose.ui.text.TextStyle(
                fontSize = 11.sp, color = colors.textPrimary
            ),
            decorationBox = { inner ->
                if (value.isEmpty()) {
                    Text(hint, fontSize = 11.sp, color = colors.textDisabled)
                }
                inner()
            }
        )
    }
}

/** 行点击（带 padding 的整行） */
internal fun Modifier.androidClick(onClick: () -> Unit): Modifier =
    this.clickable(onClick = onClick)

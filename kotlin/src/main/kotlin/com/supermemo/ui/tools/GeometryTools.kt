package com.supermemo.ui.tools

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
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
import com.supermemo.core.ComponentEditor
import com.supermemo.core.ComponentInfo
import com.supermemo.engine.ComponentTypes
import com.supermemo.ui.theme.AppTheme
import kotlin.math.ceil
import kotlin.math.sqrt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  组件几何小工具：对齐 / 平铺 / 改尺寸
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版坐标空间是元素窗口的 **0..10000** 虚拟坐标（`uAlignDlg.pas` 头注释：
 * "full screen 组件 width=9700 就在这个空间里"），几何字段是组件头部的
 * `+3 left / +5 top / +7 width / +9 height`（各 2 字节 LE）。
 *
 * 三个引擎都是**纯函数**（输入几何、输出新几何，可测）：
 *   · [AlignEngine]  对应 `uAlignDlg`（左/中/右、等距、整组居中、上/中/下）
 *   · [TileEngine]   对应 `uTileDlg`（R×C 平铺，格子 = 10000 div C × 10000 div R）
 *   · [CompSizeEngine] 对应 `uChangeCompSize`（按组件类型改 X/Y/W/H，"不改"可留空）
 *
 * 写盘一律走 [ComponentEditor.setComponentGeometry]（`CollectionComponentEditor`
 * 的两阶段提交，失败整批回滚），不是直接改 compon.dat 字节。
 */
object AlignEngine {

    data class Box(val left: Int, val top: Int, val width: Int, val height: Int) {
        val right: Int get() = left + width
        val bottom: Int get() = top + height
    }

    enum class Horizontal(val label: String) {
        NONE("不水平调整"),
        LEFT("左对齐"),
        CENTER("水平居中对齐"),
        RIGHT("右对齐"),
        SPACE("水平等距"),
        WINDOW_CENTER("整组水平居中")
    }

    enum class Vertical(val label: String) {
        NONE("不垂直调整"),
        TOP("顶对齐"),
        MIDDLE("垂直居中对齐"),
        BOTTOM("底对齐"),
        SPACE("垂直等距"),
        WINDOW_CENTER("整组垂直居中")
    }

    data class Result(val boxes: List<Box>, val changed: Int, val notes: List<String>)

    fun align(
        boxes: List<Box>,
        horizontal: Horizontal = Horizontal.NONE,
        vertical: Vertical = Vertical.NONE,
        window: Int = 10_000
    ): Result {
        if (boxes.isEmpty()) return Result(emptyList(), 0, listOf("没有组件"))
        val out = boxes.toMutableList()
        val notes = ArrayList<String>()

        when (horizontal) {
            Horizontal.NONE -> Unit
            Horizontal.LEFT -> {
                val m = out.minOf { it.left }
                for (i in out.indices) out[i] = out[i].copy(left = m)
            }
            Horizontal.CENTER -> {
                val cx = (out.minOf { it.left } + out.maxOf { it.right }) / 2
                for (i in out.indices) out[i] = out[i].copy(left = cx - out[i].width / 2)
            }
            Horizontal.RIGHT -> {
                val m = out.maxOf { it.right }
                for (i in out.indices) out[i] = out[i].copy(left = m - out[i].width)
            }
            Horizontal.SPACE -> {
                if (out.size < 2) {
                    notes.add("只有一个组件，水平等距无意义")
                } else {
                    val order = out.indices.sortedBy { out[it].left }
                    val span = out.maxOf { it.right } - out.minOf { it.left }
                    val sum = out.sumOf { it.width }
                    val gap = (span - sum) / (out.size - 1)
                    if (gap < 0) notes.add("组件总宽超过包围盒，等距会产生重叠（gap=$gap）")
                    var x = out.minOf { it.left }
                    for (idx in order) {
                        out[idx] = out[idx].copy(left = x)
                        x += out[idx].width + gap
                    }
                }
            }
            Horizontal.WINDOW_CENTER -> {
                val c = (out.minOf { it.left } + out.maxOf { it.right }) / 2
                val dx = window / 2 - c
                for (i in out.indices) out[i] = out[i].copy(left = out[i].left + dx)
            }
        }

        when (vertical) {
            Vertical.NONE -> Unit
            Vertical.TOP -> {
                val m = out.minOf { it.top }
                for (i in out.indices) out[i] = out[i].copy(top = m)
            }
            Vertical.MIDDLE -> {
                val cy = (out.minOf { it.top } + out.maxOf { it.bottom }) / 2
                for (i in out.indices) out[i] = out[i].copy(top = cy - out[i].height / 2)
            }
            Vertical.BOTTOM -> {
                val m = out.maxOf { it.bottom }
                for (i in out.indices) out[i] = out[i].copy(top = m - out[i].height)
            }
            Vertical.SPACE -> {
                if (out.size < 2) {
                    notes.add("只有一个组件，垂直等距无意义")
                } else {
                    val order = out.indices.sortedBy { out[it].top }
                    val span = out.maxOf { it.bottom } - out.minOf { it.top }
                    val sum = out.sumOf { it.height }
                    val gap = (span - sum) / (out.size - 1)
                    if (gap < 0) notes.add("组件总高超过包围盒，等距会产生重叠（gap=$gap）")
                    var y = out.minOf { it.top }
                    for (idx in order) {
                        out[idx] = out[idx].copy(top = y)
                        y += out[idx].height + gap
                    }
                }
            }
            Vertical.WINDOW_CENTER -> {
                val c = (out.minOf { it.top } + out.maxOf { it.bottom }) / 2
                val dy = window / 2 - c
                for (i in out.indices) out[i] = out[i].copy(top = out[i].top + dy)
            }
        }

        val clamped = out.map {
            Box(
                it.left.coerceIn(-32768, 32767),
                it.top.coerceIn(-32768, 32767),
                it.width.coerceIn(1, 32767),
                it.height.coerceIn(1, 32767)
            )
        }
        val changed = clamped.indices.count { clamped[it] != boxes[it] }
        return Result(clamped, changed, notes)
    }
}

object TileEngine {

    /** 原版默认行列 = ceil(sqrt(n))（两个方向同值） */
    fun defaultRowsCols(n: Int): Pair<Int, Int> {
        if (n <= 0) return 1 to 1
        val k = ceil(sqrt(n.toDouble())).toInt().coerceAtLeast(1)
        return k to k
    }

    fun validate(count: Int, rows: Int, cols: Int): String? {
        if (count <= 0) return "元素没有组件"
        if (rows < 1) return "行数必须 ≥ 1"
        if (cols < 1) return "列数必须 ≥ 1"
        if (rows.toLong() * cols > 512L) return "行列太多（R×C 上限 512）"
        return null
    }

    /**
     * R×C 平铺。格子宽 = window div C、高 = window div R（整数除法，与
     * uTileDlg 的 `10000 div C` 一致）；第 i 个组件落第 `i/cols` 行第 `i%cols` 列。
     */
    fun tile(
        count: Int,
        rows: Int,
        cols: Int,
        window: Int = 10_000
    ): List<AlignEngine.Box> {
        if (count <= 0 || rows < 1 || cols < 1) return emptyList()
        val cellW = window / cols
        val cellH = window / rows
        return (0 until count).map { i ->
            val r = i / cols
            val c = i % cols
            AlignEngine.Box(c * cellW, r * cellH, cellW, cellH)
        }
    }
}

object CompSizeEngine {

    /** null = 该项不改（原版 "No change"） */
    data class Change(val x: Int? = null, val y: Int? = null, val w: Int? = null, val h: Int? = null) {
        val isEmpty: Boolean get() = x == null && y == null && w == null && h == null
    }

    /**
     * 对 [indices] 指定的组件应用改动，其它组件原样返回。
     * @return 新几何 + 实际改动数
     */
    fun apply(
        boxes: List<AlignEngine.Box>,
        indices: List<Int>,
        change: Change
    ): Pair<List<AlignEngine.Box>, Int> {
        if (boxes.isEmpty() || change.isEmpty) return boxes to 0
        val out = boxes.toMutableList()
        var changed = 0
        for (i in indices) {
            if (i !in out.indices) continue
            val old = out[i]
            val n = AlignEngine.Box(
                (change.x ?: old.left).coerceIn(-32768, 32767),
                (change.y ?: old.top).coerceIn(-32768, 32767),
                (change.w ?: old.width).coerceIn(1, 32767),
                (change.h ?: old.height).coerceIn(1, 32767)
            )
            if (n != old) { out[i] = n; changed++ }
        }
        return out to changed
    }

    /** 解析输入框：空 / "no change" → null；非法数字抛 IllegalStateException。 */
    @Throws(IllegalStateException::class)
    fun parseField(text: String, what: String): Int? {
        val t = text.trim()
        if (t.isEmpty() || t.equals("no change", true) || t == "-") return null
        return t.toIntOrNull() ?: throw IllegalStateException("$what 不是整数：'$t'")
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框
// ══════════════════════════════════════════════════════════════════════════

private fun boxesOf(comps: List<ComponentInfo>): List<AlignEngine.Box> =
    comps.map { AlignEngine.Box(it.left, it.top, it.width, it.height) }

/** 把几何写回（走 ComponentEditor 的两阶段提交）。返回成功写入的组件数。 */
internal fun applyGeometry(
    editor: ComponentEditor,
    slot: Int,
    comps: List<ComponentInfo>,
    newBoxes: List<AlignEngine.Box>
): Int {
    var n = 0
    for (i in comps.indices) {
        if (i >= newBoxes.size) break
        val old = comps[i]
        val b = newBoxes[i]
        if (old.left == b.left && old.top == b.top && old.width == b.width && old.height == b.height) continue
        if (editor.setComponentGeometry(slot, old.position, b.left, b.top, b.width, b.height)) n++
    }
    return n
}

@Composable
fun AlignDialog(
    editor: ComponentEditor?,
    slot: Int,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var horizontal by remember { mutableStateOf(AlignEngine.Horizontal.NONE) }
    var vertical by remember { mutableStateOf(AlignEngine.Vertical.NONE) }
    var message by remember { mutableStateOf("") }
    val comps = remember(editor, slot) { editor?.components(slot) ?: emptyList() }
    val plan = remember(comps, horizontal, vertical) {
        AlignEngine.align(boxesOf(comps), horizontal, vertical)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("对齐与尺寸 · Alignment", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 680.dp).heightIn(max = 560.dp)) {
                DialogCaption(
                    "对元素 #$slot 的 ${comps.size} 个组件做对齐/等距/整组居中。坐标空间 0..10000；" +
                        "写盘走组件编辑事务（失败整批回滚）。"
                )
                DialogSection("水平")
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    AlignEngine.Horizontal.values().forEach { h ->
                        DialogChip(h.label, selected = horizontal == h) { horizontal = h }
                    }
                }
                DialogSection("垂直")
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    AlignEngine.Vertical.values().forEach { v ->
                        DialogChip(v.label, selected = vertical == v) { vertical = v }
                    }
                }
                DialogSection("预览（前 → 后）")
                Column(Modifier.heightIn(max = 220.dp).verticalScroll(rememberScrollState())) {
                    comps.indices.forEach { i ->
                        val a = comps[i]
                        val b = plan.boxes.getOrNull(i) ?: return@forEach
                        Text(
                            "#${a.position} ${ComponentTypes.nameOf(a.type)}: " +
                                "(${a.left},${a.top},${a.width},${a.height}) → " +
                                "(${b.left},${b.top},${b.width},${b.height})",
                            fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                            color = if (a.left == b.left && a.top == b.top &&
                                a.width == b.width && a.height == b.height
                            ) colors.textSecondary else colors.primary
                        )
                    }
                }
                plan.notes.forEach { Text("· $it", fontSize = 10.sp, color = colors.warning) }
                plan.boxes.takeIf { it.isNotEmpty() }?.let {
                    Spacer(Modifier.height(2.dp))
                    Text("将改动 ${plan.changed} / ${it.size} 个组件", fontSize = 10.5.sp,
                        color = colors.textSecondary)
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
                }
            }
        },
        confirmButton = {
            Row {
                TextButton(
                    enabled = editor != null && comps.isNotEmpty() && plan.changed > 0,
                    onClick = {
                        val ed = editor ?: return@TextButton
                        val n = runCatching { applyGeometry(ed, slot, comps, plan.boxes) }
                            .getOrElse {
                                message = "写入失败：${it.message ?: it.javaClass.simpleName}"; 0
                            }
                        if (n > 0) {
                            message = "已写入 $n 个组件（重新打开元素窗口可见）"
                            onStatus(message)
                        } else if (message.isBlank()) message = "没有组件需要改"
                    }
                ) { Text("应用", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium) }
                TextButton(onClick = onDismiss) { Text("取消") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
fun TileDialog(
    editor: ComponentEditor?,
    slot: Int,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    val comps = remember(editor, slot) { editor?.components(slot) ?: emptyList() }
    val (defR, defC) = TileEngine.defaultRowsCols(comps.size)
    var rowsText by remember(comps.size) { mutableStateOf(defR.toString()) }
    var colsText by remember(comps.size) { mutableStateOf(defC.toString()) }
    var message by remember { mutableStateOf("") }
    val rows = rowsText.toIntOrNull() ?: 0
    val cols = colsText.toIntOrNull() ?: 0
    val err = TileEngine.validate(comps.size, rows, cols)
    val plan = if (err == null) TileEngine.tile(comps.size, rows, cols) else emptyList()

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("组件平铺 · Tile", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 620.dp).heightIn(max = 520.dp)) {
                DialogCaption(
                    "把元素 #$slot 的 ${comps.size} 个组件按 R×C 平铺。格子 = 10000 div C × 10000 div R" +
                        "（与 uTileDlg 一致），写盘走组件编辑事务。"
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("行", fontSize = 12.sp)
                    DialogDraft("R", rowsText, Modifier.width(64.dp)) {
                        rowsText = it.filter { c -> c.isDigit() }.take(3)
                    }
                    Spacer(Modifier.width(8.dp))
                    Text("列", fontSize = 12.sp)
                    DialogDraft("C", colsText, Modifier.width(64.dp)) {
                        colsText = it.filter { c -> c.isDigit() }.take(3)
                    }
                    Spacer(Modifier.width(10.dp))
                    DialogButton("默认 (ceil(√n))") {
                        val (r, c) = TileEngine.defaultRowsCols(comps.size)
                        rowsText = r.toString(); colsText = c.toString()
                    }
                }
                err?.let { Text(it, fontSize = 11.sp, color = colors.danger) }
                DialogSection("预览")
                Column(Modifier.heightIn(max = 220.dp).verticalScroll(rememberScrollState())) {
                    plan.forEachIndexed { i, b ->
                        Text(
                            "#$i (${b.left},${b.top},${b.width},${b.height})",
                            fontSize = 10.sp, fontFamily = FontFamily.Monospace,
                            color = colors.textSecondary
                        )
                    }
                }
                if (message.isNotBlank()) Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
            }
        },
        confirmButton = {
            Row {
                TextButton(
                    enabled = editor != null && err == null && plan.isNotEmpty(),
                    onClick = {
                        val ed = editor ?: return@TextButton
                        val n = runCatching {
                            applyGeometry(ed, slot, comps, plan)
                        }.getOrElse {
                            message = "写入失败：${it.message ?: it.javaClass.simpleName}"; 0
                        }
                        message = "已写入 $n 个组件"
                        onStatus(message)
                    }
                ) { Text("应用", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium) }
                TextButton(onClick = onDismiss) { Text("取消") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
fun ChangeCompSizeDialog(
    editor: ComponentEditor?,
    slot: Int,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    val comps = remember(editor, slot) { editor?.components(slot) ?: emptyList() }
    val types = remember(comps) { comps.map { it.type }.distinct().sorted() }
    var type by remember(types) { mutableStateOf(types.firstOrNull()) }
    var xText by remember { mutableStateOf("") }
    var yText by remember { mutableStateOf("") }
    var wText by remember { mutableStateOf("") }
    var hText by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }

    val indices = comps.indices.filter { type != null && comps[it].type == type }
    val change = runCatching {
        CompSizeEngine.Change(
            CompSizeEngine.parseField(xText, "X"),
            CompSizeEngine.parseField(yText, "Y"),
            CompSizeEngine.parseField(wText, "宽"),
            CompSizeEngine.parseField(hText, "高")
        )
    }.getOrNull()

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("改组件尺寸 · Change Component Size", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 620.dp).heightIn(max = 500.dp)) {
                DialogCaption(
                    "按组件类型改 X/Y/宽/高；留空 = 不改（原版 \"No change\"）。" +
                        "元素 #$slot 有 ${comps.size} 个组件。写盘走组件编辑事务。"
                )
                DialogSection("组件类型")
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    types.forEach { t ->
                        DialogChip(
                            "${ComponentTypes.nameOf(t)}（${comps.count { it.type == t }}）",
                            selected = type == t
                        ) { type = t }
                    }
                }
                DialogSection("新值（留空 = 不改）")
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FieldLabel("X", xText) { xText = it }
                    FieldLabel("Y", yText) { yText = it }
                    FieldLabel("宽", wText) { wText = it }
                    FieldLabel("高", hText) { hText = it }
                }
                val missing = change == null
                if (missing) Text("数字格式不对（可以留空表示不改）", fontSize = 10.5.sp, color = colors.danger)
                DialogSection("将影响的组件")
                indices.forEach { i ->
                    val c = comps[i]
                    Text(
                        "#${c.position} (${c.left},${c.top},${c.width},${c.height})",
                        fontSize = 10.sp, fontFamily = FontFamily.Monospace, color = colors.textSecondary
                    )
                }
                if (indices.isEmpty()) Text("这种类型没有组件", fontSize = 11.sp, color = colors.textSecondary)
                if (message.isNotBlank()) Text(message, fontSize = 10.5.sp, color = colors.textSecondary)
            }
        },
        confirmButton = {
            Row {
                TextButton(
                    enabled = editor != null && change != null && !change.isEmpty && indices.isNotEmpty(),
                    onClick = {
                        val ed = editor ?: return@TextButton
                        val boxes = boxesOf(comps)
                        val (newBoxes, _) = CompSizeEngine.apply(boxes, indices, change!!)
                        val n = runCatching { applyGeometry(ed, slot, comps, newBoxes) }
                            .getOrElse {
                                message = "写入失败：${it.message ?: it.javaClass.simpleName}"; 0
                            }
                        message = if (n > 0) "已写入 $n 个组件" else "没有组件变化"
                        onStatus(message)
                    }
                ) { Text("应用", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium) }
                TextButton(onClick = onDismiss) { Text("取消") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
private fun FieldLabel(label: String, value: String, onChange: (String) -> Unit) {
    Column {
        Text(label, fontSize = 10.sp, color = DlgColors.secondary())
        DialogDraft("不改", value, Modifier.width(64.dp)) {
            onChange(it.filter { c -> c.isDigit() || c == '-' }.take(6))
        }
    }
}

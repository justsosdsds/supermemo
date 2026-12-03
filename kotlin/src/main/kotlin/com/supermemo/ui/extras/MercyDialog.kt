package com.supermemo.ui.extras

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.Checkbox
import androidx.compose.material.Divider
import androidx.compose.material.RadioButton
import androidx.compose.material.Slider
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.data.TDateTime
import com.supermemo.engine.DefaultSettingsStore
import com.supermemo.engine.MercyService
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import java.io.File
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Mercy 重排对话框（uMercyForm 25h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 流程照 uMercyForm：
 *   · Update：重新收集候选（纯读）；
 *   · 预览：改前 / 改后每天负载（本复刻新增；原版只显示 Outstanding/Affected 数字）；
 *   · OK：先确认，再写 `+16`（一个事务）；
 *   · Criteria：显示本机 Auto-postpone 参数（对应原版读 postpone.ini）。
 *
 * **模拟模式一个字节都不写**：进入对话框、点 Update、看预览都只调
 * [MercyService.plan]（纯读）。只有 OK 才调 [MercyService.apply]。
 */
@Composable
fun MercyDialog(
    reader: CollectionReader?,
    writer: CollectionWriter?,
    onApplied: (Int) -> Unit = {},
    onDismiss: () -> Unit = {},
    collectionRoot: File? = null,
    prefs: ExtrasPrefs = remember { ExtrasPrefs() }
) {
    val colors = AppTheme.colors
    val saved = remember { MercyFormPrefs.load(prefs) }
    var items by remember { mutableStateOf(saved.itemsPerDay.toString()) }
    var resched by remember { mutableStateOf(saved.reschedDays.toString()) }
    var gather by remember { mutableStateOf(saved.gatherDays.toString()) }
    var future by remember { mutableStateOf(saved.considerFuture) }
    var showCriteria by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var writes by remember { mutableStateOf(0) }
    var plan by remember { mutableStateOf<MercyService.Plan?>(null) }

    fun params(): MercyService.Params = MercyService.Params(
        itemsPerDay = items.trim().toIntOrNull() ?: 1,
        reschedDays = resched.trim().toIntOrNull() ?: 1,
        gatherDays = gather.trim().toIntOrNull() ?: 1,
        considerFuture = future
    ).normalized()

    fun refresh() {
        val p = params()
        items = p.itemsPerDay.toString()
        resched = p.reschedDays.toString()
        gather = p.gatherDays.toString()
        if (reader == null) {
            plan = null
            message = "没有打开的集合：只能显示参数，无法收集候选"
            return
        }
        plan = runCatching { MercyService.plan(reader, p) }.getOrElse {
            message = "预览失败：${it.message}"
            null
        }
        message = plan?.note
    }

    // 打开即算一次（原版 FormCreate/Update 的行为；纯读）
    androidx.compose.runtime.LaunchedEffect(reader) { runCatching { refresh() } }

    val p = plan
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Mercy rescheduling  仁慈重排", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(
                Modifier.width(760.dp).heightIn(max = 560.dp).verticalScroll(rememberScrollState())
            ) {
                Text(
                    "把积压的 Topic/Item 摊到未来 Resched 天，每天最多 Items 个。" +
                        "预览不写盘；OK 才写 +16 interval（一个事务）。",
                    fontSize = 11.5.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    NumField("Number of elements per day", items, 120.dp) { items = it }
                    NumField("Rescheduling period (days)", resched, 120.dp) { resched = it }
                    NumField("Collecting period (days)", gather, 120.dp) { gather = it }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = future, onCheckedChange = { future = it })
                    Text("Consider future repetitions", fontSize = 12.sp)
                    Spacer(Modifier.width(Sp.m))
                    Text("窗口 = ${params().windowDays} 天", fontSize = 11.sp, color = colors.textSecondary)
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    StatChip("Outstanding elements", (p?.outstanding ?: 0).toString(), colors.warning)
                    StatChip("Elements to reschedule", (p?.affected ?: 0).toString(), colors.primary)
                    StatChip("缩短 / 延长", "${p?.shortened ?: 0} / ${p?.lengthened ?: 0}", colors.success)
                    StatChip("跳过", (p?.skipped ?: 0).toString(), colors.textSecondary)
                }
                Spacer(Modifier.height(Sp.s))
                val today = TDateTime.today()
                val win = params()
                Text(
                    "Today: ${TDateTime.format(today).take(10)}    " +
                        "Resched ends: ${TDateTime.format(today + win.reschedDays).take(10)}    " +
                        "Gather ends: ${TDateTime.format(today + maxOf(win.gatherDays, win.reschedDays)).take(10)}",
                    fontSize = 11.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.m), verticalAlignment = Alignment.CenterVertically) {
                    PrimaryButton("Update 预览") { refresh() }
                    SecondaryButton("OK 写入", enabled = writer != null && (p?.entries?.isNotEmpty() == true)) {
                        val pl = plan
                        if (pl == null || pl.entries.isEmpty()) {
                            message = "没有可重排的元素"
                        } else {
                            writes = runCatching { MercyService.apply(writer!!, pl) }.getOrElse {
                                message = "写入失败：${it.message}"
                                0
                            }
                            if (writes > 0) {
                                MercyFormPrefs.save(prefs, params())
                                message = "已重排 $writes 个元素（+16 interval）"
                                onApplied(writes)
                                refresh()
                            }
                        }
                    }
                    GhostButton("Cancel") { onDismiss() }
                    GhostButton(if (showCriteria) "Criteria ▲" else "Criteria ▼") {
                        showCriteria = !showCriteria
                    }
                }
                if (showCriteria) {
                    Spacer(Modifier.height(Sp.s))
                    val settings = remember { DefaultSettingsStore().load() }
                    Box(
                        Modifier.fillMaxWidth().background(colors.surfaceAlt, RoundedCornerShape(6.dp))
                            .padding(Sp.m)
                    ) {
                        Column {
                            Text("Postpone criteria（本机 Auto-postpone 设置）", fontSize = 11.sp,
                                fontWeight = FontWeight.Medium, color = colors.textSecondary)
                            Text("Item delay: ${settings.autoPostponeDelayPercent}%   " +
                                "min Δ ${settings.autoPostponeMinInterval} d   " +
                                "max Δ ${settings.autoPostponeMaxInterval} d",
                                fontSize = 11.5.sp)
                            Text("Mercy 窗口: ${params().windowDays} 天；候选判据 = dayOf(+20) + interval ≤ 今天 + 窗口",
                                fontSize = 11.sp, color = colors.textSecondary)
                        }
                    }
                }
                Spacer(Modifier.height(Sp.m))
                if (p != null && p.load.isNotEmpty()) {
                    Text(
                        "每天负载：改前（橙）/ 改后（蓝）—— 峰值 ${p.maxBefore} → ${p.maxAfter}",
                        fontSize = 11.5.sp, fontWeight = FontWeight.Medium
                    )
                    Spacer(Modifier.height(Sp.xs))
                    MercyLoadChart(p.load)
                    Spacer(Modifier.height(Sp.xs))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("今天", fontSize = 9.5.sp, color = colors.textDisabled)
                        Text("+${p.params.reschedDays} 天", fontSize = 9.5.sp, color = colors.textDisabled)
                    }
                    Spacer(Modifier.height(Sp.s))
                    if (p.entries.isNotEmpty()) {
                        Text("前 ${minOf(p.entries.size, 8)} 条分配：", fontSize = 11.sp, color = colors.textSecondary)
                        for (e in p.entries.take(8)) {
                            Text(
                                "  #${e.slot}  +${e.dayOffset} 天    " +
                                    "interval ${e.oldInterval} → ${e.newInterval}    " +
                                    "due ${e.oldDueDay} → ${e.newDueDay}",
                                fontSize = 10.5.sp, color = colors.textSecondary
                            )
                        }
                        if (p.entries.size > 8) {
                            Text("  …共 ${p.entries.size} 条", fontSize = 10.5.sp, color = colors.textDisabled)
                        }
                    }
                } else {
                    Text("没有候选（或未打开集合）—— 点 Update 重新收集", fontSize = 11.5.sp,
                        color = colors.textDisabled)
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.5.sp,
                        color = if (writes > 0) colors.success else colors.textSecondary)
                }
                if (writer == null && reader != null) {
                    Spacer(Modifier.height(Sp.xs))
                    Text("只读集合：模拟模式可用，OK 写入被禁用。", fontSize = 11.sp, color = colors.warning)
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "字段口径：+20 = 上次重复时刻（不是下次），下次到期 = +20 + interval(+16)；" +
                        "本对话框只改 +16。",
                    fontSize = 9.5.sp, color = colors.textDisabled
                )
            }
        },
        confirmButton = {},
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 一个窄输入框（带标签）。 */
@Composable
private fun NumField(label: String, value: String, width: androidx.compose.ui.unit.Dp, onValue: (String) -> Unit) {
    Column {
        Text(label, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
        androidx.compose.material.OutlinedTextField(
            value = value,
            onValueChange = { txt -> if (txt.length <= 7) onValue(txt.filter { it.isDigit() }) },
            singleLine = true,
            modifier = Modifier.width(width)
        )
    }
}

/** 每天负载柱状图：每天两根柱（改前 / 改后）。 */
@Composable
private fun MercyLoadChart(load: List<MercyService.DayLoad>) {
    val colors = AppTheme.colors
    val max = MercyChart.maxValue(load)
    val beforeColor = colors.warning.copy(alpha = 0.75f)
    val afterColor = colors.primary.copy(alpha = 0.85f)
    val border = colors.border
    Canvas(Modifier.fillMaxWidth().height(120.dp)) {
        val h = size.height - 2f
        val w = size.width
        if (load.isEmpty()) return@Canvas
        val slot = w / load.size
        val bars = MercyChart.bars(load, max, h)
        // 基线
        drawLine(border, androidx.compose.ui.geometry.Offset(0f, h), androidx.compose.ui.geometry.Offset(w, h), 1f)
        for (b in bars) {
            val x = b.dayOffset * slot
            val bw = (slot * 0.38f).coerceAtLeast(1.5f)
            drawRect(
                beforeColor,
                topLeft = androidx.compose.ui.geometry.Offset(x + slot * 0.06f, h - b.before),
                size = androidx.compose.ui.geometry.Size(bw, b.before)
            )
            drawRect(
                afterColor,
                topLeft = androidx.compose.ui.geometry.Offset(x + slot * 0.52f, h - b.after),
                size = androidx.compose.ui.geometry.Size(bw, b.after)
            )
        }
    }
}

/**
 * 复习排序权重（uMercyOptions 15h）。
 *
 * 五个 0..10 的滑杆 + 四个排序模式；百分比标签按 `weight / Σweight × 100`
 * 实时算（Pascal `UpdatePercents`）。OK 时 Σweight ≤ 0 会拒绝保存
 * （Pascal 同样要求「至少一个非零权重」）。
 */
@Composable
fun MercyOptionsDialog(
    collectionRoot: File? = null,
    prefs: ExtrasPrefs = remember { ExtrasPrefs() },
    onSaved: (MercyWeights) -> Unit = {},
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var w by remember { mutableStateOf(MercyWeightsCodec.load(collectionRoot, prefs)) }
    var message by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Repetition sorting parameters  复习排序权重", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.width(620.dp).verticalScroll(rememberScrollState())) {
                Text(
                    "五个准则的权重（0..10）。百分比 = weight / Σweight × 100；" +
                        "OK 时至少一个权重必须非零。",
                    fontSize = 11.5.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                for ((i, name) in MercyWeights.CRITERIA.withIndex()) {
                    WeightSlider(
                        label = name,
                        value = w.weights[i],
                        percent = w.percentText(i)
                    ) { v ->
                        w = when (i) {
                            0 -> w.copy(priority = v)
                            1 -> w.copy(lateness = v)
                            2 -> w.copy(investment = v)
                            3 -> w.copy(easiness = v)
                            else -> w.copy(recency = v)
                        }
                    }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Text("Sorting options（uMercyOptions.lfm）", fontSize = 11.5.sp, fontWeight = FontWeight.Medium,
                    color = colors.textSecondary)
                for ((i, label) in MercyWeights.MODES.withIndex()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = w.mode == i, onClick = { w = w.copy(mode = i) })
                        Text(label, fontSize = 12.sp)
                    }
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.5.sp, color = colors.danger)
                }
            }
        },
        confirmButton = {
            Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                SecondaryButton("Default") {
                    w = w.reset()
                    message = "已复位为 5/5/5/5/5，模式 0"
                }
                GhostButton("Cancel") { onDismiss() }
                PrimaryButton("OK") {
                    if (w.total <= 0) {
                        message = "至少一个准则的权重必须非零（原版同样拒绝）"
                    } else {
                        val ok = MercyWeightsCodec.save(collectionRoot, prefs, w)
                        if (!ok) {
                            message = "本应用设置已保存，但 collection.ini [Mercy] 写入失败"
                        } else {
                            onSaved(w)
                            onDismiss()
                        }
                    }
                }
            }
        },
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

@Composable
private fun WeightSlider(label: String, value: Int, percent: String, onChange: (Int) -> Unit) {
    val colors = AppTheme.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 12.sp, modifier = Modifier.width(90.dp))
        Slider(
            value = value.toFloat(),
            onValueChange = { onChange(it.roundToInt().coerceIn(0, 10)) },
            valueRange = 0f..10f,
            steps = 9,
            modifier = Modifier.width(360.dp)
        )
        Spacer(Modifier.width(Sp.s))
        Box(Modifier.width(60.dp)) {
            Text("$value   $percent", fontSize = 11.5.sp, color = colors.primary,
                fontWeight = FontWeight.Medium)
        }
    }
}

/** 供外部直接复用的分隔（避免每个对话框重复写 Divider 参数）。 */
@Composable
fun ExtrasDivider() {
    Divider(color = AppTheme.colors.border, thickness = 1.dp)
}

package com.supermemo.ui.priority

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.PriorityEntry
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════
 *  展开优先级对话框（对应原版 `uSpreadPrioritiesDlg` = 'Modify Priorities'）
 * ═══════════════════════════════════════════════════════════════
 *
 * 原版控件（`work/dfm_text/073_0.dfm`，PRIORITY_POSTPONE_REPORT.md §3.4.2）：
 *   RadioGroup「Increase / Decrease / Spread」
 *   ChangeEdit「Change (%)」  MinPercentEdit / MaxPercentEdit
 *   Limits「Limit changes」     StepEdit
 *
 * 本实现的三种模式都**真调** [DefaultPriorityManager]：
 * ```
 *   展开 Spread      → PriorityAction.SPREAD（spreadFrom = 起始元素%、spreadTo = 末尾元素%）
 *   增加 Increase    → PriorityAction.CHANGE（argument = +增减量）
 *   减少 Decrease    → PriorityAction.CHANGE（argument = −增减量）
 * ```
 * **先预览、后写盘**：预览走 [DefaultPriorityManager.preview]（纯计算，不碰磁盘），
 * 把每个成员的「改前 位置/百分比 → 改后 位置/百分比」并列显示；确认后才 `applyChange`。
 *
 * ⚠ 与原版的已知差异（报告里记着）：原版 `Change (%)` 是**乘数**（Priority=2% × 50% = 1%），
 * 本对话框的增减量按**百分点**解释（与 [PriorityDialog] 的 CHANGE 一致）；
 * `Limits` 的 Min..Max 夹取没有做（引擎只夹到 0..100）。
 */
/** 三种修改方式（对应原版 RadioGroup 的 Increase / Decrease / Spread） */
private enum class SpreadMode { SPREAD, INCREASE, DECREASE }

/** 预览里一行的「改前 → 改后」 */
private data class PreviewRow(
    val slot: Int,
    val title: String,
    val beforePos: Int,
    val beforePct: Double,
    val afterPos: Int,
    val afterPct: Double
)

@Composable
fun SpreadDialog(
    manager: DefaultPriorityManager?,
    slots: List<Int> = emptyList(),
    onApplied: (Int) -> Unit = {},
    onDismiss: () -> Unit = {},
    runPreviewOnStart: Boolean = false
) {
    val colors = AppTheme.colors

    var refresh by remember { mutableStateOf(0) }
    var mode by remember { mutableStateOf(SpreadMode.SPREAD) }
    var fromPercent by remember { mutableStateOf(40) }
    var toPercent by remember { mutableStateOf(10) }
    var changePercent by remember { mutableStateOf(10) }
    var chosen by remember { mutableStateOf(slots.toSet()) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageOk by remember { mutableStateOf(false) }
    var rows by remember { mutableStateOf<List<PreviewRow>>(emptyList()) }
    var afterOrder by remember { mutableStateOf<List<PriorityEntry>>(emptyList()) }

    val entries: List<PriorityEntry> = remember(manager, refresh) { manager?.queue() ?: emptyList() }
    val effective: List<Int> = chosen.filter { s -> entries.any { it.slot == s } }

    fun fmt(v: Double): String = "%.1f".format(v)

    fun change(): PriorityChange? {
        if (effective.isEmpty()) return null
        return when (mode) {
            SpreadMode.SPREAD -> PriorityChange(
                slots = effective,
                action = PriorityAction.SPREAD,
                spreadFrom = fromPercent.toDouble(),
                spreadTo = toPercent.toDouble()
            )
            SpreadMode.INCREASE -> PriorityChange(
                slots = effective,
                action = PriorityAction.CHANGE,
                argument = changePercent
            )
            SpreadMode.DECREASE -> PriorityChange(
                slots = effective,
                action = PriorityAction.CHANGE,
                argument = -changePercent
            )
        }
    }

    fun doPreview() {
        val mgr = manager
        if (mgr == null) {
            message = "没有打开集合：无法预览"
            messageOk = false
            return
        }
        val ch = change()
        if (ch == null) {
            message = "先选至少一个元素"
            messageOk = false
            rows = emptyList()
            return
        }
        val ids = mgr.preview(ch)
        if (ids == null) {
            message = "参数不成立：没有成员在队列里，或区间对 ${effective.size} 个元素太窄"
            messageOk = false
            rows = emptyList()
            afterOrder = emptyList()
            return
        }
        val before = mgr.queue()
        val after = mgr.entriesOf(ids)
        rows = effective.mapNotNull { slot ->
            val b = before.firstOrNull { it.slot == slot } ?: return@mapNotNull null
            val a = after.firstOrNull { it.slot == slot } ?: return@mapNotNull null
            PreviewRow(slot, b.title, b.position, b.percent, a.position, a.percent)
        }
        afterOrder = after
        message = "预览（一个字节都没写）：影响 ${rows.size} 个元素，" +
            "新队首 #${after.firstOrNull()?.slot ?: "-"}（${fmt(after.firstOrNull()?.percent ?: 0.0)}%）"
        messageOk = false
    }

    fun doApply() {
        val mgr = manager
        if (mgr == null) {
            message = "没有打开集合：无法写盘"
            return
        }
        val ch = change()
        if (ch == null) {
            message = "先选至少一个元素"
            messageOk = false
            return
        }
        val affected = mgr.applyChange(ch)
        refresh++
        if (affected > 0) {
            message = "已写入：影响 $affected 个元素（一次事务写回 info/priority.sub）" +
                " · 新队首 #${mgr.queue().firstOrNull()?.slot ?: "-"}"
            messageOk = true
            val ids = mgr.rawQueue()
            afterOrder = mgr.entriesOf(ids)
            val before = rows
            rows = before.mapNotNull { r ->
                val a = afterOrder.firstOrNull { it.slot == r.slot } ?: return@mapNotNull null
                r.copy(afterPos = a.position, afterPct = a.percent)
            }
        } else {
            message = "没有生效：参数不成立（区间太窄 / 成员不在队列）"
            messageOk = false
        }
        onApplied(affected)
    }

    LaunchedEffect(runPreviewOnStart) {
        if (runPreviewOnStart) {
            if (chosen.isEmpty()) chosen = entries.take(3).map { it.slot }.toSet()
            doPreview()
        }
    }

    PrioDialogFrame(
        title = "展开优先级 · Modify Priorities",
        subtitle = "原版 uSpreadPrioritiesDlg：Increase / Decrease / Spread + Change(%) + Min/Max。" +
            "本对话框先预览（纯计算）再写盘；多选元素之间的相对顺序不变。",
        pill = "先预览，再写盘",
        width = 900.dp,
        onDismiss = onDismiss
    ) {
        PrioSection("① 模式")
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            PrioChip("展开 Spread", mode == SpreadMode.SPREAD) { mode = SpreadMode.SPREAD }
            PrioChip("增加 Increase", mode == SpreadMode.INCREASE) { mode = SpreadMode.INCREASE }
            PrioChip("减少 Decrease", mode == SpreadMode.DECREASE) { mode = SpreadMode.DECREASE }
            Spacer(Modifier.width(Sp.s))
            Text(
                when (mode) {
                    SpreadMode.SPREAD -> "按区间把成员铺开：起始元素拿较高的百分比（更靠前）"
                    SpreadMode.INCREASE -> "每个成员百分点 +${changePercent}（整体更靠前）"
                    SpreadMode.DECREASE -> "每个成员百分点 −${changePercent}（整体更靠后）"
                },
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
        }

        PrioSection("② 选中元素（队列面板的多选；也可以在这里快捷选）")
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            entries.take(16).forEach { e ->
                PrioChip(
                    text = "#${e.slot}",
                    selected = e.slot in chosen,
                    tint = if (e.isDue) colors.warning else colors.primary
                ) {
                    chosen = if (e.slot in chosen) chosen - e.slot else chosen + e.slot
                }
            }
            if (entries.size > 16) Text("…共 ${entries.size}", fontSize = 10.5.sp, color = colors.textSecondary)
        }
        Spacer(Modifier.height(4.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            PrioButton("前 3 项") { chosen = entries.take(3).map { it.slot }.toSet() }
            PrioButton("前 5 项") { chosen = entries.take(5).map { it.slot }.toSet() }
            PrioButton("全部") { chosen = entries.map { it.slot }.toSet() }
            PrioButton("清空") { chosen = emptySet() }
            Spacer(Modifier.weight(1f))
            Text("已选 ${effective.size} 个", fontSize = 11.sp, color = colors.textSecondary)
        }

        PrioSection("③ 参数")
        if (mode == SpreadMode.SPREAD) {
            PrioSliderRow("起始元素 %（靠前）", fromPercent, 0..100, " %") { fromPercent = it }
            PrioSliderRow("末尾元素 %（靠后）", toPercent, 0..100, " %") { toPercent = it }
            Text(
                "成员按队列里的先后依次落在 $fromPercent% … $toPercent%（端点无序；" +
                    "百分比越大越靠前）。区间对 ${effective.size} 个成员太窄时会拒绝写盘。",
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
        } else {
            PrioSliderRow("增减量 %（百分点）", changePercent, 0..100, " %") { changePercent = it }
            Text(
                "原版这里是乘数（Priority × Change）；本实现按百分点增量，" +
                    "在 0% / 100% 附近仍然单调可控。结果夹到 [0, 100]。",
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
        }

        Spacer(Modifier.height(Sp.s))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            PrioButton("预览（不写盘）", primary = true, enabled = manager != null && effective.isNotEmpty()) { doPreview() }
            PrioButton("应用（写盘）", enabled = manager != null && effective.isNotEmpty() && rows.isNotEmpty()) { doApply() }
            PrioButton("关闭", onClick = onDismiss)
        }
        Spacer(Modifier.height(Sp.s))
        PrioMessage(message, messageOk)

        // ── 改前 / 改后 对比 ──
        if (rows.isNotEmpty()) {
            Spacer(Modifier.height(Sp.s))
            HLine()
            Spacer(Modifier.height(Sp.s))
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text(
                    if (messageOk) "已写入结果：改前 → 改后" else "模拟预览：改前（折中） → 改后（预览）",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (messageOk) colors.success else colors.primary
                )
                Spacer(Modifier.weight(1f))
                SmallPill("${rows.size} 个成员", colors.primary)
                Spacer(Modifier.width(Sp.xs))
                SmallPill("队列 ${entries.size} 项", colors.textSecondary)
            }
            Spacer(Modifier.height(6.dp))
            Row(
                Modifier.fillMaxWidth().padding(vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("槽位", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(56.dp))
                Text("标题", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.weight(1f))
                Text("改前位置", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(76.dp))
                Text("改前 %", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(70.dp))
                Text("→", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(20.dp))
                Text("改后位置", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(76.dp))
                Text("改后 %", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(70.dp))
            }
            HLine()
            rows.forEach { r ->
                Row(
                    Modifier.fillMaxWidth().padding(vertical = 3.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("#${r.slot}", fontSize = 11.5.sp, color = colors.textSecondary, fontFamily = FontFamily.Monospace, modifier = Modifier.width(56.dp))
                    Text(
                        r.title.ifEmpty { "(无标题)" },
                        fontSize = 11.5.sp,
                        color = colors.textPrimary,
                        maxLines = 1,
                        modifier = Modifier.weight(1f).padding(end = Sp.s)
                    )
                    Text("${r.beforePos + 1}", fontSize = 11.5.sp, color = colors.textSecondary, fontFamily = FontFamily.Monospace, modifier = Modifier.width(76.dp))
                    Text("${fmt(r.beforePct)}%", fontSize = 11.5.sp, color = colors.textSecondary, fontFamily = FontFamily.Monospace, modifier = Modifier.width(70.dp))
                    Text("→", fontSize = 11.5.sp, color = colors.textDisabled, modifier = Modifier.width(20.dp))
                    Text("${r.afterPos + 1}", fontSize = 11.5.sp, color = colors.primary, fontFamily = FontFamily.Monospace, modifier = Modifier.width(76.dp))
                    Text("${fmt(r.afterPct)}%", fontSize = 11.5.sp, color = colors.primary, fontFamily = FontFamily.Monospace, modifier = Modifier.width(70.dp))
                }
                HLine()
            }
            if (afterOrder.isNotEmpty()) {
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "预览后的队列顺序：" + afterOrder.joinToString("  ") { "#${it.slot}(${it.percent.roundToInt()}%)" },
                    fontSize = 10.5.sp,
                    color = colors.textSecondary,
                    lineHeight = 15.sp
                )
            }
        }

        if (entries.isEmpty()) {
            Spacer(Modifier.height(Sp.s))
            Text("队列为空：没有可展开的元素", fontSize = 12.sp, color = colors.textDisabled)
        }
    }
}

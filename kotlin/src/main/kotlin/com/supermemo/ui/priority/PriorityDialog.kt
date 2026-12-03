package com.supermemo.ui.priority

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.LocalTextStyle
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.PriorityEntry
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════
 *  调整优先级对话框（对应原版 `uPriorityDlg` = Alt+P 的 Element Priority）
 * ═══════════════════════════════════════════════════════════════
 *
 * 原版这张表里有 Position / Percent / Before / After / TrackBar + 右键
 * Increase priority / Decrease priority（PRIORITY_POSTPONE_REPORT.md §3.4.1 的实测
 * 结论：Priority 轴没有 Set/Spread 之外的独立命令，「把元素设到某位置」就是这张表）。
 * 这里把原版的控件一一接上 [DefaultPriorityManager.applyChange]：
 *
 * ```
 *   Position 滑杆 / 百分比滑杆  → SET_POSITION（argument = 0 基目标下标）
 *   +5 / +10 / +25 / +50 …      → CHANGE（argument = 百分点增量，相对增减）
 *   队首 / 队尾                  → MOVE_TO_TOP / MOVE_TO_BOTTOM
 *   Before / After（参照槽位）   → MOVE_BEFORE / MOVE_AFTER
 * ```
 *
 * 每次操作都**真的写盘**（一次 `putQueueOrder`），然后显示
 * 「改前 第 i 位 (x%) → 改后 第 j 位 (y%)」。
 * 多选时整块移动，块内相对顺序不变。
 */
@Composable
fun PriorityDialog(
    manager: DefaultPriorityManager?,
    slots: List<Int> = emptyList(),
    onApplied: (Int) -> Unit = {},
    onDismiss: () -> Unit = {},
    runPreviewOnStart: Boolean = false
) {
    val colors = AppTheme.colors
    var refresh by remember { mutableStateOf(0) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageOk by remember { mutableStateOf(false) }
    var targetText by remember { mutableStateOf("") }
    var picked by remember { mutableStateOf(slots) }

    val entries: List<PriorityEntry> = remember(manager, refresh) { manager?.queue() ?: emptyList() }
    val working: List<Int> = picked.filter { slot -> entries.any { it.slot == slot } }
        .ifEmpty { listOfNotNull(entries.firstOrNull()?.slot) }
    val primary: PriorityEntry? = entries.firstOrNull { it.slot == working.firstOrNull() }

    var positionSlider by remember(primary?.slot, entries.size) {
        mutableStateOf(primary?.position ?: 0)
    }
    var percentSlider by remember(primary?.slot, entries.size) {
        mutableStateOf((primary?.percent ?: 100.0).roundToInt())
    }
    var referenceText by remember(working) {
        mutableStateOf(
            entries.firstOrNull { it.slot !in working }?.slot?.toString() ?: ""
        )
    }

    fun fmt(v: Double): String = "%.1f".format(v)

    fun run(change: PriorityChange, what: String) {
        val mgr = manager
        if (mgr == null) {
            message = "没有打开集合：无法调整"
            messageOk = false
            return
        }
        val slot = change.slots.firstOrNull()
        val before = entries.firstOrNull { it.slot == slot }
        val affected = mgr.applyChange(change)
        refresh++
        val after = mgr.queue().firstOrNull { it.slot == slot }
        if (affected > 0 && after != null) {
            message = if (before != null) {
                "$what：slot $slot 第 ${before.position + 1} 位 (${fmt(before.percent)}%)" +
                    " → 第 ${after.position + 1} 位 (${fmt(after.percent)}%)"
            } else {
                "$what：影响 $affected 个元素，slot $slot 现在第 ${after.position + 1} 位"
            }
            messageOk = true
            positionSlider = after.position
            percentSlider = after.percent.roundToInt()
        } else {
            message = "$what：没有生效（元素不在队列 / 参照槽位不合法 / 参数不成立）"
            messageOk = false
        }
        onApplied(affected)
    }

    fun positionOfPercent(percent: Int): Int {
        val n = entries.size
        if (n <= 1) return 0
        return ((100.0 - percent.toDouble().coerceIn(0.0, 100.0)) / 100.0 * (n - 1))
            .roundToInt().coerceIn(0, n - 1)
    }

    fun runPreview() {
        if (manager == null) {
            message = "没有打开集合：无法调整"
            return
        }
        if (primary == null) {
            message = "队列为空：没有可调整的元素"
            return
        }
        message = "当前：slot ${primary.slot}「${primary.title}」第 ${primary.position + 1}/${entries.size} 位，" +
            "优先级 ${fmt(primary.percent)}%${if (primary.isDue) "（已到期）" else "（未到期）"}"
        messageOk = false
    }

    LaunchedEffect(runPreviewOnStart) {
        if (runPreviewOnStart) runPreview()
    }

    PrioDialogFrame(
        title = "调整优先级 · Element Priority",
        subtitle = "原版 uPriorityDlg 的 Position / Percent / Before / After / Increase·Decrease。" +
            "百分比口径：队首 100%、队尾 0%；每次操作都真写 priority.sub（一次事务）。",
        pill = "Alt+P",
        width = 780.dp,
        onDismiss = onDismiss
    ) {
        // ── 选中的元素 ──
        PrioSection("元素（来自队列面板的多选；没有选中时默认队首）")
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            entries.take(14).forEach { e ->
                PrioChip(
                    text = "#${e.slot}",
                    selected = e.slot in working,
                    tint = if (e.isDue) colors.warning else colors.primary
                ) {
                    picked = if (e.slot in picked && picked.size > 1) picked - e.slot else listOf(e.slot)
                }
                Spacer(Modifier.width(4.dp))
            }
            if (entries.size > 14) {
                Text("… 共 ${entries.size} 项", fontSize = 10.5.sp, color = colors.textSecondary)
            }
        }
        Spacer(Modifier.height(Sp.s))

        if (primary == null) {
            Text("队列为空（或选中的元素已不在队列里）", fontSize = 12.sp, color = colors.textDisabled)
            Spacer(Modifier.height(Sp.m))
            Row { PrioButton("关闭", onClick = onDismiss) }
            return@PrioDialogFrame
        }

        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            TypeBadge(primary.type)
            Spacer(Modifier.width(Sp.s))
            Text(
                primary.title.ifEmpty { "(无标题 #${primary.slot})" },
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f)
            )
            SmallPill("slot ${primary.slot}", colors.textSecondary)
            Spacer(Modifier.width(Sp.xs))
            if (primary.isDue) SmallPill("到期", colors.warning) else SmallPill("未到期", colors.textSecondary)
        }
        Spacer(Modifier.height(Sp.xs))
        KeyValue("Position", "${primary.position + 1} / ${entries.size}（0 基下标 ${primary.position}）")
        KeyValue("Percent", "${fmt(primary.percent)}%")
        if (working.size > 1) {
            KeyValue("多选块", "${working.size} 个：${working.joinToString(", ")}（块内顺序不变）")
        }

        Spacer(Modifier.height(Sp.m))
        HLine()
        PrioSection("① Position：移到指定下标（SET_POSITION）")
        PrioSliderRow("目标位置", positionSlider, 0..(entries.size - 1), " 位", enabled = manager != null) {
            positionSlider = it
        }
        Text(
            "第 ${positionSlider + 1} 位 · 该位置百分比 ${fmt(manager?.percentAt(positionSlider, entries.size) ?: 0.0)}%",
            fontSize = 11.sp,
            color = colors.textSecondary
        )
        Spacer(Modifier.height(4.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            PrioButton("应用位置", primary = true, enabled = manager != null) {
                run(
                    PriorityChange(working, PriorityAction.SET_POSITION, positionSlider),
                    "SET_POSITION"
                )
            }
            PrioButton("队首", enabled = manager != null) {
                run(PriorityChange(working, PriorityAction.MOVE_TO_TOP), "MOVE_TO_TOP")
            }
            PrioButton("队尾", enabled = manager != null) {
                run(PriorityChange(working, PriorityAction.MOVE_TO_BOTTOM), "MOVE_TO_BOTTOM")
            }
        }

        PrioSection("② Percent：按百分比落位（等价 SET_POSITION）")
        PrioSliderRow("目标百分比", percentSlider, 0..100, " %", enabled = manager != null) {
            percentSlider = it
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            PrioButton("应用百分比", primary = true, enabled = manager != null) {
                run(
                    PriorityChange(working, PriorityAction.SET_POSITION, positionOfPercent(percentSlider)),
                    "SET_POSITION(百分比 $percentSlider%)"
                )
            }
            PrioButton("100%（队首）", enabled = manager != null) {
                run(PriorityChange(working, PriorityAction.SET_POSITION, 0), "SET_POSITION(100%)")
            }
            PrioButton("0%（队尾）", enabled = manager != null) {
                run(
                    PriorityChange(working, PriorityAction.SET_POSITION, entries.size - 1),
                    "SET_POSITION(0%)"
                )
            }
        }

        PrioSection("③ Increase / Decrease：相对增减（CHANGE，argument = 百分点增量）")
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            listOf(50, 25, 10, 5).forEach { d ->
                PrioChip("+$d%", enabled = manager != null) {
                    run(PriorityChange(working, PriorityAction.CHANGE, d), "CHANGE +$d%")
                }
            }
            Spacer(Modifier.width(Sp.s))
            listOf(-5, -10, -25, -50).forEach { d ->
                PrioChip("$d%", enabled = manager != null) {
                    run(PriorityChange(working, PriorityAction.CHANGE, d), "CHANGE $d%")
                }
            }
        }

        PrioSection("④ Before / After：移到参照元素之前 / 之后（MOVE_BEFORE / MOVE_AFTER）")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("参照槽位", fontSize = 12.sp, color = colors.textSecondary)
            OutlinedTextField(
                value = referenceText,
                onValueChange = { v -> referenceText = v.filter { it.isDigit() }.take(6) },
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 12.sp),
                modifier = Modifier.width(90.dp)
            )
            val ref = referenceText.toIntOrNull()
            PrioButton("移到 #$referenceText 之前", enabled = manager != null && ref != null) {
                if (ref != null) run(PriorityChange(working, PriorityAction.MOVE_BEFORE, ref), "MOVE_BEFORE #$ref")
            }
            PrioButton("之后", enabled = manager != null && ref != null) {
                if (ref != null) run(PriorityChange(working, PriorityAction.MOVE_AFTER, ref), "MOVE_AFTER #$ref")
            }
        }

        Spacer(Modifier.height(Sp.m))
        HLine()
        Spacer(Modifier.height(Sp.s))
        PrioMessage(message, messageOk)
        Spacer(Modifier.height(Sp.s))
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(
                "提示：Increase 越大越靠前（百分比变大）；多选时整块移动，块内相对顺序不变。",
                fontSize = 10.5.sp,
                color = colors.textDisabled,
                modifier = Modifier.weight(1f)
            )
            PrioButton("刷新", enabled = manager != null) {
                refresh++
                runPreview()
            }
            Spacer(Modifier.width(Sp.s))
            PrioButton("关闭", onClick = onDismiss)
        }
    }
}

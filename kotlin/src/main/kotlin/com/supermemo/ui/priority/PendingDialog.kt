package com.supermemo.ui.priority

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.PriorityEntry
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════
 *  设置 pending 对话框（对应原版 `uSetPendingDlg` / Queue / Undismiss）
 * ═══════════════════════════════════════════════════════════════
 *
 * 原版 `uSetPendingDlg` 的控件只有「Pending size」（= `priority.sub` 长度）与一个
 * 位置 SpinEdit（R10 实测：`Setpendingordinal1` 就是「把元素放到待复习队列的第 N 位」，
 * 直接重排 `info\priority.sub`）。所以本对话框做三件事，全部真调
 * [DefaultPriorityManager]：
 *
 * ```
 *   Pending size             manager.pendingSize()（priority.sub 的条目数）
 *   移到第 N 位               applyChange(SET_POSITION, argument = N − 1)
 *   设为 pending / 取消       setPending(slot, true/false)
 * ```
 *
 * ── pending 的物理含义（见 `engine/PriorityManager.kt` 类注释） ──────────
 *   `setPending(true)` 写 `+1 = 0`，元素从**学习队列视图**（[DefaultPriorityManager.queue]）
 *   消失，但仍占着 `priority.sub` 里的位置（原版也是这样：pending 元素本来就在队列表里）。
 *   `setPending(false)` 写 `+1 = 1` 并把它挪到队尾（一次事务里两件事一起提交）。
 *   完整的「打回 pending」（reps / interval / ratio 清零）请用学习模块的
 *   `LearningEngine.queue(slot)`。
 */
@Composable
fun PendingDialog(
    manager: DefaultPriorityManager?,
    slots: List<Int> = emptyList(),
    onApplied: (Int) -> Unit = {},
    onDismiss: () -> Unit = {},
    runPreviewOnStart: Boolean = false
) {
    val colors = AppTheme.colors
    var refresh by remember { mutableStateOf(0) }
    var selectedSlot by remember { mutableStateOf(slots.firstOrNull()) }
    var positionText by remember { mutableStateOf("1") }
    var message by remember { mutableStateOf<String?>(null) }
    var messageOk by remember { mutableStateOf(false) }

    val entries: List<PriorityEntry> = remember(manager, refresh) { manager?.queue() ?: emptyList() }
    val pendings: List<PriorityEntry> = remember(manager, refresh) { manager?.pendingEntries() ?: emptyList() }
    val pendingSize: Int = remember(manager, refresh) { manager?.pendingSize() ?: 0 }

    /** 没点过就先默认第一个（不在 composition 里写 state） */
    val activeSlot: Int? = selectedSlot
        ?: entries.firstOrNull()?.slot
        ?: pendings.firstOrNull()?.slot

    fun note(text: String, ok: Boolean) {
        message = text
        messageOk = ok
    }

    fun setPending(slot: Int, pending: Boolean) {
        val mgr = manager
        if (mgr == null) {
            note("没有打开集合：无法改 pending", false)
            return
        }
        val ok = mgr.setPending(slot, pending)
        refresh++
        if (ok) {
            if (pending) {
                note(
                    "slot $slot → pending（+1 = 0）：已从学习队列视图移除，" +
                        "priority.sub 里仍保留位置（原版同样把 pending 元素放在队列表里）",
                    true
                )
            } else {
                note("slot $slot → 已排程（+1 = 1）并挪到队尾（一次事务提交）", true)
            }
            onApplied(1)
        } else {
            note("slot $slot：槽位不存在或已删除（titleTextId = −1）", false)
        }
    }

    fun moveTo(index: Int) {
        val mgr = manager
        val slot = activeSlot
        if (mgr == null || slot == null) {
            note("先选一个元素", false)
            return
        }
        val affected = mgr.applyChange(PriorityChange(listOf(slot), PriorityAction.SET_POSITION, index))
        refresh++
        val after = mgr.queue().firstOrNull { it.slot == slot }
        if (affected > 0) {
            note(
                "slot $slot → 第 ${(after?.position ?: index) + 1} 位" +
                    if (after != null) "（${"%.1f".format(after.percent)}%）" else "",
                true
            )
            onApplied(affected)
        } else {
            note("slot $slot：没有生效（位置超出范围 / 元素不在队列里）", false)
        }
    }

    fun refreshPreview() {
        if (manager == null) {
            note("没有打开集合：无法读取 pending 队列", false)
            return
        }
        note(
            "Pending size = $pendingSize 项（priority.sub 总长）；" +
                "学习队列里 ${entries.size} 项，pending ${pendings.size} 项",
            false
        )
    }

    LaunchedEffect(runPreviewOnStart) {
        if (runPreviewOnStart) refreshPreview()
    }
    PrioDialogFrame(
        title = "设置 pending · Set Pending / Queue",
        subtitle = "原版 uSetPendingDlg：Pending size（= priority.sub 长度）+ 位置。 " +
            "pending 元素仍占着 priority.sub 的位置，只是不进学习队列（queue() 会过滤 +1 = 0）。",
        pill = "Queue / Undismiss",
        width = 860.dp,
        onDismiss = onDismiss
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            SmallPill("Pending size $pendingSize", colors.primary)
            Spacer(Modifier.width(Sp.xs))
            SmallPill("学习队列 ${entries.size}", colors.textSecondary)
            Spacer(Modifier.width(Sp.xs))
            SmallPill("pending ${pendings.size}", colors.warning)
            Spacer(Modifier.weight(1f))
            PrioButton("刷新", enabled = manager != null) { refresh++; refreshPreview() }
        }
        Spacer(Modifier.height(Sp.xs))
        KeyValue("当前选择", activeSlot?.let { "slot $it" } ?: "（无）")
        PrioMessage(message, messageOk)

        // ── 移到第 N 位 ──
        PrioSection("① 位置：把选中元素移到 priority.sub 的第 N 位（0 基下标 N−1）")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("第", fontSize = 12.sp, color = colors.textSecondary)
            OutlinedTextField(
                value = positionText,
                onValueChange = { v -> positionText = v.filter { it.isDigit() }.take(6) },
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(fontSize = 12.sp),
                modifier = Modifier.width(90.dp)
            )
            Text("位（1 .. ${pendingSize.coerceAtLeast(1)}）", fontSize = 12.sp, color = colors.textSecondary)
            PrioButton("移到该位置", primary = true, enabled = manager != null && activeSlot != null) {
                val n = positionText.toIntOrNull() ?: return@PrioButton
                moveTo((n - 1).coerceIn(0, (pendingSize - 1).coerceAtLeast(0)))
            }
            PrioButton("队首", enabled = manager != null && activeSlot != null) { moveTo(0) }
            PrioButton("队尾", enabled = manager != null && activeSlot != null) {
                moveTo((pendingSize - 1).coerceAtLeast(0))
            }
        }

        // ── 学习队列（非 pending） ──
        PrioSection("② 学习队列里的元素（点一行选中；可设为 pending）")
        if (entries.isEmpty()) {
            Text("学习队列为空。", fontSize = 11.5.sp, color = colors.textDisabled, modifier = Modifier.padding(Sp.s))
        } else {
            entries.forEach { e ->
                PendingRow(
                    entry = e,
                    selected = e.slot == activeSlot,
                    tint = colors.primary,
                    onSelect = { selectedSlot = e.slot }
                ) {
                    PrioButton("设为 pending", enabled = manager != null) { setPending(e.slot, true) }
                }
            }
        }

        // ── pending 列表 ──
        PrioSection("③ pending 元素（+1 = 0；不在学习队列里，但仍占 priority.sub 的位置）")
        if (pendings.isEmpty()) {
            Text("没有 pending 元素。", fontSize = 11.5.sp, color = colors.textDisabled, modifier = Modifier.padding(Sp.s))
        } else {
            pendings.forEach { e ->
                PendingRow(
                    entry = e,
                    selected = e.slot == activeSlot,
                    tint = colors.warning,
                    onSelect = { selectedSlot = e.slot }
                ) {
                    PrioButton("取消 pending（→ 队尾）", enabled = manager != null) {
                        setPending(e.slot, false)
                    }
                }
            }
        }

        Spacer(Modifier.height(Sp.m))
        HLine()
        Spacer(Modifier.height(Sp.s))
        Text(
            "说明：完整的「打回 pending」还要把 reps / interval / ratio / +40 清零（原版 Remember 的行为），" +
                "那属于学习模块的 LearningEngine.queue(slot)；本对话框只改队列成员身份（+1 与 priority.sub）。",
            fontSize = 10.5.sp,
            color = colors.textDisabled,
            lineHeight = 15.sp
        )
        Spacer(Modifier.height(Sp.s))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            PrioButton("恢复全部 pending → 已排程") {
                val mgr = manager
                if (mgr == null) {
                    note("没有打开集合：无法写盘", false)
                } else {
                    var n = 0
                    pendings.forEach { p -> if (mgr.setPending(p.slot, false)) n++ }
                    refresh++
                    note("已把 $n 个 pending 元素改回已排程并挪到队尾（每个一次事务）", n > 0)
                    onApplied(n)
                }
            }
            Spacer(Modifier.weight(1f))
            PrioButton("关闭", onClick = onDismiss)
        }
    }
}

@Composable
private fun PendingRow(
    entry: PriorityEntry,
    selected: Boolean,
    tint: Color,
    onSelect: () -> Unit,
    trailing: @Composable () -> Unit
) {
    val colors = AppTheme.colors
    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .background(
                    if (selected) colors.selected else Color.Transparent,
                    RoundedCornerShape(Rad.s)
                )
                .clickable { onSelect() }
                .padding(horizontal = Sp.s, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                "${entry.position + 1}",
                fontSize = 11.5.sp,
                color = colors.textSecondary,
                fontFamily = FontFamily.Monospace,
                modifier = Modifier.width(28.dp)
            )
            Box(Modifier.width(62.dp)) { TypeBadge(entry.type) }
            Text(
                entry.title.ifEmpty { "(无标题 #${entry.slot})" },
                fontSize = 11.5.sp,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(end = Sp.s)
            )
            Text(
                "slot ${entry.slot}",
                fontSize = 10.5.sp,
                color = tint,
                fontFamily = FontFamily.Monospace,
                modifier = Modifier.width(70.dp)
            )
            trailing()
        }
        HLine()
    }
}

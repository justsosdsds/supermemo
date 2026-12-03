package com.supermemo.ui.priority

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.PriorityAction
import com.supermemo.core.PriorityChange
import com.supermemo.core.PriorityEntry
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════
 *  队列面板 —— 优先级队列列表（对应原版 uOrderEditor / 状态栏的 Priority 列）
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据全部来自 [DefaultPriorityManager.queue]（= `info/priority.sub` 的顺序）：
 *   · `#`      `position + 1`，1 = 队首 = 最高优先级
 *   · 类型徽章 / 标题
 *   · **百分比**：契约口径 `100 × (n−1−position)/(n−1)`，队首 100%、队尾 0%
 *   · **到期状态**：`dayIndex(+20) + interval <= today`
 *
 * ── 拖拽调序（真调 [DefaultPriorityManager.applyChange]） ────────────────
 * 每行左侧的 `≡` 是拖拽把手：按住上下拖 N 行，松手时换算成
 * `PriorityChange(slots=[该元素], action=SET_POSITION, argument=目标原始下标)`，
 * 由引擎**一次事务写回整条 `priority.sub`**，随后刷新列表。
 * 工具条上的「队首 / 队尾 / 上移 / 下移」走同一套 `applyChange`。
 *
 * 选中状态由调用方持有（多选交给 [PriorityDialog] / [SpreadDialog] / [PendingDialog] 用）。
 */
@Composable
fun QueuePanel(
    manager: DefaultPriorityManager?,
    modifier: Modifier = Modifier,
    selected: Set<Int> = emptySet(),
    onSelectionChange: (Set<Int>) -> Unit = {},
    refreshKey: Int = 0,
    showHeader: Boolean = true,
    onOpenPriority: () -> Unit = {},
    onOpenSpread: () -> Unit = {},
    onOpenPending: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var localRefresh by remember { mutableStateOf(0) }
    var message by remember { mutableStateOf<String?>(null) }
    var messageOk by remember { mutableStateOf(false) }
    var dragSlot by remember { mutableStateOf<Int?>(null) }
    var dragDy by remember { mutableStateOf(0f) }

    val entries: List<PriorityEntry> = remember(manager, refreshKey, localRefresh) {
        manager?.queue() ?: emptyList()
    }
    val pendingSize: Int = remember(manager, refreshKey, localRefresh) {
        manager?.pendingSize() ?: 0
    }

    val rowHeight = 34.dp
    val rowPx = with(LocalDensity.current) { rowHeight.toPx() }

    fun apply(change: PriorityChange, what: String) {
        val mgr = manager
        if (mgr == null) {
            message = "没有打开集合：无法调整队列"
            messageOk = false
            return
        }
        val affected = mgr.applyChange(change)
        localRefresh++
        val after = mgr.queue()
        val first = change.slots.firstOrNull()
        val position = after.indexOfFirst { it.slot == first }
        message = if (affected > 0 && position >= 0) {
            "$what：影响 $affected 个元素 · $first 现在第 ${position + 1} 位" +
                "（${"%.1f".format(after[position].percent)}%，一次提交写回 priority.sub）"
        } else {
            "$what：没有生效（元素不在队列里 / 参数不成立）"
        }
        messageOk = affected > 0
    }

    Column(modifier.fillMaxWidth()) {
        if (showHeader) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text(
                    "优先级队列",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textPrimary
                )
                Spacer(Modifier.width(Sp.s))
                SmallPill("${entries.size}", colors.primary)
                Spacer(Modifier.width(Sp.xs))
                SmallPill("到期 ${entries.count { it.isDue }}", colors.warning)
                Spacer(Modifier.width(Sp.xs))
                SmallPill("pending $pendingSize", colors.textSecondary)
                Spacer(Modifier.weight(1f))
                PrioButton("调整优先级…", onClick = onOpenPriority)
                Spacer(Modifier.width(Sp.xs))
                PrioButton("展开…", onClick = onOpenSpread)
                Spacer(Modifier.width(Sp.xs))
                PrioButton("pending…", onClick = onOpenPending)
            }
            Spacer(Modifier.height(Sp.s))
        }

        // ── 选中项工具条（多选动作全部走 applyChange） ──
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(
                if (selected.isEmpty()) "点一行选中；可多选（Ctrl 由调用方实现，这里点一行切换）"
                else "已选 ${selected.size} 个：${selected.sorted().joinToString(", ")}",
                fontSize = 10.5.sp,
                color = colors.textSecondary,
                modifier = Modifier.weight(1f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            PrioButton("队首", enabled = selected.isNotEmpty()) {
                apply(PriorityChange(selected.toList(), PriorityAction.MOVE_TO_TOP), "移到队首")
            }
            Spacer(Modifier.width(Sp.xs))
            PrioButton("队尾", enabled = selected.isNotEmpty()) {
                apply(PriorityChange(selected.toList(), PriorityAction.MOVE_TO_BOTTOM), "移到队尾")
            }
            Spacer(Modifier.width(Sp.xs))
            PrioButton("上移", enabled = selected.isNotEmpty()) {
                val first = entries.firstOrNull { it.slot in selected } ?: return@PrioButton
                apply(
                    PriorityChange(selected.toList(), PriorityAction.SET_POSITION, (first.position - 1).coerceAtLeast(0)),
                    "上移"
                )
            }
            Spacer(Modifier.width(Sp.xs))
            PrioButton("下移", enabled = selected.isNotEmpty()) {
                val last = entries.lastOrNull { it.slot in selected } ?: return@PrioButton
                apply(
                    PriorityChange(
                        selected.toList(),
                        PriorityAction.SET_POSITION,
                        (last.position + 1).coerceAtMost((entries.lastOrNull()?.position ?: 0))
                    ),
                    "下移"
                )
            }
            Spacer(Modifier.width(Sp.xs))
            PrioButton("清空选择", enabled = selected.isNotEmpty()) { onSelectionChange(emptySet()) }
        }
        Spacer(Modifier.height(6.dp))
        PrioMessage(message, messageOk)
        Spacer(Modifier.height(Sp.xs))
        HLine()

        if (entries.isEmpty()) {
            Text(
                if (manager == null) "没有打开集合：队列为空" else "队列为空（priority.sub 里没有非 pending 元素）",
                fontSize = 12.sp,
                color = colors.textDisabled,
                modifier = Modifier.padding(Sp.l)
            )
            return@Column
        }

        // ── 表头 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("#", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(30.dp))
            Text("类型", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(64.dp))
            Text("标题", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.weight(1f))
            Text("百分比", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(74.dp))
            Text("强度", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(118.dp))
            Text("到期", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(60.dp))
        }
        HLine()

        entries.forEach { entry ->
            val isSelected = entry.slot in selected
            val dragging = dragSlot == entry.slot
            Row(
                Modifier
                    .fillMaxWidth()
                    .height(rowHeight)
                    .background(
                        when {
                            dragging -> colors.primaryBg
                            isSelected -> colors.selected
                            else -> Color.Transparent
                        },
                        RoundedCornerShape(Rad.s)
                    )
                    .clickable {
                        onSelectionChange(
                            if (isSelected) selected - entry.slot else selected + entry.slot
                        )
                    }
                    .padding(horizontal = Sp.s),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // 拖拽把手：拖 N 行 → SET_POSITION
                Box(
                    Modifier
                        .width(26.dp)
                        .fillMaxHeight()
                        .pointerInput(entry.slot, entries) {
                            detectDragGestures(
                                onDragStart = {
                                    dragSlot = entry.slot
                                    dragDy = 0f
                                },
                                onDrag = { change, amount ->
                                    change.consume()
                                    dragDy += amount.y
                                },
                                onDragEnd = {
                                    val index = entries.indexOfFirst { it.slot == entry.slot }
                                    val rows = (dragDy / rowPx).roundToInt()
                                    dragSlot = null
                                    dragDy = 0f
                                    if (index >= 0 && rows != 0) {
                                        val target = (index + rows).coerceIn(0, entries.size - 1)
                                        if (target != index) {
                                            apply(
                                                PriorityChange(
                                                    listOf(entry.slot),
                                                    PriorityAction.SET_POSITION,
                                                    entries[target].position
                                                ),
                                                "拖动调序"
                                            )
                                        }
                                    }
                                },
                                onDragCancel = {
                                    dragSlot = null
                                    dragDy = 0f
                                }
                            )
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        "≡",
                        fontSize = 14.sp,
                        color = if (dragging) colors.primary else colors.textDisabled,
                        fontFamily = FontFamily.Monospace
                    )
                }
                Text(
                    "${entry.position + 1}",
                    fontSize = 11.5.sp,
                    color = colors.textSecondary,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.width(30.dp)
                )
                Box(Modifier.width(64.dp)) { TypeBadge(entry.type) }
                Text(
                    entry.title.ifEmpty { "(无标题 #${entry.slot})" },
                    fontSize = 11.5.sp,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f).padding(end = Sp.s)
                )
                Text(
                    "${"%.1f".format(entry.percent)}%",
                    fontSize = 11.5.sp,
                    color = colors.textPrimary,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.width(74.dp)
                )
                Box(Modifier.width(118.dp)) {
                    PrioPercentBar(percent = entry.percent, due = entry.isDue, width = 108.dp)
                }
                Box(Modifier.width(60.dp)) {
                    if (entry.isDue) SmallPill("到期", colors.warning)
                    else SmallPill("未到期", colors.textSecondary)
                }
            }
            HLine()
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            "百分比口径：队首 = 100%（契约 PriorityEntry.percent），队尾 = 0%；" +
                "拖 ≡ 上下挪位会立刻一次提交写回 info/priority.sub。",
            fontSize = 10.sp,
            color = colors.textDisabled,
            modifier = Modifier.widthIn(min = 200.dp)
        )
    }
}

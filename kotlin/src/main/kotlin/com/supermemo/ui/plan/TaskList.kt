package com.supermemo.ui.plan

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.material.LocalTextStyle
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.TaskEntry
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import java.time.LocalDate

/**
 * ═══════════════════════════════════════════════════════════════
 *  任务列表（M 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据 = `PlanService.tasks()`：`ElementInfo.dat` 里的 **type = 2** 元素，
 * 有 57 字节任务记录时补上 Deadline / Value。
 *
 * 交互：
 *   · 按到期日排序（无到期日的排最后）；勾选框 = 完成 / 取消完成
 *     （`completeTask` → 元素 +1 状态改 2；`reopenTask` → 回 0）
 *   · 顶部有「新任务」行：标题 + 到期日 + 优先级 → `addTask`
 *   · 逾期任务（到期日 < 今天且未完成）用红色到期日标出
 *
 * 本组件不直接持有 `PlanService`（方便预览 / 截图 / 单测），
 * 所有动作通过回调交给上层执行。
 */
@Composable
fun TaskList(
    tasks: List<TaskEntry>,
    modifier: Modifier = Modifier,
    selectedSlot: Int? = null,
    showAddForm: Boolean = true,
    maxHeight: androidx.compose.ui.unit.Dp = 220.dp,
    onSelect: (TaskEntry) -> Unit = {},
    onComplete: (TaskEntry) -> Unit = {},
    onReopen: (TaskEntry) -> Unit = {},
    onAdd: (String, String, Int) -> Unit = { _, _, _ -> }
) {
    val colors = AppTheme.colors
    val today = remember { LocalDate.now().toString() }
    val done = tasks.count { it.done }
    val overdue = tasks.count { !it.done && it.dueDate.isNotBlank() && it.dueDate < today }

    Column(modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("任务", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
            Spacer(Modifier.width(Sp.s))
            Text(
                "${tasks.size} 项 · 完成 $done" + if (overdue > 0) " · 逾期 $overdue" else "",
                fontSize = 10.5.sp,
                color = colors.textSecondary
            )
            Spacer(Modifier.weight(1f))
            Text("按到期日排序", fontSize = 10.sp, color = colors.textDisabled)
        }
        Spacer(Modifier.height(Sp.s))

        if (showAddForm) {
            AddTaskRow(onAdd = onAdd)
            Spacer(Modifier.height(Sp.s))
        }

        if (tasks.isEmpty()) {
            EmptyHint(
                "还没有任务。\n任务 = ElementInfo.dat 里 type=2 的元素 + tasks/Tasks.dat 的 57 字节记录。\n" +
                    "用上面一行新建一个（EXTEST 原集合里没有 Task 元素，所以这里从空开始）。"
            )
            return@Column
        }

        Column(
            Modifier
                .fillMaxWidth()
                .heightIn(max = maxHeight)
                .verticalScroll(rememberScrollState())
        ) {
            tasks.forEach { t ->
                TaskRow(
                    task = t,
                    today = today,
                    selected = selectedSlot == t.slot,
                    onSelect = { onSelect(t) },
                    onToggle = { if (t.done) onReopen(t) else onComplete(t) }
                )
            }
        }
    }
}

@Composable
private fun TaskRow(
    task: TaskEntry,
    today: String,
    selected: Boolean,
    onSelect: () -> Unit,
    onToggle: () -> Unit
) {
    val colors = AppTheme.colors
    val overdue = !task.done && task.dueDate.isNotBlank() && task.dueDate < today
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp)
            .background(
                if (selected) colors.selected.copy(alpha = 0.45f) else colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .clickable { onSelect() }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        CheckBoxSquare(checked = task.done, onClick = onToggle)
        Spacer(Modifier.width(Sp.s))
        Text(
            "#${task.slot}",
            fontSize = 10.sp,
            fontFamily = FontFamily.Monospace,
            color = colors.textDisabled,
            modifier = Modifier.width(34.dp)
        )
        Text(
            task.title,
            fontSize = 12.sp,
            color = if (task.done) colors.textDisabled else colors.textPrimary,
            textDecoration = if (task.done) TextDecoration.LineThrough else null,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        Spacer(Modifier.width(Sp.s))
        if (task.dueDate.isNotBlank()) {
            Text(
                task.dueDate,
                fontSize = 10.5.sp,
                fontFamily = FontFamily.Monospace,
                color = if (overdue) colors.danger else colors.textSecondary,
                fontWeight = if (overdue) FontWeight.Bold else FontWeight.Normal
            )
        } else {
            Text("无到期日", fontSize = 10.sp, color = colors.textDisabled)
        }
        Spacer(Modifier.width(Sp.s))
        if (task.priority != 0) {
            SmallPill(
                "优先级 ${task.priority}",
                if (task.priority >= 7) colors.danger else colors.primary
            )
        }
    }
}

@Composable
private fun AddTaskRow(onAdd: (String, String, Int) -> Unit) {
    var title by remember { mutableStateOf("") }
    var due by remember { mutableStateOf("") }
    var priority by remember { mutableStateOf("5") }

    fun submit() {
        if (title.isBlank()) return
        onAdd(title.trim(), due.trim(), priority.trim().toIntOrNull() ?: 0)
        title = ""
        due = ""
    }

    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        OutlinedTextField(
            value = title,
            onValueChange = { title = it },
            singleLine = true,
            placeholder = { Text("新任务标题", fontSize = 11.sp, color = AppTheme.colors.textDisabled) },
            textStyle = LocalTextStyle.current.copy(fontSize = 12.sp),
            modifier = Modifier.weight(1f).height(46.dp)
        )
        OutlinedTextField(
            value = due,
            onValueChange = { v -> due = v.filter { it.isDigit() || it == '-' || it == '/' }.take(10) },
            singleLine = true,
            placeholder = { Text("到期日 yyyy-mm-dd", fontSize = 11.sp, color = AppTheme.colors.textDisabled) },
            textStyle = LocalTextStyle.current.copy(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace),
            modifier = Modifier.width(136.dp).height(46.dp)
        )
        OutlinedTextField(
            value = priority,
            onValueChange = { v -> priority = v.filter { it.isDigit() }.take(3) },
            singleLine = true,
            placeholder = { Text("优先", fontSize = 11.sp, color = AppTheme.colors.textDisabled) },
            textStyle = LocalTextStyle.current.copy(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace),
            modifier = Modifier.width(64.dp).height(46.dp)
        )
        PrimaryButton("添加", enabled = title.isNotBlank(), onClick = { submit() })
    }
}

/** 勾选框：完成态用主题绿色 */
@Composable
fun CheckBoxSquare(checked: Boolean, onClick: () -> Unit, size: androidx.compose.ui.unit.Dp = 16.dp) {
    val colors = AppTheme.colors
    Box(
        Modifier
            .width(size)
            .height(size)
            .background(
                if (checked) colors.success else colors.surface,
                RoundedCornerShape(Rad.s)
            )
            .border(1.dp, if (checked) colors.success else colors.border, RoundedCornerShape(Rad.s))
            .clickable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        if (checked) {
            Text("✓", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color.White)
        }
    }
}

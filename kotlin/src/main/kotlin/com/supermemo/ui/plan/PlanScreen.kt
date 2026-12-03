package com.supermemo.ui.plan

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.PlanEntry
import com.supermemo.core.TaskEntry
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.Rad
import java.awt.Cursor
import java.time.LocalDate
import java.time.YearMonth
import com.supermemo.engine.PlanSchedule

/**
 * ═══════════════════════════════════════════════════════════════
 *  计划视图 —— 日历 grid + 拖拽排计划（M 模块）
 * ═══════════════════════════════════════════════════════════════
 *
 * 数据来源（全部真实）：
 *   · 计划 = `plans\<schedule>.txt`（原版格式：`[Length] Hours` + `[Schedule] ActivityN`）。
 *     原版日程**没有日期字段**，所以：
 *       - 文件名是 ISO 日期（`2026-12-05.txt`）的日程才会出现在日历格子里；
 *       - 普通名字的日程（如 `Default schedule`）列在右侧「日程」面板，可**拖到日历**——
 *         拖到某天就等于把这条活动追加进 `plans\<那天>.txt`（新建日程）。
 *   · 每格右下角的绿色数字 = 那天**实际**学习分钟（`stats/time.tim`）。
 *   · 任务用 [TaskList]，实际时间用 [TimeChart]，两者可独立使用。
 *
 * 拖拽实现：Compose Desktop 1.6 的 drag&drop API 还在实验期，这里用
 * `detectDragGestures` + `boundsInWindow()` 自己算「松手时指针在哪一格」：
 * 每个日期格登记自己在窗口里的矩形，活动卡片拖动时把指针换算成窗口坐标，
 * 松手时命中哪个矩形就排到哪天。没有引入任何新依赖。
 *
 * @param planByDay 日期 → 该天的计划条目（由上层调 `PlanService.plans()` 得到）
 * @param actualByDay 日期 → 实际分钟（`PlanService.actualMinutes()`）
 */
@Composable
fun PlanScreen(
    month: YearMonth,
    planByDay: Map<String, List<PlanEntry>>,
    actualByDay: Map<String, Int>,
    schedules: List<PlanSchedule>,
    modifier: Modifier = Modifier,
    hasPlanFiles: Boolean = schedules.isNotEmpty(),
    onPrevMonth: () -> Unit = {},
    onNextMonth: () -> Unit = {},
    onDropScheduleActivity: (date: String, activity: ScheduleAct) -> Unit = { _, _ -> },
    onDeletePlan: (PlanEntry) -> Unit = {}
) {
    val colors = AppTheme.colors
    val cellBounds = remember { mutableStateMapOf<String, Rect>() }
    var dragging by remember { mutableStateOf<ScheduleAct?>(null) }
    var dragPos by remember { mutableStateOf<Offset?>(null) }
    // 默认选中「今天」（如果今天在显示的月份里），这样下面直接给出当天的计划明细
    var selectedDay by remember(month) {
        val today = LocalDate.now()
        mutableStateOf(
            if (YearMonth.from(today) == month) today.toString() else null
        )
    }

    val monthPlanMinutes = planByDay.values.sumOf { list -> list.sumOf { it.minutes } }
    val monthActualMinutes = actualByDay.values.sum()
    val plannedDays = planByDay.count { it.value.isNotEmpty() }

    Column(modifier.fillMaxWidth()) {
        // ── 月份导航 ──
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "${month.year} 年 ${month.monthValue} 月",
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary
            )
            Spacer(Modifier.width(Sp.m))
            NavChip("◀", onPrevMonth)
            Spacer(Modifier.width(4.dp))
            NavChip("▶", onNextMonth)
            Spacer(Modifier.weight(1f))
            SmallPill("计划 ${monthPlanMinutes} 分 · ${plannedDays} 天", colors.primary)
            Spacer(Modifier.width(Sp.s))
            SmallPill("实际 ${monthActualMinutes} 分", colors.success)
        }
        Spacer(Modifier.height(4.dp))
        Text(
            "格子里的绿字 = stats/time.tim 的实际学习分钟；蓝条 = 计划分钟。" +
                "右侧日程可拖到某天（会写进 plans\\<日期>.txt）。",
            fontSize = 10.sp,
            color = colors.textSecondary
        )

        Spacer(Modifier.height(Sp.s))
        Row(Modifier.fillMaxWidth()) {
            // ── 日历 ──
            Column(Modifier.weight(1f)) {
                Row(Modifier.fillMaxWidth()) {
                    for (d in WEEK_HEADERS) {
                        Text(
                            d,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.textSecondary,
                            modifier = Modifier.weight(1f).padding(vertical = 3.dp)
                        )
                    }
                }
                CalendarGrid(
                    month = month,
                    planByDay = planByDay,
                    actualByDay = actualByDay,
                    selectedDay = selectedDay,
                    cellBounds = cellBounds,
                    onSelectDay = { selectedDay = it }
                )
            }
            Spacer(Modifier.width(Sp.m))
            // ── 日程面板（拖动源） ──
            Column(Modifier.width(236.dp)) {
                Text(
                    "日程（可拖到日历）",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textSecondary
                )
                Spacer(Modifier.height(4.dp))
                if (schedules.isEmpty()) {
                    EmptyHint(
                        if (hasPlanFiles) "plans 目录里的日程都解析不出活动"
                        else "还没有计划文件。\n原版日程 = plans\\<名字>.txt：\n[Length] Hours=16\n" +
                            "[Schedule]\nActivity1=0 00:00 阅读\n" +
                            "拖拽用的日程就是从这里读的；没有文件时日历只显示实际学习时间。"
                    )
                } else {
                    Column(
                        Modifier
                            .heightIn(max = 330.dp)
                            .verticalScroll(rememberScrollState())
                    ) {
                        schedules.forEach { sched ->
                            ScheduleGroup(
                                sched = sched,
                                dragging = dragging,
                                onDragStart = { act, pos ->
                                    dragging = act
                                    dragPos = pos
                                },
                                onDrag = { pos ->
                                    dragPos = pos
                                    // 拖动过程中高亮命中的格子（选中态复用 selectedDay）
                                    selectedDay = hitTest(cellBounds, pos) ?: selectedDay
                                },
                                onDragEnd = {
                                    val act = dragging
                                    val pos = dragPos
                                    dragging = null
                                    dragPos = null
                                    val date = hitTest(cellBounds, pos)
                                    if (act != null && date != null) {
                                        selectedDay = date
                                        onDropScheduleActivity(date, act)
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }

        // ── 拖拽状态提示 ──
        if (dragging != null) {
            Spacer(Modifier.height(4.dp))
            Text(
                "正在拖动「${dragging!!.text}」——松手放到日历的某一天",
                fontSize = 10.5.sp,
                color = colors.warning
            )
        }

        // ── 选中日期的计划明细 ──
        selectedDay?.let { day ->
            Spacer(Modifier.height(Sp.s))
            val entries = planByDay[day].orEmpty()
            Column(
                Modifier
                    .fillMaxWidth()
                    .background(colors.surfaceAlt, RoundedCornerShape(Rad.m))
                    .padding(Sp.m)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "$day 的计划（${entries.size} 条 / ${entries.sumOf { it.minutes }} 分）",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.weight(1f))
                    val actual = actualByDay[day] ?: 0
                    Text(
                        "实际 $actual 分",
                        fontSize = 11.sp,
                        color = if (actual > 0) colors.success else colors.textDisabled
                    )
                }
                Spacer(Modifier.height(4.dp))
                if (entries.isEmpty()) {
                    Text(
                        "这天还没有计划条目。把右侧日程拖到日历上，就会新建 plans\\$day.txt。",
                        fontSize = 10.5.sp,
                        color = colors.textDisabled
                    )
                } else {
                    entries.forEach { e ->
                        Row(
                            Modifier.fillMaxWidth().padding(vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                "· ${e.activity}",
                                fontSize = 11.5.sp,
                                color = colors.textPrimary,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                "${e.minutes} 分",
                                fontSize = 10.5.sp,
                                fontFamily = FontFamily.Monospace,
                                color = colors.textSecondary
                            )
                            Spacer(Modifier.width(Sp.s))
                            Text(
                                "删除",
                                fontSize = 10.5.sp,
                                color = colors.danger,
                                modifier = Modifier.clickable { onDeletePlan(e) }
                            )
                        }
                    }
                }
            }
        }

        // ── 没选中日期时：列出本月全部计划条目 ──
        if (selectedDay == null) {
            Spacer(Modifier.height(Sp.s))
            MonthPlanPanel(
                planByDay = planByDay,
                actualByDay = actualByDay,
                onDeletePlan = onDeletePlan
            )
        }
    }
}

/** 本月计划总表（没选中具体某天时显示，避免左栏下面一片空白）。 */
@Composable
private fun MonthPlanPanel(
    planByDay: Map<String, List<PlanEntry>>,
    actualByDay: Map<String, Int>,
    onDeletePlan: (PlanEntry) -> Unit
) {
    val colors = AppTheme.colors
    val days = planByDay.filter { it.value.isNotEmpty() }.toSortedMap()
    Column(
        Modifier
            .fillMaxWidth()
            .background(colors.surface, RoundedCornerShape(Rad.m))
            .border(1.dp, colors.border, RoundedCornerShape(Rad.m))
            .padding(Sp.m)
            .heightIn(max = 300.dp)
            .verticalScroll(rememberScrollState())
    ) {
        Text(
            "本月计划（${days.size} 天 / ${planByDay.values.sumOf { l -> l.sumOf { it.minutes } }} 分）",
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary
        )
        Spacer(Modifier.height(4.dp))
        if (days.isEmpty()) {
            Text(
                "本月还没有任何日期名日程（plans\\yyyy-mm-dd.txt）。\n" +
                    "把右侧日程拖到日历的某一天，就会新建并写入当天的时间表。",
                fontSize = 10.5.sp,
                color = colors.textDisabled,
                lineHeight = 15.sp
            )
        }
        for ((date, entries) in days) {
            for (e in entries) {
                Row(Modifier.fillMaxWidth().padding(vertical = 1.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        date,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = colors.primary,
                        modifier = Modifier.width(76.dp)
                    )
                    Text(
                        e.activity,
                        fontSize = 11.sp,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        "${e.minutes} 分",
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace,
                        color = colors.textSecondary
                    )
                    Spacer(Modifier.width(Sp.s))
                    Text(
                        "删除",
                        fontSize = 10.sp,
                        color = colors.danger,
                        modifier = Modifier.clickable { onDeletePlan(e) }
                    )
                }
            }
            val actual = actualByDay[date] ?: 0
            if (actual > 0) {
                Text(
                    "   实际 $actual 分",
                    fontSize = 9.5.sp,
                    fontFamily = FontFamily.Monospace,
                    color = colors.success
                )
            }
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  日历
// ══════════════════════════════════════════════════════════════════════════

private val WEEK_HEADERS = listOf("一", "二", "三", "四", "五", "六", "日")

private val CELL_HEIGHT = 62.dp

@Composable
private fun CalendarGrid(
    month: YearMonth,
    planByDay: Map<String, List<PlanEntry>>,
    actualByDay: Map<String, Int>,
    selectedDay: String?,
    cellBounds: MutableMap<String, Rect>,
    onSelectDay: (String) -> Unit
) {
    val colors = AppTheme.colors
    val daysInMonth = month.lengthOfMonth()
    // 周一为一周第一天：DayOfWeek.MONDAY.value = 1 → 0
    val leading = (month.atDay(1).dayOfWeek.value + 6) % 7
    val rows = (leading + daysInMonth + 6) / 7
    val today = remember { LocalDate.now().toString() }

    Column(Modifier.fillMaxWidth()) {
        for (r in 0 until rows) {
            Row(Modifier.fillMaxWidth()) {
                for (c in 0 until 7) {
                    val dayNo = r * 7 + c - leading + 1
                    if (dayNo in 1..daysInMonth) {
                        val date = month.atDay(dayNo).toString()
                        Box(
                            Modifier
                                .weight(1f)
                                .height(CELL_HEIGHT)
                                .padding(2.dp)
                                .onGloballyPositioned { coords ->
                                    cellBounds[date] = coords.boundsInWindow()
                                }
                        ) {
                            DayCell(
                                day = dayNo,
                                date = date,
                                plans = planByDay[date].orEmpty(),
                                actualMinutes = actualByDay[date] ?: 0,
                                isToday = date == today,
                                selected = date == selectedDay,
                                onClick = { onSelectDay(date) }
                            )
                        }
                    } else {
                        Spacer(Modifier.weight(1f).height(CELL_HEIGHT))
                    }
                }
            }
        }
    }
}

@Composable
private fun DayCell(
    day: Int,
    date: String,
    plans: List<PlanEntry>,
    actualMinutes: Int,
    isToday: Boolean,
    selected: Boolean,
    onClick: () -> Unit
) {
    val colors = AppTheme.colors
    val planned = plans.sumOf { it.minutes }
    Box(
        Modifier
            .fillMaxSize()
            .background(
                when {
                    selected -> colors.selected
                    isToday -> colors.primaryBg
                    else -> colors.surface
                },
                RoundedCornerShape(Rad.s)
            )
            .border(
                1.dp,
                if (selected) colors.primary else if (isToday) colors.primary.copy(alpha = 0.55f) else colors.border,
                RoundedCornerShape(Rad.s)
            )
            .clickable { onClick() }
            .padding(horizontal = 4.dp, vertical = 2.dp)
    ) {
        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "$day",
                    fontSize = 11.sp,
                    fontWeight = if (isToday || selected) FontWeight.Bold else FontWeight.Medium,
                    color = if (isToday || selected) colors.primary else colors.textPrimary
                )
                Spacer(Modifier.weight(1f))
                if (actualMinutes > 0) {
                    Text(
                        "$actualMinutes′",
                        fontSize = 9.5.sp,
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold,
                        color = colors.success
                    )
                }
            }
            if (plans.isNotEmpty()) {
                Spacer(Modifier.height(1.dp))
                // 计划分钟条：宽度按本月最大计划分钟归一化（上限 240 分）
                val ratio = (planned / 240f).coerceIn(0.06f, 1f)
                Box(
                    Modifier
                        .fillMaxWidth(ratio)
                        .height(3.dp)
                        .background(colors.primary.copy(alpha = 0.75f), RoundedCornerShape(Rad.s))
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    plans.first().activity,
                    fontSize = 9.sp,
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (plans.size > 1) {
                    Text(
                        "+${plans.size - 1} 条",
                        fontSize = 8.5.sp,
                        color = colors.textDisabled
                    )
                }
            }
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  日程面板（拖动源）
// ══════════════════════════════════════════════════════════════════════════

/** 拖动中的一条日程活动 */
data class ScheduleAct(
    val schedule: String,
    val index: Int,
    val text: String,
    val minutes: Int
)

@Composable
private fun ScheduleGroup(
    sched: PlanSchedule,
    dragging: ScheduleAct?,
    onDragStart: (ScheduleAct, Offset) -> Unit,
    onDrag: (Offset?) -> Unit,
    onDragEnd: () -> Unit
) {
    val colors = AppTheme.colors
    Text(
        sched.name,
        fontSize = 10.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = colors.textSecondary,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis
    )
    sched.activities.forEachIndexed { i, act ->
        val model = ScheduleAct(
            schedule = sched.name,
            index = i,
            text = act.text,
            minutes = sched.durationMinutesOf(i)
        )
        ScheduleChip(
            act = model,
            dragging = dragging,
            onDragStart = onDragStart,
            onDrag = onDrag,
            onDragEnd = onDragEnd
        )
    }
    Spacer(Modifier.height(6.dp))
}

@Composable
private fun ScheduleChip(
    act: ScheduleAct,
    dragging: ScheduleAct?,
    onDragStart: (ScheduleAct, Offset) -> Unit,
    onDrag: (Offset?) -> Unit,
    onDragEnd: () -> Unit
) {
    val colors = AppTheme.colors
    var coords by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val isDragging = dragging == act

    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 1.dp)
            .background(
                if (isDragging) colors.primaryBg else colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .border(
                1.dp,
                if (isDragging) colors.primary else colors.border,
                RoundedCornerShape(Rad.s)
            )
            .onGloballyPositioned { coords = it }
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .pointerInput(act) {
                detectDragGestures(
                    onDragStart = { pos ->
                        onDragStart(act, coords?.localToWindow(pos) ?: Offset.Zero)
                    },
                    onDrag = { change, _ ->
                        change.consume()
                        onDrag(coords?.localToWindow(change.position))
                    },
                    onDragEnd = { onDragEnd() },
                    onDragCancel = {
                        onDrag(null)
                        onDragEnd()
                    }
                )
            }
            .padding(horizontal = 5.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            act.text,
            fontSize = 10.5.sp,
            color = colors.textPrimary,
            modifier = Modifier.weight(1f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(Modifier.width(4.dp))
        Text(
            "${act.minutes}′",
            fontSize = 9.5.sp,
            fontFamily = FontFamily.Monospace,
            color = colors.textSecondary
        )
    }
}

/** 命中测试：窗口坐标落在哪个日期格里 */
private fun hitTest(cellBounds: Map<String, Rect>, p: Offset?): String? {
    if (p == null) return null
    return cellBounds.entries.firstOrNull { it.value.contains(p) }?.key
}

@Composable
private fun NavChip(label: String, onClick: () -> Unit) {
    Box(
        Modifier
            .width(24.dp)
            .height(22.dp)
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(Rad.s))
            .border(1.dp, AppTheme.colors.border, RoundedCornerShape(Rad.s))
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Text(label, fontSize = 10.sp, color = AppTheme.colors.textSecondary)
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  仪表板 —— 把「计划日历 + 任务 + 实际时间图」串起来
// ══════════════════════════════════════════════════════════════════════════

/**
 * 计划/任务面板的集成视图（独立演示窗口和主界面接线都用它）。
 *
 * 所有数据从 [com.supermemo.engine.PlanService] **真实读取**：
 *   · `plans()` / `schedules()` → 日历与日程面板
 *   · `actualMinutes()` / `actualSeconds()` → 绿字与柱状图
 *   · `tasks()` / `addTask()` / `completeTask()` → 任务列表
 *
 * 写操作后 `localRefresh++` 重新读盘（不走内存缓存），所以界面永远显示磁盘上的真值。
 */
@Composable
fun PlanDashboard(
    service: com.supermemo.engine.PlanService?,
    modifier: Modifier = Modifier,
    refreshKey: Int = 0,
    initialMonth: YearMonth = YearMonth.now(),
    onStatus: (String) -> Unit = {}
) {
    var month by remember { mutableStateOf(initialMonth) }
    var localRefresh by remember { mutableStateOf(0) }
    var status by remember { mutableStateOf("") }
    var selectedSlot by remember { mutableStateOf<Int?>(null) }

    val monthStart = month.atDay(1).toString()
    val monthEnd = month.atEndOfMonth().toString()

    val planByDay: Map<String, List<PlanEntry>> = remember(service, month, refreshKey, localRefresh) {
        if (service == null) {
            emptyMap()
        } else {
            val out = LinkedHashMap<String, MutableList<PlanEntry>>()
            for (e in service.plans(monthStart, monthEnd)) {
                out.getOrPut(e.date) { mutableListOf() }.add(e)
            }
            out
        }
    }
    val actualByDay: Map<String, Int> = remember(service, month, refreshKey, localRefresh) {
        service?.actualMinutes(monthStart, monthEnd) ?: emptyMap()
    }
    val actualSeconds: Map<String, Long> = remember(service, month, refreshKey, localRefresh) {
        service?.actualSeconds(monthStart, monthEnd) ?: emptyMap()
    }
    val schedules = remember(service, refreshKey, localRefresh) {
        service?.schedules() ?: emptyList()
    }
    val tasks = remember(service, refreshKey, localRefresh) {
        service?.tasks() ?: emptyList()
    }
    val hasPlanFiles = remember(service, refreshKey, localRefresh) {
        service?.planFiles()?.isNotEmpty() == true
    }
    val plannedByDay: Map<String, Int> = planByDay.mapValues { (_, v) -> v.sumOf { it.minutes } }

    fun refresh(msg: String) {
        localRefresh++
        status = msg
        onStatus(msg)
    }

    val colors = AppTheme.colors
    Column(modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "计划与任务",
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary
            )
            Spacer(Modifier.width(Sp.s))
            Text(
                "plans\\*.txt · tasks\\*.dat · stats\\time.tim",
                fontSize = 10.5.sp,
                fontFamily = FontFamily.Monospace,
                color = colors.textDisabled
            )
            Spacer(Modifier.weight(1f))
            if (service == null) {
                SmallPill("没有集合", colors.warning)
            } else {
                SmallPill("任务 ${tasks.size}", colors.task)
            }
        }
        if (status.isNotBlank()) {
            Text(status, fontSize = 10.5.sp, color = colors.textSecondary)
        }
        Spacer(Modifier.height(Sp.s))

        if (service == null) {
            EmptyHint("没有打开集合：计划 / 任务 / 学习时间都读不出来。先在主窗口打开一个集合。")
            return@Column
        }

        Row(Modifier.fillMaxSize()) {
            PlanScreen(
                month = month,
                planByDay = planByDay,
                actualByDay = actualByDay,
                schedules = schedules,
                hasPlanFiles = hasPlanFiles,
                modifier = Modifier.weight(1f),
                onPrevMonth = { month = month.minusMonths(1) },
                onNextMonth = { month = month.plusMonths(1) },
                onDropScheduleActivity = { date, act ->
                    val id = service.addPlan(
                        PlanEntry(
                            id = 0,
                            date = date,
                            slot = 0,
                            activity = act.text,
                            minutes = act.minutes.coerceAtLeast(1),
                            done = false
                        )
                    )
                    if (id > 0) {
                        refresh("已把「${act.text}」（${act.minutes} 分）排到 $date")
                    } else {
                        refresh("排计划失败：${service.messages.lastOrNull() ?: "未知原因"}")
                    }
                },
                onDeletePlan = { e ->
                    if (service.deletePlan(e.id)) {
                        refresh("已从 ${e.date} 删除「${e.activity}」")
                    } else {
                        refresh("删除失败：${service.messages.lastOrNull() ?: "未知原因"}")
                    }
                }
            )

            Spacer(Modifier.width(Sp.l))
            Column(Modifier.width(470.dp)) {
                TaskList(
                    tasks = tasks,
                    selectedSlot = selectedSlot,
                    maxHeight = 250.dp,
                    onSelect = { selectedSlot = it.slot },
                    onComplete = { t ->
                        if (service.completeTask(t.slot)) refresh("任务 #${t.slot} 标记完成") else refresh("完成任务失败")
                    },
                    onReopen = { t ->
                        if (service.reopenTask(t.slot)) refresh("任务 #${t.slot} 取消完成") else refresh("取消完成失败")
                    },
                    onAdd = { title, due, prio ->
                        val slot = service.addTask(title, due, prio)
                        if (slot > 0) {
                            refresh("新任务 #$slot「$title」已写入（type=2 元素 + 57 字节记录）")
                        } else {
                            refresh("新建任务失败：${service.messages.lastOrNull() ?: "未知原因"}")
                        }
                    }
                )
                Spacer(Modifier.height(Sp.m))
                Box(
                    Modifier
                        .fillMaxWidth()
                        .background(colors.surface, RoundedCornerShape(Rad.m))
                        .border(1.dp, colors.border, RoundedCornerShape(Rad.m))
                        .padding(Sp.m)
                ) {
                    TimeChart(
                        minutes = actualByDay,
                        seconds = actualSeconds,
                        planned = plannedByDay,
                        height = 150.dp
                    )
                }
            }
        }
    }
}

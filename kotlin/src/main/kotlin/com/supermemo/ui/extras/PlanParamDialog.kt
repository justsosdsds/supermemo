package com.supermemo.ui.extras

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.RadioButton
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.engine.PlanSchedule
import com.supermemo.engine.PlanService
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  计划参数（uPlanParamDlg 10h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 三项可编辑参数（Length / Margin / Choice method）存本应用设置
 * （[PlanParamsStore]，`extras.properties`）；活动清单从 `plans\<name>.txt`
 * 的 `[Schedule]` 段读出来**只展示**（原版这块网格也不写回）。
 *
 * ⚠ 偏差（报告单列）：原版参数在 `<SuperMemo>\bin\supermemo.ini` 的 `[Plan]`
 * 段；本工程不接管原版安装目录，改存本应用设置。
 */
@Composable
fun PlanParamDialog(
    planner: PlanService?,
    prefs: ExtrasPrefs = remember { ExtrasPrefs() },
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    val store = remember { PlanParamsStore(prefs) }
    var params by remember { mutableStateOf(store.load()) }
    var lengthText by remember { mutableStateOf(params.lengthMin.toString()) }
    var marginText by remember { mutableStateOf(params.marginPercent.toString()) }
    var schedule by remember(planner) {
        mutableStateOf(runCatching { planner?.schedules()?.firstOrNull() }.getOrNull())
    }
    var message by remember { mutableStateOf<String?>(null) }

    fun collect() {
        params = PlanParams(
            lengthMin = lengthText.trim().toIntOrNull() ?: 60,
            marginPercent = marginText.trim().toIntOrNull() ?: 5,
            method = params.method
        ).normalized()
    }

    fun save(): Boolean {
        collect()
        val ok = store.save(params)
        message = if (ok) "已保存：Length=${params.lengthMin} min，Margin=${params.marginPercent}%，" +
            "Method=${params.method.label}" else "保存失败"
        return ok
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text(
                PlanParamsStore.header(schedule?.name ?: "Default schedule"),
                fontWeight = FontWeight.SemiBold, fontSize = 15.sp
            )
        },
        text = {
            Column(Modifier.width(720.dp).heightIn(max = 560.dp).verticalScroll(rememberScrollState())) {
                Text(
                    "活动参数（原版在 supermemo.ini [Plan]；本工程存本应用设置），" +
                        "下面网格列出当前日程的活动（只读，原版也不写回）。",
                    fontSize = 11.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.Bottom) {
                    Column {
                        Text("Length (min)", fontSize = 10.5.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = lengthText,
                            onValueChange = { txt -> if (txt.length <= 5) lengthText = txt.filter { it.isDigit() } },
                            singleLine = true,
                            modifier = Modifier.width(130.dp)
                        )
                    }
                    Column {
                        Text("Margin (%)", fontSize = 10.5.sp, color = colors.textSecondary)
                        OutlinedTextField(
                            value = marginText,
                            onValueChange = { txt -> if (txt.length <= 3) marginText = txt.filter { it.isDigit() } },
                            singleLine = true,
                            modifier = Modifier.width(100.dp)
                        )
                    }
                    Spacer(Modifier.width(Sp.s))
                    Column {
                        Text("Choice method", fontSize = 10.5.sp, color = colors.textSecondary)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            for (m in PlanChoiceMethod.ORDER) {
                                RadioButton(
                                    selected = params.method == m,
                                    onClick = { params = params.copy(method = m) }
                                )
                                Text(m.label, fontSize = 12.sp)
                                Spacer(Modifier.width(Sp.xs))
                            }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "含余量的活动长度 = ceil(Length × (1 + Margin%)) = ${params.effectiveLengthMin()} 分钟",
                    fontSize = 10.sp, color = colors.textDisabled
                )
                Spacer(Modifier.height(Sp.m))
                HLine()
                Spacer(Modifier.height(Sp.s))
                val sched: PlanSchedule? = schedule
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    Text("当前日程：", fontSize = 10.5.sp, color = colors.textSecondary)
                    if (planner == null) {
                        Text("没有打开的集合", fontSize = 11.sp, color = colors.warning)
                    } else {
                        val all = remember(planner) { runCatching { planner.schedules() }.getOrDefault(emptyList()) }
                        if (all.isEmpty()) {
                            Text("plans\\ 目录下没有 .txt 日程", fontSize = 11.sp, color = colors.warning)
                        } else {
                            for (s in all.take(5)) {
                                SecondaryButton(
                                    s.name + if (sched?.name == s.name) " ✓" else "",
                                    tint = if (sched?.name == s.name) colors.primary else colors.textSecondary
                                ) { schedule = s }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.s))
                if (sched != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                        StatChip("活动数", sched.activities.size.toString(), colors.primary)
                        StatChip("Hours", sched.hours.toString(), colors.textSecondary)
                        StatChip("总时长", "${sched.totalMinutes()} 分钟", colors.textSecondary)
                    }
                    Spacer(Modifier.height(Sp.s))
                    // 网格（No / Activity / Start），与 uPlanParamDlg 的 StringGrid1 一致
                    Row(Modifier.fillMaxWidth().background(colors.surfaceAlt, RoundedCornerShape(4.dp))
                        .padding(horizontal = Sp.s, vertical = 4.dp)) {
                        Text("No", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(40.dp))
                        Text("Activity", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(480.dp))
                        Text("Start", fontSize = 10.sp, color = colors.textSecondary, modifier = Modifier.width(90.dp))
                    }
                    Column(Modifier.height(180.dp).verticalScroll(rememberScrollState())) {
                        sched.activities.forEachIndexed { i, a ->
                            Row(
                                Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("${i + 1}", fontSize = 11.sp, modifier = Modifier.width(40.dp))
                                Text(a.text, fontSize = 11.sp, modifier = Modifier.width(480.dp))
                                Text(a.startHhMm(), fontSize = 11.sp, color = colors.textSecondary,
                                    modifier = Modifier.width(90.dp))
                            }
                        }
                    }
                } else {
                    Text("没有可展示的日程活动", fontSize = 11.sp, color = colors.textDisabled)
                }
                Spacer(Modifier.height(Sp.m))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    PrimaryButton("OK") {
                        if (save()) onDismiss()
                    }
                    SecondaryButton("Save") { save() }
                    GhostButton("Cancel") { onDismiss() }
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    Text(message!!, fontSize = 11.sp, color = colors.success)
                }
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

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
import androidx.compose.material.Text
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
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  任务列表属性编辑器（uTasklistEditor 20h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 数据格式与读写见 [TasklistStore]：`registry\tasklist.dat` 的 29 字节记录，
 * 只改 +8(Value) / +16(Time)，Priority 是只读推导值，Category 未解出
 * （原版也只显示 "(category not decoded)"，不伪造）。
 */
@Composable
fun TasklistEditorDialog(
    collectionRoot: File?,
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    val store = remember(collectionRoot) { collectionRoot?.let { TasklistStore(it) } }
    var state by remember(collectionRoot) { mutableStateOf(store?.read()) }
    var selected by remember { mutableStateOf(0) }
    var valueText by remember { mutableStateOf("") }
    var timeText by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }

    fun select(index: Int) {
        val st = state ?: return
        selected = index
        val r = st.records.getOrNull(index)
        valueText = r?.let { store?.fmt(it.value) } ?: ""
        timeText = r?.let { store?.fmt(it.time) } ?: ""
    }

    // 初次读入第一条
    androidx.compose.runtime.LaunchedEffect(state?.dataFile?.path) {
        if (state?.records?.isNotEmpty() == true && valueText.isEmpty()) select(0)
    }

    val st = state
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Text(
                "Tasklist: ${st?.name ?: "(no collection)"}",
                fontWeight = FontWeight.SemiBold, fontSize = 15.sp
            )
        },
        text = {
            Column(Modifier.width(680.dp).heightIn(max = 560.dp).verticalScroll(rememberScrollState())) {
                Text(
                    "数据源：<collection>\\registry\\tasklist.dat（29 字节/条）；" +
                        "只改 Value(+8) 与 Time(+16)，其余字节原样保留。",
                    fontSize = 11.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                if (st == null || !st.exists) {
                    Text(st?.message ?: "没有打开的集合", fontSize = 12.sp, color = colors.warning)
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                        StatChip("记录数", st.records.size.toString(), colors.primary)
                        StatChip("数据文件", st.dataFile.name, colors.textSecondary)
                        StatChip("文本池", if (st.rtxFile.isFile) st.rtxFile.name else "(缺失)",
                            colors.textSecondary)
                    }
                    Spacer(Modifier.height(Sp.s))
                    if (st.records.size > 1) {
                        Text("选择记录：", fontSize = 10.5.sp, color = colors.textSecondary)
                        Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                            for (i in st.records.indices) {
                                GhostButton("#$i") { select(i) }
                            }
                        }
                        Spacer(Modifier.height(Sp.xs))
                    }
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                        Column {
                            Text("Default Value", fontSize = 10.5.sp, color = colors.textSecondary)
                            OutlinedTextField(
                                value = valueText,
                                onValueChange = { valueText = it },
                                singleLine = true,
                                modifier = Modifier.width(160.dp)
                            )
                        }
                        Column {
                            Text("Default Time", fontSize = 10.5.sp, color = colors.textSecondary)
                            OutlinedTextField(
                                value = timeText,
                                onValueChange = { timeText = it },
                                singleLine = true,
                                modifier = Modifier.width(160.dp)
                            )
                        }
                        Column {
                            Text("Default Priority", fontSize = 10.5.sp, color = colors.textSecondary)
                            val v = valueText.trim().toDoubleOrNull() ?: 0.0
                            val t = timeText.trim().toDoubleOrNull() ?: 0.0
                            OutlinedTextField(
                                value = store?.priorityText(v, t) ?: "max",
                                onValueChange = {},
                                readOnly = true,
                                singleLine = true,
                                modifier = Modifier.width(140.dp)
                            )
                        }
                    }
                    Spacer(Modifier.height(Sp.xs))
                    Text(
                        "Priority 是推导值：Value ≤ 0 → max；Time > 0 → Value/Time（原版只读）。",
                        fontSize = 10.sp, color = colors.textDisabled
                    )
                    Spacer(Modifier.height(Sp.m))
                    HLine()
                    Spacer(Modifier.height(Sp.s))
                    Text("Category（概念关联）", fontSize = 10.5.sp, color = colors.textSecondary)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        OutlinedTextField(
                            value = "(category not decoded)",
                            onValueChange = {},
                            readOnly = true,
                            modifier = Modifier.width(420.dp)
                        )
                        Spacer(Modifier.width(Sp.s))
                        GhostButton("Concept") {
                            message = "Category/概念关联字段没有解出来（uTasklistEditor.pas 同样不写）。"
                        }
                    }
                    Spacer(Modifier.height(Sp.s))
                    Row(horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                        PrimaryButton("Save Value/Time") {
                            val v = valueText.trim().toDoubleOrNull()
                            val t = timeText.trim().toDoubleOrNull()
                            if (v == null || t == null) {
                                message = "Value/Time 必须是数字"
                            } else {
                                val outcome = store!!.save(selected, v, t)
                                message = outcome.message
                                state = store.read()
                            }
                        }
                        GhostButton("Quit") { onDismiss() }
                    }
                    Spacer(Modifier.height(Sp.s))
                    Text(
                        "文件：" + st.dataFile.path,
                        fontSize = 9.5.sp, color = colors.textDisabled, fontFamily = FontFamily.Monospace
                    )
                }
                if (message != null) {
                    Spacer(Modifier.height(Sp.s))
                    androidx.compose.foundation.layout.Box(
                        Modifier.fillMaxWidth().background(colors.surfaceAlt, RoundedCornerShape(6.dp))
                            .padding(Sp.s)
                    ) { Text(message!!, fontSize = 11.5.sp, color = colors.textPrimary) }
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

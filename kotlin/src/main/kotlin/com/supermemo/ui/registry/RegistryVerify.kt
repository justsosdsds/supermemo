package com.supermemo.ui.registry

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Icon
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Warning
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.RegistryAdmin
import com.supermemo.core.RegistryFamily
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  注册表一致性检查结果
 * ═══════════════════════════════════════════════════════════════
 *
 * 直接展示 [RegistryAdmin.verify] 返回的问题清单（每条都带文件名 +
 * `.mem` / `.ptr` 行号 + 成员号）。没有问题时显示绿色「无问题」状态。
 *
 * 检查范围（8 个族全查）：
 *   · `.mem / .lst / .ptr` 长度是否按记录对齐；
 *   · 每个成员的 rtxOffset / rtxLength 是否越界；
 *   · rtx 记录尾部 `<NUL><i32 memberId><0x01>` 是否正确；
 *   · `.ptr` 成员号是否有效、有无重复、是否指向活成员、排序键是否非降；
 *   · `.lst` 链是否越界 / 成环 / 长度等于 useCount。
 */
@Composable
fun RegistryVerify(
    admin: RegistryAdmin,
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var runId by remember { mutableStateOf(0) }
    var copied by remember { mutableStateOf<String?>(null) }

    val problems = remember(admin, runId) {
        runCatching { admin.verify() }.getOrElse { listOf("verify() 抛异常：" + (it.message ?: it.javaClass.simpleName)) }
    }
    val stats = remember(admin, runId) {
        RegistryFamily.values().map { f ->
            val list = runCatching { admin.members(f) }.getOrDefault(emptyList())
            Triple(f, list.size, list.count { it.isLive })
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(940.dp).heightIn(max = 720.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 16.dp
        ) {
            Column(Modifier.fillMaxWidth().padding(Sp.l)) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        "注册表一致性检查",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    if (problems.isEmpty()) SmallPill("无问题", colors.success)
                    else SmallPill("${problems.size} 个问题", colors.danger)
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "8 个族逐条检查：文件长度 / rtx 偏移 / rtx 尾部 / .ptr 排序与有效性 / .lst 链成环。",
                    fontSize = 10.5.sp,
                    color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))

                // 每族成员数 / 活成员数
                Column {
                    stats.chunked(4).forEach { row ->
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(Sp.xs),
                            modifier = Modifier.padding(vertical = 2.dp)
                        ) {
                            row.forEach { (family, total, live) ->
                                Box(
                                    Modifier
                                        .background(colors.surfaceAlt, RoundedCornerShape(Rad.s))
                                        .padding(horizontal = Sp.s, vertical = 3.dp)
                                ) {
                                    Text(
                                        "${family.fileName}  $live/$total",
                                        fontSize = 10.5.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = if (total == live) colors.textSecondary else colors.warning
                                    )
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))

                if (problems.isEmpty()) {
                    Column(
                        Modifier.fillMaxWidth().weight(1f),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            Icons.Default.CheckCircle,
                            null,
                            tint = colors.success,
                            modifier = Modifier.height(46.dp).width(46.dp)
                        )
                        Spacer(Modifier.height(Sp.s))
                        Text("全部 8 个族一致，没有发现问题", fontSize = 14.sp, color = colors.success)
                        Spacer(Modifier.height(Sp.xs))
                        Text(
                            "（孤儿 .lst 节点不报错：原版改文本时会留下不可达的旧节点，EXTEST Text.lst 48 个节点里只有 24 个可达。）",
                            fontSize = 10.5.sp,
                            color = colors.textDisabled,
                            lineHeight = 15.sp
                        )
                    }
                } else {
                    LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
                        itemsIndexed(problems) { index, problem ->
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        runCatching {
                                            java.awt.Toolkit.getDefaultToolkit().systemClipboard.setContents(
                                                java.awt.datatransfer.StringSelection(problem), null
                                            )
                                        }
                                        copied = problem
                                    }
                                    .padding(vertical = 5.dp, horizontal = 4.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Icon(
                                    Icons.Default.Warning,
                                    null,
                                    tint = colors.danger,
                                    modifier = Modifier.width(16.dp).height(16.dp).padding(top = 2.dp)
                                )
                                Spacer(Modifier.width(Sp.s))
                                Text(
                                    "#${index + 1}",
                                    fontSize = 10.5.sp,
                                    fontFamily = FontFamily.Monospace,
                                    color = colors.textDisabled,
                                    modifier = Modifier.width(40.dp)
                                )
                                Text(
                                    problem,
                                    fontSize = 11.5.sp,
                                    color = colors.textPrimary,
                                    lineHeight = 16.sp,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }

                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        copied?.let { "已复制问题到剪贴板：${it.take(70)}" } ?: "点击任意问题行可复制到剪贴板",
                        fontSize = 10.5.sp,
                        color = colors.textDisabled,
                        modifier = Modifier.weight(1f)
                    )
                    PrimaryButton(text = "重新检查") { runId++ }
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(text = "关闭") { onDismiss() }
                }
            }
        }
    }
}

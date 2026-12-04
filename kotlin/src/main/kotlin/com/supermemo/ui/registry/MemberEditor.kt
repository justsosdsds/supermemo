@file:OptIn(ExperimentalFoundationApi::class)

package com.supermemo.ui.registry

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.RegistryAdmin
import com.supermemo.core.RegistryFamily
import com.supermemo.core.RegistryMember
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TooltipBubble

/**
 * ═══════════════════════════════════════════════════════════════
 *  注册表成员编辑器
 * ═══════════════════════════════════════════════════════════════
 *
 * 只改成员文本（`.rtx` 里的那条记录）。写盘走 [RegistryAdmin.updateMemberText]：
 *   · rtx 变长/变短后，后续成员的 `+10 rtxOffset` 会整体平移；
 *   · `.ptr` 摘掉旧条目按新文本重新排序；
 *   · 一次两阶段提交，失败一个字节不动。
 *
 * 墓碑成员（rtxOffset=0 / linkType=0）不允许「复活」：原版删除后不做原地恢复，
 * 这里也灰掉保存按钮。
 */
@Composable
fun MemberEditor(
    admin: RegistryAdmin,
    family: RegistryFamily,
    member: RegistryMember,
    onSaved: (Boolean, String) -> Unit = { _, _ -> },
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    var text by remember(member.memberId) { mutableStateOf(member.text) }
    var message by remember(member.memberId) { mutableStateOf<String?>(null) }
    var isError by remember(member.memberId) { mutableStateOf(false) }

    fun save() {
        if (!member.isLive) {
            message = "这是墓碑成员（rtxOffset=0），不能原地恢复文本"
            isError = true
            return
        }
        if (text.contains('\u0000')) {
            message = "文本里不能包含 NUL（0x00 是 rtx 记录分隔符）"
            isError = true
            return
        }
        val ok = runCatching { admin.updateMemberText(family, member.memberId, text) }.getOrDefault(false)
        if (ok) {
            message = "已写入 ${family.fileName}.rtx / .mem / .ptr"
            isError = false
            onSaved(true, message!!)
        } else {
            message = "写入失败：成员不存在、已墓碑化，或文件长度非法"
            isError = true
            onSaved(false, message!!)
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(620.dp).heightIn(max = 620.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 16.dp
        ) {
            Column(Modifier.fillMaxWidth().padding(Sp.l)) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        "编辑成员 · ${family.fileName} #${member.memberId}",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    SmallPill(if (member.isLive) "活" else "墓碑", if (member.isLive) colors.success else colors.textDisabled)
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))

                KeyValue("memberId", member.memberId.toString(), mono = true)
                KeyValue("useCount", member.useCount.toString(), mono = true)
                KeyValue("linkType", member.linkType.toString(), mono = true)
                KeyValue("rtxOffset", member.rtxOffset.toString(), mono = true)
                KeyValue("rtxLength", member.rtxLength.toString(), mono = true)
                KeyValue("fileSlot", member.fileSlot.toString(), mono = true)
                KeyValue("ownerElement", member.ownerElement.toString(), mono = true)
                Spacer(Modifier.height(Sp.s))

                Text("成员文本（按 UTF-8 写回 .rtx）", fontSize = 11.sp, color = colors.textSecondary)
                Spacer(Modifier.height(4.dp))
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    enabled = member.isLive,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 120.dp),
                    textStyle = androidx.compose.ui.text.TextStyle(
                        fontSize = 12.5.sp,
                        fontFamily = FontFamily.Monospace,
                        color = colors.textPrimary
                    ),
                    label = { Text("文本", fontSize = 11.sp) }
                )
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "⚠ 改文本会重建后续成员的 rtxOffset，并让 .ptr 按排序键重新插入。",
                    fontSize = 10.5.sp,
                    color = colors.warning
                )
                Spacer(Modifier.height(Sp.s))

                val msg = message
                if (msg != null) {
                    Text(
                        msg,
                        fontSize = 11.sp,
                        color = if (isError) colors.danger else colors.success
                    )
                    Spacer(Modifier.height(Sp.s))
                }

                Row(Modifier.fillMaxWidth(), horizontalArrangement = androidx.compose.foundation.layout.Arrangement.End) {
                    SecondaryButton(text = "关闭", onClick = onDismiss)
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(text = "保存文本", enabled = member.isLive) { save() }
                }
            }
        }
    }
}

/**
 * 成员列表里显示「谁在用它」的小提示。没有引用时显示 ownerElement 字段本身。
 */
@Composable
fun OwnerTooltip(slots: List<Int>, ownerElement: Int, content: @Composable () -> Unit) {
    val tip = when {
        slots.isNotEmpty() -> "引用元素：" + slots.joinToString(", ") { "#$it" }
        ownerElement > 0 -> "ownerElement=$ownerElement（注册表 .lst 链为空）"
        else -> "没有元素引用这个成员"
    }
    TooltipArea(
        tooltip = { TooltipBubble(tip) },
        delayMillis = 300,
        tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
    ) {
        content()
    }
}

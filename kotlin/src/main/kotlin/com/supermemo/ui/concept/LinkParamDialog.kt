package com.supermemo.ui.concept

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.RegistryFamily
import com.supermemo.engine.RegistryAdminImpl
import com.supermemo.ui.AppController
import com.supermemo.ui.StatusLevel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  链接参数（`uElParamDlg2` 5 处理器）
 * ═══════════════════════════════════════════════════════════════
 *
 * 元素↔元素链接的参数编辑：目标元素槽位、链接组标签、建立/解除链接。
 *
 * 数据/写入全部走真实引擎：
 *   · 建立 / 并组 → [com.supermemo.core.KnowledgeOrganizer.addLink]（Link.* 四件套 +
 *     两边元素 `+73`，一个事务一次两阶段提交）；
 *   · 解除 → [com.supermemo.core.KnowledgeOrganizer.removeLink]；
 *   · 标签 → `RegistryAdmin.updateMemberText(LINK, memberId, label)`，改的是
 *     `registry/Link.rtx` 的成员文本（原版链接组标题就是它）。
 *
 * ⚠ 原版单元 `uElParamDlg2` 的 Pascal 源不在 `sm19src`（只有 `uElParamDlg.pas`），
 * 本实现按任务书「链接参数 5 处理器」的语义做成参数面板；字段级像素布局未声称复刻。
 */
@Composable
fun LinkParamPanel(controller: AppController, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    val store = rememberKnowledgeStore(controller)
    val path = controller.collectionPath
    val admin = remember(path) { path?.let { runCatching { RegistryAdminImpl(it) }.getOrNull() } }
    val slot = controller.currentSlot
    val revision = controller.revision
    val links = remember(store, slot, revision) {
        runCatching { store?.linksOf(slot) }.getOrNull().orEmpty()
    }
    val linkNo = remember(store, slot, revision) {
        runCatching { store?.collection?.info(slot)?.linkNo ?: 0 }.getOrDefault(0)
    }
    var target by remember { mutableStateOf("") }
    var label by remember { mutableStateOf("") }

    fun refresh() {
        runCatching { store?.refresh() }
        controller.refreshCollection()
    }

    fun link() {
        val to = target.trim().toIntOrNull() ?: 0
        if (to <= 0 || to == slot) {
            controller.note("目标槽位无效（必须 > 0 且不是当前元素）", StatusLevel.WARN)
            return
        }
        val ok = runCatching { store?.addLink(slot, to, label.trim()) }.getOrNull() == true
        if (ok) {
            refresh()
            controller.note("已建立链接 #$slot ↔ #$to（Link 注册表 + 两边 +73）", StatusLevel.OK)
        } else {
            controller.note("建立链接失败（目标不是活元素？）", StatusLevel.ERROR)
        }
    }

    fun remove() {
        val to = target.trim().toIntOrNull() ?: 0
        if (to <= 0) {
            controller.note("填入要解除链接的目标槽位", StatusLevel.WARN)
            return
        }
        val ok = runCatching { store?.removeLink(slot, to) }.getOrNull() == true
        if (ok) {
            refresh()
            controller.note("已解除 #$slot ↔ #$to 的链接（+73=0、链节点删除）", StatusLevel.OK)
        } else {
            controller.note("解除链接失败（两边不同组 / 目标为空？）", StatusLevel.ERROR)
        }
    }

    fun renameLabel() {
        val a = admin
        if (a == null || linkNo <= 0) {
            controller.note("当前元素没有链接组（+73 = 0）", StatusLevel.WARN)
            return
        }
        val member = a.members(RegistryFamily.LINK).firstOrNull { it.memberId == linkNo && it.isLive }
        if (member == null) {
            controller.note("Link 成员 #$linkNo 不是活记录", StatusLevel.ERROR)
            return
        }
        val newLabel = label.trim()
        if (newLabel.isEmpty()) {
            controller.note("标签不能为空", StatusLevel.WARN)
            return
        }
        val ok = a.updateMemberText(RegistryFamily.LINK, linkNo, newLabel)
        if (ok) {
            refresh()
            controller.note("Link 成员 #$linkNo 已改标签「$newLabel」", StatusLevel.OK)
        } else {
            controller.note("改标签失败", StatusLevel.ERROR)
        }
    }

    Column(modifier.fillMaxHeight()) {
        SectionTitle("链接参数")
        HLine()
        if (store == null || controller.reader?.element(slot) == null) {
            EmptyHint("先在知识树/浏览器里选择一个元素", modifier = Modifier.padding(top = 20.dp))
            return@Column
        }
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = Sp.s)
        ) {
            PanelSlotHeader(controller)
            Spacer(Modifier.height(Sp.xs))
            KeyValue("元素 +73", if (linkNo > 0) "Link 成员 #$linkNo" else "0（无链接）", mono = true)
            KeyValue("链接组元素", if (links.isEmpty()) "（无）" else links.joinToString(" ") { "#${it.toSlot}" }, mono = true)
            KeyValue("组标签", links.firstOrNull()?.label ?: "—")
            Spacer(Modifier.height(Sp.s))

            Text("目标槽位 / 标签", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary)
            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = target,
                    onValueChange = { target = it },
                    singleLine = true,
                    label = { Text("目标槽位", fontSize = 10.sp) },
                    modifier = Modifier.width(120.dp)
                )
                Spacer(Modifier.width(Sp.s))
                OutlinedTextField(
                    value = label,
                    onValueChange = { label = it },
                    singleLine = true,
                    label = { Text("链接标签（Link 成员文本）", fontSize = 10.sp) },
                    modifier = Modifier.weight(1f)
                )
            }
            Spacer(Modifier.height(Sp.xs))
            Row {
                SecondaryButton("建立 / 并组", onClick = { link() })
                Spacer(Modifier.width(Sp.xs))
                SecondaryButton("更新标签", onClick = { renameLabel() })
                Spacer(Modifier.width(Sp.xs))
                SecondaryButton("解除链接", tint = colors.danger, onClick = { remove() })
            }
            Spacer(Modifier.height(Sp.s))

            Text("现有链接（点一行填入目标/标签）", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary)
            if (links.isEmpty()) {
                Text("这个元素还没有元素链接", fontSize = 11.sp, color = colors.textDisabled)
            } else {
                LazyColumn(Modifier.fillMaxWidth().height((links.size.coerceAtMost(6) * 40).dp)) {
                    items(links, key = { it.toSlot }) { l ->
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .background(colors.surfaceAlt, RoundedCornerShape(Rad.s))
                                .clickable {
                                    target = l.toSlot.toString()
                                    label = l.label
                                }
                                .padding(horizontal = Sp.s, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            SmallPill("#${l.toSlot}", colors.concept)
                            Spacer(Modifier.width(6.dp))
                            Text(
                                controller.titleOf(l.toSlot).ifBlank { "（无标题）" },
                                fontSize = 11.5.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            SmallPill(l.label.ifBlank { "Link #$linkNo" }, colors.textSecondary)
                        }
                        Spacer(Modifier.height(3.dp))
                    }
                }
            }
            Spacer(Modifier.height(Sp.s))
            Text(
                "写入：registry/Link.{mem,rtx,lst,ptr} + 两边元素 +73，一次事务提交。" +
                    "标签写在 Link.rtx 成员文本里（原版组标题同源）。",
                fontSize = 10.sp,
                color = colors.textDisabled
            )
        }
    }
}

package com.supermemo.ui.concept

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementLink
import com.supermemo.ui.AppController
import com.supermemo.ui.StatusLevel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill

/**
 * 右栏 tab：当前元素的**元素链接**（`registry/Link.*` + 元素 `+73`）。
 *
 * ⚠ 这不是正文里的 `<A href>`，是原版 Concepts 菜单里的元素↔元素链接：
 * 同一链接组的元素 `+73` 指向同一个 Link 注册表成员，成员文本 = 组标题。
 *
 * · 建立链接：把两个元素并进同一个链接组（必要时新建 Link 成员）
 * · 解除链接：把目标元素从组里摘掉（`+73=0`），组空了就把成员墓碑化
 * · 点链接行 → 跳到目标元素
 */
@Composable
fun LinkPanel(controller: AppController, modifier: Modifier = Modifier) {
    val store = rememberKnowledgeStore(controller)
    val slot = controller.currentSlot
    val revision = controller.revision
    val reader = controller.reader

    val links = remember(store, slot, revision) {
        runCatching { store?.linksOf(slot) }.getOrNull().orEmpty()
    }
    var target by remember(slot) { mutableStateOf("") }
    var label by remember(slot) { mutableStateOf("") }

    Column(modifier.fillMaxHeight()) {
        SectionTitle("元素链接")
        HLine()

        if (reader?.element(slot) == null) {
            EmptyHint("先在知识树或浏览器里选择一个元素", modifier = Modifier.padding(top = 28.dp))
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
            val linkNo = runCatching { (reader as? com.supermemo.engine.CollectionStore)?.info(slot)?.linkNo }
                .getOrNull() ?: 0
            KeyValue("槽位", "#$slot")
            KeyValue("LinkNo(+73)", linkNo.toString(), mono = true)
            KeyValue("链接组", if (links.isEmpty()) "（无）" else "${links.size + 1} 个元素")
            Spacer(Modifier.height(Sp.xs))
            Text(
                "元素链接存在 registry/Link.{mem,rtx,lst,ptr}，不是正文超链接；" +
                    "Link 族活记录的 linkType=0，判活看 rtxOffset。",
                fontSize = 10.5.sp,
                color = AppTheme.colors.textDisabled
            )
            Spacer(Modifier.height(Sp.s))

            PanelGroupTitle("链接组（${links.size}）")
            if (links.isEmpty()) {
                Text("当前元素不在任何链接组里", fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
            } else {
                for (link in links) {
                    LinkRow(
                        link = link,
                        title = controller.titleOf(link.toSlot),
                        onOpen = {
                            controller.selectSlot(link.toSlot)
                            controller.note("已跳到链接目标 #${link.toSlot}", StatusLevel.OK)
                        },
                        onRemove = {
                            val ok = runCatching { store?.removeLink(slot, link.toSlot) }.getOrNull() == true
                            controller.refreshCollection()
                            controller.note(
                                if (ok) "已解除与 #${link.toSlot} 的链接" else "解除链接失败",
                                if (ok) StatusLevel.OK else StatusLevel.ERROR
                            )
                        }
                    )
                }
            }

            Spacer(Modifier.height(Sp.m))
            PanelGroupTitle("建立新链接")
            OutlinedTextField(
                value = target,
                onValueChange = { v -> target = v.filter { it.isDigit() } },
                label = { Text("目标元素槽位", fontSize = 10.sp) },
                singleLine = true,
                textStyle = TextStyle(fontSize = 12.sp),
                colors = panelFieldColors(),
                modifier = Modifier.fillMaxWidth().padding(bottom = 5.dp)
            )
            OutlinedTextField(
                value = label,
                onValueChange = { label = it },
                label = { Text("标签（可空；成员文本默认用元素标题）", fontSize = 10.sp) },
                singleLine = true,
                textStyle = TextStyle(fontSize = 12.sp),
                colors = panelFieldColors(),
                modifier = Modifier.fillMaxWidth().padding(bottom = 5.dp)
            )
            SecondaryButton(
                text = "建立链接",
                enabled = store != null && target.isNotBlank() && target.toIntOrNull() != null,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    val to = target.toIntOrNull() ?: return@SecondaryButton
                    val ok = runCatching { store?.addLink(slot, to, label) }.getOrNull() == true
                    controller.refreshCollection()
                    controller.note(
                        if (ok) "已建立 #$slot ↔ #$to 链接（Link 注册表 + 元素 +73）" else "建立链接失败（槽位无效或已同组）",
                        if (ok) StatusLevel.OK else StatusLevel.ERROR
                    )
                    if (ok) {
                        target = ""
                        label = ""
                    }
                }
            )
            Spacer(Modifier.height(Sp.s))
        }
    }
}

@Composable
private fun LinkRow(
    link: ElementLink,
    title: String,
    onOpen: () -> Unit,
    onRemove: () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(Rad.s))
            .padding(horizontal = Sp.s, vertical = 4.dp)
            .clickable(onClick = onOpen),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SmallPill("#${link.toSlot}", AppTheme.colors.primary)
        Spacer(Modifier.width(6.dp))
        Text(
            title.ifBlank { "（无标题）" },
            fontSize = 11.5.sp,
            color = AppTheme.colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        SecondaryButton(
            text = "解除",
            tint = AppTheme.colors.danger,
            onClick = onRemove
        )
    }
    Spacer(Modifier.height(3.dp))
}

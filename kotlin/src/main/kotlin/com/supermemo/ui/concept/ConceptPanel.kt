package com.supermemo.ui.concept

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Tab
import androidx.compose.material.TabRow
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
import com.supermemo.core.ConceptItem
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
 * 右栏 tab：**概念**。
 *
 * 数据链（全部实测，见 `R12_N_THIRD_BATCH_REPORT.md`）：
 *   · `registry/Concept.*` 概念注册表（成员文本 = 概念名，+26 = 概念元素槽位）
 *   · 元素 `+69` ConceptNo = 概念注册表成员号；`+0` 类型会变成 4 (Concept)
 *   · 元素 `+65` conceptId = 所属概念元素槽位（ABC 集合里普通元素全是 1）
 *   · 默认概念 = `collection.ini [Concepts] Current Concept`（注册表记录号）
 *   · `registry/concept.dat` 是 65 字节统计块，**只读**，不是默认概念存储
 *
 * 操作：选中概念 → 设为当前元素的概念 / 解除 / 设为默认概念。
 */
@Composable
fun ConceptPanel(controller: AppController, modifier: Modifier = Modifier) {
    val store = rememberKnowledgeStore(controller)
    val slot = controller.currentSlot
    val revision = controller.revision
    val reader = controller.reader

    val concepts = remember(store, revision) {
        runCatching { store?.allConcepts() }.getOrNull().orEmpty()
    }
    val currentConcept = remember(store, slot, revision) {
        runCatching { store?.conceptOf(slot) ?: 0 }.getOrDefault(0)
    }
    val currentNo = remember(store, slot, revision) {
        runCatching { store?.conceptNoOf(slot) ?: 0 }.getOrDefault(0)
    }
    val defaultConcept = remember(store, revision) {
        runCatching { store?.defaultConcept() ?: 0 }.getOrDefault(0)
    }
    val statCount = remember(store, revision) {
        runCatching { store?.conceptStats()?.size ?: 0 }.getOrDefault(0)
    }

    var selected by remember(concepts, currentConcept) {
        mutableStateOf(
            concepts.firstOrNull { it.slot == currentConcept }?.slot
                ?: concepts.firstOrNull()?.slot
                ?: 0
        )
    }

    Column(modifier.fillMaxHeight()) {
        SectionTitle("概念")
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
            KeyValue("当前概念", if (currentConcept > 0) "槽位 #$currentConcept" else "（无）")
            KeyValue("ConceptNo(+69)", currentNo.toString(), mono = true)
            KeyValue("默认概念", if (defaultConcept > 0) "槽位 #$defaultConcept" else "（未设置）")
            KeyValue("concept.dat", "$statCount 条统计块（只读）", mono = true)
            Spacer(Modifier.height(Sp.xs))
            Text(
                "概念关联 = 元素 +69 + Concept 注册表链；默认概念 = collection.ini [Concepts] Current Concept。",
                fontSize = 10.5.sp,
                color = AppTheme.colors.textDisabled
            )
            Spacer(Modifier.height(Sp.s))

            PanelGroupTitle("概念列表（${concepts.size}）")
            if (concepts.isEmpty()) {
                Text("概念注册表为空", fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
            } else {
                LazyColumn(Modifier.fillMaxWidth().height((concepts.size.coerceAtMost(7) * 44).dp)) {
                    items(items = concepts, key = { it.slot * 1000 + it.name.hashCode() }) { c ->
                        ConceptRow(
                            concept = c,
                            selected = selected == c.slot,
                            isDefault = defaultConcept == c.slot,
                            isCurrent = currentConcept == c.slot,
                            onClick = { selected = c.slot }
                        )
                    }
                }
            }

            Spacer(Modifier.height(Sp.s))
            Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                SecondaryButton(
                    text = "设为元素概念",
                    enabled = store != null && selected > 0,
                    modifier = Modifier.weight(1f),
                    onClick = {
                        val ok = runCatching { store?.setConcept(slot, selected) }.getOrNull() == true
                        controller.refreshCollection()
                        controller.note(
                            if (ok) "元素 #$slot 已链到概念 #$selected（+0=4、+65、+69）" else "设置概念失败",
                            if (ok) StatusLevel.OK else StatusLevel.ERROR
                        )
                    }
                )
                SecondaryButton(
                    text = "解除概念",
                    enabled = store != null && currentNo > 0,
                    modifier = Modifier.weight(1f),
                    tint = AppTheme.colors.danger,
                    onClick = {
                        val ok = runCatching { store?.setConcept(slot, 0) }.getOrNull() == true
                        controller.refreshCollection()
                        controller.note(
                            if (ok) "元素 #$slot 已解除概念（+0=0、+65=0、+69=0）" else "解除概念失败",
                            if (ok) StatusLevel.OK else StatusLevel.ERROR
                        )
                    }
                )
            }
            Spacer(Modifier.height(Sp.xs))
            SecondaryButton(
                text = "设为默认概念",
                enabled = store != null && selected > 0,
                modifier = Modifier.fillMaxWidth(),
                onClick = {
                    val ok = runCatching { store?.setDefaultConcept(selected) }.getOrNull() == true
                    controller.refreshCollection()
                    controller.note(
                        if (ok) "默认概念已写进 collection.ini [Concepts] Current Concept" else "写入默认概念失败",
                        if (ok) StatusLevel.OK else StatusLevel.ERROR
                    )
                }
            )
            Spacer(Modifier.height(Sp.s))
        }
    }
}

@Composable
private fun ConceptRow(
    concept: ConceptItem,
    selected: Boolean,
    isDefault: Boolean,
    isCurrent: Boolean,
    onClick: () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (selected) AppTheme.colors.selected else AppTheme.colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .clickable(onClick = onClick)
            .padding(horizontal = Sp.s, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SmallPill("#${concept.slot}", AppTheme.colors.concept)
        Spacer(Modifier.width(6.dp))
        Text(
            concept.name.ifBlank { "（未命名概念）" },
            fontSize = 11.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = AppTheme.colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )
        if (isCurrent) SmallPill("当前", AppTheme.colors.primary)
        if (isDefault) {
            Spacer(Modifier.width(4.dp))
            SmallPill("默认", AppTheme.colors.warning)
        }
        Spacer(Modifier.width(6.dp))
        Text(
            "${concept.memberCount}",
            fontSize = 10.5.sp,
            color = AppTheme.colors.textSecondary
        )
    }
    Spacer(Modifier.height(3.dp))
}

// ═══════════════════════════════════════════════════════════════
//  右栏 tab 容器（引用 / 链接 / 概念）
// ═══════════════════════════════════════════════════════════════

/**
 * 右栏的知识组织 tab 组。宿主窗口把它放在右栏（例如学习属性面板下面，
 * 或替换右栏内容）即可；三个面板**不是独立弹窗**。
 */
@Composable
fun KnowledgeTabs(
    controller: AppController,
    modifier: Modifier = Modifier,
    initialTab: Int = 0
) {
    var tab by remember { mutableStateOf(initialTab.coerceIn(0, 3)) }
    val titles = listOf("引用", "链接", "概念", "链接参数")

    Column(modifier.fillMaxHeight().background(AppTheme.colors.surface)) {
        TabRow(
            selectedTabIndex = tab,
            backgroundColor = AppTheme.colors.surface,
            contentColor = AppTheme.colors.primary
        ) {
            titles.forEachIndexed { index, title ->
                Tab(
                    selected = tab == index,
                    onClick = { tab = index },
                    text = {
                        Text(
                            title,
                            fontSize = 12.sp,
                            fontWeight = if (tab == index) FontWeight.SemiBold else FontWeight.Normal
                        )
                    }
                )
            }
        }
        Box(Modifier.weight(1f).fillMaxSize()) {
            when (tab) {
                0 -> ReferencePanel(controller)
                1 -> LinkPanel(controller)
                2 -> ConceptPanel(controller)
                else -> LinkParamPanel(controller)
            }
        }
    }
}

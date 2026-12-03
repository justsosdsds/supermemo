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
import androidx.compose.foundation.layout.heightIn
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
import com.supermemo.core.ConceptItem
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.RegistryFamily
import com.supermemo.engine.RegistryAdminImpl
import com.supermemo.ui.AppController
import com.supermemo.ui.StatusLevel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge

/**
 * ═══════════════════════════════════════════════════════════════
 *  概念编辑器（`uConceptEditor` 14h）
 * ═══════════════════════════════════════════════════════════════
 *
 * 已接线（全部走真实引擎，失败会如实报错）：
 *   · **改名** → `RegistryAdmin.updateMemberText(Concept, memberId, newName)`，
 *     写的是 `registry/Concept.rtx` 的成员文本（= 原版概念名），元素标题不动。
 *   · **加入成员** → `KnowledgeStore.setConcept(slot, conceptSlot)`（SetConceptNo 语义：
 *     `+0=4`、`+65=conceptSlot`、`+69=成员号`，维护 Concept.lst 链）。
 *   · **移出成员** → `KnowledgeStore.setConcept(slot, 0)`（摘链；`+0/+65/+69=0`）。
 *   · **设为默认概念** → `collection.ini [Concepts] Current Concept`。
 *
 * 缺口（本界面显式标 Open，不假装能改）：
 *   · **描述**：没有实测到概念描述的落盘字段，禁用；
 *   · **父概念**：`contents` 树移动 / 概念层级语义未实测，禁用；
 *   · 原版 `[Concept.<No>]` 的 TopicTemplate / ItemTemplate / DefaultPriority
 *     也未实测（见 KOTLIN_F_KNOWLEDGE.md Open 清单）。
 */
@Composable
fun ConceptEditorPanel(controller: AppController, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    val store = rememberKnowledgeStore(controller)
    val path = controller.collectionPath
    val admin = remember(path) {
        path?.let { runCatching { RegistryAdminImpl(it) }.getOrNull() }
    }
    val revision = controller.revision
    val reader = controller.reader

    val concepts: List<ConceptItem> = remember(store, revision) {
        runCatching { store?.refresh() }
        runCatching { store?.allConcepts() }.getOrNull().orEmpty()
    }
    var selectedSlot by remember(concepts) {
        mutableStateOf(concepts.maxByOrNull { it.memberCount }?.slot ?: concepts.firstOrNull()?.slot ?: 0)
    }
    val selected = concepts.firstOrNull { it.slot == selectedSlot }
    val members: List<Int> = remember(store, selectedSlot, revision) {
        runCatching { store?.elementsOfConcept(selectedSlot) }.getOrNull().orEmpty()
    }
    val allElements: List<ElementView> = remember(reader, revision) {
        val r = reader ?: return@remember emptyList()
        runCatching {
            r.allSlots().mapNotNull { r.element(it) }
        }.getOrNull().orEmpty()
    }

    var name by remember(selectedSlot, revision) { mutableStateOf(selected?.name ?: "") }
    var query by remember { mutableStateOf("") }
    var parentSlot by remember(selectedSlot) { mutableStateOf(0) }

    fun refreshAll() {
        runCatching { store?.refresh() }
        controller.refreshCollection()
    }

    fun renameConcept(): Boolean {
        val s = selected ?: return false
        val newName = name.trim()
        if (newName.isEmpty()) {
            controller.note("概念名不能为空", StatusLevel.WARN)
            return false
        }
        val a = admin ?: run {
            controller.note("注册表管理未接入（集合路径为空）", StatusLevel.WARN)
            return false
        }
        val member = a.members(RegistryFamily.CONCEPT)
            .firstOrNull { it.isLive && it.ownerElement == s.slot }
        if (member == null) {
            controller.note("找不到概念 #${s.slot} 的注册表成员", StatusLevel.ERROR)
            return false
        }
        val ok = a.updateMemberText(RegistryFamily.CONCEPT, member.memberId, newName)
        if (ok) {
            refreshAll()
            controller.note("概念 #${s.slot} 已改名为「$newName」（Concept 成员 #${member.memberId}）", StatusLevel.OK)
        } else {
            controller.note("改名失败（Concept 成员 #${member.memberId} 不是活记录？）", StatusLevel.ERROR)
        }
        return ok
    }

    fun addMember(slot: Int): Boolean {
        if (selectedSlot <= 0) return false
        val ok = runCatching { store?.setConcept(slot, selectedSlot) }.getOrNull() == true
        if (ok) {
            refreshAll()
            controller.note("元素 #$slot 已加入概念 #$selectedSlot（+0=4、+65、+69）", StatusLevel.OK)
        } else {
            controller.note("加入概念失败", StatusLevel.ERROR)
        }
        return ok
    }

    fun removeMember(slot: Int): Boolean {
        val ok = runCatching { store?.setConcept(slot, 0) }.getOrNull() == true
        if (ok) {
            refreshAll()
            controller.note("元素 #$slot 已移出概念（+0/+65/+69 = 0）", StatusLevel.OK)
        } else {
            controller.note("移出概念失败", StatusLevel.ERROR)
        }
        return ok
    }

    fun setDefault(): Boolean {
        if (selectedSlot <= 0) return false
        val ok = runCatching { store?.setDefaultConcept(selectedSlot) }.getOrNull() == true
        if (ok) {
            refreshAll()
            controller.note("默认概念已写进 collection.ini [Concepts] Current Concept", StatusLevel.OK)
        } else {
            controller.note("写入默认概念失败", StatusLevel.ERROR)
        }
        return ok
    }

    Column(modifier.fillMaxSize()) {
        SectionTitle("概念编辑器")
        HLine()
        if (store == null || reader == null) {
            EmptyHint("先打开一个集合")
            return@Column
        }
        if (concepts.isEmpty()) {
            EmptyHint("Concept 注册表为空 —— 没有可编辑的概念")
            return@Column
        }

        Row(Modifier.weight(1f).fillMaxWidth()) {
            // ── 左：概念列表 ──
            Column(
                Modifier
                    .width(250.dp)
                    .fillMaxHeight()
                    .background(colors.surface)
                    .padding(Sp.s)
            ) {
                Text(
                    "概念（${concepts.size}）",
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textSecondary
                )
                Spacer(Modifier.height(4.dp))
                LazyColumn(Modifier.fillMaxWidth().heightIn(max = 520.dp)) {
                    items(concepts, key = { it.slot }) { c ->
                        ConceptEditorRow(
                            concept = c,
                            selected = c.slot == selectedSlot,
                            onClick = { selectedSlot = c.slot }
                        )
                    }
                }
            }
            Box(Modifier.width(1.dp).fillMaxHeight().background(colors.border))

            // ── 右：编辑表单 ──
            Column(
                Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .verticalScroll(rememberScrollState())
                    .padding(Sp.m)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "编辑概念 #${selectedSlot}",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("Concept", colors.concept)
                    Spacer(Modifier.weight(1f))
                    SecondaryButton("设为默认概念", onClick = { setDefault() })
                }
                Spacer(Modifier.height(Sp.s))

                KeyValue("注册表", "registry/Concept.{mem,rtx,lst,ptr}", mono = true)
                KeyValue("元素槽位", "#${selectedSlot}（+26 owner）", mono = true)
                KeyValue("成员数", "${members.size}", mono = true)
                KeyValue("类型", "元素 +0 = ${selected?.let { conceptElementType(reader.element(it.slot)) } ?: 4}", mono = true)
                Spacer(Modifier.height(Sp.s))

                Text("改名", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = name,
                        onValueChange = { name = it },
                        singleLine = true,
                        modifier = Modifier.weight(1f).padding(end = Sp.s),
                        textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp)
                    )
                    SecondaryButton("保存改名", onClick = { renameConcept() })
                }
                Text(
                    "写入 Concept 注册表成员文本（原版概念名 = 成员文本，不是元素标题）。" +
                        "rtx 变长后自动平移后续成员偏移，整批两阶段提交。",
                    fontSize = 10.sp,
                    color = colors.textDisabled
                )
                Spacer(Modifier.height(Sp.m))

                Text("描述", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary)
                OutlinedTextField(
                    value = "",
                    onValueChange = {},
                    enabled = false,
                    placeholder = { Text("未接入（Open）：没有实测到概念描述的落盘字段", fontSize = 11.sp) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true
                )
                Spacer(Modifier.height(Sp.m))

                Text("父概念", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ConceptSelectBox(
                        concepts = concepts.filter { it.slot != selectedSlot },
                        selectedSlot = parentSlot,
                        onSelect = { parentSlot = it },
                        label = "父概念",
                        allowNone = true,
                        noneLabel = "（无父概念）",
                        modifier = Modifier.weight(1f)
                    )
                    Spacer(Modifier.width(Sp.s))
                    SecondaryButton(
                        "应用",
                        enabled = false,
                        onClick = {
                            controller.note(
                                "父概念未接入（Open）：contents 树移动 / 概念层级语义未实测",
                                StatusLevel.WARN
                            )
                        }
                    )
                }
                Text(
                    "Open：原版概念层级缺少实测证据；这里保留选择框，写入路径先不接。",
                    fontSize = 10.sp,
                    color = colors.textDisabled
                )
                Spacer(Modifier.height(Sp.m))

                // ── 成员 ──
                CardPanel(Modifier.fillMaxWidth()) {
                    Column(Modifier.fillMaxWidth()) {
                        Text(
                            "成员（${members.size}）",
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            color = colors.textSecondary
                        )
                        HLine()
                        if (members.isEmpty()) {
                            Text(
                                "概念里还没有元素",
                                fontSize = 11.sp,
                                color = colors.textDisabled,
                                modifier = Modifier.padding(vertical = Sp.s)
                            )
                        } else {
                            LazyColumn(Modifier.fillMaxWidth().heightIn(max = 210.dp)) {
                                items(members, key = { it }) { slot ->
                                    val view = reader.element(slot)
                                    Row(
                                        Modifier.fillMaxWidth().padding(vertical = 3.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        SmallPill("#$slot", colors.concept)
                                        Spacer(Modifier.width(6.dp))
                                        if (view != null) TypeBadge(view.type)
                                        Spacer(Modifier.width(6.dp))
                                        Text(
                                            view?.title?.ifBlank { "（无标题）" } ?: "（空槽）",
                                            fontSize = 11.5.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f)
                                        )
                                        if (view != null && slot != selectedSlot) {
                                            SecondaryButton("移出", onClick = { removeMember(slot) })
                                        } else {
                                            SmallPill("概念元素", colors.concept)
                                        }
                                    }
                                    HLine()
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.m))

                // ── 加成员 ──
                CardPanel(Modifier.fillMaxWidth()) {
                    Column(Modifier.fillMaxWidth()) {
                        Text(
                            "把元素加入概念",
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            color = colors.textSecondary
                        )
                        OutlinedTextField(
                            value = query,
                            onValueChange = { query = it },
                            singleLine = true,
                            label = { Text("按标题 / 槽位搜索元素…", fontSize = 11.sp) },
                            modifier = Modifier.fillMaxWidth().padding(vertical = Sp.xs)
                        )
                        val q = query.trim()
                        val candidates = allElements.asSequence()
                            .filter { it.slot !in members }
                            .filter { q.isEmpty() || it.title.contains(q, true) || it.slot.toString().contains(q) }
                            .take(40)
                            .toList()
                        if (candidates.isEmpty()) {
                            Text(
                                "没有可加入的元素（已全部是本概念成员，或搜索词无匹配）",
                                fontSize = 11.sp,
                                color = colors.textDisabled,
                                modifier = Modifier.padding(vertical = Sp.xs)
                            )
                        } else {
                            LazyColumn(Modifier.fillMaxWidth().heightIn(max = 230.dp)) {
                                items(candidates, key = { it.slot }) { v ->
                                    Row(
                                        Modifier.fillMaxWidth().padding(vertical = 3.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        SmallPill("#${v.slot}", colors.textSecondary)
                                        Spacer(Modifier.width(6.dp))
                                        TypeBadge(v.type)
                                        Spacer(Modifier.width(6.dp))
                                        Text(
                                            v.title.ifBlank { "（无标题）" },
                                            fontSize = 11.5.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f)
                                        )
                                        SecondaryButton("加入", onClick = { addMember(v.slot) })
                                    }
                                    HLine()
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(Sp.m))
                Text(
                    "⚠ 原版 SetConceptNo 会把成员元素 +0 写成 4（Concept）；「移出」会把 +0 还原成 0（Topic）。" +
                        "这是原版语义，不是本界面的选择。",
                    fontSize = 10.sp,
                    color = colors.textDisabled
                )
                Spacer(Modifier.height(Sp.l))
            }
        }
    }
}

private fun conceptElementType(view: ElementView?): Int = view?.type ?: ElementType.CONCEPT

@Composable
private fun ConceptEditorRow(concept: ConceptItem, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Row(
        Modifier
            .fillMaxWidth()
            .background(
                if (selected) colors.selected else colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .clickable(onClick = onClick)
            .padding(horizontal = Sp.s, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SmallPill("#${concept.slot}", colors.concept)
        Spacer(Modifier.width(6.dp))
        Column(Modifier.weight(1f)) {
            Text(
                concept.name.ifBlank { "（未命名概念）" },
                fontSize = 11.5.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text("${concept.memberCount} 成员", fontSize = 9.5.sp, color = colors.textSecondary)
        }
    }
    Spacer(Modifier.height(3.dp))
}

/**
 * 独立演示/截图用：只知道概念列表的只读编辑器外壳（不接控制器）。
 * 生产界面用 [ConceptEditorPanel]。
 */
@Composable
fun ConceptEditorPreview(
    concepts: List<ConceptItem>,
    members: List<ElementView>,
    candidates: List<ElementView>,
    selectedSlot: Int,
    modifier: Modifier = Modifier
) {
    val colors = AppTheme.colors
    val selected = concepts.firstOrNull { it.slot == selectedSlot }
    Column(modifier.fillMaxSize().padding(Sp.l)) {
        Text(
            "概念编辑器 · #$selectedSlot ${selected?.name ?: ""}",
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            color = colors.textPrimary
        )
        Spacer(Modifier.height(Sp.s))
        KeyValue("概念数", "${concepts.size}", mono = true)
        KeyValue("成员数", "${members.size}", mono = true)
        KeyValue("候选元素", "${candidates.size}", mono = true)
        Spacer(Modifier.height(Sp.s))
        CardPanel(Modifier.fillMaxWidth()) {
            Column {
                Text("成员", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = colors.textSecondary)
                members.forEach { v ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                        SmallPill("#${v.slot}", colors.concept)
                        Spacer(Modifier.width(6.dp))
                        TypeBadge(v.type)
                        Spacer(Modifier.width(6.dp))
                        Text(v.title.ifBlank { "（无标题）" }, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                        SecondaryButton("移出", onClick = {})
                    }
                }
            }
        }
        Spacer(Modifier.height(Sp.m))
        CardPanel(Modifier.fillMaxWidth()) {
            Column {
                Text("加入成员", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = colors.textSecondary)
                candidates.take(12).forEach { v ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                        SmallPill("#${v.slot}", colors.textSecondary)
                        Spacer(Modifier.width(6.dp))
                        TypeBadge(v.type)
                        Spacer(Modifier.width(6.dp))
                        Text(v.title.ifBlank { "（无标题）" }, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                        SecondaryButton("加入", onClick = {})
                    }
                }
            }
        }
    }
}

@file:OptIn(ExperimentalFoundationApi::class)

package com.supermemo.ui.registry

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.TooltipArea
import androidx.compose.foundation.TooltipPlacement
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Surface
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.RegistryAdmin
import com.supermemo.core.RegistryFamily
import com.supermemo.core.RegistryMember
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TooltipBubble
import java.awt.Cursor

/**
 * ═══════════════════════════════════════════════════════════════
 *  通用注册表浏览器
 * ═══════════════════════════════════════════════════════════════
 *
 * 覆盖 8 个族：Text / Image / Sound / Video / Template / Link / Reference / Concept。
 *
 * 表格列：`id / useCount / 是否活 / owner / 文本 / 操作`。
 * **文本列是 `.rtx` 里解出来的真实成员文本**（不是成员号），长文本 hover 看全文。
 *
 * 顺序 = `.mem` 的 `.ptr` 顺序（按文本排序键），`.ptr` 里没有的墓碑成员排在最后。
 *
 * 写操作全部走 [RegistryAdmin]（内部两阶段提交）：
 *   · 编辑 → [MemberEditor]（改 rtx，后续偏移重建）；
 *   · 删除 → 墓碑化（rtx 填 0x02，不物理删除）；
 *   · 新建 → 追加 mem/rtx/ptr/lst。
 *
 * @param initialFamily 初始族（截图/测试可指定）
 */
@Composable
fun RegistryBrowser(
    admin: RegistryAdmin,
    modifier: Modifier = Modifier,
    initialFamily: RegistryFamily = RegistryFamily.TEXT
) {
    val colors = AppTheme.colors
    var family by remember(admin) { mutableStateOf(initialFamily) }
    var reload by remember { mutableStateOf(0) }
    var selectedId by remember { mutableStateOf<Int?>(null) }
    var editing by remember { mutableStateOf<RegistryMember?>(null) }
    var deleting by remember { mutableStateOf<RegistryMember?>(null) }
    var creating by remember { mutableStateOf(false) }
    var verifying by remember { mutableStateOf(false) }
    var showDead by remember { mutableStateOf(true) }
    var message by remember { mutableStateOf<String?>(null) }
    var isError by remember { mutableStateOf(false) }

    val all = remember(admin, family, reload) {
        runCatching { admin.members(family) }.getOrElse { emptyList() }
    }
    val visible = if (showDead) all else all.filter { it.isLive }
    val liveCount = all.count { it.isLive }
    val canCreate = family == RegistryFamily.TEXT || family == RegistryFamily.LINK ||
        family == RegistryFamily.REFERENCE || family == RegistryFamily.CONCEPT

    fun note(text: String, error: Boolean) {
        message = text
        isError = error
    }

    fun refresh() {
        reload++
    }

    Column(modifier.fillMaxSize().padding(Sp.l)) {
        // ── 标题 + 工具条 ──
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("注册表管理器", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
            Spacer(Modifier.width(Sp.s))
            SmallPill("通用 8 族", colors.primary)
            Spacer(Modifier.width(Sp.xs))
            SmallPill("顺序 = .ptr", colors.textSecondary)
            Spacer(Modifier.weight(1f))
            SecondaryButton(text = "刷新", onClick = { refresh() })
            Spacer(Modifier.width(Sp.xs))
            SecondaryButton(text = "一致性检查", onClick = { verifying = true })
            Spacer(Modifier.width(Sp.xs))
            AddMemberButton(canCreate, family) { creating = true }
        }
        Spacer(Modifier.height(Sp.s))

        // ── 族切换 ──
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(Sp.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            RegistryFamily.values().forEach { f ->
                val hasData = remember(admin, f, reload) {
                    runCatching { admin.members(f).isNotEmpty() }.getOrDefault(false)
                }
                FamilyChip(
                    label = f.fileName,
                    selected = family == f,
                    hasData = hasData
                ) { family = f; selectedId = null }
            }
            Spacer(Modifier.weight(1f))
            DeadToggle(showDead) { showDead = it }
        }
        Spacer(Modifier.height(Sp.s))

        val msg = message
        if (msg != null) {
            Text(
                msg,
                fontSize = 11.sp,
                color = if (isError) colors.danger else colors.success,
                modifier = Modifier.padding(bottom = Sp.xs)
            )
        }

        // ── 表格 ──
        Surface(
            modifier = Modifier.fillMaxWidth().weight(1f),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.m),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 0.dp
        ) {
            Column {
                TableHeader()
                HLine()
                if (visible.isEmpty()) {
                    Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                        Text(
                            if (all.isEmpty()) "${family.fileName} 族没有成员（文件为空或不存在）"
                            else "所有成员都是墓碑（${all.size} 条）——打开「显示墓碑」可以看到",
                            fontSize = 12.sp,
                            color = colors.textDisabled
                        )
                    }
                } else {
                    LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
                        items(visible, key = { it.memberId }) { m ->
                            RegistryRow(
                                admin = admin,
                                family = family,
                                member = m,
                                selected = selectedId == m.memberId,
                                reload = reload,
                                onClick = { selectedId = m.memberId },
                                onEdit = { editing = m },
                                onDelete = { deleting = m }
                            )
                            HLine()
                        }
                    }
                }
                HLine()
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Sp.s, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        "共 ${all.size} 条 · 活 $liveCount · 墓碑 ${all.size - liveCount} · " +
                            "当前显示 ${visible.size}",
                        fontSize = 10.5.sp,
                        color = colors.textSecondary
                    )
                    Spacer(Modifier.weight(1f))
                    Text(
                        "字体：${family.fileName}.mem 30B/条 · .rtx 变长 · .lst 8B/节点 · .ptr i32",
                        fontSize = 10.sp,
                        color = colors.textDisabled,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
    }

    // ── 浮层 ──
    if (creating) {
        CreateMemberDialog(
            admin = admin,
            family = family,
            onDone = { result, text ->
                note(text, !result)
                if (result) {
                    creating = false
                    refresh()
                }
            },
            onDismiss = { creating = false }
        )
    }
    editing?.let { m ->
        MemberEditor(
            admin = admin,
            family = family,
            member = m,
            onSaved = { ok, text ->
                note(text, !ok)
                if (ok) {
                    editing = null
                    refresh()
                }
            },
            onDismiss = { editing = null }
        )
    }
    deleting?.let { m ->
        DeleteMemberDialog(
            admin = admin,
            family = family,
            member = m,
            onDone = { ok, text ->
                note(text, !ok)
                if (ok) {
                    deleting = null
                    refresh()
                }
            },
            onDismiss = { deleting = null }
        )
    }
    if (verifying) {
        RegistryVerify(admin = admin, onDismiss = { verifying = false })
    }
}

// ══════════════════════════════════════════════════════════════════
//  表格
// ══════════════════════════════════════════════════════════════════

@Composable
private fun TableHeader() {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().background(colors.surfaceAlt).padding(horizontal = Sp.s, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        HeaderCell("id", 54.dp)
        HeaderCell("use", 48.dp)
        HeaderCell("活", 48.dp)
        HeaderCell("owner", 66.dp)
        Text("文本（.rtx）", fontSize = 10.5.sp, color = colors.textSecondary, modifier = Modifier.weight(1f))
        HeaderCell("操作", 116.dp)
    }
}

@Composable
private fun HeaderCell(text: String, width: androidx.compose.ui.unit.Dp) {
    Text(
        text,
        fontSize = 10.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = AppTheme.colors.textSecondary,
        modifier = Modifier.width(width)
    )
}

@Composable
private fun RegistryRow(
    admin: RegistryAdmin,
    family: RegistryFamily,
    member: RegistryMember,
    selected: Boolean,
    reload: Int,
    onClick: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    val colors = AppTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val ownerSlots = remember(admin, family, reload, member.memberId) {
        runCatching { admin.owners(family, member.memberId) }.getOrDefault(emptyList())
    }
    val bg = when {
        selected -> colors.selected
        hovered -> colors.hover
        else -> Color.Transparent
    }
    val shown = member.text
        .replace("\r\n", " ↵ ")
        .replace('\n', ' ')
        .replace('\r', ' ')
        .replace('\t', ' ')
    Row(
        Modifier
            .fillMaxWidth()
            .background(bg)
            .hoverable(interaction)
            .clickable { onClick() }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "#${member.memberId}",
            fontSize = 11.sp,
            fontFamily = FontFamily.Monospace,
            color = colors.textPrimary,
            modifier = Modifier.width(54.dp)
        )
        Text(
            member.useCount.toString(),
            fontSize = 11.sp,
            fontFamily = FontFamily.Monospace,
            color = colors.textSecondary,
            modifier = Modifier.width(48.dp)
        )
        Box(Modifier.width(48.dp)) {
            if (member.isLive) SmallPill("活", colors.success) else SmallPill("墓碑", colors.textDisabled)
        }
        Box(Modifier.width(66.dp)) {
            OwnerTooltip(ownerSlots, member.ownerElement) {
                Text(
                    if (member.ownerElement > 0) "#${member.ownerElement}" else "—",
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    color = colors.textSecondary
                )
            }
        }
        Box(Modifier.weight(1f)) {
            if (shown.isEmpty()) {
                Text("（墓碑 / 空文本）", fontSize = 11.5.sp, color = colors.textDisabled)
            } else {
                TooltipArea(
                    tooltip = { TooltipBubble("member #${member.memberId} · use=${member.useCount} · off=${member.rtxOffset} · len=${member.rtxLength}\n${member.text}") },
                    delayMillis = 380,
                    tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
                ) {
                    Text(
                        shown,
                        fontSize = 11.5.sp,
                        color = if (member.isLive) colors.textPrimary else colors.textDisabled,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
        Row(Modifier.width(116.dp), horizontalArrangement = Arrangement.End) {
            Text(
                "编辑",
                fontSize = 11.sp,
                color = if (member.isLive) colors.primary else colors.textDisabled,
                modifier = Modifier
                    .padding(horizontal = 4.dp)
                    .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
                    .clickable(enabled = member.isLive) { onEdit() }
            )
            Text(
                "删除",
                fontSize = 11.sp,
                color = if (member.isLive) colors.danger else colors.textDisabled,
                modifier = Modifier
                    .padding(horizontal = 4.dp)
                    .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
                    .clickable(enabled = member.isLive) { onDelete() }
            )
        }
    }
}

// ══════════════════════════════════════════════════════════════════
//  小控件
// ══════════════════════════════════════════════════════════════════

@Composable
private fun FamilyChip(label: String, selected: Boolean, hasData: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    Row(
        Modifier
            .height(30.dp)
            .background(
                when {
                    selected -> colors.primaryBg
                    hovered -> colors.hover
                    else -> colors.surfaceAlt
                },
                RoundedCornerShape(6.dp)
            )
            .border(
                1.dp,
                if (selected) colors.primary.copy(alpha = 0.6f) else colors.border,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() }
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            label,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) colors.primary else colors.textSecondary
        )
        if (hasData) {
            Spacer(Modifier.width(4.dp))
            Box(Modifier.width(5.dp).height(5.dp).background(colors.success, RoundedCornerShape(3.dp)))
        }
    }
}

@Composable
private fun DeadToggle(showDead: Boolean, onChange: (Boolean) -> Unit) {
    val colors = AppTheme.colors
    Row(
        Modifier
            .height(30.dp)
            .background(colors.surfaceAlt, RoundedCornerShape(6.dp))
            .border(1.dp, colors.border, RoundedCornerShape(6.dp))
            .clickable { onChange(!showDead) }
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            Modifier
                .width(12.dp).height(12.dp)
                .background(if (showDead) colors.primary else colors.border, RoundedCornerShape(3.dp))
        )
        Spacer(Modifier.width(5.dp))
        Text("显示墓碑", fontSize = 10.5.sp, color = colors.textSecondary)
    }
}

@Composable
private fun AddMemberButton(enabled: Boolean, family: RegistryFamily, onClick: () -> Unit) {
    if (enabled) {
        PrimaryButton(text = "新建成员", onClick = onClick)
    } else {
        TooltipArea(
            tooltip = {
                TooltipBubble(
                    "${family.fileName} 族的新成员需要内容文件 / 组件组（原版从媒体导入或模板另存创建）；" +
                        "本面板没有内容参数，不能登记一个指向空文件的活成员。"
                )
            },
            delayMillis = 260,
            tooltipPlacement = TooltipPlacement.CursorPoint(DpOffset(0.dp, 18.dp))
        ) {
            SecondaryButton(text = "新建成员（不支持该族）", enabled = false, onClick = {})
        }
    }
}

// ══════════════════════════════════════════════════════════════════
//  新建 / 删除对话框
// ══════════════════════════════════════════════════════════════════

@Composable
private fun CreateMemberDialog(
    admin: RegistryAdmin,
    family: RegistryFamily,
    onDone: (Boolean, String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var text by remember { mutableStateOf("") }
    var ownerText by remember { mutableStateOf("0") }
    var message by remember { mutableStateOf<String?>(null) }
    var isError by remember { mutableStateOf(false) }

    fun create() {
        val owner = ownerText.trim().toIntOrNull()
        if (owner == null || owner < 0) {
            message = "ownerElement 必须是 >= 0 的整数（0 = 还没有元素引用它）"
            isError = true
            return
        }
        val id = runCatching { admin.addMember(family, text, owner) }.getOrDefault(0)
        if (id > 0) {
            onDone(true, "已新建 ${family.fileName} 成员 #$id（mem/rtx/ptr/lst 同一次提交）")
        } else {
            message = "新建失败：文本为空？含 NUL？或注册表文件长度非法"
            isError = true
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(560.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 16.dp
        ) {
            Column(Modifier.fillMaxWidth().padding(Sp.l)) {
                Text(
                    "新建 ${family.fileName} 成员",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textPrimary
                )
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "写入顺序：追加 .mem 记录（30B）→ 追加 .rtx（文本+NUL+i32+i1）→ " +
                        "按排序键插入 .ptr → ownerElement>0 时追加 .lst 节点。",
                    fontSize = 10.5.sp,
                    color = colors.textSecondary,
                    lineHeight = 15.sp
                )
                Spacer(Modifier.height(Sp.m))
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    singleLine = false,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 100.dp),
                    label = { Text("成员文本（UTF-8，不能含 NUL）", fontSize = 11.sp) }
                )
                Spacer(Modifier.height(Sp.s))
                OutlinedTextField(
                    value = ownerText,
                    onValueChange = { v -> ownerText = v.filter { it.isDigit() }.take(9) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    label = { Text("ownerElement（元素槽位，0 = 无）", fontSize = 11.sp) },
                    modifier = Modifier.width(240.dp)
                )
                val msg = message
                if (msg != null) {
                    Spacer(Modifier.height(Sp.xs))
                    Text(msg, fontSize = 11.sp, color = if (isError) colors.danger else colors.success)
                }
                Spacer(Modifier.height(Sp.m))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TextButton(onClick = onDismiss) { Text("取消", color = colors.textSecondary, fontSize = 12.sp) }
                    Spacer(Modifier.width(Sp.xs))
                    PrimaryButton(text = "创建", enabled = text.isNotEmpty()) { create() }
                }
            }
        }
    }
}

@Composable
private fun DeleteMemberDialog(
    admin: RegistryAdmin,
    family: RegistryFamily,
    member: RegistryMember,
    onDone: (Boolean, String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    fun doDelete() {
        val ok = runCatching { admin.deleteMember(family, member.memberId) }.getOrDefault(false)
        if (ok) {
            onDone(
                true,
                "已墓碑化 ${family.fileName} #${member.memberId}（rtx 填 0x02，rtxLength 保留，.ptr 摘除）"
            )
        } else {
            onDone(false, "删除失败：成员不存在或已经是墓碑")
        }
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(560.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = androidx.compose.foundation.BorderStroke(1.dp, colors.border),
            elevation = 16.dp
        ) {
            Column(Modifier.fillMaxWidth().padding(Sp.l)) {
                Text(
                    "删除成员 ${family.fileName} #${member.memberId}",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textPrimary
                )
                Spacer(Modifier.height(Sp.s))
                Text(
                    "「删除」= 墓碑化，不物理删除：\n" +
                        "  · .rtx 里这段文本字节填 0x02（长度字段故意保留）；\n" +
                        "  · .mem 的 useCount / linkType / rtxOffset / lstRelated 清 0；\n" +
                        "  · .ptr 摘除成员号；\n" +
                        "  · 元素槽位、其他成员不受影响。\n" +
                        "这是原版行为，不可在编辑器里原地恢复。",
                    fontSize = 11.sp,
                    color = colors.textSecondary,
                    lineHeight = 17.sp
                )
                Spacer(Modifier.height(Sp.s))
                Text(
                    "当前文本：${member.text.take(160)}",
                    fontSize = 11.sp,
                    color = colors.textPrimary,
                    fontFamily = FontFamily.Monospace
                )
                Spacer(Modifier.height(Sp.m))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TextButton(onClick = onDismiss) { Text("取消", color = colors.textSecondary, fontSize = 12.sp) }
                    Spacer(Modifier.width(Sp.xs))
                    SecondaryButton(text = "墓碑化", tint = colors.danger, onClick = { doDelete() })
                }
            }
        }
    }
}

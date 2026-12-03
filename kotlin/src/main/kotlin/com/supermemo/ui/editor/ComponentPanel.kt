package com.supermemo.ui.editor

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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ComponentInfo
import com.supermemo.data.ComponCodec
import com.supermemo.engine.ComponentTypes
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════
 *  组件列表（`info/compon.dat`）—— 增删 / 排序 / 几何
 * ═══════════════════════════════════════════════════════════════
 *
 * 每个操作都直接调 [com.supermemo.core.ComponentEditor] 的真实实现
 * （`engine/Editor.kt` 的 `CollectionComponentEditor`）：
 *   · 增 / 删 → 重建整个组件组 + **修正后续所有组的元素 `+6` 偏移**；
 *   · 排序 / 几何 → 组长度不变（组件尺寸只由类型头决定）→ 原地覆盖，偏移不动。
 *
 * 落盘是**一次两阶段提交**（compon.dat + ElementInfo.dat + registry/Text + elements/&lt;slot&gt;.HTM），
 * 见 `CollectionComponentEditor.transaction` 的说明。
 *
 * 列表下方实时显示 `compon.dat` 字节数与铺满校验（`ComponCodec.verifyTiling`），
 * 这是「组件组有没有被写坏」最快的肉眼判据。
 */
@Composable
fun ComponentPanel(state: EditorState, modifier: Modifier = Modifier) {
    val store = state.store
    val editor = state.editor
    val slot = state.slot
    val revision = state.revision

    val components: List<ComponentInfo> = remember(editor, slot, revision) {
        runCatching { editor?.components(slot) }.getOrNull().orEmpty()
    }
    val componSize = remember(store, revision) {
        runCatching { store?.componData()?.size }.getOrNull() ?: 0
    }
    val tilingLine = remember(store, revision) {
        runCatching { store?.componData()?.let { ComponCodec.verifyTiling(it).last() } }.getOrNull() ?: ""
    }
    val componPos = remember(editor, slot, revision) {
        runCatching { editor?.componPos(slot) }.getOrNull() ?: -1
    }

    var selected by remember(slot, revision) {
        mutableStateOf(if (components.isEmpty()) -1 else 0)
    }
    var imageRid by remember(slot) { mutableStateOf("0") }

    val current = components.getOrNull(selected)

    Column(modifier.background(AppTheme.colors.surface)) {
        SectionTitle("组件 · compon.dat") {
            SecondaryButton("刷新", enabled = state.ready) { state.reload() }
        }
        HLine()

        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = Sp.s)
        ) {
            KeyValue("槽位", if (slot > 0) "#$slot" else "（无）")
            KeyValue("componPos(+6)", if (componPos >= 0) componPos.toString() else "-1", mono = true)
            KeyValue("compon.dat", "$componSize 字节", mono = true)
            Text(
                tilingLine,
                fontSize = 10.sp,
                color = if (tilingLine.startsWith("tiled exactly")) {
                    AppTheme.colors.success
                } else {
                    AppTheme.colors.warning
                },
                fontFamily = FontFamily.Monospace
            )
            Spacer(Modifier.height(Sp.s))

            if (components.isEmpty()) {
                Text(
                    "当前元素没有组件组（+6 = -1）。点「加 HTML 组件」会在 compon.dat 末尾追加一组。",
                    fontSize = 11.sp,
                    color = AppTheme.colors.textSecondary,
                    lineHeight = 16.sp
                )
            } else {
                for ((idx, c) in components.withIndex()) {
                    ComponentRow(
                        index = idx,
                        info = c,
                        selected = idx == selected,
                        onClick = { selected = idx }
                    )
                }
            }

            Spacer(Modifier.height(Sp.s))
            HLine()
            Spacer(Modifier.height(Sp.s))

            // ── 增删 / 排序 ──
            Text("增删 / 排序", fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                color = AppTheme.colors.textSecondary)
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                SecondaryButton("加 HTML", enabled = state.ready && slot > 0) { state.addHtmlComponent() }
                SecondaryButton("加图片", enabled = state.ready && slot > 0) {
                    state.addImageComponent(imageRid.trim().toIntOrNull() ?: 0)
                }
                SecondaryButton("删除", enabled = current != null) { state.removeComponent(selected) }
            }
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                SecondaryButton("↑ 上移", enabled = current != null && selected > 0) {
                    state.moveComponent(selected, -1).also { if (it) selected -= 1 }
                }
                SecondaryButton("↓ 下移", enabled = current != null && selected < components.size - 1) {
                    state.moveComponent(selected, +1).also { if (it) selected += 1 }
                }
                Text("图片 registryId", fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
                OutlinedTextField(
                    value = imageRid,
                    onValueChange = { imageRid = it.filter { ch -> ch.isDigit() }.take(5) },
                    modifier = Modifier.width(64.dp),
                    singleLine = true,
                    textStyle = TextStyle(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace)
                )
            }

            Spacer(Modifier.height(Sp.s))
            HLine()
            Spacer(Modifier.height(Sp.s))

            // ── 几何 / 显示面 ──
            Text("几何（L / T / W / H，画布 0..10000）", fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold, color = AppTheme.colors.textSecondary)
            GeometryEditor(
                key = "$slot-$selected-$revision",
                info = current,
                onApply = { l, t, w, h -> state.setGeometry(selected, l, t, w, h) }
            )
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                SecondaryButton("问题面 255", enabled = current != null) { state.setDisplayAt(selected, 255) }
                SecondaryButton("答案面 223", enabled = current != null) { state.setDisplayAt(selected, 223) }
            }

            Spacer(Modifier.height(Sp.s))
            Text(
                "加/删组件会改变组长度 → 本实现重建整组并把后面所有元素的 +6 平移；" +
                    "几何与排序不改变组长度 → 原地覆盖。全部变更一次两阶段提交。",
                fontSize = 10.sp,
                color = AppTheme.colors.textDisabled,
                lineHeight = 14.sp
            )
        }
    }
}

@Composable
private fun ComponentRow(index: Int, info: ComponentInfo, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp)
            .background(
                if (selected) AppTheme.colors.selected else AppTheme.colors.surfaceAlt,
                RoundedCornerShape(Rad.s)
            )
            .clickable { onClick() }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SmallPill("#$index", AppTheme.colors.primary)
        Spacer(Modifier.width(6.dp))
        SmallPill(ComponentTypes.nameOf(info.type), AppTheme.colors.concept)
        Spacer(Modifier.width(6.dp))
        Column(Modifier.weight(1f)) {
            Text(
                "rid=${info.registryId}  ${info.width}×${info.height}",
                fontSize = 11.5.sp,
                color = AppTheme.colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                "L${info.left} T${info.top} · 面 ${info.displayAt}",
                fontSize = 10.sp,
                color = AppTheme.colors.textSecondary
            )
        }
    }
}

@Composable
private fun GeometryEditor(
    key: String,
    info: ComponentInfo?,
    onApply: (Int, Int, Int, Int) -> Unit
) {
    var left by remember(key) { mutableStateOf(info?.left?.toString() ?: "") }
    var top by remember(key) { mutableStateOf(info?.top?.toString() ?: "") }
    var width by remember(key) { mutableStateOf(info?.width?.toString() ?: "") }
    var height by remember(key) { mutableStateOf(info?.height?.toString() ?: "") }

    Column {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            GeoField("L", left) { left = it.filter { ch -> ch.isDigit() || ch == '-' }.take(6) }
            GeoField("T", top) { top = it.filter { ch -> ch.isDigit() || ch == '-' }.take(6) }
        }
        Spacer(Modifier.height(4.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            GeoField("W", width) { width = it.filter { ch -> ch.isDigit() || ch == '-' }.take(6) }
            GeoField("H", height) { height = it.filter { ch -> ch.isDigit() || ch == '-' }.take(6) }
        }
        Spacer(Modifier.height(4.dp))
        SecondaryButton(
            "应用几何",
            enabled = info != null && listOf(left, top, width, height).all { it.toIntOrNull() != null }
        ) {
            onApply(
                left.toIntOrNull() ?: 0,
                top.toIntOrNull() ?: 0,
                width.toIntOrNull() ?: 0,
                height.toIntOrNull() ?: 0
            )
        }
    }
}

@Composable
private fun GeoField(label: String, value: String, onChange: (String) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary)
        Spacer(Modifier.width(3.dp))
        OutlinedTextField(
            value = value,
            onValueChange = onChange,
            modifier = Modifier.width(76.dp).heightIn(min = 34.dp),
            singleLine = true,
            textStyle = TextStyle(fontSize = 11.5.sp, fontFamily = FontFamily.Monospace)
        )
    }
}

@file:OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)

package com.supermemo.ui.concept

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.engine.ConceptGraph
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * ═══════════════════════════════════════════════════════════════
 *  概念图（`uConceptMapForm` 的 Compose 版）
 * ═══════════════════════════════════════════════════════════════
 *
 * 纯 Canvas 自绘，不引入任何图形库：
 *   · 节点 = 圆 + 标签（Concept 青色 / Item 紫 / Topic 蓝 / Task 橙）
 *   · 边   = 直线；Link 边带成员文本标签
 *   · 交互 = 拖节点（松手后局部重排）、点击选中、滚轮缩放、拖动平移
 *
 * 坐标系统：世界坐标固定 [ConceptGraph.DEFAULT_WIDTH]×[DEFAULT_HEIGHT]，
 * 屏幕坐标 = `pan + world × zoom`。所有命中测试都在屏幕坐标里做。
 */
@Composable
fun ConceptMapScreen(
    graph: ConceptGraph.Graph,
    selectedSlot: Int? = null,
    onSelect: (Int) -> Unit = {},
    modifier: Modifier = Modifier,
    onRelayout: ((ConceptGraph.Graph) -> Unit)? = null
) {
    val colors = AppTheme.colors
    val tm = rememberTextMeasurer()

    var nodes by remember(graph) { mutableStateOf(graph.nodes) }

    var canvasSize by remember { mutableStateOf(IntSize.Zero) }
    var zoom by remember { mutableStateOf(1f) }
    var pan by remember { mutableStateOf(Offset.Zero) }
    var selected by remember(graph, selectedSlot) { mutableStateOf(selectedSlot ?: 0) }

    fun worldOf(screen: Offset): Offset = Offset((screen.x - pan.x) / zoom, (screen.y - pan.y) / zoom)

    fun screenOf(world: Offset): Offset = Offset(pan.x + world.x * zoom, pan.y + world.y * zoom)

    fun hitTest(screen: Offset): Int {
        var best = 0
        var bestDist = Float.MAX_VALUE
        for (n in nodes) {
            val p = screenOf(Offset(n.x.toFloat(), n.y.toFloat()))
            val d = (screen - p).getDistance()
            val radius = max(14f, 22f * zoom)
            if (d <= radius && d < bestDist) {
                best = n.slot
                bestDist = d
            }
        }
        return best
    }

    fun resetView() {
        val w = canvasSize.width.toFloat()
        val h = canvasSize.height.toFloat()
        if (w <= 0f || h <= 0f) {
            zoom = 1f
            pan = Offset.Zero
            return
        }
        val fit = min(w / ConceptGraph.DEFAULT_WIDTH.toFloat(), h / ConceptGraph.DEFAULT_HEIGHT.toFloat())
        zoom = (fit * 0.86f).coerceIn(0.25f, 2.5f)
        pan = Offset(
            (w - ConceptGraph.DEFAULT_WIDTH.toFloat() * zoom) / 2f,
            (h - ConceptGraph.DEFAULT_HEIGHT.toFloat() * zoom) / 2f
        )
    }

    LaunchedEffect(canvasSize) {
        if (canvasSize.width > 0 && canvasSize.height > 0 && pan == Offset.Zero && zoom == 1f) resetView()
    }

    Column(modifier.fillMaxSize()) {
        // ── 工具条 ──
        Row(
            Modifier.fillMaxWidth().padding(horizontal = Sp.m, vertical = Sp.xs),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Sp.xs)
        ) {
            Text(
                "节点 ${nodes.size} · 边 ${graph.edges.size} · 缩放 ${(zoom * 100).toInt()}%",
                fontSize = 11.sp,
                color = colors.textSecondary
            )
            if (selected > 0) {
                Spacer(Modifier.width(Sp.s))
                Text(
                    "选中 #$selected ${ConceptGraph.shortLabel(nodes.firstOrNull { it.slot == selected }?.label ?: "", 22)}",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.primary
                )
            }
            Spacer(Modifier.weight(1f))
            SecondaryButton("放大", onClick = { zoom = (zoom * 1.2f).coerceAtMost(4f) })
            SecondaryButton("缩小", onClick = { zoom = (zoom / 1.2f).coerceAtLeast(0.2f) })
            SecondaryButton("复位", onClick = { resetView() })
            SecondaryButton(
                "重排",
                onClick = {
                    val fresh = ConceptGraph.layout(graph.nodes, graph.edges)
                    nodes = fresh
                    onRelayout?.invoke(graph.copy(nodes = fresh))
                    resetView()
                }
            )
        }
        HLine()

        Box(Modifier.weight(1f).fillMaxWidth().background(colors.surface)) {
            Canvas(
                Modifier
                    .fillMaxSize()
                    .onSizeChanged { canvasSize = it }
                    // 滚轮缩放（以鼠标位置为中心）
                    .pointerInput(Unit) {
                        awaitPointerEventScope {
                            while (true) {
                                val event = awaitPointerEvent()
                                if (event.type != PointerEventType.Scroll) continue
                                val change = event.changes.firstOrNull() ?: continue
                                val delta = change.scrollDelta.y
                                if (delta == 0f) continue
                                val old = zoom
                                val next = (old * if (delta < 0f) 1.12f else 0.89f)
                                    .coerceIn(0.2f, 4f)
                                if (next != old) {
                                    val pos = change.position
                                    pan = pos - (pos - pan) * (next / old)
                                    zoom = next
                                }
                                change.consume()
                            }
                        }
                    }
                    // 拖节点 / 拖动平移
                    .pointerInput(graph) {
                        var draggingSlot = 0
                        detectDragGestures(
                            onDragStart = { pos ->
                                val hit = hitTest(pos)
                                if (hit > 0) {
                                    draggingSlot = hit
                                    selected = hit
                                    onSelect(hit)
                                } else {
                                    draggingSlot = -1 // 空白处 = 平移
                                }
                            },
                            onDrag = { change, drag ->
                                change.consume()
                                if (draggingSlot > 0) {
                                    val world = worldOf(change.position)
                                    nodes = nodes.map {
                                        if (it.slot == draggingSlot) {
                                            it.copy(
                                                x = world.x.toDouble().coerceIn(0.0, ConceptGraph.DEFAULT_WIDTH),
                                                y = world.y.toDouble().coerceIn(0.0, ConceptGraph.DEFAULT_HEIGHT)
                                            )
                                        } else it
                                    }
                                } else {
                                    pan += drag
                                }
                            },
                            onDragEnd = {
                                if (draggingSlot > 0) {
                                    val n = nodes.firstOrNull { it.slot == draggingSlot }
                                    if (n != null) {
                                        nodes = ConceptGraph.relaxAround(
                                            nodes, graph.edges, draggingSlot, n.x, n.y
                                        )
                                    }
                                }
                                draggingSlot = 0
                            },
                            onDragCancel = { draggingSlot = 0 }
                        )
                    }
                    // 点击选中
                    .pointerInput(graph) {
                        detectTapGestures { pos ->
                            val hit = hitTest(pos)
                            if (hit > 0) {
                                selected = hit
                                onSelect(hit)
                            }
                        }
                    }
            ) {
                // 背景点阵
                val grid = 40f * zoom
                if (grid >= 18f) {
                    val dot = colors.border.copy(alpha = 0.55f)
                    var gx = pan.x % grid
                    while (gx < size.width) {
                        var gy = pan.y % grid
                        while (gy < size.height) {
                            drawCircle(dot, radius = 1.1f, center = Offset(gx, gy))
                            gy += grid
                        }
                        gx += grid
                    }
                }

                // 边
                for (e in graph.edges) {
                    val a = nodes.firstOrNull { it.slot == e.from } ?: continue
                    val b = nodes.firstOrNull { it.slot == e.to } ?: continue
                    val pa = screenOf(Offset(a.x.toFloat(), a.y.toFloat()))
                    val pb = screenOf(Offset(b.x.toFloat(), b.y.toFloat()))
                    val isLink = e.label.isNotEmpty() && e.label != ConceptGraph.EDGE_CONTAINS
                    drawLine(
                        color = if (isLink) colors.concept.copy(alpha = 0.75f)
                        else colors.textDisabled.copy(alpha = 0.55f),
                        start = pa,
                        end = pb,
                        strokeWidth = (if (isLink) 2.0f else 1.4f) * max(0.5f, min(zoom, 1.6f))
                    )
                    if (isLink && e.label.isNotBlank()) {
                        val mid = Offset((pa.x + pb.x) / 2f, (pa.y + pb.y) / 2f)
                        val laid = tm.measure(
                            AnnotatedString(ConceptGraph.shortLabel(e.label, 14)),
                            TextStyle(fontSize = 9.sp, color = colors.concept)
                        )
                        drawText(
                            textLayoutResult = laid,
                            topLeft = Offset(mid.x - laid.size.width / 2f, mid.y - laid.size.height - 2f)
                        )
                    }
                }

                // 节点
                for (n in nodes) {
                    val p = screenOf(Offset(n.x.toFloat(), n.y.toFloat()))
                    val radius = (if (n.isConcept) 26f else 21f) * max(0.55f, min(zoom, 1.8f))
                    val tint = when (n.type) {
                        ElementType.CONCEPT -> colors.concept
                        ElementType.ITEM -> colors.item
                        ElementType.TASK -> colors.task
                        else -> colors.topic
                    }
                    if (n.slot == selected) {
                        drawCircle(colors.primary.copy(alpha = 0.22f), radius + 7f, p)
                        drawCircle(colors.primary, radius + 3f, p, style = Stroke(width = 2.2f))
                    }
                    drawCircle(tint, radius, p)
                    drawCircle(Color.White.copy(alpha = 0.85f), radius - 1.5f, p, style = Stroke(width = 1.2f))
                    // 槽位号（圆心）
                    val slotText = tm.measure(
                        AnnotatedString("#${n.slot}"),
                        TextStyle(
                            fontSize = (10f * max(0.7f, min(zoom, 1.5f))).sp,
                            color = Color.White,
                            fontWeight = FontWeight.Bold
                        )
                    )
                    drawText(
                        textLayoutResult = slotText,
                        topLeft = Offset(p.x - slotText.size.width / 2f, p.y - slotText.size.height / 2f)
                    )
                    // 标签（圆下方）
                    val label = tm.measure(
                        AnnotatedString(ConceptGraph.shortLabel(n.label, 16)),
                        TextStyle(
                            fontSize = (10.5f * max(0.75f, min(zoom, 1.45f))).sp,
                            color = if (n.slot == selected) colors.textPrimary else colors.textSecondary
                        )
                    )
                    drawText(
                        textLayoutResult = label,
                        topLeft = Offset(p.x - label.size.width / 2f, p.y + radius + 3f)
                    )
                }
            }

            // 图例 / 操作说明
            Column(
                Modifier
                    .align(Alignment.TopStart)
                    .padding(Sp.s)
                    .background(colors.surface.copy(alpha = 0.88f), RoundedCornerShape(6.dp))
                    .padding(horizontal = Sp.s, vertical = 5.dp)
            ) {
                LegendRow(colors.concept, "Concept")
                LegendRow(colors.item, "Item")
                LegendRow(colors.topic, "Topic")
                LegendRow(colors.task, "Task")
            }
            Text(
                "滚轮缩放 · 拖空白平移 · 拖节点重排 · 点击选中",
                fontSize = 10.sp,
                color = colors.textDisabled,
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(Sp.s)
                    .background(colors.surface.copy(alpha = 0.88f), RoundedCornerShape(6.dp))
                    .padding(horizontal = Sp.s, vertical = 4.dp)
            )
        }
    }
}

@Composable
private fun LegendRow(color: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(9.dp).height(9.dp).background(color, RoundedCornerShape(999.dp)))
        Spacer(Modifier.width(5.dp))
        Text(label, fontSize = 9.5.sp, color = AppTheme.colors.textSecondary)
    }
    Spacer(Modifier.height(2.dp))
}

/**
 * 右栏 / 独立页面用的概念图面板：从 [AppController] 的当前集合建图，
 * 点节点会切换当前元素。
 */
@Composable
fun ConceptMapPanel(controller: AppController, modifier: Modifier = Modifier) {
    val reader = controller.reader
    val revision = controller.revision
    val graph = remember(reader, revision) {
        reader?.let { runCatching { ConceptGraph.build(it) }.getOrNull() }
    }
    Column(modifier.fillMaxSize()) {
        SectionTitle("概念图")
        HLine()
        if (graph == null || graph.isEmpty) {
            EmptyHint("当前集合没有概念（type=4）节点 —— 概念图为空")
            return@Column
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            ConceptMapScreen(
                graph = graph,
                selectedSlot = controller.currentSlot.takeIf { it > 0 },
                onSelect = { controller.selectSlot(it) },
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

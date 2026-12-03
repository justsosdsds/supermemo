package com.supermemo.engine

import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementType
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ConceptGraph —— 概念图（`uConceptMapForm` 的数据层）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uConceptMapForm` 是一张**力导向图**：节点是概念与概念里的元素，
 * 边是 contents 父子关系 + `Link.*` 注册表里的元素链接。本文件只做两件事：
 *
 * 1. [build]：从 [CollectionReader] 读出节点/边（只读，不写盘）；
 * 2. [layout]：纯 Kotlin 的 Fruchterman-Reingold 简化版布局（无第三方依赖）。
 *
 * ── 节点口径 ──────────────────────────────────────────────────────────────
 *   · 所有活元素里 `+0 type = 4`（Concept）的元素；
 *   · 每个概念元素在 contents 树里的**直接子元素**（概念成员）；
 *   · 若某条 Link 边的一端已在图里，把另一端也补进来（否则链接画不出来）。
 *   EXTEST（2026-12-03）实测：Concept 元素只有 slot 1（`Root: EXTEST`），
 *   contents 直接子元素 = slot 2、7 ⇒ 3 个节点 / 2 条 contents 边；Link 族为空。
 *
 * ── 边口径 ────────────────────────────────────────────────────────────────
 *   · contents 边：概念 → 直接子元素，label = [EDGE_CONTAINS]；
 *   · Link 边：`registry/Link.mem` 活成员链上的元素两两相连，label = 成员文本
 *     （Link 族判活看 `rtxOffset > 0`，不能看 linkType）。
 *     测试/无文件场景可以用 [build] 的 `extraLinkEdges` 注入。
 *
 * ── 布局 ──────────────────────────────────────────────────────────────────
 *   经典 FR：
 *     repulsive  = k² / d       （所有点对）
 *     attractive = d² / k       （每条边）
 *     k = sqrt(可用面积 / 节点数)，温度线性/指数降温，位移被温度截断，
 *     坐标夹在画布内。
 *   迭代后再做一轮「最小间距分离」，保证测试能断言「节点不重叠」。
 *   初始位置用固定种子的伪随机（不是 Math.random），所以同一输入**逐位可复现**。
 *
 *   ⚠ 这是视觉布局，不是原版逐像素复刻：原版的具体力常数/阻尼没有实测数据，
 *     这里的目标是「可读、稳定、不重叠」，不冒充与原版像素一致。
 *
 * 线程：纯函数，不持有状态；可在 UI 线程调用（百节点量级毫秒级）。
 */
object ConceptGraph {

    /** contents 父子边的标签（Link 边用成员文本，不用这个） */
    const val EDGE_CONTAINS = "contents"

    /** 布局默认画布：UI 用法是「世界坐标 900×640，再缩放平移显示」 */
    const val DEFAULT_WIDTH = 900.0
    const val DEFAULT_HEIGHT = 640.0

    /** 两节点最小中心距（约等于 UI 里的 2×节点半径 + 间距） */
    const val DEFAULT_MIN_SEPARATION = 46.0

    /** 图节点。`x/y` 是布局后的世界坐标（像素，原点左上）。 */
    data class GraphNode(
        val slot: Int,
        val label: String,
        val type: Int,
        val x: Double = 0.0,
        val y: Double = 0.0
    ) {
        val isConcept: Boolean get() = type == ElementType.CONCEPT
    }

    /** 图边。`from/to` 是元素槽位。 */
    data class GraphEdge(val from: Int, val to: Int, val label: String = "")

    /** 一张建好的图（节点已布局）。 */
    data class Graph(
        val nodes: List<GraphNode> = emptyList(),
        val edges: List<GraphEdge> = emptyList()
    ) {
        val isEmpty: Boolean get() = nodes.isEmpty()

        fun node(slot: Int): GraphNode? = nodes.firstOrNull { it.slot == slot }

        fun edgeCount(a: Int, b: Int): Int =
            edges.count { (it.from == a && it.to == b) || (it.from == b && it.to == a) }

        /** 与 slot 直接相连的槽位（去重、升序） */
        fun neighbors(slot: Int): List<Int> {
            val out = sortedSetOf<Int>()
            for (e in edges) {
                if (e.from == slot) out.add(e.to)
                if (e.to == slot) out.add(e.from)
            }
            out.remove(slot)
            return out.toList()
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  建图
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 从集合读一张概念图并布局。
     *
     * @param includeLinks 是否读 `registry/Link.*`（无文件时静默按空处理）
     * @param extraLinkEdges 额外注入的 Link 边（测试 / 尚未落盘的编辑）
     * @param width/height 布局画布
     * @param iterations FR 迭代次数（0 = 只做边界整理）
     */
    fun build(
        reader: CollectionReader,
        includeLinks: Boolean = true,
        extraLinkEdges: List<GraphEdge> = emptyList(),
        width: Double = DEFAULT_WIDTH,
        height: Double = DEFAULT_HEIGHT,
        iterations: Int = 160
    ): Graph {
        val live = reader.allSlots().sorted()
        val concepts = ArrayList<Int>()
        val types = HashMap<Int, Int>(live.size * 2)

        for (slot in live) {
            val view = runCatching { reader.element(slot) }.getOrNull() ?: continue
            types[slot] = view.type
            if (view.type == ElementType.CONCEPT) concepts.add(slot)
        }

        // 概念 + 直接成员
        val memberOf = LinkedHashMap<Int, MutableList<Int>>()
        val nodeSlots = LinkedHashSet<Int>()
        for (c in concepts) {
            nodeSlots.add(c)
            val kids = runCatching { reader.childrenOf(c) }.getOrDefault(emptyList())
                .filter { it in types && it != c }
            if (kids.isNotEmpty()) memberOf[c] = kids.toMutableList()
            for (k in kids) nodeSlots.add(k)
        }

        // Link 边：先收集，再把「一端在图里」的另一端补成节点
        val linkEdges = ArrayList<GraphEdge>()
        if (includeLinks) linkEdges.addAll(readLinkEdges(reader))
        linkEdges.addAll(extraLinkEdges)

        val pending = ArrayDeque(linkEdges)
        var guard = 0
        while (pending.isNotEmpty() && guard++ < 100_000) {
            val e = pending.removeFirst()
            if (e.from == e.to) continue
            if (e.from !in types || e.to !in types) continue
            val inFrom = e.from in nodeSlots
            val inTo = e.to in nodeSlots
            if (!inFrom && !inTo) continue
            if (!inFrom) nodeSlots.add(e.from)
            if (!inTo) nodeSlots.add(e.to)
        }

        val nodes = nodeSlots.sorted().map { slot ->
            val title = runCatching { reader.title(slot) }.getOrDefault("").trim()
            GraphNode(
                slot = slot,
                label = title.ifBlank { "#$slot" },
                type = types[slot] ?: ElementType.TOPIC
            )
        }

        val edges = ArrayList<GraphEdge>()
        val seenPairs = HashSet<Long>()
        fun pairKey(a: Int, b: Int): Long {
            val lo = min(a, b).toLong()
            val hi = max(a, b).toLong()
            return (lo shl 32) or (hi and 0xFFFFFFFFL)
        }
        for ((c, kids) in memberOf) {
            for (k in kids) {
                if (seenPairs.add(pairKey(c, k))) edges.add(GraphEdge(c, k, EDGE_CONTAINS))
            }
        }
        for (e in linkEdges) {
            if (e.from == e.to) continue
            if (e.from !in nodeSlots || e.to !in nodeSlots) continue
            if (seenPairs.add(pairKey(e.from, e.to))) edges.add(e.copy())
        }

        val laid = layout(nodes, edges, width = width, height = height, iterations = iterations)
        return Graph(laid, edges)
    }

    /**
     * 读 `registry/Link.*` 的活成员，把每条链上的元素两两连成边。
     * 文件不存在 / 解析失败一律返回空列表（只读路径，绝不抛给 UI）。
     */
    fun readLinkEdges(reader: CollectionReader): List<GraphEdge> {
        val root = reader.root
        if (root.isBlank()) return emptyList()
        return runCatching {
            val snap = RegistrySnapshot.load(java.io.File(root), LinkFormat.FAMILY)
            val out = ArrayList<GraphEdge>()
            for (m in com.supermemo.data.RegCodec.parseMem(snap.memory)) {
                if (!snap.isLive(m.member, useRtxOffset = true)) continue
                val chain = runCatching { snap.chainSlots(m.lstRelated) }.getOrDefault(emptyList())
                if (chain.size < 2) continue
                val label = runCatching { snap.memberText(m.member) }.getOrDefault("")
                for (i in chain.indices) {
                    for (j in i + 1 until chain.size) {
                        val a = chain[i]
                        val b = chain[j]
                        if (a < 1 || b < 1 || a == b) continue
                        out.add(GraphEdge(a, b, label))
                    }
                }
            }
            out
        }.getOrDefault(emptyList())
    }

    // ══════════════════════════════════════════════════════════════════════
    //  力导向布局（Fruchterman-Reingold 简化版）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 对 [nodes] 做 FR 布局。
     *
     * @param initial 已有坐标（可空）；为空时用固定种子的圆环 + 抖动初值
     * @param pinned  固定不动的节点（拖动后「只重排其余节点」用）
     * @param minSeparation 迭代后的最小中心距整理（0 = 关掉）
     * @return 新列表（不修改入参），坐标保证有限且落在 [0,width]×[0,height]
     */
    fun layout(
        nodes: List<GraphNode>,
        edges: List<GraphEdge>,
        width: Double = DEFAULT_WIDTH,
        height: Double = DEFAULT_HEIGHT,
        iterations: Int = 160,
        initial: Map<Int, Pair<Double, Double>> = emptyMap(),
        pinned: Map<Int, Pair<Double, Double>> = emptyMap(),
        minSeparation: Double = DEFAULT_MIN_SEPARATION,
        seed: Long = 19L
    ): List<GraphNode> {
        if (nodes.isEmpty()) return emptyList()
        val w = max(120.0, width)
        val h = max(120.0, height)
        val margin = 34.0
        val n = nodes.size
        val idx = HashMap<Int, Int>(n * 2)
        nodes.forEachIndexed { i, node -> idx[node.slot] = i }

        val xs = DoubleArray(n)
        val ys = DoubleArray(n)
        val rnd = java.util.Random(seed)
        val cx = w / 2.0
        val cy = h / 2.0
        val ring = min(w, h) * 0.32

        for (i in 0 until n) {
            val slot = nodes[i].slot
            val pin = pinned[slot]
            val ini = initial[slot]
            when {
                pin != null -> {
                    xs[i] = pin.first
                    ys[i] = pin.second
                }
                ini != null -> {
                    xs[i] = ini.first
                    ys[i] = ini.second
                }
                n == 1 -> {
                    xs[i] = cx
                    ys[i] = cy
                }
                else -> {
                    val angle = 2.0 * Math.PI * i / n + (rnd.nextDouble() - 0.5) * 0.35
                    val radius = ring * (0.62 + 0.38 * rnd.nextDouble())
                    xs[i] = cx + cos(angle) * radius
                    ys[i] = cy + sin(angle) * radius
                }
            }
            if (pin == null) {
                xs[i] = clamp(xs[i], margin, w - margin)
                ys[i] = clamp(ys[i], margin, h - margin)
            }
        }

        val pairs = ArrayList<IntArray>(edges.size)
        for (e in edges) {
            val a = idx[e.from] ?: continue
            val b = idx[e.to] ?: continue
            if (a == b) continue
            pairs.add(intArrayOf(a, b))
        }

        if (n > 1) {
            val usable = max(1.0, (w - 2 * margin) * (h - 2 * margin))
            val k = sqrt(usable / n)
            var temp = min(w, h) * 0.11
            val iters = iterations.coerceAtLeast(0)
            val dx = DoubleArray(n)
            val dy = DoubleArray(n)

            for (step in 0 until iters) {
                java.util.Arrays.fill(dx, 0.0)
                java.util.Arrays.fill(dy, 0.0)

                // 斥力（所有点对）
                for (i in 0 until n) {
                    for (j in i + 1 until n) {
                        var vx = xs[i] - xs[j]
                        var vy = ys[i] - ys[j]
                        var dist = sqrt(vx * vx + vy * vy)
                        if (dist < 0.01) {
                            val ang = ((i * 37 + j * 61) % 360) * Math.PI / 180.0
                            vx = cos(ang); vy = sin(ang); dist = 0.01
                        }
                        val force = k * k / dist
                        val ux = vx / dist
                        val uy = vy / dist
                        dx[i] += ux * force; dy[i] += uy * force
                        dx[j] -= ux * force; dy[j] -= uy * force
                    }
                }

                // 引力（每条边）
                for (p in pairs) {
                    val i = p[0]; val j = p[1]
                    var vx = xs[i] - xs[j]
                    var vy = ys[i] - ys[j]
                    var dist = sqrt(vx * vx + vy * vy)
                    if (dist < 0.01) {
                        val ang = ((i * 17 + j * 29) % 360) * Math.PI / 180.0
                        vx = cos(ang); vy = sin(ang); dist = 0.01
                    }
                    val force = dist * dist / k
                    val ux = vx / dist
                    val uy = vy / dist
                    dx[i] -= ux * force; dy[i] -= uy * force
                    dx[j] += ux * force; dy[j] += uy * force
                }

                for (i in 0 until n) {
                    val slot = nodes[i].slot
                    if (pinned.containsKey(slot)) continue
                    val len = sqrt(dx[i] * dx[i] + dy[i] * dy[i])
                    if (len > 1e-9) {
                        val capped = min(len, temp)
                        xs[i] = clamp(xs[i] + dx[i] / len * capped, margin, w - margin)
                        ys[i] = clamp(ys[i] + dy[i] / len * capped, margin, h - margin)
                    }
                }
                temp *= 0.955
                if (temp < 0.06) temp = 0.06
            }
        }

        resolveOverlaps(
            xs = xs, ys = ys, pinned = pinned, nodes = nodes,
            width = w, height = h, margin = margin,
            minSeparation = minSeparation
        )

        val out = ArrayList<GraphNode>(n)
        for (i in 0 until n) {
            out.add(
                nodes[i].copy(
                    x = sanitize(xs[i], cx),
                    y = sanitize(ys[i], cy)
                )
            )
        }
        return out
    }

    /**
     * 「拖动后局部重排」：拖着的节点固定在 [x],[y]，其余节点从当前坐标出发
     * 做少量 FR 迭代，再整理间距。返回新列表。
     */
    fun relaxAround(
        nodes: List<GraphNode>,
        edges: List<GraphEdge>,
        draggedSlot: Int,
        x: Double,
        y: Double,
        width: Double = DEFAULT_WIDTH,
        height: Double = DEFAULT_HEIGHT,
        iterations: Int = 40,
        minSeparation: Double = DEFAULT_MIN_SEPARATION
    ): List<GraphNode> {
        if (nodes.isEmpty()) return emptyList()
        val current = nodes.associate { it.slot to (it.x to it.y) }
        val pin = mapOf(draggedSlot to (x to y))
        return layout(
            nodes = nodes,
            edges = edges,
            width = width,
            height = height,
            iterations = iterations,
            initial = current,
            pinned = pin,
            minSeparation = minSeparation
        )
    }

    private fun resolveOverlaps(
        xs: DoubleArray,
        ys: DoubleArray,
        pinned: Map<Int, Pair<Double, Double>>,
        nodes: List<GraphNode>,
        width: Double,
        height: Double,
        margin: Double,
        minSeparation: Double
    ) {
        if (minSeparation <= 0.0 || nodes.size < 2) return
        val n = nodes.size
        var guard = 0
        while (guard++ < 200) {
            var moved = false
            for (i in 0 until n) {
                for (j in i + 1 until n) {
                    val pinI = pinned.containsKey(nodes[i].slot)
                    val pinJ = pinned.containsKey(nodes[j].slot)
                    if (pinI && pinJ) continue
                    var vx = xs[i] - xs[j]
                    var vy = ys[i] - ys[j]
                    var dist = sqrt(vx * vx + vy * vy)
                    if (dist >= minSeparation) continue
                    if (dist < 1e-6) {
                        val ang = ((i * 37 + j * 61) % 360) * Math.PI / 180.0
                        vx = cos(ang); vy = sin(ang); dist = 1e-6
                    }
                    val ux = vx / dist
                    val uy = vy / dist
                    val push = (minSeparation - dist) / 2.0 + 0.5
                    if (!pinI) {
                        xs[i] = clamp(xs[i] + ux * push, margin, width - margin)
                        ys[i] = clamp(ys[i] + uy * push, margin, height - margin)
                    }
                    if (!pinJ) {
                        xs[j] = clamp(xs[j] - ux * push, margin, width - margin)
                        ys[j] = clamp(ys[j] - uy * push, margin, height - margin)
                    }
                    moved = true
                }
            }
            if (!moved) break
        }
    }

    private fun clamp(v: Double, lo: Double, hi: Double): Double = when {
        v.isNaN() -> (lo + hi) / 2.0
        v < lo -> lo
        v > hi -> hi
        else -> v
    }

    private fun sanitize(v: Double, fallback: Double): Double =
        if (v.isNaN() || v.isInfinite()) fallback else v

    // ══════════════════════════════════════════════════════════════════════
    //  小工具（测试 / UI 共用）
    // ══════════════════════════════════════════════════════════════════════

    /** 两节点最小中心距；空图/单点返回 0.0 */
    fun minPairDistance(nodes: List<GraphNode>): Double {
        if (nodes.size < 2) return 0.0
        var best = Double.MAX_VALUE
        for (i in nodes.indices) {
            for (j in i + 1 until nodes.size) {
                val dx = nodes[i].x - nodes[j].x
                val dy = nodes[i].y - nodes[j].y
                val d = sqrt(dx * dx + dy * dy)
                if (d < best) best = d
            }
        }
        return if (best == Double.MAX_VALUE) 0.0 else best
    }

    /** 所有坐标是否有限且落在 [0,width]×[0,height] 内 */
    fun bounded(nodes: List<GraphNode>, width: Double, height: Double): Boolean =
        nodes.all {
            it.x.isFinite() && it.y.isFinite() &&
                it.x >= 0.0 && it.x <= width &&
                it.y >= 0.0 && it.y <= height
        }

    /** 显示用标签：过长时截断（概念名/标题常常是一整段话） */
    fun shortLabel(label: String, maxChars: Int = 18): String {
        val t = label.replace('\r', ' ').replace('\n', ' ').trim()
        if (maxChars <= 1 || t.length <= maxChars) return t
        return t.take(maxChars - 1) + "…"
    }

    /** 给 UI 的「大概画布尺寸是否够用」参考（测试不用） */
    fun fits(nodes: List<GraphNode>, width: Double, height: Double, pad: Double = 0.0): Boolean =
        nodes.all { it.x >= pad && it.x <= width - pad && it.y >= pad && it.y <= height - pad }

    /** 两个槽位是否直接有边（任意方向） */
    fun connected(edges: List<GraphEdge>, a: Int, b: Int): Boolean =
        edges.any { (it.from == a && it.to == b) || (it.from == b && it.to == a) }

    /** 坐标差异（测试对布局确定性用） */
    fun samePositions(a: List<GraphNode>, b: List<GraphNode>, eps: Double = 1e-9): Boolean {
        if (a.size != b.size) return false
        for (i in a.indices) {
            if (a[i].slot != b[i].slot) return false
            if (abs(a[i].x - b[i].x) > eps || abs(a[i].y - b[i].y) > eps) return false
        }
        return true
    }
}

package com.supermemo.ui.extras

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  命中区编辑器（uHitEditor 15h）的纯逻辑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版流程（`uHitEditor.pas` 头部，写得很清楚）：
 *   1) 选编辑模式 **HitTest** 或 **DragMatch**（`ComboBox1.Items` 就这两项）；
 *   2) 在图片上逐点点击围出多边形（右键闭合，至少 3 点）；
 *   3) Copy 把坐标复制到剪贴板；
 *   4) 关窗，到 ScriptEditor 里粘贴；
 *   5) Clone 生成 `HitTest(x1,y1,...)` / `DragMatch(...)` 命令文本。
 *
 * ⚠ **诚实降级**：原版**不写组件参数** —— 它只产出脚本文本，由用户粘到
 * ScriptEditor。组件参数（`compon.dat`）里也没有「热区」字段的证据
 * （uHitEditor.pas 只保存窗口自己的颜色/模式到 settings）。所以这里：
 *   · 编辑、几何、命令文本、面板内复制全部真做；
 *   · **不落盘到元素**（没有格式证据，不编）。
 * 报告里单列为「降级项」。
 */
data class HitPoint(val x: Int, val y: Int) {
    /** 原版 Copy 的格式：`x,y`（空格分隔多点）。 */
    fun text(): String = "$x,$y"
}

enum class HitMode(val command: String) {
    HIT_TEST("HitTest"),
    DRAG_MATCH("DragMatch");

    companion object {
        fun of(text: String): HitMode? =
            entries.firstOrNull { it.command.equals(text.trim(), ignoreCase = true) }
    }
}

/**
 * 编辑中的多边形。
 *
 * 点集、模式、颜色都是可变的（对应窗体控件）；[commandText] / [parseCoordinates]
 * 是纯函数，单测直接覆盖。
 */
class HitAreaModel(
    initial: List<HitPoint> = emptyList(),
    mode: HitMode = HitMode.HIT_TEST,
    color: Int = TColorUtil.RED
) {
    private val pts = ArrayList<HitPoint>(initial)
    var mode: HitMode = mode
    var color: Int = color
    var closed: Boolean = false
        private set

    val points: List<HitPoint> get() = pts.toList()
    val size: Int get() = pts.size
    val canClose: Boolean get() = pts.size >= MIN_POINTS

    /** 加点（原版左键：`SetLength(FPoints, n+1)`）。 */
    fun add(x: Int, y: Int): HitPoint {
        val p = HitPoint(x, y)
        pts += p
        closed = false
        return p
    }

    /** 撤销最后一个点（UI 的 Backspace；原版没有这个按钮，属 UI 便利）。 */
    fun undo(): HitPoint? {
        val p = if (pts.isEmpty()) null else pts.removeAt(pts.lastIndex)
        if (pts.size < MIN_POINTS) closed = false
        return p
    }

    fun clear() {
        pts.clear()
        closed = false
    }

    /**
     * 闭合多边形（原版右键）。少于 3 点拒绝，返回 false。
     */
    fun close(): Boolean {
        if (!canClose) return false
        closed = true
        return true
    }

    /** `HitTest(x1,y1,x2,y2,...)`（Clone 按钮的产物）。 */
    fun commandText(useMode: HitMode = mode): String {
        val coords = pts.joinToString(",") { "${it.x},${it.y}" }
        return "${useMode.command}($coords)"
    }

    /** Copy 按钮的产物：`x1,y1 x2,y2 ...`（空格分隔，与原版一致）。 */
    fun coordinateText(): String = pts.joinToString(" ") { it.text() }

    /** 包围盒（`left, top, right, bottom`，right/bottom 是开区间外沿）。 */
    fun boundingBox(): IntRect? {
        if (pts.isEmpty()) return null
        val left = pts.minOf { it.x }
        val top = pts.minOf { it.y }
        val right = pts.maxOf { it.x }
        val bottom = pts.maxOf { it.y }
        return IntRect(left, top, right, bottom)
    }

    /** 点是否落在多边形内（脚本 `HitTest(x,y)` 的语义就是这个）。 */
    fun contains(x: Int, y: Int): Boolean = HitGeometry.pointInPolygon(pts, x, y)

    companion object {
        const val MIN_POINTS = 3
        const val MAX_POINTS = 512

        /** 纯函数版命令文本（UI 用不可变点列表时调用）。 */
        fun commandText(points: List<HitPoint>, mode: HitMode = HitMode.HIT_TEST): String {
            val coords = points.joinToString(",") { "${it.x},${it.y}" }
            return "${mode.command}($coords)"
        }

        /** 纯函数版 Copy 文本：`x1,y1 x2,y2 ...`。 */
        fun coordinateText(points: List<HitPoint>): String = points.joinToString(" ") { it.text() }

        fun boundingBox(points: List<HitPoint>): IntRect? {
            if (points.isEmpty()) return null
            return IntRect(
                points.minOf { it.x }, points.minOf { it.y },
                points.maxOf { it.x }, points.maxOf { it.y }
            )
        }

        /**
         * 解析剪贴板里的坐标（原版 `ParseCoordinates` 的口径）：
         * 把 `(` `)` `,` `;` 制表/换行都当分隔符，丢掉非整数记号，
         * 要求「至少 4 个数 + 偶数个」，两两成点。
         */
        fun parseCoordinates(text: String): List<HitPoint>? {
            val nums = Regex("""-?\d+""").findAll(text).map { it.value.toIntOrNull() }.toList()
            if (nums.any { it == null }) return null
            val values = nums.filterNotNull()
            if (values.size < 4 || values.size % 2 != 0) return null
            return values.chunked(2).map { HitPoint(it[0], it[1]) }.take(MAX_POINTS)
        }

        /** 从命令文本推断模式（`HitTest(...)` / `DragMatch(...)`）。 */
        fun parseMode(text: String): HitMode? {
            val head = text.trim().substringBefore('(').trim()
            return HitMode.of(head)
        }
    }
}

data class IntRect(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width: Int get() = right - left
    val height: Int get() = bottom - top
    fun contains(x: Int, y: Int): Boolean = x in left..right && y in top..bottom
    fun normalized(maxW: Int, maxH: Int): IntRect =
        IntRect(
            left.coerceIn(0, maxW),
            top.coerceIn(0, maxH),
            right.coerceIn(0, maxW),
            bottom.coerceIn(0, maxH)
        )
}

/** 命中测试几何（纯函数）。 */
object HitGeometry {

    /**
     * 射线法判断点是否在多边形内（边界算内）。点数 < 3 返回 false。
     * 坐标是整数，浮点比较容差只用于边界判定。
     */
    fun pointInPolygon(points: List<HitPoint>, x: Int, y: Int): Boolean {
        if (points.size < 3) return false
        // 边界优先
        for (i in points.indices) {
            val a = points[i]
            val b = points[(i + 1) % points.size]
            if (pointOnSegment(a, b, x, y)) return true
        }
        var inside = false
        var j = points.lastIndex
        for (i in points.indices) {
            val xi = points[i].x
            val yi = points[i].y
            val xj = points[j].x
            val yj = points[j].y
            val intersects = ((yi > y) != (yj > y)) &&
                (x < (xj - xi) * (y - yi).toDouble() / (yj - yi).toDouble() + xi)
            if (intersects) inside = !inside
            j = i
        }
        return inside
    }

    fun pointOnSegment(a: HitPoint, b: HitPoint, px: Int, py: Int): Boolean {
        val cross = (b.x - a.x).toLong() * (py - a.y) - (b.y - a.y).toLong() * (px - a.x)
        if (cross != 0L) return false
        return px in min(a.x, b.x)..max(a.x, b.x) && py in min(a.y, b.y)..max(a.y, b.y)
    }

    /** 点到多边形边的最短距离（给 UI 显示「命中容差」用）。 */
    fun distanceToBoundary(points: List<HitPoint>, x: Int, y: Int): Double {
        if (points.size < 2) return Double.MAX_VALUE
        var best = Double.MAX_VALUE
        for (i in points.indices) {
            val a = points[i]
            val b = points[(i + 1) % points.size]
            best = min(best, distanceToSegment(a, b, x, y))
        }
        return best
    }

    fun distanceToSegment(a: HitPoint, b: HitPoint, px: Int, py: Int): Double {
        val dx = (b.x - a.x).toDouble()
        val dy = (b.y - a.y).toDouble()
        if (dx == 0.0 && dy == 0.0) return Math.hypot((px - a.x).toDouble(), (py - a.y).toDouble())
        val t = (((px - a.x) * dx + (py - a.y) * dy) / (dx * dx + dy * dy)).coerceIn(0.0, 1.0)
        val cx = a.x + t * dx
        val cy = a.y + t * dy
        return Math.hypot(px - cx, py - cy)
    }

    /** 两个整数是否近似相等（边界容差），仅调试/测试用。 */
    fun nearlyEqual(a: Int, b: Int, tolerance: Int = 0): Boolean = abs(a - b) <= tolerance
}

/** 图片按等比缩放居中显示时的变换（视图坐标 ⇄ 图片像素坐标）。 */
data class FitTransform(
    val scale: Float,
    val offsetX: Float,
    val offsetY: Float,
    val drawnWidth: Float,
    val drawnHeight: Float
) {
    fun toImage(x: Float, y: Float, imageW: Int, imageH: Int): HitPoint {
        val ix = ((x - offsetX) / scale).roundToInt().coerceIn(0, (imageW - 1).coerceAtLeast(0))
        val iy = ((y - offsetY) / scale).roundToInt().coerceIn(0, (imageH - 1).coerceAtLeast(0))
        return HitPoint(ix, iy)
    }

    fun toViewX(px: Int): Float = offsetX + px * scale
    fun toViewY(py: Int): Float = offsetY + py * scale
}

/** 等比缩放几何（Compose 的 `ContentScale.Fit` 等价物，纯函数可测）。 */
object HitGeometryFit {
    fun fit(imageW: Int, imageH: Int, viewW: Float, viewH: Float): FitTransform {
        if (imageW <= 0 || imageH <= 0 || viewW <= 0f || viewH <= 0f) {
            return FitTransform(1f, 0f, 0f, viewW.coerceAtLeast(1f), viewH.coerceAtLeast(1f))
        }
        val scale = min(viewW / imageW, viewH / imageH)
        val dw = imageW * scale
        val dh = imageH * scale
        return FitTransform(
            scale = scale,
            offsetX = (viewW - dw) / 2f,
            offsetY = (viewH - dh) / 2f,
            drawnWidth = dw,
            drawnHeight = dh
        )
    }
}

private fun Float.roundToInt(): Int = kotlin.math.round(this).toInt()

/** 热区颜色/模式的持久化键（存本应用设置，原版也是写 settings 而非元素）。 */
object HitEditorPrefs {
    fun load(prefs: ExtrasPrefs): Pair<HitMode, Int> {
        val mode = HitMode.of(prefs.getString("hitEditor.mode", HitMode.HIT_TEST.command))
            ?: HitMode.HIT_TEST
        val color = prefs.getInt("hitEditor.color", TColorUtil.RED)
        return mode to color
    }

    fun save(prefs: ExtrasPrefs, mode: HitMode, color: Int) {
        runCatching {
            prefs.put("hitEditor.mode", mode.command)
            prefs.put("hitEditor.color", color)
            prefs.save()
        }
    }
}

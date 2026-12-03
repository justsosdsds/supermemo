import sys
p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\GeometryTools.kt'
d = open(p, 'rb').read().decode('utf-8')


def rep(a, b):
    global d
    assert a in d, a[:90]
    d = d.replace(a, b, 1)


rep("""object TileEngine {

    data class Box(val left: Int, val top: Int, val width: Int, val height: Int)

    /** 原版默认行列 = ceil(sqrt(n))（两个方向同值） */""",
    """object TileEngine {

    /** 原版默认行列 = ceil(sqrt(n))（两个方向同值） */""")

rep("""    fun tile(
        count: Int,
        rows: Int,
        cols: Int,
        window: Int = 10_000
    ): List<Box> {
        if (count <= 0 || rows < 1 || cols < 1) return emptyList()
        val cellW = window / cols
        val cellH = window / rows
        return (0 until count).map { i ->
            val r = i / cols
            val c = i % cols
            Box(c * cellW, r * cellH, cellW, cellH)
        }
    }""",
    """    fun tile(
        count: Int,
        rows: Int,
        cols: Int,
        window: Int = 10_000
    ): List<AlignEngine.Box> {
        if (count <= 0 || rows < 1 || cols < 1) return emptyList()
        val cellW = window / cols
        val cellH = window / rows
        return (0 until count).map { i ->
            val r = i / cols
            val c = i % cols
            AlignEngine.Box(c * cellW, r * cellH, cellW, cellH)
        }
    }""")

rep("""    data class Box(val left: Int, val top: Int, val width: Int, val height: Int)

    /**
     * 对 [indices] 指定的组件应用改动，其它组件原样返回。
     * @return 新几何 + 实际改动数
     */
    fun apply(boxes: List<Box>, indices: List<Int>, change: Change): Pair<List<Box>, Int> {
        if (boxes.isEmpty() || change.isEmpty) return boxes to 0
        val out = boxes.toMutableList()
        var changed = 0
        for (i in indices) {
            if (i !in out.indices) continue
            val old = out[i]
            val n = Box(""",
    """    /**
     * 对 [indices] 指定的组件应用改动，其它组件原样返回。
     * @return 新几何 + 实际改动数
     */
    fun apply(
        boxes: List<AlignEngine.Box>,
        indices: List<Int>,
        change: Change
    ): Pair<List<AlignEngine.Box>, Int> {
        if (boxes.isEmpty() || change.isEmpty) return boxes to 0
        val out = boxes.toMutableList()
        var changed = 0
        for (i in indices) {
            if (i !in out.indices) continue
            val old = out[i]
            val n = AlignEngine.Box(""")

open(p, 'wb').write(d.encode('utf-8'))
print('done')

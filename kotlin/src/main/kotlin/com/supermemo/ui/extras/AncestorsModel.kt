package com.supermemo.ui.extras

import com.supermemo.core.CollectionReader

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  祖先链（uAncestors 12h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版 `uAncestors.pas` 的真实口径：
 *   · 祖先链来自 `info\contents.dat`（37 字节/条，+1 = parent），
 *     从当前元素按 parent 一路向上走到根（`smnav.AncestorPath`）；
 *   · 列表**从根往下**显示（Pascal 把向上路径倒过来）；
 *   · 每行 = `ordinal · 标题（子树 n 个元素）`；
 *   · 双击 / View branch → 在元素窗口打开那个祖先。
 *
 * 这里用 `CollectionReader` 的 `childrenOf` 反推 parent（不依赖 ContentsBuffer，
 * 因此 FakeCollection 和真实 CollectionStore 都能用），并算出每个祖先的子树大小。
 * 纯 Kotlin，可单测；面包屑的 Compose 绘制在 [AncestorsBar.kt]。
 */
data class AncestorNode(
    val slot: Int,
    val ordinal: Int,
    val title: String,
    /** 直接子元素数 */
    val childCount: Int,
    /** 整个子树的大小（含自己） */
    val subtree: Int,
    val isCurrent: Boolean
) {
    /** Pascal 的 `%d · %s (subtree %d)`，当前元素额外标 `<current>`。 */
    fun label(): String {
        val name = title.ifBlank { "Element #$slot" }
        val cur = if (isCurrent) "   <current>" else ""
        return "$ordinal · $name$cur (subtree $subtree)"
    }
}

object AncestorsModel {

    /** 子树统计上限，防止损坏的 contents 形成环时无限展开。 */
    const val MAX_NODES = 100_000

    /**
     * 从 [rootSlot] 到 [slot] 的祖先链（根在**前**，当前元素在**后**）。
     *
     * @return 空列表 = 拿不到元素 / 元素不在任何以 root 为根的树里
     */
    fun chain(reader: CollectionReader, slot: Int, rootSlot: Int = 1): List<AncestorNode> {
        if (slot < 1) return emptyList()
        val element = runCatching { reader.element(slot) }.getOrNull() ?: return emptyList()

        // 1) 全局 parent 映射（childrenOf 反推；FakeCollection / CollectionStore 通用）
        val parent = HashMap<Int, Int>()
        val children = HashMap<Int, List<Int>>()
        for (s in runCatching { reader.allSlots() }.getOrDefault(emptyList())) {
            val kids = runCatching { reader.childrenOf(s) }.getOrDefault(emptyList())
            children[s] = kids
            for (k in kids) {
                if (k > 0 && k != s) parent.putIfAbsent(k, s)
            }
        }
        if (!children.containsKey(rootSlot)) {
            children[rootSlot] = runCatching { reader.childrenOf(rootSlot) }.getOrDefault(emptyList())
        }

        // 2) 向上走到根；遇到环就停
        val up = ArrayList<Int>()
        val seen = HashSet<Int>()
        var cur = slot
        while (cur > 0 && seen.add(cur)) {
            up += cur
            cur = parent[cur] ?: 0
        }
        if (up.isEmpty()) return emptyList()
        // 3) 倒成「根 → 当前」
        up.reverse()

        return up.map { s ->
            val e = runCatching { reader.element(s) }.getOrNull()
            val kids = children[s] ?: runCatching { reader.childrenOf(s) }.getOrDefault(emptyList())
            AncestorNode(
                slot = s,
                ordinal = e?.ordinal?.toInt() ?: s,
                title = if (e == null) "" else runCatching { reader.title(s) }.getOrDefault(""),
                childCount = kids.size,
                subtree = subtreeSize(reader, s, children),
                isCurrent = s == slot
            )
        }
    }

    /** 子树大小（含自己），带环/规模保护。 */
    fun subtreeSize(
        reader: CollectionReader,
        slot: Int,
        children: Map<Int, List<Int>>? = null
    ): Int {
        val visited = HashSet<Int>()
        val stack = ArrayDeque<Int>()
        stack.addLast(slot)
        var count = 0
        while (stack.isNotEmpty() && count < MAX_NODES) {
            val s = stack.removeLast()
            if (!visited.add(s)) continue
            count++
            val kids = children?.get(s)
                ?: runCatching { reader.childrenOf(s) }.getOrDefault(emptyList())
            for (k in kids) if (k > 0) stack.addLast(k)
        }
        return count
    }

    /** 面包屑的一行文字：`标题 > 标题 > …`（过长时 UI 自行省略）。 */
    fun breadcrumb(nodes: List<AncestorNode>): String =
        nodes.joinToString(" › ") { it.title.ifBlank { "Element #${it.slot}" } }

    /** 根 → 当前之间的中间祖先（不含根、不含当前），给「只显示中间层」的紧凑模式用。 */
    fun middle(nodes: List<AncestorNode>): List<AncestorNode> =
        if (nodes.size <= 2) emptyList() else nodes.subList(1, nodes.size - 1)

    /** 找到指定槽位在链里的下标（点击跳转时定位）。 */
    fun indexOf(nodes: List<AncestorNode>, slot: Int): Int =
        nodes.indexOfFirst { it.slot == slot }
}

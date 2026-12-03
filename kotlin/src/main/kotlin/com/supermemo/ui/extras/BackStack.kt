package com.supermemo.ui.extras

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  返回历史（uBack 8h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ⚠ 诚实说明：`uBack.pas` 在本工程里是一个**只剩一个 TImage 的空窗体**
 * （25 行，没有任何处理函数，也没有引用任何历史栈）。也就是说原版
 * 「后退按钮位图」的**行为代码不在这个单元里**（8 个处理器是 .lfm 事件
 * 统计，复刻版没有实现）。所以本类是按任务书要求实现的**导航语义**，
 * 不是 Pascal 代码的转译：
 *
 *   · [push] 访问新位置：当前槽位入后退栈、前进栈清空；
 *   · [back] 后退：后退栈弹出 → 前进栈压入当前；
 *   · [forward] 前进：前进栈弹出 → 后退栈压入当前；
 *   · 同一槽位重复 [push] 视为「刷新」，不产生历史；
 *   · 容量上限（默认 100）满了丢最旧的一条。
 *
 * 纯 Kotlin、无 Compose 依赖，逻辑可单测。
 */
class BackStack(
    initial: Int = 0,
    private val capacity: Int = 100
) {
    private val back = ArrayDeque<Int>()
    private val forward = ArrayDeque<Int>()

    var current: Int = initial
        private set

    val canGoBack: Boolean get() = back.isNotEmpty()
    val canGoForward: Boolean get() = forward.isNotEmpty()
    val backDepth: Int get() = back.size
    val forwardDepth: Int get() = forward.size

    /** 访问 [target]。同槽位不记历史；返回 true = 历史变了。 */
    fun push(target: Int): Boolean {
        if (target == current) return false
        back.addLast(current)
        while (back.size > capacity) back.removeFirst()
        forward.clear()
        current = target
        return true
    }

    /** 后退一步；没有历史返回 null。 */
    fun back(): Int? {
        val prev = back.removeLastOrNull() ?: return null
        forward.addLast(current)
        while (forward.size > capacity) forward.removeFirst()
        current = prev
        return current
    }

    /** 前进一步；没有前进历史返回 null。 */
    fun forward(): Int? {
        val next = forward.removeLastOrNull() ?: return null
        back.addLast(current)
        while (back.size > capacity) back.removeFirst()
        current = next
        return current
    }

    /** 直接跳（不记历史）—— 给「从 Contents 打开同一元素」这类外部跳转用。 */
    fun reset(target: Int) {
        back.clear()
        forward.clear()
        current = target
    }

    /** 后退历史（最旧 → 最近，不含当前）。 */
    fun backHistory(): List<Int> = back.toList()

    /** 前进历史（下一个 → 最远，不含当前）。 */
    fun forwardHistory(): List<Int> = forward.reversed().toList()

    /** 完整访问序列（历史 + 当前），给 UI 的工具提示用。 */
    fun trail(): List<Int> = back.toList() + current
}

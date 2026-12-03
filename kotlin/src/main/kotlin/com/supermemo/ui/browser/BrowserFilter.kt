package com.supermemo.ui.browser

import com.supermemo.core.ElementType
import com.supermemo.core.ElementView

/**
 * 元素浏览器筛选（对应原版 Browser 的「All / Topics / Items / Memorized /
 * Not memorized / Outstanding」几档）。
 *
 * 判据全部来自元素快照，不额外读盘：
 *   · Topic / Item  → `+0` 类型
 *   · 已记           → reps > 0 或 interval > 0（记忆过）
 *   · 未记           → reps = 0 且 interval = 0
 *   · 到期           → 由调用方传入的「今天到期」集合决定（= `dueSlots`）
 */
enum class BrowserFilter(val label: String) {
    ALL("全部"),
    TOPIC("Topic"),
    ITEM("Item"),
    MEMORIZED("已记"),
    UNMEMORIZED("未记"),
    DUE("到期");

    fun matches(element: ElementView, isDue: Boolean): Boolean = when (this) {
        ALL -> true
        TOPIC -> element.type == ElementType.TOPIC
        ITEM -> element.type == ElementType.ITEM
        MEMORIZED -> element.reps > 0 || element.interval > 0
        UNMEMORIZED -> element.reps == 0 && element.interval == 0
        DUE -> isDue
    }

    companion object {
        val choices: List<BrowserFilter> = values().toList()
    }
}

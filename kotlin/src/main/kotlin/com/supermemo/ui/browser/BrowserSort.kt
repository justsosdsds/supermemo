package com.supermemo.ui.browser

import com.supermemo.core.ElementView

/**
 * 元素浏览器排序（对应原版 Browser 的 Slot / Title / Reps / Interval /
 * Next repetition / Priority 六种排序）。
 *
 * `priority` 用 `priority.sub` 里的位置（1 = 队首）；不在队列里的元素排在最后。
 */
enum class BrowserSort(val label: String) {
    SLOT("槽位"),
    TITLE("标题"),
    REPS("reps"),
    INTERVAL("间隔"),
    NEXT_REP("下次复习"),
    PRIORITY("优先级");

    fun comparator(priorityOf: (Int) -> Int): Comparator<ElementView> = when (this) {
        SLOT -> compareBy { it.slot }
        TITLE -> Comparator { a, b ->
            val x = a.title.lowercase()
            val y = b.title.lowercase()
            if (x != y) x.compareTo(y) else a.slot.compareTo(b.slot)
        }

        REPS -> compareBy { it.reps }
        INTERVAL -> compareBy { it.interval }
        NEXT_REP -> compareBy { it.nextRep }
        PRIORITY -> Comparator { a, b ->
            val pa = priorityOf(a.slot)
            val pb = priorityOf(b.slot)
            if (pa != pb) pa.compareTo(pb) else a.slot.compareTo(b.slot)
        }
    }

    companion object {
        val choices: List<BrowserSort> = values().toList()
    }
}

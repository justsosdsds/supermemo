package com.supermemo.ui.browser

import androidx.compose.runtime.mutableStateOf
import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementView

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  浏览器共享筛选状态（功能组 4）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原来 [BrowserScreen] 把筛选/排序状态放在自己的 `remember` 里，查找对话框
 * 拿不到「浏览器当前筛出来的是哪些元素」，只能重算一份。这里抽成共享状态：
 *
 *   · [BrowserScreen]      绑到 [filterState] / [sortState] / … （同一份状态）
 *   · `FindDialog`         范围选「浏览器筛选结果」时用 [filteredSlots]
 *   · `VisualBrowser`      顶部筛选/排序也绑同一份，切视图不丢筛选
 *
 * 只保留 4 个字段，不引入任何新数据源；排序/筛选算法仍然在
 * [BrowserFilter] / [BrowserSort] 里（**不重写**）。
 */
object BrowserState {

    val filterState = mutableStateOf(BrowserFilter.ALL)
    val sortState = mutableStateOf(BrowserSort.SLOT)
    val descendingState = mutableStateOf(false)
    val queryState = mutableStateOf("")

    /** 非 Compose 代码（引擎/测试/查找对话框）用的便捷读写 */
    var filter: BrowserFilter
        get() = filterState.value
        set(value) {
            filterState.value = value
        }

    var sort: BrowserSort
        get() = sortState.value
        set(value) {
            sortState.value = value
        }

    var descending: Boolean
        get() = descendingState.value
        set(value) {
            descendingState.value = value
        }

    var query: String
        get() = queryState.value
        set(value) {
            queryState.value = value
        }

    /** 清掉标题过滤（不影响筛选档位） */
    fun clearQuery() {
        queryState.value = ""
    }

    /** 当前筛出来的元素（未排序；调用方自己挑 [sort] 与方向） */
    fun filteredElements(reader: CollectionReader?, dueSlots: Set<Int>): List<ElementView> {
        val r = reader ?: return emptyList()
        val f = filter
        val q = query.trim()
        val out = ArrayList<ElementView>()
        for (slot in runCatching { r.allSlots() }.getOrDefault(emptyList())) {
            val view = runCatching { r.element(slot) }.getOrNull() ?: continue
            if (!f.matches(view, slot in dueSlots)) continue
            if (q.isNotEmpty() &&
                !view.title.contains(q, ignoreCase = true) &&
                slot.toString() != q
            ) continue
            out.add(view)
        }
        return out
    }

    /** 当前筛出来的槽位（查找对话框「浏览器筛选结果」范围用） */
    fun filteredSlots(reader: CollectionReader?, dueSlots: Set<Int>): List<Int> =
        filteredElements(reader, dueSlots).map { it.slot }
}

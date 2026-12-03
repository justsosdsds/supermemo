package com.supermemo.reader

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  编辑落盘策略（N 模块 · 阅读器所见即所得）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 纯逻辑、可单测：不依赖 Compose / 磁盘 / 时钟真实值（时钟可注入）。
 *
 * 三条硬规则（对应任务书与需求）：
 *   1. **400ms 防抖**：连续输入只在最后一次输入后静默 [debounceMs] 才落盘。
 *   2. **IME 组合期间不落盘**：`value.composition != null` 期间的中间串（拼音/候选）
 *      绝不写盘；组合结束时重新开始计时。这条比「防抖」更硬：手动保存也不写。
 *   3. **手动保存**：Ctrl+S 立即落盘（同样受组合态约束）。
 *
 * 典型用法（UI）：
 * ```
 * val sched = EditScheduler()
 * TextField(onValueChange = { v ->
 *     sched.onInput(composingNow = v.composition != null)
 *     if (v.composition == null) model.apply(v.text)
 * })
 * LaunchedEffect(tick) { if (sched.consumeDue()) save() }
 * ```
 */
class EditScheduler(
    val debounceMs: Long = 400L,
    private val clock: () -> Long = { System.nanoTime() / 1_000_000L }
) {
    private var lastInputAt: Long = -1L
    private var dirty: Boolean = false

    /** 是否处于 IME 组合态（组合期间绝不落盘）。 */
    var composing: Boolean = false
        private set

    /** 成功落盘的次数（UI/测试都可断言）。 */
    var savedCount: Int = 0
        private set

    /** 最近一次落盘的正文（调试用；null = 还没落过盘）。 */
    var lastSaved: String? = null
        private set

    val isDirty: Boolean get() = dirty
    val hasPendingInput: Boolean get() = lastInputAt >= 0L

    /**
     * 一次编辑输入。
     * @param composingNow 输入法此刻是否在组合态（`TextFieldValue.composition != null`）
     */
    fun onInput(composingNow: Boolean) {
        dirty = true
        composing = composingNow
        lastInputAt = clock()
    }

    /**
     * 组合态变化（输入法开/关组合）。
     * 组合结束时重新起算防抖，避免「停手 1 秒后才上屏」中间串被提前写盘。
     */
    fun onComposition(active: Boolean) {
        if (active == composing) return
        composing = active
        if (!active && dirty) lastInputAt = clock()
    }

    /** 到点了吗？（组合态 / 没有待保存内容 → false） */
    fun due(now: Long = clock()): Boolean {
        if (!dirty || composing) return false
        if (lastInputAt < 0L) return false
        return now - lastInputAt >= debounceMs
    }

    /**
     * 到点则消费一次（返回 true = 调用方应落盘）。
     * 只有真正到点才清脏，否则保持待保存。
     */
    fun consumeDue(now: Long = clock()): Boolean {
        if (!due(now)) return false
        dirty = false
        lastInputAt = -1L
        savedCount++
        return true
    }

    /**
     * 手动保存（Ctrl+S）：忽略防抖，但**不**忽略组合态。
     * @return true = 应立刻落盘；false = 没东西可存，或正处于 IME 组合态
     */
    fun requestManualSave(): Boolean {
        if (!dirty || composing) return false
        dirty = false
        lastInputAt = -1L
        savedCount++
        return true
    }

    /** 落盘成功后记录正文（[consumeDue]/[requestManualSave] 之后的通常调用）。 */
    fun markSaved(body: String) {
        lastSaved = body
    }

    /** 清掉待保存状态（例如打开另一个元素）。 */
    fun reset() {
        dirty = false
        composing = false
        lastInputAt = -1L
    }
}

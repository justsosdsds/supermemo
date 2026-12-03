package com.supermemo.ui

import com.supermemo.core.CollectionReader
import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.LearnResult
import com.supermemo.core.LearningEngine
import com.supermemo.core.QueueStats
import com.supermemo.core.TreeNode

// ═══════════════════════════════════════════════════════════════
//  临时空实现（A / B 模块完成后由真实实现替换）
//
//  原则：拿不到真实数据就如实说「未打开集合 / 未接入」，
//  绝不用假数据填充界面。所有空实现都不产生任何副作用。
// ═══════════════════════════════════════════════════════════════

/** 没打开集合时使用。loaded 恒为 false，UI 据此显示欢迎页。 */
object NullReader : CollectionReader {
    override val root: String = ""
    override val loaded: Boolean = false

    override fun load(): Boolean = false
    override fun element(slot: Int): ElementView? = null
    override fun allSlots(): List<Int> = emptyList()
    override fun buildTree(rootSlot: Int): TreeNode =
        TreeNode(0, "未打开集合", ElementType.TOPIC, 0, emptyList())

    override fun childrenOf(slot: Int): List<Int> = emptyList()
    override fun title(slot: Int): String = ""
    override fun body(slot: Int): String = ""
    override fun dueSlots(dayNumber: Int): List<Int> = emptyList()
    override fun queue(): List<Int> = emptyList()
    override fun dayZero(): Double = 0.0
    override fun todayDayIndex(): Int = 0
    override fun stats(): QueueStats = QueueStats(0, 0, 0, 0, 0, 0)
}

/**
 * 学习引擎未接入时的实现。每个操作都返回 ok=false 并把「未接入」交给状态栏，
 * 这样按钮的 onClick 依然真的调用了接口方法，只是没有副作用。
 */
object NullEngine : LearningEngine {
    private fun notWired(slot: Int) =
        LearnResult(false, slot, "学习引擎未接入（等待 B 模块 DefaultLearningEngine）")

    override fun nextRepetition(slot: Int): LearnResult = notWired(slot)
    override fun gradeItem(slot: Int, grade: Int): LearnResult = notWired(slot)
    override fun doneTopic(slot: Int): LearnResult = notWired(slot)
    override fun remember(slot: Int, intervalDays: Int): LearnResult = notWired(slot)
    override fun reschedule(slot: Int, intervalDays: Int): LearnResult = notWired(slot)
    override fun queue(slot: Int): LearnResult = notWired(slot)
    override fun extract(slot: Int, startOffset: Int, endOffset: Int): LearnResult = notWired(slot)
    override fun cloze(slot: Int, startOffset: Int, endOffset: Int): LearnResult = notWired(slot)
}

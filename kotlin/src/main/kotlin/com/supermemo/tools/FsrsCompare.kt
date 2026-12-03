package com.supermemo.tools

import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsParams
import com.supermemo.engine.FsrsEngineImpl
import com.supermemo.engine.Scheduler

/**
 * 原版 SM 公式 vs FSRS-6 的间隔对照。
 *
 * 用途：证明「第一层已换成 FSRS」不是说法，而是可量化的差异 ——
 * 同一张新卡、同一个评分序列，两套算法给出的间隔完全不同。
 *
 * 用法：
 *   java -cp <cp> com.supermemo.tools.FsrsCompare
 */
object FsrsCompare {

    /** 评分序列用原版 5 分制：1 Bad / 2 Fail / 3 Pass / 4 Good / 5 Bright */
    private val SEQUENCES = listOf(
        "全对（4,4,4,4,4）" to listOf(4, 4, 4, 4, 4),
        "先难后易（3,3,4,4,5）" to listOf(3, 3, 4, 4, 5),
        "中间失手（4,4,2,4,4）" to listOf(4, 4, 2, 4, 4),
        "一路 Bright（5,5,5,5,5）" to listOf(5, 5, 5, 5, 5),
        "一路 Bad（1,1,1,1,1）" to listOf(1, 1, 1, 1, 1)
    )

    /** 原版 5 分制 → FSRS 4 分制 */
    private fun toFsrsGrade(sm: Int): Int = when (sm) {
        1, 2 -> 1      // Bad / Fail → Again
        3 -> 2         // Pass → Hard
        4 -> 3         // Good → Good
        else -> 4      // Bright → Easy
    }

    /** 原版 SM：AF 递推 + ceil(old × AF)；每轮按算出的间隔推进天数 */
    private fun smRun(grades: List<Int>): List<Int> {
        var af = 3.92
        var interval = 1
        val out = ArrayList<Int>()
        for (g in grades) {
            val rep = Scheduler.itemRepeat(interval, af, g)
            interval = rep.newInterval
            af = rep.newAF
            out.add(interval)
        }
        return out
    }

    /**
     * FSRS：S/D/R 三状态 + 目标保留率反推。
     *
     * 天数推进：每次复习按「上一次定的间隔」前进，这样调度器看到的
     * elapsed 是真实的，R_before 才有意义（不是恒 1.0）。
     */
    private fun fsrsRun(grades: List<Int>, retention: Double = 0.9): List<Int> {
        val engine = FsrsEngineImpl(FsrsParams.DEFAULT, retention)
        var today = 0
        var card: FsrsCard? = null
        val out = ArrayList<Int>()
        for (sm in grades) {
            val g = toFsrsGrade(sm)
            if (card == null) {
                card = engine.initialCard(1, g, today)
                // 新卡首次学习后，间隔就是「按 S0 反推」
                val iv = engine.intervalForRetention(card.stability, retention)
                out.add(iv)
                today += iv
                // 把 lastReviewDay 更新成「这次复习那天」以便下次算 elapsed
                card = card.copy(lastReviewDay = today - iv)
            } else {
                today += 0                       // 到期这天复习
                val r = engine.review(card!!, g, today)
                card = r.card
                out.add(r.intervalDays)
                today += r.intervalDays
            }
        }
        return out
    }

    @JvmStatic
    fun main(args: Array<String>) {
        println("════════════ 原版 SM 公式 vs FSRS-6 间隔对照 ════════════")
        println("  起点：新 Item，AF=3.92（原版默认 AF）")
        println("  FSRS：w[0..20] 用官方默认参数，目标保留率 90%")
        println()

        for ((name, seq) in SEQUENCES) {
            println("── $name ──")
            println("  评分（原版 5 分制）: ${seq.joinToString(", ")}")
            println("  评分（FSRS 4 分制）: ${seq.map { toFsrsGrade(it) }.joinToString(", ")}")
            println("  原版 SM 间隔(天)  : ${smRun(seq).joinToString(", ")}")
            println("  FSRS   间隔(天)  : ${fsrsRun(seq).joinToString(", ")}")
            println()
        }

        println("════════ 目标保留率对 FSRS 间隔的影响（全对 6 次）════════")
        val seq = listOf(4, 4, 4, 4, 4, 4)
        for (r in listOf(0.70, 0.80, 0.85, 0.90, 0.95, 0.98)) {
            println("  目标保留率 ${"%3.0f".format(r * 100)}%  →  ${fsrsRun(seq, r).joinToString(", ")}")
        }
        println()
        println("  （保留率越高 → 间隔越短 → 复习越频繁 → 记得越牢）")
        println()

        println("════════ 可提取性轨迹（FSRS，第 4 次故意给 Again）════════")
        val engine = FsrsEngineImpl(FsrsParams.DEFAULT, 0.9)
        var card = engine.initialCard(1, 3, 0)
        var today = 0
        val firstIv = engine.intervalForRetention(card.stability)
        println("  第 1 次 首次学习: S=${"%.2f".format(card.stability)} " +
            "D=${"%.2f".format(card.difficulty)}  → 间隔 $firstIv 天")
        today += firstIv
        card = card.copy(lastReviewDay = today - firstIv)
        for (i in 2..6) {
            val g = if (i == 4) 1 else 3
            val r = engine.review(card, g, today)
            card = r.card
            today += r.intervalDays
            println(
                "  第 %d 次 FSRS=%d: R_before=${"%.3f".format(r.retrievabilityBefore)}".format(i, g) +
                    " → S=${"%.2f".format(card.stability)}" +
                    " D=${"%.2f".format(card.difficulty)}" +
                    " → 间隔 ${r.intervalDays} 天" +
                    (if (r.lapsed) "   ← 遗忘，S 掉到 ${"%.2f".format(card.stability)}" else "")
            )
        }
    }
}

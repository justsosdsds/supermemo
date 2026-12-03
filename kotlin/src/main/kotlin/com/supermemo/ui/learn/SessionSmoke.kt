package com.supermemo.ui.learn

import com.supermemo.core.CollectionWriter
import com.supermemo.engine.Clozer
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultLearningEngine
import com.supermemo.engine.Extractor
import com.supermemo.engine.putQueueOrder

/**
 * ═══════════════════════════════════════════════════════════════
 *  开发 / 截图辅助：在一份集合**副本**上造一张「本移植单正文形态」的 Cloze Item
 *
 *  为什么需要：EXTEST 自带的 Cloze Item 是原版双组件形态（Q 组件 + A 组件），
 *  CollectionReader 只能读到第一个 HTML 组件，所以 Q/A 会退化成同一段正文。
 *  用本移植的 Clozer 新建的 Item 才是单正文形态
 *  （`<SPAN class=cloze>[...]</SPAN><SPAN class=clozed>词</SPAN>`），
 *  正好用来演示「答案面只有那个词」。
 *
 *  另外它把新 Item 用 TxScope2 的 putQueueOrder 放到 priority.sub 队首，
 *  这样学习会话预览第一张卡就是它。
 *
 *  用法（只对副本运行；会真的写集合）：
 *  ```
 *  java -cp <runtime classpath> com.supermemo.ui.learn.SessionSmokeKt <collection> [parentSlot]
 *  ```
 *  默认 parentSlot = 2（EXTEST 的 "AAA first paragraph / BBB second paragraph / ..."）。
 * ═══════════════════════════════════════════════════════════════
 */
object SessionSmoke {

    private const val DEFAULT_PARENT = 2
    private const val WORD = "second"

    @JvmStatic
    fun main(args: Array<String>) {
        val root = args.firstOrNull()?.trim()
        if (root.isNullOrEmpty()) {
            println("usage: SessionSmokeKt <collection-copy> [parentSlot]")
            return
        }
        val parent = args.getOrNull(1)?.toIntOrNull() ?: DEFAULT_PARENT

        val store = CollectionStore.open(root)
        if (store == null) {
            println("cannot open collection: $root")
            return
        }
        val engine = DefaultLearningEngine(store)

        val body = store.body(parent)
        val plain = Extractor.stripTags(body)
        val at = plain.indexOf(WORD)
        if (at < 0) {
            println("no '$WORD' in slot $parent body: ${plain.take(100)}")
            return
        }
        val start = plain.codePointCount(0, at)
        val end = start + WORD.codePointCount(0, WORD.length)

        val result = engine.cloze(parent, start, end)
        println(result.message)
        if (!result.ok) return

        val newSlot = result.newSlot
        // 事务块的 receiver 是 TxScope（没有 queue()），先读当前队列再写回
        val currentQueue = store.queue()
        val firstDay = store.dayZero()
        val writer: CollectionWriter = store
        writer.transaction {
            // 真实 createElement 写的是「state=1 / reps=1 / interval=1 / 上次=now」，
            // 也就是明天才到期。纯为预览/截图，把示例卡的「上次复习」挪到集合首日，
            // 让它今天就在会话里出现（只对副本做）。
            putSchedule(
                slot = newSlot,
                reps = 1,
                interval = 1,
                af = Clozer.CLOZE_AF,
                ratio = 1.0,
                lastRep = firstDay,
                lastHistoryRow = 0
            )
            val ids = currentQueue.toMutableList()
            ids.remove(newSlot)
            ids.add(0, newSlot)
            putQueueOrder(ids)
        }

        val itemBody = store.body(newSlot)
        println("sample cloze item = slot $newSlot (queue head)")
        println("  body        = $itemBody")
        println("  question    = ${Clozer.questionViewOf(itemBody)}")
        println("  answerWord  = ${Clozer.clozeWordOf(itemBody)}")
        println("  queue       = ${store.queue()}")
    }
}

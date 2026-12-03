package com.supermemo.tools

import com.supermemo.core.*
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultLearningEngine
import com.supermemo.engine.Scheduler
import com.supermemo.engine.Extractor
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/**
 * 端到端验证：在 EXTEST 副本上跑完 5 个核心流程，并与 Pascal 侧结论对照。
 *
 * 用法（在 kotlin/ 下）：
 *   java -cp "build\classes\kotlin\main;<jars>" com.supermemo.tools.E2eVerifyKt <集合路径>
 *
 * 为什么单独写：GUI 截图只能证明「点了有反应」，这个程序直接调引擎、直读文件字节，
 * 给出可核对的数字，并且用 Pascal 侧公式独立复算一遍做交叉验证。
 */
object E2eVerify {

    private var pass = 0
    private var fail = 0

    private fun check(name: String, ok: Boolean, detail: String = "") {
        if (ok) { pass++; println("  PASS  $name${if (detail.isEmpty()) "" else "  [$detail]"}") }
        else { fail++; println("  FAIL  $name${if (detail.isEmpty()) "" else "  [$detail]"}") }
    }

    private fun checkEq(name: String, expected: Any?, actual: Any?) =
        check(name, expected == actual, "expected=$expected actual=$actual")

    private fun u16(b: ByteArray, off: Int): Int =
        ByteBuffer.wrap(b, off, 2).order(ByteOrder.LITTLE_ENDIAN).short.toInt() and 0xFFFF

    private fun i32(b: ByteArray, off: Int): Int =
        ByteBuffer.wrap(b, off, 4).order(ByteOrder.LITTLE_ENDIAN).int

    @JvmStatic
    fun main(args: Array<String>) {
        if (args.isEmpty()) {
            println("usage: E2eVerifyKt <collectionPath>")
            return
        }
        val root = args[0]
        println("════════ SuperMemo Kotlin 端到端验证 ════════")
        println("  集合: $root")
        println()

        val infoPath = File(root, "info/ElementInfo.dat").absolutePath

        // ══ 流程 1：读集合 ══════════════════════════════════════
        println("── 流程 1：读取集合 ──")
        val store = CollectionStore(root)
        check("load() 成功", store.load())
        val slots = store.allSlots()
        checkEq("活元素数量", 11, slots.size)
        val dayZero = store.dayZero()
        check("dayZero > 0", dayZero > 0.0, "got=$dayZero")
        val todayIdx = store.todayDayIndex()
        check("todayDayIndex ≥ 0", todayIdx >= 0, "got=$todayIdx")
        println()

        // ══ 流程 2：知识树 ══════════════════════════════════════
        println("── 流程 2：知识树 ──")
        val tree = store.buildTree()
        checkEq("树根槽位", 1, tree.slot)
        check("根有子元素", tree.children.isNotEmpty(), "children=${tree.children.size}")
        val children = store.childrenOf(1)
        checkEq("childrenOf(1) 与树一致", tree.children.size, children.size)
        println()

        // ══ 流程 3：读正文 ══════════════════════════════════════
        println("── 流程 3：读取元素正文 ──")
        var bodySlot = 0
        var body = ""
        for (s in slots) {
            val b = store.body(s)
            if (b.isNotBlank()) { bodySlot = s; body = b; break }
        }
        check("找到有正文的元素", bodySlot > 0, "slot=$bodySlot")
        check("正文非空", body.isNotBlank(), "htmlLen=${body.length}")
        val title = store.title(bodySlot)
        check("标题非空", title.isNotBlank(), title.take(40))
        val plain = Extractor.stripTags(body)
        check("正文纯文本非空", plain.isNotBlank(), "plainLen=${plain.length}")
        println()

        // ══ 流程 4：Next repetition ═════════════════════════════
        println("── 流程 4：Next repetition ──")
        val before = store.element(bodySlot)!!
        val bytesAll = File(infoPath).readBytes()
        val recBefore = bytesAll.copyOfRange((bodySlot - 1) * 118, bodySlot * 118)

        val oldIv = before.interval.coerceAtLeast(1)
        val expectIv = Scheduler.topicNominalInterval(oldIv, before.af)
        val expectAf = Scheduler.topicNextAF(before.af, expectIv.toDouble() / oldIv)
        println("    起点: interval=${before.interval} af=${"%.6f".format(before.af)} reps=${before.reps}")
        println("    公式: interval=$expectIv af=${"%.9f".format(expectAf)}")

        val engine = DefaultLearningEngine(store)
        val r = engine.nextRepetition(bodySlot)
        check("nextRepetition ok", r.ok, r.message.take(70))
        checkEq("引擎 newInterval == 公式", expectIv, r.newInterval)
        check("引擎 newAF == 公式", abs(expectAf - r.newAF) < 1e-9,
            "exp=${"%.9f".format(expectAf)} act=${"%.9f".format(r.newAF)}")

        // 直读字节：真的写盘了吗
        val bytesAfter = File(infoPath).readBytes()
        val recAfter = bytesAfter.copyOfRange((bodySlot - 1) * 118, bodySlot * 118)
        check("ElementInfo.dat 确实变了", !recBefore.contentEquals(recAfter))
        checkEq("+16 interval 写盘", expectIv, u16(recAfter, 16))
        checkEq("+12 reps 递增", before.reps + 1, u16(recAfter, 12))

        // repetitions.dat 同步
        val repsFile = File(root, "info/repetitions.dat")
        if (repsFile.exists()) {
            val v = i32(repsFile.readBytes(), (bodySlot - 1) * 4)
            // 两套日号约定别混：
            //   todayDayIndex() 是 **0 基**（与 workload.dat 一致）
            //   元素 +18 / 历史 / repetitions.dat 用的是 **1 基**
            // Pascal: `v := DerivedRepetitionDayBase + AInterval`，
            //         其中 DayBase 由调用方设为 `DerivedDayIndexOf(...) + 1`
            val todayDay1Based = todayIdx + 1
            checkEq(
                "repetitions = (today 1-based) + interval = $todayDay1Based + $expectIv",
                todayDay1Based + expectIv, v
            )
        } else println("  [SKIP] repetitions.dat 不存在")

        // 历史行
        val histFile = File(root, "info/RepetitionHistory.dat")
        if (histFile.exists()) {
            val hs = histFile.readBytes()
            val rows = hs.size / 39
            check("历史行数 > 0", rows > 0, "rows=$rows")
            val last = hs.copyOfRange((rows - 1) * 39, rows * 39)
            checkEq("历史 +0 = 槽位号", bodySlot, i32(last, 0))
            checkEq("Topic Next 动作码 = 10", 10, last[24].toInt() and 0xFF)
        }
        println()

        // ══ 流程 5：Extract ═════════════════════════════════════
        println("── 流程 5：Extract ──")
        if (plain.length < 20) {
            println("  [SKIP] 正文太短（${plain.length} 字）")
        } else {
            val slotsBefore = slots.size
            val ext = engine.extract(bodySlot, 0, 20)
            check("extract ok", ext.ok, ext.message.take(90))
            if (ext.ok) {
                check("产生新槽位", ext.newSlot > 0, "newSlot=${ext.newSlot}")

                val store2 = CollectionStore(root)
                store2.load()
                checkEq("活元素 +1", slotsBefore + 1, store2.allSlots().size)

                val child = store2.element(ext.newSlot)
                check("新元素存在", child != null)
                if (child != null) {
                    checkEq("新元素类型 Topic", ElementType.TOPIC, child.type)
                    val childBody = store2.body(ext.newSlot)
                    check("子元素正文 = 选中段（不是整篇）",
                        childBody.length < body.length,
                        "child=${childBody.length} parent=${body.length}")
                    check("子元素正文非空", childBody.isNotBlank(), childBody.take(40))
                }
                val kids = store2.childrenOf(bodySlot)
                check("已插入 contents 树", kids.contains(ext.newSlot), "kids=$kids")

                val prio = File(root, "info/priority.sub")
                if (prio.exists()) {
                    val pb = prio.readBytes()
                    val ids = (0 until pb.size / 4).map { i32(pb, it * 4) }
                    check("进了 priority.sub", ids.contains(ext.newSlot), "queue=$ids")
                }
            }
        }
        println()

        println("════════ 结果：$pass 通过 / $fail 失败 ════════")
        if (fail > 0) kotlin.system.exitProcess(1)
    }
}

package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.SchedulerMode
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import com.supermemo.core.LearnResult
import com.supermemo.core.LearningEngine
import com.supermemo.core.TxScope
import com.supermemo.data.TDateTime
import java.time.LocalDateTime
import kotlin.math.floor

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Commands —— Remember / Reschedule / Queue（+ Done / 评分 / Next repetition）
 *  从 smcommands.pas + smsched.pas + smrealfactor.pas 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 所有写操作只经 [TxScope]（即 CollectionWriter.transaction { }），本模块**不读写文件**。
 * 由 A 模块（data-core）负责两阶段提交；块内抛异常 = 整体回滚。
 *
 * ── 三个命令各写什么（smcommands.pas 单元头，逐字节实测定死） ──────────
 *
 *   remember(slot, days)          把元素纳入学习（完整排程）
 *     +1  状态  → 1（已排程）
 *     +12 reps  → 1
 *     +16 interval → days
 *     +20 上次重复 → now
 *     +34 ratio → days（首次重复把 old 视为 1）
 *     +40 历史行号 → 新追加的那一行
 *     AF(+28) / FI(+48) / +49 / +53 一律不动
 *     repetitions.dat[slot-1] = 到期绝对日号
 *     workload.dat[今天 + days] += 1（Item 落 +0，Topic 落 +2）
 *     priority.sub → 队尾
 *     RepetitionHistory 追加一条 grade=5（Great，首轮重复的最高档）
 *
 *     已排程的元素先重置为 pending 再排程；两步合成一次写盘（中间态没有观察者）。
 *
 *   reschedule(slot, days)        只改间隔
 *     +16 interval → days；+34 ratio → days
 *     **不动** AF / reps / +20 / FI；不追加历史、不动 workload
 *     repetitions.dat[slot-1] = 上次复习绝对日号 + days
 *     priority.sub → 队尾
 *
 *   queue(slot)                   打回待学队列
 *     +1 → 0（pending）、+12 → 0、+16 → 0、+34 → 0、+40 → 0
 *     **不动 AF(+28)**、不动 repetitions.dat / workload.dat、不追加历史
 *     priority.sub → 队尾
 *
 * ── repetitions.dat 的口径（2026-12-03 定论，见 smderived.pas） ────────
 *   文件里那一项**不是**「interval + 1」，而是**到期日的绝对集合日号**
 *   = 上次复习日号 + interval（日号从 1 起，第 0 天 = ElementInfo[0].+20）。
 *   只有在「上次复习日号 = 1」时两种口径才重合（EXTEST 恰好全满足）。
 *   本模块按绝对日号写；Remember 时上次复习 = now，所以值 = 今天日号 + days。
 *
 * ── 与 smcommands.pas 的两处刻意差异（任务书口径，不是漏做） ────────────
 *   * Reschedule **不写** +49 / +53（原版会把它们置 1；而这两个字段的语义
 *     后来被定成 TotalPostpones / RecentPostpones 计数，任务书要求「只改 interval」）。
 *   * Reschedule 不动 workload.dat（原版会动，见 R1 §4.2；本轮不复刻）。
 */
object Commands {

    /** Remember 对话框的实测范围 */
    const val REMEMBER_MIN = 1
    const val REMEMBER_MAX = 1825
    /** Reschedule 对话框的实测范围 */
    const val RESCHEDULE_MAX = 43800
    /** Remember 追加的那条历史的评分：5 = Great */
    const val HISTORY_GRADE_REMEMBER = 5
    /** Topic Next repetition 的动作码（RepetitionHistory +24） */
    const val HISTORY_CODE_TOPIC_NEXT = 10
    /** Topic Done 的动作码 */
    const val HISTORY_CODE_TOPIC_DONE = 11

    // ══════════════════════════════════════════════════════════════════════
    //  日期换算：集合日号（1-based）与 workload 日下标（0-based）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 一次操作的时钟上下文。
     *
     * @param now         当前 TDateTime（Delphi 纪元，天为整数部分）
     * @param firstDay    集合第 0 天 = ElementInfo 第 1 条记录的 +20（取整）
     * @param todayDayIndex 今天相对首日的**0 基**天数（= Contracts 的 todayDayIndex，
     *                     也是 workload.dat 的下标）
     */
    data class Clock(
        val now: Double,
        val firstDay: Double,
        val todayDayIndex: Int
    ) {
        /** 今天的绝对集合日号（1-based，= [todayDayIndex] + 1） */
        val todayDayNumber: Int get() = todayDayIndex + 1

        /** 某个 TDateTime 的 0 基天数（早于首日时返回负数） */
        fun dayIndexOf(tdt: Double): Int =
            floorDay(tdt) - floorDay(firstDay)

        /** 某个 TDateTime 的绝对集合日号（1-based） */
        fun dayNumberOf(tdt: Double): Int = dayIndexOf(tdt) + 1

        companion object {
            private const val EPS = 1e-9

            /** TDateTime → 整数天（Delphi 的 Int()），带 1e-9 容差吃浮点底噪 */
            fun floorDay(tdt: Double): Int = floor(tdt + EPS).toInt()
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  三个命令
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Remember：把元素纳入学习。
     *
     * 先决条件：槽位存活、类型是 Topic / Item、间隔在 [1, 1825]。
     * 失败时返回 ok=false 且不写任何字段（校验全部在写之前）。
     */
    fun remember(tx: TxScope, slot: Int, intervalDays: Int, clock: Clock): LearnResult {
        if (intervalDays < REMEMBER_MIN || intervalDays > REMEMBER_MAX) {
            return LearnResult(
                ok = false, slot = slot,
                message = "Remember: interval $intervalDays is outside the original " +
                    "dialog range [$REMEMBER_MIN..$REMEMBER_MAX]; nothing written"
            )
        }
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Remember: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Remember: $it") }

        val oldInterval = f.interval
        val oldAF = f.af

        // 1) 先追加历史：+40 必须指向这一行，先写才不会留悬空指针
        val row = tx.appendHistory(
            slot = slot,
            reps = 1,
            lapses = 0,
            whenTdt = clock.now,
            af = oldAF,
            grade = HISTORY_GRADE_REMEMBER,
            newIntervalMs = intervalDays * 1000
        )

        // 2) 元素记录：已排程的先重置为 pending，再写排程字段（合成一次写）
        val dueDayNumber = clock.dayNumberOf(clock.now) + intervalDays
        tx.putSchedule(
            slot = slot,
            reps = 1,
            interval = intervalDays,
            af = oldAF,                 // AF 不动
            ratio = intervalDays.toDouble(),
            lastRep = clock.now,
            lastHistoryRow = row
        )
        tx.putState(slot, ElementState.SCHEDULED)

        // 3) repetitions.dat[slot-1] = 到期绝对日号
        tx.putRepetitions(slot, dueDayNumber)

        // 4) workload.dat：到期日 +1（首日 + days 天的记录）
        tx.bumpWorkload(clock.todayDayIndex + intervalDays, 1, f.type)

        // 5) priority.sub：排到队尾
        tx.moveToQueueTail(slot)

        return LearnResult(
            ok = true, slot = slot,
            message = "Remember(#$slot, $intervalDays d): state=1 reps=1 interval=$intervalDays " +
                "ratio=$intervalDays +20=now +40=$row; repetitions=$dueDayNumber; " +
                "workload[${clock.todayDayIndex + intervalDays}]+1; priority tail",
            oldInterval = oldInterval,
            newInterval = intervalDays,
            oldAF = oldAF,
            newAF = oldAF
        )
    }

    /**
     * Reschedule：只改间隔（不动 AF / reps / 上次重复 / FI，不追加历史）。
     */
    fun reschedule(tx: TxScope, slot: Int, intervalDays: Int, clock: Clock): LearnResult {
        if (intervalDays < 1 || intervalDays > RESCHEDULE_MAX) {
            return LearnResult(
                ok = false, slot = slot,
                message = "Reschedule: interval $intervalDays is outside the original " +
                    "dialog range [1..$RESCHEDULE_MAX]; nothing written"
            )
        }
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Reschedule: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Reschedule: $it") }

        val lastRepDayNumber =
            if (f.lastRep > 0.0) clock.dayNumberOf(f.lastRep) else clock.todayDayNumber
        val dueDayNumber = lastRepDayNumber + intervalDays

        // 只改 interval / ratio，其余字段原值回写
        tx.putSchedule(
            slot = slot,
            reps = f.reps,
            interval = intervalDays,
            af = f.af,
            ratio = intervalDays.toDouble(),
            lastRep = f.lastRep,
            lastHistoryRow = f.lastHistoryRow
        )
        tx.putRepetitions(slot, dueDayNumber)
        tx.moveToQueueTail(slot)

        return LearnResult(
            ok = true, slot = slot,
            message = "Reschedule(#$slot, $intervalDays d): interval=$intervalDays " +
                "ratio=$intervalDays; repetitions=$dueDayNumber; AF/reps/+20 untouched; " +
                "priority tail",
            oldInterval = f.interval,
            newInterval = intervalDays,
            oldAF = f.af,
            newAF = f.af
        )
    }

    /**
     * Queue：把元素标成 pending（进待学队列的候选），不排程。
     */
    fun queue(tx: TxScope, slot: Int): LearnResult {
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Queue: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Queue: $it") }

        tx.putSchedule(
            slot = slot,
            reps = 0,
            interval = 0,
            af = f.af,                  // AF 不动
            ratio = 0.0,
            lastRep = f.lastRep,        // +20 不动
            lastHistoryRow = 0
        )
        tx.putState(slot, ElementState.PENDING)
        tx.moveToQueueTail(slot)

        return LearnResult(
            ok = true, slot = slot,
            message = "Queue(#$slot): state=0 reps=0 interval=0 ratio=0 +40=0; " +
                "repetitions.dat and workload.dat untouched; priority tail",
            oldInterval = f.interval,
            newInterval = 0,
            oldAF = f.af,
            newAF = f.af
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Topic 的 Next repetition / Done
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Topic 的 Next repetition（= 学习队列里按 Enter）。
     *
     * 公式见 [Scheduler.topicRepeat]；本函数只负责读写与派生缓存：
     *   new = Round(old × AF) + J，AF' = AF + (AF − 1.01) × r/(r+15)
     *   workload：旧到期日 −1、新到期日 +1
     */
    fun topicNextRepetition(tx: TxScope, slot: Int, clock: Clock): LearnResult {
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Next repetition: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Next repetition: $it") }
        if (f.type != ElementType.TOPIC) {
            return fail(slot, "Next repetition: slot $slot is not a Topic (type=${f.type})")
        }

        // 未初始化的 AF（0）按原版默认 Topic AF = 1.2 起步
        val afBefore = if (f.af <= 0.0) Scheduler.TOPIC_DEFAULT_AF else f.af
        val repeat = Scheduler.topicRepeat(f.interval, afBefore)
            ?: return fail(slot, "Next repetition: invalid state (interval=${f.interval}, AF=$afBefore)")

        val row = tx.appendHistory(
            slot = slot,
            reps = f.reps + 1,
            lapses = 0,
            whenTdt = clock.now,
            af = repeat.newAF,
            grade = HISTORY_CODE_TOPIC_NEXT,
            newIntervalMs = repeat.newInterval * 1000
        )
        tx.putSchedule(
            slot = slot,
            reps = f.reps + 1,
            interval = repeat.newInterval,
            af = repeat.newAF,
            ratio = repeat.ratio,
            lastRep = clock.now,
            lastHistoryRow = row
        )
        tx.putState(slot, ElementState.SCHEDULED)
        tx.putRepetitions(slot, clock.dayNumberOf(clock.now) + repeat.newInterval)

        // workload：旧到期日 −1、新到期日 +1（smderived 单元头的原版语义）
        val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
        if (f.interval > 0 && oldDueIndex >= 0) {
            tx.bumpWorkload(oldDueIndex, -1, f.type)
        }
        tx.bumpWorkload(clock.todayDayIndex + repeat.newInterval, 1, f.type)

        return LearnResult(
            ok = true, slot = slot,
            message = "Topic next(#$slot): interval ${f.interval} -> ${repeat.newInterval} d, " +
                "AF $afBefore -> ${repeat.newAF}, ratio=${repeat.ratio}, history row $row",
            oldInterval = f.interval,
            newInterval = repeat.newInterval,
            oldAF = afBefore,
            newAF = repeat.newAF
        )
    }

    /**
     * Topic Done：退役。
     *
     * 原版：+12/+16/+34 清零、**AF 不变**、追加历史（动作码 11）、状态字节写 2、
     * 重新打开集合后不再进 Learn 队列。
     */
    fun doneTopic(tx: TxScope, slot: Int, clock: Clock): LearnResult {
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Done: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Done: $it") }
        if (f.type != ElementType.TOPIC) {
            return fail(slot, "Done: slot $slot is not a Topic (type=${f.type})")
        }

        val row = tx.appendHistory(
            slot = slot,
            reps = f.reps,
            lapses = 0,
            whenTdt = clock.now,
            af = f.af,
            grade = HISTORY_CODE_TOPIC_DONE,
            newIntervalMs = 0
        )
        tx.putSchedule(
            slot = slot,
            reps = 0,
            interval = 0,
            af = f.af,                  // AF 不变
            ratio = 0.0,
            lastRep = f.lastRep,
            lastHistoryRow = row
        )
        tx.putRepetitions(slot, 0)
        tx.retireElement(slot)
        tx.putState(slot, ElementState.RETIRED)

        // 只做旧到期日 −1（原版 Done 不写新到期日）
        val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
        if (f.interval > 0 && oldDueIndex >= 0) {
            tx.bumpWorkload(oldDueIndex, -1, f.type)
        }

        return LearnResult(
            ok = true, slot = slot,
            message = "Topic done(#$slot): state=2 reps=0 interval=0 ratio=0; " +
                "AF ${f.af} untouched; history row $row",
            oldInterval = f.interval,
            newInterval = 0,
            oldAF = f.af,
            newAF = f.af
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  Item 评分
    // ══════════════════════════════════════════════════════════════════════

    /**
     * Item 评分（五档）。
     *
     * AF' = 1.2 + (AF − 1.2) × F(grade)；interval = ceil(old × AF_before)，
     * Bad(1) 恒回 1 天。AF 用**评分前**的值算 interval。
     */
    fun gradeItem(tx: TxScope, slot: Int, grade: Int, clock: Clock): LearnResult {
        if (grade < Grade.BAD || grade > Grade.BRIGHT) {
            return fail(slot, "Grade: $grade is outside 1..5")
        }
        val bytes = tx.elementBytes(slot)
            ?: return fail(slot, "Grade: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return fail(slot, "Grade: $it") }
        if (f.type != ElementType.ITEM) {
            return fail(slot, "Grade: slot $slot is not an Item (type=${f.type}); " +
                "use nextRepetition for Topics")
        }

        val repeat = Scheduler.itemRepeat(f.interval, f.af, grade)
        val lapse = if (grade <= Grade.FAIL) 1 else 0

        val row = tx.appendHistory(
            slot = slot,
            reps = f.reps + 1,
            lapses = lapse,
            whenTdt = clock.now,
            af = repeat.newAF,
            grade = grade,
            newIntervalMs = repeat.newInterval * 1000
        )
        tx.putSchedule(
            slot = slot,
            reps = f.reps + 1,
            interval = repeat.newInterval,
            af = repeat.newAF,
            ratio = repeat.ratio,
            lastRep = clock.now,
            lastHistoryRow = row
        )
        tx.putState(slot, ElementState.SCHEDULED)
        tx.putRepetitions(slot, clock.dayNumberOf(clock.now) + repeat.newInterval)

        val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
        if (f.interval > 0 && oldDueIndex >= 0) {
            tx.bumpWorkload(oldDueIndex, -1, f.type)
        }
        tx.bumpWorkload(clock.todayDayIndex + repeat.newInterval, 1, f.type)

        return LearnResult(
            ok = true, slot = slot,
            message = "Item grade(#$slot, $grade): reps ${f.reps} -> ${f.reps + 1}, " +
                "interval ${f.interval} -> ${repeat.newInterval} d, " +
                "AF ${f.af} -> ${repeat.newAF}, ratio=${repeat.ratio}, history row $row",
            oldInterval = f.interval,
            newInterval = repeat.newInterval,
            oldAF = f.af,
            newAF = repeat.newAF
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  公共校验
    // ══════════════════════════════════════════════════════════════════════

    /** 槽位存活 + 是 Topic/Item（smcommands.CheckLearningSlot 的等价物） */
    fun checkLearningSlot(tx: TxScope, slot: Int): String? {
        val bytes = tx.elementBytes(slot) ?: return "slot $slot out of range"
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return it }
        if (f.type != ElementType.TOPIC && f.type != ElementType.ITEM) {
            return "slot $slot is not a topic/item (elementType = ${f.type})"
        }
        return null
    }

    fun fail(slot: Int, msg: String): LearnResult = LearnResult(false, slot, msg)
}

/**
 * ElementInfo.dat 118 字节记录里本模块要用的字段（只读视图，照 smsched.pas 的偏移）。
 *
 * ```
 *  +0   u8   elementType       +1  u8   state
 *  +2   i32  titleTextId（-1 = 空槽）
 *  +12  u16  reps              +16 u16  interval（天）
 *  +20  f64  lastRep TDateTime
 *  +28  6B   AF (Real48)
 *  +34  6B   ratio (Real48，语义是 new/old)
 *  +40  i32  lastHistoryRow（1-based，最后一条历史）
 *  +48  u8   forgettingIndex
 *  +103 6B   ordinal（Real48，40 位无符号尾数）
 * ```
 */
data class ElementFields(
    val slot: Int,
    val type: Int,
    val state: Int,
    val titleId: Int,
    val reps: Int,
    val interval: Int,
    val lastRep: Double,
    val af: Double,
    val ratio: Double,
    val lastHistoryRow: Int,
    val forgettingIndex: Int,
    val ordinal: Double,
    val error: String? = null
) {
    val isLive: Boolean get() = titleId != -1
    val isTopic: Boolean get() = type == ElementType.TOPIC
    val isItem: Boolean get() = type == ElementType.ITEM
}

object ElementBytes {
    const val SIZE = 118
    const val OFF_TYPE = 0
    const val OFF_STATE = 1
    const val OFF_TITLE_ID = 2
    const val OFF_REPS = 12
    const val OFF_INTERVAL = 16
    const val OFF_LAST_REP = 20
    const val OFF_AF = 28
    const val OFF_RATIO = 34
    const val OFF_HISTORY_ROW = 40
    const val OFF_FI = 48
    const val OFF_ORDINAL = 103

    fun u16(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or ((b[off + 1].toInt() and 0xFF) shl 8)

    fun i32(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or
            ((b[off + 1].toInt() and 0xFF) shl 8) or
            ((b[off + 2].toInt() and 0xFF) shl 16) or
            ((b[off + 3].toInt() and 0xFF) shl 24)

    fun f64(b: ByteArray, off: Int): Double =
        java.lang.Double.longBitsToDouble(
            (0 until 8).fold(0L) { acc, i ->
                acc or ((b[off + i].toLong() and 0xFF) shl (8 * i))
            }
        )

    /** 读出本模块关心的字段；记录长度不对时返回带 error 的对象。 */
    fun read(bytes: ByteArray, slot: Int = 0): ElementFields {
        if (bytes.size < SIZE) {
            return ElementFields(slot, 0, 0, -1, 0, 0, 0.0, 0.0, 0.0, 0, 10, 0.0,
                "element record is ${bytes.size} bytes, expected $SIZE")
        }
        val titleId = i32(bytes, OFF_TITLE_ID)
        return ElementFields(
            slot = slot,
            type = bytes[OFF_TYPE].toInt() and 0xFF,
            state = bytes[OFF_STATE].toInt() and 0xFF,
            titleId = titleId,
            reps = u16(bytes, OFF_REPS),
            interval = u16(bytes, OFF_INTERVAL),
            lastRep = f64(bytes, OFF_LAST_REP),
            af = Real6.decode(bytes, OFF_AF),
            ratio = Real6.decode(bytes, OFF_RATIO),
            lastHistoryRow = i32(bytes, OFF_HISTORY_ROW),
            forgettingIndex = bytes[OFF_FI].toInt() and 0xFF,
            ordinal = Real6.decodeOrdinal(bytes, OFF_ORDINAL),
            error = if (titleId == -1) "slot is an empty slot (titleTextId = -1)" else null
        )
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  LearningEngine 实现（C 模块通过反射按 FQN 实例化，签名别改）
// ══════════════════════════════════════════════════════════════════════════

/**
 * B 模块的 [LearningEngine] 实现。
 *
 * 构造方式（C/ServiceLocator 用反射拿）：
 * ```
 * Class.forName("com.supermemo.engine.DefaultLearningEngine")
 *      .getConstructor(CollectionWriter::class.java)
 *      .newInstance(writer)
 * ```
 * 所有写操作都在 `writer.transaction { }` 里，失败返回 `ok=false` 不抛异常。
 */
class DefaultLearningEngine(
    private val writer: CollectionWriter
) : LearningEngine {

    /**
     * 「现在」的 TDateTime 来源。默认系统时间；测试可以替换成固定值。
     */
    var nowProvider: () -> Double = {
        TDateTime.fromJavaDate(LocalDateTime.now())
    }

    // ── 记忆算法选择（用户三层标准的第一层）────────────────────────────
    /**
     * Item 复习走哪套记忆算法。
     *
     * 用户给的架构标准：
     *   第一层 记忆算法（Item 间隔 / S / D / R / 参数优化）→ **FSRS**
     *   第二层 阅读调度（Topic 间隔 / 优先级 / Ordinal / 混合队列）→ 原版规则
     *   第三层 学习管理（Remember/Schedule/Queue/Extract/Cloze）→ 原版语义
     *
     * 所以这里只有 **Item 的评分路径** 会分叉；Topic 的 nextRepetition / doneTopic
     * 永远走原版公式，不受这个开关影响。
     *
     * 默认 SM_ORIGINAL 是为了让已有的 435 项回归测试和原版行为对照保持稳定；
     * 打开集合时由 AppController 按用户偏好切换成 FSRS。
     */
    var schedulerMode: SchedulerMode = SchedulerMode.SM_ORIGINAL

    /**
     * FSRS 调度器（含 `info/fsrs.dat` 状态存储 + `info/fsrs_params.dat` 拟合参数）。
     * 为 null 时即使 [schedulerMode] == FSRS 也回退到原版公式（并如实说明）。
     */
    var fsrsScheduler: FsrsScheduler? = null

    companion object {
        /** 伴生工厂（ServiceLocator 也会找 create(writer)） */
        @JvmStatic
        fun create(writer: CollectionWriter): LearningEngine = DefaultLearningEngine(writer)
    }

    private fun clock(): Commands.Clock = Commands.Clock(
        now = nowProvider(),
        firstDay = writer.dayZero(),
        todayDayIndex = writer.todayDayIndex()
    )

    // ── Topic ─────────────────────────────────────────────────────────────

    override fun nextRepetition(slot: Int): LearnResult =
        guard("nextRepetition", slot) { clock ->
            writer.transaction { Commands.topicNextRepetition(this, slot, clock) }
        }

    override fun doneTopic(slot: Int): LearnResult =
        guard("doneTopic", slot) { clock ->
            writer.transaction { Commands.doneTopic(this, slot, clock) }
        }

    // ── Item ──────────────────────────────────────────────────────────────

    override fun gradeItem(slot: Int, grade: Int): LearnResult {
        // 第一层记忆算法分叉：FSRS 模式下走 FsrsScheduler，
        // 它内部同样写 history / +12/+16/+20/+40 / state / repetitions / workload，
        // 只是间隔由 FSRS 的 S/D/R 反推而不是 AF 递推。
        if (schedulerMode == SchedulerMode.FSRS) {
            val fsrs = fsrsScheduler
            if (fsrs == null) {
                return guard("gradeItem(FSRS 未就绪)", slot) { _ ->
                    Commands.fail(
                        slot,
                        "FSRS 模式已开启但调度器未接入（info/fsrs.dat 不可用）；" +
                            "请到 设置 → FSRS 重新选择，或切回原版算法"
                    )
                }
            }
            return guard("gradeItem(FSRS)", slot) { clock ->
                writer.transaction { fsrs.gradeItem(this, slot, grade, clock) }
            }
        }
        return guard("gradeItem", slot) { clock ->
            writer.transaction { Commands.gradeItem(this, slot, grade, clock) }
        }
    }

    // ── 三命令 ────────────────────────────────────────────────────────────

    override fun remember(slot: Int, intervalDays: Int): LearnResult =
        guard("remember", slot) { clock ->
            writer.transaction { Commands.remember(this, slot, intervalDays, clock) }
        }

    override fun reschedule(slot: Int, intervalDays: Int): LearnResult =
        guard("reschedule", slot) { clock ->
            writer.transaction { Commands.reschedule(this, slot, intervalDays, clock) }
        }

    override fun queue(slot: Int): LearnResult =
        guard("queue", slot) { clock ->
            writer.transaction { Commands.queue(this, slot) }
        }

    // ── 内容命令 ──────────────────────────────────────────────────────────

    override fun extract(slot: Int, startOffset: Int, endOffset: Int): LearnResult =
        Extractor.extract(writer, slot, startOffset, endOffset)

    override fun cloze(slot: Int, startOffset: Int, endOffset: Int): LearnResult =
        Clozer.cloze(writer, slot, startOffset, endOffset)

    /**
     * 统一前置校验：集合已加载、槽位存活、能拿到时钟。
     * 任何一步不满足都返回 ok=false（不抛异常），保持 UI 简单。
     */
    private inline fun guard(
        op: String,
        slot: Int,
        body: (Commands.Clock) -> LearnResult
    ): LearnResult {
        if (!writer.loaded) {
            return Commands.fail(slot, "$op: collection is not loaded")
        }
        if (slot < 1) return Commands.fail(slot, "$op: slot $slot is out of range")
        val view = writer.element(slot)
            ?: return Commands.fail(slot, "$op: slot $slot is an empty slot")
        if (view.slot != slot) return Commands.fail(slot, "$op: slot $slot is not readable")
        if (view.isRetired && op != "doneTopic" && op != "queue" && op != "remember") {
            return Commands.fail(slot, "$op: slot $slot is retired")
        }
        val clock = clock()
        return try {
            if (clock.firstDay <= 0.0) {
                Commands.fail(slot, "$op: collection has no first day (dayZero = 0)")
            } else {
                body(clock)
            }
        } catch (e: Exception) {
            Commands.fail(slot, "$op: ${e.javaClass.simpleName}: ${e.message}")
        }
    }
}

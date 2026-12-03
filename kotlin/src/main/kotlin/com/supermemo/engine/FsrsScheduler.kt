package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementState
import com.supermemo.core.ElementType
import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsEngine
import com.supermemo.core.FsrsParams
import com.supermemo.core.FsrsReview
import com.supermemo.core.FsrsStore
import com.supermemo.core.LearnResult
import com.supermemo.core.TxScope
import com.supermemo.data.TDateTime
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  FsrsScheduler —— 把 FSRS 核心接到原版元素记录 / 历史 / workload 上
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 分工：
 *   · [Fsrs] / [FsrsEngineImpl]：纯公式（S/D/R、间隔反推），不碰 IO
 *   · [FsrsStoreImpl]：`info/fsrs.dat` 的卡片状态 + `info/fsrs_params.dat` 参数
 *   · 本类：读元素字段 → 调 FSRS → 写 `info/fsrs.dat` → 写元素 +12 / +16 / +20 / +40
 *           → 写 RepetitionHistory 一行 → 维护 repetitions.dat / workload.dat
 *
 * 原版 118 字节记录里 FSRS 只碰这 4 个字段（与任务书一致）：
 * ```
 *   +12  reps        f.reps + 1          （原版语义：第几次复习）
 *   +16  interval    新间隔（FSRS 反推）
 *   +20  lastRep     clock.now
 *   +40  lastHistory 新追加的历史行号
 * ```
 * **+28 AF / +34 ratio 原值回写**（一个字节都不变）：
 *   FSRS 不用 AF；保留原值，这样切回 SM_ORIGINAL 模式时第二/三层的对照基准不被污染。
 * 另外写 +1 state=1、repetitions.dat、workload.dat —— 这三样是第三层的公共语义，
 * 和原版 gradeItem 完全一致。
 *
 * ── 档位映射 ─────────────────────────────────────────────────────────────
 * 对外入口 [applyToElement] / [gradeItem] 收**原版 5 分制**（1=Bad..5=Bright），
 * 内部用 [Fsrs.fromSmGrade] 映射到 FSRS 1..4；历史行（RepetitionHistory +24）
 * 仍写原版 5 分制原值——历史格式是原版程序的，不改。
 * 直接调用 [review] / [initialCard] 时才是 FSRS 1..4（契约 [FsrsEngine] 口径）。
 *
 * ── 写盘顺序与失败语义 ───────────────────────────────────────────────────
 * 先写 `info/fsrs.dat`（独立文件、两阶段提交），再写集合事务里的元素字段。
 * 如果集合事务之后回滚，最坏情况是 FSRS 状态比元素"超前一次复习"；
 * 下一次复习会根据 lastReviewDay 重算 elapsed，不会破坏元素数据。
 * 反过来（先元素后状态）会丢一次 S/D 更新，同样可接受——这里按任务书
 * 指定顺序（state → element）。
 *
 * 接线（lead 在 Commands.gradeItem 分支里）：
 * ```
 *   if (schedulerMode == SchedulerMode.FSRS && fsrs != null)
 *       return fsrs.gradeItem(this, slot, grade, clock)
 * ```
 */
class FsrsScheduler(
    private val store: FsrsStore,
    /** 纯计算引擎；拟合后可改 `engine.params` 热更新 */
    val engine: FsrsEngineImpl = FsrsEngineImpl()
) : FsrsEngine by engine {

    /** 便捷构造：直接给参数 / 目标保留率 */
    constructor(
        store: FsrsStore,
        params: FsrsParams,
        desiredRetention: Double = 0.9,
        enableShortTerm: Boolean = true
    ) : this(store, FsrsEngineImpl(params, desiredRetention, enableShortTerm))

    // ══════════════════════════════════════════════════════════════════════
    //  读侧便捷
    // ══════════════════════════════════════════════════════════════════════

    /** 当前存着的 FSRS 状态（没有 = 该卡还没进过 FSRS） */
    fun cardOf(slot: Int): FsrsCard? = store.load(slot)

    /** 清掉一张卡的 FSRS 状态（Queue / Remember / 删除元素时用） */
    fun reset(slot: Int) {
        store.delete(slot)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  写侧：在已有事务里评分
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 在**调用方已打开**的 [TxScope] 里完成一次 Item 评分。
     *
     * @param smGrade 原版 5 分制 1..5（Bad/Fail/Pass/Good/Bright）
     * @param clock   当前时钟（todayDayIndex 是 0-based 集合日号）
     * @return 新的 FSRS 状态 + 间隔；槽位不存在 / 不是 Item 时返回 null（不写任何东西）
     * @throws IllegalArgumentException smGrade 越界
     */
    fun applyToElement(
        tx: TxScope,
        slot: Int,
        smGrade: Int,
        clock: Commands.Clock
    ): FsrsReview? {
        val fsrsGrade = Fsrs.fromSmGrade(smGrade)   // 先校验，越界直接抛
        val bytes = tx.elementBytes(slot) ?: return null
        val f = ElementBytes.read(bytes, slot)
        if (f.error != null) return null
        if (f.type != ElementType.ITEM) return null

        val today = clock.todayDayIndex
        // 没有 FSRS 状态（或状态损坏成"新卡"）→ 用空卡触发初始状态
        val base = store.load(slot)?.takeUnless { it.isNew }
            ?: FsrsCard(
                slot = slot,
                stability = 0.0,
                difficulty = 0.0,
                reps = 0,
                lapses = 0,
                lastReviewDay = today,
                lastGrade = 0
            )
        val review = review(base, fsrsGrade, today)

        writeReview(tx, f, review, smGrade, clock)
        store.save(review.card)
        return review
    }

    /**
     * 自带事务的便利版（测试 / 后台 / 批量导入用；**不要在已有事务里调**）。
     *
     * @param todayDay 0-based 集合日号
     */
    fun applyToElement(
        writer: CollectionWriter,
        slot: Int,
        smGrade: Int,
        todayDay: Int
    ): FsrsReview? {
        if (!writer.loaded) return null
        val clock = Commands.Clock(
            now = TDateTime.now(),
            firstDay = writer.dayZero(),
            todayDayIndex = todayDay
        )
        return writer.transaction {
            applyToElement(this, slot, smGrade, clock)
        }
    }

    /**
     * 高一层封装：返回原版风格的 [LearnResult]（失败不抛异常）。
     * lead 在 `Commands.gradeItem` 的 FSRS 分支里直接 `return` 它即可。
     */
    fun gradeItem(
        tx: TxScope,
        slot: Int,
        smGrade: Int,
        clock: Commands.Clock
    ): LearnResult {
        if (smGrade !in 1..5) {
            return Commands.fail(slot, "FSRS grade: $smGrade is outside 1..5")
        }
        val bytes = tx.elementBytes(slot)
            ?: return Commands.fail(slot, "FSRS grade: slot $slot has no element record")
        val f = ElementBytes.read(bytes, slot)
        f.error?.let { return Commands.fail(slot, "FSRS grade: $it") }
        if (f.type != ElementType.ITEM) {
            return Commands.fail(
                slot,
                "FSRS grade: slot $slot is not an Item (type=${f.type}); " +
                    "use nextRepetition for Topics"
            )
        }

        val review = applyToElement(tx, slot, smGrade, clock)
            ?: return Commands.fail(slot, "FSRS grade: slot $slot could not be scheduled")

        return LearnResult(
            ok = true,
            slot = slot,
            message = "FSRS grade(#$slot, SM $smGrade -> FSRS ${review.card.lastGrade}): " +
                "S=${review.card.stability}, D=${review.card.difficulty}, " +
                "R=${review.retrievabilityBefore}, interval ${f.interval} -> " +
                "${review.intervalDays} d, reps ${f.reps} -> ${f.reps + 1}" +
                (if (review.lapsed) ", lapse" else ""),
            oldInterval = f.interval,
            newInterval = review.intervalDays,
            oldAF = f.af,
            newAF = f.af       // AF 原值保留（FSRS 不用它）
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  写元素 / 历史 / 派生缓存
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把一次 FSRS 复习写进原版数据结构（不碰 +28/+34）。
     *
     * 与 `Commands.gradeItem` 的写回**逐字段对齐**：
     *   history 一行、+12/+16/+20/+40、state=1、repetitions.dat、workload 旧 −1 新 +1。
     */
    private fun writeReview(
        tx: TxScope,
        f: ElementFields,
        review: FsrsReview,
        smGrade: Int,
        clock: Commands.Clock
    ) {
        val slot = review.card.slot

        // 1) 先追加历史：+40 必须指向这一行，先写不会留悬空指针
        val row = tx.appendHistory(
            slot = slot,
            reps = f.reps + 1,
            lapses = if (smGrade <= 2) 1 else 0,   // 原版：Bad/Fail 都算 lapse
            whenTdt = clock.now,
            af = f.af,                              // AF 原值（FSRS 不改 +28）
            grade = smGrade,                        // 历史行写原版 5 分制
            newIntervalMs = review.intervalDays * 1000
        )

        // 2) 元素记录：只改 +12 / +16 / +20 / +40（+28/+34 原值回写）
        tx.putSchedule(
            slot = slot,
            reps = f.reps + 1,
            interval = review.intervalDays,
            af = f.af,
            ratio = f.ratio,
            lastRep = clock.now,
            lastHistoryRow = row
        )
        tx.putState(slot, ElementState.SCHEDULED)

        // 3) repetitions.dat[slot-1] = 到期绝对日号
        tx.putRepetitions(slot, clock.dayNumberOf(clock.now) + review.intervalDays)

        // 4) workload.dat：旧到期日 −1、新到期日 +1（与 Topic next / Item grade 同构）
        val oldDueIndex = clock.dayIndexOf(f.lastRep) + f.interval
        if (f.interval > 0 && oldDueIndex >= 0) {
            tx.bumpWorkload(oldDueIndex, -1, f.type)
        }
        tx.bumpWorkload(clock.todayDayIndex + review.intervalDays, 1, f.type)
    }

    companion object {
        /**
         * 从集合根目录建调度器；若 `info/fsrs_params.dat` 存在（拟合过），
         * **优先用拟合参数**，否则用传入的 [params]。
         */
        @JvmStatic
        fun create(
            root: File,
            params: FsrsParams = FsrsParams.DEFAULT,
            desiredRetention: Double = 0.9,
            enableShortTerm: Boolean = true
        ): FsrsScheduler {
            val store = FsrsStoreImpl.open(root)
            val effective = store.loadParams() ?: params
            return FsrsScheduler(
                store = store,
                engine = FsrsEngineImpl(effective, desiredRetention, enableShortTerm)
            )
        }
    }
}

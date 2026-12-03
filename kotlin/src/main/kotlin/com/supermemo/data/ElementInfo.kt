package com.supermemo.data

/**
 * ElementInfo.dat（info/ElementInfo.dat）—— 118 字节/条。从 `smcollection.pas` +
 * `smwrite.pas` 转译，字段偏移与语义以实测为准（2026-12-02 / 12-03 两轮定论）。
 *
 * ── 字段表 ────────────────────────────────────────────────────────────
 *   +0    Byte     类型      0=Topic 1=Item 2=Task 4=Concept
 *   +1    Byte     状态      0=pending 1=已排程 2=退役 3=空槽
 *                            （root 是 Concept 且 +1=2，见下）
 *   +2    i32      titleTextId  -1 = 空槽（已删除 / 从未使用）
 *   +6    i32      componPos    -1 = 无组件
 *   +8    i32      unknownId    Topic 常见 0x00010059，Item 常见 0x00010070（保留）
 *   +12   u16      reps
 *   +14   u16      恒 0
 *   +16   u16      interval（整数天）
 *   +18   u16      本次动作码（Topic 重复 / Done 都写 10；新建元素是 1）
 *   +20   f64      TDateTime（元素建立 / 最近一次重复时刻）
 *   +28   6B       AF      Real48，指数在前（[Real48.decodeAF]）
 *   +34   6B       ratio   上一重复的 new/old 倍率，同一编码
 *   +40   i32      **最后一条** RepetitionHistory 记录的 1-based 行号（0 = 无历史）
 *   +44   i32      ReferenceNo（0 = 没有引用）
 *   +48   u8       Forgetting index（默认 10，**单字节**）
 *   +49   i32      TotalPostpones
 *   +53   i32      RecentPostpones
 *   +57   i32      未解（保留）
 *   +61   i16      templateId
 *   +65   i16      conceptId
 *   +69   i32      ConceptNo
 *   +73   i32      LinkNo（0 = 没有链接，N = registry/Link.mem 第 N 号成员）
 *   +103  6B       ordinal Real48 无符号变体（[Real48.decodeOrdinal]）
 *   +109  9B       尾部未解字段（原样保留）
 *
 * ── 写回策略 ──────────────────────────────────────────────────────────
 *   永远以「整条 118 字节原始记录」为底稿，只覆盖已知且确定的字段；未解字段原样保留。
 *   这是本层最重要的数据安全约定。
 */
object EI {
    const val SIZE = 118

    // 字段偏移
    const val TYPE = 0
    const val STATE = 1
    const val TITLE_ID = 2
    const val COMPON_POS = 6
    const val UNKNOWN_ID = 10
    const val REPS = 12
    const val INTERVAL = 16
    const val LAST_ACTION = 18
    const val LAST_REP = 20
    const val AF = 28
    const val RATIO = 34
    const val HISTORY_ROW = 40
    const val REFERENCE_NO = 44
    const val FORGETTING_INDEX = 48
    const val TOTAL_POSTPONES = 49
    const val RECENT_POSTPONES = 53
    const val TEMPLATE_ID = 61
    const val CONCEPT_ID = 65
    const val CONCEPT_NO = 69
    const val LINK_NO = 73
    const val ORDINAL = 103

    /** 空槽标记 */
    const val FREE_TITLE_ID = -1

    /** 无组件标记 */
    const val NO_COMPON = -1

    /**
     * 原版给新建元素的 ordinal 基数（ORDINAL_MECHANISM.md §3 实测）：
     * `ordinal = 10000 + 当前活元素数`。
     * 11 个活元素 -> 新建元素拿到 10011；不是 MaxOrdinal+1，也不是固定 10001。
     */
    const val AUTO_ORDINAL_BASE = 10000.0
}

/** 一条元素记录的快照（持有 118 字节原始副本）。 */
data class ElementInfo(
    val raw: ByteArray,
    val slot: Int = 0
) {
    // ── 原始字段 ──
    val elementType: Int get() = ByteIO.u8(raw, EI.TYPE)
    val state: Int get() = ByteIO.u8(raw, EI.STATE)
    val titleId: Int get() = ByteIO.i32(raw, EI.TITLE_ID)
    val componPos: Int get() = ByteIO.i32(raw, EI.COMPON_POS)
    val unknownId: Int get() = ByteIO.i32(raw, EI.UNKNOWN_ID)
    val reps: Int get() = ByteIO.u16(raw, EI.REPS)
    val interval: Int get() = ByteIO.u16(raw, EI.INTERVAL)
    val lastAction: Int get() = ByteIO.u16(raw, EI.LAST_ACTION)
    val lastRep: Double get() = ByteIO.f64(raw, EI.LAST_REP)
    val lastHistoryRow: Int get() = ByteIO.i32(raw, EI.HISTORY_ROW)
    val referenceNo: Int get() = ByteIO.i32(raw, EI.REFERENCE_NO)
    val forgettingIndex: Int get() = ByteIO.u8(raw, EI.FORGETTING_INDEX)
    val totalPostpones: Int get() = ByteIO.i32(raw, EI.TOTAL_POSTPONES)
    val recentPostpones: Int get() = ByteIO.i32(raw, EI.RECENT_POSTPONES)
    val templateId: Int get() = ByteIO.i16(raw, EI.TEMPLATE_ID)
    val conceptId: Int get() = ByteIO.i16(raw, EI.CONCEPT_ID)
    val conceptNo: Int get() = ByteIO.i32(raw, EI.CONCEPT_NO)
    val linkNo: Int get() = ByteIO.i32(raw, EI.LINK_NO)

    /** +28 A-Factor（Real48） */
    val af: Double get() = Real48.decodeAF(raw, EI.AF)

    /** +34 ratio（Real48） */
    val ratio: Double get() = Real48.decodeRatio(raw, EI.RATIO)

    /** +103 ordinal（Real48 无符号变体） */
    val ordinal: Double get() = Real48.decodeOrdinal(raw, EI.ORDINAL)

    // ── 语义判定 ──
    /** 空槽：titleTextId = -1（原版唯一判据，状态字节不可靠） */
    val isFree: Boolean get() = titleId == EI.FREE_TITLE_ID
    val isLive: Boolean get() = !isFree
    val isTopic: Boolean get() = elementType == ElementTypeValues.TOPIC
    val isItem: Boolean get() = elementType == ElementTypeValues.ITEM
    val isTask: Boolean get() = elementType == ElementTypeValues.TASK
    val isConcept: Boolean get() = elementType == ElementTypeValues.CONCEPT

    /** 退役（Done）：+1 = 2，且不是 Concept 根（根也是 2，但它不是学习元素） */
    val isRetired: Boolean get() = state == 2 && !isConcept

    val isPending: Boolean get() = state == 0
    val isScheduled: Boolean get() = state == 1

    /**
     * 是否算「已排程、会出现在学习队列里的元素」。
     * 与 smoutstanding.EvaluateSlot / uLearnForm.SelectDueElements 同口径：
     *   1) +1 == 2（退役）         -> 不是
     *   2) reps = 0 且 interval = 0 且 +1 <> 0 -> 不是（旧数据兼容）
     *   3) +1 = 0 且 reps=0/iv=0  -> pending（也不是）
     */
    val isQueueable: Boolean
        get() {
            if (!isLive) return false
            if (!isTopic && !isItem) return false
            if (isRetired) return false
            if (reps == 0 && interval == 0) return false
            return true
        }

    companion object {
        const val SIZE = EI.SIZE
        const val TYPE_TOPIC = ElementTypeValues.TOPIC
        const val TYPE_ITEM = ElementTypeValues.ITEM
        const val TYPE_CONCEPT = ElementTypeValues.CONCEPT
        const val FREE_TITLE_ID = EI.FREE_TITLE_ID

        fun fromBytes(data: ByteArray, slot: Int): ElementInfo {
            require(data.size >= SIZE) { "ElementInfo record must be $SIZE bytes, got ${data.size}" }
            return ElementInfo(data.copyOfRange(0, SIZE), slot)
        }
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ElementInfo) return false
        return raw.contentEquals(other.raw) && slot == other.slot
    }

    override fun hashCode(): Int = raw.contentHashCode() * 31 + slot
}

/** 元素类型常量（与 core.Contracts 的 ElementType 数值一致；此处不依赖 core 包） */
object ElementTypeValues {
    const val TOPIC = 0
    const val ITEM = 1
    const val TASK = 2
    const val CONCEPT = 4
}

/** 新建元素的字段规格（对应 smwrite.TSMNewElementSpec）。 */
data class NewElementSpec(
    val elementType: Int,
    val titleId: Int,
    val componPos: Int,
    /** 0 = 按类型取默认（Topic/Concept 1.2，Item 3.92） */
    val af: Double = 0.0,
    /** < 0 = 自动分配（10000 + 活元素数） */
    val ordinal: Double = -1.0
)

/**
 * ElementInfo.dat 整表（可增长缓冲区）+ 纯字节运算。
 *
 * 对应 smwrite.pas 的元素表部分：FindFreeSlot / CountFreeSlots / LiveElementCount /
 * MaxOrdinal / NewElementRecord / PutElementRecord / EnsureElementRows。
 */
class ElementTable(bytes0: ByteArray) {

    var bytes: ByteArray = bytes0
        private set

    init {
        require(bytes.size % EI.SIZE == 0) {
            "ElementInfo buffer is ${bytes.size} bytes, not a whole number of ${EI.SIZE}-byte records"
        }
    }

    /** 记录条数 */
    val rows: Int get() = bytes.size / EI.SIZE

    /** 槽位是否在表内（1-based） */
    fun contains(slot: Int): Boolean = slot in 1..rows

    /** 把表扩到至少 needed 条；新增记录清 0 并标成空槽（title=-1 / compon=-1）。 */
    fun ensureRows(needed: Int) {
        if (needed <= rows) return
        val oldLen = bytes.size
        val newLen = needed * EI.SIZE
        val out = bytes.copyOf(newLen) // 新增字节默认 0
        var firstNew = oldLen / EI.SIZE + 1
        while (firstNew <= needed) {
            val off = (firstNew - 1) * EI.SIZE
            ByteIO.putI32(out, off + EI.TITLE_ID, EI.FREE_TITLE_ID)
            ByteIO.putI32(out, off + EI.COMPON_POS, EI.NO_COMPON)
            firstNew++
        }
        bytes = out
    }

    /** 取第 slot 条记录（1-based）的 118 字节副本。越界抛异常。 */
    fun record(slot: Int): ByteArray {
        require(slot in 1..rows) { "element slot $slot out of range (rows=$rows)" }
        val off = (slot - 1) * EI.SIZE
        return bytes.copyOfRange(off, off + EI.SIZE)
    }

    /** 取快照；越界或空槽返回 null。 */
    fun info(slot: Int): ElementInfo? {
        if (slot !in 1..rows) return null
        val off = (slot - 1) * EI.SIZE
        val rec = bytes.copyOfRange(off, off + EI.SIZE)
        val e = ElementInfo(rec, slot)
        return if (e.isFree) null else e
    }

    /** 取快照（空槽也返回，给「读原始字节」用）。 */
    fun infoOrNull(slot: Int): ElementInfo? {
        if (slot !in 1..rows) return null
        val off = (slot - 1) * EI.SIZE
        return ElementInfo(bytes.copyOfRange(off, off + EI.SIZE), slot)
    }

    /** 写一条记录到指定槽位（1-based），槽位超出时自动扩展。 */
    fun put(slot: Int, rec: ByteArray) {
        require(slot >= 1) { "slot must be >= 1, got $slot" }
        require(rec.size == EI.SIZE) { "record must be ${EI.SIZE} bytes, got ${rec.size}" }
        ensureRows(slot)
        System.arraycopy(rec, 0, bytes, (slot - 1) * EI.SIZE, EI.SIZE)
    }

    fun isFree(slot: Int): Boolean {
        if (slot !in 1..rows) return true
        return ByteIO.i32(bytes, (slot - 1) * EI.SIZE + EI.TITLE_ID) == EI.FREE_TITLE_ID
    }

    fun isLive(slot: Int): Boolean = !isFree(slot)

    /** 第一个空槽（titleTextId = -1）；没有返回 0。 */
    fun findFreeSlot(): Int {
        for (i in 1..rows) {
            if (ByteIO.i32(bytes, (i - 1) * EI.SIZE + EI.TITLE_ID) == EI.FREE_TITLE_ID) return i
        }
        return 0
    }

    fun countFree(): Int {
        var n = 0
        for (i in 1..rows) if (isFree(i)) n++
        return n
    }

    fun liveCount(): Int {
        var n = 0
        for (i in 1..rows) if (!isFree(i)) n++
        return n
    }

    fun liveSlots(): List<Int> {
        val out = ArrayList<Int>(rows)
        for (i in 1..rows) if (!isFree(i)) out.add(i)
        return out
    }

    /** 活元素里最大的 ordinal（空集合返回 0）。空槽不参与（它们的 ordinal 是历史残留）。 */
    fun maxOrdinal(): Double {
        var m = 0.0
        for (i in 1..rows) {
            if (isFree(i)) continue
            val v = Real48.decodeOrdinal(bytes, (i - 1) * EI.SIZE + EI.ORDINAL)
            if (v > m) m = v
        }
        return m
    }

    /** 找同类型的第一个活元素（模板选择用） */
    fun firstLiveOfType(type: Int): Int {
        for (i in 1..rows) {
            if (isFree(i)) continue
            if (ByteIO.u8(bytes, (i - 1) * EI.SIZE + EI.TYPE) == type) return i
        }
        return 0
    }

    fun copy(): ElementTable = ElementTable(bytes.copyOf())

    companion object {
        fun empty(): ElementTable = ElementTable(ByteArray(0))

        /**
         * 以模板记录为底稿生成新元素的 118 字节记录（smwrite.NewElementRecord）。
         *
         * 底稿 = 整条模板记录（未解字段一个都不动），只覆盖：
         *   +0 type、+1 = 1（子元素恒 1，根才是 2）、+2 titleId、+6 componPos、
         *   +12 reps = 1、+16 interval = 1、+20 created、+34 ratio = 1.0、+40 = 0、
         *   +28 AF（0 = 按类型取默认）、+103 ordinal（<0 = 10000 + 活元素数）。
         *
         * ⚠ 为什么要清复习状态（P0_SCHED_WRITEBACK.md / 研究任务 C2 的 P2）：
         *   底稿是整条模板记录，不清就会**继承模板的复习状态** —— 在已复习 4 次的
         *   文章上挖空得到的新 Item 会直接 reps=4、+40=18，due 日期和间隔全是别人的。
         *   原版新建元素实测是 reps=1 / interval=1 / +20=创建时刻 / +34=1.0 / +40=0。
         *
         * @param info 整表（用于算 auto ordinal 的活元素数）；可空
         * @param template 118 字节模板记录
         * @param spec 新元素字段
         * @param created TDateTime（新元素的 +20）；默认取 [TDateTime.now]
         */
        fun newElementRecord(
            info: ElementTable?,
            template: ByteArray,
            spec: NewElementSpec,
            created: Double = TDateTime.now()
        ): ByteArray {
            require(template.size == EI.SIZE) {
                "template record must be ${EI.SIZE} bytes, got ${template.size}"
            }
            val rec = template.copyOf(EI.SIZE)

            ByteIO.putU8(rec, EI.TYPE, spec.elementType)
            ByteIO.putU8(rec, EI.STATE, 1) // 子元素恒 1，根才是 2
            ByteIO.putI32(rec, EI.TITLE_ID, spec.titleId)
            ByteIO.putI32(rec, EI.COMPON_POS, spec.componPos)

            // 干净的未复习状态（见上面的 ⚠）
            ByteIO.putU16(rec, EI.REPS, 1)
            ByteIO.putU16(rec, EI.INTERVAL, 1)
            ByteIO.putF64(rec, EI.LAST_REP, created)
            Real48.encodeInto(rec, EI.RATIO, 1.0)
            ByteIO.putI32(rec, EI.HISTORY_ROW, 0)
            ByteIO.putU16(rec, EI.LAST_ACTION, 1) // 新建元素实测 +18 = 1

            // A-Factor：0 = 按类型取默认
            var af = spec.af
            if (af == 0.0) {
                af = if (spec.elementType == ElementTypeValues.ITEM) {
                    Real48.AF_DEFAULT_ITEM
                } else {
                    Real48.AF_DEFAULT_TOPIC
                }
            }
            Real48.encodeInto(rec, EI.AF, af)

            // ordinal：负数 = 自动分配（10000 + 活元素数）
            var ord = spec.ordinal
            if (ord < 0.0) ord = EI.AUTO_ORDINAL_BASE + (info?.liveCount() ?: 0)
            Real48.encodeOrdinalInto(rec, EI.ORDINAL, ord)

            return rec
        }
    }
}

/**
 * TDateTime 换算（Delphi 纪元 = 1899-12-30）。
 *
 * ⚠ 两套日号约定不要混（P0_SCHED_WRITEBACK.md §1.1 / smworkload.pas）：
 *   · 元素 +18 / repetitions.dat = **1-based** 集合日号（首日 = 1）
 *   · workload.dat 的下标       = **0-based** 集合日号（首日 = 0）
 *   [dayIndex] 返回 0-based；1-based 请用 `dayIndex(...) + 1`。
 */
object TDateTime {
    private val DELPHI_EPOCH = java.time.LocalDate.of(1899, 12, 30)

    fun toJavaDateTime(tdt: Double): java.time.LocalDateTime {
        val days = Math.floor(tdt)
        val fraction = tdt - days
        val date = DELPHI_EPOCH.plusDays(days.toLong())
        var nanos = (fraction * 86_400.0 * 1_000_000_000.0).toLong()
        if (nanos < 0) nanos = 0
        if (nanos > 86_399_999_999_999L) nanos = 86_399_999_999_999L
        return date.atStartOfDay().plusNanos(nanos)
    }

    fun toJavaDate(tdt: Double): java.time.LocalDateTime = toJavaDateTime(tdt)

    fun fromJavaDateTime(date: java.time.LocalDateTime): Double {
        val days = java.time.temporal.ChronoUnit.DAYS
            .between(DELPHI_EPOCH, date.toLocalDate()).toDouble()
        val fraction = date.toLocalTime().toNanoOfDay().toDouble() / 86_400_000_000_000.0
        return days + fraction
    }

    fun fromJavaDate(date: java.time.LocalDateTime): Double = fromJavaDateTime(date)

    /** 只留日期部分（Delphi 的 Int()；对正数等于 floor）。 */
    fun dayOnly(tdt: Double): Double = Math.floor(tdt)

    /** 现在（本地时间）的 TDateTime。 */
    fun now(): Double = fromJavaDateTime(java.time.LocalDateTime.now())

    /** 今天 0 点（本地时间）的 TDateTime。 */
    fun today(): Double = dayOnly(now())

    /** 0-based 集合日号：trunc(tdt) - trunc(dayZero)。 */
    fun dayIndex(tdt: Double, dayZero: Double): Int =
        (Math.floor(tdt) - Math.floor(dayZero)).toInt()

    /** 1-based 集合日号（元素 +18 / repetitions.dat 用）。 */
    fun dayNumber(tdt: Double, dayZero: Double): Int = dayIndex(tdt, dayZero) + 1

    fun format(tdt: Double): String = toJavaDateTime(tdt).toString()
}

/**
 * priority.sub / Outstanding*.sub / repetitions.dat 这类「int32 数组文件」。
 */
object Int32ArrayFile {
    fun parse(bytes: ByteArray): List<Int> {
        val n = bytes.size / 4
        val out = ArrayList<Int>(n)
        for (i in 0 until n) out.add(ByteIO.i32(bytes, i * 4))
        return out
    }

    fun encode(values: List<Int>): ByteArray {
        val out = ByteArray(values.size * 4)
        for (i in values.indices) ByteIO.putI32(out, i * 4, values[i])
        return out
    }
}

/**
 * info/workload.dat —— 8 字节/天的记录数组，**没有文件头**。
 *
 *   +0  Word      当天要复习的 **Item** 数
 *   +2  Word      当天要复习的 **Topic** 数
 *   +4  LongWord  未用（原版补新记录时清零）
 *
 * 记录 #0 属于集合的**第 0 天**（= ElementInfo.dat 第 0 条记录的 +20 日期），
 * 记录 #d 属于首日 + d 天。所以这里的天号是 **0-based**，与元素 +18 的 1-based
 * 日号差 1（[TDateTime.dayIndex] vs [TDateTime.dayNumber]）。
 */
object WorkloadFile {
    const val DAY_SIZE = 8

    /** 新建集合默认 9 条记录（72 字节） */
    const val MIN_DAYS = 9

    fun dayCount(data: ByteArray): Int = data.size / DAY_SIZE

    fun itemCount(data: ByteArray, day: Int): Int {
        if (day < 0 || (day + 1) * DAY_SIZE > data.size) return 0
        return ByteIO.u16(data, day * DAY_SIZE)
    }

    fun topicCount(data: ByteArray, day: Int): Int {
        if (day < 0 || (day + 1) * DAY_SIZE > data.size) return 0
        return ByteIO.u16(data, day * DAY_SIZE + 2)
    }

    /**
     * 第 day 天加 delta（type = Item 落 +0，Topic 落 +2；Concept 不计入 workload）。
     * 文件不够长时按整 8 字节记录补 0。计数夹在 [0, 65535]。
     */
    fun applyDelta(data: ByteArray, day: Int, delta: Int, elementType: Int): ByteArray {
        require(day >= 0) { "workload day index must be >= 0, got $day" }
        val offset = when (elementType) {
            ElementTypeValues.ITEM -> 0
            ElementTypeValues.TOPIC -> 2
            else -> return data.copyOf() // Concept / Task 不计入
        }
        val needDays = (day + 1).coerceAtLeast(MIN_DAYS)
        var out = data
        if (out.size < needDays * DAY_SIZE) out = out.copyOf(needDays * DAY_SIZE)
        val off = day * DAY_SIZE + offset
        var v = ByteIO.u16(out, off) + delta
        if (v < 0) v = 0
        if (v > 65535) v = 65535
        ByteIO.putU16(out, off, v)
        return out
    }
}

/**
 * `smwrite.QueueAfterAddingSlot` 的转译：把 slot 并进 priority.sub 并修好队列缺口。
 *
 * 为什么需要（研究任务 C2 的 P1 + P6）：
 *   导入 / 摘录 / 挖空建出的元素以前**从不进 priority.sub**，于是新元素永远不出现在
 *   阅读队列里（实测 22 个活元素 / 队列只有 18 条）。而 SMPWriteQueue 的成员护栏
 *   要求队列是全部活元素的排列，缺口会让所有队列写入（MoveToQueueTail / Done 挪队尾 /
 *   优先级调整）**全部被拒绝**，集合无法自愈。
 *
 * 步骤（与 Pascal 完全一致）：
 *   1. 丢掉旧队列里已经不是活元素的 id；
 *   2. 保留其余原顺序；
 *   3. slot 优先补到队尾，再按槽位升序补其余缺失的活元素。
 */
object QueueOrder {

    fun afterAddingSlot(info: ElementTable, queue: List<Int>, slot: Int): List<Int> {
        val nLive = info.rows
        if (nLive == 0) return emptyList()

        val isLive = BooleanArray(nLive + 2)
        for (i in 1..nLive) isLive[i] = !info.isFree(i)

        val present = BooleanArray(nLive + 2)
        val ids = ArrayList<Int>(nLive)

        for (k in queue) {
            if (k in 1..nLive && isLive[k] && !present[k]) {
                present[k] = true
                ids.add(k)
            }
        }
        if (slot in 1..nLive && isLive[slot] && !present[slot]) {
            present[slot] = true
            ids.add(slot)
        }
        for (i in 1..nLive) {
            if (isLive[i] && !present[i]) {
                present[i] = true
                ids.add(i)
            }
        }
        return ids
    }

    /** 把 slot 挪到队尾（其余元素保持相对顺序）；不在队列里则追加。 */
    fun moveToTail(info: ElementTable, queue: List<Int>, slot: Int): List<Int> {
        val repaired = afterAddingSlot(info, queue, slot)
        if (repaired.isEmpty()) return repaired
        if (repaired.last() == slot) return repaired
        val out = ArrayList<Int>(repaired.size)
        for (id in repaired) if (id != slot) out.add(id)
        out.add(slot)
        return out
    }
}

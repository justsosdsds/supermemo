package com.supermemo.engine

import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementType
import com.supermemo.core.PlanEntry
import com.supermemo.core.Planner
import com.supermemo.core.TaskEntry
import com.supermemo.data.ByteIO
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.TDateTime
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeParseException

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  计划与任务管理（M 模块 · Planner）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 三块真实数据源，全部按 `sm19src\units\` 里的参考实现转译：
 *
 *   · **任务** `uTaskManager.pas`
 *       `<collection>\tasks\<tasklist>.dat`   —— 每条任务 **57 字节**
 *           +0  i32  元素槽位号（Task #N 的 N 就是它）
 *           +4  i32  描述文本 ID（`registry\Text.mem` 的 1 基行号；0 = 无）
 *           +8  f64  Introduced（Delphi TDateTime）
 *           +16 f64  Value
 *           +24 f64  Deadline（TDateTime；0 = 无）
 *           +32 f64  TimeHours（需要的小时数，原版添加时默认 0.1）
 *           +40 f64  X1（未解，原样保留）
 *           +48 f64  X2（未解，原样保留）
 *           +56 u8   flags（未解，原样保留）
 *       `<collection>\tasks\<tasklist>.ptr`   —— 按优先级排的「任务位置」int32 数组
 *       Task 元素本身是 `ElementInfo.dat` 里 **type = 2** 的普通元素。
 *
 *   · **计划** `uPlanDlg.pas`
 *       计划目录是**全局的**：`<SuperMemo>\plans\<schedule>.txt`
 *       （原版 `[Schedule] Last schedule` 写在 `<SuperMemo>\bin\supermemo.ini`）。
 *       文件格式（参考实现实测过原版，见 uPlanDlg.pas 头部注释）：
 *
 *           [Length]
 *           Hours=16
 *           [Schedule]
 *           Activity1=0 00:00 Read a book
 *           Activity2=0 01:30 Write report
 *
 *       `ActivityN=<flags> <HH:MM> <文本>`，未知键原样保留。
 *
 *   · **实际学习时间** `stats\time.tim` —— 12 字节/条：
 *       +0 i32 startUnixSec   +4 i32 endUnixSec   +8 u32 恒 0
 *
 * ── 契约字段映射（**如实记录的偏差**）──────────────────────────────────────
 *   `PlanEntry`（core/Contracts3.kt）是按「按日期排的计划」设计的，但原版计划文件
 *   是**一天的时间表**（[Length] Hours + 一串带开始时刻的活动 + 未知键），
 *   **格式里没有日期字段**。所以：
 *     · `date`  = **日程文件名**（`plans\<name>.txt` 的 `<name>`）。
 *     · 只有当文件名本身是 ISO 日期（`2026-12-05`）时才算「有日期」——
 *       `plans(from, to)` 只返回这种条目并按区间过滤；无日期的日程用
 *       [schedules] / [schedule] / [addPlan] 访问（UI 的日程面板走这条）。
 *     · `slot`  = 0（原版计划活动不挂元素；没有可映射的字段）。
 *     · `minutes` = 该活动在时间表里占的分钟数：
 *       `下一条的开始 − 本条开始`（跨午夜按 +1440 回绕）；最后一条 = `Hours*60 − 开始`。
 *     · `done`  = false（格式里没有完成标记）。**不编造**。
 *     · `id`    = 会话内稳定编号（1..N，按「文件名升序 + 文件内顺序」分配）。
 *       文件被外部改动后编号会重排（与原版「行号」同性质）。
 *   写回时：
 *     · `addPlan`   追加到日程末尾，开始时间 = 现有活动时长累加；
 *     · `updatePlan` 改文本；`minutes` 变化时把**后续活动**整体平移差值
 *       （对应原版 Begin and Shift 的语义）；
 *     · `deletePlan` 删掉该条，后续活动时间不动。
 *     · 文件编码：读时自动识别（BOM / UTF-8 / GB18030），写回一律 UTF-8（无 BOM）。
 *       原版 `TStringList.SaveToFile` 写 ANSI —— 这是**已知偏差**（只影响我们自己
 *       新建的 plans 文件；原版目录一个字节都不写）。
 *
 *   `TaskEntry` 映射：
 *     · `title`    = 任务描述：优先 `DescTextId` 指向的 Text 池成员，其次元素标题
 *                    （并去掉原版加的 `Task: ` 前缀）。
 *     · `dueDate`  = `Deadline` 的 `yyyy-MM-dd`；0 → ""。
 *     · `priority` = `Value` 取整（原版列「Priority」= Value/Time；本类新建任务时
 *                    `TimeHours` 固定 1.0，于是 Priority 就等于 Value）。
 *     · `done`     = 元素 `+1 state == 2（退役）`。
 *
 *   `completeTask` 语义：**把元素标记为退役（+1 = 2）**，任务记录原样保留。
 *     原版「Dismiss / Delete task」是**从 .dat 里摘掉记录**（元素保留），那是删除
 *     而不是完成；57 字节记录里也没有「完成」字段。这里选「退役状态」是因为它
 *     (a) 可逆（[reopenTask]），(b) 不销毁数据，(c) 复用学习引擎对 Done 的既有语义。
 *     **这是本模块的解释，不是原版证据**，已在报告里单列。
 *
 * ── 安全 ──────────────────────────────────────────────────────────────────
 *   写操作只落在**打开的那个集合**里（`tasks\<list>.dat` / `.ptr` / ElementInfo），
 *   以及集合自己的 `plans\` 目录；**绝不写** `C:\supermemo\systems\`。
 *   计划目录若只存在于原版安装目录（`C:\supermemo\plans`），只读，不写。
 */
class PlanService(private val writer: CollectionWriter) : Planner {

    /** 非致命的说明（给 UI/报告看；不抛异常） */
    val messages = ArrayList<String>()

    /**
     * 用哪个任务清单。默认 `Tasks`（EXTEST 里就是 `tasks\Tasks.dat`，0 字节 = 空清单）。
     * 设为别的名字时对应 `tasks\<name>.dat`；不存在则新建。
     */
    var taskListName: String = DEFAULT_TASKLIST

    // ══════════════════════════════════════════════════════════════════════
    //  任务
    // ══════════════════════════════════════════════════════════════════════

    /** 集合里实际存在的任务清单（`tasks\*.dat` 的文件名，不含扩展名，升序）。 */
    fun taskLists(): List<String> {
        val dir = File(writer.root, "tasks")
        if (!dir.isDirectory) return emptyList()
        return (dir.listFiles() ?: emptyArray())
            .filter { it.isFile && it.extension.equals("dat", true) }
            .map { it.nameWithoutExtension }
            .sortedBy { it.lowercase() }
    }

    /** 当前任务清单的 `.dat` 路径 */
    fun taskFile(): File = File(File(writer.root, "tasks"), "$taskListName.dat")

    /** 当前任务清单的 `.ptr` 路径 */
    fun taskPtrFile(): File = File(File(writer.root, "tasks"), "$taskListName.ptr")

    /** 当前清单里的原始 57 字节记录（给 UI/测试看；未知字段也保留）。 */
    fun taskRecords(): List<TaskRecord> {
        val f = taskFile()
        if (!f.isFile) return emptyList()
        return runCatching { TaskRecordCodec.parse(f.readBytes()) }.getOrElse {
            messages += "tasks\\${f.name}: cannot parse (${it.message})"
            emptyList()
        }
    }

    /**
     * 所有 Task 元素（type = 2）。**以 `ElementInfo.dat` 为准**（任务书口径），
     * 有对应 57 字节记录时用记录的 Deadline/Value 补 `dueDate`/`priority`。
     *
     * 排序：到期日升序（无到期日排最后）→ 优先级降序 → 槽位升序。
     */
    override fun tasks(): List<TaskEntry> {
        val bySlot = HashMap<Int, TaskRecord>()
        for (r in taskRecords()) bySlot.putIfAbsent(r.elementNo, r)

        val out = ArrayList<TaskEntry>()
        for (slot in writer.allSlots()) {
            val v = writer.element(slot) ?: continue
            if (v.type != ElementType.TASK) continue
            val rec = bySlot[slot]
            val desc = descTextOf(rec).ifBlank { stripTaskPrefix(v.title) }
            val due = if (rec != null && rec.deadline > 1.0) formatDate(rec.deadline) else ""
            val prio = rec?.value?.toInt() ?: 0
            out += TaskEntry(
                slot = slot,
                title = desc.ifBlank { "Task #$slot" },
                dueDate = due,
                priority = prio,
                done = v.isRetired
            )
        }
        return out.sortedWith(
            compareBy<TaskEntry> { if (it.dueDate.isBlank()) 1 else 0 }
                .thenBy { it.dueDate }
                .thenByDescending { it.priority }
                .thenBy { it.slot }
        )
    }

    /**
     * 新建任务：建一个 **type = 2** 元素（标题 = 描述）+ 追加 57 字节任务记录 + `.ptr`。
     *
     * 元素建在集合根（第一个活元素）下，整个元素创建是一个 `transaction`；
     * 任务记录在事务提交后写（TxScope 没有「写任意文件」的原语）。两步都不是原子的，
     * 所以：元素建成功而记录写失败时仍返回槽位 —— `tasks()` 以元素为准，界面不会丢任务；
     * 失败原因进 [messages]。
     *
     * @return 新槽位；标题为空 / 没有活元素 / 元素创建失败返回 0
     */
    override fun addTask(title: String, dueDate: String, priority: Int): Int {
        val clean = ImportText.singleLine(title)
        if (clean.isBlank()) {
            messages += "addTask: empty title"
            return 0
        }
        val root = writer.allSlots().firstOrNull() ?: 0
        if (root <= 0) {
            messages += "addTask: collection has no live element to use as parent"
            return 0
        }
        val deadline = parseDate(dueDate)
        val slot = try {
            writer.transaction {
                // 任务没有正文：body 传空 → componPos = -1（与原版 spec.ComponPos = SM_NO_COMPON 一致）
                createElement(root, ElementType.TASK, clean, "")
            }
        } catch (e: Exception) {
            messages += "addTask: element creation rolled back: ${e.javaClass.simpleName}: ${e.message}"
            return 0
        }
        if (slot <= 0) {
            messages += "addTask: createElement returned $slot"
            return 0
        }
        val ok = appendTaskRecord(
            TaskRecord(
                elementNo = slot,
                descTextId = 0,
                introduced = TDateTime.now(),
                value = priority.toDouble(),
                deadline = deadline,
                timeHours = 1.0,
                x1 = 0.0,
                x2 = 0.0,
                flags = 0
            )
        )
        if (!ok) {
            messages += "addTask: element #$slot created, but tasks\\$taskListName.dat could not be " +
                "written (the task is still visible because tasks() reads type=2 elements)"
        }
        return slot
    }

    /**
     * 标记完成：`+1 state = 2`（退役）。
     *
     * @return 只有「活着的 Task 元素」才返回 true；元素不存在 / 不是 Task 返回 false
     */
    override fun completeTask(slot: Int): Boolean = setTaskDone(slot, done = true)

    /** 取消完成（把元素状态改回 pending 0）。本类扩展，界面勾选框回退用。 */
    fun reopenTask(slot: Int): Boolean = setTaskDone(slot, done = false)

    private fun setTaskDone(slot: Int, done: Boolean): Boolean {
        val v = writer.element(slot) ?: return false
        if (v.type != ElementType.TASK) {
            messages += "completeTask: slot $slot is type ${v.type}, not a Task (2)"
            return false
        }
        return try {
            writer.transaction {
                // 0 = pending（新建元素也是这个状态），2 = 退役
                putState(slot, if (done) 2 else 0)
            }
            true
        } catch (e: Exception) {
            messages += "completeTask: slot $slot write failed: ${e.message}"
            false
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  计划（原版格式：plans\<schedule>.txt）
    // ══════════════════════════════════════════════════════════════════════

    /** 读目录：集合自己的 `plans\` 优先，其次原版全局 `C:\supermemo\plans`。 */
    fun planReadDir(): File {
        val local = File(writer.root, "plans")
        if (local.isDirectory) return local
        if (GLOBAL_PLAN_DIR.isDirectory) return GLOBAL_PLAN_DIR
        return local
    }

    /** 写目录：**永远**是集合自己的 `plans\`（不往原版安装目录写）。 */
    fun planWriteDir(): File = File(writer.root, "plans")

    /** 当前可见的所有日程文件（升序）。 */
    fun planFiles(): List<File> {
        val dir = planReadDir()
        if (!dir.isDirectory) return emptyList()
        return (dir.listFiles() ?: emptyArray())
            .filter { it.isFile && it.extension.equals("txt", true) }
            .sortedBy { it.name.lowercase() }
    }

    /** 所有日程（含无日期的），给 UI 的日程面板用。 */
    fun schedules(): List<PlanSchedule> = planFiles().mapNotNull { readSchedule(it) }

    /** 按名字取一个日程（文件名去扩展名），不存在返回 null。 */
    fun schedule(name: String): PlanSchedule? {
        val f = File(planReadDir(), "$name.txt")
        return if (f.isFile) readSchedule(f) else null
    }

    /**
     * 按日期区间取计划。
     *
     * 只返回「日程文件名是 ISO 日期」的条目（原版格式没有日期字段，见类注释）；
     * `fromDate`/`toDate` 为空表示不限。区间是**闭区间**，按 ISO 字符串比较。
     */
    override fun plans(fromDate: String, toDate: String): List<PlanEntry> {
        val from = fromDate.trim()
        val to = toDate.trim()
        val out = ArrayList<PlanEntry>()
        var id = 0
        idRefs.clear()
        for (f in planFiles()) {
            val sched = readSchedule(f) ?: continue
            val dated = isoDateOrNull(sched.name)
            for ((i, act) in sched.activities.withIndex()) {
                id++
                idRefs[id] = PlanRef(f, i)
                if (dated == null) continue
                if (from.isNotEmpty() && dated < from) continue
                if (to.isNotEmpty() && dated > to) continue
                out += PlanEntry(
                    id = id,
                    date = dated,
                    slot = 0,
                    activity = act.text,
                    minutes = sched.durationMinutesOf(i),
                    done = false
                )
            }
        }
        return out
    }

    /**
     * 追加一条计划活动。
     *
     * 目标日程文件：
     *   · `entry.date` 是 ISO 日期 → `plans\<date>.txt`（有日期计划）
     *   · `entry.date` 空          → `plans\default.txt`
     *   · 其它字符串              → 同名的日程文件（当日程名用，清洗掉非法字符）
     *
     * 开始时刻 = 现有活动时长的累加（追加到末尾）。`entry.minutes <= 0` 时给 30 分钟。
     *
     * @return 新条目的 id；失败 0
     */
    override fun addPlan(entry: PlanEntry): Int {
        val date = entry.date.trim()
        val name = when {
            date.isEmpty() -> "default"
            isoDateOrNull(date) != null -> date
            else -> sanitizeScheduleName(date)
        }
        if (name.isBlank()) {
            messages += "addPlan: blank schedule name"
            return 0
        }
        val activity = ImportText.singleLine(entry.activity)
        if (activity.isBlank()) {
            messages += "addPlan: empty activity text"
            return 0
        }
        val minutes = if (entry.minutes > 0) entry.minutes else DEFAULT_ACTIVITY_MINUTES
        val file = File(planWriteDir(), "$name.txt")
        val sched = if (file.isFile) readSchedule(file) else PlanSchedule(name, 16, emptyList(), emptyList())
        if (sched == null) {
            messages += "addPlan: cannot parse ${file.path}"
            return 0
        }
        val start = sched.nextStartMinute()
        val appended = sched.copy(
            activities = sched.activities + PlanActivity(FLAGS_DEFAULT, start, activity)
        )
        // ⚠ 原版格式里「最后一条活动的时长」= Hours*60 − 开始，**没有独立的时长字段**。
        // 所以想让新活动占 `minutes`，只能把 [Length] Hours 调到「覆盖到 start+minutes」
        // （按整小时向上取整）。放宽只升不降，避免把已有日程截短。
        val neededHours = ((start + minutes + 59) / 60).coerceAtLeast(1)
        val updated = if (neededHours > appended.hours) {
            appended.copy(hours = neededHours)
        } else {
            appended
        }
        if (!writeSchedule(file, updated)) return 0
        // 重新读一遍来分配 id（编号与 plans() 的规则一致：文件名升序 + 文件内顺序）
        reloadIdRefs()
        return idRefs.entries.firstOrNull {
            it.value.file.name.equals(file.name, ignoreCase = true) &&
                it.value.index == updated.activities.lastIndex
        }?.key ?: 0
    }

    /** 改一条计划：文本 + 时长（时长变化把后续活动整体平移）。 */
    override fun updatePlan(entry: PlanEntry): Boolean {
        val ref = idRefs[entry.id] ?: reloadIdRefs()[entry.id] ?: run {
            messages += "updatePlan: unknown plan id ${entry.id}"
            return false
        }
        val sched = readSchedule(ref.file) ?: return false
        if (ref.index !in sched.activities.indices) {
            messages += "updatePlan: plan #${entry.id} vanished (file changed on disk?)"
            return false
        }
        val old = sched.activities[ref.index]
        val text = ImportText.singleLine(entry.activity).ifBlank { old.text }
        val oldMinutes = sched.durationMinutesOf(ref.index)
        val newMinutes = if (entry.minutes > 0) entry.minutes else oldMinutes
        val delta = newMinutes - oldMinutes

        val acts = sched.activities.toMutableList()
        acts[ref.index] = old.copy(text = text)
        if (delta != 0) {
            for (i in ref.index + 1 until acts.size) {
                acts[i] = acts[i].copy(startMin = wrapMinutes(acts[i].startMin + delta))
            }
        }
        // 最后一条的时长由 [Length] Hours 决定（原版格式没有独立时长字段）：
        // 改它的分钟数时只能按整小时调整 Hours，所以是「只能到小时粒度」。
        val updated = if (ref.index == acts.lastIndex && entry.minutes > 0 && delta != 0) {
            val start = acts.last().startMin
            val hours = ((start + entry.minutes + 59) / 60).coerceAtLeast((start + 59) / 60).coerceAtLeast(1)
            sched.copy(activities = acts, hours = hours)
        } else {
            sched.copy(activities = acts)
        }
        if (!writeSchedule(ref.file, updated)) return false
        reloadIdRefs()
        return true
    }

    /** 删一条计划（后续活动开始时刻不动）。 */
    override fun deletePlan(id: Int): Boolean {
        val ref = idRefs[id] ?: reloadIdRefs()[id] ?: run {
            messages += "deletePlan: unknown plan id $id"
            return false
        }
        val sched = readSchedule(ref.file) ?: return false
        if (ref.index !in sched.activities.indices) {
            messages += "deletePlan: plan #$id vanished (file changed on disk?)"
            return false
        }
        val acts = sched.activities.toMutableList()
        acts.removeAt(ref.index)
        if (!writeSchedule(ref.file, sched.copy(activities = acts))) return false
        reloadIdRefs()
        return true
    }

    // ── 计划文件内部 ──

    private val idRefs = LinkedHashMap<Int, PlanRef>()

    private data class PlanRef(val file: File, val index: Int)

    private fun reloadIdRefs(): Map<Int, PlanRef> {
        idRefs.clear()
        var id = 0
        for (f in planFiles()) {
            val sched = readSchedule(f) ?: continue
            for (i in sched.activities.indices) {
                id++
                idRefs[id] = PlanRef(f, i)
            }
        }
        return idRefs
    }

    private fun readSchedule(f: File): PlanSchedule? = try {
        PlanFileCodec.parse(ImportText.decode(f.readBytes()), f.nameWithoutExtension)
    } catch (e: Exception) {
        messages += "plans\\${f.name}: ${e.message}"
        null
    }

    private fun writeSchedule(f: File, sched: PlanSchedule): Boolean = try {
        f.parentFile?.mkdirs()
        val tmp = File(f.parentFile, "${f.name}.tmp")
        tmp.writeText(PlanFileCodec.render(sched), Charsets.UTF_8)
        if (f.exists() && !f.delete()) error("cannot replace ${f.path}")
        if (!tmp.renameTo(f)) {
            tmp.copyTo(f, overwrite = true)
            tmp.delete()
        }
        true
    } catch (e: Exception) {
        messages += "plans\\${f.name}: write failed: ${e.message}"
        false
    }

    private fun sanitizeScheduleName(raw: String): String =
        raw.replace(Regex("""[\\/:*?"<>|]"""), "_").trim().take(80)

    // ══════════════════════════════════════════════════════════════════════
    //  实际学习时间（stats\time.tim）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * `stats\time.tim` 的原始记录（12 字节/条）。
     * 文件不存在 / 长度不是 12 的整数倍时，只解析完整记录。
     */
    fun timeRecords(): List<TimeRecord> {
        val f = File(File(writer.root, "stats"), "time.tim")
        if (!f.isFile) {
            messages += "stats\\time.tim not found: ${f.path}"
            return emptyList()
        }
        val bytes = runCatching { f.readBytes() }.getOrElse {
            messages += "stats\\time.tim: ${it.message}"
            return emptyList()
        }
        val n = bytes.size / TimeRecordCodec.SIZE
        val out = ArrayList<TimeRecord>(n)
        for (i in 0 until n) out += TimeRecordCodec.at(bytes, i)
        return out
    }

    /** 每天的实际学习秒数（`yyyy-MM-dd` → 秒，本地时区）。本类扩展，图更精细。 */
    fun actualSeconds(fromDate: String, toDate: String): Map<String, Long> {
        val from = fromDate.trim()
        val to = toDate.trim()
        val byDate = sortedMapOf<String, Long>()
        for (r in timeRecords()) {
            if (r.startSec <= 0) continue
            val date = dateOfEpochSecond(r.startSec)
            if (from.isNotEmpty() && date < from) continue
            if (to.isNotEmpty() && date > to) continue
            val sec = (r.endSec - r.startSec).coerceAtLeast(0).toLong()
            byDate[date] = (byDate[date] ?: 0L) + sec
        }
        return byDate
    }

    /**
     * 某区间内每天做了多少分钟。
     *
     * 口径：先把当天的记录秒数求和，再 **四舍五入** 到分钟（`(sec + 30) / 60`）。
     * 四舍五入的理由：EXTEST 的 `time.tim` 只有 51 秒（2007-04-09），向下取整会得到
     * 「0 分钟」这种没用的结果；精确秒数用 [actualSeconds] 拿。
     */
    override fun actualMinutes(fromDate: String, toDate: String): Map<String, Int> =
        actualSeconds(fromDate, toDate).mapValues { (_, sec) -> ((sec + 30) / 60).toInt() }

    private fun dateOfEpochSecond(sec: Int): String =
        Instant.ofEpochSecond(sec.toLong()).atZone(ZoneId.systemDefault()).toLocalDate().toString()

    // ══════════════════════════════════════════════════════════════════════
    //  任务记录读写
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 追加一条 57 字节任务记录，并把 `.ptr` 重写成 `[1..n]`。
     *
     * 口径取自 `uTaskManager.AddTaskRecord`：.ptr 写的是**恒等序列**（1..n），
     * 排序版（Value/Time 降序）是 `SaveTasks` 的行为，本模块不冒充排序。
     */
    private fun appendTaskRecord(rec: TaskRecord): Boolean = try {
        val dir = File(writer.root, "tasks")
        dir.mkdirs()
        val file = taskFile()
        val old = if (file.isFile) file.readBytes() else ByteArray(0)
        val n = old.size / TaskRecordCodec.SIZE
        val records = ArrayList<TaskRecord>(n + 1)
        for (i in 0 until n) records += TaskRecordCodec.at(old, i)
        records += rec
        val data = TaskRecordCodec.encode(records)
        writeAtomic(file, data)
        writeAtomic(taskPtrFile(), Int32ArrayFile.encode(records.indices.map { it + 1 }))
        true
    } catch (e: Exception) {
        messages += "tasks\\$taskListName.dat: ${e.message}"
        false
    }

    /** 两阶段写：先写 `.tmp` 再替换，避免半截文件。 */
    private fun writeAtomic(target: File, data: ByteArray) {
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "${target.name}.tmp")
        tmp.writeBytes(data)
        if (target.exists() && !target.delete()) error("cannot replace ${target.path}")
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
    }

    /** 描述文本：`DescTextId` → Text 池成员；读不到返回 ""。 */
    private fun descTextOf(rec: TaskRecord?): String {
        if (rec == null || rec.descTextId <= 0) return ""
        val store = writer as? CollectionStore ?: return ""
        return runCatching { store.textRegistry().memberText(rec.descTextId).trim() }.getOrDefault("")
    }

    /** 原版给任务元素标题加 `Task: ` 前缀；显示时去掉。 */
    private fun stripTaskPrefix(title: String): String {
        val t = title.trim()
        return if (t.startsWith("Task:", ignoreCase = true)) t.substring(5).trim() else t
    }

    // ══════════════════════════════════════════════════════════════════════
    //  日期工具
    // ══════════════════════════════════════════════════════════════════════

    /** `yyyy-MM-dd` / `yyyy/MM/dd` → TDateTime（0 点）；空或非法返回 0.0。 */
    fun parseDate(text: String): Double {
        val iso = isoDateOrNull(text.replace('/', '-')) ?: return 0.0
        return runCatching {
            TDateTime.fromJavaDateTime(LocalDate.parse(iso).atStartOfDay())
        }.getOrDefault(0.0)
    }

    /** TDateTime → `yyyy-MM-dd` */
    fun formatDate(tdt: Double): String =
        TDateTime.toJavaDateTime(Math.floor(tdt)).toLocalDate().toString()

    companion object {
        const val DEFAULT_TASKLIST = "Tasks"

        /** 原版默认一天 16 小时（`uPlanDlg.LoadFromFile` 的兜底值） */
        const val DEFAULT_HOURS = 16

        /** 追加活动没给时长时的默认值 */
        const val DEFAULT_ACTIVITY_MINUTES = 30

        /** 活动行的 flags 位（实测默认 "0"） */
        const val FLAGS_DEFAULT = "0"

        val GLOBAL_PLAN_DIR: File = File("C:\\supermemo\\plans")

        /**
         * 宽松识别日期（接受 `2026-12-05` / `2026/12/5` / `2026.12.05`），
         * 统一返回 `yyyy-MM-dd`；非法返回 null。
         */
        fun isoDateOrNull(text: String): String? {
            val t = text.trim()
            val m = Regex("""^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$""").find(t) ?: return null
            val y = m.groupValues[1].toInt()
            val mo = m.groupValues[2].toInt()
            val d = m.groupValues[3].toInt()
            return try {
                java.time.LocalDate.of(y, mo, d).toString()
            } catch (e: java.time.DateTimeException) {
                null
            }
        }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  数据模型 / 编解码（纯函数，测试可用）
// ══════════════════════════════════════════════════════════════════════════

/** 一条 57 字节任务记录（`uTaskManager.TTaskRecord`，packed）。 */
data class TaskRecord(
    val elementNo: Int,
    val descTextId: Int,
    val introduced: Double,
    val value: Double,
    val deadline: Double,
    val timeHours: Double,
    /** 未解字段 +40，原样保留 */
    val x1: Double = 0.0,
    /** 未解字段 +48，原样保留 */
    val x2: Double = 0.0,
    /** 未解字段 +56，原样保留 */
    val flags: Int = 0
)

object TaskRecordCodec {
    const val SIZE = 57

    fun at(bytes: ByteArray, index: Int): TaskRecord {
        val off = index * SIZE
        require(off + SIZE <= bytes.size) { "task record $index out of range (${bytes.size} bytes)" }
        return TaskRecord(
            elementNo = ByteIO.i32(bytes, off),
            descTextId = ByteIO.i32(bytes, off + 4),
            introduced = ByteIO.f64(bytes, off + 8),
            value = ByteIO.f64(bytes, off + 16),
            deadline = ByteIO.f64(bytes, off + 24),
            timeHours = ByteIO.f64(bytes, off + 32),
            x1 = ByteIO.f64(bytes, off + 40),
            x2 = ByteIO.f64(bytes, off + 48),
            flags = ByteIO.u8(bytes, off + 56)
        )
    }

    /** 解析整个 `.dat`；末尾不足 57 字节的残片丢掉。 */
    fun parse(bytes: ByteArray): List<TaskRecord> {
        val n = bytes.size / SIZE
        val out = ArrayList<TaskRecord>(n)
        for (i in 0 until n) out += at(bytes, i)
        return out
    }

    fun encode(records: List<TaskRecord>): ByteArray {
        val out = ByteArray(records.size * SIZE)
        for ((i, r) in records.withIndex()) {
            val off = i * SIZE
            ByteIO.putI32(out, off, r.elementNo)
            ByteIO.putI32(out, off + 4, r.descTextId)
            ByteIO.putF64(out, off + 8, r.introduced)
            ByteIO.putF64(out, off + 16, r.value)
            ByteIO.putF64(out, off + 24, r.deadline)
            ByteIO.putF64(out, off + 32, r.timeHours)
            ByteIO.putF64(out, off + 40, r.x1)
            ByteIO.putF64(out, off + 48, r.x2)
            ByteIO.putU8(out, off + 56, r.flags and 0xFF)
        }
        return out
    }
}

/** `stats\time.tim` 的一条（12 字节）。 */
data class TimeRecord(val startSec: Int, val endSec: Int, val reserved: Long)

object TimeRecordCodec {
    const val SIZE = 12

    fun at(bytes: ByteArray, index: Int): TimeRecord {
        val off = index * SIZE
        require(off + SIZE <= bytes.size) { "time record $index out of range (${bytes.size} bytes)" }
        return TimeRecord(
            startSec = ByteIO.u32(bytes, off).let { if (it > Int.MAX_VALUE) Int.MAX_VALUE else it.toInt() },
            endSec = ByteIO.u32(bytes, off + 4).let { if (it > Int.MAX_VALUE) Int.MAX_VALUE else it.toInt() },
            reserved = ByteIO.u32(bytes, off + 8)
        )
    }

    fun encode(records: List<TimeRecord>): ByteArray {
        val out = ByteArray(records.size * SIZE)
        for ((i, r) in records.withIndex()) {
            val off = i * SIZE
            ByteIO.putU32(out, off, r.startSec.toLong() and 0xFFFFFFFFL)
            ByteIO.putU32(out, off + 4, r.endSec.toLong() and 0xFFFFFFFFL)
            ByteIO.putU32(out, off + 8, r.reserved and 0xFFFFFFFFL)
        }
        return out
    }
}

/** 一条计划活动：`ActivityN=<flags> <HH:MM> <文本>` */
data class PlanActivity(val flags: String, val startMin: Int, val text: String) {
    /** `HH:MM` */
    fun startHhMm(): String {
        val m = wrapMinutes(startMin)
        return pad2(m / 60) + ":" + pad2(m % 60)
    }
}

/** 一个日程文件（= 原版 `plans\<name>.txt`）。 */
data class PlanSchedule(
    val name: String,
    val hours: Int,
    val activities: List<PlanActivity>,
    /** 未知键/行，原样保留在文件末尾 */
    val extras: List<String> = emptyList()
) {
    /**
     * 第 [index] 条活动占的分钟数：下一条开始 − 本条开始（跨午夜回绕）；
     * 最后一条 = `Hours*60 − 开始`（负值夹到 0，例如开始时刻超过一天长度时）。
     */
    fun durationMinutesOf(index: Int): Int {
        if (index !in activities.indices) return 0
        val start = activities[index].startMin
        if (index + 1 < activities.size) {
            var next = activities[index + 1].startMin
            if (next < start) next += 24 * 60
            return (next - start).coerceAtLeast(0)
        }
        return (hours * 60 - start).coerceAtLeast(0)
    }

    /** 追加新活动时的开始时刻 = 现有活动里**最晚的结束时刻**（跨午夜按回绕处理）。 */
    fun nextStartMinute(): Int {
        var end = 0
        for (i in activities.indices) {
            val e = activities[i].startMin + durationMinutesOf(i)
            if (e > end) end = e
        }
        return wrapMinutes(end)
    }

    /** 已知的活动总分钟数 */
    fun totalMinutes(): Int = activities.indices.sumOf { durationMinutesOf(it) }
}

/**
 * 计划文件文本格式（`uPlanDlg.LoadFromFile` / `SaveCurrent` 的转译）。
 *
 * ```
 * [Length]
 * Hours=16
 * [Schedule]
 * Activity1=0 00:00 Read a book
 * Activity2=0 01:30 Write report
 * ```
 *
 * 解析规则与参考实现一致：
 *   · 行先 trim，空行跳过；
 *   · `[Section]` 切段（大小写不敏感）；
 *   · `[Length] Hours=…` 解析小时数（非法值退回 16）；
 *   · `[Schedule]` 下 `Activity*` 解析 `<flags> <HH:MM> <文本>`——
 *     第一个 token 是 flags，第二个是开始时刻；拿不到合法 HH:MM 时整行当纯文本、开始 0；
 *   · 其余键一律进 `extras`，写回时原样附在文件末尾（不丢未知字段）。
 */
object PlanFileCodec {

    fun parse(text: String, name: String): PlanSchedule {
        var hours = PlanService.DEFAULT_HOURS
        val acts = ArrayList<PlanActivity>()
        val extras = ArrayList<String>()
        var section = ""

        for (rawLine in text.replace("\r\n", "\n").replace('\r', '\n').split('\n')) {
            val line = rawLine.trim()
            if (line.isEmpty()) continue
            if (line.length >= 2 && line.startsWith("[") && line.endsWith("]")) {
                section = line.substring(1, line.length - 1).trim().lowercase()
                continue
            }
            val eq = line.indexOf('=')
            if (eq < 0) {
                extras += line
                continue
            }
            val key = line.substring(0, eq).trim()
            val value = line.substring(eq + 1).trim()
            if (section == "length" && key.equals("Hours", ignoreCase = true)) {
                hours = value.toIntOrNull()?.takeIf { it in 1..24 } ?: PlanService.DEFAULT_HOURS
                continue
            }
            if (section == "schedule" && key.uppercase().startsWith("ACTIVITY")) {
                acts += parseActivity(value)
                continue
            }
            extras += line
        }
        return PlanSchedule(name = name, hours = hours, activities = acts, extras = extras)
    }

    private fun parseActivity(value: String): PlanActivity {
        var flags = ""
        var time = ""
        var text = ""
        var rest = value
        val sp = rest.indexOf(' ')
        if (sp > 0) {
            flags = rest.substring(0, sp)
            rest = rest.substring(sp + 1).trim()
            val sp2 = rest.indexOf(' ')
            if (sp2 > 0) {
                time = rest.substring(0, sp2)
                text = rest.substring(sp2 + 1).trim()
            } else {
                time = rest
            }
        } else {
            text = rest
        }
        val start = parseHhMm(time)
        if (start < 0) {
            // 没时间就当成纯文本（参考实现同口径）
            if (text.isEmpty()) text = value
            return PlanActivity(flags = flags, startMin = 0, text = text.trim())
        }
        return PlanActivity(flags = flags, startMin = start, text = text.trim())
    }

    fun render(sched: PlanSchedule): String {
        val sb = StringBuilder()
        sb.append("[Length]\r\n")
        sb.append("Hours=").append(sched.hours).append("\r\n")
        sb.append("[Schedule]\r\n")
        for ((i, a) in sched.activities.withIndex()) {
            sb.append("Activity").append(i + 1).append('=')
                .append(a.flags.ifBlank { PlanService.FLAGS_DEFAULT }).append(' ')
                .append(a.startHhMm()).append(' ')
                .append(a.text).append("\r\n")
        }
        for (e in sched.extras) sb.append(e).append("\r\n")
        return sb.toString()
    }

    /** `HH:MM` → 0..1439；非法返回 -1。 */
    fun parseHhMm(s: String): Int {
        val t = s.trim()
        val colon = t.indexOf(':')
        if (colon <= 0) return -1
        val h = t.substring(0, colon).trim().toIntOrNull() ?: return -1
        val m = t.substring(colon + 1).trim().toIntOrNull() ?: return -1
        if (h !in 0..23 || m !in 0..59) return -1
        return h * 60 + m
    }
}

internal fun pad2(v: Int): String = if (v < 10) "0$v" else v.toString()

internal fun wrapMinutes(m: Int): Int {
    var v = m % (24 * 60)
    if (v < 0) v += 24 * 60
    return v
}

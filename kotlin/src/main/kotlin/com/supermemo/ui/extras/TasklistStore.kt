package com.supermemo.ui.extras

import java.io.File
import java.nio.charset.Charset
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  任务列表属性编辑器（uTasklistEditor 20h）的纯逻辑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ⚠ 先纠正任务书里的一处描述：`uTasklistEditor` **不是**编辑
 * `tasks\<list>.dat`（那是 57 字节的任务记录，M 模块的 `PlanService` 已经做了），
 * 它编辑的是 **`registry\tasklist.dat`**，每个任务列表一条 **29 字节**记录：
 *
 * ```
 *   +0   i32    列表名在 registry\Tasklist.rtx 里的文本 ID（实测 1 = "Tasks"）
 *   +4   i32    未解（0）
 *   +8   f64    默认 Value（实测 100.0）
 *   +16  f64    默认 Time（实测 1.0）
 *   +24  5 字节 未解（0）
 * ```
 * `registry\Tasklist.rtx` 是单条文本池记录：`"Tasks\0" + int32(1) + 0x01`。
 *
 * 本类按这个真实格式读写：
 *   · 只改 +8 / +16 两个 double，其余字节原样保留（原子替换整文件）；
 *   · Priority 是**推导值**（Value / Time，Value ≤ 0 显示 max），与原版只读一致；
 *   · Category（概念关联）字段**没有解出来** —— 原版也明说
 *     `CategoryEdit` 只显示 "(category not decoded)"，点 Concept 只给提示。
 *     这里同样不伪造、不写盘（报告列为降级项）。
 */
data class TasklistRecord(
    val nameId: Int,
    /** +4 未解，原样保留 */
    val unknown4: Int,
    val value: Double,
    val time: Double,
    /** +24 的 5 个未解字节，原样保留 */
    val tail: ByteArray
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is TasklistRecord) return false
        return nameId == other.nameId && unknown4 == other.unknown4 &&
            value == other.value && time == other.time && tail.contentEquals(other.tail)
    }

    override fun hashCode(): Int {
        var r = nameId
        r = 31 * r + unknown4
        r = 31 * r + value.hashCode()
        r = 31 * r + time.hashCode()
        r = 31 * r + tail.contentHashCode()
        return r
    }
}

object TasklistCodec {
    const val SIZE = 29
    const val OFF_NAME_ID = 0
    const val OFF_VALUE = 8
    const val OFF_TIME = 16
    const val TAIL_OFF = 24
    const val TAIL_LEN = 5

    fun parse(bytes: ByteArray): List<TasklistRecord> {
        val n = bytes.size / SIZE
        val out = ArrayList<TasklistRecord>(n)
        for (i in 0 until n) out += at(bytes, i)
        return out
    }

    fun at(bytes: ByteArray, index: Int): TasklistRecord {
        val off = index * SIZE
        require(off + SIZE <= bytes.size) { "tasklist record $index 越界（文件 ${bytes.size} 字节）" }
        return TasklistRecord(
            nameId = i32(bytes, off + OFF_NAME_ID),
            unknown4 = i32(bytes, off + 4),
            value = f64(bytes, off + OFF_VALUE),
            time = f64(bytes, off + OFF_TIME),
            tail = bytes.copyOfRange(off + TAIL_OFF, off + TAIL_OFF + TAIL_LEN)
        )
    }

    /** 只改一条记录的 value/time，其余字节一个不动。 */
    fun patchValueTime(bytes: ByteArray, index: Int, value: Double, time: Double): ByteArray {
        val off = index * SIZE
        require(off + SIZE <= bytes.size) { "tasklist record $index 越界" }
        val out = bytes.copyOf()
        putF64(out, off + OFF_VALUE, value)
        putF64(out, off + OFF_TIME, time)
        return out
    }

    fun encode(records: List<TasklistRecord>): ByteArray {
        val out = ByteArray(records.size * SIZE)
        for ((i, r) in records.withIndex()) {
            val off = i * SIZE
            putI32(out, off + OFF_NAME_ID, r.nameId)
            putI32(out, off + 4, r.unknown4)
            putF64(out, off + OFF_VALUE, r.value)
            putF64(out, off + OFF_TIME, r.time)
            for (k in 0 until TAIL_LEN) {
                out[off + TAIL_OFF + k] = r.tail.getOrElse(k) { 0 }
            }
        }
        return out
    }

    fun i32(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xFF) or
            ((b[off + 1].toInt() and 0xFF) shl 8) or
            ((b[off + 2].toInt() and 0xFF) shl 16) or
            ((b[off + 3].toInt() and 0xFF) shl 24)

    fun f64(b: ByteArray, off: Int): Double =
        java.lang.Double.longBitsToDouble(
            (0 until 8).fold(0L) { acc, i -> acc or ((b[off + i].toLong() and 0xFF) shl (8 * i)) }
        )

    fun putI32(b: ByteArray, off: Int, v: Int) {
        for (i in 0..3) b[off + i] = ((v ushr (8 * i)) and 0xFF).toByte()
    }

    fun putF64(b: ByteArray, off: Int, v: Double) {
        val bits = java.lang.Double.doubleToLongBits(v)
        for (i in 0..7) b[off + i] = ((bits ushr (8 * i)) and 0xFF).toByte()
    }
}

/** 编辑器读到的状态。 */
data class TasklistState(
    val exists: Boolean,
    val name: String,
    val records: List<TasklistRecord>,
    val dataFile: File,
    val rtxFile: File,
    val message: String
) {
    val first: TasklistRecord? get() = records.firstOrNull()
}

class TasklistStore(val collectionRoot: File) {

    val dataFile: File = File(File(collectionRoot, "registry"), "tasklist.dat")
    val rtxFile: File = File(File(collectionRoot, "registry"), "Tasklist.rtx")

    fun read(): TasklistState {
        if (!dataFile.isFile) {
            return TasklistState(
                exists = false,
                name = "(no registry\\tasklist.dat)",
                records = emptyList(),
                dataFile = dataFile,
                rtxFile = rtxFile,
                message = "集合里没有 registry/tasklist.dat：$dataFile"
            )
        }
        val bytes = runCatching { dataFile.readBytes() }.getOrElse {
            return TasklistState(false, "读取失败", emptyList(), dataFile, rtxFile, it.message ?: "读失败")
        }
        val records = runCatching { TasklistCodec.parse(bytes) }.getOrElse {
            return TasklistState(
                false, "解析失败", emptyList(), dataFile, rtxFile,
                "tasklist.dat 不是 29 字节记录的整数倍：${bytes.size} 字节"
            )
        }
        val name = readPoolName() ?: "Tasks"
        return TasklistState(
            exists = true,
            name = name,
            records = records,
            dataFile = dataFile,
            rtxFile = rtxFile,
            message = "读取 ${records.size} 条任务列表记录（$dataFile）"
        )
    }

    /** 读 Tasklist.rtx 的第一条 NUL 结尾字符串（CP936 → Unicode，与原版一致）。 */
    fun readPoolName(): String? {
        if (!rtxFile.isFile) return null
        val bytes = runCatching { rtxFile.readBytes() }.getOrNull() ?: return null
        val end = bytes.indexOfFirst { it == 0.toByte() }
        val len = if (end < 0) bytes.size else end
        if (len <= 0) return null
        val raw = bytes.copyOfRange(0, len)
        val gb = runCatching { String(raw, Charset.forName("GB18030")).trim() }.getOrNull()
        if (!gb.isNullOrBlank() && '\uFFFD' !in gb) return gb
        return runCatching { String(raw, Charsets.UTF_8).trim() }.getOrNull()?.takeIf { it.isNotBlank() }
    }

    /**
     * 保存一条记录的 Value/Time。
     *
     * @return 保存结果消息；失败返回 [SaveOutcome.ok] = false（不抛异常）
     */
    fun save(index: Int, value: Double, time: Double): SaveOutcome {
        val state = read()
        if (!state.exists) return SaveOutcome(false, state.message, null)
        if (index !in state.records.indices) return SaveOutcome(false, "记录下标越界", null)
        if (!value.isFinite() || !time.isFinite()) return SaveOutcome(false, "Value/Time 必须是有限数", null)
        val old = runCatching { dataFile.readBytes() }.getOrNull()
            ?: return SaveOutcome(false, "读不到 $dataFile", null)
        val patched = TasklistCodec.patchValueTime(old, index, value, time)
        val ok = commitFile(dataFile, patched)
        val msg = if (ok) {
            String.format(Locale.ROOT, "已保存 value=%s time=%s", fmt(value), fmt(time))
        } else {
            "写不进 $dataFile"
        }
        return SaveOutcome(ok, msg, dataFile)
    }

    /** 原版 `RefreshPriority`：Value ≤ 0 → max；Time > 0 → Value/Time；否则 max。 */
    fun priorityText(value: Double, time: Double): String = when {
        value <= 0.0 -> "max"
        time > 0.0 -> fmt(value / time)
        else -> "max"
    }

    fun fmt(v: Double): String {
        if (v == v.toLong().toDouble()) return v.toLong().toString()
        return String.format(Locale.ROOT, "%.2f", v).trimEnd('0').trimEnd('.')
    }

    companion object {
        /** 原版默认（Value=100, Time=1）。 */
        const val DEFAULT_VALUE = 100.0
        const val DEFAULT_TIME = 1.0
    }
}

data class SaveOutcome(val ok: Boolean, val message: String, val file: File?)

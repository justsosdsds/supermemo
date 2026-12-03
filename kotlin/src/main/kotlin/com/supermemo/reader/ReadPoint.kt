package com.supermemo.reader

import com.supermemo.core.CollectionWriter
import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ComponentGroup
import com.supermemo.data.ElementTable
import com.supermemo.engine.clearReadPoint as clearReadPointTx
import com.supermemo.engine.putReadPoint
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  阅读点（ReadPoint）—— `info/compon.dat` 组件组参数块
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 字段（相对**参数块**起点；参数块 = 组件组头 11 字节之后，实测 skip = 43）：
 * ```
 *   +23  u8   Scaled            原版恒 1
 *   +24  i32  ReadPointStart    正文纯文本字符偏移（Extractor 口径：stripTags 之后的码点）
 *   +28  u16  ReadPointLength   选中长度（0/1 都算「只有光标」）
 *   +30  u8   ReadPointComponent 组件号，1 基；0 = 没有阅读点
 *   +35  i32  ReadPointScrollTop HTML 组件的 scrollTop
 * ```
 * 证据：`READING_POSITION_RE.md` / `READPOINT_WRITE_TIMING.md`（改文件→打开看光标；
 * 以及 `sm19.exe` 里 `ReadPointStart=` 等字符串与序列化函数）。
 *
 * 写侧走 `TxScope2.putReadPoint`（两阶段提交、参数块原地覆盖，组长度不变）；
 * 本文件的 [ReadPointCodec] 只做字节解析/编码，用于**读**（读侧没有对应 API）与单测。
 */
data class ReadPoint(
    val start: Int = 0,
    val length: Int = 0,
    val component: Int = 0,
    val scrollTop: Int = 0,
    val scaled: Int = 1
) {
    val isSet: Boolean get() = component != 0 || start != 0 || length != 0 || scrollTop != 0
    val isSelection: Boolean get() = length > 1

    companion object {
        val NONE = ReadPoint()
    }
}

object ReadPointCodec {

    /** 参数块最短长度：要能覆盖到 +35..+38 */
    const val MIN_RESERVED = Compon.RP_SCROLL + 4

    /** 组件组参数块的绝对起点 = 组起点 + 11。 */
    const val RESERVED_OFFSET = 11

    /** 从已解析的组件组里取阅读点；参数块太短 → null。 */
    fun of(group: ComponentGroup): ReadPoint? {
        if (group.skip < MIN_RESERVED || group.reserved.size < MIN_RESERVED) return null
        val r = group.reserved
        return ReadPoint(
            start = ByteIO.i32(r, Compon.RP_START),
            length = ByteIO.u16(r, Compon.RP_LENGTH),
            component = ByteIO.u8(r, Compon.RP_COMPONENT),
            scrollTop = ByteIO.i32(r, Compon.RP_SCROLL),
            scaled = ByteIO.u8(r, Compon.RP_SCALED)
        )
    }

    /** 从 compon.dat 的 [groupPos] 取阅读点；pos 非法 / magic 不符 → null。 */
    fun read(componData: ByteArray, groupPos: Int): ReadPoint? {
        val group = ComponCodec.parseGroup(componData, groupPos) ?: return null
        return of(group)
    }

    /**
     * 原地把阅读点写进 compon.dat 的副本。
     *
     * @return 新缓冲区；参数块不足 [MIN_RESERVED] 字节 / 组不合法 → null（调用方不该写盘）
     */
    fun writeInto(componData: ByteArray, groupPos: Int, rp: ReadPoint): ByteArray? {
        val group = ComponCodec.parseGroup(componData, groupPos) ?: return null
        if (group.skip < MIN_RESERVED || group.reserved.size < MIN_RESERVED) return null
        val out = componData.copyOf()
        val base = groupPos + RESERVED_OFFSET
        if (base + group.skip > out.size) return null
        ByteIO.putU8(out, base + Compon.RP_SCALED, 1)
        ByteIO.putI32(out, base + Compon.RP_START, rp.start)
        ByteIO.putU16(out, base + Compon.RP_LENGTH, rp.length.coerceIn(0, 0xFFFF))
        ByteIO.putU8(out, base + Compon.RP_COMPONENT, rp.component.coerceIn(0, 0xFF))
        ByteIO.putI32(out, base + Compon.RP_SCROLL, rp.scrollTop)
        return out
    }

    // ── 集合级读写（不依赖 CollectionStore 是否 loaded）────────────────────

    /** 元素的组件组偏移（`ElementInfo +6`）；元素不存在 / 空槽 → -1。 */
    fun componPosOf(collectionRoot: File, slot: Int): Int {
        val info = File(collectionRoot, "info${File.separator}ElementInfo.dat")
        if (!info.isFile) return -1
        val table = runCatching { ElementTable(info.readBytes()) }.getOrNull() ?: return -1
        val e = runCatching { table.info(slot) }.getOrNull() ?: return -1
        return e.componPos
    }

    /** 从磁盘读某元素的阅读点（直接读 `info/compon.dat`）。 */
    fun readFromDisk(collectionRoot: File, slot: Int): ReadPoint? {
        val pos = componPosOf(collectionRoot, slot)
        if (pos < 0) return null
        val compon = File(collectionRoot, "info${File.separator}compon.dat")
        if (!compon.isFile) return null
        return read(runCatching { compon.readBytes() }.getOrNull() ?: return null, pos)
    }
}

/**
 * 写阅读点（两阶段提交）。
 *
 * ⚠ 元素必须已经有组件组（先写过正文）；否则 `putReadPoint` 会抛异常（没有可写的参数块）。
 * @return true = 已提交
 */
fun saveReadPoint(writer: CollectionWriter, slot: Int, rp: ReadPoint): Boolean {
    if (slot <= 0) return false
    return try {
        writer.transaction {
            putReadPoint(slot, rp.start, rp.length, rp.component, rp.scrollTop)
        }
        true
    } catch (_: Exception) {
        false
    }
}

/** 清阅读点（Component = 0 表示没有阅读点，与 `EdReadPointClear` 一致）。 */
fun clearReadPoint(writer: CollectionWriter, slot: Int): Boolean {
    if (slot <= 0) return false
    return try {
        writer.transaction { clearReadPointTx(slot) }
        true
    } catch (_: Exception) {
        false
    }
}

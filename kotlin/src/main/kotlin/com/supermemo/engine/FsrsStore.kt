package com.supermemo.engine

import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsParams
import com.supermemo.core.FsrsStore
import com.supermemo.data.ByteIO
import com.supermemo.data.CommitResult
import com.supermemo.data.FileWrite
import com.supermemo.data.TwoPhaseCommit
import java.io.File
import java.io.IOException

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  FsrsStoreImpl —— FSRS 卡片状态 + 参数集的独立持久化
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么不写进原版 118 字节元素记录：那些空隙到底「没用」还是「我们没解出」
 * 没有证据（UNKNOWN_FIELDS_REPORT.md）。所以 FSRS 状态单独存一个文件，
 * 原版字段一个字节都不碰。
 *
 * ── 文件一：`info/fsrs.dat`（每卡 32 字节，整文件重写） ──────────────────
 * ```
 *   文件头 16 字节：
 *     +0  char[4] magic  = "FSRS"
 *     +4  u16     version = 1
 *     +6  u16     recordSize = 32
 *     +8  u32     count
 *     +12 u32     reserved = 0
 *   每条 32 字节：
 *     +0  i32 slot
 *     +4  f64 stability
 *     +12 f64 difficulty
 *     +20 u16 reps
 *     +22 u16 lapses
 *     +24 i32 lastReviewDay     （0-based 集合日号，与 workload.dat 一致）
 *     +28 u16 lastGrade         （FSRS 1..4）
 *     +30 u16 reserved
 * ```
 * 小端；记录按 slot 升序写（确定性字节，便于 diff / SHA-256 对比）。
 *
 * ── 文件二：`info/fsrs_params.dat`（参数拟合结果） ───────────────────────
 * ```
 *   文件头 32 字节：
 *     +0  char[4] magic = "FSRP"
 *     +4  u16 version = 1
 *     +6  u16 recordSize = 8
 *     +8  u32 count = 21
 *     +12 u32 reserved = 0
 *     +16 f64 fittedAt       （TDateTime；0 = 未拟合 / 未知）
 *     +24 u32 reviewCount    （参与拟合的复习记录数）
 *     +28 u32 reserved = 0
 *   之后 21 × f64（w[0..20]，小端）
 * ```
 * 参数文件与卡片文件分开：优化器只碰参数，卡片状态由调度器写，互不干扰。
 *
 * ── 为什么放 `info/fsrs.dat` 而不是子目录（安全性实测） ─────────────────
 * 原版程序（sm19src/sm19.exe，Lazarus 重建版）对 `info/` 的枚举只有：
 *   1. Recovery → Make a backup：`FindFirst(info\*.dat)` 后**原样复制**到
 *      `recover\backup_<时间戳>\`（不解析内容）；
 *   2. Recovery → Verify filespace / 集合属性：递归**统计文件数与字节数**；
 *   3. DeleteGarbage：只删 `*.smops.tmp`。
 * 没有任何路径会解析未知的 `.dat`，也没有"只允许固定清单"的校验。
 *
 * 实测（2026-12-03，C:\sm19probe\KT_FSRS_SAFE，200 字节乱填的 fsrs.dat）：
 *   · `sm19.exe --browser=... --browser-exit=1` → exit 0，11 条元素正常读出，
 *     fsrs.dat SHA-256 前后一致、长度 200；
 *   · `sm19.exe --open=...` 打开主窗口 8 秒后 CloseMainWindow → exit 0，
 *     fsrs.dat 同样一字节未变。
 * 所以默认路径用 `info/fsrs.dat` 是安全的。若以后发现风险，可构造
 * `FsrsStoreImpl(root, cardsRelativePath = "info/fsrs/state.dat")` 改到子目录
 * （原版的 `info\*.dat` 枚举扫不到子目录）。
 *
 * ── 写盘：整文件重写 + 两阶段提交 ────────────────────────────────────────
 * 复用 [TwoPhaseCommit]：先写 `<path>.tmp`，全部就绪后再 rename 覆盖；
 * 任一步失败都回滚，原文件字节不变。`save` 失败抛 [IOException]，调用方
 * 可据此判断（文件仍是旧内容）。
 */
class FsrsStoreImpl(
    /** 集合根目录（含 info/） */
    val root: File,
    /**
     * 测试注入：替换两阶段提交动作。默认 null = [TwoPhaseCommit.commit]。
     * 单测可以用它模拟"写盘抛异常"，断言原文件一字节不动。
     */
    private val commitOverride: ((List<FileWrite>) -> CommitResult)? = null,
    /** 卡片文件相对路径（默认 info/fsrs.dat；可改为 info/fsrs/state.dat） */
    val cardsRelativePath: String = DEFAULT_CARDS_PATH,
    /** 参数文件相对路径 */
    val paramsRelativePath: String = DEFAULT_PARAMS_PATH
) : FsrsStore {

    /** 卡片状态文件 */
    val cardsFile: File get() = resolve(cardsRelativePath)

    /** 参数集文件 */
    val paramsFile: File get() = resolve(paramsRelativePath)

    private fun resolve(rel: String): File = File(root, rel.replace('/', File.separatorChar))

    // ══════════════════════════════════════════════════════════════════════
    //  FsrsStore：卡片
    // ══════════════════════════════════════════════════════════════════════

    override fun load(slot: Int): FsrsCard? = loadAll()[slot]

    /**
     * 读整个文件。文件不存在 / 头不合法 / 记录被截断 → 返回空 Map（不抛异常）。
     * 每次调用都重读磁盘，避免多实例（调度器 + 优化器 + UI）看到陈旧缓存。
     */
    override fun loadAll(): Map<Int, FsrsCard> {
        val file = cardsFile
        if (!file.isFile) return emptyMap()
        val bytes = runCatching { file.readBytes() }.getOrNull() ?: return emptyMap()
        return decodeCards(bytes)
    }

    /** 单卡：读现有文件 → upsert → 整文件重写（两阶段）。失败抛 IOException。 */
    override fun save(card: FsrsCard) = saveAll(listOf(card))

    /** 批量 upsert（不删除未列出的卡；删除请用 [delete]）。 */
    override fun saveAll(cards: Collection<FsrsCard>) {
        if (cards.isEmpty()) return
        val all = LinkedHashMap(loadAll())
        for (c in cards) all[c.slot] = c
        writeCards(all)
    }

    /** 删一张卡（文件里没有它 = 无操作）。 */
    override fun delete(slot: Int) {
        val all = LinkedHashMap(loadAll())
        if (!all.containsKey(slot)) return
        all.remove(slot)
        writeCards(all)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  参数集（契约之外的扩展，给 FsrsOptimizer / 设置面板用）
    // ══════════════════════════════════════════════════════════════════════

    /** 读参数；文件不存在 / 损坏 → null（调用方回退到 FsrsParams.DEFAULT） */
    fun loadParams(): FsrsParams? = loadParamsMeta()?.params

    /** 读参数 + 拟合元信息；文件不存在 / 损坏 → null */
    fun loadParamsMeta(): FsrsParamsMeta? {
        val file = paramsFile
        if (!file.isFile) return null
        val bytes = runCatching { file.readBytes() }.getOrNull() ?: return null
        if (bytes.size < PARAM_HEADER_SIZE + PARAM_COUNT * 8) return null
        if (String(bytes, 0, 4, Charsets.US_ASCII) != PARAMS_MAGIC) return null
        if (ByteIO.u16(bytes, 4) != 1) return null
        if (ByteIO.u16(bytes, 6) != 8) return null
        if (ByteIO.i32(bytes, 8) != PARAM_COUNT) return null

        val fittedAt = ByteIO.f64(bytes, 16)
        val reviewCount = ByteIO.i32(bytes, 24)
        val w = DoubleArray(PARAM_COUNT) { i -> ByteIO.f64(bytes, PARAM_HEADER_SIZE + i * 8) }
        if (w.any { !it.isFinite() }) return null
        return FsrsParamsMeta(FsrsParams(w), fittedAt, reviewCount)
    }

    /**
     * 写参数集。返回 true = 已落盘；false = 提交失败（原文件不动）。
     * 写失败不抛异常，方便优化器在 UI 里展示错误。
     */
    fun saveParams(
        params: FsrsParams,
        fittedAt: Double = 0.0,
        reviewCount: Int = 0
    ): Boolean {
        val bytes = encodeParams(params, fittedAt, reviewCount)
        val result = runCatching { commitFiles(listOf(FileWrite(paramsFile, bytes))) }.getOrNull()
        return result?.ok == true
    }

    /** 删除参数文件（下次 loadParams 回退默认）。 */
    fun deleteParams(): Boolean {
        val file = paramsFile
        if (!file.exists()) return true
        return runCatching { file.delete() }.getOrDefault(false)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  编解码
    // ══════════════════════════════════════════════════════════════════════

    private fun writeCards(cards: Map<Int, FsrsCard>) {
        val bytes = encodeCards(cards)
        val result = commitFiles(listOf(FileWrite(cardsFile, bytes)))
        if (!result.ok) {
            throw IOException(
                "FsrsStore: writing ${cardsFile.name} failed: ${result.error}; " +
                    "old file is untouched"
            )
        }
    }

    private fun commitFiles(files: List<FileWrite>): CommitResult =
        commitOverride?.invoke(files) ?: TwoPhaseCommit.commit(files)

    private fun encodeCards(cards: Map<Int, FsrsCard>): ByteArray {
        val ordered = cards.values
            .filter { it.slot > 0 }
            .sortedBy { it.slot }
        val out = ByteArray(HEADER_SIZE + RECORD_SIZE * ordered.size)
        out[0] = 'F'.code.toByte()
        out[1] = 'S'.code.toByte()
        out[2] = 'R'.code.toByte()
        out[3] = 'S'.code.toByte()
        ByteIO.putU16(out, 4, 1)                 // version
        ByteIO.putU16(out, 6, RECORD_SIZE)       // recordSize
        ByteIO.putI32(out, 8, ordered.size)      // count
        ByteIO.putI32(out, 12, 0)                // reserved

        var off = HEADER_SIZE
        for (c in ordered) {
            require(c.stability.isFinite() && c.difficulty.isFinite()) {
                "FsrsStore: card ${c.slot} has non-finite state " +
                    "(S=${c.stability}, D=${c.difficulty})"
            }
            ByteIO.putI32(out, off, c.slot)
            ByteIO.putF64(out, off + 4, c.stability)
            ByteIO.putF64(out, off + 12, c.difficulty)
            ByteIO.putU16(out, off + 20, c.reps.coerceIn(0, 0xFFFF))
            ByteIO.putU16(out, off + 22, c.lapses.coerceIn(0, 0xFFFF))
            ByteIO.putI32(out, off + 24, c.lastReviewDay)
            ByteIO.putU16(out, off + 28, c.lastGrade.coerceIn(0, 0xFFFF))
            ByteIO.putU16(out, off + 30, 0)       // reserved
            off += RECORD_SIZE
        }
        return out
    }

    /** 解析卡片文件；任何结构问题都只丢弃坏记录，不抛异常。 */
    private fun decodeCards(bytes: ByteArray): Map<Int, FsrsCard> {
        if (bytes.size < HEADER_SIZE) return emptyMap()
        if (String(bytes, 0, 4, Charsets.US_ASCII) != CARDS_MAGIC) return emptyMap()
        if (ByteIO.u16(bytes, 4) != 1) return emptyMap()
        if (ByteIO.u16(bytes, 6) != RECORD_SIZE) return emptyMap()

        val declared = ByteIO.i32(bytes, 8)
        val available = (bytes.size - HEADER_SIZE) / RECORD_SIZE
        val count = minOf(declared.coerceAtLeast(0), available)
        val out = LinkedHashMap<Int, FsrsCard>(count * 2)
        for (i in 0 until count) {
            val off = HEADER_SIZE + i * RECORD_SIZE
            val slot = ByteIO.i32(bytes, off)
            if (slot <= 0) continue
            val stability = ByteIO.f64(bytes, off + 4)
            val difficulty = ByteIO.f64(bytes, off + 12)
            if (!stability.isFinite() || !difficulty.isFinite()) continue
            out[slot] = FsrsCard(
                slot = slot,
                stability = stability,
                difficulty = difficulty,
                reps = ByteIO.u16(bytes, off + 20),
                lapses = ByteIO.u16(bytes, off + 22),
                lastReviewDay = ByteIO.i32(bytes, off + 24),
                lastGrade = ByteIO.u16(bytes, off + 28)
            )
        }
        return out
    }

    private fun encodeParams(params: FsrsParams, fittedAt: Double, reviewCount: Int): ByteArray {
        val out = ByteArray(PARAM_HEADER_SIZE + PARAM_COUNT * 8)
        out[0] = 'F'.code.toByte()
        out[1] = 'S'.code.toByte()
        out[2] = 'R'.code.toByte()
        out[3] = 'P'.code.toByte()
        ByteIO.putU16(out, 4, 1)
        ByteIO.putU16(out, 6, 8)
        ByteIO.putI32(out, 8, PARAM_COUNT)
        ByteIO.putI32(out, 12, 0)
        ByteIO.putF64(out, 16, if (fittedAt.isFinite()) fittedAt else 0.0)
        ByteIO.putI32(out, 24, reviewCount)
        ByteIO.putI32(out, 28, 0)
        for (i in 0 until PARAM_COUNT) {
            require(params.w[i].isFinite()) {
                "FsrsStore: parameter w[$i] is not finite (${params.w[i]})"
            }
            ByteIO.putF64(out, PARAM_HEADER_SIZE + i * 8, params.w[i])
        }
        return out
    }

    companion object {
        const val DEFAULT_CARDS_PATH = "info/fsrs.dat"
        const val DEFAULT_PARAMS_PATH = "info/fsrs_params.dat"

        const val CARDS_MAGIC = "FSRS"
        const val PARAMS_MAGIC = "FSRP"
        const val HEADER_SIZE = 16
        const val RECORD_SIZE = 32
        const val PARAM_HEADER_SIZE = 32
        const val PARAM_COUNT = Fsrs.PARAM_COUNT

        /** 打开集合根目录（不检查目录是否存在——读缺失文件返回空） */
        @JvmStatic
        fun open(root: File): FsrsStoreImpl = FsrsStoreImpl(root)
    }
}

/**
 * 参数拟合的元信息（与 `info/fsrs_params.dat` 一一对应）。
 *
 * @param fittedAt    拟合时刻的 TDateTime（0 = 未知 / 未拟合）
 * @param reviewCount 参与拟合的复习记录条数
 */
data class FsrsParamsMeta(
    val params: FsrsParams,
    val fittedAt: Double,
    val reviewCount: Int
)

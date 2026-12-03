package com.supermemo.engine

import com.supermemo.core.ComponentEditor
import com.supermemo.core.ComponentInfo
import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.ComponentGeometry
import com.supermemo.data.ComponentGroup
import com.supermemo.data.EI
import com.supermemo.data.ElementTable
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ComponentEditor —— `info/compon.dat` 的组件增删 / 排序 / 几何
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 组件组布局（阶段 1 的 `data/Compon.kt` 已解，直接复用）───────────────
 * ```
 *   +0  u16 magic 0xD431      +2  u16 length（整组 4+length）   +4  i32 dummy(低字节=槽位)
 *   +8  u8  组件数 n           +9  u16 skip（参数块长度，实测 43）
 *   +11 参数块 skip 字节（阅读点在 +23..+38）
 *   +11+skip   n × 组件（每个组件尺寸由类型头 >> 8 + 3 决定，HTML=31、Image=28…）
 * ```
 * 组件内：+0 类型头 / +3 left / +5 top / +7 width / +9 height / +11 displayAt /
 *        +17 isFullHtml / +20 registryId（都是 SmallInt / Byte / i32）。
 *
 * ── 关键：加/删组件会改变组长度 → 后续组的偏移全部平移 ──────────────────
 * 元素记录 `+6 componPos` 是**绝对文件偏移**，所以改动一组后：
 *   · 平移 delta = 新组字节数 − 旧组字节数；
 *   · 凡是 `+6 > 被改组起点` 的元素，`+6 += delta`（本类在同一次提交里改）；
 *   · 被改元素自己的 `+6` 不变（组还是从同一个偏移开始）；
 *   · 删到 0 个组件 → 组整段从文件里摘除，后续组 `-span`，元素 `+6 = -1`。
 *
 * 实测（`C:\sm19probe\kt_editor_probe.py`，EXTEST 2026-12-03）：
 *   compon.dat 3861B = 35 组首尾相接 0 残留；slot 2 的组在 2493，**不是最后一组**，
 *   后面还有 slot 3..11 的组 → 加一个 31 字节的 HTML 组件后，2578/2748/…/3575 全部 +31。
 *   这正是本模块测试第 2/3 条要验证的行为。
 *
 * ── ⚠ 写盘路径为什么不用 `CollectionWriter.transaction { }` ───────────────
 * `TxScope`（阶段 1，12 方法）与 `TxScope2`（阶段 2，9 方法）里**没有**
 * 「compon.dat / Text 注册表」的写入原语；而增删组件天生是
 * 「compon.dat + ElementInfo.dat（多个 +6）+ registry/Text 四件套 + elements/<slot>.HTM」
 * 的**跨文件一次提交**。拆成两次提交会在失败时留下半套数据（与原版两阶段提交不符）。
 *
 * 因此本类复用与 `CollectionWriter` **完全相同**的提交层（[TxFiles] + [TwoPhaseCommit]，
 * 见 `engine/Registry.kt`），把所有文件放进同一次 `.tmp → rename`：
 * 块内抛异常 = `files.discard()`，磁盘一个字节不动。语义与
 * `CollectionWriter.transaction` 逐条一致 —— 这是阶段 2 就存在的写层缺口
 * （`engine/KnowledgeStore.kt` 用同一套办法绕开并记入报告 Open 清单）。
 *
 * 正文格式化那条路径**仍然**走 `putBody`（`TxScope` 原生支持），见 [HtmlFormatter]。
 *
 * ── 线程 ──────────────────────────────────────────────────────────────────
 * 与 [CollectionStore] 一样非线程安全，只在 UI 线程（或测试单线程）用。
 */
class CollectionComponentEditor(private val store: CollectionStore) : ComponentEditor {

    val rootDir: File = File(store.root)

    // ══════════════════════════════════════════════════════════════════════
    //  读
    // ══════════════════════════════════════════════════════════════════════

    /** 某元素的组件列表（按组内顺序）。元素不存在 / 没有组件组 → 空列表。 */
    override fun components(slot: Int): List<ComponentInfo> {
        val e = runCatching { store.info(slot) }.getOrNull() ?: return emptyList()
        if (e.componPos < 0) return emptyList()
        val g = ComponCodec.parseGroup(store.componData(), e.componPos) ?: return emptyList()
        return g.components.mapIndexed { idx, c ->
            ComponentInfo(
                slot = slot,
                position = idx,
                type = ComponentTypes.idOf(c.typeHeader),
                registryId = c.registryId,
                left = c.left,
                top = c.top,
                width = c.width,
                height = c.height,
                displayAt = c.displayAt
            )
        }
    }

    /** 调试/验收用：元素组件组在 compon.dat 的偏移（-1 = 没有）。 */
    fun componPos(slot: Int): Int = runCatching { store.info(slot)?.componPos ?: -1 }.getOrDefault(-1)

    // ══════════════════════════════════════════════════════════════════════
    //  写（全部经一次两阶段提交）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 加一个 HTML 组件。
     * @return 新组件在组内的位置（0-based）；失败返回 -1。
     */
    override fun addHtmlComponent(slot: Int, html: String, displayAt: Int): Int =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit -1
                val rid = text.addText(html, slot)
                appendOrRebuild(
                    slot = slot,
                    rec = rec,
                    spec = CompSpec(
                        typeHeader = Compon.HTML,
                        geometry = Compon.GEO_SINGLE.copy(displayAt = displayAt.coerceIn(0, 255)),
                        registryId = rid
                    )
                )
            }
        }.getOrDefault(-1)

    /**
     * 加一个图片组件。
     *
     * 按原版约定（`COMPONENT_TEMPLATE_WIRING_REPORT.md` §3.1）：**只写组件记录**，
     * 不碰 `registry/Image.*`；[registryId] 由调用方给（0 = 先占位，之后再绑成员）。
     *
     * @return 新组件位置（0-based）；失败 -1
     */
    override fun addImageComponent(slot: Int, registryId: Int, displayAt: Int): Int =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit -1
                appendOrRebuild(
                    slot = slot,
                    rec = rec,
                    spec = CompSpec(
                        typeHeader = Compon.IMAGE,
                        geometry = Compon.GEO_SINGLE.copy(displayAt = displayAt.coerceIn(0, 255)),
                        registryId = registryId
                    )
                )
            }
        }.getOrDefault(-1)

    /** 删除一个组件（重排组内序号，后续组偏移同步修正）。删到 0 个时元素 `+6 = -1`。 */
    override fun removeComponent(slot: Int, position: Int): Boolean =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit false
                val pos = ByteIO.i32(rec, EI.COMPON_POS)
                val group = groupAt(pos) ?: return@edit false
                val specs = group.toSpecs()
                if (position !in specs.indices) return@edit false
                val remaining = specs.filterIndexed { idx, _ -> idx != position }
                replaceGroup(slot, pos, group, remaining)
                true
            }
        }.getOrDefault(false)

    /** 调整顺序：position 移到 newPosition（越界 / 相同 → false）。组长度不变，偏移不动。 */
    override fun reorderComponent(slot: Int, position: Int, newPosition: Int): Boolean =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit false
                val pos = ByteIO.i32(rec, EI.COMPON_POS)
                val group = groupAt(pos) ?: return@edit false
                val specs = group.toSpecs().toMutableList()
                if (position !in specs.indices || newPosition !in specs.indices) return@edit false
                if (position == newPosition) return@edit false
                val item = specs.removeAt(position)
                specs.add(newPosition, item)
                replaceGroup(slot, pos, group, specs)
                true
            }
        }.getOrDefault(false)

    /** 改几何（L/T/W/H）。组长度不变（尺寸只由类型头决定），后续偏移不动。 */
    override fun setComponentGeometry(
        slot: Int,
        position: Int,
        left: Int,
        top: Int,
        width: Int,
        height: Int
    ): Boolean =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit false
                val pos = ByteIO.i32(rec, EI.COMPON_POS)
                val group = groupAt(pos) ?: return@edit false
                val specs = group.toSpecs().toMutableList()
                if (position !in specs.indices) return@edit false
                val clamp = { v: Int -> v.coerceIn(-32768, 32767) }
                val old = specs[position]
                specs[position] = old.copy(
                    geometry = old.geometry.copy(
                        left = clamp(left),
                        top = clamp(top),
                        width = clamp(width),
                        height = clamp(height)
                    )
                )
                replaceGroup(slot, pos, group, specs)
                true
            }
        }.getOrDefault(false)

    /**
     * 改某个 HTML 组件的正文：Text 注册表追加新成员 + 组件 registryId 指向它。
     * 如果改的是**第一个 HTML 组件**（= `body()` 读到的那个），同时同步
     * `elements/<slot>.HTM`（与 `putBody` 的写回路径一致）。
     */
    override fun setComponentHtml(slot: Int, position: Int, html: String): Boolean =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit false
                val pos = ByteIO.i32(rec, EI.COMPON_POS)
                val group = groupAt(pos) ?: return@edit false
                val specs = group.toSpecs()
                if (position !in specs.indices) return@edit false
                if (specs[position].typeHeader != Compon.HTML) return@edit false
                val rid = text.addText(html, slot)
                val updated = specs.toMutableList()
                updated[position] = updated[position].copy(registryId = rid)
                replaceGroup(slot, pos, group, updated)
                true
            }
        }.getOrDefault(false)

    /**
     * 改 displayAt（0 = 问题面，255 = 单面；原版把 255↔223 当 Q/A 切换）。
     * 不在 `ComponentEditor` 契约里，给 UI 的「显示面」按钮用。
     */
    fun setDisplayAt(slot: Int, position: Int, displayAt: Int): Boolean =
        runCatching {
            edit {
                val rec = liveRecord(slot) ?: return@edit false
                val pos = ByteIO.i32(rec, EI.COMPON_POS)
                val group = groupAt(pos) ?: return@edit false
                val specs = group.toSpecs().toMutableList()
                if (position !in specs.indices) return@edit false
                specs[position] = specs[position].copy(
                    geometry = specs[position].geometry.copy(displayAt = displayAt.coerceIn(0, 255))
                )
                replaceGroup(slot, pos, group, specs)
                true
            }
        }.getOrDefault(false)

    // ══════════════════════════════════════════════════════════════════════
    //  事务
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 一个组件编辑事务：块内所有写先落在 [TxFiles] 内存层，正常结束才一次两阶段提交；
     * 抛异常则全部丢弃，磁盘一个字节不动（返回值不吞异常，调用方用 runCatching 包）。
     */
    internal fun <T> transaction(block: EditorTx.() -> T): T {
        val files = TxFiles(rootDir)
        val tx = EditorTx(files)
        val result = try {
            tx.block()
        } catch (t: Throwable) {
            files.discard()
            throw t
        }
        val commit = files.commit()
        if (!commit.ok) {
            throw IllegalStateException("editor transaction commit failed: ${commit.error}")
        }
        store.reloadFromDisk()
        return result
    }

    private fun <T> edit(block: EditorTx.() -> T): T = transaction(block)

    // ══════════════════════════════════════════════════════════════════════
    //  组件组重写
    // ══════════════════════════════════════════════════════════════════════

    /** 加一个组件：没有组件组时追加新组，有组时原地重建。 */
    private fun EditorTx.appendOrRebuild(slot: Int, rec: ByteArray, spec: CompSpec): Int {
        val pos = ByteIO.i32(rec, EI.COMPON_POS)
        if (pos < 0) {
            // 没有组件组：在文件末尾追加一个新组，元素 +6 指向它（其他元素偏移不动）
            val block = ComponCodec.buildBlock(
                slot,
                listOf(spec.geometry),
                listOf(spec.registryId),
                Compon.standardReserved(),
                listOf(spec.typeHeader)
            )
            val (data, newPos) = ComponCodec.appendBlock(compon(), block)
            putCompon(data)
            putComponPos(slot, newPos)
            maybeSyncElementHtml(slot, oldFirstHtmlRid = 0, specs = listOf(spec))
            return 0
        }
        val group = groupAt(pos) ?: throw IllegalStateException("slot $slot: +6=$pos 不是可解析的组件组")
        val specs = group.toSpecs().toMutableList()
        specs.add(spec)
        replaceGroup(slot, pos, group, specs)
        return specs.size - 1
    }

    /**
     * 用 [specs] 重建偏移 [pos] 处的组件组，并修正后续组偏移。
     *
     * · `specs` 非空 → 新组从同一偏移开始，delta = 新字节数 − 旧 span；
     *   后续元素 `+6 += delta`。
     * · `specs` 为空 → 整组摘除，后续元素 `+6 -= 旧 span`，元素自己 `+6 = -1`。
     */
    private fun EditorTx.replaceGroup(slot: Int, pos: Int, group: ComponentGroup, specs: List<CompSpec>) {
        val data = compon()
        val end = pos + group.span
        val oldFirstHtmlRid = group.firstHtmlRegistryId
        if (specs.isEmpty()) {
            val out = ByteArray(data.size - group.span)
            System.arraycopy(data, 0, out, 0, pos)
            System.arraycopy(data, end, out, pos, data.size - end)
            putCompon(out)
            shiftComponPositions(from = pos, delta = -group.span)
            putComponPos(slot, EI.NO_COMPON)
            // 第一个 HTML 组件没了 → 正文变成空串，同步快照
            maybeSyncElementHtml(slot, oldFirstHtmlRid, emptyList())
            return
        }
        val block = ComponCodec.buildBlock(
            slot,
            specs.map { it.geometry },
            specs.map { it.registryId },
            group.reserved,
            specs.map { it.typeHeader }
        )
        val delta = block.size - group.span
        val out = ByteArray(data.size + delta)
        System.arraycopy(data, 0, out, 0, pos)
        System.arraycopy(block, 0, out, pos, block.size)
        System.arraycopy(data, end, out, pos + block.size, data.size - end)
        putCompon(out)
        shiftComponPositions(from = pos, delta = delta)
        maybeSyncElementHtml(slot, oldFirstHtmlRid, specs)
    }

    /** `+6` 修正：所有 `+6 > from` 的元素同步平移 delta。 */
    private fun EditorTx.shiftComponPositions(from: Int, delta: Int) {
        if (delta == 0) return
        var changed = false
        for (s in 1..elements.rows) {
            val rec = elements.record(s)
            val p = ByteIO.i32(rec, EI.COMPON_POS)
            if (p > from) {
                ByteIO.putI32(rec, EI.COMPON_POS, p + delta)
                elements.put(s, rec)
                changed = true
            }
        }
        if (changed) storeElements()
    }

    /**
     * `elements/<slot>.HTM` 快照同步（**只在正文真的变了时**写）。
     *
     * 判据 = 第一个 HTML 组件的 registryId 是否改变（`body()` 只认它）。
     * 内容 = 正文经 `Extractor.bodyToElementHtml`（与 `putBody` 的写回路径同一个转换）；
     * 没有 HTML 组件时写空文件（与 `body()` 返回空串一致）。
     *
     * 为什么不是每次都写：EXTEST 的 `elements/2.HTM` 里存着**旧的**渲染快照
     * （带 `<SPAN class=cloze>`、段落标记很乱），和当前正文并不逐字节对应。
     * 改几何 / 重排组件不应把这些历史快照冲掉 —— 只有正文变化才该覆盖它。
     */
    private fun EditorTx.maybeSyncElementHtml(slot: Int, oldFirstHtmlRid: Int, specs: List<CompSpec>) {
        val newFirst = specs.firstOrNull { it.typeHeader == Compon.HTML }?.registryId ?: 0
        if (newFirst == oldFirstHtmlRid) return
        val body = if (newFirst > 0) text.text(newFirst) else ""
        writeFile("elements/$slot.HTM", Extractor.bodyToElementHtml(body).toByteArray(Charsets.UTF_8))
    }

    private fun EditorTx.putComponPos(slot: Int, pos: Int) {
        val rec = elements.record(slot)
        ByteIO.putI32(rec, EI.COMPON_POS, pos)
        elements.put(slot, rec)
        storeElements()
    }

    private fun EditorTx.groupAt(pos: Int): ComponentGroup? {
        if (pos < 0) return null
        return ComponCodec.parseGroup(compon(), pos)
    }

    private fun ComponentGroup.toSpecs(): List<CompSpec> =
        components.map { c ->
            CompSpec(
                typeHeader = c.typeHeader,
                geometry = ComponentGeometry(
                    left = c.left,
                    top = c.top,
                    width = c.width,
                    height = c.height,
                    displayAt = c.displayAt,
                    isFullHtml = c.isFullHtml
                ),
                registryId = c.registryId
            )
        }

    /** 组内一个组件的完整重建参数。 */
    private data class CompSpec(
        val typeHeader: Int,
        val geometry: ComponentGeometry,
        val registryId: Int
    )

    // ══════════════════════════════════════════════════════════════════════
    //  事务内文件层
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 事务内的组件编辑作用域：
     * `info/ElementInfo.dat` 用 [ElementTable]（整条 118B 底稿只改 +6），
     * `info/compon.dat` 用整文件字节，Text 注册表用 [TxRegistry]，
     * `elements/<slot>.HTM` 用整文件字节。
     */
    internal class EditorTx(private val files: TxFiles) {

        val elements: ElementTable by lazy { ElementTable(files.read("info/ElementInfo.dat")) }

        val text: TxRegistry by lazy { TxRegistry(files, "Text") }

        private var componCache: ByteArray? = null

        fun compon(): ByteArray =
            componCache ?: files.read(P_COMPON).also { componCache = it }

        fun putCompon(data: ByteArray) {
            componCache = data
            files.write(P_COMPON, data)
        }

        fun storeElements() {
            files.write("info/ElementInfo.dat", elements.bytes)
        }

        /** 整文件写（`elements/<slot>.HTM` 这类快照文件）。 */
        fun writeFile(rel: String, data: ByteArray) {
            files.write(rel, data)
        }

        /** 活元素的原始 118 字节记录；空槽 / 越界返回 null。 */
        fun liveRecord(slot: Int): ByteArray? {
            val e = elements.infoOrNull(slot) ?: return null
            if (e.isFree) return null
            return e.raw
        }

        companion object {
            const val P_COMPON = "info/compon.dat"
        }
    }

    companion object {
        /** 构造 + 校验集合已加载。 */
        fun open(store: CollectionStore): CollectionComponentEditor? {
            if (!store.loaded) return null
            return CollectionComponentEditor(store)
        }

        fun open(root: String): CollectionComponentEditor? {
            val store = CollectionStore.open(root) ?: return null
            return CollectionComponentEditor(store)
        }
    }
}

/**
 * `ComponentInfo.type` 的取值 ↔ `compon.dat` 类型头的映射。
 *
 * ⚠ 契约注释写的是「1=HTML 2=Image 3=Sound 4=Video 5=OLE」。1..4 与实测类型头
 * 一一对应；5 在原版里 `$1C0D`/`$2200`/… 之外没有可确认的 OLE 类型头，
 * 而 `data/Compon.kt` 明确解出了 Text($2200) / Rtf($1D0C) / Spell($2201) / Shape($1B0x)，
 * 所以这里把 5..8 定义为 Text / Rtf / Spell / Shape。未知类型统一 0。
 */
object ComponentTypes {
    const val UNKNOWN = 0
    const val HTML = 1
    const val IMAGE = 2
    const val SOUND = 3
    const val VIDEO = 4
    const val TEXT = 5
    const val RTF = 6
    const val SPELL = 7
    const val SHAPE = 8

    fun idOf(typeHeader: Int): Int = when (typeHeader) {
        Compon.HTML -> HTML
        Compon.IMAGE -> IMAGE
        Compon.SOUND -> SOUND
        Compon.VIDEO -> VIDEO
        Compon.TEXT -> TEXT
        Compon.RTF -> RTF
        Compon.SPELL -> SPELL
        0x1B05, 0x1B06, 0x1B07, 0x1B04 -> SHAPE
        else -> UNKNOWN
    }

    fun headerOf(typeId: Int): Int? = when (typeId) {
        HTML -> Compon.HTML
        IMAGE -> Compon.IMAGE
        SOUND -> Compon.SOUND
        VIDEO -> Compon.VIDEO
        TEXT -> Compon.TEXT
        RTF -> Compon.RTF
        SPELL -> Compon.SPELL
        SHAPE -> 0x1B07
        else -> null
    }

    fun nameOf(typeId: Int): String = when (typeId) {
        HTML -> "HTML"
        IMAGE -> "Image"
        SOUND -> "Sound"
        VIDEO -> "Video"
        TEXT -> "Text"
        RTF -> "RTF"
        SPELL -> "Spell"
        SHAPE -> "Shape"
        else -> "Unknown"
    }
}

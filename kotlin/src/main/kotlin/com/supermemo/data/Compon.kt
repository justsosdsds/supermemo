package com.supermemo.data

/**
 * compon.dat（info/compon.dat）—— 组件组与组件。读侧从 `smcompon.pas`，写侧从
 * `smcomponwr.pas` 转译。
 *
 * ── 组件组布局（23 个集合、1020 个组件实证）────────────────────────────
 *   +0   Word   0xD431                COMPONENT_MAGIC
 *   +2   Word   length                数据长度；整组占 4 + length
 *   +4   LongInt dummy                低字节是历史槽位号（0 = 模板库组）
 *   +8   Byte   组件数 n
 *   +9   Word   skip                 实测恒 43
 *   +11  skip 字节 参数块（含阅读位置）
 *   +11+skip    n 个组件，每个尺寸由类型头决定
 *
 * ── 组件尺寸 ──────────────────────────────────────────────────────────
 *   size = (type_header >> 8) + 3
 *   HTML 0x1C0D -> 31    Text 0x2200 -> 37    Image 0x1902 -> 28
 *   Sound 0x3003 -> 51   Video 0x1F04 -> 34   Shape 0x1B0x -> 30
 *   Rtf 0x1D0C -> 32     Spell 0x2201 -> 37
 *
 * ── 组件头（31 字节的 HTML 为例）───────────────────────────────────────
 *   +0  Word 类型头      +2  Byte unknown1     +3  SmallInt left
 *   +5  SmallInt top     +7  SmallInt width    +9  SmallInt height
 *   +11 Byte displayAt   +17 Byte isFullHtml   +20 LongInt registryId
 *
 * ── 组头 length 字段 ──────────────────────────────────────────────────
 *   length = 11 + skip + Σsize - 4
 */
object Compon {
    const val MAGIC = 0xD431
    const val HTML = 0x1C0D
    const val TEXT = 0x2200
    const val RTF = 0x1D0C
    const val SPELL = 0x2201
    const val IMAGE = 0x1902
    const val SOUND = 0x3003
    const val VIDEO = 0x1F04

    /** 参数块长度：与 smcompon.ParseGroup 的 skip 一致 */
    const val RESERVED_SIZE = 43

    // 参数块里阅读位置的偏移（直接复用 smcompon 的 RP_* 常量）
    const val RP_SCALED = 23
    const val RP_START = 24
    const val RP_LENGTH = 28
    const val RP_COMPONENT = 30
    const val RP_SCROLL = 35

    // 组件内字段偏移
    const val CO_TYPE_HEADER = 0
    const val CO_UNKNOWN1 = 2
    const val CO_LEFT = 3
    const val CO_TOP = 5
    const val CO_WIDTH = 7
    const val CO_HEIGHT = 9
    const val CO_DISPLAY_AT = 11
    const val CO_IS_FULL_HTML = 17
    const val CO_REGISTRY_ID = 20

    /** size = (type_header >> 8) + 3 */
    fun componentSize(typeHeader: Int): Int = (typeHeader ushr 8) + 3

    fun typeName(typeHeader: Int): String = when (typeHeader) {
        HTML -> "html"
        TEXT -> "text"
        RTF -> "rtf"
        SPELL -> "spelling"
        IMAGE -> "image"
        SOUND -> "sound"
        VIDEO -> "video"
        0x1B05, 0x1B06, 0x1B07 -> "shape"
        else -> "unknown"
    }

    /** 参数块前 5 字节的固定形态（EXTEST_base slot2 @0x9bd 实测） */
    private val RES_HEAD = byteArrayOf(0x05, 0x00, 0x00, 0xFF.toByte(), 0x01)

    /** 43 字节标准参数块：05 00 00 FF 01 + 18 个 0 + 01 + 19 个 0 */
    fun standardReserved(): ByteArray {
        val out = ByteArray(RESERVED_SIZE)
        System.arraycopy(RES_HEAD, 0, out, 0, RES_HEAD.size)
        out[RP_SCALED] = 1
        return out
    }

    /** 标准几何：实测 8/11 元素一致 */
    val GEO_SINGLE = ComponentGeometry(100, 200, 9700, 9300, 255, true)
    val GEO_CLOZE_Q = ComponentGeometry(100, 57, 9701, 7848, 255, true)
    val GEO_CLOZE_A = ComponentGeometry(100, 7961, 4989, 1495, 223, true)
}

/** 组件几何 + 显示属性。 */
data class ComponentGeometry(
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
    val displayAt: Int = 255,
    val isFullHtml: Boolean = true
)

/** 一个组件。 */
data class Component(
    val typeHeader: Int,
    val size: Int,
    val absPos: Int,
    val registryId: Int,
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
    val displayAt: Int,
    val typeByte: Int,
    val isFullHtml: Boolean
) {
    val typeName: String get() = Compon.typeName(typeHeader)
    val isHtml: Boolean get() = typeHeader == Compon.HTML
}

/** 一个组件组。 */
data class ComponentGroup(
    val pos: Int,
    val lengthField: Int,
    val span: Int,
    val slot: Int,
    val count: Int,
    val skip: Int,
    val reserved: ByteArray,
    val components: List<Component>,
    val layout: String
) {
    /** 第一个 HTML 组件的 registryId；没有返回 0。 */
    val firstHtmlRegistryId: Int
        get() = components.firstOrNull { it.isHtml }?.registryId ?: 0

    val firstHtml: Component? get() = components.firstOrNull { it.isHtml }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ComponentGroup) return false
        return pos == other.pos && lengthField == other.lengthField && slot == other.slot &&
            count == other.count && skip == other.skip && reserved.contentEquals(other.reserved) &&
            components == other.components && layout == other.layout
    }

    override fun hashCode(): Int = pos * 31 + lengthField
}

/** compon.dat 的读写（纯字节，不做 IO）。 */
object ComponCodec {

    /**
     * 解析 pos 处的组件组。
     * @return null = 不是组件组（magic 不符 / 越界）
     */
    fun parseGroup(data: ByteArray, pos: Int): ComponentGroup? {
        if (pos < 0 || pos + 11 > data.size) return null
        if (ByteIO.u16(data, pos) != Compon.MAGIC) return null

        val lengthField = ByteIO.u16(data, pos + 2)
        val slot = ByteIO.u8(data, pos + 4)
        val count = ByteIO.u8(data, pos + 8)
        val skip = ByteIO.u16(data, pos + 9)
        val span = 4 + lengthField

        if (pos + 11 + skip > data.size) {
            return ComponentGroup(pos, lengthField, span, slot, count, skip, ByteArray(0), emptyList(), "truncated")
        }
        val reserved = ByteArray(skip)
        if (skip > 0) System.arraycopy(data, pos + 11, reserved, 0, skip)

        if (count == 0) {
            return ComponentGroup(pos, lengthField, span, slot, 0, skip, reserved, emptyList(), "empty")
        }

        val comps = ArrayList<Component>(count)
        var cursor = pos + 11 + skip
        var allHtml = true
        for (k in 0 until count) {
            if (cursor + 2 > data.size) {
                return ComponentGroup(pos, lengthField, span, slot, count, skip, reserved, comps, "truncated")
            }
            val header = ByteIO.u16(data, cursor)
            val size = Compon.componentSize(header)
            if (cursor + size > data.size || size < 3) {
                return ComponentGroup(pos, lengthField, span, slot, count, skip, reserved, comps, "truncated")
            }
            val regId = if (size >= 22) ByteIO.i32(data, cursor + Compon.CO_REGISTRY_ID) else 0
            comps.add(
                Component(
                    typeHeader = header,
                    size = size,
                    absPos = cursor,
                    registryId = regId,
                    left = ByteIO.i16(data, cursor + Compon.CO_LEFT),
                    top = ByteIO.i16(data, cursor + Compon.CO_TOP),
                    width = ByteIO.i16(data, cursor + Compon.CO_WIDTH),
                    height = ByteIO.i16(data, cursor + Compon.CO_HEIGHT),
                    displayAt = ByteIO.u8(data, cursor + Compon.CO_DISPLAY_AT),
                    typeByte = ByteIO.u8(data, cursor + Compon.CO_UNKNOWN1),
                    isFullHtml = size >= 18 && ByteIO.u8(data, cursor + Compon.CO_IS_FULL_HTML) != 0
                )
            )
            if (header != Compon.HTML) allHtml = false
            cursor += size
        }

        // 校验：实际消耗是否与 length 声明一致
        val used = cursor - (pos + 11)
        val needed = lengthField - 7
        val layout = if (used == needed) {
            if (allHtml) "agree" else "per-type"
        } else {
            "inconsistent"
        }
        return ComponentGroup(pos, lengthField, span, slot, count, skip, reserved, comps, layout)
    }

    /** 从头开始扫描所有组件组。 */
    fun scanGroups(data: ByteArray): List<ComponentGroup> {
        val out = ArrayList<ComponentGroup>()
        var pos = 0
        while (pos + 4 <= data.size) {
            val g = parseGroup(data, pos) ?: break
            if (g.span <= 0) break
            out.add(g)
            pos += g.span
        }
        return out
    }

    /**
     * 从元素记录的 componPos 找到该元素的第一个 HTML 组件，返回其 registryId；
     * 找不到返回 0。
     */
    fun firstHtmlRegistryId(data: ByteArray, componPos: Int): Int {
        if (componPos < 0) return 0
        val g = parseGroup(data, componPos) ?: return 0
        return g.firstHtmlRegistryId
    }

    /** 第一个 HTML 组件在缓冲区里的绝对偏移；没有返回 -1。 */
    fun firstHtmlOffset(data: ByteArray, componPos: Int): Int {
        if (componPos < 0) return -1
        val g = parseGroup(data, componPos) ?: return -1
        return g.firstHtml?.absPos ?: -1
    }

    /**
     * 原地把「第一个 HTML 组件的 registryId」改成 rid（组件组长度不变 => 只改 4 字节）。
     * @return 是否改成功
     */
    fun setFirstHtmlRegistryId(data: ByteArray, componPos: Int, rid: Int): Boolean {
        val off = firstHtmlOffset(data, componPos)
        if (off < 0) return false
        ByteIO.putI32(data, off + Compon.CO_REGISTRY_ID, rid)
        return true
    }

    /** 构造任意类型的组件；尺寸由类型头决定。 */
    fun buildComponent(geo: ComponentGeometry, registryId: Int, typeHeader: Int = Compon.HTML): ByteArray {
        val size = Compon.componentSize(typeHeader)
        require(size >= Compon.CO_DISPLAY_AT + 1) {
            "type header 0x${Integer.toHexString(typeHeader)} gives $size-byte component, too small"
        }
        val out = ByteArray(size)
        ByteIO.putU16(out, Compon.CO_TYPE_HEADER, typeHeader)
        out[Compon.CO_UNKNOWN1] = 0
        ByteIO.putU16(out, Compon.CO_LEFT, geo.left)
        ByteIO.putU16(out, Compon.CO_TOP, geo.top)
        ByteIO.putU16(out, Compon.CO_WIDTH, geo.width)
        ByteIO.putU16(out, Compon.CO_HEIGHT, geo.height)
        out[Compon.CO_DISPLAY_AT] = geo.displayAt.toByte()
        // isFullHtml 只有 HTML 组件有这个语义；其他类型原版该字节也是 0
        if (typeHeader == Compon.HTML && size > Compon.CO_IS_FULL_HTML) {
            out[Compon.CO_IS_FULL_HTML] = if (geo.isFullHtml) 1 else 0
        }
        if (size >= Compon.CO_REGISTRY_ID + 4) {
            ByteIO.putI32(out, Compon.CO_REGISTRY_ID, registryId)
        }
        return out
    }

    fun buildHtmlComponent(geo: ComponentGeometry, registryId: Int): ByteArray {
        val b = buildComponent(geo, registryId, Compon.HTML)
        require(b.size == Compon.componentSize(Compon.HTML)) {
            "html component should be ${Compon.componentSize(Compon.HTML)} bytes, got ${b.size}"
        }
        return b
    }

    /**
     * 构建完整组件块。
     * @param slotNo 写进 dummy（低字节是槽位号），必须 0..255
     */
    fun buildBlock(
        slotNo: Int,
        geometries: List<ComponentGeometry>,
        registryIds: List<Int>,
        reserved: ByteArray,
        typeHeaders: List<Int>? = null
    ): ByteArray {
        val n = geometries.size
        require(n > 0) { "a component group needs at least 1 component" }
        require(registryIds.size == n) {
            "RegistryIds has ${registryIds.size} entries but geometries has $n"
        }
        val headers = typeHeaders ?: List(n) { Compon.HTML }
        require(headers.size == n) { "typeHeaders has ${headers.size} entries but geometries has $n" }
        require(slotNo in 0..0xFF) { "SlotNo must be 0..255 (it lands in the low byte of dummy), got $slotNo" }

        val parts = ArrayList<ByteArray>(n)
        var compTotal = 0
        for (k in 0 until n) {
            val p = buildComponent(geometries[k], registryIds[k], headers[k])
            parts.add(p)
            compTotal += p.size
        }

        // length = 11 + skip + Σsize - 4
        val lengthField = 11 + reserved.size + compTotal - 4
        require(lengthField <= 0xFFFF) { "group length $lengthField exceeds the 16-bit length field" }
        val total = 4 + lengthField

        val out = ByteArray(total)
        ByteIO.putU16(out, 0, Compon.MAGIC)
        ByteIO.putU16(out, 2, lengthField)
        ByteIO.putI32(out, 4, slotNo) // dummy：低字节是槽位号，高位 0
        out[8] = n.toByte()
        ByteIO.putU16(out, 9, reserved.size)
        if (reserved.isNotEmpty()) System.arraycopy(reserved, 0, out, 11, reserved.size)

        var cursor = 11 + reserved.size
        for (p in parts) {
            System.arraycopy(p, 0, out, cursor, p.size)
            cursor += p.size
        }

        require(out.size == 4 + lengthField) { "assembled ${out.size} bytes but 4 + length says ${4 + lengthField}" }
        require(cursor == out.size) { "component payload filled $cursor bytes, group holds ${out.size}" }
        return out
    }

    /**
     * 把块追加到 compon.dat 缓冲区末尾，返回该块的起始偏移（写进元素记录 +6）。
     * 不做 4 字节对齐；已有字节一个都不动，只在末尾增长。
     */
    fun appendBlock(componData: ByteArray, block: ByteArray): Pair<ByteArray, Int> {
        require(block.size >= 11) { "block too short: ${block.size} bytes" }
        require(ByteIO.u16(block, 0) == Compon.MAGIC) { "block does not start with magic 0xD431" }
        val declared = 4 + ByteIO.u16(block, 2)
        require(block.size == declared) { "block is ${block.size} bytes but its length field says $declared" }
        val out = ByteArray(componData.size + block.size)
        System.arraycopy(componData, 0, out, 0, componData.size)
        System.arraycopy(block, 0, out, componData.size, block.size)
        return out to componData.size
    }

    /** 校验 buf 是否能被组件组完整铺满（组一个接一个、末组恰好结束在末尾）。 */
    fun verifyTiling(data: ByteArray): List<String> {
        val detail = ArrayList<String>()
        if (data.isEmpty()) {
            detail.add("empty buffer")
            return detail
        }
        val groups = scanGroups(data)
        if (groups.isEmpty()) {
            detail.add("no component group recognised at offset 0")
            return detail
        }
        var pos = 0
        for ((i, g) in groups.withIndex()) {
            detail.add(
                "group $i pos=${g.pos} length=${g.lengthField} span=${g.span} " +
                    "slot=${g.slot} n=${g.count} skip=${g.skip} layout=${g.layout}"
            )
            if (g.layout == "inconsistent") {
                detail.add("  ! group $i: declared length disagrees with real component sizes")
            } else if (g.layout == "truncated") {
                detail.add("  ! group $i: truncated (ran past end of buffer)")
            }
            pos += g.span
        }
        if (pos != data.size) {
            detail.add("  ! scan stopped at $pos of ${data.size} bytes, ${data.size - pos} bytes left over")
        } else {
            detail.add("tiled exactly: ${groups.size} groups cover all ${data.size} bytes, 0 residue")
        }
        return detail
    }
}

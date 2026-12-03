package com.supermemo.reader

import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  图片组件 → 真实图片文件（N 模块 · 阅读器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 数据来源（实测，见 `sm19src/units/smimage.pas` / `smmedia.pas` 单元头）：
 * ```
 *   compon.dat  Image 组件（28 字节，type header 0x1902）
 *     +20  i32  registryId    → registry/Image.mem 的成员号（1 基）
 *
 *   registry/Image.mem   30 字节/条（与 Text 族同一布局）
 *     +0  i32 useCount   +4 u8 linkType（2 = elements/<slot>.<ext>；5 = 从磁盘导入的文件）
 *     +10 i32 rtxOffset  +14 i32 rtxLength   +18 i32 lstRelated
 *     +22 i32 fileSlot   ← 图片文件在 elements/ 里的槽位号（扩展名不在记录里，去目录里找）
 *     +26 i32 extra
 *
 *   registry/Image.rtx   成员名：<文本> 0x00 <i32 成员号> 0x01
 *   elements/<fileSlot>.<任意扩展名>   图片本体（.jpg/.bmp/.png/…）
 * ```
 * 实测样本 `C:\sm19media\GT1_afterpaste`：元素 1 的组件组（`+6 = 3861`）只有 1 个
 * Image 组件，`registryId = 1`；Image.mem 成员 1 → `linkType=2, fileSlot=7`；
 * 文件 `elements/7.jpg`（9105 字节，JPEG 魔数 FFD8）。见单测 `ImageStoreTest`。
 *
 * 说明：原版**不**把图片写进正文 `<IMG>`，图片是独立组件（虚拟画布 0..10000 上按
 * L/T/W/H 摆放）。本层只负责「组件 → 文件」的解析；解码成位图在 [ReaderImages]（依赖 Compose）。
 *
 * 诚实降级：解不出的（文件缺失 / 未知格式 / 只有空记录）返回空 [bitmap] + 明确 [note]，
 * UI 显示「图片组件 #N（原因）」占位，绝不假装成功。
 */
data class ImageMemberRef(
    /** registry/Image.mem 的成员号（1 基） */
    val registryId: Int,
    /** 2 = elements/<fileSlot>.<ext>；5 = 导入的磁盘文件；0 = 死记录；3 = 内联文本 */
    val linkType: Int,
    val rtxOffset: Int,
    val rtxLength: Int,
    val lstRelated: Int,
    /** 文件槽位（linkType=2 时有效） */
    val fileSlot: Int,
    /** 成员名（通常是文件名；linkType=5 时可能是完整源路径） */
    val name: String
) {
    val isFileBacked: Boolean get() = linkType == LINK_FILE || linkType == LINK_IMPORT
    val isDead: Boolean get() = linkType == 0

    companion object {
        const val LINK_DEAD = 0
        const val LINK_FILE = 2
        const val LINK_INLINE = 3
        const val LINK_IMPORT = 5
    }
}

/** 元素里的一个图片组件（组件号 + 注册表成员 + 解析到的文件）。 */
data class ComponentImageRef(
    /** 组件在组内的下标（0 基） */
    val componentIndex: Int,
    /** 组件号（1 基；= 原版 ReadPointComponent 的编号口径） */
    val componentNo: Int,
    val registryId: Int,
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
    val displayAt: Int,
    val member: ImageMemberRef?,
    val file: File?,
    /** 解析结果的说明（成功/降级原因），UI 直接显示 */
    val note: String
) {
    val ok: Boolean get() = file != null
}

object ImageStore {

    const val FAMILY = "Image"

    /** 图片扩展名（解析文件槽位时只认这些；其它扩展名也接受，见 [findFileBySlot]） */
    val IMAGE_EXTENSIONS: Set<String> = setOf(
        "jpg", "jpeg", "png", "bmp", "gif", "webp", "ico", "tif", "tiff", "emf", "wmf"
    )

    /** 读 `registry/Image.mem` + `Image.rtx`，返回全部成员（含死记录，按成员号）。 */
    fun registry(collectionRoot: File): List<ImageMemberRef> {
        val mem = readBytes(collectionRoot, "registry/Image.mem")
        if (mem.isEmpty()) return emptyList()
        val rtx = readBytes(collectionRoot, "registry/Image.rtx")
        val records = RegCodec.parseMem(mem)
        val out = ArrayList<ImageMemberRef>(records.size)
        for (rec in records) {
            val name = runCatching {
                ByteIO.utf8(RegCodec.memberText(rtx, rec).filter { it != 0x02.toByte() }.toByteArray())
            }.getOrDefault("")
            out.add(
                ImageMemberRef(
                    registryId = rec.member,
                    linkType = rec.linkType,
                    rtxOffset = rec.rtxOffset,
                    rtxLength = rec.rtxLength,
                    lstRelated = rec.lstRelated,
                    fileSlot = rec.fileSlot,
                    name = name
                )
            )
        }
        return out
    }

    /** 按成员号取一条记录；越界 / 死记录 → null。 */
    fun member(collectionRoot: File, registryId: Int): ImageMemberRef? {
        if (registryId <= 0) return null
        val all = registry(collectionRoot)
        val rec = all.getOrNull(registryId - 1) ?: return null
        return if (rec.isDead) null else rec
    }

    /** 某元素里的所有图片组件（按组内顺序）。元素没有组件组 → 空。 */
    fun images(collectionRoot: File, slot: Int): List<ComponentImageRef> {
        val componPos = ReadPointCodec.componPosOf(collectionRoot, slot)
        if (componPos < 0) return emptyList()
        val compon = readBytes(collectionRoot, "info/compon.dat")
        if (compon.isEmpty()) return emptyList()
        val group = ComponCodec.parseGroup(compon, componPos) ?: return emptyList()
        val registry = registry(collectionRoot)
        val out = ArrayList<ComponentImageRef>()
        for ((index, c) in group.components.withIndex()) {
            if (c.typeHeader != Compon.IMAGE) continue
            val member = if (c.registryId > 0) registry.getOrNull(c.registryId - 1) else null
            var file: File? = null
            var note: String
            if (c.registryId <= 0) {
                note = "组件没有 registryId（未绑定图片注册表成员）"
            } else if (member == null) {
                note = "registry/Image.mem 里没有成员 #${c.registryId}"
            } else if (member.isDead) {
                note = "注册表成员 #${c.registryId} 是死记录（linkType=0）"
            } else {
                file = resolveFile(collectionRoot, member)
                note = when {
                    file != null -> "OK"
                    member.linkType == ImageMemberRef.LINK_IMPORT ->
                        "导入型图片，源文件缺失：${member.name}"
                    else -> "文件槽位 ${member.fileSlot} 在 elements/ 下找不到"
                }
            }
            if (file == null && c.registryId <= 0) {
                // 兜底：注册表完全缺失时，按「元素槽位」找同名文件（部分集合会这样存）
                val fallback = findFileBySlot(collectionRoot, slot)
                if (fallback != null) {
                    file = fallback
                    note = "无注册表记录，按元素槽位兜底找到 ${fallback.name}"
                }
            }
            out.add(
                ComponentImageRef(
                    componentIndex = index,
                    componentNo = index + 1,
                    registryId = c.registryId,
                    left = c.left,
                    top = c.top,
                    width = c.width,
                    height = c.height,
                    displayAt = c.displayAt,
                    member = member,
                    file = file,
                    note = note
                )
            )
        }
        return out
    }

    /**
     * 注册表成员 → 真实文件。
     *  · linkType=2：`elements/<fileSlot>.<ext>`（扩展名去目录里找，含 `<slot>.IMG`）
     *  · linkType=5：成员名是完整源路径；找不到再退回按文件名/槽位找
     */
    fun resolveFile(collectionRoot: File, member: ImageMemberRef): File? {
        if (member.linkType == ImageMemberRef.LINK_IMPORT && member.name.isNotBlank()) {
            val direct = File(member.name)
            if (direct.isFile) return direct
            val rel = File(collectionRoot, member.name)
            if (rel.isFile) return rel
            val byName = File(File(collectionRoot, "elements"), member.name)
            if (byName.isFile) return byName
        }
        if (member.fileSlot > 0) {
            findFileBySlot(collectionRoot, member.fileSlot)?.let { return it }
        }
        // 最后的兜底：成员名本身（可能只是文件名）
        if (member.name.isNotBlank()) {
            val f = File(member.name)
            if (f.isFile) return f
            val rel = File(File(collectionRoot, "elements"), member.name)
            if (rel.isFile) return rel
        }
        return null
    }

    /**
     * 在 `elements/` 下按文件槽位找文件（原版会按每层 40 个文件分子目录，所以递归找）。
     * 同名多扩展名时优先图片扩展名，其次其它。
     */
    fun findFileBySlot(collectionRoot: File, fileSlot: Int): File? {
        if (fileSlot <= 0) return null
        val dir = File(collectionRoot, "elements")
        if (!dir.isDirectory) return null
        val hits = ArrayList<File>()
        runCatching {
            dir.walkTopDown()
                .maxDepth(4)
                .filter { it.isFile && it.nameWithoutExtension == fileSlot.toString() }
                .forEach { hits.add(it) }
        }
        if (hits.isEmpty()) return null
        return hits.firstOrNull { it.extension.lowercase() in IMAGE_EXTENSIONS } ?: hits.first()
    }

    private fun readBytes(root: File, rel: String): ByteArray {
        val f = File(root, rel.replace('/', File.separatorChar))
        return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }

    /** `registry/<族>.mem` 的原始字节（调试/测试用）。 */
    fun rawMem(collectionRoot: File): ByteArray = readBytes(collectionRoot, "registry/Image.mem")

    /** 记录布局常量（测试断言用，避免魔法数散落）。 */
    object Layout {
        const val MEM_REC = Reg.MEM_REC
        const val LINK_TYPE = Reg.MEM_LINK_TYPE
        const val FILE_SLOT = Reg.MEM_FILE_SLOT
        const val RTX_OFFSET = Reg.MEM_RTX_OFFSET
        const val RTX_LENGTH = Reg.MEM_RTX_LENGTH
    }
}

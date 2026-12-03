package com.supermemo.reader

import com.supermemo.data.ElementTable
import com.supermemo.engine.RefFormat
import com.supermemo.engine.RegistrySnapshot
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  原文来源定位（N 模块 · 阅读器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 两件事：
 *   1. **正文内定位**：给一个选区（Extractor 协议偏移），回答「在第几块 / 什么类型 /
 *      块内哪个位置 / 对应正文 HTML 的哪个下标 / 选中的字 / 是否落在链接里」。
 *   2. **来源链接**：读元素 `+44 ReferenceNo` → `registry/reference.dat` →
 *      Reference 注册表，拿出 `Link` / `Source` 字段（网页导入的文章通常在这里）。
 *
 * 为什么单独成文件：Extract/Cloze 的子元素要记「从哪来」，以及 UI 的「原文来源」面板。
 */
data class SourceLocation(
    val blockIndex: Int,
    val blockId: Int,
    val blockKind: BlockKind,
    /** 块在文档里的序号（0 基；列表块按块计，不按项计） */
    val lineIndex: Int,
    /** 块内 UTF-16 区间 */
    val localStart: Int,
    val localEnd: Int,
    /** Extractor 协议区间（码点） */
    val protocolStart: Int,
    val protocolEnd: Int,
    /** 序列化正文里的 HTML 下标区间 */
    val htmlStart: Int,
    val htmlEnd: Int,
    val text: String,
    /** 选区完全落在某个链接里时给出 href */
    val href: String?,
    val blockText: String
) {
    /** 「第 3 块（段落）· 第 12–20 字 · HTML [345, 353)」 */
    fun describe(): String {
        val kindName = when (blockKind) {
            BlockKind.PARAGRAPH -> "段落"
            BlockKind.HEADING -> "标题"
            BlockKind.QUOTE -> "引用"
            BlockKind.LIST -> "列表"
            BlockKind.CODE -> "代码"
            BlockKind.IMAGE -> "图片"
            BlockKind.HR -> "分隔线"
            BlockKind.RAW -> "原文块"
        }
        return "第 ${blockIndex + 1} 块（$kindName）· 块内 [$localStart, $localEnd) · " +
            "协议 [$protocolStart, $protocolEnd) · HTML [$htmlStart, $htmlEnd)" +
            (href?.let { " · 链接 $it" } ?: "")
    }
}

object SourceLocator {

    /**
     * 协议区间 → [SourceLocation]。
     *
     * 越界夹取；空区间（end <= start）也返回（光标位置的定位）。
     */
    fun locate(doc: HtmlDoc, protocolStart: Int, protocolEnd: Int): SourceLocation? {
        if (doc.blocks.isEmpty()) return null
        val s = minOf(protocolStart, protocolEnd).coerceAtLeast(0)
        val e = maxOf(protocolStart, protocolEnd).coerceAtLeast(0)
        val hitS = doc.locateProtocol(s) ?: return null
        val hitE = doc.locateProtocol(e) ?: hitS
        val block = doc.blocks[hitS.blockIndex]
        val rendered = renderBlock(block)
        // 块起始的正文 HTML 下标
        var htmlStartOfBlock = doc.leading.length
        for (i in 0 until hitS.blockIndex) {
            htmlStartOfBlock += doc.blocks[i].sepBefore.length + renderBlock(doc.blocks[i]).length
        }
        htmlStartOfBlock += block.sepBefore.length

        val map = RenderedMap(rendered)
        val localS = hitS.textIndex.coerceIn(0, block.text.length)
        val localE = if (hitE.blockIndex == hitS.blockIndex) {
            hitE.textIndex.coerceIn(0, block.text.length)
        } else {
            block.text.length
        }
        val htmlStart = htmlStartOfBlock + map.htmlIndexAtTextIndex(localS)
        val htmlEnd = htmlStartOfBlock + map.htmlIndexAtTextIndex(localE)
        val inline = if (block.kind == BlockKind.LIST) {
            InlineText(block.text)
        } else {
            block.inline
        }
        val href = if (localE > localS) {
            inline.marksOf(MarkKind.LINK).firstOrNull {
                it.start <= localS && it.end >= localE
            }?.arg
        } else {
            inline.marksOf(MarkKind.LINK).firstOrNull { localS >= it.start && localS < it.end }?.arg
        }
        val full = doc.serialize()
        val text = ExtractorSlice.of(full, s, e)
        return SourceLocation(
            blockIndex = hitS.blockIndex,
            blockId = block.id,
            blockKind = block.kind,
            lineIndex = hitS.blockIndex,
            localStart = localS,
            localEnd = localE,
            protocolStart = s,
            protocolEnd = e,
            htmlStart = htmlStart,
            htmlEnd = htmlEnd,
            text = text,
            href = href,
            blockText = block.text
        )
    }

    /**
     * 元素的来源链接（Reference 的 Link / Source 字段），去重、非空。
     * 没有引用 / 注册表缺失 → 空列表。
     */
    fun sourceLinks(collectionRoot: File, slot: Int): List<String> {
        val out = LinkedHashSet<String>()
        runCatching {
            val infoFile = File(collectionRoot, "info${File.separator}ElementInfo.dat")
            if (!infoFile.isFile) return emptyList<String>()
            val table = ElementTable(infoFile.readBytes())
            val info = table.info(slot) ?: return emptyList<String>()
            val referenceNo = info.referenceNo
            if (referenceNo <= 0) return emptyList<String>()
            val dat = File(collectionRoot, "registry${File.separator}reference.dat")
            if (!dat.isFile) return emptyList<String>()
            val snap = RegistrySnapshot.load(collectionRoot, RefFormat.FAMILY)
            val ref = RefFormat.read(dat.readBytes(), referenceNo) { id -> snap.memberText(id) }
                ?: return emptyList<String>()
            for (v in listOf(ref.link, ref.source)) {
                val t = v.trim()
                if (t.isNotEmpty()) out.add(t)
            }
        }
        return out.toList()
    }

    /** 元素自己的槽位（= ReadPointComponent 的空值判断辅助：是否有组件）。 */
    fun hasComponentGroup(collectionRoot: File, slot: Int): Boolean =
        ReadPointCodec.componPosOf(collectionRoot, slot) >= 0
}

/** 用 Extractor 口径切正文（与 `ExtractionTextBridge` 的 Selection.text 同源）。 */
internal object ExtractorSlice {
    fun of(body: String, protocolStart: Int, protocolEnd: Int): String {
        val plain = com.supermemo.engine.Extractor.stripTags(body)
        return com.supermemo.engine.Extractor.sliceChars(plain, protocolStart, protocolEnd)
    }
}

/** 正文 HTML 里某块的原文起点（调试/测试用）。 */
internal fun HtmlDoc.htmlStartOfBlock(blockIndex: Int): Int {
    if (blockIndex !in blocks.indices) return -1
    var at = leading.length
    for (i in 0 until blockIndex) at += blocks[i].sepBefore.length + renderBlock(blocks[i]).length
    return at + blocks[blockIndex].sepBefore.length
}

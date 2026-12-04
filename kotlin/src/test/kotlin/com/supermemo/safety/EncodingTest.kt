package com.supermemo.safety

import com.supermemo.core.ImportKind
import com.supermemo.core.ImportRequest
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.ImportText
import com.supermemo.engine.Importer
import java.io.File
import java.nio.charset.Charset
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  7. 文件编码（UTF-8 / UTF-16 BOM / GB18030）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 源文本按「BOM → 严格 UTF-8 → 严格 GB18030」识别；落盘统一 UTF-8。
 * 断言分两层：
 *   · [ImportText.decode]（纯函数）能正确识别；
 *   · 导入集合后重开，标题/正文正确，且 `elements/<slot>.HTM` 是合法 UTF-8
 *     （不含 U+FFFD 替换符）。
 */
class EncodingTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    private val firstLine = "中文标题第一行"
    private val secondLine = "第二行正文内容"

    private fun importOne(root: File, file: File): ImportReportView {
        val store = assertNotNull(CollectionStore.open(root.path))
        val report = Importer(store).importItems(
            ImportRequest(
                parentSlot = 7,
                kind = ImportKind.TEXT,
                sources = listOf(file.path),
                makeTopic = true,
                splitByParagraph = false
            )
        )
        assertTrue(report.ok, "导入失败：${report.messages.joinToString("; ")}")
        assertEquals(1, report.created, "应导入 1 个元素：${report.messages.joinToString("; ")}")
        val slot = report.newSlots.single()
        val reopened = assertNotNull(CollectionStore.open(root.path))
        return ImportReportView(slot, reopened.title(slot), reopened.body(slot))
    }

    private data class ImportReportView(val slot: Int, val title: String, val body: String)

    private fun assertUtf8Htm(root: File, slot: Int) {
        val htm = File(root, "elements${File.separator}$slot.HTM")
        assertTrue(htm.isFile, "elements/$slot.HTM 必须存在")
        val text = String(htm.readBytes(), Charsets.UTF_8)
        assertFalse(text.contains('\uFFFD'), "落盘 HTML 不能含 UTF-8 替换符：$text")
        assertTrue(text.contains(secondLine), "落盘 HTML 必须含完整中文正文：$text")
    }

    @Test
    fun utf8TextRoundTrips() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val text = "$firstLine\n$secondLine"
        val file = File(srcDir, "utf8.txt").also { it.writeBytes(text.toByteArray(Charsets.UTF_8)) }

        assertEquals(text, ImportText.decode(file.readBytes()), "UTF-8 纯函数解码")
        val view = importOne(root, file)
        assertEquals(firstLine, view.title)
        assertTrue(view.body.contains(secondLine), "正文：${view.body}")
        assertUtf8Htm(root, view.slot)
    }

    @Test
    fun utf16BomTextRoundTrips() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val text = "$firstLine\n$secondLine"
        // Windows 常见：UTF-16LE + BOM（FF FE）
        val bytes = byteArrayOf(0xFF.toByte(), 0xFE.toByte()) +
            text.toByteArray(Charsets.UTF_16LE)
        val file = File(srcDir, "utf16le.txt").also { it.writeBytes(bytes) }

        assertEquals(text, ImportText.decode(file.readBytes()), "UTF-16LE BOM 解码")
        val view = importOne(root, file)
        assertEquals(firstLine, view.title)
        assertTrue(view.body.contains(secondLine), "正文：${view.body}")
        assertUtf8Htm(root, view.slot)
    }

    @Test
    fun gb18030TextRoundTrips() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val text = "$firstLine\n$secondLine"
        val gb = Charset.forName("GB18030")
        val file = File(srcDir, "gb18030.txt").also { it.writeBytes(text.toByteArray(gb)) }

        assertEquals(text, ImportText.decode(file.readBytes()), "GB18030 解码")
        val view = importOne(root, file)
        assertEquals(firstLine, view.title)
        assertTrue(view.body.contains(secondLine), "正文：${view.body}")
        assertUtf8Htm(root, view.slot)
    }
}

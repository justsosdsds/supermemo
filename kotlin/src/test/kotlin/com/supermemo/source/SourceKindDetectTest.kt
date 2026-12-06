package com.supermemo.source

import com.supermemo.core.SourceKind
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * 原文类型识别：扩展名 + 文件头魔数。
 *
 * 为什么要单测：PDF / 图片导入的分流全靠 detectKind，
 * 判断错就会走错导入器（比如把图片当 PDF 解析）。
 * GUI 点一次只能覆盖一种格式，这里把 6 种情况一次覆盖完。
 */
class SourceKindDetectTest {

    private fun tmp(name: String, head: ByteArray): File {
        val f = File(System.getProperty("java.io.tmpdir"), "sm19-kind-" + System.nanoTime() + "-" + name)
        f.deleteOnExit()
        f.writeBytes(head)
        return f
    }

    private fun bytes(vararg v: Int): ByteArray = ByteArray(v.size) { v[it].toByte() }

    @Test
    fun pdfMagicIsDetected() {
        val f = tmp("noext.bin", "%PDF-1.7\n1 0 obj".toByteArray())
        assertEquals(SourceKind.PDF, SourceLibraryImpl.detectKind(f))
    }

    @Test
    fun pngMagicIsDetected() {
        val f = tmp("noext.bin", bytes(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(f))
    }

    @Test
    fun jpegMagicIsDetected() {
        val f = tmp("noext.bin", bytes(0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(f))
    }

    @Test
    fun webpMagicIsDetected() {
        // RIFF....WEBP
        val head = "RIFF".toByteArray() + bytes(0x20, 0x00, 0x00, 0x00) + "WEBPVP8 ".toByteArray()
        val f = tmp("noext.bin", head)
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(f))
    }

    @Test
    fun extensionsAreDetectedWithoutMagic() {
        assertEquals(SourceKind.PDF, SourceLibraryImpl.detectKind(tmp("a.pdf", ByteArray(0))))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(tmp("a.webp", ByteArray(0))))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(tmp("a.jpg", ByteArray(0))))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(tmp("a.jpeg", ByteArray(0))))
        assertEquals(SourceKind.IMAGE, SourceLibraryImpl.detectKind(tmp("a.png", ByteArray(0))))
        assertEquals(SourceKind.EPUB, SourceLibraryImpl.detectKind(tmp("a.epub", ByteArray(0))))
    }

    /**
     * 真实图片导入：确认 IMAGE 类型会建出 original.<ext> + 壳页面，
     * 且**原文件字节不变**（需求：原文件不改）。
     */
    @Test
    fun importImageKeepsOriginalBytesAndBuildsShellPage() {
        val root = File(System.getProperty("java.io.tmpdir"), "sm19-img-" + System.nanoTime())
        root.mkdirs()
        try {
            // 造一张最小合法 PNG（1x1 透明）
            val png = bytes(
                0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
                0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
                0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
                0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
                0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
                0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
                0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
                0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
                0x42, 0x60, 0x82
            )
            val src = File(root, "pic.png")
            src.writeBytes(png)

            val lib = SourceLibraryImpl(root)
            val doc = lib.importSource(src, null)
            requireNotNull(doc) { "导入失败：${lib.lastError}" }
            assertEquals(SourceKind.IMAGE, doc.kind)

            val dir = File(File(root, "sources"), doc.sourceId)
            val original = File(dir, "original.png")
            assertEquals(true, original.isFile, "原文件副本应存在")
            assertEquals(
                true, original.readBytes().contentEquals(png),
                "原文件必须逐字节保留（需求：原始文件不修改）"
            )
            assertEquals(true, File(dir, "pages/p1.xhtml").isFile, "壳页面应存在")
        } finally {
            root.deleteRecursively()
        }
    }
}

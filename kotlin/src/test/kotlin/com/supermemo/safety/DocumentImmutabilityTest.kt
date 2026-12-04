package com.supermemo.safety

import com.supermemo.core.SourceKind
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  2. 原始文档哈希不变（HTML / EPUB）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原文库的设计前提是：`sources/<id>/original.*` 是用户原文件的**逐字节副本**，
 * 之后的阅读、抽取、改集合都只能动 `pages/`、`assets/`、`manifest.json`，
 * 绝不允许回写 `original.*`。这里用 SHA-256 对比源文件与落盘副本。
 */
class DocumentImmutabilityTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun htmlImportKeepsOriginalByteForByte() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val html = SafetyTestSupport.writeHtmlFixture(srcDir)
        val sourceHash = SafetyTestSupport.sha256(html)

        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(
            lib.importSource(html, SourceKind.HTML),
            "HTML 导入失败：${lib.lastError}"
        )

        val dir = lib.sourceDir(doc.sourceId)
        val originals = dir.listFiles()?.filter { it.isFile && it.name.startsWith("original.") } ?: emptyList()
        assertEquals(1, originals.size, "sources/${doc.sourceId} 必须恰好有一个 original.*")
        assertEquals(sourceHash, SafetyTestSupport.sha256(originals.single()),
            "original.${html.extension} 必须与源文件逐字节相同")
        assertEquals(sourceHash, SafetyTestSupport.sha256(html), "源文件本身也不允许被导入器改写")

        // 页面 / manifest 落地，但原文件不动
        assertTrue(File(dir, "manifest.json").isFile, "manifest.json 必须存在")
        assertEquals(1, doc.chapters.size)
        assertTrue(File(dir, doc.chapters.single().renderPath.replace('/', File.separatorChar)).isFile,
            "章节页面必须存在：${doc.chapters.single().renderPath}")
        assertTrue(doc.assetCount >= 2, "pic.png + style.css 应复制进 assets/：${doc.assetCount}")
        assertTrue(lib.verify().isEmpty(), "导入后原文库自检应为空：${lib.verify()}")

        // 再次导入/重读原文库后，original.* 仍必须是同一份字节
        val reopened = SourceLibraryImpl(root)
        assertEquals(emptyList(), reopened.verify())
        assertEquals(sourceHash, SafetyTestSupport.sha256(originals.single()))
    }

    @Test
    fun epubImportKeepsOriginalByteForByte() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val epub = SafetyTestSupport.writeEpubFixture(srcDir)
        val sourceHash = SafetyTestSupport.sha256(epub)

        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(
            lib.importSource(epub, SourceKind.EPUB),
            "EPUB 导入失败：${lib.lastError}"
        )

        val dir = lib.sourceDir(doc.sourceId)
        val originals = dir.listFiles()?.filter { it.isFile && it.name.startsWith("original.") } ?: emptyList()
        assertEquals(1, originals.size)
        assertEquals("original.epub", originals.single().name)
        assertEquals(sourceHash, SafetyTestSupport.sha256(originals.single()),
            "original.epub 必须与源文件逐字节相同")

        assertEquals(2, doc.chapters.size, "样书有 2 章")
        assertTrue(doc.assetCount >= 2, "CSS + PNG 应复制进 assets/：${doc.assetCount}")
        assertTrue(doc.assetBytes >= 0)
        doc.chapters.forEach { ch ->
            assertTrue(
                File(dir, ch.renderPath.replace('/', File.separatorChar)).isFile,
                "章节页面缺失：${ch.renderPath}"
            )
        }
        assertTrue(lib.verify().isEmpty(), "导入后原文库自检应为空：${lib.verify()}")

        // 再打开一次：original.epub 不变
        val reopened = SourceLibraryImpl(root)
        assertTrue(reopened.source(doc.sourceId) != null, "重开原文库应能找回 ${doc.sourceId}")
        assertEquals(sourceHash, SafetyTestSupport.sha256(originals.single()))
    }
}

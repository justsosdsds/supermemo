package com.supermemo.safety

import com.supermemo.core.ElementType
import com.supermemo.core.SourceKind
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultBackupService
import com.supermemo.engine.putReadPoint
import com.supermemo.reader.ReadPointCodec
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  9. 中文路径 / 空格 / 特殊字符（（））
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 集合目录名、源文件名、备份目录名全部含中文 + 空格 + `（）`：
 * 写元素、写阅读点、导入原文、备份，全部必须正常。
 * （PowerShell 5.1 的编码问题只影响命令行传参；这里走 Java File API，不经过命令行。）
 */
class PathRobustnessTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun chineseSpacedPathWorksForReadWriteImportAndBackup() {
        val collectionName = "中文 集合（数据安全）"
        val root = SafetyTestSupport.freshCopy(collectionName)
        assertTrue(root.name.contains("中文"), "集合目录名应含中文：${root.name}")
        assertTrue(root.name.contains(" "), "集合目录名应含空格：${root.name}")
        assertTrue(root.name.contains("（") && root.name.contains("）"),
            "集合目录名应含全角括号：${root.name}")

        // 1) 元素读写（标题/正文/阅读点）
        val store = assertNotNull(CollectionStore.open(root.path), "中文路径集合打不开：${root.path}")
        val title = "中文标题 （特殊字符）"
        val body = "正文：中文、emoji 😀、符号【】（）&。"
        val slot = store.transaction {
            createElement(parentSlot = 7, type = ElementType.TOPIC, title = title, body = body)
        }
        store.transaction { putReadPoint(slot, 3, 2, 1, 11) }

        val reopened = assertNotNull(CollectionStore.open(root.path))
        assertEquals(title, reopened.title(slot))
        assertEquals(body, reopened.body(slot))
        val rp = assertNotNull(ReadPointCodec.readFromDisk(root, slot))
        assertEquals(3, rp.start)
        assertEquals(2, rp.length)
        assertEquals(11, rp.scrollTop)

        // 2) 原文导入（源文件名含中文 + 空格 + 括号）
        val srcDir = SafetyTestSupport.tempDir("中文 源目录（安全）-")
        val html = SafetyTestSupport.writeHtmlFixture(srcDir)
        val sourceHash = SafetyTestSupport.sha256(html)
        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(lib.importSource(html, SourceKind.HTML), "中文路径导入失败：${lib.lastError}")
        val sourceDir = lib.sourceDir(doc.sourceId)
        val original = sourceDir.listFiles()!!.single { it.isFile && it.name.startsWith("original.") }
        assertEquals(sourceHash, SafetyTestSupport.sha256(original))
        assertTrue(lib.verify().isEmpty(), "中文路径原文库自检失败：${lib.verify()}")

        // 3) 备份到含中文 + 空格 + 括号的目录
        val backupRoot = File(SafetyTestSupport.tempDir("备份 根（中文）-"), "备份 目录（安全）")
        assertTrue(backupRoot.mkdirs())
        val service = DefaultBackupService(root.path)
        val info = assertNotNull(service.backup(backupRoot.path), "中文路径备份失败")
        assertTrue(File(info.path).isDirectory)
        val listed = service.listBackups(backupRoot.path)
        assertEquals(1, listed.size, "listBackups 应能识别中文路径备份")
        assertEquals(info.path, listed.single().path)

        // 4) 备份后集合仍可读，元素与原文都在
        val afterBackup = assertNotNull(CollectionStore.open(root.path))
        assertEquals(title, afterBackup.title(slot))
        assertEquals(sourceHash, SafetyTestSupport.sha256(original))
    }
}

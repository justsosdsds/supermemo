package com.supermemo.safety

import com.supermemo.core.ImportKind
import com.supermemo.core.ImportRequest
import com.supermemo.core.SourceKind
import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultBackupService
import com.supermemo.engine.Importer
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  5. 备份与恢复
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 口径：`collectionHashes` 排除 `temp/`、`recover/`、`backup.json`、`*.Kno`
 * （备份服务本来就不备份前两者；后两者是备份元数据/索引）。
 * 备份 → 改数据 → 恢复后，要求与备份时的集合数据**哈希完全一致**。
 */
class BackupRestoreTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun backupThenModifyThenRestoreReturnsExactHashes() {
        val root = SafetyTestSupport.freshCopy()
        val store = assertNotNull(CollectionStore.open(root.path))
        val before = SafetyTestSupport.collectionHashes(root)

        val backupDir = SafetyTestSupport.tempDir()
        val service = DefaultBackupService(root.path)
        val info = assertNotNull(service.backup(backupDir.path), "备份失败")
        assertEquals(before, SafetyTestSupport.collectionHashes(File(info.path)),
            "备份目录内容必须与备份时的集合数据逐字节一致")

        // 改数据：导入 2 个元素（写 info/*、registry/*、elements/*.HTM）
        val srcDir = SafetyTestSupport.tempDir()
        File(srcDir, "a.txt").writeText("恢复测试 A\n正文 A", Charsets.UTF_8)
        File(srcDir, "b.txt").writeText("恢复测试 B\n正文 B", Charsets.UTF_8)
        val report = Importer(store).importItems(
            ImportRequest(
                parentSlot = 7,
                kind = ImportKind.TEXT,
                sources = listOf(File(srcDir, "a.txt").path, File(srcDir, "b.txt").path),
                makeTopic = true,
                splitByParagraph = false
            )
        )
        assertTrue(report.ok, "导入失败：${report.messages.joinToString("; ")}")
        assertEquals(2, report.created)
        assertNotEquals(before, SafetyTestSupport.collectionHashes(root), "恢复前集合必须已经改变")

        assertTrue(service.restore(info.path), "restore() 必须成功")
        assertEquals(before, SafetyTestSupport.collectionHashes(root),
            "恢复后集合哈希必须回到备份时状态")

        // 重开：还是 11 个活元素，且集合自洽
        val reopened = assertNotNull(CollectionStore.open(root.path))
        assertEquals(11, reopened.elementTable().liveCount())
        assertEquals(11, reopened.queue().size)
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "恢复后的集合必须通过完整性检查")
    }

    @Test
    fun backupAndRestoreKeepSourceLibraryBytes() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val html = SafetyTestSupport.writeHtmlFixture(srcDir)
        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(lib.importSource(html, SourceKind.HTML), "导入失败：${lib.lastError}")
        val sourceDir = lib.sourceDir(doc.sourceId)
        val original = sourceDir.listFiles()!!.single { it.isFile && it.name.startsWith("original.") }
        val originalHash = SafetyTestSupport.sha256(original)
        val before = SafetyTestSupport.collectionHashes(root)

        val backupDir = SafetyTestSupport.tempDir()
        val service = DefaultBackupService(root.path)
        val info = assertNotNull(service.backup(backupDir.path), "备份失败")

        // 破坏副本里的原文与一个资源
        original.appendBytes(byteArrayOf(0x41, 0x42, 0x43))
        val asset = File(sourceDir, "assets").walkTopDown().first { it.isFile }
        asset.appendBytes(byteArrayOf(0x7F))
        assertNotEquals(before, SafetyTestSupport.collectionHashes(root), "破坏后集合必须改变")

        assertTrue(service.restore(info.path), "restore() 必须成功")
        assertEquals(originalHash, SafetyTestSupport.sha256(original),
            "恢复后 original.* 必须逐字节回到备份时状态")
        assertEquals(before, SafetyTestSupport.collectionHashes(root),
            "恢复后 sources/ 全体哈希必须回到备份时状态")
        assertTrue(SourceLibraryImpl(root).verify().isEmpty(),
            "恢复后的原文库必须通过自检")
    }
}

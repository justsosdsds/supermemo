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
 *  4. 资源完整性（assets 与 manifest 对账）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * `manifest.json` 记的是「导入那一刻 assets/ 里每个文件的路径与字节数」。
 * 这里逐文件对账（条数、路径、大小），再把整个 assets/ 的 SHA-256 快照存下来，
 * 重开原文库并跑 `verify()`（只读）后要求快照完全不变。
 *
 * 说明：manifest 本身**没有**存每个资源的 SHA-256（只有 original.* 的 `extra.sha256`），
 * 所以「哈希与 manifest 一致」在本实现里只能证明「导入后未被改动」；原文件哈希由
 * [DocumentImmutabilityTest] 单独证明。
 */
class SourceIntegrityTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun assetManifestMatchesDiskExactly() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val html = SafetyTestSupport.writeHtmlFixture(srcDir)
        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(lib.importSource(html, SourceKind.HTML), "导入失败：${lib.lastError}")

        val dir = lib.sourceDir(doc.sourceId)
        val assetsDir = File(dir, "assets")
        val actual = assetsDir.walkTopDown().filter { it.isFile }.toList()
        assertTrue(actual.size >= 2, "至少要复制图片与 CSS，实际 ${actual.size}")

        // 与 SourceDocument 的统计一致
        assertEquals(actual.size, doc.assetCount, "磁盘资源数 != doc.assetCount")
        assertEquals(actual.sumOf { it.length() }, doc.assetBytes, "磁盘资源字节 != doc.assetBytes")

        // 与 manifest.json 逐条对账（直接解析落盘的 JSON 文本，不依赖内部 JSON 实现）
        val manifestText = File(dir, "manifest.json").readText(Charsets.UTF_8)
        fun manifestInt(key: String): Long =
            Regex("\"$key\"\\s*:\\s*(\\d+)").find(manifestText)!!.groupValues[1].toLong()
        assertEquals(actual.size.toLong(), manifestInt("assetCount"),
            "manifest.assetCount != 磁盘资源数")
        assertEquals(actual.sumOf { it.length() }, manifestInt("assetBytes"),
            "manifest.assetBytes != 磁盘资源字节")
        val entries = Regex("\"path\"\\s*:\\s*\"([^\"]+)\"\\s*,\\s*\"bytes\"\\s*:\\s*(\\d+)")
            .findAll(manifestText)
            .map { it.groupValues[1] to it.groupValues[2].toLong() }
            .toList()
        assertEquals(actual.size, entries.size, "manifest.assets 条数 != 磁盘文件数")

        val hashesBefore = LinkedHashMap<String, String>()
        for ((rel, bytes) in entries) {
            val f = File(assetsDir, rel)
            assertTrue(f.isFile, "manifest 记录的资源在磁盘上缺失：$rel")
            assertEquals(bytes, f.length(), "资源大小与 manifest 不一致：$rel")
            hashesBefore[rel] = SafetyTestSupport.sha256(f)
        }
        assertEquals(hashesBefore.keys, actual.map { it.relativeTo(assetsDir).invariantSeparatorsPath }.toSet())

        // 原文件哈希与 manifest.extra.sha256 一致
        val originalFile = Regex("\"originalFile\"\\s*:\\s*\"([^\"]+)\"").find(manifestText)!!
            .groupValues[1]
        val manifestSha = Regex("\"sha256\"\\s*:\\s*\"([0-9a-fA-F]+)\"").find(manifestText)!!
            .groupValues[1]
        val original = File(dir, originalFile)
        assertTrue(original.isFile)
        assertEquals(manifestSha, SafetyTestSupport.sha256(original),
            "manifest.extra.sha256 必须等于 original.* 的 SHA-256")

        // 重开原文库 + verify（只读）后资源一个字节都不许变
        val reopened = SourceLibraryImpl(root)
        assertTrue(reopened.verify().isEmpty(), "原文库自检失败：${reopened.verify()}")
        for ((rel, hash) in hashesBefore) {
            assertEquals(hash, SafetyTestSupport.sha256(File(assetsDir, rel)),
                "重开后资源被改动：$rel")
        }
    }

    @Test
    fun verifyDetectsTamperedAsset() {
        val root = SafetyTestSupport.freshCopy()
        val srcDir = SafetyTestSupport.tempDir()
        val html = SafetyTestSupport.writeHtmlFixture(srcDir)
        val lib = SourceLibraryImpl(root)
        val doc = assertNotNull(lib.importSource(html, SourceKind.HTML), "导入失败：${lib.lastError}")
        val assetsDir = File(lib.sourceDir(doc.sourceId), "assets")
        val victim = assetsDir.walkTopDown().first { it.isFile && it.name.endsWith(".png") }
        assertTrue(lib.verify().isEmpty(), "篡改前应无问题")

        // 只改副本：模拟资源被外部程序改坏
        victim.appendBytes(byteArrayOf(0x00, 0x01))
        val issues = lib.verify()
        assertTrue(
            issues.any { it.contains("资源大小变化") || it.contains("资源数量不符") },
            "verify() 必须能发现资源被改动，实际：$issues"
        )
        assertEquals(doc.assetCount, assetsDir.walkTopDown().count { it.isFile },
            "资源被外部改动时 verify() 只报告，不应自动删文件")
    }
}

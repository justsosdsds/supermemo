package com.supermemo.safety

import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  1. 母本只读 / 副本隔离
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 证明两件事：
 *   1. 母本 `C:\supermemo\systems\EXTEST` 的 `info/ElementInfo.dat` 指纹仍是
 *      `ECEC7FAC6849A9FF...`（整个测试套件跑完后由本类再验一次）；
 *   2. 所有写测试用的 `freshCopy()` 都是 `%TEMP%` 下**独立唯一**的副本，
 *      复制本身不改母本，写一个副本也不影响另一个副本。
 */
class MasterReadOnlyTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun masterInfoHashStillHasTheReadOnlyFingerprint() {
        SafetyTestSupport.requireMasterAvailable()
        val hash = SafetyTestSupport.masterHash()
        assertEquals(
            SafetyTestSupport.MASTER_INFO_SHA256_PREFIX,
            hash.substring(0, 16).uppercase(),
            "母本 ElementInfo.dat 指纹变了：$hash（母本只能读，绝不能写）"
        )
    }

    @Test
    fun freshCopiesAreUniqueAndWritingOneNeverTouchesMasterOrAnother() {
        val masterBefore = SafetyTestSupport.hashes(SafetyTestSupport.master)
        val a = SafetyTestSupport.freshCopy()
        val b = SafetyTestSupport.freshCopy()

        // 唯一性：父目录/完整路径都不同
        assertNotEquals(a.parentFile.canonicalPath, b.parentFile.canonicalPath)
        assertNotEquals(a.canonicalPath, b.canonicalPath)
        assertTrue(a.name.contains("-"), "副本名应带随机后缀：${a.name}")
        assertTrue(b.name.contains("-"), "副本名应带随机后缀：${b.name}")

        // 都在 %TEMP% 下，不在母本里面
        val tmpRoot = java.io.File(System.getProperty("java.io.tmpdir")).canonicalFile
        assertTrue(
            a.canonicalPath.startsWith(tmpRoot.path),
            "副本必须在 %TEMP% 下：${a.canonicalPath}"
        )
        assertTrue(
            !a.canonicalPath.startsWith(SafetyTestSupport.master.canonicalPath),
            "副本绝不能落在母本目录里：${a.canonicalPath}"
        )

        // 副本与母本逐字节相同（ElementInfo.dat）
        assertEquals(
            SafetyTestSupport.masterHash(),
            SafetyTestSupport.sha256(java.io.File(a, "info/ElementInfo.dat"))
        )
        assertEquals(
            SafetyTestSupport.masterHash(),
            SafetyTestSupport.sha256(java.io.File(b, "info/ElementInfo.dat"))
        )

        // 写 a：b 与母本都必须一个字节不变
        val bBefore = SafetyTestSupport.hashes(b)
        java.io.File(a, "info/ElementInfo.dat").appendBytes(byteArrayOf(0x41))
        java.io.File(a, "临时写入.txt").writeText("只允许写副本", Charsets.UTF_8)
        assertEquals(bBefore, SafetyTestSupport.hashes(b), "写副本 a 不能影响副本 b")
        assertEquals(masterBefore, SafetyTestSupport.hashes(SafetyTestSupport.master), "任何测试都不许写母本")
        assertEquals(
            SafetyTestSupport.MASTER_INFO_SHA256_PREFIX,
            SafetyTestSupport.masterHash().substring(0, 16).uppercase()
        )
    }
}

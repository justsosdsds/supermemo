package com.supermemo.data

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 两阶段提交的数据安全测试（对应 smextract.CommitFiles）。
 *
 * 三条必须成立的性质：
 *   1. 阶段 1（写 .tmp）中途失败 -> 原文件一个字节不动，且不留 .tmp；
 *   2. 阶段 2（rename 覆盖）中途失败 -> 已换掉的文件按 .bak 回滚，原文件内容复原；
 *   3. 成功路径 -> 内容真的变了，且不留 .tmp / .bak。
 */
class TwoPhaseCommitTest {

    private fun tempDir(): File = Files.createTempDirectory("kt-commit").toFile()

    private fun newFile(dir: File, name: String, bytes: IntArray): File {
        val f = File(dir, name)
        f.writeBytes(ByteArray(bytes.size) { bytes[it].toByte() })
        return f
    }

    private fun dump(f: File): String = ByteIO.hex(f.readBytes())

    private fun assertNoLeftovers(dir: File) {
        val leftovers = dir.listFiles()?.filter { it.name.endsWith(".tmp") || it.name.endsWith(".bak") }
            ?: emptyList()
        assertTrue(leftovers.isEmpty(), "leftover temp files: ${leftovers.map { it.name }}")
    }

    @Test
    fun stage1FailureLeavesOriginalsUntouched() {
        val dir = tempDir()
        val a = newFile(dir, "a.dat", intArrayOf(1, 2, 3))
        val b = newFile(dir, "b.dat", intArrayOf(4, 5, 6))
        val beforeA = dump(a)
        val beforeB = dump(b)

        var calls = 0
        val res = TwoPhaseCommit.commit(
            listOf(
                FileWrite(a, byteArrayOf(9, 9)),
                FileWrite(b, byteArrayOf(8, 8))
            ),
            writeHook = { f, data ->
                calls++
                if (calls == 2) throw java.io.IOException("simulated disk full")
                f.writeBytes(data)
            }
        )

        assertFalse(res.ok, "commit must fail")
        assertTrue(res.error.contains("stage 1"), "error should mention stage 1: ${res.error}")
        assertEquals(beforeA, dump(a), "a.dat must be byte-identical")
        assertEquals(beforeB, dump(b), "b.dat must be byte-identical")
        assertNoLeftovers(dir)
    }

    @Test
    fun stage2FailureRollsBackAlreadyReplacedFiles() {
        val dir = tempDir()
        val a = newFile(dir, "a.dat", intArrayOf(1, 2, 3))
        val b = newFile(dir, "b.dat", intArrayOf(4, 5, 6))
        val beforeA = dump(a)
        val beforeB = dump(b)

        // 第一个文件正常替换；第二个文件的 tmp -> target 故意失败
        val res = TwoPhaseCommit.commit(
            listOf(
                FileWrite(a, byteArrayOf(9, 9)),
                FileWrite(b, byteArrayOf(8, 8))
            ),
            renameHook = { from, to ->
                if (from.name.startsWith("b.dat") && from.name.endsWith(".tmp")) {
                    false
                } else {
                    if (to.exists()) to.delete()
                    from.renameTo(to)
                }
            }
        )

        assertFalse(res.ok, "commit must fail")
        assertTrue(res.error.contains("stage 2"), "error should mention stage 2: ${res.error}")
        assertEquals(beforeA, dump(a), "a.dat must be restored from .bak")
        assertEquals(beforeB, dump(b), "b.dat must be untouched")
        assertNoLeftovers(dir)
    }

    @Test
    fun successReplacesEveryFile() {
        val dir = tempDir()
        val a = newFile(dir, "a.dat", intArrayOf(1, 2, 3))
        val b = newFile(dir, "b.dat", intArrayOf(4, 5, 6))

        val res = TwoPhaseCommit.commit(
            listOf(
                FileWrite(a, byteArrayOf(9, 9)),
                FileWrite(b, byteArrayOf(8, 8))
            )
        )

        assertTrue(res.ok, "commit must succeed: ${res.error}")
        assertEquals(listOf("a.dat", "b.dat"), res.written)
        assertContentEquals(byteArrayOf(9, 9), a.readBytes())
        assertContentEquals(byteArrayOf(8, 8), b.readBytes())
        assertNoLeftovers(dir)
    }

    @Test
    fun unchangedFilesAreSkipped() {
        val dir = tempDir()
        val a = newFile(dir, "a.dat", intArrayOf(1, 2, 3))
        val stamp = a.lastModified()

        val res = TwoPhaseCommit.commit(listOf(FileWrite(a, byteArrayOf(1, 2, 3))))

        assertTrue(res.ok)
        assertTrue(res.written.isEmpty(), "nothing changed -> nothing written")
        assertEquals(stamp, a.lastModified(), "file must not be touched")
        assertNoLeftovers(dir)
    }

    @Test
    fun newFileIsCreated() {
        val dir = tempDir()
        val c = File(dir, "new/c.dat")
        val res = TwoPhaseCommit.commit(listOf(FileWrite(c, byteArrayOf(7, 7, 7))))
        assertTrue(res.ok, res.error)
        assertTrue(c.isFile)
        assertContentEquals(byteArrayOf(7, 7, 7), c.readBytes())
        assertNoLeftovers(dir)
    }
}

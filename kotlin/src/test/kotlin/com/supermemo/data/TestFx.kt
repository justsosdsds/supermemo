package com.supermemo.data

import java.io.File
import java.security.MessageDigest

/**
 * 测试夹具：只读原版集合（默认 `C:\supermemo\systems\EXTEST`，可用环境变量
 * `SM19_EXTEST` 覆盖），写测试一律在 `C:\sm19probe\KT_*` 副本上做
 * （可用 `SM19_PROBE` 覆盖根目录）。
 *
 * ⚠ 绝不写 `C:\supermemo\systems\`：本夹具只提供 readBytes 级别的读取。
 */
object TestFx {

    val extest: File = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")

    val probeRoot: File = File(System.getenv("SM19_PROBE") ?: "C:\\sm19probe")

    fun available(): Boolean =
        extest.isDirectory && File(extest, "info${File.separator}ElementInfo.dat").isFile

    /**
     * 把 EXTEST 整个复制到 `C:\sm19probe\KT_<name>_<pid>_<seq>`，返回副本根目录。
     * `.Kno` 索引文件一起复制（原版打开集合需要它）。
     *
     * ⚠ 目录名必须**每次唯一**：同一个工作目录里可能有别的 agent / 另一个 Gradle 构建
     * 同时在跑测试，共用一个 `KT_DATA_CORE` 会在 copyRecursively 中途撞车
     * （实测错误：`Source file wasn't copied completely` / `FileAlreadyExistsException`）。
     */
    fun freshProbe(name: String): File {
        probeRoot.mkdirs()
        val runRoot = File(probeRoot, "kt_runs")
        runRoot.mkdirs()
        cleanStaleProbes(runRoot)
        val dest = File(runRoot, "KT_${name}_${ProcessHandle.current().pid()}_${seq.incrementAndGet()}_${System.nanoTime()}")
        extest.copyRecursively(dest, overwrite = true)
        val kno = File(extest.parentFile, extest.name + ".Kno")
        if (kno.isFile) {
            kno.copyTo(File(dest.parentFile, dest.name + ".Kno"), overwrite = true)
        }
        return dest
    }

    private val seq = java.util.concurrent.atomic.AtomicInteger(0)

    /** 删掉 30 分钟前的旧副本（尽力而为，失败忽略）。 */
    private fun cleanStaleProbes(runRoot: File) {
        val cutoff = System.currentTimeMillis() - 30 * 60 * 1000L
        runRoot.listFiles()?.forEach { f ->
            try {
                if (f.lastModified() < cutoff) f.deleteRecursively()
            } catch (e: Exception) {
                // 另一个进程可能正在用，忽略
            }
        }
    }

    fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val digest = md.digest(file.readBytes())
        return digest.joinToString("") { String.format("%02x", it.toInt() and 0xFF) }
    }

    /** 一个集合里所有文件的 SHA-256（相对路径 → hash），用来断言「一个字节都没动」。 */
    fun snapshot(root: File): Map<String, String> {
        if (!root.isDirectory) return emptyMap()
        return root.walkTopDown()
            .filter { it.isFile }
            .sortedBy { it.relativeTo(root).path }
            .associate { it.relativeTo(root).path to sha256(it) }
    }

    /** 集合里残留的 .tmp / .bak（两阶段提交失败时不该留下） */
    fun leftovers(root: File): List<String> {
        if (!root.isDirectory) return emptyList()
        return root.walkTopDown()
            .filter { it.isFile && (it.name.endsWith(".tmp") || it.name.endsWith(".bak")) }
            .map { it.relativeTo(root).path }
            .toList()
    }

    fun readRel(root: File, rel: String): ByteArray {
        val f = File(root, rel.replace('/', File.separatorChar))
        return if (f.isFile) f.readBytes() else ByteArray(0)
    }
}

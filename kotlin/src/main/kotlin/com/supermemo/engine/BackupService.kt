package com.supermemo.engine

import com.supermemo.core.BackupInfo
import com.supermemo.core.BackupService
import com.supermemo.core.CollectionReader
import com.supermemo.data.ByteIO
import com.supermemo.data.ComponCodec
import com.supermemo.data.ContentsBuffer
import com.supermemo.data.ElementTable
import com.supermemo.data.Int32ArrayFile
import com.supermemo.data.Reg
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  BackupService —— 备份 / 恢复 / 完整性检查（H 模块）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版对应的入口（LCL 层的 File ▸ Backup / Restore，未迁移进 Kotlin UI）：
 *   · 备份 = 整集合目录快照；`temp/`、`recover/` 是批次中间态/崩溃恢复目录，
 *     **不备份**（与任务书一致）；
 *   · 同级的 `<name>.Kno` 索引文件单独复制进备份目录根部，恢复时再放回集合旁边；
 *   · 备份目录里写 `backup.json` 元数据（时间/文件数/字节数/源路径），
 *     `listBackups` 就靠它识别哪些子目录是有效备份。
 *
 * ── 目录布局 ─────────────────────────────────────────────────────────────
 * ```
 * <targetDir>/<collName>_<yyyyMMdd_HHmmss>/     ← 备份 = 集合副本
 *     info/…  registry/…  elements/…
 *     <collName>.Kno                            ← 同级索引文件（如果原集合有）
 *     backup.json                               ← 元数据（不是集合文件）
 * ```
 * 先复制到 `.<dest>.tmp` 再整体改名 —— 半成品目录永远不会被当成有效备份。
 * 恢复时同样先做 `<collName>_before-restore/` 快照，再换入备份内容；
 * 换入后校验文件长度，失败就从 before-restore 回滚。
 *
 * ── 完整性检查（verify）───────────────────────────────────────────────────
 *   1. `ElementInfo.dat` 大小 % 118 == 0
 *   2. `contents.dat` 大小 % 37 == 0
 *   3. `RepetitionHistory.dat` 大小 % 39 == 0
 *   4. `repetitions.dat` 大小 % 4 == 0
 *   5. 活元素数 vs `priority.sub` 长度（另外查重/缺/多）
 *   6. contents 父子链自洽（复用 `ContentsBuffer.verify`，容忍原版的死行）
 *   7. Text 注册表引用链（`useCount` 与 lst 链长一致）
 *   8. 逐元素：titleId 在 Text 成员范围内、lastHistoryRow 指向自己的历史行、
 *      componPos 能解析成组件组
 */
class DefaultBackupService(
    private val collectionRoot: String,
    private val collectionName: String = File(collectionRoot).name
) : BackupService {

    private val name: String
        get() = collectionName.ifBlank { File(collectionRoot).name }

    // ══════════════════════════════════════════════════════════════════════
    //  备份
    // ══════════════════════════════════════════════════════════════════════

    override fun backup(targetDir: String): BackupInfo? {
        val rawTarget = targetDir.trim()
        if (rawTarget.isEmpty()) return null
        val src = File(collectionRoot).absoluteFile
        if (!src.isDirectory || !infoFile(src).isFile) return null
        val target = File(rawTarget).absoluteFile
        if (isInside(target, src)) return null // 别把备份目录放进集合里（会无限递归）
        if (!target.isDirectory && !target.mkdirs()) return null

        val collName = name
        val ts = timestamp()
        var dest = File(target, "${collName}_$ts")
        var n = 2
        while (dest.exists()) {
            dest = File(target, "${collName}_${ts}_$n")
            n++
        }
        val staging = File(target, ".${dest.name}.tmp")
        return try {
            if (staging.exists()) staging.deleteRecursively()
            if (!staging.mkdirs()) return null

            val stats = copyTree(
                src, staging,
                excludeVolatileTopDirs = true,
                excludeNames = setOf("${collName.lowercase()}.kno")
            )
            // 同级 <name>.Kno（原版打开集合需要它）
            val kno = File(src.parentFile, "${src.name}.Kno")
            if (kno.isFile) {
                runCatching { kno.copyTo(File(staging, kno.name), overwrite = true) }
            }
            val createdAt = System.currentTimeMillis()
            File(staging, METADATA_NAME).writeText(
                metadataJson(collName, src.path, stats.files, stats.bytes, createdAt),
                Charsets.UTF_8
            )
            if (!moveDir(staging, dest)) {
                runCatching { staging.deleteRecursively() }
                return null
            }
            BackupInfo(dest.absolutePath, createdAt, stats.bytes, stats.files)
        } catch (e: Exception) {
            runCatching { staging.deleteRecursively() }
            null
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  列表
    // ══════════════════════════════════════════════════════════════════════

    override fun listBackups(dir: String): List<BackupInfo> {
        val raw = dir.trim()
        if (raw.isEmpty()) return emptyList()
        val d = File(raw)
        if (!d.isDirectory) return emptyList()
        val out = ArrayList<BackupInfo>()
        for (sub in d.listFiles() ?: return emptyList()) {
            if (!sub.isDirectory) continue
            if (sub.name.endsWith(".tmp", ignoreCase = true)) continue
            val meta = File(sub, METADATA_NAME)
            if (!meta.isFile) continue
            out += parseBackup(sub, meta)
        }
        return out.sortedWith(
            compareByDescending<BackupInfo> { it.createdAt }.thenByDescending { it.path }
        )
    }

    private fun parseBackup(dir: File, meta: File): BackupInfo {
        val text = runCatching { meta.readText(Charsets.UTF_8) }.getOrNull() ?: ""
        val createdAt = Regex("\"createdAt\"\\s*:\\s*(\\d+)")
            .find(text)?.groupValues?.get(1)?.toLongOrNull() ?: dir.lastModified()
        val count = Regex("\"fileCount\"\\s*:\\s*(\\d+)")
            .find(text)?.groupValues?.get(1)?.toIntOrNull() ?: -1
        val size = Regex("\"sizeBytes\"\\s*:\\s*(\\d+)")
            .find(text)?.groupValues?.get(1)?.toLongOrNull() ?: -1L
        val stats = if (count >= 0 && size >= 0) count to size else statsOf(dir)
        return BackupInfo(dir.absolutePath, createdAt, stats.second, stats.first)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  恢复
    // ══════════════════════════════════════════════════════════════════════

    override fun restore(backupDir: String): Boolean {
        val raw = backupDir.trim()
        if (raw.isEmpty()) return false
        val src = File(raw).absoluteFile
        if (!src.isDirectory || !infoFile(src).isFile) return false
        // 备份本身必须完整：半截 / 不自洽的备份不许覆盖任何东西。
        // 先做长度检查（快），再跑完整 verifyDirectory()（慢但能抓住注册表/队列问题）。
        if (validateSizes(src).isNotEmpty()) return false
        if (verifyDirectory(src).isNotEmpty()) return false
        if (!File(src, METADATA_NAME).isFile) return false

        val root = File(collectionRoot).absoluteFile
        val parent = root.parentFile ?: return false
        val collName = name
        val knoNames = setOf("${collName.lowercase()}.kno", "${src.name.lowercase()}.kno")

        if (!root.isDirectory && !root.mkdirs()) return false

        // 1. 先把当前状态快照到 <coll>_before-restore/
        val before = File(parent, "${collName}_before-restore")
        try {
            if (before.exists()) before.deleteRecursively()
            if (!before.mkdirs()) return false
            val beforeStats = copyTree(
                root, before,
                excludeVolatileTopDirs = true,
                excludeNames = setOf("${collName.lowercase()}.kno")
            )
            File(before, METADATA_NAME).writeText(
                metadataJson(collName, root.path, beforeStats.files, beforeStats.bytes,
                    System.currentTimeMillis()),
                Charsets.UTF_8
            )
        } catch (e: Exception) {
            return false
        }

        // 2. 备份内容先落到集合旁边的临时目录（这一步失败 = 当前集合一个字节没动）
        val stage = File(parent, "${collName}.restore-${System.currentTimeMillis()}")
        try {
            if (stage.exists()) stage.deleteRecursively()
            if (!stage.mkdirs()) return false
            copyTree(src, stage, excludeVolatileTopDirs = false, excludeNames = knoNames)
        } catch (e: Exception) {
            runCatching { stage.deleteRecursively() }
            return false
        }

        // 3. 换入（失败就用 before-restore 回滚）
        val swapped = try {
            clearDirectory(root)
            moveChildren(stage, root)
        } catch (e: Exception) {
            false
        } finally {
            runCatching { stage.deleteRecursively() }
        }
        if (!swapped) {
            restoreFrom(before, root, collName)
            return false
        }

        // 4. 校验换入后的集合；不合格就回滚
        if (validateSizes(root).isNotEmpty() || !infoFile(root).isFile) {
            restoreFrom(before, root, collName)
            return false
        }
        if (verifyDirectory(root).isNotEmpty()) {
            restoreFrom(before, root, collName)
            return false
        }

        // 5. 把 <name>.Kno 放回集合旁边
        val kno = listOf(File(src, "${collName}.Kno"), File(src, "${src.name}.Kno"))
            .firstOrNull { it.isFile }
        if (kno != null) {
            runCatching { kno.copyTo(File(parent, "${root.name}.Kno"), overwrite = true) }
        }
        return true
    }

    // ══════════════════════════════════════════════════════════════════════
    //  完整性检查
    // ══════════════════════════════════════════════════════════════════════

    override fun verify(): List<String> = verifyDirectory(File(collectionRoot))

    /**
     * 对任意集合目录（当前集合 / 备份目录 / before-restore 快照）做同一套检查。
     *
     * `restore()` 在覆盖任何东西之前先对备份调用它：备份本身不自洽就**拒绝恢复**，
     * 不会拿一个坏快照覆盖当前集合。
     */
    fun verifyDirectory(dir: java.io.File): List<String> {
        val root = dir.absoluteFile
        if (!root.isDirectory) return listOf("collection folder not found: ${root.path}")
        val problems = ArrayList<String>()

        // 1) 固定记录长度的文件
        val sized = listOf(
            "info/ElementInfo.dat" to 118,
            "info/contents.dat" to 37,
            "info/RepetitionHistory.dat" to 39,
            "info/repetitions.dat" to 4
        )
        for ((rel, unit) in sized) {
            val f = File(root, rel.replace('/', File.separatorChar))
            if (!f.isFile) {
                problems += "$rel: missing"
                continue
            }
            val n = f.length()
            if (n % unit != 0L) {
                problems += "$rel: $n bytes is not a multiple of $unit (remainder ${n % unit})"
            }
        }

        val infoBytes = read(root, "info/ElementInfo.dat")
        val contBytes = read(root, "info/contents.dat")
        val histBytes = read(root, "info/RepetitionHistory.dat")
        val queueBytes = read(root, "info/priority.sub")
        val componBytes = read(root, "info/compon.dat")

        if (infoBytes.isEmpty()) {
            problems += "info/ElementInfo.dat: empty"
            return problems
        }
        if (infoBytes.size % 118 != 0) return problems // 长度已报错，后续解析无意义

        val table = try {
            ElementTable(infoBytes)
        } catch (e: Exception) {
            problems += "info/ElementInfo.dat: ${e.message}"
            return problems
        }
        val live = table.liveSlots()
        val liveSet = live.toHashSet()

        // 2) 活元素 vs priority.sub
        val queue = Int32ArrayFile.parse(queueBytes)
        val queueSet = queue.toHashSet()
        if (queue.size != queueSet.size) {
            problems += "info/priority.sub: contains ${queue.size - queueSet.size} duplicate id(s)"
        }
        if (queueSet.size != liveSet.size) {
            problems += "info/priority.sub: ${queueSet.size} distinct id(s) but ${liveSet.size} live element(s)"
        }
        val missing = live.filter { it !in queueSet }
        if (missing.isNotEmpty()) {
            problems += "info/priority.sub: missing live slot(s) ${missing.take(8)}" +
                if (missing.size > 8) " (+${missing.size - 8} more)" else ""
        }
        val extra = queue.filter { it !in liveSet }
        if (extra.isNotEmpty()) {
            problems += "info/priority.sub: references non-live slot(s) ${extra.take(8)}" +
                if (extra.size > 8) " (+${extra.size - 8} more)" else ""
        }

        // 3) contents 树
        if (contBytes.isEmpty()) {
            problems += "info/contents.dat: empty"
        } else if (contBytes.size % 37 != 0) {
            // 长度错误已在上面的循环里报过，不再解析
        } else {
            val report = runCatching { ContentsBuffer(contBytes).verify(skipDeadRows = true) }.getOrNull()
            if (report == null) {
                problems += "info/contents.dat: cannot parse"
            } else {
                for (err in report.errors) problems += "contents: $err"
            }
        }

        // 4) Text 注册表引用链
        val text = RegistrySnapshot.load(root, "Text")
        val members = text.memory.size / Reg.MEM_REC
        for (err in text.verifyChains()) problems += "registry(Text): $err"

        // 5) 逐元素引用的合法性
        val histRows = histBytes.size / 39
        for (slot in live) {
            val e = table.info(slot) ?: continue
            if (e.titleId < 1 || e.titleId > members) {
                problems += "slot $slot: titleId=${e.titleId} outside 1..$members"
            }
            val row = e.lastHistoryRow
            if (row != 0) {
                if (row < 1 || row > histRows) {
                    problems += "slot $slot: lastHistoryRow=$row outside 1..$histRows"
                } else {
                    val owner = ByteIO.i32(histBytes, (row - 1) * 39)
                    if (owner != slot) {
                        problems += "slot $slot: history row $row belongs to slot $owner"
                    }
                }
            }
            if (e.componPos >= 0 && ComponCodec.parseGroup(componBytes, e.componPos) == null) {
                problems += "slot $slot: componPos=${e.componPos} is not a component group"
            }
        }
        return problems
    }

    // ══════════════════════════════════════════════════════════════════════
    //  文件层小工具
    // ══════════════════════════════════════════════════════════════════════

    private data class CopyStats(val files: Int, val bytes: Long)

    /**
     * 递归复制。返回「集合文件」的个数/字节数（不含 backup.json，也不含集合的 .Kno）。
     * `excludeVolatileTopDirs` 只作用在顶层：`temp/`、`recover/`。
     */
    private fun copyTree(
        src: File,
        dst: File,
        excludeVolatileTopDirs: Boolean,
        excludeNames: Set<String>
    ): CopyStats {
        var files = 0
        var bytes = 0L
        dst.mkdirs()

        fun walk(dir: File, rel: String) {
            val kids = dir.listFiles() ?: return
            for (k in kids) {
                val lower = k.name.lowercase()
                val childRel = if (rel.isEmpty()) k.name else "$rel/${k.name}"
                if (rel.isEmpty() && excludeVolatileTopDirs && lower in VOLATILE_DIRS) continue
                if (k.isDirectory) {
                    File(dst, childRel.replace('/', File.separatorChar)).mkdirs()
                    walk(k, childRel)
                } else {
                    if (lower == METADATA_NAME) continue
                    if (lower in excludeNames) continue
                    val target = File(dst, childRel.replace('/', File.separatorChar))
                    target.parentFile?.mkdirs()
                    k.copyTo(target, overwrite = true)
                    files++
                    bytes += k.length()
                }
            }
        }

        walk(src, "")
        return CopyStats(files, bytes)
    }

    private fun statsOf(dir: File): Pair<Int, Long> {
        var files = 0
        var bytes = 0L
        dir.walkTopDown().filter { it.isFile }.forEach { f ->
            val lower = f.name.lowercase()
            if (lower == METADATA_NAME || lower.endsWith(".kno")) return@forEach
            files++
            bytes += f.length()
        }
        return files to bytes
    }

    private fun clearDirectory(dir: File) {
        val kids = dir.listFiles() ?: return
        for (k in kids) k.deleteRecursively()
    }

    private fun moveChildren(from: File, to: File): Boolean {
        val kids = from.listFiles() ?: return false
        for (k in kids) {
            val dst = File(to, k.name)
            if (dst.exists() && !dst.deleteRecursively()) return false
            val ok = try {
                Files.move(k.toPath(), dst.toPath())
                true
            } catch (e: Exception) {
                try {
                    k.copyRecursively(dst, overwrite = true)
                    k.deleteRecursively()
                    true
                } catch (e2: Exception) {
                    false
                }
            }
            if (!ok) return false
        }
        return true
    }

    private fun moveDir(src: File, dest: File): Boolean {
        return try {
            Files.move(src.toPath(), dest.toPath(), StandardCopyOption.ATOMIC_MOVE)
            true
        } catch (e: Exception) {
            try {
                Files.move(src.toPath(), dest.toPath())
                true
            } catch (e2: Exception) {
                false
            }
        }
    }

    private fun restoreFrom(snapshot: File, root: File, collName: String) {
        runCatching {
            clearDirectory(root)
            copyTree(
                snapshot, root,
                excludeVolatileTopDirs = false,
                excludeNames = setOf("${collName.lowercase()}.kno")
            )
        }
    }

    /** 只查文件长度（备份源 = 刚复制完的备份；恢复源 = 换入后的集合）。 */
    private fun validateSizes(dir: File): List<String> {
        val problems = ArrayList<String>()
        fun check(rel: String, unit: Int, required: Boolean) {
            val f = File(dir, rel.replace('/', File.separatorChar))
            if (!f.isFile) {
                if (required) problems += "$rel: missing"
                return
            }
            val n = f.length()
            if (n % unit != 0L) {
                problems += "$rel: $n bytes is not a multiple of $unit (remainder ${n % unit})"
            }
        }
        check("info/ElementInfo.dat", 118, true)
        check("info/contents.dat", 37, true)
        check("info/RepetitionHistory.dat", 39, false)
        check("info/repetitions.dat", 4, false)
        return problems
    }

    private fun infoFile(root: File): File =
        File(root, "info${File.separatorChar}ElementInfo.dat")

    private fun read(root: File, rel: String): ByteArray {
        val f = File(root, rel.replace('/', File.separatorChar))
        return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
    }

    private fun metadataJson(
        collName: String,
        sourcePath: String,
        fileCount: Int,
        sizeBytes: Long,
        createdAt: Long
    ): String {
        val iso = Instant.ofEpochMilli(createdAt)
            .atZone(ZoneId.systemDefault())
            .format(DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss"))
        val sb = StringBuilder(256)
        sb.append("{\r\n")
        sb.append("  \"version\": 1,\r\n")
        sb.append("  \"collection\": \"").append(jsonEscape(collName)).append("\",\r\n")
        sb.append("  \"sourcePath\": \"").append(jsonEscape(sourcePath)).append("\",\r\n")
        sb.append("  \"createdAt\": ").append(createdAt).append(",\r\n")
        sb.append("  \"createdAtIso\": \"").append(iso).append("\",\r\n")
        sb.append("  \"fileCount\": ").append(fileCount).append(",\r\n")
        sb.append("  \"sizeBytes\": ").append(sizeBytes).append("\r\n")
        sb.append("}\r\n")
        return sb.toString()
    }

    private fun jsonEscape(s: String): String {
        val sb = StringBuilder(s.length + 4)
        for (ch in s) {
            when (ch) {
                '\\' -> sb.append("\\\\")
                '"' -> sb.append("\\\"")
                '\r' -> sb.append("\\r")
                '\n' -> sb.append("\\n")
                '\t' -> sb.append("\\t")
                else -> if (ch.code < 32) sb.append('?') else sb.append(ch)
            }
        }
        return sb.toString()
    }

    private fun timestamp(): String =
        LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss"))

    private fun isInside(candidate: File, root: File): Boolean {
        val c = candidate.toPath().toAbsolutePath().normalize()
        val r = root.toPath().toAbsolutePath().normalize()
        return c.startsWith(r)
    }

    companion object {
        const val METADATA_NAME = "backup.json"
        private val VOLATILE_DIRS = setOf("temp", "recover")

        /** 给 UI 用：从已打开的集合拿一个服务实例 */
        fun forReader(reader: CollectionReader): DefaultBackupService =
            DefaultBackupService(reader.root, File(reader.root).name)
    }
}

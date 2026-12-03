package com.supermemo.data

import java.io.File

/** 一次提交里「要写成什么样」的一个文件。 */
data class FileWrite(
    val path: File,
    val data: ByteArray
) {
    val name: String get() = path.name

    val isChanged: Boolean
        get() = try {
            if (!path.exists() || !path.isFile) true else !path.readBytes().contentEquals(data)
        } catch (e: Exception) {
            true
        }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is FileWrite) return false
        return path == other.path && data.contentEquals(other.data)
    }

    override fun hashCode(): Int = path.hashCode() * 31 + data.contentHashCode()
}

/** 提交结果。 */
data class CommitResult(
    val ok: Boolean,
    val error: String = "",
    /** 真正被替换的文件名（内容没变的文件不写，见 [TwoPhaseCommit.commit] 的 skipUnchanged） */
    val written: List<String> = emptyList(),
    /** 阶段 2 回滚过的文件名 */
    val rolledBack: List<String> = emptyList()
)

/**
 * 两阶段提交 —— 数据安全的核心。
 *
 * 逐行对照 `smextract.CommitFiles`（Pascal）：
 *
 *   阶段 1：把所有文件的新内容先写成 `<path>.tmp`；
 *           任何一步失败就删掉已写的 tmp，**原文件一个字节不动**。
 *   阶段 2：全部 tmp 就位后逐个 rename 覆盖，旧的先改名成 `<path>.bak`；
 *           任何一步失败就按 .bak 回滚已经替换过的文件，再把剩下的 tmp 删掉。
 *   收尾：删掉所有 .bak。
 *
 * 与 Pascal 的差异（都为了更好验证，不影响落盘语义）：
 *   · 内容没变的文件跳过（Pascal 的 smregistryops.RegWriteFamily 也这么做；
 *     这样「打开再关闭」不会改任何字节，便于与原版做 SHA-256 对比）。
 *   · 写 / rename 可以注入钩子（[commit] 的 writeHook / renameHook），
 *     供单测模拟「中途失败」，验证回滚。
 */
object TwoPhaseCommit {

    const val TMP_EXT = ".tmp"
    const val BAK_EXT = ".bak"

    /** 两阶段提交。默认不写内容没变的文件。 */
    fun commit(
        files: List<FileWrite>,
        skipUnchanged: Boolean = true,
        writeHook: ((File, ByteArray) -> Unit)? = null,
        renameHook: ((File, File) -> Boolean)? = null
    ): CommitResult {
        if (files.isEmpty()) return CommitResult(false, "nothing to write")

        val targets = if (skipUnchanged) files.filter { it.isChanged } else files
        if (targets.isEmpty()) return CommitResult(true, "", emptyList(), emptyList())

        val n = targets.size
        val tmps = arrayOfNulls<File>(n)
        val baks = BooleanArray(n)
        val written = ArrayList<String>(n)

        fun writeBytes(f: File, data: ByteArray) {
            if (writeHook != null) {
                writeHook(f, data)
            } else {
                f.parentFile?.mkdirs()
                f.writeBytes(data)
            }
        }

        fun rename(from: File, to: File): Boolean {
            if (renameHook != null) return renameHook(from, to)
            if (to.exists()) to.delete()
            return from.renameTo(to)
        }

        // ── 阶段 1：全部先写成 .tmp ──
        var staged = 0
        for (i in 0 until n) {
            val target = targets[i].path
            val tmp = File(target.path + TMP_EXT)
            try {
                writeBytes(tmp, targets[i].data)
            } catch (e: Exception) {
                for (k in 0 until staged) {
                    tmps[k]?.let { if (it.exists()) it.delete() }
                }
                return CommitResult(false, "stage 1 failed on ${target.name}: ${e.message}")
            }
            tmps[i] = tmp
            staged++
        }

        // ── 阶段 2：改名替换，失败就按备份还原 ──
        for (i in 0 until n) {
            val target = targets[i].path
            val tmp = tmps[i]!!
            val bak = File(target.path + BAK_EXT)

            if (bak.exists()) bak.delete()

            if (target.exists()) {
                if (!rename(target, bak)) {
                    val msg = "stage 2 could not move ${target.name} aside"
                    for (k in i until n) tmps[k]?.let { if (it.exists()) it.delete() }
                    val rolled = rollback(targets, baks, i - 1)
                    return CommitResult(false, msg, written, rolled)
                }
                baks[i] = true
            }

            if (!rename(tmp, target)) {
                if (baks[i]) rename(bak, target)
                baks[i] = false
                val msg = "stage 2 could not move ${tmp.name} into place"
                // 连同当前这个还没就位的 tmp 一起清掉（Pascal 只清 i+1..n-1，
                // 会留一个孤儿 .tmp；清掉它只会更干净，不影响数据安全）
                if (tmp.exists()) tmp.delete()
                for (k in i + 1 until n) tmps[k]?.let { if (it.exists()) it.delete() }
                val rolled = rollback(targets, baks, i - 1)
                return CommitResult(false, msg, written, rolled)
            }
            written.add(target.name)
        }

        // ── 收尾：删掉所有 .bak ──
        for (i in 0 until n) {
            if (baks[i]) {
                val bak = File(targets[i].path.path + BAK_EXT)
                if (bak.exists()) bak.delete()
            }
        }
        return CommitResult(true, "", written, emptyList())
    }

    /** 把 0..upto 范围内已经替换掉的文件按 .bak 还原。 */
    private fun rollback(targets: List<FileWrite>, baks: BooleanArray, upto: Int): List<String> {
        val rolled = ArrayList<String>()
        var j = upto
        while (j >= 0) {
            val target = targets[j].path
            val bak = File(target.path + BAK_EXT)
            if (target.exists()) target.delete()
            if (baks[j] && bak.exists()) {
                if (bak.renameTo(target)) rolled.add(target.name)
            }
            j--
        }
        return rolled
    }
}

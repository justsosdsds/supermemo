package com.supermemo.engine

import com.supermemo.data.CommitResult
import com.supermemo.data.FileWrite
import com.supermemo.data.RegistryBuffers
import com.supermemo.data.TwoPhaseCommit
import java.io.File

/**
 * 事务文件层 —— 一个事务里的「读-改-写」都先落在内存，最后一次性两阶段提交。
 *
 * 对应 Pascal 的 `smregistryops.RegReadFamily / RegWriteFamily`（只写内容真的变了的
 * 文件）+ `smextract.CommitFiles`（.tmp → rename，失败按 .bak 回滚）。
 *
 * 相对路径一律用 `/` 分隔（Windows 上由 [fileOf] 换成 File.separator）。
 */
class TxFiles(val rootDir: File) {

    private val cache = LinkedHashMap<String, ByteArray>()
    private val dirty = LinkedHashSet<String>()

    private fun key(rel: String): String = rel.replace('\\', '/')

    fun fileOf(rel: String): File = File(rootDir, key(rel).replace('/', File.separatorChar))

    fun exists(rel: String): Boolean {
        val k = key(rel)
        if (cache.containsKey(k)) return true
        return fileOf(k).isFile
    }

    /** 读文件（返回副本；不存在返回空数组）。 */
    fun read(rel: String): ByteArray {
        val k = key(rel)
        cache[k]?.let { return it.copyOf() }
        val f = fileOf(k)
        val data = if (f.isFile) {
            try {
                f.readBytes()
            } catch (e: Exception) {
                ByteArray(0)
            }
        } else {
            ByteArray(0)
        }
        cache[k] = data
        return data.copyOf()
    }

    /** 写文件（进内存 + 标脏）。 */
    fun write(rel: String, data: ByteArray) {
        val k = key(rel)
        cache[k] = data.copyOf()
        dirty.add(k)
    }

    fun isDirty(rel: String): Boolean = dirty.contains(key(rel))

    fun dirtyPaths(): List<String> = dirty.toList()

    fun changedBytes(rel: String): ByteArray? = cache[key(rel)]?.copyOf()

    /** 事务内所有改动 → 待提交列表。 */
    fun writes(): List<FileWrite> = dirty.map { FileWrite(fileOf(it), cache[it]!!.copyOf()) }

    /** 两阶段提交。一个事务什么都没改时视为成功（不写任何文件）。 */
    fun commit(): CommitResult {
        val writes = writes()
        if (writes.isEmpty()) return CommitResult(true)
        return TwoPhaseCommit.commit(writes)
    }

    /** 丢掉内存改动（块抛异常时调用）。 */
    fun discard() {
        dirty.clear()
        cache.clear()
    }
}

/**
 * 一族注册表（registry/<family>.{mem,rtx,lst,ptr}）在事务里的读写口。
 *
 * 读侧从 [TxFiles] 懒加载四个缓冲区；写侧每次改完立刻回写 [TxFiles]，
 * 于是同一个事务里后续的读能看到前面写的结果。
 */
class TxRegistry(private val files: TxFiles, val family: String) {

    private var buf: RegistryBuffers? = null

    private fun memPath() = "registry/$family.mem"
    private fun rtxPath() = "registry/$family.rtx"
    private fun lstPath() = "registry/$family.lst"
    private fun ptrPath() = "registry/$family.ptr"

    fun buffers(): RegistryBuffers {
        buf?.let { return it }
        val b = RegistryBuffers(
            mem = files.read(memPath()),
            rtx = files.read(rtxPath()),
            lst = files.read(lstPath()),
            ptr = files.read(ptrPath())
        )
        buf = b
        return b
    }

    /** 成员文本（显示形态，已去 0x02）。 */
    fun text(member: Int): String = buffers().memberText(member)

    /** 标题形态（去开头控制字符 + Trim）。 */
    fun title(member: Int): String = buffers().memberTitle(member)

    fun textBytes(member: Int): ByteArray = buffers().memberTextBytes(member)

    /** 追加一条文本（useCount=1、引用链挂 refSlot），返回新成员号。 */
    fun addText(text: String, refSlot: Int, linkType: Int = com.supermemo.data.Reg.LINK_INLINE): Int {
        val b = buffers()
        val id = b.addTextLinked(text.toByteArray(Charsets.UTF_8), refSlot, linkType)
        flush()
        return id
    }

    /** 把四个缓冲区写回 [TxFiles]。 */
    fun flush() {
        val b = buf ?: return
        files.write(memPath(), b.mem)
        files.write(rtxPath(), b.rtx)
        files.write(lstPath(), b.lst)
        files.write(ptrPath(), b.ptr)
    }
}

/**
 * 只读的注册表快照（给 [CollectionStore] 用）。
 */
class RegistrySnapshot(
    val memory: ByteArray,
    val rtx: ByteArray,
    val lst: ByteArray,
    val ptr: ByteArray
) {
    private val buffers = RegistryBuffers(memory, rtx, lst, ptr)

    fun memberText(member: Int): String = buffers.memberText(member)

    fun memberTitle(member: Int): String = buffers.memberTitle(member)

    fun memberTextBytes(member: Int): ByteArray = buffers.memberTextBytes(member)

    fun isLive(member: Int, useRtxOffset: Boolean = false): Boolean =
        buffers.isLive(member, useRtxOffset)

    fun chainSlots(startNode: Int): List<Int> = buffers.chainSlots(startNode)

    fun ptrIds(): List<Int> = buffers.ptrIds()

    fun verifyChains(): List<String> = buffers.verifyChains()

    companion object {
        fun load(rootDir: File, family: String): RegistrySnapshot {
            fun read(name: String): ByteArray {
                val f = File(rootDir, "registry${File.separator}$name")
                return if (f.isFile) runCatching { f.readBytes() }.getOrDefault(ByteArray(0)) else ByteArray(0)
            }
            return RegistrySnapshot(
                read("$family.mem"),
                read("$family.rtx"),
                read("$family.lst"),
                read("$family.ptr")
            )
        }
    }
}

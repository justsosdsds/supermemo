package com.supermemo.safety

import com.supermemo.engine.CollectionStore
import com.supermemo.engine.DefaultBackupService
import com.supermemo.engine.putOutstanding
import com.supermemo.engine.putQueueOrder
import com.supermemo.engine.putReadPoint
import com.supermemo.reader.ReadPointCodec
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  6. 异常中断恢复（两阶段提交回滚）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 事务块里抛异常 → `TxScopeImpl.discard()`，一个字节都不落盘；
 * 另外模拟「上次进程在提交中途被杀」留下的孤儿 `.tmp` / `.bak`，
 * 证明集合仍从正式文件加载、不会被半成品污染。
 */
class CrashRecoveryTest {

    @AfterTest
    fun tearDown() {
        SafetyTestSupport.cleanupAll()
    }

    @Test
    fun exceptionInsideTransactionLeavesEveryFileByteIdentical() {
        val root = SafetyTestSupport.freshCopy()
        val store = assertNotNull(CollectionStore.open(root.path))
        val before = SafetyTestSupport.hashes(root)
        val leftoversBefore = SafetyTestSupport.leftovers(root).toSet()

        val boom = assertFailsWith<IllegalStateException> {
            store.transaction {
                putBody(2, "这段正文绝不能被提交</P>")
                putReadPoint(2, 999, 3, 1, 42)
                putQueueOrder(listOf(2, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11))
                putOutstanding(topics = listOf(2, 3), items = listOf(4, 5))
                createElement(parentSlot = 7, type = 0, title = "回滚元素", body = "不该存在")
                error("simulated crash inside a transaction")
            }
        }
        assertTrue(boom.message!!.contains("simulated crash"))

        assertEquals(before, SafetyTestSupport.hashes(root), "事务回滚后集合必须一个字节都不变")
        assertEquals(leftoversBefore, SafetyTestSupport.leftovers(root).toSet(),
            "回滚不许留下新的 .tmp/.bak")

        // 重开：仍是 11 个活元素，阅读点仍是原值
        val reopened = assertNotNull(CollectionStore.open(root.path))
        assertEquals(11, reopened.elementTable().liveCount(), "回滚的新元素不能落盘")
        assertEquals(11, reopened.queue().size)
        val rp = assertNotNull(ReadPointCodec.readFromDisk(root, 2))
        assertEquals(40, rp.start, "slot 2 的旧阅读点必须原样保留")
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "回滚后的集合必须通过完整性检查")
    }

    @Test
    fun orphanTempAndBakFilesDoNotCorruptCollection() {
        val root = SafetyTestSupport.freshCopy()
        val info = File(root, "info${File.separator}ElementInfo.dat")
        val compon = File(root, "info${File.separator}compon.dat")
        val infoHash = SafetyTestSupport.sha256(info)
        val componHash = SafetyTestSupport.sha256(compon)
        val oldReadPoint = assertNotNull(ReadPointCodec.readFromDisk(root, 2)).start

        // 模拟上次进程在阶段 1/2 被杀：留下假的 .tmp 与 .bak（内容是垃圾）
        File(info.path + ".tmp").writeBytes(byteArrayOf(0x13, 0x37, 0x00, 0x01))
        File(compon.path + ".bak").writeBytes(byteArrayOf(0x7F, 0x7F, 0x7F))

        val store = assertNotNull(CollectionStore.open(root.path), "孤儿 .tmp/.bak 不应阻止集合加载")
        assertEquals(11, store.elementTable().liveCount())
        assertEquals(11, store.queue().size)
        assertEquals(infoHash, SafetyTestSupport.sha256(info), "加载只能读正式文件，绝不能读 .tmp")
        assertEquals(componHash, SafetyTestSupport.sha256(compon), "加载只能读正式文件，绝不能读 .bak")
        assertEquals(oldReadPoint, assertNotNull(ReadPointCodec.readFromDisk(root, 2)).start)

        // 正式文件仍然合法：组件组能解析，完整性检查通过
        val e = assertNotNull(store.info(2))
        assertNotNull(
            com.supermemo.data.ComponCodec.parseGroup(store.componData(), e.componPos),
            "compon.dat 仍必须能解析出组件组"
        )
        assertTrue(DefaultBackupService(root.path).verify().isEmpty(),
            "孤儿文件不应让完整性检查误报：${DefaultBackupService(root.path).verify()}")

        // 再写一次事务：旧 .tmp 被覆盖/清理，不应影响正式数据
        store.transaction { putReadPoint(2, oldReadPoint + 1, 1, 1, 0) }
        assertEquals(oldReadPoint + 1, assertNotNull(ReadPointCodec.readFromDisk(root, 2)).start)
        assertEquals(11, CollectionStore.open(root.path)!!.elementTable().liveCount())
    }
}

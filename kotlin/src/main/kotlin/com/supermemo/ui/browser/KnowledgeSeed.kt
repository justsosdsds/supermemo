package com.supermemo.ui.browser

import com.supermemo.core.ReferenceItem
import com.supermemo.engine.KnowledgeStore
import java.io.File

/**
 * 截图/手工验收用的种子程序：复制一份 EXTEST，再真的写入
 * Reference、Link、Concept 三类数据（全部走 [KnowledgeStore] 的两阶段提交）。
 *
 * 只依赖 core/data/engine，不依赖 Compose，所以可以脱离 UI 单独跑。
 */
object KnowledgeSeed {
    @JvmStatic
    fun main(args: Array<String>) {
        val dest = File(args.getOrNull(0) ?: "C:\\sm19probe\\KT_KNOWLEDGE_DEMO")
        val src = File(System.getenv("SM19_EXTEST") ?: "C:\\supermemo\\systems\\EXTEST")
        require(src.isDirectory) { "source collection not found: $src" }
        if (dest.exists()) dest.deleteRecursively()
        src.copyRecursively(dest, overwrite = true)
        val kno = File(src.parentFile, src.name + ".Kno")
        if (kno.isFile) kno.copyTo(File(dest.parentFile, dest.name + ".Kno"), overwrite = true)

        val store = KnowledgeStore.open(dest.path) ?: error("cannot open ${dest.path}")

        val ref = ReferenceItem(
            index = 0,
            title = "SuperMemo 19 逆向：F 模块知识组织",
            author = "knowledge-org agent",
            date = "2026-12-03",
            source = "本地逆向资料",
            email = "f@example.com",
            link = "https://example.com/knowledge-org",
            comment = "Reference / Link / Concept 三类写入的原版格式验收数据"
        )
        println("REFERENCE=" + store.addReference(1, ref))
        println("LINK=" + store.addLink(1, 2, "同主题链接"))
        println("CONCEPT=" + store.setConcept(4, 1))
        println("DEFAULT=" + store.setDefaultConcept(1))
        println("REFS=" + store.references(1).size)
        println("LINKS=" + store.linksOf(1).size)
        println("CONCEPTS=" + store.allConcepts().size)
        println("DEST=" + dest.path)
    }
}

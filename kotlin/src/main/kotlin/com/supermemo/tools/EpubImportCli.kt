package com.supermemo.tools

import com.supermemo.engine.CollectionStore
import com.supermemo.source.EpubImporterImpl
import com.supermemo.source.SourceLibraryImpl
import java.io.File

/**
 * EPUB 导入命令行：把一个 EPUB 解包到集合的 sources/ 下，打印章节页的真实路径。
 *
 * 用途：给混合宿主探针提供「真实 EPUB 章节」来做渲染/选区验证，
 * 而不是只测手写的 HTML。
 *
 * 用法：
 *   java -cp <cp> com.supermemo.tools.EpubImportCliKt <集合目录> <epub 文件>
 */
object EpubImportCli {
    @JvmStatic
    fun main(args: Array<String>) {
        if (args.size < 2) {
            println("usage: EpubImportCli <collectionRoot> <epubFile>")
            return
        }
        val root = File(args[0])
        val epub = File(args[1])
        if (!epub.exists()) { println("EPUB 不存在: ${epub.absolutePath}"); return }
        if (!root.exists()) { println("集合目录不存在: ${root.absolutePath}"); return }

        val store = CollectionStore(root.absolutePath)
        if (!store.load()) { println("集合加载失败"); return }
        println("集合已加载: ${root.absolutePath}  活元素=${store.allSlots().size}")

        val lib = SourceLibraryImpl(root, store)
        val imp = EpubImporterImpl(lib)

        println("--- validate ---")
        val problems = imp.validate(epub)
        if (problems.isEmpty()) println("  ✅ 结构校验通过") else problems.forEach { println("  ⚠ $it") }

        println("--- inspect ---")
        val inspected = imp.inspect(epub)
        if (inspected == null) {
            println("  ❌ inspect 失败")
            return
        }
        println("  sourceId  = ${inspected.sourceId}")
        println("  title     = ${inspected.title}")
        println("  chapters  = ${inspected.chapters.size}")
        inspected.chapters.forEach { c ->
            println("    [${c.depth}] ${c.id}  ${c.title}  -> ${c.renderPath}")
        }
        println("  assets    = ${inspected.assetCount} 个 / ${inspected.assetBytes} 字节")
        if (inspected.warnings.isNotEmpty()) {
            println("  warnings:")
            inspected.warnings.forEach { println("    - $it") }
        }

        println("--- importEpub ---")
        val doc = imp.importEpub(epub, 1, -1)  // -1 = 整本一个元素
        if (doc == null) {
            println("  ❌ 导入失败: ${imp.lastError}")
            return
        }
        println("  ✅ 导入成功 sourceId=${doc.sourceId}")

        // 打印第一张章节页的绝对路径，供探针加载
        val first = doc.chapters.firstOrNull()
        if (first != null) {
            val dir = lib.sourceDir(doc.sourceId)
            val page = File(dir, first.renderPath)
            println()
            println("FIRST_CHAPTER_PAGE=${page.absolutePath}")
            println("FIRST_CHAPTER_EXISTS=${page.exists()}")
            if (page.exists()) {
                val text = page.readText(Charsets.UTF_8)
                println("PAGE_BYTES=${text.toByteArray(Charsets.UTF_8).size}")
                // 检查资源引用是否已被重写为 assets/
                val hasAssets = text.contains("../assets/") || text.contains("assets/")
                val hasExternal = Regex("""(?:href|src)=["']https?://""").containsMatchIn(text)
                println("REF_REWRITTEN_TO_ASSETS=$hasAssets")
                println("HAS_EXTERNAL_URL=$hasExternal")
            }
        }
    }
}

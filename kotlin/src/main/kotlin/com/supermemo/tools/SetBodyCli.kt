package com.supermemo.tools

import com.supermemo.engine.CollectionStore
import com.supermemo.engine.TxScopeImpl
import java.io.File

/**
 * 诊断工具：把某个 HTML 文件的正文写进指定槽位。
 *
 * **只用于验证**（例如把解包出的 EPUB 章节灌进元素，检查宿主里的 JCEF 渲染是否正常），
 * 不属于产品功能，不接 UI，不进菜单。
 *
 * 用法：SetBodyCli <集合目录> <槽位> <html 文件>
 */
object SetBodyCli {
    @JvmStatic
    fun main(args: Array<String>) {
        if (args.size < 3) {
            println("usage: SetBodyCli <collectionRoot> <slot> <htmlFile>")
            return
        }
        val root = File(args[0])
        val slot = args[1].toIntOrNull() ?: run { println("槽位非法"); return }
        val src = File(args[2])
        if (!src.exists()) {
            println("文件不存在: ${src.absolutePath}")
            return
        }

        val store = CollectionStore(root.absolutePath)
        if (!store.load()) {
            println("集合加载失败")
            return
        }
        val info = store.info(slot)
        if (info == null) {
            println("槽位 $slot 不存在")
            return
        }
        println("槽位 $slot 存在")

        // 章节页里的相对资源必须能被浏览器解析：补一个 <base>
        val base = src.parentFile?.toURI()?.toString() ?: ""
        val raw = src.readText(Charsets.UTF_8)
        val html = if (raw.contains("<head", ignoreCase = true)) {
            raw.replaceFirst(
                Regex("<head[^>]*>", RegexOption.IGNORE_CASE),
                "<head><base href=\"$base\">"
            )
        } else {
            "<html><head><base href=\"$base\"><meta charset=\"utf-8\"></head><body>$raw</body></html>"
        }

        val tx = TxScopeImpl(root)
        val ok = runCatching {
            tx.putBody(slot, html)
            tx.commit()
            true
        }.getOrElse { e ->
            println("写入失败: ${e::class.java.simpleName}: ${e.message}")
            false
        }

        if (ok) {
            println("已提交。正文长度=${html.length}  base=$base")
        }
    }
}

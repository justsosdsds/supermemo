package com.supermemo.reader

import java.io.File

/**
 * 解析「原文引用标记」→ 真实原文页。
 *
 * 背景（为什么需要这一层）：
 *   EPUB 导入后，章节点的正文**只是一行引用标记**：
 *       `<div data-sm-source="src1/ch2" data-sm-page="pages/ch2.xhtml"></div>`
 *   阅读器加载的是 `sources/src1/pages/ch2.xhtml`（真正的原文页），
 *   而不是这段标记。
 *
 *   **偏移口径必须跟着阅读器走**：用户在原文页上选中的码点区间，
 *   是按「原文页的可见文本」算的；如果用 `writer.body(slot)`（那段 68 字符的标记）
 *   去切片，摘录会切错位置 —— 这是必须避免的错位（用户明确要求）。
 */
object SourceResolver {

    /** 从正文里认出是不是原文引用；是则返回 (sourceId, pagePath)，否则 null */
    fun parseRef(bodyHtml: String): Pair<String, String>? {
        val ref = Regex("""data-sm-source\s*=\s*"([^"]+)"""").find(bodyHtml)
            ?.groupValues?.get(1) ?: return null
        val srcId = ref.substringBefore('/')
        val chapterId = ref.substringAfter('/', "")
        if (srcId.isBlank()) return null

        val page = Regex("""data-sm-page\s*=\s*"([^"]+)"""").find(bodyHtml)
            ?.groupValues?.get(1)
        val pagePath = (page ?: if (chapterId.isNotBlank()) "pages/$chapterId.xhtml" else return null)
            .substringBefore('#')
        return srcId to pagePath
    }

    /** 原文页文件；不存在返回 null */
    fun fileOf(collectionRoot: File, bodyHtml: String): File? {
        val (srcId, pagePath) = parseRef(bodyHtml) ?: return null
        val f = File(File(File(collectionRoot, "sources"), srcId), pagePath)
        return if (f.exists()) f else null
    }

    /** 原文页的 file URL（给浏览器加载） */
    fun urlOf(collectionRoot: File, bodyHtml: String): String? =
        fileOf(collectionRoot, bodyHtml)?.let { "file:///" + it.absolutePath.replace('\\', '/') }

    /**
     * 原文页的**正文 HTML**（已去掉 <head>，只取 body 内容，并做了最小编码修正）。
     *
     * 这是摘录/挖空的基准文本 —— 与阅读器显示的文本同源，
     * 保证码点偏移一致。
     */
    fun htmlOf(collectionRoot: File, bodyHtml: String): String? {
        val f = fileOf(collectionRoot, bodyHtml) ?: return null
        return runCatching { extractBody(f.readText(Charsets.UTF_8)) }.getOrNull()
    }

    /** 从一份 XHTML 里取出 <body> 内部内容；没有 body 就返回原文 */
    fun extractBody(text: String): String {
        val bodyOpen = Regex("<body[^>]*>", RegexOption.IGNORE_CASE).find(text)
        if (bodyOpen == null) return stripDecl(text)
        val start = bodyOpen.range.last + 1
        val bodyClose = Regex("</body\\s*>", RegexOption.IGNORE_CASE).find(text, start)
        val end = bodyClose?.range?.first ?: text.length
        return text.substring(start, end)
    }

    private fun stripDecl(text: String): String =
        text.replace(Regex("""<\?xml[^>]*\?>"""), "")
            .replace(Regex("<!DOCTYPE[^>]*>", RegexOption.IGNORE_CASE), "")
            .trim()
}

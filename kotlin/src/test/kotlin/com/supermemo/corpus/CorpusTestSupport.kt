package com.supermemo.corpus

import com.supermemo.core.SourceDocument
import com.supermemo.source.SourceLibraryImpl
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.charset.Charset
import java.security.MessageDigest
import java.util.UUID
import java.util.zip.ZipFile
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * ═══════════════════════════════════════════════════════════════════
 *  HTML/EPUB 还原度测试集 —— 公共支撑
 * ═══════════════════════════════════════════════════════════════════
 *
 * 测试文档由 `tools/corpus/gen_corpus.py` 生成到仓库根 `testdata/corpus/`。
 * 这里只做定位、导入 fixture、SHA-256、引用扫描/离线解析等工具，不放断言逻辑。
 *
 * 定位顺序：
 *   1. 系统属性 `-Dcorpus.dir=<dir>`（隔离构建沙箱 / CI 用）
 *   2. 从 `user.dir`（`kotlin/`）向上最多 6 层找 `testdata/corpus/corpus_manifest.json`
 */

internal object Corpus {

    val root: File by lazy { locate() }

    fun file(name: String): File = File(root, name)

    private fun locate(): File {
        System.getProperty("corpus.dir")?.let { dir ->
            val f = File(dir)
            if (File(f, "corpus_manifest.json").isFile) return f.canonicalFile
        }
        var dir = File(System.getProperty("user.dir")).canonicalFile
        repeat(6) {
            val candidate = File(dir, "testdata/corpus")
            if (File(candidate, "corpus_manifest.json").isFile) return candidate.canonicalFile
            dir = dir.parentFile ?: return@repeat
        }
        error(
            "找不到测试文档集 testdata/corpus/corpus_manifest.json。" +
                "请先运行 `python tools/corpus/gen_corpus.py`，" +
                "或用 -Dcorpus.dir=<dir> 指定（当前 user.dir=${System.getProperty("user.dir")}）"
        )
    }
}

/** 每个测试一套独立临时集合根，互不污染，结束即删。 */
internal class CorpusFixture {
    val tmp: File =
        File(System.getProperty("java.io.tmpdir"), "sm-corpus-${UUID.randomUUID()}").apply { mkdirs() }
    val collectionRoot: File = File(tmp, "collection").apply { mkdirs() }

    fun library(): SourceLibraryImpl = SourceLibraryImpl(collectionRoot)

    fun cleanup() {
        runCatching { tmp.deleteRecursively() }
    }
}

internal fun sha256(file: File): String = sha256(file.readBytes())

internal fun sha256(bytes: ByteArray): String {
    val md = MessageDigest.getInstance("SHA-256")
    return md.digest(bytes).joinToString("") { String.format("%02x", it.toInt() and 0xFF) }
}

/** 原文库目录：`<collection>/sources/<sourceId>`。 */
internal fun sourceDir(lib: SourceLibraryImpl, doc: SourceDocument): File =
    File(lib.sourcesDir, doc.sourceId)

internal fun manifestText(lib: SourceLibraryImpl, doc: SourceDocument): String =
    File(sourceDir(lib, doc), "manifest.json").readText(Charsets.UTF_8)

/** 直接读 EPUB 里的原始条目（字节级对比资源是否原样落地）。 */
internal fun zipBytes(epub: File, entry: String): ByteArray = ZipFile(epub).use { z ->
    val e = z.getEntry(entry) ?: error("EPUB 里没有条目 $entry：${epub.name}")
    z.getInputStream(e).use { it.readBytes() }
}

/** 页面/资源文件按自身编码解码（UTF-8 / UTF-8 BOM / UTF-16LE BOM / XML 声明 GB18030…）。 */
internal fun decodePage(file: File): String {
    val b = file.readBytes()
    if (b.size >= 2) {
        if (b[0] == 0xFF.toByte() && b[1] == 0xFE.toByte()) {
            return String(b, 2, b.size - 2, Charsets.UTF_16LE)
        }
        if (b[0] == 0xFE.toByte() && b[1] == 0xFF.toByte()) {
            return String(b, 2, b.size - 2, Charsets.UTF_16BE)
        }
    }
    var offset = 0
    if (b.size >= 3 && b[0] == 0xEF.toByte() && b[1] == 0xBB.toByte() && b[2] == 0xBF.toByte()) {
        offset = 3
    }
    val head = String(b, 0, minOf(b.size, 512), Charsets.ISO_8859_1)
    val declared = Regex("""encoding\s*=\s*["']([^"']+)["']""", RegexOption.IGNORE_CASE)
        .find(head)?.groupValues?.get(1)
    val charset = declared?.let { runCatching { Charset.forName(it) }.getOrNull() } ?: Charsets.UTF_8
    return String(b, offset, b.size - offset, charset)
}

// ══════════════════════════════════════════════════════════════════
//  引用扫描（只收浏览器会自动加载的资源，不含 <a href> 之外的语义链接）
// ══════════════════════════════════════════════════════════════════

private val REF_ATTR = Regex(
    """(?i)\b(src|href|poster|data-src|data-original|xlink:href)\s*=\s*(?:"([^"]*)"|'([^']*)')"""
)
private val CSS_URL = Regex("""(?i)url\(\s*(?:"([^"]*)"|'([^']*)'|([^)'"]+?))\s*\)""")
private val SKIP = listOf("#", "data:", "mailto:", "javascript:", "tel:", "about:", "blob:")

internal fun resourceRefs(text: String): List<String> {
    val out = LinkedHashSet<String>()
    for (m in REF_ATTR.findAll(text)) {
        val v = m.groupValues[2].ifEmpty { m.groupValues[3] }.trim()
        if (v.isNotEmpty()) out += v
    }
    for (m in CSS_URL.findAll(text)) {
        val v = m.groupValues[1].ifEmpty { m.groupValues[2].ifEmpty { m.groupValues[3] } }.trim()
        if (v.isNotEmpty()) out += v
    }
    return out.toList()
}

private fun isExternal(ref: String): Boolean =
    ref.startsWith("http://", ignoreCase = true) ||
        ref.startsWith("https://", ignoreCase = true) ||
        ref.startsWith("//")

private fun isSkippable(ref: String): Boolean {
    val lower = ref.trim().lowercase()
    return SKIP.any { lower.startsWith(it) } || lower.startsWith("file:")
}

/** 页面与 assets/ 下 CSS：不得残留任何外部 http(s):// 资源引用（离线可读的硬要求）。 */
internal fun assertNoExternalResourceRefs(dir: File) {
    val files = filesUnder(File(dir, "pages")) +
        filesUnder(File(dir, "assets")).filter { it.extension.equals("css", true) }
    assertTrue(files.isNotEmpty(), "没有找到页面/资源：${dir.absolutePath}")
    for (f in files) {
        // URL 是 ASCII；按 ISO-8859-1 看字节，避免因页面编码（GB18030/UTF-16）漏检
        val text = String(f.readBytes(), Charsets.ISO_8859_1)
        val bad = resourceRefs(text).filter(::isExternal)
        assertTrue(bad.isEmpty(), "${f.name} 仍残留外部资源引用：$bad")
    }
}

/**
 * 页面里的本地引用必须都能落到磁盘（离线可读）；CSS 里的 url() 相对 CSS 文件解析。
 *
 * @param allowMissing 故意损坏的引用（文档 15 用它验证“缺失不静默丢失”）
 */
internal fun assertAllRefsResolve(dir: File, allowMissing: Set<String> = emptySet()) {
    for (page in filesUnder(File(dir, "pages"))) {
        assertRefsResolve(page, page, allowMissing)
    }
    for (css in filesUnder(File(dir, "assets")).filter { it.extension.equals("css", true) }) {
        assertRefsResolve(css, css, allowMissing)
    }
}

private fun assertRefsResolve(display: File, baseFile: File, allowMissing: Set<String>) {
    val text = String(display.readBytes(), Charsets.ISO_8859_1)
    for (raw in resourceRefs(text)) {
        val ref = raw.trim()
        if (ref.isEmpty() || isSkippable(ref)) continue
        if (isExternal(ref)) {
            fail("${display.name}: 外部引用未本地化：$ref")
        }
        val pathOnly = ref.substringBefore('#').substringBefore('?')
        if (pathOnly.isEmpty()) continue
        if (pathOnly in allowMissing || ref in allowMissing) continue
        val rel = uriDecode(pathOnly).replace('/', File.separatorChar)
        val target = File(baseFile.parentFile ?: dirOf(baseFile), rel)
        assertTrue(
            target.isFile,
            "${display.name}: 引用 \"$ref\" 解析不到文件（${target.absolutePath}）"
        )
    }
}

private fun dirOf(f: File): File = f.parentFile ?: File(".")

private fun filesUnder(dir: File): List<File> =
    if (!dir.isDirectory) emptyList() else dir.walkTopDown().filter { it.isFile }.sortedBy { it.path }.toList()

/** 与 RefRewriter.uriDecode 等价的百分号解码（只处理 UTF-8 路径）。 */
internal fun uriDecode(s: String): String {
    if (!s.contains('%')) return s
    val out = ByteArrayOutputStream()
    var i = 0
    while (i < s.length) {
        val c = s[i]
        if (c == '%' && i + 2 < s.length) {
            val hi = Character.digit(s[i + 1], 16)
            val lo = Character.digit(s[i + 2], 16)
            if (hi >= 0 && lo >= 0) {
                out.write((hi shl 4) or lo)
                i += 3
                continue
            }
        }
        val bytes = c.toString().toByteArray(Charsets.UTF_8)
        out.write(bytes, 0, bytes.size)
        i++
    }
    return out.toString(Charsets.UTF_8.name())
}

/** 读某个已导入页面的绝对路径（章节 renderPath 相对原文目录）。 */
internal fun pageFile(lib: SourceLibraryImpl, doc: SourceDocument, idx: Int): File {
    val ch = doc.chapters[idx]
    val f = File(sourceDir(lib, doc), ch.renderPath)
    assertTrue(f.isFile, "章节页面缺失：${ch.renderPath}")
    return f
}

/** 测试文档集的 15 个文档名（清单自检用）。 */
internal val CORPUS_NAMES: List<String> = listOf(
    "01_epub3_flow.epub",
    "02_epub2_flow.epub",
    "03_fixed_layout.epub",
    "04_vertical_cn.epub",
    "05_ruby.epub",
    "06_embedded_font.epub",
    "07_complex_table.epub",
    "08_mathml.epub",
    "09_mathjax_latex.html",
    "10_svg.epub",
    "11_footnotes_links.epub",
    "12_html_bundle",
    "13_long_chapter.epub",
    "14_large_book.epub",
    "15_hostile.epub",
)

internal fun assertEqualsBytes(expected: ByteArray, actual: ByteArray, message: String) {
    assertEquals(expected.size, actual.size, "$message（字节数不同）")
    for (i in expected.indices) {
        if (expected[i] != actual[i]) {
            assertEquals(expected[i], actual[i], "$message（第 $i 字节不同）")
        }
    }
}

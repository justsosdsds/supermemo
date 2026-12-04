import com.supermemo.source.EpubImporterImpl
import com.supermemo.source.SourceLibraryImpl
import java.io.File
import java.nio.charset.Charset
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * 一次性探针：验证导入器在语料之外的真实缺口（不属于构建/测试，报告见
 * `KOTLIN_FIDELITY_CORPUS.md` §6）。
 *
 * 复现（先让主源码编译出 build/classes/kotlin/main）：
 *   kotlinc -cp kotlin/build/classes/kotlin/main -d build/probe tools/corpus/importer_gap_probe.kt
 *   java -Dfile.encoding=UTF-8 -cp "build/probe;kotlin/build/classes/kotlin/main;<kotlin-stdlib.jar>" \
 *        Importer_gap_probeKt
 *
 * 关注四个输出：[A] 页面/CSS 远程引用无 warning；[B] 无声明 GB18030 乱码；
 * [C] spine linear="no" 未识别；[D] nav 命名实体导致目录降级。
 */

private fun t(s: String) = s.toByteArray(Charsets.UTF_8)

private fun container(opf: String = "OEBPS/content.opf") = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="$opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>"""

private fun writeEpub(file: File, entries: List<Pair<String, ByteArray>>) {
    file.parentFile?.mkdirs()
    ZipOutputStream(file.outputStream().buffered()).use { zos ->
        val mt = "application/epub+zip".toByteArray(Charsets.US_ASCII)
        val e = ZipEntry("mimetype").apply {
            method = ZipEntry.STORED
            size = mt.size.toLong()
            compressedSize = mt.size.toLong()
            crc = CRC32().apply { update(mt) }.value
        }
        zos.putNextEntry(e); zos.write(mt); zos.closeEntry()
        for ((name, bytes) in entries) {
            zos.putNextEntry(ZipEntry(name)); zos.write(bytes); zos.closeEntry()
        }
    }
}

private fun page(title: String, body: String, encoding: String = "UTF-8"): ByteArray =
    """<?xml version="1.0" encoding="$encoding"?>
<!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml"><head><title>$title</title></head>
<body>$body</body></html>""".toByteArray(Charsets.UTF_8)

private fun opf(version: String, title: String, items: String, spine: String, toc: String = "") =
    """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="$version" unique-identifier="id">
 <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
  <dc:title>$title</dc:title><dc:language>zh</dc:language>
  <dc:identifier id="id">urn:uuid:probe</dc:identifier>
  <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
 </metadata>
 <manifest>$items</manifest>
 <spine$toc>$spine</spine>
</package>"""

fun main() {
    val root = File(System.getProperty("java.io.tmpdir"), "sm-importer-probe").apply {
        deleteRecursively(); mkdirs()
    }

    // ── A. 页面里的远程资源（img / CSS url / 远程 @font-face）──────────
    run {
        val items = """
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="Styles/a.css" media-type="text/css"/>"""
        val spine = """<itemref idref="ch1"/>"""
        val nav = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>t</title></head><body><nav epub:type="toc"><ol>
<li><a href="ch1.xhtml">章</a></li></ol></nav></body></html>"""
        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(container())
        entries += "OEBPS/content.opf" to t(opf("3.0", "远程资源", items, spine))
        entries += "OEBPS/nav.xhtml" to t(nav)
        entries += "OEBPS/ch1.xhtml" to page(
            "远程资源", """<h1>远程资源</h1>
<img src="https://cdn.example.com/x.png" alt="remote"/>
<p style="background:url('https://cdn.example.com/bg.png')">x</p>"""
        )
        entries += "OEBPS/Styles/a.css" to t(
            """@font-face{src:url("https://cdn.example.com/f.woff2")} body{background:url(https://cdn.example.com/b.png)}"""
        )
        val f = File(root, "a.epub")
        writeEpub(f, entries)
        val lib = SourceLibraryImpl(File(root, "libA"))
        val doc = EpubImporterImpl(lib).importEpub(f, 0, 0)!!
        val dir = File(lib.sourcesDir, doc.sourceId)
        val p = File(dir, "pages/ch1.xhtml").readText(Charsets.UTF_8)
        val css = File(dir, "assets/Styles/a.css").readText(Charsets.UTF_8)
        println("[A] page keeps remote img  = ${p.contains("https://cdn.example.com/x.png")}")
        println("[A] page keeps remote css  = ${p.contains("https://cdn.example.com/bg.png")}")
        println("[A] asset css keeps remote = ${css.contains("https://cdn.example.com")}")
        println("[A] warnings mention cdn   = ${doc.warnings.any { it.contains("cdn.example") }}")
        println("[A] warnings               = ${doc.warnings}")
    }

    // ── B. GB18030 页面但没有 XML 声明 ────────────────────────────────
    run {
        val items = """<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>"""
        val nav = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>t</title></head><body><nav epub:type="toc"><ol>
<li><a href="ch1.xhtml">中文标题</a></li></ol></nav></body></html>"""
        val html = """<!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml"><head><title>中文标题</title></head>
<body><h1>中文标题</h1><p>床前明月光，疑是地上霜。</p></body></html>"""
        val gbk = html.toByteArray(Charset.forName("GB18030"))
        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(container())
        entries += "OEBPS/content.opf" to t(opf("3.0", "无声明GBK", items, """<itemref idref="ch1"/>"""))
        entries += "OEBPS/nav.xhtml" to t(nav)
        entries += "OEBPS/ch1.xhtml" to gbk
        val f = File(root, "b.epub")
        writeEpub(f, entries)
        val lib = SourceLibraryImpl(File(root, "libB"))
        val doc = EpubImporterImpl(lib).importEpub(f, 0, 0)!!
        val dir = File(lib.sourcesDir, doc.sourceId)
        val bytes = File(dir, "pages/ch1.xhtml").readBytes()
        val asUtf8 = String(bytes, Charsets.UTF_8)
        println("[B] chapter title          = ${doc.chapters.map { it.title }}")
        println("[B] body decoded OK        = ${asUtf8.contains("床前明月光")}")
        println("[B] body has U+FFFD        = ${asUtf8.contains('\uFFFD')}")
        println("[B] warnings mention 编码  = ${doc.warnings.any { it.contains("编码") || it.contains("GB") }}")
        println("[B] warnings               = ${doc.warnings}")
    }

    // ── C. spine linear="no" 的辅助页（封面/目录）被当成正文章 ─────────
    run {
        val items = """
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="toc" href="toc.xhtml" media-type="application/xhtml+xml"/>"""
        val spine = """<itemref idref="cover" linear="no"/><itemref idref="ch1"/><itemref idref="toc" linear="no"/>"""
        val nav = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>t</title></head><body><nav epub:type="toc"><ol>
<li><a href="ch1.xhtml">正文</a></li></ol></nav></body></html>"""
        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(container())
        entries += "OEBPS/content.opf" to t(opf("3.0", "linear-no", items, spine))
        entries += "OEBPS/nav.xhtml" to t(nav)
        entries += "OEBPS/cover.xhtml" to page("封面", "<div>cover</div>")
        entries += "OEBPS/ch1.xhtml" to page("正文", "<h1>正文</h1><p>x</p>")
        entries += "OEBPS/toc.xhtml" to page("目录页", "<div>toc</div>")
        val f = File(root, "c.epub")
        writeEpub(f, entries)
        val lib = SourceLibraryImpl(File(root, "libC"))
        val doc = EpubImporterImpl(lib).importEpub(f, 0, 0)!!
        println("[C] chapters               = ${doc.chapters.map { it.title }}")
        println("[C] linear=no warned       = ${doc.warnings.any { it.contains("linear") }}")
    }

    // ── D. nav 里用了未声明的 HTML 命名实体（&sect;）───────────────
    run {
        val items = """<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>"""
        val nav = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>t</title></head><body><nav epub:type="toc"><ol>
<li><a href="ch1.xhtml">第一章 &sect; 节</a></li></ol></nav></body></html>"""
        val entries = mutableListOf<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to t(container())
        entries += "OEBPS/content.opf" to t(opf("3.0", "实体", items, """<itemref idref="ch1"/>"""))
        entries += "OEBPS/nav.xhtml" to t(nav)
        entries += "OEBPS/ch1.xhtml" to page("页面标题", "<h1>页面标题</h1>")
        val f = File(root, "d.epub")
        writeEpub(f, entries)
        val lib = SourceLibraryImpl(File(root, "libD"))
        val doc = EpubImporterImpl(lib).importEpub(f, 0, 0)!!
        println("[D] chapters               = ${doc.chapters.map { it.title }}")
        println("[D] warnings               = ${doc.warnings}")
    }
}

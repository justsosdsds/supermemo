package com.supermemo.corpus

import com.supermemo.source.EpubImporterImpl
import java.io.File
import java.nio.file.Files
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertTrue

/**
 * 导入器缺陷回归（对应 `KOTLIN_FIDELITY_CORPUS.md` §6 的四项发现）。
 *
 * 前两项是**高优先级**，已修；本测试锁住修复，防止回归：
 *   [A] 页面里的远程 URL 必须出现在 warnings 里（**不能静默保留**）
 *   [B] 无 XML 声明的 GB18030 页面必须正确解码（不能被当 UTF-8 解成乱码）
 *
 * 后两项（spine linear="no"、nav 命名实体）尚未修，测试里标为「已知」不做断言。
 */
class ImporterGapRegressionTest {

    private val tmpDirs = mutableListOf<File>()

    @AfterTest
    fun cleanup() {
        tmpDirs.forEach { runCatching { it.deleteRecursively() } }
        tmpDirs.clear()
    }

    private fun newDir(prefix: String): File {
        val d = Files.createTempDirectory("sm_gap_$prefix").toFile()
        tmpDirs.add(d)
        return d
    }

    // ── 造 EPUB 的小工具 ──────────────────────────────────────

    private fun writeEpub(file: File, entries: List<Pair<String, ByteArray>>) {
        file.parentFile?.mkdirs()
        val crc = CRC32()
        ZipOutputStream(file.outputStream()).use { zos ->
            // mimetype 必须第一个且 STORED
            val mime = "application/epub+zip".toByteArray(Charsets.US_ASCII)
            val e0 = ZipEntry("mimetype").apply { method = ZipEntry.STORED }
            e0.size = mime.size.toLong()
            e0.compressedSize = mime.size.toLong()
            crc.reset(); crc.update(mime); e0.crc = crc.value
            zos.putNextEntry(e0); zos.write(mime); zos.closeEntry()

            for ((name, bytes) in entries) {
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }
        }
    }

    private fun container(opf: String = "OEBPS/content.opf") = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="$opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>""".toByteArray(Charsets.UTF_8)

    private fun opf(items: String, spine: String) = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">urn:uuid:gap-test</dc:identifier>
    <dc:title>缺口回归</dc:title><dc:language>zh</dc:language>
  </metadata>
  <manifest>$items</manifest>
  <spine>$spine</spine>
</package>""".toByteArray(Charsets.UTF_8)

    // ── [A] 远程 URL 不能静默 ─────────────────────────────────

    @Test
    fun remoteUrlIsReportedInWarnings() {
        val root = newDir("remote")
        val col = File(root, "col").apply { mkdirs() }
        val epub = File(root, "remote.epub")

        val chapter = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>远程</title></head><body>
<h1>第一章</h1>
<p>正文里有一张远程图片。</p>
<img src="https://cdn.example.com/a.png" alt="remote"/>
</body></html>""".toByteArray(Charsets.UTF_8)

        val items = """
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
""".trimEnd()
        writeEpub(
            epub,
            listOf(
                "META-INF/container.xml" to container(),
                "OEBPS/content.opf" to opf(items, """<itemref idref="ch1"/>"""),
                "OEBPS/ch1.xhtml" to chapter,
            )
        )

        val imp = EpubImporterImpl(col)
        val doc = imp.importEpub(epub, 1, 0)
        assertTrue(doc != null, "导入应成功")

        val allWarnings = doc!!.warnings.joinToString("\n")
        val found = allWarnings.contains("cdn.example.com") ||
            allWarnings.contains("http://") || allWarnings.contains("https://")
        assertTrue(
            found,
            "远程引用必须出现在 warnings 里（不能静默保留）。实际 warnings=${doc.warnings}"
        )
    }

    // ── [B] 无声明 GB18030 必须正确解码 ───────────────────────

    @Test
    fun undeclaredGb18030DecodesCorrectly() {
        val root = newDir("gbk")
        val col = File(root, "col").apply { mkdirs() }
        val epub = File(root, "gbk.epub")

        // 注意：no XML declaration, no <meta charset> —— 只有字节是 GB18030
        val chinese = "中文编码测试正文内容"
        val html = "<html><head><title>编码</title></head><body><h1>第一章</h1><p>$chinese</p></body></html>"
        val gbkBytes = html.toByteArray(charset("GB18030"))

        val items = """
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
""".trimEnd()
        writeEpub(
            epub,
            listOf(
                "META-INF/container.xml" to container(),
                "OEBPS/content.opf" to opf(items, """<itemref idref="ch1"/>"""),
                "OEBPS/ch1.xhtml" to gbkBytes,
            )
        )

        val imp = EpubImporterImpl(col)
        val doc = imp.importEpub(epub, 1, 0)
        assertTrue(doc != null, "导入应成功")

        // 读解包出来的章节页（原文按原编码写出，所以按 GB18030 读回来对比）
        val srcDir = File(File(col, "sources"), doc!!.sourceId)
        val page = File(srcDir, "pages/ch1.xhtml")
        assertTrue(page.exists(), "章节页应存在: ${page.absolutePath}")

        val bytes = page.readBytes()

        // 页面按**原编码**写回（这是设计），所以不能按 UTF-8 断言无 U+FFFD。
        // 真正的检查：按 GB18030 解出来必须还是原文。
        //   修复前：字节被当 UTF-8 解出 U+FFFD，再编码回 GB18030 → 解出来是乱码
        //   修复后：字节按 GB18030 解 → 原文完整
        val asGbk = String(bytes, charset("GB18030"))
        assertTrue(
            asGbk.contains(chinese),
            "无声明 GB18030 页面解码错误。按 GB18030 读出=${asGbk.take(300)}  |  期望包含「$chinese」"
        )

        // 双重保险：UTF-8 严格解码应当**失败**（说明字节确实是 GB18030，而不是被转成 UTF-8）
        val utf8StrictOk = runCatching {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
                .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
                .decode(java.nio.ByteBuffer.wrap(bytes))
            true
        }.getOrDefault(false)
        assertTrue(
            !utf8StrictOk,
            "页面被转成了 UTF-8 —— 说明原编码没被保留（设计上是按原编码写回）"
        )
    }

    // ── 说明：以下两项尚未修，仅记录，不做断言 ────────────────
    //   [C] spine 的 linear="no" 被忽略（封面/目录页会被当正文建 Topic）
    //   [D] nav/NCX 里的未声明命名实体（如 &sect;）会导致整本 TOC 降级
}

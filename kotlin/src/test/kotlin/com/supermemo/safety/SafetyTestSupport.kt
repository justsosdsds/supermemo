package com.supermemo.safety

import java.io.File
import java.nio.charset.Charset
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  数据安全测试的公共支撑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 安全约定（本文件是唯一的「碰母本」入口，而且是**只读**的）：
 *
 *   · 母本：`C:\supermemo\systems\EXTEST`（可用环境变量 `SM19_EXTEST` 覆盖）；
 *   · [freshCopy] 只在 `%TEMP%` 下用 `Files.createTempDirectory` 建**唯一**目录，
 *     再把母本**复制**进去；副本目录名带随机后缀，绝不复用、绝不写母本；
 *   · 每次复制前后都校验母本 `info/ElementInfo.dat` 的 SHA-256 前缀
 *     `ECEC7FAC6849A9FF`，一旦发现母本被动过就立即失败（而不是继续污染）；
 *   · 每个测试类在 `@AfterTest` 里调用 [cleanupAll] 删除本次 JVM 建的所有临时目录。
 *
 * 母本里含 `temp/`、`recover/`、`stats/` 等目录，复制时原样带上（只读），
 * 需要「集合数据文件」口径时用 [collectionHashes] 排除易变目录。
 */
object SafetyTestSupport {

    /** 母本 `ElementInfo.dat` 的已知 SHA-256 前缀（验收指纹）。 */
    const val MASTER_INFO_SHA256_PREFIX = "ECEC7FAC6849A9FF"

    private const val MASTER_ENV = "SM19_EXTEST"

    /** 母本集合根目录（只读）。 */
    val master: File = File(System.getenv(MASTER_ENV) ?: "C:\\supermemo\\systems\\EXTEST")

    private val seq = AtomicInteger(0)
    private val tempRoots = CopyOnWriteArrayList<File>()

    // ══════════════════════════════════════════════════════════════════
    //  母本
    // ══════════════════════════════════════════════════════════════════

    fun masterInfoFile(): File = File(master, "info${File.separator}ElementInfo.dat")

    /** 母本 `info/ElementInfo.dat` 的 SHA-256（小写十六进制）。 */
    fun masterHash(): String = sha256(masterInfoFile())

    /** 母本指纹是否仍是验收值（SHA-256 以小写十六进制存，比较时统一转大写）。 */
    fun masterHashOk(): Boolean = masterHash().uppercase().startsWith(MASTER_INFO_SHA256_PREFIX)

    fun requireMasterAvailable() {
        check(master.isDirectory) { "母本集合不存在：${master.absolutePath}" }
        check(masterInfoFile().isFile) { "母本缺少 info/ElementInfo.dat：${masterInfoFile().absolutePath}" }
    }

    // ══════════════════════════════════════════════════════════════════
    //  唯一副本
    // ══════════════════════════════════════════════════════════════════

    /**
     * 从母本复制一个**唯一命名**的临时集合副本（`%TEMP%\sm-safety-*\` 下）。
     *
     * @param collectionName 集合目录名；中文/空格/括号测试可传自定义名字。
     *   实际目录名还会追加 `-<8 位随机后缀>`，保证绝不复用。
     */
    fun freshCopy(collectionName: String = "EXTEST"): File {
        requireMasterAvailable()
        val before = masterHash()
        check(before.uppercase().startsWith(MASTER_INFO_SHA256_PREFIX)) {
            "母本已被改动，拒绝在污染数据上继续测试：$before"
        }

        val tempRoot = java.nio.file.Files.createTempDirectory("sm-safety-").toFile()
        tempRoots += tempRoot
        val unique = "$collectionName-${UUID.randomUUID().toString().take(8)}"
        val dest = File(tempRoot, unique)
        master.copyRecursively(dest, overwrite = true)

        // 原版打开集合需要同级的 <name>.Kno；有就一起复制（仍然只读母本）。
        val kno = File(master.parentFile, "${master.name}.Kno")
        if (kno.isFile) {
            runCatching { kno.copyTo(File(tempRoot, "$unique.Kno"), overwrite = true) }
        }

        check(dest.isDirectory) { "复制母本失败：${dest.absolutePath}" }
        check(File(dest, "info${File.separator}ElementInfo.dat").isFile) {
            "副本缺少 info/ElementInfo.dat：${dest.absolutePath}"
        }
        check(masterHash() == before) { "复制过程竟改动了母本：$before -> ${masterHash()}" }
        return dest
    }

    /** 建一个测试自己的临时目录（源文件、备份目标等），由 [cleanupAll] 统一删除。 */
    fun tempDir(prefix: String = "sm-safety-aux-"): File {
        val d = java.nio.file.Files.createTempDirectory(prefix).toFile()
        tempRoots += d
        return d
    }

    /** 删除一个副本及其 `%TEMP%\sm-safety-*` 父目录。 */
    fun cleanup(copy: File) {
        val parent = copy.parentFile
        if (parent != null && parent.name.startsWith("sm-safety-")) {
            runCatching { parent.deleteRecursively() }
            tempRoots.remove(parent)
        } else {
            runCatching { copy.deleteRecursively() }
        }
    }

    /** `@AfterTest` 调用：删除本 JVM 建的所有临时目录（尽力而为，失败忽略）。 */
    fun cleanupAll() {
        for (d in tempRoots.toList()) {
            runCatching { d.deleteRecursively() }
        }
        tempRoots.clear()
    }

    // ══════════════════════════════════════════════════════════════════
    //  哈希 / 快照
    // ══════════════════════════════════════════════════════════════════

    fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val digest = md.digest(file.readBytes())
        return digest.joinToString("") { "%02x".format(it.toInt() and 0xFF) }
    }

    /** 递归文件哈希（相对路径，统一用 `/`）；目录不存在返回空表。 */
    fun hashes(root: File): Map<String, String> {
        if (!root.isDirectory) return emptyMap()
        val out = LinkedHashMap<String, String>()
        root.walkTopDown()
            .filter { it.isFile }
            .sortedBy { it.relativeTo(root).invariantSeparatorsPath }
            .forEach { out[it.relativeTo(root).invariantSeparatorsPath] = sha256(it) }
        return out
    }

    /**
     * 「集合数据文件」快照：排除 `temp/`、`recover/`（原版的批次中间态/崩溃恢复目录），
     * 以及备份元数据 `backup.json` 和 `.Kno`。备份/恢复比较用这个口径。
     */
    fun collectionHashes(root: File): Map<String, String> =
        hashes(root).filterKeys { rel ->
            !(rel.startsWith("temp/") || rel.startsWith("recover/") ||
                rel == "backup.json" || rel.endsWith(".Kno", ignoreCase = true) ||
                rel.endsWith(".kno", ignoreCase = true))
        }

    /** 两阶段提交失败后不该留下的 `.tmp` / `.bak`。 */
    fun leftovers(root: File): List<String> {
        if (!root.isDirectory) return emptyList()
        return root.walkTopDown()
            .filter { it.isFile && (it.name.endsWith(".tmp") || it.name.endsWith(".bak")) }
            .map { it.relativeTo(root).invariantSeparatorsPath }
            .toList()
    }

    // ══════════════════════════════════════════════════════════════════
    //  夹具
    // ══════════════════════════════════════════════════════════════════

    /**
     * 写一份带本地资源的 HTML（中文文件名、中文标题、中文正文、图片、CSS）。
     * 返回 HTML 源文件（`original.*` 应与其逐字节相同）。
     */
    fun writeHtmlFixture(dir: File): File {
        dir.mkdirs()
        val png = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x01, 0x02, 0x03
        )
        File(dir, "pic.png").writeBytes(png)
        File(dir, "bg.png").writeBytes(png.copyOf().also { it[it.size - 1] = 0x7F })
        File(dir, "style.css").writeText(
            "body { background: url('bg.png'); font-family: serif; }\r\n" +
                "p { color: #333333; }",
            Charsets.UTF_8
        )
        val html = """
            <!DOCTYPE html>
            <html lang="zh-CN">
            <head>
              <meta charset="utf-8">
              <title>安全测试页面：中文标题</title>
              <link rel="stylesheet" href="style.css">
            </head>
            <body>
              <h1>第一章：中文、空格与符号（）</h1>
              <p>正文包含中文、数字 123、emoji 😀 和 HTML 实体 &amp;。</p>
              <p><img src="pic.png" alt="配图"></p>
            </body>
            </html>
        """.trimIndent()
        return File(dir, "中文 页面（安全测试）.html").also {
            it.writeText(html, Charsets.UTF_8)
        }
    }

    /**
     * 写一份最小但完整的 EPUB3（2 章 + nav + CSS + PNG），返回 .epub 文件。
     * 用于验证 `sources/<id>/original.epub` 的逐字节不变性。
     */
    fun writeEpubFixture(dir: File, title: String = "安全测试样书（中文）"): File {
        dir.mkdirs()
        val n = 2
        val opf = buildString {
            append("""<?xml version="1.0" encoding="UTF-8"?>""").append('\n')
            append("""<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">""")
            append('\n')
            append("""  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">""")
            append("""<dc:title>$title</dc:title><dc:language>zh</dc:language>""")
            append("""<dc:identifier id="bookid">urn:uuid:safety-sample</dc:identifier>""")
            append("""<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>""")
            append("</metadata>\n  <manifest>\n")
            append("""    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>""")
            append('\n')
            for (i in 1..n) {
                append("""    <item id="ch$i" href="ch$i.xhtml" media-type="application/xhtml+xml"/>""")
                append('\n')
            }
            append("""    <item id="css" href="Styles/main.css" media-type="text/css"/>""").append('\n')
            append("""    <item id="pic" href="Images/a.png" media-type="image/png"/>""").append('\n')
            append("  </manifest>\n  <spine>\n")
            for (i in 1..n) append("""    <itemref idref="ch$i"/>""").append('\n')
            append("  </spine>\n</package>")
        }
        val nav = buildString {
            append(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>目录</title></head>
<body><nav epub:type="toc"><h1>目录</h1><ol>
"""
            )
            for (i in 1..n) append("""  <li><a href="ch$i.xhtml">第${i}章 中文标题</a></li>""").append('\n')
            append("</ol></nav></body></html>")
        }
        val png = byteArrayOf(
            0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52
        )
        val entries = ArrayList<Pair<String, ByteArray>>()
        entries += "META-INF/container.xml" to utf8(containerXml("OEBPS/content.opf"))
        entries += "OEBPS/content.opf" to utf8(opf)
        entries += "OEBPS/nav.xhtml" to utf8(nav)
        for (i in 1..n) {
            entries += "OEBPS/ch$i.xhtml" to pageXml(
                "第${i}章 中文标题",
                "<h1>第${i}章 中文标题</h1><p>第${i}章的正文，含中文与符号（）。</p>" +
                    "<p><img src=\"Images/a.png\" alt=\"pic\"/></p>"
            )
        }
        entries += "OEBPS/Styles/main.css" to utf8(
            "body { font-family: serif; }\r\np { text-indent: 2em; }"
        )
        entries += "OEBPS/Images/a.png" to png

        val file = File(dir, "中文 样书（安全测试）.epub")
        writeEpub(file, entries)
        return file
    }

    private fun containerXml(opfPath: String) = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="$opfPath" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"""

    private fun pageXml(title: String, body: String): ByteArray = utf8(
        """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>$title</title></head>
<body>
$body
</body>
</html>"""
    )

    private fun utf8(s: String): ByteArray = s.toByteArray(Charsets.UTF_8)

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
            zos.putNextEntry(e)
            zos.write(mt)
            zos.closeEntry()
            for ((name, bytes) in entries) {
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }
        }
    }
}

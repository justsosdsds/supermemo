package com.supermemo.reader.pdf

import java.io.File
import java.util.jar.JarFile

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  PdfAssets —— 把打包在 jar 里的 PDF.js 运行时解压到本地
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么需要这一步：
 *   PDF.js 的 `pdf.min.js` / worker / cmaps / 字体都在 jar 里，
 *   浏览器加载 `file://` 页面时**无法**从 jar 里取脚本，必须是磁盘文件。
 *   所以首次使用时解压一次到 `%LOCALAPPDATA%\SuperMemoKotlin\pdfjs\`，
 *   之后所有集合共用（不污染集合目录，不随集合备份变大）。
 *
 * 为什么要 cmaps 和 standard_fonts：
 *   中文 PDF 的字体往往用预定义 CMap（Identity-H / GBK-EUC-H 等）编码，
 *   没有 cmaps 目录就会**提取不出文字、甚至显示空白**。
 *   标准 14 字体缺失时会报 "standardFontDataUrl" 相关错误。
 *
 * 解压用版本标记文件判断，升级 PDF.js 后自动重解压。
 */
object PdfAssets {

    /** 资源目录（jar 内固定路径） */
    private const val RES_PREFIX = "reader/pdfjs/"

    /** 版本标记：换 PDF.js 版本时要改这里，触发重解压 */
    const val VERSION = "pdfjs-3.11.174"

    @Volatile private var cached: File? = null
    @Volatile private var failed = false

    /** 返回 PDF.js 资源所在目录；失败返回 null（阅读器会提示） */
    fun dir(): File? {
        cached?.let { return it }
        if (failed) return null
        synchronized(this) {
            cached?.let { return it }
            val d = runCatching { extract() }.getOrNull()
            if (d == null) failed = true
            cached = d
            return d
        }
    }

    fun baseUrl(): String? {
        val d = dir() ?: return null
        return "file:///" + d.absolutePath.replace('\\', '/') + "/"
    }

    private fun extract(): File? {
        val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
            ?: System.getProperty("user.home")
        val target = File(base, "SuperMemoKotlin/pdfjs")
        val marker = File(target, "VERSION")
        if (marker.isFile && runCatching { marker.readText().trim() }.getOrDefault("") == VERSION) {
            return target
        }

        target.mkdirs()
        val loc = PdfAssets::class.java.protectionDomain?.codeSource?.location ?: return null
        val src = File(loc.toURI())

        var copied = 0
        if (src.isFile) {
            // 打包运行：从 jar 里逐个条目抽出
            JarFile(src).use { jar ->
                val entries = jar.entries()
                while (entries.hasMoreElements()) {
                    val e = entries.nextElement()
                    if (e.isDirectory) continue
                    if (!e.name.startsWith(RES_PREFIX)) continue
                    val rel = e.name.removePrefix(RES_PREFIX)
                    if (rel.isBlank()) continue
                    val out = File(target, rel)
                    out.parentFile?.mkdirs()
                    jar.getInputStream(e).use { ins ->
                        out.outputStream().use { os -> ins.copyTo(os) }
                    }
                    copied++
                }
            }
        } else {
            // 开发模式：直接从 build 目录拷
            val resDir = File(src, RES_PREFIX.trimEnd('/'))
            if (!resDir.isDirectory) {
                println("[PDFJS] 资源目录不存在: " + resDir.absolutePath)
                return null
            }
            resDir.walkTopDown().filter { it.isFile }.forEach { f ->
                val rel = f.relativeTo(resDir).path
                val out = File(target, rel)
                out.parentFile?.mkdirs()
                f.copyTo(out, overwrite = true)
                copied++
            }
        }

        if (copied == 0) {
            println("[PDFJS] 没有解压出任何文件 —— 打包时是不是漏了 reader/pdfjs？")
            return null
        }
        marker.writeText(VERSION, Charsets.UTF_8)
        println("[PDFJS] 已解压 " + copied + " 个文件 -> " + target.absolutePath)
        return target
    }
}

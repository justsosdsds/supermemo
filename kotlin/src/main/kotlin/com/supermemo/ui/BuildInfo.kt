package com.supermemo.ui

import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  BuildInfo —— 「我现在跑的是哪一版？」
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 为什么需要：
 *   用户分不清打开的是新版还是旧版（实际遇到过：反馈的界面问题其实是旧版表现）。
 *   便携包在根目录放一个 `build-info.json`（打包脚本写的），这里读出来显示。
 *
 * 取不到时退回「jar 文件的修改时间」—— 同样能反映构建时间，不会显示空白。
 */
object BuildInfo {

    /** 构建时间文本，如 "2026-12-06 16:51" */
    val builtAt: String = resolveBuiltAt()

    /** 版本号 */
    val version: String = resolveVersion()

    /** 状态栏用的一行短文本 */
    val shortLabel: String
        get() = "构建 " + builtAt

    /** 关于对话框用的完整文本 */
    val detail: String
        get() = "版本 " + version + "　构建 " + builtAt

    private fun appDir(): File? = runCatching {
        // jpackage 启动器会设置 jpackage.app-path（指向 SuperMemoKotlin.exe）
        val appPath = System.getProperty("jpackage.app-path")
        if (!appPath.isNullOrBlank()) return File(appPath).parentFile

        // 退化：从 class 所在的位置反推
        //   便携包：  <root>\app\<jar>        → parent.parent = <root>
        //   开发模式：<proj>\build\classes\kotlin\main
        val loc = BuildInfo::class.java.protectionDomain?.codeSource?.location ?: return null
        val f = runCatching { File(loc.toURI()) }.getOrNull() ?: return null
        if (f.isFile && f.name.endsWith(".jar", true)) f.parentFile?.parentFile else null
    }.getOrNull()

    private fun resolveVersion(): String {
        readInfo()?.second?.let { return it }
        return "1.0.0"
    }

    private fun resolveBuiltAt(): String {
        readInfo()?.first?.let { return it }

        // 退路：jar / class 目录的修改时间
        val t = runCatching {
            val loc = BuildInfo::class.java.protectionDomain?.codeSource?.location ?: return@runCatching 0L
            val f = File(loc.toURI())
            val target = if (f.isFile) f else File(f, "BuildInfo.class")
            target.lastModified()
        }.getOrDefault(0L)
        if (t <= 0L) return "未知"
        return java.time.Instant.ofEpochMilli(t)
            .atZone(java.time.ZoneId.systemDefault())
            .format(java.time.format.DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))
    }

    /** 读便携包根目录的 build-info.json → (builtAt, version) */
    private fun readInfo(): Pair<String, String>? {
        val dir = appDir() ?: return null
        val f = File(dir, "build-info.json")
        if (!f.isFile) return null
        return runCatching {
            val text = f.readText(Charsets.UTF_8)
            val builtAt = Regex("\"builtAt\"\\s*:\\s*\"([^\"]+)\"")
                .find(text)?.groupValues?.get(1)
            val version = Regex("\"version\"\\s*:\\s*\"([^\"]+)\"")
                .find(text)?.groupValues?.get(1)
            if (builtAt.isNullOrBlank()) null
            else builtAt.substringBefore(' ').let { d ->
                // "2026-12-06 16:51:33" → 保留到分钟
                val time = builtAt.substringAfter(' ', "").take(5)
                (if (time.isNotBlank()) "$d $time" else d) to (version ?: "1.0.0")
            }
        }.getOrNull()
    }
}

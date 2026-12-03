p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\ToolsShotMain.kt'
d = open(p, 'rb').read().decode('utf-8')

# imports
d = d.replace(
    "import androidx.compose.ui.Modifier\n",
    "import androidx.compose.ui.ImageComposeScene\nimport androidx.compose.ui.Modifier\nimport androidx.compose.ui.unit.Density\n")
d = d.replace(
    "import javax.imageio.ImageIO\n",
    "import javax.imageio.ImageIO\nimport org.jetbrains.skia.EncodedImageFormat\n")

# offscreen branch in main, right after env build
old = '''    println("Q shot: page=$page root=${env?.root?.path}")

    application {'''
new = '''    println("Q shot: page=$page root=${env?.root?.path}")

    // 离屏渲染模式：完全不依赖窗口/屏幕，避免被别的进程窗口遮挡
    if (args.any { it == "--offscreen" }) {
        if (env == null) {
            println("Q shot: FAIL no env")
            return
        }
        runCatching { renderOffscreen(page, env, outDir, holdMs) }
            .onSuccess { println("Q shot: OK (offscreen) ${it.path} ${it.length()} bytes") }
            .onFailure { println("Q shot: FAIL offscreen ${it.message ?: it.javaClass.simpleName}") }
        return
    }

    application {'''
assert old in d
d = d.replace(old, new)

# append renderOffscreen before capture helpers
anchor = '''// ══════════════════════════════════════════════════════════════════════════
//  截图
// ══════════════════════════════════════════════════════════════════════════'''
assert anchor in d
render_fn = '''// ══════════════════════════════════════════════════════════════════════════
//  离屏渲染（首选：不弹窗口、不受其它进程遮挡）
// ══════════════════════════════════════════════════════════════════════════

private fun renderOffscreen(page: String, env: ShotEnv, outDir: File, holdMs: Int): File {
    System.setProperty("skiko.renderApi", "SOFTWARE")
    val width = 1500
    val height = 1000
    val scene = ImageComposeScene(width, height, Density(1f)) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                ShotPage(page, env)
            }
        }
    }
    try {
        // 多渲染几帧，等布局/字体/弹层稳定（AlertDialog 的 popup 层也在同一 scene 里）
        var img = scene.render(0L)
        var t = 0L
        val frames = 6
        for (i in 0 until frames) {
            t += 16_000_000L
            img = scene.render(t)
        }
        // 让协程/LaunchedEffect（如果有）有机会跑完
        Thread.sleep(holdMs.toLong().coerceAtMost(800))
        t += 16_000_000L
        img = scene.render(t)
        val data = img.encodeToData(EncodedImageFormat.PNG)
            ?: error("skia PNG 编码失败")
        val file = File(outDir, "q_${page}.png")
        file.writeBytes(data.bytes)
        return file
    } finally {
        scene.close()
    }
}

''' + anchor
d = d.replace(anchor, render_fn)

open(p, 'wb').write(d.encode('utf-8'))
print('done')

p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\ToolsShotMain.kt'
d = open(p, 'rb').read().decode('utf-8')

old_open = '''private fun captureTopDialog(file: File): String? = runCatching {'''
new_open = '''private fun captureTopDialog(file: File): String? {
    return runCatching {'''
assert old_open in d
d = d.replace(old_open, new_open)

old_target = '''    val target: AwtWindow? = dialogs.maxByOrNull { it.width.toLong() * it.height }
        ?: AwtWindow.getWindows().filter { it.isShowing && it.width > 200 && it.height > 150 }
            .maxByOrNull { it.width.toLong() * it.height }
        ?: return "没有可见窗口"
    val b: Rectangle = target.bounds
    val img = Robot().createScreenCapture(b)
    ImageIO.write(img, "png", file)
    null
}.getOrElse { it.message ?: it.javaClass.simpleName }'''
new_target = '''        val target = dialogs.maxByOrNull { it.width.toLong() * it.height }
            ?: AwtWindow.getWindows()
                .filter { it.isShowing && it.width > 200 && it.height > 150 }
                .maxByOrNull { it.width.toLong() * it.height }
            ?: return "没有可见窗口"
        val b: Rectangle = target.bounds
        val img = Robot().createScreenCapture(b)
        ImageIO.write(img, "png", file)
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }
}'''
assert old_target in d
d = d.replace(old_target, new_target)
open(p, 'wb').write(d.encode('utf-8'))
print('done')

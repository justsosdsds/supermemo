p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\ToolsShotMain.kt'
d = open(p, 'rb').read().decode('utf-8')

old = '''/** Compose 的 AlertDialog 是独立的 AWT Dialog；把它抬到最前。 */
private fun bringDialogToFront() {
    runCatching {
        val dialogs = AwtWindow.getWindows().filterIsInstance<java.awt.Dialog>()
            .filter { it.isShowing && it.width > 200 && it.height > 150 }
        val dlg = dialogs.maxByOrNull { it.width.toLong() * it.height } ?: return
        dlg.toFront()
        dlg.requestFocus()
    }
}'''
new = '''/** Compose 的 AlertDialog 是独立的 AWT Dialog；把它抬到最前、摆到屏幕左上。 */
private fun bringDialogToFront() {
    runCatching {
        AwtWindow.getWindows().forEach {
            println(
                "Q shot window: ${it.javaClass.name} showing=${it.isShowing} " +
                    "bounds=${it.bounds} title=${runCatching { (it as? java.awt.Frame)?.title }.getOrNull()}"
            )
        }
        val dialogs = AwtWindow.getWindows().filterIsInstance<java.awt.Dialog>()
            .filter { it.isShowing && it.width > 200 && it.height > 150 }
        val dlg = dialogs.maxByOrNull { it.width.toLong() * it.height } ?: return
        val screen = java.awt.Toolkit.getDefaultToolkit().screenSize
        val maxW = (screen.width - 120).coerceAtLeast(640)
        val maxH = (screen.height - 120).coerceAtLeast(480)
        val w = dlg.width.coerceAtMost(maxW)
        val h = dlg.height.coerceAtMost(maxH)
        dlg.setSize(w, h)
        dlg.setLocation(70, 40)
        dlg.isAlwaysOnTop = true
        dlg.toFront()
        dlg.requestFocus()
        println("Q shot dialog: ${dlg.javaClass.name} bounds=${dlg.bounds} screen=$screen")
    }
}'''
assert old in d
d = d.replace(old, new)

old2 = '''        val target = dialogs.maxByOrNull { it.width.toLong() * it.height }
            ?: AwtWindow.getWindows()
                .filter { it.isShowing && it.width > 200 && it.height > 150 }
                .maxByOrNull { it.width.toLong() * it.height }
            ?: return "没有可见窗口"'''
new2 = '''        val target = dialogs.maxByOrNull { it.width.toLong() * it.height }
            ?: return "没有找到对话框窗口（AWT Dialog）"'''
assert old2 in d
d = d.replace(old2, new2)

open(p, 'wb').write(d.encode('utf-8'))
print('done')

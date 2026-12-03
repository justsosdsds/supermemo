import glob, os

files = [
    'AnalysisPanel.kt', 'FileBrowser.kt', 'ImportTools.kt', 'MailImport.kt',
    'LayoutDlg.kt', 'GeometryTools.kt', 'ImageTools.kt', 'LocalizationDlg.kt',
    'SimpleDialogs.kt',
]
base = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools'

for name in files:
    p = os.path.join(base, name)
    d = open(p, 'rb').read().decode('utf-8')
    if 'import androidx.compose.ui.window.DialogProperties' not in d:
        anchor = 'import androidx.compose.ui.unit.sp\n'
        assert anchor in d, name
        d = d.replace(anchor, anchor + 'import androidx.compose.ui.window.DialogProperties\n', 1)
    old = '        contentColor = colors.textPrimary\n'
    n = d.count(old)
    d = d.replace(
        old,
        '        contentColor = colors.textPrimary,\n'
        '        properties = DialogProperties(usePlatformDefaultWidth = false)\n')
    open(p, 'wb').write(d.encode('utf-8'))
    print(name, 'dialogs patched:', n)

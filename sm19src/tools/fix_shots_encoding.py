# -*- coding: utf-8 -*-
"""Repair the mojibake that a PowerShell Set-Content -Encoding UTF8 round-trip
introduced into tools/menu_shots.py (comments + the WORK path were double
encoded and one newline was eaten)."""
import io

P = r'F:\Projects\逆向\sm19src\tools\menu_shots.py'
lines = io.open(P, encoding='utf-8-sig', errors='replace').read().split('\n')

fixed = []
for l in lines:
    if l.startswith('WORK = r'):
        fixed.append("WORK = r'F:\\Projects\\逆向\\sm19src'")
    elif 'set_dialog_path(dlg[0], os.path.join(COLL' in l and any(ord(c) > 127 for c in l):
        fixed.append("    # type a real file inside the collection: the dialog accepts it")
        fixed.append("    # and closes; AskCollectionRoot then folds it back to the folder.")
        fixed.append("    if not set_dialog_path(dlg[0], os.path.join(COLL, 'collection.ini')):")
    elif 'for attempt in range(2):' in l:
        fixed.append("    # the typed path is a folder: the first Open enters it, the")
        fixed.append("    # second Open hands the current folder back to the app")
        fixed.append("    for attempt in range(2):")
    elif 'c, rc = buttons[0]' in l:
        fixed.append("        c, rc = buttons[0]                          # open (O)")
    elif any(ord(c) > 127 for c in l) and l.strip().startswith('#'):
        fixed.append('    # (comment dropped)')
    else:
        fixed.append(l)

io.open(P, 'w', encoding='utf-8', newline='\n').write('\n'.join(fixed))
print('repaired', len(lines), 'lines ->', len(fixed))

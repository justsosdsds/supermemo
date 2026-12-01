# -*- coding: utf-8 -*-
"""probe: dlg1 -> No(65), dlg2 -> No(80).  Does it survive / loop?"""
import ctypes
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    pass
from PIL import ImageGrab

name = sys.argv[1] if len(sys.argv) > 1 else 'T_DLG4'
x2 = int(sys.argv[2]) if len(sys.argv) > 2 else 80
coll = cd3.fresh_copy(name, r'C:\sm19probe\PRIS')
cdp = os.path.join(cd3.WORK, 'probe_' + name)
os.makedirs(cdp, exist_ok=True)
p = None
cd3.lock('acquire', purpose='dialog probe4')
try:
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    time.sleep(8)

    def dlgs():
        return [h for h in cd3.top_windows(p.pid)
                if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg')]

    def shot(h, tag):
        r = cd3.rect(h)
        ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(
            os.path.join(cdp, tag + '.png'))
        print('  shot', tag)

    def click(h, x):
        tb = cd3.find_child(h, 'TToolBar')
        lp = ((15 & 0xFFFF) << 16) | (x & 0xFFFF)
        cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
        time.sleep(0.06)
        cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
        time.sleep(0.06)
        cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
        time.sleep(1.5)

    d = dlgs()[0]
    print('dlg1 0x%x rect=%r' % (d, cd3.rect(d)))
    click(d, 65)
    for i in range(4):
        ds = dlgs()
        if not ds:
            print('no dialogs at step', i)
            break
        h = ds[0]
        print('dlg%d 0x%x rect=%r' % (i + 2, h, cd3.rect(h)))
        shot(h, 'dlg%d' % (i + 2))
        click(h, x2)
        print('  clicked x=%d -> dialogs=%r' % (x2, [hex(z) for z in dlgs()]))
    print('windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)])
    elw = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    print('close rc=', cd3.close_clean(p, elw[0] if elw else None))
    p = None
finally:
    if p is not None and p.poll() is None:
        p.kill()
    cd3.lock('release')

for f in ('burden.dat', 'fi.dat', 'total.dat', 'outstanding.dat', 'time.dat'):
    q = os.path.join(coll, 'stats', f)
    print('%-18s %s %s' % (f, os.path.getsize(q) if os.path.exists(q) else 'MISSING',
                           open(q, 'rb').read().hex() if os.path.exists(q) else ''))
ini = open(os.path.join(coll, 'collection.ini'), 'rb').read().decode('latin-1')
for line in ini.splitlines():
    if line.startswith(('Day=', 'Outstanding day', 'Max outstanding')):
        print('ini', line)

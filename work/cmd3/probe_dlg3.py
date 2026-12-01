# -*- coding: utf-8 -*-
"""DPI-aware probe: answer old-stats with NO, then study the 2nd 'Question' dialog."""
import os
import subprocess
import sys
import time

import ctypes

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        ctypes.windll.user32.SetProcessDPIAware()
    except Exception:
        pass

from PIL import ImageGrab

name = sys.argv[1] if len(sys.argv) > 1 else 'T_DLG3'
coll = cd3.fresh_copy(name, r'C:\sm19probe\PRIS')
cdp = os.path.join(cd3.WORK, 'probe_' + name)
os.makedirs(cdp, exist_ok=True)
print('copy ->', coll)
p = None


def dlgs():
    return [h for h in cd3.top_windows(p.pid)
            if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg',
                              'TProgressBox', 'TPleaseDlg', 'TQuestions')]


def shot(h, tag):
    r = cd3.rect(h)
    ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(
        os.path.join(cdp, tag + '.png'))
    print('  shot %s.png %r cls=%s hwnd=0x%x' % (tag, r, cd3.cls(h), h))


def click_btn(h, x, y=15):
    tb = cd3.find_child(h, 'TToolBar')
    if not tb:
        print('  no toolbar')
        return False
    lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
    time.sleep(0.06)
    cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
    time.sleep(0.06)
    cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
    time.sleep(1.2)
    return True


cd3.lock('acquire', purpose='dialog probe3')
try:
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    print('pid', p.pid)
    time.sleep(8)
    d1 = dlgs()[0]
    shot(d1, 'dlg1')
    print('dlg1 hwnd=0x%x' % d1)
    click_btn(d1, 65)
    print('after No: dialogs=%r' % [(hex(h), cd3.rect(h)) for h in dlgs()])
    ds = dlgs()
    if not ds:
        print('NO second dialog')
    else:
        h2 = ds[0]
        shot(h2, 'dlg2')
        # try each candidate button position, note if hwnd changes / disappears
        for x in (18, 65, 112, 159, 206, 253):
            cur = dlgs()
            if not cur:
                print('  x=%d: all dialogs gone' % x)
                break
            h = cur[0]
            click_btn(h, x)
            now = dlgs()
            print('  x=%d -> %s' % (x, 'gone' if not now else
                                     'still 0x%x rect=%r' % (now[0], cd3.rect(now[0]))))
            if now and now[0] != h:
                shot(now[0], 'dlg_after_x%d' % x)
            if not now:
                break
        if dlgs():
            print('  trying Enter key')
            cd3.force_foreground(dlgs()[0])
            cd3.key_press(cd3.VK['enter'], 1.5)
            print('  after Enter dialogs=%r' % [hex(h) for h in dlgs()])
    time.sleep(1)
    print('windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)])
    elw = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    print('close rc=', cd3.close_clean(p, elw[0] if elw else None))
    p = None
finally:
    if p is not None and p.poll() is None:
        try:
            p.kill()
        except Exception:
            pass
    cd3.lock('release')

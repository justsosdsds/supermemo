# -*- coding: utf-8 -*-
"""Answer the old-statistics Question with NO, screenshot what comes next."""
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

name = sys.argv[1] if len(sys.argv) > 1 else 'T_DLG2'
coll = cd3.fresh_copy(name, r'C:\sm19probe\PRIS')
cdp = os.path.join(cd3.WORK, 'probe_' + name)
os.makedirs(cdp, exist_ok=True)
cd3.lock('acquire', purpose='dialog probe2')
try:
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    print('pid', p.pid)
    time.sleep(7)

    def dlgs():
        return [h for h in cd3.top_windows(p.pid)
                if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg',
                                  'TProgressBox', 'TPleaseDlg', 'TQuestions')]

    def shot(h, tag):
        r = cd3.rect(h)
        try:
            from PIL import ImageGrab
            ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(
                os.path.join(cdp, tag + '.png'))
            print('  shot %s.png rect=%s cls=%s' % (tag, r, cd3.cls(h)))
        except Exception as e:
            print('  shot failed', e)

    d = dlgs()[0]
    print('dlg1 cls=%s rect=%s' % (cd3.cls(d), cd3.rect(d)))
    shot(d, 'dlg1')
    tb = cd3.find_child(d, 'TToolBar')
    for x in range(0, 360, 12):
        print('    toolbar x=%d pixels at y=15' % x)
        break
    lp = ((15 & 0xFFFF) << 16) | (65 & 0xFFFF)
    cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
    time.sleep(0.05)
    cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
    time.sleep(0.05)
    cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
    time.sleep(1.5)
    print('after No: dialogs=%r windows=%r' % (
        [(cd3.cls(h), cd3.txt(h)[:50], cd3.rect(h)) for h in dlgs()],
        [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)]))
    ds = dlgs()
    if ds:
        d = ds[0]
        shot(d, 'dlg2')
        tb = cd3.find_child(d, 'TToolBar')
        print('dlg2 toolbar=%r' % (cd3.rect(tb) if tb else None))
        # try each button position, checking after each
        for x in (18, 65, 112, 159, 206, 253, 300, 347, 394, 441):
            lp = ((15 & 0xFFFF) << 16) | (x & 0xFFFF)
            cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
            time.sleep(0.05)
            cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
            time.sleep(0.05)
            cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
            time.sleep(0.8)
            now = dlgs()
            print('  click x=%d -> %s' % (x, 'gone' if not now else 'still %s %r' % (
                cd3.cls(now[0]), cd3.txt(now[0])[:30])))
            if not now:
                break
            if now[0] != d:
                shot(now[0], 'dlg3_%d' % x)
                d = now[0]
                tb = cd3.find_child(d, 'TToolBar')
    time.sleep(1)
    print('final windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)])
    elw = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    print('close rc=', cd3.close_clean(p, elw[0] if elw else None))
finally:
    cd3.lock('release')

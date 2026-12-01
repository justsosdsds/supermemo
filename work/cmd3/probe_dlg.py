# -*- coding: utf-8 -*-
"""Probe the startup dialogs: screenshot each, click toolbar buttons one by one,
log what remains.  usage: probe_dlg.py NAME [--src PRIS]"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

name = sys.argv[1] if len(sys.argv) > 1 else 'T_DLG'
src = r'C:\sm19probe\PRIS'
coll = cd3.fresh_copy(name, src)
print('copy ->', coll)
cdp = os.path.join(cd3.WORK, 'probe_' + name)
os.makedirs(cdp, exist_ok=True)

cd3.lock('acquire', purpose='dialog probe')
try:
    import subprocess
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    print('pid', p.pid)
    time.sleep(7)
    step = 0
    for _ in range(10):
        dlgs = [h for h in cd3.top_windows(p.pid)
                if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg')]
        if not dlgs:
            print('no more dialogs; windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40])
                                                   for h in cd3.top_windows(p.pid)])
            break
        d = dlgs[0]
        r = cd3.rect(d)
        tb = cd3.find_child(d, 'TToolBar')
        print('step %d: %s rect=%s toolbar=%r' % (step, cd3.cls(d), r,
                                                  cd3.rect(tb) if tb else None))
        shot = os.path.join(cdp, 'dlg%d.png' % step)
        try:
            from PIL import ImageGrab
            ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(shot)
            print('  shot', shot)
        except Exception as e:
            print('  shot failed', e)
        # click at a sequence of x offsets on the toolbar, y=15
        tb = cd3.find_child(d, 'TToolBar')
        if tb:
            for x in (18, 65, 112, 159, 206, 253, 300):
                lp = ((15 & 0xFFFF) << 16) | (x & 0xFFFF)
                cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
                time.sleep(0.05)
                cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
                time.sleep(0.05)
                cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
                time.sleep(0.5)
                still = [h for h in cd3.top_windows(p.pid)
                         if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg')]
                print('    click x=%d -> dialog %s' % (x, 'gone' if not still else 'still'))
                if not still:
                    break
            else:
                print('  no x worked; trying Enter')
                cd3.force_foreground(d)
                cd3.key_press(cd3.VK['enter'], 1.2)
        step += 1
        time.sleep(1.0)
    for h in cd3.top_windows(p.pid):
        print('win', cd3.cls(h), repr(cd3.txt(h)[:60]))
    # clean close
    elw = None
    for h in cd3.top_windows(p.pid):
        if cd3.cls(h) == 'TElWind':
            elw = h
    print('close rc=', cd3.close_clean(p, elw))
finally:
    cd3.lock('release')

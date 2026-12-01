# -*- coding: utf-8 -*-
"""Probe: what does the 'Error!' dialog at startup say?

Usage: python probe_err.py <copyname> <park:0|1> [keepkno:0|1]
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

name = sys.argv[1] if len(sys.argv) > 1 else 'R3A_ERR1'
park = (sys.argv[2] if len(sys.argv) > 2 else '1') == '1'
keepkno = (sys.argv[3] if len(sys.argv) > 3 else '1') == '1'

coll = drv.fresh_copy(name)
if not keepkno:
    k = coll + '.Kno'
    if os.path.exists(k):
        os.unlink(k)
        drv.log('removed %s' % k)
if park:
    drv.prep(coll, 8, reps=1, iv=1, af=3.92, fi=10)
    drv.log('parked')
else:
    drv.log('no prep')

p = elw = None
drv.lock('acquire')
try:
    import subprocess
    p = subprocess.Popen([drv.L.EXE, coll], cwd=r'C:\supermemo')
    drv.log('pid=%d' % p.pid)
    time.sleep(5.0)
    import ctypes
    import ctypes.wintypes as wt
    U = drv.L.user32
    EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)

    def pid_of(h):
        q = ctypes.c_ulong()
        U.GetWindowThreadProcessId(h, ctypes.byref(q))
        return q.value

    for round_ in range(8):
        dl = []
        basepid = p.pid

        def cb(h, _):
            if pid_of(h) == basepid and U.IsWindowVisible(h):
                dl.append(h)
            return True
        U.EnumWindows(EnumProc(cb), 0)
        drv.log('--- round %d windows: %r'
                % (round_, [(h, drv.L.cls(h), drv.L.txt(h)) for h in dl]))
        for h in dl:
            cl, tx = drv.L.cls(h), drv.L.txt(h)
            if cl in ('TMsgDialog', 'TMessageForm', 'TDialog'):
                kids = [(drv.L.cls(c), drv.L.txt(c)) for c in drv.L.all_kids(h)]
                drv.log('  dialog %r children: %r' % (tx[:60], kids))
                try:
                    shot = drv.L.shot(h, os.path.join(drv.HERE, '%s_dlg%d.png' % (name, round_)))
                    drv.log('  shot %s' % shot)
                except Exception as exc:
                    drv.log('  shot failed %r' % (exc,))
                drv.L.key_press(drv.L.VK['enter'], 1.0)
        time.sleep(1.5)
    elw = drv.L.wait_window(p.pid, 'TElWind', 10)
    drv.log('elw=%r title=%r' % (elw, drv.L.txt(elw) if elw else None))
finally:
    if p is not None and p.poll() is None:
        drv.close(p, elw, None)
    drv.lock('release')

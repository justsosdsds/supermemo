# -*- coding: utf-8 -*-
"""Probe: capture the 'Error!' dialog that appears when elements are parked.

Usage: python probe_shot.py <copyname> <mode>
  mode = parksub | park | nosub | none
"""
import ctypes
import ctypes.wintypes as wt
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

U = drv.L.user32
EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)


def pid_of(h):
    q = ctypes.c_ulong()
    U.GetWindowThreadProcessId(h, ctypes.byref(q))
    return q.value


def wins(pid):
    out = []

    def cb(h, _):
        if pid_of(h) == pid and U.IsWindowVisible(h):
            out.append(h)
        return True
    U.EnumWindows(EnumProc(cb), 0)
    return out


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'R3A_ERR3'
    mode = sys.argv[2] if len(sys.argv) > 2 else 'park'
    coll = drv.fresh_copy(name)
    if mode in ('park', 'parksub'):
        drv.prep(coll, 8, reps=1, iv=1, af=3.92, fi=10,
                 write_sub=(mode == 'parksub'))
        drv.log('prepped (write_sub=%r)' % (mode == 'parksub'))
    elif mode == 'nosub':
        for fn, vals in (('Outstanding.sub', [8]), ('OutstandingItems.sub', [8]),
                         ('OutstandingTopics.sub', [])):
            with open(os.path.join(coll, 'info', fn), 'wb') as f:
                f.write(b''.join(bytes([v & 0xFF, 0, 0, 0]) for v in vals))
        drv.log('sub files only')
    else:
        drv.log('no prep')

    p = None
    drv.lock('acquire')
    try:
        p = subprocess.Popen([drv.L.EXE, coll], cwd=r'C:\supermemo')
        drv.log('pid=%d' % p.pid)
        for i in range(5):
            time.sleep(2.0)
            ws = wins(p.pid)
            drv.log('round %d: %r' % (i, [(drv.L.cls(h), drv.L.txt(h)[:40]) for h in ws]))
            dl = [h for h in ws if drv.L.cls(h) in ('TMsgDialog', 'TMessageForm')]
            if dl:
                drv.L.force_foreground(dl[0])
                time.sleep(0.4)
                try:
                    drv.log('shot: %s' % drv.L.shot('%s_r%d' % (name, i)))
                except Exception as exc:
                    drv.log('shot failed: %r' % (exc,))
                break
    finally:
        if p is not None and p.poll() is None:
            drv.close(p, None, None)
        drv.lock('release')


main()

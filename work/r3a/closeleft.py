# -*- coding: utf-8 -*-
"""Close leftover sm19 processes that are running OUR experiment copies.

Only windows whose title names an R3A* copy are touched, so the user's own
sm19 session and other agents' sessions are never affected.
"""
import ctypes
import ctypes.wintypes as wt
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

U = drv.L.user32
EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)


def main():
    pat = sys.argv[1] if len(sys.argv) > 1 else 'R3A'
    targets = []

    def cb(h, _):
        if drv.L.cls(h) == 'TApplication' and pat in (drv.L.txt(h) or ''):
            targets.append(h)
        return True
    U.EnumWindows(EnumProc(cb), 0)
    drv.log('targets: %r' % ([(h, drv.L.txt(h)[:60]) for h in targets],))
    for h in targets:
        U.PostMessageW(h, 0x0010, 0, 0)
    end = time.time() + 40
    while time.time() < end:
        alive = [h for h in targets if U.IsWindow(h)]
        if not alive:
            drv.log('all closed')
            return
        for h in alive:
            p = U.GetWindowThreadProcessId(h, None)
            for d in drv.dialogs(p):
                drv.log('  prompt %r' % drv.L.txt(d)[:90])
                btns = drv.L.dialog_buttons(d)
                if btns:
                    drv.L.click_default_button(d)
                else:
                    U.PostMessageW(d, 0x0010, 0, 0)
        time.sleep(1.0)
    drv.log('still alive: %r' % ([h for h in targets if U.IsWindow(h)],))


main()

# -*- coding: utf-8 -*-
"""Move a window of the running instance (cls x y w h)."""
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D

if __name__ == '__main__':
    cls = sys.argv[1]
    x, y, w, h = (int(v) for v in sys.argv[2:6])
    st = D.load_state()
    wins = [z for z in D.enum_windows(st['pid']) if z['cls'] == cls]
    print('found', [(z['hwnd'], z['rect']) for z in wins])
    if not wins:
        raise SystemExit('no ' + cls)
    D.user32.SetWindowPos(wins[0]['hwnd'], D.w.HWND(-1), x, y, w, h, 0x0040)
    D.force_fg(wins[0]['hwnd'])
    time.sleep(1.0)
    D.screenshot('move_' + cls)

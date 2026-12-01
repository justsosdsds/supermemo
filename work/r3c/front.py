# -*- coding: utf-8 -*-
"""Bring a window of the running instance to front and screenshot it."""
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D

if __name__ == '__main__':
    cls = sys.argv[1]
    state = D.load_state()
    wins = [x for x in D.enum_windows(state['pid']) if x['cls'] == cls and x['vis']]
    if not wins:
        raise SystemExit('no visible ' + cls)
    w = wins[0]
    D.user32.ShowWindow(w['hwnd'], 5)
    D.force_fg(w['hwnd'])
    time.sleep(1.0)
    D.screenshot('front_' + cls)
    print(cls, w['rect'], w['title'][:60])

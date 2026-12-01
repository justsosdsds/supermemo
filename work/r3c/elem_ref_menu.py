# -*- coding: utf-8 -*-
"""Open ElementMenu > Reference submenu and dump each step as a screenshot."""
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D

MENU_X, MENU_Y = 1750, 748


def popups(pid):
    return [w for w in D.enum_windows(pid) if w['cls'] == '#32768']


def main():
    st = D.load_state()
    pid = st['pid']
    el = D.elwind(pid)
    D.force_fg(el['hwnd'])
    D.screenshot('em_00')
    D.click(MENU_X, MENU_Y, 'right')
    time.sleep(0.6)
    print('popups after rc:', [(p['rect']) for p in popups(pid)])
    D.screenshot('em_01_rc')
    for i in range(4):
        D.key(D.VK['down'])
        time.sleep(0.15)
    D.screenshot('em_02_4down')
    D.key(D.VK['right'])
    time.sleep(0.5)
    print('popups after right:', [(p['rect']) for p in popups(pid)])
    D.screenshot('em_03_right')


if __name__ == '__main__':
    main()

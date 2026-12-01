# -*- coding: utf-8 -*-
"""ElementMenu > Reference > Delete, with screenshots at each step."""
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D


def popups(pid):
    return [w for w in D.enum_windows(pid) if w['cls'] == '#32768']


def main():
    st = D.load_state()
    pid = st['pid']
    el = D.elwind(pid)
    D.force_fg(el['hwnd'])
    D.screenshot('del_00')
    D.click(1750, 748, 'right')          # Learn bar -> ElementMenu
    time.sleep(0.6)
    print('menu:', [p['rect'] for p in popups(pid)])
    for _ in range(4):
        D.key(D.VK['down'])
    D.key(D.VK['right'])
    time.sleep(0.4)
    D.screenshot('del_01_sub')
    for _ in range(3):                   # Link -> Edit -> Add -> Delete
        D.key(D.VK['down'])
    D.screenshot('del_02_delete')
    D.key(D.VK['return'])
    time.sleep(1.0)
    D.screenshot('del_03_after')
    for w in D.enum_windows(pid):
        if w['vis'] and w['cls'] in ('TInputDlg', 'TMsgDialog', 'TElDialog', 'TRegistryForm'):
            print('dialog:', w['cls'], w['title'][:70])
    print('title:', [x['title'][:70] for x in D.enum_windows(pid) if x['cls'] == 'TElWind'])


if __name__ == '__main__':
    main()

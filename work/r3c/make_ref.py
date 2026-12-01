# -*- coding: utf-8 -*-
"""Full driver: open component Reference > Edit, fill the memo, press OK.

usage: python make_ref.py "<reference text>"
"""
import ctypes
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D


def wait_popup(pid):
    for _ in range(20):
        if any(x['cls'] == '#32768' for x in D.enum_windows(pid)):
            return True
        time.sleep(0.1)
    return False


def run(text):
    st = D.load_state()
    pid = st['pid']
    el = D.elwind(pid)
    D.force_fg(el['hwnd'])
    r = el['rect']
    # 1) right click inside the HTML component
    D.click(r[0] + 300, r[1] + 200, 'right')
    if not wait_popup(pid):
        raise SystemExit('no popup')
    # 2) 11 downs to "Reference"
    for _ in range(11):
        D.key(D.VK['down'])
    D.key(D.VK['right'])          # open submenu
    time.sleep(0.3)
    for _ in range(9):            # lands on "Download"
        D.key(D.VK['down'])
    D.key(D.VK['up'])             # -> "Edit"
    time.sleep(0.2)
    D.key(D.VK['return'])
    # 3) wait for the dialog
    dlg = None
    for _ in range(40):
        time.sleep(0.25)
        cand = [x for x in D.enum_windows(pid) if x['vis'] and x['cls'] == 'TInputDlg']
        if cand:
            dlg = cand[0]
            break
    if not dlg:
        D.screenshot('make_ref_nodlg')
        raise SystemExit('no TInputDlg')
    print('dialog:', dlg['title'], dlg['rect'])
    memo = [c for c in D.enum_children(dlg['hwnd']) if c['cls'] == 'TMemo'][0]
    D.user32.SendMessageW(memo['hwnd'], 0x000C, 0, ctypes.c_wchar_p(text))
    time.sleep(0.4)
    D.screenshot('make_ref_typed')
    D.force_fg(dlg['hwnd'])
    tb = [c for c in D.enum_children(dlg['hwnd']) if c['cls'] == 'TToolBar'][0]
    R = tb['rect']
    D.click(R[0] + 12, R[1] + 12)     # OK
    time.sleep(1.5)
    D.screenshot('make_ref_done')
    for x in D.enum_windows(pid):
        if x['vis'] and x['cls'] in ('TInputDlg', 'TMsgDialog'):
            print('still up:', x['cls'], x['title'][:60])
    print('element window:', [x['title'][:80] for x in D.enum_windows(pid)
                              if x['cls'] == 'TElWind'])


if __name__ == '__main__':
    run(sys.argv[1])

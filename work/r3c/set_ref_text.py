# -*- coding: utf-8 -*-
"""Type the reference text into the open 'Editing references' TMemo and press OK."""
import ctypes
import ctypes.wintypes as w
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D

TEXT = ('Title: TITLE-ONE\r\n'
        'Author: AUTHOR-ONE\r\n'
        'Date: DATE-ONE\r\n'
        'Source: SOURCE-ONE\r\n'
        'E-mail: EMAIL-ONE\r\n'
        'Link: LINK-ONE\r\n'
        'Comment: COMMENT-ONE\r\n')

if __name__ == '__main__':
    dlg = None
    for x in D.enum_windows():
        if x['cls'] == 'TInputDlg' and x['vis']:
            dlg = x
            break
    if not dlg:
        raise SystemExit('no TInputDlg')
    memo = None
    for c in D.enum_children(dlg['hwnd']):
        if c['cls'] == 'TMemo':
            memo = c
            break
    print('memo', memo['hwnd'] if memo else None)
    D.user32.SendMessageW(memo['hwnd'], 0x000C, 0, ctypes.c_wchar_p(TEXT))
    time.sleep(0.5)
    D.force_fg(dlg['hwnd'])
    D.screenshot('ref_typed')
    # OK is the first toolbutton of the dialog toolbar
    tb = [c for c in D.enum_children(dlg['hwnd']) if c['cls'] == 'TToolBar']
    r = tb[0]['rect']
    print('toolbar', r)
    D.click(r[0] + 12, r[1] + 12)          # OK
    time.sleep(1.5)
    D.screenshot('ref_after_ok')
    for x in D.enum_windows():
        if x['vis'] and x['cls'] in ('TInputDlg', 'TMsgDialog', 'TElDialog'):
            print('dialog still up:', x['cls'], x['title'][:60])

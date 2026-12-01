# -*- coding: utf-8 -*-
"""Probe: how does the rebuilt app open its menu bar?  Alt+F via keybd_event."""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import time

from PIL import ImageGrab

user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
WORK = r'F:\Projects\逆向\sm19src'
EXE = os.path.join(WORK, 'sm19.exe')
SHOT = os.path.join(WORK, 'shots')
COLL = os.path.join(WORK, 'work', 'coll', 'EXTEST_MENU')

VK_MENU = 0x12
KEYUP = 0x0002


def wins(pid=None):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(h, t, 512)
        p = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        out.append((h, b.value, t.value, p.value, bool(user32.IsWindowVisible(h))))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return [x for x in out if pid is None or x[3] == pid]


def force_fg(h):
    fg = user32.GetForegroundWindow()
    tf = user32.GetWindowThreadProcessId(fg, None)
    tid = kernel32.GetCurrentThreadId()
    user32.AttachThreadInput(tid, tf, True)
    user32.SetForegroundWindow(h)
    user32.BringWindowToTop(h)
    user32.AttachThreadInput(tid, tf, False)
    time.sleep(0.3)


def alt_key(ch):
    user32.keybd_event(VK_MENU, 0, 0, 0)
    time.sleep(0.05)
    user32.keybd_event(ord(ch), 0, 0, 0)
    time.sleep(0.05)
    user32.keybd_event(ord(ch), 0, KEYUP, 0)
    time.sleep(0.05)
    user32.keybd_event(VK_MENU, 0, KEYUP, 0)


def main():
    p = subprocess.Popen([EXE, '--mainmenu=1', '--open=' + COLL], cwd=WORK)
    print('pid', p.pid)
    h = None
    for _ in range(100):
        for x in wins(p.pid):
            if x[4] and x[1] == 'Window' and x[2].startswith('SuperMemo 19 - main'):
                h = x[0]
                break
        if h:
            break
        time.sleep(0.3)
    print('hwnd', h)
    user32.SetWindowPos(h, w.HWND(-1), 20, 20, 1000, 600, 0x0040)
    force_fg(h)
    print('foreground now:', [x[2] for x in wins() if x[0] == user32.GetForegroundWindow()])

    # attempt 1: WM_SYSCOMMAND/SC_KEYMENU
    user32.PostMessageW(h, 0x0112, 0xF100, ord('F'))
    time.sleep(0.8)
    print('after SC_KEYMENU popups:', [x[:4] for x in wins() if x[1] == '#32768'])

    # attempt 2: real Alt+F keystroke
    alt_key('F')
    time.sleep(1.0)
    pops = [x for x in wins() if x[1] == '#32768']
    print('after Alt+F popups:', [x[:4] for x in pops])
    for x in wins(p.pid):
        print('  my win:', x[1], repr(x[2]), 'vis=', x[4])

    img = ImageGrab.grab(all_screens=True)
    img.crop((20, 20, 1250, 900)).save(os.path.join(SHOT, '_probe_menu.png'))
    print('probe saved')

    user32.PostMessageW(h, 0x0100, 0x1B, 0)
    user32.PostMessageW(h, 0x0101, 0x1B, 0)
    time.sleep(0.4)
    p.terminate()
    time.sleep(0.8)
    if p.poll() is None:
        p.kill()
    print('done')


main()

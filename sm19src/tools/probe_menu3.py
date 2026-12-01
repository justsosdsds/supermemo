# -*- coding: utf-8 -*-
"""Probe 3: open the menu bar the way a user does — a real mouse click on it."""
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
MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP = 0x0002, 0x0004


def wins(pid=None):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(h, t, 512)
        p = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        r = w.RECT()
        user32.GetWindowRect(h, ctypes.byref(r))
        out.append((h, b.value, t.value, p.value, bool(user32.IsWindowVisible(h)),
                    (r.left, r.top, r.right, r.bottom)))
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


def click(x, y):
    user32.SetCursorPos(int(x), int(y))
    time.sleep(0.25)
    user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
    time.sleep(0.08)
    user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)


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
user32.SetWindowPos(h, w.HWND(-1), 20, 20, 1000, 600, 0x0040)
force_fg(h)
time.sleep(0.8)
before = user32.GetCursorPos(ctypes.byref(w.POINT()))
print('window rect', [x for x in wins(p.pid) if x[0] == h][0][5])

click(41, 56)                      # the "File" label
time.sleep(1.0)
pops = [x for x in wins() if x[1] == '#32768']
print('popups after click:', [x[:2] + (x[5],) for x in pops])
ImageGrab.grab(all_screens=True).crop((14, 14, 1250, 940)).save(os.path.join(SHOT, '_probe_click_F.png'))
print('saved')
user32.keybd_event(0x1B, 0, 0, 0)
user32.keybd_event(0x1B, 0, 2, 0)
time.sleep(0.4)
p.terminate()
time.sleep(0.8)
if p.poll() is None:
    p.kill()
print('done')

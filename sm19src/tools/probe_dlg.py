# -*- coding: utf-8 -*-
"""Probe 4: what is inside the Open-collection dialog, so the path can be typed
into the right control (WM_SETTEXT works for Unicode paths)."""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import time

user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
WORK = r'F:\Projects\逆向\sm19src'
EXE = os.path.join(WORK, 'sm19.exe')
MENU_X, MENU_Y = 36, 56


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


def kids(h):
    out = []

    def cb(c, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(c, t, 512)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, t.value, bool(user32.IsWindowVisible(c)),
                    (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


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
    time.sleep(0.2)
    user32.mouse_event(0x0002, 0, 0, 0, 0)
    time.sleep(0.08)
    user32.mouse_event(0x0004, 0, 0, 0, 0)


p = subprocess.Popen([EXE, '--mainmenu=1'], cwd=WORK)
print('pid', p.pid)
h = None
for _ in range(120):
    for x in wins(p.pid):
        if x[4] and x[1] == 'Window' and x[2].startswith('SuperMemo 19 - main'):
            h = x[0]
            break
    if h:
        break
    time.sleep(0.25)
user32.SetWindowPos(h, w.HWND(-1), 20, 20, 1000, 600, 0x0040)
force_fg(h)
time.sleep(0.8)
click(MENU_X, MENU_Y)
time.sleep(0.6)
user32.keybd_event(0x4F, 0, 0, 0)     # 'o' -> Open collection
user32.keybd_event(0x4F, 0, 2, 0)
time.sleep(0.3)
user32.keybd_event(0x0D, 0, 0, 0)
user32.keybd_event(0x0D, 0, 2, 0)
time.sleep(3.0)
dlg = [x for x in wins(p.pid) if x[1] == '#32770' and 'pen collection' in x[2]]
print('dialog:', dlg)
if dlg:
    for c in kids(dlg[0][0]):
        if c[3]:
            print('  child', c[1], repr(c[2])[:40], c[4])
user32.PostMessageW(dlg[0][0] if dlg else h, 0x0010, 0, 0)
time.sleep(0.5)
p.terminate()
time.sleep(0.8)
if p.poll() is None:
    p.kill()
print('done')

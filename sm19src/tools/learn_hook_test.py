"""Prove the sm19.exe startup hook: --learn=<collection> opens uLearnForm inside the
real rebuilt binary, the form drives a full review, and closing it leaves the
application running (the element window is still there).

usage: python learn_hook_test.py <copy-dir>
"""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import sys
import time

user32 = ctypes.WinDLL('user32', use_last_error=True)
SHOTDIR = r'F:\Projects\逆向\sm19src\shots'
HERE = os.path.dirname(os.path.abspath(__file__))
EXE = os.path.join(os.path.dirname(HERE), 'sm19.exe')
WM_CLOSE = 0x0010
BM_CLICK = 0x00F5


def wins(pid):
    out = []

    def cb(h, _):
        if user32.IsWindowVisible(h):
            p = ctypes.c_ulong()
            user32.GetWindowThreadProcessId(h, ctypes.byref(p))
            if p.value == pid:
                b = ctypes.create_unicode_buffer(256)
                user32.GetClassNameW(h, b, 256)
                t = ctypes.create_unicode_buffer(1024)
                user32.GetWindowTextW(h, t, 1024)
                out.append((h, b.value, t.value))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def kids(h):
    out = []

    def cb(c, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(c, t, 512)
        out.append((c, b.value, t.value))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def title(h):
    t = ctypes.create_unicode_buffer(1024)
    user32.GetWindowTextW(h, t, 1024)
    return t.value


def click(hwnd, prefix):
    for c, cl, text in kids(hwnd):
        if text.strip().lower().startswith(prefix.lower()):
            user32.PostMessageW(c, BM_CLICK, 0, 0)
            print('clicked', repr(text))
            return True
    print('button not found:', prefix)
    return False


def main():
    coll = os.path.abspath(sys.argv[1])
    p = subprocess.Popen([EXE, '--learn=' + coll, '--learn-new=0'],
                         cwd=os.path.dirname(EXE))
    print('sm19 pid', p.pid)

    lf = None
    for _ in range(80):
        time.sleep(0.5)
        if p.poll() is not None:
            print('sm19 exited early, code', p.returncode)
            return 1
        for h, cl, t in wins(p.pid):
            if t.startswith('Learn - '):
                lf = (h, t)
                break
        if lf:
            break
    if not lf:
        print('no Learn - window; windows:', [(c, t) for _, c, t in wins(p.pid)])
        p.terminate()
        return 1

    hwnd = lf[0]
    print('learn window:', repr(lf[1]))
    print('buttons:', [t for _, c, t in kids(hwnd) if c.lower() == 'button'])
    time.sleep(1.0)
    click(hwnd, 'Show Answer')
    time.sleep(0.8)
    click(hwnd, 'Good')
    time.sleep(1.0)
    print('title after grade:', repr(title(hwnd)))

    out = os.path.join(SHOTDIR, 'learn_10_sm19_hook.png')
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', os.path.join(HERE, 'shot_win.ps1'),
                        '-TargetPid', str(p.pid), '-Out', out,
                        '-TitleMatch', 'Learn - '],
                       capture_output=True, text=True)
    print('shot_win:', (r.stdout or '').strip())

    # closing the Learn window must not kill the application
    user32.PostMessageW(hwnd, WM_CLOSE, 0, 0)
    time.sleep(2.0)
    others = [(c, t) for _, c, t in wins(p.pid)]
    print('windows after closing Learn:', others)
    alive = p.poll() is None
    print('sm19 still running after closing the Learn window:', alive)

    p.terminate()
    time.sleep(1.5)
    if p.poll() is None:
        p.kill()
    print('closed sm19 pid', p.pid)
    return 0 if alive else 2


if __name__ == '__main__':
    sys.exit(main())

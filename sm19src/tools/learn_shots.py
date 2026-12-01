"""Learn form evidence shots.

Launches tools/learnobj/learnui.exe (uLearnForm as a standalone window), finds the
TLearnForm window by class, crops it out of a full-screen grab, and drives the
buttons (BM_CLICK on the real Win32 button handles) to capture:

    learn_01_question.png   question face only, "Show Answer" visible
    learn_02_answer.png     answer face revealed
    learn_03_next_card.png  after a Good grade, next card
    learn_04_finished.png    session summary page

usage: python learn_shots.py <collection-dir> [exe-path]
"""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import sys
import time

from PIL import Image

user32 = ctypes.WinDLL('user32', use_last_error=True)
SHOTDIR = r'F:\Projects\逆向\sm19src\shots'
GRAB = os.path.join(SHOTDIR, '_grab.png')
GRAB_PS = (
    "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;"
    "$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;"
    "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height;"
    "$g=[System.Drawing.Graphics]::FromImage($bmp);"
    "$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);"
    "$bmp.Save('" + GRAB + "',[System.Drawing.Imaging.ImageFormat]::Png)"
)
BM_CLICK = 0x00F5


def wins():
    out = []

    def cb(h, _):
        if user32.IsWindowVisible(h):
            b = ctypes.create_unicode_buffer(256)
            user32.GetClassNameW(h, b, 256)
            t = ctypes.create_unicode_buffer(512)
            user32.GetWindowTextW(h, t, 512)
            pid = ctypes.c_ulong()
            user32.GetWindowThreadProcessId(h, ctypes.byref(pid))
            out.append((h, b.value, t.value, pid.value))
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
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, t.value, (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def rect_of(h):
    r = w.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return (r.left, r.top, r.right, r.bottom)


def grab(hwnd):
    """PrintWindow-based grab: immune to another process' dialog on top."""
    out = os.path.join(SHOTDIR, '_learn_win.png')
    subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                    '-File', os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                         'shot_win.ps1'),
                    '-TargetPid', str(pid_of(hwnd)), '-Out', out],
                   check=False, capture_output=True, text=True)
    return Image.open(out).convert('RGB')


def pid_of(hwnd):
    p = ctypes.c_ulong()
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(p))
    return p.value


def title(h):
    t = ctypes.create_unicode_buffer(512)
    user32.GetWindowTextW(h, t, 512)
    return t.value


def save_shot(hwnd, name):
    im = grab(hwnd)
    p = os.path.join(SHOTDIR, name)
    im.save(p)
    print('saved', name, im.size)
    return p


def find_button(form_hwnd, prefix):
    for h, cl, text, rc in kids(form_hwnd):
        if text.strip().lower().startswith(prefix.lower()):
            return h, text
    return None, None


def click(form_hwnd, prefix):
    h, text = find_button(form_hwnd, prefix)
    if not h:
        print('button not found:', prefix)
        return False
    user32.PostMessageW(h, BM_CLICK, 0, 0)
    print('clicked', repr(text))
    return True


def main():
    coll = os.path.abspath(sys.argv[1])
    exe = (sys.argv[2] if len(sys.argv) > 2 else
           r'F:\Projects\逆向\sm19src\tools\learnobj\learnui.exe')
    os.makedirs(SHOTDIR, exist_ok=True)

    p = subprocess.Popen([exe, '--collection=' + coll, '--new=1'],
                         cwd=os.path.dirname(exe))
    print('pid', p.pid)

    form = None
    for _ in range(80):
        time.sleep(0.25)
        if p.poll() is not None:
            print('process exited early, code', p.returncode)
            return 1
        mine = [x for x in wins() if x[3] == p.pid]
        for x in mine:
            # LCL/win32 registers every form under the generic class "Window",
            # so the title prefix is the reliable marker here.
            if x[2].startswith('Learn - '):
                form = x
                break
        if form:
            break
    if not form:
        print('no TLearnForm window; windows seen:',
              [(x[1], x[2]) for x in wins() if x[3] == p.pid])
        p.terminate()
        return 1

    hwnd = form[0]
    user32.SetForegroundWindow(hwnd)
    # park the cursor far away so no OS tooltip lands inside the grabbed rect
    user32.SetCursorPos(4, 4)
    time.sleep(1.2)
    print('title:', title(hwnd))
    print('children:', [(c, t) for _, c, t, _ in kids(hwnd)])

    save_shot(hwnd, 'learn_01_question.png')

    if not click(hwnd, 'Show Answer'):
        print('cannot drive the form')
    time.sleep(1.0)
    save_shot(hwnd, 'learn_02_answer.png')

    click(hwnd, 'Good')
    time.sleep(1.2)
    print('title after grade:', title(hwnd))
    save_shot(hwnd, 'learn_03_next_card.png')

    # walk the rest of the queue: Show Answer / Good until the session finishes
    for _ in range(20):
        t = title(hwnd)
        if 'finished' in t:
            break
        if not click(hwnd, 'Show Answer'):
            break
        time.sleep(0.5)
        if not click(hwnd, 'Good'):
            break
        time.sleep(0.9)
    time.sleep(1.0)
    print('final title:', title(hwnd))
    save_shot(hwnd, 'learn_04_finished.png')

    time.sleep(0.3)
    user32.PostMessageW(hwnd, 0x0010, 0, 0)          # WM_CLOSE
    for _ in range(20):
        time.sleep(0.3)
        if p.poll() is not None:
            break
    if p.poll() is None:
        p.terminate()
        time.sleep(1.0)
    if p.poll() is None:
        p.kill()
    print('closed; exit', p.poll())
    return 0


if __name__ == '__main__':
    sys.exit(main())

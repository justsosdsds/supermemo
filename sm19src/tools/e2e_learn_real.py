"""End-to-end: the REAL rebuilt sm19.exe grades an Item through the element
window's LearnPanel (smelwindlearn.LearnGrade), and we check the log + the
bytes on disk afterwards.

The grade buttons are LCL TBitBtns with captions, so they can be found by
window text and clicked with a posted mouse message.

usage: python tools/e2e_learn_real.py [copy-name]
"""
import ctypes
import ctypes.wintypes as w
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.path.join(ROOT, 'sm19.exe')
WORK = os.path.join(ROOT, 'work', 'learnreal')

user32 = ctypes.WinDLL('user32', use_last_error=True)
WM_CLOSE = 0x0010
WM_LBUTTONDOWN = 0x0201
WM_LBUTTONUP = 0x0202
MK_LBUTTON = 0x0001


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
                r = w.RECT()
                user32.GetWindowRect(h, ctypes.byref(r))
                out.append((h, b.value, t.value, (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def kids(h):
    out = []

    def cb(c, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, b, 256)
        t = ctypes.create_unicode_buffer(1024)
        user32.GetWindowTextW(c, t, 1024)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, t.value, (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def click(hwnd, x=10, y=10):
    lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    user32.PostMessageW(hwnd, WM_LBUTTONDOWN, MK_LBUTTON, lp)
    time.sleep(0.08)
    user32.PostMessageW(hwnd, WM_LBUTTONUP, 0, lp)


def find_child(hwnd, text):
    for c, cl, t, r in kids(hwnd):
        if t.strip().lower() == text.lower():
            return (c, cl, t, r)
    return None


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'E2E'
    dst = os.path.join(WORK, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(os.path.join(WORK, 'PRISTINE'), dst)
    print('copy =', dst)

    log = os.path.join(ROOT, 'sm19learn.log')
    if os.path.exists(log):
        os.remove(log)

    p = subprocess.Popen([EXE, '--open=' + dst, '--slot=4', '--eltop=1',
                          '--elpos=80,80', '--elclick=MILearnBranch',
                          '--elclick-delay=800'], cwd=ROOT)
    print('sm19 pid', p.pid)

    el = None
    for _ in range(60):
        time.sleep(0.5)
        if p.poll() is not None:
            print('exited early, code', p.returncode)
            return 1
        els = [x for x in wins(p.pid) if x[2].startswith('Element Window -')]
        if els:
            el = els[0]
            break
    if not el:
        print('no TElWind; windows:', [(c, t) for _, c, t, _ in wins(p.pid)])
        p.terminate()
        return 1
    hwnd = el[0]
    print('element window:', repr(el[2]), el[3])

    # 元素窗口里所有带文字的按钮（学习面板相关）
    btns = [(cl, t) for _, cl, t, _ in kids(hwnd) if t.strip()]
    print('texted children:', btns)

    time.sleep(2.0)
    after_learn = [(cl, t) for _, cl, t, _ in kids(hwnd) if t.strip()]
    print('after --elclick=MILearnBranch:', after_learn)

    # LCL 的 TBitBtn 窗口类名是 'Button'，矩形里没有文字；GradePanel 里 5 个
    # 80x48 的按钮按 Left=0/80/160/240/320 排开 => 最左边那个是 Great。
    cand = [(c, cl, t, r) for c, cl, t, r in kids(hwnd) if cl == 'Button'
            and 70 <= (r[2] - r[0]) <= 90 and 40 <= (r[3] - r[1]) <= 56]
    print('grade-button candidates:', [(r, (r[2] - r[0]), (r[3] - r[1])) for _, _, _, r in cand])
    if not cand:
        print('!! no 80x48 button found')
        p.terminate()
        return 1
    cand.sort(key=lambda x: (x[3][1], x[3][0]))
    great = cand[0]
    print('clicking the leftmost 80x48 button (Great), rect', great[3])
    click(great[0], 40, 24)
    time.sleep(1.5)

    print('title after grade:', repr([x[2] for x in wins(p.pid) if x[0] == hwnd]))
    user32.PostMessageW(hwnd, WM_CLOSE, 0, 0)
    time.sleep(2.0)
    alive = p.poll() is None
    print('still running after WM_CLOSE:', alive)
    if alive:
        p.terminate()
        time.sleep(1.0)
        if p.poll() is None:
            p.kill()

    print()
    print('--- sm19learn.log (tail) ---')
    if os.path.exists(log):
        lines = open(log, encoding='utf-8', errors='replace').read().splitlines()
        for ln in lines[-28:]:
            print(' ', ln)
    else:
        print('  (no log)')
    return 0


if __name__ == '__main__':
    sys.exit(main())

"""Screenshot the element-window learn panel on the Element that our real
algorithm just graded (IntervalLabel / RepsLabel / NextRepLabel / SLabel /
RLabel must all follow the real record fields).

To keep the panel on the graded element we make every other Item not due
(+16 interval = 365), so the session queue is exactly [slot].

usage: python tools/shot_learn_real2.py [slot] [out.png]
"""
import ctypes
import ctypes.wintypes as w
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.path.join(ROOT, 'sm19.exe')
WORK = os.path.join(ROOT, 'work', 'learnreal')
user32 = ctypes.WinDLL('user32', use_last_error=True)
WM_LBUTTONDOWN, WM_LBUTTONUP, MK_LBUTTON = 0x0201, 0x0202, 0x0001


def wins(pid):
    out = []

    def cb(h, _):
        if user32.IsWindowVisible(h):
            p = ctypes.c_ulong()
            user32.GetWindowThreadProcessId(h, ctypes.byref(p))
            if p.value == pid:
                t = ctypes.create_unicode_buffer(1024)
                user32.GetWindowTextW(h, t, 1024)
                out.append((h, t.value))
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


def click(hwnd, x=40, y=24):
    lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    user32.PostMessageW(hwnd, WM_LBUTTONDOWN, MK_LBUTTON, lp)
    time.sleep(0.08)
    user32.PostMessageW(hwnd, WM_LBUTTONUP, 0, lp)


def main():
    slot = int(sys.argv[1]) if len(sys.argv) > 1 else 4
    out = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else
                          os.path.join(ROOT, 'shots', 'learn_real_graded.png'))
    dst = os.path.join(WORK, 'SHOT2')
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(os.path.join(WORK, 'PRISTINE'), dst)

    # 其它 Item 设成不在今天到期（+16 = 365），让队列只剩目标槽位
    ei = os.path.join(dst, 'info', 'ElementInfo.dat')
    data = bytearray(open(ei, 'rb').read())
    n = len(data) // 118
    for i in range(n):
        off = i * 118
        if data[off] != 1:                       # 只动 Item
            continue
        if struct.unpack_from('<i', data, off + 2)[0] == -1:
            continue
        if i + 1 == slot:
            continue
        struct.pack_into('<H', data, off + 16, 365)
    open(ei, 'wb').write(bytes(data))
    print('patched other Items to interval 365 in', dst)

    p = subprocess.Popen([EXE, '--open=' + dst, '--slot=%d' % slot, '--eltop=1',
                          '--elpos=120,120', '--elclick=MILearnBranch',
                          '--elclick-delay=700'], cwd=ROOT)
    print('pid', p.pid)
    target = None
    for _ in range(40):
        time.sleep(0.5)
        if p.poll() is not None:
            print('exited early', p.returncode)
            return 1
        els = [x for x in wins(p.pid) if x[1].startswith('Element Window -')]
        if els:
            target = els[0]
            break
    if not target:
        print('no element window')
        p.terminate()
        return 1
    print('window:', repr(target[1]))
    time.sleep(1.5)

    btns = [(c, r) for c, cl, t, r in kids(target[0]) if cl == 'Button'
            and 70 <= (r[2] - r[0]) <= 90 and 40 <= (r[3] - r[1]) <= 56]
    btns.sort(key=lambda x: (x[1][1], x[1][0]))
    print('grade buttons:', [r for _, r in btns])
    if btns:
        print('clicking Great', btns[0][1])
        click(btns[0][0])
        time.sleep(1.5)

    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', os.path.join(HERE, 'shot_win.ps1'),
                        '-TargetPid', str(p.pid), '-Out', out,
                        '-TitleMatch', target[1][:30]],
                       capture_output=True, text=True)
    print('shot_win:', (r.stdout or '').strip(), (r.stderr or '').strip()[:200])
    print('exists:', os.path.exists(out), out)
    p.terminate()
    time.sleep(1.0)
    if p.poll() is None:
        p.kill()
    log = os.path.join(ROOT, 'sm19learn.log')
    if os.path.exists(log):
        print('--- log tail ---')
        for ln in open(log, encoding='utf-8', errors='replace').read().splitlines()[-10:]:
            print(' ', ln)
    return 0


if __name__ == '__main__':
    sys.exit(main())

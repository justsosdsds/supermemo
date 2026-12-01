"""Screenshot the rebuilt sm19.exe element window with the learn panel open on
an element that our real-algorithm grade just wrote (evidence for task item 4:
IntervalLabel / RepsLabel / NextRepLabel follow the real record fields).

usage: python tools/shot_learn_real.py <copy-dir> <slot> <out.png>
"""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.path.join(ROOT, 'sm19.exe')
user32 = ctypes.WinDLL('user32', use_last_error=True)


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


def main():
    coll = os.path.abspath(sys.argv[1])
    slot = sys.argv[2] if len(sys.argv) > 2 else '4'
    out = os.path.abspath(sys.argv[3] if len(sys.argv) > 3 else
                          os.path.join(ROOT, 'shots', 'learn_real_panel.png'))
    p = subprocess.Popen([EXE, '--open=' + coll, '--slot=' + slot, '--eltop=1',
                          '--elpos=120,120', '--elclick=MILearnBranch',
                          '--elclick-delay=600'], cwd=ROOT)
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
    time.sleep(2.5)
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
    return 0


if __name__ == '__main__':
    sys.exit(main())

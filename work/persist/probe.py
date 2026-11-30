"""Inspect the live EX_PERSIST instance: progress box children, find dialog, z-order."""
import ctypes, ctypes.wintypes as w, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

OUT = os.path.dirname(os.path.abspath(__file__))


def kids(hwnd):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        G.user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(512)
        G.user32.GetWindowTextW(h, t, 512)
        r = w.RECT()
        G.user32.GetWindowRect(h, ctypes.byref(r))
        pid = w.DWORD()
        G.user32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        out.append((hex(h), b.value, (r.left, r.top, r.right - r.left, r.bottom - r.top), t.value))
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def main():
    target = int(sys.argv[1], 16) if len(sys.argv) > 1 else None
    for x in G.wins():
        if x['cls'] not in ('TProgressBox', 'TMyFindDlg', 'TElWind', 'TApplication', 'TContents'):
            continue
        print('WIN %-12s %-9s pid=%d rect=%s title=%r' % (x['cls'], hex(x['hwnd']), x['pid'], x['rect'], x['title']))
        if target is None or x['hwnd'] == target:
            for k in kids(x['hwnd']):
                print('    kid %-25s %-9s rect=%s text=%r' % (k[1], k[0], k[2], k[3]))
    fg = G.user32.GetForegroundWindow()
    print('foreground:', hex(fg))
    G.shot(os.path.join(OUT, 'c00_probe.png'))
    return 0


if __name__ == '__main__':
    sys.exit(main())

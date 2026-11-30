"""Read-point verification: patch a component group's params on a copy, open the
collection, capture the element window with PrintWindow (z-order immune), then
optionally post Alt+F7 and capture again.

usage: rp_verify.py NAME GROUPHEX START LEN COMP SCROLL [keys...]
       rp_verify.py NAME none
"""
import ctypes, ctypes.wintypes as w, os, shutil, struct, subprocess, sys, time

sys.path.insert(0, r'F:\Projects\逆向\tools')
sys.path.insert(0, r'F:\Projects\逆向\work')
import smwrite
import rp_cap

user32 = ctypes.WinDLL('user32', use_last_error=True)
EXE = r'C:\supermemo\sm19.exe'
BASE = r'C:\supermemo\systems\EXTEST_base'
ROOT = r'F:\Projects\逆向\_tmp\rp2'
WORK = r'F:\Projects\逆向\work'


def cls(h):
    b = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(h, b, 256)
    return b.value


def txt(h):
    b = ctypes.create_unicode_buffer(512)
    user32.GetWindowTextW(h, b, 512)
    return b.value


def top_windows(pid):
    out = []

    def cb(h, _):
        p = w.DWORD()
        user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        if p.value == pid:
            out.append(h)
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def post_key(hwnd, keys, VK=dict(ctrl=0x11, shift=0x10, alt=0x12, f7=0x76, enter=0x0D)):
    mods = [k for k in keys if k in ('ctrl', 'shift', 'alt')]
    base = [k for k in keys if k not in ('ctrl', 'shift', 'alt')]
    for m in mods:
        user32.PostMessageW(hwnd, 0x100, VK[m], 1)
    for k in base:
        user32.PostMessageW(hwnd, 0x100, VK[k], 0x00010001)
        time.sleep(0.06)
        user32.PostMessageW(hwnd, 0x101, VK[k], 0xC0010001)
    for m in reversed(mods):
        user32.PostMessageW(hwnd, 0x101, VK[m], 0xC0000001)
    time.sleep(0.4)


def params(coll, gp):
    data = open(os.path.join(coll, 'info', 'compon.dat'), 'rb').read()
    for b in smwrite.component_blocks(data):
        if b['pos'] != gp:
            continue
        c = b['reserved'][23:]
        if len(c) < 16:
            return 'short'
        return ('Scaled=%d Start=%d Len=%d Comp=%d unk=%s ScrollTop=%d'
                % (c[0], struct.unpack_from('<i', c, 1)[0], struct.unpack_from('<H', c, 5)[0],
                   c[7], c[8:12].hex(), struct.unpack_from('<i', c, 12)[0]))
    return 'group missing'


def main():
    name = sys.argv[1]
    coll = os.path.join(ROOT, name)
    if os.path.exists(coll):
        shutil.rmtree(coll)
    shutil.copytree(BASE, coll)
    if os.path.exists(coll + '.Kno'):
        os.unlink(coll + '.Kno')

    gp = None
    if sys.argv[2] != 'none':
        gp = int(sys.argv[2], 16)
        start, length, compn = (int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]))
        scroll = int(sys.argv[6]) if len(sys.argv) > 6 and sys.argv[6].isdigit() else 0
        cpath = os.path.join(coll, 'info', 'compon.dat')
        data = bytearray(open(cpath, 'rb').read())
        g = [b for b in smwrite.component_blocks(data) if b['pos'] == gp][0]
        rs = g['pos'] + 11
        data[rs + 23] = 1
        struct.pack_into('<i', data, rs + 24, start)
        struct.pack_into('<H', data, rs + 28, length)
        data[rs + 30] = compn
        struct.pack_into('<i', data, rs + 31, 0)
        struct.pack_into('<i', data, rs + 35, scroll)
        open(cpath, 'wb').write(bytes(data))
        print('patched %#x -> %s' % (gp, bytes(data[rs:rs + 43]).hex()))

    p = subprocess.Popen([EXE, coll], cwd=r'C:\supermemo')
    print('pid', p.pid)
    time.sleep(8)
    for _ in range(6):
        dlg = [h for h in top_windows(p.pid) if cls(h) == 'TMsgDialog' and user32.IsWindowVisible(h)]
        if not dlg:
            break
        post_key(dlg[0], ['enter'])
        time.sleep(1.5)

    elw = [h for h in top_windows(p.pid) if cls(h) == 'TElWind'][0]
    user32.ShowWindow(elw, 9)
    user32.SetWindowPos(elw, -1, 20, 20, 1350, 880, 0x0040)
    time.sleep(1.5)
    rp_cap.capture(elw, os.path.join(WORK, 'rpv_%s_open.png' % name))
    print('captured open')

    keys = [a for a in sys.argv[7:] if '+' in a]
    for i, k in enumerate(keys):
        post_key(elw, k.split('+'))
        time.sleep(1.5)
        rp_cap.capture(elw, os.path.join(WORK, 'rpv_%s_%d_%s.png' % (name, i, k.replace('+', '_'))))
        print('captured after', k)

    for h in top_windows(p.pid):
        if cls(h) == 'TSMMain':
            user32.PostMessageW(h, 0x0010, 0, 0)
    try:
        p.wait(timeout=45)
    except subprocess.TimeoutExpired:
        p.terminate()
    if gp:
        print('params after =', params(coll, gp))


if __name__ == '__main__':
    main()

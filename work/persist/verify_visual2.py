"""Visual verification: open the final EX_PERSIST and screenshot elements 2, 3, 4."""
import ctypes, ctypes.wintypes as w, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

COLL = sys.argv[1] if len(sys.argv) > 1 else r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'verify_visual2.log'), 'w', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


def kids(hwnd):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        G.user32.GetClassNameW(h, b, 256)
        r = w.RECT()
        G.user32.GetWindowRect(h, ctypes.byref(r))
        out.append((h, b.value, (r.left, r.top, r.right - r.left, r.bottom - r.top)))
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def texts(hwnd):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(1024)
        G.user32.GetWindowTextW(h, b, 1024)
        if b.value.strip():
            out.append(b.value.strip())
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def dismiss(p, budget=40):
    deadline = time.time() + budget
    while time.time() < deadline:
        alive = G.wins(p.pid)
        boxes = [x for x in alive if x['cls'] in ('TProgressBox', 'TMsgDialog', '#32770')]
        if not boxes and any(x['cls'] == 'TElWind' for x in alive):
            return alive
        for b in boxes:
            blob = (b['title'] + ' ' + ' '.join(texts(b['hwnd']))).lower()
            if 'collecting' in blob or 'retention' in blob:
                btns = [k for k in kids(b['hwnd']) if k[1] == 'TBitBtn']
                if btns:
                    G.user32.PostMessageW(btns[-1][0], 0x00F5, 0, 0)
                else:
                    G.user32.PostMessageW(b['hwnd'], 0x0010, 0, 0)
            else:
                log('dialog %r %r' % (b['title'], texts(b['hwnd'])[:3]))
                G.user32.SetForegroundWindow(b['hwnd'])
                time.sleep(0.4)
                G.tap(0x0D)
                G.shot(os.path.join(OUT, 'v_dialog.png'))
        time.sleep(1.5)
    return G.wins(p.pid)


def main():
    p = G.launch(COLL, wait=12)
    log('launched pid %d' % p.pid)
    dismiss(p)
    el = [x for x in G.wins(p.pid) if x['cls'] == 'TElWind'][0]
    G.user32.SetForegroundWindow(el['hwnd'])
    time.sleep(1.2)
    for i, tag in enumerate(('e2', 'e3', 'e4')):
        cur = [x['title'] for x in G.wins(p.pid) if x['cls'] == 'TElWind']
        log('%s title=%r' % (tag, cur))
        G.shot(os.path.join(OUT, 'v_%s_%s.png' % (os.path.basename(COLL), tag)))
        if i < 2:
            G.tap(0x22)
            time.sleep(2.0)
    G.user32.PostMessageW(el['hwnd'], 0x0010, 0, 0)
    for i in range(30):
        time.sleep(1)
        if not G.wins(p.pid):
            log('closed after %ds' % (i + 1))
            return 0
    log('killing')
    os.system('taskkill /PID %d /F' % p.pid)
    return 0


if __name__ == '__main__':
    sys.exit(main())


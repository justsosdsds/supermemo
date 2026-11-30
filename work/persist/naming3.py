"""Which file number does the Extract element (slot 3) read?

Copies the final collection, plants marker bodies 6..12 (leaving 1/3/4 alone),
then displays element 3 and screenshots it.
"""
import ctypes, ctypes.wintypes as w, os, shutil, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

SRC = r'C:\supermemo\systems\EX_PERSIST'
COLL = r'C:\supermemo\systems\EX_PERSIST4'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'naming3.log'), 'w', encoding='utf-8')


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
    handled = 0
    while time.time() < deadline:
        alive = G.wins(p.pid)
        boxes = [x for x in alive if x['cls'] in ('TProgressBox', 'TMsgDialog', '#32770')]
        if not boxes and any(x['cls'] == 'TElWind' for x in alive):
            if handled >= 3:
                return alive
            time.sleep(2.0)
            handled += 1
            continue
        for b in boxes:
            blob = (b['title'] + ' ' + ' '.join(texts(b['hwnd']))).lower()
            if 'collecting' in blob or 'retention' in blob:
                btns = [k for k in kids(b['hwnd']) if k[1] == 'TBitBtn']
                if btns:
                    G.user32.PostMessageW(btns[-1][0], 0x00F5, 0, 0)
                else:
                    G.user32.PostMessageW(b['hwnd'], 0x0010, 0, 0)
            else:
                log('dialog %r' % b['title'])
                G.user32.SetForegroundWindow(b['hwnd'])
                time.sleep(0.4)
                G.tap(0x0D)
                time.sleep(1.0)
        time.sleep(1.5)
    return G.wins(p.pid)


def main():
    if os.path.isdir(COLL):
        shutil.rmtree(COLL)
    shutil.copytree(SRC, COLL)
    el = os.path.join(COLL, 'elements')
    base = open(os.path.join(el, '1.HTM'), 'rb').read()
    for n in range(6, 13):
        with open(os.path.join(el, '%d.HTM' % n), 'wb') as fh:
            fh.write(base.replace(b'AAA', b'AAA%d' % n))
    log('bodies:', sorted(os.listdir(el)))

    p = G.launch(COLL, wait=12)
    log('pid', p.pid)
    dismiss(p)
    w = [x for x in G.wins(p.pid) if x['cls'] == 'TElWind'][0]
    G.user32.SetForegroundWindow(w['hwnd'])
    time.sleep(1.2)
    log('e2 title=%r' % w['title'])
    G.shot(os.path.join(OUT, 'x_e2.png'))
    G.tap(0x22)
    time.sleep(2.5)
    cur = [x['title'] for x in G.wins(p.pid) if x['cls'] == 'TElWind']
    log('e3 title=%r' % cur)
    G.shot(os.path.join(OUT, 'x_e3.png'))
    G.tap(0x22)
    time.sleep(2.5)
    cur = [x['title'] for x in G.wins(p.pid) if x['cls'] == 'TElWind']
    log('e4 title=%r' % cur)
    G.shot(os.path.join(OUT, 'x_e4.png'))
    w = [x for x in G.wins(p.pid) if x['cls'] == 'TElWind'][0]
    G.user32.PostMessageW(w['hwnd'], 0x0010, 0, 0)
    for i in range(25):
        time.sleep(1)
        if not G.wins(p.pid):
            log('closed after %ds' % (i + 1))
            break
    if G.wins(p.pid):
        os.system('taskkill /PID %d /F' % p.pid)
    log('bodies after:', sorted(os.listdir(el)))
    return 0


if __name__ == '__main__':
    sys.exit(main())

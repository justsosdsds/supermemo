"""Naming test 2: edit the Extract child (slot 3) in a throw-away copy and watch
which elements\\<n>.HTM the stock build creates for it."""
import ctypes, ctypes.wintypes as w, os, shutil, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

SRC = r'C:\supermemo\systems\EX_PERSIST'
COLL = r'C:\supermemo\systems\EX_PERSIST3'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'naming2.log'), 'w', encoding='utf-8')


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
                log('dialog %r -> Enter' % b['title'])
                G.shot(os.path.join(OUT, 'n2_dialog.png'))
                G.user32.SetForegroundWindow(b['hwnd'])
                time.sleep(0.3)
                G.tap(0x0D)
        time.sleep(1.5)
    return G.wins(p.pid)


def bodies():
    d = os.path.join(COLL, 'elements')
    return sorted(os.listdir(d))


def type_into_current(pid, txt):
    el = [x for x in G.wins(pid) if x['cls'] == 'TElWind'][0]
    G.user32.SetForegroundWindow(el['hwnd'])
    time.sleep(0.6)
    srv = [k for k in kids(el['hwnd']) if k[1] == 'Internet Explorer_Server']
    if srv:
        h, cls, (x, y, ww, hh) = srv[0]
        cx, cy = x + int(ww * 0.5), y + 30
    else:
        x, y, ww, hh = el['rect']
        cx, cy = x + ww // 2, y + 60
    log('  click %s (surface %s)' % ((cx, cy), srv[0][2] if srv else el['rect']))
    G.click(cx, cy)
    time.sleep(0.7)
    G.send_unicode(txt)
    time.sleep(1.0)
    log('  title after typing: %r' % [x['title'] for x in G.wins(pid) if x['cls'] == 'TElWind'])


def main():
    if os.path.isdir(COLL):
        shutil.rmtree(COLL)
    shutil.copytree(SRC, COLL)
    log('copied %s -> %s' % (SRC, COLL))
    log('bodies before:', bodies())

    p = G.launch(COLL, wait=11)
    log('launched pid %d' % p.pid)
    dismiss(p)
    G.tap(0x22)                      # PgDn -> element 3 (Extract topic)
    time.sleep(1.5)
    log('element now: %r' % [x['title'] for x in G.wins(p.pid) if x['cls'] == 'TElWind'])
    type_into_current(p.pid, 'Y')
    G.shot(os.path.join(OUT, 'n2_e3_typed.png'))
    G.tap(0x22)                      # PgDn -> element 4 (Cloze item)
    time.sleep(1.5)
    log('element now: %r' % [x['title'] for x in G.wins(p.pid) if x['cls'] == 'TElWind'])
    type_into_current(p.pid, 'X')
    G.shot(os.path.join(OUT, 'n2_e4_typed.png'))

    el = [x for x in G.wins(p.pid) if x['cls'] == 'TElWind'][0]
    G.user32.PostMessageW(el['hwnd'], 0x0010, 0, 0)
    for i in range(30):
        time.sleep(1)
        if not G.wins(p.pid):
            log('closed after %ds' % (i + 1))
            break
    if G.wins(p.pid):
        os.system('taskkill /PID %d /F' % p.pid)
        time.sleep(2)
    log('bodies after:', bodies())
    d = os.path.join(COLL, 'elements')
    for f in sorted(os.listdir(d)):
        p2 = os.path.join(d, f)
        log('  %-8s %5d  %r' % (f, os.path.getsize(p2), open(p2, 'rb').read()[:120]))
    return 0


if __name__ == '__main__':
    sys.exit(main())

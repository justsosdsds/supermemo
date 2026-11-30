"""Phase E: reopen EX_PERSIST in the stock sm19 and record what it loads.

Prints the element window title (SM's own rendering of the element text),
screenshots the article, then closes the instance it started.
"""
import ctypes, ctypes.wintypes as w, hashlib, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'phase_e.log'), 'w', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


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


def kids(hwnd):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        G.user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(256)
        G.user32.GetWindowTextW(h, t, 256)
        r = w.RECT()
        G.user32.GetWindowRect(h, ctypes.byref(r))
        out.append((h, b.value, (r.left, r.top, r.right - r.left, r.bottom - r.top), t.value))
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def force_fg(hwnd):
    fg = G.user32.GetForegroundWindow()
    t_fg = G.user32.GetWindowThreadProcessId(fg, None)
    t_me = kernel32.GetCurrentThreadId()
    t_tgt = G.user32.GetWindowThreadProcessId(hwnd, None)
    att = []
    for t in (t_fg, t_tgt):
        if t and t != t_me and G.user32.AttachThreadInput(t_me, t, True):
            att.append(t)
    G.user32.ShowWindow(hwnd, 9)
    G.user32.BringWindowToTop(hwnd)
    ok = G.user32.SetForegroundWindow(hwnd)
    time.sleep(0.4)
    for t in att:
        G.user32.AttachThreadInput(t_me, t, False)
    return bool(ok)


def dismiss(p, budget=45):
    deadline = time.time() + budget
    while time.time() < deadline:
        alive = G.wins(p.pid)
        boxes = [x for x in alive if x['cls'] in ('TMsgDialog', '#32770', 'TProgressBox')]
        if not boxes:
            if any(x['cls'] == 'TElWind' for x in alive):
                return alive
            time.sleep(0.5)
            continue
        for b in boxes:
            body = texts(b['hwnd'])
            blob = (b['title'] + ' ' + ' '.join(body)).lower()
            if 'collecting' in blob or 'cannot copy' in blob or 'retention' in blob:
                log('box %r -> Cancel' % b['title'])
                btns = [k for k in kids(b['hwnd']) if k[1] == 'TBitBtn']
                if btns:
                    G.user32.PostMessageW(btns[-1][0], 0x00F5, 0, 0)
                else:
                    G.user32.PostMessageW(b['hwnd'], 0x0010, 0, 0)
            else:
                log('box %r body=%r -> Enter' % (b['title'], body))
                G.shot(os.path.join(OUT, 'e_box.png'))
                force_fg(b['hwnd'])
                G.tap(0x0D)
        time.sleep(1.5)
    return G.wins(p.pid)


def snap(tag):
    rows = []
    for root, _, files in os.walk(COLL):
        for f in files:
            p = os.path.join(root, f)
            data = open(p, 'rb').read()
            rows.append((os.path.relpath(p, COLL), len(data), hashlib.sha256(data).hexdigest()))
    rows.sort()
    import csv
    with open(os.path.join(OUT, 'hash_%s.csv' % tag), 'w', newline='', encoding='utf-8') as fh:
        wr = csv.writer(fh)
        wr.writerow(['rel', 'size', 'sha'])
        wr.writerows(rows)
    log('snapshot %s: %d files' % (tag, len(rows)))


def main():
    pid_argv = sys.argv[1] if len(sys.argv) > 1 else None
    if pid_argv:
        pid = int(pid_argv)
        alive = G.wins(pid)
        log('attaching to pid %d: %r' % (pid, [(x['cls'], x['title']) for x in alive]))
        p = None
        elw = [x for x in alive if x['cls'] == 'TElWind']
    else:
        p = G.launch(COLL, wait=11)
        pid = p.pid
        log('launched pid %d' % pid)
        alive = dismiss(p)
        elw = [x for x in alive if x['cls'] == 'TElWind']

    for x in alive:
        log('  win %-12s %-9s rect=%s title=%r' % (x['cls'], hex(x['hwnd']), x['rect'], x['title']))
    if elw:
        el = elw[0]
        log('ELEMENT WINDOW TITLE: %r' % el['title'])
        force_fg(el['hwnd'])
        time.sleep(1.2)
        G.shot(os.path.join(OUT, 'e01_reopened.png'))
        srv = [k for k in kids(el['hwnd']) if k[1] == 'Internet Explorer_Server']
        if srv:
            h, cls, (x, y, ww, hh), t = srv[0]
            log('doc surface rect=%s' % ((x, y, ww, hh),))
    else:
        log('no element window !')
    snap('reopened')
    return 0


if __name__ == '__main__':
    sys.exit(main())

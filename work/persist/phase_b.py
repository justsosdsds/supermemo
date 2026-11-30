"""Phase B: full round-trip.

open EX_PERSIST (stock sm19) -> dismiss startup boxes -> type one character into
the displayed article -> Ctrl+S -> close -> report on-disk state while running.

Everything here only touches the sm19 instance this script starts.
"""
import ctypes, ctypes.wintypes as w, hashlib, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'phase_b.log'), 'w', encoding='utf-8')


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


def walk(hwnd, depth=0, maxdepth=3, out=None):
    if out is None:
        out = []
    if depth > maxdepth:
        return out
    kids = []

    def cb(h, _):
        kids.append(h)
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    for h in kids:
        b = ctypes.create_unicode_buffer(256)
        G.user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(256)
        G.user32.GetWindowTextW(h, t, 256)
        r = w.RECT()
        G.user32.GetWindowRect(h, ctypes.byref(r))
        out.append(('  ' * depth, hex(h), b.value, (r.left, r.top, r.right - r.left, r.bottom - r.top), t.value[:60]))
        walk(h, depth + 1, maxdepth, out)
    return out


def force_fg(hwnd):
    fg = G.user32.GetForegroundWindow()
    t_fg = G.user32.GetWindowThreadProcessId(fg, None)
    t_me = kernel32.GetCurrentThreadId()
    t_tgt = G.user32.GetWindowThreadProcessId(hwnd, None)
    attached = []
    for t in (t_fg, t_tgt):
        if t and t != t_me:
            if G.user32.AttachThreadInput(t_me, t, True):
                attached.append(t)
    G.user32.ShowWindow(hwnd, 9)
    G.user32.BringWindowToTop(hwnd)
    G.user32.SetForegroundWindow(hwnd)
    time.sleep(0.4)
    for t in attached:
        G.user32.AttachThreadInput(t_me, t, False)
    return G.user32.GetForegroundWindow() == hwnd


def pump(pid, budget):
    """Dismiss startup boxes.  Old-stats question -> Enter; retention report -> Esc."""
    deadline = time.time() + budget
    seen = set()
    handled = []
    while time.time() < deadline:
        mine = G.wins(pid)
        boxes = [x for x in mine if x['cls'] in ('TMsgDialog', '#32770', 'TProgressBox')]
        if not boxes:
            if any(x['cls'] in ('SuperMemo', 'TElWind') for x in mine):
                return handled, mine
            time.sleep(0.5)
            continue
        b = boxes[-1]
        body = texts(b['hwnd'])
        sig = (b['title'], tuple(body))
        blob = (b['title'] + ' ' + ' '.join(body)).lower()
        if 'progress' in blob or 'collecting' in blob:
            # modeless progress/report window: wait for it to finish writing
            time.sleep(1.0)
            blob = (b['title'] + ' ' + ' '.join(texts(b['hwnd']))).lower()
        force_fg(b['hwnd'])
        if 'collecting' in blob or 'cannot copy' in blob or 'retention' in blob:
            log('BOX %r -> Esc' % (b['title'],))
            G.tap(0x1B)
            handled.append(('esc', b['title']))
        else:
            if sig not in seen:
                log('BOX %r body=%r -> Enter' % (b['title'], body))
                G.shot(os.path.join(OUT, 'b_box_%d.png' % (len(seen) + 1)))
                seen.add(sig)
            G.tap(0x0D)
            handled.append(('enter', b['title']))
        time.sleep(1.2)
    return handled, G.wins(pid)


def sha(path):
    return hashlib.sha256(open(path, 'rb').read()).hexdigest()


def main():
    body_path = os.path.join(COLL, 'elements', '2.HTM')
    log('before launch  2.HTM len=%d sha=%s' % (os.path.getsize(body_path), sha(body_path)[:16]))
    p = G.launch(COLL, wait=11)
    log('launched pid', p.pid)
    handled, mine = pump(p.pid, 45)
    log('boxes handled:', handled)
    for x in mine:
        log('  win %-12s %-9s rect=%s title=%r' % (x['cls'], hex(x['hwnd']), x['rect'], x['title']))
    G.shot(os.path.join(OUT, 'b01_opened.png'))

    elw = [x for x in mine if x['cls'] == 'TElWind']
    main_app = [x for x in mine if x['cls'] == 'TApplication']
    if not elw:
        log('no TElWind -> abort')
        if p.poll() is None:
            p.terminate()
        return 1
    frame = main_app[0] if main_app else elw[0]
    log('frame:', frame['cls'], hex(frame['hwnd']), repr(frame['title']))
    log('child tree of frame:')
    for row in walk(frame['hwnd']):
        log('  ' + ' '.join(str(v) for v in row))

    ok = force_fg(frame['hwnd'])
    log('foreground now:', ok, [x['title'] for x in G.wins() if x['hwnd'] == G.user32.GetForegroundWindow()])
    G.shot(os.path.join(OUT, 'b02_focus.png'))

    ex, ey, ew, eh = elw[0]['rect']
    cx, cy = ex + 640, ey + 55          # first text line of the article
    log('click at', (cx, cy))
    G.click(cx, cy)
    time.sleep(1.0)
    G.shot(os.path.join(OUT, 'b03_caret.png'))
    log('typing "ZZ"')
    G.send_unicode('ZZ')
    time.sleep(1.2)
    G.shot(os.path.join(OUT, 'b04_typed.png'))
    log('Ctrl+S')
    G.ctrl(0x53)
    time.sleep(3.0)
    G.shot(os.path.join(OUT, 'b05_after_save.png'))
    log('after Ctrl+S  2.HTM len=%d sha=%s' % (os.path.getsize(body_path), sha(body_path)[:16]))
    log('  2.HTM content: %r' % open(body_path, 'rb').read())
    for x in G.wins(p.pid):
        log('  win %-12s %-9s title=%r' % (x['cls'], hex(x['hwnd']), x['title']))
    log('script leaves the process running; pid=%d' % p.pid)
    return 0


if __name__ == '__main__':
    sys.exit(main())

"""Phase C: drive the already-open EX_PERSIST instance (pid given on argv).

Closes the stray Find dialog and the modeless retention report, focuses the
element window, clicks into the HTML component, types characters, then reports
what changed on disk.
"""
import ctypes, ctypes.wintypes as w, hashlib, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'phase_c.log'), 'w', encoding='utf-8')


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
        t = ctypes.create_unicode_buffer(256)
        G.user32.GetWindowTextW(h, t, 256)
        r = w.RECT()
        G.user32.GetWindowRect(h, ctypes.byref(r))
        out.append((h, b.value, (r.left, r.top, r.right - r.left, r.bottom - r.top), t.value))
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def tree(hwnd, depth=0, maxd=4, acc=None):
    if acc is None:
        acc = []
    if depth > maxd:
        return acc
    for h, cls, rect, txt in kids(hwnd):
        acc.append((depth, hex(h), cls, rect, txt))
        tree(h, depth + 1, maxd, acc)
    return acc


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
    time.sleep(0.5)
    for t in att:
        G.user32.AttachThreadInput(t_me, t, False)
    return bool(ok), G.user32.GetForegroundWindow() == hwnd


def sha(p):
    return hashlib.sha256(open(p, 'rb').read()).hexdigest()


def dump_disk(tag):
    for f in ('2.HTM', '3.HTM', '4.HTM'):
        p = os.path.join(COLL, 'elements', f)
        log('%s elements\\%s len=%d sha=%s' % (tag, f, os.path.getsize(p), sha(p)[:16]))


def main():
    pid = int(sys.argv[1])
    mine = G.wins(pid)
    log('windows of pid %d: %r' % (pid, [(x['cls'], x['title']) for x in mine]))
    dump_disk('start')

    # 1. close the Find dialog that Ctrl+S opened
    for x in mine:
        if x['cls'] == 'TMyFindDlg':
            log('closing Find dialog', hex(x['hwnd']))
            G.user32.PostMessageW(x['hwnd'], 0x0010, 0, 0)
            time.sleep(1.0)

    # 2. dismiss the modeless retention report via its Cancel button
    for _ in range(3):
        boxes = [x for x in G.wins(pid) if x['cls'] == 'TProgressBox']
        if not boxes:
            break
        b = boxes[0]
        btns = [k for k in kids(b['hwnd']) if k[1] == 'TBitBtn']
        log('progress box %s buttons: %r' % (hex(b['hwnd']), [(k[3], k[2]) for k in btns]))
        if btns:
            h = btns[-1][0]
            G.user32.PostMessageW(h, 0x00F5, 0, 0)   # BM_CLICK
            time.sleep(1.5)
        if [x for x in G.wins(pid) if x['cls'] == 'TProgressBox']:
            log('  still present, trying WM_CLOSE')
            G.user32.PostMessageW(b['hwnd'], 0x0010, 0, 0)
            time.sleep(1.5)
    log('progress boxes now: %r' % [x['title'] for x in G.wins(pid) if x['cls'] == 'TProgressBox'])

    # 3. focus + inspect the element window
    elw = [x for x in G.wins(pid) if x['cls'] == 'TElWind']
    if not elw:
        log('no element window')
        return 1
    el = elw[0]
    ok, isfg = force_fg(el['hwnd'])
    log('force_fg(%s) ret=%s foreground=%s now=%r' % (hex(el['hwnd']), ok, isfg,
        [x['title'] for x in G.wins() if x['hwnd'] == G.user32.GetForegroundWindow()]))
    for row in tree(el['hwnd']):
        log('  ' + '  ' * row[0] + '%s %s rect=%s %r' % (row[1], row[2], row[3], row[4]))
    G.shot(os.path.join(OUT, 'c01_focused.png'))

    # 4. click into the HTML surface
    srv = [r for r in tree(el['hwnd']) if 'Internet Explorer_Server' in r[2]
           or r[2] in ('TElPanel', 'THtmlViewer', 'THTMLComponent')]
    if srv:
        h, cls, (x, y, ww, hh), txt = srv[0][1], srv[0][2], srv[0][3], srv[0][4]
        log('paint surface %s %s rect=%s' % (h, cls, (x, y, ww, hh)))
        cx, cy = x + int(ww * 0.55), y + 30
    else:
        x, y, ww, hh = el['rect']
        cx, cy = x + ww // 2, y + 60
    log('click', (cx, cy))
    G.click(cx, cy)
    time.sleep(0.8)
    G.shot(os.path.join(OUT, 'c02_clicked.png'))
    log('element title now: %r' % [x['title'] for x in G.wins(pid) if x['cls'] == 'TElWind'])
    log('typing ZZ')
    G.send_unicode('ZZ')
    time.sleep(1.2)
    G.shot(os.path.join(OUT, 'c03_typed.png'))
    log('element title now: %r' % [x['title'] for x in G.wins(pid) if x['cls'] == 'TElWind'])
    dump_disk('after typing')
    return 0


if __name__ == '__main__':
    sys.exit(main())

"""Phase A: open EX_PERSIST in the stock SuperMemo 19, dismiss startup dialogs,
make one edit (append 'Z' to the displayed element), Ctrl+S, then close the
window and wait for a clean exit.

Only the sm19 process started by this script is touched.
"""
import ctypes, ctypes.wintypes as w, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'phase_a.log'), 'w', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


def child_text(hwnd):
    txt = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(512)
        G.user32.GetWindowTextW(h, b, 512)
        if b.value.strip():
            txt.append(b.value.strip())
        return True
    G.user32.EnumChildWindows(hwnd, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return txt


def pump(pid, budget):
    deadline = time.time() + budget
    seen = set()
    while time.time() < deadline:
        mine = G.wins(pid)
        dlgs = [x for x in mine if x['cls'] in ('TMsgDialog', '#32770') ]
        if not dlgs:
            main = [x for x in mine if x['cls'] in ('SuperMemo', 'TElWind')]
            if main:
                return True, mine
            time.sleep(0.5)
            continue
        d = dlgs[-1]
        body = child_text(d['hwnd'])
        sig = (d['title'], tuple(body))
        if sig not in seen:
            seen.add(sig)
            log('DIALOG cls=%s title=%r body=%r' % (d['cls'], d['title'], body))
            G.shot(os.path.join(OUT, 'a_dialog_%d.png' % len(seen)))
        G.user32.SetForegroundWindow(d['hwnd'])
        time.sleep(0.3)
        blob = (d['title'] + ' ' + ' '.join(body)).lower()
        if 'collecting' in blob or 'cannot copy' in blob or 'retention' in blob:
            log('  -> Esc')
            G.tap(0x1B)
        else:
            log('  -> Enter')
            G.tap(0x0D)
        time.sleep(1.2)
    mine = G.wins(pid)
    main = [x for x in mine if x['cls'] in ('SuperMemo', 'TElWind')]
    return bool(main), mine


def main():
    before = [x['pid'] for x in G.wins() if x['cls'] in ('SuperMemo', 'TElWind')]
    log('sm19 window pids before launch:', sorted(set(before)))
    p = G.launch(COLL, wait=10)
    log('launched pid', p.pid)
    ok, mine = pump(p.pid, 60)
    log('after pump: main window present =', ok)
    for x in mine:
        log('  win %-10s %-8s pid=%d rect=%s title=%r' % (x['cls'], hex(x['hwnd']), x['pid'], x['rect'], x['title']))
    G.shot(os.path.join(OUT, 'a01_opened.png'))

    mainw = G.main_win(mine)
    if not ok or mainw is None:
        log('NO MAIN WINDOW -- aborting before edit')
        if p.poll() is None:
            p.terminate()
        return 1
    log('main window:', mainw['cls'], repr(mainw['title']))

    elw = [x for x in mine if x['cls'] == 'TElWind']
    log('element windows:', [(hex(x['hwnd']), x['rect'], x['title']) for x in elw])
    tgt = elw[0] if elw else mainw
    G.user32.SetForegroundWindow(tgt['hwnd'])
    time.sleep(1.0)
    x, y, ww, hh = tgt['rect']
    G.click(x + ww // 2, y + hh // 2)
    time.sleep(0.8)
    G.shot(os.path.join(OUT, 'a02_before_edit.png'))
    log('typing Z')
    G.send_unicode('Z')
    time.sleep(1.0)
    log('Ctrl+S')
    G.ctrl(0x53)
    time.sleep(3.0)
    G.shot(os.path.join(OUT, 'a03_after_save.png'))
    for x2 in G.wins(p.pid):
        log('  win %-10s %-8s title=%r' % (x2['cls'], hex(x2['hwnd']), x2['title']))

    log('closing via WM_CLOSE')
    G.user32.PostMessageW(mainw['hwnd'], 0x0010, 0, 0)
    for i in range(30):
        time.sleep(1)
        if p.poll() is not None:
            log('process exited rc=%s after %ds' % (p.returncode, i + 1))
            break
        dlgs = [x for x in G.wins(p.pid) if x['cls'] in ('TMsgDialog', '#32770')]
        if dlgs:
            d = dlgs[-1]
            body = child_text(d['hwnd'])
            log('CLOSE DIALOG title=%r body=%r' % (d['title'], body))
            G.shot(os.path.join(OUT, 'a04_close_dialog.png'))
            G.user32.SetForegroundWindow(d['hwnd'])
            time.sleep(0.3)
            G.tap(0x0D)
            time.sleep(1.0)
    if p.poll() is None:
        log('still alive; sending Alt+F4')
        G.user32.SetForegroundWindow(mainw['hwnd'])
        G.key(0x12); G.tap(0x73); G.key(0x12, up=True)
        time.sleep(6)
        if p.poll() is None:
            log('still alive after Alt+F4; leaving it (will report)')
        else:
            log('exited after Alt+F4 rc=%s' % p.returncode)
    G.shot(os.path.join(OUT, 'a05_closed.png'))
    log('remaining windows of pid %d: %r' % (p.pid, [(x['cls'], x['title']) for x in G.wins(p.pid)]))
    return 0


if __name__ == '__main__':
    sys.exit(main())

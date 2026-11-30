"""Phase D: snapshot hashes, then close the EX_PERSIST instance cleanly."""
import ctypes, ctypes.wintypes as w, csv, hashlib, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))
LOG = open(os.path.join(OUT, 'phase_d.log'), 'w', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


def snap(tag):
    rows = []
    for root, _, files in os.walk(COLL):
        for f in files:
            p = os.path.join(root, f)
            rel = os.path.relpath(p, COLL)
            with open(p, 'rb') as fh:
                data = fh.read()
            rows.append(dict(rel=rel, size=len(data), sha=hashlib.sha256(data).hexdigest()))
    rows.sort(key=lambda r: r['rel'])
    path = os.path.join(OUT, 'hash_%s.csv' % tag)
    with open(path, 'w', newline='', encoding='utf-8') as fh:
        wr = csv.DictWriter(fh, fieldnames=['rel', 'size', 'sha'])
        wr.writeheader()
        wr.writerows(rows)
    log('snapshot %s: %d files -> %s' % (tag, len(rows), path))
    return rows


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


def main():
    pid = int(sys.argv[1])
    snap('after_edit')
    mine = G.wins(pid)
    elw = [x for x in mine if x['cls'] == 'TElWind']
    if not elw:
        log('no element window')
        return 1
    h = elw[0]['hwnd']
    log('posting WM_CLOSE to TElWind', hex(h))
    G.user32.PostMessageW(h, 0x0010, 0, 0)
    p = None
    for i in range(40):
        time.sleep(1)
        alive = [x for x in G.wins(pid)]
        if not alive:
            log('process gone after %ds' % (i + 1))
            break
        dlgs = [x for x in alive if x['cls'] in ('TMsgDialog', '#32770')]
        if dlgs:
            d = dlgs[-1]
            body = texts(d['hwnd'])
            log('DIALOG %r %r' % (d['title'], body))
            G.shot(os.path.join(OUT, 'd01_dialog.png'))
            G.user32.SetForegroundWindow(d['hwnd'])
            time.sleep(0.3)
            G.tap(0x0D)
            time.sleep(1.0)
        pbs = [x for x in alive if x['cls'] == 'TProgressBox']
        for b in pbs:
            log('progress box during close: %r' % (texts(b['hwnd'])[:2],))
            G.user32.PostMessageW(b['hwnd'], 0x0010, 0, 0)
    G.shot(os.path.join(OUT, 'd02_closed.png'))
    left = [x for x in G.wins(pid)]
    log('windows left for pid %d: %r' % (pid, [(x['cls'], x['title']) for x in left]))
    if left:
        log('force-terminating my own pid %d' % pid)
        os.system('taskkill /PID %d /F' % pid)
        time.sleep(2)
    snap('after_close')
    mm = [x for x in G.wins() if x['cls'] in ('TElWind', 'TApplication')]
    log('sm19 windows still on desktop: %r' % [(x['pid'], x['title']) for x in mm])
    return 0


if __name__ == '__main__':
    sys.exit(main())

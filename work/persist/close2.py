"""Close a given sm19 instance (only the pid passed) and snapshot hashes under a tag."""
import ctypes, ctypes.wintypes as w, csv, hashlib, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import smgui as G

COLL = r'C:\supermemo\systems\EX_PERSIST'
OUT = os.path.dirname(os.path.abspath(__file__))


def snap(tag):
    rows = []
    for root, _, files in os.walk(COLL):
        for f in files:
            p = os.path.join(root, f)
            data = open(p, 'rb').read()
            rows.append((os.path.relpath(p, COLL), len(data), hashlib.sha256(data).hexdigest()))
    rows.sort()
    with open(os.path.join(OUT, 'hash_%s.csv' % tag), 'w', newline='', encoding='utf-8') as fh:
        wr = csv.writer(fh)
        wr.writerow(['rel', 'size', 'sha'])
        wr.writerows(rows)
    print('snapshot %s: %d files' % (tag, len(rows)))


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
    tag = sys.argv[2] if len(sys.argv) > 2 else 'closed2'
    elw = [x for x in G.wins(pid) if x['cls'] == 'TElWind']
    print('pid %d windows: %r' % (pid, [(x['cls'], x['title']) for x in G.wins(pid)]))
    if elw:
        print('WM_CLOSE ->', hex(elw[0]['hwnd']))
        G.user32.PostMessageW(elw[0]['hwnd'], 0x0010, 0, 0)
    for i in range(40):
        time.sleep(1)
        alive = G.wins(pid)
        if not alive:
            print('gone after %ds' % (i + 1))
            break
        for d in [x for x in alive if x['cls'] in ('TMsgDialog', '#32770')]:
            print('DIALOG %r %r' % (d['title'], texts(d['hwnd'])))
            G.user32.SetForegroundWindow(d['hwnd'])
            time.sleep(0.3)
            G.tap(0x0D)
    if G.wins(pid):
        print('still alive, taskkill')
        os.system('taskkill /PID %d /F' % pid)
        time.sleep(2)
    snap(tag)
    print('remaining sm19 pids:', sorted({x['pid'] for x in G.wins() if x['cls'] in ('TElWind', 'TApplication')}))
    return 0


if __name__ == '__main__':
    sys.exit(main())

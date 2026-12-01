# -*- coding: utf-8 -*-
"""R3-A driver: controlled single-element experiments on the ORIGINAL SM-19.

Safety model (same one that has worked for agent-14 / agent-19 / agent-25):
  * every copy lives under C:\\sm19probe with a UNIQUE name (prefix R3A) that is
    NOT one of the registered collections in C:\\supermemo\\systems;
  * C:\\supermemo\\systems is fingerprinted before/after every batch;
  * launch verifies the TApplication window title carries OUR copy basename,
    so we can never silently open the registered original;
  * only the sm19 process started here is closed, and always with WM_CLOSE
    (ElementInfo.dat is only flushed on a clean exit);
  * the gui_lock is taken around every launch.

Deliverable facts come only from files on disk, never from screenshots.
"""
import datetime
import json
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, r'F:\Projects\逆向\work\item_re')
sys.path.insert(0, r'F:\Projects\逆向\tools')

import lab as L                              # noqa: E402
from sm_afactor import decode_af, encode_af   # noqa: E402
import smwrite as W                          # noqa: E402

SRC = r'C:\supermemo\systems\EXTEST'
SYSDIR = r'C:\supermemo\systems'
ROOT = r'C:\sm19probe'
DIM = 118
HIST = 39
EPOCH = datetime.datetime(1899, 12, 30)
OWNER = 'agent-r3a'
LOCKPS = r'F:\Projects\逆向\sm19src\tools\gui_lock.ps1'
LOG = []


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    sys.stdout.flush()
    LOG.append(s)


def ole(dt):
    return (dt - EPOCH).total_seconds() / 86400.0


def from_ole(v):
    try:
        return EPOCH + datetime.timedelta(days=float(v))
    except Exception:
        return None


# ------------------------------------------------------------- safety guards ---

def registered_names():
    out = set()
    if os.path.isdir(SYSDIR):
        for f in os.listdir(SYSDIR):
            if f.lower().endswith('.kno'):
                out.add(os.path.splitext(f)[0].upper())
    return out


def check_name(name):
    if name.upper() in registered_names():
        raise RuntimeError('SAFETY: copy name %r collides with a registered '
                           'collection; SM would open the original' % name)
    if not name.upper().startswith('R3A'):
        raise RuntimeError('SAFETY: experiment copies must be named R3A* (got %r)' % name)


def fingerprint_systems():
    fp = {}
    for dp, _dn, fns in os.walk(SYSDIR):
        for fn in fns:
            p = os.path.join(dp, fn)
            try:
                st = os.stat(p)
                fp[p] = (st.st_size, int(st.st_mtime))
            except OSError:
                pass
    return fp


def diff_fingerprint(a, b):
    return [(k, a.get(k), b.get(k)) for k in sorted(set(a) | set(b)) if a.get(k) != b.get(k)]


def fresh_copy(name, src=SRC):
    check_name(name)
    dst = os.path.join(ROOT, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    os.makedirs(ROOT, exist_ok=True)
    shutil.copytree(src, dst)
    if os.path.exists(src + '.Kno'):
        shutil.copy2(src + '.Kno', dst + '.Kno')
    return dst


# ------------------------------------------------------------- collection io ---

def paths(coll):
    return W.paths(coll)


def read_info(coll):
    return open(paths(coll)['info'], 'rb').read()


def read_records(coll):
    d = read_info(coll)
    return [d[i * DIM:(i + 1) * DIM] for i in range(len(d) // DIM)]


def patch_records(coll, edits):
    """edits: {slot1based: [(offset, bytes), ...]}  (atomic save)"""
    p = paths(coll)['info']
    d = bytearray(open(p, 'rb').read())
    for slot, ops in edits.items():
        base = (slot - 1) * DIM
        for off, data in ops:
            d[base + off:base + off + len(data)] = data
    W.save_atomic(p, d)


def read_hist(coll):
    p = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    if not os.path.exists(p):
        return []
    d = open(p, 'rb').read()
    out = []
    for i in range(len(d) // HIST):
        r = d[i * HIST:(i + 1) * HIST]
        out.append(dict(
            row=i + 1, raw=r, hex=r.hex(),
            elem=struct.unpack_from('<i', r, 0)[0],
            reps=struct.unpack_from('<H', r, 4)[0],
            lapses=struct.unpack_from('<H', r, 6)[0],
            actual=struct.unpack_from('<H', r, 8)[0],
            when=struct.unpack_from('<d', r, 10)[0],
            b24=r[24], u25=struct.unpack_from('<H', r, 25)[0],
            b27=r[27], i27=struct.unpack_from('<i', r, 27)[0],
            tail=r[31:39].hex(),
        ))
    return out


def patch_hist(coll, fn):
    p = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    d = bytearray(open(p, 'rb').read())
    fn(d)
    W.save_atomic(p, d)


def state_of(coll, slots=None):
    """Decoded element fields we care about."""
    out = {}
    for i, r in enumerate(read_records(coll)):
        slot = i + 1
        if slots and slot not in slots:
            continue
        out[slot] = dict(
            title_id=struct.unpack_from('<i', r, 2)[0],
            type=r[0],
            reps=struct.unpack_from('<H', r, 12)[0],
            iv=struct.unpack_from('<H', r, 16)[0],
            last=struct.unpack_from('<d', r, 20)[0],
            af=decode_af(r[28:34]),
            ratio=decode_af(r[34:40]),
            hist_idx=struct.unpack_from('<I', r, 40)[0],
            fi=r[48], b49=r[49], b50=r[50], b51=r[51],
            fi_i32=struct.unpack_from('<i', r, 48)[0],
            af_hex=r[28:34].hex(),
        )
    return out


def titles(coll):
    try:
        import sm_textreg as T
        p = paths(coll)
        mem = open(p['mem'], 'rb').read()
        rtx = open(p['rtx'], 'rb').read()
        out = {}
        for i, r in enumerate(read_records(coll)):
            tid = struct.unpack_from('<i', r, 2)[0]
            if tid < 0:
                continue
            try:
                out[i + 1] = T.member_text(mem, rtx, tid).decode('utf-8', 'replace')
            except Exception:
                out[i + 1] = ''
        return out
    except Exception:
        return {}


# ------------------------------------------------------------------- prep ---

def prep_min(coll, slots, reps=1, iv=1, af=3.92, fi=10):
    """MINIMAL prep: only stamp reps / interval / AF / FI on our element(s).

    Nothing else is touched -- no date rewriting, no history rewriting, no
    info/*.sub rewriting -- and every element in EXTEST is already overdue
    (last review 2026-11-22, intervals 1..6 days, today 2026-12-02), so the
    target is outstanding without any queue surgery.

    Why this and not "park everything": measured 2026-12-02 (R3A_G1/R3A_ERR1)
    that rewriting the other elements' dates (+16/+20) makes the original
    refuse to load the collection with a modal loop of

        Error!  Repetition date mismatch at Topic #2 ...
                Expected: 1/21/2027  Found: 11/23/2026

    (screenshot work/r3a/dlg_x_0.png, dlg_x_9.png), so the element window
    never appears.  Touching only the fields we actually study keeps the
    collection self-consistent.
    """
    targets = [slots] if isinstance(slots, int) else list(slots)
    edits = {}
    for s in targets:
        edits[s] = [
            (12, struct.pack('<H', reps)),
            (16, struct.pack('<H', iv)),
            (28, encode_af(af)),
            (48, bytes([int(fi) & 0xFF, 0, 0, 0])),
        ]
    patch_records(coll, edits)
    return dict(targets=targets)


def prep(coll, slot, reps=1, iv=1, af=3.92, fi=10, due_days=None, park_iv=60,
         force_hist=True, write_sub=True):
    """Make `slot` (an int or a list of slots) the ONLY outstanding element(s)
    with a known scheduling state.

    due_days = how many days ago the previous repetition happened (default: iv,
    so that last + interval == today and the element is due right now).

    Every other live element is *parked*: last review = today, interval =
    park_iv, so its next review is far in the future and it cannot enter the
    Learn queue.  (Driving the queue through info/*.sub alone does not work:
    the startup "Question" dialog wipes the statistics and SuperMemo rebuilds
    the outstanding queue from the dates -- measured 2026-12-02, run
    R3A_F2_1: the branch-root Topic was presented instead of our Item.)
    """
    targets = [slot] if isinstance(slot, int) else list(slot)
    now = datetime.datetime.now()
    today_noon = now.replace(hour=12, minute=0, second=0, microsecond=0)
    if due_days is None:
        due_days = int(iv)
    last = today_noon - datetime.timedelta(days=due_days)

    hp = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    n = len(open(hp, 'rb').read()) // HIST
    recs = read_records(coll)

    edits = {}
    hist_moves = []
    first_idx = None
    for t in targets:
        idx = struct.unpack_from('<I', recs[t - 1], 40)[0]
        edits[t] = [
            (12, struct.pack('<H', reps)),
            (16, struct.pack('<H', iv)),
            (20, struct.pack('<d', ole(last))),
            (28, encode_af(af)),
            (34, encode_af(1.0)),
            (48, bytes([int(fi) & 0xFF, 0, 0, 0])),
        ]
        if first_idx is None:
            first_idx = idx
        if 1 <= idx <= n:
            hist_moves.append((idx, ole(last), int(iv)))
    parked = []
    for i, r in enumerate(recs):
        s = i + 1
        if s in targets or struct.unpack_from('<i', r, 2)[0] == -1:
            continue
        edits[s] = [
            (16, struct.pack('<H', park_iv)),
            (20, struct.pack('<d', ole(today_noon))),
        ]
        idx = struct.unpack_from('<I', r, 40)[0]
        parked.append(s)
        if 1 <= idx <= n:
            hist_moves.append((idx, ole(today_noon), park_iv))
    patch_records(coll, edits)

    if hist_moves:
        def fn(d):
            for idx, when, actual in hist_moves:
                base = (idx - 1) * HIST
                struct.pack_into('<d', d, base + 10, when)
                struct.pack_into('<H', d, base + 8, int(actual))
        patch_hist(coll, fn)

    # also ask for our element only; harmless if SuperMemo recomputes
    if write_sub:
        for fn, vals in (('Outstanding.sub', targets),
                         ('OutstandingItems.sub', targets),
                         ('OutstandingTopics.sub', [])):
            p = os.path.join(coll, 'info', fn)
            with open(p, 'wb') as f:
                f.write(b''.join(struct.pack('<i', v) for v in vals))
    return dict(last_ole=ole(last), hist_idx=first_idx, n_hist=n, parked=parked,
                targets=targets)
    return dict(last_ole=ole(last), hist_idx=hist_idx, n_hist=n, parked=parked)


# ------------------------------------------------------------------ lock ---

def lock(action, timeout=5400, required=True):
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', LOCKPS, '-Action', action, '-Owner', OWNER,
                        '-Purpose', 'R3A f2+jitter+grade', '-TimeoutSec', str(timeout)],
                       capture_output=True, text=True)
    log('[lock] %s: %s' % (action, ((r.stdout or '') + (r.stderr or '')).strip()))
    ok = r.returncode == 0
    if action == 'acquire' and required and not ok:
        raise RuntimeError('gui_lock acquire failed (timeout %ss) - refusing to '
                           'touch the GUI without the lock' % timeout)
    return ok


LOCKFILE = r'C:\sm19work\gui.lock'


def renew():
    """Refresh our own lock timestamp so a long batch is never taken as stale.

    gui_lock.ps1 declares a lock stale after 15 minutes; a batch of GUI runs
    takes longer than that, so we rewrite the timestamp we own before every
    launch.  Refuses to touch the file if another owner took it over.
    """
    try:
        info = json.load(open(LOCKFILE, encoding='utf-8'))
    except Exception:
        return False
    if info.get('owner') != OWNER:
        log('[lock] renew refused: held by %r' % (info.get('owner'),))
        return False
    now = datetime.datetime.now()
    data = dict(owner=OWNER, purpose='R3A f2+jitter+grade', pid=os.getpid(),
                host=os.environ.get('COMPUTERNAME', ''),
                acquired=now.strftime('%Y-%m-%d %H:%M:%S'),
                acquiredUtc=datetime.datetime.utcnow().strftime(
                    '%Y-%m-%dT%H:%M:%S.0000000Z'))
    with open(LOCKFILE, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=1)
    return True


# ------------------------------------------------------------------ gui ---

def other_sm19():
    """Every sm19 top-level window on the desktop (pid, class, title).

    `wmic` is not installed on this box, so enumerate windows instead.
    """
    import ctypes
    import ctypes.wintypes as wt
    u = L.user32
    EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)
    out = []

    def cb(h, _):
        c = L.cls(h)
        if c in ('TApplication', 'TElWind', 'TContents'):
            out.append((L.user32.GetWindowThreadProcessId(h, None), c, L.txt(h)[:80]))
        return True
    u.EnumWindows(EnumProc(cb), 0)
    return out


def dialogs(pid):
    return [h for h in L.top_windows(pid)
            if L.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg',
                            'TPleaseDlg', 'TQuestions')]


def shot_win(h, path):
    """PrintWindow-based capture of one window (immune to overlapping windows)."""
    try:
        sys.path.insert(0, r'F:\Projects\逆向\work\topic_sched')
        import gui as G
        return G.shot(h, path)
    except Exception as exc:
        log('  shot_win failed: %r' % (exc,))
        return None


def dismiss(pid, tag='', rounds=10):
    for i in range(rounds):
        ds = dialogs(pid)
        if not ds:
            return True
        d = ds[0]
        log('  dlg[%d] %s %r' % (i, L.cls(d), L.txt(d)[:110].replace('\r', ' ').replace('\n', ' ')))
        if os.environ.get('R3A_SHOTS'):
            shot_win(d, os.path.join(HERE, 'dlg_%s_%d.png' % (tag or 'x', i)))
        btns = L.dialog_buttons(d)
        if btns:
            L.click_default_button(d)
        else:
            bar = [c for c in L.all_kids(d) if L.cls(c) == 'TToolBar']
            if bar:
                r = L.rect(bar[0])
                L.user32.SetCursorPos(r[0] + 18, r[1] + 15)
                time.sleep(0.15)
                L.user32.mouse_event(0x0002, 0, 0, 0, 0)
                time.sleep(0.06)
                L.user32.mouse_event(0x0004, 0, 0, 0, 0)
            else:
                L.user32.PostMessageW(d, 0x0010, 0, 0)
        time.sleep(1.0)
    return False


def lclick(h, pause=1.6):
    x, y, w, hh = L.rect(h)
    L.user32.SetCursorPos(x + w // 2, y + hh // 2)
    time.sleep(0.15)
    L.user32.mouse_event(0x0002, 0, 0, 0, 0)
    time.sleep(0.06)
    L.user32.mouse_event(0x0004, 0, 0, 0, 0)
    time.sleep(pause)


def find_btn(elw, caption):
    for c in L.all_kids(elw):
        if L.cls(c) in ('TBitBtn', 'TButton') and L.visible(c) and L.txt(c) == caption:
            return c
    return None


def grade_buttons(elw):
    out = [c for c in L.all_kids(elw)
           if L.cls(c) == 'TBitBtn' and L.visible(c) and L.client_size(c) == (80, 48)]
    out.sort(key=lambda c: L.rect(c)[0])
    return out


def elw_list(pid):
    return [(h, L.txt(h)[:60]) for h in L.top_windows(pid) if L.cls(h) == 'TElWind']


def elw_of(pid):
    """Biggest visible TElWind of pid.

    SuperMemo re-creates / re-parents the element window as the learning
    session advances, so a hwnd captured once goes stale: it keeps its old
    child buttons (clicks do nothing) and its title never changes.  Measured
    2026-12-02 in run R3A_P1: after the first grade, 28 'Next repetition'
    clicks on the stale hwnd produced exactly 0 new history rows and no
    dialog.  Always re-resolve the window between steps.
    """
    best, bestarea = None, 0
    for h in L.top_windows(pid):
        if L.cls(h) != 'TElWind' or not L.visible(h):
            continue
        x, y, w, hh = L.rect(h)
        if w * hh > bestarea:
            best, bestarea = h, w * hh
    return best


def launch(coll):
    coll = os.path.abspath(coll)
    if not coll.lower().startswith(ROOT.lower()):
        raise RuntimeError('SAFETY: refusing to open a collection outside %s' % ROOT)
    check_name(os.path.basename(coll))
    if not os.path.isdir(os.path.join(coll, 'info')):
        raise RuntimeError('SAFETY: %s is not a collection' % coll)
    p = subprocess.Popen([L.EXE, coll], cwd=r'C:\supermemo')
    log('[launch] pid=%d coll=%s' % (p.pid, coll))
    time.sleep(5.0)
    # 'Repetition date mismatch' warnings come one per inconsistent element and
    # must ALL be acknowledged before the element window appears, so give the
    # dismisser a generous round budget (measured: 10 rounds was not enough).
    dismiss(p.pid, tag='start', rounds=40)
    elw = L.wait_window(p.pid, 'TElWind', 25)
    if not elw:
        if p.poll() is None:
            p.kill()
        raise RuntimeError('SAFETY: element window never appeared; killed')
    # prove we are on OUR copy: the shell title must carry the copy basename
    app = L.wait_window(p.pid, 'TApplication', 5)
    apptitle = L.txt(app) if app else ''
    want = os.path.basename(coll).lower()
    if want not in apptitle.lower():
        try:
            L.user32.PostMessageW(app or elw, 0x0010, 0, 0)
        except Exception:
            pass
        time.sleep(2)
        if p.poll() is None:
            p.kill()
        raise RuntimeError('SAFETY: app window %r does not name our copy %r'
                           % (apptitle, want))
    log('[launch] el=%r app=%r' % (L.txt(elw)[:70], apptitle[:70]))
    return p, elw, app


def close(p, elw=None, app=None, timeout=45):
    """Graceful close so ElementInfo.dat is flushed."""
    if not app:
        app = L.wait_window(p.pid, 'TApplication', 3)
    # leave the learning session first: Esc aborts it, then WM_CLOSE is accepted
    for h in (elw_of(p.pid), elw):
        if h:
            try:
                L.force_foreground(h)
                L.key_press(L.VK['esc'], 1.0)
            except Exception:
                pass
    end = time.time() + timeout
    tick = 0
    while time.time() < end:
        if p.poll() is not None:
            log('[close] rc=%s (clean)' % p.returncode)
            return True
        for d in dialogs(p.pid):
            log('[close] prompt %r' % L.txt(d)[:110].replace('\r', ' ').replace('\n', ' '))
            dismiss(p.pid, rounds=3)
        # keep pushing WM_CLOSE at every element window + the shell
        for h in ([elw_of(p.pid), elw, app]):
            if h:
                L.user32.PostMessageW(h, 0x0010, 0, 0)
        tick += 1
        if tick % 6 == 0:
            h = elw_of(p.pid) or elw
            if h:
                try:
                    L.force_foreground(h)
                    L.key_press(L.VK['esc'], 0.6)
                except Exception:
                    pass
        time.sleep(0.5)
    log('[close] TIMEOUT - terminating (ElementInfo may not be flushed)')
    p.terminate()
    try:
        p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
    return False


def enter_learn(p, elw):
    """Click Learn and wait for the item question to appear."""
    L.force_foreground(elw)
    b = find_btn(elw, 'Learn')
    if not b:
        raise RuntimeError('no Learn button on element window')
    log('[learn] click Learn')
    lclick(b, pause=2.5)
    dismiss(p.pid)
    L.force_foreground(elw)
    time.sleep(1.0)
    log('[learn] title=%r' % L.txt(elw)[:90])


def show_answer(p, elw):
    b = find_btn(elw, 'Show answer')
    if not b:
        return False
    log('[learn] click Show answer')
    lclick(b, pause=2.0)
    dismiss(p.pid)
    L.force_foreground(elw)
    time.sleep(0.8)
    return True


def reach_item(p, elw, maxtries=14):
    """After Learn: walk past any Topic ('Next repetition') until the Item
    question with 'Show answer' is on screen."""
    for i in range(maxtries):
        if find_btn(elw, 'Show answer') is not None:
            log('[learn] item question reached (after %d topic step(s))' % i)
            return True
        nb = find_btn(elw, 'Next repetition')
        if nb is None:
            log('[learn] i=%d neither Show answer nor Next repetition; title=%r'
                % (i, L.txt(elw)[:80]))
            return False
        log('[learn] i=%d adv topic title=%r' % (i, L.txt(elw)[:80]))
        lclick(nb, pause=2.2)
        dismiss(p.pid)
        L.force_foreground(elw)
        time.sleep(0.8)
    return find_btn(elw, 'Show answer') is not None


def pick_grade(p, elw, idx, label=''):
    """idx 0..4 = Great/Good/Pass/Fail/Bad, left to right."""
    gb = grade_buttons(elw)
    if len(gb) != 5:
        tree = '\n'.join(L.dump_tree(elw))
        raise RuntimeError('expected 5 grade buttons, saw %d\n%s' % (len(gb), tree))
    log('[grade] %s idx=%d buttons=%d -> clicking #%d' % (label, idx, len(gb), idx))
    lclick(gb[idx], pause=2.5)
    dismiss(p.pid)
    time.sleep(0.6)


# ------------------------------------------------------------------ json log ---

def save(name, obj):
    p = os.path.join(HERE, name)
    with open(p, 'w', encoding='utf-8') as f:
        json.dump(obj, f, indent=1, ensure_ascii=False)
    log('[json] %s' % p)
    return p

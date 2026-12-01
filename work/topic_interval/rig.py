# -*- coding: utf-8 -*-
"""Controlled experiment rig for the ORIGINAL SuperMemo 19 Topic interval rule.

Safety model (the two past incidents were caused by name collisions):
  * every copy lives under C:\\sm19probe with a UNIQUE name that is NOT one of
    the registered collections in C:\\supermemo\\systems (checked before copy);
  * launch refuses anything outside the allowlist and re-verifies the process
    command line + the element window really shows our element;
  * C:\\supermemo\\systems is fingerprinted before/after every batch;
  * only the sm19 process started here is closed (graceful WM_CLOSE, so
    ElementInfo.dat is flushed).

Everything is file-level first: patch bytes -> launch -> click -> graceful close
-> read back.
"""
import datetime
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, r'F:\Projects\逆向\work\topic_sched')
sys.path.insert(0, r'F:\Projects\逆向\tools')

import gui                       # noqa: E402  (the proven Win32 driver)
import smwrite as W              # noqa: E402
import sm_afactor                # noqa: E402
import sm_textreg as T           # noqa: E402

DIM = 118
HISTREC = 39
SRC = r'C:\supermemo\systems\EXTEST'
SYSDIR = r'C:\supermemo\systems'
ROOT = r'C:\sm19probe'
EPOCH = datetime.datetime(1899, 12, 30)
OWNER = 'agent-25'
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
        return EPOCH + datetime.timedelta(days=v)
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
    reg = registered_names()
    if name.upper() in reg:
        raise RuntimeError('SAFETY: copy name %r collides with a registered '
                           'collection; SuperMemo would open the original' % name)
    if not name.upper().startswith('TIV'):
        raise RuntimeError('SAFETY: experiment copies must be named TIV* (got %r)' % name)


def fingerprint_systems():
    fp = {}
    for dp, _dns, fns in os.walk(SYSDIR):
        for fn in fns:
            p = os.path.join(dp, fn)
            try:
                st = os.stat(p)
                fp[p] = (st.st_size, int(st.st_mtime))
            except OSError:
                pass
    return fp


def diff_fingerprint(a, b):
    out = []
    for k in sorted(set(a) | set(b)):
        if a.get(k) != b.get(k):
            out.append((k, a.get(k), b.get(k)))
    return out


def make_copy(name, src=SRC):
    check_name(name)
    dst = os.path.join(ROOT, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    if os.path.exists(src + '.Kno'):
        shutil.copy2(src + '.Kno', dst + '.Kno')
    # EXTEST ships with "Branch root=7", which restricts a Learn session to the
    # branch under slot 7 (topics 7/9/10 only).  Point it at the collection root
    # (slot 1) so every topic is learnable.
    ini = os.path.join(dst, 'collection.ini')
    try:
        d = open(ini, 'rb').read().decode('latin-1')
        import re
        d2, n = re.subn(r'(?im)^(Branch root\s*=\s*)\d+', r'\g<1>1', d)
        if n:
            open(ini, 'wb').write(d2.encode('latin-1'))
    except Exception:
        pass
    return dst


# ---------------------------------------------------------------- read state ---

def read_hist(coll):
    fn = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    out = []
    if not os.path.exists(fn):
        return out
    d = open(fn, 'rb').read()
    for i in range(len(d) // HISTREC):
        r = d[i * HISTREC:(i + 1) * HISTREC]
        out.append(dict(
            row=i + 1,
            elem=struct.unpack_from('<i', r, 0)[0],
            rep=struct.unpack_from('<i', r, 4)[0],
            when=struct.unpack_from('<d', r, 10)[0],
            actual=struct.unpack_from('<H', r, 8)[0],
            grade=struct.unpack_from('<i', r, 27)[0],
            tail=r[38], raw=r.hex()))
    return out


def read_state(coll):
    p = W.paths(coll)
    info = open(p['info'], 'rb').read()
    els = W.parse_elements(info)
    hist = read_hist(coll)
    rows = {}
    for e in els:
        s = e['slot']
        r = e['raw']
        if e['title_id'] == -1:
            continue
        rows[s] = dict(
            type=e['element_type'], title_id=e['title_id'],
            reps=struct.unpack_from('<H', r, 12)[0],
            u14=struct.unpack_from('<H', r, 14)[0],
            iv=struct.unpack_from('<H', r, 16)[0],
            u18=struct.unpack_from('<H', r, 18)[0],
            af=round(sm_afactor.decode_af(r[28:34]), 9),
            ratio=round(sm_afactor.decode_af(r[34:40]), 9),
            hist_idx=struct.unpack_from('<I', r, 40)[0],
            last=struct.unpack_from('<d', r, 20)[0],
            fi=struct.unpack_from('<i', r, 48)[0])
    return dict(rows=rows, hist=hist, n_hist=len(hist))


def summary(state, slots=None):
    out = {}
    for s, r in state['rows'].items():
        if slots and s not in slots:
            continue
        out[s] = dict(type=r['type'], reps=r['reps'], iv=r['iv'],
                      af=r['af'], ratio=r['ratio'], hist=r['hist_idx'])
    return out


def titles(coll):
    p = W.paths(coll)
    mem = open(p['mem'], 'rb').read()
    rtx = open(p['rtx'], 'rb').read()
    els = W.parse_elements(open(p['info'], 'rb').read())
    out = {}
    for e in els:
        if e['title_id'] == -1:
            continue
        try:
            out[e['slot']] = T.member_text(mem, rtx, e['title_id']).decode('utf-8', 'replace')
        except Exception:
            out[e['slot']] = ''
    return out


# -------------------------------------------------------------------- patch ---

def _rec_off(slot):
    return (slot - 1) * DIM


def patch_records(coll, fn):
    """Load ElementInfo + RepetitionHistory, hand both to fn, save atomically."""
    p = W.paths(coll)
    info = bytearray(open(p['info'], 'rb').read())
    hp = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    hist = bytearray(open(hp, 'rb').read())
    fn(info, hist)
    W.save_atomic(p['info'], info)
    W.save_atomic(hp, hist)


def last_hist_index(rec, n):
    idx = struct.unpack_from('<I', rec, 40)[0]
    if 1 <= idx <= n:
        return idx - 1
    return None


def set_field(info, slot, iv=None, reps=None, af=None, ratio=None, last_ole=None):
    off = _rec_off(slot)
    rec = bytearray(info[off:off + DIM])
    if reps is not None:
        struct.pack_into('<H', rec, 12, int(reps) & 0xFFFF)
    if iv is not None:
        struct.pack_into('<H', rec, 16, int(iv) & 0xFFFF)
    if af is not None:
        rec[28:34] = sm_afactor.encode_af(float(af))
    if ratio is not None:
        rec[34:40] = sm_afactor.encode_af(float(ratio))
    if last_ole is not None:
        struct.pack_into('<d', rec, 20, float(last_ole))
    info[off:off + DIM] = rec


def prep(coll, targets, park_iv=60, now=None):
    """targets: {slot: start_interval}; every other live element is parked."""
    now = now or datetime.datetime.now()
    today_noon = now.replace(hour=12, minute=0, second=0, microsecond=0)
    n = len(open(os.path.join(coll, 'info', 'RepetitionHistory.dat'), 'rb').read()) // HISTREC
    hist_touched = []
    title = titles(coll)

    def fn(info, hist):
        nonlocal n
        for slot in range(1, len(info) // DIM + 1):
            off = _rec_off(slot)
            rec = info[off:off + DIM]
            if len(rec) < DIM:
                break
            tid = struct.unpack_from('<i', rec, 2)[0]
            if tid == -1:
                continue
            idx = last_hist_index(bytes(rec), n)
            if slot in targets:
                tspec = targets[slot]
                if isinstance(tspec, dict):
                    iv = int(tspec.get('iv', 1))
                    reps = int(tspec.get('reps', 1))
                    af = tspec.get('af')
                else:
                    iv = int(tspec)
                    reps = 1
                    af = None
                set_field(info, slot, reps=reps, iv=iv, ratio=1.0, af=af,
                          last_ole=ole(today_noon - datetime.timedelta(days=iv)))
                if idx is not None:
                    struct.pack_into('<d', hist, idx * HISTREC + 10,
                                     ole(today_noon - datetime.timedelta(days=iv)))
                    struct.pack_into('<H', hist, idx * HISTREC + 8, iv)
                    hist_touched.append((slot, idx + 1, iv))
                else:
                    hist_touched.append((slot, None, iv))
            else:
                set_field(info, slot, iv=park_iv, ratio=1.0, last_ole=ole(now))
                if idx is not None:
                    struct.pack_into('<d', hist, idx * HISTREC + 10, ole(now))
                    struct.pack_into('<H', hist, idx * HISTREC + 8, 0)
    patch_records(coll, fn)
    return dict(titles=title, hist_touched=hist_touched)


def requeue(coll, slots, now=None):
    """After a round: keep each slot's CURRENT +16 but move its last review back
    by exactly that many days so next review == today (due again)."""
    now = now or datetime.datetime.now()
    today_noon = now.replace(hour=12, minute=0, second=0, microsecond=0)
    n = len(open(os.path.join(coll, 'info', 'RepetitionHistory.dat'), 'rb').read()) // HISTREC
    out = []

    def fn(info, hist):
        for slot in slots:
            off = _rec_off(slot)
            rec = bytes(info[off:off + DIM])
            iv = struct.unpack_from('<H', rec, 16)[0]
            idx = last_hist_index(rec, n)
            last = today_noon - datetime.timedelta(days=iv)
            set_field(info, slot, last_ole=ole(last))
            if idx is not None:
                struct.pack_into('<d', hist, idx * HISTREC + 10, ole(last))
                struct.pack_into('<H', hist, idx * HISTREC + 8, iv)
                out.append((slot, idx + 1, iv))
    patch_records(coll, fn)
    return out


def set_default_element(coll, slot):
    ini = os.path.join(coll, 'collection.ini')
    d = open(ini, 'rb').read().decode('latin-1')
    import re
    d, k = re.subn(r'(?im)^Default Element\s*=\s*\d+', 'Default Element=%d' % slot, d)
    open(ini, 'wb').write(d.encode('latin-1'))
    return k


# ------------------------------------------------------------------- launch ---

def sm19_pids():
    out = []
    try:
        r = subprocess.run(['wmic', 'process', 'where', 'name="sm19.exe"', 'get',
                            'ProcessId,CommandLine', '/format:list'],
                           capture_output=True, text=True, errors='replace')
        cur = {}
        for line in r.stdout.splitlines():
            line = line.strip()
            if '=' not in line:
                continue
            k, v = line.split('=', 1)
            cur[k] = v
            if 'ProcessId' in cur and 'CommandLine' in cur:
                try:
                    out.append((int(cur['ProcessId']), cur['CommandLine']))
                except ValueError:
                    pass
                cur = {}
    except Exception:
        pass
    return out


def wait_no_foreign_sm19(mine=None, timeout=90):
    """Other agents may leave sm19 processes alive; they steal focus. Wait."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        foreign = [(pid, cmd) for pid, cmd in sm19_pids()
                   if pid != mine and 'TIV' not in (cmd or '')]
        if not foreign:
            return True
        log('[guard] waiting for foreign sm19: %r' % (foreign[:3],))
        time.sleep(3)
    log('[guard] foreign sm19 still alive after %ss; proceeding' % timeout)
    return False


def launch(coll):
    coll = os.path.abspath(coll)
    if not coll.lower().startswith(ROOT.lower()):
        raise RuntimeError('SAFETY: refusing to launch a collection outside %s: %s'
                           % (ROOT, coll))
    if not os.path.isdir(coll):
        raise RuntimeError('no collection %s' % coll)
    check_name(os.path.basename(coll))
    wait_no_foreign_sm19()
    p, el = gui.launch(coll)
    # verify the process command line really names our copy
    try:
        cmd = subprocess.check_output(
            ['wmic', 'process', 'where', 'ProcessId=%d' % p.pid, 'get',
             'CommandLine', '/format:list'],
            text=True, errors='replace')
        if coll.lower() not in cmd.lower():
            gui.close(p)
            raise RuntimeError('SAFETY: sm19 command line does not name %s: %r'
                               % (coll, cmd[:300]))
    except FileNotFoundError:
        pass
    # verify the application window title carries our collection basename
    want = os.path.basename(coll).lower()
    appt = ''
    for h, cl, tx in gui.windows(p.pid):
        if cl == 'TApplication':
            appt = tx
    if want not in appt.lower():
        try:
            gui.close(p)
        except Exception:
            pass
        raise RuntimeError('SAFETY: opened collection mismatch: app window %r '
                           'does not name %r' % (appt, want))
    log('[launch] pid=%d coll=%s el_title=%r app=%r'
        % (p.pid, coll, gui.win_text(el), appt))
    return p, el


def close(p):
    return gui.close(p)


# --------------------------------------------------------------- learn drive ---

class AmbiguousTitle(Exception):
    pass


def title_map(coll, slots):
    t = titles(coll)
    m = {}
    for s in slots:
        key = ' '.join(t[s].split())
        if not key:
            continue
        if key in m:
            raise AmbiguousTitle('titles for slots %s and %s are identical after '
                                 'whitespace normalisation: %r' % (m[key], s, key))
        m[key] = s
    return m, t


def learn_session(p, el, targets, max_clicks=40, wait=1.4, shots=None,
                  tag='run', stop_when_done=True, verbose=True):
    """Click Learn, then Next repetition once per target. Returns the click order.

    `targets` is {slot: title}; `el` is the element-window hwnd.
    """
    b = gui.find_child(el, 'TBitBtn', 'Learn')
    if not b:
        raise RuntimeError('no Learn button')
    gui.click_child(b[0])
    time.sleep(1.6)
    gui.settle(p, seconds=8, quiet=1.5)
    gui.focus(el)
    time.sleep(0.5)
    if shots:
        gui.shot(el, '%s_%s_enter.png' % (shots, tag))
    clicks = []
    seen_titles = []
    for i in range(max_clicks):
        title = gui.win_text(el)
        seen_titles.append(title)
        nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
        if verbose:
            log('[learn] i=%d title=%r next_rep=%s' % (i, title, bool(nb)))
        if stop_when_done and len(clicks) >= len(targets):
            break
        if not nb:
            # item (Show answer) or end of session
            if verbose:
                log('[learn] no Next repetition button -> stop')
            break
        slot, how = match_title(title, targets)
        if slot is None:
            if verbose:
                log('[learn] title matches no target -> stop')
            break
        if shots:
            gui.shot(el, '%s_%s_%02d_before.png' % (shots, tag, i))
        gui.click_child(nb[0])
        clicks.append(dict(slot=slot, title=title, how=how))
        time.sleep(wait)
        gui.settle(p, seconds=5, quiet=1.0)
        gui.focus(el)
        time.sleep(0.3)
        if shots:
            gui.shot(el, '%s_%s_%02d_after.png' % (shots, tag, i))
    if verbose:
        log('[learn] clicks: %r' % (clicks,))
    return clicks, seen_titles


def match_title(title, targets):
    """targets: dict slot -> title string. Exact match first, then containment."""
    norm = ' '.join((title or '').split())
    for slot, t in targets.items():
        if ' '.join(t.split()) == norm:
            return slot, 'exact'
    cands = []
    for slot, t in targets.items():
        nt = ' '.join(t.split())
        if nt and (nt in norm or norm in nt):
            cands.append(slot)
    if len(cands) == 1:
        return cands[0], 'contains'
    return None, None


def title_map_from_el(el, targets):
    return {}, {}


# ------------------------------------------------------------------- helpers ---

def sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()[:16]

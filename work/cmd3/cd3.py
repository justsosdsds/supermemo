# -*- coding: utf-8 -*-
"""Harness for Remember / Schedule(Reschedule) / Queue field-level diff on SM19.

Safety:
  * only disposable copies under C:\\sm19probe are opened
  * refuses C:\\supermemo\\systems
  * refuses a copy whose basename collides with a registered collection
  * fingerprints C:\\supermemo\\systems before/after and raises if it changed
  * proves the original opened OUR copy via <parent>\\<leaf>.Kno
  * graceful WM_CLOSE (ElementInfo.dat is only flushed on clean exit)
"""
import ctypes
import ctypes.wintypes as wt
import hashlib
import json
import os
import shutil
import struct
import subprocess
import time

user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)

# make GetWindowRect / SetCursorPos use PHYSICAL pixels (screen is 2560x1440 @125%)
try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        user32.SetProcessDPIAware()
    except Exception:
        pass

SM19 = r'C:\supermemo\sm19.exe'
PROBE = r'C:\sm19probe'
SYS = r'C:\supermemo\systems'
WORK = r'F:\Projects\逆向\work\cmd3'
SNAP = os.path.join(WORK, 'snaps')
LOCK = r'F:\Projects\逆向\sm19src\tools\gui_lock.ps1'
PS = r'C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe'

# which owner-drawn button of each successive startup "Question" dialog gets
# clicked (0 = leftmost Yes/OK, 1 = No, ...).  The plan is consumed in order;
# the last entry repeats for any further dialogs.
DLG_PLAN = [0]
DLG_SEEN = 0

EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)

VK = dict(ctrl=0x11, shift=0x10, alt=0x12, enter=0x0D, esc=0x1B, tab=0x09,
          space=0x20, home=0x24, end=0x23, left=0x25, up=0x26, right=0x27,
          down=0x28, delete=0x2E, pgdn=0x22, pgup=0x21, insert=0x2D)
for _c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ':
    VK[_c.lower()] = ord(_c)
for _d in range(10):
    VK[str(_d)] = 0x30 + _d


# ----------------------------------------------------------------- windows --
def cls(h):
    b = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(h, b, 256)
    return b.value


def txt(h):
    b = ctypes.create_unicode_buffer(4096)
    user32.GetWindowTextW(h, b, 4096)
    return b.value


def rect(h):
    r = wt.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return (r.left, r.top, r.right - r.left, r.bottom - r.top)


def visible(h):
    return bool(user32.IsWindowVisible(h))


def pid_of(h):
    p = wt.DWORD()
    user32.GetWindowThreadProcessId(h, ctypes.byref(p))
    return p.value


def top_windows(pid, only_visible=True):
    out = []

    def cb(h, _):
        if only_visible and not visible(h):
            return True
        if pid_of(h) == pid:
            out.append(h)
        return True
    user32.EnumWindows(EnumProc(cb), 0)
    return out


def children(h):
    out = []

    def cb(c, _):
        out.append(c)
        return True
    user32.EnumChildWindows(h, EnumProc(cb), 0)
    return [c for c in out if c != h]


def find_child(h, klass):
    for c in children(h):
        if cls(c) == klass:
            return c
    return None


def force_foreground(h):
    fg = user32.GetForegroundWindow()
    tid_fg = user32.GetWindowThreadProcessId(fg, None) if fg else 0
    tid_me = kernel32.GetCurrentThreadId()
    attached = False
    if tid_fg and tid_fg != tid_me:
        attached = bool(user32.AttachThreadInput(tid_me, tid_fg, True))
    try:
        user32.ShowWindow(h, 9)
        user32.BringWindowToTop(h)
        user32.SetForegroundWindow(h)
        user32.SetFocus(h)
    finally:
        if attached:
            user32.AttachThreadInput(tid_me, tid_fg, False)
    time.sleep(0.5)
    return user32.GetForegroundWindow() == h


# ------------------------------------------------------------------- input --
def key_combo(keys, pause=1.0):
    """Real keybd_event chord.  VCL shortcuts ignore posted key messages."""
    mods = [k for k in keys if k in ('ctrl', 'shift', 'alt')]
    base = [k for k in keys if k not in ('ctrl', 'shift', 'alt')]
    for m in mods:
        user32.keybd_event(VK[m], 0, 0, 0)
        time.sleep(0.06)
    for k in base:
        user32.keybd_event(VK[k], 0, 0, 0)
        time.sleep(0.1)
        user32.keybd_event(VK[k], 0, 2, 0)
    for m in reversed(mods):
        user32.keybd_event(VK[m], 0, 2, 0)
    time.sleep(pause)


def key_press(vk, pause=0.4):
    user32.keybd_event(vk, 0, 0, 0)
    time.sleep(0.08)
    user32.keybd_event(vk, 0, 2, 0)
    time.sleep(pause)


def type_text(s, pause=0.06):
    for ch in s:
        user32.VkKeyScanW.restype = ctypes.c_short
        v = user32.VkKeyScanW(ord(ch))
        vk = v & 0xFF
        shift = (v >> 8) & 1
        if shift:
            user32.keybd_event(VK['shift'], 0, 0, 0)
        user32.keybd_event(vk, 0, 0, 0)
        time.sleep(0.03)
        user32.keybd_event(vk, 0, 2, 0)
        if shift:
            user32.keybd_event(VK['shift'], 0, 2, 0)
        time.sleep(pause)


def click_screen(x, y, pause=0.5, dbl=False):
    user32.SetCursorPos(int(x), int(y))
    time.sleep(0.15)
    n = 2 if dbl else 1
    for _ in range(n):
        user32.mouse_event(0x0002, 0, 0, 0, 0)
        time.sleep(0.05)
        user32.mouse_event(0x0004, 0, 0, 0, 0)
        time.sleep(0.08)
    time.sleep(pause)


# --------------------------------------------------------------- snapshots --
def sha(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def file_index(coll):
    idx = {}
    for dp, dn, fn in os.walk(coll):
        for f in fn:
            p = os.path.join(dp, f)
            rel = os.path.relpath(p, coll)
            try:
                st = os.stat(p)
                idx[rel] = dict(size=st.st_size, sha=sha(p),
                                mtime=time.strftime('%Y-%m-%d %H:%M:%S',
                                                    time.localtime(st.st_mtime)))
            except OSError as e:
                idx[rel] = dict(size=-1, sha='ERR:%s' % e, mtime='')
    return idx


def snapshot(coll, name):
    """Copy the whole collection into snaps/<name> and write snaps/<name>.json."""
    dst = os.path.join(SNAP, name)
    if os.path.exists(dst):
        shutil.rmtree(dst)
    os.makedirs(SNAP, exist_ok=True)
    shutil.copytree(coll, dst)
    idx = file_index(dst)
    with open(dst + '.json', 'w', encoding='utf-8') as f:
        json.dump(idx, f, ensure_ascii=False, indent=1, sort_keys=True)
    return dst, idx


# ------------------------------------------------------------- collection io
DIM = 118
HIST = 39


def read_records(coll):
    d = open(os.path.join(coll, 'info', 'ElementInfo.dat'), 'rb').read()
    return [d[i * DIM:(i + 1) * DIM] for i in range(len(d) // DIM)]


def read_i32_array(path):
    if not os.path.exists(path):
        return None
    b = open(path, 'rb').read()
    return list(struct.unpack('<%di' % (len(b) // 4), b))


FRAC_ONE = 549755813888.0
FRAC_MASK = 0x7FFFFFFFFF
SIGN_BIT = 0x8000000000
EXP_BIAS = 129


def decode_real48(raw):
    if len(raw) != 6 or raw == b'\x00' * 6:
        return 0.0
    exp = raw[0]
    mant = 0
    for i in range(5, 0, -1):
        mant = (mant << 8) | raw[i]
    sgn = -1.0 if (mant & SIGN_BIT) else 1.0
    frac = float(mant & FRAC_MASK) / FRAC_ONE
    return sgn * (1.0 + frac) * 2.0 ** (exp - EXP_BIAS)


def encode_real48(value):
    if value == 0.0:
        return b'\x00' * 6
    neg = value < 0.0
    x = abs(value)
    exp = EXP_BIAS
    while x >= 2.0:
        x *= 0.5
        exp += 1
    while x < 1.0:
        x *= 2.0
        exp -= 1
    mant = int((x - 1.0) * FRAC_ONE + 0.5)
    if mant >= SIGN_BIT:
        mant = 0
        exp += 1
    if neg:
        mant |= SIGN_BIT
    out = bytearray(6)
    out[0] = exp
    for i in range(1, 6):
        out[i] = mant & 0xFF
        mant >>= 8
    return bytes(out)


def tdt(v):
    if v is None:
        return ''
    import datetime
    try:
        return (datetime.datetime(1899, 12, 30) +
                datetime.timedelta(days=float(v))).strftime('%Y-%m-%d %H:%M:%S')
    except Exception:
        return '?'

FIELDS = [
    (0, 1, 'elementType u8', None),
    (1, 1, '?1 u8', None),
    (2, 4, 'titleTextId i32', '<i'),
    (6, 4, 'componPos i32', '<i'),
    (10, 2, 'typeMarker u16', '<H'),
    (12, 2, 'reps u16', '<H'),
    (14, 2, 'zero u16', '<H'),
    (16, 2, 'interval u16', '<H'),
    (18, 2, 'one u16', '<H'),
    (20, 8, 'TDateTime f64', '<d'),
    (28, 6, 'AF real48', 'real48'),
    (34, 6, 'ratio real48', 'real48'),
    (40, 4, 'elemID u32', '<I'),
    (44, 4, '?44', None),
    (48, 4, 'ForgettingIdx u32', '<I'),
    (52, 4, '?52', None),
    (56, 4, '?56', None),
    (60, 1, '?60', None),
    (61, 2, 'templateId i16', '<h'),
    (63, 2, '?63', None),
    (65, 2, 'conceptId i16', '<h'),
    (67, 4, '?67', None),
    (71, 4, '?71', None),
    (75, 4, '?75', None),
    (79, 4, '?79', None),
    (83, 4, '?83', None),
    (87, 4, '?87', None),
    (91, 4, '?91', None),
    (95, 4, '?95', None),
    (99, 4, '?99', None),
    (103, 6, 'ordinal real48?', 'real48?'),
    (109, 9, '?109', None),
]


def field_at(off):
    for start, ln, name, fmt in FIELDS:
        if start <= off < start + ln:
            return name, fmt, start, ln
    return '?', None, off, 1


def decode_field(fmt, raw, off):
    if fmt == '<i':
        return struct.unpack('<i', raw)[0]
    if fmt == '<H':
        return struct.unpack('<H', raw)[0]
    if fmt == '<I':
        return struct.unpack('<I', raw)[0]
    if fmt == '<h':
        return struct.unpack('<h', raw)[0]
    if fmt == '<d':
        return struct.unpack('<d', raw)[0]
    if fmt == 'real48':
        return decode_real48(raw)
    return raw.hex()


def element_summary(rec, slot):
    def u16(o):
        return struct.unpack_from('<H', rec, o)[0]

    def i32(o):
        return struct.unpack_from('<i', rec, o)[0]

    return dict(
        slot=slot + 1, type=rec[0], titleTextId=i32(2), componPos=i32(6),
        marker=u16(10), reps=u16(12), interval=u16(16),
        when=tdt(struct.unpack_from('<d', rec, 20)[0]),
        af=decode_real48(rec[28:34]), ratio=decode_real48(rec[34:40]),
        elemID=struct.unpack_from('<I', rec, 40)[0], fi=i32(48),
        templateId=struct.unpack_from('<h', rec, 61)[0],
        conceptId=struct.unpack_from('<h', rec, 65)[0],
        ordinal_hex=rec[103:109].hex())


def read_history(coll):
    p = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    if not os.path.exists(p):
        return []
    d = open(p, 'rb').read()
    out = []
    for i in range(len(d) // HIST):
        r = d[i * HIST:(i + 1) * HIST]
        out.append(dict(idx=i, raw=r.hex(),
                        id=struct.unpack_from('<i', r, 0)[0],
                        rep=struct.unpack_from('<i', r, 4)[0],
                        when=tdt(struct.unpack_from('<d', r, 10)[0]),
                        grade=r[24], u25=struct.unpack_from('<H', r, 25)[0],
                        i27=struct.unpack_from('<i', r, 27)[0]))
    return out


def read_ini(coll):
    p = os.path.join(coll, 'collection.ini')
    out = []
    for line in open(p, 'rb').read().decode('latin-1').splitlines():
        out.append(line)
    return out


def state(coll):
    recs = read_records(coll)
    info = os.path.join(coll, 'info')
    st = dict(
        elements=[element_summary(r, i) for i, r in enumerate(recs)],
        arrays={},
        history=read_history(coll),
        ini=read_ini(coll),
    )
    for f in ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub',
              'history.sub', 'priority.sub', 'repetitions.dat',
              'OutstandingTopics.sub'):
        st['arrays'][f] = read_i32_array(os.path.join(info, f))
    st['arrays']['subsets/learn.sub'] = read_i32_array(
        os.path.join(coll, 'subsets', 'learn.sub'))
    wl = os.path.join(info, 'workload.dat')
    if os.path.exists(wl):
        st['arrays']['workload.dat'] = read_i32_array(wl)
    return st


# -------------------------------------------------------------------- lock --
def lock(action, owner='agent-28', purpose='remember/schedule/queue diff'):
    args = [PS, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', LOCK,
            '-Action', action, '-Owner', owner]
    if action == 'acquire':
        args += ['-Purpose', purpose, '-TimeoutSec', '900']
    r = subprocess.run(args, capture_output=True, text=True)
    msg = ((r.stdout or '') + (r.stderr or '')).strip()
    print('[lock:%s] %s' % (action, msg))
    if action == 'acquire' and r.returncode != 0:
        raise RuntimeError('gui_lock acquire failed: %s' % msg)


# ------------------------------------------------------------------ guards --
def registered_names():
    names = set()
    if os.path.isdir(SYS):
        for n in os.listdir(SYS):
            if n.lower().endswith('.kno'):
                names.add(os.path.splitext(n)[0].lower())
    ini = r'C:\supermemo\bin\supermemo.ini'
    if os.path.exists(ini):
        import re
        t = open(ini, 'rb').read().decode('latin-1')
        for m in re.finditer(r'(?im)^\s*(?:Collection|System\d*)\s*=\s*(.+?)\s*$', t):
            v = os.path.splitext(os.path.basename(m.group(1).strip()))[0]
            if v:
                names.add(v.lower())
    return names


def sys_fingerprint():
    fp = {}
    for dp, dn, fn in os.walk(SYS):
        for f in fn:
            p = os.path.join(dp, f)
            try:
                st = os.stat(p)
                fp[p] = (st.st_size, st.st_mtime_ns)
            except OSError:
                pass
    return fp


def check_sys(fp_before, log=print):
    now = sys_fingerprint()
    changed = [p for p in now if p not in fp_before or now[p] != fp_before[p]]
    if changed:
        log('!!! SAFETY: C:\\supermemo\\systems was touched:')
        for p in changed[:20]:
            log('    %s' % p)
        raise RuntimeError('pristine originals modified')
    log('[guard] C:\\supermemo\\systems untouched (%d files)' % len(now))


# --------------------------------------------------------------- launching --
def fresh_copy(name, src):
    coll = os.path.join(PROBE, name)
    if os.path.exists(coll):
        shutil.rmtree(coll)
    os.makedirs(PROBE, exist_ok=True)
    shutil.copytree(src, coll)
    stale = coll + '.Kno'
    if os.path.exists(stale):
        os.unlink(stale)
    return coll


def dialog_info(h, log=print):
    kids = children(h)
    tb = [c for c in kids if cls(c) == 'TToolBar']
    log('  dialog %s %r rect=%s toolbar=%s kids=%r' % (
        cls(h), txt(h)[:300].replace('\r', ' | ').replace('\n', ' | '),
        rect(h), bool(tb),
        [(cls(c), txt(c), rect(c)) for c in kids[:8]]))


def click_dialog_button(h, index=0):
    """The TMsgDialog button bar is an owner-drawn TToolBar.

    Buttons are ~47 px apart; index 0 = leftmost (Yes/OK), 1 = No, ...
    """
    tb = find_child(h, 'TToolBar')
    if tb:
        r = rect(tb)
        x = 18 + 47 * index
        y = 15
        lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
        user32.PostMessageW(tb, 0x0200, 0, lp)
        time.sleep(0.1)
        user32.PostMessageW(tb, 0x0201, 1, lp)
        time.sleep(0.08)
        user32.PostMessageW(tb, 0x0202, 0, lp)
        time.sleep(0.6)
        return 'toolbar(%d,%d)' % (x, y)
    user32.PostMessageW(h, 0x0010, 0, 0)
    return 'WM_CLOSE'


def click_dialog_first_button(h):
    return click_dialog_button(h, 0)


def shots(name):
    """full-screen screenshot (PIL)"""
    try:
        from PIL import ImageGrab
        p = os.path.join(WORK, name + '.png')
        ImageGrab.grab().save(p)
        return p
    except Exception as e:
        return 'shot failed %r' % (e,)


def settle(pid, log=print, rounds=12, tag='', shot_each=False):
    """Dismiss TMsgDialog/TAboutBox until none, logging each dialog."""
    global DLG_SEEN
    seen = 0
    for i in range(rounds):
        ws = top_windows(pid)
        dlgs = [h for h in ws if cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog',
                                            'TInputDlg', 'TPleaseDlg', 'TQuestions')]
        abouts = [h for h in ws if cls(h) == 'TAboutBox']
        for a in abouts:
            user32.PostMessageW(a, 0x0010, 0, 0)
        if not dlgs:
            return seen
        h = dlgs[0]
        dialog_info(h, log)
        btn = DLG_PLAN[min(DLG_SEEN, len(DLG_PLAN) - 1)]
        if shot_each and tag:
            log('  screen=%s' % shots('%s_dlg%d' % (tag, seen)))
        how = click_dialog_button(h, btn)
        log('  -> dismissed via %s (button index %d, startup dialog #%d)' % (
            how, btn, DLG_SEEN + 1))
        DLG_SEEN += 1
        seen += 1
        time.sleep(1.2)
    return seen


def launch(coll, log=print, wait=6.0):
    parent = os.path.dirname(coll)
    leaf = os.path.basename(coll)
    want_kno = os.path.join(parent, leaf + '.Kno')
    p = subprocess.Popen([SM19, coll], cwd=r'C:\supermemo')
    log('[launch] pid=%d coll=%s t=%s' % (p.pid, coll, time.strftime('%H:%M:%S')))
    t0 = time.time()
    while time.time() - t0 < wait:
        time.sleep(0.6)
        if p.poll() is not None:
            raise RuntimeError('sm19 exited early rc=%s' % p.returncode)
    settle(p.pid, log=log, tag=leaf)
    t1 = time.time()
    while time.time() - t1 < 40:
        ws = top_windows(p.pid)
        els = [h for h in ws if cls(h) == 'TElWind']
        if els:
            break
        time.sleep(0.6)
    else:
        log('[launch] windows: %r' % [(cls(h), txt(h)[:40]) for h in top_windows(p.pid)])
        p.kill()
        raise RuntimeError('element window never appeared')
    settle(p.pid, log=log, tag=leaf)
    if not os.path.exists(want_kno):
        p.kill()
        raise RuntimeError('SAFETY: original did not register our copy (%s missing)' % want_kno)
    log('[guard] original registered our copy via %s' % want_kno)
    elw = max([h for h in top_windows(p.pid) if cls(h) == 'TElWind'],
              key=lambda h: rect(h)[2] * rect(h)[3])
    log('[launch] element window title=%r' % txt(elw)[:120])
    return p, elw


def close_clean(p, elw, log=print, timeout=40):
    ws = top_windows(p.pid)
    app = [h for h in ws if cls(h) in ('TApplication', 'TSMMain')]
    tgt = []
    if elw:
        tgt.append(elw)
    tgt += app[:1]
    for h in tgt:
        log('[close] WM_CLOSE -> %s %r' % (cls(h), txt(h)[:60]))
        user32.PostMessageW(h, 0x0010, 0, 0)
    t0 = time.time()
    while time.time() - t0 < timeout:
        if p.poll() is not None:
            log('[close] exited rc=%s after %.1fs' % (p.returncode, time.time() - t0))
            return p.returncode
        settle(p.pid, log=log, rounds=3)
        time.sleep(0.6)
    log('[close] NOT clean after %ss -> terminate' % timeout)
    p.terminate()
    try:
        p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
    return None


def find_window(pid, klass, timeout=10):
    t0 = time.time()
    while time.time() - t0 < timeout:
        for h in top_windows(pid):
            if cls(h) == klass:
                return h
        time.sleep(0.3)
    return None


def click_contents_row(pid, row, log=print, dbl=True):
    """Go to an element by double-clicking a row of the TContents window."""
    cont = find_window(pid, 'TContents', timeout=8)
    if not cont:
        raise RuntimeError('no TContents window')
    r = rect(cont)
    log('[nav] contents rect=%s' % (r,))
    force_foreground(cont)
    time.sleep(0.4)
    x = r[0] + 60
    y = r[1] + 28 + 10 + (row - 1) * 18
    click_screen(x, y, pause=0.8, dbl=dbl)
    time.sleep(0.8)
    return cont

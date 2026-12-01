# -*- coding: utf-8 -*-
"""Minimal Win32 GUI driver for the ORIGINAL SuperMemo 19 (sm19.exe).

Only for disposable collection copies under C:\\sm19learn.  Never opens
C:\\supermemo\\systems directly; caller must pass a copy.

All keyboard input is PostMessage to the target hwnd (no focus stealing for
plain keys).  Mouse input is PostMessage WM_LBUTTONDOWN/UP with client coords.
Real SendInput is only used for Ctrl/Shift combos when explicitly asked.

Screenshots use PrintWindow(PW_RENDERFULLCONTENT) so overlapping windows do
not pollute the capture.
"""
import ctypes
import ctypes.wintypes as wt
import os
import subprocess
import time

from PIL import Image

user32 = ctypes.WinDLL('user32', use_last_error=True)
gdi32 = ctypes.WinDLL('gdi32', use_last_error=True)

SM19 = r'C:\supermemo\sm19.exe'
LOCK = r'F:\Projects\逆向\sm19src\tools\gui_lock.ps1'
PS = r'C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe'
SCREEN_PREFIX = None      # set to a path prefix to capture full-screen dialog shots

# make the process DPI aware so GetWindowRect gives physical pixels
try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        user32.SetProcessDPIAware()
    except Exception:
        pass

EnumProc = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)


class RECT(ctypes.Structure):
    _fields_ = [('left', ctypes.c_long), ('top', ctypes.c_long),
                ('right', ctypes.c_long), ('bottom', ctypes.c_long)]


class POINT(ctypes.Structure):
    _fields_ = [('x', ctypes.c_long), ('y', ctypes.c_long)]


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [('biSize', wt.DWORD), ('biWidth', ctypes.c_long),
                ('biHeight', ctypes.c_long), ('biPlanes', wt.WORD),
                ('biBitCount', wt.WORD), ('biCompression', wt.DWORD),
                ('biSizeImage', wt.DWORD), ('biXPelsPerMeter', ctypes.c_long),
                ('biYPelsPerMeter', ctypes.c_long), ('biClrUsed', wt.DWORD),
                ('biClrImportant', wt.DWORD)]


class BITMAPINFO(ctypes.Structure):
    _fields_ = [('bmiHeader', BITMAPINFOHEADER), ('bmiColors', wt.DWORD * 3)]


user32.EnumWindows.argtypes = [EnumProc, wt.LPARAM]
user32.EnumChildWindows.argtypes = [wt.HWND, EnumProc, wt.LPARAM]
user32.GetMenu.argtypes = [wt.HWND]
user32.GetMenu.restype = wt.HMENU
user32.GetSubMenu.argtypes = [wt.HMENU, ctypes.c_int]
user32.GetSubMenu.restype = wt.HMENU
user32.GetMenuItemCount.argtypes = [wt.HMENU]
user32.GetMenuItemID.argtypes = [wt.HMENU, ctypes.c_int]
user32.GetMenuStringW.argtypes = [wt.HMENU, wt.UINT, ctypes.c_wchar_p,
                                   ctypes.c_int, wt.UINT]


def win_text(h):
    b = ctypes.create_unicode_buffer(1024)
    user32.GetWindowTextW(h, b, 1024)
    return b.value


def win_class(h):
    b = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(h, b, 256)
    return b.value


def rect_of(h):
    r = RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return r


def visible(h):
    return bool(user32.IsWindowVisible(h))


def pid_of(h):
    p = ctypes.c_ulong()
    user32.GetWindowThreadProcessId(h, ctypes.byref(p))
    return p.value


def windows(pid=None, only_visible=True):
    out = []

    def cb(h, _):
        if only_visible and not visible(h):
            return True
        if pid is None or pid_of(h) == pid:
            out.append((h, win_class(h), win_text(h)))
        return True
    user32.EnumWindows(EnumProc(cb), 0)
    return out


def children(h):
    out = []

    def cb(c, _):
        out.append((c, win_class(c), win_text(c), rect_of(c)))
        return True
    user32.EnumChildWindows(h, EnumProc(cb), 0)
    return out


def find_child(h, cls=None, text=None, contains=False):
    for c, cc, ct, cr in children(h):
        if cls is not None and cc != cls:
            continue
        if text is not None:
            if contains:
                if text.lower() not in (ct or '').lower():
                    continue
            elif ct != text:
                continue
        return c, cc, ct, cr
    return None


# ------------------------------------------------------------------ lock ---

def lock(action, owner='agent-13', purpose='topic scheduling'):
    args = [PS, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', LOCK,
            '-Action', action, '-Owner', owner]
    if action == 'acquire':
        args += ['-Purpose', purpose, '-TimeoutSec', '600']
    r = subprocess.run(args, capture_output=True, text=True)
    print('[lock] %s: %s' % (action, (r.stdout or '').strip()))
    if r.returncode != 0:
        raise RuntimeError('gui_lock failed: %s %s' % (r.stdout, r.stderr))


# --------------------------------------------------------------- process ---

def launch(coll, wait_dialogs=True, timeout=60):
    coll = os.path.abspath(coll)
    if not os.path.isdir(coll):
        raise RuntimeError('no such collection: %s' % coll)
    if coll.lower().startswith(r'c:\supermemo\systems'):
        raise RuntimeError('refusing to open an original collection: %s' % coll)
    p = subprocess.Popen([SM19, coll], cwd=os.path.dirname(SM19))
    print('[launch] pid=%d coll=%s' % (p.pid, coll))
    deadline = time.time() + timeout
    el = None
    while time.time() < deadline:
        time.sleep(0.8)
        if p.poll() is not None:
            raise RuntimeError('sm19 exited early code=%s' % p.returncode)
        ws = windows(p.pid)
        for h, cl, tx in ws:
            if cl in ('TMsgDialog', '#32770'):
                print('[dialog] %s %r' % (cl, tx[:160]))
                for c in children(h):
                    print('   child [%s] %r rect=%s' % (c[1], c[2][:80],
                                                       (c[3].left, c[3].top, c[3].right, c[3].bottom)))
                dismiss_msgdialog(h)
                time.sleep(0.6)
            elif cl == 'TAboutBox':
                user32.PostMessageW(h, 0x0010, 0, 0)
        if not wait_dialogs:
            break
        live = windows(p.pid)
        els = [w for w in live if w[1] == 'TElWind']
        still = [w for w in live if w[1] in ('TMsgDialog', '#32770')]
        if els and not still:
            el = max(els, key=lambda w: (rect_of(w[0]).right - rect_of(w[0]).left) *
                     (rect_of(w[0]).bottom - rect_of(w[0]).top))
            break
    if el is None:
        print('[launch] windows:', [(w[1], w[2][:60]) for w in windows(p.pid)])
        raise RuntimeError('element window never appeared')
    time.sleep(0.8)
    settle(p, seconds=8, quiet=1.5)
    live = windows(p.pid)
    els = [w for w in live if w[1] == 'TElWind']
    if els:
        el = max(els, key=lambda w: (rect_of(w[0]).right - rect_of(w[0]).left) *
                 (rect_of(w[0]).bottom - rect_of(w[0]).top))
    time.sleep(1.0)
    print('[launch] element window: %r' % el[2])
    return p, el[0]


def dismiss_msgdialog(h):
    """Click the leftmost (Yes/OK/No) button of an owner-draw TMsgDialog toolbar."""
    bar = find_child(h, 'TToolBar')
    if bar is None:
        user32.PostMessageW(h, 0x0010, 0, 0)
        return 'WM_CLOSE'
    bh = bar[0]
    x, y = 18, 15          # first drawn toolbutton = Yes / OK
    lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    user32.PostMessageW(bh, 0x0200, 0, lp)
    time.sleep(0.1)
    user32.PostMessageW(bh, 0x0201, 1, lp)
    time.sleep(0.1)
    user32.PostMessageW(bh, 0x0202, 0, lp)
    print('   clicked dialog toolbar at (%d,%d)' % (x, y))
    return 'click'


def settle(p, el=None, seconds=3.0, quiet=1.2):
    """Dismiss dialogs until no new TMsgDialog/TAboutBox shows up for `quiet` s."""
    deadline = time.time() + seconds
    last_dialog = 0.0
    seen = 0
    while time.time() < deadline:
        time.sleep(0.4)
        ws = windows(p.pid)
        acted = False
        for h, cl, tx in ws:
            if cl in ('TMsgDialog', '#32770'):
                print('[settle] dialog %r' % tx[:160])
                for c in children(h):
                    if c[1] == 'TToolBar':
                        print('   toolbar rect=(%d,%d,%d,%d)' % (c[3].left, c[3].top,
                                                                 c[3].right, c[3].bottom))
                if SCREEN_PREFIX:
                    try:
                        from PIL import ImageGrab
                        ImageGrab.grab().save(SCREEN_PREFIX + '_dlg%d.png' % seen)
                        print('   screen shot %s_dlg%d.png' % (SCREEN_PREFIX, seen))
                    except Exception as exc:
                        print('   screen shot failed: %r' % (exc,))
                dismiss_msgdialog(h)
                acted = True
            elif cl == 'TAboutBox':
                user32.PostMessageW(h, 0x0010, 0, 0)
                acted = True
        if acted:
            seen += 1
            last_dialog = time.time()
        elif time.time() - last_dialog > quiet:
            break
    return seen


def click_child(hwnd, cx=None, cy=None):
    """Click a child window: use its centre unless explicit client coords given."""
    if cx is None:
        r = rect_of(hwnd)
        cx = (r.right - r.left) // 2
        cy = (r.bottom - r.top) // 2
    lp = ((cy & 0xFFFF) << 16) | (cx & 0xFFFF)
    user32.PostMessageW(hwnd, 0x0200, 0, lp)
    time.sleep(0.08)
    user32.PostMessageW(hwnd, 0x0201, 1, lp)
    time.sleep(0.08)
    user32.PostMessageW(hwnd, 0x0202, 0, lp)
    time.sleep(0.15)


VK = dict(Return=13, Enter=13, Escape=27, Space=32, Tab=9, Home=36, End=35,
          Left=37, Up=38, Right=39, Down=40, PageUp=33, PageDown=34,
          Delete=46, Back=8)
for _c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ':
    VK[_c] = ord(_c)
for _c in '0123456789':
    VK[_c] = ord(_c)


def post_key(hwnd, key, hold_ms=40, gap_ms=60):
    vk = VK[key] if isinstance(key, str) else key
    user32.PostMessageW(hwnd, 0x0100, vk, 0)
    time.sleep(hold_ms / 1000.0)
    user32.PostMessageW(hwnd, 0x0101, vk, 0)
    time.sleep(gap_ms / 1000.0)


def post_text(hwnd, text):
    for ch in text:
        post_key(hwnd, ch.upper() if ch.isalpha() else ch, 20, 40)


def real_key_combo(keys):
    """Send a real keyboard chord to the foreground window, e.g. ('ctrl','shift','enter').
    Uses keybd_event; the caller must own the foreground (lock held)."""
    names = {'ctrl': 0x11, 'shift': 0x10, 'alt': 0x12, 'enter': 0x0D,
             'esc': 0x1B, 'tab': 0x09, 'space': 0x20}
    for ch in 'abcdefghijklmnopqrstuvwxyz':
        names[ch] = ord(ch.upper())
    downs = []
    for k in keys[:-1]:
        vk = names[k]
        user32.keybd_event(vk, 0, 0, 0)
        downs.append(vk)
        time.sleep(0.05)
    last = names[keys[-1]]
    user32.keybd_event(last, 0, 0, 0)
    time.sleep(0.08)
    user32.keybd_event(last, 0, 2, 0)
    for vk in reversed(downs):
        user32.keybd_event(vk, 0, 2, 0)
        time.sleep(0.05)
    time.sleep(0.3)


def focus(h):
    user32.ShowWindow(h, 5)
    user32.SetForegroundWindow(h)
    time.sleep(0.4)


def foreground():
    return user32.GetForegroundWindow()


def ensure_foreground(h):
    """Make h the foreground window, clicking it if SetForegroundWindow is refused."""
    for _ in range(4):
        if foreground() == h:
            return True
        user32.ShowWindow(h, 9)          # SW_RESTORE
        user32.SetForegroundWindow(h)
        time.sleep(0.4)
        if foreground() == h:
            return True
        # real click on the client area to hand focus over
        r = rect_of(h)
        cx, cy = r.left + (r.right - r.left) // 2, r.top + 40
        user32.SetCursorPos(cx, cy)
        time.sleep(0.15)
        user32.mouse_event(0x0002, 0, 0, 0, 0)
        time.sleep(0.08)
        user32.mouse_event(0x0004, 0, 0, 0, 0)
        time.sleep(0.5)
    return foreground() == h


# --------------------------------------------------------------- menus ---

MF_BYPOSITION = 0x400
MF_STRING = 0x0


def _menu_text(hmenu, pos):
    n = user32.GetMenuStringW(hmenu, pos, None, 0, MF_BYPOSITION)
    if n <= 0:
        return ''
    buf = ctypes.create_unicode_buffer(n + 2)
    user32.GetMenuStringW(hmenu, pos, buf, n + 2, MF_BYPOSITION)
    return buf.value


def menu_tree(hwnd, _menu=None, depth=0):
    hm = _menu if _menu is not None else user32.GetMenu(hwnd)
    out = []
    if not hm:
        return out
    n = user32.GetMenuItemCount(hm)
    for i in range(n):
        txt = _menu_text(hm, i)
        sub = user32.GetSubMenu(hm, i)
        mid = user32.GetMenuItemID(hm, i)
        out.append(dict(pos=i, text=txt, id=mid, submenu=bool(sub),
                        depth=depth, path=None))
        if sub:
            out.extend(menu_tree(hwnd, sub, depth + 1))
    return out


def _walk_menu(hwnd, path):
    """Return (id, caption) for the last path element; raises if not found."""
    hm = user32.GetMenu(hwnd)
    if not hm:
        raise RuntimeError('window has no menu')
    cap = ''
    for step, want in enumerate(path):
        n = user32.GetMenuItemCount(hm)
        found = None
        for i in range(n):
            t = _menu_text(hm, i).replace('&', '')
            if want.lower() in t.lower():
                found = i
                break
        if found is None:
            raise RuntimeError('menu item %r not found at depth %d (have %r)'
                               % (want, step, [_menu_text(hm, i) for i in range(n)]))
        cap = _menu_text(hm, found)
        sub = user32.GetSubMenu(hm, found)
        last = (step == len(path) - 1)
        if last:
            if sub:
                return user32.GetMenuItemID(sub, 0), _menu_text(sub, 0)
            return user32.GetMenuItemID(hm, found), cap
        if not sub:
            raise RuntimeError('menu item %r has no submenu' % want)
        hm = sub
    return 0, cap


def invoke_menu(hwnd, path):
    mid, cap = _walk_menu(hwnd, path)
    if mid in (0, 0xFFFFFFFF):
        raise RuntimeError('menu item has no command id: %r' % (path,))
    user32.PostMessageW(hwnd, 0x0111, mid, 0)   # WM_COMMAND
    time.sleep(0.5)
    return mid, cap


def command(hwnd, mid):
    user32.PostMessageW(hwnd, 0x0111, mid, 0)   # WM_COMMAND
    time.sleep(0.5)


# --------------------------------------------------------------- capture ---

def shot(hwnd, path):
    r = rect_of(hwnd)
    w, h = r.right - r.left, r.bottom - r.top
    if w <= 0 or h <= 0:
        raise RuntimeError('bad window rect %s' % (w, h))
    hdc = user32.GetWindowDC(hwnd)
    mdc = gdi32.CreateCompatibleDC(hdc)
    bmp = gdi32.CreateCompatibleBitmap(hdc, w, h)
    old = gdi32.SelectObject(mdc, bmp)
    user32.PrintWindow(hwnd, mdc, 2)
    bi = BITMAPINFO()
    bi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bi.bmiHeader.biWidth = w
    bi.bmiHeader.biHeight = -h
    bi.bmiHeader.biPlanes = 1
    bi.bmiHeader.biBitCount = 32
    bi.bmiHeader.biCompression = 0
    buf = ctypes.create_string_buffer(w * h * 4)
    gdi32.GetDIBits(mdc, bmp, 0, h, buf, ctypes.byref(bi), 0)
    img = Image.frombuffer('RGB', (w, h), buf, 'raw', 'BGRX', 0, 1)
    img.save(path)
    gdi32.SelectObject(mdc, old)
    gdi32.DeleteObject(bmp)
    gdi32.DeleteDC(mdc)
    user32.ReleaseDC(hwnd, hdc)
    print('[shot] %s %dx%d' % (path, w, h))
    return path


# ------------------------------------------------------------------ close ---

def close(p, timeout=25):
    """Graceful close: WM_CLOSE to the TApplication shell, answer prompts."""
    appw = [w for w in windows(p.pid) if w[1] == 'TApplication']
    if not appw:
        appw = [w for w in windows(p.pid) if w[1] != 'TElWind']
    for h, cl, tx in appw[:1]:
        print('[close] WM_CLOSE to %s %r' % (cl, tx[:60]))
        user32.PostMessageW(h, 0x0010, 0, 0)
    deadline = time.time() + timeout
    while time.time() < deadline:
        if p.poll() is not None:
            print('[close] exited code=%s' % p.returncode)
            return p.returncode
        time.sleep(0.6)
        for h, cl, tx in windows(p.pid):
            if cl in ('TMsgDialog', '#32770'):
                print('[close] prompt %r' % tx[:120])
                dismiss_msgdialog(h)
            elif cl == 'TAboutBox':
                user32.PostMessageW(h, 0x0010, 0, 0)
    print('[close] still running; terminating')
    p.terminate()
    time.sleep(1.0)
    if p.poll() is None:
        p.kill()
    return None

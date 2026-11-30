"""Shared GUI helpers for the EX_PERSIST persistence round-trip test.

Deliberately kept outside tools/ (tools/ is owned by another worker).
"""
import ctypes, ctypes.wintypes as w, os, subprocess, sys, time

user32 = ctypes.WinDLL('user32', use_last_error=True)
ULONG_PTR = ctypes.c_ulonglong if ctypes.sizeof(ctypes.c_void_p) == 8 else ctypes.c_ulong

SM_EXE = r'C:\supermemo\sm19.exe'


class KEYBDINPUT(ctypes.Structure):
    _fields_ = [('wVk', w.WORD), ('wScan', w.WORD), ('dwFlags', w.DWORD),
                ('time', w.DWORD), ('dwExtraInfo', ULONG_PTR)]


class MOUSEINPUT(ctypes.Structure):
    _fields_ = [('dx', w.LONG), ('dy', w.LONG), ('mouseData', w.DWORD),
                ('dwFlags', w.DWORD), ('time', w.DWORD), ('dwExtraInfo', ULONG_PTR)]


class INPUT(ctypes.Structure):
    class _U(ctypes.Union):
        _fields_ = [('ki', KEYBDINPUT), ('mi', MOUSEINPUT)]
    _anonymous_ = ('u',)
    _fields_ = [('type', w.DWORD), ('u', _U)]


def send_unicode(text):
    for ch in text:
        for flags in (4, 4 | 2):
            inp = INPUT(type=1, u=INPUT._U(ki=KEYBDINPUT(0, ord(ch), flags, 0, 0)))
            user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))
            time.sleep(0.01)


def key(vk, up=False, hold=0.05):
    inp = INPUT(type=1, u=INPUT._U(ki=KEYBDINPUT(vk, 0, 2 if up else 0, 0, 0)))
    user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))
    time.sleep(hold)


def tap(vk):
    key(vk)
    key(vk, up=True)


def ctrl(vk):
    key(0x11)
    tap(vk)
    key(0x11, up=True)


def click(x, y):
    user32.SetCursorPos(x, y)
    time.sleep(0.2)
    user32.mouse_event(0x0002, 0, 0, 0, 0)
    time.sleep(0.06)
    user32.mouse_event(0x0004, 0, 0, 0, 0)
    time.sleep(0.3)


def wins(pid=None):
    out = []

    def cb(h, _):
        if not user32.IsWindowVisible(h):
            return True
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(h, t, 512)
        r = w.RECT()
        user32.GetWindowRect(h, ctypes.byref(r))
        owner = w.DWORD()
        user32.GetWindowThreadProcessId(h, ctypes.byref(owner))
        out.append(dict(hwnd=h, cls=b.value, title=t.value,
                        rect=(r.left, r.top, r.right - r.left, r.bottom - r.top),
                        pid=owner.value))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return [x for x in out if pid is None or x['pid'] == pid]


def shot(path):
    ps = (
        "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;"
        "$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;"
        "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height;"
        "$g=[System.Drawing.Graphics]::FromImage($bmp);"
        "$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);"
        "$bmp.Save('" + path.replace('\\', '\\\\') + "',[System.Drawing.Imaging.ImageFormat]::Png)"
    )
    subprocess.run(['powershell', '-NoProfile', '-Command', ps], check=False)


def dialogs(mine, other):
    """Message-box style windows (owned by me, not the main frame)."""
    return [x for x in mine if x['cls'] in ('TMsgDialog', '#32770', 'TQuestionDialog')]


def main_win(mine):
    cands = [x for x in mine if x['cls'] == 'SuperMemo' and x['title']]
    if cands:
        return cands[0]
    elw = [x for x in mine if x['cls'] == 'TElWind']
    if elw:
        return elw[0]
    return None


def launch(coll, wait=12):
    p = subprocess.Popen([SM_EXE, coll], cwd=os.path.dirname(SM_EXE))
    time.sleep(wait)
    return p

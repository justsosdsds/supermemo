# -*- coding: utf-8 -*-
"""Evidence shots for the main-window menu wiring.

Everything is driven the way a user does it:
  * the menu bar is opened with a real mouse click on the label
    (SendInput mouse_event at the label position, window forced topmost),
  * menu items are clicked in the open drop-down,
  * File > Open collection is typed into the real TOpenDialog and confirmed,
  * windows are located by pid + class + title and cropped from a screen grab.

usage: python tools/menu_shots.py [all|menus|nocoll|open|windows]
"""
import ctypes
import ctypes.wintypes as w
import os
import subprocess
import sys
import time

from PIL import ImageGrab

user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)

WORK = r'F:\Projects\逆向\sm19src'
EXE = os.path.join(WORK, 'sm19.exe')
SHOT = os.path.join(WORK, 'shots')
COLL = os.path.join(WORK, 'work', 'coll', 'EXTEST_MENU')
COLL_REL = r'work\coll\EXTEST_MENU'          # typed into the open dialog

MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP = 0x0002, 0x0004
VK_SHIFT, VK_ESC, VK_RIGHT, VK_RETURN = 0x10, 0x1B, 0x27, 0x0D
KEYUP = 2

WIN_X, WIN_Y, WIN_W, WIN_H = 20, 20, 1000, 600
# absolute screen position of the menu-bar labels (window placed at WIN_X/WIN_Y)
MENU_X = {'file': 36, 'edit': 67, 'search': 101, 'learn': 146, 'view': 184,
          'toolkit': 220, 'window': 261, 'help': 295}
MENU_Y = 56


def wins(pid=None):
    out = []

    def cb(h, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(h, b, 256)
        t = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(h, t, 512)
        p = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        r = w.RECT()
        user32.GetWindowRect(h, ctypes.byref(r))
        out.append((h, b.value, t.value, p.value, bool(user32.IsWindowVisible(h)),
                    (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return [x for x in out if pid is None or x[3] == pid]


def force_fg(h):
    fg = user32.GetForegroundWindow()
    tf = user32.GetWindowThreadProcessId(fg, None)
    tid = kernel32.GetCurrentThreadId()
    user32.AttachThreadInput(tid, tf, True)
    user32.SetForegroundWindow(h)
    user32.BringWindowToTop(h)
    user32.AttachThreadInput(tid, tf, False)
    time.sleep(0.3)


def grab_crop(box, out, pad_bottom=0, pad_right=0):
    img = ImageGrab.grab(all_screens=True)
    ox, oy = user32.GetSystemMetrics(76), user32.GetSystemMetrics(77)
    x1, y1, x2, y2 = box
    x1 = max(0, x1 - ox - 6)
    y1 = max(0, y1 - oy - 6)
    x2 = min(img.width, x2 - ox + pad_right)
    y2 = min(img.height, y2 - oy + pad_bottom)
    crop = img.crop((x1, y1, x2, y2))
    crop.save(os.path.join(SHOT, out))
    print('  saved', out, crop.size)
    return crop


def rect_of(h):
    r = w.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return (r.left, r.top, r.right, r.bottom)


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [('biSize', w.DWORD), ('biWidth', w.LONG), ('biHeight', w.LONG),
                ('biPlanes', w.WORD), ('biBitCount', w.WORD),
                ('biCompression', w.DWORD), ('biSizeImage', w.DWORD),
                ('biXPelsPerMeter', w.LONG), ('biYPelsPerMeter', w.LONG),
                ('biClrUsed', w.DWORD), ('biClrImportant', w.DWORD)]


class BITMAPINFO(ctypes.Structure):
    _fields_ = [('bmiHeader', BITMAPINFOHEADER), ('bmiColors', w.DWORD * 3)]


def capture_window(h, out):
    """PrintWindow(PW_RENDERFULLCONTENT) draws the window into its own DC, so a
    window that is covered (the element window overlaps the Learn form) is still
    captured correctly."""
    from PIL import Image
    gdi32 = ctypes.WinDLL('gdi32')
    r = rect_of(h)
    cw, ch = r[2] - r[0], r[3] - r[1]
    hdc = user32.GetDC(h)
    mem = gdi32.CreateCompatibleDC(hdc)
    bmp = gdi32.CreateCompatibleBitmap(hdc, cw, ch)
    old = gdi32.SelectObject(mem, bmp)
    ok = user32.PrintWindow(h, mem, 2)
    gdi32.SelectObject(mem, old)
    bi = BITMAPINFO()
    bi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bi.bmiHeader.biWidth = cw
    bi.bmiHeader.biHeight = -ch
    bi.bmiHeader.biPlanes = 1
    bi.bmiHeader.biBitCount = 32
    bi.bmiHeader.biCompression = 0
    buf = ctypes.create_string_buffer(cw * ch * 4)
    got = gdi32.GetDIBits(mem, bmp, 0, ch, buf, ctypes.byref(bi), 0)
    gdi32.DeleteObject(bmp)
    gdi32.DeleteDC(mem)
    user32.ReleaseDC(h, hdc)
    if not ok or got == 0:
        print('  !! PrintWindow failed for', out)
        return None
    img = Image.frombuffer('RGB', (cw, ch), buf, 'raw', 'BGRX', 0, 1)
    img.save(os.path.join(SHOT, out))
    print('  saved', out, img.size, '(PrintWindow)')
    return img


def click(x, y):
    user32.SetCursorPos(int(x), int(y))
    time.sleep(0.2)
    user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
    time.sleep(0.08)
    user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
    time.sleep(0.6)


def esc():
    user32.keybd_event(VK_ESC, 0, 0, 0)
    user32.keybd_event(VK_ESC, 0, KEYUP, 0)
    time.sleep(0.5)


def key(vk, n=1):
    for _ in range(n):
        user32.keybd_event(vk, 0, 0, 0)
        user32.keybd_event(vk, 0, KEYUP, 0)
        time.sleep(0.25)


def letter(ch):
    vk = user32.VkKeyScanW(ord(ch)) & 0xFF
    user32.keybd_event(vk, 0, 0, 0)
    user32.keybd_event(vk, 0, KEYUP, 0)
    time.sleep(0.3)


def type_text(s):
    for ch in s:
        vk = user32.VkKeyScanW(ord(ch))
        code, shift = vk & 0xFF, (vk >> 8) & 0xFF
        need = bool(shift & 1)
        if need:
            user32.keybd_event(VK_SHIFT, 0, 0, 0)
        user32.keybd_event(code, 0, 0, 0)
        user32.keybd_event(code, 0, KEYUP, 0)
        if need:
            user32.keybd_event(VK_SHIFT, 0, KEYUP, 0)
        time.sleep(0.03)


def open_menu_bar(h, name):
    """Click the File label, then walk the bar with the Right arrow (menu bar
    order: File Edit Search Learn View Toolkit Window Help).  Arrow navigation
    is deterministic; guessing label pixel offsets is not. """
    order = ['file', 'edit', 'search', 'learn', 'view', 'toolkit', 'window', 'help']
    pops = []
    for _ in range(4):
        if user32.GetForegroundWindow() != h:
            force_fg(h)
            time.sleep(0.6)
        click(MENU_X['file'], MENU_Y)
        pops = [x for x in wins() if x[1] == '#32768']
        if pops:
            break
        time.sleep(0.8)
    if not pops:
        print('  !! menu bar did not open for', name)
        return None
    key(VK_RIGHT, order.index(name))
    pops = [x for x in wins() if x[1] == '#32768']
    if not pops:
        print('  !! menu bar did not open for', name)
        return None
    return pops[-1][5]


def kids(h):
    out = []

    def cb(c, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, b, 256)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, bool(user32.IsWindowVisible(c)),
                    (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def set_dialog_path(hdlg, path):
    """Type the collection folder into the dialog's file-name box.

    WM_SETTEXT instead of keystrokes: the workspace path contains CJK characters
    that keybd_event cannot produce.
    """
    box = None
    for c, cls, vis, rc in kids(hdlg):
        if cls == 'Edit' and vis and rc[1] > hdlg_bottom(hdlg) - 120:
            box = c
    if box is None:
        print('  !! file name box not found')
        return False
    user32.SendMessageW(box, 0x000C, 0, ctypes.c_wchar_p(path))   # WM_SETTEXT
    time.sleep(0.3)
    return True


def hdlg_bottom(h):
    r = w.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return r.bottom


def start(args):
    p = subprocess.Popen([EXE] + args, cwd=WORK)
    print('pid', p.pid)
    win = None
    for _ in range(120):
        for x in wins(p.pid):
            if x[4] and x[1] == 'Window' and x[2].startswith('SuperMemo 19 - main'):
                win = x[0]
                break
        if win:
            break
        time.sleep(0.25)
    if not win:
        print('main window not found:', wins(p.pid))
        return p, None
    user32.SetWindowPos(win, w.HWND(-1), WIN_X, WIN_Y, WIN_W, WIN_H, 0x0040)
    force_fg(win)
    time.sleep(1.0)
    return p, win


def stop(p):
    time.sleep(0.3)
    if p.poll() is None:
        p.terminate()
        time.sleep(0.8)
    if p.poll() is None:
        p.kill()
    print('closed pid', p.pid)


# ------------------------------------------------------------------ scenarios
def scenario_menus():
    """File / Learn / View / Toolkit drop-downs with a collection open."""
    p, h = start(['--mainmenu=1', '--open=' + COLL])
    if not h:
        return stop(p)
    grab_crop((WIN_X, WIN_Y, WIN_X + WIN_W, WIN_Y + WIN_H), 'menu_00_main_window.png')
    for key, name in (('file', 'menu_01_file_open.png'),
                      ('learn', 'menu_02_learn_open.png'),
                      ('view', 'menu_03_view_open.png'),
                      ('toolkit', 'menu_04_toolkit_open.png')):
        rect = open_menu_bar(h, key)
        if not rect:
            continue
        grab_crop(rect, name, pad_bottom=10, pad_right=10)
        esc()
    stop(p)


def scenario_nocoll():
    """No collection: Close collection / Learn / Contents are greyed out."""
    p, h = start(['--mainmenu=1'])
    if not h:
        return stop(p)
    for key, name in (('file', 'menu_05_nocollection_file_greyed.png'),
                      ('learn', 'menu_06_nocollection_learn_greyed.png'),
                      ('window', 'menu_07_nocollection_window_greyed.png')):
        rect = open_menu_bar(h, key)
        if not rect:
            continue
        grab_crop(rect, name, pad_bottom=10, pad_right=10)
        esc()
    stop(p)


def scenario_open():
    """File > Open collection, driven through the real dialog: open a collection."""
    p, h = start(['--mainmenu=1'])
    if not h:
        return stop(p)
    rect = open_menu_bar(h, 'file')
    if not rect:
        return stop(p)
    letter('o')                                # File > Open collection
    key(VK_RETURN)
    time.sleep(1.5)
    dlg = None
    for _ in range(40):
        d = [x for x in wins(p.pid) if x[1] == '#32770' and 'pen collection' in x[2]]
        if d:
            dlg = d[0]
            break
        time.sleep(0.3)
    if not dlg:
        print('  !! open dialog not found:', wins(p.pid))
        return stop(p)
    print('  dialog:', dlg[2])
    grab_crop(dlg[5], 'menu_08_open_collection_dialog.png')
    force_fg(dlg[0])
    # (comment dropped)
    # type a real file inside the collection: the dialog accepts it
    # and closes; AskCollectionRoot then folds it back to the folder.
    if not set_dialog_path(dlg[0], os.path.join(COLL, 'collection.ini')):
        return stop(p)
    time.sleep(0.4)
    grab_crop(dlg[5], 'menu_09_open_dialog_typed_path.png')
    buttons = [(c, rc) for c, cls, vis, rc in kids(dlg[0]) if cls == 'Button' and vis]
    # (comment dropped)
    # the typed path is a folder: the first Open enters it, the
    # second Open hands the current folder back to the app
    for attempt in range(2):
        alive = [x for x in wins(p.pid) if x[0] == dlg[0] and x[4]]
        if not alive:
            break
        buttons = [(c, rc) for c, cls, vis, rc in kids(dlg[0]) if cls == 'Button' and vis]
        if not buttons:
            break
        c, rc = buttons[0]                          # open (O)
        click((rc[0] + rc[2]) // 2, (rc[1] + rc[3]) // 2)
        time.sleep(2.0)
    time.sleep(1.5)
    force_fg(h)
    time.sleep(0.8)
    grab_crop((WIN_X, WIN_Y, WIN_X + WIN_W, WIN_Y + WIN_H), 'menu_10_after_open_collection.png')
    ew = [x for x in wins(p.pid) if x[1] == 'Window' and x[2].startswith('Element Window')]
    print('  element window title:', ew[0][2] if ew else '(none)')
    force_fg(h)
    time.sleep(1.0)
    rect = open_menu_bar(h, 'file')            # Close collection must be enabled now
    if rect:
        grab_crop(rect, 'menu_11_file_after_open.png', pad_bottom=10, pad_right=10)
        esc()
    stop(p)


def scenario_windows():
    """Learn > Learn and Window > Contents reached by clicking the real menus."""
    # Learn > Learn
    p, h = start(['--mainmenu=1', '--open=' + COLL])
    if not h:
        return stop(p)
    rect = open_menu_bar(h, 'learn')
    if rect:
        letter('l')                            # first item: Learn
        key(VK_RETURN)
        time.sleep(2.0)
        lf = [x for x in wins(p.pid) if x[1] == 'Window' and x[2].startswith('Learn')]
        if lf:
            force_fg(lf[0][0])
            time.sleep(1.0)
            capture_window(lf[0][0], 'menu_12_learn_form.png')
        else:
            print('  !! Learn window not found:', wins(p.pid))
    stop(p)

    # Window > Contents
    p, h = start(['--mainmenu=1', '--open=' + COLL])
    if not h:
        return stop(p)
    rect = open_menu_bar(h, 'window')
    if rect:
        letter('c')                            # Window > Contents
        key(VK_RETURN)
        time.sleep(2.0)
        ct = [x for x in wins(p.pid) if x[1] == 'Window' and x[2].startswith('Contents')]
        if ct:
            force_fg(ct[0][0])
            time.sleep(1.2)
            capture_window(ct[0][0], 'menu_13_contents_window.png')
            user32.PostMessageW(ct[0][0], 0x0010, 0, 0)   # WM_CLOSE
            time.sleep(1.0)
        else:
            print('  !! Contents window not found:', wins(p.pid))
    stop(p)


if __name__ == '__main__':
    what = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if what in ('all', 'menus'):
        print('== menus'); scenario_menus()
    if what in ('all', 'nocoll'):
        print('== nocoll'); scenario_nocoll()
    if what in ('all', 'open'):
        print('== open'); scenario_open()
    if what in ('all', 'windows'):
        print('== windows'); scenario_windows()

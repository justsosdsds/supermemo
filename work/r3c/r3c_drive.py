# -*- coding: utf-8 -*-
"""Drive the ORIGINAL SuperMemo 19 (C:\\supermemo\\sm19.exe) on a disposable copy.

Safety mirrors tools/shot_orig.ps1:
  * target must exist, must NOT live under C:\\smupermo\\systems\\*
  * basename must not collide with a registered collection
  * after launch <dir>.Kno must appear next to the copy
Subcommands keep one long-running instance and address it by pid.

usage:
  python r3c_drive.py open    <collection>
  python r3c_drive.py windows
  python r3c_drive.py shot    <name>
  python r3c_drive.py rc      <x> <y>            # right click inside TElWind
  python r3c_drive.py lc      <x> <y>            # left click inside TElWind
  python r3c_drive.py keys    down,down,right,return
  python r3c_drive.py text    "some text"
  python r3c_drive.py close
"""
import ctypes
import ctypes.wintypes as w
import json
import os
import subprocess
import sys
import time

user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)

EXE = r'C:\supermemo\sm19.exe'
WORKROOT = r'C:\sm19probe'
STATE = r'F:\Projects\逆向\work\r3c\state.json'
SHOTDIR = r'F:\Projects\逆向\work\r3c\shots'
os.makedirs(SHOTDIR, exist_ok=True)

VK = {
    'down': 0x28, 'up': 0x26, 'left': 0x25, 'right': 0x27, 'return': 0x0D,
    'enter': 0x0D, 'esc': 0x1B, 'tab': 0x09, 'space': 0x20, 'back': 0x08,
    'delete': 0x2E, 'home': 0x24, 'end': 0x23, 'prior': 0x21, 'next': 0x22,
    'f10': 0x79, 'apps': 0x5D, 'shift': 0x10, 'control': 0x11, 'alt': 0x12,
    'a': 0x41, 'c': 0x43, 'v': 0x56, 'x': 0x58, 'z': 0x5A,
}

WM_CLOSE = 0x0010
WM_SETTEXT = 0x000C


def enum_windows(pid=None):
    out = []

    def cb(h, lp):
        p = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        if pid is not None and p.value != pid:
            return True
        cls = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(h, cls, 256)
        txt = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(h, txt, 512)
        r = w.RECT()
        user32.GetWindowRect(h, ctypes.byref(r))
        out.append(dict(hwnd=h, cls=cls.value, title=txt.value, pid=p.value,
                        vis=bool(user32.IsWindowVisible(h)),
                        rect=(r.left, r.top, r.right, r.bottom)))
        return True

    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def enum_children(h):
    out = []

    def cb(c, lp):
        cls = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, cls, 256)
        txt = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(c, txt, 512)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append(dict(hwnd=c, cls=cls.value, title=txt.value,
                        vis=bool(user32.IsWindowVisible(c)),
                        rect=(r.left, r.top, r.right, r.bottom)))
        return True

    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def force_fg(h):
    fg = user32.GetForegroundWindow()
    tf = user32.GetWindowThreadProcessId(fg, None)
    tid = kernel32.GetCurrentThreadId()
    user32.AttachThreadInput(tid, tf, True)
    user32.SetForegroundWindow(h)
    user32.BringWindowToTop(h)
    user32.AttachThreadInput(tid, tf, False)
    time.sleep(0.4)


def click(x, y, button='left'):
    user32.SetCursorPos(int(x), int(y))
    time.sleep(0.15)
    down = 0x0002 if button == 'left' else 0x0008
    up = 0x0004 if button == 'left' else 0x0010
    user32.mouse_event(down, 0, 0, 0, 0)
    time.sleep(0.08)
    user32.mouse_event(up, 0, 0, 0, 0)
    time.sleep(0.35)


def key(vk, hold=0.06):
    scan = user32.MapVirtualKeyW(vk, 0)
    user32.keybd_event(vk, scan, 0, 0)
    time.sleep(hold)
    user32.keybd_event(vk, scan, 2, 0)
    time.sleep(0.18)


def screenshot(name):
    from PIL import ImageGrab
    img = ImageGrab.grab(all_screens=True)
    p = os.path.join(SHOTDIR, name + '.png')
    img.save(p)
    print('shot', p, img.size)
    return p


def elwind(pid):
    ws = [x for x in enum_windows(pid) if x['cls'] == 'TElWind' and x['vis']]
    return ws[0] if ws else None


def save_state(d):
    with open(STATE, 'w', encoding='utf-8') as f:
        json.dump(d, f, ensure_ascii=False, indent=1)


def load_state():
    with open(STATE, encoding='utf-8') as f:
        return json.load(f)


def registered_names():
    names = set()
    sysdir = r'C:\supermemo\systems'
    if os.path.isdir(sysdir):
        for n in os.listdir(sysdir):
            if n.lower().endswith('.kno'):
                names.add(os.path.splitext(n)[0].lower())
    return names


def cmd_open(coll):
    coll = os.path.abspath(coll).rstrip('\\')
    if not os.path.isdir(coll):
        raise SystemExit('no such collection: ' + coll)
    if os.path.exists(os.path.join(coll, 'info', 'ElementInfo.dat')) is False:
        raise SystemExit('not a collection: ' + coll)
    if coll.lower().startswith(r'c:\supermemo\systems'):
        raise SystemExit('refusing to open a pristine original: ' + coll)
    leaf = os.path.basename(coll)
    if leaf.lower() in registered_names():
        raise SystemExit('basename collides with a registered collection: ' + leaf)

    p = subprocess.Popen([EXE, coll], cwd=r'C:\supermemo')
    print('pid', p.pid, 'target', coll)

    # 1) answer the startup confirmation dialogs ("Yes" = first toolbar button)
    seen = 0
    for _ in range(60):
        time.sleep(0.5)
        if p.poll() is not None:
            raise SystemExit('process exited early')
        ws = enum_windows(p.pid)
        for a in [x for x in ws if x['vis'] and x['cls'] == 'TAboutBox']:
            user32.PostMessageW(a['hwnd'], WM_CLOSE, 0, 0)
        dlgs = [x for x in ws if x['vis'] and x['cls'] == 'TMsgDialog']
        if dlgs:
            seen += 1
            if seen >= 2:
                d = dlgs[0]
                force_fg(d['hwnd'])
                kids = [x for x in enum_children(d['hwnd']) if x['cls'] == 'TToolBar']
                if kids:
                    r = kids[0]['rect']
                    click(r[0] + 18, r[1] + 15)
                    print('clicked Yes in', d['title'][:60].replace('\n', ' '))
                break
        else:
            seen = 0

    # 2) wait for the element window
    el = None
    for _ in range(60):
        time.sleep(0.6)
        if p.poll() is not None:
            raise SystemExit('process exited early')
        for d in [x for x in enum_windows(p.pid) if x['vis'] and x['cls'] == 'TMsgDialog']:
            kids = [x for x in enum_children(d['hwnd']) if x['cls'] == 'TToolBar']
            if kids:
                r = kids[0]['rect']
                click(r[0] + 18, r[1] + 15)
                print('answered extra dialog', d['title'][:60].replace('\n', ' '))
        if elwind(p.pid):
            el = elwind(p.pid)
            break
    if not el:
        raise SystemExit('element window never appeared')

    kno = coll + '.Kno'
    if not os.path.exists(kno):
        p.kill()
        raise SystemExit('SAFETY: %s missing -> original opened something else' % kno)
    print('verified registry marker', kno)
    print('element window:', el['title'][:80])

    user32.ShowWindow(el['hwnd'], 5)
    user32.SetWindowPos(el['hwnd'], w.HWND(-1), 80, 40, 1000, 760, 0x0040)
    force_fg(el['hwnd'])
    time.sleep(1.5)
    save_state(dict(pid=p.pid, coll=coll))
    screenshot('01_open')
    for x in enum_windows(p.pid):
        if x['vis']:
            print('  win %-12s %.60s %s' % (x['cls'], x['title'].replace('\n', ' '), x['rect']))


def cmd_windows():
    st = load_state()
    for x in enum_windows(st['pid']):
        if x['vis']:
            print('win %-14s %.70s %s' % (x['cls'], x['title'].replace('\n', ' '), x['rect']))
    for d in [x for x in enum_windows(st['pid']) if x['vis'] and x['cls'] in ('TMsgDialog', 'TElDialog')]:
        print('--- children of', d['cls'], d['title'][:50].replace('\n', ' '))
        for c in enum_children(d['hwnd']):
            print('   %-14s %.60s %s' % (c['cls'], c['title'].replace('\n', ' '), c['rect']))


def cmd_shot(name):
    screenshot(name)


def _click_el(x, y, button):
    st = load_state()
    el = elwind(st['pid'])
    if not el:
        raise SystemExit('no TElWind')
    force_fg(el['hwnd'])
    r = el['rect']
    click(r[0] + int(x), r[1] + int(y), button)
    time.sleep(0.6)


def cmd_rc(x, y):
    _click_el(x, y, 'right')
    screenshot('rc_%s_%s' % (x, y))
    st = load_state()
    for w in enum_windows(st['pid']):
        if w['vis']:
            print('win %-14s %.60s %s' % (w['cls'], w['title'].replace('\n', ' '), w['rect']))


def cmd_lc(x, y):
    _click_el(x, y, 'left')
    screenshot('lc_%s_%s' % (x, y))


def cmd_hover(x, y, wait_ms=1200, shot=None):
    st = load_state()
    el = elwind(st['pid'])
    if el:
        force_fg(el['hwnd'])
    user32.SetCursorPos(int(x), int(y))
    time.sleep(wait_ms / 1000.0)
    tips = [w for w in enum_windows(st['pid']) if w['vis'] and w['cls'] in ('tooltips_class32', 'TToolTip')]
    for t in tips:
        print('tooltip:', t['cls'], repr(t['title']), t['rect'])
    if shot:
        screenshot(shot)


def cmd_keys(seq):
    st = load_state()
    el = elwind(st['pid'])
    menu_open = any(x['cls'] == '#32768' for x in enum_windows(st['pid']))
    if el and not menu_open:
        force_fg(el['hwnd'])
    else:
        print('menu is open -> keys go to the tracked menu')
    for name in seq.split(','):
        name = name.strip().lower()
        if not name:
            continue
        if name not in VK:
            raise SystemExit('unknown key ' + name)
        key(VK[name])
        print('key', name)
    time.sleep(0.6)


def cmd_text(s):
    for ch in s:
        if ch == '\n':
            key(VK['return'])
        else:
            vk = user32.VkKeyScanW(ord(ch))
            if vk == -1:
                continue
            vk &= 0xff
            shift = (user32.VkKeyScanW(ord(ch)) >> 8) & 1
            if shift:
                user32.keybd_event(VK['shift'], user32.MapVirtualKeyW(VK['shift'], 0), 0, 0)
            key(vk, 0.03)
            if shift:
                user32.keybd_event(VK['shift'], user32.MapVirtualKeyW(VK['shift'], 0), 2, 0)
            time.sleep(0.02)


def cmd_close():
    st = load_state()
    pid = st['pid']
    ws = [x for x in enum_windows(pid) if x['vis'] and x['title']]
    # close any dialog first
    for d in [x for x in enum_windows(pid) if x['vis'] and x['cls'] in ('TMsgDialog', 'TElDialog')]:
        user32.PostMessageW(d['hwnd'], WM_CLOSE, 0, 0)
        time.sleep(0.5)
    ws = [x for x in enum_windows(pid) if x['vis'] and x['title']]
    if ws:
        user32.PostMessageW(ws[0]['hwnd'], WM_CLOSE, 0, 0)
        print('WM_CLOSE ->', ws[0]['cls'], ws[0]['title'][:60])
    for _ in range(40):
        time.sleep(0.25)
        try:
            if not any(x['pid'] == pid for x in enum_windows()):
                print('closed cleanly')
                return
        except Exception:
            pass
    import subprocess as sp
    sp.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
    print('killed')


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'open':
        cmd_open(sys.argv[2])
    elif cmd == 'windows':
        cmd_windows()
    elif cmd == 'shot':
        cmd_shot(sys.argv[2])
    elif cmd == 'rc':
        cmd_rc(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == 'lc':
        cmd_lc(int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == 'hover':
        cmd_hover(int(sys.argv[2]), int(sys.argv[3]),
                  int(sys.argv[4]) if len(sys.argv) > 4 else 1200,
                  sys.argv[5] if len(sys.argv) > 5 else None)
    elif cmd == 'keys':
        cmd_keys(sys.argv[2])
    elif cmd == 'text':
        cmd_text(sys.argv[2])
    elif cmd == 'close':
        cmd_close()
    else:
        raise SystemExit('unknown command ' + cmd)

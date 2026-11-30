"""Final evidence shots: parent element, contents tree, cloze item (Q + A).

Windows are located by class (TElWind / TContents) and cropped precisely from a
full-screen grab, so no hard-coded screen coordinates are needed.

usage: python final_shots.py <collection-dir>
"""
import ctypes
import ctypes.wintypes as w
import os
import re
import subprocess
import sys
import time

from PIL import Image

user32 = ctypes.WinDLL('user32', use_last_error=True)
SHOTDIR = r'F:\Projects\逆向\sm19src\shots'
GRAB = os.path.join(SHOTDIR, '_grab.png')
GRAB_PS = (
    "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;"
    "$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;"
    "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height;"
    "$g=[System.Drawing.Graphics]::FromImage($bmp);"
    "$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);"
    "$bmp.Save('" + GRAB + "',[System.Drawing.Imaging.ImageFormat]::Png)"
)
WM_COMMAND = 0x0111
WM_MOUSEMOVE, WM_LBUTTONDOWN, WM_LBUTTONUP = 0x0200, 0x0201, 0x0202


def wins():
    out = []

    def cb(h, _):
        if user32.IsWindowVisible(h):
            b = ctypes.create_unicode_buffer(256)
            user32.GetClassNameW(h, b, 256)
            t = ctypes.create_unicode_buffer(512)
            user32.GetWindowTextW(h, t, 512)
            pid = ctypes.c_ulong()
            user32.GetWindowThreadProcessId(h, ctypes.byref(pid))
            out.append((h, b.value, t.value, pid.value))
        return True
    user32.EnumWindows(ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def kids(h):
    out = []

    def cb(c, _):
        b = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(c, b, 256)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, (r.left, r.top, r.right, r.bottom)))
        return True
    user32.EnumChildWindows(h, ctypes.WINFUNCTYPE(ctypes.c_bool, w.HWND, w.LPARAM)(cb), 0)
    return out


def rect_of(h):
    r = w.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return (r.left, r.top, r.right, r.bottom)


def grab():
    subprocess.run(['powershell', '-NoProfile', '-Command', GRAB_PS], check=False)
    return Image.open(GRAB).convert('RGB')


def save_crop(img, box, name):
    im = img.crop(box)
    p = os.path.join(SHOTDIR, name)
    im.save(p)
    print('saved', name, im.size)


def click(h, x, y, dbl=False):
    lp = ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    user32.PostMessageW(h, WM_MOUSEMOVE, 0, lp)
    time.sleep(0.1)
    user32.PostMessageW(h, WM_LBUTTONDOWN, 1, lp)
    time.sleep(0.05)
    user32.PostMessageW(h, WM_LBUTTONUP, 0, lp)
    if dbl:
        time.sleep(0.05)
        user32.PostMessageW(h, 0x0203, 1, lp)
        time.sleep(0.05)
        user32.PostMessageW(h, WM_LBUTTONUP, 0, lp)
    time.sleep(1.2)


def main():
    coll = os.path.abspath(sys.argv[1])
    ini = os.path.join(coll, 'collection.ini')
    data = open(ini, 'rb').read().decode('latin-1')
    data, n = re.subn(r'Default Element=\d+', 'Default Element=2', data)
    open(ini, 'wb').write(data.encode('latin-1'))
    print('Default Element -> 2 (%d)' % n)

    exe = r'C:\supermemo\sm19.exe'
    p = subprocess.Popen([exe, coll], cwd=os.path.dirname(exe))
    print('pid', p.pid)

    el = cont = tree = None
    for _ in range(60):
        time.sleep(1.0)
        mine = [x for x in wins() if x[3] == p.pid]
        for x in mine:
            if x[1] in ('TMsgDialog', '#32770'):
                # 对话框的按钮是一个 owner-draw 的 TToolBar，只有点它才会关
                for h, cl, rc in kids(x[0]):
                    if cl == 'TToolBar':
                        lp = (14 << 16) | 30
                        user32.PostMessageW(h, WM_MOUSEMOVE, 0, lp)
                        time.sleep(0.1)
                        user32.PostMessageW(h, WM_LBUTTONDOWN, 1, lp)
                        time.sleep(0.08)
                        user32.PostMessageW(h, WM_LBUTTONUP, 0, lp)
                        time.sleep(1.2)
                        print('dismissed dialog', x[2][:40])
        e = [x for x in mine if x[1] == 'TElWind']
        c = [x for x in mine if x[1] == 'TContents']
        if e and c:
            el, cont = e[0], c[0]
            for h, cl, rc in kids(cont[0]):
                if cl == 'TVirtualStringTree':
                    tree = (h, rc)
            if tree:
                break
    if not el:
        print('no element window')
        p.terminate()
        return 1

    time.sleep(2.5)
    img = grab()
    save_crop(img, rect_of(el[0]), 'cloze_parent_element.png')
    print('element title:', el[2][:90])

    if tree:
        th, rc = tree
        click(th, 14, 14)                 # expand root
        click(th, 33, 37)                 # expand slot2
        img = grab()
        save_crop(img, rect_of(cont[0]), 'cloze_contents_tree.png')
        click(th, 80, 61, dbl=True)       # open first child (Cloze Item)
        time.sleep(1.5)
        img = grab()
        save_crop(img, rect_of(el[0]), 'cloze_item_question_answer.png')
        print('element title:', [x[2][:90] for x in wins()
                                 if x[3] == p.pid and x[1] == 'TElWind'])

    time.sleep(0.5)
    p.terminate()
    time.sleep(1.5)
    if p.poll() is None:
        p.kill()
    print('closed', p.pid)
    return 0


if __name__ == '__main__':
    sys.exit(main())

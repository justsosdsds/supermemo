"""Open the reviewed copy with the ORIGINAL SuperMemo 19 and prove it accepts it.

- points collection.ini's Default Element at the card we reviewed
- launches C:\\supermemo\\sm19.exe on the copy
- dismisses any report/dialog the original shows (and prints its text)
- grabs the element window (class TElWind) and the whole desktop
- prints the element window title (which carries Int / AF / reps in the original)

usage: python learn_verify_original.py <copy-dir> <card-slot> [out-prefix]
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


def wins():
    out = []

    def cb(h, _):
        if user32.IsWindowVisible(h):
            b = ctypes.create_unicode_buffer(256)
            user32.GetClassNameW(h, b, 256)
            t = ctypes.create_unicode_buffer(1024)
            user32.GetWindowTextW(h, t, 1024)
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
        t = ctypes.create_unicode_buffer(1024)
        user32.GetWindowTextW(c, t, 1024)
        r = w.RECT()
        user32.GetWindowRect(c, ctypes.byref(r))
        out.append((c, b.value, t.value, (r.left, r.top, r.right, r.bottom)))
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


def hash_of(path):
    import hashlib
    if not os.path.exists(path):
        return 'MISSING'
    return hashlib.sha256(open(path, 'rb').read()).hexdigest()[:16]


def dismiss(h):
    """A TMsgDialog keeps its buttons in an owner-draw TToolBar (No / Copy / Cancel).
    WM_CLOSE is ignored, so click the leftmost button ('No') with a real mouse
    message posted to the toolbar."""
    bars = [k for k in kids(h) if k[1] == 'TToolBar']
    if not bars:
        user32.PostMessageW(h, 0x0010, 0, 0)
        time.sleep(0.6)
        return
    bar = bars[0][0]
    for x in (22, 100, 190):                 # No, Copy, Cancel
        lp = ((14 & 0xFFFF) << 16) | (x & 0xFFFF)
        user32.PostMessageW(bar, 0x0200, 0, lp)
        time.sleep(0.08)
        user32.PostMessageW(bar, 0x0201, 1, lp)
        time.sleep(0.06)
        user32.PostMessageW(bar, 0x0202, 0, lp)
        time.sleep(0.8)
        if not user32.IsWindowVisible(h):
            print('   dialog dismissed by click at x=%d' % x)
            break


def main():
    coll = os.path.abspath(sys.argv[1])
    slot = sys.argv[2] if len(sys.argv) > 2 else '2'
    prefix = sys.argv[3] if len(sys.argv) > 3 else 'learn_05_original'

    ini = os.path.join(coll, 'collection.ini')
    data = open(ini, 'rb').read().decode('latin-1')
    data, n = re.subn(r'Default Element=\d+', 'Default Element=' + slot, data)
    open(ini, 'wb').write(data.encode('latin-1'))
    print('collection.ini: Default Element -> %s (%d substitution(s))' % (slot, n))

    ei = os.path.join(coll, 'info', 'ElementInfo.dat')
    rh = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    before = (hash_of(ei), hash_of(rh))
    print('before: ElementInfo=%s RepetitionHistory=%s' % before)

    exe = r'C:\supermemo\sm19.exe'
    p = subprocess.Popen([exe, coll], cwd=os.path.dirname(exe))
    print('original pid', p.pid)

    el = None
    dialogs_seen = []
    for _ in range(80):
        time.sleep(1.0)
        if p.poll() is not None:
            print('original exited early, code', p.returncode)
            break
        mine = [x for x in wins() if x[3] == p.pid]
        for h, cl, text, _pid in mine:
            if cl in ('TMsgDialog', '#32770'):
                dialogs_seen.append((cl, text))
                print('DIALOG [%s] %r' % (cl, text[:300]))
                for ch, ccl, ctext, cr in kids(h):
                    print('   child [%s] %r rect=%s' % (ccl, ctext[:160], cr))
                dismiss(h)
        live = [x for x in wins() if x[3] == p.pid]
        els = [x for x in live if x[1] == 'TElWind']
        still = [x for x in live if x[1] in ('TMsgDialog', '#32770')]
        if els and not still:
            # several TElWind windows can exist; take the largest one
            def area(x):
                l, t, r, b = rect_of(x[0])
                return (r - l) * (b - t)
            els.sort(key=area, reverse=True)
            el = els[0]
            break

    if not el:
        print('no element window; dialogs seen:', dialogs_seen)
        if p.poll() is None:
            p.terminate()
        return 1

    time.sleep(4.0)
    print('element window title:', el[2])
    out = os.path.join(SHOTDIR, prefix + '_element.png')
    # PrintWindow-based grab: the desktop may carry another SuperMemo instance's
    # dialog on top of ours, a screen crop would pick it up.
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                             'shot_win.ps1'),
                        '-TargetPid', str(p.pid),
                        '-Out', out,
                        '-TitleMatch', el[2][:30]],
                       capture_output=True, text=True)
    print('shot_win:', (r.stdout or '').strip(), (r.stderr or '').strip()[:200])
    if os.path.exists(out):
        print('saved', out, Image.open(out).size)

    # also keep the whole contents tree window if it is open
    for h, cl, text, _pid in wins():
        if _pid == p.pid and cl == 'TContents':
            im2 = grab().crop(rect_of(h))
            out2 = os.path.join(SHOTDIR, prefix + '_contents.png')
            im2.save(out2)
            print('saved', out2, im2.size)

    time.sleep(0.5)
    p.terminate()
    time.sleep(1.5)
    if p.poll() is None:
        p.kill()
    after = (hash_of(ei), hash_of(rh))
    print('after : ElementInfo=%s RepetitionHistory=%s' % after)
    print('element record untouched by the original:', after[0] == before[0])
    print('closed original pid', p.pid, 'dialogs:', len(dialogs_seen))
    return 0


if __name__ == '__main__':
    sys.exit(main())

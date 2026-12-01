# -*- coding: utf-8 -*-
"""Add a PrintWindow-based capture to tools/menu_shots.py so a window that is
covered by the element window is still captured correctly."""
import io

P = r'F:\Projects\逆向\sm19src\tools\menu_shots.py'
s = io.open(P, encoding='utf-8').read()

anchor = "def click(x, y):"
assert s.count(anchor) == 1

NEW = '''class BITMAPINFOHEADER(ctypes.Structure):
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


def click(x, y):'''

s = s.replace(anchor, NEW)

s = s.replace("""            force_fg(lf[0][0])
            time.sleep(0.8)
            grab_crop(lf[0][5], 'menu_12_learn_form.png')""",
              """            force_fg(lf[0][0])
            time.sleep(1.0)
            capture_window(lf[0][0], 'menu_12_learn_form.png')""")
s = s.replace("""            force_fg(ct[0][0])
            time.sleep(1.2)
            grab_crop(ct[0][5], 'menu_13_contents_window.png')""",
              """            force_fg(ct[0][0])
            time.sleep(1.2)
            capture_window(ct[0][0], 'menu_13_contents_window.png')""")

io.open(P, 'w', encoding='utf-8', newline='\n').write(s)
print('patched capture_window')

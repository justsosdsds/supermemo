# -*- coding: utf-8 -*-
import io

P = r'F:\Projects\逆向\sm19src\tools\menu_shots.py'
s = io.open(P, encoding='utf-8').read()
anchor = "class BITMAPINFOHEADER(ctypes.Structure):"
assert s.count(anchor) == 1
s = s.replace(anchor, '''def rect_of(h):
    r = w.RECT()
    user32.GetWindowRect(h, ctypes.byref(r))
    return (r.left, r.top, r.right, r.bottom)


class BITMAPINFOHEADER(ctypes.Structure):''')
io.open(P, 'w', encoding='utf-8', newline='\n').write(s)
print('added rect_of')

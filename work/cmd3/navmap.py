# -*- coding: utf-8 -*-
"""Map TContents rows -> element numbers (TElDataWind title shows 'Type #N: caption')."""
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

name = sys.argv[1] if len(sys.argv) > 1 else 'T_NAV'
coll = cd3.fresh_copy(name, r'C:\sm19probe\T_DLG')
cd3.lock('acquire', purpose='nav map')
try:
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    time.sleep(7)
    cd3.settle(p.pid, tag=name)
    elw = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind'][0]
    print('default elw title=%r' % cd3.txt(elw))

    def data_title():
        for h in cd3.top_windows(p.pid):
            if cd3.cls(h) == 'TElDataWind':
                return cd3.txt(h)
        return None

    print('default data title=%r' % data_title())
    cont = cd3.find_window(p.pid, 'TContents', 5)
    r = cd3.rect(cont)
    print('contents rect=%s' % (r,))
    try:
        from PIL import ImageGrab
        ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(
            os.path.join(cd3.WORK, 'T_NAV_contents.png'))
    except Exception as e:
        print('shot failed', e)
    cd3.force_foreground(cont)
    time.sleep(0.5)
    for row in range(1, 9):
        x = r[0] + 60
        y = r[1] + 28 + 10 + (row - 1) * 18
        cd3.click_screen(x, y, pause=1.0, dbl=True)
        time.sleep(0.8)
        print('row %d -> elw=%r data=%r' % (row, cd3.txt(elw)[:60], data_title()))
    print('close rc=', cd3.close_clean(p, elw))
finally:
    cd3.lock('release')

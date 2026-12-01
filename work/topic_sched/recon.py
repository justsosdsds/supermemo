# -*- coding: utf-8 -*-
"""Recon: what does the original learning UI look like for a Topic?

Copy EXTEST -> C:\\sm19learn\\R1, point Default Element at topic slot 2,
launch, screenshot, click the big Learn button, screenshot, Enter, screenshot.
"""
import os
import re
import shutil
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gui

BASE = r'C:\supermemo\systems\EXTEST'
DST = r'C:\sm19learn\R1'
SHOTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'shots')
os.makedirs(SHOTS, exist_ok=True)


def copy_coll(src, dst):
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    kno = src + '.Kno'
    if os.path.exists(kno):
        shutil.copy2(kno, dst + '.Kno')
    ini = os.path.join(dst, 'collection.ini')
    d = open(ini, 'rb').read().decode('latin-1')
    d, n = re.subn(r'Default Element=\d+', 'Default Element=2', d)
    open(ini, 'wb').write(d.encode('latin-1'))
    print('[copy] %s -> %s (Default Element subs=%d)' % (src, dst, n))


def main():
    gui.lock('acquire', purpose='topic recon')
    try:
        copy_coll(BASE, DST)
        p, el = gui.launch(DST)
        gui.focus(el)
        gui.shot(el, os.path.join(SHOTS, 'r1_00_open.png'))
        print('--- children of TElWind ---')
        for c, cc, ct, cr in gui.children(el):
            if cc in ('TBitBtn', 'TButton', 'TToolBar', 'TPanel', 'TLabel',
                      'TTabControl', 'TStaticText', 'TEdit'):
                print('  [%s] %r rect=(%d,%d,%d,%d)' % (cc, ct[:60], cr.left, cr.top,
                                                        cr.right, cr.bottom))
        # click the big Learn button
        b = gui.find_child(el, 'TBitBtn', 'Learn')
        print('learn button:', b[:3] if b else None)
        if b:
            gui.click_child(b[0])
            time.sleep(1.5)
            gui.settle(p, seconds=8, quiet=1.5)
            gui.shot(el, os.path.join(SHOTS, 'r1_01_after_learn.png'))
            print('[windows]', [(w[1], w[2][:50]) for w in gui.windows(p.pid)])
        # Enter once
        gui.post_key(el, 'Return', gap_ms=500)
        time.sleep(1.5)
        gui.settle(p, seconds=4)
        gui.shot(el, os.path.join(SHOTS, 'r1_02_after_enter.png'))
        # Escape
        gui.post_key(el, 'Escape', gap_ms=400)
        time.sleep(1.5)
        gui.settle(p, seconds=4)
        gui.shot(el, os.path.join(SHOTS, 'r1_03_after_esc.png'))
        gui.close(p)
    finally:
        gui.lock('release')


if __name__ == '__main__':
    main()

# -*- coding: utf-8 -*-
"""Discover two mechanisms in one lock session:
  P1: Ctrl+G (Go to element number) - what dialog, children, can we type a number?
  P2: right-click on the element window - which popup menu, can we navigate it?
"""
import ctypes
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    pass
from PIL import ImageGrab

WORK = cd3.WORK
out = os.path.join(WORK, 'probe_gui')
os.makedirs(out, exist_ok=True)


def shot(name, h=None):
    try:
        if h is None:
            ImageGrab.grab().save(os.path.join(out, name + '.png'))
        else:
            r = cd3.rect(h)
            ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(
                os.path.join(out, name + '.png'))
        print('  shot', name)
    except Exception as e:
        print('  shot failed', e)


def settle(p):
    cd3.settle(p.pid, log=print)


def open_coll(name):
    coll = cd3.fresh_copy(name, r'C:\sm19probe\PRIS')
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    print('== %s pid=%d' % (name, p.pid))
    time.sleep(8)
    settle(p)
    time.sleep(1)
    elw = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    print('  windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)])
    return p, (elw[0] if elw else None)


cd3.lock('acquire', purpose='discover goto + popup')
try:
    # ---------------- P1: Ctrl+G
    p, elw = open_coll('T_P1')
    try:
        cd3.force_foreground(elw)
        time.sleep(0.5)
        cd3.key_combo(['ctrl', 'g'], pause=2.0)
        time.sleep(1)
        print('P1 windows after ctrl+g: %r' % [(cd3.cls(h), cd3.txt(h)[:40], cd3.rect(h))
                                               for h in cd3.top_windows(p.pid)])
        dlgs = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) not in
                ('TElWind', 'TContents', 'TApplication', 'TStatBar', 'Internet Explorer_Hidden',
                 'TCustomHintWindow', 'TElDataWind')]
        for d in dlgs:
            print('  dlg %s %r kids=%r' % (cd3.cls(d), cd3.txt(d)[:120],
                                            [(cd3.cls(c), cd3.txt(c)[:40], cd3.rect(c))
                                             for c in cd3.children(d)]))
            shot('p1_dlg_%s' % cd3.cls(d), d)
        # type element number 4 into first edit and accept
        if dlgs:
            d = dlgs[0]
            edits = [c for c in cd3.children(d) if cd3.cls(c) in ('TEdit', 'TMaskEdit')]
            print('  edits=%r' % [(cd3.cls(c), cd3.txt(c), cd3.rect(c)) for c in edits])
            cd3.force_foreground(d)
            time.sleep(0.3)
            if edits:
                r = cd3.rect(edits[0])
                cd3.click_screen(r[0] + 20, r[1] + 10)
                cd3.key_combo(['ctrl', 'a'], pause=0.2)
                cd3.type_text('4')
                time.sleep(0.3)
            cd3.key_press(cd3.VK['enter'], 2.5)
            print('  after enter: elw title=%r windows=%r' % (
                cd3.txt(elw) if elw else None,
                [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)]))
            shot('p1_after')
    finally:
        print('P1 close rc=', cd3.close_clean(p, elw))

    # ---------------- P2: right-click popup menu
    p, elw = open_coll('T_P2')
    try:
        cd3.force_foreground(elw)
        time.sleep(0.5)
        r = cd3.rect(elw)
        cx, cy = r[0] + r[2] // 2, r[1] + 120
        cd3.click_screen(cx, cy, pause=0.3)          # focus the text component
        # real right click
        cd3.user32.SetCursorPos(cx, cy)
        time.sleep(0.2)
        cd3.user32.mouse_event(0x0008, 0, 0, 0, 0)   # RBUTTONDOWN
        time.sleep(0.1)
        cd3.user32.mouse_event(0x0010, 0, 0, 0, 0)   # RBUTTONUP
        time.sleep(1.2)
        print('P2 windows after right-click: %r' % [(cd3.cls(h), cd3.txt(h)[:40],
                                                     cd3.rect(h)) for h in cd3.top_windows(p.pid)])
        shot('p2_popup')
        # keyboard: down once then right to open first submenu, screenshot
        cd3.key_press(cd3.VK['down'], 0.4)
        shot('p2_popup_down')
        cd3.key_press(cd3.VK['right'], 1.0)
        shot('p2_popup_right')
        print('P2 windows after down/right: %r' % [(cd3.cls(h), cd3.txt(h)[:40], cd3.rect(h))
                                                   for h in cd3.top_windows(p.pid)])
        cd3.key_press(cd3.VK['esc'], 0.5)
        cd3.key_press(cd3.VK['esc'], 0.5)
    finally:
        print('P2 close rc=', cd3.close_clean(p, elw))
finally:
    cd3.lock('release')

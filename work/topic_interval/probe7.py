# -*- coding: utf-8 -*-
"""Probe 7: open the Learning submenu and screenshot it so the real item order
in this sm19 build is visible (the extracted DFM may not match the runtime)."""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402
from PIL import ImageGrab

SHOTS = os.path.join(HERE, 'shots')
user32 = gui.user32


def post_vk(h, vk):
    user32.PostMessageW(h, 0x0100, vk, 0)
    time.sleep(0.08)
    user32.PostMessageW(h, 0x0101, vk, 0)
    time.sleep(0.2)


def main():
    name = 'TIV_PROBE7'
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe7')
    p = None
    try:
        coll = rig.make_copy(name)
        rig.prep(coll, {7: 1})
        rig.set_default_element(coll, 7)
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.settle(p, seconds=8, quiet=2.0)
        gui.focus(el)
        time.sleep(0.5)
        lp = ((20 & 0xFFFF) << 16) | (1200 & 0xFFFF)
        user32.PostMessageW(el, 0x0204, 2, lp)
        time.sleep(0.12)
        user32.PostMessageW(el, 0x0205, 0, lp)
        time.sleep(1.0)
        pop = None
        for h, cl, tx in gui.windows(None, only_visible=True):
            if cl == '#32768':
                pop = h
        print('popup', pop)
        if pop:
            post_vk(pop, 0x28)   # Down -> Learning
            post_vk(pop, 0x27)   # Right -> open submenu
            time.sleep(0.8)
            ImageGrab.grab().save(os.path.join(SHOTS, name + '_submenu.png'))
            print('saved submenu shot')
            # move down a few times and shoot again
            post_vk(pop, 0x28)
            time.sleep(0.5)
            ImageGrab.grab().save(os.path.join(SHOTS, name + '_submenu2.png'))
            user32.PostMessageW(pop, 0x0100, 0x1B, 0)
            user32.PostMessageW(pop, 0x0101, 0x1B, 0)
            time.sleep(0.8)
        gui.settle(p, seconds=3, quiet=1.0)
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)


if __name__ == '__main__':
    main()

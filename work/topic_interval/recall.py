# -*- coding: utf-8 -*-
"""One more attempt at the post-Done 'Remember' reactivation: open the element
context menu, go to Learning, then use the accelerator letter of 'Re&member'
('e') instead of counting items (the runtime order differs from the DFM)."""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402
import driver  # noqa: E402

user32 = gui.user32
SRC = r'C:\sm19probe\TIV_DONE1'


def post_vk(h, vk):
    user32.PostMessageW(h, 0x0100, vk, 0)
    time.sleep(0.08)
    user32.PostMessageW(h, 0x0101, vk, 0)
    time.sleep(0.2)


def main():
    gui.lock('acquire', owner=rig.OWNER, purpose='topic recall')
    p = None
    try:
        coll = rig.make_copy('TIV_RECALL1', src=SRC)
        before = rig.read_state(coll)
        print('BEFORE', json.dumps(rig.summary(before, {7, 9})))
        p, el = rig.launch(coll)
        time.sleep(0.8)
        driver.dismiss_dialogs(p)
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
            post_vk(pop, 0x28)          # Learning
            post_vk(pop, 0x27)          # open submenu
            time.sleep(0.4)
            post_vk(pop, ord('E'))      # accelerator of Re&member
            time.sleep(0.4)
            post_vk(pop, 0x0D)          # Enter
            time.sleep(1.6)
            driver.dismiss_dialogs(p)
            gui.focus(el)
            time.sleep(0.5)
            print('title after', repr(gui.win_text(el)[:70]))
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('AFTER ', json.dumps(rig.summary(after, {7, 9})))
    print('NEW HIST:', [r for r in after['hist'][before['n_hist']:]])


if __name__ == '__main__':
    main()

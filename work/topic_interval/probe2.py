# -*- coding: utf-8 -*-
"""Probe 2: find the readable status panel, test keyboard shortcut delivery
(Ctrl+Shift+H) and the Execute-repetition chord (Ctrl+Shift+R), and inspect
the modal dialogs that appear after a repetition."""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402

SHOTS = os.path.join(HERE, 'shots')
os.makedirs(SHOTS, exist_ok=True)


def status_panel(p):
    for h, cl, tx in gui.windows(p.pid):
        if cl == 'TStatBar':
            for c, cc, ct, cr in gui.children(h):
                if 'Int=' in (ct or ''):
                    return c, ct
    return None, None


def wdump(p, tag):
    print('WINDOWS[%s]:' % tag)
    for h, cl, tx in gui.windows(p.pid):
        print('   %-22s %r' % (cl, tx[:70]))
        if cl in ('TMsgDialog', '#32770'):
            for c, cc, ct, cr in gui.children(h):
                print('        child %-14s %r rect=(%d,%d,%d,%d)' %
                      (cc, ct[:60], cr.left, cr.top, cr.right, cr.bottom))


def main():
    name = 'TIV_PROBE2'
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe2')
    p = None
    try:
        coll = rig.make_copy(name)
        rig.prep(coll, {7: 1, 9: 4})
        rig.set_default_element(coll, 7)
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
        gui.settle(p, seconds=8, quiet=2.0)
        gui.focus(el)
        time.sleep(0.5)
        ph, ptxt = status_panel(p)
        print('PANEL hwnd=%r text=%r' % (ph, ptxt))

        print('=== test Ctrl+Shift+H (repetition history) ===')
        gui.ensure_foreground(el)
        gui.real_key_combo(['ctrl', 'shift', 'h'])
        time.sleep(1.5)
        wdump(p, 'after ctrl+shift+h')
        for h, cl, tx in gui.windows(p.pid):
            if cl not in ('TElWind', 'TStatBar', 'TContents', 'TApplication',
                          'Internet Explorer_Hidden', 'TCustomHintWindow'):
                try:
                    gui.shot(h, os.path.join(SHOTS, name + '_hist.png'))
                except Exception as e:
                    print('shot fail', e)
                gui.real_key_combo(['esc'])
                time.sleep(0.5)
        gui.settle(p, seconds=3, quiet=1.0)
        gui.focus(el)
        time.sleep(0.3)

        print('=== test Ctrl+Shift+R (execute repetition) ===')
        gui.ensure_foreground(el)
        print('fg is el?', gui.foreground() == el)
        gui.real_key_combo(['ctrl', 'shift', 'r'])
        time.sleep(1.5)
        wdump(p, 'after ctrl+shift+r')
        gui.shot(el, os.path.join(SHOTS, name + '_after_r.png'))
        print('panel now:', repr(gui.win_text(ph) if ph else None))
        gui.settle(p, seconds=5, quiet=1.2)
        gui.focus(el)
        time.sleep(0.5)
        print('panel after settle:', repr(gui.win_text(ph) if ph else None))

        print('=== fallback: click Learn then Next repetition ===')
        b = gui.find_child(el, 'TBitBtn', 'Learn')
        print('learn button', bool(b))
        if b:
            gui.click_child(b[0])
            time.sleep(1.6)
            wdump(p, 'after click learn')
            gui.shot(el, os.path.join(SHOTS, name + '_learn.png'))
            nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
            print('next rep button', bool(nb))
            if nb:
                gui.click_child(nb[0])
                time.sleep(1.8)
                wdump(p, 'after next repetition click')
                gui.shot(el, os.path.join(SHOTS, name + '_after_click.png'))
                print('panel now:', repr(gui.win_text(ph) if ph else None))
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)


if __name__ == '__main__':
    main()

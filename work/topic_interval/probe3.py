# -*- coding: utf-8 -*-
"""Probe 3: which chord is 'Execute repetition'? Also locate the readable
TStatBar panel and test the big Learn button as the authoritative fallback."""
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402

SHOTS = os.path.join(HERE, 'shots')
os.makedirs(SHOTS, exist_ok=True)
STANDARD = {'TElWind', 'TStatBar', 'TContents', 'TApplication',
            'Internet Explorer_Hidden', 'TCustomHintWindow'}


def all_windows(p):
    return gui.windows(p.pid)


def status_panel(p, tries=6):
    for _ in range(tries):
        for h, cl, tx in all_windows(p):
            if cl == 'TStatBar':
                for c, cc, ct, cr in gui.children(h):
                    if 'Int=' in (ct or ''):
                        return c, ct
        time.sleep(0.4)
    return None, None


def parse(st):
    d = {}
    for k, pat in (('iv', r'Int=(\d+)'), ('pos', r'Posit=(-?\d+)'),
                   ('last', r'Last=\[([^\]]*)\]'), ('next', r'Next=\[([^\]]*)\]'),
                   ('reps', r'(\d+) rep')):
        m = re.search(pat, st or '')
        if m:
            d[k] = m.group(1) if k in ('last', 'next') else int(m.group(1))
    return d


def close_dialogs(p, tag):
    n = 0
    for h, cl, tx in all_windows(p):
        if cl in STANDARD:
            continue
        print('   dialog %-22s %r' % (cl, tx[:70]))
        gui.shot(h, os.path.join(SHOTS, 'dlg_%s_%d.png' % (tag, n)))
        b = gui.find_child(h, 'TBitBtn', 'Cancel')
        if b:
            gui.click_child(b[0])
            print('     clicked Cancel')
        else:
            gui.ensure_foreground(h)
            gui.real_key_combo(['esc'])
            print('     sent Esc')
        n += 1
        time.sleep(0.8)
    return n


def main():
    name = 'TIV_PROBE3'
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe3')
    p = None
    before = None
    try:
        coll = rig.make_copy(name)
        rig.prep(coll, {7: 1})
        rig.set_default_element(coll, 7)
        before = rig.read_state(coll)
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
        gui.settle(p, seconds=8, quiet=2.0)
        gui.focus(el)
        time.sleep(0.5)
        print('WINDOWS at start:', [(w[1], w[2][:40]) for w in all_windows(p)])
        ph, ptxt = status_panel(p)
        print('PANEL hwnd=%r text=%r' % (ph, ptxt))
        for chord in (['ctrl', 'j'], ['ctrl', 'r'], ['ctrl', 'shift', 'r']):
            tag = '_'.join(chord)
            print('=== chord %r ===' % (chord,))
            try:
                gui.ensure_foreground(el)
                gui.real_key_combo(chord)
            except Exception as exc:
                print('   chord failed: %r' % (exc,))
                continue
            time.sleep(1.6)
            ws = [(w[1], w[2][:50]) for w in all_windows(p)]
            print('   windows:', ws)
            print('   panel:', repr(gui.win_text(ph) if ph else None))
            close_dialogs(p, tag)
            time.sleep(0.6)
            gui.focus(el)
            print('   panel after close:', repr(gui.win_text(ph) if ph else None))
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('BEFORE', json.dumps(rig.summary(before, {7}), ensure_ascii=False))
    print('AFTER ', json.dumps(rig.summary(after, {7}), ensure_ascii=False))
    print('NEW HIST:')
    for r in after['hist'][before['n_hist']:]:
        print('  ', r['elem'], 'rep', r['rep'], 'actual', r['actual'],
              'grade', r['grade'], 'tail', r['tail'])


if __name__ == '__main__':
    main()

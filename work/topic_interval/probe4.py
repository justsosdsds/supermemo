# -*- coding: utf-8 -*-
"""Probe 4: what does the interval dialog opened by Ctrl+Shift+R / Ctrl+J show?
If IntervalEdit is pre-filled with the *proposed new* interval, that is the
Execute-repetition dialog and gives us an exact in-session readout."""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402

SHOTS = os.path.join(HERE, 'shots')


def find_dialog(p, cls):
    for h, cl, tx in gui.windows(p.pid):
        if cl == cls:
            return h, cl, tx
    return None, None, None


def dump_dialog(h):
    out = []
    for c, cc, ct, cr in gui.children(h):
        try:
            txt = gui.win_text(c)
        except Exception:
            txt = ''
        out.append(dict(cls=cc, text=txt, wm_text=ct))
    return out


def try_chord(p, el, chord):
    gui.ensure_foreground(el)
    gui.real_key_combo(chord)
    time.sleep(1.4)
    dialogs = [(h, cl, tx) for h, cl, tx in gui.windows(p.pid)
               if cl not in ('TElWind', 'TStatBar', 'TContents', 'TApplication',
                             'Internet Explorer_Hidden', 'TCustomHintWindow',
                             'THintWindow', 'SysShadow')]
    print('CHORD %r -> dialogs %r' % (chord, [(d[1], d[2][:50]) for d in dialogs]))
    for h, cl, tx in dialogs:
        if cl == 'TGetIntervalDlg':
            print('  dialog children:')
            for c in dump_dialog(h):
                print('    %-14s wm_text=%r win_text=%r' % (c['cls'], c['text'][:60], c['wm_text'][:60]))
            # read the two TEdits explicitly
            for c, cc, ct, cr in gui.children(h):
                if cc == 'TEdit':
                    print('    TEdit text=%r' % (gui.win_text(c),))
            try:
                gui.shot(h, os.path.join(SHOTS, 'probe4_%s.png' % '_'.join(chord)))
            except Exception as exc:
                print('    shot failed', exc)
        cb = gui.find_child(h, 'TBitBtn', 'Cancel')
        if cb:
            gui.click_child(cb[0])
            print('  clicked Cancel')
        else:
            gui.ensure_foreground(h)
            gui.real_key_combo(['esc'])
            print('  sent Esc')
        time.sleep(0.8)


def main():
    name = 'TIV_PROBE4'
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe4')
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
        print('PANEL', repr(gui.win_text(el)))
        try_chord(p, el, ['ctrl', 'shift', 'r'])
        try_chord(p, el, ['ctrl', 'j'])
        try_chord(p, el, ['ctrl', 'm'])   # Remember
        gui.settle(p, seconds=3, quiet=1.0)
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('BEFORE', json.dumps(rig.summary(before, {7}), ensure_ascii=False))
    print('AFTER ', json.dumps(rig.summary(after, {7}), ensure_ascii=False))


if __name__ == '__main__':
    main()

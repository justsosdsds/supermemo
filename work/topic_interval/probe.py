# -*- coding: utf-8 -*-
"""Probe: can we (a) read the scheduling state from the TStatBar panel text,
(b) chain repetitions with Ctrl+Shift+R in one session, (c) navigate with Ctrl+G."""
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


def find_panel(hwnd):
    """The TStatBar child TPanel carrying 'Int=...'."""
    bar = None
    for c, cc, ct, cr in gui.children(hwnd):
        if cc == 'TPanel' and 'Int=' in (ct or ''):
            return c, ct
    # search one level deeper
    for c, cc, ct, cr in gui.children(hwnd):
        if cc == 'TStatBar':
            for c2, cc2, ct2, cr2 in gui.children(c):
                if 'Int=' in (ct2 or ''):
                    return c2, ct2
    return None, None


def status_all(p):
    out = []
    for h, cl, tx in gui.windows(p.pid):
        if cl == 'TStatBar':
            for c, cc, ct, cr in gui.children(h):
                out.append((cc, ct))
    return out


def parse(status):
    """' Int=1 Priority=90% (Posit=10) Last=[Nov 30, 2026] Next=[Dec 01, 2026] 1 rep'"""
    import re
    d = {}
    m = re.search(r'Int=(\d+)', status or '')
    if m:
        d['iv'] = int(m.group(1))
    m = re.search(r'Posit=(-?\d+)', status or '')
    if m:
        d['pos'] = int(m.group(1))
    m = re.search(r'Last=\[([^\]]*)\]', status or '')
    if m:
        d['last'] = m.group(1)
    m = re.search(r'Next=\[([^\]]*)\]', status or '')
    if m:
        d['next'] = m.group(1)
    m = re.search(r'(\d+) rep', status or '')
    if m:
        d['reps'] = int(m.group(1))
    return d


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'TIV_PROBE1'
    n_force = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    goto = sys.argv[3] if len(sys.argv) > 3 else None
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe')
    p = None
    try:
        coll = rig.make_copy(name)
        rt = rig.titles(coll)
        rig.prep(coll, {7: 1})
        rig.set_default_element(coll, 7)
        before = rig.read_state(coll)
        print('BEFORE', json.dumps(rig.summary(before, {7}), ensure_ascii=False))
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
        gui.settle(p, seconds=8, quiet=2.0)
        gui.focus(el)
        time.sleep(0.5)
        print('TITLE', repr(gui.win_text(el)))
        ph, ptxt = find_panel(el)
        print('PANEL hwnd=%r text=%r' % (ph, ptxt))
        gui.shot(el, os.path.join(SHOTS, name + '_0.png'))
        rows = []
        for i in range(n_force):
            t0 = gui.win_text(el)
            print('--- force %d: title=%r status=%r' % (i, t0, gui.win_text(ph) if ph else None))
            if not gui.ensure_foreground(el):
                print('ABORT: no foreground')
                break
            gui.real_key_combo(['ctrl', 'shift', 'r'])
            time.sleep(1.0)
            gui.settle(p, seconds=6, quiet=1.2)
            gui.focus(el)
            time.sleep(0.5)
            st = gui.win_text(ph) if ph else ''
            print('    after-force status=%r title=%r' % (st, gui.win_text(el)))
            rows.append(dict(step=i, title_before=t0, status=st, parsed=parse(st)))
            gui.shot(el, os.path.join(SHOTS, name + '_f%d.png' % i))
        if goto:
            print('--- goto %s' % goto)
            gui.real_key_combo(['ctrl', 'g'])
            time.sleep(1.2)
            ws = gui.windows(p.pid)
            print('windows:', [(w[1], w[2][:60]) for w in ws])
            dlg = [w for w in ws if w[1].startswith('T') and w[1] not in
                   ('TElWind', 'TStatBar', 'TContents', 'TApplication')]
            print('candidate dialogs:', dlg)
            for h, cl, tx in dlg:
                for c, cc, ct, cr in gui.children(h):
                    print('   child', cc, repr(ct), cr)
        json.dump(rows, open(os.path.join(HERE, 'probe_%s.json' % name), 'w'),
                  ensure_ascii=False, indent=1)
    finally:
        if p is not None:
            rc = rig.close(p)
            print('CLOSED', rc)
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('AFTER', json.dumps(rig.summary(after, {7}), ensure_ascii=False))
    print('NEW HIST:')
    for r in after['hist'][before['n_hist']:]:
        print('  ', r['elem'], 'rep', r['rep'], 'actual', r['actual'],
              'grade', r['grade'], 'tail', r['tail'])


if __name__ == '__main__':
    main()

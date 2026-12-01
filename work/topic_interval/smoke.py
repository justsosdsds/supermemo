# -*- coding: utf-8 -*-
"""Smoke test: prove the rig drives the original and that several due topics are
iterated in one Learn session. Also dumps the win32 menu tree (for Forget)."""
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


def dump_windows(p):
    out = {}
    for h, cl, tx in gui.windows(p.pid):
        tree = gui.menu_tree(h)
        rec = dict(cls=cl, title=tx, hwnd='0x%x' % h, children=[])
        for c, cc, ct, cr in gui.children(h):
            rec['children'].append(dict(cls=cc, text=ct[:80],
                                        rect=[cr.left, cr.top, cr.right, cr.bottom]))
        if tree:
            rec['menu'] = tree
        out['%s|%s' % (cl, tx[:60])] = rec
    return out


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'TIV_SMOKE1'
    mode = sys.argv[2] if len(sys.argv) > 2 else 'one'
    fp0 = rig.fingerprint_systems()
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval smoke')
    p = None
    before = None
    targets = {}
    coll = None
    try:
        coll = rig.make_copy(name)
        rt = rig.titles(coll)
        if mode == 'one':
            targets = {7: 1}
        else:
            targets = {2: 1, 7: 1, 5: 4, 9: 4, 10: 10, 6: 30}
        rig.prep(coll, targets)
        rig.set_default_element(coll, sorted(targets)[0])
        before = rig.read_state(coll)
        print('BEFORE', json.dumps(rig.summary(before, targets), ensure_ascii=False))
        print('TITLES', json.dumps({s: rt[s] for s in targets}, ensure_ascii=False))
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
        n = gui.settle(p, seconds=12, quiet=2.5)
        print('EXTRA SETTLE dialogs=%d' % n)
        gui.focus(el)
        time.sleep(0.5)
        gui.shot(el, os.path.join(SHOTS, name + '_settled.png'))
        wdump = dump_windows(p)
        json.dump(wdump, open(os.path.join(HERE, 'win_%s.json' % name), 'w'),
                  ensure_ascii=False, indent=1)
        for k, v in wdump.items():
            print('WIN', k, 'menu_items=%d children=%d' %
                  (len(v.get('menu') or []), len(v['children'])))
        gui.shot(el, os.path.join(SHOTS, name + '_open.png'))
        tmap = {s: rt[s] for s in targets}
        clicks, seen = rig.learn_session(p, el, tmap, max_clicks=12,
                                         shots=os.path.join(SHOTS, name), tag='s')
        print('SEEN_TITLES', json.dumps(seen, ensure_ascii=False))
        print('CLICKS', json.dumps(clicks, ensure_ascii=False))
    finally:
        if p is not None:
            rig.close(p)
            print('CLOSED rc=%r' % (p.poll(),))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('AFTER', json.dumps(rig.summary(after, targets), ensure_ascii=False))
    print('NEW HIST RECORDS:')
    for r in after['hist'][before['n_hist']:]:
        print('  ', r['elem'], 'rep', r['rep'], 'actual', r['actual'],
              'grade', r['grade'], 'tail', r['tail'],
              'when', rig.from_ole(r['when']))
    fp1 = rig.fingerprint_systems()
    d = rig.diff_fingerprint(fp0, fp1)
    print('SYSTEMS CHANGED:', len(d))
    for x in d[:10]:
        print('  ', x)


if __name__ == '__main__':
    main()

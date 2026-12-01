# -*- coding: utf-8 -*-
"""Analyse every recorded Topic repetition step.

For each step:  old (+16 before), new (+16 after), AF0 (+28 before), AF1 (+28
after), ratio (+34 after).  Prints J = new - ceil(old*AF0) and fits AF1 against
(AF0, ratio)."""
import glob
import json
import math
import os
import struct
import sys

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W  # noqa: E402
import sm_afactor  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')
ROOT = r'C:\sm19probe'


def read_step(coll, slot):
    p = W.paths(coll)
    info = open(p['info'], 'rb').read()
    els = W.parse_elements(info)
    rec = els[slot - 1]['raw']
    return dict(
        reps=struct.unpack_from('<H', rec, 12)[0],
        iv=struct.unpack_from('<H', rec, 16)[0],
        af=sm_afactor.decode_af(rec[28:34]),
        ratio=sm_afactor.decode_af(rec[34:40]))


def load_driver_steps():
    """driver out/*.json holds per-round before/after summaries."""
    steps = []
    for fn in sorted(glob.glob(os.path.join(OUT, '*.json'))):
        if fn.endswith('_summary.json') or 'PROBE' in os.path.basename(fn):
            continue
        base = os.path.basename(fn)[:-5]
        try:
            hist = json.load(open(fn, encoding='utf-8'))
        except Exception:
            continue
        if not isinstance(hist, list):
            continue
        coll = os.path.join(ROOT, base)
        for rec in hist:
            r = rec.get('round')
            for slot_s, b in (rec.get('before') or {}).items():
                slot = int(slot_s)
                a = (rec.get('after') or {}).get(slot_s)
                if not a:
                    continue
                steps.append(dict(set=base, round=r, slot=slot,
                                  reps0=b['reps'], old=b['iv'], new=a['iv'],
                                  af0=b['af'], af1=a['af'],
                                  ratio=a['ratio'], reps1=a['reps']))
    return steps


def load_prior_steps():
    """One-step experiments from the earlier rig (after states only)."""
    rows = []
    for name in sorted(os.listdir(r'C:\sm19learn')):
        coll = os.path.join(r'C:\sm19learn', name)
        if not os.path.isdir(coll):
            continue
        try:
            st = read_step(coll, 7)
        except Exception:
            continue
        rows.append((name, st))
    return rows


def main():
    steps = load_driver_steps()
    print('driver steps:', len(steps))
    rows = []
    for s in steps:
        if s['new'] <= 0 or s['old'] <= 0:
            continue
        ceil_v = math.ceil(s['old'] * s['af0']) if s['af0'] else None
        J = s['new'] - ceil_v if ceil_v is not None else None
        r = s['new'] / s['old']
        rows.append((s['set'], s['round'], s['slot'], s['old'], s['new'],
                     s['af0'], s['af1'], r, J))
    rows.sort(key=lambda x: (x[3], x[5], x[4]))
    print('%-10s %3s %4s %5s %5s %18s %18s %8s %3s'
          % ('set', 'rnd', 'slot', 'old', 'new', 'AF0', 'AF1', 'ratio', 'J'))
    for x in rows:
        print('%-10s %3d %4d %5d %5d %18.12f %18.12f %8.4f %3s'
              % (x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7], x[8]))
    # J statistics
    from collections import Counter
    c = Counter(x[8] for x in rows)
    print('J distribution:', dict(sorted(c.items(), key=lambda kv: (kv[0] is None, kv[0]))))
    # AF1 vs ratio for each AF0
    print('\nAF1 by (AF0, ratio):')
    for x in sorted(rows, key=lambda y: (y[5], y[7])):
        print('  AF0=%.9f ratio=%.6f -> AF1=%.12f  d=%.9f'
              % (x[5], x[7], x[6], x[6] - x[5]))


if __name__ == '__main__':
    main()

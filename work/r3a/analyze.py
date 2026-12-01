# -*- coding: utf-8 -*-
"""Summarise every R3A experiment JSON into the tables used by the report."""
import glob
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(pat):
    out = []
    for p in sorted(glob.glob(os.path.join(HERE, pat))):
        try:
            out.append((os.path.basename(p), json.load(open(p, encoding='utf-8'))))
        except Exception as exc:
            print('!! %s: %r' % (p, exc))
    return out


def hist_row(hexstr):
    return bytes.fromhex(hexstr)


def main():
    print('=' * 78)
    print('TASKS 1+3  (t13_*.json)')
    print('=' * 78)
    rows = []
    for name, d in load('t13_*.json'):
        ok = not d.get('error') and d.get('new_item_rows')
        print('\n%s  grades=%r  clean_close=%r  errors=%r'
              % (name, d.get('grades'), d.get('clean_close'), d.get('errors')))
        print('  history before: %d rows' % d.get('hist_before_n', -1))
        for s, f in sorted((d.get('F_by_slot') or {}).items()):
            if not isinstance(f, dict):
                continue
            print('  slot %-2s grade=%-8s AF_out=%.15f  F=%.15f  %s'
                  % (s, f['grade'], f['af_out'], f['F'],
                     'PRIMARY' if f['grade'] == 'Fail(2)' else 'control'))
        for r in d.get('new_item_rows') or []:
            print('  row %-3d elem=%-2d %-8s b24=%3d u25=%5d b27=%3d i27=%d  %s'
                  % (r['row'], r['elem'], r.get('grade'), r['b24'], r['u25'],
                     r['b27'], r['i27'], r['hex']))
            if ok:
                rows.append(dict(src=name, **r))

    # byte-diff between rows that differ ONLY in grade
    print('\n--- byte positions that change when the grade changes ---')
    by_elem = {}
    for r in rows:
        by_elem.setdefault(r['elem'], []).append(r)
    diffs = {}
    for elem, rs in by_elem.items():
        for i in range(len(rs)):
            for j in range(i + 1, len(rs)):
                a, b = rs[i], rs[j]
                if a['grade'] == b['grade']:
                    continue
                ra, rb = hist_row(a['hex']), hist_row(b['hex'])
                d = [k for k in range(39) if ra[k] != rb[k]]
                key = (a['grade'], b['grade'])
                print('  elem %d  %-8s vs %-8s -> differing offsets %r  (%r vs %r)'
                      % (elem, a['grade'], b['grade'], d,
                         [ra[k] for k in d], [rb[k] for k in d]))
                diffs.setdefault(tuple(d), []).append((elem, a['grade'], b['grade']))
    print('\n  offset-set histogram:', {k: len(v) for k, v in diffs.items()})

    print('\n' + '=' * 78)
    print('TASK 2  (t2_*.json)')
    print('=' * 78)
    for name, d in load('t2_*.json'):
        print('\n%s  slots=%r noprep=%r  runs=%d'
              % (name, d.get('slots'), d.get('noprep'), len(d.get('runs', []))))
        for r in d.get('runs', []):
            order = [c.get('slot') for c in r.get('clicks', [])]
            js = {s: v.get('j') for s, v in (r.get('per_slot') or {}).items()
                  if v.get('clicked')}
            ivs = {s: (v.get('iv'), v.get('iv_out')) for s, v in
                   (r.get('per_slot') or {}).items() if v.get('clicked')}
            print('  %-10s ok=%r clean=%r order=%r J=%r iv(old->new)=%r %s'
                  % (r['name'], not r.get('error'), r.get('clean_close'), order,
                     js, ivs, r.get('error') or ''))


main()

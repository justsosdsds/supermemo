# -*- coding: utf-8 -*-
"""Read the exact post-run scheduling state of every prior topic experiment
(C:\\sm19learn\\*) so the AF' values can be fitted without 6-decimal rounding."""
import os
import struct
import sys

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W  # noqa: E402
import sm_afactor  # noqa: E402

ROOT = r'C:\sm19learn'
SLOT = 7

rows = []
for name in sorted(os.listdir(ROOT)):
    coll = os.path.join(ROOT, name)
    if not os.path.isdir(coll):
        continue
    p = W.paths(coll)
    try:
        info = open(p['info'], 'rb').read()
    except OSError:
        continue
    els = W.parse_elements(info)
    if len(els) < SLOT:
        continue
    r = els[SLOT - 1]['raw']
    reps = struct.unpack_from('<H', r, 12)[0]
    iv = struct.unpack_from('<H', r, 16)[0]
    af = sm_afactor.decode_af(r[28:34])
    ratio = sm_afactor.decode_af(r[34:40])
    rows.append((name, reps, iv, af, ratio))

print('%-4s %5s %4s %18s %14s' % ('name', 'reps', 'iv', 'AF', 'ratio'))
for row in rows:
    print('%-4s %5d %4d %18.12f %14.9f' % row)

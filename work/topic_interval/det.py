# -*- coding: utf-8 -*-
"""Determinism test: repeat the SAME single-step input N times on fresh copies
and compare (new interval, new AF, ratio). If identical -> deterministic rule;
if they differ -> genuine randomisation (and we can estimate the distribution)."""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import driver  # noqa: E402
import rig  # noqa: E402

N = int(sys.argv[1]) if len(sys.argv) > 1 else 5
SLOT = int(sys.argv[2]) if len(sys.argv) > 2 else 7
START = int(sys.argv[3]) if len(sys.argv) > 3 else 1
PREFIX = sys.argv[4] if len(sys.argv) > 4 else 'TIV_DET'

rows = []
for i in range(N):
    name = '%s_%d' % (PREFIX, i)
    hist = driver.run_set(name, {SLOT: START}, 1)
    rec = hist[0]
    b = rec['before'][SLOT]
    a = rec['after'][SLOT]
    rows.append(dict(run=i, old=b['iv'], af0=b['af'], new=a['iv'],
                     af1=a['af'], ratio=a['ratio'], reps=a['reps'],
                     clicks=len(rec['clicks'])))
    print('RESULT %s run=%d old=%d af0=%.9f -> new=%d af1=%.9f ratio=%.6f reps=%d clicks=%d'
          % (name, i, b['iv'], b['af'], a['iv'], a['af'], a['ratio'], a['reps'],
             len(rec['clicks'])))

with open(os.path.join(HERE, 'out', PREFIX + '_summary.json'), 'w') as f:
    json.dump(rows, f, indent=1)
print('SUMMARY', json.dumps(rows))

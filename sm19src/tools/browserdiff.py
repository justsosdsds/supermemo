# -*- coding: utf-8 -*-
"""Diff the uBrowser grid dump against an independent decode of EXTEST.

Ground truth comes from tools/browserexpect.py (raw ElementInfo.dat /
contents.dat / Text.rtx), the other side is the TAB dump that
uBrowser.GridDump writes (what the TStringGrid actually displays).
"""
import subprocess
import sys
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = sys.argv[1] if len(sys.argv) > 1 else r"C:\supermemo\systems\EXTEST"
DUMP = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, '..', 'work', 'browser_selftest.txt')

# ---- ground truth ---------------------------------------------------------
out = subprocess.run([sys.executable, os.path.join(HERE, 'browserexpect.py'), ROOT],
                     capture_output=True, text=True, encoding='utf-8').stdout
truth = {}
for line in out.splitlines():
    f = line.split('\t')
    if len(f) < 13 or f[0] == 'slot':
        continue
    truth[int(f[0])] = dict(slot=int(f[0]), kind=f[1], titleId=int(f[2]), title=f[3],
                            reps=int(f[4]), interval=float(f[5]), af=float(f[6]),
                            ordinal=float(f[7]), direct=int(f[11]), desc=int(f[12]))

# ---- grid dump ------------------------------------------------------------
rows = []
in_section = False
for line in open(DUMP, encoding='latin-1'):
    line = line.rstrip('\n')
    if line.startswith('## 1)'):
        in_section = True
        continue
    if in_section and line.startswith('#'):
        continue
    if in_section and line.startswith('row\t'):
        continue
    if in_section and not line:
        break
    if in_section:
        f = line.split('\t')
        if len(f) < 13:
            continue
        rows.append(dict(row=int(f[0]), no=int(f[1]), kind=f[2], title=f[3],
                         reps=int(f[4]), interval=float(f[5]), af=float(f[6]),
                         ordinal=float(f[7]), kids=int(f[8]), desc=int(f[9]),
                         slot=int(f[10]), titleId=int(f[11]), contchild=int(f[12])))

print('grid rows: %d   live elements in raw data: %d'
      % (len(rows), sum(1 for v in truth.values() if v['titleId'] >= 0)))

hdr = ('row', 'no', 'slot', 'type', 'reps', 'interval', 'af', 'ordinal', 'kids', 'desc', 'title')
print('%-4s %-4s %-5s %-8s %-5s %-8s %-7s %-8s %-5s %-5s %s' % hdr)
bad = 0
for r in rows:
    t = truth.get(r['slot'])
    if t is None:
        print('row %d: slot %d not in raw data' % (r['row'], r['slot']))
        bad += 1
        continue
    problems = []
    if r['kind'] != t['kind']:
        problems.append('type %s!=%s' % (r['kind'], t['kind']))
    if r['reps'] != t['reps']:
        problems.append('reps %d!=%d' % (r['reps'], t['reps']))
    if abs(r['interval'] - t['interval']) > 1e-9:
        problems.append('interval %g!=%g' % (r['interval'], t['interval']))
    if abs(r['af'] - t['af']) > 5e-4:
        problems.append('af %.3f!=%.3f' % (r['af'], t['af']))
    if abs(r['ordinal'] - t['ordinal']) > 1e-9:
        problems.append('ordinal %g!=%g' % (r['ordinal'], t['ordinal']))
    if r['kids'] != t['direct']:
        problems.append('kids %d!=%d' % (r['kids'], t['direct']))
    if r['desc'] != t['desc']:
        problems.append('desc %d!=%d' % (r['desc'], t['desc']))
    if r['titleId'] != t['titleId']:
        problems.append('titleId %d!=%d' % (r['titleId'], t['titleId']))
    if r['title'] != t['title'][:60]:
        problems.append('title mismatch')
    if r['no'] != r['row']:
        problems.append('tree index %d!=row %d' % (r['no'], r['row']))
    status = 'OK' if not problems else 'MISMATCH ' + '; '.join(problems)
    if problems:
        bad += 1
    print('%-4d %-4d %-5d %-8s %-5d %-8g %-7.3f %-8g %-5d %-5d %s'
          % (r['row'], r['no'], r['slot'], r['kind'], r['reps'], r['interval'],
             r['af'], r['ordinal'], r['kids'], r['desc'], status))

print()
print('rows compared: %d, mismatches: %d' % (len(rows), bad))
sys.exit(1 if bad else 0)

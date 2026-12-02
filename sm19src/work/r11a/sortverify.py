# -*- coding: utf-8 -*-
"""Verify the uBrowser sort dumps produced by --browser-sort / --browser-log.

For each dump:
  * read the header (# collection=... sortcol=N asc=1)
  * read the row table (slot + the 10 R11-A key columns appended by GridDump)
  * check the key that belongs to that sortcol is monotonic in the direction
    the dump claims
  * print the slot order so the orders can be compared between columns.
"""
import glob
import io
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# sortcol -> (column name in the dump, ascending?)
SORTCOLS = {
    9:  ('priority', None),
    10: ('nextdue', None),
    11: ('lastrep', None),
    12: ('diff', True),
    13: ('fi', True),
    14: ('firstrep', True),
    15: ('post', False),
    16: ('r', True),
    17: ('stab', True),
    18: ('ufactor', True),
    19: ('fsize', False),
    20: ('tsize', False),
    21: ('lapses', False),
}


def load(path):
    header = None
    cols = None
    rows = []
    for line in io.open(path, encoding='latin-1'):
        line = line.rstrip('\n')
        if line.startswith('#'):
            if 'sortcol=' in line:
                header = line
            continue
        f = line.split('\t')
        if not f:
            continue
        if f[0] == 'row':
            cols = f
            continue
        if cols is None or len(f) != len(cols):
            continue
        d = {}
        for k, v in zip(cols, f):
            d[k] = v
        rows.append(d)
    return header, cols, rows


def main():
    pattern = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'sort_*.txt')
    files = sorted(glob.glob(pattern))
    if not files:
        print('no dumps match', pattern)
        return 1
    orders = {}
    bad = 0
    for path in files:
        header, cols, rows = load(path)
        if header is None:
            print('%-28s NO HEADER' % os.path.basename(path))
            bad += 1
            continue
        sortcol = int(header.split('sortcol=')[1].split()[0])
        asc = header.split('asc=')[1].split()[0] == '1'
        name = os.path.basename(path)
        order = [int(r['slot']) for r in rows]
        orders[name] = order
        if sortcol not in SORTCOLS:
            print('%-28s sortcol=%d (tree order) slots=%s' % (name, sortcol, order))
            continue
        col, _ = SORTCOLS[sortcol]
        if col not in cols:
            print('%-28s MISSING COLUMN %s' % (name, col))
            bad += 1
            continue
        vals = [float(r[col]) for r in rows]
        ok = True
        for i in range(1, len(vals)):
            if asc and vals[i - 1] > vals[i] + 1e-9:
                ok = False
            if (not asc) and vals[i - 1] < vals[i] - 1e-9:
                ok = False
        status = 'OK' if ok else 'NOT MONOTONIC'
        if not ok:
            bad += 1
        print('%-28s sortcol=%-2d %-6s asc=%-5s %s' %
              (name, sortcol, col, asc, status))
        print('    slots : %s' % order)
        print('    %-7s: %s' % (col, ','.join('%.6g' % v for v in vals)))
    print()
    uniq = {}
    for name, order in orders.items():
        uniq.setdefault(tuple(order), []).append(name)
    print('%d dumps, %d distinct slot orders' % (len(orders), len(uniq)))
    for order, names in uniq.items():
        print('  %s  <- %s' % (list(order), ', '.join(names)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())

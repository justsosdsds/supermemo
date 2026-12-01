# -*- coding: utf-8 -*-
"""Byte-level diff of two snapshots made by run.py (snaps/<name>).

usage: diff.py <snapA> <snapB> [--full]
Compares file hashes, then for known files decodes the differences:
ElementInfo.dat (per slot / per field), int32 arrays, RepetitionHistory.dat,
collection.ini.
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

KNOWN_ARRAYS = ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub',
                'history.sub', 'priority.sub', 'repetitions.dat',
                'subsets/learn.sub', 'workload.dat')


def read(p):
    with open(p, 'rb') as f:
        return f.read()


def hdiff(a, b, label):
    da, db = read(a), read(b)
    print('%s size %d -> %d' % (label, len(da), len(db)))
    n = min(len(da), len(db))
    runs = []
    i = 0
    while i < n:
        if da[i] != db[i]:
            j = i
            while j < n and da[j] != db[j]:
                j += 1
            runs.append((i, j))
            i = j
        else:
            i += 1
    for (s, e) in runs[:60]:
        print('  +%-4d..%-4d  %s -> %s' % (
            s, e - 1, ' '.join('%02x' % x for x in da[s:e]),
            ' '.join('%02x' % x for x in db[s:e])))
    if len(runs) > 60:
        print('  ... %d runs total' % len(runs))
    return runs


def elem_diff(a, b):
    da, db = read(a), read(b)
    print('ElementInfo.dat size %d -> %d (%d -> %d slots)' % (
        len(da), len(db), len(da) // cd3.DIM, len(db) // cd3.DIM))
    n = min(len(da), len(db)) // cd3.DIM
    for i in range(n):
        ra = da[i * cd3.DIM:(i + 1) * cd3.DIM]
        rb = db[i * cd3.DIM:(i + 1) * cd3.DIM]
        if ra == rb:
            continue
        sa = cd3.element_summary(ra, i)
        sb = cd3.element_summary(rb, i)
        print(' slot %d (%s -> %s, titleTextId %s -> %s, elemID %d)' % (
            i + 1, sa['type'], sb['type'], sa['titleTextId'], sb['titleTextId'],
            sb['elemID']))
        for off in range(cd3.DIM):
            if ra[off] == rb[off]:
                continue
            name, fmt, start, ln = cd3.field_at(off)
            va = cd3.decode_field(fmt, ra[start:start + ln], start) if fmt else None
            vb = cd3.decode_field(fmt, rb[start:start + ln], start) if fmt else None
            print('   +%-3d %-20s field[%d..%d]  %02x -> %02x   %s -> %s' % (
                off, name, start, start + ln - 1, ra[off], rb[off], va, vb))
    if len(da) != len(db):
        print('  tail: %r' % db[n * cd3.DIM:].hex())


def array_diff(a, b, rel):
    da = read(a)
    db = read(b)
    print('%s size %d -> %d' % (rel, len(da), len(db)))
    va = list(struct.unpack('<%di' % (len(da) // 4), da))
    vb = list(struct.unpack('<%di' % (len(db) // 4), db))
    print('  %r -> %r' % (va, vb))
    if len(va) == len(vb):
        for i, (x, y) in enumerate(zip(va, vb)):
            if x != y:
                print('  [%d] %d -> %d' % (i, x, y))


def hist_diff(a, b):
    da, db = read(a), read(b)
    print('RepetitionHistory.dat size %d -> %d (%d -> %d records)' % (
        len(da), len(db), len(da) // 39, len(db) // 39))
    if len(db) > len(da):
        for i in range(len(da) // 39, len(db) // 39):
            r = db[i * 39:(i + 1) * 39]
            print('  new rec %d: %s' % (i, r.hex()))
            print('    id=%d rep=%d +8=%d when=%.6f +24=%d +25=%04x +27=%d' % (
                struct.unpack_from('<i', r, 0)[0],
                struct.unpack_from('<i', r, 4)[0],
                struct.unpack_from('<H', r, 8)[0],
                struct.unpack_from('<d', r, 10)[0],
                r[24], struct.unpack_from('<H', r, 25)[0],
                struct.unpack_from('<i', r, 27)[0]))
    hdiff(a, b, '  raw') if len(da) == len(db) else None


def ini_diff(a, b):
    la = read(a).decode('latin-1').splitlines()
    lb = read(b).decode('latin-1').splitlines()
    print('collection.ini %d -> %d lines' % (len(la), len(lb)))
    import difflib
    for line in difflib.unified_diff(la, lb, lineterm='', n=1):
        print('  ' + line)


def summarize(fa, fb):
    ka = set(fa)
    kb = set(fb)
    added = sorted(kb - ka)
    removed = sorted(ka - kb)
    changed = sorted(k for k in ka & kb if fa[k]['sha'] != fb[k]['sha'])
    print('files: %d -> %d ; added=%d removed=%d changed=%d' % (
        len(ka), len(kb), len(added), len(removed), len(changed)))
    if added:
        print('  ADDED   : %r' % added)
    if removed:
        print('  REMOVED : %r' % removed)
    if changed:
        print('  CHANGED : %r' % changed)
    return added, removed, changed


def main():
    A, B = sys.argv[1], sys.argv[2]
    pa = os.path.join(cd3.SNAP, A)
    pb = os.path.join(cd3.SNAP, B)
    fa = json.load(open(pa + '.json', encoding='utf-8'))
    fb = json.load(open(pb + '.json', encoding='utf-8'))
    print('### %s -> %s' % (A, B))
    added, removed, changed = summarize(fa, fb)
    for rel in changed:
        a = os.path.join(pa, rel)
        b = os.path.join(pb, rel)
        if rel == os.path.join('info', 'ElementInfo.dat'):
            print('\n== ElementInfo.dat')
            elem_diff(a, b)
        elif rel.replace('\\', '/') in KNOWN_ARRAYS:
            print('\n== %s' % rel)
            array_diff(a, b, rel)
        elif rel == os.path.join('info', 'RepetitionHistory.dat'):
            print('\n== RepetitionHistory.dat')
            hist_diff(a, b)
        elif rel == 'collection.ini':
            print('\n== collection.ini')
            ini_diff(a, b)
        else:
            print('\n== %s' % rel)
            hdiff(a, b, ' ')
    for rel in added:
        print('\n== ADDED %s (%d bytes)' % (rel, fb[rel]['size']))
        d = read(os.path.join(pb, rel))
        print('   %s' % d[:400].hex())


main()

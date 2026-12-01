# -*- coding: utf-8 -*-
"""Compact comparator: snaps/<A> vs snaps/<B>, focused on command effects.

usage: cmp.py A B [--hex]
Skips known noise (reports/*, stats/time*, temp/*, history.sub ordering) but
prints a one-line note for them.
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

NOISE_PREFIX = ('reports/', 'stats/time', 'temp/', 'history\\', 'history/',
                'registry/Comment', 'registry/Font', 'registry/Image',
                'registry/Lexicon', 'registry/Link', 'registry/Ole',
                'registry/Program', 'registry/Reference', 'registry/Script',
                'registry/Sound', 'registry/Style', 'registry/Video')


def read(p):
    with open(p, 'rb') as f:
        return f.read()


def is_noise(rel):
    r = rel.replace('\\', '/')
    return any(r.startswith(n) for n in NOISE_PREFIX)


def main():
    A, B = sys.argv[1], sys.argv[2]
    show_hex = '--hex' in sys.argv
    pa, pb = os.path.join(cd3.SNAP, A), os.path.join(cd3.SNAP, B)
    fa = json.load(open(pa + '.json', encoding='utf-8'))
    fb = json.load(open(pb + '.json', encoding='utf-8'))
    ka, kb = set(fa), set(fb)
    added = sorted(kb - ka)
    removed = sorted(ka - kb)
    changed = sorted(k for k in ka & kb if fa[k]['sha'] != fb[k]['sha'])
    print('### %s -> %s' % (A, B))
    print('files %d -> %d' % (len(ka), len(kb)))
    print('ADDED   : %r' % [x for x in added if not is_noise(x)])
    print('REMOVED : %r' % [x for x in removed if not is_noise(x)])
    print('CHANGED : %r' % [x for x in changed if not is_noise(x)])
    noise = [x for x in (added + removed + changed) if is_noise(x)]
    if noise:
        print('NOISE   : %d files (%r%s)' % (len(noise), noise[:6],
                                             ' ...' if len(noise) > 6 else ''))
    print()

    # ---- ElementInfo
    rel = os.path.join('info', 'ElementInfo.dat')
    if rel in changed or rel in added or rel in removed:
        da = read(os.path.join(pa, rel)) if os.path.exists(os.path.join(pa, rel)) else b''
        db = read(os.path.join(pb, rel)) if os.path.exists(os.path.join(pb, rel)) else b''
        print('== ElementInfo.dat %d -> %d bytes (%d -> %d slots)' % (
            len(da), len(db), len(da) // cd3.DIM, len(db) // cd3.DIM))
        n = max(len(da), len(db)) // cd3.DIM
        for i in range(n):
            ra = da[i * cd3.DIM:(i + 1) * cd3.DIM]
            rb = db[i * cd3.DIM:(i + 1) * cd3.DIM]
            if ra == rb and len(ra) == len(rb):
                continue
            sa = cd3.element_summary(ra, i) if ra else {}
            sb = cd3.element_summary(rb, i) if rb else {}
            print(' slot %d: type %s->%s titleTextId %s->%s elemID %s->%s' % (
                i + 1, sa.get('type'), sb.get('type'), sa.get('titleTextId'),
                sb.get('titleTextId'), sa.get('elemID'), sb.get('elemID')))
            if not ra or not rb:
                print('   (slot exists only on one side)')
                continue
            for off in range(cd3.DIM):
                if ra[off] == rb[off]:
                    continue
                name, fmt, start, ln = cd3.field_at(off)
                va = cd3.decode_field(fmt, ra[start:start + ln], start) if fmt else None
                vb = cd3.decode_field(fmt, rb[start:start + ln], start) if fmt else None
                print('   +%-3d %-18s %02x -> %02x   %s -> %s' % (
                    off, name, ra[off], rb[off], va, vb))
            if show_hex:
                print('   A', ' '.join('%02x' % x for x in ra))
                print('   B', ' '.join('%02x' % x for x in rb))
        print()

    # ---- int32 arrays
    for rel in ('info/Outstanding.sub', 'info/OutstandingItems.sub',
                'info/OutstandingTopics.sub', 'info/priority.sub',
                'info/repetitions.dat', 'info/history.sub', 'subsets/learn.sub',
                'info/workload.dat'):
        p = os.path.join(pb, rel.replace('/', os.sep))
        q = os.path.join(pa, rel.replace('/', os.sep))
        ea, eb = os.path.exists(q), os.path.exists(p)
        if not ea and not eb:
            continue
        va = cd3.read_i32_array(q) if ea else None
        vb = cd3.read_i32_array(p) if eb else None
        if va != vb:
            print('== %s exists %s->%s' % (rel, ea, eb))
            print('   A %r' % (va,))
            print('   B %r' % (vb,))
            if va and vb and len(va) == len(vb):
                d = [(i, x, y) for i, (x, y) in enumerate(zip(va, vb)) if x != y]
                print('   diff %r' % d[:20])
            print()

    # ---- RepetitionHistory
    rel = os.path.join('info', 'RepetitionHistory.dat')
    if rel in changed or rel in added:
        da = read(os.path.join(pa, rel)) if os.path.exists(os.path.join(pa, rel)) else b''
        db = read(os.path.join(pb, rel))
        print('== RepetitionHistory.dat %d -> %d (%d -> %d recs)' % (
            len(da), len(db), len(da) // 39, len(db) // 39))
        for i in range(len(da) // 39, len(db) // 39):
            r = db[i * 39:(i + 1) * 39]
            print('  new[%d] %s' % (i, r.hex()))
            if len(r) >= 31:
                print('    id=%d reps=%d lapse=%d flag=%d when=%.6f %s +24=%d +25=%04x +27=%d' % (
                    struct.unpack_from('<i', r, 0)[0],
                    struct.unpack_from('<H', r, 4)[0],
                    struct.unpack_from('<H', r, 6)[0],
                    struct.unpack_from('<H', r, 8)[0],
                    struct.unpack_from('<d', r, 10)[0],
                    cd3.tdt(struct.unpack_from('<d', r, 10)[0]),
                    r[24], struct.unpack_from('<H', r, 25)[0],
                    struct.unpack_from('<i', r, 27)[0]))
        print()

    # ---- collection.ini non-noise keys
    rel = 'collection.ini'
    if rel in changed:
        la = read(os.path.join(pa, rel)).decode('latin-1').splitlines()
        lb = read(os.path.join(pb, rel)).decode('latin-1').splitlines()
        print('== collection.ini')
        import difflib
        for line in difflib.unified_diff(la, lb, lineterm='', n=0):
            if line.startswith(('---', '+++', '@@')):
                continue
            print('  ' + line)
        print()

    # ---- other changed non-noise files: size + first bytes
    for rel in changed:
        if is_noise(rel) or rel in ('collection.ini', os.path.join('info', 'ElementInfo.dat'),
                                    os.path.join('info', 'RepetitionHistory.dat')):
            continue
        if rel.replace('\\', '/') in ('info/Outstanding.sub', 'info/OutstandingItems.sub',
                                      'info/OutstandingTopics.sub', 'info/priority.sub',
                                      'info/repetitions.dat', 'info/history.sub',
                                      'subsets/learn.sub', 'info/workload.dat'):
            continue
        a = os.path.join(pa, rel)
        b = os.path.join(pb, rel)
        da = read(a) if os.path.exists(a) else b''
        db = read(b)
        print('== %s (%d -> %d bytes)' % (rel, len(da), len(db)))
        if len(da) == len(db) and len(db) <= 200:
            print('   A %s' % ' '.join('%02x' % x for x in da))
            print('   B %s' % ' '.join('%02x' % x for x in db))
        else:
            i = 0
            shown = 0
            while i < min(len(da), len(db)) and shown < 20:
                if da[i] != db[i]:
                    j = i
                    while j < min(len(da), len(db)) and da[j] != db[j]:
                        j += 1
                    print('   +%d..%d %s -> %s' % (i, j - 1, da[i:j].hex(), db[i:j].hex()))
                    shown += 1
                    i = j
                else:
                    i += 1
        print()


main()

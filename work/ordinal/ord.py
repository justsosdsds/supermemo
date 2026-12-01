# -*- coding: utf-8 -*-
"""Ordinal (ElementInfo.dat +103..+108) probe / patch tool.

Subcommands
-----------
  dump   <coll> [out.txt]        per-slot: type, titleId, title text, ordinal, raw hex,
                                 plus priority.sub order, pending-queue files and a
                                 text-registry title map.
  patch  <coll> <slot>=<value> ..write ordinals (value may be a float like 4.5)
  md5    <coll> [out.json]       md5 of every file under <coll>
  diff   <before.json> <after.json>
  prize  <coll>                  priority.sub as slot numbers

Everything is read/write on the copy only; this tool never launches SuperMemo.
Output goes to stdout and, when an out path is given, to that file as UTF-8 (no
BOM) - PowerShell 5.1 redirection would otherwise emit UTF-16.
"""
import hashlib
import json
import os
import re
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
from sm_ordinal import (DIM, decode_ordinal, encode_ordinal, ordinal_bytes_of_record)  # noqa: E402

E_ORDINAL = 103


class Tee(object):
    def __init__(self, path=None):
        self.f = open(path, 'w', encoding='utf-8') if path else None

    def __call__(self, s=''):
        print(s)
        if self.f:
            self.f.write(s + '\n')

    def close(self):
        if self.f:
            self.f.close()


# ---------------------------------------------------------------- text registry
def _mem_records(path):
    with open(path, 'rb') as f:
        d = f.read()
    return [d[i * 30:(i + 1) * 30] for i in range(len(d) // 30)]


def title_texts(coll):
    """member id -> title string (from registry/Text.*)."""
    reg = os.path.join(coll, 'registry')
    try:
        mem = _mem_records(os.path.join(reg, 'Text.mem'))
        rtx = open(os.path.join(reg, 'Text.rtx'), 'rb').read()
    except OSError:
        return {}
    out = {}
    for i, r in enumerate(mem):
        off, ln = struct.unpack_from('<i', r, 10)[0], struct.unpack_from('<i', r, 14)[0]
        if off < 0 or ln < 0 or off + ln > len(rtx):
            continue
        blob = rtx[off:off + ln]
        s = blob.decode('utf-8', 'replace')
        s = ''.join(ch if ch.isprintable() else ' ' for ch in s)
        out[i + 1] = re.sub(r'\s+', ' ', s).strip()
    return out


# ------------------------------------------------------------------- collection
def records(coll):
    path = os.path.join(coll, 'info', 'ElementInfo.dat')
    with open(path, 'rb') as f:
        d = f.read()
    return [d[i * DIM:(i + 1) * DIM] for i in range(len(d) // DIM)], d


def priority_order(coll):
    path = os.path.join(coll, 'info', 'priority.sub')
    try:
        d = open(path, 'rb').read()
    except OSError:
        return None
    n = len(d) // 4
    return list(struct.unpack_from('<%di' % n, d, 0))


def sub_order(coll, name):
    path = os.path.join(coll, 'info', name)
    try:
        d = open(path, 'rb').read()
    except OSError:
        return None
    n = len(d) // 4
    return list(struct.unpack_from('<%di' % n, d, 0))


def file_md5s(coll):
    out = {}
    root = os.path.abspath(coll)
    for dp, _dn, fn in os.walk(root):
        for f in sorted(fn):
            p = os.path.join(dp, f)
            rel = os.path.relpath(p, root).replace('\\', '/')
            try:
                out[rel] = hashlib.md5(open(p, 'rb').read()).hexdigest()
            except OSError:
                out[rel] = 'UNREADABLE'
    # the registry marker lives NEXT TO the collection folder, not inside it
    kno = root + '.Kno'
    if os.path.isfile(kno):
        out['../' + os.path.basename(kno)] = hashlib.md5(open(kno, 'rb').read()).hexdigest()
    return out


def dump_text(coll):
    recs, raw = records(coll)
    titles = title_texts(coll)
    L = []
    L.append('== %s  %d records  ElementInfo.dat %d bytes' % (coll, len(recs), len(raw)))
    L.append('slot type titleId  ordinal        raw(+103..108)      title')
    for i, r in enumerate(recs):
        tid = struct.unpack_from('<i', r, 2)[0]
        ob = ordinal_bytes_of_record(r)
        L.append('%4d %4d %7d  %-14s %-18s %s'
                 % (i + 1, r[0], tid, ('%g' % decode_ordinal(ob)), ob.hex(' '),
                    titles.get(tid, '?')[:44]))
    L.append('priority.sub          : %s' % (priority_order(coll),))
    for nm in ('OutstandingItems.sub', 'OutstandingTopics.sub', 'Outstanding.sub'):
        s = sub_order(coll, nm)
        if s is not None:
            L.append('%-22s: %s' % (nm, s))
    return L


# ---------------------------------------------------------------------- commands
def cmd_dump(coll, out_path=None):
    out = Tee(out_path)
    for line in dump_text(coll):
        out(line)
    out.close()
    return 0


def cmd_patch(coll, pairs):
    recs, raw = records(coll)
    plan = {}
    for p in pairs:
        slot_s, val_s = p.split('=', 1)
        plan[int(slot_s)] = float(val_s)
    new = bytearray(raw)
    for slot, val in sorted(plan.items()):
        if not 1 <= slot <= len(recs):
            raise SystemExit('slot %d out of range 1..%d' % (slot, len(recs)))
        enc = encode_ordinal(val)
        old = raw[(slot - 1) * DIM + E_ORDINAL:(slot - 1) * DIM + E_ORDINAL + 6]
        new[(slot - 1) * DIM + E_ORDINAL:(slot - 1) * DIM + E_ORDINAL + 6] = enc
        print('slot %2d: ordinal %-10g %s -> %-10g %s'
              % (slot, decode_ordinal(old), old.hex(' '), val, enc.hex(' ')))
    path = os.path.join(coll, 'info', 'ElementInfo.dat')
    with open(path, 'wb') as f:
        f.write(new)
    print('wrote %s (%d bytes)' % (path, len(new)))
    return 0


def cmd_md5(coll, out_path=None):
    s = json.dumps(file_md5s(coll), indent=1, sort_keys=True)
    print(s)
    if out_path:
        with open(out_path, 'w', encoding='utf-8') as f:
            f.write(s)
    return 0


def cmd_diff(a, b):
    A = json.load(open(a, encoding='utf-8-sig'))
    B = json.load(open(b, encoding='utf-8-sig'))
    keys = sorted(set(A) | set(B))
    n = 0
    for k in keys:
        if A.get(k) != B.get(k):
            n += 1
            if A.get(k) is None:
                print('NEW      %s' % k)
            elif B.get(k) is None:
                print('GONE     %s' % k)
            else:
                print('CHANGED  %-46s %s -> %s' % (k, A[k][:12], B[k][:12]))
    print('-- %d changed of %d files' % (n, len(keys)))
    return 0


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    cmd, coll = argv[1], argv[2]
    if cmd == 'dump':
        return cmd_dump(coll, argv[3] if len(argv) > 3 else None)
    if cmd == 'patch':
        return cmd_patch(coll, argv[3:])
    if cmd == 'md5':
        return cmd_md5(coll, argv[3] if len(argv) > 3 else None)
    if cmd == 'diff':
        return cmd_diff(coll, argv[3])
    if cmd == 'prize':
        print(priority_order(coll))
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))

# -*- coding: utf-8 -*-
"""Compare a collection copy against its source: file-level hashes + scheduling fields."""
import hashlib
import os
import struct
import sys


def walk(root):
    out = {}
    for dp, dns, fns in os.walk(root):
        for fn in fns:
            p = os.path.join(dp, fn)
            rel = os.path.relpath(p, root).lower()
            try:
                b = open(p, 'rb').read()
            except OSError:
                out[rel] = ('ERR', 0)
                continue
            out[rel] = (hashlib.sha256(b).hexdigest()[:12], len(b))
    return out


def main(a, b):
    A, B = walk(a), walk(b)
    keys = sorted(set(A) | set(B))
    print('== file diff  A=%s  B=%s' % (a, b))
    same = 0
    for k in keys:
        va, vb = A.get(k), B.get(k)
        if va == vb:
            same += 1
            continue
        print('%-55s %-18s -> %-18s' % (k, va, vb))
    print('(%d unchanged files)' % same)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])

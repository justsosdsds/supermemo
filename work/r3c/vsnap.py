# -*- coding: utf-8 -*-
"""Snapshot / diff a collection tree with SHA-256.

usage: python vsnap.py snap <coll> <label>     -> work/r3c/<label>.json
       python vsnap.py diff <label1> <label2>  -> changed / added / removed files
"""
import hashlib
import json
import os
import sys

OUT = r'F:\Projects\逆向\work\r3c'


def hash_tree(coll):
    out = {}
    for root, dirs, files in os.walk(coll):
        for f in files:
            p = os.path.join(root, f)
            rel = os.path.relpath(p, coll).replace('\\', '/')
            h = hashlib.sha256()
            with open(p, 'rb') as fh:
                while True:
                    b = fh.read(1 << 20)
                    if not b:
                        break
                    h.update(b)
            out[rel] = dict(sha=h.hexdigest(), size=os.path.getsize(p))
    return out


def snap(coll, label):
    d = hash_tree(coll)
    with open(os.path.join(OUT, label + '.json'), 'w', encoding='utf-8') as f:
        json.dump(d, f, indent=0, sort_keys=True)
    print('snapshot %s: %d files' % (label, len(d)))


def diff(l1, l2):
    a = json.load(open(os.path.join(OUT, l1 + '.json'), encoding='utf-8'))
    b = json.load(open(os.path.join(OUT, l2 + '.json'), encoding='utf-8'))
    changed = [k for k in a if k in b and a[k]['sha'] != b[k]['sha']]
    added = [k for k in b if k not in a]
    removed = [k for k in a if k not in b]
    print('changed:')
    for k in sorted(changed):
        print('  %-55s %d -> %d' % (k, a[k]['size'], b[k]['size']))
    print('added:', sorted(added))
    print('removed:', sorted(removed))


if __name__ == '__main__':
    if sys.argv[1] == 'snap':
        snap(sys.argv[2], sys.argv[3])
    else:
        diff(sys.argv[2], sys.argv[3])

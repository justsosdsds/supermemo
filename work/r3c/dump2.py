# -*- coding: utf-8 -*-
import os
import struct

COLL = r'C:\sm19probe\R3C_REF1'
BASE = r'C:\supermemo\systems\EXTEST'


def dump(rel, label=''):
    p = os.path.join(COLL, rel)
    b = open(p, 'rb').read()
    print('--- %s %s (%d bytes)' % (rel, label, len(b)))
    for off in range(0, len(b), 16):
        chunk = b[off:off + 16]
        print('  +%3d  %s  %s' % (off,
                                  ' '.join('%02x' % x for x in chunk),
                                  ''.join(chr(x) if 32 <= x < 127 else '.' for x in chunk)))


for rel in ('registry/Reference.mem', 'registry/Reference.lst',
            'registry/Reference.ptr', 'registry/Reference.rtx',
            'registry/reference.dat'):
    dump(rel)

print('\n===== Text.mem members 15..18 =====')
mem = open(os.path.join(COLL, 'registry', 'Text.mem'), 'rb').read()
rtx = open(os.path.join(COLL, 'registry', 'Text.rtx'), 'rb').read()
for n in range(15, len(mem) // 30 + 1):
    r = mem[(n - 1) * 30:n * 30]
    off = struct.unpack_from('<i', r, 10)[0]
    ln = struct.unpack_from('<i', r, 14)[0]
    txt = rtx[off - 1:off - 1 + ln - 6] if off > 0 else b''
    print(' member %2d use=%d type=%d off=%d len=%d lst=%d : %r'
          % (n, struct.unpack_from('<i', r, 0)[0], r[4], off, ln,
             struct.unpack_from('<i', r, 18)[0], txt[:100]))

print('\n===== ElementInfo diff: pristine vs now =====')
a = open(os.path.join(BASE, 'info', 'ElementInfo.dat'), 'rb').read()
b = open(os.path.join(COLL, 'info', 'ElementInfo.dat'), 'rb').read()
for i in range(min(len(a), len(b))):
    if a[i] != b[i]:
        print('  offset %d (slot %d, +%d): %02x -> %02x'
              % (i, i // 118 + 1, i % 118, a[i], b[i]))

print('\n===== Text.lst tail =====')
lst = open(os.path.join(COLL, 'registry', 'Text.lst'), 'rb').read()
for n in range(len(lst) // 8):
    s, nx = struct.unpack_from('<ii', lst, n * 8)
    print('  node %2d: slot=%d next=%d' % (n + 1, s, nx))

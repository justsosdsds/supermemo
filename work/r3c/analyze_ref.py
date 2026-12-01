# -*- coding: utf-8 -*-
import os
import struct

BEFORE = r'C:\supermemo\systems\EXTEST'   # byte-identical to the pre-run copy (hash-verified)
AFTER = r'C:\sm19probe\R3C_REF1'


def show(coll, rel):
    p = os.path.join(coll, rel)
    if not os.path.exists(p):
        print('--- %s MISSING' % rel)
        return
    b = open(p, 'rb').read()
    print('--- %s (%d bytes)' % (rel, len(b)))
    for off in range(0, len(b), 16):
        chunk = b[off:off + 16]
        hexs = ' '.join('%02x' % x for x in chunk)
        asc = ''.join(chr(x) if 32 <= x < 127 else '.' for x in chunk)
        print('  +%3d  %-47s %s' % (off, hexs, asc))


for rel in ('registry/Reference.mem', 'registry/Reference.rtx',
            'registry/Reference.lst', 'registry/Reference.ptr',
            'registry/reference.dat'):
    show(AFTER, rel)

print('\n===== ElementInfo.dat byte diff (before vs after) =====')
a = open(os.path.join(BEFORE, 'info', 'ElementInfo.dat'), 'rb').read()
b = open(os.path.join(AFTER, 'info', 'ElementInfo.dat'), 'rb').read()
print('sizes', len(a), len(b))
for i in range(min(len(a), len(b))):
    if a[i] != b[i]:
        print('  offset %d (%d, record +%d): %02x -> %02x'
              % (i, i // 118, i % 118, a[i], b[i]))

print('\n===== Text.mem diff =====')
a = open(os.path.join(BEFORE, 'registry', 'Text.mem'), 'rb').read()
b = open(os.path.join(AFTER, 'registry', 'Text.mem'), 'rb').read()
print('sizes', len(a), len(b))
for n in range(len(b) // 30):
    r = b[n * 30:(n + 1) * 30]
    print(' member %2d: use=%d type=%d off=%d len=%d lst=%d slotfield=%d unknown=%d'
          % (n + 1,
             struct.unpack_from('<i', r, 0)[0], r[4],
             struct.unpack_from('<i', r, 10)[0],
             struct.unpack_from('<i', r, 14)[0],
             struct.unpack_from('<i', r, 18)[0],
             struct.unpack_from('<i', r, 22)[0],
             struct.unpack_from('<i', r, 26)[0]))

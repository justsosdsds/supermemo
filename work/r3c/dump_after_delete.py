# -*- coding: utf-8 -*-
import struct

P = r'C:\sm19probe\R3C_REF1'


def i32s(b):
    return [struct.unpack_from('<i', b, i)[0] for i in range(0, len(b) - 3, 4)]


mem = open(P + r'\registry\Reference.mem', 'rb').read()
print('Reference.mem: %d bytes = %d records' % (len(mem), len(mem) // 30))
for n in range(len(mem) // 30):
    r = mem[n * 30:(n + 1) * 30]
    print('  rec %d: use=%d linkType=%d rtxOff=%d rtxLen=%d lst=%d slot=%d unk=%d'
          % (n + 1,
             struct.unpack_from('<i', r, 0)[0], r[4],
             struct.unpack_from('<i', r, 10)[0],
             struct.unpack_from('<i', r, 14)[0],
             struct.unpack_from('<i', r, 18)[0],
             struct.unpack_from('<i', r, 22)[0],
             struct.unpack_from('<i', r, 26)[0]))
print('Reference.ptr :', i32s(open(P + r'\registry\Reference.ptr', 'rb').read()))
print('Reference.lst :', i32s(open(P + r'\registry\Reference.lst', 'rb').read()))
print('reference.dat :', i32s(open(P + r'\registry\reference.dat', 'rb').read()))

d = open(P + r'\info\ElementInfo.dat', 'rb').read()
print('ElementInfo records:', len(d) // 118)
for i in range(len(d) // 118):
    r = d[i * 118:(i + 1) * 118]
    print('  slot %2d title %4d +44 %d +114 %d'
          % (i + 1, struct.unpack_from('<i', r, 2)[0],
             struct.unpack_from('<i', r, 44)[0],
             struct.unpack_from('<i', r, 114)[0]))

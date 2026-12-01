"""Dump the scheduling fields of every element record (118 B) in a collection.

usage: python tools/dumpel.py <collection-root>
"""
import struct
import sys
import os

SM_TYPE = {0: 'Topic', 1: 'Item', 4: 'Concept'}


FRAC_ONE = 549755813888.0        # 2^39
FRAC_MASK = 0x7FFFFFFFFF
SIGN_BIT = 0x8000000000
EXP_BIAS = 129


def decode_af(raw):
    """Real48 (6 B, exponent first) -- same codec as smnumcodec.DecodeAF."""
    if len(raw) != 6 or raw == b'\x00' * 6:
        return 0.0
    exp = raw[0]
    mant = 0
    for i in range(5, 0, -1):
        mant = (mant << 8) | raw[i]
    sgn = -1.0 if (mant & SIGN_BIT) else 1.0
    frac = float(mant & FRAC_MASK) / FRAC_ONE
    return sgn * (1.0 + frac) * 2.0 ** (exp - EXP_BIAS)


def encode_af(value):
    """Inverse of decode_af (smnumcodec.EncodeAF)."""
    if value == 0.0:
        return b'\x00' * 6
    neg = value < 0.0
    x = abs(value)
    exp = EXP_BIAS
    while x >= 2.0:
        x *= 0.5
        exp += 1
    while x < 1.0:
        x *= 2.0
        exp -= 1
    mant = int((x - 1.0) * FRAC_ONE + 0.5)
    if mant >= SIGN_BIT:
        mant = 0
        exp += 1
    if neg:
        mant |= SIGN_BIT
    out = bytearray(6)
    out[0] = exp
    for i in range(1, 6):
        out[i] = mant & 0xFF
        mant >>= 8
    return bytes(out)


def main():
    root = os.path.abspath(sys.argv[1])
    path = os.path.join(root, 'info', 'ElementInfo.dat')
    data = open(path, 'rb').read()
    n = len(data) // 118
    print('root =', root)
    print('ElementInfo.dat = %d bytes = %d slots' % (len(data), n))
    print(' slot type      titleID  reps  interval  AF         ratio     FI   histIdx')
    for i in range(n):
        r = data[i * 118:(i + 1) * 118]
        t = r[0]
        title = struct.unpack_from('<i', r, 2)[0]
        if title == -1:
            print(' %-4d (empty)' % (i + 1))
            continue
        reps = struct.unpack_from('<H', r, 12)[0]
        iv = struct.unpack_from('<H', r, 16)[0]
        af = decode_af(r[28:34])
        ratio = decode_af(r[34:40])
        fi = struct.unpack_from('<i', r, 48)[0]
        hist = struct.unpack_from('<i', r, 40)[0]
        print(' %-4d %-8s %7d %5d %9d  %-10.6f %-9.6f %-4d %d'
              % (i + 1, SM_TYPE.get(t, str(t)), title, reps, iv, af, ratio, fi, hist))


if __name__ == '__main__':
    main()

"""SuperMemo 19 - A-Factor (`AF`) field codec.

`info/ElementInfo.dat` holds 118-byte element records.  The field at
**offset +28, 6 bytes** (SMA calls it `AF[6]` and annotates it "Real48")
is the element's A-Factor, stored as a Borland `Real48` (MBF-40) value
with the **exponent byte first** and the **39-bit fraction
little-endian** behind it:

    +28   E                      exponent byte, bias 129
    +29   f0 f1 f2 f3 f4         fraction, little-endian; bit 39 = sign

    value = (-1)**sign * (1 + f / 2**39) * 2**(E - 129)

Why this and not the textbook "5 mantissa bytes + exponent last" layout:

  * `81 9a 99 99 99 19` (the value every untouched element carries)
    decodes to 1.2 - SM-19's default A-Factor;
  * `82 14 ae 47 e1 7a` (every freshly created item) decodes to 3.92;
  * `81 f2 d2 4d 62 18` -> 1.1905, `81 06 a3 92 3a 17` -> 1.181475
    (clean short decimals - a wrong codec never lands on those);
  * the *next* 6-byte field at +34 is the same codec and yields the exact
    integers 1.0 / 2.0 / 3.0 / 4.0 / 6.0 for
    `81 00 00 00 00 00` / `82 00 00 00 00 00` / `82 00 00 00 00 40` /
    `83 00 00 00 00 00` / `83 00 00 00 00 40`.
    An all-zero fraction meaning *1.0* pins both the bias (129) and the
    implicit leading 1; a "(0 + f) * 2**(E-128)" variant would need
    `...00 80` / `...00 C0` for 1.0 / 3.0 and is therefore excluded.
  * all-zero bytes = "not set" -> 0.0.

Verified on 113 element records from 26 collections (EXTEST, the official
"ABC of SuperMemo 19", ...): 13 distinct AF byte clusters, all decoding
into the legal A-Factor band [1.15, 3.92].

Usage:
    from sm_afactor import decode_af, encode_af, af_of_record
    af = decode_af(raw[28:34])            # 1.2
    raw[28:34] = encode_af(2.5)

    python tools/sm_afactor.py                  # self-test
    python tools/sm_afactor.py dump <file|dir>  # dump AF of every element
"""

from __future__ import annotations

import os
import struct
import sys

AF_OFFSET = 28                 # inside the 118-byte ElementInfo record
AF_SIZE = 6
RECORD_SIZE = 118

EXP_BIAS = 129
FRAC_BITS = 39
_SIGN_BIT = 1 << FRAC_BITS     # bit 39 of the 40-bit mantissa
_FRAC_MASK = _SIGN_BIT - 1
_ONE = float(1 << FRAC_BITS)   # 2**39


def decode_af(raw6) -> float:
    """Decode the 6 raw bytes found at ElementInfo+28 into the A-Factor."""
    raw = bytes(raw6)
    if len(raw) < AF_SIZE:
        raise ValueError('decode_af needs 6 bytes, got %d' % len(raw))
    raw = raw[:AF_SIZE]
    if raw == b'\x00' * AF_SIZE:            # field never initialised
        return 0.0
    exp = raw[0]
    mant = int.from_bytes(raw[1:6], 'little')
    sign = -1.0 if mant & _SIGN_BIT else 1.0
    frac = (mant & _FRAC_MASK) / _ONE
    return sign * (1.0 + frac) * (2.0 ** (exp - EXP_BIAS))


def encode_af(value) -> bytes:
    """Encode an A-Factor into the 6 bytes to store at ElementInfo+28."""
    x = float(value)
    if x == 0.0 or x != x:                  # 0.0 / NaN -> "not set"
        return b'\x00' * AF_SIZE
    neg = x < 0.0
    if neg:
        x = -x

    exp = EXP_BIAS
    while x >= 2.0:
        x *= 0.5
        exp += 1
    while x < 1.0:
        x *= 2.0
        exp -= 1

    mant = int((x - 1.0) * _ONE + 0.5)      # round half up
    if mant >= _SIGN_BIT:                   # rounded up into the next binade
        mant = 0
        exp += 1
    if not 0 <= exp <= 0xFF:
        raise ValueError('A-Factor out of Real48 range: %r' % (value,))
    if neg:
        mant |= _SIGN_BIT
    return bytes([exp]) + mant.to_bytes(5, 'little')


def af_of_record(record: bytes) -> float:
    """A-Factor of a complete 118-byte ElementInfo record."""
    return decode_af(record[AF_OFFSET:AF_OFFSET + AF_SIZE])


def set_af_in_record(record: bytes, value) -> bytes:
    """Return a copy of a 118-byte record with the A-Factor replaced."""
    rec = bytearray(record)
    if len(rec) != RECORD_SIZE:
        raise ValueError('expected a %d-byte record, got %d'
                         % (RECORD_SIZE, len(rec)))
    rec[AF_OFFSET:AF_OFFSET + AF_SIZE] = encode_af(value)
    return bytes(rec)


# --- fixtures read out of real SM-19 collections -------------------------

DEFAULT_AF_BYTES = bytes.fromhex('819a99999919')      # 1.2   untouched element
NEW_ITEM_AF_BYTES = bytes.fromhex('8214ae47e17a')     # 3.92  freshly made item
UNSET_AF_BYTES = b'\x00' * AF_SIZE                    # 0.0   no value yet

# raw bytes -> value they encode (values are 39-bit accurate, so compare
# with a tolerance; SM keeps the A-Factor as a full double in memory and
# only rounds it to 39 fraction bits on save).
FIXTURES = {
    DEFAULT_AF_BYTES: 1.2,
    NEW_ITEM_AF_BYTES: 3.92,
    bytes.fromhex('81f2d24d6218'): 1.1905,
    bytes.fromhex('8106a3923a17'): 1.181475,
    bytes.fromhex('81b6d65a6b6d'): 1.8548387096774194,
    bytes.fromhex('818acc667f57'): 1.6835754870153323,
    bytes.fromhex('814b6bbade52'): 1.6474221252337884,
    bytes.fromhex('81fb58a87452'): 1.6441851076579042,
    bytes.fromhex('81aa91ea0b49'): 1.5706761561632447,
    bytes.fromhex('8166bca3044d'): 1.6017040891565557,
    bytes.fromhex('813495eb8e37'): 1.4340490797549137,
    bytes.fromhex('81ba1faf5842'): 1.5183314232745033,
    bytes.fromhex('81769f2d1914'): 1.1570183781259402,
    # same codec, neighbouring field at +34 - exact integers
    bytes.fromhex('810000000000'): 1.0,
    bytes.fromhex('820000000000'): 2.0,
    bytes.fromhex('820000000040'): 3.0,
    bytes.fromhex('830000000000'): 4.0,
    bytes.fromhex('830000000040'): 6.0,
    UNSET_AF_BYTES: 0.0,
}

# values SM itself wrote, where encode_af must reproduce the bytes exactly
EXACT_ENCODE = {
    1.2: DEFAULT_AF_BYTES,
    3.92: NEW_ITEM_AF_BYTES,
    1.1905: bytes.fromhex('81f2d24d6218'),
    0.0: UNSET_AF_BYTES,
    1.0: bytes.fromhex('810000000000'),
    2.0: bytes.fromhex('820000000000'),
    3.0: bytes.fromhex('820000000040'),
    4.0: bytes.fromhex('830000000000'),
    6.0: bytes.fromhex('830000000040'),
}

QUANTUM = 2.0 ** -FRAC_BITS * 8.0      # generous: |real - stored| <= 1 LSB * 8


def _selftest() -> int:
    import random
    fails = 0

    def bad(msg):
        nonlocal fails
        fails += 1
        print('FAIL ' + msg)

    # 1. decode every fixture (1 LSB = 1.8e-12)
    for raw, want in FIXTURES.items():
        got = decode_af(raw)
        if abs(got - want) > QUANTUM * max(1.0, abs(want)):
            bad('decode %s -> %.17g (want %.17g)' % (raw.hex(), got, want))

    # 2. re-encoding what we decoded must give the identical bytes back
    for raw, want in FIXTURES.items():
        got = encode_af(decode_af(raw))
        if got != raw:
            bad('re-encode %s -> %s' % (raw.hex(), got.hex()))

    # 3. byte-exact against values SM wrote itself
    for value, raw in EXACT_ENCODE.items():
        got = encode_af(value)
        if got != raw:
            bad('encode(%r) -> %s (SM writes %s)'
                % (value, got.hex(), raw.hex()))

    # 4. decode(encode(v)) == v up to the 39-bit quantum, random sweep
    random.seed(19)
    worst = 0.0
    for _ in range(50000):
        v = random.choice([random.uniform(1.0, 6.0),
                           round(random.uniform(1.0, 6.0), 4)])
        back = decode_af(encode_af(v))
        err = abs(back - v) / max(abs(v), 1e-30)
        worst = max(worst, err)
        if err > QUANTUM:
            bad('roundtrip %r -> %r (rel err %.3g)' % (v, back, err))
            break

    # 5. record level patch / read
    rec = bytes(RECORD_SIZE)
    for v in (1.2, 2.0, 3.92, 1.3, 1.5, 6.0, 1.0):
        patched = set_af_in_record(rec, v)
        got = af_of_record(patched)
        if abs(got - v) > QUANTUM:
            bad('record patch %r -> %r' % (v, got))
        if patched[AF_OFFSET:AF_OFFSET + 4] and len(patched) != RECORD_SIZE:
            bad('record size changed')

    print('%s: %d failed check(s), worst relative roundtrip error %.3g'
          % ('FAIL' if fails else 'OK', fails, worst))
    return 1 if fails else 0


# --- CLI ----------------------------------------------------------------

def _elements_file(path: str) -> str:
    if os.path.isdir(path):
        return os.path.join(path, 'info', 'ElementInfo.dat')
    return path


def _dump(path: str) -> int:
    p = _elements_file(path)
    data = open(p, 'rb').read()
    n = len(data) // RECORD_SIZE
    print('%s: %d record(s)' % (p, n))
    print('%3s %5s %10s  %-18s %s' % ('#', 'type', 'txtId', 'AF bytes', 'AF'))
    for i in range(n):
        rec = data[i * RECORD_SIZE:(i + 1) * RECORD_SIZE]
        raw = rec[AF_OFFSET:AF_OFFSET + AF_SIZE]
        print('%3d %5d %10d  %-18s %.10f' % (
            i, rec[0], struct.unpack_from('<i', rec, 2)[0],
            ' '.join('%02x' % b for b in raw), decode_af(raw)))
    return 0


if __name__ == '__main__':
    if len(sys.argv) >= 3 and sys.argv[1] == 'dump':
        sys.exit(_dump(sys.argv[2]))
    sys.exit(_selftest())

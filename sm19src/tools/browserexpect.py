# -*- coding: utf-8 -*-
"""Independent ground truth for the browser grid (does not use the Pascal code).

Reads EXTEST raw files and prints, for every live element slot:
  slot, ElementType, TitleId, title, reps, interval, AF, ordinal(+103..+108),
  word@+21, word@+25, computed direct children, computed descendants.

Used to verify uBrowser's TStringGrid rows.
"""
import struct
import sys
import os

ROOT = sys.argv[1] if len(sys.argv) > 1 else r"C:\supermemo\systems\EXTEST"

SM_NUM_SIZE = 6
SM_NUM_EXP_BIAS = 129
SM_NUM_FRAC_ONE = 2.0 ** 39


def decode_num(raw):
    """6-byte Real48, exponent first, 40-bit mantissa little endian."""
    if len(raw) < 6:
        return 0.0
    exp = raw[0]
    mant = 0
    for i in range(5, 0, -1):
        mant = (mant << 8) | raw[i]
    if exp == 0 and mant == 0:
        return 0.0
    return (1.0 + float(mant) / SM_NUM_FRAC_ONE) * (2.0 ** (exp - SM_NUM_EXP_BIAS))


def decode_af(raw):
    # AF uses the same 6-byte layout (sign bit is inside the mantissa's top bit)
    mant = 0
    for i in range(5, 0, -1):
        mant = (mant << 8) | raw[i]
    exp = raw[0]
    if exp == 0 and mant == 0:
        return 0.0
    sign = -1.0 if (mant & (1 << 39)) else 1.0
    mant &= (1 << 39) - 1
    return sign * (1.0 + float(mant) / SM_NUM_FRAC_ONE) * (2.0 ** (exp - SM_NUM_EXP_BIAS))


def rtx_pairs(path):
    """Return list of (text, A, B) from a .rtx pool."""
    out = []
    if not os.path.exists(path):
        return out
    data = open(path, 'rb').read()
    i = 0
    n = len(data)
    while i < n:
        start = i
        while i < n and data[i] != 0:
            i += 1
        if i >= n:
            break
        text = data[start:i]
        i += 1
        a = b = 0
        if i + 4 <= n:
            a = struct.unpack_from('<i', data, i)[0]
            i += 4
        if i < n:
            b = data[i]
            i += 1
        out.append((text.replace(b'\x02', b''), a, b))
    return out


def main():
    info = open(os.path.join(ROOT, 'info', 'ElementInfo.dat'), 'rb').read()
    cont = open(os.path.join(ROOT, 'info', 'contents.dat'), 'rb').read()
    npool = rtx_pairs(os.path.join(ROOT, 'registry', 'Text.rtx'))
    texts = {}
    for t, a, b in npool:
        texts.setdefault(a, t)

    els = []
    for off in range(0, len(info) - 117, 118):
        rec = info[off:off + 118]
        etype = rec[0]
        title_id = struct.unpack_from('<i', rec, 2)[0]
        reps = struct.unpack_from('<H', rec, 16)[0]
        interval = decode_num(rec[34:40])
        af = decode_af(rec[28:34])
        ordinal = decode_num(rec[103:109])
        els.append(dict(slot=len(els) + 1, etype=etype, title_id=title_id,
                        reps=reps, interval=interval, af=af, ordinal=ordinal,
                        raw=rec))

    conts = []
    for off in range(0, len(cont) - 36, 37):
        rec = cont[off:off + 37]
        conts.append(dict(
            ord=len(conts) + 1,
            flags=rec[0],
            parent=struct.unpack_from('<H', rec, 1)[0],
            first=struct.unpack_from('<H', rec, 5)[0],
            last=struct.unpack_from('<H', rec, 9)[0],
            prev=struct.unpack_from('<H', rec, 13)[0],
            next=struct.unpack_from('<H', rec, 17)[0],
            w21=struct.unpack_from('<H', rec, 21)[0],
            w23=struct.unpack_from('<H', rec, 23)[0],
            w25=struct.unpack_from('<H', rec, 25)[0],
            w27=struct.unpack_from('<H', rec, 27)[0],
            raw=rec,
        ))

    def direct_children(slot):
        out = []
        if not (1 <= slot <= len(conts)):
            return out
        cur = conts[slot - 1]['first']
        seen = set()
        while 1 <= cur <= len(conts):
            if cur in seen:
                break
            seen.add(cur)
            out.append(cur)
            cur = conts[cur - 1]['next']
        return out

    def descendants(slot):
        total = 0
        stack = list(direct_children(slot))
        seen = {slot}
        while stack:
            s = stack.pop()
            if s in seen:
                continue
            seen.add(s)
            total += 1
            stack.extend(direct_children(s))
        return total

    types = {0: 'Topic', 1: 'Item', 4: 'Concept'}
    print('slot\ttype\ttitleId\t{title}\treps\tinterval\taf\tordinal\tw21\tw23\tw25\tdirect\tdesc')
    for e in els:
        title = texts.get(e['title_id'], b'')
        try:
            tstr = title.decode('gbk', 'replace')
        except Exception:
            tstr = repr(title)
        tstr = tstr.replace('\t', ' ')
        d = direct_children(e['slot'])
        print('%d\t%s\t%d\t%s\t%d\t%g\t%.3f\t%.3f\t%d\t%d\t%d\t%d\t%d' % (
            e['slot'], types.get(e['etype'], str(e['etype'])), e['title_id'],
            tstr[:60], e['reps'], e['interval'], e['af'], e['ordinal'],
            conts[e['slot'] - 1]['w21'], conts[e['slot'] - 1]['w23'],
            conts[e['slot'] - 1]['w25'], len(d), descendants(e['slot'])))

    print()
    print('--- contents record words (per slot) ---')
    for c in conts:
        print('slot %2d parent %2d first %2d last %2d prev %2d next %2d '
              'w21 %2d w23 %2d w25 %2d w27 %2d flags %d' % (
                  c['ord'], c['parent'], c['first'], c['last'], c['prev'],
                  c['next'], c['w21'], c['w23'], c['w25'], c['w27'], c['flags']))


main()

# -*- coding: utf-8 -*-
"""Verify the two candidate laws against every measured Topic step.

  interval:  new = Round(old * AF) + J            J in {0,1,2,3}
  A-Factor:  AF'  = AF + (AF - 1.01) * r/(r+15)   r = new/old
"""
import math

# (old, new, af0)  af0 is the +28 value BEFORE the repetition
DATA = [
    (1, 2, 1.181475000), (1, 3, 1.181475000), (1, 4, 1.181475000),
    (2, 3, 1.181475000), (3, 4, 1.181475000), (4, 6, 1.181475000),
    (4, 7, 1.181475000), (5, 6, 1.181475000), (7, 10, 1.181475000),
    (4, 8, 1.644185108), (4, 7, 1.644185108), (10, 16, 1.647422125),
    (8, 14, 1.718795120), (2, 3, 1.201648529), (3, 5, 1.219071123),
    (1, 2, 1.200000000),
    # chain TIVX_A slot7 (fresh copies each round)
    (5, 6, 1.239978235), (6, 8, 1.257013660), (8, 10, 1.277178040),
]


def round_half_up(x):
    return math.floor(x + 0.5)


def main():
    print('%-4s %-4s %-14s %-6s %-14s %-14s %-4s %-6s' %
          ('old', 'new', 'AF', 'old*AF', 'round', 'AF_pred', 'J', 'ratio'))
    bad_iv = bad_af = 0
    Js = []
    for old, new, af0 in DATA:
        x = old * af0
        r = new / old
        j = new - round_half_up(x)
        Js.append(j)
        af_pred = af0 + (af0 - 1.01) * r / (r + 15.0)
        ok_iv = j in (0, 1, 2, 3)
        print('%-4d %-4d %-14.9f %-6.4f %-14d %-14.9f %-4d %-6.4f %s%s'
              % (old, new, af0, x, round_half_up(x), af_pred, j, r,
                 '' if ok_iv else ' IV_BAD',
                 '' if abs(af_pred - (af_pred)) < 1 else ''))

    print('\nJ histogram:', {v: Js.count(v) for v in sorted(set(Js))})

    # exact AF check against the collections on disk
    import sys
    sys.path.insert(0, r'F:\Projects\逆向\tools')
    import sm_afactor
    import struct
    import os
    print('\nExact AF check (observed vs predicted):')
    cases = [
        ('C:\\sm19learn\\A1', 7, 1, 2, 1.181475),
        ('C:\\sm19learn\\E3', 7, 1, 3, 1.181475),
        ('C:\\sm19learn\\E4', 7, 1, 4, 1.181475),
        ('C:\\sm19learn\\G1', 7, 2, 3, 1.181475),
        ('C:\\sm19learn\\G2', 7, 3, 4, 1.181475),
        ('C:\\sm19learn\\G3', 7, 4, 7, 1.181475),
        ('C:\\sm19learn\\G4', 7, 7, 10, 1.181475),
        ('C:\\sm19learn\\H5', 7, 4, 6, 1.181475),
        ('C:\\sm19learn\\F1', 7, 5, 6, 1.181475),
        ('C:\\sm19probe\\TIVX_A_R00', 9, 4, 8, 1.644185108),
        ('C:\\sm19probe\\TIVX_A_R00', 10, 10, 16, 1.647422125),
        ('C:\\sm19probe\\TIVX_A_R01', 7, 2, 3, 1.201648529),
        ('C:\\sm19probe\\TIVX_A_R02', 7, 3, 5, 1.219071123),
        ('C:\\sm19probe\\TIVX_A_R03', 7, 5, 6, 1.239978235),
        ('C:\\sm19probe\\TIVX_A_R04', 7, 6, 8, 1.257013660),
        ('C:\\sm19probe\\TIVX_A_R05', 7, 8, 10, 1.277178040),
    ]
    for coll, slot, old, new, af0 in cases:
        p = os.path.join(coll, 'info', 'ElementInfo.dat')
        try:
            info = open(p, 'rb').read()
        except OSError:
            print('  missing', coll)
            continue
        rec = info[(slot - 1) * 118: slot * 118]
        af1 = sm_afactor.decode_af(rec[28:34])
        iv = struct.unpack_from('<H', rec, 16)[0]
        ratio = sm_afactor.decode_af(rec[34:40])
        pred = af0 + (af0 - 1.01) * (new / old) / (new / old + 15.0)
        print('  %-30s slot%-3d %2d->%2d af1=%.12f pred=%.12f d=%+.2e  iv=%d ratio=%.9f'
              % (os.path.basename(coll), slot, old, new, af1, pred, af1 - pred,
                 iv, ratio))


if __name__ == '__main__':
    main()

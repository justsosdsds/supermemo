# -*- coding: utf-8 -*-
"""Fit candidate models to the exact (old,new,AF0,AF1) data collected so far."""
import math

# (old, new, af0, af1) all verified one-step Topic repetitions
DATA = [
    (1, 2, 1.181475, 1.201648529413),
    (1, 3, 1.181475, 1.210054166668),
    (1, 4, 1.181475, 1.217575000001),
    (2, 3, 1.181475, 1.197063636366),
    (3, 4, 1.181475, 1.195472959185),
    (4, 6, 1.181475, 1.197063636366),
    (4, 7, 1.181475, 1.199390298509),
    (5, 6, 1.181475, 1.194176851854),
    (7, 10, 1.181475, 1.196385869567),
    (4, 8, 1.644185108, 1.718795120000),
    (4, 7, 1.644185108, 1.710443253000),
    (10, 16, 1.647422125, 1.708860402000),
    (8, 14, 1.718795120, 1.792848341000),
    (2, 3, 1.201648529, 1.219071123000),
    (3, 5, 1.219071123, 1.239978235000),
    (1, 2, 1.200000000, 1.222352941000),
]


def rnd(x):
    """Delphi Round is banker's rounding; test both."""
    return round(x)


def main():
    print('old new   af0            af1            ratio   round(old*af0)  J=round  J=ceil')
    Js = []
    for old, new, af0, af1 in DATA:
        x = old * af0
        r = new / old
        jr = new - round(x)
        jc = new - math.ceil(x)
        Js.append(jr)
        print('%3d %3d  %.9f  %.9f  %.4f  %12.4f     %+5d   %+5d'
              % (old, new, af0, af1, r, x, jr, jc))
    from collections import Counter
    print('J(round) histogram:', dict(sorted(Counter(Js).items())))

    print('\nAF update: g = (af1-af0)/(af0-1) vs ratio')
    pts = []
    for old, new, af0, af1 in DATA:
        if abs(af0 - 1.0) < 1e-9:
            continue
        r = new / old
        g = (af1 - af0) / (af0 - 1.0)
        pts.append((r, g))
    for r, g in sorted(pts):
        print('  r=%.6f  g=%.6f' % (r, g))

    # fit g = A * r^B by least squares in log space
    xs = [math.log(p[0]) for p in pts]
    ys = [math.log(p[1]) for p in pts]
    n = len(xs)
    mx = sum(xs) / n
    my = sum(ys) / n
    b = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    a = math.exp(my - b * mx)
    print('\nfit g = %.6f * r^%.6f' % (a, b))
    err = max(abs(a * r ** b - g) / g for r, g in pts)
    print('   max relative error %.4f' % err)

    # fit g = A*ln(r)+B
    b2 = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    # (same as above for ln; do properly)
    x2 = [math.log(p[0]) for p in pts]
    y2 = pts and [p[1] for p in pts]
    mx2 = sum(x2) / n
    my2 = sum(y2) / n
    sl = sum((x - mx2) * (y - my2) for x, y in zip(x2, y2)) / sum((x - mx2) ** 2 for x in x2)
    ic = my2 - sl * mx2
    print('fit g = %.6f*ln(r) + %.6f, max relerr %.4f'
          % (sl, ic, max(abs(sl * math.log(r) + ic - g) / g for r, g in pts)))

    # check AF update forms across DIFFERENT af0 at the same ratio
    print('\nsame ratio, different af0:')
    groups = {}
    for old, new, af0, af1 in DATA:
        groups.setdefault(new / old, []).append((af0, af1))
    for r, lst in sorted(groups.items()):
        if len(lst) > 1:
            print('  ratio %.4f:' % r)
            for af0, af1 in lst:
                print('      af0=%.9f -> af1=%.9f  d=%.9f  g=%.6f'
                      % (af0, af1, af1 - af0, (af1 - af0) / (af0 - 1.0)))


if __name__ == '__main__':
    main()

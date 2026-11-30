"""Offline analysis of the gen -> after_close deltas (read-only)."""
import os, struct, sys

GEN = r'F:\Projects\逆向\work\persist\gen'
NOW = r'C:\supermemo\systems\EX_PERSIST'
DIM, CONTENT = 118, 37


def load(root, rel):
    p = os.path.join(root, rel)
    return open(p, 'rb').read() if os.path.exists(p) else None


def elements(b):
    out = []
    for i in range(len(b) // DIM):
        r = b[i * DIM:(i + 1) * DIM]
        out.append(dict(slot=i + 1, type=r[0], unk1=r[1],
                        title_id=struct.unpack_from('<i', r, 2)[0],
                        comp=struct.unpack_from('<i', r, 6)[0],
                        comp_size=struct.unpack_from('<H', r, 10)[0],
                        rep=struct.unpack_from('<i', r, 12)[0],
                        pack=struct.unpack_from('<I', r, 16)[0],
                        ordinal=struct.unpack_from('<i', r, 40)[0]))
    return out


def contents(b):
    out = []
    for i in range(len(b) // CONTENT):
        out.append(struct.unpack_from('<6H', b, i * CONTENT + 1) + (b[i * CONTENT],))
    return out


def texts(b):
    out, i = [], 0
    while i < len(b):
        st = i
        while i < len(b) and b[i] != 0:
            i += 1
        if i >= len(b):
            break
        raw = b[st:i]
        i += 1
        tid = struct.unpack_from('<i', b, i)[0] if i + 4 <= len(b) else -1
        i += 5
        out.append((tid, raw))
    return out


def show(name, a, b):
    print('### %s: gen=%s now=%s' % (name, None if a is None else len(a), None if b is None else len(b)))


def main():
    for rel in ('info/ElementInfo.dat', 'info/contents.dat', 'info/compon.dat',
                'info/emptyslots.dat', 'registry/Text.rtx', 'registry/Text.lst',
                'registry/Text.ptr', 'registry/Text.mem', 'collection.ini'):
        a, b = load(GEN, rel), load(NOW, rel)
        same = a == b
        print('%-28s %s  gen=%s now=%s' % (rel, 'SAME' if same else 'DIFF',
                                           len(a) if a else a, len(b) if b else b))

    print('\n--- elements (gen | now) ---')
    ea, eb = elements(load(GEN, 'info/ElementInfo.dat')), elements(load(NOW, 'info/ElementInfo.dat'))
    for x, y in zip(ea, eb):
        flag = '' if x == y else '   <== DIFF'
        print('slot%d gen %s' % (x['slot'], x))
        print('slot%d now %s%s' % (y['slot'], y, flag))

    print('\n--- contents rows (parent,first,last,prev,next,kids,byte0) ---')
    ca, cb = contents(load(GEN, 'info/contents.dat')), contents(load(NOW, 'info/contents.dat'))
    for i, (x, y) in enumerate(zip(ca, cb), 1):
        print('row%d gen %s%s' % (i, x, '' if x == y else '  now %s' % (y,)))

    print('\n--- Text.rtx records ---')
    ta, tb = texts(load(GEN, 'registry/Text.rtx')), texts(load(NOW, 'registry/Text.rtx'))
    print('gen records: %d, now: %d' % (len(ta), len(tb)))
    for i in range(max(len(ta), len(tb))):
        x = ta[i] if i < len(ta) else None
        y = tb[i] if i < len(tb) else None
        mark = '   <== DIFF' if x != y else ''
        print('rec%-2d gen %s' % (i, x))
        if mark:
            print('rec%-2d now %s%s' % (i, y, mark))

    print('\n--- Text.lst bytes ---')
    print('gen', load(GEN, 'registry/Text.lst'))
    print('now', load(NOW, 'registry/Text.lst'))
    print('\n--- Text.ptr ---')
    print('gen', list(load(GEN, 'registry/Text.ptr')))
    print('now', list(load(NOW, 'registry/Text.ptr')))
    print('\n--- Text.mem ---')
    ma, mb = load(GEN, 'registry/Text.mem'), load(NOW, 'registry/Text.mem')
    for i in range(0, max(len(ma), len(mb)), 30):
        x, y = ma[i:i + 30], mb[i:i + 30]
        if x != y:
            print('memrec%d gen %s' % (i // 30, x.hex()))
            print('memrec%d now %s' % (i // 30, y.hex()))

    print('\n--- compon.dat blocks 112B ---')
    za, zb = load(GEN, 'info/compon.dat'), load(NOW, 'info/compon.dat')
    n = max(len(za), len(zb)) // 112
    for i in range(n):
        x, y = za[i * 112:(i + 1) * 112], zb[i * 112:(i + 1) * 112]
        if x != y:
            print('block%d gen %s' % (i, x.hex()))
            print('block%d now %s' % (i, y.hex()))
            for j in range(len(x)):
                if x[j] != y[j]:
                    print('   byte %d (block+%d): %02x -> %02x' % (i * 112 + j, j, x[j], y[j]))
    return 0


if __name__ == '__main__':
    sys.exit(main())

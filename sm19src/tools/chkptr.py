import struct, os, sys

def sortkey(t):
    return t.replace(b'[...]', b'\xff').replace(b'[.]', b'\xff')

def check(root):
    mem = open(os.path.join(root,'registry','Text.mem'),'rb').read()
    rtx = open(os.path.join(root,'registry','Text.rtx'),'rb').read()
    ptr = open(os.path.join(root,'registry','Text.ptr'),'rb').read()
    n = len(mem)//30
    texts = {}
    for i in range(n):
        o = i*30
        off = struct.unpack_from('<i', mem, o+10)[0]
        ln = struct.unpack_from('<i', mem, o+14)[0]
        if off >= 1 and ln >= 6:
            texts[i+1] = rtx[off-1:off-1+ln-6]
    ids = [struct.unpack_from('<i', ptr, i)[0] for i in range(0, len(ptr), 4)]
    print(root)
    print(' ptr ids:', ids)
    bad = 0
    for i in range(1, len(ids)):
        a = sortkey(texts.get(ids[i-1], b''))
        b = sortkey(texts.get(ids[i], b''))
        if a > b:
            print('  NOT SORTED at %d: member %d (%r) > member %d (%r)' % (i-1, ids[i-1], a[:30], ids[i], b[:30]))
            bad += 1
    print(' violations:', bad)

for r in sys.argv[1:]:
    check(r)

import struct, os
ROOT = r'C:\supermemo\systems'
DIM = 118

def show(coll):
    p = os.path.join(ROOT, coll, 'info', 'ElementInfo.dat')
    data = open(p, 'rb').read()
    n = len(data) // DIM
    print('===', coll, n, 'records')
    for i in range(n):
        r = data[i*DIM:(i+1)*DIM]
        title = struct.unpack_from('<i', r, 2)[0]
        # suspected reference-no at +44 (from SetReferenceNo decompile)
        v44 = struct.unpack_from('<i', r, 44)[0]
        v40 = struct.unpack_from('<i', r, 40)[0]
        v48 = struct.unpack_from('<i', r, 48)[0]
        v114 = struct.unpack_from('<i', r, 114)[0]
        print(' slot %2d title %4d  +40=%12d +44=%12d +48=%12d   +114=%d' % (i+1, title, v40, v44, v48, v114))

show('EXTEST')
show('ABC of SuperMemo 19.bak_verify')
show('EXTEST_base')

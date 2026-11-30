import struct
def blk(p, off, n=81):
    return open(p,'rb').read()[off:off+n]
g=r'F:\Projects\逆向\work\persist\gen\info\compon.dat'
n=r'C:\supermemo\systems\EX_PERSIST\info\compon.dat'
for off,label in ((2493,'slot2 comp'),(2578,'slot3 comp'),(2663,'slot4 comp')):
    a=blk(g,off); b=blk(n,off)
    print('== %s @%d ==' % (label, off))
    print(' gen', a.hex())
    print(' now', b.hex())
    for i in range(len(a)):
        if a[i]!=b[i]: print('   +%d: %02x -> %02x' % (i, a[i], b[i]))

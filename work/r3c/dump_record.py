import struct
p = r'C:\supermemo\systems\EXTEST\info\ElementInfo.dat'
d = open(p, 'rb').read()
for slot in (1, 2, 4):
    r = d[(slot-1)*118: slot*118]
    print('=== slot', slot, 'titleId', struct.unpack_from('<i', r, 2)[0])
    for off in range(0, 118, 16):
        chunk = r[off:off+16]
        hexs = ' '.join('%02x' % b for b in chunk)
        print('  +%3d  %-47s' % (off, hexs))
    print()

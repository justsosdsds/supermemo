import struct

b = open(r'C:\supermemo\sm19.exe','rb').read()
print('len', len(b))
print('MZ', b[:2])
pe = struct.unpack_from('<I', b, 0x3C)[0]
print('PE off', pe, b[pe:pe+4])
machine, nsec, tstamp, symptr, nsyms, optsize, chars = struct.unpack_from('<HHIIIHH', b, pe+4)
print('machine %04x nsec %d optsize %d chars %04x' % (machine, nsec, optsize, chars))
opt = pe+24
magic = struct.unpack_from('<H', b, opt)[0]
print('opt magic %04x' % magic)
if magic == 0x10b:
    ddoff = opt+96
    print('PE32')
elif magic == 0x20b:
    ddoff = opt+112
    print('PE32+')
else:
    ddoff=None
print('subsystem', struct.unpack_from('<H', b, opt+68)[0])
# data directories
names=['export','import','resource','exception','cert','reloc','debug','arch','gp','tls','loadcfg','bound','iat','delay','clr','reserved']
for i,nm in enumerate(names):
    rva,sz = struct.unpack_from('<II', b, ddoff+i*8)
    if rva or sz:
        print(' dir %-9s rva=%08x size=%d' % (nm, rva, sz))
# sections
sec = pe+24+optsize
print('sections:')
for i in range(nsec):
    o = sec+i*40
    name = b[o:o+8].rstrip(b'\0')
    vsize, vaddr, rawsize, rawptr = struct.unpack_from('<IIII', b, o+8)
    print('  %-8s vaddr=%08x vsize=%08x raw=%08x rawsize=%08x' % (name.decode(errors='replace'), vaddr, vsize, rawptr, rawsize))
print('BSJB at', b.find(b'BSJB'))

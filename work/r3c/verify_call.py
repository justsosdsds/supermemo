import struct

b = open(r'C:\supermemo\sm19.exe', 'rb').read()
pe = struct.unpack_from('<I', b, 0x3C)[0]
nsec = struct.unpack_from('<H', b, pe+6)[0]
optsize = struct.unpack_from('<H', b, pe+20)[0]
base = struct.unpack_from('<I', b, pe+24+28)[0]
sec = pe+24+optsize
secs = []
for i in range(nsec):
    o = sec + i*40
    name = b[o:o+8].rstrip(b'\0').decode('latin1')
    vsize, vaddr, rawsize, rawptr = struct.unpack_from('<IIII', b, o+8)
    secs.append((name, base+vaddr, vsize, rawptr, rawsize))


def va2off(va):
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if vaddr <= va < vaddr + vsize:
            return rawptr + (va - vaddr)
    return None


for call_va in (0xa6a085, 0xa6f6e4):
    o = va2off(call_va)
    if call_va == 0xa6a085:
        raw = b[o:o+5]
        rel = struct.unpack_from('<i', raw, 1)[0]
        target = call_va + 5 + rel
        print('call at %08x: %s -> target %08x' % (call_va, raw.hex(), target))
    else:
        print('bytes at %08x: %s' % (call_va, b[o:o+32].hex()))

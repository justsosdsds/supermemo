import struct, sys

b = open(r'C:\supermemo\sm19.exe','rb').read()
pe = struct.unpack_from('<I', b, 0x3C)[0]
opt = pe+24
ImageBase = struct.unpack_from('<I', b, opt+28)[0]
DllChars = struct.unpack_from('<H', b, opt+70)[0]
print('ImageBase=%08x DllCharacteristics=%04x' % (ImageBase, DllChars))
print('  DYNAMIC_BASE(ASLR)=', bool(DllChars & 0x40))

nsec = struct.unpack_from('<H', b, pe+6)[0]
optsize = struct.unpack_from('<H', b, pe+20)[0]
sec = pe+24+optsize
secs=[]
for i in range(nsec):
    o = sec+i*40
    name = b[o:o+8].rstrip(b'\0').decode('latin1')
    vsize, vaddr, rawsize, rawptr = struct.unpack_from('<IIII', b, o+8)
    secs.append((name, vaddr, vsize, rawptr, rawsize))
    print('  %-8s vaddr=%08x vsize=%08x raw=%08x rawsize=%08x' % (name, vaddr, vsize, rawptr, rawsize))

def off2rva(off):
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if rawptr <= off < rawptr+rawsize:
            return vaddr + (off-rawptr)
    return None
def rva2off(rva):
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if vaddr <= rva < vaddr+max(vsize,rawsize):
            return rawptr + (rva-vaddr)
    return None

def find_all_utf16(pat):
    pb = pat.encode('utf-16-le')
    out=[]; i=0
    while True:
        i = b.find(pb, i)
        if i<0: break
        out.append(i); i+=1
    return out

targets = {}
for pat in ['\\info\\emptyslots.dat', 'Error saving emptyslots.dat', 'Error reading empty slots file',
            'Error adding to empty filespace slots file', 'Original empty slots file reports ',
            'Internal error: ', '\\info\\contents.dat']:
    for off in find_all_utf16(pat):
        rva = off2rva(off)
        va = ImageBase + rva if rva else None
        targets[va] = (pat, off, rva)
        print('%-45s file=%d rva=%08x va=%08x' % (pat, off, rva or 0, va or 0))

# text section bytes
tname, tvaddr, tvsize, trawptr, trawsize = secs[0]
text = b[trawptr:trawptr+trawsize]
print('text section file %08x..%08x rva %08x' % (trawptr, trawptr+trawsize, tvaddr))

# scan text for imm32 equal to each target va
for va,(pat,off,rva) in targets.items():
    if va is None: continue
    patt = struct.pack('<I', va)
    hits=[]
    i=0
    while True:
        i = text.find(patt, i)
        if i<0: break
        hits.append(trawptr+i)
        i+=1
    print('%s -> imm32 hits at file offsets %s (rva %s)' % (pat, hits, [hex(off2rva(h)) for h in hits]))

import struct, os, sys

def scan(root):
    mem = open(os.path.join(root,'registry','Text.mem'),'rb').read()
    rtx = open(os.path.join(root,'registry','Text.rtx'),'rb').read()
    n = len(mem)//30
    print('==', root, 'rtx', len(rtx), 'members', n)
    covered = []
    for i in range(n):
        o=i*30
        off=struct.unpack_from('<i',mem,o+10)[0]
        ln=struct.unpack_from('<i',mem,o+14)[0]
        if off>=1 and ln>=6:
            covered.append((off-1, off-1+ln, i+1))
    covered.sort()
    # 找不连续的空档
    pos = 0
    gaps=[]
    for s,e,m in covered:
        if s > pos:
            gaps.append((pos, s))
        pos = max(pos, e)
    if pos < len(rtx):
        gaps.append((pos, len(rtx)))
    print(' gaps:', [(a,b,b-a) for a,b in gaps])
    for a,b in gaps:
        blob = rtx[a:b]
        # 在空档里找 <text> 0x00 <int32 k> 0x01 形式的记录（k 在 1..n）
        idx = 0
        found=[]
        while idx < len(blob)-6:
            z = blob.find(b'\x00', idx)
            if z < 0 or z+6 > len(blob):
                break
            k = struct.unpack_from('<i', blob, z+1)[0]
            tail = blob[z+5]
            if 1 <= k <= n and tail == 1:
                found.append((a+idx, a+z, k, blob[idx:z][:40]))
                idx = z+6
            else:
                idx = idx+1
        for startstext, z, k, txt in found[:12]:
            print('  record in gap: at %d (len %d) member=%d text=%r' % (startstext, z-startstext, k, txt))
        if not found:
            print('  gap %d..%d: no parseable record (first bytes %r)' % (a,b,blob[:24]))

for r in sys.argv[1:]:
    scan(r)

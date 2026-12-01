import struct, os, sys

def dump(root):
    mem = open(os.path.join(root,'registry','Text.mem'),'rb').read()
    rtx = open(os.path.join(root,'registry','Text.rtx'),'rb').read()
    print(root, 'rtx bytes', len(rtx), 'members', len(mem)//30)
    for i in range(len(mem)//30):
        o=i*30
        uc=struct.unpack_from('<i',mem,o)[0]
        lt=mem[o+4]
        off=struct.unpack_from('<i',mem,o+10)[0]
        ln=struct.unpack_from('<i',mem,o+14)[0]
        lr=struct.unpack_from('<i',mem,o+18)[0]
        # validate: rtx[off-1+ln-6] should be 0 and int32 at off-1+ln-5 == member and byte 0x01
        ok='?'
        mid=None
        if off>=1 and ln>=6 and off-1+ln <= len(rtx):
            nul=rtx[off-1+ln-6]
            mid=struct.unpack_from('<i',rtx,off-1+ln-5)[0]
            tail=rtx[off-1+ln-1]
            ok='ok' if (nul==0 and tail==1) else 'BAD(nul=%d tail=%d)'%(nul,tail)
            body=rtx[off-1:off-1+ln-6]
        else:
            body=b''
        print(' mem %2d uc=%d lt=%d off=%5d len=%4d lstRel=%3d %s mid=%s body=%r' % (i+1,uc,lt,off,ln,lr,ok,mid,body[:36]))

for r in sys.argv[1:]:
    dump(r)
    print()

import os, struct
DIM, CONTENT = 118, 37
def dump(coll):
    info=open(os.path.join(coll,'info','ElementInfo.dat'),'rb').read()
    cont=open(os.path.join(coll,'info','contents.dat'),'rb').read()
    rtx=open(os.path.join(coll,'registry','Text.rtx'),'rb').read()
    texts={}
    i=0
    while i < len(rtx):
        st=i
        while i<len(rtx) and rtx[i]!=0: i+=1
        if i>=len(rtx): break
        raw=bytes(rtx[st:i]); i+=1
        tid=struct.unpack_from('<i',rtx,i)[0] if i+4<=len(rtx) else -1
        i+=5
        texts.setdefault(tid, raw.replace(b'\x02',b''))
    print('=== %s  slots=%d contents=%d' % (coll, len(info)//DIM, len(cont)//CONTENT))
    for k in range(len(info)//DIM):
        r=info[k*DIM:(k+1)*DIM]
        t=r[0]; tid=struct.unpack_from('<i',r,2)[0]; comp=struct.unpack_from('<i',r,6)[0]
        print('  slot%-2d type=%d title_id=%-4d comp=%d  title=%r' % (k+1,t,tid,comp,texts.get(tid,b'')[:40]))
    for k in range(len(cont)//CONTENT):
        r=cont[k*CONTENT:(k+1)*CONTENT]
        print('  crow%-2d parent=%d first=%d last=%d prev=%d next=%d kids=%d' % ((k+1,)+struct.unpack_from('<6H',r,1)))
    d=os.path.join(coll,'elements')
    print('  bodies:', sorted(os.listdir(d)))
    print()
for c in (r'C:\supermemo\systems\EXTEST', r'C:\supermemo\systems\ABC of SuperMemo 19', r'C:\supermemo\systems\EX_PERSIST'):
    dump(c)

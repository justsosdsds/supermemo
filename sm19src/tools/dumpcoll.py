import sys, struct, os

def dump(root):
    print("="*70)
    print("COLLECTION:", root)
    info = open(os.path.join(root,'info','ElementInfo.dat'),'rb').read()
    n = len(info)//118
    print("ElementInfo.dat: %d bytes, %d slots" % (len(info), n))
    print(" slot type unk1 titleId componPos unkId  unk3  unk4  unk5  tpl concept ordinal")
    for i in range(n):
        o=i*118
        etype=info[o]; unk1=info[o+1]
        titleId=struct.unpack_from('<i',info,o+2)[0]
        comp=struct.unpack_from('<i',info,o+6)[0]
        uid=struct.unpack_from('<i',info,o+10)[0]
        u3=struct.unpack_from('<i',info,o+14)[0]
        u4=struct.unpack_from('<i',info,o+18)[0]
        u5=struct.unpack_from('<i',info,o+22)[0]
        tpl=struct.unpack_from('<i',info,o+61)[0]
        con=struct.unpack_from('<i',info,o+65)[0]
        ordv=struct.unpack_from('<d',info,o+103)[0] if False else None
        print(" %3d %4d %4d %7d %9d %6d %5d %5d %5d %4d %5d" % (i+1,etype,unk1,titleId,comp,uid,u3,u4,u5,tpl,con),
              "ordraw=",info[o+103:o+109].hex())
    c = open(os.path.join(root,'info','contents.dat'),'rb').read()
    m = len(c)//37
    print("contents.dat: %d bytes, %d rows" % (len(c), m))
    print(" row flags parent first last prev next desc +23 childcnt")
    for i in range(m):
        o=i*37
        flags=c[o]
        par,=struct.unpack_from('<H',c,o+1)
        fst,=struct.unpack_from('<H',c,o+5)
        lst,=struct.unpack_from('<H',c,o+9)
        prv,=struct.unpack_from('<H',c,o+13)
        nxt,=struct.unpack_from('<H',c,o+17)
        dsc,=struct.unpack_from('<H',c,o+21)
        u23,=struct.unpack_from('<H',c,o+23)
        cc,=struct.unpack_from('<H',c,o+25)
        print(" %3d %5d %6d %5d %4d %4d %4d %4d %3d %8d" % (i+1,flags,par,fst,lst,prv,nxt,dsc,u23,cc))
        print("      tail:", c[o+27:o+37].hex())
    ep = os.path.join(root,'info','emptyslots.dat')
    if os.path.exists(ep):
        b=open(ep,'rb').read()
        print("emptyslots.dat: %d bytes ->" % len(b), list(struct.unpack('<%di'%(len(b)//4), b)) if len(b)>=4 else [])
    mem = os.path.join(root,'registry','Text.mem')
    if os.path.exists(mem):
        b=open(mem,'rb').read()
        k=len(b)//30
        print("Text.mem: %d members"%k)
        rtx=open(os.path.join(root,'registry','Text.rtx'),'rb').read() if os.path.exists(os.path.join(root,'registry','Text.rtx')) else b''
        lst=open(os.path.join(root,'registry','Text.lst'),'rb').read() if os.path.exists(os.path.join(root,'registry','Text.lst')) else b''
        nodes=len(lst)//8
        for i in range(k):
            o=i*30
            uc=struct.unpack_from('<i',b,o)[0]
            lt=b[o+4]
            off=struct.unpack_from('<i',b,o+10)[0]
            ln=struct.unpack_from('<i',b,o+14)[0]
            lr=struct.unpack_from('<i',b,o+18)[0]
            txt=rtx[off-1:off-1+ln-6] if off>=1 and ln>=6 else b''
            chain=[]
            cur=lr; g=0
            while cur!=0 and 1<=cur<=nodes and g<50:
                no=(cur-1)*8
                chain.append(struct.unpack_from('<i',lst,no)[0])
                cur=struct.unpack_from('<i',lst,no+4)[0]; g+=1
            print("  mem %2d uc=%d lt=%d off=%d len=%d lstRel=%d chain=%s text=%r"%(i+1,uc,lt,off,ln,lr,chain,txt[:40]))

for r in sys.argv[1:]:
    dump(r)

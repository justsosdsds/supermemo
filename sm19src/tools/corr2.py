import struct, os, glob

def read(p, dflt=b''):
    try:
        return open(p,'rb').read()
    except OSError:
        return dflt

def facts(root):
    info = read(os.path.join(root,'info','ElementInfo.dat'))
    n = len(info)//118 if info else 0
    titles=[struct.unpack_from('<i',info,i*118+2)[0] for i in range(n)] if n else []
    comps=[struct.unpack_from('<i',info,i*118+6)[0] for i in range(n)] if n else []
    free=[i+1 for i,t in enumerate(titles) if t==-1]
    c = read(os.path.join(root,'info','contents.dat'))
    m = len(c)//37 if c else 0
    deadrows=[i+1 for i in range(m) if c[i*37]==1]
    ep = read(os.path.join(root,'info','emptyslots.dat'))
    es = list(struct.unpack('<%di'%(len(ep)//4), ep)) if len(ep)>=4 else []
    els=[]
    d=os.path.join(root,'elements')
    if os.path.isdir(d):
        for f in os.listdir(d):
            base=f.rsplit('.',1)[0]
            try: els.append(int(base))
            except ValueError: pass
    els.sort()
    return dict(root=root,slots=n,titles=titles,comps=comps,free=free,rows=m,deadrows=deadrows,emptyslots=es,epbytes=len(ep),selfiles=els)

rows=[]
for base in [r'C:\supermemo\systems', r'F:\Projects\逆向\run\systems', r'F:\Projects\逆向\extracted\systems',
             r'F:\Projects\逆向\_tmp', r'F:\Projects\逆向\sm19src\work', r'F:\Projects\逆向\work']:
    for d in glob.glob(os.path.join(base,'**'), recursive=True):
        if os.path.isfile(os.path.join(d,'info','ElementInfo.dat')):
            rows.append(facts(d))

seen=set()
for f in rows:
    key=os.path.realpath(f['root'])
    if key in seen: continue
    seen.add(key)
    miss=[s for s in range(1,f['slots']+1) if s not in f['selfiles']]
    print("%-58s slots=%2d rows=%2d dead=%s free=%s elemfiles=missing%s emptyslots=%s(%dB)" % (
        f['root'], f['slots'], f['rows'], f['deadrows'], f['free'], miss, f['emptyslots'], f['epbytes']))

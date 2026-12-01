import re, sys, struct
b = open(r'C:\supermemo\sm19.exe','rb').read()
print('exe size', len(b))

# ASCII strings
print('=== ASCII strings with eference/itation/source ===')
seen=0
for m in re.finditer(rb'[\x20-\x7e]{5,}', b):
    s = m.group().decode('latin1')
    low = s.lower()
    if 'eference' in s or 'citation' in low or 'citation' in s:
        print(hex(m.start()), repr(s))
        seen += 1
print('count', seen)

print('=== UTF-16LE strings with eference/itation ===')
n=len(b); i=0; cnt=0
while i < n-1:
    j=i; s=[]
    while j < n-1:
        c=b[j] | (b[j+1]<<8)
        if c==0: break
        if 32<=c<127 or c in (9,10,13):
            s.append(chr(c)); j+=2
        else:
            break
    if j-i >= 10:
        t=''.join(s)
        if 'eference' in t or 'itation' in t:
            print(hex(i), repr(t[:220]))
            cnt += 1
    i += 2
print('count', cnt)

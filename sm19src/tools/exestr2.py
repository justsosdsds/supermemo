import re, sys

b = open(r'C:\supermemo\sm19.exe','rb').read()

# Extract UTF-16LE printable strings (ASCII-ish) from a region
def strings_utf16(start, end, minlen=4):
    out=[]
    i=start
    cur=[]
    curstart=start
    while i+1 < end:
        lo=b[i]; hi=b[i+1]
        c=lo | (hi<<8)
        if 32 <= c < 127 or c in (9,10,13):
            if not cur: curstart=i
            cur.append(chr(c))
            i+=2
        else:
            if len(cur)>=minlen:
                out.append((curstart, ''.join(cur)))
            cur=[]
            i+=2
    if len(cur)>=minlen:
        out.append((curstart, ''.join(cur)))
    return out

start=int(sys.argv[1]); end=int(sys.argv[2])
for off,s in strings_utf16(start,end,int(sys.argv[3]) if len(sys.argv)>3 else 4):
    print("%8d  %s" % (off, s))

import re, sys
b = open(r'C:\supermemo\sm19.exe','rb').read()
start = int(sys.argv[1], 0)
end   = int(sys.argv[2], 0)
seg = b[start:end]
for m in re.finditer(rb'[\x09\x0a\x0d\x20-\x7e]{3,}', seg):
    off = start + m.start()
    s = m.group().decode('latin1')
    print('%08x  %s' % (off, s))

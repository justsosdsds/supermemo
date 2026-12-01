import os, struct, sys, glob

ROOT = r'C:\supermemo\systems'
DIM = 118

def dump_coll(path):
    name = os.path.basename(path)
    ei = os.path.join(path, 'info', 'ElementInfo.dat')
    if not os.path.exists(ei):
        return
    data = open(ei, 'rb').read()
    n = len(data) // DIM
    print('=== %s  ElementInfo=%d bytes -> %d records' % (name, len(data), n))
    for i in range(n):
        r = data[i*DIM:(i+1)*DIM]
        typ = r[0]; title = struct.unpack_from('<i', r, 2)[0]
        comp = struct.unpack_from('<i', r, 6)[0]
        tpl = struct.unpack_from('<i', r, 61)[0]
        con = struct.unpack_from('<i', r, 65)[0]
        b109 = r[109]
        b110_113 = r[110:114]
        i114 = struct.unpack_from('<i', r, 114)[0]
        print('  slot %2d type %d title %4d comp %4d tpl %3d con %3d  +109=%02x +110..113=%s +114..117=%s i32=%d'
              % (i+1, typ, title, comp, tpl, con, b109, b110_113.hex(), r[114:118].hex(), i114))
    # registry listing
    reg = os.path.join(path, 'registry')
    if os.path.isdir(reg):
        files = sorted(os.listdir(reg))
        print('  registry:', files)

for d in sorted(glob.glob(os.path.join(ROOT, '*'))):
    if os.path.isdir(d):
        try:
            dump_coll(d)
        except Exception as e:
            print('ERR', d, e)

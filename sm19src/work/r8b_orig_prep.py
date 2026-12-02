# -*- coding: utf-8 -*-
"""准备原版交叉验证副本：把 collection.ini 里所有 C:\\supermemo\\systems 路径
改到副本自身（避免原版往 systems 目录写 postponed.sub），然后用**我们的**
sm19.exe 在 slot 1 上建一条引用，最后 dump 引用文件。"""
import os
import struct
import subprocess
import time

COLL = r'C:\sm19probe\R8B_ORIG'
SM = r'F:\Projects\逆向\sm19src\work\r8bin\sm19.exe'
LOG = r'F:\Projects\逆向\sm19src\work\r8b\logs\orig_add.refs.log'
OUT = r'F:\Projects\逆向\sm19src\work\r8b\orig_before.txt'


def fix_ini():
    p = os.path.join(COLL, 'collection.ini')
    raw = open(p, 'rb').read()
    for enc in ('utf-8', 'cp936'):
        try:
            s = raw.decode(enc)
            break
        except Exception:
            continue
    new = s
    for a, b in [
        (r'c:\supermemo\systems\extest', COLL),
        (r'c:\supermemo\systems\abc of supermemo 19', COLL),
    ]:
        new = new.replace(a, b)
    open(p, 'wb').write(new.encode(enc))
    left = new.lower().count('supermemo\\systems')
    print('ini encoding=%s, remaining systems refs=%d' % (enc, left))
    for line in new.splitlines():
        if 'Subset' in line or line.startswith('Text=') or line.startswith('HTML='):
            print('   ', line)


def add_ref():
    if os.path.isfile(LOG):
        os.remove(LOG)
    args = [SM, '--open=' + COLL, '--slot=1', '--auto-silent=1',
            '--auto-reflog=' + LOG, '--elclick=MIAddReference',
            '--auto-reftext=Title: ORIG-READ-CHECK Author: R8B '
            'Date: 2026-12-02 Source: smrefs.pas Comment: created by R8']
    p = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        p.wait(timeout=12)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
    time.sleep(0.5)
    print(open(LOG, encoding='utf-8', errors='replace').read().strip())


def dump():
    def rd(p):
        return open(os.path.join(COLL, p), 'rb').read() if os.path.isfile(os.path.join(COLL, p)) else b''

    def elems():
        d = rd(r'info\ElementInfo.dat')
        out = []
        for i in range(len(d) // 118):
            r = d[i * 118:(i + 1) * 118]
            out.append((i + 1, r[0], struct.unpack_from('<i', r, 2)[0],
                        struct.unpack_from('<i', r, 44)[0]))
        return out

    mem = rd(r'registry\Reference.mem')
    rtx = rd(r'registry\Reference.rtx')
    lst = rd(r'registry\Reference.lst')
    ptr = rd(r'registry\Reference.ptr')
    dat = rd(r'registry\reference.dat')
    tmem = rd(r'registry\Text.mem')
    lines = []
    lines.append('elements (slot, type, titleId, +44):')
    for e in elems():
        lines.append('  %s' % (e,))
    lines.append('Reference.mem %d bytes' % len(mem))
    for i in range(len(mem) // 30):
        r = mem[i * 30:(i + 1) * 30]
        lines.append('  rec %d: use=%d lt=%d off=%d len=%d lst=%d slot=%d'
                     % (i + 1, struct.unpack_from('<i', r, 0)[0], r[4],
                        struct.unpack_from('<i', r, 10)[0],
                        struct.unpack_from('<i', r, 14)[0],
                        struct.unpack_from('<i', r, 18)[0],
                        struct.unpack_from('<i', r, 22)[0]))
    lines.append('Reference.rtx %d bytes: %r' % (len(rtx), rtx))
    lines.append('Reference.lst %d bytes: %s'
                 % (len(lst), [struct.unpack_from('<ii', lst, i * 8)
                               for i in range(len(lst) // 8)]))
    lines.append('Reference.ptr %d bytes: %s'
                 % (len(ptr), [struct.unpack_from('<i', ptr, i * 4)
                               for i in range(len(ptr) // 4)]))
    lines.append('reference.dat %d bytes: %s'
                 % (len(dat), [struct.unpack_from('<8i', dat, i * 32)
                               for i in range(len(dat) // 32)]))
    lines.append('Text.mem %d bytes' % len(tmem))
    for i in range(len(tmem) // 30):
        r = tmem[i * 30:(i + 1) * 30]
        lines.append('  T%d use=%d lt=%d off=%d len=%d lst=%d'
                     % (i + 1, struct.unpack_from('<i', r, 0)[0], r[4],
                        struct.unpack_from('<i', r, 10)[0],
                        struct.unpack_from('<i', r, 14)[0],
                        struct.unpack_from('<i', r, 18)[0]))
    txt = '\n'.join(lines)
    open(OUT, 'w', encoding='utf-8').write(txt + '\n')
    print(txt)


if __name__ == '__main__':
    fix_ini()
    add_ref()
    dump()

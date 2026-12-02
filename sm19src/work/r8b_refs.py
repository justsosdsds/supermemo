# -*- coding: utf-8 -*-
"""R8B: references 功能验证（建 -> 读 -> 改 -> 删），每一步都做逐字节 dump。

用法: python -X utf8 work/r8b_refs.py
"""
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import time

SRC = r'C:\supermemo\systems\EXTEST'
BASE = r'C:\sm19probe'
COLL = os.path.join(BASE, 'R8B_REF')
SM = r'F:\Projects\逆向\sm19src\work\r8bin\sm19.exe'
WORK = r'F:\Projects\逆向\sm19src\work\r8b'
LOGS = os.path.join(WORK, 'logs')
OUT = os.path.join(WORK, 'r8b_report.txt')

F_REL = [
    r'info\ElementInfo.dat',
    r'registry\Reference.mem', r'registry\Reference.rtx',
    r'registry\Reference.lst', r'registry\Reference.ptr',
    r'registry\reference.dat',
    r'registry\Text.mem', r'registry\Text.rtx',
    r'registry\Text.lst', r'registry\Text.ptr',
]

STEP_LOG = []


def log(s=''):
    print(s)
    STEP_LOG.append(s)


def i32(d, o):
    return struct.unpack_from('<i', d, o)[0]


def sha(p):
    if not os.path.isfile(p):
        return 'MISSING'
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        h.update(f.read())
    return h.hexdigest()[:16]


def size(p):
    return os.path.getsize(p) if os.path.isfile(p) else -1


def rd(p):
    if not os.path.isfile(p):
        return b''
    with open(p, 'rb') as f:
        return f.read()


def fresh():
    if os.path.isdir(COLL):
        shutil.rmtree(COLL)
    os.makedirs(BASE, exist_ok=True)
    shutil.copytree(SRC, COLL)
    kno = SRC + '.Kno'
    if os.path.isfile(kno):
        shutil.copy2(kno, COLL + '.Kno')
    os.makedirs(LOGS, exist_ok=True)


def snapshot(tag):
    return {f: (sha(os.path.join(COLL, f)), size(os.path.join(COLL, f)))
            for f in F_REL}


def run(tag, args, wait=12):
    lp = os.path.join(LOGS, tag + '.refs.log')
    if os.path.isfile(lp):
        os.remove(lp)
    cmd = [SM, '--open=' + COLL, '--slot=7', '--auto-silent=1',
           '--auto-reflog=' + lp] + args
    p = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        p.wait(timeout=wait)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
    time.sleep(0.4)
    txt = rd(lp).decode('utf-8', 'replace')
    log('--- run %s: %s' % (tag, ' '.join(args)))
    for line in txt.splitlines():
        if '[' in line or 'ERR' in line:
            log('    ' + line.strip())
    return txt


def show_elements():
    d = rd(os.path.join(COLL, r'info\ElementInfo.dat'))
    log('    ElementInfo.dat: %d 字节 = %d 条记录' % (len(d), len(d) // 118))
    title = None
    for i in range(len(d) // 118):
        r = d[i * 118:(i + 1) * 118]
        t = i32(r, 2)
        refno = i32(r, 44)
        if i + 1 == 7:
            title = t
        log('      slot %2d type=%d title=%4d +44=%d' % (i + 1, r[0], t, refno))
    return title


def show_ref_registry():
    mem = rd(os.path.join(COLL, r'registry\Reference.mem'))
    rtx = rd(os.path.join(COLL, r'registry\Reference.rtx'))
    lst = rd(os.path.join(COLL, r'registry\Reference.lst'))
    ptr = rd(os.path.join(COLL, r'registry\Reference.ptr'))
    dat = rd(os.path.join(COLL, r'registry\reference.dat'))
    log('    Reference.mem  %d 字节 / %d 条' % (len(mem), len(mem) // 30))
    for i in range(len(mem) // 30):
        r = mem[i * 30:(i + 1) * 30]
        log('      rec %d: use=%d linkType=%d off=%d len=%d lst=%d slot=%d unk=%d'
            % (i + 1, i32(r, 0), r[4], i32(r, 10), i32(r, 14), i32(r, 18),
               i32(r, 22), i32(r, 26)))
    log('    Reference.rtx  %d 字节: %r' % (len(rtx), rtx[:200]))
    log('    Reference.lst  %d 字节 / %d 节点: %s'
        % (len(lst), len(lst) // 8,
           [(i32(lst, i * 8), i32(lst, i * 8 + 4)) for i in range(len(lst) // 8)]))
    log('    Reference.ptr  %d 字节: %s'
        % (len(ptr), [i32(ptr, i * 4) for i in range(len(ptr) // 4)]))
    log('    reference.dat  %d 字节 / %d 条' % (len(dat), len(dat) // 32))
    for i in range(len(dat) // 32):
        log('      rec %d: %s' % (i + 1,
            [i32(dat, i * 32 + k) for k in range(0, 32, 4)]))
    return mem, rtx, lst, ptr, dat


def show_text_registry():
    mem = rd(os.path.join(COLL, r'registry\Text.mem'))
    rtx = rd(os.path.join(COLL, r'registry\Text.rtx'))
    lst = rd(os.path.join(COLL, r'registry\Text.lst'))
    ptr = rd(os.path.join(COLL, r'registry\Text.ptr'))
    log('    Text.mem  %d 字节 / %d 条' % (len(mem), len(mem) // 30))
    for i in range(len(mem) // 30):
        r = mem[i * 30:(i + 1) * 30]
        log('      T%2d use=%d lt=%d off=%d len=%d lst=%d'
            % (i + 1, i32(r, 0), r[4], i32(r, 10), i32(r, 14), i32(r, 18)))
    log('    Text.lst  %d 字节 / %d 节点' % (len(lst), len(lst) // 8))
    log('    Text.ptr  %d 字节: %s'
        % (len(ptr), [i32(ptr, i * 4) for i in range(len(ptr) // 4)]))
    return mem, rtx, lst, ptr


def chain(mem, lst, member):
    """成员 useCount 与链上槽位（按 smtextreg.ChainSlots 的口径）"""
    base = (member - 1) * 30
    use = i32(mem, base)
    lstrel = i32(mem, base + 18)
    slots = []
    cur = lstrel
    guard = 0
    while 1 <= cur <= len(lst) // 8 and guard < 1000:
        off = (cur - 1) * 8
        slots.append(i32(lst, off))
        cur = i32(lst, off + 4)
        guard += 1
    return use, slots


def diff_snaps(a, b):
    log('    --- 文件级 diff（tag 前后）---')
    for f in F_REL:
        fsz = (a[f][1], b[f][1])
        same = a[f][0] == b[f][0]
        log('      %-28s %6d -> %6d   %s'
            % (f, fsz[0], fsz[1], 'SAME' if same else 'CHANGED'))
    return {f: (a[f][0] != b[f][0]) for f in F_REL}


def main():
    os.makedirs(WORK, exist_ok=True)
    fresh()
    log('# R8B references 功能验证  ' + time.strftime('%Y-%m-%d %H:%M:%S'))
    log('# 集合副本: ' + COLL)
    log('')
    fails = []

    def check(name, ok, detail=''):
        log(('PASS ' if ok else 'FAIL ') + name + ('   ' + str(detail) if detail else ''))
        if not ok:
            fails.append(name)

    log('## 0. 基线')
    s0 = snapshot('base')
    diff_snaps({f: ('x', 0) for f in F_REL}, s0) if False else None
    for f in F_REL:
        log('    %-28s %6d  %s' % (f, s0[f][1], s0[f][0]))
    title0 = show_elements()
    log('    slot 7 的标题 Text 成员 = %d' % title0)
    show_ref_registry()
    log('')

    log('## 1. MIAddReferenceClick（从 0 建引用）')
    txt = run('add', ['--elclick=MIAddReference',
                      '--auto-reftext=Title: TITLE-ONE Author: AUTHOR-ONE '
                      'Date: DATE-ONE Source: SOURCE-ONE E-mail: EMAIL-ONE '
                      'Link: LINK-ONE Comment: COMMENT-ONE'])
    s1 = snapshot('add')
    d1 = diff_snaps(s0, s1)
    title1 = show_elements()
    mem, rtx, lst, ptr, dat = show_ref_registry()
    tmem, trtx, tlst, tptr = show_text_registry()
    if dat:
        tid = i32(dat, 4)
        use, slots = chain(tmem, tlst, tid)
        log('    reference.dat+4 = Text %d -> use=%d chain=%s' % (tid, use, slots))
    log('    --- 建引用的字段断言 ---')
    check('建：+44 == 1', i32(rd(os.path.join(COLL, r'info\ElementInfo.dat')),
                             6 * 118 + 44) == 1)
    check('建：+2 标题 -> 17', title1 == 17, title1)
    check('建：Reference.mem = 30B / use=1 lt=0 off=1 len=129 lst=1',
          len(mem) == 30 and (i32(mem, 0), mem[4], i32(mem, 10), i32(mem, 14),
                              i32(mem, 18)) == (1, 0, 1, 129, 1),
          (i32(mem, 0), mem[4], i32(mem, 10), i32(mem, 14), i32(mem, 18)))
    check('建：Reference.rtx = 文本 + 00 + i32(1) + 01（129B）',
          len(rtx) == 129 and rtx[-6:] == b'\x00\x01\x00\x00\x00\x01', repr(rtx[-8:]))
    check('建：Reference.lst = [(7,0)]',
          lst == struct.pack('<ii', 7, 0), [i32(lst, i * 4) for i in range(len(lst) // 4)])
    check('建：Reference.ptr = [1]', ptr == struct.pack('<i', 1),
          [i32(ptr, i * 4) for i in range(len(ptr) // 4)])
    check('建：reference.dat = 32B [0,17,0,0,0,0,0,0]',
          len(dat) == 32 and list(struct.unpack('<8i', dat)) == [0, 17, 0, 0, 0, 0, 0, 0],
          list(struct.unpack('<8i', dat)) if len(dat) == 32 else len(dat))
    check('建：Text 新成员 17 use=2 off=3264 len=129 lst=50',
          len(tmem) == 510 and (i32(tmem, 16 * 30), i32(tmem, 16 * 30 + 10),
                                i32(tmem, 16 * 30 + 14), i32(tmem, 16 * 30 + 18))
          == (2, 3264, 129, 50),
          (i32(tmem, 16 * 30), i32(tmem, 16 * 30 + 10), i32(tmem, 16 * 30 + 14),
           i32(tmem, 16 * 30 + 18)))
    check('建：Text.lst 链 [7,7]（注册两次）', slots == [7, 7] and use == 2,
          (use, slots))
    check('建：Text.lst 多出 2 个节点（48 -> 50）', len(tlst) == 400, len(tlst))
    check('建：Text.ptr 多出成员 17', len(tptr) == 68 and 17 in
          [i32(tptr, i * 4) for i in range(len(tptr) // 4)], len(tptr))
    log('')

    log('## 2. MIShowReferencesClick（读七个字段）')
    run('show', ['--elclick=MIShowReferences'])
    log('')

    log('## 3. MIEditReferenceClick（二次 Edit：只动 Text + reference.dat）')
    s2a = snapshot('before-edit')
    run('edit', ['--elclick=MIEditReference',
                 '--auto-reftext=Title: SECOND-TITLE Author: SECOND-AUTHOR '
                 'Date: SECOND-DATE Source: SECOND-SOURCE'])
    s2 = snapshot('edit')
    diff_snaps(s2a, s2)
    title2 = show_elements()
    show_ref_registry()
    tmem2, trtx2, tlst2, tptr2 = show_text_registry()
    log('    标题文本: %d -> %d' % (title1, title2))
    log('    --- 二次 Edit 的字段断言 ---')
    dat2 = rd(os.path.join(COLL, r'registry\reference.dat'))
    check('改：+44 仍 1（引用号不变）',
          i32(rd(os.path.join(COLL, r'info\ElementInfo.dat')), 6 * 118 + 44) == 1)
    check('改：+2 标题 -> 18', title2 == 18, title2)
    check('改：reference.dat +4 17 -> 18',
          len(dat2) == 32 and i32(dat2, 4) == 18, i32(dat2, 4) if len(dat2) == 32 else len(dat2))
    check('改：Reference.mem 不变（仍 use=1 off=1 len=129 lst=1）',
          (i32(rd(os.path.join(COLL, r'registry\Reference.mem')), 0),
           i32(rd(os.path.join(COLL, r'registry\Reference.mem')), 10)) == (1, 1), '')
    check('改：Reference.rtx 仍是第一次那份文本',
          b'TITLE-ONE' in rd(os.path.join(COLL, r'registry\Reference.rtx')), '')
    check('改：旧标题文本 17 use 2 -> 1',
          i32(tmem2, 16 * 30) == 1, i32(tmem2, 16 * 30))
    check('改：新成员 18 use=2',
          i32(tmem2, 17 * 30) == 2, i32(tmem2, 17 * 30))
    log('')

    log('## 4. MIDeleteReferenceClick（删引用）')
    s3a = snapshot('before-del')
    run('delete', ['--elclick=MIDeleteReference', '--auto-refyes=1'])
    s3 = snapshot('del')
    d3 = diff_snaps(s3a, s3)
    title3 = show_elements()
    show_ref_registry()
    tmem3, trtx3, tlst3, tptr3 = show_text_registry()
    if tmem3:
        tid3 = i32(dat, 4) if dat else 0
        if tid3:
            use3, slots3 = chain(tmem3, tlst3, tid3)
            log('    reference.dat+4 = Text %d -> use=%d chain=%s'
                % (tid3, use3, slots3))
    log('')

    log('## 5. 断言（删之后的文件 + 每一步的变化集合）')

    # ---- 建之后 ----
    mem1 = rd(os.path.join(COLL, r'registry\Reference.mem'))
    log('    （下面这些字节来自「建 -> 改 -> 删」全跑完之后的最终快照之外，'
        '建/改的字段断言用过程日志里的数字复核）')
    # ---- 删之后 ----
    d = rd(os.path.join(COLL, r'info\ElementInfo.dat'))
    check('删后 +44 == 0', i32(d, 6 * 118 + 44) == 0, i32(d, 6 * 118 + 44))
    check('删后 +2 标题不变（仍是 18）', i32(d, 6 * 118 + 2) == 18, i32(d, 6 * 118 + 2))
    mem3 = rd(os.path.join(COLL, r'registry\Reference.mem'))
    rtx3 = rd(os.path.join(COLL, r'registry\Reference.rtx'))
    lst3 = rd(os.path.join(COLL, r'registry\Reference.lst'))
    ptr3 = rd(os.path.join(COLL, r'registry\Reference.ptr'))
    dat3 = rd(os.path.join(COLL, r'registry\reference.dat'))
    check('Reference.mem 仍 30 字节（墓碑不删行）', len(mem3) == 30, len(mem3))
    check('墓碑 use=0', len(mem3) >= 30 and i32(mem3, 0) == 0,
          i32(mem3, 0) if len(mem3) >= 30 else 'n/a')
    check('墓碑 off=0', len(mem3) >= 30 and i32(mem3, 10) == 0,
          i32(mem3, 10) if len(mem3) >= 30 else 'n/a')
    check('墓碑 lst=0', len(mem3) >= 30 and i32(mem3, 18) == 0,
          i32(mem3, 18) if len(mem3) >= 30 else 'n/a')
    check('墓碑 rtxLen 保留 129（不清零）', len(mem3) >= 30 and i32(mem3, 14) == 129,
          i32(mem3, 14) if len(mem3) >= 30 else 'n/a')
    check('Reference.rtx 该段 129 字节全是 0x02',
          len(rtx3) == 129 and rtx3 == b'\x02' * 129, repr(rtx3[:16]))
    check('Reference.lst 不变（(7,0) 留着）',
          lst3 == struct.pack('<ii', 7, 0), [i32(lst3, i * 4) for i in range(len(lst3) // 4)])
    check('Reference.ptr 移除唯一成员（0 字节）', len(ptr3) == 0,
          [i32(ptr3, i * 4) for i in range(len(ptr3) // 4)])
    check('reference.dat 不变（32B，+4 仍 18）',
          len(dat3) == 32 and i32(dat3, 4) == 18, list(struct.unpack('<8i', dat3)) if len(dat3) == 32 else len(dat3))
    # ---- 每一步的文件级变化集合 ----
    def changed(a, b):
        return sorted(f for f in F_REL if a[f][0] != b[f][0])

    expect_add = sorted(F_REL)          # 建引用：10 个文件全部参与
    check('建：10 个文件全变', changed(s0, s1) == expect_add, changed(s0, s1))
    expect_edit = [r'info\ElementInfo.dat', r'registry\reference.dat',
                   r'registry\Text.mem', r'registry\Text.rtx',
                   r'registry\Text.lst', r'registry\Text.ptr']
    check('改：只动 ElementInfo + reference.dat + Text.*（Reference.* 不变）',
          changed(s2a, s2) == sorted(expect_edit), changed(s2a, s2))
    expect_del = [r'info\ElementInfo.dat', r'registry\Reference.mem',
                  r'registry\Reference.rtx', r'registry\Reference.ptr',
                  r'registry\Text.mem']
    check('删：只有 5 个文件变（.lst / reference.dat / Text.rtx/.lst/.ptr 不变）',
          changed(s3a, s3) == sorted(expect_del), changed(s3a, s3))
    check('删后 Text.mem 标题 useCount 2 -> 1（T18）',
          i32(rd(os.path.join(COLL, r'registry\Text.mem')), 17 * 30) == 1,
          i32(rd(os.path.join(COLL, r'registry\Text.mem')), 17 * 30))
    log('')
    log('SUMMARY: %d 项失败' % len(fails))
    with open(OUT, 'w', encoding='utf-8') as f:
        f.write('\n'.join(STEP_LOG) + '\n')
    print('\nreport ->', OUT)


if __name__ == '__main__':
    main()

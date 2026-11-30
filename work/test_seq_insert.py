"""验证连续插入多条文本时，Text.lst 与 Text.ptr 是否保持一致。

Cloze 一次会插入 3 条文本（挖空正文、单行标题、关键词），
这是最容易暴露 ptr 插入位置累积错误的地方。
"""
import os
import shutil
import struct
import sys
import tempfile

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W
import sm_textreg as R

SRC = r'C:\supermemo\systems\EXTEST_base'


def state(reg):
    mem = open(os.path.join(reg, 'Text.mem'), 'rb').read()
    lst = open(os.path.join(reg, 'Text.lst'), 'rb').read()
    ptr = open(os.path.join(reg, 'Text.ptr'), 'rb').read()
    rtx = open(os.path.join(reg, 'Text.rtx'), 'rb').read()
    ids = list(struct.unpack('<%di' % (len(ptr) // 4), ptr))
    texts = {m: R.member_text(mem, rtx, m) for m in ids}
    return mem, lst, ptr, rtx, ids, texts


def report(tag, reg):
    mem, lst, ptr, rtx, ids, texts = state(reg)
    chain_problems = R.verify(mem, lst)
    ordered = sorted(ids, key=lambda m: R.ptr_sort_key(texts[m]))
    print('  [%s]' % tag)
    print('    成员数: %d   mem=%d  lst=%d  ptr=%d' % (len(ids), len(mem), len(lst), len(ptr)))
    print('    lst 链: %s' % ('一致' if not chain_problems else chain_problems[:2]))
    print('    ptr 有序: %s' % (ids == ordered))
    if ids != ordered:
        print('      实际: %s' % ids)
        print('      应为: %s' % ordered)
    return ids == ordered and not chain_problems


def main():
    tmp = tempfile.mkdtemp(prefix='seq_insert_', dir=r'F:\Projects\逆向\_tmp')
    coll = os.path.join(tmp, 'col')
    shutil.copytree(SRC, coll)
    reg = os.path.join(coll, 'registry')

    print('=== 连续插入测试 ===')
    ok0 = report('初始', reg)

    P = W.paths(coll)
    mem = W.load(P['mem'])
    lst = W.load(P['lst'])
    ptr = W.load(P['ptr'])
    rtx = W.load(P['rtx'])

    # 模拟 Cloze 的三条文本：多行挖空正文、单行标题、关键词
    batches = [
        (b'AAA first paragraph \r\nBBB [...] paragraph\r\nCCC third paragraph', 2, '多行挖空正文'),
        (b'AAA first paragraph  BBB [.] paragraph CCC third paragraph', 2, '单行标题'),
        (b'second', 2, '关键词'),
    ]

    results = []
    for text, slot, label in batches:
        new_id = R.add_text_linked(rtx, mem, lst, ptr, text, slot)
        print('\n  插入 %-14s -> member %d' % (label, new_id))
        # 落盘后重新读取，模拟真实流程
        W.save_atomic(P['mem'], mem)
        W.save_atomic(P['lst'], lst)
        W.save_atomic(P['ptr'], ptr)
        W.save_atomic(P['rtx'], rtx)
        results.append(report(label, reg))

    print()
    print('=== 再插一批：验证插到中间位置 ===')
    new_id = R.add_text_linked(rtx, mem, lst, ptr,
                               b'AAA first paragraph \r\nBBB second paragraph\r\nCCC', 2)
    W.save_atomic(P['mem'], mem)
    W.save_atomic(P['lst'], lst)
    W.save_atomic(P['ptr'], ptr)
    W.save_atomic(P['rtx'], rtx)
    results.append(report('中间插入', reg))

    print()
    print('=== 总结 ===')
    print('  初始状态正确: %s' % ok0)
    print('  每一步插入后正确: %s' % all(results))
    print('  临时目录: %s' % tmp)

    # 打印最终 ptr 顺序与文本，便于人工核对
    mem, lst, ptr, rtx, ids, texts = state(reg)
    print()
    print('=== 最终 ptr 顺序 ===')
    for i, m in enumerate(ids, 1):
        t = texts[m].replace(b'\x02', b'')
        print('  %2d. member %-3d %r' % (i, m, t[:58]))


if __name__ == '__main__':
    main()

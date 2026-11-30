import sys
sys.path.insert(0, r'F:\Projects\逆向\tools')
import struct
import os
import sm_textreg as R

print('=== ptr_sort_key 行为 ===')
cases = [
    (b'... [...] x', 'marker dots'),
    (b'... [.] x', 'marker dot'),
    (b'... plain', 'no marker'),
    (b'AAA first paragraph \r\nBBB second paragraph', 'original'),
    (b'AAA first paragraph \r\nBBB [...] paragraph', 'clozed'),
]
for b, label in cases:
    k = R.ptr_sort_key(b)
    print('  %-28s %-46r -> %r' % (label, b[:40], k[:46]))

print()
print('排序验证：原文应排在挖空文本之前')
pair = sorted([b'... BBB [...] ...', b'... BBB second ...'], key=R.ptr_sort_key)
print('  sorted([...], [second]) =', [x.decode('utf-8', 'replace')[:26] for x in pair])

print()
print('=== 用真实 EXTEST 验证 ptr_insert_position ===')
C = r'C:\supermemo\systems\EXTEST\registry'
mem = open(os.path.join(C, 'Text.mem'), 'rb').read()
ptr = open(os.path.join(C, 'Text.ptr'), 'rb').read()
rtx = open(os.path.join(C, 'Text.rtx'), 'rb').read()

actual = list(struct.unpack('<%di' % (len(ptr) // 4), ptr))
texts = {m: R.member_text(mem, rtx, m) for m in actual}

# 用 ptr_sort_key 重排，看是否与文件里的顺序一致
computed = sorted(actual, key=lambda m: R.ptr_sort_key(texts[m]))
print('  实际  :', actual)
print('  计算出:', computed)
print('  一致  :', actual == computed)

# 模拟：把每条现有文本当作"新文本"，看它会被插到哪个位置
print()
print('=== 模拟插入位置（每条现有文本在完整列表中的应有位置）===')
ok = 0
for i, m in enumerate(actual, 1):
    pos = R.ptr_insert_position(ptr, mem, rtx, texts[m])
    # 找到 pos 对应的是第几个元素
    idx = pos // 4 + 1
    mark = 'OK' if idx == i else '偏差 (算出 %d)' % idx
    if idx == i:
        ok += 1
    else:
        print('  member %-3d 应在位置 %2d %s' % (m, i, mark))
print('  %d/%d 位置正确' % (ok, len(actual)))

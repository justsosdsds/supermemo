"""用真实场景验证 ptr_insert_position：
把某条从 ptr 里摘掉，再问它该插在哪，看是否回到原位。
"""
import sys
import struct
import os

sys.path.insert(0, r'F:\Projects\逆向\tools')
import sm_textreg as R

C = r'C:\supermemo\systems\EXTEST\registry'
mem = open(os.path.join(C, 'Text.mem'), 'rb').read()
ptr = open(os.path.join(C, 'Text.ptr'), 'rb').read()
rtx = open(os.path.join(C, 'Text.rtx'), 'rb').read()

actual = list(struct.unpack('<%di' % (len(ptr) // 4), ptr))
texts = {m: R.member_text(mem, rtx, m) for m in actual}

print('=== 场景一：把某条从 ptr 摘掉，再问它该插在哪 ===')
ok = 0
for i, m in enumerate(actual, 1):
    # 构造不含自己的 ptr
    reduced = b''.join(struct.pack('<i', x) for x in actual if x != m)
    pos = R.ptr_insert_position(reduced, mem, rtx, texts[m])
    idx = pos // 4 + 1
    if idx == i:
        ok += 1
    else:
        print('  member %-3d 原位置 %2d 算出 %2d  差异' % (m, i, idx))
print('  %d/%d 正确' % (ok, len(actual)))

print()
print('=== 场景二：全新文本（不在列表中）===')
probes = [
    (b'AAA first paragraph \r\nBBB [...] paragraph\r\nCCC third paragraph\r\nZZZ', 'clozed 变体'),
    ('zzz 完全新的文本'.encode('utf-8'), '排最后'),
    (b'000 first', '排最前'),
    (b'AAA first paragraph  BBB [.] paragraph', '与 member 7 前缀相同'),
]
for text, label in probes:
    pos = R.ptr_insert_position(ptr, mem, rtx, text)
    idx = pos // 4 + 1
    # 验证：插进去后，前后都满足顺序
    before = actual[pos // 4 - 1] if pos > 0 else None
    after = actual[pos // 4] if pos // 4 < len(actual) else None
    key = R.ptr_sort_key(text)
    ok_before = before is None or R.ptr_sort_key(texts[before]) <= key
    ok_after = after is None or key <= R.ptr_sort_key(texts[after])
    print('  %-24s 插入位置 %2d  前序%s 后序%s' % (
        label, idx, 'OK' if ok_before else 'FAIL', 'OK' if ok_after else 'FAIL'))

print()
print('=== 场景三：完整重建 ptr，与文件逐字节比较 ===')
rebuilt = sorted(actual, key=lambda m: R.ptr_sort_key(texts[m]))
rebuilt_bytes = b''.join(struct.pack('<i', m) for m in rebuilt)
print('  文件长度: %d  重建长度: %d' % (len(ptr), len(rebuilt_bytes)))
print('  逐字节一致:', ptr == rebuilt_bytes)

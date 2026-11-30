"""反推 Text.ptr 的排序规则。

已知 ptr 顺序（16 个成员）。尝试多种「排序键」，看哪种能完全复现。
"""
import re
import struct
import os

C = r'C:\supermemo\systems\EXTEST\registry'
mem = open(os.path.join(C, 'Text.mem'), 'rb').read()
ptr = open(os.path.join(C, 'Text.ptr'), 'rb').read()
rtx = open(os.path.join(C, 'Text.rtx'), 'rb').read()


def text_of(member):
    base = (member - 1) * 30
    off = struct.unpack_from('<i', mem, base + 10)[0]
    ln = struct.unpack_from('<i', mem, base + 14)[0]
    if off < 1 or ln < 6:
        return b''
    s = off - 1
    return rtx[s:s + ln - 6]


actual = list(struct.unpack('<%di' % (len(ptr) // 4), ptr))
texts = {m: text_of(m) for m in actual}

print('=== 实际 ptr 顺序 ===')
for i, m in enumerate(actual, 1):
    print('%2d. %-3d %r' % (i, m, texts[m].decode('utf-8', 'replace')[:64]))
print()

# ---- 各种候选排序键 ----
def key_raw(b):
    return b

def key_lower(b):
    return b.lower()

def key_strip_marks(b):
    """去掉 [...] 和 [.] 标记，以及 HTML 标签"""
    s = b.decode('utf-8', 'replace')
    s = re.sub(r'\[\.\.\.\]|\[\.\]', '', s)
    s = re.sub(r'<[^>]+>', '', s)
    return s.encode()

def key_marks_high(b):
    """把 [ 开头的标记替换成 0xFF（排到最后）"""
    s = b.decode('utf-8', 'replace')
    s = re.sub(r'\[\.\.\.\]|\[\.\]', '\xff', s)
    s = re.sub(r'<[^>]+>', '', s)
    return s.encode('utf-8', 'surrogateescape')

def key_marks_high_keep_crlf(b):
    s = b.decode('utf-8', 'replace')
    s = re.sub(r'\[\.\.\.\]|\[\.\]', '\xff', s)
    return s.encode('utf-8', 'surrogateescape')

def key_nospace(b):
    s = b.decode('utf-8', 'replace')
    s = re.sub(r'\[\.\.\.\]|\[\.\]', '\xff', s)
    s = re.sub(r'\s+', ' ', s)
    return s.encode('utf-8', 'surrogateescape')

def key_only_alpha(b):
    """只保留字母数字"""
    s = b.decode('utf-8', 'replace')
    s = re.sub(r'\[\.\.\.\]|\[\.\]', '\xff', s)
    s = re.sub(r'[^0-9A-Za-z\xff]', '', s)
    return s.encode('utf-8', 'surrogateescape')

candidates = {
    'raw bytes': key_raw,
    'lowercase': key_lower,
    'strip marks+tags': key_strip_marks,
    'marks -> 0xFF': key_marks_high,
    'marks -> 0xFF (keep crlf)': key_marks_high_keep_crlf,
    'marks -> 0xFF + collapse ws': key_nospace,
    'marks -> 0xFF + alnum only': key_only_alpha,
}

print('=== 各排序键能否复现 ptr 顺序 ===')
best = []
for name, kf in candidates.items():
    try:
        order = sorted(actual, key=lambda m: kf(texts[m]))
    except Exception as e:
        print('  %-32s 异常: %s' % (name, e))
        continue
    match = sum(1 for a, b in zip(order, actual) if a == b)
    full = order == actual
    print('  %-32s 位置匹配 %2d/%d %s' % (name, match, len(actual), '★ 完全一致' if full else ''))
    best.append((match, name, order))

best.sort(reverse=True)
print()
print('=== 最接近的方案，逐位差异 ===')
match, name, order = best[0]
print('方案: %s（匹配 %d/%d）' % (name, match, len(actual)))
for i, (a, b) in enumerate(zip(order, actual), 1):
    mark = '' if a == b else '   <<< 差异'
    if a != b or i <= 6:
        print('  %2d. 算出 %-3d 实际 %-3d%s' % (i, a, b, mark))

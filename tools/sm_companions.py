"""集合写入后的配套文件规范化。

`info/` 下有几个文件与元素表联动，但我们的 extract/cloze 脚本只改
ElementInfo/contents/compon/registry，不碰它们。后果是 SuperMemo 打开新集合时
报一串 retention 错误：

    Collecting retention data    Errors: 8    Total: 4

八条错误的分组（实测）
- 4 条记录级：新元素占了 slot3/slot4，但 RepetitionHistory.dat 里还是基线的
  旧记录（日期 Nov 21），与集合统计起点（Nov 30）对不上
- 2 条优先级：新 slot 不在 priority.sub 里 → "Negative priority"
- 2 条文件级：上面触发的 Range check error 打断了 recover 阶段的写出

实测验证：把 info/RepetitionHistory.dat 清成 0 字节后，原版报 NO ERRORS。

做法
1. RepetitionHistory.dat 清空 —— 新元素从未被复习过，本来就不该有历史
2. priority.sub 补齐所有有标题的元素 slot —— 原版要求每个元素都在优先队列里
3. Ret.dat 的第三字段写元素数

注意：这里只做「让集合自洽」的最小改动，不重建历史记录。
真要让新元素带复习历史，需要按 39 字节/条的格式重建，日期还不得早于统计起点。
"""
import os
import struct

import smwrite as W


def _all_slots(info_bytes):
    """所有有标题（title_id != -1）的元素槽位。"""
    return [e['slot'] for e in W.parse_elements(info_bytes) if e['title_id'] != -1]


def normalize_companions(coll):
    """把 info/ 下与元素表联动的配套文件调整到自洽状态。

    返回 dict 说明每个文件做了什么，便于调用方记录日志。
    """
    P = W.paths(coll)
    info = open(P['info'], 'rb').read()
    slots = _all_slots(info)
    report = {}

    # --- 1. RepetitionHistory.dat 清空 ---
    # 里面是旧集合的复习记录，元素换了之后逐条对不上，原版会报 Range check。
    rh = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    before = os.path.getsize(rh) if os.path.exists(rh) else -1
    W.save_atomic(rh, b'')
    report['RepetitionHistory.dat'] = '%d -> 0 字节' % before if before >= 0 else '0 字节'

    # --- 2. priority.sub 补齐 ---
    # 原版要求每个元素都在优先队列里，否则报 "Negative priority"。
    ps = os.path.join(coll, 'info', 'priority.sub')
    if os.path.exists(ps):
        raw = open(ps, 'rb').read()
        have = list(struct.unpack('<%di' % (len(raw) // 4), raw)) if len(raw) % 4 == 0 else []
    else:
        have = []
    merged = list(have)
    added = []
    for s in slots:
        if s not in merged:
            merged.append(s)
            added.append(s)
    W.save_atomic(ps, b''.join(struct.pack('<i', v) for v in merged))
    report['priority.sub'] = ('%d -> %d 项，新增 %s' % (len(have), len(merged), added)
                              if added else '%d 项，无需改动' % len(merged))

    # Ret.dat 保持不动。
    # 基线是 12 字节（前 8 字节 0，+8 与 +10 各一个 u16），
    # 但 +10 的语义未验证，改动它可能引入新问题。
    # 如果后续确认它必须随元素数变化，再在这里补。

    return report


def check_companions(coll):
    """只读检查配套文件是否与元素表自洽，返回问题列表。"""
    P = W.paths(coll)
    info = open(P['info'], 'rb').read()
    slots = set(_all_slots(info))
    problems = []

    rh = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    if os.path.exists(rh):
        size = os.path.getsize(rh)
        if size and size % 39:
            problems.append('RepetitionHistory.dat 长度 %d 不是 39 的整数倍' % size)

    ps = os.path.join(coll, 'info', 'priority.sub')
    if os.path.exists(ps):
        raw = open(ps, 'rb').read()
        have = set(struct.unpack('<%di' % (len(raw) // 4), raw)) if len(raw) % 4 == 0 else set()
        missing = slots - have
        if missing:
            problems.append('priority.sub 缺少槽位: %s' % sorted(missing))

    return problems


if __name__ == '__main__':
    import sys
    if len(sys.argv) < 2:
        print('usage: sm_companions.py <collection> [--check]')
        sys.exit(2)
    coll = sys.argv[1]
    if '--check' in sys.argv:
        probs = check_companions(coll)
        print('自洽' if not probs else '\n'.join(probs))
    else:
        for k, v in normalize_companions(coll).items():
            print('  %-24s %s' % (k, v))

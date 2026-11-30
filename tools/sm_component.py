"""组件尺寸不是固定 31 字节 —— 由类型头自带。

    component_size = (type_header >> 8) + 3      # = 2 字节头 + payload

    HTML   0x1C0D  hi=0x1C  size=31  payload=29
    Text   0x2200  hi=0x22  size=37  payload=35
    Rtf    0x1D0C  hi=0x1D  size=32  payload=30
    Spell  0x2201  hi=0x22  size=37  payload=35
    Image  0x1902  hi=0x19  size=28  payload=26
    Sound  0x3003  hi=0x30  size=51  payload=49
    Video  0x1F04  hi=0x1F  size=34  payload=32
    Shape  0x1B0x  hi=0x1B  size=30  payload=28

payload 的大小全部与 SuperMemoAssistant 的 InfComponentsElem17 里
各结构体 Size 吻合；之前「固定 31」只是因为样本里清一色是 HTML 组件。

组长度
    length = 11 + skip + Σsize - 4        （skip=43 时即 Σsize == length - 50）
    span   = 4 + length

验证依据（子 agent 实测）
- ABC 的 compon.dat 2578 字节 = 21 组首尾相接，零间隙零重叠
- @1011 length=152 = 50+51+51（两个 Sound）；固定 31 模型应为 112
- @735  length=272 = 50+6×37（六个 Text）；固定 31 模型应为 236
- @246  length=140 = 50+31+31+28（HTML,HTML,Image）
- @1011 第二个 Sound 在 1065+51=1116，按 31 步进会落在 1096（第一个 Sound 内部）
"""
import struct

MAGIC = b'\x31\xd4'

# 类型头 -> (名称, payload 大小)
TYPES = {
    0x1C0D: ('html', 29),
    0x2200: ('text', 35),
    0x1D0C: ('rtf', 30),
    0x2201: ('spelling', 35),
    0x1902: ('image', 26),
    0x3003: ('sound', 49),
    0x1F04: ('video', 32),
}

# 形状组件三种，payload 都是 28
SHAPE_HEADERS = (0x1B05, 0x1B06, 0x1B07)

# 媒体组件 -> 对应的注册表族
MEDIA_FAMILY = {
    'image': 'Image',
    'sound': 'Sound',
    'video': 'Video',
}


def component_size(type_header):
    """组件总字节数（含 2 字节类型头）。规则来自类型头高字节。"""
    return (type_header >> 8) + 3


def type_name(type_header):
    if type_header in TYPES:
        return TYPES[type_header][0]
    if type_header in SHAPE_HEADERS:
        return 'shape'
    return 'unknown'


def group_span(length_field):
    """组占用字节数 = 4 + length 字段。"""
    return 4 + length_field


def parse_group(data, pos):
    """解析从 pos 开始的一个组件组。返回 dict 或 None。

    组结构
        +0   u16  0xD431
        +2   u16  length      数据长度；整组占 4 + length
        +4   i32  dummy       低字节是历史槽位号（0 表示模板库组）
        +8   u8   组件数
        +9   u16  skip        实测恒 43
        +11  skip 字节参数块（含阅读位置）
        +11+skip  n 个组件，每个尺寸由类型头决定
    """
    if pos + 11 > len(data) or data[pos:pos + 2] != MAGIC:
        return None
    length = struct.unpack_from('<H', data, pos + 2)[0]
    dummy = struct.unpack_from('<i', data, pos + 4)[0]
    count = data[pos + 8]
    skip = struct.unpack_from('<H', data, pos + 9)[0]
    span = 4 + length
    if count == 0:
        # 空组：占 7 + skip 字节（实测 @2207 是 54 字节，skip=47）
        return dict(pos=pos, length=length, span=span,
                    slot=dummy & 0xFF, count=0, skip=skip,
                    reserved=bytes(data[pos + 11:pos + 11 + skip]),
                    components=[], layout='empty')

    cstart = pos + 11 + skip
    comps = []
    cursor = cstart
    for _ in range(count):
        if cursor + 2 > len(data):
            return dict(pos=pos, length=length, span=span,
                        slot=dummy & 0xFF, count=count, skip=skip,
                        reserved=bytes(data[pos + 11:pos + 11 + skip]),
                        components=comps, layout='truncated')
        header = struct.unpack_from('<H', data, cursor)[0]
        size = component_size(header)
        if cursor + size > len(data):
            return dict(pos=pos, length=length, span=span,
                        slot=dummy & 0xFF, count=count, skip=skip,
                        reserved=bytes(data[pos + 11:pos + 11 + skip]),
                        components=comps, layout='truncated')
        comps.append(dict(
            type_header=header,
            type_name=type_name(header),
            size=size,
            registry_id=struct.unpack_from('<i', data, cursor + 2 + 18)[0]
            if header == 0x1C0D or size >= 22 else 0,
            raw=bytes(data[cursor:cursor + size])))
        cursor += size

    # 校验：实际消耗是否等于 length 声明
    used = cursor - (pos + 11)
    expected = length - 7
    layout = 'per-type' if used == expected else 'inconsistent'
    if all(c['type_header'] == 0x1C0D for c in comps):
        layout = 'agree'   # 全 HTML 时两种模型等价
    return dict(pos=pos, length=length, span=span,
                slot=dummy & 0xFF, count=count, skip=skip,
                reserved=bytes(data[pos + 11:pos + 11 + skip]),
                components=comps, layout=layout)


def scan_groups(comp_data):
    """从 offset 0 开始顺序扫描，返回 (组列表, 是否有尾部残留)。"""
    groups = []
    pos = 0
    while pos + 4 <= len(comp_data):
        if comp_data[pos:pos + 2] != MAGIC:
            return groups, True, pos
        g = parse_group(comp_data, pos)
        if g is None or g['span'] <= 0:
            return groups, True, pos
        groups.append(g)
        pos += g['span']
    return groups, pos != len(comp_data), pos


if __name__ == '__main__':
    import sys, os

    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    coll = sys.argv[1]
    comp = open(os.path.join(coll, 'info', 'compon.dat'), 'rb').read()
    groups, dirty, endpos = scan_groups(comp)
    print('compon.dat %d 字节，%d 组，扫描到 %d，尾部残留=%s'
          % (len(comp), len(groups), endpos, dirty))
    from collections import Counter
    c = Counter()
    layouts = Counter()
    for g in groups:
        layouts[g['layout']] += 1
        for comp_ in g['components']:
            c[comp_['type_name']] += 1
    print('组件类型:', dict(c))
    print('组布局:', dict(layouts))

"""阅读位置（read point）的读写。

位置存在 `info/compon.dat` 每个元素组件组的 43 字节参数块里，
不是 collection.ini，也不是 sm8opt.dat。

组件组结构
    +0  u16  0xD431
    +2  u16  length = 50 + 31*n
    +4  i32  （低字节是槽位号）
    +8  u8   组件数
    +9  u16  skip = 43
    +11 43B  参数块  ← 阅读点在这里
    +54 n×31B 组件

参数块内偏移（相对参数块起点，即 componPos+11）
    +23  u8   Scaled          本机恒 1；写 0 时原版不认这一组参数
    +24  i32  ReadPointStart  正文纯文本字符偏移
    +28  u16  ReadPointLength 选择长度
    +30  u8   ReadPointComponent  组件号，0 表示没有阅读点
    +31  4B   未知，恒 0
    +35  i32  ReadPointScrollTop  HTML 组件的 scrollTop
    +39  4B   未知

绝对地址 = componPos + 11 + 相对偏移，例如 Start 在 componPos+35。

证据
- sm19.exe 里的 UTF-16 串 ReadPointComponent= / ReadPointStart= /
  ReadPointLength= / ReadPointScrollTop=
- 序列化代码 0x9df1a0-0x9df299 的紧凑记录布局与上述参数块一致
- 实测：EXTEST 元素 2 的组 Start=40 Len=1 Comp=1；EXTEST_base 同位置全 0
- 行为验证：改写副本后打开，光标落在对应字符位置，Comp=0 时不恢复
"""
import struct

# 参数块内偏移
P_SCALED = 23
P_START = 24
P_LENGTH = 28
P_COMPONENT = 30
P_SCROLL = 35

# 相对 componPos 的绝对偏移（= 11 + 参数块内偏移）
A_SCALED = 11 + P_SCALED       # 34
A_START = 11 + P_START         # 35
A_LENGTH = 11 + P_LENGTH       # 39
A_COMPONENT = 11 + P_COMPONENT # 41
A_SCROLL = 11 + P_SCROLL       # 46


def read_point(comp, compon_pos):
    """读出某元素的阅读位置。返回 dict 或 None。"""
    base = compon_pos + 11
    if compon_pos < 0 or base + 43 > len(comp):
        return None
    start = struct.unpack_from('<i', comp, compon_pos + A_START)[0]
    length = struct.unpack_from('<H', comp, compon_pos + A_LENGTH)[0]
    component = comp[compon_pos + A_COMPONENT]
    scroll = struct.unpack_from('<i', comp, compon_pos + A_SCROLL)[0]
    return dict(
        scaled=comp[compon_pos + A_SCALED],
        start=start,
        length=length,
        component=component,
        scroll_top=scroll,
        has_point=component > 0,
    )


def write_point(comp, compon_pos, start=0, length=0, component=1, scroll_top=0, scaled=1):
    """写入阅读位置。就地修改 `comp`（bytearray），不改变块长度。

    component 必须 >= 1 原版才认为有阅读点；传 0 表示清除。
    """
    base = compon_pos + 11
    if compon_pos < 0 or base + 43 > len(comp):
        raise ValueError('compon_pos out of range: %d' % compon_pos)
    comp[compon_pos + A_SCALED] = scaled & 0xFF
    struct.pack_into('<i', comp, compon_pos + A_START, int(start))
    struct.pack_into('<H', comp, compon_pos + A_LENGTH, max(0, min(0xFFFF, int(length))))
    comp[compon_pos + A_COMPONENT] = max(0, min(0xFF, int(component)))
    struct.pack_into('<i', comp, compon_pos + A_SCROLL, int(scroll_top))


def clear_point(comp, compon_pos):
    """清除阅读位置：组件号置 0，其余归零。"""
    write_point(comp, compon_pos, start=0, length=0, component=0, scroll_top=0, scaled=1)

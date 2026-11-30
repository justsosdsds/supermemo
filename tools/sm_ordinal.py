"""SuperMemo 19 `info/ElementInfo.dat` +103 的元素 ordinal（ElParam → Ordinal）。

结论（用原版 sm19.exe 逐点实测，不是猜的）
--------------------------------------------------
`ordinal` 不是一个 5 字节小整数，而是 **6 字节实数**，落在 `+103 .. +108`：

    +103        exponent         偏置 129
    +104..+108  mantissa         40 位无符号整数 M，**小端**（+104 是最低字节，+108 是最高字节）
               （隐含最高位 1，所以尾数实际取值 [1,2)）

    value = (1 + M / 2**39) * 2**(exponent - 129)
    全零 00 00 00 00 00 00 = 0.0

  例：01 -> 81 00 00 00 00 00      02 -> 82 00 00 00 00 00
      3.0 -> 82 00 00 00 00 40     4.5 -> 83 00 00 00 00 20
      255 -> 88 00 00 00 00 7F     12345.6789 -> 8E 90 31 B7 E6 40
      9987 量级（ABC.bak_verify）-> 8E .. .. .. 5x 1C

为什么 SuperMemoAssistant 的 `ordinal[5]` 会误导
--------------------------------------------------
`InfElementsElem17` 把 `+103..+107` 命名成 `ordinal[5]`，把 `+108` 另命名成
`unknownbyte21`。这个切分把尾数**最高的 8 位**（+108）切掉了，而尾数是小端存的，
所以丢掉的是**最粗的那几位**：

    4.0 -> 83 00 00 00 00 00   } 只读 5 字节时两者都是 83 00 00 00 00
    4.5 -> 83 00 00 00 00 20   }

于是"多个元素 ordinal 相同"是对 5 字节截断读数产生的假象；按 6 字节解码，
它们是 4.0 / 4.5 / 5.0 / 5.5 这样的分数序号。

语义
----
这就是 Contents / Element parameters 对话框里的 `Ordinal`
（Hint: "Ordinal number that is low for important items and high for less important
items"）。原版把它当实数用：新建元素时按位置递增，插在中间时取中间值
（例如 4.5 夹在 4 与 5 之间），`Ordinal > Spread / Blend / Modify / Set` 系列菜单
就是重写这个数；`Set position ordinal` 用元素在集合里的序号覆盖它。
范围实测：0 合法（全零），负数被原版拒绝（弹 Error），量级到 1e6 仍精确。

用法
----
    >>> from sm_ordinal import decode_ordinal, encode_ordinal, ordinal_of_record
    >>> decode_ordinal(bytes.fromhex('8e9031b7e640'))
    12345.6789
    >>> encode_ordinal(4.5).hex()
    '830000000020'
    >>> ordinal_of_record(rec118)          # rec118 = parse_elements(...)['raw']
    4.5

命令行：
    python tools/sm_ordinal.py <collection>        # 打印每个槽位的 ordinal
    python tools/sm_ordinal.py --selftest
"""
import os
import struct
import sys

# --- layout constants ------------------------------------------------------
E_ORDINAL = 103          # 起始偏移（= SuperMemoAssistant 的 ordinal[5] 起点）
ORDINAL_SIZE = 6         # 真实长度：+103..+108（SMA 把第 6 个字节切成 unknownbyte21）
EXP_BIAS = 129           # 与 Delphi Real48 的偏置一致，但尾数是隐含 1（Real48 是显式）
MANTISSA_BITS = 40
MANTISSA_SCALE = 1 << (MANTISSA_BITS - 1)   # 2**39：尾数分数的分母

DIM = 118                # ElementInfo.dat 每条记录


# --------------------------------------------------------------------- decode
def decode_ordinal(raw, *, allow_truncated=False):
    """把 +103 起的原始字节解成 float（元素 Ordinal）。

    raw: bytes/bytearray/sequence，长度应 >= 6。
    只给 5 字节时（SMA 的 `ordinal[5]` 切法）默认抛错——那个读数丢掉了尾数最高 8 位，
    会把 4.5 读成 4.0。确实想按截断口径读时传 allow_truncated=True，返回值等价于
    "尾数低 32 位 + 高 8 位补 0"，只适合做对照，不适合当真实序号。
    """
    b = bytes(raw)
    if len(b) < 5:
        raise ValueError('ordinal 至少 5 字节，收到 %d' % len(b))
    if len(b) < ORDINAL_SIZE:
        if not allow_truncated:
            raise ValueError(
                'ordinal 实际是 %d 字节（+103..+108）；只给 %d 字节会把尾数最高 8 位截掉，'
                '4.5 会读成 4.0。要按 SMA 的 ordinal[5] 口径对照请传 allow_truncated=True。'
                % (ORDINAL_SIZE, len(b)))
        b = b + bytes(ORDINAL_SIZE - len(b))
    exp = b[0]
    mant = int.from_bytes(b[1:6], 'little')
    if exp == 0 and mant == 0:
        return 0.0
    return (1.0 + mant / MANTISSA_SCALE) * (2.0 ** (exp - EXP_BIAS))


def ordinal_of_record(record, offset=E_ORDINAL):
    """从 118 字节元素记录里取 ordinal。"""
    record = bytes(record)
    if len(record) < offset + ORDINAL_SIZE:
        raise ValueError('record 太短：%d 字节' % len(record))
    return decode_ordinal(record[offset:offset + ORDINAL_SIZE])


def ordinal_bytes_of_record(record, offset=E_ORDINAL):
    record = bytes(record)
    return record[offset:offset + ORDINAL_SIZE]


# --------------------------------------------------------------------- encode
def encode_ordinal(value):
    """把 float(int) 编成 6 字节 ordinal。与 sm19.exe 的输出逐字节一致。"""
    v = float(value)
    if v != v or v in (float('inf'), float('-inf')):
        raise ValueError('ordinal 必须是有限数')
    if v < 0:
        raise ValueError('原版拒绝负 ordinal')
    if v == 0.0:
        return bytes(ORDINAL_SIZE)
    exp = EXP_BIAS
    while v >= 2.0:
        v /= 2.0
        exp += 1
    while v < 1.0:
        v *= 2.0
        exp -= 1
    mant = int(round((v - 1.0) * MANTISSA_SCALE))
    if mant == MANTISSA_SCALE:          # 四舍五入进位到下一个 2 的幂
        mant = 0
        exp += 1
    if not 0 <= exp <= 255:
        raise ValueError('ordinal 超出 6 字节实数的量程')
    return bytes([exp]) + mant.to_bytes(5, 'little')


def encode_ordinal_into(record, value, offset=E_ORDINAL):
    """返回把 ordinal 写进 118 字节记录后的新 bytes（不改原对象）。"""
    rec = bytearray(record)
    rec[offset:offset + ORDINAL_SIZE] = encode_ordinal(value)
    return bytes(rec)


# ------------------------------------------------------------------- diagnose
def explain(raw):
    """把 6 字节拆成可读结构，便于对账。"""
    b = bytes(raw)[:ORDINAL_SIZE].ljust(ORDINAL_SIZE, b'\x00')
    exp = b[0]
    mant = int.from_bytes(b[1:6], 'little')
    return dict(raw=b.hex(' '), exponent=exp, bias_free_exp=exp - EXP_BIAS,
                mantissa=mant, mantissa_hex='%010x' % mant,
                fraction=mant / MANTISSA_SCALE, value=decode_ordinal(b))


# ------------------------------------------------------------------ collection
def _read_elements(coll):
    path = os.path.join(coll, 'info', 'ElementInfo.dat')
    with open(path, 'rb') as f:
        data = f.read()
    return [data[i * DIM:(i + 1) * DIM] for i in range(len(data) // DIM)]


def dump_collection(coll):
    recs = _read_elements(coll)
    print('== %s  (%d 条记录)' % (coll, len(recs)))
    for i, r in enumerate(recs):
        title = struct.unpack_from('<i', r, 2)[0]
        raw = ordinal_bytes_of_record(r)
        val = decode_ordinal(raw)
        trunc = decode_ordinal(raw[:5], allow_truncated=True)
        print('  slot%3d type=%d title=%6d  ordinal=%-14s raw=%s  (5字节截断读数=%g)'
              % (i + 1, r[0], title, ('%g' % val), raw.hex(' '), trunc))


# ------------------------------------------------------------------ self test
CASES = [
    (0.0, '000000000000'),
    (1.0, '810000000000'),
    (2.0, '820000000000'),
    (3.0, '820000000040'),
    (4.0, '830000000000'),
    (4.5, '830000000010'),
    (5.0, '830000000020'),
    (5.5, '830000000030'),
    (6.0, '830000000040'),
    (6.25, '830000000048'),
    (7.0, '830000000060'),
    (10.0, '840000000020'),
    (100.0, '870000000048'),
    (128.0, '880000000000'),
    (129.0, '880000000001'),
    (255.0, '88000000007f'),
    (1000.0, '8a000000007a'),
    (12345.0, '8e000000e440'),
    (12345.6789, '8e9031b7e640'),
    (1000000.0, '940000002474'),
    (0.001, '778d976e1203'),
]


def selftest():
    bad = 0
    for v, h in CASES:
        enc = encode_ordinal(v)
        dec = decode_ordinal(bytes.fromhex(h))
        if enc.hex() != h:
            print('FAIL encode %-12g -> %s != %s' % (v, enc.hex(), h))
            bad += 1
        if abs(dec - v) > max(abs(v) * 1e-12, 1e-12):
            print('FAIL decode %-12g <- %s = %.17g' % (v, h, dec))
            bad += 1
    for _ in range(2000):
        import random
        v = random.random() * 10 ** random.randint(-3, 9)
        if abs(decode_ordinal(encode_ordinal(v)) - v) > max(v * 1e-11, 1e-11):
            print('FAIL roundtrip', v)
            bad += 1
            break
    try:
        decode_ordinal(bytes.fromhex('8300000000'))
    except ValueError:
        pass
    else:
        print('FAIL 5 字节截断应当报错')
        bad += 1
    print('selftest:', 'OK (%d 组固定样本 + 2000 组随机往返)' % len(CASES) if bad == 0
          else '%d FAILURES' % bad)
    return 0 if bad == 0 else 1


if __name__ == '__main__':
    args = sys.argv[1:]
    if not args or args[0] in ('-h', '--help'):
        print(__doc__)
        sys.exit(0)
    if args[0] == '--selftest':
        sys.exit(selftest())
    for coll in args:
        dump_collection(coll)

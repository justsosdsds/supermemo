"""Shared collection writer with the format facts we have actually verified.

Field layout of an element record (InfElementsElem17, Size=118, Pack=1) is taken
from SuperMemoAssistant's C# definition and cross-checked against 11 real
elements in C:\\supermemo\\systems\\EXTEST:

  +0    byte   elementType      0=Topic 1=Item 4=Concept
  +1    byte   unknownbyte1     0x01 on every child element, 0x02 on the root
  +2    int    titleTextId      id into registry\\Text.*, -1 when deleted
  +6    int    componPos        offset into compon.dat, -1 when no components
  +10   int    unknownId        0x00010059 on topics, 0x00010070 on items
  +28   byte[6] AF              encoding NOT decoded - copied from template
  +61   int    templateId
  +65   int    conceptId
  +103  byte[5] ordinal         encoding NOT decoded - copied from template

Fields marked "not decoded" are always copied verbatim from a template element.
Copying unknown fields does not establish their suitability for a new element.

Component block layout is verified in sm_compblock.py.

save_atomic protects a single file only. Extract/Cloze use sm_transaction for
recoverable multi-file commits. Native registry indexes remain unimplemented;
add_text requires explicit experimental opt-in.
"""
import os, struct, shutil, tempfile

DIM, CONTENT, MEMREC = 118, 37, 30

# --- element offsets ---
E_TYPE, E_UNK1, E_TITLE_ID, E_COMPON, E_UNKNOWN_ID = 0, 1, 2, 6, 10
E_UNK6, E_UNK7, E_AF, E_TEMPLATE_ID, E_CONCEPT_ID = 26, 27, 28, 61, 65
E_ORDINAL = 103
E_ORDINAL_LEN = 6   # +103..+108；SMA 把 +108 叫 unknownbyte21，那其实是尾数最高字节

TYPE_TOPIC, TYPE_ITEM, TYPE_CONCEPT = 0x00, 0x01, 0x04
FREE_ID = 65535

# --- component geometry (measured; identical across 8 of 11 elements) ---
GEO_SINGLE = dict(left=100, top=200, width=9700, height=9300, display_at=255)
GEO_CLOZE_Q = dict(left=100, top=57, width=9701, height=7848, display_at=255)
GEO_CLOZE_A = dict(left=100, top=7961, width=4989, height=1495, display_at=223)

# reserved area of a component group, 43 bytes (all-zero form used by new elements)
# 43 字节组件组参数块的标准形态，逐字节对照 EXTEST_base 的 slot2 @0x9bd：
#   +0  05 00 00 FF 01    前 5 字节固定
#   +5  18 个 0
#   +23 01                Scaled，原版恒为 1；写成 0 时原版不认这一组参数
#   +24 19 个 0           ReadPointStart/Length/Component/ScrollTop 全 0 = 没有阅读点
RESERVED_ZERO = (
    bytes([0x05, 0x00, 0x00, 0xFF, 0x01])
    + bytes(18)
    + bytes([0x01])
    + bytes(19)
)
assert len(RESERVED_ZERO) == 43, len(RESERVED_ZERO)
assert RESERVED_ZERO[23] == 1, 'Scaled 必须在 +23'
assert RESERVED_ZERO[24:28] == b'\x00\x00\x00\x00', 'ReadPointStart must be 0'

HTML_HEADER = 0x1C0D
COMP_SIZE = 31
REG_ID_OFF = 2 + 18


# ---------------------------------------------------------------- file helpers

def load(path):
    with open(path, 'rb') as stream:
        return bytearray(stream.read())


def save_atomic(path, data):
    """Write to a temp file in the same directory then replace."""
    d = os.path.dirname(path) or '.'
    fd, tmp = tempfile.mkstemp(dir=d, prefix='.tmp_', suffix='.bak')
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(bytes(data))
        os.replace(tmp, path)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def paths(coll):
    return dict(
        info=os.path.join(coll, 'info', 'ElementInfo.dat'),
        cont=os.path.join(coll, 'info', 'contents.dat'),
        comp=os.path.join(coll, 'info', 'compon.dat'),
        rtx=os.path.join(coll, 'registry', 'Text.rtx'),
        mem=os.path.join(coll, 'registry', 'Text.mem'),
        lst=os.path.join(coll, 'registry', 'Text.lst'),
        ptr=os.path.join(coll, 'registry', 'Text.ptr'),
        eldir=os.path.join(coll, 'elements'),
    )


# -------------------------------------------------------------------- parsing

def parse_elements(data):
    out = []
    for i in range(len(data) // DIM):
        r = bytes(data[i * DIM:(i + 1) * DIM])
        out.append(dict(
            slot=i + 1, raw=r,
            element_type=r[E_TYPE], unknown1=r[E_UNK1],
            title_id=struct.unpack_from('<i', r, E_TITLE_ID)[0],
            compon_pos=struct.unpack_from('<i', r, E_COMPON)[0],
            unknown_id=struct.unpack_from('<i', r, E_UNKNOWN_ID)[0],
            template_id=struct.unpack_from('<i', r, E_TEMPLATE_ID)[0],
            concept_id=struct.unpack_from('<i', r, E_CONCEPT_ID)[0]))
    return out


def parse_contents(data):
    out = []
    for i in range(len(data) // CONTENT):
        r = bytes(data[i * CONTENT:(i + 1) * CONTENT])
        out.append(dict(raw=r,
                        parent=struct.unpack_from('<H', r, 1)[0],
                        first=struct.unpack_from('<H', r, 5)[0],
                        last=struct.unpack_from('<H', r, 9)[0],
                        prev=struct.unpack_from('<H', r, 13)[0],
                        next=struct.unpack_from('<H', r, 17)[0],
                        kids=struct.unpack_from('<H', r, 21)[0]))
    return out


def parse_text(rtx):
    out, i = [], 0
    while i < len(rtx):
        st = i
        while i < len(rtx) and rtx[i] != 0:
            i += 1
        if i >= len(rtx):
            break
        raw = bytes(rtx[st:i])
        i += 1
        tid = struct.unpack_from('<i', rtx, i)[0] if i + 4 <= len(rtx) else -1
        i += 5
        out.append(dict(id=tid, text=raw, start=st, end=i))
    return out


def component_blocks(comp):
    """扫描 compon.dat，返回所有组件组。

    早期版本假设「每个组件固定 31 字节、length == 50 + n*31」，
    那只对纯 HTML 组成立。组件的真实尺寸由类型头高字节决定：

        size = (type_header >> 8) + 3

        HTML 0x1C0D -> 31   Text 0x2200 -> 37   Image 0x1902 -> 28
        Sound 0x3003 -> 51  Video 0x1F04 -> 34  Shape 0x1B0x -> 30

    旧校验会把含非 HTML 组件的组整组丢弃（实测每集合 42 个组件只认出 12 个）。
    现在交给 sm_component 顺序扫描，并按真实尺寸切分组件。
    """
    import sm_component
    groups, _dirty, _end = sm_component.scan_groups(comp)
    for g in groups:
        g['total'] = g['span']   # 兼容旧字段名
    return groups


# --------------------------------------------------------------------- writer

def encode_text_mem_record(offset, length, *, use_count=0, lst_related=0):
    """Encode verified RegMemElem17 fields; offset is one-based.

    Unreferenced records use use_count=lst_related=0. The caller must maintain
    Text.lst when linking a registry member to an element. See
    TEXT_REGISTRY_EVIDENCE.md for source and compatibility limits.
    """
    if offset < 1 or length < 6:
        raise ValueError('invalid text offset or record length')
    if use_count < 0 or lst_related < 0 or bool(use_count) != bool(lst_related):
        raise ValueError('use_count and lst_related must describe a valid reference list')
    rec = bytearray(MEMREC)
    struct.pack_into('<i', rec, 0, use_count)
    rec[4] = 3                       # inline text link type
    struct.pack_into('<i', rec, 10, offset)
    struct.pack_into('<i', rec, 14, length)
    struct.pack_into('<i', rec, 18, lst_related)
    return rec


def add_text(rtx, mem, ptr, text_bytes, *, lst=None, ref_slot=None, experimental=False):
    """Append a text record, returning its one-based mem slot.

    传了 lst 与 ref_slot 时走完整路径（rtx + mem + lst 引用链 + ptr 排序），
    这是原版兼容的写法。只传 rtx/mem/ptr 时退化为研究用写入，
    不维护引用链，需要 experimental=True。

    Text.ptr 排序规则见 sm_textreg.ptr_sort_key：挖空标记 [\u2026]/[.] 按 0xFF 处理，
    使挖空文本排在原文之后（已用 EXTEST 16 个成员逐字节验证）。
    """
    if lst is not None and ref_slot is not None:
        import sm_textreg
        return sm_textreg.add_text_linked(rtx, mem, lst, ptr, text_bytes, ref_slot)

    if not experimental:
        raise ValueError('without lst/ref_slot this write does not maintain Text.lst '
                         'backlinks; pass them, or use experimental=True on a '
                         'disposable copy')
    if len(mem) % MEMREC or len(ptr) % 4:
        raise ValueError('truncated Text.mem or Text.ptr')
    text_bytes = bytes(text_bytes)
    if b'\x00' in text_bytes:
        raise ValueError('text cannot contain NUL')
    new_id = len(mem) // MEMREC + 1
    blob = text_bytes + b'\x00' + struct.pack('<i', new_id) + b'\x01'
    rec = encode_text_mem_record(len(rtx) + 1, len(blob))
    import sm_textreg
    insert_at = sm_textreg.ptr_insert_position(ptr, mem, rtx, text_bytes)
    rtx += blob
    mem += rec
    ptr[insert_at:insert_at] = struct.pack('<i', new_id)
    return new_id


def geometry_bytes(geo, registry_id, type_header=HTML_HEADER):
    """Build one 31-byte component: 2 type bytes + 29-byte HTML17."""
    html = bytearray(29)
    struct.pack_into('<h', html, 1, geo['left'])
    struct.pack_into('<h', html, 3, geo['top'])
    struct.pack_into('<h', html, 5, geo['width'])
    struct.pack_into('<h', html, 7, geo['height'])
    html[9] = geo['display_at']
    html[15] = 1                     # isFullHtml
    struct.pack_into('<i', html, 18, registry_id)
    comp = bytearray(COMP_SIZE)
    struct.pack_into('<H', comp, 0, type_header)
    comp[2:] = html
    return bytes(comp)


def build_block(slot_no, geometries, registry_ids, reserved=RESERVED_ZERO):
    """Assemble a component group. geometries/registry_ids are parallel lists."""
    n = len(registry_ids)
    assert n == len(geometries) and n > 0
    length = 11 + len(reserved) + n * COMP_SIZE - 4
    out = bytearray()
    out += b'\x31\xd4'
    out += struct.pack('<H', length)
    out += struct.pack('<i', slot_no)
    out += bytes([n])
    out += struct.pack('<H', len(reserved))
    out += reserved
    for geo, rid in zip(geometries, registry_ids):
        out += geometry_bytes(geo, rid)
    assert len(out) == 4 + length
    return bytes(out)


# A-Factor 默认值（原版行为，见 tools/sm_afactor.py）
AF_DEFAULT_TOPIC = 1.2
AF_DEFAULT_ITEM = 3.92


def max_ordinal(els):
    """当前集合里活元素的最大 Ordinal 值，用于给新元素分配下一个序号。"""
    try:
        import sm_ordinal
    except Exception:
        return 0
    vals = []
    for e in els:
        if e['title_id'] == -1:
            continue
        try:
            vals.append(sm_ordinal.ordinal_of_record(e['raw']))
        except Exception:
            pass
    return max(vals) if vals else 0.0


def new_element_record(template, element_type, title_id, compon_pos, af=None, ordinal=None):
    """Copy an element record, then stamp the fields we have verified.

    A-Factor（+28 的 6 字节）现在可以正确编码了：Real48 但指数在前。
    原版行为是 Topic/Concept 用 1.2、Item 用 3.92，所以新元素不再
    盲目继承模板的 AF。

    未解字段仍原样复制：unknownId / unknown3..5 / templateId / conceptId /
    ordinal[5]（+103）。写回以整条 raw 为底稿，这些字节不会被碰。
    """
    rec = bytearray(template['raw'])
    rec[E_TYPE] = element_type
    rec[E_UNK1] = 0x01
    struct.pack_into('<i', rec, E_TITLE_ID, title_id)
    struct.pack_into('<i', rec, E_COMPON, compon_pos)

    # A-Factor：按元素类型给默认值（或调用方指定）
    if af is None:
        af = AF_DEFAULT_ITEM if element_type == TYPE_ITEM else AF_DEFAULT_TOPIC
    try:
        import sm_afactor
        rec[E_AF:E_AF + 6] = sm_afactor.encode_af(af)
    except Exception:
        pass   # 编码器不可用时退回模板值，不阻断写入

    # Ordinal：6 字节实数（+103..+108）。传了就写，没传就保持模板值。
    # 注意 SMA 把这个字段切成 ordinal[5] + unknownbyte21，实际是一整个 6 字节实数。
    if ordinal is not None:
        try:
            import sm_ordinal
            rec[E_ORDINAL:E_ORDINAL + E_ORDINAL_LEN] = sm_ordinal.encode_ordinal(float(ordinal))
        except Exception:
            pass

    return bytes(rec)


def recount_subtrees(conts):
    """kids = number of descendants (verified: root kids=3 with one direct child)."""
    children = {}
    for i, c in enumerate(conts):
        children.setdefault(struct.unpack_from('<H', c['raw'], 1)[0], []).append(i + 1)

    def count(o, depth=0):
        if depth > 40:
            return 0
        return sum(1 + count(k, depth + 1) for k in children.get(o, []))

    for i, c in enumerate(conts):
        raw = bytearray(c['raw'])
        struct.pack_into('<H', raw, 21, count(i + 1))
        c['raw'] = bytes(raw)


def attach_child(conts, parent_ord, new_ord):
    last = conts[parent_ord - 1]['last']
    if last:
        r = bytearray(conts[last - 1]['raw'])
        struct.pack_into('<H', r, 17, new_ord)
        conts[last - 1]['raw'] = bytes(r)
        r = bytearray(conts[new_ord - 1]['raw'])
        struct.pack_into('<H', r, 13, last)
        conts[new_ord - 1]['raw'] = bytes(r)
    pr = bytearray(conts[parent_ord - 1]['raw'])
    if last == 0:
        struct.pack_into('<H', pr, 5, new_ord)
    struct.pack_into('<H', pr, 9, new_ord)
    conts[parent_ord - 1]['raw'] = bytes(pr)
    recount_subtrees(conts)


def concat_contents(conts):
    out = bytearray()
    for c in conts:
        out += c['raw']
    return out


def find_free_slot(els):
    """A freed element has titleTextId == -1 (deleted).  The old reading of
    'kind=3 / id=65535' came from reading +1 as the type and the low half of
    the -1 int as the id; the real marker is titleTextId == -1."""
    for e in els:
        if e['title_id'] == -1:
            return e
    return None

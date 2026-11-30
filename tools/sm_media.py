"""Media component (image / sound / video) reader for SuperMemo 19 collections.

READ-ONLY: this module never writes a collection file.  It only opens
``info/compon.dat``, ``info/ElementInfo.dat`` and ``registry/*`` for reading.

Why this file exists
--------------------
``tools/smwrite.py`` / ``tools/sm_compblock.py`` assume every component record is
31 bytes (2-byte type header + 29-byte InfComponentsHtml17) and validate a group
with ``length == 50 + count*31``.  That holds for the collections we have, but
they contain **only** HTML components, so the assumption was never exercised
against a media record.  SMA's ``InfComponentsElem17.cs`` declares a different
payload size per component class (29 / 35 / 30 / 35 / 26 / 49 / 32 / 28), which
cannot all live in a 31-byte slot -- Sound alone needs 51 bytes.  A group that
mixes in a media component therefore has variable record spacing, and the old
validator would skip the whole group.

Measured / derived facts used here
----------------------------------
1. Group header (unchanged)::

     +0   31 d4                magic
     +2   u16   length         footprint = 4 + length
     +4   i32   slot low byte
     +8   u8    count
     +9   u16   skip           (43 in every collection seen)
     +11  skip bytes           reserved parameter area
     +11+skip                  first component

   and  length = 11 + skip + sum(component_sizes) - 4,  i.e. for skip == 43
   ``sum(sizes) == length - 50``.

2. Type header carries its own payload size in the HIGH byte::

     component_size = (type_header >> 8) + 3        # = 2 + payload

   Cross-check against SMA's struct sizes, all nine classes match exactly:

     header  hi   size   SMA payload   SMA struct
     1c0d    1c   31     29            InfComponentsHtml17      (matches the
                                                                   31 seen in
                                                                   every sample)
     2200    22   37     35            InfComponentsText17
     1d0c    1d   32     30            InfComponentsRtf17
     2201    22   37     35            InfComponentsSpelling17
     1902    19   28     26            InfComponentsImage17
     3003    30   51     49            InfComponentsSound17
     1f04    1f   34     32            InfComponentsVideo17
     1b05/06/07
             1b   30     28            InfComponentsShape17

   So the 31-byte spacing is not a format constant: it is what HTML components
   happen to be.  ``parse_group`` still tries the fixed-31 model as a fallback
   and reports which model the bytes actually satisfied, so the two models can
   never disagree silently.

3. Common geometry block, present in every known class (component-relative)::

     +2   u8   unknown1
     +3   i16  left
     +5   i16  top
     +7   i16  width
     +9   i16  height
     +11  u8   display_at
     +20  i32  registry_id      (absent on the three shape classes)

   ``registry_id`` is a 1-based member index into the registry family that
   matches the component class: ``registry/Image.mem`` for an image,
   ``registry/Sound.mem`` for sound, ``registry/Video.mem`` for video,
   ``registry/Text.mem`` for html/text/rtf/spelling.  SuperMemo creates all of
   these families in every collection (see ``--registry``), even when empty.

CLI
---
    python sm_media.py <collection>               # media inventory
    python sm_media.py <collection> --stats       # type histogram only
    python sm_media.py <collection> --groups      # every group + component
    python sm_media.py <collection> --registry    # registry file families
    python sm_media.py <collection> --json
    python sm_media.py --self-test                # synthetic round-trip proof
"""
import json
import os
import struct
import sys

MAGIC = b'\x31\xd4'

HTML = 0x1C0D
TEXT = 0x2200
RTF = 0x1D0C
SPELLING = 0x2201
IMAGE = 0x1902
SOUND = 0x3003
VIDEO = 0x1F04
SHAPE_ELLIPSE = 0x1B05
SHAPE_RECT = 0x1B06
SHAPE_ROUNDED_RECT = 0x1B07

SHAPE_HEADERS = (SHAPE_ELLIPSE, SHAPE_RECT, SHAPE_ROUNDED_RECT)
MEDIA_HEADERS = (IMAGE, SOUND, VIDEO)

GEO_UNKNOWN1, GEO_LEFT, GEO_TOP, GEO_WIDTH, GEO_HEIGHT, GEO_DISPLAY_AT = 2, 3, 5, 7, 9, 11
REGISTRY_ID_OFF = 20
COMPONENT_SIZE_HTML = 31


def _layout(name, struct_name, payload, fields):
    """fields: list of (field_name, struct_format, component_offset)."""
    return dict(name=name, struct_name=struct_name, payload=payload,
                size=payload + 2, fields=fields)


# struct_format: 'u8' 'i16' 'u32' or 'raw' for opaque byte runs
COMPONENT_LAYOUTS = {
    HTML: _layout('html', 'InfComponentsHtml17', 29, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 5),
        ('is_full_html', 'u8', 17),
        ('unknown3', 'raw', 18, 2),
        ('unknown4', 'raw', 24, 7),
    ]),
    TEXT: _layout('text', 'InfComponentsText17', 35, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 8),
        ('text_alignment', 'u8', 24),
        ('color_red', 'u8', 25),
        ('color_green', 'u8', 26),
        ('color_blue', 'u8', 27),
        ('unknown4', 'raw', 28, 9),
    ]),
    RTF: _layout('rtf', 'InfComponentsRtf17', 30, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 8),
        ('unknown3', 'u8', 24),
        ('color_red', 'u8', 25),
        ('color_green', 'u8', 26),
        ('color_blue', 'u8', 27),
        ('unknown4', 'raw', 28, 4),
    ]),
    SPELLING: _layout('spelling', 'InfComponentsSpelling17', 35, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 8),
        ('unknown3', 'raw', 24, 2),
        ('color_red', 'u8', 26),
        ('color_green', 'u8', 27),
        ('color_blue', 'u8', 28),
        ('unknown4', 'raw', 29, 8),
    ]),
    IMAGE: _layout('image', 'InfComponentsImage17', 26, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 8),
        ('stretch_type', 'u8', 24),
        ('unknown3', 'raw', 25, 3),
    ]),
    SOUND: _layout('sound', 'InfComponentsSound17', 49, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 8),
        ('unknown3', 'raw', 24, 8),
        ('text_alignment', 'u8', 32),
        ('unknown4', 'u8', 33),
        ('color_red', 'u8', 34),
        ('color_green', 'u8', 35),
        ('color_blue', 'u8', 36),
        ('unknown5', 'u8', 37),
        ('extract_start', 'u32', 38),
        ('extract_stop', 'u32', 42),
        ('is_continuous', 'u8', 46),
        ('unknown6', 'raw', 47, 2),
        ('play_at', 'u8', 49),
        ('panel', 'u8', 50),
    ]),
    VIDEO: _layout('video', 'InfComponentsVideo17', 32, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 4),
        ('is_continuous', 'u8', 16),
        ('is_full_screen', 'u8', 17),
        ('unknown3', 'raw', 18, 2),
        ('unknown4', 'u8', 24),
        ('extract_start', 'u32', 25),
        ('extract_stop', 'u32', 29),
        ('panel', 'u8', 33),
    ]),
}
for _h in SHAPE_HEADERS:
    COMPONENT_LAYOUTS[_h] = _layout('shape', 'InfComponentsShape17', 28, [
        ('unknown1', 'u8', 2),
        ('unknown2', 'raw', 12, 18),
    ])

TYPE_NAMES = {h: lay['name'] for h, lay in COMPONENT_LAYOUTS.items()}

# component class -> registry family holding its member records
REGISTRY_FAMILY = {HTML: 'Text', TEXT: 'Text', RTF: 'Text', SPELLING: 'Text',
                   IMAGE: 'Image', SOUND: 'Sound', VIDEO: 'Video'}
for _h in SHAPE_HEADERS:
    REGISTRY_FAMILY[_h] = None


def header_size(type_header):
    """Record size implied by the type header: 2 + (high byte + 1)."""
    return (type_header >> 8) + 3


def declared_size(type_header):
    """Size from SMA's struct table, or None for an unknown class."""
    lay = COMPONENT_LAYOUTS.get(type_header)
    return lay['size'] if lay else None


# --------------------------------------------------------------- reading files

def load(path):
    with open(path, 'rb') as stream:
        return stream.read()


def coll_paths(coll):
    return dict(info=os.path.join(coll, 'info', 'ElementInfo.dat'),
                comp=os.path.join(coll, 'info', 'compon.dat'),
                registry=os.path.join(coll, 'registry'))


# ------------------------------------------------------------------- component

def _read_field(buf, offset, fmt, *extra):
    if fmt == 'u8':
        return buf[offset]
    if fmt == 'i16':
        return struct.unpack_from('<h', buf, offset)[0]
    if fmt == 'u32':
        return struct.unpack_from('<I', buf, offset)[0]
    if fmt == 'raw':
        return bytes(buf[offset:offset + extra[0]]).hex()
    raise ValueError(fmt)


def _write_field(rec, offset, fmt, value, *extra):
    if fmt == 'u8':
        rec[offset] = value & 0xFF
    elif fmt == 'i16':
        struct.pack_into('<h', rec, offset, value)
    elif fmt == 'u32':
        struct.pack_into('<I', rec, offset, value)
    elif fmt == 'raw':
        blob = bytes.fromhex(value) if isinstance(value, str) else bytes(value)
        rec[offset:offset + len(blob)] = blob
    else:
        raise ValueError(fmt)


def parse_component(comp, offset, size_model='header'):
    """Parse one component record at ``offset`` inside ``comp``.

    size_model 'header'   record size = (type_header >> 8) + 3   (default)
               'fixed31'  record size = 31 (the HTML-only assumption)

    Returns a dict with:
      offset, type_header, type_name, struct_name, size, size_header,
      size_sma, size_ok, geometry{left,top,width,height,display_at,unknown1},
      registry_id / registry_family, fields{...}, raw (hex), truncated
    """
    if offset < 0 or offset + 2 > len(comp):
        raise ValueError('component offset outside compon.dat')
    header = struct.unpack_from('<H', comp, offset)[0]
    size_hdr = header_size(header)
    size_sma = declared_size(header)
    size = COMPONENT_SIZE_HTML if size_model == 'fixed31' else size_hdr
    raw = bytes(comp[offset:offset + size])
    rec = dict(offset=offset, type_header=header,
               type_name=TYPE_NAMES.get(header, 'unknown(0x%04X)' % header),
               struct_name=(COMPONENT_LAYOUTS[header]['struct_name']
                            if header in COMPONENT_LAYOUTS else None),
               size=size, size_header=size_hdr, size_sma=size_sma,
               size_ok=(size_sma is None or size_sma == size_hdr),
               truncated=len(raw) < size, raw=raw.hex(),
               geometry=None, registry_id=None, registry_family=None, fields={})

    if len(raw) < 12:                      # cannot even read the geometry block
        return rec

    rec['geometry'] = dict(
        unknown1=_read_field(raw, GEO_UNKNOWN1, 'u8'),
        left=_read_field(raw, GEO_LEFT, 'i16'),
        top=_read_field(raw, GEO_TOP, 'i16'),
        width=_read_field(raw, GEO_WIDTH, 'i16'),
        height=_read_field(raw, GEO_HEIGHT, 'i16'),
        display_at=_read_field(raw, GEO_DISPLAY_AT, 'u8'))

    if header not in SHAPE_HEADERS and len(raw) >= REGISTRY_ID_OFF + 4:
        rec['registry_id'] = struct.unpack_from('<i', raw, REGISTRY_ID_OFF)[0]
        rec['registry_family'] = REGISTRY_FAMILY.get(header)

    lay = COMPONENT_LAYOUTS.get(header)
    if lay:
        for entry in lay['fields']:
            name, fmt, off = entry[0], entry[1], entry[2]
            extra = entry[3:]
            if off + (extra[0] if fmt == 'raw' else (4 if fmt == 'u32' else 1)) > len(raw):
                rec['fields'][name] = None
                continue
            rec['fields'][name] = _read_field(raw, off, fmt, *extra)
    return rec


def build_component(type_header, geometry, registry_id=None, fields=None):
    """Assemble a component record from the same table (used by --self-test).

    Only for building test fixtures in memory; nothing here is written to disk.
    """
    lay = COMPONENT_LAYOUTS[type_header]
    rec = bytearray(lay['size'])
    struct.pack_into('<H', rec, 0, type_header)
    geo = geometry or {}
    _write_field(rec, GEO_UNKNOWN1, 'u8', geo.get('unknown1', 0))
    for key, off in (('left', GEO_LEFT), ('top', GEO_TOP),
                     ('width', GEO_WIDTH), ('height', GEO_HEIGHT)):
        _write_field(rec, off, 'i16', geo.get(key, 0))
    _write_field(rec, GEO_DISPLAY_AT, 'u8', geo.get('display_at', 255))
    if type_header not in SHAPE_HEADERS and registry_id is not None:
        struct.pack_into('<i', rec, REGISTRY_ID_OFF, registry_id)
    for name, fmt, off, *extra in lay['fields']:
        if fields and name in fields:
            _write_field(rec, off, fmt, fields[name], *extra)
    return bytes(rec)


# ----------------------------------------------------------------------- group

def _components_in(data, start, count, sizes):
    """Parse ``count`` records at consecutive offsets given by ``sizes``."""
    out, pos = [], start
    for k in range(count):
        if pos + 2 > len(data):
            return None
        size = sizes[k]
        if pos + size > len(data):
            return None
        out.append(parse_component(data, pos))
        pos += size
    return out, pos


def parse_group(comp, pos):
    """Parse one component group at ``pos``.

    Tries the per-type-size model first, then the fixed-31 model, and records
    which one the byte stream actually satisfies in ``layout``:
      'per-type'      sum(header sizes) == length - 7 - skip
      'fixed31'       only 31*count fits (would mean variable sizes are wrong)
      'agree'         both models fit (all components are HTML-sized)
      'inconsistent' neither fits -> sizes/fields shown, group flagged
    """
    if pos < 0 or pos + 11 > len(comp) or comp[pos:pos + 2] != MAGIC:
        return None
    length = struct.unpack_from('<H', comp, pos + 2)[0]
    slot_raw = struct.unpack_from('<I', comp, pos + 4)[0]
    count = comp[pos + 8]
    skip = struct.unpack_from('<H', comp, pos + 9)[0]
    start = pos + 11 + skip
    span = 4 + length
    need = length - 7 - skip                     # == sum(component sizes)
    entry = dict(pos=pos, length=length, span=span, slot=slot_raw & 0xFF,
                 count=count, skip=skip, need=need,
                 reserved=bytes(comp[pos + 11:pos + 11 + skip]), components=[],
                 layout=None, trailing=0, notes=[])

    if count == 0:
        # a group whose components were all removed still occupies 7 + skip bytes
        entry['layout'] = 'empty' if need == 0 else 'inconsistent'
        if need:
            entry['notes'].append('count 0 but length needs %d component bytes' % need)
        return entry
    if count > 64:
        entry['layout'] = 'inconsistent'
        entry['notes'].append('implausible component count %d' % count)
        return entry

    heads = []
    scan = start
    for _ in range(count):                       # headers only, to size the run
        if scan + 2 > len(comp):
            break
        heads.append(struct.unpack_from('<H', comp, scan)[0])
        scan += header_size(heads[-1])
    var_sizes = [header_size(h) for h in heads]

    if len(var_sizes) == count and sum(var_sizes) == need:
        parsed = _components_in(comp, start, count, var_sizes)
        if parsed:
            entry['components'], end = parsed
            entry['trailing'] = pos + span - end
            entry['layout'] = ('agree' if all(s == COMPONENT_SIZE_HTML for s in var_sizes)
                               else 'per-type')
        else:
            # headers agree with the length field but the bytes are not there:
            # the file is cut short mid-group (seen in a few experimental copies)
            entry['layout'] = 'truncated'
            entry['notes'].append('declared span %d runs past EOF (file has %d)'
                                  % (pos + span, len(comp)))
    if entry['layout'] is None and 31 * count == need and len(var_sizes) == count:
        parsed = _components_in(comp, start, count, [31] * count)
        if parsed:
            entry['components'], end = parsed
            entry['layout'] = 'fixed31'
            entry['trailing'] = pos + span - end
    if entry['layout'] is None:
        entry['layout'] = 'inconsistent'
        entry['notes'].append('sum(sizes)=%d but length-50=%d; headers=%s'
                              % (sum(var_sizes) if var_sizes else -1, need,
                                 ' '.join('%04x' % h for h in heads)))
        parsed = _components_in(comp, start, count, var_sizes or [31] * count)
        if parsed:
            entry['components'] = parsed[0]
    return entry


def scan_groups(comp):
    """Find every 31 d4 group in compon.dat, in file order.

    Groups with zero components are kept (they still occupy 7 + skip bytes), so
    ``tiling`` can account for every byte of the file.
    """
    out, pos = [], 0
    while True:
        pos = comp.find(MAGIC, pos)
        if pos < 0 or pos + 11 > len(comp):
            break
        g = parse_group(comp, pos)
        if g is None or (g['layout'] == 'inconsistent' and not g['components']):
            pos += 2
            continue
        out.append(g)
        if g['layout'] == 'truncated':
            break
        pos += max(g['span'], 2)
    return out


def tiling(comp, groups=None):
    """Account for every byte of compon.dat with the parsed groups.

    A model is only believable if its groups tile the file end to end: no gap,
    no overlap, last group ending exactly at EOF.  The fixed-31 model cannot do
    this on a collection that contains a media component (its groups would be
    short by 3 bytes per image, 20 per sound, 3 per video), so a clean tiling is
    direct proof of variable spacing.
    """
    if groups is None:
        groups = scan_groups(comp)
    cursor, gaps, overlaps = 0, [], []
    comps = 0
    for g in sorted(groups, key=lambda x: x['pos']):
        if g['pos'] > cursor:
            gaps.append((cursor, g['pos'] - cursor))
        elif g['pos'] < cursor:
            overlaps.append((g['pos'], cursor - g['pos']))
        cursor = max(cursor, g['pos'] + g['span'])
        comps += len(g['components'])
    overrun = max(0, cursor - len(comp))
    cursor = min(cursor, len(comp))
    if cursor < len(comp):
        gaps.append((cursor, len(comp) - cursor))
    return dict(file_size=len(comp),
                covered=len(comp) - sum(x[1] for x in gaps),
                groups=len(groups), components=comps, gaps=gaps,
                overlaps=overlaps, overrun=overrun,
                clean=(not gaps and not overlaps and not overrun),
                tail=cursor)


# ------------------------------------------------------------------- registry

def registry_families(coll):
    """Map family name -> {'rtx','mem','lst','ptr','rtf' sizes, 'members'}."""
    reg = os.path.join(coll, 'registry')
    fams = {}
    if not os.path.isdir(reg):
        return fams
    for name in sorted(os.listdir(reg)):
        stem, dot, ext = name.partition('.')
        if not dot:
            continue
        entry = fams.setdefault(stem, dict(family=stem, files={}, members=0))
        path = os.path.join(reg, name)
        entry['files'][ext] = os.path.getsize(path)
    for entry in fams.values():
        entry['members'] = entry['files'].get('mem', 0) // 30
    return fams


def registry_member_text(coll, family, member):
    """Resolve a registry member's text (media file name / html body)."""
    reg = os.path.join(coll, 'registry')
    mem_p = os.path.join(reg, family + '.mem')
    rtx_p = os.path.join(reg, family + '.rtx')
    if not (os.path.isfile(mem_p) and os.path.isfile(rtx_p)):
        return None
    mem, rtx = load(mem_p), load(rtx_p)
    if member < 1 or member * 30 > len(mem):
        return None
    base = (member - 1) * 30
    off = struct.unpack_from('<i', mem, base + 10)[0]
    ln = struct.unpack_from('<i', mem, base + 14)[0]
    if off < 1 or ln < 6:
        return None
    return bytes(rtx[off - 1:off - 1 + ln - 6])


# ------------------------------------------------------------------ element IO

def read_elements(coll):
    """118-byte element records; +6 compon.dat offset, +2 title registry id."""
    path = coll_paths(coll)['info']
    if not os.path.isfile(path):
        return []
    data = load(path)
    out = []
    for i in range(len(data) // 118):
        r = data[i * 118:(i + 1) * 118]
        out.append(dict(slot=i + 1, element_type=r[0], unknown1=r[1],
                        title_id=struct.unpack_from('<i', r, 2)[0],
                        compon_pos=struct.unpack_from('<i', r, 6)[0],
                        unknown_id=struct.unpack_from('<i', r, 10)[0]))
    return out


def template_links(coll):
    """Map compon.dat group offset -> template name.

    ``registry/Template.mem`` holds one 30-byte member per template; the member's
    dword at +22 is that template's component-group offset in compon.dat (verified:
    all 17 members of the ABC template registry point at groups 0,118,246,...2122,
    in the same order as the template names, and the names match the component
    lists -- "Item Picture" -> html,html,image; "Sound" -> html,sound;
    "Video" -> html,video; "Occlusion" -> html,html,image,shape).
    """
    reg = os.path.join(coll, 'registry')
    mem_p = os.path.join(reg, 'Template.mem')
    if not os.path.isfile(mem_p):
        return {}
    mem = load(mem_p)
    out = {}
    for i in range(len(mem) // 30):
        base = i * 30
        pos = struct.unpack_from('<i', mem, base + 22)[0]
        name = registry_member_text(coll, 'Template', i + 1)
        out[pos] = dict(member=i + 1,
                        name=name.decode('utf-8', 'replace') if name else '')
    return out


def element_title(coll, element):
    tid = element['title_id']
    if tid is None or tid < 0:
        return ''
    raw = registry_member_text(coll, 'Text', tid)
    if raw is None:
        return ''
    return raw.decode('utf-8', 'replace')


# ------------------------------------------------------------------ inventory

def type_histogram(coll=None, groups=None):
    """Count components per type header, from a collection or a parsed group list."""
    hist = {}
    if groups is None:
        comp = load(coll_paths(coll)['comp'])
        groups = scan_groups(comp)
    for g in groups:
        for c in g['components']:
            hist[c['type_header']] = hist.get(c['type_header'], 0) + 1
    return hist


def list_media(coll):
    """Every image/sound/video component in a collection, with its element.

    Returns dict(collection, elements, groups, histogram, layouts, media,
                 orphans, registry) -- all read-only facts.
    """
    coll = os.path.normpath(coll)
    comp = load(coll_paths(coll)['comp'])
    groups = scan_groups(comp)
    elements = read_elements(coll)
    fams = registry_families(coll)
    by_pos = {g['pos']: g for g in groups}
    pos_owner = {}
    for el in elements:
        if el['compon_pos'] >= 0:
            pos_owner.setdefault(el['compon_pos'], el)
    templates = template_links(coll)
    used = set(pos_owner) & set(by_pos)
    media, titles = [], {}
    for g in groups:
        el = pos_owner.get(g['pos'])
        tmpl = templates.get(g['pos'])
        if el is not None and el['slot'] not in titles:
            titles[el['slot']] = element_title(coll, el)
        for idx, c in enumerate(g['components']):
            if c['type_header'] not in MEDIA_HEADERS:
                continue
            fam = c['registry_family']
            fam_info = fams.get(fam) if fam else None
            ref = None
            if fam and c['registry_id'] and c['registry_id'] > 0:
                raw = registry_member_text(coll, fam, c['registry_id'])
                if raw is not None:
                    ref = raw.decode('utf-8', 'replace')
            media.append(dict(
                attached=el is not None,
                template=tmpl['name'] if tmpl else None,
                template_member=tmpl['member'] if tmpl else None,
                element_slot=el['slot'] if el else None,
                element_type=el['element_type'] if el else None,
                element_title=titles.get(el['slot']) if el else None,
                group_pos=g['pos'], group_slot=g['slot'],
                group_layout=g['layout'], index=idx,
                type_header=c['type_header'], type_name=c['type_name'],
                struct_name=c['struct_name'], size=c['size'],
                size_header=c['size_header'], size_sma=c['size_sma'],
                geometry=c['geometry'], registry_id=c['registry_id'],
                registry_family=fam,
                registry_members=fam_info['members'] if fam_info else None,
                registry_empty=(fam_info is None or fam_info['members'] == 0),
                media_ref=ref, fields=c['fields']))
    orphans = [dict(pos=g['pos'], slot=g['slot'], count=g['count'],
                    layout=g['layout'],
                    types=[c['type_name'] for c in g['components']])
               for g in groups if g['pos'] not in used]
    return dict(collection=coll, elements=len(elements), groups=len(groups),
                histogram=type_histogram(groups=groups),
                layouts=sorted({g['layout'] for g in groups}),
                tiling=tiling(comp, groups),
                inconsistent=[dict(pos=g['pos'], notes=g['notes'])
                              for g in groups if g['layout'] == 'inconsistent'],
                media=media,
                media_attached=sum(1 for m in media if m['attached']),
                media_detached=sum(1 for m in media if not m['attached']),
                orphans=orphans, registry=fams)


# ---------------------------------------------------------------------- output

def _fmt_component_line(item):
    g = item['geometry'] or {}
    parts = ['%s' % item['type_name'],
             '%dB(hdr=%d,sma=%s)' % (item['size'], item['size_header'],
                                     item['size_sma']),
             'left=%d top=%d w=%d h=%d displayAt=%d'
             % (g.get('left', 0), g.get('top', 0), g.get('width', 0),
                g.get('height', 0), g.get('display_at', 0))]
    if item['registry_id'] is not None:
        parts.append('registryId=%d' % item['registry_id'])
    if item['registry_family']:
        parts.append('family=%s(%s)' % (
            item['registry_family'],
            'empty' if item['registry_empty'] else '%d members' % item['registry_members']))
    if item['media_ref']:
        parts.append('ref=%r' % item['media_ref'])
    for key in ('stretch_type', 'extract_start', 'extract_stop',
                'is_continuous', 'is_full_screen', 'play_at', 'panel',
                'text_alignment', 'color_red', 'color_green', 'color_blue'):
        if key in (item['fields'] or {}) and item['fields'][key] not in (None, 0):
            parts.append('%s=%s' % (key, item['fields'][key]))
    return ' | '.join(parts)


def print_report(result, show_groups=False, show_registry=False):
    coll = result['collection']
    print('collection: %s' % coll)
    print('elements: %d   component groups: %d' % (result['elements'], result['groups']))
    hist = result['histogram']
    if hist:
        print('components: %d total' % sum(hist.values()))
        for header, n in sorted(hist.items(), key=lambda kv: -kv[1]):
            name = TYPE_NAMES.get(header, 'unknown')
            print('  %-10s 0x%04X  x%d   record=%dB  (%s)'
                  % (name, header, n, header_size(header),
                     COMPONENT_LAYOUTS[header]['struct_name'] if header in COMPONENT_LAYOUTS
                     else 'unmapped class'))
    else:
        print('components: none')
    print('group size models satisfied: %s' % (', '.join(result['layouts']) or 'n/a'))
    tile = result['tiling']
    print('tiling: %d/%d bytes accounted for, groups=%d components=%d, clean=%s'
          % (tile['covered'], tile['file_size'], tile['groups'], tile['components'],
             tile['clean']))
    if tile['gaps']:
        print('  gaps (offset,length): %s' % tile['gaps'])
    if tile['overlaps']:
        print('  overlaps (offset,length): %s' % tile['overlaps'])
    if tile['overrun']:
        print('  last group declares %d bytes past EOF (file truncated mid-group)'
              % tile['overrun'])
    if result['inconsistent']:
        print('INCONSISTENT groups (%d):' % len(result['inconsistent']))
        for bad in result['inconsistent']:
            print('  @%d %s' % (bad['pos'], '; '.join(bad['notes'])))

    media = result['media']
    print()
    if not media:
        print('media components: 0  -- no image / sound / video record in this collection')
    else:
        print('media components: %d  (attached to an element: %d, template/unreferenced: %d)'
              % (len(media), result['media_attached'], result['media_detached']))
        for item in media:
            if item['attached']:
                who = 'element slot %d id=%d %r' % (item['element_slot'],
                                                    item['element_type'],
                                                    (item['element_title'] or '')[:40])
            elif item['template']:
                who = 'template %r (member %d)' % (item['template'],
                                                   item['template_member'])
            else:
                who = 'NO OWNER (group slot=%d)' % item['group_slot']
            print('  @%-6d [%d] %-44s %s'
                  % (item['group_pos'], item['index'], who,
                     _fmt_component_line(item)))
    if result['orphans']:
        print()
        print('unreferenced groups (%d):' % len(result['orphans']))
        for o in result['orphans']:
            print('  @%-7d slot=%d count=%d layout=%s types=%s'
                  % (o['pos'], o['slot'], o['count'], o['layout'], ','.join(o['types'])))
    if show_registry:
        print()
        print('registry families under %s:' % os.path.join(coll, 'registry'))
        if not result['registry']:
            print('  (no registry directory)')
        for fam, info in sorted(result['registry'].items()):
            files = ' '.join('%s=%d' % (e, n) for e, n in sorted(info['files'].items()))
            print('  %-10s members=%-4d %s' % (fam, info['members'], files))
    if show_groups:
        print()
        comp = load(coll_paths(coll)['comp'])
        print('groups in file order:')
        for g in scan_groups(comp):
            print('  @%-7d length=%-4d span=%-4d slot=%d count=%d skip=%d layout=%s'
                  % (g['pos'], g['length'], g['span'], g['slot'], g['count'],
                     g['skip'], g['layout']))
            for i, c in enumerate(g['components']):
                print('     [%d] @%-7d %s' % (i, c['offset'], _fmt_component_line(
                    dict(c, registry_family=c.get('registry_family'),
                         registry_empty=True, registry_members=0, media_ref=None,
                         fields=c['fields'], geometry=c['geometry'],
                         registry_id=c['registry_id'], type_name=c['type_name'],
                         size=c['size'], size_header=c['size_header'],
                         size_sma=c['size_sma']))))


def build_group(slot, component_blobs, skip=43, reserved=None):
    """Wrap already-built component records in a group header.

    Fixture helper for tests: length = 11 + skip + sum(component sizes) - 4, the
    same formula every real group obeys.  ``reserved`` defaults to the 43-byte
    parameter block of the ABC template library (05 00 00 ff 01, 18 zeros, 01,
    19 zeros) which is the known-good "no reading point" form documented in
    tools/smwrite.py (RESERVED_ZERO).  Nothing is written to any collection.
    """
    if reserved is None:
        reserved = (bytes([0x05, 0x00, 0x00, 0xFF, 0x01]) + bytes(18)
                    + bytes([0x01]) + bytes(19))
    if len(reserved) != skip:
        raise ValueError('reserved must be exactly skip=%d bytes' % skip)
    blobs = b''.join(component_blobs)
    length = 11 + len(reserved) + len(blobs) - 4
    return (MAGIC + struct.pack('<H', length) + struct.pack('<I', slot)
            + bytes([len(component_blobs)]) + struct.pack('<H', len(reserved))
            + bytes(reserved) + blobs)


# ------------------------------------------------------------------- self test

def self_test():
    """Prove the parser on synthetic media records (no real sample exists)."""
    ok = True
    cases = [
        (IMAGE, 28, dict(left=100, top=200, width=5000, height=4000, display_at=255), 7,
         dict(stretch_type=2)),
        (SOUND, 51, dict(left=0, top=9000, width=9970, height=1000, display_at=223), 3,
         dict(extract_start=1200, extract_stop=45000, is_continuous=1, play_at=1,
              panel=1, color_red=10, color_green=20, color_blue=30, text_alignment=1)),
        (VIDEO, 34, dict(left=10, top=20, width=8000, height=6000, display_at=255), 4,
         dict(is_continuous=1, is_full_screen=0, extract_start=100, extract_stop=900,
              panel=2)),
        (HTML, 31, dict(left=100, top=200, width=9700, height=9300, display_at=255), 1,
         dict(is_full_html=1)),
    ]
    blobs, expect = [], []
    for header, size, geo, rid, extra in cases:
        comp = build_component(header, geo, rid, extra)
        assert len(comp) == size, (hex(header), len(comp), size)
        assert header_size(header) == size, (hex(header), header_size(header))
        blobs.append(comp)
        expect.append((header, size, geo, rid, extra))

    # one group holding all four, length = 11 + skip + sum - 4
    group = build_group(5, blobs)
    g = parse_group(group, 0)
    print('synthetic group: span=%d length=%d need=%d layout=%s count=%d'
          % (g['span'], g['length'], g['need'], g['layout'], g['count']))
    ok &= g['layout'] == 'per-type' and g['count'] == 4 and g['trailing'] == 0
    off = 11 + g['skip']
    for (header, size, geo, rid, extra), c in zip(expect, g['components']):
        good = (c['type_header'] == header and c['size'] == size and c['offset'] == off
                and c['registry_id'] == rid
                and all(c['geometry'][k] == geo[k] for k in geo)
                and all(c['fields'][k] == v for k, v in extra.items()))
        ok &= bool(good)
        print('  %-7s @%-4d size=%-3d registryId=%-3d %s'
              % (c['type_name'], c['offset'], c['size'], c['registry_id'],
                 'OK' if good else 'MISMATCH %r' % c))
        off += size
    print('  geometry/extra round-trip: %s' % ('OK' if ok else 'FAILED'))

    # the fixed-31 model must NOT satisfy this group -> models are distinguishable
    fixed_need = 31 * len(cases)
    print('  fixed-31 sum=%d vs need=%d -> %s'
          % (fixed_need, g['need'],
             'distinguishable' if fixed_need != g['need'] else 'indistinguishable'))
    return ok


# ------------------------------------------------------------------------ main

def main(argv):
    args = [a for a in argv[1:] if not a.startswith('--')]
    flags = {a for a in argv[1:] if a.startswith('--')}
    if '--self-test' in flags:
        return 0 if self_test() else 1
    if not args:
        print(__doc__)
        return 2
    coll = args[0]
    if not os.path.isdir(coll):
        print('not a collection directory: %s' % coll)
        return 2
    result = list_media(coll)
    if '--json' in flags:
        print(json.dumps(result, indent=2, default=str))
        return 0
    if '--stats' in flags:
        print('collection: %s' % result['collection'])
        hist = result['histogram']
        for header, n in sorted(hist.items(), key=lambda kv: -kv[1]):
            print('  %-10s 0x%04X x%d' % (TYPE_NAMES.get(header, '?'), header, n))
        if not hist:
            print('  (no components)')
        return 0
    print_report(result, show_groups='--groups' in flags, show_registry=True)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))

# -*- coding: utf-8 -*-
"""Dump Topic/Item scheduling state of a SuperMemo collection.

Read-only. Uses the verified field offsets:
  ElementInfo.dat  118 B/record
    +0  u8   elementType (0 Topic, 1 Item, 4 Concept)
    +2  i32  titleTextId (-1 = deleted slot)
    +6  i32  componPos
    +14 i32  reps << 16      (low 16 bits = last grade+? -- keep raw)
    +20 f64  created / last rep TDateTime
    +28 6B   AF (Real48, exponent first)
    +34 6B   interval (same codec)
    +40 u32  element id
    +48 i32  forgetting index
    +103 6B  ordinal
  compon.dat  group: read point at componPos+35/+39/+41/+46
  info/priority.sub        i32 slots, index = position-1
  info/OutstandingTopics.sub / OutstandingItems.sub
  info/repetitions.dat     i32 per slot
  info/*.sub etc.
"""
import os, sys, struct, json

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite
import sm_afactor
import sm_readpoint
import sm_component

DIM = 118


def decode_tdt(v):
    if v is None:
        return None
    try:
        if v == 0 or abs(v) > 400000:
            return None
        # OLE automation date -> ISO
        import datetime
        return (datetime.datetime(1899, 12, 30) + datetime.timedelta(days=v)).strftime('%Y-%m-%d %H:%M')
    except Exception:
        return None


def load_i32(path):
    if not os.path.exists(path):
        return []
    data = open(path, 'rb').read()
    return list(struct.unpack('<%di' % (len(data) // 4), data[:len(data) // 4 * 4]))


def dump(coll, out_json=None):
    p = smwrite.paths(coll)
    els = smwrite.parse_elements(open(p['info'], 'rb').read())
    comp = open(p['comp'], 'rb').read()
    groups, _dirty, _end = sm_component.scan_groups(comp)
    gmap = {g['pos']: g for g in groups}

    def cstr_len(g):
        """text length of the component's registry text (chars)."""
        if not g or not g['components']:
            return None
        rid = g['components'][0].get('registry_id')
        if not rid:
            return None
        try:
            import sm_textreg
        except Exception:
            return None
        return None

    prio = load_i32(os.path.join(coll, 'info', 'priority.sub'))
    out_t = load_i32(os.path.join(coll, 'info', 'OutstandingTopics.sub'))
    out_i = load_i32(os.path.join(coll, 'info', 'OutstandingItems.sub'))
    hist = load_i32(os.path.join(coll, 'info', 'history.sub'))
    reps = load_i32(os.path.join(coll, 'info', 'repetitions.dat'))

    pos_of = {slot: i + 1 for i, slot in enumerate(prio)}
    n = max(len(prio), 1)
    pct_of = {slot: (100.0 * i / (n - 1) if n > 1 else 0.0) for i, slot in enumerate(prio)}

    rows = []
    for e in els:
        raw = e['raw']
        slot = e['slot']
        if e['title_id'] == -1:
            continue
        repsraw = struct.unpack_from('<i', raw, 14)[0]
        created = struct.unpack_from('<d', raw, 20)[0]
        af = sm_afactor.decode_af(raw[28:34])
        iv = sm_afactor.decode_af(raw[34:40])
        eid = struct.unpack_from('<I', raw, 40)[0]
        fi = struct.unpack_from('<i', raw, 48)[0]
        ordv = None
        try:
            import sm_ordinal
            ordv = sm_ordinal.ordinal_of_record(raw)
        except Exception:
            pass
        rp = None
        g = gmap.get(e['compon_pos'])
        if g is not None and len(g.get('reserved') or b'') >= 39:
            r = g['reserved']
            rp = dict(start=struct.unpack_from('<i', r, 24)[0],
                      length=struct.unpack_from('<H', r, 28)[0],
                      comp=r[30],
                      scroll=struct.unpack_from('<i', r, 35)[0])
        rows.append(dict(
            slot=slot, type=e['element_type'],
            title_id=e['title_id'],
            compon_pos=e['compon_pos'],
            reps=repsraw >> 16,
            reps_raw=repsraw,
            low16=repsraw & 0xFFFF,
            created_ole=created, created=decode_tdt(created),
            AF=round(af, 6), interval=iv,
            element_id=eid, FI=fi, ordinal=ordv,
            readpoint=rp,
            priority_pos=pos_of.get(slot), priority_pct=(round(pct_of[slot], 2) if slot in pct_of else None),
            outstanding_topic=(slot in out_t),
            outstanding_item=(slot in out_i),
            hist=hist[slot - 1] if slot - 1 < len(hist) else None,
            repsdat=reps[slot - 1] if slot - 1 < len(reps) else None,
        ))

    meta = dict(
        priority=prio, outstanding_topics=out_t, outstanding_items=out_i,
        history=hist, repetitions=reps, n_elements=len(els),
    )
    print('== %s ==  elements=%d groups=%d' % (coll, len(els), len(groups)))
    print('priority.sub (%d): %s' % (len(prio), prio))
    print('OutstandingTopics (%d): %s' % (len(out_t), out_t))
    print('OutstandingItems  (%d): %s' % (len(out_i), out_i))
    print('history.sub  (%d): %s' % (len(hist), hist))
    print('repetitions  (%d): %s' % (len(reps), reps))
    hdr = ('slot type  reps  AF     int   FI  ord   pos  pct  out_T out_I  '
           'rp(start,len,comp,scroll)                created            id')
    print(hdr)
    for r in rows:
        rp = r['readpoint']
        rps = '%s' % (rp,)
        print('%4d %4d %5d %6.3f %5.2f %4d %6s %5s %5s %5s %5s  %-38s %-19s %s' % (
            r['slot'], r['type'], r['reps'], r['AF'], r['interval'], r['FI'],
            ('%.2f' % r['ordinal']) if r['ordinal'] is not None else '-',
            r['priority_pos'], r['priority_pct'], r['outstanding_topic'], r['outstanding_item'],
            rps[:38], r['created'] or '-', r['element_id']))
    if out_json:
        json.dump(dict(meta=meta, rows=rows), open(out_json, 'w', encoding='utf-8'),
                  ensure_ascii=False, indent=1)
        print('wrote ' + out_json)
    return rows, meta


if __name__ == '__main__':
    for c in sys.argv[1:]:
        dump(c)
        print()

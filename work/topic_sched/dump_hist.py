# -*- coding: utf-8 -*-
"""Dump repetition history + element body text length + +14/+18/+22 raw fields."""
import os, sys, struct, datetime

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite
import sm_component


def load_textreg(coll):
    """Return list of texts by id (1-based)."""
    p = smwrite.paths(coll)
    rtx = open(p['rtx'], 'rb').read()
    lst = []
    i = 0
    while i < len(rtx):
        st = i
        while i < len(rtx) and rtx[i] != 0:
            i += 1
        if i >= len(rtx):
            break
        raw = bytes(rtx[st:i])
        i += 1
        tid = struct.unpack_from('<i', rtx, i)[0]
        i += 5
        lst.append((tid, raw))
    return lst


def tdt(v):
    if v == 0 or abs(v) > 400000:
        return None
    return (datetime.datetime(1899, 12, 30) + datetime.timedelta(days=v)).strftime('%Y-%m-%d %H:%M:%S')


def main(coll):
    p = smwrite.paths(coll)
    els = smwrite.parse_elements(open(p['info'], 'rb').read())
    texts = load_textreg(coll)
    byid = dict(texts)
    comp = open(p['comp'], 'rb').read()
    groups, _d, _e = sm_component.scan_groups(comp)
    gmap = {g['pos']: g for g in groups}
    print('== %s ==' % coll)
    print('slot type titleId  +14raw     +18    +22   body_chars  first 60 chars')
    for e in els:
        if e['title_id'] == -1:
            continue
        r = e['raw']
        u14, u18, u22 = struct.unpack_from('<i', r, 14)[0], struct.unpack_from('<i', r, 18)[0], struct.unpack_from('<i', r, 22)[0]
        g = gmap.get(e['compon_pos'])
        body = ''
        if g and g['components']:
            rid = g['components'][0]['registry_id']
            body = byid.get(rid, b'').decode('utf-8', 'replace')
        title = byid.get(e['title_id'], b'').decode('utf-8', 'replace')[:60]
        print('%4d %4d %7d  %08x  %08x %08x  %6d  %s' % (
            e['slot'], e['element_type'], e['title_id'], u14 & 0xffffffff, u18 & 0xffffffff,
            u22 & 0xffffffff, len(body), title.replace('\n', ' ')))
        print('      body: %r' % (body[:200],))

    hp = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    if os.path.exists(hp):
        data = open(hp, 'rb').read()
        print('\nRepetitionHistory.dat %d bytes -> %d recs of 39' % (len(data), len(data) / 39))
        print('%4s %6s %5s %-19s %-6s %-6s %s' % ('n', 'elemId', 'rep', 'when', '+22', '+24', 'grade/+27'))
        for n in range(len(data) // 39):
            rec = data[n * 39:(n + 1) * 39]
            eid = struct.unpack_from('<i', rec, 0)[0]
            rep = struct.unpack_from('<i', rec, 4)[0]
            when = struct.unpack_from('<d', rec, 10)[0]
            g22 = struct.unpack_from('<H', rec, 22)[0]
            g24 = struct.unpack_from('<H', rec, 24)[0]
            g27 = struct.unpack_from('<i', rec, 27)[0]
            print('%4d %6d %5d %-19s 0x%04x 0x%04x %d   raw=%s' % (
                n, eid, rep, tdt(when), g22, g24, g27, rec.hex()))


if __name__ == '__main__':
    for c in sys.argv[1:]:
        main(c)
        print()

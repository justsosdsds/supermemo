# -*- coding: utf-8 -*-
"""Patch scheduling fields of a disposable collection copy."""
import datetime
import os
import struct

import sys
sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W
import sm_afactor
import sm_component

DIM = 118
OLE_EPOCH = datetime.datetime(1899, 12, 30)


def ole(dt):
    if dt is None:
        return 0.0
    if isinstance(dt, str):
        dt = datetime.datetime.strptime(dt, '%Y-%m-%d %H:%M')
    return (dt - OLE_EPOCH).total_seconds() / 86400.0


def set_interval(rec, value):
    rec[34:40] = sm_afactor.encode_af(value)


def patch_element(coll, slot, *, reps=None, last=None, interval=None, af=None,
                  fi=None, ordinal=None):
    p = W.paths(coll)
    info = W.load(p['info'])
    off = (slot - 1) * DIM
    if off + DIM > len(info):
        raise ValueError('slot %d out of range' % slot)
    rec = bytearray(info[off:off + DIM])
    if reps is not None:
        struct.pack_into('<i', rec, 14, (reps & 0xFFFF) << 16)
    if last is not None:
        struct.pack_into('<d', rec, 20, ole(last))
    if interval is not None:
        set_interval(rec, interval)
    if af is not None:
        rec[28:34] = sm_afactor.encode_af(af)
    if fi is not None:
        struct.pack_into('<i', rec, 48, fi)
    if ordinal is not None:
        import sm_ordinal
        rec[103:109] = sm_ordinal.encode_ordinal(float(ordinal))
    info[off:off + DIM] = rec
    W.save_atomic(p['info'], info)
    return rec


def patch_readpoint(coll, slot, start=None, length=1, component=None, scroll=0,
                    clear=False):
    p = W.paths(coll)
    comp = W.load(p['comp'])
    els = W.parse_elements(open(p['info'], 'rb').read())
    e = els[slot - 1]
    pos = e['compon_pos']
    if pos < 0:
        raise ValueError('slot %d has no component group' % slot)
    if clear:
        start, length, component, scroll = 0, 0, 0, 0
    if component is None:
        component = 1
    import sm_readpoint
    sm_readpoint.write_point(comp, pos, start=int(start or 0),
                             length=int(length), component=int(component),
                             scroll_top=int(scroll))
    W.save_atomic(p['comp'], comp)
    return pos


def patch_interval16(coll, slot, days):
    """Write only the u16 interval mirror at ElementInfo +16.

    Experiment E1 proved the original's status bar shows +16 ('1 day') even when
    +34 was patched to 7, so +16 is the field the scheduler/display reads.
    """
    p = W.paths(coll)
    info = W.load(p['info'])
    off = (slot - 1) * DIM
    rec = bytearray(info[off:off + DIM])
    struct.pack_into('<H', rec, 16, int(days) & 0xFFFF)
    info[off:off + DIM] = rec
    W.save_atomic(p['info'], info)


def patch_interval34(coll, slot, value):
    """Write only ElementInfo +34 (6-byte Real48 interval), leave everything else."""
    p = W.paths(coll)
    info = W.load(p['info'])
    off = (slot - 1) * DIM
    rec = bytearray(info[off:off + DIM])
    rec[34:40] = sm_afactor.encode_af(float(value))
    info[off:off + DIM] = rec
    W.save_atomic(p['info'], info)


HISTREC = 39


def last_history_index(rec, n):
    """ElementInfo +40 is a 1-based pointer into RepetitionHistory.dat (verified
    on EXTEST slots 2..11 and on the record appended by a reviewed topic)."""
    idx = struct.unpack_from('<I', rec, 40)[0]
    if 1 <= idx <= n:
        return idx - 1
    return None


def park_by_history(coll, keep_slot, when='2026-12-01 00:30', interval=60):
    """Make every live element except keep_slot look 'not due' by rewriting the
    date of its last RepetitionHistory record to `when` and its +34 to `interval`.
    """
    p = W.paths(coll)
    info = W.load(p['info'])
    hist_path = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    hist = bytearray(open(hist_path, 'rb').read())
    n = len(hist) // HISTREC
    els = W.parse_elements(bytes(info))
    when_ole = ole(when)
    touched = []
    for e in els:
        s = e['slot']
        if s == keep_slot or e['title_id'] == -1:
            continue
        off = (s - 1) * DIM
        rec = bytearray(info[off:off + DIM])
        idx = last_history_index(rec, n)
        if idx is None:
            # fall back to scanning by element id
            for i in range(n):
                if struct.unpack_from('<i', hist, i * HISTREC)[0] == s:
                    idx = i
        if idx is not None and idx < n:
            struct.pack_into('<d', hist, idx * HISTREC + 10, when_ole)
            touched.append((s, idx))
        struct.pack_into('<d', rec, 20, when_ole)
        set_interval(rec, interval)
        info[off:off + DIM] = rec
    W.save_atomic(p['info'], info)
    W.save_atomic(hist_path, hist)
    return touched


def write_slots(path, slots):
    with open(path, 'wb') as f:
        f.write(b''.join(struct.pack('<i', s) for s in slots))


def select_only_outstanding(coll, slot, kind='topic'):
    """Make `slot` the only outstanding element in the .sub queues."""
    info = os.path.join(coll, 'info')
    for name in ('OutstandingTopics.sub', 'OutstandingItems.sub', 'Outstanding.sub'):
        fn = os.path.join(info, name)
        if not os.path.exists(fn):
            continue
        if name == 'OutstandingTopics.sub':
            write_slots(fn, [slot] if kind == 'topic' else [])
        elif name == 'OutstandingItems.sub':
            write_slots(fn, [slot] if kind == 'item' else [])
        else:
            write_slots(fn, [slot])


def park_other_elements(coll, keep_slot, days=60, last='2026-11-30 12:00'):
    """Push every live element except keep_slot far into the future so the
    original does not consider it due (defensive: in case it recomputes)."""
    p = W.paths(coll)
    info = W.load(p['info'])
    els = W.parse_elements(bytes(info))
    for e in els:
        s = e['slot']
        if s == keep_slot or e['title_id'] == -1:
            continue
        off = (s - 1) * DIM
        rec = bytearray(info[off:off + DIM])
        struct.pack_into('<d', rec, 20, ole(last))
        set_interval(rec, days)
        info[off:off + DIM] = rec
    W.save_atomic(p['info'], info)


def set_default_element(coll, slot):
    ini = os.path.join(coll, 'collection.ini')
    d = open(ini, 'rb').read().decode('latin-1')
    import re
    d, n = re.subn(r'Default Element=\d+', 'Default Element=%d' % slot, d)
    open(ini, 'wb').write(d.encode('latin-1'))
    return n


def clear_history(coll):
    """Empty RepetitionHistory.dat so the only records are the ones we observe."""
    for rel in (r'info\RepetitionHistory.dat', r'recover\RepetitionHistory.dat'):
        fn = os.path.join(coll, rel)
        if os.path.exists(fn):
            W.save_atomic(fn, b'')

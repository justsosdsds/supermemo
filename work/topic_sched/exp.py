# -*- coding: utf-8 -*-
"""One controlled Topic-scheduling experiment with the original SuperMemo 19.

Single run:
    python exp.py --name A1 --slot 7 --rp none --interval 1 --reps 1 \
                  --last "2026-11-30 12:00" --action next

Batch run (one GUI-lock hold for all specs):
    python exp.py --batch specs.json
"""
import argparse
import hashlib
import json
import os
import shutil
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, r'F:\Projects\逆向\tools')

import gui
import patch as P
import smwrite as W
import sm_afactor
import sm_component

SRC = r'C:\supermemo\systems\EXTEST'
DEST_ROOT = r'C:\sm19learn'
SNAP = os.path.join(HERE, 'snap')
SHOTS = os.path.join(HERE, 'shots')
os.makedirs(SNAP, exist_ok=True)
os.makedirs(SHOTS, exist_ok=True)


def log(*a):
    print(*a)
    sys.stdout.flush()


# ---------------------------------------------------------------- snapshot ---

def read_slots(path):
    if not os.path.exists(path):
        return None
    d = open(path, 'rb').read()
    return list(struct.unpack('<%di' % (len(d) // 4), d[:len(d) // 4 * 4]))


def read_history_records(coll):
    fn = os.path.join(coll, 'info', 'RepetitionHistory.dat')
    out = []
    if not os.path.exists(fn):
        return out
    d = open(fn, 'rb').read()
    for i in range(len(d) // 39):
        r = d[i * 39:(i + 1) * 39]
        out.append(dict(
            elem=struct.unpack_from('<i', r, 0)[0],
            rep=struct.unpack_from('<i', r, 4)[0],
            when=round(struct.unpack_from('<d', r, 10)[0], 6),
            g22=struct.unpack_from('<H', r, 22)[0],
            g24=struct.unpack_from('<H', r, 24)[0],
            grade=struct.unpack_from('<i', r, 27)[0],
            raw=r.hex()))
    return out


def snapshot(coll):
    p = W.paths(coll)
    info = open(p['info'], 'rb').read()
    comp = open(p['comp'], 'rb').read()
    groups, _d, _e = sm_component.scan_groups(comp)
    gmap = {g['pos']: g for g in groups}
    els = W.parse_elements(info)
    rows = {}
    for e in els:
        if e['title_id'] == -1:
            continue
        r = e['raw']
        rp = None
        g = gmap.get(e['compon_pos'])
        if g and len(g.get('reserved') or b'') >= 39:
            res = g['reserved']
            rp = dict(start=struct.unpack_from('<i', res, 24)[0],
                      length=struct.unpack_from('<H', res, 28)[0],
                      comp=res[30],
                      scroll=struct.unpack_from('<i', res, 35)[0])
        rows[e['slot']] = dict(
            type=e['element_type'], title_id=e['title_id'],
            reps=struct.unpack_from('<i', r, 14)[0] >> 16,
            reps_raw=struct.unpack_from('<i', r, 14)[0],
            last_ole=round(struct.unpack_from('<d', r, 20)[0], 8),
            AF=round(sm_afactor.decode_af(r[28:34]), 6),
            interval=round(sm_afactor.decode_af(r[34:40]), 6),
            fi=struct.unpack_from('<i', r, 48)[0],
            readpoint=rp)
    snap = dict(
        files={}, elements=rows,
        priority=read_slots(os.path.join(coll, 'info', 'priority.sub')),
        outstanding=read_slots(os.path.join(coll, 'info', 'Outstanding.sub')),
        out_topics=read_slots(os.path.join(coll, 'info', 'OutstandingTopics.sub')),
        out_items=read_slots(os.path.join(coll, 'info', 'OutstandingItems.sub')),
        history=read_slots(os.path.join(coll, 'info', 'history.sub')),
        repetitions=read_slots(os.path.join(coll, 'info', 'repetitions.dat')),
        rep_history=read_history_records(coll))
    for dp, _dns, fns in os.walk(coll):
        for fn in fns:
            fp = os.path.join(dp, fn)
            rel = os.path.relpath(fp, coll).lower()
            b = open(fp, 'rb').read()
            snap['files'][rel] = [hashlib.sha256(b).hexdigest()[:12], len(b)]
    return snap


def snap_diff(a, b):
    out = []
    for k in sorted(set(a['files']) | set(b['files'])):
        va, vb = a['files'].get(k), b['files'].get(k)
        if va != vb:
            out.append(('file', k, va, vb))
    for s in sorted(set(a['elements']) | set(b['elements'])):
        ea, eb = a['elements'].get(s), b['elements'].get(s)
        if ea != eb:
            keys = sorted(set(ea or {}) | set(eb or {}))
            d = {k: [(ea or {}).get(k), (eb or {}).get(k)]
                 for k in keys if (ea or {}).get(k) != (eb or {}).get(k)}
            out.append(('elem', s, d))
    for k in ('priority', 'outstanding', 'out_topics', 'out_items', 'history',
              'repetitions'):
        if a.get(k) != b.get(k):
            out.append((k, None, a.get(k), b.get(k)))
    na, nb = len(a['rep_history']), len(b['rep_history'])
    if nb != na:
        out.append(('rep_history_len', None, na, nb))
        for rec in b['rep_history'][na:]:
            out.append(('rep_history_new', None, None, rec))
    return out


# ------------------------------------------------------------------- setup ---

def prepare(name, slot, rp, interval, af, reps, last, park=True, clear_hist=False,
            src=SRC, patch=True, patch34=None, patch16=None, park_hist=False):
    dst = os.path.join(DEST_ROOT, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    kno = src + '.Kno'
    if os.path.exists(kno):
        shutil.copy2(kno, dst + '.Kno')
    if patch:
        P.patch_element(dst, slot, reps=reps, last=last, interval=interval, af=af)
        P.select_only_outstanding(dst, slot)
        if park:
            P.park_other_elements(dst, slot)
    if patch34 is not None:
        P.patch_interval34(dst, slot, patch34)
    if patch16 is not None:
        P.patch_interval16(dst, slot, patch16)
    if park_hist:
        P.park_by_history(dst, slot)
    if rp == 'clear':
        P.patch_readpoint(dst, slot, clear=True)
    elif rp == 'keep':
        pass
    elif rp is not None:
        P.patch_readpoint(dst, slot, start=rp[0], length=rp[1],
                          component=rp[2], scroll=rp[3])
    P.set_default_element(dst, slot)
    if clear_hist:
        P.clear_history(dst)
    return dst


def do_action(p, el, action, name, name_expect=None, menu_path=None):
    notes = []
    if action == 'menu':
        notes.append('invoking main-menu path %r' % (menu_path,))
        try:
            mid, cap = gui.invoke_menu(el, menu_path)
            notes.append('WM_COMMAND id=%s caption=%r' % (mid, cap))
        except Exception as exc:
            notes.append('menu invoke failed: %r' % (exc,))
            return notes
        time.sleep(1.5)
        gui.settle(p, seconds=6, quiet=1.5)
        gui.shot(el, os.path.join(SHOTS, name + '_1_menu.png'))
        time.sleep(1.0)
        gui.settle(p, seconds=4)
        gui.shot(el, os.path.join(SHOTS, name + '_2_after.png'))
        notes.append('after title: %r' % gui.win_text(el))
        return notes

    b = gui.find_child(el, 'TBitBtn', 'Learn')
    if not b:
        raise RuntimeError('no Learn button')
    gui.click_child(b[0])
    time.sleep(1.5)
    gui.settle(p, seconds=8, quiet=1.5)
    gui.focus(el)
    time.sleep(0.5)
    gui.shot(el, os.path.join(SHOTS, name + '_1_learn.png'))
    notes.append('element window title: %r' % gui.win_text(el))
    btns = [(c, cc, ct) for c, cc, ct, cr in gui.children(el) if cc == 'TBitBtn' and ct]
    notes.append('learn-mode buttons: %r' % [x[2] for x in btns])

    expect = name_expect or ''
    if expect and expect not in gui.win_text(el):
        notes.append('ABORT: displayed element title does not contain %r' % expect)
        return notes

    if action == 'next':
        nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
        if not nb:
            raise RuntimeError('no Next repetition button: %r' % btns)
        gui.click_child(nb[0])
        notes.append('clicked Next repetition')
    elif action == 'cancel':
        nb = gui.find_child(el, 'TBitBtn', 'Cancel')
        if not nb:
            raise RuntimeError('no Cancel button')
        gui.click_child(nb[0])
        notes.append('clicked Cancel')
    elif action in ('done', 'exec'):
        if not gui.ensure_foreground(el):
            notes.append('ABORT: could not bring element window to foreground')
            return notes
        if action == 'done':
            gui.real_key_combo(['ctrl', 'shift', 'enter'])
            notes.append('sent Ctrl+Shift+Enter (Done)')
        else:
            gui.real_key_combo(['ctrl', 'shift', 'r'])
            notes.append('sent Ctrl+Shift+R (Execute repetition)')
    elif action == 'grade_good':
        gui.focus(el)
        gui.post_key(el, 'Return')
        time.sleep(1.2)
        gui.settle(p, seconds=4)
        gb = gui.find_child(el, 'TBitBtn', 'Good')
        if not gb:
            raise RuntimeError('no Good button')
        gui.click_child(gb[0])
        notes.append('clicked Good')
    else:
        notes.append('no action')
    time.sleep(2.0)
    gui.settle(p, seconds=6, quiet=1.5)
    gui.shot(el, os.path.join(SHOTS, name + '_2_after.png'))
    notes.append('after title: %r' % gui.win_text(el))
    notes.append('windows after: %r' % [(w[1], w[2][:40]) for w in gui.windows(p.pid)])
    if action not in ('done',):
        try:
            gui.focus(el)
            gui.post_key(el, 'Escape')
            time.sleep(0.6)
        except Exception:
            pass
    return notes


def run_one(spec):
    name = spec['name']
    slot = int(spec['slot'])
    rp = spec.get('rp')
    if isinstance(rp, str):
        if rp in ('none', 'off'):
            rp = 'clear'
        elif rp == 'keep':
            rp = 'keep'
        else:
            rp = [int(x) for x in rp.split(',')]
            while len(rp) < 4:
                rp.append(0)
    elif rp is None:
        rp = 'keep'
    else:
        rp = list(rp) + [0] * (4 - len(rp))
    interval = float(spec.get('interval', 1.0))
    af = spec.get('af')
    reps = int(spec.get('reps', 1))
    last = spec.get('last', '2026-11-30 12:00')
    action = spec.get('action', 'next')
    park = spec.get('park', True)
    clear_hist = spec.get('clear_hist', False)
    src = spec.get('src', SRC)
    do_patch = spec.get('patch', True)
    patch34 = spec.get('patch34')
    patch16 = spec.get('patch16')
    park_hist = spec.get('park_hist', False)
    menu_path = spec.get('menu')

    log('\n########## %s: slot=%d rp=%s interval=%s af=%s reps=%d last=%s action=%s src=%s patch34=%s'
        % (name, slot, rp, interval, af, reps, last, action, src, patch34))
    dst = prepare(name, slot, rp, interval, af, reps, last, park=park,
                  clear_hist=clear_hist, src=src, patch=do_patch, patch34=patch34,
                  patch16=patch16, park_hist=park_hist)
    before = snapshot(dst)
    json.dump(before, open(os.path.join(SNAP, name + '_before.json'), 'w'), indent=1)

    notes = []
    p = el = None
    gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
    try:
        p, el = gui.launch(dst)
        gui.shot(el, os.path.join(SHOTS, name + '_0_open.png'))
        notes = do_action(p, el, action, name, name_expect=spec.get('expect'),
                          menu_path=menu_path)
    except Exception as exc:
        notes.append('EXCEPTION: %r' % (exc,))
        log('[error] %r' % (exc,))
        if p is not None and p.poll() is None:
            p.terminate()
            time.sleep(1)
            if p.poll() is None:
                p.kill()
    finally:
        if p is not None and p.poll() is None:
            gui.close(p)

    after = snapshot(dst)
    json.dump(after, open(os.path.join(SNAP, name + '_after.json'), 'w'), indent=1)
    for n in notes:
        log('[obs] ' + n)
    d = snap_diff(before, after)
    log('== diff %s ==' % name)
    for item in d:
        log(json.dumps(item, ensure_ascii=False))
    if not d:
        log('NO CHANGE')
    json.dump(d, open(os.path.join(SNAP, name + '_diff.json'), 'w'),
              ensure_ascii=False, indent=1)
    return d, notes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--name')
    ap.add_argument('--slot', type=int)
    ap.add_argument('--interval', type=float, default=1.0)
    ap.add_argument('--af', type=float, default=None)
    ap.add_argument('--reps', type=int, default=1)
    ap.add_argument('--last', default='2026-11-30 12:00')
    ap.add_argument('--rp', default='none')
    ap.add_argument('--action', default='next',
                    choices=['next', 'cancel', 'done', 'exec', 'grade_good', 'none'])
    ap.add_argument('--nopark', action='store_true')
    ap.add_argument('--clear-hist', action='store_true')
    ap.add_argument('--batch', help='JSON file with a list of specs')
    ap.add_argument('--no-gui', action='store_true')
    args = ap.parse_args()

    if args.batch:
        specs = json.load(open(args.batch))
        gui.lock('acquire', purpose='topic batch %d' % len(specs))
        try:
            for s in specs:
                run_one(s)
        finally:
            gui.lock('release')
        return

    spec = dict(name=args.name, slot=args.slot, rp=args.rp,
                interval=args.interval, af=args.af, reps=args.reps,
                last=args.last, action=args.action, park=not args.nopark,
                clear_hist=args.clear_hist)
    if args.no_gui:
        dst = prepare(**{k: v for k, v in spec.items() if k != 'action'})
        log('prepared', dst)
        return
    gui.lock('acquire', purpose='exp ' + args.name)
    try:
        run_one(spec)
    finally:
        gui.lock('release')


if __name__ == '__main__':
    main()

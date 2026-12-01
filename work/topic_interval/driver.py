# -*- coding: utf-8 -*-
"""Chain driver for the Topic interval rule.

One launch = one repetition per due target element (the Learn session presents
every due element once).  Between launches each target's last-review date is
moved back by its current interval, so it is due again; its +16/AF/+34 are the
values the original just wrote -> this is a real chain.

Only the big "Next repetition" button is used (the authoritative path).  Modal
dialogs are dismissed with Enter first (the default/OK button), falling back to
the first toolbar button.
"""
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402

SHOTS = os.path.join(HERE, 'shots')
OUT = os.path.join(HERE, 'out')
os.makedirs(SHOTS, exist_ok=True)
os.makedirs(OUT, exist_ok=True)

STANDARD = {'TElWind', 'TStatBar', 'TContents', 'TApplication',
            'Internet Explorer_Hidden', 'TCustomHintWindow', 'THintWindow',
            'SysShadow', 'TRepHistoryForm', 'TGetIntervalDlg'}

_dialog_seq = [0]


def log(*a):
    rig.log(*a)


def other_windows(p):
    return [(h, cl, tx) for h, cl, tx in gui.windows(p.pid) if cl not in STANDARD]


def find_status(p):
    """Return hwnd of the TStatBar child panel that carries 'Int=' (or None)."""
    for h, cl, tx in gui.windows(p.pid, only_visible=False):
        if cl == 'TStatBar':
            for c, cc, ct, cr in gui.children(h):
                if 'Int=' in (ct or ''):
                    return c
    return None


def status_text(ph):
    if not ph:
        return ''
    try:
        return gui.win_text(ph)
    except Exception:
        return ''


def parse_status(st):
    d = {}
    for k, pat in (('iv', r'Int=(\d+)'), ('pos', r'Posit=(-?\d+)'),
                   ('last', r'Last=\[([^\]]*)\]'), ('next', r'Next=\[([^\]]*)\]'),
                   ('reps', r'(\d+) rep')):
        m = re.search(pat, st or '')
        if m:
            d[k] = m.group(1) if k in ('last', 'next') else int(m.group(1))
    return d


def post_enter(h):
    user32 = gui.user32
    user32.PostMessageW(h, 0x0100, 13, 0)
    time.sleep(0.05)
    user32.PostMessageW(h, 0x0101, 13, 0)


def dismiss_one(p, h, cl, tx):
    _dialog_seq[0] += 1
    n = _dialog_seq[0]
    try:
        gui.shot(h, os.path.join(SHOTS, 'dlg_%s_%02d.png' % (p.__dict__.get('tag', 'x'), n)))
    except Exception:
        pass
    log('[dialog] %s %r' % (cl, tx[:90]))
    # 1) Enter (default button)
    try:
        gui.ensure_foreground(h)
        post_enter(h)
    except Exception:
        pass
    time.sleep(0.6)
    if not gui.user32.IsWindow(h):
        return True
    # 2) first toolbar button
    bar = gui.find_child(h, 'TToolBar')
    if bar:
        r = gui.rect_of(bar[0])
        gui.click_child(bar[0], 18, 15)
        time.sleep(0.6)
        if not gui.user32.IsWindow(h):
            return True
    # 3) Cancel bitbtn
    cb = gui.find_child(h, 'TBitBtn', 'Cancel')
    if cb:
        gui.click_child(cb[0])
        time.sleep(0.6)
        if not gui.user32.IsWindow(h):
            return True
    # 4) WM_CLOSE
    gui.user32.PostMessageW(h, 0x0010, 0, 0)
    time.sleep(0.4)
    return not gui.user32.IsWindow(h)


def dismiss_dialogs(p, rounds=4):
    for _ in range(rounds):
        ws = other_windows(p)
        if not ws:
            return 0
        for h, cl, tx in ws:
            dismiss_one(p, h, cl, tx)
        time.sleep(0.4)
    return len(other_windows(p))


def click_learn(p, el):
    b = gui.find_child(el, 'TBitBtn', 'Learn')
    if not b:
        return False
    gui.click_child(b[0])
    time.sleep(1.5)
    dismiss_dialogs(p)
    gui.focus(el)
    time.sleep(0.4)
    return True


def click_next(p, el):
    nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
    if not nb:
        return False
    gui.click_child(nb[0])
    time.sleep(1.8)
    dismiss_dialogs(p)
    gui.focus(el)
    time.sleep(0.4)
    return True


def click_cancel(p, el):
    cb = gui.find_child(el, 'TBitBtn', 'Cancel')
    if not cb:
        return False
    gui.click_child(cb[0])
    time.sleep(1.2)
    dismiss_dialogs(p)
    gui.focus(el)
    return True


def match_slot(title, targets):
    """targets: {slot: title}; exact raw match first, then stripped."""
    if title is None:
        return None
    for s, t in targets.items():
        if title == t:
            return s
    t2 = title.strip()
    for s, t in targets.items():
        if t2 == t.strip():
            return s
    return None


def drive_round(p, el, targets, done_slots, shots_tag, max_loops=40):
    """Process every target once in this launch. Returns click log."""
    clicks = []
    loops = 0
    empty_learn = 0
    while len(done_slots) < len(targets) and loops < max_loops:
        loops += 1
        title = gui.win_text(el)
        nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
        slot = match_slot(title, targets)
        log('[drive] loop=%d title=%r next=%s slot=%s done=%s'
            % (loops, title[:60], bool(nb), slot, sorted(done_slots)))
        if nb and slot is not None and slot not in done_slots:
            ph = find_status(p)
            before = parse_status(status_text(ph))
            if not click_next(p, el):
                break
            ph = find_status(p)
            after = parse_status(status_text(ph))
            clicks.append(dict(slot=slot, title=title, st_before=before, st_after=after))
            done_slots.add(slot)
            if shots_tag:
                try:
                    gui.shot(el, os.path.join(SHOTS, '%s_%02d_%d.png'
                                              % (shots_tag, loops, slot)))
                except Exception:
                    pass
            continue
        # not a fresh target: get out of learn mode if possible, else break
        if click_cancel(p, el):
            empty_learn += 1
            if empty_learn > 2:
                break
            continue
        # try entering learn mode (maybe we are not in it)
        if click_learn(p, el):
            title2 = gui.win_text(el)
            if gui.find_child(el, 'TBitBtn', 'Next repetition'):
                empty_learn = 0
                continue
        break
    return clicks


def run_set(name, targets, rounds, slot_order=None):
    """targets: {slot: start_interval or {iv,reps,af}}. rounds: chain steps.

    Each round runs on a FRESH copy of the pristine collection with the carried
    scheduling state injected (+12/+16/+28 and last-review date).  Chaining in
    place corrupts a used copy (SuperMemo raises Fatal Error on the second
    launch), and the injected state is exactly what the scheduler reads.
    """
    tmap_all = None
    cur = {}
    for s, v in targets.items():
        if isinstance(v, dict):
            cur[s] = dict(iv=int(v.get('iv', 1)), reps=int(v.get('reps', 1)),
                          af=v.get('af'))
        else:
            cur[s] = dict(iv=int(v), reps=1, af=None)
    history = []
    for r in range(rounds):
        cname = '%s_R%02d' % (name, r)
        coll = rig.make_copy(cname)
        if tmap_all is None:
            tmap_all = rig.titles(coll)
        tmap = {s: tmap_all[s] for s in cur}
        seen = {}
        for s, t in tmap.items():
            if t in seen:
                raise RuntimeError('ambiguous titles %r for slots %s/%s'
                                   % (t, seen[t], s))
            seen[t] = s
        rig.prep(coll, cur)
        first = (slot_order or sorted(cur))[0]
        rig.set_default_element(coll, first)
        before = rig.read_state(coll)
        log('--- %s round %d before=%s' % (cname, r, json.dumps(rig.summary(before, cur))))
        p, el = None, None
        clicks = []
        try:
            p, el = rig.launch(coll)
            p.tag = '%s_r%d' % (cname, r)
            time.sleep(0.8)
            dismiss_dialogs(p)
            gui.focus(el)
            time.sleep(0.5)
            if not click_learn(p, el):
                log('   no Learn button!')
            done = set()
            clicks = drive_round(p, el, tmap, done, shots_tag='%s_r%d' % (cname, r))
        finally:
            if p is not None:
                rc = rig.close(p)
                log('   closed rc=%r' % (rc,))
        after = rig.read_state(coll)
        rec = dict(round=r, collection=cname,
                   before=rig.summary(before, cur),
                   after=rig.summary(after, cur), clicks=clicks)
        history.append(rec)
        log('--- %s round %d after=%s' % (cname, r, json.dumps(rec['after'])))
        for s in cur:
            if s in before['rows'] and s in after['rows']:
                if after['rows'][s]['reps'] == before['rows'][s]['reps']:
                    log('   WARN slot %d did not advance in round %d' % (s, r))
            if s in after['rows']:
                cur[s] = dict(iv=after['rows'][s]['iv'],
                              reps=after['rows'][s]['reps'],
                              af=after['rows'][s]['af'])
    json.dump(history, open(os.path.join(OUT, name + '.json'), 'w'),
              ensure_ascii=False, indent=1)
    log('WROTE %s' % os.path.join(OUT, name + '.json'))
    return history


if __name__ == '__main__':
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        cfg = json.load(fh)
    run_set(cfg['name'], {int(k): v for k, v in cfg['targets'].items()},
            cfg['rounds'], cfg.get('slot_order'))

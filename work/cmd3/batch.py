# -*- coding: utf-8 -*-
"""Batch driver: several command cases in ONE gui_lock session.

Each case = fresh copy of PRIS -> launch -> startup dialogs (No, Yes) ->
optional navigation -> command -> settle -> clean close -> snapshot.
"""
import ctypes
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    pass
from PIL import ImageGrab

OUT = os.path.join(cd3.WORK, 'batch')
os.makedirs(OUT, exist_ok=True)
LOG = open(os.path.join(OUT, 'batch.log'), 'w', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


def shot(name, h=None):
    try:
        if h is None:
            p = os.path.join(OUT, name + '.png')
            ImageGrab.grab().save(p)
        else:
            r = cd3.rect(h)
            p = os.path.join(OUT, name + '.png')
            ImageGrab.grab(bbox=(r[0], r[1], r[0] + r[2], r[1] + r[3])).save(p)
        log('  shot', p)
    except Exception as e:
        log('  shot failed', e)


def right_click(x, y):
    cd3.user32.SetCursorPos(int(x), int(y))
    time.sleep(0.2)
    cd3.user32.mouse_event(0x0008, 0, 0, 0, 0)
    time.sleep(0.1)
    cd3.user32.mouse_event(0x0010, 0, 0, 0, 0)


def popup_windows(p):
    return [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == '#32768']


def goto_element(p, elw, n, tag):
    cd3.force_foreground(elw)
    time.sleep(0.4)
    cd3.key_combo(['ctrl', 'g'], pause=2.0)
    dlg = cd3.find_window(p.pid, 'TInputDlg', timeout=8)
    if not dlg:
        log('  goto: NO TInputDlg; windows=%r' % [(cd3.cls(h), cd3.txt(h)[:30])
                                                  for h in cd3.top_windows(p.pid)])
        return False
    log('  goto dlg=%r kids=%r' % (cd3.txt(dlg),
                                   [(cd3.cls(c), cd3.rect(c)) for c in cd3.children(dlg)]))
    shot(tag + '_gotodlg', dlg)
    memo = cd3.find_child(dlg, 'TMemo')
    cd3.force_foreground(dlg)
    time.sleep(0.3)
    if memo:
        r = cd3.rect(memo)
        cd3.click_screen(r[0] + 20, r[1] + 12)
        cd3.key_combo(['ctrl', 'a'], pause=0.2)
    cd3.type_text(str(n))
    time.sleep(0.4)
    log('  memo text=%r' % (cd3.txt(memo) if memo else None))
    shot(tag + '_gotonum', dlg)
    # TInputDlg's OK is an owner-drawn TToolBar button (TMemo eats Enter)
    tb = cd3.find_child(dlg, 'TToolBar')
    if tb:
        for x in (12, 18, 40, 60):
            r = cd3.rect(tb)
            lp = ((12 & 0xFFFF) << 16) | (x & 0xFFFF)
            cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
            time.sleep(0.06)
            cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
            time.sleep(0.06)
            cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
            time.sleep(1.2)
            if not cd3.find_window(p.pid, 'TInputDlg', timeout=1):
                log('  goto accepted via toolbar x=%d' % x)
                break
            log('  toolbar x=%d did not accept' % x)
    time.sleep(1.0)
    log('  after goto: elw=%r' % (cd3.txt(elw)[:80] if elw else None))
    return True


def dismiss_all(p, tag):
    cd3.settle(p.pid, log=log, tag=tag)


def open_coll(name):
    coll = cd3.fresh_copy(name, r'C:\sm19probe\PRIS')
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    log('  launched pid=%d coll=%s' % (p.pid, coll))
    time.sleep(8)
    dismiss_all(p, name)
    time.sleep(1)
    els = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    elw = max(els, key=lambda h: cd3.rect(h)[2] * cd3.rect(h)[3]) if els else None
    log('  elw title=%r rect=%r' % (cd3.txt(elw)[:80] if elw else None,
                                    cd3.rect(elw) if elw else None))
    return coll, p, elw


def finish(name, coll, p, elw):
    dismiss_all(p, name + '_pre_close')
    rc = cd3.close_clean(p, elw, log=log)
    log('  close rc=%r' % rc)
    dst, idx = cd3.snapshot(coll, name + '_after')
    log('  snapshot %s files=%d' % (dst, len(idx)))
    import json
    st = cd3.state(coll)
    with open(os.path.join(cd3.SNAP, name + '_state.json'), 'w', encoding='utf-8') as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    return rc


def case(name, action):
    log('=== CASE %s ===' % name)
    coll, p, elw = open_coll(name)
    if elw is None:
        log('  NO ELEMENT WINDOW')
        if p.poll() is None:
            p.kill()
        return
    shot(name + '_before')
    try:
        action(p, coll, elw, name)
    except Exception as e:
        log('  ACTION ERROR %r' % (e,))
    finish(name, coll, p, elw)


# ------------------------------------------------------------------ actions --
def act_goto(p, coll, elw, tag):
    goto_element(p, elw, 4, tag)
    shot(tag + '_after')


def act_rem_item(p, coll, elw, tag):
    goto_element(p, elw, 4, tag)
    shot(tag + '_at_item')
    cd3.force_foreground(elw)
    time.sleep(0.5)
    cd3.key_combo(['ctrl', 'm'], pause=2.5)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:50]) for h in cd3.top_windows(p.pid)])
    dismiss_all(p, tag)
    shot(tag + '_after')


def act_rem_menu(p, coll, elw, tag):
    """Remember via ElementMenu popup (right-click on window background)."""
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    right_click(r[0] + r[2] - 60, r[1] + r[3] - 120)
    time.sleep(1.2)
    pops = popup_windows(p)
    log('  popup=%r' % [(cd3.rect(h)) for h in pops])
    shot(tag + '_popup')
    cd3.key_press(cd3.VK['down'], 0.4)
    cd3.key_press(cd3.VK['right'], 1.2)
    pops = popup_windows(p)
    log('  popup2=%r' % [(cd3.rect(h)) for h in pops])
    shot(tag + '_popup2')
    for _ in range(6):
        cd3.key_press(cd3.VK['down'], 0.25)
    shot(tag + '_popup3')
    cd3.key_press(cd3.VK['enter'], 2.5)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:50]) for h in cd3.top_windows(p.pid)])
    dismiss_all(p, tag)
    shot(tag + '_after')


def act_resched(p, coll, elw, tag, value='10'):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    cd3.key_combo(['ctrl', 'j'], pause=2.5)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:50]) for h in cd3.top_windows(p.pid)])
    dlgs = [h for h in cd3.top_windows(p.pid)
            if cd3.cls(h) in ('TGetIntervalDlg', 'TMsgDialog', 'TInputDlg', 'TDialog')]
    if dlgs:
        d = dlgs[0]
        kids = cd3.children(d)
        log('  dlg %s %r kids=%r' % (cd3.cls(d), cd3.txt(d)[:80],
                                      [(cd3.cls(c), cd3.txt(c)[:40], cd3.rect(c)) for c in kids]))
        shot(tag + '_resdlg', d)
        edits = [c for c in kids if cd3.cls(c) == 'TEdit']
        edits.sort(key=lambda c: cd3.rect(c)[1])
        log('  edits=%r' % [(cd3.rect(c), cd3.txt(c)) for c in edits])
        cd3.force_foreground(d)
        time.sleep(0.4)
        if edits:
            r = cd3.rect(edits[0])
            cd3.click_screen(r[0] + 30, r[1] + 10)
            cd3.key_combo(['ctrl', 'a'], pause=0.2)
            cd3.type_text(value)
            log('  typed interval=%r' % value)
            time.sleep(0.4)
        shot(tag + '_resdlg_typed', d)
        cd3.key_press(cd3.VK['enter'], 2.5)
        log('  after enter windows=%r' % [(cd3.cls(h), cd3.txt(h)[:50])
                                          for h in cd3.top_windows(p.pid)])
    else:
        log('  NO DIALOG after ctrl+j')
    dismiss_all(p, tag)
    shot(tag + '_after')


def act_resched_item(p, coll, elw, tag):
    goto_element(p, elw, 4, tag)
    act_resched(p, coll, elw, tag)


def act_queue(p, coll, elw, tag):
    """Queue extract via ComponentMenu: right-click on text -> Down,Right,Down,Down,Enter."""
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    tx, ty = r[0] + 200, r[1] + 120
    cd3.click_screen(tx, ty, pause=0.4)
    right_click(tx, ty)
    time.sleep(1.2)
    pops = popup_windows(p)
    log('  popup=%r' % [cd3.rect(h) for h in pops])
    shot(tag + '_popup')
    cd3.key_press(cd3.VK['down'], 0.4)
    cd3.key_press(cd3.VK['right'], 1.2)
    pops = popup_windows(p)
    log('  popup2=%r' % [cd3.rect(h) for h in pops])
    shot(tag + '_popup2')
    cd3.key_press(cd3.VK['down'], 0.3)
    cd3.key_press(cd3.VK['down'], 0.3)
    shot(tag + '_popup3')
    cd3.key_press(cd3.VK['enter'], 3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
    dismiss_all(p, tag)
    shot(tag + '_after')


def act_remx(p, coll, elw, tag):
    """Remember extract = select all text in the component, then Alt+X."""
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    cd3.click_screen(r[0] + 200, r[1] + 120, pause=0.4)
    cd3.key_combo(['ctrl', 'a'], pause=0.6)
    shot(tag + '_selected')
    cd3.key_combo(['alt', 'x'], pause=3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
    dismiss_all(p, tag)
    shot(tag + '_after')


def act_schx(p, coll, elw, tag):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    cd3.click_screen(r[0] + 200, r[1] + 120, pause=0.4)
    cd3.key_combo(['ctrl', 'a'], pause=0.6)
    cd3.key_combo(['shift', 'alt', 'x'], pause=3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
    dlgs = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TGetIntervalDlg']
    if dlgs:
        d = dlgs[0]
        log('  sched dlg kids=%r' % [(cd3.cls(c), cd3.txt(c)[:30], cd3.rect(c))
                                     for c in cd3.children(d)])
        shot(tag + '_schdlg', d)
        edits = [c for c in cd3.children(d) if cd3.cls(c) == 'TEdit']
        edits.sort(key=lambda c: cd3.rect(c)[1])
        cd3.force_foreground(d)
        if edits:
            r2 = cd3.rect(edits[0])
            cd3.click_screen(r2[0] + 30, r2[1] + 10)
            cd3.key_combo(['ctrl', 'a'], pause=0.2)
            cd3.type_text('7')
        cd3.key_press(cd3.VK['enter'], 2.5)
    dismiss_all(p, tag)
    shot(tag + '_after')


CASES = [
    ('T_BASE_Q', lambda p, coll, elw, tag: None),
    ('T_G4', act_goto),
    ('T_REM_I', act_rem_item),
    ('T_RES_T', act_resched),
    ('T_RES_I', act_resched_item),
    ('T_QEX', act_queue),
    ('T_REM_MENU', act_rem_menu),
    ('T_REMX', act_remx),
    ('T_SCHX', act_schx),
]

only = set(sys.argv[1:])
cd3.lock('acquire', purpose='command matrix')
try:
    for name, fn in CASES:
        if only and name not in only:
            continue
        try:
            case(name, fn)
        except Exception as e:
            log('CASE %s FAILED: %r' % (name, e))
finally:
    cd3.lock('release')
    LOG.close()

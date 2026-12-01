# -*- coding: utf-8 -*-
"""Batch 2: fix Reschedule (click OK), Queue extract WITH selection, Schedule extract via
menu, and re-apply Remember on an already-"remembered" element to learn the direction."""
import ctypes
import json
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

OUT = os.path.join(cd3.WORK, 'batch2')
os.makedirs(OUT, exist_ok=True)
LOG = open(os.path.join(OUT, 'batch2.log'), 'a', encoding='utf-8')


def log(*a):
    s = ' '.join(str(x) for x in a)
    print(s)
    LOG.write(s + '\n')
    LOG.flush()


def shot(name, h=None):
    try:
        p = os.path.join(OUT, name + '.png')
        if h is None:
            ImageGrab.grab().save(p)
        else:
            r = cd3.rect(h)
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


def popups(p):
    return [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == '#32768']


def goto_element(p, elw, n, tag):
    cd3.force_foreground(elw)
    time.sleep(0.4)
    cd3.key_combo(['ctrl', 'g'], pause=2.0)
    dlg = cd3.find_window(p.pid, 'TInputDlg', timeout=8)
    if not dlg:
        log('  goto: NO TInputDlg')
        return False
    memo = cd3.find_child(dlg, 'TMemo')
    cd3.force_foreground(dlg)
    time.sleep(0.3)
    if memo:
        r = cd3.rect(memo)
        cd3.click_screen(r[0] + 20, r[1] + 12)
        cd3.key_combo(['ctrl', 'a'], pause=0.2)
    cd3.type_text(str(n))
    time.sleep(0.3)
    tb = cd3.find_child(dlg, 'TToolBar')
    if tb:
        r = cd3.rect(tb)
        lp = ((12 & 0xFFFF) << 16) | (12 & 0xFFFF)
        cd3.user32.PostMessageW(tb, 0x0200, 0, lp)
        time.sleep(0.06)
        cd3.user32.PostMessageW(tb, 0x0201, 1, lp)
        time.sleep(0.06)
        cd3.user32.PostMessageW(tb, 0x0202, 0, lp)
        time.sleep(1.5)
    log('  after goto: elw=%r' % (cd3.txt(elw)[:80] if elw else None))
    return True


def find_btn(h, cap):
    for c in cd3.children(h):
        if cd3.cls(c) in ('TBitBtn', 'TButton') and cd3.txt(c).replace('&', '') == cap:
            return c
    return None


def handle_interval_dlg(p, tag, value):
    dlg = cd3.find_window(p.pid, 'TGetIntervalDlg', timeout=6)
    if not dlg:
        log('  no TGetIntervalDlg; windows=%r' % [(cd3.cls(h), cd3.txt(h)[:40])
                                                  for h in cd3.top_windows(p.pid)])
        return False
    kids = cd3.children(dlg)
    log('  interval dlg %r kids=%r' % (cd3.txt(dlg),
                                        [(cd3.cls(c), cd3.txt(c)[:20], cd3.rect(c)) for c in kids]))
    shot(tag + '_interval', dlg)
    edits = [c for c in kids if cd3.cls(c) == 'TEdit']
    edits.sort(key=lambda c: cd3.rect(c)[1])
    cd3.force_foreground(dlg)
    time.sleep(0.3)
    if edits and value:
        r = cd3.rect(edits[0])
        cd3.click_screen(r[0] + 30, r[1] + 10)
        cd3.key_combo(['ctrl', 'a'], pause=0.2)
        cd3.type_text(str(value))
        time.sleep(0.3)
        log('  edits now=%r' % [cd3.txt(c) for c in edits])
        shot(tag + '_interval_typed', dlg)
    ok = find_btn(dlg, 'OK')
    log('  OK btn=%r' % (ok,))
    if ok:
        cd3.user32.PostMessageW(ok, 0x00F5, 0, 0)   # BM_CLICK
        time.sleep(1.5)
    else:
        cd3.key_press(cd3.VK['enter'], 1.5)
    still = cd3.find_window(p.pid, 'TGetIntervalDlg', timeout=1)
    log('  dialog after OK: %r' % still)
    return True


def open_coll(name, src):
    coll = cd3.fresh_copy(name, src)
    p = subprocess.Popen([cd3.SM19, coll], cwd=r'C:\supermemo')
    log('  launched pid=%d coll=%s src=%s' % (p.pid, coll, src))
    time.sleep(8)
    cd3.settle(p.pid, log=log, tag=name)
    time.sleep(1)
    els = [h for h in cd3.top_windows(p.pid) if cd3.cls(h) == 'TElWind']
    elw = max(els, key=lambda h: cd3.rect(h)[2] * cd3.rect(h)[3]) if els else None
    log('  elw=%r' % (cd3.txt(elw)[:80] if elw else None))
    return coll, p, elw


def finish(name, coll, p, elw):
    cd3.settle(p.pid, log=log, tag=name + '_pre')
    rc = cd3.close_clean(p, elw, log=log)
    log('  close rc=%r' % rc)
    dst, idx = cd3.snapshot(coll, name + '_after')
    st = cd3.state(coll)
    with open(os.path.join(cd3.SNAP, name + '_state.json'), 'w', encoding='utf-8') as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    log('  snapshot files=%d' % len(idx))


def case(name, src, action):
    log('=== CASE %s (src=%s) %s ===' % (name, src, time.strftime('%H:%M:%S')))
    coll, p, elw = open_coll(name, src)
    if elw is None:
        if p.poll() is None:
            p.kill()
        return
    shot(name + '_before')
    try:
        action(p, coll, elw, name)
    except Exception as e:
        log('  ACTION ERROR %r' % (e,))
    finish(name, coll, p, elw)


def act_restopic(p, coll, elw, tag):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    cd3.key_combo(['ctrl', 'j'], pause=2.5)
    handle_interval_dlg(p, tag, 10)
    cd3.settle(p.pid, log=log, tag=tag)
    shot(tag + '_after')


def act_resitem(p, coll, elw, tag):
    goto_element(p, elw, 4, tag)
    cd3.force_foreground(elw)
    time.sleep(0.5)
    cd3.key_combo(['ctrl', 'j'], pause=2.5)
    handle_interval_dlg(p, tag, 10)
    cd3.settle(p.pid, log=log, tag=tag)
    shot(tag + '_after')


def act_remember_again(p, coll, elw, tag):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    log('  before: elw=%r' % cd3.txt(elw)[:80])
    cd3.key_combo(['ctrl', 'm'], pause=3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:50]) for h in cd3.top_windows(p.pid)])
    cd3.settle(p.pid, log=log, tag=tag)
    shot(tag + '_after')


def act_qex_sel(p, coll, elw, tag):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    tx, ty = r[0] + 200, r[1] + 120
    cd3.click_screen(tx, ty, pause=0.4)
    cd3.key_combo(['ctrl', 'a'], pause=0.7)
    shot(tag + '_selected')
    right_click(tx, ty)
    time.sleep(1.2)
    shot(tag + '_popup')
    cd3.key_press(cd3.VK['down'], 0.4)
    cd3.key_press(cd3.VK['right'], 1.2)
    cd3.key_press(cd3.VK['down'], 0.3)
    cd3.key_press(cd3.VK['down'], 0.3)
    shot(tag + '_popup3')
    cd3.key_press(cd3.VK['enter'], 3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
    cd3.settle(p.pid, log=log, tag=tag)
    shot(tag + '_after')


def act_schx_menu(p, coll, elw, tag):
    cd3.force_foreground(elw)
    time.sleep(0.5)
    r = cd3.rect(elw)
    tx, ty = r[0] + 200, r[1] + 120
    cd3.click_screen(tx, ty, pause=0.4)
    cd3.key_combo(['ctrl', 'a'], pause=0.7)
    right_click(tx, ty)
    time.sleep(1.2)
    cd3.key_press(cd3.VK['down'], 0.4)
    cd3.key_press(cd3.VK['right'], 1.2)
    cd3.key_press(cd3.VK['down'], 0.3)     # Schedule extract
    shot(tag + '_popup2')
    cd3.key_press(cd3.VK['enter'], 3.0)
    log('  post windows=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
    handle_interval_dlg(p, tag, 7)
    cd3.settle(p.pid, log=log, tag=tag)
    shot(tag + '_after')


CASES = [
    ('T_REM2_T', r'C:\sm19probe\T_CMD_REM_T', act_remember_again),
    ('T_RES_T2', r'C:\sm19probe\PRIS', act_restopic),
    ('T_RES_I2', r'C:\sm19probe\PRIS', act_resitem),
    ('T_QEX2', r'C:\sm19probe\PRIS', act_qex_sel),
    ('T_SCHX2', r'C:\sm19probe\PRIS', act_schx_menu),
]

only = set(sys.argv[1:])
cd3.lock('acquire', purpose='command matrix 2')
try:
    for name, src, fn in CASES:
        if only and name not in only:
            continue
        try:
            case(name, src, fn)
        except Exception as e:
            log('CASE %s FAILED: %r' % (name, e))
finally:
    cd3.lock('release')
    LOG.close()

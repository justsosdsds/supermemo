# -*- coding: utf-8 -*-
"""Done / Forget behaviour on a Topic, plus post-Done reactivation.

Phases
  D1  Ctrl+Shift+Enter (Done) on slot 7  -> read the full state
  D2  relaunch that copy: is the element learnable again (Learn queue)?
  D3  menu Learning : Remember on a Done element -> read the state
  F1  menu Learning : Forget on a fresh Topic -> read the state
"""
import ctypes
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rig  # noqa: E402
import gui  # noqa: E402

SHOTS = os.path.join(HERE, 'shots')
OUT = os.path.join(HERE, 'out')
user32 = gui.user32
user32.SendMessageW.restype = ctypes.c_ssize_t
user32.SendMessageW.argtypes = [ctypes.c_void_p, ctypes.c_uint,
                                ctypes.c_void_p, ctypes.c_void_p]

STANDARD = {'TElWind', 'TStatBar', 'TContents', 'TApplication',
            'Internet Explorer_Hidden', 'TCustomHintWindow', 'THintWindow',
            'SysShadow', '#32768'}
# selectable items inside the Exercise menu (separators skipped by Windows)
LEARN_ITEMS = ['execute-repetition', 'reschedule', 'later-today', 'add-to-drill',
               'add-to-subset', 'remember', 'forget', 'dismiss', 'done',
               'undo-repetition', 'learn-branch', 'postpone-branch',
               'locate-extracts', 'statistics']


def log(*a):
    rig.log(*a)


def post_vk(h, vk):
    user32.PostMessageW(h, 0x0100, vk, 0)
    time.sleep(0.08)
    user32.PostMessageW(h, 0x0101, vk, 0)
    time.sleep(0.18)


def dismiss(p, yes=True):
    n = 0
    for _ in range(5):
        ws = [(h, cl, tx) for h, cl, tx in gui.windows(p.pid) if cl not in STANDARD]
        if not ws:
            break
        for h, cl, tx in ws:
            log('   dialog %s %r' % (cl, tx[:80]))
            try:
                gui.shot(h, os.path.join(SHOTS, 'done_%s_%d.png' % (cl, n)))
            except Exception:
                pass
            if cl == 'TGetIntervalDlg':
                b = gui.find_child(h, 'TBitBtn', 'Cancel')
            else:
                b = gui.find_child(h, 'TBitBtn', 'Yes') or gui.find_child(h, 'TBitBtn', 'OK')
            if b:
                gui.click_child(b[0])
            else:
                bar = gui.find_child(h, 'TToolBar')
                if bar:
                    gui.click_child(bar[0], 18, 15)
                else:
                    gui.ensure_foreground(h)
                    gui.real_key_combo(['esc'])
            time.sleep(0.7)
            n += 1
    return n


def menu_learning(p, el, index, tag):
    lp = ((20 & 0xFFFF) << 16) | (1200 & 0xFFFF)
    user32.PostMessageW(el, 0x0204, 2, lp)
    time.sleep(0.12)
    user32.PostMessageW(el, 0x0205, 0, lp)
    time.sleep(1.0)
    pop = None
    for h, cl, tx in gui.windows(None, only_visible=True):
        if cl == '#32768':
            pop = h
    if not pop:
        log('   no popup for %s' % tag)
        return False
    post_vk(pop, 0x28)   # Learning
    post_vk(pop, 0x27)   # open submenu
    time.sleep(0.5)
    for _ in range(index):
        post_vk(pop, 0x28)
    time.sleep(0.2)
    post_vk(pop, 0x0D)
    time.sleep(1.6)
    dismiss(p)
    gui.focus(el)
    time.sleep(0.4)
    return True


def state_of(coll, slots):
    st = rig.read_state(coll)
    return dict(rows=rig.summary(st, slots), n_hist=st['n_hist'],
                hist=st['hist'])


def show(tag, coll, slots):
    st = rig.read_state(coll)
    log('%s: %s' % (tag, json.dumps(rig.summary(st, slots))))
    return st


def main():
    gui.lock('acquire', owner=rig.OWNER, purpose='topic done/forget')
    results = {}
    try:
        # ---------------- D1: Done ----------------
        log('===== D1 Done =====')
        coll = rig.make_copy('TIV_DONE1')
        rig.prep(coll, {7: 1, 9: 4})
        rig.set_default_element(coll, 7)
        before = rig.read_state(coll)
        log('D1 before: %s' % json.dumps(rig.summary(before, {7, 9})))
        p, el = rig.launch(coll)
        try:
            time.sleep(0.8)
            dismiss(p)
            gui.focus(el)
            time.sleep(0.4)
            gui.ensure_foreground(el)
            gui.real_key_combo(['ctrl', 'shift', 'enter'])
            time.sleep(1.5)
            n = dismiss(p, yes=True)
            log('D1 dialogs dismissed: %d' % n)
        finally:
            rc = rig.close(p)
            log('D1 closed %r' % (rc,))
        d1 = show('D1 after', coll, {7, 9})
        results['D1'] = d1['rows']
        results['D1_hist'] = [r for r in d1['hist'][before['n_hist']:]]

        # ---------------- D2: is it learnable again? ----------------
        log('===== D2 relaunch after Done =====')
        d2 = None
        p, el = None, None
        try:
            p, el = rig.launch(coll)
            time.sleep(0.8)
            dismiss(p)
            gui.focus(el)
            time.sleep(0.4)
            log('D2 window title: %r' % gui.win_text(el))
            lb = gui.find_child(el, 'TBitBtn', 'Learn')
            if lb:
                gui.click_child(lb[0])
                time.sleep(1.6)
                dismiss(p)
                gui.focus(el)
                time.sleep(0.3)
                t = gui.win_text(el)
                nb = gui.find_child(el, 'TBitBtn', 'Next repetition')
                log('D2 after Learn: title=%r next_rep=%s' % (t[:70], bool(nb)))
                d2 = dict(title=t, next_rep=bool(nb))
                if nb:
                    gui.click_child(nb[0])
                    time.sleep(1.6)
                    dismiss(p)
            else:
                d2 = dict(title=gui.win_text(el), learn_button=False)
        finally:
            if p is not None:
                log('D2 closed %r' % (rig.close(p),))
        d2st = show('D2 state after attempt', coll, {7, 9})
        results['D2'] = dict(attempt=d2, rows=d2st['rows'])
        results['D2_hist'] = [r for r in d2st['hist'][before['n_hist']:]]

        # ---------------- D3: menu Remember ----------------
        log('===== D3 menu Remember =====')
        p, el = None, None
        try:
            p, el = rig.launch(coll)
            time.sleep(0.8)
            dismiss(p)
            gui.focus(el)
            time.sleep(0.4)
            ok = menu_learning(p, el, LEARN_ITEMS.index('remember'), 'remember')
            log('D3 remember invoked=%s title=%r' % (ok, gui.win_text(el)[:60]))
        finally:
            if p is not None:
                log('D3 closed %r' % (rig.close(p),))
        d3 = show('D3 state after Remember', coll, {7, 9})
        results['D3'] = d3['rows']
        results['D3_hist'] = [r for r in d3['hist'][before['n_hist']:]]

        # ---------------- F1: menu Forget on a fresh topic ----------------
        log('===== F1 menu Forget =====')
        coll2 = rig.make_copy('TIV_FORGET1')
        rig.prep(coll2, {7: 1, 9: 4})
        rig.set_default_element(coll2, 7)
        f0 = rig.read_state(coll2)
        log('F1 before: %s' % json.dumps(rig.summary(f0, {7, 9})))
        p, el = None, None
        try:
            p, el = rig.launch(coll2)
            time.sleep(0.8)
            dismiss(p)
            gui.focus(el)
            time.sleep(0.4)
            ok = menu_learning(p, el, LEARN_ITEMS.index('forget'), 'forget')
            log('F1 forget invoked=%s title=%r' % (ok, gui.win_text(el)[:60]))
        finally:
            if p is not None:
                log('F1 closed %r' % (rig.close(p),))
        f1 = show('F1 state after Forget', coll2, {7, 9})
        results['F1'] = f1['rows']
        results['F1_hist'] = [r for r in f1['hist'][f0['n_hist']:]]
        json.dump(results, open(os.path.join(OUT, 'done_forget.json'), 'w'),
                  ensure_ascii=False, indent=1)
        log('WROTE out/done_forget.json')
    finally:
        gui.lock('release', owner=rig.OWNER)


if __name__ == '__main__':
    main()

# -*- coding: utf-8 -*-
"""Probe 6: in-session chain.
  * read the exact current interval from the Reschedule dialog (WM_GETTEXT)
  * execute a repetition via the right-click menu: Learning -> Execute repetition
  * repeat N times in ONE session and record every step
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
user32 = gui.user32
user32.SendMessageW.restype = ctypes.c_ssize_t
user32.SendMessageW.argtypes = [ctypes.c_void_p, ctypes.c_uint,
                                ctypes.c_void_p, ctypes.c_void_p]

WM_GETTEXT = 0x000D
STANDARD = {'TElWind', 'TStatBar', 'TContents', 'TApplication',
            'Internet Explorer_Hidden', 'TCustomHintWindow', 'THintWindow',
            'SysShadow', '#32768'}


def send_gettext(hwnd, size=512):
    buf = ctypes.create_unicode_buffer(size)
    user32.SendMessageW(hwnd, WM_GETTEXT, size, ctypes.byref(buf))
    return buf.value


def read_interval(p, el, keep_dialog=False):
    """Open Reschedule dialog (Ctrl+J), read IntervalEdit text, cancel."""
    gui.ensure_foreground(el)
    gui.real_key_combo(['ctrl', 'j'])
    time.sleep(1.1)
    dlg = None
    for h, cl, tx in gui.windows(p.pid):
        if cl == 'TGetIntervalDlg':
            dlg = h
    if not dlg:
        return None
    vals = {}
    for c, cc, ct, cr in gui.children(dlg):
        if cc == 'TEdit':
            t = send_gettext(c)
            if t:
                vals[t] = vals.get(t, 0) + 1
    edits = []
    for c, cc, ct, cr in gui.children(dlg):
        if cc == 'TEdit':
            edits.append(send_gettext(c))
    if not keep_dialog:
        cb = gui.find_child(dlg, 'TBitBtn', 'Cancel')
        if cb:
            gui.click_child(cb[0])
        else:
            user32.PostMessageW(dlg, 0x0010, 0, 0)
        time.sleep(0.7)
    return edits


def post_vk(h, vk):
    user32.PostMessageW(h, 0x0100, vk, 0)
    time.sleep(0.08)
    user32.PostMessageW(h, 0x0101, vk, 0)
    time.sleep(0.15)


def open_menu(el):
    lp = ((20 & 0xFFFF) << 16) | (1200 & 0xFFFF)
    user32.PostMessageW(el, 0x0204, 2, lp)   # WM_RBUTTONDOWN
    time.sleep(0.12)
    user32.PostMessageW(el, 0x0205, 0, lp)   # WM_RBUTTONUP
    time.sleep(1.0)
    for h, cl, tx in gui.windows(None, only_visible=True):
        if cl == '#32768':
            return h
    return None


def dismiss_dialogs(p, seq):
    n = 0
    for _ in range(4):
        ws = [(h, cl, tx) for h, cl, tx in gui.windows(p.pid) if cl not in STANDARD]
        if not ws:
            break
        for h, cl, tx in ws:
            seq[0] += 1
            try:
                gui.shot(h, os.path.join(SHOTS, 'p6_dlg_%02d_%s.png' % (seq[0], cl)))
            except Exception:
                pass
            print('   dialog %s %r' % (cl, tx[:70]))
            if cl == 'TGetIntervalDlg':
                b = gui.find_child(h, 'TBitBtn', 'Cancel')
                if b:
                    gui.click_child(b[0])
                else:
                    gui.ensure_foreground(h)
                    gui.real_key_combo(['esc'])
                time.sleep(0.6)
                n += 1
                continue
            b = gui.find_child(h, 'TBitBtn', 'OK')
            if b:
                gui.click_child(b[0])
            else:
                b = gui.find_child(h, 'TBitBtn', 'Cancel')
                if b:
                    gui.click_child(b[0])
                else:
                    gui.ensure_foreground(h)
                    gui.real_key_combo(['esc'])
            time.sleep(0.6)
            n += 1
    return n


def execute_repetition(p, el, seq):
    """Right-click menu -> Learning -> Execute repetition."""
    pop = open_menu(el)
    if not pop:
        print('   NO POPUP')
        return False
    print('   popup hwnd=0x%x' % pop)
    post_vk(pop, 0x28)          # VK_DOWN -> first item ('Learning')
    time.sleep(0.3)
    post_vk(pop, 0x27)          # VK_RIGHT -> open submenu (highlights item 0)
    time.sleep(0.5)
    post_vk(pop, 0x0D)          # VK_RETURN -> activate 'Execute repetition'
    time.sleep(1.5)
    dismiss_dialogs(p, seq)
    gui.focus(el)
    time.sleep(0.4)
    return True


def main():
    name = 'TIV_PROBE6'
    nsteps = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe6')
    p = None
    before = None
    steps = []
    seq = [0]
    try:
        coll = rig.make_copy(name)
        rig.prep(coll, {7: 1})
        rig.set_default_element(coll, 7)
        before = rig.read_state(coll)
        p, el = rig.launch(coll)
        time.sleep(1.0)
        gui.SCREEN_PREFIX = os.path.join(SHOTS, name)
        gui.settle(p, seconds=8, quiet=2.0)
        gui.focus(el)
        time.sleep(0.5)
        print('t0 interval dialog:', read_interval(p, el))
        for i in range(nsteps):
            ok = execute_repetition(p, el, seq)
            iv = read_interval(p, el)
            txt = gui.win_text(el)
            print('step %d ok=%s title=%r dialog=%r' % (i, ok, txt[:50], iv))
            steps.append(dict(step=i, ok=ok, title=txt, dialog=iv))
            try:
                gui.shot(el, os.path.join(SHOTS, '%s_step%d.png' % (name, i)))
            except Exception:
                pass
        print('final interval dialog:', read_interval(p, el))
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('BEFORE', json.dumps(rig.summary(before, {7}), ensure_ascii=False))
    print('AFTER ', json.dumps(rig.summary(after, {7}), ensure_ascii=False))
    json.dump(steps, open(os.path.join(HERE, 'out', name + '.json'), 'w'), indent=1)
    print('NEW HIST:')
    for r in after['hist'][before['n_hist']:]:
        print('  ', r['elem'], 'rep', r['rep'], 'actual', r['actual'],
              'grade', r['grade'], 'tail', r['tail'])


if __name__ == '__main__':
    main()

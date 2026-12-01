# -*- coding: utf-8 -*-
"""Probe 5: open the ElementMenu popup, enumerate its menu-tree ids, find
'Learning : Execute repetition' (position 0 of the Learning submenu) and invoke
it through WM_COMMAND.  Also read dialog edit text cross-process with
SendMessage(WM_GETTEXT) so we can see the current interval in-session."""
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
WM_COMMAND = 0x0111
WM_CONTEXTMENU = 0x007B
WM_KEYDOWN = 0x0100
WM_KEYUP = 0x0101


def send_gettext(hwnd, size=512):
    buf = ctypes.create_unicode_buffer(size)
    n = user32.SendMessageW(hwnd, WM_GETTEXT, size, ctypes.byref(buf))
    return buf.value


def windows_all():
    return gui.windows(None, only_visible=True)


def menu_tree_ids(hm, depth=0, maxdepth=3):
    out = []
    n = user32.GetMenuItemCount(hm)
    for i in range(n):
        mid = user32.GetMenuItemID(hm, i)
        sub = user32.GetSubMenu(hm, i)
        out.append(dict(pos=i, id=mid, sub=bool(sub), depth=depth))
        if sub and depth < maxdepth:
            out.extend(menu_tree_ids(sub, depth + 1, maxdepth))
    return out


def dump_menu(h, tag):
    hm = user32.GetMenu(h)
    print('[%s] menu hwnd=0x%x hm=0x%x count=%s' %
          (tag, h, hm or 0, user32.GetMenuItemCount(hm) if hm else None))
    if not hm:
        return None, None
    tree = menu_tree_ids(hm)
    for it in tree:
        print('   ' + '  ' * it['depth'] + 'pos=%d id=%s sub=%s'
              % (it['pos'], it['id'], it['sub']))
    # Learning submenu = first top-level item with a submenu
    n = user32.GetMenuItemCount(hm)
    for i in range(n):
        sub = user32.GetSubMenu(hm, i)
        if sub:
            items = []
            for k in range(user32.GetMenuItemCount(sub)):
                items.append((k, user32.GetMenuItemID(sub, k)))
            return hm, (i, items)
    return hm, None


def open_popup(p, el, mode):
    if mode == 'context':
        user32.PostMessageW(el, WM_CONTEXTMENU, el, 0)
    elif mode == 'rclick_toolbar':
        lp = ((20 & 0xFFFF) << 16) | (1200 & 0xFFFF)
        user32.PostMessageW(el, 0x0204, 2, lp)   # WM_RBUTTONDOWN
        time.sleep(0.1)
        user32.PostMessageW(el, 0x0205, 0, lp)   # WM_RBUTTONUP
    elif mode == 'rclick_doc':
        kids = [c for c in gui.children(el)]
        target = None
        for c, cc, ct, cr in kids:
            if cc in ('Shell DocObject View', 'Internet Explorer_Server'):
                target = c
        if target:
            w = gui.rect_of(target)
            lp = ((40 & 0xFFFF) << 16) | (40 & 0xFFFF)
            user32.PostMessageW(target, 0x0204, 2, lp)
            time.sleep(0.1)
            user32.PostMessageW(target, 0x0205, 0, lp)
    time.sleep(1.2)


def find_popup_menu():
    for h, cl, tx in windows_all():
        if cl == '#32768':
            return h
    return None


def read_interval_dialog(p, el, chord=('ctrl', 'j')):
    """Open the Reschedule dialog with a chord, read IntervalEdit via WM_GETTEXT."""
    gui.ensure_foreground(el)
    gui.real_key_combo(list(chord))
    time.sleep(1.2)
    dlg = None
    for h, cl, tx in gui.windows(p.pid):
        if cl == 'TGetIntervalDlg':
            dlg = h
    if not dlg:
        return None
    vals = []
    for c, cc, ct, cr in gui.children(dlg):
        if cc == 'TEdit':
            vals.append(send_gettext(c))
    print('   dialog %r edits=%r' % (gui.win_text(dlg), vals))
    # cancel
    cb = gui.find_child(dlg, 'TBitBtn', 'Cancel')
    if cb:
        gui.click_child(cb[0])
    else:
        user32.PostMessageW(dlg, 0x0010, 0, 0)
    time.sleep(0.8)
    return vals


def main():
    name = 'TIV_PROBE5'
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval probe5')
    p = None
    before = None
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
        print('initial interval dialog read:')
        print('  ->', read_interval_dialog(p, el))
        for mode in ('context', 'rclick_toolbar', 'rclick_doc'):
            print('=== popup mode %s ===' % mode)
            open_popup(p, el, mode)
            pop = find_popup_menu()
            print('  popup hwnd=%r' % pop)
            if pop:
                hm, learn = dump_menu(pop, mode)
                if learn:
                    pos, items = learn
                    print('  learning submenu top-level pos=%d items=%r' % (pos, items))
                try:
                    gui.shot(pop, os.path.join(SHOTS, 'probe5_popup_%s.png' % mode))
                except Exception as exc:
                    print('  shot failed', exc)
                user32.PostMessageW(pop, WM_KEYDOWN, 0x1B, 0)
                user32.PostMessageW(pop, WM_KEYUP, 0x1B, 0)
                time.sleep(0.8)
                break
    finally:
        if p is not None:
            print('CLOSED', rig.close(p))
        gui.lock('release', owner=rig.OWNER)
    after = rig.read_state(coll)
    print('BEFORE', json.dumps(rig.summary(before, {7}), ensure_ascii=False))
    print('AFTER ', json.dumps(rig.summary(after, {7}), ensure_ascii=False))


if __name__ == '__main__':
    main()

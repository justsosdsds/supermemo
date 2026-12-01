# -*- coding: utf-8 -*-
"""One experiment: fresh copy -> launch original -> [navigate] -> command -> clean close -> snapshot.

usage:
  run.py BASE      --cmd none
  run.py REM_T     --cmd remember   --nav row1
  run.py RES_T     --cmd reschedule --nav row1 [--value 10] [--dlg-key enter]
  run.py QEX       --cmd queue      --nav row1
Options: --src (default C:\\sm19probe\\PRIS) --value N --nav rowN|none
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cd3


class Tee(object):
    def __init__(self, path):
        self.f = open(path, 'w', encoding='utf-8')

    def __call__(self, *a):
        s = ' '.join(str(x) for x in a)
        print(s)
        self.f.write(s + '\n')
        self.f.flush()


def main():
    args = sys.argv[1:]
    name = args[0]
    opt = {}
    i = 1
    while i < len(args):
        if args[i].startswith('--'):
            k = args[i][2:]
            if i + 1 < len(args) and not args[i + 1].startswith('--'):
                opt[k] = args[i + 1]
                i += 2
            else:
                opt[k] = True
                i += 1
        else:
            i += 1
    src = opt.get('src', r'C:\sm19probe\PRIS')
    cmd = opt.get('cmd', 'none')
    nav = opt.get('nav', 'row1')
    plan = opt.get('dlgplan', '0')
    cd3.DLG_PLAN = [int(x) for x in str(plan).split(',')]
    cd3.DLG_SEEN = 0
    os.makedirs(os.path.join(cd3.WORK, 'logs'), exist_ok=True)
    log = Tee(os.path.join(cd3.WORK, 'logs', name + '.log'))
    log('=== %s cmd=%s nav=%s src=%s %s ===' % (name, cmd, nav, src,
                                                time.strftime('%Y-%m-%d %H:%M:%S')))
    coll = os.path.join(cd3.PROBE, name)
    if os.path.basename(coll).lower() in cd3.registered_names():
        raise SystemExit('SAFETY: basename %r collides with a registered collection' % name)

    coll = cd3.fresh_copy(name, src)
    log('[copy] %s -> %s' % (src, coll))
    before, _ = cd3.snapshot(coll, name + '_before')
    log('[snap] %s' % before)

    timeline = dict(name=name, cmd=cmd, nav=nav, src=src,
                    t_copy=time.strftime('%Y-%m-%d %H:%M:%S'))
    rc = None
    cd3.lock('acquire')
    try:
        fp = cd3.sys_fingerprint()
        timeline['t_launch'] = time.strftime('%Y-%m-%d %H:%M:%S')
        p, elw = cd3.launch(coll, log=log, wait=6.0)
        log('[windows] %r' % [(cd3.cls(h), cd3.txt(h)[:40]) for h in cd3.top_windows(p.pid)])
        if nav.startswith('row'):
            row = int(nav[3:])
            cd3.click_contents_row(p.pid, row, log=log)
            log('[nav] after row%d elw title=%r' % (row, cd3.txt(elw)[:120]))
        cd3.force_foreground(elw)
        time.sleep(0.5)
        log('[state] statbar=%r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.children(elw)
                                    if cd3.cls(h) == 'TStatBar'])
        log('[shot] %s' % cd3.shots(name + '_before'))

        timeline['t_cmd'] = time.strftime('%Y-%m-%d %H:%M:%S')
        value = opt.get('value')
        if cmd == 'none':
            log('[cmd] none')
        elif cmd == 'remember':
            cd3.key_combo(['ctrl', 'm'], pause=2.0)
            log('[cmd] ctrl+m')
        elif cmd == 'reschedule':
            cd3.key_combo(['ctrl', 'j'], pause=2.0)
            log('[cmd] ctrl+j')
        elif cmd == 'learn':
            cd3.key_combo(['ctrl', 'l'], pause=2.0)
            log('[cmd] ctrl+l')
        else:
            raise SystemExit('unknown cmd %r' % cmd)

        time.sleep(1.0)
        # dumps every window we see after the command
        log('[post] windows: %r' % [(cd3.cls(h), cd3.txt(h)[:60]) for h in cd3.top_windows(p.pid)])
        dlg = [h for h in cd3.top_windows(p.pid)
               if cd3.cls(h) in ('TMsgDialog', 'TMessageForm', 'TDialog', 'TInputDlg',
                                 'TGetIntervalDlg', 'TPleaseDlg', 'TQuestions')]
        for d in dlg:
            log('[post] dialog %s %r' % (cd3.cls(d), cd3.txt(d)[:300]))
            log('[post]   kids=%r' % [(cd3.cls(c), cd3.txt(c), cd3.rect(c))
                                      for c in cd3.children(d)])
        if dlg:
            log('[shot] %s' % cd3.shots(name + '_dialog'))
            if value is not None:
                # type a value into the first edit control of the modal dialog
                edits = [c for c in cd3.children(dlg[0]) if cd3.cls(c) == 'TEdit']
                log('[post] edits=%r' % [(cd3.rect(c), cd3.txt(c)) for c in edits])
                cd3.force_foreground(dlg[0])
                if edits:
                    cd3.click_screen(cd3.rect(edits[0])[0] + 20, cd3.rect(edits[0])[1] + 8)
                    cd3.key_combo(['ctrl', 'a'], pause=0.3)
                    cd3.type_text(value)
                    log('[post] typed %r' % value)
                else:
                    cd3.type_text(value)
                cd3.key_press(cd3.VK['enter'], 2.0)
            else:
                cd3.key_press(cd3.VK['enter'], 2.0)
            log('[post] after dialog windows: %r' % [(cd3.cls(h), cd3.txt(h)[:60])
                                                     for h in cd3.top_windows(p.pid)])
        cd3.settle(p.pid, log=log, tag=name, shot_each=False)
        log('[shot] %s' % cd3.shots(name + '_after'))
        timeline['t_close_start'] = time.strftime('%Y-%m-%d %H:%M:%S')
        rc = cd3.close_clean(p, elw, log=log)
        timeline['rc'] = rc
        timeline['t_closed'] = time.strftime('%Y-%m-%d %H:%M:%S')
        cd3.check_sys(fp, log=log)
    finally:
        cd3.lock('release')

    after, idx = cd3.snapshot(coll, name + '_after')
    log('[snap] %s' % after)
    timeline['files_after'] = len(idx)
    st = cd3.state(coll)
    with open(os.path.join(cd3.SNAP, name + '_state.json'), 'w', encoding='utf-8') as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    log('[state] wrote %s_state.json' % name)
    with open(os.path.join(cd3.SNAP, name + '_timeline.json'), 'w', encoding='utf-8') as f:
        json.dump(timeline, f, ensure_ascii=False, indent=1)
    log('[timeline] %r' % timeline)
    if rc not in (0, None):
        log('!!! close returned rc=%r' % rc)


main()

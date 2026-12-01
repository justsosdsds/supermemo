# -*- coding: utf-8 -*-
"""R3A task 2: the Topic interval jitter J under FRESH PROCESSES.

For one Topic:   new = Round(old * AF_before) + J
                 r   = new / old
                 AF' = AF + (AF - 1.01) * r / (r + 15)

Each run: brand-new copy of EXTEST (identical starting bytes), launch a NEW
sm19 process, click 'Next repetition' once per outstanding Topic, close
cleanly, read back +16 (interval) and +28 (AF).

Two prep modes:
  * default          -> stamp reps=1 / interval=1 / AF=1.181475 on the listed
                        Topic slots (drv.prep_min; nothing else touched)
  * R3A_NOPREP=1     -> leave the copy byte-identical to EXTEST and study
                        whatever Topic the queue presents (R3A_MAXCLICKS
                        default 1 in that mode)

Usage: python t2_jitter.py <prefix> <nruns> [slot_csv] [af] [iv]
"""
import json
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

TOPIC_ANCHOR = 1.01
NOPREP = bool(os.environ.get('R3A_NOPREP'))
MAXCLICKS = int(os.environ.get('R3A_MAXCLICKS', '1' if NOPREP else '0'))


def law(old, af, j):
    new = int(round(old * af)) + j
    if new < 1:
        new = 1
    r = new / float(old)
    af2 = af + (af - TOPIC_ANCHOR) * r / (r + 15.0)
    return new, r, af2


def main():
    prefix = sys.argv[1] if len(sys.argv) > 1 else 'R3A_J'
    nruns = int(sys.argv[2]) if len(sys.argv) > 2 else 8
    slots = [int(x) for x in (sys.argv[3] if len(sys.argv) > 3 else '2,3,5,6,7,9,10').split(',')]
    af = float(sys.argv[4]) if len(sys.argv) > 4 else 1.181475
    iv = int(sys.argv[5]) if len(sys.argv) > 5 else 1

    outname = os.path.join(drv.HERE, 't2_%s.json' % prefix)
    allruns = []
    if os.path.exists(outname):
        try:
            allruns = json.load(open(outname, encoding='utf-8')).get('runs', [])
        except Exception:
            allruns = []
    drv.log('=== jitter batch %s: %d new run(s) slots=%r af=%s iv=%d noprep=%r maxclicks=%r'
            % (prefix, nruns, slots, af, iv, NOPREP, MAXCLICKS))

    for k in range(nruns):
        name = '%s_R%02d' % (prefix, len(allruns) + k)
        fp0 = drv.fingerprint_systems()
        coll = drv.fresh_copy(name)
        if not NOPREP:
            drv.prep_min(coll, slots, reps=1, iv=iv, af=af, fi=10)
        st0 = drv.state_of(coll)
        tmap = drv.titles(coll)
        slot_states = {s: dict(iv=st0[s]['iv'], af=st0[s]['af'], type=st0[s]['type'])
                       for s in st0}
        run = dict(name=name, slots=slots, af_in=af, iv_in=iv, noprep=NOPREP,
                   clicks=[], hist_before_n=len(drv.read_hist(coll)),
                   clean_close=None)
        drv.log('--- %s prep=%s; states %r'
                % (name, 'none (pristine)' if NOPREP else 'min',
                   {s: (slot_states[s]['iv'], round(slot_states[s]['af'], 6))
                    for s in slots}))

        p = elw = app = None
        err = None
        nc = 0
        drv.lock('acquire')
        try:
            drv.renew()
            p, elw, app = drv.launch(coll)
            drv.enter_learn(p, elw)
            for i in range(len(slots) + 6):
                if MAXCLICKS and nc >= MAXCLICKS:
                    drv.log('[learn] click budget %d reached -> stop' % MAXCLICKS)
                    break
                drv.renew()
                cur = drv.elw_of(p.pid)
                if cur and cur != elw:
                    drv.log('[learn] i=%d element window changed -> re-resolved' % i)
                    elw = cur
                nb = drv.find_btn(elw, 'Next repetition')
                if not nb:
                    if drv.find_btn(elw, 'Show answer') is not None:
                        if os.environ.get('R3A_STOP_ON_ITEM'):
                            drv.log('[learn] i=%d Item reached (%r) -> stop'
                                    % (i, drv.L.txt(elw)[:70]))
                            break
                        drv.log('[learn] i=%d Item in the way (%r) -> Great, continue'
                                % (i, drv.L.txt(elw)[:70]))
                        drv.show_answer(p, elw)
                        drv.pick_grade(p, elw, 0, label='%s_skip%d' % (name, i))
                        time.sleep(1.0)
                        continue
                    drv.log('[learn] i=%d no learn bar (title=%r) -> stop'
                            % (i, drv.L.txt(elw)[:70]))
                    break
                title = drv.L.txt(elw)
                slot = None
                for s, t in tmap.items():
                    if ' '.join(t.split()) == ' '.join(title.split()):
                        slot = s
                        break
                run['clicks'].append(dict(i=i, title=title[:90], slot=slot,
                                          known=(slot in slots)))
                drv.log('[learn] i=%d slot=%r known=%r click Next repetition'
                        % (i, slot, slot in slots))
                drv.lclick(nb, pause=2.4)
                nc += 1
                drv.dismiss(p.pid, tag='%s_%d' % (name, i))
                drv.L.force_foreground(elw)
                time.sleep(0.8)
        except Exception as exc:
            err = repr(exc)
            drv.log('!! run error: %r' % (exc,))
        finally:
            if p is not None and p.poll() is None:
                run['clean_close'] = drv.close(p, elw, app)
            drv.lock('release')
        if err:
            run['error'] = err

        time.sleep(0.8)
        st1 = drv.state_of(coll)
        run['per_slot'] = {}
        clicked = set(c['slot'] for c in run['clicks'] if c.get('slot'))
        for s in sorted(set(slots) | clicked):
            a = st1[s]
            old_iv = slot_states.get(s, {}).get('iv')
            old_af = slot_states.get(s, {}).get('af')
            if old_iv is None:
                # slot was clicked but not in `slots` (pristine mode): we only
                # know its CURRENT state, so no J can be derived.
                run['per_slot'][str(s)] = dict(iv_out=a['iv'], af_out=a['af'],
                                               clicked=True, j=None)
                drv.log('  slot %2d: clicked, unknown pre-state -> iv=%d af=%.12f'
                        % (s, a['iv'], a['af']))
                continue
            expect = int(round(old_iv * old_af))
            j = a['iv'] - expect
            cand = [jj for jj in range(-4, 8)
                    if abs(law(old_iv, old_af, jj)[2] - a['af']) < 1e-9]
            run['per_slot'][str(s)] = dict(iv=old_iv, iv_out=a['iv'], af=old_af,
                                           af_out=a['af'], ratio=a['ratio'],
                                           reps=a['reps'], j=j,
                                           expect_round=expect,
                                           j_from_af=cand,
                                           clicked=(s in clicked))
            if s in clicked:
                drv.log('  slot %2d: old iv=%d af=%.12f -> iv=%d af=%.15f ratio=%.9f'
                        '  => J_iv=%+d  (J from AF\': %r)'
                        % (s, old_iv, old_af, a['iv'], a['af'], a['ratio'], j, cand))
            else:
                drv.log('  slot %2d: not clicked (iv still %d)' % (s, a['iv']))

        fp1 = drv.fingerprint_systems()
        run['systems_changed'] = len(drv.diff_fingerprint(fp0, fp1))
        allruns.append(run)
        drv.save(os.path.basename(outname), dict(prefix=prefix, slots=slots,
                                                  af_in=af, iv_in=iv,
                                                  noprep=NOPREP, runs=allruns))
        drv.log('=== done %d/%d' % (k + 1, nruns))

    drv.log('\n===== SUMMARY %s =====' % prefix)
    for r in allruns:
        order = [c.get('slot') for c in r['clicks']]
        js = {s: v.get('j') for s, v in r['per_slot'].items() if v.get('clicked')}
        drv.log('%-10s order=%r J=%r' % (r['name'], order, js))


main()

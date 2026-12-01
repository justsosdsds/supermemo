# -*- coding: utf-8 -*-
"""R3A tasks 1 + 3 in one session.

Three Items are given the SAME starting state (reps=1, interval=1, AF=3.92,
FI=10), every other element is parked, and then the three are graded with
different grades in one learning session.  One launch therefore yields

  * task 1: the AF after a Fail grade  -> F(2) = (AF' - 1.2) / (AF - 1.2)
  * task 3: three complete 39-byte history rows, identical in everything but
    the grade -> whichever offset differs is the grade byte.

Usage: python t13_grade.py <copyname> <grade_idx_csv> <slot_csv>
       (grade idx: 0=Great 1=Good 2=Pass 3=Fail 4=Bad)
"""
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

GRADES = ['Great(5)', 'Good(4)', 'Pass(3)', 'Fail(2)', 'Bad(1)']


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'R3A_G1'
    gids = [int(x) for x in (sys.argv[2] if len(sys.argv) > 2 else '0,3,4').split(',')]
    slots = [int(x) for x in (sys.argv[3] if len(sys.argv) > 3 else '8,4,11').split(',')]
    assert len(gids) == len(slots), 'need one grade per slot'

    fp0 = drv.fingerprint_systems()
    coll = drv.fresh_copy(name)
    drv.log('=== %s  grades=%r  slots=%r' % (name, [GRADES[g] for g in gids], slots))

    hb = drv.read_hist(coll)
    drv.log('history BEFORE: %d rows (%d bytes), last row = %r'
            % (len(hb), len(hb) * drv.HIST, hb[-1]['hex'] if hb else None))
    before = drv.state_of(coll)
    for s in slots:
        b = before[s]
        drv.log('  before slot %d: type=%d reps=%d iv=%d af=%.12f af_hex=%s fi=%d hist_idx=%d'
                % (s, b['type'], b['reps'], b['iv'], b['af'], b['af_hex'], b['fi'], b['hist_idx']))

    prepinfo = drv.prep(coll, slots, reps=1, iv=1, af=3.92, fi=10)
    after_prep = drv.state_of(coll)
    drv.log('prepped: parked=%r' % (prepinfo['parked'],))
    for s in slots:
        b = after_prep[s]
        drv.log('  prepped slot %d: reps=%d iv=%d af=%.12f af_hex=%s'
                % (s, b['reps'], b['iv'], b['af'], b['af_hex']))

    res = dict(name=name, gids=gids, grades=[GRADES[g] for g in gids], slots=slots,
               hist_before_n=len(hb), hist_before_bytes=len(hb) * drv.HIST,
               hist_before_last=hb[-1]['hex'] if hb else None,
               clicks=[], clean_close=None, new_rows=[])

    p = elw = app = None
    err = None
    drv.lock('acquire')
    try:
        for k, gi in enumerate(gids):
            if k == 0:
                p, elw, app = drv.launch(coll)
                drv.enter_learn(p, elw)
            drv.renew()
            if not drv.reach_item(p, elw):
                raise RuntimeError('no item question before grade #%d' % k)
            t = drv.L.txt(elw)
            if not drv.show_answer(p, elw):
                raise RuntimeError('no Show answer button (grade #%d) title=%r' % (k, t[:70]))
            drv.pick_grade(p, elw, gi, label='%s#%d %s' % (name, k, GRADES[gi]))
            res['clicks'].append(dict(k=k, grade=GRADES[gi], title_before=t[:80]))
            time.sleep(1.2)
    except Exception as exc:
        err = repr(exc)
        drv.log('!! experiment error: %r' % (exc,))
    finally:
        if p is not None and p.poll() is None:
            res['clean_close'] = drv.close(p, elw, app)
        drv.lock('release')
    if err:
        res['error'] = err

    time.sleep(1.0)
    after = drv.state_of(coll)
    ha = drv.read_hist(coll)
    new_rows = ha[len(hb):]
    drv.log('history AFTER: %d rows (+%d)' % (len(ha), len(new_rows)))
    for r in new_rows:
        drv.log('  NEW row %d: elem=%d reps=%d lapses=%d actual=%d when=%.6f\n'
                '    b24=%d u25=%d b27=%d i27=%d\n    hex=%s\n    tail31=%s'
                % (r['row'], r['elem'], r['reps'], r['lapses'], r['actual'], r['when'],
                   r['b24'], r['u25'], r['b27'], r['i27'], r['hex'], r['tail']))
    for s in slots:
        a = after[s]
        drv.log('  after slot %d: reps=%d iv=%d af=%.15f af_hex=%s ratio=%.12f hist_idx=%d'
                % (s, a['reps'], a['iv'], a['af'], a['af_hex'], a['ratio'], a['hist_idx']))

    # pair every new history row with the grade that produced it (click order)
    for k, r in enumerate(new_rows):
        rec = dict(row=r['row'], elem=r['elem'], reps=r['reps'], lapses=r['lapses'],
                   actual=r['actual'], b24=r['b24'], u25=r['u25'], b27=r['b27'],
                   i27=r['i27'], hex=r['hex'], grade=None, grade_idx=None)
        if k < len(gids):
            rec['grade'] = GRADES[gids[k]]
            rec['grade_idx'] = gids[k]
        res['new_rows'].append(rec)
    # per-slot results
    res['slots_after'] = {str(s): after[s] for s in slots}
    for s in slots:
        a = after[s]
        if abs(a['af'] - 3.92) > 1e-12 and abs(3.92 - 1.2) > 1e-12:
            f = (a['af'] - 1.2) / (3.92 - 1.2)
            gr = [nr for nr in res['new_rows'] if nr['elem'] == s]
            drv.log('*** slot %d (grade=%r): AF 3.92 -> %.15f => F = %.15f'
                    % (s, gr[0]['grade'] if gr else None, a['af'], f))
            res.setdefault('F_by_slot', {})[str(s)] = f

    fp1 = drv.fingerprint_systems()
    d = drv.diff_fingerprint(fp0, fp1)
    drv.log('SYSTEMS CHANGED: %d %r' % (len(d), d[:5]))
    res['systems_changed'] = len(d)
    drv.save('t13_%s.json' % name, res)


main()

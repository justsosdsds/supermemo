# -*- coding: utf-8 -*-
"""R3A task 1: measure F(2), the AF multiplier of the Fail grade.

AF' = 1.2 + (AF - 1.2) * F(grade)   =>   F(grade) = (AF' - 1.2) / (AF_old - 1.2)

One run = fresh copy -> force a known state on ONE item, park every other
element -> Learn -> Show answer -> click grade #idx (0..4 =
Great/Good/Pass/Fail/Bad) -> clean close -> read back.

Usage:  python t1_f2.py <copyname> <gradeidx> [reps] [iv] [af] [fi] [slot]
"""
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

GRADES = ['Great(5)', 'Good(4)', 'Pass(3)', 'Fail(2)', 'Bad(1)']


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'R3A_F2_1'
    gi = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    reps = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    iv = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    af = float(sys.argv[5]) if len(sys.argv) > 5 else 3.92
    fi = int(sys.argv[6]) if len(sys.argv) > 6 else 10
    slot = int(sys.argv[7]) if len(sys.argv) > 7 else 8

    fp0 = drv.fingerprint_systems()
    coll = drv.fresh_copy(name)
    drv.log('=== run %s  grade=%s  slot=%d  reps=%d iv=%d af=%s fi=%d'
            % (name, GRADES[gi], slot, reps, iv, af, fi))

    hb = drv.read_hist(coll)
    drv.log('history before: %d rows, last row #%d elem=%d'
            % (len(hb), hb[-1]['row'] if hb else 0, hb[-1]['elem'] if hb else -1))
    before = drv.state_of(coll)[slot]
    drv.log('before slot %d: reps=%d iv=%d af=%.12f af_hex=%s fi=%d hist_idx=%d'
            % (slot, before['reps'], before['iv'], before['af'], before['af_hex'],
               before['fi'], before['hist_idx']))

    prepinfo = drv.prep(coll, slot, reps=reps, iv=iv, af=af, fi=fi)
    after_prep = drv.state_of(coll)[slot]
    drv.log('prepped slot %d: reps=%d iv=%d af=%.12f af_hex=%s fi=%d parked=%r'
            % (slot, after_prep['reps'], after_prep['iv'], after_prep['af'],
               after_prep['af_hex'], after_prep['fi'], prepinfo['parked']))

    res = dict(name=name, grade_idx=gi, grade=GRADES[gi], slot=slot,
               reps_in=reps, iv_in=iv, af_in=af, fi_in=fi,
               af_hex_in=after_prep['af_hex'], clean_close=None, graded_slot=None)

    p = elw = app = None
    err = None
    drv.lock('acquire')
    try:
        p, elw, app = drv.launch(coll)
        drv.enter_learn(p, elw)
        if not drv.reach_item(p, elw):
            L = drv.L
            drv.log('!! never reached an item question\n' + '\n'.join(L.dump_tree(elw)))
            raise RuntimeError('could not reach the answer screen')
        drv.pick_grade(p, elw, gi, label=name)
        time.sleep(1.0)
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
    after = drv.state_of(coll)[slot]
    ha = drv.read_hist(coll)
    new_rows = ha[len(hb):]
    drv.log('after slot %d: reps=%d iv=%d af=%.15f af_hex=%s ratio=%.12f hist_idx=%d'
            % (slot, after['reps'], after['iv'], after['af'], after['af_hex'],
               after['ratio'], after['hist_idx']))
    drv.log('new history rows: %d' % len(new_rows))
    for r in new_rows:
        drv.log('  row %d: elem=%d reps=%d lapses=%d actual=%d when=%.6f '
                'b24=%d u25=%d b27=%d i27=%d hex=%s'
                % (r['row'], r['elem'], r['reps'], r['lapses'], r['actual'],
                   r['when'], r['b24'], r['u25'], r['b27'], r['i27'], r['hex']))
    if new_rows:
        res['graded_slot'] = new_rows[-1]['elem']

    if abs(after['af'] - af) > 1e-12 and abs(af - 1.2) > 1e-12:
        f = (after['af'] - 1.2) / (af - 1.2)
        drv.log('*** F[%s] = (%.15f - 1.2) / (%.15f - 1.2) = %.15f'
                % (GRADES[gi], after['af'], af, f))
        res['F'] = f
    else:
        drv.log('!! AF unchanged - the grade probably did not register')
        res['F'] = None

    fp1 = drv.fingerprint_systems()
    d = drv.diff_fingerprint(fp0, fp1)
    drv.log('SYSTEMS CHANGED: %d %r' % (len(d), d[:5]))
    res.update(af_out=after['af'], af_hex_out=after['af_hex'],
               reps_out=after['reps'], iv_out=after['iv'],
               new_rows=[dict(row=r['row'], elem=r['elem'], reps=r['reps'],
                              b24=r['b24'], u25=r['u25'], b27=r['b27'],
                              i27=r['i27'], hex=r['hex']) for r in new_rows],
               systems_changed=len(d))
    drv.save('t1_%s.json' % name, res)
    drv.log('RESULT %s graded_slot=%r af_in=%.12f af_out=%.15f F=%r'
            % (name, res['graded_slot'], af, after['af'], res.get('F')))


main()

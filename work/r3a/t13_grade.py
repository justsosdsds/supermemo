# -*- coding: utf-8 -*-
"""R3A tasks 1 + 3 in one clean learning session (minimal-prep variant).

Every Item in EXTEST (slots 4, 8, 11) is stamped with the SAME starting state
(reps=1, interval=1, AF=3.92, FI=10) and NOTHING else is touched, so the
collection stays self-consistent.  The whole collection is overdue, so the
Learn queue holds everything; we walk past the Topics ('Next repetition')
until an Item question appears ('Show answer'), then grade it.

One launch therefore yields

  * task 1: AF after a Fail grade -> F(2) = (AF' - 1.2) / (3.92 - 1.2)
  * task 3: one complete 39-byte history row per grade, identical in every
    field except the grade -> whichever offset differs is the grade byte.

The Bad grade doubles as a control: F(1) = 0.150000 is already measured, so a
Bad sample that does not reproduce it invalidates the run.

Usage: python t13_grade.py <copyname> <grade_idx_csv>
       (grade idx: 0=Great 1=Good 2=Pass 3=Fail 4=Bad)
"""
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drv

GRADES = ['Great(5)', 'Good(4)', 'Pass(3)', 'Fail(2)', 'Bad(1)']
ITEM_SLOTS = [4, 8, 11]


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else 'R3A_H1'
    gids = [int(x) for x in (sys.argv[2] if len(sys.argv) > 2 else '0,3,4').split(',')]

    fp0 = drv.fingerprint_systems()
    coll = drv.fresh_copy(name)
    drv.log('=== %s  grades=%r  item slots=%r' % (name, [GRADES[g] for g in gids], ITEM_SLOTS))

    hb = drv.read_hist(coll)
    drv.log('history BEFORE: %d rows (%d bytes)' % (len(hb), len(hb) * drv.HIST))
    drv.log('  last row (=row %d): %s' % (hb[-1]['row'], hb[-1]['hex']))
    before = drv.state_of(coll)
    for s in ITEM_SLOTS:
        b = before[s]
        drv.log('  before slot %d: type=%d reps=%d iv=%d af=%.12f af_hex=%s fi=%d hist_idx=%d last=%.4f'
                % (s, b['type'], b['reps'], b['iv'], b['af'], b['af_hex'], b['fi'],
                   b['hist_idx'], b['last']))

    if os.environ.get('R3A_NOPREP'):
        drv.log('R3A_NOPREP=1 -> collection left byte-identical to EXTEST '
                '(slots already are reps=1 / AF=3.92 / FI=10)')
    else:
        drv.prep_min(coll, ITEM_SLOTS, reps=1, iv=1, af=3.92, fi=10)
    st0 = drv.state_of(coll)
    for s in ITEM_SLOTS:
        b = st0[s]
        drv.log('  prepped slot %d: reps=%d iv=%d af=%.12f af_hex=%s fi=%d'
                % (s, b['reps'], b['iv'], b['af'], b['af_hex'], b['fi']))

    res = dict(name=name, gids=gids, grades=[GRADES[g] for g in gids],
               item_slots=ITEM_SLOTS,
               hist_before_n=len(hb), hist_before_bytes=len(hb) * drv.HIST,
               hist_before_last=hb[-1]['hex'],
               walk=[], clean_close=None, new_item_rows=[], new_all_rows=0,
               errors=[])

    p = elw = app = None
    err = None
    graded = 0
    drv.lock('acquire')
    try:
        p, elw, app = drv.launch(coll)
        drv.enter_learn(p, elw)
        for i in range(30):
            drv.renew()
            cur = drv.elw_of(p.pid)
            wins = drv.elw_list(p.pid)
            if len(wins) > 1:
                drv.log('[walk] i=%d %d element windows: %r' % (i, len(wins), wins))
            if cur and cur != elw:
                drv.log('[walk] i=%d element window changed %r -> %r'
                        % (i, drv.L.txt(elw)[:40], drv.L.txt(cur)[:40]))
            if cur:
                elw = cur
            title = drv.L.txt(elw)
            if drv.find_btn(elw, 'Show answer') is not None:
                if graded >= len(gids):
                    drv.log('[walk] i=%d extra item question; stop' % i)
                    break
                gi = gids[graded]
                drv.log('[walk] i=%d ITEM %r -> grade %s' % (i, title[:70], GRADES[gi]))
                if not drv.show_answer(p, elw):
                    raise RuntimeError('Show answer vanished at i=%d' % i)
                drv.pick_grade(p, elw, gi, label='%s#%d %s' % (name, graded, GRADES[gi]))
                res['walk'].append(dict(i=i, kind='item', title=title[:90],
                                        grade=GRADES[gi], grade_idx=gi, slot=None))
                graded += 1
                if graded >= len(gids):
                    drv.log('[walk] all %d grade(s) done -> stop walking' % graded)
                    break
                time.sleep(1.6)
                continue
            nb = drv.find_btn(elw, 'Next repetition')
            if nb is None:
                drv.log('[walk] i=%d no bar (title=%r); stop' % (i, title[:70]))
                break
            drv.log('[walk] i=%d TOPIC %r -> Next repetition (pass)' % (i, title[:70]))
            drv.lclick(nb, pause=2.2)
            drv.dismiss(p.pid, tag='%s_w%d' % (name, i))
            drv.L.force_foreground(elw)
            res['walk'].append(dict(i=i, kind='topic', title=title[:90]))
            time.sleep(0.8)
    except Exception as exc:
        err = repr(exc)
        drv.log('!! experiment error: %r' % (exc,))
        res['errors'].append(err)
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
    res['new_all_rows'] = len(new_rows)
    drv.log('history AFTER: %d rows (+%d total)' % (len(ha), len(new_rows)))
    for r in new_rows:
        drv.log('  NEW row %d: elem=%d reps=%d lapses=%d actual=%d '
                'b24=%d u25=%d b27=%d i27=%d hex=%s'
                % (r['row'], r['elem'], r['reps'], r['lapses'], r['actual'],
                   r['b24'], r['u25'], r['b27'], r['i27'], r['hex']))

    # pair the item rows (in row order) with the grades we clicked
    item_rows = [r for r in new_rows if r['elem'] in ITEM_SLOTS]
    drv.log('item history rows: %d for %d grade clicks' % (len(item_rows), graded))
    for k, r in enumerate(item_rows):
        rec = dict(row=r['row'], elem=r['elem'], reps=r['reps'], lapses=r['lapses'],
                   actual=r['actual'], b24=r['b24'], u25=r['u25'], b27=r['b27'],
                   i27=r['i27'], hex=r['hex'])
        if k < graded:
            rec['grade'] = GRADES[gids[k]]
            rec['grade_idx'] = gids[k]
            for w in res['walk']:
                if w['kind'] == 'item' and w['grade_idx'] == gids[k] and w['slot'] is None:
                    w['slot'] = r['elem']
                    break
        res['new_item_rows'].append(rec)

    for s in ITEM_SLOTS:
        a = after[s]
        gr = [x for x in res['new_item_rows'] if x['elem'] == s]
        drv.log('  after slot %d: reps=%d iv=%d af=%.15f af_hex=%s ratio=%.12f hist_idx=%d grade=%r'
                % (s, a['reps'], a['iv'], a['af'], a['af_hex'], a['ratio'],
                   a['hist_idx'], gr[0].get('grade') if gr else None))
        if abs(a['af'] - 3.92) > 1e-12:
            f = (a['af'] - 1.2) / (3.92 - 1.2)
            drv.log('*** slot %d grade=%r: AF 3.92 -> %.15f => F = %.15f'
                    % (s, gr[0].get('grade') if gr else None, a['af'], f))
            res.setdefault('F_by_slot', {})[str(s)] = dict(
                grade=gr[0].get('grade') if gr else None, af_out=a['af'], F=f)

    fp1 = drv.fingerprint_systems()
    d = drv.diff_fingerprint(fp0, fp1)
    drv.log('SYSTEMS CHANGED: %d %r' % (len(d), d[:5]))
    res['systems_changed'] = len(d)
    res['slots_after'] = {str(s): after[s] for s in ITEM_SLOTS}
    drv.save('t13_%s.json' % name, res)


main()

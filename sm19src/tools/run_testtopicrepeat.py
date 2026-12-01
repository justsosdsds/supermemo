"""Drive tools/testtopicrepeat.exe over a fresh copy and verify the on-disk
bytes independently (Python side).

usage: python tools/run_testtopicrepeat.py [source-collection]
       default source: work/learnpanel/EXTEST_ACCEPT

Layout:
  work/topicrepeat/PRISTINE   untouched copy
  work/topicrepeat/BASE       copy the suite mutates (that is what we verify)

The Pascal suite already asserts everything step by step; this script only
re-reads the final bytes with an independent decoder so a bug in the test's own
helper cannot hide a real mismatch.

Section order inside the suite (all on the same copy):
  1.  6x LearnRepeatTopic from the report 3.2 slot-7 start
  1b. 6x LearnRepeatTopic from a growing start (4 d, AF 1.644185108)
  2.  6x LearnRepeatTopic from each of the report 3.2 starting states
  3.  Forget
  4.  Done
  5.  LearnSetForgettingIndex(+15) with the +49 reschedule flag set
Expected history growth: 6 + 6 + 6 + 1 + 1 = 20 rows.
"""
import os
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.path.join(HERE, 'topicrepeatobj', 'testtopicrepeat.exe')
WORK = os.path.join(ROOT, 'work', 'topicrepeat')

SM_ELEM = 118
HIST = 39
CHAIN_START_AF = 1.181475
ANCHOR = 1.01

sys.path.insert(0, HERE)
from dumpel import decode_af  # noqa: E402


def fresh(name, src):
    dst = os.path.join(WORK, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    return dst


def word(r, off):
    return struct.unpack_from('<H', r, off)[0]


def i32(r, off):
    return struct.unpack_from('<i', r, off)[0]


def rec_of(data, slot):
    return data[(slot - 1) * SM_ELEM: slot * SM_ELEM]


def hist_rows(root):
    data = open(os.path.join(root, 'info', 'RepetitionHistory.dat'), 'rb').read()
    assert len(data) % HIST == 0, 'history size %d is not a multiple of %d' % (len(data), HIST)
    return [data[i * HIST:(i + 1) * HIST] for i in range(len(data) // HIST)]


def find_topic(root):
    data = open(os.path.join(root, 'info', 'ElementInfo.dat'), 'rb').read()
    n = len(data) // SM_ELEM
    first = None
    for slot in range(1, n + 1):
        r = rec_of(data, slot)
        if word(r, 2) == 0xFFFF or r[0] != 0:
            continue
        if first is None:
            first = slot
        if abs(decode_af(r[28:34]) - CHAIN_START_AF) < 1e-6:
            return slot
    return first


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        ROOT, 'work', 'learnpanel', 'EXTEST_ACCEPT')
    src = os.path.abspath(src)
    if not os.path.isdir(WORK):
        os.makedirs(WORK)
    pristine = fresh('PRISTINE', src)
    base = fresh('BASE', pristine)

    out = []

    def say(s=''):
        out.append(s)
        print(s)

    say('source   = ' + src)
    say('pristine = ' + pristine)
    say('base     = ' + base)

    slot = find_topic(pristine)
    pre = open(os.path.join(pristine, 'info', 'ElementInfo.dat'), 'rb').read()
    pre_rec = rec_of(pre, slot)
    pre_rows = len(hist_rows(pristine))
    say('chain Topic slot = %d' % slot)
    say('pristine: reps=%d interval=%d AF=%.13f rows=%d'
        % (word(pre_rec, 12), word(pre_rec, 16), decode_af(pre_rec[28:34]), pre_rows))

    p = subprocess.run([EXE, base], capture_output=True, text=True,
                       encoding='utf-8', errors='replace')
    say('=== testtopicrepeat.exe (exit %d) ===' % p.returncode)
    say(p.stdout + p.stderr)

    # ---------------- independent python verification ----------------
    say('=== independent python verification of the final bytes ===')
    data = open(os.path.join(base, 'info', 'ElementInfo.dat'), 'rb').read()
    r = rec_of(data, slot)
    rows = hist_rows(base)

    ok = True

    def check(name, cond, detail):
        nonlocal ok
        if not cond:
            ok = False
        say('  %-58s %s  %s' % (name, 'OK' if cond else 'MISMATCH', detail))

    check('+12 reps == 0 after Done', word(r, 12) == 0, 'reps=%d' % word(r, 12))
    check('+16 interval == 0 after Done', word(r, 16) == 0, 'interval=%d' % word(r, 16))
    check('+34 ratio bytes all zero', r[34:40] == b'\x00' * 6, r[34:40].hex())
    af_after = decode_af(r[28:34])
    check('+28 AF == the seeded 1.181475 (Done keeps AF)',
          abs(af_after - CHAIN_START_AF) < 1e-6, 'AF=%.13f' % af_after)
    check('+48 FI == 15 (single byte write)', r[48] == 15, '+48=%d' % r[48])
    check('+49 reschedule flag survived == 1', r[49] == 1, '+49=%d' % r[49])
    check('element is still a Topic', r[0] == 0, '+0=%d' % r[0])
    check('+40 points at the last history row', i32(r, 40) == len(rows),
          '+40=%d rows=%d' % (i32(r, 40), len(rows)))
    check('history grew by exactly 20 rows', len(rows) == pre_rows + 20,
          '%d -> %d' % (pre_rows, len(rows)))

    new_rows = rows[pre_rows:]
    check('every new history row belongs to the chain Topic',
          all(i32(x, 0) == slot for x in new_rows),
          'ids=' + ','.join(str(i32(x, 0)) for x in new_rows))
    check('every new history row has grade 5 at +24',
          all(x[24] == 5 for x in new_rows),
          '+24=' + ','.join(str(x[24]) for x in new_rows))
    chain1 = [word(x, 4) for x in new_rows[0:6]]
    chain1b = [word(x, 4) for x in new_rows[6:12]]
    chain2 = [word(x, 4) for x in new_rows[12:18]]
    check('section 1 rows are reps 2..7', chain1 == [2, 3, 4, 5, 6, 7], str(chain1))
    check('section 1b rows are reps 2..7', chain1b == [2, 3, 4, 5, 6, 7], str(chain1b))
    check('section 2 rows are 6 x reps 2 (each state seeded with reps=1)',
          chain2 == [2] * 6, str(chain2))
    check('Forget row (reps 4 -> 5) then Done row (reps 1 -> 2)',
          [word(x, 4) for x in new_rows[18:20]] == [5, 2],
          str([word(x, 4) for x in new_rows[18:20]]))

    # the chain itself: replay the documented rule from the seeded start
    say('')
    say('  chain replay (J off, so interval = Round(old x AF) every step):')
    af = CHAIN_START_AF
    iv = 1
    chain_ok = True
    for step in range(6):
        new_iv = int(round(iv * af))
        r_ = new_iv / iv
        af_next = af + (af - ANCHOR) * r_ / (r_ + 15.0)
        say('    #%d  %d -> %d   AF %.13f -> %.13f  r=%.6f'
            % (step + 1, iv, new_iv, af, af_next, r_))
        if new_iv < 1:
            chain_ok = False
        iv, af = new_iv, af_next
    check('chain replay stays on integer days >= 1', chain_ok, 'final interval %d' % iv)

    say('')
    say('  growing chain replay (start 4 d / AF 1.644185108):')
    af = 1.644185108
    iv = 4
    seq = [iv]
    for step in range(6):
        new_iv = int(round(iv * af))
        r_ = new_iv / iv
        af = af + (af - ANCHOR) * r_ / (r_ + 15.0)
        say('    #%d  %d -> %d  AF -> %.13f  r=%.6f' % (step + 1, iv, new_iv, af, r_))
        iv = new_iv
        seq.append(iv)
    check('growing chain sequence is 4,7,12,21,39,76,157',
          seq == [4, 7, 12, 21, 39, 76, 157], str(seq))

    result = os.path.join(WORK, 'run.out')
    open(result, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
    print('\nwrote ' + result)

    suite_ok = '0 failed' in p.stdout and p.returncode == 0
    if suite_ok and ok:
        print('OVERALL: OK')
        return 0
    print('OVERALL: FAILED')
    return 1


if __name__ == '__main__':
    sys.exit(main())

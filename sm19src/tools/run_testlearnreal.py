"""Drive tools/testlearnreal.exe over fresh copies of a collection and verify
the on-disk bytes independently (Python side).

usage: python tools/run_testlearnreal.py [source-collection]
       default source: work/learnpanel/EXTEST_ACCEPT

Layout:
  work/learnreal/PRISTINE   untouched copy of the source
  work/learnreal/BASE       copy used by the --self suite (mutated by it)
  work/learnreal/G{1..5}    one copy per grade, for the 5-row comparison table
"""
import math
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(os.path.dirname(HERE), 'units')
ROOT = os.path.dirname(HERE)
EXE = os.path.join(HERE, 'learnrealobj', 'testlearnreal.exe')
WORK = os.path.join(ROOT, 'work', 'learnreal')

sys.path.insert(0, HERE)
from dumpel import decode_af  # noqa: E402

SM_ELEM = 118
F = {5: 1.0017485199886, 4: 0.5100460643000, 3: 0.4082434574716, 2: 0.2791217290000, 1: 0.1500000000000}
# ^ 13 位有效数字，与 smrealfactor.pas 的 AF_FACTOR 完全一致。
#   2026-12-02：这里原来是 9 位的旧值，Pascal 侧升级到 13 位后
#   Pass(3) 档会差 1.28e-9 而超 1e-9 线（F(3) 的 9 位与 13 位差 4.7e-10，
#   乘上 AF-1.2=2.72 就是 1.28e-9）。两处必须同源。
SLOT = 4          # EXTEST_ACCEPT: Item, reps=1, interval=3, AF=3.92


def fresh(name, src):
    dst = os.path.join(WORK, name)
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    return dst


def run(args):
    p = subprocess.run([EXE] + args, capture_output=True, text=True, encoding='utf-8',
                       errors='replace')
    return p.returncode, p.stdout + p.stderr


def rec(data, slot):
    return data[(slot - 1) * SM_ELEM: slot * SM_ELEM]


def word(r, off):
    return int.from_bytes(r[off:off + 2], 'little')


def i32(r, off):
    return int.from_bytes(r[off:off + 4], 'little')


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

    # ---------------- --self suite ----------------
    code, text = run([base, '--self'])
    say('=== testlearnreal.exe BASE --self (exit %d) ===' % code)
    say(text)
    self_ok = code == 0

    # ---------------- one copy per grade ----------------
    say('=== 5 copies, one grade each, independent python verification ===')
    tpl_pre = rec(open(os.path.join(pristine, 'info', 'ElementInfo.dat'), 'rb').read(), SLOT)
    pre_af = decode_af(tpl_pre[28:34])
    pre_iv = word(tpl_pre, 16)
    pre_reps = word(tpl_pre, 12)
    say('pre-state slot %d: reps=%d interval=%d AF=%.13f' % (SLOT, pre_reps, pre_iv, pre_af))
    say('')
    say(' grade   reps   interval  AF            delta_F       ratio      history+24')
    rows = []
    grade_ok = True
    for g in range(1, 6):
        d = fresh('G%d' % g, pristine)
        c, t = run([d, '--grade=%d' % g, '--slot=%d' % SLOT])
        if c != 0:
            grade_ok = False
            say('  grade %d FAILED (exit %d)' % (g, c))
            say(t)
            continue
        data = open(os.path.join(d, 'info', 'ElementInfo.dat'), 'rb').read()
        r = rec(data, SLOT)
        af = decode_af(r[28:34])
        iv = word(r, 16)
        reps = word(r, 12)
        ratio = decode_af(r[34:40])
        expect = 1.2 + (pre_af - 1.2) * F[g]
        hist = open(os.path.join(d, 'info', 'RepetitionHistory.dat'), 'rb').read()
        last = hist[-39:]
        hgrade = last[24]
        # independent nominal interval
        want_iv = 1 if g == 1 else int(math.ceil(round(pre_iv * pre_af, 9)))
        rows.append((g, reps, iv, af, expect, ratio, hgrade, want_iv))
        say('  %-6d  %-5d  %-8d  %-13.10f %-12.3e %-10.6f %d'
            % (g, reps, iv, af, af - expect, ratio, hgrade))
        if abs(af - expect) > 1e-9:
            grade_ok = False
            say('    !! AF differs from formula by %.3e' % abs(af - expect))
        if hgrade != g:
            grade_ok = False
            say('    !! history +24 = %d, want %d' % (hgrade, g))

    say('')
    say('  checks on the python side:')
    allok = True
    for (g, reps, iv, af, expect, ratio, hgrade, want_iv) in rows:
        if reps != pre_reps + 1:
            allok = False
            say('    grade %d: +12 reps = %d, want %d' % (g, reps, pre_reps + 1))
        if g == 1:
            if iv != 1:
                allok = False
                say('    grade 1: interval = %d, want 1 (reset)' % iv)
        else:
            want = want_iv
            if iv != want:
                allok = False
                say('    grade %d: interval = %d, want %d' % (g, iv, want))
        if abs(ratio - iv / max(pre_iv, 1)) > 1e-9:
            allok = False
            say('    grade %d: +34 ratio = %.9f, want %.9f' % (g, ratio, iv / max(pre_iv, 1)))
    say('  python-side verdict: %s' % ('OK' if allok else 'MISMATCH'))

    result = os.path.join(WORK, 'run.out')
    open(result, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
    print('\nwrote ' + result)
    if not (self_ok and grade_ok and allok):
        print('OVERALL: FAILED')
        return 1
    print('OVERALL: OK')
    return 0


if __name__ == '__main__':
    sys.exit(main())

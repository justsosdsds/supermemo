"""Screenshot the learn panel right after our real-algorithm grade wrote the
record, with the session still active so the labels are visible.

Path used: element menu MILearnBranch (starts a session) then MIForceRepetition
("Execute repetition" -> LearnAction 'repeat' -> LearnForceRepetition ->
LearnGrade). That handler does NOT advance/stop the session, so the panel keeps
showing the element we just graded.

usage: python tools/shot_learn_real3.py [slot] [out.png]
"""
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXE = os.path.join(ROOT, 'sm19.exe')
WORK = os.path.join(ROOT, 'work', 'learnreal')


def main():
    slot = int(sys.argv[1]) if len(sys.argv) > 1 else 4
    out = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else
                          os.path.join(ROOT, 'shots', 'learn_real_graded.png'))
    dst = os.path.join(WORK, 'SHOT3')
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(os.path.join(WORK, 'PRISTINE'), dst)

    ei = os.path.join(dst, 'info', 'ElementInfo.dat')
    data = bytearray(open(ei, 'rb').read())
    for i in range(len(data) // 118):
        off = i * 118
        if data[off] != 1:
            continue
        if struct.unpack_from('<i', data, off + 2)[0] == -1:
            continue
        if i + 1 == slot:
            continue
        struct.pack_into('<H', data, off + 16, 365)
    open(ei, 'wb').write(bytes(data))
    print('prepared', dst)

    log = os.path.join(ROOT, 'sm19learn.log')
    if os.path.exists(log):
        os.remove(log)

    p = subprocess.Popen([EXE, '--open=' + dst, '--slot=%d' % slot, '--eltop=1',
                          '--elpos=120,120',
                          '--elclick=MILearnBranch,MIForceRepetition',
                          '--elclick-delay=900'], cwd=ROOT)
    print('pid', p.pid)
    time.sleep(6.0)
    if p.poll() is not None:
        print('exited early', p.returncode)
        return 1
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                        '-File', os.path.join(HERE, 'shot_win.ps1'),
                        '-TargetPid', str(p.pid), '-Out', out,
                        '-TitleMatch', 'Element Window - SHOT3'],
                       capture_output=True, text=True)
    print('shot_win:', (r.stdout or '').strip(), (r.stderr or '').strip()[:200])
    print('exists:', os.path.exists(out), out)
    p.terminate()
    time.sleep(1.0)
    if p.poll() is None:
        p.kill()
    if os.path.exists(log):
        print('--- log tail ---')
        for ln in open(log, encoding='utf-8', errors='replace').read().splitlines()[-8:]:
            print(' ', ln)
    return 0


if __name__ == '__main__':
    sys.exit(main())

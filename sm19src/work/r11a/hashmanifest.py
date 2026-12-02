# -*- coding: utf-8 -*-
"""Hash manifest of the interesting collection files (Before/After evidence)."""
import hashlib
import io
import os
import sys

ROOT = sys.argv[1]
OUT = sys.argv[2]
FILES = [
    r'info\ElementInfo.dat',
    r'info\contents.dat',
    r'info\repetitions.dat',
    r'info\priority.sub',
    r'info\compon.dat',
    r'info\RepetitionHistory.dat',
    r'registry\Text.rtx',
    r'registry\Text.mem',
    r'registry\Text.lst',
    r'registry\Text.ptr',
]

lines = []
for rel in FILES:
    path = os.path.join(ROOT, rel)
    if not os.path.exists(path):
        lines.append('%-34s MISSING' % rel)
        continue
    h = hashlib.sha256(open(path, 'rb').read()).hexdigest()[:16]
    lines.append('%-34s %s  %d bytes' % (rel, h, os.path.getsize(path)))
io.open(OUT, 'w', encoding='ascii', newline='\n').write('\n'.join(lines) + '\n')
print('\n'.join(lines))

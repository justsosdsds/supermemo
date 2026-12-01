# -*- coding: utf-8 -*-
"""List top-level (and one level deep) items of a DFM TPopupMenu/TMainMenu object."""
import re
import sys

path = sys.argv[1]
want = sys.argv[2] if len(sys.argv) > 2 else 'ProcessMenu'
depth_want = int(sys.argv[3]) if len(sys.argv) > 3 else 2
lines = open(path, encoding='utf-8', errors='replace').read().splitlines()

start = None
for i, l in enumerate(lines):
    if re.match(r'\s*object ' + want + r'\b', l):
        start = i
        break
if start is None:
    raise SystemExit('object %r not found' % want)
print('%s at line %d' % (want, start + 1))

depth = 0
idx = 0
for i in range(start, len(lines)):
    s = lines[i].strip()
    m = re.match(r'object (\w+): (\w+)', s)
    if m:
        depth += 1
        if depth == depth_want:
            cap = ''
            vis = ''
            for j in range(i + 1, min(i + 16, len(lines))):
                cm = re.match(r"\s*Caption = '(.*)'", lines[j])
                if cm and not cap:
                    cap = cm.group(1)
                vm = re.match(r'\s*Visible = (\w+)', lines[j])
                if vm:
                    vis = '  Visible=%s' % vm.group(1)
                    break
            print('  [%d] %-28s %-24s%s' % (idx, m.group(1), cap, vis))
            idx += 1
        continue
    if s == 'end':
        depth -= 1
        if depth == 0:
            break

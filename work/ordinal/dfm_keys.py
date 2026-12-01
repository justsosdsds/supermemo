# -*- coding: utf-8 -*-
"""List every TMenuItem in a DFM text dump that has a ShortCut, decoded to a chord.

Delphi TShortCut = (modifiers<<8) | virtual-key, with scShift=$2000, scCtrl=$4000,
scAlt=$8000.
"""
import re
import sys

MODS = ((0x4000, 'ctrl'), (0x2000, 'shift'), (0x8000, 'alt'))
VKNAME = {0x0D: 'enter', 0x1B: 'esc', 0x09: 'tab', 0x20: 'space', 0x25: 'left',
          0x26: 'up', 0x27: 'right', 0x28: 'down', 0x21: 'pgup', 0x22: 'pgdn',
          0x24: 'home', 0x23: 'end', 0x2D: 'insert', 0x2E: 'delete', 0x08: 'back'}


def decode(sc):
    out = []
    for bit, name in MODS:
        if sc & bit:
            out.append(name)
    vk = sc & 0xFF
    if vk in VKNAME:
        out.append(VKNAME[vk])
    elif 0x30 <= vk <= 0x39 or 0x41 <= vk <= 0x5A:
        out.append(chr(vk).lower())
    elif 0x70 <= vk <= 0x87:
        out.append('f%d' % (vk - 0x6F))
    else:
        out.append('vk%02x' % vk)
    return '+'.join(out)


def main():
    path = sys.argv[1]
    want = sys.argv[2] if len(sys.argv) > 2 else ''
    lines = open(path, encoding='utf-8', errors='replace').read().splitlines()
    stack = []
    for i, ln in enumerate(lines):
        s = ln.strip()
        m = re.match(r'object (\w+): (\w+)', s)
        if m:
            stack.append((m.group(1), m.group(2)))
            continue
        if s == 'end':
            if stack:
                stack.pop()
            continue
        m = re.match(r'ShortCut = (\d+)', s)
        if m:
            sc = int(m.group(1))
            # look back for the caption of this object
            cap = ''
            for j in range(i, max(0, i - 12), -1):
                cm = re.match(r"\s*Caption = '(.*)'", lines[j])
                if cm:
                    cap = cm.group(1)
                    break
            path_s = '/'.join(n for n, _ in stack)
            line = '%-42s %-34s %s' % (path_s[-42:], cap[:34], decode(sc))
            if not want or want.lower() in line.lower():
                print(line)
    return 0


if __name__ == '__main__':
    sys.exit(main())

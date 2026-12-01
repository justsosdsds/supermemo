# -*- coding: utf-8 -*-
"""Locate the original element-window main menu definition in the extracted DFM
and print the item order of the '&Learn' submenu (needed to map menu-tree ids)."""
import re
import sys

FN = r'F:\Projects\逆向\work\dfm_text\023_0.dfm'
lines = open(FN, encoding='utf-8', errors='replace').read().splitlines()

print('TMainMenu objects:')
for i, l in enumerate(lines):
    if re.search(r'object \w+: TMainMenu', l):
        print('  line', i + 1, l.strip())

# find top-level Caption '&Learn' (top-level menu == object at 2-space indent)
for i, l in enumerate(lines):
    if l.strip() == "Caption = '&Learn'":
        print('--- &Learn caption at line', i + 1, 'indent', len(l) - len(l.lstrip()))
        for j in range(max(0, i - 5), min(len(lines), i + 90)):
            s = lines[j]
            print('%5d %s' % (j + 1, s.rstrip()[:160]))
        print()

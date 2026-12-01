# -*- coding: utf-8 -*-
"""Print the original ElementMenu (TElWind popup) structure: top-level items and
the full Learning submenu order (needed to map popup position -> command id)."""
import os

FN = r'F:\Projects\逆向\work\dfm_text\023_0.dfm'
lines = open(FN, encoding='utf-8', errors='replace').read().splitlines()

# locate ElementMenu and its extent by indentation
start = None
for i, l in enumerate(lines):
    if l.strip().startswith('object ElementMenu: TPopupMenu'):
        start = i
        break
print('ElementMenu at line', start + 1)
base_indent = len(lines[start]) - len(lines[start].lstrip())

cur_obj = None
for j in range(start + 1, len(lines)):
    s = lines[j]
    st = s.strip()
    ind = len(s) - len(s.lstrip())
    if ind <= base_indent and st.startswith('object '):
        break
    if st.startswith('object '):
        cur_obj = (j + 1, ind, st)
        print('%5d %s%s' % (j + 1, '  ' * ((ind - base_indent) // 2), st[:120]))
    elif st.startswith('Caption = '):
        print('        %s' % st[:120])
    elif st.startswith('ShortCut = '):
        print('        %s' % st[:120])

# -*- coding: utf-8 -*-
"""Handlers whose first statement is NOT DispatchAction(Sender, ...) -> they run
real code (or are mine).  The sweep has to skip their menu items."""
import io
import json
import re

PAS = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
src = io.open(PAS, encoding='utf-8', errors='surrogateescape').read()
rows = json.load(io.open(r'F:\Projects\逆向\sm19src\work\menu_table.json', encoding='utf-8'))

item_handler = {}
for r in rows:
    if r['onclick']:
        item_handler.setdefault(r['onclick'], []).append(r['name'])

pat = re.compile(r'procedure TSMMain\.(\w+)\(Sender: TObject\);\n(?:var\n(?:.*?\n)*?)?begin\n'
                 r'  (?!DispatchAction\(Sender)', re.S)
names = sorted(set(pat.findall(src)))
print('non-stub handlers (%d):' % len(names))
skip = set()
for n in names:
    items = item_handler.get(n, [])
    print('  %-30s %s' % (n, ','.join(items)))
    skip.update(items)
print()
print('SWEEP_SKIP = ' + ','.join(sorted(skip)))

# -*- coding: utf-8 -*-
"""List the menu item handlers whose body is NOT the plain DispatchAction stub.

Those are the entries that already had (or now have) real code, so the
'click everything that is still unwired' sweep has to skip them.
"""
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

body_re = re.compile(
    r'procedure TSMMain\.(\w+)\((?:Sender: TObject|Sender: TObject; var AAction: TCloseAction|'
    r'Sender: TObject; var ACanClose: Boolean)\);\n(.*?)\nend;', re.S)

real = []
for m in body_re.finditer(src):
    name, body = m.group(1), m.group(2).strip()
    stub = ("begin\n  DispatchAction(Sender, '%s');\n" % name).strip()
    if body.rstrip(';').strip() != ("begin\n  DispatchAction(Sender, '%s');" % name).strip():
        real.append((name, ' | '.join(body.split('\n')[:2])))

print('=== handlers with real bodies (%d)' % len(real))
for name, head in real:
    items = item_handler.get(name, [])
    print('%-32s items=%-26s %s' % (name, ','.join(items) or '-', head[:70]))
print()
print('=== menu items that must be skipped by the sweep')
print(','.join(sorted({i for n, _ in real for i in item_handler.get(n, [])})))

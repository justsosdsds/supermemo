# -*- coding: utf-8 -*-
"""Merge the .lfm parse (path, variable, OnClick handler) with the runtime dump
(path, name, tag, enabled) and emit the full menu table as Markdown."""
import io
import json

BASE = r'F:\Projects\逆向\sm19src'
rows = json.load(io.open(BASE + r'\work\menu_table.json', encoding='utf-8'))
dump = [l.rstrip('\n') for l in io.open(BASE + r'\work\menu_wiring.txt', encoding='utf-8')
        if l.strip() and not l.startswith('#')]

runtime = {}
for l in dump:
    p, name, tag, en = l.split('|')
    runtime[name] = (p, int(tag), en)

TAG = {0: 'DispatchAction 占位', 1: '**已接线**', 2: '**已接线（运行时补的项）**',
       3: '容器项（OnClick 清空，只管展开）', 4: '原有真实实现（未改动）'}

out = []
w = out.append
w('| # | 菜单路径 | 变量名 | .lfm OnClick | 接线状态 |')
w('|---:|---|---|---|---|')
n = 0
for r in rows:
    n += 1
    name = r['name']
    rt = runtime.get(name)
    tag = rt[1] if rt else None
    status = TAG.get(tag, '?')
    cap = r['caption'].replace('|', '\\|')
    path = r['path'].replace('TheMainMenu > ', '').replace('|', '\\|')
    w('| %d | %s | `%s` | `%s` | %s |' % (n, path, name, r['onclick'] or '-', status))

extra = [(nm, rt) for nm, rt in runtime.items() if nm not in {r['name'] for r in rows}]
for nm, (p, tag, en) in sorted(extra, key=lambda x: x[1][0]):
    n += 1
    w('| %d | %s | `%s` | （运行时绑定） | %s |'
      % (n, p.replace('TheMainMenu > ', ''), nm, TAG.get(tag, '?')))

md = '\n'.join(out)
io.open(BASE + r'\work\menu_table.md', 'w', encoding='utf-8').write(md + '\n')

counts = {}
for nm, (p, tag, en) in runtime.items():
    counts[tag] = counts.get(tag, 0) + 1
print('rows in .lfm:', len(rows), 'runtime items:', len(runtime), 'table rows:', n)
print('tag counts:', {TAG.get(k, k): v for k, v in sorted(counts.items())})
print('added items:', [nm for nm, v in runtime.items() if v[1] == 2])
print('wrote work/menu_table.md')

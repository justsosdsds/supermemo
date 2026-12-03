# -*- coding: utf-8 -*-
"""Scan dfm_json for components with an ImageIndex, map index -> usage (form/component/hint).
Writes icons/imageindex_usage.json for the report."""
import json, os, collections

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DFM_JSON = os.path.join(ROOT, 'work', 'dfm_json')

usage = collections.defaultdict(list)   # index -> list of dicts

def prop_map(node):
    d = {}
    for k, v in node.get('props', []) or []:
        d[k] = v
    return d

def val(v):
    if isinstance(v, list) and len(v) == 2:
        return v[1]
    return v

def walk(node, form_name, form_file):
    if isinstance(node, dict):
        pm = prop_map(node)
        if 'ImageIndex' in pm:
            idx = val(pm['ImageIndex'])
            style = val(pm.get('Style')) or ''
            # tbsSeparator buttons ignore ImageIndex (leftover value) -> skip
            if isinstance(idx, int) and 'Separator' not in str(style):
                name = node.get('name')
                hint = val(pm.get('Hint')) or val(pm.get('Caption')) or ''
                cls = node.get('cls')
                usage[idx].append(dict(form=form_name, form_file=form_file,
                                       control=name, cls=cls, hint=hint))
        for c in node.get('children', []) or []:
            walk(c, form_name, form_file)
    elif isinstance(node, list):
        for c in node:
            walk(c, form_name, form_file)

for fn in sorted(os.listdir(DFM_JSON)):
    if not fn.endswith('.json'):
        continue
    data = json.load(open(os.path.join(DFM_JSON, fn), encoding='utf-8'))
    form_name = data.get('name', '?')
    walk(data, form_name, fn)

# aggregate counts
out = {}
for idx in sorted(usage):
    entries = usage[idx]
    out[idx] = dict(count=len(entries), used_in=entries)

os.makedirs(os.path.join(ROOT, 'icons'), exist_ok=True)
with open(os.path.join(ROOT, 'icons', 'imageindex_usage.json'), 'w', encoding='utf-8') as f:
    json.dump({str(k): v for k, v in out.items()}, f, indent=1, ensure_ascii=False)

# quick console summary
maxidx = max(usage) if usage else -1
print('ImageIndex values referenced (non-separator):', len(usage), ' max index:', maxidx)
over = [i for i in usage if i > 248]
print('indices > 248 (beyond 249-icon global list):', sorted(over))
# top 15 most-used
top = sorted(usage.items(), key=lambda kv: -len(kv[1]))[:15]
for idx, es in top:
    hints = [e['hint'] for e in es if e['hint']][:3]
    print('  idx %-4d x%-4d  %s' % (idx, len(es), ' | '.join(hints)))
# unused slots note
allidx = set(range(maxidx + 1))
missing = sorted(allidx - set(usage))
print('referenced but count of slots with no use (within 0..max):', len(missing), missing[:20])

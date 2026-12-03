# -*- coding: utf-8 -*-
"""Diff the ORIGINAL sm19.exe DFM-extracted toolbar (ground truth) against OUR
reconstructed .lfm (text DFM), button by button, per toolbar.

Sources:
  original: work/dfm_json/023_0.json   (binary DFM parsed from SuperMemo19_payload.exe)
  ours:     sm19src/units/uElWind.lfm  (canonical reconstruction, referenced by sm19.lpi)

Output (UTF-8 written by Python):
  work/toolbar/diff_report.txt   human-readable ordered diff
  work/toolbar/diff.json         structured
"""
import json, os, re

ORIG_JSON = r'F:\Projects\逆向\work\dfm_json\023_0.json'
OURS_LFM = r'F:\Projects\逆向\sm19src\units\uElWind.lfm'
OUT = r'F:\Projects\逆向\work\toolbar'
os.makedirs(OUT, exist_ok=True)

# ---------- parse ORIGINAL (JSON produced by dfm_to_json.py) ----------
orig = json.load(open(ORIG_JSON, encoding='utf-8'))

def oprops(node):
    return {k: v for k, (k2, v) in []}  # placeholder, replaced below

def props_map(node):
    d = {}
    for item in node.get('props', []):
        k = item[0]
        t, v = item[1][0], item[1][1]
        d[k] = v
    return d

def find_toolbars(node, path, out):
    cur = path + '/' + node.get('name', '') + ':' + node.get('cls', '')
    if node.get('cls') == 'TToolBar':
        out.append((cur, node))
    for c in node.get('children', []):
        find_toolbars(c, cur, out)

orig_toolbars = {}
find_toolbars(orig, '', [])
_ot = []
find_toolbars(orig, '', _ot)

def orig_buttons(tb):
    seq = []
    for ch in tb.get('children', []):
        p = props_map(ch)
        seq.append({
            'name': ch.get('name'),
            'cls': ch.get('cls'),
            'Caption': p.get('Caption'),
            'Hint': p.get('Hint'),
            'ImageIndex': p.get('ImageIndex'),
            'OnClick': p.get('OnClick'),
            'Style': p.get('Style'),
            'Visible': p.get('Visible'),   # None => default True (visible)
            'Enabled': p.get('Enabled'),
            'AutoSize': p.get('AutoSize'),
            'Width': p.get('Width'),
            'PopupMenu': p.get('PopupMenu'),
        })
    return seq

orig_map = {}
for tpath, tb in _ot:
    short = tpath.split('/')[-1].split(':')[0]
    orig_map[short] = {'path': tpath, 'toolbar': props_map(tb), 'buttons': orig_buttons(tb)}

# ---------- parse OURS (text .lfm) ----------
def parse_lfm(path):
    lines = open(path, encoding='utf-8').read().splitlines()
    root = {'name': None, 'cls': None, 'props': {}, 'children': []}
    stack = [(-1, root)]
    obj_re = re.compile(r'^\s*object\s+([\w\.]+)\s*:\s*(\w+)\s*$')
    end_re = re.compile(r'^\s*end\s*$')
    prop_re = re.compile(r'^\s*([\w\.]+)\s*=\s*(.*)$')
    for ln in lines:
        if not ln.strip():
            continue
        m = obj_re.match(ln)
        if m:
            ind = len(ln) - len(ln.lstrip())
            node = {'name': m.group(1), 'cls': m.group(2), 'props': {}, 'children': []}
            while stack and ind <= stack[-1][0]:
                stack.pop()
            stack[-1][1]['children'].append(node)
            stack.append((ind, node))
            continue
        if end_re.match(ln):
            if len(stack) > 1:
                stack.pop()
            continue
        m = prop_re.match(ln)
        if m and len(stack) >= 1:
            stack[-1][1]['props'][m.group(1)] = m.group(2).strip()
    return root

def strip_q(v):
    if v is None:
        return None
    v = v.strip()
    if len(v) >= 2 and v[0] == "'" and v[-1] == "'":
        return v[1:-1].replace("''", "'")
    return v

def our_buttons(tb):
    seq = []
    for ch in tb.get('children', []):
        p = ch['props']
        def g(k, d=None):
            return p[k] if k in p else d
        seq.append({
            'name': ch.get('name'),
            'cls': ch.get('cls'),
            'Caption': strip_q(g('Caption')),
            'Hint': strip_q(g('Hint')),
            'ImageIndex': (int(g('ImageIndex')) if g('ImageIndex') not in (None, '') and str(g('ImageIndex')).lstrip('-').isdigit() else g('ImageIndex')),
            'OnClick': g('OnClick'),
            'Style': g('Style'),
            'Visible': (g('Visible')),   # 'False'/'True' string or None=default True
            'Enabled': g('Enabled'),
            'AutoSize': g('AutoSize'),
            'Width': g('Width'),
            'PopupMenu': g('PopupMenu'),
        })
    return seq

our_root = parse_lfm(OURS_LFM)
our_map = {}
def find_our_toolbars(node, path, out):
    cur = path + '/' + (node.get('name') or '') + ':' + (node.get('cls') or '')
    if node.get('cls') == 'TToolBar':
        out.append((cur, node))
    for c in node.get('children', []):
        find_our_toolbars(c, cur, out)
_ot2 = []
find_our_toolbars(our_root, '', _ot2)
for tpath, tb in _ot2:
    short = tpath.split('/')[-1].split(':')[0]
    our_map[short] = {'path': tpath, 'toolbar': dict(tb.get('props', {})), 'buttons': our_buttons(tb)}

# ---------- diff ----------
FIELDS = ['cls', 'Caption', 'Hint', 'ImageIndex', 'OnClick', 'Style', 'Visible', 'AutoSize', 'PopupMenu']

def norm_visible_orig(v):
    # original DFM: None means not stored => default True (visible)
    return 'True' if v is None else ('True' if v else 'False')

def norm_visible_our(v):
    # our lfm: None means not stored => default True (visible)
    return 'True' if v is None else v

lines = []
lines.append('=== ORIGINAL sm19.exe DFM  vs  OUR sm19src/units/uElWind.lfm ===')
lines.append('original source : work/dfm_json/023_0.json (TElWind binary DFM from SuperMemo19_payload.exe)')
lines.append('ours source     : sm19src/units/uElWind.lfm (canonical, referenced by sm19.lpi)')
lines.append('')
lines.append('NOTE on Visible: original DFM stores Visible only when False; absent => True (visible).')
lines.append('                 ours stores Visible=False on many buttons (see diffs).')
lines.append('')

diffs_summary = []
for tname in ['NavBar', 'LearnBar']:
    o = orig_map.get(tname)
    u = our_map.get(tname)
    lines.append('################ TOOLBAR %s ################' % tname)
    if not o or not u:
        lines.append('  MISSING: orig=%s our=%s' % (bool(o), bool(u)))
        continue
    ob = o['buttons']; ub = u['buttons']
    lines.append('  original child count = %d ; ours child count = %d' % (len(ob), len(ub)))
    # toolbar-level prop diff
    otb = o.get('toolbar', {}); utb = u.get('toolbar', {})
    lines.append('  --- toolbar-level props ---')
    allkeys = sorted(set(list(otb.keys()) + list(utb.keys())))
    for k in allkeys:
        ov = otb.get(k); uv = utb.get(k)
        if str(ov) != str(uv):
            lines.append('       toolbar.%-18s orig=%-22r ours=%-22r  <== DIFF' % (k, ov, uv))
            diffs_summary.append((tname, -1, '(toolbar)', k, ov, uv))
    n = max(len(ob), len(ub))
    for i in range(n):
        oi = ob[i] if i < len(ob) else None
        ui = ub[i] if i < len(ub) else None
        if oi and ui:
            onm = oi['name']; unm = ui['name']
            header = '[%02d] %s' % (i, onm)
            if onm != unm:
                header += '   <-- NAME/ORDER MISMATCH (ours=%s)' % unm
            lines.append(header)
            for f in FIELDS:
                ov = oi.get(f); uv = ui.get(f)
                if f == 'Visible':
                    ov = norm_visible_orig(oi.get('Visible')); uv = norm_visible_our(ui.get('Visible'))
                if f == 'Hint':
                    # hint compare, escape
                    pass
                same = (str(ov) == str(uv))
                if not same:
                    lines.append('       %-11s orig=%-24r ours=%-24r  <== DIFF' % (f, ov, uv))
                    diffs_summary.append((tname, i, onm, f, ov, uv))
        elif oi and not ui:
            lines.append('[%02d] %s   <== MISSING IN OURS (present in original)' % (i, oi['name']))
            lines.append('       orig cls=%s cap=%r img=%s on=%s' % (oi['cls'], oi['Caption'], oi['ImageIndex'], oi['OnClick']))
            diffs_summary.append((tname, i, oi['name'], '(missing in ours)', oi.get('Caption'), None))
        else:
            lines.append('[%02d] %s   <== EXTRA IN OURS (not in original)' % (i, ui['name']))
            diffs_summary.append((tname, i, ui['name'], '(extra in ours)', None, ui.get('Caption')))
    lines.append('')

lines.append('################ SUMMARY ################')
lines.append('total field diffs (excl. name/order & missing/extra): %d' %
             sum(1 for d in diffs_summary if d[3] not in ('(missing in ours)', '(extra in ours)')))
miss = [d for d in diffs_summary if d[3] == '(missing in ours)']
extra = [d for d in diffs_summary if d[3] == '(extra in ours)']
lines.append('missing in ours: %d %s' % (len(miss), [d[2] for d in miss]))
lines.append('extra in ours  : %d %s' % (len(extra), [d[2] for d in extra]))

with open(os.path.join(OUT, 'diff_report.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(lines) + '\n')
json.dump({'summary': diffs_summary,
           'orig': orig_map, 'ours': our_map},
          open(os.path.join(OUT, 'diff.json'), 'w', encoding='utf-8'),
          ensure_ascii=False, indent=1)

print('\n'.join(lines))
print('\nwrote', os.path.join(OUT, 'diff_report.txt'))
print('wrote', os.path.join(OUT, 'diff.json'))

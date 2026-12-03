# -*- coding: utf-8 -*-
"""Extract toolbar button trees from a parsed DFM JSON (dfm_to_json output).

Walks the TElWind component tree, finds every TToolBar, and dumps each
TToolButton child in creation order with its visual/action properties.
Also reports any TToolButton whose name matches the known SM19 button set,
and any buttons whose visibility is explicitly set.

Output (all UTF-8, written by Python -- no PowerShell touching Chinese):
  work/toolbar/buttons_full.txt   readable ordered dump
  work/toolbar/buttons.json       structured
"""
import json, os, sys

SRC = r'F:\Projects\逆向\work\dfm_json\023_0.json'
OUT = r'F:\Projects\逆向\work\toolbar'
os.makedirs(OUT, exist_ok=True)

root = json.load(open(SRC, encoding='utf-8'))

# prop lookup: node['props'] is list of [name, [type, value]]
def props(node):
    d = {}
    for k, (t, v) in node.get('props', []):
        d[k] = (t, v)
    return d

def get(node, key, default=None):
    p = props(node)
    if key in p:
        return p[key][1]
    return default

def find_toolbars(node, path, out):
    cls = node.get('cls', '')
    nm = node.get('name', '')
    cur = path + '/' + nm + ':' + cls
    if cls in ('TToolBar',):
        out.append((cur, node))
    for c in node.get('children', []):
        find_toolbars(c, cur, out)

def button_props(node):
    p = props(node)
    def g(k, d=None):
        return p[k][1] if k in p else d
    return {
        'name': node.get('name'),
        'cls': node.get('cls'),
        'Caption': g('Caption'),
        'Hint': g('Hint'),
        'ImageIndex': g('ImageIndex'),
        'OnClick': g('OnClick'),
        'Style': g('Style'),
        'Visible': g('Visible'),
        'Enabled': g('Enabled'),
        'Width': g('Width'),
        'Left': g('Left'),
        'Top': g('Top'),
        'AutoSize': g('AutoSize'),
        'ShowCaption': g('ShowCaption'),
        'PopupMenu': g('PopupMenu'),
        'Grouped': g('Grouped'),
        'AllowAllUp': g('AllowAllUp'),
        'Down': g('Down'),
        'Marked': g('Marked'),
        'Wrap': g('Wrap'),
    }

toolbars = []
find_toolbars(root, '', toolbars)

lines = []
allbtn = {}
lines.append('=== TElWind DFM child tree: toolbars and buttons ===')
lines.append('root: %s (%s)' % (root.get('name'), root.get('cls')))
lines.append('toolbars found: %d' % len(toolbars))

for tpath, tb in toolbars:
    tprops = props(tb)
    lines.append('')
    lines.append('--- TOOLBAR %s ---' % tpath)
    for k in ('Images', 'List', 'ShowCaptions', 'AllowTextButtons', 'ButtonWidth',
              'ButtonHeight', 'AutoSize', 'Wrapable', 'Flat', 'ShowCaptions'):
        if k in tprops:
            lines.append('    toolbar.%s = %r' % (k, tprops[k][1]))
    btns = [c for c in tb.get('children', [])]
    lines.append('    child count = %d' % len(btns))
    seq = []
    for i, b in enumerate(btns):
        bp = button_props(b)
        seq.append(bp)
        isSep = bp.get('Style') == 'tbsSeparator'
        kind = 'SEP ' if isSep else 'BTN '
        lines.append('    [%02d] %s%-18s cls=%-10s cap=%-14r img=%-5s on=%-22s vis=%s en=%s style=%s' % (
            i, kind, bp['name'], bp['cls'], bp['Caption'], bp['ImageIndex'],
            bp['OnClick'], bp['Visible'], bp['Enabled'], bp['Style']))
        if bp.get('Hint'):
            lines.append('           hint=%r' % bp['Hint'])
    allbtn[tpath] = {'toolbar': {k: tprops[k][1] for k in tprops}, 'buttons': seq}

with open(os.path.join(OUT, 'buttons_full.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(lines) + '\n')
json.dump(allbtn, open(os.path.join(OUT, 'buttons.json'), 'w', encoding='utf-8'),
          ensure_ascii=False, indent=1)

print('\n'.join(lines))
print('\nwrote:', os.path.join(OUT, 'buttons_full.txt'))
print('wrote:', os.path.join(OUT, 'buttons.json'))

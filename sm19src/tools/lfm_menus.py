# -*- coding: utf-8 -*-
"""Parse a Lazarus .lfm and dump the TMenuItem tree (name / class / caption / OnClick).

LFM serialization for menus is plain nested `object Name: TMenuItem ... end`
blocks, so a stack-based line scanner is enough.
"""
import re
import sys
import io

OBJ_RE = re.compile(r'^\s*object\s+([\w\.]+)\s*:\s*(\w+)\s*$')
INHERIT_RE = re.compile(r'^\s*inherited\s+([\w\.]+)\s*:\s*(\w+)\s*$')
END_RE = re.compile(r'^\s*end\s*$')
PROP_RE = re.compile(r"^\s*(\w+)\s*=\s*(.*)$")


def parse(path):
    root = {'name': '<root>', 'class': '<root>', 'props': {}, 'kids': [], 'parent': None}
    stack = [root]
    with io.open(path, encoding='utf-8', errors='replace') as f:
        for no, line in enumerate(f, 1):
            m = OBJ_RE.match(line) or INHERIT_RE.match(line)
            if m:
                node = {'name': m.group(1), 'class': m.group(2), 'props': {},
                        'kids': [], 'parent': stack[-1], 'line': no}
                stack[-1]['kids'].append(node)
                stack.append(node)
                continue
            if END_RE.match(line):
                if len(stack) > 1:
                    stack.pop()
                continue
            m = PROP_RE.match(line)
            if m and len(stack) > 1:
                key, val = m.group(1), m.group(2).strip()
                if key not in stack[-1]['props']:
                    stack[-1]['props'][key] = val
    return root


def unq(s):
    s = s or ''
    if len(s) >= 2 and s[0] == "'" and s[-1] == "'":
        s = s[1:-1]
    return s


def find(node, cls):
    out = []
    for k in node['kids']:
        if k['class'] == cls:
            out.append(k)
        out.extend(find(k, cls))
    return out


def walk(node, path, out, depth):
    for k in node['kids']:
        if k['class'] != 'TMenuItem':
            continue
        cap = unq(k['props'].get('Caption', ''))
        vis = k['props'].get('Visible', 'True')
        ok = k['props'].get('OnClick', '')
        p = path + [cap]
        out.append({
            'path': ' > '.join(p),
            'depth': depth,
            'name': k['name'],
            'caption': cap,
            'onclick': ok,
            'shortcut': k['props'].get('ShortCut', ''),
            'visible': vis,
            'enabled': k['props'].get('Enabled', 'True'),
        })
        walk(k, p, out, depth + 1)


def main():
    lfm = sys.argv[1] if len(sys.argv) > 1 else 'units/uSMMain.lfm'
    root = parse(lfm)

    # the form itself is the single top-level object
    form = root['kids'][0] if root['kids'] else root
    menus = find(form, 'TMainMenu')
    print('# file: %s' % lfm)
    print('# form: %s (%s)  TMainMenu count=%d' % (form['name'], form['class'], len(menus)))
    allrows = []
    for mi in menus:
        # a TMainMenu's top level items are its direct child TMenuItems
        out = []
        walk(mi, [mi['name']], out, 1)
        print('\n## menu %s  (%d items)' % (mi['name'], len(out)))
        for r in out:
            allrows.append(r)
            print('%s%-50s | %-28s | %-30s | sc=%-6s vis=%-5s en=%s' % (
                '  ' * (r['depth'] - 1), r['path'], r['name'], r['onclick'],
                r['shortcut'] or '-', r['visible'], r['enabled']))
    print('\n# total TMenuItem: %d' % len(allrows))
    # machine readable dump for later matching
    import json
    with io.open('work/menu_table.json', 'w', encoding='utf-8') as f:
        json.dump(allrows, f, ensure_ascii=False, indent=1)
    print('# wrote work/menu_table.json')


main()

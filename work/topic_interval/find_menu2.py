# -*- coding: utf-8 -*-
"""Find which extracted DFM defines the element-window main menu (File/Edit/
Search/Learn/View/Toolkit/Window/Help) and print the &Learn submenu order."""
import os
import re

ROOT = r'F:\Projects\逆向\work\dfm_text'
WANT = ['&File', '&Edit', '&Search', '&Learn', '&View', 'Tool&kit', '&Window', '&Help']


def scan():
    hits = []
    for fn in sorted(os.listdir(ROOT)):
        if not fn.endswith('.dfm'):
            continue
        p = os.path.join(ROOT, fn)
        try:
            lines = open(p, encoding='utf-8', errors='replace').read().splitlines()
        except Exception:
            continue
        caps = {}
        for i, l in enumerate(lines):
            s = l.strip()
            if s.startswith('Caption = '):
                caps.setdefault(s, []).append(i)
        score = sum(1 for w in WANT if ("Caption = '%s'" % w.replace("'", "''")) in caps)
        if score >= 4:
            hits.append((fn, score, lines, caps))
    return hits


def main():
    for fn, score, lines, caps in scan():
        print('== %s score=%d' % (fn, score))
        for w in WANT:
            key = "Caption = '%s'" % w
            if key in caps:
                print('   %-12s at %s' % (w, [x + 1 for x in caps[key][:4]]))
        # dump the children of the &Learn item: find its line and the following
        # lines until dedent back to same indent
        for idx in caps.get("Caption = '&Learn'", []):
            # find the enclosing object line
            j = idx
            while j > 0 and not lines[j].strip().startswith('object '):
                j -= 1
            base_indent = len(lines[j]) - len(lines[j].lstrip())
            print('   --- &Learn object at %d (indent %d)' % (j + 1, base_indent))
            depth = None
            for k in range(j, min(len(lines), j + 400)):
                s = lines[k]
                st = s.strip()
                ind = len(s) - len(s.lstrip())
                if ind <= base_indent and k > j:
                    break
                if st.startswith('object '):
                    print('      %5d %s %s' % (k + 1, ' ' * (ind - base_indent), st[:110]))
                elif st.startswith('Caption = '):
                    print('            %s' % st[:110])
                elif st.startswith('ShortCut = '):
                    print('            %s' % st)


if __name__ == '__main__':
    main()

# -*- coding: utf-8 -*-
"""Dump the Win32 menu tree of the original SuperMemo 19 element window."""
import json
import os
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gui

SRC = r'C:\supermemo\systems\EXTEST'
DST = r'C:\sm19learn\P1'
SHOTS = os.path.join(HERE, 'shots')


def main():
    if os.path.isdir(DST):
        shutil.rmtree(DST)
    shutil.copytree(SRC, DST)
    if os.path.exists(SRC + '.Kno'):
        shutil.copy2(SRC + '.Kno', DST + '.Kno')
    gui.lock('acquire', purpose='menu probe')
    try:
        p, el = gui.launch(DST)
        gui.shot(el, os.path.join(SHOTS, 'P1_open.png'))
        out = {}
        for h, cl, tx in gui.windows(p.pid):
            tree = gui.menu_tree(h)
            if tree:
                out['%s|%s|0x%x' % (cl, tx[:50], h)] = tree
        json.dump(out, open(os.path.join(HERE, 'menu_tree.json'), 'w'),
                  ensure_ascii=False, indent=1)
        print('menus found for %d windows' % len(out))
        for k, tree in out.items():
            print('==', k)
            for it in tree:
                print('   ' + '  ' * it['depth'] + '%r id=%s sub=%s'
                      % (it['text'], it['id'], it['submenu']))
        gui.close(p)
    finally:
        gui.lock('release')


if __name__ == '__main__':
    main()

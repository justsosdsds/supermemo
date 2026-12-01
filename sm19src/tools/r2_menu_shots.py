# -*- coding: utf-8 -*-
"""Round-2 evidence shots: File / Edit / Learn drop-downs with a collection open.

Reuses tools/menu_shots.py capture machinery (import, do not modify).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import menu_shots as ms

ms.COLL = os.path.join(ms.WORK, 'work', 'coll', 'EXTEST_R2')
ms.COLL_REL = r'work\coll\EXTEST_R2'


def main():
    p, h = ms.start(['--mainmenu=1', '--open=' + ms.COLL])
    if not h:
        return ms.stop(p)
    ms.grab_crop((ms.WIN_X, ms.WIN_Y, ms.WIN_X + ms.WIN_W, ms.WIN_Y + ms.WIN_H),
                 'r2_00_main_window.png')
    for key, name in (('file', 'r2_01_file_open.png'),
                      ('edit', 'r2_02_edit_open.png'),
                      ('learn', 'r2_03_learn_open.png'),
                      ('search', 'r2_04_search_open.png'),
                      ('view', 'r2_05_view_open.png'),
                      ('toolkit', 'r2_06_toolkit_open.png')):
        rect = ms.open_menu_bar(h, key)
        if not rect:
            print('miss', key)
            continue
        ms.grab_crop(rect, name, pad_bottom=10, pad_right=10)
        ms.esc()
    ms.stop(p)


if __name__ == '__main__':
    main()

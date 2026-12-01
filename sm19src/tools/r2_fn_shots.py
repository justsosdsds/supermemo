# -*- coding: utf-8 -*-
"""Functional evidence: click real menu items and grab the resulting window.

For each item: start sm19 with --menuclick=ITEM (the timer clicks the real
TMenuItem), wait, grab a screen crop of the app window, kill the process.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import menu_shots as ms

ms.COLL = os.path.join(ms.WORK, 'work', 'coll', 'EXTEST_R2')

ITEMS = [
    ('MIBrowseOutstanding', 'r2_fn_01_outstanding_queue.png'),
    ('MIElementParameters', 'r2_fn_02_element_parameters.png'),
    ('Prioritydialog1', 'r2_fn_03_element_priority.png'),
    ('MITemplate', 'r2_fn_04_template_registry.png'),
    ('MIExportAsXML', 'r2_fn_05_export_xml.png'),
]


def main():
    for item, shot in ITEMS:
        p, h = ms.start(['--mainmenu=1', '--open=' + ms.COLL,
                         '--menuclick=' + item, '--menuclick-delay=1500'])
        if not h:
            print('no window for', item)
            ms.stop(p)
            continue
        time.sleep(3.5)
        ms.grab_crop((ms.WIN_X - 20, ms.WIN_Y - 20,
                      ms.WIN_X + ms.WIN_W + 400, ms.WIN_Y + ms.WIN_H + 300),
                     shot)
        ms.stop(p)
        time.sleep(0.5)


if __name__ == '__main__':
    main()

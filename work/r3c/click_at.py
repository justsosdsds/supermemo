# -*- coding: utf-8 -*-
"""Absolute screen click (for windows other than TElWind)."""
import sys
import time

sys.path.insert(0, r'F:\Projects\逆向\work\r3c')
import r3c_drive as D

if __name__ == '__main__':
    x, y = int(sys.argv[1]), int(sys.argv[2])
    btn = sys.argv[3] if len(sys.argv) > 3 else 'left'
    D.click(x, y, btn)
    time.sleep(0.8)
    D.screenshot('click_%d_%d' % (x, y))

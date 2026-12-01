# -*- coding: utf-8 -*-
"""Crop a screen region (absolute coords) to a png for close inspection."""
import sys
from PIL import ImageGrab

if __name__ == '__main__':
    x1, y1, x2, y2, out = (int(sys.argv[1]), int(sys.argv[2]),
                           int(sys.argv[3]), int(sys.argv[4]), sys.argv[5])
    img = ImageGrab.grab(all_screens=True)
    img.crop((x1, y1, x2, y2)).save(out)
    print('saved', out, (x2 - x1, y2 - y1))

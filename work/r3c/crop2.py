# -*- coding: utf-8 -*-
"""Crop + upscale a screen region."""
import sys
from PIL import ImageGrab

if __name__ == '__main__':
    x1, y1, x2, y2, scale, out = (int(sys.argv[1]), int(sys.argv[2]),
                                  int(sys.argv[3]), int(sys.argv[4]),
                                  float(sys.argv[5]), sys.argv[6])
    img = ImageGrab.grab(all_screens=True).crop((x1, y1, x2, y2))
    img = img.resize((int(img.width * scale), int(img.height * scale)))
    img.save(out)
    print('saved', out, img.size)

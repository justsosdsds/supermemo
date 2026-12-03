# -*- coding: utf-8 -*-
"""Decode the ImageList strip: color BMP + mask BMP. Render to PNG to inspect layout."""
import json, struct, os
import numpy as np
from PIL import Image

WORK = os.path.join(os.path.dirname(__file__), '..', 'work')
OUT = os.path.join(WORK, 'il_debug')
os.makedirs(OUT, exist_ok=True)

def load_il(path):
    data = json.load(open(path, encoding='utf-8'))
    out = []
    def walk(node):
        if isinstance(node, dict):
            if node.get('cls') == 'TImageList':
                out.append(node)
            for c in node.get('children', []) or []:
                walk(c)
        elif isinstance(node, list):
            for c in node:
                walk(c)
    walk(data)
    return out

def prop(node, name):
    for k, v in node.get('props', []):
        if k == name:
            return v
    return None

def bmp_size(b, off):
    w = struct.unpack('<i', b[off+18:off+22])[0]
    h = struct.unpack('<i', b[off+22:off+26])[0]
    bpp = struct.unpack('<H', b[off+28:off+30])[0]
    offbits = struct.unpack('<I', b[off+10:off+14])[0]
    abs_h = abs(h)
    if bpp == 32:
        row = w*4
    elif bpp == 24:
        row = (w*3+3)//4*4
    elif bpp == 1:
        row = ((w+31)//32)*4
    else:
        row = ((w*bpp+31)//32)*4
    px = row*abs_h
    return dict(w=w, h=h, abs_h=abs_h, bpp=bpp, offbits=offbits, px=px, total=offbits+px)

def decode_bmp(b, off):
    info = bmp_size(b, off)
    offbits = info['offbits']; w = info['w']; h = info['h']; abs_h = info['abs_h']; bpp = info['bpp']
    px = off + offbits
    if bpp == 32:
        row = w*4
        arr = np.frombuffer(b, dtype=np.uint8, count=row*abs_h, offset=px).reshape(abs_h, row)
        arr = arr.reshape(abs_h, w, 4)
        if h > 0:  # bottom-up
            arr = arr[::-1]
        rgba = np.zeros((abs_h, w, 4), np.uint8)
        rgba[...,0] = arr[...,2]  # R
        rgba[...,1] = arr[...,1]  # G
        rgba[...,2] = arr[...,0]  # B
        rgba[...,3] = arr[...,3]  # A (may be 0)
        return rgba, info
    elif bpp == 1:
        row = ((w+31)//32)*4
        bits = np.frombuffer(b, dtype=np.uint8, count=row*abs_h, offset=px).reshape(abs_h, row)
        if h > 0:
            bits = bits[::-1]
        # unpack bits: MSB first; bit=1 => transparent
        out = np.zeros((abs_h, w), np.uint8)
        for yy in range(abs_h):
            for xx in range(w):
                byte = bits[yy, xx//8]
                bit = (byte >> (7-(xx%8))) & 1
                out[yy, xx] = bit
        return out, info
    else:
        raise ValueError('bpp %d' % bpp)

for name in ['001_0.json', '023_0.json']:
    p = os.path.join(WORK, 'dfm_json', name)
    for il in load_il(p):
        hexv = prop(il, 'Bitmap')
        raw = bytes.fromhex(hexv[1])
        # find all BM offsets
        bms = []
        i = 0
        while True:
            j = raw.find(b'BM', i)
            if j < 0:
                break
            bms.append(j)
            i = j+1
        print('='*60)
        print(name, 'Bitmap len', len(raw), 'BM offsets', bms)
        # decode first (color)
        off0 = bms[0]
        rgba, info = decode_bmp(raw, off0)
        print('  color BMP', info, 'alpha min/max', rgba[...,3].min(), rgba[...,3].max(), 'nonzero-alpha', int((rgba[...,3]>0).sum()))
        Image.fromarray(rgba, 'RGBA').save(os.path.join(OUT, name.replace('.json','')+'_color.png'))
        # decode mask (second BM) if present
        if len(bms) > 1:
            off1 = bms[1]
            minfo = bmp_size(raw, off1)
            print('  second BMP at', off1, minfo)
            if minfo['bpp'] == 1:
                mask, _ = decode_bmp(raw, off1)
                print('  mask unique', np.unique(mask), 'ones(transparent)', int(mask.sum()))
                # visualize mask
                mvis = (mask*255).astype(np.uint8)
                Image.fromarray(mvis, 'L').save(os.path.join(OUT, name.replace('.json','')+'_mask.png'))
        # save raw region around second bm for hex inspection
        if len(bms) > 1:
            seg = raw[bms[1]:bms[1]+80]
            print('  mask hdr hex:', seg.hex())

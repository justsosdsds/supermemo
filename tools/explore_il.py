# -*- coding: utf-8 -*-
"""Explore Delphi TImageList Bitmap (DFM binary) format and decode the strip."""
import json, struct, sys, os

WORK = os.path.join(os.path.dirname(__file__), '..', 'work')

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

def parse_il_header(b):
    # b: raw bytes of Bitmap property
    # find BM
    bm = b.find(b'BM')
    magic = b[0:2]
    ver = b[2:4]
    count = struct.unpack('<H', b[4:6])[0]
    f6 = struct.unpack('<H', b[6:8])[0]
    f8 = struct.unpack('<H', b[8:10])[0]
    w = struct.unpack('<H', b[10:12])[0]
    h = struct.unpack('<H', b[12:14])[0]
    return dict(total=len(b), magic=magic, ver=ver, count=count, f6=f6, f8=f8,
                w=w, h=h, bm_offset=bm)

def parse_bmp(b, off):
    # BITMAPFILEHEADER 14 + BITMAPINFOHEADER
    ftype = b[off:off+2]
    fsize = struct.unpack('<I', b[off+2:off+6])[0]
    offbits = struct.unpack('<I', b[off+10:off+14])[0]
    bi = off+14
    bisize = struct.unpack('<I', b[bi:bi+4])[0]
    bw = struct.unpack('<i', b[bi+4:bi+8])[0]
    bh = struct.unpack('<i', b[bi+8:bi+12])[0]
    planes = struct.unpack('<H', b[bi+12:bi+14])[0]
    bpp = struct.unpack('<H', b[bi+14:bi+16])[0]
    comp = struct.unpack('<I', b[bi+16:bi+20])[0]
    return dict(ftype=ftype, fsize=fsize, offbits=offbits, bisize=bisize,
                w=bw, h=bh, planes=planes, bpp=bpp, comp=comp, header_start=off)

for name in ['001_0.json', '023_0.json']:
    p = os.path.join(WORK, 'dfm_json', name)
    for il in load_il(p):
        hexv = prop(il, 'Bitmap')
        wdt = prop(il, 'Width'); hgt = prop(il, 'Height')
        print('='*60)
        print(name, 'TImageList', il.get('name'))
        print('  Width prop:', wdt, ' Height prop:', hgt)
        if not hexv:
            print('  NO Bitmap prop')
            continue
        raw = bytes.fromhex(hexv[1])
        hdr = parse_il_header(raw)
        print('  IL header:', hdr)
        bmp = parse_bmp(raw, hdr['bm_offset'])
        print('  BMP header:', bmp)
        print('  bytes after BM:', len(raw) - hdr['bm_offset'])
        # count icons fit
        if hdr['w'] and hdr['h']:
            cols = bmp['w'] // hdr['w']
            rows = bmp['h'] // hdr['h']
            print('  grid cols=%d rows=%d slots=%d (count=%d)' % (cols, rows, cols*rows, hdr['count']))

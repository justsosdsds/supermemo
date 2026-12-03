# -*- coding: utf-8 -*-
"""
Extract icons from SuperMemo 19 (sm19.exe) Delphi TImageList DFM data.

Source of truth: work/dfm_json/*.json  (DFM forms parsed from the exe).
Each TImageList has a `Bitmap` binary property laid out as:
    [28-byte IL header][color BMP 32bpp bottom-up][AND-mask BMP 1bpp bottom-up]
The strip is a grid of `cols = colorW/iconW` columns, row-major (L->R, T->B).
Icon ImageIndex == slot index in that row-major order.

Outputs (relative to F:\\Projects\\逆向):
    icons/<list>/png/NNN.png        RGBA, transparent background  (viewing)
    icons/<list>/bmp/NNN.bmp        32bpp BGRA, alpha = mask       (Delphi/Lazarus)
    icons/<list>/strip_color.png    decoded full color strip
    icons/<list>/strip_mask.png     decoded full AND mask (white=transparent)
    icons/<list>/sprite_sheet.png   labeled preview grid
    icons/<list>/index_map.json     ImageIndex -> file, size, palette info
"""
import json, struct, os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DFM_JSON = os.path.join(ROOT, 'work', 'dfm_json')
OUTROOT = os.path.join(ROOT, 'icons')

# which dfm form / list to treat as which name
LIST_META = {
    '001_0.json': ('AboutBox_ImageList1', 'AboutBox.ImageList1  (global toolbar list)'),
    '023_0.json': ('ImageList_32', 'Secondary 32x32 ImageList'),
}


def load_ilmats(path):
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


def bmp_info(b, off):
    w = struct.unpack('<i', b[off + 18:off + 22])[0]
    h = struct.unpack('<i', b[off + 22:off + 26])[0]
    bpp = struct.unpack('<H', b[off + 28:off + 30])[0]
    offbits = struct.unpack('<I', b[off + 10:off + 14])[0]
    abs_h = abs(h)
    if bpp == 32:
        row = w * 4
    elif bpp == 24:
        row = (w * 3 + 3) // 4 * 4
    elif bpp == 1:
        row = ((w + 31) // 32) * 4
    else:
        row = ((w * bpp + 31) // 32) * 4
    px = row * abs_h
    return dict(w=w, h=h, abs_h=abs_h, bpp=bpp, offbits=offbits, row=row,
                px=px, total=offbits + px)


def decode_color(b, off):
    info = bmp_info(b, off)
    w, abs_h, offbits = info['w'], info['abs_h'], info['offbits']
    row = w * 4
    arr = np.frombuffer(b, dtype=np.uint8, count=row * abs_h, offset=off + offbits)
    arr = arr.reshape(abs_h, w, 4)
    if info['h'] > 0:
        arr = arr[::-1]              # bottom-up -> top-down
    rgba = np.empty((abs_h, w, 4), np.uint8)
    rgba[..., 0] = arr[..., 2]       # R
    rgba[..., 1] = arr[..., 1]       # G
    rgba[..., 2] = arr[..., 0]       # B
    rgba[..., 3] = arr[..., 3]       # A (may be 0)
    return rgba, info


def decode_mask(b, off):
    info = bmp_info(b, off)
    w, abs_h, offbits = info['w'], info['abs_h'], info['offbits']
    row = ((w + 31) // 32) * 4
    bits = np.frombuffer(b, dtype=np.uint8, count=row * abs_h, offset=off + offbits)
    bits = bits.reshape(abs_h, row)
    if info['h'] > 0:
        bits = bits[::-1]
    # MSB first, bit=1 => transparent
    shifts = np.arange(7, -1, -1)
    out = np.zeros((abs_h, w), np.uint8)
    for byte_i in range((w + 7) // 8):
        col = bits[:, byte_i]
        for bit in range(8):
            x = byte_i * 8 + bit
            if x < w:
                out[:, x] = (col >> (7 - bit)) & 1
    return out, info


def write_bmp32(path, rgba):
    """Write a 32bpp BGRA BMP (bottom-up) carrying the alpha channel."""
    h, w = rgba.shape[:2]
    px = np.zeros((h, w, 4), np.uint8)
    px[..., 0] = rgba[..., 2]   # B
    px[..., 1] = rgba[..., 1]   # G
    px[..., 2] = rgba[..., 0]   # R
    px[..., 3] = rgba[..., 3]   # A
    px = px[::-1]               # bottom-up
    data = px.tobytes()
    file_size = 14 + 40 + len(data)
    hdr = struct.pack('<2sIHHI', b'BM', file_size, 0, 0, 54)
    info = struct.pack('<IiiHHIIiiII', 40, w, h, 1, 32, 0, len(data), 0, 0, 0, 0)
    with open(path, 'wb') as f:
        f.write(hdr + info + data)


def main():
    for fname, (listname, desc) in LIST_META.items():
        path = os.path.join(DFM_JSON, fname)
        ils = load_ilmats(path)
        if not ils:
            print('!! no TImageList in', fname)
            continue
        il = ils[0]
        hexv = prop(il, 'Bitmap')
        raw = bytes.fromhex(hexv[1])

        # IL header
        count = struct.unpack('<H', raw[4:6])[0]
        icon_w = struct.unpack('<H', raw[10:12])[0]
        icon_h = struct.unpack('<H', raw[12:14])[0]

        # color BMP at offset 28
        c_off = 28
        rgba, cinfo = decode_color(raw, c_off)
        m_off = c_off + cinfo['total']
        # verify mask BM
        assert raw[m_off:m_off + 2] == b'BM', 'mask not found at %d' % m_off
        mask, minfo = decode_mask(raw, m_off)

        cols = cinfo['w'] // icon_w
        rows = cinfo['h'] // icon_h
        print('%s: count=%d icon=%dx%d strip=%dx%d cols=%d rows=%d slots=%d' %
              (listname, count, icon_w, icon_h, cinfo['w'], cinfo['h'], cols, rows, cols * rows))

        # output dirs
        o = os.path.join(OUTROOT, listname)
        png_dir = os.path.join(o, 'png')
        bmp_dir = os.path.join(o, 'bmp')
        os.makedirs(png_dir, exist_ok=True)
        os.makedirs(bmp_dir, exist_ok=True)

        # save strips
        Image.fromarray(rgba, 'RGBA').save(os.path.join(o, 'strip_color.png'))
        Image.fromarray((mask * 255).astype(np.uint8), 'L').save(os.path.join(o, 'strip_mask.png'))

        index_map = []
        icons = []  # rgba arrays for sprite sheet
        for idx in range(count):
            r = idx // cols
            c = idx % cols
            y0 = r * icon_h
            x0 = c * icon_w
            ic = rgba[y0:y0 + icon_h, x0:x0 + icon_w].copy()
            mk = mask[y0:y0 + icon_h, x0:x0 + icon_w]
            # Transparency comes from the 1bpp AND mask (1 = transparent).
            alpha = np.where(mk == 1, 0, 255).astype(np.uint8)
            ic[..., 3] = alpha
            icons.append(ic)

            png_name = '%03d.png' % idx
            bmp_name = '%03d.bmp' % idx
            Image.fromarray(ic, 'RGBA').save(os.path.join(png_dir, png_name))
            write_bmp32(os.path.join(bmp_dir, bmp_name), ic)

            opaque = int((alpha > 0).sum())
            index_map.append(dict(index=idx, width=icon_w, height=icon_h,
                                  png='icons/%s/png/%s' % (listname, png_name),
                                  bmp='icons/%s/bmp/%s' % (listname, bmp_name),
                                  opaque_pixels=opaque))

        with open(os.path.join(o, 'index_map.json'), 'w', encoding='utf-8') as f:
            json.dump(dict(list=listname, description=desc, count=count,
                           icon_width=icon_w, icon_height=icon_h, cols=cols,
                           rows=rows, items=index_map), f, indent=1)

        # ---- sprite sheet with labels ----
        scale = 3 if icon_w <= 16 else 2
        pad = 2
        cell_w = icon_w * scale + pad * 2
        cell_h = icon_h * scale + pad * 2 + 10   # + label row
        sheet_cols = 20
        sheet_rows = (count + sheet_cols - 1) // sheet_cols
        sheet = Image.new('RGB', (sheet_cols * cell_w, sheet_rows * cell_h), (210, 210, 215))
        dr = ImageDraw.Draw(sheet)
        try:
            font = ImageFont.truetype('arial.ttf', 9)
        except Exception:
            font = ImageFont.load_default()
        # checkerboard for transparency inside each cell
        for idx, ic in enumerate(icons):
            rr = idx // sheet_cols
            cc = idx % sheet_cols
            cx = cc * cell_w
            cy = rr * cell_h
            # checker background
            for yy in range(icon_h * scale):
                for xx in range(icon_w * scale):
                    bx = cx + pad + xx
                    by = cy + pad + yy
                    checker = (255, 255, 255) if ((xx // 3 + yy // 3) % 2 == 0) else (225, 225, 225)
                    sheet.putpixel((bx, by), checker)
            up = Image.fromarray(ic, 'RGBA').resize((icon_w * scale, icon_h * scale), Image.NEAREST)
            sheet.paste(up, (cx + pad, cy + pad), up)
            dr.text((cx + 2, cy + pad + icon_h * scale + 1), str(idx), fill=(30, 30, 30), font=font)
        sheet.save(os.path.join(o, 'sprite_sheet.png'))
        print('  saved %d icons -> %s' % (count, o))


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tools/corpus/gen_corpus.py
=====================================================================
HTML / EPUB 高保真还原度测试文档集生成器（纯标准库，可重现、幂等）
=====================================================================

用法（在仓库任意目录）：

    python tools/corpus/gen_corpus.py

默认输出：<repo>/testdata/corpus/
可用 ``--out DIR`` 指定别的输出目录（测试默认仍读 testdata/corpus）。

设计约定
--------
* 只用 Python 标准库（zipfile / zlib / struct），不依赖 Pillow / fontTools。
* 幂等：ZIP 条目时间戳固定为 1980-01-01，条目顺序固定，deflate 级别固定，
  PNG 的 zlib 流用 stored 块（level=0），因此同一 Python/zlib 大版本下重复
  生成得到逐字节相同的文件。脚本最后打印 SHA-256，可直接对比两次输出。
* 输出目录每次先整体删除再重建，避免历史残留文件污染清单。
* 内容全部为**公有领域古诗文**或**自制测试文本**，不含任何受版权保护的正文。
* 每个文档都是真实可被阅读器打开的最小结构（EPUB 2/3、XHTML、CSS、PNG、
  SVG、TTF），不是为了骗过解析器的空壳；但字体是“合成单字形 TTF”，
  图片是程序生成的色块图，MP3 是占位字节——这些局限写在 README 里。

生成清单
--------
01 EPUB3 流式（nav 多级目录 / CSS / PNG / SVG / 脚注）
02 EPUB2 流式（NCX 多级目录，内容同 01）
03 固定版式 EPUB（rendition:layout=pre-paginated）
04 中文竖排（writing-mode: vertical-rl）
05 注音（ruby / rt / rb / rp）
06 内嵌字体（@font-face + 真实合成 TTF）
07 复杂表格（rowspan / colspan / 嵌套表 / thead / tfoot）
08 MathML（分式 / 根号 / 上下标 / 求和）
09 LaTeX 公式（MathJax CDN，明确标注“需要网络”）
10 SVG（内联 SVG + 外部 SVG + PNG）
11 脚注与跨章节链接（章内 #fn / 章间 ch2#sec）
12 HTML 本地关联资源（HTML + CSS + PNG + SVG + TTF，全相对路径）
13 长章节（单章正文 ≥ 200 KB）
14 大型电子书（36 章，验证加载/切换性能）
15 恶劣输入（GB18030 / UTF-16 BOM / UTF-8 BOM、缺 CSS、坏图片、超长行、深层嵌套、中文文件名、不可播放音频）
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import shutil
import struct
import sys
import zipfile
import zlib
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUT = REPO_ROOT / "testdata" / "corpus"
ZIP_DATE = (1980, 1, 1, 0, 0, 0)
UTF8 = "utf-8"


# =====================================================================
#  小工具
# =====================================================================

def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def u16(v: int) -> bytes:
    return struct.pack(">H", v & 0xFFFF)


def s16(v: int) -> bytes:
    return struct.pack(">h", v)


def u32(v: int) -> bytes:
    return struct.pack(">I", v & 0xFFFFFFFF)


def png_rgb(width: int, height: int, pixel) -> bytes:
    """生成 8 位 RGB PNG。pixel(x, y) -> (r, g, b)。zlib level=0 保证字节稳定。"""
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type 0 (None)
        for x in range(width):
            raw.extend(pixel(x, y))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (u32(len(data)) + tag + data
                + u32(zlib.crc32(tag + data) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(bytes(raw), 0))
            + chunk(b"IEND", b""))


# =====================================================================
#  合成 TTF（单字形：U+4E00 → 实心矩形）
# =====================================================================
# 这不是从商业字体裁出来的字节，而是按 OpenType 表结构手工拼出来的最小字体：
#   head / hhea / maxp / cmap / loca / glyf / hmtx / name / post / OS/2
# 共 10 张表，2 个字形（.notdef + 一个实心方块），cmap 把 U+4E00 映射到方块。
# 表校验和与 head.checkSumAdjustment 都按规范计算，供“真实字体文件”落地测试
# 使用；它没有经过字体引擎的完整验证（见 README 的局限说明）。

def _table_checksum(data: bytes) -> int:
    padded = data + b"\x00" * ((4 - len(data) % 4) % 4)
    total = 0
    for i in range(0, len(padded), 4):
        total = (total + struct.unpack(">I", padded[i:i + 4])[0]) & 0xFFFFFFFF
    return total


def make_ttf() -> bytes:
    # glyf: 0 = .notdef（无轮廓），1 = 600x800 实心矩形（4 个 on-curve 点）
    g0 = s16(0) + s16(0) + s16(0) + s16(0) + s16(0)          # 10 B
    g1 = (s16(1) + s16(0) + s16(0) + s16(600) + s16(800)      # 10 B
          + u16(3) + u16(0)                                   # endPts / instrLen
          + bytes([0x01, 0x01, 0x01, 0x01])                   # flags
          + s16(0) + s16(600) + s16(0) + s16(-600)            # x deltas
          + s16(0) + s16(0) + s16(800) + s16(0))              # y deltas
    glyf = g0 + g1                                             # 44 B
    loca = u16(0) + u16(10 // 2) + u16(44 // 2)                # short loca

    hmtx = u16(600) + s16(0)

    head = (u32(0x00010000) + u32(0x00010000) + u32(0) + u32(0x5F0F3CF5)
            + u16(0x0003) + u16(1000)
            + b"\x00" * 16                                    # created / modified
            + s16(0) + s16(0) + s16(600) + s16(800)           # bbox
            + u16(0) + u16(8) + s16(2) + s16(0) + s16(0))
    assert len(head) == 54

    hhea = (u32(0x00010000) + s16(800) + s16(-200) + s16(0) + u16(600)
            + s16(0) + s16(0) + s16(600) + s16(1) + s16(0) + s16(0)
            + b"\x00" * 8 + s16(0) + u16(1))
    assert len(hhea) == 36

    maxp = (u32(0x00010000) + u16(2) + u16(4) + u16(1) + u16(0) + u16(0)
            + u16(1) + u16(0) + u16(0) + u16(0) + u16(0) + u16(0)
            + u16(0) + u16(0) + u16(0))
    assert len(maxp) == 32

    sub = (u16(4) + u16(32) + u16(0) + u16(4) + u16(4) + u16(1) + u16(0)
           + u16(0x4E00) + u16(0xFFFF) + u16(0)
           + u16(0x4E00) + u16(0xFFFF)
           + u16((1 - 0x4E00) & 0xFFFF) + u16(1)
           + u16(0) + u16(0))
    assert len(sub) == 32
    cmap = u16(0) + u16(1) + u16(3) + u16(1) + u32(12) + sub
    assert len(cmap) == 44

    family = "SMCorpusSans".encode("utf-16-be")
    subfamily = "Regular".encode("utf-16-be")
    name = (u16(0) + u16(2) + u16(30)
            + struct.pack(">HHHHHH", 3, 1, 0x0409, 1, len(family), 0)
            + struct.pack(">HHHHHH", 3, 1, 0x0409, 2, len(subfamily), len(family))
            + family + subfamily)

    post = (u32(0x00030000) + u32(0) + s16(-100) + s16(50) + u32(0)
            + u32(0) * 4)

    os2 = (u16(3) + u16(600) + u16(400) + u16(5) + u16(0)
           + u16(650) + u16(600) + u16(0) + u16(75)
           + u16(650) + u16(600) + u16(0) + u16(350)
           + u16(50) + u16(250) + s16(0)
           + bytes([2, 0, 0, 0, 0, 0, 0, 0, 0, 0])           # panose
           + u32(1) + u32(0) + u32(0) + u32(0)                # unicode ranges
           + b"SMC "                                          # vendor
           + u16(0x0040) + u16(0x0020) + u16(0x4E00)
           + s16(800) + s16(-200) + s16(0) + u16(800) + u16(200)
           + u32(1) + u32(0)                                  # codepage ranges
           + s16(500) + s16(700) + u16(0) + u16(32) + u16(1))
    assert len(os2) == 96

    tables = {
        b"OS/2": os2,
        b"cmap": cmap,
        b"glyf": glyf,
        b"head": head,
        b"hhea": hhea,
        b"hmtx": hmtx,
        b"loca": loca,
        b"maxp": maxp,
        b"name": name,
        b"post": post,
    }
    tags = sorted(tables)
    num = len(tags)
    search_range = 16 * (1 << (num.bit_length() - 1))
    entry_selector = num.bit_length() - 1
    range_shift = num * 16 - search_range

    directory = bytearray()
    body = bytearray()
    offset = 12 + 16 * num
    head_offset = -1
    for tag in tags:
        data = tables[tag]
        if tag == b"head":
            head_offset = offset
        directory += tag + u32(_table_checksum(data)) + u32(offset) + u32(len(data))
        body += data + b"\x00" * ((4 - len(data) % 4) % 4)
        offset += len(data) + ((4 - len(data) % 4) % 4)

    font = (u32(0x00010000) + u16(num) + u16(search_range)
            + u16(entry_selector) + u16(range_shift) + bytes(directory) + bytes(body))
    assert head_offset > 0
    adjustment = (0xB1B0AFBA - _table_checksum(font)) & 0xFFFFFFFF
    font = font[:head_offset + 8] + u32(adjustment) + font[head_offset + 12:]
    return font


# =====================================================================
#  EPUB / XHTML / OPF 构造
# =====================================================================

def epub_bytes(entries) -> bytes:
    """entries: [(zip 内路径, bytes)]，按给定顺序写入；mimetype 永远第一个且 stored。"""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        def put(name: str, data: bytes, stored: bool = False) -> None:
            zi = zipfile.ZipInfo(name, date_time=ZIP_DATE)
            zi.create_system = 0
            zi.external_attr = 0o600 << 16
            if stored:
                zi.compress_type = zipfile.ZIP_STORED
                zi.CRC = zlib.crc32(data) & 0xFFFFFFFF
                zi.file_size = len(data)
                zi.compress_size = len(data)
                zf.writestr(zi, data)
            else:
                zi.compress_type = zipfile.ZIP_DEFLATED
                zf.writestr(zi, data, compresslevel=9)

        put("mimetype", b"application/epub+zip", stored=True)
        for name, data in entries:
            put(name, data)
    return buf.getvalue()


CONTAINER_XML = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
"""


def opf_doc(version: str, title: str, ident: str, items, spine,
            meta_extra: str = "", spine_toc: str = "") -> str:
    manifest = "\n".join(
        '    <item id="%s" href="%s" media-type="%s"%s/>'
        % (i["id"], i["href"], i["media"],
           (' properties="%s"' % i["props"]) if i.get("props") else "")
        for i in items
    )
    spine_lines = "\n".join('    <itemref idref="%s"/>' % s for s in spine)
    toc_attr = ' toc="%s"' % spine_toc if spine_toc else ""
    return """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="%s" unique-identifier="bookid" xml:lang="zh">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>%s</dc:title>
    <dc:language>zh-CN</dc:language>
    <dc:identifier id="bookid">%s</dc:identifier>
    <dc:creator>公有领域 / 自制测试内容</dc:creator>
%s
  </metadata>
  <manifest>
%s
  </manifest>
  <spine%s>
%s
  </spine>
</package>
""" % (version, title, ident, meta_extra, manifest, toc_attr, spine_lines)


def nav_xhtml(inner: str, title: str = "目录") -> str:
    return """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>%s</title></head>
<body>
<nav epub:type="toc">
<h1>%s</h1>
<ol>
%s
</ol>
</nav>
</body>
</html>
""" % (title, title, inner)


ENC_LABEL = {
    "utf-8": "UTF-8",
    "utf-8-bom": "UTF-8",
    "utf-16le-bom": "UTF-16",
    "gb18030": "GB18030",
}


def encode_page(text: str, encoding: str) -> bytes:
    if encoding == "utf-8":
        return text.encode("utf-8")
    if encoding == "utf-8-bom":
        return b"\xef\xbb\xbf" + text.encode("utf-8")
    if encoding == "utf-16le-bom":
        return b"\xff\xfe" + text.encode("utf-16-le")
    if encoding == "gb18030":
        return text.encode("gb18030")
    raise ValueError(encoding)


def xhtml(title: str, body: str, encoding: str = "utf-8", head: str = "") -> bytes:
    text = (
        '<?xml version="1.0" encoding="%s"?>\n' % ENC_LABEL[encoding]
        + '<!DOCTYPE html>\n'
        + '<html xmlns="http://www.w3.org/1999/xhtml" '
          'xmlns:epub="http://www.idpf.org/2007/ops">\n'
        + '<head>\n<title>%s</title>\n%s</head>\n' % (title, head)
        + '<body>\n%s\n</body>\n</html>\n' % body
    )
    return encode_page(text, encoding)


# =====================================================================
#  公共素材
# =====================================================================

CSS_BOOK = """@charset "UTF-8";
html { font-size: 100%; }
body { font-family: "Songti SC", "Noto Serif SC", serif; line-height: 1.9;
       margin: 1.5em; color: #222; }
h1 { font-size: 1.5em; border-bottom: 1px solid #ccc; padding-bottom: .3em; }
.poem { text-indent: 0; text-align: center; font-size: 1.15em; letter-spacing: .08em; }
figure { margin: 1em 0; text-align: center; }
figcaption { font-size: .85em; color: #666; }
aside[epub|type~="footnote"] { font-size: .9em; color: #444; border-top: 1px dashed #bbb; }
"""

SVG_DIAGRAM = """<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="320" height="160" viewBox="0 0 320 160">
  <defs>
    <linearGradient id="grad" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#457b9d"/>
      <stop offset="1" stop-color="#e63946"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="320" height="160" rx="12" fill="url(#grad)"/>
  <circle cx="80" cy="80" r="44" fill="#f1faee" opacity="0.85"/>
  <rect x="160" y="48" width="120" height="64" fill="#1d3557" opacity="0.75"/>
  <text x="80" y="86" font-size="16" text-anchor="middle" fill="#1d3557">SVG 外部文件</text>
</svg>
"""

POEM_JINGYESI = "床前明月光，疑是地上霜。<br/>举头望明月，低头思故乡。"
POEM_DENGGUAN = "白日依山尽，黄河入海流。<br/>欲穷千里目，更上一层楼。"
POEM_CHUNXIAO = "春眠不觉晓，处处闻啼鸟。<br/>夜来风雨声，花落知多少。"
POEM_JIANGXUE = "千山鸟飞绝，万径人踪灭。<br/>孤舟蓑笠翁，独钓寒江雪。"


# =====================================================================
#  文档 01：EPUB3 流式
# =====================================================================

def doc01():
    entries = []
    opf = opf_doc(
        "3.0",
        "古诗十九首选·测试集（EPUB3）",
        "urn:uuid:sm-corpus-01",
        [
            {"id": "nav", "href": "nav.xhtml", "media": "application/xhtml+xml", "props": "nav"},
            {"id": "ch1", "href": "Text/ch1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/ch2.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch3", "href": "Text/ch3.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/book.css", "media": "text/css"},
            {"id": "cover", "href": "Images/cover.png", "media": "image/png", "props": "cover-image"},
            {"id": "diagram", "href": "Images/diagram.svg", "media": "image/svg+xml"},
        ],
        ["ch1", "ch2", "ch3"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/ch1.xhtml">第一章 静夜思</a>
        <ol>
          <li><a href="Text/ch2.xhtml">第二章 登鹳雀楼</a>
            <ol>
              <li><a href="Text/ch3.xhtml">第三章 春晓</a>
                <ol>
                  <li><a href="Text/ch3.xhtml#s1">3.1 江雪（同页小节）</a></li>
                </ol>
              </li>
            </ol>
          </li>
        </ol>
      </li>""")
    ch1 = xhtml("第一章 静夜思", """<h1 id="top">第一章 静夜思</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<p>说明：本诗为李白《静夜思》，属公有领域作品。本页用于检验 EPUB 导入的
章节、样式、图片与脚注结构是否被完整保留。<sup><a epub:type="noteref"
href="#fn1" id="fnref1">[1]</a></sup></p>
<figure><img src="../Images/cover.png" alt="封面色块"/><figcaption>图 1：程序生成的封面图</figcaption></figure>
<aside epub:type="footnote" id="fn1"><p>[1] 脚注：本测试文档中的“脚注”是自制说明文字。</p></aside>
<p><a href="ch2.xhtml">下一章：登鹳雀楼</a></p>""" % POEM_JINGYESI)
    ch2 = xhtml("第二章 登鹳雀楼", """<h1>第二章 登鹳雀楼</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<p><img src="../Images/diagram.svg" alt="外部 SVG 示意图"/></p>
<p>本章用于验证目录第二级与 SVG 资源落地。</p>""" % POEM_DENGGUAN)
    ch3 = xhtml("第三章 春晓", """<h1>第三章 春晓</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<section id="s1">
<h2>3.1 江雪</h2>
<p class="poem">%s</p>
</section>
<p>本章用于验证 nav 目录的第三级与“同页小节锚点”。</p>""" % (POEM_CHUNXIAO, POEM_JIANGXUE))
    cover = png_rgb(64, 64, lambda x, y: (200 - y * 2, 60 + x * 2, 90 + (x + y)))
    entries += [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/ch1.xhtml", ch1),
        ("OEBPS/Text/ch2.xhtml", ch2),
        ("OEBPS/Text/ch3.xhtml", ch3),
        ("OEBPS/Styles/book.css", CSS_BOOK.encode("utf-8")),
        ("OEBPS/Images/cover.png", cover),
        ("OEBPS/Images/diagram.svg", SVG_DIAGRAM.encode("utf-8")),
    ]
    return {
        "id": 1, "name": "01_epub3_flow.epub", "kind": "epub",
        "description": "EPUB3 流式：nav 多级目录（3 级 + 同页小节）、CSS、PNG、外部 SVG、脚注",
        "chapters": 3,
        "chapter_titles": ["第一章 静夜思", "第二章 登鹳雀楼", "第三章 春晓"],
        "files": [("01_epub3_flow.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 02：EPUB2 流式（NCX）
# =====================================================================

def doc02():
    opf = opf_doc(
        "2.0",
        "古诗十九首选·测试集（EPUB2）",
        "urn:uuid:sm-corpus-02",
        [
            {"id": "ncx", "href": "toc.ncx", "media": "application/x-dtbncx+xml"},
            {"id": "ch1", "href": "Text/ch1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/ch2.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch3", "href": "Text/ch3.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/book.css", "media": "text/css"},
            {"id": "cover", "href": "Images/cover.png", "media": "image/png"},
            {"id": "diagram", "href": "Images/diagram.svg", "media": "image/svg+xml"},
        ],
        ["ch1", "ch2", "ch3"],
        meta_extra='    <meta name="cover" content="cover"/>',
        spine_toc="ncx",
    )
    ncx = """<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="urn:uuid:sm-corpus-02"/></head>
  <docTitle><text>古诗十九首选·测试集（EPUB2）</text></docTitle>
  <navMap>
    <navPoint id="n1" playOrder="1">
      <navLabel><text>第一章 静夜思</text></navLabel>
      <content src="Text/ch1.xhtml"/>
      <navPoint id="n2" playOrder="2">
        <navLabel><text>第二章 登鹳雀楼</text></navLabel>
        <content src="Text/ch2.xhtml"/>
        <navPoint id="n3" playOrder="3">
          <navLabel><text>第三章 春晓</text></navLabel>
          <content src="Text/ch3.xhtml"/>
          <navPoint id="n4" playOrder="4">
            <navLabel><text>3.1 江雪（同页小节）</text></navLabel>
            <content src="Text/ch3.xhtml#s1"/>
          </navPoint>
        </navPoint>
      </navPoint>
    </navPoint>
  </navMap>
</ncx>
"""
    ch1 = xhtml("第一章 静夜思", """<h1 id="top">第一章 静夜思</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<p>说明：本诗为李白《静夜思》，属公有领域作品。本页用于检验 EPUB 导入的
章节、样式、图片与脚注结构是否被完整保留。<sup><a epub:type="noteref"
href="#fn1" id="fnref1">[1]</a></sup></p>
<figure><img src="../Images/cover.png" alt="封面色块"/><figcaption>图 1：程序生成的封面图</figcaption></figure>
<aside epub:type="footnote" id="fn1"><p>[1] 脚注：本测试文档中的“脚注”是自制说明文字。</p></aside>
<p><a href="ch2.xhtml">下一章：登鹳雀楼</a></p>""" % POEM_JINGYESI)
    ch2 = xhtml("第二章 登鹳雀楼", """<h1>第二章 登鹳雀楼</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<p><img src="../Images/diagram.svg" alt="外部 SVG 示意图"/></p>
<p>本章用于验证目录第二级与 SVG 资源落地。</p>""" % POEM_DENGGUAN)
    ch3 = xhtml("第三章 春晓", """<h1>第三章 春晓</h1>
<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<p class="poem">%s</p>
<section id="s1">
<h2>3.1 江雪</h2>
<p class="poem">%s</p>
</section>
<p>本章用于验证 nav 目录的第三级与“同页小节锚点”。</p>""" % (POEM_CHUNXIAO, POEM_JIANGXUE))
    cover = png_rgb(48, 48, lambda x, y: (40 + y * 3, 120 - x, 180))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/toc.ncx", ncx.encode("utf-8")),
        ("OEBPS/Text/ch1.xhtml", ch1),
        ("OEBPS/Text/ch2.xhtml", ch2),
        ("OEBPS/Text/ch3.xhtml", ch3),
        ("OEBPS/Styles/book.css", CSS_BOOK.encode("utf-8")),
        ("OEBPS/Images/cover.png", cover),
        ("OEBPS/Images/diagram.svg", SVG_DIAGRAM.encode("utf-8")),
    ]
    return {
        "id": 2, "name": "02_epub2_flow.epub", "kind": "epub",
        "description": "EPUB2 流式：NCX 嵌套 navPoint（3 级 + 同页小节），正文与 01 相同",
        "chapters": 3,
        "chapter_titles": ["第一章 静夜思", "第二章 登鹳雀楼", "第三章 春晓"],
        "files": [("02_epub2_flow.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 03：固定版式
# =====================================================================

def doc03():
    css = """@charset "UTF-8";
@page { size: 1200px 800px; margin: 0; }
html, body { margin: 0; padding: 0; }
.page { position: relative; width: 1200px; height: 800px; overflow: hidden; }
.page img { position: absolute; left: 0; top: 0; width: 1200px; height: 800px; }
.caption { position: absolute; left: 80px; bottom: 60px; color: #fff;
           font-family: "Noto Sans SC", sans-serif; font-size: 48px; }
"""
    opf = opf_doc(
        "3.0",
        "固定版式测试集（pre-paginated）",
        "urn:uuid:sm-corpus-03",
        [
            {"id": "ch1", "href": "Text/page1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/page2.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/fixed.css", "media": "text/css"},
            {"id": "p1", "href": "Images/page1.png", "media": "image/png"},
            {"id": "p2", "href": "Images/page2.png", "media": "image/png"},
        ],
        ["ch1", "ch2"],
        meta_extra=(
            '    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>\n'
            '    <meta property="rendition:layout">pre-paginated</meta>\n'
            '    <meta property="rendition:orientation">landscape</meta>\n'
            '    <meta property="rendition:spread">none</meta>'
        ),
    )
    nav = nav_xhtml("""      <li><a href="Text/page1.xhtml">第 1 页（固定版式）</a></li>
      <li><a href="Text/page2.xhtml">第 2 页（固定版式）</a></li>""")
    p1 = xhtml("第 1 页（固定版式）", """<div class="page">
  <img src="../Images/page1.png" alt="固定版式第 1 页背景"/>
  <p class="caption">固定版式 第 1 页</p>
</div>
<link rel="stylesheet" href="../Styles/fixed.css" type="text/css"/>""")
    p2 = xhtml("第 2 页（固定版式）", """<div class="page">
  <img src="../Images/page2.png" alt="固定版式第 2 页背景"/>
  <p class="caption">固定版式 第 2 页</p>
</div>
<link rel="stylesheet" href="../Styles/fixed.css" type="text/css"/>""")
    img1 = png_rgb(120, 80, lambda x, y: (30 + x, 60 + y, 140))
    img2 = png_rgb(120, 80, lambda x, y: (140, 40 + x // 2, 30 + y))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/page1.xhtml", p1),
        ("OEBPS/Text/page2.xhtml", p2),
        ("OEBPS/Styles/fixed.css", css.encode("utf-8")),
        ("OEBPS/Images/page1.png", img1),
        ("OEBPS/Images/page2.png", img2),
    ]
    return {
        "id": 3, "name": "03_fixed_layout.epub", "kind": "epub",
        "description": "固定版式 EPUB：rendition:layout=pre-paginated + 1200x800 绝对定位页",
        "chapters": 2,
        "chapter_titles": ["第 1 页（固定版式）", "第 2 页（固定版式）"],
        "files": [("03_fixed_layout.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 04：中文竖排
# =====================================================================

def doc04():
    css = """@charset "UTF-8";
html {
  writing-mode: vertical-rl;
  -webkit-writing-mode: vertical-rl;
  -epub-writing-mode: vertical-rl;
}
body {
  writing-mode: vertical-rl;
  -epub-writing-mode: vertical-rl;
  text-orientation: upright;
  line-height: 2.1;
  margin: 1.2em;
  font-family: "Songti SC", "Noto Serif CJK SC", serif;
}
.vtitle { font-size: 1.4em; letter-spacing: .2em; }
.vpoem { font-size: 1.1em; letter-spacing: .15em; }
.seal { width: 48px; height: 48px; }
"""
    opf = opf_doc(
        "3.0",
        "中文竖排测试集（vertical-rl）",
        "urn:uuid:sm-corpus-04",
        [
            {"id": "ch1", "href": "Text/v1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/v2.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/vertical.css", "media": "text/css"},
            {"id": "seal", "href": "Images/seal.png", "media": "image/png"},
        ],
        ["ch1", "ch2"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/v1.xhtml">卷一 静夜思（竖排）</a></li>
      <li><a href="Text/v2.xhtml">卷二 登鹳雀楼（竖排）</a></li>""")
    v1 = xhtml("卷一 静夜思（竖排）", """<link rel="stylesheet" href="../Styles/vertical.css" type="text/css"/>
<h1 class="vtitle">卷一 静夜思</h1>
<p class="vpoem">床前明月光，疑是地上霜。</p>
<p class="vpoem">举头望明月，低头思故乡。</p>
<p>本页 CSS 声明 writing-mode: vertical-rl，用于验证竖排样式是否随资源原样保留。</p>
<p><img class="seal" src="../Images/seal.png" alt="印章色块"/></p>""")
    v2 = xhtml("卷二 登鹳雀楼（竖排）", """<link rel="stylesheet" href="../Styles/vertical.css" type="text/css"/>
<h1 class="vtitle">卷二 登鹳雀楼</h1>
<p class="vpoem">白日依山尽，黄河入海流。</p>
<p class="vpoem">欲穷千里目，更上一层楼。</p>""")
    seal = png_rgb(32, 32, lambda x, y: (170, 20 + x // 2, 20 + y // 2))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/v1.xhtml", v1),
        ("OEBPS/Text/v2.xhtml", v2),
        ("OEBPS/Styles/vertical.css", css.encode("utf-8")),
        ("OEBPS/Images/seal.png", seal),
    ]
    return {
        "id": 4, "name": "04_vertical_cn.epub", "kind": "epub",
        "description": "中文竖排：writing-mode/-epub-writing-mode: vertical-rl + text-orientation: upright",
        "chapters": 2,
        "chapter_titles": ["卷一 静夜思（竖排）", "卷二 登鹳雀楼（竖排）"],
        "files": [("04_vertical_cn.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 05：注音
# =====================================================================

def doc05():
    css = """@charset "UTF-8";
body { font-family: "Noto Serif CJK JP", serif; line-height: 2.2; margin: 1.5em; }
ruby { ruby-position: over; }
rt { font-size: .5em; color: #555; }
rb { font-weight: 600; }
"""
    opf = opf_doc(
        "3.0",
        "注音测试集（ruby）",
        "urn:uuid:sm-corpus-05",
        [
            {"id": "ch1", "href": "Text/ruby1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/ruby2.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/ruby.css", "media": "text/css"},
        ],
        ["ch1", "ch2"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/ruby1.xhtml">第一章 注音（ruby / rt）</a></li>
      <li><a href="Text/ruby2.xhtml">第二章 注音（rb / rp）</a></li>""")
    r1 = xhtml("第一章 注音（ruby / rt）", """<link rel="stylesheet" href="../Styles/ruby.css" type="text/css"/>
<h1>第一章 注音（ruby / rt）</h1>
<p><ruby>漢<rt>かん</rt></ruby><ruby>字<rt>じ</rt></ruby>の<ruby>読<rt>よ</rt></ruby>み<ruby>方<rt>かた</rt></ruby></p>
<p>自制测试文本：注音标记必须原样保留，不能被解析器 strip 掉。</p>""")
    r2 = xhtml("第二章 注音（rb / rp）", """<link rel="stylesheet" href="../Styles/ruby.css" type="text/css"/>
<h1>第二章 注音（rb / rp）</h1>
<p><ruby><rb>東京</rb><rp>(</rp><rt>とうきょう</rt><rp>)</rp></ruby></p>
<p><ruby><rb>日本語</rb><rp>(</rp><rt>にほんご</rt><rp>)</rp></ruby></p>""")
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/ruby1.xhtml", r1),
        ("OEBPS/Text/ruby2.xhtml", r2),
        ("OEBPS/Styles/ruby.css", css.encode("utf-8")),
    ]
    return {
        "id": 5, "name": "05_ruby.epub", "kind": "epub",
        "description": "注音：<ruby>漢<rt>かん</rt></ruby> + <rb>/<rt>/<rp> 结构",
        "chapters": 2,
        "chapter_titles": ["第一章 注音（ruby / rt）", "第二章 注音（rb / rp）"],
        "files": [("05_ruby.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 06：内嵌字体
# =====================================================================

def doc06():
    css = """@charset "UTF-8";
@font-face {
  font-family: "SMCorpusSans";
  src: url("../Fonts/smc.ttf") format("truetype");
  font-weight: normal;
  font-style: normal;
}
body { font-family: "SMCorpusSans", "Noto Serif SC", serif; margin: 1.5em; line-height: 1.9; }
.sample { font-size: 1.4em; letter-spacing: .1em; }
"""
    opf = opf_doc(
        "3.0",
        "内嵌字体测试集（@font-face + TTF）",
        "urn:uuid:sm-corpus-06",
        [
            {"id": "ch1", "href": "Text/f1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/f2.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/font.css", "media": "text/css"},
            {"id": "font", "href": "Fonts/smc.ttf", "media": "font/ttf"},
            {"id": "cover", "href": "Images/cover.png", "media": "image/png"},
        ],
        ["ch1", "ch2"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/f1.xhtml">第一章 内嵌字体</a></li>
      <li><a href="Text/f2.xhtml">第二章 字体回退</a></li>""")
    f1 = xhtml("第一章 内嵌字体", """<link rel="stylesheet" href="../Styles/font.css" type="text/css"/>
<h1>第一章 内嵌字体</h1>
<p class="sample">一</p>
<p>本页通过 @font-face 引用 EPUB 内嵌的 smc.ttf（合成单字形字体，U+4E00 映射到实心方块）。
字体文件必须逐字节落到 assets/Fonts/smc.ttf。</p>
<p><img src="../Images/cover.png" alt="封面色块"/></p>""")
    f2 = xhtml("第二章 字体回退", """<link rel="stylesheet" href="../Styles/font.css" type="text/css"/>
<h1>第二章 字体回退</h1>
<p>当字体不可用时，回退到系统衬线字体；本段为自制测试文本。</p>""")
    font = make_ttf()
    cover = png_rgb(40, 40, lambda x, y: (20, 140 - y, 60 + x))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/f1.xhtml", f1),
        ("OEBPS/Text/f2.xhtml", f2),
        ("OEBPS/Styles/font.css", css.encode("utf-8")),
        ("OEBPS/Fonts/smc.ttf", font),
        ("OEBPS/Images/cover.png", cover),
    ]
    return {
        "id": 6, "name": "06_embedded_font.epub", "kind": "epub",
        "description": "内嵌字体：@font-face + 合成 TTF（10 张 OpenType 表、单字形、正确校验和）",
        "chapters": 2,
        "chapter_titles": ["第一章 内嵌字体", "第二章 字体回退"],
        "files": [("06_embedded_font.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 07：复杂表格
# =====================================================================

def doc07():
    css = """@charset "UTF-8";
body { font-family: "Noto Serif SC", serif; margin: 1.5em; }
table.grid { border-collapse: collapse; width: 100%; }
table.grid th, table.grid td { border: 1px solid #555; padding: .35em .6em; }
table.grid caption { caption-side: top; font-weight: 600; padding-bottom: .4em; }
table.inner { border-collapse: collapse; margin: .2em; }
table.inner th, table.inner td { border: 1px dashed #888; padding: .2em .4em; }
tfoot td { background: #f2f2f2; font-size: .9em; }
"""
    opf = opf_doc(
        "3.0",
        "复杂表格测试集",
        "urn:uuid:sm-corpus-07",
        [
            {"id": "ch1", "href": "Text/table.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/table.css", "media": "text/css"},
        ],
        ["ch1"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/table.xhtml">第一章 复杂表格</a></li>""")
    table = xhtml("第一章 复杂表格", """<link rel="stylesheet" href="../Styles/table.css" type="text/css"/>
<h1>第一章 复杂表格</h1>
<table class="grid">
  <caption>表 1：跨行、跨列与嵌套（自制测试数据）</caption>
  <colgroup><col span="2"/><col/></colgroup>
  <thead>
    <tr><th rowspan="2">项目</th><th colspan="2">数值</th></tr>
    <tr><th>上界</th><th>下界</th></tr>
  </thead>
  <tbody>
    <tr><td rowspan="2">A 组</td><td>1</td><td>2</td></tr>
    <tr><td>3</td><td>4</td></tr>
    <tr><td colspan="3">
      <table class="inner">
        <tr><th>嵌套表头</th><th>值</th></tr>
        <tr><td>内层</td><td>42</td></tr>
      </table>
    </td></tr>
  </tbody>
  <tfoot><tr><td colspan="3">注：本表为程序生成的自制测试数据，可自由使用。</td></tr></tfoot>
</table>
<p>验证点：rowspan/colspan/嵌套表/表头/表尾必须原样保留。</p>""")
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/table.xhtml", table),
        ("OEBPS/Styles/table.css", css.encode("utf-8")),
    ]
    return {
        "id": 7, "name": "07_complex_table.epub", "kind": "epub",
        "description": "复杂表格：rowspan/colspan、嵌套表、thead/tbody/tfoot/caption",
        "chapters": 1,
        "chapter_titles": ["第一章 复杂表格"],
        "files": [("07_complex_table.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 08：MathML
# =====================================================================

def doc08():
    css = """@charset "UTF-8";
body { font-family: "Noto Serif SC", serif; margin: 1.5em; line-height: 1.8; }
math { font-size: 1.15em; }
math[display="block"] { display: block; margin: .8em 0; text-align: center; }
"""
    opf = opf_doc(
        "3.0",
        "MathML 公式测试集",
        "urn:uuid:sm-corpus-08",
        [
            {"id": "ch1", "href": "Text/math.xhtml", "media": "application/xhtml+xml", "props": "mathml"},
            {"id": "css", "href": "Styles/math.css", "media": "text/css"},
        ],
        ["ch1"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/math.xhtml">第一章 MathML 公式</a></li>""")
    body = """<link rel="stylesheet" href="../Styles/math.css" type="text/css"/>
<h1>第一章 MathML 公式</h1>
<p>分式：</p>
<math xmlns="http://www.w3.org/1998/Math/MathML" display="block">
  <mfrac>
    <mrow><mi>a</mi><mo>+</mo><mi>b</mi></mrow>
    <mn>2</mn>
  </mfrac>
</math>
<p>根号与平方和：</p>
<math xmlns="http://www.w3.org/1998/Math/MathML" display="block">
  <msqrt>
    <mrow>
      <msup><mi>x</mi><mn>2</mn></msup>
      <mo>+</mo>
      <msup><mi>y</mi><mn>2</mn></msup>
    </mrow>
  </msqrt>
</math>
<p>上下标与求和：</p>
<math xmlns="http://www.w3.org/1998/Math/MathML" display="block">
  <mrow>
    <msubsup><mi>T</mi><mi>i</mi><mi>n</mi></msubsup>
    <mo>=</mo>
    <munderover>
      <mo>&#8721;</mo>
      <mrow><mi>i</mi><mo>=</mo><mn>1</mn></mrow>
      <mi>n</mi>
    </munderover>
    <msub><mi>a</mi><mi>i</mi></msub>
  </mrow>
</math>
<p>MathML 标签必须保留，不能被 strip 成纯文本。</p>"""
    ch = xhtml("第一章 MathML 公式", body)
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/math.xhtml", ch),
        ("OEBPS/Styles/math.css", css.encode("utf-8")),
    ]
    return {
        "id": 8, "name": "08_mathml.epub", "kind": "epub",
        "description": "MathML：mfrac / msqrt / msup / msubsup / munderover 分式根号上下标",
        "chapters": 1,
        "chapter_titles": ["第一章 MathML 公式"],
        "files": [("08_mathml.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 09：LaTeX 公式（MathJax CDN，需要网络）
# =====================================================================

def doc09():
    html = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="requires-network" content="MathJax 3 CDN（tex-mml-chtml.js）：公式排版需要网络；离线时保留 LaTeX 源文本">
<title>MathJax 公式测试（需要网络）</title>
<script src="https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-mml-chtml.js"></script>
<style>
  body { font-family: "Noto Serif SC", serif; max-width: 42em; margin: 2em auto; line-height: 1.8; }
  .tex { background: #f5f5f5; padding: .15em .4em; border-radius: 3px; }
  .offline-note { border-left: 4px solid #e63946; padding-left: .8em; color: #7a1f1f; }
</style>
</head>
<body data-requires-network="mathjax-cdn">
<h1>MathJax 公式测试（需要网络）</h1>
<p class="offline-note">离线提示：本页公式由 MathJax CDN 渲染。离线打开时公式保持 LaTeX 源文本，
需要网络（或本地 MathJax）才能排版成数学公式。本标注用于验证“不支持/需要网络”不被静默丢失。</p>
<p>行内公式：<span class="tex">\\(E = mc^2\\)</span> 与
<span class="tex">\\(\\frac{a+b}{2}\\)</span>。</p>
<p>块级公式：</p>
<div class="tex">\\[ \\sqrt{x^2+y^2} = \\sum_{i=1}^{n} T_i \\]</div>
<p>自制测试内容，不含受版权保护的正文。</p>
</body>
</html>
"""
    return {
        "id": 9, "name": "09_mathjax_latex.html", "kind": "html",
        "description": "LaTeX 公式页：MathJax CDN script（导入时删除、不下载）+ 明确“需要网络”标注",
        "chapters": 1,
        "chapter_titles": ["MathJax 公式测试（需要网络）"],
        "files": [("09_mathjax_latex.html", html.encode("utf-8"))],
    }


# =====================================================================
#  文档 10：SVG
# =====================================================================

def doc10():
    css = """@charset "UTF-8";
body { font-family: "Noto Serif SC", serif; margin: 1.5em; }
svg { border: 1px solid #ccc; }
figure { margin: 1em 0; }
"""
    opf = opf_doc(
        "3.0",
        "SVG 测试集",
        "urn:uuid:sm-corpus-10",
        [
            {"id": "ch1", "href": "Text/svg.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/svg.css", "media": "text/css"},
            {"id": "diagram", "href": "Images/diagram.svg", "media": "image/svg+xml"},
            {"id": "pixel", "href": "Images/pixel.png", "media": "image/png"},
        ],
        ["ch1"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/svg.xhtml">第一章 内联与外部 SVG</a></li>""")
    body = """<link rel="stylesheet" href="../Styles/svg.css" type="text/css"/>
<h1>第一章 内联与外部 SVG</h1>
<p>内联 SVG（含渐变、圆、文字）：</p>
<svg xmlns="http://www.w3.org/2000/svg" width="240" height="120" viewBox="0 0 240 120">
  <defs>
    <linearGradient id="g1" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#e94f37"/>
      <stop offset="1" stop-color="#2a9d8f"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="240" height="120" rx="10" fill="url(#g1)"/>
  <circle cx="60" cy="60" r="30" fill="#ffffff" opacity="0.85"/>
  <text x="150" y="66" font-size="18" text-anchor="middle" fill="#111111">内联 SVG</text>
</svg>
<p>外部 SVG 文件（&lt;img src&gt; 引用）：</p>
<p><img src="../Images/diagram.svg" alt="外部 SVG 文件"/></p>
<p>同目录位图：</p>
<p><img src="../Images/pixel.png" alt="位图"/></p>
<p>要求：内联 SVG 内容保留，外部 SVG/PNG 逐字节落到 assets/Images/。</p>"""
    ch = xhtml("第一章 内联与外部 SVG", body)
    pixel = png_rgb(16, 16, lambda x, y: (x * 16, y * 16, 128))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/svg.xhtml", ch),
        ("OEBPS/Styles/svg.css", css.encode("utf-8")),
        ("OEBPS/Images/diagram.svg", SVG_DIAGRAM.encode("utf-8")),
        ("OEBPS/Images/pixel.png", pixel),
    ]
    return {
        "id": 10, "name": "10_svg.epub", "kind": "epub",
        "description": "SVG：内联 <svg>（linearGradient/circle/text）+ 外部 diagram.svg + PNG",
        "chapters": 1,
        "chapter_titles": ["第一章 内联与外部 SVG"],
        "files": [("10_svg.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 11：脚注与跨章节链接
# =====================================================================

def doc11():
    opf = opf_doc(
        "3.0",
        "脚注与跨章节链接测试集",
        "urn:uuid:sm-corpus-11",
        [
            {"id": "ch1", "href": "Text/ch1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/part2/ch2.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/book.css", "media": "text/css"},
        ],
        ["ch1", "ch2"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/ch1.xhtml">第一章 脚注与跨章链接</a></li>
      <li><a href="Text/part2/ch2.xhtml">第二章 目标章节</a></li>""")
    ch1 = xhtml("第一章 脚注与跨章链接", """<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>
<h1 id="top">第一章 脚注与跨章链接</h1>
<p>正文提到一个跨章节链接：<a href="part2/ch2.xhtml#sec">见第二章的 2.1 小节</a>。</p>
<p>脚注一<sup><a href="#fn1" id="fnref1">1</a></sup>，脚注二<sup><a href="#fn2" id="fnref2">2</a></sup>。</p>
<aside epub:type="footnote" id="fn1"><p>1. 这是章内脚注一（自制测试文本）。</p></aside>
<aside epub:type="footnote" id="fn2"><p>2. 这是章内脚注二（自制测试文本）。</p></aside>
<p><a href="#top">回到章首</a></p>""")
    ch2 = xhtml("第二章 目标章节", """<link rel="stylesheet" href="../../Styles/book.css" type="text/css"/>
<h1>第二章 目标章节</h1>
<section id="sec">
<h2>2.1 目标小节</h2>
<p>本章小节被第一章的跨章节链接引用：源文件里是 part2/ch2.xhtml#sec，
导入后应扁平化为 pages/ch2.xhtml#sec。</p>
</section>""")
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/ch1.xhtml", ch1),
        ("OEBPS/Text/part2/ch2.xhtml", ch2),
        ("OEBPS/Styles/book.css", CSS_BOOK.encode("utf-8")),
    ]
    return {
        "id": 11, "name": "11_footnotes_links.epub", "kind": "epub",
        "description": "脚注与跨章链接：章内 #fn1/#fn2、章间 part2/ch2.xhtml#sec（应扁平化为 ch2.xhtml#sec）",
        "chapters": 2,
        "chapter_titles": ["第一章 脚注与跨章链接", "第二章 目标章节"],
        "files": [("11_footnotes_links.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 12：HTML 本地关联资源
# =====================================================================

def doc12():
    index = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>HTML 本地关联资源测试</title>
<link rel="stylesheet" href="css/book.css">
</head>
<body>
<h1>HTML 本地关联资源测试</h1>
<p>本页的 CSS、图片、SVG、字体全部以相对路径引用，用于验证本地资源全部落地、
引用改写为 ../assets/... 且原文件逐字节不变。</p>
<p class="webfont">内嵌字体段落：一（合成字体只映射 U+4E00，不保证常规字形覆盖）。</p>
<p><img src="img/pic.png" alt="位图"/><img src="img/icon.svg" alt="SVG"/></p>
<table>
  <tr><th>键</th><th>值</th></tr>
  <tr><td>alpha</td><td>1</td></tr>
</table>
</body>
</html>
"""
    css = """@charset "UTF-8";
@font-face {
  font-family: "SMCorpusSans";
  src: url("../fonts/smc.ttf") format("truetype");
}
body { font-family: "SMCorpusSans", "Noto Serif SC", serif;
       max-width: 42em; margin: 2em auto; line-height: 1.8; }
.webfont { font-size: 1.2em; }
img { max-width: 100%; }
"""
    icon = """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
  <rect x="0" y="0" width="64" height="64" rx="8" fill="#264653"/>
  <circle cx="32" cy="32" r="18" fill="#e9c46a"/>
  <path d="M18 44 L32 18 L46 44 Z" fill="#2a9d8f" opacity="0.85"/>
</svg>
"""
    files = [
        ("12_html_bundle/index.html", index.encode("utf-8")),
        ("12_html_bundle/css/book.css", css.encode("utf-8")),
        ("12_html_bundle/img/pic.png", png_rgb(80, 60, lambda x, y: (60 + x, 40 + y, 200 - x))),
        ("12_html_bundle/img/icon.svg", icon.encode("utf-8")),
        ("12_html_bundle/fonts/smc.ttf", make_ttf()),
    ]
    return {
        "id": 12, "name": "12_html_bundle", "kind": "html-dir",
        "description": "HTML 本地关联资源：index.html + css/book.css + img/pic.png + img/icon.svg + fonts/smc.ttf（全相对路径）",
        "chapters": 1,
        "chapter_titles": ["HTML 本地关联资源测试"],
        "files": files,
    }


# =====================================================================
#  文档 13：长章节（≥ 200 KB 正文）
# =====================================================================

def doc13():
    filler = "自制测试文本，用于验证长章节的解析、引用重写与渲染性能。" * 10
    parts = []
    for i in range(1, 261):
        parts.append("<p>第%03d段：%s</p>" % (i, filler))
    parts.append('<p id="end">【长章节结尾标记】</p>')
    body = "\n".join(parts)
    body_bytes = len(body.encode("utf-8"))
    assert body_bytes >= 200 * 1024, "长章节正文不足 200 KB：%d" % body_bytes
    css = """@charset "UTF-8";
body { font-family: "Noto Serif SC", serif; margin: 1.5em; line-height: 1.75; }
p { text-indent: 2em; margin: .35em 0; }
"""
    opf = opf_doc(
        "3.0",
        "长章节测试集（≥200 KB 正文）",
        "urn:uuid:sm-corpus-13",
        [
            {"id": "ch1", "href": "Text/long.xhtml", "media": "application/xhtml+xml"},
            {"id": "css", "href": "Styles/long.css", "media": "text/css"},
        ],
        ["ch1"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/long.xhtml">长章节（≥200 KB 正文）</a></li>""")
    ch = xhtml(
        "长章节（≥200 KB 正文）",
        '<link rel="stylesheet" href="../Styles/long.css" type="text/css"/>\n' + body,
    )
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/long.xhtml", ch),
        ("OEBPS/Styles/long.css", css.encode("utf-8")),
    ]
    return {
        "id": 13, "name": "13_long_chapter.epub", "kind": "epub",
        "description": "长章节：单章正文 %d 字节（≥200 KB），260 段 + 结尾标记" % body_bytes,
        "chapters": 1,
        "chapter_titles": ["长章节（≥200 KB 正文）"],
        "files": [("13_long_chapter.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 14：大型电子书（36 章）
# =====================================================================

def doc14():
    n = 36
    items = [{"id": "nav", "href": "nav.xhtml", "media": "application/xhtml+xml", "props": "nav"}]
    nav_items = []
    spine = []
    for i in range(1, n + 1):
        cid = "ch%02d" % i
        items.append({"id": cid, "href": "Text/%s.xhtml" % cid, "media": "application/xhtml+xml"})
        spine.append(cid)
        nav_items.append('      <li><a href="Text/%s.xhtml">第 %02d 章 自制测试章节</a></li>'
                         % (cid, i))
    items += [
        {"id": "css", "href": "Styles/book.css", "media": "text/css"},
        {"id": "cover", "href": "Images/cover.png", "media": "image/png"},
    ]
    opf = opf_doc(
        "3.0",
        "大型电子书测试集（36 章）",
        "urn:uuid:sm-corpus-14",
        items,
        spine,
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("\n".join(nav_items))
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Styles/book.css", CSS_BOOK.encode("utf-8")),
        ("OEBPS/Images/cover.png", png_rgb(32, 32, lambda x, y: (90, 90 + x, 120 + y))),
    ]
    for i in range(1, n + 1):
        cid = "ch%02d" % i
        body = ['<link rel="stylesheet" href="../Styles/book.css" type="text/css"/>',
                "<h1>第 %02d 章 自制测试章节</h1>" % i]
        for p in range(1, 9):
            body.append("<p>第 %02d 章第 %d 段：这是用于验证多章节加载与切换性能的自制文本。</p>"
                        % (i, p))
        if i < n:
            body.append('<p><a href="%s.xhtml">下一章</a></p>' % ("ch%02d" % (i + 1)))
        else:
            body.append("<p>全书最后一章，无下一章链接。</p>")
        entries.append(("OEBPS/Text/%s.xhtml" % cid,
                        xhtml("第 %02d 章 自制测试章节" % i, "\n".join(body))))
    return {
        "id": 14, "name": "14_large_book.epub", "kind": "epub",
        "description": "大型电子书：36 章、章间“下一章”链接、2 个资源，验证加载与切换性能",
        "chapters": n,
        "chapter_titles": ["第 %02d 章 自制测试章节" % i for i in range(1, n + 1)],
        "files": [("14_large_book.epub", epub_bytes(entries))],
    }


# =====================================================================
#  文档 15：恶劣输入
# =====================================================================

def doc15():
    opf = opf_doc(
        "3.0",
        "恶劣输入测试集",
        "urn:uuid:sm-corpus-15",
        [
            {"id": "nav", "href": "nav.xhtml", "media": "application/xhtml+xml", "props": "nav"},
            {"id": "ch1", "href": "Text/ch1.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch2", "href": "Text/ch2.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch3", "href": "Text/ch3.xhtml", "media": "application/xhtml+xml"},
            {"id": "ch4", "href": "Text/ch4.xhtml", "media": "application/xhtml+xml"},
            {"id": "pic", "href": "Images/%E5%9B%BE%20%E7%89%87.png", "media": "image/png"},
            {"id": "broken", "href": "Images/broken.png", "media": "image/png"},
            {"id": "audio", "href": "Media/sample.mp3", "media": "audio/mpeg"},
            {"id": "okcss", "href": "Styles/ok.css", "media": "text/css"},
        ],
        ["ch1", "ch2", "ch3", "ch4"],
        meta_extra='    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>',
    )
    nav = nav_xhtml("""      <li><a href="Text/ch1.xhtml">第一章 GB18030 编码</a></li>
      <li><a href="Text/ch2.xhtml">第二章 UTF-16LE BOM</a></li>
      <li><a href="Text/ch3.xhtml">第三章 UTF-8 BOM</a></li>
      <li><a href="Text/ch4.xhtml">第四章 超长行与深嵌套</a></li>""")

    # 1) GB18030：声明 + 缺 CSS + 坏图片 + 中文（百分号编码）文件名
    ch1_body = """<link rel="stylesheet" href="../Styles/missing.css" type="text/css"/>
<h1>第一章 GB18030 编码</h1>
<p>编码检测标记：GB18030-中文-第一章。</p>
<p class="poem">床前明月光，疑是地上霜。</p>
<p><img src="../Images/%E5%9B%BE%20%E7%89%87.png" alt="中文文件名图片"/></p>
<p><img src="../Images/broken.png" alt="坏图片引用"/></p>
<p>本页故意引用缺失的 CSS 与不存在的图片，验证 warnings 不静默丢失。</p>"""
    ch1 = xhtml("第一章 GB18030 编码", ch1_body, encoding="gb18030",
                head="")

    # 2) UTF-16LE BOM
    ch2_body = """<link rel="stylesheet" href="../Styles/ok.css" type="text/css"/>
<h1>第二章 UTF-16LE BOM</h1>
<p>编码检测标记：UTF16LE-第二章。</p>
<p>UTF-16 页面的 BOM 必须保留，正文必须正确解码。</p>"""
    ch2 = xhtml("第二章 UTF-16LE BOM", ch2_body, encoding="utf-16le-bom")

    # 3) UTF-8 BOM
    ch3_body = """<link rel="stylesheet" href="../Styles/ok.css" type="text/css"/>
<h1>第三章 UTF-8 BOM</h1>
<p>编码检测标记：UTF8BOM-第三章。</p>
<p>UTF-8 BOM 必须保留，正文按 UTF-8 解码。</p>"""
    ch3 = xhtml("第三章 UTF-8 BOM", ch3_body, encoding="utf-8-bom")

    # 4) 超长单行 + 300 层嵌套
    long_line = "超长行测试文本。" * 5000
    assert len(long_line.encode("utf-8")) >= 100 * 1024
    nest = "".join('<div class="nest">' for _ in range(300))
    nest += "深层嵌套正文：最内层标记【nest-300】。"
    nest += "</div>" * 300
    ch4_body = ('<link rel="stylesheet" href="../Styles/ok.css" type="text/css"/>\n'
                '<h1>第四章 超长行与深嵌套</h1>\n'
                '<p class="long-line">%s</p>\n'
                '<p>编码检测标记：UTF8-第四章。</p>\n'
                '%s\n'
                '<p>章节结尾标记：HOSTILE-END。</p>' % (long_line, nest))
    ch4 = xhtml("第四章 超长行与深嵌套", ch4_body)

    ok_css = """@charset "UTF-8";
body { font-family: "Noto Serif SC", serif; margin: 1.5em; line-height: 1.8; }
.long-line { word-break: break-all; }
.nest { border-left: 1px solid #ddd; padding-left: .2em; }
"""
    # 中文 + 空格文件名：zip 内实际名字不做 percent 编码，OPF href 用 UTF-8 百分号编码
    pic = png_rgb(24, 24, lambda x, y: (x * 8, 200 - y * 6, 120))
    audio = b"ID3\x04\x00\x00\x00\x00\x00\x00" + b"\xff\xfb\x90\x64" + b"\x00" * 512
    entries = [
        ("META-INF/container.xml", CONTAINER_XML.encode("utf-8")),
        ("OEBPS/content.opf", opf.encode("utf-8")),
        ("OEBPS/nav.xhtml", nav.encode("utf-8")),
        ("OEBPS/Text/ch1.xhtml", ch1),
        ("OEBPS/Text/ch2.xhtml", ch2),
        ("OEBPS/Text/ch3.xhtml", ch3),
        ("OEBPS/Text/ch4.xhtml", ch4),
        ("OEBPS/Styles/ok.css", ok_css.encode("utf-8")),
        ("OEBPS/Images/图 片.png", pic),
        ("OEBPS/Media/sample.mp3", audio),
    ]
    return {
        "id": 15, "name": "15_hostile.epub", "kind": "epub",
        "description": "恶劣输入：GB18030/UTF-16LE BOM/UTF-8 BOM 混编、缺 CSS、坏图片、120KB 超长行、300 层嵌套、中文文件名、音频占位",
        "chapters": 4,
        "chapter_titles": [
            "第一章 GB18030 编码", "第二章 UTF-16LE BOM",
            "第三章 UTF-8 BOM", "第四章 超长行与深嵌套",
        ],
        "files": [("15_hostile.epub", epub_bytes(entries))],
    }


DOC_BUILDERS = [doc01, doc02, doc03, doc04, doc05, doc06, doc07, doc08,
                doc09, doc10, doc11, doc12, doc13, doc14, doc15]


# =====================================================================
#  写盘 / 清单
# =====================================================================

README_TEMPLATE = """# 测试文档集（HTML / EPUB 高保真还原度）

> 本目录由 `tools/corpus/gen_corpus.py` **自动生成**，请勿手工修改；要改内容请改生成器后重跑。

## 生成

```powershell
python tools/corpus/gen_corpus.py
```

* 幂等：ZIP 时间戳、条目顺序、deflate 级别、PNG zlib 流全部固定；
  重复运行得到逐字节相同的文件（重跑后可用 `git status` / SHA-256 自证）。
* 输出目录每次先清空再重建，不会残留历史文件。
* 清单（文件、大小、章节数、SHA-256）同时写入 `corpus_manifest.json`。

## 文档一览

| # | 文件 | 类型 | 章数 | 覆盖点 |
|---|---|---|---|---|
%s

## 内容来源与局限（请如实对待）

* 正文全部是**公有领域古诗文**（李白/王之涣/孟浩然/柳宗元等）或**自制测试文本**，
  不含任何受版权保护的书籍正文。
* PNG 是程序生成的纯色/渐变图（zlib stored 块），只用于验证逐字节复制。
* `Fonts/smc.ttf` 是按 OpenType 表结构手工拼出的**合成单字形字体**
  （cmap 仅把 U+4E00 映射到实心方块，head/hhea/maxp 等 10 张表齐全、校验和正确），
  用于验证字体资源落地与 `@font-face` 保留；**没有**经过字体引擎的完整渲染验证。
* `Media/sample.mp3` 是占位字节（ID3 头 + 静音帧），**不可播放**；它只用于触发
  “音频资源已保留但不保证播放”的 warning 路径。
* 文档 09 的公式排版依赖 MathJax CDN，**离线时保留 LaTeX 源文本、不会排版**，
  页面内与 `<meta name="requires-network">` 都做了明确标注。
* 目录里的文档是**导入器测试样本**，不代表可发布的电子书（缺少完整元数据/封面规范等）。
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="生成 HTML/EPUB 高保真测试文档集")
    ap.add_argument("--out", default=str(DEFAULT_OUT), help="输出目录（默认 testdata/corpus）")
    args = ap.parse_args()
    out = Path(args.out).resolve()

    docs = [b() for b in DOC_BUILDERS]

    # 清空重建，保证清单与磁盘一致
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True, exist_ok=True)

    manifest_docs = []
    total_files = 0
    total_bytes = 0
    print("[corpus] out dir: %s" % out)
    for d in docs:
        files_json = []
        for rel, data in d["files"]:
            target = out / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            digest = sha256_bytes(data)
            files_json.append({"path": rel, "bytes": len(data), "sha256": digest})
            total_files += 1
            total_bytes += len(data)
        size = sum(f["bytes"] for f in files_json)
        name = d["name"]
        print("[corpus] %-28s %9d bytes  chapters=%2d  sha256=%s"
              % (name, size, d["chapters"], files_json[0]["sha256"]))
        manifest_docs.append({
            "id": d["id"],
            "name": name,
            "kind": d["kind"],
            "description": d["description"],
            "chapters": d["chapters"],
            "chapterTitles": d["chapter_titles"],
            "files": files_json,
        })

    manifest = {
        "generator": "tools/corpus/gen_corpus.py",
        "format": 1,
        "documents": manifest_docs,
    }
    manifest_path = out / "corpus_manifest.json"
    manifest_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding=UTF8)

    rows = []
    for d in docs:
        size = sum(len(data) for _, data in d["files"])
        rows.append("| %d | `%s` | %s | %d | %s |"
                    % (d["id"], d["name"], d["kind"], d["chapters"], d["description"]))
    (out / "README.md").write_text(
        README_TEMPLATE % "\n".join(rows), encoding=UTF8)

    total_bytes += len(manifest_path.read_bytes()) + len((out / "README.md").read_bytes())
    print("[corpus] %d documents, %d files, %d bytes total" % (len(docs), total_files, total_bytes))
    print("[corpus] manifest: %s" % manifest_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())

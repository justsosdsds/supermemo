#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
tools/corpus/verify_corpus.py
=====================================================================
对 testdata/corpus/ 做**离线结构自检**（不依赖 Kotlin / 阅读器）：

  * corpus_manifest.json 里每个文件的 size / SHA-256 与磁盘一致（可重现性）；
  * EPUB：mimetype 第一个且 stored；container/OPF/nav/NCX 是良构 XML；
    spine 数量等于清单声明的章数；每个 manifest item 指向的 zip 条目存在
    （除非文档 15 故意缺失的 broken.png）；
  * 合成 TTF：表目录偏移/长度合法，逐表校验和正确，head.checkSumAdjustment 正确；
  * 文档 13 / 15 的关键尺寸（≥200 KB 正文 / 超长行 / 深层嵌套）；
  * 文档 15 的三种编码与 BOM。

用法：python tools/corpus/verify_corpus.py
退出码 0 = 全部通过。
"""

from __future__ import annotations

import hashlib
import json
import struct
import sys
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORPUS = ROOT / "testdata" / "corpus"

fails: list[str] = []
checks = 0


def check(cond: bool, msg: str) -> None:
    global checks
    checks += 1
    if not cond:
        fails.append(msg)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def table_checksum(data: bytes) -> int:
    padded = data + b"\x00" * ((4 - len(data) % 4) % 4)
    total = 0
    for i in range(0, len(padded), 4):
        total = (total + struct.unpack(">I", padded[i:i + 4])[0]) & 0xFFFFFFFF
    return total


def check_ttf(data: bytes, where: str) -> None:
    check(len(data) >= 12, where + ": TTF 太短")
    if len(data) < 12:
        return
    sfnt, num, search_range, entry_selector, range_shift = struct.unpack(">IHHHH", data[:12])
    check(sfnt == 0x00010000, where + ": sfnt version 不是 0x00010000")
    check(12 + 16 * num <= len(data), where + ": 表目录越界")
    offset_table = {}
    for i in range(num):
        base = 12 + 16 * i
        tag, csum, off, length = struct.unpack(">4sIII", data[base:base + 16])
        check(off + length <= len(data), where + ": 表 %r 越界" % tag)
        chunk = data[off:off + length]
        # 规范：head 的目录校验和按 checkSumAdjustment=0 计算
        if tag == b"head" and len(chunk) >= 12:
            zeroed = chunk[:8] + b"\x00\x00\x00\x00" + chunk[12:]
            check(table_checksum(zeroed) == csum,
                  where + ": head 表校验和不符（期望 %08x 实际 %08x）"
                  % (csum, table_checksum(zeroed)))
        else:
            check(table_checksum(chunk) == csum,
                  where + ": 表 %r 校验和不符（期望 %08x 实际 %08x）"
                  % (tag, csum, table_checksum(chunk)))
        offset_table[tag] = (off, length, csum)
    check(b"head" in offset_table and b"cmap" in offset_table and b"glyf" in offset_table,
          where + ": 缺少 head/cmap/glyf")
    if b"head" in offset_table:
        # 打好补丁后，整个字体的校验和必须等于 0xB1B0AFBA
        check(table_checksum(data) == 0xB1B0AFBA,
              where + ": 整字体校验和不是 0xB1B0AFBA（实际 %08x）"
              % table_checksum(data))


def check_epub(path: Path, chapters: int, allow_missing: set[str]) -> None:
    with zipfile.ZipFile(path) as zf:
        infos = zf.infolist()
        names = [i.filename for i in infos]
        check(bool(names) and names[0] == "mimetype", path.name + ": 第一个条目不是 mimetype")
        if names and names[0] == "mimetype":
            check(infos[0].compress_type == zipfile.ZIP_STORED,
                  path.name + ": mimetype 未使用 stored")
            check(zf.read("mimetype") == b"application/epub+zip",
                  path.name + ": mimetype 内容错误")
        for required in ("META-INF/container.xml",):
            check(required in names, path.name + ": 缺少 " + required)
        container = ET.fromstring(zf.read("META-INF/container.xml"))
        rootfile = container.find(
            ".//{urn:oasis:names:tc:opendocument:xmlns:container}rootfile")
        check(rootfile is not None, path.name + ": container 里没有 rootfile")
        if rootfile is None:
            return
        opf_path = rootfile.get("full-path")
        check(opf_path in names, path.name + ": OPF 不存在：" + str(opf_path))
        opf = ET.fromstring(zf.read(opf_path))
        ns = {"opf": "http://www.idpf.org/2007/opf"}
        spine = opf.find("opf:spine", ns)
        check(spine is not None, path.name + ": 没有 spine")
        if spine is not None:
            itemrefs = spine.findall("opf:itemref", ns)
            check(len(itemrefs) == chapters,
                  path.name + ": spine 章数 %d != 清单 %d" % (len(itemrefs), chapters))
        items = opf.findall(".//opf:manifest/opf:item", ns)
        base = opf_path.rsplit("/", 1)[0] if "/" in opf_path else ""
        for it in items:
            href = it.get("href", "")
            if href.startswith("http"):
                continue
            decoded = path_from_href(href)
            zip_name = (base + "/" + decoded) if base else decoded
            if zip_name in allow_missing:
                continue
            check(zip_name in names,
                  path.name + ": manifest item 指向缺失条目 " + zip_name)
        # TTF 深检
        for name in names:
            if name.lower().endswith(".ttf"):
                check_ttf(zf.read(name), path.name + "!" + name)
        # 长章节尺寸
        for name in names:
            if name.endswith("long.xhtml"):
                text = zf.read(name)
                check(len(text) >= 200 * 1024,
                      path.name + ": 长章节不足 200 KB（%d）" % len(text))
        # 编码检查（文档 15）
        if path.name.startswith("15_"):
            ch1 = zf.read("OEBPS/Text/ch1.xhtml")
            check("GB18030-中文-第一章" in ch1.decode("gb18030"),
                  path.name + ": ch1 GB18030 解码失败")
            ch2 = zf.read("OEBPS/Text/ch2.xhtml")
            check(ch2[:2] == b"\xff\xfe", path.name + ": ch2 缺 UTF-16LE BOM")
            check("UTF16LE-第二章" in ch2[2:].decode("utf-16-le"),
                  path.name + ": ch2 UTF-16LE 解码失败")
            ch3 = zf.read("OEBPS/Text/ch3.xhtml")
            check(ch3[:3] == b"\xef\xbb\xbf", path.name + ": ch3 缺 UTF-8 BOM")
            check("UTF8BOM-第三章" in ch3[3:].decode("utf-8"),
                  path.name + ": ch3 UTF-8 解码失败")
            ch4 = zf.read("OEBPS/Text/ch4.xhtml").decode("utf-8")
            check(ch4.count("<div class=\"nest\">") == 300,
                  path.name + ": ch4 嵌套层数不是 300")
            check("超长行测试文本。" * 5000 in ch4, path.name + ": ch4 超长行不完整")


def path_from_href(href: str) -> str:
    from urllib.parse import unquote
    return unquote(href.split("#", 1)[0])


def check_html_bundle(path: Path) -> None:
    index = path / "index.html"
    check(index.is_file(), "12_html_bundle/index.html 缺失")
    if not index.is_file():
        return
    from html.parser import HTMLParser

    class P(HTMLParser):
        def __init__(self):
            super().__init__(convert_charrefs=True)
            self.refs: list[tuple[str, str]] = []
            self.title = ""
            self._in_title = False

        def handle_starttag(self, tag, attrs):
            d = dict(attrs)
            if tag == "title":
                self._in_title = True
            for key in ("src", "href"):
                if key in d and d[key]:
                    self.refs.append((tag, d[key]))

        def handle_endtag(self, tag):
            if tag == "title":
                self._in_title = False

        def handle_data(self, data):
            if self._in_title:
                self.title += data

    p = P()
    p.feed(index.read_text(encoding="utf-8"))
    check(p.title == "HTML 本地关联资源测试", "12_html_bundle: title 不符：" + p.title)
    expected = {
        "css/book.css", "img/pic.png", "img/icon.svg", "fonts/smc.ttf",
    }
    # 页面只直接引用前三个；字体经 CSS 引用
    local_refs = {r for (_, r) in p.refs if not r.startswith(("http", "data:", "#"))}
    check({"css/book.css", "img/pic.png", "img/icon.svg"} <= local_refs,
          "12_html_bundle: 页面相对引用缺失：" + str(sorted(local_refs)))
    for rel in expected:
        f = path / rel
        check(f.is_file(), "12_html_bundle: 缺少 " + rel)
    css = (path / "css" / "book.css").read_text(encoding="utf-8")
    check("@font-face" in css, "12_html_bundle: CSS 缺少 @font-face")
    check("../fonts/smc.ttf" in css, "12_html_bundle: CSS 字体引用不是预期相对路径")
    check_ttf((path / "fonts" / "smc.ttf").read_bytes(), "12_html_bundle/fonts/smc.ttf")


def main() -> int:
    manifest_path = CORPUS / "corpus_manifest.json"
    if not manifest_path.is_file():
        print("[verify] 缺少 " + str(manifest_path) + "，先运行 gen_corpus.py")
        return 2
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    total = 0
    for doc in manifest["documents"]:
        for f in doc["files"]:
            p = CORPUS / f["path"]
            check(p.is_file(), "清单文件不存在：" + f["path"])
            if p.is_file():
                data = p.read_bytes()
                check(len(data) == f["bytes"],
                      "%s: 大小 %d != 清单 %d" % (f["path"], len(data), f["bytes"]))
                check(sha256(data) == f["sha256"], f["path"] + ": SHA-256 与清单不符")
            total += 1
        if doc["kind"] == "epub":
            allow = {"OEBPS/Images/broken.png"} if doc["id"] == 15 else set()
            check_epub(CORPUS / doc["name"], doc["chapters"], allow)
        elif doc["kind"] == "html-dir":
            check_html_bundle(CORPUS / doc["name"])

    # 1) mimetype 首条是 ZIP 基本要求，但 zipfile 的 infolist 顺序即写入顺序，
    #    上面已经检查；这里再确认 15 个文档都在。
    names = sorted(p.name for p in CORPUS.iterdir())
    for i in range(1, 16):
        hit = [n for n in names if n.startswith("%02d_" % i)]
        check(bool(hit), "缺少第 %02d 号文档" % i)

    if fails:
        print("[verify] FAILED: %d 项失败 / %d 项检查" % (len(fails), checks))
        for f in fails:
            print("  - " + f)
        return 1
    print("[verify] OK: %d 个文件、15 个文档，%d 项结构检查全部通过" % (total, checks))
    return 0


if __name__ == "__main__":
    sys.exit(main())

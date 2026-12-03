# -*- coding: utf-8 -*-
"""Generate ICONS_EXTRACTED.md from the extracted icon data + usage scan."""
import json, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS = os.path.join(ROOT, 'icons')

def load(p):
    with open(p, encoding='utf-8') as f:
        return json.load(f)

usage = load(os.path.join(ICONS, 'imageindex_usage.json'))

def hint_for(idx):
    e = usage.get(str(idx))
    if not e:
        return ''
    # pick the most informative hint (longest) among uses
    best = ''
    for u in e.get('used_in', []):
        h = (u.get('hint') or '').strip()
        if len(h) > len(best):
            best = h
    cnt = e.get('count', 0)
    return best, cnt

main = load(os.path.join(ICONS, 'AboutBox_ImageList1', 'index_map.json'))
sec = load(os.path.join(ICONS, 'ImageList_32', 'index_map.json'))

L = []
w = L.append
w('# SuperMemo 19 图标提取报告')
w('')
w('从原版 `C:\\supermemo\\sm19.exe` 中提取嵌入式 Delphi `TImageList` 图标，用于替换我们 `.lfm` 中的替代图标（工具栏按钮「空」的问题）。')
w('')
w('> 提取过程**只读**了 `sm19.exe`（实际读取的是先前已解析出的 DFM 数据 `work\\dfm_json\\*.json`），未写入/修改原版任何文件，未触碰 `C:\\supermemo\\systems\\`，未执行 git commit。')
w('')
w('---')
w('')
w('## 1. 找到了多少个图标')
w('')
w('| ImageList | 用途 | 图标尺寸 | 数量 (ImageIndex) |')
w('|---|---|---|---|')
w('| `AboutBox.ImageList1` | 全局工具栏图标表（被 89 个窗体引用） | 16×16 | **%d** (0–%d) |' % (main['count'], main['count']-1))
w('| `ImageList_32`（023 窗体本地） | 次级 32×32 图标表 | 32×32 | **%d** (0–%d) |' % (sec['count'], sec['count']-1))
w('')
w('合计提取 **%d** 个图标。主图标表 `AboutBox.ImageList1` 就是工具栏按钮 `ImageIndex` 引用的那张表。' % (main['count'] + sec['count']))
w('')
w('**ImageIndex 与图标一一对应**：`ImageIndex = N` 就是位图条（strip）里按行优先（先左→右，再上→下）排列的第 `N` 个图标。')
w('')

w('## 2. 图标预览（Sprite Sheet）')
w('')
w('### 2.1 主图标表 `AboutBox.ImageList1`（16×16，共 %d 个）' % main['count'])
w('')
w('下图按 ImageIndex 顺序（20 列网格，左上角为 0，逐行递增）排列，每个图标下方标注其 ImageIndex；棋盘格表示透明区域。')
w('')
w('![AboutBox.ImageList1 sprite sheet](icons/AboutBox_ImageList1/sprite_sheet.png)')
w('')
w('### 2.2 次级图标表 `ImageList_32`（32×32，共 %d 个）' % sec['count'])
w('')
w('![ImageList_32 sprite sheet](icons/ImageList_32/sprite_sheet.png)')
w('')

w('## 3. DFM 中 ImageList 数据的格式解析结果')
w('')
w('Delphi `TImageList` 在 DFM 里以 `Bitmap` 二进制属性保存（十六进制存储于解析出的 JSON 中）。其结构为：')
w('')
w('```')
w('[ 28 字节 IL 头 ][ 颜色位图 BMP (32bpp, 自底向上) ][ AND 掩码位图 BMP (1bpp, 自底向上) ]')
w('```')
w('')
w('**IL 头（前 28 字节）** 字段：')
w('')
w('| 偏移 | 长度 | 含义 | `AboutBox.ImageList1` | `ImageList_32` |')
w('|---|---|---|---|---|')
w('| 0 | 2 | 魔数 `IL` (49 4C) | `IL` | `IL` |')
w('| 2 | 2 | 版本 `01 01` | 1.1 | 1.1 |')
w('| 4 | 2 | 图标数量 (u16) | 249 | 10 |')
w('| 6 | 2 | (未确定/内部计数) | 2560 | 440 |')
w('| 8 | 2 | (未确定/内部计数) | 10768 | 1168 |')
w('| 10 | 2 | 图标宽度 (u16) | 16 | 32 |')
w('| 12 | 2 | 图标高度 (u16) | 16 | 32 |')
w('| 14 | … | 填充/对齐至 28 字节 | — | — |')
w('')
w('**颜色位图**：`BITMAPFILEHEADER`+`BITMAPINFOHEADER`，`biBitCount=32`，`biCompression=0(BI_RGB)`，像素自底向上存储。')
w('  `AboutBox.ImageList1` 条宽 64×高 1008（= 4 列 × 63 行格子），`ImageList_32` 条宽 128×高 96（= 4 列 × 3 行）。')
w('')
w('**AND 掩码位图**：紧跟颜色位图之后，`biBitCount=1`。`bit=1` 表示该像素**透明**，`bit=0` 表示不透明。')
w('')
w('**格子排布**：位图条是一个 `cols = 条宽 / 图标宽` 列的网格，**行优先**遍历（左→右、上→下）。')
w('因此 `ImageIndex = N` 对应 `row = N // cols`、`col = N % cols` 的那个 `图标宽×图标高` 子块。两张表的 `cols` 均为 4。')
w('')
w('**透明通道合成**：颜色位图的 alpha 通道不可靠（`ImageList_32` 全为 0），故透明度统一取自 AND 掩码：')
w('`alpha = 0 if mask_bit==1 else 255`，再与颜色位图的 RGB 合成为带透明的 PNG/BMP。')
w('')

w('## 4. 提取脚本路径')
w('')
w('| 脚本 | 作用 |')
w('|---|---|')
w('| `tools/extract_icons.py` | **主提取脚本**：解析 IL 头 + 颜色/掩码位图，按 ImageIndex 切分为单个图标，输出 PNG/BMP/精灵图/索引表 |')
w('| `tools/scan_usage.py` | 统计各 ImageIndex 被哪些窗体/按钮引用（生成 `icons/imageindex_usage.json`） |')
w('| `tools/make_report.py` | 汇总生成本报告 |')
w('| `tools/explore_il.py` / `tools/decode_strip.py` | 前期格式探查（解析 IL 头、解码位图条） |')
w('')
w('运行：`python tools/extract_icons.py`')
w('')

w('## 5. 图标文件保存路径')
w('')
w('根目录：`icons/`')
w('')
w('```')
w('icons/')
w('  AboutBox_ImageList1/            # 主图标表 (16×16)')
w('    png/NNN.png                   # 249 个 RGBA PNG（带透明），NNN=ImageIndex')
w('    bmp/NNN.bmp                   # 249 个 32bpp BGRA BMP（alpha=掩码），供 Delphi/Lazarus ImageList 加载')
w('    strip_color.png               # 解码出的完整颜色位图条')
w('    strip_mask.png                # 解码出的完整 AND 掩码（白=透明）')
w('    sprite_sheet.png              # 带 ImageIndex 标注的预览网格')
w('    index_map.json                # ImageIndex -> 文件/尺寸/不透明像素数 映射')
w('  ImageList_32/                   # 次级图标表 (32×32)')
w('    png/  bmp/  strip_*  sprite_sheet.png  index_map.json')
w('  imageindex_usage.json           # ImageIndex -> 窗体/控件/Hint 使用映射')
w('```')
w('')
w('单个图标命名：`%03d.png` / `%03d.bmp`，文件名即 ImageIndex（如 `047.png` = ImageIndex 47）。')
w('')

w('## 6. ImageIndex 映射表（主图标表，含用途提示）')
w('')
w('“用途”列取自 DFM 中引用该 ImageIndex 的控件 Hint/Caption，供替换我们 ImageList 时比对按钮含义。')
w('完整数据见 `icons/AboutBox_ImageList1/index_map.json` 与 `icons/imageindex_usage.json`。')
w('')
w('| ImageIndex | 尺寸 | PNG | BMP | 引用次数 | 用途提示（取最具描述性的一条） |')
w('|---|---|---|---|---|---|')
for it in main['items']:
    idx = it['index']
    hint, cnt = hint_for(idx) if str(idx) in usage else ('', 0)
    hint = (hint or '').replace('|', '\\|').replace('\n', ' ')
    w('| %d | %dx%d | [png](icons/AboutBox_ImageList1/png/%03d.png) | [bmp](icons/AboutBox_ImageList1/bmp/%03d.bmp) | %s | %s |'
      % (idx, it['width'], it['height'], idx, idx, (str(cnt) if cnt else '—'), hint))
w('')

w('## 7. 说明与已知情况')
w('')
w('- **PE 资源路径**：`sm19.exe` 的 PE 资源里只有 `MAINICON`（1 个 `GROUP_ICON` + 4 个 `ICON`，即窗口图标）、84 个独立 `BITMAP`、21 个光标等，**都不含工具栏 ImageList**。工具栏图标只存在于 DFM 的 `TImageList.Bitmap` 中，故采用 DFM 路径提取（这是正确来源）。')
w('- **越界 ImageIndex**：DFM 中有 3 个**隐藏**（`Visible = False`）的调试按钮（`ComputePasswordBtn`、`Test`、`Profiler`，位于 023 元素窗体）引用了 ImageIndex 333–335，超出 249 范围。它们在原版中也不显示图标（或运行时动态填充），对可见工具栏无影响；所有**可见**图标按钮的 ImageIndex 均落在 0–248 内，已全部提取。')
w('- **未改动 `.pas`**：按要求，本次仅提取图标并建立 ImageIndex 对应关系，未修改 `uAboutBox.pas` / `uElWind.pas` 等源码。')
w('')

# write with utf-8
out = os.path.join(ROOT, 'ICONS_EXTRACTED.md')
with open(out, 'w', encoding='utf-8') as f:
    f.write('\n'.join(L))
print('wrote', out, '(%d lines)' % len(L))

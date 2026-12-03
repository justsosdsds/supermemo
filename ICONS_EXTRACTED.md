# SuperMemo 19 图标提取报告

从原版 `C:\supermemo\sm19.exe` 中提取嵌入式 Delphi `TImageList` 图标，用于替换我们 `.lfm` 中的替代图标（工具栏按钮「空」的问题）。

> 提取过程**只读**了 `sm19.exe`（实际读取的是先前已解析出的 DFM 数据 `work\dfm_json\*.json`），未写入/修改原版任何文件，未触碰 `C:\supermemo\systems\`，未执行 git commit。

---

## 1. 找到了多少个图标

| ImageList | 用途 | 图标尺寸 | 数量 (ImageIndex) |
|---|---|---|---|
| `AboutBox.ImageList1` | 全局工具栏图标表（被 89 个窗体引用） | 16×16 | **249** (0–248) |
| `ImageList_32`（023 窗体本地） | 次级 32×32 图标表 | 32×32 | **10** (0–9) |

合计提取 **259** 个图标。主图标表 `AboutBox.ImageList1` 就是工具栏按钮 `ImageIndex` 引用的那张表。

**ImageIndex 与图标一一对应**：`ImageIndex = N` 就是位图条（strip）里按行优先（先左→右，再上→下）排列的第 `N` 个图标。

## 2. 图标预览（Sprite Sheet）

### 2.1 主图标表 `AboutBox.ImageList1`（16×16，共 249 个）

下图按 ImageIndex 顺序（20 列网格，左上角为 0，逐行递增）排列，每个图标下方标注其 ImageIndex；棋盘格表示透明区域。

![AboutBox.ImageList1 sprite sheet](icons/AboutBox_ImageList1/sprite_sheet.png)

### 2.2 次级图标表 `ImageList_32`（32×32，共 10 个）

![ImageList_32 sprite sheet](icons/ImageList_32/sprite_sheet.png)

## 3. DFM 中 ImageList 数据的格式解析结果

Delphi `TImageList` 在 DFM 里以 `Bitmap` 二进制属性保存（十六进制存储于解析出的 JSON 中）。其结构为：

```
[ 28 字节 IL 头 ][ 颜色位图 BMP (32bpp, 自底向上) ][ AND 掩码位图 BMP (1bpp, 自底向上) ]
```

**IL 头（前 28 字节）** 字段：

| 偏移 | 长度 | 含义 | `AboutBox.ImageList1` | `ImageList_32` |
|---|---|---|---|---|
| 0 | 2 | 魔数 `IL` (49 4C) | `IL` | `IL` |
| 2 | 2 | 版本 `01 01` | 1.1 | 1.1 |
| 4 | 2 | 图标数量 (u16) | 249 | 10 |
| 6 | 2 | (未确定/内部计数) | 2560 | 440 |
| 8 | 2 | (未确定/内部计数) | 10768 | 1168 |
| 10 | 2 | 图标宽度 (u16) | 16 | 32 |
| 12 | 2 | 图标高度 (u16) | 16 | 32 |
| 14 | … | 填充/对齐至 28 字节 | — | — |

**颜色位图**：`BITMAPFILEHEADER`+`BITMAPINFOHEADER`，`biBitCount=32`，`biCompression=0(BI_RGB)`，像素自底向上存储。
  `AboutBox.ImageList1` 条宽 64×高 1008（= 4 列 × 63 行格子），`ImageList_32` 条宽 128×高 96（= 4 列 × 3 行）。

**AND 掩码位图**：紧跟颜色位图之后，`biBitCount=1`。`bit=1` 表示该像素**透明**，`bit=0` 表示不透明。

**格子排布**：位图条是一个 `cols = 条宽 / 图标宽` 列的网格，**行优先**遍历（左→右、上→下）。
因此 `ImageIndex = N` 对应 `row = N // cols`、`col = N % cols` 的那个 `图标宽×图标高` 子块。两张表的 `cols` 均为 4。

**透明通道合成**：颜色位图的 alpha 通道不可靠（`ImageList_32` 全为 0），故透明度统一取自 AND 掩码：
`alpha = 0 if mask_bit==1 else 255`，再与颜色位图的 RGB 合成为带透明的 PNG/BMP。

## 4. 提取脚本路径

| 脚本 | 作用 |
|---|---|
| `tools/extract_icons.py` | **主提取脚本**：解析 IL 头 + 颜色/掩码位图，按 ImageIndex 切分为单个图标，输出 PNG/BMP/精灵图/索引表 |
| `tools/scan_usage.py` | 统计各 ImageIndex 被哪些窗体/按钮引用（生成 `icons/imageindex_usage.json`） |
| `tools/make_report.py` | 汇总生成本报告 |
| `tools/explore_il.py` / `tools/decode_strip.py` | 前期格式探查（解析 IL 头、解码位图条） |

运行：`python tools/extract_icons.py`

## 5. 图标文件保存路径

根目录：`icons/`

```
icons/
  AboutBox_ImageList1/            # 主图标表 (16×16)
    png/NNN.png                   # 249 个 RGBA PNG（带透明），NNN=ImageIndex
    bmp/NNN.bmp                   # 249 个 32bpp BGRA BMP（alpha=掩码），供 Delphi/Lazarus ImageList 加载
    strip_color.png               # 解码出的完整颜色位图条
    strip_mask.png                # 解码出的完整 AND 掩码（白=透明）
    sprite_sheet.png              # 带 ImageIndex 标注的预览网格
    index_map.json                # ImageIndex -> 文件/尺寸/不透明像素数 映射
  ImageList_32/                   # 次级图标表 (32×32)
    png/  bmp/  strip_*  sprite_sheet.png  index_map.json
  imageindex_usage.json           # ImageIndex -> 窗体/控件/Hint 使用映射
```

单个图标命名：`%03d.png` / `%03d.bmp`，文件名即 ImageIndex（如 `047.png` = ImageIndex 47）。

## 6. ImageIndex 映射表（主图标表，含用途提示）

“用途”列取自 DFM 中引用该 ImageIndex 的控件 Hint/Caption，供替换我们 ImageList 时比对按钮含义。
完整数据见 `icons/AboutBox_ImageList1/index_map.json` 与 `icons/imageindex_usage.json`。

| ImageIndex | 尺寸 | PNG | BMP | 引用次数 | 用途提示（取最具描述性的一条） |
|---|---|---|---|---|---|
| 0 | 16x16 | [png](icons/AboutBox_ImageList1/png/000.png) | [bmp](icons/AboutBox_ImageList1/bmp/000.bmp) | 4 | Reindex registry or recover linked registries (e.g. transcription registry) |
| 1 | 16x16 | [png](icons/AboutBox_ImageList1/png/001.png) | [bmp](icons/AboutBox_ImageList1/bmp/001.bmp) | 10 | Convert text to a numbered list in rich text components (HTML or RTF) |
| 2 | 16x16 | [png](icons/AboutBox_ImageList1/png/002.png) | [bmp](icons/AboutBox_ImageList1/bmp/002.bmp) | 9 | Get help on element parameters dialog |
| 3 | 16x16 | [png](icons/AboutBox_ImageList1/png/003.png) | [bmp](icons/AboutBox_ImageList1/bmp/003.bmp) | 6 | Arrange windows in the classic style known from SuperMemo 6 |
| 4 | 16x16 | [png](icons/AboutBox_ImageList1/png/004.png) | [bmp](icons/AboutBox_ImageList1/bmp/004.bmp) | 10 | Open element menu (Alt+F10)(same as right click over the element toolbar) |
| 5 | 16x16 | [png](icons/AboutBox_ImageList1/png/005.png) | [bmp](icons/AboutBox_ImageList1/bmp/005.bmp) | 18 | Options for search registry for substrings (and replacing strings) |
| 6 | 16x16 | [png](icons/AboutBox_ImageList1/png/006.png) | [bmp](icons/AboutBox_ImageList1/bmp/006.bmp) | 10 | Create an unformatted text component (as in Notepad) |
| 7 | 16x16 | [png](icons/AboutBox_ImageList1/png/007.png) | [bmp](icons/AboutBox_ImageList1/bmp/007.bmp) | 8 | View the calendar of repetitions (Ctrl+W) |
| 8 | 16x16 | [png](icons/AboutBox_ImageList1/png/008.png) | [bmp](icons/AboutBox_ImageList1/bmp/008.bmp) | 3 | Add a new task to the current tasklist |
| 9 | 16x16 | [png](icons/AboutBox_ImageList1/png/009.png) | [bmp](icons/AboutBox_ImageList1/bmp/009.bmp) | 2 | Display component number tags |
| 10 | 16x16 | [png](icons/AboutBox_ImageList1/png/010.png) | [bmp](icons/AboutBox_ImageList1/bmp/010.bmp) | 3 | Create a text input component (Spell-Pad) |
| 11 | 16x16 | [png](icons/AboutBox_ImageList1/png/011.png) | [bmp](icons/AboutBox_ImageList1/bmp/011.bmp) | 1 | Change the bold attribute of the font |
| 12 | 16x16 | [png](icons/AboutBox_ImageList1/png/012.png) | [bmp](icons/AboutBox_ImageList1/bmp/012.bmp) | 2 | Open a browser with sources of all extracts and clozes in the present browser |
| 13 | 16x16 | [png](icons/AboutBox_ImageList1/png/013.png) | [bmp](icons/AboutBox_ImageList1/bmp/013.bmp) | — |  |
| 14 | 16x16 | [png](icons/AboutBox_ImageList1/png/014.png) | [bmp](icons/AboutBox_ImageList1/bmp/014.bmp) | 1 | Change to the next display mode |
| 15 | 16x16 | [png](icons/AboutBox_ImageList1/png/015.png) | [bmp](icons/AboutBox_ImageList1/bmp/015.bmp) | 2 | List the activities that have contributed to schedule delays |
| 16 | 16x16 | [png](icons/AboutBox_ImageList1/png/016.png) | [bmp](icons/AboutBox_ImageList1/bmp/016.bmp) | 20 | Delete processed texts, or all texts, or the entire element (depending on the context)(Ctrl+Shift+Enter) |
| 17 | 16x16 | [png](icons/AboutBox_ImageList1/png/017.png) | [bmp](icons/AboutBox_ImageList1/bmp/017.bmp) | 3 | Change the color of the current component, its background or of the entire element |
| 18 | 16x16 | [png](icons/AboutBox_ImageList1/png/018.png) | [bmp](icons/AboutBox_ImageList1/bmp/018.bmp) | — |  |
| 19 | 16x16 | [png](icons/AboutBox_ImageList1/png/019.png) | [bmp](icons/AboutBox_ImageList1/bmp/019.bmp) | 2 | Import any file that cannot be used with other components (e.g. PDF, DOC, HLP, CHM, etc.) |
| 20 | 16x16 | [png](icons/AboutBox_ImageList1/png/020.png) | [bmp](icons/AboutBox_ImageList1/bmp/020.bmp) | — |  |
| 21 | 16x16 | [png](icons/AboutBox_ImageList1/png/021.png) | [bmp](icons/AboutBox_ImageList1/bmp/021.bmp) | 3 | Split the selected activity in two |
| 22 | 16x16 | [png](icons/AboutBox_ImageList1/png/022.png) | [bmp](icons/AboutBox_ImageList1/bmp/022.bmp) | 6 | Stop the current alarm and hide the Alarm toolbar |
| 23 | 16x16 | [png](icons/AboutBox_ImageList1/png/023.png) | [bmp](icons/AboutBox_ImageList1/bmp/023.bmp) | 24 | View the currently selected element using the selected registry member (or first element on the list if none selected) |
| 24 | 16x16 | [png](icons/AboutBox_ImageList1/png/024.png) | [bmp](icons/AboutBox_ImageList1/bmp/024.bmp) | 8 | Choose a font for the selected text or the entire component |
| 25 | 16x16 | [png](icons/AboutBox_ImageList1/png/025.png) | [bmp](icons/AboutBox_ImageList1/bmp/025.bmp) | 2 | Change the color of the current font |
| 26 | 16x16 | [png](icons/AboutBox_ImageList1/png/026.png) | [bmp](icons/AboutBox_ImageList1/bmp/026.bmp) | 1 | Decrease font size (Ctrl+[) |
| 27 | 16x16 | [png](icons/AboutBox_ImageList1/png/027.png) | [bmp](icons/AboutBox_ImageList1/bmp/027.bmp) | 1 | Increase font size (Ctrl+]) |
| 28 | 16x16 | [png](icons/AboutBox_ImageList1/png/028.png) | [bmp](icons/AboutBox_ImageList1/bmp/028.bmp) | 3 | Open SuperMemo Commander for a list of quick mnemonic commands (Ctrl+Enter) |
| 29 | 16x16 | [png](icons/AboutBox_ImageList1/png/029.png) | [bmp](icons/AboutBox_ImageList1/bmp/029.bmp) | 5 | Create a formatted text component (HTML format interpreted as in Internet Explorer) |
| 30 | 16x16 | [png](icons/AboutBox_ImageList1/png/030.png) | [bmp](icons/AboutBox_ImageList1/bmp/030.bmp) | 6 | Review images used in the collection (open the image registry) |
| 31 | 16x16 | [png](icons/AboutBox_ImageList1/png/031.png) | [bmp](icons/AboutBox_ImageList1/bmp/031.bmp) | 3 | Display information about the currently selected node |
| 32 | 16x16 | [png](icons/AboutBox_ImageList1/png/032.png) | [bmp](icons/AboutBox_ImageList1/bmp/032.bmp) | 1 | Change the italic attribute of the font |
| 33 | 16x16 | [png](icons/AboutBox_ImageList1/png/033.png) | [bmp](icons/AboutBox_ImageList1/bmp/033.bmp) | 2 | Select a new schedule |
| 34 | 16x16 | [png](icons/AboutBox_ImageList1/png/034.png) | [bmp](icons/AboutBox_ImageList1/bmp/034.bmp) | 17 | Review all the material in the browser in the presently displayed sequence (Ctrl+Shift+L) |
| 35 | 16x16 | [png](icons/AboutBox_ImageList1/png/035.png) | [bmp](icons/AboutBox_ImageList1/bmp/035.bmp) | — |  |
| 36 | 16x16 | [png](icons/AboutBox_ImageList1/png/036.png) | [bmp](icons/AboutBox_ImageList1/bmp/036.bmp) | 3 | Generate the title of the node from the titles of documents to be imported |
| 37 | 16x16 | [png](icons/AboutBox_ImageList1/png/037.png) | [bmp](icons/AboutBox_ImageList1/bmp/037.bmp) | 2 | Check for import all SuperMemo wiki documents (Help, SuperMemopedia, Guru, etc.) |
| 38 | 16x16 | [png](icons/AboutBox_ImageList1/png/038.png) | [bmp](icons/AboutBox_ImageList1/bmp/038.bmp) | — |  |
| 39 | 16x16 | [png](icons/AboutBox_ImageList1/png/039.png) | [bmp](icons/AboutBox_ImageList1/bmp/039.bmp) | 2 | Create a new collection to which you can add your own learning material |
| 40 | 16x16 | [png](icons/AboutBox_ImageList1/png/040.png) | [bmp](icons/AboutBox_ImageList1/bmp/040.bmp) | 1 | Insert an OLE object (e.g. Excel spreadsheet or Word document) |
| 41 | 16x16 | [png](icons/AboutBox_ImageList1/png/041.png) | [bmp](icons/AboutBox_ImageList1/bmp/041.bmp) | 7 | Switch to a randomly selected item in the registry (F11) |
| 42 | 16x16 | [png](icons/AboutBox_ImageList1/png/042.png) | [bmp](icons/AboutBox_ImageList1/bmp/042.bmp) | 8 | Export the current tasklist as a text file |
| 43 | 16x16 | [png](icons/AboutBox_ImageList1/png/043.png) | [bmp](icons/AboutBox_ImageList1/bmp/043.bmp) | 8 | Edit the file associated with the component (e.g. use Front Page for HTML files, MS Word for RTF files, etc.) |
| 44 | 16x16 | [png](icons/AboutBox_ImageList1/png/044.png) | [bmp](icons/AboutBox_ImageList1/bmp/044.bmp) | — |  |
| 45 | 16x16 | [png](icons/AboutBox_ImageList1/png/045.png) | [bmp](icons/AboutBox_ImageList1/bmp/045.bmp) | 3 | Pause or restart the playback (the number shows the playback position in seconds) |
| 46 | 16x16 | [png](icons/AboutBox_ImageList1/png/046.png) | [bmp](icons/AboutBox_ImageList1/bmp/046.bmp) | — |  |
| 47 | 16x16 | [png](icons/AboutBox_ImageList1/png/047.png) | [bmp](icons/AboutBox_ImageList1/bmp/047.bmp) | 10 | Open a menu with operations for processing elements belonging to a given branch |
| 48 | 16x16 | [png](icons/AboutBox_ImageList1/png/048.png) | [bmp](icons/AboutBox_ImageList1/bmp/048.bmp) | 1 | Replace texts with their phonetic transcription |
| 49 | 16x16 | [png](icons/AboutBox_ImageList1/png/049.png) | [bmp](icons/AboutBox_ImageList1/bmp/049.bmp) | — |  |
| 50 | 16x16 | [png](icons/AboutBox_ImageList1/png/050.png) | [bmp](icons/AboutBox_ImageList1/bmp/050.bmp) | 1 | Create a formatted text component (RTF format interpreted like in Wordpad) |
| 51 | 16x16 | [png](icons/AboutBox_ImageList1/png/051.png) | [bmp](icons/AboutBox_ImageList1/bmp/051.bmp) | 13 | Save data with homeostatic decline in alertness in an Excel file |
| 52 | 16x16 | [png](icons/AboutBox_ImageList1/png/052.png) | [bmp](icons/AboutBox_ImageList1/bmp/052.bmp) | 9 | Review sounds used in the collection (open the sound registry) |
| 53 | 16x16 | [png](icons/AboutBox_ImageList1/png/053.png) | [bmp](icons/AboutBox_ImageList1/bmp/053.bmp) | 2 | Align Contents with the Element and Element data windows for easy contents review |
| 54 | 16x16 | [png](icons/AboutBox_ImageList1/png/054.png) | [bmp](icons/AboutBox_ImageList1/bmp/054.bmp) | 1 | Open or close an additional Contents window for drag-and-drop operations |
| 55 | 16x16 | [png](icons/AboutBox_ImageList1/png/055.png) | [bmp](icons/AboutBox_ImageList1/bmp/055.bmp) | — |  |
| 56 | 16x16 | [png](icons/AboutBox_ImageList1/png/056.png) | [bmp](icons/AboutBox_ImageList1/bmp/056.bmp) | 2 | Go to the start position of the current extract |
| 57 | 16x16 | [png](icons/AboutBox_ImageList1/png/057.png) | [bmp](icons/AboutBox_ImageList1/bmp/057.bmp) | 3 | Synchronize the element displayed in the element window with the current selection in the browser |
| 58 | 16x16 | [png](icons/AboutBox_ImageList1/png/058.png) | [bmp](icons/AboutBox_ImageList1/bmp/058.bmp) | 2 | Collapse the current branch (Alt+Ctrl+Enter) |
| 59 | 16x16 | [png](icons/AboutBox_ImageList1/png/059.png) | [bmp](icons/AboutBox_ImageList1/bmp/059.bmp) | 1 | Create an elliptic shape |
| 60 | 16x16 | [png](icons/AboutBox_ImageList1/png/060.png) | [bmp](icons/AboutBox_ImageList1/bmp/060.bmp) | 2 | Tile edited/dragged components into equal rows and columns |
| 61 | 16x16 | [png](icons/AboutBox_ImageList1/png/061.png) | [bmp](icons/AboutBox_ImageList1/bmp/061.bmp) | — |  |
| 62 | 16x16 | [png](icons/AboutBox_ImageList1/png/062.png) | [bmp](icons/AboutBox_ImageList1/bmp/062.bmp) | 1 | Change the underline attribute of the font |
| 63 | 16x16 | [png](icons/AboutBox_ImageList1/png/063.png) | [bmp](icons/AboutBox_ImageList1/bmp/063.bmp) | 4 | Add a video component for playing movies (e.g. in incremental video) |
| 64 | 16x16 | [png](icons/AboutBox_ImageList1/png/064.png) | [bmp](icons/AboutBox_ImageList1/bmp/064.bmp) | 2 | Set a fixed start time that cannot be changed automatically |
| 65 | 16x16 | [png](icons/AboutBox_ImageList1/png/065.png) | [bmp](icons/AboutBox_ImageList1/bmp/065.bmp) | 3 | Save the current layout of windows as your default layout |
| 66 | 16x16 | [png](icons/AboutBox_ImageList1/png/066.png) | [bmp](icons/AboutBox_ImageList1/bmp/066.bmp) | 3 | Restore the windows layout chosen as the default layout |
| 67 | 16x16 | [png](icons/AboutBox_ImageList1/png/067.png) | [bmp](icons/AboutBox_ImageList1/bmp/067.bmp) | 4 | Open a dialog with the list of layouts used in SuperMemo |
| 68 | 16x16 | [png](icons/AboutBox_ImageList1/png/068.png) | [bmp](icons/AboutBox_ImageList1/bmp/068.bmp) | 5 | Open a help page with information about the Statistics window (F1) |
| 69 | 16x16 | [png](icons/AboutBox_ImageList1/png/069.png) | [bmp](icons/AboutBox_ImageList1/bmp/069.bmp) | 7 | Sort repetitions by priority (using a define degree of randomization) |
| 70 | 16x16 | [png](icons/AboutBox_ImageList1/png/070.png) | [bmp](icons/AboutBox_ImageList1/bmp/070.bmp) | 6 | Go to the currently selected element on the element list (or first element if none selected) |
| 71 | 16x16 | [png](icons/AboutBox_ImageList1/png/071.png) | [bmp](icons/AboutBox_ImageList1/bmp/071.bmp) | — |  |
| 72 | 16x16 | [png](icons/AboutBox_ImageList1/png/072.png) | [bmp](icons/AboutBox_ImageList1/bmp/072.bmp) | 6 | Accept the currently selected element as your choice (e.g. for a hyperlink, etc.)(Enter) |
| 73 | 16x16 | [png](icons/AboutBox_ImageList1/png/073.png) | [bmp](icons/AboutBox_ImageList1/bmp/073.bmp) | 6 | Open a child browser with only elements belonging to a given branch in the contents window |
| 74 | 16x16 | [png](icons/AboutBox_ImageList1/png/074.png) | [bmp](icons/AboutBox_ImageList1/bmp/074.bmp) | 2 | Show the list of most recently visited elements |
| 75 | 16x16 | [png](icons/AboutBox_ImageList1/png/075.png) | [bmp](icons/AboutBox_ImageList1/bmp/075.bmp) | — |  |
| 76 | 16x16 | [png](icons/AboutBox_ImageList1/png/076.png) | [bmp](icons/AboutBox_ImageList1/bmp/076.bmp) | 2 | Align texts right |
| 77 | 16x16 | [png](icons/AboutBox_ImageList1/png/077.png) | [bmp](icons/AboutBox_ImageList1/bmp/077.bmp) | 3 | Align text left, right or center |
| 78 | 16x16 | [png](icons/AboutBox_ImageList1/png/078.png) | [bmp](icons/AboutBox_ImageList1/bmp/078.bmp) | 4 | Do not close the browser with the selected document |
| 79 | 16x16 | [png](icons/AboutBox_ImageList1/png/079.png) | [bmp](icons/AboutBox_ImageList1/bmp/079.bmp) | 1 | Add a bullet to the edited text (Ctrl+Shift+L) |
| 80 | 16x16 | [png](icons/AboutBox_ImageList1/png/080.png) | [bmp](icons/AboutBox_ImageList1/bmp/080.bmp) | 2 | View element source data without applying the template |
| 81 | 16x16 | [png](icons/AboutBox_ImageList1/png/081.png) | [bmp](icons/AboutBox_ImageList1/bmp/081.bmp) | 9 | Copy the picture, text, element, etc. to the clipboard |
| 82 | 16x16 | [png](icons/AboutBox_ImageList1/png/082.png) | [bmp](icons/AboutBox_ImageList1/bmp/082.bmp) | 6 | Paste element from clipboard and add it to the current concept group |
| 83 | 16x16 | [png](icons/AboutBox_ImageList1/png/083.png) | [bmp](icons/AboutBox_ImageList1/bmp/083.bmp) | 1 | Start or stop the learning time stopwatch |
| 84 | 16x16 | [png](icons/AboutBox_ImageList1/png/084.png) | [bmp](icons/AboutBox_ImageList1/bmp/084.bmp) | 2 | Set the requested activity time lengths to optimally adjusted lengths |
| 85 | 16x16 | [png](icons/AboutBox_ImageList1/png/085.png) | [bmp](icons/AboutBox_ImageList1/bmp/085.bmp) | — |  |
| 86 | 16x16 | [png](icons/AboutBox_ImageList1/png/086.png) | [bmp](icons/AboutBox_ImageList1/bmp/086.bmp) | 4 | Open a child browser with all topics included in the current browser |
| 87 | 16x16 | [png](icons/AboutBox_ImageList1/png/087.png) | [bmp](icons/AboutBox_ImageList1/bmp/087.bmp) | — |  |
| 88 | 16x16 | [png](icons/AboutBox_ImageList1/png/088.png) | [bmp](icons/AboutBox_ImageList1/bmp/088.bmp) | 1 | Delete the currently opened collection |
| 89 | 16x16 | [png](icons/AboutBox_ImageList1/png/089.png) | [bmp](icons/AboutBox_ImageList1/bmp/089.bmp) | — |  |
| 90 | 16x16 | [png](icons/AboutBox_ImageList1/png/090.png) | [bmp](icons/AboutBox_ImageList1/bmp/090.bmp) | 1 | Decrease HTML indent |
| 91 | 16x16 | [png](icons/AboutBox_ImageList1/png/091.png) | [bmp](icons/AboutBox_ImageList1/bmp/091.bmp) | 1 | Increase HTML indent |
| 92 | 16x16 | [png](icons/AboutBox_ImageList1/png/092.png) | [bmp](icons/AboutBox_ImageList1/bmp/092.bmp) | 1 | Change selected HTML text to subscript |
| 93 | 16x16 | [png](icons/AboutBox_ImageList1/png/093.png) | [bmp](icons/AboutBox_ImageList1/bmp/093.bmp) | 1 | Change selected HTML text to superscript |
| 94 | 16x16 | [png](icons/AboutBox_ImageList1/png/094.png) | [bmp](icons/AboutBox_ImageList1/bmp/094.bmp) | 1 | Schedule repetition of elements listed in the browser for today |
| 95 | 16x16 | [png](icons/AboutBox_ImageList1/png/095.png) | [bmp](icons/AboutBox_ImageList1/bmp/095.bmp) | 4 | Postpone the repetition of outstanding elements |
| 96 | 16x16 | [png](icons/AboutBox_ImageList1/png/096.png) | [bmp](icons/AboutBox_ImageList1/bmp/096.bmp) | — |  |
| 97 | 16x16 | [png](icons/AboutBox_ImageList1/png/097.png) | [bmp](icons/AboutBox_ImageList1/bmp/097.bmp) | 7 | Set all components in editing mode (same as Alt+click) |
| 98 | 16x16 | [png](icons/AboutBox_ImageList1/png/098.png) | [bmp](icons/AboutBox_ImageList1/bmp/098.bmp) | 1 | Create a rectangular shape |
| 99 | 16x16 | [png](icons/AboutBox_ImageList1/png/099.png) | [bmp](icons/AboutBox_ImageList1/bmp/099.bmp) | 2 | Create a rounded rectangular shape |
| 100 | 16x16 | [png](icons/AboutBox_ImageList1/png/100.png) | [bmp](icons/AboutBox_ImageList1/bmp/100.bmp) | 1 | Create a quick backup |
| 101 | 16x16 | [png](icons/AboutBox_ImageList1/png/101.png) | [bmp](icons/AboutBox_ImageList1/bmp/101.bmp) | 6 | Allow dragging the current component (same as double Alt+click) |
| 102 | 16x16 | [png](icons/AboutBox_ImageList1/png/102.png) | [bmp](icons/AboutBox_ImageList1/bmp/102.bmp) | 2 | Align components in dragging and editing modes |
| 103 | 16x16 | [png](icons/AboutBox_ImageList1/png/103.png) | [bmp](icons/AboutBox_ImageList1/bmp/103.bmp) | 2 | Browse all elements that are topics |
| 104 | 16x16 | [png](icons/AboutBox_ImageList1/png/104.png) | [bmp](icons/AboutBox_ImageList1/bmp/104.bmp) | 2 | Browse all elements that are items |
| 105 | 16x16 | [png](icons/AboutBox_ImageList1/png/105.png) | [bmp](icons/AboutBox_ImageList1/bmp/105.bmp) | 2 | Spread the priority of elements in the browser in a selected range in proportion to current priority |
| 106 | 16x16 | [png](icons/AboutBox_ImageList1/png/106.png) | [bmp](icons/AboutBox_ImageList1/bmp/106.bmp) | 10 | Find a text in the displayed article (F3 to repeat the same search) |
| 107 | 16x16 | [png](icons/AboutBox_ImageList1/png/107.png) | [bmp](icons/AboutBox_ImageList1/bmp/107.bmp) | 6 | Search and replace a given text with another text in the entire collection (Ctrl+R) |
| 108 | 16x16 | [png](icons/AboutBox_ImageList1/png/108.png) | [bmp](icons/AboutBox_ImageList1/bmp/108.bmp) | 2 | Add a picture to all elements in the browser |
| 109 | 16x16 | [png](icons/AboutBox_ImageList1/png/109.png) | [bmp](icons/AboutBox_ImageList1/bmp/109.bmp) | 3 | Open a child browser with all elements that are not selected |
| 110 | 16x16 | [png](icons/AboutBox_ImageList1/png/110.png) | [bmp](icons/AboutBox_ImageList1/bmp/110.bmp) | 5 | Create a new registry subset from the selected members |
| 111 | 16x16 | [png](icons/AboutBox_ImageList1/png/111.png) | [bmp](icons/AboutBox_ImageList1/bmp/111.bmp) | — |  |
| 112 | 16x16 | [png](icons/AboutBox_ImageList1/png/112.png) | [bmp](icons/AboutBox_ImageList1/bmp/112.bmp) | 6 | Browse all elements that have been committed to the learning process |
| 113 | 16x16 | [png](icons/AboutBox_ImageList1/png/113.png) | [bmp](icons/AboutBox_ImageList1/bmp/113.bmp) | 6 | Save or load element templates to and from files and/or registries |
| 114 | 16x16 | [png](icons/AboutBox_ImageList1/png/114.png) | [bmp](icons/AboutBox_ImageList1/bmp/114.bmp) | 1 | Shorten item intervals |
| 115 | 16x16 | [png](icons/AboutBox_ImageList1/png/115.png) | [bmp](icons/AboutBox_ImageList1/bmp/115.bmp) | 3 | Shorten absolute intervals of topics listed in the browser |
| 116 | 16x16 | [png](icons/AboutBox_ImageList1/png/116.png) | [bmp](icons/AboutBox_ImageList1/bmp/116.bmp) | 1 | Show only waking times |
| 117 | 16x16 | [png](icons/AboutBox_ImageList1/png/117.png) | [bmp](icons/AboutBox_ImageList1/bmp/117.bmp) | 1 | Show only retirement times |
| 118 | 16x16 | [png](icons/AboutBox_ImageList1/png/118.png) | [bmp](icons/AboutBox_ImageList1/bmp/118.bmp) | 3 | Consolidate sleep blocks for circadian graph display |
| 119 | 16x16 | [png](icons/AboutBox_ImageList1/png/119.png) | [bmp](icons/AboutBox_ImageList1/bmp/119.bmp) | 2 | Switch between hours and relative hours (i.e. hours counted from arising) |
| 120 | 16x16 | [png](icons/AboutBox_ImageList1/png/120.png) | [bmp](icons/AboutBox_ImageList1/bmp/120.bmp) | — |  |
| 121 | 16x16 | [png](icons/AboutBox_ImageList1/png/121.png) | [bmp](icons/AboutBox_ImageList1/bmp/121.bmp) | 2 | Translate texts when mouse is moved over the component |
| 122 | 16x16 | [png](icons/AboutBox_ImageList1/png/122.png) | [bmp](icons/AboutBox_ImageList1/bmp/122.bmp) | 1 | &All |
| 123 | 16x16 | [png](icons/AboutBox_ImageList1/png/123.png) | [bmp](icons/AboutBox_ImageList1/bmp/123.bmp) | — |  |
| 124 | 16x16 | [png](icons/AboutBox_ImageList1/png/124.png) | [bmp](icons/AboutBox_ImageList1/bmp/124.bmp) | 1 | Show browser elements as thumbs (i.e. small pictures) |
| 125 | 16x16 | [png](icons/AboutBox_ImageList1/png/125.png) | [bmp](icons/AboutBox_ImageList1/bmp/125.bmp) | 1 | Pick a starting day for data display |
| 126 | 16x16 | [png](icons/AboutBox_ImageList1/png/126.png) | [bmp](icons/AboutBox_ImageList1/bmp/126.bmp) | 1 | Pick an ending day for data display |
| 127 | 16x16 | [png](icons/AboutBox_ImageList1/png/127.png) | [bmp](icons/AboutBox_ImageList1/bmp/127.bmp) | 1 | Re-compute circadian approximations on current sleep data |
| 128 | 16x16 | [png](icons/AboutBox_ImageList1/png/128.png) | [bmp](icons/AboutBox_ImageList1/bmp/128.bmp) | 2 | Go to the parent text, to the origin (the orginal text), or to the original article on the web |
| 129 | 16x16 | [png](icons/AboutBox_ImageList1/png/129.png) | [bmp](icons/AboutBox_ImageList1/bmp/129.bmp) | 4 | Convert the selected keyword into a deletion and produce a new cloze item (Alt+Z) |
| 130 | 16x16 | [png](icons/AboutBox_ImageList1/png/130.png) | [bmp](icons/AboutBox_ImageList1/bmp/130.bmp) | 10 | Mail file to SuperMemo R&D for research purposes |
| 131 | 16x16 | [png](icons/AboutBox_ImageList1/png/131.png) | [bmp](icons/AboutBox_ImageList1/bmp/131.bmp) | 3 | Go to the master node of the collection |
| 132 | 16x16 | [png](icons/AboutBox_ImageList1/png/132.png) | [bmp](icons/AboutBox_ImageList1/bmp/132.bmp) | 3 | Go to the furthest scheduled element |
| 133 | 16x16 | [png](icons/AboutBox_ImageList1/png/133.png) | [bmp](icons/AboutBox_ImageList1/bmp/133.bmp) | 4 | Go to the previous element in the knowledge tree |
| 134 | 16x16 | [png](icons/AboutBox_ImageList1/png/134.png) | [bmp](icons/AboutBox_ImageList1/bmp/134.bmp) | 4 | View the subsequent subset in registry subset hierarchy |
| 135 | 16x16 | [png](icons/AboutBox_ImageList1/png/135.png) | [bmp](icons/AboutBox_ImageList1/bmp/135.bmp) | 2 | Go to the parent of the currently displayed element |
| 136 | 16x16 | [png](icons/AboutBox_ImageList1/png/136.png) | [bmp](icons/AboutBox_ImageList1/bmp/136.bmp) | 2 | Go to the previously visited element (Alt+Left) |
| 137 | 16x16 | [png](icons/AboutBox_ImageList1/png/137.png) | [bmp](icons/AboutBox_ImageList1/bmp/137.bmp) | 2 | Move forwards on the history list (i.e. list of recently visited elements) |
| 138 | 16x16 | [png](icons/AboutBox_ImageList1/png/138.png) | [bmp](icons/AboutBox_ImageList1/bmp/138.bmp) | 8 | Open a child browser with elements whose priority surpasses a selected value |
| 139 | 16x16 | [png](icons/AboutBox_ImageList1/png/139.png) | [bmp](icons/AboutBox_ImageList1/bmp/139.bmp) | 7 | Paste an element from the clipboard (Ctrl+V) |
| 140 | 16x16 | [png](icons/AboutBox_ImageList1/png/140.png) | [bmp](icons/AboutBox_ImageList1/bmp/140.bmp) | 2 | Add a note (e.g. to type in a text of a new HTML topic)(Alt+N) |
| 141 | 16x16 | [png](icons/AboutBox_ImageList1/png/141.png) | [bmp](icons/AboutBox_ImageList1/bmp/141.bmp) | 9 | Import from the web (documents, pictures, Wikipedia articles, YouTube videos, etc.)(Shift+F8) |
| 142 | 16x16 | [png](icons/AboutBox_ImageList1/png/142.png) | [bmp](icons/AboutBox_ImageList1/bmp/142.bmp) | 3 | Change the interval and the date of the next review by executing a repetition now (Ctrl+Shift+R) |
| 143 | 16x16 | [png](icons/AboutBox_ImageList1/png/143.png) | [bmp](icons/AboutBox_ImageList1/bmp/143.bmp) | 9 | Switch from presentation to editing or to dragging and resizing |
| 144 | 16x16 | [png](icons/AboutBox_ImageList1/png/144.png) | [bmp](icons/AboutBox_ImageList1/bmp/144.bmp) | 7 | Open a child browser that includes only article extracts (as opposed to top-level articles) |
| 145 | 16x16 | [png](icons/AboutBox_ImageList1/png/145.png) | [bmp](icons/AboutBox_ImageList1/bmp/145.bmp) | — |  |
| 146 | 16x16 | [png](icons/AboutBox_ImageList1/png/146.png) | [bmp](icons/AboutBox_ImageList1/bmp/146.bmp) | — |  |
| 147 | 16x16 | [png](icons/AboutBox_ImageList1/png/147.png) | [bmp](icons/AboutBox_ImageList1/bmp/147.bmp) | — |  |
| 148 | 16x16 | [png](icons/AboutBox_ImageList1/png/148.png) | [bmp](icons/AboutBox_ImageList1/bmp/148.bmp) | 5 | Duplicate the current element (and make it a child) |
| 149 | 16x16 | [png](icons/AboutBox_ImageList1/png/149.png) | [bmp](icons/AboutBox_ImageList1/bmp/149.bmp) | 3 | Remove formatting from the selected text or from the entire component |
| 150 | 16x16 | [png](icons/AboutBox_ImageList1/png/150.png) | [bmp](icons/AboutBox_ImageList1/bmp/150.bmp) | 2 | Add a new item using the default item template |
| 151 | 16x16 | [png](icons/AboutBox_ImageList1/png/151.png) | [bmp](icons/AboutBox_ImageList1/bmp/151.bmp) | 9 | Use the selected text to create a new task on the reading list |
| 152 | 16x16 | [png](icons/AboutBox_ImageList1/png/152.png) | [bmp](icons/AboutBox_ImageList1/bmp/152.bmp) | — |  |
| 153 | 16x16 | [png](icons/AboutBox_ImageList1/png/153.png) | [bmp](icons/AboutBox_ImageList1/bmp/153.bmp) | 4 | Create a new folder (i.e. a topic without a template) |
| 154 | 16x16 | [png](icons/AboutBox_ImageList1/png/154.png) | [bmp](icons/AboutBox_ImageList1/bmp/154.bmp) | — |  |
| 155 | 16x16 | [png](icons/AboutBox_ImageList1/png/155.png) | [bmp](icons/AboutBox_ImageList1/bmp/155.bmp) | — |  |
| 156 | 16x16 | [png](icons/AboutBox_ImageList1/png/156.png) | [bmp](icons/AboutBox_ImageList1/bmp/156.bmp) | 7 | Various options related to learning, data access, appending items, etc. |
| 157 | 16x16 | [png](icons/AboutBox_ImageList1/png/157.png) | [bmp](icons/AboutBox_ImageList1/bmp/157.bmp) | — |  |
| 158 | 16x16 | [png](icons/AboutBox_ImageList1/png/158.png) | [bmp](icons/AboutBox_ImageList1/bmp/158.bmp) | — |  |
| 159 | 16x16 | [png](icons/AboutBox_ImageList1/png/159.png) | [bmp](icons/AboutBox_ImageList1/bmp/159.bmp) | 3 | Respond to the selected fragment via an FAQ dialog |
| 160 | 16x16 | [png](icons/AboutBox_ImageList1/png/160.png) | [bmp](icons/AboutBox_ImageList1/bmp/160.bmp) | 3 | Highlight the selected text |
| 161 | 16x16 | [png](icons/AboutBox_ImageList1/png/161.png) | [bmp](icons/AboutBox_ImageList1/bmp/161.bmp) | 1 | Choose highlighter font style or RTF highlight font |
| 162 | 16x16 | [png](icons/AboutBox_ImageList1/png/162.png) | [bmp](icons/AboutBox_ImageList1/bmp/162.bmp) | 3 | Ignore the selected text in further reading (Shift+Ctrl+I) |
| 163 | 16x16 | [png](icons/AboutBox_ImageList1/png/163.png) | [bmp](icons/AboutBox_ImageList1/bmp/163.bmp) | 2 | Delete the read-point (Shift+Ctrl+F7) |
| 164 | 16x16 | [png](icons/AboutBox_ImageList1/png/164.png) | [bmp](icons/AboutBox_ImageList1/bmp/164.bmp) | 2 | Go to the point in the text marked as read-point |
| 165 | 16x16 | [png](icons/AboutBox_ImageList1/png/165.png) | [bmp](icons/AboutBox_ImageList1/bmp/165.bmp) | 2 | Mark the last reading point in a reading list component |
| 166 | 16x16 | [png](icons/AboutBox_ImageList1/png/166.png) | [bmp](icons/AboutBox_ImageList1/bmp/166.bmp) | 3 | Change the look of an element by using a template |
| 167 | 16x16 | [png](icons/AboutBox_ImageList1/png/167.png) | [bmp](icons/AboutBox_ImageList1/bmp/167.bmp) | 2 | Restore the original looks of the element by disconnecting the template |
| 168 | 16x16 | [png](icons/AboutBox_ImageList1/png/168.png) | [bmp](icons/AboutBox_ImageList1/bmp/168.bmp) | 2 | Permanently change the look of the element to that of a template |
| 169 | 16x16 | [png](icons/AboutBox_ImageList1/png/169.png) | [bmp](icons/AboutBox_ImageList1/bmp/169.bmp) | 2 | Save current element as a template in the template registry |
| 170 | 16x16 | [png](icons/AboutBox_ImageList1/png/170.png) | [bmp](icons/AboutBox_ImageList1/bmp/170.bmp) | 3 | Save the looks of the element as the default template in the current concept group |
| 171 | 16x16 | [png](icons/AboutBox_ImageList1/png/171.png) | [bmp](icons/AboutBox_ImageList1/bmp/171.bmp) | 1 | Move four panels back |
| 172 | 16x16 | [png](icons/AboutBox_ImageList1/png/172.png) | [bmp](icons/AboutBox_ImageList1/bmp/172.bmp) | 1 | Move four panels forward |
| 173 | 16x16 | [png](icons/AboutBox_ImageList1/png/173.png) | [bmp](icons/AboutBox_ImageList1/bmp/173.bmp) | 2 | Reset the selection (i.e. set Start and End to enclose the entire file) |
| 174 | 16x16 | [png](icons/AboutBox_ImageList1/png/174.png) | [bmp](icons/AboutBox_ImageList1/bmp/174.bmp) | 5 | Begin the selected activity (and set the alarm to alert before the activity's end) |
| 175 | 16x16 | [png](icons/AboutBox_ImageList1/png/175.png) | [bmp](icons/AboutBox_ImageList1/bmp/175.bmp) | 2 | Add elements scheduled in the future to the outstanding queue (without rescheduling) |
| 176 | 16x16 | [png](icons/AboutBox_ImageList1/png/176.png) | [bmp](icons/AboutBox_ImageList1/bmp/176.bmp) | 4 | Show a window with the list of ancestors of the current element (Ctrl+Shift+X) |
| 177 | 16x16 | [png](icons/AboutBox_ImageList1/png/177.png) | [bmp](icons/AboutBox_ImageList1/bmp/177.bmp) | 2 | Display total time spent on individual activities (in a day, month or year) |
| 178 | 16x16 | [png](icons/AboutBox_ImageList1/png/178.png) | [bmp](icons/AboutBox_ImageList1/bmp/178.bmp) | — |  |
| 179 | 16x16 | [png](icons/AboutBox_ImageList1/png/179.png) | [bmp](icons/AboutBox_ImageList1/bmp/179.bmp) | 5 | Inspect the optimization graphs of the SuperMemo algorithm |
| 180 | 16x16 | [png](icons/AboutBox_ImageList1/png/180.png) | [bmp](icons/AboutBox_ImageList1/bmp/180.bmp) | 2 | Build list of favorite collections for fast opening |
| 181 | 16x16 | [png](icons/AboutBox_ImageList1/png/181.png) | [bmp](icons/AboutBox_ImageList1/bmp/181.bmp) | 1 | Copy collection files |
| 182 | 16x16 | [png](icons/AboutBox_ImageList1/png/182.png) | [bmp](icons/AboutBox_ImageList1/bmp/182.bmp) | 7 | Remove from the list all tabs that are duplicates of articles in the collection (or import duplicates) |
| 183 | 16x16 | [png](icons/AboutBox_ImageList1/png/183.png) | [bmp](icons/AboutBox_ImageList1/bmp/183.bmp) | 1 | Add the currently opened collection material to another collection |
| 184 | 16x16 | [png](icons/AboutBox_ImageList1/png/184.png) | [bmp](icons/AboutBox_ImageList1/bmp/184.bmp) | 2 | Insert a new element in the selected place |
| 185 | 16x16 | [png](icons/AboutBox_ImageList1/png/185.png) | [bmp](icons/AboutBox_ImageList1/bmp/185.bmp) | 4 | Split the article in portions demarcated by splitmarks |
| 186 | 16x16 | [png](icons/AboutBox_ImageList1/png/186.png) | [bmp](icons/AboutBox_ImageList1/bmp/186.bmp) | 6 | Open a browser with all elements that use any of the members of the entire registry |
| 187 | 16x16 | [png](icons/AboutBox_ImageList1/png/187.png) | [bmp](icons/AboutBox_ImageList1/bmp/187.bmp) | 4 | Search the web for learning materials (Ctrl+F3) |
| 188 | 16x16 | [png](icons/AboutBox_ImageList1/png/188.png) | [bmp](icons/AboutBox_ImageList1/bmp/188.bmp) | 3 | Delete texts before the cursor (e.g. after processing it)(Alt+\) |
| 189 | 16x16 | [png](icons/AboutBox_ImageList1/png/189.png) | [bmp](icons/AboutBox_ImageList1/bmp/189.bmp) | 1 | Play the video in the whole area of the component (maximize) |
| 190 | 16x16 | [png](icons/AboutBox_ImageList1/png/190.png) | [bmp](icons/AboutBox_ImageList1/bmp/190.bmp) | 3 | Check for import all tabs that contain Wikipedia articles |
| 191 | 16x16 | [png](icons/AboutBox_ImageList1/png/191.png) | [bmp](icons/AboutBox_ImageList1/bmp/191.bmp) | 3 | Check for import all tabs that display YouTube videos |
| 192 | 16x16 | [png](icons/AboutBox_ImageList1/png/192.png) | [bmp](icons/AboutBox_ImageList1/bmp/192.bmp) | 2 | Create a cloze deletion and schedule it for repetition on a given day (Alt+Shift+Z) |
| 193 | 16x16 | [png](icons/AboutBox_ImageList1/png/193.png) | [bmp](icons/AboutBox_ImageList1/bmp/193.bmp) | 2 | Extract selection and schedule it for repetition on a selected day |
| 194 | 16x16 | [png](icons/AboutBox_ImageList1/png/194.png) | [bmp](icons/AboutBox_ImageList1/bmp/194.bmp) | 5 | Set the hook of the concept group on the selected branch (new elements will now be added here) |
| 195 | 16x16 | [png](icons/AboutBox_ImageList1/png/195.png) | [bmp](icons/AboutBox_ImageList1/bmp/195.bmp) | 4 | Import pictures opened in pages in Internet Explorer |
| 196 | 16x16 | [png](icons/AboutBox_ImageList1/png/196.png) | [bmp](icons/AboutBox_ImageList1/bmp/196.bmp) | — |  |
| 197 | 16x16 | [png](icons/AboutBox_ImageList1/png/197.png) | [bmp](icons/AboutBox_ImageList1/bmp/197.bmp) | 3 | Delete texts after the cursor (e.g. footnotes, adverts, etc.)(Alt+.) |
| 198 | 16x16 | [png](icons/AboutBox_ImageList1/png/198.png) | [bmp](icons/AboutBox_ImageList1/bmp/198.bmp) | 2 | Import mail from MS Outlook, Windows Mail, Windows Live Mail, etc. |
| 199 | 16x16 | [png](icons/AboutBox_ImageList1/png/199.png) | [bmp](icons/AboutBox_ImageList1/bmp/199.bmp) | 2 | Decrease element priority in the learning process |
| 200 | 16x16 | [png](icons/AboutBox_ImageList1/png/200.png) | [bmp](icons/AboutBox_ImageList1/bmp/200.bmp) | 2 | Increase element priority in the learning process |
| 201 | 16x16 | [png](icons/AboutBox_ImageList1/png/201.png) | [bmp](icons/AboutBox_ImageList1/bmp/201.bmp) | 2 | Change the case of the selected text to lower |
| 202 | 16x16 | [png](icons/AboutBox_ImageList1/png/202.png) | [bmp](icons/AboutBox_ImageList1/bmp/202.bmp) | 2 | Change the case of the selected text to capitalized |
| 203 | 16x16 | [png](icons/AboutBox_ImageList1/png/203.png) | [bmp](icons/AboutBox_ImageList1/bmp/203.bmp) | 2 | Change the case of the selected text to upper |
| 204 | 16x16 | [png](icons/AboutBox_ImageList1/png/204.png) | [bmp](icons/AboutBox_ImageList1/bmp/204.bmp) | 1 | Stretch the picture to fill the entire image component area |
| 205 | 16x16 | [png](icons/AboutBox_ImageList1/png/205.png) | [bmp](icons/AboutBox_ImageList1/bmp/205.bmp) | 1 | Display picture in its original size |
| 206 | 16x16 | [png](icons/AboutBox_ImageList1/png/206.png) | [bmp](icons/AboutBox_ImageList1/bmp/206.bmp) | 1 | Stretch the picture proportionally to maximum size possible |
| 207 | 16x16 | [png](icons/AboutBox_ImageList1/png/207.png) | [bmp](icons/AboutBox_ImageList1/bmp/207.bmp) | 2 | Chart your sleep and repetitions to better understand your memory |
| 208 | 16x16 | [png](icons/AboutBox_ImageList1/png/208.png) | [bmp](icons/AboutBox_ImageList1/bmp/208.bmp) | — |  |
| 209 | 16x16 | [png](icons/AboutBox_ImageList1/png/209.png) | [bmp](icons/AboutBox_ImageList1/bmp/209.bmp) | 8 | Choose default concept group for adding new elements |
| 210 | 16x16 | [png](icons/AboutBox_ImageList1/png/210.png) | [bmp](icons/AboutBox_ImageList1/bmp/210.bmp) | — |  |
| 211 | 16x16 | [png](icons/AboutBox_ImageList1/png/211.png) | [bmp](icons/AboutBox_ImageList1/bmp/211.bmp) | — |  |
| 212 | 16x16 | [png](icons/AboutBox_ImageList1/png/212.png) | [bmp](icons/AboutBox_ImageList1/bmp/212.bmp) | 3 | Link the current element with any concept from the concept registry |
| 213 | 16x16 | [png](icons/AboutBox_ImageList1/png/213.png) | [bmp](icons/AboutBox_ImageList1/bmp/213.bmp) | 5 | Begin neural review using the contents of the browser as the starting point |
| 214 | 16x16 | [png](icons/AboutBox_ImageList1/png/214.png) | [bmp](icons/AboutBox_ImageList1/bmp/214.bmp) | 2 | Display memory graphs in 4D |
| 215 | 16x16 | [png](icons/AboutBox_ImageList1/png/215.png) | [bmp](icons/AboutBox_ImageList1/bmp/215.bmp) | — |  |
| 216 | 16x16 | [png](icons/AboutBox_ImageList1/png/216.png) | [bmp](icons/AboutBox_ImageList1/bmp/216.bmp) | — |  |
| 217 | 16x16 | [png](icons/AboutBox_ImageList1/png/217.png) | [bmp](icons/AboutBox_ImageList1/bmp/217.bmp) | — |  |
| 218 | 16x16 | [png](icons/AboutBox_ImageList1/png/218.png) | [bmp](icons/AboutBox_ImageList1/bmp/218.bmp) | — |  |
| 219 | 16x16 | [png](icons/AboutBox_ImageList1/png/219.png) | [bmp](icons/AboutBox_ImageList1/bmp/219.bmp) | 1 | Split the currently selected activity in two |
| 220 | 16x16 | [png](icons/AboutBox_ImageList1/png/220.png) | [bmp](icons/AboutBox_ImageList1/bmp/220.bmp) | — |  |
| 221 | 16x16 | [png](icons/AboutBox_ImageList1/png/221.png) | [bmp](icons/AboutBox_ImageList1/bmp/221.bmp) | 1 | Set the root of the concept group on the selected branch |
| 222 | 16x16 | [png](icons/AboutBox_ImageList1/png/222.png) | [bmp](icons/AboutBox_ImageList1/bmp/222.bmp) | 7 | Link current element to another element using link registry |
| 223 | 16x16 | [png](icons/AboutBox_ImageList1/png/223.png) | [bmp](icons/AboutBox_ImageList1/bmp/223.bmp) | 1 | Browse all elements that cause most problems in the learning process |
| 224 | 16x16 | [png](icons/AboutBox_ImageList1/png/224.png) | [bmp](icons/AboutBox_ImageList1/bmp/224.bmp) | — |  |
| 225 | 16x16 | [png](icons/AboutBox_ImageList1/png/225.png) | [bmp](icons/AboutBox_ImageList1/bmp/225.bmp) | 1 | ZoomIn |
| 226 | 16x16 | [png](icons/AboutBox_ImageList1/png/226.png) | [bmp](icons/AboutBox_ImageList1/bmp/226.bmp) | 1 | ZoomOut |
| 227 | 16x16 | [png](icons/AboutBox_ImageList1/png/227.png) | [bmp](icons/AboutBox_ImageList1/bmp/227.bmp) | — |  |
| 228 | 16x16 | [png](icons/AboutBox_ImageList1/png/228.png) | [bmp](icons/AboutBox_ImageList1/bmp/228.bmp) | — |  |
| 229 | 16x16 | [png](icons/AboutBox_ImageList1/png/229.png) | [bmp](icons/AboutBox_ImageList1/bmp/229.bmp) | 1 | Turn on or off program hints (same as double-click on the status bar) |
| 230 | 16x16 | [png](icons/AboutBox_ImageList1/png/230.png) | [bmp](icons/AboutBox_ImageList1/bmp/230.bmp) | — |  |
| 231 | 16x16 | [png](icons/AboutBox_ImageList1/png/231.png) | [bmp](icons/AboutBox_ImageList1/bmp/231.bmp) | 3 | Set the concept as the default concept in the collection |
| 232 | 16x16 | [png](icons/AboutBox_ImageList1/png/232.png) | [bmp](icons/AboutBox_ImageList1/bmp/232.bmp) | 4 | Smooth up the graph by averaging neighboring entries |
| 233 | 16x16 | [png](icons/AboutBox_ImageList1/png/233.png) | [bmp](icons/AboutBox_ImageList1/bmp/233.bmp) | — |  |
| 234 | 16x16 | [png](icons/AboutBox_ImageList1/png/234.png) | [bmp](icons/AboutBox_ImageList1/bmp/234.bmp) | — |  |
| 235 | 16x16 | [png](icons/AboutBox_ImageList1/png/235.png) | [bmp](icons/AboutBox_ImageList1/bmp/235.bmp) | — |  |
| 236 | 16x16 | [png](icons/AboutBox_ImageList1/png/236.png) | [bmp](icons/AboutBox_ImageList1/bmp/236.bmp) | — |  |
| 237 | 16x16 | [png](icons/AboutBox_ImageList1/png/237.png) | [bmp](icons/AboutBox_ImageList1/bmp/237.bmp) | — |  |
| 238 | 16x16 | [png](icons/AboutBox_ImageList1/png/238.png) | [bmp](icons/AboutBox_ImageList1/bmp/238.bmp) | — |  |
| 239 | 16x16 | [png](icons/AboutBox_ImageList1/png/239.png) | [bmp](icons/AboutBox_ImageList1/bmp/239.bmp) | — |  |
| 240 | 16x16 | [png](icons/AboutBox_ImageList1/png/240.png) | [bmp](icons/AboutBox_ImageList1/bmp/240.bmp) | — |  |
| 241 | 16x16 | [png](icons/AboutBox_ImageList1/png/241.png) | [bmp](icons/AboutBox_ImageList1/bmp/241.bmp) | 1 | Download the original of the page |
| 242 | 16x16 | [png](icons/AboutBox_ImageList1/png/242.png) | [bmp](icons/AboutBox_ImageList1/bmp/242.bmp) | — |  |
| 243 | 16x16 | [png](icons/AboutBox_ImageList1/png/243.png) | [bmp](icons/AboutBox_ImageList1/bmp/243.bmp) | — |  |
| 244 | 16x16 | [png](icons/AboutBox_ImageList1/png/244.png) | [bmp](icons/AboutBox_ImageList1/bmp/244.bmp) | — |  |
| 245 | 16x16 | [png](icons/AboutBox_ImageList1/png/245.png) | [bmp](icons/AboutBox_ImageList1/bmp/245.bmp) | — |  |
| 246 | 16x16 | [png](icons/AboutBox_ImageList1/png/246.png) | [bmp](icons/AboutBox_ImageList1/bmp/246.bmp) | 2 | Set the import mode to Link in selected tabs |
| 247 | 16x16 | [png](icons/AboutBox_ImageList1/png/247.png) | [bmp](icons/AboutBox_ImageList1/bmp/247.bmp) | — |  |
| 248 | 16x16 | [png](icons/AboutBox_ImageList1/png/248.png) | [bmp](icons/AboutBox_ImageList1/bmp/248.bmp) | — |  |

## 7. 说明与已知情况

- **PE 资源路径**：`sm19.exe` 的 PE 资源里只有 `MAINICON`（1 个 `GROUP_ICON` + 4 个 `ICON`，即窗口图标）、84 个独立 `BITMAP`、21 个光标等，**都不含工具栏 ImageList**。工具栏图标只存在于 DFM 的 `TImageList.Bitmap` 中，故采用 DFM 路径提取（这是正确来源）。
- **越界 ImageIndex**：DFM 中有 3 个**隐藏**（`Visible = False`）的调试按钮（`ComputePasswordBtn`、`Test`、`Profiler`，位于 023 元素窗体）引用了 ImageIndex 333–335，超出 249 范围。它们在原版中也不显示图标（或运行时动态填充），对可见工具栏无影响；所有**可见**图标按钮的 ImageIndex 均落在 0–248 内，已全部提取。
- **未改动 `.pas`**：按要求，本次仅提取图标并建立 ImageIndex 对应关系，未修改 `uAboutBox.pas` / `uElWind.pas` 等源码。

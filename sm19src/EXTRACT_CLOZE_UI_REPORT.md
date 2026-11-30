# Extract / Cloze 接到界面按钮：实现与验收报告

任务：让 `uElWind` 的 `ExtractButton` / `ClozeButton` 真的能用——用户选中正文后点击按钮，
调用 `smextract.ExtractElement` / `smcloze.ClozeElement`，刷新界面并落盘。

- 改动文件：`units/uElWind.pas`（+928 / -4）、`sm19.lpr`（启动钩子）
- 新增探针：`tools/probe_sel.pas` + `tools/probe_sel.txt`（IPRO 选区 API 的实测结论）
- 截图：`shots/ui_extract_after.png`、`shots/ui_cloze_after.png`、`shots/orig_*.png`
- **没有改** `units/` 下其它单元、任何 `.lfm`、也没有碰 `C:\supermemo\systems\` 的原始集合

---

## 1. TIpHtmlPanel 的选区 API（确定结论）

### 1.1 public 面根本没有字符级选区

`iphtml.pas` 里 `TIpHtmlCustomPanel` 的 public 成员只有：

| 成员 | 说明 |
|---|---|
| `HaveSelection: Boolean` | 有选区？**不可靠**，见 1.4 |
| `SelectAll` / `DeselectAll` | 全选 / 取消 |
| `CopyToClipboard` | 把选中文本放进剪贴板 |
| `AllowTextSelect: Boolean` | 是否允许鼠标拖选 |
| `MasterFrame: TIpHtmlFrame` | 内部框架（它自己的成员几乎全是 protected） |

**没有** `SelStart` / `SelLength` / `SelText` / `GetSelText`（全库 grep 无此属性）。

### 1.2 真正的选区状态全在 protected / 内部

```
TIpHtmlCustomPanel.FMasterFrame          -> TIpHtmlFrame
TIpHtmlFrame.HyperPanel                  -> TIpHtmlInternalPanel
TIpHtmlInternalPanel.SelStart / SelEnd : TPoint        <-- 选区两端（页面坐标）
TIpHtmlInternalPanel.MouseDown/MouseMove/MouseUp        <-- 真实拖选路径
TIpHtml.FStartSel / FEndSel : TPoint                    <-- 同上，文档侧
TIpHtml.SetSelection(Point, Point)                      <-- 程序化设选区
TIpHtml.RectList : TFPList                              <-- 只有视口内被绘制的元素
TIpHtmlNode.AppendSelection(var S; var Completed)        <-- 取选中文本（不走剪贴板）
TIpHtmlNodeBlock.Layouter.FElementQueue : TFPList        <-- 每个块的词队列（整篇）
TIpHtmlElement.AnsiWord / IsSelected / WordRect2        <-- 词、是否选中、页面矩形
```

Pascal 的 `protected` 对本单元的后代类可见，所以用「**只加方法、不加字段**」的 cracker
子类读它们：字段布局与 vtable 不变，硬转换安全，**不改 IPRO 源码**（`uElWind.pas`
implementation 段里的 `TIpPanelAccess` / `TIpFrameAccess` / `TIpDocAccess` /
`TIpInternalPanelAccess` / `TIpBlockAccess` / `TIpLayouterAccess` / `TIpNodeAccess`）。

### 1.3 坐标语义 = 页面坐标（文档像素），不是客户区

`TIpHtmlInternalPanel.MouseDown` 的源码：

```pascal
SelStart := Point(X + ViewLeft, Y + ViewTop);   // iphtml.pas 5349
```

探针实测（`tools/probe_sel.txt`，scroll 原点时两者相同，但加了 ViewLeft/ViewTop 才是页面坐标）：

```
[mouse] page 9,16 -> client 9,16 ; page 139,16 -> client 139,16
[mouse] ViewLeft=0 ViewTop=0
[mouse] ip.SelStart=(9,16) ip.SelEnd=(139,16)   d.FStartSel=(9,16) d.FEndSel=(139,16)
[mouse] 选中文本 = "AAA<SP>first<SP>paragraph"
```

程序化设选区用 `TIpHtml.SetSelection(pagePoint1, pagePoint2)`；页面坐标 → 客户区用
`TIpHtml.PagePtToScreen`（public）。`PtInRect` 语义是 `[Left,Right) x [Top,Bottom)`，
取词矩形的**内部点**（`Left+1`、`(Top+Bottom) div 2`）才不会漏。

### 1.4 两个必须记住的坑（实测）

1. **`panel.HaveSelection` 在 `DeselectAll` 之后仍然是 True**
   `HaveSelection := FAllSelected or ((FEndSel.x > 0) or (FEndSel.y > 0))`，
   而 `TIpHtml.DeselectAll` 只把 `FStartSel.x`/`FEndSel.x` 置 -1，`y` 不动 →
   探针里 `[deselect] panel.HaveSelection=True FStartSel=(-1,16)`。
   **判断「有没有选中」只能数 `TIpHtmlElement.IsSelected` 的词**。

2. **`RectList` 只是视口窗口，不是整篇**
   探针里 40 段正文 = 280 个词元素，`RectList` 只有 70 个（只装当前视口内被绘制的）。
   整篇词流必须走节点树：每个 `TIpHtmlNodeBlock` 的 `Layouter.FElementQueue`，
   按 `ChildCount/ChildNode[i]` 递归就是文档顺序（探针里 280 个，顺序正确）。

### 1.5 IPRO 不认 `<style>` 里的 class 选择器（实测）

探针输出（`tools/probe_sel.txt` → `CASE: <style> class selector support`）：

```
   word "marked" FontColor=clBlack BgColor=clNone          <-- .zz{...} 完全不生效
  --- inline style 变体 ---
   word "inline1" FontColor=clBlue  BgColor=clYellow       <-- style="..." 生效
   word "inline2" FontColor=clBlack BgColor=clLime
   word "inline4" FontColor=clRed   BgColor=clNone
```

业务层写进正文的是 `<SPAN class=extract>` / `class=cloze` / `class=clozed`（class 值不带引号），
所以**显示层**（`BodyToHtml` → `DisplayMarkup`）把 class 换成内联样式再喂给 IPRO。
落盘数据一个字节都不动。

---

## 2. 偏移换算

`smextract`/`smcloze` 要的是「**去掉标签后的原始正文**的 UTF-8 **码点**偏移」
（`StartOffset..EndOffset`，0-based，End 不含；`Smextract.pas` 文件头 + `VisibleLength`/`SliceChars`
实现）。IPRO 词流是同一份正文的另一种投影：

| | IPRO 词流 | smextract 偏移域 |
|---|---|---|
| 切分 | 按空格切（空白本身也是 `etWord`，行尾空白会**挂在词尾**） | 不分词 |
| 实体 | `&amp;` → `&`（已解码） | 原样 5 个可见字符 |
| 换行 | `<br>`/段尾 → `etHardLF`（不进词流） | `\r\n` 两个可见字符 |
| 标签 | 不产生词 | 标签内字符不计数 |

`TElWind.MapWordsToPlain` 的做法：

1. 把 `StripTags(FCurrentBody)` 编成 `Norm`（**实体解码后的视图**）+ 两个平行数组
   `NormSrc[]`（该字符在原文里的起始字节）、`NormEnd[]`（该字符在原文里的结束字节）；
2. 在 `Norm` 里按文档顺序**贪心匹配**词流的第 0..last 个词（词先 `Trim`，去掉挂尾空白）；
   匹配要求**词边界**（前后是空白或首尾），否则 `Para1` 会错配到 `Para10`；
   严格匹配失败再放宽一次（软连字符之类的边界）；
3. 命中后把原文字节位置换成「可见码点数」：`VisibleCharsBefore(Body, byteOff)`，
   跳过 `<...>` 的算法与 `smextract.TagEnd` 同口径（扫到第一个 `>`）。

> 踩过的坑：`NormSrc/NormEnd` 存的是 **1-based 字符串下标**，而字节偏移是 **0-based**，
> 第一版忘了 `-1`，结果 Extract 拿到 `[22,42)`（应为 `[21,41)`），落盘标记错位一格。
> 修正后与 `smextract.pas` 文件头写的例子完全一致。

---

## 3. 改了哪些地方

### `units/uElWind.pas`

| 位置 | 内容 |
|---|---|
| `uses` | 加 `iphtmltypes, smextract, smcloze` |
| 类型区 | `TSMWordInfo / TSMWordInfos / TSMInts`，常量 `SM_CLOZE_MAX_CHARS = 50` |
| 私有字段 | `FCurrentBody: string`（当前元素正文原文 = 偏移基准；放在字段块末尾） |
| 私有方法 | `PanelDoc / PanelInternalPanel / CollectWords / MapWordsToPlain / SelectedSpan / SelectionToOffsets / RefreshAfterEdit / LogSel` |
| public 方法 | `SelectWordRange(AFrom, ATo)`（自动化钩子，走真实鼠标路径）、`CurrentBodyText`、`BodyWordCount`、`CurrentSelection` |
| implementation 类型 | 7 个 IPRO cracker 子类（见 1.2） |
| 单元级函数 | `TagEndAt`、`VisibleCharsBefore`、`IsBlankByte`、`DecodeHtmlEntity`、`FindWordStrict/Loose`、`ClassAttrOf`、`DisplayMarkup`、`NewlinesToBrOutsideTags` |
| `BodyToHtml` | 末尾接 `DisplayMarkup`；带内联标签的分支先 `NewlinesToBrOutsideTags`（否则段落被并成一行） |
| `ShowElement` | 记录 `FCurrentBody := body` |
| `ExtractButtonClick` | 真实现：取选区 → `ExtractElement` → `RefreshAfterEdit` → 保留 `DispatchAction` |
| `ClozeButtonClick` | 真实现：取选区 → 校验「一个词 / ≤50 字」 → `ClozeElement` → `RefreshAfterEdit` → 保留 `DispatchAction` |

`RefreshAfterEdit` 重新 `Elements/Contents/FlattenTree` 再 `ShowElement(父槽位)`
（`TSMCollection` 的读取每次都读盘，没有缓存要失效；业务函数自己做了两阶段落盘）。

### `sm19.lpr`

```pascal
--open=<collection> [--slot=N] [--select=FROM,TO] [--click=home|parent|prev|next|last|extract|cloze]
```

- `ClickNavButton` 增加 `extract` / `cloze` → `ExtractButton.Click` / `ClozeButton.Click`（真 OnClick）
- `ApplySelect`：`--select=FROM,TO` 选第 FROM..TO 个非空白词，内部走
  `TElWind.SelectWordRange` → `TIpHtmlInternalPanel.MouseDown/MouseMove/MouseUp`
  （真实鼠标路径，顺带验证鼠标选区这条链）

---

## 4. 验证

### 4.1 编译

```
C:\lazarus\lazbuild.exe sm19.lpi   ->  (9015) Linking ...\sm19.exe   只有 1 个无害 warning
```

### 4.2 自动化跑（本目录 `sm19.exe` + `tools\shot.ps1` 抓窗口）

**Extract**（副本来自 `C:\supermemo\systems\EXTEST_base` → `work\UIEXTRACT_3`）：

```
sm19.exe --open=work\UIEXTRACT_3 --slot=2 --select=3,5 --click=extract
```
```
[sel] SelectWordRange 3..5 page( 9,36 -> 158,36 ) client( 9,36 -> 158,36 )
[sel] Extract: slot=2 sel=[21,41) words=3 text="BBB second paragraph"
[sel] Extract OK: new slot=3 title="BBB second paragraph" parentBody=7
[sel] refresh elements=3 contents=3 order=3 slot=2
```

`[21,41)` 与 `smextract.pas` 文件头写的期望例子逐字一致。
截图 `shots/ui_extract_after.png`：父元素正文三行，中间一行 **蓝色 extract 标记**。

**Cloze**（副本 `C:\sm19work\UICLOZE_1`）：

```
sm19.exe --open=C:\sm19work\UICLOZE_1 --slot=2 --select=4,4 --click=cloze
```
```
[sel] SelectWordRange 4..4 page( 40,36 -> 85,36 )
[sel] Cloze: slot=2 sel=[25,31) word="second"
[sel] Cloze OK: new slot=3 title="AAA first paragraph BBB [.] paragraph CCC third paragraph" parentBody=9
```

截图 `shots/ui_cloze_after.png`：正文里 `[...]` 是**黄色挖空块**。

落盘内容（`elements\*.HTM`）：

```
extract 2.HTM: AAA first paragraph</P>\r\n<P><SPAN class=extract>BBB second paragraph</SPAN></P>\r\n<P>CCC third paragraph
cloze   2.HTM: AAA first paragraph</P>\r\n<P>BBB <SPAN class=cloze>[...]</SPAN> paragraph</P>\r\n<P>CCC third paragraph
cloze   3.HTM: AAA first paragraph</P>\r\n<P>BBB <SPAN class=clozed>second</SPAN> paragraph</P>\r\n<P>CCC third paragraph
```

`info\contents.dat`（37 字节/行）：父行 `first/last child = 3`、子行 `flags=0, parent=2`；
`ElementInfo.dat` 子槽位记录已写入（elementType/TitleId/ComponPos 都对）。

### 4.3 原版验收（`C:\supermemo\sm19.exe <副本>`）

> 原版只能用 **ASCII 路径**的副本打开（`F:\Projects\逆向\...` 打不开，进程起来没窗口）；
> 启动时会弹一个 `TMsgDialog`「Question / This collection contains old statistics…」，
> 它的按钮是 TToolBar 里画出来的，得用鼠标点第一个（Yes）才继续。

**Extract**（副本 `C:\sm19work\UIX`）：原版 Contents 树

```
EXTEST
└ AAA first paragraph BBB second paragraph CCC third paragraph (1)
  └ BBB second paragraph            <-- 界面 Extract 造出来的子元素
```

点开子元素，原版元素窗口标题 = `BBB second paragraph`，正文三行且中间一行**蓝色高亮**
（原版自己的 extract 样式）→ `shots/orig_E_keyadd.png`、`shots/orig_extract_opened.png`。

**Cloze**（副本 `C:\sm19work\UICLOZE_1`）：原版 Contents 树

```
EXTEST
└ AAA first paragraph BBB second paragraph CCC third paragraph (1)
  └ AAA first paragraph BBB [.] paragraph CCC third paragraph     <-- Item
```

点开 Item：问题区 `BBB [...] paragraph` 的 `[...]` 是**黄色块**，答案区 `BBB second paragraph`
里 `second` 是**红色**（`clozed`）→ `shots/orig_cloze_tree2.png`、`shots/orig_cloze_child.png`。

两套都通过，原版能看见新元素、标记形态正确。

### 4.4 回归

`--open=...EXTEST_base --slot=2 --click=next` 等原有导航按钮照旧工作
（`shots/regress_nav_next.png`，日志里 `nav next ... FAILED kind=tree_end` 是这套集合本来
就在树尾，和改动前一致）。

---

## 5. 遇到的问题

1. **IPRO 没有字符级选区 API**：只能靠 cracker 子类读 protected 状态。这是「必须探明」的核心。
   结论已用 `tools/probe_sel.pas` 逐条实证（`tools/probe_sel.txt`）。
2. **`panel.HaveSelection` 不可靠**（DeselectAll 后仍 True）：改用 `IsSelected` 词数判定。
3. **`RectList` 只是视口窗口**：整篇词流改走块树 `Layouter.FElementQueue`。
4. **IPRO 忽略 `<style>` 的 class 选择器**：marker 上色只能在显示层把 class 换内联 style。
5. **带内联标签的正文里 CR/LF 被当空白**：`<SPAN class=extract>` 一出现，段落全并成一行 →
   加 `NewlinesToBrOutsideTags`（只在标签外把换行换成 `<br>`）。
6. **1-based / 0-based 差一格**：第一版 Extract 落下 `[22,42)`，靠日志里的
   `sel=[21,41)` 期望值抓出来。
7. **原版进程/路径**：`C:\supermemo\sm19.exe` 打开非 ASCII 路径的副本会静默失败；
   原版启动的「Question」模态框没有 TButton 子窗口，只能点 TToolBar 里的第一个按钮。
8. **虚警已澄清**：中途我用 `C:\sm19work\UIEXTRACT_3`（一份**没跑过 Extract** 的新副本）
   去做原版验收，看到子元素显示 `.. (deleted) ..`，一度怀疑 `smextract` 没写
   `ElementInfo`/没清 flags。复核真实产物（`work\UIEXTRACT_3`）后确认数据完全正确：
   `flags=0`、`ElementInfo` 已写、父行 first/last child = 3。**`smextract` 没有这个问题。**
9. **类声明里字段必须在方法之前**（FPC 报 `Fields cannot appear after a method`）：
   `FCurrentBody` 放在字段块末尾（私有字段不参与 `.lfm` 流式化，安全）。

---

## 6. 复现命令

```powershell
# 复制一份干净集合（ASCII 路径，原版验收用）
Copy-Item -Recurse C:\supermemo\systems\EXTEST_base C:\sm19work\UITEST

# Extract：选第 3..5 个词（BBB second paragraph）后点 Extract 按钮
sm19.exe --open=C:\sm19work\UITEST --slot=2 --select=3,5 --click=extract

# Cloze：选第 4 个词（second）后点 Cloze 按钮
sm19.exe --open=C:\sm19work\UITEST --slot=2 --select=4,4 --click=cloze

# 原版验收
C:\supermemo\sm19.exe C:\sm19work\UITEST
```

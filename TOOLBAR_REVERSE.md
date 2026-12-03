# SuperMemo 19 工具栏按钮逆向报告（TOOLBAR_REVERSE）

> 目标：反推原版 `sm19.exe` 工具栏按钮的创建逻辑，拿到按钮集 / 顺序 / 属性 / 显示条件，并与我们的 `.lfm` 对照。
> 日期：2026-12-03
> 结论先行：**任务前提「按钮是代码动态创建的、不在 DFM 里」不成立。按钮全部在 DFM 二进制里，可直接完整提取，无需用 Ghidra 反推创建代码。**

---

## 0. 结论（TL;DR）

1. **按钮在 DFM 里，不在代码里。** 原版 `TElWind` 的 DFM（`TPF0` 块）里完整定义了两个工具栏 `NavBar`（导航栏，33 个子控件）和 `LearnBar`（学习栏，30 个子控件），包括每个 `TToolButton` 的 `Caption / Hint / ImageIndex / OnClick / Style / Visible`。任务列出的全部按钮名（PickCollection…DefaultConceptBtn 等）都在其中。
2. **之前「TElWind 只有 2 个子控件（ScrollBox1、PaintBox1）」是解析 bug。** 旧解析只递归到 `ScrollBox1→PaintBox1` 就停了，漏掉了同级的 `CreditPanel`、`NavBar`（及其 33 个子控件）、`LearnPanel/LearnBar`（及其 30 个子控件）。用能递归子树的解析器（`tools/dfm_to_json.py`）重新解析后，完整控件树全部显形。
3. **创建逻辑 = VCL 窗体流（DFM streaming），不是自定义代码。** 按钮由 Delphi 的 `TReader.ReadComponent` 在 `TElWind` 构造时从 DFM 资源按顺序实例化（每个 `TToolButton.Create` 由 RTTI 类引用驱动），随后 `FormCreate` 才运行。**没有任何 `TToolButton.Create` 工厂循环、没有按名字 `FindComponent('Xxx')` 操作按钮**。
   - 证据：Ghidra 探针 `TbProbe` 扫描所有按钮名/工具栏名/类名/hint/handler 名字符串，**每一个的 `codeFnRefs=0`**（没有任何代码函数引用这些字符串），反编译函数数 = 0。
4. **按钮集和顺序与我们的 `.lfm` 完全一致**（NavBar 33、LearnBar 30，名字与顺序 100% 对上，0 缺失 0 多余）。真正的差异是**属性值**（共 79 处）：我们把很多按钮 `Caption` 清空、错误地加了 `Visible=False`、把 `tbsTextButton` 写成了 `tbsButton`、并漏了工具栏级 `HideClippedButtons / AllowTextButtons / Margins`。
5. **「显示/隐藏条件」主要不是逐按钮条件逻辑，而是三类**：① 设计期 `Visible=False`（3 个调试按钮 + CreditPanel 等）；② 工具栏 `HideClippedButtons=True` + `ButtonWidth=118` 导致的**按窗口宽度自动裁剪**（这是原版大多数按钮「看起来少了」的真实原因）；③ 极少数注册/模式相关面板（如 CreditPanel）。我们 `.lfm` 把本该显示的按钮写成 `Visible=False` 是**错误**，需修复（见 §5）。

---

## 1. 方法与证据链

原版按钮数据来自**原始二进制**，不是猜测：

```
C:\supermemo\sm19.exe  (只读，未改动)
  └─(解包/切片)→ extracted\SuperMemo19_payload.exe   ← 真正的 SuperMemo 内层 PE
       └─(.rsrc 资源段里 carve TPF0)→ work\dfm_raw\023_0.dfm.bin   ← TElWind 的二进制 DFM
            └─(tools/dfm_to_json.py 递归解析)→ work\dfm_json\023_0.json   ← 完整控件树
                 └─(tools/extract_toolbar.py)→ work\toolbar\buttons_full.txt / buttons.json
```

- `work\dfm_raw\*.dfm.bin` 由 `tools/extract_dfm.py` 从 `SuperMemo19_payload.exe` 的 `.rsrc` 切出（**原版原始字节**）。
- `tools/dfm_to_json.py` 是 Delphi `TReader` 二进制流（`TPF0`）解析器，**递归读取子对象**，输出 JSON 树 + 文本 DFM。
- 之前只读顶层属性、没递归子树，所以误判「只有 2 个子控件」。

**Ghidra 侧（确认「不是代码动态创建」）：**

```
ghidra_proj\sm19  (已分析工程，program=sm19.exe，无锁)
  └─ analyzeHeadless -process sm19.exe -noanalysis -postScript TbProbe
       └─(ghidra_scripts\TbProbe.java)→ work\toolbar\tb_decomp.txt
```

`tb_decomp.txt` 关键结果：
- 扫描命中字符串 1043 处（按钮名/工具栏名/类名/hint/handler 名）。
- **每一处 `codeFnRefs=0`**（`grep 'codeFnRefs=[1-9]'` → 0 命中）。
- `DECOMPILED FUNCTIONS REFERENCING TOOLBAR STRINGS: 0`。
- 含义：按钮名等字符串**只存在于 `.rsrc`（DFM）和 RTTI/元数据**，没有任何**代码函数**按名字引用它们 → 没有 `FindComponent('PickCollection')`、没有 `.Name := 'PickCollection'`、没有按名字的运行时显隐切换；也没有 `TToolButton.Create` 工厂（`TToolButtonClass / CreateControl / TControl.Create` 字面串均 0 命中）。

> 边界说明：Delphi 编译后控件是按**字段偏移**（`self+offset`）访问的，`.Visible :=` 这类操作不产生字符串，所以字符串法无法 100% 排除「字段偏移式」的运行时显隐切换（见 §4 的残余未知）。但按钮**是否存在、叫什么、顺序、初始属性**已由 DFM 权威确定。

---

## 2. 原版工具栏按钮完整列表

图例：`img`=ImageIndex；`vis` 空=DFM 未存 `Visible`（默认 **True=显示**）；`SEP`=分隔条（`tbsSeparator`）；`TXT`=文字按钮（`tbsTextButton`）。
完整机读版：`work\toolbar\buttons.json`、`work\toolbar\buttons_full.txt`。

### 2.1 NavBar（导航栏，`TToolBar`，共 33 个子控件）

工具栏属性：`Images=AboutBox.ImageList1`、`List=True`、`ShowCaptions=True`、`AllowTextButtons=True`、`ButtonWidth=118`、`AutoSize=True`、`Wrapable=False`、**`HideClippedButtons=True`**、`PopupMenu=ElementMenu`、`OnResize=NavBarResize`。

| # | 名称 | 类 | Caption | ImageIndex | OnClick | Style | vis | Hint |
|---|------|----|---------|-----------|---------|-------|-----|------|
| 00 | PickCollection | TToolButton | PickCollection | 180 | PickCollectionClick | — | ✔ | Pick a collection from the list of favorites |
| 01 | ToolButton1 | TToolButton | ToolButton1 | 335 | — | SEP | ✔ | (分隔) |
| 02 | ContentsBtn | TToolButton | Contents | 73 | ContentsClick | TXT | ✔ | View or modify the knowledge tree (Alt+C) |
| 03 | ToolButton4 | TToolButton | ToolButton4 | 1 | — | SEP | ✔ | (分隔) |
| 04 | SearchBtn | TToolButton | Search | 5 | SearchBtnClick | TXT | ✔ | Search for texts in the current collection (Ctrl+F) ·`PopupMenu=Searches` |
| 05 | ToolButton5 | TToolButton | ToolButton5 | 1 | — | SEP | ✔ | (分隔) |
| 06 | BackBtn | TToolButton | < | 136 | BackButtonClick | — | ✔ | Go to the previously visited element (Alt+Left) |
| 07 | ForwardBtn | TToolButton | > | 137 | ForwardButtonClick | — | ✔ | Backtrack the steps of revisited elements (Alt+Right) |
| 08 | ToolButton11 | TToolButton | ToolButton11 | 3 | — | SEP | ✔ | (分隔) |
| 09 | HistoryBtn | TToolButton | History | 74 | HistoryButtonClick | TXT | ✔ | Show the list of most recently visited elements |
| 10 | ToolButton2 | TToolButton | ToolButton2 | 4 | — | SEP | ✔ | (分隔) |
| 11 | HomeB | TToolButton | (无) | 131 | NavigationButtonClick | — | ✔ | Go to the first element (Alt+Home) |
| 12 | PElementB | TToolButton | (无) | 133 | NavigationButtonClick | — | ✔ | Go to the previous element (Alt+PgUp) |
| 13 | ParentB | TToolButton | (无) | 135 | NavigationButtonClick | — | ✔ | Go to the parent (Ctrl+Up) |
| 14 | NElementB | TToolButton | (无) | 134 | NavigationButtonClick | — | ✔ | Go to the next element (Alt+PgDn) |
| 15 | EndB | TToolButton | (无) | 132 | NavigationButtonClick | — | ✔ | Go to the last element (Alt+End) |
| 16 | ToolButton16 | TToolButton | ToolButton16 | 130 | — | SEP | ✔ | (分隔) |
| 17 | FindBtn | TToolButton | FindBtn | 106 | FindBtnClick | — | ✔ | Find a text in the displayed article (F3 to repeat) ·`PopupMenu=Searches` |
| 18 | ReplaceBtn | TToolButton | ReplaceBtn | 107 | MISearchAndReplaceClick | — | ✔ | Search and replace a given text… (Ctrl+R) ·`PopupMenu=Searches` |
| 19 | ReferenceBtn | TToolButton | ReferenceBtn | 128 | ReferenceBtnClick | — | ✔ | Go to the parent text / origin / original article on the web |
| 20 | ToolsBtn | TToolButton | ToolsBtn | 187 | ToolsBtnClick | — | ✔ | Search the web |
| 21 | MailBtn | TToolButton | (无) | 130 | MailBtnClick | — | ✔ | Send current element via e-mail (Ctrl+Shift+E) |
| 22 | CommanderBtn | TToolButton | CommanderBtn | 28 | CommanderBtnClick | — | ✔ | Open SuperMemo Commander (Ctrl+Enter) |
| 23 | DownloadBtn | TToolButton | DownloadBtn | 241 | DownloadBtnClick | — | ✔ | Download the original of the page |
| 24 | LayoutsBtn | TToolButton | LayoutsBtn | 67 | LayoutsBtnClick | — | ✔ | Open a dialog with the list of layouts |
| 25 | HelpBtn | TToolButton | HelpBtn | 68 | HelpBtnClick | — | ✔ | Open help files |
| 26 | LinkConceptBtn | TToolButton | LinkConceptBtn | 212 | LinkConceptBtnClick | — | ✔ | Link the current element with any concept |
| 27 | DefaultConceptBtn | TToolButton | DefaultConceptBtn | 209 | DefaultConceptBtnClick | — | ✔ | Choose default concept group for adding new elements |
| 28 | ConceptEdit | **TEdit** | (无) | — | ConceptEditClick | — | ✔ | Default concept group for adding new elements |
| 29 | ComputePasswordBtn | TToolButton | Pass | 335 | ComputePasswordBtnClick | TXT | **✘** | (调试/隐藏) |
| 30 | Test | TToolButton | test | 334 | TestClick | TXT | **✘** | (调试/隐藏) |
| 31 | ToolButton25 | TToolButton | Profiler | 333 | ProfilerClick | TXT | **✘** | (调试/隐藏) |
| 32 | CaptionPanel | **TPanel** | SM19 | — | — | — | ✔ | Current collection name, collection folder and version |

注：
- #28 `ConceptEdit` 是 `TEdit`（不是按钮），#32 `CaptionPanel` 是 `TPanel`；两者是 NavBar 的子控件但非 `TToolButton`。
- #21 `MailBtn` 与 #16 `ToolButton16` 的 ImageIndex 都是 130（原版如此）。
- #29–31 三个按钮 `Visible=False`，是隐藏的调试/密码按钮（`Pass`/`test`/`Profiler`）。
- 原文 Hint 里 `ReferenceBtn` 有拼写 `the orginal text`（原版如此，保留）。

### 2.2 LearnBar（学习栏，`TToolBar`，位于 `LearnPanel:TPanel` 内，共 30 个子控件）

工具栏属性：`Images=AboutBox.ImageList1`、`List=True`、`AllowTextButtons=True`、`ButtonWidth=24`、`Wrapable=False`、`Flat=False`。

| # | 名称 | 类 | Caption | ImageIndex | OnClick | Style | vis | Hint |
|---|------|----|---------|-----------|---------|-------|-----|------|
| 00 | Stop | TToolButton | (无) | 22 | StopClick | — | ✔ | Stop learning (Esc) |
| 01 | ButtonsSeparator | TToolButton | (无) | 27 | — | SEP | ✔ | (分隔) |
| 02 | AddNoteBtn | TToolButton | AddNoteBtn | 140 | AddNoteBtnClick | — | ✔ | Add a note… (Alt+N) |
| 03 | PasteArticleBtn | TToolButton | (无) | 82 | MIPasteArticleClick | — | ✔ | Paste an article to SuperMemo (Ctrl+N) |
| 04 | ExtractButton | TToolButton | ExtractButton | 144 | ExtractButtonClick | — | ✔ | Extract the selected text as a new topic (Alt+X) |
| 05 | ClozeButton | TToolButton | ClozeButton | 129 | ClozeButtonClick | — | ✔ | Convert keyword into a deletion → new cloze (Alt+Z) |
| 06 | ToolButton7 | TToolButton | ToolButton7 | 0 | — | SEP | ✔ | (分隔) |
| 07 | PriorityPercent | **TLabel** | 11% | — | — | — | ✔ | Element's priority (percentile) |
| 08 | PriorityPosition | **TLabel** | (1234) | — | — | — | ✔ | Element's priority (queue position) |
| 09 | PriorityBtn | TToolButton | (无) | 138 | PriorityBtnClick | — | ✔ | Change element's priority (Alt+P) |
| 10 | IntervalLabel | **TLabel** | 1 day | — | — | — | ✔ | Current interval |
| 11 | RepsLabel | **TLabel** | " (1:0) " | — | — | — | ✔ | Repetitions and memory lapses |
| 12 | ForceRepetitionBtn | TToolButton | (无) | 142 | ForceRepetitionBtnClick | — | ✔ | Execute a repetition now (Ctrl+Shift+R) |
| 13 | NextRepLabel | **TLabel** | Apr 05, 2011 | — | — | — | ✔ | Date of next expected review |
| 14 | NextRepDate | TToolButton | (无) | 7 | NextRepDateClick | — | ✔ | View the calendar of repetitions (Ctrl+W) |
| 15 | RLabel | **TLabel** | 100% | — | — | — | ✔ | Retrievability |
| 16 | SLabel | **TLabel** | 1 day | — | — | — | ✔ | Stability |
| 17 | Done | TToolButton | Done | 16 | DoneClick | — | ✔ | Delete processed texts/element (Ctrl+Shift+Enter) |
| 18 | ApplyTemplateBtn | TToolButton | ApplyTemplateBtn | 113 | MIApplyTemplateClick | — | ✔ | Apply template to change the looks |
| 19 | FontBtn | TToolButton | FontBtn | 24 | FontBtnClick | — | ✔ | Choose a font |
| 20 | PlainTextBtn | TToolButton | PlainTextBtn | 149 | PlainTextBtnClick | — | ✔ | Remove formatting |
| 21 | EditBtn | TToolButton | EditBtn | 143 | MISwitchModeClick | — | ✔ | Switch to edit mode (or drag-and-size) |
| 22 | ToolButton3 | TToolButton | ToolButton3 | 69 | — | SEP | ✔ | (分隔) |
| 23 | DuplicateBtn | TToolButton | DuplicateBtn | 148 | MIDuplicateClick | — | ✔ | Duplicate the current element (Alt+D) |
| 24 | CopyBtn | TToolButton | CopyBtn | 81 | MICopyClick | — | ✔ | Copy the object (Ctrl+C) |
| 25 | PasteBtn | TToolButton | PasteBtn | 139 | MIComponentPasteClick | — | ✔ | Paste content (Ctrl+V) |
| 26 | ToolButton6 | TToolButton | ToolButton6 | 69 | — | SEP | ✔ | (分隔) |
| 27 | ImportBtn | TToolButton | ImportBtn | 141 | ImportBtnClick | — | ✔ | Import from the web (Shift+F8) |
| 28 | EditFileBtn | TToolButton | (无) | 43 | EditFileBtnClick | — | ✔ | Edit the file of the current component |
| 29 | LearnBarHelp | TToolButton | (无) | 68 | LearnBarHelpClick | — | ✔ | Read help file about the learnbar |

（#07/08/10/11/13/15/16 是 `TLabel`，是 LearnBar 的子控件但非按钮；用于显示优先级/间隔/复习数/下次复习/可提取性/稳定性。）

---

## 3. 创建逻辑（回答「工具栏按钮的创建逻辑」）

**结论：按钮由 VCL 窗体流式加载（DFM streaming）创建，顺序=DFM 子对象顺序；不是任何自定义按钮工厂代码。**

Delphi 侧的真实流程（对 `TElWind`）：

1. `TElWind.Create` → `TCustomForm.Create` → 内部触发 `ReadComponent`（`TReader`）加载该 form 的 DFM 资源。
2. `TReader` 读到 `object NavBar: TToolBar` 就 `TToolBar.Create`；随后按 DFM 里子对象**出现顺序**逐个 `TToolButton.Create`（通过类引用/VMT，非硬编码），并把 `Caption/Hint/ImageIndex/OnClick/Style/Visible` 等 published 属性流式赋值，`OnClick=PickCollectionClick` 等经 RTTI 方法表绑定到已编译的 handler。
3. 全部控件建好后，才调用 `TElWind.FormCreate`（DFM 的 `OnCreate=FormCreate`）做运行时初始化。

**支持证据：**
- DFM（`023_0.dfm.bin`）里**字面包含**两个工具栏及其全部子控件（§2 表格即从其解析）。
- 字符串定位（`work\toolbar\strloc.txt`）：按钮名在 `.rsrc`（DFM）与 `.text`（RTTI/字段名/handler 名元数据）各有出现，但 Ghidra `TbProbe` 显示这些字符串**`codeFnRefs=0`** —— 没有任何**代码函数**引用它们，故不存在 `FindComponent('Xxx')` / `.Name:='Xxx'` / 按名操作。
- `TToolButtonClass` / `CreateControl` / `TControl.Create` 字面串 0 命中；`TToolButton` 串 405 次在 `.rsrc`（=DFM 里约 63 个 TToolButton 的类名）、仅 9 次在 `.text`（类 RTTI 注册），没有工厂循环特征。

> 一句话：**想复现按钮，照抄 DFM 即可（§2 表 + `work\toolbar\buttons.json`），不需要去逆创建代码——因为那段「创建代码」就是通用的 VCL form loader。**

---

## 4. 显示 / 隐藏条件

分三类，**绝大多数按钮不是逐按钮条件显隐**：

**(A) 设计期 `Visible=False`（DFM 明确存了 `Visible=False`，初始即隐藏）**
- NavBar：`ComputePasswordBtn`(#29)、`Test`(#30)、`ToolButton25/Profiler`(#31) —— 3 个隐藏的调试/密码按钮。
- TElWind 顶层/ScrollBox1 内：`CreditPanel`、`ScrollBox1`、`PaintBox1`、`Shadow`、`SpellResult` —— 程序化或注册条，非工具栏。
- 其余 NavBar/LearnBar 按钮 DFM **未存 `Visible`**（默认 `True`）→ **设计期都是显示的**。

**(B) 工具栏自动裁剪（原版「按钮看着少」的主因，非条件逻辑）**
- 原版 `NavBar` 有 **`HideClippedButtons=True`** + **`ButtonWidth=118`** + `List=True` + `AutoSize=True`。
- 含义：按钮按 118px 宽排布，**窗口宽度不够时，放不下的按钮被工具栏自动隐藏/裁剪**。默认窗体 `ClientWidth=1205`，因此截图里往往只看到前几个按钮，越往右越被裁掉。这解释了「为什么截图里按钮看起来不全」——但**并非原版把它们 `Visible=False`**。
- 这也解释了我们 `.lfm` 为何错把这些按钮写成 `Visible=False`：作者照着「被裁剪」的截图重建，把「没显示」误当成了「隐藏」。

**(C) 少数条件面板（非按钮本身）**
- `CreditPanel`（"Click here to REGISTER"，红色注册条）：`Visible=False`，未注册时才显示（hint: "Register SuperMemo to obtain the unlock password"）。
- 个别按钮/编辑框随上下文（如 `ConceptEdit` 默认概念组）联动，但其**可见性初始为 True**。

**残余未知（诚实边界）：** Delphi 编译后 `.Visible :=` 走字段偏移，不产生字符串，故纯字符串/Ghidra 字符串法**无法 100% 排除**某些 handler 里对某按钮的字段偏移式显隐切换（例如按注册态切换某个按钮）。要彻底确认，需解析 `TElWind` 的 Delphi RTTI/VMT，把 `FormCreate` 及各 handler 的字段偏移映射回按钮名后再反编译——这属于后续可选深挖，不影响 §2 的按钮清单与 §4(A)(B) 的结论。

---

## 5. 与我们 `.lfm` 的差异对照

对照双方：
- 原版：`work\dfm_json\023_0.json`（原始二进制 DFM，权威）
- 我们：`sm19src\units\uElWind.lfm`（规范重建版，`sm19.lpi` → `units/uElWind.pas` 引用）

**总览（`work\toolbar\diff_report.txt`）：**
- 按钮**名字与顺序 100% 一致**：NavBar 33、LearnBar 30，`missing in ours: 0`、`extra in ours: 0`、无名字/顺序错位。
- 属性级差异 **79 处**，集中在 **Caption / Visible / Style / 工具栏级属性** 四类。

### 5.1 差异分类

| 类别 | 我们的问题 | 影响 | 原版正确值 |
|------|-----------|------|-----------|
| **Visible（最严重）** | 给 ~12 个 NavBar 按钮（FindBtn/ReplaceBtn/ReferenceBtn/ToolsBtn/MailBtn/CommanderBtn/DownloadBtn/LayoutsBtn/HelpBtn/LinkConceptBtn/DefaultConceptBtn）+ 多个分隔条 + 多个 LearnBar 按钮加了 `Visible=False` | 工具栏大片按钮消失 | 这些按钮设计期**都可见**；靠 `HideClippedButtons` 按宽度裁剪，不应硬编码隐藏 |
| **Style** | `ContentsBtn/SearchBtn/HistoryBtn/ComputePasswordBtn/Test/ToolButton25` 写成 `tbsButton` | 文字按钮不显示 Caption 文字 | 应为 **`tbsTextButton`**（配合 `AllowTextButtons=True`） |
| **Caption** | 大量按钮 `Caption=''`（PickCollection/FindBtn/ReplaceBtn/…/DefaultConceptBtn/Pass/test/Profiler） | 文字按钮上无文字 | 原版存了 Caption（多为按钮名，如 `PickCollection`、`FindBtn`、`Pass`、`test`、`Profiler`） |
| **工具栏级属性** | NavBar 漏 `HideClippedButtons=True`、`AllowTextButtons=True`、`AlignWithMargins=True`、`Margins.*`；LearnBar 漏 `AllowTextButtons=True` | 失去自动裁剪与文字按钮支持 | 补齐这些属性 |

### 5.2 NavBar 关键差异行（节选，完整见 `diff_report.txt`）

| # | 名称 | 字段 | 原版 | 我们 |
|---|------|------|------|------|
| 00 | PickCollection | Caption | PickCollection | '' |
| 01 | ToolButton1(SEP) | Visible | True | **False** |
| 02 | ContentsBtn | Style | tbsTextButton | tbsButton |
| 04 | SearchBtn | Style | tbsTextButton | tbsButton |
| 09 | HistoryBtn | Style | tbsTextButton | tbsButton |
| 17 | FindBtn | Visible / Caption | True / FindBtn | **False** / '' |
| 18 | ReplaceBtn | Visible / Caption | True / ReplaceBtn | **False** / '' |
| 19 | ReferenceBtn | Visible / Caption | True / ReferenceBtn | **False** / '' |
| 20 | ToolsBtn | Visible / Caption | True / ToolsBtn | **False** / '' |
| 21 | MailBtn | Visible | True | **False** |
| 22 | CommanderBtn | Visible / Caption | True / CommanderBtn | **False** / '' |
| 23 | DownloadBtn | Visible / Caption | True / DownloadBtn | **False** / '' |
| 24 | LayoutsBtn | Visible / Caption | True / LayoutsBtn | **False** / '' |
| 25 | HelpBtn | Visible / Caption | True / HelpBtn | **False** / '' |
| 26 | LinkConceptBtn | Visible / Caption | True / LinkConceptBtn | **False** / '' |
| 27 | DefaultConceptBtn | Visible / Caption | True / DefaultConceptBtn | **False** / '' |
| 29 | ComputePasswordBtn | Caption / Style | Pass / tbsTextButton | '' / tbsButton |
| 30 | Test | Caption / Style | test / tbsTextButton | '' / tbsButton |
| 31 | ToolButton25 | Caption / Style | Profiler / tbsTextButton | '' / tbsButton |
| — | NavBar(toolbar) | HideClippedButtons / AllowTextButtons / Margins | True / True / 5 | 漏 |

（LearnBar 同类问题：AddNoteBtn/ExtractButton/ClozeButton/Done/ApplyTemplateBtn/FontBtn/PlainTextBtn/EditBtn/DuplicateBtn/CopyBtn/PasteBtn/ImportBtn 等 Caption 被清空，多个 `Visible=False`，分隔条 `Visible=False`。）

> 有趣佐证：我们的 `uElWind.pas:1891-1925` 注释已经写明「`.lfm` 里 Learn/Add new 是 `Visible=False`（原版浏览态是显示的）……运行时打开」——即重建者**知道** `.lfm` 的 `Visible=False` 是错的，并在 `FormCreate` 里对 `Learn/AddNew` 用运行时 `Visible:=True` 打补丁；但**NavBar 那批按钮没打补丁**，所以仍然隐藏。正确做法是直接修 `.lfm`（见 §6）。

---

## 6. 建议的 `.lfm` 修复（让工具栏与原版一致）

1. **删除多余 `Visible=False`**：NavBar 的 FindBtn→DefaultConceptBtn、各分隔条，及 LearnBar 多个按钮——恢复默认可见（靠 `HideClippedButtons` 裁剪）。
2. **Style 改回 `tbsTextButton`**：ContentsBtn、SearchBtn、HistoryBtn（NavBar）及 ComputePasswordBtn/Test/ToolButton25。
3. **恢复 Caption**：PickCollection、FindBtn、ReplaceBtn、ReferenceBtn、ToolsBtn、CommanderBtn、DownloadBtn、LayoutsBtn、HelpBtn、LinkConceptBtn、DefaultConceptBtn、ComputePasswordBtn(`Pass`)、Test(`test`)、ToolButton25(`Profiler`)、AddNoteBtn、ExtractButton、ClozeButton、Done、ApplyTemplateBtn、FontBtn、PlainTextBtn、EditBtn、DuplicateBtn、CopyBtn、PasteBtn、ImportBtn。
4. **补工具栏属性**：NavBar 加 `HideClippedButtons=True`、`AllowTextButtons=True`、`AlignWithMargins=True`、`Margins.Left/Top/Right/Bottom=5`；LearnBar 加 `AllowTextButtons=True`。
5. 保留 3 个隐藏调试按钮（`ComputePasswordBtn/Test/ToolButton25`）的 `Visible=False`（原版即隐藏）。

---

## 7. 复现脚本路径

| 脚本 | 作用 | 输出 |
|------|------|------|
| `tools/dfm_to_json.py` | 解析原始二进制 DFM（TPF0）→ 完整控件树 | `work\dfm_json\023_0.json`、`work\dfm_text\023_0.dfm` |
| `tools/extract_toolbar.py` | 从 DFM JSON 提取 NavBar/LearnBar 全部按钮（顺序+属性） | `work\toolbar\buttons_full.txt`、`buttons.json` |
| `tools/compare_toolbar.py` | 原版 DFM vs 我们 `.lfm` 逐按钮/逐属性 diff | `work\toolbar\diff_report.txt`、`diff.json` |
| `tools/scan_strloc.py` | 按钮名字符串在 PE 各段的落点（DFM vs 代码） | `work\toolbar\strloc.txt` |
| `ghidra_scripts\TbProbe.java` | Ghidra 探针：字符串→代码函数引用（证明无动态创建/无按名操作） | `work\toolbar\tb_decomp.txt` |
| `tools/extract_dfm.py` | 从 payload 的 `.rsrc` 切出 DFM 原始块 | `work\dfm_raw\023_0.dfm.bin` |

Ghidra 复现命令（工程只读打开，无锁；如遇锁则复制 `ghidra_proj` 为私有副本再跑）：
```powershell
$env:JAVA_HOME='C:\Program Files\Microsoft\jdk-25.0.5.102-hotspot'
& 'F:\Tools\ghidra_extract\ghidra_12.2_PUBLIC\support\analyzeHeadless.bat' `
    'F:\Projects\逆向\ghidra_proj' 'sm19' -process 'sm19.exe' -noanalysis `
    -scriptPath 'F:\Projects\逆向\ghidra_scripts' -postScript TbProbe
```

---

## 8. 未决 / 边界

- **逐按钮运行时显隐**（若有，走字段偏移）未 100% 反编译确认——需解析 `TElWind` 的 Delphi RTTI/VMT 把字段偏移映射回按钮名（可选深挖）。DFM 已权威给出设计期初始可见性与自动裁剪机制，足以修正 `.lfm`。
- 本报告只读 `C:\supermemo\sm19.exe`，未改动；未触碰 `C:\supermemo\systems\`；未 `git commit`。
- 除特别标注外，"原版"数据均来自 `extracted\SuperMemo19_payload.exe` 的 `.rsrc` DFM（原始字节），非推测。

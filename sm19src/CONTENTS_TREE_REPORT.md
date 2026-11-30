# Contents 树窗口 —— 接线报告

任务：在 `units/uContents.pas` 里用标准 LCL 控件重建 Contents 树、接右键菜单核心项、打通「点节点 → Element 窗口跳转」、并在 Extract/Cloze 落盘后自动刷新。

**改动范围：只有 `units/uContents.pas`**（`.lfm` / `.lpi` / `uElWind.pas` / `uBrowser.pas` / `smwrite.pas` 一个字节都没动；没有 git commit；用户 PID 38796（`C:\SuperMemo\sm19.exe`，不在本工程）一直活着）。

---

## 1. 树控件怎么造的（`.lfm` 没有容器这个问题怎么解决）

`uContents.lfm` 的 189 个对象里：156 `TMenuItem`、26 `TToolButton`、2 `TPopupMenu`、2 `TToolBar`、1 `TTimer`、1 `TFontDialog`、1 `TComboBox` —— **没有任何树控件，也没有可当容器用的控件**（原版的树是第三方 Delphi 控件，DFM 恢复时未知类型整段跳过）。

做法（全部在 `FormCreate` → `EnsureTree` 里运行时完成，`.lfm` 不动）：

```
ToolBar1.Align := alTop;          { .lfm 里 ToolBar1 没有 Align，位置写死 Top=0 }
BottomBar.Align := alBottom;      { .lfm 里本来就是 alBottom }

FHost := TPanel.Create(Self);     { 运行时造容器 }
FHost.Name    := 'ContentsTreeHost';
FHost.Parent  := Self;            { 挂在表单本身 }
FHost.Align   := alClient;
FHost.BevelOuter := bvNone;

FStatus := TLabel.Create(Self);   { 容器底部一行统计，alBottom }
FStatus.Name := 'ContentsStatus';

FTree := TTreeView.Create(Self);  { 树本体，alClient 挂进容器 }
FTree.Name      := 'ContentsTree';
FTree.Parent    := FHost;
FTree.Align     := alClient;
FTree.ReadOnly  := True;
FTree.ShowButtons/ShowLines/ShowRoot := True;
FTree.RowSelect := True; HideSelection := False;
FTree.PopupMenu := PopupMenu1;    { 右键出原来的 156 项菜单 }
FTree.OnChange   := @TreeChanged;
FTree.OnDblClick := @TreeDblClick;

FWatch := TTimer.Create(Self);    { 700ms，落盘监视 + 与 Element 窗口同步 }
```

为什么必须多这一层 `TPanel`：`alClient` 直接挂在表单上会和 `Top=0` 的 `ToolBar1`、`alBottom` 的 `BottomBar` 抢位置，树的左边缘还会盖住工具栏。补一句 `ToolBar1.Align := alTop` 之后，`alClient` 的容器自动让出上下两条工具栏，布局和原版窗口一致（见截图：上工具栏 / 树 / 状态行 / 下工具栏）。

类声明里所有新成员都加在类体**末尾**且是 `private`（不参与 `.lfm` 流式化），156 个菜单项的流式化结果完全不变。

## 2. 树结构（`C:\supermemo\systems\EXTEST`，只读打开）

`contents.dat` 13 行、`ElementInfo.dat` 13 条，其中 11 个活元素（slot 12/13 的 `TitleId = -1` 是空槽，被过滤）。

实测节点（`contents_tree.log` 原始行）：

```
node level=0 slot=1  parent=0 text=[Concept #1  EXTEST]
node level=1 slot=2  parent=1 text=[Topic #4  AAA first paragraph BBB second paragraph...]
node level=2 slot=3  parent=2 text=[Topic #3  BBB second paragraph]
node level=2 slot=4  parent=2 text=[Item #7  AAA first paragraph  BBB [.] paragraph C...]
node level=2 slot=5  parent=2 text=[Topic #10  AAA first paragraph  BBB second paragrap...]
node level=2 slot=6  parent=2 text=[Topic #11  AAA first paragraph  CCC third paragraph]
node level=1 slot=7  parent=1 text=[Topic #15  AAA first paragraph  BBB second paragrap...]
node level=2 slot=8  parent=7 text=[Item #7  AAA first paragraph  BBB [.] paragraph C...]
node level=2 slot=9  parent=7 text=[Topic #3  BBB second paragraph]
node level=2 slot=10 parent=7 text=[Topic #14  supermemo]
node level=2 slot=11 parent=7 text=[Item #12  AAA first paragraph  BBB second paragrap...]
tree: 11 node(s)
```

即：根 `Concept #1` → `Topic #4`（4 个子）+ `Topic #15`（4 个子），与任务书描述一致。
状态行：`EXTEST : 11 live / 13 slots : selected slot N`。

节点文字 = `类型名 + ' #' + TitleId + '  ' + 标题前 40 字`。
标题为空时（EXTEST 里 slot 2/5/7/10 的标题记录全是 `0x02` 填充、`ElementText` 返回空串）回退到「正文首行去标签后的前 40 字」，否则树上会是一排只有 `Topic #4` 的节点、没法区分。
文本池编码做了自适应：合法 UTF-8 原样用，否则按 CP936 → UTF-8（`LConvEncoding`），中文标题不会乱码。

## 3. 菜单：接了哪些，哪些保持 `DispatchAction`

**改成真实实现（5 项，对应任务书要求）**

| 菜单项（原 caption） | 处理函数 | 行为 |
|---|---|---|
| `&New > Topic`（`MIAddTopic`） | `MIAddTopicClick` → `AddChildDialog(0)` | 在选中元素下建子主题：`AddTextLinked` 写标题文本 + `NewElementRecord/PutElementRecord` 写 ElementInfo + `InsertAsLastChild` 写 contents 树，`CommitFiles` 两阶段落盘 |
| `&New > &Item`（`MIAddItem`） | `MIAddItemClick` → `AddChildDialog(1)` | 同上，类型 = Item(1) |
| `Rename`（`MIRename`） | `MIRenameClick` → `RenameDialog` | `InputQuery` 收新标题 → 新文本记录 → 元素记录 `+2 titleTextId` 指过去 → 落盘 |
| `Delete`（`MIDelete`，OnClick=`DeleteClick`） | `DeleteClick` → `DeleteDialog` | 先弹确认，确认后按约定弹「尚未实现」（`smelementops` 单元还不存在，删除要摘 contents 链 + 清 ElementInfo 记录），并写日志；**不动集合** |
| `&Collapse`（`MICollapse`） | `MICollapseClick` | 折叠/展开「选中分支」；没有选中时折叠全部 |

**运行时新增的 `T&ree` 子菜单**（挂在 `PopupMenu1` 末尾，原 156 项一个不动）：
`&Expand all` / `&Collapse all` / `&Refresh tree` / `&Open collection...` / `Add child &topic` / `Add child &item`。
原版只有一个 `&Collapse`，没有「展开全部 / 折叠全部」，所以这两项只能在运行时补。

**其余 151 项保持原样**：所有 `OnClick` 仍然调 `DispatchAction(Sender, '<Handler>')`，一个都没改（`uContents.pas` 里 130 多个 `DispatchAction` 调用原封不动）。

## 4. 点击跳转：工作

`FTree.OnChange := @TreeChanged`：

```pascal
slot := PtrInt(Node.Data);                 { 节点里存的就是槽位号 }
...
if ElWind.CurrentSlot = slot then Exit;    { 幂等：Element 窗口已经在这就不用再跳 }
ElWind.ShowElement(slot);                  { uElWind 在 implementation 段 uses，无循环引用 }
```

（`uElWind.pas` 的 interface 段不 uses `uContents`，所以 `uContents` 在 implementation 段 uses `uElWind` 不构成环。）

实测：`--contents-click=7` → 日志 `click slot=7 ... -> ElWind.ShowElement`，Element 窗口标题从 `Element Window` 变成
`Element Window - EXTEST - slot 7/13 - Topic`，正文显示 slot 7 的内容（`AAA first paragraph / BBB second paragraph / CCC third paragraph / supermemo`）。

反方向也做了：`FWatch` 每 700ms 读一次 `ElWind.CurrentSlot`，Element 窗口换元素时树自动把选中跟过去（`SelectSlotInTree`，期间 `FSyncing` 抑制回调）。

## 5. 刷新（Extract / Cloze 之后）

任务书首选方案是在 `uElWind.ExtractButtonClick` / `ClozeButtonClick` 成功后刷新，但 `uElWind.pas` 属于别的 agent，不能改。落地方式：

1. `uContents` 暴露 `procedure Refresh` / `RefreshTree`（public），内部 `ReloadData` + `LoadTree`；
2. 另外给出两个单元级入口 `RefreshContentsTree` / `ShowContentsWindow(const ARoot)`，将来谁想显式调用都行（不需要在 interface 段 uses 本单元）；
3. 现在生效的是**落盘监视**：`FWatch` 每 700ms 比一次 `info\ElementInfo.dat` / `info\contents.dat` / `info\compon.dat` 的 `size+mtime`，变了就 `Refresh`。`smcollection` 的 `Elements` / `Contents` 本来就是每次从磁盘读，所以重建出来的就是新状态。

实测（副本上跑真实 Extract）：日志 `watch: files changed, refreshing` → 新树 12 个节点，新元素 `Topic #17  first paragraph` 出现在 `Topic #4` 下面，全程没有手动刷新。

## 6. 截图（`shots/`）

| 文件 | 启动参数 | 内容 |
|---|---|---|
| `contents_tree_extest.png` | `--open=C:\supermemo\systems\EXTEST --contents` | 树结构：`Concept #1` → `Topic #4`(4 子) + `Topic #15`(4 子)，11 节点，状态行 `11 live / 13 slots` |
| `contents_tree_click_slot7.png` | 同上 + `--contents-click=7` | 选中 `Topic #15`（蓝条），状态行 `selected slot 7` |
| `contents_element_after_click.png` | 同上 | 同一次运行里的 Element 窗口：标题 `slot 7/13 - Topic`，正文是 slot 7 的四行 |
| `contents_add_new_topic.png` | `--open=work\CNT_ADD --contents --contents-add=7,0,NewTopicFromTree`（副本） | 新建的子主题 `Topic #17  NewTopicFromTree` 立刻出现在 `Topic #15` 下 |
| `contents_extract_autorefresh.png` | `--open=work\CNT_EXTRACT2 --contents --slot=2 --select=1,2 --click=extract`（副本） | 跑完真实 Extract 后树自动多出 `Topic #17  first paragraph` |
| `contents_modal_menu_path.png` | `--open=... --contents --contents-modal` | 走真实菜单路径（`DispatchAction` → `OpenRebuiltForm('TContents')` → `PopulateForm` → `ShowModal`）打开的窗口，树正确 |

## 7. 编译与验证

```
C:\lazarus\lazbuild.exe F:\Projects\逆向\sm19src\sm19.lpi
→ (9015) Linking F:\Projects\逆向\sm19src\sm19.exe
→ (1008) 258 lines compiled, 3.2 sec          [exit 0]
→ sm19.exe 60218218 字节，2026-12-01 01:14:52
```

`uContents.pas` 单独编译零 warning（`-vw` 全开）：

```
fpc -Mobjfpc -Sh -vw -Cn -dLCL -dLCLwin32 -Fu lib -Fu units ... units\uContents.pas
→ 2328 lines compiled, 0 error(s) 0 warning(s)
```

回归：
* 无参数启动：进程存活，可见窗口只有 `Element Window` / `SuperMemo` / `SuperMemo 19`，没有 Contents 窗口、没有异常弹窗。
* `--open=EXTEST`（不带 `--contents`）：同上，Contents 不弹。
* 156 个菜单项无一改动；窗口打开时 `PopupMenu1` 里是 156 + 1（`T&ree` 子菜单）= 157 个一级项，原有的都能点（未接的照旧走 `DispatchAction` 的提示框）。

## 8. 遇到的问题与处理

1. **`.lfm` 里没有容器控件**（核心结构性障碍）：运行时造 `TPanel` 当容器，并把 `ToolBar1.Align` 补成 `alTop`。试过直接 `Parent := Self` + `alClient`：树会盖住工具栏、`BottomBar` 也被遮，不可用。
2. **`DispatchAction` 打开 Contents 会先被 `smsettings.FillTree` 塞一棵平树**：`OpenRebuiltForm` 的顺序是 `Create → LoadFormFromIni → WireOkButtons → PopulateForm → ShowModal`，`PopulateForm` 会给表单上第一个 `TTreeView` 填平铺列表、且节点 `Data = nil`。解决办法是把「加载真树」放在 `OnShow`（ShowModal 之后才跑），并在 `TreeChanged` 里对 `slot < 1` 直接返回。已用 `--contents-modal` 验证这条路径。
3. **LCL 的 `TTreeView` 选中事件是延迟合并派发的**：`SetSelection` → `InternalSelectionChanged` → `FChangeTimer`（约 30ms）才回调 `OnChange`，而且回调里带的是「当前」选中节点 —— 程序化连续改两次选中，只会报最后一次。所以：① `TreeChanged` 里加了「Element 窗口已经在这个槽位就跳过」的幂等判据；② 自动化钩子 `--contents-click=N` 在设完 `Selected` 后再显式调一次 `TreeChanged`（鼠标真点击走 `OnChange` → 同一个函数）。
4. **`smelementops` 不存在**：删除按任务书约定先确认、再弹「尚未实现」，并写日志，绝不改集合。
5. **`smwrite.VerifyContents` 在 EXTEST 上本来就报错**：第 12/13 行 `parent=7` 但不在 7 的子链里（历史残留），所以「零错误」当门槛会直接把新建元素挡掉。改成「错误数不能比改动前多」+ 额外硬校验「新槽位确实挂在父元素子链上」。
6. **空标题**：EXTEST 里多数标题记录是 `0x02` 填充的空串，直接显示会变成一排 `Topic #4`。回退到正文首行去标签后的前 40 字。
7. **构建被并发编辑打断（不是我引入的）**：跑 `lazbuild` 时先后撞上 `uBrowser.pas(739)` 语法错、`smwrite.pas` 的 forward 声明未解决（另外两个 agent 正在写那两个文件）。等它们落定后全量 `lazbuild` 通过；期间用「只编 `uContents.pas`」的 `-Cn` 单编做即时语法校验。
8. **`sm19.exe` 一度被别的测试进程占用**（`Can't create object file ... error code 5`）：等占用释放后重跑即通过。用户的实例其实是 `C:\SuperMemo\sm19.exe`，与工程里的 `sm19.exe` 无关，全程没碰。
9. **日志重写 bug**：`LogTree` 先 `Add` 再 `LoadFromFile` 会把刚写的行冲掉（只留第一行）。改成先 `LoadFromFile` 再 `Add` + 截断。

## 9. 与原版的差异 / 已知限制

* 树控件是 `TTreeView`（原版是第三方 `TElTree` 之类），外观：没有原版的树内联编辑、图标列、颜色标注、自动滚动；分支线/展开框是 LCL 的标准样子。
* 新建的子元素目前是「有标题、无组件」（`componPos = -1`），在 Element 窗口里显示 `(element at slot N has no text body)`。要连正文组件一起建，需要 `smcomponwr` + `smextract` 里那套组件写入流程，属于下一步。
* `Rename` 会把旧标题文本留在文本池里（`useCount` 不回收 = 泄漏一条记录），不破坏一致性；回收要写 `Text.lst` 的链，没做。
* 树是每次重建（不做增量），大集合（几万元素）重建会有可感延迟；目前 13 槽集合是毫秒级。
* 刷新靠 700ms 轮询而不是事件回调（因为不能改 `uElWind.pas`）。`uElWind` 那边以后要加显式刷新，调 `RefreshContentsTree` 即可。

## 10. 新增的自动化钩子（只为验证，不影响正常交互）

* `--contents`：让 Contents 窗口自己出来（`sm19.lpr` 只 `Create` 不 `Show`，而 lpr 不归本任务改，所以用 `Application.QueueAsyncCall` 从本单元发起）。
* `--contents-modal`：走真实菜单路径 `OpenRebuiltForm('TContents')`（含 `PopulateForm` 的平树覆盖）。
* `--contents-click=SLOT`：窗口出来后选中该槽位的节点并跑点击链路。
* `--contents-add=SLOT,TYPE[,TITLE]` / `--contents-rename=SLOT,TITLE`：直接跑建元素 / 改名的写盘流程（写盘前的校验、两阶段落盘、自检全部照走）。
* 日志：`contents_tree.log`（运行目录下），含每次建树的节点明细、点击、刷新、写盘结果。

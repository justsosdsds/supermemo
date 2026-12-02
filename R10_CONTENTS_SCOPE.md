# R10 —— `uContents.pas`（Contents 知识树窗口）菜单接线报告

日期：2026-12-02
基线：`c156cc7`
改动范围：**只有 `units/uContents.pas`**（`.lfm` / `sm19.lpi` / `uElWind.pas` / 其它 `.pas` 一个字节都没动；没有新建 `smcontentsops.pas`；没有 `git commit`）。
安全：所有实验都在 `C:\sm19probe\R10_*` 副本上跑，`C:\supermemo\systems\EXTEST` 原始集合的 `ElementInfo.dat` / `contents.dat` 时间戳仍是 2026-11-23，没被写过。

---

## 0. 结论数字

| 指标 | 基线 | 现在 |
|---|---|---|
| `DispatchAction(` 文件内总出现次数（含注释；任务书的 112 口径） | 112 | **63** |
| 仍然是 `DispatchAction` 占位的 handler 数（真正的空事件） | **111** | **61** |
| 真实现的 handler | 0 | **50** |
| `lazbuild sm19.lpi` | 绿 | **绿**（`Linking sm19.exe`，412 lines，2 hint） |
| `--menuselftest` | ALL PASS | **`RESULT: ALL PASS`**（69 PASS / 0 FAIL；`unwired-sweep 139 个 tag=0` 全点过、异常 0） |

61 个空事件 = “60 左右”，达到任务目标（真实现约 50 个）。

50 个新 handler 全部满足硬性要求：
- 开头 `if SuppressActions > 0 then begin WiredAction(Sender, '<handler>'); Exit; end;`
- 结尾 `WiredAction(Sender, '<handler>')`（实现照 `uElWind.WiredAction`：`Inc(SuppressActions) -> DispatchAction -> Dec`，真实动作已执行但占位框静音）
- 已用脚本逐个校验：50/50 同时含守卫和结尾调用。

---

## 1. 真实现了哪些（逐个）

### 第 1 优先：Ordinal 组（6 个，含 `Setpendingordinal1`）
数据层全部走 `smordinal`（`SetOrdinal` / `SetPositionOrdinal` / `SpreadOrdinals` / `BlendOrdinals`），**只写元素记录 +103..+108，其它 112 字节不动**。

| 菜单组件名 | handler | 真实动作 |
|---|---|---|
| `MISetOrdinal` | `MISetOrdinalClick` | 问一个 ordinal（默认取选中第一个元素的当前值），应用到全部选中元素 |
| `MISetPositionOrdinal` | `MISetPositionOrdinalClick` | 选中元素按树序拿 1..n |
| `MISpreadOrdinals` | `MISpreadOrdinalsClick` | 问 min/max（默认取当前最小/最大），在区间内均匀摊开 |
| `MIBlendOrdinals` | `MIBlendOrdinalsClick` | 问 factor [0..1]，旧值 → 位置值的混合 |
| `MIModifyOrdinal` | `MIModifyOrdinalClick` | `.lfm` 里 `Visible=False`，handler 仍在；语义按标题实现成与 Set ordinal 相同 |
| `Setpendingordinal1` | `Setpendingordinal1Click` | 把元素放到「待复习队列」指定位置：直接重排 `info\priority.sub`（int32 数组，下标 0 = 队首）；`uSetPendingDlg` 的 “Pending size” 就是该数组长度 |

`MISetDifficultyOrdinalClick` 保留占位：只有 Hint（“按 item difficulty 派生 ordinal”），没有可复现的映射公式，拒绝臆造。

### 第 2 优先：优先级组（2 个）
- `MIIncreasePriorityClick` → `smpriority.ChangePriorities(..., spoIncrease, ...)`。问“提高百分之几”，换算成 **百分比因子 `1 - pct/100`**（队列里 0% = 队首/最高优先级；原版 Spread 对话框的 Change 也是“乘 percent”，所以提高优先级必须让百分比变小），`ALimitToRange=True` 防止越界。
- `MISpreadPriorityClick` → `smpriority.SpreadPriorities`，问 Min/Max 百分比（默认 0/100），重排 `info\priority.sub`。

`MIDiluteClick` 保留占位（Hint 有，规则未实测）。

### 第 3 优先：模板组（5 个）
一行调用 `smelwindtmpl`（对每个选中元素循环；`smelwindtmpl` 的选取/写盘/自检全部复用）：
- `MIAddTemplateClick` → `ElWindAddTemplate`
- `MIDetachTemplateClick` → `ElWindDetachTemplate`
- `MIImposeTemplateClick` → `ElWindImposeTemplate`
- `MIReplaceTemplateClick` → 先 `ElWindDetachTemplate` 再 `ElWindApplyTemplate`（该单元没有 replace 入口）
- `MIAddElementClick` → 自写 `InsertNewElement`（新建子 Topic，标题进 Text 池、记录进 ElementInfo、contents 挂成最后一个子元素、**新元素同时追加到 priority.sub 队尾**，七个文件一次两阶段提交）

### 第 4 优先：元素操作（9 个）
- `MIDuplicateClick`：以源记录为底稿新建一条（保留类型/A-Factor/未解字段），复制标题 + 第一个 HTML 正文（`smcomponwr.BuildBlock/AppendBlock` + Text 池），挂成源元素的下一个兄弟；根元素则复制成根的最后子元素。
- `MIInsertElementClick`：在选中元素“当前位置”插入一个新兄弟（选中的是根时插成根的第一个子元素）。
- `MIMoveToBranchClick`：问目标父槽位，对每个选中元素走 `smelementops.MoveElement`（拒绝移进自己的子树）。
- `MINameNodeClick`：单节点改名（`TContents.RenameElement`，新文本记录 + 记录 +2 换指）。
- `MISetTitleClick`：所有选中元素改成同一标题（每元素各写一条新文本记录）。
- `MIConvertToConceptClick`：选中元素 `+0 := 4`。
- `MIMakeConceptsClick`：批量 `+0 := 4`。
- `MIDismissElementClick`：`smelwindlearn.LearnAction(nil, ..., LRN_ACT_DISMISS)`（多选用 nil 抑制对话框）。
- `MIMakeHookClick` 保留占位（hook 的数据格式未实测）。

### 第 5 优先：导航（12 个，全是真实树/窗口行为）
- `MIFirstChildClick` / `MILastChildClick` / `MIGotoParentClick` → `FConts` 的 FirstChild/LastChild/Parent + `SelectSlotInTree` + `ElWind.ShowElement`。
- `MIViewElementClick` / `ViewClick`（工具按钮 `View`）/ `ViewBtnClick`（工具按钮 `ViewBtn`）→ 同一跳转。
- `MIViewBranchClick`：自己 + 全部子孙 → 打开真实 `TBrowser` 并过滤成这些槽位。
- `MIViewDescendantsClick`：只子孙。
- `Children1Click`：只直接子元素 → 浏览器。
- `MIBrowseSelectionClick`：只当前多选 → 浏览器。
- `CollapseClick`（工具按钮 `ToolButton17`）：折叠/展开选中节点（无选中时折叠全部）。
- `ShowAncestors1Click`：打开真实 `TAncestors` 窗口，填入 根→自己的祖先链，双击条目跳回元素窗口（这里给空壳窗体补了数据与 OnDblClick）。

`MIMakeRootClick` 保留占位：Hint 是“把选中元素设成 **concept group** 的根”，concept 组的根字段/落盘规则没有实测；它是破坏性结构操作，宁可不动。

### 第 6 优先：references（2 个）
- `MIDeleteReferenceClick` → `smrefs.RefDeleteReference`（+44→0、Reference.mem 墓碑、Reference.rtx 填 0x02、Reference.ptr 摘成员、Text.mem 引用数 -1）。
- `MISetReferenceClick` → `smrefs.RefAddReference`（新建引用 + 改元素 +2 标题）。

`MIMergeReferencesClick` 保留占位（合并规则未实测）。

### 第 7 优先：导出（4 个，全部真写文件）
- `MIExportQAClick`：每元素 `Q: 标题` / `A: 正文` 两段，写 UTF-8 文本（有选中用选中，否则整个集合）。
- `QAtextfile1Click`：分支（选中 + 子孙）里只导 Item。
- `MIExportAllTextsClick`：分支所有元素标题 + 正文，纯文本。
- `ExportSourceCodeClick`：分支正文 HTML 原样拼接成 `.html`。
- 交互时用 `TSaveDialog`；自动化时可用 `--contents-file=`。

`MIExportXMLClick` / `MIExportDocumentClick` / `MIExportLearningClick` 保留占位（格式未解）。

### 第 8 优先：学习/推迟（8 个）
- `LearnClick` / `MILearn2Click`：`smelwindlearn.LearnSessionStart(ElWind, ...)` 建真实学习队列并显示第一个元素（learnbar 在 ElWind 上）。
- `MIPostponeClick` / `PostponeBtnClick`（工具按钮）：`smpriority.AutoPostpone(..., AForce=True)`；没有 `postpone.ini` 时用单元内置默认值。
- `MIRescheduleClick`：`uGetIntervalDlg.AskIntervalDays(1..43800)` + 逐元素 `smcommands.Reschedule`。
- `MIForceClick`：逐元素 `smelwindlearn.LearnForceRepetition`（mid-interval repetition）。
- `UndismissClick`：逐元素 `smcommands.QueueElement`（回 pending 队列）。
- `Done1Click`：逐元素 `LearnAction(..., LRN_ACT_DONE)`。

---

## 2. Ordinal 组前后 diff（`+103..+108` 逐字节）

方法：每次用 `C:\supermemo\systems\EXTEST` 的干净副本（`C:\sm19probe\R10_*`），跑
`sm19.exe --open=<副本> --contents --contents-select=<槽位> --contents-menu=<组件> --contents-quiet=1 --contents-number=<值> --contents-exit=1`，
然后逐字节比对 `info\ElementInfo.dat`。所有用例都确认 **只有 +103/+108 变**（没有 +16 或其它字节）。

### 2.1 `MISetOrdinal` = 7.5（选中 2,3,4，最终二进制）
```
slot 2: 81 00 00 00 00 00 (1.0)  ->  83 00 00 00 00 70 (7.5)   diffs=[103,108]
slot 3: 82 00 00 00 00 00 (2.0)  ->  83 00 00 00 00 70 (7.5)   diffs=[103,108]
slot 4: 82 00 00 00 00 40 (3.0)  ->  83 00 00 00 00 70 (7.5)   diffs=[103,108]
其余 8 个活元素：diffs=[]（interval 也全部不变）
```
`+103 81→83`（指数 2^2→2^3），`+108 00/40→70`（尾数）。

### 2.2 `MISetPositionOrdinal`（选中 2,4,6 → 1,2,3）
```
slot 4: 82 00 00 00 00 40 (3.0) -> 82 00 00 00 00 00 (2.0)   diffs=[108]
slot 6: 83 00 00 00 00 20 (5.0) -> 82 00 00 00 00 40 (3.0)   diffs=[103,108]
slot 2: 本来就是 1.0 -> 不变
```

### 2.3 `MISpreadOrdinals`（选中 7..11，区间 10..20）
```
slot 7 : 83 00 00 00 00 40 (6.0)  -> 84 00 00 00 00 20 (10.0) diffs=[103,108]
slot 8 : 83 00 00 00 00 60 (7.0)  -> 84 00 00 00 00 48 (12.5) diffs=[103,108]
slot 9 : 84 00 00 00 00 00 (8.0)  -> 84 00 00 00 00 70 (15.0) diffs=[108]
slot 10: 84 00 00 00 00 10 (9.0)  -> 85 00 00 00 00 0C (17.5) diffs=[103,108]
slot 11: 84 00 00 00 00 20 (10.0) -> 85 00 00 00 00 20 (20.0) diffs=[103]
```

### 2.4 `MIBlendOrdinals`（factor 0.5，选中 3,4）
```
slot 3: 82 00 00 00 00 00 (2.0) -> 81 00 00 00 00 40 (1.5) diffs=[103,108]
slot 4: 82 00 00 00 00 40 (3.0) -> 82 00 00 00 00 20 (2.5) diffs=[108]
```

### 2.5 `MIModifyOrdinal` = 3.25（选中 5,6；`Visible=False` 也能通过 `--contents-menu` 点到）
```
slot 5: 83 00 00 00 00 00 (4.0) -> 82 00 00 00 00 50 (3.25) diffs=[103,108]
slot 6: 83 00 00 00 00 20 (5.0) -> 82 00 00 00 00 50 (3.25) diffs=[103,108]
```

### 2.6 `Setpendingordinal1`（slot 2 → 第 3 位）
`ElementInfo.dat` 零字节变化；只重写 `info\priority.sub`：
```
before [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]
after  [8, 9,  2, 10, 11, 7, 6, 5, 3, 4, 1]
slot 2 的位置 10 -> 3
```

`MISetDifficultyOrdinalClick`：保留占位，无 diff（原因见 §3）。

---

## 3. 保留 `DispatchAction` 的 61 个 + 原因

**外部依赖 / 格式未解 / 不做**（按任务书“明确不做”清单执行）：
`Webimport1Click`（Web 导入）；`MIExportXMLClick` / `MIExportDocumentClick` / `MIExportLearningClick`（格式未解）；`MIViewAsMapClick` / `MIMakeHookClick`（概念图 / hook 格式未解）；`MIModifyAFactorClick` / `MISetAFactorClick`（AF 手改语义）；`MIArrangeFoldersClick` / `MIRegroupInFoldersClick`（文件夹分组格式未知）；`MIDiluteClick`；`MISetDifficultyOrdinalClick`；`MIMakeRootClick`（concept-group 根语义未实测、破坏性）；`MIMergeReferencesClick`；`MIDecreaseClick`；`MIFolderClick` / `MIPasteClick` / `MICopyClick` / `MISaveClick` / `MISaveAsSubsetClick` / `MITransferClick` / `MIProcessBranchClick` / `MISearchBranchClick` / `FindClick` / `Findnext1Click` / `Modify1Click` / `SelectTheElementClick` / `MIReviewTopicsClick` / `SetForgettingIndex1Click` / `MIDefaultForgettingIndexClick` / `SplitWithContentsClick` / `SplitWithElementClick` / `Linkmember1Click` / `MIAddToDrillClick` / `MIAddToOutstandingClick` / `MIAddAllToOutstandingClick` / `MIInsertPicturesClick` / `MIMoveToCategoryClick` / `MISetConceptGroupClick`；树内在行为 `AcceptClick` / `CommitClick` / `DismissClick` / `EscapeClick` / `InfoButtonClick` / `ItemClick` / `RootBtnClick` / `RandomTestClick` / `ResetClick` / `SynchClick` / `Topic_Click`；统计/历史 `MIStatisticsClick` / `RepetitionHistory1Click` / `MIResetHistoryClick` / `Inv*` 系列。

关键判断：
- `MIMakeRootClick` 的 Hint 是“set the selected element as the root of the current **concept group**”，而 concept 组根（ConceptId/+65 等）的落盘规则没有实测；改 contents 根则是破坏性操作 —— 所以保留占位，不猜。
- `MISetDifficultyOrdinalClick` 只有“easier items get lower ordinals”这一句，派生公式未实测 —— 保留占位。
- `Setpendingordinal1` 能确认 pending 队列就是 `priority.sub`（`uSetPendingDlg` 的 Pending size 与队列长度一致；R7 `PRIORITY_POSTPONE_REPORT.md` 的实测也这样定义），所以做了。

---

## 4. 5+ 个 handler 的落盘 diff 证据（除 Ordinal 外）

### 4.1 模板（`MIAddTemplate` / `MIImposeTemplate` / `MIReplaceTemplate`，模板 = `Classic`）
```
Add  slot 4 : ElementInfo +6/+7  BC 0A (0x0ABC=2748) -> 15 0F (0x0F15=3861)
              compon.dat 3861 -> 4063 bytes（追加一个 HTML 组件组）
Impose slot3: ElementInfo +6/+7  12 0A (0x0A12=2578) -> 15 0F (0x0F15=3861)
              compon.dat 3861 -> 3989 bytes
Replace slot5: ElementInfo +61  00 -> 02（templateId=2=Classic）；compon.dat 不变
Detach slot2 : +61 原本已是 0，写回字节相同（日志 write slot=2 inplace=True、status: Template detached）
```

### 4.2 `MISetTitle`（选中 3,4，标题 `R10title`）
```
slot 3: +2 titleId  03 -> 11
slot 4: +2 titleId  07 -> 12
（Text.mem/rtx/lst/ptr 同步增长；元素记录其它字节不动）
```

### 4.3 `MIMakeConcepts`（选中 3,4）
```
slot 3: +0 元素类型 00 (Topic) -> 04 (Concept)
slot 4: +0 元素类型 01 (Item)  -> 04 (Concept)
```

### 4.4 `MIDuplicate`（源 slot 4）
```
新 slot 12: type=1(Item), +2 titleId=17, +6 componPos=3861
compon.dat 3861 -> 3946（新增正文组件组）
contents.dat 第 12 行: flags=0 parent=2 prev=4 next=5（挂在源元素后面）
根元素 desc/child 计数保持 (row1 desc=11 child=2)
```

### 4.5 `MIInsertElement` / `MIAddElement`
```
新 slot 12，titleTextId=17，contents 挂到 slot 7 下；
随后 ElWind.ShowElement 的 Q7 自动补正文组件（+6 变为 3861，compon.dat 3861 -> 3946）。
```

### 4.6 `MIAdvanceTopics` / `MIAdvanceItems` / `MIAdvanceAll`
```
AdvanceTopics (days=1, 选中 2,3,6): +16 1->0, 6->5, 1->0          （只有 +16 变）
AdvanceItems  (50%,  选中 4,8,11): +16 3->2, 1->1, 3->2
AdvanceAll    (2d/50%, 选中 2,4) : +16 1->0, 3->2
```

### 4.7 `MIIncreasePriority` / `MISpreadPriority`
```
Increase 10%（选中 2,3）:
  priority.sub  [8,9,10,11,7,6,5,3,4,2,1] -> [8,9,10,11,7,6,3,5,2,4,1]   （2、3 前移）
Spread 0%..50%（选中 2,3,4）:
  priority.sub  -> [3,8,4,9,10,2,11,7,6,5,1]
ElementInfo.dat 零字节变化。
```

### 4.8 `MIReschedule`（选中 2,4，1 天）
```
slot 2: +49/+53 0 -> 1（推迟计数）；interval 1 -> 1（不变）
slot 4: +16 3 -> 1；+34..+39 3.0 -> 1.0；+49/+53 0 -> 1
另外 smcommands.Reschedule 按自己的口径同时改了 priority.sub / repetitions.dat。
```

### 4.9 `MIDismissElement`（slot 5）
```
+16 interval 1 -> 11；+34..+39 ratio 1.0 -> 8.0
（smelwindlearn.LrnDismiss 的既有实测行为，handler 只负责调用）
```

### 4.10 `MIMoveToBranch`（slot 11 → parent 3）
```
contents.dat 11 个字节变化（父链/兄弟链/计数），ElementInfo.dat 不动。
```

### 4.11 导出（真文件）
```
C:\sm19probe\R10_QA.txt      188 bytes  "Q: / A:" 两段
C:\sm19probe\R10_ALL.txt     795 bytes  分支 5 个元素标题 + 正文
C:\sm19probe\R10_SRC.html    721 bytes  正文 HTML 源
```

### 4.12 references（`MISetReference` / `MIDeleteReference`，加完再删）
```
加：ElementInfo slot2 +44 RefNo 0 -> 1；+2 titleId 4 -> 17
    registry\Reference.mem 0 -> 30、Reference.rtx 0 -> 18、
    Reference.ptr 0 -> 4、Reference.lst 0 -> 8
    Text.mem 480 -> 510、Text.rtx 3263 -> 3281、Text.ptr 64 -> 68
删：日志 "references removed from 1 of 1 element(s)"，随后原版交叉验证口径不变。
```

---

## 5. 菜单启用条件 & 自动化入口

- `PopupMenu1Popup` 里给全部 R10 菜单项补了 `Enabled := SelectedSlot >= 1`（导出类恒 True，Postpone 类要求集合已打开；`PostponeBtn` / `View` / `ViewBtn` 三个工具按钮也同步）。`.lfm` 里这些项默认 Enabled=True，但这样右键菜单不会在无选中时给出空动作。
- `MIModifyOrdinal` 在 `.lfm` 里 `Visible=False`（19.01 原样），没有改 `.lfm`；handler 已实现，`--contents-menu=MIModifyOrdinal` 可验证。
- 新增自动化开关（只用于验证，不影响正常交互）：
  `--contents-quiet=1`（不弹框、用默认值）、`--contents-yes=1`、`--contents-number=A[,B...]`、`--contents-text=...`、`--contents-file=PATH`、`--contents-template=NAME`、`--contents-menu=ITEM[,ITEM...]`、`--contents-exit=1`。
- `--contents-menu` 走真实 `TMenuItem.Click` / `TToolButton.OnClick`（与鼠标同一条链），不是直接调 handler。

---

## 6. 编译与自检（最终）

```
C:\lazarus\lazbuild.exe sm19.lpi
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
(1008) 412 lines compiled, 3.3 sec
```
`sm19.exe` = 66,447,165 bytes @ 2026-12-02 19:10:54。

`--open=C:\sm19probe\R10_FINAL3 --menuselftest=...`：
```
PASS  wired-tag-count  tag=1 的项 190 个
PASS  unwired-sweep   139 个 tag=0 菜单项全部 Click 过，异常 0 个
RESULT: ALL PASS
（69 PASS / 0 FAIL）
```

全 handler 压测（最终二进制，同一个进程里按顺序点 48 个组件 + 另外单独测 `ToolButton17` / `MIBrowseSelection`）：
`--contents-menu=` 序列 48 clicks / 48 dones / 0 exceptions；日志 `contents_tree.log` 里无 `EXCEPTION / not found / disabled`。

---

## 7. 意外发现 / 坑

1. **`sm19.lpr` 在 `CreateForm` 之后用 `--auto-template` 覆盖 `ElWindAutoTemplate`**，所以在 `TContents.FormCreate` 里设它没用。改成 `FAutoTemplate` 字段，在 `RunTemplateOp` 真正调用前再设一次，`--contents-template` 才生效（否则模板菜单会卡在 `ElWindPickFromList` 模态框里）。
2. **`smcomponwr.BuildHtmlComponent` 不是完整的组件组块**：`AppendBlock` 要求块以 `$D431` magic 开头，直接用它会抛 `ESMComponWriteError: block does not start with $D431 magic`。必须 `BuildBlock(slot, geos, rids, StandardReserved)`。
3. **`Refresh` 原来只保留单选**：批量命令（模板/优先级/导出）改多个元素后，700ms 看门狗一刷新就只剩一个选中，后续命令会作用错对象。改成保留 `SelectedSlots`（`SelectSlots`）。
4. **新元素必须进 `priority.sub`**：EXTEST 里队列条目数 == 活元素数；`InsertNewElement` 不追加时，`smcommands.Reschedule` / `QueueElement` 的成员一致性护栏会报 “queue has 11 entries…” 而拒绝。现在新建元素时把槽位追加到 `info\priority.sub` 队尾，并和其它 7 个文件同一次提交。
5. **`ChangePriorities` 的 Increase 方向**：percent = 100*index/(n-1)，0% = 队首 = 最高优先级；`spoIncrease` 是把百分比“乘”Change 因子，所以提高优先级必须传 **<1** 的因子（本实现问“提高百分之几 p”，传 `1 - p/100`）。同时 `ALimitToRange=False` 时靠近队尾的元素会算出超过 n 的位置而失败（“resulting positions do not fit into the queue”），已改成 True。
6. **`Middle` 菜单在 `.lfm` 里只有 Hint 没有语义**：`MIAdvance*` 的 Hint 明确写了 topics = absolute interval、items = relative interval，所以按“Topic 减天数 / Item 乘百分比”实现；`MISetDifficultyOrdinal` / `MIMakeRoot` / `MIMergeReferences` 没有这种可核对的描述，保留占位。
7. **`TAncestors` 是空壳**：`FormShow` / `ListBox1DblClick` 都还是 `DispatchAction`。`ShowAncestors1Click` 在打开后自己填祖先链并把 `OnDblClick` 改接成本单元的跳转，窗口才有真实内容。
8. **浏览器没有公开的“选中指定槽位”接口**：`TBrowser.SetSelectionFromSlots` 是 private。为了不改 `uBrowser.pas`，`MIBrowseSelection/ViewBranch/Children1` 打开浏览器后用 `StringGrid1.MouseToCell` 反查目标行的像素坐标，再调用真实的 `StringGrid1MouseDown(..., [ssCtrl], ...)`（等同 Ctrl+点击），最后 `SetFilter(fmSelection)`。
9. **`TAction`/工具按钮**：`--contents-menu` 现在同时支持 `TMenuItem` 和 `TToolButton`（`PostponeBtn` / `View` / `ViewBtn` / `ToolButton17` 都是工具按钮）。
10. 原 `FormKeyDown` 里那句 “以前是 DispatchAction” 的注释也被 `DispatchAction(` 计数脚本算进 112，所以基线 112 与真实调用 111 差 1；现在按同一口径是 63（真实空事件 61）。

---

## 8. 测试产物（副本目录）

- Ordinal：`C:\sm19probe\R10_ORD_FINAL`、`R10_ORD_POS`、`R10_ORD_SPR`、`R10_ORD_BLD`、`R10_ORD_MOD`
- Pending：`C:\sm19probe\R10_PENDING`
- 模板：`R10_TPL_ADD3`、`R10_TPL_IMP3`、`R10_TPL_REP3`、`R10_TPL_DET`
- 元素操作：`R10_DUP2`、`R10_INS`、`R10_ADDCH`、`R10_TITLE`、`R10_CONV`、`R10_MOVE`、`R10_DISMISS`
- 学习/推迟：`R10_POST`、`R10_POSTBTN`、`R10_FORCE`、`R10_DONE`、`R10_UNDISM`、`R10_LEARN`、`R10_RESCHED`
- 优先级/Advance：`R10_PRIO_INC4`、`R10_PRIO_SPR`、`R10_ADV_TOP`、`R10_ADV_ITEM`、`R10_ADV_ALL`
- 导出：`C:\sm19probe\R10_QA.txt`、`R10_ALL.txt`、`R10_SRC.html`
- references：`R10_REF`（加+删）、`R10_REFADD`（只加）
- 全量压测：`R10_STRESS2`（48 个组件，0 异常）
- 回归：`R10_REG_ADD`（旧 `--contents-add` 仍工作）、`R10_REG_DEL`（旧 `--contents-delete` 仍工作）

# 元素窗口「学习面板」接线报告（agent-7）

日期：2026-12-01　范围：`units/smelwindlearn.pas`（新建）+ `units/uElWind.pas` 里 45 个 handler 的转发
编译：`C:\lazarus\lazbuild.exe sm19.lpi` → exit 0（2443 行，链接 `sm19.exe`）
未改：`.lfm` / `sm19.lpi` / `sm19.lpr` / `uLearnForm.pas` / `smsched.pas` / `smfsrs.pas` /
`smelwindcomp.pas` / `smelwindtmpl.pas` / `smmedia.pas` / `smtemplate.pas` / `uContents.pas` /
`uSMMain.pas`；没碰 `C:\supermemo\systems\`；没关用户的 `sm19` 进程；没有 git commit。

---

## 0. 一句话结论

学习面板接通了：**5 个评分 + Cancel + Done/Stop/NextRepDate/ForceRepetition + 优先级/间隔/
复习次数/S/R 七个标签 + LearnbarTabs + Learn 按钮 + 1..5/Esc 快捷键 + 学习/优先级/Schedule
菜单 33 项**。评分走 `smsched.ApplyReview`（经 `uLearnForm.CommitReview`）→ 两阶段落盘 →
跳下一张；优先级来自 `priority.sub`。数据层 53 项自检全过，GUI 端到端跑通（Great → reps 3→4、
interval 3→27、AF 3.92→3.217、RepetitionHistory +1、窗口从 slot 4 跳到 slot 8）。

---

## 1. 完整清单（谁接了 / 谁还是 DispatchAction）

`.lfm` 里属于「学习面板」的可视组是 `LearnPanel`（内含 `LearnBar` + `LearnbarTabs`）、
`GradePanel`（6 个 TBitBtn）、`Learn` / `AddNew` / `CancelShowAnswer` 三个散按钮，
外加 `ElementMenu > Learning`（20 项）、`Priority1`/`PriorityMenu`（5 项）、`Schedule`（4 项）。
其中 **45 个 handler** 归本任务，全部改成「转发到 `smelwindlearn` + `WiredAction`」：

### 1.1 评分（6）

| # | handler | 控件 | 实现 |
|---|---|---|---|
| 1 | `GreatClick` | Great | `LearnGrade(..., LRN_BRIGHT)` → FSRS **gEasy** |
| 2 | `GoodClick` | Good | `LRN_GOOD` → **gGood** |
| 3 | `PassClick` | Pass | `LRN_PASS` → **gHard** |
| 4 | `FailClick` | Fail | `LRN_FAIL` → **gAgain** |
| 5 | `BadClick` | Bad | `LRN_BAD` → **gAgain** |
| 6 | `CancelLearningClick` | CancelGrade / CancelShowAnswer | 取消评分、结束会话 |

### 1.2 导航 / 学习按钮（8）

| # | handler | 控件 | 实现 |
|---|---|---|---|
| 7 | `DoneClick` | Done（+ MIDone/MIDone2） | 完成当前元素（不评分），跳下一张 |
| 8 | `StopClick` | Stop | 结束会话，收起 learnbar + 评分面板 |
| 9 | `NextRepDateClick` | NextRepDate | 弹「Next repetition」对话框，改 +34 间隔 |
| 10 | `ForceRepetitionBtnClick` | ForceRepetitionBtn | 强制按「已重复」重排（gGood 走一遍 ApplyReview） |
| 11 | `PriorityBtnClick` | PriorityBtn | 打开 `TPriorityDlg`（W 组实现），目标指到当前元素 |
| 12 | `LearnBarHelpClick` | LearnBarHelp | learnbar 帮助窗 |
| 13 | `LearnClick` | Learn | 建队列 + 显示面板（会话开始） |
| 14 | `PriorityPercent` / `PriorityPosition` / `IntervalLabel` / `RepsLabel` / `NextRepLabel` / `RLabel` / `SLabel` | 7 个 TLabel | **没有事件**，由 `LearnRefresh` 填 |

### 1.3 LearnbarTabs / 键盘（3）

| # | handler | 实现 |
|---|---|---|
| 15 | `LearnbarTabsChange` | 六个页签（Learn/Edit/Read/Compose/Tools/Alarm）；非 Learn 页收起评分面板 |
| 16 | `LearnbarTabsGetImageIndex` | 只保留事件调用点（`.lfm` 里这个事件的签名没有 `var ImageIndex`，改不了图标） |
| 17 | `FormKeyDown` | `1..5` = Bad..Great、`Esc` = 停止学习（无 Shift/Ctrl/Alt 时才吃键） |

### 1.4 `ElementMenu > Learning`（20）

`MIForceRepetitionClick`(Execute repetition)、`MIJumpIntervalClick`(Reschedule)、
`MILaterTodayClick`、`MIDrillClick`、`MIAddToSubsetClick`、`MIRememberClick`、`MIForgetClick`(Reset)、
`MIDismissClick`、`MIUndoRepetitionClick`、`MILearnBranchClick`、`MIPostponeClick`、
`MILocateExtractsClick`、`MIShowRepetitionHistoryClick`、`MIMemoryStatusClick`、
`MIResetRepHistClick`、`MIBestForgettingIndexClick`、`MIOptimumRepetitionScheduleClick`、
`MINextRepetitionSIncClick`、`MIRepetitionsSimulationClick`、`MIDifficultyAnalysisClick`。

### 1.5 优先级 / Schedule 菜单（8）

`MIModifyPriorityClick`、`MIIncreasePriorityClick`、`MIDecreasePriorityClick`、
`MIEditParamtersClick`(→ `TElParamDlg`)、`MISetFIClick`、`MIMercyClick`、
`MIOutstandingClick`、`MIWorkloadClick`、`MIRemember2Click`。

合计 **45 个 handler**（`smelwindlearn.LearnAction` 的 action 常量一一对应，见 §2）。

### 1.6 同一个 learnbar 上**不属于本任务**的入口（仍是纯 DispatchAction）

它们是别的组的范围，本任务只保证没被改坏：

| handler | 控件 | 归属 |
|---|---|---|
| `ExtractButtonClick` / `ClozeButtonClick` | Extract / Cloze | 已完成（T1/extract-cloze 组） |
| `MIApplyTemplateClick` / `MISwitchModeClick` | ApplyTemplateBtn / EditBtn | 已完成（模板组） |
| `FontBtnClick` / `PlainTextBtnClick` | FontBtn / PlainTextBtn | 格式化组（agent-6） |
| `AddNoteBtnClick`、`MIPasteArticleClick`、`ImportBtnClick`、`EditFileBtnClick` | AddNoteBtn / PasteArticleBtn / ImportBtn / EditFileBtn | 导入/文件组 |
| `MICopyClick`、`MIComponentPasteClick`、`MIDuplicateClick` | CopyBtn / PasteBtn / DuplicateBtn | 组件菜单组 |
| `AddNewClick` | Add new | 元素新建（另一组） |
| `FormMouseDown` | 面板拖动 | 窗口移动（另一组） |

统计（只读扫描 `uElWind.pas`）：409 个 handler，其中 **297 个仍是纯 `DispatchAction` 占位**，
112 个已有真实实现或转发。

---

## 2. `smelwindlearn.pas` 的接口

单元约定沿用 T1 组：**接口段只用 `TForm` / `TSMCollection`，不 `uses uElWind`**，所以
`uElWind(implementation) → smelwindlearn(interface)` 不构成接口循环。`AForm = nil` 表示
无 UI 模式（测试用，只做数据层，不弹任何框）。

```pascal
{ ---- 面板：绑定 / 刷新 ---- }
function  LearnRefresh(AForm: TForm; AColl: TSMCollection; ASlot: Integer): Boolean;
function  LearnStateOf(AColl: TSMCollection; ASlot: Integer;
                       out AState: TLearnPanelState): Boolean;
procedure LearnShowPanels(AForm: TForm; ASession, AGrade: Boolean);
function  LearnPanelsVisible(AForm: TForm): Boolean;
function  LearnLabelText(AForm: TForm; const AName: string): string;

{ ---- 会话 ---- }
function  LearnSessionActive: Boolean;
function  LearnSessionDrill: Boolean;
function  LearnSessionReviewed: Integer;
function  LearnSessionQueueLen: Integer;
function  LearnSessionSummary: string;
function  LearnSessionStart(AForm: TForm; AColl: TSMCollection;
                            AStartSlot: Integer; ADrill: Boolean;
                            out AFirstSlot: Integer): Boolean;
function  LearnSessionStop(AForm: TForm): Boolean;

{ ---- 评分 ---- }
function  LearnGrade(AForm: TForm; AColl: TSMCollection; ASlot, ASMGrade: Integer;
                     out AResult: TLearnGradeResult): Boolean;
function  LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
                            out AOldInfo, ANewInfo: TSMSchedInfo;
                            out ADescription: string): Boolean;

{ ---- 导航 / 学习按钮 ---- }
function  LearnDone(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                    out ANextSlot: Integer): Boolean;
function  LearnStop(AForm: TForm): Boolean;
function  LearnForceRepetition(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                               out ANewInfo: TSMSchedInfo; out AMsg: string): Boolean;
function  LearnReschedule(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                          out ANewInterval: Double): Boolean;
function  LearnSetInterval(AColl: TSMCollection; ASlot: Integer; ADays: Double;
                           out AMsg: string): Boolean;
function  LearnSetForgettingIndex(AColl: TSMCollection; ASlot: Integer; AFI: Integer;
                                  out AMsg: string): Boolean;

{ ---- 优先级 ---- }
function  LearnPriorityOf(AColl: TSMCollection; ASlot: Integer;
                          out APosition, ATotal: Integer; out APercent: Double): Boolean;
function  LearnPriorityStep(AColl: TSMCollection; ASlot, ADelta: Integer;
                            out ANewPosition: Integer; out AMsg: string): Boolean;

{ ---- 学习菜单统一入口 / 键盘 / 页签 ---- }
function  LearnAction(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                      const AAction: string; out ANextSlot: Integer): Boolean;
function  LearnKeyDown(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                       var AKey: Word; AShift: TShiftState; out ANextSlot: Integer): Boolean;
function  LearnTabChanged(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
                          ATabIndex: Integer): string;

function  LearnLogText: string;
procedure LearnNote(const S: string);
```

类型：

```pascal
TLearnPanelState = record      { 面板上要显示的全部量，测试直接断言 }
  Valid; Reps; Interval; AF; Created; LastReview; NextReview;
  Stability; Retrievability;
  PriorityPosition; PriorityTotal; PriorityPercent; ElementType;
end;

TLearnGradeResult = record      { 一次评分的结果 }
  OK; Wrote; OldInfo; NewInfo; Description; Error; NextSlot; Grade;
end;
```

action 常量（`LearnAction` 的 `AAction`）：`repeat` / `reschedule` / `later-today` /
`remember` / `forget` / `dismiss` / `done` / `undo-rep` / `reset-history` / `show-history` /
`memory-status` / `locate` / `drill` / `learn-branch` / `add-subset` / `postpone` /
`optimum` / `next-sinc` / `simulation` / `difficulty` / `best-fi` / `params` / `priority` /
`prio-up` / `prio-down` / `set-fi` / `mercy` / `outstanding` / `workload` / `help`。

### 2.1 复用了什么（没有复制第五份实现）

| 层 | 用的东西 |
|---|---|
| 调度 | `uLearnForm.CommitReview / ApplySMGradeAt / AppendHistoryRecord / AppendDayHistoryEntry / SelectDueElements / BuildLastRepMap / LastRepOf / SMGradeToFSRS / SMGradeName` |
| 记录 | `uElParamDlg.ReadElementRec / CommitElementRec`（只换一条记录，其余字节不动）+ `smsched.ReadSchedInfo / WriteSchedInfo` |
| 优先队列 | `uElParamDlg.ReadQueue / QueuePositionOf / QueuePercentOfPosition / QueueMove / WriteQueue`（带成员一致性护栏） |
| FSRS | `smfsrs.FsrsIntervalToStability / FsrsStateOfStability / FsrsRetrievabilityW / FsrsReview / FsrsNextInterval`（S/R 与仿真表） |

### 2.2 标签口径（截图里 7 个数字的来源）

| 标签 | 内容 | 来源 |
|---|---|---|
| `PriorityPercent` | `80%` | `100 × index / (n-1)`，index 是 `priority.sub` 下标 |
| `PriorityPosition` | `(9)` | `index + 1` |
| `IntervalLabel` | `3 days` | 元素记录 **+34** |
| `RepsLabel` | ` (3:0) ` | **+14 >> 16**（= +16 的 Word）:遗忘次数 |
| `NextRepLabel` | `Nov 25, 2026` | 最后一次复习 + interval（记录里没有下次复习日期，必须算） |
| `RLabel` | `81%` | FSRS 可提取性 `R(t,S)` |
| `SLabel` | `3 days` | FSRS 稳定性 `S`（由 interval 反推） |

---

## 3. 截图

| 文件 | 内容 |
|---|---|
| `shots/learn_panel_01_learnbar.png` | 点 Learn 后：learnbar + 评分面板出现，`80%` `(9)` `3 days` ` (3:0) ` `Nov 25, 2026` `81%` `3 days` |
| `work/lrn_zoom_learnbar.png` | 上面那条 learnbar 的 3× 放大（标签数字可读） |
| `shots/learn_panel_02_after_great.png` | 点 Great 之后：窗口已跳到 **slot 8/13**，标签换成 slot 8 的值 `0%` `(1)` `1 day` ` (1:0) ` `Nov 23, 2026` `70%` |
| `shots/learn_panel_04_nextrep_dialog.png` | NextRepDate 的「Next repetition」对话框（Interval=1、换算出的日期 + 上次复习日期） |
| `shots/learn_panel_03_stopped.png` | 点 Stop 后：learnbar/评分面板收起，`Learn` 按钮回来 |
| `shots/orig_pristine_element.png` | **原版**打开未改动的 EXTEST（对照） |
| `shots/orig_ours_element.png` | **原版**打开我们改过的集合（同一套 learnbar 版式；与上一张逐字节相同，见 §5.1） |
| `shots/orig_graded_element.png` | 原版打开「根概念被我们评过分」的集合（Concept 不排期，仍显示 `0 days (0 reps) Dismissed`） |
| `work/orig_error.png` | 原版的「Repetition date mismatch」警告（见 §5.2） |

原始输出（类/坐标/时序全在里面）：`work/learn_ui_out.txt`、`work/learn_orig_ours.txt`、
`work/learn_orig_pristine.txt`、`sm19learn.log`（运行日志）。

---

## 4. 端到端测试

### 4.1 数据层：`tools/testlearnpanel.exe`（53 项断言，0 失败）

```
=== 1. panel snapshot ===
  slot=4 reps=3 interval=3 AF=3.92
  last review = 2026-11-22   next review = 2026-11-25
  priority position=9 / 11  percent=80.00%
  stability S=3  retrievability R=80.9%
=== 2. grade Great(5) on slot 4 ===
  SM 5(Bright) -> FSRS Easy | review R=0.8090 Easy: reps 3->4 interval 3->27 d
      AF 3.92->3.21708 (D 4.7820) S=27.480313
  changed offsets inside the record: 16,29,30,31,32,33,34,39
  [PASS] only +16,+17 and +28..+39 changed
  [PASS] RepetitionHistory.dat grew by one record            15->16
=== 3. grade Bad(1) on slot 8 ===   reps 1->2 interval 1->1 AF 3.92->5.30844
=== 4. next repetition date ===     only +34..+39 changed; interval=7 → next = last+7
=== 5. forgetting index ===         only +48 changed; FI=15 读回 15
=== 6. Forget / Remember ===        reps=0/interval=0 ；Remember → reps=1、interval=1
=== 7. undo repetition ===          record restored byte for byte；history 17->17
=== 8. priority queue ===           8,9,10,11,7,6,5,3,4,2,1 -> 8,9,10,11,7,6,5,4,3,2,1
=== 9. learning session ===         due=1；评分后前进；reviewed=1；Stop 后 inactive
=== 10. drill session ===           评分不落盘（记录逐字节不变）
53 checks, 0 failed → RESULT: all checks passed
```

**「只动该动的字节」的证据**（第 2 项）：整条 118 字节记录只有
`+16`(reps)、`+29..+33`(AF 编码)、`+34`(interval 编码首字节)、`+39`(编码尾) 变了 ——
和 `smsched.WriteSchedInfo` 的约定完全一致，其余 108 字节不动。

### 4.2 GUI 端到端：`work/learn_ui.py`（PostMessageW，不抢焦点）

```
before: slot4 reps=3 AF=8214ae47e17a interval=820000000040 history=15
click Learn  -> session start ... due=3 start_slot=4
                panel slot=4 reps=3 int=3 AF=3.92 pos=9/11 pct=80.0
                          last=Nov 22, 2026 next=Nov 25, 2026 S=3 R=80.9%
click Great  -> grade slot=4 Bright -> FSRS Easy | reps 3->4 interval 3->27 d AF 3.92->3.21708
                RepetitionHistory.dat += id=4 rep=4 SMgrade=5
                day sub += history\2026\12 (Dec)\Dec 1, 2026.sub
                panel slot=8 ... pos=1/11 pct=0.0   (窗口标题 slot 4/13 -> slot 8/13)
after : slot4 reps=4 AF=820ef1aee44d interval=850000000058 history=16
NextRepDate  -> next-rep dialog slot=8 interval=1
                set-interval slot=8 -> 7 d  → panel next=Nov 29, 2026 S=7 R=88.2%
Stop         -> session stop: queue=3 pos=1 reviewed=1 → 面板收起、Learn 按钮回来
```

控件定位说明：LCL 的 widgetset 把所有按钮都报成窗口类 `Button` 且窗口文字为空，
所以驱动脚本按 **client 尺寸 + 位置**（尺寸直接取自 `uElWind.lfm`）定位控件：
Learn=220×52、五个评分=80×48（左起）、Cancel=98×48、learnbar=`999×24` 的 TToolBar。

---

## 5. 原版验收

方式（沿用 W 组的隔离套路）：把 `C:\supermemo` 整体复制到 `F:\Projects\逆向\run7\`，
把**我们改过的** EXTEST 放进 `run7\systems\EXTEST`，改 `run7\bin\supermemo.ini` 的
`[Termination] Collection` 和 `[Systems] System1`，用原版 `run7\sm19.exe` 打开。

> 两个坑：① 原版启动打开的是 `[Systems] System1`（最近集合），只改 `Collection=` 不生效；
> ② 原版会记住上一次打开的集合，必须在每次启动前重写 `System1`。

结果：

| 用例 | 结果 |
|---|---|
| 原样 EXTEST | 打开正常，无任何对话框，元素窗口 `Concept: EXTEST`（`shots/orig_pristine_element.png`） |
| 我们改过的 EXTEST（GUI 测试跑完那份） | 打开正常，**无任何对话框**（两次），元素窗口 `Concept: EXTEST`（`shots/orig_ours_element.png`，与上一张逐字节相同 —— 原版启动显示的都是根概念，而根概念我们没改） |
| 我们改了 slot 1（根概念，reps 0→1 / interval 2） | 打开正常，无对话框（`shots/orig_graded_element.png`） |

`orig_ours_element.png` 里原版的 learnbar 与我们的复刻版**版式一致**：
`100%` `(2)` `0 days` `(0 reps)` `Dismissed` + `Learn/Edit/Read/Compose/Tools/Alarm` 六个页签。

### 5.1 这次原版验收能证明什么、不能证明什么（老实说）

**能证明**：原版对「我们写过 ElementInfo.dat / RepetitionHistory.dat / 新建当天 history
sub 的集合」不报错、不弹修复提示、正常打开并渲染。

**不能证明**：截图里看不到「原版读回我们评过分的那个 Item」。原因有两层：
1. 原版启动显示的是**根元素（Concept）**，而 `--slot` 是**我们自己** exe 的开关，原版没有；
2. Concept 不参与排期，原版对它的 learnbar 永远显示 `0 days (0 reps) Dismissed`，
   即使我们往那条记录里写了 reps=1 / interval=2（`shots/orig_graded_element.png` 就是这种情况）。

要把「原版读回我们写进去的 interval/AF」拍成截图，还需要在原版里导航到那个 Item
（Contents 窗口双击树节点，或者原版自己的下一个元素快捷键）—— 那属于 agent-5 的
最终验收 harness。**给它留的配方**：

```
1. 把 C:\supermemo 复制到 F:\Projects\逆向\run7\（exe 必须仍叫 sm19.exe）
2. 把玩过的集合放到 run7\systems\EXTEST
3. 改 run7\bin\supermemo.ini 的 [Termination] Collection= 和 **[Systems] System1=**
   （只改 Collection 不生效，原版开的是 System1）
4. 起 run7\sm19.exe，用 Contents 打开 Item，Ctrl+Shift+P = Element parameters
   （Interval / A-Factor / Next repetition 都会显示我们写进去的值）
```

### 5.2 必须报给 merge owner 的一条异常（不是本次代码引起的，但会出现在验收里）

第一次用原版打开**改过**的副本时，原版弹过一次：

```
Error!
Repetition date mismatch at Item #4: AAA first paragraph BBB [...] paragraph CCC third paragraph
Expected: 11/26/2026
Found:    11/25/2026
IMPORTANT! To prevent data loss ... 1. Back up your collection 2. Run File : Repair collection
```

（截图 `work/orig_error.png`）

判断依据：
1. **两个日期都来自 EXTEST 原有数据**：`Found 11/25` = 原有「最后复习 11/22 + 记录里 interval 3」，
   `Expected 11/26` = 原版按它自己的算法矩阵算出来的（11/22 + 4）。我们这次评分写进去的是
   `最后复习 12/01 + interval 27 = 12/28`，跟这两个日期都不搭；
   `smsched.pas` 单元头也记录过 EXTEST 的 `Int=1/3` 与原版矩阵不一致这件事。
2. 之后用**同一份数据**再跑三次原版（pristine / ours / graded），都没有再出现这个框，
   集合正常显示（见上表）。
3. 因此这是「原版的 retention 一致性检查在若干次复习之后会挑出 EXTEST 里既有的
   interval vs 算法矩阵不一致」，**我们的评分本身不是原因**；但既然它会被验收看到，
   merge owner 需要知道：**原版对「评分后的 interval 是否等于它自己算法算出的值」是有校验的**，
   复刻版用 FSRS 排期，天生写不出原版会认可的那个数字。

---

## 6. 遇到的问题（重点：三个 agent 抢 `uElWind.pas`）

1. **`uElWind.pas` 在我读完之后被改了两次**。13:23 我读的时候它还是干净的（HEAD 版本）；
   13:38 起 agent-5 往里加了 574 行（`smelwindmedia`、`LayoutBottomBar`、`RebuildComponentVisuals`…），
   而且**把整个文件的行尾从 LF 改成了 CRLF**。我的补丁脚本改成「按当前 EOL + 只替换纯占位
   `DispatchAction` 的 handler 体」，45 个全部命中、0 个被跳过；写完后确认 agent-5 的
   `smelwindmedia` / `LayoutBottomBar` 都还在。
2. **`next` 不能当局部变量名**（`TForm/TControl` 有同名成员 → `Duplicate identifier "Next"`），
   45 个转发体里统一改叫 `nslot`。
3. **implementation `uses` 那一行被两个 agent 同时改**：我的第一版补丁把
   `smwrite;` + 追加写成了 `smwrite;,` → 编译报 `BEGIN expected but , found`。
   已修成 `smwrite, smelwindlearn`。之后的改动**只落在 `smelwindlearn.pas`**（按 lead 要求）。
4. **Python 正则踩坑**：`(?:[^\n]*\r?\n)+?;` 在 CRLF 文件上有指数回溯，147 KB 跑了 2 分钟
   没出结果；换成 `str.find` 立刻返回。另外 Pascal 注释不能用 `{ ... */` 混着关 ——
   我第一版有 3 处这样写，FPC 报了一堆 `Comment level 3/4` + `Unexpected end of file`。
5. **PowerShell 5.1 不能直接改 UTF-8/GBK 的文本文件**：`Get-Content -Raw` 读 UTF-8 中文
   `.pas` 会变乱码，写回去就毁了。所有 `.pas` / `.ini` 的修改都走 Python（`.pas` 用 utf-8，
   原版 `supermemo.ini` 用 **cp936**）。
6. **原版集合名与窗口类名和文档不一致**：本次构建里元素窗口的窗口类不是 `TElWind` 而是
   `Window`（标题才是 `Element Window - …`），LCL 按钮的窗口文字也是空串 —— 只能按尺寸定位。
7. **抢焦点**：全部 GUI 驱动都走 `PostMessageW` + `tools/gui_lock.ps1`；
   agent-5 也在用这把锁（我等了大约 6 分钟才拿到）。

## 7. 留白 / 需要 merge owner 决定的事

| 项 | 现状 |
|---|---|
| `PriorityPosition` 的口径 | 我们按任务书/`uElParamDlg` 已验证的口径（`priority.sub` 下标 + 1）显示；原版对**根概念**显示 `(2)`，而它在 `priority.sub` 里是第 11 位。两者不一致，可能是「概念/分支」另有口径（原版对 Concept 一律 `Dismissed`），未深究 |
| `RepsLabel` 格式 | 我们写 `(3:0)`（照 `.lfm` 的原始 caption `' (1:0) '`），原版对 reps=0 的概念显示 `(0 reps)`。是否需要按原版分档显示，等看到原版 reps>0 的截图再定 |
| `MIAddToSubset` | 只接入口：`subsets\*.sub` 的成员读写还没实现（属另一组） |
| `MIBestForgettingIndex` | 显示当前值 + 说明；真正的「最优 FI」需要 alg17 矩阵与工作量模型 |
| `MIOutstanding` | 只报 `Outstanding*.sub` 的存在与规模，队列编辑器未做 |
| `MIUndoRepetition` | 只支持「本次运行里最近一次评分」的一级撤销（内存快照，不落外部文件） |
| `MIForceRepetition` | 原版这个动作不带评分；FSRS 必须有档位，取中性 `gGood`（已在代码注释说明） |
| `LearnbarTabs` 切页 | 只切页 + 收起评分面板；各页按钮的显隐规则（原版是按页禁用一大批按钮）没做 |

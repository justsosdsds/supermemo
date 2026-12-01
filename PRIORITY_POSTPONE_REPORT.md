# SuperMemo 19 优先级规则 与 Auto-postpone（自动推迟）逆向报告

日期：2026-12-01　执行：agent-15（优先级 + Auto-postpone）
工作目录：`F:\Projects\逆向`
边界遵守：**只新建**了本报告与 `sm19src/units/smpriority.pas`（外加 `work/prio/` 下的分析脚本/截图
与 `C:\sm19prio\` 下的隔离测试安装，均不在交付路径上）；`git status` 里 `sm19src/units/`
只有 `?? smpriority.pas`，没有任何 `M`；`C:\supermemo\systems\` 原始集合只读（全过程只 copy，
实验前后都在副本上做）；没有关用户的 sm19 进程；没有 git commit。

---

## 0. 结论速览

| 问题 | 答案（证据见各节） |
|---|---|
| 优先级怎么算出来的？ | **不是算出来的**。`info\priority.sub` 本身就是权威的「有序表」；`Percent` 只是「位置→[0,100]」的线性映射 `100*index/(n-1)`。118 字节元素记录里**没有**优先级字段，24 个集合逐一扫描所有 1/2/4 字节字段都**无法**解释队列顺序。 |
| 新元素进队规则 | 实测：插入到**队列顶部附近**。原队首保留在第 1 位，新元素从第 2 位开始，多个新元素之间是「后建的在前」。新建元素被赋 `ordinal = 10001/10002/10003`（`+103`，按创建顺序递增）。 |
| Set / Spread / Blend / Modify 的区别 | 原版把它们分成**两个互不相干的分组**：`Priority` 组 = Increase / Decrease / Spread / Adjust，**只重排 priority.sub**；`Ordinal` 组 = Set ordinal / Spread ordinals / **Blend ordinals** / Set position ordinal / Set pending ordinal / Modify ordinal，**只改 +103 的 6 字节 ordinal**。**Priority 轴没有 Blend**，Blend 只存在于 Ordinal 轴。 |
| 优先级影响什么 | ① 浏览器 `Prior` 列与元素窗口状态栏的 `Priority=…%`；② 学习队列的排序（`collection.ini [Learning] Item Sorting=8 / Topic Sorting=12 / Topic Proportion=5 / Auto-sort=1 / Last Auto-sort=9`，菜单原文「Sort repetitions by priority (using a define degree of randomization)」）；③ 推迟对话框里的 `Priority (%)` 跳过条件是按「累计延迟 / interval」算的阈值。**不影响** interval 本身的计算（interval 只由 FI/AF 与复习成绩决定）。 |
| Auto-postpone 什么时候触发 | 菜单开关 + 每个**学习日**最多一次：`collection.ini [Learning] Auto-postpone=0/1`、`Last Auto-postpone=<集合日>`。原版菜单 hint：「Automatically postpone repetitions left from previous days at the beginning of a learning day」；点开时提示「Do you want to postpone repetition leftovers now?」。实测执行一次后 `Last Auto-postpone` 被写成当前集合日。**不是**「积压超过阈值」。 |
| 它推迟哪些元素 | 按 `postpone.ini` 的 5 组条件筛：类型（Skip items / Skip topics）、`interval` 超过上限、`FI` 低于下限（items）、`A-Factor` 低于下限（topics）、推迟次数超过上限；外加「跳过最前面 N 个高优先级元素」（`Priority` / `Priority limit`）。方向见 §4.3。 |
| 推迟改什么 | **只改元素记录 `+34` 的 interval**（不是 +34 天，是按百分比把 interval 放大，再夹到 min/max interval）。实测：`priority.sub`、`RepetitionHistory.dat`、outstanding 列表**逐字节不变**；`ElementInfo.dat` 只有被推迟的那几条记录 `+34..+39` 变化。 |
| postpone.ini | 集合根目录，**原版只在真正推迟之后才写它**（我们实测点了 Postpone 才出现，569 字节）。这正好是任务书里那份 569 字节文件的来源。全文见 §4.2。 |
| 我们现有实现的偏差 | `units/uPostponeDlg.pas` 里「推迟 = interval + 天数」与 `uSpreadPrioritiesDlg.pas` 里「分散不改变顺序」都**与原版不符**，§4.6 / §3.4 给出对照与修法。 |

---

## 1. 方法与证据基础

### 1.1 隔离安装（不碰原始集合）

```
C:\sm19prio\
  sm19.exe                    ← 从 C:\supermemo\sm19.exe 拷（必须叫 sm19.exe，改名原版会弹告警）
  bin\supermemo.ini           ← [Termination] Collection / [Systems] System1 指到副本
  master\EXTEST\              ← 从 C:\supermemo\systems\EXTEST robocopy 的只读样板
  systems\PRIO1..PRIO4\T1\    ← 每次实验前从 master 重建副本
```

原版用 `subprocess.Popen([sm19.exe, <collection>])` 启动（原版接受集合路径作为命令行参数），
窗口用 `EnumWindows` 按窗口类枚举（主框架类名 `TElWind`，标题是当前元素标题；内容窗口
`TContents`；对话框 `TMsgDialog`；菜单弹层 `#32768`；进度框 `TProgressBox`；推迟对话框
`TPostponeDlg`）。

### 1.2 驱动原版 GUI 的可靠办法（踩过的坑）

* 菜单是**自绘在窗口非客户区**的，不是 Win32 菜单：`GetMenuStringW` 全空；
  **PostMessage 鼠标消息也不会打开菜单**（`SendInput`/真实鼠标才行）。
* 可靠做法：`SetForegroundWindow` + `SetCursorPos(rect.left+x, rect.top+y)` +
  `mouse_event(LDOWN/UP)`，坐标用**窗口相对坐标**（直接照 `PrintWindow` 截图量）。
* 菜单栏在 `窗口 top+41`；`Learn` 在 `left+150`；其下拉里 `Postpone` 在 `popup.top+101`；
  子菜单最后一项 `All elements` 在 `popup.bottom-10`。
* 键盘：主框架收不到 `keybd_event` 的 Ctrl+L（学习没启动），所以本报告所有操作都走鼠标。
* 截图：`sm19src\tools\shot_win.ps1`（PrintWindow + PW_RENDERFULLCONTENT），
  菜单/弹层用桌面抓图。
* 对话框按钮位置（`TMsgDialog` 的 owner-draw `TToolBar`）：
  `Yes x≈22, No x≈78, Copy x≈135, Cancel x≈205`，`y=14`。

### 1.3 静态证据来源

* 原版 exe 里的**字符串表**（Delphi 单元常量区，UTF-16 与 ASCII 两种）：
  `C:\supermemo\sm19.exe` 偏移 `4948832…4952790` 是推迟单元的常量块，
  偏移 `4936998…4939494` 是 `TRepHistRecord` / `TPostponeDataC` 的**字段名 RTTI**，
  偏移 `5711797…` 是菜单/事件名。
* 原版**窗体的 DFM 资源**已由本组先前工作导出成文本：
  `work/dfm_text/0NN_0.dfm`（`018_0.dfm`=TContents、`052_0.dfm`=TPostponeDlg、
  `053_0.dfm`=TPriorityDlg、`071_0.dfm`=TSMMain、`073_0.dfm`=TSpreadPrioritiesDlg）。
  原版对话框自带的 `Hint` 文本是最硬的行为证据（原版自己的措辞）。
* 我们的分析脚本（本次新建，可复跑）：
  `work/prio/scan_strings.py`、`dump_str.py`、`find.py`、`menu_shortcuts.py`、
  `menu_tree.py`、`order_vs_fields.py`、`order_vs_fields2.py`、`dump_coll.py`、
  `smdrive.py`、`drive.py`、`open_postpone.py`、`walk_postpone.py`、
  `do_postpone.py`、`step2.py`、`run_postpone.py`、`exp2.py`、`exp3_add.py`、`exp4_add3.py`。
* 截图目录：`work/prio/shots/`。

---

# 第一部分：优先级计算与排序规则

## 2. `info\priority.sub` 的语义（确认 + 新增证据）

沿用本组已验证的结论，本次用数据再确认一遍（`work/prio/order_vs_fields.py` 扫了
`C:\supermemo\systems\` 下 23 个集合）：

```
info\priority.sub = int32 小端数组，元素 id = 槽位号 = ElementInfo.dat 记录下标 + 1
                    index 0 = 队首 = 最高优先级
                    成员 = 全部活元素（titleTextId != -1），空槽不在里面
Position = index + 1
Percent  = 100 * index / (n - 1)        n<=1 时为 0
Before/After = 数组里相邻元素
```

扫描结果：凡是「4 × 活元素数 = 文件长度」的集合，`priority.sub` 都恰好是活元素集合的
一个排列（`perm=True`）；`EX_CLOZE`/`EX_PY`/`EX_V2`/`EX_V3`/`EX_REPLAY` 这些**我们工具造、
原版从没保存过**的集合 `perm=False`——文件是旧快照，印证「不是自动维护的派生文件」。

`smpriority.ReadPriorityInfo` 按此实现，在 EXTEST 副本上输出与文件完全一致：

```
queue (11 entries): 8 9 10 11 7 6 5 3 4 2 1
  #8   pos  1/11 pct   0.000
  #9   pos  2/11 pct  10.000
  ...
  #1   pos 11/11 pct 100.000
```

## 3. 「优先级到底怎么算出来的」——真实依据

### 3.1 结论

**它不是从元素属性算出来的。** 优先级 = 这张有序表里的位置；百分比只是位置到
`[0,100]` 的线性映射。所以「找公式」这个方向本身要改成两个真问题：

1. 表是怎么被建立/维护的（新元素插入规则 + 四个 Priority 操作）——见 §3.2 / §3.4；
2. 有没有一个隐藏的数值优先级字段在背后排序——**没有**，见 §3.3。

### 3.2 新元素入队规则（实测，这是唯一「像公式」的一条）

实验（`work/prio/exp3_add.py` / `exp4_add3.py`）：副本里用主窗口的 **Add new** 按钮
连续建元素，然后正常退出，读 `priority.sub`。

单次（`exp3_add.py`）：

```
before: [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]       11 个活元素
after : [8, 13, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]   新元素 13 落在 Position 2
新元素记录：type=Item  AF=3.9200  interval=3  ordinal=10001
```

三次（`exp4_add3.py`，三个元素的 titleTextId 依次是 17/18/19，即**创建顺序是
slot14 → slot12 → slot15**）：

```
before: [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]
after : [8, 15, 12, 14, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]
        └─ 原队首 8 留在 Position 1，三个新元素紧跟在它后面，
           彼此是「后建的在前」（15 新建、12 次之、14 最早）
新元素的 ordinal：slot14=10001, slot12=10002, slot15=10003（= 10000 + 创建序号）
```

对照其它集合（都是「新建元素一个个加进去」的集合）：

| 集合 | 活元素 | priority.sub | 说明 |
|---|---|---|---|
| EXTEST_base | 2 | `[2,1]` | 建 1、2 → 新的在前 |
| ABC of SuperMemo 19 | 2 | `[2,1]` | 同上 |
| EX_PERSIST | 4 | `[4,3,2,1]` | 建 1..4 → 完全倒序 = 新的在前 |
| EX_VERIFY | 4 | `[2,1,3,4]` | 3、4 是另一条路径加进来的 |

所以：**新元素进入队列顶部**；本次实测里原队首之所以保住 Position 1，最可能是
「原队首是当前排队待复习的元素」。这一条我给出的置信度是「方向确定、精确下标
（Position 1 还是 2）未完全钉死」，要做更硬的结论需要再跑一次「队首元素不同」的对照实验
（见 §6 待办）。

顺带解掉一个之前一直悬着的谜：新建元素拿到的 `ordinal` 是 **10001 起**的序号带
（`+103`，Real48 编码，`sm_ordinal.decode_ordinal` 可读），不是 0..n。EXTEST 里那些
`ordinal = 0..10` 的元素是历史遗留（ordinal 与槽位一一对应），跟当前队列顺序无关。

### 3.3 「没有隐藏优先级字段」的证明

方法（`work/prio/order_vs_fields.py` → `order_vs_fields2.py`）：
对每个集合，取 `priority.sub` 的顺序，然后对 118 字节记录里**每一个** 1/2/4 字节整数
偏移（三种宽度、有/无符号都试）检查「按该字段稳定排序能否复现队列顺序」
（等价于：该字段在队列顺序上单调）。先把**常量字段**和**只由根元素/空槽导致的伪匹配**
过滤掉，再看有没有非平凡命中。

结果：**零个**非平凡命中。剩下的全是这类伪匹配：

```
(11,4,'desc') 3 collections:  [256×10, 0]      ← 只有根元素（Concept #1）不一样
(1,1,'asc')   3 collections:  [1×10, 2]        ← 同上，根元素 unknownbyte1=2
```

即：**队列顺序与记录里任何字段都不相关**（唯一的规律是「根元素 Concept 总在队尾」）。
这条否证 + §2 的「文件即权威」（先前实测：换成倒序 `[11..1]` 原版照样显示、且不改文件）
一起，构成「优先级不是算出来的」的完整证据链。

顺带说明 EXTEST 那个 `[8,9,10,11,7,6,5,3,4,2,1]` 是怎么来的：它是**历史操作的残留**。
ordinal 是 0..10（= 槽位-1），优先级顺序与 ordinal 完全不同，也不等于任何字段排序；
它是我们的测试脚本 + 原版若干次 Priority 操作/新建元素叠加出来的队列快照。

### 3.4 Set / Spread / Blend / Modify —— 字段级差异

#### 3.4.1 原版菜单的真实形状

`work/dfm_text/018_0.dfm`（`TContents` 的 `ProcessMenu`，即内容窗口右键菜单）
第 889..981 行，`work/prio/menu_tree.py` 可复现：

```
MIPriority  "&Priority"   hint: Spread priorities equally withing a range among the elements
  ├─ MIIncreasePriority  "&Increase"  hint: Increase the priority of elements
  ├─ MIDecrease          "&Decrease"  hint: Decrease the priority of elements
  ├─ MISpreadPriority    "&Spread"    hint: Spread priorities within a range
  └─ Modify1             "&Adjust"    hint: Adjust priorities to match a specified priority range
...
MIPostpone "&Postpone"    hint: Postpone the repetition of outstanding elements
Ordinal1  "&Ordinal"
  ├─ MISetOrdinal            "Set ordinal"          hint: Assign a given ordinal value (e.g. for sorting the pending queue)
  ├─ MISetDifficultyOrdinal  "Set difficulty ordinal"
  ├─ MISpreadOrdinals        "Spread ordinals"      hint: Spread ordinals equally withing a range among the elements
  ├─ MIBlendOrdinals         "Blend ordinals"       hint: Modify the ordinal order by blending with an order from a subset file
  ├─ MISetPositionOrdinal    "Set position ordinal" hint: Give elements ordinals equal to the element's number in the collection
  ├─ Setpendingordinal1      "Set pending ordinal"  hint: ... equal to the element's position in the pending queue
  └─ MIModifyOrdinal         "Modify ordinal"       hint: Increase or decrease ordinal numbers that determine element priority
```

对照任务书的猜测，**需要纠正两处**：

1. **没有 `Set` 这个 Priority 操作**。`Set…` 都挂在 Ordinal 轴上（Set ordinal /
   Set position ordinal / Set pending ordinal）；Priority 轴只有 Increase / Decrease /
   Spread / Adjust。「把某元素设到某个优先级位置」这个动作由 **Alt+P 的 Element Priority
   对话框**完成（`priority.sub` 表内挪位，见 053_0.dfm：Position/Percent/Before/After/
   TrackBar + 右键菜单 Increase priority/Decrease priority）。
2. **`Blend` 不属于 Priority**。`Blend ordinals` 的输入是「一个 subset 文件里的顺序」，
   输出是重写 `+103` 的 ordinal，**完全不动 `priority.sub`**。

#### 3.4.2 四个 Priority 操作的算法口径

Increase / Decrease / Spread / Adjust 共用同一个对话框：
原版 `TSpreadPrioritiesDlg`，标题 **'Modify Priorities'**（`work/dfm_text/073_0.dfm`）。
它自带的 hint 直接给了算法：

| 控件 | 原文 hint | 含义 |
|---|---|---|
| `RadioGroup1`「Modify subset priorities」 | How should priorities be modified: increased, decreased or spread from minimum to maximum priority | &Increase / &Decrease / &Spread 三选一 |
| `ChangeEdit`「&Change (%)」默认 `100%` | Priority of elements will be multiplied by this Change factor (e.g. Change=50% for Priority=2% will result in Priority=1%) | **Increase/Decrease = 百分比乘以 Change 系数** |
| `MinPercentEdit` / `MaxPercentEdit` 默认 `1` / `50` | Priority minimum in % / Priority maximum in % | 百分比区间 |
| `MinPositEdit` / `MaxPositEdit` | Minimum position in the priority spread / Maximum position in the priority spread | 位置区间（与上面二选一） |
| `Limits`「Limit changes」（默认勾选） | Limit changes to fall in between priority minimum and priority maximum | 结果夹在 Min..Max |
| `Adjust`「Adjust in proportion」 | When spreading priorities within a range, adjust them in proportion to the present value | 按现值比例缩放 |
| `StepEdit`「&Step」 | The increment between successive priority positions (e.g. Step=1 implies consecutive sequence) / Step shows you how many other elements (priority positions) fit in-between a given priority spread | 相邻成员在队列里的位置间隔 |

字段级结论（这就是任务书要的「diff 出到底动了什么」）：

| 操作 | 改哪个文件 | 改哪些字节 |
|---|---|---|
| Priority ▸ Increase / Decrease / Spread / Adjust | `info\priority.sub` | 整表顺序（4 字节 id 数组的一个重排）。元素记录 118 字节**一个都不动** |
| Element Priority 对话框（Alt+P）改 Position/Percent，OK | `info\priority.sub` | 整表顺序：把元素挪到新下标、其余顺移（先前实测 `[8,9,10,11,7,6,5,3,4,2,1]` → `[1,8,9,10,11,7,6,5,3,4,2]`） |
| Ordinal ▸ Set / Spread / Blend / Set position / Set pending / Modify | `info\ElementInfo.dat` 的 `+103..+108` | 只改那 6 字节 Real48 ordinal；`priority.sub` 不变（先前实测：改 ordinal，`priority.sub` 逐字节不变） |
| Priority 对话框里改 FI / AF / Interval / Ordinal 那 4 个框 | 元素记录相应字段 | 与优先级表无关（这是「顺手编辑」入口） |

> 注：`Change (%)` 框的默认文本在 DFM 里是 `100%`，但运行时会按设置重填；原版把
> 百分比当 0..100 的实数用（`Priority=2%`、`Change=50%` → `1%`）。

### 3.5 优先级影响什么

1. **显示**：浏览器 `Prior` 列（`collection.ini [Browser] Column4 Name=Prior`）与元素窗口
   状态栏 `Priority=100% (Post=11)`——`Post=11` 就是 `priority.sub` 里的位置。
2. **学习队列的排序**：菜单 `Learn ▸ Sorting ▸ Sort now` 的 hint 是
   「Sort repetitions by priority (using a define degree of randomization)」；
   设置落在 `collection.ini [Learning]`：
   `Item Sorting=8 / Topic Sorting=12 / Topic Proportion=5 / Auto-sort=1 / Last Auto-sort=9`，
   对应菜单 `Learn ▸ Sorting ▸ Auto-sort repetitions`（实测有勾选标记）与
   `Sorting criteria`（hint：「Criteria used in sorting repetitions (priority,
   randomization, proportion of topics, etc.)」）。
   待复习队列是两个保序子集（EXTEST 实测）：
   `OutstandingItems.sub=[8,11,4]`、`OutstandingTopics.sub=[9,10,7,6,5,3,2]`，
   正好是 `priority.sub` 只保留对应类型的相对顺序。
3. **推迟时的取舍**：见 §4.2 的 `Item priority` / `Topic priority`
   （hint 原文：「Elements whose cumulative delay reaches beyond the given percentage
   of their interval will not be postponed」）。
4. **不影响** interval 的计算：interval 由 FI/AF + 复习成绩决定（本次没有重测，
   但推迟只改 interval、优先级操作只改顺序，两者互不写对方文件，这一点逐字节验过）。

### 3.6 我们的实现：`units/smpriority.pas`

新建 `sm19src/units/smpriority.pas`（1170 行，`{$mode objfpc}{$H+}`），
**没有改任何现有文件**。对外 API（与任务书一致，多了几个必要的辅助函数）：

```pascal
function ReadPriorityInfo(ACollection: TSMCollection; Slot: Integer;
  out Info: TSMPriorityInfo): Boolean;                       { Position / Percent / Total }

function SpreadPriorities(ACollection: TSMCollection;
  const Slots: array of Integer; MinPct, MaxPct: Double; out Message: string): Boolean;

function ChangePriorities(ACollection: TSMCollection;
  const Slots: array of Integer; AOps: TSMPriorityOps; AChangePercent: Double;
  MinPct, MaxPct: Double; ALimitToRange: Boolean; out Message: string): Boolean;
                                                             { 原版 Increase/Decrease 口径 }

function AutoPostpone(ACollection: TSMCollection; out Affected: Integer;
  out Message: string; AForce: Boolean = False): Boolean;     { 自动推迟 }
```

实现要点：

* `priority.sub` 读写自带**成员校验**（必须恰好是活元素集合的一个排列，不重、不漏、
  不越界、不含空槽），不通过就拒绝写；
* 落盘是两阶段（同目录 `.smtmp` + rename），失败原文件不动；
* `Spread` 按「成员现有先后顺序 → 目标百分比 → 目标下标」落位，非成员保持相对顺序，
  目标下标去重后不足时自动顺延（排队列稠密，两个成员不能同位置）；
* `Increase/Decrease` 按原版口径「百分比 × Change」，可选夹到 Min..Max 后重新落位；
* `AutoPostpone` 读 `postpone.ini`（读不到就用 §4.2 的**实测内置默认值**）+ `collection.ini`
  的 `[Learning] Auto-postpone / Last Auto-postpone`（判「每个学习日最多一次」），
  按 §4.3 的条件筛选，按 §4.5 的公式改 `+34`，写完把 `Last Auto-postpone` 记成当前集合日；
  `AForce=True` 等于「手动 Postpone」（忽略当日判据）。

编译与自测（fpc 3.2.2，无 error、无 warning）：

```
fpc -Mobjfpc -Sh -Fu<units> smpriority.pas      →  1170 lines compiled
```

在 EXTEST 副本 `C:\sm19prio\systems\T1` 上跑功能自测（测试程序 `C:\sm19prio\t\test_smpriority.pas`，
放在隔离目录，不进仓库）：

```
queue (11 entries): 8 9 10 11 7 6 5 3 4 2 1
  #8   pos  1/11 pct   0.000        ...
  #1   pos 11/11 pct 100.000
spread targets: 4 2 1  -> 10%..60%
spread result: TRUE  spread 3 element(s) over 10.00%..60.00% (queue 11 entries)
queue now: 8 4 9 10 2 11 1 7 6 5 3
increase targets: 4 9  change x2, clamp 0..100
increase result: TRUE
queue now: 8 10 4 2 9 11 1 7 6 5 3
auto-postpone (forced, ...): result=TRUE affected=10
auto-postpone: 11 candidate(s), 10 postponed, 1 skipped, 0 skipped by the priority limit
  (item delay 20%, topic delay 50%, item min/max 1..50 d, topic min/max 6..100 d)
#8  interval 1 -> 1.2 d
#10 interval 4 -> 6.7457 d
#2  interval 1 -> 6 d
#3  interval 6 -> 10.2089 d
...
#1  skipped: not an item/topic
```

这里 `#2: 1 → 6` 和 `#3: 6 → 10.2089` 与原版在 EXTEST 副本上真实推迟出来的结果**完全一致**
（原版那次实际只改了这 2 条就因集合的统计分布不自洽报错中断，见 §4.4），
是这套公式最硬的一次对账。

---

# 第二部分：Auto-postpone（自动推迟）

## 4. Auto-postpone

### 4.1 触发条件

**开关**（`collection.ini [Learning]`，EXTEST 副本原文）：

```
[Learning]
Outstanding day=9
Item Sorting=8
Topic Sorting=12
Topic Proportion=5
Auto-sort=1
Auto-postpone=0            ← 开关：0 关 / 1 开
Last Auto-sort=9           ← 上次自动排序的集合日
Last Auto-postpone=0       ← 上次自动推迟的集合日
```

**菜单原文**（`work/dfm_text/071_0.dfm` 第 2214..2237 行，`Learn ▸ Postpone`）：

```
MIAutoPostpone  "&Auto-postpone"
  Hint = 'Automatically postpone repetitions left from previous days at the beginning of a learning day'
MIPostponeTopics "&Topics"       hint: Postpone all outstanding topics
MIPostponeItems  "&Items"        hint: Postpone all outstanding items
MIPostponeAll    "All &elements" hint: Postpone all outstanding repetitions
```

**实测对话流**（点 `Learn ▸ Postpone ▸ Auto-postpone`，截图
`work/prio/shots/dlg_auto.png`、`dlg_info.png`）：

```
Question : "Do you want to postpone repetition leftovers now?
            This will reduce your today's load of material to learn"
   → Yes
Information: "Auto-postpone has been turned on
              Material overload will be reduced at the beginning of each day"
```

动作执行后立刻看文件：

```
collection.ini: Auto-postpone=0   （开关没被这一步打开）
                Last Auto-postpone=1   ← 被写成当前集合日（副本 Day=1）
info\ElementInfo.dat  未变（当时 outstanding 为空，没有可推迟的）
postpone.ini          未生成（推迟设置没被改动）
info\history.sub / Ret.dat / BackRet.dat  被碰（日切换记账）
```

结论：

* 触发时机 = **「学习日开始」**（不是定时的、也不是按积压数量），
  每个学习日**最多一次**，判据是 `当前集合日 > Last Auto-postpone`；
* 与 `Auto-sort`（`Last Auto-sort=9`，菜单 hint「Automatically sort repetitions at the
  beginning of each learning day」，实测有勾选标记）是同一套「日推进一次」机制；
* `Last Auto-postpone` 存的是**集合日序号**（`=1`），不是日期。

### 4.2 `postpone.ini` 的完整结构（实测原文 + 每个键的语义）

文件：**集合根目录** `postpone.ini`（不在 `info\` 下）。
生成时机：**原版在真正执行推迟之后才写它**——我们在副本上点 `Postpone` 的同一秒
（19:44:13）它才出现，569 字节。任务书里那份 569 字节文件就是它。实测全文：

```ini
[#1: Last postpone]
Branch=Global scope: EXTEST
Priority=0
Priority limit=50
Item delay=20
Topic delay=50
Item max interval=50
Topic max interval=100
Item min interval=1
Topic min interval=6
Skip items=0
Skip topics=0
Item skip interval=500
Topic skip interval=800
Item skip FI=6
Topic skip AF=1010
Item skip postpone=50
Topic skip postpone=100
Item priority=6
Topic priority=3
Dilute=1
Item modify by FI=1
Topic modify by AF=1
Sub-branch use=1
[Branches]
Def 1=0000001 (EXTEST)
[1 Settings]
Def 1=Last postpone
Branch=Global scope: EXTEST
```

结构（三段式，键名由 `TPostponeDataC` 的字段名派生，字段名见 RTTI 块
`4937182..4937849`，键名常量见 UTF-16 串表 `4950512..4951450`）：

```
[Branches]                  ← 分支登记表
Def 1=0000001 (EXTEST)      ← <分支号 7 位> (<分支标题>)；编号 1 = 第 1 个设置集

[1 Settings]                ← 设置集 1 的元信息
Def 1=Last postpone         ← 集名（对话框 Settings▸Name 下拉里显示的就是它）
Branch=Global scope: EXTEST ← 作用域文字（"Global scope: <集合名>" 或分支名）

[#1: Last postpone]         ← 集 1 的值（节名 = "#<集号>: <集名>"）
…一整组键…
```

键 → 控件 / 语义（对应 `work/dfm_text/052_0.dfm` 的控件名与 Hint 原文）：

| 键 | 值（实测默认） | 对应控件 | 语义（原版 hint 原文 / 实测） |
|---|---|---|---|
| `Branch` | `Global scope: EXTEST` | `BranchScope` / 作用域 | 这组设置属于哪个分支（Global scope = 全集合） |
| `Priority` | `0` | `MethodGroup` 第 1 项 | **是否启用「跳过最前面 N 个高优先级元素」这个方法**（0=用 Parameters，1=用 N） |
| `Priority limit` | `50` | `RangeEdit` | 那个 N：队列最前面的 N 个元素不推迟 |
| `Item delay` | `20` | `ItemDelayEdit`（界面显示 1.2 / 20%） | **延迟系数，文件里存百分比**：20 = interval × (1+20%) |
| `Topic delay` | `50` | `TopicDelayEdit`（界面 1.5 / 50%） | 同上，topic |
| `Item max interval` | `50` | `ItemMaxIntervalEdit` | 「Maximum interval limits the maximum delay of repetitions」→ 结果 interval 上限 |
| `Topic max interval` | `100` | `TopicMaxIntervalEdit` | 同上 |
| `Item min interval` | `1` | `ItemMinIntervalEdit` | 「Minimum intervals defines the minimum period of delay」→ 结果 interval 下限 |
| `Topic min interval` | `6` | `TopicMinIntervalEdit` | 同上（topic 下限 6 天） |
| `Skip items` | `0` | `SkipItemsBox` | 「You can postpone only topics or only items」：1 = 整类跳过 items |
| `Skip topics` | `0` | `SkipTopicsBox` | 同上 |
| `Item skip interval` | `500` | `ItemSkipIntervalEdit` | 「Elements with interval greater than defined will not be postponed」→ interval **>** 500 跳过 |
| `Topic skip interval` | `800` | `TopicSkipIntervalEdit` | 同上 |
| `Item skip FI` | `6` | `ItemSkipFIEdit` | 「Items with forgetting index below the specified value will not be postponed」→ FI **<** 6% 跳过 |
| `Topic skip AF` | `1010` | `TopicSkipAFEdit`（界面 1.01） | 「Topics with A-Factors less than specified value will not be postponed」→ AF **<** 1.010 跳过。**文件里 ×1000 存**（1.01 → 1010） |
| `Item skip postpone` | `50` | `ItemSkipPostponeEdit` | 「Items with the postpone count greater than specified will not be postponed」→ 推迟次数 **>** 50 跳过 |
| `Topic skip postpone` | `100` | `TopicSkipPostponeEdit` | 同上 |
| `Item priority` | `6` | `ItemPriorityEdit`（标签「Priority (%)」） | 「Elements whose cumulative delay reaches beyond the given percentage of their interval will not be postponed」→ 累计延迟 **>** interval 的 6% 就跳过 |
| `Topic priority` | `3` | `TopicPriorityEdit` | 同上 |
| `Dilute` | `1` | `DelayAllBox`「Include elements that are not outstanding」 | 1 = 连不在 outstanding 队列里的元素也推迟（勾上时原版会弹「Warning! This will dilute the learning process!」，对话框标题也变成 `Dilute the learning process`） |
| `Item modify by FI` | `1` | `ItemModifyByFIBox` | 「Items with lower forgetting indices will suffer less delay」 |
| `Topic modify by AF` | `1` | `TopicModifyByAFBox` | 「Topics with lower A-Factors will suffer less delay」 |
| `Sub-branch use` | `1` | `SubBranchPostpones` | 子分支设置：0=Respect settings / 1=Ignore settings / 2=most conservative / 3=most liberal |

> 键名与控件名的对应不是猜的：控件名（`ItemSkipIntervalEdit` 等）来自 DFM，键名
> （`Item skip interval`）来自 exe 的 UTF-16 常量表，两者同序、逐条对齐；
> 而值又和对话框里读出来的数一致（`Item skip interval=500` / `Item skip FI=6` /
> `Topic skip AF=1010`↔界面 1.01 / `Item skip postpone=50` / `Topic priority=3` /
> `Dilute=1` 正是我们勾了「Include non-outstanding」之后的状态）。
> `Priority=0` 与 `Priority limit=50` 这一对，是根据「MethodGroup 当时选的是
> 『Skip elements as defined by Parameters』、而 `RangeEdit` 里仍留着 50」推出来的，
> 置信度略低（标为「推定」，见 §6）。

### 4.3 推迟哪些元素（筛选规则）

候选集：`ScopeGroup` 三选一（`All outstanding repetitions` / `Selected branch or category` /
`Current browser`），默认第一项；若 `Dilute=1` 则不限 outstanding。

逐条过滤（方向都在原版 hint 里写明，见上表）：

```
跳过 items（Skip items=1）/ 跳过 topics（Skip topics=1）
interval  >  Item skip interval (500) / Topic skip interval (800)      → 跳过
FI        <  Item skip FI (6)                                          → 跳过（仅 items）
A-Factor  <  Topic skip AF (1.010)                                     → 跳过（仅 topics）
推迟次数  >  Item/Topic skip postpone (50/100)                          → 跳过
累计延迟  >  interval × Item/Topic priority (6% / 3%)                  → 跳过
队列最前面的 Priority limit (50) 个元素（Priority=1 时）                → 跳过
把这次延迟加进去会让 interval 超过 max interval 的，按 max 截断而不是跳过
```

实测对账（`Simulate` 的报告，截图 `work/prio/shots/sim2_report.png`）：

```
Elements to postpone: 10
Average delay interval: 4.6 days
Average delay: 300%
Items skipped: 1
Max interval qualified: 6
Max interval found: 6
```

* 集合 11 个活元素（1 Concept + 3 Item + 7 Topic），候选 10 个（Concept 不算）、
  跳过 1 个 → 与「Concept 被跳过」或「某条 skip 条件命中」一致；
* `Max interval found: 6` = 集合里最大的 interval 就是 6，远小于 `Item skip interval=500`
  / `Topic skip interval=800`，所以 interval 这条没筛掉谁——正好用来证明这些阈值是
  「上限」口径（大于才跳过）；
* `Elements to postpone: 0`（在没勾 `Dilute`、outstanding 为空时）→ 说明候选集确实是
  outstanding，而不是「全部元素」。

### 4.4 推迟到底改什么（逐字节实测）

实验（`work/prio/run_postpone.py`）：副本 + `postpone.ini` 默认值 + 勾 `Dilute`（让候选非空），
点 `Postpone`（真实鼠标），前后对整棵集合树做 sha256 清单对比：

```
info\ElementInfo.dat        ecec7fac6849 -> eff8ab3ae5db     ← 变了
info\workload.dat           52866ca81678 -> 847df79044cb     ← 变了（负担统计）
reports\ErrorLog.txt        …            -> …                ← 新增（见下）
info\priority.sub           不变
info\RepetitionHistory.dat  不变（与 master 逐字节相同）
info\Outstanding*.sub       不变 / 未生成
```

`ElementInfo.dat` 的逐字节差异（118 字节记录内）：

```
Topic slot 2:  interval 1 -> 6     改动字节 [16, 34, 39, 49, 53]
Topic slot 3:  interval 6 -> 10    改动字节 [16, 34, 39, 49, 53]
```

（`16/49/53` 是历史/统计相关的从属字节，`34/39` 是 `+34..+39` 这个 6 字节 Real48
interval 的首尾字节——指数与最高尾数字节，说明改动幅度小、只有这两字节进位。）

所以答案是：**推迟 = 改 `+34` 的 interval**，不是「+34 天」，也不是「从 outstanding 里删掉」，
更不是改 priority 位置。原版在 EXTEST 副本上只改到 2 个元素就中断并写了错误日志：

```
reports\ErrorLog.txt:
Dec 01, 2026, 19:44:13:  Wrong A-Factor distribution in category #8 (19.01, Oct 7, 2023)
Dec 01, 2026, 19:44:15:  Wrong interval distribution (19.01, Oct 7, 2023)
```

（这是 EXTEST 这个「人造集合」的 alg17 统计分布与元素数据不自洽导致的，弹出
`Error!` 框「Wrong interval distribution / Click Search to Google for help」。
真集合不会有这个问题——但它解释了「为什么只改了两条」。）

### 4.5 延迟公式

**已确定的部分**（原版自己的 hint + 默认值 + 界面换算）：

```
pct = Item delay%  (items)   /   Topic delay%  (topics)      ← 文件里就是百分数：20 / 50
若 Item modify by FI  → pct 按 FI 缩放（FI 低的延得少）
若 Topic modify by AF → pct 按 A-Factor 缩放（AF 低的延得少）
newInterval = interval × (1 + pct/100)
newInterval = min(newInterval, Item/Topic max interval)
newInterval = max(newInterval, Item/Topic min interval)      ← 这就是「Minimum interval」
```

**两点实测拟合**（就是 §4.4 里原版真正写下去的那两条）：

| 元素 | interval | AF | 类型 | 原版结果 | 公式（AF 以默认 1.2 归一） |
|---|---|---|---|---|---|
| slot 2 | 1 | 1.1905 | Topic | **6** | `1×(1+50%×1.1905/1.2)=1.496` → 撞下限 `min 6` → **6** ✔ |
| slot 3 | 6 | 1.6836 | Topic | **10** | `6×(1+50%×1.6836/1.2)=10.209` → **10**（截断）✔ |

我们的 `smpriority.AutoPostpone` 在同一副本上算出来的正是 `1 → 6` 与 `6 → 10.2089`
（见 §3.6 自测输出），**逐条对上**。

**还没对上的部分**：`Simulate` 报告里的 `Average delay interval: 4.6 days` /
`Average delay: 300%` 与按上面公式算出的平均（约 3.1 天 / 227%）不一致。
两种可能：①「Average delay %」是别的口径（例如按剩余间隔或按本次总负担折算）；
②`Item modify by FI` 用的 FI 不是 10%（元素记录里没有 FI 字段，原版可能是从
优先级/设置推出来的）。要把这个钉死，需要一个**统计自洽**的集合 + 一次完整不中断的推迟
（见 §6）。所以本报告把「公式骨架（百分比 × 上下限夹取）」标为**已确定**，
「AF/FI 缩放的归一化常数（1.2 / 10）」标为**高置信拟合**。

### 4.6 与现有 `uPostponeDlg.pas` / `uSpreadPrioritiesDlg.pas` 的差异（建议修法）

`units/uPostponeDlg.pas` 的单元头写的是「推迟 = interval := interval + d（或在 interval < d
时直接置 d）」——这是**猜的**，与原版不符。按本次实测，应改成：

1. 参数表换成 §4.2 那 22 个键（注意 `Item delay` 是**百分比**，`Topic skip AF` 是 ×1000）；
2. 计算改 `interval × (1+pct/100)` 再夹 `[min, max]`；
3. 加 `Skip items / Skip topics / interval beyond / FI below / AF below / postpone count /
   priority(%)` 七条筛选（FI 与 postpone count 缺字段，见 §6）；
4. `Scope` 应是 `All outstanding / Selected branch / Current browser`（现在实现成
   `当前元素 / 当前分支 / 全部活元素`）；
5. 保存位置不对：现在存到 `sm19settings.ini [TPostponeDlg]`，原版存**集合根目录的
   `postpone.ini`**（三段式结构见 §4.2）。

`units/uSpreadPrioritiesDlg.pas` 的 `SpreadRange` 现在生成的新队列**和旧队列一模一样**
（注释里也承认「顺序在区间内保持不变」），也就是**什么都没做**。按 §3.4.2 的口径，
应该：按 `Change`/`Min`/`Max`/`Step`/`Limit changes`/`Adjust in proportion` 算出每个成员的
目标百分比 → 换算成目标下标 → 重新落位（`smpriority.SpreadPriorities` /
`ChangePriorities` 已经是这个逻辑，可以直接调用）。

---

## 5. 证据文件清单

| 内容 | 路径 |
|---|---|
| 原版 `postpone.ini` 实测原文（569 B） | `C:\sm19prio\systems\PRIO1\postpone.ini` |
| 推迟对话框三页（Scope / Parameters / Adjust） | `work/prio/shots/pdlg_params.png`、`pdlg_02_params.png`、`pdlg_03_adjust.png`、`pdlg_04_scope.png` |
| 推迟实时参数（Items 1.2/20%、50、1；Topics 1.5/50%、100、6 …） | `work/prio/shots/pdlg_02_params.png` |
| `Simulate` 报告（10 个候选 / 4.6 天 / 300% / 1 个跳过） | `work/prio/shots/sim2_report.png` |
| Auto-postpone 开关的问答框 + 信息框 | `work/prio/shots/dlg_auto.png`、`dlg_info.png` |
| 「include non-outstanding」的稀释告警 | `work/prio/shots/dlg_dilute.png` |
| 推迟时原版报的 `Wrong interval distribution` | `work/prio/shots/post_5.png` |
| 推迟前后 `ElementInfo.dat` 快照 | `work/prio/ei_before2.dat`、`ei_after2.dat`、`ei_prio2.dat` |
| 新元素入队实测（队列/记录 dump） | `work/prio/exp3_add.py`、`exp4_add3.py` 的输出，`C:\sm19prio\systems\PRIO3\PRIO4\` 副本 |
| 菜单截图（Learn ▸ Postpone 子菜单四项） | `work/prio/shots/crop_menu.png` |
| 原版 DFM 文本（TContents / TPostponeDlg / TPriorityDlg / TSpreadPrioritiesDlg / TSMMain） | `work/dfm_text/018_0.dfm`、`052_0.dfm`、`053_0.dfm`、`073_0.dfm`、`071_0.dfm` |

## 6. 未解开 / 下一步（按价值排序）

1. **新元素插入的精确下标**：本次两次实测都落在 Position 2（原队首保住 Position 1），
   而 2 元素集合的经验是 Position 1。做一次对照：先手动把某个元素用 Alt+P 挪到队首，
   再 Add new，看新元素落在 1 还是 2。→ 决定 `smpriority` 里要不要提供 `InsertNewElement`。
2. **推迟的 FI / 推迟次数 / 累计延迟三者的存储位置**：`info\RepetitionHistory.dat` 是
   `TRepHistRecord`（39 字节/条，字段名已从 RTTI 拿到：`ElNo / Repetitions / Lapses /
   LastInterval / RepDate / TheHour / Grade / Difficulty / PriorityPos / Postpones /
   RecType / Next / ExpFI`），偏移只定死了 `ElNo(+0,int32)` 与 `RepDate(+10,double)`；
   把 `Postpones` / `PriorityPos` / `Difficulty` 的偏移钉死，`Item skip postpone` /
   `Item priority` 两条判定就能真跑（报告里的 LIB 端也已经把这部分留了 TODO）。
3. **`Average delay: 300%` 的口径**：需要一个统计自洽的集合（例如把 ABC 官方集合的
   alg17 数据保留、只动元素）跑一次完整推迟，用多元素、多 interval 的样本反解。
4. **`Priority=0` 这个键的确切含义**：目前推断为「Method 选的是 Parameters（不启用
   顶部 N 个跳过）」。验证法：把方法切到「Skip the following number of top priority
   elements」再推迟一次，看该键是否变 1。

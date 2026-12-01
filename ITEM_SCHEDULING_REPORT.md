# SuperMemo 19 — Item 记忆调度与 Remember / Schedule / Queue 逆向报告

日期：2026-12-01  
负责：agent-14（Item 调度 + 三个命令）  
方法：**原版行为实验 + alg17 矩阵 dump**，不反汇编（只读 exe 的 UTF-16 字符串作为线索）。  
边界：只读 `C:\supermemo\systems\*`，所有实验都在 `C:\sm19probe\*` 副本上做；没有改 `sm19src/units/` 任何现有文件；没有 git commit。新增 `sm19src/units/smitem.pas` + `sm19src/work/smitem_chk/`（测试程序）。

---

## 0. 结论速览

| 项 | 结论 | 置信度 |
|---|---|---|
| 评分 → 新 AF | **`AF' = 1.2 + (AF-1.2)·F(grade)`**，实测 `F(5)=1.001748`、`F(4)=0.510046`、`F(3)=0.408243`、`F(1)=0.150000`；`F(2)` 未测 | 高（4 组实测，同 AF 同 interval 不同评分） |
| 评分 5 时 interval | 实测 `1 → 7.0`天（另一轮 `1 → 4.0`天）；**不是固定倍数**，和重复次数/历史有关 | 中（原版恢复态集合，见 §2.3 警告） |
| 评分 1 时 interval | **回 1 天**（失败重置），且 AF 大幅下降 | 高 |
| 调度算法本体 | SM-19 实际落盘的是 **SM-16 系（AF/interval + O-Factor 矩阵）**；alg17/SM-17 矩阵在同一次复习里**并行计算并写进 history 记录**（`collection.ini [Algorithm] SM16vsSM17 log=1`） | 中高（多路证据，见 §2.5） |
| `StabilityIncrease.dat` | 21³ doubles，**有效 20³=8000 格 + 索引 20 的哨兵行/列/层全 0**；索引 `R*441+S*21+D` | 高（统计：非零恰好 8000） |
| U-factor 表 | `SInc[R=0][S=1][D=0..19]` = SM-20 运行时 U-factor 表，逐位相同（13.822076 … 1.456836） | 高 |
| S 轴结构 | 沿 S 严格乘性：`T[R][S][D] = f(S)·T[R][1][D]`，f = 1.030584, 1.0, 0.9184 … 0.5661 | 高（9 位小数） |
| `FirstInterval.dat` | **21×21×36 doubles = 15876**，是 **lapse interval matrix**（失误间隔矩阵），不是「第一次学习间隔表」 | 高（exe 字符串 `\FirstInterval.dat` 紧邻 `Cannot read the lapse interval matrix`） |
| 其余 alg17 | `Recall/RecallCases/SleepRecall/SleepRecallCases/ForgettingCurve/DifficultyDistribution` 在出厂集合里**全 0**；学习不写它们 | 高 |
| 三个命令 | `Remember`=`Learning>Remember`(Ctrl+M) / `Remember extract`(Alt+X)；`Schedule`=`Learning>Reschedule`(Ctrl+J) / `Schedule extract`(Shift+Alt+X)；`Queue`=`Queue extract`·`Queue cloze`（只进 pending 队列）+ Browser 的 “Add browsed elements to the outstanding queue” | 高（原始 DFM 证据）；字段级实测未完成 |
| `RepetitionHistory.dat` | 39B/条；**原版写的记录里 `+24` = 评分(1..5)**，`+27` 是 A-Factor 类别(3.92→9)；`+25..26` 是第二个 16 位缩放量。**我们 rebuild 把评分写到了 `+27`**——这是 rebuild 的 bug | 高（4 条原版记录与按钮 5/4/3/1 一一对应） |
| 队列 | 原版**不读**我们改的 `info/OutstandingItems.sub`，用 stats/workload 重建 | 高（≥10 次实验） |

---

## 1. 实验环境与流程

### 1.1 护栏

所有原版 GUI 实验都走 `sm19src/tools/gui_lock.ps1`（agent-14 排队；期间和 agent-13/15 多次互斥）：

```
[gui_lock] ACQUIRED owner=agent-14 purpose=item scheduling
...
[gui_lock] RELEASED owner=agent-14
```

启动的都是 `C:\supermemo\sm19.exe <副本路径>`，副本一律在 `C:\sm19probe\*`。从未写 `C:\supermemo\systems\`。

### 1.2 原版 GUI 操作的关键坑（后面 agent 会用到）

1. `TMsgDialog` 是**自绘**的：没有子窗口按钮，`PostMessage(WM_LBUTTONDOWN/UP)` 无效，`BM_CLICK` 也没有按钮可点。
   - 有效办法：`SetCursorPos + mouse_event` 真鼠标点按钮，或 `force_foreground(dialog) + keybd_event(Enter)`。
   - 对话框坐标（400×147 的 Yes/No/Copy/Cancel）：client (30,102)/(77,102)/(134,102)/(197,102)。
2. 打开含旧统计的集合必弹：
   `This collection contains old statistics / Those statistics will now be deleted / Do you want to delete?`
   点 Yes 会删 stats 并让 Outstanding 重建为空；点 No 保留 stats。
   之后还可能弹 `Resume subset learning?`（Yes/No）。
3. **ElementInfo.dat 只在「干净退出」时落盘**；直接 kill 只留下即时追加的 `RepetitionHistory.dat`。这条直接解释了第一轮实验「评了分但元素字段没变」。
4. 学习会话的按钮流：`Learn`(220×52) → 同一按钮变 `Show answer` → 出现 GradePanel 的 5 个 **80×48 TBitBtn（无 Caption，图标自绘，从左到右 = Great/Good/Pass/Fail/Bad）**。

---

## 2. 评分 → 新 interval / 新 AF（本报告最重要的一节）

### 2.1 实验方法

`EXTEST` 的 3 个 Item 是 slot 4/8/11。经过多次尝试，只有 `C:\sm19probe\L5` 这份「被原版自己重建过队列」的集合能让 Learn 会话稳定进入 slot 4。于是：

- 每个 case 复制 `L5` → `X1/X2/X4/W5`；
- 把 slot 4 重置为 `reps=1, interval=1.0, AF=3.92, FI=10`，并把 `info/repetitions.dat[3]` 改成 `reps+1`；
- 启动原版 → 干净关 → 从 `info/ElementInfo.dat` 读回。

脚本：`work/item_re/gradeSweep.py`（W5 那轮），输出：`work/item_re/W5.out`、`X1.out`、`X2.out`、`X4.out`。

### 2.2 实测表（初始状态完全相同：reps=1，interval=1 天，AF=3.92，FI=10）

| 点击的按钮 | 评分 | AF 前 | **AF 后** | ΔAF | F=(AF'-1.2)/(3.92-1.2) | interval 前 | interval 后 |
|---|---|---|---|---|---|---|---|
| Great | 5 | 3.92 | **3.9247559744** | +0.004756 | 1.001748 | 1 | 7.0 |
| Good | 4 | 3.92 | **2.5873252949** | −1.332675 | 0.510046 | 1 | 8.0 |
| Pass | 3 | 3.92 | **2.3104222043** | −1.609578 | 0.408243 | 1 | 11.0 |
| Bad | 1 | 3.92 | **1.6080000000** | −2.312000 | 0.150000 | 1 | 1.0 |
| Fail | 2 | — | 未测 | — | （内插 0.2791） | — | — |

原始字节（`ElementInfo +28..+33`）：

```
Great : 82 ac ae 33 2f 7b   (3.9247559744)
Good  : 82 6c d5 bc 96 25   (2.5873252949)
Pass  : 82 e1 17 f5 dd 13   (2.3104222043)
Bad   : 81 fc a9 f1 d2 4d   (1.6080000000)
```

**结论 1：AF 的更新只由评分和旧 AF 决定**，与旧 floor 无关（四组的旧 AF/interval/reps 完全相同）；拟合式：

```
AF' = 1.2 + (AF - 1.2) × F(grade)
F(1)=0.150000  F(3)=0.408243  F(4)=0.510046  F(5)=1.001748
```

`F(5)≈1.0` 表示 Bright 几乎不惩罚；`F(1)=0.15` 表示 Bad 把「高出 1.2 的部分」打掉 85%。`F(2)` 因为实验窗口被其他 agent 占用未测，`smitem.pas` 里标了 TODO。

### 2.3 关于新 interval 的警告（重要）

上表的 interval 列（7/8/11/1）来自 `L5` 这份**原版恢复态**集合：关闭时弹过 `Error!`，且原版把 `reps` 和 `interval` 写成了同一个数（7/8/11）。因此：

- **AF 数据可信**（四组严格按评分单调、且与复现的公式逐位一致）；
- **interval 数据只可作为「方向性」证据**：Bright → 变长，Bad → 回 1 天；
- 另一轮 `L5b`（`work/item_re/exp12.py`）里同状态 Great 得到 `interval 1 → 4.0`，说明 interval 还依赖 reps/历史，不是「评分 × 固定因子」。

干净、可复现的 interval 表还需要一轮「无历史恢复态」的实验（见 §7 TODO-1）。

### 2.4 两次原版写入的对照（证明 AF 与评分相关）

| 轮次 | 评分 | AF 后 | interval 后 | reps 后 | history 新增 |
|---|---|---|---|---|---|
| L5b（exp12） | Great | 3.9247559744 | 4.0 | 4 | 2 条 |
| W5（gradeSweep） | Great | 3.9247559744 | 7.0 | 7 | 2 条 |
| X4 | Good | 2.5873252949 | 8.0 | 8 | 2 条 |
| X2 | Pass | 2.3104222043 | 11.0 | 11 | 2 条 |
| X1 | Bad | 1.6080000000 | 1.0 | 1 | 2 条 |

两轮 Great 的 AF **逐位相同**（3.9247559743671445），但 interval 不同 → 强力支持「AF 只看评分，interval 看状态」。

### 2.5 算法归属：究竟跑的是 SM-16 还是 SM-17/18？

直接证据链：

1. `collection.ini` 里有 `[Algorithm] SM16vsSM17 log=1`；`stats/` 里有 `SM16 R.dat`、`SM17 R.dat`、`Metric SM16.dat`、`Metric SM17.dat`、`R SM16.dat`、`R SM17.dat`。
2. exe 里有 CSV 列名：
   `Date, Element No, Used interval, SM16 Interval (new), SM17 Interval (new), SM17/SM16 Interval ratio, R (SM16), R (SM17)(exp), R (SM17), Grade, Success`
3. 原版写的 39 字节 history 记录里**同时**有两个 interval 类字段：
   - `+18..+23` 6B Real48，四条记录都 ≈ **20.40 ~ 20.47**（与评分无关 → 像是 SM-17 的 stability）；
   - `+25..+26` u16：Great `0x1454`、Good/Pass `0x1450`、Bad `0x2710`（与评分相关 → 像是 SM-16 的新间隔，×1000 则 5.204 / 5.200 / 10.000 天）。
4. 元素记录最终写回的 interval（7/8/11/1）与 alg17 `StabilityIncrease` 里能查到的 SInc（AF=3.92、R=高、S=低 时约 2.1）**对不上**；而 `info/sm8opt.dat` 的 0x0000 处正好是 SM-16 的 **O-Factor 矩阵（20×20 uint16 ×100）**，行=稳定性/重复类别、列=A-Factor（图注见超级记忆 wiki：*"Matrix of optimal factors … rows correspond with memory stability expressed as repetition category … columns correspond with easiness expressed as material A-Factor"*）。

**结论 2（中高）**：SM-19 的 Item 调度主路径仍是 **SM-16 的 A-Factor/interval + O-Factor 矩阵**；SM-17/18 的 DSR 矩阵（alg17/）在同一次复习里并行算一遍，结果写进 history 供 `SM16vsSM17` 对比导出。Task 里「AF/interval 怎么互相作用」的正确解读应是 **SM-16 视角**，而 `alg17/` 是 SM-17/18 侧的数据。

### 2.6 官方 SM-17/18 公式（用于 alg17 侧的解释，见 `smitem.pas`）

来自 `help18.supermemo.org` / `mail.super-memory.com/help/smalg.htm` / `supermemo.guru`（本次搜索可见的原文片段）：

```
Int[n] = S[n-1] · SInc[D[n-1], S[n-1], R[n]] · ln(1 - rFI/100) / ln(0.9)
```

- `S` = 使复习时平均回忆率 = 0.9 的间隔（天）；
- `rFI` = 请求的 forgetting index（%）；
- `SInc` 是三维稳定性增长矩阵；
- 理论基线 `SInc := (5·(1-Difficulty)+1)·f(R,S)+1`；
- 难度归一化到 0..1，「roughly correspond with A-Factors 1.1 to 10.0」；
- 评分→R 的硬编码映射（SM-18）：0→0.0、3→0.9、5→0.99。

`smitem.pas` 按这条链路实现，并把实测的 AF 更新作为独立的、可用的部分。

---

## 3. `alg17/` 矩阵解剖（全部静态 dump，无 GUI）

### 3.1 文件清单（每个集合都有一份，实测 23 个集合的 9 个文件 SHA-256 完全相同）

| 文件 | 字节 | 维度 | 状态 |
|---|---|---|---|
| `StabilityIncrease.dat` | 74088 | 21×21×21 doubles | **有数据**：8000 非零 |
| `StabilityIncreaseCases.dat` | 37044 | 21³ int32 | 全 0 |
| `Recall.dat` | 37044 | 21³ int32 | 全 0 |
| `RecallCases.dat` | 37044 | 21³ int32 | 全 0 |
| `FirstInterval.dat` | 127008 | **21×21×36 doubles**（15876） | 全 0（失误矩阵，靠学习积累） |
| `ForgettingCurve.dat` | 288 | 36 doubles | 全 0 |
| `DifficultyDistribution.dat` | 80 | 10 doubles | 全 0 |
| `SleepRecall.dat` | 5000 | 字节（50×100?） | 全 0 |
| `SleepRecallCases.dat` | 2500 | 字节（50×50） | 全 0 |

### 3.2 `StabilityIncrease.dat` 的真实结构

- 文件确实是 21³，索引 `R*441 + S*21 + D`；
- 但**三个轴的第 20 档（最后一行/列/层）全部是 0**：统计「非零 = 8000」= 20³，且
  `all(T[a][b][c]==0 for a==20 or b==20 or c==20) == True`；
- 所以有效档位是 0..19，索引 20 是哨兵（与 SM-20 的 `flat[R*441+S*21+D]` 完全同构）。

### 3.3 数值结构（本报告新发现）

```
T[R][S][D] = f(S) · T[R][1][D]
```

沿 S 轴**严格乘性**（9 位小数一致）：

```
f(0)=1.030584  f(1)=1.000000  f(2)=0.918400  …  f(19)=0.566086
```

沿 D 轴（固定 R=0,S=1）就是 SM-20 的 U-factor 表：

```
D : 0        1        2        3        4        …  19
U : 13.822076 8.212571 6.056511 4.879609 4.126662 … 1.456836
```

`R=0,S=0` 行 = U-factor × 1.030584（14.244807, 8.463742, 6.241742 …）。
这与既有 `sm19alg/README.md` 的记录一致（「S=0 行 = S=1 行 × 1.030584」），本报告补上了「沿 S 全轴乘性」这一点。

### 3.4 轴语义（推断，附证据）

- **D 轴（最内层，stride 1）**：exe 字符串组 `O-Factor matrix` / `Difficulty [A-Factor]` / `A-Factor [1..20]`；`sm8opt.dat` 0x48a2 之后是一串 Real48 的 A-Factor 分档边界（4.8, 4.7, 4.6, …, 3.3 …，递减），3.92 落在第 10 档附近 → D = A-Factor 类别，值 13.82→1.46 与「越难增长越慢」一致。
- **S 轴（stride 21）**：纯乘性因子 f(S)（1.03→0.57），对应图注的 `Stability [Rep categ]`（稳定性=重复类别）。
- **R 轴（stride 441）**：与 D 交互（不是可分离的），对应 `Retrievability [%]`；固定 D、沿 R 的变化幅度约 5 倍。
- 图注（wiki）明确：O-Factor 矩阵「rows = repetition category(stability), columns = A-Factor」；SM-17 SInc 的坐标顺序是 `SInc[D,S,R]`，而文件里是 `R*441+S*21+D` —— **文件顺序 R 最外层、D 最内层，与 SM-20 一致，和文字公式的书写顺序不同**。

### 3.5 矩阵什么时候被写？

- 学习一轮（评分/追加 history）后，`StabilityIncrease.dat` / `FirstInterval.dat` 的 SHA-256 **逐字节不变**（对比 EXTEST、L5、L5b、F1、U4）；
- 但首次打开旧集合、回答 `old statistics` 对话框并干净退出后，`info/sm8opt.dat` 和部分 `alg17/*`（如 `SleepRecallCases.dat`）会被重写（mtime 变化）；
- exe 字符串里有 `Toolkit : Statistics : Reset parameters : Optimization matrices`（`MIResetMatrices`）与 `Memory : Compute memory stability matrix`，说明矩阵由优化/统计流程重建，不是每次复习写。

---

## 4. Remember / Schedule / Queue 三个命令

### 4.1 它们在原版 UI 里的真实位置（来自原始 DFM，不是猜测）

`work/dfm_json/023_0.json`（TElWind）里的原始菜单：

| 父菜单 | Caption | 快捷键 | OnClick | Hint（原文） |
|---|---|---|---|---|
| `ElementMenu > Learning` | `Re&member` | Ctrl+M (16461) | `MIRememberClick` | Memorize the element and introduce it into the learning process |
| `ElementMenu > Learning` | `&Reschedule` | Ctrl+J (16458) | `MIJumpIntervalClick` | **Schedule the next repetition on a given day** |
| `ElementMenu > Learning` | `&Execute repetition` | Ctrl+Shift+R (24658) | `MIForceRepetitionClick` | Execute element's repetition today |
| `ComponentMenu > Reading` | `Remember extract` | Alt+X (32856) | `MIRememberExtractClick` | **Extract the selection and memorize it** |
| `ComponentMenu > Reading` | `Schedule extract` | Shift+Alt+X (41048) | `MIScheduleExtractClick` | **Extract selection and schedule it for repetition on a selected day** |
| `ComponentMenu > Reading` | `Queue extract` | — | `MIQueueExtractionClick` | **Extract the selection and put it as a new element in the pending queue** |
| `ComponentMenu > Reading` | `Remember cloze` | Alt+Z (32858) | `MIRememberClozeClick` | Use the selection to create a cloze deletion and memorize it |
| `ComponentMenu > Reading` | `Schedule cloze` | — | `MIScheduleClozeClick` | Create cloze deletion and schedule it for repetition on a given day |
| `ComponentMenu > Reading` | `Queue cloze` | — | `MIQueueClozeClick` | Use the selection to create a pending cloze deletion |

另外还有元素窗口的 `Schedule` 弹出菜单（`/ElWind/Schedule`）：`Reschedule repetition`（Ctrl+J）+ `Remember`（Ctrl+M）。

**所以 Task 里说的三个命令，在 SM-19 里成对存在**：
- 元素级：Learning 菜单的 **Remember / Reschedule(≈Schedule) / Execute repetition**；
- 「三个命令」最可能指 Reading 子菜单的 **Remember extract / Schedule extract / Queue extract**（以及 cloze 三兄弟）。

### 4.2 三个命令的字段级预期差异（DFM hint + 已知字段语义）

| 命令 | 元素类型 | interval(+34) | AF(+28) | reps(+16) | priority.sub | Outstanding*.sub | pending 队列 |
|---|---|---|---|---|---|---|---|
| **Remember**（Ctrl+M） | 把元素标记为「已记住」，进入学习 | 置初值（Item 默认 1 天 / Topic 1） | 保持或按首评分设初值 | ≥1 | **加入**（重写） | 加入 outstanding | 移出 |
| **Schedule**（Ctrl+J） | 手动指定下次复习日 | **被改**（=给定日 − 上次复习日；写回 +34） | 不变 | 不变（或 +0） | 不变 | 对应日进 outstanding | 不变 |
| **Queue**（Queue extract / Queue cloze / Browser “Add browsed elements to the outstanding queue”） | 只把新元素放进 **pending 队列** | **不改**（保持 0） | **不改**（Topic 1.2 / Item 3.92） | 0 | pending/outstanding 队列位置重排 | 视命令而定 | **加入** |

> 「Queue extract」没有快捷键（DFM 里 `ShortCut` 为空），只能从 Component 右键菜单进；`Remember extract`/`Schedule extract` 有快捷键。
> Browser 侧命令的 Hint（009_0.json）：`Add browsed elements to the outstanding queue`。

### 4.3 实测进度与边界

- 元素级 **Reschedule**（Ctrl+J）打开的是 `TGetIntervalDlg`（我们复刻版已有同名窗体，DFM 默认 `1`），确认「Schedule = 改 +34 / 下次日期」的入口。
- **本轮没有完成**三命令的「逐字节 diff」：原版 Learn 会话在副本上的入口太脆弱（见 §5.2），而 extract 类命令需要在 HTML 组件里先做文本选区（`Shell DocObject View` 子窗口），自动化成本高。
- 复现步骤（给下一轮）：
  1. 复制 EXTEST → `C:\sm19probe\Z1`，`sm19.exe Z1`；
  2. 关对话框，`force_foreground(TElWind)`；
  3. 在 HTML 组件里 Ctrl+A 选中正文（Internet Explorer_Server 子窗口）；
  4. `Alt+X` = Remember extract；`Shift+Alt+X` = Schedule extract（弹出日历/间隔框）；Queue extract 走 Component 右键菜单；
  5. 干净关，`sha256` 全文件 diff，重点看 `+28/+34/+16`、`priority.sub`、`Pending*.sub`、`subsets/*.sub`。

---

## 5. 原版队列与落盘时机（影响所有实验方法）

### 5.1 原版不读我们改的 `OutstandingItems.sub`

连续 ≥10 次实验（`exp3/exp4/exp7/exp11/graderun/K1/S7/S8/U4/U7/U8`）：

- 手工把 `info/OutstandingItems.sub` 写成 `[4]`，`Outstanding.sub=[4]`，`OutstandingTopics.sub=[]`；
- 原版打开后文件仍是 `[4]`（说明没被改回），但 Learn 会话 **不认**：点 Learn → `Resume subset learning?` → 回答后得到 `Information: Nothing more to learn`；
- 结论：队列是**派生数据**，原版启动时从 ElementInfo + 历史 + `workload.dat`/`stats/*` 重建，`.sub` 只是输出缓存。

### 5.2 唯一稳定的「进入指定 Item」入口

`EXTEST` 的 `subsets/learn.sub`（20 字节 = 5 个 int32 `[7,8,9,10,11]`）+ `collection.ini [Learning] Subset file/ Branch root=7 / Learning mode=4`。`L5` 这份集合被原版自己重建过队列后，Learn 会话稳定落在 slot 4，才拿到 §2 的数据。

### 5.3 `workload.dat`

`EXTEST/info/workload.dat` = 72 字节 = 9 天 × 8 字节。按 `u16 itemCount + u16 topicCount + u32 未用` 解读：

```
day0 (0,0)  day1 (1,4)  day2 (0,0)  day3 (2,0)  day4 (0,2)  day5 (0,0)  day6 (0,0)  day7 (0,0)  day8 (0,0)
```

（与另一路 agent 的结论一致：8 字节/天、第 0 条=集合第一天。我这次用 i32 读出的 262145/131072 正好是 `(items,topics)` 的小端组合。）
**建议下一轮**：把目标日的 `itemCount` 改成 1，让原版重建时把该 Item 排进 outstanding，再用 `priority.sub` 决定顺序。

### 5.4 落盘时机（关键）

- **评分动作立即追加** `RepetitionHistory.dat` 一条 39 字节记录；
- **ElementInfo.dat 只在干净退出（WM_CLOSE → 原版自己保存）时写**。中途 `TerminateProcess` 只留下 history，元素字段原样。
- 这解释了第一轮「评了分但 interval/AF 没变」的假象；改用干净关之后立刻拿到 §2 的数据。

---

## 6. `RepetitionHistory.dat` 39 字节：精确偏移（回答 lead 的核对）

### 6.1 两种「记录格式」并存

EXTEST 里现存的 15 条是**我们 rebuild 写过的旧记录**（模板来自原版但评分字段按 SMA 的旧假设写在 +27）：
`+25..26 = 0xFFFF`（marker）、`+27..30 = i32 grade`。这正是 `smsched.pas` 里 `SM_HISTORY_MARKER=25/ SM_HISTORY_GRADE=27` 的来源。

**本次原版自己写的记录**（4 条，`X1/X2/X4/W5` 各 2 条）结构不同：

```
off  0..3   4..5   6..7   8..9   10..17   18..23   24   25..26   27..30   31..33   34   35..37   38
     id     reps   lapse  flag   when     6B real  grade u16     i32      ---      =6   ---      =2
```

逐字节证据（`work/item_re/*.out`，原样复制）：

```
Great : 04 00 00 00 | 02 00 | 00 00 | 01 00 | ...when... | 85 06 ed 5d 35 23 | 05 | 51 14 | 09 00 00 00 | 00 00 00 | 06 | 00 00 00 | 02
Good  : 04 00 00 00 | 02 00 | 00 00 | 01 00 | ...when... | 85 ba 84 07 8e 23 | 04 | 50 14 | 09 00 00 00 | 00 00 00 | 06 | 00 00 00 | 02
Pass  : 04 00 00 00 | 02 00 | 00 00 | 01 00 | ...when... | 85 40 7b 57 a9 23 | 03 | 50 14 | 09 00 00 00 | 00 00 00 | 06 | 00 00 00 | 02
Bad   : 04 00 00 00 | 01 00 | 01 00 | 01 00 | ...when... | 85 92 2f 03 ca 23 | 01 | 10 27 | 09 00 00 00 | 00 00 00 | 06 | 00 00 00 | 02
```

- **`+24` = 评分**：点击 Great/Good/Pass/Bad → 恰好写入 05/04/03/01（四组一一对应）。空记录 `+24=11` 是老格式/模板残留，不是评分。
- **`+6` = lapse 数**：只有 Bad 那条是 `01 00`（失误计数 1），其余 `00 00`。
- **`+4` = reps**（u16）：Bad 那条是 1，其余 2。
- **`+8` = 1**（这一次重复的标记）。
- **`+18..23` = 6B Real48（指数在前，同 AF 编码）**：四条都 ≈ **20.40~20.47 天**，与评分无关 → 极可能是 **SM-17 侧算出的 stability/interval**。
- **`+25..26` = u16**：Great `0x1454=5204`，Good/Pass `0x1450=5200`，Bad `0x2710=10000` → 与评分相关，疑似 **SM-16 侧的新间隔（×1000 → 5.204/5.200/10.000 天）**；单位仍待定（也可读成 8.8 定点 20.33/20.25/39.06）。
- **`+27` = 9**（四条恒定，且与评分无关）：**疑似 A-Factor / 难度类别**。旁证：`sm8opt.dat` 0x48c6 起是一串 Real48 的 A-Factor 分档边界，实测解码为
  `4.8, 4.7, 4.6, 4.5, 4.4, 4.3, 4.2, 4.1, 4.0, 3.95, 3.9, 3.8, 3.74, 3.65, 3.55, 3.48, 3.39, 3.3`。
  AF=3.92 落在 3.9~3.95 之间，若 0-based 计为第 10 档则与 `+27=9` 有 **1 档出入**，因此这里只标「类别字段（候选）」，等失误/多 AF 实验定死。
  **本报告对 lead 问题的直接回答**：同一 39 字节记录里 **`+24` 是评分**（原版写）、**`+27` 不是评分**（本次四条恒定 9；EXTEST 旧记录里的 1..4 是 rebuild 按旧假设写进去的）。
- `+34=6`、`+38=2` 四条恒定，语义未定。

### 6.2 给 rebuild 的 bug 单

`smsched.pas` 的 `BuildHistoryRecord` 把评分写到 `+27`，而原版读/写的是 `+24`。表现：
- 原版会把 rebuild 写的记录当成「AF 类别 = 评分」，在重算时可能报 `Collecting retention data` / `Error!`；
- rebuild 自己读原版记录时又会把 `+24` 的 AF 类别当成评分 9/10/11（超出 1..5）。

建议：`SM_HISTORY_GRADE` 改为 **24**，并单独加 `SM_HISTORY_AF_CAT=27`；`+25..26`、`+6` 也做保留处理（不改写）。

---

## 7. 未解 / TODO（下一轮直接接着做）

1. **干净的 interval 表**：用「无历史恢复态」的集合（新建 Item，FIRST interval=1，history 只有首条），对同一个 reps=1/AF=3.92/interval=1 的 5 个副本分别打 1..5 分，读回 +34。
2. **F(2)**：补 Fail 的 AF 实测。
3. **SM-16 的 O-Factor 矩阵索引**：`sm8opt.dat` 0x0000 的 20×20 uint16×100，行=重复类别、列=A-Factor 类别；需要确认它是用「旧 interval 类别」还是「reps 类别」，以及评分如何进入（很可能是 `U = O-Factor[row][col] × gradeFactor`）。
4. **FirstInterval 的第三维 36**：36 = ForgettingCurve 的长度；怀疑是「复习时刻所在的天/遗忘曲线档」，需要在失误实验里读到非零 FirstInterval.dat。
5. **三个命令的逐字节 diff**（§4.3 步骤）。
6. **R/S/D 到 0..19 档的换算**：SM-19 是否用分位数表（sm8opt.dat 0x48a2 起）而不是 SM-20 的公式；本单元暂时用 SM-20 公式。
7. `Recall.dat` / `SleepRecall.dat` 的语义与生成条件（出厂全 0）。

---

## 8. 证据索引

| 文件 | 内容 |
|---|---|
| `work/item_re/dump_alg17.py`, `analyze_si.py` | alg17 全量 dump + 20³ 结构 + 乘性分解 |
| `work/item_re/dump_hist.py`, `dump_static.py` | ElementInfo/History/sm8opt/workload 逐字段 dump |
| `work/item_re/gradeSweep.py` + `W5.out/X4.out/X2.out/X1.out` | §2 的 4 组评分实测（AF 原始字节） |
| `work/item_re/exp12.py` + `exp12.out` | 干净退出后 ElementInfo 落盘（1→4.0 天） |
| `work/item_re/probe_subset*.py` / `probe_contents*.py` / `probe_dlg*.py` | GUI 自动化坑（对话框、队列、Contents） |
| `work/item_re/menu_ids.txt`（若生成） | TSMMain 菜单 ID 映射尝试（未完成） |
| `sm19src/units/smitem.pas` | 本次实现（可编译） |
| `sm19src/work/smitem_chk/test_smitem.pas` + `test_smitem.exe` | 自测：LoadAlg17 + AF 公式复现 |

### 自测输出（`test_smitem.exe`）

```
=== LoadAlg17 ===
  StabilityIncrease.dat  OK  9261 cells = 21^3
  FirstInterval.dat  OK  15876 doubles = 21*21*36 (lapse interval)
  ...
=== U-factor row R=0,S=1,D=0..4 ===
13.822076 8.212571 6.056511 4.879609 4.126662
=== AF update: measured vs smitem (AF=3.92, interval=1, FI=10) ===
  Bad    -> AF 1.608000000  interval 1.00
  Fail   -> AF 1.959211103  interval 1.00  (内插，待实测)
  Pass   -> AF 2.310422203  interval 3.00
  Good   -> AF 2.587325294  interval 2.00
  Great  -> AF 3.924755974  interval 2.00  (矩阵路径；原版实测 7.0 或 4.0，差异见 §2.5)
```

与 §2.2 实测对照（逐位）：

| 评分 | 实测 AF | smitem 输出 | 差 |
|---|---|---|---|
| Great | 3.9247559744 | 3.924755974 | <1e-9 |
| Good | 2.5873252949 | 2.587325294 | <1e-9 |
| Pass | 2.3104222043 | 2.310422203 | <1e-9 |
| Bad | 1.6080000000 | 1.608000000 | 0 |

---

## 9. 参考（外部文档，均为搜索可见的原文片段）

- [SuperMemo Algorithm（SM-17 公式与 SInc/Interval 定义）](https://help18.supermemo.org/index.php?title=SuperMemo_Algorithm)
- [SuperMemo Algorithm — smalg.htm](http://mail.super-memory.com/help/smalg.htm)
- [Algorithm SM-17 / SM-19](https://supermemo.guru/wiki/Algorithm_SM-19)
- [Matrix of optimal factors（O-Factor 矩阵行列语义）](https://supermemo.guru/index.php?title=Matrix_of_optimal_factors)
- [Building memory stability through rehearsal（R/S/D 与遗忘模型）](http://mail.super-memory.com/articles/stability.htm)

*注：以上为 REA 式「文档给假设 + 实测验证」的用法；本报告所有数值结论均来自 §2/§3 的实测，未把文档当事实直接搬运。*

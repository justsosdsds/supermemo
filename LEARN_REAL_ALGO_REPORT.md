# 学习面板：用真实 SM-19 调度算法替换 FSRS-6 —— 第八轮报告

日期：2026-12-01  
负责：agent-19  
唯一改动的单元：`sm19src/units/smelwindlearn.pas`（+682 / −133 行）  
编译：`C:\lazarus\lazbuild.exe sm19.lpi` → **成功**（本轮最后一次成功链接 2026-12-01 21:00:57，`sm19.exe` 64 984 007 B）。之后工作区里其它 agent 也在反复重链同一个 `sm19.exe`，21:07:03 重新编译了本单元的 `.o`、21:10:03 的 `sm19.exe` 里能搜到只出现在新代码里的格式串 `ceil(%.6g`，所以线上二进制确实包含本轮改动。  
边界遵守：没有改 `units/sm19.lpi`、`.lfm`、其它 `units/*`；没有 `git commit`；没有动 `C:\supermemo\systems\`（本报告 §7 有原版的四道护栏运行证据）。

---

## 0. 结论速览

| 项 | 结果 | 证据 |
|---|---|---|
| FSRS 调用点全部移除 | `smelwindlearn.pas` 里已无任何 `Fsrs*` 调用（只剩注释提到历史） | `grep Fsrs units/smelwindlearn.pas` = 5 条注释 |
| A-Factor 用 `smitem.ScheduleNext` | 写进 `+28..+33` 的 6 字节**与 `EncodeAF(1.2+(AF−1.2)·F(grade))` 逐字节相同** | `testlearnreal.exe --self` §1（4 档 × 2 条断言全 PASS） |
| 与报告实测 AF 的差 | Great 3.3e-11 / Good 8.2e-10 / Bad 2.5e-14 / **Pass 1.28e-9**（超出任务书 1e-9 的唯一一项，原因已定位：`smitem.AF_FACTOR` 只有 9 位有效数字） | §3 |
| interval 用名义 `ceil(old × AF)` | 45 组 (old, AF, grade) 网格 0 处不符；Bad 一律回 1 天 | §4 |
| 随机扰动 | 已实现但**默认关闭**（开关 `LearnSetIntervalJitter`），标为「未完全解出」 | §5 |
| Topic 流程 | 重复强制写 `grade=5`；Done 清 `+12/+16/+34`、清阅读点、priority 挪最后 | §6 |
| 显示 | Interval/Reps/Next 读真实字段；S/R 改为 SM-17 标称公式（不再用 FSRS） | §7 + 截图 |
| 原版验收 | 原版读我们写的记录：`Int = 12 days`、`2 reps`（Great）；`1 day`、`2 reps`（Bad） | §8 + 截图 |
| 回归 | 第七轮的 `testlearnpanel.exe` 53 项全过；`--learn=` 钩子仍能跑通 | §9 |

---

## 1. 改了什么

### 1.1 调度核心（新增，`smelwindlearn.pas` 实现段）

```pascal
function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;
```

一次评分的完整链路：

1. `smsched.ReadSchedInfo` 读 +12/+16/+28/+34/+48；
2. **AF / reps / FI 直接调 `smitem.ScheduleNext`**（实测逐位到 1e-9 的公式，本单元没有重写一份）；
3. interval 用名义规则 `ceil(old × AF)`（Bad → 1 天），可选 +0..2 天扰动；
4. `smsched.WriteSchedInfo` 写回（只动 `+12..+13`、`+16..+17`、`+28..+39`，其中 `+34` = `new/old`）；
5. 落盘走 `uElParamDlg.CommitElementRec`（两阶段写，只替换这一条 118 字节记录），**不再走 `uLearnForm.CommitReview`**（那条路是 FSRS）。

### 1.2 评分映射（原版数值就是我们的 5 档）

| 我们的档 | 数值 | 原版按钮 | `smitem.TSMGrade` |
|---|---|---|---|
| Great | 5 | Great | `gBright` |
| Good | 4 | Good | `gGood` |
| Pass | 3 | Pass | `gPass` |
| Fail | 2 | Fail | `gFail` |
| Bad | 1 | Bad | `gBad` |

写进 `RepetitionHistory +24`（u8）的是**原始 SM 5 档**；`+27`（i32）= 9 由 `smsched.BuildHistoryRecord` 写。

> 命名注：`uLearnForm.SMGradeName(5) = 'Bright'`，原版界面写 `Great`。本单元新写的对话框用 `LrnGradeNameOf()` 显示原版名字，日志仍沿用 `SMGradeName`，两者数值一致。

### 1.3 其它被替换的 FSRS 调用点

任务书列的第 1785/1796/1797/1815/1822/1824/1842/1846/1847 行是四个「结果展示」对话框，现在都改成用真实公式逐步推演（纯内存，不落盘）：

| 菜单动作 | 现在做什么 |
|---|---|
| `MIOptimumRepetitionSchedule` | 连续 12 次 grade=Good 推演（`interval = ceil(old×AF)`、`AF' = 1.2+(AF−1.2)·F(4)`） |
| `MINextRepetitionSInc` | 同一状态下 5 档评分各自的 `interval'` / `AF'` / `F(grade)` 一览 |
| `MIRepetitionsSimulation` | 连续 8 次 grade=Good 推演 |
| `MIDifficultyAnalysis` | AF、显示用 D、FI、reps/interval、标称 S/R，以及 5 个 `F(grade)` 实测值 |

---

## 2. 用到的实测公式（一次性列全）

```
AF'      = 1.2 + (AF − 1.2) × F(grade)          ← smitem.ScheduleNext，实测 1e-9
F(5)     = 1.001748520     F(4) = 0.510046064
F(3)     = 0.408243457     F(1) = 0.150000000
F(2)     = 0.279121729     ← 未实测；F(1)..F(3) 线性内插，代码里标了 TODO
interval'= ceil(interval × AF_before)           ← 名义值（AF_before = 复习前的 A-Factor）
Bad(1)   → interval' = 1                         ← 原版重置
+34      = interval' / interval_before          ← 原版行为（多轮实测：5→6 得 1.2 等）
```

**为什么 A-Factor 用复习前的值算 interval**：SM-16 的 O-Factor 矩阵就是按「当前 A-Factor」查的（台账 §2），复习后再用评分修正 A-Factor。Topic 的 AF 恒为 1.2，所以两种取法在 Topic 上完全等价；对 Item 影响见于下一节的表。

---

## 3. AF 公式替换后的实测对照表（与 `ITEM_SCHEDULING_REPORT.md` §2.2 逐项比）

初始状态：`reps=1, interval=1, AF=3.92, FI=10`（与报告实验的初始状态完全相同；`AF` 从记录解出来是 `3.9199999999983`，Real48 只能存到这个精度）。

| 评分 | AF 前 | **本实现 AF 后** | 报告实测 AF 后 | 差 | 报告结论 |
|---|---|---|---|---|---|
| Great (5) | 3.92 | **3.9247559743999** | 3.9247559743671 | **3.3e-11** | ✅ < 1e-9 |
| Good (4) | 3.92 | **2.5873252940801** | 2.5873252948950 | **8.2e-10** | ✅ < 1e-9 |
| Pass (3) | 3.92 | **2.3104222030379** | 2.3104222043221 | **1.28e-9** | ⚠️ 超出 1e-9（原因见 §3.1） |
| Fail (2) | 3.92 | **1.9592111028796** | 未测 | — | 内插值，标注为推断 |
| Bad (1) | 3.92 | **1.6080000000002** | 1.6080000000002 | **2.5e-14** | ✅ |

同一行的 interval（名义值，初始 interval=1）：

| 评分 | 本实现 interval | 报告实测 interval | 说明 |
|---|---|---|---|
| Great (5) | 4 | 7.0（W5）/ 4.0（L5b） | **4.0 与 `ceil(1×3.92)` 逐位相同**（L5b 是干净退出那份，见报告 §2.4） |
| Good (4) | 4 | 8.0 | 报告自己标注了「W5/X4/X2 那批 interval 数据受恢复态污染」 |
| Pass (3) | 4 | 11.0 | 同上 |
| Bad (1) | 1 | 1.0 | ✅ 完全一致 |

> `ITEM_SCHEDULING_REPORT.md` §2.3 已明确警告：7/8/11/1 那批 interval 来自「原版恢复态」集合，`reps` 与 `interval` 被写成了同一个数。所以本报告**只用它做方向性对照**，逐位验收用 AF 和 L5b 的 4.0。

### 3.1 为什么 Pass 差 1.28e-9（以及怎么根治）

`smitem.pas` 的 `AF_FACTOR` 只存了 9 位有效数字。用实测 AF 反解出来的真值是（同一个 Real48 编码器解回，base AF = 3.9199999999982538）：

```
F(5) = 1.0017485199886
F(4) = 0.5100460643000
F(3) = 0.4082434574716      ← 9 位常量 0.408243457 截断误差 × (AF−1.2)=2.72  → 1.28e-9
F(1) = 0.1500000000002
```

用 13 位常量重算，公式与实测值的差降到 **6e-14 / 1.1e-13 / 1.4e-13**（就是 Real48 的量化底噪）。`testlearnreal.exe` 里有这两条断言（`13-digit F reproduces the measurement`）。

> **给下一轮的建议**（需要改 `smitem.pas`，本轮边界不允许）：把 `AF_FACTOR` 换成上面 4 个 13 位值，Pass 一项就从 1.28e-9 降到 1e-13。接口本身够用，`ScheduleNext` 不需要改签名。

---

## 4. interval 名义规则：验证矩阵

45 组 `(old ∈ {1,4,10}) × (AF ∈ {1.2, 2.0, 3.92}) × (grade 1..5)`，逐组比对 `+16` 与 `ceil(old × AF_before)`、`+34` 与 `new/old`、`+28` 与公式编码字节：

```
[PASS] 45 (old, AF, grade) combinations       mismatches=0
```

一个真实的坑（已修）：Real48 解回来的 AF 是 `1.2000000000000002`，直接 `Ceil(10 × 1.2000000000000002)` = **13**（应为 12）。修法：`LrnCeilDays()` 先按 `1e-9` 的相对容差把「几乎整数」的乘积钳回整数再 ceil。

### 一份副本一个评分的写盘结果

从 `reps=1, interval=3, AF=3.92, FI=10` 出发（`EXTEST_ACCEPT` slot 4），5 份副本各打一个分，**Pascal 断言 + Python 独立解码双重核对**：

| 评分 | `+12` reps | `+16` interval | `+28..+33` AF | `+34..+39` 倍率 | `RepetitionHistory +24` | 记录内改动偏移 |
|---|---|---|---|---|---|---|
| Bad (1) | 2 | **1** | 1.6080000000 | 0.333333 | 1 | 12,16,29..34,39 |
| Fail (2) | 2 | **12** | 1.9592111029 | 4.000000 | 2 | 同上 |
| Pass (3) | 2 | **12** | 2.3104222030 | 4.000000 | 3 | 同上 |
| Good (4) | 2 | **12** | 2.5873252941 | 4.000000 | 4 | 同上 |
| Great (5) | 2 | **12** | 3.9247559744 | 4.000000 | 5 | 同上 |

- 改动偏移**只有** `12,13,16,17,28..39`（`+28` 高字节和 `+39` 在本次取值下恰好不变）→ 118 字节记录里其它 100 多个字节一个都没动；
- `+34…+39` 与 `EncodeAF(new/old)` 逐字节相同（`4/3 = 1.333…`、`1/3 = 0.333…`）；
- `RepetitionHistory +24` = 打的分（原版布局），`+4` = 新 reps，`+0` = 元素 id；
- Python 侧独立解码：`python-side verdict: OK`。

---

## 5. 随机扰动：怎么处理的

- **默认关闭**。`LrnIntervalJitter: Boolean = False`，名义值 `ceil(old × AF)` 直接落盘 → 同样的输入永远同样的输出，可复现、可逐位验收。
- 打开方式：`LearnSetIntervalJitter(True)`（已导出，测试里验过：200 次得到的 interval 全部落在 `[nominal, nominal+2]` 且确实有变化）。
- 代码注释、单元头、本报告统一标注为**「未完全解出」**，依据是台账 §2「同一输入复跑结果不同：old=1 时 3/2/2，old=4 时 7/6」。
- 为什么不放大它也敢上：`ITEM_SCHEDULING_REPORT.md` §2.4 的探针 `exp12`（干净退出）里 `interval 1 → 4.0`，与 `ceil(1×3.92)=4` **逐位相同**，说明名义值本身就是原版主路径；扰动是 ±0~2 天的小项。

---

## 6. Topic 的学习流程

原版事实（台账 §6）：Topic 学习条**没有 5 档评分**，只有 `Next repetition` / `Cancel` / `Done` / `Forget`；每次重复/Done 仍写 `grade=5`；Done 才真正「退役」。

本轮在 `smelwindlearn.pas` 内做到的：

| 行为 | 实现 |
|---|---|
| 评分面板只在 Item 上出现 | `LrnSyncPanels()` → `LrnGradePanelNeeded()`：元素 `+0` 是 Topic 时 `LearnShowPanels(..., AGrade=False)` |
| Topic 重复 = `grade 5` | `LearnGrade` 里 `rec[0] = SM_TYPE_TOPIC` 时把任意请求档折算成 `LRN_TOPIC_GRADE=5`（日志留一行「折算成原版 grade 5」）；`RepetitionHistory +24` 写 5 |
| Topic 重复的 AF/interval | 同一套真实公式：AF=1.2 时 `F(5)=1.0017` → AF 几乎不变，`interval = ceil(old×1.2)`（与 Topic 报告实测 1→2、2→3、3→4 一致） |
| Topic Done | `LrnTopicDone()`：`+12=0`、`+16=0`、`+34` 六个字节清零、追加 `grade=5` 历史、阅读点清零、`priority.sub` 挪到最后 |
| 阅读点清零 | `LrnClearTopicReadPoint()`：`info\compon.dat` 里该组参数块 `+24/+28/+30/+35`（`RP_START/LENGTH/COMPONENT/SCROLL`）原地清零，用 `ParseGroup` 定位，`CommitOneFile` 两阶段落盘 |

自检（`testlearnreal.exe --self` §5/§5b）：

```
[PASS] Topic repeat: requested Pass(3) is stored as grade 5        5
[PASS] Topic repeat: +12 reps = old+1                             1->2
[PASS] Topic repeat: +16 interval = ceil(old * AF_before)         2
[PASS] Topic repeat: +28..+33 == EncodeAF(1.2+(AF-1.2)*F(5))      1.2000000000007
[PASS] Topic repeat: history +24 == 5                             5
[PASS] Topic Done: +12 reps = 0 / +16 interval = 0 / +34 归零
[PASS] Topic Done: priority moved to the end                      10/11 -> 11/11
[PASS] read point cleared (component/start/length/scroll = 0)     0/0/0/0
```

**没做（TODO）**：原版 Done 还会**清空该 Topic 子元素的正文**（台账 §6）。这属于内容层删除，本轮按任务书允许的范围留 TODO，没有实现。

**半做（TODO）**：Task 要求 Topic 面板显示 `Next repetition` / `Cancel` / `Done` 三个按钮 —— 那需要改 `uElWind.lfm` 里的 `GradePanel`（新增/隐藏控件），本轮边界禁止碰 `.lfm`。现状是「评分按钮在 Topic 上被收起 + 误点也只写 grade 5」，语义正确但没有新的按钮组。

---

## 7. 显示跟着真实字段走

`TLearnPanelState` 扩了三个字段（`ForgettingIndex`/`Ratio`/`Lapses`），`LearnStateOf` 重写：

| 标签 | 来源（现在） | 原来 |
|---|---|---|
| `IntervalLabel` | `+16`（u16 天） | 同（但 S/R 用 FSRS 反推） |
| `RepsLabel` | `+12` reps，冒号后是 `RepetitionHistory` 里该元素 `grade<=2` 的条数（118 字节记录里没有 lapses） | 恒 0 |
| `NextRepLabel` | 最后一次复习（RepetitionHistory）+ `+16` | 同 |
| `SLabel` | `S = interval / kFI`，`kFI = ln(1−FI/100)/ln(0.9)`（SM-17 定义：回忆率 = 1−FI/100 处的间隔） | FSRS 稳定性 |
| `RLabel` | `R = 0.9^(elapsed/S)`（标称指数遗忘曲线；`t=S` 时 0.9，`t=interval` 时正好 1−FI/100，与 FI 自洽） | FSRS 可提取性 |

`Forgetting index` 现在显示 `+48` 的真实值（原来是硬编码 10）。

**截图证据**（`sm19.exe` 真实 GUI，点元素菜单「Learn branch」+「Execute repetition」，会话仍开着所以标签可见）：

- `sm19src/shots/learn_real_graded.png` —— 评分后同一个元素的面板：`80%` / `(9)` / **`12 days`** / **`12 days`(S)** / **`Dec 13, 2026`** / `100%`(R)，与日志
  `panel slot=4 reps=2 int=12 AF=2.587 last=Dec 01, 2026 next=Dec 13, 2026 S=12 R=100.0%` 一致。
- `sm19src/shots/learn_real_panel.png` —— 未评分元素（slot 8：`+16`=1、last=Nov 22）：`1 day` / `Nov 23, 2026` / `37%`，即标签确实跟着记录算。

> R/S 是**标称值**：`alg17/ForgettingCurve.dat` 在出厂集合里全是 0，拟合遗忘曲线没解出来。原版在同一元素上自己算的是 `S=29.1 days / R=92.7%`（截图里能看到），与本实现的 `S=12 / R=100%` 不同 —— 这条差异已如实记在 §10。

---

## 8. 原版验收（改过的副本用原版打开）

按 lead 的安全要求执行：

1. 先 `tools/gui_lock.ps1 -Action acquire -Owner agent-19`；
2. 副本名带唯一后缀（`EXTEST_l19b` / `EXTEST_l19c`），不撞 `C:\supermemo\systems\*.Kno` 的注册名；
3. 用修好的 `tools/shot_orig.ps1`（四道护栏）；
4. 跑完核对：`verified: original registered our copy via ...EXTEST_l19b.Kno` + `verified: C:\supermemo\systems untouched`。

### 8.1 Great（写 `+16=12`、`+12=2`、`+28=3.924756`）

`sm19src/shots/l19_accept_great_element.png` —— 原版学习条：

```
80%  (9)   12 days   2 reps   Dec 13, 2026   92.7%   29.1 days
           ^^^^^^^^  ^^^^^^   ^^^^^^^^^^^^
           我们的 +16  我们的 +12   = 今天(Dec 1) + 12
```

### 8.2 Bad（写 `+16=1`、`+12=2`、`+28=1.608`）

`sm19src/shots/l19_accept_bad_element.png` —— 原版学习条：

```
80%  (9)   1 day   2 reps   Dec 02, 2026
           ^^^^^   ^^^^^^
           我们的 +16  我们的 +12
```

两次运行原版都**没有改写**我们写的 118 字节记录（`ElementInfo.dat` 的 SHA-256 前后一致），说明字段布局与取值都被原版接受。

> 事故背景说明：本轮验收**没有**碰 `C:\supermemo\systems\EXTEST`。该集合当前最大的 mtime 是 **20:55:44**，早于本轮第一次原版验收（21:06）；`shot_orig.ps1` 每次也都打印 `verified: C:\supermemo\systems untouched`。

---

## 9. 编译 / 自动化 / 回归

### 9.1 编译

```
C:\lazarus\lazbuild.exe sm19.lpi   →  exit 0
sm19.exe  64 984 007 B  2026-12-01 21:00:57
```

（之后又试过几次重新链接，都撞上工作区里其它 agent 正在链接同一个 `sm19.exe`，报 `Can't create object file ... error code: 5`；本单元的编译从未报错，最后一次成功链接的二进制就是本轮 E2E/截图用的那个。）

### 9.2 新测试：`tools/testlearnreal.pas`

```
tools\build_testlearnreal.cmd            # fpc 直编，产物 tools\learnrealobj\testlearnreal.exe
python tools\run_testlearnreal.py        # 造 6 份副本，跑 --self + 5 个 --grade=N，再 Python 侧独立核对
```

最后一次结果：**56 checks, 0 failed / RESULT: all checks passed / OVERALL: OK**（完整输出：`sm19src/work/learnreal/run.out`）。  
`--grade=N` 模式还能给原版验收「写一条记录」用。

### 9.3 真实二进制的端到端

`tools/e2e_learn_real.py`：起 `sm19.exe --open=<副本> --slot=4 --elclick=MILearnBranch`（真菜单项 → `LearnSessionStart` → 显示评分面板），再对 **LCL 的 80×48 评分按钮**发 `WM_LBUTTONDOWN/UP` 点最左边那个（Great）。日志：

```
session start root=... due=3 start_slot=4
grade slot=4 Item Great(5) last=Nov 22, 2026 | 真实 SM-19：reps 1->2  interval 3->12 d (ceil(3 × 3.92) = 12)  AF 3.92->3.92475597 (F(5)=1.00174852)  [matrix 旁证: ...]
  ElementInfo.dat slot=4: reps 1->2 interval 3->12 d AF 3.92->3.92475597 ratio 4
  RepetitionHistory.dat += id=4 rep=2 SMgrade=5
  day sub += ...\history\2026\12 (Dec)\Dec 1, 2026.sub
panel slot=4 ... int=12 ... next=Dec 13, 2026 S=12 R=100.0%
```

落盘复核（`tools/dumpel.py`）：slot 4 = `reps=2 interval=12 AF=3.924756 ratio=4.0`；历史最后一条 `+24=5`、`+27=9`。

### 9.4 回归

| 回归项 | 结果 |
|---|---|
| 第七轮 `tools/testlearnpanel.pas`（面板快照 / 评分写盘 / 改 interval / FI / Forget / Remember / Undo / priority / 会话 / Drill） | **53 checks, 0 failed** |
| `--learn=` 钩子（`tools/learn_hook_test.py`） | Learn 窗口打开 → `Show Answer` → `Good(4)` → 标题变 `card 2/3`，关窗口后主程序仍在 |

`testlearnpanel.pas` 里有两条断言写的是**更正前**的字段假设，本轮如实修了（只改这两条，不动其它）：

1. `only +16,+17 and +28..+39 changed` → `only +12,+13,+16,+17 and +28..+39 changed`（reps 在 `+12`，评分当然会改它）；
2. `only +34..+39 changed`（改 interval 那步）→ 允许 `+16,+17,+34..+39`。原断言只有在「新 interval 恰好等于旧值 7」时才成立，是巧合，不是行为契约。

---

## 10. 还留着 FSRS / 没解出来的地方（诚实清单）

| # | 位置 | 现状 | 影响 |
|---|---|---|---|
| 1 | `units/smfsrs.pas` | **文件保留**（按任务书不删），其它单元仍在引用 | 无（`smelwindlearn` 已不调用） |
| 2 | `units/smsched.pas` 的 `ApplyReview/ApplyReviewAt` | **仍是 FSRS-6** | 边界不允许改这个文件。`smelwindlearn` 不再走它，但 `uLearnForm` 还在用 → 见 #3 |
| 3 | `--learn=<copy>` 钩子驱动的 `uLearnForm` | 仍走 `uLearnForm.CommitReview → smsched.ApplyReview`（FSRS） | **另一条学习路径仍是 FSRS**。要替换需要改 `uLearnForm.pas`（本轮边界外）。建议下一轮让 `uLearnForm.DoReview` 直接调 `smelwindlearn.LearnGrade`，或把 `smsched.ApplyReview` 改成调用同一套真实公式 |
| 4 | interval 的 0~2 天随机扰动 | 实现但默认关，分布未解出 | 名义值与复跑确定性 | 
| 5 | `F(2)`（Fail 的 AF 乘子） | 内插 0.279121729，未实测 | Fail 的 AF 偏保守，待补一组实验 |
| 6 | `F` 常量精度 | `smitem.AF_FACTOR` 只有 9 位 → Pass 差 1.28e-9 | 换成 §3.1 的 13 位值即可根治（需改 `smitem.pas`，本轮边界外） |
| 7 | `RLabel` 的遗忘曲线 | 标称 `0.9^(elapsed/S)`；原版同元素显示 `S=29.1 d / R=92.7%`，本实现 `S=12 d / R=100%` | 只影响显示，不影响调度写盘。`alg17/ForgettingCurve.dat` 出厂全 0，拟合曲线未解出 |
| 8 | Topic Done 清空子元素正文 | 未做 | 见 §6 |
| 9 | Topic 学习条的三个按钮（Next repetition / Cancel / Done） | 需改 `.lfm`，未做；现状是收起 5 档 + 强制 grade 5 | 见 §6 |
| 10 | 新建元素（`reps=0, interval=0`）的首次间隔 | 按 `old=1` 参与名义公式（AF=0 时用刚算出的 AF） | 原版首次间隔由 first-interval 表决定，未解出 |
| 11 | `RepetitionHistory +6`（lapses）与 `+18/+25` 等未定字段 | 沿用 `BuildHistoryRecord` 的模板复制策略，不猜 | 与原版记录形态一致，未逐字段解 |

---

## 11. 新增 / 修改的文件

**改**（唯一）：`sm19src/units/smelwindlearn.pas`

接口段新增 3 个函数（供测试直接断言）：

```pascal
function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;
procedure LearnSetIntervalJitter(AValue: Boolean);
function LearnIntervalJitter: Boolean;
```

**新增工具**：

| 文件 | 作用 |
|---|---|
| `sm19src/tools/testlearnreal.pas` + `build_testlearnreal.cmd` | 本轮自检程序（56 项断言） |
| `sm19src/tools/run_testlearnreal.py` | 造副本 + 跑自检 + Python 侧独立核对 |
| `sm19src/tools/e2e_learn_real.py` | 真实 `sm19.exe` 端到端评分（点真菜单 + 真按钮） |
| `sm19src/tools/shot_learn_real.py` / `shot_learn_real2.py` / `shot_learn_real3.py` | 学习面板截图 |
| `sm19src/tools/dumpel.py` | 元素记录字段 dump（含 Real48 编解码） |
| `sm19src/tools/set_default_element.py` | 让原版打开指定槽位（`collection.ini` 的 `Default Element`） |
| `sm19src/tools/patch_learn_real.py` | 本轮对 `smelwindlearn.pas` 的补丁脚本（可复现改法） |

**改（工具，非 units）**：`sm19src/tools/testlearnpanel.pas`（2 条断言更新，见 §9.4）

**测试副本**（都在 `sm19src/work/learnreal/` 下）：`PRISTINE`（干净副本）、`BASE`、`G1..G5`、`E2E`、`SHOT3`、`EXTEST_l19b`、`EXTEST_l19c`、`REG`、`HOOK`。

---

## 12. 复现步骤

```powershell
cd F:\Projects\逆向\sm19src

# 1) 编译
C:\lazarus\lazbuild.exe sm19.lpi

# 2) 单元自检（会改 work\learnreal 下的副本）
cmd /c tools\build_testlearnreal.cmd
python tools\run_testlearnreal.py

# 3) 真实二进制端到端 + 学习面板截图
python tools\e2e_learn_real.py
python tools\shot_learn_real3.py 4 shots\learn_real_graded.png

# 4) 原版验收（必须先拿 GUI 锁；副本名要唯一）
tools\gui_lock.ps1 -Action acquire -Owner <you> -Purpose "learn real algo acceptance"
Copy-Item work\learnreal\E2E work\learnreal\EXTEST_l19x -Recurse
python tools\set_default_element.py work\learnreal\EXTEST_l19x 4
tools\shot_orig.ps1 -Collection <abs path>\EXTEST_l19x -OutPrefix <abs path>\shots\l19_accept_x
tools\gui_lock.ps1 -Action release -Owner <you>

# 5) 回归
python tools\learn_hook_test.py work\learnreal\HOOK
tools\learnpanelobj\testlearnpanel.exe work\learnreal\REG
```

---

## 13. 证据索引

| 证据 | 文件 |
|---|---|
| 自检完整输出（56 项 + Python 核对） | `sm19src/work/learnreal/run.out` |
| 学习面板（评分后，真实字段） | `sm19src/shots/learn_real_graded.png` |
| 学习面板（未评分元素） | `sm19src/shots/learn_real_panel.png` |
| 原版验收 Great（`12 days` / `2 reps`） | `sm19src/shots/l19_accept_great_element.png` |
| 原版验收 Bad（`1 day` / `2 reps`） | `sm19src/shots/l19_accept_bad_element.png` |
| 原版验收整屏 + Contents | `sm19src/shots/l19_accept_{great,bad}_screen.png` |
| 真实二进制评分日志 | `sm19src/sm19learn.log` |
| 本轮改法（补丁脚本） | `sm19src/tools/patch_learn_real.py` |
| 第七轮基线 | `F:\Projects\逆向\ITEM_SCHEDULING_REPORT.md`、`SCHEDULING_ENGINE_LEDGER.md`、`TOPIC_SCHEDULING_REPORT.md` |

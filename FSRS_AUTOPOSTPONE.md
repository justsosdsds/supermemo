# FSRS_AUTOPOSTPONE.md — Auto-postpone 的 FSRS 版实现（研究任务 B3）

> 工作目录：`F:\Projects\逆向\sm19src`　基线 commit：`0db7895`
> 设计依据：`AUTOPOSTPONE_BALANCE.md`（原版逐指令逆向 + FSRS 版设计 §5）
> 写回链背景：`P0_SCHED_WRITEBACK.md`、`P0_OUTSTANDING_QUEUE.md`
> 本轮新建：`units/smautopostpone.pas`、`units/smpostponedata.pas`、
> `tools/testautopostpone.pas`（+ 三个 build 脚本）。
> `units/smpriority.pas` **只加了一行 `uses`**（让主工程编译新单元），
> 原有 `AutoPostpone` 行为一字未动（72 + 57 项回归锁着它）。
> 未改 `.lpi` / `.lfm` / `smrealfactor.pas` / `smelwindlearn.pas` /
> `smderived.pas` / `smoutstanding.pas`；**没有 git commit**。

---

## 0. 一页结论

| 项 | 结果 |
|---|---|
| 原版公式 | `SMAutoPostponeOriginal` 落在 `smautopostpone.pas`，按 §2.5 逐条实现（elapsed 用 `+16/+18`，min/max 夹 **delta**，`+34` 写新 interval，Simulate 不抖动） |
| 原版样本对照 | §5.4 的 1→7（Simulate）/ 1→6（抖动 −1）/ 6→12，§3.1 的 6→10（min=5+抖动 −1）与 1→20~30 全部对上（§2.3） |
| FSRS 版 | 目标 = `Σ(L_t−L̄)² + γΣ(δ_i/d0_i)²`；硬约束 = `R_i(d)≥RMin`（**二分** dmaxR）、`d≤d0×(1+delay%)`、`d≥d0`、可选 `L_t≤C`、优先级保护；贪心 + 局部下降 refine |
| 合成对照（报告 §5.4 的 11 张 d0=6） | 基线三窗口样本方差 **40.33**（报告 40.3，精确重合）→ 调平后样本方差 **2.19**（报告 2.9，同量级且更低）；最大 R 损失 **0.0302**（报告 0.025，同量级） |
| 真实集合（EXTEST 副本） | 日负载（总体方差）2.543 → **0.988**（RMin=0.80，降 61%）；最大 R 损失 0.0541；RMin=0.85 时 2.543 → 2.321、最大损失 0.0160；原版公式同集合最大 R 损失 **0.1854**（无任何 R 保证） |
| 写盘 | 只改 `+16`（u16）与 `+34`（6 字节 Real48 = 新 interval），两阶段提交；`Simulate=True` 零字节写入（整棵目录树逐文件哈希比对） |
| 自测 | `testautopostpone`：**207 checks / 0 fail / RESULT: ALL PASS** |
| 构建 | `lazbuild sm19.lpi` exit 0（2240 lines compiled；新单元已链进 sm19.exe） |
| 菜单自检 | `--menuselftest` → `RESULT: ALL PASS`（exit 0） |
| 回归 | `testpostpone` **72/0**、`testpostpone_extra` **57/0**，均 `RESULT: all checks passed` |

---

## 1. 原版算法的实现与样本对照

### 1.1 交付的两个单元

**`units/smpostponedata.pas`** —— 原版 67 字节设置记录 `TPostponeDataC`：

* `packed record` 与原版 `InstanceSize = 0x43` 逐字段同构：`SizeOf = 67`，
  27 个字段偏移与 `AUTOPOSTPONE_BALANCE.md` §2.2 的 RTTI 表一一对应，
  运行时 `PostponeDataLayoutOk` 用 `@Field − @Rec` 复核（任何编译器/改动造成的
  漂移都会被抓到；测试里 `SizeOf` + 整体布局 + 7 个关键偏移共 9 checks）。
* `DefaultPostponeDataC`：Item delay 20 / Topic delay 50 / Item max 50 /
  Topic max 100 / Item min 1 / Topic min 6 / skip interval 500/800 /
  skip FI 6 / skip AF 1.01 / skip postpone 50/100 / priority 6/3 / Priority limit 50。
* `LoadPostponeDataC` 读 `postpone.ini` 的第一个 `[#n: ...]` 节，**并做原版
  §2.4 的两个夹取**：`Item priority ∈ [0.01,100]`、`Topic priority ∈ [0.0001,100]`
  （`0x8bc164 = 0.01`、`0x8bc170 = 0.0001`、`0x8bc13c = 100.0f`）。
  测试把同一份真实 `postpone.ini` 分别用本单元和 `smpriority.ReadPostponeSettings`
  读入，**逐字段对账**（11 checks 全等）。

**`units/smautopostpone.pas`** —— 两种模式 + 统一入口：

```pascal
type
  TSMAPMode = (apmOriginal, apmFsrs);

  TSMAutoPostponeParams = record
    DelayPercent, MinInterval, MaxInterval, RMin, Gamma, PriorityLimit,
    Dilute, Simulate, ... end;   // 任务书要求的 8 项都在，另有分类型原版参数

  TSMAutoPostponeStats = record
    LoadBefore, LoadAfter: TIntArray;      // 每天卡片数
    VarBefore, VarAfter,                   // 总体方差（/H）
    VarBeforeSample, VarAfterSample,       // 样本方差（/(H−1)）
    MaxRLoss, MeanRLoss, Postponed,        // 最大 R 损失 / 被动过的元素数
    ... end;

function AutoPostponeRun(AColl: TSMCollection; AMode: TSMAPMode;
  const AParams: TSMAutoPostponeParams; out AStats: TSMAutoPostponeStats;
  out AMsg: string): Boolean;
```

另有只分析不写盘的 `AutoPostponeAnalyze`（返回逐卡决策 `TSMAPDecisions`）
和一批**纯函数**（`OriginalElapsed / OriginalD0 / OriginalDeltaRaw /
OriginalClampDelta / OriginalReRunDelta / JitterDelta / FsrsMaxDaysForR /
FsrsBalance`），供测试逐条对照。

### 1.2 原版公式（逐条对应 §2.5）

```
today   = collection.ini [Stats] Day，缺省 [Learning] Outstanding day
elapsed = max(today − 元素+0x12, 元素+0x10)          // +0x12 = 18（见 §1.3）
d0      = Round(elapsed × (1 + delay%/100)) − elapsed
delta   = Round(2 × d0 × Sqrt(prio%/100))
delta   = clamp(delta, MinInterval, MaxInterval)    // 先 >max 夹 max，再 <min 夹 min
if delta > 200: 只置 Over200 标志（不夹）
if 真推迟（Simulate=False）: delta = JitterDelta(delta, r1, r2)
if delta < 1: delta := 1
new     = elapsed + delta                            // 写 +16 和 +34（新 interval）
ratio   = new / elapsed                              // 只进统计，不写回
```

* **没有按天分摊/迭代循环**：实现里不读 `workload.dat` / `burden.dat`，
  只有逐元素计算 —— 与 §3 的结论一致。
* `+34` 写**新 interval**，不是 `new/old` 倍率（§2.8）；本次实现在
  `AutoPostponeRun` 里用 `smnumcodec.EncodeAF(newIv)` 写这 6 字节。
* 原版真推迟时还会 `+49/+53` 各 +1；任务书要求写盘只碰 `+16/+34`，
  所以**本实现不写这两个计数**（§5.8 也列了）。

### 1.3 一个独立复核：`+18` 确实是「上次重复的集合日序号」

`AUTOPOSTPONE_BALANCE.md` §2.3 说元素记录 `+0x12`（十进制 18）是上次重复的
**日序号**，而不是 TDateTime。本轮在 `tools/testautopostpone.pas` §6a 里做了
两条不依赖内部实现的数据检查（在 EXTEST 副本上）：

1. 对**每条活着的已排程记录**，`+18 == Trunc(+20 − 首日) + 1`；
2. `workload.dat` 的每天计数 == 按 `(+18 + interval)` 归类的元素数
   （item 落 `+0`、topic 落 `+2`，8 字节/天）。

两条都 PASS（日志：`+18 == dayIndex(+20) ...`、`workload.dat day counts ==
records attributed by (+18 + interval)`）。EXTEST 的 10 条记录 `+18` 全是 1
（首日 2026-11-22），而 `workload.dat` 的第 2/4/5/7 天分别是
`(item 1, topic 4) / (2,0) / (0,2) / (0,1)` —— 与 `+18+interval` 完全吻合。
另一个集合（`C:\supermemo\systems\ABC of SuperMemo 19.bak_verify`）里
`+18=15 ↔ 11-19`（首日 11-05）、`+18=13 ↔ 11-17`，同样吻合。

> 顺带纠正：P0 报告 §1.1 把 Done/重复写的 `+18 = 10` 读成「动作码 10」。
> 那两次实验发生在集合第 10 天（12-01，首日 11-22 → dayIndex 10），
> `+18 = 10` 恰好也是**日序号**。本轮的 `+18 == dayIndex(+20)` 全覆盖检查
> 是更强的解释；原文的 `+18` 语义应更正为「上次重复的集合日序号」。

### 1.4 与报告样本的对照（`tools/testautopostpone.pas` §2–§3）

报告 §5.4（topic delay 50、topic min 6、topic max 100；elapsed=interval）：

| 样本 | 输入 | 实现输出 | 报告/前序实测 |
|---|---|---|---|
| A | topic iv=1 elapsed=1 prio=50 | d0=1，raw=1，clamp→**6**，Simulate **new=7** | 前序实测 **1→6**（抖动 −1）|
| A' | 同上 + 抖动 r1=0.999,r2=0.9 | jitter→**5**，new=**6** | **1→6** ✔ |
| B | topic iv=6 elapsed=6 prio=50 | d0=3，raw=4，clamp→**6**，new=**12** | **6→12** ✔ |
| B' | 同上但 Topic min=5 + 抖动 −1 | clamp→5，jitter→4，new=**10** | **6→10**（报告解释为 min=5）✔ |

报告 §3.1 实验 B（逾期元素 + 100% delay）：

| 输入 | 输出 |
|---|---|
| topic iv=1 elapsed=10 delay=100% prio=50 | d0=10，delta=14，new=**24**（落在 20~30）|
| topic iv=1 elapsed=12 delay=100% prio=50 | d0=12，delta=17，new=**29**（落在 20~30）|

其它公式级 checks（节选，共 30+ 条）：`elapsed` 的四种夹取、`d0` 的
20%/50%/100% 六组、`delta` 的 prio=0/50/100、clamp 顺序（**min>max 时 min 赢**）、
§2.6 ReRun（prio 0→min、100→max、40→21）、§2.7 抖动的符号/边界扫掠
（delta 1..256 全程 `1 ≤ delta' ≤ delta+delta/2+1`）与 Delphi LCG 首值。

### 1.5 跳过条件（§2.5 + §2.2）

`CardSkipReason` 实现并在测试里逐条覆盖：

| 条件 | 原版 | 本实现 |
|---|---|---|
| Skip items / Skip topics | `+0x1c / +0x1d` | ✔（skTypeOff）|
| Item/Topic skip interval | 原版比 `elapsed`（≥） | ✔ apmOriginal；apmFsrs 按 §5.3 改比 `d0`（>）|
| Item skip FI | `elemFI < +0x26` | ✔（读 `+48` 单字节）|
| Topic skip AF | `elemAF <= +0x27` | ✔（没有 `AF>0` 护栏，与反汇编一致）|
| Item/Topic skip postpone | `RecentPostpones(+53) >= N` | ✔ |
| Item/Topic priority % | `prio < +0x31/+0x39` | ✔（priority.sub 位置换算的百分比）|
| Priority / Priority limit | 外层主循环先处理前 N 个 | ✔（**先于**其它条件判断）|

> 与现有 `smpriority.AutoPostpone` 的差别：它**没有**接 priority% 阈值
> （单元头里自己写明了「Item/Topic priority 仍未接」）。本单元按报告补齐，
> 因此 EXTEST 里队列第 1 位、优先级 0% 的 item slot 8 在本实现里被跳过
> （日志：`slot 8 skipped: priority 0% < item priority 6%`）。这正是原版
> §2.5 的 `qualified` 链，而不是把 `PriorityLimit` 当唯一开关。

---

## 2. FSRS 版实现要点

### 2.1 每张卡的量

```
S_i   = FsrsIntervalToStability(interval_i, W, R=0.9)   // 见 units/smfsrs.pas
        // 由于 smfsrs 的 FACTOR/DECAY 定义，S_i ≈ interval_i（1..10 天全部精确）
d0_i  = Round(FsrsNextInterval(state(S_i), W, R=0.9))    // ≈ interval_i
R_i(d)= (1 + FACTOR·d/S_i)^DECAY                         // d = 距今天数
        FACTOR = 0.9^(1/DECAY) − 1，DECAY = −w[20] = −0.1542（FSRS-6 默认）
        → R(d0)=0.9；R(2·d0)=0.8459
```

**用的是 `units/smfsrs.pas` 的 FSRS-6 形式**（`(1+FACTOR·t/S)^DECAY`），
不是任务书括号里的 FSRS-4 形式 `(1+t/(9S))^-1`。两者在 S 处的值都约定为
0.9，但 `R(2S)` 不同：FSRS-6 是 0.8459、FSRS-4 是 0.818。按任务书
「先看 smfsrs.pas 用的是哪个形式，照它」采用前者；报告 §5.4 的
`dmaxR=12` 是按后者的近似，FSRS-6 精确反函数给 **11.44 → 11**
（测试里 `R(11,6)=0.8535 ≥ 0.85`、`R(12,6)=0.8459 < 0.85`）。

### 2.2 硬约束如何落地

```
dmaxR_i  := 二分最大的整数 d∈[1,36500] 使 R_i(d) ≥ RMin
            （测试与解析反函数 FsrsDaysForRetrievability 交叉验证：
              iv 1..20 × RMin 0.84..0.88，|二分−Floor(解析)| ≤ 1，
              且二分结果「紧」：R(dmax)≥RMin、R(dmax+1)<RMin）
delay_i  := Item/Topic delay%（ini 可覆盖）
dmaxDelay:= ceil(d0_i × (1 + delay_i/100))
dmax     := min(dmaxR_i, dmaxDelay, Item/Topic max interval[, MaxInterval])
dmin     := d0_i                                // 只推不提前
if dmaxR_i < d0_i: 该卡 RLimited，dmax:=d0_i，计入 Stats.RInfeasible
```

约束与代码一一对应：

| 约束（§5.1） | 实现 |
|---|---|
| C1 `R_i(d) ≥ RMin` | `FsrsMaxDaysForR` 二分 → `dmaxR` |
| C2 `d ≤ d0×(1+delay%)` | `dmaxDelay = ceil(...)`（分类型 delay%） |
| C3 `d ≥ d0` | `DMin = D0`，贪心只在 `[DMin, DMax]` 搜索 |
| C4 `L_t ≤ C_t`（可选） | `Capacity>0` 时对超容量的天加 `1000×(L−C)²` 罚项，测试断言 6 卡 C=2 时峰值 ≤2 |
| C5 高优先保护 | priority% 阈值筛选 + `PriorityLimit` 前 N 个不推（见 §1.5） |

另有一条**非任务书但报告 §5.3 要求的** `EnforceMinDelta`
（`d ≥ d0 + Item/Topic min interval`）：默认**关闭**，因为报告 §5.4 的
示例本身 `d0=6` 且 topic min=6（若强制 δ_min=6 则 d 必须 ≥12，示例和真实
集合都会被强行推迟），所以把它做成显式开关并在 §5 说明理由。

### 2.3 目标函数与贪心

```
min  Σ_t (L_t − L̄)²  +  γ Σ_i (δ_i/d0_i)²        δ_i = d_i − d0_i
     γ_i = γ × (1 + (100−prio_i)/100)            // 高优先卡的推迟罚更重
```

实现步骤（`FsrsBalance`）：

1. **初始负载**：所有卡（含被跳过的固定卡）都停在 `d0` → `L[t]`（t = 距今天数）；
2. **排序**：按「可推空间 `dmax−d0` 升序，再按 d0、槽位」排 —— 空间小的先定，
   避免把别人挤死（§5.2 第 3 步）；
3. **贪心**：对每张卡在 `[dmin,dmax]` 里找使
   `α·(L[d] 加上自己后的值)² + 罚项 + γ_i·((d−d0)/d0)²` 最小的 d，
   接受则从旧天减 1、新天加 1，**O(1) 增量更新 L**；
4. **refine**：最多 4 轮局部下降（任一张卡换到更便宜的天就换，严格下降所以终止）。
   —— 报告把第 4 步写成「可选：最小费用流」；本轮用**局部下降**代替
   （目标里负载是二次项、费用不是线性，MCF 需要分段线性化；局部下降在
   EXTEST/合成例上都收敛到「每天 ≤ 峰值」的解，测试锁了方差与约束）。
5. 统计 `LoadBefore/LoadAfter/H/方差/每卡 R 损失`。

写盘口径：`newInterval = (today − lastRepDay) + d`，于是
`lastRepDay + newInterval = today + d`（SM 的到期日语义），
且与原版 `new = elapsed + delta` 同构。只改 `+16` 与 `+34`。

### 2.4 边界行为（测试覆盖）

| 情形 | 行为 |
|---|---|
| 全部卡都到期（EXTEST 实况） | 正常调平；`Dilute=0` 时只收 outstanding |
| 只有一张卡 | 无可调空间 → `Changed=0`、方差不变、不写盘 |
| `RMin` 太高（0.95） | 所有卡 `dmaxR < d0` → 全部 RLimited，**留在 d0、不写**；`Stats.RInfeasible=9`，消息含 `[RMin too high: no room]`；不崩、不抛异常 |
| 容量 C 无解 | 罚项把超容量的天推开；能放下时峰值 ≤ C（6 卡 C=2 用例）|
| 全部卡被跳过 | `Eligible=0`、`Postponed=0`、不写盘 |
| `Simulate=True` | 两个模式都**零字节写入**（整棵树快照相同）|
| 文件缺失/记录不足 | `AutoPostponeAnalyze` 返回 False + 原因，不抛异常 |

---

## 3. 真实集合的结果（EXTEST 副本）

数据：`C:\sm19probe\FSRSAP_REAL`（`C:\sm19prio\master\EXTEST` 的副本；
13 槽位、10 个活元素 = 3 item + 7 topic；首日 2026-11-22；
`collection.ini [Stats] Day = 9`，即今天 = 集合第 9 天 = 2026-11-30；
队列 11 项、`Dilute=1`（postpone.ini 实值））。
所有 10 张卡的 `+18 = 1`、`interval ∈ 1..6`，到期日是第 2/4/5/7 天 → **全部逾期**。

> 负载曲线的口径：`L[t]` = 「今天复习后按 d 天再排」的卡数（t = 距今天数）。
> 基线 = 每张卡用**当前 interval** 作 d（t 取 1..9）；这不是「今天之前的历史
> 到期分布」，而是「如果今天全部复习、各按原 interval 排」的对照基线。

### 3.1 调平前/后每天卡片数

| 天（距今天） | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|---|---|---|---|---|---|---|---|---|
| 日期 | 11-22 | 11-23 | 11-24 | 11-25 | 11-26 | 11-27 | 11-28 | 11-29 | 11-30 |
| **基线（d0 = interval）** | 5 | 0 | 2 | 2 | 0 | 1 | 0 | 0 | 0 |
| **FSRS RMin=0.85** | 5 | 0 | 2 | 1 | 1 | 1 | 0 | 0 | 0 |
| **FSRS RMin=0.80** | **3** | **2** | 2 | 1 | 1 | 1 | 0 | 0 | 0 |
| 原版公式（horizon 8） | 1 | 1 | 0 | 1 | 0 | 5 | 1 | 1 | — |

| 指标 | 基线 | FSRS .85 | FSRS .80 | 原版公式 |
|---|---|---|---|---|
| 方差（总体，/H） | 2.5432 | **2.3210** | **0.9877** | 2.6875 → 2.1875 |
| 方差（样本，/(H−1)） | 2.8611 | 2.6111 | 1.1111 | 3.0714 → 2.5000 |
| 最大 R 损失 | — | **0.0160** | **0.0541** | **0.1854** |
| 平均 R 损失 | — | 0.0018 | 0.0138 | 0.0833 |
| 被动过的卡 | — | 1/9 | 3/9 | 9/9 |
| 本模式保证 | — | `R≥0.85` | `R≥0.80` | **无任何 R 保证** |

> 方差的 H（窗口）：FSRS 行 H=9（最大 dmax=9）；原版公式行 H=8（最大 delta=8）。
> 两行的 baseline 列因此不是同一窗口（前者 2.8611 样本方差，后者 3.0714），
> 只用于各自「前/后」对比，不要横向比较绝对值。

**怎么读**：EXTEST 的 7 张 topic 里有 4 张 interval=1（到期日第 2 天），
FSRS-6 下 `R(2, S=1)=0.8459`，所以在 `RMin=0.85` 时它们**根本没有可推空间**
（`dmaxR=1=d0`），日 1 的 5 张只能留在原地；只有 interval=4 的 slot 9
能 4→5。把 `RMin` 放到 0.80 后，这 4 张 interval=1 的卡里能有 2 张移到第 2 天，
日负载从 `5/0` 变成 `3/2`，总体方差降到 0.988（−61%），而最大 R 损失
0.0541 仍被 0.10 的硬上界压住。**原版公式则把 9 张卡全体推到第 6~8 天**
（`elapsed=8`、min=6 把所有 topic 抬到同一档），在日 6 造出 5 张的新峰，
方差只从 2.69 降到 2.19，代价是最大 R 损失 0.1854（R 最低掉到 0.71）。
→ 这正是 FSRS 版的核心价值：**先约束 R，再谈均衡**。

### 3.2 每卡决策与 R 损失（FSRS RMin=0.80，真实运行日志）

格式：`slot type iv elapsed prio% d0 dmaxR delay typeMax dmax d R(d) R loss`

```
   8 skip: priority 0% < item priority 6%
   9 topic   4       8  10.0    4    13     6     100    6    5  0.8840  0.0160 CHANGED
  10 topic   4       8  20.0    4    13     6     100    6    4  0.9000  0.0000 kept
  11 item   3       8  30.0    3     9     4      50    4    3  0.9000  0.0000 kept
   7 topic   1       8  40.0    1     3     2     100    2    1  0.9000  0.0000 kept
   6 topic   1       8  50.0    1     3     2     100    2    1  0.9000  0.0000 kept
   5 topic   1       8  60.0    1     3     2     100    2    2  0.8459  0.0541 CHANGED
   3 topic   6       8  70.0    6    19     9     100    9    6  0.9000  0.0000 kept
   4 item   3       8  80.0    3     9     4      50    4    3  0.9000  0.0000 kept
   2 topic   1       8  90.0    1     3     2     100    2    2  0.8459  0.0541 CHANGED
```

原版公式同一集合（Simulate，无抖动）：

```
   9 topic  iv4 elapsed8 prio10 delta 6 -> new14  R0.8698 loss 0.0302
  10 topic  iv4 elapsed8 prio20 delta 6 -> new14  R0.8698 loss 0.0302
  11 item   iv3 elapsed8 prio30 delta 2 -> new10  R0.9254 loss 0.0000
   7 topic  iv1 elapsed8 prio40 delta 6 -> new14  R0.7427 loss 0.1573
   6 topic  iv1 elapsed8 prio50 delta 6 -> new14  R0.7427 loss 0.1573
   5 topic  iv1 elapsed8 prio60 delta 6 -> new14  R0.7427 loss 0.1573
   3 topic  iv6 elapsed8 prio70 delta 7 -> new15  R0.8891 loss 0.0109
   4 item   iv3 elapsed8 prio80 delta 4 -> new12  R0.8791 loss 0.0209
   2 topic  iv1 elapsed8 prio90 delta 8 -> new16  R0.7146 loss 0.1854
```

（slot 8 的 item 优先级 0% < 6%，两种模式都按原版语义跳过；它仍作为固定负载
计入 `L`。）

### 3.3 真实写盘验证

在 `C:\sm19probe\FSRSAP_REAL_W`（同一 EXTEST 副本）上以 FSRS RMin=0.80
真跑 `AutoPostponeRun`（Simulate=False）：

```
run=True wrote=True changed=3
bytes changed=9  illegal=0  slots=[2 5 9]
  slot 2: +16 1 -> 10   +34 1.000000 -> 10.000000
  slot 5: +16 1 -> 10   +34 1.000000 -> 10.000000
  slot 9: +16 4 -> 13   +34 4.000000 -> 13.000000
bytes changed in untouched records = 0 (want 0)
```

* `testautopostpone` 对同一操作做了更强的断言：整棵目录树**只有
  `info\ElementInfo.dat` 变了**、变更字节**只落在 `+16..+17` 与 `+34..+39`**、
  其它记录逐字节不变、无 `.fsrsaptmp/.fsrsapbak` 残留；
* `Simulate=True` 时整棵树快照相同（一个字节都没写）；
* 原版模式真写也满足同一字节范围（slot 2 `+16=16`、`+34=16.0`）。

### 3.4 报告 §5.4 的合成例复现

测试里构造 11 张 `d0=6 / dmax=9 / prio=50 / S=6` 的卡（`dmax=9` = delay 50% 的
`ceil(6×1.5)`，`dmaxR(0.85,S=6)=11` 不绑定）：

| 量 | 报告 §5.4 | 本实现 |
|---|---|---|
| 基线分布 | (11,0,0) 三天窗口 | (0,0,0,0,0,11,0,0,0) 九天窗口 |
| 基线样本方差（3 天窗口） | **40.3** | **40.33**（精确重合）|
| 调平后分布 | (5,0,0,4,2) | **(3,3,3,2)**（第 6~9 天）|
| 调平后方差 | ≈2.9 | 总体 1.95 / 样本 **2.19** |
| 最大 R 损失 | 0.025 | **0.0302**（`R(9,6)` 的精确值）|
| 硬约束 | `R≥0.85`、`d≤9` | 全部满足（测试逐卡断言）|

差异原因：报告的例子只移了 6 张、留 5 张在 d0；本实现的二次负载项占主导，
会把所有可推的卡摊到 `[6,9]` 的四个整天（3/3/3/2），所以方差更低、
R 损失略大但仍被 RMin 硬压住。两者是同一个目标函数的不同局部解；
**量级和约束都复现**。

---

## 4. 自测与验证

### 4.1 `testautopostpone`（新建 `tools/testautopostpone.pas`）

```
$ tools\build_testautopostpone.cmd
BUILD OK: ...\tools\fsrsapobj\testautopostpone.exe

$ testautopostpone.exe --src=C:\sm19prio\master\EXTEST \
    --dst=C:\sm19probe\FSRSAP_1 \
    --ini=C:\sm19prio\systems\PRIO1\postpone.ini \
    --log=work\fsrsap\testautopostpone.out.txt
...
RESULT: ALL PASS (207 checks)
```

207 条 checks 的分布：

| 段 | 内容 | checks |
|---|---|---|
| §1 | 67 字节布局/偏移/默认值/ini 对账/夹取 | 43 |
| §2 | elapsed / d0 / raw delta / clamp / ReRun / 抖动 / LCG | 35 |
| §3 | §5.4 与 §3.1 的样本 + 10 条跳过条件 | 31 |
| §4 | S、d0、R(d,S)、二分 dmaxR 与解析反函数交叉验证 | 15 |
| §5 | 11 卡合成、混合负载、容量、高 RMin、单卡、γ、全跳过 | 22 |
| §6a | 真实集合：`+18 == dayIndex(+20)`、`workload == (+18+interval)` | 2 |
| §6 | 真实集合：两模式决策、Simulate 零写、真写字节范围、Dilute/PriorityLimit/RMin/TodayDay | 56 |
| §7 | 回归护栏：`smpriority.AutoPostpone` 仍在且字节范围不变 | 3 |
| **合计** | | **207** |

关键断言（不是「接近」而是逐值）：
* `+18 == dayIndex(+20)`（全覆盖）与 `workload == (+18+interval)` 归类；
* 原版样本：1→7(Simulate)/1→6(抖动)/6→12/6→11/10→10(抖动)/1→24/1→29；
* `R(6,6)=0.9`、`R(12,6)=0.8459`、`dmaxR(0.85,S=6)=11`、`R(dmaxR)≥RMin>R(dmaxR+1)`；
* 合成 11 卡：方差降、每卡 `d∈[d0,dmax]`、每卡 `R≥RMin`、最大损失 0.0302；
* 真实写盘：`illegal=0`、`slots=[2 5 9]`、`+16/+34` 与新 interval 一致；
* `RMin=0.95`：`Postponed=0`、`RInfeasible=9`、消息含 `RMin too high`。

### 4.2 `lazbuild sm19.lpi`

```
$ cd F:\Projects\逆向\sm19src && C:\lazarus\lazbuild.exe sm19.lpi
(9022) Compiling resource F:\Projects\逆向\sm19src\lib\sm19.obj
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
(1008) 2240 lines compiled, 3.2 sec, 4773536 bytes code, 463604 bytes data
exit 0
```

新单元通过 `smpriority.pas` 实现段的**纯新增** `uses smautopostpone;` 链进
主工程（未改 `.lpi`；第一次全量构建 3797 行，之后增量 2240 行）。
构建前 `sm19.exe` 被用户进程（PID 18728，`F:\Projects\逆向\sm19src\sm19.exe`，
11:13 启动）占用（error code 5）—— 按约定把它 `Rename-Item` 成
`sm19_old_123149.exe` 后重试成功；**没有杀进程**。

### 4.3 `--menuselftest`

```
$ sm19.exe --open=C:\sm19probe\FSRSAP_MENU2 --menuselftest=work\fsrsap\menuselftest2.txt
exit 0
RESULT: ALL PASS
```

### 4.4 回归

| 测试 | 结果 |
|---|---|
| `testpostpone`（uPostponeDlg + priority.spread，72 项） | **72 PASS / 0 FAIL**，`RESULT: all checks passed` |
| `testpostpone_extra`（smpriority.AutoPostpone 的 skip 条件，57 项） | **57 PASS / 0 FAIL**，`RESULT: all checks passed` |

两只回归都用 `C:\sm19prio\master\EXTEST` 的副本跑（`--dst=C:\sm19probe\FSRSAP_TP*`），
在**最终代码**上重新构建并复跑。`smpriority.AutoPostpone` 的源码除新增
`uses` 外零改动；`testautopostpone` §7 还额外跑了一遍
`smpriority.AutoPostpone(AForce=True)`，确认它仍返回 True、仍只改
`+16/+34`（`0 illegal bytes`）。

---

## 5. 与原版的差异说明（沿用 / 替换 / 为什么）

### 5.1 沿用的参数

| 原版参数 | FSRS 版角色 | 说明 |
|---|---|---|
| Item/Topic delay%（20/50） | `d ≤ d0×(1+pct/100)` | 基准量从 `elapsed` 换成 FSRS 的 `d0`；「最多推多久」的语义保留 |
| Item/Topic min interval | 原版模式夹 delta；FSRS 模式默认只作下界校验 | 见 §5.3 |
| Item/Topic max interval | FSRS 模式作为 `d` 的绝对上限 | 见 §5.3 |
| priority%（Item 6 / Topic 3） | 高优先卡不参与调平 | 原版用它 `skip`，语义一致 |
| Priority + Priority limit | 前 N 个队列位置不推 | 一致（且先于其它 skip 判断）|
| Skip items/topics、skip interval、skip FI、skip AF、skip postpone | 原样保留 | FSRS 的 skip interval 按报告 §5.3 改比 `d0` |
| Dilute（DelayAll） | 未到期卡是否纳入 | 一致 |
| Simulate | 只算不写；原版模式不加抖动 | 一致 |
| `+16/+34` 写盘 | 写新 interval（`+34` 不是倍率） | 按 §2.8，修正 `smpriority` 旧口径 |

### 5.2 替换掉的东西

| 原版 | FSRS 版 | 为什么 |
|---|---|---|
| `elapsed×(1+pct%) → delta` | `FSRS d0`（interval 反推 S，R=0.9 处） | 原版没有记忆模型；FSRS 用可解释的 R/S 曲线给出基线 |
| `delta × Sqrt(prio%)` | 优先级只做「高优先不推」过滤 + 目标函数里的延迟罚权重 | √prio 缩放会让低优先卡无限推后且不保证 R；新目标把「推太多」变成可调的正则 |
| `delta ∈ [min,max]` 夹取 | `d ∈ [d0, min(dmaxR, dmaxDelay, max)]` | 报告的语义切换：约束结果间隔/推迟量，而不是「至少推 min 天」|
| 真推迟时随机抖动 | FSRS 模式不抖动（原版模式保留） | 抖动会破坏「R 硬约束 + 可复现」；原版模式仍按 §2.7 实现 |
| ReRun（按优先级线性插值 delta） | 目标函数权重 γ_i（prio 越高罚越重） | ReRun 只是另一种「按优先级缩放延迟」，不需要单独分支 |
| 逐元素、局部、无全局目标 | 全局负载方差 + 贪心/局部下降 | 报告 §5 的核心改进点；原版根本没有全局调平（§3）|

### 5.3 有意保留的差异 / 限制（不假装）

1. **`MaxInterval` 在 FSRS 模式按「推迟上限」用，不是「结果间隔上限」**。
   报告 §5.3 建议改成结果间隔上限（`DaysSinceRep + d ≤ max`），但那样
   **逾期越久的卡越不可推**（`elapsed ≥ max` 时直接无解），与
   「auto-postpone 就是处理逾期积压」矛盾。原版该参数夹的也是 delta
   （最大延迟）。任务书第 2 步列的硬约束里也没有它，所以本实现取
   `d ≤ MaxInterval`，并在测试/消息里把三个上限分别打印（R/delay/type）。
2. **`MinInterval` 在 FSRS 模式默认不强制 δ_min**。按报告 §5.3 的字面
   （`d ≥ d0 + min`）会把所有 topic 至少推 6 天，连报告 §5.4 的示例
   （d0=6, d=6..9）都不成立。实现为可选 `EnforceMinDelta`（默认 False），
   打开时 `DMin = d0 + min`；不打开时 min 只在原版模式里夹 delta。
3. **refine 用局部下降代替最小费用流**。报告把 MCF 写成「可选」；负载是
   二次项，MCF 需分段线性化。局部下降（≤4 轮严格下降）在合成例/EXTEST 上
   都收敛到同样的量级（峰值 ≤3 / ≤2），测试锁住了方差下降与全部硬约束。
4. **R 以「今天」为起点**：`R_i(d)=(1+FACTOR·d/S)^DECAY`，d = 距今天数。
   这照搬报告 §5.4 的例子（`d0=6` 时 `R(d0)=0.9`）。对**已经逾期**的卡，
   绝对 elapsed（EXTEST 是 8 天）没有再次计入 R —— 因为 auto-postpone 的
   语义是「把今天该做的卡往后挪」，比较的基准是「今天做」。如果以后要
   更严肃地建模「逾期卡的实际遗忘」，应该用 `R(elapsed + d)` 并把 RMin
   定义成相对基线的损失上限；这一点在报告里明确记下，代码里只按现值实现。
5. **不写 `+49/+53`（Total/RecentPostpones）**：任务书限定「只改 +16/+34」。
   原版真推迟会各 +1；因此本实现的 `RecentPostpones` 不会增长，
   `Item/Topic skip postpone` 在连续多轮 auto-postpone 下不会自行生效。
   要补的话是在 `AutoPostponeRun` 的写盘循环里加 8 字节，测试的
   `illegal=0` 断言也要同步放宽（本轮没做，明确记录）。
6. **不写 `collection.ini [Learning] Last Auto-postpone`**：本单元是研究入口，
   没有副作用地标记「今天已跑过」；是否需要每学习日一次由调用方（菜单/启动）
   决定。原版会在自动路径写它。
7. **随机抖动不是原版的 RandSeed 序列**：`JitterDelta` 的公式（§2.7）与
   Delphi LCG（`×0x08088405+1`）都按反汇编实现，但种子由
   `Params.JitterSeed` 给（默认 1），不是原版进程的 `RandSeed`。因此**逐位
   数值不可能与原版真推迟完全一致**，只能保证分布/边界一致（测试扫了
   delta 1..256 的抖动范围）。Simulate 分支是确定性的，可以逐值对照。
8. **`+34` 写新 interval**：这可能让**原版**的「上次重复倍率」读法
   （`smpriority` 的旧口径、以及 `smsched.WriteSchedInfo` 的倍率写法）与
   本实现的字节不一致。本单元按 §2.8 的证据写 interval；不与旧路径混用。
9. **D（difficulty）没有进入 `d0`**：FSRS 的间隔公式只依赖 S/R_target，
   D 只影响下次复习后的 S 增长。所以本实现在 `FsrsNextInterval` 里不读
   AF（D），只在报告里说明；`S` 由 interval 反推（sm19 记录里没有 stability 字段，
   这是 `units/smsched.pas` 已用的做法）。
10. **性能**：贪心对每张卡枚举 `[d0, dmax]`，复杂度
    `O(候选数 × 可推天数 × refine 轮数)`；EXTEST（10 卡）是毫秒级，
    对「几千张卡、interval 几百天」的集合没有做剪枝/优先队列。
    MCF 版可以做到多项式时间，但本轮不需要。

---

## 6. 交付物与复现命令

| 文件 | 说明 |
|---|---|
| `units/smautopostpone.pas` | **新建**：原版公式 + FSRS 调平 + 统一入口 + 写盘 |
| `units/smpostponedata.pas` | **新建**：67 字节 `TPostponeDataC` + postpone.ini |
| `units/smpriority.pas` | **只加** 实现段 `uses smautopostpone;`（行为未动）|
| `tools/testautopostpone.pas` | **新建**：207 checks 自测 |
| `tools/build_testautopostpone.cmd` | 新建：可复现构建 |
| `tools/build_testpostpone.cmd` / `build_testpostpone_extra.cmd` | 新建：回归复现 |
| `work/fsrsap/testautopostpone.out.txt` | 207 checks 全量日志 |
| `work/fsrsap/real_run.txt` | 真实集合三个配置的完整表 + 写盘字节证据 |
| `work/fsrsap/testpostpone.out.txt` / `testpostpone_extra.out.txt` | 回归日志 |
| `work/fsrsap/menuselftest2.txt` | 菜单自检日志 |

复现：

```bat
:: 1. 主工程
cd F:\Projects\逆向\sm19src && C:\lazarus\lazbuild.exe sm19.lpi

:: 2. 菜单自检（副本！）
sm19.exe --open=C:\sm19probe\FSRSAP_MENU2 --menuselftest=work\fsrsap\menuselftest2.txt

:: 3. 新单元自测（副本！）
tools\build_testautopostpone.cmd
tools\fsrsapobj\testautopostpone.exe --src=C:\sm19prio\master\EXTEST ^
  --dst=C:\sm19probe\FSRSAP_1 --ini=C:\sm19prio\systems\PRIO1\postpone.ini ^
  --log=work\fsrsap\testautopostpone.out.txt

:: 4. 回归（副本！）
tools\build_testpostpone.cmd
tools\postponeobj\testpostpone.exe --src=C:\sm19prio\master\EXTEST ^
  --dst=C:\sm19probe\FSRSAP_TP --ini=C:\sm19prio\systems\PRIO1\postpone.ini ^
  --log=work\fsrsap\testpostpone.out.txt
tools\build_testpostpone_extra.cmd
tools\postponeextraobj\testpostpone_extra.exe --src=C:\sm19prio\master\EXTEST ^
  --dst=C:\sm19probe\FSRSAP_TPX --log=work\fsrsap\testpostpone_extra.out.txt

:: 5. 真实集合调平前/后表（副本！）
work\fsrsap\obj\realdemo.exe C:\sm19probe\FSRSAP_REAL C:\sm19probe\FSRSAP_REAL_W ^
  --ini=C:\sm19prio\systems\PRIO1\postpone.ini --log=work\fsrsap\real_run.txt
```

`realdemo.pas` / `probe.pas` / `dump_extest.py` / `proto.py` 是研究脚本，
放在 `work\fsrsap\`，不属于主工程。

### 安全 / 纪律

* 所有实验都在 `C:\sm19probe\FSRSAP_*` 的副本上做；**从未写
  `C:\supermemo\systems\`**（只读 `EXTEST` / `ABC ... bak_verify` 做字段核对）。
  副本名唯一；`C:\sm19prio\master\EXTEST` 本身没有 `EXTEST.Kno`（那是原版 GUI
  用的索引文件），所以没有可复制的 `.Kno`；本轮也不启动原版 GUI。
* 没有启动原版 sm19.exe（GUI）；`--menuselftest` 跑的是**我们自己的**
  `sm19src\sm19.exe`。
* 没有 git commit；改动文件就是上表那几个。
* `sm19.exe` 被用户进程占用时按约定先 `Rename-Item` 成
  `sm19_old_123149.exe` 再重建，**没有杀进程**。

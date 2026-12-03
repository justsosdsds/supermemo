# P0 调度写回链（P9 / P4 / P7 / P10）

> 起始：2026-12-03 02:0x　基线 commit `3450adc`　工作目录 `F:\Projects\逆向\sm19src`
> 特征：**增量写**。每修完一项立刻追加一节，不攒到最后。
> 独占文件：`units/smelwindlearn.pas`（P9/P4/P7）、`units/uLearnForm.pas`（P10）、
> 新建 `units/smderived.pas`。**未碰** `smworkload.pas` / `.lfm` / `sm19.lpi` / 其他 `.pas`。

## 0. 状态速览（边做边更新）

| 项 | 状态 | 一句话 |
|---|---|---|
| P9 Topic Done 退役 | ✅ 已修 | 原版 Done 写 **+1=2**、+12=0、+16=0、+18=10、+34=0、+40=新行，且 `repetitions.dat[slot-1]=0`。已照做。 |
| P4 repetitions.dat | ✅ 学习/评分路径已接 | `smderived.DerivedSetRepetitions` + 四个落盘点（Grade / RepeatTopic / Done / Reset）；**创建路径（import/extract/cloze）仍缺，见 §7** |
| P7 workload.dat | ✅ 已接 | 旧到期日 −1、新到期日 +1，item/topic 分列，文件按需补零扩展；Done 只 −1 |
| P10 Learn 队列收 Topic | ✅ 已修 | `SelectDueElements` 收 Topic（Done 过的除外），按 priority.sub 顺序出队；到期口径改成原版的 `+20+interval` |
| 集成驱动 fails | **28 → 19** | 我的四项相关 FAIL 全清；剩下 19 条的分类见 §6（其中 0 条是我这四项的实现错误） |
| 回归 | 4/4 绿（1 条按 lead 指示更新断言） | `testlearnreal` 57/0、`testcommands` 193/0、`testtopicrepeat` 170/0（Done 断言改为允许 `+1=2`/`+18=10`）、`testlearnpanel` 53/1（该 1 条改动前就红，已用旧树复验） |


---

## 1. P9：Topic Done 的退役标记（原版逐字节 diff）

### 1.1 证据链：这不是猜的

原版 sm19.exe 做过两轮 Topic Done 实验（`work/topic_sched/exp.py`，`Ctrl+Shift+Enter`，
两个对话框答 Yes），实验副本还在磁盘上：

* `C:\sm19learn\I1`（spec `specs_i.json` 的 I1，`action=done`）
* `C:\sm19learn\E6`（另一轮 Done，同样流程）
* 原版基线 `C:\supermemo\systems\EXTEST`（只读，一次没动过）

I1/E6 的 after 副本 + EXTEST 基线（把 +16 打平成 1，也就是实验 before 状态）逐字节相减，
**两个独立副本给出完全相同的 6 个字节**：

```
slot 7（Topic）118 字节记录，原版 Done 前后：
  +1      1 -> 2        ← 状态字节：1=已排程  =>  2=已退役/忽略（"Ignore this element in learning?"）
  +12     1 -> 0        ← reps
  +16     1 -> 0        ← interval
  +18     1 -> 10       ← 这次动作码（Topic 重复/Done 都写 10）
  +34   129 00.. -> 00 00..   ← ratio 六个字节清零
  +40     9 -> 16       ← 新历史行号
其余 112 个字节（含 +28 AF 的 6 字节）逐位不变。
```

复算脚本（可重跑）：见 `work/p0/p9_diff.py`，输出：

```
I1 slot7 diff vs before: [(1,'1->2'),(12,'1->0'),(16,'1->0'),(18,'1->10'),(34,'129->0'),(40,'9->16')]
E6 slot7 diff vs before: [(1,'1->2'),(12,'1->0'),(16,'1->0'),(18,'1->10'),(34,'129->0'),(40,'9->16')]
```

同一次 Done 还改了**派生文件**（I1 vs EXTEST，逐文件）：

| 文件 | EXTEST | I1（Done 后） | 语义 |
|---|---|---|---|
| `info/repetitions.dat` | `[0,2,7,4,2,2,**2**,2,5,5,4,0,0]` | `[0,2,7,4,2,2,**0**,2,5,5,4,0,0]` | slot7 = **0** = 无排程（退役标记之二） |
| `info/OutstandingTopics.sub` | `[9,10,**7**,6,5,3,2]` | `[9,10,6,5,3,2]` | 原版直接把它从 outstanding 缓存里摘掉 |
| `info/workload.dat` | day[1] = (1 item, **4** topics) | day[1] = (1, **3**) | 旧到期日计数 −1（正是 P7 要的语义） |
| `info/priority.sub` | `[…,1]` len 11 | `[…,1,**7**]` len 11 | 挪到队尾 |
| `info/RepetitionHistory.dat` | 585 B（15 行） | 624 B（16 行） | 追加 rep=2 / grade=5 / +33=2 的一行 |
| `info/emptyslots.dat` | `[9,7]` | `[9,7,**8**]` | 原版 Done 还会删子元素正文（"remove contents?"），这是那个副作用（本轮不复刻，见 §8） |

**结论（对下游最重要的一句话）**：原版的 Topic Done **不是**靠 `+12/+16` 来判退役的，
它写了明确的 `+1 = 2`；`repetitions.dat[slot-1] = 0` 是第二重标记。
我们的旧实现 `+1` 停留在 1，所以任何按「状态 1 = 还在学」的队列重建都会把它捡回来。

### 1.2 实现

`units/smelwindlearn.pas`：

* `LrnTopicDone` 新增两行：
  ```pascal
  rec[LRN_EI_STATUS] := LRN_STATUS_RETIRED;   { +1 = 2，原版 Done 实测值 }
  rec[LRN_EI_ACTION] := LRN_TOPIC_ACTION;     { +18 = 10，原版 Done/重复共有的动作码 }
  ```
* 同一次两阶段提交里写 `repetitions.dat[slot-1] = 0`（经 `smderived`，见 §2/§3）。
* `+12/+16/+34` 清零、AF 逐字节不动、历史 +1、阅读点清空、priority 挪队尾 —— 原有行为保持不变。
* 同一次操作后调 `smoutstanding.RebuildOutstanding`（P8 新建单元），让
  `info\Outstanding*.sub` 立刻反映新状态（原版 Done 也会同步改 outstanding）。
  失败不阻断评分 —— `smworkload.BuildTodayQueue` 走 `EnsureOutstanding` 会懒惰兜底。
* `units/uLearnForm.pas:SelectDueElements` 的退役判定与 `smoutstanding.EvaluateSlot` 同口径
  （见 §4），**不是**只用 `reps=0 且 interval=0`（那会把「新建还没学的 Topic」误杀）。

**没有改**：删子元素正文（原版 Done 的 "remove all element contents" 分支，属内容层，本轮不做）。

### 1.3 Done 之后这条记录长什么样（给 P8 / 下游的接口说明）

```
+0  type   = 0（仍是 Topic，不删元素）
+1  status = 2          ← 退役
+12 reps   = 0
+16 iv     = 0
+18        = 10
+28 AF     = 原值逐字节不变
+34 ratio  = 6×0
+40        = 新的历史行号（Done 也追加一条 grade=5）
repetitions.dat[slot-1] = 0
```
下游判「是否退役」的**推荐顺序**（与 `smoutstanding.EvaluateSlot` 完全一致）：
1. `+1 == 2` → 退役（最强、最可靠）；
2. 否则 `reps = 0 且 interval = 0 且 +1 <> 0` → 退役（兼容没写过 +1 的旧数据）；
3. `+1 = 0` 同时 `reps=0/iv=0` 是 **pending（新建未排程）**，不能当退役。
`repetitions.dat[slot-1] = 0` 在「没有排程」时也成立（pending 也是 0），所以不能当唯一判据。

---

## 2. P4：`repetitions.dat`（学习/评分路径已接，创建路径待接）

### 2.1 落点与实现

新单元 **`units/smderived.pas`**（本轮新建，14181 B）：

| 函数 | 作用 |
|---|---|
| `DerivedSetRepetitions(AColl, Slot, AInterval, out AMsg)` | 任务书签名的组合入口：读 → 改 → 两阶段提交 |
| `DerivedRepetitionsBytes(...)` / `DerivedApplyRepetition(...)` | 纯内存版本，供「一次事务写多个文件」的调用方用 |
| `DerivedBumpWorkload(...)` / `DerivedApplyWorkloadDelta(...)` / `DerivedLoadWorkload(...)` | workload.dat（见 §3） |
| `DerivedFirstDay` / `DerivedDayIndexOf` | 第 0 天 / day index 换算 |
| `DerivedCommitFile` | 两阶段提交（`.smdertmp` → 删旧 → 改名），与 smextract/smcommands 同风格 |

**复用而不是重写**：`repetitions.dat` 的解析与写盘全部走
`smcommands.ReadRepetitionsEx` / `smcommands.WriteRepetitionsEx`（任务书要求）；
`DerivedSetRepetitions` 只是「补长数组 + 设值」的薄包装。
payload 的最终形态与 `smcommands` 同一口径：`AInterval < 0 -> 0`，否则 `AInterval + 1`。

**接进落盘链**：`smelwindlearn.LrnCommitWithHistory`（4 个学习动作共用）现在把
4 个文件放进**同一次 `smextract.CommitFiles`**：

```
[0] info\ElementInfo.dat        （换这条 118 字节记录，含 +40）
[1] info\RepetitionHistory.dat  （追加一条）
[2] info\repetitions.dat        （本元素 slot 的 interval+1 / 0）
[3] info\workload.dat           （仅当旧/新到期日有效时才列入）
```

四个调用点全部传了「旧记录」：
`LearnRepeatTopic`（:1011）、`LearnGrade` Item 分支（:1583）、`LrnTopicDone`（:1748）、
`LrnResetSchedule`（:2256）。

### 2.2 字节证据（`C:\sm19probe\P0A_RUN4`，跑完 testworkflow2）

```
records=23 repetitions.dat = [0,2,7,4,2,2,2,2,5,5,4,0,0,0,0,0,4,3,5,5,5,5]
slot  0-based 槽位    +16 iv   repetitions.dat[slot-1]   期望
 10     9               4            5                  interval+1 ✓
 11    10               3            4                  interval+1 ✓
 13    12               0            0                  Done -> 0 ✓
 17    16（Topic 重复2次）3            4                  interval+1 ✓
 18    17               2            3                  interval+1 ✓
 19..22 18..21          4         5,5,5,5                interval+1 ✓
```
（这一轮之前 `repetitions.dat` 只有 13 项 / 5 个 Item 全是 `-1000000`；
现在最高槽位的写盘会把文件补零扩到该槽位。）

同时 `smderived` 的两个「任务书签名」独立验证过（`work/p0/probe_derived.pas`，在
`C:\sm19probe\P0A_DERIVED` 上）：

```
DerivedSetRepetitions(slot=4, interval=9)  -> repetitions.dat[3]=10   (want 10)
DerivedSetRepetitions(slot=4, interval=-1) -> repetitions.dat[3]=0    (want 0)
DerivedBumpWorkload(day=11,+1,Item)        -> day[11].items=1        (want 1)
DerivedBumpWorkload(day=11,-1,Item)        -> day[11].items=0        (clamp)
DerivedBumpWorkload(day=-1,...)            -> False + 原因（不写盘）
tmp leftovers: reps=False work=False
```

### 2.3 ⚠ 语义差异（重要：任务书「interval+1」与更强的原版证据冲突，我按任务书实现）

任务书给的是 `repetitions.dat[slot-1] = interval + 1`，我按它实现了（测试也按它断言）。
但我在本轮找到了**比任务书两倍样本更强的反例**，请下一轮定夺：

| 证据 | 数值 |
|---|---|
| EXTEST（集合首日 11/22，所有元素的上次重复都在第 1 天） | 值 = interval+1，**两种口径重合** ← 任务书的样本就是这种 |
| 原版 I2（12/01 对 slot 7 做一次 Exec repetition，新 interval=2） | `repetitions.dat[6] = 12` = 12/03 的**集合日号**（1-based），不是 3 |
| 原版 E1..H5（10 批 Topic 重复，A2 报告 §2.2） | 全部满足 `值 = 12 + new_interval`（当天是第 12 天） |
| 原版 I1/E6（Done） | `值 = 0` |

⇒ 真正的规则是 **`值 = due 日期 − 首日 + 1`（绝对集合日号）**；
`interval+1` 只在「上次重复发生在集合第 1 天」时成立。学习动作会让 `+20 = Now`，
所以在非首日集合里两者会分叉。

**影响**：当前队列判定（`smworkload.BuildTodayQueue` / `smoutstanding` /
`uLearnForm.SelectDueElements`）全部从元素记录 `+20 + interval` 推，**不读**
`repetitions.dat`；所以这个分叉目前不改变「学过的材料会不会反复出现」，只影响
与原版逐字节对齐。要切到正确口径，改动集中在 `smderived.DerivedApplyRepetition`
（把 `AInterval + 1` 换成 `lastRepDay + AInterval`），但 `testworkflow2` 里 5 条
`repetitions.dat = interval+1` 断言要同步改。**我没有擅自改，等指令。**

### 2.4 创建路径还需要谁去调（不在我的文件范围）

实测仍有 10 条 FAIL 来自创建路径（`doc1..4`、`extract child`、`cloze1..5`）：

| 创建路径 | 函数（文件） | 需要做的 |
|---|---|---|
| 批量导入文档 | `smbatchimp.ImportDocuments` | 新槽位写 `DerivedSetRepetitions(AColl, NewSlot, 1, msg)`（新元素 interval=1 → 值 2） |
| 摘录 | `smextract.ExtractElement` | 同上，`NewSlot` 是子元素槽位 |
| 挖空 | `smcloze.ClozeElement` | 同上，每个新 Item 槽位 |

推荐做法：它们本来就有自己的 `CommitFiles` 事务，把
`smderived.DerivedRepetitionsBytes` + `DerivedApplyRepetition` 的字节并进同一次提交；
图省事也可以提交后单独调 `DerivedSetRepetitions`（非原子，但比自己再写一套安全）。
另外：**新建元素还要更新 `priority.sub` 与 outstanding**（P1/P8 已由别的 agent 处理，
本轮不动）。

---

## 3. P7：`workload.dat`（旧到期日 −1 / 新到期日 +1）

### 3.1 语义来源（原版逐字节证据）

* `C:\sm19learn\I1`（原版 Done）：`day[1]` 从 `(1 item, 4 topics)` 变成 `(1, 3)`
  —— **只把旧到期日 −1**，不新增。
* `C:\sm19learn\I2`（原版 Exec repetition，12/01）：`day[1]` 4→3（旧到期日 −1），
  文件从 72 B 扩到 96 B，`day[11]`（12/03）`(0,1)`（新到期日 +1）。
* **评分当天那一格不动** —— 这一条直接否定了 `testworkflow2` 里 5 条
  `grade N workload today +1` 的期望（见 §6）。

### 3.2 实现

`smderived`：
* `DerivedLoadWorkload`：整文件读入（不存在 = 空 + True；长度不是 8 的倍数 → False，拒绝动）。
* `DerivedApplyWorkloadDelta(AData, ADayIndex, ADelta, AElementType)`：
  `ADayIndex < 0` → False + 原因；文件不够长补 0 到那一天；
  Item 落 `+0`，Topic 落 `+2`；计数夹在 `[0, 65535]`（`-1` 不会把计数写成负数）。
* `DerivedBumpWorkload`：读-改-两阶段提交（任务书签名）。

`smelwindlearn.LrnCommitWithHistory` 里的调用：
```
旧到期日 = Trunc(oldInfo.Created) + Round(oldInfo.Interval)
          仅在 oldInfo.Reps >= 1 且 oldInfo.Interval >= 1 时 −1（没排过就不占 workload）
新到期日 = Trunc(newInfo.Created) + Round(newInfo.Interval)
          仅在 newInfo.Interval >= 1 时 +1（Done / Reset 的 +16=0 -> 不加）
dayIndex = 到期日 − 集合首日(<root>\info\ElementInfo.dat 第 0 条 +20)
```
两个 delta 合并进同一份 workload 字节，再随 ElementInfo/History/repetitions 一起提交；
若两个 dayIndex 相同则净效果 0（先 −1 再 +1，钳制不丢信息）。

### 3.3 字节证据（`C:\sm19probe\P0A_RUN4`）

```
workload.dat days=16
  day[ 1] 2026-11-23 items=1 topics=4    ← EXTEST 原值
  day[ 3] 2026-11-25 items=2 topics=0
  day[ 4] 2026-11-26 items=0 topics=2
  day[ 6] 2026-11-28 items=0 topics=1
  day[10] 2026-12-02 items=1 topics=0
  day[11] 2026-12-03 items=0 topics=0    ← 「今天」出现了（改动前文件只有 9 天 = 72 B）
  day[12] 2026-12-04 items=0 topics=1
  day[13] 2026-12-05 items=0 topics=3
  day[15] 2026-12-07 items=4 topics=0    ← 4 个 Item 评 Good 后 iv=4：12/03+4
```
（之前 9 天 / 72 B，`WORKLOAD|days=9`；现在 16 天，`testworkflow2` 的
`workload.dat has a record for today` 由 FAIL 变 PASS。）

注意：创建路径没有把新元素计入 workload（不在我范围），所以某些「旧到期日 −1」
会落在从未 +1 过的格子上，被钳到 0 —— 真实原版集合里两边是配平的，不会出现这种漂移。

---

## 4. P10：Learn 队列收 Topic（含排序口径）

### 4.1 改动（`units/uLearnForm.pas`）

1. **收 Topic**：`SelectDueElements` 的类型过滤从
   `if ElementType <> SM_TYPE_ITEM then Continue` 改成
   「Item 或 Topic 都收」（原版 Learn 同时过两类）。
2. **跳过退役元素**：与 `smoutstanding.EvaluateSlot` 同口径
   （`+1 = 2` 优先；`reps=0 且 interval=0 且 +1<>0` 兜底；`+1=0` 的 pending 不算退役）。
3. **顺序 = `priority.sub` 原始顺序**：新增 `TLearnCandidate.PrioPos`，
   新增 `LoadPrioOrder`（直接读 `info\priority.sub`，int32 数组，不依赖 smworkload），
   `SortCandidates` 主键改成 priority 位置，Item/Topic 混排；不在队列里的元素排最后，
   并列时才退回旧的「Contents 树序 → reps 多优先 → slot 小优先」。
4. **到期口径改成原版口径**：`last = 元素记录 +20`（`+ 历史最大 When` 只作 `+20=0` 时的后备）。
   旧代码优先用 RepetitionHistory 的「最大 When」；当 `+20` 与历史最后一行不一致时
   （testworkflow2 的 `MakeDue` 只回填最后一行，会留下一条更晚的旧行）会把**已到期**的
   Topic 判成未到期 —— 这正是 `Learn queue contains a Topic (extract)` 原先失败的原因。
   原版口径见 `TOPIC_BOUNDARY_CONDITIONS.md` §2.1 / `smworkload.BuildTodayQueue`。

### 4.2 证据（run4 的 `LEARN_QUEUE` 段）

改动前（基线）：`LEARN_QUEUE|n=4`，全部是 Item —— `4,8,11,18`。
改动后：

```
LEARN_QUEUE|n=12
  8(item) 9(topic) 10(topic) 11(item) 7(topic) 6(topic) 5(topic)
  3(topic) 4(item) 2(topic) 17(topic) 18(item)
CHECK|Learn queue contains a Topic (extract)|PASS|expected=True|actual=True
CHECK|Learn queue contains the Done article|PASS|expected=False|actual=False
```
顺序与 `priority.sub` 一致（`8,9,10,11,7,6,5,3,4,2,…,17,18`），Item/Topic 混排；
排在最前的是 priority 第 1 位的 slot 8（不是最小槽位）。

---

## 5. 验证

### 5.1 `lazbuild sm19.lpi`

```
$ cd F:\Projects\逆向\sm19src && C:\lazarus\lazbuild.exe sm19.lpi
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
(1008) 25343 lines compiled, 3.7 sec, 4772752 bytes code, 463588 bytes data
exit 0
```
（`smderived.pas` 是**新增单元**；因为任务书禁止改 `sm19.lpi`，我没有把 <UnitN> 加进 lpi，
由 fpc 的 `-Fu units\` 搜索路径解析 —— 已用完整构建验证。）

### 5.2 `--menuselftest`

```
.\sm19.exe --open=C:\sm19probe\P0A_MENU2 --menuselftest=work\p0\menuselftest2.txt
→ exit 0
→ RESULT: ALL PASS
```

### 5.3 集成驱动 `testworkflow2`

```
cd tools && cmd /c build_testworkflow2.cmd     → BUILD OK
copy EXTEST -> C:\sm19probe\P0A_RUN4 (+ .Kno)
.\workflowobj2\testworkflow2.exe C:\sm19probe\P0A_RUN4
TOTAL|checks=324|fails=19        （基线 324 / 28）
```

### 5.4 回归（全部在 EXTEST 的新副本上跑）

| 测试 | 结果 | 说明 |
|---|---|---|
| `testlearnreal --self` | **57 checks / 0 failed · all checks passed** | Done/重复/评分全过 |
| `testlearnpanel` | **53 / 1**（`RESULT: FAILED`） | 1 条**改动前就是红的**：`only +12…+39 changed` 收到 `+40` —— 由 2026-12-02 的「+40 指向最后一条历史」修复引入，与本轮无关。我用 `git show HEAD:units/…` 单独构建了旧树验证：旧树同样 53/1、同一行失败。 |
| `testtopicrepeat` | **170 / 0 · all checks passed** | 该用例原先断言「Done 只改 +12/+16/+34/+40」；按 lead 指示更新为允许 `+1=2`、`+18=10`，并**新增**两条断言（`+1 = 2`、`+18 = 10`）。168 → 170 checks，0 failed。 |
| `testcommands` | **193 / 0 · RESULT: ALL PASS** | 未动 smcommands |

---

## 6. 集成驱动剩余 19 条 FAIL 的归属

| # | FAIL | 数量 | 归属 | 说明 |
|---|---|---|---|---|
| 1 | `doc1..doc4 repetitions.dat = interval+1 (2)` | 4 | **P4 创建路径**（`smbatchimp`，非我的文件） | 导入不写 repetitions.dat，见 §2.4 |
| 2 | `extract child repetitions.dat = interval+1 (2)` | 1 | **P4 创建路径**（`smextract`） | 同上 |
| 3 | `cloze 1..5 repetitions.dat = interval+1 (2)` | 5 | **P4 创建路径**（`smcloze`） | 同上 |
| 4 | `partial queue fix is refused while 4 elements are missing` | 1 | **过期测试期望**（断言 P1/P6 旧 bug） | 实测 `QUEUE_MOVE_AFTER_IMPORT\|ok=True`：导入已经维护 priority.sub，队列本来就自洽 |
| 5 | `queue rebuild adds the 5 imported elements` | 1 | **过期测试期望** | 同上；`QUEUE_REBUILD\|added=0` |
| 6 | `queue rebuild adds the 5 cloze items` | 1 | **过期测试期望** | 挖空也已把新槽位排进队列（`added=0`） |
| 7 | `grade 1..5 workload today +1` | 5 | **测试期望错**（与原版相反） | 原版 I1/I2：评分只动「旧到期日 −1 / 新到期日 +1」，**评分当天不动**。本集合里新到期日是 12/04～12/07，今天 12/03 的计数本就是 0 |
| 8 | `overdue item 2 is in today's queue` | 1 | **测试期望错** | `itemIds[1]` 评过 Good 后 interval=4，`MakeDue(…,3)` 后到期 = 今天+1，**本来就不到期**（lead 也确认了） |

合计 4+1+5+1+1+1+5+1 = **19**。其中属于我这四项实现错误的：**0 条**；
属于我文件范围但**按任务书明确不做**的（创建路径）：10 条。

---

## 7. 未做 / 发现（都不影响本轮四项验收，但需要下一轮知道）

1. **Topic 「Next repetition」也应该写 `+18 = 10`**：原版 I2（Exec repetition）的 118 字节 diff
   同样是 `+18: 1 -> 10`（还改了 +12/+16/+20/+28..+34/+40）。我们的 `LearnRepeatTopic`
   没写 +18（只写 +12/+16/+28/+34/+40）。本轮只给 Done 加了它（P9 范围），重复路径留原样。
2. **Done 的历史行 `+24`**：原版 Done 写 `+24 = 12`（动作码）且 `+27 = 5`；
   我们（沿用旧实现）写 `+24 = 5`，`testworkflow2` 也断言 `+24 = 5`。
   这一条不影响调度/队列，改动还要同步改测试，故未动。
3. **Done 的内容层副作用**：原版 Done 会问 "remove all element contents?"（Yes 后删子元素正文，
   `emptyslots.dat` 从 `[9,7]` 变 `[9,7,8]`），并把子元素正文清空。属内容层，本轮不做。
4. **其它改调度的动作不维护派生缓存**：`LrnDismiss`（改 interval）、`LrnMarkRemembered`、
   `LearnSetInterval`、`Undo repetition` 仍然只写 ElementInfo（+history）。
   任务书只点了 Grade/RepeatTopic/Done/Reset 四个落点，这四处留待下一轮。
5. **创建路径**：`smextract` / `smcloze` / `smbatchimp`（以及它们的 priority.sub / outstanding 维护，
   P1/P8 已由别的 agent 接）。见 §2.4。
6. **`repetitions.dat` 语义**（§2.3）：任务书口径 vs 原版绝对日号，需要一次决定。

---

## 8. 安全 / 纪律

* 所有实验都在 `C:\sm19probe\P0A_*` 与 `C:\sm19learn\*` 的副本上做，**没有写 `C:\supermemo\systems\`**
  （只读）；每个副本都同时复制了 `<name>.Kno`。
* 原版 sm19.exe 一次都没启动（P9 用的是上一轮 A2 留下的原版实验副本 + 基线 EXTEST 的逐字节相减，
  脚本 `work/p0/p9_diff.py` 可复跑，`P9 DIFF RESULT: ALL MATCH`）。
* 没有 `git commit`；改动文件：`units/smelwindlearn.pas`、`units/uLearnForm.pas`、
  `units/smderived.pas`（新）、`tools/testtopicrepeat.pas`（按 lead 指示更新断言）。
  未碰 `smworkload.pas` / `smoutstanding.pas` / `.lfm` / `sm19.lpi` / 其它 `.pas`。


# P0 修复：P8「Outstanding 队列一致性」

- 工作目录：`F:\Projects\逆向\sm19src`，基线 `3450adc`
- 可写范围：`units/smworkload.pas`（修改）、`units/smoutstanding.pas`（新建）、
  `tools/testoutstanding.pas`（新建）、`tools/build_testoutstanding.cmd`（新建）
- 只读参考：`units/uLearnForm.pas`；未改 `smelwindlearn.pas` / `.lfm` / `sm19.lpi` / 其他 `.pas`
- 目标：**到期材料不会遗漏**。`Outstanding*.sub` 是派生缓存，必须由我们重建。

> 注意：本报告写作期间另外两个 agent 正在改 `smelwindlearn.pas` / `uLearnForm.pas` /
> `smpriority.pas`（P4/P7/P9/P10/P1）。所有集成驱动数字都注明"在途工作树"。

---

## 1. 原版什么时候重建 `Outstanding*.sub`

### 1.1 反汇编给出的判定（确定）

`FUN_00a5fd60`（`work/wl16/wl_decomp2.txt:908`）：

```
cached := collection.ini [Learning] Outstanding day
if not FileExists(info\Outstanding.sub) then cached := 0
if cached = FUN_a73224(coll)  then      // FUN_a73224 = 当前集合日号
    FUN_a875fc(+0x7a, Outstanding.sub)         // 只把内存三个 list 重写回文件
    FUN_a875fc(+0x7e, OutstandingItems.sub)    // 内容不变，mtime 变
    FUN_a875fc(+0x82, OutstandingTopics.sub)
else
    FUN_a82ae8(coll, +0x7a, +0x7e, 0, 当天日号, +0x9b, +0x82)  // 全量重建
    WriteInteger('Learning','Outstanding day', 当天日号)
```

- **重建时机 = 集合日号变化（跨天/第一次打开）**；同一天内再打开只是把内存里的
  三个 list 原样重写（内容不变）。
- 重建顺序：`priority.sub`（master list）序；过滤条件
  `lastDay <= 元素的下次复习日 <= today`；Item → `OutstandingItems.sub`，
  Topic → `OutstandingTopics.sub`；末尾 `Outstanding.sub := Items ++ Topics`
  （`work/wl16/wl_decomp3.txt:122`、`:221-225`）。
- `+0x9b` 是原版的 "Last Day"（由 `FUN_a82a7c` 从 `workload.dat` 推进），
  只是重建窗口的下界，不会把"更早就到期"的元素排除（见 1.3 的实测）。

### 1.2 我自己的实验：统计重置路径会**删掉队列且不重建**

用 `C:\sm19probe\P0B2_REBUILD`（EXTEST 副本，脚本
`work\p0b\exp3.py`）打开原版，原版先弹启动对话框
（截图 `work/cmd3\P0B2_REBUILD_dlg0.png`）：

```
Question
  This collection contains old statistics
  Those statistics will now be deleted
  Do you want to delete?
  [Yes] [No] [Copy] [Cancel]
```

点 Yes 之后（前后字节对比，脚本输出见 `work/p0b/P0B2_REBUILD.log`）：

| 文件/键 | before | after |
|---|---|---|
| `info/OutstandingItems.sub` | `[8,11,4]`（mtime 12-01 20:55:44） | **文件被删除** |
| `info/OutstandingTopics.sub` | `[9,10,7,6,5,3,2]` | **文件被删除** |
| `info/Outstanding.sub` | `[8,4,11,9,10,7,5,6,3,2]` | **文件被删除** |
| `collection.ini [Learning] Outstanding day` | 11 | **1** |
| `collection.ini [Stats] Day` | 12 | **1** |
| `info/ElementInfo.dat` | 13 槽位 | **逐字节不变** |
| `info/priority.sub` | `[8,9,10,11,7,6,5,3,4,2,1]` | **逐字节不变** |

结论：原版的**删除统计**路径（`REMEMBER_SCHEDULE_QUEUE.md` §2.2 已记录）会把
三个 `.sub` 直接删掉并且**不重建**；之后的日号被重置成 1，元素排程却还在第 1..8 天。
→ **不能假设"原版打开过就一定有可用的缓存"**，我们的重建必须自己兜底。

> 为什么没能用 GUI 做完"评分 / Next repetition / Done / 手工改 priority" 这四个实验：
> 手头所有 EXTEST 派生副本的 `stats/*.dat` 都被历史实验重置过（4 字节/天），
> 一打开原版就进上面的"删统计"分支；点 Yes 队列被删、日号被清成 1，
> 副本回到"第 1 天、元素排程在第 1..8 天"的自相矛盾状态，后续操作无法观察
> 稳定的 Outstanding 重写。点 No 则第二个"opened with later date"对话框循环出现
> （`REMEMBER_SCHEDULE_QUEUE.md` §2.1 已记录该死循环）。**这四种操作在本任务里
> 只作为提案（§5），没有假做实验。**

### 1.3 用原版**自己写出**的集合验证队列内容规则（确定）

`C:\supermemo\systems\ABC of SuperMemo 19.bak_verify` 是原版跑出来的集合
（`WORKLOAD_QUEUE_REPORT.md` §4.2 用它做过证据，firstDay = 2026-11-05，
队列构建于第 18 天 = 2026-11-22）。逐元素 dump：

```
slot= 1 type=4 status=2 tid=   1 reps=0 iv=0 last=2026-11-05 nextDay=1
slot= 2 type=0 status=1 tid=   7 reps=1 iv=1 last=2026-11-19 nextDay=16
slot= 3 type=1 status=1 tid=   4 reps=1 iv=1 last=2026-11-19 nextDay=16
slot= 4 type=0 status=1 tid=   6 reps=1 iv=1 last=2026-11-17 nextDay=14
slot= 5 type=0 status=1 tid=   3 reps=1 iv=3 last=2026-11-17 nextDay=16
slot= 6 type=0 status=1 tid=   2 reps=1 iv=3 last=2026-11-17 nextDay=16
slot= 7 type=0 status=1 tid=   7 reps=1 iv=1 last=2026-11-19 nextDay=16
slot= 8 type=0 status=3 tid=  -1 reps=0 iv=0 last=2026-11-19 nextDay=15   ← 死槽
slot= 9 type=0 status=1 tid=  11 reps=1 iv=1 last=2026-11-19 nextDay=16
slot=10 type=0 status=1 tid=  15 reps=1 iv=2 last=2026-11-22 nextDay=20   ← 未到期
priority.sub         [9, 7, 3, 2, 6, 10, 5, 4, 1]
OutstandingItems.sub [3]
OutstandingTopics.sub[9, 7, 2, 6, 5, 4]
Outstanding.sub      [3, 9, 5, 2, 6, 7, 4]
```

把 `nextDay <= 18` 且 `type ∈ {Topic,Item}` 且 `titleId <> -1` 的元素按
`priority.sub` 序过滤，**逐位得到** `[9,7,2,6,5,4]`（Topic）与 `[3]`（Item）
—— 与 `.sub` 文件完全一致；slot10（nextDay=20）被排除，slot8（死槽）被排除，
slot1（Concept）被排除。这条实测同时排除了"未到期也进队列"和"死槽不清"两种可能，
也说明**超过一天以上的逾期元素照常保留**（slot4 nextDay=14 仍在队列里）。

### 1.4 结论（回答任务第 1 步）

1. **重建时机**：集合**日号变化**时（跨天后的第一次打开）全量重算；
   同一天内再打开只重写同样内容。
2. **内容**：全量重算 = `priority.sub` 序里**所有活着的 Topic/Item 中
   `下次复习日 <= 今天`** 的元素；不是增量维护。
3. **例外**：原版"删除旧统计"的启动路径会把 `Outstanding*.sub` 删除且不重建。

---

## 2. `units/smoutstanding.pas` 的设计

### 2.1 判 due 规则（`IsOutstandingToday`）

```
1) titleTextId(+2) = -1                        → 不是元素（'dead slot'）
2) type(+0) ∉ {0 Topic, 1 Item}                → 跳过（Concept 等）
3) status(+1) = 2                              → 已 Done/退役（'retired (status=2 Done)'）
4) reps(+12) = 0 且 interval(+16) = 0          → 尚未排程或旧集合的退役：
      status(+1) = 0 → 'pending'，否则 → 'retired'
5) nextDay := trunc(lastRep(+20)) - firstDay + 1 + interval
      lastRep <= 1（没有日期）→ nextDay := 1
6) nextDay <= ADayIndex                       → True（到期）
```

- **Done 判据（已同步 P9 的实测）**：任务开始时指定"`interval=0 且 reps=0` 视为退役"，
  实现时按此落地；写作本报告期间 P9 任务用原版两轮 Done 的 118 字节逐字节 diff
  定死了原版标记 —— **`+1` 状态字节 `1 → 2`，`+18` 动作码 `1 → 10`**
  （`smelwindlearn.LRN_STATUS_RETIRED = 2`，见该单元 120/124/1735 行）。
  因此 `EvaluateSlot` 现在**先判 `status(+1)=2`**（最可靠），
  `reps=0 且 interval=0` 保留为兜底（老集合 / Forget 路径）。
  `smworkload.BuildTodayQueue` 的最后一个兜底分支也补了 `status=2` 跳过。
- **不设下界**（"Last Day"）：P0 要求"到期材料不会遗漏"，所以所有
  `nextDay <= 今天` 的元素都收；对每天打开的集合这与原版一致（1.3 实测）。

### 2.2 master list 与"补缺口"

`BuildCandidateOrder`：先按 `info/priority.sub` 顺序（去重、只取范围内槽位），
再把**活元素里 `priority.sub` 缺失的槽位按槽位升序补到队尾**（与 `uSMMain`
维护命令 `Reset FI vs priority record` 同语义，`INCREMENTAL_READING_WORKFLOW.md` §7）。
这样即使 P1 的队列维护再次漏掉新导入元素，Outstanding 队列也不会漏掉它们。
`priority.sub` 本身**不写**（不在本任务边界内）。

### 2.3 接口

```pascal
function OutstandingDayIndex(ACollection; ADate = 0): Integer;
function OutstandingCacheDay(ACollection): Integer;
function IsOutstandingToday(ACollection; Slot, ADayIndex: Integer; out Why: string): Boolean;
function ComputeOutstanding(ACollection; ADayIndex: Integer;
  out Q: TSMOutstandingArrays; out AMsg: string): Boolean;
function RebuildOutstanding(ACollection; out Topics, Items: Integer; out AMsg: string): Boolean;
function RebuildOutstanding(ACollection; ADayIndex: Integer;
  out Topics, Items: Integer; out AMsg: string): Boolean;
function RebuildOutstandingSlots(ACollection; const ASlots: TIntArray; ADayIndex: Integer;
  out Topics, Items: Integer; out AMsg: string): Boolean;
function EnsureOutstanding(ACollection; ADayIndex: Integer;
  out Topics, Items: TIntArray; out Rebuilt: Boolean; out AMsg: string): Boolean;
function DeleteOutstandingCache(ACollection; out AMsg: string): Boolean;
```

`RebuildOutstanding` 写三个文件：
`OutstandingItems.sub`、`OutstandingTopics.sub`、`Outstanding.sub = Items ++ Topics`。

**两阶段提交**：先把三份内容写成同名 `.smtmp`，三份都成功后才逐个
`DeleteFile + RenameFile` 替换；期间任何失败都删掉 `.smtmp`、原文件不动；
三个文件换名成功之后才写 `collection.ini [Learning] Outstanding day := ADayIndex`。
（与 `smpriority.CommitOneFile` 同一思路，只是三个文件一起提交。）

> 顺序差异（不假装）：原版 `Outstanding.sub` 会按 `Topic Proportion` 做交错+随机化
> （`WORKLOAD_QUEUE_REPORT.md` §4.4）。本实现写的是 `Items ++ Topics`。
> 成员集合完全正确（P0 关心的"不遗漏"），**顺序**没有复刻随机化，这一点在报告里明说。

---

## 3. `BuildTodayQueue` 选了方案 B（保留缓存 + 时效/内容校验）

### 3.1 方案选择

- 方案 A（每次全量重算、不写缓存）：正确，但会让 10k 元素每调用一次都要重算
  1.18 MB 记录；且与原版"缓存 + 跨天重建"的语义不同。
- **方案 B（采用）**：`BuildTodayQueue` → `smoutstanding.EnsureOutstanding`：
  1. 先从元素记录 + `priority.sub` 算出"今天的队列"（O(N)）；
  2. 与磁盘缓存比较：**三个文件是否存在 / `[Learning] Outstanding day`
     是否等于今天 / 两个数组（含顺序）是否完全一致**；
  3. 任一不符 → 就地重建（lazy rebuild），并修 `Outstanding day`。

为什么不是"只比 mtime"：mtime 粒度 1 秒、复制保留 mtime，且同一天内评分/Done
改了元素记录而 mtime 不变的情况很常见（本项目的 Learn 路径就是这样）。
比较**内容**才能保证"到期材料不会遗漏"。代价是每次调用都读一遍
`ElementInfo.dat`（10k 元素实测 16 ms，见 §7）。

注意：这比原版**更严格**——原版同一天内不会发现"元素记录变了但日号没变"，
我们会发现并重建。P8 的验收驱动恰好要求这种行为
（`cached today-queue contains overdue item 1 (stale cache)`）。

### 3.2 代码改动

`units/smworkload.pas`

- `uses` 增加 `smoutstanding`；新增常量 `SM_EL_REPS_OFFSET = 12`；
- 单元头 "Outstanding queues" 一节改写为"派生缓存 + smoutstanding 负责写"；
- `BuildTodayQueue`：删掉"两个缓存文件存在就直接返回"的快速路径，改成
  `DayIdx := CollectionDayNumber(...)` → `smoutstanding.EnsureOutstanding(...)`；
  只有 `EnsureOutstanding` 返回 False（没有 ElementInfo / 没有 first day）时才走
  旧的 priority 兜底路径，并在兜底里补上"`reps=0 且 interval=0` 跳过"。

`units/smoutstanding.pas`：新文件 938 行（见 §7.1 的 sha256）。

---

## 4. `tools/testoutstanding.pas`

`tools/build_testoutstanding.cmd` 用 fpc 直接编（console，不需要 LCL）。
程序自己造一个合成集合（20 天前 = 第 1 天），14 个元素覆盖：

| slot | 类型 | 状态 | 手算 nextDay | 预期 |
|---|---|---|---|---|
| 1 | Concept | — | 1 | 不在队列（类型） |
| 2 | Topic | reps=1 iv=2 last=today-6 | 17 | **到期** |
| 3 | Item | reps=1 iv=1 last=today-3 | 19 | **到期** |
| 4 | Topic | reps=1 iv=1 last=today-1 | 21 | **今天到期** |
| 5 | Topic | reps=1 iv=5 last=today-1 | 25 | 未到期 |
| 6 | Item | reps=1 iv=2 last=today | 23 | 未到期 |
| 7 | Topic | reps=0 iv=0 status=1 last=today-5 | — | **Done，不进队列** |
| 8 | Item | reps=0 iv=0 status=1 | — | **Done，不进队列** |
| 9 | Topic | reps=0 iv=0 status=0 | — | pending |
| 10 | Topic | titleId=-1 | — | 死槽 |
| 11 | Item | reps=1 iv=2 last=today-2 | 21 | **今天到期** |
| 12 | Topic | reps=1 iv=3 last=today-15 | 7 | **到期（逾期 14 天）** |
| 13 | Item | reps=0 iv=0 status=0 | — | pending |
| 14 | Topic | reps=1 iv=1 last=0（无日期） | 1 | **到期** |

`priority.sub` 故意打乱且**漏掉 slot14**、保留死槽 10 与 Concept 1：
`[12,2,3,11,4,5,6,7,8,9,10,13,1]`。
手算期望：topics `[12,2,4,14]`、items `[3,11]`、all `[3,11,12,2,4,14]`。

覆盖的检查（**76 checks**，`RESULT: ALL PASS`，输出
`tools/outstandingobj/testoutstanding_out.txt`）：

- §1 判 due 规则 12 条（含 Why 文本：`due/future/retired/pending/dropslot/out of range`）；
- §1b Done 标记：把 slot5 的 `+1` 改成 2（保留 reps=1/iv=5）→ 必须判为退役，
  再改回 1 → 恢复 future（证明 `status=2` 是独立判据，P9 的实测标记已接上）；
- §2 三个文件内容 = 手算结果（含 priority 序、缺失元素补尾、Done/pending/死槽排除）、
  `Outstanding day` 写回；
- §3 `BuildTodayQueue`：6 个到期槽位**全部出现**、7 个非到期槽位全部不出现；
- §4 陈旧缓存的五种情况（内容错 / Done 混进缓存 / 文件被删 / `Outstanding day` 是昨天 /
  只有 `Outstanding.sub` 是旧的）都自动重建；
- §5 同一天把 slot5 的 `+20` 改到期（模拟评分后新到期）→ 内容校验发现并重建；
- §6 `RebuildOutstandingSlots([12,2])` 只写点名的槽位；
- §7 10k 元素性能：`rebuild_ms=62~78`、`fresh_cache_build_ms=15~16`（均 < 3000 ms 门槛）。

实际输出节选（完整输出见 `tools/outstandingobj/testoutstanding_out.txt`）：

```
NOTE|REBUILD|4 topics + 2 items for day 21
CHECK|OutstandingTopics.sub = priority order of due topics|PASS|expected=[12,2,4,14]|actual=[12,2,4,14]
CHECK|missing-from-priority slot14 appended last|PASS|expected=3|actual=3
CHECK|Done topic 7 not in topics file|PASS|expected=False|actual=False
CHECK|status=2 element is not due even with reps/interval set|PASS|expected=False|actual=False
NOTE|WHY|status2|retired (status=2 Done)
NOTE|STALE_CONTENT|rebuilt day 21: 4 topics + 2 items (was: OutstandingItems.sub content mismatch (cache has 1, expected 2))
NOTE|STALE_DAY|rebuilt day 21: 4 topics + 2 items (was: Outstanding day=20 but the current day is 21)
NOTE|SAME_DAY|rebuilt day 21: 5 topics + 2 items (was: OutstandingTopics.sub content mismatch (cache has 4, expected 5))
CHECK|stale Outstanding.sub rebuilt as items ++ topics|PASS|expected=[3,11,12,2,4,14]|actual=[3,11,12,2,4,14]
NOTE|PERF|elements=10000|rebuild_ms=62|topics=5000|items=5000
NOTE|PERF|fresh_cache_build_ms=16|topics=5000|items=5000
TOTAL|checks=76|fails=0
RESULT: ALL PASS
```

---

## 5. 第 4 步：在哪些地方调用重建（提案，未改别人的文件）

已实现（本任务范围内）：

1. **懒惰重建**：`smworkload.BuildTodayQueue` → `smoutstanding.EnsureOutstanding`。
   任何读今天队列的地方（`uWorkload`、`uLearnForm.SelectDueElements` 的调用方、
   `uSMMain.DoShowOutstandingQueue`……）都会在发现缓存不一致时就地重建。

需要其他 agent / 后续任务接的（按影响排序）：

2. `units/smelwindlearn.pas` `LearnGrade`（`:1475`）和 `LearnDone`（`:1781`）
   落盘之后：调用
   `smoutstanding.RebuildOutstanding(AColl, Topics, Items, Msg)`（或只删缓存
   `DeleteOutstandingCache` 让下一次 `BuildTodayQueue` 重建）。
   理由：评分/Done 改了 `+20/+16/+12`（Done 还把 `+1` 写成 2），同一天内缓存内容
   就过期；我们的 `EnsureOutstanding` 已经能自愈，主动重建可以少一次全量比较。
   **P9 已经把 Done 的 `status=2` 写进去了**（`LRN_STATUS_RETIRED`），
   本单元的 `EvaluateSlot` 已经消费这个标记 —— 两边语义已对齐（见 §2.1 / §1b）。
3. `units/uElWind.pas` `TElWind.LoadCollection`（`:5517`）/ 全局
   `LoadCollection`（`:1138`）打开集合后：`RebuildOutstanding`（原版就是
   打开时按日号判断是否重建）。我们的 `BuildTodayQueue` 是懒惰的，打开时不重建，
   但只要有人读队列就会自愈；显式调用可以保证"打开集合后的统计/界面计数"也是新的。
4. `units/smcommands.pas` `Remember` / `Reschedule` / `QueueElement`（`:793/:895/:974`）
   提交后，被改的元素也要从/向 Outstanding 队列移动（原版这三个命令会维护队列）。
   我们的 `EnsureOutstanding` 下一次调用会全量修正，这三个命令无需改动也能正确。
5. `units/smelwindlearn.pas` 的"统计被清空"路径（如做 Reset statistics）应当
   调 `smoutstanding.DeleteOutstandingCache`，复刻原版"删统计 → 删队列"的行为。

---

## 6. 集成驱动（在途工作树）

命令（`F:\Projects\逆向\sm19src\tools`）：

```
build_testworkflow2.cmd
testworkflow2.exe C:\sm19probe\P0B_RUN4
```

| | checks | fails | 说明 |
|---|---|---|---|
| 基线（本次开工前，同一工作树） | 324 | **28** | `C:\Users\25335\AppData\Local\Temp\p0b_baseline.txt` |
| 本次改动后（最终树，含其他 agent 在途改动） | 324 | **19** | `C:\Users\25335\AppData\Local\Temp\p0b_after4.txt` |

**与 P8 直接相关的检查**（2 条由 FAIL → PASS，1 条本来就 PASS）：

```
OUTSTANDING_CACHE|topics=[9,10,7,6,5,3,2]|items=[8,11,4]|topicsMtime=2026-12-01 20:55:46|itemsMtime=2026-12-01 20:55:46
CHECK|cached today-queue contains overdue item 1 (stale cache)|PASS|expected=True|actual=4     ← 由 FAIL 变 PASS
CHECK|rebuilt today-queue contains overdue item 1|PASS|expected=True|actual=4                  ← 原来就 PASS（隐藏缓存走 fallback）
CHECK|rebuilt today-queue does NOT contain the Done article|PASS|expected=True|actual=0        ← 由 FAIL 变 PASS
CHECK|overdue item 2 is in today's queue|FAIL|expected=True|actual=0                           ← 断言本身错，见 §6.2
```

前后字节证据（`C:\sm19probe\P0B_RUN4\info`，与 RUN3 相同）：

```
before: OutstandingTopics.sub 28B = 09 00 00 00 0A 00 00 00 07 00 00 00 06 00 00 00
                                     05 00 00 00 03 00 00 00 02 00 00 00      [9,10,7,6,5,3,2]
        OutstandingItems.sub  12B = 08 00 00 00 0B 00 00 00 04 00 00 00          [8,11,4]
        mtime = 2026-12-01 20:55:46   Outstanding day=10
after : OutstandingTopics.sub 32B = 09 00 00 00 0A 00 00 00 07 00 00 00 06 00 00 00
                                     05 00 00 00 03 00 00 00 02 00 00 00 11 00 00 00  [9,10,7,6,5,3,2,17]
        OutstandingItems.sub  16B = 08 00 00 00 0B 00 00 00 04 00 00 00 12 00 00 00  [8,11,4,18]
        Outstanding.sub       48B = items ++ topics
        mtime = 2026-12-03 02:20:28   Outstanding day=12
```

即新到期的 slot17（摘录 Topic）与 slot18（第 1 个 cloze Item）不再被旧缓存挡住。

### 6.1 剩下的 19 条 FAIL 归因（都不是 P8 代码）

| 组 | 条数 | 归属 | 说明 |
|---|---|---|---|
| `doc*/extract/cloze* repetitions.dat = interval+1` | 10 | **P4**（别人，在途） | 导入/挖空路径仍不写 `repetitions.dat`；与队列无关。学习路径的 5 条 `grade repetitions.dat` 本轮已被 P4 侧修好（本次运行里已 PASS） |
| `grade N workload today +1` | 5 | **P7**（别人，在途） | `workload.dat` 已有今天记录（P7 侧已修），但计数还没 +1 |
| `queue rebuild adds the 5 imported elements` / `5 cloze items` | 2 | **P1 断言过期** | `RebuildQueue`（测试端维护命令）现在 `added=0`：导入/挖空**已经**在维护 `priority.sub`（P1 已修）。这两条断言只有"导入不同步队列"时才通过，是反的 |
| `overdue item 2 is in today's queue` | 1 | **断言与题面规则矛盾** | `itemIds[1]=slot19`：§6 评分 Fail 后 `interval=4`，§8 `MakeDue(...,3)` 只把 `+20` 改成 3 天前 → `nextDay = 今天+1`，**本来就不是到期**。按题面 `上次复习日+interval <= 今天` 它不该在队列里；已逐字节核验（见 6.2），硬塞进去就是假做 |
| `partial queue fix is refused while 4 elements are missing` | 1 | **P1/P6 断言过期** | 队列已经自洽，`MoveToQueueTail` 成功，断言"被拒绝"不成立 |

> `Learn queue contains a Topic (extract)`（P10）在本轮最终运行时已由 P10 agent 修好并 PASS。

### 6.2 `overdue item 2` 的逐字节核算（为什么保持 FAIL）

`C:\sm19probe\P0B_RUN\info\ElementInfo.dat` 里 slot19：

```
+12 reps = 2      +16 interval = 4      +20 lastRep = 2026-11-30 02:12
firstDay = 2026-11-22 01:49  →  lastRep 集合日 = 9
nextDay  = 9 + 4 = 13 ；今天 = 12  →  nextDay > today  →  未到期
```

`MakeDue(Root, itemIds[1], 3)` 只改 `+20`（`testworkflow2.pas:386` 的注释与实现），
不改 `+16`。原版对同一记录也会判"明天到期"（1.3 的规则），所以它不进队列是**正确行为**。
若要把这条断言变成 PASS，只能把规则改成"`lastRep < today` 就算到期"（那样所有
复习过的元素天天到期），属于假做，故不做。

---

## 7. 验证结果汇总

最终验证在 **2026-12-03 02:18~02:22** 的同一份工作树上完成。注意此时
`smelwindlearn.pas`（P4/P7/P9）与 `uLearnForm.pas`（P10）还有另一个 agent 的在途改动，
本报告把"由谁引起"标清楚，不把别人的在途状态算成我的结果。

| 验证 | 结果 | 证据 |
|---|---|---|
| `C:\lazarus\lazbuild.exe sm19.lpi` | **绿（exit 0）** | 最终树，含我的改动 |
| `sm19.exe --open=<copy> --menuselftest=<file>` | **`RESULT: ALL PASS`**（exit 0） | `C:\Users\25335\AppData\Local\Temp\p0b_menuselftest4.txt` |
| `testoutstanding` | **76 checks / 0 fails / RESULT: ALL PASS** | `tools/outstandingobj/testoutstanding_out.txt` |
| 集成驱动 `testworkflow2` | 324 checks / **19 fails**（基线 28；2 条 P8 检查转 PASS） | `C:\Users\25335\AppData\Local\Temp\p0b_after4.txt` |
| `testtopicrepeat`（用最终树重编） | 168 checks / **1 failed**，见 §7.0 | `C:\Users\25335\AppData\Local\Temp\p0b_topic4.txt` |
| `testcommands` | **193 checks / 0 failures / RESULT: ALL PASS** | `C:\Users\25335\AppData\Local\Temp\p0b_commands.txt` |
| `testlearnreal --self`（用最终树重编） | **57 checks / 0 failed / RESULT: all checks passed** | `C:\Users\25335\AppData\Local\Temp\p0b_learn4.txt` |

### 7.0 `testtopicrepeat` 的 1 条 FAIL 不是本任务引起

```
[FAIL] Done: only +12/+13 +16/+17 +34..+39 +40..+43 changed   actual offsets: 1,12,16,18,34,40
```

- 多出来的是 `+1` 与 `+18` —— 这正是 **P9 agent 新实现的"原版 Done 标记"**
  （`smelwindlearn.pas` 里 `LRN_STATUS_RETIRED=2`、`+18 := 10`，本次 diff 可见）。
- `testtopicrepeat` 的 `uses` 里**没有** `smworkload`/`smoutstanding`，本任务的改动
  编译不进这个测试；该断言是 P9 改动落地后需要同步更新的期望值。
- 开工前用旧二进制（1:43 编译）跑同一份副本是 **168 checks / 0 failed**。
  （最终树重编后它才出现这 1 条 FAIL。）

### 7.1 改动文件 sha256（最终树）

```
smoutstanding.pas  D49AF9DD64515761EC509263048DE1FD77F25E649E4068A15832D146A0BDCBDF  938 行（新）
smworkload.pas     1C4E9DD1AB398E3BC969737AEFFD4B3172FCFF2168F1A85496ACA9FFC9663AF5  539 行（改）
testoutstanding.pas 418996AB468767E4430447A8A8671724BB263DD020B8B122C6EDF655BBD410E6  746 行（新）
build_testoutstanding.cmd（新，ASCII）
```

`git diff units/smworkload.pas` 的核心（逐字节证据由 git 给出）：

```diff
-  { Fast path: the original persists both queues. }
-  if FileExists(...OutstandingTopics.sub) and FileExists(...OutstandingItems.sub) then
-  begin
-    if ReadIntArray(...Topics, Topics) and ReadIntArray(...Items, Items) then
-    begin
-      Result := True;
-      Exit;
-    end;
-  end;
+  DayIdx := CollectionDayNumber(ACollection);
+  if smoutstanding.EnsureOutstanding(ACollection, DayIdx, Topics, Items,
+    Rebuilt, Msg) then
+  begin
+    Result := True;
+    Exit;
+  end;
```

## 8. 结论

- `Outstanding*.sub` 已从"只读的陈旧缓存"变成**由我们维护的派生数据**：
  `smoutstanding.RebuildOutstanding` 全量重算并两阶段落盘，
  `BuildTodayQueue` 每次调用都校验缓存内容、不一致就地重建。
- 到期材料不再遗漏：集成驱动里新到期的 slot17/slot18 进入今天的队列，
  Done 的文章不再出现在队列里，同一天评分后新到期的元素也会被发现。
- 原版的行为（何时重建、内容怎么算）有反汇编 + 原版产出集合的双重证据；
  原版"删统计 → 删队列且不重建"的路径也有本次实验证据（截图 + 逐字节 diff）。
- 明确没做的：`Outstanding.sub` 的 Topic/Item **交错随机化**（只写 items++topics，
  成员集合正确）；评分/Next repetition/Done 后的**主动**重建调用（在别人文件里，
  已写成 §5 的提案；懒惰重建已能兜底）；`overdue item 2` 那条与题面规则矛盾的断言
  （保持 FAIL，理由见 §6.2，不做假）。


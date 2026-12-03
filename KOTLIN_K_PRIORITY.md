# KOTLIN_K · 优先级与队列管理（阶段 3 · K 模块）交付报告

> 角色：`priority-queue`（K）· 工作目录 `F:\Projects\逆向\kotlin`
> 时间：2026-12-03 20:26 · 基线：230 单测全绿（阶段 1/2 收尾）
> 结论：**`PriorityManager` 6 个方法全部实现**（`engine/PriorityManager.kt`），
> `compileKotlin` / `compileTestKotlin` 通过；新测试类 **11 项全绿**（`OK (11 tests)`，主工程构建里复跑 14.4 s）；
> **全量套件最终 280 passed / 0 failed**（原 230 项零退化 + 本模块 11 + L/M/J 合计 39）；
> 4 个界面（队列面板 / 优先级 / 展开 / pending）**全部真调 `PriorityManager`**，
> 拖拽调序与 Spread 预览都已用真实窗口 + 真实写盘验证；6 张截图在 `C:\sm19probe\shots_kotlin\`；
> `C:\supermemo\systems\` 一个字节未被写（§11.1）。

---

## 1. 交付物

| 文件 | 说明 | 行数 |
|---|---|---|
| `src/main/kotlin/com/supermemo/engine/PriorityManager.kt` | **新文件**：`DefaultPriorityManager : PriorityManager`（契约 6 方法 + 预览/归一化/百分比纯函数） | 390 |
| `src/main/kotlin/com/supermemo/ui/priority/QueuePanel.kt` | 队列列表（拖拽调序、百分比条、到期状态、多选工具条） | 316 |
| `src/main/kotlin/com/supermemo/ui/priority/PriorityDialog.kt` | 对应 `uPriorityDlg`：Position / Percent / Increase·Decrease / Before·After | 296 |
| `src/main/kotlin/com/supermemo/ui/priority/SpreadDialog.kt` | 对应 `uSpreadPrioritiesDlg`：Spread / Increase / Decrease + **预览对照表** | 326 |
| `src/main/kotlin/com/supermemo/ui/priority/PendingDialog.kt` | 对应 `uSetPendingDlg`：Pending size / 位置 / 设为·取消 pending | 303 |
| `src/main/kotlin/com/supermemo/ui/priority/PriorityUi.kt` | 4 个界面共用的小组件（外壳 / 按钮 / 胶囊 / 滑杆 / 百分比条） | 261 |
| `src/main/kotlin/com/supermemo/ui/priority/PriorityShotMain.kt` | 截图 / 演示入口（独立 `main`，不参与主程序） | 159 |
| `src/test/kotlin/com/supermemo/engine/PriorityQueueTest.kt` | **新文件**：11 个用例，唯一临时副本 + 字节级断言 + 回滚 | 425 |
| `run-tests.ps1` | 测试类清单数组末尾追加 1 行 `com.supermemo.engine.PriorityQueueTest` | +1 行 |

未改任何禁改文件：`core/**`、`data/**`、`engine/` 下除 `PriorityManager.kt` 以外的（**`engine/Priority.kt` 只复用未改**）、
`ui/` 下除 `priority/` 以外的、`reader/**`、`tools/**`、`build.gradle.kts`、`run-tests.ps1` 除追加数组一行外未动。
**没有执行 `git commit`**，没有 `gradle clean`，没有删 `build/`。

> ⚠ 说明：`run-tests.ps1` 的数组里现在还有 L/M/J 三个模块各自追加的 3 行（`SettingsRegistryTest` /
> `WebPlanTest` / `EditorTest`），这 3 行不是我加的 —— 同一个文件被 4 个 agent 并发追加，
> 结果是对的，只是文件首行的 UTF-8 BOM 由别人的写入工具带进来了（脚本照常运行）。

---

## 2. 契约 6 个方法：怎么实现的

### 2.1 `queue(): List<PriorityEntry>`
* 顺序 = `info/priority.sub` 的顺序，`position` = 该数组的 **0 基下标**（契约字段语义）。
* `percent = 100 × (n − 1 − position) / (n − 1)`，`n = 1` 时 100（契约公式，见 §3.1 的口径讨论）。
* `isDue = dayIndex(+20) + interval <= today`，`today = CollectionReader.todayDayIndex()`（0 基，与
  `dueSlots` / `workload.dat` 同一套日号）。
  额外加了「本来就不进学习队列」的过滤（与 `ElementInfo.isQueueable` 同口径）：非 Topic/Item、
  `+1 = 2` 退役、`reps = 0 && interval = 0`（从未排程）。
  **理由**：不加这层，EXTEST 的根元素（Concept、interval 0）会被判「到期」，与
  `CollectionStore.dueSlots` / 状态栏的到期数对不上（实测 `queue()` 11 项里 10 项到期、root 未到期）。
* pending（`+1 = 0`）元素**不列出**（见 §4）。

### 2.2 `entryOf(slot): PriorityEntry?`
单条查询；不在 `priority.sub` / 空槽（`titleTextId = -1`）/ 越界 / pending → `null`。

### 2.3 `applyChange(change): Int`（核心）
先算「新队列」（纯函数 `planOf`），再**一次事务、一次 `putQueueOrder`** 写回，返回受影响元素数。

| action | 落位规则 | argument |
|---|---|---|
| `SET_POSITION` | 选中块整体插到 0 基下标（越界夹取） | 目标下标 |
| `SPREAD` | 按 `spreadFrom..spreadTo` 展开；**队列里靠前的成员拿区间上端**（更靠前），非成员相对顺序不动 | — |
| `CHANGE` | 每成员 `新% = 当前% + argument`（夹 0..100）后重新落位 | 百分点增量 |
| `MOVE_BEFORE` | 块插到参照槽位之前 | 参照 slot |
| `MOVE_AFTER` | 块插到参照槽位之后 | 参照 slot |
| `MOVE_TO_TOP` / `MOVE_TO_BOTTOM` | 块挪到队首 / 队尾 | — |

* **多选保持相对顺序**：成员按「在队列里的现有先后」排序（= 原版 `SortMembersByQueuePosition`），
  落位用 `RebuildQueue` 的同一算法（本文件 `rebuildQueue`，改成 0 基下标）。
  所以 `MOVE_TO_TOP(slots=[4,2])` 得到的是 `[4,2,…]`（4 在队列里本来就更靠前），**不是入参顺序** —— 与原版一致。
* 参数不成立（参照槽位不存在 / 参照就在选中块里 / 区间对成员数太窄 / 结果放不进队列）→ 返回 `0` 且**一个字节都不写**
  （测试 `moveBeforeAndAfterAreRelativeToTheReferenceSlot` 用集合 SHA-256 快照验证）。
* 可选元素里**不在队列里的会被忽略**（不报错），只对真实成员生效。

### 2.4 `setPending(slot, pending): Boolean`
* `pending = true`  → 写 `+1 = 0`；元素从 `queue()` 视图消失（物理上仍在 `priority.sub`，原因见 §4）。
* `pending = false` → **同一事务**里写 `+1 = 1` + `putQueueOrder(其余 + 该元素在队尾)`。
* 越界 / 空槽 → `false`；已经是目标状态 → `true`（幂等，不再写盘）。

### 2.5 `repairQueue(): Int`
1. 读 `priority.sub`；2. 丢掉死槽 / 越界 / 重复项；3. 保留其余原顺序；4. 缺的活元素**按槽位升序补到队尾**。
返回「删掉的 + 补上的」条数；队列本来自洽时返回 `0` 且**不写盘**（测试用快照验证）。
pending 元素照旧保留（它们是活元素）。算法与 `data/QueueOrder.afterAddingSlot` 同口径，保证结果一定是
`putQueueOrder` 能接受的「全部活元素的一个排列」。

### 2.6 额外暴露给 UI 的能力（不在契约里）
`rawQueue()`（priority.sub 原样）、`pendingSize()` / `pendingSlots()` / `pendingEntries()` / `titleOf()`、
`preview(change): List<Int>?`（**纯计算，不写盘**，Spread 的预览就是它）、`entriesOf(ids)`（把任意 id 序列变成条目，
预览「改后」列表用）、`percentAt` / `positionForPercent`（百分比 ↔ 下标纯函数）。

---

## 3. 三个必须钉死的口径（也是唯一需要 owner 确认的地方）

### 3.1 百分比方向：契约 **队首 = 100%**，原版显示 **队首 = 0%**
* 契约 `PriorityEntry.percent` 的公式是 `100 × (n−1−position)/(n−1)`、`position` 是 0 基下标
  ⇒ **队首 100%、队尾 0%**。任务书第 1 条测试也要求「percent 从 100 递减到 0、队首 slot 8」。
* 原版（`sm19src/units/smpriority.pas` 的 `SMPQueuePercentOfPosition`、`PRIORITY_POSTPONE_REPORT.md` §2 实测
  `#8 pos 1/11 pct 0.000 … #1 pos 11/11 pct 100.000`）与 `engine/Priority.kt` 的 `percentOfPosition` 是**反的**。
* **本实现：契约优先**。对外（`queue()` / `entryOf()` / `spreadFrom..spreadTo` / `CHANGE`）一律「队首 100%」；
  内部复用 `Priority.spread`（原版口径）时只做 `100 − p` 换算，换算点只有一个私有函数
  `toEnginePercent()`（契约口径 → 引擎口径）；反方向不需要换算（`percentAt` 直接按契约公式算）。
* 这样做的直接好处：`Increase`（百分比变大）= 更靠前，符合「优先级更高」的直觉，也和
  QueuePanel 里显示的百分比一致；代价是与原版状态栏 `Priority=0% (Post=1)` 的显示相反 —— 记为已知差异。

### 3.2 `CHANGE` 的 argument 是**百分点增量**（不是原版乘数）
* 原版 `uSpreadPrioritiesDlg` 的 `Change (%)` 是**乘数**（hint 原文：`Change=50% for Priority=2% will result in 1%`）。
* 契约把 `argument` 定义成整数「百分比变化量」，本实现按 `新% = 旧% + argument`（夹 0..100）解释：
  位置本身就是线性百分比，增量语义在 0%/100% 两端仍单调可控；乘数语义在 0% 附近会退化（`0 × 任何数 = 0`）。
  `+20` 再 `−20` 精确回到原队列（测试 `changeMovesByPercentagePointsAndIsReversible`）。
* 需要原版乘数语义时可以直接用 `Priority.change(ids, slots, increase, changePercent, …)`（已有实现，未改）。

### 3.3 `SPREAD` 的区间端点无序、第一个成员拿上端
* 用户在对话框里填的是「起始元素 %（靠前）/ 末尾元素 %（靠后）」，默认 40 / 10。
* 引擎按 `[min,max]` 归一，**队列里第一个成员拿较高的百分比**、最后一个拿较低的，保证「相对顺序不变」；
  因此 `spreadFrom=10, spreadTo=40` 与 `40,10` 等价，结果都是 `40, …, 10`（从靠前到靠后）。
* 落位复用 `Priority.spread`（原版算法），目标下标去重后不足时顺延，最后一个超出队尾 → 拒绝写盘（返回 0）。
* 实测（EXTEST，选 9/10/11 展开到 10%..40%）：`[8,7,6,5,3,4,9,2,10,11,1]`，
  三个成员落在 **40% / 20% / 10%**（11 项队列步长 10%，25% 这种中间值落不到整数下标上，与 Pascal 同表现）。

---

## 4. `pending` 的物理约束（为什么 `queue()` 要过滤 `+1 = 0`）

任务书写「pending = 把元素状态改成 0 并从队列移除」。但：

* `TxScope2.putQueueOrder`（以及原版 `SMPWriteQueue`）的成员护栏要求 `ids` **恰是全部活元素的一个排列**
  （长度 = 活元素数、不重、不漏、不含空槽）；
* pending 元素仍是活元素（`titleTextId ≠ -1`），**物理上不能从 `priority.sub` 删掉**；
* 原版本来也是这么做的：`priority.sub` 里包含 pending 元素（`REMEMBER_SCHEDULE_QUEUE.md` §5.4
  「`priority.sub` ✅ 队列顺序在这里（pending 元素也进这个数组）」），`uSetPendingDlg` 的 Pending size
  就等于这个数组的长度（R10 实测）。

所以本实现把「从队列移除」落在**视图层**：
* `setPending(true)`：`+1 = 0`，`queue()` / `entryOf()` 过滤掉它（于是「学习队列 −1」），
  `priority.sub` 顺序不动（`rawQueue()` / `pendingSize()` 仍能看到它）；
* `setPending(false)`：`+1 = 1` + 挪到队尾（真重排，一次提交）。

**分工**：完整的「打回 pending」还要把 `reps / interval / ratio / +40` 清零并写 `info/intact.dat`，
那是学习模块 `LearningEngine.queue(slot)`（`engine/Commands.kt` 已实现，与本文档口径一致）；
本模块只管「队列成员身份」，避免两处重置逻辑漂移。

---

## 5. 写盘与事务

* `applyChange` / `setPending(false)` / `repairQueue` 都只做**一次** `putQueueOrder`（整条 `priority.sub`），
  事务块里的 `putState` 与它**同一次两阶段提交**；块内抛异常 → 全部回滚（§7 用例 8 用集合 SHA-256 验证）。
* 所有写路径先过内存归一化 `normalizedQueue()`：丢死槽/重复、缺的活元素按槽位升序补队尾。
  这样**即使磁盘上的队列已经坏了，一次 `applyChange` 也能安全落盘**（归一化与业务动作合成同一次提交）。
* 与内存顺序相同则不写盘（`repairQueue` 返回 0 的场景、参数不成立的场景都不产生写 IO）。
* 本模块**不直接读写文件**，只经 `CollectionWriter`（`CollectionStore`）的事务层。

---

## 6. 界面（`ui/priority/`，4 个 + 共用组件 + 截图入口）

| 界面 | 对应原版 | 真调的引擎能力 |
|---|---|---|
| `QueuePanel` | `uOrderEditor` / 状态栏 Priority 列 | `queue()`；拖 `≡` 上下挪 N 行 → `applyChange(SET_POSITION)`；工具条 队首/队尾/上移/下移 → `MOVE_TO_TOP` / `MOVE_TO_BOTTOM` / `SET_POSITION` |
| `PriorityDialog` | `uPriorityDlg`（Alt+P） | Position 滑杆 → `SET_POSITION`；百分比滑杆 → `SET_POSITION`；`±5/10/25/50` → `CHANGE`；Before/After → `MOVE_BEFORE` / `MOVE_AFTER` |
| `SpreadDialog` | `uSpreadPrioritiesDlg`（'Modify Priorities'） | 三种模式 → `SPREAD` / `CHANGE`；**先 `preview()` 预览、再 `applyChange()` 写盘**；预览表逐行显示「改前 位置/% → 改后 位置/%」+ 预览后的完整队列顺序 |
| `PendingDialog` | `uSetPendingDlg` | `pendingSize()` / `pendingEntries()`；「移到第 N 位」→ `SET_POSITION`；「设为 pending / 取消 pending」→ `setPending()` |

* 所有界面的数据都来自真实集合（截图入口把 EXTEST 复制到 `C:\sm19probe\KT_K_SHOT_*` 再操作），
  **没有空实现 / 假数据**。
* Spread 的预览是**纯计算**：`preview()` 不写盘（用例 `spreadPreviewDoesNotTouchTheDisk` 用快照验证），
  点「应用」才写。
* 截图入口：`PriorityShotMain.kt`，5 个模式 `queue / priority / spread / pending / applied`。

---

## 7. 测试证据（11 项，`PriorityQueueTest`）

运行方式（主工程，构建产物直接跑 JUnitCore；与 `run-tests.ps1` 同一套路）：

```
java -cp <build/classes/kotlin/{main,test}+junit jars> org.junit.runner.JUnitCore com.supermemo.engine.PriorityQueueTest
→ JUnit version 4.13.2
  ...........
  Time: 14.403
  OK (11 tests)
```

| # | 用例 | 断言要点（实测值） |
|---|---|---|
| 1 | `queueMatchesPrioritySubWithContractPercent` | 长度 11；顺序 = `[8,9,10,11,7,6,5,3,4,2,1]`；队首 slot 8；percent = 100,90,…,0 严格递减；队尾 slot 1（Concept）`isDue=false`；`entryOf(99)/(12)` → null |
| 2 | `setPositionMovesElementAndWritesPrioritySubBytes` | `SET_POSITION(slot 1 → 0)` 得 `[1,8,9,10,11,7,6,5,3,4,2]`；`priority.sub` 字节逐字节等于 `Int32ArrayFile.encode(期望)`；越界 99 → 夹到队尾 |
| 3 | `moveBeforeAndAfterAreRelativeToTheReferenceSlot` | before 9 → `[8,1,9,…]`；after 9 → `[8,9,1,…]`；参照不存在 / 参照在块内 → 返回 0 且集合 SHA-256 不变 |
| 4 | `multiSelectionKeepsRelativeOrderForTopBottomAndPosition` | `MOVE_TO_TOP([4,2])` → `[4,2,8,…]`（按队列原先后，非入参顺序）；`MOVE_TO_BOTTOM([9,8])` → `[…,1,8,9]` |
| 5 | `spreadLaysMembersOverTheRangeKeepingTheirOrder` | 9/10/11 展开到 10%..40% → `[8,7,6,5,3,4,9,2,10,11,1]`；三个成员 40% / 20% / 10% 严格递减且都在区间内；非成员相对顺序不变 |
| 6 | `spreadPreviewDoesNotTouchTheDisk` | `preview()` 后集合 SHA-256 不变、内存队列不变；`applyChange` 的结果与 `preview()` **完全一致** |
| 7 | `changeMovesByPercentagePointsAndIsReversible` | slot 3（30%）+20 → 第 6 位（50%）；再 −20 → 原队列；队首 +50 仍 100%；多选整块保持内部顺序 |
| 8 | `setPendingFlipsStateAndQueueMembership` | true → `+1=0`、学习队列 11→10、`entryOf` null、`pendingSlots=[4]`、`priority.sub` 仍 11 条且顺序不变；false → `+1=1`、队列 11、`[8,9,10,11,7,6,5,3,2,1,4]`（队尾）、percent 0；越界/空槽 → false |
| 9 | `repairQueueFixesMissingAndStrayIds` | 破坏成 `[…,2,12]`（缺 1、多死槽 12）→ 返回 2、修成原队列、落盘字节正确；重复项场景同样返回 2；自洽队列 → 0 且不写盘 |
| 10 | `transactionRollbackLeavesTheCollectionByteIdentical` | `transaction { putQueueOrder(...); throw }` → 异常原样抛出；整个集合 SHA-256 快照不变；无 `.tmp/.bak` 残留；内存队列未变 |
| 11 | `percentAndPositionAreInverse` | 百分比 ↔ 下标纯函数：n=1 → 100%；越界夹取；11 个位置全部往返一致 |

夹具：`TestFx.freshProbe("K_PRIO_*")` —— **每次用例一份唯一的 EXTEST 副本**
（`C:\sm19probe\kt_runs\KT_K_PRIO_*_<pid>_<seq>`），所有写只落在副本上。

### 全量套件（同一台机器、同一份 `build/`，20:25 最终复跑）

```
===== TOTAL: 280 passed / 0 failed =====
  PASS  data.Real48Test 10 / ExtestReadTest 9 / RegistryComponTest 8 / TwoPhaseCommitTest 5
  PASS  data.CollectionStoreWriteTest 18 / TxScope2Test 17
  PASS  engine.SchedulerTest 18 / ExtractorTest 14 / ClozerTest 11 / CommandsEngineTest 16
  PASS  engine.WorkloadPriorityTest 22 / StatsTest 17 / SessionTest 15 / KnowledgeTest 6 / ImportTest 14
  PASS  reader.HtmlOffsetTest 6 / HtmlStyleTest 4 / HtmlTextStripTest 12 / OffsetBridgeTest 5 / PlainTextToHtmlTest 3
  PASS  engine.PriorityQueueTest 11          ← 本模块
  PASS  engine.SettingsRegistryTest 10 / WebPlanTest 11 / EditorTest 18   ← L / M / J
```
* **原 230 项全部通过**（逐类计数与基线一致：10+9+8+5+18+17+18+14+11+16+22+17+15+6+14+6+4+12+5+3 = 230）；
* 新增 `PriorityQueueTest` 11 项通过；
* 其余 39 项来自 L（`SettingsRegistryTest` 10）/ M（`WebPlanTest` 11）/ J（`EditorTest` 18）。
  20:14 那一次运行时 `EditorTest.formatterClearFormatRemovesTags` 曾失败 1 项（J 正在改），
  20:25 复跑已修好，全绿。

---

## 8. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 | 证据 |
|---|---|---|
| `30_k_queue.png` | 队列面板：11 行，`#8` 100% … `#1` 0%，10 行「到期」1 行「未到期」 | 控制台同时打印 `queue(11)=#8 #9 … #1`、`percent=100.0 90.0 … 0.0`、`due=#8 … #2`、`pendingSize=11` |
| `31_k_priority.png` | 调整优先级对话框（选中 slot 3：Position 8/11、0 基下标 7、Percent 30.0%），含 ±百分点按钮与 Before/After | 状态行「当前：slot 3「BBB second paragraph」第 8/11 位，优先级 30.0%（已到期）」 |
| `32_k_spread.png` | 展开优先级 + **改前改后预览表**：`#9 2(90%)→7(40%)`、`#10 3(80%)→9(20%)`、`#11 4(70%)→10(10%)`，并列出预览后的完整顺序 | 「预览（一个字节都没写）」；新顺序 `#8(100%) #7(90%) … #1(0%)` 与 §3.3 的实测一致 |
| `33_k_pending.png` | pending 对话框：Pending size 11 / 学习队列 11 / pending 0，每行带「设为 pending」 | 与 `pendingSize()` 真实值一致 |
| `34_k_applied.png` | **真写盘后**的队列：`#3` 从第 8 位升到第 5 位（60%） | 控制台：`applied CHANGE +30 on slot 3: affected=1`、`before=[8,9,10,11,7,6,5,3,4,2,1]`、`after=[8,9,10,11,3,7,6,5,4,2,1]`；副本 `info/priority.sub` 实测 = `8,9,10,11,3,7,6,5,4,2,1`（44 字节） |
| `35_k_drag.png` | **真拖拽调序后**：按住第 1 行 `≡` 往下拖 3 行，`#8` 落到第 4 位（70%），界面提示「拖动调序：影响 1 个元素 · 8 现在第 4 位（70.0%，一次提交写回 priority.sub）」 | 副本 `info/priority.sub` 实测 = `9,10,11,8,7,6,5,3,4,2,1`（拖拽入口 `onDragEnd` 的 `rows=(dy/行高)` = 3） |

截图脚本：`work/kcheck/shot2.ps1`（**自带 `HWND_TOPMOST` + `AppActivate`**，支持 `-ClickRel` / `-DragRel`）。
早期用的是 `C:\sm19probe\ui.ps1`，但 4 个 agent 同时在跑 Compose 窗口时它会抢不到前台，
把别人的窗口截进来（实测截到过 J 的编辑器窗口）；`shot2.ps1` 置顶后 6 张图重拍，日志在 `work/kcheck/shot2_<mode>.log`。

---

## 9. 与原版对拍

| 原版 | 证据来源 | 本实现 |
|---|---|---|
| `priority.sub` = 活元素的一个排列，index 0 = 队首 | `smprio.pas` / `PRIORITY_POSTPONE_REPORT.md` §2 | 读 `CollectionReader.queue()`，写 `putQueueOrder`（成员护栏由 A 层强制） |
| Position↔Percent 线性映射 | `SMPQueuePercentOfPosition` | 契约口径 + `100−p` 换算桥（§3.1） |
| Spread：成员按现有先后 → 目标百分比 → 目标下标，非成员保序，目标去重顺延 | `smpriority.pas SpreadPriorities` / §3.4.2 | 直接复用 `Priority.spread`（同算法） |
| Increase/Decrease = 百分比 × Change，可夹 Min..Max | §3.4.2 | `CHANGE` 用百分点增量；Min..Max 夹取未做（§10） |
| Element Priority（Alt+P）= Position/Percent/Before/After/Increase·Decrease，OK 后整表重排 | §3.4.1 | `PriorityDialog` 四组控件全接上 |
| `Setpendingordinal1` = 放到待复习队列第 N 位（直接重排 priority.sub）；Pending size = 数组长度 | R10 §2.6 / `uSetPendingDlg` | `PendingDialog` 的「移到第 N 位」+ `pendingSize()` |
| Priority 操作只改 `priority.sub`，元素记录一个字节不动 | §3.4.2 字段级结论 | `applyChange` 只写 `putQueueOrder`；测试用例 2/4/5 用字节断言 |
| 退役元素仍留在队列里（root Concept 在队尾） | `PRIORITY_POSTPONE_REPORT.md` §3.3 | EXTEST 实测：11 项里 slot 1（Concept、`+1=2`）在队尾、`isDue=false` |

---

## 10. 已知差异 / Open 清单（都是**有意的**，不是漏做）

1. **百分比显示方向与原版相反**（契约要求，§3.1）。若将来要和原版状态栏逐字对拍，需要契约改公式或 UI 层再翻一次。
2. **`CHANGE` 是百分点增量，不是原版乘数**（§3.2）。原版乘数语义仍可用 `Priority.change(...)`。
3. **`Spread` 的 Min/Max 夹取（`Limits`）没做**：`PriorityChange` 里没有区间字段，引擎只夹到 0..100。
   原版默认勾选 `Limit changes`（Min 1 / Max 50），行为差异只在「展开后仍越界」的场景出现。
4. **`Step` 控件没做**：原版 `StepEdit` 是「相邻成员之间隔几个优先级位置」，本实现按区间均分（与 Pascal 同算法）。
5. **`pending` 是视图层的成员身份**（§4）：完整「打回 pending」的字段清零在 `LearningEngine.queue(slot)`。
   `A` 层的 `dueSlots` 只看 `isQueueable`（`reps/interval`），不看 `+1`；所以**只调 `setPending(true)` 的元素仍会被
   `dueSlots` 选中**（除非同时走 `LearningEngine.queue`）。如果 lead 希望 `setPending` 一条命令就完成两件事，
   要么在 `setPending` 里补 `putSchedule(0/0/0)`，要么等 A 把 `+1 = 0` 并进 `isQueueable` —— 这是**需要 owner 决策**的点。
6. **`uOrderEditor` 的拖拽**：原版是整表拖拽编辑器；这里做成「拖 N 行 = SET_POSITION」的轻量版（列表内调序）。
7. **没有 undo**：原版 Priority 操作可撤销；契约没有 undo 接口，本模块不伪造。

---

## 11. 构建 / 安全 / 并发

### 11.1 安全
* 所有写操作只在 `C:\sm19probe\kt_runs\KT_K_PRIO_*`（测试）与 `C:\sm19probe\KT_K_SHOT_*`（截图）副本上；
  **没有任何路径写 `C:\supermemo\systems\`**。截图后核对：`C:\supermemo\systems\EXTEST\info\priority.sub`、
  `ElementInfo.dat` 仍是 `2026/11/23 12:33:38`、1534 字节（未被碰）。
* 没跑 `gradle clean`，没删 `build/`；没有 git commit。

### 11.2 构建（并发注意）
* `compileKotlin`：**BUILD SUCCESSFUL**（1m13s）；`compileTestKotlin`：**BUILD SUCCESSFUL**（30s）。
* 期间遇到两次**别人的**编译错误与一次 `OutOfMemoryError: GC overhead limit exceeded`——
  都是 4 个 agent 同时在同一个 `build/` 上编译导致的（任务书已经预警「并发编译会抢 build/」）。
  L 的 `engine/RegistryAdmin.kt:400`（`break/continue in inline lambdas`）修好后全量编译即通过。
* 还遇到一次瞬时的 Kotlin 后端 `CompilationException: Couldn't transform method node`
  （同一个 `build/` 上有人正在改文件时编译会偶尔炸），原命令重跑即 `BUILD SUCCESSFUL`；
  最终交付前 20:33 的复跑：`compileKotlin` / `compileTestKotlin` 绿 + `280 passed / 0 failed`。
* 截图也踩了同一个坑：别的 agent 的 Compose 窗口会抢前台，`ui.ps1` 的 `SetForegroundWindow` 抢不过时
  会截到别人的窗口。最终改用自写的 `work/kcheck/shot2.ps1`（`HWND_TOPMOST` + `AppActivate`）重拍全部 6 张。
* 为了在别人文件坏着的时候也能验证本模块，我另建了一个**私有校验工程** `work/kcheck/`
  （只复制 `core/data/engine(-2 个 L 文件)/ui-theme/ui-priority` 子集 + `TestFx` + `PriorityQueueTest`），
  在那里先跑通了 `OK (11 tests)`；最终结论仍以主工程 `build/` 的复跑为准。

### 11.3 与其它模块的边界（一次已经消失的失败）
* 20:14 的全量复跑里 `EditorTest.formatterClearFormatRemovesTags` 失败 1 项；
  `EditorTest` / `engine/Editor.kt` / `engine/Formatter.kt` / `ui/editor/` 是 **J 模块**的文件（不在我的所有权内），
  我没有改也不会改；J 在 20:2x 修好后，20:25 的全量复跑 **280 passed / 0 failed**。
* 同理，`engine/RegistryAdmin.kt`（L）在 20:03 前后的 `break/continue in inline lambdas` 编译错误也与我无关，
  L 修好后全量编译即通过。

---

## 12. 复跑命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
# 只跑本模块（快）：
java -cp "<build/classes/kotlin/main;build/classes/kotlin/test;junit+hamcrest+kotlin-test jars>" `
     org.junit.runner.JUnitCore com.supermemo.engine.PriorityQueueTest
# 截图（自带置顶，需先有 work/kcheck 的私有构建产物）：
powershell -NoProfile -ExecutionPolicy Bypass -File work/kcheck/shot2.ps1 -Mode queue -Out C:\sm19probe\shots_kotlin\30_k_queue.png
powershell -NoProfile -ExecutionPolicy Bypass -File work/kcheck/shot2.ps1 -Mode queue -DragRel '57,215,57,317' -Out C:\sm19probe\shots_kotlin\35_k_drag.png
```

---

## 13. 给 lead 的集成提示

```kotlin
// 接线（任一处拿到 CollectionStore / CollectionWriter 的地方）
val store = CollectionStore.open(path) ?: return
val priority = DefaultPriorityManager(store)          // 或 DefaultPriorityManager.open(store)

// 界面（ui/priority/）
QueuePanel(manager = priority, selected = sel, onSelectionChange = { sel = it })
PriorityDialog(manager = priority, slots = sel.toList())
SpreadDialog(manager = priority, slots = sel.toList())
PendingDialog(manager = priority, slots = sel.toList())
```
* 四个对话框都是「覆盖式」Composable（自带遮罩 + 卡片），直接叠在现有界面之上即可；
* `QueuePanel` 自带刷新（调完引擎自己重读），不需要外部 refreshToken；`refreshKey` 只用于外部强制重载；
* 如果 lead 的验收脚本要证据，`PriorityShotMain` 的 5 个模式 + `work/kcheck/shot_*.log` 是现成的。

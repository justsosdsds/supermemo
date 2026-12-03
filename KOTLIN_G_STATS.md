# Kotlin 迁移 · 阶段 2 · G 模块（统计 / 负载预测 / Auto-postpone）交付报告

> 日期：2026-12-03 · agent `stats-workload`
> 工作目录：`F:\Projects\逆向\kotlin` · 契约：`core/Contracts2.kt` 的 `StatsAndWorkload`
> 数据基线：`C:\supermemo\systems\EXTEST`（**只读**；所有写操作都在唯一临时副本上）

---

## 一、交付状态

| 项 | 结果 |
|---|---|
| 新增源码 | 9 个文件 / ~2.9k 行（engine 3 + ui 5 + 截图入口 1） |
| `gradle compileKotlin` | **SUCCESS**（`--no-daemon --offline -Pkotlin.incremental=false -Dkotlin.compiler.execution.strategy=in-process`） |
| `gradle compileTestKotlin` | **SUCCESS**（同上参数；见文末「最终落地状态」关于并发文件的说明） |
| `run-tests.ps1` | **215 passed / 0 failed**（其中 `engine.StatsTest` **17 / 17**；其余增量来自并行模块） |
| G 模块独立 side-build | `work/gcheck` compileTestKotlin **SUCCESS** + `StatsTest` **17 / 17**（隔离其他模块的在改文件） |
| 界面截图 | 4 张，`C:\sm19probe\shots_kotlin\{20,21,22,23}_*.png` |
| 写 `C:\supermemo\systems\` | **0 字节**（`ExtestReadTest.readingNeverChangesTheReferenceCollection` 同时复验通过） |
| git commit | 未做（lead 打了检查点 `a670cdb`，本模块文件已入库） |

```
PASS  data.Real48Test                    10
PASS  data.ExtestReadTest                 9
PASS  data.RegistryComponTest             8
PASS  data.TwoPhaseCommitTest             5
PASS  data.CollectionStoreWriteTest      18
PASS  data.TxScope2Test                  16
PASS  engine.SchedulerTest               18
PASS  engine.ExtractorTest               14
PASS  engine.ClozerTest                  11
PASS  engine.CommandsEngineTest          16
PASS  engine.WorkloadPriorityTest        22
PASS  engine.StatsTest                   17     ← 本次交付
PASS  engine.SessionTest                 15
PASS  engine.KnowledgeTest                6
PASS  reader.HtmlOffsetTest               6
PASS  reader.HtmlStyleTest                4
PASS  reader.HtmlTextStripTest           12
PASS  reader.OffsetBridgeTest             5
PASS  reader.PlainTextToHtmlTest          3
                    ===== TOTAL: 215 / 0 =====
```

### 文件清单（只改了任务书授权范围）

```
src/main/kotlin/com/supermemo/engine/Statistics.kt        310 行   纯函数 + 文件读取口径
src/main/kotlin/com/supermemo/engine/PostponeService.kt   741 行   两种推迟模式 + 唯一写盘出口
src/main/kotlin/com/supermemo/engine/StatsStore.kt        331 行   StatsAndWorkload 实现
src/test/kotlin/com/supermemo/engine/StatsTest.kt         596 行   17 个测试
src/main/kotlin/com/supermemo/ui/stats/StatsScreen.kt     235 行   统计面板（指标卡 + 图表 + 历史）
src/main/kotlin/com/supermemo/ui/stats/HistoryTable.kt    184 行   历史记录表格
src/main/kotlin/com/supermemo/ui/stats/StatsShotMain.kt   133 行   独立演示/截图入口（不参与主程序）
src/main/kotlin/com/supermemo/ui/workload/WorkloadChart.kt 272 行   Canvas 自绘柱状图（含叠加折线）
src/main/kotlin/com/supermemo/ui/workload/PostponeDialog.kt 367 行  推迟对话框（模拟预览 → 确认写盘）
```

授权范围外的三处**协调性**改动（不是功能改动，已在文末「协作记录」说明）：
`kotlin/run-tests.ps1`（追加一行测试类）、`.gitignore`（把 `ui/stats` 从 `stats/` 通配里捞回来）、
`kotlin/work/gcheck/**`（私有 side-build 与截图脚本，`work/` 本来就被 gitignore）。

---

## 二、数据来源与口径（全部实测对拍）

### 2.1 `stats/<name>.dat` —— 按天 int32，4 字节/天，index 0 = 集合第 0 天

| 文件 | 含义 | 缩放 | EXTEST 实测 |
|---|---|---|---|
| `burden.dat` | `round((Σitem + Σtopic) × 1000)` | ×1000 | **6333** |
| `itemburden.dat` | Item 侧 Σ(1/interval) | ×1000 | **1667** |
| `topicburden.dat` | Topic 侧 Σ(1/interval) | ×1000 | **4667** |
| `memorized.dat` | 已记住元素数 | 1 | 10 |
| `total.dat` | 元素总数 | 1 | 11 |
| `outstanding.dat` | 未完成总数（**按需增长的历史数组**） | 1 | 8 字节 = 2 天 `[0, 5]` |
| `retention.dat` | 当天保留率 | **×10000** | 9000 → **90.0 %** |
| `time.dat` / `time.tim` | 学习计时（单位未定论 / 12B 一条秒级） | — | 未使用（见「已知差异」） |
| `fi.dat` | 遗忘指数 | ×1000 | 0 |

**burden 的关键：先加后取整**。`1667 + 4667 = 6334 ≠ 6333`，真值是
`round((1.666667 + 4.666667) × 1000) = 6333`。`StatsTest.summaryMatchesThePascalSide`
用 `assertNotEquals(itemBurden + topicBurden, burden)` 把这条钉死。
实现直接复用 B 的 `Workload.burden`（同一份公式，避免两套口径）。

`stats/outstanding.dat` **不是「今天到期数」**：EXTEST 里它只有 2 天且末值 5，而今天实际到期 10 个。
所以 `StatsSummary.outstanding` 用元素现算（与 `CollectionStore.dueSlots` 同口径），
`statsSeries("outstanding")` 仍可读出来给界面做历史曲线。

### 2.2 `info/workload.dat` —— 8 字节/天（复用 `Workload.Day/parse/encode/bump`）

EXTEST = 72 字节 = **9 条**：`day0(0,0) day1(1,4) day3(2,0) day4(0,2) day6(0,1)`，合计 10。
它是**从集合第 0 天开始记账的日历**，不是「未来 N 天」——今天（2026-12-03）是第 11 天，
整份文件都落在过去。因此：

* `load(days)` = **文件窗口**（EXTEST 恒 9 条）= 用户任务书第 2 条测试的期望；
* `scheduleForecast(days)` = 按当前 interval **现算未来 30 天**，逾期元素**折进第 0 天**
  （栏状图的「今天」就是真实积压量；与 `Workload.predict` 故意不同，那边丢逾期）。

### 2.3 `info/RepetitionHistory.dat` —— 39 字节/条

EXTEST = 585 字节 = **15 行**，其中 11 行非空（slot 2..11），4 行是空行（slot=0 的残留）。
`+0` = 槽位号（实测 slot 2 出现两次、行号 3/4）、`+24` 实测为 **8/9/10/11**（都在 1..12 内）、
`+25` 全 65535（= 未记录，界面显示「—」）。空行由数据层过滤，行号保持文件原行号。

---

## 三、实现要点

### 3.1 `Statistics`（纯函数，无副作用）

```
parseStats / lastValue / retentionPercent      stats 序列（4B/天，retention ÷100）
burden / averageInterval / scheduledCount      现算口径
outstandingCount                               = Workload.rebuildOutstanding（与 dueSlots 同口径）
historyRows / historyOf / recentHistory        39B/条解析（空行过滤，行号保真）
workloadCalendar                               workload.dat 文件窗口
forecast                                       未来 N 天（逾期折进今天）
histogram                                      「到期绝对日号」→ 未来直方图
formatDate / formatDateTime                    TDateTime → "yyyy-MM-dd[ HH:mm]"
```

### 3.2 `PostponeService`（两种模式，唯一写盘出口）

**ORIGINAL（原版公式）**
```
elapsed = max(集合日 − 上次重复日号, +16 interval)        // 0 → 1
d0      = Round(elapsed × (1 + delay%/100)) − elapsed
delta   = clamp(Round(2 × d0 × √(优先级%/100)), min, max) // 夹的是 delta，不是结果
delta   < 1 → 1
new     = elapsed + delta ;  ratio = new / elapsed
优先级% = 100 × (queueIndex) / (queueLength − 1)
```

**FSRS（负载调平）**
```
d0     = max(1, 到期日 − 今天)                     // 相对今天，1 = 明天
S      ≈ max(1, interval)                          // 缺 stability 字段，代理值
dmaxR  = 二分求 R(d, S) ≥ RMin 的最大整数 d
dMax   = min(dmaxR, ceil(d0 × (1 + delay%/100)), maxInterval)，且 ≥ d0
目标   min Σ(L_t − L̄)² + γ Σ(δ_i/d0_i)²
算法   ① 按「可推空间 dMax−d0」小者优先，贪心放进增量代价最小的那天
       ② 坐标下降 refine（每步必不上升，最多 16 轮收敛）
```

> **R(t,S) 的出处**：`engine/Scheduler.kt` 里**没有** FSRS 实现；`engine/Priority.kt`
> 有 FSRS-6 的保留率曲线（`DECAY = −0.1542`、`FACTOR = 0.9^(1/DECAY) − 1`，即 `R(S,S)=0.9`），
> 本模块直接复用 `Priority.fsrsRetrievability`，**不是**任务书里 `(1 + t/(9S))^-1` 的简化式。
> 这一点比简化式更接近原版 FSRS-6 参数。

**Skip 条件**（收窄到契约 `PostponeParams` 能表达的部分）：
非 Topic/Item、未排程（reps=0 且 interval=0）、`priorityLimit` 命中前 N 个、
`dilute=false` 且今天未到期、FSRS 无可行日。契约里没有 skip interval / skip FI /
skip AF / skip postpone 四个门限 → 默认等同「不启用」，记为已知差异。

### 3.3 写盘字段（`simulate = false` 时，**一次两阶段提交**）

| 字段/文件 | 值 | 说明 |
|---|---|---|
| `+16` interval | newInterval | ✅ |
| `+34` ratio | newInterval / elapsed | ✅（语义与 Scheduler 的 ratio 同构） |
| `+49` TotalPostpones | 原值 + 1 | ✅（A 新补的 `TxScope2.putPostponeCounters`） |
| `+53` RecentPostpones | 原值 + 1 | ✅ |
| `repetitions.dat[slot−1]` | 上次重复日号 + newInterval | ✅ 绝对到期日号 |
| `workload.dat` | 旧到期日 −1、新到期日 +1 | ✅ |
| `Outstanding{Topics,Items,}.sub` | 推迟后的当天队列（items ++ topics） | ✅ `putOutstanding` |
| `collection.ini [Learning] Outstanding day` | 今天（0-based） | ✅ `putOutstandingDay` |
| `+12` reps / `+18` / `+20` / `+28` AF / `+40` | **不动** | 单测逐字段断言 |

`simulate = true` 时**一个字节都不写**：由 `StatsTest.simulateWritesNotASingleByte`
用 `TestFx.snapshot`（全集合 SHA-256）在 ORIGINAL / FSRS 两种模式各跑一次后断言。

### 3.4 「卡数据的读取口径」——唯一一处字段级偏离（诚实记录）

原版 `smautopostpone` 的 elapsed 用元素 `+0x12`（= `+18`，上次重复的集合日序号），
`FSRS_AUTOPOSTPONE.md §1.3` 用「`+18 == dayIndex(+20)+1`」全覆盖验证过。
但**本仓库的写入器不维护 `+18`**：`putSchedule` 只写 `+12/+16/+28/+34/+20/+40`，
新建元素 `+18=1`，只有 Done 路径写 `dayIndex+1`。于是 Topic 重复过之后 `+18` 会滞后于 `+20`。

处理：读卡时取 **`max(+18, dayNumber(+20))`**（两者都是同一量的估计，取更近的一次），
`+18` 非法（0 / 大于今天）时只用 `+20`，都不可用退回今天。
* 纯原版数据里两者恒等 → **行为与原版逐值一致**（EXTEST 11 条全部 `+18=1 = dayIndex(+20)+1`）；
* 我们自己写过的数据不会被滞后的 `+18` 放大 elapsed。

### 3.5 舍入：Pascal 的 `Round` 是「.5 取偶」

`d0` 与 `delta` 的 `Round` 用 `Scheduler.roundHalfEven`（FPC 语义），**不是** Kotlin 的
`roundToLong`（.5 向上）。二者只在恰好 `.5` 时不同：`elapsed=5, delay=30%` → `6.5`，
FPC 给 **6**（d0 = 1），`roundToLong` 会给 7。
⚠ B 的 `Priority.originalD0/originalDeltaRaw` 用的是 `roundToLong`；两实现在非 `.5` 值上完全相同，
本次刻意按 Pascal 语义实现并在 `StatsTest.originalFormulaStepByStep` 里钉死（含 2.5→2、3.5→4）。

### 3.6 抖动

真推迟（`simulate=false`）时按 §2.7 给 delta 叠抖动；**预览不加**。
种子是 `todayDayIndex×7919+13` 的确定性 LCG 序列（同一天可复现、换一天会变），
而不是原版的计时器随机源 —— 便于复现实验，记为已知差异。
实测可见：预览 `最大推迟 +19 天 / burden 6333→604`，真写 `+21 / 6333→584`（截图 22 vs 23）。

---

## 四、实测证据

### 4.1 EXTEST 汇总（`Report` 直接打印）

```
summary: live=11 memorized=10 outstanding=10 burden=6333 itemBurden=1667 topicBurden=4667
         retention=90.0% avgInterval=2.50
load(): 9 days -> sum=10 nonzero=[1:5 3:2 4:2 6:1]
scheduleForecast(30): total=10, day0=10, dates[0]=2026-12-03
cards=10 queueLength=11 todayDayNumber=12
```

与 Pascal 侧对照：`items 1/3+1+1/3 = 1.666667 → 1667`、`topics 1+1/6+1+1+1+1/4+1/4 = 4.666667 → 4667`、
总量 `6333` —— 与 `stats/burden.dat`、`itemburden.dat`、`topicburden.dat` 逐值相等。

### 4.2 Auto-postpone 逐卡决策（delay=50%，min=1，max=36500，simulate=true）

ORIGINAL（elapsed 全为 11 = 今天 12 − 上次重复 1；d0 = Round(11×1.5) − 11 = 5）：

| slot | type | iv | elapsed | d0 | delta | new | chosen | prio% | changed |
|---|---|---|---|---|---|---|---|---|---|
| 2 | Topic | 1 | 11 | 5 | 9 | 20 | 9 | 90 | ✓ |
| 3 | Topic | 6 | 11 | 5 | 8 | 19 | 8 | 70 | ✓ |
| 4 | Item | 3 | 11 | 5 | 9 | 20 | 9 | 80 | ✓ |
| 5 | Topic | 1 | 11 | 5 | 8 | 19 | 8 | 60 | ✓ |
| 6 | Topic | 1 | 11 | 5 | 7 | 18 | 7 | 50 | ✓ |
| 7 | Topic | 1 | 11 | 5 | 6 | 17 | 6 | 40 | ✓ |
| 8 | Item | 1 | 11 | 5 | 1 | 12 | 1 | 0 | ✓ |
| 9 | Topic | 4 | 11 | 5 | 3 | 14 | 3 | 10 | ✓ |
| 10 | Topic | 4 | 11 | 5 | 4 | 15 | 4 | 20 | ✓ |
| 11 | Item | 3 | 11 | 5 | 5 | 16 | 5 | 30 | ✓ |

`changed=10 / total=10 / maxChange=19 / burden 6333 → 604`
`load before = [10 全在今天]` → `load after = 1:1 3:1 4:1 5:1 6:1 7:1 8:2 9:2`

FSRS（同参数，RMin=0.9、γ=1.0）：

| slot | iv | d0 | delta | new | chosen | prio% | R(chosen) |
|---|---|---|---|---|---|---|---|
| 2 | 1 | 1 | 11 | 12 | 1 | 90 | 0.9000 |
| 3 | 6 | 1 | 7 | 13 | 2 | 70 | 0.9573 |
| 4 | 3 | 1 | 10 | 13 | 2 | 80 | 0.9254 |
| 5 | 1 | 1 | 11 | 12 | 1 | 60 | 0.9000 |
| 6 | 1 | 1 | 11 | 12 | 1 | 50 | 0.9000 |
| 7 | 1 | 1 | 11 | 12 | 1 | 40 | 0.9000 |
| 8 | 1 | 1 | 11 | 12 | 1 | 0 | 0.9000 |
| 9 | 4 | 1 | 9 | 13 | 2 | 10 | 0.9403 |
| 10 | 4 | 1 | 9 | 13 | 2 | 20 | 0.9403 |
| 11 | 3 | 1 | 10 | 13 | 2 | 30 | 0.9254 |

`changed=10 / total=10 / maxChange=11 / burden 6333 → 801`
`load after = 1:5 2:5`（10 张摊到两天）—— 全部 `R ≥ 0.9`，无一卡违约。

### 4.3 单测覆盖（`engine.StatsTest`，17 个）

| 测试 | 断言要点 |
|---|---|
| `summaryMatchesThePascalSide` | 11 活元素 / 1667 / 4667 / **6333** / 10 记忆 / 90.0 % / 2.5 天 / 10 到期；`burden ≠ item+topic` |
| `statsFilesAreReadWithTheDocumentedScale` | 40B=10 天、末值 6333、retention ÷100 |
| `loadReadsNineWorkloadDays` | **9 天**（EXTEST 基线）、逐日 `(1,4)/(2,0)/(0,2)/(0,1)`、day0 = 2026-11-22 |
| `scheduleForecastPutsTheOverdueBacklogOnToday` | 逾期 10 个全落 day0、日期 = 2026-12-03 |
| `historyRowsCarrySlotAndGrade` | 15 行 / 11 非空 / `+0` 是槽位号 / `+24` ∈1..12 / 行号保真 / recentHistory 过滤空行 |
| `originalFormulaStepByStep` | d0 / raw delta / clamp **delta**（max=8 → new=18 而非 8）/ min 夹取 / `.5` 取偶 |
| `originalPlanForOneCard` | prio% 44.4444、delta 7、new 17、chosenDay 7 |
| `originalSkipsAndDilute` | NOT_DUE / dilute / PRIORITY_LIMIT / NOT_SCHEDULED / NOT_ITEM_TOPIC |
| `fsrsLevelsTheLoadAndKeepsRetentionConstraint` | `ΣL²` 100 → 50、每卡 `R ≥ RMin`、只推后不缩短 |
| `fsrsRespectsRMinOnTheRealCollection` | 真实集合上全部 changed 卡 `R ≥ 0.9` |
| `simulateWritesNotASingleByte` | 两模式各跑一次预览，**全集合 SHA-256 不变** |
| `applyWritesTheOriginalPostponeFields` | +16=20 / +34=2.0 / +49=+53=1 / reps=21 / workload 旧−1新+1 / Outstanding 三文件 / ini day=11；+12/+18/+20/+28/+40 不动 |
| `realAutoPostponeChangesTheCopy` | 预览不写 / 真写改盘 / interval 只增 / changed = 变长数 / +49+53 只写在被推卡 / 到期队列减少 changed / ini 缓存日号 |
| `boundaryAllDue` | 全到期 6/6 可推、今天被摊薄、总数守恒 |
| `boundarySingleCard` | 队列只有 1 个 → prio 0% → delta=min=1；FSRS 单卡安全 |
| `boundaryRMinVeryHigh` | RMin=0.999 → 全部 INFEASIBLE、changed=0、不抛；`fsrsMaxDays` 单调 + 二分正确 |
| `burdenOfShowsTheLevelingEffect` | `Σ1/iv ×1000` 的先加后取整（200 → 100） |

---

## 五、界面

| 文件 | 内容 |
|---|---|
| `ui/stats/StatsScreen.kt` | 8 张指标卡（活元素/已记忆/今天到期/平均间隔/总·Item·Topic burden/保留率）+ 未来 30 天负载图 + workload.dat 历史日历 + 复习历史表；只读，不产生副作用 |
| `ui/stats/HistoryTable.kt` | 复习历史表（#/槽位/reps/lapses/时间/评分/新间隔），空行已过滤，评分码 1..5/10/11/12 有名字与配色 |
| `ui/workload/WorkloadChart.kt` | **Compose Canvas 自绘**堆叠柱状图（Topic 蓝 / Item 紫），可叠「推平前」折线；纯自绘不引图表库 |
| `ui/workload/PostponeDialog.kt` | delay%/min/max/模式/priorityLimit/dilute；**「模拟预览」用 simulate=true 先跑**，画推平前（折线）/后（柱）+ 可推·会改·最大推迟·burden 前后，**确认后才 simulate=false 写盘** |
| `ui/stats/StatsShotMain.kt` | 独立演示/截图入口（主窗口 `MainScreen.kt` 属 C 模块，本模块不改它；接线方式见 §7.2） |

### 截图（`C:\sm19probe\shots_kotlin\`）

| 截图 | 内容 |
|---|---|
| `20_stats.png` | 统计面板：11 / 10 / 10 / 2.5 天 / 6333(1667+4667) / 90.0%；未来 30 天图（今天 10 个逾期柱）；workload.dat 9 天日历；历史表（全部真实 EXTEST 数据） |
| `21_history.png` | 复习历史 11 行拍全：行号 3..13、槽位 #2..#11、时间、评分码（Done/Next/码 8/码 9）、新间隔「—」 |
| `22_postpone_preview.png` | 推迟对话框预览态：**「simulate = true，一个字节都没写」**、可推 10/10、最大 +19 天、burden 6333→604、推平前折线 vs 推平后柱 |
| `23_postpone_written.png` | 点「确认推迟（写盘）」之后：`已写入：10 张卡（+16 interval / +34 ratio / repetitions.dat / workload.dat，一次提交）`、可推 10/10、最大 **+21** 天（抖动只在真推迟时加）、burden 6333→584；背景统计面板同步刷新（总 burden 584、未来 30 天图出现分布、历史不变） |

截图全部跑在**唯一临时副本** `C:\sm19probe\KT_G_SHOT_*` 上；`C:\supermemo\systems\` 未被写。

---

## 六、构建与复现

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1     # 209 / 0

# G 模块私有 side-build（不改主 build/，并发安全；只编 core/data/engine/theme/stats/workload）
& $g -p work/gcheck compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File work\gcheck\run.ps1  # StatsTest 17/17

# 截图（起独立窗口，拍完自动杀进程）
powershell -NoProfile -ExecutionPolicy Bypass -File work\gcheck\shot.ps1 -Mode stats    -Out C:\sm19probe\shots_kotlin\20_stats.png
powershell -NoProfile -ExecutionPolicy Bypass -File work\gcheck\shot.ps1 -Mode history  -Out C:\sm19probe\shots_kotlin\21_history.png
powershell -NoProfile -ExecutionPolicy Bypass -File work\gcheck\shot.ps1 -Mode postpone -Out C:\sm19probe\shots_kotlin\22_postpone_preview.png
```

---

## 七、接线方式（给 lead / C 模块）

### 7.1 打开集合后拿 `StatsAndWorkload`

```kotlin
val store = StatsStore.open(collectionPath)          // 内部 CollectionStore.open + 包一层
// 或者已有 writer 时：StatsStore.create(writer)
// 只读汇总：StatsStore.readOnly(path)
val stats: StatsAndWorkload = store
```

### 7.2 两个界面

```kotlin
StatsScreen(stats = store, selectedSlot = controller.currentSlot,
            onRequestPostpone = { postponeVisible = true })
if (postponeVisible) PostponeDialog(store = store, onDismiss = { postponeVisible = false },
                                    onApply = { controller.refreshCollection() })
```

`PostponeDialog` 的「模拟预览」内部自己调 `store.autoPostpone(params.copy(simulate = true))`，
确认按钮才调 `simulate = false`；界面层**不需要**自己判断写不写盘。

---

## 八、已知差异 / 限制（诚实记录）

| # | 项 | 状态 |
|---|---|---|
| 1 | elapsed 用 `max(+18, dayNumber(+20))` 而不是只看 `+18` | 因为本仓库写入器不维护 `+18`（见 §3.4）；纯原版数据下等价 |
| 2 | `Round` 用 FPC 的 `.5` 取偶；B 的 `Priority.originalD0` 用 `.5` 向上 | 非 `.5` 值完全相同；本模块按 Pascal 语义，已单测钉死 |
| 3 | Skip 门限只有契约里的 5 条 | 契约 `PostponeParams` 没有 skip interval/FI/AF/postpone，原版这四个门限等同一律不启用 |
| 4 | FSRS 的 S 用 `interval` 代理、R 按「从今天起的偏移 d」求值 | 与 B 的 `Priority.fsrsLevel` 同口径；如果按 `daysSinceRep + d` 求 R，RMin=0.9 的到期卡会全部无解（这个近似在报告里明说） |
| 5 | FSRS 是「贪心 + 坐标下降」，不是全局二次规划 | 约束 (C1)(C2)(C3) 与原版一致，目标函数显式实现（γ=1、RMin=0.9 固定，契约没暴露这两个参数）；不解最优点 |
| 6 | 抖动种子按天确定性生成 | 原版用计时器随机源；可复现性优先，记为差异 |
| 7 | `+34` 写 `new/elapsed` | 任务书公式如此；B 的 `Priority.applyPostpone` 写 `new/oldInterval` —— 两处语义不同，已在报告标注（原版文档本身也两说） |
| 8 | `+18` 真推迟时不更新 | 原版推迟也不改 `+18`（它不是一次重复），保持不动 |
| 9 | `stats/time.dat` 单位仍未定论 | 不用它算「预计分钟数」，界面不显示分钟 |
| 10 | `stats/outstanding.dat` 是历史数组，不是今天到期数 | `summary().outstanding` 现算；历史数组另给 `statsSeries("outstanding")` |
| 11 | 主窗口没有统计/推迟入口 | `MainScreen.kt` 属 C 模块（本次禁止改）；已给独立演示 main + §7 接线片段 |
| 12 | 截图里的评分码 8 / 9 显示为「码 8 / 码 9」 | EXTEST 历史里确实有 8/9（原版文档只定义了 1..5/10/11/12），不猜语义，原样显示 |

---

## 九、协作记录（非功能改动）

| 文件 | 改动 | 原因 |
|---|---|---|
| `kotlin/run-tests.ps1` | 在 `WorkloadPriorityTest` 后**追加** `'com.supermemo.engine.StatsTest'` | 不加的话官方测试入口跑不到本模块；只加一行，未动别人的行 |
| `.gitignore` | 在 `stats/` 通配后加 `!kotlin/src/main/kotlin/com/supermemo/ui/stats/` + `/**` | `stats/` 本意是集合数据目录，但它把 UI 包 `ui/stats/` 也忽略了（`git check-ignore` 实测确认），否则这批源码不会进仓库 |
| `kotlin/work/gcheck/**` | 新增私有 side-build、`run.ps1`、`shot.ps1`、`Report.java` | 避免与 E/F/H 的并发构建抢 `build/`（`work/` 本来就在 gitignore 里） |
| `engine/PostponeService.kt` 写盘 | 使用 A 新补的 `TxScope2.putPostponeCounters / putOutstanding / putOutstandingDay` | 2026-12-03 lead 通知已可用；补齐了 B 报告里「postpone 不写 +49/+53 / Outstanding」的缺口 |

---

## 十、最终落地状态（2026-12-03 19:28 复核）

| 项 | 结果 |
|---|---|
| 官方构建 | `gradle compileTestKotlin`（含全部并行模块）**BUILD SUCCESSFUL** |
| 官方测试 | `run-tests.ps1` = **215 passed / 0 failed**（`engine.StatsTest` 17/17） |
| G 模块隔离构建 | `work/gcheck` compileTestKotlin **SUCCESS**；`StatsTest` **17/17** |
| 仓库 | lead 的检查点 `a670cdb` 已包含本模块 9 个文件与 `.gitignore`/`run-tests.ps1` 的改动 |
| 参考集合 | `EXTEST\info\ElementInfo.dat` SHA-256 = `ECEC7FAC…0C413E`，mtime 仍是 2026-11-23 12:33:38（未被写过） |

> 复核期间遇到过一次**与本模块无关**的并发编译错误：`ui/learn/SessionSmoke.kt`
> （学习 UI 模块正在改）报 `Unresolved reference 'queue'`；对方修好后官方构建恢复绿。
> 本模块 9 个文件在该窗口期内用 `work/gcheck` 独立构建验证，始终 17/17 通过。

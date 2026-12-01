# SuperMemo 19：学习负载预测（Workload）与 Topic/Item 混合学习队列

> 状态：**核心格式与关键规则已解出并经数据/反汇编双向验证**；少数细节（评分权重、time.tim 纪元）明确标为未解。
> 日期：2026-12-01  · 执行人：agent-16
> 证据根目录：`F:\Projects\逆向\work\wl16\`（`wl_decomp*.txt` 是 Ghidra 反编译原文）
> 反汇编方法：Ghidra 12.2 headless，工程 `F:\Projects\逆向\ghidra_proj\sm19`（已分析好的 sm19.exe），脚本 `F:\Projects\逆向\ghidra_scripts\WlProbe*.java`

---

## 0. 结论速览

| 问题 | 结论 | 置信度 |
|---|---|---|
| `info/workload.dat` 格式 | **无文件头，8 字节/天**：`u16 当天 Item 数`、`u16 当天 Topic 数`、`u32 未用（恒为 0）`；第 0 条记录 = 集合第一天 | **确定**（反汇编 + 3 个集合逐字节吻合） |
| 天序号基准 | 天 #0 = `ElementInfo.dat` 第 0 条记录的 `+20`（TDateTime）所在日期；记录 #d = 第一天 + d 天 | **确定** |
| 负载预测怎么算 | 元素下次复习日 = `+20`（上次复习）+ `+34`（间隔天数），按天计数；与 workload.dat 是同一套桶 | **确定**（本报告第 2 节验证 5/6 个集合逐字节一致） |
| burden 是什么 | **当前区间下平均每天要复习的元素数**：`burden = Σ(1/interval)`，Item 与 Topic 分开统计（×1000 存整型） | **确定**（EXTEST 1.666667/4.666667 与 stats 完全吻合） |
| Topic/Item 怎么混 | 两个独立列表 → 学习队列 = 按「Topic 比例」贪心交错（p=5 就是 95% 先放 Item）；重建时先 Items 再 Topics | **确定**（反汇编 `FUN_0096a110` + 文件顺序吻合） |
| 队列何时重建 | 集合**天号变化**时（`collection.ini [Learning] Outstanding day` ≠ 当天天号） | **确定**（反汇编 `FUN_a5fd60`） |
| 学习量上限 | 没有写进 workload.dat 的硬上限；`[Stats] Max outstanding` 只是统计量 | **较确定**（未找到 cap 字段） |
| `time.tim` | 12 字节/条 = `(起始, 结束, 0)`，两个 u32 是单调秒级时钟（差值=单次复习耗时），**绝对纪元未解** | 部分 |

---

## 1. `info/workload.dat` 的确切格式

### 1.1 布局

```
偏移   类型        含义
+0     Word        该天要复习的 Item 数
+2     Word        该天要复习的 Topic 数
+4     LongWord    未使用/保留（所有实测集合恒为 0；原版追加新记录时写 0）
记录长度 = 8 字节，记录号 d = 集合第一天 + d 天
文件无文件头、无魔数、无结束标记
```

- **文件长度 = 8 × 天数**。新建集合默认 72 字节 = 9 天；当天数超过已有长度时按 8 字节追加。
  - EXTEST 72 B = 9 天（用到第 6 天）
  - ABC 72 B = 9 天
  - `ABC of SuperMemo 19.bak_verify` 160 B = 20 天（用到第 19 天）

### 1.2 天序号怎么定（关键）

天 #0 = `info/ElementInfo.dat` **第 0 条记录**的 `+20` 日期（这条记录是"集合头"，115 字节的普通元素记录，`type=4` Concept 根）。

| 集合 | ElementInfo[0].+20 | workload.dat 非零记录 | 元素推算 | 一致 |
|---|---|---|---|---|
| EXTEST | 2026-11-22 01:49 | #1 (1,4) #3 (2,0) #4 (0,2) #6 (0,1) | 间隔 1 天：1 Item+4 Topics；3 天：2 Items；4 天：2 Topics；6 天：1 Topic | ✅ |
| ABC | 2026-11-22 01:49 | #1 (0,1) | 唯一活 Topic，间隔 1 天 | ✅ |
| ABC.bak_verify | 2026-11-05 12:52 | #13 (0,1) #15 (1,5) #19 (0,1) | 11-18：1 Topic；11-20：1 Item+5 Topics；11-24：1 Topic | ✅ |

EXTEST 的原始字节（72 B）：

```
00 00 00 00 00 00 00 00   #0  2026-11-22  items=0 topics=0
01 00 04 00 00 00 00 00   #1  2026-11-23  items=1 topics=4
00 00 00 00 00 00 00 00   #2  2026-11-24  empty
02 00 00 00 00 00 00 00   #3  2026-11-25  items=2 topics=0
00 00 02 00 00 00 00 00   #4  2026-11-26  items=0 topics=2
00 00 00 00 00 00 00 00   #5  2026-11-27  empty
00 00 01 00 00 00 00 00   #6  2026-11-28  items=0 topics=1
...（#7,#8 全 0）
```

> 注意：任务书里「72 字节 = 18 个 int32」的猜测不成立。按 int32 读会得到 262145 / 131072 / 65536 这类"怪数"，因为它们正好是 `(topics<<16)|items`。按 8 字节/天读一切自洽。

### 1.3 反汇编证据

| 函数 | 作用 | 关键片段 |
|---|---|---|
| `FUN_00a546bc` | 打开 workload.dat | `path := coll + "\info\workload.dat"; Stream.LoadFromFile(path)` |
| `FUN_00a54548` | 创建 workload.dat | 同上 + `Seek(8)` + 保存（"Cannot create Workload.dat file"） |
| `FUN_00a5eddc` | 读某一天的负载 | `read 4 bytes → {u16 itemCount, u16 topicCount}`，返回 `items+topics`；参数是**天号**，不是字节偏移 |
| `FUN_00a6bad4` | 元素复习后更新当天计数 | 复制 118 字节元素记录 → `day := 元素记录 +0x?（上次复习日）+ 间隔` → **while day > StreamSize do 追加一条全 0 记录**（追加时写 `u16=0,u16=0,u32=0` 共 8 字节）→ 定位到该天 → 读 8 字节 → `if 是 Item then items+=1 else topics+=1` → 写回 8 字节（第 4 个双字原样保留） |
| `FUN_00a333e0` | 校验复习计划（对应菜单里的 Verify collection） | 循环 `day := 1..LastDay` 逐日读记录，和 ElementInfo 统计值比较，报错串：<br>`"Wrong item count on <date> (Day #n) Expected: x Found: y"`<br>`"Wrong topic count on ..."`<br>`"Furthest day recorded in Workload.dat is ..."`<br>`"Non-zero burden before last repetition date"` |
| `FUN_00a82a7c` | 重算 "Last Day" | 从缓存 `+0x9b` 起逐天读负载，直到某天非空或到达今天 |

结论：文件就是**按天计数的缓存表**，既不存日期也不存分钟数；"预测"= 把它和 ElementInfo 算出来的结果对账。

---

## 2. 负载预测公式

### 2.1 预测（每天要复习多少）

对每个活元素（`TitleId != -1`）：

```
下次复习日 = DayOnly(+20 上次复习时间) + Round(interval)
interval   = DecodeAF(记录 +34..+39)      // 和 A-Factor 同一套 Real48 编码
```

- 元素类型 `+0`：**0 = Topic，1 = Item，4 = Concept**（Concept 不进队列）
- 按"下次复习日 − 今天"分桶，Item 与 Topic 分别累加。
- 与 workload.dat 的写入口径完全一致（都用"集合天号"）。

**验证**：用本规则重算 6 个真实集合的 workload.dat：

| 集合 | 文件非零 | 重算 | 一致 |
|---|---|---|---|
| EXTEST | {1:(1,4), 3:(2,0), 4:(0,2), 6:(0,1)} | 同 | ✅ |
| ABC | {1:(0,1)} | 同 | ✅ |
| ABC.bak_verify | {13:(0,1), 15:(1,5), 19:(0,1)} | 同 | ✅ |
| EX_CLOZE | {1:(0,1)} | 同 | ✅ |
| T1 | {1:(0,1)} | 同 | ✅ |
| EX_VERIFY | {1:(0,1)} | {1:(1,2)} | ❌ 见下 |

EX_VERIFY 不一致是**预期内**的：该集合后来被 Python 工具直接写过元素（新增的 Item/Topic 没有被原版登记进 workload.dat），说明该文件是原版自己的缓存，不是派生只读文件。

对应脚本：`work\wl16\verify_workload.py`。

### 2.2 "平均每天负担"（burden）——原版真正用来衡量负载的指标

`stats/burden.dat`、`itemburden.dat`、`topicburden.dat` = **当天快照的 Σ(1/interval)**，缩放 ×1000：

```
itemburden  = round( Σ 1/interval  over live Items )   × 1000
topicburden = round( Σ 1/interval  over live Topics )  × 1000
burden      = round( itemburden + topicburden )        × 1000
```

实测（EXTEST，10 个活元素）：

```
Items : 间隔 1,3,3        → 1 + 1/3 + 1/3 = 1.666667  → 1667 ✅
Topics: 间隔 1,1,1,1,4,4,6 → 4 + 2/4 + 1/6 = 4.666667  → 4667 ✅
和 = 6.3333 → burden.dat = 6333 ✅（collection.ini [Stats] Item Burden=1.6666…, Topic Burden=4.6666…）
```

ABC.bak_verify（1 Item + 7 Topics）：Items 1.0 → 1000，Topics 5.166667 → 5167，和 6167 ✅（`topicburden.dat` 末值 5167、`burden.dat` 末值 6167）。

反汇编：`FUN_00a67570` 每天收盘时把两个 double 字段（集合结构 `+0x93` = Item 负担，`+0x2ee` = Topic 负担）取整后写进统计数组；`FUN_0089cac8` 是统计通道表，`burden/itemburden/topicburden` 三个通道的显示缩放都是 1000，显示名分别是 `Workload / Item workload / Topic workload`。

**为什么 workload.dat 与 burden 不一致？** 二者用途不同：workload.dat 是**按天排的日历表**（某天到期几个），burden 是**平均日负载**（把 interval 折算成每天 1/interval 的期望次数）。SM 的 Workload 日历窗口用前者，"Toolkit > Statistics" 的 Workload 曲线用后者。

### 2.3 预计分钟数

原版文件里**没有分钟**。做一个可用的估计：

```
平均每次复习分钟 = Σ(stats/time.dat) / Σ(stats/itemreps.dat + stats/topicreps.dat)
某天分钟 = 当天 Count × 平均每次分钟
```

EXTEST 现值为 4.2857 分钟/次（30 / 7）。这是我方估算，**不是**原版字段，已在 `smworkload.pas` 注释中标明。

---

## 3. 负载控制（每天学多少）

- `collection.ini [Stats] Max outstanding=10`：只是"历史最大 outstanding 数"的统计值，**不是**上限。
- `[Learning] Outstanding day=9`：队列构建的天号缓存（见 §4.3）。
- `Learning mode=4`、`Item Sorting=8`、`Topic Sorting=12`、`Topic Proportion=5`、`Auto-sort=1`、`Auto-postpone=0`、`Last Auto-sort=9`：才是学习会话的行为开关。
- 真正的"少学一点"手段是：
  1. Learn 对话框里的数量（不落盘，无法从现有文件读到）；
  2. **Auto-postpone**（`postpone.ini`：`Skip items=1`、`Item skip interval=500`、`Item skip FI=6`、`Item skip postpone=50`、`Topic skip AF=1010`）——由 agent-15 负责，本次未深入；
  3. **Outstanding day 缓存**：同一天内重复打开不会重建队列，等价于"当天名单冻结"。
- **workload.dat 不影响调度**：它是缓存/统计表，校验失败只报 "Wrong item count"，不会推迟元素。

---

## 4. Topic / Item 混合学习队列

### 4.1 四个队列文件

```
info/priority.sub            int32[]  全部活元素（含 Concept）的总优先级序，index 0 = 最高
info/OutstandingItems.sub    int32[]  Item 子集，按"分数序"
info/OutstandingTopics.sub   int32[]  Topic 子集，按"分数序"
info/Outstanding.sub         int32[]  真正被 Learn 消费的混合队列
```

EXTEST 实测：

```
priority.sub           [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]
OutstandingItems.sub   [8, 11, 4]                 ← priority 序里的 Item
OutstandingTopics.sub  [9, 10, 7, 6, 5, 3, 2]     ← priority 序里的 Topic
Outstanding.sub        [8, 11, 4, 9, 10, 3, 7, 5, 2, 6]
```

`OutstandingItems/Topics` 是 `priority.sub` 的**保序子集**（任务书给的事实得到解释：不是别的排序，就是"按优先级序过滤类型"）。
`Outstanding.sub` 是**混合队列**：p=5 时就是"先 3 个 Item，再 7 个 Topic"（尾部的 Topic 内部顺序会被随机化打乱，见 §4.4）。

### 4.2 队列构建算法（反汇编 `FUN_00a82ae8`）

```
BuildOutstanding(coll, @all(+0x7a), @items(+0x7e), 0, today, lastDay, @topics(+0x82)):
  打开 workload.dat（记 opened 标志）
  Clear(items); Clear(topics); Clear(all)
  itemPriorityMissed := 0; itemPriorityMissedMin := 100.0
  topicPriorityMissed := 0; topicPriorityMissedMin := 100.0
  for i := 1 to count(masterList):
      el := masterList[i]                          // 主表 = 优先级序
      if not (lastDay <= el.day <= today): continue// 只收“今天到期或已过期”
      if el.type = Item  then items.Add(el)
      else                    topics.Add(el)
      // 同时维护“漏掉的最高优先级”统计（对应 stats/*prioritymissed.dat）
  // 落盘：
  all := items ++ topics          // 先 Item 再 Topic
```

**证据 1（代码）**：`FUN_a5fd60` 把 `+0x7a → Outstanding.sub`、`+0x7e → OutstandingItems.sub`、`+0x82 → OutstandingTopics.sub`；`FUN_a82ae8` 里 Item 加进 `param_3=+0x7e`，Topic 加进 `param_7=+0x82`，末尾 `FUN_00a87934(*local_c=+0x7a, items)` + `FUN_00a87934(+0x7a, topics)`，即 `all = items + topics`。

**证据 2（数据）**：ABC.bak_verify 中共 8 个活元素，1 个下次复习日 11-24（明天，逾期表外），其余 7 个到期：

```
priority.sub           [9,7,3,2,6,10,5,4,1]
OutstandingItems.sub   [3]              ← 唯一 Item
OutstandingTopics.sub  [9,7,2,6,5,4]    ← priority 序里去掉未到期的 10 和 Concept 1
Outstanding.sub        [3, 9, 5, 2, 6, 7, 4]   ← Item 打头 + Topic（内部被随机化）
```

"未到期不进队列"由 slot10（下次复习 11-24 > 当天 11-22）被排除直接证明。

### 4.3 什么时候重建（反汇编 `FUN_00a5fd60`）

```
rebuildNeeded:
  read [Learning] Outstanding day → cached
  if not FileExists(Outstanding.sub): cached := 0
  if cached = CurrentDayNo:            // 同一天
        直接从内存三个 list 重写三个 .sub 文件（内容不变）
  else:                                // 跨天/第一次
        BuildOutstanding(...)          // §4.2
        [Learning] Outstanding day := CurrentDayNo
        释放临时表
```

`CurrentDayNo` = `FUN_00a73224`：`Trunc((Now − [Learning] Midnight shift/24) − FirstDay) + 1`（1-based；EXTEST 最后一天 = 9 = 11-30，与 firstDay 11-22 吻合）。

因此：

- 打开集合 → 若跨天就重建；
- 同一天内学习后保存 → 只重写同样的内容（mtime 变、内容不变）；
- 手动 Learn 菜单的 "Sort repetitions" 会重排顺序（见 §4.4）。

### 4.4 Topic 与 Item 到底怎么混（反汇编 `FUN_0096a110`）

学习队列不是简单拼接。`FUN_a660e0`（Auto-sort 触发器）在 `[Learning] Auto-sort=1` 且 `Last Auto-sort ≠ 今天` 时调用 `SortRepetitions`：

```
for el in 混合队列（Outstanding.sub）:
    if el 不是 Topic: score_el := Round((100 − priorityValue(el)) × K)   // 优先级越高分越高
    else:             score_el := 0                                      // Topic 不参与打分
    按类型分别塞进 (items, scores) / (topics, scores)
按 score 分别排序 items、topics                       // 对应 OutstandingItems/Topics 的顺序
// 交错（核心）：
itemsUsed := 0; topicsUsed := 0
for pos := 0 to total−1:
    ratio := itemsUsed / (itemsUsed + topicsUsed + 1)
    takeItem := ratio < (1 − p/100)        // p = Topic Proportion
    if takeItem and itemsUsed >= count(items): takeItem := false   // Item 用完
    if not takeItem and topicsUsed >= count(topics): takeItem := true
    取 items[itemsUsed]（内部顺序由按分数加权的随机置换给出）
      或 topics[topicsUsed]
    写入新的混合队列
// 收尾：把排序后的 items/topics 写回 +0x7e/+0x82，把混合队列写回 +0x7a
Last Auto-sort := CurrentDayNo
```

**比例语义**：`Topic Proportion=5` = 学习序列里 Topic 约占 **5%**（对应 RepSortDlg 里 `Caption='Proportion of topics'` / `Hint='Proportion of topics in the sequence of learned elements'`，TrackBar `Max=100`）。所以 `1 − 5/100 = 0.95`，只要"已放 Item 占比 < 95%"就继续放 Item → **Item 先被耗尽，然后才是 Topic**。EXTEST 的 `[8,11,4, 9,10,3,7,5,2,6]` 正是这个结果。

**两个随机化滑杆**（`Item Sorting=8` / `Topic Sorting=12`）对应 RepSortDlg 的 `ItemRandomizationBar`/`TopicRandomizationBar`（`Prioritized items ↔ Randomized items`，Hint：`Probability of an item/topic being placed at the top of the outstanding queue [0..max]`）。它们控制"按分数取下一个"时给随机置换的权重；具体权重函数未完全解出（见 §7）。

**为什么 `OutstandingTopics` 的顺序和 `Outstanding.sub` 里的 Topic 顺序不一样？** 因为前者写的是"分数排序后的列表"，后者写的是"随机置换后的交错结果"。ABC.bak_verify 三个文件同一 mtime（11-22 1:38:28）却顺序不同，正好证明这一点：`Outstanding.sub=[3,9,5,2,6,7,4]` vs `OutstandingTopics=[9,7,2,6,5,4]`。

### 4.5 学习顺序（回答“先学 Topic 还是 Item”）

- **持久化的顺序**：`Outstanding.sub`，Item 打头。
- **实际取用**：Learn 从这条队列按序遍历；队列已经按 §4.4 交错好，所以就是"先 Item、后 Topic"（`Topic Proportion` 很低时），或按比例交替（p 大时）。
- 结论：**不是"先学 7 个 Topic 再学 3 个 Item"，而是按 Topic 比例交错；默认 5% ⇒ 3 个 Item 先学完再学 7 个 Topic。**

---

## 5. `stats/*.dat` 的定义

`stats/<name>.dat` = **按天 int32 数组，4 字节/天，index 0 = 第一天**，长度 = 集合已用天数（EXTEST 9 天 = 36 字节）。写入者 `FUN_a67570`（每天收盘/保存时写），通道表在 `FUN_0089cac8`：

| 分类 | 文件名 | 含义 / 显示名 | 缩放 |
|---|---|---|---|
| 时间 | `time.dat` | 当天学习时间（整数，单位待定） | 1 |
| | `reptime.dat` | 平均单次复习时间 | ×100 |
| | `itemreps.dat` / `topicreps.dat` | 当天 Item/Topic 复习次数 | 1 |
| 未完成 | `outstanding.dat` / `itemoutstanding.dat` / `otopic.dat` | 未完成总数 / Item 数 / Topic 数（`otopic = outstanding − itemoutstanding`，见 `FUN_898594`） | 1 |
| 负载 | **`burden.dat`** = "Workload" | `round(Σ1/IV)` ×1000 | ×1000 |
| | **`itemburden.dat`** = "Item workload" | Item 的 Σ1/IV ×1000 | ×1000 |
| | **`topicburden.dat`** = "Topic workload" | Topic 的 Σ1/IV ×1000 | ×1000 |
| 数量 | `total.dat` / `itemtotal.dat` / `topic.dat` / … | 元素数 / Item 数 / Topic 数 | 1 |
| 记忆 | `memorized.dat` / `itemmemorized.dat` / … | 已记住数 | 1 |
| 保留率 | `fi.dat` | 遗忘指数 | ×1000 |
| | **`retention.dat`** | 当天保留率 R | **×10000**（0.9 → 9000） |
| | **`Recall.dat`** / `R SM16.dat` / `R SM17.dat` | R（SM16/SM17 两套算法） | **×100000**（0.9 → 90000） |
| | `Metric SM16.dat` / `Metric SM17.dat` | R-Metric（百分点） | ×1000 |
| 优先级保护 | `itemprioritymissed.dat` / `topicprioritymissed.dat` | 当天被漏掉的最高优先级（%×100000） | ×100000 |

> **纠正任务书**：`retention.dat` 实际是 **×10000**（9000 = 0.9），只有 `Recall.dat` / `R SM16/17.dat` 是 ×100000（90000）。两者显示时的除数也不同（100 vs 1000，见 `FUN_0089cac8`：retention 缩放 100，Recall 缩放 1000）。

`stats/time.tim`（12 字节/条）：

```
+0  u32  起始值
+4  u32  结束值
+8  u32  恒为 0（所有实测集合）
```

- 同一集合内**单调递增**；相邻两条相差 1–11，符合"上一次复习结束 → 下一次开始"的秒级间隔；
- `结束−起始` = 单次复习耗时（EXTEST 3–8）；
- 所有集合的第一条都是 `(1176075340, 1176075348, 0)`——因为新集合是拷贝模板来的；
- 与 2026-11-22 01:49:15 对应的值 1176075340，比 Unix 时间戳小 619208015 秒（≈19.62 年）。**绝对纪元没解出**（不是 Unix、不是 Delphi TDateTime 秒数、不是 DOS 打包时间）。
- 结论：它是**秒级单调时钟**的三个 u32，第 3 个字段未使用；用它算耗时可靠，用它还原墙钟时间不可靠。

---

## 6. 实现：`units/smworkload.pas`

新建文件：`F:\Projects\逆向\sm19src\units\smworkload.pas`（未改任何现有单元）。接口与任务书一致，额外增加了 `Items/Topics` 字段和几个辅助函数：

```pascal
function CollectionFirstDay(ACollection: TSMCollection): TDateTime;
function CollectionDayNumber(ACollection: TSMCollection; ADate: TDateTime = 0): Integer;
function LoadWorkload(ACollection: TSMCollection; out W: TSMWorkload): Boolean;
function PredictWorkload(ACollection: TSMCollection; Days: Integer; out W: TSMWorkload): Boolean;
function BuildTodayQueue(ACollection: TSMCollection; out Topics, Items: TIntArray): Boolean;
function LoadPriorityQueue(ACollection: TSMCollection; out Queue: TIntArray): Boolean;
function OutstandingDay(ACollection: TSMCollection): Integer;
function AverageMinutesPerRepetition(ACollection: TSMCollection): Double;
```

- `LoadWorkload`：严格按 §1 的 8 字节记录读，`Date = FirstDay + index`，`Count = items + topics`，`Minutes = Count × 平均每次分钟`。
- `PredictWorkload`：严格按 §2.1 从元素 `+20/+34` 推算，按"今天"分桶。
- `BuildTodayQueue`：优先读 `OutstandingTopics.sub` / `OutstandingItems.sub`；缺失时用 `priority.sub` + "下次复习日 ≤ 今天"重建（与 §4.2 同口径）。
- 已用 FPC 3.2.2 编译通过，并在真实集合上运行（测试程序 `work\wl16\wltest.lpr`，输出见下）：

```
== C:\supermemo\systems\EXTEST
   first day  : 2026-11-22      day number : 10   outstanding: 9
   workload.dat records: 9
     #1 2026-11-23  items=1 topics=4
     #3 2026-11-25  items=2 topics=0
     #4 2026-11-26  items=0 topics=2
     #6 2026-11-28  items=0 topics=1
   topics queue: 9 10 7 6 5 3 2
   items  queue: 8 11 4
   avg min/rep: 4.2857
== C:\supermemo\systems\ABC of SuperMemo 19.bak_verify
   first day  : 2026-11-05      day number : 27   outstanding: 18
   workload.dat records: 20
     #13 2026-11-18  items=0 topics=1
     #15 2026-11-20  items=1 topics=5
     #19 2026-11-24  items=0 topics=1
```

与磁盘文件逐字节一致；队列与 `.sub` 文件完全一致（`[9,10,7,6,5,3,2]` / `[8,11,4]`）。

---

## 7. 未解 / 不确定项（不要当成结论用）

1. **评分函数**：`FUN_0096a110` 里 Item 的分数来自 `FUN_00920f9c`（优先级百分比 0..100），Topic 直接给 100（分数 0）。`(100−priority)×K` 里的 K、以及"按分数加权的随机置换"具体公式没解干净。所以 `Item Sorting=8`、`Topic Sorting=12` 的**精确语义**只能说到"随机化程度百分比"。
2. **`workload.dat` 每条记录后 4 字节**：所有集合恒 0；反汇编显示追加新天时写 0、更新时原样保留，没有代码读它。可能是 SM8 遗留的"当天第一个元素指针"。
3. **72 字节默认长度来源**：观测到新集合固定 72 B（9 天），超过则按 8 字节追加；为什么是 9 天没找到依据（可能是模板集合带来的）。
4. **`time.tim` 绝对纪元**。
5. **`time.dat` 的单位**（分钟？秒？）未确认：EXTEST 9 天和为 30，`time.tim` 同一批复习耗时和约 51（秒），二者比值不稳定。
6. **`[Learning] Learning mode=4` 的枚举含义**、`Item Sorting/Topic Sorting` 与滑杆的准确映射（UI 里只有 Hint，没有值表）。

---

## 8. 证据清单

| 证据 | 位置 |
|---|---|
| 反编译：统计/Ret.dat/priority.sub/Outstanding.sub | `work\wl16\wl_decomp.txt`（`FUN_0089cac8`、`FUN_008594`、`FUN_a67570`） |
| 反编译：workload.dat 创建/打开/校验 | `work\wl16\wl_decomp2.txt`（`FUN_a54548`、`FUN_a546bc`、`FUN_a333e0`） |
| 反编译：队列构建 + DayNo | `work\wl16\wl_decomp3.txt`（`FUN_a82ae8`、`FUN_a73224`、`FUN_a86b4c`） |
| 反编译：workload 读/写/LastDay | `work\wl16\wl_decomp4.txt`（`FUN_a5eddc`、`FUN_a6bad4`、`FUN_a82a7c`） |
| 反编译：ini 键读写（Topic Proportion 等） | `work\wl16\wl_decomp5.txt`（`FUN_a73410`、`FUN_a7fe1c`） |
| 反编译：混合算法 / Auto-sort | `work\wl16\wl_decomp8.txt`（`FUN_0096a110`、`FUN_a660e0`） |
| 数据验证脚本 | `work\wl16\verify_workload.py`、`work\wl16\dump_coll.py` |
| Pascal 验证 | `work\wl16\wltest.lpr` + `sm19src\units\smworkload.pas` |
| UI 证据 | `sm19src\units\uRepSortDlg.lfm`（Proportion of topics / Item & Topic randomization）、`uWorkload.lfm`（Workload Calendar，Daily/Monthly/Graph，显示类型 Workload/Items only/Topics only/Retention/Repetitions/New items） |

使用的 Ghidra 工程：`F:\Projects\逆向\ghidra_proj\sm19`（对象 `sm19.exe`，已分析，17851 个函数）。

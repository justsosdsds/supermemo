# Kotlin 迁移 · B 模块（学习引擎）交付报告

> 范围：`engine/Scheduler.kt`（扩充）、`Commands.kt`、`Extractor.kt`、`Clozer.kt`、`Priority.kt`、`Workload.kt` + `src/test/kotlin/com/supermemo/engine/**`
> 依据：`smrealfactor.pas` / `smcommands.pas` / `smextract.pas` / `smcloze.pas` / `smpriority.pas` / `smautopostpone.pas` / `smworkload.pas` / `smoutstanding.pas` / `smderived.pas`（`F:\Projects\逆向\sm19src\units\`）
> 日期：2026-12-03 · 作者：learning-core（subagent）· 状态：**代码可编译、81 项 B 单测全绿、全仓 161 项单测全绿**

---

## 0. 一页结论

| 项 | 结果 |
|---|---|
| `gradle compileKotlin --no-daemon --offline` | ✅ `BUILD SUCCESSFUL`（含 A/C/D 全部源码） |
| B 模块单测（5 个类 81 项） | ✅ `OK (81 tests)` |
| 全仓单测（15 个类 161 项） | ✅ `OK (161 tests)` |
| `gradle test --no-daemon --offline` | ⚠️ **环境问题**：中文路径下 test worker 对**所有**测试类抛 `ClassNotFoundException`（不是本模块代码问题，见 §10） |
| 真实集合实跑（lead 验证） | ✅ Next repetition `1→2 天, AF 1.1905→1.2117`；Extract `parent 2 -> slot 12`；Topic 打分被正确拒绝 |
| 禁改文件 | 一个字节未动（`Contracts.kt` / `data/**` / `Collection*.kt` / `Registry.kt` / `ui/**` / `reader/**` / `build.gradle.kts`） |
| `C:\supermemo\systems\` | 未写入 |
| git | 未 commit |

**核心 `LearningEngine` 实现**（C 模块反射入口，已实测接通）：

```kotlin
com.supermemo.engine.DefaultLearningEngine(writer: com.supermemo.core.CollectionWriter)
// 伴生工厂（等价）：DefaultLearningEngine.create(writer)
// 定义在 Commands.kt 末尾（B 模块的文件所有权里，未新增文件）
```

---

## 1. 文件清单

| 文件 | 行数 | 对应 Pascal | 内容 |
|---|---:|---|---|
| `engine/Scheduler.kt` | 304 | `smrealfactor.pas` 457 / `smsched.pas` / `smitem.pas` | 两层调度公式 + Real48 编解码 |
| `engine/Commands.kt` | 543 | `smcommands.pas` 1034 | 三命令 + Topic Next/Done + Item 评分 + `DefaultLearningEngine` |
| `engine/Extractor.kt` | 378 | `smextract.pas` 1178 | 摘录纯函数 + 主流程 |
| `engine/Clozer.kt` | 287 | `smcloze.pas` 866 | 挖空纯函数 + 主流程 |
| `engine/Priority.kt` | 567 | `smpriority.pas` 1559 + `smautopostpone.pas` | 队列位置/百分比 + Spread/Change + Auto-postpone 两模式 |
| `engine/Workload.kt` | 288 | `smworkload.pas` + `smoutstanding.pas` + `smderived.pas` + `uWorkload.pas` | workload.dat / burden / 到期队列重建 |
| `test/.../SchedulerTest.kt` | 253 | — | 第 1~4 组 + Real6 |
| `test/.../ExtractorTest.kt` | 195 | — | 第 5 组 |
| `test/.../ClozerTest.kt` | 146 | — | 第 6 组 + 单正文形态 |
| `test/.../CommandsEngineTest.kt` | 339 | — | 三命令/评分/Extract/Cloze 端到端（内存集合） |
| `test/.../WorkloadPriorityTest.kt` | 393 | — | workload/burden/到期/优先级/postpone |
| `test/.../FakeCollection.kt` | 285 | — | 测试用内存 `CollectionWriter`（真实 118B 布局） |

合计 **3 978 行**（主代码 2 367 + 测试 1 611）。

---

## 2. Scheduler —— 第一层 Item（记忆算法）

```
AF'      = 1.2 + (AF − 1.2) × F(grade)
interval = ceil(old × AF_before)          ← 用**评分前**的 AF
Bad(1)   → 恒 1 天
```

| grade | F(grade) | AF=3.92 → AF'（实测对拍） |
|---|---|---|
| 5 Bright | `1.0017485199886` | 3.9247559743671 ✅ |
| 4 Good | `0.5100460643000` | 2.5873252948950 ✅ |
| 3 Pass | `0.4082434574716` | 2.3104222043221 ✅ |
| 2 Fail | `0.2791217290000`（未实测，线性内插） | 1.9592111028 |
| 1 Bad | `0.1500000000000` | 1.6080000000002 ✅ |

实现要点：

* `itemNextAF` 写回夹 **[1.2, 6.0]**（`smitem.SMITEM_AF_MAX`）；`AF ≤ 0` 视为未初始化原值返回。
* `itemNominalInterval(old, af, grade, jitter=0)`：
  * `old < 1` 时按 Pascal 的 `iv := 1.0`（**不是** `af`）；
  * `Ceil` 带噪声保护。Pascal 写的是 `iv := iv * (1+1e-9); Ceil(iv)`，注释说是为了抹掉
    Real48 底噪，但数学上乘 `(1+1e-9)` **不能**把 `12.000000000000002` 变回 12
    （只会把 `12.000000012` 变成 13）。本实现按注释的**意图**做：先用相对容差
    `1e-9·max(1,|v|)` 把近整数拉回整数再 Ceil。
    回归用例：Real48 解回的 `1.2` 实际是 `1.2000000000007276`，`10 × 它 =
    12.000000007276`，裸 Ceil 得 13；本实现得 **12**（原版实测 12）。
* `Scheduler.roundHalfEven` 复刻 FreePascal 的 `Round`（.5 取偶），供 Topic 用。

---

## 3. Scheduler —— 第二层 Topic（阅读调度）

```
new  = Round(old × AF_before) + J          J 默认 +1（Min=Max=1，确定性）
AF'  = AF + (AF − 1.01) × r/(r+15)         r = new/old
```

四处夹取/顺序，逐条都有实测或静态依据：

| # | 规则 | 依据 | 位置 |
|---|---|---|---|
| ★1 | **计算时 AF 夹 [1.01, 3.0]**（不是 6.0） | 静态 `FUN_00a8e788 @0xa8e7e3`；`old=10922, AF=6.0 → 32781` 只能是 `×3.0` | `topicAFForCompute` |
| ★2 | **写回 +28 时 AF 夹 [1.01, 6.0]** | A2 的 55 样本：AF 写 200/14000 一律回 6.0 | `topicNextAF` |
| ★3 | **名义值（加 J 之前）夹 44530** | 静态 f32 `@0xa8e9a8` (`FUN_00a8e788 @0xa8e84d`) | `topicNominalInterval` |
| ★4 | **加 J 之后不再夹 44530** | 17 样本峰值 44603 = 44530 + 抖动；再夹会把实测值削掉 | 同上（有意不加二次夹取） |
| ★5 | **不实现「保增长 new ≥ old+1」** | 静态有，但加上后 5 条原版交叉验证断言立刻变红（`old=2 AF=1.181475 → 实测 2`）；触发条件仍 Open | 同上 |
| ★6 | `Round` 不是 `Ceil` | `old=10, AF=1.647422 → 16`（Ceil 会 17） | `roundHalfEven` |

验证（`SchedulerTest`）：

* **首重复链**：`1 → 2 → 3 → 5 → 7 → 10 → 14`，起点 `iv=1, AF=1.181475`；
  AF 依次 `1.201648529413`、`1.219071122547`（与 `TOPIC_INTERVAL_RULE.md` 的实测点差 <1e-8）。
* **AF 夹取**：`old=10` 时 `AF=200 / 6.0 / 3.0` 三者结果都是 30（默认 J 时 31）；
  `topicNextAF(200, 1.5) = 6.0`、`topicNextAF(1.0, 1.0) = 1.01`。
* **上界**：`old=32766, AF=6.0 → 44530(J=0) / 44531(J=+1) / 44533(J=+3)`，且 `44533 > 44530`。
* **日号 signed-16**：`day ≤ 32767 ⇒ old ≤ 32766`，这是**日号**的限制，不是 interval 的上限。

---

## 4. Real6 —— 6 字节 Real48 编解码（B 侧自带）

`ElementInfo` 里 `+28 AF` / `+34 ratio` / `+103 ordinal` 都是 6 字节实数。B 只通过
`TxScope.elementBytes()` 拿原始字节，所以实现了 `object Real6`（照 `smnumcodec.pas` 逐位）：

```
+0  E（偏置 129）  +1..5 尾数（39 位符号 + 尾数，小端）
value = (-1)^sign × (1 + f/2^39) × 2^(E−129)
```

逐字节对拍通过：`1.2 → 81 9A 99 99 99 19`、`3.92 → 82 14 AE 47 E1 7A`、
`6.0 → 83 00 00 00 00 40`、ordinal `3.0 → 82 00 00 00 00 40`、`4.5 → 83 00 00 00 00 10`。

---

## 5. Commands —— Remember / Reschedule / Queue

字段表照 `smcommands.pas` 单元头（EXTest 逐字节实测）：

| 命令 | +1 状态 | +12 reps | +16 interval | +20 | +28 AF | +34 ratio | +40 历史行 | history | repetitions | workload | queue |
|---|---|---|---|---|---|---|---|---|---|---|---|
| remember(slot, N) | 0→1 | 0→1 | 0→N | →now | **不动** | →N | →新行 | +1 条 grade=5 | 到期绝对日号 | 到期日 +1 | 队尾 |
| reschedule(slot, N) | 不动 | 不动 | →N | 不动 | **不动** | →N | 不动 | 不写 | 上次复习日号 + N | **不动** | 队尾 |
| queue(slot) | →0 | →0 | →0 | 不动 | **不动** | →0 | →0 | 不写 | 不写 | 不写 | 队尾 |

* 校验范围：Remember `1..1825`、Reschedule `1..43800`（原版对话框实测上限）；
  失败时一个字段都不写。
* **`repetitions.dat` 的口径**（2026-12-03 定论，`smderived.pas`）：值 = **到期绝对集合日号**
  = 上次复习日号 + interval，**不是** `interval+1`。本模块写 `dayNumberOf(now) + N`
  （Remember 时上次复习 = now）；只有在「上次复习日号 = 1」时两种口径才重合
  （EXTEST 恰好全满足，所以以前的 `interval+1` 在旧集合上分不出来）。
* workload 下标是 **0-based**（`workload.dat` 第 0 条 = 首日），`bumpWorkload` 的
  `type` 传元素类型（`0=Topic → +2`、`1=Item → +0`），与 A 的 `WorkloadFile.applyDelta` 一致。
* 与 `smcommands.pas` 的两处**刻意差异**（任务书口径）：
  1. Reschedule **不写** `+49/+53`（原版置 1；但这两个字段后来定成
     TotalPostpones/RecentPostpones 计数，任务书要求「只改 interval」）；
  2. Reschedule 不动 `workload.dat`（原版会动，R1 §4.2；本轮不复刻）。

Topic Next repetition：`new/AF'` 用 §3 公式；`workload` 旧到期日 −1、新到期日 +1；
历史动作码 **10**（`SM_HISTORY_GRADE`：Topic Next=10 / Done=11 / Forget=12）。
Topic Done：`+12/+16/+34` 清零、**AF 不变**、历史码 11、`retireElement` + `+1=2`、
`repetitions=0`、旧到期日 −1。

---

## 6. Extractor —— 摘录

### 6.1 纯函数（任务书要求，全部可单测）

```kotlin
Extractor.stripTags(html)                  // 只去 <...>，不折叠空白、不解码实体
Extractor.visibleLength(html)              // 码点数
Extractor.sliceChars(s, start, end)        // 码点切片，越界截断
Extractor.markSelection(html, s, e, cls)   // 插 <SPAN class=extract>…</SPAN>
Extractor.titleTextOf(s)                   // CRLF/CR/LF → 单个空格
Extractor.bodyToElementHtml(body)          // \r\n → </P>\r\n<P>
Extractor.charToByteOffset / byteToCharOffset / markSelectionByteOffsets
Extractor.rawCharOffsetOfHtmlIndex(html, i)// 给阅读器做选区换算（见 §9.1）
```

实测样本（`smextract.pas` 单元头）逐字通过：

```
body   = "AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph"
[21,41) = "BBB second paragraph"
marked = "AAA first paragraph\r\n<SPAN class=extract>BBB second paragraph</SPAN>\r\nCCC third paragraph"
```

### 6.2 主流程（`Extractor.extract`）

1. 父元素存活 + Topic/Item + 正文非空；
2. 按纯文本字符偏移校验选区：**越界截断**（任务书口径）、**空选区报错**；
3. 父元素正文插入 `<SPAN class=extract>…</SPAN>`（标签外包裹，收口在最后一个选中字符之后）；
4. `transaction { createElement(parent, TOPIC, title, body = 选中的那段, af=1.2, ordinal=-1) }`
   —— **子元素正文 = 选中的那一段**（P3 修复的关键，不是整篇）；
5. `putBody(parent, markedBody)`（父元素保留阅读上下文）；
6. `ensureQueueConsistent()`：新元素并进 `priority.sub` + 修队列缺口（P1/P6）；
7. 一次事务提交（两阶段由 A 的 `CollectionWriter` 保证）；失败返回 `ok=false` 不抛异常。

子元素标题 = `titleTextOf(选中段)`，即 CRLF 折成单空格。

⚠️ **`elements/<slot>.HTM` 目前没有任何模块写**：契约 `TxScope` 没有 HTM 入口，A 的
`CollectionWriter` 也不写（它只维护 registry/compon/contents/queue）。本模块提供
`bodyToElementHtml()` 纯函数，等契约补 `putElementHtml(slot, html)`（或导出时统一重生成）
即可接上。见 §11 Open-3。

---

## 7. Clozer —— 挖空

纯函数（逐字对拍 `smcloze.pas`）：

```
[25,31) = "second"
markClozeQuestion → "AAA first paragraph\r\nBBB <SPAN class=cloze>[...]</SPAN> paragraph\r\nCCC third paragraph"
markClozeAnswer   → "AAA first paragraph\r\nBBB <SPAN class=clozed>second</SPAN> paragraph\r\nCCC third paragraph"
markClozeAnswerEx(..., withSpan=false) → "second"        ← 答案区只取那个词（P11）
clozeTitleText    → "AAA first paragraph BBB [.] paragraph CCC third paragraph"
```

主流程：创建 **Item** 子元素（`AF = 3.92`、`ordinal = MaxOrdinal+1`）、父元素正文换成 Q 形态、
`ensureQueueConsistent()`。

### 7.1 单正文 vs 原版双组件（**必须知道的取舍**）

原版给 Item 建**两个** HTML 组件（`GEO_CLOZE_Q` / `GEO_CLOZE_A`），注册表里两条正文记录。
但 B 只能经 `TxScope.createElement(...body)` / `putBody` 写**一条**正文 —— 契约没有第二个正文入口。
本移植因此把 Q/A 两个标记写进**同一条正文**（顺序固定）：

```html
… <SPAN class=cloze>[...]</SPAN><SPAN class=clozed>second</SPAN> …
```

渲染约定（已实现为纯函数，UI 可直接用）：

| 视图 | 做法 | 辅助函数 |
|---|---|---|
| 问题 | 隐藏/删除 `.clozed` | `Clozer.questionViewOf(itemBody)` |
| 答案 | 隐藏/删除 `.cloze` 占位 | `Clozer.answerViewOf(itemBody)` |
| 取词 | — | `Clozer.clozeWordOf(itemBody)` |

这样答案词不会丢；一旦 A 支持多组件，`markClozeQuestion` / `markClozeAnswer` 两个纯函数
可以原样切回双正文形态（它们就是逐字对齐原版的）。

---

## 8. Priority —— 优先级 + Auto-postpone

### 8.1 队列位置 ↔ 百分比（`smpriority.pas`）

```
Position = index + 1
Percent  = 100 × (Position − 1) / (Total − 1)     （Total ≤ 1 → 0）
```

`spread` / `change`（Increase/Decrease）为**纯函数**：输入旧队列顺序，输出新顺序
（成员按「队列里现有先后」落位，其余元素相对顺序不变）。写盘受限：
`TxScope` 只有 `moveToQueueTail`，没有任意重排入口，所以这两个函数目前给 UI/测试用，
真正落盘需要契约补 `putQueueOrder(ids)`。见 §11 Open-4。

### 8.2 Auto-postpone 两种模式

**ORIGINAL（原版公式，`AUTOPOSTPONE_BALANCE.md §2.5` 逐指令）**

```
today   = 集合日序号(1-based)
elapsed = max(today − lastRepDay, interval)；0 → 1
d0      = Round(elapsed × (1 + delay%/100)) − elapsed
delta   = Round(2 × d0 × Sqrt(prio%/100))
delta   = clamp(delta, Min, Max)          ← 夹的是 delta
delta < 1 → 1；new = elapsed + delta
```

对拍用例：`interval=6, lastRepDay=1, today=6, AF=1.6836, prio=100%`
→ `pct = 50×1.6836/1.2 = 70.15`，`d0=4`，`delta=8`，`new=14`，`chosenDay=9`。

**FSRS（负载调平）**

```
d0     = max(1, 到期日 − 今天)                     到期日 = lastRepDay + interval
S      ≈ interval
dmaxR  = R(d) ≥ RMin 的最大整数天（解析反函数，R(t,S)=(1+F·t/S)^DECAY，w[20]=0.1542）
dMax   = min(dmaxR, ceil(d0 × (1 + delay%/100)))；dMax ≥ d0
贪心：按队列顺序把卡放到 [d0, dMax] 里负载最小的那天（同负载取最早）；
      capacity > 0 时再加「负载 < capacity」硬条件
newInterval = 距上次重复天数 + d
```

**已知差异（明说，不装作最优）**：Pascal 是「二次规划式」全局最优（含 γ 项与容量约束）；
本移植是**确定性贪心**，约束 (C1)(C2)(C3) 与原版一致，但不是最优解。报告与代码注释都标了。

**两种模式共同的已知差异**：

* 不写 `info/Outstanding*.sub` 与 `postponed.sub`（契约没有入口；原版会把被推迟元素移出
  outstanding 并写名单）；
* 不动 `+49/+53`（推迟计数）；
* 不按 `Item/Topic priority`（累计延迟%）筛选（该字段位置未定死）；
* `+34` 按契约字段名写**倍率** `new/old`（`smautopostpone` 说原版写的是新 interval，
  `smpriority` 写倍率 —— 两处 Pascal 本身口径不同，这里选与 Scheduler 一致的倍率）。

---

## 9. Workload

### 9.1 workload.dat（8 字节/天，无文件头）

```
+0 u16 items  +2 u16 topics  +4 u32 unused(恒 0)
第 d 条 = 首日 + d 天；首日 = ElementInfo 第 1 条记录的 +20 取整
文件长度不是 8 的整数倍 → parse 返回 null（拒绝操作，不静默截断）
不足时补零追加；计数夹 [0, 65535]
```

### 9.2 burden（`uWorkload.pas`，与 `stats/burden.dat` 逐值一致）

```
itemBurden  = round(Σ 1/interval over live Items  × 1000)
topicBurden = round(Σ 1/interval over live Topics × 1000)
burden      = round((Σitem + Σtopic) × 1000)      ← 先加再取整
```

回归用例：Item `1/2+1/4 = 750`，Topic `1+1/5 = 1200`，合计 1950；
以及「两个 1/3：分开 333+333=666，先加再取整 = **667**」（原版是后者）。

### 9.3 到期判定 / Outstanding 重建（`smoutstanding.pas`）

```
live、Topic/Item、不是 Done(+1=2)、已排程(reps≥1 或 interval≥1)
nextDay = trunc(dayOnly(lastRep) − firstDay) + 1 + interval      ← 1-based
lastRep ≤ 1（无日期）→ 当天到期
due ⇔ nextDay ≤ 今天的日号
```

顺序 = `priority.sub` 顺序；队列里缺的活元素按槽位升序补到队尾（原版维护命令的行为）。
输出 `items ++ topics`（与原版 `Outstanding.sub` 的成员语义一致）。
原版「不早于 Last Day」的下界**故意不实现**：要求「到期材料一条不漏」，每天打开时与原版同集。

---

## 10. 测试

### 10.1 覆盖面（任务书 6 组 → 81 项）

| 组 | 内容 | 用例数（类） |
|---|---|---|
| 1 | Topic 链 `1→2→3→5→7→10→14` + 单步实测 AF | 5（`SchedulerTest`） |
| 2 | AF 夹取：计算 3.0 / 写回 6.0 | 3 |
| 3 | interval 上界 `44530 + J`、抖动后不夹 | 3 |
| 4 | Item 五档 AF'（AF=3.92）+ interval 规则 | 5 |
| 5 | Extract 纯函数（stripTags/visibleLength/sliceChars/markSelection/titleTextOf/bodyToElementHtml/字节偏移/plan） | 13（`ExtractorTest`） |
| 6 | Cloze 纯函数（Q/A/标题/单正文/plan/中文） | 10（`ClozerTest`） |
| 7 | （补充）三命令/评分/Extract/Cloze 端到端 | 16（`CommandsEngineTest`） |
| 8 | （补充）workload/burden/到期/优先级/postpone | 23（`WorkloadPriorityTest`） |
| 9 | （补充）Real6 编解码 | 3（`SchedulerTest`） |

`FakeCollection` 用**真实 118 字节布局 + Real6 编解码**实现 `CollectionWriter`，所以断言
检查的是字节级写法（`+1/+12/+16/+20/+28/+34/+40`、history 行号、repetitions、workload、
priority.sub），不是绕过编码的 mock。

### 10.2 怎么跑

```powershell
# 1) 编译（必需，先过）
$gradle = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $gradle compileKotlin --no-daemon --offline
& $gradle compileTestKotlin --no-daemon --offline

# 2) 跑测试（中文路径下 gradle test 有环境 bug，用 JUnitCore）
$cache = "$env:USERPROFILE\.gradle\caches\modules-2\files-2.1"
$jars = Get-ChildItem $cache -Recurse -Filter '*.jar' |
  Where-Object { $_.Name -match '^(junit-4|hamcrest-core|kotlin-stdlib-2\.0\.0|kotlin-test-2\.0\.0|kotlin-test-junit-2\.0\.0)' } |
  ForEach-Object { $_.FullName }
$cp = (Join-Path (Get-Location) 'build\classes\kotlin\main') + ';' +
      (Join-Path (Get-Location) 'build\classes\kotlin\test') + ';' + ($jars -join ';')
& "F:\Tools\jdk-21\bin\java.exe" -cp $cp org.junit.runner.JUnitCore `
    com.supermemo.engine.SchedulerTest com.supermemo.engine.ExtractorTest `
    com.supermemo.engine.ClozerTest com.supermemo.engine.CommandsEngineTest `
    com.supermemo.engine.WorkloadPriorityTest
# → OK (81 tests)
```

### 10.3 `gradle test` 的 `ClassNotFoundException`（环境问题，证据）

现象：`gradle test` 会对**全部 15 个**测试类（含 A/D 的）报
`initializationError / ClassNotFoundException`。排查证据：

* `Test` 任务的 `testClassesDirs` = `build/classes/kotlin/test`（`exists=true`），
  测试类 `.class` 确实存在；
* init 脚本打印的 worker classpath 里 `main`/`test` 目录 + junit/kotlin-test 全都在；
* **同一个 classpath 用 `java -cp … JUnitCore` 直接跑 → 161 项全绿**。

⇒ 这是 Gradle 8.13 test worker 在**中文路径**（`F:\Projects\逆向\…`）下的加载问题，
不是测试或实现代码的问题（与 lead 的判断一致）。因此本轮验收用 JUnitCore 直接跑。

---

## 11. 与其他模块的契约对齐 & 待办（Open）

### 11.1 偏移口径冲突（**需要 lead/D 决策**）

* 任务书（`smextract.pas`）口径：偏移 = `StripTags` 后的 **UTF-8 码点**，CRLF 算 **2 个字符**、
  不折叠空白、不解码实体。本模块按这个实现（实测样本 `[21,41)` 正是这么量的）。
* D 模块 `reader/HtmlText.kt` 的 `stripTags` 口径：**UTF-16 char index**、空白折叠成一个空格、
  块级标签产生一个 `\n`、实体解码、`trim`。两套口径对含 CRLF 的正文**不等价**。

现状：`DefaultLearningEngine.extract/cloze` 用 B 的 `Extractor.stripTags`。
**建议**：阅读器仍可用自己的 `stripTags` 做显示/选区，但把选区换算成 B 的偏移再调引擎：

```kotlin
// D 侧：sel(纯文本 char offset) → htmlIndex（D 已有）→ B 的偏移
val s = Extractor.rawCharOffsetOfHtmlIndex(bodyHtml, doc.htmlIndexOfChar(sel.startChar))
val e = Extractor.rawCharOffsetOfHtmlIndex(bodyHtml, doc.htmlIndexOfChar(sel.endChar))
engine.extract(slot, s, e)
```

`rawCharOffsetOfHtmlIndex` 已实现并有单测。**本轮没有改 D 的文件**，等 lead 拍板。

### 11.2 Open 清单

| # | 事项 | 影响 | 建议 |
|---|---|---|---|
| 1 | `elements/<slot>.HTM` 无人写 | 原版会读它；我们的 registry 文本仍是权威 | 契约补 `TxScope.putElementHtml(slot, html)`（B 已备 `bodyToElementHtml`） |
| 2 | `TxScope` 无任意队列重排入口 | Spread/Increase/Decrease 只能算不能落盘 | 契约补 `putQueueOrder(ids)` |
| 3 | Cloze 单正文 vs 原版双组件 | 答案词已保留，但与原版字节不同 | A 支持多组件后切回 `markClozeQuestion/Answer` |
| 4 | Auto-postpone 不写 `Outstanding*.sub` / `postponed.sub`、不动 `+49/+53`、无 `Item/Topic priority` 筛选 | 与原版推迟后的派生缓存不同 | 需要契约入口 + 字段定死 |
| 5 | FSRS 调平是贪心（非全局最优） | 结果确定性、约束一致，但不是最小方差 | 需要最优解时再换求解器 |
| 6 | Topic jitter 默认 +1 vs 旧 25 样本 `[-1..3]`（峰值 44603） | 同一集合日序下与 R3-A 一致 | 保留 `jitter` 参数，等定向实验 |
| 7 | 「保增长 new ≥ old+1」未实现 | 与已有实测样本一致 | 等触发条件实验 |
| 8 | A 的 `createElement` 新建元素是 `reps=1/interval=1/state=1` | Extract/Cloze 出的子元素 = 明天到期（不是 pending 0/0） | 若原版新建真是 1/1 则无需改；否则 A 调整（B 不依赖该初值） |
| 9 | `+34` 在 postpone 里写倍率 vs 原版写新 interval | 与原版字节不同 | 等 lead 统一口径 |

---

## 12. 安全护栏执行情况

* **未写** `C:\supermemo\systems\`（所有测试用内存 `FakeCollection`）。
* **未 git commit**。
* 只改了自己名下的 6 个主文件 + `src/test/kotlin/com/supermemo/engine/**`；
  `Contracts.kt` / `data/**` / `Collection*.kt` / `Registry.kt` / `ui/**` / `reader/**` /
  `build.gradle.kts` **一个字节未动**（`git status` 可核）。
* 含中文的文件全部用 `write`/`edit` 工具写入（UTF-8）。

---

## 13. 附：真实集合实跑（lead 提供）

```
Next repetition : 间隔 1 → 2 天 · AF 1.1905 → 1.2117 · history row 16
Extract         : parent 2 -> new slot 12 (chars [1, 30), 29 chars)
Topic 打分为 Item: slot 7 is not an Item (type=0); use nextRepetition for Topics  ← 正确拒绝
```

第一条同时验证了三件事：Topic 公式（`Round(1×1.181…) + J = 2`）、Real48 写入（AF 1.2117）、
`appendHistory` 与 `+40` 行号联动（row 16）。

# AUTOPOSTPONE_BALANCE.md — Auto-postpone 的负载调平算法（Ghidra 静态逆向 + FSRS 改进设计）

> 任务：SuperMemo 19 复刻 · 研究任务 B2
> 方法：**以 Ghidra 静态逆向为主**；GUI 只用于验证一个具体数字（§6 说明为什么本轮没跑 GUI）
> 工程：`F:\Projects\逆向\ghidra_proj_ap\sm19`（原工程的私有副本；原工程被其它进程锁住，
> 复制 `sm19.rep` 后独立分析，避免互相干扰）
> 脚本：`ghidra_scripts\ApProbe.java`、`ApProbe2.java`、`ApProbe3.java`（反编译 / 反汇编 /
> 常量 / 字符串 / xref，均可复现）
> 原始输出：`work\ap\ap_probe1.c.txt` … `ap_probe6.c.txt`、`work\ap\_*.txt`

标记：**【静态】** = 反汇编/反编译直接读出；**【实测】** = 运行时实测（前序 agent 或本轮的
文件分析）；**【推断】** = 由静态结构推出、尚未最终钉死。

---

## 0. 一页结论（先看这里）

1. **推迟量计算函数 = `FUN_008bc758`**（0x8bc758）。它是逐元素函数：
   输入 `elemId` + **67 字节设置记录 `TPostponeDataC`**，输出 `ratio`(double)、
   `delta`(int)、`newInterval`(u16)，返回 Boolean（false=被条件筛掉）。
   调用链见 §1。【静态】

2. **核心公式（常规分支）**：

   ```
   elapsed = max( 集合日 − 元素记录 +0x12(上次重复日序号),  元素记录 +0x10(interval) )
   d0      = Round( elapsed × (1 + delay%/100) ) − elapsed
   delta   = Round( 2 × d0 × sqrt( 优先级百分比 / 100 ) )
   delta   = clamp( delta, minInterval, maxInterval )
   if 真推迟(非 Simulate):  delta = Round( delta + 随机抖动 )       // §2.7
   if delta < 1: delta = 1
   new     = elapsed + delta
   ratio   = new / elapsed
   ```

   **不是** `interval×(1+delay%)`：基准量是 `elapsed`（上次重复以来经过的天数，且不小于
   interval），min/max 夹的是 **delta**，还乘了一个 `sqrt(优先级%)` 因子，并且真推迟时加
   随机抖动。【静态，逐指令核对】

3. **常量 `0x8bc13c` = `100.0f`（`00 00 c8 42`）**。用途：解析
   `ItemPriorityDelay`/`TopicPriorityDelay`（postpone.ini 的 `Item priority`/`Topic priority`）
   时的**百分比上限**：`if (v > 100) v := 100`。同表的
   `0x8bc164 = 0.01`（80-bit）、`0x8bc170 = 0.0001`（80-bit）是下限。
   `0x8bcc5c = 100.0f` 是 `delay%/100` 的除数；`0x8bccac = 0.5f` 是抖动函数的参数缩放。
   `0x8bc754 = 100.0f` 是「按优先级线性插值」分支的除数。【静态 + 文件字节核对】

4. **67 字节设置记录已完整解出**（类 `TPostponeDataC`，InstanceSize=0x43=67）：
   exe 内 Delphi RTTI 字段表（文件偏移 `0x4b5608` 起）给出**全部字段名**，且每个字段的
   「结束偏移」与反汇编里的实际读写偏移**逐个吻合**；`postpone.ini` 的 23 个键也与这些字段
   一一对应（§2.2）。→ 任务问题 6「+34 写的是 new/old 还是别的」：见 §2.8。

5. **原版没有「按天分摊 / 迭代调平」的循环**（任务书假设需修正）：
   - `FUN_008bcda0` 的循环只是**遍历候选元素**（i=1..count，每 15 个更新进度条、
     每 200 个处理消息）；
   - 全流程**不读** `workload.dat`/`burden.dat`，也没有“目标日均负载”；
   - “调平”只体现在两个**逐元素**的因子：`sqrt(优先级%)` 缩放 + 随机抖动，
     以及 `min/max` 夹 delta；
   - 4 个全局量只用于**统计报告**：`Elements postponed`、`Average delay interval`(=Σdelta/count)、
     `Average delay %`(=Σ(ratio−1)/count×100)、`Max interval found`(=max new)、
     `Max interval qualified`(=max elapsed)。【静态】

6. 这解释了「100% 延迟把 interval 1 推到 20~30 天」：`elapsed` 本身可能远大于 interval
   （元素已逾期），`elapsed×2` 得 delta，再被 `sqrt(优先级%)` 缩放、被 max 夹、
   再叠抖动 → 结果呈 20~30 的分布，而非 2 天。【静态 + 与前序实测基本一致
   （1→6 精确对上，6→10 差 2，见 §2.7）】

7. **FSRS 版设计**（§5）：原版是**被动、局部、无 R 约束**的；FSRS 版应写成
   「以每日负载方差为目标、以 `R_i(d) ≥ R_min` 为硬约束」的优化（贪心 + 可选最小费用流），
   并把 delay%/min/max/priority% 映射成约束参数。

---

## 1. 调用链（全部已解出）

【静态，probe1/probe2/probe5】

```
FUN_008b8b68(eax=窗体, edx=设置记录)          ← 对话框 Postpone 按钮路径
    └─ 0x8b8bc0: FUN_008bc23c(scope对象, 设置记录)
FUN_00a61358(...)                              ← 启动时 Auto-postpone 路径
    ├─ FUN_008b9f0c(记录, 1, L"Default")       ← 从 postpone.ini 读默认设置（§2.2 证实）
    ├─ 记录.DelayAll := 0                      ← 只推迟 outstanding
    └─ FUN_008bc23c(scope对象, 记录)

FUN_008bc23c(scope, settings)   ★ 顶层「Postpone repetitions」/「Simulating postpone」
    ├─ FUN_008b8438()            清零统计量（0xd176c3/c7/cd/cf/d3/d7/df/e7/eb/cb）
    ├─ 进度窗体；标题由 settings.Simulate(+0x0f) 决定
    ├─ FUN_00a71868 / FUN_00a546bc / FUN_00a87e78  打开 ElementInfo、锁定、建 scope
    ├─ 写 postponed.sub
    ├─ FUN_0040f4f0(&DAT_00d176f8, &DAT_008b7720)  初始化 67B 设置数组（子分支）
    ├─ if settings.SubBranches(+0x0b) <> 1:  FUN_008bac30(settings)   ← 收集子分支设置
    ├─ FUN_008bcda0(scope, 列表, settings, 进度窗体)   ★ 主循环（逐元素）
    │    ├─ FUN_00a86b4c(self,i)        取第 i 个候选元素（i 从 1 起）
    │    ├─ FUN_00a53210 / FUN_00a5a468 候选判定（是否 outstanding 等；
    │    │                               DelayAll=0 时才要求 outstanding）
    │    ├─ FUN_00a86b20                类别/父元素关系
    │    └─ FUN_008bccb0(elemId, settings, &计数器)   ★ 单元素推迟
    │         ├─ FUN_008bc758(elemId, settings, &ratio, &oldIv, &delta)  ★★ 推迟量计算
    │         │    ├─ FUN_00a6f6e4(collection, elemId, @elemRec) 取 118B 元素记录副本
    │         │    ├─ FUN_00920f9c(elemId)  ★ 元素优先级百分比 0..100
    │         │    ├─ FUN_00a7315c(...)     元素 FI 之类的字节
    │         │    ├─ FUN_008ba7c4(...)     子分支设置合并（SubBranches≠1）
    │         │    └─ FUN_008bc638(...)     ReRun(+0x06)≠0 时的替代 delta（§2.6）
    │         ├─ 统计：count++ / Σdelta / Σ(ratio−1) / max(new) / max(elapsed)
    │         ├─ FUN_00a87004(*count, elemId, 1)  队列登记/重定位
    │         └─ FUN_00a5dde4(collection, elemId) 重排下次复习（写回 +16/+34 等）
    ├─ （TopPriority=1 时）必要时再跑一遍 FUN_008bcda0（处理 unpostponed）
    └─ 写 postponed.sub、刷新 UI、统计报告
```

`FUN_008b9000` = 写 `postpone.ini`（`L"\\postpone.ini"`、`L"Branches"`，来自 probe1/probe2）。
`FUN_008b9f0c` = 读 `postpone.ini`（probe4：逐键 `Priority`…`Sub-branch use` 写入记录）。

> 说明：0x8bbfd5 所在的函数 Ghidra 没自动建（在 0x8bb8f6..0x8bc12c 的未定义区），
> 它是**读 percent 设置并夹取**的 helper（§2.4）。手动 `disassemble` 已解码确认。

---

## 2. 推迟量计算函数 `FUN_008bc758`

### 2.1 签名【静态】

Delphi register 约定（eax/edx/ecx + 栈参数，`ret 8` 清两个栈参数）：

```pascal
function FUN_008bc758(
  elemId   : Integer;      // eax（元素 id，不是 Self）
  settings : Pointer;      // edx → 67 字节 TPostponeDataC
  out ratio: Double;       // ecx
  var oldIv: Word;         // [ebp+8]：入=元素当前 interval（出参不回写）
  out delta: Integer       // [ebp+0xc]：本次增加的天数
): Boolean;                // al
```

进入时 `rep movsd/movsw/movsb` 把 **67 字节**设置记录复制到 `[ebp-0x64]`；
另用 `FUN_00a6f6e4` 把 **118 字节元素记录**复制到 `[ebp-0xda]`（0xda−0x64 = 0x76 = 118，
两块紧挨着，这是最硬的证据）。下面 `设置+NN` / `元素+NN` 都是相对各自基址的偏移。

### 2.2 设置记录 `TPostponeDataC`（RTTI 实测）

**证据链**：
1. exe 里 RTTI 类名短字符串 `TPostponeDataC`（文件偏移 `0x4b55dc`，长 14），
   紧跟 `43 00 00 00` = **InstanceSize 67**；
2. 字段表在文件偏移 `0x4b5608` 起，每项 = `[02][名长][名][类型kind=2][TypeInfo 4B][EndOffset 4B]`，
   `EndOffset` 恰好 = 字段起始 + 字段大小（最后一项正好 0x43 = 67）；
3. 反编译/反汇编里每个字段的实际读写偏移与推导的起始偏移**逐个吻合**；
4. `FUN_008b9f0c` 读 postpone.ini 的键时写的就是这些偏移（probe4 全文）。

| 偏移 | 类型 | RTTI 字段名 | 语义 / ini 键 |
|---|---|---|---|
| +0x00 | int | `Root` | 作用域根元素 id |
| +0x04 | byte | `Scope` | postAll / postBranch / postBrowser（对话框 Scope） |
| +0x05 | bool | `TopPriority` | `Priority`：Method=「Skip the following number of top priority elements」 |
| +0x06 | bool | `ReRun` | 选择 §2.6 的替代 delta 公式；**推断**对应对话框 *Modify delay in proportion to element priority*（该复选框不写 ini） |
| +0x07 | string | `SubsetFile` | 作用域子集文件 |
| +0x0b | byte | `SubBranches` | `Sub-branch use`（0=Respect/1=Ignore/2=Conservative/3=Liberal） |
| +0x0c | u16 | `PriorityLimit` | `Priority limit`（50） |
| +0x0e | bool | `DelayAll` | `Dilute` |
| +0x0f | bool | `Simulate` | 对话框 Simulate（真推迟=false） |
| +0x10 | u16 | `ItemDelay` | `Item delay`（20 = 20%） |
| +0x12 | u16 | `TopicDelay` | `Topic delay`（50） |
| +0x14 | u16 | `ItemMaxInterval` | `Item max interval`（50）→ 夹 **delta** |
| +0x16 | u16 | `TopicMaxInterval` | `Topic max interval`（100）→ 夹 delta |
| +0x18 | u16 | `ItemMinInterval` | `Item min interval`（1） |
| +0x1a | u16 | `TopicMinInterval` | `Topic min interval`（6） |
| +0x1c | bool | `SkipItems` | `Skip items` |
| +0x1d | bool | `SkipTopics` | `Skip topics` |
| +0x1e | int | `ItemSkipInterval` | `Item skip interval`（500） |
| +0x22 | int | `TopicSkipInterval` | `Topic skip interval`（800） |
| +0x26 | byte | `ItemSkipFI` | `Item skip FI`（6） |
| +0x27 | double | `TopicSkipAF` | `Topic skip AF`（1.01；ini 存 ×1000） |
| +0x2f | byte | `ItemSkipPostpone` | `Item skip postpone`（50） |
| +0x30 | byte | `TopicSkipPostpone` | `Topic skip postpone`（100） |
| +0x31 | double | `ItemPriorityDelay` | `Item priority`（6.0 = 队列最前 6% 不推迟） |
| +0x39 | double | `TopicPriorityDelay` | `Topic priority`（3.0） |
| +0x41 | bool | `ItemModifyByFI` | `Item modify by FI` |
| +0x42 | bool | `TopicModifyByAF` | `Topic modify by AF` |

> **注意**：`+0x41/+0x42`（Modify by FI/AF）只被 ini 读、复制（`FUN_008bae48`）、
> 合并（`FUN_008bb564`）**引用**；`FUN_008bc758` 从**不读**它们（已逐偏移核对
> `_offsets.txt`）。所以它们**不参与**推迟量计算——前序报告用「AF 缩放」拟合出的
> 1→6 / 6→10 并不是它们造成的（见 §2.7 的抖动解释）。

### 2.3 元素记录里被用到的字段【静态 + 实测】

| 记录偏移 | 用途 | 实测验证 |
|---|---|---|
| +0x00 | 元素类型（0=topic, 1=item, 2=?, 4=concept） | `testpostpone\coll` 里 3 个 typ=1 = 3 个 item ✔ |
| +0x10 | interval（u16，= 元素当前间隔天） | 记录里就是 1/4/6/7/10 ✔ |
| +0x12 | **上次重复的集合日序号（u16，1-based）** | `ABC..bak_verify`：+0x12=13 ↔ 2026-11-17，+0x12=15 ↔ 2026-11-19，首日 11-05 → 13/15 完全吻合 ✔ |
| +0x1c | A-Factor（Real48，topic 用） | — |
| +0x2c | ReferenceNo（进 `FUN_00a7315c` 取 FI 类字节） | — |
| +0x35 | RecentPostpones（int32） | skip 条件用它 ✔ |

`elapsed = CurrentDayNo − 元素+0x12`；若 `elapsed < interval(+0x10)` 则取 interval；
若为 0 则取 1。→「逾期越久，推得越多」，这就是原版“调平”的**唯一**动态输入。

### 2.4 `0x8bc13c` 等常量【静态，文件字节核对】

| 地址 | 字节 | 值 | 用途 |
|---|---|---|---|
| `0x8bc13c` | `00 00 c8 42` | **100.0f** | 解析 Item/Topic priority(%) 时的上限：`if v>100 then v:=100` |
| `0x8bc164` | `0a d7 a3 70 3d 0a d7 a3 f8 3f` | **0.01**（x87 80-bit） | Item priority 下限 |
| `0x8bc170` | `2c 65 19 e2 58 17 b7 d1 f1 3f` | **0.0001**（x87 80-bit） | Topic priority 下限 |
| `0x8bc130` | `ae 47 e1 7a 14 ae 47 81 ff 3f` | **1.01**（80-bit） | TopicSkipAF 默认值 |
| `0x8bcc5c` | `00 00 c8 42` | **100.0f** | `delay%/100` 除数 |
| `0x8bccac` | `00 00 00 3f` | **0.5f** | 抖动函数第二参数 = delta×0.5 |
| `0x8bc754` | `00 00 c8 42` | **100.0f** | 优先级线性插值分支的除数 |
| `0x8bcc6c` | UTF-16 | `"Interval increase > 200 days\r\n"` | 超长提示 |

读取 percent 的 helper（0x8bbfd5 附近）：
`StrToFloat → if v > 100.0f then v := 100 → if v < 0.01 then v := 0.01 → 存 double 到设置+0x31`；
第二个走同样逻辑、下限 0.0001，存 +0x39。对应 ini 的 `Item priority=6` / `Topic priority=3`。

### 2.5 主路径伪代码【静态，逐指令核对】

```
today := FUN_00a73224(collection)                 // 集合日序号
FUN_00a6f6e4(collection, elemId, @elemRec)        // 118B 元素记录
prio  := FUN_00920f9c(elemId)                     // 优先级百分比 0..100（队列位置）

elapsed := today − elemRec.u16[0x12]
if elapsed < elemRec.u16[0x10] then elapsed := elemRec.u16[0x10]
if elapsed = 0 then elapsed := 1

*oldIv := elapsed                                  // 只是把 elapsed 写回调用者的临时量

if settings.+0x06 <> 0 then                       // ReRun：走 §2.6 的替代公式
    delta := FUN_008bc638(elemType, settings, prio)
    *ratio := (elapsed + delta) / elapsed
    return true

case elemType of
  1 (ITEM):
      if settings.+0x1c <> 0 then return false                      // Skip items
      qualified := (elapsed >= settings.+0x1e)                      // ItemSkipInterval(500)
                or (elemFI  <  settings.+0x26)                      // ItemSkipFI(6)
                or (settings.+0x2f <= elemRec.i32[0x35])            // ItemSkipPostpone vs RecentPostpones
                or (prio < settings.+0x31)                          // ItemPriorityDelay(6%)
      if qualified then inc _DAT_00d176e7; return false
      pct := settings.+0x10; maxD := settings.+0x14; minD := settings.+0x18
  0, 2 (TOPIC/其它):
      if settings.+0x1d <> 0 then return false                      // Skip topics
      qualified := (elapsed >= settings.+0x22)                      // TopicSkipInterval(800)
                or (elemAF  <= settings.+0x27)                      // TopicSkipAF(1.01)
                or (settings.+0x30 <= elemRec.i32[0x35])            // TopicSkipPostpone vs RecentPostpones
                or (prio < settings.+0x39)                          // TopicPriorityDelay(3%)
      if qualified then inc _DAT_00d176eb; return false
      pct := settings.+0x12; maxD := settings.+0x16; minD := settings.+0x1a

d0    := Round(elapsed × (1 + pct/100)) − elapsed
delta := Round( 2 × d0 × Sqrt(prio/100) )         // ← 0x407bbc = FSQRT，0x8bcc5c=100
if delta > maxD then delta := maxD                // ★ min/max 夹的是 delta
if delta < minD then delta := minD
if delta > 200 then ShowMessage("Interval increase > 200 days")   // 只提示，不夹

if settings.+0x0f = 0 then                        // Simulate=0 才做（§2.7）
    delta := Round( FUN_00948090(delta×0.5, delta) )

if delta < 1 then delta := 1
new := elapsed + delta
*ratio := new / elapsed
return true
```

**关键点（直接回答任务问题）**
- 输入：`elemId` + 67B 设置；输出：`ratio = new/elapsed`、`delta`、`new = elapsed+delta`。
- `delay%` 直接乘在 **elapsed** 上（`1+pct/100`），没有“目标负载”迭代。
- **min/max 夹 delta**（提示原文 “Maximum interval limits the maximum **delay**” 正好对上）。
- 优先级百分比先用于 **skip**（最前 6%/3% 不推），再用于 `sqrt` 缩放 delta。
- 真推迟与 Simulate 的唯一差别：§2.7 的随机抖动（Simulate 不加）。

**地址索引（便于复核）**

| 代码块 | 地址 |
|---|---|
| 取 elapsed（today − +0x12），夹到 ≥ interval(+0x10) | `0x8bc7d1`–`0x8bc89c` |
| item 跳过条件（SkipItems/skip interval/FI/skip postpone/priority%） | `0x8bc907`–`0x8bc94a`（计数器 `0xd176e7`） |
| topic 跳过条件（含 AF Real48→double、`0x40a358`） | `0x8bc98c`–`0x8bc9d8`（计数器 `0xd176eb`） |
| delay% → ratio（`1+pct/100`，除数 `0x8bcc5c`） | `0x8bc967`（item）/ `0x8bc9fb`（topic） |
| `d0 = round(elapsed×ratio) − elapsed`，写 *delta | `0x8bca1b`–`0x8bca62` |
| **× sqrt(prio/100)**（`0x407bbc = FSQRT`） | `0x8bca64`–`0x8bcaaa` |
| **min/max 夹 delta**（item `0x8bcacf`，topic `0x8bcafd`） | `0x8bcabd`–`0x8bcafb` |
| `delta>200` 提示（字符串 `0x8bcc6c`） | `0x8bcb29`–`0x8bcb5e` |
| 随机抖动（Simulate=0 才进） | `0x8bcb63` 起 → `FUN_00948090`（`0x948090`） |
| `new = elapsed+delta`，`ratio = new/elapsed` | `0x8bcbcd`–`0x8bcc19` |

### 2.6 ReRun 分支：`FUN_008bc638`（按优先级线性插值）

`FUN_008bc638(elemType, settings, prio: Double)`：

```
item  : delta := settings.ItemMinInterval  + Round( (ItemMaxInterval  − ItemMinInterval ) × prio/100 )
topic : delta := settings.TopicMinInterval + Round( (TopicMaxInterval − TopicMinInterval) × prio/100 )
```

即：**高优先级（prio≈0）只加 min 天，低优先级（prio≈100）加到 max 天**，中间线性。
`new = elapsed + delta`，`ratio = new/elapsed`（不再经过 clamp/sqrt/抖动，直接返回）。

开关是设置 `+0x06`（RTTI 名 `ReRun`，ini 不持久化）。
**推断**：它对应对话框 `ModifyByPriorityCheckBox`「Modify delay in proportion to element priority」
（该控件无 OnClick，只在 Postpone/Save 时读取）——语义完全吻合，但「控件→+0x06」这一跳
还差一次运行时确认（§6）。

### 2.7 真推迟时的随机抖动 `FUN_00948090`【静态，逐指令核对】

`FUN_00948090(a, b: Double): Double`（cdecl，`ret 0x10`；调用处 a=delta×0.5，b=delta）：

```
r1 := Random                        // 0x407680：Delphi LCG（seed 0xbfb008，×0x8088405+1）
x  := r1 / 2                        // 0x9481e8 = 2.0f
n  := −10.857763300760043 × Ln(1 − 1.9797936371453138 × x)    // 0x407b98 = Ln；n ∈ [0,~50)
if Random > 0.5 then n := −n        // 0x948204 = 0.5f
a  := (a < 4.0) ? 1.0 : a           // 0x9481e0 = 4.0f  → 即 a = (delta<8 ? 1 : delta/2)
a  := Min(a, b + 4.0)               // 对正 delta 这步不改变 a
a  := Clamp(a, 0, 100)              // 0x9481e4 = 100.0f
res := b + a × n / 50.0             // 0x948208 = 50.0f
if res < 1 then res := 1
return res
```

代入 a、b：

```
delta' = Round( delta + a × n/50 ),  n = ±10.8578×Ln(1 − 1.9798·r),  r = Random/2 ∈ [0,0.5)
        a = 1            (delta < 8)   → 抖动最多 ±1 天
        a = delta/2      (delta ≥ 8)   → 抖动 = delta × (1 ± n/100)，典型 ±7%，最大 ±50%
```

|n|/50 的分位：r=0→0，0.1→0.048，0.25→0.148（中位），0.4→0.341，r→0.5→≈1.0。
**只对真推迟生效；Simulate 时跳过**（所以模拟报告是确定性的）。

与前序 GUI 实测（`sm19src\work\testpostpone\coll` 原始数据：slot2 topic iv=1、slot3 topic iv=6，
`+0x12` 都是 1，默认 topic min=6）：

- slot2：elapsed=1 → d0=1 → delta 预夹取≈1 → **夹到 min=6** → 抖动 −1 → **new=6** ✔（实测 6）
- slot3：公式在 min=6 下给 delta=6 → new=12，抖动至多 −1 → 11~13；**实测 10**。
  → 若那次运行的 `Topic min interval` 实际是 **5**：slot2 = 1+5 = 6 ✔、
  slot3 = 6+5 = 11，抖动 −1 → **10** ✔，两点同时吻合。
  即 10 与 12 的差来自 **min 设置**（不是公式结构）。已列入 §6 验证清单。

> ⚠ 重要陷阱：`sm19src\work\testpostpone\coll` 里的 after 值（2:6、3:10、4:4、5:6、6:6、
> 7:6、9:7、10:7、11:4）**是我们自己复刻版 `smpriority.AutoPostpone` 的输出**
> （`interval×(1+pct×AF/1.2)` 再夹 [min,max] 的逐条结果），不是原版输出；
> 前序报告把它当成“原版实测”来拟合 AF 缩放，才会得出与静态逆向不一致的结论。



### 2.8 统计量与「+34」【静态 + 实测】

`FUN_008bccb0` 在 `FUN_008bc758` 返回 true 后：
```
0xd176c3 += 1                 // Elements postponed
0xd176c7 += delta             // Average delay interval = Σdelta / count
0xd176cf += ratio − 1.0       // Average delay % = Σ(ratio−1)/count × 100
0xd176cd := max(0xd176cd, new)          // Max interval found
FUN_008bc758 里还维护 0xd176cb = max(elapsed)   // Max interval qualified
FUN_00a87004(*count, elemId, 1)          // 队列登记
if settings.+0x0f = 0 then FUN_00a5dde4(collection, elemId)   // 重排下次复习（写回盘）
```
- **`ratio` 只用于统计**（`Average delay %`），**不写回记录**。
- 元素记录 `+34..+39`（Real48）写的是**新 interval**（前序实测：1→20 解得 20.0、
  6→17 解得 17.0；若是倍率，6→17 应得 2.83 → 排除）。
- **写回路径已解**：`FUN_00a5dde4(collection, elemId, ratio: Double)` 里
  ```
  rec := GetElementRecord(elemId)
  if rec.+0x01 <> 1 then Exit                    // 只处理已重复过的元素
  elapsed := CurrentDayNo − rec.u16[0x12]
  if elapsed < rec.u16[0x10] then elapsed := rec.u16[0x10]
  new := Round( elapsed × ratio )
  if new <= elapsed then new := elapsed + 1
  FUN_00a53050(collection, elemId, @rec, elapsed)   // 写 +16/+34 等
  ```
  即 `new = Round(elapsed × ratio) = elapsed + delta`，与 `FUN_008bc758` 自洽。
  `FUN_008bccb0` 调用它时把 `ratio` 作为第 3 个（栈上 Double）参数传入。
- 常见误读纠正：`+34` **不是** new/old 倍率；函数内算出的 `ratio` 只用于统计。

---

## 3. 「负载调平」真相：原版其实没做全局调平

【静态】整条链里**不存在**：
- 读 `workload.dat` / `stats\burden.dat` 求日均负载；
- 以“今天已排多少”为输入反推 interval；
- 迭代/收敛循环（`FUN_008bcda0` 只是遍历候选）。

原版实际做的三件“平衡”事，全部是**逐元素、局部**的：
1. 用 `elapsed`（逾期天数，≥interval）放大逾期元素的推迟量 → 减少“逾期堆积”；
2. 用 `sqrt(优先级%)` 缩放：低优先元素推得多（最多 2×），高优先元素推得少；
3. 用 `min/max` 夹 delta，再用随机抖动把增量打散，避免整批元素同一间隔。

> 结论：任务书里「按当日负担/到期日调平」是前序从结果反推的**误解**；
> 原版没有全局目标函数。对 FSRS 复刻来说，这正是可以显著改进的地方。

### 3.1 与前序两次互相矛盾的观测对账（关键！）

前序留下两条看似矛盾的实测：
- A（R3，默认 topic delay=50%）：interval 1 → **6**、6 → **10**；
- B（同一批元素，Delay factor=2.0 = 100%）：interval 1 → **20~30 天**。

用本节的 `elapsed` 公式可以**同时解释**，关键是**实验当天的集合日序号**（下面的日期是【推断】，
前序没有记录实验日期，但副本数据的 mtime/LastRep 都在 11-22~12-01 区间）：

- 实验 A 在元素创建后的**第 2 天**跑（最后重复日 = 第 1 天）→ `elapsed = max(1, interval)`，
  对 interval=1 的元素 elapsed=1、对 interval=6 的 elapsed=6 → 退回“按 interval 算”的形态：
  - 1 → d0=1 → delta≈1 → clamp 到 topic min(6) → 抖动 −1 → **6** ✔
  - 6 → d0=3 → delta≈4 → clamp 到 min(6) → new=12，抖动/实际 min 设置可落到 **10** ✔
- 实验 B 在**更晚的日子**跑（数据从 11-22 到 12-01+，集合日 10+）：interval=1 的元素
  `elapsed ≈ 10~15`（逾期），`d0 ≈ elapsed`，delta ≈ elapsed（×√优先级的 0.5~1.5），
  夹 item max=50 → new ≈ **20~30** ✔

→ 两条实测都落在同一个公式里；差别只来自 `elapsed`（元素逾期天数）。
这也解释了为什么前序用「AF/1.2 缩放」的拟合在 A 上能对上（A 里 elapsed=interval）、
到 B 就完全失效。

---

## 4. 对现有 `smpriority.AutoPostpone` 的评估与改法

对照 `sm19src/units/smpriority.pas` 的 `PostponeOneElement`（1138–1219 行）：

| 项 | 原版（静态） | 现有实现 | 判定 |
|---|---|---|---|
| 基准量 | `elapsed = max(集合日−上次重复日, +16 interval)` | `iv = +16 interval` | ❌ 根因错误（逾期元素推不够） |
| 公式 | `elapsed×(1+pct%)` | `iv×(1+pct%)` | ❌ |
| 优先级因子 | `delta := Round(2×d0×√(prio/100))` | 无 | ❌ |
| min/max 夹取对象 | **delta** ∈ [min,max] | 结果 interval ∈ [min,max] | ❌ 口径错 |
| ReRun 分支 | `delta = min + Round((max−min)×prio/100)` | 无 | △ |
| 随机抖动 | 真推迟时 `delta + a×n/50`（a=1 或 delta/2，§2.7） | 无 | △（可选项） |
| 200 天提示 | `delta>200` 弹提示（不夹） | 无 | △ |
| skip 条件 | SkipItems/Topics、skipInterval(Δ 用 elapsed)、SkipFI(byte)、SkipAF(double Real48)、SkipPostpone(RecentPostpones)、Priority%(double) | 部分（FI/AF/priority% 未接） | △ |
| `Priority` 方法 | `TopPriority=1` 时按 `PriorityLimit` 留最前 N 个不推（写 unpostponed.sub） | 已有近似（按 priority.sub 位置） | ✔/△ |
| `+34` 语义 | 写新 interval | 写 new/old 倍率 | ❌ 偏差（前序已知） |
| 统计报告 | count / Σdelta / Σ(ratio−1) / max new / max elapsed | 无 | △ |

**建议改法（按优先级）**：
1. 取「上次重复日」（`+0x12` 日序号，或由 `+0x14` TDateTime + FirstDay 换算）→ 算 `elapsed`；
2. 公式改成 `elapsed×(1+pct/100)`，`delta = new−elapsed`；
3. 加 `sqrt(prio/100)` 缩放（`prio` 由 `SMPQueuePercentOfPosition` 已有函数可算）；
4. min/max 改成夹 **delta**；
5. skip 条件接上 `Priority%`、`SkipFI`（FI 从记录外查）、`RecentPostpones`；
6. `+34` 改写新 interval；
7. （复刻保真度）真推迟时加 §2.7 的抖动；Simulate 时不加。

---

## 5. FSRS 版改进设计（本研究的重点）

### 5.1 目标函数与约束

原版（被动、局部）：
```
delta_i = clamp( Round(2×(Round(elapsed_i×(1+pct_i/100))−elapsed_i)×√(prio_i/100)), min_i, max_i ) + 抖动
```
FSRS 版（主动、全局）写成一个**带 R 硬约束的负载调平优化**：

**决策变量**：每张卡的新间隔 `d_i`（天，整数 ≥1），推迟量 `δ_i = d_i − d_i^FSRS`。

**目标（最小化 horizon 内每日复习量方差）**：
```
minimize  Σ_{t∈[today, today+H]} ( L_t(d) − L̄ )²  +  γ·Σ_i (δ_i / d0_i)²
其中      L_t(d) = Σ_i 1[due_i(d)=t] · w_i         （w_i = 该卡单次复习预估耗时）
          L̄     = Σ_t L_t / H
```
第二项是“别推太狠”的正则（`d0_i` = FSRS 基线建议间隔）。

**约束**：
```
(C1) R 损失上限（硬）:  R_i(d_i) ≥ R_min      ⇒ d_i ≤ dmax_i(R_min)
(C2) 推迟上限（软→硬）: d_i ≤ ceil( d0_i × (1 + delay_max) )     // 沿用 Item/Topic delay%
(C3) 只推不提前:        d_i ≥ d0_i
(C4) 每日容量（可选）:  L_t ≤ C_t
(C5) 保护高优先:        prio_i < Priority% 的卡不参与调平（沿用原版语义）
```

### 5.2 调平算法伪代码

```
输入: 候选卡 C（按 priority.sub 顺序），horizon H，R_min，delay_max，容量 C_t
输出: 每张卡的新间隔 d_i

1) 基线
   for i in C:
       d0_i    = FSRS_next_interval(R_target=0.9, S_i, D_i)
       dmaxR_i = 二分求 d 使 R_i(d) = R_min            # 硬上限
       dmax_i  = min(dmaxR_i, ceil(d0_i*(1+delay_max))) # 软上限
       t0_i    = today + d0_i
2) 初始负载曲线 L[t] = Σ_i 1[t0_i=t]·w_i
3) 贪心重排（可推空间小的先定，避免把别人挤死）
   for i in C sorted by (dmax_i − d0_i) ascending:
       best = argmin_{d∈[d0_i, dmax_i]} cost(i,d)
       cost(i,d) = α·(L[d] + w_i)²
                 + β·(R_i(d) − R_i(dmax_i))          # 越小越好（R 损失）
                 + γ·((d − d0_i)/d0_i)²
       把 i 从 t0_i 移到 today+best，更新 L
4) 可选 refine：把“卡→天”建成带下界/容量的最小费用流，
   费用 = 负载二次项的线性化（分段边际），求全局最优
5) 输出 d_i；写回 +34 新间隔（与复刻口径一致）
```

工程简化版（第一版即可落地）：
- `β` 走硬约束（二分 `dmaxR_i`），只调 `α:γ`（建议 1:0.25）；
- `L_t` 初值用连续近似 `Σ w_i/d_i`，再用真实 `d_i` 离散计数修正 2~3 轮；
- 容量 `C_t` 缺省取 `P90(L)`；超容量的天把“可推空间最大”的卡往后挪一格，最多 3 轮。

### 5.3 与原版参数的映射

| 原版参数 | FSRS 版角色 | 处理 |
|---|---|---|
| `Item/Topic delay %`（20/50） | `delay_max` 软上限 | **沿用**（`d ≤ d0×(1+pct)`） |
| `Item/Topic max interval`（50/100） | `dmax` 附加绝对上限 | **沿用**，但语义改成“结果间隔上限”（更直观；原版是夹 delta） |
| `Item/Topic min interval`（1/6） | `δ_min` 最小增量 | **沿用**（`d ≥ d0+δ_min`） |
| `Item/Topic priority (%)`（6/3） | 高优先保护 | **沿用**：`prio < threshold` 的卡不参与调平 |
| `Skip items/topics` | 类型开关 | 沿用 |
| `Item skip FI` / `Topic skip AF` | 低 FI / 低 AF 不推 | 沿用（FSRS 里可换 `S` 低/`D` 高 不推） |
| `Item/Topic skip interval`（500/800） | 长间隔不推 | 沿用（改成 `d0 > 阈值`） |
| `Item/Topic skip postpone`（50/100） | 反复推迟保护 | 沿用（RecentPostpones） |
| `Dilute` | 是否把未到期卡也纳入负载平滑 | 沿用 |
| `TopPriority` + `Priority limit` | 前 N 个高优先不推 | 沿用（或直接由 `Priority%` 替代） |
| `ReRun` / `Modify by priority` | 优先级比例延迟 | **替换**为 `prio` 进目标函数权重 |
| `Sub-branch use` | 分支级设置 | 第一版只做全局设置 |

**替换掉的**：`elapsed×(1+pct%) + sqrt(prio) + 抖动` 整套 → 换成
`FSRS 基线 d0 + 受 R/delay/max 约束的全局调平`；min/max 从“夹 delta”改为“约束 d”。

### 5.4 用真实数字走通的例子

数据（EXTEST 副本 `testpostpone\coll`，13 槽位、11 个活元素；topic delay=50%、
topic min=6、topic max=100、item min=1、item max=50；11-22 为集合第 1 天）：

**原版静态公式复算（due 元素，elapsed=interval）**：

| 槽位 | 类型 | interval | elapsed | d0=Round(el×1.5)−el | delta=Round(2·d0·√(p/100)) p=50 | clamp[6,100] | 抖动(delta<8 → ±≤1) | new |
|---|---|---|---|---|---|---|---|---|
| 2 | topic | 1 | 1 | 1 | 1 | 6 | −1 | **6**（前序报告记 6；也等于复刻版输出） |
| 3 | topic | 6 | 6 | 3 | 4 | 6 | 0 | **12**（前序报告记 10；min=5 时 11−1=10 可对上，§2.7） |

前序报告的 1→6 与静态公式在 min=6 + 抖动 −1 下吻合；6→10 需要 min=5（或 elapsed 不同）。
**注意**：这两个数同样出现在我们复刻版 `testpostpone` 的期望值里（`work\testpostpone\out.txt`），
所以不能再当作“原版实测”使用——真正的原版证据是静态逆向本身 + `+0x12`/`+0x10` 的字段含义。


**FSRS 版（同一批元素）**：设 `d0_i` 全为 6、`R_min=0.85 → dmaxR=12`、
`delay_max=50% → dmax=9`、`w_i=1`、容量 `C=2`：

```
第 1 步  L[6]=11 张（远超 C=2）
第 2 步  按“可推空间”排序后贪心：
          5 张 → d=6   [当天 5 张]
          4 张 → d=8   [8 号 4 张]   R≈0.88 ≥ 0.85 ✔，d≤9 ✔
          2 张 → d=9   [9 号 2 张]   R≈0.875 ✔
第 3 步  方差：原 (11,0,0) → Var≈40.3；调平后 (5,0,0,0,4,2) → Var≈2.9（降 ~93%）
          最大 R 损失 = 0.9−0.875 = 0.025（由 R_min 硬保证）
```

每一步都有 `R ≥ R_min` 的硬保证，而原版的 `elapsed×2` 不保证任何 R —— 这是 FSRS 版的核心优势。

---

## 6. 验证状态与「只验一个点」的计划

**本轮未跑 GUI**。原因：① 前序 agent 的失败模式正是 GUI 驱动（点错 `TGetIntervalDlg`）；
② 静态已把「真推迟=确定性公式 + 随机抖动、Simulate=纯确定性」分开，**抖动使单点数值验证
的意义大打折扣**；③ 时间预算用于把 6 个任务问题全部钉死更划算。

若要做一次最小验证，建议验证**确定性分支**（Simulate 不抖动）且只验一个点：
- 点：`Simulate` + `Delay factor=2.0`（=100%）+ 单个 topic、interval=6、elapsed=6、
  priority 百分比可算出 → 预测 `delta = clamp(Round(2×(round(6×2)−6)×√(p/100)), 6, 100)`；
- 预期：报告里 `Average delay interval` 应等于 Σdelta/count（不是 old×(1+pct)）；
- 步骤：唯一副本 `C:\sm19probe\AP2_<n>` + 同时复制 `<name>.Kno`；先把副本
  `collection.ini` 里指向 `C:\supermemo\systems` 的路径改成副本；用
  `tools\gui_lock.ps1` + `tools\shot_orig.ps1`；**绝不手写 Start-Process**；
  不碰 `C:\supermemo\systems\`；不杀用户 `sm19.exe`；不 git commit。
- 仍存疑、最值得验证的两点：① `+0x06` 是否确实来自 `ModifyByPriorityCheckBox`；
  ② `elapsed` 用 `+0x12`（日序号）还是 `+0x14`（TDateTime）换算（静态看是 +0x12）。

---

## 7. 复现脚本 / 原始输出

| 文件 | 作用 |
|---|---|
| `ghidra_scripts\ApProbe.java` | 反编译指定 VA、dump 常量（含 80-bit）、xref、列函数 |
| `ghidra_scripts\ApProbe2.java` | 同上 + 反汇编区间 + UTF-16 字符串搜索 |
| `ghidra_scripts\ApProbe3.java` | 反编译 + 对**未定义区**强制 `disassemble` + 字符串 xref |
| `work\ap\ap_probe1.c.txt` … `ap_probe6.c.txt` | 全部反编译/反汇编原始输出（去掉日志前缀） |
| `work\ap\_ini_reader.c.txt` | `FUN_008b9f0c`（postpone.ini 读取）全文 |
| `work\ap\postpone_rtti_hex.txt` | `TPostponeDataC` RTTI 字段表十六进制（可手工复核 end-offset） |
| `work\ap\_rec_check.txt` / `_rec_dates.txt` | 元素记录 +0x12（上次重复日序号）实证 |
| `work\ap\_consts.txt` / `_helper_ext.txt` | 常量与抖动系数的字节级复核 |
| `work\ap\run_probe.ps1` | 一键复跑（默认 probe2 的核心函数集；`.\run_probe.ps1 3 fn:0x8b9f0c` 等） |
| 命令 | `analyzeHeadless.bat "F:\Projects\逆向\ghidra_proj_ap" sm19 -process sm19.exe -noanalysis -readOnly -scriptPath ghidra_scripts -postScript ApProbeN.java <args>` |

> 工程副本：`ghidra_proj_ap\`（287 MB）。原 `ghidra_proj` 被其它进程锁住时不要硬抢，
> 复制 `.gpr/.rep` 后独立跑即可（本轮做法）。

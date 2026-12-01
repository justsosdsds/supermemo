# SuperMemo 19 学习调度引擎：结论台账

日期：2026-12-01
用途：把所有已解出的调度机制集中在一处，**每条结论标注证据类型与置信度**，方便后续实现时查证、也避免重复调查。

证据类型图例：

| 代号 | 含义 |
|---|---|
| **D** | 数据吻合（用独立 Python 重算，与磁盘/统计文件逐字节对照） |
| **A** | 反汇编（Ghidra 反编译某个函数，地址已记录） |
| **B** | 行为实验（副本 + 原版 GUI，前后 diff） |
| **S** | 静态数据（矩阵 dump、文件长度、字符串表） |
| **I** | 推断（无直接证据，标注为推断） |

---

## 一、元素记录的调度字段

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| `+10` u16 = 类型标记（81=Topic，112=Item） | 确定 | D+S | 全部 113 条元素扫描 |
| **`+12` u16 = reps** | 确定 | B+D | 状态栏 "N rep" 读它；每次重复 +1；Done 后清 0 |
| `+14` u16 = 恒 0 | 确定 | D | 113 条全 0 |
| **`+16` u16 = interval（整数天）** | 确定 | B | 只改 `+16` 1→5，状态栏立刻 `5 days` |
| `+18` u16 = 恒 1 | 确定 | D | |
| `+20` f64 = TDateTime（创建/最近重复时刻） | 确定 | D+B | 重复时被写成"现在" |
| `+28` 6B = AF（Real48，指数在前） | 确定 | D | 编解码已解，`1.2 = 81 9A 99 99 99 19` |
| **`+34` 6B = 上一次重复的倍率 new/old** | 确定 | B+D | 5→6 得 1.2、4→7 得 1.75、7→10 得 10/7 逐位吻合 |
| `+40` u32 = 元素 ID / 创建序号 | 中高 | D | EXTEST 4..13；也是「最后一条历史记录的 1-based 行号」 |
| `+48` u32 = Forgetting index（默认 10） | 确定 | B | GUI 改 FI 后只有这个 u32 变（0a→0f） |
| `+103` 6B = ordinal | 确定 | D | 新建元素从 10001 起 |
| `+109` = 恒 0x08（90/90） | 确定 | D | 语义未定 |
| `+114..117` ∈ {0,1,13,15,18} | 低 | D | 语义未定，对不上任何已知列 |

### ⚠ 已纠正的错误定义

| 旧定义 | 实际 | 影响 |
|---|---|---|
| `+14` i32 = `reps<<16` | 那是 `(interval<<16) \| 0` | 把 interval 读成了 reps |
| `+34` = interval | 是倍率 | interval 被读成倍率 |

**为什么长期没发现**：EXTEST 里所有元素都是从 `interval=1` 做第一次重复，倍率正好等于新 interval，两个字段数值相同。

**已修**：`smsched.pas` / `uContents.pas` / `smpriority.pas`（提交 `848fabf`）。

---

## 二、调度计算

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| 下次复习日 = 上次复习日 + interval | 确定 | B+D | 上次复习日取自 RepetitionHistory，**不存储** |
| 新 interval ≈ `ceil(old × AF)` + **0~2 天随机扰动** | 中高 | B | 同一输入复跑结果不同：old=1 时 3/2/2，old=4 时 7/6 |
| AF 每次重复都会被微调 | 中高 | B | 1.1815 → 1.194~1.218 |
| interval=0 = 未排程标记 | 中高 | B | 新建 / Done 后；状态栏显示 `0 days`，仍可被 Learn 选中 |
| `alg17/StabilityIncrease.dat` = 20³ 有效 + 第 21 行列哨兵 0 | 确定 | S+A | 索引 `R*441 + S*21 + D` |
| `alg17/FirstInterval.dat` = 21×21×36 doubles | 确定 | S+A | exe 字符串 "Cannot read the lapse interval matrix" 紧邻它 |
| `R=0, S=1` 行与 SM20 U-factor 表逐位相同 | 确定 | D | |
| `Recall` / `RecallCases` / `SleepRecall` / `ForgettingCurve` / `DifficultyDistribution` 在出厂集合里全 0 | 确定 | S | 所以原版在这些集合上走的是别处 |

### 未解

- **评分的精确权重公式**（R/S/D 三个量化索引怎么从 AF/interval/reps 算出来）
- 随机扰动的精确分布（是均匀 0..2 还是别的）
- AF 微调的具体幅度

---

## 三、优先级（`priority.sub`）

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| **优先级没有计算公式** | 确定 | B+D | 扫描 24 个集合全部 1/2/4 字节偏移做单调性检验，无一能复现顺序 |
| `priority.sub` 本身就是权威有序表 | 确定 | B | 替换成倒序后原版照样显示且不重写 |
| `Percent = 100*index/(n-1)` 只是线性映射 | 确定 | D | |
| Priority 操作只重排 4 字节 id 数组，元素 118 字节不动 | 确定 | B | |
| Ordinal 操作只改 `+103..+108`，`priority.sub` 不变 | 确定 | B | |
| **没有 `Priority▸Set`**，Set 只在 Ordinal 轴上 | 确定 | S | 原版菜单分组（`018_0.dfm`） |
| **`Blend` 只存在于 Ordinal 轴** | 确定 | S | 用 subset 文件顺序混合 ordinal |
| 新元素插入队列顶部附近，ordinal 从 10001 起，后建的在前 | 确定 | B | `[8,9,10,11,7,6,5,3,4,2,1]` → `[8,15,12,14,9,10,11,...]` |

---

## 四、Auto-postpone

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| 触发条件 = **每个学习日最多一次**，不按积压量 | 确定 | B+S | `collection.ini [Learning] Auto-postpone` + `Last Auto-postpone`（集合日序号） |
| 推迟**只改 `+16` interval 和 `+34` 倍率** | 确定 | B | `priority.sub` / `RepetitionHistory.dat` 逐字节不变 |
| 公式 = `interval × (1+delay%)` 再夹到 `[min, max]` | 确定 | B | 原版实测 1→6、6→10；实现算出 1→6、6→10.2089（截断 10） |
| `Item delay` 存的是**百分数**（20 = 1.2 倍） | 确定 | S | DFM 控件显示 1.2 / 20% |
| `Topic skip AF=1010` 是 **×1000**（界面 1.01） | 确定 | S | |
| `Dilute=1` 就是「Include non-outstanding」 | 确定 | S | |

### `postpone.ini` 完整键表（22 个）

```
Priority=0           是否启用「跳过最前面 N 个」方法（0=用 Parameters）
Priority limit=50    那个 N
Item delay=20        百分数 -> interval x 1.2
Topic delay=50       百分数 -> interval x 1.5
Item max interval=50     结果上限
Topic max interval=100
Item min interval=1      结果下限
Topic min interval=6
Skip items=0         1 = 整类跳过 items
Skip topics=0
Item skip interval=500   interval > 500 跳过
Topic skip interval=800
Item skip FI=6           FI <= 6 跳过
Topic skip AF=1010       AF > 1.01 跳过
Item skip postpone=50    已推迟 50 次后跳过
Topic skip postpone=100
Item priority=6
Topic priority=3
Dilute=1
Item modify by FI=1
Topic modify by AF=1
Sub-branch use=1
```

---

## 五、学习队列与负载

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| **`workload.dat` = 8 字节/天，无文件头** | 确定 | A+D | `+0` u16 Item 数、`+2` u16 Topic 数、`+4` u32 未用（恒 0） |
| 天 #0 = `ElementInfo.dat` 第 0 条记录 `+20` 的日期 | 确定 | D+A | 记录 #d = 第一天 + d 天；文件长 = 8 × 天数 |
| 6 个集合里 5 个逐字节重算一致 | 确定 | D | 第 6 个是被 Python 工具改过、原版未登记的集合 |
| **`burden = Σ(1/interval)`**，Item/Topic 分开，×1000 | 确定 | D | EXTEST：Items 1667、Topics 4667、合计 6333，与 stats 完全吻合 |
| `retention.dat` 是 **×10000**（9000 = 0.9） | 确定 | D | 纠正了旧记录 |
| `Recall.dat` / `R SM16/17.dat` 是 ×100000 | 确定 | D | |
| `OutstandingItems/Topics` = `priority.sub` 的**保序类型子集** | 确定 | A+D | |
| 重建时 `Outstanding.sub = Items ++ Topics`（简单拼接） | 确定 | A | `FUN_a82ae8` |
| **跨天才会重建**（`[Learning] Outstanding day` ≠ 当天天号） | 确定 | A | `FUN_a5fd60` |
| **真正的混合在 Auto-sort**：按 Topic Proportion（默认 5%）贪心交错 | 确定 | A | `FUN_0096a110`；只要「已放 Item 占比 < 95%」就放 Item |
| 所以 3 个 Item 先学完再学 7 个 Topic（**不是 Topic 优先**） | 确定 | A | 反直觉，但反汇编与文件顺序都支持 |
| `Item/Topic Sorting = 8/12` 是随机化百分比 | 中高 | A+S | |

### 未解

- `time.tim` 的绝对纪元（12 字节/条 = `(起始, 结束, 0)`，秒级单调时钟，差值 = 单次复习耗时）
- `time.dat` 的单位
- 72 字节默认长度（9 天）的来源
- 学习量硬上限（`[Stats] Max outstanding` 只是统计量，没找到 cap 字段）

---

## 六、Topic 特有行为

| 结论 | 置信度 | 证据 | 说明 |
|---|---|---|---|
| Topic 的 interval 语义与 Item 相同（几天后再读） | 确定 | B | |
| **阅读点不影响调度** | 中高 | B | 9 个 read point 值扫描 + 3 次复跑，差异全部由随机化解释 |
| 阅读点在重复时原样保留、Done 时清零 | 确定 | B | |
| **Topic 不会毕业成 Item** | 确定 | B | 普通重复只是离开 `OutstandingTopics.sub`、priority 位置变差 |
| 真正的「退役」是 **Done**（Ctrl+Shift+Enter） | 确定 | B | `+12/+16/+34` 全归 0、阅读点清空、追加 grade=5、priority 到最后、清空子元素正文 |
| Topic 学习条**没有 5 档评分**（只有 Next repetition + Cancel + Done + Forget） | 确定 | B | Item 才是 Show answer + 5 档 |
| 但每次重复/Done 仍写 grade=5 到 RepetitionHistory | 确定 | B | |

---

## 七、RepetitionHistory 记录布局（39 字节）

| 偏移 | 类型 | 含义 | 置信度 | 证据 |
|---|---|---|---|---|
| `+0` | i32 | 元素 id（= 槽位号） | 确定 | D |
| `+4` | i32 | 第几次复习 | 确定 | D |
| `+8` | u16 | 恒 1 | 确定 | D |
| `+10` | f64 | TDateTime | 确定 | D |
| `+18` | 6B | 疑似 AF（Real48） | 中 | D |
| **`+24`** | u8 | **值域 8..11，空记录 11** —— 语义待定（疑似量化索引） | 低 | D |
| `+25` | u16 | 0xFFFF | 确定 | D |
| **`+27`** | u8 | **评分 1..5，空记录 255** | 中高 | D |
| `+38` | u8 | 255（多数）或别的值 | 低 | D |

**待与 agent-14 核对**：它报告评分在 `+24`。我的实测（585 字节 15 条）显示 `+27` ∈ {1,2,3,4} 且空记录为 255，`+24` ∈ {8..11} 且空记录为 11。两者至少有一个需要修正。

---

## 八、我们的实现现状

| 单元 | 状态 | 说明 |
|---|---|---|
| `smsched.pas` | ✅ 字段已更正 | reps=+12、interval=+16、ratio=+34 |
| `smfsrs.pas` | ⚠️ 仍是 FSRS-6 | 等原版公式解出后替换 |
| `smtopic.pas` | ✅ 新增 | `ReadTopicState`；**故意没实现** `PredictAfterReading`（随机化未解） |
| `smitem.pas` | 🔄 agent-14 在写 | 评分 → 新 AF/interval |
| `smpriority.pas` | ✅ 新增 | 队列/Spread/AutoPostpone，已按 +16/+34 更正 |
| `smworkload.pas` | ✅ 新增 | workload.dat 读写 + 队列构建 + burden |
| `uPostponeDlg.pas` | ❌ 与原版不符 | 现在是「加天数」，原版是「乘百分比」 |
| `uSpreadPrioritiesDlg.pas` | ❌ 与原版不符 | Spread 实际什么都没做 |

---

## 九、优先级最高的待办

1. **评分的精确权重公式**（agent-14 正在做）—— 这是替换 FSRS 的最后一块
2. 修 `uPostponeDlg.pas` 和 `uSpreadPrioritiesDlg.pas`（有真实算法了）
3. 把 `smworkload` 接进界面（`uWorkload.pas` 有 38 个空事件）
4. 把 `smtopic` / `smitem` 接进 `smelwindlearn.pas` 替换 FSRS 调用
5. `RepetitionHistory` 的 `+24` / `+27` 争议

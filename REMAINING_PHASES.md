# SuperMemo 19 复刻：按三层标准重排剩余阶段

日期：2026-12-01　基线 `4f4c0a4`
当前：空事件 1284 / 起点 1998（已接 714）；90 窗体里 68 个达标

---

## 零、先按标准定「哪些不做」

用户给的标准把 SuperMemo 拆三层，**第一层换 FSRS**：

| 层 | 内容 | 采用 | 我们要做什么 |
|---|---|---|---|
| **第一层 记忆算法** | Item 复习间隔、S/D/R、个性化参数优化 | **FSRS** | **不逆向、不追** |
| **第二层 阅读调度** | Topic 间隔、完成退役、Priority、Ordinal、混合队列 | SM 原版规则 | **要逆向、要做** |
| **第三层 学习管理** | Auto-postpone、Workload、Remember/Schedule/Queue、Extract/Cloze | 原版语义，适配 FSRS | 部分要做 |
| 独立 | 知识树、来源导航、阅读点 | 独立实现 | 要保证不依赖记忆算法 |

### 因此**明确不做**的（之前我列错了）

| 之前列的 | 为什么不做了 |
|---|---|
| ALG-1 SM-16 / SM-17 双轨定论 | 第一层内部事务，FSRS 替代后无意义 |
| ALG-2 干净的 interval 实测 | 同上（那是 Item 间隔） |
| ALG-3 interval 公式（`ceil(old×AF)` vs `S×SInc×kFI`） | 同上 |
| ALG-4 R/S/D 量化映射、`alg17` 矩阵索引 | 同上 |
| ALG-5 lapse 路径 / `FirstInterval.dat` 第三维 36 | 同上 |
| ALG-10 R/S 显示改真实值 | 同上（S/R 由 FSRS 提供） |

**第一层的现状**：`smsched` / `smrealfactor` / `smitem` 已有一套可用的 Item 调度
（SM 的 AF 公式，实测 1e-12）。**够用了，不再深挖。**

**唯一保留的第一层小项**：`F(2)`（Fail）未实测 + 随机扰动分布未解。
这两条影响「Item 间隔长得像不像原版」，**成本很低（一次实验），顺手补齐**，不深挖矩阵。

---

## 一、第二层：阅读调度（核心要做的一块）

### L2-1　Topic 阅读间隔规则 ← **完全空白，最大缺口**

已知：
- Topic interval 语义 = 「几天后再读」，整数天
- 下次 = 上次阅读日 + interval
- interval = 0 表示未排程（新建 / Done 之后）
- 阅读点（scroll / cfi / fraction）**不影响** interval

**完全不知道**：Topic 重复后 interval 到底怎么长？

现在代码里是占位推断（`interval + 1` 之类），不是原版规则。

**要做**：
1. 干净副本 + 原版，对 Topic 连续做 N 次「Next repetition」
2. 每次记录 `(reps, interval)` → 拟合增长规则
3. 同时测：有没有上限（原版 Topic 最大 interval）、有没有下限

**产出**：`smtopic.pas` 的 `Repeat` 规则换成实测值。
**轮次**：1（需要开原版 GUI）

### L2-2　Ordinal 机制

已知：新建元素 ordinal 从 **10001** 起（10001 / 10002 / 10003…），后建的在前。
**不知道**：Ordinal 到底影响什么？只影响同一优先级内的排序，还是参与调度？

原版有两个独立轴：
- **Priority**：重排 `priority.sub` 的 4 字节 id 数组
- **Ordinal**：改 `+103..+108` 的 6 字节

**要做**：
1. 测 Ordinal 对学习顺序的影响
2. 测 `Spread ordinals` / `Blend ordinals` 的实际算法（原版 Hint 有线索）

**轮次**：1

### L2-3　Priority 完整机制收尾

已知：**没有计算公式**，`priority.sub` 是权威有序表；Percent 只是位置到 0..100 的线性映射。

**已经做了**：`smpriority.pas` 有读/Spread/Increase/AutoPostpone；`uSpreadPrioritiesDlg` 已修成真 Spread。

**还剩**：
- 新元素入队位置到底是 Position 1 还是 2（原版实测过，但没定论）
- `Adjust`（按百分比系数）的实现
- `Decrease` 的实现

**轮次**：0.5（可以和其他合并）

### L2-4　Topic / Item 混合队列收尾

已知：`Outstanding.sub = Items ++ Topics`（重建时简单拼接）；
真正的混合在 Auto-sort：按 Topic Proportion（默认 5%）贪心交错，Item 优先。

**已经做了**：`smworkload.pas` 的 `BuildTodayQueue`；`uWorkload` 的 Queue 页。

**还剩**：
- Topic Proportion 做成可配置（现在硬编码 5%）
- `Item Sorting = 8` / `Topic Sorting = 12` 的随机化百分比语义

**轮次**：0.5

### L2-5　阅读点 / 知识树 / 来源导航（独立于记忆算法）

**现状**：
- 阅读点：`compon.dat` 参数块 `+23..+38` 已解（Start / Length / Component / Scaled / ScrollTop），`sm_readpoint.py` 和 `smcompon.pas` 都能读写
- 知识树：`contents.dat` 的父子指针 + `+21` 子孙数 + `+25` 直接子数，`smnav.pas` 完整
- 来源导航：候选是 `references` 机制，**没解**

**要做**：
- `references`（引用/来源）的存储格式 —— 这是唯一未解的独立子系统
- 如果解不出来，来源导航就用「标题 + ordinal」这种弱关联，并注明

**轮次**：1~2（`references` 可能需要反汇编）

---

## 二、第三层：学习管理

### L3-1　Remember / Schedule / Queue 的字段级差异

**现状**：只有 DFM 证据（原版菜单项的名字与快捷键）：
```
Learning 菜单  Remember (Ctrl+M) / Reschedule (Ctrl+J)
Reading 菜单   Remember extract (Alt+X) / Schedule extract (Shift+Alt+X) /
               Queue extract（无快捷键，只进 pending）
```

**没做**：三个命令各自的**逐字节 diff**（对同一个元素分别执行，看改了什么字段）。

**要做**：三份完全相同的副本，各执行一个命令，diff。
**轮次**：1

### L3-2　Auto-postpone 完善

已知（逐字节验证）：
```
触发：每学习日最多一次
公式：interval × (1 + delay%)，夹到 [min interval, max interval]
只改 +16 和 +34；priority.sub / RepetitionHistory 不动
postpone.ini 22 个键全部解出
```

**已经做了**：`smpriority.AutoPostpone` + `uPostponeDlg`（从「加天数」改成「乘百分比」）

**还剩**：
- `skip postpone 次数`（已推迟 N 次后跳过）—— 需要 `TRepHistRecord` 的 Postpones 字段偏移
- `Priority` / `Priority limit`（跳过最前 N 个）—— 需要确认队列前 N 个的取法
- `Dilute`（Include non-outstanding）的实际行为

**轮次**：1

### L3-3　Workload 完善

已知：`workload.dat` 8 字节/天、`burden = Σ(1/interval)` ×1000、与 stats 逐值吻合。

**已经做了**：`smworkload.pas` + `uWorkload.pas`（36 事件清零，日历窗口能显示）

**还剩**：
- `time.tim` 的绝对纪元（只影响耗时统计）
- `time.dat` 的单位
- 72 字节默认长度（9 天）的来源

**轮次**：0.5（低优先）

### L3-4　Extract / Cloze 核心逻辑

**现状**：`smextract.pas` / `smcloze.pas` 已实现，UI 已接。
**还剩**：原版的 Extract 有几种变体（Extract / Extract to subset / Extract as topic），要确认差异。

**轮次**：0.5

---

## 三、界面

### U-1　界面中文化（优先，收益最高）

68 个已达标的窗体全是英文。做 `smlang.pas` + `lang/zh-CN.ini`，
运行时替换 `TMenuItem.Caption` / `TLabel.Caption` / 对话框标题。

**轮次**：1~2

### U-2　剩余菜单接线（按窗口）

| 窗体 | 剩余 | 轮次 |
|---|---|---|
| `uSMMain` | 213 → 110 | 1 |
| `uElWind` | 159 → 60 | 1~2 |
| `uContents` | 112 → 50 | 1（并行） |
| `uBrowser` | 72 → 30 | 1（并行） |
| `uRegistryForm` | 72 → 30 | 1（并行） |
| B 档中等窗口 13 个 | 334 → 150 | 2~3 |
| C 档小对话框 70 个 | 245 → 50 | 1~2 |

### U-3　工程质量

性能（大集合 10000+ 元素）/ 错误处理（很多地方直接 `raise`）/ 稳定性回归
**轮次**：1~2

---

## 四、总表

| 层 | 阶段 | 内容 | 轮次 |
|---|---|---|---|
| **L2** | L2-1 | **Topic 阅读间隔规则（完全空白）** | 1 |
| L2 | L2-2 | Ordinal 机制 | 1 |
| L2 | L2-3 | Priority 收尾（新元素位置 / Adjust / Decrease） | 0.5 |
| L2 | L2-4 | 混合队列收尾（Topic Proportion 可配置） | 0.5 |
| L2 | L2-5 | 来源导航 `references` 格式（可能反汇编） | 1~2 |
| **L3** | L3-1 | Remember / Schedule / Queue 逐字节 diff | 1 |
| L3 | L3-2 | Auto-postpone 完善（skip 条件） | 1 |
| L3 | L3-3 | Workload 完善（time.tim 纪元） | 0.5 |
| L3 | L3-4 | Extract / Cloze 变体确认 | 0.5 |
| L1 | 小项 | `F(2)` 实测 + 随机扰动分布 | 0.5 |
| **界面** | U-1 | **界面中文化** | 1~2 |
| 界面 | U-2 | 剩余菜单（1204 → 约 480） | 7~9 |
| 界面 | U-3 | 工程质量 | 1~2 |

**算法侧（L2+L3）合计 6.5~8.5 轮**
**界面侧合计 9~13 轮**
**总计约 16~21 轮**

---

## 五、完成度（按标准重新算）

| 维度 | 完成度 | 说明 |
|---|---|---|
| **第一层 记忆算法** | **100%** | 标准说用 FSRS；我们的 AF 公式实测 1e-12，够用 |
| **第二层 阅读调度** | **≈55%** | Topic 间隔规则空白（-25）、Ordinal 未解（-10）、`references` 未解（-10） |
| **第三层 学习管理** | **≈80%** | Auto-postpone 主体完成，skip 条件未做；Workload 主体完成 |
| 数据格式 | 99% | 只剩 `+109` / `+114..117` |
| 界面 | 76% | 68/90 窗体 |
| 工程质量 | 15% | 中文化 / 性能 / 错误处理 |

**按层加权，整体约 72%。**

---

## 六、建议顺序

```
1.  L2-1  Topic 阅读间隔规则        ← 第二层最大的洞，且需要开原版实验，趁环境还在
2.  U-1   界面中文化                ← 用户直接感知，且后面接菜单不会返工
3.  L2-2  Ordinal 机制              ← 和 L2-1 一起做，同一批实验
4.  L3-1  Remember/Schedule/Queue   ← 同一批实验
5.  U-2   剩余菜单（分批）
6.  L2-3~5 + L3-2~4 收尾
7.  U-3  工程质量
```

**理由**：L2-1 / L2-2 / L3-1 都需要开原版 GUI 做行为实验，
这三条凑成一批做效率最高（一次拿锁、一次准备副本）。
之后全是不需要原版的纯实现工作。

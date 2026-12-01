# 第七轮计划：逆向真正的学习调度引擎

日期：2026-12-01
背景：界面已复刻到 70%，但**调度用的是 FSRS 替代品**（`smfsrs.pas` + `smsched.pas`）。
      这一轮开始攻原版真正的学习机制。

---

## 7 个方向 → 4 个 agent

| 方向 | 负责 | 关键问题 |
|---|---|---|
| ① Topic 阅读材料调度 | **agent-13** | Topic 的 interval 怎么算？为什么可以 =0？ |
| ⑦ 阅读点与渐进阅读状态 | **agent-13** | ReadPointStart 怎么影响下次调度？ |
| ⑥ Item 记忆调度 | **agent-14** | 评分 → 新 interval / 新 AF 的公式 |
| ⑤ Remember / Schedule / Queue | **agent-14** | 三个命令各自改哪些字段 |
| ③ 优先级计算与排序规则 | **agent-15** | `priority.sub` 的排序依据是什么 |
| ④ Auto-postpone | **agent-15** | 触发条件 + 选择规则 + 改哪个字段 |
| ② Topic/Item 混合学习队列 | **agent-16** | 怎么混、按什么筛、什么时候重建 |
| ⑥ 学习负载预测与控制 | **agent-16** | `workload.dat` 格式 + 预测公式 |

---

## 已有的关键数据（全部实测）

### 元素记录 `+28` AF / `+34` interval

```
AF 默认：Topic/Concept = 1.2，新建 Item = 3.92
编码：Real48 但指数在前
  1.2  = 81 9A 99 99 99 19
  3.92 = 82 14 AE 47 E1 7A
```

### 优先级队列 `priority.sub`

```
int32 数组，元素 id = 槽位号，index 0 = 队首 = 最高优先级
Position = index + 1，Percent = 100*index/(n-1)
EXTEST = [8,9,10,11,7,6,5,3,4,2,1]（11 个活元素，44 字节）
不是自动维护的派生文件，只在原版保存时重写
```

### 待复习队列

```
OutstandingTopics.sub  EXTEST = [9,10,7,6,5,3,2]（7 个）
OutstandingItems.sub   EXTEST = [8,11,4]（3 个）
两者都是 priority.sub 的保序子集
```

### 算法矩阵 `alg17/`（每个集合一份）

```
StabilityIncrease.dat        74088 = 9261 × 8     21×21×21 doubles
StabilityIncreaseCases.dat   37044 = 9261 × 4     21×21×21 int32
Recall.dat                   37044 = 9261 × 4
RecallCases.dat              37044 = 9261 × 4
FirstInterval.dat           127008 = ?  ← 重点未知
ForgettingCurve.dat            288 = 36 × 8
DifficultyDistribution.dat      80 = 10 × 8
SleepRecall.dat               5000
SleepRecallCases.dat          2500
索引公式：R*441 + S*21 + D
```

### 负载与统计

```
info/workload.dat    72 字节（18 个 int32? 9 个 double?） 格式未知
stats/*.dat          按天 i32 数组，4 字节/天
  retention 90000 = 0.9（×100000）
  burden 6333、itemburden 1667（×1000）
  time.tim 12 字节/条（3 × i32）
```

### Auto-postpone 配置

```
postpone.ini（集合根目录，569 字节）
  [Branches] [1 Settings] [#1: Last postpone]
  Skip items=1
  Item skip interval=500
  Item skip FI=6
  Topic skip AF=1010
  Item skip postpone=50
```

### 阅读点（已解，但没搞清与调度的关系）

```
compon.dat 组件组参数块
  +23 u8   Scaled
  +24 i32  ReadPointStart     正文纯文本字符偏移
  +28 u16  ReadPointLength
  +30 u8   ReadPointComponent 0 = 没有阅读点
  +35 i32  ReadPointScrollTop
```

---

## 方法：行为实验，不反汇编

之前评估过：Ghidra 要 4 小时 setup，边际收益低。

**统一做法**：

```powershell
# 1. 复制到 ASCII 路径
Copy-Item C:\supermemo\systems\EXTEST C:\sm19learn\<N> -Recurse
Copy-Item C:\supermemo\systems\EXTEST.Kno C:\sm19learn\<N>.Kno

# 2. 拿锁（4 个 agent 共用原版 GUI）
& tools\gui_lock.ps1 -Action acquire -Owner agent-x -Purpose "..."
try {
    # 用原版操作，截图
} finally {
    & tools\gui_lock.ps1 -Action release -Owner agent-x
}

# 3. 关闭后逐字节 diff
```

---

## 安全约束（重要）

### 上一轮出过一次事故

某个 agent 用 `shot_orig.ps1` 时，原版**忽略了传入的集合路径**，打开了默认集合
`C:\supermemo\systems\EXTEST` 并改写了它的 collection.ini / stats / Outstanding。

**已修**（提交 `04541e1`）：`shot_orig.ps1` 现在有三道路障
1. 目录必须存在
2. 解析成绝对路径后不能落在 `C:\supermemo\systems` 下
3. 启动后检查元素窗口标题，不匹配立刻 `Kill()`

**所有 agent 必须**：
- 只用副本（ASCII 路径）
- 走 `shot_orig.ps1` 或 `gui_lock.ps1`
- **绝不手写** `Start-Process 'C:\supermemo\sm19.exe' <路径>`

---

## 交付物

| Agent | 报告 | Pascal 实现（如果解出来） |
|---|---|---|
| agent-13 | `TOPIC_SCHEDULING_REPORT.md` | `units/smtopic.pas` |
| agent-14 | `ITEM_SCHEDULING_REPORT.md` | `units/smitem.pas` |
| agent-15 | `PRIORITY_POSTPONE_REPORT.md` | `units/smpriority.pas` |
| agent-16 | `WORKLOAD_QUEUE_REPORT.md` | `units/smworkload.pas` |

**每条结论必须有证据**：哪次实验、哪个 diff、哪张截图。
**没解出来的要明说**，不要臆造公式。

---

## 为什么这一轮很重要

现在的状态：

```
数据格式     98%  ✅
界面         70%  ✅
调度算法      0%  ❌  ← 用的是 FSRS 替代品
```

**FSRS 能用，但不是原版。** 这一轮如果成功，复刻版就能：
- 用原版算法算 interval
- 正确处理 Topic（阅读材料）vs Item（记忆卡片）
- 复现原版的负载控制和自动推迟

**这是「复刻」和「能用的替代品」之间的分界线。**

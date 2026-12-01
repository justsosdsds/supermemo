# SuperMemo 19 Topic（阅读材料）调度机制逆向报告

日期：2026-12-01
范围：Topic 的 `interval` 语义、阅读点与调度的关系、毕业机制、评分
方法：**只读分析 + 原版 `C:\supermemo\sm19.exe` 在一次性副本上的行为实验**
（副本全部在 `C:\sm19learn\*`；没有写 `C:\supermemo\systems\*`；没有改 `sm19src/units/`；
没有 git commit；没有关用户的 sm19 进程）

> 结论先行：任务书里的两个字段定义是**错的**。
> `+14/i32 = reps<<16` 不成立，`+34 = interval` 也不成立。
> 真正的 **reps 在 `+12`（u16）**，真正的 **interval 在 `+16`（u16，天）**，
> `+34` 是**上一次重复的间隔倍率 new/old**。这一条纠正会直接影响
> `smsched` / `smfsrs` / `smtopic` 三处的读字段方式。

---

## 0. 结论速览

| 问题 | 结论 | 置信度 | 证据 |
|---|---|---|---|
| Topic 的 interval 是什么 | `ElementInfo +16` u16 = 距下次阅读的**天数**。`Next = 上次复习日期 + interval`（上次复习日期取 `RepetitionHistory`） | 高 | F1：把 `+16` 从 1 改成 5，状态栏立刻 `5 days` / `Nov 27`；F2：`+16=10` 时当天不再到期 |
| `+34` 是什么 | **不是 interval**，是上一次重复的**间隔倍率** `newInterval/oldInterval`（Real48，与 AF 同编码）。1→2 时 =2；5→6 时 =1.2；4→7 时 =1.75；7→10 时 =10/7 | 高 | E1（`+34` 改 7 后状态栏仍 `1 day`）；F1/G1/G2/G3/G4/H5 的 `+34` 与 `new/old` 全部逐位吻合 |
| `+14/i32` 是什么 | 高 16 位（`+16`）是 interval；低 16 位实测恒 0。**reps 不在 +14** | 高 | 全部 113 条元素扫描 + 20 次重复实验 |
| reps 在哪 | `ElementInfo +12` u16。状态栏 "N rep" 读它；每次 Next/Execute repetition +1；Done 后清 0 | 高 | A1/E*/F*/G*/H* 元素字节 + 状态栏 |
| 间隔怎么涨 | `new ≈ old × AF` 后**向上取整到天**，再叠加一个 **0~2 天的随机扰动**（同一输入重复跑结果会不同）。AF 每次重复也被微调（1.1815 → 1.194~1.218） | 中高 | 20 次实验的 new/old 表；F6 vs H1/H2、E4 vs H4、G3 vs H5 三次复跑结果不同 |
| 阅读点影响调度吗 | **没有可复现的影响**。9 个 read point 取值 + 3 次复跑证明先前的差异是间隔随机化，不是 read point | 中高 | 第 4 节表 |
| Topic 有评分吗 | UI 上**没有 5 档评分**（只有 Next repetition / Cancel / Done / Forget）。但每次重复会在 `RepetitionHistory +27` 记 **grade=5**（Bright） | 高 | 截图 `A1_1_learn.png`、`D1_1_learn.png`；所有新历史记录 grade=5 |
| Topic 会毕业成 Item 吗 | **不会**。重复后只是离开 `OutstandingTopics.sub`、priority 位置变差（5→7/8）；`Done`（Ctrl+Shift+Enter）才是"退役"：清空 reps/interval/阅读点 + 删除子元素正文 + 弹 "Ignore this element in learning?" | 高 | E6/I1 全套 diff + `I1_dlg0.png`/`I1_dlg1.png` |
| 为什么有的 interval=0 | 0 = 未排程标记（新建 / Done 后）。E1/E8 证明调度不读 `+34`；`+16=0` 的元素在状态栏显示 `0 days`，下次复习=上次复习当天，仍可被 Learn 选中并重新排程 | 中高 | E8（`+34=0` 仍正常重复得 2）；I1（Done 写 0） |

---

## 1. 环境与方法

### 1.1 实验台

| 组件 | 路径 |
|---|---|
| 原版 | `C:\supermemo\sm19.exe`（每次只启动自己的一份，结束只关自己的 pid） |
| 副本 | `C:\sm19learn\<实验名>`（从 `C:\supermemo\systems\EXTEST` 复制） |
| GUI 锁 | `sm19src\tools\gui_lock.ps1`（每批实验抢一次锁，批内串行） |
| 驱动 | `work/topic_sched/gui.py`：ctypes + `PostMessage` 点击/按键 + `PrintWindow` 截图（后台发键，不抢前台） |
| 打补丁 | `work/topic_sched/patch.py`（只改副本的 ElementInfo/compon/RepetitionHistory） |
| 快照与 diff | `work/topic_sched/exp.py`：跑前/跑后全集合哈希 + 字段级 diff + 新历史记录 |
| 只读 dump | `work/topic_sched/dump_topic.py`、`dump_hist.py` |

### 1.2 固定靶子

`EXTEST` slot 7（Topic，"AAA first paragraph / BBB second paragraph / CCC third paragraph / supermemo"）：

```
+12 reps      = 1
+16 interval  = 1
+28 AF        = 1.181475
+34 ratio     = 1.0
+40 hist idx  = 9   -> RepetitionHistory 第 9 行：2026-11-22 13:08:47, grade 1, +8 actual=0
正文           = 74 字节 / 71 个可读字符（CRLF 算 1）
阅读点         = start=70 len=1 comp=1（98.6%）
OutstandingTopics = 在（priority 5/11）
```

所有实验都在 `Learning` 模式里点大按钮 **"Next repetition"**；`Enter` 在无选区时不触发
（见第 6 节）。为排除队列顺序干扰，每份副本都把**其它元素的最后一条历史记录日期改成
"今天"**（`patch.park_by_history`），保证 Learn 第一张就是 slot 7——用显示标题
`...third paragraph (6)` 做守卫，标题不符就不点任何按钮。

### 1.3 一次实验的完整 diff 长什么样

`snap/A1_after.json` / `snap/A1_diff.json`（每次实验都有）。典型一次重复只改这些：

```
info/ElementInfo.dat        slot7: +12 +1, +16=新间隔, +34=倍率, +20=now, +40=新历史行号
info/RepetitionHistory.dat  +39 字节：elem=7, rep=旧+1, when=now, +8=实际间隔天数, grade=5, +38=0xFF(Topic)
info/OutstandingTopics.sub  去掉 slot7
info/priority.sub           slot7 位置变差（5 -> 7/8）
info/history.sub            slot7 挪到最前（这是"浏览历史"，不是评分）
stats/*                     当天统计格 +1 天
```

---

## 2. 字段表的更正（本轮最重要的结论）

### 2.1 `+16` 才是 interval，`+34` 是倍率

**实验 E1**：把 slot 7 的 `+34` 从 1.0 写成 **7.0**（`patch_interval34`），打开副本：

* 状态栏仍然显示 `1 day` / `next = Nov 23, 2026`（截图 `shots/E1_0_open.png`）；
* 点 Next repetition 后新间隔 = **2**，`+34` = 2.0。

→ `+34` 不参与"下次复习日期"的计算。

**实验 F1**：把 `+16` 从 1 写成 **5**（`patch_interval16`），`+34` 保持 1.0：

* 状态栏立刻变成 `5 days` / `next = Nov 27, 2026`（截图 `shots/F1_0_open.png`）；
* 点 Next repetition 后 `+16` = **6**，`+34` = **1.2**。

→ `+16` 是 interval；`+34` = 6/5 = **1.2**。

**实验 F2**：把 `+16` 写成 **10**（`+34` 仍 1.0）：Learn **不再把 slot 7 排进队列**
（下一张是 Item，标题守卫生效、没点任何按钮）。

→ 到期判断用 `+16`（上次复习 + 10 = Dec 2 > Dec 1），不是 `+34`。

### 2.2 `+34` = new/old 的逐位证据

| 实验 | 预置 `+16` | 重复后 `+16` | 重复后 `+34` | `new/old` |
|---|---|---|---|---|
| A1 | 1 | 2 | 2.000000 | 2 |
| F1 | 5 | 6 | **1.200000** | 6/5 = 1.2 |
| G1 | 2 | 3 | **1.500000** | 3/2 = 1.5 |
| G2 | 3 | 4 | **1.333333** | 4/3 = 1.3333 |
| G3 | 4 | 7 | **1.750000** | 7/4 = 1.75 |
| G4 | 7 | 10 | **1.428571** | 10/7 = 1.4286 |
| H5 | 4 | 6 | **1.500000** | 6/4 = 1.5 |
| E4 | 1 | 4 | 4.000000 | 4/1 = 4 |

`+34` 的 Real48 字节（例）：F1 = `81 9a 99 99 99 19`（1.2）、G2 = `81 aa aa aa aa 2a`
（1.3333）、G4 = `81 b6 db 6d b6 36`（1.428571）。它与 AF 共用 `sm_afactor` 那套
"指数在前"的编码。

### 2.3 reps 在 `+12`

`+12` 是 u16；状态栏 "N rep" 读它。

* A1：`+12` 1→2，状态栏从 `1 rep` 变 `2 reps`；
* I1（Done）：`+12` 1→0；
* 所有 Next/Execute 实验 `+12` 只 +1（`+16` 的增量会被误认成 reps，这正是旧结论
  "reps<<16" 的来源——`+14..+17` 作为 i32 时高字就是 `+16`，那是 interval 的整数镜像）。

### 2.4 `+40` 是"最后一条复习记录的行号"，不是元素 ID

`+40` u32 = `RepetitionHistory.dat` 里该元素最后一条记录的 **1-based 行号**：

```
EXTEST slot 2..11  +40 = 4,5,6,7,8,9,10,11,12,13
             历史文件第 4..13 行的 elem 正好是 slot 2..11
A1 做一次重复后：slot7 +40 = 9 -> 16（新记录是第 16 行）
```

这解释了为什么状态栏的 "Last" 来自历史文件：原版就是拿 `+40` 去历史文件取那一行。
**`+20`（double）在重复时被写成"现在"，但它不是显示/调度的来源**：实验 A1 里把
其它元素的 `+20` 批量改成 11-30，slot 7 打开后状态栏仍显示历史记录里的 11-22
（`shots/A1_0_open.png`）。

### 2.5 其它字段

| 偏移 | 本轮结论 |
|---|---|
| `+10` u16 | 类型标记：`0x0051`=Topic，`0x0070`=Item（i32 读出来就是 0x00010051/0x00010070） |
| `+14` u16 | 恒 0（未解） |
| `+18` u16 | 每次重复 1→10，**语义未定**（候选：本次学习会话开始时的 outstanding 元素数，10=3 Item+7 Topic；未做变量实验） |
| `+48` i32 | Forgetting index（沿用已有结论，本轮未动） |
| `+103` 6B | ordinal（沿用已有结论） |
| 历史记录 `+8` u16 | 距上一次复习的**实际天数**（A1/E1/... 都是 9；首次记录为 0） |
| 历史记录 `+25..26` | `0xFFFF` 标记 |
| 历史记录 `+27` i32 | grade；Topic 恒 5 |
| 历史记录 `+38` | `0xFF`=Topic，`0x63`=Item（Item 记录的最后字节是 0x63） |
| 历史记录 `+33/+34` | `Done` 时 `+33` 由 0 变 2（其余重复为 0）；`+34`=9（未解） |

---

## 3. Topic 的 interval 怎么算（已解部分）

### 3.1 调度量

```
Interval      = ElementInfo +16                    （整数天）
LastReview    = RepetitionHistory[+40 指向的那一行].When
NextReview    = LastReview + Interval              （原版状态栏与到期判断都按这个）
Reps          = ElementInfo +12                    （状态栏 "N rep"）
AF            = ElementInfo +28                    （Real48）
LastRatio     = ElementInfo +34                    （Real48，上次的 new/old）
```

### 3.2 增长公式（无阅读点）

`new ≈ ceil(old × AF)`，再叠加一点随机扰动。实测（AF=1.181475，全部无/0 阅读点）：

| 预置 old | 观测 new | ceil(old×AF) | 扰动 |
|---|---|---|---|
| 1 | 2 | 2 | 0（多次复现） |
| 2 | 3 | 3 | 0（G1/G5 两次一致） |
| 3 | 4 | 4 | 0 |
| 4 | 7 / 6 | 5 | +2 / +1（G3 vs H5，**同一输入两种结果**） |
| 5 | 6 | 6 | 0 |
| 7 | 10 | 9 | +1 |

**扰动是真的随机**，不是我没控制变量：

| 配置 | 第 1 次 | 第 2 次 | 第 3 次 |
|---|---|---|---|
| old=1, rp=45 | 3（F6） | 2（H1） | 2（H2） |
| old=1, rp=35 | 4（E4） | 2（H4） | — |
| old=4, 无 rp | 7（G3） | 6（H5） | — |

复跑时 `AF` 的新值也跟着变（1.194177 / 1.197064 / 1.19939 / ...）。结论：
**原版对 Topic 的间隔增长做随机化**（SM18 起就有的 "randomized intervals" 思路），
`+34` 忠实记录这一次实际用掉的倍率。随机化算法本身（分布、种子）没有解出来。

> 文档旁证：SuperMemo 帮助写的是 "topics are presented in always increasing intervals.
> Each new interval equals the old interval multiplied by A-Factor"
> （[Items, topics, concepts, and tasks](https://help18.supermemo.org/index.php?diff=prev&oldid=3708&title=Items,_topics,_concepts,_and_tasks)），
> 与 `ceil(old×AF)+扰动` 一致。

### 3.3 为什么 interval 会等于 0

三种来源，我们都观测到了：

1. **新建/从未排程**：`+12=0, +16=0`。0 是合法的"未排程"值；真正首次重复怎么起步
   本轮没有干净样本（会走到 0×AF 的边界）。能确定的是 E8 证明 `+34=0` 不影响结果
   （仍得 2），F2 证明 `+16=10` 时当天不再到期。
2. **`Done` 退役**（E6/I1）：`+12=0, +16=0, +34=0`，同时清阅读点。
3. **脚本复制模板**：仓库里很多元素是 `smwrite.new_element_record` 从模板整条复制，
   `+16/+34` 跟着模板走，所以会出现 `interval=6 / reps=1` 这种不自洽组合——
   这不是原版行为，是本仓库写入层的历史遗留，报告里不要拿它当算法证据。

> 补充：`+12` 与 `+16` 在 EXTEST 里数值常常相同（1/1、3/3、4/4、6/6），这是
> "脚本从同一模板整条复制"造成的，不是字段耦合。F1 的屏幕是拆开它们的决定性证据：
> 预置 `+16=5`（`+12` 仍 1）后状态栏同时显示 **"5 days"** 和 **"1 rep"**。

---

## 4. 阅读点如何影响 Topic 调度

### 4.1 结论：没有可复现的影响

把 slot 7 的 `+16` 固定为 1，扫描 9 个 read point 取值（`comp=1, len=1`）：

| start | 占正文 71 字符 | 新 interval | 新 AF |
|---|---|---|---|
| 无阅读点 | — | 2 | 1.201649 |
| 0 | 0% | 2 | 1.201649 |
| 5 | 7% | 2 | 1.201649 |
| 10 | 14% | 2 | 1.201649 |
| 20 | 28% | 2 | 1.201649 |
| 35 | 49% | **4**（E4） / **2**（H4 复跑） | 1.217575 / 1.201649 |
| 45 | 63% | **3**（F6） / **2**（H1） / **2**（H2） | 1.210054 / 1.201649 / 1.201649 |
| 60 | 85% | 2 | 1.201649 |
| 70 | 99% | 2 | 1.201649 |
| 71 | 100% | **3**（E3） | 1.210054 |

* 非单调：49% 和 63% 反而可能更大，99% 与 100% 又不一致；
* **同一配置复跑结果不同**（F6→H1/H2、E4→H4）；
* G5（`+16=2`, rp=45）与 G1（`+16=2`, 无 rp）结果完全相同（3 / 1.5 / 1.197064）。

→ 先前"读到 100% 和 10% 差多少"的差异，能被"间隔随机化"完整解释；没有任何一组
read point 参数能让结果稳定复现。**不要把 ReadPoint 编进调度公式。**

### 4.2 阅读点在 Topic 生命周期里的真实作用

| 行为 | 阅读点变化 | 证据 |
|---|---|---|
| 打开集合 | 恢复光标/滚动到 read point | 沿用 `READING_POSITION_RE.md`；本轮 E/F/G 副本打开后光标都在 patch 的位置 |
| 执行一次重复（Next / Execute） | **不移动、不清除**；原值原样保留 | E2/E3/E4/E5 运行后 `compon.dat` 的 read point 字节不变 |
| `Done` | 清成 (0,0,comp=0) | I1/E6 |
| 记录 grade | 无影响（永远 5） | 9 组 read point 实验的新历史记录全部 grade=5 |
| reps 增加 | 与其无关；只有"执行重复"才 +1 | B3（Cancel）什么都不变；E5（0%）也 +1 |

### 4.3 `ReadPointComponent` 有值和 0 的区别

* `comp=0` = "没有阅读点"：打开时没有光标，`ReadFraction` 记 0；
* `comp=1` + `start=0` = "阅读点在开头"：打开时光标在最前，`ReadFraction=0`；
* 两者在调度上**没有区别**（都得到 new=2），区别只在显示/跳转。

---

## 5. 毕业机制

### 5.1 一次普通重复不会毕业

所有 Next/Execute 实验（A1/E*/F*/G*/H*/I2）之后：

* 元素仍然是 Topic（`+0=0`，title/正文不变）；
* 只是从 `OutstandingTopics.sub` 消失（到期日推到未来）；
* `priority.sub` 里的位置变差（slot7 从第 5 位 → 第 7/8 位；Done 时直接到最后一位），即"读完一份就降低优先级"；
* 不会被转成 Item，也不会生成子元素。

### 5.2 `Done`（Ctrl+Shift+Enter / LearnBar 的 Done）才是退役

E6 与 I1 两次完整复现。按下后原版连问两个问题（截图 `shots/I1_dlg0.png`、
`shots/I1_dlg1.png`）：

```
Question: Do you want to remove all element contents from the collection?
          [Yes] [No] [Copy] [Cancel]
Question: Ignore this element in learning?
          Topic #7: AAA first paragraph BBB second paragraph CCC third paragraph (6)
          [Yes] [No] [Copy] [Cancel]
```

两个都回答 Yes 之后（diff 见 `snap/I1_diff.json`）：

```
ElementInfo slot7:  +12 reps 1->0, +16 interval 1->0, +34 1->0, +18 1->10
                    +20/+28 不变（AF 仍是 1.181475）；+40 9->16 指向新历史行
compon.dat:         slot7 的阅读点被清 0
RepetitionHistory:  追加一条 rep=2, grade=5, +33=2 的记录（Done 也算一次"重复"）
priority.sub:       slot7 掉到最后
OutstandingTopics:  去掉 slot7
elements/8.htm 删除；Text.mem/.ptr/.rtx 被改写；emptyslots.dat 增加槽位
slot 8..11（slot7 的四个子元素）的组件组被清空 —— 对应第一个问题的
"remove all element contents"：它清的是当前元素的**后代**的正文，不是元素 7 自己
```

所以 Topic 的"毕业"= **清空后代正文 + 把当前元素从学习过程里 Ignore（reps/interval
归零）**，元素本身仍留在集合里（空壳 Topic），不会变成 Item。

### 5.3 其它"退役"入口（DFM 里能看到的，未逐一实验）

* `ElementMenu / Schedule` 的 **Dismiss**（"Remove the element from the learning process"）
* **Forget**（"Remove the currently displayed element from the learning process"）
* `Del` 菜单的 **Done!**（"Delete the element from the learning process without affecting
  its descendants"）——与我们实测的 Ctrl+Shift+Enter 同一条命令

---

## 6. Topic 的评分

### 6.1 UI：Topic 没有 5 档评分

* Topic 学习态（`shots/A1_1_learn.png`）：大按钮 = **"Next repetition"**，
  旁边 = **"Cancel"**，工具栏 = Stop / Extract / Cloze / 优先级 / 间隔 / reps / Next / Done。
  **没有 Bright/Good/Pass/Fail/Bad**。
* Item 学习态（`shots/D1_1_learn.png`）：大按钮 = **"Show answer"**，
  揭答案后才出现 5 档评分（DFM 里 `GradePanel` + `Great/Good/Pass/Fail/Bad`）。
* 状态栏：Topic 只显示 `优先级% (位置) | N days | N rep | 下次日期`；
  Item 另外多出 `R%`（可提取率）和 `N days`（稳定性）两个标签。

### 6.2 但磁盘上每次都写 grade=5

所有 Topic 重复（Next / Execute）与 Done 的新 `RepetitionHistory` 记录：

```
elem=slot, rep=旧+1, when=now, +8=实际间隔天数, +22/+24 未解, +27=5, +38=0xFF(Topic)
```

即：**Topic 的"评分"是固定的 5（Bright）**，与阅读点、间隔、是否读完都无关。
`Cancel` 不写任何记录（B3 实验：ElementInfo/RepetitionHistory 完全不变）。

### 6.3 reps 会随"读完"增加吗

不会"随读完"增加。只有点了 Next/Execute 才 +1；把阅读点设到 100% 本身不改变
reps/interval（E3 重复前 reps 仍是 1）。反过来，Done 把 reps 清回 0。

---

## 7. 队列与学习顺序（顺带解出的）

| 文件 | 本轮发现 |
|---|---|
| `OutstandingTopics.sub` / `OutstandingItems.sub` / `Outstanding.sub` | 原版在启动时会**重建**：手工把三个文件改成只含 slot7 后打开，原版仍恢复出原来的 6 个 Topic + 3 个 Item（B3 的 after）。所以这三个文件是**派生清单**，不能当输入用 |
| `priority.sub` | 真正的优先级顺序（i32 槽位数组，index 0 = 最高）。Topic 重复后自动降级（位置 5 -> 7/8；Done 后到最后） |
| `history.sub` | **浏览历史**（最近看过的元素，最新的在前），不是评分分布。只浏览不重复时 slot7 会到第 1 位（R1 的 after），做一次重复后它在第 2 位（A1 的 after：`[8,7,1,2,...]`，因为重复后原版把下一张 Item 显示出来了） |
| `repetitions.dat` | 每槽一个 i32，本轮未解。重复后 slot7 的值 2→12/13/14/…，看起来与"上次复习的日序号"有关，没有继续追 |
| 学习顺序 | 下次到期日最早的先学；同一天到期时按 priority 位置（推断：recon 未打补丁时第一张是 slot7，它的 next=Nov 23 与 slot2/5/6 相同，但 priority 位置 5 最好） |

---

## 8. 没解出来 / 明确排除的东西

| 项 | 状态 |
|---|---|
| 间隔随机化的算法（分布、随机种子） | **未解**。只确认"同一输入重复跑结果不同"，增量在 0~2 天，AF 微调 +1%~+3% |
| 间隔增长是否还有 `old+1` 的下界 | 未确定：old=1→2、2→3、3→4、5→6 都同时满足 `ceil(old*AF)` 与 `old+1`；old=4→6/7、7→10 只能由 `ceil+扰动` 解释，但 `old+1` 也解释不了 4→7 |
| `+18`（1→10） | 语义未定；候选是"会话开始时的 outstanding 数"，未做变量实验 |
| 历史记录 `+18..+24`（7 字节） | 未解。数值像 Real48（≈19.8~19.9），与 AF/间隔/正文长度都对不上 |
| `Done` 删除正文的精确范围 | 已确认它删**当前元素后代**的组件组；"所有后代还是只限空壳"没有做更深的分支实验 |
| Item 的调度 | 不在本报告范围（另有 agent 负责）；只确认 Item 学习态是 5 档评分、历史记录尾字节 0x63 |
| `+34` 在"首次重复"（old=0）时的值 | 未测到真正的首次重复（会触发除法 0 的情况，原版可能写 0 或 1）；E8 只是把 `+34` 写 0，`+16` 仍是 1 |

---

## 9. 交付的 Pascal 单元

新增 `F:\Projects\逆向\units\smtopic.pas`（**只新建**，没有改 `sm19src/units/` 任何文件，
没有加进 `sm19.lpi`）：

```pascal
function ReadTopicState(ACollection: TSMCollection; Slot: Integer;
  out State: TSMTopicState): Boolean;
```

读取并返回：

| 字段 | 来源 |
|---|---|
| `Reps` | `+12` u16 |
| `Interval` | `+16` u16 |
| `AF` | `+28` Real48（`smnumcodec.DecodeAF`） |
| `IntervalRatio` | `+34` Real48 |
| `ReadPointStart/Length/Component/ScrollTop` | `smcompon.ParseGroup` 的 `ReadPoint*` |
| `ReadFraction` | `ReadPointStart / TextDisplayLength(正文)`，0..1 |
| `BodyLength` | 正文可读字符数（去掉 `#2`、CRLF 算 1、UTF-8 按字符） |
| `HistoryIndex` | `+40` |
| `LastRepDate/LastRepGrade/LastRepActualDays` | `RepetitionHistory[+40]` 的 `+10 / +27 / +8` |
| `ForgettingIndex` | `+48` |
| `Outstanding` | slot 是否在 `OutstandingTopics.sub` |
| `PriorityPosition/PriorityTotal` | `priority.sub` 里的位置 |

**没有提供 `PredictAfterReading`**：任务书的要求是"没解出算法就只做读"。间隔增长
只能确认到"`ceil(old×AF)` + 0~2 天随机扰动"，无法逐位预测；勉强写一个 Predict 会
给上层一个"看起来对、实际会偏 1~2 天"的假算法。单元里只保留一个明确标注为名义值
的 `TopicNominalNextInterval`（`ceil(old*AF)`，至少 old+1），供旁证/显示用。

编译验证（独立编译，不进工程）：

```
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -Mobjfpc -Sh \
  -Fu"F:\Projects\逆向\sm19src\units" -Fu"F:\Projects\逆向\units" \
  work\topic_sched\smtopic_test.pas
```

实测输出（只读）：

```
EXTEST slot7 : reps=1 interval=1.000 AF=1.181475 ratio=1.000000
               readpoint 70/71 (0.9859) hist idx=9 last=2026/11/22 13:08:47 grade=1 actual=0
               outstanding=yes priority=5/11
A1 (重复后)  : reps=2 interval=2.000 AF=1.201649 ratio=2.000000
               hist idx=16 last=2026/12/1 19:46:57 grade=5 actual=9
               outstanding=no priority=8/11
F1 (+16=5)   : reps=2 interval=6.000 AF=1.194177 ratio=1.200000
```

---

## 10. 复现方法

```powershell
# 单次实验（交互式看 diff）
python -u work\topic_sched\exp.py --name X1 --slot 7 --rp none --action next

# 批量（一次抢锁跑多条，spec 是 JSON 数组）
python -u work\topic_sched\exp.py --batch work\topic_sched\specs_e.json

# 只读 dump
python work\topic_sched\dump_topic.py "C:\supermemo\systems\EXTEST"
python work\topic_sched\dump_hist.py  "C:\supermemo\systems\EXTEST"
```

实验 spec 里可用的键：`name, slot, src, patch, patch16, patch34, reps, last, rp, park,
park_hist, expect, action(next|cancel|done|exec|menu|none), menu`。

---

## 11. 证据文件索引

| 文件 | 内容 |
|---|---|
| `work/topic_sched/shots/A1_1_learn.png` | **Topic 学习条**：Next repetition + Cancel，状态栏 40% (5) / 1 day / 1 rep / Nov 23 |
| `work/topic_sched/shots/D1_1_learn.png` | **Item 学习条**：Show answer + Cancel（对照） |
| `work/topic_sched/shots/E1_0_open.png` | `+34` 改 7 后状态栏仍 `1 day` → `+34` 不是 interval |
| `work/topic_sched/shots/F1_0_open.png` | `+16` 改 5 后状态栏 `5 days / Nov 27` → `+16` 是 interval |
| `work/topic_sched/shots/I1_dlg0.png` | Done 第一个问题：remove all element contents? |
| `work/topic_sched/shots/I1_dlg1.png` | Done 第二个问题：Ignore this element in learning? |
| `work/topic_sched/snap/A1_diff.json` | 一次标准 Topic 重复的完整字段 diff |
| `work/topic_sched/snap/E1_diff.json` … `I1_diff.json` | 每个实验各 3 个文件（before/after/diff） |
| `work/topic_sched/specs_*.json` | 各批次实验参数 |
| `work/topic_sched/*.py` | 实验台与 dump 脚本 |
| `units/smtopic.pas` | 交付的 Pascal 单元 |
| `work/topic_sched/build/smtopic_test.exe` | 只读单元测试程序 |

---

## 12. 给后续实现的建议（重要）

1. **别再让 `smsched` 读 `+14>>16` 当 reps**：那是 interval。reps 用 `+12`，
   interval 用 `+16`。`smfsrs.pas` 里凡是拿 `+14/+34` 做决策的地方都要复核。
2. **状态栏/到期日必须"历史记录日期 + `+16`"**，不要用 `+20`/`+34`。
3. 写回一次 Topic 重复时至少要同步：`+12 +1`、`+16` 新间隔、`+34` 新倍率、`+20` now、
   `+40` 新历史行号、追加历史记录（grade=5、`+8` 实际天数、`+38=0xFF`）、
   从 `OutstandingTopics.sub` 移除、`priority.sub` 降级。
4. 复刻版若要"像原版"，间隔增长需要加一个小随机项（0~2 天）+ AF 微调；但既然原版
   随机化未解，先实现确定性的 `ceil(old*AF)` 也可以接受，只是每次会比原版少 0~2 天。

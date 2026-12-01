# R3-B：Auto-postpone 的三个未实现条件

日期：2026-12-02　执行：agent-33（R3-B）
工作目录：`F:\Projects\逆向`

边界：只改 `sm19src/units/smpriority.pas`，新建 `sm19src/tools/testpostpone_extra.pas`；
原版行为实验全部在 `C:\sm19probe\R3B_PP*` 的副本上做，`C:\supermemo\systems\` 只读
（每次运行前后做指纹校验）。**一次需要说明的意外**：第一次 E1 运行时原版把
`postponed.sub` 写进了 `C:\supermemo\systems\ABC of SuperMemo 19\subsets\`，
因为 EXTEST 副本的 `collection.ini [Path] Subset` 本来就指向那里；随后立刻删除了
这个新生成的临时 subset，并在所有副本里把该键重定向到副本自身，之后每次运行
`C:\supermemo\systems\` 的指纹都保持不变（也没有再出现 `postponed.sub`）。
没有 git commit，没有杀用户的 sm19，没有跑 `lazbuild sm19.lpi`。

## 0. 结论速览

| 问题 | 答案 | 证据等级 |
|---|---|---|
| 「推迟次数」存在哪？ | `info\ElementInfo.dat` 的 **`+49`（int32，`TotalPostpones`）** 和 **`+53`（int32，`RecentPostpones`）**；原版每推迟一次两个都 +1。`Item/Topic skip postpone` 条件比的是 **RecentPostpones（+53）**，而且比较前先 +1，等价于 `recent >= N`。`RepetitionHistory.dat` 的 `Postpones` 字段不是这个计数（推迟不追加 history）；`repetitions.dat` 也不是（它是 interval+1 的倒计时）。 | 【实测】+【静态 RTTI】 |
| `Priority` / `Priority limit` | `Priority=0` = MethodGroup 的「Skip elements as defined by Parameters」= **不启用** top-N（limit 被忽略）；`Priority=1` = 「Skip the following number of top priority elements」= **启用**，跳过 `priority.sub` 的 index 0..N-1（队首 N 个）。 | 【实测】+【DFM】 |
| `Dilute` | `Dilute=1`（DelayAll）= 连不在 outstanding 里的元素也推迟；`=0` 时候选集只有 outstanding 集合。注意：**原版不信任 `info\Outstanding*.sub` 的现存内容**，它按排程状态重算 outstanding，再把结果写回 .sub —— 手改 .sub 不影响它的候选集。我们的实现用 .sub 作为近似（见 §4）。 | 【实测】 |
| 我们怎么实现 | `smpriority.AutoPostpone` 里三道过滤；新增 `PostponeCountOf`（+53，skip 条件用的计数）、`TotalPostponeCountOf`（+49）、`SMPReadOutstandingIds`。 | 代码 |
| 测试 | `tools/testpostpone_extra.pas`：**checks=57 failures=0**；回归 `testpostpone`：**72/72**。 | 【实测】 |

---

## 1. 「推迟次数」存在哪里

### 1.1 静态：原版 exe 的 `TItemInfov` 字段表

原版 exe 偏移 **6845986** 起是 `TItemInfov` 的字段名 RTTI：

```
EType EStatus TitlePtr ComponentPtr MaxComponentSize Repetitions Lapses
Interval LastRepetition LastRepDate AF UF RepHistPtr ReferenceNo FI
TotalPostpones RecentPostpones Comment Template ConceptGroup ConceptNo
LinkNo LastVisited TasklistNo TaskNo RootArticle _ElementDifficulty Ordinal
_FirstGrade TheElementNo FirstRepetitionDay
```

把已知偏移代进去，整条布局自洽：

```
+0  EType            u8
+1  EStatus          u8
+2  TitlePtr         u32      (= titleTextId，-1 = 空槽)
+6  ComponentPtr     u32
+10 MaxComponentSize u16
+12 Repetitions      u16
+14 Lapses           u16
+16 Interval         u16
+18 LastRepetition   u16
+20 LastRepDate      double
+28 AF               6B Real48
+34 UF               6B Real48
+40 RepHistPtr       u32
+44 ReferenceNo      u32
+48 FI               u8
+49 TotalPostpones   int32    ← 累计推迟计数
+53 RecentPostpones  int32    ← 上次重复以来的推迟计数（skip 条件用这个）
+57 Comment …（注册表引用）… +103 Ordinal（6B Real48）
```

`+48` 的 FI（2026-12-01 已实测是单字节）紧接这两个 int32，正好对上下面动态实验里
「推迟后 +49 和 +53 从 0 变 1」。

### 1.2 动态：原版推迟一次后逐字节 diff

副本 `C:\sm19probe\R3B_PP1`（EXTEST 的拷贝），原版执行一次
`Learn ▸ Postpone ▸ All elements`（默认设置，Dilute 未勾），干净关闭后对比：

```
info\ElementInfo.dat      1534B  唯一变化的文件
info\RepetitionHistory.dat 585B  逐字节不变（sha 157ca8d57c7947fd）
info\priority.sub          44B  逐字节不变
被推迟的 9 条记录，每条只有这些字节变：
  +16       interval
  +34..+39  6 字节 Real48（原版写的是「新 interval」，见 §5.3）
  +49..+52  00..00 → 01 00 00 00   ← TotalPostpones
  +53..+56  00..00 → 01 00 00 00   ← RecentPostpones
```

### 1.3 第二次推迟、同一次推迟里两个计数都 +1

* 同一副本再推迟一次（实验 B，Dilute=1）：上一轮 9 个元素的 `+49` / `+53`
  都从 **1 → 2**（`C:\sm19probe\R3B_PP1`，见 `analyse.py` 输出）。
* 新副本一次推迟（实验 C/D/H1）：被推迟元素 `+49` 0→1、`+53` 0→1；
  没被推迟的保持 0。

### 1.4 排除另外三个候选

| 候选 | 实测结论 |
|---|---|
| `info\RepetitionHistory.dat` 的 `Postpones` 字段 | **不是**。推迟操作不追加也不修改 history：585B → 585B，逐字节相同。`TRepHistRecord` 的字段表（exe 偏移 5433158）里确有 `Postpones`，但它是**下一次重复时**才写进去的历史快照。 |
| `info\repetitions.dat` | **不是**。它逐槽位等于 `interval + 1`（§1.5），推迟后变化只是因为 interval 变了。 |
| `postpone.ini` | **不是**。它只是设置快照（原版推迟完才写，见 §5.2），没有逐元素计数。 |
| 元素记录里其它未用字节 | 不是：整条 118B 记录里，一次推迟只有上面 8 个字节的位置变化。 |

### 1.5 顺带把 `info\repetitions.dat` 的语义钉死（避免再被误当计数）

`repetitions.dat` = int32[槽位数]，对「已排程」元素**恰好 = interval + 1**；
pending 元素 = 0。EXTEST 原始 11 个活元素逐条对得上（1→2、6→7、3→4、4→5 …），
推迟后 9 个元素的新值也全部 = 新 interval+1（20→21、17→18、14→15 …）。
→ 它是「距下次重复还有几天」的倒计时缓存，**不是**推迟次数。

---

## 2. `Priority` / `Priority limit` 的语义

### 2.1 DFM 里的两个 Method（原版自己的措辞）

`work\dfm_text\052_0.dfm`（TPostponeDlg，Scope 页）：

```pascal
object MethodGroup: TRadioGroup
  Caption = 'Method'
  ItemIndex = 0
  Items.Strings = (
    'Skip the following number of top priority elements'      { item 0 }
    'Skip elements as defined by Parameters (next page)')     { item 1 }
object RangeEdit: TEdit      { 就是 Priority limit }
  Text = '50'
```

运行时默认不是 DFM 的 `ItemIndex=0`：打开对话框实测默认选中的是
「Skip elements as defined by Parameters」，`RangeEdit` 仍显示 50
（`shots_pilot/pdlg_scope.png`）。在没有任何 `postpone.ini` 的集合上推迟一次后
写出的文件就是 `Priority=0` + `Priority limit=50`。

### 2.2 实测映射（实验 C / D）

| 实验 | 副本 | 对话框设置 | 被推迟（interval 变了） | 没被推迟 | 写回的 postpone.ini |
|---|---|---|---|---|---|
| C | R3B_PP2（新副本） | Method=**Skip the following number of top priority elements**，N=3，Dilute=1 | 2,3,4,5,6,7,11（7 个） | **8,9,10**（priority.sub 的 index 0..2）+ 1 号 Concept | `Priority=1`, `Priority limit=3` |
| D | R3B_PP3（新副本） | Method=**Skip elements as defined by Parameters**，N 填 3，Dilute=1 | 2,3,4,5,6,7,9,10,11（9 个） | 只有 1 号 Concept（8 因为别的条件没变） | `Priority=0`（limit 被忽略，仍是 50） |

`priority.sub = [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]`：

* C 里 8/9/10 一个都没动 → top-N 就是 **priority.sub 的 index 0..N-1**，不是候选
  下标、也不是按百分比/ordinal；
* D 里 9/10 被推迟了 → `Priority=0` 时 limit 完全不生效。

**结论**：`Priority=1` 启用「跳过队列最前面 N 个」，`Priority=0` 用 Parameters
（limit 无效）。键值 ↔ 对话框单选项的对应关系由实验 C 写回的
`Priority=1` 与实验 D 的 `Priority=0` 钉死。

---

## 3. `Dilute`（Include non-outstanding）

### 3.1 控件与键名

`052_0.dfm` Adjust 页：

```pascal
object DelayAllBox: TCheckBox
  Hint = 'Postpone all elements, even if they are not outstanding'
  Caption = 'Include elements that are not outstanding'
```

`postpone.ini` 的键是 `Dilute`（对应 `TPostponeDataC.DelayAll`）。
默认 0（未勾）。勾上时原版会弹 “Warning! This will dilute the learning process!”，
对话框标题也会变成 `Dilute the learning process`（实测截图
`shots_e2b/adjust_set.png`、`shots_C/dilute_dlg0.png`）。

### 3.2 实测：同一副本只切换 Dilute

同一个 `R3B_PP1`（E1 之后：9 个元素已推迟、`Outstanding.sub=[8]`），
两次运行的对话框其它设置完全一样（Delay factor 2.0、priority% 默认）：

| 运行 | Dilute | 原版报告 | ElementInfo 实际变化 |
|---|---|---|---|
| A | 0 | `Elements postponed: 0`，`Items skipped: 1` | **无** |
| B | 1 | `Elements postponed: 10`，`Items skipped: 1` | 9 条记录 +16/+34/+49/+53 变化 |

→ Dilute=0 时只有 outstanding 集合里的 1 个 item 被考虑（并且被别的条件跳过），
Dilute=1 时全部 item/topic（10 个）都被考虑。**Dilute=1 = 连 non-outstanding 也推迟。**

### 3.3 但原版并不相信 `Outstanding*.sub` 的现存内容（重要）

三个附加实验（新副本，Dilute=0，其它同 A）：

| 实验 | 预先改写的 outstanding 文件 | 实际被推迟 |
|---|---|---|
| I | `Outstanding.sub=[2]`，删掉 Items/Topics | 9 个（2,3,4,5,6,7,9,10,11） |
| J | `Outstanding.sub=[2]`，Items/Topics 保持原样（10 个） | 9 个 |
| K | `Outstanding.sub=[2]`、`OutstandingItems.sub=[2]`、`OutstandingTopics.sub=[]` | 9 个 |

→ 原版按**排程状态**重算 outstanding（`reps/interval/LastRep/集合日` 等），
`Outstanding*.sub` 只是它输出/覆盖的派生缓存。手改 .sub 不改变候选集。

**对实现的含义**：要 100% 复刻，`Dilute=0` 应该按排程重算 outstanding；
本单元按任务要求用 `Outstanding*.sub` 作为近似（一致性由原版自己维护），
并在 `SMPReadOutstandingIds` 里写明来源；文件缺失时退回整条 `priority.sub`。

---

## 4. 实现（代码位置）

文件：`sm19src/units/smpriority.pas`

* 新增常量：`SMP_EP_REFERENCENO=44`、`SMP_EP_FI=48`、
  `SMP_EP_TOTAL_POSTPONES=49`、`SMP_EP_RECENT_POSTPONES=53`；
* 新增函数（interface + implementation）：
  * `PostponeCountOf(ACollection, Slot): Integer` —— 读 **+53 RecentPostpones**
    （skip 条件真正比较的计数，语义见 §6.1）；
  * `TotalPostponeCountOf(ACollection, Slot): Integer` —— 读 **+49 TotalPostpones**；
  * `SMPReadOutstandingIds(ACollection; out Ids; out Source; out Exists)` ——
    读 `Outstanding.sub` / `OutstandingItems.sub+OutstandingTopics.sub`；
* `AutoPostpone` 内部三道过滤（都在写 interval 之前）：
  1. **Priority**：`PriorityFlag<>0` 时，跳过 `priority.sub` 位置 `1..N`
     的元素（用 `SMPQueuePositionOf`，不是候选下标 —— Dilute=0 时候选是子集，
     用候选下标会跳错人）；
  2. **Dilute=0**：只保留 outstanding 集合里的元素；没有 `Outstanding*.sub`
     时退回整条 `priority.sub`（Message 里写明）；
  3. **skip postpone**：`RecentPostpones >= Item/TopicSkipPostpone` 时跳过
     （原版比较前先 +1，等价于 >=；测试里用 recent=2 推迟、recent=3 跳过验证）。
* 签名与原有行为保持：`AutoPostpone(ACollection; out Affected; out Message;
  AForce=False)`；仍只写 `+16` 与 `+34..+39`；仍只推迟 item/topic。

---

## 5. 原版行为实测细节（与实现选择有关的部分）

### 5.1 一次推迟写哪些文件（E1，副本 R3B_PP1）

```
info\ElementInfo.dat      变（+16 / +34..39 / +49..52 / +53..56）
info\repetitions.dat      变（= interval+1 的倒计时缓存）
info\Outstanding*.sub     变（被推迟的元素被移出 outstanding）
info\workload.dat         变（负担统计）
postpone.ini              变（推迟成功后写入当前设置快照）
collection.ini            变（日推进 / Last Auto-sort 等）
info\priority.sub         不变
info\RepetitionHistory.dat 不变
<Path Subset>\postponed.sub 新建/覆盖（被推迟元素名单）
```

### 5.2 `postpone.ini` 是**只写不读**的输出快照

原版对话框打开时永远用自己的内置默认值（Delay factor 1.2/1.5、max 50/100、
min 1/6、skip 500/800、FI 6、AF 1.01、postpone 50/100、priority 6/3、
Dilute=0），**不会读回** `postpone.ini` 里手写的值。实测：手写
`Item delay=100 / Topic delay=100 / Dilute=1` 后打开对话框，仍是 1.2/1.5、
Dilute 未勾（`shots_tabs/pdlg_parameters.png`、`pdlg_adjust.png`）；
推迟成功后才把对话框当前值写回 `[#1: Last postpone]`。
→ 实验里所有设置都必须通过对话框控件设置（本报告用 WM_SETTEXT + 真实鼠标）。

### 5.3 原版把 `+34..+39` 写成「新 interval」而不是「new/old 倍率」

实测 1→20 时 `+34..39` 解得 20.0，6→17 时解得 17.0，1→1 时保持 1.0。
本仓库 `smpriority.AutoPostpone` / `uPostponeDlg` 目前写的是 new/old 倍率
（既有 72 项测试断言的就是倍率）。这是本次范围外的偏差，**未改动**，记录在此。

### 5.4 原版的推迟量不是简单公式（未解，范围外）

用 Delay factor=2.0（写回文件为 100%）推迟时，原版把 interval 从 1 直接推到
20~30 天，而不是 2 天；报告里的 “Average delay 126~139%”“Item/Topic burden
change” 说明它按**当天负担/到期日**做了迭代或全局调平。本单元沿用既有公式
（`interval × (1+pct%)` + 上下限夹取），不在此轮范围内。

---

## 6. 实验与证据清单

### 6.1 skip postpone 到底读哪个计数（实验 E / H1 / H2 / F）

统一设置：Dilute=1、Delay factor 2.0、Method=Parameters；手工预置
`+49/+53` 后再让原版推迟。

| 实验 | 预置（slot: total/recent） | skip postpone | 结果 |
|---|---|---|---|
| E | 2:4/0, 3:0/4, 4:4/0, 5:3/0, 7:0/3, 11:0/4 | Item=3, Topic=3 | **跳过 3、7、11**（recent 4/3/4）；**推迟 2、4**（total=4 但 recent=0） |
| H1 | 2:0/1, 3:0/2, 4:0/3, 5:0/5, 6:0/0 | Item=100, Topic=100 | 全部推迟；推迟后 recent 2/3/4/6/1（每个 +1），total 全部 0→1 |
| H2 | 同 H1 | Item=3, Topic=3 | **跳过 4、5**（recent=3/5）；**推迟 2、3、6…**（recent=1/2/0） |
| F | 2:0/1, 3:0/2, 4:0/3, 5:0/4 | Item=3, Topic=3，但 Priority(%)=100 | 全部没动（priority% 条件另起作用，见 §5.4；不用于本实现） |

结论：

1. 用的是 **RecentPostpones（+53）**，不是 TotalPostpones（+49）：E 里
   total=4/recent=0 的 slot2、4 被推迟了；
2. 阈值是 **`recent >= N`**（H2：recent=3 跳过、recent=2 推迟）；
   等价于「先 +1 再判断 > N」；
3. 每次真正推迟，`+49` 与 `+53` 都 +1（H1、§1.3）。

### 6.2 实验编号 → 副本 / 截图

| 编号 | 副本 | 关键文件 |
|---|---|---|
| E1 | `C:\sm19probe\R3B_PP1` | `C:\sm19probe\r3b\shots_e1b\` |
| A/B | `C:\sm19probe\R3B_PP1` | `shots_A\`、`shots_B\` |
| C | `C:\sm19probe\R3B_PP2` | `shots_C\`（scope_set 显示 Method=top、N=3） |
| D | `C:\sm19probe\R3B_PP3` | `shots_D\` |
| E | `C:\sm19probe\R3B_PP4` | `shots_E\` |
| F | `C:\sm19probe\R3B_PP5` | `shots_F\` |
| G | `C:\sm19probe\R3B_PP6` | 进程未干净退出（数据不可用；仅用于确认 skip postpone 编辑框会把 0 夹成 1） |
| H1/H2 | `C:\sm19probe\R3B_PP7` / `R3B_PP8` | `shots_H1\`、`shots_H2\` |
| I/J/K | `C:\sm19probe\R3B_PP9/10/11` | `shots_I/J/K\` |

驱动脚本（可复跑）：`work\r3b\driver3b.py`、`run_postpone.py`、`prep.py`、
`patch_counts.py`、`snap.py`、`analyse.py`、`batch*.ps1`。

---

## 7. 测试结果

### 7.1 `tools/testpostpone_extra.pas`（新）

编译（不需要 LCL）：

```
fpc -Mobjfpc -Sh -Fu<sm19src\units> tools\testpostpone_extra.pas
```

运行：

```
testpostpone_extra.exe --src=C:\supermemo\systems\EXTEST \
                       --dst=work\r3b\tx --log=work\r3b\testpostpone_extra.out
```

结果：

```
checks=57 failures=0
RESULT: all checks passed
```

覆盖 9 个用例：

1. Priority=1/limit=3（跳 8,9,10，其余 7 个推迟）；
2. Priority=0（limit 无效，10 个推迟）；
3. limit=50 > 队列长 11（全部跳过、不写盘）；
4. Item skip postpone=3（item recent=4 跳过；total=99/recent=0 仍推迟）；
5. Topic skip postpone=3（topic recent=4 跳过；item recent=4 不跳过）；
6. 边界：recent=3 跳过、recent=0/2 推迟；
7. Dilute=0 且 `Outstanding.sub=[8]`（只改 8 号）；
8. Dilute=1（10 个全改）；
9. 缺 `postpone.ini` 时默认 Dilute=0。

每个用例都做整树 diff（只允许 `info\ElementInfo.dat` 变）与逐字节 diff
（只允许 `+16..+17`、`+34..+39` 变），并断言 `priority.sub` /
`RepetitionHistory.dat` 逐字节不变。

### 7.2 回归 `tools/testpostpone.pas`（原有）

用原 lpi 方式重建（复制到 `work\r3b` 避免污染 `work\testpostpone`）：

```
lazbuild -B work\r3b\testpostpone_reg.lpi
testpostpone_reg.exe --src=C:\supermemo\systems\EXTEST --dst=work\r3b\coll_reg \
  --ini=work\testpostpone\coll\postpone.ini --log=work\r3b\testpostpone_reg.out
```

结果：**72 个 [PASS]，0 个 [FAIL]**（`RESULT: all checks passed`），
即原有 `AutoPostpone` 签名/行为未被破坏。

# SuperMemo 19 未解字段行为验证报告

日期：2026-12-01  
范围：`ElementInfo.dat` 的 `+40`（21 字节块）、`+109`（9 字节）、`contents.dat` 行 `+27`（10 字节）、Forgetting index、Postpone 的 Skip 条件。  
方法：**只读分析 + 一次性副本上的原版行为实验**。没有改 `tools/`、`sm19src/` 的源码，没有写 `C:\supermemo\systems\`，没有 git commit。

---

## 0. 结论速览

| 项 | 结论 | 置信度 |
|---|---|---|
| `ElementInfo +40` | 不是单个“未解 21 字节字段”，而是 5 段：`+40 u32` 持久元素 ID/创建序号（推断）、`+44 u32` 恒 0、`+48 i32` **Forgetting index**、`+52 u32` 恒 0、`+56..60` 5 字节恒 0 | `+48` 已证实；`+40` 中高；其余为负结论 |
| `ElementInfo +109` | `+109 = 0x08`（90/90 条）、`+110..113 = 0`（90/90）、`+114..117 ∈ {0,1,13,15,18}`；**语义未定** | 低 |
| `contents +27` | 23 个集合、90 行全部 10 字节为 0；保留/填充字节，未观察到任何非零值 | 高（负结论） |
| Forgetting index | **每元素**字段，`ElementInfo +48` 的 int32；默认 10；原版 GUI 改成 15 后磁盘上只改这一个字节 | 高 |
| Postpone Skip | Skip 条件不是元素字段，存在**集合根目录的 `postpone.ini`**（`[Branches]` / `[Settings]`）；元素记录不存 Skip 条件，interval 改写本轮未捕捉到 | 高（存储）；动作 diff 部分 |

---

## 1. `ElementInfo +40..+60` 这 21 字节

### 1.1 实测分段

以 118 字节记录为基准，`+40` 到 `+60` 共 21 字节，实际形态是：

```
+40  u32   持久元素 ID / 创建序号（推断，见 1.3）
+44  u32   恒 0
+48  i32   Forgetting index（已证实，见第 4 节）
+52  u32   恒 0
+56  5B    恒 0
```

对 `C:\supermemo\systems` 下 **23 个集合、90 条元素记录** 的扫描结果（`work/unknown_fields/evidence_summary.json`）：

```
+44 : 90/90 = 0
+48 : 82 条 = 10，8 条 = 0（ABC 的备份集合）
+52 : 90/90 = 0
+56 : 90/90 = 0
```

`+40` 的值域（同一次扫描）：

```
0   : 39 条（根元素、已删除/空槽）
3..15: 51 条（活元素）
```

同一个集合内，活元素的 `+40` **互不重复**；根元素和删除槽固定为 0。

### 1.2 `EXTEST` 与 `EXTEST_base` 的具体值

`EXTEST` 的槽位 1..13：

```
slot  1  +40 = 0
slot  2  +40 = 4
slot  3  +40 = 5
...
slot 11  +40 = 13
slot 12  +40 = 0   (已删除)
slot 13  +40 = 0   (已删除)
```

`EXTEST_base` 只有 3 条：`slot1=0, slot2=4, slot3=0`。

`ABC of SuperMemo 19.bak_verify` 更能说明问题：槽位顺序与 `+40` 不一致：

```
slot  1 +40=0     slot  2 +40=9     slot  3 +40=10
slot  4 +40=3     slot  5 +40=8     slot  6 +40=7
slot  7 +40=13    slot  8 +40=0     slot  9 +40=14
slot 10 +40=15
```

这说明 `+40` 不是槽位号、也不是 `contents.dat` 的行号，而是一个**随元素创建顺序分配、与当前槽位解耦的持久编号**。

### 1.3 它是不是 UI 里的 ElNo / Element #？

**不是已经验证过的那些“编号”**：

- 原版 Browser 的 `ElNo` 列在 `EXTEST` 上显示 1..10，而同一批元素的 `+40` 是 4..13（截图 `work/unknown_fields/C10_browser_try2.png`，右侧列裁剪 `C10_browser_right4.png`）。
- Element parameters 对话框标题是 `Topic #2`，而该元素 `+40 = 4`（截图 `B5_params_0.png`）。
- 把 `+40` 从 4 改成 1234（B4）或 77777（C11）后，对话框标题仍是 `Topic #2`，Browser 的 18 个列也没有出现 1234/77777。B4 的截图：`work/unknown_fields/B4_params_patched.png`。

因此 `+40` 更像**内部元素 ID（Element ID）/创建序号**，不是 Browser 的 ElNo、不是 Element parameters 的 `#N`，也不是 `+103` 的 ordinal。

### 1.4 排除项（明确不是）

- 不是 `+103` ordinal：`+103` 是 6 字节实数（1.0、4.5 等）；`+40` 是整数，且在 ABC 备份里与 ordinal 完全不对应。
- 不是 AF（`+28` Real48）或 interval（`+34` 同编码）：`+40` 是整数，值域 0..15。
- 不是 priority：`priority.sub` 是槽位数组（EXTEST 为 `[8,9,10,11,7,6,5,3,4,2,1]`），与 `+40` 不同。
- 不是 `RepetitionHistory.dat` 的元素号：EXTEST 的 history 第一字段是 2..11，`+40` 是 4..13；ABC 备份也对不上。
- 不是 `Text.lst` 的引用槽位：`Text.lst` 第一字段是 1..11 的槽位（EXTEST）。
- 不是 `contents.dat` 的 parent/child/next 指针：已逐行对照，不一致。

### 1.5 仍差什么

`+40` 的**消费者**没有定位：本轮能证明它是“唯一的、按创建顺序分配、UI 不直接显示的元素编号”，但无法证明原版内部把它叫 `ElementID` 还是别的名字，也无法证明它被哪些功能读取（删除、复制、链接、统计）。要定死，需要：

1. 把两个活元素的 `+40` 改成相同值，再执行“Duplicate / Link / Delete”看是否触发 `Duplicate of Element #`；
2. 或在原版导出的 CSV/统计里找一个与 `+40` 对齐的列。

---

## 2. `ElementInfo +109..+117` 这 9 字节

### 2.1 实测分段

```
+109  u8    恒 0x08
+110  i32   恒 0
+114  i32   0 / 1 / 13 / 15 / 18
```

23 个集合、90 条记录：

```
+109 : 0x08  90/90
+110 : 0      90/90
+114 : 0  44 条
       1  38 条
      13   3 条
      15   4 条
      18   1 条
```

### 2.2 与已知字段的相关性

- `+114 = 0` 的 44 条，基本是 `reps = 0` / `interval = 0` 的未学习元素、根元素、删除槽。
- `+114 = 1` 的 38 条，是已经有过复习记录的元素（EXTEST 的活元素全为 1）。
- `13 / 15 / 18` 只出现在 `ABC of SuperMemo 19.bak_verify` 的 8 条活元素上，且与 AF / interval 没有单调关系：

```
AF 1.157  int 1  -> +114 13
AF 1.571  int 3  -> +114 13
AF 1.602  int 3  -> +114 13
AF 1.855  int 1  -> +114 15
AF 1.434  int 1  -> +114 15
AF 1.518  int 2  -> +114 18
```

### 2.3 排除项

- **不是 ordinal 的延续**：`+103..+108` 是完整的 6 字节 ordinal（`+108` 是尾数最高字节），`+109` 是独立的下一个字节；`+109` 恒 8 也不随 ordinal 变化。
- **不是 AF**：AF 在 `+28`（6 字节 Real48），已能解释 1.2/3.92 等值。
- **不是 interval**：interval 在 `+34`，ABC 的 1/2/3 与 `+114` 的 13/15/18 不同步。
- **不是 Forgetting index**：FI 在 `+48`，已由第 4 节证实。
- **不是 repetitions.dat**：后者是按槽位的复习次数（ABC 为 0/16/16/14/...），与 `+114` 不对应。
- **不是 `history.sub` / `priority.sub` 的成员**：两者都是槽位排列，`+114` 是独立的 0/1/13/15/18。
- **不是 Browser 的 `UF` 列**：EXTEST 的 `UF` 列出现 0/1/3/4/6（截图 `C10_browser_right4.png`），而同一批元素的 `+114` 全是 1。

### 2.4 仍差什么 / 候选解释

`+109 = 0x08` 像是一个**状态/记录版本字节**；`+114` 像是某个**旧版评分/难度/U-Factor 的小整数**（例如 13/15/18 可能代表 1.3/1.5/1.8 ×10，但没有证据）。本轮无法把它对应到任何一个原版 UI 字段，也不能确认它是否参与调度。需要：

1. 在 ABC 备份上打开 Browser，看 `UF` / `Dif` 列是否等于 `+114`（本轮 Browser 用的是 EXTEST，UF 列与 `+114` 不同）；
2. 或对一个元素连续做 3 次不同评分的复习，观察 `+114` 是否变化。

---

## 3. `contents.dat` 行 `+27..+36` 这 10 字节

`contents.dat` 每行 37 字节。已知：

```
+21  word  DescendantCount
+23  word  未解（实测 0）
+25  word  ChildCount
+27  10B   未解
```

扫描 `C:\supermemo\systems` 下 **23 个集合、90 行**：

```
contents_tail_nonzero = []
```

即 `+27..+36` **全部为 0**，没有任何非零样本。

结论：这 10 字节在真实集合里是**保留/填充区**，没有可观测语义。由于值域只有一个值（0），无法用“改一个值看界面”的方法继续；也没有必要在空集合里硬造非零值，因为原版没有提供会写这 10 字节的操作。

排除项：不是 `DescendantCount`（+21）、不是 `ChildCount`（+25）、不是 parent/first/last/prev/next 指针（+1..+20）。它也不像第二个计数——90 行里 `+23` 和 `+27..36` 都是 0。

---

## 4. Forgetting index：每元素，存在 `ElementInfo +48`

### 4.1 结论

**每元素字段，位置 `ElementInfo.dat` 记录 `+48`，int32。**

- 默认值 10（82/90 条记录）。
- 原版 Element parameters 的 `Forgetting index` 输入框直接读写它。
- `collection.ini` 里**没有** `Forgetting` 相关键；`collection.ini` 只有 `[Learning]`、`[Stats]` 等。原版 exe 里有 `DefaultForgettingIndex` / `MIDefaultForgettingIndex` 字符串，说明存在“全局默认 FI”设置（很可能在 `sm8opt.dat`），但**元素实际生效的值**是 `+48`，不是全局键。

### 4.2 直接证据：原版 GUI 写入只改 `+48`

实验 C9（干净副本 `C:\sm19probe\C9`，来自 `EXTEST_base`）：

1. 启动 `C:\supermemo\sm19.exe C:\sm19probe\C9`，回车关掉 “old statistics” 问题框。
2. `Ctrl+Shift+P` 打开 `Element parameters`（DFM 里 `MIEditParamters` 的 ShortCut = 0x6050）。
3. 在 `Forgetting index` 框里把 10 改成 15。
4. 点 OK。原版连续弹出 3 个统计分布警告（`Wrong A-Factor distribution in category #8`、`Wrong Interval distribution` 等；这是 `alg17/*Distribution.dat` 全 0 导致的，不是 FI 的问题），逐个回车关掉后，参数对话框正常关闭。
5. 关闭原版，比较 `info/ElementInfo.dat`。

结果：

```
base  C:\supermemo\systems\EXTEST_base\info\ElementInfo.dat
      74d92541a22b5c6c5ee396804883bef7402900df87449f5f0264006bf6143682
C9    C:\sm19probe\C9\info\ElementInfo.dat
      b0ec31f3989860c6b203dbc84c7f1133d2fc00fbff2a01efb19dd57b70d035aa

slot 2 唯一差异：
  +40..60 base : 04 00 00 00 00 00 00 00 0a 00 00 00 00 00 00 00 00 00 00 00 00
  +40..60 C9   : 04 00 00 00 00 00 00 00 0f 00 00 00 00 00 00 00 00 00 00 00 00
                  ^^^^^^^^^^^^^^^^^^^^^^^ ^^^^^^^^^^^^^^^^^^^^^^^
                  +40 = 4               +48 = 0x0f = 15
```

**整条 118 字节记录只有 `+48` 一个字节变了（0x0a → 0x0f）。**

6. 重新打开 C9，再进 Element parameters，FI 显示 15（`C9_reopen_FI15.png`，读回值也是 `'15'`）。

截图：

- `work/unknown_fields/C9_after_ok.png`：对话框里 FI=15，后面是分布警告；
- `work/unknown_fields/C9_reopen_FI15.png`：重开后 FI=15；
- `work/unknown_fields/B4_params_patched.png`：把 `+48` 直接补成 23，界面显示 FI=23（只读方向的反向验证）。

### 4.3 值域

实测出现过的值：`0`（ABC 备份未设置）、`10`（默认/EXTEST）、`15`（GUI 写入）、`23`（补丁后界面显示 23）。本轮没有系统测上界；从原版 `Element parameters` 的 range 和 SM 的常见设置看，它应是百分数（默认 10%），但**不要**把 0..100 当成本报告已证明的值域。

### 4.4 全局默认在哪

`collection.ini` 里没有任何 Forgetting 键。原版 exe 的 UTF-16 字符串包含：

```
DefaultForgettingIndex
MIDefaultForgettingIndex
SetForgettingIndex
Forgetting index
```

因此“默认 FI”是一个全局/集合级设置，最可能在 `info/sm8opt.dat`（该文件在所有集合里 SHA 相同，是选项默认值块），但本轮没有把它的字节偏移定死。**能确定的是：每个元素实际使用的 FI 存在 `+48`，不是全局键。**

---

## 5. Postpone 的 Skip 条件

### 5.1 结论

Skip 条件**不是元素字段**，也不在 `ElementInfo.dat` 里。它存在**集合根目录的 `postpone.ini`**，由 Postpone 对话框读写。

原版 exe 的 UTF-16 字符串直接给出了文件名和键名：

```
\postpone.ini
Branches
Settings
Error loading postpone settings from postpone.ini
Error in postpone.ini
Item skip interval
Topic skip interval
Item skip FI
Topic skip AF
Item skip postpone
Topic skip postpone
Item priority
Topic priority
```

### 5.2 实测生成的 `postpone.ini`

在副本 `C:\sm19probe\P1`（来自 `EXTEST_base`）执行一次 `Learn > Postpone > Items` 后，集合根目录出现 `postpone.ini`（569 字节），内容：

```ini
[Branches]
Def 1=0000001 (EXTEST)
[1 Settings]
Def 1=Last postpone
Branch=Global scope: EXTEST
[#1: Last postpone]
Branch=Global scope: EXTEST
Priority=0
Priority limit=50
Item delay=20
Topic delay=50
Item max interval=50
Topic max interval=100
Item min interval=1
Topic min interval=6
Skip items=1
Skip topics=0
Item skip interval=500
Topic skip interval=800
Item skip FI=6
Topic skip AF=1010
Item skip postpone=50
Topic skip postpone=100
Item priority=6
Topic priority=3
Dilute=0
Item modify by FI=1
Topic modify by AF=1
Sub-branch use=1
```

副本 `C:\sm19probe\P2`（来自 `EXTEST`）同样生成了 569 字节的 `postpone.ini`，键值相同。证据副本：`work/unknown_fields/postpone_ini_P1.txt`。

### 5.3 对话框里的默认值（DFM）

`work/dfm_json/052_0.json`（`TPostponeDlg`）的控件默认值：

| 控件 | 默认 |
|---|---|
| Item delay | `1.01` |
| Topic delay | `1.02` |
| Item max interval | `30` |
| Topic max interval | `80` |
| Item min interval | `1` |
| Topic min interval | `1` |
| Skip items / Skip topics | 两个复选框 |
| Item skip interval | `400` |
| Topic skip interval | `500` |
| Item skip FI | `6` |
| Topic skip AF | `1.2` |
| Item skip postpone | `20` |
| Topic skip postpone | `10` |
| Item priority / Topic priority | `5` |
| RangeEdit | `50` |

对话框还有 `Scope`、`Parameters`、`Adjust` 三个页，包含“Branch scope / Subset / 子分支 postpones / 按优先级调整延迟”等。运行时还会弹 “Skip elements added or reviewed today?” 这类问题——这是**运行时询问**，不写进元素记录。

### 5.4 Postpone 实际改了什么

在 P1/P2 上做了 Postpone 后：

- `postpone.ini` 新建（存储 Skip/延迟参数）。
- `ElementInfo.dat` **没有变化**：P1/P2 的 118 字节记录逐条比较均无差异。
- P1 的 `info/history.sub` 从 8 字节变成 12 字节，说明 Postpone 过程会动历史/队列索引，但本轮没有抓到 interval 改写。

为什么没改 interval：这两个副本里按当时的默认 Skip 条件（`Skip items=1`、`Item skip interval=500` 等）没有实际推迟任何卡片，或最终落到了 `Close` 而不是 `Postpone`；本轮无法区分这两种情况。要观测 `+34 interval` 的改写，需要在有到期/outstanding 元素的集合上、明确点 `TPostponeDlg` 的 `Postpone` 按钮（而不是 `Close`）再做一次逐字节 diff。**本报告不把“Postpone 只改 interval”写成已证实的行为**，只确认 Skip 参数的存储位置和键名。

### 5.5 与 `collection.ini` 的关系

`collection.ini` 只有：

```
Auto-postpone=0
Last Auto-postpone=0
Item Sorting=8
Topic Sorting=12
...
```

没有 `Skip`/`Item skip interval` 等键。Skip 阈值全部在 `postpone.ini`。

---

## 6. 复现方法

### 6.1 环境

- 原版：`C:\supermemo\sm19.exe`（**必须叫 sm19.exe**）。
- 一次性副本：`C:\sm19probe\...`，从 `C:\supermemo\systems\EXTEST_base` 或 `EXTEST` 复制。
- 不碰 `C:\supermemo\systems\`。
- 多个 agent 同时用 GUI 时，先拿锁：

```powershell
& 'F:\Projects\逆向\sm19src\tools\gui_lock.ps1' -Action acquire -Owner agent-3 -Purpose "D3 probe"
try {
    # 启动、操作、截图、关原版
} finally {
    & 'F:\Projects\逆向\sm19src\tools\gui_lock.ps1' -Action release -Owner agent-3
}
```

### 6.2 关键脚本

- `work/probe_sm19.py`：复制集合、打补丁、启动原版、枚举窗口、截屏、快照 diff。
- `work/unknown_fields/evidence_summary.py`：只读扫描所有集合，输出 `evidence_summary.json`。
- `work/unknown_fields/postpone_ini_P1.txt`：原版生成的 `postpone.ini` 样本。

### 6.3 FI 回证的最小步骤

```powershell
# 1. 复制 EXTEST_base 到 C:\sm19probe\C9（脚本已完成）
# 2. 原版打开，回车关 old statistics
Start-Process C:\supermemo\sm19.exe 'C:\sm19probe\C9'
# 3. Ctrl+Shift+P → Forgetting index 10 改成 15 → OK
# 4. 分布警告逐个回车，关闭原版
# 5. 比较：
#    C:\supermemo\systems\EXTEST_base\info\ElementInfo.dat
#    C:\sm19probe\C9\info\ElementInfo.dat
#    唯一差异应为 +48: 0a -> 0f
```

### 6.4 Postpone 的最小步骤

```powershell
# 副本 C:\sm19probe\P1
# 菜单 Learn > Postpone > Items
# 出现 TPostponeDlg 后按 Postpone
# 关闭原版后检查：
#   C:\sm19probe\P1\postpone.ini   （Skip 参数在这里）
#   info/ElementInfo.dat           （本次未变，原因见 5.4）
```

---

## 7. 未完成 / 还差什么

1. **`+40` 的消费者**：已证明它是唯一的、按创建顺序分配的元素编号，但没证明原版内部叫它什么、哪些功能读它。下一步：把两个元素的 `+40` 改成同值，做 Duplicate/Link/Delete，看是否触发 `Duplicate of Element #`；或在导出 CSV 里找与它对齐的列。
2. **`+109..117` 的语义**：`+109=0x08`、`+114 ∈ {0,1,13,15,18}` 已测，但没有任何 UI 字段对上。下一步：在 ABC 备份上打开 Browser 对 `UF`/`Dif` 列，或对同一元素连续做不同评分的复习，看 `+114` 是否变化。
3. **`contents +27..36`**：23 集合 90 行全 0，判为保留字节；没有非零样本，因此没有“改值→界面变化”的证据。这是负结论，不是已解语义。
4. **全局默认 FI 的字节偏移**：只确认 `collection.ini` 没有 FI 键、原版有 `DefaultForgettingIndex` 字符串；`sm8opt.dat` 里具体哪一字节没定。
5. **Postpone 对 interval 的逐字节改写**：本轮 P1/P2 的 `ElementInfo` 没变（默认 Skip 条件跳过，或实际按到了 `Close`）；需要在有到期/outstanding 元素的集合上重做，并明确点 `TPostponeDlg` 的 `Postpone` 按钮。

---

## 8. 证据文件索引

| 文件 | 内容 |
|---|---|
| `work/unknown_fields/C9_after_ok.png` | C9：FI=15 已输入，后面是 3 个分布警告 |
| `work/unknown_fields/C9_reopen_FI15.png` | C9 重开：FI 显示 15 |
| `work/unknown_fields/B4_params_patched.png` | 直接补 `+48=23`：界面 FI=23、ordinal=78 |
| `work/unknown_fields/B5_params_0.png` | 基线：FI=10、Ordinal=1、AF=1.200 |
| `work/unknown_fields/C10_browser_try2.png` | Browser 18 列；ElNo 与 `+40` 不同 |
| `work/unknown_fields/C10_browser_right4.png` | Browser 右侧列（FI/AF/Pos/Orc/UF/ElNo） |
| `work/unknown_fields/P1_postpone_submenu.png` | Learn > Postpone 子菜单（Auto-postpone / Topics / Items / All elements） |
| `work/unknown_fields/evidence_summary.json` | 23 集合/90 记录的字段分布 |
| `work/unknown_fields/FI_C9_diff.txt` | C9 的 FI 写入：整文件唯一差异 +48=0x0a→0x0f |
| `work/unknown_fields/postpone_ini_P1.txt` | 原版生成的 `postpone.ini` 原文 |
| `work/probe_sm19.py` | 行为实验台（复制/补丁/启动/枚举/截图/diff） |
| `work/unknown_fields/evidence_summary.py` | 只读统计脚本 |

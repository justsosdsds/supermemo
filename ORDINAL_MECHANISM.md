# SuperMemo 19 Ordinal（排序）机制逆向报告

日期：2026-12-01（晚）　执行：agent-27
工作目录：`F:\Projects\逆向`
边界：没有改任何 `.pas`；没有碰 `C:\supermemo\systems\`（每次运行由脚本指纹校验，日志里可见
`verified: C:\supermemo\systems untouched`）；没有关用户的 sm19 进程；没有 git commit。
所有实验都在 `C:\sm19probe\T_ORD_R*` 的**唯一命名副本**上做，全程持 `gui_lock`。

> 本文**边做边写**：每完成一个实验就追加一节，结论用【实测】/【推断】标注，
> 原始日志与快照在 `work/ordinal/logs/`。

---

## 0. 方法（这套 harness 是本报告所有结论的可信度来源）

### 0.1 为什么不能直接照抄 `shot_orig.ps1`

`sm19src/tools/shot_orig.ps1` 在截完图后 `$p.Kill()`。而 `info\ElementInfo.dat` **只在正常关闭时落盘**，
被 kill 的进程不写盘，也就无法回答「原版有没有把我们的值改回去」。所以本次在它的基础上做了
`work/ordinal/session.ps1`：

* **护栏逐字保留**（目录存在、不得在 `systems\` 下、basename 不得与已注册集合撞名、
  启动后必须出现 `<parent>\<leaf>.Kno` 才算打开了我们的副本、运行前后对 `systems\` 做指纹比对）；
* **退出改成干净关闭**：`WM_CLOSE` → 轮询等待 → 关闭过程中若弹出 `TMsgDialog` 就点 Yes，
  全程不 `Kill`（日志 `clean exit, code=0`）；
* 动作序列化：`shot` / `contents` / `params` / `keys:<chord>` / `click:x,y` / `wait:n`。

其他两个脚本：`work/ordinal/mk_copy.py`（唯一命名副本 + `.Kno` + 把 `collection.ini` 里指向
`C:\supermemo\systems` 的路径改写到副本，防止任何回写打到原始集合）、`work/ordinal/ord.py`
（dump/patch/md5/diff `+103` 与 `priority.sub`）。

### 0.2 怎么「看见」原版认的 ordinal

`ords` 不可能从文件反推原版是否**读过**它，所以要读**界面**。原版有一个现成的读数口：

* 元素窗口 `TElWind` 上按 **Ctrl+Shift+P** 打开 `TElParamDlg`「Element parameters」
  （快捷键来自 `work/dfm_text/023_0.dfm:1420 ShortCut = 24656` = `$4000|$2000|0x50` = Ctrl+Shift+P）；
* 对话框标题就是 `Topic #7: <元素标题>`，正文第一屏同时给出 **Priority** 与 **Ordinal**
  两个文本框。

踩过的坑（第一版 dump 读出来的是 DFM 设计期默认值）：

> `TElParamDlg` 是 `TPageControl`（Element / Repetition / … 多页），**每个页各有一套同名
> TEdit**。`EnumChildWindows` 会把隐藏页的控件也列出来，而隐藏页保留 DFM 设计期文本
> （`100` / `01.01.2000` / `3.0` / `2.5`），照抄就会把「设计期默认值」当成实测读数。
> 修正：每个控件额外记录 `GetParent` 与 `IsWindowVisible`，只信**可见 TabSheet** 上的值；
> 并且**截图人工复核**（下面是复核过的截图）。

![Element parameters 对话框](work/ordinal/logs/T_ORD_R0_TElParamDlg.png)

---

## 1. R0：基线（未改任何字节，只开一次再干净关掉）

目的：先搞清楚「原版打开→关闭」本身会重写哪些文件。不然之后看到的差异无法归因。

副本 `C:\sm19probe\T_ORD_R0`（从 `C:\supermemo\systems\EXTEST` 复制，13 条记录 / 11 个活元素）。

【实测】打开后默认显示的元素是 **slot 7**：对话框标题 `Topic #7`，字段
`Priority 40.00` / `Ordinal 6`，与文件完全对应：

| 事实 | 文件里的值 | 界面显示 |
|---|---|---|
| slot 7 `+103..+108` | `83 00 00 00 00 40` = **6** | `Ordinal` = **6** |
| slot 7 在 `priority.sub` | `[8,9,10,11,7,6,5,3,4,2,1]` 里下标 4（0 起） | `Priority` = **40.00** = 100×4/10 |

这条顺带确认了：**Element parameters 里的 `Ordinal` 文本就是 `+103` 的读数**
（解码口径 `sm_ordinal.decode_ordinal` 正确）。

【实测】一次「打开 → 干净关闭」改写了这些文件：

```
CHANGED  collection.ini                  （路径/状态字段）
CHANGED  stats/time.tim, stats/time.~ti  （学习计时）
NEW      temp/Element#7-Component#1.htm
GONE     registry/{Comment,Font,Image,Lexicon,Link,Ole,Program,Reference,
                 Script,Sound,Style,Video}.{lst,mem,ptr,rtf,rtx}   ← 40 个 0 字节文件被删
-- 53 changed of 131 files
```

**`info\ElementInfo.dat` 逐字节不变**，`priority.sub`、`Outstanding*.sub` 也都不变；
`ord.py dump` 的 before/after 逐行相同。

这个基线很关键：**原版在「没有任何改动」时根本不重写 `ElementInfo.dat`**。
所以后面若看到 ordinal 被改写，那只可能是它因为我们的改动而写了；若没写，
只能靠界面读数判断它「认不认」我们的值。

（原始日志：`work/ordinal/logs/T_ORD_R0.log`，快照 `T_ORD_R0.before.*` / `T_ORD_R0.after.*`）

---

## 2. 第 1 步：改一个元素的 ordinal，原版认不认？——**认，Ordinal 是权威的**

### 2.1 实验 R1

副本 `C:\sm19probe\T_ORD_R1`（重新从 EXTEST 复制），只改**一个**字段：

```
$ python work/ordinal/ord.py patch C:\sm19probe\T_ORD_R1 7=99999
slot  7: ordinal 6          83 00 00 00 00 40 -> 99999      91 00 00 80 4f 43
```

改的是 **slot 7**，因为 R0 已经证明原版默认打开的元素就是 slot 7（对话框标题 `Topic #7`）。
其余 12 条记录、`priority.sub`、所有 `.sub` 队列文件一个字节都没动。

然后启动原版 → `Ctrl+Shift+P` 打开 Element parameters → 截图 → ESC 关闭 → `WM_CLOSE` 干净退出。

### 2.2 结果

![R1：Element parameters 显示 Ordinal=99999](work/ordinal/logs/T_ORD_R1_TElParamDlg.png)

【实测】对话框读到：

| 字段 | R0（未改） | R1（改 +103 之后） |
|---|---|---|
| 标题 | `Topic #7: AAA first paragraph … (6)` | 同一个元素，标题不变 |
| Priority | 40.00 | **40.00（不变）** |
| **Ordinal** | **6** | **99999** |
| Interval | 1 day | 1 day |
| Next repetition | Nov 23, 2026 | Nov 23, 2026 |
| Forgetting index | 10 | 10 |
| A-Factor | 1.181 | 1.181 |

【实测】干净退出后逐字节比对：

```
info/ElementInfo.dat               SAME      ← 原版没有改回去，也没重新规范化
info/priority.sub                  SAME      ← Priority 轴完全不受影响
info/OutstandingItems.sub          SAME
info/OutstandingTopics.sub         SAME
```

### 2.3 结论

> **【实测】Ordinal 是权威的存储字段，不是派生值。**
> 原版打开集合时直接读 `info\ElementInfo.dat` 的 `+103..+108`（6 字节实数），
> 界面原样显示 99999；它既不校验、不夹取、不重新规范化，也不在退出时把值改回去。
> 同时 `priority.sub` 完全不受影响 —— **确证这是两条独立的轴**。

**判据**：如果 ordinal 是派生的（比如由槽位号/Contents 位置算出），界面应该显示 6 或 7；
实测显示 99999，且 `+103` 的原始字节 `91 00 00 80 4f 43` 被 `decode_ordinal` 解回 99999，
两条独立证据（界面 + 文件）互相印证。

**顺带**：R0/R1 两次运行的 `ElementInfo.dat` 都是 `SAME`，说明
「只打开不修改」时原版**根本不重写**这个文件 —— 所以「文件没变」不能当成「没读」的证据，
必须靠界面读数（这也是本报告坚持截图 + 控件读数双证据的原因）。

（日志：`work/ordinal/logs/T_ORD_R1.log`；截图 `T_ORD_R1_TElParamDlg.png`）

---

## 3. 第 2 步：Priority 与 Ordinal 哪个优先？——**Priority 说了算**

### 3.1 实验设计（R2）

把 11 个活元素的 ordinal 设成**与 `priority.sub` 完全相反**的顺序，然后进 Learn，
看学习队列跟哪一条轴走。

```
priority.sub = [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]        （index 0 = 最高优先级）

patch: 8=11000 9=10000 10=9000 11=8000 7=7000 6=6000 5=5000
       3=4000 4=3000 2=2000 1=1000
→ ordinal 升序 = 1, 2, 4, 3, 5, 6, 7, 11, 10, 9, 8   （正好是 priority 的**倒序**）
```

【实测】两个轴的顺序确实被设成了完全相反：`ord.py dump` 确认 11 条记录的 `+103` 都按上面改了，
`priority.sub` 一个字节没动。

### 3.2 学习队列实测

`Ctrl+L` 进 Learn（`SMMain/TheMainMenu/MILearn/MILearnAll = ctrl+l`），每一步读元素窗口标题，
`Enter` 评 Good 进下一个：

```
LEARN[0] 'AAA first paragraph  BBB second paragraph CCC third paragraph (6)'   ← slot 7
LEARN[1] 'AAA first paragraph  BBB [.] paragraph CCC third paragraph'          ← slot 8
LEARN[2] 'BBB second paragraph'                                                ← slot 9
LEARN[3] 'AAA first paragraph  BBB second paragraph CCC third paragraph [.]'   ← slot 10
LEARN[4] 'AAA first paragraph  BBB second paragraph CCC third paragraph [.]'   ← slot 11
```

【实测】学完 5 个之后队列文件变成 `OutstandingItems.sub=[4]`、`OutstandingTopics.sub=[6,5,3,2]`，
即被学掉的正好是 **{7, 8, 9, 10, 11}** —— 这是 `priority.sub` 的**前 5 名**，
其中 7 是因为「进 Learn 前正显示着它」被排在最前，随后 8→9→10→11 就是 `priority.sub` 的开头。

【推断】若 ordinal 起作用，第一个该是 slot 2（ordinal=1000，全场最低），
实际却是 priority 队首那一串 —— **Ordinal 对学习队列没有影响，队列按 `priority.sub` 走**。

诚实标注：`collection.ini [Learning]` 是 `Item Sorting=8 / Topic Sorting=12 / Auto-sort=1`，
即学习顺序**带随机化**（`063_0.dfm` 的「Prioritized items / Randomized items」滑块）。
随机化可以解释「为什么不严格等于 priority.sub 的每一项」，
但解释不了「4 连击恰好等于 priority 头部」以及「ordinal 完全反序却毫无影响」这两件事。

【实测】顺带：这次运行里 `priority.sub` 自己也变了
（`[8,9,10,11,7,6,5,3,4,2,1]` → `[8,9,10,11,6,5,3,7,4,2,1]`，slot 7 被挪后），
这是学完之后 `Auto-sort=1` 发起的自动排序，与 ordinal 无关（它发生在学习过程中，
而 ordinal 那一侧一个字节都没变）。

### 3.3 顺带：Contents 树位置也不受 ordinal 影响

R2 把**全部 13 条**记录的 ordinal 打乱成反序，R3 只把 slot 7 改成 20000 —— 两次展开 Contents 树，
节点顺序与层级**逐行相同**：

![R2：全部 ordinal 打乱后的 Contents 树](work/ordinal/logs/T_ORD_R2_contents_expanded.png)
![R3：只改 slot 7 的 Contents 树](work/ordinal/logs/T_ORD_R3_contents_expanded.png)

【实测】Contents 树的顺序来自 `info\contents.dat` 的父子结构，与 `+103` 无关。
（这也是「改 ordinal → Contents 里位置变了吗？」的答案：**没变**。）

---

## 4. 第 3 步：新建元素的 ordinal 规则 —— **10000 + 当前活元素数**

### 4.1 实验设计（R3）

按任务书：先把一个已有元素的 ordinal 改成 20000，再用原版新建元素，看新元素是 10001 还是 20001。
新建用键盘 `Alt+A`（`SMMain/TheMainMenu/MIEdit/MIAddItem "Add a new item" = alt+a`），连建两个。

### 4.2 结果

```
patch 前：  slot 7 ordinal = 6            （其余 0..13）
patch：     slot 7 ordinal = 20000        raw 8f 00 00 00 40 1c
Alt+A ×2 后（干净退出读盘）：

slot  ordinal    raw(+103..108)     备注
 7    20000      8f 00 00 00 40 1c  我们改的那个，原版原样保留
14    10011      8e 00 00 00 6c 1c  新建元素 #1（titleId 17）
15    10012      8e 00 00 00 70 1c  新建元素 #2（titleId 18）

priority.sub: [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]
          →  [8, 15, 14, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]   （新元素插在队首元素之后，新的在前）
ElementInfo.dat: 13 条 → 15 条（1770 字节 = 15×118）
```

### 4.3 结论

> **【实测】新建元素的 ordinal = 10000 + 新建前的活元素数**，
> 也就是 `10000 + (新元素在集合里的序号 − 1)`，与**任何已有 ordinal 值无关**。

判据：

| 假设 | 预测 | 实测 |
|---|---|---|
| `max(ordinal)+1` | 20001、20002 | ✗ 实际 10011、10012 |
| 固定计数器从 10001 起 | 10001、10002 | ✗ 实际 10011、10012 |
| **10000 + 活元素数** | **10000+11=10011、10000+12=10012** | ✓ |

* 加第一个之前有 **11** 个活元素 → 10011；加完变 12 → 10012。
* 和任务书里的旧观测自洽：全新集合只有 1 个元素（根）时，新建的第一个 = 10000+1 = **10001**。
* 注意新元素落在**新的槽位** 14/15，而不是复用空槽 12/13 —— 说明这个基数不是「槽位号」，
  而确实是「活元素数」。

【实测】`C:\sm19probe\T_ORD_R3.Kno` 也被改了（26 字节），但改的是 **统计值**，不是 ordinal：
偏移 13 的 6 字节 `81 56 55 55 55 55` 用同一个解码器解出来是 **1.66667**，
正好等于 `collection.ini` 里的 `Item Burden=1.66666666666788`；偏移 0 的 `0b→0d` 是活元素数 11→13。
所以 `.Kno` 是「集合统计缓存」，ordinal 只存在 `ElementInfo.dat` 里。

（日志：`work/ordinal/logs/T_ORD_R3.log`；快照 `T_ORD_R3.before.*` / `T_ORD_R3.after.*`）

---

## 5. 第 4 步：七个 Ordinal 操作各自做什么

### 5.1 先纠正一处：不是 6 个，是 **7** 个

`work/dfm_text/018_0.dfm:943..981`（`TContents` 的 `ProcessMenu` ▸ `&Ordinal`）：

| 子菜单序号 | 对象名 | 菜单文字 | Hint（原版原文） | 运行时可见 |
|---|---|---|---|---|
| 0 | `MISetOrdinal` | Set ordinal | Assign a given ordinal value to elements (e.g. for sorting the pending queue, etc.) | ✅ |
| 1 | `MISetDifficultyOrdinal` | Set difficulty ordinal | Assign ordinals derived from item difficulty (easier items will get lower ordinals) | ✅ |
| 2 | `MISpreadOrdinals` | Spread ordinals | Spread ordinals equally withing a range among the elements | ✅ |
| 3 | `MIBlendOrdinals` | Blend ordinals | Modify the ordinal order by blending with an order from a subset file | ✅ |
| 4 | `MISetPositionOrdinal` | Set position ordinal | Give elements ordinals equal to the element''s number in the collection | ✅ |
| 5 | `Setpendingordinal1` | Set pending ordinal | Give elements ordinals equal to the element''s position in the pending queue | ✅ |
| 6 | `MIModifyOrdinal` | Modify ordinal | Increase or decrease ordinal numbers that determine element priority | ❌ `Visible = False` |

任务书里说的「六个」漏了 **Set difficulty ordinal**；而 **Modify ordinal 在 19.01 里是隐藏项**
（`Visible = False`），界面上点不到，只能从 DFM + 字符串表确认它存在。

### 5.2 怎么点到菜单（这条路径本身是踩出来的）

右键菜单不是 ProcessMenu，而是：

```
右键 Contents 树 → [18] "Process branch" → 子菜单(19 项) → [7] "&Ordinal" → 子菜单(6 项) → 具体操作
```

* 菜单是**自绘**的，`GetMenuStringW` 返回空；但 Win32 菜单对象还在，
  用 `MN_GETHMENU(0x01E1)` + `GetMenuItemCount/GetMenuItemRect` 可以拿到**每一项的屏幕矩形**，
  于是能精确点击而不必靠 OCR 猜坐标（`session.ps1` 的 `ctx:/menuhover:/menuclick:` 动作）；
* **悬停不会展开子菜单**（实测悬停 "Process branch" 后仍只有 1 个 `#32768` 弹层），
  必须**左键点**父项才展开；
* 点完后原版会在 `reports\` 下写一份操作报告，里面直接写着操作名，
  这是判断「我们点到的到底是哪个操作」的硬证据（见下面每条的截图/报告名）。

### 5.3 实测：三个操作各自改什么

三个实验都用同一个套路：先把 11 个活元素的 ordinal **全部改成 555**（这样任何改动都一眼可见），
再执行操作，再干净退出、逐字节读盘。

| 操作 | 执行前 | 执行后（`+103`） | 副产物 | 结论 |
|---|---|---|---|---|
| **Set ordinal** | 全部 555 | **全部 777** | 无报告（走的是 `TInputDlg` 对话框） | 【实测】把对话框里输入的那个值**原样写给每个被处理的元素** |
| **Set position ordinal** | 全部 555 | **1,2,3,…,11** | `reports\set position ordinals of subset.txt` | 【实测】ordinal = **元素在集合里的序号**（1 起，不是 0 起） |
| **Set pending ordinal** | 全部 555 | **不变（仍 555）** | `reports\set pending ordinals of subset.txt` | 【实测】操作跑了且 `NO ERRORS`，但这个集合里**没有任何元素被改** |

具体证据：

```
# R11  Set ordinal  (对话框里输入 777)
<=  slot 1..11 : 555   8a 00 00 00 c0 0a
=>  slot 1..11 : 777   8a 00 00 00 40 42

# R8   Set position ordinal
<=  slot 1..11 : 555
=>  slot 1:1  slot 2:2  slot 3:3 ... slot 11:11      （正好等于元素序号）

# R10  Set pending ordinal
<=  slot 1..11 : 555
=>  slot 1..11 : 555                                 （逐字节没变）
报告: "Activity: Operation: set pending ordinals of elements" / "NO ERRORS"
```

【实测】三个操作都**只动 `info\ElementInfo.dat` 的 `+103..+108`**：
`priority.sub`、`Outstanding*.sub`、`repetition*` 全都逐字节不变（md5 diff 里只有
`info/ElementInfo.dat` 和 `reports\*.txt`）。

### 5.4 关于 Set pending ordinal「没改任何东西」

【推断】它的定义是「把 ordinal 设成元素在**待复习队列**里的位置」。
但这个副本里 `OutstandingItems.sub=[8,11,4]`、`OutstandingTopics.sub=[9,10,7,6,5,3,2]`
是**上一轮会话留下的队列快照**，而真正的待复习队列是在开始学习时才构建的
（R2 的 Learn 一旦开始，`Outstanding*.sub` 立刻被重写）。所以操作执行时，
「当前待复习队列」是空的 → 没有任何元素被赋新 ordinal，报告照样 `NO ERRORS`。
这条只有【推断】，还需要「先 Learn 起队列、再用 Set pending ordinal」的对照实验才能钉死（见 §7）。

### 5.5 没跑到的四个：静态证据

原版 exe 的字符串表（`work/ordinal/findstr.py`）给了每个操作的**提示语 / 出错信息 / 撤销名**，
足以说明它们做什么、以及在哪一层实现：

| 操作 | exe 里的字符串（文件偏移） | 说明 |
|---|---|---|
| Set ordinal | `6335620 utf16 "Input the ordinal"`、`5422828 "Wrong ordinal: "` | 走 `TInputDlg` 输入一个数；非法值会报 `Wrong ordinal` |
| Spread ordinals | `6369088 "spread ordinals within a range in"`、`6846964 "noSpreadOrdinals"` | 在一个区间内等距铺开 |
| Blend ordinals | `6341160 "Input the blend factor for subset [0..1]"`、`6670968 "Error setting blended ordinal"`、`5634776 "Ordinal and Subset filesize mismatch in SortSubsetFile"` | 先弹框输入 **blend factor 0..1**，再读一个 subset 文件里的顺序来混合；要求 ordinal 表与 subset 文件长度一致 |
| Set difficulty ordinal | `6369020 "set difficulty ordinals of"`、`5518940 "Error computing new ordinal"`、`5523648 "MercyOrdinal<0 in ComputeMercyOrdinals"`、`5523836 "Cannot compute mercy ordinal"` | 由难度（含 mercy ordinal）算出来；`MercyForm`（039_0.dfm）是同一族概念 |
| Set pending ordinal | `6368960 "set pending ordinals of"`、`6683104 "Cannot get tree ordinal"`、`6161756 "Ordinal="`、`6840808 "Ordinal queue size: "` | 用队列位置 |
| Modify ordinal | `6369244 "modify ordinals in"`、`6622125 "ModifyOrdinal"` | 隐藏项，只做增减 |
| 公共 | `6846887..6846997` `noSetOrdinal / noSetPositionOrdinal / noSetPendingOrdinal / noSetDifficultyOrdinal / noSpreadOrdinals / noBlendOrdinals / noModifyOrdinal` | 这 7 个是**撤销/操作名**，再次印证「7 个操作」 |

### 5.6 结论

> **【实测】Ordinal 组的操作全部只写 `info\ElementInfo.dat` 的 `+103..+108`，
> 一个字节都不碰 `priority.sub`**；这与 Priority 组（只重排 `priority.sub`、118 字节记录不动）
> 严格互补，是两条完全独立的轴。
>
> * 【实测】Set ordinal：所有被处理元素 = 对话框里输入的同一个值（555→777）。
> * 【实测】Set position ordinal：ordinal = 元素序号（555→1..11）。
> * 【推断】Set pending ordinal：ordinal = 待复习队列里的位置；队列为空时什么都不改（实测未变）。
> * 【静态】Spread / Blend / Set difficulty / Modify：见 §5.5，分别按区间铺开、
>   按 blend factor 与 subset 顺序混合、按难度推导、按增减量修改。

---

## 6. 结论汇总

| 问题 | 答案 | 证据等级 |
|---|---|---|
| Ordinal 是派生的还是权威的？ | **权威的存储字段**（`ElementInfo.dat` `+103..+108`，6 字节实数）。原版直接读、原样显示，不校验不改回 | 【实测】R1 |
| 改 ordinal 会影响 Priority 吗？ | 不会。`priority.sub` 逐字节不变 | 【实测】R1/R8/R9/R10/R11 |
| Priority 和 Ordinal 哪个决定学习顺序？ | **Priority**。把 ordinal 设成 priority 的完全反序，学习队列仍按 `priority.sub` 走 | 【实测】R2 |
| 影响 Contents 树的顺序吗？ | 不影响，树顺序来自 `contents.dat` 的父子结构 | 【实测】R2 vs R3 截图逐节点相同 |
| 新建元素的 ordinal 规则 | `10000 + 新建前的活元素数`（= 10000 + 新元素序号 − 1），与已有 ordinal 值无关 | 【实测】R3 |
| 六/七个操作各做什么 | 见 §5：Set ordinal 赋常量、Set position 用元素序号、Set pending 用队列位置、Spread 区间铺开、Blend 按 subset 顺序混合、Set difficulty 按难度推导、Modify 增减（隐藏） | 【实测】3 个 + 【静态】4 个 |
| `.Kno` 里有 ordinal 吗？ | 没有。里面是集合统计（Item Burden 1.66667 等）；ordinal 只在 `ElementInfo.dat` | 【实测】R3 |

**一条可以带走的判据**：原版**只在真的有改动时才重写 `ElementInfo.dat`**（R0/R1 打开未改动的
集合，该文件 md5 不变）。所以「文件没变」不能证明「没读」，必须配合界面读数（Element parameters
对话框 / Element Priority 对话框）才能定论。

---

## 7. 没做完 / 下一步

1. **Set pending ordinal 的正面对照**：先在同一个副本里 `Ctrl+L` 起一个真实学习队列，
   再执行 Set pending ordinal，看 ordinal 是否变成 1..N（本次队列是空的，所以没改）。
2. **Spread / Blend / Set difficulty** 三个还需要跑：Spread 会弹区间对话框，
   Blend 要选一个 subset 文件（`Input the blend factor for subset [0..1]`），
   Set difficulty 估计不弹框、直接按难度算。
3. **学习排序的随机化系数**：`collection.ini [Learning] Item Sorting=8 / Topic Sorting=12`
   的确切含义（0..? 的百分比 / 枚举）没解；R2 的结论不依赖它，但要精确复现队列需要它。
4. **Modify ordinal** 在 19.01 里 `Visible=False`，只能静态确认存在。

---

## 8. 复现脚本（全部在 `work/ordinal/`）

| 文件 | 作用 |
|---|---|
| `mk_copy.py` | 从 `C:\supermemo\systems\EXTEST` 做**唯一命名副本**（含 `.Kno`）+ 把 `collection.ini` 里指向 `systems\` 的路径改写到副本 |
| `ord.py` | `dump` / `patch` / `md5` / `diff`：读改写 `+103`，导出 `priority.sub`、`Outstanding*.sub`、文本注册表标题 |
| `session.ps1` | 带护栏的原版驱动器（`shot_orig.ps1` 的护栏 + **干净关闭**）；动作用分号分隔：`shot/contents/expand/params/priority/learn/add/ctx/menuhover/menuclick/type/rawkeys/esc` |
| `run.ps1` | 一把梭：拿 `gui_lock` → 建副本 → patch → 开原版做动作 → 干净关 → before/after md5 diff → 放锁 |
| `findstr.py` | 从 `sm19.exe` 提取含关键词的 ASCII/UTF-16 字符串（§5.5 的来源） |
| `dfm_keys.py` / `dfm_menu.py` | 把 DFM 里的 `ShortCut` 解码成按键、把菜单树按顺序列出来 |
| `logs/` | 每次实验的 `.log`（含每个窗口/控件/菜单项矩形）、`.before/.after` 快照与截图 |

复跑一条（例：R8 的 Set position ordinal）：

```powershell
cd F:\Projects\逆向\work\ordinal
powershell -NoProfile -ExecutionPolicy Bypass -File .\run.ps1 `
  -Name T_ORD_R12 -Reset `
  -Patch '1=555,2=555,3=555,4=555,5=555,6=555,7=555,8=555,9=555,10=555,11=555' `
  -Actions 'ctx:300,177;menuclick:18;menuclick:7;menuclick:4;wait:2;esc'
```

**安全**：`session.ps1` 每次运行都会对 `C:\supermemo\systems` 做前后指纹比对并打印
`verified: C:\supermemo\systems untouched`（本报告 8 次实验全部通过）；
所有实验只在 `C:\sm19probe\T_ORD_R0..R11` 上做；没有改任何 `.pas`；没有 git commit。

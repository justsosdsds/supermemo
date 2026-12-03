# Topic interval 的**真上界**（研究任务 A3 / P0 收尾）

> 日期：2026-12-03 12:10–14:00
> 基线：`0db7895`
> 实验台：`work/topic_bound/`（复用 A2 的 `tbutil.py` / `gui.py` / `sm_afactor.py`；
> 新增 `a3*.py`）+ 原版 `C:\supermemo\sm19.exe` 一次性副本 `C:\sm19probe\TU_*`
> 静态：capstone + pefile 直接读原版 PE（`a3_dis.py` / `a3_rangecheck.py` / …）
> 结论标注：【实测】/【反汇编静态】/【推断】/【未解】

---

## 0. 结论速览

| 问题 | 结论 | 置信度 |
|---|---|---|
| A2「集合只有 12 天寿命」的卡点 | **解释错了**。卡点不是 elapsed/集合寿命，而是 **元素记录 `+18`（上次重复日序号）A2 从来没改过、恒为 1**；Learn 队列的到期判据 = `+18 + interval(+16) ≤ 今天日号(12)` → interval 最多 11。 | **高**【实测】 |
| 「直接把 interval 设成 10000~60000 再 Next repetition」 | **原样不可行**：到期判据方向相反（越大的 interval 越不可能到期），`+18` 是 u16 不能为负。 | **高**【实测+推导】 |
| 真正的绕过办法 | **可以**：运行时把 `today_day` 推大——`FUN_00a73224` 把日号缓存在 `coll+0xc1e`，`FUN_00a71ce4` 用全局 `0xd1d930` 的「1980-01-01 纪元」算日号。把 `0xa7324f` 的 `jne` 改成 `nop,nop`（强制重算）+ 把 `0xd1d930` 改成 `29221 − delta`，就得到 `today_day = 12 + delta`，且**日期换算同步平移、保持一致**。本报告 §5 的矩阵就是这么跑出来的。 | **高**【实测】 |
| **interval 真上界** | **44530 天（约 122 年）**：静态显式常量 `44530.0`（Topic 新间隔函数 `FUN_00a8e788` 的 clamp），GUI 17 个理论超限样本全部落在 44,437–44,603 的抖动带内（44530±~70），**不报错、不回绕、也不到 u16 的 65535**。 | **高**【静态+实测】 |
| u16 65535 有没有被触达 | **没有**。44530 先夹；提交路径还有 `if new>50000 then 50000`（0xa79d2d），之后 `cmp eax,0xffff/RaiseRangeError`（0xa79d40）是**死代码**。 | 高【静态+实测】 |
| **Topic 的 AF 计算上限** | 计算新间隔时 **AF 被夹到 [1.01, 3.0]**（`0xa8e7e3` / `0xa8e7fb`），存储的 `+28` 仍可以是 6.0。⇒ AF=6 时实际乘的是 3.0（GUI：`10922×6 → 32781`，不是 65532）。 | 高【静态+实测】 |
| 另一个硬上限：日号 | **day=32767 能提交，day=32768 立刻失败**（`Error committing topic review data — Range check error`，元素记录不写回；历史行可能已先追加）。day=32768 时 elapsed=32767 仍在有符号 16 位内、`old=5` 的平凡对照也失败 ⇒ 卡的是**日号本身**（signed 16-bit ≤ 32767），不是 elapsed。这使「可重复到的 old」被限制在 ≤ 32766。 | **高**【实测】 |
| 静态：43800 是什么 | **43800 属于 Item/Reschedule，不是 Topic 上界**：`FUN_00943c5c`（`float32 @0x943f64`）只有 `rec[0]==1 (Item)` 分支能到（CommitElement 0xa646f8 → 0xa771dc → 0x944a70 → 0x943c5c）；`int32 0xAB18 @0x9d49f7` 是输入范围对象的 Max。Topic 走 `FUN_00a7993c`，上界是 **44530**。 | 高【静态】 |
| 1825 / 36500 | `1825`：镜像里**没有常量**，只是 Remember 对话框 `TGetIntervalDlg 'Interval [1..1825]'` 的输入上限。`36500`：**镜像里没有**，是我方自造。 | 高【静态】 |
| A2 引用的 `cmp eax,0xffff / RaiseRangeError`（0x8bc7e6） | **归属错了**：在 `FUN_008bc758`，那是 **Auto-postpone 计算器**（同函数引用 `"Interval increase > 200 days"`，VA 0x8bcc6c；由 0x8bccfc 调用），**不是 Topic 重复的 `+16` 写点**。 | 高【静态】 |

---

## 1. 实验方法与护栏

- 每次一份新副本 `C:\sm19probe\TU_<x>` + `<name>.Kno`；`collection.ini` 里指向
  `C:\supermemo\systems` 的路径（含 `Subset=` / `Subset file=`）全部重定向到副本，
  `Branch root := 1`，`Default Element` 指向目标槽。
- 子集文件重写成要测的槽位表（子集是硬约束，A2 已证明）。
- 启动前用 Python 直接改 `info/ElementInfo.dat`：`+12 reps`、`+16 interval`、
  **`+18` 上次重复日序号**、`+20` 上次复习 TDateTime、`+28 AF`(Real48)、
  `+34 ratio`(Real48)、`+40 history 指针`，并同步最后一条 `RepetitionHistory` 行。
- `gui_lock.ps1`（owner=agent-58）互斥；`gui.launch` / 干净 `WM_CLOSE`（`ElementInfo.dat`
  落盘）；每次点击后 `wait_dialog` + 截图；读完 `ElementInfo.dat` / `repetitions.dat` /
  `RepetitionHistory.dat` 再核对。
- 没有改 `units/**.pas`；没有读写 `C:\supermemo\systems` 的集合内容（只读复制 EXTEST /
  ABC.bak_verify）；没有杀外来 `sm19.exe`；没有 `git commit`。

新增脚本：`work/topic_bound/a3_lib`（`a3lib.py`）、矩阵驱动 `a3_matrix.py`、日号标定
`a3_cal.py`、静态 `a3_dis.py` / `a3_xref.py` / `a3_callers.py` / `a3_rangecheck.py`、
排除实验 `a3_hist.py` / `a3_mtime.py` / `a3_kno.py` / `a3_rec.py` / `a3_stats.py` / `a3_ini.py`、
运行时 `a3_hackday.py` / `a3_daylim.py` / `a3_findcoll.py`、`a3_src.py`。

---

## 2. ★ 关键更正：A2 的「12 天寿命」墙其实是 `+18`

### 2.1 证据：A2 的 55 个重复样本，`+18` 全部 `1 → 12`

重读 A2 的 `work/topic_bound/out2/TA_B*.json`，**每个被真正重复的元素 `u18` 都从 1 变成 12**
（12 = 重复当天的集合日号；共 55 条，无一例外，`+14` 不变）。

独立交叉验证：`AUTOPOSTPONE_BALANCE.md` 里 ABC.bak_verify 的 `+0x12 = 13/15` ↔ 2026-11-17/19，
首日 11-05 → 13/15 严丝合缝。所以 **`+18` 是权威的「上次重复日序号」（u16，1-based，
第 0 天 = 集合首日）**；`+20` 只是它的 TDateTime 缓存（原版会自己修/覆盖它，见 A2 §1.3）。

### 2.2 Learn 队列的到期判据

```
next_day = +18 + interval(+16)
到期 ⇔ next_day ≤ today_day
```

A2 的所有样本 `+18 = 1`、`today_day = 12` ⇒ `interval ≤ 11`。
A2 把边界解释成「`+20` 早于集合创建日 / 集合只有 12 天寿命」，**其实是同一个边界的另一种说法**；
elapsed(`+20`) 没有参与（这也与 A2 的 Q3「elapsed 不是自变量」自洽——Q3 里变的是 interval=5 和 elapsed，
`+18` 恒 1，所以真正被改的是 `+16`，结论对、机制解释错）。

A2 的 `Repetition date mismatch ... Expected:` 日期也逐条吻合 `第0天 + (+18−1) + interval`
（例：B2 `Topic #3 Expected 10/27/2031` = 2026-11-22 + 1800，而不是被改成 2021 的 `+20`）。

### 2.3 验证实验（TU_D1）

`first day(记录0 +20) := 1990-01-01`，slots 2/7/9 的 `+16 = 100/13000/14000`、`+18 = 1`：
Learn 里三个元素**一个都没出现**（`Nothing more to learn`），读回 `Outstanding*.sub`
只有小 interval 的旧元素。原因：`1 + 100 > 12`，不到期。

---

## 3. 日号标定与「集合第 0 天」的落盘位置（未解，但排除清单很硬）

### 3.1 today_day = 12

slots 2..11 的 next_day 设成 8..17（`+16=next−1`、`+18=1`），启动后读原版自己写的
队列缓存：`next = 8..12` 在队列，`13..17` 不在 ⇒ **today_day = 12**（TU_CAL1/2 两次，
first day 分别设成 2026-11-22 和 1990-01-01，切点都是 12）。

### 3.2 逐项排除（全部【实测】）

| 实验 | 改动 | 队列切点 | 结论 |
|---|---|---|---|
| TU_CAL2 | 全部元素 `+20`（含记录 0）= 1990-01-01 | 12 | ElementInfo 的 `+20` **不是**日号来源 |
| TU_H1 | **删掉整个 `history/` 目录** | 12 | 历史目录不是 |
| TU_H2/H3 | 加 1990 年的 history 日文件（中/英命名） | 12 | 历史文件名不是 |
| TU_T1 | **全部文件 mtime = 1990-01-01** | 12 | 文件 mtime 不是 |
| TU_KNO1 | `TU_KNO1.Kno` 前 3 个 u32 := 17127 | 12 | `.Kno` 前 3 字段不是 |
| TU_REC1 | `recover/RepetitionHistory.dat` 全部日期 := 1990 | 12 | recover 副本不是 |
| TU_INI1 | `[Learning] Outstanding day := 100` | 12 | ini 缓存不是 |
| TU_ST1 | `stats/*.dat`（4B/天）撑到 60000 天 | 12（见 3.3） | stats 长度不是日号 |

### 3.3 一个漂亮的旁证：「opened with a later date」对话框

把 stats 数组撑到 60000 天后，原版弹（截图 `shots3/TU_ST1_dlg01.png`）：

```
This collection has already been opened with a later date!
Do you want to delete use statistics from future dates?
    Collection: TU_ST1
    Today: 12/3/2026 (Thu)
    Opened on: 3/1/2191 (Tue)          <- first_day + 59999 = 2026-11-22 + 59999
```

即原版眼里的 **first day = 2026-11-22**。把 ElementInfo 里**所有** `+20`（含记录 0）都改成
1990 后，再跑一次（`TU_ST1_f1990`），对话框仍然是 **Opened on: 3/1/2191**
（截图 `shots3/TU_ST1_f1990_dlg01.png`）——**再次证明 first day 不是任何 ElementInfo `+20`**。

### 3.4 静态：日号公式与两个写点

`FUN_00a71ce4`（反汇编 `out3/dis_day.txt`）：

```
day = Trunc(Now − [Midnight shift]/24) − Trunc(*(void**)0xc1d238) − coll[+0x99] + 1
```

`[0xc1d238]` 静态指向 .bss 的 `0xd1d930`；**运行时读出 = 29221.0 = 1980-01-01**（SM 纪元）。
于是要 day=12，`coll[+0x99]` 必须 = 17127（1980-01-01 → 2026-11-22 的天数）。
全 `.text` 扫描：写 `word [reg+0x99]` 只有两处：
`0xa5956f`（`FUN_00a59530`，**新建集合/删除统计 → 把今天当第 0 天**）和
`0x929deb`（**Learning process backup `.LR1` 恢复**解析器，字符串 `Created on` / `FirstDay=`）。
**正常打开时谁写 `coll+0x99` 仍未解**（内存里按 `u16==17127 && coll+0xc1e==12` 也没定位到对象）。

---

## 4. 绕过办法：运行时把 today_day 推大（可行，【实测】）

`FUN_00a73224`（日号缓存函数）反汇编：

```
00a73245  mov eax,[ebp-4]              ; collection
00a73248  cmp dword [eax+0xc1e],0      ; 缓存
00a7324f  jne 0xa732a0                 ; 非 0 -> 直接返回缓存
00a73251  ...  call FUN_00a71ce4       ; 重算，写回 [eax+0xc1e]
```

`FUN_00a71ce4` 的公式（上节）里 `Epoch = *(double*)0xd1d930`。因此：

```
补丁 1：0xa7324f 的 `75 4f` (jne) → `90 90` (nop,nop)   ; 强制每次都重算
补丁 2：0xd1d930 的 double 29221.0 → 29221.0 − delta
⇒ today_day = 12 + delta
而且 date(day n) = Epoch + coll[+0x99] + n − 1，日期换算同步 −delta，保持一致
```

用 `OpenProcess(PROCESS_VM_WRITE|…)` + `VirtualProtectEx` + `WriteProcessMemory` 在
**自己的** sm19 进程里打这两个补丁（`a3_matrix.py`），然后照常点 `Next repetition`。

另外还试过：把队列缓存 `Outstanding*.sub` 手工写成目标槽、`Outstanding day := 12`
（TU_CACHE1）。缓存文件保住了，但 **Learn 进入会话时会自己重算到期**，
仍然 `Information: Nothing more to learn` ⇒ 这条路不通，必须改日号。

---

## 5. ★ 实测矩阵（`a3_matrix.py`，day 由 delta 控制）

> 约定：`expected = Round(old × AF)`；`new` 是重复后读回的 `+16`；
> `ratio` 是读回的 `+34`（= new/old）。每个 case 一份新副本、一次干净退出。
> `u18` 列确认重复确实提交（`+18 := today_day`）。

### 5.1 Case C（day = 20012，slots 2/3 是 Topic）

| slot | old | AF | expected | **new** | ratio | 提交 |
|---|---|---|---|---|---|---|
| 2 | 10000 | 1.5 | 15000 | **15012** | 1.5012 | ✅ |
| 3 | 10922 | 6.0 | 65532 | **32781** | 3.0014 | ✅（r≈3，非线性 6） |

### 5.2 Case F（day = 32767，AF=1.5/1.8，线性区间扫描）

| slot | old | AF | expected | **new** | ratio |
|---|---|---|---|---|---|
| 2 | 10000 | 1.5 | 15000 | **14982** | 1.4982 |
| 3 | 15000 | 1.5 | 22500 | **22488** | 1.4992 |
| 5 | 20000 | 1.5 | 30000 | **30026** | 1.5013 |
| 6 | 25000 | 1.5 | 37500 | **37478** | 1.4991 |
| 7 | 30000 | 1.5 | 45000 | **44521** | 1.4840 |
| 9 | 32766 | 1.5 | 49149 | **44534** | 1.3592 |
| 10 | 32766 | 1.8 | 58979 | **44542** | 1.3594 |

**⇒ `new = Round(old×AF)+J`（J≈±30）在 old ≤ 25000、AF ≤ 1.8 时成立；
理论值再大就被夹到 ≈44,5xx。**

### 5.3 Case E（day = 32767，AF=1.5~6，冲 u16）

| slot | old | AF | expected | **new** | ratio |
|---|---|---|---|---|---|
| 2 | 5 | 1.5 | 8 | **7** | 1.40 |
| 3 | 30000 | 1.8 | 54000 | **44603** | 1.4868 |
| 5 | 32766 | 1.8 | 58979 | **44437** | 1.3562 |
| 6 | 32766 | 6.0 | 196596 | **44500** | 1.3581 |
| 7 | 32766 | 4.0 | 131064 | **44551** | 1.3597 |
| 9 | 32766 | 2.0 | 65532 | **44496** | 1.3580 |
| 10 | 32766 | 1.5 | 49149 | **44510** | 1.3584 |

**⇒ AF=1.5/1.8/2.0/4.0/6.0 的 new 全部落在 44,437–44,603**：与 AF 无关、与 old 关系也很弱
（30000 与 32766 都在 44.4k–44.6k）。这是一个**对结果的夹取**，不是 AF 乘出来的。

### 5.4 Case H（day = 32767，用线性区 AF 精确逼近 65535）

| slot | old | AF | expected | **new** | ratio |
|---|---|---|---|---|---|
| 2 | 32766 | 2.00 | 65532 | **44533** | 1.3591 |
| 3 | 32766 | 2.05 | 67170 | **44503** | 1.3582 |
| 5 | 32766 | 2.20 | 72085 | **44544** | 1.3595 |
| 6 | 32766 | 1.80 | 58979 | **44592** | 1.3609 |
| 7 | 30000 | 2.20 | 66000 | **44522** | 1.4841 |
| 9 | 32766 | 1.50 | 49149 | **44528** | 1.3590 |
| 10 | 10000 | 2.00 | 20000 | **20055** | 2.0055（线性 ✓） |

**⇒ 即使理论上 `old×AF = 65532`（只差 3 就到 u16 上限）或 67170/72085，结果都被夹到 ≈44,5xx。
u16 的 65535 在重复路径上根本到不了；没有回绕、没有弹框、没有报错。**

### 5.5 Case G（day = 20012，验证夹取与 day 无关）

| slot | old | AF | expected | **new** | ratio |
|---|---|---|---|---|---|
| 2 | 20011 | 6.0 | 120066 | **44523** | 2.2249 |
| 3 | 15000 | 6.0 | 90000 | **44493** | 2.9662 |
| 5 | 10922 | 6.0 | 65532 | **32781** | 3.0014 |
| 6 | 10000 | 1.5 | 15000 | 15040 | 1.5040 |
| 7 | 20011 | 1.8 | 36020 | **36038** | 1.8009（线性 ✓） |
| 9 | 16383 | 2.0 | 32766 | **32776** | 2.0006（线性 ✓） |
| 10 | 10922 | 1.5 | 16383 | 16441 | 1.5053 |

**⇒ 夹取值在 day=20012 与 day=32767 下都是 ≈44,5xx（与日号无关，是 interval 的硬上限）。
old=10922×3=32766 没到夹取点，所以给 32781（r=3.001）⇒ 确认 AF=6 分支的 r≈3，
且在没触发上限时是真的 3 倍。**

### 5.6 8 格任务矩阵的「实测 vs 预期」

| 任务格 interval | AF | 预期 raw | **实测 new** | 落在哪里 |
|---|---|---|---|---|
| 10000 | 1.5 | 15000 | **14982 / 15012 / 15040** | 正常（线性） |
| 40000 | 1.5 | 60000 | **测不到**（day>32767 提交报错，见 6） | — |
| 43000 | 1.5 | 64500 | **测不到** | — |
| 43700 | 1.5 | 65550 | **测不到** | — |
| 50000 | 1.5 | 75000 | **测不到** | — |
| 60000 | 1.5 | 90000 | **测不到** | — |
| 40000 | 2.0 | 80000 | **测不到** | — |
| 20000 | 6.0 | 120000 | **44493~44523（等价格）** | **夹到 ≈44.5k** |

> 4 万以上的格进不了队列（见 6 的 day 上限），但 **15000 格正常、等价的大值格全部证明
> “理论值再大也夹到 44530”**。所以任务矩阵的答案可以由 5.2–5.5 外推：
> `new = min(算法值, 44530)`（AF 先被夹到 ≤3.0）。

### 5.7 Case J（day=101，抖动标定：old=100，AF=1.01，7 个 Topic）

| slot | 2 | 3 | 5 | 6 | 7 | 9 | 10 |
|---|---|---|---|---|---|---|---|
| **new** | 101 | 101 | 101 | 101 | 101 | **104** | 101 |
| J = new−101 | 0 | 0 | 0 | 0 | 0 | **+3** | 0 |

⇒ 6/7 的抖动被取整吞掉（J=0），1/7 取到 +3；**全部 `new ≥ old+1`**。
同进程 7 个元素的 `AF'` 全部 1.01→**1.011**（A2 的 +0.001 现象 7/7 复现）。
静态侧用这条把 `FUN_00948090` 的抖动包络夹到 {101,102,103}，实测 104 超出 1 天，
记为抖动小项的【未解】（不影响 44530 上界）。

---

## 6. 另一个硬上限：today_day > 32767 时提交直接失败【实测】

- Case I（day = **32768**）：slots 的 old=5 / 10000 / 20000 / 25000 **全部没提交**，
  每次点 Next repetition 都弹 `Error committing topic review data / Range check error`
  （截图 `shots3/TU_MXI_dlg03.png`），元素记录 `+12/+16/+18` 全不变。
- Case E/F/G/H（day = **32767**）：全部提交成功（含 old=5 的平凡对照）。
- Case D（day = 37001）/ Case A（day = 43701）：同样全部失败（含 `old=5, AF=1.5` 的对照）。

⇒ **提交路径里有一个带符号 16 位（≤32767）的范围检查，卡的是“日号”本身**：
day=32768 时 elapsed = day−1 = 32767 仍在 SmallInt 范围内、平凡元素 old=5 也失败；
这一轮与 day=32767 相比**只改了日号这一个值**。⇒ **today_day 必须 ≤ 32767**，
工程含义：**可重复到的 `old` 被限制在 `day−1 ≤ 32766`**。这也解释了为什么
`old=40000/50000/60000` 的格在 GUI 里永远跑不出来——不是“字段装不下”，
而是“日号的 16 位有符号范围先炸”。

**注意提交是“半提交”**：matrixA（day=43701）里元素记录没变，但
`RepetitionHistory.dat` 确实追加了行（elem 2/3、rep 11、when=2026-12-03、actual=43700）。
即顺序是：先追加历史行 → 再抛 Range check 中断元素记录写回。

---

## 7. 静态：Topic 新间隔的计算与写回（与 agent-60 的静态报告交叉验证）

> 本节静态结论来自同日并行的静态分析（`TOPIC_UPPER_BOUND_STATIC.md`，agent-60），
> 与我的 GUI 数据逐格吻合；两边的地址/常量都复核过。

### 7.1 真正的上界常量：**44530.0**（不是 43800，也不是 65535）

Topic 的新间隔由 `FUN_00a8e788` 计算（`CommitElement` 0xa646f8 里 `rec[0]==0` 的 Topic 分支
→ `FUN_00a7993c` → `FUN_00a8e788`）：

```
old := movzx word [rec+0x10]        ; +16，无符号读
AF  := Real48→Double([rec+0x1c])    ; +28
if AF > 3.0  then AF := 3.0         ; 0xa8e7e3 fcomp f32[0xa8e998]=3.0
if AF < 1.01 then AF := 1.01        ; 0xa8e7fb fld tbyte[0xa8e99c]=1.01
v := (old=0) ? AF*AF*AF : old*AF
if v > 44530.0 then v := 44530.0    ; ★ 0xa8e84d fcomp f32[0xa8e9a8]（double 0x40E5BE40_00000000 同值）
new := Round(v)
new := Round(FUN_00948090(delta, new))   ; 随机抖动
if new <= old then new := old+1     ; 保增长
```

- **44530** 在镜像里三处独立出现：f32 `0xa8e9a8`（唯一引用在本函数）、int `0xADF2`
  @`0x924a9e`（`FUN_00924a34` 把参数夹到 [0,44530]，提交路径 0xa79acc/0xa79b5b 调用）、
  f32 `0x7c6244`（通用夹取 `FUN_007c61c4`）。
- 之前脚本扫数据段没找到 44.5k，是因为它是 **44530**（不是 44500），且 `0xADF2` 是指令立即数。
- **Topic 的 AF 在计算时被夹到 [1.01, 3.0]**（存储的 `+28` 仍可以是 6.0）：
  这解释了 GUI 里 `old=10922, AF=6 → 32781`（3×10922=32766 + 抖动），而不是 65532。

**GUI 交叉验证**：17 个理论值超限的样本全部落在 **44,437–44,603**（44530±~70 的抖动），
包括理论 65532 / 67170 / 72085 / 131064 / 196596 全部被夹；`old=10922, AF=6` 未被夹时
给 32781（=3×old 的路径）。与静态常量**完全一致**。

### 7.2 提交路径：+18 的有符号 16 位转换（Range check 的真正来源）

`FUN_00a7993c` 整个套在 SEH 里，handler 在 0xa79e06：`mov eax,0xa7a018`
（UTF-16 `"Error committing topic review data"`）+ `call 0xb89e7c`（用异常文本 "Range check error"）。
真正抛错的是 **0xa79c13**：

```
call FUN_00a73224            ; eax = today_day
add  eax, 0x8000
cmp  eax, 0xffff
jbe  ok
call 0x40a4cc                ; RaiseRangeError
ok: add  eax, 0xffff8000
mov  word [rec+0x12], ax     ; +18 := today_day（按 SmallInt 写）
```

判据 = **today_day > 32767**。⇒ 与 GUI 的 I 组精确吻合：day=32767 全过、day=32768/37001/43701 全炸。
旁证：日期修复路径 0x93f04d `cmp ...,0x7FFE` 把日号夹到 32766（`TU_HACK60000` 里 `+18=32766` 的来源），
0x93efe0/0x940019 用 **movsx** 读 `+18`。

### 7.3 `+16` 的写回点与顺序（`FUN_00a7993c`）

```
new := param3; if new<0 then new := FUN_00a8e788(rec, coll[+0x1253])
... reps+1, +18 := today（上面的有符号转换）
... AF' := FUN_009458d4(AF, new, old, param4); ratio := new/old（≤1 → 1）
if new > 50000 then new := 50000       ; 0xa79d2d  cmp ...,0xC350
if new > 0xffff then RaiseRangeError   ; 0xa79d40  ← 死代码（50000 < 65535）
mov  word [rec+0x10], ax               ; ★ 0xa79d4c  真正的 +16 写点
FUN_00a53050(coll, slot, rec)          ; 118B 写回内存块
FUN_00a5f918(...)                      ; 排程
```

⇒ **`+16` 按无符号读/写**（`movzx` + `cmp 0xffff`），`+18` 按有符号（`movsx` / `add 0x8000` 转换）。
65535 检查永远走不到；真实上界先被 7.1 的 44530 夹。

### 7.4 43800 的归属：**Item/Reschedule，不是 Topic**

`FUN_00943c5c`（0x943ec1 `fcomp f32[0x943f64]=43800.0`）只有 Item 分支能到：
`CommitElement`（0xa646f8）按 `rec[0]` 分叉，`==1 (Item)` → `FUN_00a771dc` → `FUN_00944a70`
（唯一调用点 0xa77239）→ `FUN_00943c5c`；`==0 (Topic)` → `FUN_00a7993c`。
Topic 的 Next repetition 另有直接入口 `FUN_00b15010` → `FUN_00a7993c(..., -1, ...)`，
`-1` 才触发 `FUN_00a8e788` 计算。所以 **43800 是 Item/Reschedule 的 clamp，不是 Topic 上界**。
`int32 0xAB18`（0x9d49e8/0x9d49f7 写对象 `+0x3fc` 当 Max 夹 `+0x3f4`）也是输入范围对象，
不是字段上限。

### 7.5 1825 / 36500

- **1825**：镜像里**没有 float/double**；有 362 处 int32 立即数 `0x721`，抽查都是
  **1825 项数组的下标边界**（5 年日统计数组）与 Remember 对话框 `Interval [1..1825]` 的输入上限，
  **不是任何字段的调度上限**。
- **36500**：镜像里 int/float/double 全无 —— 是我方自造，删掉。

### 7.6 A2 引用的 0x8bc7e6 属于 Auto-postpone

`FUN_008bc758`（由 `0x8bccfc` 调用）里 `elapsed = max(today−+18, +16)`，按 Topic/Item 分叉做
`new = elapsed + Random(J)` 一类运算，同一函数在 `0x8bcc6c` 引用 UTF-16
`"Interval increase > 200 days"`。这是 Auto-postpone，不是 `+16` 的写点；A2 §2.4 误归属。

### 7.7 抖动 `FUN_00948090` 与「保增长」

- 静态形式：`result = base + a*C2*exp(1-C1*u)/50`，`u=Random()/2`，符号随机，`a<=100`
  → 静态幅度 ±[21.9,59]；实测极值 ±93/+73 略大，说明还有一个小项未分离【未解】。
- **GUI 小间隔标定（Case J，day=101，old=100，AF=1.01，7 个 Topic）**：
  `new = 101, 101, 101, 101, 101, 104, 101`（6/7 的 J=0，1/7 的 J=+3），
  全部满足 `new >= old+1`。同进程 7 个元素的 `AF'` 全部 1.01→**1.011**（A2 的 +0.001 现象复现 7/7）。

---

## 8. 回答问题清单

1. **溢出的表现**：不是夹到 65535、不是回绕、不是报错——是**显式夹到 44530 天**
   （静态常量 `44530.0`，GUI 17 个样本落在 44,437–44,603 的抖动带内）。
   在能到达的路径上，`+16` 的 u16 上限（65535）**从未被触达**（0xa79d40 是死代码）。
2. **弹框原文**：没有“interval 溢出”弹框。唯一的提交错误是
   `Error committing topic review data / Range check error`，只在 **day > 32767** 时出现
   （+18 的 SmallInt 转换，0xa79c13）；另有 `Error displaying repetition data / Range check error`
   只在 epoch 被单独改动、日期自相矛盾时出现（`TU_HACK60000_dlg02.png`）。
3. **`+16` 写入前有没有范围检查**：有，但都不可达——`0xa79d2d` 先 `>50000→50000`，
   `0xa79d40` 的 `cmp eax,0xffff / RaiseRangeError` 是死代码（50000<65535）；
   真正生效的是 7.1 的 `44530` 夹取和 `AF<=3.0` 夹取。
   A2 引用的 `0x8bc7e6` 在 Auto-postpone 里（误归属）。
4. **1825 / 43800 是否只是对话框范围**：`1825` 是（+ 5 年统计数组下标）；
   `43800` 既是 Reschedule 输入范围、也是 **Item** 调度器的 clamp，**与 Topic 无关**；
   36500 不存在。

---

## 9. 对 `smrealfactor.TopicNominalInterval` 的建议（本轮不改 `units/`）

```pascal
{ 1) 36500 无任何证据，删掉。 }
- if Result > 36500 then Result := 36500;

{ 2) Topic 新间隔真实上界 = 44530（静态常量，实测 17 样本吻合）。 }
+ const SM_TOPIC_INTERVAL_MAX = 44530;
+ if Result > SM_TOPIC_INTERVAL_MAX then Result := SM_TOPIC_INTERVAL_MAX;

{ 3) 乘法用的 AF 在原版 Topic 路径里被夹到 [1.01, 3.0]（存储值可以是 6.0）。 }
+ if AAF > 3.0  then AAF := 3.0;
+ if AAF < 1.01 then AAF := 1.01;

{ 4) 保增长：原版在算出 new 后有 if new <= old then new := old+1。 }
+ if Result <= OldInterval then Result := OldInterval + 1;
```

理由与边界：

- `36500` 是我们自造的，删掉零风险。
- `43800` 是 **Item/Reschedule** 的 clamp（`FUN_00943c5c` 仅 Item 分支可达），
  **不要**把 Topic 实现改成 43800 —— Topic 是 **44530**。
- `AF` 上限 6.0 是**存储**上限（A2 的观测）；但 **Topic 计算新间隔时只用到 ≤3.0**。
  我们的实现若直接用 6.0 会系统性偏大（本轮 GUI：`10922×6` 原版给 32781，不是 65532）。
- 「day > 32767 提交失败」属于**日号的 16 位有符号范围**（day=32767 OK / day=32768 失败），
  不是 interval 字段，复刻时**不要**把 interval 也加上 32767 上限（原版能存 44530~44603 的 interval）。
- `new ≤ old → old+1` 这条在原版 0xa8e8f0 附近，本轮 Case J 验证 7/7 成立。

---

## 10. 未解 / 明确排除

| 项 | 状态 |
|---|---|
| 夹取常量 | **已解：44530.0**（静态 3 处常量；GUI 17 样本 44,437–44,603 吻合） |
| 44,500 与静态 43800 的关系 | **已解：不是同一条** —— 44530=Topic；43800=Item/Reschedule |
| 抖动小项（`FUN_00948090` 的 a 取 4 还是 4–6；实测 104 超出静态包络 103 一天） | **未解**（不影响 44530） |
| 集合第 0 天的落盘位置 / 正常打开时谁写 `coll+0x99` | **未解**（§3 的 10 项排除 + 静态只有 2 个写点） |
| day > 32767 时那个 Range check 卡“日号”还是“elapsed” | **已分离：卡日号**（day=32768→失败，elapsed=32767 在范围内；day=32767→成功） |
| u16 65535 的真实写入行为（夹取/报错/回绕） | **不可达**：44.5k 夹取先挡住；A2 的静态线索归属错误 |
| 「A2 的 elapsed ≤ 11 是集合寿命」 | **排除**（真因是 `+18` 恒 1） |
| 「直接设大 interval 就能绕过」 | **排除**（到期判据方向相反） |
| 「Outstanding 缓存能绕过到期」 | **排除**（Learn 自己重算，`Nothing more to learn`） |
| 「1825 是字段上限」 | **排除**（只是 Remember 对话框输入范围） |
| 「36500 是原版上限」 | **排除**（镜像无此常量） |
| 「+16 写点是 0x8bc7e6 的 RaiseRangeError」 | **排除**（那是 Auto-postpone） |

---

## 11. 复现

```powershell
$py = "C:\Users\25335\AppData\Local\Programs\Python\Python312\python.exe"
cd "F:\Projects\逆向\work\topic_bound"

# 日号标定（两次启动）
& $py a3_cal.py

# 排除「集合第0天」的落盘位置
& $py a3_hist.py ; & $py a3_mtime.py ; & $py a3_kno.py 1 ; & $py a3_rec.py 1 ;
& $py a3_stats.py 1 ; & $py a3_ini.py 1

# ★ 运行时日号补丁 + 矩阵（每格一份新副本、一次干净退出）
& $py a3_matrix.py C    # day=20012
& $py a3_matrix.py E    # day=32767, AF 1.5~6 冲 u16
& $py a3_matrix.py F    # day=32767, 线性扫描 old=10000..32766
& $py a3_matrix.py G    # day=20012, 夹取与 day 无关
& $py a3_matrix.py H    # day=32767, 线性 AF 精确逼近 65535
& $py a3_matrix.py I    # day=32768, 验证日号 signed-16 上限（全部失败）
& $py a3_matrix.py J    # day=101, old=100/AF=1.01, 抖动标定（7 个 Topic）
& $py a3_matrix.py A    # day=43701, 观察 Range check（全部失败）
& $py a3_daylim.py 32756

# 静态
& $py a3_dis.py 943c5c ; & $py a3_dis.py a71ce4 ; & $py a3_rangecheck.py
& $py a3_callers.py a73224 943c5c
```

原始数据：`work/topic_bound/out3/matrix_*.json`、`out3/*_console.txt`、
`shots3/TU_MX*.png`（每步元素窗口 + 每个对话框截图）、
副本 `C:\sm19probe\TU_MX{C,E,F,G,H,A}`、`TU_CAL1/2`、`TU_H1/2/3`、`TU_T1/2/3`、
`TU_KNO1`、`TU_REC1`、`TU_INI1`、`TU_CACHE1`、`TU_DYN1`、`TU_SRC`、`TU_HA*`。

# SuperMemo 19 — Remember / Schedule / Queue 字段级差异报告（第三层 L3-1）

日期：2026-12-01 → 2026-12-02（实验跨了午夜）
负责：agent-28
方法：**同源冻结副本 + 原版 GUI 单命令 + 逐字节 diff**（不反汇编；DFM 只作入口旁证）
边界：所有实验都在 `C:\sm19probe\T_*` 新副本上做；`C:\supermemo\systems` 每次实验前后做 1646 文件指纹校验（0 变化）；没改任何 `.pas`；没 git commit。

---

## 0. 结论速览

| # | 结论 | 置信度 |
|---|---|---|
| 1 | 命令入口：`Remember`=Ctrl+M(16461)/`MIRememberClick`；`Reschedule`=Ctrl+J(16458)/`MIJumpIntervalClick`；`Remember extract`=Alt+X(32856)/`MIRememberExtractClick`；`Schedule extract`=Shift+Alt+X(41048)/`MIScheduleExtractClick`；`Queue extract`=无快捷键/`MIQueueExtractionClick` | 【实测】DFM 原文 |
| 2 | **Remember 对「已排程」元素：无对话框，直接把元素打回 pending**：`+1` 1→0、`reps(+12)` 1→0、`interval(+16)` 1→0、`ratio(+34)` →0；Item 还额外 `AF(+28)` 3.92→**3.0**；同时追加 1 条 39B history、`repetitions.dat[i]`→0、`workload.dat` 当日 topic/item 计数 −1、写 `info/intact.dat` | 【实测】§3.2/§3.3 |
| 3 | **Remember 对「pending」元素（reps=0）：弹 `TGetIntervalDlg "Interval [1..1825]"` 问首次间隔（默认 1），确认后完整排程**：`+1`→1、reps→1、interval=N、ratio=N、`+20`=now、`+40`=新记录下标、history 一条(rep=1)、`repetitions.dat=N+1`、workload 到期日+1、priority→队尾。N=5 时 Topic AF 1.181475→1.22434375，Item AF 3.0→3.72 | 【实测】§3.4/§3.5 |
| 4 | **Reschedule(Ctrl+J) = 只改 interval + 排程，不改 AF**：弹 `TGetIntervalDlg "Interval [1..43800]"`（Interval 框 + Date 框 + 月历，默认 1 天 = 明天）；输入 10 → `interval(+16)`→10、`ratio(+34)`→10.0、`+49`/`+53` 置 1；`repetitions.dat[i] = interval+1`；元素被移到 `priority.sub` **队尾** | 【实测】§4 |
| 5 | **Queue extract = 只建元素、不排程**：新 Topic 元素 `reps=0/interval=0/ratio=0/+1=0`，`+40`(history 指针)=0；**不动** `repetitions.dat` / `workload.dat`；只更新 `priority.sub`、`contents.dat`、`Text` 注册表、源元素 HTM、`info/intact.dat` | 【实测】§5 |
| 6 | **Remember extract = 建元素 + 立即排程**：新 Topic `reps=1 / interval=3 / AF=1.52224387 / ratio=3.0`，写 2 条 history（一条 11/30 的 synthetic + 一条 now），`repetitions.dat[new]=4`，`workload` 当日 topic+1 | 【实测】§6 |
| 7 | 本环境下 **Schedule extract 的结果与 Remember extract 逐字段相同**（只差 priority 插入位置/时间戳），未观察到排程对话框 | 【实测/受限】§6.3 |
| 8 | `+40 u32` **不是元素 ID**，而是「该元素下一次 history 记录的下标」（= 最后一条记录下标+1）。任务给的字段表这一项要修正 | 【实测】§3.7 |
| 9 | `repetitions.dat[i]` = **interval+1**（=距下次重复还有几天），不是模糊的"pending 重复数"；Remember 把元素打回 pending 时清 0 | 【实测】§4.4 |
| 10 | pending 状态**不靠** `Outstanding*.sub`：后者是派生缓存，统计清空后原版直接把它删掉且不重建；pending = 元素记录里 reps/interval/ratio=0 且 `repetitions.dat`=0 | 【实测】§5.4 |

> ⚠ **环境警告（影响所有绝对数值）**：动手时 `EXTEST` 的日期已经不自洽（`[Stats] Day=9`、`[Learning] Outstanding day=10`，原版认为该集合"opened on 12/10/2026"，比机器日期 12/1 晚 9 天）。原版每次打开都强制"删除未来统计"（见 §2），`stats/*.dat` 被清成 4 字节，A-Factor/interval 分布矩阵为空 → 调度时刷 4~5 条 `Error!`（`Wrong A-Factor distribution in category #8` 等）。**因此凡是涉及 AF/首次间隔的具体数值都要打折扣；字段"被写到了哪里"是可靠的，"写成多少"要等干净统计环境复核。**

> 标注规则：**【实测】** = 两边原始字节可查（快照在 `work/cmd3/snaps/`）；**【推断】** = 由实测行为反推；**【受限】** = 实测到了，但环境不干净或只覆盖一种输入。

---

## 1. 方法、护栏与工具

### 1.1 冻结源
`C:\supermemo\systems\EXTEST`（130 文件、13 槽位）先整体复制成 `C:\sm19probe\PRIS` 并校验 130 文件逐一 sha256 相同。之后**所有副本都从 PRIS 复制**，保证起点逐字节一致（不受后续别人改 EXTEST 影响）。

### 1.2 四道护栏（每跑必过）
1. 副本 basename 必须唯一，且不与 `C:\supermemo\systems\*.Kno` / `supermemo.ini` 里注册过的集合重名；
2. 拒绝任何 `C:\supermemo\systems` 下的路径；
3. 启动后必须出现 `<父目录>\<副本名>.Kno`，否则视为"原版打开了别的集合"，立刻 kill；
4. 实验前后比对 `C:\supermemo\systems` 全量指纹（1646 文件，size+mtime_ns），有任何变化直接抛错。本轮 10+ 次实验全部 `[guard] C:\supermemo\systems untouched`。

### 1.3 干净退出
`WM_CLOSE` 给 `TElWind` + `TApplication`，处理退出时弹出的对话框，等进程 rc=0。**`info/ElementInfo.dat` 只在干净退出时落盘**（kill 只留即时追加的 `RepetitionHistory.dat`）——本轮所有用例 rc=0。

### 1.4 快照与 diff
每次用例结束把整个集合目录复制到 `work/cmd3/snaps/<CASE>_after/`，并生成 sha256 索引 + 解析后的 `_state.json`。diff 工具 `work/cmd3/cmp.py` 会把噪声文件（`reports/*`、`stats/time*`、`temp/*`、`history/*`、空注册表）单列，只详细展开 `ElementInfo.dat`、`repetitions.dat`、`priority.sub`、`Hist` 等命令相关文件。

### 1.5 命令入口自动化（实测可用）
- 元素级命令：焦点给 `TElWind`，`keybd_event` 发真按键（VCL 不认 PostMessage 的按键）。
- 跳元素号：`Ctrl+G` → `TInputDlg "Element number"`（输入控件是 **TMemo 不是 TEdit**，Enter 会被当成换行，必须点工具栏左上角按钮）。
- 组件命令：右键正文 → `#32768` 弹出 `ComponentMenu`（第一项 `Reading`）→ `Down,Right,Down×n,Enter`。Reading 子菜单顺序：`Remember extract / Schedule extract / Queue extract / Task extract / - / Remember cloze ...`。
- **坑**：所有坐标必须 DPI-aware（屏幕 2560×1440@125%；非 DPI-aware 进程 `GetWindowRect` 返回逻辑像素，点击会偏移）。

---

## 2. 环境：启动对话框与"统计清空"噪声

### 2.1 两个启动对话框（DPI-aware 截图原文）

| # | 文本 | 按钮 |
|---|---|---|
| ① | `This collection contains old statistics / Those statistics will now be deleted / Do you want to delete?`（400×147） | Yes/No/Copy/Cancel |
| ② | `This collection has already been opened with a later date! / Do you want to delete use statistics from future dates? / Collection: T_xxx / Today: 12/1/2026 (Tue) / Opened on: 12/10/2026 (Thu)`（465×185） | Yes/No/Copy/Cancel（按钮更宽） |

**行为矩阵（实测）**：

| 操作 | 结果 |
|---|---|
| ①Yes | 继续；`stats/*.dat` 截成 4 字节、`info/Outstanding*.sub` 删除、`[Stats] Day`→1 |
| ①No → ②Yes | 同上（统计照样被删空） |
| ①No → ②No | ②换新 hwnd 再弹，**死循环** |
| ①No → ②Cancel | 同样死循环 |

→ 对本集合 **只有"删统计"这一条路**。这是集合日期数据被历史实验改坏的后遗症，不是命令造成的。

### 2.2 对照跑（T_BASE_Q：只打开 + 干净退出，不执行命令）
相对"打开前"快照的变化（= 命令 diff 时必须扣掉的噪声）：

| 文件 | 变化 |
|---|---|
| `info/ElementInfo.dat` | **0 字节变化**（13 槽位全同） |
| `info/Outstanding*.sub` | **被删除**（不重建） |
| `stats/*.dat` | 40B→4B（统计清空） |
| `collection.ini` | `[Learning] Outstanding day` 10→1、`[Stats] Day` 9→1、若干 Burden/Time |
| `history/*.sub`（旧的）| 删除；`history/2026/12 (Dec)/Dec 01, 2026.sub` 是执行命令时才新建的 |
| `registry\Comment|Font|Image|...` | 空注册表文件被删除（64→0 个文件） |
| `temp/Element#7-Component#1.htm` | 删除/重建（SM 的渲染临时文件） |
| `reports/Collecting retention data.txt` | 追加报告 |

**关键**：对照组 `ElementInfo.dat` 完全不变 → 后面任何 `ElementInfo` 变化都能归因到命令本身。

### 2.3 环境产生的错误日志（所有调度命令都有）
```
Wrong A-Factor distribution in category #8
Wrong interval distribution
Wrong repetition distribution for category #1
Topic Burden=-1.0000000000
Element count at #1 greater than element total .. Descendants total: 9 .. Collection total: 1
```
前 4 条是空统计矩阵导致的；最后一条是集合本身的树计数不一致（extract 类命令触发）。**它们不阻止字段落盘**（见下），但会让"算出来的数值"不可信。

---

## 3. Remember（Ctrl+M，元素级）

### 3.1 入口
DFM `work/dfm_json/023_0.json`：`ElementMenu > Learning > Re&member`，`ShortCut=16461`(Ctrl+M)，`OnClick=MIRememberClick`，Hint=`Memorize the element and introduce it into the learning process`。
`TElWind.PopupMenu=ElementMenu`。

### 3.2 实测 A：已排程的 Topic #7

起点（PRIS）：`+1=01, reps=1, interval=1, AF=1.181475, ratio=1.0, +40=9`。
操作：焦点 `TElWind` → `Ctrl+M` → 弹出 `TMsgDialog "Error!"`（A-Factor 错）→ OK → 干净退出。

`info/ElementInfo.dat` slot 7（1534B 全同，只有这 5 处变）：

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +1 | 状态字节 | `01` | **`00`** |
| +12 | reps | 1 | **0** |
| +16 | interval | 1 | **0** |
| +34 | ratio（Real48，=本次间隔/上次间隔） | 1.0 | **0.0** |
| +40 | history 指针 | 9 | **16**（=新追加记录下标15+1） |
| — | AF(+28)=1.181475 / when(+20) / title / FI(+48)=10 | 不变 | 不变 |

其它写入：

| 文件 | 变化 |
|---|---|
| `info/RepetitionHistory.dat` | 585→624（+1 条 39B）：`07 000000 | 02 0000 | 00 00 | 01 00 | 0b3a831bbfa2e640(=now) | 85425c13a53a0d | 0d | ffff | 05000000 | ...0309 | 00 0000ff`（id=7, rep=2, +24=0x0d=13, +25=0xffff, +27=5） |
| `info/repetitions.dat` | `[0,2,7,4,2,2,2,2,5,5,4,0,0]` → index 6: **2→0** |
| `info/workload.dat` | day1 的 u16 topic 计数 4→3 |
| `info/intact.dat` | **新建** `07 00 00 00`（元素 7） |
| `history/2026/12 (Dec)/Dec 01, 2026.sub` | **新建** `07 00 00 00` |
| `info/Outstanding*.sub` | 仍是"不存在"（上个阶段被删），未重建 |

### 3.3 实测 B：已排程的 Item #4

起点：`+1=01, reps=1, interval=3, AF=3.92, ratio=3.0, +40=6`（`Ctrl+G→4` 跳转，窗口标题含 `[.]` 可确认是 Item #4）。

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +1 | 状态字节 | `01` | **`00`** |
| +12 | reps | 1 | **0** |
| +16 | interval | 3 | **0** |
| +28 | AF | 3.92 | **3.0** |
| +34 | ratio | 3.0 | **0.0** |
| +40 | history 指针 | 6 | **16** |

其余：+1 条 history（id=4, rep=2, +24=13, +27=9）；`repetitions.dat[3]` 4→0；`workload.dat` 该日 item 计数 −1；`info/intact.dat`=`04 00 00 00`。

**Topic vs Item 的第一个差异**：Remember 把已排程元素打回 pending 时，**Item 的 AF 被重置为 3.0**，Topic 的 AF 不变（1.181475 保留）。

### 3.4 实测 C：pending 的 Topic #7 + 首次间隔 5 → **完整排程**

源 = §3.2 的产物（slot 7 已经是 reps=0/interval=0/ratio=0）。`Ctrl+M` → `TGetIntervalDlg "Interval [1..1825]"`（Interval 默认 1 / Date 默认明天 / 月历）。在 Interval 框输入 **5** → 点 OK。

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +1 | 状态字节 | `00` | **`01`** |
| +12 | reps | 0 | **1** |
| +16 | interval | 0 | **5**（= 用户输入） |
| +20 | TDateTime | 11/22 13:08 | **now（12/2 00:13）** |
| +28 | AF | 1.181475 | **1.22434375** |
| +34 | ratio | 0 | **5.0** |
| +40 | history 指针 | 16 | **17** |

其它：

| 文件 | 变化 |
|---|---|
| `info/RepetitionHistory.dat` | +1 条：id=7, rep=1, lapse=0, flag=1, when=now, **+24=10**, +25=0xffff, **+27=5** |
| `info/repetitions.dat` | index 6：0→**6**（=interval 5+1） |
| `info/workload.dat` | **新的一天条目** index10：0→65536（=0x00010000，topics=1）——即"5 天后到期"那天进了 workload |
| `info/priority.sub` | 元素 7 → **队尾** |
| `info/intact.dat` | **删除**（上一轮 reset 时写的那份被清掉） |
| `stats/burden.dat`/`topicburden.dat` | 0→100 |
| `stats/memorized.dat`/`topicreps.dat` | **新建**（统计侧第一次记到"已记住"） |

### 3.5 实测 D：pending 的 Item #4 + 首次间隔 5 → 同一套写入

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +1 | 状态字节 | `00` | **`01`** |
| +12 | reps | 0 | **1** |
| +16 | interval | 0 | **5** |
| +20 | TDateTime | 11/22 12:53 | **now** |
| +28 | AF | 3.0 | **3.72** |
| +34 | ratio | 0 | **5.0** |
| +40 | history 指针 | 16 | **17** |

历史记录：id=4, rep=1, lapse=0, **flag=0**, when=now, **+24=8**, +25=0xffff, **+27=9**。
`repetitions.dat[3]` 0→6；`workload` 新的一天 index10：0→**1**（items=1）；`info/drill.dat` **新建**（Item 专用）；`intact.dat` 删除；`[Stats] Max outstanding` 0→1。

### 3.6 Remember 的完整语义（实测 + 推断）

| 元素状态 | 行为 | 落盘 |
|---|---|---|
| **pending**（reps=0/interval=0/ratio=0） | 弹 `Interval [1..1825]` 问"首次间隔"；确认后排程 | +1=1、reps=1、interval=N、ratio=N、AF 按 N 更新、+20=now、+40=新记录下标、history 一条 rep=1、`repetitions.dat=N+1`、workload 到期日+1、priority→队尾 |
| **已排程**（reps≥1/+1=1） | **无对话框**，先把元素重置为 pending（+1=0、reps=0、interval=0、ratio=0、`repetitions.dat`=0、写 `intact.dat`），随后本应进入排程 | 本环境在此中断：重置后 A-Factor 分布自检抛 `Error!`，没有写回排程值（见 §3.2/§3.3） |

→ 合理解释：`MIRememberClick` = "重置为 pending → 问首次间隔 → 排程"；对已排程元素它先执行了第一步。**"已排程元素的完整结果"仍需在统计干净的集合上复核**（§9）。

### 3.7 字段表修正：`+40` 不是元素 ID

| slot | `+40`（base） | 该元素在 `RepetitionHistory.dat` 里的最后一条记录下标 |
|---|---|---|
| 2 | 4 | 3（id=2, rep=1） |
| 4 | 6 | 5（id=4, rep=1） |
| 7 | 9 | 8（id=7, rep=1） |
| 11 | 13 | 12（id=11, rep=1） |

→ `+40 = 最后一条 history 记录下标 + 1 = 该元素**下一条**记录应写入的下标`。
证据 2：Remember 追加一条（下标 15）后 slot 7 的 `+40` 9→16；extract 新建元素写了 2 条（下标 15、16），其 `+40=17`。
**所以任务给的「+40 u32 元素 ID」是错的**（真正把元素和记录关联起来的是 history 记录 `+0` 里的元素号，实测等于槽位号）。

---

## 4. Reschedule / Schedule（Ctrl+J，元素级）

### 4.1 对话框（实测原文）

`Ctrl+J` → `TGetIntervalDlg "Interval [1..43800]"`：

```
Interval: [1        ]      ← 默认 1
Date    : [Dec 02, 2026]   ← 默认今天+1
[ 月历，今天 12/1/2026 高亮 ]
[OK] [Cancel]
```

- 标题 `Interval [1..43800]` = 上限 43800 天（120 年）。
- 两个输入框联动：填 Interval（天）→ 自动算 Date；选日期 → 自动算 Interval。
- Hint 窗口原文：`Selected date (determined by the length of the interval)` / `Interval in days (from now till the selected date)`。
- 与 Remember 的对话框同控件不同上限：Remember = `Interval [1..1825]`。

### 4.2 实测 A：Topic #7，输入 interval=10 → OK

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +16 | interval | 1 | **10** |
| +28 | AF | 1.181475 | **1.250065**（受限：环境噪声） |
| +34 | ratio | 1.0 | **10.0** |
| +49 | 标志字节 | 0 | **1** |
| +53 | 标志字节 | 0 | **1** |

其它写入：

| 文件 | 变化 |
|---|---|
| `info/repetitions.dat` | index 6（slot 7）：**2→11**（= interval+1） |
| `info/priority.sub` | `[8,9,10,11,7,6,5,3,4,2,1]` → `[8,9,10,11,6,5,3,4,2,1,7]`：**元素 7 被移到队尾（最低优先级）** |
| `info/workload.dat` | day1 topics 4→3；**末尾追加一个新的一天条目**（`65536`=0x00010000 → 该日 topics=1）——即下次重复日进了 workload |
| `stats/burden.dat`、`topicburden.dat` | 0→100 |
| `info/ElementInfo` 其余 | reps 不变（1）、when(+20) 不变、title/FI 不变 |

### 4.3 实测 B：Item #4，输入 interval=10 → OK

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +16 | interval | 3 | **10** |
| +28 | AF | 3.92 | **不变** |
| +34 | ratio | 3.0 | **10.0** |
| +49 / +53 | 标志 | 0 | **1 / 1** |

`repetitions.dat[3]` 4→11；`priority.sub` 元素 4 移到队尾；`workload` 追加新的一天条目。

**Topic vs Item 的第二个差异**：Reschedule 对 Item **完全不动 AF**；对 Topic 动了 AF（1.181→1.250），但这一步大概率是"AF 分布错误"回写造成的副作用（见 §9）。

### 4.4 `repetitions.dat` 语义实锤

base 里每个元素的 `repetitions.dat[i]` 恰好等于 `interval+1`：

| slot | interval(+16) | repetitions.dat[i] |
|---|---|---|
| 2 | 1 | 2 |
| 3 | 6 | 7 |
| 4 | 3 | 4 |
| 7 | 1 | 2 |
| 9 | 4 | 5 |
| 11 | 3 | 4 |

Reschedule 到 10 天后：11 = 10+1 ✓；extract 新建元素 interval=3：4 = 3+1 ✓；Remember 打回 pending（interval=0）：0（不是 1）✓。
→ **`repetitions.dat[i]` = 该元素"距离下次重复还有几天"的倒计时（排程态 = interval+1，pending 态 = 0）**，不是"重复次数"。

---

## 5. Queue（Queue extract，无快捷键）

### 5.1 入口与操作
`ComponentMenu > Reading > Queue extract`（DFM：`MIQueueExtractionClick`，`ShortCut` 为空）。
自动化：正文点击 → `Ctrl+A` 选中全文 → 右键 → `Down,Right,Down,Down,Enter`。

**注意**：不选中文本时该命令是**静默 no-op**（T_QEX：除 `collection.ini Time=` 外 0 变化）；必须先有选区。

### 5.2 实测结果（T_QEX2）：新建的是"纯 pending"元素

`info/ElementInfo.dat` slot 12（原为空槽，`+1=03, title=-1`）：

| 偏移 | 字段 | 空槽原值 | 新值 |
|---|---|---|---|
| +1 | 状态字节 | `03` | **`00`** |
| +2 | titleTextId | -1 | **17**（新文本） |
| +6 | componPos | -1 | 3861 |
| +10 | 类型标记 | 0 | **0x51=81（Topic）** |
| +12 | reps | 0 | **0（不写）** |
| +16 | interval | 0 | **0（不写）** |
| +18 | 恒 1 | 0 | **0（不写）** |
| +20 | TDateTime | 垃圾 | **now**（创建时间） |
| +28 | AF | 1.2 | **1.4490661738818744** |
| +34 | ratio | 0 | **0（不写）** |
| +40 | history 指针 | 0 | **0（不写）** |
| +108 | ordinal | `...50` | `...30` |
| +77..84 | TDateTime | 0 | **now**（修改时间） |

其它写入：

| 文件 | 变化 |
|---|---|
| `info/priority.sub` | `[8,9,10,11,7,6,5,3,4,2,1]` → `[8,12,9,10,11,7,6,5,3,4,2,1]`：**新元素插在第 2 位** |
| `info/intact.dat` | **新建** `0c 00 00 00`（元素 12） |
| `info/contents.dat` | 新增子节点（481B 不变长，内部指针变） |
| `registry/Text.{lst,mem,ptr,rtx}` | 新增文本 17（注册表增长） |
| `elements/8.HTM` | 源元素被改写（提取会标记/裁剪源文本） |
| `info/compon.dat` | 新组件（源 3861 → 3946B） |
| `info/repetitions.dat` | **不变**（新元素保持 0） |
| `info/workload.dat` | **不变** |
| `info/Outstanding*.sub` | **不写**（本来就被删了） |
| 源元素 slot 7 | AF 1.181475→1.17290125（提取副作用） |

### 5.3 语义
**Queue extract = 「建元素 + 放进 pending」，即"排程字段全部不写"**：reps=0、interval=0、ratio=0、history 指针=0。之后它会：
- 出现在 `priority.sub` 的待学队列里；
- `repetitions.dat` 保持 0（没有"还剩几天"的倒计时）；
- 不占 `workload.dat` 任何一天。

这就是 SM 语义里的 **pending queue**（"已创建、还没定什么时候学"）。

### 5.4 pending 状态到底存在哪（回答任务 Q5）

| 候选 | 结论 |
|---|---|
| `Outstanding*.sub` | ❌ 不是。原版在统计清空后直接把这三个文件删掉且不重建；Queue extract 也不写它们 |
| `repetitions.dat` | ❌ 不是 pending 标志。它是"倒计时=interval+1"，pending 元素该值为 0，但 Queue extract 根本没碰这个文件 |
| 元素记录里的字段 | ✅ **是**。pending = `+1=0`、`reps(+12)=0`、`interval(+16)=0`、`ratio(+34)=0`、`+40=0`、`elemID` 不写 |
| `priority.sub` | ✅ 队列**顺序**在这里（pending 元素也进这个数组） |
| `info/intact.dat` | 只记录"最近一次进入 pending/排程动作涉及的元素号"（4 字节），不是队列 |

---

## 6. 三个 extract 兄弟

### 6.1 Remember extract（Alt+X）实测

元素 7 全文选区 → `Alt+X`。**新建 slot 12**（Topic）：

| 偏移 | 值 |
|---|---|
| +1 | `01` |
| +2 titleTextId | 17 |
| +10 marker | 0x51=81 |
| +12 reps | **1** |
| +16 interval | **3** |
| +18 | 1 |
| +20 | now |
| +28 AF | **1.5222438695291203** |
| +34 ratio | **3.0** |
| +40 | **17** |
| +108 | `...30` |

- `info/RepetitionHistory.dat` **+2 条**：
  - `0c000000 00000000 0100 0000 0000 80a2e640 88000000007f0b ffff 04000000 ...` → id=12, rep=0, when=**2026-11-30 00:00**（synthetic），+24=11, +27=4
  - `0c000000 01000000 0100 bff9fab7bfa2e640 857adae14f3e0a ffff 04000000 ...` → id=12, rep=1, when=now，+24=10, +27=4
- `repetitions.dat[12]` = **4**（=interval 3+1）
- `workload.dat` 当日 topic 计数 +1（新的一天条目追加）
- `priority.sub` 新元素插在**第 4 位**
- 源元素 slot 7 的 AF 1.181475→1.17290125
- 源元素被改写（`elements/8.HTM`、`info/compon.dat`）

### 6.2 Schedule extract（Shift+Alt+X / 菜单）实测

**结果与 6.1 逐字段相同**。新元素落在 slot 13（同一命令在另一份副本里落在 slot 12 —— 空槽分配不固定）：reps=1、interval=3、AF=1.5222438695291203、ratio=3.0、+40=17，差别只有：
- `priority.sub` 插入位置不同（第 7 位）；
- `+20`/`+77` 时间戳差几秒；
- history 记录 id 跟着元素号（13）。

**没有观察到排程对话框**。Shift+Alt+X 与"菜单 Reading→Schedule extract"两条路都一样。

### 6.3 怎么解释"Schedule extract == Remember extract"
两种可能：
1. **本环境把排程对话框跳过了**：`MIScheduleExtractClick` 提取后应弹 `TGetIntervalDlg`，但先被 A-Factor/interval 分布错误（5 个 `Error!`）打断，落盘时用了默认首次间隔 3 天 —— 于是看起来和 Remember extract 一样；
2. Schedule extract 的"selected day"分支只在某些条件（如已有选区+日历可用）下才弹框。

**必须在干净统计集合上复核**（§10 给出复现命令）。

### 6.4 三个 extract 对比表（同一源元素 Topic #7，同一选区）

| 维度 | Queue extract | Remember extract | Schedule extract |
|---|---|---|---|
| 新元素类型 | Topic(81) | Topic(81) | Topic(81) |
| `+1` | 00 | 01 | 01 |
| reps(+12) | 0 | 1 | 1 |
| interval(+16) | 0 | 3 | 3 |
| AF(+28) | 1.449066 | 1.522244 | 1.522244 |
| ratio(+34) | 0 | 3.0 | 3.0 |
| `+40` | 0 | 17 | 17 |
| history 记录 | **0 条** | **2 条** | **2 条** |
| `repetitions.dat[新]` | 0 | 4 | 4 |
| workload | 不动 | 当日 +1 | 当日 +1 |
| priority.sub 插入位置 | 第 2 位 | 第 4 位 | 第 7 位 |
| `intact.dat` | 写（=新元素） | 不写 | 不写 |

---

## 7. Topic vs Item 差异汇总

| 命令 | Topic | Item |
|---|---|---|
| Remember（已排程） | `+1`→0, reps→0, interval→0, ratio→0，**AF 不变**（1.181475 保留） | 同左，但 **AF 3.92→3.0** |
| Remember（pending，首次间隔 N） | `+1`→1, reps→1, interval=N, ratio=N, **AF 1.181475→1.22434375（N=5）** | `+1`→1, reps→1, interval=N, ratio=N, **AF 3.0→3.72（N=5）**；额外写 `info/drill.dat`、`[Stats] Max outstanding`+1 |
| Reschedule（N=10） | interval/ratio 写入，**AF 被改**（1.1815→1.250，疑为本环境副作用），priority→队尾 | interval/ratio 写入，**AF 完全不动**（3.92 保留），priority→队尾 |
| 首次间隔对话框 | `Interval [1..1825]` | 同 |
| 重排对话框 | `Interval [1..43800]` | 同 |
| history 记录 +24 | 10（rep=1）/ 13（rep=2） | 8（rep=1）/ 13（rep=2） |
| history 记录 +27 | 5 | 9 |

> AF 的更新公式在本环境不可信（分布矩阵为空，见 §2.3）：N=5 时 Topic ×1.0363、Item ×1.24，两种算法都对不上，需干净统计集合重测。**"Topic 与 Item 在 Remember 时都更新 AF、在 Reschedule 时 Item 不更新 AF"这一点是可靠的。**

---

## 8. 其它可靠副产物

1. **`+16 interval` 与 UI 一致**：Item #4 `interval=3` 时，元素窗口工具栏显示 `3 days` / `Dec 04, 2026`（=今天 12/1+3）。
2. **`+34 ratio` = 本次 interval / 上次 interval**：首轮重复时 = interval（1→1.0、3→3.0、10→10.0）。
3. **空槽模板**：空槽 `+1=03, title=-1, AF=1.2, +20=垃圾日期`；新建元素从空槽拿壳，再按命令写字段。
4. **`info/intact.dat`**（4 字节）：值 = 元素号。规则实测为**"元素被重置回 pending 时写入、被重新排程时删除"**：Remember（已排程→pending）写、Queue extract 写；Remember（pending→排程）删；Reschedule / Remember extract 不碰它。推测是"当前处于未排程/需重算状态的元素"标记。
5. **`priority.sub` 排序**：新元素/extract 元素插入位置与源元素优先级和提取点有关（第 2/4/7 位都出现过），Reschedule 则一定把元素甩到**队尾**。

---

## 9. 未解 / 边界（下一轮直接接着做）

1. **干净统计环境**：本集合的日期数据被历史实验改坏，导致所有调度命令都刷分布错误。要拿到"已排程元素 Remember 之后的真实 interval/AF"、"Schedule extract 的日期对话框"，需要：
   - 新建一个集合（`File > New collection`）或在另一台机器上创建，然后用同样脚本跑 §3/§4；
   - 或者先 `File > Repair collection` 修好 `Element count at #1 greater than element total` 与统计日期。
2. **Schedule extract 的排程框**没观察到（§6.3）。键盘 `Shift+Alt+X` 与"菜单 Reading→Schedule extract"两条路都试了，结果都等于 Remember extract，没有 `TGetIntervalDlg`。需干净环境复核；若弹框，输入 7 天再 diff `+16`。
3. **Queue extract 的"pending 队列"完整语义**：是否会被 `Learn` 当作 "New material" 取到（本环境 `Outstanding*.sub` 被删，无法验证）；以及 `info/intact.dat` 的真正含义（Remember/Queue extract 写、Reschedule/extract 不写、元素被重新排程时删）。
4. **已排程元素上的 Remember 完整序列**：本环境在第 1 步（重置为 pending）后就被 A-Factor 错误打断；干净环境应能看到"重置 → 弹 1..1825 框 → 写回排程"。
5. 本轮**没有**对 Item 做 extract/Cloze（源都是 Topic #7），也没有做「Reschedule repetition 弹出菜单里的 Remember」（`MIRemember2Click`）。
6. AF 更新公式（N=5：Topic ×1.0363、Item ×1.24）无法用现有证据拟合，必须等干净的 `sm8opt.dat`/分布矩阵。

---

## 10. 复现

工作目录 `F:\Projects\逆向\work\cmd3\`：

| 文件 | 作用 |
|---|---|
| `cd3.py` | 护栏（唯一名/Kno 证明/systems 指纹/DPI/lock）+ 快照 + 集合解析 + 干净关闭 |
| `run.py` | 单命令运行器 `run.py <名字> --cmd none|remember|reschedule [--nav none|rowN] [--dlgplan 1,0]` |
| `batch.py` / `batch2.py` / `batch3.py` | 一轮持锁跑多个用例（本轮 9+5+2 个用例） |
| `cmp.py` | 紧凑 diff：`cmp.py <snapA> <snapB>`（`--hex` 打印整槽） |
| `diff.py` | 全量逐字节 diff（含 reports 文本噪声） |
| `probe_dlg3.py` / `probe_gui.py` | 对话框/GoTo/右键菜单的机制探测 |

典型命令：
```bat
set PY=C:\Users\25335\AppData\Local\Programs\Python\Python312\python.exe
cd /d F:\Projects\逆向\work\cmd3
%PY% -u batch.py            :: T_BASE_Q / T_G4 / T_REM_I / T_RES_T / T_RES_I / T_QEX / T_REM_MENU / T_REMX / T_SCHX
%PY% -u batch2.py           :: T_REM2_T / T_RES_T2 / T_RES_I2 / T_QEX2 / T_SCHX2
%PY% -u batch3.py           :: T_REM_PEND_T / T_REM_PEND_I
%PY% cmp.py T_BASE_Q_after T_REM_I_after
```

原始证据：`work/cmd3/snaps/<CASE>_after/`（整集合副本）、`work/cmd3/batch*/`（日志+对话框截图）、`work/cmd3/probe_*/`（机制探测截图）。

---

## 11. 证据索引

| 证据 | 路径 |
|---|---|
| Remember 首次间隔框（`Interval [1..1825]`，输入 5 → Date=Dec 06） | `work/cmd3/batch3/T_REM_PEND_T_idlg_typed.png` |
| Remember 首次间隔框（Item #4 同款） | `work/cmd3/batch3/T_REM_PEND_I_idlg.png` |
| Reschedule 框（`Interval [1..43800]`，Interval=1 / Date=Dec 02 / 月历） | `work/cmd3/batch2/T_RES_T2_interval.png` |
| 启动对话框①（old statistics） | `work/cmd3/probe_T_DLG/dlg0.png` |
| 启动对话框②（opened with a later date） | `work/cmd3/probe_T_DLG3/dlg2.png` |
| ComponentMenu → Reading 子菜单（Queue extract 高亮） | `work/cmd3/batch/T_QEX_popup3.png` |
| 元素跳到 Item #4（标题含 `[.]`，工具栏显示 `3 days` / `Dec 04, 2026`） | `work/cmd3/batch/T_REM_I_at_item.png` |
| 各用例逐字节 diff（原始输出） | 运行 `%PY% cmp.py <A> <B>`；日志在 `work/cmd3/batch*/batch*.log` |

> 时间线：前 9 个用例在 12/1 23:19–23:56 完成，第 10–14 个用例跨过午夜（12/2 00:13）；`SM 的"今天"在对话框里仍显示 Dec 1（月历高亮 `今天: 2026/12/2` 但 Date 框 = Dec 1 + N），说明集合的"学习日"不是在 00:00 翻转。

---

## 12. 附录：关键槽位原始字节（118B）

```
slot 7 base (Topic, reps=1, int=1, AF=1.181475, ratio=1.0, +40=9)
00 01 0f 00 00 00 da 0b 00 00 51 00 01 00 00 00 01 00 01 00 be 6f 55 87 91 a1 e6 40
81 06 a3 92 3a 17 81 00 00 00 00 00 09 00 00 00 00 00 00 00 0a 00 00 00 ...

slot 7 after Remember(scheduled)  → 打回 pending (+1=0, reps=0, int=0, ratio=0, +40=16)
00 00 0f 00 00 00 da 0b 00 00 51 00 00 00 00 00 00 00 01 00 be 6f 55 87 91 a1 e6 40
81 06 a3 92 3a 17 00 00 00 00 00 00 10 00 ...

slot 7 after Remember(pending, N=5)  → 排程 (+1=1, reps=1, int=5, AF=1.22434375, ratio=5.0, +40=17)
00 01 0f 00 00 00 da 0b 00 00 51 00 01 00 00 00 05 00 01 00 1f 65 89 4c c0 a2 e6 40
81 a9 c6 4b b7 1c 83 00 00 00 00 20 11 00 ...

slot 12 after Queue extract  → pending 新元素 (+1=0, reps=0, int=0, ratio=0, +40=0, AF=1.449066)
00 00 11 00 00 00 15 0f 00 00 51 00 00 00 00 00 00 00 00 00 56 2d ae e7 bf a2 e6 40
81 48 19 00 7b 39 00 00 00 00 00 00 00 00 ...

slot 12 after Remember extract  → 已排程新元素 (+1=1, reps=1, int=3, AF=1.52224387, ratio=3.0, +40=17)
00 01 11 00 00 00 15 0f 00 00 51 00 01 00 00 00 03 00 01 00 75 2b fb b7 bf a2 e6 40
81 15 1a e3 d8 42 82 00 00 00 00 40 11 00 ...
```

字段位置提醒：`+0` type、`+1` 状态（实测 **0=pending、1=已排程、3=空槽/已删**）、`+2` titleTextId、`+6` componPos、`+10` 类型标记(0x51=Topic/0x70=Item)、`+12` reps、`+16` interval、`+18` 恒 1、`+20` TDateTime(last rep)、`+28` AF(Real48)、`+34` ratio(Real48)、`+40` history 指针、`+48` FI=10、`+49`/`+53` 手工改期标志。

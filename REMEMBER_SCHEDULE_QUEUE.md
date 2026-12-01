# SuperMemo 19 — Remember / Schedule / Queue 字段级差异报告（第三层 L3-1）

日期：2026-12-01
负责：agent-28
方法：**三份同源副本 + 原版 GUI 单命令 + 逐字节 diff**（不做反汇编；DFM 只作旁证）
边界：所有实验都在 `C:\sm19probe\*` 的新副本上做；`C:\supermemo\systems` 每次实验前后做指纹校验（0 变化）；没有改任何 `.pas`；没有 git commit。

---

## 0. 结论速览（边做边写，标【实测】/【推断】）

| # | 结论 | 依据 |
|---|---|---|
| 1 | 菜单/快捷键/OnClick 来自 DFM 原文（`TElWind.PopupMenu=ElementMenu`、`ComponentMenu`），`Remember`=Ctrl+M(16461)/`MIRememberClick`；`Reschedule`=Ctrl+J(16458)/`MIJumpIntervalClick`；`Remember extract`=Alt+X(32856)/`MIRememberExtractClick`；`Schedule extract`=Shift+Alt+X(41048)/`MIScheduleExtractClick`；`Queue extract`=无快捷键/`MIQueueExtractionClick` | 【实测-静态】`work/dfm_json/023_0.json` |
| 2 | 原版在**干净退出**（`WM_CLOSE`→进程 rc=0）时才把 `info/ElementInfo.dat` 落盘；kill 只留即时追加的 history | 【实测】基线跑（见 §2） |
| 3 | 打开本集合会弹 2 个自绘 `TMsgDialog`：①"old statistics ... delete?" ②"already been opened with a later date ... delete use statistics from future dates?"。①Yes 与 ①No+②Yes 两条路径都会把 `stats/*.dat` 截成 4 字节、删掉 `info/Outstanding*.sub`（统计被清空） | 【实测】§1 |
| 4 | `Ctrl+M`（Remember）在默认元素 **Topic #7** 上：`+1` 01→00、`reps(+12)` 1→0、`interval(+16)` 1→0、`ratio(+34)` 1.0→0、`+40` 9→16；追加 1 条 39B `RepetitionHistory`；`repetitions.dat[7]` 2→0；`workload.dat` 该日 topic 计数 −1；新建 `info/intact.dat`=`07 00 00 00`；`history/2026/12 (Dec)/Dec 01, 2026.sub`=[7] | 【实测】§3 |
| 5 | 统计被清空后，调度命令会报 `Wrong A-Factor distribution in category #8` 等 4 条 `reports/ErrorLog.txt` 错误——**说明统计矩阵参与命令执行**，环境不干净 | 【实测】§3.3 |
| 6 | `Outstanding.sub` 不是命令直接维护的队列：统计清空后它被删除且不再重建；`repetitions.dat`（每元素 pending 数）才是命令直接改的 pending 状态 | 【推断】待 §5 补 |

> ⚠ 环境警告：本轮开始时 `EXTEST` 的日期状态已不一致（`[Stats] Day=9` + `[Learning] Outstanding day=10`，SM 认为该集合"opened on 12/10/2026"，比今天 12/1 晚 9 天）。结果：**每次打开都必须清空统计**，否则 SM 拒绝继续。因此本报告的命令实测都是在"统计已清空"的副本上做的；凡是涉及统计矩阵（A-Factor / interval distribution）的量都要打折扣，字段级写入不受影响。

---

## 1. 启动对话框与安全护栏（实测）

### 1.1 四道护栏

- 副本一律 `C:\sm19probe\T_*`，唯一 basename；`<name>.Kno` 由原版自己重建，脚本**验证**它出现才继续（证明原版打开的是我们的副本）。
- 拒绝任何 `C:\supermemo\systems` 下的路径；`C:\supermemo\systems` 递归指纹（1646 文件）实验前后比对。
- 所有 GUI 动作在 `gui_lock.ps1` 锁内；`owner=agent-28`，排队等待其它 agent（本轮与 agent-25/27 多次互斥）。

### 1.2 两个启动对话框（自绘 TMsgDialog，按钮是 owner-draw TToolBar）

用 DPI-aware 截图得到原文：

| # | 文本 | 按钮布局（toolbar 局部坐标） |
|---|---|---|
| ① | `This collection contains old statistics / Those statistics will now be deleted / Do you want to delete?` | 400×147，Yes(18) No(65) Copy(112) Cancel(159) |
| ② | `This collection has already been opened with a later date! / Do you want to delete use statistics from future dates? / Collection: T_xxx / Today: 12/1/2026 (Tue) / Opened on: 12/10/2026 (Thu)` | 465×185，按钮更宽：Yes(18) No(80) Copy(140) Cancel(200) —— 点 (65,15) 会落在 Yes/No 之间的空隙里，这就是"点了没反应"的原因 |

- ①点 **Yes**：统计被删，`[Stats] Day` 9→1，`Outstanding day` 10→1，`info/Outstanding*.sub` 删除。
- ①点 **No** → ②出现；②的 Yes/No/Cancel 都试过：Yes 同样把统计删空；No 的行为见 §1.3。
- 结论：**本集合的两个启动对话框是"统计日期不一致"造成的**，不是集合损坏。

### 1.3 ②号对话框的 No / Cancel 都被拒绝（实测）

逐个按钮试（每次点完记录 hwnd）：

| 点击位置 | 结果 |
|---|---|
| (18,15) Yes | 关闭，继续启动 |
| (80,15) No | **同一个问题用新 hwnd 再弹一次**（0x351098→0x361098→0x371098→0x381098），无限循环 |
| (200,15) Cancel | 同样换 hwnd 重弹 |

结论：对这一份「日期已被改到未来」的集合，原版**只接受"删除未来统计"**。因此本集合每次打开都会把 `stats/*.dat` 清成 4 字节、删掉 `info/Outstanding*.sub`、`[Stats] Day`→1。这不是命令造成的，是环境造成的（见 §0 警告）。

### 1.4 命令入口的自动化（实测可用）

| 入口 | 方法 | 证据 |
|---|---|---|
| 元素级命令（Remember/Reschedule/…） | 焦点给 `TElWind`，`keybd_event` 真按键 `Ctrl+M` / `Ctrl+J` | 命令确实执行（见 §3） |
| 同一条命令的"菜单路径"（用于交叉验证） | 右键元素窗口空白处 → `#32768` 弹出 `ElementMenu`；`Down`（选中第一项 `Learning`）→ `Right`（开子菜单）→ `Down×6` → `Enter` = Remember | 截图 `work/cmd3/batch/T_REM_MENU_popup*.png` |
| 组件命令（Queue extract 等） | 右键正文 → `#32768` 弹出 `ComponentMenu`，第一项 `Reading`；`Down`→`Right`→`Down×2`→`Enter` = Queue extract | 截图 `work/cmd3/probe_gui/p2_popup*.png` |
| 跳到指定元素号 | `Ctrl+G` → `TInputDlg "Element number"`（输入控件是 `TMemo`，不是 TEdit！）→ 输入数字 → Enter | P1 实测 |

> 坑：`TInputDlg` 的子窗口只有 `TToolBar` + `TMemo`；按 `TEdit` 找会找不到。所有坐标必须 DPI-aware（屏幕 2560×1440，`GetWindowRect` 在非 DPI-aware 进程里返回逻辑像素，会导致点击偏移 — 这是本报告早期一次误点的原因）。

---

## 2. 基线对照（只打开+干净退出，不执行命令）

`T_CMD_BASE3`：从"统计已清空"的副本 `T_DLG` 复制，打开集合、在 Contents 里双击第 1 行（导航到 Concept #1）、干净退出。

diff（before → after）：

| 文件 | 变化 |
|---|---|
| `info/ElementInfo.dat` | **0 字节变化**（13 个槽位全同）——打开/导航/退出本身不动元素记录 |
| `info/history.sub` | 48→52 字节，元素浏览历史列表（上次访问的元素 ID）插入新元素 |
| `collection.ini` | 只有 `[Stats] Time=` 变化 |
| `stats/time.dat`,`time.tim` | 学习计时秒数变化 |
| `reports/Collecting retention data.txt` | 追加"Collecting retention data errors can be ignored"报告 |
| `temp/Element#7-Component#1.htm` | 删除（SM 的临时渲染文件） |

**用途**：这 5 项噪声在 BASE 与各命令副本中都会出现，做命令 diff 时可直接扣掉；**`ElementInfo.dat` 的任何变化都能归因到命令**。

---

## 3. Remember（Ctrl+M，元素级）

### 3.1 实验

- 副本 `T_CMD_REM_T`（来自 `T_DLG`，统计已清空），打开后停在默认元素（标题 `AAA first paragraph  BBB second paragraph CCC third paragraph (6)` = **Topic #7**，见 §3.4 定位）。
- 焦点给 `TElWind`，`keybd_event` 真按键 `Ctrl+M`，出现 `TMsgDialog 'Error!'`（见 §3.3），点 OK，干净退出 rc=0。

### 3.2 逐字节 diff（`T_CMD_REM_T_before → after`）

`info/ElementInfo.dat`（1534B=13 槽位，只有 slot 7 变）：

| 偏移 | 字段 | 原值 | 新值 |
|---|---|---|---|
| +1 | ?1 u8 | `01` | `00` |
| +12 | reps u16 | 1 | **0** |
| +16 | interval u16 | 1 | **0** |
| +34 | ratio real48 | 1.0 | **0.0** |
| +40 | (history idx / 元素序) | 9 | **16** |
| 其余 | AF(+28)=1.181475、when(+20)、title(+2)、FI(+48)、template/concept 等 | 不变 | 不变 |

其他文件：

| 文件 | 变化 |
|---|---|
| `info/RepetitionHistory.dat` | 585→624（+1 条 39B）：`07 000000 | 02 000000 | 0100 | 0b3a831bbfa2e640(=2026-12-01 23:19:50) | 85425c13a53a0d | ff ff | 05000000 | …0309 | 000000ff`（id=7, rep=2, +24=0x0d=13, +25=0xffff, +27=5） |
| `info/repetitions.dat` | `[0,2,7,4,2,2,2,2,5,5,4,0,0]` → `[0,2,7,4,2,2,0,2,5,5,4,0,0]`（index 6 = slot 7：**2→0**） |
| `info/workload.dat` | `[0,0,262145,...]` → `[0,0,196609,...]`（day1 的 u16 topic 计数 4→3） |
| `info/Outstanding*.sub` | **不存在**（前一阶段已被删），未重建 |
| `info/intact.dat` | **新建** 4 字节 `07 00 00 00`（=元素 7） |
| `history/2026/12 (Dec)/Dec 01, 2026.sub` | **新建** 4 字节 `07 00 00 00`（当日 history 子集 = 元素 7） |
| `reports/ErrorLog.txt` | **新建**，4 条错误（见 §3.3） |

### 3.3 错误日志（说明统计矩阵参与执行）

```
Dec 01, 2026, 23:19:50:    Wrong A-Factor distribution in category #8 (19.01, Oct 7, 2023)
Dec 01, 2026, 23:19:53:    Wrong interval distribution (19.01, Oct 7, 2023)
Dec 01, 2026, 23:19:55:    Wrong repetition distribution for category #1 (19.01, Oct 7, 2023)
Dec 01, 2026, 23:19:57:    Topic Burden=-1.0000000000 (19.01, Oct 7, 2023)
```

4 条全部是"分布/负担"类自检，起因是 §1 的统计清空（`stats/*.dat` 只剩 4 字节，A-Factor 分布矩阵为空）。**元素字段写入本身完成了**（history/ElementInfo 都落了盘），但 A-Factor/interval 的取值可信度受损。

### 3.4 默认元素 = Topic #7 的定位

- 元素窗口标题：`AAA first paragraph  BBB second paragraph CCC third paragraph (6)`
- `reports/Collecting retention data.txt` 里 SM 自己的编号：`Topic #7: AAA first paragraph  BBB second paragraph CCC third paragraph (6)`
- ElementInfo 中 slot 7 的 `titleTextId=15`，与 `reports` 里的 #7 一致。

---

## 4. Schedule / Reschedule（Ctrl+J，元素级）

（待填）

---

## 5. Queue（pending 队列）

（待填）

---

## 6. Remember vs Remember extract / Reschedule vs Schedule extract

（待填）

---

## 7. Topic vs Item

（待填）

---

## 8. 复现脚本

（待填）

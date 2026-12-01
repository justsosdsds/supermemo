# T6 报告：Plan（uPlanDlg）与 Tasklist（uTaskManager）接线

日期：2026-12-01　工作目录：`F:\Projects\逆向\sm19src`
边界遵守：只改了 `units/uPlanDlg.pas`、`units/uPlanParamDlg.pas`、
`units/uTaskManager.pas`、`units/uTasklistEditor.pas`；没改任何 `.lfm` 或其他
`units/` 文件；只操作集合副本（`C:\sm19work\t6\coll*`、`C:\sm19media\TMEDIA6`
的副本）；实验结束后把 `C:\supermemo\bin\supermemo.ini` 还原、删掉了实验用的
`C:\supermemo\plans\Default schedule.txt`；没有 git commit。

---

## 1. 数据格式（有证据）

### 1.1 Plan：`<SuperMemo>\plans\<schedule>.txt`

原版 Plan 窗口是 `TPlanDlg`，标题 `Schedule plan`（截图
`shots/t6_orig_plan_orig.png`）。在副本上做了一次「原版建活动 → Save」，得到的
文件（`Format-Hex` 实测）：

```
[Length]
Hours=16
[Schedule]
Activity1=0 00:00 Read a book
```

- `[Length] Hours=N` = 窗口左上 `16 hours`。
- `[Schedule]` 下每个 `ActivityN` 一行：**F/R 标志（实测默认 0） + 空格 +
  开始时间 HH:MM + 空格 + 活动描述**。
- 文件是 CRLF 文本；没有其它字段（长度/预算都不在这个文件里，列里的
  Length/ActLen/… 是原版运行时算出来的）。
- 日程目录是**全局的** `<SuperMemo>\plans\`（与集合无关）；
  `<SuperMemo>\bin\supermemo.ini` 的 `[Schedule] Last schedule=` 指出当前文件。
  证据：sm19.exe 里的字符串 `\plans\*.txt`、`\plans\`，以及
  `[Schedule] Last schedule=C:\supermemo\plans\Default schedule.txt`。
- Plan 参数（Length/Margin/Start/…）在原版存 `bin\supermemo.ini` 的 `[Plan]`
  段（实测字段：Start/Length/ActLen/ActShift/Total/OptLen/OptStart/OptShift/
  Marg/Delay/%）。

### 1.2 Tasklist：`<collection>\tasks\<tasklist>.dat` + `.ptr`

原版 Tasklist 窗口是 `TTaskManager`（截图 `shots/t6_orig_tasklist_orig.png`），
在副本上「Add task → 填描述 → OK → 关窗口」，实测：

- `tasks\Tasks.dat`：**每条任务 57 字节**，字段（小端）：

  | 偏移 | 类型 | 含义 | 实测 |
  |---|---|---|---|
  | +0 | int32 | 元素槽位号 | 原版 `Task #14` ↔ 14 |
  | +4 | int32 | 描述文本 ID（`registry\Text.mem` 的 1 基行号） | 20 = `TESTTASK alpha` |
  | +8 | double | Introduced（Delphi TDateTime） | 12/1/2026 18:32:56 |
  | +16 | double | Value | 0（界面显示 `N/A`） |
  | +24 | double | Deadline（TDateTime，0=无） | 0 |
  | +32 | double | Time（小时） | 0.1 / 0.25 |
  | +40 | double | 未解（保持 0） | 0 |
  | +48 | double | 未解（保持 0） | 0 |
  | +56 | byte | flags（Deadline function 等，未解） | 0 |

  记录数是 `文件长度 div 57`；任务在文件里的顺序就是列表顺序。
- `tasks\Tasks.ptr`：**按优先级排的“任务位置”数组**（int32/项）：
  1 个任务 = `[1]`，2 个任务 = `[2,1]`，3 条记录/2 个有效 = `[3,2]`。
- `registry\tasklist.dat`：任务列表注册表，每个列表 29 字节：
  `+0 int32 列表名文本 ID（1 = "Tasks"）、+8 double 默认 Value(100.0)、
  +16 double 默认 Time(1.0)`，其余未解。列表名在 `registry\Tasklist.rtx`
  （单条文本池记录 `"Tasks\0" + int32(1) + 0x01`）。
- 任务描述存在**通用 Text 注册表**里：`registry\Text.mem`/`Text.rtx`（格式已在
  `units/smtextreg.pas` 解码：30 字节/成员，rtx 记录 = `<文本>NUL<int32 成员号>0x01`）。
  实测任务记录 +4 的文本 ID 指向的正是该任务的描述文本。
- 添加任务时原版会**新建一个 Task 类型元素**（ElementInfo.dat 里 type=2，
  contents.dat 挂到根下），任务记录的元素号就是它；这解释了几处字符串：
  `\tasks\`、`.dat`、`.ptr`、`Cannot read task data for task #`、
  `Modifying task description`、`Cannot get task description pointer for Task #`。

---

## 2. 两个窗口各自接了什么

### uPlanDlg（51 个事件）

**真读写（有格式证据）**
- 显示计划列表：从 `plans\*.txt` 读活动 → 网格 `F/R/Start/Activity/Total`
  （`Total` = 到下一活动的分钟数；当前时间段绿色高亮）
- `ComboBox1` 计划选择 / `LenEdit` 小时数 / `Save` / `Save as` / `New` / `Open`
- `Insert`（新增活动，弹描述输入）、`Delete`、`Ctrl+↑/↓` 或行拖动调整顺序
- `Edit`（双击/Enter/F2：改描述 + 开始时间）
- `Begin`（把选中活动开始时间设为当前）、`Begin and Shift`（后续活动整体平移）
- `Split`（拆成两条）、`Merge`（与下一条合并）、`Terminate`（截断）
- `Adjust / Adjust from now / Adjust from selected / Reset`：按 60 分钟步长
  顺排开始时间（文件里没有活动长度字段，界面已注明）
- `Stats`（汇总）、`Delays`（迟到活动清单）、`Tools > Export`（HTML）
- 关闭时保存；`FormCreate/Show/Activate/Deactivate/Resize/Close/CloseQuery`、
  定时器、绘制、鼠标/键盘事件都接了

**只做界面 + 明确提示（无格式证据，不臆造）**：`Fix start time` 的固定标志、
Alarm 全组（Remind/Set/Stop/Choose music）、Archive / Archive schedules /
Import diary / Import statistics / Paste from diary / Process schedules、
`Inv:*` 菜单。提示统一说明“未恢复该文件格式，保持 UI 桩”。

### uTaskManager（38 个事件）

**真读写**
- 任务列表显示：`No / Priority / Value / Time / Description / Deadline`
  （Description 从 Text 注册表解析；Priority/Value 按观测规则：Value=0 → `N/A`/`max`）
- `TaskCombo` 切换 `tasks\*.dat`；`Set` 记住默认列表（`sm19settings.ini [Tasklist] Current`）
- **Add task**：输入描述/Value/Time → 真建 Task 元素（ElementInfo + contents +
  Text 池，流程照搬 `uContents.AddChildElement` 的已验证路径）+ 追加 57 字节记录
  + 重写 `.ptr`；失败会回滚，绝不半写
- **Delete task**：确认后从 `.dat` 压缩记录并重写 `.ptr`（元素保留，界面明确说了）
- **Edit parameters**：改 Value/Time/描述（描述改动会往 Text 池追加新成员并换指针）
- **Sort**（优先级，落盘 `.ptr`）、**Find / Find next / Find all**、
  **Verify**（记录尺寸/元素号/描述 ID 自检）
- **Export / Export as text / Export as HTML**、**View**（显示元素正文）、
  **Go to**（显示元素槽位，元素窗口尚未由本窗口驱动）
- **Import text**（逐行建任务）、Random jump / Random preferred / Selected row
- 窗口事件、网格双击/Delete/Enter、Combo 事件全部接了

**只做界面 + 明确提示**：Transfer task / Transfer tasklist、
Memorize task、Open in browser、`Inv: Analysis`、`Inv: Edit parameters`。

### uPlanParamDlg（4 个事件）
- `FormCreate/Show/Activate/Deactivate/Resize/CloseQuery`：真
- 网格列出当前日程活动（读 txt）；`Length (min)` / `Margin (%)` /
  `Choice method` 读写 `sm19settings.ini [PlanParams]`
- `OK`（保存+关闭）、`Cancel`（关闭）、`Save`（保存）都是真行为

### uTasklistEditor（2 个事件）
- `FormCreate`：读 `registry\tasklist.dat`（名字来自 `Tasklist.rtx`）与两个
  double（默认 Value/Time），Priority 只读推导
- `TimeEditExit` / `ValueEditExit`：把两个 double 原地写回 29 字节记录
- `LinkCategory`：概念/分类关联字段未解 → 明确提示，不写盘

---

## 3. 验证

- **编译**：`C:\lazarus\lazbuild.exe sm19.lpi` → `Linking ... sm19.exe`，绿。
- **读真数据**（截图）：
  - `shots/t6_our_plan_final.png` —— 重建版 Plan 窗口读到原版写的
    `plans\Default schedule.txt`（`Read a book` / 16 hours / 00:00）。
  - `shots/t6_our_tasklist.png` —— 重建版 Tasklist 读到原版产生的
    `tasks\Tasks.dat`（2 条任务，`TESTTASK alpha` 从 Text 注册表取到）。
- **写数据被原版接受**（最强证据）：
  - 重建版对副本 `C:\sm19work\t6\coll3` 执行 Add task（`--autotask=BuyMilk|2|0.5`），
    之后用**原版 sm19.exe** 打开该副本，原版 Tasklist 显示
    `Tasklist: Tasks (1 tasks)`，行内容 `Time 0.5 / Description BuyMilk`
    → `shots/t6_orig_reads_our_task.png`。
- **回归**：`sm19.exe --open=... --menuselftest=...` → `RESULT: ALL PASS`，
  exit 0（250 个无 tag 菜单项全部 Click 过、异常 0）。四个单位里已无
  `DispatchAction` 调用（只剩注释）。

---

## 4. 明确没查出来 / 已知限制

1. **Plan 活动行的 F/R 标志**：只确认默认 `0`，固定开始时间等语义没解出来，
   所以 `Fix` 只提示、不写标志。
2. **任务 Value 的真实来源**：任务记录 +16 的 double 在原版任务里恒 0；
   原版界面按元素数据推导 Value（我们写入的 `Value=2` 原版仍显示 `N/A`）。
   重建版把 +16 当 Value 显示/写回，属于“按观测字节实现”，与原版推导口径
   可能不完全一致。
3. **`registry\Tasklist.lst/.mem`**：原版 Add 任务时会更新它们（实测 .lst 里出现
   `(元素号, 位置)` 对），语义没有完全解出来，重建版**不写**这几个注册表内部
   文件，只写任务数据和 Text 池——原版仍能读（已实测），但不保证与原版逐字节
   相同的注册表簿记。
4. **删除任务**：只从 tasklist 里摘记录，任务元素保留（原版会同时删元素）；
   界面已明确提示。
5. **TasklistEditor 的 Value/Time 两个 double 的归属**（+8 vs +16）是从
   29 字节记录里推断的（100.0 / 1.0），没有做“改原版再 diff”的逐字段确认。
6. **Alarm / diary 导入 / 统计归档 / 任务转移**：没有恢复文件格式，全部是
   UI 桩 + 明确提示。

## 5. 探针与证据脚本（都在 `work/t6/`，可重跑）

`probe_plan_task.py`（原版打开 Plan/Tasklist 并截图）、`t6_fulltask2.py`
（原版建任务+写描述）、`t6_setval.py`（改 Value/Time 后 dump 57 字节记录）、
`t6_plan3.py`/`t6_plan4.py`（原版写日程 txt）、`t6_textreg.py`（Text 注册表解析）、
`t6_our_add.py`/`t6_clickadd.py`（驱动重建版 Add）、
`t6_orig_taskview.py`（原版读重建版任务数据）。

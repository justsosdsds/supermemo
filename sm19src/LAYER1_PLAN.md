# 第一层任务计划：闭环必需（约 260 个空事件）

日期：2026-12-01
目标：让复刻版**能日常用**——看到自己创建的元素、能删除、能浏览卡片列表

---

## 现状盘点

| 项 | 数字 |
|---|---|
| 有 `DispatchAction` 占位的窗口 | 85 个 |
| 总空事件 | **1998 个** |
| 已接线 | `uElWind`（部分）、`uLearnForm`（完整） |

第一层要处理的是其中 **约 260 个**，占 13%。

---

## 一个结构性障碍（重要）

**`uContents.lfm` 有 189 个对象，但没有树控件。**

```
TMenuItem     156
TToolButton    26
TPopupMenu      2
TToolBar        2
TTimer          1
TFontDialog     1
TComboBox       1
────────────────
树控件           0
```

原版的树用的是**第三方 Delphi 控件**（`TElTree` / `TVirtualStringTree` 之类），
从 DFM 二进制流恢复时，未知控件类型被跳过。

**全局扫描结果**：至少 15 个窗口缺内容控件
`uContents` / `uOptions` / `uElementFilter` / `uFileBrowser` / `uHTMLForm` /
`uImgDown` / `uImgScaler` / `uCommanderDlg` / `uConceptEditor` / `uAlignDlg` ...

**结论**：这些窗口无法用原版布局恢复，只能用标准 LCL 控件重建。
外观会偏离原版，但功能可用。

对比：`uBrowser.lfm` **有** `TStringGrid`，所以浏览器窗口能恢复。

---

## 三个任务

### 任务 S：Contents 树窗口

**文件**：`units/uContents.pas`（独占）

**要做**：
1. 运行时创建 `TTreeView`（不改 `.lfm`）
   - 参考 `uElWind` 的做法：`TTreeView.Create(Self)`，`Parent := 某个容器`，`Align := alClient`
   - 但 `uContents.lfm` 里没有合适的容器——可能需要创建一个 `TPanel`
2. 用 `smnav.FlattenTree` 填充树
   - 每个节点显示：元素图标（Topic/Item/Concept）、标题、类型
   - 空槽过滤掉（`TitleId = -1`）
3. 展开/折叠状态保持
4. 点击节点 → 通知元素窗口显示该元素
5. 接右键菜单的关键项：
   - 新建子主题 / 新建子卡片
   - 删除
   - 重命名
   - 上下移动（改 contents 顺序）

**数量**：127 个空事件里，先做 **20 个核心的**

**难点**：
- 没有容器控件可挂，要自己造
- 通知元素窗口的机制（用回调还是全局引用）

---

### 任务 T：元素删除 / 恢复

**文件**：`units/smwrite.pas`（改）+ 新建 `units/smelementops.pas`

**要做**：
1. `DeleteElement(var Info, Conts, Slot)` — 逻辑删除
   - `titleTextId := -1`
   - `contents` 行：清 parent/first/last/prev/next，`flags := 1`
   - **维护兄弟链**（前一兄弟的 next 指向后一兄弟）
   - **维护祖先的 `+21`（子孙总数）和 `+25`（直接子数）**
   - 从组件块里移除该元素的组（可选，或者留着）
2. `RestoreElement(var Info, Conts, Slot, ParentSlot)` — 恢复
3. **维护 `info/emptyslots.dat`**
   - Agent N 之前说「没动它，如果原版复用空槽依赖它，需要后续单独处理」
   - 现在要查清楚：它的格式是什么？删元素后要不要更新？
4. 单元测试 + 原版验收

**难点**：
- `emptyslots.dat` 的语义未解
- 删元素后 `RepetitionHistory.dat` / `priority.sub` 要不要同步

---

### 任务 U：元素浏览器

**文件**：`units/uBrowser.pas`（独占）

**要做**：
1. `TStringGrid` 已存在，填充表格
   - 列：序号、类型、标题、Reps、Interval、AF、Ordinal、Priority
   - 数据来自 `smcollection.Elements` + `smsched.ReadSchedInfo`
2. 筛选按钮
   - Topics / Items / 全部 / 已记忆 / 未记忆
   - 用工具栏已有的 `TopicsBtn` / `MemorizedButton` 等
3. 排序（点列头）
4. 双击行 → 跳转到元素窗口
5. 多选 + 批量操作（删除、加进子集）

**数量**：132 个空事件里，先做 **25 个核心的**

**优势**：`TStringGrid` 已存在，不需要造控件

---

## 并行边界

| Agent | 改哪些文件 | 不改 |
|---|---|---|
| S | `uContents.pas` | 其他全部 |
| T | `smwrite.pas`、新建 `smelementops.pas` | `uContents.pas`、`uBrowser.pas` |
| U | `uBrowser.pas` | 其他全部 |

**互不重叠**，可以并行。

三个都要改 `sm19.lpi`（登记新单元）—— 这个会冲突，所以：
- **只有 T 需要新建单元**，S 和 U 不需要
- S 和 U 不改 `.lpi`
- T 改 `.lpi` 加 `smelementops`

---

## 共同的技术问题：窗口间通信

三个窗口都需要「通知元素窗口显示某元素」。

**方案**（选一个）：
- **A. 全局变量**：`sm19.lpr` 里有个 `ElWind: TElWind`，其他窗口直接引用
- **B. 回调**：每个窗口注册一个 `TNotifySlotEvent`
- **C. 消息**：`PostMessage` 给元素窗口

**先查现有代码怎么做的**（`sm19.lpr` 里 `ElWind` 是不是全局的）。

---

## 验收标准

每个任务都要：
1. **编译通过**：`lazbuild sm19.lpi`
2. **单元测试**（数据层任务）
3. **界面截图**（界面任务）
4. **原版验收**：改动后的集合用 `C:\supermemo\sm19.exe` 打开，确认能正常显示

---

## 时间估算

| 任务 | 估算 |
|---|---|
| S（Contents 树） | 较大（要造树控件 + 20 个菜单项） |
| T（删除/恢复） | 中等（数据层，有明确测试方法） |
| U（浏览器） | 中等（表格已存在，主要是填数据） |

三个并行，预计 **2~3 轮**完成。

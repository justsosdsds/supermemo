# 第二层任务计划：日常功能（约 350 个空事件）

日期：2026-12-01
前置：第一层（Contents 树 / 浏览器 / 删除恢复）基本完成
目标：让复刻版**能配置、能检索、能看统计**——不再是"只能做卡片"的状态

---

## 与第一层的差别

第一层遇到的最大障碍是 **`uContents.lfm` 没有树控件**（原版用第三方 Delphi 控件，
从 DFM 恢复时跳过）。第二层**没有这个问题**：

| 窗口 | 空事件 | 内容控件 |
|---|---|---|
| `uElParamDlg` 元素参数 | 26 | `TEdit×15` `TComboBox×3` `TMemo×2` |
| `uPriorityDlg` 优先级 | 13 | `TPaintBox×1` `TEdit×6` |
| `uMyFindDlg` 查找 | 16 | `TEdit×1` `TMemo×3` `TComboBox×1` |
| `uMyReplaceDlg` 替换 | 5 | `TEdit×2` |
| `uStats` 统计 | 12 | **`TStringGrid×1`** |
| `uPostponeDlg` 推迟 | 14 | `TEdit×18` `TComboBox×1` |
| `uSpreadPrioritiesDlg` 优先级分散 | 10 | `TEdit×6` |
| `uOptions` 选项 | 32 | `TEdit×15` `TComboBox×3` |
| `uElementFilter` 筛选 | 20 | `TEdit×22` |

**全部有现成控件，直接填数据即可。**

唯一例外是 `uSMMain`（393 个空事件）——它是菜单容器，本来就没有内容控件，
符合预期。

---

## 三个任务

### 任务 V：主窗口菜单（`uSMMain.pas`，393 个空事件）

**这是整个应用的入口**。五个菜单栏：
```
File    Edit    Search    Learn    View    Toolkit    Window    Help
```

**挑核心的接**（约 40 个）：

| 菜单 | 要接的项 |
|---|---|
| **File** | Open collection / Close / Import / Export / Exit |
| **Edit** | Undo / Cut / Copy / Paste（转发给 `TElWind`） |
| **Search** | Find（开 `TMyFindDlg`）/ Replace / Find next |
| **Learn** | Learn（开 `uLearnForm`）/ Statistics（开 `TStats`）/ Outstanding queue |
| **View** | Contents / Browser / Element window 的显示切换 |
| **Toolkit** | Options（开 `TOptions`）/ Registry / Plan / Workload |
| **Help** | About |

**实现方式**：
- 大部分是「打开某个窗口」→ `OpenRebuiltForm('contents')` 之类已有机制
- 少数是转发给元素窗口 → `ElWind.SomeAction`

**难点**：
- 393 个菜单项名字可能重复（`MenuItem1` / `MenuItem2`...），要靠 `.lfm` 里的 `Caption` 判断
- 先做一份「菜单项 → 功能」的映射表

---

### 任务 W：元素参数 / 优先级 / 推迟（63 个空事件）

**三个窗口，都是改元素的字段**。

#### `uElParamDlg`（26 个）— 元素参数对话框

显示和编辑：
- 标题（`TitleId` 对应的文本）
- 类型（Topic / Item / Concept）
- **AF**（A-Factor，用 `smnumcodec.DecodeAF` / `EncodeAF`）
- **Interval**（`+34`，同编码）
- **Reps**（`+14 >> 16`）
- **Ordinal**（`+103`，6 字节实数）
- 创建日期（`+20`）
- Template / Concept（`+61` / `+65`）

**保存时**：只写改过的字段，其他字节原样保留。

#### `uPriorityDlg`（13 个）— 优先级

SuperMemo 的优先级是 `priority.sub` 里的位置。
- 显示当前元素的优先级位置
- 设置新优先级（拖到某个位置）
- `TPaintBox` 可能用来画优先级分布图

**注意**：`priority.sub` 的语义**还没解**（Agent R 说 EXTEST 44 字节对 13 元素，数目对不上）。
必须先查清楚，或者先用**保守方案**（只读不写）。

#### `uPostponeDlg`（14 个）— 推迟

把卡片推到以后复习。
- 输入天数
- 或者选「明天 / 下周 / 下月」
- 实现：改 `interval`（`+34`），或者不动字段只记录

#### `uSpreadPrioritiesDlg`（10 个）— 优先级分散

把一批元素的优先级按区间重新分配。
- 输入区间（如 0~100）
- 按顺序平均分配

---

### 任务 X：查找 / 替换 / 统计（33 个空事件）

#### `uMyFindDlg`（16 个）+ `uMyReplaceDlg`（5 个）

**全文检索**：
- 在文本池（`registry/Text.rtx`）里搜
- 或者只搜当前集合的元素正文
- 结果列表（`TMemo` 或另外的控件）
- 替换：改文本记录

**注意**：替换会改 `Text.rtx`，要维护 `mem` / `lst` / `ptr`——
**最安全的做法是「新建文本记录 + 改元素指向」，不是原地改**（原地改会影响所有共享该记录的元素）。

#### `uStats`（12 个）— 统计

`TStringGrid` 已存在。显示：
- 每个元素的 reps / interval / AF / 下次复习日期
- 复习历史统计（`RepetitionHistory.dat`）
- 简单图表（如果时间允许）

---

## 并行边界

| Agent | 改哪些文件 |
|---|---|
| **V** | `uSMMain.pas` |
| **W** | `uElParamDlg.pas`、`uPriorityDlg.pas`、`uPostponeDlg.pas`、`uSpreadPrioritiesDlg.pas` |
| **X** | `uMyFindDlg.pas`、`uMyReplaceDlg.pas`、`uStats.pas` |

**互不重叠**。

**注意**：三个都可能需要改 `sm19.lpr`（加钩子）→ **先到先得，后到的改冲突部分要小心**。
建议：**只有 V 改 `sm19.lpr`**（主窗口是入口），W 和 X 不改。

---

## 共同的前置调查

三个任务都需要先搞清楚几件事：

1. **`priority.sub` 的语义**（44 字节 vs 13 元素，数目对不上）
   - 可能是「优先级队列的槽位列表」，但长度不等于元素数
   - 需要对比 `EXTEST` / `EXTEST_base` / 官方 `ABC`

2. **菜单项的 Caption**
   - `uSMMain.lfm` 里 393 个 `TMenuItem`，名字是 `MenuItem1..393` 之类
   - 要读 `.lfm` 的 `Caption` 才知道功能

3. **`TStats` 的列设计**
   - 原版显示什么？可以参考 `RepetitionHistory.dat` 的字段

---

## 验收标准

每个任务：
1. 编译通过 `lazbuild sm19.lpi`
2. 截图
3. 数据正确性（Python 独立解码对照）
4. **原版验收**：改动后用 `C:\supermemo\sm19.exe` 打开，能显示、不改盘

---

## 时间估算

| 任务 | 难度 | 说明 |
|---|---|---|
| V（主菜单） | 中 | 量大但简单（多数是打开窗口） |
| W（参数/优先级/推迟） | **较高** | `priority.sub` 语义未解是风险点 |
| X（查找/替换/统计） | 中 | 替换要小心文本池共享 |

预计 **2~3 轮**。

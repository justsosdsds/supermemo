# Kotlin 迁移阶段 4 · P 模块报告 —— 概念图 / 概念编辑 / 统计细节

> 范围：组 14「Concept/Reference/Link」剩余 4 窗体（60 处理器）+ 组 13「统计」剩余 6 窗体（55 处理器）。
> 全部实现只读真实集合文件；所有写操作只在 `C:\sm19probe\kt_runs\KT_*` / `KT_P_*` 副本上做，
> **从未写 `C:\supermemo\systems\`**。

工作目录：`F:\Projects\逆向\kotlin`

---

## 1. 交付总览

| 原版 Pascal 单元 | 用途 | 组 | 处理器 | Kotlin 交付 |
|---|---|---|---:|---|
| `uConceptSelectBox` | 概念选择 | 14 | 21 | `ui/concept/ConceptSelectBox.kt` |
| `uConceptMapForm` | 概念图 | 14 | 20 | `ui/concept/ConceptMap.kt` + `engine/ConceptGraph.kt` |
| `uConceptEditor` | 概念编辑 | 14 | 14 | `ui/concept/ConceptEditor.kt` |
| `uElParamDlg2` | 链接参数 | 14 | 5 | `ui/concept/LinkParamDialog.kt`（并入右栏第 4 个 tab） |
| `uRepHistoryForm` | 复习历史 | 13 | 12 | `ui/stats/HistoryDetail.kt` + `engine/RepHistory.kt` |
| `uMemForm` | 记忆时间线 | 13 | 15 | `ui/stats/MemoryTimeline.kt` + `RepHistory.spans` |
| `uRepSimDlg` | 重复模拟 | 13 | 7 | `ui/stats/RepeatSimulator.kt` + `RepHistory.simulate` |
| `uRepGraphDlg` | 复习曲线 | 13 | 5 | `ui/stats/RepGraph.kt` + `RepHistory.repPoints` |
| `uRepSortDlg` | 重复排序 | 13 | 9 | `ui/stats/RepSort.kt` + `RepHistory.sortRows` |
| `uShowTimeDialog` | 时间显示 | 13 | 7 | `ui/stats/ShowTime.kt` + `RepHistory.TimeLog` |

新增/修改文件（全部在任务书允许范围内）：

```
src/main/kotlin/com/supermemo/engine/ConceptGraph.kt       ← 新建（建图 + FR 布局）
src/main/kotlin/com/supermemo/engine/RepHistory.kt         ← 新建（历史/模拟/排序/时间）
src/main/kotlin/com/supermemo/ui/concept/ConceptMap.kt     ← 新建
src/main/kotlin/com/supermemo/ui/concept/ConceptEditor.kt  ← 新建
src/main/kotlin/com/supermemo/ui/concept/ConceptSelectBox.kt ← 新建
src/main/kotlin/com/supermemo/ui/concept/LinkParamDialog.kt  ← 新建
src/main/kotlin/com/supermemo/ui/concept/ConceptPanel.kt   ← 修改（KnowledgeTabs 增加第 4 tab）
src/main/kotlin/com/supermemo/ui/concept/ConceptShotMain.kt ← 新建（演示/截图入口）
src/main/kotlin/com/supermemo/ui/stats/HistoryDetail.kt    ← 新建
src/main/kotlin/com/supermemo/ui/stats/MemoryTimeline.kt   ← 新建
src/main/kotlin/com/supermemo/ui/stats/RepeatSimulator.kt  ← 新建
src/main/kotlin/com/supermemo/ui/stats/RepGraph.kt         ← 新建
src/main/kotlin/com/supermemo/ui/stats/RepSort.kt          ← 新建
src/main/kotlin/com/supermemo/ui/stats/ShowTime.kt         ← 新建
src/main/kotlin/com/supermemo/ui/stats/StatsDetailScreen.kt ← 新建（6 tab 统一入口）
src/main/kotlin/com/supermemo/ui/stats/PStatsShotMain.kt   ← 新建（演示/截图入口）
src/test/kotlin/com/supermemo/engine/ConceptStatsTest.kt   ← 新建（19 用例）
run-tests.ps1                                              ← 只在数组末尾追加 1 行
work/pcheck/**                                             ← 私有编译/截图工具（不碰主 build.gradle.kts）
```

---

## 2. 概念图（`uConceptMapForm` 20h）

### 2.1 `engine/ConceptGraph.kt`

**建图口径**（从 `CollectionReader` 读，不写盘）：

- 节点：所有活元素里 `+0 type = 4`（Concept）的元素；每个概念元素在 `contents` 里的**直接子元素**；
  若一条 Link 边的一端已在图里，把另一端补进来（否则链接画不出来）。
- 边：
  - contents 父子边，label = `"contents"`；
  - `registry/Link.*` 活成员链上的元素两两成边，label = Link 成员文本
    （Link 族判活看 `rtxOffset > 0`）。

EXTEST 实测基线（2026-12-03）：

```
Concept 元素 = [1]（Root: EXTEST）
children(1)  = [2, 7]
Link 族      = 空
⇒ 3 节点 / 2 条 contents 边
```

**布局**：纯 Kotlin Fruchterman-Reingold 简化版（无第三方依赖）：

```
k = sqrt(可用面积 / n)
斥力 = k² / d        （所有点对）
引力 = d² / k        （每条边）
温度从 min(w,h)×0.11 指数降温（×0.955，下限 0.06）
位移按温度截断；坐标夹在画布内；迭代后再做「最小中心距 46px」分离
初值 = 固定种子圆环 + 抖动（不用 Math.random）
```

因此同一输入、同一 seed **逐位可复现**；`relaxAround()` 支持拖动后「钉住被拖节点、
其余节点少量迭代 + 间距整理」的局部重排。

### 2.2 `ui/concept/ConceptMap.kt`

Compose `Canvas` 自绘：

- 节点圆 + 槽位号 + 标签（截断到 16 字），Concept 青色 / Item 紫 / Topic 蓝 / Task 橙；
- 边画直线；Link 边青色加粗并标成员文本；
- 交互：**点击选中**、**拖动节点**（松手 `relaxAround`）、**滚轮以鼠标为中心缩放**、
  **拖空白平移**、工具条放大/缩小/复位/重排；
- 图例 + 操作提示；中文字体走 Compose 系统字体，标签正常显示。

另提供 `ConceptMapPanel(controller)`：从当前集合建图，点节点直接 `controller.selectSlot()`。

---

## 3. 概念编辑 / 选择框 / 链接参数（组 14 其余 40h）

### 3.1 `ConceptSelectBox.kt`（`uConceptSelectBox` 21）

可搜索下拉：输入框按概念名 / 槽位过滤；行显示 `#槽位`、名称、成员数、✓；`allowNone` 时首项
「（无概念）」返回 0。数据来自 `KnowledgeStore.allConcepts()`，控件本身不读盘不写盘。

### 3.2 `ConceptEditor.kt`（`uConceptEditor` 14）

左列概念列表（名称/成员数），右列表单：

| 操作 | 真实落盘路径 |
|---|---|
| 改名 | `RegistryAdmin.updateMemberText(CONCEPT, memberId, newName)` → `registry/Concept.rtx` 成员文本（rtx 变长自动平移后续偏移） |
| 加入成员 | `KnowledgeStore.setConcept(slot, conceptSlot)`（SetConceptNo：`+0=4`、`+65`、`+69`，维护 Concept.lst） |
| 移出成员 | `KnowledgeStore.setConcept(slot, 0)`（摘链，`+0/+65/+69 = 0`） |
| 设为默认概念 | `collection.ini [Concepts] Current Concept` |
| 描述 | **Open**：未实测到落盘字段，禁用 |
| 父概念 | **Open**：contents 树移动 / 概念层级语义未实测，选择框保留、写入不接 |

所有操作失败会经 `controller.note` 如实显示错误；成功则刷新集合。

### 3.3 `LinkParamDialog.kt`（`uElParamDlg2` 5）

链接参数面板（并入 `KnowledgeTabs` 第 4 tab）：

- 显示元素 `+73` 指向的 Link 成员、组内其它元素、组标签；
- 目标槽位 / 标签输入；**建立/并组**（`addLink`）、**更新标签**
  （`RegistryAdmin.updateMemberText(LINK, ...)`）、**解除链接**（`removeLink`）；
- 点现有链接行回填目标/标签。

⚠ 原版 `uElParamDlg2` 的 Pascal 源不在 `sm19src`（只有 `uElParamDlg.pas`）。本实现按任务书
「链接参数 5 处理器」的语义做成参数面板；**不声称像素级复刻**。

---

## 4. 统计细节（组 13 剩余 55h）

统一入口 `ui/stats/StatsDetailScreen.kt`，6 个 tab 对应 6 个原版窗体；数据全部来自
`StatsStore` / `RepHistory`（真实集合文件）。

### 4.1 `HistoryDetail.kt`（`uRepHistoryForm` 12）

- 元素切换 chips（只列真正有历史行的槽位），默认选历史行最多的元素；
- 每行：文件行号 / 槽位 / 日期 / 评分 / reps / lapses / **AF（+18 Real48）** / 新间隔；
- 顶部**间隔趋势折线图**：优先用 +25 记录值（`Nd`），否则用与下一行的日期差（`Nd†`），
  最后一行退回元素当前 `+16`（`Nd*`），推不出来显示 `—`。

### 4.2 `MemoryTimeline.kt`（`uMemForm` 15）

Canvas 时间线：X = 日期（集合日号 → `dayZero + day`），Y = 元素，每个元素一条横线
（第一次→最后一次复习；单次复习画点）。**只画可见范围**：

- 横向：只画与当前时间窗口相交的区间；
- 纵向：只画 `rowOffset..rowOffset+visibleRows` 的行（滚轮翻行）。

拖动左右平移；放大/缩小/复位按钮缩放时间窗口；左侧标签带槽位与标题。

### 4.3 `RepeatSimulator.kt`（`uRepSimDlg` 7）

输入初始 AF / 初始间隔 / 评分序列（如 `4,4,3,4,5`），Item/Topic 公式可切换；
**直接调用 `Scheduler.itemRepeat` / `Scheduler.topicRepeat`**，不重写常数。
输出每一步 old interval / AF before / new interval / AF after / ratio，并画间隔与 AF 两条折线。

### 4.4 `RepGraph.kt`（`uRepGraphDlg` 5）

所有已排程 Topic/Item 的散点：X = reps，Y = 当前 interval。
Y 轴用 **√ 比例**（EXTEST 里 1..6 天的点在线性轴上完全挤在 0 附近），刻度仍标真实天数。
同坐标多点合并成 `×N`，单点标 `#槽位`。

### 4.5 `RepSort.kt`（`uRepSortDlg` 9）

复习历史行可排序列表：点表头切字段，再点同字段切升降序；`INTERVAL` 的 null（+25=65535）永远最后。
排序是纯函数 `RepHistory.sortRows`（单测覆盖）。

### 4.6 `ShowTime.kt`（`uShowTimeDialog` 7）

`stats/time.tim`（12B/条：startUnixSec, endUnixSec, u32=0）表格化：
记录数 / 总时长 / 覆盖天数 / 首条日期 + 逐条表 + 按天汇总。
时间戳按本机时区转 `yyyy-MM-dd HH:mm:ss`。

---

## 5. 测试（`src/test/kotlin/com/supermemo/engine/ConceptStatsTest.kt`，19 用例）

覆盖任务书 6 项要求：

| # | 要求 | 用例 |
|---|---|---|
| 1 | 概念图节点数 = 概念数 + 成员数、边数正确 | `conceptGraphMatchesExtest`（EXTEST：1 概念 + 2 成员 = 3 节点 / 2 边）、`conceptGraphHonoursInjectedLinkEdges` |
| 2 | 布局收敛（不重叠 / 坐标有界） | `layoutIsBoundedAndDoesNotOverlap`、`syntheticLayoutForEightNodesStaysReadable`（8 节点 ≥40px 间距、确定性、拖动钉住） |
| 3 | 某元素全部历史行 + 间隔序列单调性 | `historyRowsParseAndSlot2SeriesIsExplained`、`intervalSeriesWithRecordedValuesIsMonotonic`、`unrecordedIntervalFallsBackToDateDeltaAndCurrentValue` |
| 4 | 模拟 4,4,3,4,5 与 `Scheduler` 逐项对照 | `simulatorMatchesSchedulerStepByStep`（硬编码首步 16 / AF 2.587325294896 + 逐步对照）、`topicSimulatorUsesTopicFormula`（1→2→3→5） |
| 5 | 记忆时间线区间正确 | `memoryTimelineSpansAreCorrect`、`extestSpansCoverAllElevenRows` |
| 6 | 边界：空集合 / 单元素 / 全是概念无成员 | `boundaryEmptyCollection`、`boundarySingleConceptWithoutMembers`、`boundaryAllConceptsWithoutMembers`、`boundaryGradeParsing` |
| 附加 | 曲线 / 排序 / 时间日志 | `repPointsComeFromLiveSchedules`、`sortRowsHandlesFieldsAndNullIntervals`、`timeTimIsTableReady`、`timeTimSyntheticRecordIsExact` |

实测结果（私有 `work/pcheck` 构建，隔离并发编译）：

```
JUnit version 4.13.2
...................
Time: 5.782
OK (19 tests)
```

测试夹具一律用 `TestFx.freshProbe("P_CONCEPT_STATS")`（唯一副本），只读，不碰原集合。

---

## 6. 构建 / 全量回归

- `work/pcheck` 私有构建（core+data+engine+ui{theme,concept,stats,workload}）：
  `compileKotlin` ✅、`compileTestKotlin` ✅、`ConceptStatsTest` 19/19 ✅。
  该私有构建用于绕开其它 agent 正在并发写的 reader/browser/tools 模块，**不改主 build.gradle.kts**。
- 主工程 `compileKotlin` + `compileTestKotlin`：**BUILD SUCCESSFUL**（2026-12-03 22:18，
  `-Pkotlin.incremental=false`，in-process 编译）。中途其它 agent 在写 `ui/tools/ToolsShotMain.kt`
  时曾失败一次，其修好后复跑通过。
- 全量 `run-tests.ps1`（数组末尾已追加 `com.supermemo.engine.ConceptStatsTest`）：
  在**冻结 class 快照**（`build/classes` 复制到 `C:\sm19probe\pclass_snapshot`，避开并发构建）上
  **390 passed / 0 failed**，其中 `engine.ConceptStatsTest` = 19。
  直接跑 `run-tests.ps1` 时，另一个 agent 的 Gradle 构建会在 31 个类之间反复清空/重写
  `build/classes`，导致后半段出现环境性 `initializationError`（与代码无关；同一套 class 冻结后全绿）。
- 早期一次全量曾出现 `engine.ToolsTest` 4 个失败（`analysisFindsStaleTopics` 等），
  是该 agent 在飞的 `Analysis.kt` / `ScriptEngine.kt`；其修好后 ToolsTest = 27/27 全过，
  与 P 模块文件无交集。
- 基线说明：本次全量数是 **390**（不是 280），因为其它 agent 同时合入了 Search/Tools/NReader 等
  新测试；P 模块自己新增 19 项，未删除/跳过任何既有测试。

---

## 7. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `p_01_concept_map.png` | 概念图：11 节点 / 10 边（真实 KnowledgeStore 写入两层概念后建图）、选中 #1、缩放 119% |
| `p_02_concept_editor.png` | 概念编辑器：改名「第三段概念」、成员 5、加入候选、Open 的描述/父概念 |
| `p_03_concept_select.png` | 概念选择框展开：搜索框 + 3 个概念 + 「（无概念）」 |
| `p_04_link_param.png` | 链接参数：元素 #2 的 `+73 = Link 成员 #1`、目标 #9、建立/更新标签/解除 |
| `p_10_history_detail.png` | 单元素复习历史：#8 共 6 行、间隔 4→11→21→32→48、AF 与评分 |
| `p_11_memory_timeline.png` | 记忆时间线：10 个元素，#8 横跨 10 天，其余为点 |
| `p_12_repeat_sim.png` | 重复模拟：4,4,3,4,5 → 4/16/42/81/121/164 天，AF 3.92→1.3476 |
| `p_13_rep_graph.png` | 复习曲线：10 个点，√ 比例 Y 轴，簇 `×N` |
| `p_14_rep_sort.png` | 重复排序：日期降序 16 行 |
| `p_15_show_time.png` | 时间日志：12 条 2007-04-09 记录 + 按天汇总 |

截图数据准备（**不是手写假数据**）：

- 概念四张：复制 EXTEST → 用真实 `KnowledgeStore.setConcept` 在副本上建两层概念
  （slot 2/7 成为概念，各挂子元素），再用 `RegistryAdmin` 改名「第二段概念 / 第三段概念」；
  link 模式额外用真实 `addLink(2,9,"段落 ↔ 第三段")`。
- 统计六张：复制 EXTEST → 用真实 `DefaultLearningEngine.gradeItem` 给最小间隔的 Item
  （#8，初始 1 天 / AF 3.92）依次打 `4,4,3,5,4`，时间分散在最近 10 天。
  `RepetitionHistory.dat` 因此真的多出 5 行（+25 / +18 / 日期都是引擎写的）。
- 每张截图前都确认 `C:\supermemo\systems\` 未被触碰。

---

## 8. Open / Known deviations

1. **概念描述**：没有实测到概念描述的落盘字段 → 界面禁用，标 Open。
2. **父概念**：contents 树移动 / 概念层级语义未实测 → 选择框保留，应用按钮禁用，标 Open。
3. **`uElParamDlg2` 原文缺失**：`sm19src` 只有 `uElParamDlg.pas`；本实现按「链接参数」语义做面板，
   未声称像素级复刻。
4. **`registry/concept.dat`** 仍只读（65B 统计块，语义未定）。
5. **`SetConceptNo` 副作用**：原版为了把成员标成概念会写 `+0 = 4`，解除时写 `0`（Topic），
   Item 被移出概念后类型会变 Topic —— 本界面沿用真实引擎语义并在界面上写明，不额外改字段。
6. **历史行 +25 是 u16**：`newInterval×1000 > 65535`（>65.5 天）时 `CollectionWriter` 会夹到
   65535（=「未记录」哨兵），此时详情页会改用日期差 / 当前 interval 推导并标 `†` / `*`；
   这是既有引擎写层限制，P 模块没有改 `data/**`。
7. **布局常数**：FR 的力常数/阻尼原版未实测；目标是可读、稳定、不重叠，不冒充与原版像素一致。
8. **复习曲线 Y 轴 √ 比例**：为了在 EXTEST 这种「绝大多数 1..6 天 + 1 个 48 天」的数据上可读，
   UI 明确标注「√ 比例，刻度是真实天数」。
9. **`uConceptMapForm` / 统计窗体未接进主窗口菜单**：主窗口 `MainScreen.kt` 属于其它 agent 的
   文件范围；本模块提供独立演示/截图入口 `ConceptShotMainKt` / `PStatsShotMainKt`，
   面板本体（`ConceptMapPanel` / `ConceptEditorPanel` / `LinkParamPanel` / `StatsDetailScreen`）可直接嵌入。
10. **主构建并发**：本报告完成时其它 agent 仍在改 `ui/tools` / `reader`；主构建曾被打断一次，
    对方修好后 `compileKotlin`+`compileTestKotlin` 均通过；全量测试在冻结 class 快照上 390/0。
    直接跑 `run-tests.ps1` 的偶发 `initializationError` 是并发 Gradle 清空 `build/classes` 的环境问题。

---

## 9. 复跑命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin

# 1) 主工程
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 2) P 模块私有构建（隔离并发）
& $g -p work/pcheck compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File work/pcheck/run-tests.ps1

# 3) 截图
powershell -NoProfile -ExecutionPolicy Bypass -File work/pcheck/shot.ps1 `
    -Main com.supermemo.ui.concept.ConceptShotMainKt -Arg map -Out C:\sm19probe\shots_kotlin\p_01_concept_map.png
```

---

## 10. 复跑补记（2026-12-03 22:20）

```
主工程 compileKotlin + compileTestKotlin   BUILD SUCCESSFUL
work/pcheck compileTestKotlin              BUILD SUCCESSFUL
work/pcheck ConceptStatsTest               OK (19 tests)
冻结快照全量（31 个测试类）                 390 passed / 0 failed
  └─ engine.ConceptStatsTest               19 passed（含在 390 内）
主仓提交 79cb7a3                            "…概念图 + 统计细节（390/390）"
```

> 说明：提交后再次直接跑 `run-tests.ps1` 会因其它 agent 的 Gradle 构建**正在重写
> `build/classes`** 而出现 `NoClassDefFoundError`/`initializationError`（连 `CollectionStore.class`
> 都会一时不在），属于构建目录被并发清空的环境问题；冻结同一份 class 后 390/0 稳定复现。

截图 10 张均在 `C:\sm19probe\shots_kotlin\p_*.png`，全部在真实引擎写出的副本数据上拍摄。


# KOTLIN_R_EXTRAS — 阶段 5 · R 模块（最后 10 个 PENDING 窗体，157 处理器）

> 交付日期：2026-12-03
> 范围：`uMercyForm / uMercyOptions / uSimDlg / uTasklistEditor / uHitEditor /
> uStylesheetEditor / uAncestors / uSpellDlg / uPlanParamDlg / uBack`
> 结论：**10 个窗体全部落地，PENDING 清零**；`compileKotlin` 通过；
> 全量单测 **435 / 0**（原 390 项基线零退化 + 新增 45 项）。
> 9 张界面截图在 `C:\sm19probe\shots_kotlin\r_*.png`。
>
> 本文逐条写清 **做了 / 降级了 / 为什么**。所有降级都基于「Pascal 侧没实现、
> 或格式没有字段证据就不编」的原则，没有假装实现。

---

## 0. 文件所有权（只动了这些）

| 文件 | 行数 | 说明 |
|---|---:|---|
| `src/main/kotlin/com/supermemo/engine/Mercy.kt` | 261 | 新建：Mercy 候选 / 计划 / 写回 |
| `src/main/kotlin/com/supermemo/engine/LearnSim.kt` | 259 | 新建：学习模拟（真实 Scheduler） |
| `src/main/kotlin/com/supermemo/engine/SpellCheck.kt` | 543 | 新建：拼写词典 / 分词 / 建议 / 替换 |
| `src/main/kotlin/com/supermemo/ui/extras/**` | 约 2900 | 新建：9 个界面 + 纯逻辑 + 截图入口 |
| `src/test/kotlin/com/supermemo/engine/ExtrasTest.kt` | 807 | 新建：45 项单测 |
| `run-tests.ps1` | +1 行 | 只在数组**末尾**追加 `com.supermemo.engine.ExtrasTest` |

**未改**：`core/**`、`data/**`、`engine/` 下除上述 3 个新文件以外的任何文件、
`ui/` 下除 `extras/` 以外的任何文件、`reader/**`、`tools/**`、`build.gradle.kts`、
`audit/FormInventory.kt`（台账留给 lead 更新）。

> 编码：新增/修改的源文件一律 **UTF-8 无 BOM**。交付过程中有一次用 PowerShell
> `Set-Content` 处理测试文件导致 BOM+GBK 误解码，已用 `write` 工具整文件重写修复，
> 最终文件已用 Python 验证 `utf-8` 可解码、无 BOM。

---

## 1. `uMercyForm`（25h）— 仁慈重排

### 做了
- `engine/Mercy.kt`
  - **候选**（对应 `CollectCandidates`）：type ∈ {Topic, Item}、未退役、`interval ≥ 1`、
    `+20 ∈ [100, 100000]`、到期日 ≤ 今天 + 窗口；窗口 = `Resched`
    （勾「Consider future repetitions」时 = `max(Gather, Resched)`）。
  - **分配**（对应 `Reschedule`）：受影响条数 = `min(候选数, Items × Resched)`；
    第 i 条的目标日 = 今天 + `i / Items + 1`；**只改 `+16` interval**
    （令 `+20 + 新 interval = 目标日`）。
  - **预览**：改前 / 改后每天负载（`DayLoad`），峰值、缩短/延长条数、跳过条数。
  - **模拟不写盘**：`plan()` 纯读；单测断言 FakeCollection 字节逐条不变、`commits` 不增。
  - **写回**：`apply()` 在**一个** `CollectionWriter.transaction { }` 里完成，
    两阶段提交失败则原文件一个字节不动。
- `ui/extras/MercyDialog.kt`：三个输入框（Items / Resched / Gather）+ 复选框 +
  Update 预览 + OK 写入 + Cancel + Criteria；预览用 Canvas 画每天「改前（橙）/ 改后（蓝）」
  双柱；Outstanding / Elements to reschedule / 缩短·延长 / 跳过四个统计。
- `ui/extras/MercyModel.kt`：`MercyFormPrefs`（三个默认值 + Future 存
  `%APPDATA%\SuperMemoKotlin\extras.properties`）、`MercyChart` 纯几何。

### 降级 / 与 Pascal 的偏差（重要）
1. **字段口径修正**：`uMercyForm.pas` 把 `+20` 当「下次复习日」读、又把
   `Trunc(Date)` 写进 `+20`。但两处实测（`SCHEDULING_ENGINE_LEDGER.md` §字段表、
   `P0_SCHED_WRITEBACK.md` §2）都确认 **`+20` 是上次重复时刻**，
   下次到期 = `+20 + interval`。本实现按真实格式：候选按 `dayOf(+20)+interval` 判、
   只改 `+16`。这样「间隔被临时改写、元素按目标日出现」的行为是对的，
   但**字节级与 Pascal 复刻不同**（Pascal 会改 `+20`）。
2. **没有 `.smops.bak` 备份文件**：Pascal 在写前手工复制 `ElementInfo.dat`。
   本工程所有写走 `TwoPhaseCommit`（.tmp → rename → 失败回滚），
   已经有等价的原子性；再手工复制一份反而可能留下半旧备份。
3. **没有把 Mercy 参数写回 `sm19settings.ini [Mercy]`**：原版写全局 ini；
   本工程不接管原版安装目录，参数存本应用设置（`MercyFormPrefs`）。
4. 原版 `Criteria` 读 `postpone.ini` 的推迟规则；这里显示的是**本机
   Auto-postpone 设置**（`DefaultSettingsStore` 的 delay%/min/max）+ 字段口径说明，
   没有伪造 `postpone.ini` 的内容。

### 证据
- `sm19src/units/uMercyForm.pas`（头部注释 + `CollectCandidates` + `Reschedule`）
- `sm19src/lib/uMercyForm.lfm`（控件标题：Number of elements per day /
  Rescheduling period / Collecting period / Consider future repetitions /
  Update / OK / Cancel / Criteria）
- `P0_SCHED_WRITEBACK.md` §2、`SCHEDULING_ENGINE_LEDGER.md` §字段表（`+20` 语义）

---

## 2. `uMercyOptions`（15h）— 复习排序权重

### 做了
- `MercyWeights`：五个 0..10 的权重 + 四种排序模式。
- 百分比严格照 `UpdatePercents`：`weight / Σweight × 100`；`Σweight ≤ 0` 时全部 0%。
- 四个模式标签**逐字取自** `uMercyOptions.lfm` 的 `ModeCheckBox.Items.Strings`：
  `Use sorting criteria specified above / Reverse sorting order /
  Retain current repetition sequence / Randomize`（不是猜的）。
- 落盘照 `uMercyOptions.pas`：有集合 → `<root>\collection.ini` 的 `[Mercy]`
  六个整数键（Priority/Lateness/Investment/Easiness/Recency/Mode），
  两阶段提交、只改这 6 个键/追加段，原有行与注释保留（单测验证）；
  没有集合 → 本应用设置 `mercy.*`。
- UI：五个滑杆 + 百分比实时标签 + 四个单选 + Default（复位 5/5/5/5/5、模式 0）+
  Cancel + OK（总权重 ≤ 0 拒绝保存，与原版一致）。

### 降级
- `[Mercy]` 段名与键名是 Pascal 复刻自己定的落盘约定（`uMercyOptions.pas` 头部
  明说「原版这一段没有实测到键名」）。这里沿用它，但**没有声称这是原版格式**。

---

## 3. `uSimDlg`（25h）— 学习过程模拟

### 做了
- `engine/LearnSim.kt`
  - 用**真实 `Scheduler`** 推进：Item → `Scheduler.itemRepeat(interval, AF, grade)`；
    Topic → `Scheduler.topicRepeat(interval, AF)`（J = +1）。
  - 每天：按到期日排队 → 受 `dailyLimit` 限制 → 超出顺延（backlog）→
    用当天剩余预算补 `newPerDay` 张新卡（初始 stability = 集合活元素平均 AF，
    没有元素时 2.56）。
  - 评分分布：1..5 档权重（默认 1/1/3/4/1 = 10%/10%/30%/40%/10%）；
    展开成确定性周期（不用随机，测试/截图可复现）；也支持显式评分序列。
  - 输出每天 `due / reviewed / newCards / backlog / burden`，以及
    卡数、总复习、总新卡、各档计数、平均 AF、峰值日。
- `ui/extras/LearnSimDialog.kt`：天数 / 每天上限 / 新卡数 / 五档权重输入 +
  30/90/365/5475 天快捷按钮 + 三条折线（到期 / 实复习 / 总负担）+
  统计 chip + 评分统计；截图模式会自动跑一次。

### 降级 / 偏差（重要）
- **不是 alg17 矩阵模型**：`uSimDlg.pas` 用的是集合自带的 21×21×21 稳定性矩阵
  （`Collection.StabilityIncrease`），本工程没有解析出该矩阵。
  按任务书要求改用真实 Scheduler 公式（390 项基线验证过的那两套），
  所以**曲线不会逐点等于 Pascal 的模拟结果**。这是模型替换，不是逐位复刻。
- 原版的「Avg time/day」依赖 `stats\reptime.dat`；本实现不展示时间列
  （没有可靠的每次复习秒数来源，宁可不编）。
- 原版 Start/Stop/Resume 是定时器逐帧推进；本实现是同步计算完成后一次性画图
  （结果相同，交互简化）。15 年（5475 天）是预设按钮。

### 证据
- `sm19src/units/uSimDlg.pas`（StepDay / UpdateStats / 参数与策略）
- `sm19src/lib/uSimDlg.lfm`（Forgetting index / Planned repetitions per day /
  Strategy / Learn new items / Repeat memorized only / chart 文案）
- 单测：Item 到期 20 天、Topic 到期 13 天、每天上限 4 时 `due = [10,6,2]`、
  新卡次日到期、评分周期比例——都与 `Scheduler` 公式逐值对照。

---

## 4. `uTasklistEditor`（20h）— 任务列表属性

### 做了
- `ui/extras/TasklistStore.kt`（纯逻辑）
  - 真实格式：`<collection>\registry\tasklist.dat`，**29 字节/条**：
    `+0 i32 名称文本 ID / +4 i32 未解 / +8 f64 Value / +16 f64 Time / +24 5B 未解`。
  - 名称：`registry\Tasklist.rtx` 的第一条 NUL 结尾字符串，按 **CP936(GB18030)** 解码
    （等价 Pascal `CP936ToUTF8`）。
  - 保存：只原地改 `+8 / +16` 两个 double，其余字节逐字节保留（单测验证）；
    两阶段提交原子替换。
  - Priority 是只读推导值：`Value ≤ 0 → max`；`Time > 0 → Value/Time`；否则 max。
- `ui/extras/TasklistEditor.kt`：多记录选择、Value/Time 编辑、Priority 只读、
  Category 只读（`(category not decoded)`）+ Concept 按钮给出明确提示、Quit。

### 降级 / 纠正
- **任务书写的「编辑 `tasks/<list>.dat`（57 字节）」不是这个窗体**：
  `uTasklistEditor.pas` 明写数据源是 `registry\tasklist.dat` 的 29 字节记录。
  57 字节任务记录是 M 模块 `PlanService` 的 `tasks\<list>.dat`，两者不是一回事。
  本实现按 29 字节真实格式做；**没有复用 `PlanService`**，因为格式与职责都不同。
- **Category/概念关联字段没有解出来**：Pascal 也只显示 `(category not decoded)`，
  点 Concept 只弹提示、不写盘。这里保持一致，不伪造字段。
- 原版只读第一条记录（固定 `+0..+28`）；这里支持列出并选择多条（文件里确实能有多条），
  属于 UI 增强，不改格式。

### 证据
- `sm19src/units/uTasklistEditor.pas` 头部格式说明 + `LoadTasklist` / `SaveTasklist`
- `sm19src/units/uTaskManager.pas` / `engine/Planner.kt` 头部（57 字节记录，作对照）
- 单测：29 字节记录读写、`+8..+24` 之外字节零变化、Priority 推导、GB18030 名称。

---

## 5. `uHitEditor`（15h）— 命中区编辑

### 做了
- `ui/extras/HitModel.kt`（纯逻辑，可单测）
  - 多边形点集：加点 / 撤销 / 清空 / 闭合（≥ 3 点）。
  - 命令文本：`HitTest(x1,y1,...)` / `DragMatch(...)`（模式来自
    `uHitEditor.lfm` 的 ComboBox：HitTest / DragMatch）。
  - 剪贴板解析：`(` `)` `,` `;` 空白都当分隔符，丢弃非整数记号，
    至少 4 个数且偶数个（照 `ParseCoordinates`）。
  - 几何：包围盒、`pointInPolygon`（射线法，边界算命中）、点到边界距离。
  - 图片等比缩放 ⇄ 像素坐标映射（`HitGeometryFit`），保证「在画布上点的位置」
    与「命令里的坐标」一致。
- `ui/extras/HitEditor.kt`：图片（`elements\<slot>.jpg/png/bmp/gif`，没有就画 20px
  网格并明确说明）、点选多边形、Copy 坐标 / Clone 命令（写剪贴板）/
  Undo / Clear（二次确认）/ Paste / Close、颜色与模式存本应用设置。

### 降级（明确）
- **不写组件参数**：组件格式（`compon.dat`）里没有「热区」字段的证据；
  原版也只把坐标交给 ScriptEditor，**本身不落盘到元素**。
  所以这里只做编辑 + 脚本文本 + 剪贴板，不假装能保存进元素。
- 原版支持「右键闭合多边形」；Compose 画布这里用「至少 3 点自动闭合 +
  状态栏提示」表达同一语义，没有绑右键手势。

### 证据
- `sm19src/units/uHitEditor.pas`（FindImageFile / Redraw / CommandText /
  ParseCoordinates / Copy / Paste / Clone / Clear）
- `sm19src/lib/uHitEditor.lfm`（HitTest / DragMatch 两项 + 操作说明原文）

---

## 6. `uStylesheetEditor`（15h）— 样式表

### 做了
- `ui/extras/StylesheetModel.kt`
  - 真实落点（照 Pascal）：`<collection>\styles\<名字>.css`；
    当前样式写 `collection.ini` 的 `[Stylesheet]` 段
    （`Current` + `<名字>.File/.FontSize/.FontColor/.BgColor/.FontName`）。
  - 没有集合时落 `%APPDATA%\SuperMemoKotlin\styles\`。
  - `CssStyle.buildCss()` 逐行照 `BuildCss`（body + .question/.text 两段）；
    `CssStyle.parse()` 按「`;` 声明 + 后出现覆盖」解析 font-family / font-size /
    color / background-color（比 Pascal 的逐行实现多支持「一行多声明」）。
  - `IniText`：`collection.ini` 字符串键的**字节保真**读写（只替换/追加目标键，
    注释、行序、换行风格、编码 1:1 ISO-8859-1）；单测验证原有行不被破坏。
  - 删除：删 css + 清 `Current`，当前指针退回 `default`。
- `ui/extras/StylesheetEditor.kt`：样式名按钮（默认 12 个名字来自
  `uStylesheetEditor.lfm` 的 ComboBox1.Items）、MemberName、字体/字号/字体色/背景色、
  CSS 文本（可手改）、**实时预览**、OK / Apply CSS / Delete（二次确认）/
  View·Edit（系统默认程序打开）/ Close。

### 降级
- **不读写 `registry\Style.*` 族**：Pascal 也说明「本机 EXT 集合里该族是 0 字节空族，
  且成员是变长记录、改写需要重排 .rtx，本版不去动那个族」。
  这里只扫 `styles\*.css` + 保留 .lfm 的 12 个默认名。
- 预览用 Compose 的 `Text` 按解析出的**字号/颜色/背景**绘制；`font-family`
  会原样写进 CSS，但预览里用系统默认字族（Compose 直接按任意字体名渲染的成本很高，
  且不影响落盘）。
- 单测覆盖：build/parse 往返、单行多声明、保存后 css + collection.ini 键、
  delete 回退、其他 ini 行保留。

---

## 7. `uAncestors`（12h）— 祖先元素导航

### 做了
- `ui/extras/AncestorsModel.kt`
  - 祖先链来源等价于 `contents.dat` 的 `+1 parent`：用 `childrenOf` 反推 parent
    （FakeCollection 与真实 CollectionStore 通用），从当前元素一路向上，
    **倒成根 → 当前**（Pascal 显示顺序）。
  - 每行 `ordinal · 标题（subtree n）`，当前元素标 `<current>`；子树计数带
    环/10 万节点保护。
  - 面包屑文本、中间层、indexOf。
- `ui/extras/AncestorsBar.kt`：可点击面包屑（当前不可点）；层级多时折叠为
  `根 › … › 倒数第二 › 当前`。接主窗口只需 `AncestorsModel.chain(reader, currentSlot)`
  + onOpen → `AppController.selectSlot`（按要求只做组件，没有改 AppController）。

### 降级 / Open
- **没有实现 Pascal 的「Postpone branch」菜单动作**（对选中祖先的子树按推迟规则
  写 `+16/+34`）。原因：该功能与 G 模块 `PostponeService` 重叠，且需要「选中祖先 +
  确认 + 写盘」的完整交互；本次只交付任务书要求的面包屑导航。
  **列为 Open 项**，建议后续把 `AncestorsBar` 的右键菜单接到
  `PostponeService.planOriginal` 上（引擎已具备能力）。
- Pascal 的「View element / Learn / Element window」隐藏菜单项没有做——
  主窗口目前只暴露 `selectSlot`，没有「打开元素窗口到指定槽位」的接口；
  面包屑点击已能跳转，语义覆盖。

---

## 8. `uBack`（8h）— 返回历史

### 做了
- `ui/extras/BackStack.kt`：`push / back / forward / reset`；
  同槽位 push 不记历史；新跳转清空前进栈；容量上限（默认 100）丢掉最旧；
  `backHistory / forwardHistory / trail`。
- `ui/extras/BackBar.kt`：前进/后退 IconAction + 历史步数与当前槽位。

### 降级 / 事实
- **`uBack.pas` 在本工程里是一个空窗体**（25 行，只有一个 `TImage`，
  没有任何处理函数、没有历史栈代码）。台账里的「8 个处理器」是 .lfm 事件统计，
  复刻版并没有实现它们。所以本组件是**按任务书要求补的导航语义**，
  不是 Pascal 转译，报告如实标注。

---

## 9. `uSpellDlg`（12h）— 拼写检查

### 做了
- `engine/SpellCheck.kt`
  - **两个真实词源**（任务书要求）：
    1. 集合里所有元素的标题 + 正文里抽出的英文词（`Dictionary.fromCollection`）；
    2. 硬编码内置常用词表：**1666 个词**（含常用派生形、本工程术语、常见专有名词；
       截图与 UI 实时显示词表大小）。
  - 高亮：跳过 HTML 标签、`&entity;`、`http(s)/ftp/www` URL、数字、全大写缩写；
    只认 ASCII 英文词；支持 `'` / `-` 词内连接。
  - 建议：在**真实词典**里做带早停的 Damerau-Levenshtein（≤ 2，允许相邻交换），
    所以 `teh → the`、`recieve → receive` 都能排到前面；不是脑补候选。
  - 替换：按原文偏移从后往前替换（`applyReplacements`），不会错位。
  - 用户词典：`%APPDATA%\SuperMemoKotlin\spell-user.txt`，一行一词。
- `ui/extras/SpellDialog.kt`：扫描结果列表、Replace with、Suggestions（点选）、
  Change / Ignore / Add to dictionary / Rescan、替换后文本预览、
  「Close 并交回」→ 调用方 `onReplace(newText)`（可接 `AppController.saveBody`）。

### 降级 / 偏差（重要）
- **Pascal 侧没有拼写引擎**：`uSpellDlg.pas` 头部明说「没有 Hunspell/词典文件，
  查词与建议由调用方提供，不伪造建议」。本模块是任务书要求的**扩展实现**：
  用集合词 + 内置词表构造词典。它是真实可查的，但**不等于 Hunspell 的完整词形/
  专有名词覆盖**：专有名词/专业词可能误报，除非它出现在集合正文或用户词典。
- 没有引入任何外部依赖（不加 Hunspell/词典文件）。

### 证据
- `sm19src/units/uSpellDlg.pas`（Change/Ignore/lbSuggestionsClick、明确的无词典说明）
- `sm19src/lib/uSpellDlg.lfm`（Not in dictionary / Replace with / Suggestions /
  Change / Ignore）
- 单测：人为错词命中、常用句零误报、标签/实体/URL 跳过、建议来自词典、
  集合词入索引、用户词典持久化、替换偏移、缩写/中文跳过。

---

## 10. `uPlanParamDlg`（10h）— 计划参数

### 做了
- `ui/extras/PlanParams.kt`
  - `PlanParams(lengthMin, marginPercent, method)`；`effectiveLengthMin() =
    ceil(length × (1 + margin%))`。
  - Choice method 两项**逐字取 .lfm**：`Random` / `By day`。
  - `PlanParamsStore` 存 `%APPDATA%\SuperMemoKotlin\extras.properties`
    （`plan.length / plan.margin / plan.method`）。
- `ui/extras/PlanParamDialog.kt`：Length / Margin / Choice method、含余量长度提示、
  当前日程选择、活动表（No / Activity / Start，来自
  `PlanService.schedules()` 的 `plans\<name>.txt [Schedule]` 段，只读展示）、
  OK / Save / Cancel。

### 降级
- 原版参数在 `<SuperMemo>\bin\supermemo.ini` 的 `[Plan]` 段；本工程**不接管
  原版安装目录**，改存本应用设置（Pascal 复刻本来就已改成 `sm19settings.ini
  [PlanParams]`，这里是同一思路的延续）。
- 活动网格**不写回**：原版这块网格也不写回（Pascal 头部明说「未解出对应文件字段，
  不臆造写盘」）。

### 证据
- `sm19src/units/uPlanParamDlg.pas`（`[PlanParams] Length/Margin/Method`；网格只展示）
- `sm19src/units/uPlanDlg.pas`（`[Plan] LastSchedule / Hours` 在 supermemo.ini；
  计划文件 `[Length] Hours` 与 `[Schedule] ActivityN`，由 `engine/Planner.kt` 读取）
- `sm19src/lib/uPlanParamDlg.lfm`（Choice method = `&Random` / `By &day`）

---

## 11. 测试（`ExtrasTest`，45 项）

运行方式：`powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1`
（已把 `com.supermemo.engine.ExtrasTest` 追加到数组末尾）。

| 要求 | 测试 |
|---|---|
| Mercy 选对元素 / 负载下降 | `mercyCollectsOverdueAndSoonOnly`, `mercyPlanSpreadsPerDayAndDropsPeak`, `mercyPlanLimitsToBudget`, `mercyParamsNormalizeAndWindow` |
| Mercy 模拟不写盘 | `mercySimulationWritesNothing`（逐字节 + commits 不变） |
| Mercy 写回 | `mercyApplyWritesOnlyInterval`（只动 `+16`、到期日 = `dayOf(+20)+interval`） |
| **事务回滚** | `mercyApplyRollsBackOnFailure`（写一半抛异常 → 记录逐字节还原、不提交） |
| 学习模拟符合 Scheduler | `simItemDueFollowsSchedulerFormula`, `simTopicUsesTopicFormula`, `simDailyLimitCreatesBacklog`, `simNewCardsUseRemainingBudget`, `simGradePickerFollowsWeights`, `simFromCollectionUsesRealDueDay`, `simClampsOverdueToToday` |
| 拼写找错词 / 不误报 | `spellFindsInjectedTypos`, `spellDoesNotFlagCommonWords`, `spellIgnoresTagsEntitiesAndUrls`, `spellSuggestsRealDictionaryWords`, `spellCollectionWordsExpandDictionary`, `spellApplyReplacementsUsesOffsets`, `spellUserDictionaryPersists`, `spellSkipsAcronymsAndChinese` |
| 祖先链 | `ancestorChainRootToCurrent`, `ancestorBreadcrumbAndMiddle`, `ancestorUnknownOrRootSlot` |
| 返回栈 | `backStackPushBackForward`, `backStackSameSlotIsNotRecorded`, `backStackPushClearsForward`, `backStackCapacityKeepsRecent`, `backStackResetClearsHistory` |
| UI 组件逻辑（≥ 3） | `mercyWeightsPercentages`, `mercyWeightsCodecRoundTrip`, `mercyChartScalesBarsToSameAxis`, `hitAreaCommandAndParse`, `hitPointInPolygonAndDistance`, `hitFitTransformMapsClicksToImagePixels`, `stylesheetBuildAndParseRoundTrip`, `stylesheetStoreSavesCssAndCollectionIni`, `iniTextPreservesUnrelatedLines`, `tasklistStoreReadsAndWritesValueTime`, `tasklistCodecPatchesOnlyValueTime`, `planParamsStoreRoundTrip`, `extrasPrefsRoundTrip`, `tColorRoundTrip`, `simChartGeometryStaysInsideCanvas` |

测试碰盘一律在 `%SM19_PROBE%\kt_runs\KT_<name>_<pid>_<seq>_<nano>` 的唯一目录，
**绝不写 `C:\supermemo\systems\`**。

---

## 12. 验证结果（可复现）

```text
gradle compileKotlin / compileTestKotlin  -> BUILD SUCCESSFUL
run-tests.ps1:
  ... 31 existing classes ...
  PASS  engine.ExtrasTest                                 45
  ===== TOTAL: 435 passed / 0 failed =====
```

- 基线 390 项：全绿，零退化。
- 新增 45 项：全绿。
- 编译命令严格按任务书（`--no-daemon --offline -Pkotlin.incremental=false
  -Dkotlin.compiler.execution.strategy=in-process`，属性加引号，不删 `build/`）。

---

## 13. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `r_01_mercy.png` | Mercy 预览：10 个候选摊到 3 天，峰值 10 → 4；每天改前/改后双柱 |
| `r_02_mercy_options.png` | 五个权重滑杆（20% × 5）+ 四个排序模式（.lfm 原文标签） |
| `r_03_learn_sim.png` | 365 天模拟：10 张卡 / 118 次复习 / 三条折线 / 评分统计 |
| `r_04_tasklist_editor.png` | `registry\tasklist.dat`：名称 Tasks、Value 100 / Time 1、Priority 100、Category 未解 |
| `r_05_hit_editor.png` | 800×600 网格 + 4 点多边形 + `HitTest(...)` 命令 + 命中测试 |
| `r_06_stylesheet.png` | 已保存的 Cloze 样式：CSS 文本 + 实时预览（Georgia 15px/深蓝/浅黄背景） |
| `r_07_spell.png` | 演示文本：sentense/teh/recieve/speling 被标出，词典 1666 词 |
| `r_08_plan_params.png` | Length 60 / Margin 5 / By day + Demo schedule 的活动表 |
| `r_09_ancestors_back.png` | 面包屑 `EXTEST › … › BBB second paragraph` + 返回历史 3 步 |

截图入口：`com.supermemo.ui.extras.ExtrasShotMainKt <mode>`，在
`C:\sm19probe\kt_runs\KT_R_SHOT_<mode>_<pid>` 的真实 EXTEST 副本上跑。

---

## 14. Open / 建议 lead 台账更新

建议 `audit/FormInventory.kt` 的 10 项都改为 `MIGRATED`（总 PENDING 0），
`kotlinTarget` 填写见下；同时保留以下 **Open 备注**：

| 窗体 | 建议状态 | kotlinTarget | Open |
|---|---|---|---|
| `uMercyForm` | MIGRATED | `engine/Mercy.kt + ui/extras/MercyDialog.kt` | 与 Pascal 的 `+20` 字节差异；无 `.smops.bak`（用两阶段提交） |
| `uMercyOptions` | MIGRATED | `ui/extras/MercyModel.kt + MercyDialog.kt` | `[Mercy]` 键名是复刻约定 |
| `uSimDlg` | MIGRATED | `engine/LearnSim.kt + ui/extras/LearnSimDialog.kt` | alg17 矩阵未解析，改用真实 Scheduler；无时间列 |
| `uTasklistEditor` | MIGRATED | `ui/extras/TasklistStore.kt + TasklistEditor.kt` | Category/概念字段未解（原版同） |
| `uHitEditor` | MIGRATED | `ui/extras/HitModel.kt + HitEditor.kt` | 热区不写组件参数（无字段证据；原版也只出脚本文本） |
| `uStylesheetEditor` | MIGRATED | `ui/extras/StylesheetModel.kt + StylesheetEditor.kt` | 不碰 `registry\Style.*`（空族）；预览用系统默认字族 |
| `uAncestors` | MIGRATED（导航） | `ui/extras/AncestorsModel.kt + AncestorsBar.kt` | **Postpone branch 未接线**（建议接 G 模块 `PostponeService`） |
| `uBack` | MIGRATED | `ui/extras/BackStack.kt + BackBar.kt` | Pascal 单元本身是空窗体（只有 TImage），本实现是任务书要求的语义 |
| `uSpellDlg` | MIGRATED | `engine/SpellCheck.kt + ui/extras/SpellDialog.kt` | Pascal 无拼写引擎；本实现用集合词 + 内置 1666 词（非 Hunspell） |
| `uPlanParamDlg` | MIGRATED | `ui/extras/PlanParams.kt + PlanParamDialog.kt` | 参数存本应用设置，不改 `supermemo.ini [Plan]` |

> 合计：10 窗体 / 157 处理器；PENDING 10 → 0。
> 其中 1 项（uAncestors 的 Postpone branch）建议作为唯一的功能性 Open 跟踪。

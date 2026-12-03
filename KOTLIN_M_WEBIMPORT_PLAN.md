# KOTLIN 迁移 · 阶段 3 · M 模块（网页导入 + 计划与任务）

> 模块：**M(webimport-plan)**
> 工作目录：`F:\Projects\逆向\kotlin`
> 日期：2026-12-03
> 状态：**代码完成 / 11 项模块测试全绿 / 全仓 280 项单测 0 失败 / 3 张界面截图**

---

## 一、交付摘要

| 交付项 | 结果 |
|---|---|
| 新增源码 | **10 个文件 / 4,296 行**（engine 2 + ui 7 + 测试 1） |
| `compileKotlin`（真实工程） | ✅ `BUILD SUCCESSFUL`（`--no-daemon --offline`，未删 `build/`） |
| 模块单测 `WebPlanTest` | ✅ **11 / 11** 通过（任务书要求 8 条 + 计划格式往返 3 条） |
| 全仓单测（`run-tests.ps1`） | ✅ **280 passed / 0 failed**（原 230 项一项没退化，另有 J/K/L 的 39 项 + 本模块 11 项） |
| 端到端验证 | 未改任何共享引擎文件（见 §8），E2E 不受影响；E2E 的 M 流程接线属 lead（`tools/E2eVerify2.kt` 归他人所有） |
| 界面截图 | 3 张 → `C:\sm19probe\shots_kotlin\{m_01,m_02,m_03}_*.png` |
| 数据安全 | `C:\supermemo\systems\EXTEST\info\ElementInfo.dat` 仍是 **2026-11-23 12:33:38**（未被写过） |

### 文件清单（全部是本模块所有权内的新文件）

| 文件 | 行数 | 说明 |
|---|---:|---|
| `src/main/kotlin/com/supermemo/engine/WebImporter.kt` | 732 | `WebImportService`（`core.WebImporter` 实现）+ `HtmlExtract` 清洗器 |
| `src/main/kotlin/com/supermemo/engine/Planner.kt` | 808 | `PlanService`（`core.Planner` 实现）+ 任务记录/计划文件/时间记录编解码 |
| `src/main/kotlin/com/supermemo/ui/webimport/ArticlePreview.kt` | 178 | 文章预览卡（标题 + 字符数 + 前 500 字） |
| `src/main/kotlin/com/supermemo/ui/webimport/WebImportDialog.kt` | 442 | 网页导入对话框（预览 → 确认 → 写盘） |
| `src/main/kotlin/com/supermemo/ui/webimport/WebImportShotMain.kt` | 146 | 独立演示/截图入口（**不联网**） |
| `src/main/kotlin/com/supermemo/ui/plan/PlanScreen.kt` | 803 | 日历 grid + 拖拽排计划 + `PlanDashboard` 集成视图 |
| `src/main/kotlin/com/supermemo/ui/plan/TaskList.kt` | 240 | 任务列表（按到期日排序 / 勾选完成 / 新建） |
| `src/main/kotlin/com/supermemo/ui/plan/TimeChart.kt` | 202 | 每天实际学习分钟柱状图（Canvas 自绘） |
| `src/main/kotlin/com/supermemo/ui/plan/PlanShotMain.kt` | 137 | 独立演示/截图入口 |
| `src/test/kotlin/com/supermemo/engine/WebPlanTest.kt` | 608 | 11 项模块测试 |

唯一改动的既有文件：`run-tests.ps1` **只在测试类数组末尾追加一行**
`'com.supermemo.engine.WebPlanTest'`（任务书允许）。

私有构建目录：`kotlin/work/mcheck/**`（`work/` 本来就在 gitignore 里；做法与 G 模块的
`work/gcheck` 一致，避免和其它 agent 抢 `build/`）。真实工程 `build.gradle.kts` 未改。

---

## 二、任务 1：`WebImporter`

实现类 `com.supermemo.engine.WebImportService`（`core.WebImporter` 的实现）。
**类名不是 `WebImporter`**：契约接口已经叫 `WebImporter`，同包再定义一个同名类会撞名，
所以实现类叫 `WebImportService`（用法 `WebImportService(store)`，`store: CollectionWriter`）。

### 2.1 `fetch(url): WebArticle?`

三种来源，**任何失败都返回 null，不抛异常**：

| 来源 | 行为 |
|---|---|
| `http(s)://…` | `HttpURLConnection`，connect/read 超时 **15 s**，UA 伪装 Chrome，`Accept-Language: zh-CN`，跟随重定向，非 2xx → null，响应体上限 8 MB |
| `file:///…` | 本地文件（`File(URI)` 解析，兼容 `%20`），**不碰 socket** |
| 普通路径 | 本地文件（同上） |

* 没有新增依赖（只用 JDK 17 自带 `java.net.*`）。
* 抓取失败（拒绝连接 / DNS / 超时 / 证书 / IO）全部收口成 `null`。

### 2.2 编码识别 `decodeHtml(bytes, contentType)`

| 顺序 | 依据 |
|---|---|
| 1 | BOM：UTF-8 / UTF-16LE / UTF-16BE |
| 2 | HTTP `Content-Type: …; charset=xxx` |
| 3 | `<meta charset=…>` / `<meta http-equiv=Content-Type …>` / XML `encoding=…`（只看前 8 KB，按 Latin-1 读，声明是 ASCII 所以不会漏） |
| 4 | 严格 UTF-8 解码成功 → UTF-8 |
| 5 | 严格 GB18030 解码成功 → GB18030 |
| 6 | 都失败 → UTF-8 带替换符 |

`gb2312` / `gbk` / `cp936` **一律按 GB18030 解**（GB2312 ⊂ GBK ⊂ GB18030，用超集只多认字、不会解错）。

### 2.3 正文清洗（`extractMainText=true`）

`HtmlExtract`（纯函数，可单测）：

1. `dropElement` 删整段：`script / style / nav / aside / header / footer / noscript / iframe / form / svg / canvas / template`；
2. `dropAdElements` 删 class/id 命中广告词的容器（`advert / banner / sidebar / share / social / related / comment / breadcrumb / cookie / popup …`）；
3. 单遍扫描（嵌套栈，O(n)）找「文字最多的 `<div>/<section>/<main>/<td>`」；
4. 有 `<article>` 且文字 ≥ 120 字且 ≥ 全页 30% → 取 `<article>` 内部；
5. 否则取第 3 步的块；再不行取 `<body>` 内部；最后退回整段。

`title`：`<title>` → `<h1>` → `og:title` → 正文第一行 → URL 最后一段（上限 200 字，与 H 模块 `ImportText.capTitle` 同口径）。
`charCount` = 清洗后正文的**纯文本**字符数（`ImportText.htmlToPlain`）。

我明确写进代码注释的事实：**这是启发式，不是 DOM 解析**，所以 UI 必须先预览再写盘。

### 2.4 `importWeb(req): WebImportReport`

* 先逐个 `fetch`（**不碰集合**），失败的 URL 记进 `failed`，**不抛异常**；
* 成功的文章同时写进 **一个 `CollectionWriter.transaction`**：`createElement` + `putRepetitions(slot,1)` + `TxScope2.putElementHtml(slot, html)`；
  - 正文 = 清洗后的 HTML（原样写 Text 池）；
  - `elements/<slot>.HTM` 在**同一次事务**里原样写入（不能走 `BodyToElementHtml`，否则 `<p>` 会被二次转换 —— H 模块踩过这个坑，见 `ImportReport` 注释）；
  - 任何一步抛异常 → `TxScopeImpl.discard()` → **整批回滚**，报告 `ok=false` 且 `messages` 里有 `batch rolled back: …`；
* `makeTopic=true` → `ElementType.TOPIC`，`false` → `ElementType.ITEM`；
* `parentSlot=0` → 集合根（第一个活元素），与 H 模块 `Importer` 同口径；
* 新增 `importFetched(...)` 公开方法：**写进集合的就是预览里用户勾选的那些文章对象**（不重新抓取），
  UI 的「预览 → 确认」因此不会出现「预览 A、写入 B」。

### 2.5 与任务书 / 原版的偏差（不假装）

| 事项 | 实情 |
|---|---|
| HTTP 抓取 | **原版没有 HTTP 客户端**（`uBrImp`/`uWebDlg` 从 IE 标签页采集）。抓取是本模块新写的，15 s/UA 是任务书要求 |
| 正文清洗 | 原版靠 IE DOM，规则不可考；本实现是启发式，行为近似、字节不同 |
| `downloadImages` | **未实现**：图片注册表写接口（`registry/Image.*`）不在 `TxScope` 里。传 `true` 只在 `messages` 里说明，`<img>` 原样保留 |
| 新 Topic 进队列 | 原版批量导入的 Topic **不进**学习队列；本版 `TxScope.createElement` 按 A 层既定语义把新元素补进 `priority.sub`，所以**会**在队列里（测试 `importsLocalFileUrlAsTopic` 断言了这一点） |
| 建元素类型 | 原版网页导入的 Location 决定父节点、Create concept 决定 Concept(4)/Topic(0)；本模块只有 Topic/Item 两种（契约 `makeTopic` 只有布尔） |

---

## 三、任务 2：`Planner`

实现类 `com.supermemo.engine.PlanService`（`core.Planner` 的实现；同样因为接口同名）。

### 3.1 任务（`uTaskManager.pas` 转译，有真实格式证据）

`<collection>\tasks\<tasklist>.dat`，**57 字节/条**（`TTaskRecord packed`）：
`+0 i32 元素槽位 / +4 i32 描述文本ID / +8 f64 Introduced / +16 f64 Value / +24 f64 Deadline /
+32 f64 TimeHours / +40 f64 未解 / +48 f64 未解 / +56 u8 flags`；
`<tasklist>.ptr` = 「任务位置」int32 数组（`AddTaskRecord` 写恒等序列 `[1..n]`）。

| 方法 | 实现 |
|---|---|
| `tasks()` | **以 `ElementInfo.dat` 里 type=2 的元素为准**（任务书口径），有对应 57 字节记录时用 `Deadline`/`Value` 补 `dueDate`/`priority`；描述优先取 `DescTextId` 指向的 Text 池成员，其次元素标题（去掉原版 `Task: ` 前缀）；排序：到期日升序（空最后）→ 优先级降序 → 槽位 |
| `addTask(title, dueDate, priority)` | 一个事务里 `createElement(root, TASK, title, "")`（无正文 → `componPos = -1`，与原版 `spec.ComponPos = SM_NO_COMPON` 一致）；提交后追加 57 字节记录（`Value=priority`, `Deadline=parseDate(dueDate)`, `TimeHours=1.0`, `Introduced=now`）并重写 `.ptr`。**两步不是原子的**（`TxScope` 没有「写任意文件」原语）；记录写失败时仍返回槽位，`tasks()` 不会丢任务 |
| `completeTask(slot)` | 只对**活着的 type=2 元素**成功：`+1 state = 2`（退役）。新增 `reopenTask(slot)` 可回退到 0 |

**`completeTask` 的语义是本模块的解释，不是原版证据**（已写进类注释）：
原版「Dismiss / Delete task」是**从 .dat 摘掉记录、元素保留**（`uTaskManager.DeleteTask`），
57 字节记录里**没有**「完成」字段。选「退役状态」的理由：可逆、不销毁数据、复用学习引擎对 Done 的既有语义。

### 3.2 计划（`uPlanDlg.pas` 转译：**格式已解**，但没有真实样本）

格式（原版 `plans\<schedule>.txt`）：

```ini
[Length]
Hours=16
[Schedule]
Activity1=0 00:00 Read a book
Activity2=0 01:30 Write report
```

* 解析与 `uPlanDlg.LoadFromFile` 同规则：`[Section]` 切段、`Hours` 非法退回 16、
  `Activity*` 解析 `<flags> <HH:MM> <文本>`、时刻非法整行当文本、未知键进 `extras` 原样写回；
* 写回与 `SaveCurrent` 同布局（`ActivityN`、未知键附在末尾）；
* **`plans` 目录是全局的**（`<SuperMemo>\plans`），但本实现：读 = 集合自己的 `plans\` 优先，其次
  `C:\supermemo\plans`；**写 = 永远只写集合自己的 `plans\`**，绝不往原版安装目录写。

**关键事实（必须说清楚）**：`C:\supermemo\plans` 是**空目录**，EXTEST 也**没有 plans 目录**
——原版 `bin\supermemo.ini` 里 `[Schedule] Last schedule=C:\supermemo\plans\Default schedule.txt`
指向的文件并不存在。所以读路径只对**单测里按该格式现造的文件**验证过（`planFileFormatParsesAndRenders`、
`plansAddUpdateDeleteOnDatedSchedule`），没有「原版真实计划文件」可对照。

**契约字段映射偏差**（`PlanEntry` 是按日期设计的，原版格式是「一天的时间表」，没有日期字段）：

| 字段 | 本实现 | 说明 |
|---|---|---|
| `date` | 日程文件名 | 只有文件名是 ISO 日期（`2026-12-05.txt`）才算「有日期」；`plans(from,to)` **只返回有日期的条目**并按闭区间过滤 |
| `activity` | 活动文本 | ✅ |
| `minutes` | 下一条开始 − 本条开始（跨午夜 +1440）；最后一条 = `Hours*60 − 开始` | 格式里没有独立时长字段 |
| `slot` | 0 | 原版活动不挂元素 |
| `done` | false | 格式里没有完成标记，**不编造** |
| `id` | 会话内 1..N（文件名升序 + 文件内顺序） | 与原版「行号」同性质；文件被外部改动会重排 |

* `addPlan` 追加到日程末尾，开始时刻 = 现有活动里最晚结束时刻；想让新活动占 `minutes` 只能调 `[Length] Hours`（**整小时粒度**）；
* `updatePlan` 改文本；`minutes` 变化把后续活动整体平移（对应原版 Begin and Shift）；最后一条同样受 Hours 约束；
* `deletePlan` 删条目，后续时刻不动；
* 文件编码：读自动识别（BOM / UTF-8 / GB18030）；写 **UTF-8 无 BOM**（原版 `TStringList.SaveToFile` 是 ANSI —— **已知偏差**，只影响我们自己新建的文件）；
* 额外公开 `schedules()` / `schedule(name)` / `planFiles()` / `planReadDir()` / `planWriteDir()` 给 UI 用（无日期日程走这里）。

原版有但我们**没做**的（不假装）：计划报警 / MP3 / 导入日记 / 统计归档 / 调整优化 /
Process Schedules，以及任务侧的 Transfer / Memorize / Sort（`uTaskManager.SaveTasks` 的 Value/Time 排序）——这些在原版里也没有可核对的格式证据，保留为空缺。

### 3.3 `actualMinutes(from, to)`（真实数据）

`stats\time.tim` = 12 字节/条：`+0 i32 startUnixSec / +4 i32 endUnixSec / +8 u32 = 0`（按 u32 读，2038 后不炸）。

* 按 `startUnixSec` 的**本地日期**分组，`duration = end − start`（负数夹 0）；
* `actualMinutes` = 先求当天总秒数，再 **四舍五入** `(sec + 30) / 60`；
  精确秒数用额外公开的 `actualSeconds(from, to)`。
* **为什么四舍五入**：EXTEST 的 `time.tim` 只有 12 条 / 合计 **51 秒**（全在 2007-04-09），
  向下取整会得到「0 分钟」这种没用的结果；截图 `m_03` 显示的就是这 51 秒 → 1 分钟。
* `stats\time.dat`（4 B/天，单位未定，`Statistics.kt` 注释 R3 未定论）**不用**，只在报告里标注。

---

## 四、任务 3：界面

### 4.1 `ui/webimport/`

| 文件 | 内容 |
|---|---|
| `ArticlePreview.kt` | 标题、字符数、纯文本长度、HTML 字节数、URL、**前 500 字**滚动预览、「已清洗正文」标记；可选勾选框 |
| `WebImportDialog.kt` | 多行 URL 输入（也接受 `file:`/本地路径）→ 选项（只取正文 / 建成 Topic / 下载图片[灰显未实现] / 父元素槽位）→ **抓取预览** → 勾选篇目 → **确认导入** → 结果卡（新槽位 / failed 列表 / 回滚信息） |

流程保证（与 H 模块 `ImportDialog` 同一原则）：

* **必须先预览才能写盘**：`确认导入` 按钮在 `previews` 为空或设置变了（URL/只取正文改过）时禁用；
* 写盘调 `importFetched()`，写的是预览里的对象，不重复抓取；
* 抓取在 `Dispatchers.IO` 里跑，UI 不卡；
* 预览失败（网络 / 本地文件不存在）逐条列出，不写盘、不抛异常。

### 4.2 `ui/plan/`

| 文件 | 内容 |
|---|---|
| `PlanScreen.kt` | 月历 grid（周一开头，今天高亮，格子内：计划条 + 第一条活动 + 「实际 N′」绿字）；右侧日程面板；**拖拽**日程活动到某天 → `addPlan(那天)`（新建 `plans\<日期>.txt`）；选中日/整月的计划明细 + 删除；`PlanDashboard` 把日历 + 任务 + 实际时间图拼成一屏 |
| `TaskList.kt` | 按到期日排序；勾选框完成/取消（`completeTask`/`reopenTask`）；逾期日期红色加粗；优先级徽章；顶部「新任务」行（标题/到期日/优先级 → `addTask`） |
| `TimeChart.kt` | Canvas 柱状图：实际分钟（蓝）+ 计划分钟（淡紫对比柱）；纵轴 max/半/0；横轴首中末；合计秒数；区间无 `time.tim` 记录时给明确提示 |

拖拽实现：Compose Desktop 1.6 的 drag&drop API 还在实验期，这里用
`detectDragGestures` + 每个日期格 `boundsInWindow()` 登记窗口矩形，拖动时把指针换算成窗口坐标，
松手命中哪格就排到哪天。**没有引入任何新依赖。**

`plans` 要是真的解不出来时的降级：`PlanScreen` 本来就有空态（`hasPlanFiles=false` 时显示
「还没有计划文件 + 原版日程格式长什么样 + 拖拽会新建」），`TaskList` / `TimeChart` 不受影响。
**本次没有走这条降级**：格式是从 `uPlanDlg.pas` 解出来的，代码按格式实现，只是没有真实样本可对照。

### 4.3 主界面接线（不在本模块所有权内，留给 lead）

主窗口 `MainScreen.kt`（C 模块）和菜单（`Main.kt`）不归我改，接线只需要两处：

```kotlin
// 菜单（Main.kt）
Item("网页导入…") { webImportVisible = true }
Item("计划与任务…") { planVisible = true }

// 窗口内容
if (webImportVisible) WebImportDialog(
    writer = controller.writer,              // 任何 CollectionWriter（CollectionStore）
    initialParentSlot = controller.currentSlot,
    onDismiss = { webImportVisible = false },
    onStatus = { controller.setStatus(it) }
)
if (planVisible) PlanDashboard(
    service = controller.writer?.let { PlanService(it) },
    modifier = Modifier.fillMaxSize()
)
```

`WebImportService` / `PlanService` 都只需要一个 `CollectionWriter`，和主窗口现有依赖一致。

---

## 五、测试（`WebPlanTest`，11 项）

命令（唯一临时副本，绝不会真联网）：

```powershell
# 快速迭代（私有 side build，避开并发抢 build/）
<pwsh> -NoProfile -ExecutionPolicy Bypass -File work/mcheck/run.ps1
# 或全仓
<pwsh> -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

| # | 测试 | 断言要点 |
|---|---|---|
| 1 | `parsesTitleBodyAndCharCount` | title 取 `<title>`；正文取 `<div>` 内文本；`nav/script/style/footer` 被删；`charCount == 13`（"第一段正文。\n第二段正文。"）；`extractMainText=false` 保留原始 HTML；无 title→`<h1>`；无标题→正文首行；只有脚本→URL 兜底；空 HTML→null |
| 2 | `decodesGbkAndGb2312Pages` | GBK 字节 + `<meta charset=gb2312>` → 中文标题/正文正确；只给 `Content-Type` 也能解；无声明时自动 GB18030；纯 UTF-8 不被误判；UTF-8 BOM |
| 3 | `importsLocalFileUrlAsTopic` | `file:` URL 导入 → Topic 元素；标题正确；正文含两段、不含页脚/广告；活元素 +1、父 7 的子 +1、`priority.sub` +1 且含新槽位；`elements/<slot>.HTM` 存在且**未被二次转换**；再跑一次 `makeTopic=false`→Item；`verify()` 无问题、无 `.tmp` 残留 |
| 4 | `networkFailureIsReportedNotThrown` | `fetch("http://127.0.0.1:1/…")` → null（不抛）；`importWeb` → `ok=false`、`failed` 恰为该 URL、集合 SHA-256 不变；不存在的 `file:` URL 同样进 failed；`ftp://`/空串 → null |
| 5 | `tasksReadsTaskTypedElements` | `tasks()` 的槽位集合 == 元素表里 type=2 的集合（EXTEST 为空）；手工建 Task 元素后能读出、标题正确、无记录时 dueDate 空 |
| 6 | `addTaskCreatesTaskElementAndRecord` | 建出 type=2 元素；`tasks/Tasks.dat` = 57 字节；记录字段（Value=7、TimeHours=1、Deadline=2026-12-05）；TaskEntry 映射；第二个任务按到期日排在前面；`completeTask`→`+1=2` 且记录保留；`reopenTask` 回退；非 Task/不存在槽位/空标题被拒；`.ptr` = `[1,2]` |
| 7 | `actualMinutesReadsTimeTim` | `time.tim` 144 B = 12 条；每条 `end ≥ start`、第三字段 0；总秒数 51；`actualMinutes("","")` = `{2007-04-09: 1}`；`actualSeconds` = 51；区间过滤正确；无 `time.tim` 的集合返回空 map（不抛） |
| 8 | `aFailingSecondElementRollsBackTheWholeBatch` | 包装 writer 让**第 2 次 `createElement` 抛异常** → 真实 `CollectionStore.transaction` 回滚：`ok=false`、`created=0`、`newSlots` 空、消息含 `batch rolled back`、**集合全部文件 SHA-256 与导入前完全一致**、无 `.tmp`、活元素仍 11 个 |
| 9 | `planFileFormatParsesAndRenders` | 解析 `[Length] Hours / [Schedule] ActivityN`；`01:30=90` 分；时长推导（90 / `16*60−90`）；未知键保留；渲染可往返；非法 Hours→16、非法时刻→整行文本、`25:00`/`12:61` 拒绝 |
| 10 | `plansAddUpdateDeleteOnDatedSchedule` | 造 2 个日程（日期名 + 普通名）：`schedules()`=2、`plans()` 只返回日期名条目；区间过滤；`addPlan` 追加到 16:00 并写盘；`updatePlan` 改文本（最后一条走 Hours）；改第一条时长 → 后续活动平移（文件里出现 `10:30 复习`）；`deletePlan`；未知 id 返回 false；**没有写 `C:\supermemo\plans`** |
| 11 | `planDateHelpersBehave` | `parseDate` 空/非法→0，`2026-12-05`↔`formatDate` 往返；`2026/12/05` 同；`2026-1-2` 宽松识别为 `2026-01-02`；非日期名→null |

全仓结果（真实工程，`run-tests.ps1`）：

```
PASS data.Real48Test 10        PASS engine.SchedulerTest 18      PASS reader.HtmlOffsetTest 6
PASS data.ExtestReadTest 9      PASS engine.ExtractorTest 14       PASS reader.HtmlStyleTest 4
PASS data.RegistryComponTest 8  PASS engine.ClozerTest 11          PASS reader.HtmlTextStripTest 12
PASS data.TwoPhaseCommitTest 5  PASS engine.CommandsEngineTest 16  PASS reader.OffsetBridgeTest 5
PASS data.CollectionStoreWriteTest 18  PASS engine.WorkloadPriorityTest 22  PASS reader.PlainTextToHtmlTest 3
PASS data.TxScope2Test 17       PASS engine.StatsTest 17           PASS engine.PriorityQueueTest 11
PASS engine.SessionTest 15      PASS engine.KnowledgeTest 6        PASS engine.SettingsRegistryTest 10
PASS engine.ImportTest 14       PASS engine.WebPlanTest 11         PASS engine.EditorTest 18

  ===== TOTAL: 280 passed / 0 failed =====
```

⚠ **并发构建的假失败**：本仓多个 agent 共用 `build/classes/kotlin`。如果另一个 agent 正在
`compileKotlin` 而这边同时跑 `run-tests.ps1`，会读到半写好的 class，出现**大面积假失败**
（实测某次 70 passed / 85 failed，随后单类重跑 `Real48Test` OK (10 tests)，再全量跑回 280/0）。
验收时请在没有其它 agent 编译时跑一次；我这份结论就是这么得出的（两次全量均为 280/0）。

---

## 六、截图（`C:\sm19probe\shots_kotlin\`）

| 截图 | 内容 | 数据真实性 |
|---|---|---|
| `m_01_web_import.png` | 网页导入对话框：2 个 `file:` URL、选项、父元素 7、预览成功提示、第一篇（UTF-8）的标题「增量阅读：把网页变成复习材料」+ 字符数 327 + 前 500 字正文（脚本/导航/页头/页脚/广告已清洗），底部露出第二篇 **GBK 编码的旧页面**（GB2312 字节按 meta 正确解码） | 真实抓取+解析链路（本地文件，**不联网**） |
| `m_02_plan_tasks.png` | 计划与任务仪表板：2026-12 月历（今天高亮、日期名日程的蓝条 + 实际分钟绿字）、右侧日程面板（默认日程 4 条 + 两个日期日程可拖）、任务列表 4 项（1 完成划线、1 逾期红色、优先级徽章）、实际学习分钟柱状图（本月无 `time.tim` → 明确提示只有计划柱） | **任务与计划是演示数据**（EXTEST 无 Task 元素；`C:\supermemo\plans` 空）；渲染与读写走真实代码 |
| `m_03_time_2007_real.png` | 切到 **2007-04**、`--no-seed`：日历无计划（空态文案说明原版日程格式）、任务空态、柱状图 = **EXTEST 真实 `stats/time.tim`**：合计 51 s / 1 分、`2007-04-09` 一根柱 | **100% 真实数据**（EXTEST `time.tim`） |

三张截图都跑在唯一临时副本上（`KT_M_SHOT_plan_*` / `KT_M_SHOT_web_*`），
`C:\supermemo\systems\` 一个字节没动。

截图脚本（私有，不进源码树）：`work/mcheck/shot.ps1`（用 `PrintWindow(PW_RENDERFULLCONTENT)` 抓自己窗口，
避免其它 agent 的窗口叠在上面时把别人拍进去 —— 用 `C:\sm19probe\ui.ps1` 的 `CopyFromScreen` 会拍到前台窗口）。

---

## 七、原版对照与「没做」清单

| 原版位置 | 内容 | 本模块 |
|---|---|---|
| `uBrImp.pas` | 批量网页导入窗口（清单 / 模式 / 优先级区间 / Filter duplicates / Collect 浏览器标签） | 只做「URL → 抓取 → 预览 → 批量建元素」；浏览器标签采集、Filter duplicates、优先级区间不做（无浏览器通道 / 无格式证据） |
| `uWebDlg.pas` | 「Web articles available」勾选导入 | 预览勾选 + 导入（对应） |
| `uTaskManager.pas` | 任务清单（57 B 记录 / .ptr / 增删改 / 排序 / 导出） | `tasks()`/`addTask`/`completeTask` + 记录读写；Transfer/Memorize/Sort/Export/Find 不做 |
| `uPlanDlg.pas` | 日程（[Length]/[Schedule]、插入/删除/移动/拆分/合并/Begin/Begin-and-Shift/统计/报警/MP3/导入日记） | 解析/渲染/增删改 + 追加/平移；报警、MP3、日记/统计归档、优化不做 |
| `smstats.pas` | 统计归档 | 不做（`time.tim` 只读汇总） |
| `plans/` 目录 | 全局 `C:\supermemo\plans` | **目录存在但为空**；读路径支持它，写路径只写集合自己的 `plans\` |

---

## 八、安全与边界

* **没有改** `core/**`、`data/**`、`engine/` 下其它文件、`ui/` 下除 `webimport/` `plan/` 以外的、
  `reader/**`、`tools/**`、`build.gradle.kts`（`git status` 可核对）；
* **没有写** `C:\supermemo\systems\`：所有写测试/截图都在 `C:\sm19probe\kt_runs\KT_M_*`
  与 `C:\sm19probe\KT_M_SHOT_*` 副本上；`EXTEST\info\ElementInfo.dat` 的 mtime 仍是 2026-11-23；
* **没有联网**：测试只用 `fetchFromString` / `fetchFromBytes` / `file:` URL；
  唯一「网络」用例连 `127.0.0.1:1`（必然拒绝，只验证失败路径）；
* **没有** `gradle clean`、没有删 `build/`、没有 git commit；
* 含中文的新文件全部用 `write`/Python 以 UTF-8 写入；`run-tests.ps1` 只追加一行。

## 九、遗留 / 建议

1. **E2E 接线**：`tools/E2eVerify2.kt` 归别的 agent。建议加 3 条：
   `fetchFromString` 的 title/正文/charCount；`file:` URL 导入后集合自洽；`PlanService.actualMinutes` 在 EXTEST 上 == 1 分（51 s）。
2. **主界面菜单**：按 §4.3 两处接线即可（`WebImportDialog` / `PlanDashboard`）。
3. **计划真实样本**：如果以后能抓到一个原版 `plans\*.txt`，应先跑 `PlanFileCodec.parse` 对照一次，
   再考虑把 `plans` 的进度标记 / 完成状态补上（当前 `done` 恒 false 是格式限制，不是偷懒）。
4. **完成任务的语义**：`completeTask` 现在是「元素退役」。若 lead 认为应改成原版「从 .dat 摘掉记录」，
   改动点只在 `PlanService.setTaskDone` 一处（记录里没有完成字段，删记录 = 原版 Dismiss）。
5. **`WebImportService` 类名**：如果后续想把实现类也叫 `WebImporter`，需要同时改契约接口名（`core/**`，不归我）或加类型别名；当前实现类名已在 KDoc 与本文档里写明。

# Kotlin 迁移阶段 1 完成报告

> 分支：`feature/kotlin-desktop`
> Pascal 存档：标签 `pascal-before-kotlin-v1` → `a2c90fc`（分支 `research/pascal`）
> 日期：2026-12-03

---

## 一、交付状态

| 指标 | 数值 |
|---|---|
| Kotlin 源码 | **54 个 .kt / 644 KB**（7 个模块） |
| 单元测试 | **161 项 / 全绿** |
| 端到端验证 | **30 项 / 全绿**（真实 EXTEST 副本 + 字节级核对） |
| Pascal 工程 | **零删除**，完整保留在标签 `pascal-before-kotlin-v1` |
| master 集合 | 哈希 `ECEC7FAC6849A9FF` **未变**；`systems` 下 0 文件被改 |

---

## 二、架构（已实现的 7 模块）

```
core/Contracts.kt       共享契约：CollectionReader / CollectionWriter / TxScope
                        / LearningEngine / Selection / ReaderCallbacks / AppState
audit/FormInventory.kt  90 窗体 × 17 功能组的迁移台账
data/                   数据模型层（13 文件 / 130 KB）
  Real48.kt             Delphi 6 字节浮点（AF/ratio/ordinal）
  ByteIO.kt             小端读写
  ElementInfo.kt        118 字节元素记录 + 两套日号 + ElementTable
  Contents.kt           37 字节树记录 + ContentsBuffer（挂链/摘除/计数维护/自检）
  Commit.kt             两阶段提交（阶段1失败原文件不动，阶段2失败按 .bak 回滚）
  Registry.kt           注册表 4 文件族（mem/rtx/lst/ptr，按族判活）
  Compon.kt             组件组读写
engine/                 业务逻辑层（9 文件 / 244 KB，零 UI 依赖）
  Collection.kt         CollectionStore（实现 CollectionWriter）
  CollectionWriter.kt   TxScopeImpl：12 个写方法，块结束一次性提交
  Registry.kt           TxFiles 事务内存文件层 + TxRegistry
  Scheduler.kt          Topic/Item 调度公式（含四处夹取与顺序）
  Commands.kt           Remember/Reschedule/Queue + DefaultLearningEngine
  Extractor.kt          Extract（含纯函数 stripTags/visibleLength/sliceChars/markSelection）
  Clozer.kt             Cloze（Q/A 同条正文 + questionView/answerView）
  Priority.kt           优先级 + Auto-postpone（原版公式 + FSRS 调平）
  Workload.kt           8B/天负载 + Outstanding 重建
reader/                 阅读器（5 文件 / 65 KB）
  HtmlText.kt           HTML↔纯文本、偏移换算、行内样式、链接区间
  OffsetBridge.kt       渲染口径（UTF-16）↔ Extractor 协议口径（码点）
  ReaderView.kt         自绘选区（拖选/双击选词/高亮/链接/Ctrl+C）+ 可选编辑
ui/                     Compose 界面（18 文件 / 180 KB）
  MainScreen.kt         三栏布局 + 可拖拽分隔条
  ContentsPanel.kt      知识树（懒加载/类型图标/到期绿点）
  PropertiesPanel.kt    学习属性 + 集合概览
  LearnBar.kt           Next repetition / 五档评分 / Done / 三命令
  SelectionToolbar.kt   选中后浮出 Extract / Cloze / 高亮
  CommandPalette.kt     Ctrl+K 命令面板（29 条）
  SettingsDialog.kt     主题/字体/字号/快捷键
  theme/Theme.kt        设计系统（主蓝 #1976D2，深浅色，跟随系统）
tools/E2eVerify.kt      端到端验证程序（30 项断言）
```

**关键决策：不做 pascal-bridge。** 业务层零 LCL 依赖 → 直接转译比跨语言桥接更简单、更可维护，
且转译后的 Kotlin 在 Android 上可直接复用（满足「为 AnkiDroid 做准备」）。

---

## 三、验证证据

### 3.1 单元测试（161 项全绿）

```
PASS  data.Real48Test                          10
PASS  data.ExtestReadTest                       9
PASS  data.RegistryComponTest                   8
PASS  data.TwoPhaseCommitTest                   5
PASS  data.CollectionStoreWriteTest            18
PASS  engine.SchedulerTest                     18
PASS  engine.ExtractorTest                     14
PASS  engine.ClozerTest                        11
PASS  engine.CommandsEngineTest                16
PASS  engine.WorkloadPriorityTest              22
PASS  reader.HtmlOffsetTest                     6
PASS  reader.HtmlStyleTest                      4
PASS  reader.HtmlTextStripTest                 12
PASS  reader.OffsetBridgeTest                   5
PASS  reader.PlainTextToHtmlTest                3
                                    TOTAL: 161 / 0
```

关键断言：
- **Real48 4 个锚点逐字节相等**：`1.2=81 9A 99 99 99 19`、`3.92=82 14 AE 47 E1 7A`、
  `4.5=83 00 00 00 00 10`、`12345.6789=8E 90 31 B7 E6 40`
- **两阶段提交回滚**：阶段1 注入 IO 异常 / 阶段2 注入 rename 失败 → 原文件字节不变、无残留
- **Topic 四处夹取与顺序**：计算夹 3.0 / 写回夹 6.0 / 名义值 44530 在抖动前 / 抖动后不夹 / 不实现保增长
- **Item 五档 F 表** + Real48 精度回归（1.2 解回 1.2000000000007276，10× = 12.000000007276，裸 Ceil 会 13）
- **Auto-postpone 用例 6→14 / delta 8** 与 Pascal 逐项对拍

### 3.2 端到端验证（30 项全绿，真实集合副本）

```
── 流程 1：读取集合 ──
  PASS  活元素数量            [11]           ← EXTEST 基线
  PASS  dayZero > 0          [46348.0]
  PASS  todayDayIndex ≥ 0    [11]

── 流程 2：知识树 ──
  PASS  树根槽位              [1]
  PASS  childrenOf(1) 与树一致 [2 = 2]

── 流程 3：读正文 ──
  PASS  slot=2, htmlLen=63, plainLen=63
  PASS  标题 = "AAA first paragraph BBB second paragraph"

── 流程 4：Next repetition ──
  起点: interval=1 af=1.190500 reps=1
  公式: interval=2 af=1.211735294
  PASS  引擎 newInterval == 公式        [2]
  PASS  引擎 newAF == 公式              [1.211735294]
  PASS  ElementInfo.dat 确实变了
  PASS  +16 interval 写盘              [2]
  PASS  +12 reps 递增                  [2]
  PASS  repetitions = 12 + 2           [14]   ← 1 基日号 12 + interval 2
  PASS  历史 +0 = 槽位号                [2]
  PASS  Topic Next 动作码 = 10

── 流程 5：Extract ──
  PASS  extract ok: parent 2 -> new slot 12 (chars [0,20), 20 chars)
  PASS  活元素 11 -> 12
  PASS  新元素是 Topic
  PASS  子元素正文 = 选中段（20 字 < 父 63 字）  ← P3 修复的关键
  PASS  已插入 contents 树   kids=[3,4,5,6,12]
  PASS  进了 priority.sub    queue=[8,9,10,11,7,6,5,3,4,2,1,12]
                                     TOTAL: 30 / 0
```

### 3.3 界面实测（GUI）

![Kotlin 界面](C:\sm19probe\shots_kotlin\ui_v1.png)

真实数据（无假数据）：活元素 11 · 队列 11 · 到期主题 6 · 到期条目 3 · 第几天 12 ·
槽位 #2 · Topic · reps=2 · 间隔 2 天 · AF 1.2117 · 遗忘指数 10% · 下次复习 2026-12-05。

界面上各按钮的实际行为（由 desktop-ui agent 实测截图确认）：
- **Next repetition** → 状态栏 `间隔 1 → 2 天 · AF 1.1905 → 1.2117 · history row 16`
- **给 Topic 打分** → 引擎正确拒绝 `slot 7 is not an Item (type=0); use nextRepetition for Topics`
- **Extract** → 拖选 29 字 → `parent 2 -> new slot 12`，自动跳转、树 4→5、活元素 11→12

---

## 四、环境坑与修法（写给后续开发者）

### 坑 1：`gradle test` 在中文路径下全类 ClassNotFoundException

**现象**：所有 15 个测试类都报 CNFE，但同一 classpath 用 JUnitCore 全绿。
**根因**（data-core 模块定位）：Gradle daemon 用 UTF-8 写 `@argfile`，JDK17 worker 按 GBK 读 → 类名乱码。
**修法**：项目根 `gradle.properties` 加
```properties
org.gradle.jvmargs=-Dfile.encoding=GBK -Xmx1024m
```
或 `mklink /J C:\sm19probe\kt F:\Projects\逆向\kotlin` 后从 ASCII 路径构建。

### 坑 2：并发构建互相清 `build/classes`

多 agent 同时 `gradle compileTestKotlin` 会清掉对方的输出 → 测试随机 FAIL。
**修法**：`kotlin/run-tests.ps1` 统一入口；或每个 agent 用私有输出目录。

### 坑 3：PowerShell 5.1 读无 BOM 的 UTF-8 `.ps1` 会乱码

**修法**：脚本纯 ASCII；或存成 UTF-8 with BOM。

---

## 五、已知限制（诚实记录）

| 项 | 状态 | 说明 |
|---|---|---|
| 阅读器层级 | **Level C+** | 自绘选区 + 轻量行内样式。Level A（JCEF/JavaFX）需改 build.gradle + 137/42 MB 原生包，未做。依赖坐标已记录（JavaFX 17.0.21 / jcefmaven 152.0.6） |
| 正文编辑 | 回调已接事务，界面暂只读 | 需补 contenteditable |
| 高亮写盘 | 未做 | 需组件 format 写回 |
| 搜索 | 同步扫描，正文限 200 槽位 | 未做全文索引 |
| `elements/<slot>.HTM` | 无人写 | 原版会写，我们还没接 |
| 契约缺 2 个方法 | `putQueueOrder` / `putElementHtml` | B 报告 §Open 提出 |
| postpone | 不写 `Outstanding*.sub` / `+49` / `+53` | 与原版有差异 |
| 90 窗体迁移 | 见 `audit/FormInventory.kt` | 只有主流程已迁，其余仍是 Pascal |

---

## 六、后续路线

按 `KOTLIN_MIGRATION_LEDGER.md` 的 17 个功能组推进，优先级：

1. **补完主流程闭环**：正文编辑写回、高亮写盘、`elements/*.HTM`
2. **Item 复习界面**：目前只有 LearnBar 的评分按钮，缺完整的 Q/A 翻面流程
3. **Browser / Concept / Statistics**：只读浏览类，成本低
4. **导入导出**：网页导入（`uBrImp` 61 处理器）是最大块
5. **设置 / 备份恢复**

每个功能组迁移完成时，必须过「新界面能执行 / 结果符合逆向结论 / 数据正确保存 / 重开一致 / 不损坏知识库」五项检查。

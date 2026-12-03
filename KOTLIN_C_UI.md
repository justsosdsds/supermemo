# C 模块：现代化桌面界面（SuperMemo → Kotlin + Compose Desktop）

> 增量报告 · 最终版。C 模块代码 **4599 行 / 19 个文件**，独立编译通过，并用真实集合跑通了截图。

## 0. 状态速览

| 项 | 状态 | 证据 |
|---|---|---|
| `compileKotlin` | ✅ 通过 | 多次 `BUILD SUCCESSFUL`（含最终一次 `in 23s`） |
| 三栏 + 顶栏 + 状态栏 | ✅ | `ui/MainScreen.kt`（截图 01/04） |
| 左右栏拖拽调宽 | ✅ | `theme/Components.kt::VerticalSplitter`，夹取 180–560 / 240–520 dp |
| 深浅色主题（跟随系统 + 手动） | ✅ | `theme/Theme.kt::SystemTheme` 读 `AppsUseLightTheme`；截图 01(深)/04(浅) |
| 全中文界面 | ✅ | 所有文案中文，含菜单栏/命令面板/对话框 |
| 按钮直连引擎/读取器 | ✅ | §4 对照表；截图 06/10 是真写入后的结果 |
| 无假数据 | ✅ | 未打开集合 → `element/stats` 为 null，显示欢迎页（截图 09） |
| Reader 接入 | ✅ | `ui/ReaderHost.kt` 单点调 `com.supermemo.reader.ReaderView(...)`（D 已交付） |
| 运行 + 截图 | ✅ | 10 张在 `C:\sm19probe\shots_kotlin\`，写在 `C:\sm19probe\ui_collections\EXTEST_ui` 副本上 |

## 1. 文件与所有权

只改 C 的文件（`ui/**` 除 `reader/`、`Main.kt`）。没有碰 `core/Contracts.kt`、`data/**`、`engine/**`、`reader/**`、`build.gradle.kts`。

| 文件 | 行 | 作用 |
|---|---|---|
| `Main.kt` | 115 | 入口：`Window` + 原生菜单栏（文件/学习/阅读/视图/帮助）+ `MainScreen` |
| `ui/MainScreen.kt` | 356 | 主窗口骨架：三栏、拖拽分隔、快捷键、浮层调度 |
| `ui/AppController.kt` | 647 | 状态中枢：所有引擎/读取器调用的唯一入口 + 设置持久化 |
| `ui/ServiceLocator.kt` | 271 | 反射接 A/B 真实实现（`CollectionStore` / `DefaultLearningEngine`）+ classpath 兜底扫描 |
| `ui/StubProviders.kt` | 55 | `NullReader` / `NullEngine`（零副作用，未接入时如实报错） |
| `ui/TopBar.kt` | 342 | 顶栏 + 搜索框 + 搜索结果显示 |
| `ui/ContentsPanel.kt` | 262 | 知识树（懒加载/类型图标/到期点/当前高亮） |
| `ui/PropertiesPanel.kt` | 219 | 学习属性 + 三个学习命令 |
| `ui/LearnBar.kt` | 207 | Next / 五档评分 / Done / Remember / Reschedule / Queue |
| `ui/SelectionToolbar.kt` | 103 | Extract / Cloze / 高亮 浮出条 |
| `ui/CommandPalette.kt` | 291 | Ctrl+K，29 条命令 |
| `ui/SettingsDialog.kt` | 398 | 主题/字体/字号/快捷键 + 间隔输入 + 关于 |
| `ui/StatusBar.kt` | 101 | 槽位/到期/选中/负载/第几天/结果/接入状态 |
| `ui/WelcomeScreen.kt` | 262 | 最近集合、浏览、模块接入状态、快捷键 |
| `ui/ReaderHost.kt` | 61 | 阅读区单点封装（切 D 的 ReaderView 只改这里） |
| `ui/FileDialogs.kt` | 42 | 原生目录选择（JFileChooser） |
| `ui/UiFormat.kt` | 60 | TDateTime/相对日期/AF 格式化 |
| `ui/theme/Theme.kt` | 404 | 颜色/字体/间距/圆角/深浅色/系统探测 |
| `ui/theme/Components.kt` | 403 | 卡片/按钮/图标按钮/徽章/键值行/拖拽条/空态 |

## 2. 设计系统

- **颜色**：主蓝 `#1976D2`（深色 `#64B5F6`）、成功绿 `#2E7D32`、警告黄 `#F9A825`、危险红 `#C62828`；另有 surface/surfaceAlt/border/hover/selected/topic/item/task/concept/statusBar 等语义色，深浅两套完整覆盖。
- **字体**：`系统默认 / 思源黑体 / 微软雅黑 / 黑体 / 宋体`，从 `C:\Windows\Fonts` 取真实文件，**先用 AWT `Font.createFont` 校验**再交给 Compose（`androidx.compose.ui.text.platform.Font`），失败回退 `SansSerif`；等宽固定 Consolas→`Monospace`。设置里不可用的字体会灰显。
- **间距** 4/8/12/16/24 dp；**圆角** 4/8/12 dp，徽章 pill。
- **高 DPI**：只用 dp/sp + `DpSize`，无写死像素。
- **主题**：跟随系统（注册表，5 秒缓存）/ 浅色 / 深色，顶栏 pill、菜单、命令面板、设置四处都能切。

## 3. 布局

```
┌──────────────────────────────────────────────────────────────┐
│ 原生菜单：文件 学习 阅读 视图 帮助                              │
├──────────────────────────────────────────────────────────────┤
│ 顶栏：SM | 集合名+路径 | 搜索框 | 命令 Ctrl+K | 主题 | ⚙ | 打开集合 | 关闭 │
├──────────┬───────────────────────────────┬───────────────────┤
│ Contents │ 元素标题条（类型/标题/到期/reps·间隔·AF） │ 学习属性 │
│ 知识树    │ ReaderView（D）               │ 调度字段 + 集合概览 │
│ 懒加载    │  ↓ 选中浮出工具条              │ Remember/Reschedule │
├──────────┴───────────────────────────────┴───────────────────┤
│ Next repetition | 1 Bad 2 Fail 3 Pass 4 Good 5 Bright | Done | Remember | Reschedule | Queue │
├──────────────────────────────────────────────────────────────┤
│ 槽位 | 到期 | 选中字数 | 今天负载 | 第几天 | 结果消息 | 引擎✓ 可写 集合名 │
└──────────────────────────────────────────────────────────────┘
```

## 4. 按钮 → 真实方法对照表（无空 onClick）

| 界面元素 | 最终调用 |
|---|---|
| 顶栏「打开集合」/ 菜单 文件→打开 / Ctrl+O | `FileDialogs.chooseCollection()` → `AppController.openCollection()` → `ServiceLocator.open()` → `CollectionStore.open(path)` |
| 欢迎页最近集合 /「打开」 | `openCollection(path)` |
| 顶栏「关闭」/ Ctrl+W | `closeCollection()` |
| 搜索框 | `CollectionReader.allSlots()` + `title()` + `body()` |
| 搜索结果 | `selectSlot()` → `element()` + `bodyHtml()` |
| 树行点击 / 箭头 | `selectSlot()` / `toggleExpanded()` → `childrenOf()` |
| 树刷新 / F5 / 菜单 | `refreshCollection()` → `stats()`/`todayDayIndex()`/`dueSlots()` |
| LearnBar「Next repetition」/ N | `LearningEngine.nextRepetition(slot)` |
| 五档评分 / 1–5 | `LearningEngine.gradeItem(slot, 1..5)` |
| 「Done」/ Del | `LearningEngine.doneTopic(slot)` |
| 「Remember」 | 对话框 → `LearningEngine.remember(slot, days)` |
| 「Reschedule」 | 对话框 → `LearningEngine.reschedule(slot, days)` |
| 「Queue」/ 属性面板「加入队列」 | `LearningEngine.queue(slot)` |
| 属性面板「到队列」 | `CollectionReader.queue()` → `selectSlot(first)` |
| 选中浮出「Extract」 | `LearningEngine.extract(slot, sel.startChar, sel.endChar)` |
| 选中浮出「Cloze」/ Ctrl+Shift+C | `LearningEngine.cloze(slot, sel.startChar, sel.endChar)` |
| 选中浮出「高亮」 | UI 层记录区间（不写盘，见 §7） |
| 阅读器选区回调 | `ReaderCallbacks.onSelectionChanged` → `controller.selection` |
| 阅读器正文编辑 | `onBodyEdited` → `saveBody()` → `CollectionWriter.transaction { putBody() }` |
| 阅读器链接 | `onLinkClicked` → 解析槽位号 → `selectSlot()` |
| 命令面板 29 条 | 逐条绑定上面的 controller 方法 |
| 设置 | `setTheme` / `updateSettings`（Preferences 持久化）/ 恢复默认 |

**结果回显**：`applyResult()` 把 `LearnResult.oldInterval→newInterval`、`oldAF→newAF`、`newSlot`、`message` 写状态栏；失败红色并显示引擎原文。

## 5. 数据接入（反射，不改 A/B 文件）

`ServiceLocator` 顺序：
1. 显式注册（`readerFactory` / `engineFactory`）
2. 已知 FQN：`com.supermemo.engine.CollectionStore`（`(String)` 构造 或 伴生 `open`）、`com.supermemo.engine.DefaultLearningEngine`（`(CollectionWriter)` 构造 或 伴生 `create`）
3. classpath 扫描 `com.supermemo.*` 里所有实现 `CollectionReader` / `LearningEngine` 的非抽象类

另有 `bodyHtml(slot)` 的反射回退（A 的扩展方法），取不到用契约 `body()`。
未接入 → 返回 null → UI 显示「未打开集合 / 引擎未接入」，按钮禁用。

## 6. 运行验证（真实写入，写在副本上）

集合副本：`C:\sm19probe\ui_collections\EXTEST_ui`（从 `C:\supermemo\systems\EXTEST` **复制**，原目录只读未动）。

1. **Next repetition**（截图 06）：状态栏
   `Next repetition 成功 · 间隔 1 → 2 天 · AF 1.1905 → 1.2117 · Topic next(#2): interval 1 -> 2 d, ... history row 16`，
   右栏同步变为 reps 2 / 间隔 2 天 / AF 1.2117 / 下次复习 2026-12-05 / 2 天后；到期数 10 → 9。
2. **评分（失败路径）**（截图 07）：对 Topic 点赞 → 引擎返回
   `评分 Good 失败: Grade: slot 7 is not an Item (type=0); use nextRepetition for Topics`，状态栏红色显示，**证明按钮真的调到了引擎**。
3. **Extract**（截图 10）：拖选 29 字 → Extract →
   `Extract 成功 · 间隔 2 → 2 天 · AF 1.2117 → 1.2117 · 新元素槽位 12 · extract ok: parent 2 -> new slot 12 (chars [1, 30), 29 chars, ...)`，
   右栏自动跳到 #12，树子节点计数 4→5，活元素 11→12，队列 11→12。
4. 副本文件时间戳：`ElementInfo.dat / contents.dat / priority.sub` 18:32:46，`RepetitionHistory.dat / repetitions.dat / workload.dat` 18:30:52 —— 与操作时间对得上。

## 7. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `01_main_dark.png` | 三栏主界面（深色）：树 + 阅读区 + 属性面板 + 学习栏 + 状态栏 |
| `02_selection_toolbar.png` | 拖选 45 字 → 浮出 Extract/Cloze/高亮（显示偏移 `0–45`） |
| `03_command_palette.png` | Ctrl+K 命令面板，29 条命令 + 快捷键 |
| `04_light_main.png` | 浅色主题（顶栏 pill 切换为「浅色」） |
| `05_settings.png` | 设置：主题/字体/字号/单键快捷键/快捷键表 |
| `06_next_repetition.png` | Next repetition 成功，间隔/AF/下次复习全部更新 |
| `07_grade_error_surfaced.png` | 评分被打到 Topic 上，引擎的错误原文显示在状态栏 |
| `09_welcome.png` | 欢迎页：最近集合（真实路径）+ 模块接入状态 + 快捷键 |
| `10_extract_success.png` | Extract 成功，新元素 #12 自动选中 |
| `01_main_extest.png` | 首轮 1480×920 全窗口截图（含旧底部残留条，保留作对照） |

采集脚本：`C:\sm19probe\shot.ps1`（按窗口矩形截图）、`C:\sm19probe\ui.ps1`（激活窗口 + 点击/拖拽/按键后再截图）。

## 8. 已知限制

1. **高亮不写盘**：只在 UI 层记录区间，原版高亮存在组件 format 里，需要 `data/Compon` 的格式写回支持。
2. **搜索同步扫描**：标题全量 + 正文前 200 槽位，大集合建议改协程分批。
3. **正文编辑入口**：`ReaderView(editable=true)` 已可用且 `onBodyEdited` → 事务写回已接好，但界面暂只传只读模式（避免误改）。
4. **`Selection.text` 仅用于显示**：D 提示它可能含 `&amp;`/源空白；Extract/Cloze 只用 startChar/endChar（Extractor 码点口径）。
5. 并行开发时多个 Gradle 进程同写 `build/` 会触发增设备份文件异常；用 `-Pkotlin.incremental=false` 规避。

## 9. 构建

```powershell
$gradle = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $gradle compileKotlin --no-daemon --offline
# 并行开发期建议加 "-Pkotlin.incremental=false"

# 运行（可用 SM_COLLECTION 直接打开集合）
$env:SM_COLLECTION = "C:\sm19probe\ui_collections\EXTEST_ui"
& $gradle run --no-daemon --offline
```

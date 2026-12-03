# C 模块：现代化桌面界面（SuperMemo → Kotlin + Compose Desktop）

> 增量报告。最后一次更新：编译通过 + 运行截图阶段。

## 0. 状态速览

| 项 | 状态 | 证据 |
|---|---|---|
| `compileKotlin` | ✅ 通过 | `BUILD SUCCESSFUL in 48s`（`--offline --no-daemon -Pkotlin.incremental=false`） |
| 三栏 + 顶栏 + 状态栏 | ✅ | `ui/MainScreen.kt` |
| 左右栏拖拽调宽 | ✅ | `theme/Components.kt::VerticalSplitter` + `MainScreen` 里 dp 夹取 180–560 / 240–520 |
| 深浅色主题（跟随系统 + 手动） | ✅ | `theme/Theme.kt::SystemTheme`（读 `AppsUseLightTheme` 注册表） |
| 全中文界面 | ✅ | 所有文案中文 |
| 按钮真实调用引擎/读取器 | ✅ | 见 §4 对照表，无空 `{}` onClick |
| 假数据 | ✅ 无 | 未打开集合时 `element=null / stats=null`，界面显示空态 |
| Reader 接入 | ✅ 已切到 D 的 `reader/ReaderView.kt` | `ui/ReaderHost.kt` 单点封装 |
| 截图 | ⏳ 进行中 | `C:\sm19probe\shots_kotlin\` |

## 1. 文件与所有权

只改了属于 C 的文件（`ui/**` 除 `reader/`、`Main.kt`），**没有碰** `core/Contracts.kt`、`data/**`、`engine/**`、`reader/**`、`build.gradle.kts`。

```
src/main/kotlin/com/supermemo/
├── Main.kt                      入口：Window + 原生菜单栏 + MainScreen
└── ui/
    ├── MainScreen.kt            主窗口骨架（三栏/快捷键/浮层调度）
    ├── AppController.kt         状态中枢：所有引擎/读取器调用的唯一入口
    ├── ServiceLocator.kt        反射接 A/B 的真实实现（CollectionStore / DefaultLearningEngine）
    ├── StubProviders.kt         临时空实现 NullReader / NullEngine（无副作用）
    ├── TopBar.kt                顶栏 + 搜索框 + 搜索结果显示
    ├── ContentsPanel.kt         左栏知识树（懒加载/类型图标/到期点/当前高亮）
    ├── PropertiesPanel.kt       右栏学习属性（reps/interval/AF/nextRep/ordinal + 操作按钮）
    ├── LearnBar.kt              学习操作栏（Next/五档/Done/Remember/Reschedule/Queue）
    ├── SelectionToolbar.kt      Extract/Cloze/高亮 浮出工具条
    ├── CommandPalette.kt        Ctrl+K 命令面板（对应原版菜单，30 条命令）
    ├── SettingsDialog.kt        设置（主题/字体/字号/快捷键）+ Remember/Reschedule 输入框 + 关于
    ├── StatusBar.kt             状态栏（槽位/到期/选中字数/负载/结果）
    ├── WelcomeScreen.kt         欢迎页（最近集合/浏览/接入状态）
    ├── ReaderHost.kt            阅读区单点封装（调 reader/ReaderView.kt）
    ├── FileDialogs.kt           原生目录选择（JFileChooser）
    ├── UiFormat.kt              TDateTime/日期/相对日期/AF 格式化
    └── theme/
        ├── Theme.kt             颜色/字体/间距/圆角/深浅色/系统深浅色探测
        └── Components.kt        卡片/按钮/图标按钮/徽章/键值行/拖拽分隔条/空态
```

## 2. 设计系统（`ui/theme/Theme.kt`）

- **颜色**：主色蓝 `#1976D2`（深色主题用 `#64B5F6`）；成功绿 `#2E7D32`；警告黄 `#F9A825`（文字用 `#B26A00` 保证对比度）；危险红 `#C62828`。
  另加语义色：`surface / surfaceAlt / border / textPrimary / textSecondary / hover / selected / topic / item / task / concept / statusBarBg`。
- **字体**：界面字体可选 `系统默认 / 思源黑体 / 微软雅黑 / 黑体 / 宋体`，从 `C:\Windows\Fonts` 找真实字体文件，**用 AWT `Font.createFont` 预校验**后才交给 Compose（`androidx.compose.ui.text.platform.Font`），解析失败自动回退 `SansSerif`，不会崩。
  等宽字体固定 Consolas（`consola.ttf`），缺失回退 `Monospace`。
- **间距**：`Sp.xs/s/m/l/xl = 4/8/12/16/24 dp`。
- **圆角**：`Rad.s/m/l = 4/8/12 dp`，徽章用 pill（999dp）。
- **高 DPI**：全部 dp/sp，无写死像素；窗口尺寸用 `DpSize`。
- **主题模式**：`跟随系统`（读 `HKCU\...\Themes\Personalize\AppsUseLightTheme`，5 秒缓存）/ `浅色` / `深色`，可在顶栏 pill、设置、菜单、命令面板切换。

## 3. 界面与布局

```
┌─────────────────────────────────────────────────────────────┐
│ 顶栏：SM 标记 | 集合名+路径 | 搜索框 | 命令(Ctrl+K) | 主题 | 设置 | 打开集合 | 关闭 │
├──────────┬──────────────────────────────┬───────────────────┤
│ Contents │ 元素标题条（类型/标题/到期/reps·间隔·AF） │ 学习属性 │
│ 知识树    │ ReaderView（D 模块）           │ 调度/集合概览     │
│ 懒加载    │  ↓ 选中文字浮出工具条          │ Remember 等按钮   │
├──────────┴──────────────────────────────┴───────────────────┤
│ 学习操作栏：Next repetition | 1 Bad 2 Fail 3 Pass 4 Good 5 Bright | Done | Remember | Reschedule | Queue │
├─────────────────────────────────────────────────────────────┤
│ 状态栏：槽位 | 到期 | 选中字数 | 今天负载 | 第几天 | 结果消息 | 引擎✓/✗ 只读/可写 │
└─────────────────────────────────────────────────────────────┘
```

- 左右栏之间有 5dp 拖拽条：悬停高亮、`E_RESIZE` 光标、`detectDragGestures` 调宽并夹取。
- 欢迎页在 `reader == null` 时占据内容区（不画假树、不画假元素）。

## 4. 按钮 → 真实方法对照表（无空 onClick）

| 界面元素 | 最终调用 |
|---|---|
| 顶栏「打开集合」/ 菜单 文件→打开 / Ctrl+O | `FileDialogs.chooseCollection()` → `AppController.openCollection(path)` → `ServiceLocator.open()` → `CollectionStore.open(path)`（回退：`CollectionStore(String)` + `load()`） |
| 欢迎页最近集合条目 / 「打开」 | `AppController.openCollection(path)`（同上） |
| 顶栏「关闭」/ Ctrl+W / 菜单 | `AppController.closeCollection()` |
| 搜索框输入 | `CollectionReader.allSlots()` + `title(slot)` + `body(slot)`（命中 40 条上限，正文扫描限 200 个槽位） |
| 搜索结果行 | `AppController.selectSlot(slot)` → `CollectionReader.element(slot)` + `bodyHtml(slot)` |
| 知识树行点击 | `selectSlot(slot)` → `CollectionReader.element/title` + `bodyHtml` |
| 知识树箭头 | `toggleExpanded()` → `CollectionReader.childrenOf(slot)`（只展开才读下一层） |
| 左栏刷新 / F5 / 菜单 | `AppController.refreshCollection()` → `stats()` / `todayDayIndex()` / `dueSlots(day)` / `allSlots()` |
| LearnBar「Next repetition」/ N / 菜单 | `LearningEngine.nextRepetition(slot)` |
| LearnBar 评分 1–5 / 菜单 | `LearningEngine.gradeItem(slot, 1..5)` |
| LearnBar「Done」/ Del / 菜单 | `LearningEngine.doneTopic(slot)` |
| LearnBar「Remember」/ 属性面板 | 弹间隔对话框 → `LearningEngine.remember(slot, days)` |
| LearnBar「Reschedule」/ 属性面板 | 弹间隔对话框 → `LearningEngine.reschedule(slot, days)` |
| LearnBar「Queue」/ 属性面板「加入队列」 | `LearningEngine.queue(slot)` |
| 属性面板「到队列」 | `CollectionReader.queue()` → `selectSlot(first)` |
| 选中浮出「Extract」 | `LearningEngine.extract(slot, sel.startChar, sel.endChar)` |
| 选中浮出「Cloze」/ Ctrl+Shift+C | `LearningEngine.cloze(slot, sel.startChar, sel.endChar)` |
| 选中浮出「高亮」 | UI 层标记 `controller.highlights`（写回组件高亮需要组件级 API，见 §7） |
| 阅读器选区变化 | `ReaderCallbacks.onSelectionChanged` → `AppController.selection`（驱动工具条） |
| 阅读器正文编辑 | `ReaderCallbacks.onBodyEdited` → `AppController.saveBody()` → `CollectionWriter.transaction { putBody(slot, body) }` |
| 阅读器链接点击 | `ReaderCallbacks.onLinkClicked` → 解析数字槽位 → `selectSlot(slot)` |
| 命令面板（Ctrl+K） | 30 条命令，逐条绑定上面的 controller 方法 |
| 设置对话框 | 主题 → `setTheme`；字体/字号/单键快捷键 → `updateSettings`（写 Preferences）；恢复默认 |
| 菜单 学习/阅读/视图/帮助 | 同表，全部走 `controller.*` |

**结果回显**：`AppController.applyResult` 把 `LearnResult` 的 `oldInterval → newInterval`、`oldAF → newAF`、`newSlot`、`message` 写进状态栏；失败显示红色并保留引擎的 `message`。`Refresh` 后重新读 `stats/dayIndex/dueSlots`。

## 5. 数据接入（反射，不改 A/B 的文件）

A/B 的类已经落地，`ServiceLocator` 按以下顺序接：

1. 显式注册（`ServiceLocator.readerFactory / engineFactory`，集成方或测试可覆盖）
2. 已知 FQN：
   - `com.supermemo.engine.CollectionStore`（构造器 `(String)` 或伴生 `open(path)`）
   - `com.supermemo.engine.DefaultLearningEngine`（构造器 `(CollectionWriter)`，回退伴生 `create(writer)`）
3. classpath 扫描：任何实现 `CollectionReader` / `LearningEngine` 的非抽象类（只扫 `com.supermemo.*`）

读不到实现时返回 `null` → 界面显示「未打开集合」，引擎显示「未接入」，按钮禁用。**没有任何假数据分支。**

A 额外提供的 `bodyHtml(slot)`（含 HTML 标签的原文）也通过反射优先取用，取不到退回契约里的 `body(slot)`。

## 6. 快捷键

`Ctrl+K` 命令面板 · `Ctrl+O` 打开 · `Ctrl+W` 关闭 · `Ctrl+,` 设置 · `Ctrl+E` Extract · `Ctrl+Shift+C` Cloze · `F5` 刷新 · `1–5` 评分 · `N` Next repetition · `Del` Done · `Esc` 关浮层。
单键快捷键可在设置里关闭；因为在根节点用**冒泡**阶段的 `onKeyEvent`，输入框里打字不会误触。

## 7. 已知限制

1. **高亮写回**：目前只在 UI 层记录选中区间，没有写进组件/HTML。原版高亮存在组件的 format 里，需要 `data/Compon` 的格式解析支持，留给 A 或后续。
2. **搜索是同步扫描**：标题全量 + 正文前 200 槽位。大集合（>2 万元素）建议改成协程分批。
3. **Editor 模式**：`ReaderView(editable = true)` 已可用，但界面暂只传只读模式；正文编辑回调已接好（`saveBody` → 事务写回）。
4. **截图/运行依赖全模块编译**：A/B/D 正在并行改代码，`gradle run` 需要等他们编译干净。

## 8. 构建

```powershell
$gradle = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $gradle compileKotlin --no-daemon --offline "-Pkotlin.incremental=false"
```

> 注意：并行开发时多个 Gradle 进程同时写 `build/` 会让 Kotlin 增量编译的 backup 机制报
> `NoSuchFileException ... kotlin-backups.../NN.backup`。编译时加 `-Pkotlin.incremental=false` 可绕开。

启动时想直接打开某个集合（脚本化验证/截图用）：

```powershell
$env:SM_COLLECTION = "C:\supermemo\systems\EXTEST"
& $gradle run --no-daemon --offline "-Pkotlin.incremental=false"
```

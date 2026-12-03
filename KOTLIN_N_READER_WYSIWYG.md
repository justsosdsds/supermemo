# KOTLIN_N_READER_WYSIWYG.md —— N 模块：阅读器「所见即所得编辑 + 图片 + 阅读点」

> 任务书第六节三块最弱的地方（① 编辑是源码编辑 ② 图片不显示 ③ 阅读点没接 UI）本模块全部落地。
> 结论先说：**没有引入任何新依赖**（`build.gradle.kts` 一行没动），
> 用「块级模型 + 每块一个 `BasicTextField` + `VisualTransformation` 绘样式」实现 WYSIWYG，
> 图片按 `registry/Image.mem → elements/<fileSlot>.<ext>` 真实解码显示，
> 阅读点按 `compon.dat` 参数块 +23..+38 的字节布局读写并接进 UI。
>
> 单测：**新增 46 项全绿**（`NReaderBlocksTest` 21 + `NReaderEditTest` 9 +
> `NReaderReadPointTest` 9 + `NReaderImageTest` 7），已在官方 `run-tests.ps1` 数组末尾追加 4 个类。
> 官方构建产物上全量 **390 项 / 0 失败**（原来 280 项基线 + 其它模块新增的 64 项 + N 的 46 项，
> 见 §4.3）；280 基线里没有任何一项因 N 模块退化。

更新：2026-12-03（N 模块 / reader-wysiwyg）。

---

## 0. 交付清单

| 交付物 | 路径 | 说明 |
|---|---|---|
| 块级 WYSIWYG 数据层 | `kotlin/src/main/kotlin/com/supermemo/reader/HtmlBlocks.kt` | 行内标记 + 块模型 + 解析/序列化 + 增删改/拆分合并 + 协议偏移 |
| 落盘策略 | `.../reader/EditScheduler.kt` | 400ms 防抖 / IME 组合期间不落盘 / Ctrl+S |
| 阅读点 | `.../reader/ReadPoint.kt` | `compon.dat` 参数块字节编解码 + 集合级读写（`TxScope2.putReadPoint`） |
| 图片解析 | `.../reader/ImageStore.kt`（纯 Kotlin） | `Image.mem`/`Image.rtx`/`elements/<slot>.<ext>` → 文件 |
| 图片解码 | `.../reader/ReaderImages.kt` | ImageIO → Compose `ImageBitmap`；解不出返回占位说明 |
| 原文定位 | `.../reader/SourceLocator.kt` | 块/行/HTML 下标/协议偏移/链接 + Reference 来源链接 |
| 阅读器视图 | `.../reader/ReaderView.kt`（重写） | 阅读模式保留 Level C+；新增编辑模式（工具条/块编辑/图片/阅读点恢复） |
| 新界面 | `.../ui/reader/ReaderPane.kt` | 阅读/编辑切换、保存状态、图片区、来源定位信息条、Ctrl+点击开浏览器 |
| 截图入口 | `.../ui/reader/ReaderShotMain.kt` | 独立窗口（不动 Main.kt），4 种模式用于验收/截图 |
| 单测 | `src/test/.../reader/NReader*Test.kt` | 46 项 |
| 截图 | `C:\sm19probe\shots_kotlin\n_0*.png` | 7 张（见 §5） |

**改动范围**：只动了 `reader/**`、新建 `ui/reader/**`、测试 `reader/**`，以及 `run-tests.ps1` 数组末尾（+4 行）。
`core/**`、`data/**`、`engine/**`、`ui/` 其它目录、`tools/**`、`build.gradle.kts` 一个字节没改。

---

## 1. 第一件事：所见即所得编辑（核心）

### 1.1 为什么是「块级」而不是一个 `BasicTextField`

任务书要求「不要用简单的 Compose TextField 模拟完整阅读器」。SuperMemo 的正文
（Text 注册表成员）本来就是**一段 HTML 片段**：段落之间用 CRLF 分隔，段内可能有
`<B>/<I>/<U>/<S>/<CODE>/<SUB>/<SUP>/<SPAN class=extract>/<SPAN class=highlight>/<A HREF>`，
还可能是 `<P>/<H2>/<BLOCKQUOTE>/<UL>/<PRE>` 块。一个 TextField 只能显示纯文本，
一改就丢全部标签（旧 Level C 的回写 `plainTextToHtml` 就是这个问题）。

所以：

```
正文 HTML ──parseHtmlDoc──► HtmlDoc{ Block* }
                              Block = 段落/标题/引用/列表/代码/图片/分隔线/只读原文
                                 ├─ inline: InlineText{ text + Mark[] }   ← 行内样式（B/I/U/高亮/链接/摘录）
                                 ├─ raw: String                          ← 原文片段（含包装标签）
                                 └─ sepBefore: String                    ← 与上一块之间的原文分隔符（通常 CRLF）
                            ◄──serialize()── 正文 HTML（未改的块原样输出）
```

* **每块一个 `BasicTextField`**（列表按项、代码/引用/标题同一编辑器不同样式）。
* **样式用 `VisualTransformation` 绘制**：输入框内部状态始终是纯文本（IME 组合串长度
  与文本一致），样式每帧从 `Mark[]` 重算 → 打字时粗体/高亮/链接**当场可见**，
  不会因为「AnnotatedString 区间 + 组合串」不一致而崩。
* **块间操作**：Enter 拆段（标题拆出来的是段落）、Shift+Enter 段内换行、
  块首 Backspace 与上一块合并、工具条 +段落/↑/↓/删块/原文→段/改类型（H1/H2/段落/引用/
  无序/有序/代码）。
* **行内标记随编辑平移**：`InlineText.edit(newText)` 用公共前后缀算出改动区间，
  把每个 `Mark` 的 `[start,end)` 平移/裁剪；插入/删除/替换/粘贴都走这一条路径。

### 1.2 字节级往返（这是能不能「不丢东西」的关键）

**没改过的块直接输出 `raw`**（原文，含它原来的 `<P>`/`<H2>` 包装和分隔符），
只有被改过的块才按模型重新生成 HTML。效果：

```kotlin
parseHtmlDoc(body).serialize() == body      // 对 EXTEST 全部正文 + 各种 HTML 形态均成立
```

单测 `sampleBodiesRoundTripByteIdentical` 覆盖 11 个手写样本 + EXTEST 全部非空正文；
`realExtestBodiesAreByteStable` 再在真实集合上跑一遍。
`editingOneBlockKeepsOtherBlocksByteExact` 断言「改中间一段，前后块原文一个字节不变」。

### 1.3 中文输入法（IME）与落盘策略

`EditScheduler`（纯逻辑，可注入时钟）三条规则：

| 规则 | 行为 | 单测 |
|---|---|---|
| 400ms 防抖 | 最后一次输入后静默 400ms 才落盘；连续打字不落盘 | `debounceIsFourHundredMilliseconds`、`continuousTypingOnlySavesAfterTheLastKeystroke` |
| IME 组合期间**绝不写盘** | `composition != null` 时中间串（拼音/候选）既不进模型也不写盘；手动保存也拒绝 | `compositionNeverSavesEvenAfterALongPause`、`compositionIntermediateStringsDoNotReachTheModel` |
| 手动保存 | Ctrl+S 跳过防抖立即写（组合态除外） | `manualSaveBypassesDebounceButNotComposition` |

UI 侧的实现（`ReaderView.kt` `EditableTextBlock`）：
* 文本**总是**进模型（否则组合态下模型落后屏幕，退出时可能丢一次输入）；
  「组合期间不写盘」由 `EditScheduler` 保证，不是靠丢弃文本；
* 组合态按 Enter 不拆段（把 Enter 交还输入法确认候选）；
* 组合态不执行「外部改动同步」，避免重置 `TextFieldValue` 打断输入法；
* 自动保存的 `LaunchedEffect(doc, composing)` 在组合态直接返回，组合结束后重新计时；
* **失焦视为组合结束**（`onFocusChanged` → `onComposing(false)`）：防止某个输入法把
  composition 挂住导致「永远不保存」。

> 实测发现（对以后做 UI 自动化的人有用）：用 `SendKeys` 往 Compose Desktop 的
> `BasicTextField` 注入按键时，`TextFieldValue.composition` **保持非 null**（被当成组合态），
> 于是「组合期间不落盘」会正确地拒绝保存 —— 这不是 bug，但**不能用 SendKeys 演示防抖落盘**。
> 截图 `n_07` 因此改用「剪贴板粘贴」（粘贴是提交动作，composition == null）：
> 粘贴 6 个汉字 → 400ms 后自动保存，`body saved: ok=true chars=528`、状态行
> 「已保存（防抖 400ms）· 528 字符」。
> 诊断小程序在 `work/imeprobe/`（独立工程，可复现 `composition` 的取值）。


「编辑后内容持久化」走 `ReaderCallbacks.onBodyEdited` → 调用方 `writer.transaction { putBody(slot, body) }`；
`ReaderPane` 里接的就是 `TxScope.putBody`。单测 `editSerializePutBodyReadBackIsIdentical` /
`multiBlockEditKeepsOtherBlocksAndSurvivesReload` 在 EXTEST 副本上真写盘再重读，逐字节比较。

### 1.4 格式化复用 `engine/Formatter.FormatEngine`

工具条 / Ctrl+B、Ctrl+I、Ctrl+U 的「加粗/斜体/下划线/删除线/高亮」**不是自己拼标签**：

1. 把块单独当成一段正文：`style.open + 行内 HTML + style.close`；
2. 块内 UTF-16 选区 → 原文 HTML 下标（`RenderedMap`，实体/CRLF 都算对）→ 码点偏移；
3. `FormatEngine.apply(blockHtml, cpStart, cpEnd, BOLD/HIGHLIGHT/…)`；
4. 结果剥掉包装 → `parseInlineHtml` 回 `InlineText`。

所以高亮写出来的就是 `<SPAN class=highlight>`（与 `TxScope2.putHighlight` 同一形态），
粗体是 `<B>`，与 B 模块工具条的标记形态完全一致。
单测：`boldViaFormatEngineKeepsTextAndAddsSemanticTag`、`highlightViaFormatEngineUsesSharedMarkerForm`、
`italicOnWrappedBlockKeepsWrapper`。

### 1.5 块级增删/移动/改类型后的 HTML 结构

`insertDeleteMoveChangeKindProduceValidStructure`：
`第一段\r\n第二段\r\n第三段` → 插入空段 → 删除 → 移块 → 改 `<H2>` / `<OL>` / `<PRE>`，
逐项断言结构（删除只吃掉一个分隔符，不会多出空行）。
`splitAndMergeAreInverseForPlainParagraph` 断言拆段再合并回到原文；
`headingSplitProducesParagraphBlock` 断言标题拆出来的是段落。

### 1.6 偏移口径（全篇统一）

* UI / Compose / `InlineText.text`：**UTF-16 char index**；
* 对外（`core.Selection`、阅读点、Extractor）：**Unicode 码点**，相对 `Extractor.stripTags(body)`；
* 块内换算：`text 下标 → 原文 HTML 下标（RenderedMap）→ Extractor.rawCharOffsetOfHtmlIndex`
  —— 唯一与 B 模块同源的路径；反方向（协议 → 渲染）新增在 `reader/OffsetBridge.kt`：
  `protocolOffsetToHtmlIndex` / `protocolOffsetToRendered`（阅读点恢复用）。

单测 `protocolOffsetsMatchExtractorForPlainAndTaggedBodies` 逐块断言协议起点/长度，
`locateProtocolRoundTripsToBlockAndTextIndex` 对**每个块内每个位置**做协议↔文本往返。

---

## 2. 第二件事：图片与超链接

### 2.1 图片存储格式（自己核实过了）

任务书给的两种猜测只对了一半。实测（`sm19src/units/smimage.pas`、`smmedia.pas` 单元头 +
样本集合 `C:\sm19media\GT1_afterpaste` 逐字节）：

```
compon.dat  Image 组件（28 字节，type header 0x1902）
  +20 i32 registryId  ----------┐
registry/Image.mem  30 字节/条  │（与 Text 族同一布局）
  +0  i32 useCount              │
  +4  u8  linkType（2 = elements/<fileSlot>.<ext>；5 = 导入的磁盘文件；0 = 死记录）
  +10 i32 rtxOffset / +14 i32 rtxLength  → Image.rtx 里的成员名
  +18 i32 lstRelated
  +22 i32 fileSlot  ------------┘  ← 图片文件槽位（扩展名不在记录里）
elements/<fileSlot>.<ext>        图片本体（原版按每层 40 个文件可分多级子目录）
```

样本证据（`NReaderImageTest` 全部断言）：

```
元素 1 组件组（+6 = 3861）→ 1 个 Image 组件（hdr 0x1902, registryId=1）
registry/Image.mem 成员 1 → useCount=1, linkType=2, fileSlot=7, rtx 成员名非空
elements/7.jpg      → 9105 字节，魔数 FF D8（JPEG），ImageIO 解码 100×50
```

`ImageStore.images(root, slot)` 返回 `ComponentImageRef`（组件号/registryId/几何/文件/说明）；
`ReaderImages.load` 用 `ImageIO` 解码成 `ImageBitmap`，UI 用 `Image(painter=BitmapPainter(...))` 显示，
宽度占满、按**位图真实比例**约束高度（组件几何 W/H 只作尺寸提示，不拿来拉伸图片）。

### 2.2 诚实降级

| 情况 | UI | note |
|---|---|---|
| 注册表成员缺失 / 死记录 | 「图片组件 #N（格式未解）」占位 | `registry/Image.mem 里没有成员 #N` / `死记录（linkType=0）` |
| 文件槽位找不到 | 同上 | `文件槽位 7 在 elements/ 下找不到` |
| 找到但解码失败（如 `elements/<slot>.IMG` 未解格式） | 同上 | `文件 7.IMG 已找到但解码失败（格式未解）` |
| 没有 registryId | 同上 | `组件没有 registryId` |

`missingFileIsReportedHonestly` 在副本上删掉 `7.jpg` 后断言 `ok=false` 且 note 含「找不到/缺失」；
`nonExistentCollectionIsEmptyNotCrash` 断言路径不存在时返回空而不是抛异常。

### 2.3 超链接

* 普通点击 → `ReaderCallbacks.onLinkClicked(href)`（原有行为），`ReaderPane` 把**链接目标**
  显示在底部信息条；
* **Ctrl+点击 → 系统浏览器打开**（`ReaderPane.onOpenLink` → `java.awt.Desktop.browse`，
  只放行 `http/https/mailto`，其它协议显示「未打开」原因）；
* 编辑模式里链接是蓝色下划线（`MarkKind.LINK`），改文本时 href 跟着区间平移，
  序列化成 `<A HREF="...">`。

---

## 3. 第三件事：阅读点保存与恢复

### 3.1 字节布局（与 `smcompon.pas` 的 TSMReadPoint 一致）

```
compon.dat 组件组
  +0 u16 magic 0xD431   +2 u16 length   +4 i32 dummy(+4 低字节=槽位)
  +8 u8 组件数 n        +9 u16 skip(实测 43)
  +11 skip 字节 参数块  ← 阅读点在这里
      参数块 +23 u8  Scaled（原版恒 1）
      参数块 +24 i32 Start（正文纯文本字符偏移 = Extractor 码点口径）
      参数块 +28 u16 Length（选中长度；0/1 = 只有光标）
      参数块 +30 u8  Component（组件号 1 基；0 = 没有阅读点）
      参数块 +35 i32 ScrollTop
  +11+skip  n 个组件
```

* **读**：`ReadPointCodec.readFromGroup/read/readFromDisk`（`compon.dat` 参数块解析；
  读侧没有 API，所以在 `reader/` 里自己读，`data/Compon.kt` 的解析器照用）。
* **写**：`saveReadPoint(writer, slot, rp)` → `writer.transaction { putReadPoint(...) }`
  （`TxScope2.putReadPoint`，两阶段提交、参数块原地覆盖、组长度不变）。
* **清**：`clearReadPoint(writer, slot)`（四个字段清零，Scaled 保持 1，与原版 `EdReadPointClear` 一致）。

单测（`NReaderReadPointTest` 9 项）：
* `writeIntoChangesOnlyTheReadPointBytes`：写 `start=123 len=7 comp=1 scroll=456` 后，
  **参数块之外字节一个不动**，并逐字段断言编码；
* `putReadPointThenReopenMatchesBytes`：在 EXTEST 副本上真走 `TxScope2.putReadPoint`，
  再次打开集合 `readFromDisk` 读回 == 写入值（字节级），且只动了那一小段；
* `shortReservedBlockIsRejected`：参数块不足 39 字节 → 拒绝（返回 null，不写坏数据）；
* `saveReadPointHelperReportsFailureWithoutComponentGroup`：没有组件组的元素返回 false 且字节不变。

### 3.2 接进 UI

* 打开元素：`ReaderPane` 用 `ReadPointCodec.readFromDisk` 读 → `ReaderView(readPoint=…)`：
  * 阅读模式：滚到 `scrollTop`；`start/length` 经协议 → 渲染偏移恢复**蓝色选中**；
  * 编辑模式：定位到对应块 + 块内 `TextRange`，并聚焦该块；
* 用户滚动 / 改选区：**500ms 防抖**回调 `onReadPointChange` → `saveReadPoint` 写盘；
  状态条显示「阅读点已保存 · start/len/scroll」；
* 坐标：`start/length` 一律是 **Extractor 码点偏移**（与阅读器选区回调同一口径），
  因此「读到哪」与「Extract/Cloze 选区」天然一致。

截图 `n_04_readpoint_restore.png`：demo 用 `saveReadPoint` 写 `start=22 len=20`，
重新打开后蓝色选中正好是「BBB second paragraph」，底部信息条：
`第 2 块（段落）· 块内 [0,20) · 协议 [22,42) · HTML [22,42) · 选中「BBB second paragraph」`。

> 已知小偏差：渲染口径会折叠空白（两个空格→一个、CRLF→一个换行），
> 如果阅读点 Start 正好落在被折叠的空格里，恢复时会**吸附到下一个可见字符**（协议 end 不变）。
> 这是「协议偏移（含空白）↔ 渲染偏移（折叠空白）」的固有差异，已记录在 §6。

---

## 4. 测试

### 4.1 新增 4 个测试类（46 项）

| 类 | 项数 | 覆盖 |
|---|---|---|
| `com.supermemo.reader.NReaderBlocksTest` | 21 | 字节级往返（含 EXTEST 真实正文）、改一块不动别的块、中文+标签、emoji+摘录标记、行内标记平移、块增删/移动/改类型、拆分合并、列表项、RAW 容器、协议偏移与定位、来源定位、FormatEngine 加粗/高亮/斜体、重叠标记序列化、未知标签保真、空正文 |
| `com.supermemo.reader.NReaderEditTest` | 9 | 400ms 防抖、连续输入、IME 组合期间不落盘（含手动保存）、组合结束重新计时、组合中间串不进模型、真写盘→重读一致、格式化后落盘、多块编辑落盘 |
| `com.supermemo.reader.NReaderReadPointTest` | 9 | 参数块字节编解码、只改阅读点字节、字段夹取、短参数块拒绝、标准参数块=无阅读点、`putReadPoint` 真写盘重读、clear、无组件组失败不改字节、无组件组读 null |
| `com.supermemo.reader.NReaderImageTest` | 7 | `Image.mem` 原始字节、`Image.rtx` 成员名、fileSlot→`elements/7.jpg`、组件解析、ImageIO 解码、无注册表集合为空、缺文件诚实降级、组件组无 Image 组件 |

测试**不加载 Compose 运行时**（`run-tests.ps1` 的 classpath 只有 junit + kotlin-stdlib + 主/测试类）：
图片解码只在 `ReaderImages`（Compose）里，`ImageStore` 是纯 Kotlin；
「IME 不崩」用与 UI **同一条策略**的逻辑测试代替（组合态中间串不写盘）。

### 4.2 独立构建（其它 agent 并发编译时用）

新增 `work/ncheck/`（侧构建，只编译 core/data + 7 个 engine 文件 + reader + ui/theme + ui/reader；
`build.gradle.kts` 不动）：

```powershell
powershell -NoProfile -File work/ncheck/sync.ps1
<gradle.bat> -p work/ncheck compileKotlin compileTestKotlin --no-daemon --offline
powershell -NoProfile -File work/ncheck/run-tests.ps1      # ===== TOTAL: 76 passed / 0 failed =====
```

（76 = 本模块 46 + 原有 reader 30。）

### 4.3 官方构建 / 全量测试

* `compileKotlin`（官方，主工程）：**BUILD SUCCESSFUL**；
* `compileTestKotlin`（官方）：**BUILD SUCCESSFUL**（N 模块 4 个测试类全部编译）；
* `run-tests.ps1` 数组末尾已追加 4 个新类（只加行，不改动原有条目）。

运行官方全量测试时遇到一个**环境竞争**：其它 agent 的 Gradle 构建会在开始时清空
`build/classes/kotlin/main`，如果此时正好在跑 `run-tests.ps1`，会出现「大量测试一起
ClassNotFound」的假失败（实测两次：242/44 与 50/123，第二次时 `build/classes/kotlin/main`
目录整个不存在）。为了拿到可信结果，新增 `work/ncheck/run-official-copy.ps1`：
先把**官方构建输出**（`build/classes/kotlin/{main,test}`）快照到 `work/ncheck/official/`，
再按 `run-tests.ps1` 里的测试类清单跑 JUnit。最终结果（2026-12-03 22:2x，官方构建快照
1228 个 main class / 49 个 test class）：

```
  PASS  data.* / engine.*（全部 26 个类）
  PASS  reader.HtmlOffsetTest / HtmlStyleTest / HtmlTextStripTest / OffsetBridgeTest / PlainTextToHtmlTest
  PASS  reader.NReaderBlocksTest                        21
  PASS  reader.NReaderEditTest                           9
  PASS  reader.NReaderReadPointTest                      9
  PASS  reader.NReaderImageTest                          7
  ===== TOTAL: 390 passed / 0 failed  (31 classes) =====
```

即：在**官方 `compileKotlin` + `compileTestKotlin` 的产物**上，全量 390 项（含 N 的 46 项）
0 失败。官方 `run-tests.ps1` 脚本本身没改（只在测试数组末尾加了 4 行类名）；
等其它 agent 不再并发构建时直接跑它也会得到同样结果。

---

## 5. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `n_01_read_mode.png` | 阅读模式（EXTEST slot 2）：正文 + 底部「阅读点已恢复: start=40 len=1」；信息条显示「第 2 块（段落）· 块内 [18,19) · 协议 [40,41) · HTML [40,41) · 选中「p」」 |
| `n_02_edit_wysiwyg.png` | **编辑模式**富文本样张：H2 标题、粗体/斜体/下划线/删除线/黄色高亮/摘录标记/蓝色链接/等宽/上下标/emoji、引用块、列表、代码块；两行工具条；每块左侧类型标记（H2/¶/❝/•/</>） |
| `n_03_image_component.png` | **图片组件显示**（`GT1_afterpaste` 元素 1）：真实 JPEG 解码显示（红圆/蓝方/MEDIA-TEST-42），标注「图片组件 #1 · registryId=1 · 7.jpg」「1 个图片组件」 |
| `n_04_readpoint_restore.png` | **阅读点写入→恢复**：`saveReadPoint(start=22,len=20)` 后重开，蓝色选中「BBB second paragraph」，信息条给块内/协议/HTML 三重定位 |
| `n_05_edit_saved.png` | **编辑后持久化（手动）**：Ctrl+S 后工具条与底栏显示「已保存（Ctrl+S）· 522 字符」，demo stdout `body saved: ok=true chars=522`（`putBody` 真写盘） |
| `n_06_edit_selection_location.png` | **编辑模式选区 + 来源定位**：拖选第一段 → 底栏「第 2 块（段落）· 块内 [2,15) · 协议 [20,33) · HTML [29,66) · 选中…」+「阅读点已保存 · start=20 len=13」（选区变化 500ms 防抖写阅读点） |
| `n_07_debounce_saved.png` | **400ms 防抖自动落盘**：剪贴板粘贴 6 个汉字 → 状态行「已保存（防抖 400ms）· 528 字符」+ `body saved: ok=true chars=528` |

截图都在**副本**（`%SM19_PROBE%\kt_runs\KT_N_*`）上拍，原集合只读。

---

## 6. 已知限制 / 偏差（诚实清单）

1. **未改的块字节级保真；改过的块按规范形态重写。** 规范形态：`<B>/<I>/<U>/<S>/<CODE>/
   <SUB>/<SUP>/<SPAN class=highlight>/<SPAN class=extract>/<A HREF>`；文本里 `&` 只在
   看起来像会被解码的实体时才转义、`<` 一律转义（尽量不改 Extractor 的可见字符数）。
2. **含块级子元素的 `DIV` / `TABLE` / 未知容器 = 只读原文块**（`BlockKind.RAW`）：
   原文照存、显示可见文本；用户显式点「原文→段」才丢原标签换段落（不静默丢数据）。
   嵌套列表同理（含 `<UL>` 的 `<LI>` 整组按 RAW 处理）。
3. **行内未知标签**用 `MarkKind.RAW` 标记保留原文（开闭标签原样，随文本平移）；
   注释/`<![CDATA[]]>`/DOCTYPE 在块级位置原文保留。
4. **阅读点 Start 落在被折叠空白里时会吸附到下一个可见字符**（§3.2 说明）。
   `ReadPointStart` 原版的「差 1 个字符精度」问题（`READING_POSITION_RE.md`）我们不去猜，
   读写都用同一套 Extractor 码点口径，自洽可测。
5. **实体规范化**：编辑过的块把 `&amp;` 之类的实体按其解码文本重写，
   该块内 Extractor 可见字符数可能变化（阅读点会在编辑后重写，不产生错位累积）。
6. **图片按组件顺序竖排在正文下方**，不按原版虚拟画布（0..10000）绝对定位；
   多图片组件的相对位置需要在后续版本补一个画布布局。
7. **行内 `<IMG SRC>`**：保留原文（`MarkKind.IMAGE` 零宽标记），但不在文字流里渲染
   （SuperMemo 的图片一般是独立组件，见 §2.1）。
8. **列表项内的嵌套列表**、表格编辑、图片组件的增删/几何编辑不在本模块（组件增删属 J 模块
   `ComponentPanel`）；本模块只负责显示与正文编辑。
9. **Ctrl+点击开浏览器**依赖 `java.awt.Desktop`；无桌面环境时只显示「未打开」原因。

---

## 7. 集成说明（给 lead / C 模块）

`ui/ReaderHost.kt` 现在是：

```kotlin
ReaderHost(html = controller.bodyHtml, modifier = …, callbacks = rememberReaderCallbacks(controller))
```

只要换成 `ui/reader/ReaderPane.kt` 的 `ReaderPane` 即可获得全部三件事：

```kotlin
ReaderPane(
    html = controller.bodyHtml,
    slot = controller.currentSlot,
    collectionRoot = controller.collectionPath?.let { File(it) },
    writer = controller.writer,
    callbacks = rememberReaderCallbacks(controller),
    title = controller.element?.title ?: "",
    startEditable = false,          // 想默认编辑就 true
    onEditorStatus = { controller.setStatus(it) }   // 可选
)
```

* `onBodyEdited` 仍走原来的 `controller.saveBody(newBody)`（`putBody`），**不需要改 C 模块**；
* 阅读点写盘已封装在 `ReaderPane` 内部（`saveReadPoint`），C 模块不用管；
* 图片 / 来源链接都在 `ReaderPane` 里按 `collectionRoot + slot` 自动读；
* 原来的 `ReaderView(html, modifier, callbacks)` 签名**保持兼容**（新参数都有默认值），
  所以 MainScreen 不改也能编译，只是看不到图片/阅读点/编辑入口。

`ui/reader/ReaderShotMain.kt` 是独立窗口入口（不动 `Main.kt`），用于验收/截图：

```
java -cp <runtimeCp> com.supermemo.ui.reader.ReaderShotMainKt <root> <slot> <read|edit|rich|readpoint>
```

`ReaderShotMain` 会把 `<root>` 复制到 `%SM19_PROBE%\kt_runs\KT_N_<mode>_<pid>`，
所有写操作只发生在副本上。

---

## 8. 复现

```powershell
# 1) 编译（官方构建；离线 + in-process）
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 2) 只跑 N 模块（侧构建，避开并发 build/）
powershell -NoProfile -File work/ncheck/sync.ps1
& $g -p work/ncheck compileKotlin --no-daemon --offline
& $g -p work/ncheck compileTestKotlin --no-daemon --offline
powershell -NoProfile -File work/ncheck/run-tests.ps1

# 3) 截图
& $g -p work/ncheck writeRuntimeCp --no-daemon --offline
powershell -NoProfile -File work/ncheck/shot.ps1 -Mode rich -Slot 2 -Out C:\sm19probe\shots_kotlin\n_02_edit_wysiwyg.png
powershell -NoProfile -File work/ncheck/shot.ps1 -Mode image -Slot 1 -Root C:\sm19media\GT1_afterpaste -Out C:\sm19probe\shots_kotlin\n_03_image_component.png
powershell -NoProfile -File work/ncheck/shot.ps1 -Mode readpoint -Slot 2 -Out C:\sm19probe\shots_kotlin\n_04_readpoint_restore.png
```

安全：所有写测试/截图都在 `C:\sm19probe` 或 `C:\sm19media` 的副本上做；
`C:\supermemo\systems\` 全程只读（`TestFx` 也只提供 readBytes 级读取）。

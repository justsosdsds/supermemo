# KOTLIN_D_READER.md —— D 模块：阅读器与富文本编辑（桌面 WebView 评估 + Level C+ 实现）

> 模块负责人：reader（D 模块）
> 工作目录：`F:\Projects\逆向\kotlin`
> 日期：2026-12-03
> 结论先说：**Level A（JCEF / JavaFX WebView）本次不可落地**（依赖不归 D 改 + 原生体积/IME/互操作风险），
> 实际交付 **Level C+** = 保底 Level C 的自绘选区 **+** 轻量 HTML 行内样式渲染；
> 选区回调真实可用，偏移已对齐 **B 模块 `engine.Extractor` 的口径**（码点偏移）。

---

## 0. 交付清单

| 文件 | 说明 |
|---|---|
| `src/main/kotlin/com/supermemo/reader/HtmlText.kt` | **新增**：`stripTags` / `parseHtml` / `charOffsetToHtmlIndex` / `htmlIndexToCharOffset` / 行内样式与链接区间 / `escapeHtml` / `plainTextToHtml` |
| `src/main/kotlin/com/supermemo/reader/ReaderView.kt` | **新增**：`ReaderView(html, modifier, callbacks, …)`，自绘选区 + 链接点击 + Ctrl+C + 可选编辑模式 |
| `src/main/kotlin/com/supermemo/reader/OffsetBridge.kt` | **新增**：渲染口径 → Extractor 协议口径桥（`ExtractionTextBridge`） |
| `src/main/kotlin/com/supermemo/reader/ReaderDemo.kt` | **新增（可选）**：手动验收页 + `runOffsetSelfCheck()` 自检 |
| `src/test/kotlin/com/supermemo/reader/HtmlTextTest.kt` | **新增**：30 个单测（stripTags / 偏移映射 / 样式区间 / 编码桥 / `plainTextToHtml`） |

**未改动**：`core/Contracts.kt`、`data/**`、`engine/**`、`ui/**`、`build.gradle.kts`、`Main.kt`。
（`src/test/.../reader/` 是新增测试目录，不在读者所有权目录内，但为满足「带单测」要求必须新增；未覆盖/修改任何已有文件。）
**无 git commit**。

---

## 1. 第 1 步：桌面 WebView 方案评估

评估目标：中文排版、选区精度、图片、CSS、包体积、启动速度、许可证。

> 环境事实（本次实测）：
> - Compose 1.6.11 + Kotlin 2.0.0，`jvmToolchain(17)`（Gradle 自动下载的 Adoptium 17），**JDK 不自带 JavaFX**；
> - Gradle 缓存里没有 `org.openjfx` / `me.friwi` / `dev.datlag`，但 **Maven Central 网络可达**（`repo1.maven.org` 443 通，`jcefmaven` metadata HTTP 200）。
>   所以「拉不到依赖」不是网络问题，而是 **`build.gradle.kts` 不归 D 模块改**（任务书明确禁止）——Level A 第一步就被所有权卡住。

### 1.1 JCEF（`me.friwi:jcefmaven`，最新 `152.0.6`，CEF/Chromium 152）

| 维度 | 情况 |
|---|---|
| 中文排版 | ★★★★★ 与 Chrome 同引擎：系统字体 fallback、断行、复杂 CSS 一致 |
| 选区精度 | ★★★★★ JS `window.getSelection()` + `Range` 可拿精确 DOM 选区；但**纯文本偏移要自己在 JS 里重算**，且必须和 Kotlin 侧 `stripTags` 规则逐字一致 |
| 图片 | ★★★★★ `file://` / `data:` / `http` 全支持 |
| CSS | ★★★★★ 完整现代 CSS |
| 包体积 | ✗ 单平台 natives `jcef-natives-windows-amd64` jar **137.6 MB**（解包后约 250 MB+）；`jcefmaven` 首次启动默认还会去 GitHub 下载 CEF bundle（受限网络高危） |
| 启动速度 | 约 1~3 s（CEF 初始化），常驻内存 150~300 MB（估算，未实测） |
| 许可证 | JCEF：BSD-3；CEF/Chromium：BSD；`jcefmaven`：以仓库 LICENSE 为准（Apache-2.0）。可商用 |
| Compose 集成 | 无官方组件：要把 JCEF 的 AWT Canvas/JPanel 塞进 Compose `SwingPanel`，焦点/层叠/**中文 IME** 问题多 |

**结论**：保真度最高，但依赖 + 137 MB 原生 + 运行时下载 + Swing 互操作/IME 风险叠加，本次不选。

### 1.2 JavaFX WebView（`org.openjfx:javafx-web`，与 17 toolchain 对齐用 `17.0.21`）

| 维度 | 情况 |
|---|---|
| 中文排版 | ★★★★ 系统字体可用；但 WebKit 内核（JavaFX 17）较旧，复杂排版/现代 CSS 会退化 |
| 选区精度 | ★★★★ `window.getSelection()` 可用；同样要自己定义「纯文本偏移」，DOM 文本节点拼接易漏空白/`<br>` |
| 图片 | ★★★★ 本地/网络支持 |
| CSS | ★★★ 无完整 flex/grid，复杂文章走样 |
| 包体积 | ✓ 实测（17.0.13 win，17.0.21 同量级）：web 32.5 MB + graphics 5.9 MB + base 0.75 MB + controls 2.56 MB ≈ **41.8 MB**（单平台） |
| 启动速度 | 约 0.5~1.5 s（FX toolkit 初始化 + WebView），内存约 100~150 MB（估算） |
| 许可证 | GPLv2 + Classpath Exception（可随闭源应用链接分发，但再分发需遵守 GPL 条款；比 BSD 麻烦） |
| Compose 集成 | `JFXPanel` 是 `JComponent` → 可进 `SwingPanel`；需 `Platform.startup`、EDT/FX 线程切换、焦点/IME 冲突 |

**结论**：体积/许可证可接受，但旧 WebKit 渲染退化 + 仍需加依赖 + JFX 嵌入风险。若做 Level A，JavaFX 是比 JCEF 轻的备选；**本次不可行（依赖不归 D 改）**。

### 1.3 JxBrowser

商业授权（按开发者/年收费），能力最好（Chromium + 官方 Swing/JavaFX 组件 + 支持），任务要求排除。**不选。**

### 1.4 KCEF（`dev.datlag:kcef`，最新 `2025.03.23`）

JCEF 的 Kotlin 封装（Apache-2.0），API 更 Kotlin 化；但底层仍是 CEF natives + JCEF，**包体积/运行时下载/原生依赖同 JCEF**。
**结论**：若走 JCEF 路线，Kotlin 项目优先 KCEF；本次同样因依赖不可改而不选。

### 1.5 纯 Compose 自写 HTML 渲染（Skia + 自己的 CSS 引擎）

没有成熟库可用：CSS 布局引擎、字体 fallback、断行、表格、图片解码全自研，不现实。**不选。**

### 1.6 关于「Level B：`BasicHTML`（`androidx.compose.ui.text` + `Html`）」

**Compose 里不存在 `BasicHTML` / `androidx.compose.ui.text.Html`。** 实测 `ui-text-desktop-1.6.11.jar` 与
`foundation-desktop-1.6.11.jar` 里都没有任何 `Html` 相关类（`jar tf | Select-String Html` 为空）。
任务书里的 Level B 前提不成立；能做的最好就是「自己解析 HTML → `AnnotatedString` 行内样式」，
也就是本次 Level C+ 里做的那部分。

### 1.7 最终选择：Level C+

选它的硬理由：
1. **0 新增依赖**：只用 `compose.desktop.currentOs + material + foundation`，`--offline` 可编译（已验证）；
2. **选区偏移可测**：正文只有一个 `Text`，`AnnotatedString.text` 与 `stripTags` 输出逐字符相同，
   所以布局偏移 = 字符偏移，可以用单测把映射钉死；
3. **中文排版够用**：Compose 文本布局走 Skia，系统 Serif/SansSerif 有 CJK fallback、自动断行；
4. **失败模式可控**：不执行 JS、不加载原生库，不会出现 CEF 启动失败/下载失败/IME 死锁。

代价（已写进「已知限制」）：不渲染图片、不支持复杂 CSS、无 contenteditable。

---

## 2. 第 2 步：实际做到哪一层

### 2.1 结论

| 层级 | 状态 | 说明 |
|---|---|---|
| Level A（JCEF / JavaFX） | ✗ 未做 | 依赖需改 `build.gradle.kts`（不归 D），另需原生 + Swing 互操作 |
| Level B（Compose 官方 HTML） | ✗ 不存在 | Compose 无 `BasicHTML`/`Html` API |
| Level C（`SelectionContainer` + `AnnotatedString`） | ◐ 做了等价物 | Compose 1.6.11 的**受控** `SelectionContainer(selection, onSelectionChange)` 是 `internal`，见下 |
| **Level C+（自绘选区 + 轻量 HTML 行内样式）** | ✓ **已交付** | 保底能力全部具备，且额外支持行内样式/双击选词/Ctrl+C |

### 2.2 为什么没用 `SelectionContainer(onSelectionChange=…)`

`build.gradle.kts` 锁定 Compose `1.6.11`。该版本 foundation 里虽然有
`SelectionContainer(modifier, selection, onSelectionChange, content)`，但 `Selection` / `AnchorInfo`
在 Kotlin 元数据里是 **internal**，外部模块直接编译失败。实测错误（真实编译输出）：

```
e: ReaderView.kt:39:51 Cannot access 'data class Selection : Any': it is internal in file.
e: ReaderView.kt:119:17 Cannot access 'fun SelectionContainer(modifier: Modifier = ..., selection: Selection?, onSelectionChange: (Selection?) -> Unit, ...)': it is internal in file.
```

因此改为**自绘选区**（任务书说「偏移要自己算」，这正好是它要求的做法）：
- 正文是单个 `Text`，`onTextLayout` 拿到 `TextLayoutResult`；
- 鼠标按下/拖动 → `getOffsetForPosition(pos)` 得到字符偏移（Compose 原生同一套算法）；
- 双击 → `getWordBoundary(offset)` 选词；
- 高亮用 `drawBehind + getPathForRange(start, end)` 直接画在文字下层，**不重建字符串**，
  所以 `AnnotatedString.text === stripTags(html)` 恒成立；
- Ctrl+C 用 `ClipboardManager` 复制选区。

> 升级建议：若 lead 把 Compose 升到 1.7.x，可把自绘选区换成官方受控 `SelectionContainer`
> （约 20 行改动，对外 API 不变），但需复核 1.7 桌面端该重载的可见性。

### 2.3 渲染能力（HtmlText 子集）

| HTML | 处理 |
|---|---|
| `p / div / br / li / h1~h6 / blockquote / pre / table / tr / td / th / hr` | 块边界 → 单个 `'\n'` |
| `b/strong i/em/u/s/code/kbd` | `SpanStyle` 粗体/斜体/下划线/删除线/等宽 |
| `a href` | 蓝色下划线 + 点击回调（`HtmlLink` 区间） |
| `h1~h6` | 相对字号 `1.6em / 1.42em / 1.28em / 1.16em / 1.08em / 1.0em` + 粗体 |
| 实体 | 常用命名实体 + `&#NNN;` / `&#xHH;` 数字实体 |
| `script/style/head/title/noscript/template` | 内容整段丢弃 |
| `img` | 不产生文本（alt 也不进，避免污染 Extract 偏移） |
| 注释 / CDATA / DOCTYPE | 丢弃 |

---

## 3. 第 3 步：对外 API（已落地，可直接接）

```kotlin
@Composable
fun ReaderView(
    html: String,
    modifier: Modifier = Modifier,
    callbacks: ReaderCallbacks,
    editable: Boolean = false,
    fontSize: TextUnit = 15.sp,
    lineHeight: TextUnit = 24.sp,
    fontFamily: FontFamily = FontFamily.Serif,
    contentPadding: PaddingValues = PaddingValues(16.dp),
    scrollable: Boolean = true
)
```

- FQN：`com.supermemo.reader.ReaderView`（JVM：`com.supermemo.reader.ReaderViewKt.ReaderView`）
- 位置参数顺序：`html, modifier, callbacks` —— C 的 `ReaderHost` 已经按这个签名切换并编译通过。
- `ReaderView` 自带 `Surface` 背景 + 内容内边距 + 竖直滚动（可用 `scrollable=false` + `contentPadding` 关掉）。
- 标题不渲染，由 C 侧照旧绘制。

回调语义：

| 回调 | 行为 |
|---|---|
| `onSelectionChanged(Selection?)` | 拖选/双击/清空都触发；无选区时 `null`；同一选区去重不重复回调 |
| `onLinkClicked(href)` | 单击落在 `<a>` 区间内触发；拖选结束后的误点击会被抑制 |
| `onBodyEdited(newBody)` | 仅 `editable=true` 且停止输入 400 ms 后触发；回写是「纯文本 → 最小 HTML」（见限制） |

**关键**：`Selection.startChar/endChar` 是 **B 模块 Extractor 的协议口径（码点）**，
`Selection.text` 是同一口径的切片，可直接：

```kotlin
engine.extract(slot, sel.startChar, sel.endChar)
engine.cloze(slot, sel.startChar, sel.endChar)
```

---

## 4. 第 4 步：纯文本偏移换算（Extract 的关键）

### 4.1 两套口径，必须桥接（重要）

| 口径 | 定义 | 单位 | 用途 |
|---|---|---|---|
| 渲染口径（D） | `HtmlDocument.text` / `stripTags(html)`：空白折叠、块级标签→`\n`、实体解码、script/style 丢弃、首尾 trim | **UTF-16 char index** | Compose 绘制、鼠标选区坐标 |
| 协议口径（B） | `Extractor.stripTags(html)`：只去 `<...>`、不折叠空白、不解码实体、`\r\n` 算 2 字符 | **Unicode 码点** | `LearningEngine.extract/cloze` 的偏移 |

任务书建议统一 UTF-16，但 B 模块已经按 Pascal `smextract.pas` 实现为「只去标签 + 码点计数」
（其 `Extractor` 里 `sliceChars/visibleLength` 全部按码点，并有 EXTEST 样本 `[21, 41)`）。
D 是下游消费者，**按 B 对**：D 内部仍用 UTF-16 渲染，但回调前经 HTML 下标桥接成码点协议偏移。

桥接路径（`OffsetBridge.kt`）：

```
渲染偏移 --HtmlDocument.htmlIndexOfChar--> HTML 下标 --Extractor.rawCharOffsetOfHtmlIndex--> 协议偏移（码点）
```

`ExtractionTextBridge` 提供：

```kotlin
class ExtractionTextBridge(html: String, document: HtmlDocument) {
    val renderedText: String        // 渲染文本（UTF-16）
    val protocolText: String        // B 口径文本（含源空白/实体）
    fun toExtractorOffset(renderedOffset: Int): Int
    fun selection(renderedStart: Int, renderedEnd: Int): Selection?
    fun renderedSlice(renderedStart: Int, renderedEnd: Int): String?
}
```

为什么不在 D 里直接 `stripTags` 成 B 口径去渲染：B 口径的文本含源缩进/换行/实体，直接排版会很难看；
而且 B 的 `Extractor.stripTags` 是 B 模块实现，D 渲染层不应依赖它的文本形态。桥接是两边都合理的折中。

### 4.2 函数清单

```kotlin
// —— 渲染口径（UTF-16，相对 stripTags 输出）——
fun stripTags(html: String): String
fun parseHtml(html: String): HtmlDocument
fun charOffsetToHtmlIndex(html: String, charOffset: Int): Int   // 渲染偏移 → HTML 下标
fun htmlIndexToCharOffset(html: String, htmlIndex: Int): Int   // HTML 下标 → 渲染偏移
fun escapeHtml(text: String): String
fun plainTextToHtml(text: String): String                      // 编辑回写用

// —— 协议口径（码点，相对 Extractor.stripTags）——
class ExtractionTextBridge { fun selection(renderedStart, renderedEnd): Selection? }
```

`HtmlDocument` 还提供 `htmlIndexOfChar` / `charIndexOfHtml` / `slice`（区间切片，渲染口径）。

### 4.3 渲染归一化规则（偏移的确定性契约）

1. `<script>/<style>/<head>/<title>/<noscript>/<template>` 内容丢弃；注释/CDATA/DOCTYPE 丢弃；
2. 块级标签边界产生**一个** `'\n'`（连续块边界去重 → 段落之间单换行，不是空行）；
3. 行内空白折叠为一个空格；行首/换行前的空格丢弃；
4. `<pre>` 内保留空白，CRLF 归一为 LF；
5. 实体解码（未识别实体原样）；
6. 首尾空白/换行 trim；
7. `<img>` 不产生文本。

### 4.4 已知口径差异（只在选区跨过时出现）

- **实体**：渲染 `&`（1 字符），协议文本里是 `&amp;`（5 字符）→ 协议切片保留实体原文（这对 HTML 存储正确）；
- **script/style/head**：渲染丢弃、B 口径算正文 → 跨过去时协议区间多出这些内容；
- **段落分隔**：渲染多一个 `\n`，协议没有 → 段落边界处协议偏移比渲染偏移小 1（已用单测固定）。
- SuperMemo 正文本体（纯文本 + `<SPAN class=extract>` 标记）只涉及第 3 类，Extract 正常。

---

## 5. 第 5 步：编辑器（可选，已做最小版）

`editable = true` 时用 `BasicTextField + TextFieldValue`：
- 选区来自 `TextFieldValue.selection`，同样经桥接回调；
- 停止输入 400 ms 后 `onBodyEdited(plainTextToHtml(text))`；
- **限制**：回写是纯文本 → `<p>/<br>`，会丢失原 HTML 的行内格式；连续空行折叠。
  如果产品要「所见即所得编辑」，必须走 Level A 的 contenteditable（JCEF/JavaFX），本层做不到。

---

## 6. 选区精度如何验证

### 6.1 单元测试（30 个，全绿）

命令（ASCII 路径隔离工程，等价依赖；原因见 7.2）：

```powershell
# 主工程编译（中文路径下可用）
& $gradle compileKotlin --no-daemon --offline     # BUILD SUCCESSFUL

# 等价工程跑测试（ASCII 路径，避免 test worker 的路径编码 bug）
& $gradle test --no-daemon --offline               # BUILD SUCCESSFUL，30 tests
```

覆盖点：
- `stripTags`：中文/段落/列表/表格/标题/引用/`pre`/实体/非法 HTML/`img`/BOM/空白归一化（12 个）；
- 偏移映射：emoji（UTF-16 2 char vs 码点 1）、实体映射、单调性、逐字符回查、区间切片夹取（6 个）；
- 行内样式与链接区间：粗/斜体嵌套、标题 level、`href` 实体解码（4 个）；
- 编码桥：段落偏移差 1、实体保留原文、非 BMP 码点、越界夹取、**`Extractor.plan` 接受桥接偏移并切出正确文本**（5 个）；
- `plainTextToHtml` 往返（3 个）。

关键断言示例（`OffsetBridgeTest`）：

```kotlin
// 渲染 "AAA first paragraph\nBBB second paragraph\nCCC third paragraph"
// 协议（无分隔符）"
val sel = bridge.selection(20, 40)!!      // 渲染坐标选中 BBB 段
assertEquals(19, sel.startChar)           // 协议偏移少 1
assertEquals(39, sel.endChar)
assertEquals("BBB second paragraph", sel.text)
assertTrue(Extractor.plan(body, sel.startChar, sel.endChar).ok)
```

另外直接在主工程真实 class 上跑 JUnit：`OK (30 tests)`（见 7.2 的环境说明）。

### 6.2 运行期手动验收（真正看「屏幕高亮 = 回调文本」）

在任意入口临时挂 `com.supermemo.reader.ReaderDemo()`：
1. 拖选一段中文 → 底部显示 Extractor 协议偏移 + 协议切片；
2. 双击词 → 选词区间；
3. 点链接 → 显示 `href`；
4. 点「自检映射」→ `runOffsetSelfCheck(html)` 逐字符把渲染偏移映射回 HTML 比对，显示 `自检 OK：…`。

### 6.3 为什么可以相信「屏幕高亮 == 回调偏移」

- 高亮路径来自 `layout.getPathForRange(range.start, range.end)`，`range` 与回调入参是**同一个对象**；
- 文本从未被 transform（`AnnotatedString.text` 与 `stripTags` 输出逐字符相同，样式只是 Span）；
- 因此不存在「看到的选区」和「回调的选区」不一致的可能；唯一不确定性是
  `getOffsetForPosition` 的字符边界吸附（与 Compose 原生选择一致，见限制）。

---

## 7. 验证状态与构建环境

### 7.1 编译

```
cd F:\Projects\逆向\kotlin
& $gradle compileKotlin --no-daemon --offline
→ BUILD SUCCESSFUL（含 reader 三个生产文件 + ReaderDemo；C 的 ui 已切换 ReaderHost 后全量通过）
```

构建过程中遇到过一次 `Not enough memory to run compilation`（多 Kotlin daemon 并发 + 机器只剩 ~2GB 空闲），
稍后重跑即成功；不是代码问题。

### 7.2 ⚠️ 主工程 `gradle test` 的环境坑（不是 D 的代码问题）

在主工程（`F:\Projects\逆向\kotlin`，**中文路径**）下执行：

```powershell
& $gradle test --tests "com.supermemo.reader.*" --no-daemon --offline
```

5 个测试类全部 `initializationError: java.lang.ClassNotFoundException: com.supermemo.reader.XxxTest`
（A/B 模块的测试类同样加载失败，因为过滤器只跑了 reader）。同样的源码 + 依赖放到 ASCII 路径
（`F:\_dcheck`，构建产物不在中文路径下）后 `gradle test` **BUILD SUCCESSFUL，30 tests 全绿**；
用 JUnitCore 直接对主工程 `build/classes/kotlin/{main,test}` 跑也是 **OK (30 tests)**。

结论：这是 Gradle test worker 在中文路径下的 classpath/编码问题（环境级），与本模块代码无关。
**建议 lead 在验收时用 ASCII 路径跑测试，或至少知道「中文路径下 gradle test 会假红」**；
修 `JAVA_TOOL_OPTIONS=-Dfile.encoding=UTF-8` 实测**不能**解决（已试）。

### 7.3 已做 / 未做

已做：
- 主工程 `compileKotlin --offline` 绿（全模块）；
- 30 个单测绿（等价 ASCII 工程 + 主工程 JUnitCore 两种方式）；
- C 已把 `ReaderHost` 切到 `ReaderView`（全量编译通过），并在**真实集合副本（EXTEST）**上端到端跑通，见 §7.4。

### 7.4 端到端实测（C 侧，2026-12-03）

C 模块（desktop-ui）用 `ReaderHost` 接 `com.supermemo.reader.ReaderView` 后，在 EXTEST 副本上实测：

| 用例 | 结果 |
|---|---|
| 拖选 → `onSelectionChanged` | 回调到 C 的 SelectionToolbar，显示「选中 45 字 … 0–45」，偏移直接喂引擎 |
| Extract | `extract ok: parent 2 -> new slot 12 (chars [1, 30), 29 chars)`；右栏跳到新元素 #12、树子节点计数 4→5 |
| 双击选词 / 链接点击 / 深色浅色主题 | 均正常，自绘选区高亮正常 |
| 字号实时调整（设置里改） | `ReaderView` 重排正常，无闪烁 |

截图：`C:\sm19probe\shots_kotlin\`（01 深色主界面 / 02 选区工具条 / 10 Extract 成功）。
C 的报告：`F:\Projects\逆向\KOTLIN_C_UI.md`。

C 的接入参数（供后续参考，全部走公开可选参数，无需改 D 代码）：

```kotlin
ReaderView(
    html = body,
    modifier = Modifier.fillMaxSize(),
    callbacks = callbacks,
    fontSize = (15.5f * readingScale).sp,
    lineHeight = 1.8 * (15.5f * readingScale).sp,
    fontFamily = settingsUiFont,
    contentPadding = PaddingValues(start = 24.dp, top = 8.dp, end = 24.dp, bottom = 24.dp)
)
```

这同时验证了 §6.3 的关键论断：**屏幕高亮与回调偏移同源**，Extract 切片（`[1, 30)`，29 字符）与用户看到的选区一致。

未做（需要 GUI 手动）：
- 真实鼠标拖选/双击/Ctrl+C 的交互体验（无 GUI 自动化；`ReaderDemo` 给了验收路径）；
- 超长文滚动时选区跨视口性能（当前高亮按路径绘制，未实测）。

---

## 8. 需要 lead 加的依赖（若要 Level A）

**当前 Level C+ 实现：0 新增依赖。** 以下仅当要升级到真 WebView：

### 8.1 首选：JavaFX WebView（比 JCEF 轻，约 42 MB/平台）

```kotlin
// build.gradle.kts（lead 改）
val javafx = "17.0.21"        // 与 jvmToolchain(17) 对齐；最新 17.x 见 Maven metadata
implementation("org.openjfx:javafx-base:$javafx:$platformClassifier")
implementation("org.openjfx:javafx-graphics:$javafx:$platformClassifier")
implementation("org.openjfx:javafx-controls:$javafx:$platformClassifier")
implementation("org.openjfx:javafx-web:$javafx:$platformClassifier")   // win / linux / mac
```

注意：classifier 必须按平台给（`win` / `linux` / `mac`）；`javafx-web` win jar 约 32.5 MB（17.0.13 实测）。
JavaFX 不在 JDK 17 里，必须加依赖；classpath 模式运行会打 "Unsupported JavaFX configuration" 警告，通常仍可用；
若要 jlink 打包需再配 modules。许可证 GPLv2+CE。

### 8.2 次选：JCEF / KCEF（保真最高，体积最大）

```kotlin
implementation("me.friwi:jcefmaven:152.0.6")
// 离线/免运行时下载：直接带平台 natives（当前最新 jcef-132.3.1 的 jar 约 137.6 MB）
implementation("me.friwi:jcef-natives-windows-amd64:jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83")
// 或 Kotlin 封装：
// implementation("dev.datlag:kcef:2025.03.23")
```

`jcefmaven` 首次启动默认从 GitHub 下载 CEF bundle（受限网络下会卡），生产建议自带 natives 或离线镜像。
许可证 BSD-3（可商用），但需注意 CEF 发行包里的 ffmpeg 等 LGPL 组件的再分发义务。

### 8.3 不选

- `JxBrowser`（商业，排除）。

### 8.4 升级 Compose（非依赖，但影响接口）

升到 Compose 1.7.x 后，可以把 `ReaderView` 的自绘选区换成官方受控 `SelectionContainer(selection, onSelectionChange)`；
对外 API 不变，`ExtractionTextBridge` 继续负责协议偏移。**不需要**升级也能正常工作。

---

## 9. 已知限制（Level C+ 的边界）

1. 不渲染图片（`<img>` 被忽略，alt 不进文本）；
2. 不支持 CSS / 表格布局 / 分栏；表格退化为逐格换行；
3. 无 contenteditable、无 JS；编辑模式是纯文本 + 最小 HTML 回写（丢行内格式、连续空行折叠）；
4. 选区是字符边界吸附（不能选半个字），无系统选区手柄/右键菜单；不支持 Shift+方向键扩展选区；
5. 拖出可视区域不会自动滚动（`scrollable=true` 时）；
6. Ctrl+C 只在 `Text` 获得焦点后生效（点击/拖选/双击都会请求焦点）；
7. `Selection.text` 是 Extractor 口径（可能含 `&amp;` / 源空白）；UI 若要好看文本可再 `stripTags(sel.text)`，
   但**喂给 extract/cloze 的必须只用偏移**；
8. 已知口径差异（实体、script/style）见 §4.4；SuperMemo 正文本体不受影响。

---

## 10. 给 C / B 的集成约定（最重要三条）

1. **C**：`ReaderView(html, modifier, callbacks, fontSize = …, lineHeight = …, fontFamily = …, contentPadding = …)`，
   参数都有默认值，按位置传 `html, modifier, callbacks` 即可；标题仍由 C 画。
2. **B**：`Selection.startChar/endChar` 直接喂 `extract/cloze`，**偏移单位是码点**、相对 `Extractor.stripTags(html)`；
   不要对 `Selection.text` 再切片/换算。
3. **两边都别改** reader 的 `stripTags` 语义；`Selection` 的换算只走 `ExtractionTextBridge`。
   若未来 B 决定改成 UTF-16，只需改 D 的桥接输出（一处），并在 `OffsetBridgeTest` 里同步断言。

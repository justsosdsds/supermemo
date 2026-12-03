# Kotlin 迁移阶段 4 · Q 模块：脚本编辑器 / 分析 / 文件浏览器 / 导入类与小工具对话框

> 范围（任务书组 15/17 剩余）：`uScriptEditor`(46h)、`uAnalysisDlg`(36h)、`uFileBrowser`(24h)、
> `uImportTXTDlg`(18h) + `uImportMailDlg`(19h)，以及 `uLayoutDlg` / `uLocalizationDlg` /
> `uTranslationDlg` / `uImgScaler` / `uImgDown` / `uChangeCompSize` / `uTileDlg` / `uAlignDlg` /
> `uCommanderDlg` / `uURLOpenDlg` / `uChoicesDlg` / `uChecksDlg` / `uInputDlg` / `uMsgDialog` 等小工具。
>
> 证据：`compileKotlin` / `compileTestKotlin` 通过；`ToolsTest` **27 项全绿**；
> 全套 `run-tests.ps1` **390 passed / 0 failed**（280 项基线未退化，其余为同期其它模块新增）；
> **19 张真实数据截图**在 `C:\sm19probe\shots_kotlin\q_*.png`。
> 所有写操作只发生在 `C:\sm19probe\kt_runs\KT_Q_*` 的 EXTEST 副本上（测试/截图），
> `C:\supermemo\systems\` 全程只读。**没有删除/修改任何 Pascal 源码**，`sm19src/` 未动。

---

## 1. 交付物

| 文件 | 行数 | 内容 |
|---|---:|---|
| `src/main/kotlin/com/supermemo/engine/ScriptEngine.kt` | 1007 | 脚本解析器 + 表达式 + 平坦指令解释器 + 命令表 + 占位符 |
| `src/main/kotlin/com/supermemo/engine/Analysis.kt` | 779 | 知识库健康分析（重复/孤儿/过时/结构）+ uAnalysisDlg 统计移植 + 文本/CSV 导出 |
| `src/main/kotlin/com/supermemo/ui/tools/ToolsUi.kt` | 339 | 共享对话框控件（卡片/节/按钮/开关/文件选择/`MiniIni` 原子读写） |
| `src/main/kotlin/com/supermemo/ui/tools/ScriptEditor.kt` | 403 | 脚本编辑器：行号 + 三色高亮（`VisualTransformation`）+ 实时预览 + 命令模板条 |
| `src/main/kotlin/com/supermemo/ui/tools/AnalysisPanel.kt` | 350 | 分类列表 + 点击跳转回调 + 导出报告/CSV + 直方图 |
| `src/main/kotlin/com/supermemo/ui/tools/FileBrowser.kt` | 460 | 文件浏览器模型（列目录/盘符/过滤/隐藏/预览/搜索）+ 对话框 |
| `src/main/kotlin/com/supermemo/ui/tools/ImportTools.kt` | 603 | 文本导入（编码/分隔符/标题来源，Q:/A:、MCT）+ 对话框 + 事务写入 |
| `src/main/kotlin/com/supermemo/ui/tools/MailImport.kt` | 670 | `.eml` RFC822/MIME 解析（multipart/base64/QP/RFC2047）+ 元素建入 + 归档 + 对话框 |
| `src/main/kotlin/com/supermemo/ui/tools/LayoutDlg.kt` | 315 | `collection.ini [Layouts]` 布局预设读写 + 对话框 |
| `src/main/kotlin/com/supermemo/ui/tools/GeometryTools.kt` | 515 | 对齐 / 平铺 / 改组件尺寸（纯几何 + 走 `ComponentEditor` 两阶段提交） |
| `src/main/kotlin/com/supermemo/ui/tools/ImageTools.kt` | 538 | 图片缩放/裁剪（ImageIO）+ 图片下载/本地化 + 对话框 |
| `src/main/kotlin/com/supermemo/ui/tools/LocalizationDlg.kt` | 327 | 本地化 TSV 表 + 翻译窗口 |
| `src/main/kotlin/com/supermemo/ui/tools/SimpleDialogs.kt` | 676 | Choices / Checks / Input / Info(uMsgDialog) / URLOpen / Commander |
| `src/main/kotlin/com/supermemo/ui/tools/ToolsShotMain.kt` | 416 | 截图/演示入口（独立 `main`，`ImageComposeScene` 离屏渲染，不参与主程序） |
| `src/test/kotlin/com/supermemo/engine/ToolsTest.kt` | 679 | 27 项单测 |
| `run-tests.ps1` | +1 行 | 数组末尾追加 `'com.supermemo.engine.ToolsTest'`（只加一行） |

对既有文件**只改了 `run-tests.ps1` 一行**；`core/**`、`data/**`、其它 `engine/**`、其它 `ui/**`、
`reader/**`、`src/main/kotlin/com/supermemo/tools/**`、`build.gradle.kts` 全部未动。
（说明：`src/main/kotlin/com/supermemo/tools/` 是端到端验证程序；本模块是 `ui/tools/`。）

---

## 2. 函数级映射

| Pascal 单元 | 处理器 | 本实现 | 状态 |
|---|---:|---|---|
| `uScriptEditor` | 46h | `ScriptEngine` + `ScriptEditorPanel/Dialog` | 命令表/编辑/高亮/预览**完成**；脚本**执行**是本工程自造模型（见 §3） |
| `uAnalysisDlg` | 36h | `Analysis` + `AnalysisPanel/Dialog` | 任务书的健康检查 = **新增**；学习统计直方图/曲线/CSV = **移植**（见 §4） |
| `uFileBrowser` | 24h | `FileBrowserModel` + `FileBrowserDialog` | 目录/盘符/过滤/隐藏/预览/搜索**完成**；媒体播放未做 |
| `uImportTXTDlg` | 18h | `TextImport` + `TextImportEngine` + `TextImportDialog` | 解析/编码/分隔符/标题来源/事务写入**完成**；模板单选=降级 |
| `uImportMailDlg` | 19h | `EmlParser` + `MailImport` + `MailImportDialog` | `.eml/.txt` **完成**；`.msg` **明确拒绝**；IMAP/POP3 不做 |
| `uLayoutDlg` | 15h | `LayoutStore` + `LayoutDialog` | `collection.ini [Layouts]` 读/写/Default/删除/UseEsc **完成** |
| `uLocalizationDlg` | 12h | `LocalizationTable` + `LocalizationDialog` | TSV 读/写/导入/导出/删除 **完成**；原文采集方式降级 |
| `uTranslationDlg` | 10h | `TranslationDialog` | 对照编辑/复制**完成**；译文不落盘（原版也没解出存储族） |
| `uImgScaler` | 12h | `ImageSizeEngine` + `ImageScalerDialog` | 裁剪%/缩放%/质量/另存/覆盖**完成**；文件定位改为手选（§8） |
| `uImgDown` | 14h | `ImageDownModel` + `ImageDownDialog` | 抽 `<img src>`/插入本地/下载/复制**完成**；Image 注册表登记未做 |
| `uChangeCompSize` | 10h | `CompSizeEngine` + `ChangeCompSizeDialog` | 按类型改 X/Y/W/H（留空=不改），两阶段提交 |
| `uTileDlg` | 10h | `TileEngine` + `TileDialog` | R×C 平铺，格子 = `10000 div C × 10000 div R` |
| `uAlignDlg` | 12h | `AlignEngine` + `AlignDialog` | 左/中/右、等距、整组居中、上/中/下 |
| `uCommanderDlg` | 14h | `CommanderModel` + `CommanderDialog` | 历史/命名命令 INI 持久化 + 执行回调 |
| `uURLOpenDlg` | 8h | `UrlLinkModel` + `UrlOpenDialog` | 正文 `<a href>` + `urls.txt`；只开合法 http/https/ftp/mailto |
| `uChoicesDlg` | 7h | `ChoicesDialog` | 单选 + 至少一项校验 + Copy |
| `uChecksDlg` | 7h | `ChecksDialog` | 多选 + 全选/反选/清空 |
| `uInputDlg` | 5h | `InputDialog` + `InputHistory` | 空文本拒绝；`[TInputDlg] Text` 持久化 |
| `uMsgDialog`（任务书写的 `uInfoDialog`） | 4h | `InfoDialog` | 图标/按钮/Copy/打开消息内 URL；`uInfoDialog.pas` 在 sm19src 里不存在 |
| `uRotateForm` | 25h | — | **DROPPED**（见 §9） |

---

## 3. 脚本编辑器（`uScriptEditor`）

### 3.1 逆向依据（先说清楚）

`sm19src/units/uScriptEditor.pas` 头注释与 F1 帮助明确写了两件事，本模块严格照做：

1. **原版不执行脚本**：“scripts are edited and stored, but **NOT executed** (no script interpreter)”。
   所以没有「原版执行语义」可抄 —— `ScriptEngine` 的执行模型是**本工程自造**的，报告里不冒充移植。
2. **原版没有变量/循环/条件语法**。它只有「一行一个命令 + `;` 注释」，
   控制流只有 `Label` / `Goto`。它的命令集来自右键菜单 `InsertCommand` / `CommandNoArg`
   的实参（`.lfm` 的 Hint 给出语义），逐条抄录如下（**32 个命令 + `;` 注释 = 33 项**）：

```
Element Goto Label Message Mailto URL Dismiss Learn Frame Play Start Stop UPlay
Wait WaitFrame Display Font Hide Move Show TextOut Toggle Translate Level Mode
Status Tips DragMatchM DragMatchS DragTextMode HitTest WaitGrade ;
```

命令的参数模板也照抄原版（`Element 1`、`Move 1 0 0 100 100`、`Mode full access` …）。

### 3.2 支持 / 不支持（诚实清单）

**支持（有原版依据）**

* 32 个命令的解析 + 参数模板 + `;` 注释 + `Label`/`Goto` 跳转；
* 无参命令带参数、未知命令 → **解析期明确报错**（不是静默忽略）。

**支持（EXT：本工程扩展，原版没有这条语法）**

* `Set $变量 = 表达式`；表达式：`+ - * /`、`= <> < <= > >=`、`And Or Not`、`true/false`、字符串（引号）；
* `If <cond>` / `Else` / `EndIf`；
* `While <cond>` / `EndWhile`；
* `For $i = a To b` / `Next`（含 `EndFor` 别名）；
* 占位符：`%Title% %Body% %BodyText% %Question% %Answer% %Source% %Date% %Slot% %Type%`
  `%Reps% %Interval% %AF% %Forgetting% %Priority% %Today%`（键名大小写不敏感）。

**不支持（明确说明，不假装）**

* 原版 32 个命令里的**运行时动作**（`Play`/`Wait`/`Move`/`Display`/`Learn`/`Dismiss`…）：
  本工程没有原版的组件/媒体运行时，这些命令**只记录进 trace**，标 `executed=false`，
  预览面板单独列出「动作（未执行）」；
* Pascal 片段（`begin/end`、`writeln`）、函数调用、数组、`#include` → 解析期报错
  （例：`Frobnicate` → 「不支持的命令」；`begin` → 「不支持的命令 'begin'」；
  表达式里 `Sin(x)` → 「未知标识符」并提示变量要写 `$名字`）；
* 表达式变量未赋值 / `%未知占位符%` → 不猜，原样保留并给警告。

### 3.3 执行模型

* `parse(text)` → `ParsedScript(statements, errors, warnings, lineCount)`；语法错时**不执行**。
* 执行前把 AST 编译成**平坦指令**（`Cmd/SetVar/LabelDef/Goto/JumpIf/Jump`），
  `If/While/For` 编译成条件跳转；`Goto` 直接查标签表。
* 保护：`maxSteps`（默认 200,000，死循环报「超出最大步数」）、`maxOutputs`（默认 2,000）。
* 纯数据命令产出文本：`Message`、`TextOut`（`TextOut 1 文本` 显示为「组件 1：文本」）。
* 结果 `ScriptResult`：`outputs / trace / variables / errors / warnings / steps / stoppedReason`，
  `previewText()` 直接给预览面板用。

### 3.4 编辑器 UI

* `BasicTextField` + **行号列**（等宽、同一 `lineHeight` 对齐）；
* **三色语法高亮**（`VisualTransformation`，只加 SpanStyle、不改字符，`OffsetMapping.Identity`）：
  注释=灰斜体 / 字符串=绿 / 关键字=蓝粗 / 命令=紫 / 占位符=青 / 数字=橙；
* 右侧**实时预览**：文本或元素上下文变了就重跑 `ScriptEngine.execute`，显示输出、变量、错误、
  未执行动作；可「复制结果」；
* 上方命令模板条 = 原版右键菜单的 33 项，点击在光标处插入模板；
* 「保存」交给调用方回调（本工程暂不写 `registry\Script.*`，界面上明确写「由调用方保存」）；
* 「帮助」面板内嵌 `ScriptEngine.syntaxHelp`（支持/不支持都写在里面）。

> 实测坑：Material `AlertDialog` 在 Compose Desktop 上默认把内容宽度钳到 ~560dp，
> 900dp 的编辑器会被挤坏。所有本模块对话框都加了
> `properties = DialogProperties(usePlatformDefaultWidth = false)` 才拿到正常宽度
> （见截图 `q_script.png`）。

---

## 4. 分析（`uAnalysisDlg`）

### 4.1 先纠正一个前提（诚实原则）

原版 `uAnalysisDlg.pas` **不是**「知识库健康分析」。它是**学习统计图表**窗口：
`AnaAFHist / AnaIvalHist / AnaRepHist / AnaStabCurve / AnaRecallCurve`，加上 3D 曲面、
稳定化曲线、保留率矩阵、时间序列、CSV 导出（`AnaExportCsv`）。

任务书要求的「重复内容 / 孤儿 / 过时 / 结构」检查，在原版里**没有对应窗体** ——
本模块把它作为**新增功能**实现（不冒充移植）；同时把原版里**能确定**的统计口径原样移植。

### 4.2 健康检查（新增）

| 类别 | 判据 |
|---|---|
| 重复内容 | 活 Topic/Item 的正文归一化（去 HTML 标签/实体、压缩空白、小写）后：① **完全一致**且 ≥ 40 字；② 前 160 字相同且「公共前缀 / 较长长度 ≥ 0.85」算**高度相似**（桶大小 > 200 跳过，防 O(n²) 爆炸）。只查 Topic/Item，Task/Concept 不参与 |
| 孤儿元素 | 活元素、未退役、**不在 priority.sub**，并且**从 contents 根走不到**（行不存在 / 死行 / 父链断开）。根 = 第一个 `parent=0` 的活行 |
| 过时 Topic | 活 Topic、未退役、`最后重复` 距今天 > N 天（默认 365，界面可调）；用集合日号算，不依赖系统时区 |
| 结构问题 | contents **父链成环**（ERROR）、**子链成环/过长**（ERROR）、**children(+25) 不符**、**子孙(+21) 不符**、**死行仍有子元素**、**多个根**、**历史行号越界**（+40 > RepetitionHistory 行数）、**队列含非活元素 / 活元素不在队列** |

`Issue(kind, severity, title, detail, slots)`；`jumpSlot` 给 UI 点击跳转。
`Report.toText()` / `toCsv()` / `exportText` / `exportCsv` 都实现（原子写、UTF-8）。

### 4.3 统计移植（有原版依据）

* AF 直方图：`AF × 5` → 30 桶（`AnaAFHist`）；
* 间隔直方图：0..20 天 21 桶（`AnaIvalHist`）；
* 重复次数直方图：21 桶（`AnaBuildHist` / `AnaRepHist`）；
* 回忆曲线：`R(t) = exp(-2.5t)`，21 点（`AnaRecallCurve`）；
* CSV 分节（`[health] [duplicates] [repetition_histogram] [af_histogram] [interval_histogram] [recall_curve]`），
  命名与 `AnaExportCsv` 对齐；
* retention 取 `stats/retention.dat` 最后一天（×10000 → 百分比）。

**未移植**：3D 曲面、稳定化曲线、`StabilityIncrease`（依赖原版 `sm20alg` 的模型，没解出来就不画）。
界面上明确写「3D 曲面与稳定化曲线需要原版 sm20alg 的模型，本工程不伪造」。

### 4.4 在 EXTEST 副本上的实测（`q_analysis.png`）

* 活元素 11：Topic 7 / Item 3 / Task 0 / Concept 1；退役 0；未排程 1；
* 平均间隔 2.5 天；burden = 6.333（= 6333/1000，与 `Statistics` 侧 EXTEST 的 6333 一致）；保留率 90%；
* 重复 2 组：**槽位 2,5**（60 字完全一致）与 **槽位 4,8**（59 字完全一致）；
* 孤儿 0 / 过时 0（阈值 60 天）/ 结构问题 0。

### 4.5 UI

分类 chips（全部/重复/孤儿/过时/结构）+ 统计卡 + 问题列表（点击调 `onJump(slot)`）+
「重新分析」「导出报告」「导出 CSV」（真弹保存框、真写文件）+ 直方图/曲线。

---

## 5. 文件浏览器（`uFileBrowser`）

`FileBrowserModel`（纯函数、可测）：

* `drives()`：`File.listRoots()`；
* `parseFilter("*.txt;*.htm")` → 扩展名表；`matchesFilter`；
* `list(dir, filter, showHidden)` → 目录在前、文件在后，均按名字排序；
* `kindOf`：TEXT / HTML / IMAGE / BINARY / EMPTY（按扩展名）；
* `preview`：文本按 UTF-8→GB18030 自动解码（前 512KB，显示前 2 万字）；图片用 `ImageIO`
  读宽高；二进制显示前 32 字节十六进制；
* `search(root, query, maxDepth=6, limit=500)`；
* `humanSize` / `parentOf` / `crumbs`。

`FileBrowserDialog`：盘符 chips、路径栏、上一层/刷新、过滤器、搜索、隐藏开关、
目录/文件列表、预览面板、文件名输入、打开/选择目录/保存三种模式。
**未做**：媒体播放（原版走 MCI）、View/Edit 调外部程序（不同机器不可控）—— 不放这些假按钮。

---

## 6. 导入类

### 6.1 文本（`uImportTXTDlg`）

* 逐条对照 `ParseRecords`：
  * 记录间用**空行**分隔（另加 `---` / `###` 两种可选分隔符）；
  * `Q:` / `QUESTION:` / `A:` / `ANSWER:` 前缀（大小写不敏感）；
  * `+` / `-` 开头是 MCT 选项，原样进答案；
  * 没有前缀 → 第一条非空行是问题，其余是答案；
  * 「必须是合法 UTF-8」：自己实现的 `isValidUtf8`（拒绝过长编码/代理区），对应原版 `IsValidUtf8`。
* 比现有 `ui/import/ImportDialog.kt` 多的选项：**编码选择**（AUTO/UTF-8/GBK/ISO-8859-1）、
  **记录分隔符**、**标题来源**（Q 行 / 首行 / 文件名）、建成 Topic 或 Item。
* 写盘：`TextImportEngine.apply` 用**一个 `CollectionWriter.transaction`** 建全部元素，
  任一失败整批回滚；`putRepetitions(slot, 1)`；提交后补写 `elements/<slot>.HTM`。
* **降级**：原版的两组「模板单选」写 `[ImportTXT] QATemplate/MCTTemplate` 并在 OK 时应用
  模板注册表；当前 `TxScope` 无模板写接口，所以**不做**模板下拉，也不假装应用（见 §8）。

### 6.2 邮件（`uImportMailDlg`）

* 扫描目录里的 `.eml` / `.txt` / `.msg`（原版同款扩展名）；
* **`.eml` / `.txt` 真解析**：
  * 头字段折行续行（行首空格/Tab）、多值、大小写不敏感；
  * RFC2047 编码字（`=?UTF-8?B?…?=` / `Q?`），相邻编码字之间的空白按标准丢弃；
  * MIME：`multipart/*`（按 boundary 拆，优先 `text/plain`，回退 `text/html`→去标签）、
    `base64`、`quoted-printable`（含软换行与 `_`→空格）、`charset`（JVM 支持的名字）；
  * 正文 = 空行之后；`<html` 走去标签；
  * Subject 为空 → 文件名。
* **`.msg` 明确拒绝**：Outlook `.msg` 是 OLE2 复合文档（magic `D0 CF 11 E0 A1 B1 1A E1`），
  原版只是当文本硬读（必然乱码）。本工程检测 magic → 报
  「请用 Outlook 另存为 .eml」。截图 `q_mail.png` 里那条 `outlook_binary.msg` 就是这样标的。
* 建元素：标题 = Subject；正文 = `<P><B>Subject:</B>…<BR><B>From:</B>…<BR><B>To:</B>…<BR><B>Date:</B>…</P>`
  + 正文段落；成功后把文件移进 archive（同名加时间戳，不覆盖），inbox 真的会清空。
* **不做**：IMAP/POP3（原版也没有邮件客户端）、元素 reference 字段（Author/Date）。
* 额外健壮性：对「头部直接放 UTF-8 字节、却没做 RFC2047」的脏 `.eml` 做了启发式修复
  （latin1 回字节 → 严格 UTF-8/GB18030 试解），失败则原样返回；报告里记为启发式而非规范。

---

## 7. 小工具

| 工具 | 真做了什么 | 不做什么 |
|---|---|---|
| 布局 `LayoutDialog` | 读/写 `collection.ini [Layouts]`（`Default` 是布局名；值 `L,T,W,H`）；Apply/Default/删除/UseEsc；其它节原样保留；`MiniIni` 原子写（.tmp→rename，保留 .bak） | 不猜「当前窗口几何」；由调用方回调提供 |
| 对齐 `AlignDialog` | 水平：左/居中/右/等距/整组居中；垂直：顶/居中/底/等距/整组居中；0..10000 坐标；写盘走 `ComponentEditor.setComponentGeometry` 两阶段提交 | — |
| 平铺 `TileDialog` | R×C，格子 `10000 div C × 10000 div R`（与 `uTileDlg` 一致）；默认 `ceil(√n)`；行列校验 | — |
| 改尺寸 `ChangeCompSizeDialog` | 按组件类型改 X/Y/W/H，留空=不改（原版 "No change"） | — |
| 图片缩放 `ImageScalerDialog` | 四条裁剪边百分比 + Scale + Quality；`Graphics2D` 双三次重采样；PNG/JPG/BMP 保存；JPEG 质量用 ImageWriter；可另存或覆盖 | 元素图片文件定位改为手选（见 §8） |
| 图片下载 `ImageDownDialog` | 从正文抽 `<img src>`、插入本地图片、URL 下载（`java.net.URL`，带超时与 UA）、本地文件复制进 `elements/`；失败逐条报错 | 不登记 Image 注册表（无 AddMedia 的 Kotlin 接口）；不假装下载成功 |
| 本地化 `LocalizationDialog` | 读/写 `localization.txt`（`原文<TAB>译文`）；Import/Export/Delete；过滤；OK 才落盘 | 原文不是从运行时窗体反射采集（见 §8） |
| 翻译 `TranslationDialog` | 原文/译文对照、可编辑、复制；「原文→译文」 | 译文**不落盘**（与原版一致：存储族未解出） |
| Commander `CommanderDialog` | 命令历史（40 条，去重置顶）+ 命名命令（增/删/重命名/上移/下移）；持久化 `[Commander] History/Custom`；执行交给 `onExecute` 回调 | 不内置命令实现（由主程序注入） |
| URL `UrlOpenDialog` | 正文 `<a href>` + `urls.txt`；合法 http/https/ftp/mailto 才 `Desktop.browse`；逐条报错 | 不重建 IE 实例/网页正文导入 |
| Choices / Checks / Input / Info | 单选校验、多选全选/反选、空文本拒绝+INI 持久化、消息框 Copy/Open URL | 无 |

---

## 8. 降级清单（做了什么 / 缺什么 / 为什么）

1. **脚本执行语义**：原版不执行，本工程自造。支持纯数据命令，媒体/UI 命令只记录不执行。
   —— 不编原版不存在的语义。
2. **`registry\Script.*` 写入**：编辑器保存交给调用方；当前 `TxScope`/`RegistryAdmin` 有
   `addMember/updateMemberText`，但没有「Script 族」的约定常量；本模块不硬编码一套可能不对的族名。
3. **文本导入的模板**：原版 `[ImportTXT] QATemplate/MCTTemplate` + 应用模板；当前没有模板注册表写接口，
   界面不放模板下拉，报告中标注「未应用模板」。
4. **文件浏览器的媒体播放 / 外部程序编辑**：没有 MCI 等价物；`Desktop.open` 行为因机器而异，
   不做假按钮。
5. **图片文件定位**：原版 `smimage.ImgFindTarget`（组件→Image 成员→`elements/<fileSlot>.<ext>`）
   这段注册表链路未移植；本模块让用户直接选图片文件，不猜。
6. **Image 注册表登记**：`smmedia.AddMedia(mkImage)` 无 Kotlin 对应物；`localize` 只复制文件，
   结果里明确写「未登记到 Image 注册表」。
7. **本地化原文采集**：原版遍历 `Screen.Forms` 的 Caption；Compose 没有等价的运行时反射通道。
   本模块用「本工程真实用到的界面标签清单」（54 条）+ Import TSV 灌任意原文。
8. **翻译持久化**：原版也没解出存储族，原版自己也不落盘；本模块保持同样边界。
9. **分析 3D 曲面 / 稳定化曲线**：依赖 `sm20alg` 模型，未移植；面板里明说。
10. **邮件**：`.msg` 不支持；IMAP/POP3 不做；元素 reference 字段不写（信息在正文头部块里）。

---

## 9. DROPPED 清单（逐条理由；Pascal 侧一行未删）

| 单元 | 估时 | 理由 |
|---|---:|---|
| `uSleepForm` + `uSleepGraph` | 96h + 10h | **睡眠优化（SleepChart）**：任务书未要求，且原版这 76 个处理器在本复刻里是存根（`compat` 桩）；没有可验证的真数据格式，做出来只能是假界面。不属于学习功能。 |
| `uRegistrationForm` | 10h | 原版**注册向导**（序列号/购买）；与本工程无关，且会引入外部注册服务依赖。 |
| `uPleaseDlg` | 7h | 原版「请捐赠 / 请注册」的**催办对话框**；与本工程无关。 |
| `uContributions` | 10h | 原版**用户贡献内容**（上传材料）流程；无服务端、无数据格式，不做。 |
| `uQuestions` | 15h | 原版**问卷/反馈**窗体；与本工程无关。 |
| `uFAQDlg` | 10h | 原版**FAQ/帮助浏览器**（链接到原版网站）；本工程无对应站点。 |
| `uRotateForm` | 25h | **3D 曲面可视化**（学习数据的三维旋转曲面），不是学习功能；且依赖原版 3D 管线，本工程不伪造。 |

> 以上都**没有删除 Pascal 文件**；只是本阶段不移植。

---

## 10. 测试（`ToolsTest` 27 项，全绿）

| # | 用例 | 断言要点 |
|---:|---|---|
| 1 | `scriptVariablesSubstitute` | `Set $who = "World"` → `Message Hello $who` 输出 `Hello World`；变量表 `who=World` |
| 2 | `scriptIfElseBranches` | `If $n > 1` 走 then / else 两条分支 |
| 3 | `scriptWhileAndForLoops` | While 3 次输出；For 1..3 生成 3 条 TextOut |
| 4 | `scriptPlaceholdersExpandFromElement` | `%Title%/%Source%/%Slot%/%BodyText%` 从 `ElementView` 展开；未知占位符原样保留 + 警告 |
| 5 | `scriptUnsupportedSyntaxIsReported` | 未知命令 / 无参命令带参 / 缺 EndIf / Pascal 片段 全部报错；语法错时 `execute` 不产出 |
| 6 | `scriptGotoLabelWorks` | `Label`+`Goto` 循环两次输出 1、2 |
| 7 | `scriptStepLimitStopsEndlessLoop` | 无限 `Goto` 在 500 步上限被停，`ok=false` |
| 8 | `scriptCommandTableMatchesOriginalEditor` | 命令表 33 项，32 个原版命令名逐项存在 |
| 9 | `analysisFindsTwoIdenticalBodies` | 人为造 2 个相同正文（60 字）→ exact 组 `[2,3]` |
| 10 | `analysisFindsOrphanElement` | 槽位 9 不在 contents 且不在队列 → 恰好 1 条 ORPHAN |
| 11 | `analysisFindsContentsCycle` | `2 ↔ 3` 父链环 → STRUCTURE ERROR |
| 12 | `analysisFindsCountMismatchAndHistoryOverflow` | `+25`/`+21` 不符、`+40` 越界都能报 |
| 13 | `analysisFindsStaleTopics` | 阈值 60 天只报 210 天前那个 Topic |
| 14 | `analysisExportsTextAndCsv` | 文本/CSV 真写盘，节名存在 |
| 15 | `analysisRunsOnRealCollectionCopy` | EXTEST 副本上跑通，活元素 > 0 |
| 16 | `transactionRollsBackWhenBlockThrows` | 事务内抛异常 → 全部文件 SHA-256 快照一致、无 .tmp/.bak |
| 17 | `emlParsesHeadersAndBody` | From/To/Date/Subject + quoted-printable 正文 |
| 18 | `emlDecodesRfc2047AndMultipart` | `=?UTF-8?B?5L2g5aW9?=` → 你好；Q 编码 André；multipart 取 text/plain |
| 19 | `emlRejectsOutlookMsg` | OLE2 magic → 拒绝并提示 `.msg`/OLE2 |
| 20 | `mailImportCreatesElementWithSubjectAsTitle` | `.eml` 导入 → 元素标题=Subject、正文含 body；文件移进 archive；`.msg` 导入失败 |
| 21 | `textImportParsesQaRecordsAndUtf8` | Q/A 前缀 2 条记录；UTF-8 校验（过长/代理/截断拒绝） |
| 22 | `textImportWritesElementsInOneTransaction` | 预览 2 条；事务建 2 个元素，标题/正文正确 |
| 23 | `layoutStoreReadsWritesCollectionIni` | 读 `[Layouts]`；新增/删除/Default；其它节保留；非法几何返回 null |
| 24 | `alignEngineAlignsAndSpaces` | 左/右/顶/整组居中/水平等距的具体坐标 |
| 25 | `tileAndCompSizeEnginesComputeGeometry` | 2×2 → 4 个 5000×5000；按类型改 X/W |
| 26 | `imageSizeEngineCropsScalesAndSaves` | 200×100 裁 10..90%/50% → 80×50；PNG 回读尺寸一致；非法裁剪报错 |
| 27 | `imageDownModelExtractsImgSources` | 抽 `<img src>`（按 URL 去重）、本地/远程判定、文件名清洗 |

运行：`powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1`
→ **TOTAL: 390 passed / 0 failed**（`ToolsTest` 27 项）。

---

## 11. 截图（19 张，`C:\sm19probe\shots_kotlin\`）

用 `ToolsShotMain` 的 `ImageComposeScene` **离屏渲染**（1500×1000，真实 EXTEST 副本数据），
所以不受其它进程窗口遮挡；脚本里没有 `Robot`/窗口依赖。

| 截图 | 内容 |
|---|---|
| `q_script.png` | 脚本编辑器：三色高亮、行号、33 个命令模板、实时预览（变量 `$n=4 $i=3`、6 条输出） |
| `q_analysis.png` | 健康分析：EXTEST 11 活元素、2 组重复（2/5、4/8）、AF/间隔/次数直方图、回忆曲线 |
| `q_file.png` | 文件浏览器：真实目录树、盘符、过滤 `*.txt;*.htm`、预览 |
| `q_text.png` | 文本导入：编码/分隔符/标题来源/父槽位/预览 |
| `q_mail.png` | 邮件导入：真实 `.eml` 解析出 Subject=「Kotlin 迁移阶段 4 · Q 模块」；`.msg` 标不支持 |
| `q_layout.png` | `[Layouts]` 预设列表 + 当前几何 + Apply/Default/删除/UseEsc |
| `q_align.png` | 元素 #4 的 2 个 HTML 组件对齐预览（真实几何 100,57,9701,7848 …） |
| `q_tile.png` | R×C 平铺预览 |
| `q_compsize.png` | 按组件类型改尺寸 |
| `q_image.png` | 图片缩放：480×300 样例图、裁剪/缩放/质量 |
| `q_imgdown.png` | 图片下载：正文 `<img>` 列表 + 本地/远程标记 |
| `q_localization.png` | 本地化 TSV 表（原文/译文） |
| `q_translation.png` | 原文/译文对照 |
| `q_commander.png` | 命令历史/命名命令 |
| `q_url.png` | 正文链接列表 |
| `q_choices.png` / `q_checks.png` / `q_input.png` / `q_info.png` | 四个通用小对话框 |

复现：
```
java -cp <runtimeCp> com.supermemo.ui.tools.ToolsShotMainKt --page=<page> --offscreen
```
说明：`q_layout.png` 里两条布局（Contents / Study）是**只在 probe 副本**的 `collection.ini`
里种下的演示数据（EXTEST 原集合的 `[Layouts]` 只有 `Default=Contents`，没有对应几何）；
其余截图的数据全部来自 EXTEST 副本本身。
（`<runtimeCp>` = `build/classes/kotlin/main` + `C:\sm19probe\j_runtime_cp.txt` 去掉旧 build 前缀的 jar 列表。）

---

## 12. 已知风险 / 后续建议

1. **并发构建**：本阶段有多个 agent 同时改同一 `build/`，`compileKotlin`/`compileTestKotlin`
   会出现瞬时失败（互相覆盖 classes）。最终状态已 `BUILD SUCCESSFUL` 且 390/0 全绿；
   集成时建议串行跑一次 `compileTestKotlin` + `run-tests.ps1` 复核。
2. **脚本引擎是自造模型**：如果要与未来逆向出的真实 SM 脚本语义对齐，`ScriptEngine` 的
   `commands` 表与解释器是唯一改动点；扩展语法（Set/If/While/For、占位符）已和命令解析分层。
3. **分析归一化**：只做「去标签+小写+压缩空白」；同义改写、翻译重复检测不了（报告里如实写）。
4. **文件浏览器**：Windows 盘符枚举用 `File.listRoots()`；网络盘/无权限目录会走 `error` 分支，不崩。
5. **图片工具**：只支持 ImageIO 能读的格式；`.webp` 写不了，保存时只给 png/jpg/bmp。
6. **邮件**：启发式修复「裸 UTF-8 头」可能把个别 latin1 误判为 UTF-8；RFC2047 是规范路径。
7. **UI 宽度**：所有本模块对话框都显式 `usePlatformDefaultWidth=false`；若未来换 Material3，
   需要换 `properties` 或用自绘 `Dialog` 容器。

---

## 13. 与原版不一致 / 字节级差异（汇总）

* 脚本：原版不执行；`ScriptEngine` 的执行模型与扩展语法是**本工程新增**（报告 §3）。
* 分析：任务书要求的健康检查是**新增**；统计直方图是移植；3D/稳定化曲线未移植。
* `uLayoutDlg`：任务书描述成「组件布局（对齐/分布）」，但原版实际是**窗口几何布局预设**
  （`collection.ini [Layouts]`）。本模块按原版实现；组件对齐在 `uAlignDlg`（已做）。
* `uInfoDialog`：`sm19src/units/` 里没有这个单元；最接近的是 `uMsgDialog`（自绘消息框），
  本模块的 `InfoDialog` 按它的行为实现。
* 文本导入：正文用 `<P>` 段落（与 `Importer` 的既有约定一致），与原版「纯文本进 Text 池、
  `elements/<slot>.HTM` 才是 `<P>` 化」字节不同但行为等价（H 模块已记录同类差异）。
* 邮件：不写元素 reference 字段；`.msg` 不支持。
* 图片/布局/本地化/Commander 的落盘都走「.tmp→rename」原子替换（或引擎的两阶段提交），
  失败不会写坏原文件。

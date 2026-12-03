# Kotlin 迁移阶段 2 · H 模块报告（导入导出 + 备份恢复）

> 增量报告（v1，2026-12-03）。只覆盖 H 模块；其它模块的进度见 lead 的集成报告。
> 代码位置：`F:\Projects\逆向\kotlin\`。测试与截图都在 `C:\sm19probe\` 下，**没有**在仓库里产生测试素材。

---

## 0. 状态摘要

| 项目 | 结果 |
|---|---|
| `compileKotlin`（真实项目，全量） | ✅ BUILD SUCCESSFUL（含并发期间其它模块的改动） |
| `compileTestKotlin` | ✅ BUILD SUCCESSFUL |
| `run-tests.ps1` 全量 | ✅ **229 passed / 0 failed**（H 新增 `ImportTest` 14 条） |
| `ImportTest` 单独 | ✅ 14 / 14 |
| EXTEST 上的 `verify()` | ✅ 无问题（contents 的死行 12/13 按原版口径容忍） |
| 界面 | 三个对话框 + 独立 demo 入口，三张真实截图已落盘 |
| 写 `C:\supermemo\systems\` | ❌ 从未写过（只读 EXTEST） |

交付物：

| 文件 | 行数 | 说明 |
|---|---:|---|
| `src/main/kotlin/com/supermemo/engine/Importer.kt` | 974 | `ImportExport` 实现 + 纯函数文本层 `ImportText` |
| `src/main/kotlin/com/supermemo/engine/Exporter.kt` | 310 | HTML / 纯文本 / XML（元素树）导出 |
| `src/main/kotlin/com/supermemo/engine/BackupService.kt` | 514 | `BackupService` 实现（backup / listBackups / restore / verify） |
| `src/main/kotlin/com/supermemo/ui/import/ImportUi.kt` | 250 | 三个对话框共用控件 + Swing 选择器 |
| `src/main/kotlin/com/supermemo/ui/import/ImportDialog.kt` | 400 | 导入（类型/来源/父元素/选项 → **预览** → 执行） |
| `src/main/kotlin/com/supermemo/ui/import/ExportDialog.kt` | 294 | 导出（范围/格式/目录 → 执行） |
| `src/main/kotlin/com/supermemo/ui/import/BackupDialog.kt` | 393 | 备份列表 / 新建 / **二次确认恢复** / 完整性检查 |
| `src/main/kotlin/com/supermemo/ui/import/ImportExportDemo.kt` | 154 | 独立 demo `main()`（截图与集成预览用） |
| `src/test/kotlin/com/supermemo/engine/ImportTest.kt` | 537 | 14 条端到端测试 |
| `run-tests.ps1` | +1 行 | `$tests` 追加 `com.supermemo.engine.ImportTest`（未覆盖别人的行） |

---

## 1. 契约实现对照（`core/Contracts2.kt`）

| 契约 | 实现 | 备注 |
|---|---|---|
| `ImportExport.importItems(req)` | `Importer`（`class Importer(writer: CollectionWriter)`） | 整批一个 `writer.transaction { }` |
| `ImportExport.exportItems(req)` | `Importer` 委托 `Exporter`；`Exporter` 也可直接用 | 两个入口行为一致 |
| `BackupService.backup(targetDir)` | `DefaultBackupService.backup` | 先 `.tmp` 再改名 |
| `BackupService.listBackups(dir)` | 扫含 `backup.json` 的子目录 | 按 `createdAt` 倒序 |
| `BackupService.restore(backupDir)` | 先 `_before-restore` 快照 → 换入 → 校验 → 失败回滚 | 备份自身 `verifyDirectory()` 不过就**拒绝恢复** |
| `BackupService.verify()` | 8 类检查（见 §4.3） | 另开放 `verifyDirectory(dir)` 给备份/快照复用 |
| `ImportRequest/ImportReport/ExportRequest/ExportReport/BackupInfo` | 原样使用，另加 `ImportPreview` 系列（UI 预览用，不污染契约） | |

---

## 2. Importer

### 2.1 转译来源（不是自创格式）

| 行为 | Pascal 依据 |
|---|---|
| 文档解码 + `file://` | `smbatchimp.ReadDocumentSource / UrlToLocalPath`（本地文件；本版不做 http） |
| HTML 嗅探 | `smbatchimp.LooksLikeHtml`（BOM/空白后 `<` + 字母/`/`/`!`/`?`） |
| 标题 | `smbatchimp.DocumentTitleOf`：`<title>` → `<h1>` → `<h2>` → 第一行文本 → 文件名；上限 200 字 |
| 纯文本 → 段落 | `smbatchimp.HtmlToPlain / PlainToElementHtml`（块级边界换行；`</P>\r\n<P>`） |
| 建元素 | `smbatchimp.CreateElement`（标题/正文各一条 Text 成员 + 一个 HTML 组件组 + contents 挂尾 + 进 `priority.sub`） |
| 二次派生 | `smbatchimp` 里 `DerivedSetRepetitionsQuiet(slot, 1)` → 本版事务内 `putRepetitions(slot, 1)` |
| Q/A 文件夹（`*.txt`） | `smimport.ReadQAFile` + `uSMMain.MIFoldersClick`（只认行首 `Q:` / `A:`，单行） |
| Q/A 记录分隔 | `uImportTXTDlg.ParseRecords`（空行分段、`QUESTION:`/`ANSWER:`、无前缀时首行问题） |

### 2.2 编码识别（UTF-8 / GBK 自动）

1. BOM（UTF-8 / UTF-16LE / UTF-16BE）优先；
2. **严格** UTF-8（`CodingErrorAction.REPORT`）能过 → UTF-8；
3. 严格 GB18030（CP936 超集）能过 → GBK；
4. 都不行 → UTF-8 带替换符（不让一个坏字节把整批导入搞死）。

测试 `importsGbkEncodedText` 用 GBK 字节验证了标题/正文都是正确中文。

### 2.3 分块与标题

* `splitByParagraph = true`：按**空行**分段（与 `uImportTXTDlg` 的记录分隔同口径），每段一个元素；
  段内单个换行保留为 `<BR>`。
* `title = 正文第一非空行`（单行化、控制字符压成空格、截 200 字），与原版
  “首行/首句 → 标题”一致；HTML 源优先 `<title>`。
* 纯文本正文落盘形态：`<P>a<BR>b</P>\r\n<P>c</P>`（块级段落 + `<BR>` 行内换行）。

### 2.4 QAFOLDER（两种真实格式都实现）

任务书写的是「`<问题>.txt` + `<问题>.ans/.html` 成对」，但仓库里的真实实现
（`smimport.pas` + `uSMMain.MIFoldersClick`）其实是**每个 `*.txt` 里放 `Q:/A:` 行**。
两边都做了，行为在报告里讲清楚：

1. **`.txt` + 同名 `.ans/.html` 成对**（任务书格式）→ 问题写标题、答案写正文；
2. **`.txt` 里的 `Q:/A:` 行**（原版 `smimport.ReadQAFile` 口径，**严格模式**：
   只认行首前缀、答案单行、无前缀行忽略）→ 每对一个 Item；
3. 两者都没有的 `.txt` → 记入 `skipped`（不会静默变成「问题 = 整段、答案 = 空」）；
4. 只有 `.ans` 没有同名 `.txt` → 记 `answer without a question .txt`。

**已知偏差**：原版 Item 用**两个**文本组件（问题 / 答案）表达 Q/A；`TxScope.createElement`
只建一个 HTML 组件，所以本版 Item = `title=问题`、`body=答案`。测试断言了“正文里不包含
问题本身”，即问题/答案确实是分开的两块。

### 2.5 事务与回滚

* 所有 `createElement` 都在**同一个** `writer.transaction { }` 里；
* 单个元素创建失败（`createElement` 返回 0、`putRepetitions` 抛异常等）→
  `error(...)` → 整批回滚，`ImportReport.ok=false / created=0 / failed=计划数`；
* 测试 `invalidParentRollsBackTheWholeBatch` 用非法父槽位 9999 验证：
  **集合 SHA-256 快照一个字节没动**、没有 `.tmp/.bak` 残留；
* 源文件读取失败/格式不支持只计 `skipped`，不影响其它源（与原版 `ImportDocuments` 一致）。

### 2.6 `elements/<slot>.HTM`

原版每次建/改正文都会刷新 `elements/<slot>.HTM`。本版：

* `createElement` 只写 Text/组件，**不写** HTM；
* `putBody` / `putElementHtml` 会写，但都会先套一次
  `Extractor.bodyToElementHtml`（`\r\n → </P>\r\n<P>`）；
* H 模块的正文**本身已经是 HTML**（纯文本已转成 `<P>` 段落），再套一次会变成
  `<P>a</P></P>\r\n<P><P>b</P>` —— 标签坏掉。所以 H 在**事务提交后**按 `body` 原样写缓存文件
  （写失败只记 message，不推翻已提交的元素；缓存不是集合数据源）。

> 给 A / lead 的建议：如果希望导入也走事务内 HTM，需要给 `TxScope2.putElementHtml`
> 一个「原样写入」开关，或者约定「HTM 只对纯文本正文做 BodyToElementHtml」。
> H 现在没有改 A 的接口（不在文件所有权内）。

---

## 3. Exporter

| 格式 | 实现 | 产物 |
|---|---|---|
| `html` | 每元素一页，样式取自 `uSMMain.R7ExportCollection`（Segoe UI / 900px 版心）+ `uHTMLForm` 的 `<!DOCTYPE html><meta charset>` | `<slot>_<标题清洗>.html` |
| `text` | 块级标签变换行、解基本实体，纯文本 | `<slot>_<标题清洗>.txt` |
| `xml` | **元素树**（`uBrowser.ExportQaXml` 的 Q/A 口径 + 任务书的树形要求） | `<集合名>.xml` 一个文件 |

* `includeChildren=true`：按 `contents` 兄弟链递归（去重、深度上限 512）；
  请求里同时列了父与子时，子不会再当根重复写一遍（XML）。
* 文件名清洗：`\ / : * ? " < > |` 与控制字符 → `_`；去首尾点/空格；限长 60；
  空标题 → `untitled`；槽位前缀保证不重名。
* `ExportReport.written` = 实际写出的**文件数**（XML = 1）。
* 未知格式 / 目标目录不可写 → `ok=false` + message，不写半截文件。

---

## 4. BackupService

### 4.1 布局

```
<targetDir>/<集合名>_<yyyyMMdd_HHmmss>/
    info/… registry/… elements/…          ← 集合副本（排除 temp/、recover/）
    <集合名>.Kno                          ← 同级索引文件（如果原集合有）
    backup.json                           ← 元数据（时间/文件数/字节数/源路径）
```

`backup.json` 形如：

```json
{
  "version": 1,
  "collection": "EXTEST_H",
  "sourcePath": "C:\\sm19probe\\ui_collections\\H_ui\\EXTEST_H",
  "createdAt": 1764761131559,
  "createdAtIso": "2026-12-03T19:25:52",
  "fileCount": 129,
  "sizeBytes": 357409
}
```

* 先复制到 `.<dest>.tmp`，写完元数据再**整体改名**为最终目录 → 半成品永远不会被当成有效备份；
* `fileCount/sizeBytes` 只统计**集合文件**（不含 `backup.json` 与 `.Kno`），
  与“原集合文件数（排除 temp/recover）”可直接对比；
* 同秒内第二次备份自动加 `_2` 后缀（测试覆盖）。

### 4.2 restore（安全顺序）

1. 目标目录必须是集合（有 `info/ElementInfo.dat`）；
2. `validateSizes()` + **`verifyDirectory(backup)`** —— 备份本身不自洽就**拒绝恢复**，
   当前集合一个字节不动；
3. 当前集合 → `<集合名>_before-restore/`（含 `backup.json`），固定目录名，先清掉旧快照；
4. 备份内容先复制到集合旁边的 `<集合名>.restore-<ts>/`（此步失败 = 集合未动）；
5. 清空集合目录 → 换入 → 校验长度 + `verifyDirectory()` 全量检查；
   任何一步失败 → 从 `_before-restore` 回滚并返回 `false`；
6. `<集合名>.Kno` 放回集合旁边（父目录）。

> 恢复后集合文件与备份时的文件集合**逐字节一致**（测试用 SHA-256 快照对比，
> 排除 `temp/`、`recover/`、`backup.json`、`.Kno` —— 这几类本来就不属于集合数据）。

### 4.3 verify()（问题清单，空 = 健康）

1. `info/ElementInfo.dat` 大小 % 118 == 0
2. `info/contents.dat` 大小 % 37 == 0
3. `info/RepetitionHistory.dat` 大小 % 39 == 0
4. `info/repetitions.dat` 大小 % 4 == 0
5. 活元素数 vs `info/priority.sub`：长度、重复 id、缺失活槽位、引用空槽
6. `contents` 父子链自洽（复用 `ContentsBuffer.verify(skipDeadRows = true)`，
   容忍原版删元素留下的死行 12/13）
7. Text 注册表引用链（`useCount` 与 `.lst` 链长一致，`RegistryBuffers.verifyChains`）
8. 逐元素：`titleId` 在 Text 成员范围内、`lastHistoryRow` 指向“属于自己”的历史行、
   `componPos` 能解析成组件组

EXTEST 副本上返回空表；导入 2 个元素后的集合仍然返回空表（测试断言），
说明导入路径没有把队列/contents/注册表写坏。

---

## 5. 界面（`ui/import/`）

三个对话框都是「`@Composable fun XxxDialog(...)` + 可复用的 `XxxDialogBody(...)`」：

```kotlin
// 导入：必须先预览
ImportDialog(writer = store, initialParentSlot = 7, onDismiss = ...)

// 导出
ExportDialog(reader = store, onDismiss = ...)

// 备份 / 恢复
BackupDialog(service = DefaultBackupService.forReader(store),
             collectionRoot = store.root, onDismiss = ...)
```

* 对话框只依赖 `androidx.compose.material`（不 import `ui.theme`）——
  集成时 `AppTheme` 提供的 `MaterialTheme` 会自动生效，H 的 UI 也能独立编译/跑 demo；
* 导入：类型（纯文本/HTML/Markdown/Q-A 文件夹）→ 来源（文件多选 / 目录 / 一行一个路径）
  → 父元素槽位（0 = 根）→ 选项（建 Topic、按段落拆分）→ **预览**（“将创建 N 个元素”
  + 前 10 条标题 + 正文缩略 + 跳过明细）→ 用户确认后「执行导入」才写盘；
  任何输入变化都会让预览失效（必须重新预览）；
* 导出：格式 chips、范围（全部活元素 / 指定槽位，支持 `2, 4, 7-9`）、includeChildren、
  目标目录、结果卡片；
* 备份：备份目录、已有备份列表（时间/文件数/大小/路径，可选中）、新建、完整性检查、
  恢复 —— 恢复先弹**红色确认面板**（“恢复会覆盖当前集合！先自动备份到
  `<集合名>_before-restore/`；备份校验不过会拒绝恢复”），确认后才调用引擎。

### 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `11_h_import.png` | 导入对话框：3 个 txt 源 → 预览“将创建 3 个元素”+ 前两条标题（`[Topic] Incremental reading` / `[Topic] 间隔重复`） |
| `12_h_export.png` | 导出对话框：HTML、槽位 `2, 4`、includeChildren=true → 结果“成功：写入 5 个文件” |
| `13_h_backup.png` | 备份对话框：2 个真实备份（129 files / 349.0 KB，含 `.Kno`，排除 temp/recover）+ 恢复二次确认面板 |

采集方式：`ui/import/ImportExportDemo.kt` 的独立 `main()`（参数 `import|export|backup`
+ 集合路径），用 JDK 17 跑 Compose 窗口，`C:\sm19probe\h_ui\shoot_window.ps1` 截窗口矩形。
集合副本 `C:\sm19probe\ui_collections\H_ui\EXTEST_H`，演示数据在 `C:\sm19probe\H_demo\`。

---

## 6. 测试与验收

`ImportTest`（14 条，全部在 `C:\sm19probe\kt_runs\KT_H_IMPORT_*` 的唯一 EXTEST 副本上跑）：

| 任务书要求 | 测试 | 断言要点 |
|---|---|---|
| 1. 导入 3 个 txt | `importsThreeTextFilesAsTopics` | 活元素 +3、`priority.sub` +3、标题非空=首行、正文含内容、父元素子女 +3、`elements/<slot>.HTM` 存在、`verify()` 仍空 |
| 编码 | `importsGbkEncodedText` | GBK 字节 → 中文标题/正文正确 |
| 2. 导入 HTML | `importsHtmlKeepingTags` | `<title>` 成标题；正文保留 `<H1>/<B>/<I>` |
| 3. 按段落拆分 | `splitByParagraphCreatesOneElementPerParagraph` | 4 段 = 4 元素，逐段标题/正文正确，父=根（slot 0）|
| 4. Q/A 文件夹 | `qaFolderCreatesItemsWithSeparateQuestionAndAnswer` | 4 个 Item（`Q:/A:` 文本 + `.ans` 成对两种格式）；问题在标题、答案在正文、正文不含问题；无 Q/A 的 txt 被报告 |
| 5. 导出 HTML | `exportsHtmlOneFilePerElement` | 文件数 = 请求元素数、文件名 `<slot>_`、内容含正文、带样式 |
| 导出 text/XML | `exportsPlainTextAndXml` | 去标签、无 `<`；XML 单文件、元素树含 `<children>/<question>/<answer>` |
| 6. 备份 | `backupCopiesCollectionAndWritesMetadata` | 目录存在、`backup.json`、`.Kno`、fileCount/sizeBytes 与原集合（排除 temp/recover）一致、无 temp/recover 目录、无 `.tmp`、同秒第二个备份独立目录、listBackups 数量 |
| 7. 恢复哈希 | `restoreReturnsCollectionToBackupState` | 恢复后 SHA-256 快照 == 备份时快照；`_before-restore` 存在；重新打开 11 个活元素/队列 11；`verify()` 空 |
| 8. verify EXTEST | `verifyFindsNothingOnExtest` | 返回空表（容忍死行 12/13） |
| 附加 | `verifyDetectsBrokenFileSizes` | 截断 repetitions.dat → 报“not a multiple of 4” |
| 附加 | `invalidParentRollsBackTheWholeBatch` | 整批回滚、集合一字节不动 |
| 附加 | `previewDoesNotWriteAndCountsElements` | 预览不写盘、数量/标题/缩略正确 |
| 附加 | `textHelpersBehave` | 分段/HTML 转换/标题/实体/Q:A/Markdown/编码/BOM/文件名清洗 |

真实项目实测：

```
$ gradle compileKotlin --no-daemon --offline -Pkotlin.incremental=false -Dkotlin.compiler.execution.strategy=in-process
BUILD SUCCESSFUL
$ gradle compileTestKotlin ...        → BUILD SUCCESSFUL
$ powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
  PASS  data.Real48Test                                   10
  PASS  data.ExtestReadTest                                9
  PASS  data.RegistryComponTest                            8
  PASS  data.TwoPhaseCommitTest                            5
  PASS  data.CollectionStoreWriteTest                     18
  PASS  data.TxScope2Test                                 16
  PASS  engine.SchedulerTest                              18
  PASS  engine.ExtractorTest                              14
  PASS  engine.ClozerTest                                 11
  PASS  engine.CommandsEngineTest                         16
  PASS  engine.WorkloadPriorityTest                       22
  PASS  engine.StatsTest                                  17
  PASS  engine.SessionTest                                15
  PASS  engine.KnowledgeTest                               6
  PASS  engine.ImportTest                                 14
  PASS  reader.HtmlOffsetTest                              6
  PASS  reader.HtmlStyleTest                               4
  PASS  reader.HtmlTextStripTest                          12
  PASS  reader.OffsetBridgeTest                            5
  PASS  reader.PlainTextToHtmlTest                         3

  ===== TOTAL: 229 passed / 0 failed =====
```

---

## 7. 已知偏差 / 未做（如实记录）

1. **正文口径**：原版 `smbatchimp` 把纯文本原文写进 Text 池，`elements/<slot>.HTM`
   才是 `<P>` 化缓存；本版引擎契约的 `body` 就是 HTML，所以纯文本导入时
   **正文本身**已经是 `<P>…</P>`。显示等价、字节不同。
2. **HTM 写入时机**：见 §2.6。数据（ElementInfo/contents/compon/Text/priority/repetitions）
   仍在一次两阶段提交里；只有缓存文件是提交后写（写失败不影响数据）。
3. **Q/A Item 单组件**：原版用两个文本组件表示问题/答案；本版用「标题=问题、正文=答案」，
   因为 `TxScope.createElement` 只建一个组件。
4. **`ImportRequest.applyTemplate` 未实现**：模板注册表写接口（`smelwindtmpl`）还没迁移；
   非空时 `ImportReport.messages` 明确写“未应用”，不假装成功。
5. **http(s) 导入不支持**：原版需要浏览器采集通道；本版只导本地文件/目录
  （与原版 `SourceLooksSupported` 的“无浏览器通道”分支一致）。
6. **Markdown 是最小子集**：标题/段落/粗斜体/代码/列表/引用/链接/HR；复杂表格、
   嵌套列表按纯段落处理。
7. **XML 不是原版 schema**：按任务书要求输出元素树（`supermemo-export`），
   原版 XML schema 未解，不冒充。
8. **恢复会清空集合目录再换入**（而不是逐个覆盖）：这样 SHA-256 才能精确回到备份状态；
   失败路径由 `_before-restore` 回滚兜底。`temp/`、`recover/` 不参与备份/恢复。
9. 界面里的文件/目录选择用 Swing `JFileChooser`（Compose Desktop 没有原生选择器），
   与 C 模块 `FileDialogs` 的选择方式一致。

---

## 8. 给 lead 的集成方式

```kotlin
// 打开集合后：
val importer = Importer(store)
val exporter = Exporter(store)
val backup = DefaultBackupService.forReader(store)

// 菜单（示例）：
ImportDialog(writer = store, initialParentSlot = controller.currentSlot,
             onDismiss = { importVisible = false },
             onStatus = { controller.note(it) })
ExportDialog(reader = store, onDismiss = { exportVisible = false },
             onStatus = { controller.note(it) })
BackupDialog(service = backup, collectionRoot = store.root,
             onDismiss = { backupVisible = false },
             onStatus = { controller.note(it) })
```

* 状态三位（`importVisible` 等）由集成方持有；H 不碰 `AppController`（不在所有权内）。
* 导入成功后集成方应刷新知识树/阅读区（H 只写集合，不 `refreshCollection()`）。
* `Importer.preview(req)` 可以直接在别处复用（不写盘）。
* demo 入口：`com.supermemo.ui.import.ImportExportDemoKt`（参数 `import|export|backup [root]`）。

---

## 9. 安全 / 合规

* 从未写 `C:\supermemo\systems\`：所有测试/演示只用 `C:\sm19probe\` 下的 EXTEST 副本
  （`TestFx.freshProbe` 唯一目录；源文件 `C:\sm19probe\h_import_src\*`；demo 在 `C:\sm19probe\H_demo\*`）。
* 没有 git commit；没有 `gradle clean`；没有删 `build/`。
* 没有改 `core/**`、`data/**`、其它 `engine/` 文件、其它 `ui/` 文件、`reader/**`、`tools/**`、
  `build.gradle.kts`。唯一改动的共享文件是 `run-tests.ps1`（追加一行测试类）。
* 并发插曲：期间多次遇到别的模块在编译，出现过 `Could not delete build/kotlin/.../caches-jvm`、
  `Detected multiple Kotlin daemon sessions`。最终用 lead 给的口径（`-Pkotlin.incremental=false`
  + `-Dkotlin.compiler.execution.strategy=in-process`）在真实项目上构建通过。
  另外用一份「只含 core/data/engine/ui-import」的私有 Gradle 工程（`C:\sm19probe\h_ui\kotlin`）
  独立编译/跑 demo，避免和共享 `build/` 抢锁。

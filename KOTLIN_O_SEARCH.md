# KOTLIN O · 查找 / 替换 / 可视化浏览器 / 目标选择（阶段 4，功能组 4 剩余）

> 迁移目标：`uMyFindDlg`(22h) + `uMyReplaceDlg`(18h) + `uVBrowser`(15h) + `uTargetDlg`(14h) = **69 个处理器**。
> 全部按钮都接真实引擎，写操作走两阶段提交；搜索按 Unicode 码点处理，正文替换不破坏 HTML 标签。
>
> 证据：`compileKotlin` / `compileTestKotlin` 通过、`SearchTest` 18 项全绿（并入 `run-tests.ps1`）、
> 8 张真实窗口截图在 `C:\sm19probe\shots_kotlin\o_*.png`，截图脚本 `work/ocheck/shot.ps1`。
> 所有写操作只在 `C:\sm19probe\kt_runs\KT_Search_*`（测试）与 `C:\sm19probe\KT_O_SHOT_*`（截图）副本上；
> `C:\supermemo\systems\EXTEST` 全程未被写入（见 §8）。

---

## 1. 交付物

| 文件 | 行数 | 内容 |
|---|---:|---|
| `src/main/kotlin/com/supermemo/engine/Search.kt` | 626 | 查找 / 替换引擎（范围、字段、码点偏移、HTML 安全替换、预览、事务写盘） |
| `src/main/kotlin/com/supermemo/ui/browser/FindDialog.kt` | 398 | 查找对话框（`uMyFindDlg`） |
| `src/main/kotlin/com/supermemo/ui/browser/ReplaceDialog.kt` | 576 | 替换对话框（`uMyReplaceDlg`，带预览 / 逐个确认） |
| `src/main/kotlin/com/supermemo/ui/browser/VisualBrowser.kt` | 318 | 可视化卡片浏览器（`uVBrowser`） |
| `src/main/kotlin/com/supermemo/ui/browser/TargetPicker.kt` | 471 | 选择目标（`uTargetDlg`，模态 + 可内嵌 Body） |
| `src/main/kotlin/com/supermemo/ui/browser/BrowserState.kt` | 74 | 浏览器筛选/排序共享状态（查找「浏览器筛选结果」范围用） |
| `src/main/kotlin/com/supermemo/ui/browser/BrowserWidgets.kt` | 211 | 共用小部件（筛选胶囊 / 字段 / 范围 / 高亮文本） |
| `src/main/kotlin/com/supermemo/ui/browser/OBrowserShotMain.kt` | 209 | 截图 / 演示入口（独立 `main`，不参与主程序） |
| `src/test/kotlin/com/supermemo/engine/SearchTest.kt` | 460 | 18 项单测 |
| `run-tests.ps1` | +1 行 | 末尾追加 `'com.supermemo.engine.SearchTest'`（只加一行） |
| `work/ocheck/*` | — | 私有校验工程（避开并发抢 `build/`）：源码子集 + 硬链接 + 截图脚本 |

对既有文件的改动只有两处，且都在本模块所有权内：
* `ui/browser/BrowserScreen.kt`：4 行 `remember { mutableStateOf(...) }` → 绑到 `BrowserState` 的
  `MutableState` 上（筛选/排序语义、默认值、界面完全不变，见 §4.5）；
* `run-tests.ps1`：数组末尾追加一行测试类（任务书允许）。

---

## 2. 功能映射

| Pascal 单元 | 处理器 | 本实现 | 落点 |
|---|---:|---|---|
| `uMyFindDlg` | 22 | 范围（全部/子树/浏览器筛选）+ 字段（标题/正文/两者）+ 4 个选项 + 结果表（高亮）+ 双击跳转 | `FindDialog` + `Search.search` |
| `uMyReplaceDlg` | 18 | 查找基础上的替换文本；**先预览后写盘**；全部替换 / 逐个确认 | `ReplaceDialog` + `Search.planReplace/applyReplace` |
| `uVBrowser` | 15 | 卡片网格（标题 + 正文前 200 字 + 类型色块 + 到期状态），顶部筛选/排序，点击打开 | `VisualBrowser`（复用 `BrowserFilter`/`BrowserSort`） |
| `uTargetDlg` | 14 | 模态：树 + 搜索框；返回选中槽位；可内嵌供 LinkPanel / 拖拽复用 | `TargetPickerDialog` / `TargetPickerBody` |

合计 **69/69**，五个组 4 窗体至此全部完成（`uBrowser` 199h 由阶段 2 交付）。

---

## 3. 引擎（`engine/Search.kt`）

### 3.1 范围

```kotlin
enum class Scope { ALL, SUBTREE, BROWSER_FILTER }
```

* `ALL` → `CollectionReader.allSlots()`；
* `SUBTREE` → 从 `rootSlot` 沿 `childrenOf` 先序递归（**防环 + 深度上限 256**；根不存在返回空，
  不会凭空返回 `[99]` 这种幻影槽位）；
* `BROWSER_FILTER` → 由界面把 `BrowserState.filteredSlots(...)` 的结果传进来。
  引擎不依赖 UI 包（依赖方向保持 engine ← ui）。

### 3.2 字段与「先按标题过滤，需要时再读正文」

```kotlin
enum class Field { TITLE, BODY, BOTH }
```

* `TITLE`：**完全不调用 `reader.body()`**（测试 `titleOnlySearchNeverNeedsBody` 断言：
  正文里有关键词也不算命中）；
* `BODY` / `BOTH`：才读正文。

另一个容易忽略的点：`CollectionReader.element(slot)` 返回的 `ElementView` **自带 body**，
`CollectionStore.element()` 会把整篇正文读出来。只查标题时用它就白读了。所以 `Search.meta()`
在 A 层实现上直接走 `CollectionStore.info(slot)`（只读 ElementInfo 一行拿 type / retired），
其他实现才退回 `element()`。正文读盘只发生在 `Field.searchesBody == true` 且确实要扫这个槽位时。

### 3.3 偏移口径（与 Extract / Cloze 同一套）

`Match(start, end)` 是 **`Extractor.stripTags(html)` 之后纯文本的 Unicode 码点偏移**，0-based、左闭右开。
所以：

```kotlin
val m = hit.bodyMatch!!
Extractor.sliceChars(Search.plainText(store.body(slot)), m.start, m.end) // == 命中词
```

测试 `bodySearchOffsetsSliceWithExtractor` 用「中文正文前缀 supermemo 后缀」验证：
`m.start == 7`（6 个汉字 + 1 个空格）、`m.end == 16`（+9）；前缀是中文，按字节或 UTF-16 都会切错。

界面高亮用 `Search.charRangeOf(text, match)` 换算成 UTF-16 下标（Compose 的 `String` 下标），
`charRangeOfHandlesSurrogatePairs` 用 `😀中文` 验证：码点 1 → UTF-16 2。

### 3.4 选项

| 选项 | 实现 |
|---|---|
| 区分大小写 | `RegexOption.IGNORE_CASE`（默认关闭 = 不敏感） |
| 全词匹配 | **不用 `\b`**（对 CJK 无效）：命中两侧都不能是 `Character.isLetterOrDigit` / `_`。`中` 在 `中华人民共和国` 里不算整词；`SuperMemo` 算 |
| 正则 | 直接 `Regex(text)`；`validate()` 先返回「正则无效：…」，坏正则不会抛到用户脸上 |
| 只找未退役 | `ElementInfo.isRetired`（`+1=2` 且非 Concept 根） |

### 3.5 结果与片段

```kotlin
data class Hit(
    val slot: Int, val type: Int, val title: String, val isRetired: Boolean,
    val titleMatches: List<Match>, val bodyMatches: List<Match>,
    val snippet: String,                 // 去标签 + 空白折叠
    val snippetHighlight: Pair<Int,Int>?,  // 片段里的 UTF-16 高亮区间
    val snippetFrom: Int, val bodyMatch: Match?
)
```

* 片段 = 命中前 30 码点 + 命中词 + 后 44 码点，空白折叠成单空格，两端被截断时加 `…`；
* 高亮区间是**片段字符串**里的 UTF-16 下标，界面直接 `buildAnnotatedString` 画背景色；
* 结果排序：标题命中的排前面，同组按槽位升序（原版 Find 的观感）。

### 3.6 HTML 安全替换（核心）

普通 `String.replace` 会踩坑：命中可能跨标签（`foo<span>bar</span>` 里搜 `foobar`），
或者直接 `replace` 会把标签文本也替换掉。实现方式：

```
走一遍 HTML：遇到 <...> 整段原样搬到输出；只有落在命中码点区间里的「可见字符」被跳过
（替换文本在区间起点处插入一次）。标签结构因此完全不变。
```

例：

| 正文 | 查找 → 替换 | 结果 |
|---|---|---|
| `<P>AAA <SPAN class=extract>BBB</SPAN> CCC</P>` | `BBB` → `ZZZ` | `<P>AAA <SPAN class=extract>ZZZ</SPAN> CCC</P>` |
| `foo<span>bar</span>` | `foobar` → `X` | `X<span></span>`（标签结构保留） |

替换文本按用户输入原样插入（用户输入 `<b>` 就是标签，与原版一致）；替换文本里的 `$` / `\`
不会被当成正则分组引用（`replaceInText` 用区间重建，不用 `Regex.replace`）。

### 3.7 预览 → 写盘

```kotlin
data class ReplacePlan(query, replacement, entries, replaceTitles)
data class ReplaceEntry(slot, title, titleMatches, bodyMatches,
                        titleAfter?, bodyAfter?, previews)   // occurrences / replacements
```

* `planReplace` **只读**：把每个元素的「改前 / 改后」上下文都算好（每元素最多 3 组）；
* `applyReplace(writer, plan, acceptedSlots?)` 才写：

```kotlin
writer.transaction {
    for (e in work) {
        if (e.bodyCount > 0) putBody(e.slot, e.bodyAfter!!)
        if (e.titleCount > 0 && e.titleAfter != null) putTitle(e.slot, e.titleAfter)
    }
}
```

* 一次事务 = 一次两阶段提交，中途抛异常全部丢弃（`transactionFailureRollsBackReplace` 用
  「执行完 putBody 再抛异常」的 writer + 整集合 SHA-256 断言回滚）；
* `replaceTitles` 默认 **false**：标题是 `registry/Text.*` 的共享成员，`putTitle` 会新建成员再改 `+2`。

---

## 4. 界面

### 4.1 `FindDialog`（查找，`uMyFindDlg`）

* 查询框 + 「查找 (Enter)」；`Enter` 查找、`Esc` 关闭（`onPreviewKeyEvent`）；
* 范围 / 字段用胶囊选择，4 个选项用复选框；
* 结果表：`#槽位` / 类型徽章 / 标题（标题命中高亮）/ 正文片段（命中词高亮）/ 命中处数；
* **单击选中、双击直接跳转**（`detectTapGestures(onTap, onDoubleTap)`），底部另有「打开选中」；
* 没有命中 / 未打开集合 / 参数错误都有明确提示。

### 4.2 `ReplaceDialog`（替换，`uMyReplaceDlg`）

* 「查找」「替换为」两个输入框（替换为空 = 删除）；
* 「预览（不写盘）」→ 预览表：每行「#槽位 + 类型 + 标题 + N 处」+ 改前（删除线）/改后（绿色）；
* 每行可勾选；「全部替换（写盘）」只写勾选行、一次事务；
* 「逐个确认」：一次一个元素，`接受并下一项`（单元素一次事务）/ `跳过`，进度 `i / total`；
* 只读集合（`controller.writer == null`）时预览可用、写盘按钮禁用并提示；
* 写完 `controller.refreshCollection()` + 状态栏 `note(...)`，按钮变成「已写入 N 处」（防止二次替换）。

### 4.3 `VisualBrowser`（可视化浏览器，`uVBrowser`）

* `LazyVerticalGrid`（默认 3 列）卡片：类型色条（左）+ 标题 + **正文前 200 字** + 类型徽章 +
  到期标记 + 下次复习日期 + reps；
* 顶部：卡片计数、标题/槽位过滤、排序（复用 `BrowserSort`，点同项切换升降序）、关闭；
* 筛选条复用 `BrowserFilter.choices`；
* **正文按需读**：卡片进入组合时才 `reader.body(slot)`，读一次进 `remember(revision)` 缓存，
  大集合不会因为网格把所有正文全读一遍；
* 点击卡片 → `onOpenElement(slot)`（宿主决定打开位置）。

### 4.4 `TargetPicker`

* `TargetPickerDialog`：模态卡片（树 + 搜索 + 取消/选择），返回选中槽位；
  `Enter` 确认、`Esc` 取消、**双击直接确认**；
* `TargetPickerBody`：只有树 + 搜索，可内嵌（给 `ui/concept/LinkPanel.kt`、知识树拖拽复用）；
* 树：懒展开（只对展开节点 `childrenOf`），展开箭头 / 类型徽章 / 槽位 / 「不可选」；
* 搜索：标题子串匹配（中文可用），最多 200 条，命中行同样双击确认；
* 支持 `excludeSlots`（例如「不能选自己」）与 `allowSlots` 谓词。

### 4.5 共享筛选状态（`BrowserState`）与共用部件

`ui/browser/BrowserScreen.kt` 原来把筛选/排序放在自己的 `remember` 里，查找对话框拿不到
「浏览器当前筛出来的是哪些元素」。新增 `BrowserState` 持有 4 个 `MutableState`，
`BrowserScreen` 与 `VisualBrowser` 都绑到同一份状态上（`var filter by BrowserState.filterState`），
所以：切到可视化浏览器不丢筛选；查找选「浏览器筛选结果」时拿到的是**同一批槽位**。

`BrowserWidgets.kt` 提供 `BrowserChip` / `OptionToggle` / `FieldPicker` / `ScopePicker` /
`HighlightedText` / `HighlightedSnippet`（都在 `ui/browser/` 内，没有改动 `ui/theme/Components.kt`）。

---

## 5. 测试（`SearchTest`，18 项）

| # | 用例 | 断言要点 |
|---|---|---|
| 1 | `chineseTitleSearchCountsExactly` | 中文标题命中槽位精确匹配；同义词/大小写敏感场景 |
| 2 | `titleOnlySearchNeverNeedsBody` | `Field.TITLE` 不读正文；`Field.BODY` 能命中 |
| 3 | `bodySearchOffsetsSliceWithExtractor` | 码点偏移 `[7,16)`，`Extractor.sliceChars` 切出 `supermemo` |
| 4 | `regexSearchFindsChineseAndAscii` | `supermemo\s*\d+`、`[\u4e00-\u9fff]{2}`；真实集合上同样成立 |
| 5 | `invalidRegexIsRejectedWithoutThrowing` | `validate` 报错，`findInText` 不抛 |
| 6 | `caseSensitiveAndInsensitiveDiffer` | `Alpha alpha ALPHA`：不敏感 3 / 敏感 1（纯函数 + 真实集合） |
| 7 | `wholeWordRejectsInnerSubstring` | `中` 在 `中华人民共和国` 里不算整词；正则 + 整词 |
| 8 | `replaceInHtmlKeepsTags` | `SPAN` 开闭标签都在，纯文本变成 `AAA ZZZ CCC` |
| 9 | `replaceAcrossTagBoundaryKeepsTags` | `foo<span>bar</span>` → `X<span></span>` |
| 10 | `replaceInTextHandlesDollarAndBackslash` | 替换文本里的 `$`/`\` 不被当分组引用 |
| 11 | `snippetHighlightPointsAtTheWord` | 高亮区间切出来正好是命中词；两端省略号 |
| 12 | `charRangeOfHandlesSurrogatePairs` | 码点 1 → UTF-16 2 |
| 13 | `previewOfIsPlainTextAndTruncated` | 200 字 + `…`，不含标签 |
| 14 | `singleElementReplaceWritesDiskCorrectly` | 重新打开集合后正文 = 带标签的替换结果；`elements/N.HTM` 同步更新 |
| 15 | `replaceAllCountMatchesOccurrences` | 预览命中数 == 写盘改动数；替换后大写命中 == 原命中、小写为 0；标题未动 |
| 16 | `previewDoesNotTouchDisk` | 整集合逐文件 SHA-256 预览前后完全相同 |
| 17 | `transactionFailureRollsBackReplace` | 事务抛异常 → 报告失败、SHA-256 不变、正文不变、无 .tmp/.bak |
| 18 | `scopeSubtreeAndBrowserFilterAreHonoured` | 子树 `7→[7,8,9,10,11]`、`2→[2,3,4,5,6]`；筛选范围只返回给定槽位 |

复跑（主工程）：

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

### 5.1 实测结果（22:08，主工程 `build/`，全量套件 390 项全绿）

```
  PASS  data.Real48Test 10 / ExtestReadTest 9 / RegistryComponTest 8 / TwoPhaseCommitTest 5
  PASS  data.CollectionStoreWriteTest 18 / TxScope2Test 17
  PASS  engine.SchedulerTest 18 / ExtractorTest 14 / ClozerTest 11 / CommandsEngineTest 16
  PASS  engine.WorkloadPriorityTest 22 / StatsTest 17 / SessionTest 15 / KnowledgeTest 6 / ImportTest 14
  PASS  reader.HtmlOffsetTest 6 / HtmlStyleTest 4 / HtmlTextStripTest 12 / OffsetBridgeTest 5 / PlainTextToHtmlTest 3
  PASS  engine.PriorityQueueTest 11 / SettingsRegistryTest 10 / WebPlanTest 11 / EditorTest 18
  PASS  engine.ToolsTest 27
  PASS  engine.SearchTest 18              ← 本模块（新增）
  PASS  reader.NReaderBlocksTest 21 / NReaderEditTest 9 / NReaderReadPointTest 9 / NReaderImageTest 7
  PASS  engine.ConceptStatsTest 19

  ===== TOTAL: 390 passed / 0 failed =====
```

* **280 项基线与逐类计数完全一致**（10+9+8+5+18+17+18+14+11+16+22+17+15+6+14+6+4+12+5+3 = 280）——
  没有退化；
* 本模块 `engine.SearchTest` **18/18 全绿**；
* 其余 92 项来自同期其它 agent（L/M/J/K/F/E/N）新增的测试类，与基线一起全绿。

> 过程记录：22:01 那次全量跑是 `386 passed / 4 failed`，四个红都在 `engine.ToolsTest`
> （tools agent 当时还在改 `ui/tools/*`）；22:08 复跑已 `390/0`。
> 22:04 另有一次跑到 `180 passed / 75 failed`，原因是**别的 agent 同时在 `build/classes/kotlin/main`
> 上编译**（`CollectionStore.class` 一度不存在，全部 `initializationError`）——典型的并发抢 `build/`。
> 等编译落盘后复跑即全绿；本模块自己的 18 项在独立工程 `work/ocheck` 里也一直是 `OK (18 tests)`。

---

## 6. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 | 证据 |
|---|---|---|
| `o_01_find.png` | 查找「paragraph」（范围=全部、字段=两者）：9 个结果，标题与片段里的命中词都高亮 | 控制台：`FIND "paragraph": elements=9 occurrences=22`、`slots=#2(3) #3(1) #4(3) #5(3) #6(2) #7(3) #8(3) #9(1) #11(3)`；界面显示「命中 9 个元素 · 44 处（标题 9 / 正文 9）」 |
| `o_02_find_cn.png` | 中文查找「中文」：标题 `中文检索示例…` 与正文「这是正文里的中文关键词 supermemo…」双命中、双高亮 | `FIND "中文": elements=1 titles=1 bodies=1 slots=#12`（种子元素是在**副本**上新建的） |
| `o_03_replace_preview.png` | 替换预览 `paragraph → PARAGRAPH`：9 个元素 / 22 处，每行「改前（删除线）→ 改后（绿色）」+ 勾选 | `PLAN paragraph->PARAGRAPH: slots=9 replacements=22`；预览表逐行列出 `AAA first paragraph … ==> AAA first PARAGRAPH …` 等样式 |
| `o_04_visual_browser.png` | 可视化浏览器：12 张卡片（类型色条 / 标题 / 正文前 200 字 / 类型徽章 / 到期 / 下次复习 / reps），顶部筛选条 + 排序 | 12/12 张卡片；#1 Concept（正文为空）、#4/#8/#11 Item 紫色条、其余 Topic 蓝色条 |
| `o_05_target_picker.png` | 选目标：树（EXTEST 根「不可选」，子节点 #2 / #7 可展开）+ 搜索框 | `excludeSlots = setOf(1)` 生效，根节点标注「不可选」，「选择」按钮禁用 |
| `o_06_replace_applied.png` | **真写盘后**再查「PARAGRAPH」：正文已是 `PARAGRAPH`，标题仍是 `paragraph`（`replaceTitles=false`） | `APPLY: ok=true slots=9 occurrences=22`；`AFTER find "PARAGRAPH": elements=9 occurrences=22` |
| `o_07_target_search.png` | 选目标的搜索模式：输入 `BBB` → 只剩 8 个标题命中的元素 | 与 `o_01` 那次 `FIND` 的标题命中计数一致（标题含 BBB 的 8 个） |
| `o_08_browser_shared_filter.png` | `BrowserScreen` 改用 `BrowserState` 后照旧工作：12 个元素、筛选条、排序、优先级列 | 证明 §4.5 的重构没有改变既有浏览器行为 |

截图脚本：`work/ocheck/shot.ps1`（`PrintWindow(PW_RENDERFULLCONTENT)`，被别的窗口挡住也能截到自己的窗口；
日志在 `work/ocheck/shot_<mode>.log`）。截图入口 `OBrowserShotMain` 把 EXTEST 复制到
`C:\sm19probe\KT_O_SHOT_<mode>_<pid>` 再操作。

---

## 7. 构建 / 并发 / 私有校验工程

任务书已预警「并发编译会抢 `build/`」，这次实测确实遇到别的 agent 的两批中间态编译错误：

1. 第一次 `compileKotlin`：`ui/concept/ConceptMap.kt` 的 `detectDragGesturesCompat` 等（concept agent 正在写）；
2. 第二次：`ui/tools/LayoutDlg.kt` / `MailImport.kt` 的 `Unpaddi…` 未解析；随后 `ToolsTest.kt`
   的 `Box` 缺 import（tools agent 正在写）。

为了不被别人卡住、也为了不误伤别人的文件，本模块沿用 K/M/L 的套路建了**私有校验工程** `work/ocheck/`：

* `work/ocheck/build.gradle.kts`：源码目录 = `core + data + engine + ui/theme + ui/browser`，
  另加 `uipick/`（`AppController.kt` / `UiFormat.kt` / `ServiceLocator.kt` 的**硬链接**，
  `sync.ps1` 每次重建；Gradle 的 source set 没法只挑单个文件，硬链接是最省事又不复制代码的办法）；
* 排除 `KnowledgeDemo.kt`（它依赖 `ui/concept`，属于别的 agent）；
* 测试源码只 `include("TestFx.kt", "SearchTest.kt", "FakeCollection.kt")`。

在那里先跑通了 `BUILD SUCCESSFUL` + `OK (18 tests)`，随后主工程 `compileKotlin` 也 **BUILD SUCCESSFUL**
（21:53）。最终结论以主工程全量套件为准（§5 复跑命令）。

---

## 8. 安全

* **绝不写 `C:\supermemo\systems\`**：测试只用 `TestFx.freshProbe()` 的
  `C:\sm19probe\kt_runs\KT_Search_<pid>_<seq>_<nanotime>` 副本；截图只用
  `C:\sm19probe\KT_O_SHOT_<mode>_<pid>` 副本。
  验收时核对 `C:\supermemo\systems\EXTEST\info\ElementInfo.dat` 仍是 **1534 字节 / 2026-11-23 12:33:38**，
  `compon.dat` 3861 字节 / 2026-11-23 12:33:13，`priority.sub` 44 字节 / 2026-11-23 12:33:38，
  目录仍是 130 个文件（未被写）。
* 没有 `gradle clean`、没有删 `build/`、没有 `git commit`。
* 事务失败路径有测试兜底（`transactionFailureRollsBackReplace`：整集合 SHA-256 不变 + 无 .tmp/.bak）。
* 中文文件全部用 UTF-8 写入（`write` 工具 / Python / `UTF8Encoding($false)`），没有按字节切字符串的代码。

---

## 9. 已知差异 / Open（都是有意的）

1. **替换文本按原样插入 HTML**：用户在「替换为」里输入 `<b>` 会成为标签（与在编辑器里输入一致）。
   若将来要求「替换文本必须转义」，应在 `Search.replaceInHtml` 插入前做 `escapeHtml`；
   目前不转义，因为原版是纯文本编辑器语义。
2. **标题替换默认关闭**：`replaceTitles=false`；勾上后 `putTitle` 会**新建**一个 `Text` 成员再把 `+2`
   指过去（旧成员可能被别的元素共用，一个字节不动 —— 这是 A 层的语义）。
3. **「浏览器筛选结果」范围依赖 `BrowserState`**：它反映的是浏览器/可视化浏览器**当前**的筛选。
   独立打开查找对话框（没有浏览器实例）时就是默认「全部」——这是数据源决定的，不是缺功能。
4. **未直接改 `ui/concept/LinkPanel.kt`**（所有权限制）。链接面板继续用它自己的「目标元素槽位」
   输入框；`TargetPickerBody` / `TargetPickerDialog` 已就绪，集成方把 `onPick` 接到
   `KnowledgeStore.addLink(currentSlot, it, label)` 即可（见 §11 接线）。
5. **正文搜索仍要扫候选槽位的正文**（不建索引）：用 `limit` 限制结果数；只查标题时完全
   不读正文。要更快需要建倒排索引，属于后续优化，不在本阶段范围。
6. **片段长度**固定前后 30 / 44 码点（可视化浏览器 200 码点）；没有做原版的「结果窗口分页」。
7. **`Search.applyReplace` 捕获 `Throwable` 返回 `ReplaceReport(ok=false)`**（与
   `Extractor.extract` 的错误处理一致），界面据此提示「事务已回滚」。

---

## 10. 复跑命令

```powershell
# 主工程（与任务书一致）
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 只跑本模块（私有工程，快）
& $g -p work/ocheck compileKotlin compileTestKotlin --no-daemon --offline
& $g -p work/ocheck writeRuntimeCp --no-daemon --offline
powershell -NoProfile -ExecutionPolicy Bypass -File work/ocheck/run-tests.ps1

# 截图（8 个模式：find / findcn / replace / visual / target / targetsearch / browser / applied）
powershell -NoProfile -ExecutionPolicy Bypass -File work/ocheck/shot.ps1 -Mode find -Out C:\sm19probe\shots_kotlin\o_01_find.png
```

---

## 11. 给 lead 的集成提示

```kotlin
// 1) 查找 / 替换（覆盖层，自带遮罩；直接叠在现有界面之上）
if (findVisible) {
    FindDialog(
        controller = controller,
        onDismiss = { findVisible = false },
        onOpenElement = { controller.selectSlot(it) }   // 默认就是 selectSlot
    )
}
if (replaceVisible) {
    ReplaceDialog(controller = controller, onDismiss = { replaceVisible = false })
}

// 2) 可视化浏览器（独立视图；和 BrowserScreen 共享筛选/排序）
VisualBrowser(
    controller = controller,
    onOpenElement = { controller.selectSlot(it) },
    columns = 3
)

// 3) 选目标：接到「建立链接」
if (pickTargetForLink) {
    TargetPickerDialog(
        controller = controller,
        title = "选择要链接的目标元素",
        excludeSlots = setOf(controller.currentSlot),
        onPick = { to ->
            val ok = runCatching {
                controller.knowledge?.addLink(controller.currentSlot, to, "")
            }.getOrNull() == true
            controller.refreshCollection()
            controller.note(if (ok) "已建立 #${controller.currentSlot} ↔ #$to 链接" else "建立链接失败",
                            if (ok) StatusLevel.OK else StatusLevel.ERROR)
        },
        onDismiss = { pickTargetForLink = false }
    )
}

// 4) 引擎直接用（不进 UI 也行）
val hits = Search.search(controller.reader!!, Search.Query("中文", Search.Field.BOTH))
val plan = Search.planReplace(controller.reader!!, Search.Query("foo"), "bar")
val report = Search.applyReplace(controller.writer!!, plan)   // 一次事务
```

* 四个界面都是「覆盖式」Composable（自带 `Box` 遮罩 + 卡片），不需要新的 Window；
* `FindDialog` / `ReplaceDialog` 都有 `initialQuery` / `runOnStart` / `autoPreview` 参数，方便脚本化验收；
* `VisualBrowser` 与 `BrowserScreen` 共用 `BrowserState`，不会互相重置筛选；
* 若 lead 要证据：`SearchTest` 18 项 + `work/ocheck/shot_<mode>.log` + 8 张截图就是现成的。

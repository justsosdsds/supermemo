# Kotlin 迁移阶段 3 · J 模块：正文编辑与格式化工具

> 范围：`engine/Editor.kt`（新）、`engine/Formatter.kt`（新）、`ui/editor/**`（新）、
> `src/test/kotlin/com/supermemo/engine/EditorTest.kt`（新）、`run-tests.ps1`（数组末尾加一行）。
>
> 本报告**增量写**：先落结构和实测数据，实现/测试/截图逐段补。

---

## 0. 结论（TL;DR）

1. `ComponentEditor` 8 个方法全部落地，**真改 `info/compon.dat`**：
   加/删组件会重建整个组件组，并把**后续所有组的元素 `+6` 偏移**同步平移；
   改几何 / 排序 / displayAt 不改变组长度，原地覆盖。
2. `Formatter` 全部 31 个 `FormatCommand` 都有真实实现（插/删标签）。
   **口径与 `Extractor.plan` 同源**：`stripTags` 之后的 Unicode 码点偏移，中文 / emoji 都验过。
3. 界面四个文件全部接真数据：工具条按钮 → `Formatter.apply` → `CollectionWriter.transaction { putBody }`
   → 重读校验；组件面板按钮 → `CollectionComponentEditor` 的 8 个方法。
4. **最重要的是两条已知偏差**（行为等价、字节不同）：
   - 原版把格式存在组件 format 结构里，我们**没解出**该结构 → 退化成「正文 HTML 里插标签」；
   - 增删组件的写盘走**自建的同语义事务层**（`TxFiles` + `TwoPhaseCommit`），
     因为 `TxScope/TxScope2` 没有 compon.dat / Text 注册表写入原语（见 §4.4）。
5. 测试：新增 `com.supermemo.engine.EditorTest`（见 §7），全量套件在 §7.3 给结果。

---

## 1. 交付物

| 文件 | 状态 | 说明 |
|---|---|---|
| `src/main/kotlin/com/supermemo/engine/Formatter.kt` | ✅ | `FormatEngine`（纯函数）+ `HtmlFormatter`（`Formatter` 实现） |
| `src/main/kotlin/com/supermemo/engine/Editor.kt` | ✅ | `CollectionComponentEditor`（`ComponentEditor` 实现）+ `ComponentTypes` |
| `src/main/kotlin/com/supermemo/ui/editor/FormatToolbar.kt` | ✅ | 格式工具条（31 个命令按钮 + 颜色点） |
| `src/main/kotlin/com/supermemo/ui/editor/EditorPane.kt` | ✅ | `EditorState` + `EditorScreen`（可编辑 HTML 源码 + 预览 + 防抖回写） |
| `src/main/kotlin/com/supermemo/ui/editor/ComponentPanel.kt` | ✅ | 组件列表（增删/排序/几何/显示面） |
| `src/main/kotlin/com/supermemo/ui/editor/LinkInsertDialog.kt` | ✅ | 插入链接对话框 |
| `src/main/kotlin/com/supermemo/ui/editor/EditorShotMain.kt` | ✅ | 独立截图/演示入口（不参与主程序） |
| `src/test/kotlin/com/supermemo/engine/EditorTest.kt` | ✅ | 13 个用例，覆盖任务书 7 组要求 |
| `run-tests.ps1` | ✅ | 数组末尾加 `com.supermemo.engine.EditorTest`（只加一行） |

**未改**：`core/**`、`data/**`、`engine/` 其它文件、`ui/` 其它目录、`reader/**`、`tools/**`、
`build.gradle.kts`。`git status` 里本模块只新增上述文件（`run-tests.ps1` 一行）。

---

## 2. 写代码前先量一遍数据（`EXTEST`，2026-12-03）

用 `C:\sm19probe\kt_editor_probe.py` 直接读原始字节（**只读** `C:\supermemo\systems\EXTEST`）：

```
compon.dat 3861 字节 = 35 个组件组，首尾相接精确铺满（sum(span)=3861，0 残留）
元素 +6 指向的组（10 个活元素）：
  slot 2 → 2493    slot 3 → 2578    slot 4 → 2748    slot 5 → 2864
  slot 6 → 2949    slot 7 → 3034    slot 8 → 3204    slot 9 → 3320
  slot 10 → 3405   slot 11 → 3575
  （2261 / 2377 两组是**孤儿组**，没有元素指向 —— 原版改长度时留下的历史块）

slot 2  组 span 85  n=1 HTML rid=9   L100 T200 W9700 H9300 disp=255
slot 4  组 span 116 n=2 HTML rid=2/8 (disp 255/223)   ← Cloze 问题面/答案面
Text 注册表 16 个成员（所以新增正文成员 = 17）
```

关键结论：**slot 2 的组不是文件最后一组**（后面还有 3..11）。加一个 31 字节的 HTML 组件后，
2578/2748/…/3575 全部要 +31 —— 这正是任务书要求「后续组偏移也正确」的原因。
本模块**按重建组 + 平移修正**实现（不是原版的 AppendBlock 孤儿组策略，见 §8 偏差表）。

`elements/` 目录实测：只有 `1/2/3/4/5/6/8.HTM`，且 `2.HTM` 里是**旧的**渲染快照
（带 `<SPAN class=cloze>`、段落标记与当前正文并不逐字节对应）。因此本模块**只在正文真的变了
（第一个 HTML 组件 registryId 改变）时才重写 `elements/<slot>.HTM`**，改几何/排序不碰它。

---

## 3. `engine/Formatter.kt` —— 正文格式化

### 3.1 偏移口径（与 `Extractor.plan` 同源）

`FormatRequest.startChar/endChar` = `Extractor.stripTags(body)` 之后的 **Unicode 码点**偏移，
0-based、左闭右开；只去掉 `<...>`，**不折叠空白、不解码实体**（`&amp;` 算 5 个字符）。

`reader/HtmlText.kt` 的 `charOffsetToHtmlIndex` 是**渲染口径**（折叠空白、块级标签→`\n`、
实体解码），与协议口径**不等价**，所以**没有用它**。本文件自己实现两个方向：

| 函数 | 方向 | 语义 |
|---|---|---|
| `FormatEngine.htmlStartOfChar(html, n)` | 码点 → HTML 下标 | 第 n 个可见字符的起点，**跳过它前面的标签**（`<P>abc</P>` 的 0 → 3） |
| `FormatEngine.htmlEndOfChar(html, n)` | 码点 → HTML 下标 | 第 n 个字符**之后**（`<P>abc</P>` 的 3 → 6，不是 10） |
| `FormatEngine.charOffsetOfHtmlIndex(html, i)` | HTML 下标 → 码点 | 直接转调 `Extractor.rawCharOffsetOfHtmlIndex`，**只此一条路径** |

这样阅读器选区（HTML 下标）→ 格式化 / Extractor / Cloze 的口径永远同源。
实测：`<P>你好世界，ABC</P>` 的 `[2,4)` = "世界"（`htmlStartOfChar(2)=5`、`htmlEndOfChar(4)=7`）；
`<P>😀ab</P>` 里 emoji 占 **1 个码点**（`visibleLength=3`，`charOffsetOfHtmlIndex(indexOf('a'))=1`）。

### 3.2 标签形态选择（注明）

| 命令 | 写入 |
|---|---|
| BOLD / ITALIC / UNDERLINE / STRIKE | `<B>` / `<I>` / `<U>` / `<S>`（语义标签，不是 SPAN） |
| SUBSCRIPT / SUPERSCRIPT | `<SUB>` / `<SUP>` |
| HIGHLIGHT | `<SPAN class=highlight>`（**与 `TxScope2.putHighlight` 的降级形态同一形态**） |
| FONT_COLOR + `#ff0000` | `<SPAN style="color:#ff0000">` |
| BACKGROUND_COLOR | `<SPAN style="background-color:…">` |
| FONT_SIZE_UP / DOWN | `<SPAN style="font-size:larger|smaller">` |
| ALIGN_* | 块级 `<DIV ALIGN=left|center|right|justify>` |
| BULLET_LIST / NUMBER_LIST | `<UL><LI>…</LI></UL>` / `<OL><LI>…</LI></OL>` |
| INDENT / OUTDENT | `<DIV class=indent>…</DIV>`（outdent 去掉包住当前块的那一对） |
| HEADING_1/2/3、PARAGRAPH | `<H1>/<H2>/<H3>/<P>` 包住块 |
| INSERT_LINK | `<A HREF="…">选中文字</A>`（属性转义） |
| INSERT_IMAGE / INSERT_HR | `<IMG SRC="…">` / `<HR>`（光标处） |
| CASE_UPPER/LOWER/SENTENCE | 只改可见字符，标签原样 |
| CLEAR_FORMAT | 去掉区间内**整对**标签（见 3.3） |
| REMOVE_SPAN | 同上，只处理 `<SPAN>` |

选 `<B>/<I>/<U>/<S>` 而不是 `<SPAN style=…>` 的理由：
1. `reader/HtmlText.parseHtml` 已经识别这些语义标签 → 阅读器/预览立刻能渲染；
2. 与 EXTEST 正文已有的风格一致；
3. 字节更短。颜色 / 高亮 / 字号没有等价语义标签，只能 SPAN。

### 3.3 空选区 / CLEAR_FORMAT / 块级命令的确定性规则

- **空选区**（`end <= start`，或 `startChar = -1`）：行内命令插一对空标签（`<B></B>`），
  之后在光标处输入即带格式；块级命令无变化；INSERT_* 在光标处插入。
- **CLEAR_FORMAT**：区间两端各向外吃掉**紧贴的行内标签**（`<P><B>粗体</B>普通</P>` 选"粗体"时
  `<B>`/`</B>` 都算区间内 → 结果 `<P>粗体普通</P>`）；只删**整对都在区间内**的标签对
  （栈配对），跨边界的只删一半会破坏嵌套 → 保留。块级标签（P/DIV…）不会被误删。
- **块级命令**：先把选区扩到块边界 —— 起点 = 换行后 / 块级闭标签后 / 块级开标签后三者取最后，
  终点 = 换行前 / 下一个块级开标签 / 下一个块级闭标签三者取最早；再包块级标签。
  是「最小可用」实现：不替换已有的 `<P>`、不重排段落（见 §8）。
- **颜色 / URL 白名单**：颜色只接受 `#rgb/#rrggbb/#rrggbbaa` 或纯字母色名，其它返回 `null`
  （不写盘）；URL 做 `& " < >` 转义，避免注入。

---

## 4. `engine/Editor.kt` —— ComponentEditor

### 4.1 组件组布局（复用阶段 1 的 `data/Compon.kt`）

```
+0  u16 magic 0xD431     +2  u16 length（整组 4+length）
+4  i32 dummy（低字节 = 槽位号）  +8  u8 组件数 n   +9  u16 skip（实测 43）
+11 参数块 skip 字节（阅读点在 +23..+38）
+11+skip  n × 组件：+0 类型头 / +3 left / +5 top / +7 width / +9 height /
          +11 displayAt / +17 isFullHtml / +20 registryId
组件尺寸 = (类型头 >> 8) + 3（HTML 31 / Image 28 / Text 37 / …）
length = 11 + skip + Σsize - 4
```

### 4.2 增 / 删 = 重建组 + 平移后续 `+6`

```
replaceGroup(slot, pos, oldGroup, newSpecs):
  delta = 新组字节数 - oldGroup.span
  文件 = prefix(0,pos) + 新组 + suffix(pos+span..)
  所有 +6 > pos 的元素记录：+6 += delta      ← 同一次提交里写 ElementInfo.dat
  specs 为空：整组摘除，+6 -= span，本元素 +6 = -1

appendOrRebuild：没有组件组（+6 = -1）时在文件末尾 appendBlock（其他偏移天然不动）
```

实测断言（`EditorTest.addHtmlComponentRebuildsGroupAndShiftsLaterOffsets`）：
slot 2 加一个 HTML 组件 → `compon.dat 3861 → 3892`（+31），
slot 3..11 的 `+6` 全部 +31（2609/2779/2895/2980/3065/3235/3351/3436/3606），
slot 2 自己仍 2493；每个 `+6` 都能解析成组；`verifyTiling` 仍「tiled exactly」。
删 slot 4 的一个组件 → 3861→3830，slot 5..11 全 -31；
删 slot 2 唯一组件 → 3861→3776（整组 85B 摘除），`+6 = -1`，slot 3.. 全 -85。

### 4.3 改几何 / 排序 / displayAt = 原地覆盖

组件尺寸只由类型头决定，所以这些操作**组长度不变**：
`delta = 0` → 文件长度、元素 `+6`、`elements/*.HTM` 全部不动，只有组件记录里的 4 个 SmallInt /
1 个 Byte 变。测试里除了读 `components()`，还直接解析 `compon.dat` 原始字节验证（不是只改缓存），
并断言 `ElementInfo.dat` 与 `elements/2.HTM` **逐字节不变**。
几何值夹到 SmallInt（-32768..32767）；越界 position 返回 false 且不写盘。

### 4.4 ⚠ 为什么增删组件的写盘不走 `CollectionWriter.transaction { }`

`TxScope`（阶段 1，12 方法）与 `TxScope2`（阶段 2，9 方法）里**没有**「compon.dat / Text 注册表」
的写入原语；而增删组件天生是这些文件的**一次跨文件提交**：

```
info/compon.dat                （重建组 / 摘组）
info/ElementInfo.dat           （多个元素的 +6 平移）
registry/Text.{mem,rtx,lst,ptr}（新增 HTML 组件的正文成员）
elements/<slot>.HTM            （只有第一个 HTML 组件变了才同步）
```

拆成两个事务，第二个失败就会在磁盘上留下半套数据，与原版两阶段提交语义不符。
所以本类复用**与 `CollectionWriter` 完全相同**的提交层（`engine/Registry.kt` 的
[TxFiles] + `data/Commit.kt` 的 `TwoPhaseCommit`）：所有文件放进同一次 `.tmp → rename`；
块内抛异常 = `files.discard()`，磁盘一个字节不动 —— 与 `CollectionWriter.transaction` 逐条一致。

这不是新发明：阶段 2 的 `engine/KnowledgeStore.kt` 用同样的办法绕开同一个缺口（已记入其报告
Open 清单）。**建议阶段 4 在契约里补 `TxScope3`**：`putComponBytes(slot, data)`、`addText(slot, text)`
之类，本模块就能改回纯 `writer.transaction { }`（见 §9）。

正文格式化那条路径**仍然**走 `CollectionWriter.transaction { putBody }`（`TxScope` 原生支持），
测试第 6 条验证了这一点。

### 4.5 类型映射（`ComponentTypes`）

契约注释写的是「1=HTML 2=Image 3=Sound 4=Video 5=OLE」。1..4 与实测类型头一一对应；
5 在原版里没有可确认的 OLE 类型头，而 `data/Compon.kt` 明确解出了 Text/RTF/Spell/Shape，
所以 5..8 定义为 Text/Rtf/Spell/Shape，未知 → 0。增删时用**真实类型头**写回，映射只影响
`ComponentInfo.type` 的显示值，不影响字节。

### 4.6 接口返回值约定

`addHtmlComponent` / `addImageComponent` 返回**新组件在组内的位置（0-based）**，失败 `-1`（契约没写，
这里明确）；`remove/reorder/setGeometry/setComponentHtml` 返回 `Boolean`。
所有公开方法内部 `runCatching`，失败不抛异常、不写盘（测试 `failedComponentApiLeavesCollectionUntouched`
验证 SHA-256 不变）；`transaction` 本身不吞异常（测试用 `assertFailsWith` 验证回滚）。

---

## 5. 界面 `ui/editor/`

| 文件 | 内容 | 真数据路径 |
|---|---|---|
| `FormatToolbar.kt` | 两行工具条：B/I/U/S、上下标、H1-H3/¶、列表、缩进、字号、高亮、字色/底色、四种对齐、清除格式、去 SPAN、大小写、插入链接/图片/HR | `onCommand` → `EditorState.applyFormat` → `Formatter.apply` → `putBody` |
| `EditorPane.kt` | `EditorState`（唯一状态源）+ `EditorScreen`：槽位选择、工具条、**可编辑 HTML 源码区（600ms 防抖写回）**、渲染预览（`reader/ReaderView` 只读）、状态行 | 编辑 → `state.updateHtml` → 防抖 `flushIfDirty` → `save` → `putBody` → 重读 |
| `ComponentPanel.kt` | 组件列表（#序号 / 类型 / rid / 几何 / 显示面）+ 加 HTML / 加图片 / 删除 / 上移 / 下移 / 几何编辑 / 问题面/答案面；底部显示 `componPos`、`compon.dat` 字节数、`verifyTiling` 结果 | `CollectionComponentEditor` 的 8 个方法 |
| `LinkInsertDialog.kt` | 地址 + 显示文字，带「将写入：`<A HREF…>`」预览 | `state.insertLink`（有选区包装、无选区光标插入） |
| `EditorShotMain.kt` | 独立窗口截图入口（复制 EXTEST 到 `kt_runs/KT_J_SHOT_<pid>`，**绝不写原集合**） | — |

要点：
- **所有按钮都真的改数据**，不是空实现：每次成功写盘后状态行会显示「已写盘并重读校验」。
- 编辑框里的选区是 **HTML 的 UTF-16 下标**，喂给 Formatter 前用
  `FormatEngine.charOffsetOfHtmlIndex` 换成码点偏移（与 Extractor 同源）。
- 未落盘时右下角出现「● 未落盘 / 立即写盘」，可手动强制提交。
- 组件面板底部实时显示 `compon.dat` 字节数与铺满校验 —— 写坏组件组最快的肉眼判据。

---

## 6. 数据安全

- 所有测试/截图只在 `C:\sm19probe\kt_runs\KT_<name>_<pid>_<seq>_<nano>` 的唯一副本上做；
  `C:\supermemo\systems\` 只读（`TestFx.freshProbe` 只 `copyRecursively` 出去）。
- 不删 `build/`、不 `gradle clean`、不 git commit。
- 写含中文的文件全部用 write 工具 / Python（UTF-8），没用 PowerShell 重定向写源码。
- 每次写盘都是两阶段提交；回滚测试比对**整个集合**的 SHA-256 映射。

---

## 7. 测试

### 7.1 用例清单（`EditorTest.kt`，18 个用例）

| # | 任务书要求 | 用例 | 关键断言 |
|---|---|---|---|
| 1 | 读 EXTEST 组件列表 | `readsExtestComponentList` | slot2 = 1 个 HTML/rid 9/L100 T200 9700×9300/面255；slot4 = 2 个 HTML rid 2/8（面 255/223）；空槽/越界 → 空；`+6` 与探测值一致 |
| 2 | 加 HTML 组件 → 重读 + `+6` + 后续组偏移 | `addHtmlComponentRebuildsGroupAndShiftsLaterOffsets` | 3861→3892（+31）；新组 n=2/skip=43/新 rid=17/正文进 Text 池；slot3..11 全 +31；每个 `+6` 可解析；`tiling exactly` |
| 2b | 无组件元素加组件 | `addHtmlComponentToElementWithoutGroupAppendsAtEnd` | 3861→3946（末尾追加 85B 组），`+6=3861`，其他偏移不动；再加一个 → +31 |
| 3 | 删组件 → 数量 -1 + 后续偏移 | `removeComponentRebuildsAndShiftsLaterOffsets` | slot4 删第 0 个：3861→3830，slot5..11 全 −31；body 变成剩下的 rid 8；`.HTM` 同步 |
| 3b | 删到 0 个 | `removingLastComponentDropsTheGroupAndFixesOffsets` | 3861→3776（整组 85B 摘除），`+6=-1`，slot3.. 全 −85，body/`.HTM` 变空 |
| 4 | 改几何 → 重读字节一致 | `setComponentGeometryRoundTripsThroughRawBytes` | 原始 `compon.dat` 字节里的 L/T/W/H 都变；文件长度/`+6`/`ElementInfo.dat`/`.HTM` 全不变；SmallInt 夹取 |
| 4b | 排序 | `reorderComponentKeepsSpanAndOffsets` | rid 顺序变；长度/`+6`/`ElementInfo.dat` 不变 |
| 4c | 改组件正文 | `setComponentHtmlPointsTheComponentAtANewTextMember` | rid 9→17；body/`.HTM` 同步；组长度不变 |
| 5 | FORMAT：BOLD / 高亮 / 清格式 / 颜色 / 中文偏移 | `formatterWrapsInlineFormattingExactly`、`formatterUsesExtractorCharacterOffsetsForChineseAndEmoji`、`formatterHighlightAndColors`、`formatterClearFormatRemovesTags`、`formatterBlockCommandsInsertBlockTags` | 中文 `[2,4)`="世界"、emoji 1 码点；`class=highlight`；`color:#ff0000`；非法颜色→null；清格式只删行内整对；块级命令插 H1/UL/OL/DIV |
| 6 | 格式化 putBody 写盘 → 重读 == 返回值 | `formatThroughPutBodySurvivesReload` | `store.body(7)==formatted`；`elements/7.HTM == BodyToElementHtml(formatted)`；高亮状态可查 |
| 7 | 事务回滚 SHA-256 不变 | `editorTransactionRollsBackOnException`、`collectionWriterTransactionStillRollsBack` | 块内改 compon+Text+HTM 后抛异常 → **整集合 SHA-256 映射不变**、无 .tmp/.bak；`CollectionWriter.transaction` 同样 |
| 附加 | 失败不写盘 | `failedComponentApiLeavesCollectionUntouched` | 非法参数返回 `-1/false`，SHA-256 不变 |
| 附加 | 纯快照 / 类型映射 | `componentInfoIsAPlainSnapshot` | 两次读相等；`componentSize(HTML)=31`、`(IMAGE)=28` |

### 7.2 并发构建的坑（为什么单独跑）

阶段 3 有 4 个 agent 共用 `F:\Projects\逆向\kotlin\build\`。实测两种故障都撞上了：

1. **测试跑到一半，别的 agent 的 `gradle compileKotlin` 重写 `build/classes`** →
   测试出现 `NoClassDefFoundError: com/supermemo/engine/CollectionStore`。
   第一次官方 `run-tests.ps1` 跑出「67 passed / 89 failed」，**连没改过的 reader 测试都全挂**
   —— 是环境竞态，不是代码问题。
2. 改用私有 `build_j/` 后，**Gradle 的 stale-output 清理**也会跨 buildDir 删旧输出
   （项目 `.gradle` 状态是共享的）：另一个 agent 的普通构建把 `build_j/classes/kotlin/main` 删了。

最终方案（可复现、稳定）：
- 私有构建：`C:\sm19probe\j_build.gradle`（init script 把 `layout.buildDirectory` 指到 `build_j/`）
  + `--project-cache-dir C:\sm19probe\j_pcache`（Gradle 状态也隔离）；
- 编译成功后**立刻把 class 快照**到 `C:\sm19probe\j_classes\`（仓库外的稳定目录）；
- 测试脚本 `C:\sm19probe\run-tests-j.ps1` 从快照跑，测试类清单仍从 `run-tests.ps1` 动态读。
- 共享 `build/` 一个字节不动；`build_j/` 验证完已删除（不进仓库）。

### 7.3 结果（最终代码，2026-12-03 20:34 / 官方入口 20:40）

```
① 隔离构建（build_j + 独立 project-cache，class 快照到 C:\sm19probe\j_classes）
  compileKotlin       BUILD SUCCESSFUL
  compileTestKotlin   BUILD SUCCESSFUL
  run-tests-j.ps1     280 passed / 0 failed（24 个测试类）

② 官方入口（共享 build/，与阶段 1/2 完全一致的方式）
  gradle compileKotlin compileTestKotlin   BUILD SUCCESSFUL（2m2s）
  powershell -File run-tests.ps1           ===== TOTAL: 280 passed / 0 failed =====

明细：230 项原有测试全绿（无退化）+ 阶段 3 新增 50 项
      （PriorityQueue 11 / SettingsRegistry 10 / WebPlan 11 / **Editor 18**）
  data.Real48Test 10 … engine.EditorTest 18（全部 PASS）
```

> 坑的记录：并发构建期间有两次运行被别的 agent 的 Gradle 构建打断（class 文件被重写/清理，
> 连没改过的 reader 测试都报 class-not-found）。最终在「没有别的 agent 构建」的窗口里，
> 官方 `run-tests.ps1` 一次跑通 280/280；本模块的代码没有引入任何退化。
> 若之后再遇到 class-not-found，先确认是否还有并发 gradle 在跑，而不是怀疑测试代码。
>
> `run-tests.ps1` 里本模块只加了一行 `com.supermemo.engine.EditorTest`；
> 其余 3 个测试类是 K/L/M 模块自己加的。

---

## 8. 已知偏差 / 限制清单（重要，逐条可核对）

| # | 偏差 | 影响 | 证据/位置 |
|---|---|---|---|
| 1 | **格式不写组件 format 结构**，改成正文 HTML 里插标签 | 与原版集合做字节 diff 一定不同；原版的 format 工具条状态读不到 | `Formatter.kt` 头注释、本报告 §3.2 |
| 2 | **加/删组件是原地重建组**（原版 AppendBlock 留孤儿组） | 组件组更紧凑（无孤儿），但字节/偏移分布与原版不同；**行为等价**（`+6` 正确、tiling 精确） | §4.2；原版策略见 `COMPONENT_TEMPLATE_WIRING_REPORT.md` §2.1 |
| 3 | 删到 0 个组件：本实现把整组从文件摘除（文件变小）；原版是 `+6=-1` 且 `compon.dat` 不动 | 字节不同，语义等价 | `removeComponent` 测试 |
| 4 | 加 HTML 组件会**新建 Text 成员**并把组件 rid 指过去；原版菜单动作是先加 rid=0 的空组件 | 打开原版能看到正文；原版是空白组件 | `addHtmlComponent` |
| 5 | `displayAt` 默认按契约给的 `0`；原版单组件用 `255` | 新建组件的显示面字节不同 | `Compon.GEO_SINGLE` 是 255，这里 `copy(displayAt=参数)` |
| 6 | 块级命令是**包**块级标签，不替换已有 `<P>` | 可能出现 `<p><H1>…</H1></p>` 这种嵌套；浏览器/阅读器能渲染 | §3.3 |
| 7 | `CLEAR_FORMAT` 只删**整对都在区间内**的标签；跨边界的保留 | 极端嵌套下清不彻底（宁少删不写坏） | `removeTagsIn` |
| 8 | 空选区的行内命令插一对空标签；原版切换「输入时的格式状态」 | 工具栏在光标处的行为不同 | §3.3 |
| 9 | 预览不渲染 `class=highlight` / 颜色（reader 只映射语义标签与链接） | 数据是对的，只是预览样式少 | `reader/HtmlText.parseHtml` |
| 10 | 组件组平移后**没有**同步媒体注册表成员 `+22`（`fileSlot/componPos`） | EXTEST 里 Text 的 `+22` 是槽位号不是偏移、Image 族为空，实测不受影响；**但若某集合把 componPos 存在 +22，会陈旧**（未验证） | probe 输出 §2 |
| 11 | 一个组件组被多个元素共用时，删到 0 个只会把「当前元素」的 `+6` 置 -1 | EXTEST 无此情况；共享组属异常数据 | `replaceGroup` |
| 12 | 槽位 > 255 的元素不能新建组件组（组头 dummy 低字节限 255） | 返回 -1，不写盘 | `ComponCodec.buildBlock` 的 require |
| 13 | `ComponentInfo.type` 的 5..8 定义为 Text/Rtf/Spell/Shape（契约注释猜的是 OLE） | 只影响显示值，不影响字节 | §4.5 |

---

## 9. 给 lead 的建议

1. **把编辑器接进主窗口**：`ui/editor/EditorScreen(store, initialSlot)` 是自足的整屏 Composable，
   在 `MainScreen` 加一个「编辑」视图/菜单项即可（`ui/` 不归本模块，没动）。
2. **阶段 4 补 `TxScope3`**（可选但推荐）：`putComponBytes(slot, data)` / `addTextMember(slot, text)`。
   有了它，`CollectionComponentEditor` 可以改成 `writer.transaction { }`，
   与 `KnowledgeStore`（阶段 2 的同一缺口）一起收口。
3. **原版字节保真**需要先逆向组件 format 结构（`+11..+27` 那段）。
   在没解出之前，格式化只能保持现降级形态；本模块已在代码和报告里标明。
4. `run-tests.ps1` 已追加 `EditorTest`；若 lead 合并时数组顺序变化，注意保留这行。

---

## 10. 复现命令

```powershell
# 1) 编译（共享 build/；4 个 agent 同时在跑时建议用私有 build_j）
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'

# 2) 全量测试（官方入口）
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 3) 本模块私有构建 + 测试（避免与其它 agent 抢 build/）
& $g --init-script C:\sm19probe\j_build.gradle compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File C:\sm19probe\run-tests-j.ps1

# 4) 截图/演示（独立窗口，只在 EXTEST 副本上操作）
& $g --init-script C:\sm19probe\j_cp.gradle compileKotlin printRuntimeCp --no-daemon --offline '-Pkotlin.incremental=false'
$cp = (Get-Content C:\sm19probe\j_runtime_cp.txt -Raw -Encoding UTF8).Trim()
& java -cp $cp com.supermemo.ui.editor.EditorShotMainKt 7 demo
```

---

## 11. 截图（`C:\sm19probe\shots_kotlin\`）

| 文件 | 内容 |
|---|---|
| `j_editor_format.png` | 工具条 + HTML 源码（`<B><SPAN class=highlight>AAA</SPAN></B> first paragraph…`）+ 渲染预览（AAA 加粗）+ 组件面板（`componPos=3034`、`compon.dat 3861 字节`、`tiled exactly: 35 groups cover all 3861 bytes, 0 residue`）+ 状态行「演示：BOLD + HIGHLIGHT → Formatter → putBody 写盘 → 重读验证通过 · 可见 74 字 · 高亮=true」 |
| `j_editor_component_add.png` | 点「加 HTML」之后：组件列表 1→2 个（#1 HTML rid=19）、`compon.dat 3861 → 3892 字节`、`tiled exactly: 35 groups cover all 3892 bytes, 0 residue`、状态行「已添加 HTML 组件：组内位置 1（compon.dat 与 ElementInfo 同一次提交）」 |
| `j_editor_link_dialog.png` | 插入链接对话框：HREF 输入、显示文字、实时「将写入：`<A HREF="https://">…</A>`」预览、取消/插入 |

三张图都是在 `C:\sm19probe\kt_runs\KT_J_SHOT_<pid>` 的 EXTEST 副本上跑出来的；
`C:\supermemo\systems\` 全程只读。

---

## 12. 验收对照

- [x] `compileKotlin` + `compileTestKotlin` 通过（**共享 `build/` 官方方式** 2m2s；私有 `build_j/` 也过）
- [x] 新增 `EditorTest` 18 项全绿；**官方 `run-tests.ps1`：280 passed / 0 failed**，原有 230 项无退化
- [x] `ComponentEditor` 8 方法全部真实写盘（含 `+6` 平移修正、tiling 校验）
- [x] `Formatter` 全部 `FormatCommand` 有实现；偏移与 `Extractor` 同源（中文/emoji 已验）
- [x] 四个 UI 文件全部接真数据路径（Formatter → putBody；ComponentEditor）
- [x] 事务回滚：整集合 SHA-256 不变（两个提交层都验）
- [x] 报告增量完成（本文件）；截图 3 张
- [x] 未改 `core/**`、`data/**`、其它模块文件、`build.gradle.kts`；`run-tests.ps1` 只加一行
- [ ] 待 lead：把 `EditorScreen` 接进主窗口（`ui/` 不归本模块）
- [ ] 可选（阶段 4）：补 `TxScope3` 写原语，让组件编辑也走 `writer.transaction`

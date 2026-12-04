# KOTLIN_TREE_MENU — Contents 知识树右键菜单（Kotlin 迁移版）

> 任务：在 Kotlin 版的知识树（`ui/ContentsPanel.kt`）上加右键上下文菜单，并让每一项真的能用。
> 权威结构以 `sm19src/units/uContents.lfm` 的 `PopupMenu1` 为准（82 项 / 57 可见 / 25 隐藏），
> 不用早期任务书里“猜测的”菜单。实现代码只落在四个授权文件里：
> `ui/ContentsPanel.kt`、`ui/tree/TreeContextMenu.kt`、`engine/TreeOps.kt`、`test/.../TreeOpsTest.kt`。
> 另按任务约定在 `run-tests.ps1` 的测试数组末尾追加了一行。

---

## 1. 交付物

| 文件 | 作用 |
|---|---|
| `src/main/kotlin/com/supermemo/ui/tree/TreeContextMenu.kt` | 自绘右键菜单：`Popup` + 绝对像素定位 + `▶` 子菜单 + 应用内剪贴板 `TreeClipboard` |
| `src/main/kotlin/com/supermemo/engine/TreeOps.kt` | 树操作引擎：新建/改标题/复制粘贴/退役/学习/推迟/修复/移动/文件夹/导出 |
| `src/main/kotlin/com/supermemo/ui/ContentsPanel.kt` | 右键检测、菜单项装配、对话框、快捷键、树字号、视图根 |
| `src/test/kotlin/com/supermemo/engine/TreeOpsTest.kt` | 9 组验收测试（真集合副本） |
| `run-tests.ps1` | 测试数组末尾追加 `com.supermemo.engine.TreeOpsTest` |

**没有改**：`core/**`、`data/**`、`engine/` 下除 `TreeOps.kt` 以外的文件、
`ui/` 下除 `ContentsPanel.kt` 以外的文件（`AppController.kt`、`MainScreen.kt` 是 lead 的）、
`reader/**`、`tools/**`、`build.gradle.kts`、`audit/**`。

---

## 2. 构建与测试

```powershell
cd F:\Projects\逆向\kotlin
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

结果：**474 passed / 0 failed**（基线 465 = 435 + fsrs-core 19 + fsrs-fit 11；`TreeOpsTest` 新增 9 项）。

---

## 3. 菜单结构（逐项对照 uContents.lfm / uContents.pas）

### 3.1 可见右键菜单

> `Caption` 来自 LFM；快捷键是 Delphi `TShortCut` 解码后的值。

| 菜单项（含快捷键） | Pascal 处理器 | 本实现的行为 |
|---|---|---|
| New → Item | `MIAddItemClick` | `TreeOps.createChild(parent, type=1)`，建 Topic/Item 记录 + contents 末子 + priority.sub + 文本池，一次两阶段提交 |
| New → Topic | `MIAddTopicClick` | 同上 `type=0` |
| New → Add child | `MIAddElementClick` | 原版取工具栏当前类型；本实现弹类型选择（Topic/Item/Task/Concept），再 `createChild` |
| New → Insert sibling (Ins) | `MIInsertElementClick` | 新建同父级同类型元素，再改 contents prev/next 把它插到选中元素之后（根则插成第一个子元素） |
| New → Duplicate (Alt+D) | `MIDuplicateClick` | `TreeOps.duplicate`：同类型 + 正文，标题加 ` (copy)`，插到源元素之后 |
| New → Folder | `MIFolderClick` | `createChild(parent, type=4 Concept, title="New folder")` |
| View → Element (Shift+Enter) | `MIViewElementClick` | 展开祖先链 + 选中 + `LazyColumn.animateScrollToItem` 滚到可见 |
| View → Branch | `MIViewBranchClick` | 收集 `branchSlots`（自己 + 全部子孙），弹只读列表，点击跳转（**降级**：`BrowserScreen` 没有“指定槽位集合”入参，见 §4） |
| View → Descendants (Ctrl+Space) | `MIViewDescendantsClick` | `descendants()` → 同上的只读列表 |
| View → Selection | `MIBrowseSelectionClick` | 当前树是单选，所以只有当前槽位；弹列表（**降级**同上） |
| View → Children | `Children1Click` | `reader.childrenOf()` → 只读列表 |
| View → Map | `MIViewAsMapClick` | `DialogWindow` 内嵌已有 `ui/concept/ConceptMap.kt` 的 `ConceptMapPanel(controller)` |
| View → Parent (Ctrl+Up) | `MIGotoParentClick` | `TreeOps.parentOf()` → 选中 + 展开滚动 |
| View → First child | `MIFirstChildClick` | `childrenOf().first()` |
| View → Last child (Ctrl+Down) | `MILastChildClick` | `childrenOf().last()` |
| View → Collapse (Ctrl+Alt+Enter) | `MICollapseClick` | 切换当前节点展开/折叠 |
| Rename | `MIRenameClick` | 输入框 → `TreeOps.rename`（`putTitle`）→ **重读标题**校验，不一致就报失败 |
| Copy | `MICopyClick` | `TreeOps.copySubtree` 存 `TreeClipboard`（完整子树快照；原版只写纯文本） |
| Paste | `MIPasteClick` | `TreeOps.pasteSubtree`：新槽位、标题加 ` (copy)`、contents 挂链；剪贴板空则灰显 |
| Delete | `DeleteClick` | 二次确认 → `retire(slot, wholeBranch=true)`（`+1=2`，逻辑退役，非物理删除；可在浏览器找回） |
| Move (Ctrl+Shift+V) | `MIMoveElementClick` | 输入目标父槽位 → `TreeOps.moveTo`：detach + insert（拒绝移进自己的子树） |
| Learn (Ctrl+L) | `LearnClick` / `MILearn2Click` | 有子树时先问「只处理这个 / 整个分支」；`Commands.queue` 等价（reps/interval=0、state=pending、排到 `priority.sub` 队尾） |
| Dismiss (Ctrl+D) | `MIDismissElementClick` | 分支级确认 → `retire`（`+1=2`） |
| Search → Find | `FindClick` | 打开已有 `ui/browser/FindDialog.kt`（`DialogWindow`，范围全部） |
| Search → Find next (F3) | `Findnext1Click` | 从当前槽位后循环按标题/正文找下一个，命中即跳转 |
| Search → Search branch (Ctrl+F) | `MISearchBranchClick` | 打开 `FindDialog`，`Search.Scope.SUBTREE`（当前子树） |
| Concept → Create (Ctrl+K) | `MIConvertToConceptClick` | `TreeOps.convertToConcept`：元素记录 `+0=4` |
| Concept → Set root | `MIMakeRootClick` | 原版是 `DispatchAction`（未实现）；本实现把**本窗口**视图根改成该槽位（只影响树，不写集合） |
| Concept → Set hook | `MIMakeHookClick` | 原版是 `DispatchAction`（未实现），`collection.ini` 无可写键；本实现只弹只读说明，不伪造落盘 |
| Export → Transfer elements (Ctrl+Shift+T) | `MITransferClick` | 原版是 `DispatchAction`（未实现）；本实现弹 Open 说明（不假做） |
| Export → Document | `MIExportDocument1Click` | 选目录 → 写 `contents_tree.txt`（slot/level/title 大纲，UTF-8 BOM，`ExportTreeText` 口径） |
| Export → Q&A text file | `QAtextfile1Click` | 选目录 → 分支内 **Item** 导出 `Q:` / `A:` 纯文本（正文 CR/LF 单行化） |
| Export → XML (F8) | `MIExportXMLClick` | 选目录 → 复用 `engine/Exporter.kt`，`format="xml"`，分支含子孙 |
| Export → HTML | `MIExportHTMLClick` | 选目录 → 复用 `Exporter`，`format="html"`，每个元素一个页面 |
| Export → Source code | `ExportSourceCodeClick` | 选目录 → 每元素正文原样放进一个 `source-branch.html`（转义后 `<pre>`） |
| Export → Subset | `MISaveAsSubsetClick` | 输入名字 → 写 `<集合>/subsets/<name>.sub`，**4 字节小端 int32 槽位数组**（与 `uRotateForm` 读取口径一致） |
| Export → Learning data | `MIExportLearningClick` | 选目录 → 分支内元素的 `RepetitionHistory.dat` 行导出 CSV（39 字节记录逐字段） |
| Tools → Name node | `MINameNodeClick` | 与 Rename 同一条 `putTitle` + 重读校验 |
| Tools → Regroup in folders | `MIRegroupInFoldersClick` | `R15Folders(flatten=true)`：先把已有 Concept 文件夹的子元素提回父级，再按标题首字母建 `Folder X` 并移入 |
| Tools → Arrange in folders | `MIArrangeFoldersClick` | `R15Folders(flatten=false)`：不 flatten，直接按首字母分组 |
| Tools → Random test (F11) | `RandomTestClick` | 从分支里随机取一个槽位并跳转（原版处理器就是 `GoToSlot`，不是学习会话） |
| Font | `MIFontClick` | 原版 `FontDialog`；本实现输入字号 9–24，写 `ExtrasPrefs["tree.fontSize"]`，只影响树显示（**降级**：没有字体族/字重，见 §4） |
| Process branch> | `MIProcessBranchClick` | 原版弹 `ProcessMenu`（LFM 里那个空 `>`）；本实现弹子菜单：Learn all / Dismiss all / Repair all / Postpone all |
| Close (Ctrl+F4) | `MICloseClick` | 原版是 `Hide` 整个 Contents 窗口；本实现清掉视图根覆盖并回到 `controller.rootSlot`（无独立窗口可隐藏） |

### 3.2 隐藏的 Invisible 菜单（快捷键，不在右键菜单显示）

| Invisible 项 | 快捷键 | Pascal 处理器 | 本实现 |
|---|---|---|---|
| Inv: Copy | Ctrl+Ins | `MICopyClick` | 复制子树快照（同 Copy） |
| Go to | Ctrl+G | `Goto1Click` | 输入槽位号 → 展开 + 选中 |
| Link member | Ctrl+Shift+K | `Linkmember1Click` | 弹说明（右栏「链接」页已能查看/增删；树内选成员对话框未做，Open） |
| Repetition History | Ctrl+Shift+H | `RepetitionHistory1Click` | 弹历史对话框（`statsStore.historyOf`） |
| Show Ancestors | Ctrl+Shift+X | `ShowAncestors1Click` | 选中父元素（`AncestorsBar` 已常驻显示祖先链） |
| Web import | Ctrl+Shift+A | `Webimport1Click` | `controller.webImportVisible = true` |
| Inv: Priority | Alt+P | `InvPriority1Click` | 切到 `MainView.QUEUE` |
| Inv: Escape | Esc | `EscapeClick` | 关菜单 / 关输入框 |

> 其余 Invisible 项（Count Burden / Done / El Params / Execute repetition / Paste / Postpone / Review all）是内部命令或属于其它菜单，未绑定。  
> 快捷键只在**知识树面板获得焦点时**生效（点树行会 `requestFocus`），不会抢阅读器的键盘操作。

---

## 4. 降级与已知偏差（逐条说明）

1. **View → Branch/Descendants/Selection/Children 没进真浏览器筛选。**  
   `ui/browser/BrowserScreen.kt` 是 `ui/` 下非授权文件，且它没有“指定槽位集合”的入参（`BrowserState` 只有 4 个筛选档 + 标题 query）。
   为不改别人的文件，本实现收集完槽位后弹**只读分支列表**，点击行跳树。数据是真的（`TreeOps.branchSlots/descendants/childrenOf`），只是展示壳不是 BrowserScreen。
2. **Learn 不是“启动学习会话”。**  
   原版 `LearnClick` 调 `LearnSessionStart`；本实现按任务书的数据层口径做 `Commands.queue`（= `queueElement`），元素进 `priority.sub` 队尾。要启动会话可在队列/学习栏里做（学习会话 UI 已存在，不归本文件改）。
3. **Duplicate 标题加 ` (copy)`。**  
   `uContents.pas` 的 `MIDuplicateClick` 原样复制标题；任务书要求加后缀，故按任务书。类型/正文一致。
4. **Delete 没有 `info/smops.undo.dat` 撤销栈。**  
   原版 `DeleteDialog` → `smelementops` 逻辑删除 + 写 undo 文件；本实现只做任务书要求的 `+1=2` 退役（可在浏览器找回），没有实现 undo 文件格式，报告记为 Open。
5. **Font 只有字号。**  
   Compose Desktop 没有原生 `FontDialog`；`ExtrasPrefs` 只存 `tree.fontSize`。字体族/粗斜体未做。
6. **Set hook / Transfer elements 是 Open。**  
   两个 Pascal 处理器都是 `DispatchAction('...')`，sm19src 里没有实现，`collection.ini` 也没有可写 hook 键；本实现不猜格式，只弹说明。
7. **Template 相关未进右键菜单。**  
   权威 LFM 的可见 `New` 菜单没有 `From Template`（模板在隐藏的 `MITemplate` 顶层菜单里）。`TreeOps.createChild(..., templateId)` 仍支持把 `+61` 写成模板成员号，但**不复制模板结构**（`TxScope` 没有模板写入口；`Importer` 报告里也把 `applyTemplate` 记为未接）。Task/Concept 类型通过 `New → Add child` 的类型选择器可达。
8. **contents 写操作绕开 `CollectionWriter.transaction`。**  
   `TxScope`（契约冻结）没有 contents 行写原语。`Move` / `Insert sibling` / `Repair branch` / `Arrange folders` 用**同一个提交层** `TxFiles`/`TwoPhaseCommit` 对 `info/contents.dat` 做原子替换，然后 `CollectionStore.reloadFromDisk()`；失败时原文件不动。元素/文本/队列/调度字段仍然全部走 `writer.transaction { }`。
9. **`repairBranch` 只能修“链上可达”的节点。**  
   沿 first/next 链重建 parent/first/last/prev/next、`+25` 直接子数、`+21` 子孙总数；如果兄弟的 next 指针被写坏导致某节点不可达，没有第二份层级数据可以找回（原版同样不可能）。
10. **分支级 Learn/Dismiss 的确认按钮顺序**：`confirmButton` = 只处理这个，`dismissButton` = 整个分支。和原版“只有一个 Dismiss”不同，这是任务书要求的分支级询问。
11. **Postpone branch** 用 `PostponeService.plan(..., jitterSeed=null)`（不加抖动、模拟口径），`dilute=true` 让未到期元素也参与；原版真推迟会叠 §2.7 抖动。写 `+16/+34/+49/+53/repetitions/workload`。
12. **New → Folder 的标题**固定 `New folder`（原版同）；`Regroup/Arrange` 建的文件夹标题 `Folder <首字母>`（原版 `Folder ` + letter）。

---

## 5. 关键实现细节

### 5.1 右键检测（不用 ContextMenuArea）

`ContentsPanel.TreeItemRow` 用：

```kotlin
.pointerInput(row.slot) {
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            if (event.type != PointerEventType.Press) continue
            if (event.button != PointerButton.Secondary) continue
            val p = event.changes.first().position
            val win = coords?.localToWindow(p) ?: p
            event.changes.forEach { it.consume() }
            onContextMenu(row.slot, win.x.toInt(), win.y.toInt())
        }
    }
}
```

`tree/TreeContextMenu.kt` 自己实现 `PopupPositionProvider`（点击点像素 → `Popup` 坐标，越界夹进窗口），子菜单用同一个 Popup 内的第二列，避免“父菜单关闭把子菜单一起带走”的焦点问题。
菜单模型：`ContextMenuItem(label, shortcut, enabled, separatorBefore, hint, children, onClick)`；`onClick: (() -> Unit)?`。

### 5.2 树操作（engine/TreeOps.kt）

- `createChild(parent, type, title, templateId=-1): Int?` — `createElement` 建记录 + contents + 队列；
- `createSibling(afterSlot, type, title): Int?` — 建完再 `moveTo` 插到源元素后面；
- `duplicate(slot, suffix=" (copy)")`；
- `rename(slot, newTitle): Boolean` — 提交后**重读**比较；
- `copySubtree(slot): SubtreeSnapshot` / `pasteSubtree(parent, snap, suffix): List<Int>`；
- `retire(slot, wholeBranch): Int` / `learn(slot, wholeBranch): Int`；
- `repairBranch(slot): Int` / `postponeBranch(slot, delayPercent): Int`；
- `setConcept(slot, conceptSlot): Boolean` / `convertToConcept(slot): Boolean`；
- `moveTo(slot, targetParent, beforeSlot=-1): Boolean`；
- `descendants(slot)` / `branchSlots(slot)` / `parentOf(slot)` / `findInBranch(slot, term, startAfter)`;
- 导出：`exportDocumentText/Html`、`exportQaText`、`exportSourceCode`、`exportLearningCsv`、`saveSubset`。

所有会抛异常的写路径在 UI 层用 `try/catch` 转成状态栏错误；`TreeOps` 的布尔/计数返回在 UI 里逐项判断，不吞错。

### 5.3 应用内剪贴板

`ui/tree/TreeContextMenu.kt`：

```kotlin
object TreeClipboard {
    var snapshot by mutableStateOf<TreeOps.SubtreeSnapshot?>(null)
        private set
    fun put(s: TreeOps.SubtreeSnapshot) { snapshot = s }
    fun clear() { snapshot = null }
}
```

存完整子树（类型/标题/正文/children），不是系统文本剪贴板；状态栏提示“已复制 N 个元素”。

### 5.4 子菜单位置（bug 修复记录：分隔符空标签项）

**现象**：用户截图里右键 `Tools` 的子菜单**下漂约 3 行**，没有和 `Tools` 这一行对齐；`Export`（前面分隔符更多）偏得更明显。

**根因**：菜单里的分隔符是**独立空标签项**：

```kotlin
ContextMenuItem("", separatorBefore = true)
```

而 `TreeContextMenu.kt` 算子菜单 Y 时把每个前置项都当成一整行：

```kotlin
// ❌ 旧算法：分隔符也 +25dp，再 +7dp 线
var top = 4.dp
for (i in 0 until index) {
    top += 25.dp
    if (items[i].separatorBefore) top += 7.dp
}
```

但 `MenuColumn` 渲染纯分隔项时只画 7dp 的线，然后 `return@forEachIndexed`，**不占 25dp 行高**：

```kotlin
if (item.separatorBefore) { 画 7dp 线 }
if (item.label.isEmpty() && item.separatorBefore) return@forEachIndexed
```

所以**每个分隔符都多算 25dp**。`Tools` 前面有 3 个分隔符 → 多 75dp ≈ 3 行，正好对上用户截图。

**修法**（已合入）：

```kotlin
var top = 4.dp
for (i in 0 until index) {
    val it = items[i]
    val pureSeparator = it.label.isEmpty() && it.separatorBefore
    if (pureSeparator) {
        top += 7.dp                  // 只有分隔线，不占行
    } else {
        top += 25.dp                 // 普通行
        if (it.separatorBefore) top += 7.dp
    }
}
openTop = top
```

同时子菜单用 `Modifier.offset(y = openTop)` 定位（不要用 `localToRoot` 测量：Compose Desktop 的 `Popup` 是独立图层/独立窗口，
`localToRoot` 拿到的是主窗口坐标，会把子菜单整体往下漂）。**Y 累加时必须跳过纯分隔符的 25dp 行高。**

**复验截图**（屏幕抓取，非 PrintWindow）：

| 文件 | 验证点 |
|---|---|
| `v_submenu_new.png` | New（前面 0 个分隔符）子菜单顶边与 New 行对齐 |
| `v_submenu_view.png` | View（0 个）对齐 |
| `v_submenu_export.png` | Export（前面 4 个分隔符）对齐，不再下漂 |
| `v_submenu_tools.png` | **Tools（前面 3 个分隔符）对齐 —— 用户报的位置** |

> 这些图用 `C:\sm19probe\capture_tree_menu.ps1` 生成：`SetCursorPos + mouse_event` 在菜单项上点击后，
> 用 `CopyFromScreen` 抓**整个屏幕区域**（`Popup` 是独立窗口，`PrintWindow(主HWND)` 抓不到它）。

---

## 6. 测试（TreeOpsTest.kt，9 组）

| # | 用例 | 断言 |
|---|---|---|
| 1 | `createChildBuildsAllFourElementTypesAsLastChild` | Topic/Item/Task/Concept 四种类型正确；都在父元素子链里；活元素数 +4；contents 自检通过 |
| 2 | `renameIsVerifiedByReReadingTheTitle` | 改中文标题后当场重读一致；重新 `CollectionStore.open` 再读仍一致（真落盘） |
| 3 | `copyAndPasteRebuildTheWholeSubtree` | 快照 3 节点；粘贴后新子树 3 节点、标题带 ` (copy)`、正文保留、contents 链正确、活元素 +3 |
| 4 | `retireWholeBranchMarksEveryElementAsRetired` | 分支内 3 个元素 `+1=2`，分支外兄弟不变，活元素数不变（逻辑退役） |
| 5 | `learnMovesTheElementToTheQueueTail` | 元素进 `priority.sub` 且在队尾；state=0、reps=0、interval=0 |
| 6 | `descendantsReturnsDepthFirstOrderForThreeLevels` | 深度 3 树：`descendants(a)=[b,c]`、`descendants(b)=[c]`、`descendants(c)=[]` |
| 7 | `repairBranchRebuildsBrokenCountsAndSiblingPointers` | 人为破坏 `+25/+21/lastChild/parent/prev` 后 verify 失败；修复后 verify 通过，子链/计数恢复 |
| 8 | `postponeBranchOnlyTouchesElementsInsideTheBranch` | 分支内元素 `+16` 变大；分支外元素仍为 1 |
| 9 | `failedTransactionLeavesEveryCollectionFileByteIdentical` | 事务块内 `putTitle` 后抛异常：整个集合 SHA-256 快照完全一致，无 `.tmp/.bak` |

测试夹具：`C:\sm19probe\kt_runs\KT_KT_TREE_<pid>_<seq>_<nano>`（唯一临时副本；`TestFx.freshProbe`）。绝不写 `C:\supermemo\systems\`。

---

## 7. 截图

目录：`C:\sm19probe\shots_kotlin\`

| 文件 | 内容 |
|---|---|
| `k_tree_menu.png` | **右键菜单展开**（New / View / Rename / Copy / Paste / Delete / Move / Learn / Dismiss / Search / Concept / Export / Tools / Font / Process branch / Close） |
| `k_tree_menu_new.png` | New ▶ 子菜单展开（Item / Topic / Add child / Insert sibling / Duplicate / Folder） |
| `k_tree_new_topic.png` | 真点 New → Topic 后的结果：树里多出 `New topic`，状态栏 `New → Topic：槽位 13`，活元素 12→13 |
| `k_tree_copy_raw.png` | Copy 真的执行：状态栏 `已复制 11 个元素` |
| `k_tree_base.png` | 未开菜单的基线 |
| `v_submenu_new.png` | 复验：New 子菜单与 New 行对齐 |
| `v_submenu_view.png` | 复验：View 子菜单与 View 行对齐 |
| `v_submenu_export.png` | 复验：Export（4 个前置分隔符）对齐 |
| `v_submenu_tools.png` | **复验：Tools（3 个前置分隔符）对齐，修复“下漂 3 行”** |

截图过程：用 `C:\sm19probe\capture_tree_menu.ps1` 启动 `com.supermemo.MainKt`（`SM_COLLECTION=C:\sm19probe\KT_MENU_SHOT_1`），
`SetCursorPos + mouse_event` 在树行上发右键，再 `CopyFromScreen` 截主窗口。**不写 `C:\supermemo\systems\`**。

---

## 8. 测试结果

命令（同 §2）执行结果：

```
  PASS  data.Real48Test                                   10
  ...
  PASS  engine.FsrsTest                                   19
  PASS  engine.FsrsFitTest                                11
  PASS  engine.TreeOpsTest                                 9
  ===== TOTAL: 474 passed / 0 failed =====
```

- 基线（lead 口径）：435 + fsrs-core 19 + fsrs-fit 11 = **465**
- 本任务新增：**TreeOpsTest 9 项，全绿**
- 合计 **474 passed / 0 failed**；`compileKotlin`、`compileTestKotlin` 均 BUILD SUCCESSFUL。
- 运行日志：`C:\sm19probe\tree_tests.log`；编译日志：`C:\sm19probe\tree_compile5.log`、`tree_test_compile.log`。
- 子菜单 Y 修复（§5.4）后**复跑**：`474 passed / 0 failed`，日志 `C:\sm19probe\tree_tests_after_submenu_fix.log`。

UI 运行时烟测（截图 `k_tree_new_topic.png` / `k_tree_copy_raw.png`）：
- 右键 → New → Topic：新元素落盘，槽位 13，活元素 13，树刷新；
- 右键 → Copy：状态栏 `已复制 11 个元素`（子树快照进 `TreeClipboard`）。

> 注：截图时窗口四周的 8px 不可见边框/背景已裁掉。  
> 子菜单第一版用 `localToRoot` 量行位置，Popup 在独立图层里拿到的是主窗口坐标，导致子菜单下漂一行；已改为**确定值**（卡片 4dp + 每行 25dp + 分隔线 7dp）+ `Modifier.offset`，截图与点击命中一致（`k_tree_new_topic.png` 就是点 New→Topic 的实拍）。

---

## 9. Open / 下一步

1. `BrowserScreen` 增加 `slotsFilter: List<Int>?` 入参后，View → Branch/Descendants/Children/Selection 可真正切浏览器筛选（当前是只读列表）。
2. `TxScope` 增加 contents 行写原语后，`moveTo/createSibling/repairBranch/arrangeFolders` 可回到 `writer.transaction` 内（当前用同一提交层直写 `contents.dat`）。
3. `DeleteDialog` 的 undo 栈（`info/smops.undo.dat`）格式未解，当前只有 `+1=2` 退役。
4. 模板应用（`smelwindtmpl` / `+61` 结构复制）没有写入口，`TreeOps.createChild` 只写模板成员号。
5. `Set hook` / `Transfer elements` 原版 `DispatchAction` 未实现，保持 Open。

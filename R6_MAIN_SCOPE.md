# R6：主窗口 `uSMMain` 集合级 + 元素级菜单接线（agent-35）

- 仓库：`F:\Projects\逆向\sm19src`，分支 `feature/android-m0-m1`，基线 `95f3f9f`
- 只改了 `units/uSMMain.pas`（`git diff --numstat`：+2398 / −101，5573 → 7323 行）
- 编译：`C:\lazarus\lazbuild.exe sm19.lpi` → **绿**（0 error；唯一 warning 是既有的
  `uElWind.pas(4327) Comment level 2`，不是我引入的）
- `DispatchAction(` 计数：**213 → 142**
- `--menuselftest`：**RESULT: ALL PASS**（FAIL 0 条；`unwired-sweep 139 个 tag=0 菜单项全部 Click 过，异常 0 个`）

---

## 1. 真实现了哪些（72 个 handler）

### A 组：随机学习 / 随机子集（6）

| handler | 真实动作 |
|---|---|
| `MIRandomizeClick` | 读 `info/priority.sub`（int32 数组），Fisher–Yates 洗牌后经 `smpriority.SMPWriteQueue` 写回（带成员校验） |
| `MIRandomizePendingClick` | 只把 `reps = 0` 的成员在 `priority.sub` 里的位置互相打乱，其余成员原位不动 |
| `MIRandomLearningClick` | 随机取一个 pending 元素显示（`DoRandomPick('pending')`）并打开 Learn 窗口（`DoLearn`） |
| `MIRandomLeechesClick` | 筛 `Lapses >= 5` 的 Item（`LearnStateOf` 从历史统计），随机显示一个 |
| `MIRandomSubsetClick` | `OpenDialog` 选 `subsets/*.sub` → 按 int32 成员表读子集 → 随机显示一个活元素 |
| `MIRandomNodeClick` | 分支 = Contents 树当前选中节点（`Contents.Tree.Selected.Data`），遍历树收集该子树活元素随机显示；Contents 没开时退化为「当前元素所在分支」 |

### B 组：重置类（4，全部先弹 Yes/No 确认）

| handler | 真实动作 |
|---|---|
| `MIResetFIClick` | `info/ElementInfo.dat` 每条活元素记录 `+48`（u8 FI）:= 10；两阶段落盘 |
| `MIResetFIPriorityClick` | `+48` := 10，并重建 `info/priority.sub`：保留队列里仍活的部分（相对顺序不变）、丢弃失效 id、缺失活元素按槽位顺序补到队尾 |
| `MIResetRepetitionHistoryClick` | **同时**做两件事：所有活元素 `+40`（最后一条历史行号）:= 0，然后把 `info/RepetitionHistory.dat` 清成 0 字节（先清 +40 再清文件，失败时不会留悬空行号） |
| `MIResetAvgRepetitionTimeClick` | 清空 `stats/time.dat`（4B/天 int32）与 `stats/time.tim`（12B/条） |

### C 组：导入导出（4）

| handler | 真实动作 |
|---|---|
| `MIExportRepHistoryClick` | `info/RepetitionHistory.dat`（39B/条）→ CSV：`element,repetition,lapses,when,grade,type,when_raw`（when 给可读时间 + 原始 double，导入可精确还原），走 `SaveDialog` |
| `MIExportLearningClick` | `collection.ini` 的 `[Learning]` / `[Algorithm]` 原样导出 + 元素清单 CSV `slot,type,title,reps,interval,af,priority,fi,historyIndex`（priority = 在 `priority.sub` 里的位置） |
| `MIImportRepHistoryClick` | 读回 `MIExportRepHistory` 产出的 CSV（严格校验 id 活着 / grade 1..12 / when 合理），以最后一条现有记录为模板追加 39B 记录，并把每个元素 `+40` 指到它最后一行 |
| `MIImportLearningClick` | 读回导出文件的 `[Learning]` key=value，写 `collection.ini`（**只写该集合 ini 里已存在的键**，不往配置里塞新键） |

### D 组：状态/视图开关（5）

| handler | 真实动作 |
|---|---|
| `MIStatusBarClick` | `.lfm` 里没有 `TStatusBar`，运行时按需建一个真实的 `TStatusBar` 并显示/隐藏；开关存 `sm19mainmenu.ini [MainMenu] StatusBar`，启动时由 `R6ApplyStatusBarState`（FormCreate）恢复，状态栏文字跟集合/元素走 |
| `MIEditingModeClick` | `smelwindcomp.ElWindSetMode(ElWind, 'editing')`，把元素窗口组件切到编辑模式 |
| `MIFoldersClick` | `SelectDirectory` 选文件夹 → 逐个数 `*.txt` 走 `smimport.ImportQAInto` 真的建 Q/A 元素，报告扫描/新增数 |
| `MIFavoritesClick` | `sm19mainmenu.ini [Favorites]` 收藏列表（当前集合自动登记）+ 编号选择 → `LoadCollectionRoot` 真的打开集合 |
| `MIInvisibleWorkloadClick` | 隐藏快捷键项（Ctrl+Alt+W）→ 打开 Workload 窗口（与 Toolkit > Workload 同一入口） |

### E 组：打开窗口 / 弹出菜单（5）

| handler | 真实动作 |
|---|---|
| `MIElementMenuClick` | 弹元素窗口真实的 `ElWind.ElementMenu`（`TPopupMenu.PopUp`） |
| `MIComponentMenuClick` | 弹 `ElWind.ComponentMenu` |
| `MIContentsMenuClick` | 必要时先 `ShowContentsWindow`，再弹 `Contents.PopupMenu1` |
| `MIBrowserMenuClick` | 弹当前 `Browser.PopupMenu1`；浏览器没开时明确提示（不假装） |
| `MIRegistryMenuClick` | 建一个**非模态** `TRegistryForm`（真实窗口）并弹它的 `PopupMenu1` |

### F 组：格式工具栏（25）+ G 组：格式杂项（9）

全部经 `smactivectx.RunFormatCommand` → `smelwindfmt.ElWindFmtRun`（uElWind 每次
`ShowElement` 都把「集合 + 槽位 + @ElWindFmtRun」发布进 `smactivectx`）：

- F：`BoldButtonClick`(bold)、`ItalicButtonClick`(italic)、`UnderlineButtonClick`(underline)、
  `SubscriptClick`(sub)、`SuperScriptClick`(sup)、`AlignLeftClick`(align-left)、
  `AlignCenterClick`(align-center)、`AlignRightClick`(align-right)、
  `AlignmentButton1Click`(align-cycle)、`BulletsClick`(bullet-list)、`NumbersClick`(number-list)、
  `IndentClick`(indent)、`OutdentClick`(outdent)、`FontButtonClick`(font-dialog)、
  `ColorButtonClick`(font-color)、`FontColorButtonClick`(font-bg)、`FontUpButtonClick`(size-up)、
  `FontDownButtonClick`(size-down)、`SpellButtonClick`(spell-check)、`ApplyHighlighterClick`(font-bg)、
  `ChooseHighlighterClick`(font-color)、`Hyperlink1Click`(style-link)、`MIHyperlinkClick`(style-link)、
  `IgnoreTextClick`(plain-text)、`Lexicon1Click`(style-edit)
- G：`MICapitalizeClick`(case-sentence)、`Transliterateall1Click`(case-lower)、`RTFButtonClick`(rtl)、
  `HTMButtonClick`(parse-html)、`TextButtonClick`(plain-text)、`FilterRTF1Click`(clear-format)、
  `MIEditTextClick`(style-edit)、`MIEditTextsClick`(style-editfile)、`MIFontClick`(font-dialog)

### H 组：阅读点（6）

`SetReadPointClick` / `Setreadingpoint1Click` → `MISetReadPointClick`；
`GoToReadPointClick` / `Gotoreadpoint1Click` → `MIGoToReadPointClick`；
`ClearReadPointClick` / `Clearreadpoint1Click` → `MIClearReadPointClick`。
全部走 `smelwindedit.ElWindEditRun`，真实读写 `info/compon.dat` 组件参数块的
`+24 Start / +28 Length / +30 Component / +35 ScrollTop`。

### I 组：学习/阅读命令（8）

- `Cloze1Click` → `ElWind.CurrentSelection` + `smcloze.ClozeElement`（真的建挖空子元素）
- `Extract1Click` → `ElWind.CurrentSelection` + `smextract.ExtractElement`（真的建摘录子元素）
- `Done1Click` / `Drill1Click` / `Forcerepetition1Click` / `Jumpinterval1Click` / `Shifttolater1Click`
  → `smelwindlearn.LearnAction`（`LRN_ACT_DONE` / `_DRILL` / `_REPEAT` / `_RESCHEDULE` / `_LATER_TODAY`）
- `Swap1Click` → `smelwindedit.EdSwapQA`（`MISwapClick` 命令）

### 共享实现（新增在 `uSMMain` 里）

`R6InfoPath / R6StatsPath / R6LoadBytes / R6CommitBytes`（两阶段 `.r6tmp` 落盘）、
`R6ReadIntFile / R6WriteIntFile / R6LoadElementTable / R6SaveElementTable / R6LiveSlots`、
`R6Shuffle / R6Confirm / R6ActiveCollSlot / R6FormatCommand / R6EditCommand /
R6LearnCommand / R6PickAndShow / R6DoExtract / R6DoCloze / R6ApplyStatusBarState /
R6RefreshStatusBar / WiredAction`。
每个新 handler 开头都是要求的形式：

```pascal
if SuppressActions > 0 then
begin
  WiredAction(Sender, '<handler>');   { 保留调用点 }
  Exit;
end;
```

## 2. 保留 `DispatchAction` 的（14 个）+ 原因

| handler | 原因 |
|---|---|
| `MIRandomizeDrillClick` | 「final drill 队列」在本版是内存会话（`LearnSessionStart(drill=True)`），没有磁盘队列文件可重排 |
| `MIRandomDismissedClick` | 118 字节记录里没有已确认的 dismissed 标志位（本版 Dismiss 只是把 interval 推后），无法可靠筛「已忽略」元素 |
| `MIRandomTestsClick` | `.lfm` 里是 **Toolkit > Random test 子菜单的父项**（有 9 个子项），`BuildMenuExtras.ClearContainer` 已清 OnClick，点父项展开下拉是既有行为，handler 不可达 |
| `MIResetMatricesClick` | `alg17/` 三个矩阵（StabilityIncrease 74088B / FirstInterval 127008B / Recall 37044B）的「理论默认值」**未解**：出厂 StabilityIncrease 是模型生成表，需要一个未污染参考集合才能定标；按任务书要求不瞎填 |
| `MISortOptionsClick` | 同 `MIRandomTestsClick`：Learn > Sorting 子菜单父项，ClearContainer 已处理 |
| `MIFileClick` / `MIViewClick` / `MIToolsClick` | 顶级菜单容器，ClearContainer 已清 OnClick；点它们只展开下拉（LCL 里给父项调 PopUp 不成立，`TMenuItem` 没有该方法） |
| `RememberExtractClick` / `ScheduleExtractClick` / `ScheduleExtract1Click` / `RememberClozeClick` / `ScheduleClozeClick` / `TaskExtractClick` | 「对刚摘录/挖空出来的子元素做 Remember / Schedule / Task」这一步在 `smelwindlearn`、`smcommands`、`smextract` 里都没有对应实现（`uElWind` 同名 handler 也还是占位），缺依赖 |

## 3. 空事件数

```
(Select-String -Path 'units\uSMMain.pas' -Pattern 'DispatchAction\(' -Encoding UTF8).Count
→ 142        （基线 213）
```
说明：72 个 handler 的占位调用被替换，同时新增的 `WiredAction` 自身保留一处
`DispatchAction(Sender, AHandler)` 调用点（约定要求），所以净减 71。

## 4. 验证

### 编译
```
F:\Projects\逆向\sm19src> C:\lazarus\lazbuild.exe sm19.lpi
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
(1008) 412 lines compiled, 2.0 sec, 3747856 bytes code, 460084 bytes data
（0 error；唯一 warning 是既有的 uElWind.pas(4327) Comment level 2）
```

### 菜单自检
```
副本 C:\sm19probe\R6_FINAL（EXTEST 拷贝 + R6_FINAL.Kno），
sm19.exe --open=C:\sm19probe\R6_FINAL --menuselftest=...
exit code = 0
PASS  unwired-sweep  139 个 tag=0 菜单项全部 Click 过，异常 0 个
RESULT: ALL PASS
FAIL 计数 = 0
```
`--menutable` 统计：tag1(wired)=190、tag3(container)=15、tag2(added)=11、tag4(real)=2。
新增 handler **故意没有**加进 `MarkWired`（tag 仍为 0），这样 `unwired-sweep` 仍然把
全部 **139** 项点一遍（每个都先过 `SuppressActions` 守卫后立刻返回），tag=0 项数不减少。

### 功能验证（真实前后 diff，副本都在 `C:\sm19probe\R6_*`）

**(1) `MIResetFI`**（先把副本的 `+48` 改成 15 制造工作量）
```
CHANGED \info\ElementInfo.dat   before=D5E3444167DD419C06C9A9E0BB2B0D87|1534
                               after =B3954B2D2043C9954B6ADDA916D031F6|1534
逐字节：只有 +48 变了。+48 = [10×11, 15, 15]
→ 11 个活元素 15→10；槽位 12/13 是死槽（TitleId<0），按「活元素」口径不动
```

**(2) `MIResetRepetitionHistory`**
```
CHANGED \info\RepetitionHistory.dat  before=35667CA7...|585   after=D41D8CD9...|0
CHANGED \info\ElementInfo.dat        before=B021D56F...|1534  after=D6B9F147...|1534
+40 前：[0,4,5,6,7,8,9,10,11,12,13,0,0]  → 后：[0,0,0,...]（10 个非零全清零，10 字节变化）
```

**(3) `MIResetAvgRepetitionTime`**
```
CHANGED \stats\time.dat   before=475ABB03...|36    after=D41D8CD9...|0
CHANGED \stats\time.tim   before=C3719163...|144   after=D41D8CD9...|0
```

**(4) `MIResetFIPriority`**（副本里把队列做成脏的 `[8, 999, 2, 10]`）
```
CHANGED \info\priority.sub     before=8E7E25D0...|16  after=16042B5D...|44
priority.sub 后：[8, 2, 10, 1, 3, 4, 5, 6, 7, 9, 11]
→ 丢弃失效 id 999；保留 8/2/10 的相对顺序；缺失的活元素 1,3,4,5,6,7,9,11 按槽位顺序追加
CHANGED \info\ElementInfo.dat   +48 同时 15→10（11 个活元素）
```

**(5) `MIStatusBar`**（开关持久化）
```
运行前 sm19mainmenu.ini 只有 [Layout1]；
一次 --menuclick=MIStatusBar 后新增：
[MainMenu]
StatusBar=1
再跑一次 → StatusBar=0（真实 toggle + 持久化）
```

**(6) `MIInvisibleWorkload`**：枚举进程窗口出现标题 `Workload Calendar`（真实窗口）。

**(7) `MIRandomNode`**：
```
runtime log: menu: Random test - branch -> random slot 2 out of 1 (branch of element 2)
nav log:     show slot=2 ...（元素窗口真的跳过去）
```

**(8) 格式命令通道（F/G 组）**：
```
sm19comp.log:  fmt installed runtime Text menu (31 items) on ElWind
sm19runtime.log: menu: Capitalize -> fmt "case-sentence" ok=False [slot=3 coll=C:\sm19probe\R6_V_FMT fmt-runner=yes]
```
`fmt-runner=yes` + 正确的 slot/coll 证明 `smactivectx` 接缝拿到的是**当前元素**，
命令真的进了 `smelwindfmt.ElWindFmtRun`（`ok=False` 的原因见下「意外发现 1/3」）。

## 5. 意外发现

1. **`smelwindfmt.FmtIsBodyCommand` 的白名单漏了 `case-lower` / `case-upper` / `case-sentence`**
   （`FmtApplyToBody` 里其实已经实现）。所以 `MICapitalizeClick`、`Transliterateall1Click`
   以及 uElWind 自己的 `MICaseCapitalizedClick` / `MITransliterat…` 现在都会返回 False
   （日志 `未知的格式化命令：case-sentence`）。修它要改 `smelwindfmt.pas`，不在本轮范围。
2. **EXTEST 的 contents 自检不过**：`contents: 13 rows, 1 root(s), 15 check(s), 1 error(s)
   / ERROR row 13: parent=7 but it is not in that parent child chain`。
   因此 `Extract1Click`/`Cloze1Click` 在 EXTEST 副本上会失败（`Extract FAILED: contents
   self-check failed`）——这是集合数据本身的问题，uElWind 工具栏的 Extract 同样会失败。
3. EXTEST 的元素正文里有**嵌套未闭合**的 `<SPAN class=extract>` / `<SPAN class=clozed>`，
   所以 `clear-format` 报「正文没有变化（formatting removed）」，格式命令在这份数据上
   观察不到文件 diff（命令本身走通了）。
4. **容器项的双重身份**：`MIFile/MIView/MITools/MIRandomize/MIRandomTests/MISortOptions`
   在 `.lfm` 里既有 `OnClick` 又有子项，运行期被 `BuildMenuExtras.ClearContainer` 清掉，
   所以这 6 个 handler 从 UI 上不可达（点父项展开下拉才是既有行为）。它们的空实现
   我按「不假做」保留。
5. **`--menuclick=` 用的是组件名而不是 handler 名**：`MIResetFIClick` 对应组件 `MIResetFI`，
   `Extract1Click` 对应 `Extract1`，`Clearreadpoint1Click` 对应 `Clearreadpoint1`…
   我的验证脚本第一版就是因为用了 handler 名而一直在点空（日志
   `menuclick: MIResetFIClick not found`）。
6. **uSMMain 其实早就能直接用 `ElWind`**（它的 interface `uses` 里就有 uElWind，
   而 uElWind 只在 implementation 段 uses uSMMain，FPC 允许这种实现段环）。
   所以「uSMMain 反向 uses uElWind 会成环」这个前提不成立；但 `smactivectx` 仍是
   更干净的接缝，元素级 47 个 handler 全部走它 + `ElWindEditRun`，没有引入新的
   interface 环（给 `uBrowser` 加进 implementation uses 也编译通过）。
7. **`stats/` 里的文件名**与任务书的写法一致（`time.dat` 36B = 9 天 × 4B；
   `time.tim` 144B = 12 条 × 12B），重置后都是 0 字节。
8. `--menuselftest` 的 `tag=0` 数（139）是「tag=0 **且** OnClick 已绑定」的项数，
   和 `--menutable` 里 tag=0 的 234 项不是一回事（后者含分隔符/无 OnClick 的项）。
9. 正常打开一个集合时程序自己会重写 `collection.ini`（`TIniFile` 语义：段之间补空行），
   所以功能验证的 diff 里 `collection.ini` 总会变一次 —— 与 handler 无关。

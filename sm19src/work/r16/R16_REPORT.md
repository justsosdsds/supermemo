# R16：uBrowser / uRegistryForm 收尾 + 三个小对话框

基线 `e2d7f07`。只改了 5 个文件（`units/uBrowser.pas`、`units/uRegistryForm.pas`、
`units/uConceptSelectBox.pas`、`units/uMsgDialog.pas`、`units/uTargetDlg.pas`），
`.lfm` / `sm19.lpi` / 别的 `.pas` 一个字节没动。

| 文件 | 起点 DispatchAction | 现在 | 真实现 |
|---|---|---|---|
| uBrowser.pas | 37 | **5** | 31 |
| uRegistryForm.pas | 31 | **11** | 19 |
| uConceptSelectBox.pas | 12 | **1** | 11 |
| uMsgDialog.pas | 12 | **0** | 12 |
| uTargetDlg.pas | 11 | **0** | 11 |
| 合计 | 103 | **17** | 84 |

## 1. 验证

```
C:\lazarus\lazbuild.exe sm19.lpi
  (9015) Linking F:\Projects\逆向\sm19src\sm19.exe
  (1008) 928 lines compiled, 3.6 sec, 4665936 bytes code, 463588 bytes data
  （之前一次全量：62985 lines compiled, 12.4 sec）

.\sm19.exe --open=C:\sm19probe\R16_M2 --menuselftest=work\r16\menuselftest_final2.txt
  PASS  unwired-sweep  139 个 tag=0 菜单项全部 Click 过，异常 0 个
  RESULT: ALL PASS

.\sm19.exe --browser=C:\sm19probe\R16_B3 --browser-selftest=work\r16\browser-selftest_final2.txt --browser-exit=1
  lines=219  PASS=122  FAIL=0
  # result: 0 FAIL
```

> 构建期间两次被兄弟 agent 的并发编辑打断（`uElDataWind.pas` 找不到 `ElementTypeName`、
> `uAncestors.pas` 一个 Fatal），都不是我的 5 个文件；等它们落定后 `lazbuild` 绿，
> 上面的自检是在**最后一个绿构建**上跑的。
> 注意：`--browser-selftest` **不是幂等的** —— 它自己会写 `info\priority.sub`
> （Save pending）和 `temp\browser-*`，所以在同一个集合上跑第二次会出现
> 3 个 priority 相关的 FAIL。每次都要用新的集合副本（`R16_B3` 就是这样）。
> 之前 122 PASS 的记录也是在一次性副本上跑的。

## 2. 每个文件真实现了什么

### uMsgDialog.pas（12 → 0）
- `SetContent/MessageDialog` 的文本、标题、图标（`Bevel1` 上运行期画 TImage：i / ! / X / ?）
- `OkClick`→mrOk、`YesClick`→mrYes、`NoClick`→mrNo、`AllClick`→mrAll、`CancelClick`→mrCancel
  （`TToolButton` 没有 ModalResult 属性，所以在各自 OnClick 里写 `Self.ModalResult`）
- `CopyClick` → 标题+正文真的进剪贴板（`Clipboard.AsText`）
- `SearchClick/HelpClick/InfoClick/ReportClick/EMailBtnClick` → `OpenURL`/`mailto:`
  （`MsgDialogQuiet=True` 时只记日志，探针用）
- `FormKeyDown` → Enter 默认钮、Esc 取消、Y/N = Yes/No，处理完吞键
- `ApplyButtons` 按 `Buttons` 集合真的显示/隐藏 11 个 TToolButton
- 查过全工程：除 `smactions` 的 `'message'` 键和 `sm19.lpr` 的 uses，**没有别的单元调用
  TMsgDialog**；所以补了 `class function MessageDialog(...)` 供以后调用。

### uTargetDlg.pas（11 → 0）
- `ListBox2` = 集合里全部活元素（contents.dat 树序 + registry\Text 标题）
- `ChooseAnotherClick`(Add) → 加进 target 列表并写 `info\targets.ini`
- `DeleteTargetClick` → 先 `MessageDlg` 确认再删并重写 ini
- `OKClick` → `TargetSlot` + mrOk；`ListBox1DblClick` → 选 target 直接 mrOk
- `ListBox1Click/ListBox2Click` → RichEdit1 真预览（类型/Reps/Interval/AF/正文）
- `MISearchClick`/`SearchEditKeyPress` → 按标题真筛；`InvSearchO1Click` → 已记忆元素正文全文检索
- `FormKeyPress` → Esc 取消 / Enter 确定 / Ctrl+S 聚焦搜索框
- `FormCreate/FormShow/FormActivate` → 载入集合、回填复选框、刷新标题

### uConceptSelectBox.pas（12 → 1）
- 真读 `registry\Concept.*` 四件套（mem 30B / rtx / lst 8B 节点 / ptr），
  在 `PaintBox1` 上自绘列表（运行期挂 OnPaint）
- `Edit1Change` 真筛（大小写无关子串）、`Edit1KeyDown` 上/下/Enter/Esc、
  `Edit1KeyPress` Enter/Esc、`FormKeyDown` Esc/Enter/上/下/F5
- `PaintBox1MouseDown` 命中测试选行、`PaintBox1DblClick` 选中并 mrOk
- `CloseBtnClick` mrCancel；`FormClose` 兜底 mrCancel
- `ViewBtn` → 用元素窗口打开该 concept 对应元素（Type=4、标题同名）
- `ReviewConceptGroupBtn` → concept 元素整棵分支写成 `subsets\concept-<名字>.sub`
- `TransferBtn` → `smelementops.MoveElement` 把当前元素真的移到 concept 元素下
- `LinkConcept` → 真的写 Concept 注册表：`.lst` 链尾追加元素槽位（8B 节点），
  mem 的 useCount(+0) +1、lstRelated(+18) 指链头；`RegWriteFamily` 只写变了的文件
- `HookBtn` → 打开 concept 链上最后一个元素
- `AnchorBtn` → **保留 DispatchAction**（默认 concept 存哪没证据）

### uBrowser.pas（37 → 5）
- `FormKeyDown`：F5 刷新、Enter 打开当前行、Delete 删除选中、Esc 关闭
- `InvApplytemplate1Click` → `ApplyTemplateToSelection`
- `InvCloseClick` / `InvDone1Click` → 关浏览器
- `InvCommander1Click` → TCommanderDlg；`InvPlan1Click` → TPlanDlg；
  `InvShowAncestors1Click` → TAncestors；`InvTasklist1Click` → TTaskManager；
  `InvElParam1Click` → TElParamDlg（`SetParamTarget` 已带目标）
- `InvCountBurden1Click` → 从元素记录算 Σ(1/interval)（Item/Topic 分开），
  和 `stats\burden.dat / itemburden.dat / topicburden.dat` 对照
- `InvDismiss1Click` → interval 写 1000（近似 dismissed，报告里说明）
- `InvExecuterepetition1Click` / `InvReviewall1Click` → 开复习窗口（后者先全选）
- `InvGoto1Click` → 按槽位号跳转并选中
- `InvImpose1Click` / `InvShift1Click` → 选中元素 interval 设为/平移 N 天（写 +16）
- `InvTitle1Click` → `smelementops.RenameElement`（真写 registry\Text）
- `InvTransfer1Click` → `MoveElement` 把选中元素移到新父元素下
- `Nextcomponent1Click` → `smelwindcomp.ElWindSelectNextComponent` 切元素窗口组件
- `SleepChart1Click` → TSleepForm
- `SynchClick` → 浏览器滚到元素窗口当前元素（反向同步）
- `ToolButton8Click` → 缩略图开关：把 `elements\<slot>.<ext>` 的图片装进 ThumbCanvas
- `MIChildFilterClick` → 打开 `TElementFilter`（Root 传对），确定后把它写出的
  subsets\<filter>.sub 载入浏览器（fmSubset）
- `MIDismissedClick` → 过滤 interval ≥ 1000（**近似**，记录里没有 dismissed 标志）
- `MIExportDocumentClick` → 导出**本版格式** HTML（标题/树/正文摘要，UI 和日志都写明）
- `MIExportasXMLClick` → 导出**本版格式** Q&A XML（`<qa slot type reps interval af>`
  里 question=标题、answer=正文）
- `MIRepetitionsGraphClick` → 读 RepetitionHistory.dat，按 +25 的新间隔分 9 档，
  Canvas 画 640×400 柱状图存 `browser-repetitions-graph.bmp`（+25 未完全确认）
- `MISearchAndReplaceClick` → `TMyReplaceDlg.OpenCollection(浏览器根)` 后再接线，
  集合对齐；确定后刷新
- `MITotalKnowledgeClick` → Σ R（当前）与 Σ 0.9^((elapsed+30)/S)（30 天后预测）、
  已记忆条数、平均 FI，并读 stats\retention.dat / total.dat 对照
- `MIProcessBrowserClick` → 子菜单容器（Caption 带 `>`），只留调用点不弹框

### uRegistryForm.pas（31 → 11）
- `BrowseBtnClick` → 勾选成员链上的元素并集写 `subsets\reg-<族>-users.sub` 再开浏览器
- `CheckBtnClick` / `UnCheckBtnClick` → 勾选/未勾选成员号写
  `subsets\registry\<族>-sel-N.sub`（int32 成员号，本版格式）
- `ViewButtonClick` → 成员链第一个元素 + 该链写子集 + 开浏览器
- `MISelectedSubsetClick` → 切 rvSelected（只显示勾选成员）
- `MIMatchToSubsetClick` → 读 subsets\<name>.sub，成员链相交即勾选并切视图
  （probe：16 行 → 9 行）
- `SubSetClick` → 在 `subsets\registry` 的本族子集间循环并按其成员号过滤
- `SuperSetClick` → 回整族（rvAll）
- `MIRecoverClick` → 从 mem+rtx 重建 `.ptr`（活成员号按文本字节序排；只写 .ptr）
- `MIReplaceClick` → 查找/替换本族全部活成员文本：rtx 追加新记录 + mem 的
  offset/len 指过去 + ptr 重排（真写盘，先确认；probe 改了 11/16 个成员）
- `MINormalizeURLsClick` → http(s) 成员的小写 scheme/host、去首尾空白/结尾标点
- `MIPasteOverClick` → 剪贴板文本覆盖勾选成员（静默模式用 RegAutoText）
- `MIUTF8codesClick` → 列出成员名的 UTF-8 字节 + 码点
- `MIViewReferenceClick` → 读 registry\Reference.*，找与成员链相交的引用并显示
- `PopupMenu1Popup` → 按族/选择状态真的改菜单项 Enabled
- `InvPopup1Click` / `MIEditMenuClick` / `ModeButtonClick`（.lfm 里没这个控件）/
  `RightPanelClick` → 容器/无动作，只留调用点，不弹占位框

## 3. 保留 DispatchAction 的（17 个）与原因

uBrowser（5）：
- `InsertPictureClick` —— 给所有元素加图片组件要元素生成管线（compon.dat 追加组件组 +
  改 +6 componPos + Image 注册表成员 + 拷 elements 文件），未重建
- `Linkmember1Click` —— Link 族活记录 linkType=0、判活看 rtxOffset，写入口径没实测证据
- `Savedrill1Click` —— 「final drill 队列」存哪个文件没有证据
- `MIGoNeuralClick` / `MITransferClick` —— 没有 neural 引擎 / 跨集合复制元素管线未重建

uRegistryForm（11）：
- `Button1Click`（&Neural）/ `GoNeuralBtnClick` / `MIGoNeuralClick` —— 无 neural 引擎
- `MIAddPredefinedClick` —— 原版预定义模板库内容未知
- `MIApplyFilterClick` —— `.FLT` 格式未解
- `MIEditTranslationClick` / `MISelectUntranslatedClick` —— 翻译存储未解
- `MIExternalizeClick` / `MIInternalizeClick` —— filespace/二级存储策略未解
- `MIGenerateCollectionClick` —— 元素生成管线未重建
- `MIGenerateImageReferencesClick` —— 引用映射未解

uConceptSelectBox（1）：`AnchorBtnClick` —— 默认 concept 存哪没证据
（`registry\concept.dat` 是 65 字节的统计块，不是可写的名字）。

## 4. 证据（`work\r16\r16probe.exe`，跑在一次性副本 `C:\sm19probe\R16_S`）

```
RESULT: ALL PASS (0 failure(s))   # 31 个断言
PASS  msgdlg-icon  1 TImage drawn over Bevel1
PASS  msgdlg-CopyClick  clipboard="Probe title
Save the pending queue now?"
PASS  msgdlg-key-Esc  ModalResult=2 key-after=0
PASS  targetdlg-Add  ListBox1 rows=1, info\targets.ini -1 -> 22 bytes
PASS  targetdlg-preview  RichEdit1 lines=5
PASS  concept-filter  Caption="Concepts 0/1" after filtering
PASS  concept-LinkConcept  member 1 chain 1 -> 2, Concept.lst 8 -> 16 bytes
PASS  concept-LinkConcept-mem  Concept.mem 30 -> 30 bytes (useCount patched in place)
PASS  registry-CheckBtn  subsets\registry\*.sub 0 -> 1 file(s)
PASS  registry-MIRecoverClick  Text.ptr 64 -> 64 bytes; entries=16
PASS  registry-MIReplaceClick  first Text member "EXTEST..." -> "eQXXTeQXST..."
PASS  registry-MIMatchToSubsetClick  rows 16 -> 9 after matching subsets\learn.sub
PASS  browser-MIRepetitionsGraphClick  browser-repetitions-graph.bmp = 768054 bytes
PASS  browser-MIExportasXMLClick  browser-qa.xml = 2495 bytes
PASS  browser-MIExportDocumentClick  temp\browser-document.html written
```

产物：`C:\sm19probe\R16_S\browser-repetitions-graph.bmp`、
`browser-qa.xml`、`subsets\registry\Text-sel-1.sub`、`info\targets.ini`。

## 5. 意外发现

1. **Concept 族的活记录 linkType 也是 0**（不是 Text 族的 3）。LINK10 的
   `registry\Concept.mem` 第一条：use=1, linkType=0, rtxOff=1, rtxLen=18, lstRelated=1。
   用 `RegIsLiveMember(..., False)` 判活会一个成员都看不到 —— 我在
   `uConceptSelectBox` 里改成 `True`（rtxOffset 判据）后才有列表。
   `uBrImp.PickConcept` 仍用 `RegIsLive`（linkType<>0），看起来是同一个坑（不在我文件里）。
2. **TRegistryForm.FormCreate 里的 `RegInitFromCommandLine` 会重置 `RegAuto*`**，
   自动化开关必须在窗体建好之后再设，否则静默/自动确认失效（探针第一次就是因此卡在
   确认框上）。
3. **`--browser-selftest` 不是幂等的**：它自己会写 `info\priority.sub`（Save pending），
   同一集合上重跑会出现 3 个 priority 相关 FAIL（与本次改动无关）。
4. `registry\concept.dat`（小写）65 字节 = 14 个 int32 + 一个 double(5.0) 的统计块，
   不是默认 concept 的存储。
5. `TToolButton` 没有 `ModalResult` 属性（不是 TButton）；消息框按钮的结果只能在
   OnClick 里写 `Self.ModalResult`。

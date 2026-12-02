# D-3 零散小窗体收尾：21 个空事件真实现 + 11 个文件确认本来就干净

日期：2026-12-03 · 工程：`F:\Projects\逆向\sm19src` · 基线 `e2d7f07` · 本轮**未 commit**
改动文件：13 个 `.pas`（见 §1）· 新增：`tools/testd3.pas`、`tools/build_testd3.cmd`、
`tools/patch_d3_*.py`（补丁脚本，可复现）· 证据：`work\d3\*`

---

## 0. 一页结论

| 指标 | 数值 |
|---|---|
| 本轮真实现的空事件 | **21 个**（第一组 10 + 第二组 11） |
| 确认「只有 `WiredAction` 自身、无需改动」的文件 | **9 个**（第二组 8 + 一个只有注释命中的自检） |
| 按「不造假」原则保留 `DispatchAction` 的 handler | **4 个**，都在 `uBrImp.pas`（见 §3） |
| 22 个文件的 `DispatchAction(` 调用点 | 21 个文件各 **1 处**（全部在各自 `WiredAction` 里）+ `uBrImp` **5 处**（1 + 4） |
| `lazbuild sm19.lpi` | **exit 0**，`(9015) Linking ...\sm19.exe` |
| `--menuselftest` | **`RESULT: ALL PASS`**，`139 个 tag=0 菜单项全部 Click 过，异常 0 个`，69 PASS / 0 FAIL，进程 exit 0 |
| 功能验证 | `tools\testd3.exe`：**53 项 PASS / 0 FAIL / RESULT: ALL PASS**（`work\d3\testd3_report.txt`） |
| 新 handler 是否进 `MarkWired` | **没有**（tag=0 仍是 139，与基线一致） |
| `.lfm` | **一个字节都没改**（`git status --short units | grep lfm` = 空） |
| `{$R *.lfm}` | 13 个改过的单元各 **1 处**，全部保留 |

---

## 1. 逐文件状态（22 个）

### 第一组：10 个单事件小窗体 —— **全部是真没接的 handler，10 个都接了**

先核实过：这 10 个文件改动前 `WiredAction` 出现 **0** 次，那一处 `DispatchAction`
就是 handler 本体（不是 `WiredAction` 内部）。所以没有「本来干净」可跳过的。

| 文件 | 改前 | 做了什么（真实现） |
|---|---|---|
| `uAlignDlg.pas` | 1 个 `OKClick` 占位 | 对**元素窗口当前元素的组件组**真做对齐/等距/居中 + 宽高统一到最小/最大；直接原地补丁 `compon.dat` 组件记录 `+3/+5/+7/+9`，`.d3tmp` 两阶段落盘，只有字节真变才写。新增 `ApplyAlignmentFor(root, slot)` 供 UI/脚手架共用 |
| `uProgressBox.pas` | 1 个 `CancelClick` 占位 | 真进度框语义：`StartProgress`/`UpdateProgress`/`FinishProgress`/`AddError`；Cancel 置 `FCancelled`、禁用按钮、改提示（有操作在跑时不自己关窗）；PaintBox 真画进度条（取消画红叉）；时间按真实速率外推，内存读 `GetFPCHeapStatus` |
| `uVBrowser.pas` | 1 个 `MIcloseClick` 占位 | 窗口壳的真语义：`Close` 菜单 = `mrCancel` + `Close`；`FormClose` = `caFree` 并记日志。不伪造图像（`.lfm` 的空 TImage 原样） |
| `uChangeCompSize.pas` | 1 个 `OKBtnClick` 占位 | 按「组件类型 + X/Y/W/H」真改 `compon.dat`：类型名映射 `smcompon.ComponentTypeName`，`No change` **按每个组件各自的旧值**保留（同类型多组件不串值），校验数字/范围，原地补丁 + `.d3tmp`，成功后 `ElWind.ShowElement` 重读。新增 `ApplySizeFor(root, slot)` |
| `uAddressDlg.pas` | 1 个 `FormKeyDown` 占位 | Esc = `mrCancel` 关窗、Enter = `mrOk` 关窗，其它键不吞（只读 Memo 的 Ctrl+C 照常）；FormCreate 记真实行数 |
| `uMemForm.pas` | 1 个 `Close1Click` 占位 | 真内存时间线：每次 `FormShow` 采样 `GetFPCHeapStatus.CurrHeapUsed` + 集合真实磁盘占用（`info\` + `registry\` 递归 + `<集合>.Kno`），PaintBox 画两条归一曲线；Close1 关窗 |
| `uPasswordDlg.pas` | 1 个 `CancelBtnClick` 占位 | 真校验：从 `<集合>\collection.ini` 的 `[Access] Password` 读期望口令；`FormCloseQuery` 在 `mrOk` 时真比对，错就 `ACanClose := False` + 提示 + 选中输入框；没配置口令时明说并放行；Cancel 关窗。新增 `VerifyPassword`/`ExpectedPassword` |
| `uRepGraphDlg.pas` | 1 个 `CloseBtnClick` 占位 | 用**元素记录本身**画复习图：`+0` 类型 / `+12` reps(u16) / `+16` interval(u16 天) + `RepetitionHistory.dat` 的真实行数；PaintBox 画散点（x = log2 interval，y = reps，Item 蓝 / Topic 绿）+ 顶部统计；Close 关窗 |
| `uContributions.pas` | 1 个 `Label2Click` 占位 | `Label2` 打开原版那条链接：`http://super-memory.com/sml/pantheon.htm`（URL 来自原版二进制，见 §5）；打不开时明确提示 |
| `uStatBar.pas` | 1 个 `HinterDblClick` 占位 | 真更新文本：`stats\itemmemorized` / `stats\itemoutstanding` 的两 int32 + `ElementInfo.dat` 统计活元素/Item/Topic；两个面板写真实值，`OutstandingBar` 画 outstanding/memorized 比例条；双击 Hinter 重新从磁盘算并把详细行写进提示区 |

### 第二组：12 个文件 —— 8 个本来就干净，4 个有真活

| 文件 | 改前 `DispatchAction(` | 结论 |
|---|---|---|
| `uCommanderDlg.pas` | 1 | **本来干净**（唯一一处就在 `WiredAction` 里）。未改 |
| `uAnalysisDlg.pas` | 1（另 1 处是注释里的 `DispatchAction` 字样） | **本来干净**。未改 |
| `uLeechManagerDlg.pas` | 1 | **本来干净**。未改 |
| `uImportMailDlg.pas` | 1 | **本来干净**。未改 |
| `uScriptEditor.pas` | 1（另 1 处注释） | **本来干净**。未改 |
| `uElementFilter.pas` | 1（另 1 处注释） | **本来干净**。未改 |
| `uImgDown.pas` | 1 | **本来干净**。未改 |
| `uFileBrowser.pas` | 1 | **本来干净**。未改 |
| `uRotateForm.pas` | 1 真 handler | **真接**：`Button1Click`(Subset) 扫 `subsets\*.sub`，代码里建选择框（不改 `.lfm`），读 int32 槽位表，按子集元素记录算真实统计并写进状态行 |
| `uPlayerForm.pas` | 3 真 handler | **真接**：`URecord`/`UCancel`/`UPlay` 走 MCI waveaudio 真录音（`open new type waveaudio` + `record` + `save`）、`PlaySound` 异步播放、取消时删文件；录音落 `%TEMP%`，**不往集合 `elements\` 里丢未注册文件** |
| `uWebDlg.pas` | 7 真 handler | **真接**（清单语义，UI/日志都写明）：`Close all/checked/current/duplicates/unselected` = 从 `GArticles` 移除对应行（标题栏计数与 ListBox 立刻变）；`BrowseDuplicates` / `MIBrowseDuplicates` = 真重扫重复（列表内 + 集合 registry 文本），出真实报告 |
| `uBrImp.pas` | 4 真 handler | **确认保留**（§3）。本轮**没有改这个文件**（`git status` 里它是别人 `RegIsLiveMember` 的修复） |

合计：改前 22 文件里 25 个真占位（10 + 1 + 3 + 7 + 4），本轮做掉 21 个，保留 4 个。

---

## 2. `lazbuild` / `--menuselftest`

```
C:\lazarus\lazbuild.exe sm19.lpi            (work\d3\lazbuild_d3.log)
  (9015) Linking F:\Projects\逆向\sm19src\sm19.exe
  (1008) 412 lines compiled, 3.0 sec
  LAZBUILD_EXIT=0

.\sm19.exe --open=C:\sm19probe\D3_FINAL --menuselftest=work\d3\menuselftest_d3.txt
  PASS  unwired-sweep  139 个 tag=0 菜单项全部 Click 过，异常 0 个
  RESULT: ALL PASS
  EXIT=0
  日志里 PASS 行 69 / FAIL 行 0
```

（安全护栏：集合副本 `C:\sm19probe\D3_FINAL` 与 `D3_FINAL.Kno` 都复制了；
`C:\supermemo\systems\` 只读复制、没有写入；没动 `C:\supermemo\sm19.exe`；没 commit。）

> 备注：本轮并行 agent 很多，`lazbuild` 先后被**别人正在改的文件**弄红 3 次
> （`uHitEditor.pas` 语法错、`uSimDlg.pas` 的 `Duplicate identifier "smcollection"`、
> `uStylesheetEditor.pas` 的 `Identifier not found "FileSizeOfPath"`）。
> 按约定没去动那些文件，等它们修好再重跑，上面的 exit 0 是**最终绿构建**。

---

## 3. 保留的 4 个 `DispatchAction`（`uBrImp.pas`）及原因

| handler | 为什么不做 |
|---|---|
| `CollectBtnClick` | 原版从**浏览器进程**采集已打开标签页。本版没有浏览器通道（也不打算伪造一个），`CollectBtn` 在 `.lfm` 里本来就是 `Visible=False`。真清单来源已经可用：拖放文件 + `<集合>\webimport.txt`（R14 已实现） |
| `ViewinSuperMemo1Click` | 原版在元素窗口里定位「与所选文档重复的元素」。`uBrImp` 不能 `uses uElWind`（`uElWind` 反过来 `uses uBrImp`），跨窗导航接口不存在；没有格式/接口证据，不做假跳转 |
| `InvHome1Click` / `InvEnd1Click` | `.lfm` 里 `Visible=False`，语义未定（原版内部调试项），无证据 → 保留 |

这 4 处仍走各自 `WiredAction`（`SuppressActions > 0` 守卫），所以 `--menuselftest`
的全量 sweep 不会弹「Not implemented」框。

---

## 4. 证据（至少 3 个 handler，实际 21 个都有）

全部来自 `work\d3\testd3_report.txt`（`tools\testd3.exe`，53 项断言 0 失败）：

### 证据 1：`uChangeCompSize.OKBtnClick` → 真写 `compon.dat`（字节级）
```
=== A  uChangeCompSize: compon.dat 组件几何（HTML width -> 512） ===
  target slot=4 componPos=2748
  before: 2 component(s)
    #1 html left=100 top=57 w=9701 h=7848
    #2 html left=100 top=7961 w=4989 h=1495
  [PASS] ApplySizeFor returns true      element 4: 2 html component(s) -> x=No change y=No change w=512 h=No change
  [PASS] compon.dat size unchanged      3861 -> 3861 bytes
  [PASS] every HTML component width = 512               512 / 512
  [PASS] left / top / height untouched                  top 57/7961 h 7848/1495
  [PASS] only geometry bytes changed                    4 byte(s) changed; outside-geometry:
  [PASS] change is confined to width fields (+7/+8)     4 changed byte(s) for 2 component(s)
```
（4 个字节 = 两个组件的 width 低/高字节；top/height/left 一个字节没动。）

### 证据 2：`uAlignDlg.OKClick` → 真做垂直居中
```
=== B  uAlignDlg: compon.dat 垂直居中（VCenters） ===
  [PASS] ApplyAlignmentFor returns true   applied h=0 v=2 w=0 h=0 to 2 component(s) of element 4
  [PASS] every component centre lands on the group centre   tops 832 / 4009
  [PASS] heights and the 512 widths from test A are preserved  h 7848/1495 w 512/512
  [PASS] only geometry bytes changed   4 byte(s) changed; outside-geometry:
```
`(57 + 9456) div 2 = 4756`；`4756 - 7848 div 2 = 832`、`4756 - 1495 div 2 = 4009`，
与期望一致。

### 证据 3：`uStatBar` → 真读 stats + 元素表
```
StatusText: collection D3_VERIFY: 11 live element(s), 3 item(s), 7 topic(s), memorized 3, outstanding 1
[PASS] MemorizedLabel has the real itemmemorized total  "Memorized: 3" expected "Memorized: 3"
[PASS] OutstandingLabel has the real itemoutstanding total  "Outstanding: 1"
[PASS] StatusText mentions the live element count
[PASS] HinterDblClick rewrites the hint from fresh data  "memorized 3 | outstanding 1 | elements 11 (items 3 / topics 7)"
```
（期望值由脚手架用 `TSMCollection.StatsPair` / `Elements` 独立重算，不是抄标签。）

### 证据 4：`uWebDlg` 7 个入口（清单语义）
```
Close checked: removed 1 checked row(s) ...      5 -> 4
Close current: removed 1 row(s) ...              5 -> 4
Close duplicates: removed 1 duplicate row(s) ... 4 -> 3
Close unselected: removed 2 row(s) ...           3 -> 1
Close all: removed 1 row(s) ...                  1 -> 0
BrowseDuplicates: 2 duplicate row(s). This build has no browser window for
  a duplicate-articles view, so this is a real report instead of a fake navigation.
```

### 证据 5：`uRotateForm.Button1Click`(Subset) → 真读 `.sub`
```
subsets: learn(5 slots)
subset "learn": 5 live element(s) of 5 slot(s) (items 2 / topics 3),
  memorized 5, reps total 5, mean reps/element 1.00, max interval 4 d
[PASS] SelectSubset on a missing file fails honestly  cannot read ...\definitely_missing.sub
```

### 证据 6：`uPasswordDlg` / `uProgressBox` / `uRepGraphDlg` / `uMemForm` / `uPlayerForm` / `uAddressDlg` / `uVBrowser`
```
[PASS] expected password read from collection.ini     "d3pass"
[PASS] correct password verifies / wrong password is rejected
[PASS] FormCloseQuery accepts the right password      unlocked

[PASS] CancelClick sets the cancelled flag   cancelled=1 passed=3 total=10 errors=1 ...
[PASS] TimePassed label is a real clock value  00:00:00
[PASS] Memory label is a real heap figure      0.1 MB

elements=11 history=11 maxInterval=6 maxReps=1 sumReps=10
[PASS] point count equals the live element count   11 vs 11

samples=1 heapCur=363296 heapMax=363296 diskCur=31817 diskMax=31817
[PASS] collection bytes match an independent recount   31817

URecord: MCI record failed without an error text (no input device is available on this machine)
[PASS] URecord either starts a real recorder or reports the MCI error
[PASS] UPlay without a recording says so
[PASS] Esc marks the dialog cancelled / Esc closes the dialog
[PASS] VBrowser Close menu closes the window
```

---

## 5. 意外发现

1. **`smelwindcomp.ElWindChangeGeometry` 早就在用 `TChangeCompSize`**，但用法是
   「纯输入控件」：它 `dlg.OKBtn.OnClick := nil`，靠 `Kind=bkOK` 自己拿 `ModalResult`，
   然后**它自己写盘**。所以本轮让 `OKBtnClick` 也真写盘不会造成双重写盘；
   从菜单/`smactions` 单独打开这个对话框时，它现在也能独立完成工作。
2. **Contributions 的链接地址是从原版二进制里挖出来的**：UTF-16LE 字符串
   `http://super-memory.com/sml/pantheon.htm` 紧挨着 `TCONTRIBUTIONS` /
   `ContributionsButton` / `Label2` 这些控件名（偏移 0x773... 附近），
   "Pantheon" 就是 SuperMemo 的贡献者纪念页 —— 所以 `Label2Click` 打开了它，
   没有编一个 URL。
3. **`uWebDlg` 头注释里「TWebDlg 不能 `uses uBrowser`（循环依赖）」不成立**：
   实测 `uBrowser.pas` 的 uses 链里没有 `uWebDlg`。但**即使能 uses，也不该**：
   `uBrowser` 没有「重复文章」视图，开出来只会显示普通元素表 = 假导航。
   所以 `BrowseDuplicates` 选择「真重扫 + 真报告」，并在状态里写明语义差异。
4. **`+16` interval 是 u16 天数**（`smsched.SM_INTERVAL_INT_OFFSET`、
   `smelwindlearn` 的 "Interval (+16)" 记录），子集统计/复习图都按这个读；
   `+12` reps 也是 u16（`ElementInfo.dat` 118 字节记录内的偏移）。
5. **`uStatBar` 在 `sm19.lpr` 里创建于 `ElWind.LoadCollection` 之前**：启动瞬间
   `CollectionRootFor` 还是默认集合（`F:\SMCollections\ABC`），所以首帧显示
   "No collection"；`uElWind.LoadCollection` 之后会 `SetDefaultCollection`，
   这时双击 Hinter 就能看到当前集合的真实数字。要让它在打开集合时自动刷新，
   需要动 `uSMMain`/`uElWind`（不是本阶段的文件），本轮没动。
6. **本机没有录音设备**：`MCI "record"` 返回失败且没有错误文本，`URecord` 如实写
   「no input device is available on this machine」，**不假装录到了文件**。
   有设备的机器上同一条链路会真录到 `%TEMP%\sm19_player_userrec.wav`。

---

## 6. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                      # exit 0

# 验证脚手架（独立 exe；集合副本自己复制）
$dst='C:\sm19probe\D3_VERIFY'
Remove-Item $dst -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "$dst.Kno" -Force -ErrorAction SilentlyContinue
Copy-Item 'C:\supermemo\systems\EXTEST' $dst -Recurse
Copy-Item 'C:\supermemo\systems\EXTEST.Kno' "$dst.Kno"
cmd /c tools\build_testd3.cmd
.\tools\testd3.exe --root=$dst --log=work\d3\testd3_report.txt --webdlg-silent=1

# 菜单接线自检
.\sm19.exe --open=C:\sm19probe\D3_FINAL --menuselftest=work\d3\menuselftest_d3.txt
```

## 7. 证据文件

| 路径 | 内容 |
|---|---|
| `work\d3\testd3_report.txt` | 53 项断言，`RESULT: ALL PASS` |
| `work\d3\menuselftest_d3.txt` | `RESULT: ALL PASS` / 139 tag=0 / 异常 0 |
| `work\d3\lazbuild_d3.log` | 最后一次 lazbuild 输出（见 §2 的绿构建行） |
| `tools\testd3.pas` | 验证脚手架源码（直接创建真实窗体调真实入口） |
| `tools\build_testd3.cmd` | 脚手架构建脚本 |
| `tools\patch_d3_*.py` / `fix_d3_*.py` | 本轮所有代码修改的可复现补丁脚本 |
| `tools\sm19runtime.log` | 脚手架跑真实 handler 时写的运行时日志（17 行：changecompsize / aligndlg / statbar / progress / repgraph / memform / passworddlg / addressdlg / vbrowser） |
| `tools\testd3.exe` / `tools\d3obj\` | 编译好的脚手架与 units（不参与 sm19.lpi） |

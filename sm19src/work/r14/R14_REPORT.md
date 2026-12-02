# R14：uWebDlg / uPlayerForm / uFileBrowser / uRotateForm 菜单接线

改动文件：**只有 `units/uWebDlg.pas`、`units/uPlayerForm.pas`、`units/uFileBrowser.pas`、
`units/uRotateForm.pas`**；`.lfm` / `sm19.lpi` / `sm19.lpr` / 其他 `.pas` 一个字节没动，
没有 `git commit`。
基线 `89782d1`（注：工作期间 root agent 在 22:33 提交了 `8611b73`，把当时的工作树
快照进去了；本报告描述的是**工作树最终状态**，`uRotateForm.pas` 已在那次提交里，
另外三个文件之后的小修（根目录 `C:\` 处理、`GForm` 赋值、MediaPlayer1 守卫）还没提交）。

| 文件 | 起点空事件 | 现在 | 真实现 |
|---|---:|---:|---:|
| uWebDlg.pas | 32 | **7** | 25 |
| uPlayerForm.pas | 26 | **3** | 23 |
| uFileBrowser.pas | 24 | **0** | 24 |
| uRotateForm.pas | 18 | **1** | 17 |
| 合计 | **100** | **11** | **89** |

`DispatchAction(` 调用点（含每个文件里 `WiredAction` 辅助方法那一处）：
uWebDlg 8、uPlayerForm 4、uFileBrowser 1、uRotateForm 2。
所有真实现的 handler 都是「`if SuppressActions > 0 then begin WiredAction(...); Exit; end`
… 真动作 … `WiredAction(...)`」形状（审计脚本：uWebDlg 25/25、uPlayerForm 23/23、
uFileBrowser 24/24、uRotateForm 17/17 有守卫；0 个 handler 缺结尾 `WiredAction`）。

---

## 0. 先纠正一个前提：uRotateForm 不是「图片旋转」对话框

`.lfm` 里它是 `TheGraphs`（Matrices / Stabilization / SInc Approx / Recall / …）+
`TheMatrices`（S90 / SIncMin / SIncMax / Gain / …）+ `TrackBar1/2`(0..360) +
`DiffBar` / `CasesBar` / `SliceBar` + `Compute` / `Reset` / `Export` / `Smoothing` +
`MIParameteroptimization`（Hint: "Compute the optimum value of a selected algorithmic
parameter"），即 SuperMemo 的 **Analysis : Rotate** —— alg17 算法矩阵的 3D 曲面旋转查看器。
它没有图片路径、没有 Bitmap 旋转逻辑，「旋转」的是**曲面视角**。

所以任务书里「旋转后 `<slot>.<ext>` 的字节数/尺寸真的变了」在这个窗体上没有对象：
本版按它的真实语义接线（真数据 + 真 3D 投影 + 真 BMP/CSV 导出），并给出
**旋转前后导出图的前后 diff**（见 §5）。仓库里没有「旋转元素图片」的对话框；
图片操作在 `smimage.pas`（scale/crop/convert…）和 `TImgScaler`，本轮不归我改。

---

## 1. uRotateForm.pas：17/18 真实现

数据层：从 `<集合>\alg17\` 读 4 个真实矩阵（每个 21³=9261）：

* `StabilityIncrease.dat`（double，74088 字节）
* `StabilityIncreaseCases.dat`（int32，37044）
* `Recall.dat`（int32，37044）
* `RecallCases.dat`（int32，37044）

| handler | 真实效果 |
|---|---|
| FormCreate | 补 .lfm 缺的范围/默认值：TrackBar1 0..360=120（俯仰 30°）、TrackBar2=40、SliceBar 1..21=10、DiffBar 1..20=5、CasesBar 0..100=0；`TheMatrices.Visible` 跟 `TheGraphs.TabIndex` 走 |
| FormShow | 真的读 alg17 四个矩阵并重绘（日志 `alg17: SInc=9261 cases=9261 recall=9261 recallCases=9261`） |
| TrackBar1Change | 俯仰角改变 → 重算投影 → 重绘 PaintBox（1300×385） |
| TrackBar1KeyDown | ←→↑↓ ±1、Shift 用 PageSize、Home/End 到两端，真的改 Position |
| TrackBar2Change | 偏航角改变 → 重绘 |
| TrackBar2KeyPress | `+`/`-` 微调；数字键 0..9 直接跳到 n×36° |
| DiffBarChange | 改难度切片；`DifficultyLabel.Caption := 'Difficulty N'`；重绘 |
| CasesBarChange | 改最小案例数阈值（不过阈值的格子不画）；`CasesLabel` 同步 |
| SliceBar（.lfm 没有 OnChange） | compute/export/paint/optimize 时按当前 Position 读，不额外挂事件 |
| AverageBoxClick | 勾上后用 **3×3×3 邻域平均**的 SInc 副本画曲面，取消回原始矩阵 |
| SmoothingClick | 真算平滑矩阵，统计平滑前后均值（`mean 1.462722 -> 1.475513`，9261 格） |
| ComputeBtnClick | 丢掉内存矩阵，**重新从磁盘读 alg17** 并重算/重绘 |
| ResetClick | 视角+三个切片+Average 全部复位（真改控件） |
| ResetCasesClick | CasesBar→0 |
| TheGraphsChange | 切图族；只有 [Matrices] 页有 alg17 数据，其余页签在画布上明说没有数据源 |
| TheMatricesChange | 切矩阵：6→Recall、9→Cases、13→RF Cases、其余→SInc；标题里写出实际文件 |
| MIParameteroptimizationClick | 在 SInc 当前切片上扫描 D=1..20 求最大平均 SInc，**把 DiffBar 移到最优 D**；有 Cases 计数时按 Cases 加权，否则退化成不加权并在状态里写明 |
| ExportBtnClick | 真写 **BMP（1300×385 24bpp，1 501 554 字节）** + 该切片 **CSV（446 行）** |
| CancelClick / Close1Click | `ModalResult := mrCancel` / `Close` |
| PaintBox1Paint | 真 3D 投影：yaw=TrackBar2、pitch=TrackBar1×90/360，画 21×21 网格曲面、轴标注、DiffBar 红点、最大值黑圈 |
| PaintBox1MouseDown/Move/Up | 鼠标拖动真的旋转（改两个 TrackBar 并重绘） |

**保留 DispatchAction（1）**：`Button1Click`（Subset）—— 原版另开「按元素子集重算矩阵」
的选择对话框，本版没有那个 UI，也不去改集合的 alg17。

---

## 2. uPlayerForm.pas：23/26 真实现

关键事实：`compat.pas` 把 `TMediaPlayer` 降级成 **`TPanel` 桩**（没有 Open/Play/Position），
所以「调 MediaPlayer1.Play」这条路根本不存在。原版 TMediaPlayer 也是 MCI 封装，
本版直接用 `MMSystem.mciSendStringA` 走同一套 MCI（`uOptions.pas` 已经在用 MMSystem）：

| handler | 真实效果 |
|---|---|
| FormCreate | 补播放器面板：SliderPanel/ExtractPanel/ExtractBar/PaintBar `Visible:=True`、SliderBar/ExtractBar 0..1000、PlayerTimer 250ms |
| FormShow | 真开文件：`--player-file=`，否则取当前元素 Sound/Video 媒体（`smmedia` 注册表 + `LstRelated` 槽位）；MCI `open` + `status length` |
| PlayPauseClick | MCI play/pause；`PlayPause.Caption` 显示 m:ss |
| SliderPlay/Pause/StopClick | MCI play / pause / stop+rewind |
| SliderBarChange | 拖动=真 `seek`（移到哪就 `status position` 到哪） |
| PlayerTimerTimer | 每 250ms 同步 SliderBar/ExtractBar/UpDown/PlayPause/PaintBar；Test 选区播到 End 自停 |
| StartBtnClick / EndBtnClick | 用当前位置设选区起止（GStartMs/GEndMs），同步 ExtractBar/UpDown |
| GoToStart / GoToEnd | 真 seek 到选区端点 |
| Reset / ResetStart1 / ResetEnd1 | 选区复位（0..length） |
| ExtractBarChange / ExtractBarKeyDown | 拖动/方向键改选区起点 |
| TestClick | MCI `play ... from X to Y` 真播选区 |
| ExtractClick | 从 WAV 里真切出选区另存（RIFF 头 + PCM 切片；见 §6） |
| Frameback1 / Frameforward1 | 暂停 + seek ±40ms（25fps 一帧） |
| FullScreenBtnClick | `wsMaximized` + `fsStayOnTop` 切换/还原 |
| MenuBtnClick | 真弹 `ExtractorMenu`（`Popup`） |
| MediaPlayer1Click | 面板点击 = 播放/暂停（走 PlayPauseClick） |
| OPlayClick | 播原音（打开/回到 0 + play） |
| PaintBarDblClick | 显示/隐藏 rewind bar |
| PaintBarPaint | 画进度条 + Start/End 标记 + `pos/len ms` |
| PaintBarMouseDown | 点条 = seek |
| FormResize | 重画 PaintBar |

**保留 DispatchAction（3）**：`URecordClick` / `UCancelClick` / `UPlayClick` ——
录音链路（MCI waveaudio 录音、用户录音文件命名、与原音 A/B）没复刻。

---

## 3. uFileBrowser.pas：24/24 真实现

关键事实：`compat.pas` 把 `TDirectoryListBox` 降级成 `TListBox`、`TDriveComboBox`
降级成 `TComboBox`（没有 Directory/Drive/FileList），`TMediaPlayer` 还是 `TPanel` 桩。
所以 DirBox/DriveBox 的列表在本单元里**自己扫目录/枚举盘符**；媒体预览同样走 MCI。
另外 `.lfm` 里 DirBox/FileBox/DriveBox/FilterBox 之间**没有任何连线**，FormCreate 里补齐。

| handler | 真实效果 |
|---|---|
| FormCreate | FilterBox 真过滤器（7 组）、`FileBox.Mask`、`FileType`、挂 `FilterBox.OnChange`、图片 Stretch、初始目录（--fb-dir / 集合根 / cwd） |
| FormShow | 重新套 --fb-dir、选第一个文件并预览 |
| DirBoxChange | 选中子目录/`..` 真的换目录（重填 FileBox+DirBox） |
| DirBoxKeyDown | Enter 进目录/聚焦文件列表；Backspace 上一级 |
| DriveBoxChange | 选中盘符真的切到 `X:\` |
| FileBoxChange | 选中文件 → 文件名/类型标签、OK.Enabled、按扩展名预览（图片/文本/媒体/二进制头 32 字节） |
| FileBoxClick | 记录选中路径 + 大小 |
| FileBoxKeyDown | Enter = OK；Backspace = 上一级 |
| FileBoxKeyPress | 字母/数字前缀跳转（Explorer 风格） |
| FileNameEditKeyPress | Enter=OK、Esc=Cancel、空框 Backspace=上一级 |
| FindBtnClick | 从当前目录**递归 3 层**按通配符搜索（`d.txt`→`*d.txt*`），结果列进预览框并选中同目录命中 |
| SearchEditKeyDown | Enter=搜索、Esc=清空 |
| HiddenBoxClick | `ftHidden` 进/出 `FileBox.FileType`，真重扫（5→6 个文件） |
| MIPreviewClick / PreviewBoxClick | 预览开关，真清/填 Image1、FBrowseEdit、MediaPanel |
| StretchChkClick | `Image1.Stretch/Proportional` 真开关 |
| MIViewClick / Edit1Click | `OpenDocument` 交给系统查看器/编辑器 |
| MIDeleteClick | **先确认**（`MessageDlg`；`--fb-answer=yes` 走同一确认分支）再 `DeleteFile` |
| MIRenameClick | `InputQuery`（或 `--fb-rename=`）→ `RenameFile`，刷新列表 |
| OKClick | 校验文件存在 → `ModalResult := mrOk`，记录绝对路径 |
| CancelClick | `ModalResult := mrCancel` |
| PlayBtnClick | MCI 打开选中媒体（wav/mp3/wma/avi…）并播放；`MediaTimer` 更新 ProgressBar |
| StopBtnClick | MCI stop+close，进度归零 |
| MediaTimerTimer | 每 250ms 读 MCI position → ProgressBar%，播完自停 |
| BrowserMenuPopup | 按选中文件存在与否真启用/禁用 Preview/View/Edit/Delete/Rename，Preview 打勾状态同步 |
| CancelMouseDown / FileBoxMouseDown | 右键行为（菜单/上一级） |
| FormDestroy/FormClose/FormCloseQuery/FormDeactivate | 关媒体、停定时器 |

**保留 DispatchAction（0）**。

---

## 4. uWebDlg.pas：25/32 真实现

清单来源：`--webdlg-list=<file>`，否则 `<集合>\webimport.txt`（每行 `模式|来源|标题`，
与 `uBrImp` 同格式）。标题为空时用 `smbatchimp.DocumentTitleOf` 真读 HTML 的
`<title>/<h1>/<h2>`；读不到退化成文件名/URL。导入走 `smbatchimp.ImportDocuments`，
真的写 `info\ElementInfo.dat`、`info\contents.dat`、`info\compon.dat`、`registry\Text.*`、
`elements\<slot>.HTM`。

| handler | 真实效果 |
|---|---|
| FormCreate | 读集合里的 Concept 元素当概念候选；补 .lfm 默认（MinSize/MaxPics 禁用、ImageLocation 隐藏、默认优先级/尺寸） |
| FormShow | 读清单、算重复、按 Filter 建列表 |
| CheckAllClick / Checkall1Click | 全勾（5/5） |
| MIUncheckSelectedClick / MICheckSelectedClick | 对 ListBox 选中行真勾/真取消 |
| MISwapClick | 全部取反（5→0） |
| MICheckDuplicatesClick | 扫「列表内同来源」+「集合 registry 文本里出现过来源/标题」，把重复行勾上（1 条） |
| MIUncheckDuplicates | 重复行取消勾选 |
| SiftBtnClick | 把重复条目从清单移除（5→4） |
| ListBox1ClickCheck | 把勾选状态同步回数据（0/5 等计数） |
| ListBox1DblClick | 双击切换勾选 |
| ListBox1KeyDown | 空格切换、Ctrl+A 全勾、Enter=Import |
| ListBox1KeyPress | 前缀跳转 |
| FilterClick | All/Pictures/Wikipedia/YouTube 真筛行（YouTube 0、Wikipedia 1、All 5） |
| ImportModeClick | 模式→`smbatchimp` 模式串（link/html/images）；**真按模式启用** MinSizeEdit/MaxPicsEdit，并在「Local images only / Page of images」时显示 ImageLocation |
| IELocationClick | 新节点/Group hook/Child（Child→`smactivectx.ActiveSlot`） |
| ImageLocationClick | 图片位置选项 |
| CreateConceptBoxClick | 是否建 Concept（传给 `MakeConcept`） |
| ConceptEditClick / ConceptEditEnter | 在集合真实 Concept 标题间循环（本例只有 `EXTEST`） |
| MaxPriorityButtonClick / MinPriorityButtonClick | 优先级 ±5（0..100 夹紧，50→55 / 10→15） |
| ImportPagesClick | **真导入**：2 个本地 HTML 建成 2 个元素，2 个 http 链接跳过；结果写回状态 |
| ViewClick | `OpenURL` 打开选中文章 |
| HelpBtnClick | `OpenURL` 打开 web import 帮助页 |
| InvChangeTab1Click | PageControl 切 Article list / Picture parameters |
| MICloseClick | 关对话框（`ModalResult := mrCancel`） |
| FormActivate/FormDeactivate/FormResize/FormClose | 状态/布局/关闭 |

**保留 DispatchAction（7）**：`BrowseDuplicatesClick`、`MIBrowseDuplicatesClick`
（要在 SuperMemo 浏览器里列重复元素；uWebDlg 不能 uses uBrowser，也没有浏览器窗口通道）、
`CloseAll1Click`、`MICloseCheckedClick`、`MICloseCurrentClick`、`MICloseDuplicatesClick`、
`MICloseUnselectedClick`（Close* 全家 = 关 Internet Explorer 标签页，原版用 IE
automation；本版没有浏览器进程通道）。重复条目可以用 Sift 从清单移除。

---

## 5. 验证

### 5.1 lazbuild

```
$ C:\lazarus\lazbuild.exe sm19.lpi
Hint: (lazarus) Build Project: nothing to do.
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
```
（无 Error/Fatal；在此之前每次真改都跑过，最后一次编译的是 uPlayerForm/uFileBrowser/uWebDlg。）

### 5.2 --menuselftest

副本 `C:\sm19probe\R14_FINAL2`（= EXTEST 副本 + 同名 `.Kno`）：

```
$ .\sm19.exe --open=C:\sm19probe\R14_FINAL2 --menuselftest=...\menuselftest.txt
exit=0
PASS  wired-tag-count      tag=1 的项 190 个
PASS  added-tag-count      tag=2 的项 11 个
PASS  containers-cleared   tag=3 的项 15 个
PASS  unwired-sweep        139 个 tag=0 菜单项全部 Click 过，异常 0 个
RESULT: ALL PASS
```
`--menutable` 统计：tag=0 = **234**（≥139），tag=1 = 190。

### 5.3 四个窗口的真 handler 自测

这四个窗口在 `sm19.exe` 里**没有任何菜单/代码会创建它们**（`uRotateForm`/`uPlayerForm`/
`uWebDlg` 全仓只有 sm19.lpr 的 uses 和 smactions 的类名映射；`uFileBrowser` 也没有调用点），
所以用仓库外的验证脚手架 `work/r14/r14h.lpr`（lazbuild 工程，链接同一批 unit/ppu）
直接实例化真实窗口、调真实 handler，结果写日志：

```
$ r14h.exe --batch=all --root=...\R14_ROT --webroot=...\R14_WEB ...
RESULT: 91 passed, 0 failed
```
其中 TRotateForm 25 项、TPlayerForm 19 项、TFileBrowser 23 项、TWebDlg 24 项全过。
证据：`work/r14/harness.log`、`rotate.log`、`player.log`、`filebrowser.log`、`webdlg.log`。

---

## 6. uRotateForm 的「前/后 diff」

| 项 | 前（yaw=40°） | 后（yaw=160°） |
|---|---|---|
| 文件 | `rotate_p120_y40_s10.bmp` | `rotate_p120_y160_s10.bmp` |
| 字节数 | 1 501 554 | 1 501 554 |
| 尺寸 | 1300×385 24bpp | 1300×385 24bpp |
| 字节相同 | False | |
| 采样像素（每 4px） | 31 525 | |
| 不同像素 | **275（0.87%）** | |
| 最大通道差 | **255** | |
| 同时导出的 CSV | 446 行 | 446 行（数据不变，变的是视角） |

（两张图都在 `work/r14/`；CSV 只含矩阵数值，旋转不改数据，所以 CSV 相同是正确行为——
如果任务书想要的是「元素图片被旋转改写」，请见 §0：这个窗体不是那个功能。）

---

## 7. ≥5 个 handler 的具体证据

1. **uPlayerForm.ExtractClick** — 2.000s/8kHz/16-bit 单声道源 WAV（32 044 字节）切
   1200..1700ms：写出 `extract_1200_1700.wav` = **8 044 字节**（44 + 4000 帧×2），
   且 data 段与源文件 `1200ms` 处切片 **逐字节相同**（sha1 均为
   `67a216b42b6be58f3feb8f2ce6a7753f547fe0c7`）。
2. **uPlayerForm.PlayPauseClick / SliderBarChange** — 真 MCI：播放 0.5s 后
   `position 0 -> 496 ms`；`seek 1000 -> position=1000`；`length=2000`。
3. **uFileBrowser.MIDeleteClick / MIRenameClick** — 测试目录里 `ren.txt` → `new.txt`
   （`ren.txt` 不再存在、`new.txt` 存在，状态 `Rename: ren.txt -> new.txt`）；
   `del.txt` 被删（状态 `Delete: removed del.txt`，文件不存在）。
4. **uFileBrowser.FileBoxChange（预览）** — 4×4 BMP 预览出 `4x4`（状态
   `preview image b.bmp 4x4`）；`a.txt` 预览出 2 行；`c.wav` 预览后 Play →
   `Play: c.wav, len=2000 ms, rc=0`，ProgressBar 9%。
5. **uWebDlg.ImportPagesClick** — 4 条勾选文档（2 个本地 HTML + 2 个 http）→
   `created 2 element(s) ... skipped 2`；集合活元素 **11 → 13**（`ElementInfo.dat`
   1534 字节 = 13 条，空槽复用所以字节数不变），`registry/Text.rtx` 里能找到
   `One again`、`Second doc`，`elements/12.HTM`、`elements/13.HTM` 真被创建。
6. **uRotateForm.TrackBar1Change/TrackBar2Change + ExportBtnClick** — 见 §6 的
   BMP 前后 diff；另外 `ComputeBtn` 重新读盘后状态 `loaded=yes`，
   `Parameter optimization` 把 DiffBar 从 5 移到 1（`optimum D=1 (mean SInc=3.657321,
   unweighted (no case counts in this collection))`）。

---

## 8. 意外发现

1. **`compat.pas` 降级了一批 VCL 控件**：`TMediaPlayer`→`TPanel`、
   `TDirectoryListBox`→`TListBox`、`TDriveComboBox`→`TComboBox`、
   `TRichEdit`→`TMemo`。所以这三个窗体的「控件 API 现成可用」都不成立：
   媒体要自己接 `MMSystem`（MCI），目录/盘符列表要自己扫。
2. **EXTEST 的 `StabilityIncreaseCases.dat` 全是 0**（9261 个 int32 全零），
   但 `StabilityIncrease.dat` 有 8000 个非零值（max 14.24）。所以
   Parameter optimization 必须做「无案例计数→不加权」的退化，否则在这份集合上永远
   没有结果。另外 `S=21` 那一片 SInc 全 0（S=1..20 有数据）。
3. **批量导入会复用空元素槽**：`ElementInfo.dat` 1534 字节（13 条记录）里原有 2 个
   `TitleId=-1` 的空槽，导入 2 个元素后文件字节数**不变**、活元素 11→13。
   用「文件大小变了」验证导入会误判。
4. **`TFilterComboBox` 在这个 LCL 版本里只连 `ShellListView`**（`FileList` 属性被注释掉），
   而且 `.lfm` 里没有任何 DirList/FileList 连线 —— 原版的目录/过滤联动全靠代码，
   本版在 FormCreate 里补了 `Mask` 联动 + 私有 `ApplyFilter`。
5. **`TUpDown.OnChangingEx` 的 .pas 签名只有 `(Sender)`**（LCL 的事件还带
   `var NewValue` 等参数）。.lfm 是按名字绑定的，所以能流进来；实现里只用了 Sender，
   靠「TUpDown 自己改值 + 下一帧 UI 同步」兜住。
6. **`uPlayerForm`/`uWebDlg`/`uRotateForm` 在 `sm19.exe` 里根本不可达**：
   全仓没有一处创建它们（smactions 里只有类名映射，没有带这些 caption 的菜单项）。
   所以「进菜单点开截图」这条路不存在，只能外部脚手架验证 —— 这点建议后续给主窗口
   补真实入口（例如 Tools 菜单），否则这些窗口的接线在真实使用中仍然是死代码。
7. EXTEST 里已有 Concept 元素 `EXTEST`，所以 `ConceptEditClick` 能真取到概念名。

---

## 9. 证据清单（`work/r14/`）

| 文件 | 内容 |
|---|---|
| `EVIDENCE.txt` | BMP diff / WAV 切片 hash / 文件操作 / 导入结果 / 空事件计数汇总 |
| `harness.log` | 四个窗口 91 项断言（91 passed / 0 failed） |
| `rotate.log` `player.log` `filebrowser.log` `webdlg.log` | 各单元运行日志 |
| `menuselftest.txt` | `RESULT: ALL PASS`（139 个 tag=0 全点过，异常 0） |
| `rotate_p120_y40_s10.bmp` / `rotate_p120_y160_s10.bmp`（+ 同名 .csv） | 旋转前后导出图与矩阵 CSV |
| `extract_1200_1700.wav` | Extract 出来的 8 044 字节选区 |
| `r14h.lpr` / `r14h.lpi` / `mkevidence.py` | 验证脚手架与证据生成脚本 |

复现（干净副本，绝不碰 `C:\supermemo\systems\`）：

```powershell
# 1) 建副本（.Kno 一起）
$dst='C:\sm19probe\R14_ROT'
Copy-Item 'C:\supermemo\systems\EXTEST' $dst -Recurse
Copy-Item 'C:\supermemo\systems\EXTEST.Kno' "$dst.Kno"
# 2) 构建脚手架（链接仓库 units/lib）
C:\lazarus\lazbuild.exe work\r14\r14h.lpi
# 3) 跑四个窗口
.\r14h.exe --batch=all --root=$dst --webroot=<含 webimport.txt 的副本> ...
```

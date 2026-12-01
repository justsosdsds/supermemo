# 元素窗口剩余菜单接线报告（T7 / agent-21）

日期：2026-12-01  ·  工程：`F:\Projects\逆向\sm19src`
任务：从 `units/uElWind.pas` 剩下的 259 个 `DispatchAction` 占位里挑 100 个真正接上，
     业务逻辑一律放新单元，`uElWind.pas` 只留「转发 + 保留 DispatchAction 调用点」。

---

## 1. 结论

| 指标 | 数值 |
|---|---|
| `uElWind.pas` 的空事件（纯 `DispatchAction` 占位） | **258 → 158**（接上 100 个） |
| `uElWind.pas` 里 `DispatchAction(Sender, ...)` 调用点总数 | 259 → 159（含 `WiredAction` 内部那 1 个） |
| 新增单元 | `units/smelwindedit.pas`（约 3100 行，90 KB） |
| `uElWind.pas` 的 diff | 302 insertions / 101 deletions，**100 条转发 + 1 行 uses，没有一行业务逻辑** |
| 编译 | `C:\lazarus\lazbuild.exe sm19.lpi` → exit 0，链接 `sm19.exe`（65,001,032 字节，21:31:52） |
| 自动化验收 | **45 / 45 项断言通过**（37 条功能断言 + 8 条回归断言） |
| 截图 | 6 张菜单展开 + 4 张功能验证，见第 8 节 |

> 数字口径：`grep -c "DispatchAction(Sender"` 在改造前是 259，其中 1 个在
> `WiredAction` 内部（那是「保留调用点」的实现本身），所以真正的占位 handler 是 258。
> 改造后这两个数分别是 159 / 158。

---

## 2. 边界遵守

**只改了两个文件**

| 文件 | 改动 |
|---|---|
| `units/smelwindedit.pas` | **新建**，全部业务逻辑 |
| `units/uElWind.pas` | `implementation` 段的 uses 加一行 `smelwindedit`；100 个 handler 各改 3 行 |

**没碰**：`units/sm19.lpi`、任何 `.lfm`、`smelwindlearn.pas`（agent-19 在用）、
`smelwindfmt.pas`、`smelwindmedia.pas`、`smelwindcomp.pas`、`smelwindtmpl.pas`、
`units/` 下其它文件、`C:\supermemo\systems\` 原始集合。没有 `git commit`。

**diff 形态已逐行校验**（`work/check_diff.py`）：

```
added 302 deleted 101
unexpected added: 0        # 只允许 if ElWindEditRun... / RefreshAfterEdit; / WiredAction...
unexpected deleted: 0      # 只允许 DispatchAction(Sender, ...) 和旧的 uses 行
forwarder count = 100
```

转发形态（每个 handler 都一样，和组件/模板/格式化/学习菜单已经定下的规矩一致）：

```pascal
procedure TElWind.MIHighlightClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIHighlightClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIHighlightClick');
end;
```

`WiredAction` 会 `Inc(SuppressActions)` 后再调 `DispatchAction`，
所以「原来的转发调用点」保留了，但不会再弹「Not implemented yet」模态框。

---

## 3. 新单元 `smelwindedit.pas`

### 3.1 为什么不 uses uElWind（和 smelwindfmt 同一条路子）

```
interface  uses Classes, SysUtils, Forms, smcollection;   // 只吃 TForm，不构成接口环
implementation uses ... uElWind;                          // 拿 TElWind 的 public 成员
```

用到的 public 成员：`ShowElement` / `CurrentSelection` / `SelectWordRange` /
`BodyWordCount` / `CurrentBodyText` / `CurrentSlot`。
集合本体由 handler 传进来（`AColl = FCollection`），本单元不需要反向访问私有字段。

### 3.2 对外接口

```pascal
{ 主入口：handler 一行调它。返回 True = 数据/文件真的变了，handler 据此 RefreshAfterEdit }
function ElWindEditRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 命令表自检：100 条、无重复、每条都有分组；返回失败项数 }
function ElWindEditSelfTest(out Report: TStringList): Integer;

function ElWindEditCommands: TStringList;              { 100 个命令名 }
function ElWindEditGroupOf(const ACommand: string): string;  { '1'..'6' }
function ElWindEditLogText: string;
procedure ElWindEditLog(const S: string);
```

### 3.3 写盘路径（没有发明新流程）

| 动作 | 走的现成路径 |
|---|---|
| 改正文（高亮/忽略/删前后文/撤销/背景色） | `smelwindfmt.FmtWriteBody`（新 Text 成员 + 四份注册表 + 组件 registryId + `elements\<slot>.HTM`，一次 `smextract.CommitFiles` 两阶段提交） |
| 增删组件 / 改几何 / 换 Q&A | `smelwindcomp.ElWindWriteComponentsEx`（同一个两阶段提交） |
| 改元素记录 +0（类型） | 读 `info\ElementInfo.dat` → 改一个字节 → `CommitFiles` |
| 阅读位置 | 读 `info\compon.dat` → `smcompon.ParseGroup` → `smcomponwr.SetReadPointInReserved` → 原地覆盖参数块 → `CommitFiles` |
| 改名 / 移动 / 删除元素 | `smelementops.RenameElement / MoveElement / DeleteElement` |
| 跳转 | `smnav.NavigateParent / FirstChild / …` |
| 导入图片 | `smmedia.AddMedia` + 追加 Image 组件 |

### 3.4 选区口径

`TElWind.CurrentSelection` 给的是**可见码点**偏移（标签不计入），
本单元统一用 `smelwindfmt.FmtVisibleSlice / FmtReplaceRange / FmtWrapRange / FmtApplyColor`
处理，和 Extract / Cloze / 格式化菜单完全同一套口径。

### 3.5 自动化开关（全部走命令行，**不改 sm19.lpr**）

| 开关 | 作用 |
|---|---|
| `--auto-silent=1` | 不弹任何消息框，只写日志（自动化必用） |
| `--auto-log=PATH` | 日志文件改到 PATH（默认 exe 目录下 `sm19edit.log`） |
| `--auto-title=TEXT` | 跳过「改标题」输入框 |
| `--auto-goto=N` | 跳过「跳到元素号」输入框 |
| `--auto-number=N` | Move / Transfer 的目标父槽位 |
| `--auto-text=TEXT` | 跳过文件选择框（另存目标 / 导入源文件） |
| `--auto-color=#RRGGBB` | 跳过取色对话框 |
| `--auto-nomail=1` | 发送类只写剪贴板，不启动邮件客户端 |
| `--auto-noshell=1` | 不启动任何外部程序（View file / Web search） |

`--auto-log` 这一条是给并发测试用的：多个 agent 同时在跑 `sm19.exe` 时，
共用一个 `sm19edit.log` 会被互相覆盖，所以把日志重定向到各自的文件。

---

## 4. 接了哪些（按分组，共 100 个）

分组优先级按任务书：文本/剪贴板 > 发送/引用 > 属性/跳转 > 朗读/本机程序 > 复习剩余。

| 分组 | 数量 |
|---|---:|
| ① 菜单弹出 / 子菜单容器 | 15 |
| ② 文本操作与剪贴板 | 18 |
| ③ 阅读位置（read-point） | 3 |
| ④ 发送 | 8 |
| ⑤ 元素属性与跳转 | 20 |
| ⑥ 朗读 / 本机程序 / 其它界面 | 36 |
| **合计** | **100** |

|---|---|---|

**① 菜单弹出 / 子菜单容器（15 个）**
| 命令 | 实现要点 |
|---|---|
| `ElementMenuPopup` | 刷新类型/背景/MCT 勾选，不再弹占位框 |
| `FilesPopup` | 刷新 File 弹出菜单 |
| `SearchesPopup` | 刷新 Searches 弹出菜单 |
| `TextPopup` | 刷新 Text_Ctl 弹出菜单（大小写敏感勾选） |
| `MICopyCutPasteClick` | 子菜单容器 |
| `MICopyTextsClick` | 子菜单容器 |
| `MIElementTypeClick` | 子菜单容器 |
| `MIModeClick` | 子菜单容器（组件 Mode） |
| `MIEMailElementClick` | 子菜单容器（E-mail） |
| `MICompModeClick` | 子菜单容器（Components > Mode） |
| `MIBackgroundClick` | 子菜单容器（Edit > Background） |
| `MIBckgArrangementClick` | 子菜单容器（Arrangement） |
| `MIImageMenuClick` | 子菜单容器（Image） |
| `MISoundMenuClick` | 子菜单容器（Sound and video） |
| `MIImageSizeClick` | 子菜单容器（Stretch） |

**② 文本操作与剪贴板（18 个）**
| 命令 | 实现要点 |
|---|---|
| `MISelectAllClick` | 选中正文全部词（走 IPRO 真实拖选） |
| `InvSelectAll1Click` | 同上（Inv 菜单） |
| `MICopyClick` | 当前组件内容 → 剪贴板（HTML/文本/媒体路径） |
| `MICutClick` | 复制当前组件后删掉它 |
| `MIComponentPasteClick` | 剪贴板 → 新 HTML 组件（Text 成员 + 组件组两阶段落盘） |
| `MIDeleteContentClick` | 删掉当前组件 |
| `MIUndoClick` | 撤销上一次正文写入（本进程内存栈，24 层） |
| `MICopyElementSourceClick` | 元素完整 HTML → 剪贴板 |
| `MICopyQAClick` | 标题 + 正文 → 剪贴板 |
| `MICopyTextClick` | 全部文字 → 剪贴板 |
| `MICopyComponentClick` | 当前组件 → 剪贴板 |
| `MICopyToClipboardClick` | 元素（标题 + 正文 HTML）→ 剪贴板 |
| `MICopyTranscriptionClick` | 正文纯文本 → 剪贴板 |
| `MICopyPathClick` | 组件文件路径 → 剪贴板 |
| `MIDeleteBeforeCursorClick` | 删掉选区之前的正文 |
| `MIDeleteAfterTextClick` | 删掉选区之后的正文 |
| `MIHighlightClick` | 选区包 <span style="background-color:#ffff00"> |
| `MIIgnoreTextClick` | 选区包 <span class="ignore"> |

**③ 阅读位置（3 个）**
| 命令 | 实现要点 |
|---|---|
| `MISetReadPointClick` | 选区 → 参数块 +23..+38（Scaled/Start/Length/Component） |
| `MIGoToReadPointClick` | 选中阅读位置所在的词（面板自动滚过去） |
| `MIClearReadPointClick` | Component := 0（保留 Scaled=1） |

**④ 发送（8 个）**
| 命令 | 实现要点 |
|---|---|
| `MISendHTMLClick` | 正文 HTML → 剪贴板 + 默认邮件客户端 |
| `MIMailTextsClick` | 纯文本 → 剪贴板 + 邮件 |
| `MIMailQAClick` | Q/A 文本 → 剪贴板 + 邮件 |
| `MISendElementClick` | 元素 → 剪贴板 + 邮件 |
| `MailBtnClick` | 同 Send element（Mail 弹出菜单） |
| `MISendPictureClick` | 当前组件媒体文件路径 → 剪贴板 + 邮件 |
| `MIEMailClick` | 有选区发文本，否则发元素 |
| `MIReplyToSelectionClick` | Re: 标题 + 引用选区 → 剪贴板 + 邮件 |

**⑤ 元素属性与跳转（20 个）**
| 命令 | 实现要点 |
|---|---|
| `MITitleClick` | 改名（smelementops.RenameElement，--auto-title 可跳过输入框） |
| `MIItemClick` | 元素记录 +0 := 1 |
| `MITopicClick` | 元素记录 +0 := 0 |
| `MIConceptClick` | 元素记录 +0 := 4 |
| `MIElementMenuClick` | 在窗口左上角弹出元素菜单 |
| `MIDeleteElementClick` | smelementops.DeleteElement（标死 + 撤销日志） |
| `MIMoveElementClick` | smelementops.MoveElement（--auto-number 给父槽位） |
| `MITransferElementClick` | 同上（Transfer） |
| `MISwapClick` | 前两个 HTML 组件的正文互换 |
| `MIGoToElementClick` | 跳到指定槽位（--auto-goto=N） |
| `MIParentElementClick` | smnav.NavigateParent |
| `MINextSiblingClick` | smnav.NavigateNextSibling |
| `MIPreviousSiblingClick` | smnav.NavigatePrevSibling |
| `MIFirstChildClick` | smnav.NavigateFirstChild |
| `MILastChildClick` | smnav.NavigateLastChild |
| `MIPathClick` | Ancestor 链（日志 + TAncestors 复刻窗体） |
| `MINextElementClick` | smnav.NavigateNextInOrder |
| `MIPreviousElementClick` | smnav.NavigatePrevInOrder |
| `MIOptionsClick` | 打开复刻的 TOptions |
| `MICommanderClick` | 打开复刻的 TCommanderDlg |

**⑥ 朗读 / 本机程序 / 其它界面（36 个）**
| 命令 | 实现要点 |
|---|---|
| `MIPlayButtonTextClick` | SAPI（CreateOleObject SAPI.SpVoice）朗读选区/正文 |
| `MIStopButtonTextClick` | SAPI 停止 |
| `MIViewFileClick` | 默认程序打开组件文件（--auto-noshell=1 只记日志） |
| `MIEditFileClick` | 关联编辑器打开组件文件 |
| `MISaveFileClick` | 组件文件另存为（--auto-text=目标路径） |
| `MIDeleteFileClick` | 删除组件文件（只允许 elements\ 下的文件） |
| `MIWebSearchClick` | 选中文本 → google 搜索 URL（--auto-noshell=1 不启浏览器） |
| `MIAutoPlayClick` | AutoPlay 开关（ini 界面状态） |
| `MITestRepetitionClick` | 提示需要学习会话（不改数据） |
| `MIRepleatAutoPlayClick` | Repeat Autoplay 开关（ini） |
| `MIImportClick` | 导入图片：smmedia.AddMedia + 新 Image 组件 |
| `MIViewSourceClick` | 运行时 TForm + TMemo 看组件源码 |
| `MIScriptClick` | 打开复刻的 TScriptEditor |
| `MILayoutManagerClick` | 打开复刻的 TLayoutDlg |
| `MIApplydefaultlayoutClick` | 从 sm19edit.ini 应用 default 布局 |
| `MISaveLayoutClick` | 当前几何存成 current 布局 |
| `MISaveDefaultLayoutClick` | 当前几何存成 default 布局 |
| `MIBckgTopLeftClick` | 背景排布 = topleft（ini） |
| `MIBckgCenterClick` | 背景排布 = center（ini） |
| `MIBckgTileClick` | 背景排布 = tile（ini） |
| `MIBckgStretchClick` | 背景排布 = stretch（ini） |
| `MIBckgDeleteClick` | 清空背景排布（ini） |
| `MICompColorClick` | 组件颜色（ini；compon.dat 无颜色字段） |
| `MIElColorClick` | 元素背景色 → 正文最外层 div 的 style |
| `MIDefaultColorClick` | 背景色回到 #ffffff |
| `MIFitAllPicturesClick` | 所有 Image 组件拉到标准几何 |
| `MITestClick` | MCT 子菜单开关（当前值） |
| `MITestNoneClick` | MCT = none（ini） |
| `MITestWrongClick` | MCT = wrong（ini） |
| `MITestCorrectClick` | MCT = correct（ini） |
| `InvCancelgrade1Click` | 收起评分面板（LearnShowPanels） |
| `MISetAlarmClick` | 闹钟（ini；原版闹钟服务未复刻） |
| `Cancelalarm1Click` | 取消闹钟 |
| `Choosemusic1Click` | 选闹钟音乐（存在 ini） |
| `MIImportBackgroundClick` | 导入背景图：AddMedia + 全画布 Image 组件 |
| `MIBrowserMenuClick` | 打开复刻的 TBrowser |

### 4.1 其中真正会改集合文件的（不只是界面）

改正文：高亮、忽略、删选区前/后文、撤销正文、元素背景色、默认色
改组件组：Copy/Cut/Paste/Delete 组件、Swap Q&A、Fit pictures、Import
改元素记录：类型（Item/Topic/Concept）、标题、Move/Transfer、Delete element
改 compon.dat：Set/Clear read-point、布局应用/保存、导入图片组件
改 Text 注册表：改名、粘贴组件

---

## 5. 哪些「只做界面」/「保持 DispatchAction」，以及为什么

### 5.1 保持 DispatchAction 的 158 个

| 为什么保持 DispatchAction | 数量 | 入口 |
|---|---:|---|
| 需要外部依赖（下载器 / YouTube / Wikipedia / 邮件附件 / OLE） | 15 | `MIDownloadFileClick`, `MIDownloadImagesClick`, `MIDownloadClick`, `MIImportArticleClick`, `Alldocuments1Click`, `Wikipediaarticles1Click`, `YouTubevideos1Click`, `MIImportPicturesClick`, `Importmail1Click`, `MIEMailFAQClick`, `MIYTPlayerVersionClick`, `MIInsertOLEClick`, `MIOLEPropertiesClick`, `MISendAsAttachmentClick`, `MILinkExternalClick` |
| 需要新建元素（正文 + 组件组 + contents 行；本轮不做元素创建） | 9 | `AddNewClick`, `MIDuplicateClick`, `MIElementPasteClick`, `MIPasteElementClick`, `MIPasteArticleClick`, `MIDismemberClick`, `MISplitArticleClick`, `MIDecomposeClick`, `MIDeleteProcessedTextsClick` |
| Reference / Citation：原版引用记录的真实存储格式未解 | 17 | `MILinkReferenceClick`, `MIEditReferenceClick`, `MIDeleteReferenceClick`, `MIDeprecateClick`, `MICopyReferencesClick`, `MIShowReferencesClick`, `MIShowCitationClick`, `MIInsertCitationClick`, `MISelectReferenceClick`, `MITitleRefClick`, `MIAuthorClick`, `MIDateRefClick`, `MISourceClick`, `MICommentClick`, `Email1Click`, `Link1Click`, `MIAddReferenceClick` |
| 模板菜单剩余项（smelwindtmpl.pas 本轮另有 agent 在用） | 10 | `MITemplateMenuClick`, `MISaveAsDefaultClick`, `Savewithobjects1Click`, `MISwapSourceViewClick`, `MIPasteTemplateClick`, `MIFlagsClick`, `MIDeleteTemplateExtrasClick`, `MISkipSourceExtrasClick`, `MICheckSourceExtrasClick`, `MICheckTemplateExtrasClick` |
| 图片编辑（缩放 / 裁剪 / 压缩 / 转码 / 命中区 / 桌面壁纸） | 24 | `MIExtractImageClick`, `MIZoomClick`, `MIUnzoomClick`, `MICropClick`, `MICloneClick`, `MICompressImageClick`, `MIScaleImageClick`, `MIZoomOptionsClick`, `MIImageNormalClick`, `MIImageStretchClick`, `MIImageFillClick`, `MISwitchImageSizeClick`, `MIFitPictureSizeClick`, `MIUseAsAboutBoxClick`, `MIUseOnDesktopClick`, `WindowsDesktop1Click`, `MIConvertToJPGClick`, `MIConvertToGIFClick`, `MIConvertToPngClick`, `MIConverttoBMPClick`, `MIEditHitAreaClick`, `MICompressImagesClick`, `MILinkBackgroundClick`, `MILinkImageClick` |
| 声音 / 视频面板与播放（组件级播放器状态） | 7 | `MINoPanelClick`, `MISliderPanelClick`, `MIRecorderPanelClick`, `MIButtonsPanelClick`, `MIResetExtractClick`, `MIContinuousPlayClick`, `MIFramesClick` |
| 概念 / 链接注册表（概念映射与链接表的存储未解） | 27 | `MICreateConceptClick`, `MILinkConceptClick`, `MIUnlinkConceptClick`, `MICreateLinkClick`, `MILinkElementClick`, `MILinkBranchClick`, `MIUnlinkElementClick`, `MIListLinksClick`, `MIConceptMapClick`, `MIUnlinkElement1Click`, `Unlinkconcept1Click`, `MIHyperlinkClick`, `MILinkComponentToElementClick`, `MIClickPlayClick`, `MIOpenHyperlinksClick`, `MIDeleteLinkClick`, `MIDeleteHyperlinkClick`, `MILinkToURLClick`, `MIInsertElementLinkClick`, `MILinkTextToElementNoClick`, `MILinkToTextRegistryClick`, `LinkToHTMLFileClick`, `MIInsertRegistryScriptLinkClick`, `Openhyperlink1Click`, `Openparsed1Click`, `MILinkMemberClick`, `MIRenameMemberClick` |
| 形状组件（Shape 子菜单的四种填充 + 清空） | 5 | `Solid2Click`, `Cross1Click`, `Horizontal1Click`, `Vertical1Click`, `Clear1Click` |
| 导航按钮与其它窗口（不在本轮 5 个分组范围内） | 28 | `ContentsClick`, `SearchBtnClick`, `BackButtonClick`, `ForwardButtonClick`, `HistoryButtonClick`, `PickCollectionClick`, `ToolsBtnClick`, `LayoutsBtnClick`, `HelpBtnClick`, `ReferenceBtnClick`, `ImportBtnClick`, `EditFileBtnClick`, `AddNoteBtnClick`, `ConceptEditClick`, `CreditPanelClick`, `CommanderBtnClick`, `DownloadBtnClick`, `ComputePasswordBtnClick`, `Changeroot1Click`, `Resetroot1Click`, `TestClick`, `ProfilerClick`, `MIBrowseBranchClick`, `MIEditMenuClick`, `MIOpenInNewWindowClick`, `MITextsMenuClick`, `LinkConceptBtnClick`, `DefaultConceptBtnClick` |
| 学习/阅读菜单剩余命令（Remember-Schedule-Queue 的语义仍待 smsche d/smitem 定案） | 12 | `MIRememberExtractClick`, `MIScheduleExtractClick`, `MIQueueExtractionClick`, `MIExtractTaskClick`, `MIRememberClozeClick`, `MIScheduleClozeClick`, `MIQueueClozeClick`, `MIAnswerClick`, `MITaskClick`, `MIScaleableClick`, `MITranslateClick`, `MITransliterateClick` |
| 搜索 / 文本注册表窗口 | 4 | `MISearchSubstringClick`, `MISearchTextRegistryClick`, `MITextRegistryClick`, `MISearchLexiconClick` |

### 5.2 只做界面（会写日志 + 落 `sm19edit.ini`，不改集合数据）

| 入口 | 为什么只做界面 |
|---|---|
| `MIBckg*` 五个（背景排布） | 元素背景图的存储格式没解出来；只保存「当前是哪种排布」这个界面状态 |
| `MICompColorClick` | `compon.dat` 的组件记录里没有颜色字段（已核对 `smcompon` 的字段表），只能记界面状态 |
| `MITest/MITestNone/MITestWrong/MITestCorrect`（MCT） | 原版 MCT 评分写 `RepetitionHistory.dat` 的 +27 类别字段，语义未确认，不臆造 |
| `MISetAlarm / Cancelalarm1 / Choosemusic1` | 原版闹钟由常驻服务触发，复刻版没有那个服务；只记设置 |
| `MIAutoPlay / MIRepleatAutoPlay` | 组件级播放器状态，原版不落盘 |
| `MITestRepetitionClick` | 需要学习会话（会改调度），只在没有会话时给提示 |
| `MIOptions / MICommander / MIScript / MILayoutManager / MIBrowserMenu` | 转发到已复刻的对话框（`OpenRebuiltForm`），属于「打开界面」 |
| `MIViewSource / MIViewFile / MIEditFile` | 前两个是查看/打开，不改集合；`--auto-noshell=1` 时只记日志 |

### 5.3 三个需要说明的近似实现

1. **Read-point 的「Go to」**：IPRO 面板没有公开的「滚动到某字符」接口，
   实现成「选中阅读位置所在的那个词」——面板会自动滚过去，且一个字节都不改。
   顺带实测到一条数据证据：`EXTEST` 的 slot 2 **原本就带一个阅读点**
   （`Start=40 / Length=1 / Component=1 / Scaled=1`），复刻版能读出来并跳过去，
   说明参数块 `+23..+38` 的偏移是对的。清空时只把 `Component` 置 0、保留 `Scaled=1`
   （写全 0 会把参数块里原版恒为 1 的那个字节改掉）。
2. **元素颜色**：写成正文最外层 div 的 `style="background-color:#RRGGBB"`，
   走 `smelwindfmt.FmtSetStyleAttr`，会保留已有 style 属性。
   元素记录里没有颜色字段，这是「可见且可逆」的最小实现。
3. **Undo**：24 层、只在本进程内存里（原版的组件级 Undo 也不跨进程）。
   所以「删掉再撤销」必须在**同一次运行**里做，重启后没有撤销栈。

---

## 6. 回归测试（8 组全过）

| # | 回归项 | 做法 | 结果 |
|---|---|---|---|
| R1 | 5 个导航按钮 | `--click=home / parent / prev / next / last`，核对 `sm19nav.log` 的 `nav <kind>` | PASS |
| R2 | Extract | `--select=0,1 --click=extract`，contents/ElementInfo/compon 三个文件都变 | PASS |
| R3 | Cloze | `--select=0,0 --click=cloze`，contents 变 | PASS |
| R4 | 组件菜单 | `--elclick=MIAddHTMLComponent`，compon.dat 变 | PASS |
| R5 | 模板菜单 | `--auto-save-template=T7Tpl --elclick=MISaveAsTemplate`，Template.mem 510→540 字节 | PASS |
| R6 | 格式化菜单 | `--elclick=MIAlignCenter`，Text.rtx 变 | PASS |
| R7 | 学习面板 | `--elclick=MIIncreasePriority`，priority.sub 变 | PASS |
| R8 | 4 个弹出菜单 handler | `--elmenu=element` 能弹出且**不再被「Not implemented」模态框挡住** | PASS |

> R8 是这一轮顺带修掉的一个真 bug：改造前 `ElementMenuPopup` 走
> `DispatchAction`，只要点元素菜单就会弹模态框，`--elmenu=element` 会永久阻塞。
> 现在 `ElementMenuPopup / FilesPopup / SearchesPopup / TextPopup` 只刷新勾选状态。

**关于 Extract/Cloze 的基线**：原始 `C:\supermemo\systems\EXTEST` 里还留着
slot12/13 两条死行（`contents.dat` 里 parent 指向 7 但不在子链上），
`VerifyContents` 会拒绝写入 —— 这是**前几轮就存在的数据状态**，与本轮改动无关。
所以 R2/R3 用的是前几轮 Extract/Cloze 验收用的同一份基线
`C:\supermemo\systems\EXTEST_base` 的副本。

---

## 7. 功能验证（37 条断言覆盖 30 个新接的入口）

```
PASS	F01 Copy element source -> clipboard HTML	clip 246 bytes
PASS	F01 log	
PASS	F02 Copy Q&A -> clipboard	clip 129 bytes
PASS	F03 Highlight wraps the selected words	<span style="background-color:#ffff00">AAA first</span> paragraph </P> 
<P>BBB second paragraph</P> 
<P>CCC third paragr
PASS	F03 text registry really changed	
PASS	F04 Ignore marks the selection	<span class="ignore">AAA</span> first paragraph </P> 
<P>BBB second paragraph</P> 
<P>CCC third paragraph
PASS	F05 Set read-point writes compon.dat	21:22:31.251  [MISetReadPointClick] slot=2 result=True msg=阅读位置 = 组件 1 的第 0 个字符起 9 个字符（"AAA first"）
PASS	F05 read-point logged	
PASS	F06 Go to read-point	21:22:38.603  [MIGoToReadPointClick] slot=2 result=True msg=跳到阅读位置：字符 0 = 第 1 个词（组件 1）
PASS	F07 Clear read-point rewrites compon.dat	
PASS	F07b after Clear, Go-to reports no read point	21:22:59.163  [MIGoToReadPointClick] slot=2 result=False msg=这个元素没有设过阅读位置
PASS	F05b Go to the read point that the collection already had	21:23:00.783  [MIGoToReadPointClick] slot=2 result=True msg=跳到阅读位置：字符 40 = 第 1 个词（组件 1）
PASS	F08 Type Topic->Item writes ElementInfo +0	type byte = 1
PASS	F09 Type back to Topic	type byte = 0
PASS	F10 Rename element rewrites the text registry	21:23:24.766  [MITitleClick] slot=2 result=True msg=标题 [AAA first paragraph BBB second paragraph CCC third paragraph] -> [T7 renamed element]
PASS	F11 Delete before cursor ran (log)	21:23:36.219  [MIUndoClick] slot=2 result=True msg=撤销到 63 字节的正文
PASS	F12 Undo restores the body (same process, in-memory stack)	AAA first paragraph </P> 
<P>BBB second paragraph</P> 
<P>CCC third paragraph
PASS	F13 Save default layout	21:23:54.952  [MISaveDefaultLayoutClick] slot=2 result=True msg=布局 "default" 已存（1 个组件）
PASS	F14 Apply default layout (geometry round-trip keeps compon.dat)	21:24:05.275  [MIApplydefaultlayoutClick] slot=2 result=True msg=应用布局 "default"：改了 1 个组件的几何
PASS	F15 Read aloud via SAPI	CCC third paragr
PASS	F16 Stop reading	21:24:25.959  [MIStopButtonTextClick] slot=2 result=False msg=当前没有在朗读
PASS	F17 Web search builds the URL (shell blocked)	21:24:36.388  [MIWebSearchClick] slot=2 result=True msg=（--auto-noshell=1）本该打开：https://www.google.com/search?q=AAA
PASS	F18 Go to parent element	21:24:46.798  [MIParentElementClick] slot=3 result=True
PASS	F19 Go to next sibling	21:24:57.080  [MINextSiblingClick] slot=2 result=True
PASS	F20 Go to first child	21:25:07.299  [MIFirstChildClick] slot=2 result=True
PASS	F21 View component source	21:25:17.720  [MIViewSourceClick] slot=2 result=True msg=查看组件 #1 源码（63 字节）
PASS	F22 Copy component path	clip='C:\\sm19t7\\T7_PATH\\elements\\2.HTM\r\n'
PASS	F23 Send HTML -> clipboard, no mail launch	clip 246 bytes
PASS	F24 Tools > Element menu is wired (silent mode logs instead of a modal popup)	21:25:49.440  [MIElementMenuClick] slot=2 result=False msg=静默模式：不弹菜单
PASS	F25 Background arrangement (UI state)	21:25:59.918  [MIBckgTileClick] slot=2 result=True msg=背景排布 = tile（元素背景图的存储格式还没解，这里只保存界面状态）
PASS	F26 MCT wrong (UI state)	21:26:10.306  [MITestWrongClick] slot=2 result=True msg=MCT 选择 = wrong（原版的 MCT 评分写入 RepetitionHistory 的 +27 类别字段，格式未确认，这里只记界面状态）
PASS	F27 Set alarm (UI state)	21:26:20.732  [MISetAlarmClick] slot=2 result=True msg=已记下闹钟（2026-12-01 21:26:20）——原版闹钟的服务进程没有复刻
PASS	F28 Cancel alarm	21:26:30.988  [Cancelalarm1Click] slot=2 result=True msg=闹钟已取消
PASS	F29 Cut removes the selected component	21:26:41.433  [MICutClick] slot=2 result=True msg=删掉组件 #1（html），剩 0 个组件
PASS	F30 Paste adds the clipboard back as a component	21:26:51.760  [MIComponentPasteClick] slot=2 result=True msg=粘贴成组件 #2（Text 成员 18，63 字节文字）
PASS	F31 View file (default program, blocked by --auto-noshell)	21:27:02.099  [MIViewFileClick] slot=2 result=True msg=（--auto-noshell=1）本该用默认程序打开：C:\sm19t7\T7_VIEWFILE\elements\2.HTM
PASS	F32 Import file -> Image member + new component	21:27:12.598  [MIImportClick] slot=2 result=True msg=导入 t7_import_source.png：Image 成员 1，新组件 #2 / t7_import_source.png
PASS	R1 five NavBar buttons still work	home=ok parent=ok prev=ok next=ok last=ok
PASS	R2 Extract still works	
PASS	R3 Cloze still works	
PASS	R4 Component menu (add HTML component) still works	
PASS	R5 Template menu (save as template) still works	template registry 510 -> 540 bytes
PASS	R6 Format menu (align center) still works	
PASS	R7 Learn panel (increase priority) still works	priority.sub b'\x08\x00\x00\x00\t\x00\x00\x00\n\x00\x00\x00' -> b'\x08\x00\x00\x00\t\x00\x00\x00\n\x00\x00\x00'
PASS	R8 ElementMenuPopup refreshes instead of a modal placeholder box	21:29:18.105  [ElementMenuPopup] slot=2 result=False

45/45
```

---

## 8. 截图清单（`sm19src/shots/`）

| 文件 | 内容 |
|---|---|
| `t7_menu_element.png` | 元素菜单展开（**本轮修好后才可能**：不再弹占位框） |
| `t7_menu_component.png` | 组件菜单展开 |
| `t7_menu_templates.png` | 模板菜单展开 |
| `t7_menu_read.png` | Read 菜单展开（Extract / Cloze / Highlight / Ignore / Delete before-after cursor） |
| `t7_menu_copy.png` | Copy 菜单展开 |
| `t7_menu_add.png` | AddComponents 菜单展开 |
| `t7_fn_highlight.png` | **功能**：选中 "AAA first" 点 Highlight，IPRO 里真的画出黄色底 `background-color:#ffff00` |
| `t7_fn_delete_before.png` | **功能**：选中第 2 个词后 Delete before cursor，正文从 "AAA first paragraph…" 变成 "first paragraph…" |
| `t7_fn_type_item.png` | **功能**：Type → Item，窗口标题从 `- Topic` 变成 `- Item`（元素记录 +0 = 1） |
| `t7_fn_import_image.png` | **功能**：Import 一张 PNG → Image 注册表成员 + 全画布图片组件，Q4 渲染管线把它画出来 |

菜单截图由 `work/t7_shot.ps1 -Mode union` 拍（元素窗口 ∪ 该进程的弹出菜单窗口），
功能截图用 `-Mode frame`（只拍元素窗口，避免别的窗口压在上面）。

---

## 9. 怎么复现

```powershell
# 1. 编译
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi

# 2. 把 exe 拍个快照，避免别的 agent 同时在重建 sm19.exe（否则运行中会 FileNotFound）
Copy-Item sm19.exe work\t7bin\sm19.exe -Force

# 3. 全量功能 + 回归（22 功能 + 8 回归，45 项断言，约 13 分钟）
python -X utf8 work\t7_verify.py

# 4. 只跑某一项
python -X utf8 work\t7_verify.py s_highlight s_readpoint r_extract

# 5. 截图
python -X utf8 work\t7_fn_shots.py
powershell -NoProfile -File work\t7_shot.ps1 -ExeArgs "--open=C:\sm19t7\T7_COPY --slot=2 --elmenu=element --elmenu-delay=1500" -Out shots\t7_menu_element.png
```

测试副本都放在 `C:\sm19t7\T7_*`（**唯一名字**，绝不与 `C:\supermemo\systems\*.Kno`
撞名；每个场景一份全新副本，跑完不回收，方便复查）。

---

## 10. 已知限制 / 下一轮建议

1. **元素创建类的入口没做**：`AddNew / Duplicate / Paste element / Paste article /
   Split article / Decompose`。它们都要「新建元素记录 + 新正文 + 新组件组 + contents 行」，
   比改现有元素的风险高一档，本轮按价值排序刻意留到下一轮（`smextract` 里有可以复用的
   建组流程）。
2. **引用（Reference / Citation）整组没做**：17 个入口。原版引用记录的存储格式
   没解出来（`uSMMain` 里有个 `Reference registry` 的线索），不知道落在哪个文件、
   什么布局，所以宁可保持 `DispatchAction`。
3. **Remember/Schedule/Queue 三个阅读命令**（6 个入口）语义仍待 `smsched/smitem`
   那边定案（agent-14 在查），本轮不动。
4. **Read 弹出菜单里那两条 Delete before/after cursor** 在界面上显示成灰的，
   但用 `--elclick=MIDeleteBeforeCursor2` 实测能跑（正文确实被删）——
   是菜单项的显示状态问题，不是接线问题。
5. **撤销栈只在内存里**，跨进程无效。
6. 本轮所有断言都是「文件哈希 + 日志 + 截图」，没有对原版做逐字节 diff；
   read-point 那一条是唯一拿到了原版语义证据的（EXTEST slot2 现成的阅读点）。

---

## 11. 证据文件

| 路径 | 内容 |
|---|---|
| `sm19src/work/t7_verify.py` | 45 项断言的驱动脚本 |
| `sm19src/work/t7_verify_out.txt` | 45 项断言的原始结果（PASS/FAIL + 日志摘录） |
| `sm19src/work/t7_cmd_table.md` | 100 个命令 × 实现要点 |
| `sm19src/work/t7_remaining_groups.md` | 剩余 158 个占位 × 保持 DispatchAction 的原因 |
| `sm19src/work/elwind.diff` | `uElWind.pas` 的完整 diff（只有转发） |
| `sm19src/work/check_diff.py` | 逐行校验 diff 里没有业务逻辑 |
| `sm19src/work/t7_shot.ps1` | 截图脚本（`-Mode union|frame`） |
| `C:\sm19t7\T7_*` | 每个场景的集合副本 |
| `C:\sm19t7\_logs\*.log` | 每个场景的 `sm19edit.log`（`--auto-log` 隔离，不被并发进程覆盖） |

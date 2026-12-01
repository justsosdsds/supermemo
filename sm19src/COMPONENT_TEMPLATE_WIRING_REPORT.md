# 元素窗口：组件菜单（P0）+ 模板菜单（P1）接线报告

任务：把 `units/uElWind.pas` 里 384 个 `DispatchAction` 占位事件中的**组件菜单**（P0）
和**模板菜单**（P1）接到真实实现上。约束：不把代码堆进 123 KB 的 `uElWind.pas`。

- 必须改：`units/uElWind.pas`（只加 uses + 转发 + 组件条刷新 + 1 个 WiredAction 小工具）、`sm19.lpi`（登记 3 个单元）
- 必须新建：`units/smelwindcomp.pas`（组件菜单）、`units/smelwindtmpl.pas`（模板菜单）
- 另改：`sm19.lpr`（自动化钩子，和之前几轮同一条路子）
- **没改**：任何 `.lfm`、`units/` 下其它文件（`smtemplate.pas` 只 `uses`，不碰）、
  `C:\supermemo\systems\` 一个字节；用户/其它 agent 的 sm19 进程没动；没有 git commit

## 1. 结论

| 项 | 结果 |
|---|---|
| 编译 | `C:\lazarus\lazbuild.exe sm19.lpi` 通过，Linking `sm19.exe` |
| 组件菜单 P0 已接线 | **28 个 handler**（组件组读写 21 + 模式/选择/弹菜单 7） |
| 模板菜单 P1 已接线 | **7 个 handler**（应用/强制应用/添加/保存/拆除/存文件/读文件） |
| 顺手修 | Extract / Cloze / 6 个导航 handler 的占位模态框（改走 WiredAction，业务不变） |
| 其余菜单项 | **341 个 handler 仍然直接 `DispatchAction`**，点了弹 Not implemented（原行为），实测不崩 |
| 端到端 | 加 HTML 组件 + 改几何 → 原版 SM19 打开副本：右半边出现新组件（黄框），正文完好 |
| 模板端到端 | 应用 Occlusion 模板 → 原版 SM19 打开副本：按模板渲染，与 D2 的证据同形 |
| 回归 | Extract / Cloze / 导航全部通过（见第 6 节） |

## 2. 实现结构（为什么这样拆）

```
uElWind.pas (interface)  -- 不 uses 新单元，避免接口循环
      |  implementation uses smelwindcomp, smelwindtmpl, smsettings
      v
smelwindcomp.pas  -- 组件组读写 / 组件条 / 几何 / 顺序 / 平铺 / 模式
      ^
      |  uses（复用组件组 API 与组件条）
smelwindtmpl.pas  -- 模板菜单；uses smtemplate（D2 交付的注册表读写）
```

每个已接线的 handler 形状都一样（以加 HTML 组件为例）：

```pascal
procedure TElWind.MIAddHTMLComponentClick(Sender: TObject);
begin
  if ElWindAddHtmlComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddHTMLComponentClick');   { 保留原 DispatchAction 调用点 }
end;
```

`WiredAction` 只是在调用 `DispatchAction` 前后把 `smactions.SuppressActions` +1/-1。
原因：`DispatchAction` 对未注册的 handler 会弹「Not implemented yet」模态框，
真实动作已经跑完再弹框会挡住后续操作（现有 Extract/Cloze 就是这个毛病，本轮一并修掉）。
**调用点保留**，行为改为静默。

### 2.1 组件组写盘策略（smelwindcomp）

- 元素组件组的唯一真相是 `info/compon.dat` + 元素记录 `+6 componPos`；
- **长度不变**（改几何 / displayAt / isFullHtml / 重排）→ 新块与旧块 span 相同，
  **原地覆盖**，元素记录不动，不产生垃圾；
- **增删组件**（长度变化）→ `smcomponwr.AppendBlock` 追加到文件末尾，
  元素记录 `+6` 指向新块（和 `smextract` 建新元素组同一条路径）；旧块留成孤儿，
  `ScanGroups` 全覆盖不受影响；
- 删到 0 个 → `componPos := -1`（合法状态）；
- 落盘统一走 `smextract.CommitFiles` 两阶段；写前必跑 `VerifyTiling`；
- 模板文件加载把 `Text.rtx/mem/lst/ptr` 四份文件和元素文件**并进同一次提交**
  （`ElWindWriteComponentsEx` 的 ExtraFiles），失败全回滚。

### 2.2 运行时组件条（为什么元素窗口看得见变化）

复刻版的元素窗口目前只渲染「第一个 HTML 组件的正文」，没有逐组件渲染。
为了让组件菜单有真实作用对象，`smelwindcomp` 在 `ScrollBox1` 左侧建了一个运行时
`TCheckListBox`（Name=`ElCompBar`，挂在 TElWind 上，不需要改 `.lfm`、不加类字段）：

- 每行 = 一个组件：`序号.类型 面 WxH`（Q=255 问题面，A=223 答案面）；
- 选中行 = 当前组件，组件菜单所有操作作用在它身上；
- 复选框 = **临时**显示/隐藏（只影响本次显示；取消勾选第一个 HTML 组件会隐藏正文面板）；
- 标题显示模式 `[presentation|editing|dragging]`，模板关联时显示 `tpl#成员号`；
- 底部状态行显示最近一次操作/选中组件详情，并写 `sm19comp.log`。

## 3. 接线清单

统计（由 `.lfm` 菜单树 + 实际 handler 生成，全文见 `work/agt4_inventory.md`）：

| 菜单 | 项数 | 本轮 wired | 仍 DispatchAction |
|---|---:|---:|---:|
| ComponentMenu（组件右键菜单） | 212 | 11 | 154 |
| AddComponents（添加组件/模式） | 10 | 9 | 0 |
| ElementMenu 组件相关项 | 11 | 10 | 0（MIFitAllPictures 未接） |
| ElementMenu > &Template 子树 | 22 | 7 | 10 |
| Templates 右键菜单 | 5 | 4 | 1 |

> 注：任务书估的「P0 ~80 / P1 ~30」是按菜单项数量的粗估。实测 ComponentMenu 有
> 212 个对象（含分隔符/容器），其中 154 个是文本、图像、声音、链接、脚本的专项操作，
> 不在本轮「添加/删除/调整/显示/全屏/隐藏」7 类功能内，按任务书约定保留 DispatchAction。

### 3.1 P0 已接线的 28 个 handler

| handler | 动作 | 写盘 |
|---|---|---|
| MIAddHTMLComponentClick | 追加 HTML 组件（`$1C0D`，registryId=0） | AppendBlock |
| MIAddTextComponentClick | 追加纯文本组件（`$2200`） | AppendBlock |
| MIAddImageClick | 追加 image 组件（`$1902`，registryId=0，**按约定不碰 Image.mem**） | AppendBlock |
| MIAddSoundClick | 追加 sound 组件（`$3003`） | AppendBlock |
| MIAddVideoClick | 追加 video 组件（`$1F04`） | AppendBlock |
| MIDeleteComponentClick | 删除选中组件（没选中时删最后一个） | AppendBlock / cpos=-1 |
| MIDeleteComponentsClick | 删除全部组件 | cpos=-1 |
| MIDisplayAtClick | 选中组件 255↔223 切换 | 原地 |
| MIPlayAtClick | 同上（声音/视频的 Play at 用同一个字节） | 原地 |
| MIFullHTMLClick | HTML 组件 isFullHtml 取反 | 原地（组件内 +17） |
| MIFullScreenClick | 只有 1 个组件时套 `GEO_SINGLE`（100/200/9700/9300） | 原地 |
| MIAlignmentClick | 打开现成的 `uChangeCompSize` 对话框改 x/y/w/h | 原地 |
| MIFitComponentSizeClick | 所有组件套用选中组件的几何 | 原地 |
| MITileComponentsClick | 平铺：cols=ceil(sqrt(n)) 网格，铺满 9700x9300 区 | 原地 |
| ComponentOrder1Click | 组件顺序对话框（选目标位置）/ `--auto-order` | 原地 |
| MISendToBackClick | 选中组件挪到第 0 位（原版 Hint：藏到其它组件后面） | 原地 |
| Tab1Click | 选中下一个组件 | 无 |
| ShiftTab1Click | 选中上一个组件 | 无 |
| MISelectPreviousComponentsClick | 同上 | 无 |
| SelectNextComponent1Click | 选中下一个 | 无 |
| MIDisplayClick / MIEditingmodeClick / MIPresentationmodeClick | 切到 presentation（组件条标题） | 无 |
| MIEditClick | 切到 editing | 无 |
| MIDragClick / MIDraggingmodeClick | 切到 dragging | 无 |
| MISwitchModeClick | presentation→editing→dragging 循环 | 无 |
| MIComponentMenuClick | 在鼠标处弹出真实 `ComponentMenu` | 无 |
| ComponentMenuPopup | 菜单 OnPopup：记录（原来会弹占位框，菜单根本展不开） | 无 |

### 3.2 P1 已接线的 7 个 handler

| handler | 动作 |
|---|---|
| MIApplyTemplateClick | `smtemplate.ApplyTemplate`：只写元素 +61 / Template.mem / Template.lst，**compon.dat 不动** |
| MIImposeTemplateClick | 把模板组件组烘焙进元素自己的组件组（registryId 按旧 HTML 顺序映射），+61 清 0 |
| MIAddTemplateClick | 把模板组件追加到元素现有组件后面（+61 不变） |
| MISaveAsTemplateClick | `smtemplate.SaveAsTemplate`：compon.dat 末尾追加组副本 + Template.rtx/mem/ptr |
| MIDetachTemplateClick | 元素 +61 清 0（最小实现；useCount/链摘除没有 API，见限制） |
| MISaveToFileClick | 当前正文原样写成 `.htm` |
| MILoadTemplateFromFileClick | `.htm` 内容注册成新 Text 成员，挂到第一个 HTML 组件，正文/HTM/注册表同一次提交 |

### 3.3 完整菜单表（哪些 wired / 哪些 DispatchAction）

### P1 模板菜单（ElementMenu > &Template 子树）

| 菜单项 | 变量名 | OnClick | 状态 |
|---|---|---|---|
|   &Save as template | `MISaveAsTemplate` | `MISaveAsTemplateClick` | **wired** |
|   Save as default | `MISaveAsDefault` | `MISaveAsDefaultClick` | DispatchAction |
|   Save with objects | `Savewithobjects1` | `Savewithobjects1Click` | DispatchAction |
|   - | `N28` | `-` | container |
|   &Apply template | `MIApplyTemplate` | `MIApplyTemplateClick` | **wired** |
|   &Detach template | `MIDetachTemplate` | `MIDetachTemplateClick` | **wired** |
|   Impose template | `MIImposeTemplate` | `MIImposeTemplateClick` | **wired** |
|   Add template | `MIAddTemplate` | `MIAddTemplateClick` | **wired** |
|   - | `N29` | `-` | container |
|   View source | `MISwapSourceView` | `MISwapSourceViewClick` | DispatchAction |
|   - | `N6` | `-` | container |
|   Save to file | `MISaveToFile` | `MISaveToFileClick` | **wired** |
|   Load from file | `MILoadTemplateFromFile` | `MILoadTemplateFromFileClick` | **wired** |
|   - | `N9` | `-` | container |
|   Copy template | `Copytemplate1` | `MICopyToClipboardClick` | DispatchAction |
|   Paste template | `MIPasteTemplate1` | `MIPasteTemplateClick` | DispatchAction |
|   - | `N36` | `-` | container |
|   Template flags | `MIFlags` | `MIFlagsClick` | DispatchAction |
|       Delete template extras | `MIDeleteTemplateExtras` | `MIDeleteTemplateExtrasClick` | DispatchAction |
|       Skip source extras | `MISkipSourceExtras` | `MISkipSourceExtrasClick` | DispatchAction |
|       Check source | `MICheckSourceExtras` | `MICheckSourceExtrasClick` | DispatchAction |
|       Check template | `MICheckTemplateExtras` | `MICheckTemplateExtrasClick` | DispatchAction |

### P1 「Templates」右键菜单（Templates popup，5 项）

| 菜单项 | 变量名 | OnClick | 状态 |
|---|---|---|---|
|   Apply template | `MIApplyTemplate2` | `MIApplyTemplateClick` | **wired** |
|   Save template | `MISaveTemplate` | `MISaveAsTemplateClick` | **wired** |
|   Save as default | `MISaveTemplateAsDefault` | `MISaveAsDefaultClick` | DispatchAction |
|   Impose template | `MIImposeTemplate2` | `MIImposeTemplateClick` | **wired** |
|   Detach template | `MIDetachTemplate2` | `MIDetachTemplateClick` | **wired** |

### P0 组件菜单（ComponentMenu popup）

| 菜单项 | 变量名 | OnClick | 状态 |
|---|---|---|---|
|   &Reading | `MIReading` | `-` | container |
|       Remember extract | `MIRememberExtract` | `MIRememberExtractClick` | DispatchAction |
|       Schedule extract | `MIScheduleExtract` | `MIScheduleExtractClick` | DispatchAction |
|       Queue extract | `MIQueueExtraction` | `MIQueueExtractionClick` | DispatchAction |
|       Task extract | `MIExtractTask` | `MIExtractTaskClick` | DispatchAction |
|       - | `N19` | `-` | container |
|       Remember cloze | `MIRememberCloze` | `MIRememberClozeClick` | DispatchAction |
|       Schedule cloze | `MIScheduleCloze` | `MIScheduleClozeClick` | DispatchAction |
|       Queue cloze | `MIQueueCloze` | `MIQueueClozeClick` | DispatchAction |
|       - | `N50` | `-` | container |
|       Delete before cursor | `MIDeletePriorText` | `MIDeleteBeforeCursorClick` | DispatchAction |
|       Delete after cursor | `MIDeleteAfterText` | `MIDeleteAfterTextClick` | DispatchAction |
|       Delete processed text | `MIDeleteProcessedTexts` | `MIDeleteProcessedTextsClick` | DispatchAction |
|       Split | `Split1` | `-` | container |
|           Insert splitline | `MIInsertHorizontalLine` | `MIInsertHorizontalLineClick` | DispatchAction |
|           Split article | `MISplitArticle` | `MISplitArticleClick` | DispatchAction |
|       Decompose | `MIDecompose` | `MIDecomposeClick` | DispatchAction |
|       - | `N26` | `-` | container |
|       Read-points | `Readpoints1` | `-` | container |
|           &Set read-point | `MISetReadPoint` | `MISetReadPointClick` | DispatchAction |
|           &Go to read-point | `MIGoToReadPoint` | `MIGoToReadPointClick` | DispatchAction |
|           &Clear read-point | `MIClearReadPoint` | `MIClearReadPointClick` | DispatchAction |
|       - | `N23` | `-` | container |
|       &E-mail | `MIEMail` | `MIEMailClick` | DispatchAction |
|       &E-mail FAQ | `MIEMailFAQ` | `MIEMailFAQClick` | DispatchAction |
|       - | `N58` | `-` | container |
|       &Highlight | `MIHighlight` | `MIHighlightClick` | DispatchAction |
|       &Ignore | `MIIgnoreText` | `MIIgnoreTextClick` | DispatchAction |
|   Te&xt | `MITextsMenu` | `MITextsMenuClick` | DispatchAction |
|       &Style | `MIStyle` | `-` | container |
|           &New style | `MINewStyle` | `MINewStyleClick` | DispatchAction |
|           &Link style | `Linkstyle1` | `MILinkStyleClick` | DispatchAction |
|           &Edit style | `MIEditStyle` | `MIEditStyleClick` | DispatchAction |
|           &Default style | `MIDefaultStyle` | `MIDefaultStyleClick` | DispatchAction |
|           - | `N02` | `-` | container |
|           Edit file | `MIEditStylesheet` | `MIEditStylesheetClick` | DispatchAction |
|       &Font | `Font1` | `-` | container |
|           &New font | `MINewFont` | `MINewFontClick` | DispatchAction |
|           &Link font | `MILinkFont` | `MILinkFontClick` | DispatchAction |
|           &Edit font | `MIEditFont` | `MIEditFontClick` | DispatchAction |
|           &Default font | `MIDefaultFont` | `MIDefaultFontClick` | DispatchAction |
|           &Font color | `MIFontColor` | `MIFontColorClick` | DispatchAction |
|       - | `N24` | `-` | container |
|       &Alignment | `MITextAlignment` | `MITextAlignmentClick` | DispatchAction |
|           &Left | `MIAlignLeft` | `MIAlignLeftClick` | DispatchAction |
|           &Center | `MIAlignCenter` | `MIAlignCenterClick` | DispatchAction |
|           &Right | `MIAlignRight` | `MIAlignRightClick` | DispatchAction |
|           - | `N14` | `-` | container |
|           RTL text | `MIRTL` | `MIRTLClick` | DispatchAction |
|           RTL alignments | `MIDefaultRTL` | `MIDefaultRTLClick` | DispatchAction |
|       &Transparent | `MITransparent` | `MITransparentClick` | DispatchAction |
|       Case sensitive | `MICaseSensitive` | `MICaseSensitiveClick` | DispatchAction |
|       - | `N25` | `-` | container |
|       Full &HTML | `MIFullHTML` | `MIFullHTMLClick` | **wired** |
|       Paste HTML | `MIPasteHTML` | `MIPasteHTMLClick` | DispatchAction |
|       Read only | `MIReadOnly` | `MIReadOnlyClick` | DispatchAction |
|       - | `N8` | `-` | container |
|       Convert | `MIConvert` | `-` | container |
|           Filter | `MIFilter` | `MIFilterClick` | DispatchAction |
|           Plain text | `MIPlainText` | `MIPlainTextClick` | DispatchAction |
|           Parse HTML | `MIParseHTML` | `MIParseHTMLClick` | DispatchAction |
|           Clean lead HTML | `MICleanleadHTML` | `MICleanleadHTMLClick` | DispatchAction |
|           - | `N60` | `-` | container |
|           Unit conversion | `MIUnitConversion` | `MIUnitConversionClick` | DispatchAction |
|           - | `N47` | `-` | container |
|           Decode UTF-8 | `MIDecodeUTF8` | `MIDecodeUTF8Click` | DispatchAction |
|           Encode UTF-8 | `MIEncodeUTF8` | `MIEncodeUTF8Click` | DispatchAction |
|           ANSI to Unicode | `MIUnicode` | `MIUnicodeClick` | DispatchAction |
|       &Case | `MICase` | `-` | container |
|           lowercase | `MICaseLower` | `MICaseLowerClick` | DispatchAction |
|           UPPERCASE | `MICaseUpper` | `MICaseUpperClick` | DispatchAction |
|           Sentence case. | `MICaseCapitalized` | `MICaseCapitalizedClick` | DispatchAction |
|       - | `N46` | `-` | container |
|       Spell-check | `MISpellCheck` | `MISpellCheckClick` | DispatchAction |
|   &Image | `MIImageMenu` | `MIImageMenuClick` | DispatchAction |
|       &Extract | `MIExtractImage` | `MIExtractImageClick` | DispatchAction |
|       - | `N54` | `-` | container |
|       &Zoom and trim | `MIZoom` | `MIZoomClick` | DispatchAction |
|       &Unzoom | `MIUnzoom` | `MIUnzoomClick` | DispatchAction |
|       &Crop | `MICrop` | `MICropClick` | DispatchAction |
|       C&lone | `MIClone` | `MICloneClick` | DispatchAction |
|       Com&press | `MICompressImage` | `MICompressImageClick` | DispatchAction |
|       Scale | `MIScaleImage` | `MIScaleImageClick` | DispatchAction |
|       Process | `MIZoomOptions` | `MIZoomOptionsClick` | DispatchAction |
|       - | `N56` | `-` | container |
|       &Stretch | `MIImageSize` | `MIImageSizeClick` | DispatchAction |
|           &Normal | `MIImageNormal` | `MIImageNormalClick` | DispatchAction |
|           &Proportional | `MIImageStretch` | `MIImageStretchClick` | DispatchAction |
|           &Filled | `MIImageFill` | `MIImageFillClick` | DispatchAction |
|           - | `N39` | `-` | container |
|           Switch | `MISwitchImageSize` | `MISwitchImageSizeClick` | DispatchAction |
|       Fit size | `MIFitPictureSize` | `MIFitPictureSizeClick` | DispatchAction |
|       &Transparent | `MIImageTransparent` | `MITransparentClick` | DispatchAction |
|       &Use as | `Use1` | `-` | container |
|           About Box picture | `MIUseAsAboutBox` | `MIUseAsAboutBoxClick` | DispatchAction |
|           SuperMemo background | `MIUseOnDesktop` | `MIUseOnDesktopClick` | DispatchAction |
|           Windows Desktop | `WindowsDesktop1` | `WindowsDesktop1Click` | DispatchAction |
|       Send | `MISendPicture` | `MISendPictureClick` | DispatchAction |
|       Convert | `Convert2` | `-` | container |
|           Convert to &JPEG | `MIConvertToJPG` | `MIConvertToJPGClick` | DispatchAction |
|           Convert to &GIF | `MIConvertToGIF` | `MIConvertToGIFClick` | DispatchAction |
|           Convert to &PNG | `MIConvertToPng` | `MIConvertToPngClick` | DispatchAction |
|           Convert to &BMP | `MIConverttoBMP` | `MIConverttoBMPClick` | DispatchAction |
|       - | `N57` | `-` | container |
|       &Edit hit-area | `MIEditHitArea` | `MIEditHitAreaClick` | DispatchAction |
|   &Sound and video | `MISoundMenu` | `MISoundMenuClick` | DispatchAction |
|       &Panel | `MIPanel` | `-` | container |
|           &None | `MINoPanel` | `MINoPanelClick` | DispatchAction |
|           &Slider | `MISliderPanel` | `MISliderPanelClick` | DispatchAction |
|           &Recorder | `MIRecorderPanel` | `MIRecorderPanelClick` | DispatchAction |
|           &Extractor | `MIButtonsPanel` | `MIButtonsPanelClick` | DispatchAction |
|       Reset extract | `MIResetExtract` | `MIResetExtractClick` | DispatchAction |
|       Continuous | `MIContinuousPlay` | `MIContinuousPlayClick` | DispatchAction |
|       Full screen | `MIFullScreen` | `MIFullScreenClick` | **wired** |
|       &Frames | `MIFrames` | `MIFramesClick` | DispatchAction |
|   &Script | `MIScript` | `MIScriptClick` | DispatchAction |
|   Shape | `MIShapeMenu` | `-` | container |
|       &Solid | `Solid2` | `Solid2Click` | DispatchAction |
|       &Cross | `Cross1` | `Cross1Click` | DispatchAction |
|       &Horizontal | `Horizontal1` | `Horizontal1Click` | DispatchAction |
|       &Vertical | `Vertical1` | `Vertical1Click` | DispatchAction |
|       Clea&r | `Clear1` | `Clear1Click` | DispatchAction |
|   Copy/Cut/Paste | `MICopyCutPaste` | `MICopyCutPasteClick` | DispatchAction |
|       Undo | `MIUndo` | `MIUndoClick` | DispatchAction |
|       - | `N33` | `-` | container |
|       Cut | `MICut` | `MICutClick` | DispatchAction |
|       Copy | `MICopy` | `MICopyClick` | DispatchAction |
|       Paste  | `MIComponentPaste` | `MIComponentPasteClick` | DispatchAction |
|       Delete | `MIDeleteContent` | `MIDeleteContentClick` | DispatchAction |
|       - | `N34` | `-` | container |
|       Select all | `MISelectAll` | `MISelectAllClick` | DispatchAction |
|       - | `N53` | `-` | container |
|       Copy transcription | `MICopyTranscription` | `MICopyTranscriptionClick` | DispatchAction |
|   Lin&ks | `MILinksMenu` | `-` | container |
|       &Registry member | `MILinkMember` | `MILinkMemberClick` | DispatchAction |
|       Rename | `MIRenameMember` | `MIRenameMemberClick` | DispatchAction |
|       &Hyperlink | `MIHyperlink` | `MIHyperlinkClick` | DispatchAction |
|       Hyperlink &number | `MIHyperlinkNumber` | `MILinkComponentToElementClick` | DispatchAction |
|       - | `N2` | `-` | container |
|       &Style | `MILinkStyle` | `MILinkStyleClick` | DispatchAction |
|       &Font | `MIFontLink` | `MILinkFontClick` | DispatchAction |
|       &Play on click | `MIClickPlay` | `MIClickPlayClick` | DispatchAction |
|       External file | `MILinkExternal` | `MILinkExternalClick` | DispatchAction |
|       - | `N22` | `-` | container |
|       Open hyperlinks | `MIOpenHyperlinks` | `MIOpenHyperlinksClick` | DispatchAction |
|       - | `N17` | `-` | container |
|       &Delete registry link | `MIDeleteLink` | `MIDeleteLinkClick` | DispatchAction |
|       Delete hyperlink | `MIDeleteHyperlink` | `MIDeleteHyperlinkClick` | DispatchAction |
|   Download file | `MIDownloadFile` | `MIDownloadFileClick` | DispatchAction |
|   &Web search | `MIWebSearch` | `MIWebSearchClick` | DispatchAction |
|   Open in &new window | `MIOpenInNewWindow` | `MIOpenInNewWindowClick` | DispatchAction |
|   - | `N55` | `-` | container |
|   &Answer | `MIAnswer` | `MIAnswerClick` | DispatchAction |
|   &MCT | `MITest` | `MITestClick` | DispatchAction |
|       &None | `MITestNone` | `MITestNoneClick` | DispatchAction |
|       &Wrong | `MITestWrong` | `MITestWrongClick` | DispatchAction |
|       &Correct | `MITestCorrect` | `MITestCorrectClick` | DispatchAction |
|   &Color | `MICompColor` | `MICompColorClick` | DispatchAction |
|   Default color | `MIDefaultColor` | `MIDefaultColorClick` | DispatchAction |
|   Display at | `MIDisplayAt` | `MIDisplayAtClick` | **wired** |
|   Play at | `MIPlayAt` | `MIPlayAtClick` | **wired** |
|   - | `N32` | `-` | container |
|   Reference | `MIReference` | `-` | container |
|       Select | `MISelectReference` | `MISelectReferenceClick` | DispatchAction |
|       Title | `MITitleRef` | `MITitleRefClick` | DispatchAction |
|       Author | `MIAuthor` | `MIAuthorClick` | DispatchAction |
|       Date | `MIDateRef` | `MIDateRefClick` | DispatchAction |
|       Source | `MISource` | `MISourceClick` | DispatchAction |
|       E-mail | `Email1` | `Email1Click` | DispatchAction |
|       Link | `Link1` | `Link1Click` | DispatchAction |
|       Comment | `MIComment` | `MICommentClick` | DispatchAction |
|       - | `N11` | `-` | container |
|       Edit | `MIEditReferences` | `MIEditReferenceClick` | DispatchAction |
|       - | `N62` | `-` | container |
|       Download | `MIDownload` | `MIDownloadClick` | DispatchAction |
|   Find in article | `MISearchText` | `MISearchTextClick` | DispatchAction |
|   Insert HTML &link | `MIHTML` | `-` | container |
|       Web address | `MILinkToURL` | `MILinkToURLClick` | DispatchAction |
|       &Element | `MIInsertElementLink` | `MIInsertElementLinkClick` | DispatchAction |
|       E&lement number | `MILinkToElementNo` | `MILinkTextToElementNoClick` | DispatchAction |
|       Text registry | `MILinkToTextRegistry` | `MILinkToTextRegistryClick` | DispatchAction |
|       HTML file | `LinkToHTMLFile` | `LinkToHTMLFileClick` | DispatchAction |
|       Registry image | `MILinkImage` | `MILinkImageClick` | DispatchAction |
|       Registry script | `MIInsertRegistryScriptLink` | `MIInsertRegistryScriptLinkClick` | DispatchAction |
|   Download images | `MIDownloadImages` | `MIDownloadImagesClick` | DispatchAction |
|   Insert OLE object | `MIInsertOLE` | `MIInsertOLEClick` | DispatchAction |
|   OLE properties | `MIOLEProperties` | `MIOLEPropertiesClick` | DispatchAction |
|   &Button text | `MIButtonText` | `-` | container |
|       &Play | `MIPlayButtonText` | `MIPlayButtonTextClick` | DispatchAction |
|       &Stop | `MIStopButtonText` | `MIStopButtonTextClick` | DispatchAction |
|   - | `MenuItem4` | `-` | container |
|   &Delete component | `MIDeleteComponent` | `MIDeleteComponentClick` | **wired** |
|   &File | `MIEditMenu` | `MIEditMenuClick` | DispatchAction |
|       &View file | `MIViewFile` | `MIViewFileClick` | DispatchAction |
|       Edit file | `MIEditFile` | `MIEditFileClick` | DispatchAction |
|       &Import file | `MIImport` | `MIImportClick` | DispatchAction |
|       &Save file | `MISaveFile` | `MISaveFileClick` | DispatchAction |
|       Delete file | `MIDeleteFile` | `MIDeleteFileClick` | DispatchAction |
|       Copy path | `MICopyPath` | `MICopyPathClick` | DispatchAction |
|       - | `N44` | `-` | container |
|       View source | `MIViewSource` | `MIViewSourceClick` | DispatchAction |
|       Paste special | `MIPasteSpecial` | `-` | container |
|       - | `N35` | `-` | container |
|       Select previous component | `MISelectPreviousComponents` | `MISelectPreviousComponentsClick` | **wired** |
|       Select next component | `SelectNextComponent1` | `SelectNextComponent1Click` | **wired** |
|   &Mode | `MICompMode` | `MICompModeClick` | DispatchAction |
|       Presentation mode | `MIDisplay` | `MIDisplayClick` | **wired** |
|       Editing mode | `MIEdit` | `MIEditClick` | **wired** |
|       Dragging mode | `MIDrag` | `MIDragClick` | **wired** |
|       - | `N13` | `-` | container |
|       &Send to back | `MISendToBack` | `MISendToBackClick` | **wired** |
|   Browser menu | `MIBrowserMenu` | `MIBrowserMenuClick` | DispatchAction |

### P0 添加组件 / 模式（AddComponents popup）

| 菜单项 | 变量名 | OnClick | 状态 |
|---|---|---|---|
|   Add HTML text | `MIAddHTMLComponent` | `MIAddHTMLComponentClick` | **wired** |
|   Add plain text | `MIAddTextComponent` | `MIAddTextComponentClick` | **wired** |
|   Add image | `MIAddImage` | `MIAddImageClick` | **wired** |
|   Add sound | `MIAddSound` | `MIAddSoundClick` | **wired** |
|   Add video | `MIAddVideo` | `MIAddVideoClick` | **wired** |
|   - | `N69` | `-` | container |
|   Presentation mode | `MIPresentationMode2` | `MIDisplayClick` | **wired** |
|   Editing mode | `MIEditingMode2` | `MIEditingmodeClick` | **wired** |
|   Dragging mode | `MIDraggingMode2` | `MIDraggingmodeClick` | **wired** |
|   Switch mode | `MISwitchMode` | `MISwitchModeClick` | **wired** |

### P0 元素菜单里的组件项（ElementMenu > 组件相关，11 项）

| 菜单项 | 变量名 | OnClick | 状态 |
|---|---|---|---|
| Switch | \MISwitchComponentMode\ | \MISwitchModeClick\ | **wired** |
| Component &order | \ComponentOrder1\ | \ComponentOrder1Click\ | **wired** |
| &Tile components | \MITileComponents\ | \MITileComponentsClick\ | **wired** |
| Fit sizes | \MIFitComponentSize\ | \MIFitComponentSizeClick\ | **wired** |
| Fit pictures | \MIFitAllPictures\ | \MIFitAllPicturesClick\ | DispatchAction |
| Compress images | \MICompressImages\ | \MICompressImagesClick\ | DispatchAction |
| &Alignment and size | \MIAlignment\ | \MIAlignmentClick\ | **wired** |
| &Next component | \Tab1\ | \Tab1Click\ | **wired** |
| &Previous component | \ShiftTab1\ | \ShiftTab1Click\ | **wired** |
| Delete components | \MIDeleteComponents\ | \MIDeleteComponentsClick\ | **wired** |
| Delete element | \MIDeleteElement\ | \MIDeleteElementClick\ | DispatchAction |


## 4. 两个新单元的接口

### `units/smelwindcomp.pas`（组件菜单）

```pascal
type
  TSMCompSpec = record            { 一个组件的可写描述 }
    TypeHeader: Word;
    Geo: TSMComponentGeometry;    { smcomponwr: left/top/width/height/displayAt/isFullHtml }
    RegistryId: LongInt;
  end;
  TSMCompSpecs = array of TSMCompSpec;
  TElCompBar = class(TPanel)      { 运行时组件条 }
    procedure SetTarget(AColl: TSMCollection; Slot: Integer);
    procedure SetMode(const AMode: string);
    function SelIndex: Integer;
    procedure SelIndexSet(Value: Integer);
  end;

function ElWindReadComponents(AColl: TSMCollection; Slot: Integer;
  out Specs: TSMCompSpecs; out ComponPos: Integer): Boolean;
function ElWindWriteComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const Specs: TSMCompSpecs; const NewBody: string; WriteBody: Boolean;
  SetTemplateId: Boolean; TemplateId: Integer; out Msg: string): Boolean;
function ElWindWriteComponentsEx(..., const ExtraFiles: TSMFileWrites;
  out Msg: string): Boolean;

function ElWindAddHtmlComponent / AddTextComponent / AddImageComponent /
         AddSoundComponent / AddVideoComponent (AForm; AColl; Slot): Boolean;
function ElWindDeleteComponent / ElWindDeleteAllComponents: Boolean;
function ElWindToggleDisplayAt / ElWindToggleFullHtml / ElWindFullScreen: Boolean;
function ElWindChangeGeometry / ElWindReorderComponent / ElWindSendToBack: Boolean;
function ElWindSelectNextComponent(..., Forward: Boolean): Boolean;
function ElWindTileComponents / ElWindFitComponentSizes: Boolean;
function ElWindSetMode(const AMode: string) / ElWindCycleMode: Boolean;
function ElWindRefreshCompBar(AForm; AColl; Slot): Integer;
function ElWindSelectedComponent(AForm): Integer;
procedure ElWindSetCompStatus(AForm; const S: string);
function ElWindElementTemplateId(AColl; Slot): Integer;
function ElWindPickFromList(const ACaption, APrompt: string;
  const AItems: TStrings; out AIndex: Integer): Boolean;   { 模板选择/顺序共用 }
procedure ElWindLogComp(const S: string);                   { sm19comp.log }
var ElWindAutoGeometry, ElWindAutoOrder: string;            { 自动化开关 }
```

### `units/smelwindtmpl.pas`（模板菜单）

```pascal
function ElWindListTemplates(AColl; out Items: TSMCompTemplates): Boolean;
  { 内部走 smtemplate.ReadTemplates }
function ElWindApplyTemplate / ElWindImposeTemplate / ElWindAddTemplate /
         ElWindSaveAsTemplate / ElWindDetachTemplate (AForm; AColl; Slot): Boolean;
function ElWindSaveTemplateToFile / ElWindLoadTemplateFromFile: Boolean;
{ 自动化/测试入口（不弹对话框） }
function ElWindApplyTemplateNamed(..., const AName: string; AMode: Integer): Boolean;
function ElWindSaveAsTemplateNamed(..., const AName: string): Boolean;
function ElWindSaveTemplateToFileNamed / ElWindLoadTemplateFromFileNamed
  (..., const AFile: string): Boolean;
var ElWindAutoTemplate, ElWindAutoSaveTemplate, ElWindAutoFile: string;
```

### `sm19.lpr` 自动化钩子（和之前几轮一致）

```
--elclick=MIAddHTMLComponent,MIAlignment,...   按名字点真实的 TMenuItem（走 OnClick）
--elclick-delay=MS
--elmenu=component|add|templates|element|read|copy  [--elmenu-delay=MS]  弹出真实菜单
--auto-geometry=L,T,W,H   跳过改尺寸对话框
--auto-order=up|down|toend|tofront|first|last   跳过组件顺序对话框
--auto-template=NAME  --auto-save-template=NAME  --auto-file=PATH
--eltop=1  --elpos=X,Y    截图辅助（置顶/摆位置）
```

## 5. 截图

| 文件 | 内容 |
|---|---|
| `shots/agt4_menu_component.png` | 组件菜单展开（真实 ComponentMenu 弹出） |
| `shots/agt4_add_html.png` | 加 HTML 组件后：组件条 2 项，状态「Added html component -> 2 total」 |
| `shots/agt4_add_geometry_our.png` | 新组件改成右半边 4700x9300，正文保持 |
| `shots/agt4_template_apply_our.png` | 应用 Occlusion 模板后：组件条标题 `tpl#4` |
| `shots/agt4_tpl_loadfile_our.png` | 从 .htm 加载模板：正文被文件内容替换（渲染出标题/段落） |
| `shots/agt4_mode_presentation.png` | 模式切换：组件条标题 `[presentation]` |
| `shots/agt4_delete_all_our.png` | 删除全部组件：componPos=-1，正文变占位 |
| `shots/agt4_orig_base.png` | 原版 SM19 打开未修改副本（基线：正文满宽） |
| `shots/agt4_orig_add2.png` | **原版打开「加 HTML 组件 + 改几何」副本：右侧新组件（黄框）** |
| `shots/agt4_orig_e2e.png` | **原版打开「加组件 + 应用 Occlusion 模板」副本：按模板渲染** |

## 6. 验证

### 6.1 编译

```
C:\lazarus\lazbuild.exe sm19.lpi
-> (9015) Linking F:\Projects\逆向\sm19src\sm19.exe
-> 首次 23130 lines compiled / 之后增量 2~5 s，0 error
```

### 6.2 组件菜单数据核对（每次都从 `work/ELCOMP_BASE` 新副本跑）

| 场景 | 结果 |
|---|---|
| 加 HTML | compon.dat 2578→2694 字节，新组 n=2，tiled=True |
| displayAt | 组件 #2 displayAt 255→223，**原组原地覆盖**（compon.dat 不变） |
| 改几何 | `#2 geometry -> 5200,200 4700x9300`，inplace=True |
| 全屏 | 单组件 100,200,9700,9300（GEO_SINGLE） |
| Full HTML | 组件 +17 字节 1→0 |
| 顺序 | 新组件从 #2 挪到 #1（原地重写，组内顺序变化） |
| 平铺 | 3 组件 2x2 网格：150,250 4700x4450 / 4950,250 / 150,4800 |
| 删除 1 个 | 2→1，新组 2694，tiled=True |
| 删除全部 | 元素 +6 = -1，compon.dat 不动 |
| 保存模板 | 新成员 18；Template.mem 17→18 条，Template.rtx/mem/ptr 增长，tiled=True |
| 应用模板 | 元素 +61=4/18；Template.mem useCount 0→1；Template.lst 0→8 字节；compon.dat 不变（与 D2 原版实验一致） |
| Impose | 组替换为 4 组件（html/html/image/shape，HTML rid 映射回正文），+61=0 |
| Detach | +61 从 4→0（组原地重写、内容不变） |
| 存 .htm | 62 字节，内容 = 正文原文 |
| 读 .htm | Text.mem 5→6 成员，组件 rid 2→6，elements/2.HTM = 文件内容，tiled=True |

### 6.3 原版 SM19 验收（隔离副本 `F:\Projects\逆向\run4`，没碰 run3 / C:\supermemo）

1. **基线**：原版打开未修改的 `EXTEST_base` 副本 → 正文满宽（`agt4_orig_base.png`）。
2. **加组件**：我们的程序加一个 HTML 组件并把几何改成右半边 → 原版打开，
   右侧出现新组件（黄色边框），左侧正文完好，无报错、无 repair 提示
   （`agt4_orig_add2.png`）。
3. **模板**：我们的程序加组件 + 应用 Occlusion 模板（元素 +61=4）→ 原版打开，
   按 Occlusion 模板渲染：正文缩到左上、下方黄色空 image 框、右侧红色 shape 遮罩
   （`agt4_orig_e2e.png`），与 D2 的原版证据同形。

### 6.4 回归

| 场景 | 结果 |
|---|---|
| Extract（`--slot=2 --select=3,5 --click=extract`） | 新元素 slot3，父组件 registryId 2→7，新组 n=1，tiled=True |
| Cloze（`--select=4,4 --click=cloze`） | 新元素 slot3，cloze 组 n=2（Q 255 / A 223），tiled=True |
| 导航 | next/prev/home/first/last 全部有 `sm19nav.log` 记录，标题/槽位正确 |
| 未接线菜单项 | `MICopy` / `MISaveAsDefault` → 仍是 Not implemented 模态框，进程不崩、数据不动 |
| 选中/模式/组件条 | 组件条选中、勾选隐藏、模式标题都随菜单动作变化 |

## 7. 问题 / 限制（如实记录）

1. **组件条是复刻版新增的 UI**：原版逐个组件渲染；复刻版只渲染第一个 HTML 组件正文，
   所以组件菜单需要一个可选中对象。组件条用运行时控件实现（`uElWind.pas` 只改
   `FormCreate/ShowElement` 两处 + 一个 helper），不新增类字段、不改 `.lfm`。
2. **Image 组件本轮只建空框**（registryId=0），按 lead 决定不碰 `Image.mem`
   （D1 的 `smmedia.pas` 正在做）；原版样本里空 image 组件本来也是 rid=0。
3. **Detach 是最小实现**：只清元素 +61，没有把 useCount 减 1 / 摘 `Template.lst` 节点
   （smtemplate 没有 Detach API；要完整语义需要它补一个函数）。
4. **Impose / Add template 的语义是推断**：D2 只实测了「Apply 不改 compon.dat」，
   这两种要把模板烘焙进元素组件组，按「模板类型 + 几何 + 旧元素 HTML rid 顺序映射」实现，
   原版没有逐个字节样本可对照。
5. **模板文件格式是占位**：`.htm` 存/读的是正文本身，不是原版模板文件格式
   （没有样本，不臆造二进制）。拿到样本后可替换这两个入口。
6. **DispatchAction 改为 WiredAction**：保留调用点但静音占位模态框。原因见第 2 节；
   如果后续想恢复弹框，把 `WiredAction` 换回 `DispatchAction` 即可。
7. **孤儿组件组**：改长度的操作追加新组、旧组留在 compon.dat 里（原版 repair 会回收）。
   与 `smextract` 建新元素同一策略，`VerifyTiling` 仍全覆盖。
8. **删除组件不回收 Text 成员**：组件删了，旧 HTML 的 Text 成员/引用链保留
   （useCount 不变）。不破坏读取，只是垃圾。
9. **UI 对话框**：改尺寸复用现成的 `uChangeCompSize`（用它自己的 XEdit 等控件；
   它的 OKBtnClick 还是 DispatchAction 占位，所以实例上把 OnClick 摘掉靠 bkOK 关窗，
   `.pas` 不改）；模板选择/组件顺序是运行时建的简单对话框。

## 8. 改动文件

| 文件 | 说明 |
|---|---|
| `units/smelwindcomp.pas` | 新建，组件菜单实现 + 组件条 |
| `units/smelwindtmpl.pas` | 新建，模板菜单实现（uses smtemplate） |
| `units/uElWind.pas` | +implementation uses、+WiredAction、ShowElement 刷新组件条、35+8 个 handler 转发 |
| `sm19.lpi` | 登记 smelwindcomp / smelwindtmpl / smtemplate（Count 99→102） |
| `sm19.lpr` | --elclick / --elmenu / --auto-* / --eltop / --elpos 钩子 |
| `shots/agt4_*.png` | 10 张验收截图 |
| `work/agt4_inventory.md` | 完整菜单接线清单（第 3.3 节的数据源） |
| `work/agt4_*.py / agt4_*.ps1` | 自动化驱动与截图脚本 |

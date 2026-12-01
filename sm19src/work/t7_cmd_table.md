| 分组 | 命令（OnClick 名） | 说明 |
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
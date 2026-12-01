# uSMMain 主窗口剩余菜单接线报告（agent-20）

## 1. 结论

| 项 | 结果 |
|---|---|
| 目标数 | **100** 个菜单入口 |
| 实际 wired 菜单项 | **104**（100 个目标 + AL6..AL9，因为 AL1..AL9 共用 `ApplyCustomLayout` 一个 handler） |
| 替换掉的 `DispatchAction` stub | **96** 个 handler |
| 编译 | `C:\lazarus\lazbuild.exe sm19.lpi` 通过（Linking sm19.exe） |
| 回归自检 | `sm19.exe --menuselftest` → **RESULT: ALL PASS**（exit 0） |
| 改动的文件 | **只有 `units/uSMMain.pas`**；`.lfm` / `sm19.lpi` / 其他 units 未动 |

菜单表（tag: 1=wired 2=运行时补 3=容器 4=原有真实实现 0=仍占位）:

| tag | 接线前 | 接线后 |
|---|---:|---:|
| 1 wired | 86 | **190** |
| 2 runtime | 11 | 11 |
| 3 container | 8 | 15 |
| 4 real | 2 | 2 |
| 0 DispatchAction | 345 | **234** |

`--menuselftest` 的全量点击从 250 项降到 139 项（其余是分隔符和无 OnClick 的容器），另外新加了对 15 个本轮入口 + 16 个上一轮入口的静音点击。

## 2. 按菜单分组接了什么

### File（18）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Collection size | `MICollectionSize` | `DoMenuExtra(size)` |
| View as HTML | `MIViewHTML` | 打开 `THTMLForm` |
| View FAQs | `MIViewFAQ` | 打开 `TFAQDlg` |
| Properties | `MIProperties` | `DoMenuExtra(props)` |
| Input password | `MIInputPassword` | 打开 `TPasswordDialog` |
| Request password | `MIRequestPassword` | 打开 `TLoginDialog` |
| Lock | `MIUnregister` | 打开 `TRegistrationForm` |
| Publish | `MIPublish` | 打开 `TRegistrationForm` |
| Owner | `MIOwner` | 打开 `TInputDlg` |
| Author | `MIAuthor` | `DoMenuExtra(author)` |
| Beginner | `MIBeginner` | `DoMenuExtra(level-1)` |
| Basic | `MIBasic` | `DoMenuExtra(level-2)` |
| Middle | `MIMiddle` | `DoMenuExtra(level-3)` |
| Professional | `MIProfessional` | `DoMenuExtra(level-4)` |
| Next level | `MINextLevel` | `DoMenuExtra(level-next)` |
| Previous level | `MIPreviousLevel` | `DoMenuExtra(level-prev)` |
| QA text file | `MIExportQA` | `DoMenuExtra(export-qa)` |
| Source text | `MIExportText` | `DoMenuExtra(export-text)` |

### Edit（13）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Image | `MIAddImage` | `DoElementOp(comp-image)` |
| Sound | `MIAddSound` | `DoElementOp(comp-sound)` |
| Video | `MIAddVideoComponent` | `DoElementOp(comp-video)` |
| HTML | `MIAddHTML` | `DoElementOp(comp-html)` |
| Text | `MIAddText` | `DoElementOp(comp-text)` |
| Delete components | `MIDeleteComponents` | `DoElementOp(comp-delete)` |
| Delete element | `MIDeleteElement` | `DoMenuExtra(delete-element)` |
| Edit title | `Title1` | `DoMenuExtra(rename-element)` |
| Add pronunciation | `MIAddPronunciation` | 打开 `TAddTranscription` |
| Mail import | `MIImportMail` | 打开 `TImportMailDlg` |
| Open web links | `MIOpenWebLinks` | 打开 `TURLOpenDlg` |
| Import | `ImportWebPages` | 打开 `TURLOpenDlg` |
| YouTube | `MIYouTube` | `DoMenuExtra(web-youtube)` |

### Search（8）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Web search | `MIWebSearch` | `DoMenuExtra(web-google)` |
| Texts | `MIText` | `DoMenuExtra(registry-text)` |
| Translation | `MITranslation` | 打开 `TTranslationDlg` |
| Pronunciation by word | `MIPronunciation` | 打开 `TAddTranscription` |
| Video | `MIVideo` | `DoMenuExtra(registry-video)` |
| Style | `MIStyle` | 打开 `TStylesheetEditor` |
| Script | `MIScript` | 打开 `TScriptEditor` |
| Go to element | `MIGoTo` | `DoMenuExtra(goto)` |

### Learn（3）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Go neural | `MIGoNeural` | 打开 `TAnalysisDlg` |
| Postpone | `MIPostponeOptions` | 打开 `TPostponeDlg` |
| Learn | `MILearnBranch` | `DoElementOp(learn-branch)` |

### View（1）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Advanced | `Advanced1` | 打开 `TElementFilter` |

### Toolkit（9）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Report | `MIGenerateReport` | 打开 `TStats` |
| All | `MIRandomAll` | `DoMenuExtra(random-all)` |
| Topics | `MIRandomTopics` | `DoMenuExtra(random-topics)` |
| Items | `MIRandomItems` | `DoMenuExtra(random-items)` |
| Memorized | `MIRandomMemorized` | `DoMenuExtra(random-memorized)` |
| Pending | `MIRandomPending` | `DoMenuExtra(random-pending)` |
| Filter | `MIRandomFilter` | 打开 `TElementFilter` |
| Resume test | `MIResumeTest` | `DoMenuExtra(resume-test)` |
| Random review | `MIRandomReview` | `DoMenuExtra(random-review)` |

### Window（16）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Themes | `MIThemes` | 打开 `TThemeTestDlg` |
| Layout Manager | `MILayouts` | 打开 `TLayoutDlg` |
| Apply default layout | `MIDefaultLayout` | `DoMenuExtra(lay-def)` |
| Warrior layout | `MIWarriorLayout` | `DoMenuExtra(lay-warrior)` |
| Classic layout | `MIClassicLayout` | `DoMenuExtra(lay-classic)` |
| Save custom layout | `MISaveLayout` | `DoMenuExtra(lay-save)` |
| Save as default | `MISaveDefaultLayout` | `DoMenuExtra(lay-savedef)` |
| Background color | `MIBackColor` | `DoMenuExtra(bg-color)` |
| About picture | `MIAboutPicture` | 打开 `TAboutBox` |
| Hints | `MIHints` | `DoMenuExtra(hints-toggle)` |
| Hide SuperMemo | `MIHideSuperMemo` | `DoMenuExtra(hide)` |
| 1 | `AL1` | `DoMenuExtra(lay-1)` |
| 2 | `AL2` | `DoMenuExtra(lay-2)` |
| 3 | `AL3` | `DoMenuExtra(lay-3)` |
| 4 | `AL4` | `DoMenuExtra(lay-4)` |
| 5 | `AL5` | `DoMenuExtra(lay-5)` |

### Help（10）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Welcome - ABC | `MIFrontPage` | `DoMenuExtra(help-welcome)` |
| Guide | `MIHelpGuide` | `DoMenuExtra(help-guide)` |
| Contents | `MIHelpContents` | `DoMenuExtra(help-contents)` |
| FAQ | `MIFAQHelp` | 打开 `TFAQDlg` |
| Hints and tips | `MIHintsAndTips` | `DoMenuExtra(help-tips)` |
| Context (press F1) | `MIHelpContext` | `DoMenuExtra(help-context)` |
| On-line help | `MIInternetHelp` | `DoMenuExtra(url-help)` |
| YouTube | `MIVideos` | `DoMenuExtra(url-videos)` |
| Search Web | `MIGoogleSearch` | `DoMenuExtra(web-google)` |
| Question of the Day | `MITipOfTheDay` | 打开 `TQODDlg` |

### Shortcuts（22）

| 菜单项 | 变量名 | 实现 |
|---|---|---|
| Ahead | `MIShortcutAhead` | `DoElementOp(nav-next)` |
| Back | `Back1` | `DoElementOp(nav-prev)` |
| First Element | `FirstElement1` | `DoElementOp(nav-first)` |
| Last Element | `LastElement1` | `DoElementOp(nav-last)` |
| Next element | `Nextelement1` | `DoElementOp(nav-next)` |
| Previous element | `Previouselement1` | `DoElementOp(nav-prev)` |
| Parent element | `Parentelement1` | `DoElementOp(nav-parent)` |
| Delete current component | `Deletecurrentcomponent1` | `DoElementOp(comp-delete)` |
| Next component | `Nextcomponent1` | `DoElementOp(comp-next)` |
| Component order | `Componentorder1` | 打开 `TOrderEditor` |
| Bold font | `MIBoldFont` | `DoElementOp(fmt-bold)` |
| Italic font | `Italicfont1` | `DoElementOp(fmt-italic)` |
| Underline font | `Underlinefont1` | `DoElementOp(fmt-underline)` |
| Increase font size | `Increasefontsize1` | `DoElementOp(fmt-size-up)` |
| Decrease font size | `Decreasefontsize1` | `DoElementOp(fmt-size-down)` |
| Link registry font | `MINewFont` | `DoElementOp(fmt-font)` |
| Insert HR | `MIInsertHR` | `DoElementOp(fmt-hr)` |
| Plain text | `Plaintext1` | `DoElementOp(fmt-plain)` |
| Remove formatting | `MIRemoveFormattingGlobal` | `DoElementOp(fmt-clear)` |
| Memorize | `Memorize1` | `DoElementOp(learn-remember)` |
| Dismiss | `Dismiss1` | `DoElementOp(learn-dismiss)` |
| Repetition history | `Repetitionhistory2` | `DoElementOp(learn-history)` |

AL6..AL9 也一并标成 wired：它们和 AL1..AL5 共用 `ApplyCustomLayout`，handler 里用 `TMenuItem(Sender).Name` 解析出 1..9。

## 3. 实现方式

* 每个新 handler 只有一行，转发到两个入口：
  * `DoMenuExtra(op, title)`：窗口/导出/布局/等级/随机测试/帮助文本等；
  * `DoElementOp(op, title)`：导航、格式化、组件增删、学习命令。
* 两个入口第一行都是 `if SuppressActions > 0 then Exit;`，所以自检的静音点击不会卡在模态框。
* 能直接打开的窗口走已有的 `OpenMenuForm → smactions.OpenRebuiltForm`；本轮用到 `TThemeTestDlg / TLayoutDlg / TFAQDlg / TPasswordDialog / TLoginDialog / TRegistrationForm / TInputDlg / TAddressDlg / TChoicesDlg / TQODDlg / TRegistryForm / TTranslationDlg / TAddTranscription / TPlayerForm / TStylesheetEditor / TScriptEditor / TOrderEditor / TPostponeDlg / TElementFilter / TStats / TAnalysisDlg / TAboutBox / THTMLForm / TImportMailDlg`。
* `Search > Texts` / `Search > Video` 需要注册表族切换：`uRegistryForm` 的 FReg 是私有的，所以 `DoOpenRegistry` 自己 Create 窗体，在 ShowModal 之前调用 `SwitchRegistry.OnClick` 1 次 / 4 次（Template→Text / →Video），验证截图里标题确实变成 `Text Registry - 16 members`。
* 真正的数据操作全部复用已有单元：`smelwindlearn.LearnAction`（记住/忽略/训练/历史）、`smelwindfmt.ElWindFmtRun`（粗体/斜体/字号/HR/纯文本/清除格式）、`smelwindcomp`（加/删组件、下一个组件）、`smelementops`（删除元素、重命名）、`TSMCollection`（导出、大小、属性、随机挑选）。
* 布局：Window > Layout > Save custom layout 写进 `sm19mainmenu.ini` 的第一个空 `Layout1..9` 槽，Window > 1..9 应用；Save as default / Apply default 用 `Default` 槽；Classic / Warrior 是内置预设，只改主窗口 + 元素窗口几何。
* Level / Author / Hints 写的是原版 `collection.ini` 里已有的键：`[Access] Level`、`[Defaults] Author`、`[Defaults] Hints`。
* 子菜单父项：有 OnClick 的纯容器调用 `ClearContainer`（本轮 7 个：Installation / Level / Edit text / Del: Add to category / Sorting / Randomize / Random test），其余子菜单父项本来就没有 OnClick，不需要清。

## 4. 验证

### 4.1 编译 + 自检

```
C:\lazarus\lazbuild.exe sm19.lpi          -> Linking sm19.exe
sm19.exe --menuselftest=... --open=work\coll\EXTEST_R2
  PASS wired-tag-count      tag=1 的项 190 个
  PASS containers-cleared   tag=3 的项 15 个
  PASS unwired-sweep        139 个 tag=0 菜单项全部 Click 过，异常 0 个
  RESULT: ALL PASS          (exit 0)
```

自检文件：`work/agent20/menuselftest_final2.txt`；菜单表：`work/agent20/menutable_final2.txt`。

### 4.2 真的打开了窗口（15 个，均从菜单点击触发）

| 菜单项 | 打开窗口标题 | 截图 |
|---|---|---|
| MIThemes | Theme testing | `shots/agent20_open_MIThemes.png` |
| MIViewHTML | HTML Export | `shots/agent20_open_MIViewHTML.png` |
| MIFAQHelp | E-mail Response (TFAQDlg) | `shots/agent20_open_MIFAQHelp.png` |
| MIInputPassword | Enter password | `shots/agent20_open_MIInputPassword.png` |
| MIImportMail | Import Mail | `shots/agent20_open_MIImportMail.png` |
| MIText | Text Registry - 16 members | `shots/agent20_open_MIText.png` |
| MIPostponeOptions | Postpone | `shots/agent20_open_MIPostponeOptions.png` |
| Advanced1 | Element filter | `shots/agent20_open_Advanced1.png` |
| MIAboutPicture | About SuperMemo | `shots/agent20_open_MIAboutPicture.png` |
| MILayouts | Layouts | `shots/agent20_open_MILayouts.png` |
| MIGenerateReport | Statistics | `shots/agent20_open_MIGenerateReport.png` |
| MIAddPronunciation | Add pronunciation | `shots/agent20_open_MIAddPronunciation.png` |
| MICollectionSize | Collection size (11 live / 13 slots, 81 files, 349.6 KB) | `shots/agent20_open_MICollectionSize.png` |
| MIProperties | Collection properties | `shots/agent20_open_MIProperties.png` |
| MIHintsAndTips | Hints and tips | `shots/agent20_open_MIHintsAndTips.png` |
| MIGoTo | Go to element | `shots/agent20_open_MIGoTo.png` |

### 4.3 数据层真的生效

* `MIBoldFont`：点完后 `registry/Text.rtx` 里出现 `<b>AAA first paragraph ...</b>`（整段被包住），元素正文写盘。
* `MIAddImage`：`info/compon.dat` 3861 → 3974 字节；`sm19comp.log` 里 `Added image component -> 2 total`。
* `MIBeginner`：`collection.ini` 的 `[Access] Level` 从 2 变成 1。
* `MISaveLayout` + `AL1`：把主窗口移到 (123,77,900,540) 保存后重启，点 Window > 1 窗口回到 (123,77,1023,617)（保存的是 LCL Width/Height）。
  截图 `shots/agent20_layout_saved_dialog.png`、`shots/agent20_layout_after_AL1.png`。

这些测试都在独立副本 `work/coll/AGENT20` 上做，`EXTEST_R2` 只用于只读截图和自检。

### 4.4 菜单展开截图（8 个）

`shots/agent20_menu_00_main.png` + `agent20_menu_01_file .. 08_help`。

## 5. 保持 DispatchAction 的部分

还剩 **234** 个 tag=0 项。里面 139 个有 OnClick（自检全点过），其余是分隔符/无 OnClick 的容器。没有为了减少数字去删任何调用；原版内部功能（同步、特定搜索引擎、注册/密码的真实后端、Process collection、Memory 矩阵计算等）仍然保留占位。

## 6. 已知限制

* `TFAQDlg` 的窗口标题是 "E-mail Response"，这是 uFAQDlg.lfm 自带标题，不是接线错误。
* 布局只恢复主窗口/元素窗口的几何；原版 layout 文件里的 Contents/Browser 停靠没有重建。
* `TStats` / `TAnalysisDlg` 等窗体的内容深度取决于此前几轮的实现，本轮只负责菜单入口。
* 帮助文本是内置的 ASCII 摘要（原版 .hlp 没有重建），不是外部帮助文件。

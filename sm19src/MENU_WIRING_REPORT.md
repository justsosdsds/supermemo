# 主窗口菜单接线报告（uSMMain 五个菜单 / 约 40 个入口）

任务：SuperMemo 19 复刻（Lazarus + Free Pascal）里 `units/uSMMain.pas` 的 393 个
`DispatchAction` 占位事件里，把**主窗口菜单的核心入口**接到真实实现上，其余保持占位；
菜单项要按「有没有打开集合」联动启用/禁用。

改动**只有两个文件**：
* `units/uSMMain.pas`
* `sm19.lpr`（只加钩子：`--mainmenu` / `--menutable` / `--menuselftest` / `--menuclick`，
  以及 `--open` 之后调一次 `SMMain.CollectionOpened`）

`.lfm` 一个字节没动，其他 `units/` 一个字节没动，`C:\supermemo\systems\` 没碰，
用户的 `sm19` PID 38796（`C:\SuperMemo\sm19.exe`）一直活着，没有 git commit。

---

## 1. 结论

| 项 | 结果 |
|---|---|
| 编译 | `C:\lazarus\lazbuild.exe sm19.lpi` 通过（`Linking sm19.exe`） |
| .lfm 里的菜单项 | **441** 个（`TMainMenu` ×1、10 个顶级项） |
| 接线的菜单项 | **30** 个（.lfm 里原有的）+ **5** 个运行时补的入口（+1 个分隔符） |
| 仍然走 `DispatchAction` | **401** 个（含分隔符、隐藏项） |
| 容器项 | **8** 个（File/Edit/Search/Learn/View/Toolkit/Window/Help，OnClick 清空） |
| 自检 | `--menuselftest` **ALL PASS**（39 条断言 + 306 个占位项全量点击 0 异常） |
| 截图 | `shots/menu_00..13_*.png`（14 张，见第 5.4 节） |

---

## 2. .lfm 实测结构和任务书的差异（**这是第一步的产出**）

任务书的表是按「原版 SuperMemo 19 应该长什么样」写的，实际 `.lfm` 里不是那样。
先解析 `uSMMain.lfm` 拿到「菜单路径 → 变量名」，再按它接线：

| 任务书说的 | .lfm 里的实际位置 | 变量名 | 处理 |
|---|---|---|---|
| File > Open collection | File > &Open collection | `MIOpen` | 接线 |
| File > Close | **不存在**（原版也没有） | — | **运行时补** `FMICloseCollection` |
| Edit > Cut / Copy / Paste | **主菜单里没有**（元素窗口自己的右键菜单里有 `MICut/MICopy`） | — | **运行时补** `FMICutText/FMICopyText/FMIPasteText` |
| Search > Find | Search > &Find elements / Find texts / Find in article / Find selection | `MIFindElements` 等 4 个 | 接线（都开 `TMyFindDlg`） |
| Search > Replace | Search > Search and replace | `MIFindAndReplace` | 接线（开 `TMyReplaceDlg`） |
| Learn > Learn | Learn > Learn | `MILearnAll`（OnClick 是 `MILearnOutstandingClick`） | 接线（开 `TLearnForm`） |
| Learn > Statistics | **Learn 下没有**；Statistics 在 Toolkit > Statistics 和 Window > Statistics | `MIStatistics` / `MIStatistics1` | 接线（两个都开 `TStats`） |
| View > Contents | **View 下没有**；Contents 在 Window > Contents | `MIOpenContents` | 接线（开 `uContents` 的树窗口） |
| View > Browser | View > All / Memorized / Dismissed / Topics / Items | `MIBrowseAll` 等 5 个 | 接线（都开 `TBrowser`） |
| View > Element window | **没有** | — | **运行时补** `FMIElementWindow`（放在 Window 菜单 Contents 后面） |
| Toolkit > Options / Plan / Workload | Toolkit > &Options / &Plan / &Calendar（Calendar 才是 workload） | `MIOptions` / `MIPlan` / `MIWorkload` | 接线 |
| Help > About | Help > &About | `MIAbout` | 接线 |

其它实测到的层级（完整表见第 3 节）：

```text
TopN: File  Edit  Search  Learn  View  Toolkit  Window  Help
      （另有 ElementShortcuts / GlobalShortcuts 两个 Visible=False 的快捷键表）

### 每个顶级菜单的项数 / 接线数

| 顶级菜单 | 项数 | 已接线 | 运行时补 | 容器 | 原有真实实现 | 仍占位 |
|---|---:|---:|---:|---:|---:|---:|
| `&File` | 91 | 2 | 0 | 1 | 2 | 86 |
| `&Edit` | 50 | 0 | 0 | 1 | 0 | 49 |
| `&Search` | 35 | 5 | 0 | 1 | 0 | 29 |
| `&Learn` | 22 | 4 | 0 | 1 | 0 | 17 |
| `&View` | 38 | 5 | 0 | 1 | 0 | 32 |
| `Tool&kit` | 56 | 9 | 0 | 1 | 0 | 46 |
| `&Window` | 35 | 4 | 0 | 1 | 0 | 30 |
| `&Help` | 25 | 1 | 0 | 1 | 0 | 23 |
| `ElementShortcuts` | 42 | 0 | 0 | 0 | 0 | 42 |
| `GlobalShortcuts` | 47 | 0 | 0 | 0 | 0 | 47 |


---

## 3. 完整菜单表（441 个 .lfm 项 + 6 个运行时补的项）

表是**程序自己生成的**：`sm19.exe --menutable=work/menu_wiring.txt` 遍历
`TheMainMenu` 输出 `路径|变量名|tag|enabled`，再和 `.lfm` 解析出的
`路径|变量名|OnClick` 合并成 Markdown（`tools/merge_menu_table.py`）。
tag 的含义：`1` = 已接线、`2` = 运行时补的项、`3` = 容器项（OnClick 清空）、
`4` = 接线前就有真实实现、`0` = 仍然 `DispatchAction` 占位。

| # | 菜单路径 | 变量名 | .lfm OnClick | 接线状态 |
|---:|---|---|---|---|
| 1 | &File | `MIFile` | `MIFileClick` | 容器项（OnClick 清空，只管展开） |
| 2 | &File > &Open collection | `MIOpen` | `MIOpenClick` | **已接线** |
| 3 | &File > &Favorites | `MIFavorites` | `MIFavoritesClick` | DispatchAction 占位 |
| 4 | &File > New collection | `MINew` | `MINewClick` | DispatchAction 占位 |
| 5 | &File > - | `Break1` | `-` | DispatchAction 占位 |
| 6 | &File > &Backup | `MIBackup` | `MIBackupClick` | DispatchAction 占位 |
| 7 | &File > &Copy collection | `MICopy` | `MICopyClick` | DispatchAction 占位 |
| 8 | &File > &Delete collection | `MIDelete` | `MIDeleteClick` | DispatchAction 占位 |
| 9 | &File > &Repair collection | `MIRecover` | `MIRecoverClick` | DispatchAction 占位 |
| 10 | &File > &Merge collection | `MIMerge` | `MIMergeClick` | DispatchAction 占位 |
| 11 | &File > - | `N39` | `-` | DispatchAction 占位 |
| 12 | &File > &Import | `MIImport` | `-` | DispatchAction 占位 |
| 13 | &File > &Import > Files and folders | `MIFolders` | `MIFoldersClick` | DispatchAction 占位 |
| 14 | &File > &Import > - | `N52` | `-` | DispatchAction 占位 |
| 15 | &File > &Import > Q&&A text | `MIMCTText` | `MIMCTTextClick` | DispatchAction 占位 |
| 16 | &File > &Import > - | `N55` | `-` | DispatchAction 占位 |
| 17 | &File > &Import > XML &Import | `ImportQA_XML` | `ImportQA_XMLClick` | DispatchAction 占位 |
| 18 | &File > &Import > &XML Synchronize | `MIXMLSynchronization` | `MIXMLSynchronizationClick` | DispatchAction 占位 |
| 19 | &File > &Import > - | `N32` | `-` | DispatchAction 占位 |
| 20 | &File > &Import > Repetition &history | `MIImportRepHistory` | `MIImportRepHistoryClick` | DispatchAction 占位 |
| 21 | &File > &Import > &Learning process | `MIImportLearning` | `MIImportLearningClick` | DispatchAction 占位 |
| 22 | &File > &Import > Source code | `MIImportText` | `MIImportTextClick` | 原有真实实现（未改动） |
| 23 | &File > &Import > &Translation | `MITranslationImport` | `MITranslationImportClick` | DispatchAction 占位 |
| 24 | &File > &Export | `MIExport` | `-` | DispatchAction 占位 |
| 25 | &File > &Export > &Document | `MIExportDocument` | `MIExportDocumentClick` | DispatchAction 占位 |
| 26 | &File > &Export > &Q&&A text file | `MIExportQA` | `MIExportQAClick` | DispatchAction 占位 |
| 27 | &File > &Export > &XML | `MIExportAsXML` | `MIExportAsXMLClick` | DispatchAction 占位 |
| 28 | &File > &Export > - | `N53` | `-` | DispatchAction 占位 |
| 29 | &File > &Export > &HTML | `MIHTMLExport` | `MIHTMLExportClick` | DispatchAction 占位 |
| 30 | &File > &Export > &Learning process | `MIExportLearning` | `MIExportLearningClick` | DispatchAction 占位 |
| 31 | &File > &Export > Repetition &history | `MIExportRepHistory` | `MIExportRepHistoryClick` | DispatchAction 占位 |
| 32 | &File > &Export > Source text | `MIExportText` | `MIExportTextClick` | DispatchAction 占位 |
| 33 | &File > &Export > Transfer subset | `MITransferSubset` | `MITransferSubsetClick` | DispatchAction 占位 |
| 34 | &File > &Export > - | `N41` | `-` | DispatchAction 占位 |
| 35 | &File > &Export > Lex&icon | `Lexicon1` | `Lexicon1Click` | DispatchAction 占位 |
| 36 | &File > - | `Break3` | `-` | DispatchAction 占位 |
| 37 | &File > &Tools | `MIFileTools` | `-` | DispatchAction 占位 |
| 38 | &File > &Tools > Collection size | `MICollectionSize` | `MICollectionSizeClick` | DispatchAction 占位 |
| 39 | &File > &Tools > - | `N57` | `-` | DispatchAction 占位 |
| 40 | &File > &Tools > View as &HTML | `MIViewHTML` | `MIViewHTMLClick` | DispatchAction 占位 |
| 41 | &File > &Tools > &View report | `MIReport` | `MIReportClick` | 原有真实实现（未改动） |
| 42 | &File > &Tools > &View FAQs | `MIViewFAQ` | `MIViewFAQClick` | DispatchAction 占位 |
| 43 | &File > &Tools > - | `N34` | `-` | DispatchAction 占位 |
| 44 | &File > &Tools > Reset collection | `MIReset` | `MIResetClick` | DispatchAction 占位 |
| 45 | &File > &Tools > - | `Break8` | `-` | DispatchAction 占位 |
| 46 | &File > &Tools > Move co&llection | `MIMove` | `MIMoveClick` | DispatchAction 占位 |
| 47 | &File > &Tools > &Rename collection | `MIRename` | `MIRenameClick` | DispatchAction 占位 |
| 48 | &File > &Tools > - | `Break9` | `-` | DispatchAction 占位 |
| 49 | &File > &Tools > &Garbage | `MIGarbage` | `MIGarbageClick` | DispatchAction 占位 |
| 50 | &File > &Properties | `MIProperties` | `MIPropertiesClick` | DispatchAction 占位 |
| 51 | &File > - | `Break2` | `-` | DispatchAction 占位 |
| 52 | &File > &Installation | `MIInstallation` | `MIInstallationClick` | DispatchAction 占位 |
| 53 | &File > &Installation > &Input password | `MIInputPassword` | `MIInputPasswordClick` | DispatchAction 占位 |
| 54 | &File > &Installation > &Request password | `MIRequestPassword` | `MIRequestPasswordClick` | DispatchAction 占位 |
| 55 | &File > &Installation > - | `BreakRegistration1` | `-` | DispatchAction 占位 |
| 56 | &File > &Installation > Install &icons | `MIInstallIcons` | `MIInstallIconsClick` | DispatchAction 占位 |
| 57 | &File > &Installation > - | `BreakRegistration2` | `-` | DispatchAction 占位 |
| 58 | &File > &Installation > &Lock | `MIUnregister` | `MIUnregisterClick` | DispatchAction 占位 |
| 59 | &File > &Installation > &Publish | `MIPublish` | `MIPublishClick` | DispatchAction 占位 |
| 60 | &File > &Installation > - | `N56` | `-` | DispatchAction 占位 |
| 61 | &File > &Installation > Owner | `MIOwner` | `MIOwnerClick` | DispatchAction 占位 |
| 62 | &File > &Installation > Author | `MIAuthor` | `MIAuthorClick` | DispatchAction 占位 |
| 63 | &File > - | `Break4` | `-` | DispatchAction 占位 |
| 64 | &File > &Level | `MILevel` | `MILevelClick` | DispatchAction 占位 |
| 65 | &File > &Level > &Beginner | `MIBeginner` | `ActBeginnerExecute` | DispatchAction 占位 |
| 66 | &File > &Level > Ba&sic | `MIBasic` | `ActBasicExecute` | DispatchAction 占位 |
| 67 | &File > &Level > &Middle | `MIMiddle` | `ActMiddleExecute` | DispatchAction 占位 |
| 68 | &File > &Level > &Professional | `MIProfessional` | `ActProfessionalExecute` | DispatchAction 占位 |
| 69 | &File > &Level > - | `LevelBreak` | `-` | DispatchAction 占位 |
| 70 | &File > &Level > Warrior layout | `MIWarrior` | `MIWarriorClick` | DispatchAction 占位 |
| 71 | &File > &Level > - | `N51` | `-` | DispatchAction 占位 |
| 72 | &File > &Level > &Next level | `MINextLevel` | `ActNextLevelExecute` | DispatchAction 占位 |
| 73 | &File > &Level > Previous level | `MIPreviousLevel` | `ActPrevLevelExecute` | DispatchAction 占位 |
| 74 | &File > &Level > - | `N50` | `-` | DispatchAction 占位 |
| 75 | &File > &Level > Inv: Workload | `MIInvisibleWorkload` | `MIInvisibleWorkloadClick` | DispatchAction 占位 |
| 76 | &File > - | `N25` | `-` | DispatchAction 占位 |
| 77 | &File > Process collection> | `MIProcessCollection` | `MIProcessCollectionClick` | DispatchAction 占位 |
| 78 | &File > - | `BreakLevel` | `-` | DispatchAction 占位 |
| 79 | &File > E&xit | `MIExit` | `MIExitClick` | **已接线** |
| 80 | &File > - | `BreakExit` | `-` | DispatchAction 占位 |
| 81 | &File > &1 | `MI1` | `ChooseFromPickList` | DispatchAction 占位 |
| 82 | &File > &2 | `MI2` | `ChooseFromPickList` | DispatchAction 占位 |
| 83 | &File > &3 | `MI3` | `ChooseFromPickList` | DispatchAction 占位 |
| 84 | &File > &4 | `MI4` | `ChooseFromPickList` | DispatchAction 占位 |
| 85 | &File > &5 | `MI5` | `ChooseFromPickList` | DispatchAction 占位 |
| 86 | &File > &6 | `MI6` | `ChooseFromPickList` | DispatchAction 占位 |
| 87 | &File > &7 | `MI7` | `ChooseFromPickList` | DispatchAction 占位 |
| 88 | &File > &8 | `MI8` | `ChooseFromPickList` | DispatchAction 占位 |
| 89 | &File > &9 | `MI9` | `ChooseFromPickList` | DispatchAction 占位 |
| 90 | &File > 1&0 | `MI10` | `ChooseFromPickList` | DispatchAction 占位 |
| 91 | &File > 11 (dummy) | `MI11` | `-` | DispatchAction 占位 |
| 92 | &Edit | `MIEdit` | `MIEditClick` | 容器项（OnClick 清空，只管展开） |
| 93 | &Edit > Add a new &item | `MIAddItem` | `MIAddItemClick` | DispatchAction 占位 |
| 94 | &Edit > Add a new &article | `MIPasteArticle` | `MIAddArticleClick` | DispatchAction 占位 |
| 95 | &Edit > Add a new task | `MIAddNewTask` | `ActAddTaskExecute` | DispatchAction 占位 |
| 96 | &Edit > Add a note | `MIAddNote` | `MIAddNoteClick` | DispatchAction 占位 |
| 97 | &Edit > - | `N21` | `-` | DispatchAction 占位 |
| 98 | &Edit > Web import | `MIWebImport` | `MIWebImportClick` | DispatchAction 占位 |
| 99 | &Edit > Internet Explorer | `MIIEImport` | `-` | DispatchAction 占位 |
| 100 | &Edit > Internet Explorer > Import | `ImportWebPages` | `ImportWebPagesClick` | DispatchAction 占位 |
| 101 | &Edit > Internet Explorer > Wikipedia | `MIWikipedia` | `MIWikipediaClick` | DispatchAction 占位 |
| 102 | &Edit > Internet Explorer > YouTube | `MIYouTube` | `MIYouTubeClick` | DispatchAction 占位 |
| 103 | &Edit > Internet Explorer > Pictures | `MIImportPictures` | `MIImportPicturesClick` | DispatchAction 占位 |
| 104 | &Edit > Mail import | `MIImportMail` | `MIImportMailClick` | DispatchAction 占位 |
| 105 | &Edit > &Open web links | `MIOpenWebLinks` | `MIOpenWebLinksClick` | DispatchAction 占位 |
| 106 | &Edit > - | `N36` | `-` | DispatchAction 占位 |
| 107 | &Edit > Add components | `MIAddComponents` | `-` | DispatchAction 占位 |
| 108 | &Edit > Add components > &Image | `MIAddImage` | `MIAddImageClick` | DispatchAction 占位 |
| 109 | &Edit > Add components > Soun&d | `MIAddSound` | `MIAddSoundClick` | DispatchAction 占位 |
| 110 | &Edit > Add components > &Video | `MIAddVideoComponent` | `MIAddVideoComponentClick` | DispatchAction 占位 |
| 111 | &Edit > Add components > &HTML | `MIAddHTML` | `MIAddHTMLClick` | DispatchAction 占位 |
| 112 | &Edit > Add components > &Text | `MIAddText` | `MIAddTextClick` | DispatchAction 占位 |
| 113 | &Edit > Add components > &Spell | `MIAddSpell` | `MIAddSpellClick` | DispatchAction 占位 |
| 114 | &Edit > Edit text | `MIEditText` | `MIEditTextClick` | DispatchAction 占位 |
| 115 | &Edit > Edit text > Edit &title | `Title1` | `Title1Click` | DispatchAction 占位 |
| 116 | &Edit > Edit text > - | `N11` | `-` | DispatchAction 占位 |
| 117 | &Edit > Edit text > Edit first &question | `MIEditFirstQ` | `MIEditFirstQClick` | DispatchAction 占位 |
| 118 | &Edit > Edit text > Edit first &answer | `MIEditFirstA` | `MIEditFirstAClick` | DispatchAction 占位 |
| 119 | &Edit > Edit text > &Edit all | `MIEditTexts` | `MIEditTextsClick` | DispatchAction 占位 |
| 120 | &Edit > Edit text > - | `N5` | `-` | DispatchAction 占位 |
| 121 | &Edit > Edit text > Add pronunciation | `MIAddPronunciation` | `MIAddPronunciationClick` | DispatchAction 占位 |
| 122 | &Edit > Edit text > - | `N4` | `-` | DispatchAction 占位 |
| 123 | &Edit > Edit text > &Apply filter | `MIApplyFilter` | `MIApplyFilterClick` | DispatchAction 占位 |
| 124 | &Edit > - | `N01` | `-` | DispatchAction 占位 |
| 125 | &Edit > Create a concept | `MICreateConcept` | `MICreateConceptClick` | DispatchAction 占位 |
| 126 | &Edit > Create a tasklist | `MICreateTasklist` | `MICreateTasklistClick` | DispatchAction 占位 |
| 127 | &Edit > - | `N19` | `-` | DispatchAction 占位 |
| 128 | &Edit > &Delete element | `MIDeleteElement` | `MIDeleteElementClick` | DispatchAction 占位 |
| 129 | &Edit > Delete components | `MIDeleteComponents` | `MIDeleteComponentsClick` | DispatchAction 占位 |
| 130 | &Edit > &Menus | `MIMenus` | `-` | DispatchAction 占位 |
| 131 | &Edit > &Menus > &Element> | `MIElementMenu` | `MIElementMenuClick` | DispatchAction 占位 |
| 132 | &Edit > &Menus > C&omponent> | `MIComponentMenu` | `MIComponentMenuClick` | DispatchAction 占位 |
| 133 | &Edit > &Menus > &Contents> | `MIContentsMenu` | `MIContentsMenuClick` | DispatchAction 占位 |
| 134 | &Edit > &Menus > &Browser> | `MIBrowserMenu` | `MIBrowserMenuClick` | DispatchAction 占位 |
| 135 | &Edit > &Menus > &Registry> | `MIRegistryMenu` | `MIRegistryMenuClick` | DispatchAction 占位 |
| 136 | &Edit > Del: Add to category | `MIAddPage` | `MIAddPageClick` | DispatchAction 占位 |
| 137 | &Edit > Del: Add to category > &Item | `MIAddNewItem` | `MIAddItemClick` | DispatchAction 占位 |
| 138 | &Edit > Del: Add to category > HTML note | `MIAddHTMLNote` | `MIAddHTMLNoteClick` | DispatchAction 占位 |
| 139 | &Edit > Del: Add to category > &Article | `MIAddArticle` | `MIAddArticleClick` | DispatchAction 占位 |
| 140 | &Edit > Del: Add to category > &HTML file | `MIHTMLFile` | `MIHTMLFileClick` | DispatchAction 占位 |
| 141 | &Edit > Del: Add to category > &E-mail | `MIEMailCat` | `MIEMailCatClick` | DispatchAction 占位 |
| 142 | &Search | `MISearch` | `MISearchClick` | 容器项（OnClick 清空，只管展开） |
| 143 | &Search > &Find elements | `MIFindElements` | `MIFindElementsClick` | **已接线** |
| 144 | &Search > Find texts | `MIFindSubstring` | `MIFindSubstringClick` | **已接线** |
| 145 | &Search > Find in article | `MIFindInText` | `MIFindInTextClick` | **已接线** |
| 146 | &Search > Find selection | `MIFindSelection` | `MIFindSelectionClick` | **已接线** |
| 147 | &Search > - | `N23` | `-` | DispatchAction 占位 |
| 148 | &Search > Search and replace | `MIFindAndReplace` | `MIFindAndReplaceClick` | **已接线** |
| 149 | &Search > - | `N6` | `-` | DispatchAction 占位 |
| 150 | &Search > Web search | `MIWebSearch` | `MIWebSearchClick` | DispatchAction 占位 |
| 151 | &Search > - | `N1` | `-` | DispatchAction 占位 |
| 152 | &Search > &Concepts | `MiConceptRegistry` | `MiConceptRegistryClick` | DispatchAction 占位 |
| 153 | &Search > &Links | `MILinkRegistry` | `MILinkRegistryClick` | DispatchAction 占位 |
| 154 | &Search > Te&xts | `MIText` | `ActTextRegistryExecute` | DispatchAction 占位 |
| 155 | &Search > Lexicon | `MILexicon` | `MIFindWordClick` | DispatchAction 占位 |
| 156 | &Search > &Images | `MIImage` | `MIImageClick` | DispatchAction 占位 |
| 157 | &Search > &Sounds | `MISound` | `MISoundClick` | DispatchAction 占位 |
| 158 | &Search > - | `N37` | `-` | DispatchAction 占位 |
| 159 | &Search > &Templates | `MITemplate` | `MITemplateClick` | DispatchAction 占位 |
| 160 | &Search > Tas&klists | `MITasklists` | `MITasklistsClick` | DispatchAction 占位 |
| 161 | &Search > &References | `MIReference` | `MIReferenceClick` | DispatchAction 占位 |
| 162 | &Search > &Other registries | `MIOtherRegistries` | `-` | DispatchAction 占位 |
| 163 | &Search > &Other registries > &Font | `MIFont` | `MIFontClick` | DispatchAction 占位 |
| 164 | &Search > &Other registries > - | `N13` | `-` | DispatchAction 占位 |
| 165 | &Search > &Other registries > Tra&nslation | `MITranslation` | `MITranslationClick` | DispatchAction 占位 |
| 166 | &Search > &Other registries > &Pronunciation by word | `MIPronunciation` | `MIPronunciationClick` | DispatchAction 占位 |
| 167 | &Search > &Other registries > Pronunciation by soun&d | `MIPronunciationBySound` | `MIPronunciationBySoundClick` | DispatchAction 占位 |
| 168 | &Search > &Other registries > &Comment | `MIComment` | `MICommentClick` | DispatchAction 占位 |
| 169 | &Search > &Other registries > - | `N8` | `-` | DispatchAction 占位 |
| 170 | &Search > &Other registries > &Video | `MIVideo` | `MIVideoClick` | DispatchAction 占位 |
| 171 | &Search > &Other registries > &Binary | `MIBinary` | `MIBinaryClick` | DispatchAction 占位 |
| 172 | &Search > &Other registries > &Style | `MIStyle` | `MIStyleClick` | DispatchAction 占位 |
| 173 | &Search > &Other registries > Sc&ript | `MIScript` | `MIScriptClick` | DispatchAction 占位 |
| 174 | &Search > &Other registries > &OLE Object | `MIOLE` | `MIOLEClick` | DispatchAction 占位 |
| 175 | &Search > - | `N33` | `-` | DispatchAction 占位 |
| 176 | &Search > &Go to element | `MIGoTo` | `MIGoToClick` | DispatchAction 占位 |
| 177 | &Learn | `MILearn` | `MILearnClick` | 容器项（OnClick 清空，只管展开） |
| 178 | &Learn > Learn | `MILearnAll` | `MILearnOutstandingClick` | **已接线** |
| 179 | &Learn > Go neural | `MIGoNeural` | `MIGoNeuralClick` | DispatchAction 占位 |
| 180 | &Learn > &Stages | `MILearnStages` | `-` | DispatchAction 占位 |
| 181 | &Learn > &Stages > 1. &Outstanding material | `MILearnOutstanding` | `MILearnOutstandingClick` | **已接线** |
| 182 | &Learn > &Stages > 2. &New material | `MILearnNew` | `MILearnNewClick` | **已接线** |
| 183 | &Learn > &Stages > 3. Final &drill | `MILearnDrill` | `MILearnDrillClick` | **已接线** |
| 184 | &Learn > Sorting | `MISortOptions` | `MISortOptionsClick` | DispatchAction 占位 |
| 185 | &Learn > Sorting > &Auto-sort repetitions | `MIAutoSort` | `MIAutoSortClick` | DispatchAction 占位 |
| 186 | &Learn > Sorting > Sorting &criteria | `MISortingCriteria` | `MISortingCriteriaClick` | DispatchAction 占位 |
| 187 | &Learn > Sorting > &Sort now | `MISortReps` | `MISortRepsClick` | DispatchAction 占位 |
| 188 | &Learn > &Postpone | `MIPostponeOptions` | `MIPostponeOptionsClick` | DispatchAction 占位 |
| 189 | &Learn > &Postpone > &Auto-postpone | `MIAutoPostpone` | `MIAutoPostponeClick` | DispatchAction 占位 |
| 190 | &Learn > &Postpone > - | `N18` | `-` | DispatchAction 占位 |
| 191 | &Learn > &Postpone > &Topics | `MIPostponeTopics` | `MIPostponeTopicsClick` | DispatchAction 占位 |
| 192 | &Learn > &Postpone > &Items | `MIPostponeItems` | `MIPostponeItemsClick` | DispatchAction 占位 |
| 193 | &Learn > &Postpone > All &elements | `MIPostponeAll` | `MIPostponeAllClick` | DispatchAction 占位 |
| 194 | &Learn > - | `N3` | `-` | DispatchAction 占位 |
| 195 | &Learn > &Random | `Random1` | `-` | DispatchAction 占位 |
| 196 | &Learn > &Random > Randomi&ze repetitions | `MIRandomizeRepetitions` | `MIRandomizeRepetitionsClick` | DispatchAction 占位 |
| 197 | &Learn > &Random > Ran&dom learning | `MIRandomLearning` | `MIRandomLearningClick` | DispatchAction 占位 |
| 198 | &Learn > &Cut drills | `MICutDrills` | `MICutDrillsClick` | DispatchAction 占位 |
| 199 | &View | `MIView` | `MIViewClick` | 容器项（OnClick 清空，只管展开） |
| 200 | &View > &Outstanding | `MIBrowseOutstanding` | `MIBrowseOutstandingClick` | DispatchAction 占位 |
| 201 | &View > Lin&k list | `MILinkList` | `MILinkListClick` | DispatchAction 占位 |
| 202 | &View > &Neural queue | `MINeuralQueue` | `MINeuralQueueClick` | DispatchAction 占位 |
| 203 | &View > &Priority queue | `MIPriorityBrowser` | `MIPriorityBrowserClick` | DispatchAction 占位 |
| 204 | &View > - | `N14` | `-` | DispatchAction 占位 |
| 205 | &View > &All | `MIBrowseAll` | `MIBrowseAllClick` | **已接线** |
| 206 | &View > &Memorized | `MIBrowseMemorized` | `MIBrowseMemorizedClick` | **已接线** |
| 207 | &View > &Dismissed | `MIBrowseDismissed` | `MIBrowseDismissedClick` | **已接线** |
| 208 | &View > - | `N38` | `-` | DispatchAction 占位 |
| 209 | &View > &Concepts | `MIConcepts` | `MIConceptsClick` | DispatchAction 占位 |
| 210 | &View > &Topics | `MIBrowseTopics` | `MIBrowseTopicsClick` | **已接线** |
| 211 | &View > &Items | `MIBrowseItems` | `MIBrowseItemsClick` | **已接线** |
| 212 | &View > Tasks | `MIAllTasks` | `MIAllTasksClick` | DispatchAction 占位 |
| 213 | &View > - | `N12` | `-` | DispatchAction 占位 |
| 214 | &View > &Last browser | `MILast` | `MILastClick` | DispatchAction 占位 |
| 215 | &View > &Search results | `MIBrowseSearched` | `MIBrowseSearchedClick` | DispatchAction 占位 |
| 216 | &View > S&ubset | `MIBrowseSubset` | `MIBrowseSubsetClick` | DispatchAction 占位 |
| 217 | &View > &Filter | `MIBrowseFilter` | `MIBrowseFilterClick` | DispatchAction 占位 |
| 218 | &View > - | `N40` | `-` | DispatchAction 占位 |
| 219 | &View > &Recent | `MIRecentBrowser` | `-` | DispatchAction 占位 |
| 220 | &View > &Recent > &Learned | `MILearned` | `MILearnedClick` | DispatchAction 占位 |
| 221 | &View > &Recent > &Reviewed | `MIReview` | `MIReviewClick` | DispatchAction 占位 |
| 222 | &View > &Recent > - | `N44` | `-` | DispatchAction 占位 |
| 223 | &View > &Recent > To postpone | `MIElementsToPostpone` | `MIElementsToPostponeClick` | DispatchAction 占位 |
| 224 | &View > &Recent > &Postponed | `MIPostponedElements` | `MIPostponedElementsClick` | DispatchAction 占位 |
| 225 | &View > &Recent > Not postponed | `MIUnpostponed` | `MIUnpostponedClick` | DispatchAction 占位 |
| 226 | &View > &Recent > &Advanced | `Advanced1` | `Advanced1Click` | DispatchAction 占位 |
| 227 | &View > &Recent > - | `N43` | `-` | DispatchAction 占位 |
| 228 | &View > &Recent > &Previous | `MIPreviousBrowser` | `MIPreviousBrowserClick` | DispatchAction 占位 |
| 229 | &View > Other | `MIOtherBrowsers` | `-` | DispatchAction 占位 |
| 230 | &View > Other > &Leeches | `MIBrowseLeeches` | `MIBrowseLeechesClick` | DispatchAction 占位 |
| 231 | &View > Other > &Semi-leeches | `MISemiLeeches` | `MISemiLeechesClick` | DispatchAction 占位 |
| 232 | &View > Other > P&ending | `MIBrowsePending` | `MIBrowsePendingClick` | DispatchAction 占位 |
| 233 | &View > Other > &Drill | `MIBrowseDrill` | `MIBrowseDrillClick` | DispatchAction 占位 |
| 234 | &View > Other > &Range | `MIBrowseRange` | `MIBrowseRangeClick` | DispatchAction 占位 |
| 235 | &View > Other > &History | `MIHistory` | `MIHistoryClick` | DispatchAction 占位 |
| 236 | &View > Other > &Branch | `MIBrowseNode` | `MIBrowseNodeClick` | DispatchAction 占位 |
| 237 | Tool&kit | `MITools` | `MIToolsClick` | 容器项（OnClick 清空，只管展开） |
| 238 | Tool&kit > Commander | `MICommander` | `MICommanderClick` | **已接线** |
| 239 | Tool&kit > &Calendar | `MIWorkload` | `MIWorkloadClick` | **已接线** |
| 240 | Tool&kit > &Sleep Chart | `MISleepChart` | `MISleepChartClick` | **已接线** |
| 241 | Tool&kit > &Plan | `MIPlan` | `MIPlanClick` | **已接线** |
| 242 | Tool&kit > &Mercy | `MIMercy` | `MIMercyClick` | **已接线** |
| 243 | Tool&kit > Tasklist | `MITasklist` | `MITasklistClick` | **已接线** |
| 244 | Tool&kit > &Statistics | `MIStatisticsMenu` | `-` | DispatchAction 占位 |
| 245 | Tool&kit > &Statistics > Statistics | `MIStatistics` | `MIStatisticsClick` | **已接线** |
| 246 | Tool&kit > &Statistics > &Element data | `MIElementStatistics` | `MIElementStatisticsClick` | **已接线** |
| 247 | Tool&kit > &Statistics > &Analysis | `MIAnalysis` | `MIAnalysisClick` | DispatchAction 占位 |
| 248 | Tool&kit > &Statistics > &Simulation | `MISimulation` | `MISimulationClick` | DispatchAction 占位 |
| 249 | Tool&kit > &Statistics > &Report | `MIGenerateReport` | `MIGenerateReportClick` | DispatchAction 占位 |
| 250 | Tool&kit > &Statistics > Reset &parameters | `MIResetOptimization` | `-` | DispatchAction 占位 |
| 251 | Tool&kit > &Statistics > Reset &parameters > &Forgetting index record | `MIResetFI` | `MIResetFIClick` | DispatchAction 占位 |
| 252 | Tool&kit > &Statistics > Reset &parameters > Forgetting index vs priority record | `MIResetFIPriority` | `MIResetFIPriorityClick` | DispatchAction 占位 |
| 253 | Tool&kit > &Statistics > Reset &parameters > First grade vs A-Factor record | `MIResetFirstGradeVsAF` | `MIResetFirstGradeVsAFClick` | DispatchAction 占位 |
| 254 | Tool&kit > &Statistics > Reset &parameters > Grade vs forgetting index | `Gradevsforgettingindex1` | `Gradevsforgettingindex1Click` | DispatchAction 占位 |
| 255 | Tool&kit > &Statistics > Reset &parameters > &Average response time | `MIResetAvgRepetitionTime` | `MIResetAvgRepetitionTimeClick` | DispatchAction 占位 |
| 256 | Tool&kit > &Statistics > Reset &parameters > &Repetition history | `MIResetRepetitionHistory` | `MIResetRepetitionHistoryClick` | DispatchAction 占位 |
| 257 | Tool&kit > &Statistics > Reset &parameters > &Optimization matrices | `MIResetMatrices` | `MIResetMatricesClick` | DispatchAction 占位 |
| 258 | Tool&kit > &Statistics > - | `N54` | `-` | DispatchAction 占位 |
| 259 | Tool&kit > Memory | `MIMemoryMenu` | `-` | DispatchAction 占位 |
| 260 | Tool&kit > Memory > &4D Graphs | `Graphs4D` | `Graphs4DClick` | DispatchAction 占位 |
| 261 | Tool&kit > Memory > Memory status | `MIMemoryStatus` | `MIMemoryStatusClick` | DispatchAction 占位 |
| 262 | Tool&kit > Memory > Total knowledge | `MITotalKnowledge` | `MITotalKnowledgeClick` | DispatchAction 占位 |
| 263 | Tool&kit > Memory > Export data | `MIExportData` | `MIExportDataClick` | DispatchAction 占位 |
| 264 | Tool&kit > Memory > Compute memory stability matrix | `MIMemoryStability` | `-` | DispatchAction 占位 |
| 265 | Tool&kit > Memory > Re-compute difficulties | `MIRecomputeDifficulties` | `MIRecomputeDifficultiesClick` | DispatchAction 占位 |
| 266 | Tool&kit > Memory > Collect difficulty data | `MICollectDifficultyData` | `MICollectDifficultyDataClick` | DispatchAction 占位 |
| 267 | Tool&kit > Memory > Save recall matrix | `MISaveRecallMatrix` | `MISaveRecallMatrixClick` | DispatchAction 占位 |
| 268 | Tool&kit > Neural analysis | `MINeuralAnalysis` | `MINeuralAnalysisClick` | DispatchAction 占位 |
| 269 | Tool&kit > - | `N22` | `-` | DispatchAction 占位 |
| 270 | Tool&kit > Randomi&ze | `MIRandomize` | `MIRandomizeClick` | DispatchAction 占位 |
| 271 | Tool&kit > Randomi&ze > &Drill | `MIRandomizeDrill` | `MIRandomizeDrillClick` | DispatchAction 占位 |
| 272 | Tool&kit > Randomi&ze > &Pending | `MIRandomizePending` | `MIRandomizePendingClick` | DispatchAction 占位 |
| 273 | Tool&kit > R&andom test | `MIRandomTests` | `MIRandomTestsClick` | DispatchAction 占位 |
| 274 | Tool&kit > R&andom test > &Resume test | `MIResumeTest` | `MIResumeTestClick` | DispatchAction 占位 |
| 275 | Tool&kit > R&andom test > - | `N26` | `-` | DispatchAction 占位 |
| 276 | Tool&kit > R&andom test > &All | `MIRandomAll` | `MIRandomAllClick` | DispatchAction 占位 |
| 277 | Tool&kit > R&andom test > &Pending | `MIRandomPending` | `MIRandomPendingClick` | DispatchAction 占位 |
| 278 | Tool&kit > R&andom test > &Memorized | `MIRandomMemorized` | `MIRandomMemorizedClick` | DispatchAction 占位 |
| 279 | Tool&kit > R&andom test > &Dismissed | `MIRandomDismissed` | `MIRandomDismissedClick` | DispatchAction 占位 |
| 280 | Tool&kit > R&andom test > - | `N27` | `-` | DispatchAction 占位 |
| 281 | Tool&kit > R&andom test > &Topics | `MIRandomTopics` | `MIRandomTopicsClick` | DispatchAction 占位 |
| 282 | Tool&kit > R&andom test > &Items | `MIRandomItems` | `MIRandomItemsClick` | DispatchAction 占位 |
| 283 | Tool&kit > R&andom test > - | `N28` | `-` | DispatchAction 占位 |
| 284 | Tool&kit > R&andom test > &Filter | `MIRandomFilter` | `MIRandomFilterClick` | DispatchAction 占位 |
| 285 | Tool&kit > R&andom test > &Leeches | `MIRandomLeeches` | `MIRandomLeechesClick` | DispatchAction 占位 |
| 286 | Tool&kit > R&andom test > - | `N30` | `-` | DispatchAction 占位 |
| 287 | Tool&kit > R&andom test > &Subset | `MIRandomSubset` | `MIRandomSubsetClick` | DispatchAction 占位 |
| 288 | Tool&kit > R&andom test > - | `N29` | `-` | DispatchAction 占位 |
| 289 | Tool&kit > R&andom test > &Branch | `MIRandomNode` | `MIRandomNodeClick` | DispatchAction 占位 |
| 290 | Tool&kit > &Random review | `MIRandomReview` | `MIRandomReviewClick` | DispatchAction 占位 |
| 291 | Tool&kit > - | `BreakModifyInSubset` | `-` | DispatchAction 占位 |
| 292 | Tool&kit > &Options | `MIOptions` | `MIOptionsClick` | **已接线** |
| 293 | &Window | `MIWindow` | `MIWindowClick` | 容器项（OnClick 清空，只管展开） |
| 294 | &Window > &Themes | `MIThemes` | `MIThemesClick` | DispatchAction 占位 |
| 295 | &Window > &Layout | `MILayout` | `-` | DispatchAction 占位 |
| 296 | &Window > &Layout > &Layout Manager | `MILayouts` | `MILayoutsClick` | DispatchAction 占位 |
| 297 | &Window > &Layout > - | `N2` | `-` | DispatchAction 占位 |
| 298 | &Window > &Layout > Apply default layout | `MIDefaultLayout` | `MIApplyDefaultlayoutClick` | DispatchAction 占位 |
| 299 | &Window > &Layout > Warrior layout | `MIWarriorLayout` | `MIWarriorLayoutClick` | DispatchAction 占位 |
| 300 | &Window > &Layout > &Classic layout | `MIClassicLayout` | `ClassicLayout` | DispatchAction 占位 |
| 301 | &Window > &Layout > - | `N16` | `-` | DispatchAction 占位 |
| 302 | &Window > &Layout > &Save custom layout | `MISaveLayout` | `MISaveLayoutClick` | DispatchAction 占位 |
| 303 | &Window > &Layout > Save as &default | `MISaveDefaultLayout` | `MISaveDefaultLayoutClick` | DispatchAction 占位 |
| 304 | &Window > &Layout > - | `N17` | `-` | DispatchAction 占位 |
| 305 | &Window > &Layout > Background color | `MIBackColor` | `MIBackColorClick` | DispatchAction 占位 |
| 306 | &Window > &Layout > Background &picture | `MIBackgroundPicture` | `MIBackgroundPictureClick` | DispatchAction 占位 |
| 307 | &Window > &Layout > About picture | `MIAboutPicture` | `MIAboutPictureClick` | DispatchAction 占位 |
| 308 | &Window > H&ints | `MIHints` | `MIHintsClick` | DispatchAction 占位 |
| 309 | &Window > - | `N7` | `-` | DispatchAction 占位 |
| 310 | &Window > Contents | `MIOpenContents` | `MIOpenContentsClick` | **已接线** |
| 311 | &Window > &Status bar | `MIStatusBar` | `MIStatusBarClick` | DispatchAction 占位 |
| 312 | &Window > &Background | `MIBackground` | `ActBackgroundExecute` | DispatchAction 占位 |
| 313 | &Window > St&atistics | `MIStatistics1` | `MIStatisticsClick` | **已接线** |
| 314 | &Window > &Element data | `MIElementData1` | `MIElementStatisticsClick` | **已接线** |
| 315 | &Window > &Ancestors | `MIAncestors` | `MIAncestorsClick` | **已接线** |
| 316 | &Window > - | `N15` | `-` | DispatchAction 占位 |
| 317 | &Window > Hide SuperMemo | `MIHideSuperMemo` | `MIHideSuperMemoClick` | DispatchAction 占位 |
| 318 | &Window > - | `ApplyLayoutBreak1` | `-` | DispatchAction 占位 |
| 319 | &Window > &1 | `AL1` | `ApplyCustomLayout` | DispatchAction 占位 |
| 320 | &Window > &2 | `AL2` | `ApplyCustomLayout` | DispatchAction 占位 |
| 321 | &Window > &3 | `AL3` | `ApplyCustomLayout` | DispatchAction 占位 |
| 322 | &Window > &4 | `AL4` | `ApplyCustomLayout` | DispatchAction 占位 |
| 323 | &Window > &5 | `AL5` | `ApplyCustomLayout` | DispatchAction 占位 |
| 324 | &Window > &6 | `AL6` | `ApplyCustomLayout` | DispatchAction 占位 |
| 325 | &Window > &7 | `AL7` | `ApplyCustomLayout` | DispatchAction 占位 |
| 326 | &Window > &8 | `AL8` | `ApplyCustomLayout` | DispatchAction 占位 |
| 327 | &Window > &9 | `AL9` | `ApplyCustomLayout` | DispatchAction 占位 |
| 328 | &Help | `MIHelp` | `MIHelpClick` | 容器项（OnClick 清空，只管展开） |
| 329 | &Help > &Welcome - ABC | `MIFrontPage` | `MIFrontPageClick` | DispatchAction 占位 |
| 330 | &Help > &Guide | `MIHelpGuide` | `MIHelpGuideClick` | DispatchAction 占位 |
| 331 | &Help > &Contents | `MIHelpContents` | `MIHelpContentsClick` | DispatchAction 占位 |
| 332 | &Help > &FAQ | `MIFAQHelp` | `MIFAQHelpClick` | DispatchAction 占位 |
| 333 | &Help > &Hints and tips | `MIHintsAndTips` | `MIHintsAndTipsClick` | DispatchAction 占位 |
| 334 | &Help > Context (press F1) | `MIHelpContext` | `MIHelpContextClick` | DispatchAction 占位 |
| 335 | &Help > - | `N9` | `-` | DispatchAction 占位 |
| 336 | &Help > &User survey | `MIUserSurvey` | `MIUserSurveyClick` | DispatchAction 占位 |
| 337 | &Help > &Web | `MIHelpWeb` | `-` | DispatchAction 占位 |
| 338 | &Help > &Web > &On-line help | `MIInternetHelp` | `MIInternetHelpClick` | DispatchAction 占位 |
| 339 | &Help > &Web > YouTube | `MIVideos` | `MIVideosClick` | DispatchAction 占位 |
| 340 | &Help > &Web > - | `N47` | `-` | DispatchAction 占位 |
| 341 | &Help > &Web > Search Wiki Help | `MISearchWiki` | `MISearchWikiClick` | DispatchAction 占位 |
| 342 | &Help > &Web > Search HTML Help | `MISearchHelp` | `MISearchHelpClick` | DispatchAction 占位 |
| 343 | &Help > &Web > Search SuperMemopedia | `MISearchSuperMemopedia` | `MISearchSuperMemopediaClick` | DispatchAction 占位 |
| 344 | &Help > &Web > &Search Web | `MIGoogleSearch` | `MIGoogleSearchClick` | DispatchAction 占位 |
| 345 | &Help > E-mail  | `MIHelpEMail` | `-` | DispatchAction 占位 |
| 346 | &Help > E-mail  > &Support | `MIEmailSupport` | `MIEmailSupportClick` | DispatchAction 占位 |
| 347 | &Help > E-mail  > &Bug report | `MIBugReport` | `MIBugReportClick` | DispatchAction 占位 |
| 348 | &Help > E-mail  > Inv: &Questionnaire | `MIFeedback` | `MIFeedbackClick` | DispatchAction 占位 |
| 349 | &Help > - | `BreakInternetUpdate` | `-` | DispatchAction 占位 |
| 350 | &Help > &Question of the Day | `MITipOfTheDay` | `MITipOfTheDayClick` | DispatchAction 占位 |
| 351 | &Help > - | `N31` | `-` | DispatchAction 占位 |
| 352 | &Help > &About | `MIAbout` | `MIAboutClick` | **已接线** |
| 353 | ElementShortcuts | `MIElementShortcuts` | `-` | DispatchAction 占位 |
| 354 | ElementShortcuts > Link | `Link1` | `-` | DispatchAction 占位 |
| 355 | ElementShortcuts > Link > Registry member | `Registrymember1` | `Registrymember1Click` | DispatchAction 占位 |
| 356 | ElementShortcuts > Link > Rename member | `MIRenameMember` | `MIRenamememberClick` | DispatchAction 占位 |
| 357 | ElementShortcuts > Link > External file | `MILinkExternal` | `MILinkExternalClick` | DispatchAction 占位 |
| 358 | ElementShortcuts > Link > Import file | `MIImportFile` | `MIImportFileClick` | DispatchAction 占位 |
| 359 | ElementShortcuts > Link > Hyperlink | `MIHyperlink` | `MIHyperlinkClick` | DispatchAction 占位 |
| 360 | ElementShortcuts > Component | `Component1` | `-` | DispatchAction 占位 |
| 361 | ElementShortcuts > Component > Delete current component | `Deletecurrentcomponent1` | `Deletecurrentcomponent1Click` | DispatchAction 占位 |
| 362 | ElementShortcuts > Component > Component order | `Componentorder1` | `Componentorder1Click` | DispatchAction 占位 |
| 363 | ElementShortcuts > Component > Hyperlink | `Hyperlink1` | `Hyperlink1Click` | DispatchAction 占位 |
| 364 | ElementShortcuts > Component > Set read-point | `Setreadingpoint1` | `Setreadingpoint1Click` | DispatchAction 占位 |
| 365 | ElementShortcuts > Component > Clear read-point | `Clearreadpoint1` | `Clearreadpoint1Click` | DispatchAction 占位 |
| 366 | ElementShortcuts > Component > Go to read-point | `Gotoreadpoint1` | `Gotoreadpoint1Click` | DispatchAction 占位 |
| 367 | ElementShortcuts > Component > View source | `Viewsource1` | `Viewsource1Click` | DispatchAction 占位 |
| 368 | ElementShortcuts > Component > Save locally | `MISaveLocally` | `MISaveLocallyClick` | DispatchAction 占位 |
| 369 | ElementShortcuts > Component > Undo | `Undo1` | `Undo1Click` | DispatchAction 占位 |
| 370 | ElementShortcuts > Component > Next component | `Nextcomponent1` | `Nextcomponent1Click` | DispatchAction 占位 |
| 371 | ElementShortcuts > Dragging | `Dragging1` | `-` | DispatchAction 占位 |
| 372 | ElementShortcuts > Dragging > Drag up | `Dragup1` | `Dragup1Click` | DispatchAction 占位 |
| 373 | ElementShortcuts > Dragging > Drag down | `Dragdown1` | `Dragdown1Click` | DispatchAction 占位 |
| 374 | ElementShortcuts > Dragging > Drag left | `Dragleft1` | `Dragleft1Click` | DispatchAction 占位 |
| 375 | ElementShortcuts > Dragging > Drag right | `Dragright1` | `Dragright1Click` | DispatchAction 占位 |
| 376 | ElementShortcuts > Jump | `Newelement1` | `-` | DispatchAction 占位 |
| 377 | ElementShortcuts > Jump > Ahead | `MIShortcutAhead` | `MIShortcutAheadClick` | DispatchAction 占位 |
| 378 | ElementShortcuts > Jump > Back | `Back1` | `Back1Click` | DispatchAction 占位 |
| 379 | ElementShortcuts > Jump > - | `N46` | `-` | DispatchAction 占位 |
| 380 | ElementShortcuts > Jump > First Element | `FirstElement1` | `FirstElement1Click` | DispatchAction 占位 |
| 381 | ElementShortcuts > Jump > Last Element | `LastElement1` | `LastElement1Click` | DispatchAction 占位 |
| 382 | ElementShortcuts > Jump > Next element | `Nextelement1` | `Nextelement1Click` | DispatchAction 占位 |
| 383 | ElementShortcuts > Jump > Previous element | `Previouselement1` | `Previouselement1Click` | DispatchAction 占位 |
| 384 | ElementShortcuts > Jump > Parent element | `Parentelement1` | `Parentelement1Click` | DispatchAction 占位 |
| 385 | ElementShortcuts > Postpone | `MIPostpone1` | `MIPostpone1Click` | DispatchAction 占位 |
| 386 | ElementShortcuts > Learn | `MILearnBranch` | `MILearnBranchClick` | DispatchAction 占位 |
| 387 | ElementShortcuts > Extract | `Extract1` | `Extract1Click` | DispatchAction 占位 |
| 388 | ElementShortcuts > Schedule Extract | `ScheduleExtract1` | `ScheduleExtract1Click` | DispatchAction 占位 |
| 389 | ElementShortcuts > Cloze | `Cloze1` | `Cloze1Click` | DispatchAction 占位 |
| 390 | ElementShortcuts > Reference | `Reference1` | `Reference1Click` | DispatchAction 占位 |
| 391 | ElementShortcuts > Capitalize | `MICapitalize` | `MICapitalizeClick` | DispatchAction 占位 |
| 392 | ElementShortcuts > EMail | `EMail1` | `EMail1Click` | DispatchAction 占位 |
| 393 | ElementShortcuts > Delete before cursor | `Deletebeforecursor1` | `Deletebeforecursor1Click` | DispatchAction 占位 |
| 394 | ElementShortcuts > Delete after cursor | `Deleteaftercursor1` | `Deleteaftercursor1Click` | DispatchAction 占位 |
| 395 | GlobalShortcuts | `MIGlobalShortcuts` | `-` | DispatchAction 占位 |
| 396 | GlobalShortcuts > Edit | `Edit2` | `-` | DispatchAction 占位 |
| 397 | GlobalShortcuts > Edit > Next component | `MINextComponent` | `MINextComponentClick` | DispatchAction 占位 |
| 398 | GlobalShortcuts > Edit > Element parameters | `MIElementParameters` | `MIElementParametersClick` | DispatchAction 占位 |
| 399 | GlobalShortcuts > Edit > Priority dialog | `Prioritydialog1` | `Prioritydialog1Click` | DispatchAction 占位 |
| 400 | GlobalShortcuts > Edit > Duplicate | `MIDuplicate` | `MIDuplicateClick` | DispatchAction 占位 |
| 401 | GlobalShortcuts > Edit > Swap | `Swap1` | `Swap1Click` | DispatchAction 占位 |
| 402 | GlobalShortcuts > Edit > Transliterate all | `Transliterateall1` | `Transliterateall1Click` | DispatchAction 占位 |
| 403 | GlobalShortcuts > Edit > Editing mode | `MIEditingMode` | `MIEditingModeClick` | DispatchAction 占位 |
| 404 | GlobalShortcuts > Edit > View file | `Viewfile1` | `Viewfile1Click` | DispatchAction 占位 |
| 405 | GlobalShortcuts > Edit > Edit file | `MIEditFile` | `MIEditFileClick` | DispatchAction 占位 |
| 406 | GlobalShortcuts > Edit > View source | `Viewsource2` | `Viewsource2Click` | DispatchAction 占位 |
| 407 | GlobalShortcuts > Edit > Switch image stretch | `Switchimagestretch1` | `Switchimagestretch1Click` | DispatchAction 占位 |
| 408 | GlobalShortcuts > Edit > Filter RTF | `FilterRTF1` | `FilterRTF1Click` | DispatchAction 占位 |
| 409 | GlobalShortcuts > Edit > Plain text | `Plaintext1` | `Plaintext1Click` | DispatchAction 占位 |
| 410 | GlobalShortcuts > Edit > Insert HR | `MIInsertHR` | `MIInsertHRClick` | DispatchAction 占位 |
| 411 | GlobalShortcuts > Learning | `Classify1` | `-` | DispatchAction 占位 |
| 412 | GlobalShortcuts > Learning > Memorize | `Memorize1` | `Memorize1Click` | DispatchAction 占位 |
| 413 | GlobalShortcuts > Learning > Dismiss | `Dismiss1` | `Dismiss1Click` | DispatchAction 占位 |
| 414 | GlobalShortcuts > Learning > Drill | `Drill1` | `Drill1Click` | DispatchAction 占位 |
| 415 | GlobalShortcuts > Learning > Jump interval | `Jumpinterval1` | `Jumpinterval1Click` | DispatchAction 占位 |
| 416 | GlobalShortcuts > Learning > Shift to later | `Shifttolater1` | `Shifttolater1Click` | DispatchAction 占位 |
| 417 | GlobalShortcuts > Learning > Force repetition | `Forcerepetition1` | `Forcerepetition1Click` | DispatchAction 占位 |
| 418 | GlobalShortcuts > Learning > Done | `Done1` | `Done1Click` | DispatchAction 占位 |
| 419 | GlobalShortcuts > Learning > Repetition history | `Repetitionhistory2` | `Repetitionhistory2Click` | DispatchAction 占位 |
| 420 | GlobalShortcuts > Font | `Font1` | `-` | DispatchAction 占位 |
| 421 | GlobalShortcuts > Font > Link registry font | `MINewFont` | `MINewFontClick` | DispatchAction 占位 |
| 422 | GlobalShortcuts > Font > Bold font | `MIBoldFont` | `MIBoldFontClick` | DispatchAction 占位 |
| 423 | GlobalShortcuts > Font > Italic font | `Italicfont1` | `Italicfont1Click` | DispatchAction 占位 |
| 424 | GlobalShortcuts > Font > Underline font | `Underlinefont1` | `Underlinefont1Click` | DispatchAction 占位 |
| 425 | GlobalShortcuts > Font > Increase font size | `Increasefontsize1` | `Increasefontsize1Click` | DispatchAction 占位 |
| 426 | GlobalShortcuts > Font > Decrease font size | `Decreasefontsize1` | `Decreasefontsize1Click` | DispatchAction 占位 |
| 427 | GlobalShortcuts > Template | `Template1` | `-` | DispatchAction 占位 |
| 428 | GlobalShortcuts > Template > Merge with template | `ElWindApplyTemplate` | `ElWindApplyTemplateClick` | DispatchAction 占位 |
| 429 | GlobalShortcuts > Template > Save as default template | `MISaveDefaultTemplate` | `MISaveDefaultTemplateClick` | DispatchAction 占位 |
| 430 | GlobalShortcuts > Template > Impose Template | `ImposeTemplate1` | `ImposeTemplate1Click` | DispatchAction 占位 |
| 431 | GlobalShortcuts > Escape | `MIEscape` | `MIEscapeClick` | DispatchAction 占位 |
| 432 | GlobalShortcuts > Repeat autoplay | `Repeatautoplay1` | `Repeatautoplay1Click` | DispatchAction 占位 |
| 433 | GlobalShortcuts > Test repetition cycle | `MITestRepetition` | `MITestRepetitionClick` | DispatchAction 占位 |
| 434 | GlobalShortcuts > Popup menu | `Popupmenu1` | `Popupmenu1Click` | DispatchAction 占位 |
| 435 | GlobalShortcuts > Show reference | `MIShowReference` | `-` | DispatchAction 占位 |
| 436 | GlobalShortcuts > Remove formatting | `MIRemoveFormattingGlobal` | `MIRemoveFormattingGlobalClick` | DispatchAction 占位 |
| 437 | GlobalShortcuts > - | `N49` | `-` | DispatchAction 占位 |
| 438 | GlobalShortcuts > Download images | `Downloadimages1` | `Downloadimages1Click` | DispatchAction 占位 |
| 439 | GlobalShortcuts > Spellcheck | `Spellcheck1` | `Spellcheck1Click` | DispatchAction 占位 |
| 440 | GlobalShortcuts > Zooming options | `MIProcessImageOptions` | `MIProcessImageOptionsClick` | DispatchAction 占位 |
| 441 | GlobalShortcuts > Web Search | `WebSearch1` | `WebSearch1Click` | DispatchAction 占位 |
| 442 | Edit > -- | `FMIClipboardSep` | （运行时绑定） | **已接线（运行时补的项）** |
| 443 | Edit > Copy | `FMICopyText` | （运行时绑定） | **已接线（运行时补的项）** |
| 444 | Edit > Cut | `FMICutText` | （运行时绑定） | **已接线（运行时补的项）** |
| 445 | Edit > Paste | `FMIPasteText` | （运行时绑定） | **已接线（运行时补的项）** |
| 446 | File > Close collection | `FMICloseCollection` | （运行时绑定） | **已接线（运行时补的项）** |
| 447 | Window > Element window | `FMIElementWindow` | （运行时绑定） | **已接线（运行时补的项）** |

---

## 4. 接线是怎么做的

### 4.1 状态只有一个来源：`FMenuRoot`

`TSMMain` 新增私有字段 `FMenuRoot: string`（当前集合根目录，`''` = 没打开集合）、
`FLearnForm`、以及 5 个运行时菜单项引用。所有联动都从它算：

```pascal
procedure TSMMain.SyncMenuState;      // 没集合 -> 依赖集合的项 Enabled := False
procedure TSMMain.CollectionOpened(const ARoot: string);   // 打开后：SetDefaultCollection + SyncMenuState
procedure TSMMain.CloseCollectionRoot;                     // 关闭后：ElWind.Hide + SetDefaultCollection('') + SyncMenuState
```

打开集合顺手做 `SetDefaultCollection(FMenuRoot)`：`smactions.OpenRebuiltForm` 放出来的
89 个重建对话框都按 `CollectionRootFor()` 取数据，这样从菜单开出来的 Contents /
Browser / Statistics 看到的是**当前集合**，不是写死的默认目录。

### 4.2 逐条实现

| 菜单项 | 处理函数 | 实现 |
|---|---|---|
| File > Open collection | `MIOpenClick` | `OpenDialog1`（`ofPathMustExist`，集合就是目录）→ 目录/文件都接受（文件则折成所在目录）→ `LoadCollectionRoot`：`ElWind.LoadCollection(root)` + `Show` + `CollectionOpened(root)` |
| File > Close collection（补） | `MICloseCollectionClick` | `CloseCollectionRoot`：`ElWind` 里的 `TSMCollection` 是私有字段、外部没有 CloseCollection，所以把元素窗口收起 + 标题改成 `Element Window - no collection`，同时清掉默认集合、把依赖集合的菜单项灰掉 |
| File > Exit | `MIExitClick` | `Application.Terminate` |
| Edit > Cut / Copy / Paste（补） | `MICutTextClick` / `MICopyTextClick` / `MIPasteTextClick` | 先看 `Screen.ActiveControl`：是 `TCustomEdit`（TEdit/TMaskEdit/TMemo）就 `CutToClipboard/CopyToClipboard/PasteFromClipboard`；否则 Copy 取 `ElWind.CurrentSelection` 的选中文本写剪贴板（真能用），Cut 给出「正文删除未重建，已复制到剪贴板」，Paste 给出「正文插入未重建」 |
| Search > Find elements / Find texts / Find in article / Find selection | `MIFind*Click` | `OpenRebuiltForm('TMyFindDlg')` |
| Search > Search and replace | `MIFindAndReplaceClick` | `OpenRebuiltForm('TMyReplaceDlg')` |
| Learn > Learn / Stages 1-2-3 | `MILearnOutstandingClick`（Learn 与 Stages>1 共用）/ `MILearnNewClick` / `MILearnDrillClick` | `DoLearn`：复用同一个 `TLearnForm`（Owner=SMMain），`OpenCollection(FMenuRoot)` + `Show` |
| View > All / Memorized / Dismissed / Topics / Items | `MIBrowse*Click` | `OpenRebuiltForm('TBrowser')` |
| Window > Contents | `MIOpenContentsClick` | `uContents.ShowContentsWindow(FMenuRoot)`（**非模态**，拿的是 `sm19.lpr` 里那个全局 `Contents`，落盘后自动刷新） |
| Window/Statistics 与 Toolkit>Statistics>Statistics | `MIStatisticsClick`（两个项共用一个 handler） | `OpenRebuiltForm('TStats')` |
| Window > Element data 与 Toolkit>Statistics>Element data | `MIElementStatisticsClick` | `OpenRebuiltForm('TElDataWind')` |
| Window > Ancestors | `MIAncestorsClick` | `OpenRebuiltForm('TAncestors')` |
| Window > Element window（补） | `MIElementWindowClick` | `ElWind.Show` + `BringToFront` |
| Toolkit > Options | `MIOptionsClick` | `OpenRebuiltForm('TOptions')` |
| Toolkit > Plan | `MIPlanClick` | `OpenRebuiltForm('TPlanDlg')` |
| Toolkit > Calendar（Workload） | `MIWorkloadClick` | `OpenRebuiltForm('TWorkloadForm')` |
| Toolkit > Sleep Chart / Commander / Tasklist / Mercy | `MISleepChartClick` / `MICommanderClick` / `MITasklistClick` / `MIMercyClick` | `OpenRebuiltForm('TSleepForm' / 'TCommanderDlg' / 'TTaskManager' / 'TMercyOptions')` |
| Help > About | `MIAboutClick` | `OpenRebuiltForm('TAboutBox')` |

合计 **30 个 .lfm 项** + **5 个运行时补的入口**。

### 4.3 运行时补的 5 个入口（不改 .lfm）

`BuildMenuExtras`（`FormCreate` 里调用）只 `TMenuItem.Create(Self)` + `Insert`：

| 加在哪 | 变量名 | Caption | 为什么 |
|---|---|---|---|
| File，紧跟 Open collection | `FMICloseCollection` | `C&lose collection` | .lfm 里没有 Close（原版也没有），任务书要求 |
| Edit 最前面 | `FMICutText` / `FMICopyText` / `FMIPasteText` (+`FMIClipboardSep`) | `Cu&t` / `&Copy` / `&Paste` | 主菜单里没有任何文本剪贴板项 |
| Window，紧跟 Contents | `FMIElementWindow` | `&Element window` | .lfm 里没有「把元素窗口叫回来」的入口 |

### 4.4 状态联动（第三步）

| 没有集合时灰掉 | 一直可用 |
|---|---|
| `FMICloseCollection`、`MILearnAll`、`MILearnOutstanding`、`MILearnNew`、`MILearnDrill`、`MIOpenContents`、`MIBrowseAll/Memorized/Topics/Items/Dismissed`、`MIFindElements/Substring/InText/Selection/AndReplace`、`MIStatistics`、`MIStatistics1`、`MIElementStatistics`、`MIElementData1`、`MIAncestors`、`MIPlan`、`MIWorkload`、`MISleepChart`、`MITasklist`、`MIMercy`、`MICommander` | `MIOpen`、`MIOptions`、`MIAbout`、`MIExit`、`FMICutText`/`FMICopyText`/`FMIPasteText` |

`FMIElementWindow.Enabled := ElWind <> nil`（元素窗口建好之前点不到）。
触发点：`FormCreate`、`CollectionOpened`、`CloseCollectionRoot`；另外 `sm19.lpr` 里
`--open=...` 之后会调一次 `SMMain.CollectionOpened(...)`，所以带参数启动时菜单状态也是对的。

### 4.5 顺手修掉的一个真问题：顶级菜单项点不开下拉

`.lfm` 给 8 个顶级菜单项都绑了 `DispatchAction` 占位的 `OnClick`
（`MIFileClick / MIEditClick / MISearchClick / MILearnClick / MIViewClick / MIToolsClick /
MIWindowClick / MIHelpClick`）。实测：**点 File 只弹「Not implemented yet」，下拉菜单根本展不开**
（`shots/_probe_click_F.png` 就是修之前的证据）。

修法（不动 .lfm）：`BuildMenuExtras` 把 8 个容器项的 `OnClick` 清成 `nil`、`Tag` 标成 3，
下拉就正常了。这 8 个 handler 本体没改，仍然是 `DispatchAction` 占位。

---

## 5. 验证

### 5.1 编译

```text
C:\lazarus\lazbuild.exe sm19.lpi
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
```

### 5.2 自检（`--menuselftest`，退出码 0 = 全过）

```text
# uSMMain 主窗口菜单接线自检  2026-12-01 01:59:28
# collection root argument: F:\Projects\逆向\sm19src\work\coll\EXTEST_MENU
PASS  extras-built  Close collection / Cut / Copy / Paste / Element window 全部存在
PASS  close-follows-open  Open=0 Close=1
PASS  clipboard-on-top-of-edit  Cut/Copy/Paste 在 Edit 菜单最前面
PASS  wired-tag-count  tag=1 的项 30 个（.lfm 里接好的）
PASS  added-tag-count  tag=2 的项 6 个（运行时补的：5 个入口 + 1 个分隔符）
PASS  containers-cleared  tag=3 的项 8 个（容器项 OnClick 已清空，下拉才能展开）
PASS  no-coll-close  File > Close collection = off
PASS  no-coll-learn  Learn > Learn = off
PASS  no-coll-contents  Window > Contents = off
PASS  no-coll-browser  View > All = off
PASS  no-coll-find  Search > Find elements = off
PASS  no-coll-options  Toolkit > Options = on
PASS  no-coll-about  Help > About = on
PASS  no-coll-open  File > Open collection = on
PASS  open-root  FMenuRoot=F:\Projects\逆向\sm19src\work\coll\EXTEST_MENU
PASS  open-elwind  ElWind.CurrentSlot=1
PASS  open-default-collection  重建对话框看到的是 F:\Projects\逆向\sm19src\work\coll\EXTEST_MENU
PASS  open-close-enabled  Close collection = on
PASS  open-learn-enabled  Learn = on
PASS  open-contents-enabled  Contents = on
PASS  open-find-enabled  Find elements = on
PASS  learn-form  TLearnForm candidates=3
PASS  close-reset  关掉后 Close / Learn 又灰了
PASS  click-MIFavorites  OnClick ran, no exception
PASS  click-MIBackup  OnClick ran, no exception
PASS  click-MICopy  OnClick ran, no exception
PASS  click-MIRecover  OnClick ran, no exception
PASS  click-MIImport  OnClick ran, no exception
PASS  click-MIExport  OnClick ran, no exception
PASS  click-MIAddItem  OnClick ran, no exception
PASS  click-MIEditText  OnClick ran, no exception
PASS  click-MIDeleteElement  OnClick ran, no exception
PASS  click-MIWebSearch  OnClick ran, no exception
PASS  click-MIGoNeural  OnClick ran, no exception
PASS  click-MIThemes  OnClick ran, no exception
PASS  click-MIHelpGuide  OnClick ran, no exception
PASS  click-MIRandomize  OnClick ran, no exception
PASS  click-MISimulation  OnClick ran, no exception
PASS  unwired-sweep  306 个 tag=0 菜单项全部 Click 过，异常 0 个

RESULT: ALL PASS
```

（集合用的是 `work/coll/EXTEST_MENU` —— `C:\supermemo\systems\EXTEST` 的副本，
原始集合一个字节没动。）

### 5.3 功能验证（真鼠标 / 真菜单，不是直接调函数）

| 要求 | 怎么验的 | 证据 |
|---|---|---|
| File > Open 能打开集合 | 鼠标点 File → 按 `O` → 真实 `TOpenDialog` 里填 `\collection.ini` → 点「打开」 | `shots/menu_08/09/10/11_*.png`；日志 `menu: File > Open collection -> …EXTEST_MENU (slot=1)`，元素窗口标题变成 `Element Window - EXTEST_MENU - slot 1/13 - Concept` |
| Learn > Learn 能弹出复习界面 | 鼠标点 File → 右方向键 3 次到 Learn → 按 `L` → Enter | `shots/menu_12_learn_form.png`（`Learn - EXTEST_MENU - card 1/3`，五档评分按钮） |
| View > Contents 能弹出树窗口（实际在 Window 菜单） | 鼠标点 File → 右 6 次到 Window → 按 `C` → Enter | `shots/menu_13_contents_window.png`（`Contents - EXTEST_MENU - 13 slots`，11 live / 13 slots） |
| 其余核心入口都真的开得出窗口 | `--menuclick=MIOptions/MIStatistics/MIFindElements/MIPlan/MIWorkload/MIAbout` + 日志 | 每条都出现 `open <类名>` + `populated <类名>`（见第 4.2 表） |
| 没接线的 350 个点了不能崩 | 自检里把**全部 306 个 tag=0 项**按顺序 `Click` 一遍（`SuppressActions>0` 让 `DispatchAction` 静默返回） | `PASS unwired-sweep 306 个 tag=0 菜单项全部 Click 过，异常 0 个` |
| 没接线的项点了之后的行为 | 抽一个真点（不静音）：`shots/_probe_click_F.png` 里的「Not implemented yet」框就是 `DispatchAction` 的原有行为，没变 |

### 5.4 截图

| 文件 | 内容 |
|---|---|
| `shots/menu_00_main_window.png` | 主窗口（五个菜单 + 工具栏 + 元素窗口），集合已打开 |
| `shots/menu_01_file_open.png` | File 展开：**Open collection / Close collection（新）** / Favorites / … / Exit |
| `shots/menu_02_learn_open.png` | Learn 展开：Learn (Ctrl+L) / Go neural / Stages / Sorting / Postpone / Random / Cut drills |
| `shots/menu_03_view_open.png` | View 展开：Outstanding / Link list / … / Topics / Items / Tasks / … |
| `shots/menu_04_toolkit_open.png` | Toolkit 展开：Commander / Calendar / Sleep Chart / Plan / Mercy / Tasklist / Statistics / … / Options |
| `shots/menu_05_nocollection_file_greyed.png` | 没集合：**Close collection 灰**、Open collection 亮 |
| `shots/menu_06_nocollection_learn_greyed.png` | 没集合：**Learn / Stages 灰** |
| `shots/menu_07_nocollection_window_greyed.png` | 没集合：Window 菜单（Contents / Statistics / Element data / Ancestors 全灰） |
| `shots/menu_08_open_collection_dialog.png` | File > Open collection 弹出的真实文件对话框 |
| `shots/menu_09_open_dialog_typed_path.png` | 对话框里填好集合目录 |
| `shots/menu_10_after_open_collection.png` | 打开之后的元素窗口 |
| `shots/menu_11_file_after_open.png` | 打开之后 File 菜单：**Close collection 变亮** |
| `shots/menu_12_learn_form.png` | Learn > Learn 出来的复习界面 |
| `shots/menu_13_contents_window.png` | Window > Contents 出来的树窗口 |

---

## 6. 遇到的问题（按踩到的顺序）

1. **任务书说的「`OpenRebuiltForm` 按类名打开窗口，已有映射表（options/contents/…）」和代码不符。**
   `smactions.OpenRebuiltForm` 里只有 `GetClass(AClassName)`；`FormMap` 那张表只被
   `DispatchAction → LookupFormName(Caption)` 用来**反查类名**。所以传 `'options'` 一定
   拿不到类、静默 `Exit`（`OpenRebuiltForm` 返回 False，什么都不发生）。
   解决：`TSMMain.RebuiltClassName` 把短键换成类名（`options → TOptions`、
   `statistic → TStats`、`find → TMyFindDlg` …），直接传类名也照收。
2. **8 个顶级菜单项的 `OnClick` 挡住下拉**（见 4.5）。`.lfm` 不能改，所以在
   `BuildMenuExtras` 里清 `OnClick`。
3. **`ElWind` 没有 `CloseCollection`**：`FCollection` 是私有字段，外部拿不到。
   Close collection 只能做到「收起窗口 + 标明没有集合 + 清掉默认集合 + 灰掉菜单」；
   要把集合对象真正释放掉，得在 `uElWind` 里加一个 public `CloseCollection`（不在本次
   改动范围内，见第 7 节）。
4. **`TLearnForm` 挂在 `Application` 名下会在退出时二次 Free**：`Application` 收尾时先
   销毁它，`TSMMain.FormDestroy` 再 `Free` 一次 → LCL finalization 卡死（进程不退出、
   没有窗口、单线程）。解决：改为 `TLearnForm.Create(Self)`（Owner = 主窗口），
   `FormDestroy` 只断引用。
5. **自检把 306 个项全点一遍时卡在 `File > Tools > View report`**：`MIReportClick`
   调的是 `smmain` 里的 `RunExportDemo(Self)`（`smdemo` 的真实实现，会开导出对话框），
   并不是 `DispatchAction` 占位。全工程这样的项只有 2 个
   （`MIReport`、`MIImportText`），标成 `Tag=4` 后自检跳过，报告里也单独列出来。
6. **并行 agent 把工程编坏过一次**：`units/uSpreadPrioritiesDlg.pas` 用了
   `SuppressActions` 但 uses 里缺 `smsettings`，`lazbuild` 在它那里就停，`uSMMain`
   根本没轮到编译。由父 agent 那边补上 `smsettings` 后恢复（`SuppressActions` 是
   `smsettings.pas:24` 的全局变量）。

---

## 7. 还没做 / 建议下一步

* **`ElWind.CloseCollection`**：给 `uElWind` 加一个 public 方法真正释放 `FCollection`、
  清 `FHtml`、把标题复位，`File > Close collection` 就完整了（现在只是「收起」）。
  需要改 `units/uElWind.pas`，超出本次「只改 uSMMain.pas + sm19.lpr」的边界。
* **Edit > Cut 的正文删除**、**Paste 的正文插入**：需要 `uElWind` 暴露「把选中区间替换成
  文本」的入口（`smextract`/`smwrite` 已经有落盘能力，缺的是从 IPRO 面板回到正文的写路径）。
* 其余 401 个占位项（含 Import/Export 二级菜单、ElementShortcuts/GlobalShortcuts 里的
  快捷键表）继续走 `DispatchAction`，点了弹「Not implemented yet」，行为和本次改动前一致。

---

## 8. 复现命令

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi

# 菜单表 + 自检（退出码 0 = 全过）
.\sm19.exe --open=work\coll\EXTEST_MENU `
    --menutable=work\menu_wiring.txt `
    --menuselftest=work\menu_selftest.txt

# 主窗口 + 五个菜单（截图用）
.\sm19.exe --mainmenu=1 --open=work\coll\EXTEST_MENU
#   然后用鼠标点菜单栏；脚本化：python tools\menu_shots.py all

# 用真实的 TMenuItem.Click 打开某个窗口（模态的会阻塞，方便截图）
.\sm19.exe --mainmenu=1 --open=work\coll\EXTEST_MENU --menuclick=MIOptions --menuclick-delay=1800
```

工具脚本（都在 `tools/`，不属于产品代码）：
`lfm_menus.py`（解析 .lfm 出菜单树）、`merge_menu_table.py`（合成完整表）、
`menu_shots.py`（真鼠标点菜单 + PrintWindow 截图）、`probe_*.py`（定位「点不开下拉」的证据）。

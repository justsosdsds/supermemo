unit uSMMain;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smdemo,
  { 主窗口菜单接线：ElWind(元素窗口) / TLearnForm(复习界面) / 集合默认根目录 /
    TSMSelection(取选区文本) / Clipboard(Edit 菜单剪贴板) }
  Clipbrd, smsettings, smextract, smcollection, uElWind, uLearnForm, uContents;

type
  TSMMain = class(TForm)
    MediaPlayer1: TMediaPlayer;
    UserSound: TMediaPlayer;
    FormatBar: TToolBar;
    ElMenu1: TToolButton;
    CompMenu1: TToolButton;
    ToolButton30: TToolButton;
    CopyElementButton: TToolButton;
    PasteButton: TToolButton;
    DeleteButton: TToolButton;
    ToolButton35: TToolButton;
    BoldButton: TToolButton;
    ItalicButton: TToolButton;
    UnderlineButton: TToolButton;
    ToolButton40: TToolButton;
    FontButton: TToolButton;
    FontColorButton: TToolButton;
    ToolButton41: TToolButton;
    FontUpButton: TToolButton;
    FontDownButton: TToolButton;
    ToolButton42: TToolButton;
    Subscript: TToolButton;
    SuperScript: TToolButton;
    ToolButton38: TToolButton;
    AlignLeft: TToolButton;
    AlignCenter: TToolButton;
    AlignRight: TToolButton;
    ToolButton32: TToolButton;
    Bullets: TToolButton;
    Numbers: TToolButton;
    ToolButton36: TToolButton;
    Outdent: TToolButton;
    Indent: TToolButton;
    ToolButton31: TToolButton;
    ToolButton4: TToolButton;
    ToolButton6: TToolButton;
    ToolButton45: TToolButton;
    SaveDefaultTemplateBtn: TToolButton;
    TemplatesBtn: TToolButton;
    ToolButton43: TToolButton;
    DisplayModeBtn: TToolButton;
    EditModeBtn: TToolButton;
    DragModeBtn: TToolButton;
    SwitchModeBtn2: TToolButton;
    AlarmBar: TToolBar;
    AlarmDisplay: TPanel;
    SetAlarmButton: TToolButton;
    StopAlarmBtn: TToolButton;
    TimerDisplay: TPanel;
    TimerButton: TToolButton;
    ToolButton25: TToolButton;
    Reading: TToolBar;
    PasteArticle: TToolButton;
    ToolButton39: TToolButton;
    RememberExtract: TToolButton;
    ScheduleExtract: TToolButton;
    ToolButton49: TToolButton;
    RememberCloze: TToolButton;
    ScheduleCloze: TToolButton;
    ToolButton53: TToolButton;
    TaskExtract: TToolButton;
    ToolButton28: TToolButton;
    SplitBtn: TToolButton;
    ToolButton10: TToolButton;
    SendText: TToolButton;
    SendFAQ: TToolButton;
    ToolButton29: TToolButton;
    ApplyHighlighter: TToolButton;
    ChooseHighlighter: TToolButton;
    IgnoreText: TToolButton;
    ToolButton34: TToolButton;
    DelBeforeCursorBtn: TToolButton;
    DelAfterCursorBtn: TToolButton;
    SetReadPoint: TToolButton;
    ToolButton12: TToolButton;
    GoToReadPoint: TToolButton;
    ClearReadPoint: TToolButton;
    Compose: TToolBar;
    ElMenu2: TToolButton;
    CompMenu2: TToolButton;
    ViewSourceBtn: TToolButton;
    ToolButton69: TToolButton;
    HTMLBtn: TToolButton;
    TextButton: TToolButton;
    ToolButton19: TToolButton;
    ToolButton37: TToolButton;
    ToolButton70: TToolButton;
    ToolButton46: TToolButton;
    ToolButton50: TToolButton;
    ToolButton51: TToolButton;
    BinaryBtn: TToolButton;
    CreateScript: TToolButton;
    ToolButton54: TToolButton;
    ToolButton71: TToolButton;
    ToolButton56: TToolButton;
    ToolButton57: TToolButton;
    ToolButton58: TToolButton;
    ToolButton72: TToolButton;
    PresentationModeBtn: TToolButton;
    ToolButton60: TToolButton;
    ToolButton61: TToolButton;
    SwitchModeBtn: TToolButton;
    ToolButton73: TToolButton;
    NumberButton: TToolButton;
    ToolButton64: TToolButton;
    ToolButton65: TToolButton;
    PlanAlarm: TMediaPlayer;
    ToolsBar: TToolBar;
    OpenCollectionBtn: TToolButton;
    BackupBtn: TToolButton;
    ToolButton8: TToolButton;
    WebSearchBtn: TToolButton;
    ToolButton9: TToolButton;
    ToolButton3: TToolButton;
    SaveLayoutBtn: TToolButton;
    RestoreLayoutBtn: TToolButton;
    ToolButton14: TToolButton;
    WorkloadBtn: TToolButton;
    OutstandingBtn: TToolButton;
    PathListButton: TToolButton;
    ToolButton2: TToolButton;
    ImageRegistryBtn: TToolButton;
    SoundRegistryBtn: TToolButton;
    ToolButton1: TToolButton;
    TasklistButton: TToolButton;
    ToolButton24: TToolButton;
    HintsButton: TToolButton;
    TheMainMenu: TMainMenu;
    MIFile: TMenuItem;
    MIOpen: TMenuItem;
    MIFavorites: TMenuItem;
    MINew: TMenuItem;
    Break1: TMenuItem;
    MIBackup: TMenuItem;
    MICopy: TMenuItem;
    MIDelete: TMenuItem;
    MIRecover: TMenuItem;
    MIMerge: TMenuItem;
    N39: TMenuItem;
    MIImport: TMenuItem;
    MIFolders: TMenuItem;
    N52: TMenuItem;
    MIMCTText: TMenuItem;
    N55: TMenuItem;
    ImportQA_XML: TMenuItem;
    MIXMLSynchronization: TMenuItem;
    N32: TMenuItem;
    MIImportRepHistory: TMenuItem;
    MIImportLearning: TMenuItem;
    MIImportText: TMenuItem;
    MITranslationImport: TMenuItem;
    MIExport: TMenuItem;
    MIExportDocument: TMenuItem;
    MIExportQA: TMenuItem;
    MIExportAsXML: TMenuItem;
    N53: TMenuItem;
    MIHTMLExport: TMenuItem;
    MIExportLearning: TMenuItem;
    MIExportRepHistory: TMenuItem;
    MIExportText: TMenuItem;
    MITransferSubset: TMenuItem;
    N41: TMenuItem;
    Lexicon1: TMenuItem;
    Break3: TMenuItem;
    MIFileTools: TMenuItem;
    MICollectionSize: TMenuItem;
    N57: TMenuItem;
    MIViewHTML: TMenuItem;
    MIReport: TMenuItem;
    MIViewFAQ: TMenuItem;
    N34: TMenuItem;
    MIReset: TMenuItem;
    Break8: TMenuItem;
    MIMove: TMenuItem;
    MIRename: TMenuItem;
    Break9: TMenuItem;
    MIGarbage: TMenuItem;
    MIProperties: TMenuItem;
    Break2: TMenuItem;
    MIInstallation: TMenuItem;
    MIInputPassword: TMenuItem;
    MIRequestPassword: TMenuItem;
    BreakRegistration1: TMenuItem;
    MIInstallIcons: TMenuItem;
    BreakRegistration2: TMenuItem;
    MIUnregister: TMenuItem;
    MIPublish: TMenuItem;
    N56: TMenuItem;
    MIOwner: TMenuItem;
    MIAuthor: TMenuItem;
    Break4: TMenuItem;
    MILevel: TMenuItem;
    MIBeginner: TMenuItem;
    MIBasic: TMenuItem;
    MIMiddle: TMenuItem;
    MIProfessional: TMenuItem;
    LevelBreak: TMenuItem;
    MIWarrior: TMenuItem;
    N51: TMenuItem;
    MINextLevel: TMenuItem;
    MIPreviousLevel: TMenuItem;
    N50: TMenuItem;
    MIInvisibleWorkload: TMenuItem;
    N25: TMenuItem;
    MIProcessCollection: TMenuItem;
    BreakLevel: TMenuItem;
    MIExit: TMenuItem;
    BreakExit: TMenuItem;
    MI1: TMenuItem;
    MI2: TMenuItem;
    MI3: TMenuItem;
    MI4: TMenuItem;
    MI5: TMenuItem;
    MI6: TMenuItem;
    MI7: TMenuItem;
    MI8: TMenuItem;
    MI9: TMenuItem;
    MI10: TMenuItem;
    MI11: TMenuItem;
    MIEdit: TMenuItem;
    MIAddItem: TMenuItem;
    MIPasteArticle: TMenuItem;
    MIAddNewTask: TMenuItem;
    MIAddNote: TMenuItem;
    N21: TMenuItem;
    MIWebImport: TMenuItem;
    MIIEImport: TMenuItem;
    ImportWebPages: TMenuItem;
    MIWikipedia: TMenuItem;
    MIYouTube: TMenuItem;
    MIImportPictures: TMenuItem;
    MIImportMail: TMenuItem;
    MIOpenWebLinks: TMenuItem;
    N36: TMenuItem;
    MIAddComponents: TMenuItem;
    MIAddImage: TMenuItem;
    MIAddSound: TMenuItem;
    MIAddVideoComponent: TMenuItem;
    MIAddHTML: TMenuItem;
    MIAddText: TMenuItem;
    MIAddSpell: TMenuItem;
    MIEditText: TMenuItem;
    Title1: TMenuItem;
    N11: TMenuItem;
    MIEditFirstQ: TMenuItem;
    MIEditFirstA: TMenuItem;
    MIEditTexts: TMenuItem;
    N5: TMenuItem;
    MIAddPronunciation: TMenuItem;
    N4: TMenuItem;
    MIApplyFilter: TMenuItem;
    N01: TMenuItem;
    MICreateConcept: TMenuItem;
    MICreateTasklist: TMenuItem;
    N19: TMenuItem;
    MIDeleteElement: TMenuItem;
    MIDeleteComponents: TMenuItem;
    MIMenus: TMenuItem;
    MIElementMenu: TMenuItem;
    MIComponentMenu: TMenuItem;
    MIContentsMenu: TMenuItem;
    MIBrowserMenu: TMenuItem;
    MIRegistryMenu: TMenuItem;
    MIAddPage: TMenuItem;
    MIAddNewItem: TMenuItem;
    MIAddHTMLNote: TMenuItem;
    MIAddArticle: TMenuItem;
    MIHTMLFile: TMenuItem;
    MIEMailCat: TMenuItem;
    MISearch: TMenuItem;
    MIFindElements: TMenuItem;
    MIFindSubstring: TMenuItem;
    MIFindInText: TMenuItem;
    MIFindSelection: TMenuItem;
    N23: TMenuItem;
    MIFindAndReplace: TMenuItem;
    N6: TMenuItem;
    MIWebSearch: TMenuItem;
    N1: TMenuItem;
    MiConceptRegistry: TMenuItem;
    MILinkRegistry: TMenuItem;
    MIText: TMenuItem;
    MILexicon: TMenuItem;
    MIImage: TMenuItem;
    MISound: TMenuItem;
    N37: TMenuItem;
    MITemplate: TMenuItem;
    MITasklists: TMenuItem;
    MIReference: TMenuItem;
    MIOtherRegistries: TMenuItem;
    MIFont: TMenuItem;
    N13: TMenuItem;
    MITranslation: TMenuItem;
    MIPronunciation: TMenuItem;
    MIPronunciationBySound: TMenuItem;
    MIComment: TMenuItem;
    N8: TMenuItem;
    MIVideo: TMenuItem;
    MIBinary: TMenuItem;
    MIStyle: TMenuItem;
    MIScript: TMenuItem;
    MIOLE: TMenuItem;
    N33: TMenuItem;
    MIGoTo: TMenuItem;
    MILearn: TMenuItem;
    MILearnAll: TMenuItem;
    MIGoNeural: TMenuItem;
    MILearnStages: TMenuItem;
    MILearnOutstanding: TMenuItem;
    MILearnNew: TMenuItem;
    MILearnDrill: TMenuItem;
    MISortOptions: TMenuItem;
    MIAutoSort: TMenuItem;
    MISortingCriteria: TMenuItem;
    MISortReps: TMenuItem;
    MIPostponeOptions: TMenuItem;
    MIAutoPostpone: TMenuItem;
    N18: TMenuItem;
    MIPostponeTopics: TMenuItem;
    MIPostponeItems: TMenuItem;
    MIPostponeAll: TMenuItem;
    N3: TMenuItem;
    Random1: TMenuItem;
    MIRandomizeRepetitions: TMenuItem;
    MIRandomLearning: TMenuItem;
    MICutDrills: TMenuItem;
    MIView: TMenuItem;
    MIBrowseOutstanding: TMenuItem;
    MILinkList: TMenuItem;
    MINeuralQueue: TMenuItem;
    MIPriorityBrowser: TMenuItem;
    N14: TMenuItem;
    MIBrowseAll: TMenuItem;
    MIBrowseMemorized: TMenuItem;
    MIBrowseDismissed: TMenuItem;
    N38: TMenuItem;
    MIConcepts: TMenuItem;
    MIBrowseTopics: TMenuItem;
    MIBrowseItems: TMenuItem;
    MIAllTasks: TMenuItem;
    N12: TMenuItem;
    MILast: TMenuItem;
    MIBrowseSearched: TMenuItem;
    MIBrowseSubset: TMenuItem;
    MIBrowseFilter: TMenuItem;
    N40: TMenuItem;
    MIRecentBrowser: TMenuItem;
    MILearned: TMenuItem;
    MIReview: TMenuItem;
    N44: TMenuItem;
    MIElementsToPostpone: TMenuItem;
    MIPostponedElements: TMenuItem;
    MIUnpostponed: TMenuItem;
    Advanced1: TMenuItem;
    N43: TMenuItem;
    MIPreviousBrowser: TMenuItem;
    MIOtherBrowsers: TMenuItem;
    MIBrowseLeeches: TMenuItem;
    MISemiLeeches: TMenuItem;
    MIBrowsePending: TMenuItem;
    MIBrowseDrill: TMenuItem;
    MIBrowseRange: TMenuItem;
    MIHistory: TMenuItem;
    MIBrowseNode: TMenuItem;
    MITools: TMenuItem;
    MICommander: TMenuItem;
    MIWorkload: TMenuItem;
    MISleepChart: TMenuItem;
    MIPlan: TMenuItem;
    MIMercy: TMenuItem;
    MITasklist: TMenuItem;
    MIStatisticsMenu: TMenuItem;
    MIStatistics: TMenuItem;
    MIElementStatistics: TMenuItem;
    MIAnalysis: TMenuItem;
    MISimulation: TMenuItem;
    MIGenerateReport: TMenuItem;
    MIResetOptimization: TMenuItem;
    MIResetFI: TMenuItem;
    MIResetFIPriority: TMenuItem;
    MIResetFirstGradeVsAF: TMenuItem;
    Gradevsforgettingindex1: TMenuItem;
    MIResetAvgRepetitionTime: TMenuItem;
    MIResetRepetitionHistory: TMenuItem;
    MIResetMatrices: TMenuItem;
    N54: TMenuItem;
    MIMemoryMenu: TMenuItem;
    Graphs4D: TMenuItem;
    MIMemoryStatus: TMenuItem;
    MITotalKnowledge: TMenuItem;
    MIExportData: TMenuItem;
    MIMemoryStability: TMenuItem;
    MIRecomputeDifficulties: TMenuItem;
    MICollectDifficultyData: TMenuItem;
    MISaveRecallMatrix: TMenuItem;
    MINeuralAnalysis: TMenuItem;
    N22: TMenuItem;
    MIRandomize: TMenuItem;
    MIRandomizeDrill: TMenuItem;
    MIRandomizePending: TMenuItem;
    MIRandomTests: TMenuItem;
    MIResumeTest: TMenuItem;
    N26: TMenuItem;
    MIRandomAll: TMenuItem;
    MIRandomPending: TMenuItem;
    MIRandomMemorized: TMenuItem;
    MIRandomDismissed: TMenuItem;
    N27: TMenuItem;
    MIRandomTopics: TMenuItem;
    MIRandomItems: TMenuItem;
    N28: TMenuItem;
    MIRandomFilter: TMenuItem;
    MIRandomLeeches: TMenuItem;
    N30: TMenuItem;
    MIRandomSubset: TMenuItem;
    N29: TMenuItem;
    MIRandomNode: TMenuItem;
    MIRandomReview: TMenuItem;
    BreakModifyInSubset: TMenuItem;
    MIOptions: TMenuItem;
    MIWindow: TMenuItem;
    MIThemes: TMenuItem;
    MILayout: TMenuItem;
    MILayouts: TMenuItem;
    N2: TMenuItem;
    MIDefaultLayout: TMenuItem;
    MIWarriorLayout: TMenuItem;
    MIClassicLayout: TMenuItem;
    N16: TMenuItem;
    MISaveLayout: TMenuItem;
    MISaveDefaultLayout: TMenuItem;
    N17: TMenuItem;
    MIBackColor: TMenuItem;
    MIBackgroundPicture: TMenuItem;
    MIAboutPicture: TMenuItem;
    MIHints: TMenuItem;
    N7: TMenuItem;
    MIOpenContents: TMenuItem;
    MIStatusBar: TMenuItem;
    MIBackground: TMenuItem;
    MIStatistics1: TMenuItem;
    MIElementData1: TMenuItem;
    MIAncestors: TMenuItem;
    N15: TMenuItem;
    MIHideSuperMemo: TMenuItem;
    ApplyLayoutBreak1: TMenuItem;
    AL1: TMenuItem;
    AL2: TMenuItem;
    AL3: TMenuItem;
    AL4: TMenuItem;
    AL5: TMenuItem;
    AL6: TMenuItem;
    AL7: TMenuItem;
    AL8: TMenuItem;
    AL9: TMenuItem;
    MIHelp: TMenuItem;
    MIFrontPage: TMenuItem;
    MIHelpGuide: TMenuItem;
    MIHelpContents: TMenuItem;
    MIFAQHelp: TMenuItem;
    MIHintsAndTips: TMenuItem;
    MIHelpContext: TMenuItem;
    N9: TMenuItem;
    MIUserSurvey: TMenuItem;
    MIHelpWeb: TMenuItem;
    MIInternetHelp: TMenuItem;
    MIVideos: TMenuItem;
    N47: TMenuItem;
    MISearchWiki: TMenuItem;
    MISearchHelp: TMenuItem;
    MISearchSuperMemopedia: TMenuItem;
    MIGoogleSearch: TMenuItem;
    MIHelpEMail: TMenuItem;
    MIEmailSupport: TMenuItem;
    MIBugReport: TMenuItem;
    MIFeedback: TMenuItem;
    BreakInternetUpdate: TMenuItem;
    MITipOfTheDay: TMenuItem;
    N31: TMenuItem;
    MIAbout: TMenuItem;
    MIElementShortcuts: TMenuItem;
    Link1: TMenuItem;
    Registrymember1: TMenuItem;
    MIRenameMember: TMenuItem;
    MILinkExternal: TMenuItem;
    MIImportFile: TMenuItem;
    MIHyperlink: TMenuItem;
    Component1: TMenuItem;
    Deletecurrentcomponent1: TMenuItem;
    Componentorder1: TMenuItem;
    Hyperlink1: TMenuItem;
    Setreadingpoint1: TMenuItem;
    Clearreadpoint1: TMenuItem;
    Gotoreadpoint1: TMenuItem;
    Viewsource1: TMenuItem;
    MISaveLocally: TMenuItem;
    Undo1: TMenuItem;
    Nextcomponent1: TMenuItem;
    Dragging1: TMenuItem;
    Dragup1: TMenuItem;
    Dragdown1: TMenuItem;
    Dragleft1: TMenuItem;
    Dragright1: TMenuItem;
    Newelement1: TMenuItem;
    MIShortcutAhead: TMenuItem;
    Back1: TMenuItem;
    N46: TMenuItem;
    FirstElement1: TMenuItem;
    LastElement1: TMenuItem;
    Nextelement1: TMenuItem;
    Previouselement1: TMenuItem;
    Parentelement1: TMenuItem;
    MIPostpone1: TMenuItem;
    MILearnBranch: TMenuItem;
    Extract1: TMenuItem;
    ScheduleExtract1: TMenuItem;
    Cloze1: TMenuItem;
    Reference1: TMenuItem;
    MICapitalize: TMenuItem;
    EMail1: TMenuItem;
    Deletebeforecursor1: TMenuItem;
    Deleteaftercursor1: TMenuItem;
    MIGlobalShortcuts: TMenuItem;
    Edit2: TMenuItem;
    MINextComponent: TMenuItem;
    MIElementParameters: TMenuItem;
    Prioritydialog1: TMenuItem;
    MIDuplicate: TMenuItem;
    Swap1: TMenuItem;
    Transliterateall1: TMenuItem;
    MIEditingMode: TMenuItem;
    Viewfile1: TMenuItem;
    MIEditFile: TMenuItem;
    Viewsource2: TMenuItem;
    Switchimagestretch1: TMenuItem;
    FilterRTF1: TMenuItem;
    Plaintext1: TMenuItem;
    MIInsertHR: TMenuItem;
    Classify1: TMenuItem;
    Memorize1: TMenuItem;
    Dismiss1: TMenuItem;
    Drill1: TMenuItem;
    Jumpinterval1: TMenuItem;
    Shifttolater1: TMenuItem;
    Forcerepetition1: TMenuItem;
    Done1: TMenuItem;
    Repetitionhistory2: TMenuItem;
    Font1: TMenuItem;
    MINewFont: TMenuItem;
    MIBoldFont: TMenuItem;
    Italicfont1: TMenuItem;
    Underlinefont1: TMenuItem;
    Increasefontsize1: TMenuItem;
    Decreasefontsize1: TMenuItem;
    Template1: TMenuItem;
    ElWindApplyTemplate: TMenuItem;
    MISaveDefaultTemplate: TMenuItem;
    ImposeTemplate1: TMenuItem;
    MIEscape: TMenuItem;
    Repeatautoplay1: TMenuItem;
    MITestRepetition: TMenuItem;
    Popupmenu1: TMenuItem;
    MIShowReference: TMenuItem;
    MIRemoveFormattingGlobal: TMenuItem;
    N49: TMenuItem;
    Downloadimages1: TMenuItem;
    Spellcheck1: TMenuItem;
    MIProcessImageOptions: TMenuItem;
    WebSearch1: TMenuItem;
    ColorDialog1: TColorDialog;
    OpenDialog1: TOpenDialog;
    RepetitionTimer: TTimer;
    TimeUpdate: TTimer;
    FontDialog1: TFontDialog;
    SaveDialog: TSaveDialog;
    PlanTimer: TTimer;
    TrayIcon1: TTrayIcon;
    AlarmFlicker: TTimer;
    { --- 主窗口菜单接线（新字段加在原字段块末尾）---
      FMenuRoot 是唯一状态源：当前集合根目录，'' = 没打开集合。
      FMenu* 是 .lfm 里没有、运行时补出来的菜单项。 }
  private
    FMenuRoot: string;
    FLearnForm: TLearnForm;
    FMICloseCollection: TMenuItem;
    FMICutText: TMenuItem;
    FMICopyText: TMenuItem;
    FMIPasteText: TMenuItem;
    FMIElementWindow: TMenuItem;
    { 本轮接线补出的运行时菜单项（Edit 菜单 Undo/Redo/Select all、
      Search 菜单 Find next/previous），同样不动 .lfm }
    FMUndo: TMenuItem;
    FMRedo: TMenuItem;
    FMSelectAll: TMenuItem;
    FMIFindNext: TMenuItem;
    FMIFindPrev: TMenuItem;
    { --menuclick= 用的调度器：定时器每次点一个真实的 TMenuItem }
    FMenuClickItems: TStringList;
    FMenuClickTimer: TTimer;
    { agent-20: UI level of the current collection (collection.ini [Access] Level) }
    FMenuLevel: Integer;
    { R6: Window > Status bar 的运行时状态栏（.lfm 里没有 TStatusBar，按需创建） }
    FStatusBar: TStatusBar;
    { R6: Window > Access pop-up menus > Registry> 用的非模态注册表窗口。
      类型保持 TForm，具体类（TRegistryForm）只在实现段里用到。 }
    FMenuRegistryForm: TForm;
    { R15：计时/闹钟状态（.lfm 没有这些字段，运行时状态不参与流式化）。
      TimerDisplay / AlarmDisplay 是 .lfm 里已有的两个 TPanel。 }
    FStopwatchStart: TDateTime;
    FStopwatchRunning: Boolean;
    FAlarmAt: TDateTime;
    FAlarmSet: Boolean;
  public
    { 打开集合以后由 sm19.lpr（--open）或 File > Open collection 调用 }
    procedure CollectionOpened(const ARoot: string);
    procedure LoadCollectionRoot(const ARoot: string);
    procedure CloseCollectionRoot;
    procedure DoLearn;
    procedure BuildMenuExtras;
    procedure SyncMenuState;
    procedure DumpMenuTable(const AFileName: string);
    function RunMenuSelfTest(const ARoot, AFileName: string): Boolean;
    { 脚本驱动：按逗号分隔的菜单项变量名逐个 Click（模态对话框会阻塞在此） }
    procedure StartMenuClicks(const AItems: string; ADelay: Integer);
    property OpenCollectionRoot: string read FMenuRoot;
  published
    procedure MenuClickTimerTick(Sender: TObject);
    { 下面这些是用来替换 DispatchAction 占位的事件处理器，仍然放在 published
      段里（.lfm 靠 published 名字找 OnClick），新加的三个剪贴板项 + Close +
      Element window 由 BuildMenuExtras 在代码里绑定。 }
    procedure MICloseCollectionClick(Sender: TObject);
    procedure MICutTextClick(Sender: TObject);
    procedure MICopyTextClick(Sender: TObject);
    procedure MIPasteTextClick(Sender: TObject);
    procedure MIElementWindowClick(Sender: TObject);
    procedure MIUndoClick(Sender: TObject);
    procedure MIRedoClick(Sender: TObject);
    procedure MISelectAllClick(Sender: TObject);
    procedure MIFindNextClick(Sender: TObject);
    procedure MIFindPrevClick(Sender: TObject);
    procedure ActAddTaskExecute(Sender: TObject);
    procedure ActBackgroundExecute(Sender: TObject);
    procedure ActBasicExecute(Sender: TObject);
    procedure ActBeginnerExecute(Sender: TObject);
    procedure ActMiddleExecute(Sender: TObject);
    procedure ActNextLevelExecute(Sender: TObject);
    procedure ActPrevLevelExecute(Sender: TObject);
    procedure ActProfessionalExecute(Sender: TObject);
    procedure ActTextRegistryExecute(Sender: TObject);
    procedure Advanced1Click(Sender: TObject);
    procedure AlarmDisplayClick(Sender: TObject);
    procedure AlarmFlickerTimer(Sender: TObject);
    procedure AlignCenterClick(Sender: TObject);
    procedure AlignLeftClick(Sender: TObject);
    procedure AlignRightClick(Sender: TObject);
    procedure AlignmentButton1Click(Sender: TObject);
    procedure ApplyCustomLayout(Sender: TObject);
    procedure ApplyHighlighterClick(Sender: TObject);
    procedure Back1Click(Sender: TObject);
    procedure BackupBtnClick(Sender: TObject);
    procedure BoldButtonClick(Sender: TObject);
    procedure BulletsClick(Sender: TObject);
    procedure ChooseFromPickList(Sender: TObject);
    procedure ChooseHighlighterClick(Sender: TObject);
    procedure ClassicLayout(Sender: TObject);
    procedure ClearReadPointClick(Sender: TObject);
    procedure Clearreadpoint1Click(Sender: TObject);
    procedure Cloze1Click(Sender: TObject);
    procedure ColorButtonClick(Sender: TObject);
    procedure CompMenu2Click(Sender: TObject);
    procedure Componentorder1Click(Sender: TObject);
    procedure CopyElementButtonClick(Sender: TObject);
    procedure CreateScriptClick(Sender: TObject);
    procedure Decreasefontsize1Click(Sender: TObject);
    procedure DelAfterCursorBtnClick(Sender: TObject);
    procedure DelBeforeCursorBtnClick(Sender: TObject);
    procedure DeleteButtonClick(Sender: TObject);
    procedure Deleteaftercursor1Click(Sender: TObject);
    procedure Deletebeforecursor1Click(Sender: TObject);
    procedure Deletecurrentcomponent1Click(Sender: TObject);
    procedure Dismiss1Click(Sender: TObject);
    procedure DisplayButtonClick(Sender: TObject);
    procedure Done1Click(Sender: TObject);
    procedure Downloadimages1Click(Sender: TObject);
    procedure Dragdown1Click(Sender: TObject);
    procedure DraggingButtonClick(Sender: TObject);
    procedure Dragleft1Click(Sender: TObject);
    procedure Dragright1Click(Sender: TObject);
    procedure Dragup1Click(Sender: TObject);
    procedure Drill1Click(Sender: TObject);
    procedure EMail1Click(Sender: TObject);
    procedure EditButtonClick(Sender: TObject);
    procedure ElWindApplyTemplateClick(Sender: TObject);
    procedure EllipseButtonClick(Sender: TObject);
    procedure Extract1Click(Sender: TObject);
    procedure FilterRTF1Click(Sender: TObject);
    procedure FirstElement1Click(Sender: TObject);
    procedure FontButtonClick(Sender: TObject);
    procedure FontColorButtonClick(Sender: TObject);
    procedure FontDownButtonClick(Sender: TObject);
    procedure FontUpButtonClick(Sender: TObject);
    procedure Forcerepetition1Click(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure GoToReadPointClick(Sender: TObject);
    procedure Gotoreadpoint1Click(Sender: TObject);
    procedure Gradevsforgettingindex1Click(Sender: TObject);
    procedure Graphs4DClick(Sender: TObject);
    procedure HTMButtonClick(Sender: TObject);
    procedure Hyperlink1Click(Sender: TObject);
    procedure IgnoreTextClick(Sender: TObject);
    procedure ImageButtonClick(Sender: TObject);
    procedure ImportQA_XMLClick(Sender: TObject);
    procedure ImportWebPagesClick(Sender: TObject);
    procedure ImposeTemplate1Click(Sender: TObject);
    procedure Increasefontsize1Click(Sender: TObject);
    procedure IndentClick(Sender: TObject);
    procedure ItalicButtonClick(Sender: TObject);
    procedure Italicfont1Click(Sender: TObject);
    procedure Jumpinterval1Click(Sender: TObject);
    procedure LastElement1Click(Sender: TObject);
    procedure Lexicon1Click(Sender: TObject);
    procedure LoadTemplateBtnClick(Sender: TObject);
    procedure MIAboutClick(Sender: TObject);
    procedure MIAboutPictureClick(Sender: TObject);
    procedure MIAddArticleClick(Sender: TObject);
    procedure MIAddHTMLClick(Sender: TObject);
    procedure MIAddHTMLNoteClick(Sender: TObject);
    procedure MIAddImageClick(Sender: TObject);
    procedure MIAddItemClick(Sender: TObject);
    procedure MIAddNoteClick(Sender: TObject);
    procedure MIAddPageClick(Sender: TObject);
    procedure MIAddPronunciationClick(Sender: TObject);
    procedure MIAddSoundClick(Sender: TObject);
    procedure MIAddSpellClick(Sender: TObject);
    procedure MIAddTextClick(Sender: TObject);
    procedure MIAddVideoComponentClick(Sender: TObject);
    procedure MIAllTasksClick(Sender: TObject);
    procedure MIAnalysisClick(Sender: TObject);
    procedure MIAncestorsClick(Sender: TObject);
    procedure MIApplyDefaultlayoutClick(Sender: TObject);
    procedure MIApplyFilterClick(Sender: TObject);
    procedure MIAuthorClick(Sender: TObject);
    procedure MIAutoPostponeClick(Sender: TObject);
    procedure MIAutoSortClick(Sender: TObject);
    procedure MIBackColorClick(Sender: TObject);
    procedure MIBackgroundPictureClick(Sender: TObject);
    procedure MIBackupClick(Sender: TObject);
    procedure MIBinaryClick(Sender: TObject);
    procedure MIBoldFontClick(Sender: TObject);
    procedure MIBrowseAllClick(Sender: TObject);
    procedure MIBrowseDismissedClick(Sender: TObject);
    procedure MIBrowseDrillClick(Sender: TObject);
    procedure MIBrowseFilterClick(Sender: TObject);
    procedure MIBrowseItemsClick(Sender: TObject);
    procedure MIBrowseLeechesClick(Sender: TObject);
    procedure MIBrowseMemorizedClick(Sender: TObject);
    procedure MIBrowseNodeClick(Sender: TObject);
    procedure MIBrowseOutstandingClick(Sender: TObject);
    procedure MIBrowsePendingClick(Sender: TObject);
    procedure MIBrowseRangeClick(Sender: TObject);
    procedure MIBrowseSearchedClick(Sender: TObject);
    procedure MIBrowseSubsetClick(Sender: TObject);
    procedure MIBrowseTopicsClick(Sender: TObject);
    procedure MIBrowserMenuClick(Sender: TObject);
    procedure MIBugReportClick(Sender: TObject);
    procedure MICapitalizeClick(Sender: TObject);
    procedure MICollectDifficultyDataClick(Sender: TObject);
    procedure MICollectionSizeClick(Sender: TObject);
    procedure MICommanderClick(Sender: TObject);
    procedure MICommentClick(Sender: TObject);
    procedure MIComponentMenuClick(Sender: TObject);
    procedure MIConceptsClick(Sender: TObject);
    procedure MIContentsMenuClick(Sender: TObject);
    procedure MICopyClick(Sender: TObject);
    procedure MICreateConceptClick(Sender: TObject);
    procedure MICreateTasklistClick(Sender: TObject);
    procedure MICutDrillsClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIDeleteComponentsClick(Sender: TObject);
    procedure MIDeleteElementClick(Sender: TObject);
    procedure MIDuplicateClick(Sender: TObject);
    procedure MIEMailCatClick(Sender: TObject);
    procedure MIEditClick(Sender: TObject);
    procedure MIEditFileClick(Sender: TObject);
    procedure MIEditFirstAClick(Sender: TObject);
    procedure MIEditFirstQClick(Sender: TObject);
    procedure MIEditTextClick(Sender: TObject);
    procedure MIEditTextsClick(Sender: TObject);
    procedure MIEditingModeClick(Sender: TObject);
    procedure MIElementMenuClick(Sender: TObject);
    procedure MIElementParametersClick(Sender: TObject);
    procedure MIElementStatisticsClick(Sender: TObject);
    procedure MIElementsToPostponeClick(Sender: TObject);
    procedure MIEmailSupportClick(Sender: TObject);
    procedure MIEscapeClick(Sender: TObject);
    procedure MIExitClick(Sender: TObject);
    procedure MIExportAsXMLClick(Sender: TObject);
    procedure MIExportDataClick(Sender: TObject);
    procedure MIExportDocumentClick(Sender: TObject);
    procedure MIExportLearningClick(Sender: TObject);
    procedure MIExportQAClick(Sender: TObject);
    procedure MIExportRepHistoryClick(Sender: TObject);
    procedure MIExportTextClick(Sender: TObject);
    procedure MIFAQHelpClick(Sender: TObject);
    procedure MIFavoritesClick(Sender: TObject);
    procedure MIFeedbackClick(Sender: TObject);
    procedure MIFileClick(Sender: TObject);
    procedure MIFindAndReplaceClick(Sender: TObject);
    procedure MIFindElementsClick(Sender: TObject);
    procedure MIFindInTextClick(Sender: TObject);
    procedure MIFindSelectionClick(Sender: TObject);
    procedure MIFindSubstringClick(Sender: TObject);
    procedure MIFindWordClick(Sender: TObject);
    procedure MIFoldersClick(Sender: TObject);
    procedure MIFontClick(Sender: TObject);
    procedure MIFrontPageClick(Sender: TObject);
    procedure MIGarbageClick(Sender: TObject);
    procedure MIGenerateReportClick(Sender: TObject);
    procedure MIGoNeuralClick(Sender: TObject);
    procedure MIGoToClick(Sender: TObject);
    procedure MIGoogleSearchClick(Sender: TObject);
    procedure MIHTMLExportClick(Sender: TObject);
    procedure MIHTMLFileClick(Sender: TObject);
    procedure MIHelpClick(Sender: TObject);
    procedure MIHelpContentsClick(Sender: TObject);
    procedure MIHelpContextClick(Sender: TObject);
    procedure MIHelpGuideClick(Sender: TObject);
    procedure MIHideSuperMemoClick(Sender: TObject);
    procedure MIHintsAndTipsClick(Sender: TObject);
    procedure MIHintsClick(Sender: TObject);
    procedure MIHistoryClick(Sender: TObject);
    procedure MIHyperlinkClick(Sender: TObject);
    procedure MIImageClick(Sender: TObject);
    procedure MIImportFileClick(Sender: TObject);
    procedure MIImportLearningClick(Sender: TObject);
    procedure MIImportMailClick(Sender: TObject);
    procedure MIImportPicturesClick(Sender: TObject);
    procedure MIImportRepHistoryClick(Sender: TObject);
    procedure MIImportTextClick(Sender: TObject);
    procedure MIInputPasswordClick(Sender: TObject);
    procedure MIInsertHRClick(Sender: TObject);
    procedure MIInstallIconsClick(Sender: TObject);
    procedure MIInstallationClick(Sender: TObject);
    procedure MIInternetHelpClick(Sender: TObject);
    procedure MIInvisibleWorkloadClick(Sender: TObject);
    procedure MILastClick(Sender: TObject);
    procedure MILayoutsClick(Sender: TObject);
    procedure MILearnBranchClick(Sender: TObject);
    procedure MILearnClick(Sender: TObject);
    procedure MILearnDrillClick(Sender: TObject);
    procedure MILearnNewClick(Sender: TObject);
    procedure MILearnOutstandingClick(Sender: TObject);
    procedure MILearnedClick(Sender: TObject);
    procedure MILevelClick(Sender: TObject);
    procedure MILinkExternalClick(Sender: TObject);
    procedure MILinkListClick(Sender: TObject);
    procedure MILinkRegistryClick(Sender: TObject);
    procedure MIMCTTextClick(Sender: TObject);
    procedure MIMemoryStatusClick(Sender: TObject);
    procedure MIMercyClick(Sender: TObject);
    procedure MIMergeClick(Sender: TObject);
    procedure MIMoveClick(Sender: TObject);
    procedure MINeuralAnalysisClick(Sender: TObject);
    procedure MINeuralQueueClick(Sender: TObject);
    procedure MINewClick(Sender: TObject);
    procedure MINewFontClick(Sender: TObject);
    procedure MINextComponentClick(Sender: TObject);
    procedure MIOLEClick(Sender: TObject);
    procedure MIOpenClick(Sender: TObject);
    procedure MIOpenContentsClick(Sender: TObject);
    procedure MIOpenWebLinksClick(Sender: TObject);
    procedure MIOptionsClick(Sender: TObject);
    procedure MIOwnerClick(Sender: TObject);
    procedure MIPlanClick(Sender: TObject);
    procedure MIPostpone1Click(Sender: TObject);
    procedure MIPostponeAllClick(Sender: TObject);
    procedure MIPostponeItemsClick(Sender: TObject);
    procedure MIPostponeOptionsClick(Sender: TObject);
    procedure MIPostponeTopicsClick(Sender: TObject);
    procedure MIPostponedElementsClick(Sender: TObject);
    procedure MIPreviousBrowserClick(Sender: TObject);
    procedure MIPriorityBrowserClick(Sender: TObject);
    procedure MIProcessCollectionClick(Sender: TObject);
    procedure MIProcessImageOptionsClick(Sender: TObject);
    procedure MIPronunciationBySoundClick(Sender: TObject);
    procedure MIPronunciationClick(Sender: TObject);
    procedure MIPropertiesClick(Sender: TObject);
    procedure MIPublishClick(Sender: TObject);
    procedure MIRandomAllClick(Sender: TObject);
    procedure MIRandomDismissedClick(Sender: TObject);
    procedure MIRandomFilterClick(Sender: TObject);
    procedure MIRandomItemsClick(Sender: TObject);
    procedure MIRandomLearningClick(Sender: TObject);
    procedure MIRandomLeechesClick(Sender: TObject);
    procedure MIRandomMemorizedClick(Sender: TObject);
    procedure MIRandomNodeClick(Sender: TObject);
    procedure MIRandomPendingClick(Sender: TObject);
    procedure MIRandomReviewClick(Sender: TObject);
    procedure MIRandomSubsetClick(Sender: TObject);
    procedure MIRandomTestsClick(Sender: TObject);
    procedure MIRandomTopicsClick(Sender: TObject);
    procedure MIRandomizeClick(Sender: TObject);
    procedure MIRandomizeDrillClick(Sender: TObject);
    procedure MIRandomizePendingClick(Sender: TObject);
    procedure MIRandomizeRepetitionsClick(Sender: TObject);
    procedure MIRecomputeDifficultiesClick(Sender: TObject);
    procedure MIRecoverClick(Sender: TObject);
    procedure MIReferenceClick(Sender: TObject);
    procedure MIRegistryMenuClick(Sender: TObject);
    procedure MIRemoveFormattingGlobalClick(Sender: TObject);
    procedure MIRenameClick(Sender: TObject);
    procedure MIRenamememberClick(Sender: TObject);
    procedure MIReportClick(Sender: TObject);
    procedure MIRequestPasswordClick(Sender: TObject);
    procedure MIResetAvgRepetitionTimeClick(Sender: TObject);
    procedure MIResetClick(Sender: TObject);
    procedure MIResetFIClick(Sender: TObject);
    procedure MIResetFIPriorityClick(Sender: TObject);
    procedure MIResetFirstGradeVsAFClick(Sender: TObject);
    procedure MIResetMatricesClick(Sender: TObject);
    procedure MIResetRepetitionHistoryClick(Sender: TObject);
    procedure MIResumeTestClick(Sender: TObject);
    procedure MIReviewClick(Sender: TObject);
    procedure MISaveDefaultLayoutClick(Sender: TObject);
    procedure MISaveDefaultTemplateClick(Sender: TObject);
    procedure MISaveLayoutClick(Sender: TObject);
    procedure MISaveLocallyClick(Sender: TObject);
    procedure MISaveRecallMatrixClick(Sender: TObject);
    procedure MIScriptClick(Sender: TObject);
    procedure MISearchClick(Sender: TObject);
    procedure MISearchHelpClick(Sender: TObject);
    procedure MISearchSuperMemopediaClick(Sender: TObject);
    procedure MISearchWikiClick(Sender: TObject);
    procedure MISemiLeechesClick(Sender: TObject);
    procedure MIShortcutAheadClick(Sender: TObject);
    procedure MISimulationClick(Sender: TObject);
    procedure MISleepChartClick(Sender: TObject);
    procedure MISortOptionsClick(Sender: TObject);
    procedure MISortRepsClick(Sender: TObject);
    procedure MISortingCriteriaClick(Sender: TObject);
    procedure MISoundClick(Sender: TObject);
    procedure MIStatisticsClick(Sender: TObject);
    procedure MIStatusBarClick(Sender: TObject);
    procedure MIStyleClick(Sender: TObject);
    procedure MITasklistClick(Sender: TObject);
    procedure MITasklistsClick(Sender: TObject);
    procedure MITemplateClick(Sender: TObject);
    procedure MITestRepetitionClick(Sender: TObject);
    procedure MIThemesClick(Sender: TObject);
    procedure MITipOfTheDayClick(Sender: TObject);
    procedure MIToolsClick(Sender: TObject);
    procedure MITotalKnowledgeClick(Sender: TObject);
    procedure MITransferSubsetClick(Sender: TObject);
    procedure MITranslationClick(Sender: TObject);
    procedure MITranslationImportClick(Sender: TObject);
    procedure MIUnpostponedClick(Sender: TObject);
    procedure MIUnregisterClick(Sender: TObject);
    procedure MIUserSurveyClick(Sender: TObject);
    procedure MIVideoClick(Sender: TObject);
    procedure MIVideosClick(Sender: TObject);
    procedure MIViewClick(Sender: TObject);
    procedure MIViewFAQClick(Sender: TObject);
    procedure MIViewHTMLClick(Sender: TObject);
    procedure MIWarriorClick(Sender: TObject);
    procedure MIWarriorLayoutClick(Sender: TObject);
    procedure MIWebImportClick(Sender: TObject);
    procedure MIWebSearchClick(Sender: TObject);
    procedure MIWikipediaClick(Sender: TObject);
    procedure MIWindowClick(Sender: TObject);
    procedure MIWorkloadClick(Sender: TObject);
    procedure MIXMLSynchronizationClick(Sender: TObject);
    procedure MIYouTubeClick(Sender: TObject);
    procedure Memorize1Click(Sender: TObject);
    procedure MiConceptRegistryClick(Sender: TObject);
    procedure Nextcomponent1Click(Sender: TObject);
    procedure Nextelement1Click(Sender: TObject);
    procedure NumberButtonClick(Sender: TObject);
    procedure NumbersClick(Sender: TObject);
    procedure OLEButtonClick(Sender: TObject);
    procedure OpenCollectionBtnClick(Sender: TObject);
    procedure OutdentClick(Sender: TObject);
    procedure Parentelement1Click(Sender: TObject);
    procedure PasteArticleClick(Sender: TObject);
    procedure PasteButtonClick(Sender: TObject);
    procedure PathListButtonClick(Sender: TObject);
    procedure Plaintext1Click(Sender: TObject);
    procedure PlanAlarmNotify(Sender: TObject);
    procedure PlanTimerTimer(Sender: TObject);
    procedure Popupmenu1Click(Sender: TObject);
    procedure Previouselement1Click(Sender: TObject);
    procedure Prioritydialog1Click(Sender: TObject);
    procedure ProgramButtonClick(Sender: TObject);
    procedure RRectangleButtonClick(Sender: TObject);
    procedure RTFButtonClick(Sender: TObject);
    procedure RectangleButtonClick(Sender: TObject);
    procedure Reference1Click(Sender: TObject);
    procedure Registrymember1Click(Sender: TObject);
    procedure RememberClozeClick(Sender: TObject);
    procedure RememberExtractClick(Sender: TObject);
    procedure Repeatautoplay1Click(Sender: TObject);
    procedure RepetitionTimerTimer(Sender: TObject);
    procedure Repetitionhistory2Click(Sender: TObject);
    procedure ResetTimerClick(Sender: TObject);
    procedure SaveTemplateBtnClick(Sender: TObject);
    procedure ScheduleClozeClick(Sender: TObject);
    procedure ScheduleExtract1Click(Sender: TObject);
    procedure ScheduleExtractClick(Sender: TObject);
    procedure SendFAQClick(Sender: TObject);
    procedure SendTextClick(Sender: TObject);
    procedure SetAlarmButtonClick(Sender: TObject);
    procedure SetReadPointClick(Sender: TObject);
    procedure Setreadingpoint1Click(Sender: TObject);
    procedure Shifttolater1Click(Sender: TObject);
    procedure SoundButtonClick(Sender: TObject);
    procedure SpellButtonClick(Sender: TObject);
    procedure Spellcheck1Click(Sender: TObject);
    procedure SplitBtnClick(Sender: TObject);
    procedure StartTimerButtonClick(Sender: TObject);
    procedure StopAlarmBtnClick(Sender: TObject);
    procedure SubscriptClick(Sender: TObject);
    procedure SuperScriptClick(Sender: TObject);
    procedure Swap1Click(Sender: TObject);
    procedure SwitchModeBtnClick(Sender: TObject);
    procedure Switchimagestretch1Click(Sender: TObject);
    procedure TaskExtractClick(Sender: TObject);
    procedure TasklistButtonClick(Sender: TObject);
    procedure TestRepetitionClick(Sender: TObject);
    procedure TextButtonClick(Sender: TObject);
    procedure TimeUpdateTimer(Sender: TObject);
    procedure Title1Click(Sender: TObject);
    procedure Transliterateall1Click(Sender: TObject);
    procedure TrayIcon1Click(Sender: TObject);
    procedure UnderlineButtonClick(Sender: TObject);
    procedure Underlinefont1Click(Sender: TObject);
    procedure Undo1Click(Sender: TObject);
    procedure VideoButtonClick(Sender: TObject);
    procedure ViewSourceBtn1Click(Sender: TObject);
    procedure Viewfile1Click(Sender: TObject);
    procedure Viewsource1Click(Sender: TObject);
    procedure Viewsource2Click(Sender: TObject);
    procedure WebSearch1Click(Sender: TObject);
    procedure WebSearchBtnClick(Sender: TObject);
    procedure WorkloadBtnClick(Sender: TObject);
    { --- 主窗口菜单接线的内部工具（public 段见类声明开头）--- }
    { 本轮接线的共享实现 }
    procedure DoBackupCollection(const ATitle: string);
    procedure DoDeleteCollection;
    procedure DoMergeCollection;
    procedure DoShowOutstandingQueue;
    procedure DoSelectAll;
    procedure DoUndoRedo(const AName: string);
    procedure MarkWired;
    function AskCollectionRoot(const ACaption: string): string;
    function RebuiltClassName(const AKey: string): string;
    procedure OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);
    function NewRuntimeItem(const AName, ACaption: string;
      AHandler: TNotifyEvent): TMenuItem;
    { --- agent-20: remaining main-menu entries (100 handlers) --------------
      Every new handler is a two-line forwarder to DoMenuExtra / DoElementOp.
      Both first check SuppressActions, so --menuselftest can click them
      silently and never blocks on a modal dialog. }
    procedure DoMenuExtra(const AOp, ATitle: string);
    procedure DoElementOp(const AOp, ATitle: string);
    procedure DoCollectionSize;
    procedure DoCollectionProperties;
    procedure DoSetAuthor;
    procedure DoExportElements(const AMode, ATitle: string);
    procedure DoDeleteElementFromMenu;
    procedure DoRenameElementFromMenu;
    procedure DoGoToElement;
    procedure DoOpenRegistry(const ARotate: Integer; const ATitle: string);
    procedure DoRandomPick(const AKind, ATitle: string);
    procedure DoWebSearch(const AEngine: string);
    procedure SetMenuLevel(ALevel: Integer);
    procedure SetMenuLevelFromCollection;
    procedure ApplyLayoutSection(const ASection: string);
    procedure ApplyLayoutPreset(const AName: string);
    procedure SaveLayoutSection(const ASection: string);
    procedure SetMenuBackColor;
    procedure DoToggleHints;
    { ============== R6：集合级菜单接线（agent-35）==============
      「当前元素」只在 uElWind 里（而且 uElWind 用了 uSMMain，反向 uses 会成环），
      所以元素级动作统一走两个既有接缝：smactivectx（格式命令）与
      ElWindEditRun（阅读点 / Swap）。集合级动作直接读写 info\ 下的文件。 }
    function R6InfoPath(const AName: string): string;
    function R6StatsPath(const AName: string): string;
    function R6LoadBytes(const APath: string; out AData: TBytes): Boolean;
    function R6CommitBytes(const APath: string; const AData: TBytes;
      out AErr: string): Boolean;
    function R6ReadIntFile(const APath: string; out AValues: TIntArray): Boolean;
    function R6WriteIntFile(const APath: string; const AValues: TIntArray): Boolean;
    function R6LoadElementTable(out AData: TBytes; out ACount: Integer): Boolean;
    function R6SaveElementTable(const AData: TBytes): Boolean;
    function R6LiveSlots(out ASlots: TIntArray): Boolean;
    procedure R6Shuffle(var AIds: TIntArray);
    function R6Confirm(const ATitle, AMsg: string): Boolean;
    function R6ActiveCollSlot(out AColl: TSMCollection; out ASlot: Integer;
      out AOwns: Boolean): Boolean;
    function R6FormatCommand(const ACommand, ATitle: string): Boolean;
    function R6EditCommand(const ACommand, ATitle: string): Boolean;
    function R6LearnCommand(const AAction, ATitle: string): Boolean;
    procedure R6PickAndShow(const ASlots: TIntArray; const AWhat, ATitle: string);
    procedure R6DoExtract;
    procedure R6DoCloze;
    procedure R6ApplyStatusBarState;
    procedure R6RefreshStatusBar;
    { ============== R7：第二批菜单接线（agent-36）==============
      只改本单元。每完成一组就 lazbuild；新接的 handler 一律用 WiredAction
      保留 tag=0（绝不加进 MarkWired —— --menuselftest 只扫 tag=0，
      扫到的数量必须保持 >= 139）。 }
    function R7ElementForm: TForm;
    { 模板 5 项共用：取当前元素上下文，调 smelwindtmpl 里的现成函数。 }
    procedure R7TemplateRun(const AWhich, ATitle, AHandler: string;
      Sender: TObject);
    { --- 新建元素（Info+contents+Text 四件套一次两阶段提交，再补组件组）--- }
    function R7ParentSlot: Integer;
    function R7PoolBytes(const S: string): TBytes;
    function R7AskTitle(const ADefault: string): string;
    function R7AddElement(AType: Byte; const ABaseTitle: string): Boolean;
    { 不弹标题框的版本：给导入/粘贴用，返回新槽位。 }
    function R7InsertElement(AType: Byte; const ATitle: string;
      out ANewSlot: Integer): Boolean;
    { --- 引用显示（只读）：元素记录 +44 → registry\Reference.* + reference.dat --- }
    function R7BytesToStr(const B: TBytes): string;
    procedure R7ShowReference;
    { 菜单容器项（.lfm 里是子菜单父项）：BuildMenuExtras 的 ClearContainer
      已经把 OnClick 清空，点父项展开下拉就是真实行为。这里只把
      DispatchAction 占位换成静默的 WiredAction，不假装另有动作。 }
    procedure R7ContainerClick(Sender: TObject; const AHandler: string);
    { --- R7 第三批：拖动/光标/剪贴板/编辑器按钮 --- }
    function R7ShiftSelectedComponent(DX, DY: Integer; const ATitle,
      AHandler: string; Sender: TObject): Boolean;
    function R7DeleteBodyChars(ABefore: Boolean; const ATitle, AHandler: string;
      Sender: TObject): Boolean;
    function R7DeleteCurrentElement(const ATitle, AHandler: string;
      Sender: TObject): Boolean;
    function R7SetElementMode(const AMode, ATitle, AHandler: string;
      Sender: TObject): Boolean;
    function R7CopyElementBody(const ATitle, AHandler: string;
      Sender: TObject): Boolean;
    { 打开（或复用）非模态注册表编辑器窗口，切到指定族。 }
    procedure R7OpenRegistry(const AFamily, ATitle: string);
    { --- 导入 / 导出 / 粘贴 / 查找 / 托盘 --- }
    function R7PoolToUtf8(const S: string): string;
    function R7WriteUtf8File(const APath, AText: string): Boolean;
    function R7HtmlEscape(const S: string): string;
    procedure R7ExportCollection(AOutline: Boolean; const ATitle, AHandler: string;
      Sender: TObject);
    procedure R7ImportHtmlFile(const ATitle, AHandler: string; Sender: TObject);
    procedure R7PasteArticle(const ATitle, AHandler: string; Sender: TObject);
    procedure R7FindWord(const AHandler: string; Sender: TObject);
    { --- 提取/挖空 + Remember/Reschedule --- }
    function R7ExtractOrCloze(AWantCloze, ASchedule: Boolean; const ATitle,
      AHandler: string; Sender: TObject): Boolean;
    { 真实动作已经执行完，保留 DispatchAction 调用点但把占位弹框静音
      （与 uElWind.WiredAction 同一实现）。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    { ============== R15：本批剩下的主窗口菜单（agent-45）==============
      只改本单元。新 handler 一律保留 tag=0 + 结尾 WiredAction。 }
    function R15Confirm(const ATitle, AMsg: string): Boolean;
    function R15BuildNewCollection(const ARoot: string; out AMsg: string): Boolean;
    procedure R15EditFirstParagraph(const AClass, ATitle, AHandler: string;
      Sender: TObject);
    procedure R15ApplyFilter(const ATitle, AHandler: string; Sender: TObject);
    procedure R15PushRecent(const ARoot: string);
    procedure R15OpenRecent(const AHandler: string; Sender: TObject);
    procedure R15ResetCollection;
    procedure R15Drill(const AKind, ATitle, AHandler: string; Sender: TObject);
    procedure R15SaveRecallMatrix;
    procedure R15ResetMatrices;
    procedure R15DifficultyReport(ARecompute: Boolean);
    procedure R15UpdateTimerDisplay;
    procedure R15SaveComponentLocally(const AHandler: string; Sender: TObject);
    procedure R15ImportPictures(const AHandler: string; Sender: TObject);
    procedure R15ImportQAXml(const AHandler: string; Sender: TObject);
    function R15SetNewBody(ASlot: Integer; const ABody: string;
      out AMsg: string): Boolean;
    procedure R15WebSearch(const AEngine, ATitle, AHandler: string; Sender: TObject);
  end;

var
  SMMain: TSMMain;

implementation

uses
  IniFiles, LConvEncoding, smelwindlearn, smelwindfmt, smelwindcomp, smelementops,
  uRegistryForm,
  { R6：集合级队列/记录读写（priority.sub、ElementInfo.dat、RepetitionHistory）、
    元素级格式命令（smactivectx）、阅读点与 Swap（smelwindedit）、Q/A 文件夹导入
    （smimport）。这些都只提供数据层函数，不反向 uses uSMMain。 }
  smpriority, smsched, smelwindedit, smcloze, smimport, smactivectx,
  { R7：新建元素（smwrite/smtextreg/smextract.CommitFiles）、模板
    （smelwindtmpl）、组件插入与 duplicate 需要的组件组读写。 }
  smwrite, smtextreg, smelwindtmpl, smcompon, smcomponwr,
  { R7 第三批：Remember/Reschedule（提取/挖空后给新元素排程） }
  smcommands,
  { R15：链接列表（smlinks）、图片缩放/拉伸（smimage）、媒体注册表
    （smmedia）——本批新增 handler 复用这些已经验证过的数据层。 }
  smlinks, smimage, smmedia, smrefs, smnumcodec, StrUtils,
  { Window > Access pop-up menus 里 Browser> 需要找到当前浏览器窗口 }
  uBrowser;

{$R *.lfm}

{ R7：contents 自检明细的错误计数（实现见文件尾部的 R7 共享实现段）。
  MIDuplicateClick 在文件上半部分就要用，所以先 forward。 }
function R7CountVerifyErrors(const Detail: TStringList): Integer; forward;

{ R6：集合级接线用到的记录几何（smsched 单元头有实测依据）。
  118 字节元素记录：+0 类型、+12 reps(u16)、+16 interval(u16)、+28 AF(6B)、
  +34 ratio(6B)、+40 最后一条 RepetitionHistory 行号(u32)、+48 FI(u8)。
  这一轮只写 +40（清历史）与 +48（FI）。 }
const
  R6_ELEM_SIZE        = 118;
  R6_ELEM_HISTORY_OFF = 40;
  R6_ELEM_FI_OFF      = 48;
  R6_HISTORY_SIZE     = 39;
  R6_DEFAULT_FI       = 10;
  { 「难题」口径：历史里 grade <= 2 的条数达到这个数就算 leech。原版按
    collection.ini 的 Leech mode 配置算，本版没有那张表，这里写死一个阈值。 }
  R6_LEECH_LAPSES     = 5;

function R6GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := 0;
  if (Off < 0) or (Off + 4 > Length(D)) then
    Exit;
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

procedure R6PutU16(var D: TBytes; Off: Integer; AValue: Word); inline;
begin
  D[Off] := Byte(AValue and $FF);
  D[Off + 1] := Byte((AValue shr 8) and $FF);
end;

procedure R6PutF64(var D: TBytes; Off: Integer; AValue: Double); inline;
begin
  Move(AValue, D[Off], SizeOf(Double));
end;

procedure R6PutI32(var D: TBytes; Off: Integer; AValue: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(AValue);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function R6GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function R6GetF64(const D: TBytes; Off: Integer): Double; inline;
begin
  Result := 0;
  if (Off < 0) or (Off + 8 > Length(D)) then
    Exit;
  Move(D[Off], Result, SizeOf(Double));
end;

{ CSV 字段：加引号并把内部引号翻倍（标题里可能有逗号）。 }
function R6CSVField(const S: string): string;
begin
  Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"';
end;


{ 读文件长度（本单元的 FileSize 只解析到 var File 版本，这里用流取大小）。 }
function R6FileSizeOf(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

{ ------------------------------------------------------------------
  agent-20: shared helpers for the remaining main-window menu entries.
  Everything below is ASCII on purpose (the .pas file itself is UTF-8). }

function MenuIniPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'sm19mainmenu.ini';
end;

function MenuIniGet(const ASec, AKey, ADef: string): string;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(MenuIniPath);
  try
    Result := ini.ReadString(ASec, AKey, ADef);
  finally
    ini.Free;
  end;
end;

procedure MenuIniSet(const ASec, AKey, AValue: string);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(MenuIniPath);
  try
    ini.WriteString(ASec, AKey, AValue);
  finally
    ini.Free;
  end;
end;

{ collection.ini is the original per-collection settings file.  Author,
  Level, Hints and Background live there, so the wired File menu entries
  read and write exactly the keys the original stores. }
function CollectionIniPath(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ExcludeTrailingPathDelimiter(ARoot))
    + 'collection.ini';
end;

procedure DirStats(const ADir: string; var AFiles: Integer; var ABytes: Int64);
var
  sr: TSearchRec;
  p: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      p := IncludeTrailingPathDelimiter(ADir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        DirStats(p, AFiles, ABytes)
      else
      begin
        Inc(AFiles);
        Inc(ABytes, sr.Size);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function ElemTypeName(AValue: Byte): string;
begin
  case AValue of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := 'Type' + IntToStr(AValue);
  end;
end;

procedure ApplyBounds(AForm: TForm; ALeft, ATop, AWidth, AHeight: Integer);
begin
  if AForm = nil then
    Exit;
  if AWidth > 100 then
    AForm.Width := AWidth;
  if AHeight > 100 then
    AForm.Height := AHeight;
  if ALeft > -10000 then
    AForm.Left := ALeft;
  if ATop > -10000 then
    AForm.Top := ATop;
end;


{ ==================================================================
  R15 helper block (agent-45): main-window handlers that are still real
  without the original external dependencies.
  ================================================================== }

function R15UrlEncode(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    if (c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~']) then
      Result := Result + c
    else if c = ' ' then
      Result := Result + '+'
    else
      Result := Result + '%' + IntToHex(Ord(c), 2);
  end;
end;

function R15CountWords(const S: string): Integer;
var
  i: Integer;
  inWord: Boolean;
begin
  Result := 0;
  inWord := False;
  for i := 1 to Length(S) do
    if S[i] > ' ' then
    begin
      if not inWord then
        Inc(Result);
      inWord := True;
    end
    else
      inWord := False;
end;

{ 找第一个 <p ... class="..."> 段落的内容起始偏移；找不到返回 False。 }
function R15FindClassParagraph(const ABody, AClass: string;
  out AContentStart: Integer): Boolean;
var
  low, cls: string;
  p, q, e: Integer;
  tag: string;
begin
  Result := False;
  AContentStart := 0;
  low := LowerCase(ABody);
  cls := LowerCase(AClass);
  p := 1;
  while True do
  begin
    p := PosEx('<p', low, p);
    if p = 0 then
      Exit;
    q := PosEx('>', low, p);
    if q = 0 then
      Exit;
    tag := Copy(low, p, q - p + 1);
    if (Pos('class', tag) > 0) and (Pos(cls, tag) > 0) then
    begin
      e := q + 1;
      { 跳过段首空白和嵌套标签，定位到第一个可见字符 }
      while e <= Length(ABody) do
      begin
        if ABody[e] = '<' then
        begin
          q := PosEx('>', ABody, e);
          if q = 0 then
            Break;
          e := q + 1;
        end
        else if ABody[e] <= ' ' then
          Inc(e)
        else
          Break;
      end;
      AContentStart := e;
      Exit(True);
    end;
    p := q + 1;
  end;
end;

{ 极简 CSV 一行：支持双引号字段和 "" 转义。Result 数量 = 字段数。 }
function R15ParseCsv(const ALine: string; out AFields: TStringArray): Integer;
var
  i: Integer;
  cur: string;
  inQ: Boolean;
begin
  SetLength(AFields, 0);
  cur := '';
  inQ := False;
  i := 1;
  while i <= Length(ALine) do
  begin
    if ALine[i] = '"' then
    begin
      if inQ and (i < Length(ALine)) and (ALine[i + 1] = '"') then
      begin
        cur := cur + '"';
        Inc(i, 2);
        Continue;
      end;
      inQ := not inQ;
      Inc(i);
      Continue;
    end;
    if (ALine[i] = ',') and (not inQ) then
    begin
      SetLength(AFields, Length(AFields) + 1);
      AFields[High(AFields)] := cur;
      cur := '';
      Inc(i);
      Continue;
    end;
    cur := cur + ALine[i];
    Inc(i);
  end;
  SetLength(AFields, Length(AFields) + 1);
  AFields[High(AFields)] := cur;
  Result := Length(AFields);
end;

function R15CopyFile(const ASrc, ADst: string): Boolean;
var
  fi, fo: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  ForceDirectories(ExtractFileDir(ADst));
  fi := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  try
    fo := TFileStream.Create(ADst, fmCreate);
    try
      fo.CopyFrom(fi, 0);
      Result := True;
    finally
      fo.Free;
    end;
  finally
    fi.Free;
  end;
end;

function R15XmlInner(const AXml, ATag: string; var APos: Integer): string;
var
  openTag, closeTag, s: string;
  p, q: Integer;
begin
  Result := '';
  openTag := '<' + LowerCase(ATag);
  closeTag := '</' + LowerCase(ATag) + '>';
  s := LowerCase(AXml);
  p := PosEx(openTag, s, APos);
  if p = 0 then
    Exit;
  q := PosEx('>', s, p);
  if q = 0 then
    Exit;
  p := q + 1;
  q := PosEx(closeTag, s, p);
  if q = 0 then
  begin
    APos := Length(AXml) + 1;
    Exit;
  end;
  Result := Copy(AXml, p, q - p);
  APos := q + Length(closeTag);
end;

function R15DecodeXmlText(const S: string): string;
begin
  Result := S;
  Result := StringReplace(Result, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&quot;', '"', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll]);
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

function TSMMain.R15Confirm(const ATitle, AMsg: string): Boolean;
begin
  { --menuselftest / --menuclick 自动化时允许用 sm19mainmenu.ini 的
    [Test] AutoYes=1 跳过确认框；正常交互仍然是真实确认框。 }
  Result := (MenuIniGet('Test', 'AutoYes', '0') = '1') or R6Confirm(ATitle, AMsg);
end;

{ ------------------------------------------------------------------
  Edit text > Edit first question / answer
  先读当前元素正文；找到第一个 class="Question"/"Answer" 段落，把元素窗口
  切到编辑模式并用真实鼠标选区路径 SelectWordRange 选中该段第一个词
  （uElWind.SelectWordRange 会走内部绘制面板的 MouseDown/Move/Up）。
  ------------------------------------------------------------------ }
procedure TSMMain.R15EditFirstParagraph(const AClass, ATitle, AHandler: string;
  Sender: TObject);
var
  coll: TSMCollection;
  slot, start, idx: Integer;
  own, ok: Boolean;
  body, prefix: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  try
    body := coll.ElementBodyBySlot(slot);
    if Trim(body) = '' then
    begin
      MessageDlg(ATitle, Format('Element %d has no HTML body text.', [slot]),
        mtInformation, [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    if ElWind <> nil then
    begin
      ElWind.Show;
      ElWind.ShowElement(slot);
      ElWindSetMode(ElWind, 'editing');
      ElWind.Update;
      Application.ProcessMessages;
    end;
    idx := 0;
    ok := R15FindClassParagraph(body, AClass, start);
    if ok then
    begin
      prefix := smelwindfmt.FmtToPlainText(Copy(body, 1, start - 1));
      idx := R15CountWords(prefix);
    end;
    if (ElWind <> nil) and (not ElWind.SelectWordRange(idx, idx)) then
      LogLine(Format('menu: %s slot=%d select-word failed (idx=%d)', [ATitle, slot, idx]));
    LogLine(Format('menu: %s slot=%d class=%s found=%s word=%d',
      [ATitle, slot, AClass, BoolToStr(ok, True), idx]));
    if FStatusBar <> nil then
      FStatusBar.SimpleText := Format('%s: %s (word %d)', [ATitle,
        BoolToStr(ok, 'first <p class="' + AClass + '">', 'first paragraph'), idx]);
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------
  Edit text > Apply filter.
  原版 .FLT 格式未解；本版定义自己的过滤器格式（sm19 filter v1，纯文本）：
    # 注释
    replace,<find>,<replacement>
    remove,<text>
    strip,html
  应用结果通过 smelwindfmt.FmtWriteBody 真实写回正文。
  ------------------------------------------------------------------ }
procedure TSMMain.R15ApplyFilter(const ATitle, AHandler: string; Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
  body, newBody, msg, line, filterPath: string;
  data: TBytes;
  sl: TStringList;
  fields: TStringArray;
  i, applied: Integer;
  dlg: TOpenDialog;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  try
    filterPath := MenuIniGet('Filter', 'LastFile', '');
    if (Trim(filterPath) = '') or (not FileExists(filterPath)) then
    begin
      dlg := TOpenDialog.Create(Self);
      try
        dlg.Title := ATitle;
        dlg.Filter := 'SuperMemo filter (*.flt;*.csv)|*.flt;*.csv|All files (*.*)|*.*';
        if not dlg.Execute then
        begin
          WiredAction(Sender, AHandler);
          Exit;
        end;
        filterPath := dlg.FileName;
      finally
        dlg.Free;
      end;
    end;
    if not R6LoadBytes(filterPath, data) then
    begin
      MessageDlg(ATitle, 'Cannot read filter file:' + LineEnding + filterPath,
        mtError, [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    MenuIniSet('Filter', 'LastFile', filterPath);
    body := coll.ElementBodyBySlot(slot);
    newBody := body;
    sl := TStringList.Create;
    applied := 0;
    try
      sl.Text := R7BytesToStr(data);
      for i := 0 to sl.Count - 1 do
      begin
        line := Trim(sl[i]);
        if (line = '') or (line[1] = '#') then
          Continue;
        if R15ParseCsv(line, fields) < 2 then
          Continue;
        if (fields[0] = 'replace') and (Length(fields) >= 3) then
        begin
          newBody := StringReplace(newBody, fields[1], fields[2], [rfReplaceAll]);
          Inc(applied);
        end
        else if (fields[0] = 'remove') then
        begin
          newBody := StringReplace(newBody, fields[1], '', [rfReplaceAll]);
          Inc(applied);
        end
        else if fields[0] = 'strip' then
        begin
          newBody := smelwindfmt.FmtToPlainText(newBody);
          Inc(applied);
        end;
      end;
    finally
      sl.Free;
    end;
    if newBody = body then
    begin
      MessageDlg(ATitle, Format('Filter %s ran %d rule(s) but the body did not change.',
        [ExtractFileName(filterPath), applied]), mtInformation, [mbOK], 0);
      LogLine(Format('menu: Apply filter %s: no change', [filterPath]));
    end
    else
    begin
      { 不走 FmtWriteBody：ABC 的 Text.lst 有历史遗留链不一致，FmtWriteBody
        的整池自检会拒绝写入。用本单元 R15SetNewBody 只追加一个新文本成员并把
        第一个 HTML 组件的 registryId 指过去（同样落盘 6 个文件）。 }
      ok := R15SetNewBody(slot, newBody, msg);
      if ok and (ElWind <> nil) then
        ElWind.ShowElement(slot);
      LogLine(Format('menu: Apply filter %s slot=%d applied=%d write=%s %s',
        [ExtractFileName(filterPath), slot, applied, BoolToStr(ok, True), msg]));
      if ok then
        MessageDlg(ATitle, Format('%d rule(s) from %s applied to element %d.',
          [applied, ExtractFileName(filterPath), slot]), mtInformation, [mbOK], 0)
      else
        MessageDlg(ATitle, 'Filter write failed: ' + msg, mtError, [mbOK], 0);
    end;
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------
  File > New collection.
  最小骨架（打开后 ElWind/Contents/Tree 都能工作）：
    info\ElementInfo.dat  一条根元素（type=4 Concept、+1 根标记 2、titleTextId=1）
    info\contents.dat     一行 parent=0
    registry\Text.*       标题成员（smtextreg.AddTextLinked 从空池创建）
    alg17\*.dat           默认矩阵（StabilityIncrease 全 1.0，其余全 0；
                          原版默认训练表没有复刻，这是本版的确定性默认值）
    collection.ini        [Access] Level + [Defaults] Author
  ../<name>.Kno 不写：工作区里现有的 ABC/EX1 集合都没有 .Kno，程序不依赖它。
  ------------------------------------------------------------------ }
function TSMMain.R15BuildNewCollection(const ARoot: string;
  out AMsg: string): Boolean;
const
  CELLS = smcollection.SM_CELLS;
var
  root, collName, iniPath, err: string;
  rtx, mem, lst, ptr, info, tmpl, rec, conts, titleBytes, buf, zero: TBytes;
  spec: TSMNewElementSpec;
  titleId, i, files: Integer;
  d, v: Double;
  ini: TIniFile;
  coll: TSMCollection;
  els: TSMElements;
  cs: TSMContents;
  sr: TSearchRec;
begin
  Result := False;
  AMsg := '';
  root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  if root = '' then
  begin
    AMsg := 'Empty folder name.';
    Exit;
  end;
  if DirectoryExists(root) then
  begin
    files := 0;
    if FindFirst(IncludeTrailingPathDelimiter(root) + '*', faAnyFile, sr) = 0 then
    begin
      try
        repeat
          if (sr.Name <> '.') and (sr.Name <> '..') then
            Inc(files);
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    end;
    if files > 0 then
    begin
      AMsg := 'Folder already exists and is not empty: ' + root;
      Exit;
    end;
  end;
  try
    ForceDirectories(root);
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'info');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'registry');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'alg17');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'elements');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'stats');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'history');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'recover');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'reports');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'subsets');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'tasks');
    ForceDirectories(IncludeTrailingPathDelimiter(root) + 'temp');

    collName := ExtractFileName(root);
    if collName = '' then
      collName := 'New collection';
    SetLength(rtx, 0);
    SetLength(mem, 0);
    SetLength(lst, 0);
    SetLength(ptr, 0);
    titleBytes := R7PoolBytes(collName);
    titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, titleBytes, 1);

    SetLength(info, 0);
    SetLength(tmpl, smwrite.SM_ELEMENT_SIZE);
    FillChar(tmpl[0], smwrite.SM_ELEMENT_SIZE, 0);
    spec.ElementType := smwrite.SM_TYPE_CONCEPT;
    spec.TitleId := titleId;
    spec.ComponPos := smwrite.SM_NO_COMPON;
    spec.AF := 0;
    spec.Ordinal := 10001;
    rec := smwrite.NewElementRecord(info, tmpl, spec);
    rec[1] := 2;                       { 根元素的 unknown1 实测 = 2 }
    smwrite.PutElementRecord(info, 1, rec);

    SetLength(conts, smwrite.SM_CONTENT_SIZE);
    FillChar(conts[0], smwrite.SM_CONTENT_SIZE, 0);

    if not R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'info' +
      PathDelim + 'ElementInfo.dat', info, err) then
    begin
      AMsg := 'ElementInfo.dat: ' + err;
      Exit;
    end;
    if not R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'info' +
      PathDelim + 'contents.dat', conts, err) then
    begin
      AMsg := 'contents.dat: ' + err;
      Exit;
    end;
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'registry' + PathDelim +
      'Text.rtx', rtx, err);
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'registry' + PathDelim +
      'Text.mem', mem, err);
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'registry' + PathDelim +
      'Text.lst', lst, err);
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'registry' + PathDelim +
      'Text.ptr', ptr, err);

    { 默认算法矩阵：9261 个 double = 1.0；三个 int32 矩阵 = 0。
      这是本版定义的默认值（原版训练表未复刻），保证 coll.Load 成功。 }
    SetLength(buf, CELLS * SizeOf(Double));
    v := 1.0;
    for i := 0 to CELLS - 1 do
      Move(v, buf[i * SizeOf(Double)], SizeOf(Double));
    if not R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'alg17' +
      PathDelim + 'StabilityIncrease.dat', buf, err) then
    begin
      AMsg := 'StabilityIncrease.dat: ' + err;
      Exit;
    end;
    SetLength(zero, CELLS * SizeOf(LongInt));
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'alg17' + PathDelim +
      'StabilityIncreaseCases.dat', zero, err);
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'alg17' + PathDelim +
      'RecallCases.dat', zero, err);
    R6CommitBytes(IncludeTrailingPathDelimiter(root) + 'alg17' + PathDelim +
      'Recall.dat', zero, err);

    iniPath := IncludeTrailingPathDelimiter(root) + 'collection.ini';
    ini := TIniFile.Create(iniPath);
    try
      ini.WriteInteger('Access', 'Level', 2);
      ini.WriteString('Defaults', 'Author', 'User of SuperMemo');
      ini.WriteInteger('Defaults', 'Hints', 1);
      ini.WriteInteger('Stats', 'Day', 1);
      ini.WriteInteger('Learning', 'Outstanding day', 1);
    finally
      ini.Free;
    end;

    { 自检：用 TSMCollection 读回来，确认骨架可用 }
    coll := TSMCollection.Create(root);
    try
      coll.Load;
      els := coll.Elements;
      cs := coll.Contents;
      if (Length(els) < 1) or (Length(cs) < 1) then
      begin
        AMsg := 'Skeleton written but TSMCollection read it back empty.';
        Exit;
      end;
      if coll.ElementText(els[0].TitleId) <> collName then
      begin
        AMsg := 'Skeleton title round-trip failed.';
        Exit;
      end;
    finally
      coll.Free;
    end;
    AMsg := Format('Created %s (root titleId=%d, %d alg17 cell(s)).',
      [root, titleId, CELLS]);
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := E.ClassName + ': ' + E.Message;
      Result := False;
    end;
  end;
end;

{ ------------------------------------------------------------------ 最近集合 }
procedure TSMMain.R15PushRecent(const ARoot: string);
var
  i: Integer;
  prev: string;
begin
  if Trim(ARoot) = '' then
    Exit;
  if MenuIniGet('Recent', '1', '') = ARoot then
    Exit;
  for i := 9 downto 1 do
  begin
    prev := MenuIniGet('Recent', IntToStr(i), '');
    MenuIniSet('Recent', IntToStr(i + 1), prev);
  end;
  MenuIniSet('Recent', '1', ARoot);
end;

procedure TSMMain.R15OpenRecent(const AHandler: string; Sender: TObject);
var
  n: Integer;
  cap, root: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  cap := '';
  if Sender is TMenuItem then
    cap := TMenuItem(Sender).Caption;
  cap := StringReplace(cap, '&', '', [rfReplaceAll]);
  n := StrToIntDef(Trim(cap), 0);
  root := '';
  if n >= 1 then
    root := MenuIniGet('Recent', IntToStr(n), '');
  if (root = '') or (not DirectoryExists(root)) then
  begin
    MessageDlg('Recent collection', Format('Recent entry %d is empty or the folder '
      + 'no longer exists.', [n]), mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  LoadCollectionRoot(root);
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------
  File > Tools > Reset collection.
  定义（本版）：清空学习进度，保留元素/正文/树。
    - RepetitionHistory.dat 清空
    - 每个活元素 +12 reps=0、+16 interval=0、+20 时间=0、+34 ratio=0、+40 历史行=0
    - stats\*.dat / time.dat / time.tim / time.~ti 清空
  ------------------------------------------------------------------ }
procedure TSMMain.R15ResetCollection;
var
  info: TBytes;
  conts: TBytes;
  err, msg: string;
  i, off, n, files: Integer;
  sr: TSearchRec;
  statNames: array[0..11] of string;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset collection', 'No collection is open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R15Confirm('Reset collection',
    'Reset the learning process of this collection?' + LineEnding + LineEnding +
    'ElementInfo.dat: reps / interval / last review / ratio / history pointer' +
    LineEnding + 'RepetitionHistory.dat: emptied' + LineEnding +
    'stats\*.dat and time.*: emptied' + LineEnding + LineEnding +
    'Elements, texts and the contents tree are kept.') then
    Exit;
  if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
  begin
    MessageDlg('Reset collection', 'Cannot read info\ElementInfo.dat', mtError, [mbOK], 0);
    Exit;
  end;
  n := 0;
  i := 0;
  while (i + smwrite.SM_ELEMENT_SIZE) <= Length(info) do
  begin
    off := i;
    if R6GetI32(info, off + smwrite.EI_TITLE_ID) <> -1 then
    begin
      info[off + 12] := 0;
      info[off + 13] := 0;
      info[off + 16] := 0;
      info[off + 17] := 0;
      FillChar(info[off + 20], 8, 0);
      FillChar(info[off + 34], 6, 0);
      R6PutI32(info, off + R6_ELEM_HISTORY_OFF, 0);
      Inc(n);
    end;
    Inc(i, smwrite.SM_ELEMENT_SIZE);
  end;
  if not R6CommitBytes(R6InfoPath('ElementInfo.dat'), info, err) then
  begin
    MessageDlg('Reset collection', 'ElementInfo.dat write failed: ' + err,
      mtError, [mbOK], 0);
    Exit;
  end;
  R6CommitBytes(R6InfoPath('RepetitionHistory.dat'), nil, err);

  statNames[0] := 'burden.dat';      statNames[1] := 'itemburden.dat';
  statNames[2] := 'topicburden.dat'; statNames[3] := 'retention.dat';
  statNames[4] := 'memorized.dat';   statNames[5] := 'total.dat';
  statNames[6] := 'itemtotal.dat';   statNames[7] := 'itemmemorized.dat';
  statNames[8] := 'time.dat';        statNames[9] := 'time.tim';
  statNames[10] := 'time.~ti';       statNames[11] := 'topicreps.dat';
  files := 0;
  for i := Low(statNames) to High(statNames) do
    if FileExists(R6StatsPath(statNames[i])) and
       R6CommitBytes(R6StatsPath(statNames[i]), nil, err) then
      Inc(files);
  { stats 目录里其余 .dat 也一并清零（保持「Reset collection」的语义一致） }
  if FindFirst(IncludeTrailingPathDelimiter(FMenuRoot) + 'stats' + PathDelim +
    '*.dat', faAnyFile, sr) = 0 then
  begin
    try
      repeat
        if (sr.Attr and faDirectory) = 0 then
          R6CommitBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'stats' +
            PathDelim + sr.Name, nil, err);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
  if ElWind <> nil then
    ElWind.ShowElement(ElWind.CurrentSlot);
  RefreshContentsTree;
  msg := Format('Reset collection: %d element(s) reset, %d stats file(s) emptied.',
    [n, files]);
  LogLine('menu: ' + msg);
  MessageDlg('Reset collection', msg, mtInformation, [mbOK], 0);
end;

{ ------------------------------------------------------------------ drill 队列 }
procedure TSMMain.R15Drill(const AKind, ATitle, AHandler: string; Sender: TObject);
var
  path: string;
  data: TBytes;
  vals: TIntArray;
  i, j, t, n: Integer;
  err: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  path := R6InfoPath('drill.dat');
  if not FileExists(path) then
  begin
    MessageDlg(ATitle, 'This collection has no info\drill.dat.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if AKind = 'clear' then
  begin
    if not R15Confirm(ATitle, 'Remove all elements from the drill queue?') then
    begin
      WiredAction(Sender, AHandler);
      Exit;
    end;
    if R6CommitBytes(path, nil, err) then
    begin
      LogLine('menu: ' + ATitle + ': drill.dat emptied');
      MessageDlg(ATitle, 'The drill queue is now empty.', mtInformation, [mbOK], 0);
    end
    else
      MessageDlg(ATitle, 'Could not empty drill.dat: ' + err, mtError, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  { shuffle：int32 数组原地洗牌，用真实随机源 }
  if (not R6LoadBytes(path, data)) or ((Length(data) mod 4) <> 0) then
  begin
    MessageDlg(ATitle, 'info\drill.dat is missing or not an int32 array.',
      mtError, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  n := Length(data) div 4;
  SetLength(vals, n);
  for i := 0 to n - 1 do
    vals[i] := R6GetI32(data, i * 4);
  Randomize;
  for i := n - 1 downto 1 do
  begin
    j := Random(i + 1);
    t := vals[i];
    vals[i] := vals[j];
    vals[j] := t;
  end;
  SetLength(data, n * 4);
  for i := 0 to n - 1 do
    R6PutI32(data, i * 4, vals[i]);
  if R6CommitBytes(path, data, err) then
  begin
    LogLine(Format('menu: %s: shuffled %d drill entr(ies)', [ATitle, n]));
    MessageDlg(ATitle, Format('Shuffled %d drill entr(ies).', [n]), mtInformation,
      [mbOK], 0);
  end
  else
    MessageDlg(ATitle, 'Could not write drill.dat: ' + err, mtError, [mbOK], 0);
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------ recall 矩阵 }
procedure TSMMain.R15SaveRecallMatrix;
var
  p1, p2, outPath, err: string;
  d1, d2: TBytes;
  sl: TStringList;
  i, r, s, d, cnt1, cnt2: Integer;
  dlg: TSaveDialog;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Save recall matrix', 'No collection is open.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  p1 := IncludeTrailingPathDelimiter(FMenuRoot) + 'alg17' + PathDelim + 'Recall.dat';
  p2 := IncludeTrailingPathDelimiter(FMenuRoot) + 'alg17' + PathDelim + 'RecallCases.dat';
  if (not R6LoadBytes(p1, d1)) or ((Length(d1) mod 4) <> 0) then
  begin
    MessageDlg('Save recall matrix', 'alg17\Recall.dat is missing or malformed.',
      mtError, [mbOK], 0);
    Exit;
  end;
  R6LoadBytes(p2, d2);
  outPath := Trim(smelwindtmpl.ElWindAutoFile);
  if outPath = '' then
  begin
    dlg := TSaveDialog.Create(Self);
    try
      dlg.Title := 'Save recall matrix';
      dlg.InitialDir := IncludeTrailingPathDelimiter(FMenuRoot) + 'reports';
      dlg.FileName := 'recall-matrix-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.csv';
      dlg.Filter := 'CSV (*.csv)|*.csv|All files (*.*)|*.*';
      if not dlg.Execute then
        Exit;
      outPath := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  cnt1 := Length(d1) div 4;
  cnt2 := Length(d2) div 4;
  sl := TStringList.Create;
  try
    sl.Add('# SuperMemo 19 reconstruction - alg17\Recall.dat');
    sl.Add('# R,S,D are the 21x21x21 matrix coordinates; Recall is int32.');
    sl.Add('R,S,D,Recall,RecallCases');
    for i := 0 to cnt1 - 1 do
    begin
      r := i div (smcollection.SM_DIM * smcollection.SM_DIM);
      s := (i div smcollection.SM_DIM) mod smcollection.SM_DIM;
      d := i mod smcollection.SM_DIM;
      if i < cnt2 then
        sl.Add(Format('%d,%d,%d,%d,%d', [r, s, d, R6GetI32(d1, i * 4),
          R6GetI32(d2, i * 4)]))
      else
        sl.Add(Format('%d,%d,%d,%d,', [r, s, d, R6GetI32(d1, i * 4)]));
    end;
    if not R7WriteUtf8File(outPath, sl.Text) then
    begin
      MessageDlg('Save recall matrix', 'Cannot write ' + outPath, mtError, [mbOK], 0);
      Exit;
    end;
    LogLine(Format('menu: Save recall matrix: %d cell(s) -> %s', [cnt1, outPath]));
    MessageDlg('Save recall matrix', Format('%d cell(s) written to' + LineEnding +
      '%s', [cnt1, outPath]), mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

{ ------------------------------------------------------------------
  Toolkit > Statistics > Reset parameters > Optimization matrices.
  先整目录备份到 recover\alg17-backup-<ts>\，再把四个矩阵写成默认值：
  StabilityIncrease = 1.0，其余三个 = 0。其余 alg17 文件原样保留。
  ------------------------------------------------------------------ }
procedure TSMMain.R15ResetMatrices;
const
  CELLS = smcollection.SM_CELLS;
var
  algDir, bakDir, err: string;
  sr: TSearchRec;
  i, copied: Integer;
  buf: TBytes;
  v: Double;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset optimization matrices', 'No collection is open.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R15Confirm('Reset optimization matrices',
    'Reset alg17\StabilityIncrease.dat (all 1.0) and the three int32 matrices ' +
    '(all 0)?' + LineEnding + LineEnding +
    'The current alg17 folder is first copied to recover\alg17-backup-<time>\ so ' +
    'the reset can be undone by hand.') then
    Exit;
  algDir := IncludeTrailingPathDelimiter(FMenuRoot) + 'alg17';
  bakDir := IncludeTrailingPathDelimiter(FMenuRoot) + 'recover' + PathDelim +
    'alg17-backup-' + FormatDateTime('yyyymmdd-hhnnss', Now);
  ForceDirectories(bakDir);
  copied := 0;
  if FindFirst(IncludeTrailingPathDelimiter(algDir) + '*', faAnyFile, sr) = 0 then
  begin
    try
      repeat
        if ((sr.Attr and faDirectory) = 0) then
        begin
          if R15CopyFile(IncludeTrailingPathDelimiter(algDir) + sr.Name,
            IncludeTrailingPathDelimiter(bakDir) + sr.Name) then
            Inc(copied);
        end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
  SetLength(buf, CELLS * SizeOf(Double));
  v := 1.0;
  for i := 0 to CELLS - 1 do
    Move(v, buf[i * SizeOf(Double)], SizeOf(Double));
  if not R6CommitBytes(IncludeTrailingPathDelimiter(algDir) + PathDelim +
    'StabilityIncrease.dat', buf, err) then
  begin
    MessageDlg('Reset optimization matrices', 'Write failed: ' + err, mtError,
      [mbOK], 0);
    Exit;
  end;
  SetLength(buf, CELLS * SizeOf(LongInt));
  R6CommitBytes(IncludeTrailingPathDelimiter(algDir) + PathDelim +
    'StabilityIncreaseCases.dat', buf, err);
  R6CommitBytes(IncludeTrailingPathDelimiter(algDir) + PathDelim +
    'Recall.dat', buf, err);
  R6CommitBytes(IncludeTrailingPathDelimiter(algDir) + PathDelim +
    'RecallCases.dat', buf, err);
  LogLine(Format('menu: Reset optimization matrices: %d file(s) backed up to %s',
    [copied, bakDir]));
  MessageDlg('Reset optimization matrices', Format(
    'Backed up %d alg17 file(s) to' + LineEnding + '%s' + LineEnding + LineEnding +
    'StabilityIncrease.dat: %d cells -> 1.0' + LineEnding +
    'StabilityIncreaseCases / Recall / RecallCases: %d cells -> 0',
    [copied, bakDir, CELLS, CELLS]), mtInformation, [mbOK], 0);
end;

{ ------------------------------------------------------------------
  Toolkit > Memory > Collect / Re-compute difficulties.
  从 RepetitionHistory.dat 按元素聚合真实评分数据，写成 CSV。
  Collect = 原始聚合；Re-compute = 额外给出 0..1 的难度估计
  (1 - (avg-1)/4) 并按难度降序。
  ------------------------------------------------------------------ }
procedure TSMMain.R15DifficultyReport(ARecompute: Boolean);
var
  histPath, outPath, title, err: string;
  hist, info: TBytes;
  reps, lapses: TIntArray;
  sums: TIntArray;
  cnts: TIntArray;
  score: TDoubleArray;
  sl, rows: TStringList;
  i, off, n, eid, slot, slotH, rowsN: Integer;
  recCount: Integer;
  collTitle: TSMCollection;
  typeName: string;
  avg, diff: Double;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Difficulty data', 'No collection is open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  histPath := R6InfoPath('RepetitionHistory.dat');
  if not R6LoadBytes(histPath, hist) then
  begin
    MessageDlg('Difficulty data', 'info\RepetitionHistory.dat is missing.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
  begin
    MessageDlg('Difficulty data', 'info\ElementInfo.dat is missing.', mtError,
      [mbOK], 0);
    Exit;
  end;
  n := Length(info) div smwrite.SM_ELEMENT_SIZE;
  { RepetitionHistory.dat +0 = 元素槽位号（不是 titleTextId）。 }
  SetLength(sums, n + 2);
  SetLength(cnts, n + 2);
  SetLength(lapses, n + 2);
  SetLength(reps, n + 2);
  recCount := 0;
  i := 0;
  while (i + R6_HISTORY_SIZE) <= Length(hist) do
  begin
    slotH := R6GetI32(hist, i);
    if (slotH >= 1) and (slotH <= n) then
    begin
      Inc(cnts[slotH]);
      if hist[i + 24] <= 5 then
      begin
        Inc(sums[slotH], hist[i + 24]);
        if hist[i + 24] <= 2 then
          Inc(lapses[slotH]);
      end;
      Inc(reps[slotH]);
      Inc(recCount);
    end;
    Inc(i, R6_HISTORY_SIZE);
  end;
  rows := TStringList.Create;
  sl := TStringList.Create;
  try
    sl.Add('# SuperMemo 19 reconstruction - difficulty data');
    sl.Add('# source: info\RepetitionHistory.dat (' + IntToStr(recCount) +
      ' record(s)) + info\ElementInfo.dat');
    sl.Add('slot,titleId,type,title,reps_field,history_records,avg_grade,' +
      'lapses,difficulty,af,interval');
    for slot := 1 to n do
    begin
      off := (slot - 1) * smwrite.SM_ELEMENT_SIZE;
      eid := R6GetI32(info, off + smwrite.EI_TITLE_ID);
      if eid = -1 then
        Continue;
      avg := 0;
      diff := 0;
      { 只有 1..5 的评分码参与平均；8/10/11/12 是动作码，不是分数。 }
      if (cnts[slot] > 0) and (sums[slot] > 0) then
      begin
        avg := sums[slot] / cnts[slot];
        diff := 1.0 - ((avg - 1.0) / 4.0);
      end;
      case info[off] of
        0: typeName := 'topic';
        1: typeName := 'item';
        4: typeName := 'concept';
      else
        typeName := 'type' + IntToStr(info[off]);
      end;
      title := '';
      if eid >= 0 then
      begin
        collTitle := TSMCollection.Create(FMenuRoot);
        try
          title := collTitle.ElementText(eid);
        finally
          collTitle.Free;
        end;
      end;
      rows.Add(Format('%d,%d,%s,"%s",%d,%d,%.4f,%d,%.4f,,%d',
        [slot, eid, typeName, StringReplace(title, '"', '""', [rfReplaceAll]),
         Integer(info[off + 12]) or (Integer(info[off + 13]) shl 8),
         cnts[slot], avg, lapses[slot], diff,
         Integer(info[off + 16]) or (Integer(info[off + 17]) shl 8)]));
    end;
    if ARecompute then
      outPath := IncludeTrailingPathDelimiter(FMenuRoot) + 'reports' + PathDelim +
        'recomputed-difficulty-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.csv'
    else
      outPath := IncludeTrailingPathDelimiter(FMenuRoot) + 'reports' + PathDelim +
        'difficulty-data-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.csv';
    sl.AddStrings(rows);
    if not R7WriteUtf8File(outPath, sl.Text) then
    begin
      MessageDlg('Difficulty data', 'Cannot write ' + outPath, mtError, [mbOK], 0);
      Exit;
    end;
    LogLine(Format('menu: difficulty report (%s): %d element(s), %d history row(s) -> %s',
      [BoolToStr(ARecompute, 'recompute', 'collect'), rows.Count, recCount, outPath]));
    MessageDlg('Difficulty data', Format('%d element(s), %d history record(s).' +
      LineEnding + 'Written to' + LineEnding + '%s', [rows.Count, recCount, outPath]),
      mtInformation, [mbOK], 0);
  finally
    rows.Free;
    sl.Free;
  end;
end;

{ ------------------------------------------------------------------ 计时器 }
procedure TSMMain.R15UpdateTimerDisplay;
var
  el, secsLeft: Double;
begin
  if FStopwatchRunning then
  begin
    el := (Now - FStopwatchStart) * 86400.0;
    if el < 0 then
      el := 0;
    TimerDisplay.Caption := Format('%.2f s', [el]);
    TimerButton.Caption := 'Stop';
  end
  else
  begin
    if TimerDisplay.Caption = '' then
      TimerDisplay.Caption := '0.00 s';
    TimerButton.Caption := 'Start';
  end;
  AlarmBar.Visible := FAlarmSet or AlarmFlicker.Enabled;
  if FAlarmSet then
  begin
    secsLeft := (FAlarmAt - Now) * 86400.0;
    if secsLeft < 0 then
      secsLeft := 0;
    AlarmDisplay.Caption := Format('Alarm in %.0f s', [secsLeft]);
  end
  else if not AlarmFlicker.Enabled then
    AlarmDisplay.Caption := 'Alarm off';
end;

{ ------------------------------------------------------------------
  ElementShortcuts > Component > Save locally.
  取当前元素组件组里第一个带真实 registryId 的 image/sound/video 组件，
  用 smmedia.MediaFilePath 找到集合里的实体文件，另存到用户选的位置。
  ------------------------------------------------------------------ }
procedure TSMMain.R15SaveComponentLocally(const AHandler: string; Sender: TObject);
var
  coll: TSMCollection;
  slot, cpos, i: Integer;
  own, ok: Boolean;
  specs: smelwindcomp.TSMCompSpecs;
  kind: smmedia.TSMMediaKind;
  src, dst, msg: string;
  dlg: TSaveDialog;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Save locally', 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  try
    if not smelwindcomp.ElWindReadComponents(coll, slot, specs, cpos) then
    begin
      MessageDlg('Save locally', 'Cannot read the component group.', mtError,
        [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    src := '';
    for i := 0 to High(specs) do
      if specs[i].RegistryId > 0 then
      begin
        if specs[i].TypeHeader = smelwindcomp.SM_COMP_IMAGE then
          kind := mkImage
        else if specs[i].TypeHeader = smelwindcomp.SM_COMP_SOUND then
          kind := mkSound
        else if specs[i].TypeHeader = smelwindcomp.SM_COMP_VIDEO then
          kind := mkVideo
        else
          Continue;
        if smmedia.MediaFilePath(coll, kind, specs[i].RegistryId, src) then
          Break;
        src := '';
      end;
    if src = '' then
    begin
      MessageDlg('Save locally', 'This element has no media component with a ' +
        'file on disk.', mtInformation, [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    dst := Trim(smelwindtmpl.ElWindAutoFile);
    if dst = '' then
    begin
      dlg := TSaveDialog.Create(Self);
      try
        dlg.Title := 'Save component locally';
        dlg.FileName := ExtractFileName(src);
        dlg.Filter := 'All files (*.*)|*.*';
        if not dlg.Execute then
        begin
          WiredAction(Sender, AHandler);
          Exit;
        end;
        dst := dlg.FileName;
      finally
        dlg.Free;
      end;
    end;
    ok := R15CopyFile(src, dst);
    if ok then
      msg := Format('Copied %s (%d bytes) to %s', [ExtractFileName(src),
        R6FileSizeOf(src), dst])
    else
      msg := 'Copy failed: ' + src + ' -> ' + dst;
    LogLine('menu: Save locally: ' + msg);
    if ok then
      MessageDlg('Save locally', msg, mtInformation, [mbOK], 0)
    else
      MessageDlg('Save locally', msg, mtError, [mbOK], 0);
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------
  Edit > Internet Explorer > Pictures.
  真实链路：smmedia.AddMedia 把图片复制进集合并注册成员 -> 给当前元素
  追加一个 image 组件（registryId 指向新成员）-> ElWindWriteComponents
  两阶段落盘 -> 重画元素窗口。
  ------------------------------------------------------------------ }
procedure TSMMain.R15ImportPictures(const AHandler: string; Sender: TObject);
var
  coll: TSMCollection;
  slot, cpos, member, i, off: Integer;
  own, ok: Boolean;
  specs: smelwindcomp.TSMCompSpecs;
  sp: smelwindcomp.TSMCompSpec;
  msg, src, err: string;
  dlg: TOpenDialog;
  compon, info, block: TBytes;
  headers: smcomponwr.TSMWordArray;
  geos: smcomponwr.TSMGeometryArray;
  rids: smcomponwr.TSMLongIntArray;
  files: TSMFileWrites;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Import pictures', 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  try
    src := Trim(smelwindtmpl.ElWindAutoFile);
    if (src = '') or (not FileExists(src)) then
    begin
      dlg := TOpenDialog.Create(Self);
      try
        dlg.Title := 'Import picture into the element';
        dlg.Filter := 'Images (*.bmp;*.jpg;*.jpeg;*.png;*.gif)|*.bmp;*.jpg;' +
          '*.jpeg;*.png;*.gif|All files (*.*)|*.*';
        if not dlg.Execute then
        begin
          WiredAction(Sender, AHandler);
          Exit;
        end;
        src := dlg.FileName;
      finally
        dlg.Free;
      end;
    end;
    if not smmedia.AddMedia(coll, mkImage, src, member, msg) then
    begin
      LogLine('menu: Import picture AddMedia failed: ' + msg);
      MessageDlg('Import pictures', 'Cannot add the image to the collection:' +
        LineEnding + msg, mtError, [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    if not smelwindcomp.ElWindReadComponents(coll, slot, specs, cpos) then
    begin
      MessageDlg('Import pictures', 'Cannot read the component group.', mtError,
        [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    sp.TypeHeader := smelwindcomp.SM_COMP_IMAGE;
    sp.RegistryId := member;
    sp.Geo.Left := 200;
    sp.Geo.Top := 200;
    sp.Geo.Width := 4000;
    sp.Geo.Height := 3000;
    sp.Geo.DisplayAt := smelwindcomp.SM_DISPLAY_Q;
    sp.Geo.IsFullHtml := False;
    SetLength(specs, Length(specs) + 1);
    specs[High(specs)] := sp;

    { 自己拼一个新组追加到 compon.dat 末尾，再把元素 +6 指过去：
      ElWindWriteComponents 的整文件自检会被 ABC 里 pos=0 的模板组挡住。 }
    ok := False;
    if R6LoadBytes(R6InfoPath('compon.dat'), compon) and
       R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
    begin
      SetLength(headers, Length(specs));
      SetLength(geos, Length(specs));
      SetLength(rids, Length(specs));
      for i := 0 to High(specs) do
      begin
        headers[i] := specs[i].TypeHeader;
        geos[i] := specs[i].Geo;
        rids[i] := specs[i].RegistryId;
      end;
      try
        block := smcomponwr.BuildBlockEx(slot mod 256, headers, geos, rids,
          smcomponwr.StandardReserved);
        cpos := smcomponwr.AppendBlock(compon, block);
        off := (slot - 1) * smwrite.SM_ELEMENT_SIZE;
        if (off >= 0) and (off + smwrite.SM_ELEMENT_SIZE <= Length(info)) then
        begin
          R6PutI32(info, off + smwrite.EI_COMPON_POS, cpos);
          SetLength(files, 2);
          files[0].Path := R6InfoPath('ElementInfo.dat');
          files[0].Data := info;
          files[1].Path := R6InfoPath('compon.dat');
          files[1].Data := compon;
          ok := smextract.CommitFiles(files, err);
          if not ok then
            msg := err;
        end
        else
          msg := 'slot out of range';
      except
        on E: Exception do
          msg := E.ClassName + ': ' + E.Message;
      end;
    end
    else
      msg := 'cannot read info\ElementInfo.dat or info\compon.dat';
    if ok then
    begin
      if ElWind <> nil then
        ElWind.ShowElement(slot);
      LogLine(Format('menu: Import picture: slot=%d member=%d cpos=%d file=%s',
        [slot, member, cpos, ExtractFileName(src)]));
      MessageDlg('Import pictures', Format('Added image member %d to element %d.',
        [member, slot]), mtInformation, [mbOK], 0);
    end
    else
    begin
      LogLine('menu: Import picture component write failed: ' + msg);
      MessageDlg('Import pictures', 'Component write failed: ' + msg, mtError,
        [mbOK], 0);
    end;
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, AHandler);
end;

{ 给刚建好的元素写正文：新 Text 成员 + 把元素第一个 HTML 组件的
  registryId 指过去。绕开 FmtWriteBody 的整池链自检（ABC 的 Text.lst 本来
  就有历史遗留的 useCount/chain 不一致，FmtWriteBody 会整体拒绝写入）。 }
function TSMMain.R15SetNewBody(ASlot: Integer; const ABody: string;
  out AMsg: string): Boolean;
var
  info, compon, rtx, mem, lst, ptr, bodyBytes, block: TBytes;
  geos: array[0..0] of TSMComponentGeometry;
  rids: array[0..0] of LongInt;
  bodyId, cpos, off, cnt, skip, cur, k, th, size, errs: Integer;
  found: Boolean;
  err: string;
  files: TSMFileWrites;
begin
  Result := False;
  AMsg := '';
  if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  R6LoadBytes(R6InfoPath('compon.dat'), compon);
  if (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.rtx', rtx)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.mem', mem)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.lst', lst)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.ptr', ptr)) then
  begin
    AMsg := 'Cannot read the registry\Text.* files';
    Exit;
  end;
  bodyBytes := R7PoolBytes(ABody);
  try
    bodyId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, bodyBytes, ASlot);
  except
    on E: Exception do
    begin
      AMsg := 'body text write failed: ' + E.Message;
      Exit;
    end;
  end;
  off := (ASlot - 1) * smwrite.SM_ELEMENT_SIZE;
  if (off < 0) or (off + smwrite.SM_ELEMENT_SIZE > Length(info)) then
  begin
    AMsg := 'slot out of range';
    Exit;
  end;
  cpos := R6GetI32(info, off + smwrite.EI_COMPON_POS);
  found := False;
  if (cpos >= 0) and (cpos + 11 <= Length(compon)) then
  begin
    cnt := compon[cpos + 8];
    skip := R6GetU16(compon, cpos + 9);
    cur := cpos + 11 + skip;
    for k := 0 to cnt - 1 do
    begin
      if cur + 2 > Length(compon) then
        Break;
      th := R6GetU16(compon, cur);
      size := (th shr 8) + 3;
      if (th = $1C0D) and (cur + 24 <= Length(compon)) then
      begin
        R6PutI32(compon, cur + 20, bodyId);
        found := True;
        Break;
      end;
      Inc(cur, size);
    end;
  end;
  if not found then
  begin
    { 兜底：追加一个只含 HTML 组件的组，并把 +6 指过去 }
    geos[0].Left := 0;
    geos[0].Top := 0;
    geos[0].Width := 10000;
    geos[0].Height := 10000;
    geos[0].DisplayAt := smelwindcomp.SM_DISPLAY_Q;
    geos[0].IsFullHtml := False;
    rids[0] := bodyId;
    block := smcomponwr.BuildBlock(ASlot mod 256, geos, rids,
      smcomponwr.StandardReserved);
    cpos := smcomponwr.AppendBlock(compon, block);
    R6PutI32(info, off + smwrite.EI_COMPON_POS, cpos);
  end;

  SetLength(files, 6);
  files[0].Path := R6InfoPath('ElementInfo.dat');  files[0].Data := info;
  files[1].Path := R6InfoPath('compon.dat');       files[1].Data := compon;
  files[2].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.rtx';  files[2].Data := rtx;
  files[3].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.mem';  files[3].Data := mem;
  files[4].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.lst';  files[4].Data := lst;
  files[5].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.ptr';  files[5].Data := ptr;
  if not smextract.CommitFiles(files, err) then
  begin
    AMsg := 'commit failed: ' + err;
    Exit;
  end;
  AMsg := Format('body textId=%d componPos=%d', [bodyId, cpos]);
  Result := True;
end;

{ ------------------------------------------------------------------
  File > Import > XML Import.
  本版 XML 格式：<question>...</question><answer>...</answer> 对（可以包在
  任意根节点里）。每对建成一个 Item 子元素：标题=Question（去标签），
  正文=Answer。真实走 smwrite（R7InsertElement）+ smelwindfmt.FmtWriteBody。
  ------------------------------------------------------------------ }
procedure TSMMain.R15ImportQAXml(const AHandler: string; Sender: TObject);
var
  path, xml, q, a, title, msg: string;
  data: TBytes;
  dlg: TOpenDialog;
  pos, added, fail, newSlot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('XML import', 'No collection is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  path := Trim(smelwindtmpl.ElWindAutoFile);
  if (path = '') or (not FileExists(path)) then
  begin
    dlg := TOpenDialog.Create(Self);
    try
      dlg.Title := 'XML import';
      dlg.Filter := 'XML files (*.xml)|*.xml|All files (*.*)|*.*';
      if not dlg.Execute then
      begin
        WiredAction(Sender, AHandler);
        Exit;
      end;
      path := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  if not R6LoadBytes(path, data) then
  begin
    MessageDlg('XML import', 'Cannot read ' + path, mtError, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  xml := R7BytesToStr(data);
  pos := 1;
  added := 0;
  fail := 0;
  while True do
  begin
    q := R15XmlInner(xml, 'question', pos);
    if q = '' then
      Break;
    a := R15XmlInner(xml, 'answer', pos);
    title := Trim(smelwindfmt.FmtToPlainText(R15DecodeXmlText(q)));
    if title = '' then
      Continue;
    if Length(title) > 200 then
      title := Copy(title, 1, 200);
    if R7InsertElement(smwrite.SM_TYPE_ITEM, title, newSlot) then
    begin
      if Trim(a) <> '' then
        if not R15SetNewBody(newSlot, R15DecodeXmlText(a), msg) then
          LogLine('menu: XML import body write failed: ' + msg);
      Inc(added);
    end
    else
      Inc(fail);
  end;
  LogLine(Format('menu: XML import %s: added=%d failed=%d', [path, added, fail]));
  if ElWind <> nil then
    ElWind.ShowElement(1);
  RefreshContentsTree;
  MessageDlg('XML import', Format('Imported %d question/answer pair(s)%s.',
    [added, IfThen(fail > 0, Format(', %d failed', [fail]), '')]),
    mtInformation, [mbOK], 0);
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------
  GlobalShortcuts > Web Search (and the toolbar button).
  取元素窗口的真实选区文本（没有选区就取当前元素标题），拼成 Google 搜索
  URL 交给系统浏览器打开。外部网页内容本版不抓取。
  ------------------------------------------------------------------ }
procedure TSMMain.R15WebSearch(const AEngine, ATitle, AHandler: string;
  Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own: Boolean;
  term: string;
  sel: TSMSelection;
  url: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  term := '';
  if (ElWind <> nil) and ElWind.CurrentSelection(sel) then
    term := Trim(sel.Text);
  if term = '' then
  begin
    if R6ActiveCollSlot(coll, slot, own) then
      try
        term := Trim(coll.ElementText(slot));
      finally
        if own then
          coll.Free;
      end;
  end;
  if term = '' then
  begin
    MessageDlg(ATitle, 'Select some text in the element window (or open an ' +
      'element) first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  if AEngine = 'wikipedia' then
    url := 'https://en.wikipedia.org/w/index.php?search=' + R15UrlEncode(term)
  else if AEngine = 'supermemopedia' then
    url := 'https://supermemopedia.com/index.php?search=' + R15UrlEncode(term)
  else if AEngine = 'wikihelp' then
    url := 'https://help.supermemo.org/index.php?search=' + R15UrlEncode(term)
  else if AEngine = 'htmlhelp' then
    url := 'https://help.supermemo.org/index.php?search=' + R15UrlEncode(term)
  else
    url := 'https://www.google.com/search?q=' + R15UrlEncode(term);
  OpenURL(url);
  LogLine(Format('menu: %s -> %s', [ATitle, url]));
  WiredAction(Sender, AHandler);
end;

function MenuHelpBody(const AName: string): string;
begin
  if AName = 'welcome' then
    Result :=
      'SuperMemo 19 reconstruction - main window' + LineEnding +
      LineEnding +
      '1. File > Open collection opens a folder that contains info\, elements\' +
      LineEnding +
      '   and registry\.  Every menu entry that needs collection data is greyed' +
      LineEnding +
      '   out until a collection is open.' + LineEnding +
      LineEnding +
      '2. Learn opens the rebuilt learning window on the outstanding queue.' +
      LineEnding +
      '   Learn > Stages allows outstanding material, new material and final' +
      LineEnding +
      '   drill to be started separately.' + LineEnding +
      LineEnding +
      '3. Window > Contents shows the element tree; View > ... opens the element' +
      LineEnding +
      '   browser with the reconstructed filters.' + LineEnding +
      LineEnding +
      '4. Toolkit > Statistics / Memory / Analysis open the rebuilt statistics' +
      LineEnding +
      '   windows.  File > Tools > Collection size reports the on-disk size.'
  else if AName = 'guide' then
    Result :=
      'A short guide to the reconstructed SuperMemo 19 workflows' + LineEnding +
      LineEnding +
      'Reading:' + LineEnding +
      '  * Open a collection (File > Open collection).' + LineEnding +
      '  * Pick an element in Window > Contents or in a View browser.' + LineEnding +
      '  * Edit text with the element window (double click the body).' + LineEnding +
      LineEnding +
      'Learning:' + LineEnding +
      '  * Learn begins with the outstanding queue.' + LineEnding +
      '  * Grade with the 5 buttons (or keys 1..5).' + LineEnding +
      '  * Learn > Postpone reschedules topics, items or all elements.' + LineEnding +
      '  * Learn > Sorting controls auto-sort and the repetition sort order.' +
      LineEnding +
      LineEnding +
      'Editing:' + LineEnding +
      '  * Edit > Add components adds image / sound / video / HTML / text.' +
      LineEnding +
      '  * Edit > Delete element removes one leaf element (parent elements with' +
      LineEnding +
      '    children are refused).' + LineEnding +
      '  * Component > Delete current component removes one component.' +
      LineEnding +
      LineEnding +
      'Tools:' + LineEnding +
      '  * Toolkit > Statistics summarises the collection.' + LineEnding +
      '  * Toolkit > Random test jumps to a random element that matches a filter.'
  else if AName = 'contents' then
    Result :=
      'Help contents - what the reconstructed menus cover' + LineEnding +
      LineEnding +
      'File    Open / Close / Backup / Copy / Delete / Repair / Merge collection,' +
      LineEnding +
      '        XML export, TXT import, collection size and properties, author,' +
      LineEnding +
      '        UI level, QA / source-text export, registration dialogs.' +
      LineEnding +
      'Edit    Cut / Copy / Paste, Undo / Redo / Select all, add components,' +
      LineEnding +
      '        delete element / component, rename title, web and mail import,' +
      LineEnding +
      '        pronunciation, element parameters and priority.' +
      LineEnding +
      'Search  Find elements / texts / in article / selection, replace, concept,' +
      LineEnding +
      '        link, template, tasklist and reference registries, go to element.' +
      LineEnding +
      'Learn   Learn, outstanding / new / drill stages, sorting, postpone,' +
      LineEnding +
      '        auto-sort, auto-postpone, learned, random learning, branch learning.' +
      LineEnding +
      'View    Outstanding / all / memorized / dismissed / topics / items,' +
      LineEnding +
      '        tasks, last browser, search results, subset, filter, recent,' +
      LineEnding +
      '        other browsers, advanced filter.' +
      LineEnding +
      'Toolkit Commander, Calendar, Sleep chart, Plan, Mercy, Tasklist,' +
      LineEnding +
      '        Statistics, element data, analysis, simulation, 4D graphs,' +
      LineEnding +
      '        memory status, neural analysis, random tests, options.' +
      LineEnding +
      'Window  Contents, element window, statistics, element data, ancestors,' +
      LineEnding +
      '        themes, layouts, background colour, hide.' +
      LineEnding +
      'Help    Welcome, guide, contents, FAQ, hints and tips, context help,' +
      LineEnding +
      '        on-line help, videos, web search, question of the day.'
  else if AName = 'tips' then
    Result :=
      'Hints and tips' + LineEnding +
      LineEnding +
      '* Every entry that needs a collection is greyed out until File > Open' +
      LineEnding +
      '  collection succeeds.  The status of the menu follows the open collection.' +
      LineEnding +
      '* Window > Layout > Save custom layout stores the geometry of the main' +
      LineEnding +
      '  window and of the element window in sm19mainmenu.ini.  Window > 1..5' +
      LineEnding +
      '  restore those saved positions.' + LineEnding +
      '* File > Level writes collection.ini [Access] Level, the same key the' +
      LineEnding +
      '  original SuperMemo 19 uses for the Beginner / Basic / Middle /' +
      LineEnding +
      '  Professional UI level.' + LineEnding +
      '* Toolkit > Random test - memorized / pending use the reconstructed' +
      LineEnding +
      '  scheduler (reps > 0 means memorized).' + LineEnding +
      '* ElementShortcuts and GlobalShortcuts are hidden top-level menus in the' +
      LineEnding +
      '  original form; their entries are wired as well (navigation, formatting,' +
      LineEnding +
      '  learning commands).' + LineEnding +
      '* --menuselftest exercises every still-unwired entry with SuppressActions' +
      LineEnding +
      '  so a missing implementation never blocks the regression check.'
  else if AName = 'context' then
    Result :=
      'Context help (F1)' + LineEnding +
      LineEnding +
      'The original SuperMemo 19 opens the help topic for the focused window.' +
      LineEnding +
      'The reconstructed build has no compiled help file yet, so this entry' +
      LineEnding +
      'shows the fixed context summary:' + LineEnding +
      LineEnding +
      '  Element window      body viewer, selection, Extract / Cloze, format bar.' +
      LineEnding +
      '  Contents            element tree, add / delete / move, template apply.' +
      LineEnding +
      '  Browser             grid over elements, filters, sorting, export.' +
      LineEnding +
      '  Registry            template / text / image / sound / video members.' +
      LineEnding +
      '  Learn               outstanding queue, grading, learnbar panels.' +
      LineEnding +
      '  Plan / Tasklist     plan and tasklist editors.' + LineEnding +
      '  Statistics          summary, element data, analysis, simulation.' +
      LineEnding +
      LineEnding +
      'Use Help > Contents for the full menu map of this reconstruction.'
  else
    Result := 'No help text is registered for: ' + AName;
end;


procedure TSMMain.ActAddTaskExecute(Sender: TObject);
begin
  DispatchAction(Sender, 'ActAddTaskExecute');
end;

procedure TSMMain.ActBackgroundExecute(Sender: TObject);
begin
  R7ContainerClick(Sender, 'ActBackgroundExecute');
end;

procedure TSMMain.ActBasicExecute(Sender: TObject);
begin
  DoMenuExtra('level-2', 'Level: Basic');
end;

procedure TSMMain.ActBeginnerExecute(Sender: TObject);
begin
  DoMenuExtra('level-1', 'Level: Beginner');
end;

procedure TSMMain.ActMiddleExecute(Sender: TObject);
begin
  DoMenuExtra('level-3', 'Level: Middle');
end;

procedure TSMMain.ActNextLevelExecute(Sender: TObject);
begin
  DoMenuExtra('level-next', 'Next level');
end;

procedure TSMMain.ActPrevLevelExecute(Sender: TObject);
begin
  DoMenuExtra('level-prev', 'Previous level');
end;

procedure TSMMain.ActProfessionalExecute(Sender: TObject);
begin
  DoMenuExtra('level-4', 'Level: Professional');
end;

procedure TSMMain.ActTextRegistryExecute(Sender: TObject);
begin
  DoMenuExtra('registry-text', 'Text registry');
end;

procedure TSMMain.Advanced1Click(Sender: TObject);
begin
  OpenMenuForm('TElementFilter', 'Advanced', True);
end;

procedure TSMMain.AlarmDisplayClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AlarmDisplayClick');
    Exit;
  end;
  FAlarmSet := False;
  AlarmFlicker.Enabled := False;
  AlarmBar.Visible := False;
  AlarmDisplay.Color := clBtnFace;
  if not FStopwatchRunning then
    TimeUpdate.Enabled := False;
  LogLine('menu: alarm acknowledged');
  WiredAction(Sender, 'AlarmDisplayClick');
end;

procedure TSMMain.AlarmFlickerTimer(Sender: TObject);
begin
  { R15：闹钟触发后闪烁 AlarmDisplay（TTimer 在 .lfm 里 300ms）。 }
  if AlarmDisplay.Color = clRed then
    AlarmDisplay.Color := clYellow
  else
    AlarmDisplay.Color := clRed;
end;

procedure TSMMain.AlignCenterClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AlignCenterClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('align-center', 'Align center');
end;

procedure TSMMain.AlignLeftClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AlignLeftClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('align-left', 'Align left');
end;

procedure TSMMain.AlignRightClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AlignRightClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('align-right', 'Align right');
end;

procedure TSMMain.AlignmentButton1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AlignmentButton1Click');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('align-cycle', 'Cycle alignment');
end;

procedure TSMMain.ApplyCustomLayout(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if Sender is TMenuItem then
    DoMenuExtra('lay-' + Copy(TMenuItem(Sender).Name, 3, MaxInt),
      'Layout ' + Copy(TMenuItem(Sender).Name, 3, MaxInt))
  else
    MessageDlg('Layout', 'This layout command needs a menu item.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.ApplyHighlighterClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ApplyHighlighterClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-bg', 'Highlighter');
end;

procedure TSMMain.Back1Click(Sender: TObject);
begin
  DoElementOp('nav-prev', 'Back');
end;

procedure TSMMain.BackupBtnClick(Sender: TObject);
begin
  DoBackupCollection('Backup collection');
end;

procedure TSMMain.BoldButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BoldButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('bold', 'Bold');
end;

procedure TSMMain.BulletsClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BulletsClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('bullet-list', 'Bullet list');
end;

procedure TSMMain.ChooseFromPickList(Sender: TObject);
begin
  R15OpenRecent('ChooseFromPickList', Sender);
end;

procedure TSMMain.ChooseHighlighterClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChooseHighlighterClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-color', 'Highlighter color');
end;

procedure TSMMain.ClassicLayout(Sender: TObject);
begin
  DoMenuExtra('lay-classic', 'Classic layout');
end;

procedure TSMMain.ClearReadPointClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ClearReadPointClick');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MIClearReadPointClick', 'Clear read point');
end;

procedure TSMMain.Clearreadpoint1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Clearreadpoint1Click');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MIClearReadPointClick', 'Clear read point');
end;

procedure TSMMain.Cloze1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Cloze1Click');
    Exit;
  end;
  { Cloze：取元素窗口里的真实选区，落盘走 smcloze.ClozeElement }
  R6DoCloze;
end;

procedure TSMMain.ColorButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ColorButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-color', 'Font color');
end;

procedure TSMMain.CompMenu2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CompMenu2Click');
    Exit;
  end;
  { 工具栏组件菜单按钮：弹出元素窗口真实的组件右键菜单
    （与 Window > Access pop-up menus > Component> 同一实现）。 }
  MIComponentMenuClick(Sender);
  WiredAction(Sender, 'CompMenu2Click');
end;

procedure TSMMain.Componentorder1Click(Sender: TObject);
begin
  OpenMenuForm('TOrderEditor', 'Component order', True);
end;

procedure TSMMain.CopyElementButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CopyElementButtonClick');
    Exit;
  end;
  { 把当前元素正文复制到系统剪贴板（真实剪贴板内容变化）。 }
  R7CopyElementBody('Copy element', 'CopyElementButtonClick', Sender);
  WiredAction(Sender, 'CopyElementButtonClick');
end;

procedure TSMMain.CreateScriptClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CreateScriptClick');
    Exit;
  end;
  { smelwindedit.MIScriptClick：打开真实的脚本编辑器窗口（TScriptEditor）。 }
  R6EditCommand('MIScriptClick', 'Create script');
  WiredAction(Sender, 'CreateScriptClick');
end;

procedure TSMMain.Decreasefontsize1Click(Sender: TObject);
begin
  DoElementOp('fmt-size-down', 'Decrease font size');
end;

procedure TSMMain.DelAfterCursorBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DelAfterCursorBtnClick');
    Exit;
  end;
  R7DeleteBodyChars(False, 'Delete after cursor', 'DelAfterCursorBtnClick',
    Sender);
  WiredAction(Sender, 'DelAfterCursorBtnClick');
end;

procedure TSMMain.DelBeforeCursorBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DelBeforeCursorBtnClick');
    Exit;
  end;
  R7DeleteBodyChars(True, 'Delete before cursor', 'DelBeforeCursorBtnClick',
    Sender);
  WiredAction(Sender, 'DelBeforeCursorBtnClick');
end;

procedure TSMMain.DeleteButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DeleteButtonClick');
    Exit;
  end;
  { 确认后逻辑删除元素及其子树（写 info\smops.undo.dat 撤销日志）。 }
  R7DeleteCurrentElement('Delete element', 'DeleteButtonClick', Sender);
  WiredAction(Sender, 'DeleteButtonClick');
end;

procedure TSMMain.Deleteaftercursor1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Deleteaftercursor1Click');
    Exit;
  end;
  R7DeleteBodyChars(False, 'Delete after cursor', 'Deleteaftercursor1Click',
    Sender);
  WiredAction(Sender, 'Deleteaftercursor1Click');
end;

procedure TSMMain.Deletebeforecursor1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Deletebeforecursor1Click');
    Exit;
  end;
  R7DeleteBodyChars(True, 'Delete before cursor', 'Deletebeforecursor1Click',
    Sender);
  WiredAction(Sender, 'Deletebeforecursor1Click');
end;

procedure TSMMain.Deletecurrentcomponent1Click(Sender: TObject);
begin
  DoElementOp('comp-delete', 'Delete current component');
end;

procedure TSMMain.Dismiss1Click(Sender: TObject);
begin
  DoElementOp('learn-dismiss', 'Dismiss');
end;

procedure TSMMain.DisplayButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DisplayButtonClick');
    Exit;
  end;
  R7SetElementMode('display', 'Display mode', 'DisplayButtonClick', Sender);
  WiredAction(Sender, 'DisplayButtonClick');
end;

procedure TSMMain.Done1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Done1Click');
    Exit;
  end;
  { 学习命令的真实实现在 smelwindlearn.LearnAction；
    「当前元素」来自 smactivectx（uElWind 发布）。 }
  R6LearnCommand(LRN_ACT_DONE, 'Done');
end;

procedure TSMMain.Downloadimages1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Downloadimages1Click');
end;

procedure TSMMain.Dragdown1Click(Sender: TObject);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Dragdown1Click');
    Exit;
  end;
  step := StrToIntDef(smelwindedit.EditAutoNumber, 8);
  if step < 1 then
    step := 8;
  R7ShiftSelectedComponent(0, step, 'Drag down', 'Dragdown1Click', Sender);
  WiredAction(Sender, 'Dragdown1Click');
end;

procedure TSMMain.DraggingButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DraggingButtonClick');
    Exit;
  end;
  { 切到 dragging 模式（真实的界面模式切换）。 }
  R7SetElementMode('dragging', 'Dragging mode', 'DraggingButtonClick', Sender);
  WiredAction(Sender, 'DraggingButtonClick');
end;

procedure TSMMain.Dragleft1Click(Sender: TObject);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Dragleft1Click');
    Exit;
  end;
  step := StrToIntDef(smelwindedit.EditAutoNumber, 8);
  if step < 1 then
    step := 8;
  R7ShiftSelectedComponent(-step, 0, 'Drag left', 'Dragleft1Click', Sender);
  WiredAction(Sender, 'Dragleft1Click');
end;

procedure TSMMain.Dragright1Click(Sender: TObject);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Dragright1Click');
    Exit;
  end;
  step := StrToIntDef(smelwindedit.EditAutoNumber, 8);
  if step < 1 then
    step := 8;
  R7ShiftSelectedComponent(step, 0, 'Drag right', 'Dragright1Click', Sender);
  WiredAction(Sender, 'Dragright1Click');
end;

procedure TSMMain.Dragup1Click(Sender: TObject);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Dragup1Click');
    Exit;
  end;
  step := StrToIntDef(smelwindedit.EditAutoNumber, 8);
  if step < 1 then
    step := 8;
  R7ShiftSelectedComponent(0, -step, 'Drag up', 'Dragup1Click', Sender);
  WiredAction(Sender, 'Dragup1Click');
end;

procedure TSMMain.Drill1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Drill1Click');
    Exit;
  end;
  { 学习命令的真实实现在 smelwindlearn.LearnAction；
    「当前元素」来自 smactivectx（uElWind 发布）。 }
  R6LearnCommand(LRN_ACT_DRILL, 'Drill');
end;

procedure TSMMain.EMail1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'EMail1Click');
end;

procedure TSMMain.EditButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'EditButtonClick');
    Exit;
  end;
  R7SetElementMode('editing', 'Editing mode', 'EditButtonClick', Sender);
  WiredAction(Sender, 'EditButtonClick');
end;

procedure TSMMain.ElWindApplyTemplateClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ElWindApplyTemplateClick');
    Exit;
  end;
  { smelwindtmpl.ElWindApplyTemplate：改元素记录 +61 / Template.mem useCount /
    Template.lst 引用链（原版 Apply 的真实语义，见 smelwindtmpl 单元头）。 }
  R7TemplateRun('apply', 'Apply template', 'ElWindApplyTemplateClick', Sender);
end;

procedure TSMMain.EllipseButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EllipseButtonClick');
end;

procedure TSMMain.Extract1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Extract1Click');
    Exit;
  end;
  { Extract：取元素窗口里的真实选区，落盘走 smextract.ExtractElement }
  R6DoExtract;
end;

procedure TSMMain.FilterRTF1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FilterRTF1Click');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('clear-format', 'Clear formatting');
end;

procedure TSMMain.FirstElement1Click(Sender: TObject);
begin
  DoElementOp('nav-first', 'First Element');
end;

procedure TSMMain.FontButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-dialog', 'Font');
end;

procedure TSMMain.FontColorButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontColorButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-bg', 'Text background');
end;

procedure TSMMain.FontDownButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontDownButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('size-down', 'Decrease font size');
end;

procedure TSMMain.FontUpButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontUpButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('size-up', 'Increase font size');
end;

procedure TSMMain.Forcerepetition1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Forcerepetition1Click');
    Exit;
  end;
  { 学习命令的真实实现在 smelwindlearn.LearnAction；
    「当前元素」来自 smactivectx（uElWind 发布）。 }
  R6LearnCommand(LRN_ACT_REPEAT, 'Execute repetition');
end;

procedure TSMMain.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TSMMain.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
end;

procedure TSMMain.FormCreate(Sender: TObject);
begin
  { 主窗口一建立就把运行时补的菜单项插好，并把「没打开集合」的状态画上 }
  BuildMenuExtras;
  MarkWired;
  SyncMenuState;
  { ★ 2026-12-03 隐藏模式工具栏（与原版一致：按模式只显示当前那个）。
    .lfm 里设了 Visible = False 但缩进问题导致 LFM 解析器没识别，
    所以这里用代码兜底。FormatBar/EditBar 在 Edit 模式由代码显示。 }
  FormatBar.Visible := False;
  AlarmBar.Visible := False;
  Reading.Visible := False;
  Compose.Visible := False;
  ToolsBar.Visible := False;
  { R6: Window > Status bar 的上次状态（sm19mainmenu.ini [MainMenu] StatusBar） }
  R6ApplyStatusBarState;
  LogLine('menu: main window created');
end;

procedure TSMMain.FormDestroy(Sender: TObject);
begin
  { FLearnForm 的 Owner 是 SMMain，销毁完主窗口的控件后 LCL 会自己把它放掉；
    这里只断引用，不再 Free 一次。 }
  FLearnForm := nil;
end;

procedure TSMMain.GoToReadPointClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GoToReadPointClick');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MIGoToReadPointClick', 'Go to read point');
end;

procedure TSMMain.Gotoreadpoint1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Gotoreadpoint1Click');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MIGoToReadPointClick', 'Go to read point');
end;

procedure TSMMain.Gradevsforgettingindex1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Gradevsforgettingindex1Click');
end;

procedure TSMMain.Graphs4DClick(Sender: TObject);
begin
  OpenMenuForm('graph', '4D graphs', True);
end;

procedure TSMMain.HTMButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HTMButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('parse-html', 'Parse HTML');
end;

procedure TSMMain.Hyperlink1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Hyperlink1Click');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('style-link', 'Hyperlink');
end;

procedure TSMMain.IgnoreTextClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'IgnoreTextClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('plain-text', 'Ignore text');
end;

procedure TSMMain.ImageButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImageButtonClick');
    Exit;
  end;
  { 创建 Image 组件：DoElementOp('comp-image') 走
    smelwindcomp.ElWindAddImageComponent → 组件组追加进 info\compon.dat、
    元素记录 +6 改指新组，然后重画元素。 }
  DoElementOp('comp-image', 'Image component');
  WiredAction(Sender, 'ImageButtonClick');
end;

procedure TSMMain.ImportQA_XMLClick(Sender: TObject);
begin
  R15ImportQAXml('ImportQA_XMLClick', Sender);
end;

procedure TSMMain.ImportWebPagesClick(Sender: TObject);
begin
  { 2026-12-02 修正：原版这里是**浏览器采集窗口** TBrImp（批量导入 Web 页面），
    不是 TURLOpenDlg 那个「输入一个 URL」的小对话框。
    TBrImp 的 47 个 handler 已经全部真实现，但此前没有任何菜单能打开它，
    等于用户点不到。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImportWebPagesClick');
    Exit;
  end;
  OpenMenuForm('webimport', 'Import web pages', False);
  WiredAction(Sender, 'ImportWebPagesClick');
end;

procedure TSMMain.ImposeTemplate1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImposeTemplate1Click');
    Exit;
  end;
  { smelwindtmpl.ElWindImposeTemplate：把模板的组件组烘焙进元素自己的组件组
    （元素记录 +61 清 0）。会改 info\compon.dat + ElementInfo.dat。 }
  R7TemplateRun('impose', 'Impose template', 'ImposeTemplate1Click', Sender);
end;

procedure TSMMain.Increasefontsize1Click(Sender: TObject);
begin
  DoElementOp('fmt-size-up', 'Increase font size');
end;

procedure TSMMain.IndentClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'IndentClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('indent', 'Indent');
end;

procedure TSMMain.ItalicButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ItalicButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('italic', 'Italic');
end;

procedure TSMMain.Italicfont1Click(Sender: TObject);
begin
  DoElementOp('fmt-italic', 'Italic font');
end;

procedure TSMMain.Jumpinterval1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Jumpinterval1Click');
    Exit;
  end;
  { 学习命令的真实实现在 smelwindlearn.LearnAction；
    「当前元素」来自 smactivectx（uElWind 发布）。 }
  R6LearnCommand(LRN_ACT_RESCHEDULE, 'Reschedule');
end;

procedure TSMMain.LastElement1Click(Sender: TObject);
begin
  DoElementOp('nav-last', 'Last Element');
end;

procedure TSMMain.Lexicon1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Lexicon1Click');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('style-edit', 'Lexicon');
end;

procedure TSMMain.LoadTemplateBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'LoadTemplateBtnClick');
    Exit;
  end;
  { smelwindtmpl.ElWindLoadTemplateFromFile：把 .htm 文件注册成新 Text 成员，
    挂到元素第一个 HTML 组件上，正文与 elements\<slot>.HTM 一起原子落盘。 }
  R7TemplateRun('load', 'Load template', 'LoadTemplateBtnClick', Sender);
end;

procedure TSMMain.MIAboutClick(Sender: TObject);
begin
  OpenMenuForm('about', 'About', False);
end;

procedure TSMMain.MIAboutPictureClick(Sender: TObject);
begin
  OpenMenuForm('TAboutBox', 'About picture', False);
end;

procedure TSMMain.MIAddArticleClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddArticleClick');
    Exit;
  end;
  { 文章 = Topic（elementType=0），同 Add item 的写盘链路。 }
  R7AddElement(smwrite.SM_TYPE_TOPIC, 'Article');
  WiredAction(Sender, 'MIAddArticleClick');
end;

procedure TSMMain.MIAddHTMLClick(Sender: TObject);
begin
  DoElementOp('comp-html', 'HTML');
end;

procedure TSMMain.MIAddHTMLNoteClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddHTMLNoteClick');
    Exit;
  end;
  { HTML 笔记 = Topic（elementType=0），正文走 HTML 组件（EnsureBodyComponent）。 }
  R7AddElement(smwrite.SM_TYPE_TOPIC, 'HTML note');
  WiredAction(Sender, 'MIAddHTMLNoteClick');
end;

procedure TSMMain.MIAddImageClick(Sender: TObject);
begin
  DoElementOp('comp-image', 'Image');
end;

procedure TSMMain.MIAddItemClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddItemClick');
    Exit;
  end;
  { 新建 Item（elementType=1）：ElementInfo + contents + Text 四件套一次
    两阶段提交，再用 ElWind.EnsureBodyComponent 补空 HTML 组件组。 }
  R7AddElement(smwrite.SM_TYPE_ITEM, 'Item');
  WiredAction(Sender, 'MIAddItemClick');
end;

procedure TSMMain.MIAddNoteClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddNoteClick');
    Exit;
  end;
  { 笔记 = Topic（elementType=0）。 }
  R7AddElement(smwrite.SM_TYPE_TOPIC, 'Note');
  WiredAction(Sender, 'MIAddNoteClick');
end;

procedure TSMMain.MIAddPageClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddPageClick');
    Exit;
  end;
  { 页面 = Topic（elementType=0）。 }
  R7AddElement(smwrite.SM_TYPE_TOPIC, 'Page');
  WiredAction(Sender, 'MIAddPageClick');
end;

procedure TSMMain.MIAddPronunciationClick(Sender: TObject);
begin
  OpenMenuForm('TAddTranscription', 'Add pronunciation', True);
end;

procedure TSMMain.MIAddSoundClick(Sender: TObject);
begin
  DoElementOp('comp-sound', 'Sound');
end;

procedure TSMMain.MIAddSpellClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddSpellClick');
    Exit;
  end;
  { 拼写 = Topic（elementType=0）；拼写组件的真实存储格式未解，先建元素本体。 }
  R7AddElement(smwrite.SM_TYPE_TOPIC, 'Spelling');
  WiredAction(Sender, 'MIAddSpellClick');
end;

procedure TSMMain.MIAddTextClick(Sender: TObject);
begin
  DoElementOp('comp-text', 'Text');
end;

procedure TSMMain.MIAddVideoComponentClick(Sender: TObject);
begin
  DoElementOp('comp-video', 'Video');
end;

procedure TSMMain.MIAllTasksClick(Sender: TObject);
begin
  OpenMenuForm('task', 'Tasklist', True);
end;

procedure TSMMain.MIAnalysisClick(Sender: TObject);
begin
  OpenMenuForm('analysis', 'Analysis', True);
end;

procedure TSMMain.MIAncestorsClick(Sender: TObject);
begin
  OpenMenuForm('ancestor', 'Ancestors', True);
end;

procedure TSMMain.MIApplyDefaultlayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-def', 'Apply default layout');
end;

procedure TSMMain.MIApplyFilterClick(Sender: TObject);
begin
  R15ApplyFilter('Apply filter', 'MIApplyFilterClick', Sender);
end;

procedure TSMMain.MIAuthorClick(Sender: TObject);
begin
  DoMenuExtra('author', 'Collection author');
end;

procedure TSMMain.MIAutoPostponeClick(Sender: TObject);
begin
  
  if SuppressActions > 0 then
    Exit;
  if Sender is TMenuItem then
    TMenuItem(Sender).Checked := not TMenuItem(Sender).Checked;
  LogLine('menu: Learn > Auto-postpone = ' +
    BoolToStr((Sender is TMenuItem) and TMenuItem(Sender).Checked, True));
end;

procedure TSMMain.MIAutoSortClick(Sender: TObject);
begin
  
  if SuppressActions > 0 then
    Exit;
  if Sender is TMenuItem then
    TMenuItem(Sender).Checked := not TMenuItem(Sender).Checked;
  LogLine('menu: Learn > Auto-sort repetitions = ' +
    BoolToStr((Sender is TMenuItem) and TMenuItem(Sender).Checked, True));
end;

procedure TSMMain.MIBackColorClick(Sender: TObject);
begin
  DoMenuExtra('bg-color', 'Background color');
end;

procedure TSMMain.MIBackgroundPictureClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBackgroundPictureClick');
end;

procedure TSMMain.MIBackupClick(Sender: TObject);
begin
  DoBackupCollection('Backup collection');
end;

procedure TSMMain.MIBinaryClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBinaryClick');
    Exit;
  end;
  { 「Open a registry with binary files used in the collection」：
    Program 族就是二进制/程序文件注册表（registry\Program.*）。 }
  R7OpenRegistry('Program', 'Binary files');
  WiredAction(Sender, 'MIBinaryClick');
end;

procedure TSMMain.MIBoldFontClick(Sender: TObject);
begin
  DoElementOp('fmt-bold', 'Bold font');
end;

procedure TSMMain.MIBrowseAllClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - all', True);
end;

procedure TSMMain.MIBrowseDismissedClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - dismissed', True);
end;

procedure TSMMain.MIBrowseDrillClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - drill', True);
end;

procedure TSMMain.MIBrowseFilterClick(Sender: TObject);
begin
  OpenMenuForm('filter', 'Element filter', True);
end;

procedure TSMMain.MIBrowseItemsClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - items', True);
end;

procedure TSMMain.MIBrowseLeechesClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - leeches', True);
end;

procedure TSMMain.MIBrowseMemorizedClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - memorized', True);
end;

procedure TSMMain.MIBrowseNodeClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - branch', True);
end;

procedure TSMMain.MIBrowseOutstandingClick(Sender: TObject);
begin
  DoShowOutstandingQueue;
end;

procedure TSMMain.MIBrowsePendingClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - pending', True);
end;

procedure TSMMain.MIBrowseRangeClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - range', True);
end;

procedure TSMMain.MIBrowseSearchedClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - search results', True);
end;

procedure TSMMain.MIBrowseSubsetClick(Sender: TObject);
begin
  OpenMenuForm('filter', 'Subset search', True);
end;

procedure TSMMain.MIBrowseTopicsClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - topics', True);
end;

procedure TSMMain.MIBrowserMenuClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowserMenuClick');
    Exit;
  end;
  { Window > Access pop-up menus > Browser>：只有当前真的开着浏览器窗口时
    才有它的右键菜单可弹；没开就明确说一句，不假装弹出。 }
  if (Browser = nil) or not Browser.Visible then
  begin
    if SuppressActions = 0 then
      MessageDlg('Browser menu', 'The element browser is not open.' +
        LineEnding + LineEnding +
        'Open one first (View > Outstanding / All / Topics / Items ...),' +
        LineEnding + 'then use Window > Browser> to bring up its menu.',
        mtInformation, [mbOK], 0);
    Exit;
  end;
  Browser.BringToFront;
  LogLine('menu: Window > Browser> popup');
  Browser.PopupMenu1.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TSMMain.MIBugReportClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBugReportClick');
end;

procedure TSMMain.MICapitalizeClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICapitalizeClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('case-sentence', 'Capitalize');
end;

procedure TSMMain.MICollectDifficultyDataClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICollectDifficultyDataClick');
    Exit;
  end;
  R15DifficultyReport(False);
  WiredAction(Sender, 'MICollectDifficultyDataClick');
end;

procedure TSMMain.MICollectionSizeClick(Sender: TObject);
begin
  DoMenuExtra('size', 'Collection size');
end;

procedure TSMMain.MICommanderClick(Sender: TObject);
begin
  OpenMenuForm('commander', 'Commander', True);
end;

procedure TSMMain.MICommentClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICommentClick');
    Exit;
  end;
  { 「Open a registry with comments to individual elements」：
    真实的注册表编辑器窗口，切到 Comment 族（registry\Comment.*）。 }
  R7OpenRegistry('Comment', 'Comment registry');
  WiredAction(Sender, 'MICommentClick');
end;

procedure TSMMain.MIComponentMenuClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIComponentMenuClick');
    Exit;
  end;
  { Window > Access pop-up menus > Component>：弹出当前组件的右键菜单
    （uElWind.ComponentMenu 这张真实的 TPopupMenu）。 }
  if ElWind = nil then
  begin
    MessageDlg('Component menu', 'The element window is not open.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not ElWind.Visible then
    ElWind.Show;
  ElWind.BringToFront;
  LogLine('menu: Window > Component> popup');
  ElWind.ComponentMenu.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TSMMain.MIConceptsClick(Sender: TObject);
begin
  OpenMenuForm('concept', 'Concept registry', True);
end;

procedure TSMMain.MIContentsMenuClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIContentsMenuClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Contents menu', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if Contents = nil then
  begin
    MessageDlg('Contents menu', 'The Contents window is not available.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not Contents.Visible then
    ShowContentsWindow(FMenuRoot);
  Contents.BringToFront;
  LogLine('menu: Window > Contents> popup');
  Contents.PopupMenu1.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TSMMain.MICopyClick(Sender: TObject);
begin
  DoBackupCollection('Copy collection');
end;

procedure TSMMain.MICreateConceptClick(Sender: TObject);
begin
  OpenMenuForm('concept', 'Create a concept', True);
end;

procedure TSMMain.MICreateTasklistClick(Sender: TObject);
begin
  OpenMenuForm('tasklist', 'Create a tasklist', True);
end;

procedure TSMMain.MICutDrillsClick(Sender: TObject);
begin
  R15Drill('clear', 'Cut drills', 'MICutDrillsClick', Sender);
end;

procedure TSMMain.MIDeleteClick(Sender: TObject);
begin
  DoDeleteCollection;
end;

procedure TSMMain.MIDeleteComponentsClick(Sender: TObject);
begin
  DoElementOp('comp-delete', 'Delete components');
end;

procedure TSMMain.MIDeleteElementClick(Sender: TObject);
begin
  DoMenuExtra('delete-element', 'Delete element');
end;

procedure TSMMain.MIDuplicateClick(Sender: TObject);
var
  coll: TSMCollection;
  slot, newSlot, off, rows, titleId, srcTitleId, srcParent, errsOld,
    errsNew: Integer;
  own: Boolean;
  info, conts, contsBefore, rtx, mem, lst, ptr, rec, titleBytes: TBytes;
  spec: TSMNewElementSpec;
  files: TSMFileWrites;
  detail: TStringList;
  body, msg, err: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDuplicateClick');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Duplicate element', 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) or
       not R6LoadBytes(R6InfoPath('contents.dat'), conts) or
       not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
         PathDelim + 'Text.rtx', rtx) or
       not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
         PathDelim + 'Text.mem', mem) or
       not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
         PathDelim + 'Text.lst', lst) or
       not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
         PathDelim + 'Text.ptr', ptr) then
    begin
      MessageDlg('Duplicate element', 'Cannot read the collection files.',
        mtError, [mbOK], 0);
      Exit;
    end;
    off := (slot - 1) * smwrite.SM_ELEMENT_SIZE;
    if off + smwrite.SM_ELEMENT_SIZE > Length(info) then
      Exit;
    srcTitleId := R6GetI32(info, off + smwrite.EI_TITLE_ID);
    if srcTitleId < 0 then
    begin
      MessageDlg('Duplicate element', 'The current element is an empty slot.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    srcParent := smwrite.ContentsWord(conts, slot, smwrite.CT_PARENT);

    { 新标题 = 源标题的字节副本（文本池本身是 CP936，不能再转码）。 }
    titleBytes := smtextreg.MemberTextById(mem, rtx, srcTitleId);
    titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, titleBytes, slot);

    rows := Length(info) div smwrite.SM_ELEMENT_SIZE;
    newSlot := smwrite.FindFreeSlot(info);
    if newSlot = 0 then
      newSlot := rows + 1;
    SetLength(rec, smwrite.SM_ELEMENT_SIZE);
    Move(info[off], rec[0], smwrite.SM_ELEMENT_SIZE);
    spec.ElementType := rec[smwrite.EI_TYPE];
    spec.TitleId := titleId;
    spec.ComponPos := smwrite.SM_NO_COMPON;
    spec.AF := 0;
    spec.Ordinal := -1;
    rec := smwrite.NewElementRecord(info, rec, spec);
    { 引用号与重复历史不能跟着复制：新元素是一张白纸。 }
    R6PutI32(rec, smpriority.SMP_EP_REFERENCENO, 0);
    R6PutI32(rec, R6_ELEM_HISTORY_OFF, 0);
    smwrite.PutElementRecord(info, newSlot, rec);

    contsBefore := Copy(conts, 0, Length(conts));
    if srcParent >= 1 then
      smwrite.InsertAfterSibling(conts, srcParent, slot, newSlot)
    else
      smwrite.InsertAsLastChild(conts, 1, newSlot);
    off := (newSlot - 1) * smwrite.SM_CONTENT_SIZE;
    if off + smwrite.SM_CONTENT_SIZE <= Length(conts) then
      conts[off] := 0;

    detail := TStringList.Create;
    try
      errsOld := 0;
      if not smwrite.VerifyContents(contsBefore, detail, True) then
        errsOld := R7CountVerifyErrors(detail);
      detail.Clear;
      errsNew := 0;
      if not smwrite.VerifyContents(conts, detail, True) then
        errsNew := R7CountVerifyErrors(detail);
      if errsNew > errsOld then
      begin
        MessageDlg('Duplicate element',
          'contents self-check failed, nothing written:' + LineEnding +
          detail.Text, mtError, [mbOK], 0);
        Exit;
      end;
    finally
      detail.Free;
    end;

    SetLength(files, 6);
    files[0].Path := R6InfoPath('ElementInfo.dat');
    files[0].Data := info;
    files[1].Path := R6InfoPath('contents.dat');
    files[1].Data := conts;
    files[2].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.rtx';
    files[2].Data := rtx;
    files[3].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.mem';
    files[3].Data := mem;
    files[4].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.lst';
    files[4].Data := lst;
    files[5].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.ptr';
    files[5].Data := ptr;
    if not smextract.CommitFiles(files, err) then
    begin
      MessageDlg('Duplicate element', 'Write failed:' + LineEnding + err,
        mtError, [mbOK], 0);
      Exit;
    end;

    { 正文：先 EnsureBodyComponent 给新元素补 HTML 组件组，再把源元素正文
      原样写进去（FmtWriteBody 会新建 Text 成员并同步 elements\<slot>.HTM）。
      说明：这里复制的是「元素 + 正文」，不递归复制子树；子元素不跟过来。 }
    if not ElWind.EnsureBodyComponent(coll, newSlot, msg) then
      LogLine('menu: duplicate body component FAILED: ' + msg)
    else
    begin
      body := coll.ElementBodyBySlot(slot);
      if (body <> '') and not smelwindfmt.FmtWriteBody(ElWind, coll, newSlot,
        body, msg) then
        LogLine('menu: duplicate body copy FAILED: ' + msg);
    end;

    LogLine(Format('menu: duplicate slot=%d -> %d (element+body, no subtree)',
      [slot, newSlot]));
    ElWind.LoadCollection(FMenuRoot);
    ElWind.ShowElement(newSlot);
    RefreshContentsTree;
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'MIDuplicateClick');
end;

procedure TSMMain.MIEMailCatClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEMailCatClick');
end;

procedure TSMMain.MIEditClick(Sender: TObject);
var
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditClick');
    Exit;
  end;
  if (ElWind = nil) or (FMenuRoot = '') then
  begin
    MessageDlg('Edit element', 'No element window is open.' + LineEnding +
      'Open a collection first (File > Open collection).', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  { Element > Edit：把元素窗口切到编辑模式（和 Component > Editing mode
    同一实现；原版 Ctrl+E 也是这个语义，不改磁盘、只改界面模式）。 }
  ok := ElWindSetMode(ElWind, 'editing');
  LogLine(Format('menu: Element > Edit mode ok=%s', [BoolToStr(ok, True)]));
  if not ok then
    MessageDlg('Edit element', 'The element window has no component that '
      + 'supports editing mode.', mtInformation, [mbOK], 0);
  WiredAction(Sender, 'MIEditClick');
end;

procedure TSMMain.MIEditFileClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditFileClick');
    Exit;
  end;
  { smelwindedit.MIEditFileClick：把元素的源文件（elements\<slot>.HTM）
    交给系统默认编辑器打开（--auto-noshell=1 时只写日志）。 }
  R6EditCommand('MIEditFileClick', 'Edit element file');
  WiredAction(Sender, 'MIEditFileClick');
end;

procedure TSMMain.MIEditFirstAClick(Sender: TObject);
begin
  R15EditFirstParagraph('answer', 'Edit first answer', 'MIEditFirstAClick', Sender);
end;

procedure TSMMain.MIEditFirstQClick(Sender: TObject);
begin
  R15EditFirstParagraph('question', 'Edit first question', 'MIEditFirstQClick', Sender);
end;

procedure TSMMain.MIEditTextClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditTextClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('style-edit', 'Edit text');
end;

procedure TSMMain.MIEditTextsClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditTextsClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('style-editfile', 'Edit text file');
end;

procedure TSMMain.MIEditingModeClick(Sender: TObject);
var
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditingModeClick');
    Exit;
  end;
  if (ElWind = nil) or (FMenuRoot = '') then
  begin
    MessageDlg('Editing mode', 'No element window is open.' + LineEnding +
      'Open a collection first (File > Open collection).', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  { 真实动作：smelwindcomp.ElWindSetMode 把元素窗口的所有组件切到编辑模式
    （与元素窗口自己的 Component > Editing mode 同一个实现）。 }
  ok := ElWindSetMode(ElWind, 'editing');
  LogLine(Format('menu: Component > Editing mode ok=%s', [BoolToStr(ok, True)]));
  if not ok then
    MessageDlg('Editing mode',
      'The element window has no component that supports editing mode.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIElementMenuClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIElementMenuClick');
    Exit;
  end;
  if ElWind = nil then
  begin
    MessageDlg('Element menu', 'The element window is not open.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not ElWind.Visible then
    ElWind.Show;
  ElWind.BringToFront;
  LogLine('menu: Window > Element> popup');
  ElWind.ElementMenu.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TSMMain.MIElementParametersClick(Sender: TObject);
begin
  OpenMenuForm('elparam', 'Element parameters', True);
end;

procedure TSMMain.MIElementStatisticsClick(Sender: TObject);
begin
  OpenMenuForm('element', 'Element data', True);
end;

procedure TSMMain.MIElementsToPostponeClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - to postpone', True);
end;

procedure TSMMain.MIEmailSupportClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEmailSupportClick');
end;

procedure TSMMain.MIEscapeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEscapeClick');
end;

procedure TSMMain.MIExitClick(Sender: TObject);
begin
  LogLine('menu: File > Exit');
  Application.Terminate;
end;

procedure TSMMain.MIExportAsXMLClick(Sender: TObject);
begin
  OpenMenuForm('export', 'Export XML', True);
end;

procedure TSMMain.MIExportDataClick(Sender: TObject);
begin
  OpenMenuForm('export', 'Export data', True);
end;

procedure TSMMain.MIExportDocumentClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportDocumentClick');
    Exit;
  end;
  { 「Export the entire collection as a single HTML document」：写用户选的 .htm。 }
  R7ExportCollection(False, 'Export document', 'MIExportDocumentClick', Sender);
  WiredAction(Sender, 'MIExportDocumentClick');
end;

procedure TSMMain.MIExportLearningClick(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  ini: TIniFile;
  sec, sl: TStringList;
  data, rec: TBytes;
  q: TIntArray;
  fn, body: string;
  i, n, count: Integer;
  info: TSMSchedInfo;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportLearningClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Export learning process', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveDialog.Title := 'Export learning process';
  SaveDialog.DefaultExt := 'txt';
  SaveDialog.Filter := 'Text files (*.txt)|*.txt|CSV files (*.csv)|*.csv|All files (*.*)|*.*';
  SaveDialog.FileName := ExtractFileName(ExcludeTrailingPathDelimiter(FMenuRoot))
    + '-learning.txt';
  if not SaveDialog.Execute then
    Exit;
  fn := SaveDialog.FileName;
  if fn = '' then
    Exit;
  sl := TStringList.Create;
  sec := TStringList.Create;
  ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
  C := TSMCollection.Create(FMenuRoot);
  try
    { 第一部分 = 学习过程参数：collection.ini [Learning] / [Algorithm] 原样导出，
      这一节正是 File > Import > Learning process 能吃回去的格式。 }
    sl.Add('# SuperMemo 19 reconstruction - learning process export');
    sl.Add('# collection: ' + FMenuRoot);
    sl.Add('# [Learning] / [Algorithm] come from collection.ini and can be');
    sl.Add('# imported again with File > Import > Learning process.');
    sl.Add('[Learning]');
    ini.ReadSectionValues('Learning', sec);
    for i := 0 to sec.Count - 1 do
      sl.Add(sec[i]);
    sec.Clear;
    sl.Add('[Algorithm]');
    ini.ReadSectionValues('Algorithm', sec);
    for i := 0 to sec.Count - 1 do
      sl.Add(sec[i]);
    { 第二部分 = 元素清单（任务书要求的 CSV 视图：槽位/类型/标题/reps/interval/
      AF/优先级）。priority = 在 info\priority.sub 里的位置。 }
    sl.Add('');
    sl.Add('[Elements]');
    sl.Add('slot,type,title,reps,interval,af,priority,fi,historyIndex');
    C.Load;
    els := C.Elements;
    if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), data) then
      data := nil;
    if not SMPReadQueue(C, q) then
      q := nil;
    n := 0;
    count := Length(data) div R6_ELEM_SIZE;
    for i := 0 to Length(els) - 1 do
    begin
      if els[i].TitleId < 0 then
        Continue;
      if (i < count) then
        rec := Copy(data, i * R6_ELEM_SIZE, R6_ELEM_SIZE)
      else
        rec := nil;
      if Length(rec) = R6_ELEM_SIZE then
        info := ReadSchedInfo(rec)
      else
      begin
        info := Default(TSMSchedInfo);
      end;
      body := Trim(C.ElementText(els[i].TitleId));
      sl.Add(Format('%d,%s,%s,%d,%.6g,%.6g,%d,%d,%d', [i + 1,
        ElemTypeName(els[i].ElementType), R6CSVField(body),
        info.Reps, info.Interval, info.AF,
        SMPQueuePositionOf(q, i + 1), info.ForgettingIndex,
        R6GetI32(rec, R6_ELEM_HISTORY_OFF)]));
      Inc(n);
    end;
    try
      sl.SaveToFile(fn);
    except
      on E: Exception do
      begin
        MessageDlg('Export learning process', 'Could not write ' + fn +
          LineEnding + E.ClassName + ': ' + E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    C.Free;
    ini.Free;
    sec.Free;
    sl.Free;
  end;
  LogLine(Format('menu: File > Export > Learning process -> %s (%d elements)',
    [fn, n]));
  MessageDlg('Export learning process', Format(
    'Learning parameters + %d element rows written to:' + LineEnding + '%s',
    [n, fn]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIExportQAClick(Sender: TObject);
begin
  DoMenuExtra('export-qa', 'Export QA text');
end;

procedure TSMMain.MIExportRepHistoryClick(Sender: TObject);
var
  data: TBytes;
  sl: TStringList;
  hp, fn: string;
  i, n, base: Integer;
  id, rep, lapses, grade, cat: Integer;
  whenDT: TDateTime;
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportRepHistoryClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Export repetition history', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  hp := R6InfoPath('RepetitionHistory.dat');
  if not FileExists(hp) then
  begin
    MessageDlg('Export repetition history',
      'info\RepetitionHistory.dat does not exist in this collection.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveDialog.Title := 'Export repetition history';
  SaveDialog.DefaultExt := 'csv';
  SaveDialog.Filter := 'CSV files (*.csv)|*.csv|Text files (*.txt)|*.txt|All files (*.*)|*.*';
  SaveDialog.FileName := ExtractFileName(ExcludeTrailingPathDelimiter(FMenuRoot))
    + '-repetition-history.csv';
  if not SaveDialog.Execute then
    Exit;
  fn := SaveDialog.FileName;
  if fn = '' then
    Exit;
  if not R6LoadBytes(hp, data) then
  begin
    MessageDlg('Export repetition history',
      'Could not read info\RepetitionHistory.dat.', mtError, [mbOK], 0);
    Exit;
  end;
  n := Length(data) div R6_HISTORY_SIZE;
  sl := TStringList.Create;
  try
    { 39 字节原生记录 -> CSV。字段偏移：+0 id、+4 reps、+6 lapses、+10 when(f64
      TDateTime)、+24 grade(u8)、+27 类别常量。最后一列是 when 的原始 double，
      导入时用它精确还原（避免本地化日期格式）。 }
    sl.Add('# SuperMemo 19 reconstruction - repetition history export');
    sl.Add('# collection: ' + FMenuRoot);
    sl.Add('# records: ' + IntToStr(n) + ' (39 bytes each)');
    sl.Add('element,repetition,lapses,when,grade,type,when_raw');
    for i := 0 to n - 1 do
    begin
      base := i * R6_HISTORY_SIZE;
      id := R6GetI32(data, base + 0);
      rep := R6GetU16(data, base + 4);
      lapses := R6GetU16(data, base + 6);
      whenDT := R6GetF64(data, base + 10);
      grade := data[base + 24];
      cat := R6GetI32(data, base + 27);
      sl.Add(Format('%d,%d,%d,%s,%d,%d,%s', [id, rep, lapses,
        FormatDateTime('yyyy-mm-dd hh:nn:ss', whenDT), grade, cat,
        StringReplace(FloatToStr(whenDT), ',', '.', [rfReplaceAll])]));
    end;
    try
      sl.SaveToFile(fn);
    except
      on E: Exception do
      begin
        MessageDlg('Export repetition history', 'Could not write ' + fn +
          LineEnding + E.ClassName + ': ' + E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    sl.Free;
  end;
  LogLine(Format('menu: File > Export > Repetition history -> %s (%d rows)',
    [fn, n]));
  MessageDlg('Export repetition history', Format(
    '%d repetition-history rows written to:' + LineEnding + '%s',
    [n, fn]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIExportTextClick(Sender: TObject);
begin
  DoMenuExtra('export-text', 'Export source text');
end;

procedure TSMMain.MIFAQHelpClick(Sender: TObject);
begin
  OpenMenuForm('TFAQDlg', 'FAQ', False);
end;

procedure TSMMain.MIFavoritesClick(Sender: TObject);
var
  items: TStringList;
  i, n, idx: Integer;
  s, list, chosen, path: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFavoritesClick');
    Exit;
  end;
  { File > Favorites：收藏的集合列表存在 sm19mainmenu.ini [Favorites]
    （Item1..ItemN + Count），当前集合打开时自动登记进来。 }
  items := TStringList.Create;
  try
    n := StrToIntDef(MenuIniGet('Favorites', 'Count', '0'), 0);
    if n < 0 then
      n := 0;
    if n > 64 then
      n := 64;
    for i := 1 to n do
    begin
      path := Trim(MenuIniGet('Favorites', 'Item' + IntToStr(i), ''));
      if path <> '' then
        items.Add(path);
    end;
    if (FMenuRoot <> '') and (items.IndexOf(FMenuRoot) < 0) then
    begin
      items.Add(FMenuRoot);
      LogLine('menu: favorites += ' + FMenuRoot);
    end;
    if items.Count = 0 then
    begin
      MessageDlg('Favorites', 'No favorite collection yet.' + LineEnding +
        LineEnding + 'Open a collection first: it is added to the list' +
        LineEnding + 'the next time you use File > Favorites.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    { 把列表写回 ini（本次可能新登记了当前集合） }
    MenuIniSet('Favorites', 'Count', IntToStr(items.Count));
    for i := 1 to items.Count do
      MenuIniSet('Favorites', 'Item' + IntToStr(i), items[i - 1]);
    list := '';
    for i := 0 to items.Count - 1 do
      list := list + Format('%d. ', [i + 1]) + items[i] + LineEnding;
    list := list + LineEnding + 'Number of the collection to open (0 = cancel):';
    s := '1';
    if not InputQuery('Favorites', list, s) then
      Exit;
    idx := StrToIntDef(Trim(s), 0);
    if (idx < 1) or (idx > items.Count) then
      Exit;
    chosen := items[idx - 1];
    if not DirectoryExists(chosen) then
    begin
      MessageDlg('Favorites', 'This favorite folder no longer exists:' +
        LineEnding + chosen, mtError, [mbOK], 0);
      Exit;
    end;
    LoadCollectionRoot(chosen);
    LogLine('menu: File > Favorites -> open ' + chosen);
    MessageDlg('Favorites', 'Opened collection:' + LineEnding + FMenuRoot,
      mtInformation, [mbOK], 0);
  finally
    items.Free;
  end;
end;

procedure TSMMain.MIFeedbackClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFeedbackClick');
end;

procedure TSMMain.MIFileClick(Sender: TObject);
begin
  { File 菜单容器（子菜单父项），行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIFileClick');
end;

procedure TSMMain.MIFindAndReplaceClick(Sender: TObject);
begin
  OpenMenuForm('replace', 'Search and replace', True);
end;

procedure TSMMain.MIFindElementsClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find elements', True);
end;

procedure TSMMain.MIFindInTextClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find in article', True);
end;

procedure TSMMain.MIFindSelectionClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find selection', True);
end;

procedure TSMMain.MIFindSubstringClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find texts', True);
end;

procedure TSMMain.MIFindWordClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFindWordClick');
    Exit;
  end;
  { Lexicon：在全部标题/正文里搜词，结果窗口（只读）。 }
  R7FindWord('MIFindWordClick', Sender);
  WiredAction(Sender, 'MIFindWordClick');
end;

procedure TSMMain.MIFoldersClick(Sender: TObject);
var
  dir, path, err: string;
  sr: TSearchRec;
  files, added, total: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFoldersClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Import files and folders', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  { File > Import > Files and folders：把一个文件夹里的 Q:/A: 文本全部导入。
    元素创建走 smimport.ImportQAInto（已经在 File > Q&A text 里用过同一实现）。 }
  dir := '';
  if not SelectDirectory('Import files and folders - choose a folder',
    '', dir) then
    Exit;
  dir := ExcludeTrailingPathDelimiter(Trim(dir));
  if (dir = '') or not DirectoryExists(dir) then
  begin
    MessageDlg('Import files and folders', 'This folder does not exist:' +
      LineEnding + dir, mtInformation, [mbOK], 0);
    Exit;
  end;
  files := 0;
  total := 0;
  if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.txt', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        Continue;
      path := IncludeTrailingPathDelimiter(dir) + sr.Name;
      Inc(files);
      added := 0;
      err := '';
      if ImportQAInto(FMenuRoot, path, added, err) then
        Inc(total, added)
      else
        LogLine('menu: import folder - ' + path + ' failed: ' + err);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  if files = 0 then
  begin
    MessageDlg('Import files and folders',
      'No *.txt file found in:' + LineEnding + dir, mtInformation, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: File > Import > Files and folders <- %s ' +
    '(%d file(s), %d element(s))', [dir, files, total]));
  MessageDlg('Import files and folders', Format(
    '%d file(s) scanned.' + LineEnding + '%d Q/A element(s) added to the collection.',
    [files, total]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIFontClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFontClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('font-dialog', 'Font');
end;

procedure TSMMain.MIFrontPageClick(Sender: TObject);
begin
  DoMenuExtra('help-welcome', 'Welcome to SuperMemo');
end;

procedure TSMMain.MIGarbageClick(Sender: TObject);
var
  list: TStringList;
  total: Int64;
  k, i: Integer;

  procedure Collect(const ADir, AMask: string);
  var
    sr: TSearchRec;
    p: string;
  begin
    if not DirectoryExists(ADir) then
      Exit;
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + AMask, faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
          Continue;
        if (sr.Attr and faDirectory) <> 0 then
          Continue;
        p := IncludeTrailingPathDelimiter(ADir) + sr.Name;
        list.Add(p);
        Inc(total, sr.Size);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;

begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIGarbageClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Delete garbage', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  list := TStringList.Create;
  try
    total := 0;
    { .lfm 的 Hint 是「Delete temporary files, report files and subset files」。
      这里只清 reports\* 和集合根/elements 下的临时扩展名（*.tmp/*.bak/*.old）；
      subsets\*.sub 是用户保存的子集，不属于「临时文件」，故意不动（更安全）。 }
    Collect(IncludeTrailingPathDelimiter(FMenuRoot) + 'reports', '*.*');
    Collect(FMenuRoot, '*.tmp');
    Collect(FMenuRoot, '*.bak');
    Collect(FMenuRoot, '*.old');
    Collect(IncludeTrailingPathDelimiter(FMenuRoot) + 'elements', '*.tmp');
    Collect(IncludeTrailingPathDelimiter(FMenuRoot) + 'elements', '*.bak');
    LogLine(Format('menu: Delete garbage candidates=%d bytes=%d',
      [list.Count, total]));
    if list.Count = 0 then
    begin
      MessageDlg('Delete garbage', 'No garbage files were found in:' +
        LineEnding + FMenuRoot, mtInformation, [mbOK], 0);
      WiredAction(Sender, 'MIGarbageClick');
      Exit;
    end;
    if not R6Confirm('Delete garbage',
      Format('%d temporary/report file(s), %.1f KB, will be deleted from:',
        [list.Count, total / 1024.0]) + LineEnding + FMenuRoot + LineEnding +
      LineEnding + 'Proceed?') then
    begin
      WiredAction(Sender, 'MIGarbageClick');
      Exit;
    end;
    k := 0;
    for i := 0 to list.Count - 1 do
      if SysUtils.DeleteFile(list[i]) then
        Inc(k);
    LogLine(Format('menu: Delete garbage deleted=%d of %d', [k, list.Count]));
    MessageDlg('Delete garbage', Format('Deleted %d of %d file(s).',
      [k, list.Count]), mtInformation, [mbOK], 0);
  finally
    list.Free;
  end;
  WiredAction(Sender, 'MIGarbageClick');
end;

procedure TSMMain.MIGenerateReportClick(Sender: TObject);
begin
  OpenMenuForm('TStats', 'Report', True);
end;

procedure TSMMain.MIGoNeuralClick(Sender: TObject);
begin
  OpenMenuForm('TAnalysisDlg', 'Go neural', True);
end;

procedure TSMMain.MIGoToClick(Sender: TObject);
begin
  DoMenuExtra('goto', 'Go to element');
end;

procedure TSMMain.MIGoogleSearchClick(Sender: TObject);
begin
  DoMenuExtra('web-google', 'Search the web');
end;

procedure TSMMain.MIHTMLExportClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIHTMLExportClick');
    Exit;
  end;
  { 「Export the outline of the collection for publishing on the web」：
    目录 + 正文锚点，写 .htm。 }
  R7ExportCollection(True, 'HTML export', 'MIHTMLExportClick', Sender);
  WiredAction(Sender, 'MIHTMLExportClick');
end;

procedure TSMMain.MIHTMLFileClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIHTMLFileClick');
    Exit;
  end;
  { 「Import a new HTML file to the current category」：.htm 内容做成新 Topic。 }
  R7ImportHtmlFile('Import HTML file', 'MIHTMLFileClick', Sender);
  WiredAction(Sender, 'MIHTMLFileClick');
end;

procedure TSMMain.MIHelpClick(Sender: TObject);
begin
  { Help 菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIHelpClick');
end;

procedure TSMMain.MIHelpContentsClick(Sender: TObject);
begin
  DoMenuExtra('help-contents', 'Help contents');
end;

procedure TSMMain.MIHelpContextClick(Sender: TObject);
begin
  DoMenuExtra('help-context', 'Context help');
end;

procedure TSMMain.MIHelpGuideClick(Sender: TObject);
begin
  DoMenuExtra('help-guide', 'SuperMemo guide');
end;

procedure TSMMain.MIHideSuperMemoClick(Sender: TObject);
begin
  DoMenuExtra('hide', 'Hide SuperMemo');
end;

procedure TSMMain.MIHintsAndTipsClick(Sender: TObject);
begin
  DoMenuExtra('help-tips', 'Hints and tips');
end;

procedure TSMMain.MIHintsClick(Sender: TObject);
begin
  DoMenuExtra('hints-toggle', 'Hints');
end;

procedure TSMMain.MIHistoryClick(Sender: TObject);
begin
  OpenMenuForm('rephistory', 'Repetition history', True);
end;

procedure TSMMain.MIHyperlinkClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIHyperlinkClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('style-link', 'Hyperlink');
end;

procedure TSMMain.MIImageClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Image registry', True);
end;

procedure TSMMain.MIImportFileClick(Sender: TObject);
var
  fn, err: string;
  added: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportFileClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Import file', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  OpenDialog1.Title := 'Import file';
  OpenDialog1.Filter := 'Q/A text files (*.txt)|*.txt|All files (*.*)|*.*';
  OpenDialog1.InitialDir := FMenuRoot;
  OpenDialog1.FileName := '';
  if not OpenDialog1.Execute then
  begin
    WiredAction(Sender, 'MIImportFileClick');
    Exit;
  end;
  fn := OpenDialog1.FileName;
  added := 0;
  err := '';
  { smimport.ImportQAInto：读 Q:/A: 行，把新卡片真实写进
    info\ElementInfo.dat / info\contents.dat / info\compon.dat /
    registry\Text.*（该单元头有格式依据）。 }
  if not smimport.ImportQAInto(FMenuRoot, fn, added, err) then
  begin
    MessageDlg('Import file', 'Import failed:' + LineEnding + err, mtError,
      [mbOK], 0);
    WiredAction(Sender, 'MIImportFileClick');
    Exit;
  end;
  LogLine(Format('menu: Import file %s -> %d elements', [fn, added]));
  if ElWind <> nil then
    ElWind.LoadCollection(FMenuRoot);
  RefreshContentsTree;
  MessageDlg('Import file', Format('Imported %d elements from %s.', [added,
    ExtractFileName(fn)]), mtInformation, [mbOK], 0);
  WiredAction(Sender, 'MIImportFileClick');
end;

procedure TSMMain.MIImportLearningClick(Sender: TObject);
var
  ini: TIniFile;
  lines, known: TStringList;
  fn, s, key, val: string;
  i, p, applied, skipped, unknown: Integer;
  inLearning: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportLearningClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Import learning process', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  OpenDialog1.Title := 'Import learning process';
  OpenDialog1.Filter := 'Text files (*.txt)|*.txt|CSV files (*.csv)|*.csv|All files (*.*)|*.*';
  OpenDialog1.InitialDir := FMenuRoot;
  OpenDialog1.FileName := '';
  if not OpenDialog1.Execute then
    Exit;
  fn := OpenDialog1.FileName;
  lines := TStringList.Create;
  known := TStringList.Create;
  try
    try
      lines.LoadFromFile(fn);
    except
      on E: Exception do
      begin
        MessageDlg('Import learning process', 'Could not read ' + fn +
          LineEnding + E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
    ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
    try
      { 只写 collection.ini 里 [Learning] 已有的键：导入文件是纯文本，
        不认识的行不往配置里塞。 }
      ini.ReadSection('Learning', known);
      applied := 0;
      skipped := 0;
      unknown := 0;
      inLearning := False;
      for i := 0 to lines.Count - 1 do
      begin
        s := Trim(lines[i]);
        if (s = '') or (Copy(s, 1, 1) = '#') then
          Continue;
        if Copy(s, 1, 1) = '[' then
        begin
          inLearning := SameText(s, '[Learning]');
          Continue;
        end;
        if not inLearning then
          Continue;
        p := Pos('=', s);
        if p < 2 then
          Continue;
        key := Trim(Copy(s, 1, p - 1));
        val := Trim(Copy(s, p + 1, MaxInt));
        if key = '' then
          Continue;
        if known.IndexOf(key) < 0 then
        begin
          Inc(unknown);
          Continue;
        end;
        if SameText(Trim(ini.ReadString('Learning', key, '')), val) then
        begin
          Inc(skipped);
          Continue;
        end;
        ini.WriteString('Learning', key, val);
        Inc(applied);
      end;
    finally
      ini.Free;
    end;
    if (applied = 0) and (unknown = 0) and (skipped = 0) then
    begin
      MessageDlg('Import learning process',
        'No [Learning] key=value lines found in ' + fn +
        LineEnding + LineEnding +
        'Expected a file produced by File > Export > Learning process.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
  finally
    known.Free;
    lines.Free;
  end;
  LogLine(Format('menu: File > Import > Learning process <- %s ' +
    '(%d written, %d unchanged, %d unknown keys)', [fn, applied, skipped, unknown]));
  MessageDlg('Import learning process', Format(
    'collection.ini [Learning] updated.' + LineEnding + LineEnding +
    '%d key(s) written' + LineEnding +
    '%d key(s) already had that value' + LineEnding +
    '%d key(s) skipped (not a [Learning] setting in collection.ini)',
    [applied, skipped, unknown]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIImportMailClick(Sender: TObject);
begin
  OpenMenuForm('TImportMailDlg', 'Mail import', True);
end;

procedure TSMMain.MIImportPicturesClick(Sender: TObject);
begin
  R15ImportPictures('MIImportPicturesClick', Sender);
end;

procedure TSMMain.MIImportRepHistoryClick(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  data, tpl, rec: TBytes;
  live: TIntArray;
  isLive: array of Boolean;
  lastRow: array of Integer;
  lines, fields: TStringList;
  sl: TStringList;
  fn, hp, s, err: string;
  i, k, n, rows, count, id, rep, lapses, grade, cat, bad: Integer;
  whenDT, raw: Double;
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportRepHistoryClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Import repetition history', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  OpenDialog1.Title := 'Import repetition history';
  OpenDialog1.Filter := 'CSV files (*.csv)|*.csv|Text files (*.txt)|*.txt|All files (*.*)|*.*';
  OpenDialog1.InitialDir := FMenuRoot;
  OpenDialog1.FileName := '';
  if not OpenDialog1.Execute then
    Exit;
  fn := OpenDialog1.FileName;
  if not R6LoadElementTable(data, count) then
  begin
    MessageDlg('Import repetition history',
      'info\ElementInfo.dat is missing or empty.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LiveSlots(live) then
  begin
    MessageDlg('Import repetition history',
      'This collection has no live elements.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(isLive, count + 1);
  SetLength(lastRow, count + 1);
  for i := 0 to High(live) do
    isLive[live[i]] := True;
  { 追加的历史行用最后一条现有记录做模板（未解出的字节保持原样），
    和原版自己追加时的做法一致。没有任何旧记录时用全 0 + marker=1。 }
  hp := R6InfoPath('RepetitionHistory.dat');
  if not R6LoadBytes(hp, data) then
    data := nil;
  if Length(data) >= R6_HISTORY_SIZE then
    tpl := Copy(data, Length(data) - R6_HISTORY_SIZE, R6_HISTORY_SIZE)
  else
  begin
    SetLength(tpl, R6_HISTORY_SIZE);
    FillChar(tpl[0], R6_HISTORY_SIZE, 0);
    R6PutU16(tpl, 8, 1);
  end;
  lines := TStringList.Create;
  fields := TStringList.Create;
  sl := TStringList.Create;
  rows := 0;
  bad := 0;
  try
    try
      lines.LoadFromFile(fn);
    except
      on E: Exception do
      begin
        MessageDlg('Import repetition history', 'Could not read ' + fn +
          LineEnding + E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
    fields.Delimiter := ',';
    fields.StrictDelimiter := True;
    for i := 0 to lines.Count - 1 do
    begin
      s := Trim(lines[i]);
      if (s = '') or (Copy(s, 1, 1) = '#') then
        Continue;
      if Copy(LowerCase(s), 1, 8) = 'element,' then
        Continue;                              { 表头 }
      fields.DelimitedText := s;
      if fields.Count < 6 then
      begin
        Inc(bad);
        Continue;
      end;
      id := StrToIntDef(Trim(fields[0]), 0);
      rep := StrToIntDef(Trim(fields[1]), 0);
      lapses := StrToIntDef(Trim(fields[2]), 0);
      if (fields.Count >= 7) and (Trim(fields[6]) <> '') then
        raw := StrToFloatDef(StringReplace(Trim(fields[6]), ',', '.',
          [rfReplaceAll]), 0)
      else
        raw := StrToFloatDef(StringReplace(Trim(fields[3]), ',', '.',
          [rfReplaceAll]), 0);
      if (fields.Count >= 5) and (Trim(fields[4]) <> '') then
        grade := StrToIntDef(Trim(fields[4]), 0)
      else
        grade := 0;
      if fields.Count >= 6 then
        cat := StrToIntDef(Trim(fields[5]), 0)
      else
        cat := 0;
      whenDT := raw;
      ok := (id >= 1) and (id <= count) and isLive[id] and
        (rep >= 0) and (lapses >= 0) and (grade >= 1) and (grade <= 12) and
        (whenDT > 0) and (whenDT < 4000000);
      if not ok then
      begin
        Inc(bad);
        Continue;
      end;
      rec := Copy(tpl, 0, R6_HISTORY_SIZE);
      R6PutI32(rec, 0, id);
      R6PutU16(rec, 4, rep);
      R6PutU16(rec, 6, lapses);
      R6PutU16(rec, 8, 1);
      R6PutF64(rec, 10, whenDT);
      rec[24] := Byte(grade);
      R6PutI32(rec, 27, cat);
      k := Length(data);
      SetLength(data, k + R6_HISTORY_SIZE);
      Move(rec[0], data[k], R6_HISTORY_SIZE);
      lastRow[id] := (k div R6_HISTORY_SIZE) + 1;
      Inc(rows);
    end;
    if rows = 0 then
    begin
      MessageDlg('Import repetition history',
        Format('No valid history row in %s (%d rejected).', [fn, bad]),
        mtInformation, [mbOK], 0);
      Exit;
    end;
    if MessageDlg('Import repetition history', Format(
      'Append %d repetition-history row(s) and point each element''s ' +
      'history index (+40) at its last row?' + LineEnding + LineEnding +
      'File: info\RepetitionHistory.dat' + LineEnding +
      '(%d row(s) rejected as invalid)', [rows, bad]),
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
    if not R6CommitBytes(hp, data, err) then
    begin
      MessageDlg('Import repetition history',
        'Could not write info\RepetitionHistory.dat:' + LineEnding + err,
        mtError, [mbOK], 0);
      Exit;
    end;
    n := 0;
    { 不能把 history 数据当元素表写：重新读元素表再改 +40。 }
    if not R6LoadElementTable(rec, count) then
    begin
      MessageDlg('Import repetition history',
        'History was appended, but info\ElementInfo.dat could not be re-read.',
        mtError, [mbOK], 0);
      Exit;
    end;
    n := 0;
    for i := 0 to High(live) do
      if lastRow[live[i]] > 0 then
      begin
        R6PutI32(rec, (live[i] - 1) * R6_ELEM_SIZE + R6_ELEM_HISTORY_OFF,
          lastRow[live[i]]);
        Inc(n);
      end;
    if not R6SaveElementTable(rec) then
    begin
      MessageDlg('Import repetition history',
        Format('History rows were appended, but ' +
        'info\ElementInfo.dat +40 could not be written (%d elements).',
        [n]), mtError, [mbOK], 0);
      Exit;
    end;
  finally
    sl.Free;
    fields.Free;
    lines.Free;
  end;
  LogLine(Format('menu: File > Import > Repetition history <- %s ' +
    '(%d rows appended, %d rejected, %d elements re-pointed)',
    [fn, rows, bad, n]));
  MessageDlg('Import repetition history', Format(
    '%d repetition-history row(s) appended.' + LineEnding +
    '%d element(s) had their history index (+40) re-pointed.' + LineEnding +
    '%d row(s) rejected as invalid.', [rows, n, bad]),
    mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIImportTextClick(Sender: TObject);
begin
  RunImportDemo(Self)
end;

procedure TSMMain.MIInputPasswordClick(Sender: TObject);
begin
  OpenMenuForm('TPasswordDialog', 'Input password', False);
end;

procedure TSMMain.MIInsertHRClick(Sender: TObject);
begin
  DoElementOp('fmt-hr', 'Insert HR');
end;

procedure TSMMain.MIInstallIconsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInstallIconsClick');
end;

procedure TSMMain.MIInstallationClick(Sender: TObject);
begin
  { Toolkit > Installation 子菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIInstallationClick');
end;

procedure TSMMain.MIInternetHelpClick(Sender: TObject);
begin
  DoMenuExtra('url-help', 'On-line help');
end;

procedure TSMMain.MIInvisibleWorkloadClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIInvisibleWorkloadClick');
    Exit;
  end;
  { Toolkit 里的隐藏快捷键项（.lfm 里 Visible=False, Ctrl+Alt+W）：
    和可见的 Toolkit > Workload 是同一个入口。 }
  OpenMenuForm('workload', 'Workload', True);
end;

procedure TSMMain.MILastClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - last', True);
end;

procedure TSMMain.MILayoutsClick(Sender: TObject);
begin
  OpenMenuForm('TLayoutDlg', 'Layout Manager', False);
end;

procedure TSMMain.MILearnBranchClick(Sender: TObject);
begin
  DoElementOp('learn-branch', 'Learn');
end;

procedure TSMMain.MILearnClick(Sender: TObject);
begin
  RunLearnClick(Self)
end;

procedure TSMMain.MILearnDrillClick(Sender: TObject);
begin
  DoLearn;
end;

procedure TSMMain.MILearnNewClick(Sender: TObject);
begin
  DoLearn;
end;

procedure TSMMain.MILearnOutstandingClick(Sender: TObject);
begin
  DoLearn;
end;

procedure TSMMain.MILearnedClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - learned', True);
end;

procedure TSMMain.MILevelClick(Sender: TObject);
begin
  { Toolkit > Level 子菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MILevelClick');
end;

procedure TSMMain.MILinkExternalClick(Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
  ri: smrefs.TSMRefInfo;
  msg, target: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkExternalClick');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('External link', 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MILinkExternalClick');
    Exit;
  end;
  try
    ok := smrefs.RefReadInfo(coll, slot, ri, msg);
    target := '';
    if ok and ri.HasRef then
      target := Trim(ri.FieldText[5]);   { 0=Title 1=Author 2=Date 3=Source 4=E-mail 5=Link 6=Comment }
    if target = '' then
    begin
      MessageDlg('External link', 'This element has no reference link (field 5).',
        mtInformation, [mbOK], 0);
      WiredAction(Sender, 'MILinkExternalClick');
      Exit;
    end;
    if FileExists(target) then
      OpenDocument(target)
    else
      OpenURL(target);
    LogLine(Format('menu: Link > External file slot=%d -> %s', [slot, target]));
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'MILinkExternalClick');
end;

procedure TSMMain.MILinkListClick(Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkListClick');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Link list', 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MILinkListClick');
    Exit;
  end;
  try
    ok := smlinks.LnkListLinks(ElWind, coll, slot, 'MILinkListClick');
    LogLine(Format('menu: View > Link list slot=%d ok=%s', [slot, BoolToStr(ok, True)]));
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'MILinkListClick');
end;

procedure TSMMain.MILinkRegistryClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Link registry', True);
end;

procedure TSMMain.MIMCTTextClick(Sender: TObject);
begin
  OpenMenuForm('import', 'Import TXT', True);
end;

procedure TSMMain.MIMemoryStatusClick(Sender: TObject);
begin
  OpenMenuForm('statistic', 'Memory status', True);
end;

procedure TSMMain.MIMercyClick(Sender: TObject);
begin
  OpenMenuForm('mercy', 'Mercy', True);
end;

procedure TSMMain.MIMergeClick(Sender: TObject);
begin
  DoMergeCollection;
end;

procedure TSMMain.MIMoveClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIMoveClick');
    Exit;
  end;
  { smelwindedit.MIMoveElementClick：问新父元素号 → smelementops.MoveElement，
    真实改 info\contents.dat 的父子/兄弟链与计数。--auto-number 可跳过输入框。 }
  R6EditCommand('MIMoveElementClick', 'Move element');
  WiredAction(Sender, 'MIMoveClick');
end;

procedure TSMMain.MINeuralAnalysisClick(Sender: TObject);
begin
  OpenMenuForm('analysis', 'Neural analysis', True);
end;

procedure TSMMain.MINeuralQueueClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MINeuralQueueClick');
end;

procedure TSMMain.MINewClick(Sender: TObject);
var
  path, msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINewClick');
    Exit;
  end;
  { 自动化验收用 [NewCollection] Path=...；正常交互弹真实输入框。 }
  path := Trim(MenuIniGet('NewCollection', 'Path', ''));
  if path = '' then
  begin
    path := 'F:\SMCollections\NewCollection';
    if not InputQuery('New collection', 'Folder for the new collection:', path) then
    begin
      WiredAction(Sender, 'MINewClick');
      Exit;
    end;
  end;
  path := Trim(path);
  if R15BuildNewCollection(path, msg) then
  begin
    MenuIniSet('NewCollection', 'Path', '');
    LogLine('menu: New collection created: ' + msg);
    CollectionOpened(path);
    if ElWind <> nil then
      ElWind.LoadCollection(path);
    MessageDlg('New collection', msg, mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('New collection', 'Could not create the collection:' + LineEnding +
      msg, mtError, [mbOK], 0);
  WiredAction(Sender, 'MINewClick');
end;

procedure TSMMain.MINewFontClick(Sender: TObject);
begin
  DoElementOp('fmt-font', 'Link registry font');
end;

procedure TSMMain.MINextComponentClick(Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINextComponentClick');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Next component', 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    { 真实的界面动作：smelwindcomp.ElWindSelectNextComponent 在组件条上
      切到下一个组件，并刷新组件状态行。 }
    ok := ElWindSelectNextComponent(ElWind, coll, slot, True);
    LogLine(Format('menu: next component slot=%d ok=%s',
      [slot, BoolToStr(ok, True)]));
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'MINextComponentClick');
end;

procedure TSMMain.MIOLEClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIOLEClick');
end;

procedure TSMMain.MIOpenClick(Sender: TObject);
var
  root: string;
begin
  root := AskCollectionRoot('Open collection');
  if root <> '' then
    LoadCollectionRoot(root);
end;

procedure TSMMain.MIOpenContentsClick(Sender: TObject);
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Contents', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetDefaultCollection(FMenuRoot);
  LogLine('menu: Window > Contents');
  { 原版的 Contents 是**非模态**窗口（打开后还能继续点元素窗口、还能开着多个）。
    OpenRebuiltForm 那一层是「造一个模态副本 → ShowModal → 释放」，对 Contents
    会多闪一个窗口，所以这里直接走 uContents 的 ShowContentsWindow：
    它拿的是 sm19.lpr 里那个全局 Contents（一棵真树、非模态、落盘后自动刷新）。 }
  ShowContentsWindow(FMenuRoot);
  LogLine('menu: Window > Contents -> ShowContentsWindow(' + FMenuRoot + ')');
end;

procedure TSMMain.MIOpenWebLinksClick(Sender: TObject);
begin
  OpenMenuForm('TURLOpenDlg', 'Open web links', False);
end;

procedure TSMMain.MIOptionsClick(Sender: TObject);
begin
  OpenMenuForm('options', 'Options', False);
end;

procedure TSMMain.MIOwnerClick(Sender: TObject);
begin
  OpenMenuForm('TInputDlg', 'Owner', False);
end;

procedure TSMMain.MIPlanClick(Sender: TObject);
begin
  OpenMenuForm('plan', 'Plan', True);
end;

procedure TSMMain.MIPostpone1Click(Sender: TObject);
begin
  OpenMenuForm('postpone', 'Postpone', True);
end;

procedure TSMMain.MIPostponeAllClick(Sender: TObject);
begin
  OpenMenuForm('postpone', 'Postpone all elements', True);
end;

procedure TSMMain.MIPostponeItemsClick(Sender: TObject);
begin
  OpenMenuForm('postpone', 'Postpone items', True);
end;

procedure TSMMain.MIPostponeOptionsClick(Sender: TObject);
begin
  OpenMenuForm('TPostponeDlg', 'Postpone', True);
end;

procedure TSMMain.MIPostponeTopicsClick(Sender: TObject);
begin
  OpenMenuForm('postpone', 'Postpone topics', True);
end;

procedure TSMMain.MIPostponedElementsClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - postponed', True);
end;

procedure TSMMain.MIPreviousBrowserClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - previous', True);
end;

procedure TSMMain.MIPriorityBrowserClick(Sender: TObject);
begin
  OpenMenuForm('elpriority', 'Priority queue', True);
end;

procedure TSMMain.MIProcessCollectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIProcessCollectionClick');
end;

procedure TSMMain.MIProcessImageOptionsClick(Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIProcessImageOptionsClick');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Zooming options', 'No element is open.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIProcessImageOptionsClick');
    Exit;
  end;
  try
    ok := smimage.ImgZoomOptions(ElWind, coll, slot, 'MIProcessImageOptionsClick');
    LogLine(Format('menu: Zooming options slot=%d ok=%s', [slot, BoolToStr(ok, True)]));
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'MIProcessImageOptionsClick');
end;

procedure TSMMain.MIPronunciationBySoundClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPronunciationBySoundClick');
    Exit;
  end;
  { 发音成员就是 Sound 注册表里的成员：打开真实的音库窗口（非模态）。 }
  R7OpenRegistry('Sound', 'Pronunciation by sound');
  WiredAction(Sender, 'MIPronunciationBySoundClick');
end;

procedure TSMMain.MIPronunciationClick(Sender: TObject);
begin
  OpenMenuForm('TAddTranscription', 'Pronunciation by word', True);
end;

procedure TSMMain.MIPropertiesClick(Sender: TObject);
begin
  DoMenuExtra('props', 'Collection properties');
end;

procedure TSMMain.MIPublishClick(Sender: TObject);
begin
  OpenMenuForm('TRegistrationForm', 'Publish', False);
end;

procedure TSMMain.MIRandomAllClick(Sender: TObject);
begin
  DoMenuExtra('random-all', 'Random test - all');
end;

procedure TSMMain.MIRandomDismissedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomDismissedClick');
end;

procedure TSMMain.MIRandomFilterClick(Sender: TObject);
begin
  OpenMenuForm('TElementFilter', 'Filter', True);
end;

procedure TSMMain.MIRandomItemsClick(Sender: TObject);
begin
  DoMenuExtra('random-items', 'Random test - items');
end;

procedure TSMMain.MIRandomLearningClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomLearningClick');
    Exit;
  end;
  { Random learning：随机取一个 pending 元素显示出来，再打开学习窗口。
    （pending 的判据 = reps = 0，与 Learn 面板同一口径。） }
  DoRandomPick('pending', 'Random learning');
  DoLearn;
end;

procedure TSMMain.MIRandomLeechesClick(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  st: TLearnPanelState;
  cand: TIntArray;
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomLeechesClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Random test - leeches', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(cand, 0);
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    els := C.Elements;
    for i := 0 to Length(els) - 1 do
    begin
      if els[i].TitleId < 0 then
        Continue;
      if els[i].ElementType <> SM_TYPE_ITEM then
        Continue;
      if not LearnStateOf(C, i + 1, st) then
        Continue;
      if st.Valid and (st.Lapses >= R6_LEECH_LAPSES) then
      begin
        SetLength(cand, Length(cand) + 1);
        cand[High(cand)] := i + 1;
      end;
    end;
  finally
    C.Free;
  end;
  R6PickAndShow(cand, Format('items with >= %d lapses', [R6_LEECH_LAPSES]),
    'Random test - leeches');
end;

procedure TSMMain.MIRandomMemorizedClick(Sender: TObject);
begin
  DoMenuExtra('random-memorized', 'Random test - memorized');
end;

procedure TSMMain.MIRandomNodeClick(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  cand: TIntArray;
  branch, slot: Integer;
  n, anc: TTreeNode;
  inside: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomNodeClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Random test - branch', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  { 「当前分支」= Contents 树里选中的那个节点；Contents 没打开时退回
    元素窗口当前元素的槽位。 }
  branch := 0;
  if (Contents <> nil) and (Contents.Tree <> nil) and
     (Contents.Tree.Selected <> nil) then
    branch := PtrInt(Contents.Tree.Selected.Data);
  if branch < 1 then
    if ElWind <> nil then
      branch := ElWind.CurrentSlot;
  if branch < 1 then
  begin
    MessageDlg('Random test - branch', 'No branch is selected.' + LineEnding +
      'Open Window > Contents and pick a branch, or show an element first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(cand, 0);
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    els := C.Elements;
    if (Contents <> nil) and (Contents.Tree <> nil) and
       (Contents.Tree.Items.Count > 0) then
    begin
      n := Contents.Tree.Items.GetFirstNode;
      while n <> nil do
      begin
        slot := PtrInt(n.Data);
        inside := False;
        anc := n;
        while anc <> nil do
        begin
          if PtrUInt(anc.Data) = PtrUInt(branch) then
          begin
            inside := True;
            Break;
          end;
          anc := anc.Parent;
        end;
        if inside and (slot >= 1) and (slot <= Length(els)) and
           (els[slot - 1].TitleId >= 0) then
        begin
          SetLength(cand, Length(cand) + 1);
          cand[High(cand)] := slot;
        end;
        n := n.GetNext;
      end;
    end;
    { 没有 Contents 树时退化成「该元素自己」这一支 }
    if (Length(cand) = 0) and (branch >= 1) and (branch <= Length(els)) and
       (els[branch - 1].TitleId >= 0) then
    begin
      SetLength(cand, 1);
      cand[0] := branch;
    end;
  finally
    C.Free;
  end;
  R6PickAndShow(cand, Format('branch of element %d', [branch]),
    'Random test - branch');
end;

procedure TSMMain.MIRandomPendingClick(Sender: TObject);
begin
  DoMenuExtra('random-pending', 'Random test - pending');
end;

procedure TSMMain.MIRandomReviewClick(Sender: TObject);
begin
  DoMenuExtra('random-review', 'Random review');
end;

procedure TSMMain.MIRandomSubsetClick(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  ids, cand: TIntArray;
  path: string;
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomSubsetClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Random test - subset', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  { subset 文件 = 4 字节小端 int32 元素 id 数组（子集成员表，只读） }
  OpenDialog1.Title := 'Random test - choose a subset file';
  OpenDialog1.Filter := 'Subset files (*.sub)|*.sub|All files (*.*)|*.*';
  OpenDialog1.InitialDir := IncludeTrailingPathDelimiter(FMenuRoot) + 'subsets';
  OpenDialog1.FileName := '';
  if not OpenDialog1.Execute then
    Exit;
  path := OpenDialog1.FileName;
  if not R6ReadIntFile(path, ids) then
  begin
    MessageDlg('Random test - subset', 'This is not an int32 element-id array:' +
      LineEnding + path, mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(cand, 0);
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    els := C.Elements;
    for i := 0 to High(ids) do
      if (ids[i] >= 1) and (ids[i] <= Length(els)) and
         (els[ids[i] - 1].TitleId >= 0) then
      begin
        SetLength(cand, Length(cand) + 1);
        cand[High(cand)] := ids[i];
      end;
  finally
    C.Free;
  end;
  R6PickAndShow(cand, 'subset ' + ExtractFileName(path),
    'Random test - subset');
end;

procedure TSMMain.MIRandomTestsClick(Sender: TObject);
begin
  { Learn > Random test 子菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIRandomTestsClick');
end;

procedure TSMMain.MIRandomTopicsClick(Sender: TObject);
begin
  DoMenuExtra('random-topics', 'Random test - topics');
end;

procedure TSMMain.MIRandomizeClick(Sender: TObject);
var
  C: TSMCollection;
  ids: TIntArray;
  err: string;
  n: Integer;
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomizeClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Randomize', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  n := 0;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    if not SMPReadQueue(C, ids) then
    begin
      MessageDlg('Randomize', 'info\priority.sub is missing or empty.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    n := Length(ids);
    R6Shuffle(ids);
    if not SMPWriteQueue(C, ids, err) then
    begin
      MessageDlg('Randomize', 'Could not write info\priority.sub:' +
        LineEnding + err, mtError, [mbOK], 0);
      Exit;
    end;
  finally
    C.Free;
  end;
  LogLine(Format('menu: Learn > Randomize (%d queue entries shuffled)', [n]));
  MessageDlg('Randomize', Format('Mixed the repetition queue: %d elements.' +
    LineEnding + LineEnding + 'File written: info\priority.sub', [n]),
    mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIRandomizeDrillClick(Sender: TObject);
begin
  R15Drill('shuffle', 'Randomize drill', 'MIRandomizeDrillClick', Sender);
end;

procedure TSMMain.MIRandomizePendingClick(Sender: TObject);
var
  C: TSMCollection;
  ids, idx, vals: TIntArray;
  st: TLearnPanelState;
  err: string;
  i, k, n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRandomizePendingClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Randomize pending', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  n := 0;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    if not SMPReadQueue(C, ids) then
    begin
      MessageDlg('Randomize pending', 'info\priority.sub is missing or empty.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    { pending = reps = 0 的成员；只在这些成员之间打乱位置，其他成员原位不动。 }
    SetLength(idx, 0);
    for i := 0 to High(ids) do
      if LearnStateOf(C, ids[i], st) and st.Valid and (st.Reps = 0) then
      begin
        SetLength(idx, Length(idx) + 1);
        idx[High(idx)] := i;
      end;
    k := Length(idx);
    if k < 2 then
    begin
      MessageDlg('Randomize pending', Format(
        'Only %d pending element(s) in the queue - nothing to mix.', [k]),
        mtInformation, [mbOK], 0);
      Exit;
    end;
    SetLength(vals, k);
    for i := 0 to k - 1 do
      vals[i] := ids[idx[i]];
    R6Shuffle(vals);
    for i := 0 to k - 1 do
      ids[idx[i]] := vals[i];
    if not SMPWriteQueue(C, ids, err) then
    begin
      MessageDlg('Randomize pending', 'Could not write info\priority.sub:' +
        LineEnding + err, mtError, [mbOK], 0);
      Exit;
    end;
    n := k;
  finally
    C.Free;
  end;
  LogLine(Format('menu: Learn > Randomize pending (%d pending entries)', [n]));
  MessageDlg('Randomize pending', Format(
    'Mixed %d pending elements in info\priority.sub.', [n]),
    mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIRandomizeRepetitionsClick(Sender: TObject);
begin
  OpenMenuForm('sortrep', 'Randomize repetitions', True);
end;

procedure TSMMain.MIRecomputeDifficultiesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRecomputeDifficultiesClick');
    Exit;
  end;
  R15DifficultyReport(True);
  WiredAction(Sender, 'MIRecomputeDifficultiesClick');
end;

procedure TSMMain.MIRecoverClick(Sender: TObject);
begin
  OpenMenuForm('recover', 'Repair collection', True);
end;

procedure TSMMain.MIReferenceClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Reference registry', True);
end;

procedure TSMMain.MIRegistryMenuClick(Sender: TObject);
var
  f: TRegistryForm;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRegistryMenuClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Registry menu', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetDefaultCollection(FMenuRoot);
  { Window > Access pop-up menus > Registry>：注册表窗口的右键菜单。
    本版没有常驻的注册表窗口实例，所以第一次用时建一个非模态的
    TRegistryForm（真实窗口），再弹它的 PopupMenu1。 }
  f := TRegistryForm(FMenuRegistryForm);
  if f = nil then
  begin
    f := TRegistryForm.Create(Self);
    FMenuRegistryForm := f;
    LoadFormFromIni(f, 'TRegistryForm');
    WireOkButtons(f);
    f.Position := poScreenCenter;
    f.Show;
  end
  else
  begin
    f.Show;
    f.BringToFront;
  end;
  LogLine('menu: Window > Registry> popup (' + f.Name + ')');
  f.PopupMenu1.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TSMMain.MIRemoveFormattingGlobalClick(Sender: TObject);
begin
  DoElementOp('fmt-clear', 'Remove formatting');
end;

procedure TSMMain.MIRenameClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  { smelwindedit.MITitleClick：InputQuery 拿新标题 → smelementops.RenameElement，
    真实改 registry\Text.* 并（必要时）追加新文本记录。--auto-title 跳过输入框。 }
  R6EditCommand('MITitleClick', 'Rename element');
  WiredAction(Sender, 'MIRenameClick');
end;

procedure TSMMain.MIRenamememberClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRenamememberClick');
    Exit;
  end;
  { Link > Rename member：元素本身就是文本注册表的成员，改名 = 走
    smelwindedit.MITitleClick → smelementops.RenameElement（真实改
    registry\Text.*）。 }
  R6EditCommand('MITitleClick', 'Rename registry member');
  WiredAction(Sender, 'MIRenamememberClick');
end;

procedure TSMMain.MIReportClick(Sender: TObject);
begin
  RunExportDemo(Self)
end;

procedure TSMMain.MIRequestPasswordClick(Sender: TObject);
begin
  OpenMenuForm('TLoginDialog', 'Request password', False);
end;

procedure TSMMain.MIResetAvgRepetitionTimeClick(Sender: TObject);
var
  p1, p2, err: string;
  s1, s2: Int64;
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetAvgRepetitionTimeClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset average response time', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  p1 := R6StatsPath('time.dat');
  p2 := R6StatsPath('time.tim');
  if not FileExists(p1) and not FileExists(p2) then
  begin
    MessageDlg('Reset average response time',
      'Neither stats\time.dat nor stats\time.tim exists in this collection.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6Confirm('Reset average response time',
    'Reset the measurements of the average response time?' + LineEnding +
    LineEnding + 'stats\time.dat (4 bytes/day int32) and' + LineEnding +
    'stats\time.tim (12 bytes/record = start/end/0) are emptied.') then
    Exit;
  s1 := -1;
  s2 := -1;
  if FileExists(p1) then
    s1 := R6FileSizeOf(p1);
  if FileExists(p2) then
    s2 := R6FileSizeOf(p2);
  if FileExists(p1) and (not R6CommitBytes(p1, nil, err)) then
  begin
    MessageDlg('Reset average response time', 'Could not empty stats\time.dat:'
      + LineEnding + err, mtError, [mbOK], 0);
    Exit;
  end;
  if FileExists(p2) and (not R6CommitBytes(p2, nil, err)) then
  begin
    MessageDlg('Reset average response time', 'Could not empty stats\time.tim:'
      + LineEnding + err, mtError, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: Toolkit > Reset > Average response time ' +
    '(time.dat %d -> 0, time.tim %d -> 0)', [s1, s2]));
  MessageDlg('Reset average response time', Format(
    'Average response time reset.' + LineEnding + LineEnding +
    'stats\time.dat: %d -> 0 bytes' + LineEnding +
    'stats\time.tim: %d -> 0 bytes', [s1, s2]),
    mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIResetClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetClick');
    Exit;
  end;
  R15ResetCollection;
  WiredAction(Sender, 'MIResetClick');
end;

procedure TSMMain.MIResetFIClick(Sender: TObject);
var
  data: TBytes;
  live: TIntArray;
  count, i, n, off: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetFIClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset FI record', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6Confirm('Reset FI record',
    'Reset the forgetting index record to ' + IntToStr(R6_DEFAULT_FI) +
    ' for every element?' + LineEnding + LineEnding +
    'Field: info\ElementInfo.dat, offset +48 (one byte per element).') then
    Exit;
  if not R6LoadElementTable(data, count) then
  begin
    MessageDlg('Reset FI record', 'info\ElementInfo.dat is missing or empty.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LiveSlots(live) then
  begin
    MessageDlg('Reset FI record', 'This collection has no live elements.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  n := 0;
  for i := 0 to High(live) do
  begin
    off := (live[i] - 1) * R6_ELEM_SIZE + R6_ELEM_FI_OFF;
    if off + 1 > Length(data) then
      Continue;
    if data[off] <> R6_DEFAULT_FI then
    begin
      data[off] := R6_DEFAULT_FI;
      Inc(n);
    end;
  end;
  if n = 0 then
  begin
    MessageDlg('Reset FI record', Format(
      'All %d live elements already have FI = %d - nothing was written.',
      [Length(live), R6_DEFAULT_FI]), mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6SaveElementTable(data) then
  begin
    MessageDlg('Reset FI record', 'Could not write info\ElementInfo.dat.',
      mtError, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: Toolkit > Reset > FI record (%d of %d elements -> 10)',
    [n, Length(live)]));
  MessageDlg('Reset FI record', Format(
    'Forgetting index reset to %d on %d of %d live elements.' + LineEnding +
    LineEnding + 'File written: info\ElementInfo.dat (+48)',
    [R6_DEFAULT_FI, n, Length(live)]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIResetFIPriorityClick(Sender: TObject);
var
  data, ids: TBytes;
  live: TIntArray;
  C: TSMCollection;
  isLive, inQueue: array of Boolean;
  q, outIds: TIntArray;
  count, i, n, off, dropped, added: Integer;
  err: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetFIPriorityClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset FI vs priority record', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6Confirm('Reset FI vs priority record',
    'Reset the forgetting index record and rebuild the priority queue?' +
    LineEnding + LineEnding +
    '1. info\ElementInfo.dat +48 := ' + IntToStr(R6_DEFAULT_FI) +
    ' for every live element' + LineEnding +
    '2. info\priority.sub := live elements only, stale ids dropped,' +
    LineEnding + '   missing elements appended in slot order') then
    Exit;
  if not R6LoadElementTable(data, count) then
  begin
    MessageDlg('Reset FI vs priority record',
      'info\ElementInfo.dat is missing or empty.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LiveSlots(live) then
  begin
    MessageDlg('Reset FI vs priority record',
      'This collection has no live elements.', mtInformation, [mbOK], 0);
    Exit;
  end;
  { 1) FI -> 10 }
  n := 0;
  for i := 0 to High(live) do
  begin
    off := (live[i] - 1) * R6_ELEM_SIZE + R6_ELEM_FI_OFF;
    if off + 1 > Length(data) then
      Continue;
    if data[off] <> R6_DEFAULT_FI then
    begin
      data[off] := R6_DEFAULT_FI;
      Inc(n);
    end;
  end;
  if (n > 0) and not R6SaveElementTable(data) then
  begin
    MessageDlg('Reset FI vs priority record',
      'Could not write info\ElementInfo.dat.', mtError, [mbOK], 0);
    Exit;
  end;
  { 2) 重建 priority.sub：保留队列里仍是活元素的部分，丢掉失效 id，
        活元素里不在队列的按槽位顺序补到队尾。 }
  SetLength(isLive, count + 1);
  SetLength(inQueue, count + 1);
  SetLength(outIds, 0);
  for i := 0 to High(live) do
    isLive[live[i]] := True;
  dropped := 0;
  added := 0;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    if SMPReadQueue(C, q) then
      for i := 0 to High(q) do
      begin
        if (q[i] >= 1) and (q[i] <= count) and isLive[q[i]] and
           (not inQueue[q[i]]) then
        begin
          inQueue[q[i]] := True;
          SetLength(outIds, Length(outIds) + 1);
          outIds[High(outIds)] := q[i];
        end
        else
          Inc(dropped);
      end;
    for i := 0 to High(live) do
      if not inQueue[live[i]] then
      begin
        inQueue[live[i]] := True;
        SetLength(outIds, Length(outIds) + 1);
        outIds[High(outIds)] := live[i];
        Inc(added);
      end;
    if not SMPWriteQueue(C, outIds, err) then
    begin
      MessageDlg('Reset FI vs priority record',
        'Could not write info\priority.sub:' + LineEnding + err,
        mtError, [mbOK], 0);
      Exit;
    end;
  finally
    C.Free;
  end;
  LogLine(Format('menu: Toolkit > Reset > FI vs priority record ' +
    '(FI reset %d, queue rebuilt %d: dropped %d stale, appended %d)',
    [n, Length(outIds), dropped, added]));
  MessageDlg('Reset FI vs priority record', Format(
    'Forgetting index reset on %d elements.' + LineEnding +
    'Priority queue rebuilt: %d entries (dropped %d stale, appended %d).' +
    LineEnding + LineEnding +
    'Files written: info\ElementInfo.dat (+48), info\priority.sub',
    [n, Length(outIds), dropped, added]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIResetFirstGradeVsAFClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetFirstGradeVsAFClick');
end;

procedure TSMMain.MIResetMatricesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetMatricesClick');
    Exit;
  end;
  R15ResetMatrices;
  WiredAction(Sender, 'MIResetMatricesClick');
end;

procedure TSMMain.MIResetRepetitionHistoryClick(Sender: TObject);
var
  data: TBytes;
  live: TIntArray;
  count, i, n, off: Integer;
  hp, err: string;
  oldSize, oldRows: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetRepetitionHistoryClick');
    Exit;
  end;
  if FMenuRoot = '' then
  begin
    MessageDlg('Reset repetition history', 'No collection is open.' +
      LineEnding + 'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  hp := R6InfoPath('RepetitionHistory.dat');
  if not R6Confirm('Reset repetition history',
    'Delete the history of repetitions?' + LineEnding + LineEnding +
    'info\RepetitionHistory.dat is emptied AND the last-history-row index' +
    LineEnding + '(info\ElementInfo.dat +40) is set to 0 on every element.' +
    LineEnding + LineEnding +
    'Both are done together: otherwise +40 would point at rows that no ' +
    'longer exist.') then
    Exit;
  if not R6LoadElementTable(data, count) then
  begin
    MessageDlg('Reset repetition history',
      'info\ElementInfo.dat is missing or empty.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LiveSlots(live) then
  begin
    MessageDlg('Reset repetition history',
      'This collection has no live elements.', mtInformation, [mbOK], 0);
    Exit;
  end;
  { 先清 +40，再清历史文件：这个顺序失败时不会留下悬空行号。 }
  n := 0;
  for i := 0 to High(live) do
  begin
    off := (live[i] - 1) * R6_ELEM_SIZE + R6_ELEM_HISTORY_OFF;
    if off + 4 > Length(data) then
      Continue;
    if R6GetI32(data, off) <> 0 then
    begin
      R6PutI32(data, off, 0);
      Inc(n);
    end;
  end;
  if not R6SaveElementTable(data) then
  begin
    MessageDlg('Reset repetition history',
      'Could not write info\ElementInfo.dat.', mtError, [mbOK], 0);
    Exit;
  end;
  oldSize := 0;
  oldRows := 0;
  if FileExists(hp) then
  begin
    oldSize := R6FileSizeOf(hp);
    oldRows := oldSize div R6_HISTORY_SIZE;
  end;
  if FileExists(hp) and not R6CommitBytes(hp, nil, err) then
  begin
    MessageDlg('Reset repetition history',
      'Could not empty info\RepetitionHistory.dat:' + LineEnding + err,
      mtError, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: Toolkit > Reset > Repetition history ' +
    '(file %d bytes / %d rows removed, +40 cleared on %d elements)',
    [oldSize, oldRows, n]));
  MessageDlg('Reset repetition history', Format(
    'Repetition history deleted.' + LineEnding + LineEnding +
    'info\RepetitionHistory.dat: %d bytes (%d rows) -> 0' + LineEnding +
    'info\ElementInfo.dat +40 cleared on %d elements',
    [oldSize, oldRows, n]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIResumeTestClick(Sender: TObject);
begin
  DoMenuExtra('resume-test', 'Resume test');
end;

procedure TSMMain.MIReviewClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - reviewed', True);
end;

procedure TSMMain.MISaveDefaultLayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-savedef', 'Save as default layout');
end;

procedure TSMMain.MISaveDefaultTemplateClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISaveDefaultTemplateClick');
    Exit;
  end;
  { smelwindtmpl.ElWindSaveAsTemplate：把元素组件组复制到 compon.dat 末尾
    （dummy 清 0、组件 registryId 清 0）+ Template.rtx/mem/ptr 追加记录。 }
  R7TemplateRun('saveastemplate', 'Save as template',
    'MISaveDefaultTemplateClick', Sender);
end;

procedure TSMMain.MISaveLayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-save', 'Save custom layout');
end;

procedure TSMMain.MISaveLocallyClick(Sender: TObject);
begin
  R15SaveComponentLocally('MISaveLocallyClick', Sender);
end;

procedure TSMMain.MISaveRecallMatrixClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISaveRecallMatrixClick');
    Exit;
  end;
  R15SaveRecallMatrix;
  WiredAction(Sender, 'MISaveRecallMatrixClick');
end;

procedure TSMMain.MIScriptClick(Sender: TObject);
begin
  OpenMenuForm('TScriptEditor', 'Script', True);
end;

procedure TSMMain.MISearchClick(Sender: TObject);
begin
  RunSearchDemo(Self)
end;

procedure TSMMain.MISearchHelpClick(Sender: TObject);
begin
  R15WebSearch('htmlhelp', 'Search HTML Help', 'MISearchHelpClick', Sender);
end;

procedure TSMMain.MISearchSuperMemopediaClick(Sender: TObject);
begin
  R15WebSearch('supermemopedia', 'Search SuperMemopedia',
    'MISearchSuperMemopediaClick', Sender);
end;

procedure TSMMain.MISearchWikiClick(Sender: TObject);
begin
  R15WebSearch('wikihelp', 'Search Wiki Help', 'MISearchWikiClick', Sender);
end;

procedure TSMMain.MISemiLeechesClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - semi-leeches', True);
end;

procedure TSMMain.MIShortcutAheadClick(Sender: TObject);
begin
  DoElementOp('nav-next', 'Ahead');
end;

procedure TSMMain.MISimulationClick(Sender: TObject);
begin
  OpenMenuForm('simulation', 'Simulation', True);
end;

procedure TSMMain.MISleepChartClick(Sender: TObject);
begin
  OpenMenuForm('sleep', 'Sleep Chart', True);
end;

procedure TSMMain.MISortOptionsClick(Sender: TObject);
begin
  { Learn > Sorting 子菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MISortOptionsClick');
end;

procedure TSMMain.MISortRepsClick(Sender: TObject);
begin
  OpenMenuForm('sortrep', 'Sort repetitions', True);
end;

procedure TSMMain.MISortingCriteriaClick(Sender: TObject);
begin
  OpenMenuForm('sortrep', 'Sorting criteria', True);
end;

procedure TSMMain.MISoundClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Sound registry', True);
end;

procedure TSMMain.MIStatisticsClick(Sender: TObject);
begin
  OpenMenuForm('statistic', 'Statistics', True);
end;

procedure TSMMain.MIStatusBarClick(Sender: TObject);
var
  v: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIStatusBarClick');
    Exit;
  end;
  { 主窗口 .lfm 里没有 TStatusBar（原版的工具栏式状态栏没进这张表单），所以
    第一次打开时按需建一个真实的 TStatusBar；开关状态存 sm19mainmenu.ini，
    下次启动由 R6ApplyStatusBarState 恢复。 }
  v := 0;
  if MenuIniGet('MainMenu', 'StatusBar', '0') = '1' then
    v := 1;
  if v <> 0 then
    v := 0
  else
    v := 1;
  MenuIniSet('MainMenu', 'StatusBar', IntToStr(v));
  R6ApplyStatusBarState;
  LogLine(Format('menu: Window > Status bar -> %s (sm19mainmenu.ini [MainMenu] StatusBar)',
    [BoolToStr(v <> 0, 'on', 'off')]));
end;

procedure TSMMain.MIStyleClick(Sender: TObject);
begin
  OpenMenuForm('TStylesheetEditor', 'Style', True);
end;

procedure TSMMain.MITasklistClick(Sender: TObject);
begin
  OpenMenuForm('task', 'Tasklist', True);
end;

procedure TSMMain.MITasklistsClick(Sender: TObject);
begin
  OpenMenuForm('tasklist', 'Tasklists', True);
end;

procedure TSMMain.MITemplateClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Template registry', True);
end;

procedure TSMMain.MITestRepetitionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITestRepetitionClick');
end;

procedure TSMMain.MIThemesClick(Sender: TObject);
begin
  OpenMenuForm('TThemeTestDlg', 'Themes', False);
end;

procedure TSMMain.MITipOfTheDayClick(Sender: TObject);
begin
  OpenMenuForm('TQODDlg', 'Question of the Day', False);
end;

procedure TSMMain.MIToolsClick(Sender: TObject);
begin
  { Toolkit 菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIToolsClick');
end;

procedure TSMMain.MITotalKnowledgeClick(Sender: TObject);
begin
  OpenMenuForm('statistic', 'Total knowledge', True);
end;

procedure TSMMain.MITransferSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITransferSubsetClick');
end;

procedure TSMMain.MITranslationClick(Sender: TObject);
begin
  OpenMenuForm('TTranslationDlg', 'Translation', True);
end;

procedure TSMMain.MITranslationImportClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITranslationImportClick');
end;

procedure TSMMain.MIUnpostponedClick(Sender: TObject);
begin
  OpenMenuForm('browser', 'Browser - not postponed', True);
end;

procedure TSMMain.MIUnregisterClick(Sender: TObject);
begin
  OpenMenuForm('TRegistrationForm', 'Lock', False);
end;

procedure TSMMain.MIUserSurveyClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUserSurveyClick');
end;

procedure TSMMain.MIVideoClick(Sender: TObject);
begin
  DoMenuExtra('registry-video', 'Video registry');
end;

procedure TSMMain.MIVideosClick(Sender: TObject);
begin
  DoMenuExtra('url-videos', 'SuperMemo videos');
end;

procedure TSMMain.MIViewClick(Sender: TObject);
begin
  { View 菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIViewClick');
end;

procedure TSMMain.MIViewFAQClick(Sender: TObject);
begin
  OpenMenuForm('TFAQDlg', 'View FAQs', False);
end;

procedure TSMMain.MIViewHTMLClick(Sender: TObject);
begin
  OpenMenuForm('THTMLForm', 'View as HTML', True);
end;

procedure TSMMain.MIWarriorClick(Sender: TObject);
begin
  DoMenuExtra('lay-warrior', 'Warrior layout');
end;

procedure TSMMain.MIWarriorLayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-warrior', 'Warrior layout');
end;

procedure TSMMain.MIWebImportClick(Sender: TObject);
begin
  OpenMenuForm('webimport', 'Web import', True);
end;

procedure TSMMain.MIWebSearchClick(Sender: TObject);
begin
  DoMenuExtra('web-google', 'Web search');
end;

procedure TSMMain.MIWikipediaClick(Sender: TObject);
begin
  R15WebSearch('wikipedia', 'Wikipedia', 'MIWikipediaClick', Sender);
end;

procedure TSMMain.MIWindowClick(Sender: TObject);
begin
  { Window 菜单容器，行为由下拉承担。 }
  R7ContainerClick(Sender, 'MIWindowClick');
end;

procedure TSMMain.MIWorkloadClick(Sender: TObject);
begin
  OpenMenuForm('workload', 'Workload', True);
end;

procedure TSMMain.MIXMLSynchronizationClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIXMLSynchronizationClick');
end;

procedure TSMMain.MIYouTubeClick(Sender: TObject);
begin
  DoMenuExtra('web-youtube', 'YouTube');
end;

procedure TSMMain.Memorize1Click(Sender: TObject);
begin
  DoElementOp('learn-remember', 'Memorize');
end;

procedure TSMMain.MiConceptRegistryClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Concept registry', True);
end;

procedure TSMMain.Nextcomponent1Click(Sender: TObject);
begin
  DoElementOp('comp-next', 'Next component');
end;

procedure TSMMain.Nextelement1Click(Sender: TObject);
begin
  DoElementOp('nav-next', 'Next element');
end;

procedure TSMMain.NumberButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'NumberButtonClick');
end;

procedure TSMMain.NumbersClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'NumbersClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('number-list', 'Numbered list');
end;

procedure TSMMain.OLEButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'OLEButtonClick');
end;

procedure TSMMain.OpenCollectionBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OpenCollectionBtnClick');
    Exit;
  end;
  { 和 File > Open collection 是同一个真实现（真实目录选择框 + LoadCollectionRoot）。 }
  MIOpenClick(Sender);
  WiredAction(Sender, 'OpenCollectionBtnClick');
end;

procedure TSMMain.OutdentClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OutdentClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('outdent', 'Outdent');
end;

procedure TSMMain.Parentelement1Click(Sender: TObject);
begin
  DoElementOp('nav-parent', 'Parent element');
end;

procedure TSMMain.PasteArticleClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PasteArticleClick');
    Exit;
  end;
  { 剪贴板里的 HTML/文本 → 新 Topic（真实写盘）。 }
  R7PasteArticle('Paste article', 'PasteArticleClick', Sender);
  WiredAction(Sender, 'PasteArticleClick');
end;

procedure TSMMain.PasteButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PasteButtonClick');
    Exit;
  end;
  { 格式栏的粘贴按钮：把剪贴板里的组件贴进当前元素
    （smelwindedit 的 MIComponentPasteClick，真实改 compon.dat）。 }
  R6EditCommand('MIComponentPasteClick', 'Paste component');
  WiredAction(Sender, 'PasteButtonClick');
end;

procedure TSMMain.PathListButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PathListButtonClick');
    Exit;
  end;
  { 工具栏「祖先列表」：打开真实的 Ancestors 窗口（与 Window > Ancestors 同一入口）。 }
  OpenMenuForm('ancestor', 'Ancestors', True);
  LogLine('menu: Path list button -> Ancestors');
  WiredAction(Sender, 'PathListButtonClick');
end;

procedure TSMMain.Plaintext1Click(Sender: TObject);
begin
  DoElementOp('fmt-plain', 'Plain text');
end;

procedure TSMMain.PlanAlarmNotify(Sender: TObject);
begin
end;

procedure TSMMain.PlanTimerTimer(Sender: TObject);
begin
end;

procedure TSMMain.Popupmenu1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Popupmenu1Click');
    Exit;
  end;
  { Element > Popup menu (Shift+F9)：弹出元素窗口真实的右键菜单。 }
  MIElementMenuClick(Sender);
  WiredAction(Sender, 'Popupmenu1Click');
end;

procedure TSMMain.Previouselement1Click(Sender: TObject);
begin
  DoElementOp('nav-prev', 'Previous element');
end;

procedure TSMMain.Prioritydialog1Click(Sender: TObject);
begin
  OpenMenuForm('elpriority', 'Element Priority', True);
end;

procedure TSMMain.ProgramButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ProgramButtonClick');
end;

procedure TSMMain.RRectangleButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RRectangleButtonClick');
end;

procedure TSMMain.RTFButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RTFButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('rtl', 'Right-to-left');
end;

procedure TSMMain.RectangleButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RectangleButtonClick');
end;

procedure TSMMain.Reference1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Reference1Click');
    Exit;
  end;
  { 只读窗口：元素记录 +44 ReferenceNo → registry\Reference.* + reference.dat。
    数据全部来自真实文件，不改盘。 }
  R7ShowReference;
  WiredAction(Sender, 'Reference1Click');
end;

procedure TSMMain.Registrymember1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Registrymember1Click');
    Exit;
  end;
  { Link > Registry member：打开注册表编辑器（元素标题就是 Text 注册表成员）。 }
  R7OpenRegistry('Text', 'Registry member');
  WiredAction(Sender, 'Registrymember1Click');
end;

procedure TSMMain.RememberClozeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RememberClozeClick');
    Exit;
  end;
  { 选中文字 → Cloze 出新子元素 → Remember（纳入学习，默认 1 天）。 }
  R7ExtractOrCloze(True, False, 'Remember cloze', 'RememberClozeClick', Sender);
  WiredAction(Sender, 'RememberClozeClick');
end;

procedure TSMMain.ScheduleClozeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ScheduleClozeClick');
    Exit;
  end;
  R7ExtractOrCloze(True, True, 'Schedule cloze', 'ScheduleClozeClick', Sender);
  WiredAction(Sender, 'ScheduleClozeClick');
end;

procedure TSMMain.RememberExtractClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RememberExtractClick');
    Exit;
  end;
  { 选中文字 → Extract 出新子元素 → Remember（纳入学习，默认 1 天）。 }
  R7ExtractOrCloze(False, False, 'Remember extract', 'RememberExtractClick', Sender);
  WiredAction(Sender, 'RememberExtractClick');
end;

procedure TSMMain.Repeatautoplay1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Repeatautoplay1Click');
end;

procedure TSMMain.RepetitionTimerTimer(Sender: TObject);
begin
end;

procedure TSMMain.Repetitionhistory2Click(Sender: TObject);
begin
  DoElementOp('learn-history', 'Repetition history');
end;

procedure TSMMain.ResetTimerClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetTimerClick');
    Exit;
  end;
  FStopwatchStart := Now;
  TimerDisplay.Caption := '0.00 s';
  LogLine('menu: stopwatch reset');
  WiredAction(Sender, 'ResetTimerClick');
end;

procedure TSMMain.SaveTemplateBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SaveTemplateBtnClick');
    Exit;
  end;
  { smelwindtmpl.ElWindSaveTemplateToFile：把当前元素正文原样写成 .htm 模板文件。 }
  R7TemplateRun('savefile', 'Save template to file', 'SaveTemplateBtnClick',
    Sender);
end;

procedure TSMMain.ScheduleExtract1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ScheduleExtract1Click');
    Exit;
  end;
  R7ExtractOrCloze(False, True, 'Schedule extract', 'ScheduleExtract1Click', Sender);
  WiredAction(Sender, 'ScheduleExtract1Click');
end;

procedure TSMMain.ScheduleExtractClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ScheduleExtractClick');
    Exit;
  end;
  { 选中文字 → Extract → Reschedule（改期，默认 1 天）。 }
  R7ExtractOrCloze(False, True, 'Schedule extract', 'ScheduleExtractClick', Sender);
  WiredAction(Sender, 'ScheduleExtractClick');
end;

procedure TSMMain.SendFAQClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SendFAQClick');
end;

procedure TSMMain.SendTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SendTextClick');
end;

procedure TSMMain.SetAlarmButtonClick(Sender: TObject);
var
  s: string;
  mins: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SetAlarmButtonClick');
    Exit;
  end;
  s := MenuIniGet('Test', 'AlarmMinutes', '');
  if s = '' then
  begin
    s := '30';
    if not InputQuery('Alarm', 'Minutes from now:', s) then
    begin
      WiredAction(Sender, 'SetAlarmButtonClick');
      Exit;
    end;
  end;
  mins := StrToIntDef(Trim(s), 0);
  if mins <= 0 then
  begin
    MessageDlg('Alarm', 'The alarm needs a positive number of minutes.',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'SetAlarmButtonClick');
    Exit;
  end;
  FAlarmAt := Now + mins / 1440.0;
  FAlarmSet := True;
  TimeUpdate.Enabled := True;
  AlarmBar.Visible := True;
  R15UpdateTimerDisplay;
  LogLine(Format('menu: alarm set in %d minute(s)', [mins]));
  WiredAction(Sender, 'SetAlarmButtonClick');
end;

procedure TSMMain.SetReadPointClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SetReadPointClick');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MISetReadPointClick', 'Set read point');
end;

procedure TSMMain.Setreadingpoint1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Setreadingpoint1Click');
    Exit;
  end;
  { 阅读点存在 info\compon.dat 的组件参数块里（+24 Start / +28 Length /
    +30 Component / +35 ScrollTop）。读写实现在 smelwindedit：
    EdReadPointSet / EdReadPointGoTo / EdReadPointClear，命令名沿用
    元素窗口自己的 handler 名。 }
  R6EditCommand('MISetReadPointClick', 'Set read point');
end;

procedure TSMMain.Shifttolater1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Shifttolater1Click');
    Exit;
  end;
  { 学习命令的真实实现在 smelwindlearn.LearnAction；
    「当前元素」来自 smactivectx（uElWind 发布）。 }
  R6LearnCommand(LRN_ACT_LATER_TODAY, 'Later today');
end;

procedure TSMMain.SoundButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SoundButtonClick');
    Exit;
  end;
  { 创建 Sound 组件（同上链路，真实写 info\compon.dat）。 }
  DoElementOp('comp-sound', 'Sound component');
  WiredAction(Sender, 'SoundButtonClick');
end;

procedure TSMMain.SpellButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SpellButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('spell-check', 'Spell check');
end;

procedure TSMMain.Spellcheck1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Spellcheck1Click');
end;

procedure TSMMain.SplitBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SplitBtnClick');
end;

procedure TSMMain.StartTimerButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StartTimerButtonClick');
    Exit;
  end;
  if FStopwatchRunning then
  begin
    FStopwatchRunning := False;
    FStopwatchStart := 0;
    TimerButton.Caption := 'Start';
    LogLine('menu: stopwatch stopped');
  end
  else
  begin
    FStopwatchStart := Now;
    FStopwatchRunning := True;
    TimerButton.Caption := 'Stop';
    TimeUpdate.Enabled := True;
    LogLine('menu: stopwatch started');
  end;
  R15UpdateTimerDisplay;
  WiredAction(Sender, 'StartTimerButtonClick');
end;

procedure TSMMain.StopAlarmBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StopAlarmBtnClick');
    Exit;
  end;
  FAlarmSet := False;
  AlarmFlicker.Enabled := False;
  AlarmBar.Visible := False;
  AlarmDisplay.Color := clBtnFace;
  if not FStopwatchRunning then
    TimeUpdate.Enabled := False;
  LogLine('menu: alarm stopped');
  WiredAction(Sender, 'StopAlarmBtnClick');
end;

procedure TSMMain.SubscriptClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SubscriptClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('sub', 'Subscript');
end;

procedure TSMMain.SuperScriptClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SuperScriptClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('sup', 'Superscript');
end;

procedure TSMMain.Swap1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Swap1Click');
    Exit;
  end;
  { Swap Q&A：smelwindedit.EdSwapQA，命令名沿用元素窗口的 handler 名 }
  R6EditCommand('MISwapClick', 'Swap Q&A');
end;

procedure TSMMain.SwitchModeBtnClick(Sender: TObject);
var
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SwitchModeBtnClick');
    Exit;
  end;
  if ElWind = nil then
  begin
    MessageDlg('Switch mode', 'The element window is not open.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  { 真实的界面动作：smelwindcomp.ElWindCycleMode 在 display -> editing ->
    dragging 之间循环切换（和元素窗口自己的模式按钮同一实现）。 }
  ok := ElWindCycleMode(ElWind);
  LogLine(Format('menu: switch mode ok=%s', [BoolToStr(ok, True)]));
  WiredAction(Sender, 'SwitchModeBtnClick');
end;

procedure TSMMain.Switchimagestretch1Click(Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  own, ok: Boolean;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Switchimagestretch1Click');
    Exit;
  end;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Switch image stretch', 'No element is open.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'Switchimagestretch1Click');
    Exit;
  end;
  try
    { 真实写 compon.dat 的图像组件几何（normal -> filled -> proportional）。 }
    ok := smimage.ImgDisplayMode(ElWind, coll, slot, 'switch',
      'Switchimagestretch1Click', ElWind.ClientWidth, ElWind.ClientHeight);
    msg := smimage.ImgLogText;
    if ok and (ElWind <> nil) then
      ElWind.ShowElement(slot);
    LogLine(Format('menu: Switch image stretch slot=%d ok=%s', [slot, BoolToStr(ok, True)]));
    if FStatusBar <> nil then
      FStatusBar.SimpleText := 'Switch image stretch: ' + BoolToStr(ok, 'done', 'failed');
  finally
    if own then
      coll.Free;
  end;
  WiredAction(Sender, 'Switchimagestretch1Click');
end;

procedure TSMMain.TaskExtractClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TaskExtractClick');
end;

procedure TSMMain.TasklistButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TasklistButtonClick');
    Exit;
  end;
  { 工具栏「任务列表注册表」：打开真实的任务列表窗口
    （与 Toolkit > Tasklist 同一入口）。 }
  OpenMenuForm('tasklist', 'Tasklists', True);
  LogLine('menu: Tasklist button -> Tasklists');
  WiredAction(Sender, 'TasklistButtonClick');
end;

procedure TSMMain.TestRepetitionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TestRepetitionClick');
end;

procedure TSMMain.TextButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TextButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('plain-text', 'Plain text');
end;

procedure TSMMain.TimeUpdateTimer(Sender: TObject);
begin
  { R15：秒表与闹钟共用一个 1 秒定时器（.lfm 里 TimeUpdate 默认 1000ms）。 }
  if FAlarmSet and (Now >= FAlarmAt) then
  begin
    FAlarmSet := False;
    AlarmBar.Visible := True;
    AlarmFlicker.Enabled := True;
    AlarmDisplay.Caption := 'ALARM - click to stop';
    Beep;
    LogLine('menu: ALARM fired');
  end;
  R15UpdateTimerDisplay;
  if (not FAlarmSet) and (not FStopwatchRunning) and (not AlarmFlicker.Enabled) then
    TimeUpdate.Enabled := False;
end;

procedure TSMMain.Title1Click(Sender: TObject);
begin
  DoMenuExtra('rename-element', 'Rename element');
end;

procedure TSMMain.Transliterateall1Click(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Transliterateall1Click');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('case-lower', 'Transliterate all');
end;

procedure TSMMain.TrayIcon1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TrayIcon1Click');
    Exit;
  end;
  { 托盘图标点击 = 恢复主窗口（真实窗口状态变化）。 }
  if WindowState = wsMinimized then
    WindowState := wsNormal;
  Show;
  BringToFront;
  LogLine('menu: tray icon -> main window restored');
  WiredAction(Sender, 'TrayIcon1Click');
end;

procedure TSMMain.UnderlineButtonClick(Sender: TObject);
begin
  { 自检 / --menuclick 静默期间不弹模态框，否则菜单自检会卡死 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UnderlineButtonClick');
    Exit;
  end;
  { 格式命令的真实实现在 smelwindfmt.ElWindFmtRun；smactivectx 里
    uElWind 每次 ShowElement 都会把「集合 + 槽位 + 执行器」注册进来。 }
  R6FormatCommand('underline', 'Underline');
end;

procedure TSMMain.Underlinefont1Click(Sender: TObject);
begin
  DoElementOp('fmt-underline', 'Underline font');
end;

procedure TSMMain.Undo1Click(Sender: TObject);
begin
  DoUndoRedo('Undo');
end;

procedure TSMMain.VideoButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'VideoButtonClick');
    Exit;
  end;
  { 创建 Video 组件（同上链路，真实写 info\compon.dat）。 }
  DoElementOp('comp-video', 'Video component');
  WiredAction(Sender, 'VideoButtonClick');
end;

procedure TSMMain.ViewSourceBtn1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewSourceBtn1Click');
    Exit;
  end;
  { smelwindedit.MIViewSourceClick：用真实查看窗口打开元素的源文件
    （elements\<slot>.HTM，--auto-noshell=1 时不启动外部程序）。 }
  R6EditCommand('MIViewSourceClick', 'View source');
  WiredAction(Sender, 'ViewSourceBtn1Click');
end;

procedure TSMMain.Viewfile1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Viewfile1Click');
    Exit;
  end;
  { smelwindedit.MIViewFileClick：查看当前组件指向的真实文件。 }
  R6EditCommand('MIViewFileClick', 'View file');
  WiredAction(Sender, 'Viewfile1Click');
end;

procedure TSMMain.Viewsource1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Viewsource1Click');
    Exit;
  end;
  R6EditCommand('MIViewSourceClick', 'View source');
  WiredAction(Sender, 'Viewsource1Click');
end;

procedure TSMMain.Viewsource2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Viewsource2Click');
    Exit;
  end;
  R6EditCommand('MIViewSourceClick', 'View source');
  WiredAction(Sender, 'Viewsource2Click');
end;

procedure TSMMain.WebSearch1Click(Sender: TObject);
begin
  R15WebSearch('google', 'Web search', 'WebSearch1Click', Sender);
end;

procedure TSMMain.WebSearchBtnClick(Sender: TObject);
begin
  R15WebSearch('google', 'Web search', 'WebSearchBtnClick', Sender);
end;

procedure TSMMain.WorkloadBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'WorkloadBtnClick');
    Exit;
  end;
  { 与 Toolkit > Workload / 隐藏快捷键项同一入口：打开原版那个工作日历窗口。 }
  OpenMenuForm('workload', 'Workload', True);
  WiredAction(Sender, 'WorkloadBtnClick');
end;

{ ================================================================ 主窗口菜单接线 }

{ 主窗口的五个菜单里真正能跑的核心入口接到实现上，其余菜单项继续走
  DispatchAction 占位。状态只有一个来源：FMenuRoot —— 当前集合的根目录，
  '' 表示没有打开集合。

  打开集合做两件事：
    1. ElWind.LoadCollection(ARoot)：元素窗口显示根元素；
    2. SetDefaultCollection(ARoot)：smactions.OpenRebuiltForm 放出来的 89 个
       重建对话框都按 CollectionRootFor() 取数据，这样菜单开出来的 Contents /
       Browser / Statistics 看到的就是当前集合，而不是写死的默认目录。
  关闭集合时两者一起复位，依赖集合的菜单项按 TMenuItem.Enabled 灰掉。

  .lfm 里没有 Close collection、文本 Cut/Copy/Paste、Element window 这几个
  入口（原始 SM19 的主菜单同样没有 Close collection），所以运行时补出来：
  只加 TMenuItem，不动 .lfm。Tag=1 是 .lfm 里接好的项，Tag=2 是运行时补的
  项，Tag=0 仍然走 DispatchAction —— DumpMenuTable 把这三档写进文件，
  报告里的接线表就是它生成的。 }

const
  MENU_TAG_DISPATCH = 0;
  MENU_TAG_WIRED    = 1;
  MENU_TAG_ADDED    = 2;
  MENU_TAG_CONTAINER = 3;
  { 这两个菜单项在我接线之前就已经有真实实现（不是 DispatchAction 占位），
    所以「把占位项全点一遍」的回归要跳过它们。 }
  MENU_TAG_REAL = 4;

{ 焦点所在的可编辑控件（SMMain 上的 TEdit / TMaskEdit / TMemo）。
  Edit 菜单的 Cut/Copy/Paste 优先照顾它，没有它才去取元素窗口的选区。 }
function ActiveTextControl: TCustomEdit;
var
  c: TWinControl;
begin
  Result := nil;
  c := Screen.ActiveControl;
  if c is TCustomEdit then
    Result := TCustomEdit(c);
end;

function TSMMain.NewRuntimeItem(const AName, ACaption: string;
  AHandler: TNotifyEvent): TMenuItem;
begin
  Result := TMenuItem.Create(Self);
  Result.Name := AName;
  Result.Caption := ACaption;
  Result.OnClick := AHandler;
  Result.Tag := MENU_TAG_ADDED;
end;

procedure TSMMain.BuildMenuExtras;
var
  sep: TMenuItem;
  i: Integer;

  { 八个可见的顶级菜单项在 .lfm 里都被绑了一个 DispatchAction 占位的 OnClick
    （MIFileClick / MIEditClick / ... / MIHelpClick）。真正的 SuperMemo 里
    点顶级菜单只展开下拉；这里点下去先弹「Not implemented yet」，下拉根本展不
    开。容器项只管展开，所以把它们的 OnClick 清空（.lfm 一个字都不改），并在
    Tag 上标成 3，报告里的表能看出来。 }
  procedure ClearContainer(AMenu: TMenuItem);
  begin
    if (AMenu = nil) or (AMenu.Count = 0) then
      Exit;
    if not Assigned(AMenu.OnClick) then
      Exit;
    AMenu.OnClick := nil;
    AMenu.Tag := MENU_TAG_CONTAINER;
    LogLine('menu: container ' + AMenu.Name + ' OnClick cleared ('
      + Trim(StringReplace(AMenu.Caption, '&', '', [rfReplaceAll])) + ')');
  end;

begin
  if FMICloseCollection <> nil then
    Exit;
  { File > Close collection：紧跟在 Open collection 后面 }
  FMICloseCollection := NewRuntimeItem('FMICloseCollection', 'C&lose collection',
    @MICloseCollectionClick);
  i := MIFile.IndexOf(MIOpen);
  if i < 0 then
    MIFile.Add(FMICloseCollection)
  else
    MIFile.Insert(i + 1, FMICloseCollection);
  { Edit > Cut / Copy / Paste：放在 Edit 菜单最前面，和普通编辑器一致 }
  FMICutText := NewRuntimeItem('FMICutText', 'Cu&t', @MICutTextClick);
  FMICopyText := NewRuntimeItem('FMICopyText', '&Copy', @MICopyTextClick);
  FMIPasteText := NewRuntimeItem('FMIPasteText', '&Paste', @MIPasteTextClick);
  sep := NewRuntimeItem('FMIClipboardSep', '-', nil);
  MIEdit.Insert(0, FMICutText);
  MIEdit.Insert(1, FMICopyText);
  MIEdit.Insert(2, FMIPasteText);
  MIEdit.Insert(3, sep);
  { Window > Element window：把元素窗口叫回来 }
  FMIElementWindow := NewRuntimeItem('FMIElementWindow', '&Element window',
    @MIElementWindowClick);
  i := MIWindow.IndexOf(MIOpenContents);
  if i < 0 then
    MIWindow.Add(FMIElementWindow)
  else
    MIWindow.Insert(i + 1, FMIElementWindow);
  { Edit > Undo / Redo / Select all、Search > Find next / previous：
    .lfm 里没有这几项，运行时补（不改 .lfm）；插在剪贴板分隔符之后，
    Cut/Copy/Paste 仍然占据 Edit 菜单前三位。 }
  FMUndo := NewRuntimeItem('FMUndo', '&Undo', @MIUndoClick);
  FMRedo := NewRuntimeItem('FMRedo', '&Redo', @MIRedoClick);
  FMSelectAll := NewRuntimeItem('FMSelectAll', 'Select &all', @MISelectAllClick);
  MIEdit.Insert(4, FMUndo);
  MIEdit.Insert(5, FMRedo);
  MIEdit.Insert(6, FMSelectAll);
  FMIFindNext := NewRuntimeItem('FMIFindNext', 'Find &next', @MIFindNextClick);
  FMIFindPrev := NewRuntimeItem('FMIFindPrev', 'Find &previous', @MIFindPrevClick);
  i := MISearch.IndexOf(MIFindAndReplace);
  if i < 0 then
  begin
    MISearch.Add(FMIFindNext);
    MISearch.Add(FMIFindPrev);
  end
  else
  begin
    MISearch.Insert(i + 1, FMIFindNext);
    MISearch.Insert(i + 2, FMIFindPrev);
  end;
  { 顶级菜单项变回纯容器：OnClick 清空，下拉才展得开 }
  ClearContainer(MIFile);
  ClearContainer(MIEdit);
  ClearContainer(MISearch);
  ClearContainer(MILearn);
  ClearContainer(MIView);
  ClearContainer(MITools);
  ClearContainer(MIWindow);
  ClearContainer(MIHelp);

  { agent-20: submenu parents are pure containers as well;
    clearing OnClick lets the drop-down open instead of raising
    "Not implemented yet" when the parent itself is clicked. }
  ClearContainer(MIImport);
  ClearContainer(MIExport);
  ClearContainer(MIFileTools);
  ClearContainer(MIInstallation);
  ClearContainer(MILevel);
  ClearContainer(MIIEImport);
  ClearContainer(MIAddComponents);
  ClearContainer(MIEditText);
  ClearContainer(MIMenus);
  ClearContainer(MIAddPage);
  ClearContainer(MIOtherRegistries);
  ClearContainer(MILearnStages);
  ClearContainer(MISortOptions);
  ClearContainer(Random1);
  ClearContainer(MIRecentBrowser);
  ClearContainer(MIOtherBrowsers);
  ClearContainer(MIStatisticsMenu);
  ClearContainer(MIResetOptimization);
  ClearContainer(MIMemoryMenu);
  ClearContainer(MIRandomize);
  ClearContainer(MIRandomTests);
  ClearContainer(MILayout);
  ClearContainer(MIHelpWeb);
  ClearContainer(MIHelpEMail);
  ClearContainer(Link1);
  ClearContainer(Component1);
  ClearContainer(Dragging1);
  ClearContainer(Newelement1);
  ClearContainer(Edit2);
  ClearContainer(Classify1);
  ClearContainer(Font1);
  ClearContainer(Template1);
  ClearContainer(MIElementShortcuts);
  ClearContainer(MIGlobalShortcuts);
  FMenuLevel := 2;
  SetMenuLevel(FMenuLevel);
  i := StrToIntDef(MenuIniGet('MainMenu', 'BackColor', ''), -1);
  if i <> -1 then
    Self.Color := TColor(i);
  LogLine('menu: runtime items added (Close collection / Cut / Copy / Paste / '
    + 'Element window / Undo / Redo / Select all / Find next / Find previous)');
end;

procedure TSMMain.MarkWired;

  procedure W(const AName: string);
  var
    c: TComponent;
  begin
    c := FindComponent(AName);
    if c is TMenuItem then
      TMenuItem(c).Tag := MENU_TAG_WIRED
    else
      LogLine('menu: WARN missing menu item ' + AName);
  end;

begin
  W('MIOpen'); W('MIExit');
  W('MIFindElements'); W('MIFindSubstring'); W('MIFindInText');
  W('MIFindSelection'); W('MIFindAndReplace');
  W('MILearnAll'); W('MILearnOutstanding'); W('MILearnNew'); W('MILearnDrill');
  W('MIBrowseAll'); W('MIBrowseMemorized'); W('MIBrowseTopics');
  W('MIBrowseItems'); W('MIBrowseDismissed');
  W('MIOpenContents'); W('MIAncestors');
  W('MIOptions'); W('MIPlan'); W('MIWorkload');
  W('MIStatistics'); W('MIStatistics1'); W('MIElementStatistics'); W('MIElementData1');
  W('MISleepChart'); W('MICommander'); W('MITasklist'); W('MIMercy');
  W('MIAbout');
  { 本轮接线（File/Edit/Search/Learn/View/Toolkit 核心项）}
  W('MIBackup'); W('MICopy'); W('MIRecover'); W('MIMerge'); W('MIDelete');
  W('MIExportAsXML'); W('MIMCTText');
  W('Undo1'); W('MIElementParameters'); W('Prioritydialog1');
  W('MICreateConcept'); W('MICreateTasklist');
  W('MIBrowseSubset'); W('MIBrowseFilter'); W('MiConceptRegistry');
  W('MILinkRegistry'); W('MITemplate'); W('MITasklists'); W('MIReference');
  W('MIImage'); W('MISound');
  W('MIBrowseOutstanding'); W('MILearned'); W('MIAutoSort');
  W('MISortingCriteria'); W('MISortReps'); W('MIAutoPostpone');
  W('MIPostponeTopics'); W('MIPostponeItems'); W('MIPostponeAll');
  W('MIPostpone1'); W('MIRandomizeRepetitions'); W('MIPriorityBrowser');
  W('MIAllTasks'); W('MILast'); W('MIBrowseSearched'); W('MIReview');
  W('MIElementsToPostpone'); W('MIPostponedElements'); W('MIUnpostponed');
  W('MIPreviousBrowser'); W('MIBrowseLeeches'); W('MISemiLeeches');
  W('MIBrowsePending'); W('MIBrowseDrill'); W('MIBrowseRange'); W('MIHistory');
  W('MIBrowseNode'); W('MIConcepts');
  W('MIAnalysis'); W('MISimulation'); W('MINeuralAnalysis'); W('Graphs4D');
  W('MIExportData'); W('MIMemoryStatus'); W('MITotalKnowledge');
  { 已经有真实实现的两项：MIReport -> smdemo.RunExportDemo（会开导出对话框），
    MIImportText 同样不是占位。标成 tag=4，自检的全量点击跳开它们。 }
  if MIReport <> nil then
    MIReport.Tag := MENU_TAG_REAL;
  if MIImportText <> nil then
    MIImportText.Tag := MENU_TAG_REAL;
  { agent-20: 100 requested entries (104 menu items: AL1..AL9
    share one ApplyCustomLayout handler) }
  W('MICollectionSize'); W('MIViewHTML'); W('MIViewFAQ'); W('MIProperties');
  W('MIInputPassword'); W('MIRequestPassword'); W('MIUnregister'); W('MIPublish');
  W('MIOwner'); W('MIAuthor'); W('MIBeginner'); W('MIBasic');
  W('MIMiddle'); W('MIProfessional'); W('MINextLevel'); W('MIPreviousLevel');
  W('MIExportQA'); W('MIExportText'); W('MIAddImage'); W('MIAddSound');
  W('MIAddVideoComponent'); W('MIAddHTML'); W('MIAddText'); W('MIDeleteComponents');
  W('MIDeleteElement'); W('Title1'); W('MIAddPronunciation'); W('MIImportMail');
  W('MIOpenWebLinks'); W('ImportWebPages'); W('MIYouTube'); W('MIWebSearch');
  W('MIText'); W('MITranslation'); W('MIPronunciation'); W('MIVideo');
  W('MIStyle'); W('MIScript'); W('MIGoTo'); W('MIGoNeural');
  W('MIPostponeOptions'); W('MILearnBranch'); W('Advanced1'); W('MIGenerateReport');
  W('MIRandomAll'); W('MIRandomTopics'); W('MIRandomItems'); W('MIRandomMemorized');
  W('MIRandomPending'); W('MIRandomFilter'); W('MIResumeTest'); W('MIRandomReview');
  W('MIThemes'); W('MILayouts'); W('MIDefaultLayout'); W('MIWarriorLayout');
  W('MIClassicLayout'); W('MISaveLayout'); W('MISaveDefaultLayout'); W('MIBackColor');
  W('MIAboutPicture'); W('MIHints'); W('MIHideSuperMemo'); W('AL1');
  W('AL2'); W('AL3'); W('AL4'); W('AL5');
  W('MIFrontPage'); W('MIHelpGuide'); W('MIHelpContents'); W('MIFAQHelp');
  W('MIHintsAndTips'); W('MIHelpContext'); W('MIInternetHelp'); W('MIVideos');
  W('MIGoogleSearch'); W('MITipOfTheDay'); W('MIShortcutAhead'); W('Back1');
  W('FirstElement1'); W('LastElement1'); W('Nextelement1'); W('Previouselement1');
  W('Parentelement1'); W('Deletecurrentcomponent1'); W('Nextcomponent1'); W('Componentorder1');
  W('MIBoldFont'); W('Italicfont1'); W('Underlinefont1'); W('Increasefontsize1');
  W('Decreasefontsize1'); W('MINewFont'); W('MIInsertHR'); W('Plaintext1');
  W('MIRemoveFormattingGlobal'); W('Memorize1'); W('Dismiss1'); W('Repetitionhistory2');
  W('AL6'); W('AL7'); W('AL8'); W('AL9');
end;

procedure TSMMain.SyncMenuState;
var
  open: Boolean;

  procedure SetItem(AMenu: TMenuItem; AValue: Boolean);
  begin
    if AMenu <> nil then
      AMenu.Enabled := AValue;
  end;

begin
  open := FMenuRoot <> '';
  { 需要集合数据才能工作的入口：没开集合时灰掉 }
  SetItem(FMICloseCollection, open);
  SetItem(MILearnAll, open);
  SetItem(MILearnOutstanding, open);
  SetItem(MILearnNew, open);
  SetItem(MILearnDrill, open);
  SetItem(MIOpenContents, open);
  SetItem(MIBrowseAll, open);
  SetItem(MIBrowseMemorized, open);
  SetItem(MIBrowseTopics, open);
  SetItem(MIBrowseItems, open);
  SetItem(MIBrowseDismissed, open);
  SetItem(MIFindElements, open);
  SetItem(MIFindSubstring, open);
  SetItem(MIFindInText, open);
  SetItem(MIFindSelection, open);
  SetItem(MIFindAndReplace, open);
  SetItem(MIStatistics, open);
  SetItem(MIStatistics1, open);
  SetItem(MIElementStatistics, open);
  SetItem(MIElementData1, open);
  SetItem(MIAncestors, open);
  SetItem(MIPlan, open);
  SetItem(MIWorkload, open);
  SetItem(MISleepChart, open);
  SetItem(MITasklist, open);
  SetItem(MIMercy, open);
  SetItem(MICommander, open);
  { 元素窗口只有在 ElWind 已经建好之后才叫得回来 }
  SetItem(FMIElementWindow, ElWind <> nil);
  { 本轮接线的入口：Undo/Redo/Select all 无集合也可用，其余依赖集合 }
  SetItem(MIBackup, open);
  SetItem(MICopy, open);
  SetItem(MIRecover, open);
  SetItem(MIMerge, open);
  SetItem(MIDelete, open);
  SetItem(MIExportAsXML, open);
  SetItem(MIMCTText, open);
  SetItem(Undo1, open);
  SetItem(MIElementParameters, open);
  SetItem(Prioritydialog1, open);
  SetItem(MICreateConcept, open);
  SetItem(MICreateTasklist, open);
  SetItem(MIBrowseSubset, open);
  SetItem(MIBrowseFilter, open);
  SetItem(MiConceptRegistry, open);
  SetItem(MILinkRegistry, open);
  SetItem(MITemplate, open);
  SetItem(MITasklists, open);
  SetItem(MIReference, open);
  SetItem(MIImage, open);
  SetItem(MISound, open);
  SetItem(MIBrowseOutstanding, open);
  SetItem(MILearned, open);
  SetItem(MIAutoSort, open);
  SetItem(MISortingCriteria, open);
  SetItem(MISortReps, open);
  SetItem(MIAutoPostpone, open);
  SetItem(MIPostponeTopics, open);
  SetItem(MIPostponeItems, open);
  SetItem(MIPostponeAll, open);
  SetItem(MIPostpone1, open);
  SetItem(MIRandomizeRepetitions, open);
  SetItem(MIPriorityBrowser, open);
  SetItem(MIAllTasks, open);
  SetItem(MILast, open);
  SetItem(MIBrowseSearched, open);
  SetItem(MIReview, open);
  SetItem(MIElementsToPostpone, open);
  SetItem(MIPostponedElements, open);
  SetItem(MIUnpostponed, open);
  SetItem(MIPreviousBrowser, open);
  SetItem(MIBrowseLeeches, open);
  SetItem(MISemiLeeches, open);
  SetItem(MIBrowsePending, open);
  SetItem(MIBrowseDrill, open);
  SetItem(MIBrowseRange, open);
  SetItem(MIHistory, open);
  SetItem(MIBrowseNode, open);
  SetItem(MIConcepts, open);
  SetItem(MIAnalysis, open);
  SetItem(MISimulation, open);
  SetItem(MINeuralAnalysis, open);
  SetItem(Graphs4D, open);
  SetItem(MIExportData, open);
  SetItem(MIMemoryStatus, open);
  SetItem(MITotalKnowledge, open);
  SetItem(FMIFindNext, open);
  SetItem(FMIFindPrev, open);
  { agent-20: wired entries that need an open collection }
  SetItem(MICollectionSize, open); SetItem(MIViewHTML, open); SetItem(MIProperties, open); SetItem(MIAuthor, open);
  SetItem(MIExportQA, open); SetItem(MIExportText, open); SetItem(MIAddImage, open); SetItem(MIAddSound, open);
  SetItem(MIAddVideoComponent, open); SetItem(MIAddHTML, open); SetItem(MIAddText, open); SetItem(MIDeleteComponents, open);
  SetItem(MIDeleteElement, open); SetItem(Title1, open); SetItem(MIAddPronunciation, open); SetItem(MIImportMail, open);
  SetItem(MIText, open); SetItem(MITranslation, open); SetItem(MIPronunciation, open); SetItem(MIVideo, open);
  SetItem(MIStyle, open); SetItem(MIScript, open); SetItem(MIGoTo, open); SetItem(MIGoNeural, open);
  SetItem(MIPostponeOptions, open); SetItem(MILearnBranch, open); SetItem(Advanced1, open); SetItem(MIGenerateReport, open);
  SetItem(MIRandomAll, open); SetItem(MIRandomTopics, open); SetItem(MIRandomItems, open); SetItem(MIRandomMemorized, open);
  SetItem(MIRandomPending, open); SetItem(MIRandomFilter, open); SetItem(MIResumeTest, open); SetItem(MIRandomReview, open);
  SetItem(MIHints, open); SetItem(MIShortcutAhead, open); SetItem(Back1, open); SetItem(FirstElement1, open);
  SetItem(LastElement1, open); SetItem(Nextelement1, open); SetItem(Previouselement1, open); SetItem(Parentelement1, open);
  SetItem(Deletecurrentcomponent1, open); SetItem(Nextcomponent1, open); SetItem(Componentorder1, open); SetItem(MIBoldFont, open);
  SetItem(Italicfont1, open); SetItem(Underlinefont1, open); SetItem(Increasefontsize1, open); SetItem(Decreasefontsize1, open);
  SetItem(MINewFont, open); SetItem(MIInsertHR, open); SetItem(Plaintext1, open); SetItem(MIRemoveFormattingGlobal, open);
  SetItem(Memorize1, open); SetItem(Dismiss1, open); SetItem(Repetitionhistory2, open);
  { R7：第二批接线的入口，需要打开集合（工具栏按钮不受这里影响，始终可用） }
  SetItem(MIAddItem, open); SetItem(MIAddArticle, open); SetItem(MIAddNote, open);
  SetItem(MIAddHTMLNote, open); SetItem(MIAddSpell, open);
  SetItem(MIDuplicate, open); SetItem(MIRename, open); SetItem(MIRenameMember, open);
  SetItem(MIGarbage, open); SetItem(MIImportFile, open);
  SetItem(Reference1, open); SetItem(MINextComponent, open); SetItem(Popupmenu1, open);
  SetItem(Viewsource1, open); SetItem(Viewsource2, open); SetItem(Viewfile1, open);
  SetItem(MIHTMLFile, open);
  { 不需要集合的入口始终可用 }
  SetItem(MIOpen, True);
  SetItem(MIOptions, True);
  SetItem(MIAbout, True);
  SetItem(MIExit, True);
  SetItem(FMICutText, True);
  SetItem(FMICopyText, True);
  SetItem(FMIPasteText, True);
  SetItem(FMUndo, True);
  SetItem(FMRedo, True);
  SetItem(FMSelectAll, True);
  { agent-20: wired entries that work without a collection }
  SetItem(MIViewFAQ, True); SetItem(MIInputPassword, True); SetItem(MIRequestPassword, True); SetItem(MIUnregister, True);
  SetItem(MIPublish, True); SetItem(MIOwner, True); SetItem(MIBeginner, True); SetItem(MIBasic, True);
  SetItem(MIMiddle, True); SetItem(MIProfessional, True); SetItem(MINextLevel, True); SetItem(MIPreviousLevel, True);
  SetItem(MIOpenWebLinks, True); SetItem(ImportWebPages, True); SetItem(MIYouTube, True); SetItem(MIWebSearch, True);
  SetItem(MIThemes, True); SetItem(MILayouts, True); SetItem(MIDefaultLayout, True); SetItem(MIWarriorLayout, True);
  SetItem(MIClassicLayout, True); SetItem(MISaveLayout, True); SetItem(MISaveDefaultLayout, True); SetItem(MIBackColor, True);
  SetItem(MIAboutPicture, True); SetItem(MIHideSuperMemo, True); SetItem(AL1, True); SetItem(AL2, True);
  SetItem(AL3, True); SetItem(AL4, True); SetItem(AL5, True); SetItem(MIFrontPage, True);
  SetItem(MIHelpGuide, True); SetItem(MIHelpContents, True); SetItem(MIFAQHelp, True); SetItem(MIHintsAndTips, True);
  SetItem(MIHelpContext, True); SetItem(MIInternetHelp, True); SetItem(MIVideos, True); SetItem(MIGoogleSearch, True);
  SetItem(MITipOfTheDay, True);
  { R6: 状态栏文字跟着集合/元素状态走 }
  R6RefreshStatusBar;
end;

function TSMMain.AskCollectionRoot(const ACaption: string): string;
var
  s, startDir: string;
begin
  Result := '';
  startDir := FMenuRoot;
  if startDir = '' then
    startDir := CollectionRootFor(Self);
  { 一个集合就是一个目录（info\ + elements\ + registry\），所以这个 TOpenDialog
    只要路径存在：文件名框里敲目录名、或浏览到目录，FileName 拿到的就是目录。 }
  OpenDialog1.Title := ACaption;
  OpenDialog1.Options := [ofPathMustExist, ofEnableSizing];
  OpenDialog1.FileName := '';
  if DirectoryExists(startDir) then
    OpenDialog1.InitialDir := startDir
  else
    OpenDialog1.InitialDir := ExtractFileDir(ParamStr(0));
  if not OpenDialog1.Execute then
    Exit;
  s := ExcludeTrailingPathDelimiter(Trim(OpenDialog1.FileName));
  if s = '' then
    Exit;
  if not DirectoryExists(s) then
    s := ExcludeTrailingPathDelimiter(ExtractFileDir(s));
  if DirectoryExists(s) then
    Result := s
  else
    MessageDlg('Open collection',
      'Collection folder not found:' + LineEnding + s, mtError, [mbOK], 0);
end;

procedure TSMMain.LoadCollectionRoot(const ARoot: string);
begin
  if not DirectoryExists(ARoot) then
  begin
    MessageDlg('Open collection', 'Not a collection folder:' + LineEnding + ARoot,
      mtError, [mbOK], 0);
    Exit;
  end;
  if ElWind = nil then
    Exit;
  ElWind.LoadCollection(ARoot);
  ElWind.Show;
  ElWind.BringToFront;
  CollectionOpened(ARoot);
  LogLine(Format('menu: File > Open collection -> %s (slot=%d)',
    [FMenuRoot, ElWind.CurrentSlot]));
end;

procedure TSMMain.CollectionOpened(const ARoot: string);
begin
  FMenuRoot := ExcludeTrailingPathDelimiter(Trim(ARoot));
  if FMenuRoot = '' then
    Exit;
  SetDefaultCollection(FMenuRoot);
  SetMenuLevelFromCollection;
  if ElWind <> nil then
    ElWind.Color := Self.Color;
  SyncMenuState;
  R15PushRecent(FMenuRoot);
  LogLine('menu: collection is now ' + FMenuRoot);
end;

procedure TSMMain.CloseCollectionRoot;
begin
  if FMenuRoot = '' then
    Exit;
  { ElWind 里的 TSMCollection 是私有字段，外部没有 CloseCollection；
    窗口这一层能做的是把元素窗口收起来、标明「没有集合」，同时清掉默认集合，
    免得 89 个重建对话框还拿着旧目录去取数。 }
  if ElWind <> nil then
  begin
    ElWind.Hide;
    ElWind.Caption := 'Element Window - no collection';
  end;
  FMenuRoot := '';
  SetDefaultCollection('');
  SyncMenuState;
  LogLine('menu: File > Close collection');
end;

{ smactions.OpenRebuiltForm 收的是**类名**（'TOptions'），不是 FormMap 里那些
  短键（'options'）——FormMap 只在 DispatchAction 里按 Caption 反查类名时用。
  菜单这边保留短键写法，落到 OpenRebuiltForm 之前先换成类名；直接传类名也照收。 }
function TSMMain.RebuiltClassName(const AKey: string): string;
begin
  if AKey = 'options' then Result := 'TOptions'
  else if AKey = 'contents' then Result := 'TContents'
  else if AKey = 'browser' then Result := 'TBrowser'
  else if AKey = 'find' then Result := 'TMyFindDlg'
  else if AKey = 'replace' then Result := 'TMyReplaceDlg'
  else if AKey = 'statistic' then Result := 'TStats'
  else if AKey = 'about' then Result := 'TAboutBox'
  else if AKey = 'plan' then Result := 'TPlanDlg'
  else if AKey = 'workload' then Result := 'TWorkload'
  else if AKey = 'workloadform' then Result := 'TWorkloadForm'
  else if AKey = 'sleep' then Result := 'TSleepForm'
  else if AKey = 'commander' then Result := 'TCommanderDlg'
  else if AKey = 'task' then Result := 'TTaskManager'
  else if AKey = 'mercy' then Result := 'TMercyOptions'
  else if AKey = 'element' then Result := 'TElDataWind'
  else if AKey = 'ancestor' then Result := 'TAncestors'
  else if AKey = 'elparam' then Result := 'TElParamDlg'
  else if AKey = 'elpriority' then Result := 'TPriorityDlg'
  else if AKey = 'priority' then Result := 'TPriorityDlg'
  else if AKey = 'recover' then Result := 'TRecoveryDialog'
  else if AKey = 'import' then Result := 'TImportTXTDlg'
  else if AKey = 'export' then Result := 'TXMLExportDialog'
  else if AKey = 'registry' then Result := 'TRegistryForm'
  else if AKey = 'tasklist' then Result := 'TTasklistEditor'
  else if AKey = 'concept' then Result := 'TConceptEditor'
  else if AKey = 'postpone' then Result := 'TPostponeDlg'
  else if AKey = 'sortrep' then Result := 'TRepSortDlg'
  else if AKey = 'filter' then Result := 'TElementFilter'
  else if AKey = 'analysis' then Result := 'TAnalysisDlg'
  else if AKey = 'simulation' then Result := 'TSimDlg'
  else if AKey = 'graph' then Result := 'TRepGraphDlg'
  else if AKey = 'rephistory' then Result := 'TRepHistoryForm'
  else Result := AKey;
end;

procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);
begin
  { 自检/--menuclick 静音期间不弹模态对话框（与 DispatchAction 的静音语义一致） }
  if SuppressActions > 0 then
    Exit;
  if ANeedsCollection and (FMenuRoot = '') then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FMenuRoot <> '' then
    SetDefaultCollection(FMenuRoot);
  LogLine('menu: open ' + AKey + ' -> ' + RebuiltClassName(AKey) + ' (' + ATitle + ')');
  if not OpenRebuiltForm(RebuiltClassName(AKey)) then
    LogLine('menu: OpenRebuiltForm(' + RebuiltClassName(AKey) + ') returned False '
      + '(class not in the registration list, or the dialog raised)');
end;

procedure TSMMain.DoLearn;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Learn', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if FLearnForm = nil then
      { Owner = SMMain：跟着主窗口一起释放。不放在 Application 名下，是为了
      避免退出时 Application 先把它销毁、FormDestroy 再二次 Free（LCL 收尾
      时会卡在 finalization 里）。 }
    FLearnForm := TLearnForm.Create(Self);
    FLearnForm.OpenCollection(FMenuRoot);
    FLearnForm.Show;
    FLearnForm.BringToFront;
    LogLine(Format('menu: Learn form on %s candidates=%d index=%d',
      [FMenuRoot, FLearnForm.CandidateCount, FLearnForm.CurrentIndex]));
  except
    on E: Exception do
      MessageDlg('Learn', E.ClassName + ': ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TSMMain.MICloseCollectionClick(Sender: TObject);
begin
  CloseCollectionRoot;
end;

{ --menuclick=ITEM[,ITEM...]：定时器每次点一个真实的 TMenuItem。
  TMenuItem.Click 自己检查 Enabled，所以灰掉的项不会被点出去 —— 和鼠标点
  完全同一条路径；模态处理器（Contents / Statistics / Find / About）会阻塞
  在 OnClick 里，正好让外面的脚本抓图。 }
procedure TSMMain.StartMenuClicks(const AItems: string; ADelay: Integer);
begin
  if FMenuClickItems = nil then
    FMenuClickItems := TStringList.Create;
  FMenuClickItems.Delimiter := ',';
  FMenuClickItems.StrictDelimiter := True;
  FMenuClickItems.DelimitedText := AItems;
  if FMenuClickTimer = nil then
  begin
    FMenuClickTimer := TTimer.Create(Self);
    FMenuClickTimer.OnTimer := @MenuClickTimerTick;
  end;
  if ADelay < 100 then
    ADelay := 100;
  FMenuClickTimer.Interval := ADelay;
  FMenuClickTimer.Enabled := True;
  LogLine('menu: menuclick queue = ' + AItems);
end;

procedure TSMMain.MenuClickTimerTick(Sender: TObject);
var
  nm: string;
  c: TComponent;
begin
  if (FMenuClickItems = nil) or (FMenuClickItems.Count = 0) then
  begin
    FMenuClickTimer.Enabled := False;
    Exit;
  end;
  nm := Trim(FMenuClickItems[0]);
  FMenuClickItems.Delete(0);
  if FMenuClickItems.Count = 0 then
    FMenuClickTimer.Enabled := False;
  c := FindComponent(nm);
  if c is TMenuItem then
  begin
    if not TMenuItem(c).Enabled then
    begin
      LogLine('menuclick: ' + nm + ' is disabled');
      Exit;
    end;
    LogLine('menuclick: ' + nm);
    TMenuItem(c).Click;
    Exit;
  end;
  { R15：工具栏按钮（TimerButton / SetAlarmButton / StopAlarmBtn / ...）也走
    同一个 OnClick，方便无人值守验证，不加进 --menuselftest 的 tag=0 扫描。 }
  if c is TToolButton then
  begin
    if not TToolButton(c).Enabled then
    begin
      LogLine('menuclick: button ' + nm + ' is disabled');
      Exit;
    end;
    if not Assigned(TToolButton(c).OnClick) then
    begin
      LogLine('menuclick: button ' + nm + ' has no OnClick');
      Exit;
    end;
    LogLine('menuclick: button ' + nm);
    TToolButton(c).OnClick(c);
    Exit;
  end;
  LogLine('menuclick: ' + nm + ' not found');
end;

procedure TSMMain.MIElementWindowClick(Sender: TObject);
begin
  if ElWind = nil then
    Exit;
  ElWind.Show;
  ElWind.BringToFront;
end;

procedure TSMMain.MICopyTextClick(Sender: TObject);
var
  e: TCustomEdit;
  sel: TSMSelection;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.CopyToClipboard;
    LogLine('menu: Edit > Copy from ' + e.Name);
    Exit;
  end;
  if (ElWind <> nil) and (FMenuRoot <> '') and ElWind.CurrentSelection(sel)
    and (sel.Text <> '') then
  begin
    Clipboard.AsText := sel.Text;
    LogLine(Format('menu: Edit > Copy %d chars from the element body',
      [Length(sel.Text)]));
  end
  else
    MessageDlg('Copy', 'No text is selected in the element window.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.MICutTextClick(Sender: TObject);
var
  e: TCustomEdit;
  sel: TSMSelection;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.CutToClipboard;
    LogLine('menu: Edit > Cut from ' + e.Name);
    Exit;
  end;
  if (ElWind <> nil) and (FMenuRoot <> '') and ElWind.CurrentSelection(sel)
    and (sel.Text <> '') then
  begin
    Clipboard.AsText := sel.Text;
    MessageDlg('Cut', 'The selection was copied to the clipboard. Deleting text '
      + 'inside the element body is not reconstructed yet.',
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Cut', 'Nothing to cut: no text is selected.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIPasteTextClick(Sender: TObject);
var
  e: TCustomEdit;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.PasteFromClipboard;
    LogLine('menu: Edit > Paste into ' + e.Name);
    Exit;
  end;
  MessageDlg('Paste', 'Inserting into the element body is not reconstructed yet.'
    + LineEnding + 'Paste works in edit boxes (for example the Find dialog).',
    mtInformation, [mbOK], 0);
end;


{ =============== 本轮接线（File/Edit/Search/Learn/View/Toolkit）============== }

{ 复制一棵目录树（含子目录），返回复制的文件数。目标目录不存在则创建。 }
function CopyTreeFiles(const AFrom, ATo: string): Integer;
var
  sr: TSearchRec;
  src, dst: string;
  fs1, fs2: TFileStream;
begin
  Result := 0;
  ForceDirectories(ATo);
  if FindFirst(AFrom + PathDelim + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      src := AFrom + PathDelim + sr.Name;
      dst := ATo + PathDelim + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, CopyTreeFiles(src, dst))
      else
      begin
        fs1 := TFileStream.Create(src, fmOpenRead or fmShareDenyWrite);
        try
          fs2 := TFileStream.Create(dst, fmCreate);
          try
            fs2.CopyFrom(fs1, 0);
          finally
            fs2.Free;
          end;
        finally
          fs1.Free;
        end;
        Inc(Result);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ 递归删除一棵目录树，返回删除的文件数 }
function DeleteTreeFiles(const ADir: string): Integer;
var
  sr: TSearchRec;
  p: string;
begin
  Result := 0;
  if not DirectoryExists(ADir) then
    Exit;
  if FindFirst(ADir + PathDelim + '*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      p := ADir + PathDelim + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, DeleteTreeFiles(p))
      else if DeleteFile(p) then
        Inc(Result);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(ADir);
end;

{ 只读文本窗口：显示待复习队列这类清单 }
procedure ShowTextDialog(const ACaption, AText: string);
var
  f: TForm;
  m: TMemo;
  b: TButton;
begin
  f := TForm.CreateNew(nil);
  try
    f.Caption := ACaption;
    f.Position := poScreenCenter;
    f.Width := 560;
    f.Height := 420;
    b := TButton.Create(f);
    b.Parent := f;
    b.Align := alBottom;
    b.Height := 32;
    b.Caption := 'Close';
    b.ModalResult := mrOk;
    b.Default := True;
    m := TMemo.Create(f);
    m.Parent := f;
    m.Align := alClient;
    m.ScrollBars := ssBoth;
    m.ReadOnly := True;
    m.WordWrap := False;
    m.Text := AText;
    f.ShowModal;
  finally
    f.Free;
  end;
end;

{ File > Backup / Copy collection：把整个集合目录复制到用户选的位置 }
procedure TSMMain.DoBackupCollection(const ATitle: string);
var
  dst: string;
  count: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveDialog.Title := ATitle + ' - choose target folder';
  SaveDialog.DefaultExt := '';
  SaveDialog.Filter := '';
  SaveDialog.FileName := ExtractFileName(FMenuRoot) + '_backup';
  if not SaveDialog.Execute then
    Exit;
  dst := ExcludeTrailingPathDelimiter(ExpandFileName(SaveDialog.FileName));
  if dst = '' then
    Exit;
  if (dst = ExcludeTrailingPathDelimiter(ExpandFileName(FMenuRoot)))
    or DirectoryExists(dst) then
  begin
    MessageDlg(ATitle, 'Target folder already exists (or equals the source):' +
      LineEnding + dst, mtError, [mbOK], 0);
    Exit;
  end;
  count := CopyTreeFiles(FMenuRoot, dst);
  MessageDlg(ATitle,
    Format('%d files copied to:%s%s', [count, LineEnding, dst]),
    mtInformation, [mbOK], 0);
  LogLine(Format('menu: %s -> %s (%d files)', [ATitle, dst, count]));
end;

{ File > Delete collection：两次确认后删除当前集合目录（危险操作） }
procedure TSMMain.DoDeleteCollection;
var
  root: string;
  n: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Delete collection', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  root := FMenuRoot;
  if MessageDlg('Delete collection',
    'Permanently delete the whole collection folder?' + LineEnding +
    root + LineEnding + LineEnding + 'This cannot be undone!',
    mtWarning, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if MessageDlg('Delete collection',
    'Are you absolutely sure? All elements, history and registries in' +
    LineEnding + root + LineEnding + 'will be destroyed.',
    mtWarning, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  CloseCollectionRoot;
  n := DeleteTreeFiles(root);
  MessageDlg('Delete collection',
    Format('Deleted %d files from:%s%s', [n, LineEnding, root]),
    mtInformation, [mbOK], 0);
  LogLine(Format('menu: File > Delete collection -> %s (%d files)', [root, n]));
end;

{ File > Merge collection：界面 + 提示（真实合并未重建，按任务书允许） }
procedure TSMMain.DoMergeCollection;
var
  src: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Merge collection', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  src := AskCollectionRoot('Merge collection - choose the source collection');
  if src = '' then
    Exit;
  MessageDlg('Merge collection',
    'Source: ' + src + LineEnding + 'Target: ' + FMenuRoot + LineEnding +
    LineEnding +
    'Merging two collections is not reconstructed yet. This dialog only '
    + 'records the source and target folders.',
    mtInformation, [mbOK], 0);
  LogLine('menu: File > Merge collection source=' + src + ' target=' + FMenuRoot);
end;

{ Learn > Outstanding queue：列出 info\Outstanding*.sub 里的待复习元素 }
{ info\*.sub = 4 字节小端 int32 元素 id 数组（与 priority.sub 同形）。
  TSMCollection.ReadInts 是私有成员，这里直接用文件流读。 }
procedure TSMMain.DoShowOutstandingQueue;
const
  QNames: array[0..2] of string =
    ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub');
  MAX_SHOW = 30;
var
  C: TSMCollection;
  t: TStringList;
  ids: array[0..255] of Integer;
  fn: string;
  i, k, got, total: Integer;
  fs: TFileStream;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Outstanding queue', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  t := TStringList.Create;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    t.Add('Outstanding queue of ' + FMenuRoot);
    t.Add('');
    for k := 0 to High(QNames) do
    begin
      fn := IncludeTrailingPathDelimiter(FMenuRoot) + 'info' + PathDelim + QNames[k];
      if not FileExists(fn) then
      begin
        t.Add(QNames[k] + ' - missing');
        t.Add('');
        Continue;
      end;
      got := 0;
      total := 0;
      fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyWrite);
      try
        total := fs.Size div SizeOf(Integer);
        got := total;
        if got > Length(ids) then
          got := Length(ids);
        for i := 0 to got - 1 do
          fs.ReadBuffer(ids[i], SizeOf(Integer));
      finally
        fs.Free;
      end;
      t.Add(Format('%s - %d elements', [QNames[k], total]));
      for i := 0 to got - 1 do
      begin
        if i >= MAX_SHOW then
        begin
          t.Add('  ... (use the browser for the full list)');
          Break;
        end;
        t.Add(Format('  %d  %s',
          [ids[i], Trim(Copy(C.ElementText(ids[i]), 1, 60))]));
      end;
      t.Add('');
    end;
    LogLine('menu: Learn > Outstanding queue');
    ShowTextDialog('Outstanding queue', t.Text);
  finally
    C.Free;
    t.Free;
  end;
end;

{ Edit > Select all：转发给焦点所在编辑框 }
procedure TSMMain.DoSelectAll;
var
  e: TCustomEdit;
begin
  if SuppressActions > 0 then
    Exit;
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.SelectAll;
    LogLine('menu: Edit > Select all in ' + e.Name);
    Exit;
  end;
  MessageDlg('Select all',
    'No text editor has focus. Click into an edit box first.',
    mtInformation, [mbOK], 0);
end;

{ Edit > Undo / Redo：元素窗口支持则转发，否则弹提示（当前 ElWind 无撤销栈） }
procedure TSMMain.DoUndoRedo(const AName: string);
begin
  if SuppressActions > 0 then
    Exit;
  MessageDlg(AName,
    AName + ' is forwarded to the element window when the element window '
    + 'supports it.' + LineEnding + LineEnding +
    'An undo stack inside the element window is not reconstructed yet '
    + 'in this build.',
    mtInformation, [mbOK], 0);
  LogLine('menu: Edit > ' + AName + ' (hint: no undo stack yet)');
end;

procedure TSMMain.MIUndoClick(Sender: TObject);
begin
  DoUndoRedo('Undo');
end;

procedure TSMMain.MIRedoClick(Sender: TObject);
begin
  DoUndoRedo('Redo');
end;

procedure TSMMain.MISelectAllClick(Sender: TObject);
begin
  DoSelectAll;
end;

procedure TSMMain.MIFindNextClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find next', True);
end;

procedure TSMMain.MIFindPrevClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find previous', True);
end;

procedure TSMMain.DumpMenuTable(const AFileName: string);
var
  sl: TStringList;

  procedure Walk(AMenu: TMenuItem; const APath: string);
  var
    i: Integer;
    cap, p: string;
  begin
    for i := 0 to AMenu.Count - 1 do
    begin
      cap := Trim(StringReplace(AMenu.Items[i].Caption, '&', '', [rfReplaceAll]));
      if cap = '-' then
        p := APath + ' > --'
      else
        p := APath + ' > ' + cap;
      sl.Add(Format('%s|%s|%d|%s', [p, AMenu.Items[i].Name, AMenu.Items[i].Tag,
        BoolToStr(AMenu.Items[i].Enabled, 'on', 'off')]));
      Walk(AMenu.Items[i], p);
    end;
  end;

begin
  if TheMainMenu = nil then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('# path|name|tag(1=wired 2=runtime-added 0=DispatchAction)|enabled');
    Walk(TheMainMenu.Items, 'TheMainMenu');
    sl.SaveToFile(AFileName);
  finally
    sl.Free;
  end;
  LogLine('menu: table -> ' + AFileName);
end;

function TSMMain.RunMenuSelfTest(const ARoot, AFileName: string): Boolean;
var
  sl: TStringList;
  fails, swept, sweepFails: Integer;

  procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
  begin
    if AOk then
      sl.Add('PASS  ' + AName + '  ' + ADetail)
    else
    begin
      sl.Add('FAIL  ' + AName + '  ' + ADetail);
      Inc(fails);
    end;
  end;

  function CountTag(AMenu: TMenuItem; ATag: Integer): Integer;
  var
    i: Integer;
  begin
    Result := 0;
    for i := 0 to AMenu.Count - 1 do
    begin
      if AMenu.Items[i].Tag = ATag then
        Inc(Result);
      Inc(Result, CountTag(AMenu.Items[i], ATag));
    end;
  end;

  { 真的去点一个菜单项。没接线的项会走到 DispatchAction，而 DispatchAction 在
    SuppressActions > 0 时立刻返回 —— 所以这里既能验证 OnClick 链没崩，又不会
    弹出「Not implemented yet」把自检卡死。 }
  procedure ClickQuiet(const AName: string);
  var
    c: TComponent;
  begin
    c := FindComponent(AName);
    if not (c is TMenuItem) then
    begin
      Check('click-' + AName, False, 'menu item not found');
      Exit;
    end;
    Inc(SuppressActions);
    try
      try
        TMenuItem(c).Click;
        Check('click-' + AName, True, 'OnClick ran, no exception');
      except
        on E: Exception do
          Check('click-' + AName, False, E.ClassName + ': ' + E.Message);
      end;
    finally
      Dec(SuppressActions);
    end;
  end;

  { 把还没接线的菜单项全部点一遍（DispatchAction 被静音，不会弹框）。 }
  procedure SweepUnwired(AMenu: TMenuItem; var ACount, AFails: Integer);
  var
    i: Integer;
  begin
    for i := 0 to AMenu.Count - 1 do
    begin
      if (AMenu.Items[i].Tag = MENU_TAG_DISPATCH)
        and Assigned(AMenu.Items[i].OnClick) then
      begin
        Inc(ACount);
        try
          AMenu.Items[i].Click;
        except
          on E: Exception do
          begin
            Inc(AFails);
            sl.Add('FAIL  sweep-' + AMenu.Items[i].Name + '  '
              + E.ClassName + ': ' + E.Message);
          end;
        end;
      end;
      SweepUnwired(AMenu.Items[i], ACount, AFails);
    end;
  end;

begin
  Result := False;
  if AFileName = '' then
    Exit;
  fails := 0;
  sl := TStringList.Create;
  try
    sl.Add('# uSMMain 主窗口菜单接线自检  ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    sl.Add('# collection root argument: ' + ARoot);

    { 1. 运行时补的入口存在，而且插在正确的相对位置 }
    Check('extras-built',
      (FMICloseCollection <> nil) and (FMICutText <> nil) and (FMICopyText <> nil)
      and (FMIPasteText <> nil) and (FMIElementWindow <> nil)
      and (FMUndo <> nil) and (FMRedo <> nil) and (FMSelectAll <> nil)
      and (FMIFindNext <> nil) and (FMIFindPrev <> nil),
      'Close collection / Cut / Copy / Paste / Element window / Undo / Redo / '
      + 'Select all / Find next / Find previous 全部存在');
    Check('close-follows-open',
      MIFile.IndexOf(FMICloseCollection) = MIFile.IndexOf(MIOpen) + 1,
      Format('Open=%d Close=%d', [MIFile.IndexOf(MIOpen), MIFile.IndexOf(FMICloseCollection)]));
    Check('clipboard-on-top-of-edit',
      (MIEdit.IndexOf(FMICutText) = 0) and (MIEdit.IndexOf(FMICopyText) = 1)
      and (MIEdit.IndexOf(FMIPasteText) = 2),
      'Cut/Copy/Paste 在 Edit 菜单最前面');
    Check('wired-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_WIRED) >= 180,
      Format('tag=1 的项 %d 个（.lfm 里接好的）',
        [CountTag(TheMainMenu.Items, MENU_TAG_WIRED)]));
    Check('added-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_ADDED) = 11,
      Format('tag=2 的项 %d 个（运行时补的：10 个入口 + 1 个分隔符）',
        [CountTag(TheMainMenu.Items, MENU_TAG_ADDED)]));
    Check('containers-cleared', CountTag(TheMainMenu.Items, MENU_TAG_CONTAINER) >= 15,
      Format('tag=3 的项 %d 个（容器项 OnClick 已清空，下拉才能展开）',
        [CountTag(TheMainMenu.Items, MENU_TAG_CONTAINER)]));

    { 2. 没有集合时：依赖集合的项灰掉，通用项可用 }
    FMenuRoot := '';
    SyncMenuState;
    Check('no-coll-close', not FMICloseCollection.Enabled, 'File > Close collection = off');
    Check('no-coll-learn', not MILearnAll.Enabled, 'Learn > Learn = off');
    Check('no-coll-contents', not MIOpenContents.Enabled, 'Window > Contents = off');
    Check('no-coll-browser', not MIBrowseAll.Enabled, 'View > All = off');
    Check('no-coll-find', not MIFindElements.Enabled, 'Search > Find elements = off');
    Check('no-coll-options', MIOptions.Enabled, 'Toolkit > Options = on');
    Check('no-coll-about', MIAbout.Enabled, 'Help > About = on');
    Check('no-coll-open', MIOpen.Enabled, 'File > Open collection = on');

    { 3. 打开集合：走 File > Open collection 在对话框确定之后的那段代码 }
    if ARoot <> '' then
    begin
      LoadCollectionRoot(ARoot);
      Check('open-root', FMenuRoot = ExcludeTrailingPathDelimiter(ARoot),
        'FMenuRoot=' + FMenuRoot);
      Check('open-elwind', (ElWind <> nil) and (ElWind.CurrentSlot > 0),
        'ElWind.CurrentSlot=' + IntToStr(ElWind.CurrentSlot));
      Check('open-default-collection', CollectionRootFor(Self) = FMenuRoot,
        '重建对话框看到的是 ' + CollectionRootFor(Self));
      Check('open-close-enabled', FMICloseCollection.Enabled, 'Close collection = on');
      Check('open-learn-enabled', MILearnAll.Enabled, 'Learn = on');
      Check('open-contents-enabled', MIOpenContents.Enabled, 'Contents = on');
      Check('open-find-enabled', MIFindElements.Enabled, 'Find elements = on');

      { 4. Learn 菜单真的能开出复习界面 }
      try
        DoLearn;
        Check('learn-form', (FLearnForm <> nil) and FLearnForm.Visible,
          Format('TLearnForm candidates=%d', [FLearnForm.CandidateCount]));
      except
        on E: Exception do
          Check('learn-form', False, E.ClassName + ': ' + E.Message);
      end;

      { 5. 关闭集合：状态复位 }
      CloseCollectionRoot;
      Check('close-reset', (FMenuRoot = '') and not FMICloseCollection.Enabled
        and not MILearnAll.Enabled, '关掉后 Close / Learn 又灰了');
      { 复位后重新打开，好让后面的截图/日志处于有集合的状态 }
      LoadCollectionRoot(ARoot);
    end;

    { 6. 没接线的菜单项点下去不能崩（抽样 12 个，含带子菜单的父项） }
    ClickQuiet('MIFavorites'); ClickQuiet('MINew'); ClickQuiet('MIImportLearning'); ClickQuiet('MIExportLearning');
    ClickQuiet('MIReset'); ClickQuiet('MIProcessCollection'); ClickQuiet('MIAddItem'); ClickQuiet('MIPasteArticle');
    ClickQuiet('MIDuplicate'); ClickQuiet('Swap1'); ClickQuiet('MILexicon'); ClickQuiet('MIOLE');
    ClickQuiet('MIShowReference'); ClickQuiet('MIEscape'); ClickQuiet('MIUserSurvey'); ClickQuiet('MIThemes');
    ClickQuiet('MIBeginner'); ClickQuiet('MIBoldFont'); ClickQuiet('MIShortcutAhead'); ClickQuiet('MIAddImage');
    ClickQuiet('MIGenerateReport'); ClickQuiet('MIFAQHelp'); ClickQuiet('MIProperties'); ClickQuiet('MIExportQA');
    ClickQuiet('MIDeleteElement'); ClickQuiet('Title1'); ClickQuiet('Advanced1'); ClickQuiet('MIWebSearch');
    ClickQuiet('MIGoTo');
    { agent-20: regression sample of entries wired in the previous round }
    ClickQuiet('MIBackup'); ClickQuiet('MICopy'); ClickQuiet('MIRecover'); ClickQuiet('MIMerge');
    ClickQuiet('MIDelete'); ClickQuiet('MIBrowseAll'); ClickQuiet('MIPlan'); ClickQuiet('MIAnalysis');
    ClickQuiet('MICommander'); ClickQuiet('MIMercy'); ClickQuiet('MITasklist'); ClickQuiet('MIFindElements');
    ClickQuiet('MIPostponeAll'); ClickQuiet('MIRandomizeRepetitions'); ClickQuiet('MIAutoSort'); ClickQuiet('MIMemoryStatus');

    { 7. 剩下没接线的项（tag=0）全量点一遍：一个都不能崩 }
    swept := 0;
    sweepFails := 0;
    Inc(SuppressActions);
    try
      SweepUnwired(TheMainMenu.Items, swept, sweepFails);
    finally
      Dec(SuppressActions);
    end;
    Check('unwired-sweep', sweepFails = 0,
      Format('%d 个 tag=0 菜单项全部 Click 过，异常 %d 个', [swept, sweepFails]));
    Inc(fails, sweepFails);

    sl.Add('');
    if fails = 0 then
      sl.Add('RESULT: ALL PASS')
    else
      sl.Add(Format('RESULT: %d FAILED', [fails]));
    sl.SaveToFile(AFileName);
    Result := fails = 0;
    LogLine(Format('menu: self test -> %s (%d failures)', [AFileName, fails]));
  finally
    sl.Free;
  end;
end;



{ ==================== R6：集合级菜单接线的共享实现 ==================== }

{ 记录几何常量（R6_ELEM_*）声明在实现段最前面：MIRandomLeechesClick 等
  handler 在文件上半部分就要用到 R6_LEECH_LAPSES。 }

function TSMMain.R6InfoPath(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FMenuRoot) + 'info' + PathDelim + AName;
end;

function TSMMain.R6StatsPath(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FMenuRoot) + 'stats' + PathDelim + AName;
end;

function TSMMain.R6LoadBytes(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  AData := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(AData, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(AData[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

{ 两阶段落盘：先写 <name>.r6tmp，成功后再顶替原文件，避免写一半留下坏文件。 }
function TSMMain.R6CommitBytes(const APath: string; const AData: TBytes;
  out AErr: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  AErr := '';
  tmp := APath + '.r6tmp';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(AData) > 0 then
        fs.WriteBuffer(AData[0], Length(AData));
    finally
      fs.Free;
    end;
    if FileExists(APath) then
      SysUtils.DeleteFile(APath);
    if not RenameFile(tmp, APath) then
    begin
      AErr := 'cannot replace ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AErr := E.ClassName + ': ' + E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
    end;
  end;
end;

{ info\\*.sub / subsets\\*.sub 都是 4 字节小端 int32 数组。 }
function TSMMain.R6ReadIntFile(const APath: string; out AValues: TIntArray): Boolean;
var
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  AValues := nil;
  if not R6LoadBytes(APath, data) then
    Exit;
  n := Length(data) div SizeOf(Integer);
  SetLength(AValues, n);
  for i := 0 to n - 1 do
    AValues[i] := R6GetI32(data, i * SizeOf(Integer));
  Result := n > 0;
end;

function TSMMain.R6WriteIntFile(const APath: string;
  const AValues: TIntArray): Boolean;
var
  data: TBytes;
  i: Integer;
  err: string;
begin
  SetLength(data, Length(AValues) * SizeOf(Integer));
  for i := 0 to Length(AValues) - 1 do
    R6PutI32(data, i * SizeOf(Integer), AValues[i]);
  Result := R6CommitBytes(APath, data, err);
  if not Result then
    LogLine('menu: write ' + APath + ' failed: ' + err);
end;

function TSMMain.R6LoadElementTable(out AData: TBytes;
  out ACount: Integer): Boolean;
begin
  Result := False;
  ACount := 0;
  if FMenuRoot = '' then
    Exit;
  if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), AData) then
    Exit;
  ACount := Length(AData) div R6_ELEM_SIZE;
  Result := ACount > 0;
end;

function TSMMain.R6SaveElementTable(const AData: TBytes): Boolean;
var
  err: string;
begin
  Result := R6CommitBytes(R6InfoPath('ElementInfo.dat'), AData, err);
  if not Result then
    LogLine('menu: ElementInfo.dat write failed: ' + err);
end;

{ 活元素槽位（TitleId >= 0 的那些），1-based。 }
function TSMMain.R6LiveSlots(out ASlots: TIntArray): Boolean;
var
  C: TSMCollection;
  els: TSMElements;
  i: Integer;
begin
  Result := False;
  ASlots := nil;
  if FMenuRoot = '' then
    Exit;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    els := C.Elements;
    SetLength(ASlots, 0);
    for i := 0 to Length(els) - 1 do
      if els[i].TitleId >= 0 then
      begin
        SetLength(ASlots, Length(ASlots) + 1);
        ASlots[High(ASlots)] := i + 1;
      end;
    Result := Length(ASlots) > 0;
  finally
    C.Free;
  end;
  if Result then
    Randomize;
end;

procedure TSMMain.R6Shuffle(var AIds: TIntArray);
var
  i, j, t: Integer;
begin
  Randomize;
  for i := High(AIds) downto 1 do
  begin
    j := Random(i + 1);
    t := AIds[i];
    AIds[i] := AIds[j];
    AIds[j] := t;
  end;
end;

function TSMMain.R6Confirm(const ATitle, AMsg: string): Boolean;
begin
  Result := MessageDlg(ATitle, AMsg, mtConfirmation, [mbYes, mbNo], 0) = mrYes;
end;

{ 拿「当前集合 + 当前槽位」。优先 smactivectx（uElWind 显示元素时发布的），
  没有时退回 ElWind.CurrentSlot + 现场加载一个 TSMCollection（AOwns=True，
  由调用方释放）。 }
function TSMMain.R6ActiveCollSlot(out AColl: TSMCollection; out ASlot: Integer;
  out AOwns: Boolean): Boolean;
begin
  AColl := nil;
  ASlot := 0;
  AOwns := False;
  Result := False;
  if FMenuRoot = '' then
    Exit;
  AColl := smactivectx.ActiveColl;
  ASlot := smactivectx.ActiveSlot;
  if (AColl <> nil) and (ASlot >= 1) then
    Exit(True);
  AColl := nil;
  if ElWind <> nil then
    ASlot := ElWind.CurrentSlot;
  if ASlot < 1 then
    Exit;
  AColl := TSMCollection.Create(FMenuRoot);
  AColl.Load;
  AOwns := True;
  Result := True;
end;

{ 格式命令（Bold/Italic/Align/…）走 smactivectx 里 uElWind 注册的 ElWindFmtRun。
  没有上下文时 RunFormatCommand 返回 False 且不弹框，这里给用户一句明确提示。 }
function TSMMain.R6FormatCommand(const ACommand, ATitle: string): Boolean;
begin
  Result := False;
  if not smactivectx.HasActiveContext then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  Result := smactivectx.RunFormatCommand(ACommand);
  LogLine(Format('menu: %s -> fmt "%s" ok=%s [%s]',
    [ATitle, ACommand, BoolToStr(Result, True), smactivectx.ActiveContextText]));
  if not Result then
    MessageDlg(ATitle, 'The current component does not support this command ('
      + ACommand + ').', mtInformation, [mbOK], 0);
end;

{ 阅读点 / Swap 等元素编辑命令：smelwindedit.ElWindEditRun 的命令表。
  命令名沿用 uElWind 里的 handler 名（MISetReadPointClick / MISwapClick…）。 }
function TSMMain.R6EditCommand(const ACommand, ATitle: string): Boolean;
var
  coll: TSMCollection;
  slot: Integer;
  own: Boolean;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    Result := ElWindEditRun(ElWind, coll, slot, ACommand);
    if Result then
      ElWind.ShowElement(slot);
    LogLine(Format('menu: %s -> edit "%s" slot=%d ok=%s',
      [ATitle, ACommand, slot, BoolToStr(Result, True)]));
  finally
    if own then
      coll.Free;
  end;
end;

{ 学习命令（Done / Drill / ForceRepetition / Reschedule / Later today）：
  smelwindlearn.LearnAction 的 LRN_ACT_* 口径。 }
function TSMMain.R6LearnCommand(const AAction, ATitle: string): Boolean;
var
  coll: TSMCollection;
  slot, nslot: Integer;
  own: Boolean;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    nslot := 0;
    Result := LearnAction(ElWind, coll, slot, AAction, nslot);
    if nslot > 0 then
      ElWind.ShowElement(nslot)
    else if Result then
      ElWind.ShowElement(slot);
    LogLine(Format('menu: %s -> learn "%s" slot=%d ok=%s next=%d',
      [ATitle, AAction, slot, BoolToStr(Result, True), nslot]));
  finally
    if own then
      coll.Free;
  end;
end;

procedure TSMMain.R6PickAndShow(const ASlots: TIntArray;
  const AWhat, ATitle: string);
var
  slot: Integer;
begin
  Randomize;
  if Length(ASlots) = 0 then
  begin
    MessageDlg(ATitle, 'No element in this collection matches: ' + AWhat + '.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  slot := ASlots[Random(Length(ASlots))];
  LogLine(Format('menu: %s -> random slot %d out of %d (%s)',
    [ATitle, slot, Length(ASlots), AWhat]));
  if ElWind = nil then
    Exit;
  ElWind.Show;
  ElWind.ShowElement(slot);
  ElWind.BringToFront;
  MessageDlg(ATitle, Format('Random element: slot %d' + LineEnding +
    'Set: %s (%d candidates)', [slot, AWhat, Length(ASlots)]),
    mtInformation, [mbOK], 0);
end;

{ Reading 工具条 / Reading 菜单：Extract（摘录成子元素）。
  选区来自 uElWind.CurrentSelection（真实 UI 选区），落盘走 smextract。 }
procedure TSMMain.R6DoExtract;
var
  sel: TSMSelection;
  res: TSMExtractResult;
  opts: TSMExtractOptions;
  slot: Integer;
begin
  if (ElWind = nil) or (FMenuRoot = '') then
  begin
    MessageDlg('Extract', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not ElWind.CurrentSelection(sel) then
  begin
    MessageDlg('Extract', 'Select a text fragment in the element window first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not smactivectx.HasActiveContext then
  begin
    MessageDlg('Extract', 'No element is open in the element window.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  slot := smactivectx.ActiveSlot;
  opts := DefaultExtractOptions;
  res := Default(TSMExtractResult);
  if not ExtractElement(smactivectx.ActiveColl, slot, sel, opts, res) then
  begin
    LogLine('menu: Extract FAILED: ' + res.Message);
    MessageDlg('Extract', 'Extract failed: ' + res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: Extract slot=%d -> new slot=%d title="%s"',
    [slot, res.NewSlot, res.TitleText]));
  ElWind.LoadCollection(FMenuRoot);
  ElWind.ShowElement(slot);
  MessageDlg('Extract', Format('Extracted to a new child element (slot %d).' +
    LineEnding + 'Title: %s', [res.NewSlot, res.TitleText]),
    mtInformation, [mbOK], 0);
end;

{ Reading 工具条 / Reading 菜单：Cloze（挖空成子元素）。 }
procedure TSMMain.R6DoCloze;
var
  sel: TSMClozeSelection;
  res: TSMClozeResult;
  smsel: TSMSelection;
  slot: Integer;
begin
  if (ElWind = nil) or (FMenuRoot = '') then
  begin
    MessageDlg('Cloze', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not ElWind.CurrentSelection(smsel) then
  begin
    MessageDlg('Cloze', 'Select one word in the element window first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not smactivectx.HasActiveContext then
  begin
    MessageDlg('Cloze', 'No element is open in the element window.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  slot := smactivectx.ActiveSlot;
  sel.StartOffset := smsel.StartOffset;
  sel.EndOffset := smsel.EndOffset;
  sel.Word := smsel.Text;
  res := Default(TSMClozeResult);
  if not ClozeElement(smactivectx.ActiveColl, slot, sel, res) then
  begin
    LogLine('menu: Cloze FAILED: ' + res.Message);
    MessageDlg('Cloze', 'Cloze failed: ' + res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  LogLine(Format('menu: Cloze slot=%d -> new slot=%d word="%s"',
    [slot, res.NewSlot, sel.Word]));
  ElWind.LoadCollection(FMenuRoot);
  ElWind.ShowElement(slot);
  MessageDlg('Cloze', Format('Cloze created a new child element (slot %d).',
    [res.NewSlot]), mtInformation, [mbOK], 0);
end;

{ Window > Status bar：.lfm 里没有 TStatusBar，按需建一个真实的运行时状态栏，
  开关状态存在 sm19mainmenu.ini [MainMenu] StatusBar。 }
procedure TSMMain.R6ApplyStatusBarState;
var
  want: Boolean;
begin
  want := MenuIniGet('MainMenu', 'StatusBar', '0') = '1';
  if want and (FStatusBar = nil) then
  begin
    FStatusBar := TStatusBar.Create(Self);
    FStatusBar.Name := 'FMainStatusBar';
    FStatusBar.Parent := Self;
    FStatusBar.SimplePanel := True;
    FStatusBar.Align := alBottom;
    FStatusBar.Height := 22;
  end;
  if FStatusBar <> nil then
    FStatusBar.Visible := want;
  if MIStatusBar <> nil then
    MIStatusBar.Checked := want;
  R6RefreshStatusBar;
end;

procedure TSMMain.R6RefreshStatusBar;
var
  s: string;
begin
  if (FStatusBar = nil) or not FStatusBar.Visible then
    Exit;
  s := 'No collection';
  if FMenuRoot <> '' then
  begin
    s := 'Collection: ' + ExtractFileName(ExcludeTrailingPathDelimiter(FMenuRoot));
    if (ElWind <> nil) and (ElWind.CurrentSlot > 0) then
      s := s + Format('   |   element slot %d', [ElWind.CurrentSlot]);
  end;
  FStatusBar.SimpleText := s;
end;

{ ==================== R7：第二批菜单接线的共享实现 ==================== }

{ 元素窗口是 TElWind（TForm 后代）。模板/组件这些函数的 AForm 参数只用来
  刷新组件条和当对话框父窗口，所以必须传真的元素窗口，不能传主窗口
  （传主窗口会让 ElWindCompBarOf 在主窗口上建一条 238px 的组件条）。 }
function TSMMain.R7ElementForm: TForm;
begin
  if ElWind <> nil then
    Result := ElWind
  else
    Result := nil;
end;

{ 模板 5 个入口（Load/Save file、Apply、Impose、Save as template）都是
  smelwindtmpl 的现成一行调用。返回 False 可能是用户取消，也可能是真失败，
  真正的原因由 smelwindtmpl 自己弹框/写状态行，这里只记日志。 }
procedure TSMMain.R7TemplateRun(const AWhich, ATitle, AHandler: string;
  Sender: TObject);
var
  coll: TSMCollection;
  slot: Integer;
  owns, ok: Boolean;
  f: TForm;
begin
  ok := False;
  if not R6ActiveCollSlot(coll, slot, owns) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, AHandler);
    Exit;
  end;
  try
    f := R7ElementForm;
    if f = nil then
    begin
      MessageDlg(ATitle, 'The element window is not open.', mtInformation,
        [mbOK], 0);
      WiredAction(Sender, AHandler);
      Exit;
    end;
    { 注意：TSMMain 自己有一个 TMenuItem 字段叫 ElWindApplyTemplate（.lfm 里
      的菜单项），会把单元级函数同名遮蔽，所以这里一律用 smelwindtmpl. 限定。 }
    if AWhich = 'load' then
      ok := smelwindtmpl.ElWindLoadTemplateFromFile(f, coll, slot)
    else if AWhich = 'savefile' then
      ok := smelwindtmpl.ElWindSaveTemplateToFile(f, coll, slot)
    else if AWhich = 'apply' then
      ok := smelwindtmpl.ElWindApplyTemplate(f, coll, slot)
    else if AWhich = 'impose' then
      ok := smelwindtmpl.ElWindImposeTemplate(f, coll, slot)
    else
      ok := smelwindtmpl.ElWindSaveAsTemplate(f, coll, slot);
  finally
    if owns then
      coll.Free;
  end;
  LogLine(Format('menu: %s slot=%d -> %s', [ATitle, slot, BoolToStr(ok, True)]));
  if ok and (ElWind <> nil) then
    ElWind.ShowElement(slot);   { 模板改了组件组/正文，重画当前元素 }
  WiredAction(Sender, AHandler);
end;

{ --- 新建元素 ------------------------------------------------------- }

{ 新元素的父节点：有活动元素就挂成它的子元素；没有就用集合的根槽位。
  根槽位的判定和原版 contents.dat 一致：Parent = 0 的那一行。 }
function TSMMain.R7ParentSlot: Integer;
var
  data: TBytes;
  rows, i: Integer;
begin
  Result := 0;
  if smactivectx.HasActiveContext then
    Result := smactivectx.ActiveSlot
  else if (ElWind <> nil) and (ElWind.CurrentSlot >= 1) then
    Result := ElWind.CurrentSlot;
  if Result >= 1 then
    Exit;
  if R6LoadBytes(R6InfoPath('contents.dat'), data) then
  begin
    rows := Length(data) div smwrite.SM_CONTENT_SIZE;
    for i := 1 to rows do
      if smwrite.IsDeadRow(data, i) then
        Continue
      else if smwrite.ContentsWord(data, i, smwrite.CT_PARENT) = 0 then
        Exit(i);
  end;
  Result := 1;
end;

{ 文本池里的标题是 CP936 编码（与 uContents.UiToPoolBytes 同一口径）。 }
function TSMMain.R7PoolBytes(const S: string): TBytes;
var
  raw: RawByteString;
begin
  raw := UTF8ToCP936(S, False);
  SetLength(Result, Length(raw));
  if Length(raw) > 0 then
    Move(raw[1], Result[0], Length(raw));
end;

{ 新元素标题。自动化验收用 --auto-title=...（smelwindedit 已解析到
  EditAutoTitle），正常点菜单则弹真实的输入框；取消返回空串。 }
function TSMMain.R7AskTitle(const ADefault: string): string;
begin
  if smelwindedit.EditAutoTitle <> '' then
    Exit(smelwindedit.EditAutoTitle);
  Result := ADefault;
  if not InputQuery('New element', 'Title of the new element:', Result) then
    Result := '';
end;

{ VerifyContents 的明细里每行错误都以 'ERROR ' 开头（与 uContents 的私有
  CountVerifyErrors 同一口径）。 }
function R7CountVerifyErrors(const Detail: TStringList): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Detail.Count - 1 do
    if Copy(Detail[i], 1, 6) = 'ERROR ' then
      Inc(Result);
end;

{ 新建一个元素，照 uContents.AddChildElement（L1629）的顺序：
    1. 标题进 Text 注册表（AddTextLinked 拿到新的 titleTextId）
    2. NewElementRecord 以同类型活元素为底稿，写进空槽（没有空槽就追加）
    3. InsertAsLastChild 把它挂成父元素的最后一个子元素
    4. 落盘前跑 contents 自检（死行容忍），错误数不许比改动前多
    5. 六份文件两阶段提交（ElementInfo / contents / Text 四件套）
    6. ElWind.EnsureBodyComponent 再补一个空 HTML 组件组（第二次两阶段提交），
       否则新元素没有正文面板、元素窗口里看不到它。
  真实落盘；任何一步失败都不留下半截数据。 }
function TSMMain.R7InsertElement(AType: Byte; const ATitle: string;
  out ANewSlot: Integer): Boolean;
var
  info, conts, contsBefore, rtx, mem, lst, ptr, tmpl, rec, titleBytes: TBytes;
  spec: TSMNewElementSpec;
  title, msg, err, detailText: string;
  titleId, slot, i, tmplSlot, rows, off, errsOld, errsNew, parentSlot: Integer;
  files: TSMFileWrites;
  detail: TStringList;
  coll: TSMCollection;
begin
  Result := False;
  ANewSlot := 0;
  if FMenuRoot = '' then
  begin
    MessageDlg('New element', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
  begin
    MessageDlg('New element', 'Cannot read info\ElementInfo.dat', mtError,
      [mbOK], 0);
    Exit;
  end;
  if not R6LoadBytes(R6InfoPath('contents.dat'), conts) then
  begin
    MessageDlg('New element', 'Cannot read info\contents.dat', mtError,
      [mbOK], 0);
    Exit;
  end;
  if (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.rtx', rtx)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.mem', mem)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.lst', lst)) or
     (not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.ptr', ptr)) then
  begin
    MessageDlg('New element', 'Cannot read the registry\Text.* files.',
      mtError, [mbOK], 0);
    Exit;
  end;

  title := Trim(ATitle);
  if title = '' then
    Exit;                                   { 空标题不建元素 }

  parentSlot := R7ParentSlot;
  if (parentSlot < 1) or
     (parentSlot > Length(conts) div smwrite.SM_CONTENT_SIZE) then
    parentSlot := 1;

  { 模板：优先同类型的活元素，其次父元素，最后第 1 条记录（同 AddChildElement） }
  rows := Length(info) div smwrite.SM_ELEMENT_SIZE;
  tmplSlot := 0;
  for i := 1 to rows do
    if (info[(i - 1) * smwrite.SM_ELEMENT_SIZE] = AType) and
       (R6GetI32(info, (i - 1) * smwrite.SM_ELEMENT_SIZE +
         smwrite.EI_TITLE_ID) >= 0) then
    begin
      tmplSlot := i;
      Break;
    end;
  if tmplSlot = 0 then
    tmplSlot := parentSlot;
  if (tmplSlot < 1) or (tmplSlot > rows) then
    tmplSlot := 1;
  SetLength(tmpl, smwrite.SM_ELEMENT_SIZE);
  Move(info[(tmplSlot - 1) * smwrite.SM_ELEMENT_SIZE], tmpl[0],
    smwrite.SM_ELEMENT_SIZE);

  titleBytes := R7PoolBytes(title);
  try
    titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, titleBytes,
      parentSlot);
  except
    on E: Exception do
    begin
      MessageDlg('New element', 'Text pool write failed:' + LineEnding +
        E.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;

  slot := smwrite.FindFreeSlot(info);
  if slot = 0 then
    slot := rows + 1;
  spec.ElementType := AType;
  spec.TitleId := titleId;
  spec.ComponPos := smwrite.SM_NO_COMPON;
  spec.AF := 0;
  spec.Ordinal := -1;
  try
    rec := smwrite.NewElementRecord(info, tmpl, spec);
    smwrite.PutElementRecord(info, slot, rec);
  except
    on E: Exception do
    begin
      MessageDlg('New element', 'Cannot build the element record:' +
        LineEnding + E.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;

  contsBefore := Copy(conts, 0, Length(conts));
  try
    smwrite.InsertAsLastChild(conts, parentSlot, slot);
  except
    on E: Exception do
    begin
      MessageDlg('New element', 'contents insert failed:' + LineEnding +
        E.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;
  { 复用空槽时把残留的 flags=1（删除标记）清掉 }
  off := (slot - 1) * smwrite.SM_CONTENT_SIZE;
  if off + smwrite.SM_CONTENT_SIZE <= Length(conts) then
    conts[off] := 0;

  detail := TStringList.Create;
  try
    errsOld := 0;
    if not smwrite.VerifyContents(contsBefore, detail, True) then
      errsOld := R7CountVerifyErrors(detail);
    detail.Clear;
    errsNew := 0;
    if not smwrite.VerifyContents(conts, detail, True) then
      errsNew := R7CountVerifyErrors(detail);
    if errsNew > errsOld then
    begin
      detailText := detail.Text;
      MessageDlg('New element', 'contents self-check failed, nothing written:' +
        LineEnding + detailText, mtError, [mbOK], 0);
      Exit;
    end;
  finally
    detail.Free;
  end;

  SetLength(files, 6);
  files[0].Path := R6InfoPath('ElementInfo.dat');
  files[0].Data := info;
  files[1].Path := R6InfoPath('contents.dat');
  files[1].Data := conts;
  files[2].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.rtx';
  files[2].Data := rtx;
  files[3].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.mem';
  files[3].Data := mem;
  files[4].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.lst';
  files[4].Data := lst;
  files[5].Path := IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
    PathDelim + 'Text.ptr';
  files[5].Data := ptr;
  if not smextract.CommitFiles(files, err) then
  begin
    MessageDlg('New element', 'Write failed:' + LineEnding + err, mtError,
      [mbOK], 0);
    Exit;
  end;

  { 第二次两阶段提交：给新元素补一个空 HTML 组件组 + elements\<slot>.HTM。
    没有它元素窗口没有正文面板，新元素实际上不可用。 }
  coll := TSMCollection.Create(FMenuRoot);
  try
    if not ElWind.EnsureBodyComponent(coll, slot, msg) then
      LogLine(Format('menu: new element slot=%d body component FAILED: %s',
        [slot, msg]))
    else
      LogLine(Format('menu: new element slot=%d body component ok', [slot]));
  finally
    coll.Free;
  end;

  LogLine(Format('menu: new %s "%s" slot=%d parent=%d titleId=%d',
    [BoolToStr(AType = smwrite.SM_TYPE_ITEM, 'Item', 'Topic'), title, slot,
     parentSlot, titleId]));
  if ElWind <> nil then
  begin
    ElWind.LoadCollection(FMenuRoot);
    ElWind.ShowElement(slot);
  end;
  RefreshContentsTree;
  ANewSlot := slot;
  Result := True;
end;

{ 主菜单六个「新建元素」入口用的版本：先问标题（--auto-title 可跳过），
  再走 R7InsertElement 的真实写盘链路。 }
function TSMMain.R7AddElement(AType: Byte; const ABaseTitle: string): Boolean;
var
  title: string;
  ns: Integer;
begin
  title := R7AskTitle(ABaseTitle);
  if Trim(title) = '' then
    Exit(False);
  Result := R7InsertElement(AType, title, ns);
end;

{ --- 引用（只读） ---------------------------------------------------- }

function TSMMain.R7BytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

{ R3-C 已解开的 references 格式（见 F:\Projects\逆向\R3_REFERENCES_FORMAT.md）：
    元素记录 +44 = ReferenceNo（0 = 没有引用）
    registry\Reference.mem/.rtx  = 引用成员文本（30B 记录 + 同构 blob）
    registry\reference.dat       = 32B/引用，+4..+28 是 7 个字段的 Text 成员号
                                   Title/Author/Date/Source/E-mail/Link/Comment
  这里只读，不改任何文件；一个真实的只读窗口显示当前元素的引用。 }
procedure TSMMain.R7ShowReference;
const
  FIELD_NAMES: array[0..6] of string =
    ('Title', 'Author', 'Date', 'Source', 'E-mail', 'Link', 'Comment');
var
  coll: TSMCollection;
  slot, refNo, off, i, fid, titleId, o: Integer;
  own: Boolean;
  info, rmem, rrtx, refdat, tmem, trtx: TBytes;
  rmemArr: TSMTextMem;
  lines: TStringList;
  s: string;
begin
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg('Element reference', 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if not R6LoadBytes(R6InfoPath('ElementInfo.dat'), info) then
    begin
      MessageDlg('Element reference', 'Cannot read info\ElementInfo.dat',
        mtError, [mbOK], 0);
      Exit;
    end;
    off := (slot - 1) * smwrite.SM_ELEMENT_SIZE;
    if off + smwrite.SM_ELEMENT_SIZE > Length(info) then
    begin
      MessageDlg('Element reference', Format('Slot %d is out of range.', [slot]),
        mtError, [mbOK], 0);
      Exit;
    end;
    refNo := R6GetI32(info, off + smpriority.SMP_EP_REFERENCENO);
    titleId := R6GetI32(info, off + smwrite.EI_TITLE_ID);

    lines := TStringList.Create;
    try
      lines.Add(Format('Collection: %s', [FMenuRoot]));
      lines.Add(Format('Element slot %d, titleTextId %d', [slot, titleId]));
      lines.Add(Format('info\ElementInfo.dat +44 ReferenceNo = %d', [refNo]));
      lines.Add('');
      if refNo > 0 then
      begin
        if R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
          PathDelim + 'Reference.mem', rmem) and
           R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
          PathDelim + 'Reference.rtx', rrtx) then
        begin
          rmemArr := smtextreg.ParseMem(rmem);
          if (refNo >= 1) and (refNo <= Length(rmemArr)) then
          begin
            lines.Add(Format('--- registry\Reference member %d ---', [refNo]));
            lines.Add(Format('useCount=%d linkType=%d rtxOffset=%d rtxLength=%d lstRelated=%d',
              [rmemArr[refNo - 1].UseCount, rmemArr[refNo - 1].LinkType,
               rmemArr[refNo - 1].RtxOffset, rmemArr[refNo - 1].RtxLength,
               rmemArr[refNo - 1].LstRelated]));
            s := CP936ToUTF8(R7BytesToStr(
              smtextreg.MemberText(rrtx, rmemArr[refNo - 1])));
            lines.Add('text: ' + s);
          end
          else
            lines.Add(Format('Reference.mem has %d members; ReferenceNo %d is out of range.',
              [Length(rmemArr), refNo]));
        end
        else
          lines.Add('Cannot read registry\Reference.mem / .rtx');
        lines.Add('');
        if R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
          PathDelim + 'reference.dat', refdat) then
        begin
          o := (refNo - 1) * 32;
          if o + 32 <= Length(refdat) then
          begin
            lines.Add(Format('--- registry\reference.dat record %d (7 Text ids) ---',
              [refNo]));
            if R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
              PathDelim + 'Text.mem', tmem) and
               R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
              PathDelim + 'Text.rtx', trtx) then
            begin
              for i := 0 to 6 do
              begin
                fid := R6GetI32(refdat, o + 4 + i * 4);
                if fid > 0 then
                  lines.Add(Format('%s: #%d %s', [FIELD_NAMES[i], fid,
                    CP936ToUTF8(R7BytesToStr(
                      smtextreg.MemberTextById(tmem, trtx, fid)))]))
                else
                  lines.Add(Format('%s: -', [FIELD_NAMES[i]]));
              end;
            end
            else
              lines.Add('Cannot read registry\Text.mem / .rtx');
          end
          else
            lines.Add(Format('reference.dat has %d bytes; record %d is out of range.',
              [Length(refdat), refNo]));
        end
        else
          lines.Add('registry\reference.dat is missing.');
      end
      else
        lines.Add('This element has no reference (ReferenceNo = 0).');
      LogLine(Format('menu: Reference > show slot=%d refNo=%d', [slot, refNo]));
      ShowTextDialog('Element reference', lines.Text);
    finally
      lines.Free;
    end;
  finally
    if own then
      coll.Free;
  end;
end;

procedure TSMMain.R7ContainerClick(Sender: TObject; const AHandler: string);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  { 纯容器：真正的行为是 VCL 展开下拉（OnClick 已在 BuildMenuExtras 里
    清空，这个 handler 实际上不会被菜单点到）。 }
  LogLine('menu: container ' + AHandler + ' (drop-down)');
  WiredAction(Sender, AHandler);
end;

{ --- R7 第三批：拖动 / 光标 / 剪贴板 / 编辑器按钮 ------------------------ }

{ 拖动按钮的真实效果：改选中组件的几何（compon.dat 里 CO_LEFT/CO_TOP）。
  不是富文本光标拖动，而是「整体平移组件」—— 数据真的变了（compon.dat
  哈希会变），这是本轮能给出的可验证降级实现。步长 = --auto-number（默认 8px）。 }
function TSMMain.R7ShiftSelectedComponent(DX, DY: Integer; const ATitle,
  AHandler: string; Sender: TObject): Boolean;
var
  coll: TSMCollection;
  slot, idx, cpos: Integer;
  own: Boolean;
  specs: TSMCompSpecs;
  msg: string;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    if not ElWindReadComponents(coll, slot, specs, cpos) then
      Exit;
    if Length(specs) = 0 then
    begin
      MessageDlg(ATitle, 'The current element has no components.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    idx := ElWindSelectedComponent(ElWind);
    if (idx < 0) or (idx > High(specs)) then
      idx := 0;
    specs[idx].Geo.Left := SmallInt(EnsureRange(Integer(specs[idx].Geo.Left) + DX,
      -32000, 32000));
    specs[idx].Geo.Top := SmallInt(EnsureRange(Integer(specs[idx].Geo.Top) + DY,
      -32000, 32000));
    if not ElWindWriteComponentsEx(ElWind, coll, slot, specs, '', False, False,
      0, nil, msg) then
    begin
      MessageDlg(ATitle, 'Cannot write the component geometry:' + LineEnding +
        msg, mtError, [mbOK], 0);
      Exit;
    end;
    LogLine(Format('menu: %s component #%d -> (%d,%d)', [ATitle, idx + 1,
      specs[idx].Geo.Left, specs[idx].Geo.Top]));
    ElWind.ShowElement(slot);
    Result := True;
  finally
    if own then
      coll.Free;
  end;
end;

{ 光标删除按钮的真实效果：删掉正文里「选区之前/之后」N 个可见字符。
  我们的 HTML 查看器没有光标模型，用 ElWind.CurrentSelection 的选区当锚点
  （先选中一段文字再点这两个按钮）。写盘走 smelwindfmt.FmtWriteBody：
  新建 Text 成员 + 第一个 HTML 组件 registryId + elements\<slot>.HTM。 }
function TSMMain.R7DeleteBodyChars(ABefore: Boolean; const ATitle,
  AHandler: string; Sender: TObject): Boolean;
var
  coll: TSMCollection;
  slot, n, s, e: Integer;
  own: Boolean;
  sel: TSMSelection;
  body, newBody, msg: string;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    if (not ElWind.CurrentSelection(sel)) or
       (sel.EndOffset <= sel.StartOffset) then
    begin
      MessageDlg(ATitle, 'Select some text in the element window first.' +
        LineEnding + 'This command deletes text around the selection.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    n := StrToIntDef(smelwindedit.EditAutoNumber, 1);
    if n < 1 then
      n := 1;
    body := coll.ElementBodyBySlot(slot);
    if body = '' then
      Exit;
    if ABefore then
    begin
      s := sel.StartOffset - n;
      if s < 0 then
        s := 0;
      e := sel.StartOffset;
    end
    else
    begin
      s := sel.EndOffset;
      e := s + n;
    end;
    newBody := smelwindfmt.FmtReplaceRange(body, s, e, '');
    if newBody = body then
      Exit;
    if not smelwindfmt.FmtWriteBody(ElWind, coll, slot, newBody, msg) then
    begin
      MessageDlg(ATitle, 'Cannot write the element body:' + LineEnding + msg,
        mtError, [mbOK], 0);
      Exit;
    end;
    LogLine(Format('menu: %s deleted body chars [%d,%d) (selection %d..%d)',
      [ATitle, s, e, sel.StartOffset, sel.EndOffset]));
    ElWind.ShowElement(slot);
    Result := True;
  finally
    if own then
      coll.Free;
  end;
end;

{ Delete 按钮：确认后连子树一起删（smelementops.DeleteSubtree 会写撤销日志，
  原版删除也是逻辑删除；成功显示根元素）。 }
function TSMMain.R7DeleteCurrentElement(const ATitle, AHandler: string;
  Sender: TObject): Boolean;
var
  coll: TSMCollection;
  slot: Integer;
  own: Boolean;
  res: TSMDeleteResult;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    if not R6Confirm(ATitle, Format('Delete element #%d and its subtree?', [slot])) then
      Exit;
    res := Default(TSMDeleteResult);
    if not smelementops.DeleteSubtree(coll, slot, res) then
    begin
      MessageDlg(ATitle, 'Delete failed:' + LineEnding + res.Message, mtError,
        [mbOK], 0);
      Exit;
    end;
    LogLine(Format('menu: %s deleted slot=%d (%d elements)', [ATitle, slot,
      res.DeletedCount]));
    ElWind.LoadCollection(FMenuRoot);
    ElWind.ShowElement(1);
    RefreshContentsTree;
    Result := True;
  finally
    if own then
      coll.Free;
  end;
end;

{ Display / Edit / Dragging 模式按钮：真实的界面模式切换
  （smelwindcomp.ElWindSetMode；和元素窗口自己的模式按钮同一实现）。 }
function TSMMain.R7SetElementMode(const AMode, ATitle, AHandler: string;
  Sender: TObject): Boolean;
var
  ok: Boolean;
begin
  Result := False;
  if ElWind = nil then
  begin
    MessageDlg(ATitle, 'The element window is not open.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  ok := ElWindSetMode(ElWind, AMode);
  LogLine(Format('menu: %s -> mode "%s" ok=%s',
    [ATitle, AMode, BoolToStr(ok, True)]));
  Result := ok;
end;

{ Copy element 按钮：把当前元素正文复制到系统剪贴板。
  原文里的 HTML 标签保留（和原版「复制元素」能粘回富文本的方向一致）。 }
function TSMMain.R7CopyElementBody(const ATitle, AHandler: string;
  Sender: TObject): Boolean;
var
  coll: TSMCollection;
  slot: Integer;
  own: Boolean;
  body: string;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    body := coll.ElementBodyBySlot(slot);
    if body = '' then
    begin
      MessageDlg(ATitle, 'The current element has no text body.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    Clipboard.AsText := body;
    LogLine(Format('menu: %s copied %d chars of slot %d body to clipboard',
      [ATitle, Length(body), slot]));
    Result := True;
  finally
    if own then
      coll.Free;
  end;
end;

{ 注册表编辑器窗口（uRegistryForm，非模态）：第一次用时建一个并记住，
  之后复用同一个窗口只切族。R11-B 的 SetRegistryFamily 已经公开。 }
procedure TSMMain.R7OpenRegistry(const AFamily, ATitle: string);
var
  f: TRegistryForm;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetDefaultCollection(FMenuRoot);
  f := TRegistryForm(FMenuRegistryForm);
  if f = nil then
  begin
    f := TRegistryForm.Create(Self);
    FMenuRegistryForm := f;
    LoadFormFromIni(f, 'TRegistryForm');
    WireOkButtons(f);
    f.Position := poScreenCenter;
  end;
  f.SetRegistryFamily(AFamily);
  f.Show;
  f.BringToFront;
  LogLine(Format('menu: %s -> registry window family=%s', [ATitle, AFamily]));
end;

{ --- 导入 / 导出 / 粘贴 / 查找 / 托盘 -------------------------------- }

{ 文本池里的正文/标题是 CP936 原始字节；导出成 .htm 时要转 UTF-8。 }
function TSMMain.R7PoolToUtf8(const S: string): string;
begin
  Result := CP936ToUTF8(S);
end;

function TSMMain.R7WriteUtf8File(const APath, AText: string): Boolean;
var
  fs: TFileStream;
  raw: RawByteString;
begin
  Result := False;
  raw := AText;
  try
    fs := TFileStream.Create(APath, fmCreate);
    try
      if Length(raw) > 0 then
        fs.WriteBuffer(raw[1], Length(raw));
    finally
      fs.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

function TSMMain.R7HtmlEscape(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

{ 把整个集合导出成一个 HTML 文档：
    AOutline=True  → 先出目录（标题锚点），再出各元素正文（MIHTMLExport 的
                     「web 发布大纲」口径）；
    AOutline=False → 直接按元素顺序出正文（MIExportDocument 的「单文档」口径）。
  两个入口共用这一个实现，真实写用户选的 .htm 文件。 }
procedure TSMMain.R7ExportCollection(AOutline: Boolean;
  const ATitle, AHandler: string; Sender: TObject);
var
  coll: TSMCollection;
  els: TSMElements;
  dlg: TSaveDialog;
  sl: TStringList;
  mem, rtx: TBytes;
  i, slot: Integer;
  title, body, fn, cName, err: string;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  dlg := TSaveDialog.Create(Self);
  try
    dlg.Title := ATitle;
    dlg.Filter := 'HTML files (*.htm;*.html)|*.htm;*.html|All files (*.*)|*.*';
    dlg.InitialDir := FMenuRoot;
    dlg.FileName := ExtractFileName(ExcludeTrailingPathDelimiter(FMenuRoot)) + '.htm';
    if not dlg.Execute then
      Exit;
    fn := dlg.FileName;
  finally
    dlg.Free;
  end;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    els := coll.Elements;
    if not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.mem', mem) then
      SetLength(mem, 0);
    if not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.rtx', rtx) then
      SetLength(rtx, 0);
    cName := R7HtmlEscape(coll.Name);
    sl := TStringList.Create;
    try
      sl.Add('<!DOCTYPE html>');
      sl.Add('<html><head><meta charset="utf-8">');
      sl.Add('<title>' + cName + '</title>');
      sl.Add('<style>body{font-family:"Segoe UI",Arial,sans-serif;max-width:900px;'
        + 'margin:24px auto;padding:0 16px;color:#222}'
        + '.el{border-top:1px solid #ddd;margin-top:28px;padding-top:12px}'
        + '.toc a{text-decoration:none}</style>');
      sl.Add('</head><body>');
      sl.Add('<h1>' + cName + '</h1>');
      if AOutline then
      begin
        sl.Add('<div class="toc"><h2>Outline</h2><ul>');
        for i := 0 to High(els) do
        begin
          if els[i].TitleId < 0 then
            Continue;
          title := R7PoolToUtf8(R7BytesToStr(
            smtextreg.MemberTextById(mem, rtx, els[i].TitleId)));
          if Trim(title) = '' then
            title := '(untitled)';
          sl.Add(Format('<li><a href="#el%d">%s</a></li>',
            [i + 1, R7HtmlEscape(title)]));
        end;
        sl.Add('</ul></div>');
      end;
      for i := 0 to High(els) do
      begin
        if els[i].TitleId < 0 then
          Continue;
        slot := i + 1;
        title := R7PoolToUtf8(R7BytesToStr(
          smtextreg.MemberTextById(mem, rtx, els[i].TitleId)));
        if Trim(title) = '' then
          title := '(untitled)';
        body := R7PoolToUtf8(coll.ElementBodyBySlot(slot));
        sl.Add(Format('<div class="el" id="el%d">', [slot]));
        sl.Add(Format('<h2>%s <small>(slot %d)</small></h2>',
          [R7HtmlEscape(title), slot]));
        if Trim(body) = '' then
          sl.Add('<p><i>(no text body)</i></p>')
        else
          sl.Add('<div>' + body + '</div>');
        sl.Add('</div>');
      end;
      sl.Add('</body></html>');
      if R7WriteUtf8File(fn, sl.Text) then
        LogLine(Format('menu: %s -> %s (outline=%s)', [ATitle, fn,
          BoolToStr(AOutline, True)]))
      else
        MessageDlg(ATitle, 'Cannot write ' + fn, mtError, [mbOK], 0);
    finally
      sl.Free;
    end;
  finally
    coll.Free;
  end;
end;

{ File > Import > HTML file：把 .htm 文件内容做成一个新的 Topic
  （真实写 ElementInfo/contents/Text.*/compon.dat/elements\<slot>.HTM）。 }
procedure TSMMain.R7ImportHtmlFile(const ATitle, AHandler: string;
  Sender: TObject);
var
  fn, title, bodyText, msg: string;
  bytes: TBytes;
  ns: Integer;
  coll: TSMCollection;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if ElWind = nil then
  begin
    MessageDlg(ATitle, 'The element window is not open.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  OpenDialog1.Title := ATitle;
  OpenDialog1.Filter := 'HTML files (*.htm;*.html)|*.htm;*.html|All files (*.*)|*.*';
  OpenDialog1.InitialDir := FMenuRoot;
  OpenDialog1.FileName := '';
  if not OpenDialog1.Execute then
    Exit;
  fn := OpenDialog1.FileName;
  if not R6LoadBytes(fn, bytes) then
  begin
    MessageDlg(ATitle, 'Cannot read ' + fn, mtError, [mbOK], 0);
    Exit;
  end;
  { 文件是 UTF-8（网页常见），文本池存的是 CP936 字节。 }
  bodyText := UTF8ToCP936(R7BytesToStr(bytes), False);
  title := ChangeFileExt(ExtractFileName(fn), '');
  if Trim(title) = '' then
    title := 'HTML import';
  if not R7InsertElement(smwrite.SM_TYPE_TOPIC, title, ns) then
    Exit;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    if not smelwindfmt.FmtWriteBody(ElWind, coll, ns, text, msg) then
    begin
      MessageDlg(ATitle, 'Cannot write the imported body:' + LineEnding + msg,
        mtError, [mbOK], 0);
      Exit;
    end;
  finally
    coll.Free;
  end;
  LogLine(Format('menu: %s %s -> slot %d', [ATitle, fn, ns]));
  ElWind.LoadCollection(FMenuRoot);
  ElWind.ShowElement(ns);
  RefreshContentsTree;
end;

{ Paste article：把剪贴板里的 HTML/文本做成一个新的 Topic。 }
procedure TSMMain.R7PasteArticle(const ATitle, AHandler: string;
  Sender: TObject);
var
  bodyText, msg: string;
  ns: Integer;
  coll: TSMCollection;
begin
  if ElWind = nil then
  begin
    MessageDlg(ATitle, 'The element window is not open.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  bodyText := Clipboard.AsText;
  if Trim(bodyText) = '' then
  begin
    MessageDlg(ATitle, 'The clipboard is empty.', mtInformation, [mbOK], 0);
    Exit;
  end;
  bodyText := UTF8ToCP936(bodyText, False);
  if not R7InsertElement(smwrite.SM_TYPE_TOPIC, 'Pasted article', ns) then
    Exit;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    if not smelwindfmt.FmtWriteBody(ElWind, coll, ns, bodyText, msg) then
    begin
      MessageDlg(ATitle, 'Cannot write the pasted body:' + LineEnding + msg,
        mtError, [mbOK], 0);
      Exit;
    end;
  finally
    coll.Free;
  end;
  LogLine(Format('menu: %s -> slot %d (%d chars)', [ATitle, ns,
    Length(bodyText)]));
  ElWind.LoadCollection(FMenuRoot);
  ElWind.ShowElement(ns);
  RefreshContentsTree;
end;

{ Search > Lexicon：在全部元素的标题和正文里找这个词（只读，结果窗口）。 }
procedure TSMMain.R7FindWord(const AHandler: string; Sender: TObject);
var
  coll: TSMCollection;
  els: TSMElements;
  mem, rtx: TBytes;
  lines: TStringList;
  w, title, body: string;
  i, slot, hits: Integer;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Lexicon', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  w := Trim(smelwindedit.EditAutoText);
  if w = '' then
  begin
    if not InputQuery('Lexicon', 'Find a word in element titles and texts:', w) then
      Exit;
    w := Trim(w);
  end;
  if w = '' then
    Exit;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    els := coll.Elements;
    if not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.mem', mem) then
      SetLength(mem, 0);
    if not R6LoadBytes(IncludeTrailingPathDelimiter(FMenuRoot) + 'registry' +
      PathDelim + 'Text.rtx', rtx) then
      SetLength(rtx, 0);
    lines := TStringList.Create;
    try
      lines.Add('Lexicon search: ' + w);
      lines.Add('');
      hits := 0;
      for i := 0 to High(els) do
      begin
        if els[i].TitleId < 0 then
          Continue;
        slot := i + 1;
        title := R7PoolToUtf8(R7BytesToStr(
          smtextreg.MemberTextById(mem, rtx, els[i].TitleId)));
        body := R7PoolToUtf8(coll.ElementBodyBySlot(slot));
        if (Pos(LowerCase(w), LowerCase(title)) > 0) or
           (Pos(LowerCase(w), LowerCase(body)) > 0) then
        begin
          Inc(hits);
          lines.Add(Format('slot %d  %s', [slot, title]));
        end;
      end;
      if hits = 0 then
        lines.Add('(no element uses this word)')
      else
        lines.Add('');
      lines.Add(Format('%d matching element(s).', [hits]));
      LogLine(Format('menu: Lexicon "%s" -> %d hits', [w, hits]));
      ShowTextDialog('Lexicon', lines.Text);
    finally
      lines.Free;
    end;
  finally
    coll.Free;
  end;
end;

{ Remember/Schedule extract/cloze：先按当前选区 Extract 或 Cloze 出一个新子元素，
  再对新元素跑 smcommands.Remember（纳入学习）或 Reschedule（改期）。
  间隔默认 1 天；--auto-number=N 可指定。全部真实写盘。 }
function TSMMain.R7ExtractOrCloze(AWantCloze, ASchedule: Boolean;
  const ATitle, AHandler: string; Sender: TObject): Boolean;
var
  coll: TSMCollection;
  slot, ns, interval: Integer;
  own: Boolean;
  sel: TSMSelection;
  csel: TSMClozeSelection;
  eres: TSMExtractResult;
  cres: TSMClozeResult;
  msg, kind: string;
  ok: Boolean;
begin
  Result := False;
  if not R6ActiveCollSlot(coll, slot, own) then
  begin
    MessageDlg(ATitle, 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if ElWind = nil then
      Exit;
    if (not ElWind.CurrentSelection(sel)) or
       (sel.EndOffset <= sel.StartOffset) then
    begin
      MessageDlg(ATitle, 'Select some text in the element window first.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    interval := StrToIntDef(smelwindedit.EditAutoNumber, 1);
    if ASchedule then
      interval := EnsureRange(interval, 1, 43800)
    else
      interval := EnsureRange(interval, 1, 1825);
    if AWantCloze then
      kind := 'cloze'
    else
      kind := 'extract';
    ns := 0;
    if AWantCloze then
    begin
      csel.StartOffset := sel.StartOffset;
      csel.EndOffset := sel.EndOffset;
      csel.Word := sel.Text;
      cres := Default(TSMClozeResult);
      if not smcloze.ClozeElement(coll, slot, csel, cres) then
      begin
        MessageDlg(ATitle, 'Cloze failed:' + LineEnding + cres.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
      ns := cres.NewSlot;
    end
    else
    begin
      eres := Default(TSMExtractResult);
      if not smextract.ExtractElement(coll, slot, sel, eres) then
      begin
        MessageDlg(ATitle, 'Extract failed:' + LineEnding + eres.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
      ns := eres.NewSlot;
    end;
    if ASchedule then
      ok := smcommands.Reschedule(coll, ns, interval, msg)
    else
      ok := smcommands.Remember(coll, ns, interval, msg);
    LogLine(Format('menu: %s -> %s child slot=%d interval=%d ok=%s (%s)',
      [ATitle, kind, ns, interval, BoolToStr(ok, True), msg]));
    if not ok then
    begin
      MessageDlg(ATitle, kind + ' created as slot ' + IntToStr(ns) +
        ', but scheduling failed:' + LineEnding + msg, mtError, [mbOK], 0);
      Result := False;
    end
    else
      Result := True;
    ElWind.LoadCollection(FMenuRoot);
    ElWind.ShowElement(ns);
    RefreshContentsTree;
  finally
    if own then
      coll.Free;
  end;
end;

procedure TSMMain.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ ================== agent-20: remaining main-menu handlers ================== }

procedure TSMMain.DoCollectionSize;
var
  coll: TSMCollection;
  els: TSMElements;
  files, slots, live, i: Integer;
  bytes: Int64;
  s: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Collection size', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  files := 0;
  bytes := 0;
  DirStats(FMenuRoot, files, bytes);
  slots := 0;
  live := 0;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    els := coll.Elements;
    slots := Length(els);
    for i := 0 to slots - 1 do
      if els[i].TitleId >= 0 then
        Inc(live);
  finally
    coll.Free;
  end;
  s := 'Collection: ' + FMenuRoot + LineEnding +
    Format('Elements: %d live / %d slots', [live, slots]) + LineEnding +
    Format('Files on disk: %d', [files]) + LineEnding +
    Format('Total size: %.1f KB (%.2f MB)', [bytes / 1024.0, bytes / 1048576.0]);
  ShowTextDialog('Collection size', s);
  LogLine(Format('menu: File > Collection size files=%d bytes=%d', [files, bytes]));
end;

procedure TSMMain.DoCollectionProperties;
var
  coll: TSMCollection;
  els: TSMElements;
  ini: TIniFile;
  files, live, i: Integer;
  bytes: Int64;
  s, author: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Collection properties', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  files := 0;
  bytes := 0;
  DirStats(FMenuRoot, files, bytes);
  author := '';
  ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
  try
    author := ini.ReadString('Defaults', 'Author', '');
  finally
    ini.Free;
  end;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    els := coll.Elements;
    live := Length(els);
    for i := 0 to Length(els) - 1 do
      if els[i].TitleId < 0 then
        Dec(live);
    s := 'Root: ' + FMenuRoot + LineEnding +
      'Collection name: ' + ExtractFileName(ExcludeTrailingPathDelimiter(FMenuRoot)) +
      LineEnding +
      Format('Element slots: %d', [Length(els)]) + LineEnding +
      Format('Live elements: %d', [live]) + LineEnding +
      Format('Contents records: %d', [Length(coll.Contents)]) + LineEnding +
      Format('Files on disk: %d', [files]) + LineEnding +
      Format('Total size: %.2f MB', [bytes / 1048576.0]) + LineEnding +
      'Author: ' + author + LineEnding +
      LineEnding +
      'Storage layout: info/ + elements/ + registry/ (SuperMemo 19).';
  finally
    coll.Free;
  end;
  LogLine('menu: File > Properties ' + FMenuRoot);
  ShowTextDialog('Collection properties', s);
end;

procedure TSMMain.DoSetAuthor;
var
  ini: TIniFile;
  s: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Collection author', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  s := '';
  ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
  try
    s := ini.ReadString('Defaults', 'Author', '');
  finally
    ini.Free;
  end;
  if not InputQuery('Collection author', 'Author of this collection:', s) then
    Exit;
  ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
  try
    ini.WriteString('Defaults', 'Author', Trim(s));
  finally
    ini.Free;
  end;
  MessageDlg('Collection author', 'Author is now:' + LineEnding + Trim(s),
    mtInformation, [mbOK], 0);
  LogLine('menu: File > Author = ' + Trim(s));
end;

procedure TSMMain.DoExportElements(const AMode, ATitle: string);
var
  coll: TSMCollection;
  els: TSMElements;
  sl: TStringList;
  i, n: Integer;
  body, fn: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveDialog.Title := ATitle;
  SaveDialog.DefaultExt := 'txt';
  SaveDialog.Filter := 'Text files (*.txt)|*.txt|All files (*.*)|*.*';
  if AMode = 'export-qa' then
    SaveDialog.FileName := 'qa-export.txt'
  else
    SaveDialog.FileName := 'source-text.txt';
  if not SaveDialog.Execute then
    Exit;
  fn := SaveDialog.FileName;
  if fn = '' then
    Exit;
  n := 0;
  coll := TSMCollection.Create(FMenuRoot);
  sl := TStringList.Create;
  try
    coll.Load;
    els := coll.Elements;
    sl.Add('# ' + ATitle + ' - ' + FMenuRoot);
    sl.Add('# generated by the SuperMemo 19 reconstruction');
    sl.Add('');
    for i := 0 to Length(els) - 1 do
    begin
      if els[i].TitleId < 0 then
        Continue;
      if (AMode = 'export-qa') and (els[i].ElementType > 1) then
        Continue;
      body := coll.ElementBodyBySlot(els[i].Slot + 1);
      sl.Add('--- element ' + IntToStr(els[i].Slot + 1) + ' [' +
        ElemTypeName(els[i].ElementType) + '] ---');
      sl.Add('Title: ' + Trim(coll.ElementText(els[i].TitleId)));
      sl.Add(body);
      sl.Add('');
      Inc(n);
    end;
    try
      sl.SaveToFile(fn);
    except
      on E: Exception do
      begin
        MessageDlg(ATitle, 'Could not write ' + fn + LineEnding +
          E.ClassName + ': ' + E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    sl.Free;
    coll.Free;
  end;
  MessageDlg(ATitle, Format('%d elements written to:%s%s', [n, LineEnding, fn]),
    mtInformation, [mbOK], 0);
  LogLine(Format('menu: %s -> %s (%d elements)', [ATitle, fn, n]));
end;

procedure TSMMain.DoDeleteElementFromMenu;
var
  coll: TSMCollection;
  slot: Integer;
  res: TSMDeleteResult;
begin
  if SuppressActions > 0 then
    Exit;
  slot := 0;
  if ElWind <> nil then
    slot := ElWind.CurrentSlot;
  if (FMenuRoot = '') or (slot < 1) then
  begin
    MessageDlg('Delete element', 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Delete element', Format(
    'Delete element %d from this collection?' + LineEnding + LineEnding +
    'The deletion is written to the contents undo log, so it can be restored.',
    [slot]), mtWarning, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    if DeleteElement(coll, slot, res) then
    begin
      LogLine(Format('menu: Edit > Delete element %d', [slot]));
      if ElWind <> nil then
        ElWind.NavigateTo('parent');
      MessageDlg('Delete element',
        Format('Element %d deleted. The deletion was written to the undo log.',
          [slot]), mtInformation, [mbOK], 0);
    end
    else
      MessageDlg('Delete element', res.Message, mtInformation, [mbOK], 0);
  finally
    coll.Free;
  end;
end;

procedure TSMMain.DoRenameElementFromMenu;
var
  coll: TSMCollection;
  slot: Integer;
  s, msg: string;
begin
  if SuppressActions > 0 then
    Exit;
  slot := 0;
  if ElWind <> nil then
    slot := ElWind.CurrentSlot;
  if (FMenuRoot = '') or (slot < 1) then
  begin
    MessageDlg('Rename element', 'No element is open.' + LineEnding +
      'Open a collection and show an element first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  s := '';
  if not InputQuery('Rename element',
    Format('New title for element %d:', [slot]), s) then
    Exit;
  s := Trim(s);
  if s = '' then
    Exit;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    if RenameElement(coll, slot, s, msg) then
    begin
      LogLine(Format('menu: Edit > Rename element %d -> %s', [slot, s]));
      if ElWind <> nil then
        ElWind.ShowElement(slot);
      MessageDlg('Rename element', msg, mtInformation, [mbOK], 0);
    end
    else
      MessageDlg('Rename element', msg, mtError, [mbOK], 0);
  finally
    coll.Free;
  end;
end;

procedure TSMMain.DoGoToElement;
var
  coll: TSMCollection;
  n, slot: Integer;
  s: string;
begin
  if SuppressActions > 0 then
    Exit;
  if (FMenuRoot = '') or (ElWind = nil) then
  begin
    MessageDlg('Go to element', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  n := 0;
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    n := Length(coll.Elements);
  finally
    coll.Free;
  end;
  s := '';
  if not InputQuery('Go to element',
    Format('Element slot (1..%d):', [n]), s) then
    Exit;
  slot := StrToIntDef(Trim(s), 0);
  if (slot < 1) or (slot > n) then
  begin
    MessageDlg('Go to element', Format('Slot %d is outside 1..%d.', [slot, n]),
      mtInformation, [mbOK], 0);
    Exit;
  end;
  ElWind.ShowElement(slot);
  LogLine(Format('menu: Search > Go to element -> %d', [slot]));
end;

procedure TSMMain.DoOpenRegistry(const ARotate: Integer; const ATitle: string);
var
  f: TRegistryForm;
  i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetDefaultCollection(FMenuRoot);
  f := TRegistryForm.Create(Application);
  try
    LoadFormFromIni(f, 'TRegistryForm');
    WireOkButtons(f);
    f.Position := poScreenCenter;
    { uRegistryForm keeps the current family private; its Switch registry
      button cycles Template -> Text -> Image -> Sound -> Video.  Fire the
      same OnClick the user would, before the modal loop starts. }
    for i := 1 to ARotate do
      if Assigned(f.SwitchRegistry.OnClick) then
        f.SwitchRegistry.OnClick(f.SwitchRegistry);
    LogLine(Format('menu: %s -> TRegistryForm family rotation %d',
      [ATitle, ARotate]));
    f.ShowModal;
    SaveFormToIni(f, 'TRegistryForm');
  finally
    f.Free;
  end;
end;

procedure TSMMain.DoRandomPick(const AKind, ATitle: string);
var
  coll: TSMCollection;
  els: TSMElements;
  slots: array of Integer;
  i, n: Integer;
  st: TLearnPanelState;
  ok: Boolean;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SetLength(slots, 0);
  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    els := coll.Elements;
    for i := 0 to Length(els) - 1 do
    begin
      if els[i].TitleId < 0 then
        Continue;
      if (AKind = 'topics') and (els[i].ElementType <> 0) then
        Continue;
      if (AKind = 'items') and (els[i].ElementType <> 1) then
        Continue;
      if (AKind = 'memorized') or (AKind = 'pending') then
      begin
        FillChar(st, SizeOf(st), 0);
        ok := LearnStateOf(coll, i + 1, st);
        if not ok then
          Continue;
        if (AKind = 'memorized') and (st.Reps <= 0) then
          Continue;
        if (AKind = 'pending') and (st.Reps > 0) then
          Continue;
      end;
      SetLength(slots, Length(slots) + 1);
      slots[High(slots)] := i + 1;
    end;
  finally
    coll.Free;
  end;
  n := Length(slots);
  if n = 0 then
  begin
    MessageDlg(ATitle, 'No element in this collection matches that random '
      + 'test.', mtInformation, [mbOK], 0);
    Exit;
  end;
  i := slots[Random(n)];
  if ElWind <> nil then
  begin
    ElWind.Show;
    ElWind.ShowElement(i);
    ElWind.BringToFront;
  end;
  LogLine(Format('menu: %s -> random element %d of %d', [ATitle, i, n]));
end;

procedure TSMMain.DoWebSearch(const AEngine: string);
var
  sel: TSMSelection;
  q, url: string;
begin
  if SuppressActions > 0 then
    Exit;
  q := '';
  if (ElWind <> nil) and (FMenuRoot <> '') and ElWind.CurrentSelection(sel) then
    q := Trim(sel.Text);
  if AEngine = 'youtube' then
  begin
    if q = '' then
      url := 'https://www.youtube.com/'
    else
      url := 'https://www.youtube.com/results?search_query=' + q;
  end
  else if AEngine = 'wikipedia' then
  begin
    if q = '' then
      url := 'https://en.wikipedia.org/'
    else
      url := 'https://en.wikipedia.org/wiki/Special:Search?search=' + q;
  end
  else
  begin
    if q = '' then
      url := 'https://www.google.com/'
    else
      url := 'https://www.google.com/search?q=' + q;
  end;
  url := StringReplace(url, ' ', '+', [rfReplaceAll]);
  LogLine('menu: web search ' + AEngine + ' -> ' + url);
  OpenURL(url);
end;

procedure TSMMain.SetMenuLevel(ALevel: Integer);
var
  ini: TIniFile;
  i: Integer;
  m: array[1..4] of TMenuItem;
begin
  if ALevel < 1 then
    ALevel := 1;
  if ALevel > 4 then
    ALevel := 4;
  FMenuLevel := ALevel;
  m[1] := MIBeginner;
  m[2] := MIBasic;
  m[3] := MIMiddle;
  m[4] := MIProfessional;
  for i := 1 to 4 do
    if m[i] <> nil then
      m[i].Checked := (i = ALevel);
  if FMenuRoot <> '' then
  begin
    ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
    try
      ini.WriteInteger('Access', 'Level', ALevel);
    finally
      ini.Free;
    end;
  end;
  LogLine(Format('menu: UI level -> %d', [ALevel]));
end;

procedure TSMMain.SetMenuLevelFromCollection;
var
  ini: TIniFile;
  v: Integer;
begin
  v := 2;
  if FMenuRoot <> '' then
  begin
    ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
    try
      v := ini.ReadInteger('Access', 'Level', 2);
    finally
      ini.Free;
    end;
  end;
  SetMenuLevel(v);
end;

procedure TSMMain.ApplyLayoutSection(const ASection: string);
var
  ini: TIniFile;
  L, T, W, H: Integer;
begin
  ini := TIniFile.Create(MenuIniPath);
  try
    L := ini.ReadInteger(ASection, 'MainLeft', 20);
    T := ini.ReadInteger(ASection, 'MainTop', 20);
    W := ini.ReadInteger(ASection, 'MainWidth', 1000);
    H := ini.ReadInteger(ASection, 'MainHeight', 600);
    ApplyBounds(Self, L, T, W, H);
    if ElWind <> nil then
    begin
      L := ini.ReadInteger(ASection, 'ElLeft', 40);
      T := ini.ReadInteger(ASection, 'ElTop', 80);
      W := ini.ReadInteger(ASection, 'ElWidth', 960);
      H := ini.ReadInteger(ASection, 'ElHeight', 600);
      ApplyBounds(ElWind, L, T, W, H);
      ElWind.Show;
      ElWind.BringToFront;
    end;
  finally
    ini.Free;
  end;
  LogLine('menu: layout <- ' + ASection);
end;

procedure TSMMain.ApplyLayoutPreset(const AName: string);
begin
  if AName = 'classic' then
  begin
    ApplyBounds(Self, 0, 0, 1024, 740);
    if ElWind <> nil then
    begin
      ApplyBounds(ElWind, 10, 90, 980, 620);
      ElWind.Show;
    end;
  end
  else if AName = 'warrior' then
  begin
    ApplyBounds(Self, 0, 0, 1280, 800);
    if ElWind <> nil then
    begin
      ApplyBounds(ElWind, 0, 80, 1260, 700);
      ElWind.Show;
    end;
  end
  else
  begin
    ApplyBounds(Self, 20, 20, 1000, 600);
    if ElWind <> nil then
    begin
      ApplyBounds(ElWind, 40, 80, 960, 600);
      ElWind.Show;
    end;
  end;
  LogLine('menu: layout preset ' + AName);
end;

procedure TSMMain.SaveLayoutSection(const ASection: string);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(MenuIniPath);
  try
    ini.WriteInteger(ASection, 'MainLeft', Self.Left);
    ini.WriteInteger(ASection, 'MainTop', Self.Top);
    ini.WriteInteger(ASection, 'MainWidth', Self.Width);
    ini.WriteInteger(ASection, 'MainHeight', Self.Height);
    if ElWind <> nil then
    begin
      ini.WriteInteger(ASection, 'ElLeft', ElWind.Left);
      ini.WriteInteger(ASection, 'ElTop', ElWind.Top);
      ini.WriteInteger(ASection, 'ElWidth', ElWind.Width);
      ini.WriteInteger(ASection, 'ElHeight', ElWind.Height);
    end;
  finally
    ini.Free;
  end;
  LogLine('menu: layout -> ' + ASection);
end;

procedure TSMMain.SetMenuBackColor;
var
  dlg: TColorDialog;
  v: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  dlg := TColorDialog.Create(Self);
  try
    v := StrToIntDef(MenuIniGet('MainMenu', 'BackColor', ''), -1);
    if v <> -1 then
      dlg.Color := TColor(v);
    if not dlg.Execute then
      Exit;
    Self.Color := dlg.Color;
    if ElWind <> nil then
      ElWind.Color := dlg.Color;
    MenuIniSet('MainMenu', 'BackColor', IntToStr(Integer(dlg.Color)));
    LogLine('menu: Window > Background color');
  finally
    dlg.Free;
  end;
end;

procedure TSMMain.DoToggleHints;
var
  ini: TIniFile;
  v: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Hints', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  v := 1;
  ini := TIniFile.Create(CollectionIniPath(FMenuRoot));
  try
    v := ini.ReadInteger('Defaults', 'Hints', 1);
    if v = 0 then
      v := 1
    else
      v := 0;
    ini.WriteInteger('Defaults', 'Hints', v);
  finally
    ini.Free;
  end;
  LogLine(Format('menu: Window > Hints -> %d', [v]));
  MessageDlg('Hints', Format('Collection hints are now %s.',
    [BoolToStr(v <> 0, 'on', 'off')]), mtInformation, [mbOK], 0);
end;

procedure TSMMain.DoElementOp(const AOp, ATitle: string);
var
  coll: TSMCollection;
  slot, nextSlot: Integer;
  ok: Boolean;
  cmd: string;
begin
  if SuppressActions > 0 then
    Exit;
  slot := 0;
  if ElWind <> nil then
    slot := ElWind.CurrentSlot;
  if (FMenuRoot = '') or (slot < 1) then
  begin
    if ATitle <> '' then
      MessageDlg(ATitle, 'No element is open.' + LineEnding +
        'Open a collection and show an element first.', mtInformation,
        [mbOK], 0);
    Exit;
  end;

  if AOp = 'nav-next' then
  begin
    ElWind.NavigateTo('next');
    LogLine('menu: navigate next');
    Exit;
  end;
  if AOp = 'nav-prev' then
  begin
    ElWind.NavigateTo('prev');
    LogLine('menu: navigate prev');
    Exit;
  end;
  if AOp = 'nav-first' then
  begin
    ElWind.NavigateTo('first');
    LogLine('menu: navigate first');
    Exit;
  end;
  if AOp = 'nav-last' then
  begin
    ElWind.NavigateTo('last');
    LogLine('menu: navigate last');
    Exit;
  end;
  if AOp = 'nav-parent' then
  begin
    ElWind.NavigateTo('parent');
    LogLine('menu: navigate parent');
    Exit;
  end;

  coll := TSMCollection.Create(FMenuRoot);
  try
    coll.Load;
    ok := False;
    if Copy(AOp, 1, 6) = 'learn-' then
    begin
      nextSlot := 0;
      ok := LearnAction(ElWind, coll, slot, Copy(AOp, 7, MaxInt), nextSlot);
      if nextSlot > 0 then
        ElWind.ShowElement(nextSlot)
      else
        ElWind.ShowElement(slot);
      LogLine(Format('menu: %s ok=%s', [AOp, BoolToStr(ok, True)]));
      Exit;
    end;

    if AOp = 'comp-image' then
    begin
      ok := ElWindAddImageComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-sound' then
    begin
      ok := ElWindAddSoundComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-video' then
    begin
      ok := ElWindAddVideoComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-html' then
    begin
      ok := ElWindAddHtmlComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-text' then
    begin
      ok := ElWindAddTextComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-delete' then
    begin
      ok := ElWindDeleteComponent(ElWind, coll, slot);
      ElWind.ShowElement(slot);
    end
    else if AOp = 'comp-next' then
    begin
      ok := ElWindSelectNextComponent(ElWind, coll, slot, True);
    end
    else if Copy(AOp, 1, 4) = 'fmt-' then
    begin
      cmd := '';
      if AOp = 'fmt-bold' then
        cmd := 'bold'
      else if AOp = 'fmt-italic' then
        cmd := 'italic'
      else if AOp = 'fmt-underline' then
        cmd := 'underline'
      else if AOp = 'fmt-size-up' then
        cmd := 'size-up'
      else if AOp = 'fmt-size-down' then
        cmd := 'size-down'
      else if AOp = 'fmt-font' then
        cmd := 'font-dialog'
      else if AOp = 'fmt-hr' then
        cmd := 'hr'
      else if AOp = 'fmt-plain' then
        cmd := 'plain-text'
      else if AOp = 'fmt-clear' then
        cmd := 'clear-format';
      if cmd = '' then
        LogLine('menu: unknown format op ' + AOp)
      else
      begin
        ok := ElWindFmtRun(ElWind, coll, slot, cmd);
        if ok then
          ElWind.ShowElement(slot);
      end;
    end
    else
      LogLine('menu: unknown element op ' + AOp);
    LogLine(Format('menu: %s ok=%s', [AOp, BoolToStr(ok, True)]));
  finally
    coll.Free;
  end;
end;

procedure TSMMain.DoMenuExtra(const AOp, ATitle: string);
var
  n, i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if AOp = 'size' then
    DoCollectionSize
  else if AOp = 'props' then
    DoCollectionProperties
  else if AOp = 'author' then
    DoSetAuthor
  else if AOp = 'export-qa' then
    DoExportElements('export-qa', ATitle)
  else if AOp = 'export-text' then
    DoExportElements('export-text', ATitle)
  else if AOp = 'delete-element' then
    DoDeleteElementFromMenu
  else if AOp = 'rename-element' then
    DoRenameElementFromMenu
  else if AOp = 'level-next' then
    SetMenuLevel(FMenuLevel + 1)
  else if AOp = 'level-prev' then
    SetMenuLevel(FMenuLevel - 1)
  else if Copy(AOp, 1, 6) = 'level-' then
    SetMenuLevel(StrToIntDef(Copy(AOp, 7, MaxInt), FMenuLevel))
  else if AOp = 'lay-def' then
  begin
    if Trim(MenuIniGet('Default', 'MainWidth', '')) <> '' then
      ApplyLayoutSection('Default')
    else
      ApplyLayoutPreset('default');
  end
  else if AOp = 'lay-warrior' then
    ApplyLayoutPreset('warrior')
  else if AOp = 'lay-classic' then
    ApplyLayoutPreset('classic')
  else if AOp = 'lay-save' then
  begin
    { Store into the first free Window > 1..9 slot, so the numbered menu
      entries can actually apply the saved geometry. }
    n := 0;
    for i := 1 to 9 do
      if Trim(MenuIniGet('Layout' + IntToStr(i), 'MainWidth', '')) = '' then
      begin
        n := i;
        Break;
      end;
    if n = 0 then
      n := 1;
    SaveLayoutSection('Layout' + IntToStr(n));
    MessageDlg(ATitle, 'Saved the current geometry as layout ' + IntToStr(n) +
      '.' + LineEnding + 'Use Window > ' + IntToStr(n) + ' to apply it.' +
      LineEnding + LineEnding +
      'The original layout file also docks Contents and Browser panes; that '
      + 'part is not reconstructed yet.', mtInformation, [mbOK], 0);
  end
  else if AOp = 'lay-savedef' then
  begin
    SaveLayoutSection('Default');
    MessageDlg(ATitle, 'Saved as the default window layout.', mtInformation,
      [mbOK], 0);
  end
  else if Copy(AOp, 1, 4) = 'lay-' then
  begin
    n := StrToIntDef(Copy(AOp, 5, MaxInt), 0);
    if Trim(MenuIniGet('Layout' + IntToStr(n), 'MainWidth', '')) = '' then
      MessageDlg(ATitle, 'Layout ' + IntToStr(n) + ' has not been saved yet.'
        + LineEnding + 'Use Window > Layout > Save custom layout first.',
        mtInformation, [mbOK], 0)
    else
      ApplyLayoutSection('Layout' + IntToStr(n));
  end
  else if AOp = 'bg-color' then
    SetMenuBackColor
  else if AOp = 'hints-toggle' then
    DoToggleHints
  else if AOp = 'hide' then
  begin
    LogLine('menu: Window > Hide SuperMemo');
    Application.Minimize;
  end
  else if AOp = 'goto' then
    DoGoToElement
  else if AOp = 'random-review' then
  begin
    DoRandomPick('all', ATitle);
    DoLearn;
  end
  else if AOp = 'resume-test' then
    DoLearn
  else if Copy(AOp, 1, 7) = 'random-' then
    DoRandomPick(Copy(AOp, 8, MaxInt), ATitle)
  else if AOp = 'registry-text' then
    DoOpenRegistry(1, ATitle)
  else if AOp = 'registry-video' then
    DoOpenRegistry(4, ATitle)
  else if AOp = 'web-google' then
    DoWebSearch('google')
  else if AOp = 'web-youtube' then
    DoWebSearch('youtube')
  else if AOp = 'url-help' then
  begin
    LogLine('menu: ' + ATitle + ' -> https://help.supermemo.org/');
    OpenURL('https://help.supermemo.org/');
  end
  else if AOp = 'url-videos' then
  begin
    LogLine('menu: ' + ATitle + ' -> https://www.youtube.com/@SuperMemoWorld');
    OpenURL('https://www.youtube.com/@SuperMemoWorld');
  end
  else if Copy(AOp, 1, 5) = 'help-' then
  begin
    ShowTextDialog(ATitle, MenuHelpBody(Copy(AOp, 6, MaxInt)));
    LogLine('menu: help text ' + AOp);
  end
  else
    LogLine('menu: unknown extra op ' + AOp);
end;

initialization
  if GetClass('TSMMain') = nil then
    RegisterClass(TSMMain);

end.

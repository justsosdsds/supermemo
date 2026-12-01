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
  end;

var
  SMMain: TSMMain;

implementation

uses
  IniFiles, smelwindlearn, smelwindfmt, smelwindcomp, smelementops,
  uRegistryForm;

{$R *.lfm}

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
  DispatchAction(Sender, 'ActBackgroundExecute');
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
  DispatchAction(Sender, 'AlarmDisplayClick');
end;

procedure TSMMain.AlarmFlickerTimer(Sender: TObject);
begin
end;

procedure TSMMain.AlignCenterClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AlignCenterClick');
end;

procedure TSMMain.AlignLeftClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AlignLeftClick');
end;

procedure TSMMain.AlignRightClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AlignRightClick');
end;

procedure TSMMain.AlignmentButton1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'AlignmentButton1Click');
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
  DispatchAction(Sender, 'ApplyHighlighterClick');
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
  DispatchAction(Sender, 'BoldButtonClick');
end;

procedure TSMMain.BulletsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'BulletsClick');
end;

procedure TSMMain.ChooseFromPickList(Sender: TObject);
begin
  DispatchAction(Sender, 'ChooseFromPickList');
end;

procedure TSMMain.ChooseHighlighterClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ChooseHighlighterClick');
end;

procedure TSMMain.ClassicLayout(Sender: TObject);
begin
  DoMenuExtra('lay-classic', 'Classic layout');
end;

procedure TSMMain.ClearReadPointClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ClearReadPointClick');
end;

procedure TSMMain.Clearreadpoint1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Clearreadpoint1Click');
end;

procedure TSMMain.Cloze1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Cloze1Click');
end;

procedure TSMMain.ColorButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ColorButtonClick');
end;

procedure TSMMain.CompMenu2Click(Sender: TObject);
begin
  DispatchAction(Sender, 'CompMenu2Click');
end;

procedure TSMMain.Componentorder1Click(Sender: TObject);
begin
  OpenMenuForm('TOrderEditor', 'Component order', True);
end;

procedure TSMMain.CopyElementButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CopyElementButtonClick');
end;

procedure TSMMain.CreateScriptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CreateScriptClick');
end;

procedure TSMMain.Decreasefontsize1Click(Sender: TObject);
begin
  DoElementOp('fmt-size-down', 'Decrease font size');
end;

procedure TSMMain.DelAfterCursorBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DelAfterCursorBtnClick');
end;

procedure TSMMain.DelBeforeCursorBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DelBeforeCursorBtnClick');
end;

procedure TSMMain.DeleteButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DeleteButtonClick');
end;

procedure TSMMain.Deleteaftercursor1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Deleteaftercursor1Click');
end;

procedure TSMMain.Deletebeforecursor1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Deletebeforecursor1Click');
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
  DispatchAction(Sender, 'DisplayButtonClick');
end;

procedure TSMMain.Done1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Done1Click');
end;

procedure TSMMain.Downloadimages1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Downloadimages1Click');
end;

procedure TSMMain.Dragdown1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Dragdown1Click');
end;

procedure TSMMain.DraggingButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DraggingButtonClick');
end;

procedure TSMMain.Dragleft1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Dragleft1Click');
end;

procedure TSMMain.Dragright1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Dragright1Click');
end;

procedure TSMMain.Dragup1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Dragup1Click');
end;

procedure TSMMain.Drill1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Drill1Click');
end;

procedure TSMMain.EMail1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'EMail1Click');
end;

procedure TSMMain.EditButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EditButtonClick');
end;

procedure TSMMain.ElWindApplyTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ElWindApplyTemplateClick');
end;

procedure TSMMain.EllipseButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EllipseButtonClick');
end;

procedure TSMMain.Extract1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Extract1Click');
end;

procedure TSMMain.FilterRTF1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'FilterRTF1Click');
end;

procedure TSMMain.FirstElement1Click(Sender: TObject);
begin
  DoElementOp('nav-first', 'First Element');
end;

procedure TSMMain.FontButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FontButtonClick');
end;

procedure TSMMain.FontColorButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FontColorButtonClick');
end;

procedure TSMMain.FontDownButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FontDownButtonClick');
end;

procedure TSMMain.FontUpButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FontUpButtonClick');
end;

procedure TSMMain.Forcerepetition1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Forcerepetition1Click');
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
  DispatchAction(Sender, 'GoToReadPointClick');
end;

procedure TSMMain.Gotoreadpoint1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Gotoreadpoint1Click');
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
  DispatchAction(Sender, 'HTMButtonClick');
end;

procedure TSMMain.Hyperlink1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Hyperlink1Click');
end;

procedure TSMMain.IgnoreTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'IgnoreTextClick');
end;

procedure TSMMain.ImageButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ImageButtonClick');
end;

procedure TSMMain.ImportQA_XMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ImportQA_XMLClick');
end;

procedure TSMMain.ImportWebPagesClick(Sender: TObject);
begin
  OpenMenuForm('TURLOpenDlg', 'Import', False);
end;

procedure TSMMain.ImposeTemplate1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'ImposeTemplate1Click');
end;

procedure TSMMain.Increasefontsize1Click(Sender: TObject);
begin
  DoElementOp('fmt-size-up', 'Increase font size');
end;

procedure TSMMain.IndentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'IndentClick');
end;

procedure TSMMain.ItalicButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ItalicButtonClick');
end;

procedure TSMMain.Italicfont1Click(Sender: TObject);
begin
  DoElementOp('fmt-italic', 'Italic font');
end;

procedure TSMMain.Jumpinterval1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Jumpinterval1Click');
end;

procedure TSMMain.LastElement1Click(Sender: TObject);
begin
  DoElementOp('nav-last', 'Last Element');
end;

procedure TSMMain.Lexicon1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Lexicon1Click');
end;

procedure TSMMain.LoadTemplateBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'LoadTemplateBtnClick');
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
  DispatchAction(Sender, 'MIAddArticleClick');
end;

procedure TSMMain.MIAddHTMLClick(Sender: TObject);
begin
  DoElementOp('comp-html', 'HTML');
end;

procedure TSMMain.MIAddHTMLNoteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddHTMLNoteClick');
end;

procedure TSMMain.MIAddImageClick(Sender: TObject);
begin
  DoElementOp('comp-image', 'Image');
end;

procedure TSMMain.MIAddItemClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddItemClick');
end;

procedure TSMMain.MIAddNoteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddNoteClick');
end;

procedure TSMMain.MIAddPageClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddPageClick');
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
  DispatchAction(Sender, 'MIAddSpellClick');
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
  DispatchAction(Sender, 'MIApplyFilterClick');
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
  DispatchAction(Sender, 'MIBinaryClick');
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
  DispatchAction(Sender, 'MIBrowserMenuClick');
end;

procedure TSMMain.MIBugReportClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBugReportClick');
end;

procedure TSMMain.MICapitalizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICapitalizeClick');
end;

procedure TSMMain.MICollectDifficultyDataClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICollectDifficultyDataClick');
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
  DispatchAction(Sender, 'MICommentClick');
end;

procedure TSMMain.MIComponentMenuClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIComponentMenuClick');
end;

procedure TSMMain.MIConceptsClick(Sender: TObject);
begin
  OpenMenuForm('concept', 'Concept registry', True);
end;

procedure TSMMain.MIContentsMenuClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIContentsMenuClick');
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
  DispatchAction(Sender, 'MICutDrillsClick');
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
begin
  DispatchAction(Sender, 'MIDuplicateClick');
end;

procedure TSMMain.MIEMailCatClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEMailCatClick');
end;

procedure TSMMain.MIEditClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditClick');
end;

procedure TSMMain.MIEditFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditFileClick');
end;

procedure TSMMain.MIEditFirstAClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditFirstAClick');
end;

procedure TSMMain.MIEditFirstQClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditFirstQClick');
end;

procedure TSMMain.MIEditTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditTextClick');
end;

procedure TSMMain.MIEditTextsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditTextsClick');
end;

procedure TSMMain.MIEditingModeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditingModeClick');
end;

procedure TSMMain.MIElementMenuClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIElementMenuClick');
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
  DispatchAction(Sender, 'MIExportDocumentClick');
end;

procedure TSMMain.MIExportLearningClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportLearningClick');
end;

procedure TSMMain.MIExportQAClick(Sender: TObject);
begin
  DoMenuExtra('export-qa', 'Export QA text');
end;

procedure TSMMain.MIExportRepHistoryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportRepHistoryClick');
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
begin
  DispatchAction(Sender, 'MIFavoritesClick');
end;

procedure TSMMain.MIFeedbackClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFeedbackClick');
end;

procedure TSMMain.MIFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFileClick');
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
  DispatchAction(Sender, 'MIFindWordClick');
end;

procedure TSMMain.MIFoldersClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFoldersClick');
end;

procedure TSMMain.MIFontClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFontClick');
end;

procedure TSMMain.MIFrontPageClick(Sender: TObject);
begin
  DoMenuExtra('help-welcome', 'Welcome to SuperMemo');
end;

procedure TSMMain.MIGarbageClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGarbageClick');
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
  DispatchAction(Sender, 'MIHTMLExportClick');
end;

procedure TSMMain.MIHTMLFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIHTMLFileClick');
end;

procedure TSMMain.MIHelpClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIHelpClick');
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
  DispatchAction(Sender, 'MIHyperlinkClick');
end;

procedure TSMMain.MIImageClick(Sender: TObject);
begin
  OpenMenuForm('registry', 'Image registry', True);
end;

procedure TSMMain.MIImportFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportFileClick');
end;

procedure TSMMain.MIImportLearningClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportLearningClick');
end;

procedure TSMMain.MIImportMailClick(Sender: TObject);
begin
  OpenMenuForm('TImportMailDlg', 'Mail import', True);
end;

procedure TSMMain.MIImportPicturesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportPicturesClick');
end;

procedure TSMMain.MIImportRepHistoryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportRepHistoryClick');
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
  DispatchAction(Sender, 'MIInstallationClick');
end;

procedure TSMMain.MIInternetHelpClick(Sender: TObject);
begin
  DoMenuExtra('url-help', 'On-line help');
end;

procedure TSMMain.MIInvisibleWorkloadClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInvisibleWorkloadClick');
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
  DispatchAction(Sender, 'MILevelClick');
end;

procedure TSMMain.MILinkExternalClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkExternalClick');
end;

procedure TSMMain.MILinkListClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkListClick');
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
  DispatchAction(Sender, 'MIMoveClick');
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
begin
  DispatchAction(Sender, 'MINewClick');
end;

procedure TSMMain.MINewFontClick(Sender: TObject);
begin
  DoElementOp('fmt-font', 'Link registry font');
end;

procedure TSMMain.MINextComponentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MINextComponentClick');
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
begin
  DispatchAction(Sender, 'MIProcessImageOptionsClick');
end;

procedure TSMMain.MIPronunciationBySoundClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPronunciationBySoundClick');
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
  DispatchAction(Sender, 'MIRandomLearningClick');
end;

procedure TSMMain.MIRandomLeechesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomLeechesClick');
end;

procedure TSMMain.MIRandomMemorizedClick(Sender: TObject);
begin
  DoMenuExtra('random-memorized', 'Random test - memorized');
end;

procedure TSMMain.MIRandomNodeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomNodeClick');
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
begin
  DispatchAction(Sender, 'MIRandomSubsetClick');
end;

procedure TSMMain.MIRandomTestsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomTestsClick');
end;

procedure TSMMain.MIRandomTopicsClick(Sender: TObject);
begin
  DoMenuExtra('random-topics', 'Random test - topics');
end;

procedure TSMMain.MIRandomizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomizeClick');
end;

procedure TSMMain.MIRandomizeDrillClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomizeDrillClick');
end;

procedure TSMMain.MIRandomizePendingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomizePendingClick');
end;

procedure TSMMain.MIRandomizeRepetitionsClick(Sender: TObject);
begin
  OpenMenuForm('sortrep', 'Randomize repetitions', True);
end;

procedure TSMMain.MIRecomputeDifficultiesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRecomputeDifficultiesClick');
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
begin
  DispatchAction(Sender, 'MIRegistryMenuClick');
end;

procedure TSMMain.MIRemoveFormattingGlobalClick(Sender: TObject);
begin
  DoElementOp('fmt-clear', 'Remove formatting');
end;

procedure TSMMain.MIRenameClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRenameClick');
end;

procedure TSMMain.MIRenamememberClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRenamememberClick');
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
begin
  DispatchAction(Sender, 'MIResetAvgRepetitionTimeClick');
end;

procedure TSMMain.MIResetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetClick');
end;

procedure TSMMain.MIResetFIClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetFIClick');
end;

procedure TSMMain.MIResetFIPriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetFIPriorityClick');
end;

procedure TSMMain.MIResetFirstGradeVsAFClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetFirstGradeVsAFClick');
end;

procedure TSMMain.MIResetMatricesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetMatricesClick');
end;

procedure TSMMain.MIResetRepetitionHistoryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetRepetitionHistoryClick');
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
  DispatchAction(Sender, 'MISaveDefaultTemplateClick');
end;

procedure TSMMain.MISaveLayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-save', 'Save custom layout');
end;

procedure TSMMain.MISaveLocallyClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveLocallyClick');
end;

procedure TSMMain.MISaveRecallMatrixClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveRecallMatrixClick');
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
  DispatchAction(Sender, 'MISearchHelpClick');
end;

procedure TSMMain.MISearchSuperMemopediaClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchSuperMemopediaClick');
end;

procedure TSMMain.MISearchWikiClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchWikiClick');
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
  DispatchAction(Sender, 'MISortOptionsClick');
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
begin
  DispatchAction(Sender, 'MIStatusBarClick');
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
  DispatchAction(Sender, 'MIToolsClick');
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
  DispatchAction(Sender, 'MIViewClick');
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
  DispatchAction(Sender, 'MIWarriorClick');
end;

procedure TSMMain.MIWarriorLayoutClick(Sender: TObject);
begin
  DoMenuExtra('lay-warrior', 'Warrior layout');
end;

procedure TSMMain.MIWebImportClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIWebImportClick');
end;

procedure TSMMain.MIWebSearchClick(Sender: TObject);
begin
  DoMenuExtra('web-google', 'Web search');
end;

procedure TSMMain.MIWikipediaClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIWikipediaClick');
end;

procedure TSMMain.MIWindowClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIWindowClick');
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
  DispatchAction(Sender, 'NumbersClick');
end;

procedure TSMMain.OLEButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'OLEButtonClick');
end;

procedure TSMMain.OpenCollectionBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'OpenCollectionBtnClick');
end;

procedure TSMMain.OutdentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'OutdentClick');
end;

procedure TSMMain.Parentelement1Click(Sender: TObject);
begin
  DoElementOp('nav-parent', 'Parent element');
end;

procedure TSMMain.PasteArticleClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PasteArticleClick');
end;

procedure TSMMain.PasteButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PasteButtonClick');
end;

procedure TSMMain.PathListButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PathListButtonClick');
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
  DispatchAction(Sender, 'Popupmenu1Click');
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
  DispatchAction(Sender, 'RTFButtonClick');
end;

procedure TSMMain.RectangleButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RectangleButtonClick');
end;

procedure TSMMain.Reference1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Reference1Click');
end;

procedure TSMMain.Registrymember1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Registrymember1Click');
end;

procedure TSMMain.RememberClozeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RememberClozeClick');
end;

procedure TSMMain.RememberExtractClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RememberExtractClick');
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
  DispatchAction(Sender, 'ResetTimerClick');
end;

procedure TSMMain.SaveTemplateBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SaveTemplateBtnClick');
end;

procedure TSMMain.ScheduleClozeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ScheduleClozeClick');
end;

procedure TSMMain.ScheduleExtract1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'ScheduleExtract1Click');
end;

procedure TSMMain.ScheduleExtractClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ScheduleExtractClick');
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
begin
  DispatchAction(Sender, 'SetAlarmButtonClick');
end;

procedure TSMMain.SetReadPointClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SetReadPointClick');
end;

procedure TSMMain.Setreadingpoint1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Setreadingpoint1Click');
end;

procedure TSMMain.Shifttolater1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Shifttolater1Click');
end;

procedure TSMMain.SoundButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SoundButtonClick');
end;

procedure TSMMain.SpellButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SpellButtonClick');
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
  DispatchAction(Sender, 'StartTimerButtonClick');
end;

procedure TSMMain.StopAlarmBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'StopAlarmBtnClick');
end;

procedure TSMMain.SubscriptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SubscriptClick');
end;

procedure TSMMain.SuperScriptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SuperScriptClick');
end;

procedure TSMMain.Swap1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Swap1Click');
end;

procedure TSMMain.SwitchModeBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SwitchModeBtnClick');
end;

procedure TSMMain.Switchimagestretch1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Switchimagestretch1Click');
end;

procedure TSMMain.TaskExtractClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TaskExtractClick');
end;

procedure TSMMain.TasklistButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TasklistButtonClick');
end;

procedure TSMMain.TestRepetitionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TestRepetitionClick');
end;

procedure TSMMain.TextButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TextButtonClick');
end;

procedure TSMMain.TimeUpdateTimer(Sender: TObject);
begin
end;

procedure TSMMain.Title1Click(Sender: TObject);
begin
  DoMenuExtra('rename-element', 'Rename element');
end;

procedure TSMMain.Transliterateall1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Transliterateall1Click');
end;

procedure TSMMain.TrayIcon1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'TrayIcon1Click');
end;

procedure TSMMain.UnderlineButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'UnderlineButtonClick');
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
  DispatchAction(Sender, 'VideoButtonClick');
end;

procedure TSMMain.ViewSourceBtn1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'ViewSourceBtn1Click');
end;

procedure TSMMain.Viewfile1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Viewfile1Click');
end;

procedure TSMMain.Viewsource1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Viewsource1Click');
end;

procedure TSMMain.Viewsource2Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Viewsource2Click');
end;

procedure TSMMain.WebSearch1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'WebSearch1Click');
end;

procedure TSMMain.WebSearchBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'WebSearchBtnClick');
end;

procedure TSMMain.WorkloadBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'WorkloadBtnClick');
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
  if not (c is TMenuItem) then
  begin
    LogLine('menuclick: ' + nm + ' not found');
    Exit;
  end;
  if not TMenuItem(c).Enabled then
  begin
    LogLine('menuclick: ' + nm + ' is disabled');
    Exit;
  end;
  LogLine('menuclick: ' + nm);
  TMenuItem(c).Click;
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

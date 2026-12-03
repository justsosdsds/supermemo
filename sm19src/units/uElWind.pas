unit uElWind;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, IpHtml, iphtmltypes, smcollection, smnav, smextract, smcloze,
  smelwindmedia;

const
  { Cloze 挖的是「一个词」：单词意义上超过这么多字符就不像词了，先提示而不是硬挖 }
  SM_CLOZE_MAX_CHARS = 50;

type
  { IPRO 词流里的一个 word 元素（文档顺序）。Text 是 TIpHtmlElement.AnsiWord：
    普通词、以及「空白词元素」（Text 恰好是空格，IPRO 会把行尾空白挂在词后面，
    所以取词时两边都要 Trim）。PageRect 是页面坐标（文档像素），可以拿来设置选区。 }
  TSMWordInfo = record
    Text: string;
    Sel: Boolean;
    PageRect: TRect;
  end;
  TSMWordInfos = array of TSMWordInfo;
  TSMInts = array of Integer;

  TElWind = class(TForm)
    ScrollBox1: TScrollBox;
    PaintBox1: TPaintBox;
    Shadow: TShape;
    SpellResult: TMemo;
    CreditPanel: TPanel;
    NavBar: TToolBar;
    PickCollection: TToolButton;
    ToolButton1: TToolButton;
    ContentsBtn: TToolButton;
    ToolButton4: TToolButton;
    SearchBtn: TToolButton;
    ToolButton5: TToolButton;
    BackBtn: TToolButton;
    ForwardBtn: TToolButton;
    ToolButton11: TToolButton;
    HistoryBtn: TToolButton;
    ToolButton2: TToolButton;
    HomeB: TToolButton;
    PElementB: TToolButton;
    ParentB: TToolButton;
    NElementB: TToolButton;
    EndB: TToolButton;
    ToolButton16: TToolButton;
    FindBtn: TToolButton;
    ReplaceBtn: TToolButton;
    ReferenceBtn: TToolButton;
    ToolsBtn: TToolButton;
    MailBtn: TToolButton;
    CommanderBtn: TToolButton;
    DownloadBtn: TToolButton;
    LayoutsBtn: TToolButton;
    HelpBtn: TToolButton;
    LinkConceptBtn: TToolButton;
    DefaultConceptBtn: TToolButton;
    ConceptEdit: TEdit;
    ComputePasswordBtn: TToolButton;
    Test: TToolButton;
    ToolButton25: TToolButton;
    CaptionPanel: TPanel;
    LearnPanel: TPanel;
    LearnBar: TToolBar;
    Stop: TToolButton;
    ButtonsSeparator: TToolButton;
    AddNoteBtn: TToolButton;
    PasteArticleBtn: TToolButton;
    ExtractButton: TToolButton;
    ClozeButton: TToolButton;
    ToolButton7: TToolButton;
    PriorityPercent: TLabel;
    PriorityPosition: TLabel;
    PriorityBtn: TToolButton;
    IntervalLabel: TLabel;
    RepsLabel: TLabel;
    ForceRepetitionBtn: TToolButton;
    NextRepLabel: TLabel;
    NextRepDate: TToolButton;
    RLabel: TLabel;
    SLabel: TLabel;
    Done: TToolButton;
    ApplyTemplateBtn: TToolButton;
    FontBtn: TToolButton;
    PlainTextBtn: TToolButton;
    EditBtn: TToolButton;
    ToolButton3: TToolButton;
    DuplicateBtn: TToolButton;
    CopyBtn: TToolButton;
    PasteBtn: TToolButton;
    ToolButton6: TToolButton;
    ImportBtn: TToolButton;
    EditFileBtn: TToolButton;
    LearnBarHelp: TToolButton;
    LearnbarTabs: TTabControl;
    GradePanel: TPanel;
    Great: TBitBtn;
    Good: TBitBtn;
    Pass: TBitBtn;
    Fail: TBitBtn;
    Bad: TBitBtn;
    CancelGrade: TBitBtn;
    Learn: TBitBtn;
    AddNew: TBitBtn;
    CancelShowAnswer: TBitBtn;
    ElementMenu: TPopupMenu;
    MILearningMenu: TMenuItem;
    MIForceRepetition: TMenuItem;
    MIJumpInterval: TMenuItem;
    MILaterToday: TMenuItem;
    MIDrill: TMenuItem;
    MIAddToSubset: TMenuItem;
    N7: TMenuItem;
    MIRemember: TMenuItem;
    MIReset: TMenuItem;
    MIDismiss: TMenuItem;
    MIDone: TMenuItem;
    MIUndoRepetition: TMenuItem;
    N48: TMenuItem;
    MILearnBranch: TMenuItem;
    MIPostpone: TMenuItem;
    MILocateExtracts: TMenuItem;
    N27: TMenuItem;
    Statistics1: TMenuItem;
    MIShowRepetitionHistory: TMenuItem;
    MIMemoryStatus: TMenuItem;
    MIResetRepHist: TMenuItem;
    MIBestForgettingIndex: TMenuItem;
    MIOptimumRepetitionSchedule: TMenuItem;
    MINextRepetitionSInc: TMenuItem;
    MIRepetitionsSimulation: TMenuItem;
    MIDifficultyAnalysis: TMenuItem;
    Concept1: TMenuItem;
    MICreateConcept: TMenuItem;
    MILinkConcept: TMenuItem;
    MIUnlinkConcept: TMenuItem;
    N82: TMenuItem;
    MICreateLink: TMenuItem;
    MILinkElement: TMenuItem;
    MILinkBranch: TMenuItem;
    MIUnlinkElement: TMenuItem;
    N83: TMenuItem;
    MIListLinks: TMenuItem;
    MIConceptMap: TMenuItem;
    Priority1: TMenuItem;
    MIModifyPriority: TMenuItem;
    MIIncreasePriority: TMenuItem;
    MIDecreasePriority: TMenuItem;
    MIReferenceMenu: TMenuItem;
    MILinkReference: TMenuItem;
    MIEditReference: TMenuItem;
    MIAddReference: TMenuItem;
    MIDeleteReference: TMenuItem;
    MIDeprecate: TMenuItem;
    N15: TMenuItem;
    MICopyReferences: TMenuItem;
    MIShowReferences: TMenuItem;
    MICitation: TMenuItem;
    MIShowCitation: TMenuItem;
    MIInsertCitation: TMenuItem;
    MIEMailElement: TMenuItem;
    MISendElement: TMenuItem;
    MISendAsAttachment: TMenuItem;
    N4: TMenuItem;
    MIMailQA: TMenuItem;
    MIMailTexts: TMenuItem;
    MISendHTML: TMenuItem;
    N30: TMenuItem;
    MITemplateMenu: TMenuItem;
    MISaveAsTemplate: TMenuItem;
    MISaveAsDefault: TMenuItem;
    Savewithobjects1: TMenuItem;
    N28: TMenuItem;
    MIApplyTemplate: TMenuItem;
    MIDetachTemplate: TMenuItem;
    MIImposeTemplate: TMenuItem;
    MIAddTemplate: TMenuItem;
    N29: TMenuItem;
    MISwapSourceView: TMenuItem;
    N6: TMenuItem;
    MISaveToFile: TMenuItem;
    MILoadTemplateFromFile: TMenuItem;
    N9: TMenuItem;
    Copytemplate1: TMenuItem;
    MIPasteTemplate1: TMenuItem;
    N36: TMenuItem;
    MIFlags: TMenuItem;
    MIDeleteTemplateExtras: TMenuItem;
    MISkipSourceExtras: TMenuItem;
    MICheckSourceExtras: TMenuItem;
    MICheckTemplateExtras: TMenuItem;
    MICopyTexts: TMenuItem;
    MICopyElementSource: TMenuItem;
    MICopyQA: TMenuItem;
    MICopyText: TMenuItem;
    MICopyComponent: TMenuItem;
    MIElementPaste: TMenuItem;
    MIEditPopup: TMenuItem;
    MIEditParamters: TMenuItem;
    N16: TMenuItem;
    MITitle: TMenuItem;
    MIDuplicate: TMenuItem;
    MIMoveElement: TMenuItem;
    MITransferElement: TMenuItem;
    MISwap: TMenuItem;
    MIDismember: TMenuItem;
    N18: TMenuItem;
    MICopyToClipboard: TMenuItem;
    MIPasteElement: TMenuItem;
    MIPasteTemplate: TMenuItem;
    N37: TMenuItem;
    MIBrowseBranch: TMenuItem;
    N59: TMenuItem;
    MIBackground: TMenuItem;
    MIImportBackground: TMenuItem;
    MILinkBackground: TMenuItem;
    MIBckgArrangement: TMenuItem;
    MIBckgTopLeft: TMenuItem;
    MIBckgCenter: TMenuItem;
    MIBckgTile: TMenuItem;
    MIBckgStretch: TMenuItem;
    N5: TMenuItem;
    MIBckgDelete: TMenuItem;
    MIElColor: TMenuItem;
    MIScaleable: TMenuItem;
    MIAutoPlay: TMenuItem;
    MIElementType: TMenuItem;
    MIItem: TMenuItem;
    MITopic: TMenuItem;
    MIConcept: TMenuItem;
    MITask: TMenuItem;
    N10: TMenuItem;
    MIComponent: TMenuItem;
    MIMode: TMenuItem;
    MIPresentationmode: TMenuItem;
    MIEditingmode: TMenuItem;
    MIDraggingmode: TMenuItem;
    N70: TMenuItem;
    MISwitchComponentMode: TMenuItem;
    N42: TMenuItem;
    ComponentOrder1: TMenuItem;
    MITileComponents: TMenuItem;
    MIFitComponentSize: TMenuItem;
    MIFitAllPictures: TMenuItem;
    MICompressImages: TMenuItem;
    MIAlignment: TMenuItem;
    N52: TMenuItem;
    MITestRepetition: TMenuItem;
    MIRepleatAutoPlay: TMenuItem;
    N20: TMenuItem;
    Tab1: TMenuItem;
    ShiftTab1: TMenuItem;
    N1: TMenuItem;
    MITranslate: TMenuItem;
    MITransliterate: TMenuItem;
    MIDeleteComponents: TMenuItem;
    MIDeleteElement: TMenuItem;
    N3: TMenuItem;
    MIGoTo: TMenuItem;
    MIGoToElement: TMenuItem;
    Nexthierarchyelement1: TMenuItem;
    Previoushierarchyelement1: TMenuItem;
    FirstElement1: TMenuItem;
    LastElement1: TMenuItem;
    MIParentElement: TMenuItem;
    MINextSibling: TMenuItem;
    MIPreviousSibling: TMenuItem;
    MIFirstChild: TMenuItem;
    MILastChild: TMenuItem;
    N45: TMenuItem;
    Back1: TMenuItem;
    Forward1: TMenuItem;
    N12: TMenuItem;
    MIPath: TMenuItem;
    N40: TMenuItem;
    MINextElement: TMenuItem;
    MIPreviousElement: TMenuItem;
    N38: TMenuItem;
    InvSelectAll1: TMenuItem;
    InvCancelGrade1: TMenuItem;
    OpenDialog1: TOpenDialog;
    FontDialog1: TFontDialog;
    AutoplayTimer: TTimer;
    UntranslateTimer: TTimer;
    ComponentMenu: TPopupMenu;
    MIReading: TMenuItem;
    MIRememberExtract: TMenuItem;
    MIScheduleExtract: TMenuItem;
    MIQueueExtraction: TMenuItem;
    MIExtractTask: TMenuItem;
    N19: TMenuItem;
    MIRememberCloze: TMenuItem;
    MIScheduleCloze: TMenuItem;
    MIQueueCloze: TMenuItem;
    N50: TMenuItem;
    MIDeletePriorText: TMenuItem;
    MIDeleteAfterText: TMenuItem;
    MIDeleteProcessedTexts: TMenuItem;
    Split1: TMenuItem;
    MIInsertHorizontalLine: TMenuItem;
    MISplitArticle: TMenuItem;
    MIDecompose: TMenuItem;
    N26: TMenuItem;
    Readpoints1: TMenuItem;
    MISetReadPoint: TMenuItem;
    MIGoToReadPoint: TMenuItem;
    MIClearReadPoint: TMenuItem;
    N23: TMenuItem;
    MIEMail: TMenuItem;
    MIEMailFAQ: TMenuItem;
    N58: TMenuItem;
    MIHighlight: TMenuItem;
    MIIgnoreText: TMenuItem;
    MITextsMenu: TMenuItem;
    MIStyle: TMenuItem;
    MINewStyle: TMenuItem;
    Linkstyle1: TMenuItem;
    MIEditStyle: TMenuItem;
    MIDefaultStyle: TMenuItem;
    N02: TMenuItem;
    MIEditStylesheet: TMenuItem;
    Font1: TMenuItem;
    MINewFont: TMenuItem;
    MILinkFont: TMenuItem;
    MIEditFont: TMenuItem;
    MIDefaultFont: TMenuItem;
    MIFontColor: TMenuItem;
    N24: TMenuItem;
    MITextAlignment: TMenuItem;
    MIAlignLeft: TMenuItem;
    MIAlignCenter: TMenuItem;
    MIAlignRight: TMenuItem;
    N14: TMenuItem;
    MIRTL: TMenuItem;
    MIDefaultRTL: TMenuItem;
    MITransparent: TMenuItem;
    MICaseSensitive: TMenuItem;
    N25: TMenuItem;
    MIFullHTML: TMenuItem;
    MIPasteHTML: TMenuItem;
    MIReadOnly: TMenuItem;
    N8: TMenuItem;
    MIConvert: TMenuItem;
    MIFilter: TMenuItem;
    MIPlainText: TMenuItem;
    MIParseHTML: TMenuItem;
    MICleanleadHTML: TMenuItem;
    N60: TMenuItem;
    MIUnitConversion: TMenuItem;
    N47: TMenuItem;
    MIDecodeUTF8: TMenuItem;
    MIEncodeUTF8: TMenuItem;
    MIUnicode: TMenuItem;
    MICase: TMenuItem;
    MICaseLower: TMenuItem;
    MICaseUpper: TMenuItem;
    MICaseCapitalized: TMenuItem;
    N46: TMenuItem;
    MISpellCheck: TMenuItem;
    MIImageMenu: TMenuItem;
    MIExtractImage: TMenuItem;
    N54: TMenuItem;
    MIZoom: TMenuItem;
    MIUnzoom: TMenuItem;
    MICrop: TMenuItem;
    MIClone: TMenuItem;
    MICompressImage: TMenuItem;
    MIScaleImage: TMenuItem;
    MIZoomOptions: TMenuItem;
    N56: TMenuItem;
    MIImageSize: TMenuItem;
    MIImageNormal: TMenuItem;
    MIImageStretch: TMenuItem;
    MIImageFill: TMenuItem;
    N39: TMenuItem;
    MISwitchImageSize: TMenuItem;
    MIFitPictureSize: TMenuItem;
    MIImageTransparent: TMenuItem;
    Use1: TMenuItem;
    MIUseAsAboutBox: TMenuItem;
    MIUseOnDesktop: TMenuItem;
    WindowsDesktop1: TMenuItem;
    MISendPicture: TMenuItem;
    Convert2: TMenuItem;
    MIConvertToJPG: TMenuItem;
    MIConvertToGIF: TMenuItem;
    MIConvertToPng: TMenuItem;
    MIConverttoBMP: TMenuItem;
    N57: TMenuItem;
    MIEditHitArea: TMenuItem;
    MISoundMenu: TMenuItem;
    MIPanel: TMenuItem;
    MINoPanel: TMenuItem;
    MISliderPanel: TMenuItem;
    MIRecorderPanel: TMenuItem;
    MIButtonsPanel: TMenuItem;
    MIResetExtract: TMenuItem;
    MIContinuousPlay: TMenuItem;
    MIFullScreen: TMenuItem;
    MIFrames: TMenuItem;
    MIScript: TMenuItem;
    MIShapeMenu: TMenuItem;
    Solid2: TMenuItem;
    Cross1: TMenuItem;
    Horizontal1: TMenuItem;
    Vertical1: TMenuItem;
    Clear1: TMenuItem;
    MICopyCutPaste: TMenuItem;
    MIUndo: TMenuItem;
    N33: TMenuItem;
    MICut: TMenuItem;
    MICopy: TMenuItem;
    MIComponentPaste: TMenuItem;
    MIDeleteContent: TMenuItem;
    N34: TMenuItem;
    MISelectAll: TMenuItem;
    N53: TMenuItem;
    MICopyTranscription: TMenuItem;
    MILinksMenu: TMenuItem;
    MILinkMember: TMenuItem;
    MIRenameMember: TMenuItem;
    MIHyperlink: TMenuItem;
    MIHyperlinkNumber: TMenuItem;
    N2: TMenuItem;
    MILinkStyle: TMenuItem;
    MIFontLink: TMenuItem;
    MIClickPlay: TMenuItem;
    MILinkExternal: TMenuItem;
    N22: TMenuItem;
    MIOpenHyperlinks: TMenuItem;
    N17: TMenuItem;
    MIDeleteLink: TMenuItem;
    MIDeleteHyperlink: TMenuItem;
    MIDownloadFile: TMenuItem;
    MIWebSearch: TMenuItem;
    MIOpenInNewWindow: TMenuItem;
    N55: TMenuItem;
    MIAnswer: TMenuItem;
    MITest: TMenuItem;
    MITestNone: TMenuItem;
    MITestWrong: TMenuItem;
    MITestCorrect: TMenuItem;
    MICompColor: TMenuItem;
    MIDefaultColor: TMenuItem;
    MIDisplayAt: TMenuItem;
    MIPlayAt: TMenuItem;
    N32: TMenuItem;
    MIReference: TMenuItem;
    MISelectReference: TMenuItem;
    MITitleRef: TMenuItem;
    MIAuthor: TMenuItem;
    MIDateRef: TMenuItem;
    MISource: TMenuItem;
    Email1: TMenuItem;
    Link1: TMenuItem;
    MIComment: TMenuItem;
    N11: TMenuItem;
    MIEditReferences: TMenuItem;
    N62: TMenuItem;
    MIDownload: TMenuItem;
    MISearchText: TMenuItem;
    MIHTML: TMenuItem;
    MILinkToURL: TMenuItem;
    MIInsertElementLink: TMenuItem;
    MILinkToElementNo: TMenuItem;
    MILinkToTextRegistry: TMenuItem;
    LinkToHTMLFile: TMenuItem;
    MILinkImage: TMenuItem;
    MIInsertRegistryScriptLink: TMenuItem;
    MIDownloadImages: TMenuItem;
    MIInsertOLE: TMenuItem;
    MIOLEProperties: TMenuItem;
    MIButtonText: TMenuItem;
    MIPlayButtonText: TMenuItem;
    MIStopButtonText: TMenuItem;
    MenuItem4: TMenuItem;
    MIDeleteComponent: TMenuItem;
    MIEditMenu: TMenuItem;
    MIViewFile: TMenuItem;
    MIEditFile: TMenuItem;
    MIImport: TMenuItem;
    MISaveFile: TMenuItem;
    MIDeleteFile: TMenuItem;
    MICopyPath: TMenuItem;
    N44: TMenuItem;
    MIViewSource: TMenuItem;
    MIPasteSpecial: TMenuItem;
    N35: TMenuItem;
    MISelectPreviousComponents: TMenuItem;
    SelectNextComponent1: TMenuItem;
    MICompMode: TMenuItem;
    MIDisplay: TMenuItem;
    MIEdit: TMenuItem;
    MIDrag: TMenuItem;
    N13: TMenuItem;
    MISendToBack: TMenuItem;
    MIBrowserMenu: TMenuItem;
    ScriptTimer: TTimer;
    Searches: TPopupMenu;
    MISearchSubstring: TMenuItem;
    MISearchLexicon: TMenuItem;
    MISearchTextRegistry: TMenuItem;
    MITextRegistry: TMenuItem;
    MIFindInText: TMenuItem;
    N65: TMenuItem;
    MISearchAndReplace: TMenuItem;
    N64: TMenuItem;
    MIAncestors: TMenuItem;
    Imports: TPopupMenu;
    MIPasteArticle: TMenuItem;
    MIImportArticle: TMenuItem;
    InternetExplorer1: TMenuItem;
    Alldocuments1: TMenuItem;
    Wikipediaarticles1: TMenuItem;
    YouTubevideos1: TMenuItem;
    MIImportPictures: TMenuItem;
    Importmail1: TMenuItem;
    MIImportfile2: TMenuItem;
    Schedule: TPopupMenu;
    MIOutstanding: TMenuItem;
    MIWorkload: TMenuItem;
    N31: TMenuItem;
    MIExecuteRepetition: TMenuItem;
    MIReschedule: TMenuItem;
    MILaterToday2: TMenuItem;
    N79: TMenuItem;
    MIDismiss2: TMenuItem;
    MIRemember2: TMenuItem;
    MIForget: TMenuItem;
    N73: TMenuItem;
    MIMercy: TMenuItem;
    Del: TPopupMenu;
    MIDone2: TMenuItem;
    Dismiss1: TMenuItem;
    N80: TMenuItem;
    Deleteselection1: TMenuItem;
    MIDeleteComponent2: TMenuItem;
    MIDeleteComponents2: TMenuItem;
    MIDeleteElement2: TMenuItem;
    Files: TPopupMenu;
    MIViewFile2: TMenuItem;
    MIViewSource2: TMenuItem;
    Editfile1: TMenuItem;
    MIImportFile: TMenuItem;
    MISaveFile2: TMenuItem;
    PlayerSeparator: TMenuItem;
    MIYTPlayerVersion: TMenuItem;
    Mail: TPopupMenu;
    MISendElement2: TMenuItem;
    Sendpicture1: TMenuItem;
    MIMailTexts2: TMenuItem;
    MISendHTML2: TMenuItem;
    MIReplyToSelection: TMenuItem;
    MIEMailFAQ2: TMenuItem;
    Text_Ctl: TPopupMenu;
    MIParseHTML2: TMenuItem;
    MICleanleadHTML2: TMenuItem;
    MIPlainText2: TMenuItem;
    MIFilterHTML2: TMenuItem;
    N78: TMenuItem;
    MIEditStylesheet2: TMenuItem;
    N66: TMenuItem;
    MICaseUpper2: TMenuItem;
    MICaseLower2: TMenuItem;
    MICaseCapitalized2: TMenuItem;
    N72: TMenuItem;
    MIUnitConversion2: TMenuItem;
    N67: TMenuItem;
    MITranscription: TMenuItem;
    MITranslateTexts: TMenuItem;
    Dup: TPopupMenu;
    MIDuplicateElement: TMenuItem;
    MITransferElement2: TMenuItem;
    MIMoveElement2: TMenuItem;
    Copyandmove1: TMenuItem;
    MISwapQA: TMenuItem;
    N75: TMenuItem;
    MICopyElementSourceToClipboard: TMenuItem;
    MIPasteElement2: TMenuItem;
    Switch: TPopupMenu;
    MISwitchMode2: TMenuItem;
    N76: TMenuItem;
    MIPresentationmode3: TMenuItem;
    MIEditingmode3: TMenuItem;
    MIDraggingmode3: TMenuItem;
    N77: TMenuItem;
    MITile: TMenuItem;
    MITitle2: TMenuItem;
    N74: TMenuItem;
    MIEditReference2: TMenuItem;
    MISelectReference2: TMenuItem;
    Tools: TPopupMenu;
    MICommander: TMenuItem;
    MIOptions: TMenuItem;
    MIElementMenu: TMenuItem;
    MIComponentMenu: TMenuItem;
    Templates: TPopupMenu;
    MIApplyTemplate2: TMenuItem;
    MISaveTemplate: TMenuItem;
    MISaveTemplateAsDefault: TMenuItem;
    MIImposeTemplate2: TMenuItem;
    MIDetachTemplate2: TMenuItem;
    Read: TPopupMenu;
    Extract1: TMenuItem;
    Cloze1: TMenuItem;
    N49: TMenuItem;
    Split2: TMenuItem;
    N63: TMenuItem;
    MIHighlight2: TMenuItem;
    MIIgnore: TMenuItem;
    N43: TMenuItem;
    MIDeleteBeforeCursor2: TMenuItem;
    MIDeleteAfterCursor2: TMenuItem;
    Layouts: TPopupMenu;
    MILayoutManager: TMenuItem;
    MIApplydefaultlayout: TMenuItem;
    MISaveLayout: TMenuItem;
    MISaveDefaultLayout: TMenuItem;
    CopyMenu: TPopupMenu;
    MICut2: TMenuItem;
    MICopy2: TMenuItem;
    MIPaste: TMenuItem;
    MIDelete: TMenuItem;
    N68: TMenuItem;
    MISelectAll2: TMenuItem;
    AddComponents: TPopupMenu;
    MIAddHTMLComponent: TMenuItem;
    MIAddTextComponent: TMenuItem;
    MIAddImage: TMenuItem;
    MIAddSound: TMenuItem;
    MIAddVideo: TMenuItem;
    N69: TMenuItem;
    MIPresentationMode2: TMenuItem;
    MIEditingMode2: TMenuItem;
    MIDraggingMode2: TMenuItem;
    MISwitchMode: TMenuItem;
    AlarmMenu: TPopupMenu;
    MISetAlarm: TMenuItem;
    Cancelalarm1: TMenuItem;
    Choosemusic1: TMenuItem;
    PriorityMenu: TPopupMenu;
    MISetPriority: TMenuItem;
    MISetFI: TMenuItem;
    MIElementParameters: TMenuItem;
    Concepts: TPopupMenu;
    MILinkConcept1: TMenuItem;
    MIListLinks1: TMenuItem;
    Unlinkconcept1: TMenuItem;
    MIUnlinkElement1: TMenuItem;
    N84: TMenuItem;
    MICreateConcept1: TMenuItem;
    N21: TMenuItem;
    MIConceptMap1: TMenuItem;
    ImageList1: TImageList;
    Hyperlinks: TPopupMenu;
    Openhyperlink1: TMenuItem;
    Openparsed1: TMenuItem;
    N41: TMenuItem;
    Gotoroot1: TMenuItem;
    Changeroot1: TMenuItem;
    Resetroot1: TMenuItem;
    procedure AddNewClick(Sender: TObject);
    procedure AddNoteBtnClick(Sender: TObject);
    procedure Alldocuments1Click(Sender: TObject);
    procedure AutoplayTimerTimer(Sender: TObject);
    procedure BackButtonClick(Sender: TObject);
    procedure BadClick(Sender: TObject);
    procedure CancelLearningClick(Sender: TObject);
    procedure Cancelalarm1Click(Sender: TObject);
    procedure Changeroot1Click(Sender: TObject);
    procedure Choosemusic1Click(Sender: TObject);
    procedure Clear1Click(Sender: TObject);
    procedure ClozeButtonClick(Sender: TObject);
    procedure CommanderBtnClick(Sender: TObject);
    procedure ComponentMenuPopup(Sender: TObject);
    procedure ComponentOrder1Click(Sender: TObject);
    procedure ComputePasswordBtnClick(Sender: TObject);
    procedure ConceptEditClick(Sender: TObject);
    procedure ContentsClick(Sender: TObject);
    procedure CreditPanelClick(Sender: TObject);
    procedure Cross1Click(Sender: TObject);
    procedure DefaultConceptBtnClick(Sender: TObject);
    procedure DoneClick(Sender: TObject);
    procedure DownloadBtnClick(Sender: TObject);
    procedure EditFileBtnClick(Sender: TObject);
    procedure ElementMenuPopup(Sender: TObject);
    procedure Email1Click(Sender: TObject);
    procedure ExtractButtonClick(Sender: TObject);
    procedure FailClick(Sender: TObject);
    procedure FilesPopup(Sender: TObject);
    procedure FindBtnClick(Sender: TObject);
    procedure FirstElement1Click(Sender: TObject);
    procedure FontBtnClick(Sender: TObject);
    procedure ForceRepetitionBtnClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormDragDrop(Sender, ASource: TObject; X, AY: Integer);
    procedure FormDragOver(Sender, ASource: TObject; X, AY: Integer; AState: TDragState; var AAccept: Boolean);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure FormMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure FormMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure FormResize(Sender: TObject);
    procedure ForwardButtonClick(Sender: TObject);
    procedure GoodClick(Sender: TObject);
    procedure Gotoroot1Click(Sender: TObject);
    procedure GreatClick(Sender: TObject);
    procedure HelpBtnClick(Sender: TObject);
    procedure HistoryButtonClick(Sender: TObject);
    procedure Horizontal1Click(Sender: TObject);
    procedure ImportBtnClick(Sender: TObject);
    procedure Importmail1Click(Sender: TObject);
    procedure InvCancelgrade1Click(Sender: TObject);
    procedure InvSelectAll1Click(Sender: TObject);
    procedure LastElement1Click(Sender: TObject);
    procedure LayoutsBtnClick(Sender: TObject);
    procedure LearnBarHelpClick(Sender: TObject);
    procedure LearnClick(Sender: TObject);
    procedure LearnbarTabsChange(Sender: TObject);
    procedure LearnbarTabsGetImageIndex(Sender: TObject);
    procedure Link1Click(Sender: TObject);
    procedure LinkConceptBtnClick(Sender: TObject);
    procedure LinkToHTMLFileClick(Sender: TObject);
    procedure MIAddHTMLComponentClick(Sender: TObject);
    procedure MIAddImageClick(Sender: TObject);
    procedure MIAddReferenceClick(Sender: TObject);
    procedure MIAddSoundClick(Sender: TObject);
    procedure MIAddTemplateClick(Sender: TObject);
    procedure MIAddTextComponentClick(Sender: TObject);
    procedure MIAddToSubsetClick(Sender: TObject);
    procedure MIAddVideoClick(Sender: TObject);
    procedure MIAlignCenterClick(Sender: TObject);
    procedure MIAlignLeftClick(Sender: TObject);
    procedure MIAlignRightClick(Sender: TObject);
    procedure MIAlignmentClick(Sender: TObject);
    procedure MIAnswerClick(Sender: TObject);
    procedure MIApplyTemplateClick(Sender: TObject);
    procedure MIApplydefaultlayoutClick(Sender: TObject);
    procedure MIAuthorClick(Sender: TObject);
    procedure MIAutoPlayClick(Sender: TObject);
    procedure MIBackgroundClick(Sender: TObject);
    procedure MIBckgArrangementClick(Sender: TObject);
    procedure MIBckgCenterClick(Sender: TObject);
    procedure MIBckgDeleteClick(Sender: TObject);
    procedure MIBckgStretchClick(Sender: TObject);
    procedure MIBckgTileClick(Sender: TObject);
    procedure MIBckgTopLeftClick(Sender: TObject);
    procedure MIBestForgettingIndexClick(Sender: TObject);
    procedure MIBrowseBranchClick(Sender: TObject);
    procedure MIBrowserMenuClick(Sender: TObject);
    procedure MIButtonsPanelClick(Sender: TObject);
    procedure MICaseCapitalizedClick(Sender: TObject);
    procedure MICaseLowerClick(Sender: TObject);
    procedure MICaseSensitiveClick(Sender: TObject);
    procedure MICaseUpperClick(Sender: TObject);
    procedure MICheckSourceExtrasClick(Sender: TObject);
    procedure MICheckTemplateExtrasClick(Sender: TObject);
    procedure MICleanleadHTMLClick(Sender: TObject);
    procedure MIClearReadPointClick(Sender: TObject);
    procedure MIClickPlayClick(Sender: TObject);
    procedure MICloneClick(Sender: TObject);
    procedure MICommanderClick(Sender: TObject);
    procedure MICommentClick(Sender: TObject);
    procedure MICompColorClick(Sender: TObject);
    procedure MICompModeClick(Sender: TObject);
    procedure MIComponentMenuClick(Sender: TObject);
    procedure MIComponentPasteClick(Sender: TObject);
    procedure MICompressImageClick(Sender: TObject);
    procedure MICompressImagesClick(Sender: TObject);
    procedure MIConceptClick(Sender: TObject);
    procedure MIConceptMapClick(Sender: TObject);
    procedure MIContinuousPlayClick(Sender: TObject);
    procedure MIConvertToGIFClick(Sender: TObject);
    procedure MIConvertToJPGClick(Sender: TObject);
    procedure MIConvertToPngClick(Sender: TObject);
    procedure MIConverttoBMPClick(Sender: TObject);
    procedure MICopyClick(Sender: TObject);
    procedure MICopyComponentClick(Sender: TObject);
    procedure MICopyCutPasteClick(Sender: TObject);
    procedure MICopyElementSourceClick(Sender: TObject);
    procedure MICopyPathClick(Sender: TObject);
    procedure MICopyQAClick(Sender: TObject);
    procedure MICopyReferencesClick(Sender: TObject);
    procedure MICopyTextClick(Sender: TObject);
    procedure MICopyTextsClick(Sender: TObject);
    procedure MICopyToClipboardClick(Sender: TObject);
    procedure MICopyTranscriptionClick(Sender: TObject);
    procedure MICreateConceptClick(Sender: TObject);
    procedure MICreateLinkClick(Sender: TObject);
    procedure MICropClick(Sender: TObject);
    procedure MICutClick(Sender: TObject);
    procedure MIDateRefClick(Sender: TObject);
    procedure MIDecodeUTF8Click(Sender: TObject);
    procedure MIDecomposeClick(Sender: TObject);
    procedure MIDecreasePriorityClick(Sender: TObject);
    procedure MIDefaultColorClick(Sender: TObject);
    procedure MIDefaultFontClick(Sender: TObject);
    procedure MIDefaultRTLClick(Sender: TObject);
    procedure MIDefaultStyleClick(Sender: TObject);
    procedure MIDeleteAfterTextClick(Sender: TObject);
    procedure MIDeleteBeforeCursorClick(Sender: TObject);
    procedure MIDeleteComponentClick(Sender: TObject);
    procedure MIDeleteComponentsClick(Sender: TObject);
    procedure MIDeleteContentClick(Sender: TObject);
    procedure MIDeleteElementClick(Sender: TObject);
    procedure MIDeleteFileClick(Sender: TObject);
    procedure MIDeleteHyperlinkClick(Sender: TObject);
    procedure MIDeleteLinkClick(Sender: TObject);
    procedure MIDeleteProcessedTextsClick(Sender: TObject);
    procedure MIDeleteReferenceClick(Sender: TObject);
    procedure MIDeleteTemplateExtrasClick(Sender: TObject);
    procedure MIDeprecateClick(Sender: TObject);
    procedure MIDetachTemplateClick(Sender: TObject);
    procedure MIDifficultyAnalysisClick(Sender: TObject);
    procedure MIDismemberClick(Sender: TObject);
    procedure MIDismissClick(Sender: TObject);
    procedure MIDisplayAtClick(Sender: TObject);
    procedure MIDisplayClick(Sender: TObject);
    procedure MIDownloadClick(Sender: TObject);
    procedure MIDownloadFileClick(Sender: TObject);
    procedure MIDownloadImagesClick(Sender: TObject);
    procedure MIDragClick(Sender: TObject);
    procedure MIDraggingmodeClick(Sender: TObject);
    procedure MIDrillClick(Sender: TObject);
    procedure MIDuplicateClick(Sender: TObject);
    procedure MIEMailClick(Sender: TObject);
    procedure MIEMailElementClick(Sender: TObject);
    procedure MIEMailFAQClick(Sender: TObject);
    procedure MIEditClick(Sender: TObject);
    procedure MIEditFileClick(Sender: TObject);
    procedure MIEditFontClick(Sender: TObject);
    procedure MIEditHitAreaClick(Sender: TObject);
    procedure MIEditMenuClick(Sender: TObject);
    procedure MIEditParamtersClick(Sender: TObject);
    procedure MIEditReferenceClick(Sender: TObject);
    procedure MIEditStyleClick(Sender: TObject);
    procedure MIEditStylesheetClick(Sender: TObject);
    procedure MIEditingmodeClick(Sender: TObject);
    procedure MIElColorClick(Sender: TObject);
    procedure MIElementMenuClick(Sender: TObject);
    procedure MIElementPasteClick(Sender: TObject);
    procedure MIElementTypeClick(Sender: TObject);
    procedure MIEncodeUTF8Click(Sender: TObject);
    procedure MIExtractImageClick(Sender: TObject);
    procedure MIExtractTaskClick(Sender: TObject);
    procedure MIFilterClick(Sender: TObject);
    procedure MIFirstChildClick(Sender: TObject);
    procedure MIFitAllPicturesClick(Sender: TObject);
    procedure MIFitComponentSizeClick(Sender: TObject);
    procedure MIFitPictureSizeClick(Sender: TObject);
    procedure MIFlagsClick(Sender: TObject);
    procedure MIFontColorClick(Sender: TObject);
    procedure MIForceRepetitionClick(Sender: TObject);
    procedure MIForgetClick(Sender: TObject);
    procedure MIFramesClick(Sender: TObject);
    procedure MIFullHTMLClick(Sender: TObject);
    procedure MIFullScreenClick(Sender: TObject);
    procedure MIGoToElementClick(Sender: TObject);
    procedure MIGoToReadPointClick(Sender: TObject);
    procedure MIHighlightClick(Sender: TObject);
    procedure MIHyperlinkClick(Sender: TObject);
    procedure MIIgnoreTextClick(Sender: TObject);
    procedure MIImageFillClick(Sender: TObject);
    procedure MIImageMenuClick(Sender: TObject);
    procedure MIImageNormalClick(Sender: TObject);
    procedure MIImageSizeClick(Sender: TObject);
    procedure MIImageStretchClick(Sender: TObject);
    procedure MIImportArticleClick(Sender: TObject);
    procedure MIImportBackgroundClick(Sender: TObject);
    procedure MIImportClick(Sender: TObject);
    procedure MIImportPicturesClick(Sender: TObject);
    procedure MIImposeTemplateClick(Sender: TObject);
    procedure MIIncreasePriorityClick(Sender: TObject);
    procedure MIInsertCitationClick(Sender: TObject);
    procedure MIInsertElementLinkClick(Sender: TObject);
    procedure MIInsertHorizontalLineClick(Sender: TObject);
    procedure MIInsertOLEClick(Sender: TObject);
    procedure MIInsertRegistryScriptLinkClick(Sender: TObject);
    procedure MIItemClick(Sender: TObject);
    procedure MIJumpIntervalClick(Sender: TObject);
    procedure MILastChildClick(Sender: TObject);
    procedure MILaterTodayClick(Sender: TObject);
    procedure MILayoutManagerClick(Sender: TObject);
    procedure MILearnBranchClick(Sender: TObject);
    procedure MILinkBackgroundClick(Sender: TObject);
    procedure MILinkBranchClick(Sender: TObject);
    procedure MILinkComponentToElementClick(Sender: TObject);
    procedure MILinkConceptClick(Sender: TObject);
    procedure MILinkElementClick(Sender: TObject);
    procedure MILinkExternalClick(Sender: TObject);
    procedure MILinkFontClick(Sender: TObject);
    procedure MILinkImageClick(Sender: TObject);
    procedure MILinkMemberClick(Sender: TObject);
    procedure MILinkReferenceClick(Sender: TObject);
    procedure MILinkStyleClick(Sender: TObject);
    procedure MILinkTextToElementNoClick(Sender: TObject);
    procedure MILinkToTextRegistryClick(Sender: TObject);
    procedure MILinkToURLClick(Sender: TObject);
    procedure MIListLinksClick(Sender: TObject);
    procedure MILoadTemplateFromFileClick(Sender: TObject);
    procedure MILocateExtractsClick(Sender: TObject);
    procedure MIMailQAClick(Sender: TObject);
    procedure MIMailTextsClick(Sender: TObject);
    procedure MIMemoryStatusClick(Sender: TObject);
    procedure MIMercyClick(Sender: TObject);
    procedure MIModeClick(Sender: TObject);
    procedure MIModifyPriorityClick(Sender: TObject);
    procedure MIMoveElementClick(Sender: TObject);
    procedure MINewFontClick(Sender: TObject);
    procedure MINewStyleClick(Sender: TObject);
    procedure MINextElementClick(Sender: TObject);
    procedure MINextRepetitionSIncClick(Sender: TObject);
    procedure MINextSiblingClick(Sender: TObject);
    procedure MINoPanelClick(Sender: TObject);
    procedure MIOLEPropertiesClick(Sender: TObject);
    procedure MIOpenHyperlinksClick(Sender: TObject);
    procedure MIOpenInNewWindowClick(Sender: TObject);
    procedure MIOptimumRepetitionScheduleClick(Sender: TObject);
    procedure MIOptionsClick(Sender: TObject);
    procedure MIOutstandingClick(Sender: TObject);
    procedure MIParentElementClick(Sender: TObject);
    procedure MIParseHTMLClick(Sender: TObject);
    procedure MIPasteArticleClick(Sender: TObject);
    procedure MIPasteElementClick(Sender: TObject);
    procedure MIPasteHTMLClick(Sender: TObject);
    procedure MIPasteTemplateClick(Sender: TObject);
    procedure MIPathClick(Sender: TObject);
    procedure MIPlainTextClick(Sender: TObject);
    procedure MIPlayAtClick(Sender: TObject);
    procedure MIPlayButtonTextClick(Sender: TObject);
    procedure MIPostponeClick(Sender: TObject);
    procedure MIPresentationmodeClick(Sender: TObject);
    procedure MIPreviousElementClick(Sender: TObject);
    procedure MIPreviousSiblingClick(Sender: TObject);
    procedure MIQueueClozeClick(Sender: TObject);
    procedure MIQueueExtractionClick(Sender: TObject);
    procedure MIRTLClick(Sender: TObject);
    procedure MIReadOnlyClick(Sender: TObject);
    procedure MIRecorderPanelClick(Sender: TObject);
    procedure MIRemember2Click(Sender: TObject);
    procedure MIRememberClick(Sender: TObject);
    procedure MIRememberClozeClick(Sender: TObject);
    procedure MIRememberExtractClick(Sender: TObject);
    procedure MIRenameMemberClick(Sender: TObject);
    procedure MIRepetitionsSimulationClick(Sender: TObject);
    procedure MIRepleatAutoPlayClick(Sender: TObject);
    procedure MIReplyToSelectionClick(Sender: TObject);
    procedure MIResetExtractClick(Sender: TObject);
    procedure MIResetRepHistClick(Sender: TObject);
    procedure MISaveAsDefaultClick(Sender: TObject);
    procedure MISaveAsTemplateClick(Sender: TObject);
    procedure MISaveDefaultLayoutClick(Sender: TObject);
    procedure MISaveFileClick(Sender: TObject);
    procedure MISaveLayoutClick(Sender: TObject);
    procedure MISaveToFileClick(Sender: TObject);
    procedure MIScaleImageClick(Sender: TObject);
    procedure MIScaleableClick(Sender: TObject);
    procedure MIScheduleClozeClick(Sender: TObject);
    procedure MIScheduleExtractClick(Sender: TObject);
    procedure MIScriptClick(Sender: TObject);
    procedure MISearchAndReplaceClick(Sender: TObject);
    procedure MISearchLexiconClick(Sender: TObject);
    procedure MISearchSubstringClick(Sender: TObject);
    procedure MISearchTextClick(Sender: TObject);
    procedure MISearchTextRegistryClick(Sender: TObject);
    procedure MISelectAllClick(Sender: TObject);
    procedure MISelectPreviousComponentsClick(Sender: TObject);
    procedure MISelectReferenceClick(Sender: TObject);
    procedure MISendAsAttachmentClick(Sender: TObject);
    procedure MISendElementClick(Sender: TObject);
    procedure MISendHTMLClick(Sender: TObject);
    procedure MISendPictureClick(Sender: TObject);
    procedure MISendToBackClick(Sender: TObject);
    procedure MISetAlarmClick(Sender: TObject);
    procedure MISetFIClick(Sender: TObject);
    procedure MISetReadPointClick(Sender: TObject);
    procedure MIShowCitationClick(Sender: TObject);
    procedure MIShowReferencesClick(Sender: TObject);
    procedure MIShowRepetitionHistoryClick(Sender: TObject);
    procedure MISkipSourceExtrasClick(Sender: TObject);
    procedure MISliderPanelClick(Sender: TObject);
    procedure MISoundMenuClick(Sender: TObject);
    procedure MISourceClick(Sender: TObject);
    procedure MISpellCheckClick(Sender: TObject);
    procedure MISplitArticleClick(Sender: TObject);
    procedure MIStopButtonTextClick(Sender: TObject);
    procedure MISwapClick(Sender: TObject);
    procedure MISwapSourceViewClick(Sender: TObject);
    procedure MISwitchImageSizeClick(Sender: TObject);
    procedure MISwitchModeClick(Sender: TObject);
    procedure MITaskClick(Sender: TObject);
    procedure MITemplateMenuClick(Sender: TObject);
    procedure MITestClick(Sender: TObject);
    procedure MITestCorrectClick(Sender: TObject);
    procedure MITestNoneClick(Sender: TObject);
    procedure MITestRepetitionClick(Sender: TObject);
    procedure MITestWrongClick(Sender: TObject);
    procedure MITextAlignmentClick(Sender: TObject);
    procedure MITextRegistryClick(Sender: TObject);
    procedure MITextsMenuClick(Sender: TObject);
    procedure MITileComponentsClick(Sender: TObject);
    procedure MITitleClick(Sender: TObject);
    procedure MITitleRefClick(Sender: TObject);
    procedure MITopicClick(Sender: TObject);
    procedure MITransferElementClick(Sender: TObject);
    procedure MITranslateClick(Sender: TObject);
    procedure MITransliterateClick(Sender: TObject);
    procedure MITransparentClick(Sender: TObject);
    procedure MIUndoClick(Sender: TObject);
    procedure MIUndoRepetitionClick(Sender: TObject);
    procedure MIUnicodeClick(Sender: TObject);
    procedure MIUnitConversionClick(Sender: TObject);
    procedure MIUnlinkConceptClick(Sender: TObject);
    procedure MIUnlinkElement1Click(Sender: TObject);
    procedure MIUnlinkElementClick(Sender: TObject);
    procedure MIUnzoomClick(Sender: TObject);
    procedure MIUseAsAboutBoxClick(Sender: TObject);
    procedure MIUseOnDesktopClick(Sender: TObject);
    procedure MIViewFileClick(Sender: TObject);
    procedure MIViewSourceClick(Sender: TObject);
    procedure MIWebSearchClick(Sender: TObject);
    procedure MIWorkloadClick(Sender: TObject);
    procedure MIYTPlayerVersionClick(Sender: TObject);
    procedure MIZoomClick(Sender: TObject);
    procedure MIZoomOptionsClick(Sender: TObject);
    procedure MailBtnClick(Sender: TObject);
    procedure NavBarResize(Sender: TObject);
    procedure NavigationButtonClick(Sender: TObject);
    procedure NextRepDateClick(Sender: TObject);
    procedure Nexthierarchyelement1Click(Sender: TObject);
    procedure Openhyperlink1Click(Sender: TObject);
    procedure Openparsed1Click(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure PassClick(Sender: TObject);
    procedure PickCollectionClick(Sender: TObject);
    procedure PlainTextBtnClick(Sender: TObject);
    procedure Previoushierarchyelement1Click(Sender: TObject);
    procedure PriorityBtnClick(Sender: TObject);
    procedure ProfilerClick(Sender: TObject);
    procedure ReferenceBtnClick(Sender: TObject);
    procedure Resetroot1Click(Sender: TObject);
    procedure Savewithobjects1Click(Sender: TObject);
    procedure ScriptTimerTimer(Sender: TObject);
    procedure SearchBtnClick(Sender: TObject);
    procedure SearchesPopup(Sender: TObject);
    procedure SelectNextComponent1Click(Sender: TObject);
    procedure ShadowMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ShadowMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure ShiftTab1Click(Sender: TObject);
    procedure Solid2Click(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure Tab1Click(Sender: TObject);
    procedure TestClick(Sender: TObject);
    procedure TextPopup(Sender: TObject);
    procedure ToolsBtnClick(Sender: TObject);
    procedure Unlinkconcept1Click(Sender: TObject);
    procedure UntranslateTimerTimer(Sender: TObject);
    procedure Vertical1Click(Sender: TObject);
    procedure Wikipediaarticles1Click(Sender: TObject);
    procedure WindowsDesktop1Click(Sender: TObject);
    procedure YouTubevideos1Click(Sender: TObject);
  private
    { Runtime-created body viewer. The .lfm is left untouched: TIpHtmlPanel is
      parented onto the existing ScrollBox1 from FormCreate. }
    FCollection: TSMCollection;
    FContents: TSMContents;
    FElems: TSMElements;
    FOrder: TIntArray;
    FHtml: TIpHtmlPanel;
    FCurrentSlot: Integer;
    FRoot: string;
    FCollName: string;
    { 当前显示元素的正文原文（ElementBodyBySlot 的返回值）。Extract/Cloze 的
      偏移最终落在这份文本的「可见码点」上，所以必须留底。
      私有字段不参与 .lfm 流式化，放在字段块末尾即可。 }
    FCurrentBody: string;
    { --- Q4：媒体组件（image / shape）的运行时控件 ---------------------
      HTML 正文仍然由 FHtml 显示；这里只画组件组里 HTML 以外的组件。
      字段加在已有字段块末尾（.lfm 流式化不看它们）。 }
    FMediaProvider: TElHtmlMediaProvider;
    FVisuals: TList;
    FVisualSlot: Integer;
    { --- Q5：首次显示时按屏幕工作区收一次窗口高度 --- }
    FClampedWorkArea: Boolean;
    { --- Q6：CloseCollection 重入保护（主窗口可能回调进来） --- }
    FClosingCollection: Boolean;
    { --- Q7：自动补组件已经试过的槽位，避免每次刷新都写盘 --- }
    FEnsureTriedSlot: Integer;
    function BodyToHtml(const ABody: string): string;
    function IsUtf8(const S: string): Boolean;
    function ToUtf8(const S: string): string;
    function RootSlot: Integer;
    function SlotCount: Integer;
    function SlotTypeName(const ASlot: Integer): string;
    procedure UpdateCaption;
    procedure LogNav(const S: string);
    { --- Extract / Cloze：正文选区 --- }
    function PanelDoc: TIpHtml;
    function PanelInternalPanel: TIpHtmlInternalPanel;
    function CollectWords(out AWords: TSMWordInfos): Boolean;
    function MapWordsToPlain(const APlain: string; const AWords: TSMWordInfos;
      AUpto: Integer; out AStarts, AEnds: TSMInts): Boolean;
    function SelectedSpan(const AWords: TSMWordInfos;
      out AFirst, ALast: Integer): Boolean;
    { 选区 -> 纯文本码点偏移（smextract/smcloze 的口径） }
    function SelectionToOffsets(out AStart, AEnd: Integer; out AText: string;
      out AWordCount: Integer; out AMessage: string): Boolean;
    { R12-M：Reading 子菜单的 extract/cloze 变体共用核心（选中文字 -> 子元素 -> 排程） }
    function DoExtractVariant(out NewSlot: Integer; const ACmd: string): Boolean;
    function DoClozeVariant(out NewSlot: Integer; const ACmd: string): Boolean;
    procedure RefreshAfterEdit;
    procedure LogSel(const S: string);
    { 真实实现已经跑完的 handler 仍然保留 DispatchAction 调用点（原来的转发），
      但 DispatchAction 会弹「Not implemented yet」占位框——这里用
      smsettings.SuppressActions 把那个框关掉，只留下调用点。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    { Q4 }
    procedure ClearComponentVisuals;
    function RebuildComponentVisuals: Integer;
    procedure LayoutComponentVisuals;
    { Q5 }
    procedure ClampToWorkArea;
    procedure LayoutBottomBar;
    { Q6 }
    procedure NotifyCollectionClosed;
    function GetCollectionOpen: Boolean;
    function ElementHasHtmlComponent(ASlot: Integer): Boolean;
  public
    { Display element text in the IPRO html panel (ASlot is 1-based). }
    procedure ShowElement(ASlot: Integer);
    { Open a collection and show its root element. }
    procedure LoadCollection(const ARoot: string);
    { Q6: close the collection held by this window and release FCollection. }
    procedure CloseCollection;
    { Q7: 给一个没有正文组件的元素补一个空 HTML 组件组。
      用 smcomponwr.BuildBlockEx + AppendBlock 追加组件组，再把元素记录
      +6 指向新块；正文是 Text 注册表里一个新的空成员。 }
    function EnsureBodyComponent(AColl: TSMCollection; Slot: Integer;
      out Message: string): Boolean;
    { Q6 验收用：窗口当前是否还拿着一个 TSMCollection。 }
    property CollectionOpen: Boolean read GetCollectionOpen;
    { Navigation by name: home / parent / prev / next / last / first. }
    procedure NavigateTo(const AKind: string);
    { 自动化钩子：按「第 AFrom..ATo 个非空白词」在正文里设置选区。
      走的是内部绘制面板的真实鼠标路径（MouseDown/Move/Up），不是绕过 UI。 }
    function SelectWordRange(AFrom, ATo: Integer): Boolean;
    { 当前正文的纯文本（StripTags 后）与整篇词流长度，供测试核对。 }
    function CurrentBodyText: string;
    function BodyWordCount: Integer;
    { 把当前 UI 选区换算成 smextract 用的 TSMSelection；失败返回 False。 }
    function CurrentSelection(out ASel: TSMSelection): Boolean;
    property CurrentSlot: Integer read FCurrentSlot;
  end;

var
  ElWind: TElWind;

implementation

uses
  smsettings, smelwindcomp, smelwindtmpl, uSMMain,
  smcomponwr, smtextreg, smwrite, smelwindlearn, smelwindfmt,
  smelwindedit,
  { W4：Remember / Reschedule / Queue 三命令走 smcommands（R2 实测语义），
    间隔由原版那个 TGetIntervalDlg 问（Remember 1..1825 / Reschedule 1..43800）。 }
  smcommands, smsched, uGetIntervalDlg,
  { R8：references（来源导航）—— registry/Reference.* + reference.dat +
    元素记录 +44 的真实读写，格式见 units\smrefs.pas 单元头。 }
  smrefs,
  { R8C：图片组件编辑（转格式/缩放/压缩/裁剪/导出/组件几何） }
  smimage,
  { R12-L：元素链接 = registry\Link.* + ElementInfo +73（格式见 smlinks 单元头） }
  smlinks,
  { R12-M：Text 注册表浏览器（Search > Text registry / Search text registry） }
  uRegistryForm,
  { R12-N：Commander 对话框（元素窗口底部 Commander 按钮） }
  uCommanderDlg,
  { R12-N：Import articles（浏览器导入对话框） }
  uBrImp,
  { 把活动元素上下文发布给 uSMMain（打破循环依赖，见 smactivectx 单元头） }
  smactivectx;

{ R8C：links 组 / citation 的实现在本单元末尾，handler 在文件上半部分，
  所以先声明。 }
function ElLinksList(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElLinksOpenAll(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElLinksOpenFirst(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElLinksDeleteHyperlink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElLinksInsertUrl(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElLinksInsertFile(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
function ElInsertCitation(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean; forward;
{ R12-M：正文源码只读窗口（复用 R8C 的 ElShowTextWindow）与 extract 标记剥离器 }
function ElShowTextWindow(const ACaption, AText: string): Boolean; forward;
function StripExtractSpans(const Html: string; out Removed: Integer): string; forward;

type
  { Q4：一个运行时绘制的媒体组件（image / shape）。
    Control 的 Owner 是 ElWind，Parent 是 ScrollBox1；Free 时一起释放控件。 }
  TElMediaVisual = class
  public
    Control: TControl;
    Geo: TSMComponentGeometry;
    destructor Destroy; override;
  end;

destructor TElMediaVisual.Destroy;
begin
  if Control <> nil then
    Control.Free;
  inherited Destroy;
end;

{$R *.lfm}

{ ================================ R12-M：Reading 子菜单变体 ================================
  原版动作流水线（R2 的 REMEMBER_SCHEDULE_QUEUE 实测 + 本轮复核）：
    选中文字 -> ExtractElement / ClozeElement 造出子元素 -> Remember / Reschedule /
    Queue 三命令之一作用在**新子元素**上。
  “Remember extract” = 提取 + 默认间隔入队（原版是快速动作，不走间隔对话框）；
  “Schedule extract” = 提取 + 间隔对话框 + Remember；
  “Queue extract”    = 提取 + 标 pending（进待学队列）。
  Extract 与 Cloze 的落盘分别由 smextract / smcloze 完成（两阶段写盘）。 }

{ 去掉正文里所有 <SPAN class=extract>...</SPAN> 包裹、保留里面的文字。
  其它 span（cloze / clozed 等）保持原样；返回删除的 extract 起始标签数。
  用「标签栈」实现，能正确处理嵌套 span：
    * 每个 <span ...> 入栈（记下它是否 extract、以及输出当时的位置）
    * 每个 </span> 出栈；若出栈的是 extract，就把输出从它的起点整段截掉（连内容带
      嵌套标签一起去掉），Removed + 1
  这样 <span class=extract>aaa <span>b</span> ccc</span> 变成空串，
  而不是留下 "aaa  ccc" 或多删外层标签。 }
function StripExtractSpans(const Html: string; out Removed: Integer): string;
type
  TSpanMark = record
    IsExtract: Boolean;
    OutPos: Integer;
  end;
var
  marks: array of TSpanMark;
  i, n, j, markCount, closeLen: Integer;
  low, tag: string;
  isExtract: Boolean;
begin
  Removed := 0;
  Result := '';
  markCount := 0;
  n := Length(Html);
  low := LowerCase(Html);
  i := 1;
  while i <= n do
  begin
    if low[i] = '<' then
    begin
      { 取到本标签的结尾 '>' }
      closeLen := i;
      while (closeLen <= n) and (low[closeLen] <> '>') do
        Inc(closeLen);
      if closeLen > n then
      begin
        Result := Result + Copy(Html, i, MaxInt);
        Break;
      end;
      tag := Copy(low, i, closeLen - i + 1);
      if Copy(tag, 1, 7) = '</span>' then
      begin
        if markCount > 0 then
        begin
          Dec(markCount);
          if marks[markCount].IsExtract then
          begin
            SetLength(Result, marks[markCount].OutPos - 1);
            Inc(Removed);
          end;
        end;
        i := closeLen + 1;
        Continue;
      end;
      if Copy(tag, 1, 5) = '<span' then
      begin
        isExtract := Pos('<span class=extract', tag) = 1;
        SetLength(marks, markCount + 1);
        marks[markCount].IsExtract := isExtract;
        marks[markCount].OutPos := Length(Result) + 1;
        Inc(markCount);
        if not isExtract then
          Result := Result + Copy(Html, i, closeLen - i + 1);
        i := closeLen + 1;
        Continue;
      end;
      { 其它标签（<P>、<A> …）原样保留 }
      Result := Result + Copy(Html, i, closeLen - i + 1);
      i := closeLen + 1;
      Continue;
    end;
    Result := Result + Html[i];
    Inc(i);
  end;
  if markCount <> 0 then
  begin
    { 标签不配对：原样返回，调用方按 Removed=0 处理 }
    Removed := 0;
    Result := Html;
  end;
end;

function TElWind.DoExtractVariant(out NewSlot: Integer; const ACmd: string): Boolean;
var
  sel: TSMSelection;
  res: TSMExtractResult;
  s, e, cnt: Integer;
  txt, msg: string;
begin
  Result := False;
  NewSlot := 0;
  if FCollection = nil then
  begin
    MessageDlg(ACmd, 'Please open a collection first.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not SelectionToOffsets(s, e, txt, cnt, msg) then
  begin
    LogSel(ACmd + ': ' + msg);
    MessageDlg(ACmd, msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  sel.StartOffset := s;
  sel.EndOffset := e;
  sel.Text := txt;
  res := Default(TSMExtractResult);
  if not ExtractElement(FCollection, FCurrentSlot, sel, res) then
  begin
    LogSel(ACmd + ' FAILED: ' + res.Message);
    MessageDlg(ACmd, res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  NewSlot := res.NewSlot;
  LogSel(Format('%s OK: new slot=%d title="%s"', [ACmd, NewSlot, res.TitleText]));
  Result := True;
end;

function TElWind.DoClozeVariant(out NewSlot: Integer; const ACmd: string): Boolean;
var
  sel: TSMClozeSelection;
  res: TSMClozeResult;
  s, e, cnt, chars: Integer;
  txt, msg: string;
begin
  Result := False;
  NewSlot := 0;
  if FCollection = nil then
  begin
    MessageDlg(ACmd, 'Please open a collection first.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not SelectionToOffsets(s, e, txt, cnt, msg) then
  begin
    LogSel(ACmd + ': ' + msg);
    MessageDlg(ACmd, msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  if cnt > 1 then
  begin
    MessageDlg(ACmd, Format('Cloze extracts one word: you selected %d words.', [cnt]),
      mtInformation, [mbOK], 0);
    Exit;
  end;
  chars := VisibleLength(txt);
  if chars > SM_CLOZE_MAX_CHARS then
  begin
    MessageDlg(ACmd, Format('Selection is %d characters (max %d).',
      [chars, SM_CLOZE_MAX_CHARS]), mtInformation, [mbOK], 0);
    Exit;
  end;
  sel.StartOffset := s;
  sel.EndOffset := e;
  sel.Word := txt;
  res := Default(TSMClozeResult);
  if not ClozeElement(FCollection, FCurrentSlot, sel, res) then
  begin
    LogSel(ACmd + ' FAILED: ' + res.Message);
    MessageDlg(ACmd, res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  NewSlot := res.NewSlot;
  LogSel(Format('%s OK: new slot=%d title="%s"', [ACmd, NewSlot, res.TitleText]));
  Result := True;
end;

{ ---------------------------------------------------------------- IPRO 选区 }
{ iphtml.pas 把选区状态全放在 protected / 内部成员里：
    TIpHtmlCustomPanel.FMasterFrame          -> TIpHtmlFrame
    TIpHtmlFrame.HyperPanel                  -> TIpHtmlInternalPanel
    TIpHtmlInternalPanel.SelStart / SelEnd : TPoint   （页面坐标，鼠标 = 客户区 + ViewLeft/Top）
    TIpHtmlInternalPanel.MouseDown/MouseMove/MouseUp  （真实拖选路径）
    TIpHtml.FStartSel / FEndSel : TPoint              （页面坐标）
    TIpHtml.SetSelection(Point, Point)
    TIpHtml.RectList : TFPList                        （只有视口内的元素！）
    TIpHtmlNode.AppendSelection                       （取选中文本）
    TIpHtmlNodeBlock.Layouter.FElementQueue : TFPList （每块的词队列，整篇都是它）
  Pascal 的 protected 对本单元的后代类可见，所以这里用「只加方法、不加字段」的
  cracker 子类读它们：不改 IPRO 源码，也不依赖它的 private 布局
  （只加方法 => 对象字段布局与 vtable 不变，硬转换安全）。 }

type
  TIpLayouterAccess = class(TIpHtmlBaseLayouter)
  public
    function WordQueue: TFPList;
  end;

  TIpBlockAccess = class(TIpHtmlNodeBlock)
  public
    function WordQueue: TFPList;
  end;

  TIpNodeAccess = class(TIpHtmlNode)
  public
    function SelectedText: string;
  end;

  TIpDocAccess = class(TIpHtml)
  public
    function SelStartPt: TPoint;
    function SelEndPt: TPoint;
    function HaveSel: Boolean;
    procedure ForceSelection(APt1, APt2: TPoint);
  end;

  TIpInternalPanelAccess = class(TIpHtmlInternalPanel)
  public
    procedure SimulateDrag(AX1, AY1, AX2, AY2: Integer);
    function ViewOrigin: TPoint;
  end;

  TIpFrameAccess = class(TIpHtmlFrame)
  public
    function Panel01: TIpHtmlInternalPanel;
  end;

  TIpPanelAccess = class(TIpHtmlPanel)
  public
    function Frame01: TIpHtmlFrame;
    function InternalPanel01: TIpHtmlInternalPanel;
    function Doc01: TIpHtml;
  end;

function TIpLayouterAccess.WordQueue: TFPList;
begin
  Result := FElementQueue;
end;

function TIpBlockAccess.WordQueue: TFPList;
begin
  Result := nil;
  if Layouter <> nil then
    Result := TIpLayouterAccess(Layouter).WordQueue;
end;

function TIpNodeAccess.SelectedText: string;
var
  completed: Boolean;
begin
  Result := '';
  completed := False;
  AppendSelection(Result, completed);
end;

function TIpDocAccess.SelStartPt: TPoint;
begin
  Result := FStartSel;
end;

function TIpDocAccess.SelEndPt: TPoint;
begin
  Result := FEndSel;
end;

function TIpDocAccess.HaveSel: Boolean;
begin
  Result := HaveSelection;
end;

procedure TIpDocAccess.ForceSelection(APt1, APt2: TPoint);
begin
  SetSelection(APt1, APt2);
end;

procedure TIpInternalPanelAccess.SimulateDrag(AX1, AY1, AX2, AY2: Integer);
begin
  MouseDown(mbLeft, [], AX1, AY1);
  MouseMove([ssLeft], AX1 + (AX2 - AX1) div 2, AY1 + (AY2 - AY1) div 2);
  MouseMove([ssLeft], AX2, AY2);
  MouseUp(mbLeft, [], AX2, AY2);
end;

function TIpInternalPanelAccess.ViewOrigin: TPoint;
begin
  Result := Point(ViewLeft, ViewTop);
end;

function TIpFrameAccess.Panel01: TIpHtmlInternalPanel;
begin
  Result := HyperPanel;
end;

function TIpPanelAccess.Frame01: TIpHtmlFrame;
begin
  Result := FMasterFrame;
end;

function TIpPanelAccess.InternalPanel01: TIpHtmlInternalPanel;
begin
  Result := nil;
  if FMasterFrame <> nil then
    Result := TIpFrameAccess(FMasterFrame).Panel01;
end;

function TIpPanelAccess.Doc01: TIpHtml;
var
  ip: TIpHtmlInternalPanel;
begin
  Result := nil;
  ip := InternalPanel01;
  if (ip <> nil) and (ip.Hyper <> nil) then
    Result := ip.Hyper;
end;

procedure TElWind.AddNewClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AddNewClick');
end;

procedure TElWind.AddNoteBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AddNoteBtnClick');
end;

procedure TElWind.Alldocuments1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Alldocuments1Click');
end;

procedure TElWind.AutoplayTimerTimer(Sender: TObject);
begin
end;

procedure TElWind.BackButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'BackButtonClick');
end;

procedure TElWind.BadClick(Sender: TObject);
var
  r: TLearnGradeResult;
begin
  { 学习面板：Bad(1) 评分 -> smsched.ApplyReview -> 两阶段落盘 -> 跳下一张 }
  if LearnGrade(Self, FCollection, FCurrentSlot, LRN_BAD, r) then
  begin
    if r.NextSlot > 0 then
      ShowElement(r.NextSlot)
    else if LearnSessionActive then
      LearnStop(Self);
  end;
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'BadClick');
end;

procedure TElWind.CancelLearningClick(Sender: TObject);
begin
  { CancelGrade / CancelShowAnswer：取消评分并结束本次学习会话 }
  if LearnSessionActive then
    LearnStop(Self);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'CancelLearningClick');
end;

procedure TElWind.Cancelalarm1Click(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'Cancelalarm1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'Cancelalarm1Click');
end;

procedure TElWind.Changeroot1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Changeroot1Click');
end;

procedure TElWind.Choosemusic1Click(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'Choosemusic1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'Choosemusic1Click');
end;

procedure TElWind.Clear1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Clear1Click');
end;

procedure TElWind.ClozeButtonClick(Sender: TObject);
var
  sel: TSMClozeSelection;
  res: TSMClozeResult;
  s, e, cnt, chars: Integer;
  txt, msg: string;
begin
  LogSel('Cloze click slot=' + IntToStr(FCurrentSlot));
  if FCollection = nil then
  begin
    MessageDlg('请先打开一个集合', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not SelectionToOffsets(s, e, txt, cnt, msg) then
  begin
    LogSel('Cloze: ' + msg);
    MessageDlg(msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  { Cloze 挖的是「一个词」：选多个词或选得离谱就提示，不要去挖半句话 }
  if cnt > 1 then
  begin
    msg := Format('Cloze 只挖一个词：你选中了 %d 个词（"%s"）', [cnt, txt]);
    LogSel('Cloze: ' + msg);
    MessageDlg(msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  chars := VisibleLength(txt);
  if chars > SM_CLOZE_MAX_CHARS then
  begin
    msg := Format('Cloze 只挖一个词：选中了 %d 个字符（上限 %d）', [chars, SM_CLOZE_MAX_CHARS]);
    LogSel('Cloze: ' + msg);
    MessageDlg(msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  sel.StartOffset := s;
  sel.EndOffset := e;
  sel.Word := txt;
  LogSel(Format('Cloze: slot=%d sel=[%d,%d) word="%s"', [FCurrentSlot, s, e, txt]));
  res := Default(TSMClozeResult);
  if not ClozeElement(FCollection, FCurrentSlot, sel, res) then
  begin
    LogSel('Cloze FAILED: ' + res.Message);
    MessageDlg('Cloze 失败：' + res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  LogSel(Format('Cloze OK: new slot=%d title="%s" parentBody=%d',
    [res.NewSlot, res.TitleText, res.ParentBodyId]));
  RefreshAfterEdit;
  WiredAction(Sender, 'ClozeButtonClick');
end;

procedure TElWind.CommanderBtnClick(Sender: TObject);
var
  f: TCommanderDlg;
begin
  { R12-N：打开 Commander 对话框（TCommanderDlg 自带命令表；Root 指集合根目录后
    可执行 Remember/Extract 等已实现的命令）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CommanderBtnClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'CommanderBtnClick');
    Exit;
  end;
  try
    f := TCommanderDlg.Create(Application);
    f.Root := FCollection.Root;
    f.Show;
    LogSel(Format('Commander: opened for %s', [FCollection.Root]));
  except
    on E: Exception do
      LogSel('Commander FAILED: ' + E.ClassName + ': ' + E.Message);
  end;
  WiredAction(Sender, 'CommanderBtnClick');
end;

procedure TElWind.ComponentMenuPopup(Sender: TObject);
begin
  { 组件菜单每次弹出都会走这里（原版刷新各菜单项的可用/勾选状态）。
    这是「展开菜单」本身的一部分：必须别弹 Not implemented 占位框，否则
    菜单还没出来就被模态框挡住。 }
  WiredAction(Sender, 'ComponentMenuPopup');
end;

procedure TElWind.ComponentOrder1Click(Sender: TObject);
begin
  if ElWindReorderComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'ComponentOrder1Click');
end;

procedure TElWind.ComputePasswordBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ComputePasswordBtnClick');
end;

procedure TElWind.ConceptEditClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ConceptEditClick');
end;

procedure TElWind.ContentsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ContentsClick');
end;

procedure TElWind.CreditPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CreditPanelClick');
end;

procedure TElWind.Cross1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Cross1Click');
end;

procedure TElWind.DefaultConceptBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DefaultConceptBtnClick');
end;

procedure TElWind.DoneClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 完成当前元素（不评分、不改调度），跳到队列里的下一张 }
  if LearnDone(Self, FCollection, FCurrentSlot, nslot) and (nslot > 0) then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'DoneClick');
end;

procedure TElWind.DownloadBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DownloadBtnClick');
end;

procedure TElWind.EditFileBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EditFileBtnClick');
end;

procedure TElWind.ElementMenuPopup(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'ElementMenuPopup') then
    RefreshAfterEdit;
  WiredAction(Sender, 'ElementMenuPopup');
end;

procedure TElWind.Email1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Email1Click');
end;

procedure TElWind.ExtractButtonClick(Sender: TObject);
var
  sel: TSMSelection;
  res: TSMExtractResult;
  s, e, cnt: Integer;
  txt, msg: string;
begin
  LogSel('Extract click slot=' + IntToStr(FCurrentSlot));
  if FCollection = nil then
  begin
    MessageDlg('请先打开一个集合', mtWarning, [mbOK], 0);
    Exit;
  end;
  if not SelectionToOffsets(s, e, txt, cnt, msg) then
  begin
    LogSel('Extract: ' + msg);
    MessageDlg(msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  sel.StartOffset := s;
  sel.EndOffset := e;
  sel.Text := txt;
  LogSel(Format('Extract: slot=%d sel=[%d,%d) words=%d text="%s"',
    [FCurrentSlot, s, e, cnt, txt]));
  res := Default(TSMExtractResult);
  if not ExtractElement(FCollection, FCurrentSlot, sel, res) then
  begin
    LogSel('Extract FAILED: ' + res.Message);
    MessageDlg('Extract 失败：' + res.Message, mtError, [mbOK], 0);
    Exit;
  end;
  LogSel(Format('Extract OK: new slot=%d title="%s" parentBody=%d',
    [res.NewSlot, res.TitleText, res.ParentTitleId]));
  RefreshAfterEdit;
  WiredAction(Sender, 'ExtractButtonClick');
end;

procedure TElWind.FailClick(Sender: TObject);
var
  r: TLearnGradeResult;
begin
  { 学习面板：Fail(2) 评分 -> smsched.ApplyReview -> 两阶段落盘 -> 跳下一张 }
  if LearnGrade(Self, FCollection, FCurrentSlot, LRN_FAIL, r) then
  begin
    if r.NextSlot > 0 then
      ShowElement(r.NextSlot)
    else if LearnSessionActive then
      LearnStop(Self);
  end;
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'FailClick');
end;

procedure TElWind.FilesPopup(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'FilesPopup') then
    RefreshAfterEdit;
  WiredAction(Sender, 'FilesPopup');
end;

procedure TElWind.FindBtnClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'find');
  WiredAction(Sender, 'FindBtnClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.FirstElement1Click(Sender: TObject);
begin
  NavigateTo('first');
  WiredAction(Sender, 'FirstElement1Click');
end;

procedure TElWind.FontBtnClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-dialog');
  WiredAction(Sender, 'FontBtnClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.ForceRepetitionBtnClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：强制按「已重复」重新排期 —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_REPEAT, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'ForceRepetitionBtnClick');
end;

procedure TElWind.FormActivate(Sender: TObject);
begin
  if not FClampedWorkArea then
  begin
    FClampedWorkArea := True;
    ClampToWorkArea;
  end;
  LayoutBottomBar;
end;

procedure TElWind.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TElWind.FormCreate(Sender: TObject);
begin
  FCollection := nil;
  FContents := nil;
  FElems := nil;
  FOrder := nil;
  FCurrentSlot := 0;
  FCollName := '';
  FMediaProvider := nil;
  FVisuals := TList.Create;
  FVisualSlot := 0;
  FClampedWorkArea := False;
  FClosingCollection := False;
  FEnsureTriedSlot := 0;
  { The recovered .lfm keeps ScrollBox1 / PaintBox1 hidden because the original
    painted the element text itself. Reveal the container and put a real html
    renderer inside it - no .lfm edit involved. }
  ScrollBox1.Visible := True;
  PaintBox1.Visible := False;
  FHtml := TIpHtmlPanel.Create(Self);
  FHtml.Name := 'BodyHtml';
  FHtml.Parent := ScrollBox1;
  FHtml.Align := alClient;
  FHtml.Visible := True;
  FHtml.BorderStyle := bsNone;
  FHtml.BgColor := clWhite;
  FHtml.TextColor := clBlack;
  FHtml.MarginWidth := 8;
  FHtml.MarginHeight := 6;
  FHtml.ScrollDist := 32;
  FHtml.AllowTextSelect := True;
  FHtml.DefaultTypeFace := 'Segoe UI';
  FHtml.DefaultFontSize := 11;
  { Q4：<img src> 兜底。原版样本里没有 <img>（图片是独立 image 组件），
    但导入的 HTML 可能带，挂一个 DataProvider 就能解析到 elements\ 里的文件。
    IPRO 真正的接口名是 OnGetImage/GetImage（不是 OnImageRequest）。 }
  FMediaProvider := TElHtmlMediaProvider.Create(Self);
  FMediaProvider.Collection := nil;
  FHtml.DataProvider := FMediaProvider;
  FHtml.SetHtmlFromStr('<html><body><p style="color:#808080">' +
    'SuperMemo 19 rebuild - no collection loaded.</p></body></html>');
  { Q5：.lfm 里 Learn / Add new 是 Visible=False（原版浏览态是显示的）。
    不改 .lfm，运行时打开并按窗口高度重排底部这一排。 }
  if Learn <> nil then
    Learn.Visible := True;
  if AddNew <> nil then
    AddNew.Visible := True;
  if CancelShowAnswer <> nil then
    CancelShowAnswer.Visible := False;
  ClampToWorkArea;
  LayoutBottomBar;
end;

procedure TElWind.FormDeactivate(Sender: TObject);
begin
end;

procedure TElWind.FormDestroy(Sender: TObject);
begin
  ClearComponentVisuals;
  FreeAndNil(FVisuals);
  if FHtml <> nil then
  begin
    FHtml.DataProvider := nil;
    FreeAndNil(FHtml);
  end;
  if FMediaProvider <> nil then
    FreeAndNil(FMediaProvider);
  FreeAndNil(FCollection);
  FContents := nil;
  FElems := nil;
  FOrder := nil;
  FVisualSlot := 0;
end;

procedure TElWind.FormDragDrop(Sender, ASource: TObject; X, AY: Integer);
begin
end;

procedure TElWind.FormDragOver(Sender, ASource: TObject; X, AY: Integer; AState: TDragState; var AAccept: Boolean);
begin
end;

procedure TElWind.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
var
  nslot: Integer;
  fmtCmd: string;
begin
  { 学习面板快捷键：1..5 = Bad..Great，Esc = 停止学习 }
  if LearnKeyDown(Self, FCollection, FCurrentSlot, AKey, AShift, nslot) then
  begin
    if nslot > 0 then
      ShowElement(nslot);
    LearnRefresh(Self, FCollection, FCurrentSlot);
  end;
  { 格式化快捷键（Ctrl+B/I/U、Ctrl+=/-、Tab/Shift+Tab ...）：
    实现在 smelwindfmt；学习面板的 1..5 快捷键在上面，先跑。 }
  fmtCmd := ElWindFmtKeyCommand(AKey, AShift);
  if fmtCmd <> '' then
  begin
    AKey := 0;
    ElWindFmtRun(Self, FCollection, FCurrentSlot, fmtCmd);
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TElWind.FormMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TElWind.FormMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TElWind.FormMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TElWind.FormResize(Sender: TObject);
begin
  LayoutBottomBar;
end;

procedure TElWind.ForwardButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ForwardButtonClick');
end;

procedure TElWind.GoodClick(Sender: TObject);
var
  r: TLearnGradeResult;
begin
  { 学习面板：Good(4) 评分 -> smsched.ApplyReview -> 两阶段落盘 -> 跳下一张 }
  if LearnGrade(Self, FCollection, FCurrentSlot, LRN_GOOD, r) then
  begin
    if r.NextSlot > 0 then
      ShowElement(r.NextSlot)
    else if LearnSessionActive then
      LearnStop(Self);
  end;
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'GoodClick');
end;

procedure TElWind.Gotoroot1Click(Sender: TObject);
begin
  NavigateTo('home');
  WiredAction(Sender, 'Gotoroot1Click');
end;

procedure TElWind.GreatClick(Sender: TObject);
var
  r: TLearnGradeResult;
begin
  { 学习面板：Great(5) 评分 -> smsched.ApplyReview -> 两阶段落盘 -> 跳下一张 }
  if LearnGrade(Self, FCollection, FCurrentSlot, LRN_BRIGHT, r) then
  begin
    if r.NextSlot > 0 then
      ShowElement(r.NextSlot)
    else if LearnSessionActive then
      LearnStop(Self);
  end;
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'GreatClick');
end;

procedure TElWind.HelpBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'HelpBtnClick');
end;

procedure TElWind.HistoryButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'HistoryButtonClick');
end;

procedure TElWind.Horizontal1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Horizontal1Click');
end;

procedure TElWind.ImportBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ImportBtnClick');
end;

procedure TElWind.Importmail1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Importmail1Click');
end;

procedure TElWind.InvCancelgrade1Click(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'InvCancelgrade1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'InvCancelgrade1Click');
end;

procedure TElWind.InvSelectAll1Click(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'InvSelectAll1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'InvSelectAll1Click');
end;

procedure TElWind.LastElement1Click(Sender: TObject);
begin
  NavigateTo('last');
  WiredAction(Sender, 'LastElement1Click');
end;

procedure TElWind.LayoutsBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'LayoutsBtnClick');
end;

procedure TElWind.LearnBarHelpClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：learnbar 帮助 —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_HELP, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'LearnBarHelpClick');
end;

procedure TElWind.LearnClick(Sender: TObject);
var
  first: Integer;
begin
  { 开始学习：按 schedule 建队列，显示 learnbar + 评分面板 }
  if LearnSessionStart(Self, FCollection, FCurrentSlot, False, first) and (first > 0) then
    ShowElement(first);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'LearnClick');
end;

procedure TElWind.LearnbarTabsChange(Sender: TObject);
begin
  { Learn / Edit / Read / Compose / Tools / Alarm 六个页签切换 }
  LearnTabChanged(Self, FCollection, FCurrentSlot, LearnbarTabs.TabIndex);
  WiredAction(Sender, 'LearnbarTabsChange');
end;

procedure TElWind.LearnbarTabsGetImageIndex(Sender: TObject);
begin
  { 页签图标由 ImageList1 决定。.lfm 里这个事件的签名没有 var ImageIndex，
    所以这里只保留事件调用点，改不了图标。 }
  WiredAction(Sender, 'LearnbarTabsGetImageIndex');
end;

procedure TElWind.Link1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Link1Click');
end;

procedure TElWind.LinkConceptBtnClick(Sender: TObject);
begin
  { R12-N：元素窗口的 Link concept 按钮，与 MILinkConceptClick 同一条路 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'LinkConceptBtnClick');
    Exit;
  end;
  if LnkConceptLink(Self, FCollection, FCurrentSlot, 'LinkConceptBtnClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'LinkConceptBtnClick');
end;

procedure TElWind.LinkToHTMLFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'LinkToHTMLFileClick');
end;

procedure TElWind.MIAddHTMLComponentClick(Sender: TObject);
begin
  if ElWindAddHtmlComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddHTMLComponentClick');
end;

procedure TElWind.MIAddImageClick(Sender: TObject);
begin
  if ElWindAddImageComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddImageClick');
end;

procedure TElWind.MIAddReferenceClick(Sender: TObject);
begin
  { R8：references——真实实现在 smrefs（建 Reference 族成员 + 元素 +44 + 标题文本） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddReferenceClick');
    Exit;
  end;
  if RefAddReference(Self, FCollection, FCurrentSlot, 'MIAddReferenceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddReferenceClick');
end;

procedure TElWind.MIAddSoundClick(Sender: TObject);
begin
  if ElWindAddSoundComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddSoundClick');
end;

procedure TElWind.MIAddTemplateClick(Sender: TObject);
begin
  if ElWindAddTemplate(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddTemplateClick');
end;

procedure TElWind.MIAddTextComponentClick(Sender: TObject);
begin
  if ElWindAddTextComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddTextComponentClick');
end;

procedure TElWind.MIAddToSubsetClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Add to subset —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_ADD_SUBSET, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIAddToSubsetClick');
end;

procedure TElWind.MIAddVideoClick(Sender: TObject);
begin
  if ElWindAddVideoComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddVideoClick');
end;

procedure TElWind.MIAlignCenterClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'align-center');
  WiredAction(Sender, 'MIAlignCenterClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIAlignLeftClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'align-left');
  WiredAction(Sender, 'MIAlignLeftClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIAlignRightClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'align-right');
  WiredAction(Sender, 'MIAlignRightClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIAlignmentClick(Sender: TObject);
begin
  if ElWindChangeGeometry(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAlignmentClick');
end;

procedure TElWind.MIAnswerClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAnswerClick');
end;

procedure TElWind.MIApplyTemplateClick(Sender: TObject);
begin
  if ElWindApplyTemplate(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIApplyTemplateClick');
end;

procedure TElWind.MIApplydefaultlayoutClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIApplydefaultlayoutClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIApplydefaultlayoutClick');
end;

procedure TElWind.MIAuthorClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAuthorClick');
end;

procedure TElWind.MIAutoPlayClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIAutoPlayClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAutoPlayClick');
end;

procedure TElWind.MIBackgroundClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBackgroundClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBackgroundClick');
end;

procedure TElWind.MIBckgArrangementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgArrangementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgArrangementClick');
end;

procedure TElWind.MIBckgCenterClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgCenterClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgCenterClick');
end;

procedure TElWind.MIBckgDeleteClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgDeleteClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgDeleteClick');
end;

procedure TElWind.MIBckgStretchClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgStretchClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgStretchClick');
end;

procedure TElWind.MIBckgTileClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgTileClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgTileClick');
end;

procedure TElWind.MIBckgTopLeftClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBckgTopLeftClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBckgTopLeftClick');
end;

procedure TElWind.MIBestForgettingIndexClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Best forgetting index —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_BEST_FI, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIBestForgettingIndexClick');
end;

procedure TElWind.MIBrowseBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBrowseBranchClick');
end;

procedure TElWind.MIBrowserMenuClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIBrowserMenuClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIBrowserMenuClick');
end;

procedure TElWind.MIButtonsPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIButtonsPanelClick');
end;

procedure TElWind.MICaseCapitalizedClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'case-sentence');
  WiredAction(Sender, 'MICaseCapitalizedClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MICaseLowerClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'case-lower');
  WiredAction(Sender, 'MICaseLowerClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MICaseSensitiveClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'case-sensitive');
  WiredAction(Sender, 'MICaseSensitiveClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MICaseUpperClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'case-upper');
  WiredAction(Sender, 'MICaseUpperClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MICheckSourceExtrasClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICheckSourceExtrasClick');
end;

procedure TElWind.MICheckTemplateExtrasClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICheckTemplateExtrasClick');
end;

procedure TElWind.MICleanleadHTMLClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'clean-lead');
  WiredAction(Sender, 'MICleanleadHTMLClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIClearReadPointClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIClearReadPointClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIClearReadPointClick');
end;

procedure TElWind.MIClickPlayClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIClickPlayClick');
end;

procedure TElWind.MICloneClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICloneClick');
end;

procedure TElWind.MICommanderClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICommanderClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICommanderClick');
end;

procedure TElWind.MICommentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICommentClick');
end;

procedure TElWind.MICompColorClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICompColorClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICompColorClick');
end;

procedure TElWind.MICompModeClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICompModeClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICompModeClick');
end;

procedure TElWind.MIComponentMenuClick(Sender: TObject);
var
  p: TPoint;
begin
  { 和原版一样：在鼠标处弹出组件菜单 }
  p := Mouse.CursorPos;
  ComponentMenu.Popup(p.X, p.Y);
end;

procedure TElWind.MIComponentPasteClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIComponentPasteClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIComponentPasteClick');
end;

procedure TElWind.MICompressImageClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICompressImageClick');
    Exit;
  end;
  if ImgCompress(Self, FCollection, FCurrentSlot, False, 'MICompressImageClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICompressImageClick');
end;

procedure TElWind.MICompressImagesClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICompressImagesClick');
    Exit;
  end;
  if ImgCompress(Self, FCollection, FCurrentSlot, True, 'MICompressImagesClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICompressImagesClick');
end;

procedure TElWind.MIConceptClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIConceptClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIConceptClick');
end;

procedure TElWind.MIConceptMapClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIConceptMapClick');
end;

procedure TElWind.MIContinuousPlayClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIContinuousPlayClick');
end;

procedure TElWind.MIConvertToGIFClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIConvertToGIFClick');
end;

procedure TElWind.MIConvertToJPGClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIConvertToJPGClick');
    Exit;
  end;
  if ImgConvert(Self, FCollection, FCurrentSlot, '.jpg', 'MIConvertToJPGClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIConvertToJPGClick');
end;

procedure TElWind.MIConvertToPngClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIConvertToPngClick');
    Exit;
  end;
  if ImgConvert(Self, FCollection, FCurrentSlot, '.png', 'MIConvertToPngClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIConvertToPngClick');
end;

procedure TElWind.MIConverttoBMPClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIConverttoBMPClick');
    Exit;
  end;
  if ImgConvert(Self, FCollection, FCurrentSlot, '.bmp', 'MIConverttoBMPClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIConverttoBMPClick');
end;

procedure TElWind.MICopyClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyClick');
end;

procedure TElWind.MICopyComponentClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyComponentClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyComponentClick');
end;

procedure TElWind.MICopyCutPasteClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyCutPasteClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyCutPasteClick');
end;

procedure TElWind.MICopyElementSourceClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyElementSourceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyElementSourceClick');
end;

procedure TElWind.MICopyPathClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyPathClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyPathClick');
end;

procedure TElWind.MICopyQAClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyQAClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyQAClick');
end;

procedure TElWind.MICopyReferencesClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICopyReferencesClick');
    Exit;
  end;
  RefCopyToClipboard(Self, FCollection, FCurrentSlot, 'MICopyReferencesClick');
  WiredAction(Sender, 'MICopyReferencesClick');
end;

procedure TElWind.MICopyTextClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyTextClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyTextClick');
end;

procedure TElWind.MICopyTextsClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyTextsClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyTextsClick');
end;

procedure TElWind.MICopyToClipboardClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyToClipboardClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyToClipboardClick');
end;

procedure TElWind.MICopyTranscriptionClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICopyTranscriptionClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICopyTranscriptionClick');
end;

procedure TElWind.MICreateConceptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICreateConceptClick');
end;

procedure TElWind.MICreateLinkClick(Sender: TObject);
begin
  { R12-L：元素链接 = registry\Link.* 四件套 + 元素记录 +73（LinkNo），
    不是正文里的 <A>；格式见 units\smlinks.pas 单元头。原版实测：
    Create link 后 Link.mem/rtx/lst/ptr 各写 1 条，元素记录 +73: 0 -> 1。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICreateLinkClick');
    Exit;
  end;
  if LnkCreateLink(Self, FCollection, FCurrentSlot, 'MICreateLinkClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICreateLinkClick');
end;

procedure TElWind.MICropClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICropClick');
    Exit;
  end;
  if ImgCrop(Self, FCollection, FCurrentSlot, 'MICropClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICropClick');
end;

procedure TElWind.MICutClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MICutClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICutClick');
end;

procedure TElWind.MIDateRefClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDateRefClick');
end;

procedure TElWind.MIDecodeUTF8Click(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'decode-utf8');
  WiredAction(Sender, 'MIDecodeUTF8Click');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIDecomposeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDecomposeClick');
end;

procedure TElWind.MIDecreasePriorityClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Decrease priority —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_PRIO_DOWN, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIDecreasePriorityClick');
end;

procedure TElWind.MIDefaultColorClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDefaultColorClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDefaultColorClick');
end;

procedure TElWind.MIDefaultFontClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-default');
  WiredAction(Sender, 'MIDefaultFontClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIDefaultRTLClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'rtl-default');
  WiredAction(Sender, 'MIDefaultRTLClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIDefaultStyleClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'style-default');
  WiredAction(Sender, 'MIDefaultStyleClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIDeleteAfterTextClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDeleteAfterTextClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteAfterTextClick');
end;

procedure TElWind.MIDeleteBeforeCursorClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDeleteBeforeCursorClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteBeforeCursorClick');
end;

procedure TElWind.MIDeleteComponentClick(Sender: TObject);
begin
  if ElWindDeleteComponent(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteComponentClick');
end;

procedure TElWind.MIDeleteComponentsClick(Sender: TObject);
begin
  if ElWindDeleteAllComponents(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteComponentsClick');
end;

procedure TElWind.MIDeleteContentClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDeleteContentClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteContentClick');
end;

procedure TElWind.MIDeleteElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDeleteElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteElementClick');
end;

procedure TElWind.MIDeleteFileClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIDeleteFileClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteFileClick');
end;

procedure TElWind.MIDeleteHyperlinkClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteHyperlinkClick');
    Exit;
  end;
  if ElLinksDeleteHyperlink(Self, FCollection, FCurrentSlot, 'MIDeleteHyperlinkClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteHyperlinkClick');
end;

procedure TElWind.MIDeleteLinkClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteLinkClick');
end;

procedure TElWind.MIDeleteProcessedTextsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteProcessedTextsClick');
end;

procedure TElWind.MIDeleteReferenceClick(Sender: TObject);
begin
  { R8：references——删引用（+44 -> 0、Reference.mem 墓碑、.rtx 填 0x02、
    .ptr 移除成员、Text.mem 标题少一次注册） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteReferenceClick');
    Exit;
  end;
  if RefDeleteReference(Self, FCollection, FCurrentSlot, 'MIDeleteReferenceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDeleteReferenceClick');
end;

procedure TElWind.MIDeleteTemplateExtrasClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteTemplateExtrasClick');
end;

procedure TElWind.MIDeprecateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeprecateClick');
end;

procedure TElWind.MIDetachTemplateClick(Sender: TObject);
begin
  if ElWindDetachTemplate(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDetachTemplateClick');
end;

procedure TElWind.MIDifficultyAnalysisClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Difficulty analysis —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_DIFFICULTY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIDifficultyAnalysisClick');
end;

procedure TElWind.MIDismemberClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDismemberClick');
end;

procedure TElWind.MIDismissClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Dismiss —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_DISMISS, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIDismissClick');
end;

procedure TElWind.MIDisplayAtClick(Sender: TObject);
begin
  if ElWindToggleDisplayAt(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIDisplayAtClick');
end;

procedure TElWind.MIDisplayClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'presentation');
  WiredAction(Sender, 'MIDisplayClick');
end;

procedure TElWind.MIDownloadClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDownloadClick');
end;

procedure TElWind.MIDownloadFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDownloadFileClick');
end;

procedure TElWind.MIDownloadImagesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDownloadImagesClick');
end;

procedure TElWind.MIDragClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'dragging');
  WiredAction(Sender, 'MIDragClick');
end;

procedure TElWind.MIDraggingmodeClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'dragging');
  WiredAction(Sender, 'MIDraggingmodeClick');
end;

procedure TElWind.MIDrillClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Drill（只过不写） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_DRILL, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIDrillClick');
end;

procedure TElWind.MIDuplicateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDuplicateClick');
end;

procedure TElWind.MIEMailClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIEMailClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIEMailClick');
end;

procedure TElWind.MIEMailElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIEMailElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIEMailElementClick');
end;

procedure TElWind.MIEMailFAQClick(Sender: TObject);
var
  path, body, msg: string;
  sl: TStringList;
  i: Integer;
begin
  { R12-M：打开 collection.ini [E-mail] FAQ file 指向的文件（只读窗口） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEMailFAQClick');
    Exit;
  end;
  path := '';
  if FCollection <> nil then
  begin
    sl := TStringList.Create;
    try
      try
        sl.LoadFromFile(IncludeTrailingPathDelimiter(FCollection.Root) + 'collection.ini');
        for i := 0 to sl.Count - 1 do
          if Pos('FAQ file=', sl[i]) = 1 then
          begin
            path := Trim(Copy(sl[i], 10, MaxInt));
            Break;
          end;
      except
        path := '';
      end;
    finally
      sl.Free;
    end;
  end;
  if (path = '') or not FileExists(path) then
  begin
    msg := 'No FAQ file configured (collection.ini [E-mail] FAQ file).';
    if path <> '' then
      msg := 'FAQ file does not exist: ' + path;
    LogSel('E-mail FAQ: ' + msg);
    MessageDlg('E-mail FAQ', msg, mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIEMailFAQClick');
    Exit;
  end;
  sl := TStringList.Create;
  try
    try
      sl.LoadFromFile(path);
      body := sl.Text;
    except
      body := '';
    end;
  finally
    sl.Free;
  end;
  LogSel(Format('E-mail FAQ: %s (%d bytes)', [path, Length(body)]));
  ElShowTextWindow('FAQ: ' + ExtractFileName(path), body);
  WiredAction(Sender, 'MIEMailFAQClick');
end;

procedure TElWind.MIEditClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'editing');
  WiredAction(Sender, 'MIEditClick');
end;

procedure TElWind.MIEditFileClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIEditFileClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIEditFileClick');
end;

procedure TElWind.MIEditFontClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-dialog');
  WiredAction(Sender, 'MIEditFontClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIEditHitAreaClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditHitAreaClick');
end;

procedure TElWind.MIEditMenuClick(Sender: TObject);
begin
  { R12-M：子菜单容器——原版点父项只展开子菜单、本身不执行动作。
    这里只保留调用点，不再弹 “Not implemented yet” 占位框。 }
  WiredAction(Sender, 'MIEditMenuClick');
end;

procedure TElWind.MIEditParamtersClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Element parameters（打开 uElParamDlg） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_PARAMS, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIEditParamtersClick');
end;

procedure TElWind.MIEditReferenceClick(Sender: TObject);
begin
  { R8：references——改引用（照抄原版两个怪癖：Edit 会替换元素标题；
    二次 Edit 只更新 Text 成员和 reference.dat，不动 Reference.rtx/.mem） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditReferenceClick');
    Exit;
  end;
  if RefEditReference(Self, FCollection, FCurrentSlot, 'MIEditReferenceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIEditReferenceClick');
end;

procedure TElWind.MIEditStyleClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'style-edit');
  WiredAction(Sender, 'MIEditStyleClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIEditStylesheetClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'style-editfile');
  WiredAction(Sender, 'MIEditStylesheetClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIEditingmodeClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'editing');
  WiredAction(Sender, 'MIEditingmodeClick');
end;

procedure TElWind.MIElColorClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIElColorClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIElColorClick');
end;

procedure TElWind.MIElementMenuClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIElementMenuClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIElementMenuClick');
end;

procedure TElWind.MIElementPasteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIElementPasteClick');
end;

procedure TElWind.MIElementTypeClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIElementTypeClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIElementTypeClick');
end;

procedure TElWind.MIEncodeUTF8Click(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'encode-utf8');
  WiredAction(Sender, 'MIEncodeUTF8Click');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIExtractImageClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExtractImageClick');
    Exit;
  end;
  if ImgExtract(Self, FCollection, FCurrentSlot, 'MIExtractImageClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIExtractImageClick');
end;

procedure TElWind.MIExtractTaskClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExtractTaskClick');
end;

procedure TElWind.MIFilterClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'plain-text');
  WiredAction(Sender, 'MIFilterClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIFirstChildClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIFirstChildClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFirstChildClick');
end;

procedure TElWind.MIFitAllPicturesClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIFitAllPicturesClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFitAllPicturesClick');
end;

procedure TElWind.MIFitComponentSizeClick(Sender: TObject);
begin
  if ElWindFitComponentSizes(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFitComponentSizeClick');
end;

procedure TElWind.MIFitPictureSizeClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFitPictureSizeClick');
    Exit;
  end;
  if ImgFitSize(Self, FCollection, FCurrentSlot,
    ScrollBox1.ClientWidth, ScrollBox1.ClientHeight, 'MIFitPictureSizeClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFitPictureSizeClick');
end;

procedure TElWind.MIFlagsClick(Sender: TObject);
begin
  { R12-M：子菜单容器——原版点父项只展开子菜单、本身不执行动作。
    这里只保留调用点，不再弹 “Not implemented yet” 占位框。 }
  WiredAction(Sender, 'MIFlagsClick');
end;

procedure TElWind.MIFontColorClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-color');
  WiredAction(Sender, 'MIFontColorClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIForceRepetitionClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Execute repetition —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_REPEAT, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIForceRepetitionClick');
end;

procedure TElWind.MIForgetClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Reset / Forget —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_FORGET, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIForgetClick');
end;

procedure TElWind.MIFramesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFramesClick');
end;

procedure TElWind.MIFullHTMLClick(Sender: TObject);
begin
  if ElWindToggleFullHtml(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFullHTMLClick');
end;

procedure TElWind.MIFullScreenClick(Sender: TObject);
begin
  if ElWindFullScreen(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIFullScreenClick');
end;

procedure TElWind.MIGoToElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIGoToElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIGoToElementClick');
end;

procedure TElWind.MIGoToReadPointClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIGoToReadPointClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIGoToReadPointClick');
end;

procedure TElWind.MIHighlightClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIHighlightClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIHighlightClick');
end;

procedure TElWind.MIHyperlinkClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIHyperlinkClick');
    Exit;
  end;
  ElLinksOpenFirst(Self, FCollection, FCurrentSlot, 'MIHyperlinkClick');
  WiredAction(Sender, 'MIHyperlinkClick');
end;

procedure TElWind.MIIgnoreTextClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIIgnoreTextClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIIgnoreTextClick');
end;

procedure TElWind.MIImageFillClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImageFillClick');
    Exit;
  end;
  if ImgDisplayMode(Self, FCollection, FCurrentSlot, 'filled',
    'MIImageFillClick', ScrollBox1.ClientWidth, ScrollBox1.ClientHeight) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImageFillClick');
end;

procedure TElWind.MIImageMenuClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIImageMenuClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImageMenuClick');
end;

procedure TElWind.MIImageNormalClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImageNormalClick');
    Exit;
  end;
  if ImgDisplayMode(Self, FCollection, FCurrentSlot, 'normal',
    'MIImageNormalClick', ScrollBox1.ClientWidth, ScrollBox1.ClientHeight) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImageNormalClick');
end;

procedure TElWind.MIImageSizeClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIImageSizeClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImageSizeClick');
end;

procedure TElWind.MIImageStretchClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImageStretchClick');
    Exit;
  end;
  if ImgDisplayMode(Self, FCollection, FCurrentSlot, 'proportional',
    'MIImageStretchClick', ScrollBox1.ClientWidth, ScrollBox1.ClientHeight) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImageStretchClick');
end;

procedure TElWind.MIImportArticleClick(Sender: TObject);
var
  f: TBrImp;
begin
  { R12-N：Import articles——打开浏览器导入对话框（TBrImp），集合根写进
    smsettings 的默认集合，对话框自己解析目标集合。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportArticleClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MIImportArticleClick');
    Exit;
  end;
  try
    smsettings.SetDefaultCollection(FCollection.Root);
    f := TBrImp.Create(Application);
    f.Show;
    LogSel(Format('Import articles: opened for %s', [FCollection.Root]));
  except
    on E: Exception do
      LogSel('Import articles FAILED: ' + E.ClassName + ': ' + E.Message);
  end;
  WiredAction(Sender, 'MIImportArticleClick');
end;

procedure TElWind.MIImportBackgroundClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIImportBackgroundClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImportBackgroundClick');
end;

procedure TElWind.MIImportClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIImportClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImportClick');
end;

procedure TElWind.MIImportPicturesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportPicturesClick');
end;

procedure TElWind.MIImposeTemplateClick(Sender: TObject);
begin
  if ElWindImposeTemplate(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIImposeTemplateClick');
end;

procedure TElWind.MIIncreasePriorityClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Increase priority —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_PRIO_UP, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIIncreasePriorityClick');
end;

procedure TElWind.MIInsertCitationClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIInsertCitationClick');
    Exit;
  end;
  if ElInsertCitation(Self, FCollection, FCurrentSlot, 'MIInsertCitationClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIInsertCitationClick');
end;

procedure TElWind.MIInsertElementLinkClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertElementLinkClick');
end;

procedure TElWind.MIInsertHorizontalLineClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'hr');
  WiredAction(Sender, 'MIInsertHorizontalLineClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIInsertOLEClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertOLEClick');
end;

procedure TElWind.MIInsertRegistryScriptLinkClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertRegistryScriptLinkClick');
end;

procedure TElWind.MIItemClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIItemClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIItemClick');
end;

procedure TElWind.MIJumpIntervalClick(Sender: TObject);
const
  RESCHED_MIN = 1;                          { Reschedule 的下限（Remember 用 1..1825） }
var
  days, oldIv: Integer;
  msg: string;
  st: TLearnPanelState;
begin
  { 自检 / --menuclick 静默期间不能弹模态对话框，否则会把菜单自检卡死。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIJumpIntervalClick');
    Exit;
  end;
  { W4：Reschedule（原版 Ctrl+J）。
    实测语义（REMEMBER_SCHEDULE_QUEUE.md §4）：
      弹 TGetIntervalDlg「Interval [1..43800]」
      -> +16=N、+34=N、+49=1、+53=1、repetitions=N+1、priority 队尾
      -> AF / reps / +20 / +48 不动，不记历史、不动 workload
    实现落在 smcommands.Reschedule。 }
  if FCollection = nil then
  begin
    MessageDlg('Reschedule', '请先打开一个集合。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FCurrentSlot < 1 then
  begin
    MessageDlg('Reschedule', '没有当前元素。', mtInformation, [mbOK], 0);
    Exit;
  end;

  oldIv := RESCHED_MIN;
  if LearnStateOf(FCollection, FCurrentSlot, st) then
    oldIv := Round(st.Interval);
  if oldIv < RESCHED_MIN then
    oldIv := RESCHED_MIN;
  if oldIv > SM_CMD_RESCHED_MAX then
    oldIv := SM_CMD_RESCHED_MAX;

  if not AskIntervalDays(Self, 'Reschedule',
    RESCHED_MIN, SM_CMD_RESCHED_MAX, oldIv, days) then
    Exit;                                   { 用户取消 }

  if not smcommands.Reschedule(FCollection, FCurrentSlot, days, msg) then
  begin
    MessageDlg('Reschedule 失败', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'MIJumpIntervalClick');
    Exit;
  end;

  ShowElement(FCurrentSlot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIJumpIntervalClick');
end;

procedure TElWind.MILastChildClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MILastChildClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILastChildClick');
end;

procedure TElWind.MILaterTodayClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Later today（挪到队列末尾） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_LATER_TODAY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MILaterTodayClick');
end;

procedure TElWind.MILayoutManagerClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MILayoutManagerClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILayoutManagerClick');
end;

procedure TElWind.MILearnBranchClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Learn branch —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_LEARN_BRANCH, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MILearnBranchClick');
end;

procedure TElWind.MILinkBackgroundClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkBackgroundClick');
end;

procedure TElWind.MILinkBranchClick(Sender: TObject);
begin
  { R12-L：Link contents——把当前元素和从内容窗口挑的元素并成同一个 link group。
    原版入口会先打开 Contents 窗口再点目标；复刻版用同一个并入核心 + 编号输入框。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkBranchClick');
    Exit;
  end;
  if LnkLinkElement(Self, FCollection, FCurrentSlot, 'MILinkBranchClick',
    'Link contents') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkBranchClick');
end;

procedure TElWind.MILinkComponentToElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkComponentToElementClick');
end;

procedure TElWind.MILinkConceptClick(Sender: TObject);
begin
  { R12-N：把当前元素挂到一个已存在的 Concept 注册表成员上。
    原版语义（Ghidra SetConceptNo）：元素 +69 = 成员号、+0 = 4(Concept)，
    并把槽位加进 Concept.lst 链（useCount+1）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkConceptClick');
    Exit;
  end;
  if LnkConceptLink(Self, FCollection, FCurrentSlot, 'MILinkConceptClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkConceptClick');
end;

procedure TElWind.MILinkElementClick(Sender: TObject);
begin
  { R12-L：Link element——两个元素的 link group 求并集（对应原版
    TElement.LinkElements：两边 GetCreateLinkNo，再 registry 合并）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkElementClick');
    Exit;
  end;
  if LnkLinkElement(Self, FCollection, FCurrentSlot, 'MILinkElementClick',
    'Link element') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkElementClick');
end;

procedure TElWind.MILinkExternalClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkExternalClick');
    Exit;
  end;
  if ElLinksInsertFile(Self, FCollection, FCurrentSlot, 'MILinkExternalClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkExternalClick');
end;

procedure TElWind.MILinkFontClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-dialog');
  WiredAction(Sender, 'MILinkFontClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MILinkImageClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkImageClick');
end;

procedure TElWind.MILinkMemberClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkMemberClick');
end;

procedure TElWind.MILinkReferenceClick(Sender: TObject);
begin
  { R12-N：Reference → Link：把已有的 Reference 注册表成员挂到当前元素上
    （+44 + Reference.lst 链 + useCount，标题文本按原版规则注册两次）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkReferenceClick');
    Exit;
  end;
  if RefLinkExisting(Self, FCollection, FCurrentSlot, 'MILinkReferenceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkReferenceClick');
end;

procedure TElWind.MILinkStyleClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'style-new');
  WiredAction(Sender, 'MILinkStyleClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MILinkTextToElementNoClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkTextToElementNoClick');
end;

procedure TElWind.MILinkToTextRegistryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILinkToTextRegistryClick');
end;

procedure TElWind.MILinkToURLClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILinkToURLClick');
    Exit;
  end;
  if ElLinksInsertUrl(Self, FCollection, FCurrentSlot, 'MILinkToURLClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILinkToURLClick');
end;

procedure TElWind.MIListLinksClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIListLinksClick');
    Exit;
  end;
  ElLinksList(Self, FCollection, FCurrentSlot, 'MIListLinksClick');
  WiredAction(Sender, 'MIListLinksClick');
end;

procedure TElWind.MILoadTemplateFromFileClick(Sender: TObject);
begin
  if ElWindLoadTemplateFromFile(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MILoadTemplateFromFileClick');
end;

procedure TElWind.MILocateExtractsClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Locate extracts —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_LOCATE, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MILocateExtractsClick');
end;

procedure TElWind.MIMailQAClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIMailQAClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIMailQAClick');
end;

procedure TElWind.MIMailTextsClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIMailTextsClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIMailTextsClick');
end;

procedure TElWind.MIMemoryStatusClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Memory status（S / R / D） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_MEMORY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIMemoryStatusClick');
end;

procedure TElWind.MIMercyClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Mercy options —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_MERCY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIMercyClick');
end;

procedure TElWind.MIModeClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIModeClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIModeClick');
end;

procedure TElWind.MIModifyPriorityClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Modify priority —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_PRIORITY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIModifyPriorityClick');
end;

procedure TElWind.MIMoveElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIMoveElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIMoveElementClick');
end;

procedure TElWind.MINewFontClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'font-dialog');
  WiredAction(Sender, 'MINewFontClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MINewStyleClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'style-new');
  WiredAction(Sender, 'MINewStyleClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MINextElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MINextElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MINextElementClick');
end;

procedure TElWind.MINextRepetitionSIncClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Next repetition stability increase —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_NEXT_SINC, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MINextRepetitionSIncClick');
end;

procedure TElWind.MINextSiblingClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MINextSiblingClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MINextSiblingClick');
end;

procedure TElWind.MINoPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MINoPanelClick');
end;

procedure TElWind.MIOLEPropertiesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIOLEPropertiesClick');
end;

procedure TElWind.MIOpenHyperlinksClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIOpenHyperlinksClick');
    Exit;
  end;
  ElLinksOpenAll(Self, FCollection, FCurrentSlot, 'MIOpenHyperlinksClick');
  WiredAction(Sender, 'MIOpenHyperlinksClick');
end;

procedure TElWind.MIOpenInNewWindowClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIOpenInNewWindowClick');
end;

procedure TElWind.MIOptimumRepetitionScheduleClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Optimum repetition schedule —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_OPTIMUM, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIOptimumRepetitionScheduleClick');
end;

procedure TElWind.MIOptionsClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIOptionsClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIOptionsClick');
end;

procedure TElWind.MIOutstandingClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Outstanding queue —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_OUTSTANDING, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIOutstandingClick');
end;

procedure TElWind.MIParentElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIParentElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIParentElementClick');
end;

procedure TElWind.MIParseHTMLClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'parse-html');
  WiredAction(Sender, 'MIParseHTMLClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIPasteArticleClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPasteArticleClick');
end;

procedure TElWind.MIPasteElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPasteElementClick');
end;

procedure TElWind.MIPasteHTMLClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'paste-html');
  WiredAction(Sender, 'MIPasteHTMLClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIPasteTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPasteTemplateClick');
end;

procedure TElWind.MIPathClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIPathClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIPathClick');
end;

procedure TElWind.MIPlainTextClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'plain-text');
  WiredAction(Sender, 'MIPlainTextClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIPlayAtClick(Sender: TObject);
begin
  if ElWindToggleDisplayAt(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIPlayAtClick');
end;

procedure TElWind.MIPlayButtonTextClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIPlayButtonTextClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIPlayButtonTextClick');
end;

procedure TElWind.MIPostponeClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Postpone（打开 uPostponeDlg） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_POSTPONE, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIPostponeClick');
end;

procedure TElWind.MIPresentationmodeClick(Sender: TObject);
begin
  ElWindSetMode(Self, 'presentation');
  WiredAction(Sender, 'MIPresentationmodeClick');
end;

procedure TElWind.MIPreviousElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIPreviousElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIPreviousElementClick');
end;

procedure TElWind.MIPreviousSiblingClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIPreviousSiblingClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIPreviousSiblingClick');
end;

procedure TElWind.MIQueueClozeClick(Sender: TObject);
var
  nslot: Integer;
  msg: string;
begin
  { R12-M：挖空 -> 新子元素标 pending }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIQueueClozeClick');
    Exit;
  end;
  if not DoClozeVariant(nslot, 'MIQueueClozeClick') then
  begin
    WiredAction(Sender, 'MIQueueClozeClick');
    Exit;
  end;
  if not smcommands.QueueElement(FCollection, nslot, msg) then
    MessageDlg('Queue cloze', msg, mtError, [mbOK], 0)
  else
  begin
    ShowElement(nslot);
    RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIQueueClozeClick');
end;

procedure TElWind.MIQueueExtractionClick(Sender: TObject);
var
  msg: string;
begin

  { 自检 / --menuclick 静默期间不能弹模态对话框，否则会把菜单自检卡死。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIQueueExtractionClick');
    Exit;
  end;
  { W4：Queue extract（原版 Reading 菜单，无快捷键）。
    实测语义（REMEMBER_SCHEDULE_QUEUE.md §5）：
      只把元素标成 pending：+1=0、+12=0、+16=0、+34=0、+40=0
      不写 repetitions.dat / workload.dat；只 priority.sub -> 队尾
    实现落在 smcommands.QueueElement。 }
  if (FCollection = nil) or (FCurrentSlot < 1) then
  begin
    MessageDlg('Queue extract', '没有当前元素。', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIQueueExtractionClick');
    Exit;
  end;

  if not smcommands.QueueElement(FCollection, FCurrentSlot, msg) then
  begin
    MessageDlg('Queue extract 失败', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'MIQueueExtractionClick');
    Exit;
  end;

  ShowElement(FCurrentSlot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIQueueExtractionClick');
end;

procedure TElWind.MIRTLClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'rtl');
  WiredAction(Sender, 'MIRTLClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIReadOnlyClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'read-only');
  WiredAction(Sender, 'MIReadOnlyClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIRecorderPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRecorderPanelClick');
end;

procedure TElWind.MIRemember2Click(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Remember（Schedule 菜单） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_REMEMBER, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIRemember2Click');
end;

procedure TElWind.MIRememberClick(Sender: TObject);
var
  days: Integer;
  msg: string;
begin

  { 自检 / --menuclick 静默期间不能弹模态对话框，否则会把菜单自检卡死。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRememberClick');
    Exit;
  end;
  { W4：Remember（原版 Ctrl+M）。
    实测语义（REMEMBER_SCHEDULE_QUEUE.md §3）：
      弹 TGetIntervalDlg「Interval [1..1825]」（默认 1）
      -> +1=1、+12=1、+16=N、+20=now、+34=N、+40=新历史行号
      -> history +1 行、repetitions=N+1、workload 到期日 +1、priority 队尾
      已排程的元素会先被重置为 pending 再排程（实测行为）。
    实现落在 smcommands.Remember。 }
  if FCollection = nil then
  begin
    MessageDlg('Remember', '请先打开一个集合。', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FCurrentSlot < 1 then
  begin
    MessageDlg('Remember', '没有当前元素。', mtInformation, [mbOK], 0);
    Exit;
  end;

  if not AskIntervalDays(Self, 'Remember',
    SM_CMD_REMEMBER_MIN, SM_CMD_REMEMBER_MAX, SM_CMD_REMEMBER_MIN, days) then
    Exit;                                   { 用户取消 }

  if not smcommands.Remember(FCollection, FCurrentSlot, days, msg) then
  begin
    MessageDlg('Remember 失败', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'MIRememberClick');
    Exit;
  end;

  ShowElement(FCurrentSlot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIRememberClick');
end;

procedure TElWind.MIRememberClozeClick(Sender: TObject);
var
  nslot, days: Integer;
  msg: string;
begin
  { R12-M：挖空一个词造子元素 -> 默认间隔（1 天）Remember }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRememberClozeClick');
    Exit;
  end;
  if not DoClozeVariant(nslot, 'MIRememberClozeClick') then
  begin
    WiredAction(Sender, 'MIRememberClozeClick');
    Exit;
  end;
  days := 1;
  if not smcommands.Remember(FCollection, nslot, days, msg) then
    MessageDlg('Remember cloze', msg, mtError, [mbOK], 0)
  else
  begin
    ShowElement(nslot);
    RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIRememberClozeClick');
end;

procedure TElWind.MIRememberExtractClick(Sender: TObject);
var
  nslot, days: Integer;
  msg: string;
begin
  { R12-M：提取选中文字造子元素 -> 按默认间隔（1 天）Remember 新元素 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRememberExtractClick');
    Exit;
  end;
  if not DoExtractVariant(nslot, 'MIRememberExtractClick') then
  begin
    WiredAction(Sender, 'MIRememberExtractClick');
    Exit;
  end;
  days := 1;
  if not smcommands.Remember(FCollection, nslot, days, msg) then
    MessageDlg('Remember extract', msg, mtError, [mbOK], 0)
  else
  begin
    ShowElement(nslot);
    RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIRememberExtractClick');
end;

procedure TElWind.MIRenameMemberClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRenameMemberClick');
end;

procedure TElWind.MIRepetitionsSimulationClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Repetitions simulation —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_SIMULATION, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIRepetitionsSimulationClick');
end;

procedure TElWind.MIRepleatAutoPlayClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIRepleatAutoPlayClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIRepleatAutoPlayClick');
end;

procedure TElWind.MIReplyToSelectionClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIReplyToSelectionClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIReplyToSelectionClick');
end;

procedure TElWind.MIResetExtractClick(Sender: TObject);
var
  body, newBody, msg: string;
  removed: Integer;
begin
  { R12-M：把正文里所有 <SPAN class=extract> 包裹去掉（保留文字），走 FmtWriteBody。
    这是原版 Reset extract 的正文层效果：提取区不再被标成 extract。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetExtractClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MIResetExtractClick');
    Exit;
  end;
  body := FCollection.ElementBodyBySlot(FCurrentSlot);
  if body = '' then
  begin
    LogSel('Reset extract: element ' + IntToStr(FCurrentSlot) + ' has no body');
    WiredAction(Sender, 'MIResetExtractClick');
    Exit;
  end;
  newBody := StripExtractSpans(body, removed);
  LogSel(Format('Reset extract: slot=%d spans=%d %d -> %d bytes',
    [FCurrentSlot, removed, Length(body), Length(newBody)]));
  if removed > 0 then
  begin
    if not FmtWriteBody(Self, FCollection, FCurrentSlot, newBody, msg) then
      MessageDlg('Reset extract', msg, mtError, [mbOK], 0)
    else
      RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIResetExtractClick');
end;

procedure TElWind.MIResetRepHistClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Reset repetition history —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_RESET_HIST, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIResetRepHistClick');
end;

procedure TElWind.MISaveAsDefaultClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveAsDefaultClick');
end;

procedure TElWind.MISaveAsTemplateClick(Sender: TObject);
begin
  ElWindSaveAsTemplate(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MISaveAsTemplateClick');
end;

procedure TElWind.MISaveDefaultLayoutClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISaveDefaultLayoutClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISaveDefaultLayoutClick');
end;

procedure TElWind.MISaveFileClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISaveFileClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISaveFileClick');
end;

procedure TElWind.MISaveLayoutClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISaveLayoutClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISaveLayoutClick');
end;

procedure TElWind.MISaveToFileClick(Sender: TObject);
begin
  ElWindSaveTemplateToFile(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MISaveToFileClick');
end;

procedure TElWind.MIScaleImageClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIScaleImageClick');
    Exit;
  end;
  if ImgScale(Self, FCollection, FCurrentSlot, 'MIScaleImageClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIScaleImageClick');
end;

procedure TElWind.MIScaleableClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIScaleableClick');
end;

procedure TElWind.MIScheduleClozeClick(Sender: TObject);
var
  nslot, days: Integer;
  msg: string;
begin
  { R12-M：挖空 -> 间隔对话框 -> Remember }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIScheduleClozeClick');
    Exit;
  end;
  if not DoClozeVariant(nslot, 'MIScheduleClozeClick') then
  begin
    WiredAction(Sender, 'MIScheduleClozeClick');
    Exit;
  end;
  days := 1;
  if not AskIntervalDays(Self, 'Schedule cloze', SM_CMD_REMEMBER_MIN,
    SM_CMD_REMEMBER_MAX, 1, days) then
  begin
    WiredAction(Sender, 'MIScheduleClozeClick');
    Exit;
  end;
  if not smcommands.Remember(FCollection, nslot, days, msg) then
    MessageDlg('Schedule cloze', msg, mtError, [mbOK], 0)
  else
  begin
    ShowElement(nslot);
    RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIScheduleClozeClick');
end;

procedure TElWind.MIScheduleExtractClick(Sender: TObject);
var
  nslot, days: Integer;
  msg: string;
begin
  { R12-M：提取 -> 间隔对话框 -> Remember（= 排程） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIScheduleExtractClick');
    Exit;
  end;
  if not DoExtractVariant(nslot, 'MIScheduleExtractClick') then
  begin
    WiredAction(Sender, 'MIScheduleExtractClick');
    Exit;
  end;
  days := 1;
  if not AskIntervalDays(Self, 'Schedule extract', SM_CMD_REMEMBER_MIN,
    SM_CMD_REMEMBER_MAX, 1, days) then
  begin
    WiredAction(Sender, 'MIScheduleExtractClick');
    Exit;
  end;
  if not smcommands.Remember(FCollection, nslot, days, msg) then
    MessageDlg('Schedule extract', msg, mtError, [mbOK], 0)
  else
  begin
    ShowElement(nslot);
    RefreshAfterEdit;
  end;
  WiredAction(Sender, 'MIScheduleExtractClick');
end;

procedure TElWind.MIScriptClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIScriptClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIScriptClick');
end;

procedure TElWind.MISearchAndReplaceClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'replace');
  WiredAction(Sender, 'MISearchAndReplaceClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MISearchLexiconClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchLexiconClick');
end;

procedure TElWind.MISearchSubstringClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchSubstringClick');
end;

procedure TElWind.MISearchTextClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'find');
  WiredAction(Sender, 'MISearchTextClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MISearchTextRegistryClick(Sender: TObject);
var
  f: TRegistryForm;
begin
  { R12-M：Search > Search text registry——同一个 Text 注册表浏览器（Find 按钮在里面） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISearchTextRegistryClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MISearchTextRegistryClick');
    Exit;
  end;
  LogSel(Format('Search text registry: opening browser for %s', [FCollection.Root]));
  smsettings.SetDefaultCollection(FCollection.Root);
  try
    f := TRegistryForm.Create(Application);
    f.SetRegistryFamily('Text');
    f.Show;
    LogSel('Search text registry: opened Text registry browser');
  except
    on E: Exception do
      LogSel('Search text registry FAILED: ' + E.ClassName + ': ' + E.Message);
  end;
  WiredAction(Sender, 'MISearchTextRegistryClick');
end;

procedure TElWind.MISelectAllClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISelectAllClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISelectAllClick');
end;

procedure TElWind.MISelectPreviousComponentsClick(Sender: TObject);
begin
  ElWindSelectNextComponent(Self, FCollection, FCurrentSlot, False);
  WiredAction(Sender, 'MISelectPreviousComponentsClick');
end;

procedure TElWind.MISelectReferenceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectReferenceClick');
end;

procedure TElWind.MISendAsAttachmentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISendAsAttachmentClick');
end;

procedure TElWind.MISendElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISendElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISendElementClick');
end;

procedure TElWind.MISendHTMLClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISendHTMLClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISendHTMLClick');
end;

procedure TElWind.MISendPictureClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISendPictureClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISendPictureClick');
end;

procedure TElWind.MISendToBackClick(Sender: TObject);
begin
  if ElWindSendToBack(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISendToBackClick');
end;

procedure TElWind.MISetAlarmClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISetAlarmClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISetAlarmClick');
end;

procedure TElWind.MISetFIClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Forgetting index —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_SET_FI, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MISetFIClick');
end;

procedure TElWind.MISetReadPointClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISetReadPointClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISetReadPointClick');
end;

procedure TElWind.MIShowCitationClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIShowCitationClick');
    Exit;
  end;
  RefShowCitation(Self, FCollection, FCurrentSlot, 'MIShowCitationClick');
  WiredAction(Sender, 'MIShowCitationClick');
end;

procedure TElWind.MIShowReferencesClick(Sender: TObject);
begin
  { R8：references——只读显示元素引用（reference.dat 32B 记录的七项） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIShowReferencesClick');
    Exit;
  end;
  RefShowReferences(Self, FCollection, FCurrentSlot, 'MIShowReferencesClick');
  WiredAction(Sender, 'MIShowReferencesClick');
end;

procedure TElWind.MIShowRepetitionHistoryClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Show repetition history —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_SHOW_HIST, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIShowRepetitionHistoryClick');
end;

procedure TElWind.MISkipSourceExtrasClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISkipSourceExtrasClick');
end;

procedure TElWind.MISliderPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISliderPanelClick');
end;

procedure TElWind.MISoundMenuClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISoundMenuClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISoundMenuClick');
end;

procedure TElWind.MISourceClick(Sender: TObject);
var
  body: string;
begin
  { R12-M：只读显示当前组件正文的 HTML 源码（原版 View source） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISourceClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MISourceClick');
    Exit;
  end;
  body := FCollection.ElementBodyBySlot(FCurrentSlot);
  LogSel(Format('Source: slot=%d bytes=%d', [FCurrentSlot, Length(body)]));
  ElShowTextWindow(Format('HTML source of element %d', [FCurrentSlot]), body);
  WiredAction(Sender, 'MISourceClick');
end;

procedure TElWind.MISpellCheckClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'spell-check');
  WiredAction(Sender, 'MISpellCheckClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MISplitArticleClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISplitArticleClick');
end;

procedure TElWind.MIStopButtonTextClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIStopButtonTextClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIStopButtonTextClick');
end;

procedure TElWind.MISwapClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MISwapClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISwapClick');
end;

procedure TElWind.MISwapSourceViewClick(Sender: TObject);
var
  body: string;
begin
  { R12-M：Template 菜单的 View source——和 MISource 共用只读源码窗口 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISwapSourceViewClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MISwapSourceViewClick');
    Exit;
  end;
  body := FCollection.ElementBodyBySlot(FCurrentSlot);
  LogSel(Format('View source: slot=%d bytes=%d', [FCurrentSlot, Length(body)]));
  ElShowTextWindow(Format('HTML source of element %d', [FCurrentSlot]), body);
  WiredAction(Sender, 'MISwapSourceViewClick');
end;

procedure TElWind.MISwitchImageSizeClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISwitchImageSizeClick');
    Exit;
  end;
  if ImgDisplayMode(Self, FCollection, FCurrentSlot, 'switch',
    'MISwitchImageSizeClick', ScrollBox1.ClientWidth, ScrollBox1.ClientHeight) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MISwitchImageSizeClick');
end;

procedure TElWind.MISwitchModeClick(Sender: TObject);
begin
  ElWindCycleMode(Self);
  WiredAction(Sender, 'MISwitchModeClick');
end;

procedure TElWind.MITaskClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITaskClick');
end;

procedure TElWind.MITemplateMenuClick(Sender: TObject);
begin
  { R12-M：子菜单容器——原版点父项只展开子菜单、本身不执行动作。
    这里只保留调用点，不再弹 “Not implemented yet” 占位框。 }
  WiredAction(Sender, 'MITemplateMenuClick');
end;

procedure TElWind.MITestClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITestClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITestClick');
end;

procedure TElWind.MITestCorrectClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITestCorrectClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITestCorrectClick');
end;

procedure TElWind.MITestNoneClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITestNoneClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITestNoneClick');
end;

procedure TElWind.MITestRepetitionClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITestRepetitionClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITestRepetitionClick');
end;

procedure TElWind.MITestWrongClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITestWrongClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITestWrongClick');
end;

procedure TElWind.MITextAlignmentClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'align-cycle');
  WiredAction(Sender, 'MITextAlignmentClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MITextRegistryClick(Sender: TObject);
var
  f: TRegistryForm;
begin
  { R12-M：打开 Text 注册表浏览器（原版 Search > Text registry）。
    R11-B 已经把 TRegistryForm 做成可独立打开的表单，这里直接复用。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MITextRegistryClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    WiredAction(Sender, 'MITextRegistryClick');
    Exit;
  end;
  LogSel(Format('Text registry: opening browser for %s', [FCollection.Root]));
  smsettings.SetDefaultCollection(FCollection.Root);
  try
    f := TRegistryForm.Create(Application);
    f.SetRegistryFamily('Text');
    f.Show;
    LogSel('Text registry: opened browser');
  except
    on E: Exception do
      LogSel('Text registry FAILED: ' + E.ClassName + ': ' + E.Message);
  end;
  WiredAction(Sender, 'MITextRegistryClick');
end;

procedure TElWind.MITextsMenuClick(Sender: TObject);
begin
  { R12-M：子菜单容器——原版点父项只展开子菜单、本身不执行动作。
    这里只保留调用点，不再弹 “Not implemented yet” 占位框。 }
  WiredAction(Sender, 'MITextsMenuClick');
end;

procedure TElWind.MITileComponentsClick(Sender: TObject);
begin
  if ElWindTileComponents(Self, FCollection, FCurrentSlot) then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITileComponentsClick');
end;

procedure TElWind.MITitleClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITitleClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITitleClick');
end;

procedure TElWind.MITitleRefClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITitleRefClick');
end;

procedure TElWind.MITopicClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITopicClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITopicClick');
end;

procedure TElWind.MITransferElementClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MITransferElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MITransferElementClick');
end;

procedure TElWind.MITranslateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITranslateClick');
end;

procedure TElWind.MITransliterateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITransliterateClick');
end;

procedure TElWind.MITransparentClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'transparent');
  WiredAction(Sender, 'MITransparentClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIUndoClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIUndoClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIUndoClick');
end;

procedure TElWind.MIUndoRepetitionClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Undo repetition —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_UNDO_REP, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIUndoRepetitionClick');
end;

procedure TElWind.MIUnicodeClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'ansi-unicode');
  WiredAction(Sender, 'MIUnicodeClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIUnitConversionClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'unit-convert');
  WiredAction(Sender, 'MIUnitConversionClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.MIUnlinkConceptClick(Sender: TObject);
begin
  { R12-N：解除概念关联：链上摘掉槽位、+69 := 0、+0 := 0(Topic) }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnlinkConceptClick');
    Exit;
  end;
  if LnkConceptUnlink(Self, FCollection, FCurrentSlot, 'MIUnlinkConceptClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIUnlinkConceptClick');
end;

procedure TElWind.MIUnlinkElement1Click(Sender: TObject);
begin
  { R12-L：Unlink element（Concepts 弹出菜单入口）——同 MIUnlinkElementClick }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnlinkElement1Click');
    Exit;
  end;
  if LnkUnlinkElement(Self, FCollection, FCurrentSlot, 'MIUnlinkElement1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIUnlinkElement1Click');
end;

procedure TElWind.MIUnlinkElementClick(Sender: TObject);
begin
  { R12-L：Unlink element——把当前元素从自己的 link group 链里摘掉，+73 := 0；
    group 空了就把该 Link 成员墓碑化（use=0 / rtx 段填 0x02 / ptr 移除）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnlinkElementClick');
    Exit;
  end;
  if LnkUnlinkElement(Self, FCollection, FCurrentSlot, 'MIUnlinkElementClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIUnlinkElementClick');
end;

procedure TElWind.MIUnzoomClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnzoomClick');
    Exit;
  end;
  if ImgUnzoom(Self, FCollection, FCurrentSlot, 'MIUnzoomClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIUnzoomClick');
end;

procedure TElWind.MIUseAsAboutBoxClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUseAsAboutBoxClick');
end;

procedure TElWind.MIUseOnDesktopClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUseOnDesktopClick');
end;

procedure TElWind.MIViewFileClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIViewFileClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIViewFileClick');
end;

procedure TElWind.MIViewSourceClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIViewSourceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIViewSourceClick');
end;

procedure TElWind.MIWebSearchClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MIWebSearchClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIWebSearchClick');
end;

procedure TElWind.MIWorkloadClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：Workload —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_WORKLOAD, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'MIWorkloadClick');
end;

procedure TElWind.MIYTPlayerVersionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIYTPlayerVersionClick');
end;

procedure TElWind.MIZoomClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIZoomClick');
    Exit;
  end;
  if ImgZoom(Self, FCollection, FCurrentSlot, 'MIZoomClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIZoomClick');
end;

procedure TElWind.MIZoomOptionsClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIZoomOptionsClick');
    Exit;
  end;
  ImgZoomOptions(Self, FCollection, FCurrentSlot, 'MIZoomOptionsClick');
  WiredAction(Sender, 'MIZoomOptionsClick');
end;

procedure TElWind.MailBtnClick(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'MailBtnClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MailBtnClick');
end;

procedure TElWind.NavBarResize(Sender: TObject);
begin
end;

procedure TElWind.NavigationButtonClick(Sender: TObject);
var
  kind: string;
begin
  { All five navigation buttons of the recovered NavBar share this single
    OnClick in uElWind.lfm, so dispatch on the sender instead of on a handler
    name. }
  kind := '';
  if Sender = HomeB then
    kind := 'home'
  else if Sender = ParentB then
    kind := 'parent'
  else if Sender = PElementB then
    kind := 'prev'
  else if Sender = NElementB then
    kind := 'next'
  else if Sender = EndB then
    kind := 'last';
  if kind <> '' then
    NavigateTo(kind);
  WiredAction(Sender, 'NavigationButtonClick');
end;

procedure TElWind.NextRepDateClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：显示 / 修改下次复习日期 —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_RESCHEDULE, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'NextRepDateClick');
end;

procedure TElWind.Nexthierarchyelement1Click(Sender: TObject);
begin
  NavigateTo('next');
  WiredAction(Sender, 'Nexthierarchyelement1Click');
end;

procedure TElWind.Openhyperlink1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Openhyperlink1Click');
end;

procedure TElWind.Openparsed1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Openparsed1Click');
end;

procedure TElWind.PaintBox1Paint(Sender: TObject);
begin
end;

procedure TElWind.PassClick(Sender: TObject);
var
  r: TLearnGradeResult;
begin
  { 学习面板：Pass(3) 评分 -> smsched.ApplyReview -> 两阶段落盘 -> 跳下一张 }
  if LearnGrade(Self, FCollection, FCurrentSlot, LRN_PASS, r) then
  begin
    if r.NextSlot > 0 then
      ShowElement(r.NextSlot)
    else if LearnSessionActive then
      LearnStop(Self);
  end;
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'PassClick');
end;

procedure TElWind.PickCollectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PickCollectionClick');
end;

procedure TElWind.PlainTextBtnClick(Sender: TObject);
begin
  { 格式化：真实实现在 smelwindfmt（界面刷新也在里面） }
  ElWindFmtRun(Self, FCollection, FCurrentSlot, 'clear-format');
  WiredAction(Sender, 'PlainTextBtnClick');   { 保留原来的 DispatchAction 调用点 }
end;

procedure TElWind.Previoushierarchyelement1Click(Sender: TObject);
begin
  NavigateTo('prev');
  WiredAction(Sender, 'Previoushierarchyelement1Click');
end;

procedure TElWind.PriorityBtnClick(Sender: TObject);
var
  nslot: Integer;
begin
  { 学习面板 / 学习菜单：打开元素优先级对话框（Alt+P） —— 实现在 smelwindlearn }
  LearnAction(Self, FCollection, FCurrentSlot, LRN_ACT_PRIORITY, nslot);
  if nslot > 0 then
    ShowElement(nslot);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'PriorityBtnClick');
end;

procedure TElWind.ProfilerClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ProfilerClick');
end;

procedure TElWind.ReferenceBtnClick(Sender: TObject);
begin
  { R8C：真实实现在 smimage / smrefs / 本单元末尾的 ElLinks* }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ReferenceBtnClick');
    Exit;
  end;
  RefShowReferences(Self, FCollection, FCurrentSlot, 'ReferenceBtnClick');
  WiredAction(Sender, 'ReferenceBtnClick');
end;

procedure TElWind.Resetroot1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Resetroot1Click');
end;

procedure TElWind.Savewithobjects1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Savewithobjects1Click');
end;

procedure TElWind.ScriptTimerTimer(Sender: TObject);
begin
end;

procedure TElWind.SearchBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SearchBtnClick');
end;

procedure TElWind.SearchesPopup(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'SearchesPopup') then
    RefreshAfterEdit;
  WiredAction(Sender, 'SearchesPopup');
end;

procedure TElWind.SelectNextComponent1Click(Sender: TObject);
begin
  ElWindSelectNextComponent(Self, FCollection, FCurrentSlot, True);
  WiredAction(Sender, 'SelectNextComponent1Click');
end;

procedure TElWind.ShadowMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TElWind.ShadowMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TElWind.ShiftTab1Click(Sender: TObject);
begin
  ElWindSelectNextComponent(Self, FCollection, FCurrentSlot, False);
  WiredAction(Sender, 'ShiftTab1Click');
end;

procedure TElWind.Solid2Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Solid2Click');
end;

procedure TElWind.StopClick(Sender: TObject);
begin
  { 停止学习：结束会话，把 learnbar / 评分面板收起来 }
  LearnStop(Self);
  LearnRefresh(Self, FCollection, FCurrentSlot);
  WiredAction(Sender, 'StopClick');
end;

procedure TElWind.Tab1Click(Sender: TObject);
begin
  ElWindSelectNextComponent(Self, FCollection, FCurrentSlot, True);
  WiredAction(Sender, 'Tab1Click');
end;

procedure TElWind.TestClick(Sender: TObject);
begin
  DispatchAction(Sender, 'TestClick');
end;

procedure TElWind.TextPopup(Sender: TObject);
begin
  if ElWindEditRun(Self, FCollection, FCurrentSlot, 'TextPopup') then
    RefreshAfterEdit;
  WiredAction(Sender, 'TextPopup');
end;

procedure TElWind.ToolsBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ToolsBtnClick');
end;

procedure TElWind.Unlinkconcept1Click(Sender: TObject);
begin
  { R12-N：Concepts 弹出菜单里的 Unlink concept，与 MIUnlinkConceptClick 同一条路 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Unlinkconcept1Click');
    Exit;
  end;
  if LnkConceptUnlink(Self, FCollection, FCurrentSlot, 'Unlinkconcept1Click') then
    RefreshAfterEdit;
  WiredAction(Sender, 'Unlinkconcept1Click');
end;

procedure TElWind.UntranslateTimerTimer(Sender: TObject);
begin
end;

procedure TElWind.Vertical1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Vertical1Click');
end;

procedure TElWind.Wikipediaarticles1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Wikipediaarticles1Click');
end;

procedure TElWind.WindowsDesktop1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'WindowsDesktop1Click');
end;

procedure TElWind.YouTubevideos1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'YouTubevideos1Click');
end;

{ ------------------------------------------------------------------------- }
{ Element body viewer + navigation (smcollection / smnav / TIpHtmlPanel)    }
{ ------------------------------------------------------------------------- }

{ 与 smextract.TagEnd 同口径：从 '<' 扫到第一个 '>'。实现在文件末尾的选区段。 }
function TagEndAt(const S: string; At: Integer): Integer; forward;

{ 取标签里 class 属性的值（A Tag 是不含 <> 的标签体，大小写不敏感）。 }
function ClassAttrOf(const ATag: string): string;
var
  lt: string;
  i, n: Integer;
  s: string;
begin
  Result := '';
  lt := LowerCase(ATag);
  i := Pos('class', lt);
  if i = 0 then
    Exit;
  { 必须是一个独立的属性名：前面是空白 }
  if (i > 1) and not ((ATag[i - 1] = ' ') or (ATag[i - 1] = #9) or
    (ATag[i - 1] = #10) or (ATag[i - 1] = #13)) then
    Exit;
  i := i + 5;
  n := Length(ATag);
  while (i <= n) and ((ATag[i] = ' ') or (ATag[i] = #9)) do
    Inc(i);
  if (i > n) or (ATag[i] <> '=') then
    Exit;
  Inc(i);
  while (i <= n) and ((ATag[i] = ' ') or (ATag[i] = #9)) do
    Inc(i);
  if i > n then
    Exit;
  if (ATag[i] = '"') or (ATag[i] = '''') then
  begin
    s := ATag[i];
    Inc(i);
    while (i <= n) and (ATag[i] <> s[1]) do
    begin
      Result := Result + ATag[i];
      Inc(i);
    end;
  end
  else
    while (i <= n) and (ATag[i] <> ' ') and (ATag[i] <> #9) and
      (ATag[i] <> #13) and (ATag[i] <> #10) do
    begin
      Result := Result + ATag[i];
      Inc(i);
    end;
  Result := LowerCase(Trim(Result));
end;

{ 显示层标记上色。业务层写进正文的是 <SPAN class=extract> / class=cloze /
  class=clozed（class 值不带引号）；IPRO 不认 <style> 里的 class 选择器
  （实测：.zz{...} 完全不生效），只有内联 style 生效，所以渲染前把 class
  换成内联样式。只影响显示，落盘数据一个字节都不动。 }
function DisplayMarkup(const AHtml: string): string;
const
  ST_EXTRACT = 'color:#0000c0;background-color:#dce8ff';
  ST_CLOZE   = 'color:#000000;background-color:#ffff66';
  ST_CLOZED  = 'color:#8b0000;background-color:#ffe9a8';
var
  i, j, n: Integer;
  tagBody, cls, styleStr: string;
begin
  Result := '';
  n := Length(AHtml);
  i := 1;
  while i <= n do
  begin
    if AHtml[i] = '<' then
    begin
      j := TagEndAt(AHtml, i);
      if j > 0 then
      begin
        tagBody := Copy(AHtml, i + 1, j - i - 1);
        styleStr := '';
        if (Length(tagBody) >= 4) and (Copy(LowerCase(tagBody), 1, 4) = 'span') then
        begin
          cls := ClassAttrOf(tagBody);
          if cls = 'extract' then
            styleStr := ST_EXTRACT
          else if cls = 'cloze' then
            styleStr := ST_CLOZE
          else if cls = 'clozed' then
            styleStr := ST_CLOZED;
        end;
        if styleStr <> '' then
          Result := Result + '<span style="' + styleStr + '">'
        else
          Result := Result + Copy(AHtml, i, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    Result := Result + AHtml[i];
    Inc(i);
  end;
end;

function TElWind.IsUtf8(const S: string): Boolean;
var
  i, n, k, need: Integer;
  b: Byte;
begin
  Result := True;
  i := 1;
  n := Length(S);
  while i <= n do
  begin
    b := Byte(S[i]);
    if b < $80 then
    begin
      Inc(i);
      Continue;
    end
    else if (b and $E0) = $C0 then
    begin
      need := 1;
      Inc(i);
    end
    else if (b and $F0) = $E0 then
    begin
      need := 2;
      Inc(i);
    end
    else if (b and $F8) = $F0 then
    begin
      need := 3;
      Inc(i);
    end
    else
      Exit(False);
    for k := 1 to need do
    begin
      if i > n then
        Exit(False);
      if (Byte(S[i]) and $C0) <> $80 then
        Exit(False);
      Inc(i);
    end;
  end;
end;

function TElWind.ToUtf8(const S: string): string;
begin
  if S = '' then
    Exit('');
  if IsUtf8(S) then
    Result := S
  else
    Result := UTF8Encode(S);   { system ANSI codepage (CP936 here) -> UTF-8 }
end;

{ 正文里带内联标签（<SPAN class=extract> 之类）时走的是「原样当 HTML」的分支，
  里面的 CR/LF 会被渲染成空白、段落全并成一行，所以标签外的换行要变成 <br>。
  标签内的换行保持不动（那是 HTML 自己的写法）。 }
function NewlinesToBrOutsideTags(const S: string): string;
var
  i, j, n: Integer;
begin
  Result := '';
  n := Length(S);
  i := 1;
  while i <= n do
  begin
    if S[i] = '<' then
    begin
      j := TagEndAt(S, i);
      if j > 0 then
      begin
        Result := Result + Copy(S, i, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    if S[i] = #10 then
      Result := Result + '<br>'
    else if S[i] <> #13 then
      Result := Result + S[i];
    Inc(i);
  end;
end;

{ The text pool stores plain text for most text components, but some carry
  inline html. Newlines must become <br> or the renderer collapses the
  paragraphs into one line. }
function TElWind.BodyToHtml(const ABody: string): string;
var
  body: string;
begin
  body := ToUtf8(ABody);
  body := StringReplace(body, #13#10, #10, [rfReplaceAll]);
  body := StringReplace(body, #13, #10, [rfReplaceAll]);
  body := StringReplace(body, #0, '', [rfReplaceAll]);
  if Pos('<', body) > 0 then
  begin
    if Pos('<html', LowerCase(body)) > 0 then
      Result := body
    else
      Result := '<html><body>' + NewlinesToBrOutsideTags(body) + '</body></html>';
    Result := DisplayMarkup(Result);
    Exit;
  end;
  body := StringReplace(body, '&', '&amp;', [rfReplaceAll]);
  body := StringReplace(body, '<', '&lt;', [rfReplaceAll]);
  body := StringReplace(body, '>', '&gt;', [rfReplaceAll]);
  body := StringReplace(body, #10, '<br>', [rfReplaceAll]);
  Result := DisplayMarkup('<html><body><p>' + body + '</p></body></html>');
end;

function TElWind.SlotCount: Integer;
begin
  Result := Length(FContents);
end;

function TElWind.RootSlot: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FContents) do
    if FContents[i].Parent = 0 then
      Exit(FContents[i].Ordinal);
  if Length(FContents) > 0 then
    Result := FContents[0].Ordinal;
end;

function TElWind.SlotTypeName(const ASlot: Integer): string;
var
  et: Byte;
begin
  Result := '';
  if (ASlot < 1) or (ASlot > Length(FElems)) then
  begin
    Result := 'invalid slot';
    Exit;
  end;
  et := FElems[ASlot - 1].ElementType;
  case et of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := 'type ' + IntToStr(et);
  end;
  if FElems[ASlot - 1].TitleId = -1 then
    Result := Result + ' (empty slot)';
end;

procedure TElWind.UpdateCaption;
var
  t, titleText: string;
  els: TSMElements;
begin
  if FCollection = nil then
  begin
    Caption := 'SuperMemo';
    Exit;
  end;
  { ★ 2026-12-03 与原版一致：标题栏显示**元素标题**，不是 "Element Window - ..."。
    原版截图：标题栏 = "AAA first paragraph BBB second paragraph CCC third paragraph"
    集合名/槽位信息放在工具栏右侧（Root: EXTEST / tu_mxj）。 }
  titleText := '';
  try
    if (FCollection <> nil) and (FCurrentSlot >= 1) then
    begin
      els := FCollection.Elements;
      if (FCurrentSlot <= Length(els)) and
         (els[FCurrentSlot - 1].TitleId <> SM_FREE_TITLE_ID) then
        titleText := FCollection.ElementText(els[FCurrentSlot - 1].TitleId);
    end;
  except
    titleText := '';
  end;
  if titleText = '' then
  begin
    t := SlotTypeName(FCurrentSlot);
    if t <> '' then
      titleText := Format('%s - slot %d/%d - %s',
        [FCollName, FCurrentSlot, SlotCount, t])
    else
      titleText := Format('%s - slot %d/%d',
        [FCollName, FCurrentSlot, SlotCount]);
  end;
  Caption := titleText;
end;

procedure TElWind.LogNav(const S: string);
var
  fn: string;
  f: TextFile;
begin
  fn := ExtractFilePath(ParamStr(0)) + 'sm19nav.log';
  try
    AssignFile(f, fn);
    if FileExists(fn) then
      Append(f)
    else
      Rewrite(f);
    try
      WriteLn(f, FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now), ' ', S);
    finally
      CloseFile(f);
    end;
  except
    { logging must never break navigation }
  end;
end;

procedure TElWind.ShowElement(ASlot: Integer);
var
  body, emsg: string;
  els: TSMElements;
  visuals: Integer;
begin
  FCurrentSlot := ASlot;
  { 2026-12-02：把「当前集合 + 当前槽位 + 格式命令执行器」发布到 smactivectx，
    让 uSMMain 的元素级菜单（格式工具栏 / 阅读点 / Extract / Cloze…）也能工作。
    这是打破 uSMMain <-> uElWind 循环依赖的唯一接缝：
    两边都 uses 叶子单元 smactivectx，uElWind 负责写、uSMMain 负责读。
    @ElWindFmtRun 的签名与 TSMFmtRunner 一致，直接注册。 }
  if (FCollection <> nil) and (ASlot >= 1) then
    smactivectx.PublishActive(Self, FCollection, ASlot, @ElWindFmtRun)
  else
    smactivectx.ClearActive;
  if FHtml = nil then
    Exit;
  if FCollection = nil then
  begin
    FHtml.SetHtmlFromStr('<html><body><p>No collection loaded.</p></body></html>');
    ElWindRefreshCompBar(Self, nil, 0);
    UpdateCaption;
    Exit;
  end;
  { Q7：新 Topic/Item 在 Contents 里只写了标题（componPos = -1），正文组件
    是第一次打开元素窗口时补出来的。这里自动补一个空 HTML 组件组，只试一次
    （FEnsureTriedSlot），失败就留在日志里，不反复写盘。 }
  try
    els := FCollection.Elements;
    if (ASlot >= 1) and (ASlot <= Length(els)) and
      (els[ASlot - 1].TitleId <> SM_FREE_TITLE_ID) and
      (els[ASlot - 1].ComponPos < 0) and
      ((els[ASlot - 1].ElementType = SM_TYPE_TOPIC) or
       (els[ASlot - 1].ElementType = SM_TYPE_ITEM)) and
      (FEnsureTriedSlot <> ASlot) then
    begin
      FEnsureTriedSlot := ASlot;
      if EnsureBodyComponent(FCollection, ASlot, emsg) then
        LogNav(Format('Q7 auto body component slot=%d: %s', [ASlot, emsg]))
      else
        LogNav(Format('Q7 auto body component slot=%d FAILED: %s',
          [ASlot, emsg]));
    end;
  except
    on E: Exception do
      LogNav('Q7 auto body component EXCEPTION: ' + E.ClassName + ': ' + E.Message);
  end;
  body := '';
  try
    body := FCollection.ElementBodyBySlot(ASlot);
  except
    on E: Exception do
      body := '';
  end;
  FCurrentBody := body;          { 选区偏移的基准：这份正文的「可见码点」 }
  { Q4：遍历组件组，把 image / shape 画在正文面板上层 }
  visuals := RebuildComponentVisuals;
  if Trim(body) = '' then
  begin
    if (visuals > 0) or ElementHasHtmlComponent(ASlot) then
      { 有媒体组件 / 已经有空的 HTML 正文组件：不再显示「no text body」占位 }
      body := ''
    else
      body := '(element at slot ' + IntToStr(ASlot) + ' has no text body)';
  end;
  FHtml.SetHtmlFromStr(BodyToHtml(body));
  { 组件菜单的作用对象：左侧运行时组件条跟着当前元素刷新 }
  ElWindRefreshCompBar(Self, FCollection, ASlot);
  UpdateCaption;
  LogNav(Format('show slot=%d type=%s bytes=%d visuals=%d caption=[%s]',
    [ASlot, SlotTypeName(ASlot), Length(body), visuals, Caption]));
end;

procedure TElWind.LoadCollection(const ARoot: string);
var
  slot: Integer;
begin
  ClearComponentVisuals;
  if FCollection <> nil then
    FreeAndNil(FCollection);
  if FMediaProvider <> nil then
    FMediaProvider.Collection := nil;
  FContents := nil;
  FElems := nil;
  FOrder := nil;
  FCurrentSlot := 0;
  FEnsureTriedSlot := 0;
  FRoot := ARoot;
  FCollName := ExtractFileName(ExcludeTrailingPathDelimiter(ARoot));
  FCollection := TSMCollection.Create(ARoot);
  if FMediaProvider <> nil then
    FMediaProvider.Collection := FCollection;
  try
    if not FCollection.Load then
      LogNav('LoadCollection: Load returned False for ' + ARoot);
    FElems := FCollection.Elements;
    FContents := FCollection.Contents;
    FOrder := FlattenTree(FContents);
    LogNav(Format('open %s elements=%d contents=%d order=%d',
      [ARoot, Length(FElems), Length(FContents), Length(FOrder)]));
    slot := RootSlot;
    if (slot < 1) or (slot > SlotCount) then
    begin
      if Length(FOrder) > 0 then
        slot := FOrder[0]
      else
        slot := 1;
    end;
    ShowElement(slot);
    if FHtml <> nil then
      FHtml.SetFocus;
  except
    on E: Exception do
      LogNav('LoadCollection EXCEPTION: ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure TElWind.NavigateTo(const AKind: string);
var
  k: string;
  r: TNavigationResult;
  target, before: Integer;
begin
  if (FCollection = nil) or (FCurrentSlot < 1) then
  begin
    LogNav('nav ' + AKind + ' ignored: no collection / no current slot');
    Exit;
  end;
  k := LowerCase(Trim(AKind));
  before := FCurrentSlot;
  target := 0;
  r.Slot := 0;
  r.Kind := '';
  r.Reason := '';
  if (k = 'home') or (k = 'root') then
  begin
    r := NavigateToRoot(FContents, before);
    if r.Slot > 0 then
      target := r.Slot
    else
    begin
      target := RootSlot;
      r.Kind := 'root_fallback';
    end;
  end
  else if k = 'parent' then
    r := NavigateParent(FContents, before)
  else if k = 'prev' then
    r := NavigatePrevInOrder(FContents, before)
  else if k = 'next' then
    r := NavigateNextInOrder(FContents, before)
  else if k = 'firstchild' then
    r := NavigateFirstChild(FContents, before)
  else if k = 'lastchild' then
    r := NavigateLastChild(FContents, before)
  else if k = 'first' then
  begin
    if Length(FOrder) > 0 then
    begin
      target := FOrder[0];
      r.Kind := 'first';
    end;
  end
  else if k = 'last' then
  begin
    if Length(FOrder) > 0 then
    begin
      target := FOrder[High(FOrder)];
      r.Kind := 'last';
    end;
  end
  else
  begin
    LogNav('nav unknown kind: ' + AKind);
    Exit;
  end;
  if target = 0 then
    target := r.Slot;
  if target < 1 then
  begin
    LogNav(Format('nav %s slot=%d FAILED kind=%s reason=%s',
      [k, before, r.Kind, r.Reason]));
    Exit;
  end;
  LogNav(Format('nav %s %d -> %d kind=%s reason=%s',
    [k, before, target, r.Kind, r.Reason]));
  ShowElement(target);
end;

{ ------------------------------------------------------------------------- }
{ Extract / Cloze：正文选区 -> 纯文本码点偏移                               }
{ ------------------------------------------------------------------------- }

{ 与 smextract.TagEnd 同口径：从 '<' 扫到第一个 '>'（中间遇到的 '<' 不当边界）。 }
function TagEndAt(const S: string; At: Integer): Integer;
var
  j, n: Integer;
begin
  n := Length(S);
  j := At;
  while (j <= n) and (S[j] <> '>') do
    Inc(j);
  if j <= n then
    Result := j
  else
    Result := 0;
end;

{ 原始正文里 byte 偏移 AByteOff 之前的「可见码点」数。
  「可见」= 不在 <...> 里，与 smextract.VisibleLength / SliceChars 完全同一口径：
  Extract/Cloze 的 StartOffset/EndOffset 就是按这个数计数的。 }
function VisibleCharsBefore(const Body: string; AByteOff: Integer): Integer;
var
  i, j, n: Integer;
begin
  Result := 0;
  n := Length(Body);
  i := 1;
  while i <= n do
  begin
    if (i - 1) >= AByteOff then
      Exit;                             { 已经数到目标字节位置 }
    if Body[i] = '<' then
    begin
      j := TagEndAt(Body, i);
      if j > 0 then
      begin
        if (j - 1) >= AByteOff then
          Exit;                         { 目标落在标签内部：算到标签前为止 }
        i := j + 1;
        Continue;
      end;
    end;
    Inc(i, Utf8CharLen(Body, i));
    Inc(Result);
  end;
end;

function IsBlankByte(b: AnsiChar): Boolean;
begin
  Result := (b = ' ') or (b = #9) or (b = #10) or (b = #13);
end;

{ At 指向 '&'（1-based）。成功时 ALen = 实体占的字节数，AText = 解码后的 UTF-8。
  只认常见的几个；认不出就返回 False（'&' 当普通字符）。 }
function DecodeHtmlEntity(const S: string; At: Integer; out ALen: Integer;
  out AText: string): Boolean;
var
  n, j, code, base, digits: Integer;
  name, num: string;
  us: UnicodeString;
begin
  Result := False;
  ALen := 0;
  AText := '';
  n := Length(S);
  j := At + 1;
  while (j <= n) and (S[j] <> ';') and ((j - At) <= 10) do
    Inc(j);
  if (j > n) or (S[j] <> ';') then
    Exit;
  name := LowerCase(Copy(S, At + 1, j - At - 1));
  ALen := j - At + 1;
  if name = 'amp' then
    AText := '&'
  else if name = 'lt' then
    AText := '<'
  else if name = 'gt' then
    AText := '>'
  else if name = 'quot' then
    AText := '"'
  else if name = 'apos' then
    AText := ''''
  else if name = 'nbsp' then
    AText := ' '
  else if (Length(name) > 1) and (name[1] = '#') then
  begin
    base := 10;
    num := Copy(name, 2, MaxInt);
    if (num <> '') and (num[1] = 'x') then
    begin
      base := 16;
      num := Copy(num, 2, MaxInt);
    end;
    if num = '' then
      Exit;
    digits := 0;
    code := 0;
    while num <> '' do
    begin
      case num[1] of
        '0'..'9': code := code * base + (Ord(num[1]) - Ord('0'));
        'a'..'f': code := code * base + (Ord(num[1]) - Ord('a') + 10);
        'A'..'F': code := code * base + (Ord(num[1]) - Ord('A') + 10);
      else
        Exit;
      end;
      Inc(digits);
      num := Copy(num, 2, MaxInt);
    end;
    if (digits = 0) or (code <= 0) or (code > $FFFF) then
      Exit;
    us := UnicodeString(WideChar(code));
    AText := UTF8Encode(us);
  end
  else
    Exit;
  Result := True;
end;

{ 在 Norm 里从 AFrom 起找 W。先要「词边界」（前后是空白或首尾），
  否则 Para1 会错配到 Para10；找不到再放宽一次（软连字符之类的边界情况）。 }
function FindWordStrict(const Norm, W: string; AFrom, ATo: Integer): Integer;
var
  i, j, n, wl: Integer;
  hit: Boolean;
begin
  Result := 0;
  n := ATo;
  wl := Length(W);
  if (wl = 0) or (wl > n) then
    Exit;
  i := AFrom;
  while i <= n - wl + 1 do
  begin
    if (Norm[i] = W[1]) and ((i = 1) or IsBlankByte(Norm[i - 1])) then
    begin
      hit := True;
      for j := 2 to wl do
        if Norm[i + j - 1] <> W[j] then
        begin
          hit := False;
          Break;
        end;
      if hit and ((i + wl > n) or IsBlankByte(Norm[i + wl])) then
        Exit(i);
    end;
    Inc(i);
  end;
end;

function FindWordLoose(const Norm, W: string; AFrom, ATo: Integer): Integer;
var
  i, j, n, wl: Integer;
  hit: Boolean;
begin
  Result := 0;
  n := ATo;
  wl := Length(W);
  if (wl = 0) or (wl > n) then
    Exit;
  i := AFrom;
  while i <= n - wl + 1 do
  begin
    if Norm[i] = W[1] then
    begin
      hit := True;
      for j := 2 to wl do
        if Norm[i + j - 1] <> W[j] then
        begin
          hit := False;
          Break;
        end;
      if hit then
        Exit(i);
    end;
    Inc(i);
  end;
end;

{ 把 IPRO 词流对齐到正文（StripTags 之前的**原始**正文）的可见码点偏移。

  两边是同一份正文的两种投影：
    * IPRO：按空格切词（空白本身也是 etWord；行尾空白会挂在词尾，所以要 Trim）、
      实体解码（&amp; -> &）、丢掉行首空白；
    * smextract：偏移按「原始正文去掉标签后」的码点计，实体**不**解码
      （&amp; 算 5 个可见字符）。
  所以先把正文编成 Norm（实体解码后的视图）+ 两个平行数组
  (NormSrc = 该字节在原文里的起点，NormEnd = 该字符在原文里的终点)，
  在 Norm 里顺序贪心匹配，命中后换算回原文的可见码点偏移。 }
function TElWind.MapWordsToPlain(const APlain: string; const AWords: TSMWordInfos;
  AUpto: Integer; out AStarts, AEnds: TSMInts): Boolean;
var
  norm: string;
  normSrc, normEnd: TSMInts;
  i, o, n, k, idx, p, cap: Integer;
  elen: Integer;
  etext, w: string;
  okEntity: Boolean;
begin
  Result := False;
  AStarts := nil;
  AEnds := nil;
  n := Length(APlain);
  SetLength(AStarts, Length(AWords));
  SetLength(AEnds, Length(AWords));
  for i := 0 to High(AStarts) do
  begin
    AStarts[i] := -1;
    AEnds[i] := -1;
  end;
  if n = 0 then
    Exit;

  SetLength(norm, n + 1);
  SetLength(normSrc, n + 1);
  SetLength(normEnd, n + 1);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if APlain[i] = '&' then
    begin
      okEntity := DecodeHtmlEntity(APlain, i, elen, etext);
      if okEntity then
      begin
        for k := 1 to Length(etext) do
        begin
          Inc(o);
          norm[o] := etext[k];
          normSrc[o] := i;
          normEnd[o] := i + elen;
        end;
        Inc(i, elen);
        Continue;
      end;
    end;
    cap := Utf8CharLen(APlain, i);
    for k := 1 to cap do
    begin
      Inc(o);
      norm[o] := APlain[i + k - 1];
      normSrc[o] := i;
      normEnd[o] := i + cap;
    end;
    Inc(i, cap);
  end;
  SetLength(norm, o);

  p := 1;
  for idx := 0 to AUpto do
  begin
    if idx > High(AWords) then
      Break;
    w := Trim(AWords[idx].Text);
    if w = '' then
      Continue;
    if p > Length(norm) then
      Break;
    k := FindWordStrict(norm, w, p, Length(norm));
    if k = 0 then
      k := FindWordLoose(norm, w, p, Length(norm));
    if k = 0 then
      Continue;                       { 对不上就跳过，后面的词继续往前找 }
    { normSrc / normEnd 存的是 1-based 字符串下标；VisibleCharsBefore 要的是
      0-based 字节偏移，所以两边都减 1。 }
    AStarts[idx] := VisibleCharsBefore(APlain, normSrc[k] - 1);
    AEnds[idx] := VisibleCharsBefore(APlain, normEnd[k + Length(w) - 1] - 1);
    p := k + Length(w);
  end;
  Result := True;
end;

function TElWind.PanelDoc: TIpHtml;
begin
  Result := nil;
  if FHtml = nil then
    Exit;
  Result := TIpPanelAccess(FHtml).Doc01;
end;

function TElWind.PanelInternalPanel: TIpHtmlInternalPanel;
begin
  Result := nil;
  if FHtml = nil then
    Exit;
  Result := TIpPanelAccess(FHtml).InternalPanel01;
end;

{ 整篇词流（文档顺序）。注意不能用 TIpHtml.RectList：那只装「视口内被绘制」的元素
  （实测：40 段正文 280 个词，RectList 只有 70 个）。块树的
  TIpHtmlNodeBlock.Layouter.FElementQueue 才是整篇，而且顺序就是文档顺序。 }
function TElWind.CollectWords(out AWords: TSMWordInfos): Boolean;
var
  doc: TIpHtml;
  acc: TSMWordInfos;
  count: Integer;

  procedure Emit(const W: string; ASel: Boolean; const R: TRect);
  begin
    if count >= Length(acc) then
      SetLength(acc, count + 64);
    acc[count].Text := W;
    acc[count].Sel := ASel;
    acc[count].PageRect := R;
    Inc(count);
  end;

  procedure Walk(Node: TIpHtmlNode);
  var
    i, k: Integer;
    q: TFPList;
    e: PIpHtmlElement;
    multi: TIpHtmlNodeMulti;
  begin
    if Node = nil then
      Exit;
    if Node is TIpHtmlNodeBlock then
    begin
      q := TIpBlockAccess(TIpHtmlNodeBlock(Node)).WordQueue;
      if q <> nil then
        for k := 0 to q.Count - 1 do
        begin
          e := PIpHtmlElement(q[k]);
          if e^.ElementType = etWord then
            Emit(e^.AnsiWord, e^.IsSelected, e^.WordRect2);
        end;
    end;
    if Node is TIpHtmlNodeMulti then
    begin
      multi := TIpHtmlNodeMulti(Node);
      for i := 0 to multi.ChildCount - 1 do
        Walk(multi.ChildNode[i]);
    end;
  end;

begin
  AWords := nil;
  Result := False;
  doc := PanelDoc;
  if (doc = nil) or (doc.HtmlNode = nil) then
    Exit;
  acc := nil;
  count := 0;
  Walk(doc.HtmlNode);
  SetLength(acc, count);
  AWords := acc;
  Result := count > 0;
end;

function TElWind.SelectedSpan(const AWords: TSMWordInfos;
  out AFirst, ALast: Integer): Boolean;
var
  i: Integer;
begin
  AFirst := -1;
  ALast := -1;
  for i := 0 to High(AWords) do
    if AWords[i].Sel and (Trim(AWords[i].Text) <> '') then
    begin
      if AFirst < 0 then
        AFirst := i;
      ALast := i;
    end;
  Result := (AFirst >= 0) and (ALast >= AFirst);
end;

function TElWind.SelectionToOffsets(out AStart, AEnd: Integer; out AText: string;
  out AWordCount: Integer; out AMessage: string): Boolean;
var
  words: TSMWordInfos;
  first, last, i, cnt: Integer;
  plain: string;
  starts, ends: TSMInts;
begin
  Result := False;
  AStart := 0;
  AEnd := 0;
  AText := '';
  AWordCount := 0;
  AMessage := '';
  if FCollection = nil then
  begin
    AMessage := '还没有打开集合';
    Exit;
  end;
  if not CollectWords(words) then
  begin
    AMessage := '正文还没渲染出来（拿不到 IPRO 词流）';
    Exit;
  end;
  if not SelectedSpan(words, first, last) then
  begin
    AMessage := '请先在正文里选中一段文字';
    Exit;
  end;
  cnt := 0;
  for i := first to last do
    if Trim(words[i].Text) <> '' then
      Inc(cnt);
  AWordCount := cnt;
  plain := StripTags(FCurrentBody);
  if Trim(plain) = '' then
  begin
    AMessage := '当前元素没有正文';
    Exit;
  end;
  if not MapWordsToPlain(plain, words, last, starts, ends) then
  begin
    AMessage := '选区无法换算成正文偏移';
    Exit;
  end;
  if (starts[first] < 0) or (ends[last] < 0) then
  begin
    AMessage := '选区里的词在正文中定位不到（请重新选择）';
    Exit;
  end;
  AStart := starts[first];
  AEnd := ends[last];
  if AEnd <= AStart then
  begin
    AMessage := '选区是空的';
    Exit;
  end;
  AText := SliceChars(FCurrentBody, AStart, AEnd);
  Result := True;
end;

function TElWind.CurrentSelection(out ASel: TSMSelection): Boolean;
var
  s, e, cnt: Integer;
  t, m: string;
begin
  ASel.StartOffset := 0;
  ASel.EndOffset := 0;
  ASel.Text := '';
  Result := SelectionToOffsets(s, e, t, cnt, m);
  if Result then
  begin
    ASel.StartOffset := s;
    ASel.EndOffset := e;
    ASel.Text := t;
  end;
end;

procedure TElWind.LogSel(const S: string);
begin
  LogNav('[sel] ' + S);
end;

function TElWind.CurrentBodyText: string;
begin
  Result := StripTags(FCurrentBody);
end;

function TElWind.BodyWordCount: Integer;
var
  words: TSMWordInfos;
  i: Integer;
begin
  Result := 0;
  if not CollectWords(words) then
    Exit;
  for i := 0 to High(words) do
    if Trim(words[i].Text) <> '' then
      Inc(Result);
end;

{ 自动化钩子：选中第 AFrom..ATo 个非空白词。走内部绘制面板的真实鼠标路径
  （MouseDown -> MouseMove -> MouseUp），所以这同时也验证了鼠标选区的接线。 }
function TElWind.SelectWordRange(AFrom, ATo: Integer): Boolean;
var
  words: TSMWordInfos;
  ip: TIpHtmlInternalPanel;
  doc: TIpHtml;
  i, n: Integer;
  r1, r2: TRect;
  p1, p2: TPoint;
begin
  Result := False;
  if not CollectWords(words) then
  begin
    LogSel('SelectWordRange: 无词流');
    Exit;
  end;
  doc := PanelDoc;
  ip := PanelInternalPanel;
  if (doc = nil) or (ip = nil) then
  begin
    LogSel('SelectWordRange: 没有 IPRO 文档/绘制面板');
    Exit;
  end;
  r1 := Rect(0, 0, 0, 0);
  r2 := Rect(0, 0, 0, 0);
  n := 0;
  for i := 0 to High(words) do
    if Trim(words[i].Text) <> '' then
    begin
      if n = AFrom then
        r1 := words[i].PageRect;
      if n = ATo then
      begin
        r2 := words[i].PageRect;
        Break;
      end;
      Inc(n);
    end;
  if (r1.Right <= r1.Left) or (r2.Right <= r2.Left) then
  begin
    LogSel(Format('SelectWordRange %d..%d: 词下标越界（共 %d 个非空白词）',
      [AFrom, ATo, BodyWordCount]));
    Exit;
  end;
  { 页面坐标 -> 客户区坐标（TIpHtml.PagePtToScreen 是 public） }
  p1 := doc.PagePtToScreen(Point(r1.Left + 1, (r1.Top + r1.Bottom) div 2));
  p2 := doc.PagePtToScreen(Point(r2.Right - 1, (r2.Top + r2.Bottom) div 2));
  TIpInternalPanelAccess(ip).SimulateDrag(p1.X, p1.Y, p2.X, p2.Y);
  LogSel(Format('SelectWordRange %d..%d page( %d,%d -> %d,%d ) client( %d,%d -> %d,%d )',
    [AFrom, ATo, r1.Left + 1, (r1.Top + r1.Bottom) div 2, r2.Right - 1,
     (r2.Top + r2.Bottom) div 2, p1.X, p1.Y, p2.X, p2.Y]));
  Result := True;
end;

{ 业务函数已经把 9 个文件按两阶段落盘了；TSMCollection 的 Elements / Contents /
  TextPool / ComponData 每次都从磁盘读，所以这里只要丢掉旧的数组、重新取一遍。 }
procedure TElWind.RefreshAfterEdit;
begin
  if FCollection = nil then
    Exit;
  FElems := FCollection.Elements;
  FContents := FCollection.Contents;
  FOrder := FlattenTree(FContents);
  LogSel(Format('refresh elements=%d contents=%d order=%d slot=%d',
    [Length(FElems), Length(FContents), Length(FOrder), FCurrentSlot]));
  ShowElement(FCurrentSlot);
end;

procedure TElWind.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ ------------------------------------------------------------------ Q4 媒体 }
{ 组件的几何字段是 0..10000 的虚拟画布（GEO_SINGLE = 100,200,9700,9300），
  ElMediaComponentRect 按 ScrollBox1 的客户区换算成像素。 }

procedure TElWind.ClearComponentVisuals;
var
  i: Integer;
begin
  FVisualSlot := 0;
  if FVisuals = nil then
    Exit;
  for i := 0 to FVisuals.Count - 1 do
    TObject(FVisuals[i]).Free;
  FVisuals.Clear;
end;

procedure TElWind.LayoutComponentVisuals;
var
  i, w, h: Integer;
  v: TElMediaVisual;
  r: TRect;
begin
  if (FVisuals = nil) or (ScrollBox1 = nil) then
    Exit;
  w := ScrollBox1.ClientWidth;
  h := ScrollBox1.ClientHeight;
  if w < 8 then
    w := 8;
  if h < 8 then
    h := 8;
  for i := 0 to FVisuals.Count - 1 do
  begin
    v := TElMediaVisual(FVisuals[i]);
    r := ElMediaComponentRect(v.Geo, w, h);
    v.Control.SetBounds(r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top);
    { TImage/TShape 是 TGraphicControl（不是窗口），会被窗口化的 FHtml 盖住；
      所以每个媒体组件都包在一个 TPanel（TWinControl）里，Control 指外框。 }
    v.Control.BringToFront;
  end;
end;

function TElWind.RebuildComponentVisuals: Integer;
var
  specs: TSMCompSpecs;
  cpos, i: Integer;
  path: string;
  img: TImage;
  host: TPanel;
  v: TElMediaVisual;
begin
  Result := 0;
  ClearComponentVisuals;
  if (FCollection = nil) or (FCurrentSlot < 1) or (FVisuals = nil) or
    (ScrollBox1 = nil) then
    Exit;
  if not ElWindReadComponents(FCollection, FCurrentSlot, specs, cpos) then
  begin
    LogNav(Format('Q4 slot %d: component group unreadable', [FCurrentSlot]));
    Exit;
  end;
  if cpos < 0 then
  begin
    LogNav(Format('Q4 slot %d: componPos=-1 (no component group)',
      [FCurrentSlot]));
    Exit;
  end;
  FVisualSlot := FCurrentSlot;
  for i := 0 to High(specs) do
  begin
    if not ElMediaDisplayAtWanted(specs[i].Geo.DisplayAt) then
      Continue;
    v := nil;
    case specs[i].TypeHeader of
      SM_COMP_IMAGE:
        begin
          if not ElMediaImagePath(FCollection, specs[i].RegistryId, path) then
          begin
            LogNav(Format('Q4 slot %d comp#%d image rid=%d: file not found',
              [FCurrentSlot, i + 1, specs[i].RegistryId]));
            Continue;
          end;
          host := TPanel.Create(Self);
          host.Parent := ScrollBox1;
          host.BevelOuter := bvNone;
          host.Color := clWhite;
          host.Caption := '';
          img := TImage.Create(host);
          img.Parent := host;
          img.Align := alClient;
          img.Stretch := True;
          { 原版 image 组件按组件宽度等比缩放（320x200 的图在 2062x9434 的矩形里
            显示成 247x154，不是拉满）。 } 
          img.Proportional := True;
          img.Center := False;
          try
            img.Picture.LoadFromFile(path);
          except
            on E: Exception do
            begin
              LogNav(Format('Q4 slot %d comp#%d image load %s failed: %s',
                [FCurrentSlot, i + 1, path, E.Message]));
              host.Free;
              Continue;
            end;
          end;
          host.Hint := Format('Image component #%d - %s',
            [i + 1, ExtractFileName(path)]);
          v := TElMediaVisual.Create;
          v.Control := host;
          v.Geo := specs[i].Geo;
          LogNav(Format('Q4 slot %d comp#%d image ok: %s (%dx%d)',
            [FCurrentSlot, i + 1, path, img.Picture.Width,
             img.Picture.Height]));
        end;
      SM_COMP_SHAPE:
        begin
          host := TPanel.Create(Self);
          host.Parent := ScrollBox1;
          host.BevelOuter := bvNone;
          host.BorderStyle := bsSingle;
          host.Color := clWhite;
          host.Caption := '';
          v := TElMediaVisual.Create;
          v.Control := host;
          v.Geo := specs[i].Geo;
          LogNav(Format('Q4 slot %d comp#%d shape (geometry only)',
            [FCurrentSlot, i + 1]));
        end;
      SM_COMP_HTML, SM_COMP_TEXT, SM_COMP_RTF:
        ; { 正文由 FHtml 显示；多个 HTML 组件的完整排版留到下一轮 }
    else
      LogNav(Format('Q4 slot %d comp#%d type %s not rendered',
        [FCurrentSlot, i + 1, ElMediaComponentKind(specs[i].TypeHeader)]));
    end;
    if v <> nil then
    begin
      v.Control.Visible := True;
      FVisuals.Add(v);
      Inc(Result);
    end;
  end;
  LayoutComponentVisuals;
  if Result > 0 then
    LogNav(Format('Q4 slot %d: %d component visual(s)',
      [FCurrentSlot, Result]));
end;

{ ------------------------------------------------------------------ Q5 窗口 }
procedure TElWind.ClampToWorkArea;
var
  waL, waT, waW, waH: Integer;
begin
  waL := Screen.WorkAreaLeft;
  waT := Screen.WorkAreaTop;
  waW := Screen.WorkAreaWidth;
  waH := Screen.WorkAreaHeight;
  if (waW <= 0) or (waH <= 0) then
    Exit;
  if Height > waH - 8 then
    Height := waH - 8;
  if Width > waW - 8 then
    Width := waW - 8;
  if Left < waL then
    Left := waL;
  if Top < waT then
    Top := waT;
  if Left + Width > waL + waW then
    Left := waL + waW - Width;
  if Top + Height > waT + waH then
    Top := waT + waH - Height;
end;

{ 底部固定 64px 给 Learn / Add new，正文 ScrollBox 自适应剩余高度。
  只做运行时布局，.lfm 不动。 }
procedure TElWind.LayoutBottomBar;
const
  BOTTOM_H = 64;
var
  bodyH, btnTop: Integer;
begin
  if ScrollBox1 = nil then
    Exit;
  bodyH := ClientHeight - ScrollBox1.Top - BOTTOM_H;
  if bodyH < 80 then
    bodyH := 80;
  ScrollBox1.Align := alNone;
  ScrollBox1.Anchors := [akLeft, akTop, akRight, akBottom];
  ScrollBox1.SetBounds(0, ScrollBox1.Top, ClientWidth, bodyH);
  btnTop := ClientHeight - 58;
  if Learn <> nil then
  begin
    Learn.Visible := True;
    Learn.SetBounds(8, btnTop, 220, 52);
  end;
  if AddNew <> nil then
  begin
    AddNew.Visible := True;
    AddNew.SetBounds(236, btnTop, 165, 52);
  end;
  if CancelShowAnswer <> nil then
    CancelShowAnswer.Visible := False;
  LayoutComponentVisuals;
end;

{ 元素是否已经有一个 registryId > 0 的 HTML 组件（= 有正文载体）。
  Q7 补完组件后正文还是空串，这时不该再显示「no text body」占位。 }
function TElWind.ElementHasHtmlComponent(ASlot: Integer): Boolean;
var
  specs: TSMCompSpecs;
  cpos, i: Integer;
begin
  Result := False;
  if (FCollection = nil) or (ASlot < 1) then
    Exit;
  if not ElWindReadComponents(FCollection, ASlot, specs, cpos) then
    Exit;
  for i := 0 to High(specs) do
    if (specs[i].TypeHeader = SM_COMP_HTML) and (specs[i].RegistryId > 0) then
      Exit(True);
end;

{ ------------------------------------------------------------------ Q6 关闭 }
function TElWind.GetCollectionOpen: Boolean;
begin
  Result := FCollection <> nil;
end;

procedure TElWind.NotifyCollectionClosed;
begin
  { 主窗口的 FMenuRoot / SyncMenuState 只有它自己知道。uSMMain 有
    CloseCollectionRoot（CollectionOpened 的对称方法），这里只是通知它
    「集合没了」；它顺便 Hide 窗口，所以调用方要恢复 Caption。 }
  if SMMain = nil then
    Exit;
  if SMMain.OpenCollectionRoot = '' then
    Exit;
  SMMain.CloseCollectionRoot;
end;

procedure TElWind.CloseCollection;
var
  freed: Boolean;
begin
  if FClosingCollection then
    Exit;
  FClosingCollection := True;
  try
    ClearComponentVisuals;
    freed := FCollection <> nil;
    if FCollection <> nil then
    begin
      FreeAndNil(FCollection);
      LogNav('CloseCollection: TSMCollection freed');
    end;
    FContents := nil;
    FElems := nil;
    FOrder := nil;
    FCurrentSlot := 0;
    FRoot := '';
    FCollName := '';
    FCurrentBody := '';
    FEnsureTriedSlot := 0;
    if FMediaProvider <> nil then
      FMediaProvider.Collection := nil;
    if FHtml <> nil then
      FHtml.SetHtmlFromStr('<html><body><p style="color:#808080">' +
        'SuperMemo 19 rebuild - no collection loaded.</p></body></html>');
    UpdateCaption;
    Caption := 'Element Window';
    NotifyCollectionClosed;
    Caption := 'Element Window';
    LogNav(Format('CloseCollection: done (had collection=%s, slot=%d)',
      [BoolToStr(freed, True), FCurrentSlot]));
  finally
    FClosingCollection := False;
  end;
end;

{ ------------------------------------------------------------------ Q7 正文 }
{ 补一个空 HTML 组件组。三个文件一次 CommitFiles 落盘：
    info\ElementInfo.dat   元素记录 +6 = 新组偏移
    info\compon.dat        末尾追加一个 HTML 组件组
    registry\Text.*         一个新的空文本成员（组件 registryId 指向它） }
function TElWind.EnsureBodyComponent(AColl: TSMCollection; Slot: Integer;
  out Message: string): Boolean;

  function LoadBytes(const APath: string; out Data: TBytes): Boolean;
  var
    fs: TFileStream;
  begin
    Result := False;
    SetLength(Data, 0);
    if not FileExists(APath) then
      Exit;
    try
      fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
      try
        SetLength(Data, fs.Size);
        if fs.Size > 0 then
          fs.ReadBuffer(Data[0], fs.Size);
      finally
        fs.Free;
      end;
      Result := True;
    except
      SetLength(Data, 0);
      Result := False;
    end;
  end;

var
  root, infoPath, componPath, htmPath, rtxPath, memPath, lstPath,
  ptrPath: string;
  info, compon, block, rec, tb, rtx, mem, lst, ptr: TBytes;
  headers: array of Word;
  geos: array of TSMComponentGeometry;
  rids: array of LongInt;
  reserved: TBytes;
  writes: TSMFileWrites;
  pos, rid, slotOfs, recCount: Integer;
  err: string;

  procedure AddWrite(const APath: string; const AData: TBytes);
  var
    k: Integer;
  begin
    k := Length(writes);
    SetLength(writes, k + 1);
    writes[k].Path := APath;
    writes[k].Data := AData;
  end;

begin
  Result := False;
  Message := '';
  if AColl = nil then
  begin
    Message := 'no collection';
    Exit;
  end;
  if Slot < 1 then
  begin
    Message := Format('invalid slot %d', [Slot]);
    Exit;
  end;
  root := IncludeTrailingPathDelimiter(AColl.Root);
  infoPath := root + 'info' + PathDelim + 'ElementInfo.dat';
  componPath := root + 'info' + PathDelim + 'compon.dat';
  htmPath := root + 'elements' + PathDelim + IntToStr(Slot) + '.HTM';
  rtxPath := root + 'registry' + PathDelim + 'Text.rtx';
  memPath := root + 'registry' + PathDelim + 'Text.mem';
  lstPath := root + 'registry' + PathDelim + 'Text.lst';
  ptrPath := root + 'registry' + PathDelim + 'Text.ptr';

  if not LoadBytes(infoPath, info) then
  begin
    Message := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  if (Length(info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    Message := 'ElementInfo.dat is not a whole number of 118-byte records';
    Exit;
  end;
  recCount := Length(info) div SM_ELEMENT_SIZE;
  if Slot > recCount then
  begin
    Message := Format('slot %d is beyond ElementInfo.dat (%d records)',
      [Slot, recCount]);
    Exit;
  end;
  slotOfs := (Slot - 1) * SM_ELEMENT_SIZE;
  SetLength(rec, SM_ELEMENT_SIZE);
  Move(info[slotOfs], rec[0], SM_ELEMENT_SIZE);
  if PInteger(@rec[EI_TITLE_ID])^ = SM_FREE_TITLE_ID then
  begin
    Message := Format('slot %d is an empty slot', [Slot]);
    Exit;
  end;
  pos := PInteger(@rec[EI_COMPON_POS])^;
  if pos >= 0 then
  begin
    Message := Format('slot %d already has a component group at %d',
      [Slot, pos]);
    Result := True;
    Exit;
  end;

  if not LoadBytes(componPath, compon) then
    SetLength(compon, 0);
  if not LoadBytes(rtxPath, rtx) then
    SetLength(rtx, 0);
  if not LoadBytes(memPath, mem) then
    SetLength(mem, 0);
  if not LoadBytes(lstPath, lst) then
    SetLength(lst, 0);
  if not LoadBytes(ptrPath, ptr) then
    SetLength(ptr, 0);

  { 空正文 = 空 Text 注册表成员 }
  SetLength(tb, 0);
  try
    rid := smtextreg.AddTextLinked(rtx, mem, lst, ptr, tb, Slot);
  except
    on E: Exception do
    begin
      Message := 'text registry write failed: ' + E.Message;
      Exit;
    end;
  end;

  SetLength(headers, 1);
  SetLength(geos, 1);
  SetLength(rids, 1);
  headers[0] := smcomponwr.SM_HTML_HEADER;
  geos[0] := smcomponwr.GEO_SINGLE;
  rids[0] := rid;
  reserved := smcomponwr.StandardReserved;
  try
    block := smcomponwr.BuildBlockEx(Slot, headers, geos, rids, reserved);
    pos := smcomponwr.AppendBlock(compon, block);
  except
    on E: Exception do
    begin
      Message := 'component block write failed: ' + E.Message;
      Exit;
    end;
  end;

  PInteger(@info[slotOfs + EI_COMPON_POS])^ := pos;
  SetLength(writes, 0);
  AddWrite(infoPath, info);
  AddWrite(componPath, compon);
  { 原版读正文优先用 elements\<slot>.HTM；空正文也要把这份显示缓存同步成
    空文件，否则旧文件里的残留文字会被原版显示出来。 }
  AddWrite(htmPath, tb);
  AddWrite(rtxPath, rtx);
  AddWrite(memPath, mem);
  AddWrite(lstPath, lst);
  AddWrite(ptrPath, ptr);
  if not smextract.CommitFiles(writes, err) then
  begin
    Message := 'commit failed: ' + err;
    Exit;
  end;
  Message := Format('added HTML component group at %d, text member %d',
    [pos, rid]);
  LogNav(Format('Q7 EnsureBodyComponent slot=%d: %s', [Slot, Message]));
  Result := True;
end;

{ ================= R8：links 组（正文里的 <A href>，不依赖链接注册表） =========
  背景：SuperMemo 的「元素链接表」（元素↔元素）落到哪个文件还没实测过，
  所以这一组只做真正能验证的那几个：
    * List links        扫描当前元素正文里的 <A href="...">，列出来
    * Open hyperlinks   打开正文里所有链接（--auto-noshell=1 时只写日志）
    * Hyperlink         打开正文里第一个链接
    * Delete hyperlink  去掉正文里的 <A ...>/</A> 包裹（保留文字）
    * Web address       往正文末尾插入一个 <A href="URL">URL</A>
    * External link     往正文末尾插入一个指向本地文件的 <A href="file://...">
  链接注册表类（Link element / Create link / Unlink element / Link member …）
  保持 DispatchAction。 }

const
  EL_LINK_MAX_FIELD = 8192;

{ 从一个 <a ...> 标签里取 href 的值（支持双引号/单引号/裸值）。 }
function ElHrefOfTag(const ATag: string; out AHref: string): Boolean;
var
  low: string;
  p, q, n: Integer;
  quote: Char;
begin
  AHref := '';
  Result := False;
  low := LowerCase(ATag);
  p := Pos('href', low);
  if p = 0 then
    Exit;
  n := Length(low);
  q := p + 4;
  while (q <= n) and (low[q] <> '=') do
    Inc(q);
  if q >= n then
    Exit;
  Inc(q);
  while (q <= n) and ((low[q] = ' ') or (low[q] = #9)) do
    Inc(q);
  if q > n then
    Exit;
  if (low[q] = '"') or (low[q] = #39) then
  begin
    quote := low[q];
    Inc(q);
    p := q;
    while (q <= n) and (low[q] <> quote) do
      Inc(q);
    if q > n then
      Exit;
    AHref := Copy(ATag, p, q - p);
  end
  else
  begin
    p := q;
    while (q <= n) and (low[q] > ' ') and (low[q] <> '>') do
      Inc(q);
    AHref := Copy(ATag, p, q - p);
  end;
  Result := AHref <> '';
end;

{ 顺序扫描正文里的 <a ...>…</a>，把 href 和链接文字分别放进两个列表。
  返回找到的链接数。 }
function ElScanHrefs(const AHtml: string; AHrefs, ATexts: TStringList): Integer;
var
  i, j, tagEnd, closePos: Integer;
  tag, href, txt: string;
begin
  Result := 0;
  i := 1;
  while i <= Length(AHtml) do
  begin
    if AHtml[i] <> '<' then
    begin
      Inc(i);
      Continue;
    end;
    tagEnd := 0;
    for j := i + 1 to Length(AHtml) do
      if AHtml[j] = '>' then
      begin
        tagEnd := j;
        Break;
      end;
    if tagEnd = 0 then
      Break;
    tag := Copy(AHtml, i, tagEnd - i + 1);
    if (Length(tag) >= 3) and (LowerCase(Copy(tag, 1, 2)) = '<a')
      and (tag[3] in [' ', #9, '>']) then
    begin
      if ElHrefOfTag(tag, href) then
      begin
        closePos := Pos('</a>', LowerCase(Copy(AHtml, tagEnd + 1, MaxInt)));
        if closePos > 0 then
          txt := Copy(AHtml, tagEnd + 1, closePos - 1)
        else
          txt := '';
        AHrefs.Add(href);
        ATexts.Add(txt);
        Inc(Result);
      end;
    end;
    i := tagEnd + 1;
  end;
end;

function ElOpenUrl(const AUrl: string; out AMsg: string): Boolean;
begin
  Result := False;
  AMsg := '';
  if Trim(AUrl) = '' then
  begin
    AMsg := '空 URL';
    Exit;
  end;
  if ImgOpt('auto-noshell', '0') = '1' then
  begin
    AMsg := '（--auto-noshell=1）本该打开：' + AUrl;
    Exit(True);
  end;
  try
    Result := LCLIntf.OpenURL(AUrl);
    if Result then
      AMsg := '已打开：' + AUrl
    else
      AMsg := 'OpenURL 返回 False：' + AUrl;
  except
    on E: Exception do
      AMsg := '打开失败：' + E.ClassName + ': ' + E.Message;
  end;
end;

function ElBodyOf(AColl: TSMCollection; Slot: Integer): string;
begin
  Result := '';
  if AColl = nil then
    Exit;
  Result := AColl.ElementBodyBySlot(Slot);
end;

{ 只读文本窗口（和 smelwindedit 的 EdShowTextWindow 同一个做法）。 }
function ElShowTextWindow(const ACaption, AText: string): Boolean;
var
  f: TForm;
  memo: TMemo;
  btn: TButton;
begin
  Result := False;
  if ImgSilent then
  begin
    ImgLog(Format('  静默模式：不弹窗口 %s（%d 字节）', [ACaption, Length(AText)]));
    Exit(True);
  end;
  f := TForm.CreateNew(Application);
  try
    f.Caption := ACaption;
    f.Width := 820;
    f.Height := 560;
    f.Position := poMainFormCenter;
    memo := TMemo.Create(f);
    memo.Parent := f;
    memo.Align := alClient;
    memo.ScrollBars := ssBoth;
    memo.WordWrap := False;
    memo.ReadOnly := True;
    memo.Font.Name := 'Consolas';
    memo.Font.Size := 10;
    memo.Lines.Text := AText;
    btn := TButton.Create(f);
    btn.Parent := f;
    btn.Align := alBottom;
    btn.Caption := 'Close';
    btn.ModalResult := mrOk;
    f.ShowModal;
    Result := True;
  finally
    f.Free;
  end;
end;

function ElLinksList(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  html: string;
  hrefs, texts: TStringList;
  n, i: Integer;
  buf: string;
begin
  Result := False;
  html := ElBodyOf(AColl, Slot);
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  hrefs := TStringList.Create;
  texts := TStringList.Create;
  try
    n := ElScanHrefs(html, hrefs, texts);
    if n = 0 then
    begin
      ImgLog(Format('[%s] slot=%d result=False msg=正文里没有 <A href>', [ACmd, Slot]));
      if not ImgSilent then
        MessageDlg('List links', '正文里没有 <A href="..."> 链接。', mtInformation, [mbOK], 0);
      Exit;
    end;
    buf := Format('元素 %d 正文里的 %d 个链接：', [Slot, n]) + LineEnding + LineEnding;
    for i := 0 to n - 1 do
      buf := buf + Format('%2d. %s' + LineEnding + '    %s' + LineEnding,
        [i + 1, hrefs[i], texts[i]]);
    ElShowTextWindow(Format('Links of element %d (%d)', [Slot, n]), buf);
    ImgLog(Format('[%s] slot=%d result=True msg=列出 %d 个链接：%s',
      [ACmd, Slot, n, StringReplace(hrefs.Text, LineEnding, ' ', [rfReplaceAll])]));
    Result := True;
  finally
    hrefs.Free;
    texts.Free;
  end;
end;

function ElLinksOpenAll(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  html: string;
  hrefs, texts: TStringList;
  n, i, okCount: Integer;
  amsg, all: string;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  html := ElBodyOf(AColl, Slot);
  hrefs := TStringList.Create;
  texts := TStringList.Create;
  try
    n := ElScanHrefs(html, hrefs, texts);
    if n = 0 then
    begin
      ImgLog(Format('[%s] slot=%d result=False msg=正文里没有 <A href>', [ACmd, Slot]));
      Exit;
    end;
    okCount := 0;
    all := '';
    for i := 0 to n - 1 do
    begin
      if ElOpenUrl(hrefs[i], amsg) then
        Inc(okCount);
      if all <> '' then
        all := all + '; ';
      all := all + amsg;
    end;
    ImgLog(Format('[%s] slot=%d result=%s msg=%d/%d：%s',
      [ACmd, Slot, BoolToStr(okCount > 0, True), okCount, n, all]));
    Result := okCount > 0;
  finally
    hrefs.Free;
    texts.Free;
  end;
end;

function ElLinksOpenFirst(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  hrefs, texts: TStringList;
  n: Integer;
  amsg: string;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  hrefs := TStringList.Create;
  texts := TStringList.Create;
  try
    n := ElScanHrefs(ElBodyOf(AColl, Slot), hrefs, texts);
    if n = 0 then
    begin
      ImgLog(Format('[%s] slot=%d result=False msg=正文里没有 <A href>', [ACmd, Slot]));
      Exit;
    end;
    Result := ElOpenUrl(hrefs[0], amsg);
    ImgLog(Format('[%s] slot=%d result=%s msg=%s',
      [ACmd, Slot, BoolToStr(Result, True), amsg]));
  finally
    hrefs.Free;
    texts.Free;
  end;
end;

{ 去掉正文里所有 <A ...> / </A> 标签，保留链接文字。返回删掉的标签数。 }
function ElStripAnchors(const AHtml: string; out ACount: Integer): string;
var
  i, j, tagEnd: Integer;
  tag, low: string;
begin
  Result := '';
  ACount := 0;
  i := 1;
  while i <= Length(AHtml) do
  begin
    if AHtml[i] <> '<' then
    begin
      Result := Result + AHtml[i];
      Inc(i);
      Continue;
    end;
    tagEnd := 0;
    for j := i + 1 to Length(AHtml) do
      if AHtml[j] = '>' then
      begin
        tagEnd := j;
        Break;
      end;
    if tagEnd = 0 then
    begin
      Result := Result + Copy(AHtml, i, MaxInt);
      Break;
    end;
    tag := Copy(AHtml, i, tagEnd - i + 1);
    low := LowerCase(tag);
    if (low = '</a>') or ((Length(low) >= 3) and (Copy(low, 1, 2) = '<a')
      and (low[3] in [' ', #9, '>'])) then
      Inc(ACount)
    else
      Result := Result + tag;
    i := tagEnd + 1;
  end;
end;

function ElLinksDeleteHyperlink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  html, newHtml, msg: string;
  removed, before: Integer;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  html := ElBodyOf(AColl, Slot);
  before := Length(html);
  newHtml := ElStripAnchors(html, removed);
  if removed = 0 then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=正文里没有 <A> 标签', [ACmd, Slot]));
    Exit;
  end;
  if not FmtWriteBody(AForm, AColl, Slot, newHtml, msg) then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=%s', [ACmd, Slot, msg]));
    Exit;
  end;
  ImgLog(Format('[%s] slot=%d result=True msg=去掉 %d 个 <A> 标签，正文 %d -> %d 字节',
    [ACmd, Slot, removed, before, Length(newHtml)]));
  Result := True;
end;

function ElLinksInsertMarkup(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AMarkup, ACmd, AFallback: string): Boolean;
var
  html, newHtml, msg: string;
begin
  Result := False;
  html := ElBodyOf(AColl, Slot);
  if Trim(html) = '' then
    html := '<P></P>';
  newHtml := html;
  if Pos('</P>', LowerCase(newHtml)) = 0 then
    newHtml := '<P>' + newHtml + '</P>';
  newHtml := newHtml + LineEnding + '<P>' + AMarkup + '</P>';
  if not FmtWriteBody(AForm, AColl, Slot, newHtml, msg) then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=%s', [ACmd, Slot, msg]));
    Exit;
  end;
  ImgLog(Format('[%s] slot=%d result=True msg=正文末尾插入 %s，正文 %d -> %d 字节',
    [ACmd, Slot, AFallback, Length(html), Length(newHtml)]));
  Result := True;
end;

function ElLinksInsertUrl(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  u: string;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  u := ImgOpt('auto-url', '');
  if (u = '') and (not ImgSilent) then
  begin
    u := 'http://';
    if not InputQuery('Web address', 'Insert a WWW URL into the HTML text:', u) then
    begin
      ImgLog(Format('[%s] slot=%d result=False msg=用户取消', [ACmd, Slot]));
      Exit;
    end;
  end;
  u := Trim(u);
  if u = '' then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有给 URL（--auto-url=）', [ACmd, Slot]));
    Exit;
  end;
  Result := ElLinksInsertMarkup(AForm, AColl, Slot,
    '<A href="' + StringReplace(u, '"', '%22', [rfReplaceAll]) + '">' + u + '</A>',
    ACmd, 'URL 链接 ' + u);
end;

function ElLinksInsertFile(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  path, url: string;
  dlg: TOpenDialog;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  path := ImgOpt('auto-file', '');
  if path = '' then
  begin
    if ImgSilent then
    begin
      ImgLog(Format('[%s] slot=%d result=False msg=静默模式需要 --auto-file=', [ACmd, Slot]));
      Exit;
    end;
    dlg := TOpenDialog.Create(nil);
    try
      dlg.Title := 'External link: choose a file';
      if not dlg.Execute then
      begin
        ImgLog(Format('[%s] slot=%d result=False msg=用户取消', [ACmd, Slot]));
        Exit;
      end;
      path := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  if not FileExists(path) then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=文件不存在：%s', [ACmd, Slot, path]));
    Exit;
  end;
  url := 'file:///' + StringReplace(path, '\', '/', [rfReplaceAll]);
  Result := ElLinksInsertMarkup(AForm, AColl, Slot,
    '<A href="' + url + '">' + ExtractFileName(path) + '</A>',
    ACmd, '外部文件链接 ' + ExtractFileName(path));
end;

{ MIInsertCitationClick：把引用拼成 citation 文本插到正文末尾。
  citation 文本用 smrefs.RefCitationText（Author (Date). Title. Source…），
  写正文走 smelwindfmt.FmtWriteBody（Text 注册表 + 组件正文两阶段落盘）。 }
function ElInsertCitation(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  cit, msg, html, newHtml: string;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=没有打开集合', [ACmd, Slot]));
    Exit;
  end;
  if not RefCitationText(AColl, Slot, cit, msg) then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=%s', [ACmd, Slot, msg]));
    if not ImgSilent then
      MessageDlg('Insert citation', msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  html := ElBodyOf(AColl, Slot);
  newHtml := html + LineEnding + '<P>' + cit + '</P>';
  if not FmtWriteBody(AForm, AColl, Slot, newHtml, msg) then
  begin
    ImgLog(Format('[%s] slot=%d result=False msg=%s', [ACmd, Slot, msg]));
    Exit;
  end;
  ImgLog(Format('[%s] slot=%d result=True msg=插入引用文本：%s',
    [ACmd, Slot, Copy(cit, 1, 160)]));
  Result := True;
end;

initialization
  if GetClass('TElWind') = nil then
    RegisterClass(TElWind);

end.

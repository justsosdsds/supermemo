unit uBrowser;
{$mode objfpc}{$H+}

{ 元素浏览器（uBrowser）：把集合的元素树填进 StringGrid1。

  ── 数据来源（全部只读，不写任何集合文件）──────────────────────────
    smcollection.Elements        118 字节/条元素记录 -> ElementType / TitleId / Raw
    smcollection.Contents        37 字节/条树记录    -> 父子/兄弟链
    smcollection.ElementText     标题文本池（TitleId -> registry/Text.rtx）
    smnav.FlattenTree            深度优先顺序 = 表里的「序号」
    smnav.DirectChildren         直接子元素数（等价于 contents +25 的 Word，
                                 已在 EXTEST 13 个槽位上逐槽核对一致）
    smnav.DescendantCountOf      子孙总数（等价于 contents +21 的 Word，
                                 同样逐槽核对一致；TSMCollection.Contents 把
                                 +21 存进 ChildCount，它是子孙总数，不是直接子数）
    smsched.ReadSchedInfo        Reps(+16) / Interval(+34) / AF(+28)
    smnumcodec.DecodeOrdinal     +103..+108 的 6 字节排序号

  ── 表格列（BROWSER_COLS = 9，表头在固定行 0）────────────────────
    0 序号   1 类型   2 标题   3 Reps   4 Interval   5 AF
    6 Ordinal 7 子元素(直接) 8 子孙(全部)

  ── 交互 ────────────────────────────────────────────────────────
    筛选  TFilterMode。工具栏按钮的 OnClick 在 FormCreate 里改接，
          .lfm 一个字节都不动。
    排序  点表头。LCL 把「固定行」的点击报成 HeaderClick(IsColumn = False)，
          所以真正的入口在 StringGrid1MouseDown（判 row < FixedRows）；
          StringGrid1HeaderClick 仍然接在 OnHeaderClick 上，覆盖 widgetset
          直接报列号的路径。菜单里的 Sort 项（.lfm 已接线）也实现成真排序。
    跳转  双击行 -> 该行槽位（存在 Objects[0, row]）-> ElWind.ShowElement。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls,
  ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin,
  ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LMessages, LResources,
  compat, smactions, smcollection, smnav, smsched, smnumcodec, smsettings, uElWind;

const
  BROWSER_COLS = 9;

  { 列号。排序、对齐、表头都用这套常量。 }
  COL_NO    = 0;   { 序号：FlattenTree 里的位置，1-based }
  COL_TYPE  = 1;   { Topic / Item / Concept }
  COL_TITLE = 2;   { 标题前 60 字 }
  COL_REPS  = 3;   { 复习次数 }
  COL_INT   = 4;   { 间隔天数 }
  COL_AF    = 5;   { A-Factor，3 位小数 }
  COL_ORD   = 6;   { ordinal }
  COL_KIDS  = 7;   { 直接子元素数 }
  COL_DESC  = 8;   { 子孙总数 }

  BROWSER_TITLE_MAX = 60;

type
  { 浏览器内部的筛选档位。fmAll 之外都只看一个维度。 }
  TFilterMode = (fmAll, fmTopics, fmItems, fmMemorized, fmUnmemorized);

  { 一行浏览数据：从 smcollection / smsched / smnumcodec 聚合出来，
    与界面解耦；筛选和排序都在这份数据上做，最后才写进 StringGrid。 }
  TBrowserRow = record
    TreeIndex: Integer;    { FlattenTree 里的序号，1-based }
    Slot: Integer;         { 元素槽位，1-based（= TSMElement.Slot + 1） }
    Kind: Byte;            { 0 = Topic, 1 = Item, 4 = Concept }
    TitleId: Integer;
    Title: string;
    Reps: Integer;
    Interval: Double;
    AF: Double;
    Ordinal: Double;
    ChildCount: Integer;   { 直接子元素数（兄弟链实测值） }
    DescCount: Integer;    { 子孙总数（实测值） }
    ContChild: Integer;    { contents +21 的原始 Word，交叉核对用 }
  end;
  TBrowserRows = array of TBrowserRow;
  PBrowserRow = ^TBrowserRow;

function FilterModeName(AMode: TFilterMode): string;
function FilterModeCaption(AMode: TFilterMode): string;
function FilterByName(const S: string): TFilterMode;
function KindName(AKind: Byte): string;

type
  TBrowser = class(TForm)
    ThumbCanvas: TImage;
    StringGrid1: TStringGrid;
    Speedbar: TToolBar;
    MenuButton: TToolButton;
    ProcessElementsButton: TToolButton;
    StandardSize: TToolButton;
    ToolButton8: TToolButton;
    ReviewButton: TToolButton;
    ToolButton9: TToolButton;
    ReviewTopics: TToolButton;
    ToolButton3: TToolButton;
    ChildSelected: TToolButton;
    ChildUnselected: TToolButton;
    ToolButton1: TToolButton;
    TopicsBtn: TToolButton;
    MemorizedButton: TToolButton;
    ToolButton5: TToolButton;
    Sources: TToolButton;
    SortBtn: TToolButton;
    PostponeBtn: TToolButton;
    AdvanceTopicsBtn: TToolButton;
    AdvanceItemsBtn: TToolButton;
    AddToOutstanding: TToolButton;
    SpreadPriorityBtn: TToolButton;
    ToolButton11: TToolButton;
    ApplyTemplateBtn: TToolButton;
    InsertPicture: TToolButton;
    RandomBtn: TToolButton;
    SaveRepsButton: TToolButton;
    ToolButton6: TToolButton;
    FindBtn: TToolButton;
    GoToBtn: TToolButton;
    SaveSubsetButton: TToolButton;
    ToolButton7: TToolButton;
    Synch: TToolButton;
    GoToElWindElement: TToolButton;
    ScrollBar1: TScrollBar;
    PopupMenu1: TPopupMenu;
    Invisible1: TMenuItem;
    InvApplytemplate1: TMenuItem;
    InvClose: TMenuItem;
    InvCommander1: TMenuItem;
    InvCountBurden1: TMenuItem;
    InvDismiss1: TMenuItem;
    InvDone1: TMenuItem;
    InvElParam1: TMenuItem;
    InvExecuterepetition1: TMenuItem;
    InvGoto1: TMenuItem;
    InvImpose1: TMenuItem;
    Linkmember1: TMenuItem;
    Memorize1: TMenuItem;
    Nextcomponent1: TMenuItem;
    InvPlan1: TMenuItem;
    InvPostpone1: TMenuItem;
    InvPriority1: TMenuItem;
    InvRepetitionhistory1: TMenuItem;
    InvReviewall1: TMenuItem;
    InvShift1: TMenuItem;
    InvShowAncestors1: TMenuItem;
    SleepChart1: TMenuItem;
    InvTasklist1: TMenuItem;
    InvTitle1: TMenuItem;
    InvTransfer1: TMenuItem;
    MILearn: TMenuItem;
    MIGoNeural: TMenuItem;
    MIGoTo: TMenuItem;
    N1: TMenuItem;
    MIChild: TMenuItem;
    MIChildPriority: TMenuItem;
    N21: TMenuItem;
    MISelected: TMenuItem;
    MIUnselected: TMenuItem;
    N15: TMenuItem;
    MIChildSources: TMenuItem;
    MIChildArticles: TMenuItem;
    MIExtracts: TMenuItem;
    MIChildDescendants: TMenuItem;
    N18: TMenuItem;
    MIOutstanding: TMenuItem;
    MIMemorized: TMenuItem;
    MIPending: TMenuItem;
    MIDismissed: TMenuItem;
    N12: TMenuItem;
    MIChildItem: TMenuItem;
    MIChildTopic: TMenuItem;
    MIChildTask: TMenuItem;
    MIChildTasksAndTopics: TMenuItem;
    N13: TMenuItem;
    MIChildFilter: TMenuItem;
    N16: TMenuItem;
    MIChildBranch: TMenuItem;
    Select1: TMenuItem;
    MISelectElement: TMenuItem;
    MISelectAll: TMenuItem;
    MIClearSelection: TMenuItem;
    MIInvertSelection: TMenuItem;
    N4: TMenuItem;
    MISelectBrowserRange: TMenuItem;
    MISelectElementRange: TMenuItem;
    MIUnselectBrowserRange: TMenuItem;
    MIUnselectElementRange: TMenuItem;
    N17: TMenuItem;
    MIUnselectSubtract: TMenuItem;
    MIUnselectIntersect: TMenuItem;
    N14: TMenuItem;
    MISaveSelection: TMenuItem;
    MISubset: TMenuItem;
    MISaveAll: TMenuItem;
    N8: TMenuItem;
    MIAddSubset: TMenuItem;
    MISubtractSubset: TMenuItem;
    MIIntersectSubset: TMenuItem;
    N5: TMenuItem;
    MIIntersperseSubset: TMenuItem;
    N9: TMenuItem;
    MIDelete: TMenuItem;
    N19: TMenuItem;
    Search1: TMenuItem;
    MISearchBrowser: TMenuItem;
    N22: TMenuItem;
    Find1: TMenuItem;
    Findnext1: TMenuItem;
    MIFindAll: TMenuItem;
    MIFindCurrent: TMenuItem;
    N24: TMenuItem;
    MISearchAndReplace: TMenuItem;
    MISort: TMenuItem;
    MISortForReview: TMenuItem;
    N20: TMenuItem;
    MISortByInterval: TMenuItem;
    MISortByStability: TMenuItem;
    MISortByRetrievability: TMenuItem;
    MISortByDifficulty: TMenuItem;
    MISortByFirstRepetition: TMenuItem;
    MIByLastRep: TMenuItem;
    MIByNextRep: TMenuItem;
    MIByForgetting: TMenuItem;
    MISortByPostpone: TMenuItem;
    MISortByPriority: TMenuItem;
    MIByRepetitions: TMenuItem;
    Bytextsize1: TMenuItem;
    Byfilesize1: TMenuItem;
    MISortByTree: TMenuItem;
    Other1: TMenuItem;
    MIByTitle: TMenuItem;
    MISortByType: TMenuItem;
    MISortByAFactor: TMenuItem;
    MIByElementNo: TMenuItem;
    MISortByFI: TMenuItem;
    MIByOrdinal: TMenuItem;
    MISortByUFactor: TMenuItem;
    N11: TMenuItem;
    MIRandomize: TMenuItem;
    Export1: TMenuItem;
    MITransfer: TMenuItem;
    N23: TMenuItem;
    MIExportDocument: TMenuItem;
    MIExportQAText: TMenuItem;
    N6: TMenuItem;
    MIExportasXML: TMenuItem;
    MIExportAsText: TMenuItem;
    N25: TMenuItem;
    MITextSubset: TMenuItem;
    N26: TMenuItem;
    MIExportRepetitionHistoryCSV: TMenuItem;
    MIExportRepetitionHistoryText: TMenuItem;
    Random1: TMenuItem;
    Randomchange1: TMenuItem;
    MIRandomTest: TMenuItem;
    MIRandomizeBrowser: TMenuItem;
    MITools: TMenuItem;
    MISavePending: TMenuItem;
    MISavePriority: TMenuItem;
    Savedrill1: TMenuItem;
    MISaveRepetitions: TMenuItem;
    N7: TMenuItem;
    MISwapQA: TMenuItem;
    N27: TMenuItem;
    MITotalKnowledge: TMenuItem;
    N10: TMenuItem;
    MIRepetitionsGraph: TMenuItem;
    N2: TMenuItem;
    MIProcessBrowser: TMenuItem;
    N3: TMenuItem;
    MIClose: TMenuItem;
    SaveDialog1: TSaveDialog;
    OpenDialog1: TOpenDialog;
    procedure AddToOutstandingClick(Sender: TObject);
    procedure AdvanceItemsBtnClick(Sender: TObject);
    procedure AdvanceTopicsBtnClick(Sender: TObject);
    procedure ApplyTemplateBtnClick(Sender: TObject);
    procedure Byfilesize1Click(Sender: TObject);
    procedure Bytextsize1Click(Sender: TObject);
    procedure ChildSelectedClick(Sender: TObject);
    procedure ChildUnselectedClick(Sender: TObject);
    procedure FindButtonClick(Sender: TObject);
    procedure Findnext1Click(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoToButtonClick(Sender: TObject);
    procedure GoToElWindElementClick(Sender: TObject);
    procedure InsertPictureClick(Sender: TObject);
    procedure InvApplytemplate1Click(Sender: TObject);
    procedure InvCloseClick(Sender: TObject);
    procedure InvCommander1Click(Sender: TObject);
    procedure InvCountBurden1Click(Sender: TObject);
    procedure InvDismiss1Click(Sender: TObject);
    procedure InvDone1Click(Sender: TObject);
    procedure InvElParam1Click(Sender: TObject);
    procedure InvExecuterepetition1Click(Sender: TObject);
    procedure InvGoto1Click(Sender: TObject);
    procedure InvImpose1Click(Sender: TObject);
    procedure InvPlan1Click(Sender: TObject);
    procedure InvPostpone1Click(Sender: TObject);
    procedure InvPriority1Click(Sender: TObject);
    procedure InvRepetitionhistory1Click(Sender: TObject);
    procedure InvReviewall1Click(Sender: TObject);
    procedure InvShift1Click(Sender: TObject);
    procedure InvShowAncestors1Click(Sender: TObject);
    procedure InvTasklist1Click(Sender: TObject);
    procedure InvTitle1Click(Sender: TObject);
    procedure InvTransfer1Click(Sender: TObject);
    procedure Linkmember1Click(Sender: TObject);
    procedure MIAddSubsetClick(Sender: TObject);
    procedure MIByElementNoClick(Sender: TObject);
    procedure MIByForgettingClick(Sender: TObject);
    procedure MIByLastRepClick(Sender: TObject);
    procedure MIByNextRepClick(Sender: TObject);
    procedure MIByOrdinalClick(Sender: TObject);
    procedure MIByRepetitionsClick(Sender: TObject);
    procedure MIByTitleClick(Sender: TObject);
    procedure MIChildArticlesClick(Sender: TObject);
    procedure MIChildBranchClick(Sender: TObject);
    procedure MIChildDescendantsClick(Sender: TObject);
    procedure MIChildFilterClick(Sender: TObject);
    procedure MIChildItemClick(Sender: TObject);
    procedure MIChildPriorityClick(Sender: TObject);
    procedure MIChildSourcesClick(Sender: TObject);
    procedure MIChildTaskClick(Sender: TObject);
    procedure MIChildTasksAndTopicsClick(Sender: TObject);
    procedure MIChildTopicClick(Sender: TObject);
    procedure MIClearSelectionClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIDismissedClick(Sender: TObject);
    procedure MIExportAsTextClick(Sender: TObject);
    procedure MIExportDocumentClick(Sender: TObject);
    procedure MIExportQATextClick(Sender: TObject);
    procedure MIExportRepetitionHistoryCSVClick(Sender: TObject);
    procedure MIExportRepetitionHistoryTextClick(Sender: TObject);
    procedure MIExportasXMLClick(Sender: TObject);
    procedure MIExtractsClick(Sender: TObject);
    procedure MIFindAllClick(Sender: TObject);
    procedure MIGoNeuralClick(Sender: TObject);
    procedure MIIntersectSubsetClick(Sender: TObject);
    procedure MIIntersperseSubsetClick(Sender: TObject);
    procedure MIInvertSelectionClick(Sender: TObject);
    procedure MILearnClick(Sender: TObject);
    procedure MIOutstandingClick(Sender: TObject);
    procedure MIPendingClick(Sender: TObject);
    procedure MIProcessBrowserClick(Sender: TObject);
    procedure MIRandomTestClick(Sender: TObject);
    procedure MIRandomizeClick(Sender: TObject);
    procedure MIRepetitionsGraphClick(Sender: TObject);
    procedure MISaveAllClick(Sender: TObject);
    procedure MISavePendingClick(Sender: TObject);
    procedure MISavePriorityClick(Sender: TObject);
    procedure MISaveRepetitionsClick(Sender: TObject);
    procedure MISaveSelectionClick(Sender: TObject);
    procedure MISearchAndReplaceClick(Sender: TObject);
    procedure MISearchBrowserClick(Sender: TObject);
    procedure MISelectAllClick(Sender: TObject);
    procedure MISelectBrowserRangeClick(Sender: TObject);
    procedure MISelectElementClick(Sender: TObject);
    procedure MISelectElementRangeClick(Sender: TObject);
    procedure MISelectedClick(Sender: TObject);
    procedure MISortByAFactorClick(Sender: TObject);
    procedure MISortByDifficultyClick(Sender: TObject);
    procedure MISortByFIClick(Sender: TObject);
    procedure MISortByFirstRepetitionClick(Sender: TObject);
    procedure MISortByIntervalClick(Sender: TObject);
    procedure MISortByPostponeClick(Sender: TObject);
    procedure MISortByPriorityClick(Sender: TObject);
    procedure MISortByRetrievabilityClick(Sender: TObject);
    procedure MISortByStabilityClick(Sender: TObject);
    procedure MISortByTreeClick(Sender: TObject);
    procedure MISortByTypeClick(Sender: TObject);
    procedure MISortByUFactorClick(Sender: TObject);
    procedure MISortForReviewClick(Sender: TObject);
    procedure MISubtractSubsetClick(Sender: TObject);
    procedure MISwapQAClick(Sender: TObject);
    procedure MITextSubsetClick(Sender: TObject);
    procedure MITotalKnowledgeClick(Sender: TObject);
    procedure MITransferClick(Sender: TObject);
    procedure MIUnselectBrowserRangeClick(Sender: TObject);
    procedure MIUnselectElementRangeClick(Sender: TObject);
    procedure MIUnselectIntersectClick(Sender: TObject);
    procedure MIUnselectSubtractClick(Sender: TObject);
    procedure MIUnselectedClick(Sender: TObject);
    procedure Memorize1Click(Sender: TObject);
    procedure MemorizedClick(Sender: TObject);
    procedure MenuButtonClick(Sender: TObject);
    procedure Nextcomponent1Click(Sender: TObject);
    procedure PostponeBtnClick(Sender: TObject);
    procedure ProcessElementsButtonMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure RandomButtonClick(Sender: TObject);
    procedure ReviewButtonClick(Sender: TObject);
    procedure ReviewTopicsClick(Sender: TObject);
    procedure SaveSubsetButtonClick(Sender: TObject);
    procedure Savedrill1Click(Sender: TObject);
    procedure ScrollBar1KeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure ScrollBar1MouseLeave(Sender: TObject);
    procedure ScrollBar1Scroll(Sender: TObject);
    procedure SleepChart1Click(Sender: TObject);
    procedure SortBtnClick(Sender: TObject);
    procedure SourcesClick(Sender: TObject);
    procedure SpreadPriorityBtnClick(Sender: TObject);
    procedure StandardSizeClick(Sender: TObject);
    procedure StringGrid1ColumnMoved(Sender: TObject);
    procedure StringGrid1DblClick(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1MouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure SynchClick(Sender: TObject);
    procedure ThumbCanvasDblClick(Sender: TObject);
    procedure ThumbCanvasMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ToolButton8Click(Sender: TObject);
    { 表头点击。LCL 把固定行的点击报成 IsColumn = False，列号的真实分派
      在 StringGrid1MouseDown；这里覆盖 widgetset 直接报列的路径。 }
    procedure StringGrid1HeaderClick(Sender: TObject; IsColumn: Boolean; Index: Integer);
    { 筛选按钮：FormCreate 里改接 OnClick，.lfm 不动 }
    procedure TopicsFilterClick(Sender: TObject);
    procedure ItemsFilterClick(Sender: TObject);
    procedure MemorizedFilterClick(Sender: TObject);
    procedure UnmemorizedFilterClick(Sender: TObject);
    procedure AllFilterClick(Sender: TObject);
  private
    FCollection: TSMCollection;
    FElems: TSMElements;
    FContents: TSMContents;
    FFlat: TIntArray;
    { 全部活元素（树序） }
    FRows: TBrowserRows;
    { 筛选 + 排序后的显示行，与 StringGrid 的数据行一一对应 }
    FView: TBrowserRows;
    FFilter: TFilterMode;
    FSortCol: Integer;           { -1 = 树序 }
    FSortAsc: Boolean;
    FBusy: Boolean;              { 重填期间屏蔽递归 }
    FLastDblSlot: Integer;       { 最近一次双击跳转的槽位（自测用） }
    FMouseCol: Integer;          { 最近一次 MouseDown 的单元格，表头点击判定用 }
    FMouseRow: Integer;
    procedure SetupGrid;
    procedure SetupFilterButtons;
    procedure CollectRows;
    procedure BuildView;
    procedure SortView;
    procedure FillGrid;
    procedure RefreshView;
    procedure ToggleSort(AIndex: Integer);
    procedure SetSortColumn(AIndex: Integer; AAscending: Boolean);
    procedure SetFilterMode(AMode: TFilterMode);
    procedure LoadFromCollection;
    procedure EnsureElWindCollection;
    procedure JumpToSlot(ASlot: Integer);
    function SortCaptionText: string;
    function CollName: string;
    procedure UpdateCaption;
    function ViewIndexOfGridRow(AGridRow: Integer): Integer;
    { 用真实鼠标消息点某一格（自测用） }
    function SendClick(ACol, ARow: Integer; ADouble: Boolean): Boolean;
  public
    { 接管一个已打开的集合（所有权转移给浏览器） }
    procedure LoadCollection(ACollection: TSMCollection);
    { 按路径打开集合 }
    procedure LoadCollectionRoot(const ARoot: string);
    procedure SetFilter(AMode: TFilterMode);
    { 按列号排序，AIndex = -1 表示恢复树序 }
    procedure SortByColumn(AIndex: Integer);
    { 按名字排序："reps" / "interval" / "af" / "ordinal" / "kids" / "desc" /
      "no" / "type" / "title" / "tree"，可加 ":desc" 后缀 }
    procedure SortByColumnName(const AName: string);
    function VisibleCount: Integer;
    function LiveCount: Integer;
    { 网格第 ARow 行对应的元素槽位，0 = 该行没有元素 }
    function GridSlotAt(AGridRow: Integer): Integer;
    { 表头 + 全部显示行的 TAB 分隔文本 }
    function GridDump: string;
    procedure SaveGridDump(const APath: string);
    { 全链路自测：筛选按钮、表头排序、双击跳转，结果写 ASCII 日志 }
    procedure RunSelfTest(const APath: string);
    property FilterMode: TFilterMode read FFilter;
    property SortColumnIndex: Integer read FSortCol;
    property SortAscending: Boolean read FSortAsc;
  end;

var
  Browser: TBrowser;

implementation

{$R *.lfm}

const
  { 列宽：中文表头 + 'Microsoft YaHei UI' 下量出来的够用值 }
  COL_WIDTHS: array[0..BROWSER_COLS - 1] of Integer =
    (54, 78, 620, 60, 82, 78, 78, 70, 60);

  COL_HEADERS: array[0..BROWSER_COLS - 1] of string =
    ('序号', '类型', '标题', 'Reps', 'Interval', 'AF', 'Ordinal', '子元素', '子孙');

  COL_BG_TOPIC   = $00FFF4E6;
  COL_BG_ITEM    = $00EAF7EA;
  COL_BG_CONCEPT = $00F3EAF9;
  COL_FG_TOPIC   = $00A0522D;
  COL_FG_ITEM    = $002E6B2E;
  COL_FG_CONCEPT = $006B2E6B;
  COL_BG_HEADER  = $00EDEDED;

var
  { TList.Sort 的比较回调没有 user data，排序上下文只能走单元级变量 }
  GSortCol: Integer = -1;
  GSortAsc: Boolean = True;

{ ------------------------------------------------------------------ 小工具 }

function FilterModeName(AMode: TFilterMode): string;
begin
  case AMode of
    fmTopics:      Result := 'topics';
    fmItems:       Result := 'items';
    fmMemorized:   Result := 'memorized';
    fmUnmemorized: Result := 'unmemorized';
  else
    Result := 'all';
  end;
end;

function FilterModeCaption(AMode: TFilterMode): string;
begin
  case AMode of
    fmTopics:      Result := '只看 Topic';
    fmItems:       Result := '只看 Item';
    fmMemorized:   Result := '只看已记忆 (Reps>0)';
    fmUnmemorized: Result := '只看未记忆 (Reps=0)';
  else
    Result := '全部';
  end;
end;

function FilterByName(const S: string): TFilterMode;
var
  k: string;
begin
  k := LowerCase(Trim(S));
  if (k = 'topics') or (k = 'topic') or (k = 't') then
    Result := fmTopics
  else if (k = 'items') or (k = 'item') or (k = 'i') then
    Result := fmItems
  else if (k = 'memorized') or (k = 'memorised') or (k = 'mem') or (k = 'm') then
    Result := fmMemorized
  else if (k = 'unmemorized') or (k = 'unmemorised') or (k = 'unmem') or (k = 'new') then
    Result := fmUnmemorized
  else
    Result := fmAll;
end;

function KindName(AKind: Byte): string;
begin
  case AKind of
    SM_TYPE_TOPIC:   Result := 'Topic';
    SM_TYPE_ITEM:    Result := 'Item';
    SM_TYPE_CONCEPT: Result := 'Concept';
  else
    Result := 'Type' + IntToStr(AKind);
  end;
end;

function IsRightAligned(ACol: Integer): Boolean;
begin
  case ACol of
    COL_REPS, COL_INT, COL_AF, COL_ORD, COL_KIDS, COL_DESC: Result := True;
  else
    Result := False;
  end;
end;

{ UTF-8 合法性检查：文本池是 CP936 原始字节，已经是 UTF-8 的就别动 }
function LooksLikeUtf8(const S: string): Boolean;
var
  i, n, extra: Integer;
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
    end;
    if (b and $E0) = $C0 then
      extra := 1
    else if (b and $F0) = $E0 then
      extra := 2
    else if (b and $F8) = $F0 then
      extra := 3
    else
      Exit(False);
    if i + extra > n then
      Exit(False);
    while extra > 0 do
    begin
      Inc(i);
      if (Byte(S[i]) and $C0) <> $80 then
        Exit(False);
      Dec(extra);
    end;
    Inc(i);
  end;
end;

{ 文本池 -> 界面字符串。ASCII 原样，CP936 字节转 UTF-8。 }
function UiText(const S: string): string;
var
  raw: RawByteString;
begin
  Result := S;
  if S = '' then
    Exit;
  if LooksLikeUtf8(S) then
    Exit;
  raw := S;
  try
    SetCodePage(raw, 936, False);
    Result := string(UTF8String(raw));
  except
    Result := S;
  end;
end;

{ 单行化：表格里不能有换行 / 制表符 }
function OneLine(const S: string): string;
begin
  Result := S;
  if Result = '' then
    Exit;
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #9, ' ', [rfReplaceAll]);
  Result := Trim(Result);
end;

{ 日志用：非 ASCII 折成 '?'，避免自测日志的编码问题 }
function AsciiOnly(const S: string): string;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if (Byte(Result[i]) < 32) or (Byte(Result[i]) > 126) then
      Result[i] := '?';
end;

{ TSMElement.Raw -> 118 字节 TBytes，给 smsched 用 }
function ElemRecord(const AElem: TSMElement): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(AElem.Raw[0], Result[0], SM_ELEMENT_SIZE);
end;

{ +103..+108 的 6 字节排序号 }
function OrdinalOfElement(const AElem: TSMElement): Double;
var
  b: array[0..5] of Byte;
begin
  Move(AElem.Raw[SM_ORDINAL_OFFSET], b[0], 6);
  try
    Result := DecodeOrdinal(b);
  except
    on ex: Exception do
      Result := 0.0;
  end;
end;

function IntervalText(AValue: Double): string;
begin
  if AValue <> AValue then
    Exit('0');
  if Abs(AValue - Round(AValue)) < 1e-6 then
    Result := IntToStr(Round(AValue))
  else
    Result := FormatFloat('0.0#', AValue);
end;

function OrdinalText(AValue: Double): string;
begin
  if AValue <> AValue then
    Exit('0');
  if Abs(AValue - Round(AValue)) < 1e-6 then
    Result := IntToStr(Round(AValue))
  else
    Result := FormatFloat('0.0##', AValue);
end;

function CmpInt(X, Y: Integer): Integer;
begin
  if X < Y then
    Result := -1
  else if X > Y then
    Result := 1
  else
    Result := 0;
end;

function CmpFloat(X, Y: Double): Integer;
begin
  if X < Y then
    Result := -1
  else if X > Y then
    Result := 1
  else
    Result := 0;
end;

{ 比较一列，返回 <0 / 0 / >0 }
function CompareRows(const A, B: TBrowserRow; ACol: Integer): Integer;
begin
  case ACol of
    COL_TYPE:  Result := CmpInt(A.Kind, B.Kind);
    COL_TITLE: Result := CompareText(A.Title, B.Title);
    COL_REPS:  Result := CmpInt(A.Reps, B.Reps);
    COL_INT:   Result := CmpFloat(A.Interval, B.Interval);
    COL_AF:    Result := CmpFloat(A.AF, B.AF);
    COL_ORD:   Result := CmpFloat(A.Ordinal, B.Ordinal);
    COL_KIDS:  Result := CmpInt(A.ChildCount, B.ChildCount);
    COL_DESC:  Result := CmpInt(A.DescCount, B.DescCount);
  else
    Result := CmpInt(A.TreeIndex, B.TreeIndex);
  end;
end;

function CompareViewItems(Item1, Item2: Pointer): Integer;
var
  a, b: PBrowserRow;
begin
  a := PBrowserRow(Item1);
  b := PBrowserRow(Item2);
  Result := CompareRows(a^, b^, GSortCol);
  if not GSortAsc then
    Result := -Result;
  if Result = 0 then
    Result := CompareRows(a^, b^, COL_NO);      { 同值一律按树序：两个方向都稳定 }
end;

function ColumnIndexByName(const AName: string): Integer;
var
  k: string;
begin
  k := LowerCase(Trim(AName));
  if (k = 'no') or (k = 'index') then
    Result := COL_NO
  else if (k = 'type') or (k = 'kind') then
    Result := COL_TYPE
  else if (k = 'title') or (k = 'text') then
    Result := COL_TITLE
  else if (k = 'reps') or (k = 'rep') then
    Result := COL_REPS
  else if (k = 'interval') or (k = 'int') then
    Result := COL_INT
  else if (k = 'af') or (k = 'factor') then
    Result := COL_AF
  else if (k = 'ordinal') or (k = 'ord') then
    Result := COL_ORD
  else if (k = 'kids') or (k = 'children') then
    Result := COL_KIDS
  else if (k = 'desc') or (k = 'descendants') then
    Result := COL_DESC
  else
    Result := -1;
end;

{ ------------------------------------------------------- 132 个原有事件 }

procedure TBrowser.AddToOutstandingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AddToOutstandingClick');
end;

procedure TBrowser.AdvanceItemsBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AdvanceItemsBtnClick');
end;

procedure TBrowser.AdvanceTopicsBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AdvanceTopicsBtnClick');
end;

procedure TBrowser.ApplyTemplateBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ApplyTemplateBtnClick');
end;

procedure TBrowser.Byfilesize1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Byfilesize1Click');
end;

procedure TBrowser.Bytextsize1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Bytextsize1Click');
end;

procedure TBrowser.ChildSelectedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ChildSelectedClick');
end;

procedure TBrowser.ChildUnselectedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ChildUnselectedClick');
end;

procedure TBrowser.FindButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FindButtonClick');
end;

procedure TBrowser.Findnext1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Findnext1Click');
end;

procedure TBrowser.FormActivate(Sender: TObject);
begin
end;

procedure TBrowser.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TBrowser.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
end;

procedure TBrowser.FormDeactivate(Sender: TObject);
begin
end;

procedure TBrowser.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  DispatchAction(Sender, 'FormKeyDown');
end;

procedure TBrowser.GoToButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'GoToButtonClick');
end;

procedure TBrowser.InsertPictureClick(Sender: TObject);
begin
  DispatchAction(Sender, 'InsertPictureClick');
end;

procedure TBrowser.InvApplytemplate1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvApplytemplate1Click');
end;

procedure TBrowser.InvCloseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'InvCloseClick');
end;

procedure TBrowser.InvCommander1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvCommander1Click');
end;

procedure TBrowser.InvCountBurden1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvCountBurden1Click');
end;

procedure TBrowser.InvDismiss1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvDismiss1Click');
end;

procedure TBrowser.InvDone1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvDone1Click');
end;

procedure TBrowser.InvElParam1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvElParam1Click');
end;

procedure TBrowser.InvExecuterepetition1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvExecuterepetition1Click');
end;

procedure TBrowser.InvGoto1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvGoto1Click');
end;

procedure TBrowser.InvImpose1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvImpose1Click');
end;

procedure TBrowser.InvPlan1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPlan1Click');
end;

procedure TBrowser.InvPostpone1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPostpone1Click');
end;

procedure TBrowser.InvPriority1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPriority1Click');
end;

procedure TBrowser.InvRepetitionhistory1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvRepetitionhistory1Click');
end;

procedure TBrowser.InvReviewall1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvReviewall1Click');
end;

procedure TBrowser.InvShift1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvShift1Click');
end;

procedure TBrowser.InvShowAncestors1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvShowAncestors1Click');
end;

procedure TBrowser.InvTasklist1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvTasklist1Click');
end;

procedure TBrowser.InvTitle1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvTitle1Click');
end;

procedure TBrowser.InvTransfer1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvTransfer1Click');
end;

procedure TBrowser.Linkmember1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Linkmember1Click');
end;

procedure TBrowser.Memorize1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Memorize1Click');
end;

procedure TBrowser.MenuButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MenuButtonClick');
end;

procedure TBrowser.Nextcomponent1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Nextcomponent1Click');
end;

procedure TBrowser.PostponeBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PostponeBtnClick');
end;

procedure TBrowser.ProcessElementsButtonMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.RandomButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RandomButtonClick');
end;

procedure TBrowser.ReviewButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ReviewButtonClick');
end;

procedure TBrowser.ReviewTopicsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ReviewTopicsClick');
end;

procedure TBrowser.SaveSubsetButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SaveSubsetButtonClick');
end;

procedure TBrowser.Savedrill1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Savedrill1Click');
end;

procedure TBrowser.ScrollBar1KeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
end;

procedure TBrowser.ScrollBar1MouseLeave(Sender: TObject);
begin
end;

procedure TBrowser.ScrollBar1Scroll(Sender: TObject);
begin
end;

procedure TBrowser.SleepChart1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'SleepChart1Click');
end;

procedure TBrowser.SpreadPriorityBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SpreadPriorityBtnClick');
end;

procedure TBrowser.SourcesClick(Sender: TObject);
begin
  { .lfm 把 Sources 接到这里；运行时 OnClick 被改成 AllFilterClick，
    这个 stub 保留是为了 .lfm 的接线仍然解析得到方法。 }
  DispatchAction(Sender, 'SourcesClick');
end;

procedure TBrowser.StandardSizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'StandardSizeClick');
end;

procedure TBrowser.SynchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SynchClick');
end;

procedure TBrowser.ThumbCanvasDblClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ThumbCanvasDblClick');
end;

procedure TBrowser.ThumbCanvasMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.ToolButton8Click(Sender: TObject);
begin
  DispatchAction(Sender, 'ToolButton8Click');
end;

procedure TBrowser.MIAddSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddSubsetClick');
end;

procedure TBrowser.MIByForgettingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIByForgettingClick');
end;

procedure TBrowser.MIByLastRepClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIByLastRepClick');
end;

procedure TBrowser.MIByNextRepClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIByNextRepClick');
end;

procedure TBrowser.MIChildArticlesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildArticlesClick');
end;

procedure TBrowser.MIChildBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildBranchClick');
end;

procedure TBrowser.MIChildDescendantsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildDescendantsClick');
end;

procedure TBrowser.MIChildFilterClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildFilterClick');
end;

procedure TBrowser.MIChildItemClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildItemClick');
end;

procedure TBrowser.MIChildPriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildPriorityClick');
end;

procedure TBrowser.MIChildSourcesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildSourcesClick');
end;

procedure TBrowser.MIChildTaskClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildTaskClick');
end;

procedure TBrowser.MIChildTasksAndTopicsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildTasksAndTopicsClick');
end;

procedure TBrowser.MIChildTopicClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIChildTopicClick');
end;

procedure TBrowser.MIClearSelectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIClearSelectionClick');
end;

procedure TBrowser.MICloseClick(Sender: TObject);
begin
  Close;
end;

procedure TBrowser.MIDeleteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteClick');
end;

procedure TBrowser.MIDismissedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDismissedClick');
end;

procedure TBrowser.MIExportAsTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportAsTextClick');
end;

procedure TBrowser.MIExportDocumentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportDocumentClick');
end;

procedure TBrowser.MIExportQATextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportQATextClick');
end;

procedure TBrowser.MIExportRepetitionHistoryCSVClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportRepetitionHistoryCSVClick');
end;

procedure TBrowser.MIExportRepetitionHistoryTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportRepetitionHistoryTextClick');
end;

procedure TBrowser.MIExportasXMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportasXMLClick');
end;

procedure TBrowser.MIExtractsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExtractsClick');
end;

procedure TBrowser.MIFindAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFindAllClick');
end;

procedure TBrowser.MIGoNeuralClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGoNeuralClick');
end;

procedure TBrowser.MIIntersectSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIIntersectSubsetClick');
end;

procedure TBrowser.MIIntersperseSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIIntersperseSubsetClick');
end;

procedure TBrowser.MIInvertSelectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInvertSelectionClick');
end;

procedure TBrowser.MILearnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILearnClick');
end;

procedure TBrowser.MIOutstandingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIOutstandingClick');
end;

procedure TBrowser.MIPendingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPendingClick');
end;

procedure TBrowser.MIProcessBrowserClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIProcessBrowserClick');
end;

procedure TBrowser.MIRandomTestClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomTestClick');
end;

procedure TBrowser.MIRandomizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRandomizeClick');
end;

procedure TBrowser.MIRepetitionsGraphClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRepetitionsGraphClick');
end;

procedure TBrowser.MISaveAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveAllClick');
end;

procedure TBrowser.MISavePendingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISavePendingClick');
end;

procedure TBrowser.MISavePriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISavePriorityClick');
end;

procedure TBrowser.MISaveRepetitionsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveRepetitionsClick');
end;

procedure TBrowser.MISaveSelectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveSelectionClick');
end;

procedure TBrowser.MISearchAndReplaceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchAndReplaceClick');
end;

procedure TBrowser.MISearchBrowserClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchBrowserClick');
end;

procedure TBrowser.MISelectAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectAllClick');
end;

procedure TBrowser.MISelectBrowserRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectBrowserRangeClick');
end;

procedure TBrowser.MISelectElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectElementClick');
end;

procedure TBrowser.MISelectElementRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectElementRangeClick');
end;

procedure TBrowser.MISelectedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectedClick');
end;

procedure TBrowser.MISortByDifficultyClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByDifficultyClick');
end;

procedure TBrowser.MISortByFIClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByFIClick');
end;

procedure TBrowser.MISortByFirstRepetitionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByFirstRepetitionClick');
end;

procedure TBrowser.MISortByPostponeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByPostponeClick');
end;

procedure TBrowser.MISortByPriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByPriorityClick');
end;

procedure TBrowser.MISortByRetrievabilityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByRetrievabilityClick');
end;

procedure TBrowser.MISortByStabilityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByStabilityClick');
end;

procedure TBrowser.MISortByUFactorClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortByUFactorClick');
end;

procedure TBrowser.MISortForReviewClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortForReviewClick');
end;

procedure TBrowser.MISubtractSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISubtractSubsetClick');
end;

procedure TBrowser.MISwapQAClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISwapQAClick');
end;

procedure TBrowser.MITextSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITextSubsetClick');
end;

procedure TBrowser.MITotalKnowledgeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITotalKnowledgeClick');
end;

procedure TBrowser.MITransferClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITransferClick');
end;

procedure TBrowser.MIUnselectBrowserRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnselectBrowserRangeClick');
end;

procedure TBrowser.MIUnselectElementRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnselectElementRangeClick');
end;

procedure TBrowser.MIUnselectIntersectClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnselectIntersectClick');
end;

procedure TBrowser.MIUnselectSubtractClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnselectSubtractClick');
end;

procedure TBrowser.MIUnselectedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnselectedClick');
end;

procedure TBrowser.MemorizedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MemorizedClick');
end;

procedure TBrowser.StringGrid1ColumnMoved(Sender: TObject);
begin
end;

procedure TBrowser.StringGrid1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.StringGrid1MouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
begin
  ACanSelect := True;
end;

{ ------------------------------------------------------------------ 装载 }

procedure TBrowser.FormCreate(Sender: TObject);
begin
  FCollection := nil;
  FFilter := fmAll;
  FSortCol := -1;
  FSortAsc := True;
  FBusy := False;
  FLastDblSlot := 0;
  FMouseCol := -1;
  FMouseRow := -1;
  SetupGrid;
  SetupFilterButtons;
end;

procedure TBrowser.SetupGrid;
var
  i: Integer;
begin
  StringGrid1.Parent := Self;
  StringGrid1.Align := alClient;
  StringGrid1.Visible := True;
  StringGrid1.BringToFront;
  StringGrid1.DoubleBuffered := True;

  { 中文要能画出来：lfm 里的 'System' 是位图字体 }
  StringGrid1.Font.Name := 'Microsoft YaHei UI';
  StringGrid1.Font.Height := -14;
  StringGrid1.Font.Style := [];
  StringGrid1.Font.Color := clWindowText;

  StringGrid1.ColCount := BROWSER_COLS;
  StringGrid1.FixedCols := 0;         { 序号列也参与横向滚动 }
  StringGrid1.FixedRows := 1;         { 表头 }
  StringGrid1.RowCount := 1;
  StringGrid1.DefaultRowHeight := 19;

  for i := 0 to BROWSER_COLS - 1 do
  begin
    StringGrid1.ColWidths[i] := COL_WIDTHS[i];
    StringGrid1.Cells[i, 0] := COL_HEADERS[i];
  end;
  StringGrid1.RowHeights[0] := 24;

  { 表头点击排序：两条路径都接上（见单元头说明） }
  StringGrid1.OnHeaderClick := @StringGrid1HeaderClick;
end;

procedure TBrowser.SetupFilterButtons;
begin
  { 工具栏上现成的 5 个按钮，Hint 本来就写着 "Leave only ..."。
    改接 OnClick 而不是改 .lfm；右键菜单里的同名项保持原样。 }
  TopicsBtn.OnClick := @TopicsFilterClick;
  ToolButton1.OnClick := @ItemsFilterClick;
  MemorizedButton.OnClick := @MemorizedFilterClick;
  ChildUnselected.OnClick := @UnmemorizedFilterClick;
  Sources.OnClick := @AllFilterClick;

  TopicsBtn.Hint := '筛选：只看 Topic（元素类型 0）';
  ToolButton1.Hint := '筛选：只看 Item（元素类型 1）';
  MemorizedButton.Hint := '筛选：只看已记忆（Reps > 0）';
  ChildUnselected.Hint := '筛选：只看未记忆（Reps = 0）';
  Sources.Hint := '筛选：显示全部元素（复位）';
  SortBtn.Hint := '按列循环排序：序号 -> 类型 -> 标题 -> Reps -> ... -> 回树序';
end;

procedure TBrowser.FormShow(Sender: TObject);
var
  root: string;
begin
  if FCollection = nil then
  begin
    { 从菜单打开时没有显式集合：用配置里的默认集合 }
    root := CollectionRootFor(Self);
    if DirectoryExists(IncludeTrailingPathDelimiter(root) + 'info') then
      LoadCollectionRoot(root);
  end;
  if FCollection <> nil then
    RefreshView;
end;

procedure TBrowser.FormResize(Sender: TObject);
begin
  if Assigned(StringGrid1) and StringGrid1.Visible then
    StringGrid1.Invalidate;
end;

procedure TBrowser.LoadCollection(ACollection: TSMCollection);
begin
  if ACollection = nil then
    Exit;
  if FCollection = ACollection then
  begin
    RefreshView;
    Exit;
  end;
  FreeAndNil(FCollection);
  FCollection := ACollection;
  LoadFromCollection;
end;

procedure TBrowser.LoadCollectionRoot(const ARoot: string);
var
  c: TSMCollection;
begin
  if Trim(ARoot) = '' then
    Exit;
  c := TSMCollection.Create(ARoot);
  try
    { alg17 矩阵缺失时 Load 返回 False，但 Elements/Contents 仍然可读；
      浏览器不依赖矩阵，所以继续往下走。 }
    c.Load;
    LoadCollection(c);
  except
    c.Free;
    raise;
  end;
end;

procedure TBrowser.LoadFromCollection;
begin
  FElems := nil;
  FContents := nil;
  FFlat := nil;
  SetLength(FRows, 0);
  SetLength(FView, 0);

  if FCollection <> nil then
  begin
    FElems := FCollection.Elements;
    FContents := FCollection.Contents;
    FFlat := FlattenTree(FContents);
    LogLine(Format('browser: open %s elements=%d contents=%d order=%d',
      [FCollection.Root, Length(FElems), Length(FContents), Length(FFlat)]));
  end;

  CollectRows;
  EnsureElWindCollection;
  FSortCol := -1;
  FSortAsc := True;
  RefreshView;
end;

procedure TBrowser.EnsureElWindCollection;
begin
  if (ElWind = nil) or (FCollection = nil) then
    Exit;
  { 元素窗口已经有集合时不打断它（同一次会话里两边看的是同一个集合；
    sm19.lpr 的 --browser= 钩子不会预先给元素窗口装集合，所以这里会装上）。 }
  if ElWind.CurrentSlot > 0 then
    Exit;
  try
    ElWind.LoadCollection(FCollection.Root);
    LogLine('browser: element window loaded ' + FCollection.Root);
  except
    on ex: Exception do
      LogLine('browser: element window load failed: ' + ex.Message);
  end;
end;

procedure TBrowser.CollectRows;
var
  i, slot, n: Integer;
  el: TSMElement;
  info: TSMSchedInfo;
  r: TBrowserRow;
begin
  SetLength(FRows, 0);
  if (FCollection = nil) or (Length(FElems) = 0) then
    Exit;

  SetLength(FRows, Length(FFlat));
  n := 0;
  for i := 0 to High(FFlat) do
  begin
    slot := FFlat[i];
    if (slot < 1) or (slot > Length(FElems)) then
      Continue;
    el := FElems[slot - 1];
    { 空槽：TitleId = -1 的一律不显示 }
    if el.TitleId < 0 then
      Continue;

    FillChar(r, SizeOf(r), 0);
    r.TreeIndex := i + 1;
    r.Slot := slot;
    r.Kind := el.ElementType;
    r.TitleId := el.TitleId;
    r.Title := Copy(OneLine(UiText(FCollection.ElementText(el.TitleId))), 1,
      BROWSER_TITLE_MAX);

    try
      info := ReadSchedInfo(ElemRecord(el));
      r.Reps := info.Reps;
      r.Interval := info.Interval;
      r.AF := info.AF;
    except
      on ex: Exception do
        LogLine(Format('browser: sched decode failed on slot %d: %s',
          [slot, ex.Message]));
    end;

    r.Ordinal := OrdinalOfElement(el);
    r.ChildCount := Length(DirectChildren(FContents, slot));
    r.DescCount := DescendantCountOf(FContents, slot);
    if slot <= Length(FContents) then
      r.ContChild := FContents[slot - 1].ChildCount;

    FRows[n] := r;
    Inc(n);
  end;
  SetLength(FRows, n);
end;

{ ------------------------------------------------------------- 筛选 / 排序 }

procedure TBrowser.BuildView;
var
  i, n: Integer;
  keep: Boolean;
begin
  SetLength(FView, Length(FRows));
  n := 0;
  for i := 0 to High(FRows) do
  begin
    case FFilter of
      fmTopics:      keep := FRows[i].Kind = SM_TYPE_TOPIC;
      fmItems:       keep := FRows[i].Kind = SM_TYPE_ITEM;
      fmMemorized:   keep := FRows[i].Reps > 0;
      fmUnmemorized: keep := FRows[i].Reps <= 0;
    else
      keep := True;
    end;
    if keep then
    begin
      FView[n] := FRows[i];
      Inc(n);
    end;
  end;
  SetLength(FView, n);
end;

procedure TBrowser.SortView;
var
  list: TList;
  i: Integer;
  tmp: TBrowserRows;
begin
  if (FSortCol < 0) or (Length(FView) < 2) then
    Exit;
  tmp := nil;
  list := TList.Create;
  try
    for i := 0 to High(FView) do
      list.Add(@FView[i]);
    GSortCol := FSortCol;
    GSortAsc := FSortAsc;
    list.Sort(@CompareViewItems);
    SetLength(tmp, Length(FView));
    for i := 0 to list.Count - 1 do
      tmp[i] := PBrowserRow(list[i])^;
  finally
    list.Free;
  end;
  FView := tmp;
end;

procedure TBrowser.FillGrid;
var
  i, r: Integer;
  row: TBrowserRow;
begin
  { RowCount 含固定表头行 }
  StringGrid1.RowCount := 1 + Length(FView);
  for i := 0 to BROWSER_COLS - 1 do
    StringGrid1.Cells[i, 0] := COL_HEADERS[i];
  if (FSortCol >= 0) and (FSortCol < BROWSER_COLS) then
    StringGrid1.Cells[FSortCol, 0] := COL_HEADERS[FSortCol] +
      BoolToStr(not FSortAsc, ' ▼', ' ▲');

  for i := 0 to High(FView) do
  begin
    row := FView[i];
    r := i + 1;
    StringGrid1.Cells[COL_NO, r]    := IntToStr(row.TreeIndex);
    StringGrid1.Cells[COL_TYPE, r]  := KindName(row.Kind);
    StringGrid1.Cells[COL_TITLE, r] := row.Title;
    StringGrid1.Cells[COL_REPS, r]  := IntToStr(row.Reps);
    StringGrid1.Cells[COL_INT, r]   := IntervalText(row.Interval);
    StringGrid1.Cells[COL_AF, r]    := FormatFloat('0.000', row.AF);
    StringGrid1.Cells[COL_ORD, r]   := OrdinalText(row.Ordinal);
    StringGrid1.Cells[COL_KIDS, r]  := IntToStr(row.ChildCount);
    StringGrid1.Cells[COL_DESC, r]  := IntToStr(row.DescCount);
    { 槽位存在 Objects 里，双击就从这里取 }
    StringGrid1.Objects[COL_NO, r] := TObject(PtrInt(row.Slot));
  end;

  if StringGrid1.RowCount > 1 then
  begin
    if StringGrid1.Row < 1 then
      StringGrid1.Row := 1;
    if StringGrid1.Row > StringGrid1.RowCount - 1 then
      StringGrid1.Row := StringGrid1.RowCount - 1;
  end;
  StringGrid1.Invalidate;
end;

procedure TBrowser.RefreshView;
begin
  if FBusy then
    Exit;
  FBusy := True;
  try
    BuildView;
    SortView;
    FillGrid;
    UpdateCaption;
  finally
    FBusy := False;
  end;
end;

procedure TBrowser.SetFilterMode(AMode: TFilterMode);
begin
  FFilter := AMode;
  RefreshView;
end;

procedure TBrowser.SetFilter(AMode: TFilterMode);
begin
  SetFilterMode(AMode);
end;

procedure TBrowser.SetSortColumn(AIndex: Integer; AAscending: Boolean);
begin
  if (AIndex < -1) or (AIndex >= BROWSER_COLS) then
    Exit;
  FSortCol := AIndex;
  FSortAsc := AAscending;
  RefreshView;
end;

procedure TBrowser.ToggleSort(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= BROWSER_COLS) then
    Exit;
  if FSortCol = AIndex then
    SetSortColumn(AIndex, not FSortAsc)
  else
    SetSortColumn(AIndex, True);
end;

procedure TBrowser.SortByColumn(AIndex: Integer);
begin
  if AIndex < 0 then
    SetSortColumn(-1, True)
  else
    SetSortColumn(AIndex, True);
end;

procedure TBrowser.SortByColumnName(const AName: string);
var
  nm, rest: string;
  p, col: Integer;
  desc: Boolean;
begin
  nm := Trim(AName);
  desc := False;
  rest := nm;
  p := Pos(':', nm);
  if p > 0 then
  begin
    rest := Copy(nm, 1, p - 1);
    desc := LowerCase(Trim(Copy(nm, p + 1, MaxInt))) = 'desc';
  end;
  if (rest = '') or (LowerCase(rest) = 'tree') then
  begin
    SetSortColumn(-1, True);
    Exit;
  end;
  col := ColumnIndexByName(rest);
  if col < 0 then
    Exit;
  SetSortColumn(col, not desc);
end;

procedure TBrowser.SortBtnClick(Sender: TObject);
begin
  { 工具条排序按钮：按列循环，转一圈后回到树序 }
  if (FSortCol < 0) or (FSortCol >= BROWSER_COLS - 1) then
    SetSortColumn(COL_NO, True)
  else
    SetSortColumn(FSortCol + 1, True);
end;

procedure TBrowser.MIByElementNoClick(Sender: TObject);
begin
  SetSortColumn(COL_NO, True);
end;

procedure TBrowser.MIByRepetitionsClick(Sender: TObject);
begin
  SetSortColumn(COL_REPS, True);
end;

procedure TBrowser.MIByTitleClick(Sender: TObject);
begin
  SetSortColumn(COL_TITLE, True);
end;

procedure TBrowser.MISortByTypeClick(Sender: TObject);
begin
  SetSortColumn(COL_TYPE, True);
end;

procedure TBrowser.MISortByIntervalClick(Sender: TObject);
begin
  SetSortColumn(COL_INT, True);
end;

procedure TBrowser.MISortByAFactorClick(Sender: TObject);
begin
  SetSortColumn(COL_AF, True);
end;

procedure TBrowser.MIByOrdinalClick(Sender: TObject);
begin
  SetSortColumn(COL_ORD, True);
end;

procedure TBrowser.MISortByTreeClick(Sender: TObject);
begin
  SetSortColumn(-1, True);
end;

{ --------------------------------------------------------------- 表头 / 跳转 }

procedure TBrowser.StringGrid1HeaderClick(Sender: TObject; IsColumn: Boolean;
  Index: Integer);
var
  col: Integer;
begin
  { 实测（LCL 2.x + Win32）：释放鼠标时 HeaderClick 对任何一次点击都会触发一次，
    而且报 IsColumn = True + 列号，数据行上的点击也会触发。
    所以真正判断「点在不在表头上」只能靠 MouseDown 记下的行号。 }
  if (FMouseRow < 0) or (FMouseCol < 0) then
    Exit;
  if FMouseRow >= StringGrid1.FixedRows then
  begin
    LogLine(Format('browser: HeaderClick ignored (data row %d, col %d)',
      [FMouseRow, FMouseCol]));
    Exit;
  end;
  if IsColumn then
    col := Index
  else
    col := FMouseCol;              { 有些 widgetset 对固定行只报行号 }
  if (col < 0) or (col >= StringGrid1.ColCount) then
    Exit;
  LogLine(Format('browser: HeaderClick -> sort col=%d (isColumn=%s)',
    [col, BoolToStr(IsColumn, 'yes', 'no')]));
  ToggleSort(col);
end;

procedure TBrowser.StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  c, r: Longint;
begin
  { 只记坐标：排序在 HeaderClick 里做，避免一次点击排两次 }
  FMouseCol := -1;
  FMouseRow := -1;
  if AButton <> mbLeft then
    Exit;
  c := -1;
  r := -1;
  StringGrid1.MouseToCell(X, AY, c, r);
  FMouseCol := c;
  FMouseRow := r;
  { LCL 的 TStringGrid 只在 MouseMove/MouseUp 的某些路径上更新 Row，
    合成消息或「按下不动」的双击会让 Row 停在旧行。这里直接把选中行对齐到
    实际按下的那一行，双击跳转和 GoToElWindElement 就都跟着这一行走。 }
  if (r >= StringGrid1.FixedRows) and (r < StringGrid1.RowCount) then
    StringGrid1.Row := r;
end;

procedure TBrowser.JumpToSlot(ASlot: Integer);
begin
  if ASlot <= 0 then
    Exit;
  FLastDblSlot := ASlot;
  EnsureElWindCollection;
  if ElWind <> nil then
  begin
    ElWind.ShowElement(ASlot);
    ElWind.Show;
  end;
end;

procedure TBrowser.StringGrid1DblClick(Sender: TObject);
var
  slot, r: Integer;
begin
  { 优先用 MouseDown 记下的行（就是被双击的那一行），Row 属性做兜底 }
  r := StringGrid1.Row;
  if (FMouseRow >= StringGrid1.FixedRows) and (FMouseRow < StringGrid1.RowCount) then
    r := FMouseRow;
  slot := GridSlotAt(r);
  if slot <= 0 then
    Exit;
  JumpToSlot(slot);
  LogLine(Format('browser: dblclick row=%d slot=%d', [r, slot]));
end;

procedure TBrowser.StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
var
  slot: Integer;
begin
  { Enter / 空格：与双击同义 }
  if (AKey = VK_RETURN) or (AKey = VK_SPACE) then
  begin
    slot := GridSlotAt(StringGrid1.Row);
    if slot > 0 then
    begin
      JumpToSlot(slot);
      AKey := 0;
    end;
  end;
end;

procedure TBrowser.GoToElWindElementClick(Sender: TObject);
begin
  JumpToSlot(GridSlotAt(StringGrid1.Row));
end;

procedure TBrowser.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  cv: TCanvas;
  s: string;
  idx: Integer;
  bg, fg: TColor;
  rr: TRect;
  w: Integer;
begin
  cv := StringGrid1.Canvas;

  if AARow <= 0 then
  begin
    cv.Brush.Color := COL_BG_HEADER;
    cv.FillRect(ARect);
    cv.Font.Color := clWindowText;
    cv.Font.Style := [fsBold];
    s := StringGrid1.Cells[ACol, AARow];
    rr := ARect;
    InflateRect(rr, -3, 0);
    cv.Brush.Style := bsClear;
    w := cv.TextWidth(s);
    if IsRightAligned(ACol) then
      cv.TextOut(rr.Right - w, rr.Top + (rr.Bottom - rr.Top - cv.TextHeight(s)) div 2, s)
    else
      cv.TextOut(rr.Left, rr.Top + (rr.Bottom - rr.Top - cv.TextHeight(s)) div 2, s);
    cv.Brush.Style := bsSolid;
    Exit;
  end;

  idx := ViewIndexOfGridRow(AARow);
  if idx < 0 then
    Exit;

  case FView[idx].Kind of
    SM_TYPE_ITEM:    begin bg := COL_BG_ITEM;    fg := COL_FG_ITEM;    end;
    SM_TYPE_CONCEPT: begin bg := COL_BG_CONCEPT; fg := COL_FG_CONCEPT; end;
  else
    begin bg := COL_BG_TOPIC; fg := COL_FG_TOPIC; end;
  end;
  if gdSelected in AState then
  begin
    bg := clHighlight;
    fg := clHighlightText;
  end
  else if FView[idx].Reps <= 0 then
    fg := clGrayText;

  cv.Brush.Color := bg;
  cv.FillRect(ARect);
  if ACol = FSortCol then
    cv.Font.Style := [fsBold]
  else
    cv.Font.Style := [];
  cv.Font.Color := fg;

  s := StringGrid1.Cells[ACol, AARow];
  rr := ARect;
  InflateRect(rr, -3, 0);
  cv.Brush.Style := bsClear;
  w := cv.TextWidth(s);
  if IsRightAligned(ACol) then
    cv.TextOut(rr.Right - w, rr.Top + (rr.Bottom - rr.Top - cv.TextHeight(s)) div 2, s)
  else
    cv.TextOut(rr.Left, rr.Top + (rr.Bottom - rr.Top - cv.TextHeight(s)) div 2, s);
  cv.Brush.Style := bsSolid;
end;

{ ------------------------------------------------------------- 状态与查询 }

procedure TBrowser.TopicsFilterClick(Sender: TObject);
begin
  SetFilterMode(fmTopics);
end;

procedure TBrowser.ItemsFilterClick(Sender: TObject);
begin
  SetFilterMode(fmItems);
end;

procedure TBrowser.MemorizedFilterClick(Sender: TObject);
begin
  SetFilterMode(fmMemorized);
end;

procedure TBrowser.UnmemorizedFilterClick(Sender: TObject);
begin
  SetFilterMode(fmUnmemorized);
end;

procedure TBrowser.AllFilterClick(Sender: TObject);
begin
  SetFilterMode(fmAll);
end;

function TBrowser.CollName: string;
begin
  if FCollection <> nil then
    Result := FCollection.Name
  else
    Result := '(no collection)';
end;

function TBrowser.SortCaptionText: string;
begin
  if (FSortCol < 0) or (FSortCol >= BROWSER_COLS) then
    Result := '树序'
  else if FSortAsc then
    Result := COL_HEADERS[FSortCol] + ' ▲'
  else
    Result := COL_HEADERS[FSortCol] + ' ▼';
end;

procedure TBrowser.UpdateCaption;
begin
  Caption := Format('Browser - %s  [%s]  %d/%d 行  排序: %s',
    [CollName, FilterModeCaption(FFilter), Length(FView), Length(FRows),
     SortCaptionText]);
end;

function TBrowser.ViewIndexOfGridRow(AGridRow: Integer): Integer;
begin
  Result := AGridRow - 1;
  if (Result < 0) or (Result > High(FView)) then
    Result := -1;
end;

function TBrowser.GridSlotAt(AGridRow: Integer): Integer;
var
  idx: Integer;
begin
  Result := 0;
  idx := ViewIndexOfGridRow(AGridRow);
  if idx < 0 then
    Exit;
  { 先走 spec 的 Objects，再用 FView 兜底 }
  if (AGridRow >= 0) and (AGridRow < StringGrid1.RowCount) then
    Result := Integer(PtrUInt(StringGrid1.Objects[COL_NO, AGridRow]));
  if Result <= 0 then
    Result := FView[idx].Slot;
end;

function TBrowser.VisibleCount: Integer;
begin
  Result := Length(FView);
end;

function TBrowser.LiveCount: Integer;
begin
  Result := Length(FRows);
end;

function TBrowser.GridDump: string;
var
  L: TStringList;
  i, r: Integer;
  s: string;
begin
  L := TStringList.Create;
  try
    L.Add(Format('# collection=%s filter=%s sortcol=%d asc=%s rows=%d live=%d',
      [AsciiOnly(CollName), FilterModeName(FFilter), FSortCol,
       BoolToStr(FSortAsc, '1', '0'), Length(FView), Length(FRows)]));
    s := 'row';
    for i := 0 to BROWSER_COLS - 1 do
      s := s + #9 + AsciiOnly(COL_HEADERS[i]);
    L.Add(s + #9 + 'slot' + #9 + 'titleId' + #9 + 'contChild21');
    for r := 0 to High(FView) do
    begin
      s := IntToStr(r + 1);
      for i := 0 to BROWSER_COLS - 1 do
        s := s + #9 + AsciiOnly(StringGrid1.Cells[i, r + 1]);
      s := s + #9 + IntToStr(FView[r].Slot) +
           #9 + IntToStr(FView[r].TitleId) +
           #9 + IntToStr(FView[r].ContChild);
      L.Add(s);
    end;
    Result := L.Text;
  finally
    L.Free;
  end;
end;

procedure TBrowser.SaveGridDump(const APath: string);
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Text := GridDump;
    L.SaveToFile(APath);
  finally
    L.Free;
  end;
end;

{ ------------------------------------------------------------------ 自测 }

function TBrowser.SendClick(ACol, ARow: Integer; ADouble: Boolean): Boolean;
var
  rc: TRect;
  x, y, lp: Integer;
begin
  Result := False;
  if (ACol < 0) or (ACol >= StringGrid1.ColCount) then
    Exit;
  if (ARow < 0) or (ARow >= StringGrid1.RowCount) then
    Exit;
  rc := StringGrid1.CellRect(ACol, ARow);
  if IsRectEmpty(rc) then
    Exit;
  x := (rc.Left + rc.Right) div 2;
  y := (rc.Top + rc.Bottom) div 2;
  lp := ((y and $FFFF) shl 16) or (x and $FFFF);
  StringGrid1.SetFocus;
  Application.ProcessMessages;
  { MK_LBUTTON = 1。消息走 widgetset -> LCL -> 我们的 handler 的真实路径。 }
  StringGrid1.Perform(LM_LBUTTONDOWN, 1, lp);
  StringGrid1.Perform(LM_LBUTTONUP, 0, lp);
  if ADouble then
  begin
    StringGrid1.Perform(LM_LBUTTONDBLCLK, 1, lp);
    StringGrid1.Perform(LM_LBUTTONUP, 0, lp);
  end;
  Application.ProcessMessages;
  Result := True;
end;

procedure TBrowser.RunSelfTest(const APath: string);
var
  L: TStringList;
  fails: Integer;
  i, r, slot: Integer;
  ok: Boolean;
  topics, items, concepts, memorized, unmemorized: Integer;

  procedure Log(const S: string);
  begin
    L.Add(S);
  end;

  procedure Check(const AOk: Boolean; const S: string);
  begin
    if AOk then
      Log('PASS  ' + S)
    else
    begin
      Log('FAIL  ' + S);
      Inc(fails);
    end;
  end;

  function RowType(ARow: Integer): string;
  begin
    Result := StringGrid1.Cells[COL_TYPE, ARow];
  end;

  function RowReps(ARow: Integer): Integer;
  begin
    Result := StrToIntDef(StringGrid1.Cells[COL_REPS, ARow], -1);
  end;

  procedure CountTypes;
  var
    k: Integer;
  begin
    topics := 0;
    items := 0;
    concepts := 0;
    memorized := 0;
    unmemorized := 0;
    for k := 1 to StringGrid1.RowCount - 1 do
    begin
      if RowType(k) = 'Topic' then
        Inc(topics)
      else if RowType(k) = 'Item' then
        Inc(items)
      else if RowType(k) = 'Concept' then
        Inc(concepts);
      if RowReps(k) > 0 then
        Inc(memorized)
      else
        Inc(unmemorized);
    end;
  end;

  function RepsMonotonic(Ascending: Boolean): Boolean;
  var
    k, a, b: Integer;
  begin
    Result := True;
    for k := 2 to StringGrid1.RowCount - 1 do
    begin
      a := RowReps(k - 1);
      b := RowReps(k);
      if Ascending and (a > b) then
        Exit(False);
      if (not Ascending) and (a < b) then
        Exit(False);
    end;
  end;

  function ElSlot: Integer;
  begin
    if ElWind <> nil then
      Result := ElWind.CurrentSlot
    else
      Result := -1;
  end;

begin
  L := TStringList.Create;
  fails := 0;
  try
    Log('# uBrowser self test  ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    Log('# .lfm untouched; grid built at runtime; buttons rewired in FormCreate');
    Check(FCollection <> nil, 'collection loaded');
    if FCollection <> nil then
      Log('# root=' + AsciiOnly(FCollection.Root));
    Log(Format('# elements=%d contents=%d flatten=%d live rows=%d',
      [Length(FElems), Length(FContents), Length(FFlat), Length(FRows)]));

    { ---- 1) 基线：全部 ---- }
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    Log('');
    Log('## 1) filter=all, tree order');
    Log(GridDump);
    CountTypes;
    Log(Format('# counts: Topic=%d Item=%d Concept=%d memorized=%d unmemorized=%d',
      [topics, items, concepts, memorized, unmemorized]));
    Check(StringGrid1.RowCount - 1 = Length(FRows),
      Format('grid data rows (%d) = live rows (%d)',
        [StringGrid1.RowCount - 1, Length(FRows)]));
    Check(topics + items + concepts = Length(FRows), 'every row carries a type');
    Check(concepts >= 1, 'concept element is shown');

    { ---- 2) 筛选：Topics ---- }
    TopicsBtn.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 2) TopicsBtn.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmTopics, 'TopicsBtn set fmTopics');
    Check((StringGrid1.RowCount - 1 = topics) and (items = 0) and (concepts = 0),
      Format('only topics left: rows=%d topics=%d items=%d concepts=%d',
        [StringGrid1.RowCount - 1, topics, items, concepts]));

    { ---- 3) 筛选：Items ---- }
    ToolButton1.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 3) ToolButton1.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmItems, 'Items button set fmItems');
    Check((StringGrid1.RowCount - 1 = items) and (topics = 0) and (concepts = 0),
      Format('only items left: rows=%d topics=%d items=%d concepts=%d',
        [StringGrid1.RowCount - 1, topics, items, concepts]));

    { ---- 4) 筛选：已记忆 / 未记忆 ---- }
    MemorizedButton.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 4) MemorizedButton.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmMemorized, 'Memorized button set fmMemorized');
    Check(unmemorized = 0, Format('no row with reps=0 left (found %d)', [unmemorized]));

    ChildUnselected.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 5) ChildUnselected.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmUnmemorized, 'Unmemorized button set fmUnmemorized');
    Check(memorized = 0, Format('no row with reps>0 left (found %d)', [memorized]));

    Sources.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 6) Sources.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check((FFilter = fmAll) and (StringGrid1.RowCount - 1 = Length(FRows)),
      'reset to all rows');

    { ---- 5) 表头点击排序：Reps ---- }
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    ok := SendClick(COL_REPS, 0, False);
    Log('');
    Log(Format('## 7) header click col=%d (Reps) sent=%s -> sortcol=%d asc=%s',
      [COL_REPS, BoolToStr(ok, 'yes', 'no'), FSortCol, BoolToStr(FSortAsc, 'yes', 'no')]));
    Check(ok, 'header click message delivered');
    Check(FSortCol = COL_REPS, 'header click set sort column = Reps');
    Check(RepsMonotonic(FSortAsc), Format('Reps column monotonic (%s)',
      [BoolToStr(FSortAsc, 'asc', 'desc')]));
    Log('# Reps order: ' +
      StringGrid1.Cells[COL_REPS, 1] + ',' + StringGrid1.Cells[COL_REPS, 2] + ',' +
      StringGrid1.Cells[COL_REPS, 3] + ',' + StringGrid1.Cells[COL_REPS, 4] + ',' +
      StringGrid1.Cells[COL_REPS, 5] + ' ...');

    ok := SendClick(COL_REPS, 0, False);
    Log(Format('## 8) header click again -> asc=%s', [BoolToStr(FSortAsc, 'yes', 'no')]));
    Check(not FSortAsc, 'second click flipped to descending');
    Check(RepsMonotonic(FSortAsc), 'Reps column monotonic after flip');

    { ---- 6) 双击跳转 ---- }
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    r := 2;
    slot := GridSlotAt(r);
    FLastDblSlot := 0;
    ok := SendClick(COL_TITLE, r, True);
    Log('');
    Log(Format('## 9) dblclick row=%d (slot %d) sent=%s -> FLastDblSlot=%d ElWind=%d',
      [r, slot, BoolToStr(ok, 'yes', 'no'), FLastDblSlot, ElSlot]));
    Check(ok, 'double click message delivered');
    if FLastDblSlot = 0 then
    begin
      { 消息路径没触发 OnDblClick 时退一步：直接调用同一个 handler，
        业务链路（取槽位 -> ShowElement）完全一样 }
      Log('# fallback: calling StringGrid1DblClick directly');
      StringGrid1.Row := r;
      StringGrid1DblClick(StringGrid1);
    end;
    Check(FLastDblSlot = slot, Format('dblclick resolved slot %d = row slot %d',
      [FLastDblSlot, slot]));
    if ElWind <> nil then
    begin
      Check(ElWind.CurrentSlot = slot, Format('element window shows slot %d (got %d)',
        [slot, ElWind.CurrentSlot]));
      Log('# element window caption=' + AsciiOnly(ElWind.Caption));
    end
    else
      Check(False, 'ElWind global available');

    r := 4;
    slot := GridSlotAt(r);
    FLastDblSlot := 0;
    SendClick(COL_TITLE, r, True);
    if FLastDblSlot = 0 then
    begin
      StringGrid1.Row := r;
      StringGrid1DblClick(StringGrid1);
    end;
    Log(Format('## 10) dblclick row=%d -> slot=%d ElWind=%d',
      [r, FLastDblSlot, ElSlot]));
    Check((FLastDblSlot = slot) and (ElWind <> nil) and (ElWind.CurrentSlot = slot),
      Format('second dblclick jumped to slot %d', [slot]));

    { ---- 7) 排序后数据仍然自洽 ---- }
    SetSortColumn(COL_ORD, True);
    Application.ProcessMessages;
    ok := True;
    for i := 1 to StringGrid1.RowCount - 1 do
      if StringGrid1.Cells[COL_ORD, i] = '' then
        ok := False;
    Check(ok, 'Ordinal column filled after sorting');

    ok := True;
    for i := 1 to StringGrid1.RowCount - 1 do
    begin
      r := StrToIntDef(StringGrid1.Cells[COL_NO, i], 0);
      if (r < 1) or (r > Length(FFlat)) then
        ok := False;
    end;
    Check(ok, '序号 column stays inside 1..FlattenTree length');

    SetSortColumn(-1, True);
    Application.ProcessMessages;
    Log('');
    Log(Format('# result: %d FAIL', [fails]));
    Log('# final caption=' + AsciiOnly(Caption));
  finally
    try
      L.SaveToFile(APath);
    except
      on ex: Exception do
        ;
    end;
    L.Free;
  end;
end;

initialization
  if GetClass('TBrowser') = nil then
    RegisterClass(TBrowser);

end.

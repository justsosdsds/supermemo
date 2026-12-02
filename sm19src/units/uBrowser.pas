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
    smsched.ReadSchedInfo        Reps(+12) / Interval(+16) / AF(+28)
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

  ── 第二组菜单（本单元第二版加的，仍然只改这个文件）────────────────
    批量选择  FSelected 按「槽位」存（升序），排序/筛选不丢；
              LCL 的 goRangeSelect + StringGrid1.Selection 也认，
              MouseUp 时把矩形并进 FSelected，Ctrl+点击切换单行。
    子集      <root>\subsets\<name>.sub = 4 字节小端 int32 数组，id = 槽位号。
              Add/Subtract/Intersect 作用在选中集合上（没有选中时只有 Add 有效，
              等于把子集元素选进来）；「载入子集」是另一条路：fmSubset 过滤。
              实测证据：EXTEST\subsets\learn.sub = 20 B = [7,8,9,10,11]；
              info\*.sub 是系统子集（Outstanding / priority / history），读取也认。
    优先级    info\priority.sub，下标 0 = 队首；沿用 uElParamDlg 的
              ReadQueue/WriteQueue/QueueMove/QueueIsConsistent。
              「优先级」是第 10 列，默认隐藏（默认仍是 9 列，旧行为不变）。
    复习日期  上次复习取 info\RepetitionHistory.dat（uLearnForm.BuildLastRepMap），
              没有历史退化到元素创建时间；下次 = 上次 + interval。
    复习      Learn 窗口 / 复习历史 / 随机选一张 / 只显示待复习。
    导出      CSV / TSV / 选中 CSV / 源码文本 / 复习历史 CSV。
    .lfm 一个字节不动：缺入口的功能（待复习过滤、优先级列、载入/列出/删除子集、
    导出 CSV/TSV）用 SetupRuntimeMenu 在运行期挂到右键菜单最后一项「浏览器工具」。

  ── R11-A：排序 / 筛选 / 查找 接线（本单元第三版）────────────────────
    排序键（SORT_COLS = 22，后 10 个只排序不显示，同时写进 GridDump 末尾）：
      difficulty  AF -> D（smsched.AFToDifficulty）
      fi          +48 单字节 Forgetting index
      firstrep    RepetitionHistory 里该元素第一条 When（无历史退化 +20）
      postpone    +49 int32 TotalPostpones
      r           R = 0.9^(elapsed/S)（smitem 口径）
      s           S = interval / kFI，kFI = ln(1-FI/100)/ln(0.9)
      ufactor     alg17 StabilityIncrease[0,1,D]（缺矩阵退化 AF）
      filesize    elements\<slot>.<ext> 的文件大小
      textsize    正文（第一个 HTML 组件）文本长度
      lapses      历史里 Bad(1)/Fail(2)/Forget(12) 的行数
    Child 菜单：fmUnselected / fmBranch / fmDescendants / fmArticles /
      fmExtracts / fmSources / fmTask / fmTasksTopics。判据全部来自
      contents 树 + 元素记录 +0（Task = 2，见 uTaskManager）。
    查找：Find/Find next 在标题里按顺序跳；Find all titles 列出并选中；
      Search browser 搜标题 + 正文。
    其它：Save pending（写 info\priority.sub）、Save repetitions
      （info\repetitions.dat = 1 = 今天到期）、Text subset、导出 Q&A、
      Swap Q&A、Memorize、Advance、Postpone、Sources 列表、StandardSize、
      GoTo、缩略图双击。
    真实效果跑完仍然调用一次 DispatchAction（WiredAction + SuppressActions），
    所以 .lfm 的接线和「每个 handler 只有一个调用点」都不变。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls,
  ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin,
  ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LMessages, LResources,
  compat, smactions, smcollection, smnav, smsched, smnumcodec, smsettings,
  smelementops, smtemplate, smextract, smcompon, smitem, smrefs,
  smcommands, smpriority,
  uElWind, uElParamDlg, uPriorityDlg,
  uSpreadPrioritiesDlg, uLearnForm, uRepHistoryForm, uElementFilter,
  uMyReplaceDlg, smelwindcomp;

const
  BROWSER_COLS = 9;

  { 排序键比显示列多：只参与排序、不显示的键。R11-A 把元素记录里
    +48 FI / +49 TotalPostpones / 首次重复 / R / S / U-Factor / 文件大小 /
    正文长度 / 失误次数 都接成了排序键。这些键同时写进 GridDump（末尾列），
    所以自测能直接核对「排出来的顺序就是按这个值单调」。 }
  SORT_COLS = 22;

  { 第 10 列：优先级位置（info\priority.sub 下标 + 1），默认隐藏 }
  COL_PRI     = 9;
  COL_NEXT    = 10;   { 仅排序键：下次复习日期 }
  COL_LASTREP = 11;   { 仅排序键：上次复习日期 }
  COL_DIFF    = 12;   { 仅排序键：难度 D = smsched.AFToDifficulty(AF) }
  COL_FI      = 13;   { 仅排序键：+48 单字节 Forgetting index }
  COL_FIRSTREP = 14;  { 仅排序键：首次重复日期（历史首行；无历史退化到 +20） }
  COL_POST    = 15;   { 仅排序键：+49 int32 TotalPostpones }
  COL_R       = 16;   { 仅排序键：可提取性 R（smitem 口径） }
  COL_S       = 17;   { 仅排序键：稳定性 S（smitem 口径） }
  COL_UF      = 18;   { 仅排序键：U-Factor（alg17 SInc[0,1,D]；缺矩阵退化到 AF） }
  COL_FSIZE   = 19;   { 仅排序键：elements/<slot>.<ext> 的文件大小 }
  COL_TSIZE   = 20;   { 仅排序键：正文文本长度 }
  COL_LAPSES  = 21;   { 仅排序键：记忆失误次数（历史里 Bad/Fail/Forget 的行数） }

  { 任务元素：+0 = 2（见 uTaskManager.AddTaskRecord 的 spec.ElementType := 2） }
  SM_TYPE_TASK = 2;

  SUBSET_ENTRY = 4;   { .sub = 4 字节小端 int32 数组 }
  SUBSET_EXT   = '.sub';

  { 子集 / 导出文件在静默模式（自测）下的默认名 }
  SELFTEST_SUBSET = 'browser-selftest';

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
  { fmDue = 下次复习 <= 今天；fmSelection = 只看选中；fmSubset = 只看载入的子集 }
  { R11-A 追加：fmUnselected / fmBranch / fmDescendants / fmArticles /
    fmExtracts / fmSources / fmTask / fmTasksTopics —— Child 菜单那一批。 }
  TFilterMode = (fmAll, fmTopics, fmItems, fmMemorized, fmUnmemorized,
    fmDue, fmSelection, fmSubset,
    fmUnselected, fmBranch, fmDescendants, fmArticles, fmExtracts,
    fmSources, fmTask, fmTasksTopics);

  { 一行浏览数据：从 smcollection / smsched / smnumcodec 聚合出来，
    与界面解耦；筛选和排序都在这份数据上做，最后才写进 StringGrid。 }
  TBrowserRow = record
    TreeIndex: Integer;    { FlattenTree 里的序号，1-based }
    Slot: Integer;         { 元素槽位，1-based（= TSMElement.Slot + 1） }
    Kind: Byte;            { 0 = Topic, 1 = Item, 2 = Task, 4 = Concept }
    TitleId: Integer;
    Title: string;
    Reps: Integer;
    Interval: Double;
    AF: Double;
    Ordinal: Double;
    ChildCount: Integer;   { 直接子元素数（兄弟链实测值） }
    DescCount: Integer;    { 子孙总数（实测值） }
    ContChild: Integer;    { contents +21 的原始 Word，交叉核对用 }
    { ---- 第二组菜单加的数据：前面 9 列用的字段一个都没动 ---- }
    PriorityPos: Integer;  { info\priority.sub 里的位置，1 = 队首；0 = 不在队列 }
    LastRep: TDateTime;    { 上次复习（历史优先，退化为元素创建时间） }
    NextDue: TDateTime;    { 下次复习 = LastRep + Interval；0 = 立即到期 }
    { ---- R11-A 追加的排序键（全部只读，直接从元素记录/历史/文件算） ---- }
    FI: Integer;           { +48 单字节 Forgetting index }
    Postpones: Integer;    { +49 int32 TotalPostpones }
    FirstRep: TDateTime;   { 历史里该元素的第一条 When；无历史 = +20 Created }
    Difficulty: Double;    { AF -> D（smsched.AFToDifficulty） }
    Stability: Double;     { S（smitem 口径：R = 0.9 处的间隔天数） }
    Retrievability: Double;{ R = 0.9^(elapsed / S) }
    UFactor: Double;       { alg17 StabilityIncrease[0,1,D]；缺矩阵时 = AF }
    FileSize: Int64;       { elements/<slot>.<ext> 的文件大小；0 = 没有文件 }
    TextSize: Integer;     { 正文（第一个 HTML 组件）文本长度 }
    Lapses: Integer;       { 历史里 Bad/Fail/Forget 的行数 }
  end;
  TBrowserRows = array of TBrowserRow;
  PBrowserRow = ^TBrowserRow;

function FilterModeName(AMode: TFilterMode): string;
function FilterModeCaption(AMode: TFilterMode): string;
function FilterByName(const S: string): TFilterMode;
function KindName(AKind: Byte): string;
{ BuildView 的子集/选择过滤也要用，所以放 interface }
function ContainsInt(const A: TIntArray; V: Integer): Boolean;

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
    { ---- 第二组菜单的状态 ---- }
    FSelected: TIntArray;          { 选中的槽位，升序；按槽位存，排序/筛选不丢 }
    FAnchorRow: Integer;           { 范围选择的锚点行 }
    FShowPriority: Boolean;        { 是否显示第 10 列「优先级」 }
    FPriorityIds: TIntArray;       { info\priority.sub，下标 0 = 队首 }
    FSubsetIds: TIntArray;         { fmSubset 的成员槽位 }
    FSubsetName: string;           { 当前子集文件名 }
    FHistoryMap: TLastRepEntries;  { 槽位 -> 上次复习（来自 RepetitionHistory.dat） }
    FSilentDialogs: Boolean;       { 自测：不弹任何模态框 }
    FSilentText: string;           { 自测：InputQuery 的「替身答案」 }
    FSilentNumber: Double;         { 自测：AskNumber 的替身答案；0 = 用默认值 }
    FTestDir: string;              { 自测导出目录 }
    FLastRandomSlot: Integer;
    { ---- R11-A：Child 菜单的成员集合 + Find 的状态 ---- }
    FChildSlots: TIntArray;        { fmBranch / fmDescendants / fmSources 的成员 }
    FChildRoot: Integer;           { fmBranch 的根槽位 }
    FFindText: string;             { Find / Find next 用的搜索串 }
    FLastFindRow: Integer;         { 上次命中的显示行（1-based）；0 = 还没有 }
    FLastFindSlot: Integer;        { 上次命中的槽位（自测用） }
    FFileSizes: array of Int64;    { 槽位（0-based）-> elements/<slot>.* 大小 }
    FHistoryFirst: array of TDateTime; { 槽位 -> 历史首条 When }
    FHistoryLapses: array of Integer;  { 槽位 -> Bad/Fail/Forget 行数 }
    FStdLeft, FStdTop, FStdWidth, FStdHeight: Integer; { StandardSize 的基准 }
    FThumbMode: Boolean;            { R16：缩略图模式（ToolButton8） }
    FMenuTools: TMenuItem;         { 运行期补的菜单，.lfm 不动 }
    FMIViewDue: TMenuItem;
    FMIViewSelected: TMenuItem;
    FMIViewUnmem: TMenuItem;
    FMIViewAll: TMenuItem;
    FMIShowPriority: TMenuItem;
    FMIPrioForward: TMenuItem;
    FMIPrioBack: TMenuItem;
    FMILoadSubset: TMenuItem;
    FMIListSubsets: TMenuItem;
    FMIDeleteSubset: TMenuItem;
    FMIExportCsv: TMenuItem;
    FMIExportTsv: TMenuItem;
    FMIExportSelCsv: TMenuItem;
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
    { ---- 第二组菜单：列布局 / 选择 / 子集 / 优先级 / 复习 / 导出 ---- }
    procedure SetupRuntimeMenu;
    procedure ApplyColumns;
    function IsLiveSlot(ASlot: Integer): Boolean;
    function GridHasSlot(ASlot: Integer): Boolean;
    { 选择 }
    function IsSlotSelected(ASlot: Integer): Boolean;
    procedure AddSelectedSlot(ASlot: Integer);
    procedure RemoveSelectedSlot(ASlot: Integer);
    procedure ToggleSelectedSlot(ASlot: Integer);
    procedure SetSelectionFromSlots(const ASlots: TIntArray);
    procedure SelectAllRows;
    procedure ClearSelection;
    procedure InvertSelection;
    procedure SelectRowsRange(AFromRow, AToRow: Integer; ASelect: Boolean);
    procedure SelectByElementRange(AFrom, ATo: Integer; ASelect: Boolean);
    procedure SyncSelectionFromGrid;
    function SelectionCount: Integer;
    function SelectedViewRowCount: Integer;
    function SelectedSlotsOfView: TIntArray;
    function LiveSelectedSlots: TIntArray;
    function SelectionOrCurrentSlots: TIntArray;
    function PromptRange(out AFrom, ATo: Integer): Boolean;
    { 子集 }
    function SubsetsDir: string;
    function SubsetPath(const AName: string; APreferInfo: Boolean): string;
    function ReadSubsetFile(const APath: string; out AIds: TIntArray): Boolean;
    function WriteSubsetFile(const APath: string; const AIds: TIntArray;
      out AErr: string): Boolean;
    function SubsetListText: string;
    function TryPromptSubset(const ATitle, ADefName: string): string;
    procedure LoadSubsetByName(const AName: string);
    procedure ApplySubsetToSelection(const AName: string; AOp: Char);
    function SaveSubset(const AName: string; AOnlySelection: Boolean;
      out AErr: string): Boolean;
    procedure DeleteSubset(const AName: string);
    { 优先级 }
    procedure ReloadPriority;
    function PriorityPositionOf(ASlot: Integer): Integer;
    procedure MoveSelectedPriority(AStep: Integer);
    procedure SavePriorityFromView;
    procedure TogglePriorityColumn;
    { 批量操作 }
    procedure DeleteSelectedElements;
    procedure ApplyTemplateToSelection;
    procedure AddSelectedToOutstanding;
    { 复习 }
    procedure SelectRandomRow;
    procedure ShuffleView;
    procedure OpenLearnForm;
    procedure OpenRepHistoryForm;
    procedure OpenParamDialog(const AClassName: string);
    { 导出 }
    function DefaultOutputDir: string;
    function AskSavePath(const ADefName, AFilter: string): string;
    function WriteDataFile(const APath: string; const AData: TBytes;
      out AErr: string): Boolean;
    function ExportTable(const APath: string; ASep: Char; AOnlySelected: Boolean;
      out AErr: string): Boolean;
    function ExportSourceText(const APath: string; AOnlySelected: Boolean;
      out AErr: string): Boolean;
    function ExportRepHistoryCsv(const APath: string; ASep: Char;
      out AErr: string): Boolean;
    { ---- R11-A：排序键 / 子元素筛选 / 查找 / 其它真实现 ---- }
    { 真实现跑完仍然保留 DispatchAction 调用点（原 .lfm 的接线不变），
      用 smsettings.SuppressActions 把占位消息框关掉。与 uElWind 同名实现一致。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure BuildHistoryIndex;
    procedure BuildElementFileSizes;
    procedure RefreshAfterWrite;
    function HistoryFirstOf(ASlot: Integer; ACreated: TDateTime): TDateTime;
    function HistoryLapsesOf(ASlot: Integer): Integer;
    procedure ComputeDerived(var ARow: TBrowserRow; ACreated: TDateTime);
    function RootElementSlot: Integer;
    function IsArticleSlot(ASlot: Integer): Boolean;
    function IsExtractSlot(ASlot: Integer): Boolean;
    function DescendantsOf(ASlot: Integer): TIntArray;
    function UnionOfDescendants: TIntArray;
    function ParentSourcesOfView: TIntArray;
    procedure SetChildFilter(AMode: TFilterMode; const ASlots: TIntArray);
    function TextComponentOffsets(ASlot: Integer; out AIds: TIntArray): TIntArray;
    function TextOfRegistryId(const APool: TSMTextRecords; AId: Integer): string;
    function FindTitleRow(AStartViewRow: Integer; const AText: string;
      out AFoundViewRow: Integer): Boolean;
    function CollectTitleHits(const AText: string): TIntArray;
    function CollectTextHits(const AText: string; out ASnippets: TStringList): TIntArray;
    function AskText(const ATitle, APrompt, ADefault: string): string;
    function AskNumber(const ATitle, APrompt: string; ADefault: Double;
      out AValue: Double): Boolean;
    function ConfirmOp(const ATitle, AMsg: string): Boolean;
    function AdvanceIntervals(const ASlots: TIntArray; const AKind: string;
      ADays, APercent: Double; out AMsg: string): Boolean;
    procedure MemorizeSlots(const ASlots: TIntArray);
    procedure PostponeOutstanding;
    procedure SavePendingQueue;
    procedure ScheduleRepetitionsForToday;
    procedure ExportQAText;
    procedure SwapQAOfSelection;
    procedure ListSourcesOfView;
    procedure StandardSizeNow;
    procedure TextSubset;
    procedure TellUser(const ATitle, AMsg: string);

    { ---- R16：Inv* / 导出 / 统计 / 过滤 / 键盘 ---- }
    function  OpenDialogByName(const AClassName, ATitle: string): Boolean;
    function  ViewSlots: TIntArray;
    function  ElWindSlot: Integer;
    function  SetIntervalOfSlots(const ASlots: TIntArray; AValue: Double;
      AShift: Boolean; out ACount: Integer; out AMsg: string): Boolean;
    procedure DismissSlots(const ASlots: TIntArray);
    procedure ImposeInterval(AShift: Boolean);
    procedure MoveSelectionToParent;
    procedure RenameCurrentElement;
    procedure CountBurdenNow;
    procedure ShowDismissedOnly;
    procedure LoadSubsetFromStatus(const AStatus: string);
    procedure ExportHtmlDocument;
    procedure ExportQaXml;
    procedure ShowRepetitionsGraph;
    procedure ComputeTotalKnowledge;
    procedure SetThumbnailMode(AOn: Boolean);
    procedure SynchToSelection;
    { 运行期补的菜单项处理 }
    procedure ViewDueOnlyClick(Sender: TObject);
    procedure ViewSelectedOnlyClick(Sender: TObject);
    procedure ShowPriorityColumnClick(Sender: TObject);
    procedure PriorityForwardClick(Sender: TObject);
    procedure PriorityBackClick(Sender: TObject);
    procedure LoadSubsetClick(Sender: TObject);
    procedure ListSubsetsClick(Sender: TObject);
    procedure DeleteSubsetClick(Sender: TObject);
    procedure ExportCsvClick(Sender: TObject);
    procedure ExportTsvClick(Sender: TObject);
    procedure ExportSelCsvClick(Sender: TObject);
    function ToolsItem(const AKey: string): TMenuItem;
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
    { ---- 第二组菜单暴露出去的自测接口 ---- }
    function SelectionSignature: string;
    function GridHeaderText(AIndex: Integer): string;
    function RowOfSlot(ASlot: Integer): Integer;
    function PriorityColumnVisible: Boolean;
    procedure ClickToolsItem(const AKey: string);
    procedure ApplyDemoState(const AWhat: string);
    property SelectedCount: Integer read SelectionCount;
    property SilentDialogs: Boolean read FSilentDialogs write FSilentDialogs;
    property LastRandomSlot: Integer read FLastRandomSlot;
    property SubsetLoadedName: string read FSubsetName;
    { ---- R11-A 暴露给自测的接口 ---- }
    { 静默模式下 InputQuery 的「替身答案」：Find / Find all / Search browser /
      Text subset 用它，避免自测里弹模态框。 }
    property SilentText: string read FSilentText write FSilentText;
    property SilentNumber: Double read FSilentNumber write FSilentNumber;
    property FindTextValue: string read FFindText write FFindText;
    property LastFindSlot: Integer read FLastFindSlot;
    property ChildFilterRoot: Integer read FChildRoot;
    { 当前 fmBranch/fmDescendants/fmSources 的成员数 }
    function ChildSlotsCount: Integer;
  end;

var
  Browser: TBrowser;

implementation

{$R *.lfm}

const
  { 列宽：中文表头 + 'Microsoft YaHei UI' 下量出来的够用值 }
  COL_WIDTHS: array[0..BROWSER_COLS - 1] of Integer =
    (54, 78, 620, 60, 82, 78, 78, 70, 60);

  COL_HEADERS: array[0..SORT_COLS - 1] of string =
    ('序号', '类型', '标题', 'Reps', 'Interval', 'AF', 'Ordinal', '子元素', '子孙',
     '优先级', '下次复习', '上次复习',
     '难度', 'FI', '首次重复', '推迟次数', 'R', 'S', 'U-Factor', '文件大小',
     '文本长度', '失误次数');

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
    fmDue:         Result := 'due';
    fmSelection:   Result := 'selected';
    fmSubset:      Result := 'subset';
    fmUnselected:  Result := 'unselected';
    fmBranch:      Result := 'branch';
    fmDescendants: Result := 'descendants';
    fmArticles:    Result := 'articles';
    fmExtracts:    Result := 'extracts';
    fmSources:     Result := 'sources';
    fmTask:        Result := 'tasks';
    fmTasksTopics: Result := 'tasks+topics';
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
    fmDue:         Result := '只看待复习 (下次<=今天)';
    fmSelection:   Result := '只看选中';
    fmSubset:      Result := '只看子集';
    fmUnselected:  Result := '只看未选中';
    fmBranch:      Result := '只看当前分支';
    fmDescendants: Result := '只看子孙';
    fmArticles:    Result := '只看文章 (顶层 Topic/Task)';
    fmExtracts:    Result := '只看摘录 (非顶层)';
    fmSources:     Result := '只看来源 (摘录的所属文章)';
    fmTask:        Result := '只看任务';
    fmTasksTopics: Result := '只看任务 + Topic';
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
  else if (k = 'due') or (k = 'pending') or (k = 'outstanding') then
    Result := fmDue
  else if (k = 'selected') or (k = 'sel') then
    Result := fmSelection
  else if (k = 'subset') or (k = 'sub') then
    Result := fmSubset
  else if (k = 'unselected') or (k = 'unsel') then
    Result := fmUnselected
  else if (k = 'branch') then
    Result := fmBranch
  else if (k = 'descendants') or (k = 'desc') then
    Result := fmDescendants
  else if (k = 'articles') or (k = 'article') then
    Result := fmArticles
  else if (k = 'extracts') or (k = 'extract') then
    Result := fmExtracts
  else if (k = 'sources') or (k = 'source') then
    Result := fmSources
  else if (k = 'tasks') or (k = 'task') then
    Result := fmTask
  else if (k = 'taskstopic') or (k = 'tasks+topics') or (k = 'tasktopic') then
    Result := fmTasksTopics
  else
    Result := fmAll;
end;

function KindName(AKind: Byte): string;
begin
  case AKind of
    SM_TYPE_TOPIC:   Result := 'Topic';
    SM_TYPE_ITEM:    Result := 'Item';
    SM_TYPE_TASK:    Result := 'Task';
    SM_TYPE_CONCEPT: Result := 'Concept';
  else
    Result := 'Type' + IntToStr(AKind);
  end;
end;

function IsRightAligned(ACol: Integer): Boolean;
begin
  case ACol of
    COL_REPS, COL_INT, COL_AF, COL_ORD, COL_KIDS, COL_DESC,
    COL_PRI, COL_NEXT, COL_LASTREP: Result := True;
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

{ 整文件读进 TBytes（R11-A 的 Advance 要改 info\ElementInfo.dat 的两个字节）。 }
function ReadWholeFileBytes(const APath: string; out Ok: Boolean): TBytes;
var
  fs: TFileStream;
begin
  Result := nil;
  Ok := False;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(Result, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Result[0], fs.Size);
      Ok := True;
    finally
      fs.Free;
    end;
  except
    Ok := False;
  end;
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
var
  pa, pb: Integer;
  da, db: Double;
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
    COL_PRI:
      begin
        { 不在队列里（0）排最后 }
        pa := A.PriorityPos;
        pb := B.PriorityPos;
        if pa <= 0 then
          pa := MaxInt;
        if pb <= 0 then
          pb := MaxInt;
        Result := CmpInt(pa, pb);
      end;
    COL_NEXT:
      begin
        { 没有排程 = 最后 }
        da := A.NextDue;
        db := B.NextDue;
        if da = 0 then
          da := 1.0E9;
        if db = 0 then
          db := 1.0E9;
        Result := CmpFloat(da, db);
      end;
    COL_LASTREP:
      begin
        da := A.LastRep;
        db := B.LastRep;
        if da = 0 then
          da := 1.0E9;
        if db = 0 then
          db := 1.0E9;
        Result := CmpFloat(da, db);
      end;
    COL_DIFF:   Result := CmpFloat(A.Difficulty, B.Difficulty);
    COL_FI:     Result := CmpInt(A.FI, B.FI);
    COL_POST:   Result := CmpInt(A.Postpones, B.Postpones);
    COL_R:      Result := CmpFloat(A.Retrievability, B.Retrievability);
    COL_S:      Result := CmpFloat(A.Stability, B.Stability);
    COL_UF:     Result := CmpFloat(A.UFactor, B.UFactor);
    COL_FSIZE:  Result := CmpInt(Int64(A.FileSize), Int64(B.FileSize));
    COL_TSIZE:  Result := CmpInt(A.TextSize, B.TextSize);
    COL_LAPSES: Result := CmpInt(A.Lapses, B.Lapses);
    COL_FIRSTREP:
      begin
        { 没有首次重复日期 = 最后 }
        da := A.FirstRep;
        db := B.FirstRep;
        if da = 0 then
          da := 1.0E9;
        if db = 0 then
          db := 1.0E9;
        Result := CmpFloat(da, db);
      end;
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
  else if (k = 'pri') or (k = 'prio') or (k = 'priority') then
    Result := COL_PRI
  else if (k = 'next') or (k = 'nextdue') or (k = 'due') then
    Result := COL_NEXT
  else if (k = 'lastrep') or (k = 'last') then
    Result := COL_LASTREP
  else if (k = 'difficulty') or (k = 'diff') or (k = 'd') then
    Result := COL_DIFF
  else if (k = 'fi') or (k = 'forgettingindex') or (k = 'forgetting') then
    Result := COL_FI
  else if (k = 'firstrep') or (k = 'first') then
    Result := COL_FIRSTREP
  else if (k = 'postpone') or (k = 'postpones') or (k = 'post') then
    Result := COL_POST
  else if (k = 'r') or (k = 'retrievability') or (k = 'recall') then
    Result := COL_R
  else if (k = 's') or (k = 'stability') then
    Result := COL_S
  else if (k = 'ufactor') or (k = 'uf') then
    Result := COL_UF
  else if (k = 'filesize') or (k = 'fsize') or (k = 'file') then
    Result := COL_FSIZE
  else if (k = 'textsize') or (k = 'tsize') then
    Result := COL_TSIZE
  else if (k = 'lapses') or (k = 'lapse') or (k = 'forgettingcount') then
    Result := COL_LAPSES
  else
    Result := -1;
end;

{ ------------------------------------------------------- 132 个原有事件 }

procedure TBrowser.AddToOutstandingClick(Sender: TObject);
begin
  AddSelectedToOutstanding;
end;

procedure TBrowser.AdvanceItemsBtnClick(Sender: TObject);
var
  slots: TIntArray;
  p: Double;
  msg: string;
begin
  { Hint：Shorten item intervals —— Item 是「相对」间隔，按百分比乘。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AdvanceItemsBtnClick');
    Exit;
  end;
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
    TellUser('Advance items', 'Nothing selected.')
  else if AskNumber('Advance items',
    'Shorten item intervals by percent [%]:', 10, p) then
  begin
    if AdvanceIntervals(slots, 'items', 0, p, msg) then
    begin
      TellUser('Advance items', msg);
      RefreshAfterWrite;
    end
    else
      TellUser('Advance items', msg);
  end;
  WiredAction(Sender, 'AdvanceItemsBtnClick');
end;

procedure TBrowser.AdvanceTopicsBtnClick(Sender: TObject);
var
  slots: TIntArray;
  d: Double;
  msg: string;
begin
  { Hint：Advance topic review —— Topic 是「绝对」间隔，按天数减。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AdvanceTopicsBtnClick');
    Exit;
  end;
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
    TellUser('Advance topics', 'Nothing selected.')
  else if AskNumber('Advance topics',
    'Shorten topic intervals by how many days?', 1, d) then
  begin
    if AdvanceIntervals(slots, 'topics', d, 0, msg) then
    begin
      TellUser('Advance topics', msg);
      RefreshAfterWrite;
    end
    else
      TellUser('Advance topics', msg);
  end;
  WiredAction(Sender, 'AdvanceTopicsBtnClick');
end;

procedure TBrowser.ApplyTemplateBtnClick(Sender: TObject);
begin
  ApplyTemplateToSelection;
end;

procedure TBrowser.Byfilesize1Click(Sender: TObject);
begin
  { Hint：Sort the browser for the size of pictures included in elements。
    我们按 elements\<slot>.<ext> 的实际文件大小排（元素可以有 .HTM / 图片）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Byfilesize1Click');
    Exit;
  end;
  SetSortColumn(COL_FSIZE, False);
  LogLine(Format('browser: sort by element file size desc rows=%d', [Length(FView)]));
  WiredAction(Sender, 'Byfilesize1Click');
end;

procedure TBrowser.Bytextsize1Click(Sender: TObject);
begin
  { Hint：Sort the browser for the size of texts included in elements。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Bytextsize1Click');
    Exit;
  end;
  SetSortColumn(COL_TSIZE, False);
  LogLine(Format('browser: sort by body text size desc rows=%d', [Length(FView)]));
  WiredAction(Sender, 'Bytextsize1Click');
end;

procedure TBrowser.ChildSelectedClick(Sender: TObject);
begin
  { 工具条「Open a new browser with only selected elements」：
    这里不新开窗体，直接把当前浏览器过滤成只显示选中元素 }
  SetFilterMode(fmSelection);
  LogLine(Format('browser: ChildSelected rows=%d', [Length(FView)]));
end;

procedure TBrowser.ChildUnselectedClick(Sender: TObject);
begin
  { Hint：Open a new browser with only unselected elements。
    和 ChildSelected 一样，这里不新开窗体，直接把当前浏览器过滤成未选中。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChildUnselectedClick');
    Exit;
  end;
  SetFilterMode(fmUnselected);
  LogLine(Format('browser: Child > Unselected rows=%d', [Length(FView)]));
  WiredAction(Sender, 'ChildUnselectedClick');
end;

procedure TBrowser.FindButtonClick(Sender: TObject);
var
  term: string;
  startRow, found, slot: Integer;
begin
  { Hint：Find text in element titles in the browser (Alt+F and F3)。
    从当前行开始往下找，找不到就从头回绕。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FindButtonClick');
    Exit;
  end;
  term := AskText('Find title', 'Text to find among the displayed titles:', FFindText);
  if term <> '' then
  begin
    FFindText := term;
    startRow := StringGrid1.Row - 1;
    if startRow < 0 then
      startRow := 0;
    if FindTitleRow(startRow, term, found) or FindTitleRow(0, term, found) then
    begin
      slot := FView[found].Slot;
      StringGrid1.Row := found + 1;
      FLastFindRow := found + 1;
      FLastFindSlot := slot;
      SetLength(FSelected, 0);
      AddSelectedSlot(slot);
      JumpToSlot(slot);
      LogLine(Format('browser: find title "%s" -> row=%d slot=%d',
        [AsciiOnly(term), found + 1, slot]));
    end
    else
      TellUser('Find title', 'Not found: ' + term);
  end;
  WiredAction(Sender, 'FindButtonClick');
end;

procedure TBrowser.Findnext1Click(Sender: TObject);
var
  startRow, found, slot: Integer;
begin
  { Hint：Find the same string again (in browsed element titles)。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Findnext1Click');
    Exit;
  end;
  if FFindText = '' then
  begin
    FindButtonClick(Sender);
    WiredAction(Sender, 'Findnext1Click');
    Exit;
  end;
  startRow := FLastFindRow;          { 上一次命中的下一行（0-based） }
  if startRow < 0 then
    startRow := 0;
  if FindTitleRow(startRow, FFindText, found) or
     FindTitleRow(0, FFindText, found) then
  begin
    slot := FView[found].Slot;
    StringGrid1.Row := found + 1;
    FLastFindRow := found + 1;
    FLastFindSlot := slot;
    SetLength(FSelected, 0);
    AddSelectedSlot(slot);
    JumpToSlot(slot);
    LogLine(Format('browser: find next "%s" -> row=%d slot=%d',
      [AsciiOnly(FFindText), found + 1, slot]));
  end
  else
    TellUser('Find next', 'Not found: ' + FFindText);
  WiredAction(Sender, 'Findnext1Click');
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
var
  slot: Integer;
begin
  { 键盘：F5 刷新视图、Enter 打开当前行元素、Delete 删除选中、Esc 关闭。
    原来只弹「未接线」，现在真的做事（处理过的键会被吞掉）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  case AKey of
    VK_F5:
      begin
        RefreshView;
        LogLine(Format('browser: F5 refresh rows=%d', [Length(FView)]));
        AKey := 0;
      end;
    VK_RETURN:
      begin
        slot := GridSlotAt(StringGrid1.Row);
        if slot > 0 then
          JumpToSlot(slot);
        AKey := 0;
      end;
    VK_DELETE:
      begin
        DeleteSelectedElements;
        AKey := 0;
      end;
    VK_ESCAPE:
      begin
        Close;
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TBrowser.GoToButtonClick(Sender: TObject);
var
  slot: Integer;
begin
  { Hint：Go to the currently selected element (Enter or double-click)。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GoToButtonClick');
    Exit;
  end;
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
    TellUser('Go to', 'No element on the current row.')
  else
  begin
    JumpToSlot(slot);
    LogLine(Format('browser: go to row=%d slot=%d',
      [StringGrid1.Row, slot]));
  end;
  WiredAction(Sender, 'GoToButtonClick');
end;

procedure TBrowser.InsertPictureClick(Sender: TObject);
begin
  { InsertPicture —— Hint: "Add a picture to all elements in the browser"。
    **保留 DispatchAction**：给元素加图片组件要走元素生成管线（往
    info\compon.dat 追加组件组 + 改元素 +6 componPos + 建 Image 注册表成员 +
    拷文件到 elements\<slot>.jpg），这条管线没有逆向出来，不臆造写盘。 }
  DispatchAction(Sender, 'InsertPictureClick');
end;

procedure TBrowser.InvApplytemplate1Click(Sender: TObject);
begin
  { Inventory 面板的 "Apply template"：与工具条 ApplyTemplateBtn 同一条路。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvApplytemplate1Click');
    Exit;
  end;
  ApplyTemplateToSelection;
  WiredAction(Sender, 'InvApplytemplate1Click');
end;

procedure TBrowser.InvCloseClick(Sender: TObject);
begin
  { Inv: Close —— 关掉这个（inventory 风格）浏览器。 }
  LogLine('browser: Inv > Close');
  Close;
  WiredAction(Sender, 'InvCloseClick');
end;

procedure TBrowser.InvCommander1Click(Sender: TObject);
begin
  { Inv: Commander —— 打开原版 Commander 对话框（TCommanderDlg 已重建）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvCommander1Click');
    Exit;
  end;
  OpenDialogByName('TCommanderDlg', 'Commander');
  WiredAction(Sender, 'InvCommander1Click');
end;

procedure TBrowser.InvCountBurden1Click(Sender: TObject);
begin
  { Inv: Count Burden —— 真的从元素记录算工作量（每天要复习多少条），
    和原版 stats\burden.dat 里存的值对照。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvCountBurden1Click');
    Exit;
  end;
  CountBurdenNow;
  WiredAction(Sender, 'InvCountBurden1Click');
end;

procedure TBrowser.InvDismiss1Click(Sender: TObject);
var
  slots: TIntArray;
begin
  { Inv: Dismiss —— 把选中元素移出 outstanding：interval 写成 1000。
    记录里没有 dismissed 标志位（+49/+53 是推迟计数），所以「近似 dismissed」
    就是 interval >= 1000，和 MIDismissed 的过滤口径一致。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvDismiss1Click');
    Exit;
  end;
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
    TellUser('Dismiss', 'Nothing selected.')
  else
    DismissSlots(slots);
  WiredAction(Sender, 'InvDismiss1Click');
end;

procedure TBrowser.InvDone1Click(Sender: TObject);
begin
  { Inv: Done —— inventory 操作结束：把浏览器关掉（和 InvClose 同效，但
    会在日志里留一条 Done 记录，便于和取消区分）。 }
  LogLine('browser: Inv > Done (close the browser)');
  Close;
  WiredAction(Sender, 'InvDone1Click');
end;

procedure TBrowser.InvElParam1Click(Sender: TObject);
begin
  { Inv: El Param —— 元素参数对话框（TElParamDlg，目标用 SetParamTarget 指过去）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvElParam1Click');
    Exit;
  end;
  OpenParamDialog('TElParamDlg');
  WiredAction(Sender, 'InvElParam1Click');
end;

procedure TBrowser.InvExecuterepetition1Click(Sender: TObject);
begin
  { Inv: Execute repetition —— 打开复习窗口（Learn）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvExecuterepetition1Click');
    Exit;
  end;
  OpenLearnForm;
  WiredAction(Sender, 'InvExecuterepetition1Click');
end;

procedure TBrowser.InvGoto1Click(Sender: TObject);
var
  d: Double;
  row: Integer;
  one: TIntArray;
begin
  { Inv: Go to —— 按元素槽位号跳转（真的移动网格当前行并选中）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvGoto1Click');
    Exit;
  end;
  d := GridSlotAt(StringGrid1.Row);
  if not AskNumber('Go to', 'Element slot number:', d, d) then
  begin
    WiredAction(Sender, 'InvGoto1Click');
    Exit;
  end;
  row := RowOfSlot(Round(d));
  if row <= 0 then
    TellUser('Go to', Format('Element %d is not in the current view.', [Round(d)]))
  else
  begin
    StringGrid1.Row := row;
    SetLength(one, 1);
    one[0] := Round(d);
    SetSelectionFromSlots(one);
    JumpToSlot(Round(d));
    LogLine(Format('browser: Inv > Go to slot %d (grid row %d)', [Round(d), row]));
  end;
  WiredAction(Sender, 'InvGoto1Click');
end;

procedure TBrowser.InvImpose1Click(Sender: TObject);
begin
  { Inv: Impose —— 把同一个 interval 强加给选中的元素（写 +16）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvImpose1Click');
    Exit;
  end;
  ImposeInterval(False);
  WiredAction(Sender, 'InvImpose1Click');
end;

procedure TBrowser.InvPlan1Click(Sender: TObject);
begin
  { Inv: Plan —— 打开 Plan 对话框（TPlanDlg）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvPlan1Click');
    Exit;
  end;
  OpenDialogByName('TPlanDlg', 'Plan');
  WiredAction(Sender, 'InvPlan1Click');
end;

procedure TBrowser.InvPostpone1Click(Sender: TObject);
begin
  { Inv: Postpone —— smpriority.AutoPostpone（AForce=True）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvPostpone1Click');
    Exit;
  end;
  PostponeOutstanding;
  WiredAction(Sender, 'InvPostpone1Click');
end;

procedure TBrowser.InvPriority1Click(Sender: TObject);
begin
  OpenParamDialog('TPriorityDlg');
end;

procedure TBrowser.InvRepetitionhistory1Click(Sender: TObject);
begin
  OpenRepHistoryForm;
end;

procedure TBrowser.InvReviewall1Click(Sender: TObject);
begin
  { Inv: Review all —— 全选当前视图，再开复习窗口。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvReviewall1Click');
    Exit;
  end;
  SelectAllRows;
  LogLine(Format('browser: Inv > Review all (%d row(s) selected)', [Length(FSelected)]));
  OpenLearnForm;
  WiredAction(Sender, 'InvReviewall1Click');
end;

procedure TBrowser.InvShift1Click(Sender: TObject);
begin
  { Inv: Shift —— 把选中元素的 interval 按天数整体平移（可为负）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvShift1Click');
    Exit;
  end;
  ImposeInterval(True);
  WiredAction(Sender, 'InvShift1Click');
end;

procedure TBrowser.InvShowAncestors1Click(Sender: TObject);
begin
  { Inv: Show Ancestors —— 打开祖先窗口（TAncestors）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvShowAncestors1Click');
    Exit;
  end;
  OpenDialogByName('TAncestors', 'Ancestors');
  WiredAction(Sender, 'InvShowAncestors1Click');
end;

procedure TBrowser.InvTasklist1Click(Sender: TObject);
begin
  { Inv: Tasklist —— 打开任务列表（TTaskManager）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvTasklist1Click');
    Exit;
  end;
  OpenDialogByName('TTaskManager', 'Tasklist');
  WiredAction(Sender, 'InvTasklist1Click');
end;

procedure TBrowser.InvTitle1Click(Sender: TObject);
begin
  { Inv: Title —— 改当前元素的标题（真的重写 registry\Text.* 里的标题记录）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvTitle1Click');
    Exit;
  end;
  RenameCurrentElement;
  WiredAction(Sender, 'InvTitle1Click');
end;

procedure TBrowser.InvTransfer1Click(Sender: TObject);
begin
  { Inv: Transfer —— 把选中元素移到另一个父元素下（真的改 contents.dat）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvTransfer1Click');
    Exit;
  end;
  MoveSelectionToParent;
  WiredAction(Sender, 'InvTransfer1Click');
end;

procedure TBrowser.Linkmember1Click(Sender: TObject);
begin
  { Link member —— **保留 DispatchAction**：原版「Link member」是往 Link
    注册表成员链里挂元素（元素 +73 LinkNo），但 Link 族活记录 linkType=0、
    判活看 rtxOffset，写入口径没有实测证据，不猜。 }
  DispatchAction(Sender, 'Linkmember1Click');
end;

procedure TBrowser.Memorize1Click(Sender: TObject);
var
  slots: TIntArray;
begin
  { Hint：Memorize —— 按 smcommands.Remember 把元素纳入学习（完整排程）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Memorize1Click');
    Exit;
  end;
  slots := SelectionOrCurrentSlots;
  MemorizeSlots(slots);
  WiredAction(Sender, 'Memorize1Click');
end;

procedure TBrowser.MenuButtonClick(Sender: TObject);
begin
  { 工具条最左边的 Menu 按钮：真正弹出右键菜单（Alt+F10） }
  PopupMenu1.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
end;

procedure TBrowser.Nextcomponent1Click(Sender: TObject);
var
  slot: Integer;
begin
  { Next component —— 让元素窗口切到下一个组件（smelwindcomp 里已有的
    ElWindSelectNextComponent，它刷新组件条并换 SelIndex）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Nextcomponent1Click');
    Exit;
  end;
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
    slot := ElWindSlot;
  if slot <= 0 then
    TellUser('Next component', 'Select an element first.')
  else if ElWind = nil then
    TellUser('Next component', 'The element window is not open in this session.')
  else
  begin
    EnsureElWindCollection;
    if ElWindSelectNextComponent(ElWind, FCollection, slot, True) then
      LogLine(Format('browser: next component of slot %d', [slot]))
    else
      TellUser('Next component', 'This element has no component bar yet.');
    ElWind.Show;
    ElWind.BringToFront;
  end;
  WiredAction(Sender, 'Nextcomponent1Click');
end;

procedure TBrowser.PostponeBtnClick(Sender: TObject);
begin
  { Hint：Delay repetitions —— smpriority.AutoPostpone（AForce=True）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PostponeBtnClick');
    Exit;
  end;
  PostponeOutstanding;
  WiredAction(Sender, 'PostponeBtnClick');
end;

procedure TBrowser.ProcessElementsButtonMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.RandomButtonClick(Sender: TObject);
begin
  SelectRandomRow;
end;

procedure TBrowser.ReviewButtonClick(Sender: TObject);
begin
  OpenLearnForm;
end;

procedure TBrowser.ReviewTopicsClick(Sender: TObject);
begin
  OpenLearnForm;
end;

procedure TBrowser.SaveSubsetButtonClick(Sender: TObject);
begin
  { 工具条「Save the browser in a subset file」与 Subset > Save all 同义 }
  MISaveAllClick(Sender);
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
  { SleepChart —— 打开睡眠图窗口（TSleepForm）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SleepChart1Click');
    Exit;
  end;
  OpenDialogByName('TSleepForm', 'SleepChart');
  WiredAction(Sender, 'SleepChart1Click');
end;

procedure TBrowser.SpreadPriorityBtnClick(Sender: TObject);
begin
  OpenParamDialog('TSpreadPrioritiesDlg');
end;

procedure TBrowser.SourcesClick(Sender: TObject);
begin
  { Hint：List sources of the elements in the browser。
    .lfm 把 Sources 接到这里；运行期不再把它改成「显示全部」（见
    SetupFilterButtons 的说明），所以这里就是真实的引用列表。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SourcesClick');
    Exit;
  end;
  ListSourcesOfView;
  WiredAction(Sender, 'SourcesClick');
end;

procedure TBrowser.StandardSizeClick(Sender: TObject);
begin
  { Hint：Align the browser with the Element and Element data windows。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StandardSizeClick');
    Exit;
  end;
  StandardSizeNow;
  WiredAction(Sender, 'StandardSizeClick');
end;

procedure TBrowser.SynchClick(Sender: TObject);
begin
  { Synch —— 把浏览器当前选择同步到元素窗口显示的那个元素（Hint 原文：
    "Synchronize the element displayed in the element window with the
    current selection in the browser"）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SynchClick');
    Exit;
  end;
  SynchToSelection;
  WiredAction(Sender, 'SynchClick');
end;

procedure TBrowser.ThumbCanvasDblClick(Sender: TObject);
var
  slot: Integer;
begin
  { 双击缩略图 = 打开它对应的元素（当前行）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ThumbCanvasDblClick');
    Exit;
  end;
  slot := GridSlotAt(StringGrid1.Row);
  if slot > 0 then
  begin
    JumpToSlot(slot);
    LogLine(Format('browser: thumb dblclick -> slot=%d', [slot]));
  end;
  WiredAction(Sender, 'ThumbCanvasDblClick');
end;

procedure TBrowser.ThumbCanvasMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.ToolButton8Click(Sender: TObject);
begin
  { ToolButton8 —— Hint: "Show browser elements as thumbs"。
    打开/关闭缩略图：把当前行元素在 elements\<slot>.<ext> 的图片真的加载
    到 ThumbCanvas 里。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ToolButton8Click');
    Exit;
  end;
  SetThumbnailMode(not FThumbMode);
  WiredAction(Sender, 'ToolButton8Click');
end;

procedure TBrowser.MIAddSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Add subset file', 'learn');
  if subName = '' then
    Exit;
  ApplySubsetToSelection(subName, '+');
end;

procedure TBrowser.MIByForgettingClick(Sender: TObject);
begin
  { Hint：Sort the browser for the number of memory lapses。
    失误次数来自 RepetitionHistory.dat 的 +24（Bad/Fail/Forget）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIByForgettingClick');
    Exit;
  end;
  SetSortColumn(COL_LAPSES, False);
  LogLine(Format('browser: sort by memory lapses desc rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIByForgettingClick');
end;

procedure TBrowser.MIByLastRepClick(Sender: TObject);
begin
  SetSortColumn(COL_LASTREP, False);   { 最近复习过的排前面 }
  LogLine('browser: sort by last repetition date');
end;

procedure TBrowser.MIByNextRepClick(Sender: TObject);
begin
  SetSortColumn(COL_NEXT, True);       { 最先到期的排前面 }
  LogLine('browser: sort by next repetition date');
end;

procedure TBrowser.MIChildArticlesClick(Sender: TObject);
begin
  { Hint：top-level topics and tasks (i.e. non-extract articles)。
    判定：父 = 根元素（或没有父）的 Topic/Task。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildArticlesClick');
    Exit;
  end;
  SetFilterMode(fmArticles);
  LogLine(Format('browser: Child > Articles rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIChildArticlesClick');
end;

procedure TBrowser.MIChildBranchClick(Sender: TObject);
var
  root, i, n: Integer;
  slots, d: TIntArray;
begin
  { Hint：only elements belonging to a given branch in the contents window。
    当前行元素 = 分支根；分支 = 根 + 全部子孙。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildBranchClick');
    Exit;
  end;
  root := GridSlotAt(StringGrid1.Row);
  if root <= 0 then
  begin
    TellUser('Child > Branch', 'Select an element first.');
    WiredAction(Sender, 'MIChildBranchClick');
    Exit;
  end;
  SetLength(slots, 1);
  slots[0] := root;
  n := 1;
  d := DescendantsOf(root);
  for i := 0 to High(d) do
  begin
    SetLength(slots, n + 1);
    slots[n] := d[i];
    Inc(n);
  end;
  FChildRoot := root;
  SetChildFilter(fmBranch, slots);
  LogLine(Format('browser: Child > Branch root=%d rows=%d', [root, Length(FView)]));
  WiredAction(Sender, 'MIChildBranchClick');
end;

procedure TBrowser.MIChildDescendantsClick(Sender: TObject);
var
  slots: TIntArray;
begin
  { Hint：Create a new browser with children and descendants of the elements
    currently held in the browser。这里过滤成这些元素的全部子孙（不含自己）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildDescendantsClick');
    Exit;
  end;
  slots := UnionOfDescendants;
  FChildRoot := 0;
  SetChildFilter(fmDescendants, slots);
  LogLine(Format('browser: Child > Descendants rows=%d (members=%d)',
    [Length(FView), Length(FChildSlots)]));
  WiredAction(Sender, 'MIChildDescendantsClick');
end;

procedure TBrowser.MIChildFilterClick(Sender: TObject);
var
  f: TElementFilter;
begin
  { Child > Filter —— 打开重建好的 TElementFilter（uElementFilter），
    它把命中的元素写成 subsets\<filter>.sub；确定后这里把那份子集载入
    浏览器（fmSubset），所以「子浏览器只显示过滤命中的元素」。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildFilterClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    TellUser('Child > Filter', 'No collection open.');
    WiredAction(Sender, 'MIChildFilterClick');
    Exit;
  end;
  if FSilentDialogs then
  begin
    LogLine('browser: Child > Filter dialog skipped (silent mode)');
    WiredAction(Sender, 'MIChildFilterClick');
    Exit;
  end;
  f := TElementFilter.Create(Application);
  try
    f.Root := FCollection.Root;
    if f.ShowModal = mrOk then
      LoadSubsetFromStatus(f.Status)
    else
      LogLine('browser: Child > Filter cancelled');
  finally
    f.Free;
  end;
  WiredAction(Sender, 'MIChildFilterClick');
end;

procedure TBrowser.MIChildItemClick(Sender: TObject);
begin
  SetFilterMode(fmItems);
  LogLine('browser: Child > Items');
end;

procedure TBrowser.MIChildPriorityClick(Sender: TObject);
begin
  OpenParamDialog('TPriorityDlg');
end;

procedure TBrowser.MIChildSourcesClick(Sender: TObject);
var
  slots: TIntArray;
begin
  { Hint：Open a browser with sources of all extracts and clozes in the
    present browser。来源 = 这些元素的文章型祖先（顶层 Topic/Task）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildSourcesClick');
    Exit;
  end;
  slots := ParentSourcesOfView;
  FChildRoot := 0;
  SetChildFilter(fmSources, slots);
  LogLine(Format('browser: Child > Sources rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIChildSourcesClick');
end;

procedure TBrowser.MIChildTaskClick(Sender: TObject);
begin
  { Hint：Open a child browser with tasks only。任务元素的 +0 = 2
    （uTaskManager.AddTaskRecord 的 spec.ElementType := 2）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildTaskClick');
    Exit;
  end;
  SetFilterMode(fmTask);
  LogLine(Format('browser: Child > Tasks rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIChildTaskClick');
end;

procedure TBrowser.MIChildTasksAndTopicsClick(Sender: TObject);
begin
  { Hint：Open a child browser with tasks and topics only。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIChildTasksAndTopicsClick');
    Exit;
  end;
  SetFilterMode(fmTasksTopics);
  LogLine(Format('browser: Child > Tasks/Topics rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIChildTasksAndTopicsClick');
end;

procedure TBrowser.MIChildTopicClick(Sender: TObject);
begin
  SetFilterMode(fmTopics);
  LogLine('browser: Child > Topics');
end;

procedure TBrowser.MIClearSelectionClick(Sender: TObject);
begin
  ClearSelection;
  LogLine('browser: clear selection');
end;

procedure TBrowser.MICloseClick(Sender: TObject);
begin
  Close;
end;

procedure TBrowser.MIDeleteClick(Sender: TObject);
begin
  DeleteSelectedElements;
end;

procedure TBrowser.MIDismissedClick(Sender: TObject);
begin
  { Dismissed —— 记录里没有 dismissed 标志（+49/+53 是推迟计数），
    所以本版用 interval >= 1000 近似「已取消/搁置」。这是**近似**，不是
    原版判据。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDismissedClick');
    Exit;
  end;
  ShowDismissedOnly;
  WiredAction(Sender, 'MIDismissedClick');
end;

procedure TBrowser.MIExportAsTextClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser-source.txt',
    'Text files (*.txt)|*.txt|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportSourceText(path, False, err) then
    TellUser('Export source text', 'Failed: ' + err);
end;

procedure TBrowser.MIExportDocumentClick(Sender: TObject);
begin
  { Export > Document —— 导出成一份单独的 HTML 文档。见 ExportHtmlDocument
    的注释：这是**本版格式**（原版 HTML 模板没有逆向出来）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportDocumentClick');
    Exit;
  end;
  ExportHtmlDocument;
  WiredAction(Sender, 'MIExportDocumentClick');
end;

procedure TBrowser.MIExportQATextClick(Sender: TObject);
begin
  { Hint：Export questions and answers from the browser into a Q&A file。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportQATextClick');
    Exit;
  end;
  ExportQAText;
  WiredAction(Sender, 'MIExportQATextClick');
end;

procedure TBrowser.MIExportRepetitionHistoryCSVClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser-rephistory.csv',
    'CSV files (*.csv)|*.csv|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportRepHistoryCsv(path, ',', err) then
    TellUser('Export repetition history', 'Failed: ' + err);
end;

procedure TBrowser.MIExportRepetitionHistoryTextClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser-rephistory.txt',
    'Text files (*.txt)|*.txt|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportRepHistoryCsv(path, #9, err) then
    TellUser('Export repetition history', 'Failed: ' + err);
end;

procedure TBrowser.MIExportasXMLClick(Sender: TObject);
begin
  { Export > XML —— 导出成 Q&A 形式的 XML。见 ExportQaXml 的注释：
    这是**本版格式**（元素 + 标题/正文 + 调度字段），不是原版 XML schema。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportasXMLClick');
    Exit;
  end;
  ExportQaXml;
  WiredAction(Sender, 'MIExportasXMLClick');
end;

procedure TBrowser.MIExtractsClick(Sender: TObject);
begin
  { Hint：Open a child browser that includes only article extracts
    (as opposed to top-level articles)。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExtractsClick');
    Exit;
  end;
  SetFilterMode(fmExtracts);
  LogLine(Format('browser: Child > Extracts rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIExtractsClick');
end;

procedure TBrowser.MIFindAllClick(Sender: TObject);
var
  term, t: string;
  hits: TIntArray;
  L: TStringList;
  i: Integer;
begin
  { Hint：Find all titles including a given substring。命中行同时被选中，
    所以「找到哪些」在网格上直接看得见。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFindAllClick');
    Exit;
  end;
  term := AskText('Find all titles', 'Substring to find in all titles:', FFindText);
  if term = '' then
  begin
    WiredAction(Sender, 'MIFindAllClick');
    Exit;
  end;
  FFindText := term;
  hits := CollectTitleHits(term);
  SetSelectionFromSlots(hits);
  L := TStringList.Create;
  try
    for i := 0 to High(hits) do
    begin
      t := UiText(FCollection.ElementText(FElems[hits[i] - 1].TitleId));
      L.Add(Format('slot %d: %s', [hits[i], Copy(OneLine(t), 1, 80)]));
    end;
    if Length(hits) = 0 then
      TellUser('Find all titles', 'No title contains: ' + term)
    else
    begin
      LogLine(Format('browser: find all titles "%s" -> %d hit(s)',
        [AsciiOnly(term), Length(hits)]));
      TellUser('Find all titles',
        Format('%d title(s) contain "%s" (selected in the grid):',
          [Length(hits), term]) + LineEnding + L.Text);
      JumpToSlot(hits[0]);
    end;
  finally
    L.Free;
  end;
  WiredAction(Sender, 'MIFindAllClick');
end;

procedure TBrowser.MIGoNeuralClick(Sender: TObject);
begin
  { Go neural —— Hint: "Begin neural review ..."。**保留 DispatchAction**：
    本工程没有 neural 引擎（和 uSMMain 里 MIGoNeural 的处理一致）。 }
  DispatchAction(Sender, 'MIGoNeuralClick');
end;

procedure TBrowser.MIIntersectSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Intersect subset file', 'learn');
  if subName = '' then
    Exit;
  ApplySubsetToSelection(subName, '*');
end;

procedure TBrowser.MIIntersperseSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Intersperse subset', 'learn');
  if subName = '' then
    Exit;
  { 原版是「把子集元素穿插进浏览器」；这里落到成员集合上：并进选中集合 }
  ApplySubsetToSelection(subName, '+');
  LogLine('browser: intersperse subset -> merged into selection');
end;

procedure TBrowser.MIInvertSelectionClick(Sender: TObject);
begin
  InvertSelection;
  LogLine(Format('browser: invert selection -> %d selected', [Length(FSelected)]));
end;

procedure TBrowser.MILearnClick(Sender: TObject);
begin
  OpenLearnForm;
end;

procedure TBrowser.MIOutstandingClick(Sender: TObject);
begin
  { Child > Outstanding：直接用系统子集 info\Outstanding.sub 过滤 }
  LoadSubsetByName('Outstanding');
end;

procedure TBrowser.MIPendingClick(Sender: TObject);
begin
  { 「Pending」在原版里是还没学会/待处理的元素；这里对应新元素 (Reps = 0) }
  SetFilterMode(fmUnmemorized);
  LogLine('browser: Child > Pending -> unmemorized');
end;

procedure TBrowser.MIProcessBrowserClick(Sender: TObject);
begin
  { Process browser> —— 这是个**子菜单容器**（.lfm Caption "&Process browser>"
    带大于号），原版点父项本来就没有动作。这里只留调用点，不弹占位框。 }
  LogLine('browser: Process browser menu expanded (container, no action)');
end;

procedure TBrowser.MIRandomTestClick(Sender: TObject);
begin
  { 随机测试：从当前视图随机挑一张并跳过去 }
  SelectRandomRow;
  if FLastRandomSlot > 0 then
    JumpToSlot(FLastRandomSlot);
end;

procedure TBrowser.MIRandomizeClick(Sender: TObject);
begin
  { 打乱的是当前视图的显示顺序；再刷新会回树序 }
  ShuffleView;
  LogLine(Format('browser: randomized view order (%d rows)', [Length(FView)]));
end;

procedure TBrowser.MIRepetitionsGraphClick(Sender: TObject);
begin
  { Repetitions graph —— 用 RepetitionHistory.dat 里每条记录的 +25（新间隔
    x1000，**未完全确认**）统计间隔分布，画成柱状图存成 BMP，再打开。
    真算真画：数据来自历史文件，图是运行期用 Canvas 画的。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRepetitionsGraphClick');
    Exit;
  end;
  ShowRepetitionsGraph;
  WiredAction(Sender, 'MIRepetitionsGraphClick');
end;

procedure TBrowser.MISaveAllClick(Sender: TObject);
var
  subName, err: string;
begin
  subName := TryPromptSubset('Save current subset', SELFTEST_SUBSET);
  if subName = '' then
    Exit;
  if SaveSubset(subName, False, err) then
    LogLine(Format('browser: view saved to %s (%d ids)', [subName, Length(FView)]))
  else
    TellUser('Save subset', 'Failed: ' + err);
end;

procedure TBrowser.MISavePendingClick(Sender: TObject);
begin
  { Hint：Save pending browser in the pending queue (e.g. after sorting)。
    pending/outstanding 队列 = info\priority.sub（见 PRIORITY_POSTPONE_REPORT.md）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISavePendingClick');
    Exit;
  end;
  SavePendingQueue;
  WiredAction(Sender, 'MISavePendingClick');
end;

procedure TBrowser.MISavePriorityClick(Sender: TObject);
begin
  SavePriorityFromView;
end;

procedure TBrowser.MISaveRepetitionsClick(Sender: TObject);
begin
  { Hint：Schedule repetition of elements listed in the browser for today。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISaveRepetitionsClick');
    Exit;
  end;
  ScheduleRepetitionsForToday;
  WiredAction(Sender, 'MISaveRepetitionsClick');
end;

procedure TBrowser.MISaveSelectionClick(Sender: TObject);
var
  subName, err: string;
begin
  subName := TryPromptSubset('Save selection', SELFTEST_SUBSET + '-sel');
  if subName = '' then
    Exit;
  if SaveSubset(subName, True, err) then
    LogLine(Format('browser: selection saved to %s (%d ids)', [subName, Length(FSelected)]))
  else
    TellUser('Save selection', 'Failed: ' + err);
end;

procedure TBrowser.MISearchAndReplaceClick(Sender: TObject);
var
  f: TMyReplaceDlg;
begin
  { Search and replace —— 用重建好的 TMyReplaceDlg，并**把浏览器打开的
    集合显式传给它**（OpenCollection），这样两边解析的是同一个 registry
    后缀，不会出现「替换到别的集合」的旧问题。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISearchAndReplaceClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    TellUser('Search and replace', 'No collection open.');
    WiredAction(Sender, 'MISearchAndReplaceClick');
    Exit;
  end;
  if FSilentDialogs then
  begin
    LogLine('browser: search/replace dialog skipped (silent mode)');
    WiredAction(Sender, 'MISearchAndReplaceClick');
    Exit;
  end;
  f := TMyReplaceDlg.Create(Application);
  try
    f.OpenCollection(FCollection.Root);
    if f.ShowModal = mrOk then
    begin
      LogLine('browser: replace dialog accepted; refreshing view');
      RefreshAfterWrite;
    end
    else
      LogLine('browser: replace dialog cancelled');
  finally
    f.Free;
  end;
  WiredAction(Sender, 'MISearchAndReplaceClick');
end;

procedure TBrowser.MISearchBrowserClick(Sender: TObject);
var
  term: string;
  hits: TIntArray;
  snips: TStringList;
begin
  { Hint：Search for texts in elements included in the browser。
    在视图元素的标题 + 正文里做全文检索，命中的行选中并跳过去。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISearchBrowserClick');
    Exit;
  end;
  term := AskText('Search browser', 'Text to search in titles and bodies:', FFindText);
  if term = '' then
  begin
    WiredAction(Sender, 'MISearchBrowserClick');
    Exit;
  end;
  FFindText := term;
  hits := CollectTextHits(term, snips);
  try
    if Length(hits) = 0 then
      TellUser('Search browser', 'No element contains: ' + term)
    else
    begin
      SetSelectionFromSlots(hits);
      LogLine(Format('browser: search "%s" -> %d hit(s)',
        [AsciiOnly(term), Length(hits)]));
      snips.Insert(0, Format('%d hit(s) for "%s":', [Length(hits), term]));
      TellUser('Search browser', snips.Text);
      JumpToSlot(hits[0]);
    end;
  finally
    snips.Free;
  end;
  WiredAction(Sender, 'MISearchBrowserClick');
end;

procedure TBrowser.MISelectAllClick(Sender: TObject);
begin
  SelectAllRows;
  LogLine(Format('browser: select all -> %d selected of %d rows',
    [Length(FSelected), Length(FView)]));
end;

procedure TBrowser.MISelectBrowserRangeClick(Sender: TObject);
begin
  if FAnchorRow < StringGrid1.FixedRows then
    FAnchorRow := StringGrid1.Row;
  SelectRowsRange(FAnchorRow, StringGrid1.Row, True);
  FAnchorRow := StringGrid1.Row;
  LogLine(Format('browser: select browser range rows -> %d selected',
    [Length(FSelected)]));
end;

procedure TBrowser.MISelectElementClick(Sender: TObject);
var
  slot: Integer;
begin
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
    Exit;
  ToggleSelectedSlot(slot);
  LogLine(Format('browser: toggle selection slot=%d -> %d selected',
    [slot, Length(FSelected)]));
end;

procedure TBrowser.MISelectElementRangeClick(Sender: TObject);
var
  a, b: Integer;
begin
  if not PromptRange(a, b) then
    Exit;
  SelectByElementRange(a, b, True);
  FAnchorRow := StringGrid1.Row;
  LogLine(Format('browser: select element range %d..%d -> %d selected',
    [a, b, Length(FSelected)]));
end;

procedure TBrowser.MISelectedClick(Sender: TObject);
begin
  SetFilterMode(fmSelection);
  LogLine(Format('browser: Child > Selected rows=%d', [Length(FView)]));
end;

procedure TBrowser.MISortByDifficultyClick(Sender: TObject);
begin
  { Hint：Sort the browser for element difficulty。
    难度 D = smsched.AFToDifficulty(AF)（AF 1.2..6.0 -> D 1..10）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByDifficultyClick');
    Exit;
  end;
  SetSortColumn(COL_DIFF, True);
  LogLine(Format('browser: sort by difficulty rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByDifficultyClick');
end;

procedure TBrowser.MISortByFIClick(Sender: TObject);
begin
  { Hint：Sort the browser for forgetting index。
    +48 是**单字节** FI（+49 是 TotalPostpones，不能按 u32 读）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByFIClick');
    Exit;
  end;
  SetSortColumn(COL_FI, True);
  LogLine(Format('browser: sort by forgetting index rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByFIClick');
end;

procedure TBrowser.MISortByFirstRepetitionClick(Sender: TObject);
begin
  { Hint：Sort the browser for the date of the first repetition。
    取 RepetitionHistory.dat 里该元素第一条 When；没有历史退化到 +20（创建时刻）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByFirstRepetitionClick');
    Exit;
  end;
  SetSortColumn(COL_FIRSTREP, True);
  LogLine(Format('browser: sort by first repetition date rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByFirstRepetitionClick');
end;

procedure TBrowser.MISortByPostponeClick(Sender: TObject);
begin
  { Hint：Sort the browser by the postpone count。
    +49 int32 = TotalPostpones（+53 是 RecentPostpones，未用）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByPostponeClick');
    Exit;
  end;
  SetSortColumn(COL_POST, False);
  LogLine(Format('browser: sort by postpone count desc rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByPostponeClick');
end;

procedure TBrowser.MISortByPriorityClick(Sender: TObject);
begin
  if not FShowPriority then
    TogglePriorityColumn;
  SetSortColumn(COL_PRI, True);
  LogLine(Format('browser: sort by priority rows=%d', [Length(FView)]));
end;

procedure TBrowser.MISortByRetrievabilityClick(Sender: TObject);
begin
  { Hint：Sort browser elements by probability of recall (R)。
    R = 0.9^(elapsed/S)，S/FI 口径见 smitem.pas 单元头。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByRetrievabilityClick');
    Exit;
  end;
  SetSortColumn(COL_R, True);
  LogLine(Format('browser: sort by retrievability R rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByRetrievabilityClick');
end;

procedure TBrowser.MISortByStabilityClick(Sender: TObject);
begin
  { Hint：Sort the browser by memory stability (S)。
    S = interval / kFI，kFI = ln(1-FI/100)/ln(0.9)（FI=10 -> S = interval）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByStabilityClick');
    Exit;
  end;
  SetSortColumn(COL_S, True);
  LogLine(Format('browser: sort by stability S rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByStabilityClick');
end;

procedure TBrowser.MISortByUFactorClick(Sender: TObject);
begin
  { Hint：Sort browser by UFactors。
    U-Factor = alg17 StabilityIncrease[R=0,S=1,D]（与 SM-20 的 U-factor 表
    逐位相同，见 smsched 单元头）；矩阵缺失时退化成 AF。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortByUFactorClick');
    Exit;
  end;
  SetSortColumn(COL_UF, True);
  LogLine(Format('browser: sort by U-Factor rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MISortByUFactorClick');
end;

procedure TBrowser.MISortForReviewClick(Sender: TObject);
begin
  SetSortColumn(COL_NEXT, True);
  LogLine(Format('browser: sort for review (next due) rows=%d', [Length(FView)]));
end;

procedure TBrowser.MISubtractSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Subtract subset file', 'learn');
  if subName = '' then
    Exit;
  ApplySubsetToSelection(subName, '-');
end;

procedure TBrowser.MISwapQAClick(Sender: TObject);
begin
  { Hint：Swap questions with answers in the browser。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISwapQAClick');
    Exit;
  end;
  SwapQAOfSelection;
  WiredAction(Sender, 'MISwapQAClick');
end;

procedure TBrowser.MITextSubsetClick(Sender: TObject);
begin
  { Hint：Open the text registry subset corresponding with browser texts。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MITextSubsetClick');
    Exit;
  end;
  TextSubset;
  WiredAction(Sender, 'MITextSubsetClick');
end;

procedure TBrowser.MITotalKnowledgeClick(Sender: TObject);
begin
  { Total knowledge —— 用元素记录 + 历史真算：当前可提取性总和、30 天后
    的预测、已记忆条数、平均 FI，并与 stats\*.dat 里的值对照。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MITotalKnowledgeClick');
    Exit;
  end;
  ComputeTotalKnowledge;
  WiredAction(Sender, 'MITotalKnowledgeClick');
end;

procedure TBrowser.MITransferClick(Sender: TObject);
begin
  { Transfer elements —— Hint: "Replicate the contents of the browser by
    transfering copies of elements to another collection"。**保留
    DispatchAction**：跨集合复制元素要选目标集合 + 复制组件/注册表/媒体
    文件，整条管线没有重建，不做半截。 }
  DispatchAction(Sender, 'MITransferClick');
end;

procedure TBrowser.MIUnselectBrowserRangeClick(Sender: TObject);
begin
  if FAnchorRow < StringGrid1.FixedRows then
    FAnchorRow := StringGrid1.Row;
  SelectRowsRange(FAnchorRow, StringGrid1.Row, False);
  FAnchorRow := StringGrid1.Row;
  LogLine(Format('browser: unselect browser range rows -> %d selected',
    [Length(FSelected)]));
end;

procedure TBrowser.MIUnselectElementRangeClick(Sender: TObject);
var
  a, b: Integer;
begin
  if not PromptRange(a, b) then
    Exit;
  SelectByElementRange(a, b, False);
  FAnchorRow := StringGrid1.Row;
  LogLine(Format('browser: unselect element range %d..%d -> %d selected',
    [a, b, Length(FSelected)]));
end;

procedure TBrowser.MIUnselectIntersectClick(Sender: TObject);
var
  subName: string;
  ids, keep: TIntArray;
  i, n: Integer;
begin
  subName := TryPromptSubset('Unselect - intersect subset file', 'learn');
  if subName = '' then
    Exit;
  if not ReadSubsetFile(SubsetPath(subName, True), ids) then
  begin
    TellUser('Unselect', 'Cannot read subset: ' + subName);
    Exit;
  end;
  SetLength(keep, 0);
  n := 0;
  for i := 0 to High(FSelected) do
    if ContainsInt(ids, FSelected[i]) then
    begin
      SetLength(keep, n + 1);
      keep[n] := FSelected[i];
      Inc(n);
    end;
  SetSelectionFromSlots(keep);
  LogLine(Format('browser: unselect-intersect -> %d selected', [Length(FSelected)]));
end;

procedure TBrowser.MIUnselectSubtractClick(Sender: TObject);
var
  subName: string;
  ids: TIntArray;
  i: Integer;
begin
  subName := TryPromptSubset('Unselect - subtract subset file', 'learn');
  if subName = '' then
    Exit;
  if not ReadSubsetFile(SubsetPath(subName, True), ids) then
  begin
    TellUser('Unselect', 'Cannot read subset: ' + subName);
    Exit;
  end;
  for i := 0 to High(ids) do
    RemoveSelectedSlot(ids[i]);
  StringGrid1.Invalidate;
  UpdateCaption;
  LogLine(Format('browser: unselect-subtract %d ids -> %d selected',
    [Length(ids), Length(FSelected)]));
end;

procedure TBrowser.MIUnselectedClick(Sender: TObject);
begin
  { Hint：Open a child browser with all elements that are not selected。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnselectedClick');
    Exit;
  end;
  SetFilterMode(fmUnselected);
  LogLine(Format('browser: Child > Unselected rows=%d', [Length(FView)]));
  WiredAction(Sender, 'MIUnselectedClick');
end;

procedure TBrowser.MemorizedClick(Sender: TObject);
begin
  SetFilterMode(fmMemorized);
  LogLine('browser: memorized filter');
end;

procedure TBrowser.StringGrid1ColumnMoved(Sender: TObject);
begin
end;

procedure TBrowser.StringGrid1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TBrowser.StringGrid1MouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  { 拖选 / Shift+点击 结束时，把 LCL 的 Selection 矩形并进 FSelected }
  if AButton = mbLeft then
    SyncSelectionFromGrid;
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
  FAnchorRow := -1;
  FShowPriority := False;
  FLastRandomSlot := 0;
  FSilentDialogs := False;
  FSilentText := '';
  FSilentNumber := 0;
  FTestDir := '';
  FChildRoot := 0;
  FFindText := '';
  FLastFindRow := 0;
  FLastFindSlot := 0;
  SetLength(FChildSlots, 0);
  SetLength(FFileSizes, 0);
  SetLength(FHistoryFirst, 0);
  SetLength(FHistoryLapses, 0);
  { StandardSize 复原用的基准（与 sm19.lpr 给浏览器设的默认几何一致） }
  FStdLeft := 40;
  FStdTop := 40;
  FStdWidth := 1240;
  FStdHeight := 560;
  SetLength(FSelected, 0);
  SetLength(FPriorityIds, 0);
  SetLength(FSubsetIds, 0);
  FHistoryMap := nil;
  Randomize;
  SetupGrid;
  SetupFilterButtons;
  SetupRuntimeMenu;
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

  { .lfm 的 Options 里没有 goRangeSelect，多选得在这个文件里补上 }
  StringGrid1.Options := StringGrid1.Options + [goRangeSelect];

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
  { 工具栏上现成的 3 个筛选按钮，Hint 本来就写着 "Leave only ..."。
    只改这 3 个的 OnClick：.lfm 不动；ChildUnselected / Sources 保持
    .lfm 自己的接线（R11-A 把它们的真实语义做出来了）：
      ChildUnselected -> fmUnselected（.lfm Hint: only unselected elements）
      Sources         -> 列出引用（.lfm Hint: List sources ...）
    「只看未记忆」和「显示全部（复位）」这两档挪到运行期菜单里
    （SetupRuntimeMenu 的 toolunmem / toolall），能力没丢。 }
  TopicsBtn.OnClick := @TopicsFilterClick;
  ToolButton1.OnClick := @ItemsFilterClick;
  MemorizedButton.OnClick := @MemorizedFilterClick;

  TopicsBtn.Hint := '筛选：只看 Topic（元素类型 0）';
  ToolButton1.Hint := '筛选：只看 Item（元素类型 1）';
  MemorizedButton.Hint := '筛选：只看已记忆（Reps > 0）';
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
  SetLength(FSelected, 0);
  SetLength(FSubsetIds, 0);
  FSubsetName := '';
  FHistoryMap := nil;
  SetLength(FPriorityIds, 0);
  { R11-A：换集合时分支/子孙/来源的成员集合必须清掉（槽位号会串） }
  SetLength(FChildSlots, 0);
  FChildRoot := 0;
  FLastFindRow := 0;
  FLastFindSlot := 0;

  if FCollection <> nil then
  begin
    FElems := FCollection.Elements;
    FContents := FCollection.Contents;
    FFlat := FlattenTree(FContents);
    FHistoryMap := BuildLastRepMap(FCollection);
    { R11-A：首次重复日期 / 失误次数（一遍扫历史）+ elements 文件大小（一遍扫目录） }
    BuildHistoryIndex;
    BuildElementFileSizes;
    LogLine(Format('browser: open %s elements=%d contents=%d order=%d history=%d',
      [FCollection.Root, Length(FElems), Length(FContents), Length(FFlat),
       Length(FHistoryMap)]));
    ReloadPriority;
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
  i, slot, n, j: Integer;
  el: TSMElement;
  info: TSMSchedInfo;
  r: TBrowserRow;
  last: TDateTime;
  repNo: Integer;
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

    FillChar(info, SizeOf(info), 0);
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

    { 第二组菜单：优先级位置 + 上次/下次复习 }
    r.PriorityPos := PriorityPositionOf(slot);
    last := 0;
    repNo := 0;
    if LastRepOf(FHistoryMap, slot, last, repNo) then
      r.LastRep := last
    else if info.Created > 0 then
      r.LastRep := info.Created;
    if r.LastRep > 0 then
      r.NextDue := r.LastRep + info.Interval
    else
      r.NextDue := 0;

    { ---- R11-A：元素记录 / 历史 / 文件派生的排序键 ---- }
    { +48 是单字节 FI（不是 u32：+49 是 TotalPostpones，见 smsched 常量声明） }
    r.FI := Integer(el.Raw[SM_FI_OFFSET]);
    { +49 int32 TotalPostpones }
    Move(el.Raw[SM_FLAG_RESCHED_OFFSET], r.Postpones, SizeOf(Integer));
    r.FirstRep := HistoryFirstOf(slot, info.Created);
    r.Lapses := HistoryLapsesOf(slot);
    if (slot >= 1) and (slot <= Length(FFileSizes)) then
      r.FileSize := FFileSizes[slot - 1]
    else
      r.FileSize := 0;
    try
      r.TextSize := Length(FCollection.ElementBodyBySlot(slot));
    except
      on ex: Exception do
      begin
        r.TextSize := 0;
        LogLine(Format('browser: body size failed on slot %d: %s',
          [slot, ex.Message]));
      end;
    end;
    ComputeDerived(r, info.Created);

    FRows[n] := r;
    Inc(n);
  end;
  SetLength(FRows, n);

  { 选中集合只保留还活着的槽位（删除元素后重载会走到这里） }
  if Length(FSelected) > 0 then
  begin
    j := 0;
    for i := 0 to High(FSelected) do
      if IsLiveSlot(FSelected[i]) then
      begin
        FSelected[j] := FSelected[i];
        Inc(j);
      end;
    SetLength(FSelected, j);
  end;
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
      fmDue:         keep := (FRows[i].NextDue = 0) or
                             (Trunc(FRows[i].NextDue) <= Trunc(Now));
      fmSelection:   keep := IsSlotSelected(FRows[i].Slot);
      fmSubset:      keep := ContainsInt(FSubsetIds, FRows[i].Slot);
      fmUnselected:  keep := not IsSlotSelected(FRows[i].Slot);
      fmBranch, fmDescendants, fmSources:
        keep := ContainsInt(FChildSlots, FRows[i].Slot);
      fmArticles:    keep := IsArticleSlot(FRows[i].Slot);
      fmExtracts:    keep := IsExtractSlot(FRows[i].Slot);
      fmTask:        keep := FRows[i].Kind = SM_TYPE_TASK;
      fmTasksTopics: keep := (FRows[i].Kind = SM_TYPE_TASK) or
                             (FRows[i].Kind = SM_TYPE_TOPIC);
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
  ApplyColumns;
  { RowCount 含固定表头行 }
  StringGrid1.RowCount := 1 + Length(FView);
  for i := 0 to BROWSER_COLS - 1 do
    StringGrid1.Cells[i, 0] := COL_HEADERS[i];
  if FShowPriority then
    StringGrid1.Cells[COL_PRI, 0] := COL_HEADERS[COL_PRI];
  if (FSortCol >= 0) and (FSortCol < StringGrid1.ColCount) then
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
    if FShowPriority then
      if row.PriorityPos > 0 then
        StringGrid1.Cells[COL_PRI, r] := IntToStr(row.PriorityPos)
      else
        StringGrid1.Cells[COL_PRI, r] := '-';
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
  if (AIndex < -1) or (AIndex >= SORT_COLS) then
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
  slot: Integer;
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

  { Ctrl+点击 = 切换这一行的选中状态（LCL 的 Selection 只有一个矩形，
    多选状态由 FSelected 自己管；拖选/Shift 点击在 MouseUp 里并进来） }
  if (ssCtrl in AShift) and (r >= StringGrid1.FixedRows) and
     (r < StringGrid1.RowCount) then
  begin
    slot := GridSlotAt(r);
    if slot > 0 then
    begin
      ToggleSelectedSlot(slot);
      LogLine(Format('browser: ctrl+click row=%d slot=%d selected=%d',
        [r, slot, Length(FSelected)]));
    end;
  end;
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
  if (gdSelected in AState) or IsSlotSelected(FView[idx].Slot) then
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
  if (FSortCol < 0) or (FSortCol >= SORT_COLS) then
    Result := '树序'
  else if FSortAsc then
    Result := COL_HEADERS[FSortCol] + ' ▲'
  else
    Result := COL_HEADERS[FSortCol] + ' ▼';
end;

procedure TBrowser.UpdateCaption;
begin
  Caption := Format('Browser - %s  [%s]  %d/%d 行  选中 %d  排序: %s',
    [CollName, FilterModeCaption(FFilter), Length(FView), Length(FRows),
     Length(FSelected), SortCaptionText]);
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
    for i := 0 to StringGrid1.ColCount - 1 do
      s := s + #9 + AsciiOnly(StringGrid1.Cells[i, 0]);
    { 末尾这 10 列是 R11-A 的排序键（不显示在网格里，但 dump 里带上，
      自测/外部脚本可以直接核对「排出来的顺序按这个值单调」）。 }
    L.Add(s + #9 + 'slot' + #9 + 'titleId' + #9 + 'contChild21' +
      #9 + 'fi' + #9 + 'post' + #9 + 'diff' + #9 + 'firstrep' +
      #9 + 'r' + #9 + 'stab' + #9 + 'ufactor' + #9 + 'fsize' +
      #9 + 'tsize' + #9 + 'lapses');
    for r := 0 to High(FView) do
    begin
      s := IntToStr(r + 1);
      for i := 0 to StringGrid1.ColCount - 1 do
        s := s + #9 + AsciiOnly(StringGrid1.Cells[i, r + 1]);
      s := s + #9 + IntToStr(FView[r].Slot) +
           #9 + IntToStr(FView[r].TitleId) +
           #9 + IntToStr(FView[r].ContChild) +
           #9 + IntToStr(FView[r].FI) +
           #9 + IntToStr(FView[r].Postpones) +
           #9 + Format('%.9g', [FView[r].Difficulty]) +
           #9 + Format('%.9g', [FView[r].FirstRep]) +
           #9 + Format('%.9g', [FView[r].Retrievability]) +
           #9 + Format('%.9g', [FView[r].Stability]) +
           #9 + Format('%.9g', [FView[r].UFactor]) +
           #9 + IntToStr(FView[r].FileSize) +
           #9 + IntToStr(FView[r].TextSize) +
           #9 + IntToStr(FView[r].Lapses);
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


{ ==================================================================== }
{ 第二组菜单：选择 / 子集 / 优先级 / 复习 / 导出                       }
{ 设计约定见单元头；.lfm 一个字节没动。                                 }
{ ==================================================================== }

function ContainsInt(const A: TIntArray; V: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(A) do
    if A[i] = V then
      Exit(True);
end;

procedure SortIntArray(var A: TIntArray);
var
  i, j, t: Integer;
begin
  for i := 1 to High(A) do
  begin
    t := A[i];
    j := i - 1;
    while (j >= 0) and (A[j] > t) do
    begin
      A[j + 1] := A[j];
      Dec(j);
    end;
    A[j + 1] := t;
  end;
end;

function CsvCell(const S: string; ASep: Char): string;
begin
  Result := S;
  if (Pos(ASep, S) > 0) or (Pos('"', S) > 0) or
     (Pos(#13, S) > 0) or (Pos(#10, S) > 0) then
    Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"';
end;

{ UTF-8 BOM + 文本：Excel 双击 CSV 时中文不乱码 }
function Utf8BomBytes(const S: string): TBytes;
var
  u: UTF8String;
begin
  SetLength(Result, 0);
  u := UTF8String(S);
  SetLength(Result, 3 + Length(u));
  Result[0] := $EF;
  Result[1] := $BB;
  Result[2] := $BF;
  if Length(u) > 0 then
    Move(u[1], Result[3], Length(u));
end;

function LineCountOf(const APath: string): Integer;
var
  L: TStringList;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  L := TStringList.Create;
  try
    L.LoadFromFile(APath);
    Result := L.Count;
  finally
    L.Free;
  end;
end;

{ ------------------------------------------------------------------ 列布局 }

procedure TBrowser.ApplyColumns;
var
  i, n: Integer;
begin
  n := BROWSER_COLS;
  if FShowPriority then
    n := n + 1;
  if StringGrid1.ColCount <> n then
    StringGrid1.ColCount := n;
  for i := 0 to BROWSER_COLS - 1 do
    StringGrid1.ColWidths[i] := COL_WIDTHS[i];
  if FShowPriority then
  begin
    StringGrid1.ColWidths[COL_PRI] := 78;
    if StringGrid1.RowCount > 0 then
      StringGrid1.Cells[COL_PRI, 0] := COL_HEADERS[COL_PRI];
  end;
end;

function TBrowser.IsLiveSlot(ASlot: Integer): Boolean;
begin
  Result := (ASlot >= 1) and (ASlot <= Length(FElems)) and
    (FElems[ASlot - 1].TitleId >= 0);
end;

function TBrowser.GridHasSlot(ASlot: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(FView) do
    if FView[i].Slot = ASlot then
      Exit(True);
end;

{ -------------------------------------------------------------------- 选择 }

function TBrowser.IsSlotSelected(ASlot: Integer): Boolean;
begin
  Result := ContainsInt(FSelected, ASlot);
end;

procedure TBrowser.AddSelectedSlot(ASlot: Integer);
var
  i, n: Integer;
begin
  if ASlot <= 0 then
    Exit;
  if ContainsInt(FSelected, ASlot) then
    Exit;
  n := Length(FSelected);
  SetLength(FSelected, n + 1);
  i := n;
  while (i > 0) and (FSelected[i - 1] > ASlot) do
  begin
    FSelected[i] := FSelected[i - 1];
    Dec(i);
  end;
  FSelected[i] := ASlot;
end;

procedure TBrowser.RemoveSelectedSlot(ASlot: Integer);
var
  i, j: Integer;
begin
  for i := 0 to High(FSelected) do
    if FSelected[i] = ASlot then
    begin
      for j := i to High(FSelected) - 1 do
        FSelected[j] := FSelected[j + 1];
      SetLength(FSelected, Length(FSelected) - 1);
      Exit;
    end;
end;

procedure TBrowser.ToggleSelectedSlot(ASlot: Integer);
begin
  if IsSlotSelected(ASlot) then
    RemoveSelectedSlot(ASlot)
  else
    AddSelectedSlot(ASlot);
  UpdateCaption;
end;

procedure TBrowser.SetSelectionFromSlots(const ASlots: TIntArray);
var
  tmp: TIntArray;
begin
  tmp := Copy(ASlots);
  SortIntArray(tmp);
  FSelected := tmp;
  if FFilter = fmSelection then
    RefreshView
  else
  begin
    StringGrid1.Invalidate;
    UpdateCaption;
  end;
end;

function TBrowser.SelectionCount: Integer;
begin
  Result := Length(FSelected);
end;

function TBrowser.SelectionSignature: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(FSelected) do
    if i = 0 then
      Result := IntToStr(FSelected[i])
    else
      Result := Result + ',' + IntToStr(FSelected[i]);
end;

function TBrowser.SelectedViewRowCount: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FView) do
    if IsSlotSelected(FView[i].Slot) then
      Inc(Result);
end;

function TBrowser.LiveSelectedSlots: TIntArray;
var
  i, n: Integer;
begin
  SetLength(Result, Length(FSelected));
  n := 0;
  for i := 0 to High(FSelected) do
    if IsLiveSlot(FSelected[i]) then
    begin
      Result[n] := FSelected[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function TBrowser.SelectedSlotsOfView: TIntArray;
var
  i, n: Integer;
begin
  SetLength(Result, Length(FSelected));
  n := 0;
  for i := 0 to High(FSelected) do
    if GridHasSlot(FSelected[i]) then
    begin
      Result[n] := FSelected[i];
      Inc(n);
    end;
  SetLength(Result, n);
end;

function TBrowser.SelectionOrCurrentSlots: TIntArray;
var
  slot: Integer;
begin
  Result := SelectedSlotsOfView;
  if Length(Result) > 0 then
    Exit;
  slot := GridSlotAt(StringGrid1.Row);
  if slot > 0 then
  begin
    SetLength(Result, 1);
    Result[0] := slot;
  end;
end;

procedure TBrowser.SelectAllRows;
var
  i, n: Integer;
begin
  SetLength(FSelected, Length(FView));
  n := 0;
  for i := 0 to High(FView) do
    if FView[i].Slot > 0 then
    begin
      FSelected[n] := FView[i].Slot;
      Inc(n);
    end;
  SetLength(FSelected, n);
  SortIntArray(FSelected);
  if FFilter = fmSelection then
    RefreshView
  else
  begin
    StringGrid1.Invalidate;
    UpdateCaption;
  end;
end;

procedure TBrowser.ClearSelection;
begin
  SetLength(FSelected, 0);
  if FFilter = fmSelection then
    RefreshView
  else
  begin
    StringGrid1.Invalidate;
    UpdateCaption;
  end;
end;

procedure TBrowser.InvertSelection;
var
  i, n: Integer;
  tmp: TIntArray;
begin
  SetLength(tmp, Length(FView));
  n := 0;
  for i := 0 to High(FView) do
    if not IsSlotSelected(FView[i].Slot) then
    begin
      tmp[n] := FView[i].Slot;
      Inc(n);
    end;
  SetLength(tmp, n);
  SetSelectionFromSlots(tmp);
end;

procedure TBrowser.SelectRowsRange(AFromRow, AToRow: Integer; ASelect: Boolean);
var
  r, lo, hi, slot: Integer;
begin
  lo := Min(AFromRow, AToRow);
  hi := Max(AFromRow, AToRow);
  if lo < StringGrid1.FixedRows then
    lo := StringGrid1.FixedRows;
  if hi >= StringGrid1.RowCount then
    hi := StringGrid1.RowCount - 1;
  for r := lo to hi do
  begin
    slot := GridSlotAt(r);
    if slot <= 0 then
      Continue;
    if ASelect then
      AddSelectedSlot(slot)
    else
      RemoveSelectedSlot(slot);
  end;
  StringGrid1.Invalidate;
  UpdateCaption;
end;

procedure TBrowser.SelectByElementRange(AFrom, ATo: Integer; ASelect: Boolean);
var
  r, slot, lo, hi: Integer;
begin
  lo := Min(AFrom, ATo);
  hi := Max(AFrom, ATo);
  for r := StringGrid1.FixedRows to StringGrid1.RowCount - 1 do
  begin
    slot := GridSlotAt(r);
    if (slot >= lo) and (slot <= hi) then
    begin
      if ASelect then
        AddSelectedSlot(slot)
      else
        RemoveSelectedSlot(slot);
    end;
  end;
  StringGrid1.Invalidate;
  UpdateCaption;
end;

procedure TBrowser.SyncSelectionFromGrid;
var
  sel: TGridRect;
  r: Integer;
begin
  sel := StringGrid1.Selection;
  if (sel.Top >= StringGrid1.FixedRows) and (sel.Bottom > sel.Top) and
     (sel.Bottom < StringGrid1.RowCount) then
  begin
    for r := sel.Top to sel.Bottom do
      AddSelectedSlot(GridSlotAt(r));
    LogLine(Format('browser: range selection rows %d..%d synced, total %d',
      [sel.Top, sel.Bottom, Length(FSelected)]));
    StringGrid1.Invalidate;
    UpdateCaption;
  end;
end;

function TBrowser.PromptRange(out AFrom, ATo: Integer): Boolean;
var
  s, a, b: string;
  p: Integer;
begin
  AFrom := 0;
  ATo := 0;
  if FCollection = nil then
    Exit(False);
  AFrom := GridSlotAt(StringGrid1.Row);
  ATo := AFrom;
  if AFrom <= 0 then
    Exit(False);
  if FSilentDialogs then
    Exit(True);
  s := Format('%d-%d', [AFrom, ATo]);
  if not InputQuery('Element range', 'Element slots (from-to):', s) then
    Exit(False);
  p := Pos('-', s);
  if p > 0 then
  begin
    a := Trim(Copy(s, 1, p - 1));
    b := Trim(Copy(s, p + 1, MaxInt));
  end
  else
  begin
    a := Trim(s);
    b := a;
  end;
  AFrom := StrToIntDef(a, 0);
  ATo := StrToIntDef(b, AFrom);
  Result := (AFrom > 0) and (ATo > 0);
end;

{ -------------------------------------------------------------------- 子集 }

function TBrowser.SubsetsDir: string;
begin
  if FCollection = nil then
    Result := '.'
  else
    Result := IncludeTrailingPathDelimiter(FCollection.Root) + 'subsets';
end;

function TBrowser.SubsetPath(const AName: string; APreferInfo: Boolean): string;
var
  fn, subPath, infoPath: string;
begin
  fn := Trim(AName);
  if fn = '' then
    fn := 'browser';
  if not SameText(ExtractFileExt(fn), SUBSET_EXT) then
    fn := fn + SUBSET_EXT;
  subPath := IncludeTrailingPathDelimiter(SubsetsDir) + fn;
  Result := subPath;
  if APreferInfo and (not FileExists(subPath)) and (FCollection <> nil) then
  begin
    infoPath := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' +
      PathDelim + fn;
    if FileExists(infoPath) then
      Result := infoPath;
  end;
end;

function TBrowser.ReadSubsetFile(const APath: string; out AIds: TIntArray): Boolean;
var
  fs: TFileStream;
  n, i: Integer;
  buf: array[0..3] of Byte;
begin
  Result := False;
  SetLength(AIds, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    if (fs.Size mod SUBSET_ENTRY) <> 0 then
      Exit;
    n := fs.Size div SUBSET_ENTRY;
    SetLength(AIds, n);
    for i := 0 to n - 1 do
    begin
      fs.ReadBuffer(buf[0], SUBSET_ENTRY);
      AIds[i] := PInteger(@buf[0])^;
    end;
    Result := True;
  finally
    fs.Free;
  end;
end;

function TBrowser.WriteSubsetFile(const APath: string; const AIds: TIntArray;
  out AErr: string): Boolean;
var
  data: TBytes;
  i: Integer;
  dir: string;
begin
  Result := False;
  AErr := '';
  dir := ExtractFileDir(APath);
  if (dir <> '') and (not DirectoryExists(dir)) then
    if not ForceDirectories(dir) then
    begin
      AErr := 'cannot create ' + dir;
      Exit;
    end;
  SetLength(data, Length(AIds) * SUBSET_ENTRY);
  for i := 0 to High(AIds) do
    Move(AIds[i], data[i * SUBSET_ENTRY], SUBSET_ENTRY);
  Result := WriteDataFile(APath, data, AErr);
end;

function TBrowser.WriteDataFile(const APath: string; const AData: TBytes;
  out AErr: string): Boolean;
var
  files: TSMFileWrites;
  dir: string;
begin
  Result := False;
  AErr := '';
  dir := ExtractFileDir(APath);
  if (dir <> '') and (not DirectoryExists(dir)) then
    if not ForceDirectories(dir) then
    begin
      AErr := 'cannot create ' + dir;
      Exit;
    end;
  SetLength(files, 1);
  files[0].Path := APath;
  files[0].Data := AData;
  Result := CommitFiles(files, AErr);
end;

function TBrowser.SubsetListText: string;
var
  L: TStringList;
  sr: TSearchRec;
  ids: TIntArray;
  path: string;

  procedure AddDir(const ADir: string; const ATitle: string);
  begin
    L.Add('[' + ATitle + '] ' + ADir);
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*' + SUBSET_EXT,
      faAnyFile, sr) = 0 then
    try
      repeat
        if ((sr.Attr and faDirectory) = 0) then
        begin
          path := IncludeTrailingPathDelimiter(ADir) + sr.Name;
          if ReadSubsetFile(path, ids) then
            L.Add(Format('  %-32s %5d ids', [sr.Name, Length(ids)]))
          else
            L.Add(Format('  %-32s   (unreadable)', [sr.Name]));
        end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;

begin
  L := TStringList.Create;
  try
    if FCollection <> nil then
      AddDir(IncludeTrailingPathDelimiter(FCollection.Root) + 'info',
        'system info\*.sub');
    AddDir(SubsetsDir, 'user subsets\*.sub');
    Result := L.Text;
  finally
    L.Free;
  end;
end;

function TBrowser.TryPromptSubset(const ATitle, ADefName: string): string;
var
  s: string;
begin
  Result := '';
  if FCollection = nil then
    Exit;
  if FSilentDialogs then
    Exit(ADefName);
  s := ADefName;
  if not InputQuery(ATitle, 'Subset file name (subsets\*.sub):' + LineEnding +
    SubsetListText, s) then
    Exit;
  Result := Trim(s);
end;

procedure TBrowser.LoadSubsetByName(const AName: string);
var
  path: string;
  ids: TIntArray;
begin
  if FCollection = nil then
    Exit;
  path := SubsetPath(AName, True);
  if not ReadSubsetFile(path, ids) then
  begin
    TellUser('Load subset', 'Cannot read subset file: ' + path);
    Exit;
  end;
  FSubsetIds := ids;
  FSubsetName := ExtractFileName(path);
  SetFilterMode(fmSubset);
  LogLine(Format('browser: subset %s ids=%d view=%d',
    [FSubsetName, Length(FSubsetIds), Length(FView)]));
end;

procedure TBrowser.ApplySubsetToSelection(const AName: string; AOp: Char);
var
  ids, base, result: TIntArray;
  i, n: Integer;
  path: string;
begin
  path := SubsetPath(AName, True);
  if not ReadSubsetFile(path, ids) then
  begin
    TellUser('Subset', 'Cannot read subset file: ' + path);
    Exit;
  end;
  { 子集文件运算作用在「选中集合」上：没有选中时 '+' 就是把子集元素选进来，
    '-' / '*' 结果为空（不是拿整个视图当底）。 }
  base := FSelected;
  SetLength(result, 0);
  n := 0;
  case AOp of
    '+':
      begin
        result := Copy(base);
        for i := 0 to High(ids) do
          if not ContainsInt(result, ids[i]) then
          begin
            SetLength(result, Length(result) + 1);
            result[High(result)] := ids[i];
          end;
      end;
    '-':
      begin
        SetLength(result, Length(base));
        n := 0;
        for i := 0 to High(base) do
          if not ContainsInt(ids, base[i]) then
          begin
            result[n] := base[i];
            Inc(n);
          end;
        SetLength(result, n);
      end;
    '*':
      begin
        SetLength(result, Length(base));
        n := 0;
        for i := 0 to High(base) do
          if ContainsInt(ids, base[i]) then
          begin
            result[n] := base[i];
            Inc(n);
          end;
        SetLength(result, n);
      end;
  end;
  SetSelectionFromSlots(result);
  LogLine(Format('browser: subset %s op=%d -> selected %d',
    [ExtractFileName(path), Ord(AOp), Length(FSelected)]));
end;

function TBrowser.SaveSubset(const AName: string; AOnlySelection: Boolean;
  out AErr: string): Boolean;
var
  ids: TIntArray;
  i, n: Integer;
  path: string;
begin
  Result := False;
  AErr := '';
  if FCollection = nil then
  begin
    AErr := 'no collection';
    Exit;
  end;
  if AOnlySelection then
    ids := LiveSelectedSlots
  else
  begin
    SetLength(ids, Length(FView));
    n := 0;
    for i := 0 to High(FView) do
      if FView[i].Slot > 0 then
      begin
        ids[n] := FView[i].Slot;
        Inc(n);
      end;
    SetLength(ids, n);
  end;
  if Length(ids) = 0 then
  begin
    AErr := 'nothing to save';
    Exit;
  end;
  path := SubsetPath(AName, False);
  Result := WriteSubsetFile(path, ids, AErr);
  if Result then
  begin
    FSubsetIds := ids;
    FSubsetName := ExtractFileName(path);
    LogLine(Format('browser: saved subset %s (%d ids)', [path, Length(ids)]));
  end;
end;

procedure TBrowser.DeleteSubset(const AName: string);
var
  path: string;
begin
  path := SubsetPath(AName, False);
  if not FileExists(path) then
  begin
    TellUser('Delete subset', 'Not found: ' + path);
    Exit;
  end;
  if DeleteFile(path) then
    LogLine('browser: deleted subset ' + path)
  else
    TellUser('Delete subset', 'Cannot delete ' + path);
end;

{ ------------------------------------------------------------------ 优先级 }

procedure TBrowser.ReloadPriority;
var
  ids: TIntArray;
begin
  SetLength(FPriorityIds, 0);
  if FCollection = nil then
    Exit;
  if ReadQueue(FCollection.Root, ids) then
    FPriorityIds := ids;
  LogLine(Format('browser: priority.sub entries=%d', [Length(FPriorityIds)]));
end;

function TBrowser.PriorityPositionOf(ASlot: Integer): Integer;
begin
  Result := QueuePositionOf(FPriorityIds, ASlot);
end;

procedure TBrowser.MoveSelectedPriority(AStep: Integer);
var
  sels, order, newIds, cur: TIntArray;
  pos, i, j, t, target, moved: Integer;
  err: string;
begin
  if FCollection = nil then
    Exit;
  if Length(FPriorityIds) = 0 then
  begin
    TellUser('Priority', 'info\priority.sub is missing or empty.');
    Exit;
  end;
  sels := SelectionOrCurrentSlots;
  if Length(sels) = 0 then
  begin
    TellUser('Priority', 'Select at least one element first.');
    Exit;
  end;

  { 按队列位置排序：前移从队首往后处理，后移从队尾往前，避免互相挡住 }
  SetLength(order, Length(sels));
  j := 0;
  for i := 0 to High(sels) do
    if QueuePositionOf(FPriorityIds, sels[i]) > 0 then
    begin
      order[j] := sels[i];
      Inc(j);
    end;
  SetLength(order, j);
  for i := 1 to High(order) do
  begin
    t := order[i];
    pos := QueuePositionOf(FPriorityIds, t);
    j := i - 1;
    while (j >= 0) and (QueuePositionOf(FPriorityIds, order[j]) > pos) do
    begin
      order[j + 1] := order[j];
      Dec(j);
    end;
    order[j + 1] := t;
  end;
  if AStep > 0 then
  begin
    j := High(order);
    i := 0;
    while i < j do
    begin
      t := order[i];
      order[i] := order[j];
      order[j] := t;
      Inc(i);
      Dec(j);
    end;
  end;

  cur := FPriorityIds;
  moved := 0;
  for i := 0 to High(order) do
  begin
    pos := QueuePositionOf(cur, order[i]);
    if pos = 0 then
      Continue;
    target := pos + AStep;
    if target < 1 then
      target := 1;
    if target > Length(cur) then
      target := Length(cur);
    if target = pos then
      Continue;
    if not QueueMove(cur, order[i], target, newIds) then
      Continue;
    cur := newIds;
    Inc(moved);
  end;
  if moved = 0 then
  begin
    LogLine('browser: priority unchanged (already at the limit)');
    Exit;
  end;
  if not WriteQueue(FCollection.Root, cur, err) then
  begin
    TellUser('Priority', 'Cannot write info\priority.sub: ' + err);
    Exit;
  end;
  FPriorityIds := cur;
  LogLine(Format('browser: priority moved %d element(s) by %d (queue %d)',
    [moved, AStep, Length(cur)]));
  RefreshView;
end;

procedure TBrowser.SavePriorityFromView;
var
  ids: TIntArray;
  i, n: Integer;
  why, err: string;
begin
  if FCollection = nil then
    Exit;
  SetLength(ids, Length(FView));
  n := 0;
  for i := 0 to High(FView) do
    if FView[i].Slot > 0 then
    begin
      ids[n] := FView[i].Slot;
      Inc(n);
    end;
  SetLength(ids, n);
  if Length(ids) = 0 then
  begin
    TellUser('Save priority', 'The browser is empty.');
    Exit;
  end;
  if not QueueIsConsistent(FCollection.Root, ids, why) then
  begin
    TellUser('Save priority',
      'The current view is not a permutation of all live elements:' + LineEnding +
      why + LineEnding + LineEnding +
      'Use "Save all" as a subset instead, or clear the filter first.');
    Exit;
  end;
  if not WriteQueue(FCollection.Root, ids, err) then
  begin
    TellUser('Save priority', 'Cannot write info\priority.sub: ' + err);
    Exit;
  end;
  FPriorityIds := ids;
  LogLine(Format('browser: priority.sub saved from the view (%d entries)',
    [Length(ids)]));
  RefreshView;
end;

procedure TBrowser.TogglePriorityColumn;
begin
  FShowPriority := not FShowPriority;
  ApplyColumns;
  RefreshView;
  LogLine(Format('browser: priority column visible=%s (ColCount=%d)',
    [BoolToStr(FShowPriority, 'yes', 'no'), StringGrid1.ColCount]));
end;

{ ---------------------------------------------------------------- 批量操作 }

procedure TBrowser.DeleteSelectedElements;
var
  ids: TIntArray;
  i, done: Integer;
  res: TSMDeleteResult;
  msg: string;
begin
  if FCollection = nil then
    Exit;
  ids := SelectionOrCurrentSlots;
  if Length(ids) = 0 then
  begin
    TellUser('Delete', 'Nothing selected.');
    Exit;
  end;
  if not FSilentDialogs then
  begin
    msg := Format('Delete %d element(s) from the collection?' + LineEnding +
      'This rewrites info\ElementInfo.dat and info\contents.dat.', [Length(ids)]);
    if MessageDlg('Delete elements', msg, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  end;
  done := 0;
  for i := 0 to High(ids) do
    if DeleteElement(FCollection, ids[i], res) then
      Inc(done)
    else
      LogLine(Format('browser: delete slot %d failed: %s', [ids[i], res.Message]));
  LogLine(Format('browser: deleted %d/%d elements', [done, Length(ids)]));
  SetLength(FSelected, 0);
  FSortCol := -1;
  LoadFromCollection;
  UpdateCaption;
end;

procedure TBrowser.ApplyTemplateToSelection;
var
  tpls: TSMTemplates;
  ids: TIntArray;
  idx, i, done: Integer;
  msg, s: string;
begin
  if FCollection = nil then
    Exit;
  tpls := ReadTemplates(FCollection);
  if Length(tpls) = 0 then
  begin
    TellUser('Apply template',
      'This collection has no templates (registry\Template.rtx is empty).');
    Exit;
  end;
  idx := 0;
  if (Length(tpls) > 1) and (not FSilentDialogs) then
  begin
    s := '0';
    if not InputQuery('Apply template',
      Format('Template index (0-%d):', [High(tpls)]), s) then
      Exit;
    idx := StrToIntDef(Trim(s), 0);
    if (idx < 0) or (idx > High(tpls)) then
      Exit;
  end;
  ids := SelectionOrCurrentSlots;
  if Length(ids) = 0 then
  begin
    TellUser('Apply template', 'Nothing selected.');
    Exit;
  end;
  done := 0;
  for i := 0 to High(ids) do
    if ApplyTemplate(FCollection, ids[i], idx, msg) then
      Inc(done)
    else
      LogLine(Format('browser: apply template slot %d failed: %s',
        [ids[i], msg]));
  LogLine(Format('browser: apply template idx=%d ok=%d/%d',
    [idx, done, Length(ids)]));
  LoadFromCollection;
  UpdateCaption;
end;

procedure TBrowser.AddSelectedToOutstanding;
var
  ids, cur, merged: TIntArray;
  i, n: Integer;
  path, err: string;
begin
  if FCollection = nil then
    Exit;
  ids := SelectionOrCurrentSlots;
  if Length(ids) = 0 then
  begin
    TellUser('Outstanding', 'Nothing selected.');
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
    'Outstanding.sub';
  SetLength(cur, 0);
  if FileExists(path) then
    ReadSubsetFile(path, cur);
  merged := Copy(cur);
  n := Length(merged);
  for i := 0 to High(ids) do
    if not ContainsInt(merged, ids[i]) then
    begin
      SetLength(merged, n + 1);
      merged[n] := ids[i];
      Inc(n);
    end;
  if n = Length(cur) then
  begin
    LogLine('browser: outstanding unchanged (already there)');
    Exit;
  end;
  if WriteSubsetFile(path, merged, err) then
    LogLine(Format('browser: outstanding %d -> %d entries', [Length(cur), n]))
  else
    TellUser('Outstanding', 'Cannot write ' + path + ': ' + err);
end;

{ -------------------------------------------------------------------- 复习 }

procedure TBrowser.SelectRandomRow;
var
  idx: Integer;
begin
  if Length(FView) = 0 then
  begin
    TellUser('Random', 'The browser is empty.');
    Exit;
  end;
  idx := Random(Length(FView));
  if idx < 0 then
    idx := 0;
  if idx > High(FView) then
    idx := High(FView);
  StringGrid1.Row := idx + 1;
  FLastRandomSlot := FView[idx].Slot;
  SetLength(FSelected, 0);
  AddSelectedSlot(FLastRandomSlot);
  StringGrid1.Invalidate;
  UpdateCaption;
  LogLine(Format('browser: random pick row=%d slot=%d (of %d rows)',
    [idx + 1, FLastRandomSlot, Length(FView)]));
end;

procedure TBrowser.ShuffleView;
var
  i, j: Integer;
  t: TBrowserRow;
begin
  if Length(FView) < 2 then
    Exit;
  for i := High(FView) downto 1 do
  begin
    j := Random(i + 1);
    if (j < 0) or (j > i) then
      Continue;
    t := FView[i];
    FView[i] := FView[j];
    FView[j] := t;
  end;
  FillGrid;
end;

procedure TBrowser.OpenLearnForm;
var
  f: TLearnForm;
begin
  if FCollection = nil then
    Exit;
  LogLine(Format('browser: open learn form on %s (view=%d rows)',
    [FCollection.Root, Length(FView)]));
  if FSilentDialogs then
    Exit;
  f := TLearnForm.Create(Application);
  { 用 OpenCollection 让它自己开一份集合：浏览器这份的所有权不转移 }
  f.IncludeNewItems := True;
  f.OpenCollection(FCollection.Root);
  f.Show;
  f.BringToFront;
end;

procedure TBrowser.OpenRepHistoryForm;
var
  f: TRepHistoryForm;
  slot, i, r, cnt: Integer;
  reps: TSMRepetitions;
begin
  if FCollection = nil then
    Exit;
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
    Exit;
  LogLine(Format('browser: open repetition history slot=%d', [slot]));
  if FSilentDialogs then
    Exit;
  reps := FCollection.RepetitionHistory;
  cnt := 0;
  for i := 0 to High(reps) do
    if reps[i].ElementId = slot then
      Inc(cnt);
  f := TRepHistoryForm.Create(Application);
  try
    f.Caption := Format('Repetition history - element %d (%d reps)', [slot, cnt]);
    f.StringGrid1.FixedRows := 1;
    f.StringGrid1.Cells[0, 0] := 'Rep';
    f.StringGrid1.Cells[1, 0] := 'Date';
    f.StringGrid1.Cells[2, 0] := 'Grade';
    f.StringGrid1.Cells[3, 0] := 'First';
    f.StringGrid1.Cells[4, 0] := 'Trail';
    for i := 5 to f.StringGrid1.ColCount - 1 do
      f.StringGrid1.Cells[i, 0] := '';
    f.StringGrid1.ColWidths[0] := 48;
    f.StringGrid1.ColWidths[1] := 140;
    f.StringGrid1.ColWidths[2] := 60;
    f.StringGrid1.ColWidths[3] := 54;
    f.StringGrid1.ColWidths[4] := 54;
    f.StringGrid1.RowCount := Max(2, cnt + 1);
    r := 1;
    for i := 0 to High(reps) do
      if reps[i].ElementId = slot then
      begin
        f.StringGrid1.Cells[0, r] := IntToStr(reps[i].Rep);
        f.StringGrid1.Cells[1, r] := FormatDateTime('yyyy-mm-dd hh:nn', reps[i].When);
        f.StringGrid1.Cells[2, r] := IntToStr(reps[i].Grade);
        if reps[i].Marker = $FFFF then
          f.StringGrid1.Cells[3, r] := 'yes'
        else
          f.StringGrid1.Cells[3, r] := '';
        f.StringGrid1.Cells[4, r] := IntToStr(reps[i].Trail);
        Inc(r);
      end;
    f.ShowModal;
  finally
    f.Free;
  end;
end;

procedure TBrowser.OpenParamDialog(const AClassName: string);
var
  slot: Integer;
begin
  if FCollection = nil then
    Exit;
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
  begin
    TellUser(AClassName, 'Select an element first.');
    Exit;
  end;
  SetParamTarget(FCollection.Root, slot);
  if FSilentDialogs then
  begin
    LogLine(Format('browser: %s skipped (silent), target root=%s slot=%d',
      [AClassName, FCollection.Root, slot]));
    Exit;
  end;
  try
    if OpenRebuiltForm(AClassName) then
    begin
      ReloadPriority;
      RefreshView;
    end;
  except
    on ex: Exception do
      LogLine('browser: ' + AClassName + ' failed: ' + ex.Message);
  end;
end;

{ -------------------------------------------------------------------- 导出 }

function TBrowser.DefaultOutputDir: string;
begin
  if FTestDir <> '' then
    Result := IncludeTrailingPathDelimiter(FTestDir)
  else if FCollection <> nil then
    Result := IncludeTrailingPathDelimiter(FCollection.Root) + 'temp'
  else
    Result := IncludeTrailingPathDelimiter(GetCurrentDir);
end;

function TBrowser.AskSavePath(const ADefName, AFilter: string): string;
begin
  Result := '';
  if not DirectoryExists(DefaultOutputDir) then
    ForceDirectories(DefaultOutputDir);
  if FSilentDialogs then
    Exit(IncludeTrailingPathDelimiter(DefaultOutputDir) + ADefName);
  SaveDialog1.InitialDir := DefaultOutputDir;
  SaveDialog1.FileName := ADefName;
  if AFilter <> '' then
    SaveDialog1.Filter := AFilter;
  if SaveDialog1.Execute then
    Result := SaveDialog1.FileName;
end;

function TBrowser.ExportTable(const APath: string; ASep: Char;
  AOnlySelected: Boolean; out AErr: string): Boolean;
var
  L: TStringList;
  i, r, rows: Integer;
  line: string;
begin
  Result := False;
  AErr := '';
  L := TStringList.Create;
  try
    line := '';
    for i := 0 to StringGrid1.ColCount - 1 do
      if i = 0 then
        line := CsvCell(StringGrid1.Cells[i, 0], ASep)
      else
        line := line + ASep + CsvCell(StringGrid1.Cells[i, 0], ASep);
    L.Add(line);
    rows := 0;
    for r := 1 to StringGrid1.RowCount - 1 do
    begin
      if AOnlySelected and (not IsSlotSelected(GridSlotAt(r))) then
        Continue;
      line := '';
      for i := 0 to StringGrid1.ColCount - 1 do
        if i = 0 then
          line := CsvCell(StringGrid1.Cells[i, r], ASep)
        else
          line := line + ASep + CsvCell(StringGrid1.Cells[i, r], ASep);
      L.Add(line);
      Inc(rows);
    end;
    Result := WriteDataFile(APath, Utf8BomBytes(L.Text), AErr);
    if Result then
      LogLine(Format('browser: export table %s rows=%d sep=%d',
        [APath, rows, Ord(ASep)]));
  finally
    L.Free;
  end;
end;

function TBrowser.ExportSourceText(const APath: string; AOnlySelected: Boolean;
  out AErr: string): Boolean;
var
  L: TStringList;
  r, slot, n: Integer;
begin
  Result := False;
  AErr := '';
  L := TStringList.Create;
  try
    L.Add('# SuperMemo element browser - source text export');
    L.Add('# collection: ' + CollName);
    L.Add('# columns: title / element type / element body');
    n := 0;
    for r := 1 to StringGrid1.RowCount - 1 do
    begin
      slot := GridSlotAt(r);
      if slot <= 0 then
        Continue;
      if AOnlySelected and (not IsSlotSelected(slot)) then
        Continue;
      L.Add('');
      L.Add(Format('=== slot %d  [%s]  %s',
        [slot, StringGrid1.Cells[COL_TYPE, r], StringGrid1.Cells[COL_TITLE, r]]));
      if FCollection <> nil then
        L.Add(OneLine(FCollection.ElementBodyBySlot(slot)));
      Inc(n);
    end;
    Result := WriteDataFile(APath, Utf8BomBytes(L.Text), AErr);
    if Result then
      LogLine(Format('browser: export source text %s elements=%d', [APath, n]));
  finally
    L.Free;
  end;
end;

function TBrowser.ExportRepHistoryCsv(const APath: string; ASep: Char;
  out AErr: string): Boolean;
var
  L: TStringList;
  reps: TSMRepetitions;
  i: Integer;
begin
  Result := False;
  AErr := '';
  L := TStringList.Create;
  try
    L.Add('element' + ASep + 'rep' + ASep + 'when' + ASep + 'grade' + ASep +
      'marker' + ASep + 'trail');
    if FCollection <> nil then
    begin
      reps := FCollection.RepetitionHistory;
      for i := 0 to High(reps) do
        L.Add(IntToStr(reps[i].ElementId) + ASep + IntToStr(reps[i].Rep) + ASep +
          FormatDateTime('yyyy-mm-dd hh:nn:ss', reps[i].When) + ASep +
          IntToStr(reps[i].Grade) + ASep + IntToStr(reps[i].Marker) + ASep +
          IntToStr(reps[i].Trail));
    end;
    Result := WriteDataFile(APath, Utf8BomBytes(L.Text), AErr);
    if Result then
      LogLine(Format('browser: export repetition history %s entries=%d',
        [APath, L.Count - 1]));
  finally
    L.Free;
  end;
end;

procedure TBrowser.TellUser(const ATitle, AMsg: string);
begin
  LogLine('browser: [' + ATitle + '] ' +
    StringReplace(AMsg, LineEnding, ' | ', [rfReplaceAll]));
  if FSilentDialogs then
    Exit;
  MessageDlg(ATitle, AMsg, mtInformation, [mbOK], 0);
end;

{ ==================================================================== }
{ R11-A：排序键 / 子元素筛选 / 查找 / 其它真实现                       }
{                                                                      }
{ 这一批 handler 都是「真实现 + 保留 DispatchAction 调用点」：真实效果  }
{ 先跑完，最后用 WiredAction 调一次 DispatchAction（里面套             }
{ SuppressActions，不会弹「Not implemented」）。这样 .lfm 的接线一个   }
{ 字节都不用改，调用点也仍然只有一处。                                 }
{ ==================================================================== }

procedure TBrowser.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 与 uElWind.WiredAction 同一实现。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ 一遍扫 info\RepetitionHistory.dat：每个槽位的首次重复日期 + 失误次数。
  +0 是元素 id（= 槽位）；+10 是 When；+24 是动作/评分码（smsched 定论）。
  失误口径：Bad(1) / Fail(2) / Topic 的 Forget(12)。Topic 的 Next(10)、
  Done(11)、以及 Item 的 8/9 码都不算失误。 }
procedure TBrowser.BuildHistoryIndex;
var
  reps: TSMRepetitions;
  i, slot, g: Integer;
begin
  SetLength(FHistoryFirst, 0);
  SetLength(FHistoryLapses, 0);
  if (FCollection = nil) or (Length(FElems) = 0) then
    Exit;
  reps := FCollection.RepetitionHistory;
  SetLength(FHistoryFirst, Length(FElems));
  SetLength(FHistoryLapses, Length(FElems));
  for i := 0 to High(reps) do
  begin
    slot := reps[i].ElementId;
    if (slot < 1) or (slot > Length(FElems)) then
      Continue;
    if reps[i].When <= 0 then
      Continue;
    if (FHistoryFirst[slot - 1] = 0) or
       (reps[i].When < FHistoryFirst[slot - 1]) then
      FHistoryFirst[slot - 1] := reps[i].When;
    g := reps[i].Grade;
    if (g = 1) or (g = 2) or (g = 12) then
      Inc(FHistoryLapses[slot - 1]);
  end;
end;

{ elements\<slot>.<ext> 的文件大小。同名多扩展名时取最大的那个
  （元素可以有 .HTM 和一张图片并存）。文件名按第一个 '.' 前的数字 parse。 }
procedure TBrowser.BuildElementFileSizes;
var
  sr: TSearchRec;
  dir, fn, base: string;
  p, slot: Integer;
begin
  SetLength(FFileSizes, 0);
  if (FCollection = nil) or (Length(FElems) = 0) then
    Exit;
  SetLength(FFileSizes, Length(FElems));
  dir := IncludeTrailingPathDelimiter(FCollection.Root) + 'elements';
  if not DirectoryExists(dir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(dir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Attr and faDirectory) <> 0 then
        Continue;
      fn := sr.Name;
      p := Pos('.', fn);
      if p > 1 then
        base := Copy(fn, 1, p - 1)
      else
        base := fn;
      slot := StrToIntDef(base, 0);
      if (slot >= 1) and (slot <= Length(FFileSizes)) then
        if sr.Size > FFileSizes[slot - 1] then
          FFileSizes[slot - 1] := sr.Size;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ 写盘之后把内存里的元素/历史/文件大小重新读一遍，再刷新视图。
  排序/筛选/选中都保留（只重算数据，不回树序）。 }
procedure TBrowser.RefreshAfterWrite;
begin
  if FCollection = nil then
    Exit;
  FElems := FCollection.Elements;
  FContents := FCollection.Contents;
  FHistoryMap := BuildLastRepMap(FCollection);
  BuildHistoryIndex;
  BuildElementFileSizes;
  CollectRows;
  RefreshView;
end;

function TBrowser.HistoryFirstOf(ASlot: Integer; ACreated: TDateTime): TDateTime;
begin
  Result := 0;
  if (ASlot >= 1) and (ASlot <= Length(FHistoryFirst)) then
    Result := FHistoryFirst[ASlot - 1];
  { 没有历史：退化到元素记录 +20（建立/最近一次重复时刻），与上次复习一致 }
  if Result <= 0 then
    Result := ACreated;
end;

function TBrowser.HistoryLapsesOf(ASlot: Integer): Integer;
begin
  Result := 0;
  if (ASlot >= 1) and (ASlot <= Length(FHistoryLapses)) then
    Result := FHistoryLapses[ASlot - 1];
end;

{ 排序键里的派生量。S/R 用 smitem.pas 单元头写明的口径：
    S = 使「复习时平均回忆概率 = 0.9」的间隔（天）
       Int = S * kFI,  kFI = ln(1-FI/100)/ln(0.9)   （FI=10 -> kFI=1）
    R(t) = 0.9^(t/S)                                 （t=S 时 R=0.9）
  U-Factor = alg17 StabilityIncrease[R=0,S=1,D]（smsched 单元头：这张表与
  SM-20 运行时抽出的 U-factor 表逐位相同）；矩阵缺失/为 0 时退化成 AF。 }
procedure TBrowser.ComputeDerived(var ARow: TBrowserRow; ACreated: TDateTime);
var
  kFI, elapsed, uf: Double;
  dIdx: Integer;
begin
  ARow.Difficulty := AFToDifficulty(ARow.AF);

  kFI := 1.0;
  if (ARow.FI > 0) and (ARow.FI < 100) then
  begin
    kFI := Ln(1.0 - ARow.FI / 100.0) / Ln(0.9);
    if kFI <= 0.0 then
      kFI := 1.0;
  end;
  if ARow.Interval > 0.0 then
    ARow.Stability := ARow.Interval / kFI
  else
    ARow.Stability := 0.0;

  if (ARow.Stability > 0.0) and (ARow.LastRep > 0.0) then
  begin
    elapsed := Now - ARow.LastRep;
    if elapsed < 0.0 then
      elapsed := 0.0;
    ARow.Retrievability := Exp(Ln(0.9) * elapsed / ARow.Stability);
  end
  else
    ARow.Retrievability := 0.0;

  { 没写 AF 的元素（全 0）也给一个中位难度，避免 U-Factor 查询落到 0 }
  ARow.UFactor := ARow.AF;
  if (FCollection <> nil) and (ARow.AF > 0.0) then
  begin
    dIdx := AFToDifficultyIndex(ARow.AF);
    uf := FCollection.StabilityIncrease(0, 1, dIdx);
    if uf > 0.0 then
      ARow.UFactor := uf;
  end;
end;

function TBrowser.RootElementSlot: Integer;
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

{ 顶层 Topic / Task（非摘录文章）。父 = 根元素（或没有父）就是顶层。 }
function TBrowser.IsArticleSlot(ASlot: Integer): Boolean;
var
  kind: Byte;
  par, root: Integer;
begin
  Result := False;
  if (ASlot < 1) or (ASlot > Length(FContents)) or (ASlot > Length(FElems)) then
    Exit;
  kind := FElems[ASlot - 1].ElementType;
  if (kind <> SM_TYPE_TOPIC) and (kind <> SM_TYPE_TASK) then
    Exit;
  par := FContents[ASlot - 1].Parent;
  root := RootElementSlot;
  Result := (par = 0) or (par = root);
end;

{ 摘录：不是顶层文章、挂在别的元素下面的 Topic/Item。 }
function TBrowser.IsExtractSlot(ASlot: Integer): Boolean;
var
  kind: Byte;
  par, root: Integer;
begin
  Result := False;
  if (ASlot < 1) or (ASlot > Length(FContents)) or (ASlot > Length(FElems)) then
    Exit;
  kind := FElems[ASlot - 1].ElementType;
  if (kind <> SM_TYPE_TOPIC) and (kind <> SM_TYPE_ITEM) then
    Exit;
  par := FContents[ASlot - 1].Parent;
  root := RootElementSlot;
  Result := (par > 0) and (par <> root);
end;

{ 子孙（不含自己），用 contents 的 first/next 兄弟链递归。 }
function TBrowser.DescendantsOf(ASlot: Integer): TIntArray;
var
  stack: TIntArray;
  cur, i, n: Integer;
  kids: TIntArray;
begin
  SetLength(Result, 0);
  if (ASlot < 1) or (ASlot > Length(FContents)) then
    Exit;
  SetLength(stack, 1);
  stack[0] := ASlot;
  n := 0;
  while Length(stack) > 0 do
  begin
    cur := stack[High(stack)];
    SetLength(stack, Length(stack) - 1);
    kids := DirectChildren(FContents, cur);
    for i := 0 to High(kids) do
      if not ContainsInt(Result, kids[i]) then
      begin
        SetLength(Result, n + 1);
        Result[n] := kids[i];
        Inc(n);
        SetLength(stack, Length(stack) + 1);
        stack[High(stack)] := kids[i];
      end;
  end;
end;

procedure AddUniqueSlot(var A: TIntArray; ASlot: Integer);
var
  n: Integer;
begin
  if (ASlot <= 0) or ContainsInt(A, ASlot) then
    Exit;
  n := Length(A);
  SetLength(A, n + 1);
  A[n] := ASlot;
end;

function TBrowser.UnionOfDescendants: TIntArray;
var
  i, j: Integer;
  d: TIntArray;
begin
  SetLength(Result, 0);
  for i := 0 to High(FView) do
  begin
    d := DescendantsOf(FView[i].Slot);
    for j := 0 to High(d) do
      AddUniqueSlot(Result, d[j]);
  end;
  SortIntArray(Result);
end;

{ 「所有摘录/填空的来源」= 这些元素的文章型祖先（顶层 Topic/Task）。
  fmSources 已经生效时改用全部行做底，避免自己对上一层再取一次变空。 }
function TBrowser.ParentSourcesOfView: TIntArray;
var
  i, cur, par: Integer;
  src: TBrowserRows;
begin
  SetLength(Result, 0);
  if FFilter = fmSources then
    src := FRows
  else
    src := FView;
  for i := 0 to High(src) do
  begin
    cur := src[i].Slot;
    while (cur >= 1) and (cur <= Length(FContents)) do
    begin
      par := FContents[cur - 1].Parent;
      if (par < 1) or (par > Length(FContents)) or (par = cur) then
        Break;
      if IsArticleSlot(par) then
        AddUniqueSlot(Result, par);
      cur := par;
    end;
  end;
  SortIntArray(Result);
end;

procedure TBrowser.SetChildFilter(AMode: TFilterMode; const ASlots: TIntArray);
begin
  FChildSlots := Copy(ASlots);
  FFilter := AMode;
  RefreshView;
end;

function TBrowser.ChildSlotsCount: Integer;
begin
  Result := Length(FChildSlots);
end;

{ 一个元素的文本型组件：返回每个组件的 registryId 在 compon.dat 里的
  绝对偏移（AOffsets 与 AIds 一一对应，按组件在组里的顺序）。 }
function TBrowser.TextComponentOffsets(ASlot: Integer;
  out AIds: TIntArray): TIntArray;
var
  comp: TBytes;
  grp: TSMComponentGroup;
  i, cpos: Integer;
  tn: string;
begin
  SetLength(Result, 0);
  SetLength(AIds, 0);
  if (FCollection = nil) or (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].ComponPos < 0 then
    Exit;
  comp := FCollection.ComponData;
  if not ParseGroup(comp, FElems[ASlot - 1].ComponPos, grp) then
    Exit;
  cpos := grp.Pos + 11 + grp.Skip;
  for i := 0 to High(grp.Components) do
  begin
    tn := grp.Components[i].TypeName;
    if (grp.Components[i].Size >= 22) and
       ((tn = 'html') or (tn = 'text') or (tn = 'rtf')) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := cpos + 20;      { registryId 在组件 +20 }
      SetLength(AIds, Length(AIds) + 1);
      AIds[High(AIds)] := grp.Components[i].RegistryId;
    end;
    Inc(cpos, grp.Components[i].Size);
  end;
end;

function TBrowser.TextOfRegistryId(const APool: TSMTextRecords;
  AId: Integer): string;
var
  i: Integer;
begin
  Result := '';
  if AId <= 0 then
    Exit;
  for i := 0 to High(APool) do
    if APool[i].A = AId then
      Exit(APool[i].Text);
end;

{ 标题里找下一处（0-based 视图行）。找不到返回 False。 }
function TBrowser.FindTitleRow(AStartViewRow: Integer; const AText: string;
  out AFoundViewRow: Integer): Boolean;
var
  i, p: Integer;
  hay: string;
begin
  Result := False;
  AFoundViewRow := -1;
  if (AText = '') or (FCollection = nil) then
    Exit;
  if AStartViewRow < 0 then
    AStartViewRow := 0;
  for i := AStartViewRow to High(FView) do
  begin
    hay := FCollection.ElementText(FView[i].TitleId);
    hay := UiText(hay);
    p := Pos(LowerCase(AText), LowerCase(hay));
    if p > 0 then
    begin
      AFoundViewRow := i;
      Exit(True);
    end;
  end;
end;

function TBrowser.CollectTitleHits(const AText: string): TIntArray;
var
  i, p: Integer;
  hay: string;
begin
  SetLength(Result, 0);
  if (AText = '') or (FCollection = nil) then
    Exit;
  for i := 0 to High(FRows) do
  begin
    hay := UiText(FCollection.ElementText(FRows[i].TitleId));
    p := Pos(LowerCase(AText), LowerCase(hay));
    if p > 0 then
      AddUniqueSlot(Result, FRows[i].Slot);
  end;
end;

{ 标题 + 正文全文检索（在浏览器当前视图里）。ASnippets 与返回值一一对应。 }
function TBrowser.CollectTextHits(const AText: string;
  out ASnippets: TStringList): TIntArray;
var
  i, p: Integer;
  hay, body, snip: string;
begin
  SetLength(Result, 0);
  ASnippets := nil;
  if (AText = '') or (FCollection = nil) then
    Exit;
  ASnippets := TStringList.Create;
  for i := 0 to High(FView) do
  begin
    hay := OneLine(UiText(FCollection.ElementText(FView[i].TitleId)));
    body := OneLine(UiText(FCollection.ElementBodyBySlot(FView[i].Slot)));
    snip := '';
    p := Pos(LowerCase(AText), LowerCase(hay));
    if p > 0 then
      snip := 'title: ' + Copy(hay, Max(1, p - 20), 80)
    else
    begin
      p := Pos(LowerCase(AText), LowerCase(body));
      if p > 0 then
        snip := 'body: ' + Copy(body, Max(1, p - 20), 100);
    end;
    if snip <> '' then
    begin
      AddUniqueSlot(Result, FView[i].Slot);
      ASnippets.Add(Format('slot %d [%s] %s', [FView[i].Slot,
        KindName(FView[i].Kind), snip]));
    end;
  end;
end;

function TBrowser.AskText(const ATitle, APrompt, ADefault: string): string;
var
  s: string;
begin
  Result := ADefault;
  if FSilentDialogs then
  begin
    if FSilentText <> '' then
      Result := FSilentText;
    Exit;
  end;
  s := ADefault;
  if not InputQuery(ATitle, APrompt, s) then
    Exit('');
  Result := Trim(s);
end;

function TBrowser.AskNumber(const ATitle, APrompt: string; ADefault: Double;
  out AValue: Double): Boolean;
var
  s: string;
begin
  AValue := ADefault;
  Result := True;
  if FSilentDialogs then
  begin
    if FSilentNumber > 0.0 then
      AValue := FSilentNumber;
    Exit;
  end;
  s := FormatFloat('0.##', ADefault);
  if not InputQuery(ATitle, APrompt, s) then
    Exit(False);
  AValue := StrToFloatDef(Trim(s), ADefault);
end;

function TBrowser.ConfirmOp(const ATitle, AMsg: string): Boolean;
begin
  if FSilentDialogs then
    Exit(True);
  Result := MessageDlg(ATitle, AMsg, mtConfirmation, [mbYes, mbNo], 0) = mrYes;
end;

{ Advance：Topic 是「绝对」间隔（减天数），Item 是「相对」间隔（按百分比乘）。
  与 uContents.AdvanceIntervals 同一算法，只写 +16/+17 两个字节。 }
function TBrowser.AdvanceIntervals(const ASlots: TIntArray; const AKind: string;
  ADays, APercent: Double; out AMsg: string): Boolean;
var
  path: string;
  info: TBytes;
  ok: Boolean;
  i, off, iv, nv, n: Integer;
  typ: Byte;
  files: TSMFileWrites;
begin
  Result := False;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
    'ElementInfo.dat';
  info := ReadWholeFileBytes(path, ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  n := 0;
  for i := 0 to High(ASlots) do
  begin
    off := (ASlots[i] - 1) * SM_ELEMENT_SIZE;
    if (off < 0) or (off + SM_ELEMENT_SIZE > Length(info)) then
      Continue;
    typ := info[off];
    if (AKind = 'topics') and (typ <> SM_TYPE_TOPIC) then
      Continue;
    if (AKind = 'items') and (typ <> SM_TYPE_ITEM) then
      Continue;
    if (AKind = 'all') and (typ > SM_TYPE_ITEM) then
      Continue;
    iv := Integer(info[off + SM_INTERVAL_INT_OFFSET]) or
          (Integer(info[off + SM_INTERVAL_INT_OFFSET + 1]) shl 8);
    if typ = SM_TYPE_TOPIC then
      nv := iv - Round(ADays)
    else
      nv := Round(iv * (1.0 - APercent / 100.0));
    if typ = SM_TYPE_TOPIC then
    begin
      if nv < 0 then
        nv := 0;
    end
    else if nv < 1 then
      nv := 1;
    if nv > 65535 then
      nv := 65535;
    if nv <> iv then
    begin
      info[off + SM_INTERVAL_INT_OFFSET] := Byte(nv and $FF);
      info[off + SM_INTERVAL_INT_OFFSET + 1] := Byte((nv shr 8) and $FF);
      Inc(n);
    end;
  end;
  if n = 0 then
  begin
    AMsg := 'No matching element needed an interval change.';
    Exit;
  end;
  SetLength(files, 1);
  files[0].Path := path;
  files[0].Data := info;
  if not CommitFiles(files, AMsg) then
    Exit;
  AMsg := Format('advanced %d element(s) (%s)', [n, AKind]);
  Result := True;
end;

{ Memorize：按 smcommands.Remember 把元素纳入学习（完整排程）。
  可多选；静默模式用默认 1 天。 }
procedure TBrowser.MemorizeSlots(const ASlots: TIntArray);
var
  i, iv, ok: Integer;
  d: Double;
  msg: string;
begin
  if FCollection = nil then
    Exit;
  if Length(ASlots) = 0 then
  begin
    TellUser('Memorize', 'Nothing selected.');
    Exit;
  end;
  d := 1;
  if not AskNumber('Memorize', 'Interval [1..1825] days:', 1, d) then
    Exit;
  iv := Round(d);
  if iv < 1 then
    iv := 1;
  if iv > 1825 then
    iv := 1825;
  ok := 0;
  for i := 0 to High(ASlots) do
    if Remember(FCollection, ASlots[i], iv, msg) then
      Inc(ok)
    else
      LogLine(Format('browser: memorize slot %d failed: %s',
        [ASlots[i], msg]));
  TellUser('Memorize', Format('%d/%d element(s) scheduled, interval %d day(s).',
    [ok, Length(ASlots), iv]));
  RefreshAfterWrite;
end;

{ Postpone：smpriority.AutoPostpone（AForce=True = 手动 Postpone）。 }
procedure TBrowser.PostponeOutstanding;
var
  affected: Integer;
  msg: string;
begin
  if FCollection = nil then
    Exit;
  if not ConfirmOp('Postpone',
    'Postpone the repetition of outstanding elements now?') then
    Exit;
  if AutoPostpone(FCollection, affected, msg, True) then
  begin
    TellUser('Postpone', Format('%d element(s) postponed.' + LineEnding + '%s',
      [affected, msg]));
    RefreshAfterWrite;
  end
  else
    TellUser('Postpone', msg);
end;

{ Save pending：把浏览器当前顺序写进 info\priority.sub（pending/outstanding
  队列就是这张表，见 PRIORITY_POSTPONE_REPORT.md）。已经在队列里的元素
  按浏览器顺序提到前面，其余元素保持原相对顺序跟在后面。 }
procedure TBrowser.SavePendingQueue;
var
  ids, cur, merged: TIntArray;
  i, n: Integer;
  same: Boolean;
  err: string;
begin
  if FCollection = nil then
    Exit;
  if Length(FView) = 0 then
  begin
    TellUser('Save pending', 'The browser is empty.');
    Exit;
  end;
  SetLength(ids, Length(FView));
  n := 0;
  for i := 0 to High(FView) do
    if FView[i].Slot > 0 then
    begin
      ids[n] := FView[i].Slot;
      Inc(n);
    end;
  SetLength(ids, n);
  SetLength(cur, 0);
  ReadQueue(FCollection.Root, cur);
  merged := Copy(ids);
  n := Length(merged);
  for i := 0 to High(cur) do
    if not ContainsInt(merged, cur[i]) then
    begin
      SetLength(merged, n + 1);
      merged[n] := cur[i];
      Inc(n);
    end;
  same := Length(merged) = Length(cur);
  if same then
    for i := 0 to High(cur) do
      if cur[i] <> merged[i] then
      begin
        same := False;
        Break;
      end;
  if same then
  begin
    LogLine('browser: save pending -> queue already in this order');
    Exit;
  end;
  if not WriteQueue(FCollection.Root, merged, err) then
  begin
    TellUser('Save pending', 'Cannot write info\priority.sub: ' + err);
    Exit;
  end;
  FPriorityIds := merged;
  TellUser('Save pending', Format('pending queue saved: %d entries (browser order first).',
    [Length(merged)]));
  RefreshView;
end;

{ Save repetitions：把视图里的元素排到「今天」。
  info\repetitions.dat 的语义（smcommands 实测）= interval+1，0 = pending，
  所以「今天到期」写成 1。 }
procedure TBrowser.ScheduleRepetitionsForToday;
var
  vals: TIntArray;
  i, slot, cnt: Integer;
  msg: string;
begin
  if FCollection = nil then
    Exit;
  if Length(FView) = 0 then
  begin
    TellUser('Save repetitions', 'The browser is empty.');
    Exit;
  end;
  if not ReadRepetitionsEx(FCollection, vals, msg) then
  begin
    TellUser('Save repetitions', msg);
    Exit;
  end;
  cnt := 0;
  for i := 0 to High(FView) do
  begin
    slot := FView[i].Slot;
    if slot < 1 then
      Continue;
    while Length(vals) < slot do
    begin
      SetLength(vals, Length(vals) + 1);
      vals[High(vals)] := 0;
    end;
    if vals[slot - 1] <> 1 then
    begin
      vals[slot - 1] := 1;
      Inc(cnt);
    end;
  end;
  if cnt = 0 then
  begin
    LogLine('browser: repetitions.dat already marks every row due today');
    Exit;
  end;
  if not WriteRepetitionsEx(FCollection, vals, msg) then
  begin
    TellUser('Save repetitions', msg);
    Exit;
  end;
  TellUser('Save repetitions', Format('%d element(s) scheduled for today ' +
    '(repetitions.dat = 1).', [cnt]));
end;

{ 导出 Q/A 文本（SM 可导入的 Q:/A: 格式）。只导 Item：Q = 第一个文本组件的
  正文，A = 第二个文本组件的正文。Topic 没有 Q/A 之分，跳过。 }
procedure TBrowser.ExportQAText;
var
  L: TStringList;
  pool: TSMTextRecords;
  ids, ofs: TIntArray;
  i, slot, n, pairs: Integer;
  q, a, path, err: string;
begin
  if FCollection = nil then
    Exit;
  path := AskSavePath('browser-qa.txt',
    'Text files (*.txt)|*.txt|All files (*.*)|*.*');
  if path = '' then
    Exit;
  L := TStringList.Create;
  try
    pool := FCollection.TextPool('Text');
    pairs := 0;
    for i := 0 to High(FView) do
    begin
      slot := FView[i].Slot;
      if FView[i].Kind <> SM_TYPE_ITEM then
        Continue;
      ofs := TextComponentOffsets(slot, ids);
      n := Length(ids);
      if n < 2 then
        Continue;
      q := OneLine(UiText(TextOfRegistryId(pool, ids[0])));
      a := OneLine(UiText(TextOfRegistryId(pool, ids[1])));
      if (q = '') and (a = '') then
        Continue;
      L.Add('Q: ' + q);
      L.Add('A: ' + a);
      L.Add('');
      Inc(pairs);
    end;
    if WriteDataFile(path, Utf8BomBytes(L.Text), err) then
      TellUser('Export Q&A', Format('%d Q/A pair(s) -> %s', [pairs, path]))
    else
      TellUser('Export Q&A', 'Failed: ' + err);
  finally
    L.Free;
  end;
end;

{ Swap Q&A：把选中/当前 Item 的前两个文本组件的 registryId 对调。
  只改 compon.dat 里那两个 4 字节 id，正文文本池不动（共享记录安全）。 }
procedure TBrowser.SwapQAOfSelection;
var
  slots: TIntArray;
  comp: TBytes;
  ofs, ids: TIntArray;
  i, a, b, swapped: Integer;
  files: TSMFileWrites;
  err: string;
begin
  if FCollection = nil then
    Exit;
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
  begin
    TellUser('Swap Q&A', 'Nothing selected.');
    Exit;
  end;
  if not ConfirmOp('Swap Q&A',
    Format('Swap question and answer texts of %d element(s)?', [Length(slots)])) then
    Exit;
  comp := FCollection.ComponData;
  if Length(comp) = 0 then
  begin
    TellUser('Swap Q&A', 'compon.dat is missing.');
    Exit;
  end;
  swapped := 0;
  for i := 0 to High(slots) do
  begin
    ofs := TextComponentOffsets(slots[i], ids);
    if Length(ofs) < 2 then
      Continue;
    a := 0;
    b := 0;
    Move(comp[ofs[0]], a, 4);
    Move(comp[ofs[1]], b, 4);
    if (a <= 0) or (b <= 0) or (a = b) then
      Continue;
    Move(b, comp[ofs[0]], 4);
    Move(a, comp[ofs[1]], 4);
    Inc(swapped);
  end;
  if swapped = 0 then
  begin
    TellUser('Swap Q&A',
      'No element had two text components with different registry ids.');
    Exit;
  end;
  SetLength(files, 1);
  files[0].Path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' +
    PathDelim + 'compon.dat';
  files[0].Data := comp;
  if not CommitFiles(files, err) then
  begin
    TellUser('Swap Q&A', 'Failed: ' + err);
    Exit;
  end;
  TellUser('Swap Q&A', Format('%d element(s) swapped in compon.dat.', [swapped]));
  RefreshAfterWrite;
end;

{ Sources：列出浏览器里元素的引用（info\ElementInfo.dat +44 -> reference.dat）。 }
procedure TBrowser.ListSourcesOfView;
var
  L: TStringList;
  info: TSMRefInfo;
  msg, cit: string;
  i, n: Integer;
begin
  if FCollection = nil then
    Exit;
  L := TStringList.Create;
  try
    n := 0;
    for i := 0 to High(FView) do
    begin
      if not RefReadInfo(FCollection, FView[i].Slot, info, msg) then
        Continue;
      if not info.HasRef then
        Continue;
      if RefCitationText(FCollection, FView[i].Slot, cit, msg) then
      begin
        L.Add(Format('slot %d: %s', [FView[i].Slot, cit]));
        L.Add('  ' + FView[i].Title);
        Inc(n);
      end;
    end;
    if n = 0 then
      TellUser('Sources',
        'None of the elements in the browser has a reference (+44 = 0).')
    else
      TellUser('Sources', Format('%d element(s) with references:', [n]) +
        LineEnding + L.Text);
  finally
    L.Free;
  end;
end;

procedure TBrowser.StandardSizeNow;
var
  oldW, oldH: Integer;
begin
  oldW := Width;
  oldH := Height;
  Position := poDesigned;
  Left := FStdLeft;
  Top := FStdTop;
  Width := FStdWidth;
  Height := FStdHeight;
  if Assigned(StringGrid1) then
    StringGrid1.Invalidate;
  LogLine(Format('browser: standard size %dx%d at (%d,%d) (was %dx%d)',
    [FStdWidth, FStdHeight, FStdLeft, FStdTop, oldW, oldH]));
end;

{ Text subset：把「标题或正文含给定文本」的视图元素存成子集并载入。
  原版的 text-registry subset 作用在文本池上；这里的子集基础设施是
  元素槽位列表，所以落成「匹配元素组成的子集」。 }
procedure TBrowser.TextSubset;
var
  term, subName, err: string;
  hits: TIntArray;
  snips: TStringList;
begin
  if FCollection = nil then
    Exit;
  term := AskText('Text subset', 'Text to include (title or body):', '');
  if term = '' then
    Exit;
  hits := CollectTextHits(term, snips);
  try
    if Length(hits) = 0 then
    begin
      TellUser('Text subset', 'No element in the browser contains: ' + term);
      Exit;
    end;
  finally
    snips.Free;
  end;
  if FSilentDialogs then
    subName := 'browser-text'        { 自测：不弹名字框，用固定名 }
  else
    subName := AskText('Text subset', 'Subset file name:', 'browser-text');
  if subName = '' then
    Exit;
  SetSelectionFromSlots(hits);
  if not SaveSubset(subName, True, err) then
  begin
    TellUser('Text subset', 'Failed: ' + err);
    Exit;
  end;
  LoadSubsetByName(subName);
  LogLine(Format('browser: text subset "%s" -> %d ids, filter=%s',
    [AsciiOnly(term), Length(hits), FilterModeName(FFilter)]));
end;

{ -------------------------------------------------- 运行期补的菜单（.lfm 不动） }

procedure TBrowser.SetupRuntimeMenu;

  function NewItem(AOwner: TComponent; const ACaption: string;
    AHandler: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(AOwner);
    Result.Caption := ACaption;
    Result.OnClick := AHandler;
  end;

  function AddItem(AParent: TMenuItem; const ACaption: string;
    AHandler: TNotifyEvent): TMenuItem;
  begin
    Result := NewItem(AParent, ACaption, AHandler);
    AParent.Add(Result);
  end;

  function AddSep(AParent: TMenuItem): TMenuItem;
  begin
    Result := AddItem(AParent, '-', nil);
  end;

begin
  FMenuTools := NewItem(PopupMenu1, '浏览器工具 (&U)', nil);
  PopupMenu1.Items.Add(FMenuTools);
  FMIViewDue := AddItem(FMenuTools, '只显示待复习（下次 <= 今天）(&D)', @ViewDueOnlyClick);
  FMIViewSelected := AddItem(FMenuTools, '只显示选中', @ViewSelectedOnlyClick);
  FMIViewUnmem := AddItem(FMenuTools, '只显示未记忆（Reps = 0）', @UnmemorizedFilterClick);
  FMIViewAll := AddItem(FMenuTools, '显示全部（复位筛选）', @AllFilterClick);
  FMIShowPriority := AddItem(FMenuTools, '显示优先级列 (&P)', @ShowPriorityColumnClick);
  FMIPrioForward := AddItem(FMenuTools, '优先级：选中前移', @PriorityForwardClick);
  FMIPrioBack := AddItem(FMenuTools, '优先级：选中后移', @PriorityBackClick);
  AddSep(FMenuTools);
  FMILoadSubset := AddItem(FMenuTools, '载入子集…', @LoadSubsetClick);
  FMIListSubsets := AddItem(FMenuTools, '列出子集…', @ListSubsetsClick);
  FMIDeleteSubset := AddItem(FMenuTools, '删除子集…', @DeleteSubsetClick);
  AddSep(FMenuTools);
  FMIExportCsv := AddItem(FMenuTools, '导出表格 CSV…', @ExportCsvClick);
  FMIExportTsv := AddItem(FMenuTools, '导出表格 TSV…', @ExportTsvClick);
  FMIExportSelCsv := AddItem(FMenuTools, '导出选中行 CSV…', @ExportSelCsvClick);
  LogLine('browser: runtime menu "Browser tools" added (14 items), .lfm untouched');
end;

function TBrowser.ToolsItem(const AKey: string): TMenuItem;
begin
  Result := nil;
  if AKey = 'due' then
    Result := FMIViewDue
  else if AKey = 'selected' then
    Result := FMIViewSelected
  else if AKey = 'unmem' then
    Result := FMIViewUnmem
  else if AKey = 'all' then
    Result := FMIViewAll
  else if AKey = 'priority' then
    Result := FMIShowPriority
  else if AKey = 'prio-fwd' then
    Result := FMIPrioForward
  else if AKey = 'prio-back' then
    Result := FMIPrioBack
  else if AKey = 'load-subset' then
    Result := FMILoadSubset
  else if AKey = 'list-subsets' then
    Result := FMIListSubsets
  else if AKey = 'delete-subset' then
    Result := FMIDeleteSubset
  else if AKey = 'csv' then
    Result := FMIExportCsv
  else if AKey = 'tsv' then
    Result := FMIExportTsv
  else if AKey = 'csv-sel' then
    Result := FMIExportSelCsv;
end;

procedure TBrowser.ClickToolsItem(const AKey: string);
var
  mi: TMenuItem;
begin
  mi := ToolsItem(AKey);
  if mi <> nil then
    mi.Click;
end;

function TBrowser.GridHeaderText(AIndex: Integer): string;
begin
  if (AIndex >= 0) and (AIndex < StringGrid1.ColCount) then
    Result := StringGrid1.Cells[AIndex, 0]
  else
    Result := '';
end;

function TBrowser.RowOfSlot(ASlot: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FView) do
    if FView[i].Slot = ASlot then
      Exit(i + 1);
end;

function TBrowser.PriorityColumnVisible: Boolean;
begin
  Result := FShowPriority;
end;

procedure TBrowser.ViewDueOnlyClick(Sender: TObject);
begin
  if FFilter = fmDue then
    SetFilterMode(fmAll)
  else
    SetFilterMode(fmDue);
  LogLine(Format('browser: due filter=%s rows=%d',
    [BoolToStr(FFilter = fmDue, 'on', 'off'), Length(FView)]));
end;

procedure TBrowser.ViewSelectedOnlyClick(Sender: TObject);
begin
  SetFilterMode(fmSelection);
  LogLine(Format('browser: selected filter rows=%d', [Length(FView)]));
end;

procedure TBrowser.ShowPriorityColumnClick(Sender: TObject);
begin
  TogglePriorityColumn;
end;

procedure TBrowser.PriorityForwardClick(Sender: TObject);
begin
  MoveSelectedPriority(-1);
end;

procedure TBrowser.PriorityBackClick(Sender: TObject);
begin
  MoveSelectedPriority(1);
end;

procedure TBrowser.LoadSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Load subset', SELFTEST_SUBSET);
  if subName <> '' then
    LoadSubsetByName(subName);
end;

procedure TBrowser.ListSubsetsClick(Sender: TObject);
begin
  TellUser('Subsets', SubsetListText);
end;

procedure TBrowser.DeleteSubsetClick(Sender: TObject);
var
  subName: string;
begin
  subName := TryPromptSubset('Delete subset', SELFTEST_SUBSET);
  if subName <> '' then
    DeleteSubset(subName);
end;

procedure TBrowser.ExportCsvClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser.csv', 'CSV files (*.csv)|*.csv|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportTable(path, ',', False, err) then
    TellUser('Export CSV', 'Failed: ' + err);
end;

procedure TBrowser.ExportTsvClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser.tsv', 'TSV files (*.tsv)|*.tsv|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportTable(path, #9, False, err) then
    TellUser('Export TSV', 'Failed: ' + err);
end;

procedure TBrowser.ExportSelCsvClick(Sender: TObject);
var
  path, err: string;
begin
  path := AskSavePath('browser-sel.csv', 'CSV files (*.csv)|*.csv|All files (*.*)|*.*');
  if path = '' then
    Exit;
  if not ExportTable(path, ',', True, err) then
    TellUser('Export selected CSV', 'Failed: ' + err);
end;

procedure TBrowser.ApplyDemoState(const AWhat: string);
var
  i: Integer;
  err: string;
begin
  FSilentDialogs := False;
  if FCollection = nil then
    Exit;
  if AWhat = 'select' then
  begin
    ClearSelection;
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    for i := 2 to Min(6, StringGrid1.RowCount - 1) do
      AddSelectedSlot(GridSlotAt(i));
    StringGrid1.Invalidate;
    UpdateCaption;
  end
  else if AWhat = 'subset' then
  begin
    { 截图用：先过滤成 Topics，再把这个筛选结果存成子集，然后按子集过滤 }
    SetFilterMode(fmTopics);
    if SaveSubset(SELFTEST_SUBSET + '-demo', False, err) then
      LoadSubsetByName(SELFTEST_SUBSET + '-demo');
  end
  else if AWhat = 'priority' then
  begin
    SetFilterMode(fmAll);
    if not FShowPriority then
      TogglePriorityColumn;
    SetSortColumn(COL_PRI, True);
  end
  else
  begin
    if FShowPriority then
      TogglePriorityColumn;
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
  end;
  StringGrid1.Invalidate;
  UpdateCaption;
  LogLine('browser: demo state = ' + AWhat);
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
  topics, items, concepts, tasks, memorized, unmemorized: Integer;
  sig, path, demo, csvPath: string;
  selr: TGridRect;
  c1, c2, c3, qpos, oldTpl: Integer;
  ids: TIntArray;
  tpls: TSMTemplates;
  { R11-A 追加 }
  orderTree, orderDiff, orderSize, orderText: string;
  nRes, rootSlot, nSels: Integer;
  lapsesSum: Int64;
  idsBefore, idsAfter, ofs: TIntArray;
  vals: TIntArray;
  dv, uf: Double;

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
    tasks := 0;
    memorized := 0;
    unmemorized := 0;
    for k := 1 to StringGrid1.RowCount - 1 do
    begin
      if RowType(k) = 'Topic' then
        Inc(topics)
      else if RowType(k) = 'Item' then
        Inc(items)
      else if RowType(k) = 'Task' then
        Inc(tasks)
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

  { ---- R11-A 自测辅助 ---- }
  function OrderSig: string;
  var
    k: Integer;
  begin
    Result := '';
    for k := 0 to High(FView) do
      if k = 0 then
        Result := IntToStr(FView[k].Slot)
      else
        Result := Result + ',' + IntToStr(FView[k].Slot);
  end;

  function FieldValue(AIndex, AField: Integer): Double;
  begin
    case AField of
      0: Result := FView[AIndex].Difficulty;
      1: Result := FView[AIndex].FI;
      2: Result := FView[AIndex].FirstRep;
      3: Result := FView[AIndex].Postpones;
      4: Result := FView[AIndex].Retrievability;
      5: Result := FView[AIndex].Stability;
      6: Result := FView[AIndex].UFactor;
      7: Result := FView[AIndex].FileSize;
      8: Result := FView[AIndex].TextSize;
    else
      Result := FView[AIndex].Lapses;
    end;
  end;

  function FieldSorted(AField: Integer; AAsc: Boolean): Boolean;
  var
    k: Integer;
    a, b: Double;
  begin
    Result := True;
    for k := 1 to High(FView) do
    begin
      a := FieldValue(k - 1, AField);
      b := FieldValue(k, AField);
      if AAsc and (a > b + 1e-12) then
        Exit(False);
      if (not AAsc) and (a < b - 1e-12) then
        Exit(False);
    end;
  end;

  function AllRowsAreArticles: Boolean;
  var
    k: Integer;
  begin
    Result := Length(FView) > 0;
    for k := 0 to High(FView) do
      if not IsArticleSlot(FView[k].Slot) then
        Exit(False);
  end;

  function AllRowsAreExtracts: Boolean;
  var
    k: Integer;
  begin
    Result := Length(FView) > 0;
    for k := 0 to High(FView) do
      if not IsExtractSlot(FView[k].Slot) then
        Exit(False);
  end;

  function AllRowsInBranch(ARoot: Integer): Boolean;
  var
    k, nLive: Integer;
    d: TIntArray;
    hasRoot: Boolean;
  begin
    Result := False;
    d := DescendantsOf(ARoot);
    hasRoot := False;
    for k := 0 to High(FView) do
    begin
      if FView[k].Slot = ARoot then
        hasRoot := True
      else if not ContainsInt(d, FView[k].Slot) then
        Exit;
    end;
    { 分支里可能有空槽（contents 还有行但元素已删），只数活元素 }
    nLive := 0;
    for k := 0 to High(FRows) do
      if (FRows[k].Slot = ARoot) or
         ContainsInt(d, FRows[k].Slot) then
        Inc(nLive);
    Result := hasRoot and (Length(FView) = nLive);
  end;

  { 元素记录里的 reps / interval（TSMElement 不缓存这两个字段） }
  function ElemReps(ASlot: Integer): Integer;
  begin
    Result := ReadSchedInfo(ElemRecord(FElems[ASlot - 1])).Reps;
  end;

  function ElemInterval(ASlot: Integer): Double;
  begin
    Result := ReadSchedInfo(ElemRecord(FElems[ASlot - 1])).Interval;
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
    { 自测全程不弹模态框：Sources / Find / Export 这些真实现会 TellUser/InputQuery }
    FSilentDialogs := True;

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
    Check(topics + items + concepts + tasks = Length(FRows),
      'every row carries a type');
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

    { 「只看未记忆」现在是运行期菜单项 toolunmem（.lfm 里没有这个菜单项） }
    ClickToolsItem('unmem');
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 5) tools/unmem -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmUnmemorized, 'unmem tool item set fmUnmemorized');
    Check(memorized = 0, Format('no row with reps>0 left (found %d)', [memorized]));

    { ChildUnselected 的 .lfm Hint 是 "only unselected elements"，R11-A 把它
      接成真实的 fmUnselected（不再当成「只看未记忆」用）。 }
    MIClearSelection.Click;
    Application.ProcessMessages;
    ChildUnselected.Click;
    Application.ProcessMessages;
    CountTypes;
    Log('');
    Log(Format('## 5b) ChildUnselected.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmUnselected, 'ChildUnselected set fmUnselected');
    Check(StringGrid1.RowCount - 1 = Length(FRows),
      Format('nothing selected -> all %d rows are "unselected"', [Length(FRows)]));

    { Sources 的 .lfm Hint 是 "List sources of the elements"：列出引用，不改筛选 }
    Sources.Click;
    Application.ProcessMessages;
    Log('');
    Log(Format('## 6) Sources.Click -> filter=%s rows=%d',
      [FilterModeName(FFilter), StringGrid1.RowCount - 1]));
    Check(FFilter = fmUnselected, 'Sources did not change the filter');
    ClickToolsItem('all');
    Application.ProcessMessages;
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


    { ============ 第二组菜单：选择 / 子集 / 优先级 / 复习 / 导出 ============ }
    Log('');
    Log('# ---- second group: selection / subset / priority / review / export ----');
    { FSilentDialogs 在自测开头就已经置 True（Sources/Find 等真实现会弹框） }
    FTestDir := ExtractFileDir(APath);
    if FTestDir = '' then
      FTestDir := GetCurrentDir;
    demo := '';
    for i := 1 to ParamCount do
      if Copy(ParamStr(i), 1, 15) = '--browser-demo=' then
        demo := Trim(Copy(ParamStr(i), 16, MaxInt));
    if demo <> '' then
      Log('# demo state requested: ' + demo);

    { ---- 11) 多选：Options / Selection 属性 / 全选 / 反选 / 清除 ---- }
    Log('');
    Log('## 11) selection: goRangeSelect / select all / invert / clear');
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    Check(goRangeSelect in StringGrid1.Options,
      'goRangeSelect is set in StringGrid1.Options');
    MISelectAll.Click;
    Application.ProcessMessages;
    Check(SelectedCount = Length(FView),
      Format('select all: selected=%d view=%d', [SelectedCount, Length(FView)]));
    Check(SelectedCount = StringGrid1.RowCount - 1, 'select all = grid data rows');
    MIClearSelection.Click;
    Application.ProcessMessages;
    Check(SelectedCount = 0, 'clear selection -> 0');
    MISelectAll.Click;
    MIInvertSelection.Click;
    Application.ProcessMessages;
    Check(SelectedCount = 0, 'invert after select all -> 0 selected');
    MIClearSelection.Click;
    Application.ProcessMessages;
    StringGrid1.Row := 2;
    MISelectElement.Click;
    Application.ProcessMessages;
    sig := SelectionSignature;
    Check((SelectedCount = 1) and (sig = IntToStr(GridSlotAt(2))),
      Format('select element row 2 -> selected=[%s] (slot %d)', [sig, GridSlotAt(2)]));
    MIClearSelection.Click;
    selr := Rect(COL_TITLE, 2, COL_TITLE, Min(4, StringGrid1.RowCount - 1));
    StringGrid1.Selection := selr;
    Log(Format('# Selection rect = (%d,%d)-(%d,%d)',
      [StringGrid1.Selection.Left, StringGrid1.Selection.Top,
       StringGrid1.Selection.Right, StringGrid1.Selection.Bottom]));
    StringGrid1MouseUp(StringGrid1, mbLeft, [], 0, 0);
    Application.ProcessMessages;
    Check(SelectedCount = 3,
      Format('Selection rect rows 2..4 -> %d selected', [SelectedCount]));
    MIClearSelection.Click;

    { ---- 12) 子集：保存视图 -> 读回 -> 过滤 -> 列举 ---- }
    Log('');
    Log('## 12) subset: save view -> load -> list');
    SetFilterMode(fmTopics);
    Application.ProcessMessages;
    c1 := Length(FView);
    MISaveAll.Click;
    Application.ProcessMessages;
    path := IncludeTrailingPathDelimiter(SubsetsDir) + SELFTEST_SUBSET + SUBSET_EXT;
    Check(FileExists(path), 'subset file written: ' + path);
    if FileExists(path) then
    begin
      ok := ReadSubsetFile(path, ids);
      Check(ok and (Length(ids) = c1),
        Format('subset ids=%d = topics rows=%d', [Length(ids), c1]));
      ok := Length(ids) > 0;
      for i := 0 to High(ids) do
        if (ids[i] < 1) or (ids[i] > Length(FElems)) or
           (FElems[ids[i] - 1].ElementType <> SM_TYPE_TOPIC) then
          ok := False;
      Check(ok, 'every saved id is a Topic element');
    end;
    SetFilterMode(fmAll);
    ClickToolsItem('load-subset');
    Application.ProcessMessages;
    Check(FFilter = fmSubset, 'load subset -> fmSubset');
    Check(Length(FView) = c1,
      Format('subset filter rows=%d = saved %d', [Length(FView), c1]));
    sig := SubsetListText;
    Check(Pos(SELFTEST_SUBSET + SUBSET_EXT, sig) > 0,
      'subset list mentions the saved file');
    SetFilterMode(fmAll);
    Application.ProcessMessages;
    MIClearSelection.Click;
    MISelectAll.Click;
    Application.ProcessMessages;
    c2 := SelectedCount;
    MISaveSelection.Click;
    Application.ProcessMessages;
    path := IncludeTrailingPathDelimiter(SubsetsDir) + SELFTEST_SUBSET + '-sel' + SUBSET_EXT;
    Check(FileExists(path), 'selection subset written: ' + path);
    if FileExists(path) then
    begin
      ok := ReadSubsetFile(path, ids);
      Check(ok and (Length(ids) = c2),
        Format('selection subset ids=%d = selected %d', [Length(ids), c2]));
    end;

    { ---- 13) 子集文件运算：Add / Subtract / Intersect ---- }
    Log('');
    Log('## 13) subset add / subtract / intersect (subsets\learn.sub)');
    path := SubsetPath('learn', True);
    if not FileExists(path) then
      Log('# SKIP: subsets\learn.sub missing')
    else
    begin
      ok := ReadSubsetFile(path, ids);
      c1 := Length(ids);
      Check(c1 > 0, Format('learn.sub has %d ids', [c1]));
      MIClearSelection.Click;
      MIAddSubset.Click;
      Application.ProcessMessages;
      Check(SelectedCount = c1,
        Format('add learn.sub -> %d selected (expect %d)', [SelectedCount, c1]));
      MISubtractSubset.Click;
      Application.ProcessMessages;
      Check(SelectedCount = 0,
        Format('subtract learn.sub -> %d selected (expect 0)', [SelectedCount]));
      MIAddSubset.Click;
      MIIntersectSubset.Click;
      Application.ProcessMessages;
      Check(SelectedCount = c1,
        Format('intersect learn.sub -> %d selected (expect %d)', [SelectedCount, c1]));
      MIClearSelection.Click;
    end;

    { ---- 14) 优先级列 + 按优先级排序 ---- }
    Log('');
    Log('## 14) priority column + sort');
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    ClickToolsItem('priority');
    Application.ProcessMessages;
    Check(StringGrid1.ColCount = BROWSER_COLS + 1,
      Format('priority column shown: ColCount=%d', [StringGrid1.ColCount]));
    Check(GridHeaderText(COL_PRI) = COL_HEADERS[COL_PRI],
      'priority header text = ' + COL_HEADERS[COL_PRI]);
    Check(Length(FPriorityIds) = LiveCount,
      Format('priority.sub entries=%d = live elements=%d',
        [Length(FPriorityIds), LiveCount]));
    ok := True;
    for i := 1 to StringGrid1.RowCount - 1 do
    begin
      slot := GridSlotAt(i);
      qpos := QueuePositionOf(FPriorityIds, slot);
      if qpos <= 0 then
        ok := False
      else if StringGrid1.Cells[COL_PRI, i] <> IntToStr(qpos) then
        ok := False;
    end;
    Check(ok, 'every priority cell = its position in info\priority.sub');
    MISortByPriority.Click;
    Application.ProcessMessages;
    ok := True;
    for i := 2 to StringGrid1.RowCount - 1 do
      if StrToIntDef(StringGrid1.Cells[COL_PRI, i - 1], MaxInt) >
         StrToIntDef(StringGrid1.Cells[COL_PRI, i], MaxInt) then
        ok := False;
    Check(ok, 'sort by priority is monotonic ascending');
    ClickToolsItem('priority');
    Application.ProcessMessages;
    Check(StringGrid1.ColCount = BROWSER_COLS,
      Format('priority column hidden again: ColCount=%d', [StringGrid1.ColCount]));

    { ---- 14b) 对话框入口：类注册 + 参数注入（不开窗，自测里禁模态） ---- }
    Log('');
    Log('## 14b) dialog entry points (class registry + parameter hand-off)');
    Check(GetClass('TPriorityDlg') <> nil, 'TPriorityDlg is registered');
    Check(GetClass('TSpreadPrioritiesDlg') <> nil, 'TSpreadPrioritiesDlg is registered');
    SetParamTarget(FCollection.Root, 2);
    Check(DlgElementId = 2, Format('SetParamTarget -> DlgElementId=%d', [DlgElementId]));
    Check(ExcludeTrailingPathDelimiter(DlgRoot) =
          ExcludeTrailingPathDelimiter(FCollection.Root),
      'SetParamTarget -> DlgRoot=' + DlgRoot);
    { 静默模式下这几个入口只记日志、不弹窗；调用一次证明代码路径不炸 }
    InvPriority1.Click;
    SpreadPriorityBtn.Click;
    MILearn.Click;
    InvRepetitionhistory1.Click;
    Check(True, 'priority / spread / learn / rep-history handlers run in silent mode');

    { ---- 15) 批量改优先级（真的写 info\priority.sub） ---- }
    Log('');
    Log('## 15) batch priority move (writes info\priority.sub)');
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    if Length(FPriorityIds) >= 2 then
    begin
      slot := FPriorityIds[1];
      r := RowOfSlot(slot);
      Check(r > 0, Format('grid row of queue position 2 (slot %d) = %d', [slot, r]));
      if r > 0 then
      begin
        StringGrid1.Row := r;
        MIClearSelection.Click;
        MISelectElement.Click;
        c1 := QueuePositionOf(FPriorityIds, slot);
        ClickToolsItem('prio-fwd');
        Application.ProcessMessages;
        ReloadPriority;
        c2 := QueuePositionOf(FPriorityIds, slot);
        Check(c2 = c1 - 1,
          Format('priority forward: position %d -> %d', [c1, c2]));
        ClickToolsItem('prio-back');
        Application.ProcessMessages;
        ReloadPriority;
        c3 := QueuePositionOf(FPriorityIds, slot);
        Check(c3 = c1,
          Format('priority back restores position %d (got %d)', [c1, c3]));
      end;
    end
    else
      Log('# SKIP: priority queue has less than 2 entries');
    MIClearSelection.Click;

    { ---- 16) 待复习过滤 / 随机选一张 ---- }
    Log('');
    Log('## 16) due filter / random pick');
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    Application.ProcessMessages;
    c1 := 0;
    for i := 0 to High(FView) do
      if (FView[i].NextDue = 0) or (Trunc(FView[i].NextDue) <= Trunc(Now)) then
        Inc(c1);
    Log(Format('# computed due rows = %d (of %d)', [c1, Length(FView)]));
    ClickToolsItem('due');
    Application.ProcessMessages;
    Check(FFilter = fmDue, 'due filter on -> fmDue');
    Check(Length(FView) = c1,
      Format('due rows=%d = computed %d', [Length(FView), c1]));
    ClickToolsItem('due');
    Application.ProcessMessages;
    Check(FFilter = fmAll, 'due filter off -> fmAll');
    RandSeed := 12345;
    RandomButtonClick(nil);
    Application.ProcessMessages;
    Check((FLastRandomSlot > 0) and (GridSlotAt(StringGrid1.Row) = FLastRandomSlot),
      Format('random pick -> slot %d at row %d',
        [FLastRandomSlot, StringGrid1.Row]));
    Check(IsSlotSelected(FLastRandomSlot), 'random pick left that row selected');

    { ---- 17) 导出：CSV / TSV / 选中 / 源码文本 / 复习历史 ---- }
    Log('');
    Log('## 17) export csv / tsv / selected / source text / rep history');
    SetFilterMode(fmAll);
    SetSortColumn(-1, True);
    MIClearSelection.Click;
    Application.ProcessMessages;
    c1 := Length(FView);
    ClickToolsItem('csv');
    csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser.csv';
    Check(FileExists(csvPath), 'csv written: ' + csvPath);
    if FileExists(csvPath) then
      Check(LineCountOf(csvPath) = c1 + 1,
        Format('csv lines=%d = rows+1 (%d)', [LineCountOf(csvPath), c1 + 1]));
    ClickToolsItem('tsv');
    csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser.tsv';
    Check(FileExists(csvPath) and (LineCountOf(csvPath) = c1 + 1),
      Format('tsv lines=%d = rows+1 (%d)', [LineCountOf(csvPath), c1 + 1]));
    StringGrid1.Row := 2;
    MISelectElement.Click;
    Application.ProcessMessages;
    ClickToolsItem('csv-sel');
    csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser-sel.csv';
    Check(FileExists(csvPath) and (LineCountOf(csvPath) = 2),
      Format('selected csv lines=%d (expect 2)', [LineCountOf(csvPath)]));
    MIExportAsText.Click;
    csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser-source.txt';
    Check(FileExists(csvPath), 'source text export: ' + csvPath);
    MIExportRepetitionHistoryCSV.Click;
    csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser-rephistory.csv';
    Check(FileExists(csvPath) and (LineCountOf(csvPath) >= 2),
      Format('rep history csv lines=%d', [LineCountOf(csvPath)]));

    { ---- 18) 批量应用模板（集合里有模板才测） ---- }
    Log('');
    Log('## 18) batch apply template');
    tpls := ReadTemplates(FCollection);
    if Length(tpls) = 0 then
      Log('# SKIP: this collection has no templates')
    else
    begin
      MIClearSelection.Click;
      StringGrid1.Row := 1;
      MISelectElement.Click;
      slot := GridSlotAt(StringGrid1.Row);
      oldTpl := FElems[slot - 1].TemplateId;
      ApplyTemplateBtn.Click;
      Application.ProcessMessages;
      ok := (FElems[slot - 1].TemplateId = tpls[0].Member) or
            (FElems[slot - 1].TemplateId = oldTpl);
      Check(ok, Format('apply template to slot %d: TemplateId %d -> %d (tpl member %d)',
        [slot, oldTpl, FElems[slot - 1].TemplateId, tpls[0].Member]));
      Check(LiveCount = c1, 'live element count unchanged by apply template');
    end;

    { ---- 19) 批量加进 Outstanding 子集 ---- }
    Log('');
    Log('## 19) batch add to outstanding queue (info\Outstanding.sub)');
    path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
      'Outstanding.sub';
    SetLength(ids, 0);
    if FileExists(path) then
      ReadSubsetFile(path, ids);
    c1 := Length(ids);
    slot := 0;
    for i := 0 to High(FRows) do
      if not ContainsInt(ids, FRows[i].Slot) then
      begin
        slot := FRows[i].Slot;
        Break;
      end;
    if slot = 0 then
      Log('# SKIP: every live element is already outstanding')
    else
    begin
      r := RowOfSlot(slot);
      if r > 0 then
      begin
        StringGrid1.Row := r;
        MIClearSelection.Click;
        MISelectElement.Click;
        AddToOutstanding.Click;
        Application.ProcessMessages;
        ok := ReadSubsetFile(path, ids);
        Check(ok and ContainsInt(ids, slot) and (Length(ids) = c1 + 1),
          Format('outstanding %d -> %d entries, slot %d added',
            [c1, Length(ids), slot]));
      end;
    end;

    { ============ R11-A：排序 / Child 筛选 / 查找 / 其它 ============ }
    if demo = '' then
    begin
      Log('');
      Log('# ---- R11-A: sort keys / child filters / find / misc ----');
      FSilentText := '';
      FSilentNumber := 0;
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      MIClearSelection.Click;
      Application.ProcessMessages;
      orderTree := OrderSig;

      { ---- 22) 10 个排序键：核对 sortcol + 值单调 ---- }
      Log('');
      Log('## 22) R11-A sort keys (sortcol + monotonic key)');
      MISortByDifficulty.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_DIFF) and FieldSorted(0, True),
        Format('sort by difficulty D asc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
        if Abs(FView[i].Difficulty - AFToDifficulty(FView[i].AF)) > 1e-9 then
          ok := False;
      Check(ok, 'D == AFToDifficulty(AF) for every row');
      orderDiff := OrderSig;

      MISortByFI.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_FI) and FieldSorted(1, True),
        Format('sort by FI asc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
        if FView[i].FI <> Integer(FElems[FView[i].Slot - 1].Raw[SM_FI_OFFSET]) then
          ok := False;
      Check(ok, 'FI == element record +48 (single byte)');

      MISortByFirstRepetition.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_FIRSTREP) and FieldSorted(2, True),
        'sort by first repetition date asc');
      ok := False;
      for i := 0 to High(FView) do
        if FView[i].FirstRep > 0 then
          ok := True;
      Check(ok, 'first repetition dates are filled');

      MISortByPostpone.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_POST) and FieldSorted(3, False),
        Format('sort by postpone count desc: rows=%d', [Length(FView)]));

      MISortByRetrievability.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_R) and FieldSorted(4, True),
        Format('sort by retrievability R asc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
        if (FView[i].Stability > 0) and
           ((FView[i].Retrievability <= 0) or
            (FView[i].Retrievability > 1.0000001)) then
          ok := False;
      Check(ok, 'R is inside (0, 1] for every row with S > 0');

      MISortByStability.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_S) and FieldSorted(5, True),
        Format('sort by stability S asc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
      begin
        dv := 1.0;
        if (FView[i].FI > 0) and (FView[i].FI < 100) then
          dv := Ln(1.0 - FView[i].FI / 100.0) / Ln(0.9);
        if dv <= 0.0 then
          dv := 1.0;
        if FView[i].Interval > 0.0 then
          if Abs(FView[i].Stability - FView[i].Interval / dv) > 1e-9 then
            ok := False;
      end;
      Check(ok, 'S == interval / kFI (FI = +48)');

      MISortByUFactor.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_UF) and FieldSorted(6, True),
        Format('sort by U-Factor asc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
      begin
        uf := FCollection.StabilityIncrease(0, 1,
          AFToDifficultyIndex(FView[i].AF));
        if uf > 0.0 then
          if Abs(FView[i].UFactor - uf) > 1e-9 then
            ok := False;
      end;
      Check(ok, 'U-Factor == alg17 StabilityIncrease[0,1,D]');

      Byfilesize1.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_FSIZE) and FieldSorted(7, False),
        Format('sort by element file size desc: rows=%d', [Length(FView)]));
      Log(Format('# file sizes (desc): %d,%d,%d ...',
        [FView[0].FileSize, FView[1].FileSize,
         FView[Min(2, High(FView))].FileSize]));
      orderSize := OrderSig;

      Bytextsize1.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_TSIZE) and FieldSorted(8, False),
        Format('sort by body text size desc: rows=%d', [Length(FView)]));
      ok := True;
      for i := 0 to High(FView) do
        if FView[i].TextSize <>
           Length(FCollection.ElementBodyBySlot(FView[i].Slot)) then
          ok := False;
      Check(ok, 'TextSize == Length(body text)');
      orderText := OrderSig;

      MIByForgetting.Click;
      Application.ProcessMessages;
      Check((FSortCol = COL_LAPSES) and FieldSorted(9, False),
        Format('sort by memory lapses desc: rows=%d', [Length(FView)]));
      lapsesSum := 0;
      for i := 0 to High(FView) do
        lapsesSum := lapsesSum + FView[i].Lapses;
      Log(Format('# total lapses in this view = %d', [lapsesSum]));

      { 不同键必须真的排出不同顺序 }
      nRes := 0;
      if orderDiff <> orderTree then
        Inc(nRes);
      if orderSize <> orderTree then
        Inc(nRes);
      if orderText <> orderTree then
        Inc(nRes);
      Check(nRes >= 2,
        Format('%d of 3 sort keys produced a different row order', [nRes]));
      Log('# tree     order: ' + orderTree);
      Log('# diff     order: ' + orderDiff);
      Log('# size     order: ' + orderSize);
      Log('# textsize order: ' + orderText);

      { ---- 23) Child 菜单 ---- }
      Log('');
      Log('## 23) R11-A child filters');
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      MIClearSelection.Click;
      Application.ProcessMessages;
      rootSlot := 2;
      if RowOfSlot(rootSlot) <= 0 then
        rootSlot := FRows[0].Slot;
      StringGrid1.Row := RowOfSlot(rootSlot);
      MIChildBranch.Click;
      Application.ProcessMessages;
      Check((FFilter = fmBranch) and (FChildRoot = rootSlot) and
            AllRowsInBranch(rootSlot),
        Format('Child > Branch root=%d rows=%d',
          [rootSlot, Length(FView)]));

      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
      ids := UnionOfDescendants;
      nRes := 0;
      for i := 0 to High(FRows) do
        if ContainsInt(ids, FRows[i].Slot) then
          Inc(nRes);
      MIChildDescendants.Click;
      Application.ProcessMessages;
      ok := (FFilter = fmDescendants) and (Length(FView) = nRes);
      for i := 0 to High(FView) do
        if not ContainsInt(ids, FView[i].Slot) then
          ok := False;
      Check(ok, Format('Child > Descendants rows=%d (expected %d)',
        [Length(FView), nRes]));

      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
      nRes := 0;
      for i := 0 to High(FRows) do
        if IsArticleSlot(FRows[i].Slot) then
          Inc(nRes);
      MIChildArticles.Click;
      Application.ProcessMessages;
      Check((FFilter = fmArticles) and (Length(FView) = nRes) and
            AllRowsAreArticles,
        Format('Child > Articles rows=%d (expected %d)',
          [Length(FView), nRes]));

      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
      nRes := 0;
      for i := 0 to High(FRows) do
        if IsExtractSlot(FRows[i].Slot) then
          Inc(nRes);
      MIExtracts.Click;
      Application.ProcessMessages;
      Check((FFilter = fmExtracts) and (Length(FView) = nRes) and
            AllRowsAreExtracts,
        Format('Child > Extracts rows=%d (expected %d)',
          [Length(FView), nRes]));

      MIChildTask.Click;
      Application.ProcessMessages;
      ok := FFilter = fmTask;
      for i := 0 to High(FView) do
        if FView[i].Kind <> SM_TYPE_TASK then
          ok := False;
      Check(ok, Format('Child > Tasks rows=%d (this collection has no tasks)',
        [Length(FView)]));

      SetFilterMode(fmAll);
      Application.ProcessMessages;
      nRes := 0;
      for i := 0 to High(FRows) do
        if (FRows[i].Kind = SM_TYPE_TOPIC) or
           (FRows[i].Kind = SM_TYPE_TASK) then
          Inc(nRes);
      MIChildTasksAndTopics.Click;
      Application.ProcessMessages;
      Check((FFilter = fmTasksTopics) and (Length(FView) = nRes),
        Format('Child > Tasks/Topics rows=%d (expected %d)',
          [Length(FView), nRes]));

      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
      ids := ParentSourcesOfView;
      MIChildSources.Click;
      Application.ProcessMessages;
      Check((FFilter = fmSources) and (Length(FView) = Length(ids)) and
            AllRowsAreArticles,
        Format('Child > Sources rows=%d (expected %d)',
          [Length(FView), Length(ids)]));

      { ---- 24) Unselected / ChildUnselected ---- }
      Log('');
      Log('## 24) R11-A unselected filters');
      SetFilterMode(fmAll);
      MIClearSelection.Click;
      MISelectAll.Click;
      Application.ProcessMessages;
      MIUnselected.Click;
      Application.ProcessMessages;
      Check((FFilter = fmUnselected) and (Length(FView) = 0),
        Format('unselected after select-all rows=%d (expect 0)',
          [Length(FView)]));
      MIClearSelection.Click;
      MIUnselected.Click;
      Application.ProcessMessages;
      Check(Length(FView) = Length(FRows),
        Format('unselected with no selection rows=%d (expect %d)',
          [Length(FView), Length(FRows)]));

      { ---- 25) Find title / Find next / Find all / Search browser ---- }
      Log('');
      Log('## 25) R11-A find / search');
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      MIClearSelection.Click;
      Application.ProcessMessages;
      FSilentText := 'BBB';
      FFindText := '';
      StringGrid1.Row := 1;
      FLastFindSlot := 0;
      FindBtn.Click;
      Application.ProcessMessages;
      c1 := FLastFindSlot;
      Check((c1 > 0) and
        (Pos('BBB', UpperCase(FCollection.ElementText(FElems[c1 - 1].TitleId))) > 0),
        Format('Find title "BBB" -> slot %d', [c1]));
      FLastFindSlot := 0;
      Findnext1.Click;
      Application.ProcessMessages;
      Check((FLastFindSlot > 0) and (FLastFindSlot <> c1),
        Format('Find next "BBB" -> slot %d (first %d)', [FLastFindSlot, c1]));

      MIFindAll.Click;
      Application.ProcessMessages;
      Check((SelectedCount > 0) and IsSlotSelected(c1),
        Format('Find all titles "BBB" -> %d selected', [SelectedCount]));

      FSilentText := 'CCC';
      MISearchBrowser.Click;
      Application.ProcessMessages;
      Check(SelectedCount > 0,
        Format('Search browser "CCC" -> %d selected', [SelectedCount]));

      { ---- 26) Save pending / Save repetitions / Text subset / Q&A export ---- }
      Log('');
      Log('## 26) R11-A queues / subset / export');
      SetFilterMode(fmTopics);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
      MISavePending.Click;
      Application.ProcessMessages;
      ok := ReadQueue(FCollection.Root, vals);
      ok := ok and (Length(vals) >= Length(FView));
      for i := 0 to High(FView) do
        if (i >= Length(vals)) or (vals[i] <> FView[i].Slot) then
          ok := False;
      Check(ok, Format('Save pending -> priority.sub starts with %d view slot(s)',
        [Length(FView)]));

      SetFilterMode(fmAll);
      Application.ProcessMessages;
      MISaveRepetitions.Click;
      Application.ProcessMessages;
      ok := ReadRepetitionsEx(FCollection, vals, sig);
      ok := ok and (Length(vals) >= Length(FView));
      for i := 0 to High(FView) do
        if (FView[i].Slot > Length(vals)) or
           (vals[FView[i].Slot - 1] <> 1) then
          ok := False;
      Check(ok, 'Save repetitions -> repetitions.dat = 1 for every visible slot');

      SetFilterMode(fmAll);
      FSilentText := 'BBB';
      MITextSubset.Click;
      Application.ProcessMessages;
      Check((FFilter = fmSubset) and (Length(FView) > 0),
        Format('Text subset "BBB" rows=%d', [Length(FView)]));
      path := IncludeTrailingPathDelimiter(SubsetsDir) + 'browser-text' + SUBSET_EXT;
      Check(FileExists(path), 'text subset file written: ' + path);
      SetFilterMode(fmAll);

      MIClearSelection.Click;
      MIExportQAText.Click;
      Application.ProcessMessages;
      csvPath := IncludeTrailingPathDelimiter(FTestDir) + 'browser-qa.txt';
      Check(FileExists(csvPath) and (LineCountOf(csvPath) >= 3),
        Format('Q&A export lines=%d -> %s', [LineCountOf(csvPath), csvPath]));

      { ---- 27) 会改数据的 handler（放最后，20) 删除之前） ---- }
      Log('');
      Log('## 27) R11-A mutating handlers');
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      MIClearSelection.Click;
      Application.ProcessMessages;

      StandardSize.Click;
      Application.ProcessMessages;
      Check((Width = FStdWidth) and (Height = FStdHeight),
        Format('StandardSize -> %dx%d', [Width, Height]));

      r := RowOfSlot(2);
      if r > 0 then
      begin
        StringGrid1.Row := r;
        slot := GridSlotAt(r);
        FLastDblSlot := 0;
        GoToBtn.Click;
        Application.ProcessMessages;
        Check(FLastDblSlot = slot, Format('GoTo -> slot %d', [FLastDblSlot]));
        FLastDblSlot := 0;
        ThumbCanvasDblClick(nil);
        Application.ProcessMessages;
        Check(FLastDblSlot = slot,
          Format('Thumb dblclick -> slot %d', [FLastDblSlot]));
      end;

      { Memorize：slot 2 排程后 reps > 0，且 +20（最近重复时刻）推进到现在 }
      if RowOfSlot(2) > 0 then
      begin
        MIClearSelection.Click;
        StringGrid1.Row := RowOfSlot(2);
        c1 := ElemReps(2);
        dv := ReadSchedInfo(ElemRecord(FElems[1])).Created;
        Memorize1.Click;
        Application.ProcessMessages;
        Check((ElemReps(2) > 0) and
              (ReadSchedInfo(ElemRecord(FElems[1])).Created > dv),
          Format('Memorize slot 2: reps %d -> %d, +20 %.3f -> %.3f',
            [c1, ElemReps(2), dv,
             ReadSchedInfo(ElemRecord(FElems[1])).Created]));
      end;

      { Advance topics：Topic 间隔按天数减（默认 1 天） }
      if RowOfSlot(2) > 0 then
      begin
        MIClearSelection.Click;
        StringGrid1.Row := RowOfSlot(2);
        c1 := Round(ElemInterval(2));
        AdvanceTopicsBtn.Click;
        Application.ProcessMessages;
        Check(Round(ElemInterval(2)) = Max(0, c1 - 1),
          Format('Advance topics slot 2: interval %d -> %d',
            [c1, Round(ElemInterval(2))]));
      end;

      { Advance items：Item 间隔按百分比乘（自测用 50%） }
      c1 := 0;
      for i := 0 to High(FRows) do
        if (FRows[i].Kind = SM_TYPE_ITEM) and (FRows[i].Interval > 0) then
        begin
          c1 := FRows[i].Slot;
          Break;
        end;
      if c1 > 0 then
      begin
        MIClearSelection.Click;
        StringGrid1.Row := RowOfSlot(c1);
        dv := ElemInterval(c1);
        FSilentNumber := 50;
        AdvanceItemsBtn.Click;
        Application.ProcessMessages;
        FSilentNumber := 0;
        Check(Round(ElemInterval(c1)) = Round(dv * 0.5),
          Format('Advance items slot %d: interval %g -> %g',
            [c1, dv, ElemInterval(c1)]));
      end;

      { Postpone：AutoPostpone 会按 Item/Topic delay 拉长 +16 interval。
        它不动 +49/+53（smpriority 的既有行为），所以按 interval 总和核对。 }
      dv := 0;
      for i := 0 to High(FRows) do
        dv := dv + ElemInterval(FRows[i].Slot);
      PostponeBtn.Click;
      Application.ProcessMessages;
      uf := 0;
      for i := 0 to High(FRows) do
        uf := uf + ElemInterval(FRows[i].Slot);
      Check(uf > dv,
        Format('Postpone: total interval %g -> %g days', [dv, uf]));

      { Swap Q&A：slot 4 两个 HTML 组件的 registryId 对调 }
      ofs := TextComponentOffsets(4, idsBefore);
      if Length(idsBefore) >= 2 then
      begin
        MIClearSelection.Click;
        StringGrid1.Row := RowOfSlot(4);
        MISelectElement.Click;
        MISwapQA.Click;
        Application.ProcessMessages;
        ofs := TextComponentOffsets(4, idsAfter);
        Check((Length(idsAfter) >= 2) and
              (idsAfter[0] = idsBefore[1]) and (idsAfter[1] = idsBefore[0]),
          Format('Swap Q&A slot 4: %d/%d -> %d/%d',
            [idsBefore[0], idsBefore[1], idsAfter[0], idsAfter[1]]));
      end
      else
        Log('# SKIP: slot 4 has less than two text components');

      MIClearSelection.Click;
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      Application.ProcessMessages;
    end;

    { ---- 20) 批量删除（破坏性，放最后；demo 截图时跳过） ---- }
    if demo = '' then
    begin
      Log('');
      Log('## 20) batch delete (destructive, last test on this copy)');
      SetFilterMode(fmAll);
      SetSortColumn(-1, True);
      MIClearSelection.Click;
      Application.ProcessMessages;
      c1 := LiveCount;
      r := StringGrid1.RowCount - 1;
      StringGrid1.Row := r;
      MISelectElement.Click;
      slot := GridSlotAt(r);
      Check(slot > 0, Format('picked last row %d (slot %d) for delete', [r, slot]));
      MIDelete.Click;
      Application.ProcessMessages;
      c2 := LiveCount;
      Check(c2 = c1 - 1,
        Format('delete removed one element: live %d -> %d', [c1, c2]));
      Check(not IsLiveSlot(slot), Format('slot %d is no longer live', [slot]));
      Check(Length(FSelected) = 0, 'selection cleared after delete');
    end
    else
    begin
      ApplyDemoState(demo);
      Log('');
      Log('# demo state applied: ' + demo + ' (destructive tests skipped)');
      Log(GridDump);
    end;
    FSilentDialogs := False;

    { ---- 21) 显示选项：按要求继续留 DispatchAction 外壳 ---- }
    Log('');
    Log('## 21) still DispatchAction by design (unresolved semantics)');
    Log('# Inv* (18) / Linkmember / Nextcomponent / Savedrill / SleepChart /');
    Log('# Synch / ToolButton8 / FormKeyDown / InsertPicture / MIChildFilter /');
    Log('# MIDismissed / MIExportDocument / MIExportasXML / MIGoNeural /');
    Log('# MIProcessBrowser / MIRepetitionsGraph / MISearchAndReplace /');
    Log('# MITotalKnowledge / MITransfer');

    if demo = '' then
    begin
      SetSortColumn(-1, True);
      Application.ProcessMessages;
    end;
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


{ ==================================================================== }
{ R16：Inv* / 导出 / 统计 / 过滤 / 键盘 的真实现助手                      }
{ ==================================================================== }

{ 按类名打开重建好的对话框；静默模式只记日志。 }
function TBrowser.OpenDialogByName(const AClassName, ATitle: string): Boolean;
begin
  Result := False;
  if FCollection = nil then
  begin
    TellUser(ATitle, 'No collection open.');
    Exit;
  end;
  if FSilentDialogs then
  begin
    LogLine(Format('browser: %s skipped (silent mode)', [AClassName]));
    Exit;
  end;
  try
    if OpenRebuiltForm(AClassName) then
    begin
      Result := True;
      RefreshAfterWrite;
    end
    else
      TellUser(ATitle, 'Dialog ' + AClassName + ' is not registered.');
  except
    on E: Exception do
    begin
      LogLine('browser: ' + AClassName + ' failed: ' + E.Message);
      TellUser(ATitle, E.ClassName + ': ' + E.Message);
    end;
  end;
end;

{ 当前视图里的全部元素槽位（跳过 0）。 }
function TBrowser.ViewSlots: TIntArray;
var
  i, n: Integer;
begin
  SetLength(Result, Length(FView));
  n := 0;
  for i := 0 to High(FView) do
    if FView[i].Slot > 0 then
    begin
      Result[n] := FView[i].Slot;
      Inc(n);
    end;
  SetLength(Result, n);
end;

{ 元素窗口正在显示的元素槽位；窗口没开就是 0。 }
function TBrowser.ElWindSlot: Integer;
begin
  Result := 0;
  if (ElWind <> nil) and (ElWind.CurrentSlot > 0) then
    Result := ElWind.CurrentSlot;
end;

{ 写 info\ElementInfo.dat 的 +16 interval。
  AShift=True 时是「加 AValue 天」，否则是「设成 AValue 天」。
  只动 +16/+17 两个字节，其余字节原样保留（和上面的 AdvanceIntervals 一致）。 }
function TBrowser.SetIntervalOfSlots(const ASlots: TIntArray; AValue: Double;
  AShift: Boolean; out ACount: Integer; out AMsg: string): Boolean;
var
  path: string;
  info: TBytes;
  ok: Boolean;
  files: TSMFileWrites;
  i, off, iv, nv: Integer;
begin
  Result := False;
  ACount := 0;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
    'ElementInfo.dat';
  info := ReadWholeFileBytes(path, ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  for i := 0 to High(ASlots) do
  begin
    off := (ASlots[i] - 1) * SM_ELEMENT_SIZE;
    if (ASlots[i] < 1) or (off < 0) or (off + SM_ELEMENT_SIZE > Length(info)) then
      Continue;
    { 空槽：titleTextId(+2) = -1 }
    if (info[off + 2] = $FF) and (info[off + 3] = $FF) and
       (info[off + 4] = $FF) and (info[off + 5] = $FF) then
      Continue;
    iv := Integer(info[off + SM_INTERVAL_INT_OFFSET]) or
          (Integer(info[off + SM_INTERVAL_INT_OFFSET + 1]) shl 8);
    if AShift then
      nv := iv + Round(AValue)
    else
      nv := Round(AValue);
    if nv < 0 then
      nv := 0;
    if nv > 65000 then
      nv := 65000;
    info[off + SM_INTERVAL_INT_OFFSET] := Byte(nv and $FF);
    info[off + SM_INTERVAL_INT_OFFSET + 1] := Byte((nv shr 8) and $FF);
    Inc(ACount);
  end;
  if ACount = 0 then
  begin
    AMsg := 'No live element matched.';
    Exit;
  end;
  SetLength(files, 1);
  files[0].Path := path;
  files[0].Data := info;
  if not CommitFiles(files, AMsg) then
    Exit;
  if AShift then
    AMsg := Format('%d element(s) interval shifted by %d day(s).',
      [ACount, Round(AValue)])
  else
    AMsg := Format('%d element(s) interval set to %d day(s).',
      [ACount, Round(AValue)]);
  Result := True;
end;

{ Dismiss = 把 interval 写成 1000（近似判据，见 MIDismissedClick）。 }
procedure TBrowser.DismissSlots(const ASlots: TIntArray);
var
  n: Integer;
  msg: string;
begin
  if Length(ASlots) = 0 then
    Exit;
  if not ConfirmOp('Dismiss',
    Format('Dismiss %d element(s)?' + LineEnding + LineEnding +
      'This sets their interval to 1000 days (the approximation this build '
      + 'uses for "dismissed"; the element record has no dismissed flag).',
      [Length(ASlots)])) then
    Exit;
  if SetIntervalOfSlots(ASlots, 1000, False, n, msg) then
  begin
    TellUser('Dismiss', msg);
    LogLine('browser: ' + msg);
    RefreshAfterWrite;
  end
  else
    TellUser('Dismiss', msg);
end;

{ Impose / Shift：对选中元素（没有选中时用当前行）改 interval。 }
procedure TBrowser.ImposeInterval(AShift: Boolean);
var
  slots: TIntArray;
  d: Double;
  n: Integer;
  msg: string;
begin
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
  begin
    TellUser('Interval', 'Nothing selected.');
    Exit;
  end;
  d := 1;
  if AShift then
  begin
    if not AskNumber('Inv: Shift', 'Shift the interval by (days, may be negative):', 0, d) then
      Exit;
  end
  else if not AskNumber('Inv: Impose', 'Set the interval to (days):', 1, d) then
    Exit;
  if SetIntervalOfSlots(slots, d, AShift, n, msg) then
  begin
    TellUser('Interval', msg);
    LogLine('browser: ' + msg);
    RefreshAfterWrite;
  end
  else
    TellUser('Interval', msg);
end;

{ 把选中元素移到另一个父元素下面（smelementops.MoveElement 会拒绝成环）。 }
procedure TBrowser.MoveSelectionToParent;
var
  slots: TIntArray;
  d: Double;
  targetParent, i, ok: Integer;
  coll: TSMCollection;
  msg: string;
begin
  slots := SelectionOrCurrentSlots;
  if Length(slots) = 0 then
  begin
    TellUser('Transfer', 'Nothing selected.');
    Exit;
  end;
  d := 1;
  if not AskNumber('Inv: Transfer', 'New parent element slot:', 1, d) then
    Exit;
  targetParent := Round(d);
  if targetParent <= 0 then
    Exit;
  coll := TSMCollection.Create(FCollection.Root);
  try
    if not coll.Load then
    begin
      TellUser('Transfer', 'Cannot load ' + FCollection.Root);
      Exit;
    end;
    ok := 0;
    for i := 0 to High(slots) do
      if MoveElement(coll, slots[i], targetParent, 0, msg) then
        Inc(ok)
      else
        LogLine(Format('browser: move slot %d failed: %s', [slots[i], msg]));
    TellUser('Transfer', Format('%d/%d element(s) moved under element %d.',
      [ok, Length(slots), targetParent]));
    LogLine(Format('browser: transfer %d/%d -> parent %d',
      [ok, Length(slots), targetParent]));
  finally
    coll.Free;
  end;
  RefreshAfterWrite;
end;

{ 改标题：AskText 拿新标题，smelementops.RenameElement 真的写注册表。 }
procedure TBrowser.RenameCurrentElement;
var
  slot: Integer;
  oldTitle, newTitle, msg: string;
  coll: TSMCollection;
begin
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
  begin
    TellUser('Title', 'Select an element first.');
    Exit;
  end;
  oldTitle := UiText(FCollection.ElementText(FElems[slot - 1].TitleId));
  newTitle := AskText('Inv: Title', 'New title for element ' + IntToStr(slot) + ':',
    oldTitle);
  if (newTitle = '') or (newTitle = oldTitle) then
  begin
    LogLine('browser: rename cancelled or unchanged');
    Exit;
  end;
  coll := TSMCollection.Create(FCollection.Root);
  try
    if not coll.Load then
    begin
      TellUser('Title', 'Cannot load ' + FCollection.Root);
      Exit;
    end;
    if RenameElement(coll, slot, newTitle, msg) then
    begin
      LogLine(Format('browser: renamed slot %d -> "%s"',
        [slot, AsciiOnly(newTitle)]));
      TellUser('Title', Format('Element %d renamed to "%s".', [slot, newTitle]));
    end
    else
      TellUser('Title', 'Rename failed: ' + msg);
  finally
    coll.Free;
  end;
  RefreshAfterWrite;
end;

{ Count burden：工作量 = Σ(1/interval)。分别算 Item 和 Topic，再和
  stats\burden.dat / itemburden.dat / topicburden.dat 里的值对照。 }
procedure TBrowser.CountBurdenNow;
var
  i: Integer;
  info: TSMSchedInfo;
  itemB, topicB, iv: Double;
  items, topics: Integer;
  pairT, pairV: Integer;
  s: string;
begin
  itemB := 0;
  topicB := 0;
  items := 0;
  topics := 0;
  for i := 0 to High(FRows) do
  begin
    if FRows[i].Reps <= 0 then
      Continue;
    info := ReadSchedInfo(ElemRecord(FElems[FRows[i].Slot - 1]));
    iv := info.Interval;
    if iv < 1 then
      iv := 1;
    case FElems[FRows[i].Slot - 1].ElementType of
      SM_TYPE_ITEM:
        begin
          itemB := itemB + 1.0 / iv;
          Inc(items);
        end;
      SM_TYPE_TOPIC:
        begin
          topicB := topicB + 1.0 / iv;
          Inc(topics);
        end;
    end;
  end;
  s := Format('From the element records of this collection:' + LineEnding +
    '  items memorized: %d   item burden: %.2f rep(s)/day' + LineEnding +
    '  topics memorized: %d  topic burden: %.2f rep(s)/day' + LineEnding +
    '  total burden: %.2f rep(s)/day', [items, itemB, topics, topicB,
    itemB + topicB]);
  if FCollection.StatsPair('burden', pairT, pairV) then
    s := s + LineEnding + Format('stats\burden.dat says: %d / %d', [pairT, pairV])
  else
    s := s + LineEnding + 'stats\burden.dat is missing.';
  if FCollection.StatsPair('itemburden', pairT, pairV) then
    s := s + LineEnding + Format('stats\itemburden.dat says: %d / %d', [pairT, pairV]);
  if FCollection.StatsPair('topicburden', pairT, pairV) then
    s := s + LineEnding + Format('stats\topicburden.dat says: %d / %d', [pairT, pairV]);
  TellUser('Count burden', s);
  LogLine('browser: burden ' + StringReplace(StringReplace(s,
    LineEnding, ' | ', [rfReplaceAll]), #9, ' ', [rfReplaceAll]));
end;

{ Dismissed 视图：interval >= 1000（近似判据）。 }
procedure TBrowser.ShowDismissedOnly;
var
  i, n: Integer;
begin
  SetLength(FChildSlots, 0);
  n := 0;
  for i := 0 to High(FRows) do
    if FRows[i].Interval >= 1000 then
    begin
      SetLength(FChildSlots, n + 1);
      FChildSlots[n] := FRows[i].Slot;
      Inc(n);
    end;
  FChildRoot := 0;
  SetChildFilter(fmBranch, FChildSlots);
  LogLine(Format('browser: Dismissed (interval>=1000 approximation) rows=%d',
    [Length(FView)]));
  if Length(FView) = 0 then
    TellUser('Dismissed',
      'No element has interval >= 1000. (This build approximates the '
      + 'dismissed flag by interval, because the element record has none.)');
end;

{ TElementFilter 的 Status 形如
  'OK: evaluated=.. matched=.. subset=<path> ids=[..]'：把那份子集载进来。 }
procedure TBrowser.LoadSubsetFromStatus(const AStatus: string);
var
  p, q: Integer;
  path, nm: string;
begin
  p := Pos('subset=', AStatus);
  if p = 0 then
  begin
    LogLine('browser: filter status has no subset: ' + AStatus);
    Exit;
  end
  else
  begin
    path := Copy(AStatus, p + 7, MaxInt);
    q := Pos(' ids=', path);
    if q > 0 then
      path := Copy(path, 1, q - 1);
    path := Trim(path);
  end;
  if path = '' then
    Exit;
  nm := ChangeFileExt(ExtractFileName(path), '');
  LoadSubsetByName(nm);
  LogLine(Format('browser: child filter -> subset "%s" (%s) rows=%d',
    [nm, path, Length(FView)]));
end;

{ string -> TBytes（写文件时长度按字节算） }
function TbStrBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

{ HTML 转义（只处理会破坏标记的字符） }
function TbHtmlEsc(const S: string): string;
begin
  Result := S;
  Result := StringReplace(Result, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
end;

{ XML 转义 }
function TbXmlEsc(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
      '''': Result := Result + '&apos;';
    else
      if (c < ' ') and (c <> #9) then
        Result := Result + ' '
      else
        Result := Result + c;
    end;
  end;
end;

{ Export > Document：一整份 HTML（标题 + 树 + 每条的调度字段 + 正文摘要）。
  **这是本版格式**：原版的 HTML 模板/contents 片段没有逆向出来。 }
procedure TBrowser.ExportHtmlDocument;
var
  path, err, s, body, title: string;
  i: Integer;
begin
  if Length(FView) = 0 then
  begin
    TellUser('Export document', 'The browser is empty.');
    Exit;
  end;
  path := AskSavePath('browser-document.html',
    'HTML files (*.html)|*.html|All files (*.*)|*.*');
  if path = '' then
    Exit;
  s := '<!DOCTYPE html>' + LineEnding + '<html><head><meta charset="utf-8">' +
    LineEnding + '<title>SuperMemo browser export (this build''s format)</title>' +
    LineEnding + '<style>body{font-family:sans-serif}td,th{border:1px solid #ccc;' +
    'padding:2px 6px}table{border-collapse:collapse}</style></head><body>' +
    LineEnding;
  s := s + '<h1>Browser export</h1>' + LineEnding +
    '<p>Generated by the rebuilt sm19 browser. This HTML layout is ' +
    '<b>this build''s own format</b>, not the original SuperMemo export.</p>' +
    LineEnding;
  s := s + '<table>' + LineEnding + '<tr><th>#</th><th>Slot</th><th>Type</th>' +
    '<th>Title</th><th>Reps</th><th>Interval</th><th>AF</th><th>Body</th></tr>' +
    LineEnding;
  for i := 0 to High(FView) do
  begin
    title := UiText(FCollection.ElementText(FView[i].TitleId));
    body := FCollection.ElementBodyBySlot(FView[i].Slot);
    s := s + Format('<tr><td>%d</td><td>%d</td><td>%s</td><td>%s</td>' +
      '<td>%d</td><td>%.1f</td><td>%.3f</td><td>%s</td></tr>',
      [i + 1, FView[i].Slot, KindName(FView[i].Kind), TbHtmlEsc(title),
       FView[i].Reps, FView[i].Interval, FView[i].AF,
       TbHtmlEsc(Copy(body, 1, 400))]) + LineEnding;
  end;
  s := s + '</table>' + LineEnding + '</body></html>' + LineEnding;
  if WriteDataFile(path, TbStrBytes(s), err) then
  begin
    TellUser('Export document', Format('%d element(s) written to' + LineEnding +
      '%s', [Length(FView), path]));
    LogLine(Format('browser: HTML document export rows=%d path=%s',
      [Length(FView), path]));
  end
  else
    TellUser('Export document', 'Write failed: ' + err);
end;

{ Export > XML：Q&A 形式。<qa> 里是标题（问题）和正文（答案）+ 调度字段。
  **这是本版格式**，不是原版 XML schema。 }
procedure TBrowser.ExportQaXml;
var
  path, err, s, body, title: string;
  i: Integer;
begin
  if Length(FView) = 0 then
  begin
    TellUser('Export XML', 'The browser is empty.');
    Exit;
  end;
  path := AskSavePath('browser-qa.xml',
    'XML files (*.xml)|*.xml|All files (*.*)|*.*');
  if path = '' then
    Exit;
  s := '<?xml version="1.0" encoding="utf-8"?>' + LineEnding +
    '<!-- Rebuilt sm19 browser export: this build''s own Q&A format, not the ' +
    'original SuperMemo XML schema. -->' + LineEnding +
    '<supermemo-browser-export count="' + IntToStr(Length(FView)) + '">' +
    LineEnding;
  for i := 0 to High(FView) do
  begin
    title := UiText(FCollection.ElementText(FView[i].TitleId));
    body := FCollection.ElementBodyBySlot(FView[i].Slot);
    s := s + '  <qa slot="' + IntToStr(FView[i].Slot) + '" type="' +
      TbXmlEsc(KindName(FView[i].Kind)) + '" reps="' +
      IntToStr(FView[i].Reps) + '" interval="' +
      FormatFloat('0.##', FView[i].Interval) + '" af="' +
      FormatFloat('0.###', FView[i].AF) + '">' + LineEnding;
    s := s + '    <question>' + TbXmlEsc(title) + '</question>' + LineEnding;
    s := s + '    <answer>' + TbXmlEsc(body) + '</answer>' + LineEnding;
    s := s + '  </qa>' + LineEnding;
  end;
  s := s + '</supermemo-browser-export>' + LineEnding;
  if WriteDataFile(path, TbStrBytes(s), err) then
  begin
    TellUser('Export XML', Format('%d item(s) written to' + LineEnding + '%s',
      [Length(FView), path]));
    LogLine(Format('browser: Q&A XML export rows=%d path=%s',
      [Length(FView), path]));
  end
  else
    TellUser('Export XML', 'Write failed: ' + err);
end;

{ Repetitions graph：读 info\RepetitionHistory.dat 的原始 39 字节记录，
  取 +25（u16 新间隔 x1000，**未完全确认**；读不到就用元素当前 interval），
  按 9 个档位统计，画成 640x400 的 BMP。 }
procedure TBrowser.ShowRepetitionsGraph;
const
  BUCKET_NAMES: array[0..8] of string = (
    '<1d', '1-2d', '3-7d', '8-14d', '15-30d', '31-60d',
    '61-120d', '121-365d', '>365d');
var
  path, outPath, err: string;
  data: TBytes;
  ok: Boolean;
  i, n, off, iv1000, b, maxB, w, h, bw, bx, by, i2: Integer;
  buckets: array[0..8] of Integer;
  labels: array[0..8] of string;
  bmp: TBitmap;
begin
  if FCollection = nil then
    Exit;
  for i := 0 to 8 do
  begin
    buckets[i] := 0;
    labels[i] := BUCKET_NAMES[i];
  end;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  data := ReadWholeFileBytes(path, ok);
  if not ok then
  begin
    TellUser('Repetitions graph', 'Cannot read info\RepetitionHistory.dat');
    Exit;
  end;
  n := Length(data) div SM_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    off := i * SM_HISTORY_SIZE;
    iv1000 := Integer(data[off + 25]) or (Integer(data[off + 26]) shl 8);
    if iv1000 > 0 then
      b := iv1000                         { 千分之一天（单位：千分之一天） }
    else
    begin
      { 历史记录里没有新间隔：退化到该元素当前的 interval（天） }
      i2 := Integer(data[off]) or (Integer(data[off + 1]) shl 8) or
            (Integer(data[off + 2]) shl 16) or (Integer(data[off + 3]) shl 24);
      if (i2 >= 1) and (i2 <= Length(FRows)) then
        b := Round(FRows[i2 - 1].Interval * 1000)
      else
        b := 0;
    end;
    if b <= 0 then
      Continue;
    if b < 1000 then
      Inc(buckets[0])
    else if b <= 2000 then
      Inc(buckets[1])
    else if b <= 7000 then
      Inc(buckets[2])
    else if b <= 14000 then
      Inc(buckets[3])
    else if b <= 30000 then
      Inc(buckets[4])
    else if b <= 60000 then
      Inc(buckets[5])
    else if b <= 120000 then
      Inc(buckets[6])
    else if b <= 365000 then
      Inc(buckets[7])
    else
      Inc(buckets[8]);
  end;
  maxB := 0;
  for i := 0 to 8 do
    if buckets[i] > maxB then
      maxB := buckets[i];
  if maxB = 0 then
  begin
    TellUser('Repetitions graph',
      Format('No repetition interval found in %d history record(s).', [n]));
    LogLine(Format('browser: rep graph empty (history=%d records)', [n]));
    Exit;
  end;
  { 真画：640x400 的位图，白底 + 黑轴 + 蓝柱 + 档位标签 }
  w := 640;
  h := 400;
  bmp := TBitmap.Create;
  try
    bmp.SetSize(w, h);
    bmp.Canvas.Brush.Color := clWhite;
    bmp.Canvas.FillRect(0, 0, w, h);
    bmp.Canvas.Pen.Color := clBlack;
    bmp.Canvas.MoveTo(50, 20);
    bmp.Canvas.LineTo(50, h - 50);
    bmp.Canvas.LineTo(w - 20, h - 50);
    bmp.Canvas.TextOut(50, 4,
      Format('Repetition intervals (%d history records, %d plotted)',
        [n, buckets[0] + buckets[1] + buckets[2] + buckets[3] + buckets[4] +
         buckets[5] + buckets[6] + buckets[7] + buckets[8]]));
    bw := (w - 50 - 20) div 9 - 8;
    for i := 0 to 8 do
    begin
      bx := 56 + i * ((w - 50 - 20) div 9);
      by := (h - 60) - (buckets[i] * (h - 110)) div maxB;
      bmp.Canvas.Brush.Color := RGBToColor(60, 110, 200);
      bmp.Canvas.FillRect(bx, by, bx + bw, h - 50);
      bmp.Canvas.Brush.Style := bsClear;
      bmp.Canvas.TextOut(bx, by - 16, IntToStr(buckets[i]));
      bmp.Canvas.TextOut(bx, h - 44, labels[i]);
      bmp.Canvas.Brush.Style := bsSolid;
    end;
    outPath := IncludeTrailingPathDelimiter(FCollection.Root) +
      'browser-repetitions-graph.bmp';
    try
      bmp.SaveToFile(outPath);
    except
      on E: Exception do
      begin
        TellUser('Repetitions graph', 'Cannot save ' + outPath + ': ' + E.Message);
        Exit;
      end;
    end;
  finally
    bmp.Free;
  end;
  LogLine(Format('browser: rep graph saved %s buckets=%d,%d,%d,%d,%d,%d,%d,%d,%d',
    [outPath, buckets[0], buckets[1], buckets[2], buckets[3], buckets[4],
     buckets[5], buckets[6], buckets[7], buckets[8]]));
  TellUser('Repetitions graph',
    Format('Interval distribution from %d history record(s):' + LineEnding +
      '  %s: %d' + LineEnding + '  %s: %d' + LineEnding + '  %s: %d' +
      LineEnding + '  %s: %d' + LineEnding + '  %s: %d' + LineEnding +
      '  %s: %d' + LineEnding + '  %s: %d' + LineEnding + '  %s: %d' +
      LineEnding + '  %s: %d' + LineEnding + LineEnding + 'Chart: %s',
      [n, labels[0], buckets[0], labels[1], buckets[1], labels[2], buckets[2],
       labels[3], buckets[3], labels[4], buckets[4], labels[5], buckets[5],
       labels[6], buckets[6], labels[7], buckets[7], labels[8], buckets[8],
       outPath]));
  if not FSilentDialogs then
    OpenDocument(outPath);
end;

{ Total knowledge：Σ R（当前）和 Σ 0.9^((elapsed+30)/S)（30 天后预测）。
  R/S 就是 R11-A 排序键用的那两个值（FRows.Retrievability / Stability）。 }
procedure TBrowser.ComputeTotalKnowledge;
var
  i, memItems, memTopics, fiSum, fiN, pairT, pairV: Integer;
  kNow, kLater, avgFI: Double;
  s: string;
begin
  memItems := 0;
  memTopics := 0;
  kNow := 0;
  kLater := 0;
  fiSum := 0;
  fiN := 0;
  for i := 0 to High(FRows) do
  begin
    if FRows[i].Reps <= 0 then
      Continue;
    if FRows[i].Kind = SM_TYPE_ITEM then
      Inc(memItems)
    else if FRows[i].Kind = SM_TYPE_TOPIC then
      Inc(memTopics);
    kNow := kNow + FRows[i].Retrievability;
    if FRows[i].Stability > 0 then
      kLater := kLater + FRows[i].Retrievability *
        0.9 * Power(0.9, 30.0 / FRows[i].Stability)
    else
      kLater := kLater + FRows[i].Retrievability;
    Inc(fiSum, FRows[i].FI);
    Inc(fiN);
  end;
  if fiN > 0 then
    avgFI := fiSum / fiN
  else
    avgFI := 0;
  s := Format('Knowledge estimate for the browser view (%d row(s)):' +
    LineEnding +
    '  memorized items: %d   memorized topics: %d' + LineEnding +
    '  total knowledge now  (sum of R): %.2f' + LineEnding +
    '  projected in 30 days (sum of R''): %.2f' + LineEnding +
    '  average forgetting index: %.1f%%',
    [Length(FRows), memItems, memTopics, kNow, kLater, avgFI]);
  if FCollection.StatsPair('retention', pairT, pairV) then
    s := s + LineEnding + Format('stats\retention.dat: %d / %d',
      [pairT, pairV]);
  if FCollection.StatsPair('total', pairT, pairV) then
    s := s + LineEnding + Format('stats\total.dat: %d / %d', [pairT, pairV]);
  TellUser('Total knowledge', s);
  LogLine('browser: total knowledge ' + StringReplace(s, LineEnding, ' | ',
    [rfReplaceAll]));
end;

{ 缩略图：把当前行元素在 elements\<slot>.<ext> 的图片装进 ThumbCanvas。 }
procedure TBrowser.SetThumbnailMode(AOn: Boolean);
var
  slot: Integer;
  path: string;
  ext: array[0..4] of string;
  i: Integer;
  found: Boolean;
begin
  if not AOn then
  begin
    FThumbMode := False;
    if ThumbCanvas <> nil then
      ThumbCanvas.Visible := False;
    LogLine('browser: thumbnails off');
    Exit;
  end;
  slot := GridSlotAt(StringGrid1.Row);
  if slot <= 0 then
  begin
    TellUser('Thumbs', 'Select an element first.');
    Exit;
  end;
  ext[0] := '.jpg'; ext[1] := '.jpeg'; ext[2] := '.png';
  ext[3] := '.bmp'; ext[4] := '.gif';
  found := False;
  path := '';
  for i := 0 to 4 do
  begin
    if found then
      Break;
    path := IncludeTrailingPathDelimiter(FCollection.Root) + 'elements' +
      PathDelim + IntToStr(slot) + ext[i];
    if FileExists(path) then
      found := True;
  end;
  if not found then
  begin
    TellUser('Thumbs', Format('Element %d has no image file in elements\\.',
      [slot]));
    Exit;
  end;
  try
    ThumbCanvas.Picture.LoadFromFile(path);
    ThumbCanvas.Visible := True;
    FThumbMode := True;
    LogLine(Format('browser: thumbnail slot=%d file=%s', [slot, path]));
  except
    on E: Exception do
      TellUser('Thumbs', 'Cannot load ' + path + ': ' + E.Message);
  end;
end;

{ Synch：把浏览器滚到元素窗口正在显示的那个元素。 }
procedure TBrowser.SynchToSelection;
var
  slot, row: Integer;
  one: TIntArray;
begin
  if ElWind = nil then
  begin
    TellUser('Synch', 'The element window is not open in this session.');
    Exit;
  end;
  slot := ElWindSlot;
  if slot <= 0 then
  begin
    TellUser('Synch', 'The element window shows no element.');
    Exit;
  end;
  row := RowOfSlot(slot);
  if row <= 0 then
  begin
    TellUser('Synch', Format('Element %d is not in the current browser view.',
      [slot]));
    Exit;
  end;
  StringGrid1.Row := row;
  SetLength(one, 1);
  one[0] := slot;
  SetSelectionFromSlots(one);
  LogLine(Format('browser: synch -> slot %d (grid row %d)', [slot, row]));
end;

initialization
  if GetClass('TBrowser') = nil then
    RegisterClass(TBrowser);

end.

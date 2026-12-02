unit uContents;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  { 内容树窗口的「只影响显示」的两组状态：筛选决定哪些节点画出来，
    排序只决定同一层里先画谁。父子指针始终以 contents.dat 为准，
    这两组状态一个字节都不会写回集合。 }
  TContentsFilter = (cfAll, cfTopics, cfItems, cfConcepts, cfMemorized,
    cfUnmemorized, cfWithChildren, cfLeaves);
  TContentsSort = (csTree, csTitle, csOrdinal, csReps, csInterval);

  TContents = class(TForm)
    BottomBar: TToolBar;
    Learn: TToolButton;
    ToolButton5: TToolButton;
    Add: TToolButton;
    ToolButton7: TToolButton;
    Insert: TToolButton;
    ToolButton11: TToolButton;
    Accept: TToolButton;
    ToolButton15: TToolButton;
    View: TToolButton;
    ToolButton13: TToolButton;
    Delete: TToolButton;
    ToolButton3: TToolButton;
    TypeCombo: TComboBox;
    ToolBar1: TToolBar;
    ToolButton2: TToolButton;
    ProcessElementsButtons: TToolButton;
    SplitWithElement: TToolButton;
    SplitWithContents: TToolButton;
    FindButton: TToolButton;
    ViewBtn: TToolButton;
    ToolButton17: TToolButton;
    PostponeBtn: TToolButton;
    SaveBtn: TToolButton;
    RootBtn: TToolButton;
    HookButton: TToolButton;
    InfoButton: TToolButton;
    Synch: TToolButton;
    SelectTheElement: TToolButton;
    PopupMenu1: TPopupMenu;
    Invisible1: TMenuItem;
    Copy1: TMenuItem;
    InvCountBurden1: TMenuItem;
    InvDone1: TMenuItem;
    InvElParams1: TMenuItem;
    Escape: TMenuItem;
    InvExecuterepetition1: TMenuItem;
    Goto1: TMenuItem;
    Linkmember1: TMenuItem;
    Paste1: TMenuItem;
    InvPostpone1: TMenuItem;
    InvPriority1: TMenuItem;
    RepetitionHistory1: TMenuItem;
    InvReviewall1: TMenuItem;
    ShowAncestors1: TMenuItem;
    Webimport1: TMenuItem;
    New1: TMenuItem;
    MIAddItem: TMenuItem;
    MIAddTopic: TMenuItem;
    MIAddElement: TMenuItem;
    MIInsertElement: TMenuItem;
    MIDuplicate: TMenuItem;
    N2: TMenuItem;
    MIFolder: TMenuItem;
    MIViewMenu: TMenuItem;
    MIViewElement: TMenuItem;
    MIViewBranch: TMenuItem;
    MIViewDescendants: TMenuItem;
    MIBrowseSelection: TMenuItem;
    Children1: TMenuItem;
    N23: TMenuItem;
    MIViewAsMap: TMenuItem;
    N15: TMenuItem;
    MIGotoParent: TMenuItem;
    MIFirstChild: TMenuItem;
    MILastChild: TMenuItem;
    N16: TMenuItem;
    MICollapse: TMenuItem;
    MIRename: TMenuItem;
    N19: TMenuItem;
    MICopy: TMenuItem;
    MIPaste: TMenuItem;
    MIDelete: TMenuItem;
    MIMoveElement: TMenuItem;
    N6: TMenuItem;
    MILearn: TMenuItem;
    MIDismissElement: TMenuItem;
    Search1: TMenuItem;
    MIFind: TMenuItem;
    MIFindNext: TMenuItem;
    N13: TMenuItem;
    MISearchBranch: TMenuItem;
    N1: TMenuItem;
    MIConcept: TMenuItem;
    MIConvertToConcept: TMenuItem;
    N24: TMenuItem;
    MIMakeRoot: TMenuItem;
    MIMakeHook: TMenuItem;
    MIExport: TMenuItem;
    MITransfer: TMenuItem;
    N5: TMenuItem;
    MIExportDocument1: TMenuItem;
    QAtextfile1: TMenuItem;
    MIExportXML: TMenuItem;
    MIExportHTML: TMenuItem;
    N4: TMenuItem;
    ExportSourceCode: TMenuItem;
    MISaveAsSubset: TMenuItem;
    MIExportLearning: TMenuItem;
    N3: TMenuItem;
    MINameNode: TMenuItem;
    MIRegroupInFolders: TMenuItem;
    MIArrangeFolders: TMenuItem;
    RandomTest: TMenuItem;
    MIFont: TMenuItem;
    MICustomize: TMenuItem;
    MIAutoScroll: TMenuItem;
    MISorted: TMenuItem;
    N12: TMenuItem;
    MIProcessBranch: TMenuItem;
    N7: TMenuItem;
    MIClose: TMenuItem;
    FontDialog1: TFontDialog;
    ScrollTimer: TTimer;
    ProcessMenu: TPopupMenu;
    Changestatus1: TMenuItem;
    MILearn2: TMenuItem;
    MIForce: TMenuItem;
    MIReviewTopics: TMenuItem;
    N14: TMenuItem;
    MIDilute: TMenuItem;
    MIReschedule: TMenuItem;
    N17: TMenuItem;
    MIRemember: TMenuItem;
    MIReset: TMenuItem;
    MIDismiss: TMenuItem;
    MIUndismiss: TMenuItem;
    N18: TMenuItem;
    Done1: TMenuItem;
    N9: TMenuItem;
    MIAddToOutstanding: TMenuItem;
    MIAddAllToOutstanding: TMenuItem;
    MIAddToDrill: TMenuItem;
    N8: TMenuItem;
    MIResetHistory: TMenuItem;
    MIPostpone: TMenuItem;
    Advance1: TMenuItem;
    MIAdvanceTopics: TMenuItem;
    MIAdvanceItems: TMenuItem;
    MIAdvanceAll: TMenuItem;
    N20: TMenuItem;
    MIPriority: TMenuItem;
    MIIncreasePriority: TMenuItem;
    MIDecrease: TMenuItem;
    MISpreadPriority: TMenuItem;
    Modify1: TMenuItem;
    Forgettingindex1: TMenuItem;
    SetForgettingIndex1: TMenuItem;
    MIDefaultForgettingIndex: TMenuItem;
    AFactor1: TMenuItem;
    MISetAFactor: TMenuItem;
    MIModifyAFactor: TMenuItem;
    Ordinal1: TMenuItem;
    MISetOrdinal: TMenuItem;
    MISetDifficultyOrdinal: TMenuItem;
    MISpreadOrdinals: TMenuItem;
    MIBlendOrdinals: TMenuItem;
    MISetPositionOrdinal: TMenuItem;
    Setpendingordinal1: TMenuItem;
    MIModifyOrdinal: TMenuItem;
    N10: TMenuItem;
    MIExport2: TMenuItem;
    MIExportDocument: TMenuItem;
    MIExportQA: TMenuItem;
    MIExportAllTexts: TMenuItem;
    MIMove: TMenuItem;
    MIMoveToBranch: TMenuItem;
    MIMoveToCategory: TMenuItem;
    MITemplate: TMenuItem;
    MIApplyTemplate: TMenuItem;
    MIImposeTemplate: TMenuItem;
    MIDetachTemplate: TMenuItem;
    MIReplaceTemplate: TMenuItem;
    MIAddTemplate: TMenuItem;
    N11: TMenuItem;
    MIInsertPictures: TMenuItem;
    Status1: TMenuItem;
    MIMakeItems: TMenuItem;
    MIMakeTopics: TMenuItem;
    MIMakeConcepts: TMenuItem;
    N22: TMenuItem;
    MISetTitle: TMenuItem;
    MISetConceptGroup: TMenuItem;
    Reference1: TMenuItem;
    MISetReference: TMenuItem;
    MIMergeReferences: TMenuItem;
    MIDeleteReference: TMenuItem;
    N21: TMenuItem;
    MIStatistics: TMenuItem;
    procedure AcceptClick(Sender: TObject);
    procedure Children1Click(Sender: TObject);
    procedure CollapseClick(Sender: TObject);
    procedure CommitClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure DismissClick(Sender: TObject);
    procedure Done1Click(Sender: TObject);
    procedure EscapeClick(Sender: TObject);
    procedure ExportSourceCodeClick(Sender: TObject);
    procedure FindClick(Sender: TObject);
    procedure Findnext1Click(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormHide(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure Goto1Click(Sender: TObject);
    procedure InfoButtonClick(Sender: TObject);
    procedure InvCountBurden1Click(Sender: TObject);
    procedure InvDone1Click(Sender: TObject);
    procedure InvElParams1Click(Sender: TObject);
    procedure InvExecuterepetition1Click(Sender: TObject);
    procedure InvPostpone1Click(Sender: TObject);
    procedure InvPriority1Click(Sender: TObject);
    procedure InvReviewall1Click(Sender: TObject);
    procedure ItemClick(Sender: TObject);
    procedure LearnClick(Sender: TObject);
    procedure Linkmember1Click(Sender: TObject);
    procedure MIAddAllToOutstandingClick(Sender: TObject);
    procedure MIAddElementClick(Sender: TObject);
    procedure MIAddItemClick(Sender: TObject);
    procedure MIAddTemplateClick(Sender: TObject);
    procedure MIAddToDrillClick(Sender: TObject);
    procedure MIAddToOutstandingClick(Sender: TObject);
    procedure MIAddTopicClick(Sender: TObject);
    procedure MIAdvanceAllClick(Sender: TObject);
    procedure MIAdvanceItemsClick(Sender: TObject);
    procedure MIAdvanceTopicsClick(Sender: TObject);
    procedure MIApplyTemplateClick(Sender: TObject);
    procedure MIArrangeFoldersClick(Sender: TObject);
    procedure MIAutoScrollClick(Sender: TObject);
    procedure MIBlendOrdinalsClick(Sender: TObject);
    procedure MIBrowseSelectionClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MICollapseClick(Sender: TObject);
    procedure MIConvertToConceptClick(Sender: TObject);
    procedure MICopyClick(Sender: TObject);
    procedure MIDecreaseClick(Sender: TObject);
    procedure MIDefaultForgettingIndexClick(Sender: TObject);
    procedure MIDeleteReferenceClick(Sender: TObject);
    procedure MIDetachTemplateClick(Sender: TObject);
    procedure MIDiluteClick(Sender: TObject);
    procedure MIDismissElementClick(Sender: TObject);
    procedure MIDuplicateClick(Sender: TObject);
    procedure MIExportAllTextsClick(Sender: TObject);
    procedure MIExportDocument1Click(Sender: TObject);
    procedure MIExportDocumentClick(Sender: TObject);
    procedure MIExportHTMLClick(Sender: TObject);
    procedure MIExportLearningClick(Sender: TObject);
    procedure MIExportQAClick(Sender: TObject);
    procedure MIExportXMLClick(Sender: TObject);
    procedure MIFirstChildClick(Sender: TObject);
    procedure MIFolderClick(Sender: TObject);
    procedure MIFontClick(Sender: TObject);
    procedure MIForceClick(Sender: TObject);
    procedure MIGotoParentClick(Sender: TObject);
    procedure MIImposeTemplateClick(Sender: TObject);
    procedure MIIncreasePriorityClick(Sender: TObject);
    procedure MIInsertElementClick(Sender: TObject);
    procedure MIInsertPicturesClick(Sender: TObject);
    procedure MILastChildClick(Sender: TObject);
    procedure MILearn2Click(Sender: TObject);
    procedure MIMakeConceptsClick(Sender: TObject);
    procedure MIMakeHookClick(Sender: TObject);
    procedure MIMakeRootClick(Sender: TObject);
    procedure MIMergeReferencesClick(Sender: TObject);
    procedure MIModifyAFactorClick(Sender: TObject);
    procedure MIModifyOrdinalClick(Sender: TObject);
    procedure MIMoveElementClick(Sender: TObject);
    procedure MIMoveToBranchClick(Sender: TObject);
    procedure MIMoveToCategoryClick(Sender: TObject);
    procedure MINameNodeClick(Sender: TObject);
    procedure MIPasteClick(Sender: TObject);
    procedure MIPostponeClick(Sender: TObject);
    procedure MIProcessBranchClick(Sender: TObject);
    procedure MIRegroupInFoldersClick(Sender: TObject);
    procedure MIRenameClick(Sender: TObject);
    procedure MIReplaceTemplateClick(Sender: TObject);
    procedure MIRescheduleClick(Sender: TObject);
    procedure MIResetHistoryClick(Sender: TObject);
    procedure MIReviewTopicsClick(Sender: TObject);
    procedure MISaveAsSubsetClick(Sender: TObject);
    procedure MISaveClick(Sender: TObject);
    procedure MISearchBranchClick(Sender: TObject);
    procedure MISetAFactorClick(Sender: TObject);
    procedure MISetConceptGroupClick(Sender: TObject);
    procedure MISetDifficultyOrdinalClick(Sender: TObject);
    procedure MISetOrdinalClick(Sender: TObject);
    procedure MISetPositionOrdinalClick(Sender: TObject);
    procedure MISetReferenceClick(Sender: TObject);
    procedure MISetTitleClick(Sender: TObject);
    procedure MISortedClick(Sender: TObject);
    procedure MISpreadOrdinalsClick(Sender: TObject);
    procedure MISpreadPriorityClick(Sender: TObject);
    procedure MIStatisticsClick(Sender: TObject);
    procedure MITransferClick(Sender: TObject);
    procedure MIViewAsMapClick(Sender: TObject);
    procedure MIViewBranchClick(Sender: TObject);
    procedure MIViewDescendantsClick(Sender: TObject);
    procedure MIViewElementClick(Sender: TObject);
    procedure Modify1Click(Sender: TObject);
    procedure PopupMenu1Popup(Sender: TObject);
    procedure PostponeBtnClick(Sender: TObject);
    procedure ProcessElementsButtonsMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure QAtextfile1Click(Sender: TObject);
    procedure RandomTestClick(Sender: TObject);
    procedure RepetitionHistory1Click(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure RootBtnClick(Sender: TObject);
    procedure ScrollTimerTimer(Sender: TObject);
    procedure SelectTheElementClick(Sender: TObject);
    procedure SetForgettingIndex1Click(Sender: TObject);
    procedure Setpendingordinal1Click(Sender: TObject);
    procedure ShowAncestors1Click(Sender: TObject);
    procedure SplitWithContentsClick(Sender: TObject);
    procedure SplitWithElementClick(Sender: TObject);
    procedure SynchClick(Sender: TObject);
    procedure Topic_Click(Sender: TObject);
    procedure TypeComboChange(Sender: TObject);
    procedure UndismissClick(Sender: TObject);
    procedure ViewBtnClick(Sender: TObject);
    procedure ViewClick(Sender: TObject);
    procedure Webimport1Click(Sender: TObject);
  private
    { --- 运行时内容树 ---------------------------------------------------------
      uContents.lfm 是原版 DFM 的恢复结果：189 个对象里有 156 个 TMenuItem、
      26 个 TToolButton、2 条 TToolBar、2 个 TPopupMenu、1 个 TTimer、1 个
      TFontDialog、1 个 TComboBox —— **一个树控件都没有**（原版的树是第三方
      Delphi 控件，DFM 恢复时未知类型被整段跳过）。所以树只能用标准 LCL 控件在
      运行时重建。

      容器问题：.lfm 里没有可当容器用的控件（只有两条工具栏 + 非可视组件），而把
      alClient 的树直接挂在表单上会和 Top=0 的 ToolBar1 / alBottom 的 BottomBar
      抢位置，树的左边缘还会盖住工具栏。做法是运行时造一个 TPanel 当容器，并把
      ToolBar1 的 Align 补成 alTop（.lfm 里它没有 Align 属性，位置是写死的
      Top=0）。.lfm 一个字节都不动。

      新字段全部 private 且加在类体末尾，不参与 .lfm 流式化，所以 156 个菜单项
      的流式化结果完全不变。 }
    FHost: TPanel;                  { 树的容器（运行时创建） }
    FTree: TTreeView;               { 内容树本体 }
    FStatus: TLabel;                { 树底部一行统计 }
    FWatch: TTimer;                 { 落盘监视 + 与 Element 窗口同步 }
    FTreeMenu: TMenuItem;           { 运行时挂到 PopupMenu1 的 &Tree 子菜单 }
    FCollection: TSMCollection;     { 自己的一份只读集合句柄 }
    FElems: TSMElements;
    FConts: TSMContents;
    FOrder: TIntArray;
    FRoot: string;
    FTitleIds: TStringList;         { TitleId -> 标题，避免每个节点都重读文本池 }
    FTitleTexts: TStringList;
    FStamp: array[0..2] of string;  { ElementInfo / contents / compon 的指纹 }
    FSyncing: Boolean;              { 程序化改选中时不回调 ElWind }
    FLastSlot: Integer;             { 上一次同步过的 Element 窗口槽位 }
    FClickSlot: Integer;            { --contents-click=N：等窗口出来再模拟点这个槽 }
    FAutoAdd: string;               { --contents-add=SLOT,TYPE[,TITLE]：自动化建子元素 }
    FAutoRename: string;            { --contents-rename=SLOT,TITLE }
    FDidAutoOp: Boolean;
    { --- 删除 / 恢复 / 移动的自动化钩子（截图与回归测试用；对话框路径不受影响） }
    FAutoDelete: string;            { --contents-delete=SLOT：不弹确认框，直接走删除 }
    FAutoDeleteDlg: string;         { --contents-delete-dlg=SLOT：走真实确认对话框 }
    FAutoUndo: string;              { --contents-undo：恢复最近一次删除 }
    FAutoMove: string;              { --contents-move=SLOT,PARENT[,AFTER] }
    { --- 第 3 轮：筛选 / 排序 / 显示 / 批量 / 导出的状态 ---------------------
      全部状态只影响"树怎么画"：可见性、同层顺序、节点文字。父子关系与兄弟
      顺序仍以 contents.dat 的 37 字节行为准，一个字节都不写回集合。 }
    FFilter: TContentsFilter;
    FSort: TContentsSort;
    FShowTitle, FShowType, FShowID, FShowCount: Boolean;
    FFilteredOut: Integer;          { 上一次 LoadTree 被筛选隐藏的活元素数 }
    FFontSize: Integer;             { 树字号；0 = 沿用 .lfm 默认 }
    FAutoScrollOn: Boolean;         { Tools > Auto-scroll：鼠标贴边滚动 }
    FScrollDir: Integer;            { -1 上 / +1 下 / 0 停 }
    FMenuFilter, FMenuSort, FMenuSelect, FMenuExport, FMenuDisplay: TMenuItem;
    FUiReady: Boolean;              { FormCreate 期间抑制 TypeCombo 的 OnChange }
    FFeatDone: Boolean;             { 自动化钩子只跑一次 }
    FAutoFilter: string;            { --contents-filter=... }
    FAutoSort: string;              { --contents-sort=... }
    FAutoDisplay: string;           { --contents-display=title,type,id,count }
    FAutoSelect: string;            { --contents-select=SLOT,SLOT,... }
    FAutoBatch: string;             { --contents-batch=delete|move:PARENT|template:NAME }
    FAutoExport: string;            { --contents-export=txt|html|list|all }
    FNote: string;                  { 状态行"最近一次操作"的说明，保持到下一次操作或用户点树 }
    { --- R15：查找状态与第二个 Contents 窗口 --- }
    FLastFindTerm: string;
    FLastFindPos: Integer;
    { --- R10：Contents 菜单接线的运行时状态与工具 -------------------------
      只改本单元。每个新接的 handler 先看 SuppressActions（--menuselftest
      用得上），结尾一律 WiredAction（真实动作已执行，但保留 DispatchAction
      调用点并静音，与 uElWind 同一写法）。 }
    FAutoQuiet: Boolean;       { --contents-quiet=1：不弹框，用默认/自动值 }
    FAutoYes: Boolean;         { --contents-yes=1：自动确认危险操作 }
    FAutoNumbers: string;      { --contents-number=A[,B...]：依次供给 AskNumber }
    FAutoText: string;         { --contents-text=...：供给 AskText }
    FAutoFile: string;         { --contents-file=...：供给保存文件对话框 }
    FAutoMenu: string;         { --contents-menu=ITEM[,ITEM...]：树建好后依次点 }
    FAutoTemplate: string;     { --contents-template=NAME：模板操作的自动选择 }
    FMenuDone: Boolean;
    function QuietMode: Boolean;
    function ConfirmOp(const ATitle, AMsg: string): Boolean;
    function AskNumber(const ATitle, APrompt: string; ADefault: Double;
      out AValue: Double): Boolean;
    function AskText(const ATitle, APrompt, ADefault: string;
      out AValue: string): Boolean;
    function AskSavePath(const ATitle, ADefaultName: string): string;
    procedure NoteOk(const ATitle, AMsg: string);
    procedure NoteFail(const ATitle, AMsg: string);
    function RequireSelection(const ATitle: string; out ASlots: TIntArray): Boolean;
    procedure GoToSlot(ASlot: Integer);
    function ChildrenOfSlot(ASlot: Integer): TIntArray;
    function DescendantsOfSlot(ASlot: Integer; AIncludeSelf: Boolean): TIntArray;
    function AncestorsOfSlot(ASlot: Integer): TIntArray;
    function AllLiveSlots: TIntArray;
    procedure AncestorsDblClick(Sender: TObject);
    procedure ShowBrowserSlots(const ASlots: TIntArray; const ACaption: string);
    function WriteElementInfo(const AInfo: TBytes; out AMsg: string): Boolean;
    function AdvanceIntervals(const ASlots: TIntArray; const AKind: string;
      ADays, APercent: Double; out AMsg: string): Boolean;
    function SetElementTypes(const ASlots: TIntArray; AType: Byte;
      out AMsg: string): Boolean;
    function InsertNewElement(AParentSlot, AAfterSlot, ASrcSlot: Integer;
      AType: Byte; const ATitle, ABody: string; out ANewSlot: Integer;
      out AMsg: string): Boolean;
    procedure RunTemplateOp(const AOp: string);
    procedure RunLearnOnSlots(const AAction, ATitle: string);
    function ExportSlotsText(const ASlots: TIntArray; const APath: string;
      const AMode: string): Boolean;
    procedure RunMenuAutoOp;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure RunAutoOp;
    { --- 构造与数据 --- }
    procedure EnsureTree;
    procedure EnsureTreeMenu;
    procedure DropCollection;
    procedure ReloadData;
    procedure LoadTree;
    function ResolveRoot: string;
    function RootFile(const ASub: string): string;
    function TitleForSlot(ASlot: Integer): string;
    function NodeTextFor(ASlot: Integer): string;
    function SelectedSlot: Integer;
    function NodeForSlot(ASlot: Integer): TTreeNode;
    procedure SelectSlotInTree(ASlot: Integer; AExpandTo: Boolean);
    procedure UpdateStatus(const AExtra: string);
    procedure TouchStamps;
    function FilesChanged: Boolean;
    procedure LogTree(const S: string);
    procedure LogTreeNodes;
    procedure SelfShowLater(AData: PtrInt);
    { --- 事件 --- }
    procedure TreeChanged(Sender: TObject; Node: TTreeNode);
    procedure TreeDblClick(Sender: TObject);
    procedure WatchTimerTick(Sender: TObject);
    procedure MenuExpandAllClick(Sender: TObject);
    procedure MenuCollapseAllClick(Sender: TObject);
    procedure MenuRefreshClick(Sender: TObject);
    procedure MenuOpenCollectionClick(Sender: TObject);
    procedure MenuAddTopicClick(Sender: TObject);
    procedure MenuAddItemClick(Sender: TObject);
    { --- 界面动作 --- }
    procedure AddChildDialog(AType: Byte);
    procedure RenameDialog;
    procedure DeleteDialog;
    { --- 删除/恢复/移动（接 smelementops） --- }
    function DeleteSlotGUI(ASlot: Integer; AAutoYes: Boolean): Boolean;
    function SlotAlive(ASlot: Integer): Boolean;
    function ChildCountOfSlot(ASlot: Integer): Integer;
    procedure UndoDeleteDialog;
    procedure UndoDeleteClick(Sender: TObject);
    procedure MoveDialog;
    function MoveSlotTo(ASlot, AParent, AAfter: Integer; AAuto: Boolean): Boolean;
    procedure MenuDeleteClick(Sender: TObject);
    procedure MenuMoveClick(Sender: TObject);
    { --- 写盘 --- }
    function AddChildElement(AParentSlot: Integer; AType: Byte;
      const ATitle: string; out ANewSlot: Integer; out AMsg: string): Boolean;
    function RenameElement(ASlot: Integer; const ANewTitle: string;
      out AMsg: string): Boolean;
    procedure EnsureFeatureMenu;
    procedure SyncFeatureChecks;
    function FilterName: string;
    function SortName: string;
    function FilterByName(const S: string): TContentsFilter;
    function SortByName(const S: string): TContentsSort;
    procedure SlotRaw6(ASlot, AOffset: Integer; out ARaw: TBytes);
    function SlotReps(ASlot: Integer): Integer;
    function SlotInterval(ASlot: Integer): Double;
    function SlotOrdinal(ASlot: Integer): Double;
    function SlotDepth(ASlot: Integer): Integer;
    function SlotPassesFilter(ASlot: Integer): Boolean;
    function SlotCompare(A, B: Integer): Integer;
    function BuildDisplayOrder: TIntArray;
    function SelectedSlots: TIntArray;
    procedure SelectSlots(const ASlots: TIntArray);
    procedure ApplyFilter(AFilter: TContentsFilter; const AWhy: string);
    procedure ApplySort(ASort: TContentsSort; const AWhy: string);
    procedure ApplyDisplay(const AWhy: string);
    procedure SetFontSize(ASize: Integer; const AWhy: string);
    procedure MenuFilterClick(Sender: TObject);
    procedure MenuSortClick(Sender: TObject);
    procedure MenuSelectAllClick(Sender: TObject);
    procedure MenuInvertSelectionClick(Sender: TObject);
    procedure MenuBatchDeleteClick(Sender: TObject);
    procedure MenuBatchMoveClick(Sender: TObject);
    procedure MenuBatchTemplateClick(Sender: TObject);
    procedure MenuExportTextClick(Sender: TObject);
    procedure MenuExportHtmlClick(Sender: TObject);
    procedure MenuExportListClick(Sender: TObject);
    procedure MenuFontUpClick(Sender: TObject);
    procedure MenuFontDownClick(Sender: TObject);
    procedure MenuExpandLevelClick(Sender: TObject);
    procedure MenuDisplayToggleClick(Sender: TObject);
    function DoBatchDelete(const ASlots: TIntArray): Integer;
    function DoBatchMove(const ASlots: TIntArray; AParent: Integer): Integer;
    function DoBatchTemplate(const ASlots: TIntArray; const AName: string): Integer;
    function ExportTreeText(const APath: string): Boolean;
    function ExportTreeHtml(const APath: string): Boolean;
    function ExportElementList(const APath: string): Boolean;
    function WriteUtf8File(const APath, AText: string; AWithBom: Boolean): Boolean;
    function ReportsPath(const AName: string): string;
    function TemplateIndexOf(const AName: string): Integer;
    procedure RunFeatureAutoOp;
    procedure TreeMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure TreeUserClick(Sender: TObject);
    { ============== R15：剩余 Contents 菜单（agent-45）==============
      新 handler 一律先看 SuppressActions，结尾 WiredAction。 }
    function R15Confirm(const ATitle, AMsg: string): Boolean;
    function R15RootSlot: Integer;
    procedure R15ShowStatsWindow;
    procedure R15ShowHistoryWindow;
    procedure R15ShowMapWindow;
    function R15WriteSubset(const AName: string; out AMsg: string): Boolean;
    function R15ExportLearning(const APath: string; out AMsg: string): Boolean;
    function R15ExportXML(const APath: string; out AMsg: string): Boolean;
    function R15WriteAFactor(const ASlots: TIntArray; AValue: Double;
      out AMsg: string): Boolean;
    function R15Folders(AParent: Integer; AFlatten: Boolean;
      out AMsg: string): Boolean;
    function R15FindInTree(const ATerm: string; ABackwards: Boolean): Boolean;
    procedure R15LearnSlots(const AAction, ATitle: string);
    procedure R15AddToQueue(const AKind, ATitle: string);
    procedure R15MoveToCategory;
  public
    { 打开集合目录 ARoot 并把树建出来（只读，不改磁盘内容）。 }
    procedure OpenCollection(const ARoot: string);
    { Extract / Cloze 等落了盘之后调用：重读 ElementInfo/contents 再建树。 }
    procedure Refresh;
    procedure RefreshTree;
    procedure ExpandAll;
    procedure CollapseAll;
    property CollectionRoot: string read FRoot;
    property Tree: TTreeView read FTree;   { 自动化/测试取树用 }
  end;

var
  Contents: TContents;

{ 给其它单元用的两个入口。它们只碰本单元的全局 Contents，调用方不需要在
  interface 段 uses uContents（避免 uElWind <-> uContents 环）。 }
procedure RefreshContentsTree;
procedure ShowContentsWindow(const ARoot: string);

implementation

uses
  uElWind, smnav, smwrite, smtextreg, smextract, smsettings, smelementops,
  smsched, smnumcodec, smtemplate,
  { R10：Contents 菜单接线用的数据层（都是已经写好并测试过的单元） }
  smordinal, smpriority, smcommands, smrefs, smelwindtmpl, smelwindlearn,
  smcomponwr,
  { R10：界面层（保存文件 / 区间对话框 / 浏览器 / Ancestors） }
  uGetIntervalDlg, uBrowser, uAncestors,
  { R15：剪贴板（元素复制/粘贴）与 Web import 窗口（uBrImp） }
  Clipbrd, uBrImp,
  LazUTF8, LConvEncoding, IniFiles;

{$R *.lfm}

const
  CONTENTS_INI   = 'sm19contents.ini';
  WATCH_INTERVAL = 700;
  TREE_LOG       = 'contents_tree.log';
  TREE_NAME      = 'ContentsTree';

{ ---------------------------------------------------------------- 命令行/INI }
function HasCmdFlag(const AName: string): Boolean;
var
  pas: Integer;
  s: string;
begin
  Result := False;
  for pas := 1 to ParamCount do
  begin
    s := ParamStr(pas);
    if (s = '--' + AName) or (Copy(s, 1, Length(AName) + 3) = '--' + AName + '=') then
      Exit(True);
  end;
end;

function CmdValue(const AName, ADefault: string): string;
var
  pas: Integer;
  s: string;
begin
  Result := ADefault;
  for pas := 1 to ParamCount do
  begin
    s := ParamStr(pas);
    if Copy(s, 1, Length(AName) + 3) = '--' + AName + '=' then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function ContentsIniFile: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + CONTENTS_INI;
end;

function IniRoot: string;
var
  ini: TIniFile;
begin
  Result := '';
  if not FileExists(ContentsIniFile) then
    Exit;
  ini := TIniFile.Create(ContentsIniFile);
  try
    Result := ini.ReadString('Contents', 'Root', '');
  finally
    ini.Free;
  end;
end;

procedure SaveIniRoot(const ARoot: string);
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(ContentsIniFile);
    try
      ini.WriteString('Contents', 'Root', ARoot);
    finally
      ini.Free;
    end;
  except
  end;
end;

{ ---------------------------------------------------------------- 字节/编码 }
function IsCollectionDir(const ARoot: string): Boolean;
var
  d: string;
begin
  d := ExcludeTrailingPathDelimiter(ARoot);
  Result := (d <> '') and DirectoryExists(d)
    and FileExists(IncludeTrailingPathDelimiter(d) + 'info' + PathDelim + 'ElementInfo.dat');
end;

function ReadBytes(const APath: string; out AOk: Boolean): TBytes;
var
  fs: TFileStream;
begin
  AOk := False;
  Result := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
    AOk := True;
  finally
    fs.Free;
  end;
end;

function FileSig(const APath: string): string;
var
  sr: TSearchRec;
begin
  Result := '0';
  if FindFirst(APath, faAnyFile, sr) = 0 then
  begin
    Result := IntToStr(sr.Size) + ':' + IntToStr(sr.Time);
    FindClose(sr);
  end;
end;

procedure SetI32(var B: TBytes; AOff, AValue: Integer);
var
  v: LongInt;
begin
  v := AValue;
  Move(v, B[AOff], SizeOf(LongInt));
end;

{ 文本池里的字节到底是 UTF-8 还是 ANSI(CP936)？原版写的是 ANSI，但原版也可能
  在 UTF-8 系统上写 UTF-8；两种都要能显示成正确的汉字。 }
function LooksUtf8(const S: RawByteString): Boolean;
var
  i, n: Integer;
  b: Byte;
begin
  Result := False;
  n := Length(S);
  i := 1;
  while i <= n do
  begin
    b := Byte(S[i]);
    if b < $80 then
      Inc(i)
    else if (b and $E0) = $C0 then
    begin
      if (i + 1 > n) or ((Byte(S[i + 1]) and $C0) <> $80) then
        Exit;
      Inc(i, 2);
    end
    else if (b and $F0) = $E0 then
    begin
      if (i + 2 > n) or ((Byte(S[i + 1]) and $C0) <> $80)
        or ((Byte(S[i + 2]) and $C0) <> $80) then
        Exit;
      Inc(i, 3);
    end
    else if (b and $F8) = $F0 then
    begin
      if (i + 3 > n) or ((Byte(S[i + 1]) and $C0) <> $80)
        or ((Byte(S[i + 2]) and $C0) <> $80)
        or ((Byte(S[i + 3]) and $C0) <> $80) then
        Exit;
      Inc(i, 4);
    end
    else
      Exit;
  end;
  Result := True;
end;

{ 池里的原始字节 -> LCL 要的 UTF-8 }
function PoolToUi(const S: string): string;
var
  raw: RawByteString;
begin
  raw := S;
  if raw = '' then
    Exit('');
  if LooksUtf8(raw) then
    Result := raw
  else
    Result := CP936ToUTF8(raw);
end;

{ LCL 的 UTF-8 输入 -> 池里的字节（保持原版的 ANSI 口径，原版也能读） }
function UiToPoolBytes(const S: string): TBytes;
var
  raw: RawByteString;
begin
  raw := UTF8ToCP936(S, False);
  Result := nil;
  SetLength(Result, Length(raw));
  if Length(raw) > 0 then
    Move(raw[1], Result[0], Length(raw));
end;

function TypeNameOf(AType: Byte): string;
begin
  case AType of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := 'Type' + IntToStr(AType);
  end;
end;
function FilterNameOf(A: TContentsFilter): string;
begin
  case A of
    cfAll: Result := 'all';
    cfTopics: Result := 'topics';
    cfItems: Result := 'items';
    cfConcepts: Result := 'concepts';
    cfMemorized: Result := 'memorized';
    cfUnmemorized: Result := 'unmemorized';
    cfWithChildren: Result := 'with children';
    cfLeaves: Result := 'leaves';
  else
    Result := 'all';
  end;
end;

function FilterCaption(A: TContentsFilter): string;
begin
  case A of
    cfAll: Result := '&All elements';
    cfTopics: Result := 'Only &topics';
    cfItems: Result := 'Only &items';
    cfConcepts: Result := 'Only &concepts';
    cfMemorized: Result := '&Memorized (reps > 0)';
    cfUnmemorized: Result := '&Not memorized (reps = 0)';
    cfWithChildren: Result := 'With &children';
    cfLeaves: Result := '&Leaves only';
  else
    Result := '&All elements';
  end;
end;

function SortNameOf(A: TContentsSort): string;
begin
  case A of
    csTree: Result := 'tree order';
    csTitle: Result := 'title';
    csOrdinal: Result := 'ordinal';
    csReps: Result := 'reps';
    csInterval: Result := 'interval';
  else
    Result := 'tree order';
  end;
end;

function SortCaption(A: TContentsSort): string;
begin
  case A of
    csTree: Result := '&Tree order (contents.dat)';
    csTitle: Result := 'By &title';
    csOrdinal: Result := 'By &ordinal';
    csReps: Result := 'By &reps (high first)';
    csInterval: Result := 'By &interval (long first)';
  else
    Result := '&Tree order (contents.dat)';
  end;
end;

{ HTML 导出用：标题里可能有 & < > "，全转义掉。 }
function HtmlOf(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;


{ 把 S 的第一个逗号字段取到 AField，其余留在 S 里 }
procedure SplitFirst(var S: string; out AField: string);
var
  p: Integer;
begin
  p := Pos(',', S);
  if p = 0 then
  begin
    AField := S;
    S := '';
  end
  else
  begin
    AField := Copy(S, 1, p - 1);
    S := Copy(S, p + 1, MaxInt);
  end;
end;

{ contents 里 Parent 的子链上有没有 ASlot（用来确认新元素真挂上去了） }
function ChainContains(const Conts: TBytes; AParent, ASlot: Integer): Boolean;
var
  cur, guard, rows: Integer;
begin
  Result := False;
  rows := Length(Conts) div 37;
  if (AParent < 1) or (AParent > rows) then
    Exit;
  cur := Word(Conts[(AParent - 1) * 37 + 5]) or (Word(Conts[(AParent - 1) * 37 + 6]) shl 8);
  guard := 0;
  while (cur >= 1) and (cur <= rows) and (guard <= rows) do
  begin
    if cur = ASlot then
      Exit(True);
    cur := Word(Conts[(cur - 1) * 37 + 17]) or (Word(Conts[(cur - 1) * 37 + 18]) shl 8);
    Inc(guard);
  end;
end;

function CountVerifyErrors(const Detail: TStringList): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Detail.Count - 1 do
    if Copy(Detail[i], 1, 6) = 'ERROR ' then
      Inc(Result);
end;

{ 只让第一个实例自报家门（--contents），否则 DispatchAction 另建的模态实例
  也会排队，变成模态套模态。 }
var
  GSelfShowQueued: Boolean = False;

{ ---------------------------------------------------------------- 对外入口 }
procedure RefreshContentsTree;
begin
  if Contents <> nil then
    Contents.Refresh;
end;

procedure ShowContentsWindow(const ARoot: string);
begin
  if Contents = nil then
    Exit;
  if ARoot <> '' then
    Contents.OpenCollection(ARoot);
  Contents.Show;
  Contents.BringToFront;
end;

{ ---------------------------------------------------------------- 造控件 }
procedure TContents.EnsureTree;
begin
  if FTitleIds = nil then
  begin
    FTitleIds := TStringList.Create;
    FTitleTexts := TStringList.Create;
  end;
  if FTree <> nil then
    Exit;

  { .lfm 里 ToolBar1 没有 Align（位置写死 Top=0），BottomBar 是 alBottom。
    这里补上 alTop，alClient 的容器才会自己让出上下两条工具栏的位置。 }
  ToolBar1.Align := alTop;
  BottomBar.Align := alBottom;

  FHost := TPanel.Create(Self);
  FHost.Name := 'ContentsTreeHost';
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.BevelOuter := bvNone;
  FHost.TabOrder := 0;

  FStatus := TLabel.Create(Self);
  FStatus.Name := 'ContentsStatus';
  FStatus.Parent := FHost;
  FStatus.Align := alBottom;
  FStatus.Height := 18;
  FStatus.Layout := tlCenter;
  FStatus.Caption := 'no collection';

  FTree := TTreeView.Create(Self);
  FTree.Name := TREE_NAME;
  FTree.Parent := FHost;
  FTree.Align := alClient;
  FTree.ReadOnly := True;
  FTree.ShowButtons := True;
  FTree.ShowLines := True;
  FTree.ShowRoot := True;
  FTree.RowSelect := True;
  FTree.HideSelection := False;
  FTree.PopupMenu := PopupMenu1;
  FTree.OnChange := @TreeChanged;
  FTree.OnDblClick := @TreeDblClick;
  FTree.MultiSelect := True;
  FTree.MultiSelectStyle := [msControlSelect, msShiftSelect];
  FTree.OnMouseMove := @TreeMouseMove;
  FTree.OnClick := @TreeUserClick;
  if FFontSize >= 7 then
    FTree.Font.Size := FFontSize;
  if ScrollTimer <> nil then
    ScrollTimer.Interval := 60;

  FWatch := TTimer.Create(Self);
  FWatch.Interval := WATCH_INTERVAL;
  FWatch.Enabled := False;
  FWatch.OnTimer := @WatchTimerTick;

  LogTree('EnsureTree: host=' + FHost.Name + ' tree=' + FTree.Name +
    ' parent-of-tree=' + FTree.Parent.Name);
end;

procedure TContents.EnsureTreeMenu;

  function AddItem(const ACaption: string): TMenuItem;
  begin
    Result := TMenuItem.Create(PopupMenu1);
    Result.Caption := ACaption;
    FTreeMenu.Add(Result);
  end;

  procedure AddSep;
  var
    s: TMenuItem;
  begin
    s := TMenuItem.Create(PopupMenu1);
    s.Caption := '-';
    FTreeMenu.Add(s);
  end;

begin
  if FTreeMenu <> nil then
    Exit;
  { 原版只有一个 &Collapse，没有 展开全部/折叠全部。这几项在运行时补出来，
    挂在 PopupMenu1 末尾（156 个原菜单项一个都不动）。 }
  FTreeMenu := TMenuItem.Create(PopupMenu1);
  FTreeMenu.Name := 'MITree';
  FTreeMenu.Caption := 'T&ree';
  PopupMenu1.Items.Add(FTreeMenu);

  AddItem('&Expand all').OnClick := @MenuExpandAllClick;
  AddItem('&Collapse all').OnClick := @MenuCollapseAllClick;
  AddSep;
  AddItem('&Refresh tree').OnClick := @MenuRefreshClick;
  AddItem('&Open collection...').OnClick := @MenuOpenCollectionClick;
  AddSep;
  AddItem('Add child &topic').OnClick := @MenuAddTopicClick;
  AddItem('Add child &item').OnClick := @MenuAddItemClick;
  AddSep;
  { 元素级操作：删除（叶子走 DeleteElement，有子元素走 DeleteSubtree）与
    "撤销最近一次删除"（撤销日志 info\smops.undo.dat）、跨父元素移动。
    这几项都在运行时补到 PopupMenu1 的 Tree 子菜单里，.lfm 一个字节都不动；
    原版 .lfm 里的 MIDelete / MIMoveElement 本身已经指向 DeleteClick /
    MIMoveElementClick，所以两条入口走的是同一段代码。 }
  AddItem('&Delete selected element...').OnClick := @MenuDeleteClick;
  AddItem('&Undo last delete').OnClick := @UndoDeleteClick;
  AddItem('&Move to parent slot...').OnClick := @MenuMoveClick;
  { 第 3 轮：筛选 / 排序 / 多选批量 / 导出 / 显示（全部运行时菜单项） }
  EnsureFeatureMenu;
end;

{ ---------------------------------------------------------------- 数据层 }
procedure TContents.DropCollection;
begin
  if FCollection <> nil then
    FreeAndNil(FCollection);
  FElems := nil;
  FConts := nil;
  FOrder := nil;
  if FTitleIds <> nil then
    FTitleIds.Clear;
  if FTitleTexts <> nil then
    FTitleTexts.Clear;
end;

function TContents.RootFile(const ASub: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FRoot) + ASub;
end;

function TContents.ResolveRoot: string;
var
  c: string;
begin
  Result := '';
  { 1) 命令行：--contents=PATH / --root=PATH / --open=PATH
        （sm19.lpr 用 --open 打开集合，Contents 跟它用同一个集合） }
  c := CmdValue('contents', '');
  if IsCollectionDir(c) then
    Exit(c);
  c := CmdValue('root', '');
  if IsCollectionDir(c) then
    Exit(c);
  c := CmdValue('open', '');
  if IsCollectionDir(c) then
    Exit(c);
  { 2) 自己上次打开过的 }
  c := IniRoot;
  if IsCollectionDir(c) then
    Exit(c);
  { 3) 设置里登记的默认集合 }
  c := CollectionRootFor(Self);
  if IsCollectionDir(c) then
    Exit(c);
end;

procedure TContents.ReloadData;
begin
  if FCollection = nil then
  begin
    FElems := nil;
    FConts := nil;
    FOrder := nil;
    Exit;
  end;
  FElems := FCollection.Elements;
  FConts := FCollection.Contents;
  FOrder := smnav.FlattenTree(FConts);
  FTitleIds.Clear;
  FTitleTexts.Clear;
  TouchStamps;
  LogTree(Format('reload %s slots=%d order=%d', [ExtractFileName(FRoot),
    Length(FConts), Length(FOrder)]));
end;

function TContents.TitleForSlot(ASlot: Integer): string;
var
  id, k: Integer;
  body: string;
  i: Integer;
begin
  Result := '';
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  id := FElems[ASlot - 1].TitleId;
  if id = -1 then
    Exit;
  k := FTitleIds.IndexOf(IntToStr(id));
  if k >= 0 then
    Result := FTitleTexts[k]
  else
  begin
    Result := PoolToUi(FCollection.ElementText(id));
    FTitleIds.Add(IntToStr(id));
    FTitleTexts.Add(Result);
  end;
  if Trim(Result) = '' then
  begin
    { 标题是空的（原版允许空标题，EXTEST 里有 5 个），退回正文首行，不然树上
      一排 "Topic #4" 谁也分不清哪个是哪个。 }
    body := PoolToUi(FCollection.ElementBodyBySlot(ASlot));
    body := StripTags(body);
    for i := 1 to Length(body) do
      if (body[i] = #13) or (body[i] = #10) then
        body[i] := ' ';
    Result := Trim(body);
  end;
end;

function TContents.NodeTextFor(ASlot: Integer): string;
var
  typ, id, cnt: Integer;
  t, head: string;
begin
  typ := 0;
  id := 0;
  t := '';
  cnt := 0;
  if (ASlot >= 1) and (ASlot <= Length(FElems)) then
  begin
    typ := FElems[ASlot - 1].ElementType;
    id := FElems[ASlot - 1].TitleId;
    t := TitleForSlot(ASlot);
  end;
  if t = '' then
    t := '(no title)'
  else if UTF8Length(t) > 40 then
    t := UTF8Copy(t, 1, 40) + '...';
  { 显示选项：类型 / ID / 标题 / 子元素计数，缺省仍然是原格式
    "Type #id  title"（默认三项都开、计数关，与之前完全一致）。 }
  head := '';
  if FShowType then
    head := TypeNameOf(Byte(typ));
  if FShowID then
  begin
    if head <> '' then
      head := head + ' ';
    head := head + '#' + IntToStr(id);
  end;
  if head <> '' then
    head := head + '  ';
  if FShowTitle or (head = '') then
    Result := head + t
  else
    Result := head;
  if FShowCount then
  begin
    cnt := ChildCountOfSlot(ASlot);
    Result := Result + Format(' (%d)', [cnt]);
  end;
  if Trim(Result) = '' then
    Result := 'slot ' + IntToStr(ASlot);
end;

procedure TContents.LoadTree;
var
  i, slot, parentSlot, guard, cap: Integer;
  order: TIntArray;
  node, parentNode: TTreeNode;
  nodes: array of TTreeNode;
begin
  if FTree = nil then
    Exit;
  FSyncing := True;
  FTree.Items.BeginUpdate;
  try
    FTree.Items.Clear;
    FFilteredOut := 0;
    if FCollection = nil then
    begin
      FTree.Items.Add(nil, '(no collection loaded - right-click > Tree > Open collection...)');
      Exit;
    end;
    { 显示顺序：树序来自 FlattenTree（= contents.dat 的权威顺序）；排序模式
      只在同一层里重排，父子关系不动。 }
    order := BuildDisplayOrder;
    cap := Length(FConts);
    if Length(FOrder) > cap then
      cap := Length(FOrder);
    if Length(order) > cap then
      cap := Length(order);
    SetLength(nodes, cap + 2);
    for i := 0 to High(order) do
    begin
      slot := order[i];
      if (slot < 1) or (slot > Length(FConts)) then
        Continue;
      if slot > Length(FElems) then
        Continue;
      { 过滤空槽：TitleId = -1 }
      if FElems[slot - 1].TitleId = -1 then
        Continue;
      if not SlotPassesFilter(slot) then
      begin
        Inc(FFilteredOut);
        Continue;
      end;
      { 父节点可能被筛掉了：挂到"最近的可见祖先"上，树才不会散成一堆根。
        过滤掉的分支里留下的后代仍然看得到，只是层级被提升。 }
      parentSlot := FConts[slot - 1].Parent;
      parentNode := nil;
      guard := 0;
      while (parentSlot >= 1) and (parentSlot <= High(nodes)) and (guard <= cap) do
      begin
        if nodes[parentSlot] <> nil then
        begin
          parentNode := nodes[parentSlot];
          Break;
        end;
        parentSlot := FConts[parentSlot - 1].Parent;
        Inc(guard);
      end;
      node := FTree.Items.AddChild(parentNode, NodeTextFor(slot));
      node.Data := Pointer(PtrInt(slot));
      nodes[slot] := node;
    end;
    FTree.FullExpand;
  finally
    FTree.Items.EndUpdate;
    FSyncing := False;
  end;
  Caption := Format('Contents - %s - %d slots', [ExtractFileName(FRoot),
    Length(FConts)]);
  UpdateStatus('');
  LogTreeNodes;
end;

procedure TContents.TouchStamps;
begin
  FStamp[0] := FileSig(RootFile('info\ElementInfo.dat'));
  FStamp[1] := FileSig(RootFile('info\contents.dat'));
  FStamp[2] := FileSig(RootFile('info\compon.dat'));
end;

function TContents.FilesChanged: Boolean;
begin
  Result := (FileSig(RootFile('info\ElementInfo.dat')) <> FStamp[0])
    or (FileSig(RootFile('info\contents.dat')) <> FStamp[1])
    or (FileSig(RootFile('info\compon.dat')) <> FStamp[2]);
end;

procedure TContents.OpenCollection(const ARoot: string);
begin
  FNote := '';
  if not IsCollectionDir(ARoot) then
  begin
    LogTree('OpenCollection: not a collection dir: ' + ARoot);
    UpdateStatus('not a collection');
    Exit;
  end;
  DropCollection;
  FRoot := ExcludeTrailingPathDelimiter(ARoot);
  FCollection := TSMCollection.Create(FRoot);
  try
    FCollection.Load;    { 算法矩阵缺失不影响树，忽略返回值 }
  except
    on E: Exception do
      LogTree('Load raised: ' + E.Message);
  end;
  SaveIniRoot(FRoot);
  ReloadData;
  LoadTree;
  LogTree('OpenCollection: ' + FRoot);
end;

procedure TContents.Refresh;
var
  sel: TIntArray;
begin
  if FCollection = nil then
  begin
    LoadTree;
    Exit;
  end;
  { 多选也要保留：批量菜单（模板 / 优先级 / 导出）是一条命令改多个元素，
    重刷后如果只剩一个选中，后面的命令就会作用错对象。 }
  sel := SelectedSlots;
  ReloadData;
  LoadTree;
  if Length(sel) > 0 then
    SelectSlots(sel);
end;

procedure TContents.RefreshTree;
begin
  Refresh;
end;

{ ---------------------------------------------------------------- 选中/同步 }
function TContents.SelectedSlot: Integer;
begin
  Result := 0;
  if (FTree = nil) or (FTree.Selected = nil) then
    Exit;
  Result := PtrInt(FTree.Selected.Data);
  if (Result < 1) or (Result > Length(FConts)) then
    Result := 0;
end;

function TContents.NodeForSlot(ASlot: Integer): TTreeNode;
var
  n: TTreeNode;
begin
  Result := nil;
  if FTree = nil then
    Exit;
  n := FTree.Items.GetFirstNode;
  while n <> nil do
  begin
    if PtrUInt(n.Data) = PtrUInt(ASlot) then
      Exit(n);
    n := n.GetNext;
  end;
end;

procedure TContents.SelectSlotInTree(ASlot: Integer; AExpandTo: Boolean);
var
  n: TTreeNode;
begin
  n := NodeForSlot(ASlot);
  if n = nil then
    Exit;
  FSyncing := True;
  try
    if AExpandTo then
    begin
      if n.Parent <> nil then
        n.Parent.Expand(True);
    end;
    { 树开了多选：程序化换选中时先把旧的多选清掉，否则会残留 "2 selected" }
    FTree.ClearSelection;
    FTree.Selected := n;
    n.MakeVisible;
  finally
    FSyncing := False;
  end;
end;

procedure TContents.UpdateStatus(const AExtra: string);
var
  slot, alive, selslot: Integer;
  s: string;
begin
  if FStatus = nil then
    Exit;
  alive := 0;
  if FConts <> nil then
    for slot := 1 to Length(FConts) do
      if (slot <= Length(FElems)) and (FElems[slot - 1].TitleId <> -1) then
        Inc(alive);
  if FRoot = '' then
    s := 'no collection'
  else
    s := Format('%s : %d live / %d slots', [ExtractFileName(FRoot), alive,
      Length(FConts)]);
  selslot := SelectedSlot;
  if selslot >= 1 then
    s := s + Format(' : selected slot %d', [selslot]);
  { 状态行顺带把当前筛选/排序状态说出来，截图里能直接看到效果。
    （"selected slot N" 上面已经拼过一次，这里不再重复。） }
  if FFilter <> cfAll then
    s := s + ' : filter ' + FilterNameOf(FFilter) + Format(' (%d hidden)', [FFilteredOut]);
  if FSort <> csTree then
    s := s + ' : sort ' + SortNameOf(FSort);
  if (FTree <> nil) and FTree.MultiSelect and (FTree.SelectionCount > 1) then
    s := s + Format(' : %d selected', [FTree.SelectionCount]);
  if AExtra <> '' then
  begin
    { 记成"最近一次操作"：树每 700ms 会同步一次 Element 窗口并 UpdateStatus('')，
      不记住的话批量操作的结果在屏幕上活不过一个 tick。用户点树时清掉。 }
    FNote := AExtra;
  end;
  if FNote <> '' then
    s := s + ' : ' + FNote;
  FStatus.Caption := s;
end;

{ ---------------------------------------------------------------- 事件 }
procedure TContents.TreeChanged(Sender: TObject; Node: TTreeNode);
var
  slot: Integer;
begin
  if FSyncing then
    Exit;
  if Node = nil then
    Exit;
  slot := PtrInt(Node.Data);
  if slot < 1 then
    Exit;
  FLastSlot := slot;
  UpdateStatus('');
  if ElWind = nil then
  begin
    LogTree(Format('tree selected slot=%d (no element window)', [slot]));
    Exit;
  end;
  { LCL 的 TTreeView 把选中变更事件放在 FChangeTimer 里"合并"派发：程序化改
    选中会有一次延迟回调，那一次回调报的是"当前"选中节点。所以这里再加一道
    幂等判据——Element 窗口已经在这个槽位上就不用再跳。 }
  if ElWind.CurrentSlot = slot then
  begin
    LogTree(Format('tree selected slot=%d (element window already there)', [slot]));
    Exit;
  end;
  LogTree(Format('click slot=%d node=[%s] -> ElWind.ShowElement', [slot, Node.Text]));
  try
    ElWind.ShowElement(slot);
  except
    on E: Exception do
      LogTree('ShowElement raised: ' + E.Message);
  end;
end;

procedure TContents.TreeDblClick(Sender: TObject);
begin
  if (FTree = nil) or (FTree.Selected = nil) then
    Exit;
  FTree.Selected.Expanded := not FTree.Selected.Expanded;
end;

procedure TContents.WatchTimerTick(Sender: TObject);
var
  slot: Integer;
  n: TTreeNode;
begin
  if not Visible then
    Exit;
  if FCollection = nil then
  begin
    if (FRoot = '') and IsCollectionDir(CmdValue('open', '')) then
      OpenCollection(CmdValue('open', ''));
    Exit;
  end;
  { Extract / Cloze 落了盘 -> 立刻重建树，新元素马上出现。
    （uElWind.pas 不归本任务改，所以没法在 Extract/Cloze 里直接回调；用落盘监视
    顶上，700ms 一次 stat，代价可以忽略。别的单元想显式刷新就调全局
    RefreshContentsTree / Contents.Refresh。） }
  if FilesChanged then
  begin
    LogTree('watch: files changed, refreshing');
    Refresh;
  end;

  { 1) 树跟着 Element 窗口走（ElWind.CurrentSlot 是 public） }
  if ElWind <> nil then
  begin
    slot := ElWind.CurrentSlot;
    if (slot >= 1) and (slot <> FLastSlot) and (slot <= Length(FConts)) then
    begin
      FLastSlot := slot;
      SelectSlotInTree(slot, False);
      UpdateStatus('');
    end;
  end;

  { 2) 自动化钩子：等树建好之后再跑，否则会被上一步的同步覆盖 }
  if not FDidAutoOp then
  begin
    if (FAutoAdd <> '') or (FAutoRename <> '') or (FAutoDelete <> '')
      or (FAutoDeleteDlg <> '') or (FAutoUndo <> '') or (FAutoMove <> '') then
    begin
      FDidAutoOp := True;
      RunAutoOp;
    end;
  end;

  { 3) --contents-click=N：模拟一次节点选中 }
  if FClickSlot > 0 then
  begin
    slot := FClickSlot;
    FClickSlot := 0;
    n := NodeForSlot(slot);
    if n <> nil then
    begin
      LogTree('auto-click slot ' + IntToStr(slot));
      FLastSlot := slot;
      FTree.Selected := n;
      { 直接调同一个处理函数：LCL 的选中事件是延迟合并派发的，程序化改选中时
        那次回调可能被下一次改选中"吃掉"，所以这里显式走一遍点击链路。鼠标真
        点击走的是 OnChange -> 同一个 TreeChanged。 }
      TreeChanged(FTree, n);
    end
    else
      LogTree('auto-click slot ' + IntToStr(slot) + ': no such node');
  end;

  { 4) 第 3 轮的自动化钩子：筛选 / 排序 / 显示 / 多选 / 批量 / 导出。
    只在树已经建好之后跑一次，走的是菜单完全相同的代码路径。 }
  if (not FFeatDone) and ((FAutoFilter <> '') or (FAutoSort <> '')
    or (FAutoDisplay <> '') or (FAutoSelect <> '') or (FAutoBatch <> '')
    or (FAutoExport <> '')) then
  begin
    FFeatDone := True;
    RunFeatureAutoOp;
  end;

  { 5) R10：--contents-menu=ITEM[,ITEM...] 在树建好之后依次点真实菜单项，
    与 --contents-add 等钩子一样走 TMenuItem.Click 的 OnClick 链。 }
  if (not FMenuDone) and (Trim(FAutoMenu) <> '') and (FCollection <> nil) then
  begin
    FMenuDone := True;
    RunMenuAutoOp;
    if HasCmdFlag('contents-exit') then
    begin
      LogTree('auto-menu: --contents-exit -> halt');
      Halt(0);
    end;
  end;
end;

procedure TContents.RunAutoOp;
var
  rest, f1, f2, title, msg: string;
  slot, newSlot, typ: Integer;
begin
  if FAutoAdd <> '' then
  begin
    rest := FAutoAdd;
    SplitFirst(rest, f1);
    SplitFirst(rest, f2);
    slot := StrToIntDef(Trim(f1), 0);
    typ := StrToIntDef(Trim(f2), 0);
    title := Trim(rest);
    if title = '' then
      title := 'Auto ' + TypeNameOf(Byte(typ));
    LogTree(Format('auto-add: parent=%d type=%d title=[%s]', [slot, typ, title]));
    if AddChildElement(slot, Byte(typ), title, newSlot, msg) then
    begin
      Refresh;
      SelectSlotInTree(newSlot, True);
      LogTree('auto-add: new slot ' + IntToStr(newSlot));
      if ElWind <> nil then
        ElWind.ShowElement(newSlot);
    end
    else
      LogTree('auto-add FAILED: ' + msg);
  end;
  if FAutoRename <> '' then
  begin
    rest := FAutoRename;
    SplitFirst(rest, f1);
    slot := StrToIntDef(Trim(f1), 0);
    title := Trim(rest);
    if title <> '' then
    begin
      LogTree(Format('auto-rename: slot=%d title=[%s]', [slot, title]));
      if RenameElement(slot, title, msg) then
      begin
        Refresh;
        SelectSlotInTree(slot, False);
        LogTree('auto-rename ok');
      end
      else
        LogTree('auto-rename FAILED: ' + msg);
    end;
  end;

  { --contents-move=SLOT,PARENT[,AFTER] }
  if FAutoMove <> '' then
  begin
    rest := FAutoMove;
    SplitFirst(rest, f1);
    slot := StrToIntDef(Trim(f1), 0);
    SplitFirst(rest, f2);
    typ := StrToIntDef(Trim(f2), 0);
    LogTree(Format('auto-move: slot=%d parent=%d after=%s',
      [slot, typ, Trim(rest)]));
    if not MoveSlotTo(slot, typ, StrToIntDef(Trim(rest), 0), True) then
      LogTree('auto-move FAILED');
  end;

  { --contents-delete=SLOT：不弹框，直接走同一段删除代码 }
  if FAutoDelete <> '' then
  begin
    rest := FAutoDelete;
    SplitFirst(rest, f1);
    slot := StrToIntDef(Trim(f1), 0);
    LogTree(Format('auto-delete: slot=%d (auto-yes)', [slot]));
    if DeleteSlotGUI(slot, True) then
      LogTree('auto-delete: ok')
    else
      LogTree('auto-delete: FAILED');
  end;

  { --contents-delete-dlg=SLOT：选中后走真实确认对话框（截图/端到端） }
  if FAutoDeleteDlg <> '' then
  begin
    rest := FAutoDeleteDlg;
    SplitFirst(rest, f1);
    slot := StrToIntDef(Trim(f1), 0);
    LogTree(Format('auto-delete-dlg: slot=%d (dialog path)', [slot]));
    if NodeForSlot(slot) <> nil then
      SelectSlotInTree(slot, True);
    LogTree('auto-delete-dlg: calling DeleteDialog');
    DeleteDialog;
    LogTree('auto-delete-dlg: DeleteDialog returned');
  end;

  { --contents-undo：恢复最近一次删除 }
  if FAutoUndo <> '' then
  begin
    LogTree('auto-undo: restoring the most recent delete');
    UndoDeleteDialog;
    LogTree('auto-undo: returned');
  end;
end;

procedure TContents.MenuExpandAllClick(Sender: TObject);
begin
  ExpandAll;
end;

procedure TContents.MenuCollapseAllClick(Sender: TObject);
begin
  CollapseAll;
end;

procedure TContents.MenuRefreshClick(Sender: TObject);
begin
  Refresh;
end;

procedure TContents.MenuOpenCollectionClick(Sender: TObject);
var
  dlg: TSelectDirectoryDialog;
begin
  dlg := TSelectDirectoryDialog.Create(Self);
  try
    if FRoot <> '' then
      dlg.InitialDir := FRoot;
    if dlg.Execute then
      OpenCollection(dlg.FileName);
  finally
    dlg.Free;
  end;
end;

procedure TContents.MenuAddTopicClick(Sender: TObject);
begin
  AddChildDialog(0);
end;

procedure TContents.MenuAddItemClick(Sender: TObject);
begin
  AddChildDialog(1);
end;

procedure TContents.ExpandAll;
begin
  if FTree <> nil then
    FTree.FullExpand;
end;

procedure TContents.CollapseAll;
begin
  if FTree <> nil then
    FTree.FullCollapse;
end;

procedure TContents.LogTree(const S: string);
var
  sl: TStringList;
begin
  try
    sl := TStringList.Create;
    try
      if FileExists(ExtractFilePath(ParamStr(0)) + TREE_LOG) then
        sl.LoadFromFile(ExtractFilePath(ParamStr(0)) + TREE_LOG);
      sl.Add(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + S);
      if sl.Count > 600 then
        while sl.Count > 400 do
          sl.Delete(0);
      sl.SaveToFile(ExtractFilePath(ParamStr(0)) + TREE_LOG);
    finally
      sl.Free;
    end;
  except
  end;
end;

{ ---------------------------------------------------------------- 建新元素 }
function TContents.AddChildElement(AParentSlot: Integer; AType: Byte;
  const ATitle: string; out ANewSlot: Integer; out AMsg: string): Boolean;
var
  info, conts, contsBefore, rtx, mem, lst, ptr: TBytes;
  tmpl, rec, titleBytes: TBytes;
  spec: TSMNewElementSpec;
  titleId, slot, i, tmplSlot, off, rows, errsOld, errsNew: Integer;
  files: TSMFileWrites;
  err: string;
  detail: TStringList;
  ok: Boolean;
begin
  Result := False;
  ANewSlot := 0;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  if AParentSlot < 1 then
  begin
    AMsg := 'Select a parent element in the tree first.';
    Exit;
  end;
  if AParentSlot > Length(FConts) then
  begin
    AMsg := 'Selected slot is out of range.';
    Exit;
  end;

  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  conts := ReadBytes(RootFile('info\contents.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\contents.dat';
    Exit;
  end;
  rtx := ReadBytes(RootFile('registry\Text.rtx'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.rtx';
    Exit;
  end;
  mem := ReadBytes(RootFile('registry\Text.mem'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.mem';
    Exit;
  end;
  lst := ReadBytes(RootFile('registry\Text.lst'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.lst';
    Exit;
  end;
  ptr := ReadBytes(RootFile('registry\Text.ptr'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.ptr';
    Exit;
  end;

  { 模板：优先同类型的活元素，其次父元素，最后第 1 条记录 }
  tmplSlot := 0;
  for i := 1 to Length(FElems) do
    if (FElems[i - 1].ElementType = AType) and (FElems[i - 1].TitleId <> -1) then
    begin
      tmplSlot := i;
      Break;
    end;
  if tmplSlot = 0 then
    tmplSlot := AParentSlot;
  rows := Length(info) div SM_ELEMENT_SIZE;
  if (tmplSlot < 1) or (tmplSlot > rows) then
    tmplSlot := 1;
  SetLength(tmpl, SM_ELEMENT_SIZE);
  Move(info[(tmplSlot - 1) * SM_ELEMENT_SIZE], tmpl[0], SM_ELEMENT_SIZE);

  { 标题先落文本池，拿到新的文本 ID（文本 ID = mem 的一基行号） }
  titleBytes := UiToPoolBytes(ATitle);
  try
    titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, titleBytes, AParentSlot);
  except
    on E: Exception do
    begin
      AMsg := 'text pool write failed: ' + E.Message;
      Exit;
    end;
  end;

  slot := FindFreeSlot(info);
  if slot = 0 then
    slot := rows + 1;

  spec.ElementType := AType;
  spec.TitleId := titleId;
  spec.ComponPos := SM_NO_COMPON;   { 新元素暂时没有组件（正文为空） }
  spec.AF := 0;                     { 按类型取默认 A-Factor }
  spec.Ordinal := -1;               { MaxOrdinal + 1 }
  rec := NewElementRecord(info, tmpl, spec);
  PutElementRecord(info, slot, rec);

  { contents：作为父元素的最后一个子元素插入（同时维护 FirstChild/LastChild、
    兄弟链、DescendantCount、ChildCount —— 缺了 ChildCount 原版树不画展开框） }
  contsBefore := Copy(conts, 0, Length(conts));
  try
    InsertAsLastChild(conts, AParentSlot, slot);
  except
    on E: Exception do
    begin
      AMsg := 'contents insert failed: ' + E.Message;
      Exit;
    end;
  end;
  { 复用空槽时，原槽位的残留 flags=1 要清掉，否则会被当成"已删除残留" }
  off := (slot - 1) * SM_CONTENT_SIZE;
  if off + SM_CONTENT_SIZE <= Length(conts) then
    conts[off] := 0;

  { 落盘前自检：原有集合本身可能就带着老残留（EXTEST 的 12/13 号槽 parent=7
    但不在子链上），所以判据是"错误数不能比改动前多"，而不是"必须零错误"。 }
  detail := TStringList.Create;
  try
    errsOld := 0;
    { SkipDeadRows = True：原版集合里**空槽的 contents 残留行**是正常的，
       它们的 flags=1 但 parent 还写着原父节点（EXTEST 的 row 12/13 就是这样，
        见 smwrite.MarkRowDead 的注释）。死行不在活树里，原版完全容忍。
        以前这里用严格模式，导致 Extract / Cloze 在 EXTEST 上直接拒绝工作 —— 
        那不是数据坏了，是我们的校验器比原版严。 }
      if not VerifyContents(contsBefore, detail, True) then
      errsOld := CountVerifyErrors(detail);
    detail.Clear;
    errsNew := 0;
    { SkipDeadRows = True：原版集合里**空槽的 contents 残留行**是正常的，
       它们的 flags=1 但 parent 还写着原父节点（EXTEST 的 row 12/13 就是这样，
        见 smwrite.MarkRowDead 的注释）。死行不在活树里，原版完全容忍。
        以前这里用严格模式，导致 Extract / Cloze 在 EXTEST 上直接拒绝工作 —— 
        那不是数据坏了，是我们的校验器比原版严。 }
      if not VerifyContents(conts, detail, True) then
      errsNew := CountVerifyErrors(detail);
    if errsNew > errsOld then
    begin
      AMsg := 'contents self-check failed, nothing written:' + LineEnding + detail.Text;
      Exit;
    end;
  finally
    detail.Free;
  end;
  if not ChainContains(conts, AParentSlot, slot) then
  begin
    AMsg := 'new element is not chained under the parent, nothing written.';
    Exit;
  end;

  SetLength(files, 6);
  files[0].Path := RootFile('info\ElementInfo.dat');
  files[0].Data := info;
  files[1].Path := RootFile('info\contents.dat');
  files[1].Data := conts;
  files[2].Path := RootFile('registry\Text.rtx');
  files[2].Data := rtx;
  files[3].Path := RootFile('registry\Text.mem');
  files[3].Data := mem;
  files[4].Path := RootFile('registry\Text.lst');
  files[4].Data := lst;
  files[5].Path := RootFile('registry\Text.ptr');
  files[5].Data := ptr;
  if not CommitFiles(files, err) then
  begin
    AMsg := 'write failed: ' + err;
    Exit;
  end;
  ANewSlot := slot;
  Result := True;
  LogTree(Format('AddChildElement: type=%s parent=%d newSlot=%d titleId=%d',
    [TypeNameOf(AType), AParentSlot, slot, titleId]));
end;

function TContents.RenameElement(ASlot: Integer; const ANewTitle: string;
  out AMsg: string): Boolean;
var
  info, rtx, mem, lst, ptr, rec, tb: TBytes;
  newId, off: Integer;
  files: TSMFileWrites;
  err: string;
  ok: Boolean;
begin
  Result := False;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  if (ASlot < 1) or (ASlot > Length(FConts)) then
  begin
    AMsg := 'Slot out of range.';
    Exit;
  end;
  if Trim(ANewTitle) = '' then
  begin
    AMsg := 'Title is empty.';
    Exit;
  end;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  rtx := ReadBytes(RootFile('registry\Text.rtx'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.rtx';
    Exit;
  end;
  mem := ReadBytes(RootFile('registry\Text.mem'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.mem';
    Exit;
  end;
  lst := ReadBytes(RootFile('registry\Text.lst'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.lst';
    Exit;
  end;
  ptr := ReadBytes(RootFile('registry\Text.ptr'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.ptr';
    Exit;
  end;

  off := (ASlot - 1) * SM_ELEMENT_SIZE;
  if off + SM_ELEMENT_SIZE > Length(info) then
  begin
    AMsg := 'Slot is beyond ElementInfo.dat';
    Exit;
  end;

  tb := UiToPoolBytes(ANewTitle);
  try
    newId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, tb, ASlot);
  except
    on E: Exception do
    begin
      AMsg := 'text pool write failed: ' + E.Message;
      Exit;
    end;
  end;

  SetLength(rec, SM_ELEMENT_SIZE);
  Move(info[off], rec[0], SM_ELEMENT_SIZE);
  SetI32(rec, EI_TITLE_ID, newId);      { +2 titleTextId }
  PutElementRecord(info, ASlot, rec);

  SetLength(files, 5);
  files[0].Path := RootFile('info\ElementInfo.dat');
  files[0].Data := info;
  files[1].Path := RootFile('registry\Text.rtx');
  files[1].Data := rtx;
  files[2].Path := RootFile('registry\Text.mem');
  files[2].Data := mem;
  files[3].Path := RootFile('registry\Text.lst');
  files[3].Data := lst;
  files[4].Path := RootFile('registry\Text.ptr');
  files[4].Data := ptr;
  if not CommitFiles(files, err) then
  begin
    AMsg := 'write failed: ' + err;
    Exit;
  end;
  Result := True;
  LogTree(Format('RenameElement: slot=%d newTitleId=%d title=[%s]',
    [ASlot, newId, ANewTitle]));
end;

{ ---------------------------------------------------------------- 界面动作 }
procedure TContents.AddChildDialog(AType: Byte);
var
  parentSlot, newSlot: Integer;
  title, msg, kindName: string;
begin
  if FCollection = nil then
  begin
    MessageDlg('New element', 'No collection open.' + LineEnding +
      'Right-click the tree and pick Tree > Open collection...', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  parentSlot := SelectedSlot;
  if parentSlot < 1 then
    parentSlot := FCollection.RootOrdinal;
  if parentSlot < 1 then
  begin
    MessageDlg('New element', 'No parent element.', mtInformation, [mbOK], 0);
    Exit;
  end;
  kindName := TypeNameOf(AType);
  title := 'New ' + LowerCase(kindName);
  if not InputQuery('New ' + kindName,
    Format('New %s as the last child of slot %d.'#13#10'Title:', [kindName, parentSlot]),
    title) then
    Exit;
  if Trim(title) = '' then
    title := 'New ' + LowerCase(kindName);
  if AddChildElement(parentSlot, AType, title, newSlot, msg) then
  begin
    Refresh;
    SelectSlotInTree(newSlot, True);
    UpdateStatus('added ' + kindName + ' at slot ' + IntToStr(newSlot));
    if ElWind <> nil then
      ElWind.ShowElement(newSlot);
  end
  else
    MessageDlg('New ' + kindName, msg, mtError, [mbOK], 0);
end;

procedure TContents.RenameDialog;
var
  slot: Integer;
  title, msg: string;
begin
  slot := SelectedSlot;
  if slot < 1 then
  begin
    MessageDlg('Rename', 'Select the element to rename first.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  title := UTF8Copy(TitleForSlot(slot), 1, 120);
  if not InputQuery('Rename element', Format('New title for slot %d:', [slot]), title) then
    Exit;
  if Trim(title) = '' then
    Exit;
  if RenameElement(slot, title, msg) then
  begin
    Refresh;
    SelectSlotInTree(slot, False);
    UpdateStatus('renamed slot ' + IntToStr(slot));
  end
  else
    MessageDlg('Rename', msg, mtError, [mbOK], 0);
end;

{ ---------------------------------------------------------------- 删除/恢复 }

{ 槽位现在是不是"活"的。smelementops 的删除是逻辑删除：ElementInfo 里
  titleTextId 变 -1、contents 行 flags 变 1，两个条件任一命中就当死槽。 }
function TContents.SlotAlive(ASlot: Integer): Boolean;
begin
  Result := False;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].TitleId = -1 then
    Exit;
  if (FConts <> nil) and (ASlot <= Length(FConts)) and (FConts[ASlot - 1].Flags <> 0) then
    Exit;
  Result := True;
end;

{ 直接子元素个数。以子链（FirstChild -> NextSibling）为准：原版偶尔会让
  contents 里的 ChildCount 与真实子链不同步，链上数出来的才是"树里看得见"的那些。 }
function TContents.ChildCountOfSlot(ASlot: Integer): Integer;
var
  cur, guard, rows: Integer;
begin
  Result := 0;
  if (FConts = nil) or (ASlot < 1) or (ASlot > Length(FConts)) then
    Exit;
  rows := Length(FConts);
  cur := FConts[ASlot - 1].FirstChild;
  guard := 0;
  while (cur >= 1) and (cur <= rows) and (guard <= rows) do
  begin
    if SlotAlive(cur) then
      Inc(Result);
    cur := FConts[cur - 1].NextSibling;
    Inc(guard);
  end;
  if (Result = 0) and (FConts[ASlot - 1].ChildCount > 0) then
    Result := FConts[ASlot - 1].ChildCount;
end;

{ 删除的统一入口。
  AAutoYes = False -> 走确认对话框（菜单/工具栏的真实路径）
  AAutoYes = True  -> 跳过对话框（--contents-delete 自动化，走的是同一段删除代码）
  返回 True 表示真的删了、树也已经刷新过。 }
function TContents.DeleteSlotGUI(ASlot: Integer; AAutoYes: Boolean): Boolean;
var
  kids: Integer;
  res: TSMDeleteResult;
  what, q, op: string;
begin
  Result := False;
  if FCollection = nil then
  begin
    if not AAutoYes then
      MessageDlg('Delete', 'No collection open.' + LineEnding +
        'Right-click the tree and pick Tree > Open collection...',
        mtInformation, [mbOK], 0);
    Exit;
  end;
  if (ASlot < 1) or (ASlot > Length(FConts)) then
  begin
    if not AAutoYes then
      MessageDlg('Delete', 'Select the element to delete first.', mtInformation,
        [mbOK], 0);
    Exit;
  end;
  if not SlotAlive(ASlot) then
  begin
    LogTree('DeleteSlotGUI: slot ' + IntToStr(ASlot) + ' is already deleted/empty');
    if not AAutoYes then
      MessageDlg('Delete', Format('Slot %d is already deleted or is an empty slot.',
        [ASlot]), mtInformation, [mbOK], 0);
    Exit;
  end;

  kids := ChildCountOfSlot(ASlot);
  what := NodeTextFor(ASlot);

  if kids > 0 then
  begin
    { DeleteElement 会拒绝删有子元素的元素，所以先问一句，走 DeleteSubtree }
    q := 'Delete the branch under this element?' + LineEnding + LineEnding + what +
      LineEnding + LineEnding +
      Format('This element has %d child element(s). DeleteElement would refuse it; ' +
      'DeleteSubtree removes the element together with all its descendants.', [kids]) +
      LineEnding + LineEnding +
      'Every removed element is written to info\' + SM_UNDO_FILE +
      ' and can be restored with Tree > Undo last delete.';
    if (not AAutoYes) and
      (MessageDlg('Delete branch', q, mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
      Exit;
    if not DeleteSubtree(FCollection, ASlot, res) then
    begin
      LogTree('DeleteSlotGUI: DeleteSubtree slot ' + IntToStr(ASlot) +
        ' failed: ' + res.Message);
      if not AAutoYes then
        MessageDlg('Delete failed', res.Message, mtError, [mbOK], 0);
      Exit;
    end;
    op := Format('deleted slot %d + %d descendant(s)', [ASlot, res.DeletedCount - 1]);
  end
  else
  begin
    q := 'Delete this element?' + LineEnding + LineEnding + what + LineEnding +
      LineEnding +
      'DeleteElement unlinks it from contents.dat and marks its ElementInfo record ' +
      'deleted (titleTextId = -1). It stays recoverable through info\' + SM_UNDO_FILE +
      ' (Tree > Undo last delete).';
    if (not AAutoYes) and
      (MessageDlg('Delete element', q, mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
      Exit;
    if not DeleteElement(FCollection, ASlot, res) then
    begin
      LogTree('DeleteSlotGUI: DeleteElement slot ' + IntToStr(ASlot) +
        ' failed: ' + res.Message);
      if not AAutoYes then
        MessageDlg('Delete failed', res.Message, mtError, [mbOK], 0);
      Exit;
    end;
    op := Format('deleted slot %d', [ASlot]);
  end;

  LogTree(Format('DeleteSlotGUI: slot=%d kids=%d auto=%s -> [%s]',
    [ASlot, kids, BoolToStr(AAutoYes, True), res.Message]));
  LogTree(Format('DeleteSlotGUI: parent=%d prev=%d next=%d deleted=%d undoDepth=%d',
    [res.ParentSlot, res.PrevSlot, res.NextSlot, res.DeletedCount,
     UndoDepth(FCollection)]));

  { 树从盘上重读（smelementops 是直接改文件的），并把选掉落下来的位置 }
  Refresh;
  if (res.ParentSlot >= 1) and (res.ParentSlot <= Length(FConts)) then
  begin
    SelectSlotInTree(res.ParentSlot, False);
    if ElWind <> nil then
    begin
      try
        ElWind.ShowElement(res.ParentSlot);
      except
        on E: Exception do
          LogTree('DeleteSlotGUI: ShowElement raised: ' + E.Message);
      end;
    end;
  end;
  UpdateStatus(op);
  Result := True;
end;

{ 删除选中元素：.lfm 里 MIDelete 和工具栏 Delete 都指向 DeleteClick -> 这里。 }
procedure TContents.DeleteDialog;
begin
  DeleteSlotGUI(SelectedSlot, False);
end;

procedure TContents.MenuDeleteClick(Sender: TObject);
begin
  DeleteDialog;
end;

procedure TContents.MenuMoveClick(Sender: TObject);
begin
  MoveDialog;
end;

{ 撤销日志里那一条记录的"删除前的父元素 / 前一兄弟"（原始 37 字节里 CT_PARENT、CT_PREV
  两个 Word）。RestoreElement 的这两个参数只做交叉校验、以日志为准，所以这里读出来喂给它。 }
function UndoRowParentOf(const AE: TSMUndoEntry): Integer;
begin
  Result := Word(AE.Row[CT_PARENT]) or (Word(AE.Row[CT_PARENT + 1]) shl 8);
end;

function UndoRowPrevOf(const AE: TSMUndoEntry): Integer;
begin
  Result := Word(AE.Row[CT_PREV]) or (Word(AE.Row[CT_PREV + 1]) shl 8);
end;

{ 恢复最近一次删除。
  smelementops 没有暴露"恢复最近一条"的单函数，但 LoadUndoLog 把日志整个给出来了，
  日志是**追加**写的，所以最近一次删除的记录在数组尾部。一次 DeleteSubtree 会在尾部
  追加一整块（子树根在前、后代在后），所以从尾部往前找：第一条"现在还是死的"记录
  先试单体恢复；如果它还有同样死着的子记录，说明同属一次子树删除，改用 RestoreSubtree
  把整块挂回去。父元素/兄弟已经被删掉的那些条目恢复会失败（RestoreCore 先校验再落盘，
  不会写坏数据），失败就继续往前找。 }
procedure TContents.UndoDeleteDialog;
var
  log: TSMUndoLog;
  err, lastMsg, op: string;
  i, j, depth, tried, par, prev: Integer;
  hasDeadKid, ok: Boolean;
  res: TSMRestoreResult;
begin
  if FCollection = nil then
  begin
    MessageDlg('Undo delete', 'No collection open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  depth := UndoDepth(FCollection);
  if depth <= 0 then
  begin
    MessageDlg('Undo delete',
      'Nothing to undo: info\' + SM_UNDO_FILE + ' holds no delete record.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if not LoadUndoLog(FCollection, log, err) then
  begin
    MessageDlg('Undo delete', 'info\' + SM_UNDO_FILE + ' is unusable: ' + err,
      mtError, [mbOK], 0);
    Exit;
  end;
  LogTree(Format('UndoDelete: undoDepth=%d logEntries=%d', [depth, Length(log)]));

  tried := 0;
  lastMsg := '';
  for i := High(log) downto 0 do
  begin
    if SlotAlive(log[i].Slot) then
    begin
      LogTree(Format('UndoDelete: skip slot %d (already alive)', [log[i].Slot]));
      Continue;
    end;
    Inc(tried);
    hasDeadKid := False;
    par := UndoRowParentOf(log[i]);
    for j := 0 to High(log) do
      if (log[j].Slot <> log[i].Slot) and (UndoRowParentOf(log[j]) = log[i].Slot)
        and (not SlotAlive(log[j].Slot)) then
        hasDeadKid := True;
    prev := UndoRowPrevOf(log[i]);
    if hasDeadKid then
      ok := RestoreSubtree(FCollection, log[i].Slot, res)
    else
      ok := RestoreElement(FCollection, log[i].Slot, par, prev, res);
    if ok then
    begin
      LogTree(Format('UndoDelete: slot=%d subtree=%s count=%d msg=[%s]',
        [res.Slot, BoolToStr(hasDeadKid, True), res.RestoredCount, res.Message]));
      op := Format('restored slot %d (%d element(s))', [res.Slot, res.RestoredCount]);
      Refresh;
      SelectSlotInTree(res.Slot, True);
      if ElWind <> nil then
      begin
        try
          ElWind.ShowElement(res.Slot);
        except
          on E: Exception do
            LogTree('UndoDelete: ShowElement raised: ' + E.Message);
        end;
      end;
      UpdateStatus(op + Format(' : %d undo record(s) left', [UndoDepth(FCollection)]));
      if UndoDepth(FCollection) > 0 then
        LogTree('UndoDelete: ' + IntToStr(UndoDepth(FCollection)) + ' record(s) still pending');
      Exit;
    end;
    lastMsg := res.Message;
    LogTree(Format('UndoDelete: slot %d not restorable: %s', [log[i].Slot, res.Message]));
  end;

  MessageDlg('Undo delete',
    Format('Nothing could be restored: %d delete record(s) in the log, %d tried.' +
    LineEnding + LineEnding + 'Last error: %s', [depth, tried, lastMsg]),
    mtError, [mbOK], 0);
end;

procedure TContents.UndoDeleteClick(Sender: TObject);
begin
  UndoDeleteDialog;
end;

{ 把 ASlot 移到 AParent 下（AAfter = 0 -> 挂成第一个子元素；否则挂在 AAfter 之后）。 }
function TContents.MoveSlotTo(ASlot, AParent, AAfter: Integer; AAuto: Boolean): Boolean;
var
  msg: string;
begin
  Result := False;
  if FCollection = nil then
  begin
    if not AAuto then
      MessageDlg('Move', 'No collection open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if (ASlot < 1) or (ASlot > Length(FConts)) then
  begin
    if not AAuto then
      MessageDlg('Move', 'Select the element to move first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if AParent < 1 then
  begin
    if not AAuto then
      MessageDlg('Move', 'The new parent slot must be >= 1.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not MoveElement(FCollection, ASlot, AParent, AAfter, msg) then
  begin
    LogTree(Format('MoveSlotTo: slot=%d parent=%d after=%d FAILED: %s',
      [ASlot, AParent, AAfter, msg]));
    if not AAuto then
      MessageDlg('Move failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  LogTree(Format('MoveSlotTo: slot=%d parent=%d after=%d ok: %s',
    [ASlot, AParent, AAfter, msg]));
  Refresh;
  SelectSlotInTree(ASlot, True);
  UpdateStatus(Format('moved slot %d under slot %d', [ASlot, AParent]));
  Result := True;
end;

{ 菜单 Tree > Move to parent slot...：问一个 "父槽位" 或 "父槽位,兄弟槽位"。 }
procedure TContents.MoveDialog;
var
  slot, newPar, after: Integer;
  s, rest, f1: string;
begin
  if FCollection = nil then
  begin
    MessageDlg('Move', 'No collection open.' + LineEnding +
      'Right-click the tree and pick Tree > Open collection...',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
  begin
    MessageDlg('Move', 'Select the element to move first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FConts[slot - 1].Parent > 0 then
    s := IntToStr(FConts[slot - 1].Parent)
  else
    s := '';
  if not InputQuery('Move element',
    Format('Move slot %d' + LineEnding + '%s' + LineEnding + LineEnding +
    'New parent slot (or "PARENT,AFTER" to hang it after a sibling):',
    [slot, NodeTextFor(slot)]), s) then
    Exit;
  rest := Trim(s);
  if rest = '' then
    Exit;
  SplitFirst(rest, f1);
  newPar := StrToIntDef(Trim(f1), 0);
  after := StrToIntDef(Trim(rest), 0);
  MoveSlotTo(slot, newPar, after, False);
end;

{ ======================================================================
  R10：Contents 菜单接线的共享实现
  ----------------------------------------------------------------------
  本段全部是本单元私有的小工具；.lfm / .lpi / 其它 .pas 一个字节都不动。
  数据层一律调用已经测试过的单元（smordinal / smpriority / smcommands /
  smrefs / smelwindtmpl / smelwindlearn / smwrite / smelementops），这里
  只做「取选中 -> 问参数 -> 调数据层 -> 刷树 / 写日志」的胶水。
  ======================================================================= }

{ 浏览器按槽位选中一行：走 TBrowser.StringGrid1MouseDown 的真实命中路径
  （Ctrl+点击 = 切换选中），不直接改它的私有 FSelected。 }
function ContentsBrowserSelectSlot(ABrowser: TBrowser; ASlot: Integer): Boolean;
var
  g: TStringGrid;
  r, x, y: Integer;
  c, rr: Longint;
begin
  Result := False;
  if ABrowser = nil then
    Exit;
  g := ABrowser.StringGrid1;
  if g = nil then
    Exit;
  r := ABrowser.RowOfSlot(ASlot);
  if r <= 0 then
    Exit;
  { MouseToCell 会把滚动 / 固定行都算进去；与其手算坐标，不如反查一行能落在
    目标行上的 (x,y)，再交给真实的事件处理函数。这样不依赖网格内部布局。 }
  for y := 1 to g.Height - 1 do
  begin
    c := -1;
    rr := -1;
    g.MouseToCell(1, y, c, rr);
    if rr <> r then
      Continue;
    for x := 1 to g.Width - 1 do
    begin
      c := -1;
      rr := -1;
      g.MouseToCell(x, y, c, rr);
      if (rr = r) and (c >= g.FixedCols) then
      begin
        ABrowser.StringGrid1MouseDown(g, mbLeft, [ssCtrl], x, y);
        Exit(True);
      end;
    end;
  end;
end;


{ ==================================================================
  R15 helper block (agent-45): Contents handlers whose semantics are
  already known from the reconstructed data layer.
  ================================================================== }

function R15FirstLetter(const S: string): Char;
var
  i: Integer;
begin
  Result := '#';
  for i := 1 to Length(S) do
    if S[i] > ' ' then
    begin
      if S[i] in ['a'..'z'] then
        Result := Chr(Ord(S[i]) - 32)
      else if S[i] in ['A'..'Z', '0'..'9'] then
        Result := S[i]
      else
        Result := '#';
      Exit;
    end;
end;

function R15SafeName(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    if S[i] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.', ' '] then
      Result := Result + S[i]
    else
      Result := Result + '_';
  Result := Trim(Result);
  if Result = '' then
    Result := 'subset';
end;

function TContents.R15Confirm(const ATitle, AMsg: string): Boolean;
begin
  { --contents-quiet / --contents-yes 自动化下不弹确认框 }
  Result := FAutoQuiet or FAutoYes or ConfirmOp(ATitle, AMsg);
end;

function TContents.R15RootSlot: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to Length(FConts) do
    if (FConts[i - 1].Parent = 0) and SlotAlive(i) then
      Exit(i);
  if Length(FConts) > 0 then
    Result := 1;
end;

{ ------------------------------------------------------------------ 统计窗口 }
procedure TContents.R15ShowStatsWindow;
const
  NAMES: array[0..11] of string = ('burden', 'itemburden', 'topicburden',
    'retention', 'memorized', 'total', 'itemtotal', 'itemmemorized', 'time',
    'topicreps', 'Recall', 'fi');
var
  f: TForm;
  grid: TStringGrid;
  img: TImage;
  bmp: TBitmap;
  c: TCanvas;
  vals: array[0..11] of Integer;
  tots: array[0..11] of Integer;
  has: array[0..11] of Boolean;
  i, maxAbs, bw, y, row, v: Integer;
  today, total: Integer;
  label_, value: string;
begin
  if FCollection = nil then
  begin
    NoteFail('Statistics', 'No collection open.');
    Exit;
  end;
  for i := 0 to 11 do
  begin
    has[i] := FCollection.StatsPair(NAMES[i], today, total);
    vals[i] := today;
    tots[i] := total;
    if not has[i] then
    begin
      tots[i] := 0;
      vals[i] := 0;
    end;
  end;
  maxAbs := 1;
  for i := 0 to 11 do
    if Abs(vals[i]) > maxAbs then
      maxAbs := Abs(vals[i]);

  f := TForm.Create(Application);
  f.Caption := 'Statistics - ' + ExtractFileName(FRoot);
  f.Width := 860;
  f.Height := 520;
  f.Position := poScreenCenter;

  grid := TStringGrid.Create(f);
  grid.Parent := f;
  grid.Left := 8;
  grid.Top := 8;
  grid.Width := 330;
  grid.Height := 470;
  grid.ColCount := 4;
  grid.RowCount := 13;
  grid.FixedRows := 1;
  grid.Cells[0, 0] := 'metric';
  grid.Cells[1, 0] := 'today';
  grid.Cells[2, 0] := 'total';
  grid.Cells[3, 0] := 'file';
  for i := 0 to 11 do
  begin
    grid.Cells[0, i + 1] := NAMES[i];
    if has[i] then
    begin
      grid.Cells[1, i + 1] := IntToStr(vals[i]);
      grid.Cells[2, i + 1] := IntToStr(tots[i]);
      grid.Cells[3, i + 1] := 'stats\' + NAMES[i] + '.dat';
    end
    else
    begin
      grid.Cells[1, i + 1] := '-';
      grid.Cells[2, i + 1] := '-';
      grid.Cells[3, i + 1] := 'missing';
    end;
  end;

  img := TImage.Create(f);
  img.Parent := f;
  img.Left := 350;
  img.Top := 8;
  img.Width := 490;
  img.Height := 470;
  bmp := TBitmap.Create;
  bmp.Width := 490;
  bmp.Height := 470;
  c := bmp.Canvas;
  c.Brush.Color := clWhite;
  c.FillRect(0, 0, bmp.Width, bmp.Height);
  c.Font.Name := 'Tahoma';
  c.Font.Size := 9;
  c.TextOut(8, 6, 'stats/*.dat values (drawn by our TCanvas; today == total on 4-byte files)');
  for i := 0 to 11 do
  begin
    y := 30 + i * 36;
    c.Brush.Color := clBtnFace;
    c.FillRect(90, y, 470, y + 20);
    bw := 0;
    if maxAbs > 0 then
      bw := (Abs(vals[i]) * 370) div maxAbs;
    if has[i] then
      c.Brush.Color := clGreen
    else
      c.Brush.Color := clSilver;
    c.FillRect(90, y, 90 + bw, y + 20);
    c.Brush.Style := bsClear;
    c.TextOut(4, y + 3, NAMES[i]);
    label_ := IntToStr(vals[i]);
    if NAMES[i] = 'retention' then
      label_ := Format('%.2f%%', [vals[i] / 100.0]);
    c.TextOut(Min(90 + bw + 4, 440), y + 3, label_);
  end;
  img.Picture.Assign(bmp);
  bmp.Free;

  f.Show;
  f.BringToFront;
  LogTree(Format('stats window: collection=%s', [FRoot]));
  for i := 0 to 11 do
    LogTree(Format('stats %-14s today=%d total=%d present=%s',
      [NAMES[i], vals[i], tots[i], BoolToStr(has[i], True)]));
end;

{ ------------------------------------------------------------------ 历史窗口 }
procedure TContents.R15ShowHistoryWindow;
const
  REC = 39;
var
  f: TForm;
  grid: TStringGrid;
  data: TBytes;
  ok: Boolean;
  slots: TIntArray;
  ids: TIntArray;
  i, k, row, n, off, cnt: Integer;
  eid, reps, lapses, grade, newInt: Integer;
  fixed: Byte;
  when: Double;
  title: string;
begin
  if FCollection = nil then
  begin
    NoteFail('Repetition history', 'No collection open.');
    Exit;
  end;
  slots := SelectedSlots;
  if Length(slots) = 0 then
  begin
    if (ElWind <> nil) and (ElWind.CurrentSlot >= 1) then
      SetLength(slots, 1);
    if Length(slots) > 0 then
      slots[0] := ElWind.CurrentSlot;
  end;
  if Length(slots) = 0 then
  begin
    NoteFail('Repetition history', 'Select an element in the tree first.');
    Exit;
  end;
  data := ReadBytes(RootFile('info\RepetitionHistory.dat'), ok);
  if not ok then
  begin
    NoteFail('Repetition history', 'Cannot read info\RepetitionHistory.dat');
    Exit;
  end;
  { RepetitionHistory.dat +0 是元素槽位号（ABC 实测：槽位 5 的 titleId=6，
    历史记录 +0=5；四篇已复习元素的 +0 正好是 2/3/4/5）。 }
  SetLength(ids, Length(slots));
  for i := 0 to High(slots) do
    ids[i] := slots[i];

  f := TForm.Create(Application);
  f.Caption := 'Repetition history - ' + ExtractFileName(FRoot);
  f.Width := 760;
  f.Height := 420;
  f.Position := poScreenCenter;
  grid := TStringGrid.Create(f);
  grid.Parent := f;
  grid.Align := alClient;
  grid.ColCount := 8;
  grid.FixedRows := 1;
  grid.Cells[0, 0] := 'row';
  grid.Cells[1, 0] := 'date/time';
  grid.Cells[2, 0] := 'reps(+4)';
  grid.Cells[3, 0] := 'lapses(+6)';
  grid.Cells[4, 0] := 'grade(+24)';
  grid.Cells[5, 0] := 'new interval(+25)/1000';
  grid.Cells[6, 0] := 'fixed(+27)';
  grid.Cells[7, 0] := 'element id(+0)';
  row := 0;
  cnt := 0;
  n := Length(data) div REC;
  for i := 0 to n - 1 do
  begin
    off := i * REC;
    eid := Integer(data[off]) or (Integer(data[off + 1]) shl 8) or
      (Integer(data[off + 2]) shl 16) or (Integer(data[off + 3]) shl 24);
    for k := 0 to High(ids) do
      if ids[k] = eid then
      begin
        reps := Integer(data[off + 4]) or (Integer(data[off + 5]) shl 8);
        lapses := Integer(data[off + 6]) or (Integer(data[off + 7]) shl 8);
        Move(data[off + 10], when, SizeOf(Double));
        grade := data[off + 24];
        newInt := Integer(data[off + 25]) or (Integer(data[off + 26]) shl 8);
        fixed := data[off + 27];
        Inc(row);
        if row >= grid.RowCount then
          grid.RowCount := row + 1;
        grid.Cells[0, row] := IntToStr(i + 1);
        grid.Cells[1, row] := FormatDateTime('yyyy-mm-dd hh:nn', when);
        grid.Cells[2, row] := IntToStr(reps);
        grid.Cells[3, row] := IntToStr(lapses);
        grid.Cells[4, row] := IntToStr(grade);
        grid.Cells[5, row] := Format('%.3f', [newInt / 1000.0]);
        grid.Cells[6, row] := IntToStr(fixed);
        grid.Cells[7, row] := IntToStr(eid);
        Inc(cnt);
        Break;
      end;
  end;
  if cnt = 0 then
  begin
    grid.RowCount := 2;
    grid.Cells[0, 1] := 'no history records for the selected element(s)';
  end;
  title := '';
  if (Length(slots) = 1) and (slots[0] >= 1) and (slots[0] <= Length(FElems)) then
    title := TitleForSlot(slots[0]);
  f.Caption := Format('Repetition history - slot %d %s - %d record(s)',
    [slots[0], title, cnt]);
  f.Show;
  f.BringToFront;
  LogTree(Format('history window: slots=%d records=%d fileRows=%d',
    [Length(slots), cnt, n]));
  for i := 0 to Min(cnt, 8) - 1 do
    LogTree(Format('history row %s %s reps=%s lapses=%s grade=%s',
      [grid.Cells[0, i + 1], grid.Cells[1, i + 1], grid.Cells[2, i + 1],
       grid.Cells[3, i + 1], grid.Cells[4, i + 1]]));
end;

{ ------------------------------------------------------------------ 地图窗口 }
procedure TContents.R15ShowMapWindow;
var
  f: TForm;
  img: TImage;
  bmp: TBitmap;
  c: TCanvas;
  root, i, depth, y, x, w: Integer;
  slots: TIntArray;
  title: string;
begin
  if FCollection = nil then
  begin
    NoteFail('View as map', 'No collection open.');
    Exit;
  end;
  root := SelectedSlot;
  if root < 1 then
    root := R15RootSlot;
  if root < 1 then
  begin
    NoteFail('View as map', 'Nothing to draw.');
    Exit;
  end;
  slots := DescendantsOfSlot(root, True);
  f := TForm.Create(Application);
  f.Caption := 'Contents map - slot ' + IntToStr(root);
  f.Width := 900;
  f.Height := 620;
  f.Position := poScreenCenter;
  img := TImage.Create(f);
  img.Parent := f;
  img.Align := alClient;
  bmp := TBitmap.Create;
  bmp.Width := 900;
  bmp.Height := 620;
  c := bmp.Canvas;
  c.Brush.Color := clWhite;
  c.FillRect(0, 0, bmp.Width, bmp.Height);
  c.Font.Name := 'Tahoma';
  c.Font.Size := 8;
  y := 10;
  for i := 0 to High(slots) do
  begin
    depth := SlotDepth(slots[i]);
    x := 10 + depth * 40;
    w := 240;
    c.Brush.Color := clCream;
    c.Rectangle(x, y, x + w, y + 24);
    title := TitleForSlot(slots[i]);
    if Length(title) > 38 then
      title := Copy(title, 1, 38) + '...';
    c.TextOut(x + 4, y + 5, Format('%d %s', [slots[i], title]));
    Inc(y, 30);
    if y > bmp.Height - 40 then
      Break;
  end;
  c.Brush.Style := bsClear;
  c.TextOut(10, bmp.Height - 24, Format('map of %d element(s) under slot %d',
    [Length(slots), root]));
  img.Picture.Assign(bmp);
  bmp.Free;
  f.Show;
  f.BringToFront;
  LogTree(Format('map window: root=%d slots=%d', [root, Length(slots)]));
end;

{ ------------------------------------------------------------------ subset }
function TContents.R15WriteSubset(const AName: string; out AMsg: string): Boolean;
var
  slots, all: TIntArray;
  path: string;
  fs: TFileStream;
  i, sel, n: Integer;
begin
  Result := False;
  AMsg := '';
  sel := SelectedSlot;
  if sel >= 1 then
    slots := DescendantsOfSlot(sel, True)
  else
    slots := AllLiveSlots;
  if Length(slots) = 0 then
  begin
    AMsg := 'Nothing selected.';
    Exit;
  end;
  path := RootFile('subsets');
  ForceDirectories(path);
  path := IncludeTrailingPathDelimiter(path) + R15SafeName(AName) + '.sub';
  n := 0;
  fs := TFileStream.Create(path, fmCreate);
  try
    for i := 0 to High(slots) do
    begin
      all := nil;
      SetLength(all, 1);
      all[0] := slots[i];
      fs.WriteBuffer(all[0], SizeOf(LongInt));
      Inc(n);
    end;
    Result := True;
  finally
    fs.Free;
  end;
  AMsg := Format('%d slot(s) -> %s', [n, path]);
  LogTree('subset: ' + AMsg);
end;

{ ------------------------------------------------------------------ 学习数据 CSV }
function TContents.R15ExportLearning(const APath: string; out AMsg: string): Boolean;
const
  REC = 39;
var
  data: TBytes;
  ok: Boolean;
  slots: TIntArray;
  ids: TIntArray;
  sl: TStringList;
  i, k, off, n: Integer;
  eid, reps, lapses, grade, newInt: Integer;
  fixed: Byte;
  when: Double;
begin
  Result := False;
  AMsg := '';
  slots := SelectedSlots;
  if Length(slots) = 0 then
    slots := AllLiveSlots;
  if Length(slots) = 0 then
  begin
    AMsg := 'No element selected.';
    Exit;
  end;
  data := ReadBytes(RootFile('info\RepetitionHistory.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\RepetitionHistory.dat';
    Exit;
  end;
  { 同历史窗口：+0 = 元素槽位号。 }
  SetLength(ids, Length(slots));
  for i := 0 to High(slots) do
    ids[i] := slots[i];
  sl := TStringList.Create;
  try
    sl.Add('elementId,slot,title,reps,lapses,when,grade,newIntervalX1000,fixed');
    n := Length(data) div REC;
    for i := 0 to n - 1 do
    begin
      off := i * REC;
      eid := Integer(data[off]) or (Integer(data[off + 1]) shl 8) or
        (Integer(data[off + 2]) shl 16) or (Integer(data[off + 3]) shl 24);
      for k := 0 to High(ids) do
        if ids[k] = eid then
        begin
          reps := Integer(data[off + 4]) or (Integer(data[off + 5]) shl 8);
          lapses := Integer(data[off + 6]) or (Integer(data[off + 7]) shl 8);
          Move(data[off + 10], when, SizeOf(Double));
          grade := data[off + 24];
          newInt := Integer(data[off + 25]) or (Integer(data[off + 26]) shl 8);
          fixed := data[off + 27];
          sl.Add(Format('%d,%d,"%s",%d,%d,%s,%d,%.3f,%d',
            [eid, slots[k], StringReplace(TitleForSlot(slots[k]), '"', '""',
             [rfReplaceAll]), reps, lapses,
             FormatDateTime('yyyy-mm-dd hh:nn:ss', when), grade,
             newInt / 1000.0, fixed]));
          Break;
        end;
    end;
    Result := WriteUtf8File(APath, sl.Text, True);
    if Result then
      AMsg := Format('%d history row(s) -> %s', [sl.Count - 1, APath])
    else
      AMsg := 'Cannot write ' + APath;
  finally
    sl.Free;
  end;
  LogTree('export learning: ' + AMsg);
end;

{ ------------------------------------------------------------------ XML }
function TContents.R15ExportXML(const APath: string; out AMsg: string): Boolean;
var
  slots: TIntArray;
  sl: TStringList;
  i: Integer;
  body: string;
begin
  Result := False;
  AMsg := '';
  slots := SelectedSlots;
  if Length(slots) = 0 then
    slots := AllLiveSlots;
  if Length(slots) = 0 then
  begin
    AMsg := 'No element selected.';
    Exit;
  end;
  sl := TStringList.Create;
  try
    sl.Add('<?xml version="1.0" encoding="utf-8"?>');
    sl.Add('<sm19collection root="' + HtmlOf(FRoot) + '">');
    for i := 0 to High(slots) do
    begin
      try
        body := FCollection.ElementBodyBySlot(slots[i]);
      except
        body := '';
      end;
      body := StringReplace(body, ']]>', ']]&gt;', [rfReplaceAll]);
      sl.Add(Format('  <element slot="%d" type="%d" title="%s">',
        [slots[i], FElems[slots[i] - 1].ElementType,
         HtmlOf(TitleForSlot(slots[i]))]));
      sl.Add('    <body><![CDATA[' + body + ']]></body>');
      sl.Add('  </element>');
    end;
    sl.Add('</sm19collection>');
    Result := WriteUtf8File(APath, sl.Text, True);
    if Result then
      AMsg := Format('%d element(s) -> %s', [Length(slots), APath])
    else
      AMsg := 'Cannot write ' + APath;
  finally
    sl.Free;
  end;
  LogTree('export xml: ' + AMsg);
end;

{ ------------------------------------------------------------------ A-Factor }
function TContents.R15WriteAFactor(const ASlots: TIntArray; AValue: Double;
  out AMsg: string): Boolean;
var
  info: TBytes;
  ok: Boolean;
  i, off, n: Integer;
  six: TBytes;
begin
  Result := False;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  six := smnumcodec.EncodeAF(AValue);
  n := 0;
  for i := 0 to High(ASlots) do
  begin
    off := (ASlots[i] - 1) * SM_ELEMENT_SIZE;
    if (off < 0) or (off + SM_ELEMENT_SIZE > Length(info)) then
      Continue;
    Move(six[0], info[off + smnumcodec.SM_AF_OFFSET], smnumcodec.SM_NUM_SIZE);
    Inc(n);
  end;
  if n = 0 then
  begin
    AMsg := 'Nothing selected.';
    Exit;
  end;
  if not WriteElementInfo(info, AMsg) then
    Exit;
  AMsg := Format('A-Factor %.6g written to %d element(s)', [AValue, n]);
  Result := True;
end;

{ ------------------------------------------------------------------ 文件夹分组 }
function TContents.R15Folders(AParent: Integer; AFlatten: Boolean;
  out AMsg: string): Boolean;
var
  kids: TIntArray;
  i, k, folder, moved, p: Integer;
  letter: Char;
  names: TStringList;
  msg: string;
  isConcept: Boolean;
begin
  Result := False;
  AMsg := '';
  p := AParent;
  if p < 1 then
    p := SelectedSlot;
  if p < 1 then
    p := R15RootSlot;
  if p < 1 then
  begin
    AMsg := 'Select the branch to arrange first.';
    Exit;
  end;
  if AFlatten then
  begin
    { 先把已有 concept 文件夹的直接子元素提回当前父级，再重新分组。 }
    kids := ChildrenOfSlot(p);
    for i := 0 to High(kids) do
      if (kids[i] <= Length(FElems)) and (FElems[kids[i] - 1].ElementType = 4) then
      begin
        kids := ChildrenOfSlot(kids[i]);
        for k := 0 to High(kids) do
          MoveElement(FCollection, kids[k], p, 0, msg);
        kids := ChildrenOfSlot(p);
      end;
  end;
  kids := ChildrenOfSlot(p);
  names := TStringList.Create;
  try
    names.Sorted := True;
    moved := 0;
    for i := 0 to High(kids) do
    begin
      if (kids[i] < 1) or (kids[i] > Length(FElems)) then
        Continue;
      if FElems[kids[i] - 1].TitleId = -1 then
        Continue;
      isConcept := FElems[kids[i] - 1].ElementType = 4;
      if isConcept then
        Continue;
      letter := R15FirstLetter(TitleForSlot(kids[i]));
      k := names.IndexOf(letter);
      if k < 0 then
      begin
        if not InsertNewElement(p, 0, p, 4, 'Folder ' + letter, '', folder, msg) then
        begin
          AMsg := 'Cannot create folder: ' + msg;
          Exit;
        end;
        names.AddObject(letter, TObject(PtrInt(folder)));
        k := names.IndexOf(letter);
      end
      else
        folder := Integer(PtrInt(names.Objects[k]));
      if MoveElement(FCollection, kids[i], folder, 0, msg) then
        Inc(moved);
    end;
    if moved = 0 then
    begin
      AMsg := 'No element needed regrouping.';
      Exit;
    end;
    Refresh;
    AMsg := Format('%d element(s) arranged into %d folder(s) under slot %d',
      [moved, names.Count, p]);
    Result := True;
  finally
    names.Free;
  end;
end;

{ ------------------------------------------------------------------ 查找 }
function TContents.R15FindInTree(const ATerm: string; ABackwards: Boolean): Boolean;
var
  order: TIntArray;
  term, title, body, lc: string;
  i, start, posn, step, j: Integer;
begin
  Result := False;
  term := LowerCase(Trim(ATerm));
  if term = '' then
    Exit;
  order := BuildDisplayOrder;
  if Length(order) = 0 then
    order := AllLiveSlots;
  if Length(order) = 0 then
    Exit;
  start := 0;
  for i := 0 to High(order) do
    if order[i] = SelectedSlot then
    begin
      start := i;
      Break;
    end;
  if ABackwards then
    step := -1
  else
    step := 1;
  posn := start;
  for j := 1 to Length(order) do
  begin
    posn := posn + step;
    if posn > High(order) then
      posn := 0
    else if posn < 0 then
      posn := High(order);
    title := LowerCase(TitleForSlot(order[posn]));
    body := '';
    try
      body := LowerCase(FCollection.ElementBodyBySlot(order[posn]));
    except
      body := '';
    end;
    lc := title + ' ' + body;
    if Pos(term, lc) > 0 then
    begin
      FLastFindTerm := ATerm;
      FLastFindPos := posn;
      GoToSlot(order[posn]);
      LogTree(Format('find "%s": slot %d (title match=%s)',
        [ATerm, order[posn], BoolToStr(Pos(term, title) > 0, True)]));
      Exit(True);
    end;
  end;
  NoteFail('Find', 'Not found: ' + ATerm);
end;

{ ------------------------------------------------------------------ 学习动作 }
procedure TContents.R15LearnSlots(const AAction, ATitle: string);
var
  slots: TIntArray;
  i, n, nxt: Integer;
begin
  if not RequireSelection(ATitle, slots) then
    Exit;
  n := 0;
  for i := 0 to High(slots) do
    if LearnAction(Self, FCollection, slots[i], AAction, nxt) then
      Inc(n);
  if n > 0 then
  begin
    Refresh;
    NoteOk(ATitle, Format('%d of %d element(s) processed.', [n, Length(slots)]));
  end
  else
    NoteFail(ATitle, 'No element was processed (see contents_tree.log).');
end;

{ ------------------------------------------------------------------ 待复习队列 }
procedure TContents.R15AddToQueue(const AKind, ATitle: string);
var
  slots: TIntArray;
  i, n, slot: Integer;
  msg: string;
  path: string;
  data: TBytes;
  fs: TFileStream;
  ok: Boolean;
  exists: Boolean;
  k: Integer;
  infoBefore: TBytes;
  infoOk: Boolean;
  queueMsg, restoreMsg: string;
begin
  if AKind = 'all' then
    slots := AllLiveSlots
  else if not RequireSelection(ATitle, slots) then
    Exit;
  n := 0;
  infoBefore := ReadBytes(RootFile('info\ElementInfo.dat'), infoOk);
  if AKind = 'drill' then
  begin
    path := RootFile('info\drill.dat');
    data := ReadBytes(path, ok);
    if not ok then
      data := nil;
    for i := 0 to High(slots) do
    begin
      slot := slots[i];
      exists := False;
      k := 0;
      while (k + 4) <= Length(data) do
      begin
        if (Integer(data[k]) or (Integer(data[k + 1]) shl 8) or
            (Integer(data[k + 2]) shl 16) or (Integer(data[k + 3]) shl 24)) = slot then
        begin
          exists := True;
          Break;
        end;
        Inc(k, 4);
      end;
      if exists then
        Continue;
      SetLength(data, Length(data) + 4);
      data[High(data) - 3] := Byte(slot and $FF);
      data[High(data) - 2] := Byte((slot shr 8) and $FF);
      data[High(data) - 1] := 0;
      data[High(data)] := 0;
      Inc(n);
    end;
    if n = 0 then
    begin
      NoteOk(ATitle, 'All selected elements are already in the drill queue.');
      Exit;
    end;
    fs := TFileStream.Create(path, fmCreate);
    try
      if Length(data) > 0 then
        fs.WriteBuffer(data[0], Length(data));
    finally
      fs.Free;
    end;
    Refresh;
    NoteOk(ATitle, Format('%d element(s) added to the drill queue.', [n]));
    Exit;
  end
  else
  begin
    for i := 0 to High(slots) do
      if QueueElement(FCollection, slots[i], msg) then
        Inc(n);
    { QueueElement 在拒绝时可能已经改动过元素记录（实测会把 +12/+16 清零），
      所以只要不是全部成功，就把整份 ElementInfo 回滚到调用前的快照。 }
    queueMsg := msg;
    if (n < Length(slots)) and infoOk then
      WriteElementInfo(infoBefore, restoreMsg);
    msg := queueMsg;
  end;
  if n > 0 then
  begin
    Refresh;
    NoteOk(ATitle, Format('%d element(s) added.', [n]));
  end
  else
    NoteFail(ATitle, 'No element was added: ' + msg + LineEnding +
      '(element records restored)');
end;

{ ------------------------------------------------------------------ 移到 concept }
procedure TContents.R15MoveToCategory;
var
  slots: TIntArray;
  i, n: Integer;
  s, msg: string;
  concept: Integer;
begin
  if not RequireSelection('Move to concept', slots) then
    Exit;
  if not AskText('Move to concept',
    'Target concept slot (an element of type Concept):', '', s) then
    Exit;
  concept := StrToIntDef(Trim(s), 0);
  if (concept < 1) or (concept > Length(FElems)) or
     (FElems[concept - 1].ElementType <> 4) then
  begin
    NoteFail('Move to concept', 'Not a concept slot: ' + Trim(s));
    Exit;
  end;
  n := 0;
  for i := 0 to High(slots) do
    if (slots[i] <> concept) and MoveElement(FCollection, slots[i], concept, 0, msg) then
      Inc(n);
  if n > 0 then
  begin
    Refresh;
    SelectSlotInTree(concept, True);
    NoteOk('Move to concept', Format('%d element(s) moved under concept %d.',
      [n, concept]));
  end
  else
    NoteFail('Move to concept', 'Nothing moved.');
end;

{ ---------------------------------------------------------------- 小工具 }
procedure TContents.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。
    与 uElWind.WiredAction 同一实现。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TContents.QuietMode: Boolean;
begin
  Result := FAutoQuiet;
end;

function TContents.ConfirmOp(const ATitle, AMsg: string): Boolean;
begin
  if FAutoQuiet or FAutoYes then
    Exit(True);
  Result := MessageDlg(ATitle, AMsg, mtConfirmation, [mbYes, mbNo], 0) = mrYes;
end;

{ 取一个数：自动化时从 --contents-number=A[,B...] 里依次取，取完用默认值；
  交互时用 InputQuery。返回 False = 用户取消。 }
function TContents.AskNumber(const ATitle, APrompt: string; ADefault: Double;
  out AValue: Double): Boolean;
var
  s, f: string;
  p: Integer;
begin
  AValue := ADefault;
  Result := True;
  if FAutoQuiet then
  begin
    if Trim(FAutoNumbers) <> '' then
    begin
      p := Pos(',', FAutoNumbers);
      if p = 0 then
      begin
        f := FAutoNumbers;
        FAutoNumbers := '';
      end
      else
      begin
        f := Copy(FAutoNumbers, 1, p - 1);
        FAutoNumbers := Copy(FAutoNumbers, p + 1, MaxInt);
      end;
      if not TryStrToFloat(Trim(f), AValue) then
        AValue := ADefault;
    end;
    Exit;
  end;
  s := FormatFloat('0.######', ADefault);
  if not InputQuery(ATitle, APrompt, s) then
    Exit(False);
  if not TryStrToFloat(Trim(s), AValue) then
  begin
    NoteFail(ATitle, 'Not a number: ' + Trim(s));
    Exit(False);
  end;
end;

function TContents.AskText(const ATitle, APrompt, ADefault: string;
  out AValue: string): Boolean;
var
  s: string;
begin
  AValue := ADefault;
  Result := True;
  if FAutoQuiet then
  begin
    if Trim(FAutoText) <> '' then
      AValue := FAutoText;
    Exit;
  end;
  s := ADefault;
  if not InputQuery(ATitle, APrompt, s) then
    Exit(False);
  AValue := Trim(s);
end;

{ 保存文件路径：自动化时用 --contents-file=PATH（缺省落到 reports\），
  交互时弹真实 TSaveDialog。返回空串 = 用户取消。 }
function TContents.AskSavePath(const ATitle, ADefaultName: string): string;
var
  dlg: TSaveDialog;
begin
  Result := '';
  if FAutoQuiet then
  begin
    if Trim(FAutoFile) <> '' then
      Exit(FAutoFile);
    Exit(ReportsPath(ADefaultName));
  end;
  dlg := TSaveDialog.Create(nil);
  try
    dlg.Title := ATitle;
    dlg.InitialDir := RootFile('reports');
    dlg.FileName := ADefaultName;
    dlg.Filter := 'Text files (*.txt)|*.txt|HTML files (*.html;*.htm)|*.html;*.htm|All files (*.*)|*.*';
    dlg.Options := dlg.Options + [ofOverwritePrompt, ofPathMustExist];
    if dlg.Execute then
      Result := dlg.FileName;
  finally
    dlg.Free;
  end;
end;

procedure TContents.NoteOk(const ATitle, AMsg: string);
begin
  if AMsg <> '' then
    LogTree(ATitle + ': ' + AMsg);
  UpdateStatus(ATitle + ': ' + Copy(AMsg, 1, 120));
  if (not FAutoQuiet) and (AMsg <> '') then
    MessageDlg(ATitle, AMsg, mtInformation, [mbOK], 0);
end;

procedure TContents.NoteFail(const ATitle, AMsg: string);
begin
  LogTree(ATitle + ' FAILED: ' + AMsg);
  UpdateStatus(ATitle + ' failed: ' + Copy(AMsg, 1, 100));
  if not FAutoQuiet then
    MessageDlg(ATitle, AMsg, mtError, [mbOK], 0);
end;

function TContents.RequireSelection(const ATitle: string;
  out ASlots: TIntArray): Boolean;
begin
  ASlots := SelectedSlots;
  Result := Length(ASlots) > 0;
  if not Result then
    NoteFail(ATitle, 'Select one or more elements in the tree first.');
end;

{ ---------------------------------------------------------------- 树/导航 }
procedure TContents.GoToSlot(ASlot: Integer);
begin
  if (ASlot < 1) or (FCollection = nil) then
    Exit;
  if ASlot > Length(FConts) then
    Exit;
  SelectSlotInTree(ASlot, True);
  FLastSlot := ASlot;
  if ElWind <> nil then
  begin
    ElWind.Show;
    ElWind.ShowElement(ASlot);
  end;
  UpdateStatus(Format('goto slot %d', [ASlot]));
  LogTree(Format('goto slot %d', [ASlot]));
end;

function TContents.ChildrenOfSlot(ASlot: Integer): TIntArray;
var
  cur, guard: Integer;
begin
  SetLength(Result, 0);
  if (ASlot < 1) or (ASlot > Length(FConts)) then
    Exit;
  cur := FConts[ASlot - 1].FirstChild;
  guard := 0;
  while (cur >= 1) and (cur <= Length(FConts)) and (guard <= Length(FConts)) do
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := cur;
    cur := FConts[cur - 1].NextSibling;
    Inc(guard);
  end;
end;

function TContents.DescendantsOfSlot(ASlot: Integer;
  AIncludeSelf: Boolean): TIntArray;
var
  i: Integer;

  function IsUnder(AParent, ASlot2: Integer): Boolean;
  var
    cur, guard: Integer;
  begin
    Result := False;
    cur := ASlot2;
    guard := 0;
    while (cur >= 1) and (cur <= Length(FConts)) and (guard <= Length(FConts) + 1) do
    begin
      if FConts[cur - 1].Parent = AParent then
        Exit(True);
      cur := FConts[cur - 1].Parent;
      Inc(guard);
    end;
  end;

begin
  SetLength(Result, 0);
  if (ASlot < 1) or (ASlot > Length(FConts)) then
    Exit;
  if AIncludeSelf then
  begin
    SetLength(Result, 1);
    Result[0] := ASlot;
  end;
  for i := 1 to Length(FConts) do
  begin
    if i = ASlot then
      Continue;
    if i > Length(FElems) then
      Continue;
    if FElems[i - 1].TitleId = -1 then
      Continue;
    if IsUnder(ASlot, i) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i;
    end;
  end;
end;

function TContents.AncestorsOfSlot(ASlot: Integer): TIntArray;
var
  cur, guard, i: Integer;
  t: Integer;
begin
  SetLength(Result, 0);
  if (ASlot < 1) or (ASlot > Length(FConts)) then
    Exit;
  cur := ASlot;
  guard := 0;
  while (cur >= 1) and (cur <= Length(FConts)) and
    (guard <= Length(FConts) + 1) do
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := cur;
    cur := FConts[cur - 1].Parent;
    Inc(guard);
  end;
  { 变成 根 -> ... -> 自己 }
  if Length(Result) > 1 then
    for i := 0 to (Length(Result) - 1) div 2 do
    begin
      t := Result[i];
      Result[i] := Result[Length(Result) - 1 - i];
      Result[Length(Result) - 1 - i] := t;
    end;
end;

function TContents.AllLiveSlots: TIntArray;
var
  i: Integer;
begin
  SetLength(Result, 0);
  for i := 1 to Length(FElems) do
    if FElems[i - 1].TitleId <> -1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i;
    end;
end;

procedure TContents.AncestorsDblClick(Sender: TObject);
var
  lb: TCheckListBox;
  slot: Integer;
begin
  if not (Sender is TCheckListBox) then
    Exit;
  lb := TCheckListBox(Sender);
  if (lb.ItemIndex < 0) or (lb.ItemIndex >= lb.Items.Count) then
    Exit;
  slot := Integer(PtrUInt(lb.Items.Objects[lb.ItemIndex]));
  if slot >= 1 then
    GoToSlot(slot);
end;

{ 打开一个浏览器窗口并把它过滤成「这些槽位」。走的是真实的
  TBrowser.LoadCollectionRoot / 网格 Ctrl+点击 / fmSelection 过滤。 }
procedure TContents.ShowBrowserSlots(const ASlots: TIntArray; const ACaption: string);
var
  b: TBrowser;
  i, n: Integer;
begin
  if FCollection = nil then
  begin
    NoteFail(ACaption, 'No collection open.');
    Exit;
  end;
  if Length(ASlots) = 0 then
  begin
    NoteFail(ACaption, 'Nothing to show: no matching element.');
    Exit;
  end;
  b := TBrowser.Create(Application);
  try
    b.Caption := 'Browser - ' + ExtractFileName(FRoot) + ' - ' + ACaption;
    b.SilentDialogs := FAutoQuiet;
    b.LoadCollectionRoot(FRoot);
    b.Show;
    b.SetFilter(fmAll);
    n := 0;
    for i := 0 to High(ASlots) do
      if ContentsBrowserSelectSlot(b, ASlots[i]) then
        Inc(n);
    if n > 0 then
      b.SetFilter(fmSelection);
    b.BringToFront;
    LogTree(Format('browser(%s): %d of %d slot(s) selected',
      [ACaption, n, Length(ASlots)]));
  except
    on E: Exception do
    begin
      LogTree('ShowBrowserSlots(' + ACaption + ') failed: ' +
        E.ClassName + ': ' + E.Message);
      b.Free;
      NoteFail(ACaption, E.Message);
    end;
  end;
end;

{ ---------------------------------------------------------------- 写盘工具 }
function TContents.WriteElementInfo(const AInfo: TBytes;
  out AMsg: string): Boolean;
var
  files: TSMFileWrites;
  err: string;
begin
  AMsg := '';
  SetLength(files, 1);
  files[0].Path := RootFile('info\ElementInfo.dat');
  files[0].Data := AInfo;
  Result := CommitFiles(files, err);
  if not Result then
    AMsg := err;
end;

{ Advance：Topic 缩短「绝对」interval（减天数），Item 缩短「相对」interval
  （按百分比乘），All = 两者都做。只写 +16/+17 两个字节，其它字段不动。 }
function TContents.AdvanceIntervals(const ASlots: TIntArray; const AKind: string;
  ADays, APercent: Double; out AMsg: string): Boolean;
var
  info: TBytes;
  ok: Boolean;
  i, off, iv, nv: Integer;
  typ: Byte;
  n: Integer;
begin
  Result := False;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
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
    if (AKind = 'topics') and (typ <> 0) then
      Continue;
    if (AKind = 'items') and (typ <> 1) then
      Continue;
    if (AKind = 'all') and (typ > 1) then
      Continue;
    iv := Integer(info[off + 16]) or (Integer(info[off + 17]) shl 8);
    if typ = 0 then
      nv := iv - Round(ADays)
    else
      nv := Round(iv * (1.0 - APercent / 100.0));
    if typ = 0 then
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
      info[off + 16] := Byte(nv and $FF);
      info[off + 17] := Byte((nv shr 8) and $FF);
      Inc(n);
    end;
  end;
  if n = 0 then
  begin
    AMsg := 'No matching element needed an interval change.';
    Exit;
  end;
  if not WriteElementInfo(info, AMsg) then
    Exit;
  AMsg := Format('advanced %d element(s) (%s)', [n, AKind]);
  Result := True;
end;

function TContents.SetElementTypes(const ASlots: TIntArray; AType: Byte;
  out AMsg: string): Boolean;
var
  info: TBytes;
  ok: Boolean;
  i, off, n: Integer;
begin
  Result := False;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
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
    if (ASlots[i] <= Length(FElems)) and (FElems[ASlots[i] - 1].TitleId = -1) then
      Continue;
    if info[off] = AType then
      Continue;
    info[off] := AType;
    Inc(n);
  end;
  if n = 0 then
  begin
    AMsg := 'No element needed a type change.';
    Exit;
  end;
  if not WriteElementInfo(info, AMsg) then
    Exit;
  AMsg := Format('converted %d element(s) to %s', [n, TypeNameOf(AType)]);
  Result := True;
end;

{ 新建一个元素（Add child / Insert sibling / Duplicate 共用）。
  AParentSlot : 挂到谁下面
  AAfterSlot  : >= 0 = 挂在该兄弟之后（0 = 第一个子元素）；-1 = 挂成最后一个子元素
  ASrcSlot    : > 0 = 以该元素记录为底稿并复制它的 A-Factor / 正文（Duplicate）
  ABody       : 非空 = 为它建一个 HTML 正文组件并把正文写进文本池 }
function TContents.InsertNewElement(AParentSlot, AAfterSlot, ASrcSlot: Integer;
  AType: Byte; const ATitle, ABody: string; out ANewSlot: Integer;
  out AMsg: string): Boolean;
var
  info, conts, contsBefore, compon, rtx, mem, lst, ptr, prio: TBytes;
  tmpl, rec, titleBytes, bodyBytes, block: TBytes;
  spec: TSMNewElementSpec;
  titleId, bodyId, slot, i, tmplSlot, off, rows, compPos: Integer;
  errsOld, errsNew: Integer;
  files: TSMFileWrites;
  geos: array[0..0] of TSMComponentGeometry;
  rids: array[0..0] of LongInt;
  res: TBytes;
  err: string;
  detail: TStringList;
  ok, hadPrio, present: Boolean;
begin
  Result := False;
  ANewSlot := 0;
  AMsg := '';
  if FCollection = nil then
  begin
    AMsg := 'No collection open.';
    Exit;
  end;
  if (AParentSlot < 1) or (AParentSlot > Length(FConts)) then
  begin
    AMsg := 'Parent slot is out of range.';
    Exit;
  end;

  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\ElementInfo.dat';
    Exit;
  end;
  conts := ReadBytes(RootFile('info\contents.dat'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read info\contents.dat';
    Exit;
  end;
  compon := ReadBytes(RootFile('info\compon.dat'), ok);
  if not ok then
    compon := nil;
  rtx := ReadBytes(RootFile('registry\Text.rtx'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.rtx';
    Exit;
  end;
  mem := ReadBytes(RootFile('registry\Text.mem'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.mem';
    Exit;
  end;
  lst := ReadBytes(RootFile('registry\Text.lst'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.lst';
    Exit;
  end;
  ptr := ReadBytes(RootFile('registry\Text.ptr'), ok);
  if not ok then
  begin
    AMsg := 'Cannot read registry\Text.ptr';
    Exit;
  end;
  { 新元素也要进待复习队列：EXTEST 里 priority.sub 的条目数 == 活元素数。
    缺这个文件就跳过（有些集合的队列是原版在 Remember 时才建立的）。 }
  prio := ReadBytes(RootFile('info\priority.sub'), hadPrio);
  if not hadPrio then
    prio := nil;

  rows := Length(info) div SM_ELEMENT_SIZE;

  { 底稿：调用方给的源元素 -> 同类型活元素 -> 第一个活元素 }
  tmplSlot := ASrcSlot;
  if (tmplSlot < 1) or (tmplSlot > rows) or (tmplSlot > Length(FElems)) or
    (FElems[tmplSlot - 1].TitleId = -1) then
    tmplSlot := 0;
  if tmplSlot = 0 then
    for i := 1 to Min(rows, Length(FElems)) do
      if (FElems[i - 1].ElementType = AType) and (FElems[i - 1].TitleId <> -1) then
      begin
        tmplSlot := i;
        Break;
      end;
  if tmplSlot = 0 then
    for i := 1 to Min(rows, Length(FElems)) do
      if FElems[i - 1].TitleId <> -1 then
      begin
        tmplSlot := i;
        Break;
      end;
  if tmplSlot = 0 then
    tmplSlot := 1;
  SetLength(tmpl, SM_ELEMENT_SIZE);
  if rows >= 1 then
    Move(info[(tmplSlot - 1) * SM_ELEMENT_SIZE], tmpl[0], SM_ELEMENT_SIZE);

  slot := FindFreeSlot(info);
  if slot = 0 then
    slot := rows + 1;

  { priority.sub = int32 数组，元素 id 就是槽位号；新元素按原版习惯排到队尾。 }
  if hadPrio and ((Length(prio) mod 4) = 0) then
  begin
    present := False;
    for i := 0 to (Length(prio) div 4) - 1 do
      if (LongInt(prio[i * 4]) or (LongInt(prio[i * 4 + 1]) shl 8) or
        (LongInt(prio[i * 4 + 2]) shl 16) or
        (LongInt(LongWord(prio[i * 4 + 3]) shl 24))) = slot then
        present := True;
    if not present then
    begin
      SetLength(prio, Length(prio) + 4);
      prio[High(prio) - 3] := Byte(slot and $FF);
      prio[High(prio) - 2] := Byte((slot shr 8) and $FF);
      prio[High(prio) - 1] := 0;
      prio[High(prio)] := 0;
    end;
  end;

  titleBytes := UiToPoolBytes(ATitle);
  try
    titleId := AddTextLinked(rtx, mem, lst, ptr, titleBytes, AParentSlot);
  except
    on E: Exception do
    begin
      AMsg := 'text pool write failed: ' + E.Message;
      Exit;
    end;
  end;

  compPos := -1;
  if Trim(ABody) <> '' then
  begin
    bodyBytes := UiToPoolBytes(ABody);
    try
      bodyId := AddTextLinked(rtx, mem, lst, ptr, bodyBytes, AParentSlot);
    except
      on E: Exception do
      begin
        AMsg := 'body text write failed: ' + E.Message;
        Exit;
      end;
    end;
    geos[0] := GEO_SINGLE;
    rids[0] := bodyId;
    res := StandardReserved;
    { 组件组块必须以 $D431 magic 开头（AppendBlock 会校验）；BuildHtmlComponent
      只是 31 字节的单个组件，不是完整的块。 }
    block := BuildBlock(slot mod 256, geos, rids, res);
    compPos := AppendBlock(compon, block);
  end;

  spec.ElementType := AType;
  spec.TitleId := titleId;
  spec.ComponPos := compPos;
  spec.AF := 0;
  if ASrcSlot > 0 then
  begin
    try
      spec.AF := ReadSchedInfo(tmpl).AF;
    except
      spec.AF := 0;
    end;
  end;
  spec.Ordinal := -1;
  rec := NewElementRecord(info, tmpl, spec);
  PutElementRecord(info, slot, rec);

  contsBefore := Copy(conts, 0, Length(conts));
  try
    if AAfterSlot >= 0 then
      InsertAfterSibling(conts, AParentSlot, AAfterSlot, slot)
    else
      InsertAsLastChild(conts, AParentSlot, slot);
  except
    on E: Exception do
    begin
      AMsg := 'contents insert failed: ' + E.Message;
      Exit;
    end;
  end;
  off := (slot - 1) * SM_CONTENT_SIZE;
  if off + SM_CONTENT_SIZE <= Length(conts) then
    conts[off] := 0;

  detail := TStringList.Create;
  try
    errsOld := 0;
    if not VerifyContents(contsBefore, detail, True) then
      errsOld := CountVerifyErrors(detail);
    detail.Clear;
    errsNew := 0;
    if not VerifyContents(conts, detail, True) then
      errsNew := CountVerifyErrors(detail);
    if errsNew > errsOld then
    begin
      AMsg := 'contents self-check failed, nothing written:' + LineEnding + detail.Text;
      Exit;
    end;
  finally
    detail.Free;
  end;
  if not ChainContains(conts, AParentSlot, slot) then
  begin
    AMsg := 'new element is not chained under the parent, nothing written.';
    Exit;
  end;

  if hadPrio then
    SetLength(files, 8)
  else
    SetLength(files, 7);
  if hadPrio then
  begin
    files[7].Path := RootFile('info\priority.sub');
    files[7].Data := prio;
  end;
  files[0].Path := RootFile('info\ElementInfo.dat');
  files[0].Data := info;
  files[1].Path := RootFile('info\contents.dat');
  files[1].Data := conts;
  files[2].Path := RootFile('info\compon.dat');
  files[2].Data := compon;
  files[3].Path := RootFile('registry\Text.rtx');
  files[3].Data := rtx;
  files[4].Path := RootFile('registry\Text.mem');
  files[4].Data := mem;
  files[5].Path := RootFile('registry\Text.lst');
  files[5].Data := lst;
  files[6].Path := RootFile('registry\Text.ptr');
  files[6].Data := ptr;
  if not CommitFiles(files, err) then
  begin
    AMsg := 'write failed: ' + err;
    Exit;
  end;
  ANewSlot := slot;
  Result := True;
  AMsg := Format('new slot %d (%s) under slot %d, titleTextId=%d, componPos=%d',
    [slot, TypeNameOf(AType), AParentSlot, titleId, compPos]);
  LogTree('InsertNewElement: ' + AMsg);
end;

{ ---------------------------------------------------------------- 组操作 }
procedure TContents.RunTemplateOp(const AOp: string);
var
  slots: TIntArray;
  i, n, ok: Integer;
  wasVisible: Boolean;
  title: string;
begin
  if not RequireSelection('Template', slots) then
    Exit;
  { uElWind 的模板函数用单元级 ElWindAutoTemplate 选模板；sm19.lpr 在
    CreateForm 之后会用 --auto-template 覆盖它，所以 --contents-template
    在这里（真正调用之前）再设一次，两条入口互不干扰。 }
  if Trim(FAutoTemplate) <> '' then
    ElWindAutoTemplate := FAutoTemplate;
  { --contents-quiet 时把本窗体临时藏起来：smelwindtmpl 的错误分支只在
    AForm.Visible 时弹 MessageDlg，藏起来就会走日志而不是卡住无人值守测试。 }
  wasVisible := Visible;
  if FAutoQuiet then
    Visible := False;
  n := 0;
  try
    for i := 0 to High(slots) do
    begin
      ok := 0;
      LogTree(Format('template %s: slot %d (auto=[%s])',
        [AOp, slots[i], ElWindAutoTemplate]));
      if AOp = 'add' then
      begin
        if ElWindAddTemplate(Self, FCollection, slots[i]) then
          ok := 1;
      end
      else if AOp = 'impose' then
      begin
        if ElWindImposeTemplate(Self, FCollection, slots[i]) then
          ok := 1;
      end
      else if AOp = 'detach' then
      begin
        if ElWindDetachTemplate(Self, FCollection, slots[i]) then
          ok := 1;
      end
      else if AOp = 'apply' then
      begin
        if ElWindApplyTemplate(Self, FCollection, slots[i]) then
          ok := 1;
      end
      else if AOp = 'replace' then
      begin
        { Replace = 先摘掉旧模板，再套上新模板 }
        if ElWindDetachTemplate(Self, FCollection, slots[i]) and
          ElWindApplyTemplate(Self, FCollection, slots[i]) then
          ok := 1;
      end;
      LogTree(Format('template %s: slot %d -> %s',
        [AOp, slots[i], BoolToStr(ok <> 0, True)]));
      if ok = 1 then
        Inc(n);
  end;
  finally
    if wasVisible then
      Visible := True;
  end;
  if n > 0 then
  begin
    Refresh;
    title := AOp;
    if title = 'add' then
      title := 'Add template'
    else if title = 'impose' then
      title := 'Impose template'
    else if title = 'detach' then
      title := 'Detach template'
    else if title = 'apply' then
      title := 'Apply template'
    else
      title := 'Replace template';
    NoteOk(title, Format('%d of %d selected element(s) updated.', [n, Length(slots)]));
  end
  else
    NoteFail('Template', 'No element was changed (see contents_tree.log).');
end;

{ 对每个选中元素执行一条 smelwindlearn 动作（dismiss / done / undismiss）。 }
procedure TContents.RunLearnOnSlots(const AAction, ATitle: string);
var
  slots: TIntArray;
  i, n, nxt: Integer;
  msg: string;
begin
  if not RequireSelection(ATitle, slots) then
    Exit;
  n := 0;
  for i := 0 to High(slots) do
  begin
    if AAction = 'dismiss' then
    begin
      if LearnAction(nil, FCollection, slots[i], LRN_ACT_DISMISS, nxt) then
        Inc(n);
    end
    else if AAction = 'done' then
    begin
      if LearnAction(nil, FCollection, slots[i], LRN_ACT_DONE, nxt) then
        Inc(n);
    end
    else if AAction = 'undismiss' then
    begin
      { Undismiss = 把元素放回 pending 队列（smcommands.QueueElement 的语义） }
      if QueueElement(FCollection, slots[i], msg) then
        Inc(n);
    end;
  end;
  if n > 0 then
  begin
    Refresh;
    NoteOk(ATitle, Format('%d of %d element(s) processed.', [n, Length(slots)]));
  end
  else
    NoteFail(ATitle, 'No element was processed (see contents_tree.log).');
end;

{ 导出选中的元素。AMode = qa / text / html。 }
function TContents.ExportSlotsText(const ASlots: TIntArray;
  const APath, AMode: string): Boolean;
var
  sl: TStringList;
  i: Integer;
  title, body, flat: string;
begin
  Result := False;
  if (FCollection = nil) or (Length(ASlots) = 0) then
    Exit;
  sl := TStringList.Create;
  try
    if AMode = 'html' then
    begin
      sl.Add('<!DOCTYPE html>');
      sl.Add('<html><head><meta charset="utf-8"><title>' +
        HtmlOf(ExtractFileName(APath)) + '</title></head><body>');
    end;
    for i := 0 to High(ASlots) do
    begin
      title := TitleForSlot(ASlots[i]);
      body := '';
      try
        body := FCollection.ElementBodyBySlot(ASlots[i]);
      except
        body := '';
      end;
      if AMode = 'qa' then
      begin
        flat := StringReplace(StringReplace(body, #13#10, ' ', [rfReplaceAll]),
          #10, ' ', [rfReplaceAll]);
        sl.Add('Q: ' + title);
        sl.Add('A: ' + flat);
        sl.Add('');
      end
      else if AMode = 'html' then
      begin
        sl.Add('<hr />');
        sl.Add('<h3>' + HtmlOf(title) + '</h3>');
        sl.Add('<pre>' + HtmlOf(body) + '</pre>');
      end
      else
      begin
        sl.Add(title);
        sl.Add(StringOfChar('-', 60));
        sl.Add(body);
        sl.Add('');
      end;
    end;
    if AMode = 'html' then
      sl.Add('</body></html>');
    Result := WriteUtf8File(APath, sl.Text, AMode <> 'html');
    if Result then
      LogTree(Format('export(%s): %d element(s) -> %s', [AMode, Length(ASlots), APath]))
    else
      LogTree(Format('export(%s) FAILED -> %s', [AMode, APath]));
  finally
    sl.Free;
  end;
end;

{ --contents-menu=A,B,...：树建好之后依次点真实菜单项（与鼠标点同一条
  OnClick 链）。只用于自动化；找不到 / 灰掉的项写日志后跳过。 }
procedure TContents.RunMenuAutoOp;
var
  rest, nm: string;
  c: TComponent;
  mi: TMenuItem;

  { 菜单项 / 工具按钮的 Owner 是 TPopupMenu / TToolBar，不是窗体本身，
    FindComponent 只在窗体的直接拥有者里找会找不到。这里做一次深度搜索。 }
  function FindOwnerDeep(AOwner: TComponent; const AName: string): TComponent;
  var
    i: Integer;
    c: TComponent;
  begin
    Result := nil;
    if AOwner = nil then
      Exit;
    for i := 0 to AOwner.ComponentCount - 1 do
    begin
      c := AOwner.Components[i];
      if SameText(c.Name, AName) then
        Exit(c);
      Result := FindOwnerDeep(c, AName);
      if Result <> nil then
        Exit;
    end;
  end;

  { TMenuItem 可能挂在 TMenu.Items 里而不是窗体的 Components 里，
    所以再沿所有 TMenu 的菜单树按 Name 找一遍。 }
  function WalkMenuItems(AItems: TMenuItem; const AName: string): TMenuItem;
  var
    i: Integer;
  begin
    Result := nil;
    if AItems = nil then
      Exit;
    for i := 0 to AItems.Count - 1 do
    begin
      if SameText(AItems.Items[i].Name, AName) then
        Exit(AItems.Items[i]);
      Result := WalkMenuItems(AItems.Items[i], AName);
      if Result <> nil then
        Exit;
    end;
  end;

  function FindInMenus(AOwner: TComponent; const AName: string): TMenuItem;
  var
    i: Integer;
    c: TComponent;
  begin
    Result := nil;
    if AOwner = nil then
      Exit;
    for i := 0 to AOwner.ComponentCount - 1 do
    begin
      c := AOwner.Components[i];
      if c is TMenu then
      begin
        Result := WalkMenuItems(TMenu(c).Items, AName);
        if Result <> nil then
          Exit;
      end;
      Result := FindInMenus(c, AName);
      if Result <> nil then
        Exit;
    end;
  end;

begin
  rest := FAutoMenu;
  while Trim(rest) <> '' do
  begin
    SplitFirst(rest, nm);
    nm := Trim(nm);
    if nm = '' then
      Continue;
    c := FindOwnerDeep(Self, nm);
    if c = nil then
      c := FindInMenus(Self, nm);
    if c = nil then
    begin
      LogTree('auto-menu: item not found: ' + nm);
      Continue;
    end;
    if c is TMenuItem then
    begin
      mi := TMenuItem(c);
      if not mi.Enabled then
      begin
        LogTree('auto-menu: item disabled: ' + nm);
        Continue;
      end;
      LogTree('auto-menu: click ' + nm);
      try
        mi.Click;
        LogTree('auto-menu: done ' + nm);
      except
        on E: Exception do
          LogTree('auto-menu: EXCEPTION ' + nm + ': ' + E.ClassName + ': ' + E.Message);
      end;
    end
    else if c is TToolButton then
    begin
      if not TToolButton(c).Enabled then
      begin
        LogTree('auto-menu: button disabled: ' + nm);
        Continue;
      end;
      LogTree('auto-menu: click button ' + nm);
      try
        if Assigned(TToolButton(c).OnClick) then
          TToolButton(c).OnClick(c);
        LogTree('auto-menu: done button ' + nm);
      except
        on E: Exception do
          LogTree('auto-menu: EXCEPTION ' + nm + ': ' + E.ClassName + ': ' + E.Message);
      end;
    end
    else
      LogTree('auto-menu: not a menu item or tool button: ' + nm);
  end;
end;


procedure TContents.AcceptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AcceptClick');
end;

procedure TContents.Children1Click(Sender: TObject);
var
  slot: Integer;
  slots: TIntArray;
begin
  { Hint：Display all children of a given element in the browser }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Children1Click');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Children', 'Select an element in the tree first.')
  else
  begin
    slots := ChildrenOfSlot(slot);
    ShowBrowserSlots(slots, Format('children of %d', [slot]));
  end;
  WiredAction(Sender, 'Children1Click');
end;

procedure TContents.CollapseClick(Sender: TObject);
begin
  { 与 MICollapseClick 同语义：折叠 / 展开选中节点；没有选中时折叠全部。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CollapseClick');
    Exit;
  end;
  if (FTree = nil) or (FTree.Selected = nil) then
    CollapseAll
  else
    FTree.Selected.Expanded := not FTree.Selected.Expanded;
  WiredAction(Sender, 'CollapseClick');
end;

procedure TContents.CommitClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CommitClick');
    Exit;
  end;
  R15LearnSlots(LRN_ACT_REMEMBER, 'Remember');
  WiredAction(Sender, 'CommitClick');
end;

procedure TContents.DeleteClick(Sender: TObject);
begin
  { Delete（工具栏按钮 + 右键 MIDelete + Del 快捷键）都走这一条：
    确认后交给 smelementops —— 叶子走 DeleteElement，有子元素走 DeleteSubtree，
    删除是逻辑删除，撤销记录写进 <collection>\info\smops.undo.dat。 }
  DeleteDialog;
end;

procedure TContents.DismissClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DismissClick');
    Exit;
  end;
  R15LearnSlots(LRN_ACT_DISMISS, 'Dismiss');
  WiredAction(Sender, 'DismissClick');
end;

procedure TContents.Done1Click(Sender: TObject);
begin
  { Hint：Execute "Done" on all elements in the subset —— smelwindlearn 的
    LRN_ACT_DONE（Topic 清 +12/+16/+34、清阅读点、priority 挪到最后并追加历史）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Done1Click');
    Exit;
  end;
  RunLearnOnSlots('done', 'Done');
  WiredAction(Sender, 'Done1Click');
end;

procedure TContents.EscapeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EscapeClick');
end;

procedure TContents.ExportSourceCodeClick(Sender: TObject);
var
  slots: TIntArray;
  slot: Integer;
  path: string;
begin
  { Hint：Export the source code of the currently selected branch —— 把分支里
    每个元素的正文原文（HTML 组件里的文本，不做标签清洗）拼成一个 .html。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExportSourceCodeClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot >= 1 then
    slots := DescendantsOfSlot(slot, True)
  else
    slots := AllLiveSlots;
  path := AskSavePath('Export source code',
    'source-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.html');
  if path <> '' then
  begin
    if ExportSlotsText(slots, path, 'html') then
      NoteOk('Export source code', Format('%d element(s) -> %s',
        [Length(slots), path]))
    else
      NoteFail('Export source code', 'Cannot write ' + path);
  end;
  WiredAction(Sender, 'ExportSourceCodeClick');
end;

procedure TContents.FindClick(Sender: TObject);
var
  term: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FindClick');
    Exit;
  end;
  term := '';
  if not AskText('Find', 'Find in titles and bodies:', FLastFindTerm, term) then
  begin
    WiredAction(Sender, 'FindClick');
    Exit;
  end;
  R15FindInTree(term, False);
  WiredAction(Sender, 'FindClick');
end;

procedure TContents.Findnext1Click(Sender: TObject);
var
  term: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Findnext1Click');
    Exit;
  end;
  term := FLastFindTerm;
  if term = '' then
    if not AskText('Find next', 'Find:', '', term) then
    begin
      WiredAction(Sender, 'Findnext1Click');
      Exit;
    end;
  R15FindInTree(term, False);
  WiredAction(Sender, 'Findnext1Click');
end;

procedure TContents.FormActivate(Sender: TObject);
begin
  if FWatch <> nil then
    FWatch.Enabled := True;
  UpdateStatus('');
end;

procedure TContents.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TContents.FormCreate(Sender: TObject);
begin
  { --- 第 3 轮：筛选 / 排序 / 显示 / 批量 / 导出的默认值 ----------------
    默认状态 = 与之前完全一样：显示全部元素、树序、Type #id 标题。 }
  FFilter := cfAll;
  FSort := csTree;
  FShowTitle := True;
  FShowType := True;
  FShowID := True;
  FShowCount := False;
  FFilteredOut := 0;

  try
    EnsureTree;
    EnsureTreeMenu;
    LogTree(Format('FormCreate: components=%d tree=%s', [ComponentCount, FTree.Name]));
  except
    on E: Exception do
      LogTree('FormCreate failed: ' + E.ClassName + ': ' + E.Message);
  end;
  { sm19.lpr 里 Contents 只是被 CreateForm 出来、从不 Show。要让它自己在
    --contents 时露面，只能从本单元发起：QueueAsyncCall 在消息循环空闲时回调，
    此时 ElWind 也已经 Show 过了。 }
  if (not GSelfShowQueued) and HasCmdFlag('contents') then
  begin
    GSelfShowQueued := True;
    Application.QueueAsyncCall(@SelfShowLater, 0);
  end;
  { 自动化钩子：--contents-click=N 在窗口出来后选中槽位 N 的节点。选中动作走
    TTreeView.Selected 的真实赋值路径，LCL 会触发 OnChange -> TreeChanged，
    也就是和鼠标点击完全同一条链路（TreeChanged 里调 ElWind.ShowElement）。 }
  FClickSlot := StrToIntDef(CmdValue('contents-click', ''), 0);
  FAutoAdd := CmdValue('contents-add', '');
  FAutoRename := CmdValue('contents-rename', '');
  { 删除 / 恢复 / 移动的自动化钩子：--contents-delete=SLOT 跳过确认框直接删，
    --contents-delete-dlg=SLOT 走真实对话框（截图用），--contents-undo 恢复最近一次，
    --contents-move=SLOT,PARENT[,AFTER]。 }
  FAutoDelete := CmdValue('contents-delete', '');
  FAutoDeleteDlg := CmdValue('contents-delete-dlg', '');
  { --contents-undo 是开关式参数（无值），CmdValue 只认 --name=value，所以用 HasCmdFlag }
  if HasCmdFlag('contents-undo') then
    FAutoUndo := CmdValue('contents-undo', '1')
  else
    FAutoUndo := '';
  FAutoMove := CmdValue('contents-move', '');
  { --- 第 3 轮开关：与菜单项走同一段代码（不弹对话框），便于截图与回归 --- }
  FAutoFilter := CmdValue('contents-filter', '');
  FAutoSort := CmdValue('contents-sort', '');
  FAutoDisplay := CmdValue('contents-display', '');
  FAutoSelect := CmdValue('contents-select', '');
  FAutoBatch := CmdValue('contents-batch', '');
  FAutoExport := CmdValue('contents-export', '');
  { R10：菜单接线的自动化输入。--contents-quiet=1 时所有对话框都不弹，
    数值 / 文本 / 文件名从下面几个开关取，便于逐字节验证 handler 的落盘。 }
  FAutoQuiet := CmdValue('contents-quiet', '0') = '1';
  FAutoYes := CmdValue('contents-yes', '0') = '1';
  FAutoNumbers := CmdValue('contents-number', '');
  FAutoText := CmdValue('contents-text', '');
  FAutoFile := CmdValue('contents-file', '');
  FAutoMenu := CmdValue('contents-menu', '');
  FMenuDone := False;
  FAutoTemplate := CmdValue('contents-template', '');
  FFontSize := StrToIntDef(CmdValue('contents-font', ''), 0);
  if (FTree <> nil) and (FFontSize >= 7) then
    FTree.Font.Size := FFontSize;
  FUiReady := True;
end;

procedure TContents.LogTreeNodes;
var
  n: TTreeNode;
  cnt, parentSlot: Integer;
begin
  if FTree = nil then
    Exit;
  cnt := 0;
  n := FTree.Items.GetFirstNode;
  while (n <> nil) and (cnt < 300) do
  begin
    parentSlot := 0;
    if n.Parent <> nil then
      parentSlot := Integer(PtrUInt(n.Parent.Data));
    LogTree(Format('node level=%d slot=%d parent=%d text=[%s]',
      [n.Level, Integer(PtrUInt(n.Data)), parentSlot, n.Text]));
    n := n.GetNext;
    Inc(cnt);
  end;
  LogTree(Format('tree: %d node(s)', [FTree.Items.Count]));
end;

procedure TContents.SelfShowLater(AData: PtrInt);
begin
  try
    if not Visible then
      Show;
    BringToFront;
    UpdateStatus('');
    LogTree(Format('SelfShowLater: visible=%s root=[%s]', [BoolToStr(Visible, True), FRoot]));
    { --contents-modal：走一遍真实菜单路径 —— DispatchAction 里 'contents' 映射到
      TContents，OpenRebuiltForm 会 建实例 -> LoadFormFromIni -> PopulateForm
      -> ShowModal。这条路径上 smsettings.FillTree 会先往树里塞一棵平树，本单元
      的 OnShow 之后才把它换成真正的 contents 树。 }
    if HasCmdFlag('contents-modal') then
    begin
      LogTree('SelfShowLater: opening through OpenRebuiltForm (real menu path)');
      OpenRebuiltForm('TContents');
      LogTree('SelfShowLater: modal window closed');
    end;
  except
    on E: Exception do
      LogTree('SelfShowLater failed: ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure TContents.FormDeactivate(Sender: TObject);
begin
end;

procedure TContents.FormDestroy(Sender: TObject);
begin
  if FWatch <> nil then
    FWatch.Enabled := False;
  if ScrollTimer <> nil then
    ScrollTimer.Enabled := False;

  if FWatch <> nil then
    FWatch.Enabled := False;
  DropCollection;
  if FTree <> nil then
    FTree.OnChange := nil;
  { FHost / FTree / FStatus / FWatch 的 Owner 都是 Self，随表单一起释放 }
end;

procedure TContents.FormHide(Sender: TObject);
begin
end;

procedure TContents.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  { 这里以前是 DispatchAction(Sender, 'FormKeyDown')。Sender 是窗体本身，
    CaptionOf 返回窗体名 "Contents"，正好命中 smactions 的 'contents' 映射，
    结果是"在 Contents 窗口里随便按一个键 → OpenRebuiltForm('TContents')
    弹一个模态副本"。现在按树窗口该有的行为接：F2 改名、Delete 删除、
    F5 刷新、* 展开、Ctrl+A 全选；其它键原样交给聚焦的控件。 }
  case AKey of
    VK_F2:
      begin
        RenameDialog;
        AKey := 0;
      end;
    VK_DELETE:
      begin
        DeleteDialog;
        AKey := 0;
      end;
    VK_F5:
      begin
        Refresh;
        AKey := 0;
      end;
    VK_MULTIPLY:
      begin
        ExpandAll;
        AKey := 0;
      end;
  else
    if (ssCtrl in AShift) and (AKey = Ord('A')) then
    begin
      MenuSelectAllClick(nil);
      AKey := 0;
    end;
  end;
end;


procedure TContents.FormResize(Sender: TObject);
begin
end;

procedure TContents.FormShow(Sender: TObject);
var
  r: string;
begin
  EnsureTree;
  EnsureTreeMenu;
  { 注意顺序：DispatchAction -> OpenRebuiltForm 会先 PopulateForm（smsettings 的
    FillTree 用默认集合填一棵平树），再 ShowModal。OnShow 在 ShowModal 之后才跑，
    所以这里重建的才是真正的 contents 树，不会被 FillTree 覆盖。 }
  if FCollection = nil then
  begin
    r := ResolveRoot;
    if r <> '' then
      OpenCollection(r)
    else
      LoadTree;
  end
  else
    Refresh;
  if FWatch <> nil then
    FWatch.Enabled := True;
  UpdateStatus('');
  LogTree(Format('FormShow: root=[%s] nodes=%d', [FRoot, FTree.Items.Count]));
end;

procedure TContents.Goto1Click(Sender: TObject);
var
  s: string;
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Goto1Click');
    Exit;
  end;
  s := '';
  if not AskText('Go to element', 'Slot number or title:', '', s) then
  begin
    WiredAction(Sender, 'Goto1Click');
    Exit;
  end;
  slot := StrToIntDef(Trim(s), 0);
  if (slot >= 1) and (slot <= Length(FConts)) and SlotAlive(slot) then
    GoToSlot(slot)
  else
    R15FindInTree(s, False);
  WiredAction(Sender, 'Goto1Click');
end;

procedure TContents.InfoButtonClick(Sender: TObject);
var
  slot, i, hist: Integer;
  f: TForm;
  memo: TMemo;
  sl: TStringList;
  info: TBytes;
  ok: Boolean;
  eid, off: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InfoButtonClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
  begin
    NoteFail('Element info', 'Select an element in the tree first.');
    WiredAction(Sender, 'InfoButtonClick');
    Exit;
  end;
  sl := TStringList.Create;
  try
    sl.Add(Format('Collection : %s', [FRoot]));
    sl.Add(Format('Slot       : %d', [slot]));
    sl.Add(Format('Title      : %s', [TitleForSlot(slot)]));
    eid := -1;
    if slot <= Length(FElems) then
    begin
      sl.Add(Format('Type       : %s (%d)',
        [TypeNameOf(FElems[slot - 1].ElementType), FElems[slot - 1].ElementType]));
      sl.Add(Format('TitleId    : %d', [FElems[slot - 1].TitleId]));
      sl.Add(Format('ComponPos  : %d', [FElems[slot - 1].ComponPos]));
      eid := FElems[slot - 1].TitleId;
    end;
    info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
    off := (slot - 1) * SM_ELEMENT_SIZE;
    if ok and (off >= 0) and (off + SM_ELEMENT_SIZE <= Length(info)) then
    begin
      sl.Add(Format('Reps (+12) : %d',
        [Integer(info[off + 12]) or (Integer(info[off + 13]) shl 8)]));
      sl.Add(Format('Interval(+16): %d day(s)',
        [Integer(info[off + 16]) or (Integer(info[off + 17]) shl 8)]));
      sl.Add(Format('AF (+28)   : %.6g',
        [smnumcodec.DecodeAF(Copy(info, off + smnumcodec.SM_AF_OFFSET,
          smnumcodec.SM_NUM_SIZE))]));
      sl.Add(Format('FI (+48)   : %d%%', [info[off + 48]]));
      sl.Add(Format('History +40: %d', [Integer(info[off + 40]) or
        (Integer(info[off + 41]) shl 8) or (Integer(info[off + 42]) shl 16) or
        (Integer(info[off + 43]) shl 24)]));
    end;
    sl.Add(Format('Children   : %d', [Length(ChildrenOfSlot(slot))]));
    hist := 0;
    info := ReadBytes(RootFile('info\RepetitionHistory.dat'), ok);
    if ok then
      for i := 0 to (Length(info) div 39) - 1 do
        if (Integer(info[i * 39]) or (Integer(info[i * 39 + 1]) shl 8) or
            (Integer(info[i * 39 + 2]) shl 16) or
            (Integer(info[i * 39 + 3]) shl 24)) = slot then
          Inc(hist);
    sl.Add(Format('History rows: %d', [hist]));
    f := TForm.Create(Application);
    f.Caption := 'Element info - slot ' + IntToStr(slot);
    f.Width := 560;
    f.Height := 400;
    f.Position := poScreenCenter;
    memo := TMemo.Create(f);
    memo.Parent := f;
    memo.Align := alClient;
    memo.ReadOnly := True;
    memo.ScrollBars := ssBoth;
    memo.Lines.Assign(sl);
    f.Show;
    f.BringToFront;
    LogTree('info window: slot ' + IntToStr(slot));
  finally
    sl.Free;
  end;
  WiredAction(Sender, 'InfoButtonClick');
end;

procedure TContents.InvCountBurden1Click(Sender: TObject);
var
  slots: TIntArray;
  info: TBytes;
  ok: Boolean;
  i, off, iv, itemB, topicB, otherB: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvCountBurden1Click');
    Exit;
  end;
  if not RequireSelection('Count burden', slots) then
  begin
    WiredAction(Sender, 'InvCountBurden1Click');
    Exit;
  end;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  if not ok then
  begin
    NoteFail('Count burden', 'Cannot read info\ElementInfo.dat');
    WiredAction(Sender, 'InvCountBurden1Click');
    Exit;
  end;
  itemB := 0;
  topicB := 0;
  otherB := 0;
  for i := 0 to High(slots) do
  begin
    off := (slots[i] - 1) * SM_ELEMENT_SIZE;
    if (off < 0) or (off + SM_ELEMENT_SIZE > Length(info)) then
      Continue;
    iv := Integer(info[off + 16]) or (Integer(info[off + 17]) shl 8);
    if iv <= 0 then
      iv := 1;
    case info[off] of
      0: Inc(topicB, 1000 div iv);
      1: Inc(itemB, 1000 div iv);
    else
      Inc(otherB, 1000 div iv);
    end;
  end;
  NoteOk('Count burden', Format('%d element(s): item burden=%d, topic burden=%d, ' +
    'other=%d (units of 1/1000 day, i.e. sum of 1000/interval)',
    [Length(slots), itemB, topicB, otherB]));
  LogTree(Format('count burden: slots=%d item=%d topic=%d other=%d',
    [Length(slots), itemB, topicB, otherB]));
  WiredAction(Sender, 'InvCountBurden1Click');
end;

procedure TContents.InvDone1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvDone1Click');
    Exit;
  end;
  R15LearnSlots(LRN_ACT_DONE, 'Done');
  WiredAction(Sender, 'InvDone1Click');
end;

procedure TContents.InvElParams1Click(Sender: TObject);
var
  slots: TIntArray;
  nxt: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvElParams1Click');
    Exit;
  end;
  if not RequireSelection('Element parameters', slots) then
  begin
    WiredAction(Sender, 'InvElParams1Click');
    Exit;
  end;
  if LearnAction(Self, FCollection, slots[0], LRN_ACT_PARAMS, nxt) then
    Refresh;
  WiredAction(Sender, 'InvElParams1Click');
end;

procedure TContents.InvExecuterepetition1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvExecuterepetition1Click');
    Exit;
  end;
  R15LearnSlots(LRN_ACT_REPEAT, 'Execute repetition');
  WiredAction(Sender, 'InvExecuterepetition1Click');
end;

procedure TContents.InvPostpone1Click(Sender: TObject);
var
  affected: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvPostpone1Click');
    Exit;
  end;
  if FCollection = nil then
  begin
    NoteFail('Postpone', 'No collection open.');
    WiredAction(Sender, 'InvPostpone1Click');
    Exit;
  end;
  if AutoPostpone(FCollection, affected, msg, True) then
  begin
    Refresh;
    NoteOk('Postpone', Format('%d element(s) postponed.', [affected]));
  end
  else
    NoteFail('Postpone', msg);
  WiredAction(Sender, 'InvPostpone1Click');
end;

procedure TContents.InvPriority1Click(Sender: TObject);
var
  slots: TIntArray;
  nxt: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvPriority1Click');
    Exit;
  end;
  if not RequireSelection('Priority', slots) then
  begin
    WiredAction(Sender, 'InvPriority1Click');
    Exit;
  end;
  if LearnAction(Self, FCollection, slots[0], LRN_ACT_PRIORITY, nxt) then
    Refresh;
  WiredAction(Sender, 'InvPriority1Click');
end;

procedure TContents.InvReviewall1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvReviewall1Click');
    Exit;
  end;
  if R15Confirm('Review all', 'Force a repetition on the selected element(s) now?') then
    R15LearnSlots(LRN_ACT_REPEAT, 'Review all');
  WiredAction(Sender, 'InvReviewall1Click');
end;

procedure TContents.ItemClick(Sender: TObject);
var
  slots: TIntArray;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ItemClick');
    Exit;
  end;
  if not RequireSelection('Make items', slots) then
  begin
    WiredAction(Sender, 'ItemClick');
    Exit;
  end;
  if SetElementTypes(slots, 1, msg) then
  begin
    Refresh;
    NoteOk('Make items', Format('%d element(s) are now items.', [Length(slots)]));
  end
  else
    NoteFail('Make items', msg);
  WiredAction(Sender, 'ItemClick');
end;

procedure TContents.LearnClick(Sender: TObject);
var
  slot, first: Integer;
begin
  { Hint：Make repetitions in the current branch —— 与元素窗口的 Learn 同一条
    数据层路径（smelwindlearn.LearnSessionStart 建队列，learnbar 在 ElWind 上）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'LearnClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Learn', 'Select the branch to learn first.')
  else if ElWind = nil then
    NoteFail('Learn', 'Element window is not available.')
  else if LearnSessionStart(ElWind, FCollection, slot, False, first) and (first > 0) then
  begin
    ElWind.Show;
    ElWind.ShowElement(first);
    ElWind.BringToFront;
    NoteOk('Learn', Format('learning session started at element %d.', [first]));
  end
  else
    NoteFail('Learn', 'No element in this branch is due for repetition.');
  WiredAction(Sender, 'LearnClick');
end;

procedure TContents.Linkmember1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Linkmember1Click');
end;

procedure TContents.MIAddAllToOutstandingClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddAllToOutstandingClick');
    Exit;
  end;
  R15AddToQueue('all', 'Add all to outstanding');
  WiredAction(Sender, 'MIAddAllToOutstandingClick');
end;

procedure TContents.MIAddElementClick(Sender: TObject);
var
  slot, ns: Integer;
  title, msg: string;
begin
  { Hint：Add a new topic or item（.lfm 里 MIAddTopic / MIAddItem 走的是同一条
    AddChildElement 链；这里接的是 "Add &child" 这一项，默认类型 Topic）。
    标题写进 Text 池、记录写进 ElementInfo.dat、contents 链挂成最后一个子元素，
    四个文件一次两阶段提交。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddElementClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Add child', 'Select a parent element in the tree first.')
  else if AskText('Add child', 'Title of the new element:', 'New element', title) then
  begin
    if InsertNewElement(slot, -1, 0, 0, title, '', ns, msg) then
    begin
      Refresh;
      SelectSlotInTree(ns, True);
      GoToSlot(ns);
      NoteOk('Add child', msg);
    end
    else
      NoteFail('Add child', msg);
  end;
  WiredAction(Sender, 'MIAddElementClick');
end;

procedure TContents.MIAddItemClick(Sender: TObject);
begin
  { New > Item：在选中元素下建子卡片 }
  AddChildDialog(1);
end;

procedure TContents.MIAddTemplateClick(Sender: TObject);
begin
  { Hint：Add the contents of a template to all elements }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddTemplateClick');
    Exit;
  end;
  RunTemplateOp('add');
  WiredAction(Sender, 'MIAddTemplateClick');
end;

procedure TContents.MIAddToDrillClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddToDrillClick');
    Exit;
  end;
  R15AddToQueue('drill', 'Add to drill');
  WiredAction(Sender, 'MIAddToDrillClick');
end;

procedure TContents.MIAddToOutstandingClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddToOutstandingClick');
    Exit;
  end;
  R15AddToQueue('selected', 'Add to outstanding');
  WiredAction(Sender, 'MIAddToOutstandingClick');
end;

procedure TContents.MIAddTopicClick(Sender: TObject);
begin
  { New > Topic：在选中元素下建子主题（写 ElementInfo + contents + 文本池） }
  AddChildDialog(0);
end;

procedure TContents.MIAdvanceAllClick(Sender: TObject);
var
  slots: TIntArray;
  d, p: Double;
  msg: string;
begin
  { Hint：topics: absolute interval; items: relative interval —— 所以一次问两个
    参数：Topic 减几天、Item 乘多少百分比。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAdvanceAllClick');
    Exit;
  end;
  if RequireSelection('Advance all', slots) then
    if AskNumber('Advance all', 'Shorten topic intervals by how many days?', 1, d) then
      if AskNumber('Advance all', 'Shorten item intervals by percent [%]:', 10, p) then
        if AdvanceIntervals(slots, 'all', d, p, msg) then
          NoteOk('Advance all', msg)
        else
          NoteFail('Advance all', msg);
  WiredAction(Sender, 'MIAdvanceAllClick');
end;

procedure TContents.MIAdvanceItemsClick(Sender: TObject);
var
  slots: TIntArray;
  p: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAdvanceItemsClick');
    Exit;
  end;
  if RequireSelection('Advance items', slots) then
    if AskNumber('Advance items',
      'Shorten item intervals by percent [%]:', 10, p) then
      if AdvanceIntervals(slots, 'items', 0, p, msg) then
        NoteOk('Advance items', msg)
      else
        NoteFail('Advance items', msg);
  WiredAction(Sender, 'MIAdvanceItemsClick');
end;

procedure TContents.MIAdvanceTopicsClick(Sender: TObject);
var
  slots: TIntArray;
  d: Double;
  msg: string;
begin
  { Advance 的 Hint：Shorten absolute intervals of topics —— Topic 是「绝对」
    间隔，按天数减；Item 是「相对」间隔，按百分比乘（见 MIAdvanceItems）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAdvanceTopicsClick');
    Exit;
  end;
  if RequireSelection('Advance topics', slots) then
    if AskNumber('Advance topics',
      'Shorten topic intervals by how many days?', 1, d) then
      if AdvanceIntervals(slots, 'topics', d, 0, msg) then
        NoteOk('Advance topics', msg)
      else
        NoteFail('Advance topics', msg);
  WiredAction(Sender, 'MIAdvanceTopicsClick');
end;

procedure TContents.MIApplyTemplateClick(Sender: TObject);
var
  slots: TIntArray;
  tpls: TSMTemplates;
  i, n: Integer;
  hintText, s, defName: string;
begin
  { ProcessMenu > Template > Apply template（Hint：Apply template to all
    selected elements）。选中一个或多个元素后，把模板注册表里的模板应用到
    它们身上（smtemplate.ApplyTemplate：只写元素 +61 与 Template.mem/.lst）。 }
  if FCollection = nil then
  begin
    MessageDlg('Apply template', 'No collection open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  slots := SelectedSlots;
  if Length(slots) = 0 then
  begin
    MessageDlg('Apply template', 'Select one or more elements in the tree first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  tpls := ReadTemplates(FCollection);
  hintText := '';
  for i := 0 to High(tpls) do
    hintText := hintText + '  ' + IntToStr(tpls[i].Member) + ' = ' +
      PoolToUi(tpls[i].Name) + LineEnding;
  if hintText = '' then
    hintText := '  (this collection has no templates)' + LineEnding;
  defName := '';
  if Length(tpls) > 0 then
    defName := PoolToUi(tpls[0].Name);
  s := defName;
  if not InputQuery('Apply template',
    Format('Apply a template to %d selected element(s).' + LineEnding + LineEnding +
    'Templates:' + LineEnding + '%s' + LineEnding +
    'Template name or member number:', [Length(slots), hintText]), s) then
    Exit;
  if Trim(s) = '' then
    Exit;
  n := DoBatchTemplate(slots, s);
  MessageDlg('Apply template',
    Format('%d of %d element(s) now use template [%s].', [n, Length(slots), s]),
    mtInformation, [mbOK], 0);
end;


procedure TContents.MIArrangeFoldersClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIArrangeFoldersClick');
    Exit;
  end;
  if R15Folders(SelectedSlot, False, msg) then
    NoteOk('Arrange in folders', msg)
  else
    NoteFail('Arrange in folders', msg);
  WiredAction(Sender, 'MIArrangeFoldersClick');
end;

procedure TContents.MIAutoScrollClick(Sender: TObject);
begin
  { Tools > Auto-scroll：鼠标靠近树的上/下边缘时自动滚动（ScrollTimer 实现）。 }
  FAutoScrollOn := not FAutoScrollOn;
  FScrollDir := 0;
  if ScrollTimer <> nil then
  begin
    ScrollTimer.Interval := 60;
    ScrollTimer.Enabled := FAutoScrollOn;
  end;
  if MIAutoScroll <> nil then
    MIAutoScroll.Checked := FAutoScrollOn;
  if FAutoScrollOn then
    UpdateStatus('auto-scroll: on (move the mouse to the tree edges)')
  else
    UpdateStatus('auto-scroll: off');
  LogTree('MIAutoScrollClick: ' + BoolToStr(FAutoScrollOn, True));
end;


procedure TContents.MIBlendOrdinalsClick(Sender: TObject);
var
  slots: TIntArray;
  f: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBlendOrdinalsClick');
    Exit;
  end;
  if RequireSelection('Blend ordinals', slots) then
  begin
    if AskNumber('Blend ordinals',
      'Blend factor (0 = keep the old ordinal, 1 = take the new one):', 0.5, f) then
      if BlendOrdinals(FCollection, slots, f, msg) then
        NoteOk('Blend ordinals', msg)
      else
        NoteFail('Blend ordinals', msg);
  end;
  WiredAction(Sender, 'MIBlendOrdinalsClick');
end;

procedure TContents.MIBrowseSelectionClick(Sender: TObject);
var
  slots: TIntArray;
begin
  { Hint：Browse all selected elements (without descendants) }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseSelectionClick');
    Exit;
  end;
  if RequireSelection('Browse selection', slots) then
    ShowBrowserSlots(slots, 'selection');
  WiredAction(Sender, 'MIBrowseSelectionClick');
end;

procedure TContents.MICloseClick(Sender: TObject);
begin
  { Close（右键菜单最后一项 / Ctrl+F4）：Contents 是主窗口的辅助窗口，
    原版只是把它藏起来，不销毁（Element 窗口还要继续用）。 }
  if FWatch <> nil then
    FWatch.Enabled := False;
  if ScrollTimer <> nil then
    ScrollTimer.Enabled := False;
  Hide;
  LogTree('MICloseClick: contents window hidden');
end;


procedure TContents.MICollapseClick(Sender: TObject);
begin
  { 原版只有一个 &Collapse（没有 Expand all）。这里做成"折叠/展开选中分支"，
    全展开 / 全折叠在运行时补出来的 Tree 子菜单里。 }
  if (FTree = nil) or (FTree.Selected = nil) then
  begin
    CollapseAll;
    Exit;
  end;
  FTree.Selected.Expanded := not FTree.Selected.Expanded;
end;

procedure TContents.MIConvertToConceptClick(Sender: TObject);
var
  slots: TIntArray;
  slot: Integer;
  msg: string;
begin
  { Hint：Create a new concept group with the root in the currently selected
    branch —— 元素类型 +0 改成 4 (Concept)。概念组本身的语义（ConceptId 等）
    未实测，这里只做菜单名要求的类型转换，报告里注明边界。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIConvertToConceptClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Create concept', 'Select an element in the tree first.')
  else
  begin
    SetLength(slots, 1);
    slots[0] := slot;
    if SetElementTypes(slots, 4, msg) then
    begin
      Refresh;
      SelectSlotInTree(slot, False);
      NoteOk('Create concept', msg);
    end
    else
      NoteFail('Create concept', msg);
  end;
  WiredAction(Sender, 'MIConvertToConceptClick');
end;

procedure TContents.MICopyClick(Sender: TObject);
var
  slots: TIntArray;
  i: Integer;
  s, body: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICopyClick');
    Exit;
  end;
  if not RequireSelection('Copy element', slots) then
  begin
    WiredAction(Sender, 'MICopyClick');
    Exit;
  end;
  s := '';
  for i := 0 to High(slots) do
  begin
    body := '';
    try
      body := FCollection.ElementBodyBySlot(slots[i]);
    except
      body := '';
    end;
    s := s + TitleForSlot(slots[i]) + LineEnding + body;
    if i < High(slots) then
      s := s + LineEnding + '-----' + LineEnding;
  end;
  Clipboard.AsText := s;
  NoteOk('Copy element', Format('%d element(s) copied to the clipboard.',
    [Length(slots)]));
  WiredAction(Sender, 'MICopyClick');
end;

procedure TContents.MIDecreaseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDecreaseClick');
end;

procedure TContents.MIDefaultForgettingIndexClick(Sender: TObject);
var
  slots: TIntArray;
  i, n: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDefaultForgettingIndexClick');
    Exit;
  end;
  if not RequireSelection('Default forgetting index', slots) then
  begin
    WiredAction(Sender, 'MIDefaultForgettingIndexClick');
    Exit;
  end;
  n := 0;
  for i := 0 to High(slots) do
    if LearnSetForgettingIndex(FCollection, slots[i], 10, msg) then
      Inc(n);
  Refresh;
  if n > 0 then
    NoteOk('Default forgetting index', Format('%d element(s) -> FI 10%%.', [n]))
  else
    NoteFail('Default forgetting index', msg);
  WiredAction(Sender, 'MIDefaultForgettingIndexClick');
end;

procedure TContents.MIDeleteReferenceClick(Sender: TObject);
var
  slots: TIntArray;
  i, n: Integer;
begin
  { Hint：Delete references in the subset —— 走 smrefs.RefDeleteReference
    （+44 -> 0、Reference.mem 墓碑化、.rtx 填 0x02、.ptr 摘链、Text.mem 引用数 -1）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteReferenceClick');
    Exit;
  end;
  if RequireSelection('Delete reference', slots) then
  begin
    n := 0;
    for i := 0 to High(slots) do
      if RefDeleteReference(Self, FCollection, slots[i], 'MIDeleteReferenceClick') then
        Inc(n);
    if n > 0 then
    begin
      Refresh;
      NoteOk('Delete reference', Format('references removed from %d of %d element(s).',
        [n, Length(slots)]));
    end
    else
      NoteFail('Delete reference', 'No reference was deleted (see sm19refs.log).');
  end;
  WiredAction(Sender, 'MIDeleteReferenceClick');
end;

procedure TContents.MIDetachTemplateClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDetachTemplateClick');
    Exit;
  end;
  RunTemplateOp('detach');
  WiredAction(Sender, 'MIDetachTemplateClick');
end;

procedure TContents.MIDiluteClick(Sender: TObject);
var
  slots: TIntArray;
  v: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDiluteClick');
    Exit;
  end;
  if not RequireSelection('Dilute', slots) then
  begin
    WiredAction(Sender, 'MIDiluteClick');
    Exit;
  end;
  if not AskNumber('Dilute', 'Shorten item intervals by [%]:', 50, v) then
  begin
    WiredAction(Sender, 'MIDiluteClick');
    Exit;
  end;
  if AdvanceIntervals(slots, 'all', 0, v, msg) then
  begin
    Refresh;
    NoteOk('Dilute', msg);
  end
  else
    NoteFail('Dilute', msg);
  WiredAction(Sender, 'MIDiluteClick');
end;

procedure TContents.MIDismissElementClick(Sender: TObject);
begin
  { Hint：Dismiss the currently selected element —— 走 smelwindlearn 的
    LRN_ACT_DISMISS（与元素窗口的 Dismiss 同一条数据层路径）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDismissElementClick');
    Exit;
  end;
  RunLearnOnSlots('dismiss', 'Dismiss');
  WiredAction(Sender, 'MIDismissElementClick');
end;

procedure TContents.MIDuplicateClick(Sender: TObject);
var
  slot, parSlot, after, ns: Integer;
  title, body, msg: string;
begin
  { Hint：Duplicate the selected element —— 以源记录为底稿新建一条（保留类型 /
    A-Factor / 其它未解字段），标题和正文都复制一份，挂成它的下一个兄弟。
    正文走 smcomponwr.BuildHtmlComponent + Text 池，组件组只复制第一个 HTML
    正文（图片等其它组件不复制，报告里注明）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDuplicateClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Duplicate', 'Select an element in the tree first.')
  else
  begin
    title := TitleForSlot(slot);
    body := '';
    try
      body := FCollection.ElementBodyBySlot(slot);
    except
      body := '';
    end;
    parSlot := FConts[slot - 1].Parent;
    after := slot;
    if parSlot < 1 then
    begin
      { 根元素不能再有兄弟：复制成根的最后一個子元素 }
      parSlot := slot;
      after := -1;
    end;
    if InsertNewElement(parSlot, after, slot, FElems[slot - 1].ElementType,
      title, body, ns, msg) then
    begin
      Refresh;
      SelectSlotInTree(ns, True);
      GoToSlot(ns);
      NoteOk('Duplicate', msg);
    end
    else
      NoteFail('Duplicate', msg);
  end;
  WiredAction(Sender, 'MIDuplicateClick');
end;

procedure TContents.MIExportAllTextsClick(Sender: TObject);
var
  slots: TIntArray;
  slot: Integer;
  path: string;
begin
  { Hint：Export all texts as a single unformatted text file —— 分支（选中元素 +
    子孙）的标题 + 正文，纯文本。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportAllTextsClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot >= 1 then
    slots := DescendantsOfSlot(slot, True)
  else
    slots := AllLiveSlots;
  path := AskSavePath('Export all texts',
    'texts-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.txt');
  if path <> '' then
  begin
    if ExportSlotsText(slots, path, 'text') then
      NoteOk('Export all texts', Format('%d element(s) -> %s',
        [Length(slots), path]))
    else
      NoteFail('Export all texts', 'Cannot write ' + path);
  end;
  WiredAction(Sender, 'MIExportAllTextsClick');
end;

procedure TContents.MIExportDocument1Click(Sender: TObject);
var
  p: string;
begin
  { 右键 Export > Document（Hint：Export the branch as a single document）。
    导成纯文本大纲：每行 "slot  level  缩进 节点文字"。 }
  p := ReportsPath('contents_tree.txt');
  if ExportTreeText(p) then
  begin
    UpdateStatus('exported text: ' + p);
    MessageDlg('Export document', 'Tree written to' + LineEnding + p,
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Export document', 'Nothing exported (open a collection first).',
      mtError, [mbOK], 0);
end;


procedure TContents.MIExportDocumentClick(Sender: TObject);
var
  slots: TIntArray;
  path: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportDocumentClick');
    Exit;
  end;
  if SelectedSlot >= 1 then
    slots := DescendantsOfSlot(SelectedSlot, True)
  else
    slots := AllLiveSlots;
  path := AskSavePath('Export document',
    'document-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.html');
  if path = '' then
  begin
    WiredAction(Sender, 'MIExportDocumentClick');
    Exit;
  end;
  if ExportSlotsText(slots, path, 'html') then
    NoteOk('Export document', Format('%d element(s) -> %s',
      [Length(slots), path]))
  else
    NoteFail('Export document', 'Cannot write ' + path);
  WiredAction(Sender, 'MIExportDocumentClick');
end;

procedure TContents.MIExportHTMLClick(Sender: TObject);
var
  p: string;
begin
  { 右键 Export > HTML（Hint：Export the branch as a set of HTML pages）。
    这里把当前树视图（= 选中分支所在的可见内容）导成单页 HTML，写到
    <collection>\reports\contents_tree.html，UTF-8 + meta charset。 }
  p := ReportsPath('contents_tree.html');
  if ExportTreeHtml(p) then
  begin
    UpdateStatus('exported HTML: ' + p);
    MessageDlg('Export HTML', 'Tree written to' + LineEnding + p, mtInformation,
      [mbOK], 0);
  end
  else
    MessageDlg('Export HTML', 'Nothing exported (open a collection first).',
      mtError, [mbOK], 0);
end;


procedure TContents.MIExportLearningClick(Sender: TObject);
var
  path, msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportLearningClick');
    Exit;
  end;
  path := AskSavePath('Export learning data',
    'learning-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.csv');
  if path = '' then
  begin
    WiredAction(Sender, 'MIExportLearningClick');
    Exit;
  end;
  if R15ExportLearning(path, msg) then
    NoteOk('Export learning data', msg)
  else
    NoteFail('Export learning data', msg);
  WiredAction(Sender, 'MIExportLearningClick');
end;

procedure TContents.MIExportQAClick(Sender: TObject);
var
  slots: TIntArray;
  path: string;
begin
  { Hint：Export a text file with questions and answers —— 每元素两段
    Q: 标题 / A: 正文。没有选中时导出整个集合。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportQAClick');
    Exit;
  end;
  slots := SelectedSlots;
  if Length(slots) = 0 then
    slots := AllLiveSlots;
  path := AskSavePath('Export Q&A',
    'qa-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.txt');
  if path <> '' then
  begin
    if ExportSlotsText(slots, path, 'qa') then
      NoteOk('Export Q&A', Format('%d element(s) -> %s', [Length(slots), path]))
    else
      NoteFail('Export Q&A', 'Cannot write ' + path);
  end;
  WiredAction(Sender, 'MIExportQAClick');
end;

procedure TContents.MIExportXMLClick(Sender: TObject);
var
  path, msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportXMLClick');
    Exit;
  end;
  path := AskSavePath('Export XML',
    'collection-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.xml');
  if path = '' then
  begin
    WiredAction(Sender, 'MIExportXMLClick');
    Exit;
  end;
  if R15ExportXML(path, msg) then
    NoteOk('Export XML', msg)
  else
    NoteFail('Export XML', msg);
  WiredAction(Sender, 'MIExportXMLClick');
end;

procedure TContents.MIFirstChildClick(Sender: TObject);
var
  slot, child: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFirstChildClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('First child', 'Select an element in the tree first.')
  else
  begin
    child := FConts[slot - 1].FirstChild;
    if child < 1 then
      NoteFail('First child', 'The selected element has no children.')
    else
      GoToSlot(child);
  end;
  WiredAction(Sender, 'MIFirstChildClick');
end;

procedure TContents.MIFolderClick(Sender: TObject);
var
  parentSlot, folder: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFolderClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    NoteFail('New folder', 'No collection open.');
    WiredAction(Sender, 'MIFolderClick');
    Exit;
  end;
  parentSlot := SelectedSlot;
  if parentSlot < 1 then
    parentSlot := R15RootSlot;
  if not InsertNewElement(parentSlot, 0, parentSlot, 4, 'New folder', '', folder, msg) then
  begin
    NoteFail('New folder', msg);
    WiredAction(Sender, 'MIFolderClick');
    Exit;
  end;
  Refresh;
  SelectSlotInTree(folder, True);
  NoteOk('New folder', Format('Concept folder created as slot %d under %d.',
    [folder, parentSlot]));
  WiredAction(Sender, 'MIFolderClick');
end;

procedure TContents.MIFontClick(Sender: TObject);
begin
  { Tools > Font / Display > Font...：用 .lfm 里现成的 FontDialog1 改树字体。 }
  if FTree = nil then
    Exit;
  FontDialog1.Font.Assign(FTree.Font);
  if FontDialog1.Execute then
  begin
    FTree.Font.Assign(FontDialog1.Font);
    FFontSize := FTree.Font.Size;
    UpdateStatus(Format('font: %s %dpt', [FTree.Font.Name, FTree.Font.Size]));
    LogTree(Format('MIFontClick: %s %dpt', [FTree.Font.Name, FTree.Font.Size]));
  end;
end;


procedure TContents.MIForceClick(Sender: TObject);
var
  slots: TIntArray;
  i, n: Integer;
  info: TSMSchedInfo;
  msg: string;
begin
  { Hint：Execute mid-interval repetitions on all elements —— 对每个选中元素
    调 smelwindlearn.LearnForceRepetition：把元素当成今天又复习了一次重新排
    （写 +16 / +28..+39），与元素窗口的 ForceRepetition 同一实现。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIForceClick');
    Exit;
  end;
  if RequireSelection('Review all', slots) then
  begin
    n := 0;
    for i := 0 to High(slots) do
      if LearnForceRepetition(ElWind, FCollection, slots[i], info, msg) then
        Inc(n);
    if n > 0 then
    begin
      Refresh;
      NoteOk('Review all',
        Format('%d of %d element(s) had a mid-interval repetition.',
          [n, Length(slots)]));
    end
    else
      NoteFail('Review all', 'No element was reviewed: ' + msg);
  end;
  WiredAction(Sender, 'MIForceClick');
end;

procedure TContents.MIGotoParentClick(Sender: TObject);
var
  slot, par: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIGotoParentClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Parent', 'Select an element in the tree first.')
  else
  begin
    par := FConts[slot - 1].Parent;
    if par < 1 then
      NoteFail('Parent', 'The selected element is already the root.')
    else
      GoToSlot(par);
  end;
  WiredAction(Sender, 'MIGotoParentClick');
end;

procedure TContents.MIImposeTemplateClick(Sender: TObject);
begin
  { Hint：Impose and detach template from all selected elements }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImposeTemplateClick');
    Exit;
  end;
  RunTemplateOp('impose');
  WiredAction(Sender, 'MIImposeTemplateClick');
end;

procedure TContents.MIIncreasePriorityClick(Sender: TObject);
var
  slots: TIntArray;
  v: Double;
  msg: string;
begin
  { 原版 Increase 与 Spread 共用「Modify priorities」对话框（TSpreadPrioritiesDlg
    的 RadioGroup 里就是 Increase / Decrease / Spread）。这里直接调它的核心
    smpriority.ChangePriorities，并显式问一个百分比 —— 原版对话框里那个
    Change 的默认值没有实测，不臆造。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIIncreasePriorityClick');
    Exit;
  end;
  if RequireSelection('Increase priority', slots) then
    if AskNumber('Increase priority',
      'Increase priority by [%] (the queue percentage is multiplied by 1 - pct/100):',
      10, v) then
      if ChangePriorities(FCollection, slots, spoIncrease,
        Max(0.01, 1.0 - v / 100.0), 0.0, 100.0, True, msg) then
        NoteOk('Increase priority', msg)
      else
        NoteFail('Increase priority', msg);
  WiredAction(Sender, 'MIIncreasePriorityClick');
end;

procedure TContents.MIInsertElementClick(Sender: TObject);
var
  slot, parSlot, after, ns: Integer;
  title, msg: string;
begin
  { Hint：Insert a new element in the selected place —— 在选中元素的位置（它前面）
    插一个新兄弟；选中的是根时改成插成根的第一个子元素（不能有第二个根）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIInsertElementClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Insert sibling', 'Select an element in the tree first.')
  else if AskText('Insert sibling', 'Title of the new element:', 'New element', title) then
  begin
    parSlot := FConts[slot - 1].Parent;
    after := FConts[slot - 1].PrevSibling;
    if parSlot < 1 then
    begin
      parSlot := slot;
      after := 0;
    end;
    if InsertNewElement(parSlot, after, 0, FElems[slot - 1].ElementType,
      title, '', ns, msg) then
    begin
      Refresh;
      SelectSlotInTree(ns, True);
      GoToSlot(ns);
      NoteOk('Insert sibling', msg);
    end
    else
      NoteFail('Insert sibling', msg);
  end;
  WiredAction(Sender, 'MIInsertElementClick');
end;

procedure TContents.MIInsertPicturesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertPicturesClick');
end;

procedure TContents.MILastChildClick(Sender: TObject);
var
  slot, child: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILastChildClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Last child', 'Select an element in the tree first.')
  else
  begin
    child := FConts[slot - 1].LastChild;
    if child < 1 then
      NoteFail('Last child', 'The selected element has no children.')
    else
      GoToSlot(child);
  end;
  WiredAction(Sender, 'MILastChildClick');
end;

procedure TContents.MILearn2Click(Sender: TObject);
var
  slot, first: Integer;
begin
  { Hint：Repeat and review outstanding elements }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MILearn2Click');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Learn', 'Select the branch to learn first.')
  else if ElWind = nil then
    NoteFail('Learn', 'Element window is not available.')
  else if LearnSessionStart(ElWind, FCollection, slot, False, first) and (first > 0) then
  begin
    ElWind.Show;
    ElWind.ShowElement(first);
    ElWind.BringToFront;
    NoteOk('Learn', Format('learning session started at element %d.', [first]));
  end
  else
    NoteFail('Learn', 'No element in this branch is due for repetition.');
  WiredAction(Sender, 'MILearn2Click');
end;

procedure TContents.MIMakeConceptsClick(Sender: TObject);
var
  slots: TIntArray;
  msg: string;
begin
  { Hint：Convert elements into concepts —— 批量把 +0 改成 4。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIMakeConceptsClick');
    Exit;
  end;
  if RequireSelection('Make concepts', slots) then
    if SetElementTypes(slots, 4, msg) then
    begin
      Refresh;
      SelectSlots(slots);
      NoteOk('Make concepts', msg);
    end
    else
      NoteFail('Make concepts', msg);
  WiredAction(Sender, 'MIMakeConceptsClick');
end;

procedure TContents.MIMakeHookClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMakeHookClick');
end;

procedure TContents.MIMakeRootClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMakeRootClick');
end;

procedure TContents.MIMergeReferencesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMergeReferencesClick');
end;

procedure TContents.MIModifyAFactorClick(Sender: TObject);
var
  slots: TIntArray;
  info: TBytes;
  ok: Boolean;
  cur, v: Double;
  off: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIModifyAFactorClick');
    Exit;
  end;
  if not RequireSelection('Modify A-Factor', slots) then
  begin
    WiredAction(Sender, 'MIModifyAFactorClick');
    Exit;
  end;
  cur := 1.2;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  off := (slots[0] - 1) * SM_ELEMENT_SIZE;
  if ok and (off >= 0) and (off + SM_ELEMENT_SIZE <= Length(info)) then
    cur := smnumcodec.DecodeAF(Copy(info, off + smnumcodec.SM_AF_OFFSET,
      smnumcodec.SM_NUM_SIZE));
  if not AskNumber('Modify A-Factor', 'Add to the current A-Factor (negative = decrease):',
    0, v) then
  begin
    WiredAction(Sender, 'MIModifyAFactorClick');
    Exit;
  end;
  if R15WriteAFactor(slots, cur + v, msg) then
  begin
    Refresh;
    NoteOk('Modify A-Factor', Format('%.6g -> %.6g: %s', [cur, cur + v, msg]));
  end
  else
    NoteFail('Modify A-Factor', msg);
  WiredAction(Sender, 'MIModifyAFactorClick');
end;

procedure TContents.MIModifyOrdinalClick(Sender: TObject);
var
  slots: TIntArray;
  vals: TDoubleArray;
  def, v: Double;
  msg: string;
begin
  { .lfm 里这一项 Visible = False（19.01），handler 仍然在；语义按菜单标题
    "Modify ordinal" = 给选中元素指定一个 ordinal，与 Set ordinal 同实现。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIModifyOrdinalClick');
    Exit;
  end;
  if RequireSelection('Modify ordinal', slots) then
  begin
    def := 0.0;
    if ReadOrdinals(FCollection, slots, vals) and (Length(vals) > 0) then
      def := vals[0];
    if AskNumber('Modify ordinal',
      Format('Ordinal for %d selected element(s):', [Length(slots)]), def, v) then
    begin
      if SetOrdinal(FCollection, slots, v, msg) then
        NoteOk('Modify ordinal', msg)
      else
        NoteFail('Modify ordinal', msg);
    end;
  end;
  WiredAction(Sender, 'MIModifyOrdinalClick');
end;

procedure TContents.MIMoveElementClick(Sender: TObject);
begin
  { Move（右键 &Move，Ctrl+Shift+... 快捷键）：接 smelementops.MoveElement，
    换父元素（拒绝移进自己的子树）。原来的 DispatchAction 只会弹「尚未实现」。 }
  MoveDialog;
end;

procedure TContents.MIMoveToBranchClick(Sender: TObject);
var
  slots: TIntArray;
  v: Double;
  tgt, i, def, moved, n: Integer;
  msg: string;
begin
  { Hint：Move browser elements to a selected branch —— 问一个目标父槽位，
    对每个选中元素走 smelementops.MoveElement（拒绝移进自己的子树）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIMoveToBranchClick');
    Exit;
  end;
  if RequireSelection('Move to branch', slots) then
  begin
    def := FConts[slots[0] - 1].Parent;
    if def < 1 then
      def := slots[0];
    if AskNumber('Move to branch',
      'Target parent slot (the branch to move into):', def, v) then
    begin
      tgt := Round(v);
      if (tgt < 1) or (tgt > Length(FConts)) or
        ((tgt <= Length(FElems)) and (FElems[tgt - 1].TitleId = -1)) then
        NoteFail('Move to branch', 'Target slot is not a live element.')
      else
      begin
        moved := 0;
        n := 0;
        for i := 0 to High(slots) do
        begin
          if slots[i] = tgt then
            Continue;
          Inc(n);
          if MoveSlotTo(slots[i], tgt, 0, True) then
            Inc(moved);
        end;
        if moved > 0 then
          NoteOk('Move to branch',
            Format('%d of %d element(s) moved under slot %d.', [moved, n, tgt]))
        else
          NoteFail('Move to branch', 'No element could be moved (cycle?).');
      end;
    end;
  end;
  WiredAction(Sender, 'MIMoveToBranchClick');
end;

procedure TContents.MIMoveToCategoryClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIMoveToCategoryClick');
    Exit;
  end;
  R15MoveToCategory;
  WiredAction(Sender, 'MIMoveToCategoryClick');
end;

procedure TContents.MINameNodeClick(Sender: TObject);
var
  slot, ns: Integer;
  title, msg: string;
begin
  { Hint：Name import node using imported element titles —— 对树里选中的节点
    改名（写一条新标题文本，把记录 +2 指过去；文本池四文件一次提交）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINameNodeClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Name node', 'Select a node in the tree first.')
  else if AskText('Name node',
    Format('New title for slot %d:', [slot]), TitleForSlot(slot), title) then
  begin
    if RenameElement(slot, title, msg) then
    begin
      Refresh;
      SelectSlotInTree(slot, False);
      NoteOk('Name node', msg);
    end
    else
      NoteFail('Name node', msg);
  end;
  WiredAction(Sender, 'MINameNodeClick');
end;

procedure TContents.MIPasteClick(Sender: TObject);
var
  clipText, title, body, msg: string;
  p, parentSlot, newSlot, typ: Integer;
  src: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPasteClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    NoteFail('Paste element', 'No collection open.');
    WiredAction(Sender, 'MIPasteClick');
    Exit;
  end;
  clipText := Clipboard.AsText;
  if Trim(clipText) = '' then
  begin
    NoteFail('Paste element', 'The clipboard is empty.');
    WiredAction(Sender, 'MIPasteClick');
    Exit;
  end;
  p := Pos(LineEnding, clipText);
  if p > 0 then
  begin
    title := Trim(Copy(clipText, 1, p - 1));
    body := Copy(clipText, p + Length(LineEnding), MaxInt);
  end
  else
  begin
    title := Trim(clipText);
    body := '';
  end;
  { 去掉我们自己的多元素分隔符 }
  p := Pos(LineEnding + '-----', body);
  if p > 0 then
    body := Copy(body, 1, p - 1);
  if title = '' then
    title := 'Pasted element';
  parentSlot := SelectedSlot;
  if parentSlot < 1 then
    parentSlot := R15RootSlot;
  if parentSlot < 1 then
  begin
    NoteFail('Paste element', 'No parent element.');
    WiredAction(Sender, 'MIPasteClick');
    Exit;
  end;
  typ := 1;
  src := parentSlot;
  if not InsertNewElement(parentSlot, 0, src, Byte(typ), title, body, newSlot, msg) then
  begin
    NoteFail('Paste element', msg);
    WiredAction(Sender, 'MIPasteClick');
    Exit;
  end;
  Refresh;
  SelectSlotInTree(newSlot, True);
  if ElWind <> nil then
    ElWind.ShowElement(newSlot);
  NoteOk('Paste element', Format('Pasted "%s" as slot %d.', [title, newSlot]));
  WiredAction(Sender, 'MIPasteClick');
end;

procedure TContents.MIPostponeClick(Sender: TObject);
var
  affected: Integer;
  msg: string;
begin
  { Hint：Postpone the repetition of outstanding elements —— smpriority.AutoPostpone
    的 AForce=True 就是菜单里的手动 Postpone（忽略「今天已跑过」判据）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPostponeClick');
    Exit;
  end;
  if FCollection = nil then
    NoteFail('Postpone', 'No collection open.')
  else if ConfirmOp('Postpone',
    'Postpone the repetition of outstanding elements now?') then
  begin
    if AutoPostpone(FCollection, affected, msg, True) then
    begin
      Refresh;
      NoteOk('Postpone', Format('%d element(s) postponed.' + LineEnding + '%s',
        [affected, msg]));
    end
    else
      NoteFail('Postpone', msg);
  end;
  WiredAction(Sender, 'MIPostponeClick');
end;

procedure TContents.MIProcessBranchClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIProcessBranchClick');
    Exit;
  end;
  ProcessMenu.PopUp(Mouse.CursorPos.X, Mouse.CursorPos.Y);
  LogTree('process branch popup opened');
  WiredAction(Sender, 'MIProcessBranchClick');
end;

procedure TContents.MIRegroupInFoldersClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRegroupInFoldersClick');
    Exit;
  end;
  if not R15Confirm('Regroup in folders',
    'Flatten the existing concept folders under the selected branch and regroup ' +
    'all direct children by their first letter?') then
  begin
    WiredAction(Sender, 'MIRegroupInFoldersClick');
    Exit;
  end;
  if R15Folders(SelectedSlot, True, msg) then
    NoteOk('Regroup in folders', msg)
  else
    NoteFail('Regroup in folders', msg);
  WiredAction(Sender, 'MIRegroupInFoldersClick');
end;

procedure TContents.MIRenameClick(Sender: TObject);
begin
  { Rename：写一条新标题文本，把元素记录的 titleTextId 指过去 }
  RenameDialog;
end;

procedure TContents.MIReplaceTemplateClick(Sender: TObject);
begin
  { Replace = 先 Detach 旧模板，再 Apply 新模板（smelwindtmpl 没有单独的
    replace 入口，两步都是它已经验证过的函数）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIReplaceTemplateClick');
    Exit;
  end;
  RunTemplateOp('replace');
  WiredAction(Sender, 'MIReplaceTemplateClick');
end;

procedure TContents.MIRescheduleClick(Sender: TObject);
var
  slots: TIntArray;
  days, i, n: Integer;
  msg: string;
begin
  { Hint：Reschedule all elements in a given period (subset Mercy) —— 对每个
    选中元素调 smcommands.Reschedule，只把 interval（+16 u16）改成给定天数，
    不动 AF / 历史。没有选中时用整个集合。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRescheduleClick');
    Exit;
  end;
  slots := SelectedSlots;
  if Length(slots) = 0 then
    slots := AllLiveSlots;
  if not FAutoQuiet then
  begin
    if not AskIntervalDays(Self, 'Reschedule',
      1, SM_CMD_RESCHED_MAX, 1, days) then
    begin
      WiredAction(Sender, 'MIRescheduleClick');
      Exit;
    end;
  end
  else
    days := 1;
  n := 0;
  for i := 0 to High(slots) do
    if Reschedule(FCollection, slots[i], days, msg) then
      Inc(n);
  if n > 0 then
  begin
    Refresh;
    NoteOk('Reschedule', Format('%d of %d element(s) -> %d day(s).',
      [n, Length(slots), days]));
  end
  else
    NoteFail('Reschedule', 'No element was rescheduled: ' + msg);
  WiredAction(Sender, 'MIRescheduleClick');
end;

procedure TContents.MIResetHistoryClick(Sender: TObject);
var
  slots: TIntArray;
  i, n, nxt: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResetHistoryClick');
    Exit;
  end;
  if not RequireSelection('Reset history', slots) then
  begin
    WiredAction(Sender, 'MIResetHistoryClick');
    Exit;
  end;
  if not R15Confirm('Reset history',
    Format('Delete the RepetitionHistory records of %d selected element(s)?',
    [Length(slots)])) then
  begin
    WiredAction(Sender, 'MIResetHistoryClick');
    Exit;
  end;
  n := 0;
  for i := 0 to High(slots) do
  begin
    nxt := 0;
    if LearnAction(nil, FCollection, slots[i], LRN_ACT_RESET_HIST, nxt) then
      Inc(n);
  end;
  Refresh;
  NoteOk('Reset history', Format('%d of %d element(s) cleared.', [n, Length(slots)]));
  WiredAction(Sender, 'MIResetHistoryClick');
end;

procedure TContents.MIReviewTopicsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIReviewTopicsClick');
end;

procedure TContents.MISaveAsSubsetClick(Sender: TObject);
var
  subsetName, newName, msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISaveAsSubsetClick');
    Exit;
  end;
  subsetName := 'subset-' + FormatDateTime('yyyymmdd-hhnnss', Now);
  if not AskText('Save as subset', 'Subset name (written to subsets\<name>.sub):',
    subsetName, newName) then
  begin
    WiredAction(Sender, 'MISaveAsSubsetClick');
    Exit;
  end;
  if R15WriteSubset(newName, msg) then
    NoteOk('Save as subset', msg)
  else
    NoteFail('Save as subset', msg);
  WiredAction(Sender, 'MISaveAsSubsetClick');
end;

procedure TContents.MISaveClick(Sender: TObject);
var
  path: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISaveClick');
    Exit;
  end;
  path := AskSavePath('Save contents',
    'contents-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.txt');
  if path = '' then
  begin
    WiredAction(Sender, 'MISaveClick');
    Exit;
  end;
  if ExportTreeText(path) then
    NoteOk('Save contents', 'Tree written to ' + path)
  else
    NoteFail('Save contents', 'Cannot write ' + path);
  WiredAction(Sender, 'MISaveClick');
end;

procedure TContents.MISearchBranchClick(Sender: TObject);
var
  term, msg: string;
  slots: TIntArray;
  i, n: Integer;
  t, b, lc: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISearchBranchClick');
    Exit;
  end;
  if not AskText('Search branch', 'Search string:', '', term) then
  begin
    WiredAction(Sender, 'MISearchBranchClick');
    Exit;
  end;
  term := LowerCase(Trim(term));
  if SelectedSlot >= 1 then
    slots := DescendantsOfSlot(SelectedSlot, True)
  else
    slots := AllLiveSlots;
  n := 0;
  for i := 0 to High(slots) do
  begin
    t := LowerCase(TitleForSlot(slots[i]));
    b := '';
    try
      b := LowerCase(FCollection.ElementBodyBySlot(slots[i]));
    except
      b := '';
    end;
    lc := t + ' ' + b;
    if Pos(term, lc) > 0 then
      Inc(n);
  end;
  if n = 0 then
    NoteFail('Search branch', 'No match in ' + IntToStr(Length(slots)) + ' element(s).')
  else
  begin
    NoteOk('Search branch', Format('%d match(es); jumping to the first.', [n]));
    for i := 0 to High(slots) do
    begin
      t := LowerCase(TitleForSlot(slots[i]));
      b := '';
      try
        b := LowerCase(FCollection.ElementBodyBySlot(slots[i]));
      except
        b := '';
      end;
      if Pos(term, t + ' ' + b) > 0 then
      begin
        GoToSlot(slots[i]);
        Break;
      end;
    end;
  end;
  WiredAction(Sender, 'MISearchBranchClick');
end;

procedure TContents.MISetAFactorClick(Sender: TObject);
var
  slots: TIntArray;
  info: TBytes;
  ok: Boolean;
  cur: Double;
  v: Double;
  off: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISetAFactorClick');
    Exit;
  end;
  if not RequireSelection('Set A-Factor', slots) then
  begin
    WiredAction(Sender, 'MISetAFactorClick');
    Exit;
  end;
  cur := 1.2;
  info := ReadBytes(RootFile('info\ElementInfo.dat'), ok);
  off := (slots[0] - 1) * SM_ELEMENT_SIZE;
  if ok and (off >= 0) and (off + SM_ELEMENT_SIZE <= Length(info)) then
    cur := smnumcodec.DecodeAF(Copy(info, off + smnumcodec.SM_AF_OFFSET,
      smnumcodec.SM_NUM_SIZE));
  if not AskNumber('Set A-Factor', 'A-Factor (e.g. 1.2 .. 6):', cur, v) then
  begin
    WiredAction(Sender, 'MISetAFactorClick');
    Exit;
  end;
  if R15WriteAFactor(slots, v, msg) then
  begin
    Refresh;
    NoteOk('Set A-Factor', msg);
  end
  else
    NoteFail('Set A-Factor', msg);
  WiredAction(Sender, 'MISetAFactorClick');
end;

procedure TContents.MISetConceptGroupClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetConceptGroupClick');
end;

procedure TContents.MISetDifficultyOrdinalClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetDifficultyOrdinalClick');
end;

procedure TContents.MISetOrdinalClick(Sender: TObject);
var
  slots: TIntArray;
  vals: TDoubleArray;
  def, v: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISetOrdinalClick');
    Exit;
  end;
  if RequireSelection('Set ordinal', slots) then
  begin
    def := 0.0;
    if ReadOrdinals(FCollection, slots, vals) and (Length(vals) > 0) then
      def := vals[0];
    if AskNumber('Set ordinal',
      Format('Ordinal for %d selected element(s):', [Length(slots)]), def, v) then
    begin
      if SetOrdinal(FCollection, slots, v, msg) then
        NoteOk('Set ordinal', msg)
      else
        NoteFail('Set ordinal', msg);
    end;
  end;
  WiredAction(Sender, 'MISetOrdinalClick');
end;

procedure TContents.MISetPositionOrdinalClick(Sender: TObject);
var
  slots: TIntArray;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISetPositionOrdinalClick');
    Exit;
  end;
  if RequireSelection('Set position ordinal', slots) then
  begin
    if SetPositionOrdinal(FCollection, slots, msg) then
      NoteOk('Set position ordinal', msg)
    else
      NoteFail('Set position ordinal', msg);
  end;
  WiredAction(Sender, 'MISetPositionOrdinalClick');
end;

procedure TContents.MISetReferenceClick(Sender: TObject);
var
  slots: TIntArray;
  i, n: Integer;
begin
  { Hint：Assign the same reference to all elements in a set —— 对每个选中元素
    调 smrefs.RefAddReference；已经挂引用的元素会被它拒绝（原版要求用 Edit）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISetReferenceClick');
    Exit;
  end;
  if RequireSelection('Set reference', slots) then
  begin
    n := 0;
    for i := 0 to High(slots) do
      if RefAddReference(Self, FCollection, slots[i], 'MISetReferenceClick') then
        Inc(n);
    if n > 0 then
    begin
      Refresh;
      NoteOk('Set reference', Format('reference added to %d of %d element(s).',
        [n, Length(slots)]));
    end
    else
      NoteFail('Set reference', 'No reference was added (see sm19refs.log).');
  end;
  WiredAction(Sender, 'MISetReferenceClick');
end;

procedure TContents.MISetTitleClick(Sender: TObject);
var
  slots: TIntArray;
  i, n: Integer;
  title, msg: string;
begin
  { Hint：Give all elements in the set a given title —— 所有选中元素用同一个
    新标题（每个元素各写一条新文本记录，不共享，避免 useCount 语义混乱）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISetTitleClick');
    Exit;
  end;
  if RequireSelection('Set title', slots) then
    if AskText('Set title',
      Format('Title for all %d selected element(s):', [Length(slots)]),
      TitleForSlot(slots[0]), title) then
    begin
      n := 0;
      for i := 0 to High(slots) do
        if RenameElement(slots[i], title, msg) then
          Inc(n);
      if n > 0 then
      begin
        Refresh;
        SelectSlots(slots);
        NoteOk('Set title', Format('%d of %d element(s) renamed.',
          [n, Length(slots)]));
      end
      else
        NoteFail('Set title', 'No element was renamed.');
    end;
  WiredAction(Sender, 'MISetTitleClick');
end;

procedure TContents.MISortedClick(Sender: TObject);
begin
  { Tools > Sorted（原版 Hint：Keep branches always sorted alphabetically）。
    这里做成显示排序开关：勾上 = 同层按标题排序；再点一次回到 tree order。
    只改显示顺序，contents.dat 的兄弟链一个字节都不动。 }
  if FSort = csTitle then
  begin
    ApplySort(csTree, 'Tools > Sorted off');
    UpdateStatus('Tools > Sorted: off (contents.dat tree order)');
  end
  else
  begin
    ApplySort(csTitle, 'Tools > Sorted on');
    UpdateStatus('Tools > Sorted: on (display sorted by title)');
  end;
end;


procedure TContents.MISpreadOrdinalsClick(Sender: TObject);
var
  slots: TIntArray;
  vals: TDoubleArray;
  defMin, defMax, lo, hi: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISpreadOrdinalsClick');
    Exit;
  end;
  if RequireSelection('Spread ordinals', slots) then
  begin
    defMin := 1.0;
    defMax := Length(slots) * 1.0;
    if ReadOrdinals(FCollection, slots, vals) and (Length(vals) > 0) then
    begin
      defMin := vals[0];
      defMax := vals[High(vals)];
    end;
    if AskNumber('Spread ordinals', 'Minimum ordinal:', defMin, lo) then
      if AskNumber('Spread ordinals', 'Maximum ordinal:', defMax, hi) then
        if SpreadOrdinals(FCollection, slots, lo, hi, msg) then
          NoteOk('Spread ordinals', msg)
        else
          NoteFail('Spread ordinals', msg);
  end;
  WiredAction(Sender, 'MISpreadOrdinalsClick');
end;

procedure TContents.MISpreadPriorityClick(Sender: TObject);
var
  slots: TIntArray;
  lo, hi: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISpreadPriorityClick');
    Exit;
  end;
  if RequireSelection('Spread priorities', slots) then
    if AskNumber('Spread priorities', 'Minimum percent [0..100]:', 0, lo) then
      if AskNumber('Spread priorities', 'Maximum percent [0..100]:', 100, hi) then
        if SpreadPriorities(FCollection, slots, lo, hi, msg) then
        begin
          NoteOk('Spread priorities', msg);
          Refresh;
        end
        else
          NoteFail('Spread priorities', msg);
  WiredAction(Sender, 'MISpreadPriorityClick');
end;

procedure TContents.MIStatisticsClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIStatisticsClick');
    Exit;
  end;
  R15ShowStatsWindow;
  WiredAction(Sender, 'MIStatisticsClick');
end;

procedure TContents.MITransferClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITransferClick');
end;

procedure TContents.MIViewAsMapClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewAsMapClick');
    Exit;
  end;
  R15ShowMapWindow;
  WiredAction(Sender, 'MIViewAsMapClick');
end;

procedure TContents.MIViewBranchClick(Sender: TObject);
var
  slot: Integer;
  slots: TIntArray;
begin
  { Hint：Display all elements of a given branch in the browser —— 自己 + 全部子孙 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewBranchClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('View branch', 'Select an element in the tree first.')
  else
  begin
    slots := DescendantsOfSlot(slot, True);
    ShowBrowserSlots(slots, Format('branch of %d', [slot]));
  end;
  WiredAction(Sender, 'MIViewBranchClick');
end;

procedure TContents.MIViewDescendantsClick(Sender: TObject);
var
  slot: Integer;
  slots: TIntArray;
begin
  { 只显示子孙（不含自己） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewDescendantsClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('View descendants', 'Select an element in the tree first.')
  else
  begin
    slots := DescendantsOfSlot(slot, False);
    ShowBrowserSlots(slots, Format('descendants of %d', [slot]));
  end;
  WiredAction(Sender, 'MIViewDescendantsClick');
end;

procedure TContents.MIViewElementClick(Sender: TObject);
var
  slot: Integer;
begin
  { Hint：View the currently selected element in the element window }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewElementClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('View element', 'Select an element in the tree first.')
  else
    GoToSlot(slot);
  WiredAction(Sender, 'MIViewElementClick');
end;

procedure TContents.Modify1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Modify1Click');
end;

procedure TContents.PopupMenu1Popup(Sender: TObject);
begin
  { .lfm 把 PopupMenu1.OnPopup 也接到了这里。老版本走 DispatchAction，右键
    一次就弹一次 "Not implemented yet"。现在只做状态同步：勾上当前筛选 /
    排序 / 显示项，并让依赖选中项的命令在有选中时可用。 }
  try
    SyncFeatureChecks;
    if FTree <> nil then
    begin
      if MICollapse <> nil then
        MICollapse.Enabled := FTree.Selected <> nil;
      if MIDelete <> nil then
        MIDelete.Enabled := SelectedSlot >= 1;
      if MIRename <> nil then
        MIRename.Enabled := SelectedSlot >= 1;
      if MIMoveElement <> nil then
        MIMoveElement.Enabled := SelectedSlot >= 1;
      if MIApplyTemplate <> nil then
        MIApplyTemplate.Enabled := SelectedSlot >= 1;
      { R10：新接线的菜单项按"有没有选中"决定可用性。原 .lfm 里它们默认都是
        Enabled=True，这里只是把"需要选中"的语义补上，不让灰项被点出空动作。 }
      if MIAddElement <> nil then
        MIAddElement.Enabled := SelectedSlot >= 1;
      if MIInsertElement <> nil then
        MIInsertElement.Enabled := SelectedSlot >= 1;
      if MIDuplicate <> nil then
        MIDuplicate.Enabled := SelectedSlot >= 1;
      if MIMoveToBranch <> nil then
        MIMoveToBranch.Enabled := SelectedSlot >= 1;
      if MINameNode <> nil then
        MINameNode.Enabled := SelectedSlot >= 1;
      if MISetTitle <> nil then
        MISetTitle.Enabled := SelectedSlot >= 1;
      if MIConvertToConcept <> nil then
        MIConvertToConcept.Enabled := SelectedSlot >= 1;
      if MIMakeConcepts <> nil then
        MIMakeConcepts.Enabled := SelectedSlot >= 1;
      if MIDismissElement <> nil then
        MIDismissElement.Enabled := SelectedSlot >= 1;
      if MIFirstChild <> nil then
        MIFirstChild.Enabled := SelectedSlot >= 1;
      if MILastChild <> nil then
        MILastChild.Enabled := SelectedSlot >= 1;
      if MIGotoParent <> nil then
        MIGotoParent.Enabled := SelectedSlot >= 1;
      if MIViewElement <> nil then
        MIViewElement.Enabled := SelectedSlot >= 1;
      if MIBrowseSelection <> nil then
        MIBrowseSelection.Enabled := SelectedSlot >= 1;
      if MIViewBranch <> nil then
        MIViewBranch.Enabled := SelectedSlot >= 1;
      if MIViewDescendants <> nil then
        MIViewDescendants.Enabled := SelectedSlot >= 1;
      if Children1 <> nil then
        Children1.Enabled := SelectedSlot >= 1;
      if ShowAncestors1 <> nil then
        ShowAncestors1.Enabled := SelectedSlot >= 1;
      if MIDeleteReference <> nil then
        MIDeleteReference.Enabled := SelectedSlot >= 1;
      if MISetReference <> nil then
        MISetReference.Enabled := SelectedSlot >= 1;
      if MIAddTemplate <> nil then
        MIAddTemplate.Enabled := SelectedSlot >= 1;
      if MIDetachTemplate <> nil then
        MIDetachTemplate.Enabled := SelectedSlot >= 1;
      if MIImposeTemplate <> nil then
        MIImposeTemplate.Enabled := SelectedSlot >= 1;
      if MIReplaceTemplate <> nil then
        MIReplaceTemplate.Enabled := SelectedSlot >= 1;
      if MIExportQA <> nil then
        MIExportQA.Enabled := True;
      if MIExportAllTexts <> nil then
        MIExportAllTexts.Enabled := True;
      if QAtextfile1 <> nil then
        QAtextfile1.Enabled := True;
      if ExportSourceCode <> nil then
        ExportSourceCode.Enabled := True;
      if MILearn <> nil then
        MILearn.Enabled := SelectedSlot >= 1;
      if MILearn2 <> nil then
        MILearn2.Enabled := SelectedSlot >= 1;
      if MIPostpone <> nil then
        MIPostpone.Enabled := FCollection <> nil;
      if MIReschedule <> nil then
        MIReschedule.Enabled := FCollection <> nil;
      if MIForce <> nil then
        MIForce.Enabled := SelectedSlot >= 1;
      if MIIncreasePriority <> nil then
        MIIncreasePriority.Enabled := SelectedSlot >= 1;
      if MISpreadPriority <> nil then
        MISpreadPriority.Enabled := SelectedSlot >= 1;
      if MISetOrdinal <> nil then
        MISetOrdinal.Enabled := SelectedSlot >= 1;
      if MISetPositionOrdinal <> nil then
        MISetPositionOrdinal.Enabled := SelectedSlot >= 1;
      if MISpreadOrdinals <> nil then
        MISpreadOrdinals.Enabled := SelectedSlot >= 1;
      if MIBlendOrdinals <> nil then
        MIBlendOrdinals.Enabled := SelectedSlot >= 1;
      if MIAdvanceAll <> nil then
        MIAdvanceAll.Enabled := SelectedSlot >= 1;
      if MIAdvanceItems <> nil then
        MIAdvanceItems.Enabled := SelectedSlot >= 1;
      if MIAdvanceTopics <> nil then
        MIAdvanceTopics.Enabled := SelectedSlot >= 1;
      if Setpendingordinal1 <> nil then
        Setpendingordinal1.Enabled := SelectedSlot >= 1;
      if PostponeBtn <> nil then
        PostponeBtn.Enabled := FCollection <> nil;
      if View <> nil then
        View.Enabled := SelectedSlot >= 1;
      if ViewBtn <> nil then
        ViewBtn.Enabled := SelectedSlot >= 1;
    end;
  except
    on E: Exception do
      LogTree('PopupMenu1Popup: ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure TContents.PostponeBtnClick(Sender: TObject);
var
  affected: Integer;
  msg: string;
begin
  { Hint：Postpone repetitions in a given branch —— 与 MIPostpone 同一实现。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PostponeBtnClick');
    Exit;
  end;
  if FCollection = nil then
    NoteFail('Postpone', 'No collection open.')
  else if ConfirmOp('Postpone',
    'Postpone the repetition of outstanding elements now?') then
  begin
    if AutoPostpone(FCollection, affected, msg, True) then
    begin
      Refresh;
      NoteOk('Postpone', Format('%d element(s) postponed.' + LineEnding + '%s',
        [affected, msg]));
    end
    else
      NoteFail('Postpone', msg);
  end;
  WiredAction(Sender, 'PostponeBtnClick');
end;

procedure TContents.ProcessElementsButtonsMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TContents.QAtextfile1Click(Sender: TObject);
var
  all, items: TIntArray;
  slot, i: Integer;
  path: string;
begin
  { Hint：Export items from the branch as questions and answers —— 分支 = 选中
    元素 + 全部子孙；只导出 Item（类型 1）。没有选中时用整个集合。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'QAtextfile1Click');
    Exit;
  end;
  slot := SelectedSlot;
  if slot >= 1 then
    all := DescendantsOfSlot(slot, True)
  else
    all := AllLiveSlots;
  SetLength(items, 0);
  for i := 0 to High(all) do
    if (all[i] <= Length(FElems)) and (FElems[all[i] - 1].ElementType = 1) then
    begin
      SetLength(items, Length(items) + 1);
      items[High(items)] := all[i];
    end;
  path := AskSavePath('Export Q&A (branch items)',
    'qa-branch-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.txt');
  if path <> '' then
  begin
    if ExportSlotsText(items, path, 'qa') then
      NoteOk('Export Q&A (branch)', Format('%d item(s) -> %s',
        [Length(items), path]))
    else
      NoteFail('Export Q&A (branch)', 'Cannot write ' + path);
  end;
  WiredAction(Sender, 'QAtextfile1Click');
end;

procedure TContents.RandomTestClick(Sender: TObject);
var
  slots: TIntArray;
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RandomTestClick');
    Exit;
  end;
  if FCollection = nil then
  begin
    NoteFail('Random test', 'No collection open.');
    WiredAction(Sender, 'RandomTestClick');
    Exit;
  end;
  if SelectedSlot >= 1 then
    slots := DescendantsOfSlot(SelectedSlot, True)
  else
    slots := AllLiveSlots;
  if Length(slots) = 0 then
  begin
    NoteFail('Random test', 'No element in the selected branch.');
    WiredAction(Sender, 'RandomTestClick');
    Exit;
  end;
  Randomize;
  slot := slots[Random(Length(slots))];
  GoToSlot(slot);
  NoteOk('Random test', Format('Random element: slot %d - %s',
    [slot, TitleForSlot(slot)]));
  WiredAction(Sender, 'RandomTestClick');
end;

procedure TContents.RepetitionHistory1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RepetitionHistory1Click');
    Exit;
  end;
  R15ShowHistoryWindow;
  WiredAction(Sender, 'RepetitionHistory1Click');
end;

procedure TContents.ResetClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetClick');
    Exit;
  end;
  if R15Confirm('Forget', 'Reset the learning schedule of the selected element(s)?') then
    R15LearnSlots(LRN_ACT_FORGET, 'Forget');
  WiredAction(Sender, 'ResetClick');
end;

procedure TContents.RootBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RootBtnClick');
end;

procedure TContents.ScrollTimerTimer(Sender: TObject);
var
  n, m: TTreeNode;
begin
  { Tools > Auto-scroll 的实现：鼠标贴住树的上下边缘时，用 .lfm 里现成的
    ScrollTimer（1ms 的计时器，这里改成 60ms）一行一行滚。 }
  if (FTree = nil) or (not FAutoScrollOn) or (FScrollDir = 0) then
    Exit;
  n := FTree.TopItem;
  if n = nil then
    Exit;
  if FScrollDir < 0 then
  begin
    m := n.GetPrevVisible;
    if m <> nil then
      FTree.TopItem := m;
  end
  else
  begin
    m := n.GetNextVisible;
    if m <> nil then
      FTree.TopItem := m;
  end;
end;

procedure TContents.SelectTheElementClick(Sender: TObject);
var
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SelectTheElementClick');
    Exit;
  end;
  slot := 0;
  if ElWind <> nil then
    slot := ElWind.CurrentSlot;
  if slot < 1 then
    NoteFail('Select the element', 'No element is open in the element window.')
  else
    GoToSlot(slot);
  WiredAction(Sender, 'SelectTheElementClick');
end;

procedure TContents.SetForgettingIndex1Click(Sender: TObject);
var
  slots: TIntArray;
  i, n, fi: Integer;
  v: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SetForgettingIndex1Click');
    Exit;
  end;
  if not RequireSelection('Set forgetting index', slots) then
  begin
    WiredAction(Sender, 'SetForgettingIndex1Click');
    Exit;
  end;
  if not AskNumber('Set forgetting index', 'New forgetting index [%]:', 10, v) then
  begin
    WiredAction(Sender, 'SetForgettingIndex1Click');
    Exit;
  end;
  fi := Round(v);
  n := 0;
  for i := 0 to High(slots) do
    if LearnSetForgettingIndex(FCollection, slots[i], fi, msg) then
      Inc(n);
  Refresh;
  if n > 0 then
    NoteOk('Set forgetting index', Format('%d element(s) -> FI %d%%.', [n, fi]))
  else
    NoteFail('Set forgetting index', 'No element was changed: ' + msg);
  WiredAction(Sender, 'SetForgettingIndex1Click');
end;

procedure TContents.Setpendingordinal1Click(Sender: TObject);
var
  slots, ids, newIds: TIntArray;
  i, src, pos, def: Integer;
  v: Double;
  msg: string;
begin
  { Set pending ordinal：把元素放到「待复习队列」的指定位置。
    实测定论（PRIORITY_POSTPONE_REPORT.md）：pending / outstanding 队列的顺序
    就是 info\priority.sub 这个 int32 数组，下标 0 = 队首 = 优先级最高。
    对话框 uSetPendingDlg 的 "Pending size" 也正是这个数组的长度。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Setpendingordinal1Click');
    Exit;
  end;
  if RequireSelection('Set pending ordinal', slots) then
  begin
    if not SMPReadQueue(FCollection, ids) or (Length(ids) = 0) then
      NoteFail('Set pending ordinal', 'info\priority.sub is missing or empty.')
    else
    begin
      src := slots[0];
      def := 1;
      for i := 0 to High(ids) do
        if ids[i] = src then
        begin
          def := i + 1;
          Break;
        end;
      if AskNumber('Set pending ordinal',
        Format('Position in the pending queue (1..%d):', [Length(ids)]), def, v) then
      begin
        pos := Round(v);
        if pos < 1 then
          pos := 1;
        if pos > Length(ids) then
          pos := Length(ids);
        SetLength(newIds, 0);
        for i := 0 to High(ids) do
          if ids[i] <> src then
          begin
            SetLength(newIds, Length(newIds) + 1);
            newIds[High(newIds)] := ids[i];
          end;
        if Length(newIds) = Length(ids) then
          NoteFail('Set pending ordinal',
            Format('Element %d is not in info\priority.sub.', [src]))
        else
        begin
          SetLength(newIds, Length(newIds) + 1);
          for i := High(newIds) downto pos do
            newIds[i] := newIds[i - 1];
          newIds[pos - 1] := src;
          if SMPWriteQueue(FCollection, newIds, msg) then
          begin
            NoteOk('Set pending ordinal',
              Format('Element %d -> position %d of %d.', [src, pos, Length(newIds)]));
            Refresh;
          end
          else
            NoteFail('Set pending ordinal', msg);
        end;
      end;
    end;
  end;
  WiredAction(Sender, 'Setpendingordinal1Click');
end;

procedure TContents.ShowAncestors1Click(Sender: TObject);
var
  slot, i: Integer;
  chain: TIntArray;
begin
  { 打开真实的 TAncestors 窗口（sm19.lpr 已经创建了全局实例），把祖先链
    （根 -> 自己）填进它的 ListBox1；双击条目跳回元素窗口。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ShowAncestors1Click');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('Show Ancestors', 'Select an element in the tree first.')
  else
  begin
    if Ancestors = nil then
      Ancestors := TAncestors.Create(Application);
    chain := AncestorsOfSlot(slot);
    Ancestors.Caption := Format('Ancestors - %s - slot %d', [ExtractFileName(FRoot), slot]);
    Ancestors.ListBox1.Items.Clear;
    for i := 0 to High(chain) do
      Ancestors.ListBox1.Items.AddObject(NodeTextFor(chain[i]),
        TObject(PtrUInt(chain[i])));
    if Length(chain) > 0 then
      Ancestors.ListBox1.ItemIndex := High(chain);
    Ancestors.ListBox1.OnDblClick := @AncestorsDblClick;
    Ancestors.Show;
    Ancestors.BringToFront;
    LogTree(Format('show ancestors: slot %d, %d level(s)', [slot, Length(chain)]));
  end;
  WiredAction(Sender, 'ShowAncestors1Click');
end;

procedure TContents.SplitWithContentsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SplitWithContentsClick');
end;

procedure TContents.SplitWithElementClick(Sender: TObject);
var
  waW, waH: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SplitWithElementClick');
    Exit;
  end;
  waW := Screen.WorkAreaWidth;
  waH := Screen.WorkAreaHeight;
  Self.Position := poDesigned;
  Self.Left := 0;
  Self.Top := 0;
  Self.Width := waW div 2;
  Self.Height := waH;
  if ElWind <> nil then
  begin
    ElWind.Position := poDesigned;
    ElWind.Left := waW div 2;
    ElWind.Top := 0;
    ElWind.Width := waW div 2;
    ElWind.Height := waH;
  end;
  LogTree(Format('split with element: contents=%d,%d,%d,%d', [Self.Left,
    Self.Top, Self.Width, Self.Height]));
  WiredAction(Sender, 'SplitWithElementClick');
end;

procedure TContents.SynchClick(Sender: TObject);
var
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SynchClick');
    Exit;
  end;
  slot := 0;
  if ElWind <> nil then
    slot := ElWind.CurrentSlot;
  Refresh;
  if (slot >= 1) and (slot <= Length(FConts)) and SlotAlive(slot) then
  begin
    SelectSlotInTree(slot, True);
    NoteOk('Synchronize', Format('Tree reloaded from disk; element window is at slot %d.',
      [slot]));
  end
  else
    NoteOk('Synchronize', 'Tree reloaded from disk.');
  WiredAction(Sender, 'SynchClick');
end;

procedure TContents.Topic_Click(Sender: TObject);
var
  slots: TIntArray;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Topic_Click');
    Exit;
  end;
  if not RequireSelection('Make topics', slots) then
  begin
    WiredAction(Sender, 'Topic_Click');
    Exit;
  end;
  if SetElementTypes(slots, 0, msg) then
  begin
    Refresh;
    NoteOk('Make topics', Format('%d element(s) are now topics.', [Length(slots)]));
  end
  else
    NoteFail('Make topics', msg);
  WiredAction(Sender, 'Topic_Click');
end;

procedure TContents.TypeComboChange(Sender: TObject);
begin
  { .lfm 里的 TypeCombo（Hint 是"新增元素的默认类型"）在运行时被扩成筛选下拉：
    条目顺序与 TContentsFilter 一一对应，所以 ItemIndex 直接就是筛选值。
    All elements = 0 是默认值，打开集合时树仍然显示全部。 }
  if (not FUiReady) or (TypeCombo = nil) or (FCollection = nil) then
    Exit;
  if (TypeCombo.ItemIndex < 0) or (TypeCombo.ItemIndex > Ord(High(TContentsFilter))) then
    Exit;
  if TContentsFilter(TypeCombo.ItemIndex) = FFilter then
    Exit;
  ApplyFilter(TContentsFilter(TypeCombo.ItemIndex), 'TypeCombo');
end;


procedure TContents.UndismissClick(Sender: TObject);
begin
  { Hint：Return dismissed elements back to the pending queue —— 数据层就是
    smcommands.QueueElement（把元素变成 pending、放回学习队列的候选）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UndismissClick');
    Exit;
  end;
  RunLearnOnSlots('undismiss', 'Undismiss');
  WiredAction(Sender, 'UndismissClick');
end;

procedure TContents.ViewBtnClick(Sender: TObject);
var
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewBtnClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('View', 'Select an element in the tree first.')
  else
    GoToSlot(slot);
  WiredAction(Sender, 'ViewBtnClick');
end;

procedure TContents.ViewClick(Sender: TObject);
var
  slot: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewClick');
    Exit;
  end;
  slot := SelectedSlot;
  if slot < 1 then
    NoteFail('View', 'Select an element in the tree first.')
  else
    GoToSlot(slot);
  WiredAction(Sender, 'ViewClick');
end;

procedure TContents.Webimport1Click(Sender: TObject);
var
  f: TBrImp;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Webimport1Click');
    Exit;
  end;
  if FCollection = nil then
  begin
    NoteFail('Web import', 'No collection open.');
    WiredAction(Sender, 'Webimport1Click');
    Exit;
  end;
  SetDefaultCollection(FRoot);
  f := TBrImp.Create(Application);
  try
    LoadFormFromIni(f, 'TBrImp');
    WireOkButtons(f);
    PopulateForm(f, FRoot);
    f.ShowModal;
  finally
    f.Free;
  end;
  Refresh;
  WiredAction(Sender, 'Webimport1Click');
end;

{ ================================================= 第 3 轮：功能子菜单 ====
  任务要求"只改 uContents.pas、不动 .lfm"，而 .lfm 里没有筛选/排序/批量/
  导出/显示这些菜单项（原版把它们放在别处或根本没有）。所以全部入口都在
  运行时挂到前一轮建的 T&ree 子菜单下面：

      T&ree > Fi&lter     8 项（类型 / 记忆状态 / 有子元素 / 叶子 / 清除）
      T&ree > S&ort       5 项（树序 / 标题 / ordinal / reps / interval）
      T&ree > Se&lection  5 项（全选 / 反选 / 批量删除 / 批量移动 / 批量模板）
      T&ree > E&xport tree 3 项（文本大纲 / HTML / 元素列表 TSV）
      T&ree > &Display    9 项（标题/类型/ID/计数 / 字号 +- / Font... / 展开层级）

  所有实现都走同一套状态（FFilter / FSort / FShow*），菜单项和 --contents-*
  自动化开关调用的是同一个方法，所以截图里看到的就是用户点出来的效果。 }
procedure TContents.EnsureFeatureMenu;

  function NewItem(AParent: TMenuItem; const ACaption: string): TMenuItem;
  begin
    Result := TMenuItem.Create(PopupMenu1);
    Result.Caption := ACaption;
    AParent.Add(Result);
  end;

  function NewLeaf(AParent: TMenuItem; const ACaption: string;
    AHandler: TNotifyEvent; ATag: Integer; AChecked: Boolean): TMenuItem;
  begin
    Result := NewItem(AParent, ACaption);
    Result.OnClick := AHandler;
    Result.Tag := ATag;
    Result.AutoCheck := False;
    Result.Checked := AChecked;
  end;

  procedure NewSep(AParent: TMenuItem);
  begin
    NewItem(AParent, '-');
  end;

var
  i: Integer;
begin
  if FMenuFilter <> nil then
    Exit;
  if FTreeMenu = nil then
    Exit;

  FMenuFilter := NewItem(FTreeMenu, 'Fi&lter');
  FMenuSort := NewItem(FTreeMenu, 'S&ort');
  FMenuSelect := NewItem(FTreeMenu, 'Se&lection');
  FMenuExport := NewItem(FTreeMenu, 'E&xport tree');
  FMenuDisplay := NewItem(FTreeMenu, '&Display');

  { --- 筛选：8 项 --- }
  for i := Ord(cfAll) to Ord(High(TContentsFilter)) do
  begin
    if (i = Ord(cfTopics)) or (i = Ord(cfMemorized)) or (i = Ord(cfWithChildren)) then
      NewSep(FMenuFilter);
    NewLeaf(FMenuFilter, FilterCaption(TContentsFilter(i)), @MenuFilterClick, i,
      i = Ord(FFilter));
  end;

  { --- 排序：5 项 --- }
  for i := Ord(csTree) to Ord(High(TContentsSort)) do
  begin
    if i = Ord(csTitle) then
      NewSep(FMenuSort);
    NewLeaf(FMenuSort, SortCaption(TContentsSort(i)), @MenuSortClick, i,
      i = Ord(FSort));
  end;

  { --- 多选 / 批量：5 项 --- }
  NewLeaf(FMenuSelect, 'Select &all', @MenuSelectAllClick, 0, False);
  NewLeaf(FMenuSelect, '&Invert selection', @MenuInvertSelectionClick, 0, False);
  NewSep(FMenuSelect);
  NewLeaf(FMenuSelect, 'Batch &delete...', @MenuBatchDeleteClick, 0, False);
  NewLeaf(FMenuSelect, 'Batch &move to parent...', @MenuBatchMoveClick, 0, False);
  NewLeaf(FMenuSelect, 'Batch apply &template...', @MenuBatchTemplateClick, 0, False);

  { --- 导出：3 项 --- }
  NewLeaf(FMenuExport, 'Tree as &text...', @MenuExportTextClick, 0, False);
  NewLeaf(FMenuExport, 'Tree as &HTML...', @MenuExportHtmlClick, 0, False);
  NewLeaf(FMenuExport, '&Element list (TSV)...', @MenuExportListClick, 0, False);

  { --- 显示：9 项 --- }
  NewLeaf(FMenuDisplay, 'Show &title', @MenuDisplayToggleClick, 0, FShowTitle);
  NewLeaf(FMenuDisplay, 'Show t&ype', @MenuDisplayToggleClick, 1, FShowType);
  NewLeaf(FMenuDisplay, 'Show &ID', @MenuDisplayToggleClick, 2, FShowID);
  NewLeaf(FMenuDisplay, 'Show &count (N)', @MenuDisplayToggleClick, 3, FShowCount);
  NewSep(FMenuDisplay);
  NewLeaf(FMenuDisplay, 'Font size +', @MenuFontUpClick, -1, False);
  NewLeaf(FMenuDisplay, 'Font size -', @MenuFontDownClick, -1, False);
  NewLeaf(FMenuDisplay, '&Font...', @MIFontClick, -1, False);
  NewSep(FMenuDisplay);
  NewLeaf(FMenuDisplay, 'Expand &all', @MenuExpandAllClick, -1, False);
  NewLeaf(FMenuDisplay, 'Expand &one level', @MenuExpandLevelClick, -1, False);
  NewLeaf(FMenuDisplay, '&Collapse all', @MenuCollapseAllClick, -1, False);

  { TypeCombo 作为筛选下拉：.lfm 里只有 Topics / Items 两条（原本是"新增元素
    的默认类型"），运行时扩成 8 条，顺序与 TContentsFilter 一致。默认
    All elements，保证打开集合时树还是显示全部。 }
  if TypeCombo <> nil then
  begin
    TypeCombo.Items.BeginUpdate;
    try
      TypeCombo.Items.Clear;
      for i := Ord(cfAll) to Ord(High(TContentsFilter)) do
        TypeCombo.Items.Add(FilterNameOf(TContentsFilter(i)));
      TypeCombo.ItemIndex := Ord(FFilter);
    finally
      TypeCombo.Items.EndUpdate;
    end;
  end;

  SyncFeatureChecks;
  LogTree(Format('EnsureFeatureMenu: filter=%s sort=%s display=%s/%s/%s/%s',
    [FilterNameOf(FFilter), SortNameOf(FSort), BoolToStr(FShowTitle, True),
     BoolToStr(FShowType, True), BoolToStr(FShowID, True),
     BoolToStr(FShowCount, True)]));
end;

procedure TContents.SyncFeatureChecks;

  procedure SyncGroup(AMenu: TMenuItem; AIndex: Integer);
  var
    i: Integer;
    it: TMenuItem;
  begin
    if AMenu = nil then
      Exit;
    for i := 0 to AMenu.Count - 1 do
    begin
      it := AMenu.Items[i];
      if it.Caption = '-' then
        Continue;
      it.Checked := it.Tag = AIndex;
    end;
  end;

var
  i: Integer;
  it: TMenuItem;
begin
  SyncGroup(FMenuFilter, Ord(FFilter));
  SyncGroup(FMenuSort, Ord(FSort));
  if FMenuDisplay <> nil then
    for i := 0 to FMenuDisplay.Count - 1 do
    begin
      it := FMenuDisplay.Items[i];
      case it.Tag of
        0: it.Checked := FShowTitle;
        1: it.Checked := FShowType;
        2: it.Checked := FShowID;
        3: it.Checked := FShowCount;
      end;
    end;
  if MISorted <> nil then
    MISorted.Checked := FSort = csTitle;
  if MIAutoScroll <> nil then
    MIAutoScroll.Checked := FAutoScrollOn;
end;

function TContents.FilterName: string;
begin
  Result := FilterNameOf(FFilter);
end;

function TContents.SortName: string;
begin
  Result := SortNameOf(FSort);
end;

function TContents.FilterByName(const S: string): TContentsFilter;
var
  t: string;
begin
  t := LowerCase(Trim(S));
  if (t = '') or (t = 'all') or (t = 'none') or (t = 'clear')
    or (Pos('all types', t) > 0) then
    Exit(cfAll);
  { unmemorized 里也含 "memor"，先判它 }
  if (Pos('unmemor', t) > 0) or (Pos('not memor', t) > 0) then
    Exit(cfUnmemorized);
  if Pos('memor', t) > 0 then
    Exit(cfMemorized);
  if Pos('concept', t) > 0 then
    Exit(cfConcepts);
  if Pos('topic', t) > 0 then
    Exit(cfTopics);
  if Pos('item', t) > 0 then
    Exit(cfItems);
  if (Pos('child', t) > 0) or (Pos('branch', t) > 0) then
    Exit(cfWithChildren);
  if (Pos('leaf', t) > 0) or (Pos('leaves', t) > 0) then
    Exit(cfLeaves);
  Result := cfAll;
end;

function TContents.SortByName(const S: string): TContentsSort;
var
  t: string;
begin
  t := LowerCase(Trim(S));
  if (t = '') or (t = 'tree') or (t = 'order') or (t = 'default')
    or (t = 'none') then
    Exit(csTree);
  if Pos('title', t) > 0 then
    Exit(csTitle);
  if (Pos('ordinal', t) > 0) or (Pos('ord', t) > 0) then
    Exit(csOrdinal);
  if Pos('rep', t) > 0 then
    Exit(csReps);
  if Pos('interval', t) > 0 then
    Exit(csInterval);
  Result := csTree;
end;

{ 元素记录里 +Offset 的 6 字节 -> 解码用的小数组 }
procedure TContents.SlotRaw6(ASlot, AOffset: Integer; out ARaw: TBytes);
begin
  SetLength(ARaw, SM_NUM_SIZE);
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  Move(FElems[ASlot - 1].Raw[AOffset], ARaw[0], SM_NUM_SIZE);
end;

{ reps：info\ElementInfo.dat +16 的 Word（smsched.SM_REPS_OFFSET） }
function TContents.SlotReps(ASlot: Integer): Integer;
begin
  Result := 0;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].TitleId = -1 then
    Exit;
  Result := Integer(FElems[ASlot - 1].Raw[SM_REPS_OFFSET])
    or (Integer(FElems[ASlot - 1].Raw[SM_REPS_OFFSET + 1]) shl 8);
end;

{ interval：+16 的 u16（整数天）。2026-12-01 字段更正：
  旧代码读 +34 的 6 字节 Real48，那实际是「上一重复的 new/old 倍率」，
  不是 interval。见 TOPIC_SCHEDULING_REPORT.md。 }
function TContents.SlotInterval(ASlot: Integer): Double;
var
  b: TBytes;
begin
  Result := 0;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  SlotRaw6(ASlot, SM_INTERVAL_INT_OFFSET, b);
  if Length(b) >= 2 then
    Result := Word(b[0] or (b[1] shl 8));
end;

{ ordinal：+103 的 6 字节（指数在前 + 40 位尾数） }
function TContents.SlotOrdinal(ASlot: Integer): Double;
var
  b: TBytes;
begin
  Result := 0;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  SlotRaw6(ASlot, SM_ORDINAL_OFFSET, b);
  Result := DecodeOrdinal(b);
end;

function TContents.SlotDepth(ASlot: Integer): Integer;
var
  p, guard: Integer;
begin
  Result := 0;
  if (FConts = nil) or (ASlot < 1) or (ASlot > Length(FConts)) then
    Exit;
  p := ASlot;
  guard := 0;
  while (guard <= Length(FConts)) do
  begin
    p := FConts[p - 1].Parent;
    if p < 1 then
      Break;
    Inc(Result);
    Inc(guard);
  end;
end;

function TContents.SlotPassesFilter(ASlot: Integer): Boolean;
begin
  Result := False;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].TitleId = -1 then
    Exit;
  case FFilter of
    cfAll: Result := True;
    cfTopics: Result := FElems[ASlot - 1].ElementType = SM_TYPE_TOPIC;
    cfItems: Result := FElems[ASlot - 1].ElementType = SM_TYPE_ITEM;
    cfConcepts: Result := FElems[ASlot - 1].ElementType = SM_TYPE_CONCEPT;
    cfMemorized: Result := SlotReps(ASlot) > 0;
    cfUnmemorized: Result := SlotReps(ASlot) = 0;
    cfWithChildren: Result := ChildCountOfSlot(ASlot) > 0;
    cfLeaves: Result := ChildCountOfSlot(ASlot) = 0;
  end;
end;

function TContents.SlotCompare(A, B: Integer): Integer;
var
  ra, rb: Double;
  c: PtrInt;
begin
  case FSort of
    csTitle:
      begin
        c := UTF8CompareText(TitleForSlot(A), TitleForSlot(B));
        if c < 0 then
          Result := -1
        else if c > 0 then
          Result := 1
        else
          Result := A - B;
      end;
    csOrdinal:
      begin
        ra := SlotOrdinal(A);
        rb := SlotOrdinal(B);
        if ra < rb then
          Result := -1
        else if ra > rb then
          Result := 1
        else
          Result := A - B;
      end;
    csReps:
      begin
        { 复习次数多的排前面 }
        if SlotReps(A) > SlotReps(B) then
          Result := -1
        else if SlotReps(A) < SlotReps(B) then
          Result := 1
        else
          Result := A - B;
      end;
    csInterval:
      begin
        { 间隔长的排前面 }
        ra := SlotInterval(A);
        rb := SlotInterval(B);
        if ra > rb then
          Result := -1
        else if ra < rb then
          Result := 1
        else
          Result := A - B;
      end;
  else
    Result := A - B;
  end;
end;

{ 显示顺序。csTree 直接返回 FlattenTree 的顺序（contents.dat 的权威 DFS）；
  其余模式只在"同一层内"重排：先按 parent 指针分组，再对每组排序，最后做一次
  先序遍历。绝不写盘。 }
function TContents.BuildDisplayOrder: TIntArray;
var
  rows, slot, p, n, i, j, k: Integer;
  kids: array of TIntArray;
  roots, stack: TIntArray;
  visited: array of Boolean;

  procedure SortRange(var A: TIntArray; L, R: Integer);
  var
    lo, hi, pivot, tmp: Integer;
  begin
    if L >= R then
      Exit;
    lo := L;
    hi := R;
    pivot := A[(L + R) div 2];
    repeat
      while SlotCompare(A[lo], pivot) < 0 do
        Inc(lo);
      while SlotCompare(A[hi], pivot) > 0 do
        Dec(hi);
      if lo <= hi then
      begin
        tmp := A[lo];
        A[lo] := A[hi];
        A[hi] := tmp;
        Inc(lo);
        Dec(hi);
      end;
    until lo > hi;
    if L < hi then
      SortRange(A, L, hi);
    if lo < R then
      SortRange(A, lo, R);
  end;

begin
  Result := nil;
  if FConts = nil then
    Exit;
  if Length(FConts) = 0 then
    Exit;
  if FSort = csTree then
    Exit(Copy(FOrder, 0, Length(FOrder)));
  rows := Length(FConts);
  SetLength(visited, rows + 1);
  SetLength(kids, rows + 1);
  roots := nil;
  for slot := 1 to rows do
  begin
    if not SlotAlive(slot) then
      Continue;
    p := FConts[slot - 1].Parent;
    if (p >= 1) and (p <= rows) and SlotAlive(p) then
    begin
      n := Length(kids[p]);
      SetLength(kids[p], n + 1);
      kids[p][n] := slot;
    end
    else
    begin
      n := Length(roots);
      SetLength(roots, n + 1);
      roots[n] := slot;
    end;
  end;
  SortRange(roots, 0, High(roots));
  for slot := 0 to High(kids) do
    if Length(kids[slot]) > 1 then
      SortRange(kids[slot], 0, High(kids[slot]));
  { 迭代式先序遍历：压栈时逆序，出栈顺序就是排好的顺序 }
  stack := nil;
  for i := High(roots) downto 0 do
  begin
    n := Length(stack);
    SetLength(stack, n + 1);
    stack[n] := roots[i];
  end;
  while Length(stack) > 0 do
  begin
    slot := stack[High(stack)];
    SetLength(stack, Length(stack) - 1);
    if visited[slot] then
      Continue;
    visited[slot] := True;
    n := Length(Result);
    SetLength(Result, n + 1);
    Result[n] := slot;
    for j := High(kids[slot]) downto 0 do
    begin
      k := kids[slot][j];
      if not visited[k] then
      begin
        n := Length(stack);
        SetLength(stack, n + 1);
        stack[n] := k;
      end;
    end;
  end;
  { 兜底：环里的元素按 FOrder 补在末尾，保证活元素一个都不丢 }
  for i := 0 to High(FOrder) do
  begin
    slot := FOrder[i];
    if (slot >= 1) and (slot <= rows) and (not visited[slot]) and SlotAlive(slot) then
    begin
      visited[slot] := True;
      n := Length(Result);
      SetLength(Result, n + 1);
      Result[n] := slot;
    end;
  end;
  LogTree(Format('BuildDisplayOrder: sort=%s roots=%d nodes=%d',
    [SortNameOf(FSort), Length(roots), Length(Result)]));
end;

procedure TContents.ApplyFilter(AFilter: TContentsFilter; const AWhy: string);
begin
  FFilter := AFilter;
  FNote := '';
  if (TypeCombo <> nil) and (TypeCombo.ItemIndex <> Ord(AFilter))
    and (Ord(AFilter) < TypeCombo.Items.Count) then
  begin
    { 程序化改 ItemIndex 会回调 OnChange，用 FUiReady 挡一下避免重入 }
    FUiReady := False;
    try
      TypeCombo.ItemIndex := Ord(AFilter);
    finally
      FUiReady := True;
    end;
  end;
  SyncFeatureChecks;
  Refresh;
  LogTree(Format('ApplyFilter: %s (%s) hidden=%d', [FilterNameOf(FFilter), AWhy,
    FFilteredOut]));
  { 空 AExtra：状态行本身已经会拼 "filter x (N hidden)"，不要再重复一遍 }
  UpdateStatus('');
end;

procedure TContents.ApplySort(ASort: TContentsSort; const AWhy: string);
begin
  FSort := ASort;
  FNote := '';
  SyncFeatureChecks;
  Refresh;
  LogTree(Format('ApplySort: %s (%s)', [SortNameOf(FSort), AWhy]));
  { 同上：状态行已经有 "sort x" 了 }
  UpdateStatus('');
end;

procedure TContents.ApplyDisplay(const AWhy: string);
begin
  SyncFeatureChecks;
  Refresh;
  LogTree(Format('ApplyDisplay: title=%s type=%s id=%s count=%s (%s)',
    [BoolToStr(FShowTitle, True), BoolToStr(FShowType, True),
     BoolToStr(FShowID, True), BoolToStr(FShowCount, True), AWhy]));
  UpdateStatus(Format('display: title=%s type=%s id=%s count=%s',
    [BoolToStr(FShowTitle, True), BoolToStr(FShowType, True),
     BoolToStr(FShowID, True), BoolToStr(FShowCount, True)]));
end;

procedure TContents.SetFontSize(ASize: Integer; const AWhy: string);
begin
  if FTree = nil then
    Exit;
  if ASize < 7 then
    ASize := 7;
  if ASize > 24 then
    ASize := 24;
  FFontSize := ASize;
  FTree.Font.Size := ASize;
  UpdateStatus(Format('font size %dpt (%s)', [ASize, AWhy]));
  LogTree(Format('SetFontSize: %d (%s)', [ASize, AWhy]));
end;

procedure TContents.MenuFilterClick(Sender: TObject);
begin
  if not (Sender is TMenuItem) then
    Exit;
  ApplyFilter(TContentsFilter(TMenuItem(Sender).Tag), 'menu');
end;

procedure TContents.MenuSortClick(Sender: TObject);
begin
  if not (Sender is TMenuItem) then
    Exit;
  ApplySort(TContentsSort(TMenuItem(Sender).Tag), 'menu');
end;

procedure TContents.MenuDisplayToggleClick(Sender: TObject);
begin
  if not (Sender is TMenuItem) then
    Exit;
  case TMenuItem(Sender).Tag of
    0: FShowTitle := not FShowTitle;
    1: FShowType := not FShowType;
    2: FShowID := not FShowID;
    3: FShowCount := not FShowCount;
  end;
  ApplyDisplay('menu');
end;

procedure TContents.MenuFontUpClick(Sender: TObject);
begin
  SetFontSize(FFontSize + 1, 'Display > Font size +');
end;

procedure TContents.MenuFontDownClick(Sender: TObject);
begin
  SetFontSize(FFontSize - 1, 'Display > Font size -');
end;

procedure TContents.MenuExpandLevelClick(Sender: TObject);
var
  n: TTreeNode;
begin
  if FTree = nil then
    Exit;
  FTree.Items.BeginUpdate;
  try
    FTree.FullCollapse;
    n := FTree.Items.GetFirstNode;
    while n <> nil do
    begin
      if n.Level = 0 then
        n.Expand(False);
      n := n.GetNext;
    end;
  finally
    FTree.Items.EndUpdate;
  end;
  UpdateStatus('expanded one level');
end;

function TContents.SelectedSlots: TIntArray;
var
  arr: TIntArray;
  i, slot: Integer;
  node: TTreeNode;

  procedure AddSlot(ASlot: Integer);
  var
    k: Integer;
  begin
    for k := 0 to High(arr) do
      if arr[k] = ASlot then
        Exit;
    SetLength(arr, Length(arr) + 1);
    arr[High(arr)] := ASlot;
  end;

begin
  arr := nil;
  if FTree = nil then
    Exit(nil);
  if FTree.MultiSelect then
    for i := 0 to Integer(FTree.SelectionCount) - 1 do
    begin
      node := FTree.Selections[i];
      if node = nil then
        Continue;
      slot := PtrInt(node.Data);
      if slot >= 1 then
        AddSlot(slot);
    end;
  if Length(arr) = 0 then
  begin
    slot := SelectedSlot;
    if slot >= 1 then
      AddSlot(slot);
  end;
  Result := arr;
end;

procedure TContents.SelectSlots(const ASlots: TIntArray);
var
  nodes: array of TTreeNode;
  i: Integer;
  node: TTreeNode;
begin
  if FTree = nil then
    Exit;
  SetLength(nodes, 0);
  for i := 0 to High(ASlots) do
  begin
    node := NodeForSlot(ASlots[i]);
    if node = nil then
      Continue;
    SetLength(nodes, Length(nodes) + 1);
    nodes[High(nodes)] := node;
    if node.Parent <> nil then
      node.Parent.Expand(True);
  end;
  if Length(nodes) = 0 then
    Exit;
  FSyncing := True;
  try
    FTree.Select(nodes);
    nodes[0].MakeVisible;
  finally
    FSyncing := False;
  end;
  UpdateStatus(Format('selected %d node(s)', [Length(nodes)]));
end;

procedure TContents.MenuSelectAllClick(Sender: TObject);
var
  nodes: array of TTreeNode;
  n: TTreeNode;
  i: Integer;
begin
  if FTree = nil then
    Exit;
  SetLength(nodes, FTree.Items.Count);
  i := 0;
  n := FTree.Items.GetFirstNode;
  while n <> nil do
  begin
    nodes[i] := n;
    Inc(i);
    n := n.GetNext;
  end;
  SetLength(nodes, i);
  if i = 0 then
    Exit;
  FSyncing := True;
  try
    FTree.Select(nodes);
    nodes[0].MakeVisible;
  finally
    FSyncing := False;
  end;
  UpdateStatus(Format('selected all %d node(s)', [i]));
  LogTree(Format('MenuSelectAll: %d node(s)', [i]));
end;

procedure TContents.MenuInvertSelectionClick(Sender: TObject);
var
  nodes: array of TTreeNode;
  n: TTreeNode;
  i: Integer;
begin
  if FTree = nil then
    Exit;
  SetLength(nodes, FTree.Items.Count);
  i := 0;
  n := FTree.Items.GetFirstNode;
  while n <> nil do
  begin
    if not n.Selected then
    begin
      nodes[i] := n;
      Inc(i);
    end;
    n := n.GetNext;
  end;
  SetLength(nodes, i);
  FSyncing := True;
  try
    if i > 0 then
    begin
      FTree.Select(nodes);
      nodes[0].MakeVisible;
    end
    else
      FTree.ClearSelection;
  finally
    FSyncing := False;
  end;
  UpdateStatus(Format('inverted selection: %d node(s) selected', [i]));
  LogTree(Format('MenuInvertSelection: %d node(s)', [i]));
end;

{ ---------------------------------------------------------- 批量操作 ------ }

{ 批量删除：深者优先。先删后代，父元素随后就成了叶子，DeleteElement 才肯删；
  顺序反了的话父元素会被"有子元素"拒掉。有未选中子元素的父元素走
  DeleteSubtree（整条分支一起删），撤销日志会把它们都记下来，Tree > Undo
  last delete 能恢复。 }
function TContents.DoBatchDelete(const ASlots: TIntArray): Integer;
var
  order: TIntArray;
  i, j, slot, parentOf: Integer;
  res: TSMDeleteResult;
  ok: Boolean;
begin
  Result := 0;
  if (FCollection = nil) or (Length(ASlots) = 0) then
    Exit;
  order := Copy(ASlots, 0, Length(ASlots));
  for i := 1 to High(order) do
  begin
    j := i;
    while (j > 0) and (SlotDepth(order[j - 1]) < SlotDepth(order[j])) do
    begin
      slot := order[j - 1];
      order[j - 1] := order[j];
      order[j] := slot;
      Dec(j);
    end;
  end;
  parentOf := 0;
  for i := 0 to High(order) do
  begin
    slot := order[i];
    if not SlotAlive(slot) then
      Continue;
    if FConts[slot - 1].Parent > 0 then
      parentOf := FConts[slot - 1].Parent;
    if ChildCountOfSlot(slot) > 0 then
      ok := DeleteSubtree(FCollection, slot, res)
    else
      ok := DeleteElement(FCollection, slot, res);
    if ok then
    begin
      Inc(Result);
      LogTree(Format('DoBatchDelete: slot=%d -> %s', [slot, res.Message]));
    end
    else
      LogTree(Format('DoBatchDelete: slot=%d FAILED: %s', [slot, res.Message]));
  end;
  Refresh;
  if (parentOf >= 1) and SlotAlive(parentOf) then
  begin
    SelectSlotInTree(parentOf, False);
    if ElWind <> nil then
    begin
      try
        ElWind.ShowElement(parentOf);
      except
        on E: Exception do
          LogTree('DoBatchDelete: ShowElement raised: ' + E.Message);
      end;
      { 把"看过"的槽位记下来，下一 tick 的同步就不会再把状态行刷掉 }
      FLastSlot := parentOf;
    end;
  end;
  UpdateStatus(Format('batch delete: %d of %d selected element(s) removed',
    [Result, Length(ASlots)]));
  LogTree(Format('DoBatchDelete: %d/%d, undoDepth=%d',
    [Result, Length(ASlots), UndoDepth(FCollection)]));
end;

{ 批量移动：全部挂成目标父元素的最后一个子元素。跳过目标自己、以及
  "目标在它自己子树里"的那些（MoveElement 也会拒绝，这里先算出来好记日志）。 }
function TContents.DoBatchMove(const ASlots: TIntArray; AParent: Integer): Integer;
var
  i, slot, cur, guard: Integer;
  msg: string;
  badParent: Boolean;
begin
  Result := 0;
  if FCollection = nil then
    Exit;
  if (AParent < 1) or (AParent > Length(FConts)) or (not SlotAlive(AParent)) then
  begin
    LogTree('DoBatchMove: invalid parent slot ' + IntToStr(AParent));
    UpdateStatus('batch move: invalid parent slot');
    Exit;
  end;
  for i := 0 to High(ASlots) do
  begin
    slot := ASlots[i];
    if (slot < 1) or (not SlotAlive(slot)) or (slot = AParent) then
      Continue;
    badParent := False;
    cur := AParent;
    guard := 0;
    while (cur >= 1) and (cur <= Length(FConts)) and (guard <= Length(FConts)) do
    begin
      if cur = slot then
      begin
        badParent := True;
        Break;
      end;
      cur := FConts[cur - 1].Parent;
      Inc(guard);
    end;
    if badParent then
    begin
      LogTree(Format('DoBatchMove: skip slot %d (parent %d is inside its subtree)',
        [slot, AParent]));
      Continue;
    end;
    if MoveElement(FCollection, slot, AParent, 0, msg) then
      Inc(Result)
    else
      LogTree(Format('DoBatchMove: slot=%d parent=%d FAILED: %s',
        [slot, AParent, msg]));
  end;
  Refresh;
  if SlotAlive(AParent) then
  begin
    SelectSlotInTree(AParent, True);
    if ElWind <> nil then
    begin
      try
        ElWind.ShowElement(AParent);
      except
        on E: Exception do
          LogTree('DoBatchMove: ShowElement raised: ' + E.Message);
      end;
      FLastSlot := AParent;
    end;
  end;
  UpdateStatus(Format('batch move: %d element(s) moved under slot %d',
    [Result, AParent]));
  LogTree(Format('DoBatchMove: %d/%d -> parent %d', [Result, Length(ASlots), AParent]));
end;

{ 模板名 -> 0 基下标。先认成员号，再按名字（不区分大小写），最后按子串。 }
function TContents.TemplateIndexOf(const AName: string): Integer;
var
  tpls: TSMTemplates;
  i, n: Integer;
  t: string;
begin
  Result := -1;
  if FCollection = nil then
    Exit;
  tpls := ReadTemplates(FCollection);
  if Length(tpls) = 0 then
    Exit;
  t := Trim(AName);
  if t = '' then
    Exit;
  n := StrToIntDef(t, -1);
  for i := 0 to High(tpls) do
    if (n >= 1) and (tpls[i].Member = n) then
      Exit(i);
  for i := 0 to High(tpls) do
    if SameText(PoolToUi(tpls[i].Name), t) then
      Exit(i);
  for i := 0 to High(tpls) do
    if Pos(LowerCase(t), LowerCase(PoolToUi(tpls[i].Name))) > 0 then
      Exit(i);
end;

function TContents.DoBatchTemplate(const ASlots: TIntArray; const AName: string): Integer;
var
  idx, i: Integer;
  msg: string;
begin
  Result := 0;
  if FCollection = nil then
    Exit;
  idx := TemplateIndexOf(AName);
  if idx < 0 then
  begin
    LogTree('DoBatchTemplate: template not found: [' + AName + ']');
    UpdateStatus('batch template: template not found');
    Exit;
  end;
  for i := 0 to High(ASlots) do
  begin
    if not SlotAlive(ASlots[i]) then
      Continue;
    if ApplyTemplate(FCollection, ASlots[i], idx, msg) then
      Inc(Result)
    else
      LogTree(Format('DoBatchTemplate: slot=%d FAILED: %s', [ASlots[i], msg]));
  end;
  Refresh;
  { Refresh 会重建树、丢掉多选：这里把选中的元素重新选上，截图/日志里
    能直接看到"这批元素被应用了模板"。 }
  SelectSlots(ASlots);
  if ElWind <> nil then
    FLastSlot := ElWind.CurrentSlot;
  UpdateStatus(Format('batch template [%s]: %d of %d element(s)', [AName,
    Result, Length(ASlots)]));
  LogTree(Format('DoBatchTemplate: %s idx=%d %d/%d', [AName, idx, Result,
    Length(ASlots)]));
end;

procedure TContents.MenuBatchDeleteClick(Sender: TObject);
var
  slots: TIntArray;
  n: Integer;
begin
  slots := SelectedSlots;
  if Length(slots) = 0 then
  begin
    MessageDlg('Batch delete', 'Select one or more elements in the tree first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Batch delete',
    Format('Delete %d selected element(s)?', [Length(slots)]) + LineEnding +
    LineEnding +
    'Elements are removed deepest-first. A branch whose children are not selected ' +
    'is removed as a whole (DeleteSubtree).' + LineEnding + LineEnding +
    'Everything is recorded in info\' + SM_UNDO_FILE +
    ' and can be restored with Tree > Undo last delete.',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  n := DoBatchDelete(slots);
  MessageDlg('Batch delete', Format('%d element(s) removed.', [n]),
    mtInformation, [mbOK], 0);
end;

procedure TContents.MenuBatchMoveClick(Sender: TObject);
var
  slots: TIntArray;
  s: string;
  parentSlot: Integer;
begin
  slots := SelectedSlots;
  if Length(slots) = 0 then
  begin
    MessageDlg('Batch move', 'Select one or more elements in the tree first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  s := '';
  if (SelectedSlot >= 1) and (FConts[SelectedSlot - 1].Parent > 0) then
    s := IntToStr(FConts[SelectedSlot - 1].Parent);
  if not InputQuery('Batch move',
    Format('Move %d selected element(s) under parent slot:', [Length(slots)]), s) then
    Exit;
  parentSlot := StrToIntDef(Trim(s), 0);
  if parentSlot < 1 then
  begin
    MessageDlg('Batch move', 'The parent slot must be >= 1.', mtInformation, [mbOK], 0);
    Exit;
  end;
  MessageDlg('Batch move',
    Format('%d element(s) moved under slot %d.', [DoBatchMove(slots, parentSlot), parentSlot]),
    mtInformation, [mbOK], 0);
end;

procedure TContents.MenuBatchTemplateClick(Sender: TObject);
var
  slots: TIntArray;
  tpls: TSMTemplates;
  i, n: Integer;
  hintText, s, defName: string;
begin
  if FCollection = nil then
  begin
    MessageDlg('Apply template', 'No collection open.', mtInformation, [mbOK], 0);
    Exit;
  end;
  slots := SelectedSlots;
  if Length(slots) = 0 then
  begin
    MessageDlg('Apply template', 'Select one or more elements in the tree first.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  tpls := ReadTemplates(FCollection);
  hintText := '';
  for i := 0 to High(tpls) do
    hintText := hintText + '  ' + IntToStr(tpls[i].Member) + ' = ' +
      PoolToUi(tpls[i].Name) + LineEnding;
  if hintText = '' then
    hintText := '  (this collection has no templates)' + LineEnding;
  defName := '';
  if Length(tpls) > 0 then
    defName := PoolToUi(tpls[0].Name);
  s := defName;
  if not InputQuery('Batch apply template',
    Format('Apply a template to %d selected element(s).' + LineEnding + LineEnding +
    'Templates:' + LineEnding + '%s' + LineEnding +
    'Template name or member number:', [Length(slots), hintText]), s) then
    Exit;
  if Trim(s) = '' then
    Exit;
  n := DoBatchTemplate(slots, s);
  MessageDlg('Batch apply template',
    Format('%d of %d element(s) now use template [%s].', [n, Length(slots), s]),
    mtInformation, [mbOK], 0);
end;

{ ---------------------------------------------------------------- 导出 ---- }

function TContents.ReportsPath(const AName: string): string;
var
  d: string;
begin
  d := RootFile('reports');
  if not DirectoryExists(d) then
    ForceDirectories(d);
  Result := IncludeTrailingPathDelimiter(d) + AName;
end;

{ 直接写 UTF-8 字节：LCL 的 string 本身就是 UTF-8，不经 TStringList 的编码
  猜测，中文才不会变成 "?"。文本文件带 BOM（记事本直接认），HTML 不带
  BOM 但写了 <meta charset="utf-8">。 }
function TContents.WriteUtf8File(const APath, AText: string; AWithBom: Boolean): Boolean;
var
  fs: TFileStream;
  raw: RawByteString;
  b: TBytes;
  off, n: Integer;
begin
  Result := False;
  try
    raw := AText;
    n := Length(raw);
    off := 0;
    if AWithBom then
      off := 3;
    SetLength(b, n + off);
    if AWithBom then
    begin
      b[0] := $EF;
      b[1] := $BB;
      b[2] := $BF;
    end;
    if n > 0 then
      Move(raw[1], b[off], n);
    ForceDirectories(ExtractFileDir(APath));
    fs := TFileStream.Create(APath, fmCreate);
    try
      if Length(b) > 0 then
        fs.WriteBuffer(b[0], Length(b));
    finally
      fs.Free;
    end;
    Result := True;
  except
    on E: Exception do
      LogTree('WriteUtf8File(' + APath + ') failed: ' + E.ClassName + ': ' + E.Message);
  end;
end;

{ 树 -> 纯文本大纲。导出的是"当前看到的那棵树"（筛选/排序/展开无关的层级），
  所以导出内容和屏幕一致。 }
function TContents.ExportTreeText(const APath: string): Boolean;
var
  sl: TStringList;
  n: TTreeNode;
  i, slot: Integer;
begin
  Result := False;
  if (FTree = nil) or (FCollection = nil) then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('Contents tree - ' + ExtractFileName(FRoot));
    sl.Add(Format('slots=%d  nodes=%d  filter=%s  sort=%s',
      [Length(FConts), FTree.Items.Count, FilterName, SortName]));
    sl.Add('');
    sl.Add('slot  level  text');
    sl.Add('----  -----  ----');
    i := 0;
    n := FTree.Items.GetFirstNode;
    while n <> nil do
    begin
      slot := PtrInt(n.Data);
      sl.Add(Format('%4d  %5d  %s%s',
        [slot, n.Level, StringOfChar(' ', n.Level * 2), n.Text]));
      Inc(i);
      n := n.GetNext;
    end;
    sl.Add('');
    sl.Add(Format('total %d node(s)', [i]));
    Result := WriteUtf8File(APath, sl.Text, True);
  finally
    sl.Free;
  end;
  LogTree(Format('ExportTreeText: %s ok=%s', [APath, BoolToStr(Result, True)]));
end;

function TContents.ExportTreeHtml(const APath: string): Boolean;
var
  sl: TStringList;
  n: TTreeNode;
  i, slot: Integer;
begin
  Result := False;
  if (FTree = nil) or (FCollection = nil) then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('<!DOCTYPE html>');
    sl.Add('<html><head><meta charset="utf-8">');
    sl.Add('<title>Contents - ' + HtmlOf(ExtractFileName(FRoot)) + '</title>');
    sl.Add('<style>');
    sl.Add('body{font-family:"Segoe UI",Arial,sans-serif;font-size:13px;margin:16px;color:#222}');
    sl.Add('h1{font-size:18px;margin:0 0 4px 0}');
    sl.Add('.meta{color:#777;font-size:12px;margin-bottom:12px}');
    sl.Add('.n{white-space:pre;line-height:1.55}');
    sl.Add('.slot{color:#999;font-size:11px}');
    sl.Add('</style></head><body>');
    sl.Add('<h1>Contents tree - ' + HtmlOf(ExtractFileName(FRoot)) + '</h1>');
    sl.Add('<div class="meta">slots=' + IntToStr(Length(FConts)) + ' nodes=' +
      IntToStr(FTree.Items.Count) + ' filter=' + HtmlOf(FilterName) +
      ' sort=' + HtmlOf(SortName) + '</div>');
    i := 0;
    n := FTree.Items.GetFirstNode;
    while n <> nil do
    begin
      slot := PtrInt(n.Data);
      sl.Add(Format('<div class="n" style="padding-left:%dpx">' +
        '<span class="slot">[%d]</span> %s</div>',
        [n.Level * 18, slot, HtmlOf(n.Text)]));
      Inc(i);
      n := n.GetNext;
    end;
    sl.Add('<div class="meta">total ' + IntToStr(i) + ' node(s)</div>');
    sl.Add('</body></html>');
    Result := WriteUtf8File(APath, sl.Text, False);
  finally
    sl.Free;
  end;
  LogTree(Format('ExportTreeHtml: %s ok=%s', [APath, BoolToStr(Result, True)]));
end;

{ 元素列表：一行一个可见元素，列与 Browser 的统计口径一致
  （type / titleId / reps / interval / ordinal / 直接子数 / 子孙数）。 }
function TContents.ExportElementList(const APath: string): Boolean;
var
  sl: TStringList;
  n: TTreeNode;
  slot, i: Integer;
  title: string;
begin
  Result := False;
  if (FTree = nil) or (FCollection = nil) then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('slot'#9'type'#9'titleId'#9'reps'#9'interval'#9'ordinal'#9'children'#9'descendants'#9'title');
    i := 0;
    n := FTree.Items.GetFirstNode;
    while n <> nil do
    begin
      slot := PtrInt(n.Data);
      if (slot >= 1) and (slot <= Length(FElems)) then
      begin
        title := TitleForSlot(slot);
        title := StringReplace(title, #9, ' ', [rfReplaceAll]);
        title := StringReplace(title, #13, ' ', [rfReplaceAll]);
        title := StringReplace(title, #10, ' ', [rfReplaceAll]);
        sl.Add(Format('%d'#9'%s'#9'%d'#9'%d'#9'%s'#9'%s'#9'%d'#9'%d'#9'%s',
          [slot, TypeNameOf(FElems[slot - 1].ElementType),
           FElems[slot - 1].TitleId, SlotReps(slot),
           FormatFloat('0.##', SlotInterval(slot)),
           FormatFloat('0.###', SlotOrdinal(slot)),
           ChildCountOfSlot(slot), DescendantCountOf(FConts, slot), title]));
      end;
      Inc(i);
      n := n.GetNext;
    end;
    sl.Insert(0, Format('# %s : %d element(s), filter=%s, sort=%s',
      [ExtractFileName(FRoot), i, FilterName, SortName]));
    Result := WriteUtf8File(APath, sl.Text, True);
  finally
    sl.Free;
  end;
  LogTree(Format('ExportElementList: %s ok=%s', [APath, BoolToStr(Result, True)]));
end;

procedure TContents.MenuExportTextClick(Sender: TObject);
var
  p: string;
begin
  p := ReportsPath('contents_tree.txt');
  if ExportTreeText(p) then
  begin
    UpdateStatus('exported text: ' + p);
    MessageDlg('Export tree as text', 'Tree written to' + LineEnding + p,
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Export tree as text', 'Nothing exported (open a collection first).',
      mtError, [mbOK], 0);
end;

procedure TContents.MenuExportHtmlClick(Sender: TObject);
var
  p: string;
begin
  p := ReportsPath('contents_tree.html');
  if ExportTreeHtml(p) then
  begin
    UpdateStatus('exported HTML: ' + p);
    MessageDlg('Export tree as HTML', 'Tree written to' + LineEnding + p,
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Export tree as HTML', 'Nothing exported (open a collection first).',
      mtError, [mbOK], 0);
end;

procedure TContents.MenuExportListClick(Sender: TObject);
var
  p: string;
begin
  p := ReportsPath('element_list.tsv');
  if ExportElementList(p) then
  begin
    UpdateStatus('exported element list: ' + p);
    MessageDlg('Export element list', 'Element list written to' + LineEnding + p,
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Export element list', 'Nothing exported (open a collection first).',
      mtError, [mbOK], 0);
end;

{ ------------------------------------------------- 自动化（截图/回归用） --- }

procedure TContents.TreeMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
  { Tools > Auto-scroll：鼠标离上/下边缘 20px 以内就定方向，ScrollTimer 滚。 }
  FScrollDir := 0;
  if (FTree = nil) or (not FAutoScrollOn) then
    Exit;
  if AY < 20 then
    FScrollDir := -1
  else if AY > FTree.ClientHeight - 20 then
    FScrollDir := 1;
end;

procedure TContents.RunFeatureAutoOp;
var
  slots: TIntArray;
  rest, s, verb: string;
  n, parentSlot, i: Integer;
begin
  if FAutoFilter <> '' then
    ApplyFilter(FilterByName(FAutoFilter), 'auto');
  if FAutoSort <> '' then
    ApplySort(SortByName(FAutoSort), 'auto');
  if FAutoDisplay <> '' then
  begin
    rest := LowerCase(FAutoDisplay);
    if (rest = 'all') or (rest = 'default') then
    begin
      FShowTitle := True;
      FShowType := True;
      FShowID := True;
      FShowCount := False;
    end
    else
    begin
      FShowTitle := Pos('title', rest) > 0;
      FShowType := Pos('type', rest) > 0;
      FShowID := Pos('id', rest) > 0;
      FShowCount := Pos('count', rest) > 0;
    end;
    ApplyDisplay('auto');
  end;

  { --contents-select=2,3,4：把树里的这些槽位选中（多选） }
  if FAutoSelect <> '' then
  begin
    slots := nil;
    rest := FAutoSelect;
    while rest <> '' do
    begin
      SplitFirst(rest, s);
      n := StrToIntDef(Trim(s), 0);
      if (n >= 1) and (NodeForSlot(n) <> nil) then
      begin
        SetLength(slots, Length(slots) + 1);
        slots[High(slots)] := n;
      end
      else if Trim(s) <> '' then
        LogTree('auto-select: no node for slot ' + Trim(s));
    end;
    SelectSlots(slots);
    LogTree(Format('auto-select: %d slot(s)', [Length(slots)]));
  end;

  { --contents-batch=delete：删掉当前选中的；move:PARENT；template:NAME }
  if FAutoBatch <> '' then
  begin
    rest := FAutoBatch;
    { --contents-batch=delete / move:PARENT / template:NAME —— 用冒号分隔，
      没有冒号时整串当动词（delete） }
    i := Pos(':', rest);
    if i > 0 then
    begin
      verb := Copy(rest, 1, i - 1);
      rest := Copy(rest, i + 1, MaxInt);
    end
    else
    begin
      verb := rest;
      rest := '';
    end;
    verb := LowerCase(Trim(verb));
    if verb = 'delete' then
    begin
      slots := SelectedSlots;
      n := DoBatchDelete(slots);
      LogTree(Format('auto-batch delete: %d/%d', [n, Length(slots)]));
    end
    else if verb = 'move' then
    begin
      parentSlot := StrToIntDef(Trim(rest), 0);
      slots := SelectedSlots;
      n := DoBatchMove(slots, parentSlot);
      LogTree(Format('auto-batch move: %d/%d -> %d', [n, Length(slots), parentSlot]));
    end
    else if verb = 'template' then
    begin
      slots := SelectedSlots;
      n := DoBatchTemplate(slots, Trim(rest));
      LogTree(Format('auto-batch template [%s]: %d/%d', [Trim(rest), n, Length(slots)]));
    end
    else
      LogTree('auto-batch: unknown verb [' + verb + ']');
  end;

  { --contents-export=txt|html|list|all }
  if FAutoExport <> '' then
  begin
    s := LowerCase(Trim(FAutoExport));
    if (s = 'txt') or (s = 'text') or (s = 'all') then
      ExportTreeText(ReportsPath('contents_tree.txt'));
    if (s = 'html') or (s = 'all') then
      ExportTreeHtml(ReportsPath('contents_tree.html'));
    if (s = 'list') or (s = 'tsv') or (s = 'all') then
      ExportElementList(ReportsPath('element_list.tsv'));
    UpdateStatus('export done: ' + s);
  end;
end;

procedure TContents.TreeUserClick(Sender: TObject);
begin
  { 用户真的用鼠标点了树：上一次操作（批量删除/恢复/导出…）的说明到此为止。 }
  FNote := '';
  UpdateStatus('');
  LogTree('TreeUserClick: note cleared');
end;

initialization
  if GetClass('TContents') = nil then
    RegisterClass(TContents);

end.

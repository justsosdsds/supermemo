unit uContents;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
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
    { --- 写盘 --- }
    function AddChildElement(AParentSlot: Integer; AType: Byte;
      const ATitle: string; out ANewSlot: Integer; out AMsg: string): Boolean;
    function RenameElement(ASlot: Integer; const ANewTitle: string;
      out AMsg: string): Boolean;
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
  uElWind, smnav, smwrite, smtextreg, smextract, smsettings, LazUTF8,
  LConvEncoding, IniFiles;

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
  typ, id: Integer;
  t: string;
begin
  typ := 0;
  id := 0;
  t := '';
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
  Result := Format('%s #%d  %s', [TypeNameOf(Byte(typ)), id, t]);
end;

procedure TContents.LoadTree;
var
  i, slot, parentSlot: Integer;
  node, parentNode: TTreeNode;
  nodes: array of TTreeNode;
  cap: Integer;
begin
  if FTree = nil then
    Exit;
  FSyncing := True;
  FTree.Items.BeginUpdate;
  try
    FTree.Items.Clear;
    if FCollection = nil then
    begin
      FTree.Items.Add(nil, '(no collection loaded - right-click > Tree > Open collection...)');
      Exit;
    end;
    cap := Length(FOrder);
    if Length(FConts) > cap then
      cap := Length(FConts);
    SetLength(nodes, cap + 1);
    for i := 0 to High(FOrder) do
    begin
      slot := FOrder[i];
      if (slot < 1) or (slot > Length(FConts)) then
        Continue;
      if slot > Length(FElems) then
        Continue;
      { 过滤空槽：TitleId = -1 }
      if FElems[slot - 1].TitleId = -1 then
        Continue;
      parentSlot := FConts[slot - 1].Parent;
      parentNode := nil;
      if (parentSlot >= 1) and (parentSlot <= High(nodes)) then
        parentNode := nodes[parentSlot];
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
  sel: Integer;
begin
  if FCollection = nil then
  begin
    LoadTree;
    Exit;
  end;
  sel := SelectedSlot;
  ReloadData;
  LoadTree;
  if sel >= 1 then
    SelectSlotInTree(sel, False);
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
  if AExtra <> '' then
    s := s + ' : ' + AExtra;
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
    if (FAutoAdd <> '') or (FAutoRename <> '') then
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
    if not VerifyContents(contsBefore, detail) then
      errsOld := CountVerifyErrors(detail);
    detail.Clear;
    errsNew := 0;
    if not VerifyContents(conts, detail) then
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

procedure TContents.DeleteDialog;
var
  slot: Integer;
  what: string;
begin
  slot := SelectedSlot;
  if slot < 1 then
  begin
    MessageDlg('Delete', 'Select the element to delete first.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  what := NodeTextFor(slot);
  if MessageDlg('Delete element',
    'Delete this element and its branch?' + LineEnding + LineEnding + what +
    LineEnding + LineEnding +
    'The removal itself (detach from contents.dat + clear the ElementInfo record) ' +
    'lives in smelementops, which is not reconstructed yet.',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  MessageDlg('Not implemented yet',
    'Delete is wired to this tree entry point, but the element-removal unit ' +
    '(smelementops) still has to be written.' + LineEnding + LineEnding +
    'Nothing was written to the collection.', mtInformation, [mbOK], 0);
  LogTree('delete requested for slot ' + IntToStr(slot) + ' (not implemented)');
end;

procedure TContents.AcceptClick(Sender: TObject);
begin
  DispatchAction(Sender, 'AcceptClick');
end;

procedure TContents.Children1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Children1Click');
end;

procedure TContents.CollapseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CollapseClick');
end;

procedure TContents.CommitClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CommitClick');
end;

procedure TContents.DeleteClick(Sender: TObject);
begin
  { Delete：确认后走元素删除。删除逻辑（从 contents.dat 摘链 + 清 ElementInfo
    记录）在 smelementops 里，那个单元还没写出来，所以先按约定弹"尚未实现"。 }
  DeleteDialog;
end;

procedure TContents.DismissClick(Sender: TObject);
begin
  DispatchAction(Sender, 'DismissClick');
end;

procedure TContents.Done1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Done1Click');
end;

procedure TContents.EscapeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'EscapeClick');
end;

procedure TContents.ExportSourceCodeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ExportSourceCodeClick');
end;

procedure TContents.FindClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FindClick');
end;

procedure TContents.Findnext1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Findnext1Click');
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
  DispatchAction(Sender, 'FormKeyDown');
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
begin
  DispatchAction(Sender, 'Goto1Click');
end;

procedure TContents.InfoButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'InfoButtonClick');
end;

procedure TContents.InvCountBurden1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvCountBurden1Click');
end;

procedure TContents.InvDone1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvDone1Click');
end;

procedure TContents.InvElParams1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvElParams1Click');
end;

procedure TContents.InvExecuterepetition1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvExecuterepetition1Click');
end;

procedure TContents.InvPostpone1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPostpone1Click');
end;

procedure TContents.InvPriority1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPriority1Click');
end;

procedure TContents.InvReviewall1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvReviewall1Click');
end;

procedure TContents.ItemClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ItemClick');
end;

procedure TContents.LearnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'LearnClick');
end;

procedure TContents.Linkmember1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Linkmember1Click');
end;

procedure TContents.MIAddAllToOutstandingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddAllToOutstandingClick');
end;

procedure TContents.MIAddElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddElementClick');
end;

procedure TContents.MIAddItemClick(Sender: TObject);
begin
  { New > Item：在选中元素下建子卡片 }
  AddChildDialog(1);
end;

procedure TContents.MIAddTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddTemplateClick');
end;

procedure TContents.MIAddToDrillClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddToDrillClick');
end;

procedure TContents.MIAddToOutstandingClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddToOutstandingClick');
end;

procedure TContents.MIAddTopicClick(Sender: TObject);
begin
  { New > Topic：在选中元素下建子主题（写 ElementInfo + contents + 文本池） }
  AddChildDialog(0);
end;

procedure TContents.MIAdvanceAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAdvanceAllClick');
end;

procedure TContents.MIAdvanceItemsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAdvanceItemsClick');
end;

procedure TContents.MIAdvanceTopicsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAdvanceTopicsClick');
end;

procedure TContents.MIApplyTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIApplyTemplateClick');
end;

procedure TContents.MIArrangeFoldersClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIArrangeFoldersClick');
end;

procedure TContents.MIAutoScrollClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAutoScrollClick');
end;

procedure TContents.MIBlendOrdinalsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBlendOrdinalsClick');
end;

procedure TContents.MIBrowseSelectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBrowseSelectionClick');
end;

procedure TContents.MICloseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICloseClick');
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
begin
  DispatchAction(Sender, 'MIConvertToConceptClick');
end;

procedure TContents.MICopyClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICopyClick');
end;

procedure TContents.MIDecreaseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDecreaseClick');
end;

procedure TContents.MIDefaultForgettingIndexClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDefaultForgettingIndexClick');
end;

procedure TContents.MIDeleteReferenceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteReferenceClick');
end;

procedure TContents.MIDetachTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDetachTemplateClick');
end;

procedure TContents.MIDiluteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDiluteClick');
end;

procedure TContents.MIDismissElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDismissElementClick');
end;

procedure TContents.MIDuplicateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDuplicateClick');
end;

procedure TContents.MIExportAllTextsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportAllTextsClick');
end;

procedure TContents.MIExportDocument1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportDocument1Click');
end;

procedure TContents.MIExportDocumentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportDocumentClick');
end;

procedure TContents.MIExportHTMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportHTMLClick');
end;

procedure TContents.MIExportLearningClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportLearningClick');
end;

procedure TContents.MIExportQAClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportQAClick');
end;

procedure TContents.MIExportXMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportXMLClick');
end;

procedure TContents.MIFirstChildClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFirstChildClick');
end;

procedure TContents.MIFolderClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFolderClick');
end;

procedure TContents.MIFontClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFontClick');
end;

procedure TContents.MIForceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIForceClick');
end;

procedure TContents.MIGotoParentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGotoParentClick');
end;

procedure TContents.MIImposeTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImposeTemplateClick');
end;

procedure TContents.MIIncreasePriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIIncreasePriorityClick');
end;

procedure TContents.MIInsertElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertElementClick');
end;

procedure TContents.MIInsertPicturesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInsertPicturesClick');
end;

procedure TContents.MILastChildClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MILastChildClick');
end;

procedure TContents.MILearn2Click(Sender: TObject);
begin
  DispatchAction(Sender, 'MILearn2Click');
end;

procedure TContents.MIMakeConceptsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMakeConceptsClick');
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
begin
  DispatchAction(Sender, 'MIModifyAFactorClick');
end;

procedure TContents.MIModifyOrdinalClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIModifyOrdinalClick');
end;

procedure TContents.MIMoveElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMoveElementClick');
end;

procedure TContents.MIMoveToBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMoveToBranchClick');
end;

procedure TContents.MIMoveToCategoryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMoveToCategoryClick');
end;

procedure TContents.MINameNodeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MINameNodeClick');
end;

procedure TContents.MIPasteClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPasteClick');
end;

procedure TContents.MIPostponeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPostponeClick');
end;

procedure TContents.MIProcessBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIProcessBranchClick');
end;

procedure TContents.MIRegroupInFoldersClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRegroupInFoldersClick');
end;

procedure TContents.MIRenameClick(Sender: TObject);
begin
  { Rename：写一条新标题文本，把元素记录的 titleTextId 指过去 }
  RenameDialog;
end;

procedure TContents.MIReplaceTemplateClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIReplaceTemplateClick');
end;

procedure TContents.MIRescheduleClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRescheduleClick');
end;

procedure TContents.MIResetHistoryClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIResetHistoryClick');
end;

procedure TContents.MIReviewTopicsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIReviewTopicsClick');
end;

procedure TContents.MISaveAsSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveAsSubsetClick');
end;

procedure TContents.MISaveClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISaveClick');
end;

procedure TContents.MISearchBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISearchBranchClick');
end;

procedure TContents.MISetAFactorClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetAFactorClick');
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
begin
  DispatchAction(Sender, 'MISetOrdinalClick');
end;

procedure TContents.MISetPositionOrdinalClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetPositionOrdinalClick');
end;

procedure TContents.MISetReferenceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetReferenceClick');
end;

procedure TContents.MISetTitleClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISetTitleClick');
end;

procedure TContents.MISortedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortedClick');
end;

procedure TContents.MISpreadOrdinalsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISpreadOrdinalsClick');
end;

procedure TContents.MISpreadPriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISpreadPriorityClick');
end;

procedure TContents.MIStatisticsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIStatisticsClick');
end;

procedure TContents.MITransferClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MITransferClick');
end;

procedure TContents.MIViewAsMapClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIViewAsMapClick');
end;

procedure TContents.MIViewBranchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIViewBranchClick');
end;

procedure TContents.MIViewDescendantsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIViewDescendantsClick');
end;

procedure TContents.MIViewElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIViewElementClick');
end;

procedure TContents.Modify1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Modify1Click');
end;

procedure TContents.PopupMenu1Popup(Sender: TObject);
begin
  DispatchAction(Sender, 'PopupMenu1Popup');
end;

procedure TContents.PostponeBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PostponeBtnClick');
end;

procedure TContents.ProcessElementsButtonsMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TContents.QAtextfile1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'QAtextfile1Click');
end;

procedure TContents.RandomTestClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RandomTestClick');
end;

procedure TContents.RepetitionHistory1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'RepetitionHistory1Click');
end;

procedure TContents.ResetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ResetClick');
end;

procedure TContents.RootBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RootBtnClick');
end;

procedure TContents.ScrollTimerTimer(Sender: TObject);
begin
end;

procedure TContents.SelectTheElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SelectTheElementClick');
end;

procedure TContents.SetForgettingIndex1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'SetForgettingIndex1Click');
end;

procedure TContents.Setpendingordinal1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Setpendingordinal1Click');
end;

procedure TContents.ShowAncestors1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'ShowAncestors1Click');
end;

procedure TContents.SplitWithContentsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SplitWithContentsClick');
end;

procedure TContents.SplitWithElementClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SplitWithElementClick');
end;

procedure TContents.SynchClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SynchClick');
end;

procedure TContents.Topic_Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Topic_Click');
end;

procedure TContents.TypeComboChange(Sender: TObject);
begin
  DispatchAction(Sender, 'TypeComboChange');
end;

procedure TContents.UndismissClick(Sender: TObject);
begin
  DispatchAction(Sender, 'UndismissClick');
end;

procedure TContents.ViewBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ViewBtnClick');
end;

procedure TContents.ViewClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ViewClick');
end;

procedure TContents.Webimport1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Webimport1Click');
end;

initialization
  if GetClass('TContents') = nil then
    RegisterClass(TContents);

end.

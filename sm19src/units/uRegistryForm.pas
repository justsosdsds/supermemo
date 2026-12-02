unit uRegistryForm;
{ 注册表编辑器（Template Registry）—— 事件接线。

  这个窗体是 SuperMemo 的注册表编辑器，首要身份是**模板注册表**
  （registry\Template.*），管理集合里的所有模板；副功能是查看其它注册表族
  （Text / Image / Sound / Video）的成员（SwitchRegistry 循环切换）。

  ── 显示哪份数据 ───────────────────────────────────────────────────
    MemberListBox（lbStandard，等宽字体）里逐行显示成员，列固定为
      Name | Member | Type | ComponPos | UseCount
    第 0 行是表头，数据行是 1..N；SelRow = ItemIndex - 1。
    Template 族用 smtemplate.ReadTemplates（跳过 Name='' 的墓碑行）；
    Text 族用 smtextreg.ParseMem；Image/Sound/Video 用 smmedia.ListMedia。

  ── 模板编辑（只改 units/uRegistryForm.pas，底层字节自己写）─────────
    Rename  → Template.rtx 里那条记录「原地拼接」换名字 + Template.mem 里
              所有 rtxOffset/rtxLength 重新对齐（变长名字安全）。
    Delete  → 墓碑：mem 记录 linkType=0、useCount/lstRelated 清 0、
              componPos=-1；rtx 只把「名字字节」填 0x02，**保留记录尾部
              6 字节**（#0 + i32 + byte），这样 smtemplate 的顺序 ParseRtx
              仍然能一条条走下去（比 smmedia 整条填 0x02 更稳，因为模板是
              顺序解析、媒体是按 rtxOffset 随机访问）。
    Copy    → 复制选中模板的组件组到 compon.dat 末尾 + 追加 mem/rtx + ptr
              插入（完全照 smtemplate.SaveAsTemplate 的格式）。
    Geometry→ 就地改模板组件组里某个组件的 Left/Top/Width/Height
              （compon.dat 里定长小端字段，原地覆盖，不挪字节）。

  ── 模板应用（走 D2 已实测的 smtemplate）────────────────────────────
    Accept / Insert → ApplyTemplate：把选中模板应用到某个元素（只改元素 +61
              与 Template.mem/lst，compon.dat 不动）。
    Add          → SaveAsTemplate：把该元素的组件组另存成新模板。
    「目标元素」用输入框问槽位（不引入 uElWind，保持本单元可独立链接/测试）。

  ── 其余事件 ───────────────────────────────────────────────────────
    菜单/按钮里没接的那些保持 DispatchAction（原有行为），窗体生命周期
    事件（FormPaint/FormResize/…）保持静默空实现（不能弹窗，会疯狂刷屏）。

  ── R11-B：右键菜单 42 个 handler 接线 ──────────────────────────────
    「选中」的表示法沿用窗体自带的 TCheckListBox：MemberListBox.Checked[]
    （第 0 行是表头，永远不选中）。排序 / 浏览过滤会重建列表，所以选中的
    成员号另存在 FChecked 里，重建后再回填复选框。

    · 选择类：全选 / 全不选 / 反选 / 按成员号 / 按显示索引 / 按大小 /
      按扩展名（HTML/TXT/BMP/JPG/GIF/EML/RTF/PNG，比的是成员文本）
    · 排序类：默认（成员号）/ 大小（rtxLength 降序）/ 使用次数（useCount 降序）
      —— 只重排列表，不动 registry 文件（.ptr 的字节序是另一个不变量）
    · 浏览/查找：显示全部 / 只显示当前元素的成员 / 只显示选中的会员 /
      Find first / Find next / Find all（查找是大小写无关的子串匹配）
    · 删除：删除未用（useCount=0）/ 删除选中的子集 / 删除全部（双重确认）
      —— 墓碑化全部走 smregistryops.RegTombstone（use=0 off=0 rtxLen 保留
      lst=0、rtx 填 0x02、.ptr 移除成员号）；Template 只填名字字节，
      媒体族走 smmedia.DeleteMedia（还会删 elements 文件、回收槽位）。
    · 导出/导入：导出选中文本 / 导出成员对象文件 / 从文本导入 / 从文件导入
    · 统计/路径：族总字节数 / 成员物理位置 / 复制路径 / 关闭 / 使用分布 /
      字体；MIPlay 用系统默认播放器打开 Sound 成员的文件。

    对话框全部经过本单元的 AskInt/AskText/ConfirmOp/AskSavePath/AskOpenPath：
    交互时就是原来的 InputQuery/MessageDlg，自动化时读
    --auto-silent / --auto-regyes / --auto-regnumbers / --auto-regtext /
    --auto-regfile（与 smrefs 的 --auto-* 同一套约定），自测程序也可以直接
    设置 smregistryops 里的 RegAuto* 全局量。 }
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, Clipbrd, compat, smactions,
  smcollection, smcompon, smtemplate, smtextreg, smmedia, smsettings, smregistryops;

type
  { 视图过滤（MIBrowse* 用）与排序键（MISort* 用）。 }
  TRegViewKind = (rvAll, rvElement, rvSelected);
  TRegSortKind = (rsDefault, rsSize, rsUse);

  { MemberListBox 一行的结构化数据（FRows[SelRow]）。 }
  TRegRow = record
    Member: Integer;      { 成员号（1 基） }
    Name: string;
    ColType: string;      { 组件类型串 / linkType }
    ComponPos: Integer;   { componPos 或文件槽位 }
    UseCount: Integer;
    LstRelated: Integer;  { 引用链头（Template 用） }
    { R11-B：以下四项是四件套里的原始字段，排序/大小/路径/删除都要用。 }
    LinkType: Integer;
    RtxOffset: Integer;
    RtxLength: Integer;
    FileSlot: Integer;
  end;
  TRegRows = array of TRegRow;

  TRegistryForm = class(TForm)
    Splitter1: TSplitter;
    RightPanel: TPanel;
    Splitter2: TSplitter;
    UserListBox: TCheckListBox;
    ButtonPanel: TPanel;
    Insert: TButton;
    Accept: TButton;
    Rename: TButton;
    List: TButton;
    Browse: TButton;
    Add: TButton;
    Go: TButton;
    Button1: TButton;
    PathPanel: TPanel;
    PathLabel: TPanel;
    SlotLabel: TPanel;
    PositLabel: TPanel;
    UserLabel: TPanel;
    IndexLabel: TPanel;
    ComboPanel: TPanel;
    ComboBox1: TComboBox;
    MemberPanel: TPanel;
    MemberListBox: TCheckListBox;
    ScrollPanel: TPanel;
    ScrollBar1: TScrollBar;
    ToolBar1: TToolBar;
    MenuBtn: TToolButton;
    ListButton: TToolButton;
    GoToBtn: TToolButton;
    ViewButton: TToolButton;
    GoNeuralBtn: TToolButton;
    FindButton: TToolButton;
    ReplaceButton: TToolButton;
    SuperSet: TToolButton;
    SubSet: TToolButton;
    CheckBtn: TToolButton;
    UnCheckBtn: TToolButton;
    RandomButton: TToolButton;
    FontButton: TToolButton;
    SwitchRegistry: TToolButton;
    BrowseBtn: TToolButton;
    ImportBtn: TToolButton;
    ModeBtn: TToolButton;
    SaveBtn: TToolButton;
    MediaPlayer1: TMediaPlayer;
    SaveDialog1: TSaveDialog;
    PopupMenu1: TPopupMenu;
    MIGoNeural: TMenuItem;
    MIViewMenu: TMenuItem;
    MIListUsers: TMenuItem;
    MIView: TMenuItem;
    MIGoTo: TMenuItem;
    MIConceptMap: TMenuItem;
    MIViewReference: TMenuItem;
    N7: TMenuItem;
    MIBrowseCurrent: TMenuItem;
    MIBrowseSelected: TMenuItem;
    MIBrowseAll: TMenuItem;
    N12: TMenuItem;
    MIRandomPick: TMenuItem;
    MISelectPosition: TMenuItem;
    N3: TMenuItem;
    MIShowPath: TMenuItem;
    MIPlay: TMenuItem;
    MIUTF8codes: TMenuItem;
    N11: TMenuItem;
    MIClear: TMenuItem;
    MIEditMenu: TMenuItem;
    MIPaste: TMenuItem;
    MIPasteOver: TMenuItem;
    MIOverwrite: TMenuItem;
    N15: TMenuItem;
    MIEditText: TMenuItem;
    MIEditTranslation: TMenuItem;
    MICopyPath: TMenuItem;
    MISearch: TMenuItem;
    MIFindAll: TMenuItem;
    MIFindFirst: TMenuItem;
    MIFindNext: TMenuItem;
    N10: TMenuItem;
    MIReplace: TMenuItem;
    MIApplyFilter: TMenuItem;
    MIRename: TMenuItem;
    MIDeleteMember: TMenuItem;
    N9: TMenuItem;
    MITools: TMenuItem;
    MIImportFile: TMenuItem;
    MIImportText: TMenuItem;
    MIExportFile: TMenuItem;
    MIExportText: TMenuItem;
    N2: TMenuItem;
    MISort: TMenuItem;
    MISortSize: TMenuItem;
    MISortPriority: TMenuItem;
    N6: TMenuItem;
    MIExternalize: TMenuItem;
    MIInternalize: TMenuItem;
    MIRecover: TMenuItem;
    MINormalizeURLs: TMenuItem;
    MIDeleteUnused: TMenuItem;
    MIComputeSize: TMenuItem;
    N4: TMenuItem;
    MIAddPredefined: TMenuItem;
    MIGenerateCollection: TMenuItem;
    MIGenerateImageReferences: TMenuItem;
    MIDeleteAllMembers: TMenuItem;
    Selection1: TMenuItem;
    MISelectAllMembers: TMenuItem;
    MIUnslectAll: TMenuItem;
    MISwapSelection: TMenuItem;
    N14: TMenuItem;
    MISelectIndexRange: TMenuItem;
    MISelectPositionRange: TMenuItem;
    N16: TMenuItem;
    MISelectedSubset: TMenuItem;
    Subset1: TMenuItem;
    MIPreviousSubset: TMenuItem;
    MINextSubset: TMenuItem;
    MIDeleteSubset: TMenuItem;
    N13: TMenuItem;
    MIMatchToSubset: TMenuItem;
    Selectformat1: TMenuItem;
    MISelectHTML: TMenuItem;
    MISelectTXT: TMenuItem;
    MISelectEML: TMenuItem;
    MISelectRTF: TMenuItem;
    N8: TMenuItem;
    MISelectBMP: TMenuItem;
    MISelectJPG: TMenuItem;
    MISelectGIF: TMenuItem;
    PNG1: TMenuItem;
    MISelectBySizeRange: TMenuItem;
    MISelectUntranslated: TMenuItem;
    MIUseStatistics: TMenuItem;
    N5: TMenuItem;
    MIClose: TMenuItem;
    N1: TMenuItem;
    InvAdd1: TMenuItem;
    InvAdd2: TMenuItem;
    InvBrowse1: TMenuItem;
    InvPopup1: TMenuItem;
    InvEdit1: TMenuItem;
    InvGoneural1: TMenuItem;
    procedure AcceptClick(Sender: TObject);
    procedure AddClick(Sender: TObject);
    procedure BrowseBtnClick(Sender: TObject);
    procedure Button1Click(Sender: TObject);
    procedure CheckBtnClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure ComboBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure DeleteClick(Sender: TObject);
    procedure ExportButtonClick(Sender: TObject);
    procedure FontButtonClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormMouseWheel(Sender: TObject; AShift: TShiftState; AWheelDelta: Integer; AMousePos: TPoint; var AHandled: Boolean);
    procedure FormPaint(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoClick(Sender: TObject);
    procedure GoNeuralBtnClick(Sender: TObject);
    procedure InsertClick(Sender: TObject);
    procedure InvEdit1Click(Sender: TObject);
    procedure InvPopup1Click(Sender: TObject);
    procedure ListClick(Sender: TObject);
    procedure MIAddPredefinedClick(Sender: TObject);
    procedure MIApplyFilterClick(Sender: TObject);
    procedure MIBrowseAllClick(Sender: TObject);
    procedure MIBrowseCurrentClick(Sender: TObject);
    procedure MIBrowseSelectedClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MIComputeSizeClick(Sender: TObject);
    procedure MICopyPathClick(Sender: TObject);
    procedure MIDeleteAllMembersClick(Sender: TObject);
    procedure MIDeleteSubsetClick(Sender: TObject);
    procedure MIDeleteUnusedClick(Sender: TObject);
    procedure MIEditMenuClick(Sender: TObject);
    procedure MIEditTextClick(Sender: TObject);
    procedure MIEditTranslationClick(Sender: TObject);
    procedure MIExportTextClick(Sender: TObject);
    procedure MIExternalizeClick(Sender: TObject);
    procedure MIFindAllClick(Sender: TObject);
    procedure MIFindFirstClick(Sender: TObject);
    procedure MIFindNextClick(Sender: TObject);
    procedure MIGenerateCollectionClick(Sender: TObject);
    procedure MIGenerateImageReferencesClick(Sender: TObject);
    procedure MIGoNeuralClick(Sender: TObject);
    procedure MIImportFileClick(Sender: TObject);
    procedure MIImportTextClick(Sender: TObject);
    procedure MIInternalizeClick(Sender: TObject);
    procedure MIMatchToSubsetClick(Sender: TObject);
    procedure MINormalizeURLsClick(Sender: TObject);
    procedure MIOverwriteClick(Sender: TObject);
    procedure MIPasteClick(Sender: TObject);
    procedure MIPasteOverClick(Sender: TObject);
    procedure MIPlayClick(Sender: TObject);
    procedure MIRecoverClick(Sender: TObject);
    procedure MIReplaceClick(Sender: TObject);
    procedure MISelectAllMembersClick(Sender: TObject);
    procedure MISelectBMPClick(Sender: TObject);
    procedure MISelectBySizeRangeClick(Sender: TObject);
    procedure MISelectEMLClick(Sender: TObject);
    procedure MISelectGIFClick(Sender: TObject);
    procedure MISelectHTMLClick(Sender: TObject);
    procedure MISelectIndexRangeClick(Sender: TObject);
    procedure MISelectJPGClick(Sender: TObject);
    procedure MISelectPositionClick(Sender: TObject);
    procedure MISelectPositionRangeClick(Sender: TObject);
    procedure MISelectRTFClick(Sender: TObject);
    procedure MISelectTXTClick(Sender: TObject);
    procedure MISelectUntranslatedClick(Sender: TObject);
    procedure MISelectedSubsetClick(Sender: TObject);
    procedure MIShowPathClick(Sender: TObject);
    procedure MISortClick(Sender: TObject);
    procedure MISortPriorityClick(Sender: TObject);
    procedure MISortSizeClick(Sender: TObject);
    procedure MISwapSelectionClick(Sender: TObject);
    procedure MIUTF8codesClick(Sender: TObject);
    procedure MIUnslectAllClick(Sender: TObject);
    procedure MIUseStatisticsClick(Sender: TObject);
    procedure MIViewReferenceClick(Sender: TObject);
    procedure MemberListBoxClickCheck(Sender: TObject);
    procedure MemberListBoxDblClick(Sender: TObject);
    procedure MemberListBoxDrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure MemberListBoxKeyPress(Sender: TObject; var AKey: Char);
    procedure MemberListBoxKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure MemberListBoxMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure MemberListBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure MemberListBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ModeButtonClick(Sender: TObject);
    procedure PNG1Click(Sender: TObject);
    procedure PopUpButtonClick(Sender: TObject);
    procedure PopupMenu1Popup(Sender: TObject);
    procedure RandomButtonClick(Sender: TObject);
    procedure RenameClick(Sender: TObject);
    procedure RightPanelClick(Sender: TObject);
    procedure ScrollBar1Scroll(Sender: TObject; ScrollCode: TScrollCode; var ScrollPos: Integer);
    procedure ScrollPanelResize(Sender: TObject);
    procedure SubSetClick(Sender: TObject);
    procedure SuperSetClick(Sender: TObject);
    procedure SwitchRegistryClick(Sender: TObject);
    procedure UnCheckBtnClick(Sender: TObject);
    procedure UserListBoxDblClick(Sender: TObject);
    procedure UserListBoxKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure UserListBoxKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure UserListBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ViewButtonClick(Sender: TObject);
  private
    FRoot: string;
    FReg: string;              { 'Template' / 'Text' / 'Image' / 'Sound' / 'Video' }
    FRows: TRegRows;
    FSelected: Integer;        { MemberListBox.ItemIndex 原始值 }
    FBusy: Boolean;
    { --- R11-B：选择 / 视图 / 排序 / 查找状态 --- }
    FChecked: TSMIntArray;     { 选中的成员号（排序/过滤重建后仍保留） }
    FView: TRegViewKind;
    FViewSlot: Integer;        { rvElement 时只显示被这个元素槽位引用的成员 }
    FSort: TRegSortKind;
    FFindText: string;         { Find next 重复用的子串 }
    { R16 }
    FSubsetMembers: TSMIntArray;  { registry 子集视图的成员号 }
    FSubsetStep: Integer;         { SubSet 在 registry 子集列表里的位置 }
    function  SelRow: Integer;
    function  AskElementSlot: Integer;
    procedure Rebuild;
    procedure BuildTemplateRows(coll: TSMCollection);
    procedure BuildFamilyRows(const AFamily: string);
    procedure ApplyViewAndSort;
    procedure SortRows;
    function  RegRowBefore(const A, B: TRegRow): Boolean;
    procedure UpdateStatus;
    procedure SelectCurrent;
    procedure ShowInfo(const ATitle, AText: string; AKind: TMsgDlgType);
    { 真实动作已经执行，但保留 DispatchAction 调用点：先静音再调，免得占位
      消息框挡住界面（与 uElWind / uContents / uBrowser 的 WiredAction 同款）。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    { R11-B：选中集合（就是 MemberListBox.Checked[]，但按成员号持久化） }
    function  IsSel(Member: Integer): Boolean;
    procedure SelSet(Member: Integer; AValue: Boolean);
    procedure SelClear;
    function  SelCount: Integer;
    procedure SyncChecks;
    function  RowOfMember(Member: Integer): Integer;
    procedure JumpToRow(ARow: Integer);
    function  GetRowCount: Integer;
    { R11-B：对话框（自动化时自动回答） }
    function  RegSilent: Boolean;
    function  ConfirmOp(const ATitle, AMsg: string): Boolean;
    function  AskInt(const ATitle, APrompt: string; ADefault: Integer;
      out AValue: Integer): Boolean;
    function  AskText(const ATitle, APrompt, ADefault: string;
      out AValue: string): Boolean;
    function  AskSavePath(const ATitle, ADefaultName: string; out APath: string): Boolean;
    function  AskOpenPath(const ATitle: string; out APath: string): Boolean;
    procedure RegNote(const S: string);
    { R11-B：菜单动作 }
    procedure DoSelectByExts(const AExts: array of string; const ATitle: string);
    procedure DoSortTo(AKind: TRegSortKind);
    procedure DoSelectRange(const ATitle, APrompt: string; AByMember: Boolean);
    function  DoBrowseTo(AKind: TRegViewKind): Boolean;
    procedure DoFind(ANextOnly: Boolean);
    procedure DoDeleteUnused;
    procedure DoDeleteSubset;
    procedure DoDeleteAll;
    procedure DoDeleteMembers(const AMembers: TSMIntArray; const ATitle: string;
      AConfirmed: Boolean);
    procedure DoExportText(const ATitle: string);
    procedure DoExportMember;
    procedure DoImportText;
    procedure DoImportFile;
    procedure DoComputeSize;
    procedure DoShowPath;
    procedure DoUseStatistics;
    function  PathLineOf(ARow: Integer): string;
    { 模板编辑（字节级，见文件头） }
    procedure DoRename;
    procedure DoDelete;
    procedure DoCopy;
    procedure DoGeometry;
    procedure DoApply;
    procedure DoSaveAs;

    { ---- R16：子集 / 索引 / 文本改写 / 只读信息 ---- }
    function  LiveMemberIds: TSMIntArray;
    function  MemberTextStr(AMember: Integer): string;
    function  ChainOfMember(AMember: Integer): TSMIntArray;
    function  UnionElementsOfMembers(const AMembers: TSMIntArray): TSMIntArray;
    function  ReadElementSubset(const AName: string; out AIds: TSMIntArray): Boolean;
    function  SubsetFilePath(const AName: string): string;
    function  RegistrySubsetDir: string;
    function  WriteInt32File(const APath: string; const AIds: TSMIntArray): Boolean;
    procedure DoBrowseUsers;
    procedure DoViewMemberElement;
    procedure DoWriteRegistrySubset(ASelected: Boolean);
    procedure DoMatchToSubset;
    procedure DoRegistrySubsetStep(ADelta: Integer);
    procedure DoReplaceEverywhere;
    procedure DoNormalizeURLs;
    procedure DoPasteOver;
    procedure DoReindexPtr;
    function  BuildPtrIndex: TBytes;
    function  ReplaceMemberText(AMember: Integer; const ANewText: string;
      out AMsg: string): Boolean;
    function  NormalizeUrl(const S: string): string;
    procedure ShowMemberUtf8;
    procedure ShowMemberReference;
    function  OpenBrowserNow: Boolean;
    procedure DoListUsers;
  public
    { R11-B：自测程序用的入口（交互路径照旧走按钮/菜单）。 }
    property RegistryFamily: string read FReg;
    property VisibleRowCount: Integer read GetRowCount;
    function  SelectedMembers: TSMIntArray;
    procedure SetRegistryFamily(const AFamily: string);
    function  RowMember(AIndex: Integer): Integer;
    function  RowSize(AIndex: Integer): Integer;
    function  RowUseCount(AIndex: Integer): Integer;
  end;

var
  RegistryForm: TRegistryForm;

{ 模板字节操作（导出，供编辑动作与自动化测试直接复用；实现见下）。 }
function OpDeleteTemplate(const ARoot: string; Member: Integer; out Msg: string): Boolean;
function OpRenameTemplate(const ARoot: string; Member: Integer; const NewName: string; out Msg: string): Boolean;
function OpCopyTemplate(const ARoot: string; SrcMember: Integer; const NewName: string;
  out NewMember: Integer; out Msg: string): Boolean;
function OpTemplateGeometry(const ARoot: string; Member, CompIndex, AL, AT, AW, AH: Integer;
  out Msg: string): Boolean;

implementation

{$R *.lfm}

{ R11-B：这几个单元级小工具在 Rebuild（比它们的实现更早）里就要用到。 }
function SortKindName(AKind: TRegSortKind): string; forward;


{ 线性查 int32 数组里有没有某个值（MaxInt 大小也能用，小数组够）。 }
function IntArrayHas(const A: TSMIntArray; V: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(A) do
    if A[i] = V then
      Exit(True);
end;

{ 单表达式 IIf（FPC 的 Math 里没有通用的） }
function IIf(ACond: Boolean; const ATrue, AFalse: string): string;
begin
  if ACond then
    Result := ATrue
  else
    Result := AFalse;
end;

{ ================================================================== 字节工具 }

function RGetI32(const D: TBytes; Off: Integer): Integer; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := Integer(u);
end;

procedure RPutI32(var D: TBytes; Off: Integer; V: Integer); inline;
var
  u: LongWord;
begin
  u := LongWord(V);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

procedure RPutI16(var D: TBytes; Off: Integer; V: Integer); inline;
begin
  D[Off] := Byte(V and $FF);
  D[Off + 1] := Byte((V shr 8) and $FF);
end;

function RLoad(const AFile: string; out D: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(D, 0);
  if not FileExists(AFile) then
    Exit;
  try
    fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(D, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(D[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function RSave(const AFile: string; const D: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  try
    fs := TFileStream.Create(AFile, fmCreate);
    try
      if Length(D) > 0 then
        fs.WriteBuffer(D[0], Length(D));
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function RRegPath(const ARoot, ARes, AExt: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + ARes + '.' + AExt;
end;

function RInfoPath(const ARoot, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + AName;
end;

function RBytesStr(const D: TBytes): string;
begin
  SetLength(Result, Length(D));
  if Length(D) > 0 then
    Move(D[0], Result[1], Length(D));
end;

function RStrBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

{ 从 rtx 里按一基偏移取名字字节（到 #0 为止）。 }
function RNameAt(const Rtx: TBytes; Start1: Integer): string;
var
  i, s: Integer;
begin
  Result := '';
  s := Start1 - 1;
  if (s < 0) or (s >= Length(Rtx)) then
    Exit;
  i := s;
  while (i < Length(Rtx)) and (Rtx[i] <> 0) do
    Inc(i);
  if i > s then
    Result := RBytesStr(Copy(Rtx, s, i - s));
end;

{ ================================================================== 行格式 }

function RowText(const R: TRegRow): string;
begin
  Result := Format('%-26s %-7s %-12s %-11s %-8s',
    [R.Name, IntToStr(R.Member), R.ColType, IntToStr(R.ComponPos), IntToStr(R.UseCount)]);
end;

function HeaderText: string;
begin
  Result := Format('%-26s %-7s %-12s %-11s %-8s',
    ['Name', 'Member', 'Type', 'ComponPos', 'UseCount']);
end;

{ 组件类型紧凑摘要：[html,html,image] -> '2html,image'（带计数，列宽整齐）。 }
function CompactTypes(const C: TSMComponents): string;
var
  names: array of string;
  counts: array of Integer;
  i, j, n: Integer;
  t: string;
  found: Boolean;
begin
  SetLength(names, 0);
  SetLength(counts, 0);
  n := 0;
  for i := 0 to High(C) do
  begin
    t := ComponentTypeName(C[i].TypeHeader);
    found := False;
    for j := 0 to n - 1 do
      if names[j] = t then
      begin
        Inc(counts[j]);
        found := True;
        Break;
      end;
    if not found then
    begin
      SetLength(names, n + 1);
      SetLength(counts, n + 1);
      names[n] := t;
      counts[n] := 1;
      Inc(n);
    end;
  end;
  Result := '';
  for j := 0 to n - 1 do
  begin
    if Result <> '' then
      Result := Result + ',';
    if counts[j] > 1 then
      Result := Result + IntToStr(counts[j]) + names[j]
    else
      Result := Result + names[j];
  end;
end;

{ ================================================================== 模板编辑 }

{ 删除：墓碑。mem 记录 linkType=0 / useCount=0 / lstRelated=0 / componPos=-1；
  rtx 只把名字字节填 0x02、**保留记录尾 6 字节**（顺序 ParseRtx 仍可走）。 }
function OpDeleteTemplate(const ARoot: string; Member: Integer; out Msg: string): Boolean;
var
  mem, rtx: TBytes;
  rec, n, oldOff, oldLen, nameLen: Integer;
begin
  Result := False;
  Msg := '';
  if not RLoad(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'Template.mem not found';
    Exit;
  end;
  RLoad(RRegPath(ARoot, 'Template', 'rtx'), rtx);
  n := Length(mem) div SM_MEM_REC_SIZE;
  if (Member < 1) or (Member > n) then
  begin
    Msg := Format('member %d out of range (1..%d)', [Member, n]);
    Exit;
  end;
  rec := (Member - 1) * SM_MEM_REC_SIZE;
  oldOff := RGetI32(mem, rec + 10);
  oldLen := RGetI32(mem, rec + 14);

  RPutI32(mem, rec + 0, 0);         { useCount }
  mem[rec + 4] := 0;                { linkType = 0 = 墓碑 }
  RPutI32(mem, rec + 18, 0);        { lstRelated }
  RPutI32(mem, rec + 22, -1);       { componPos = -1 }
  RPutI32(mem, rec + 26, 0);

  if (oldOff >= 1) and (oldLen >= 6) then
  begin
    nameLen := oldLen - 6;
    if (nameLen > 0) and (oldOff - 1 + nameLen <= Length(rtx)) then
      FillChar(rtx[oldOff - 1], nameLen, $02);
  end;

  if not RSave(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'write Template.mem failed';
    Exit;
  end;
  if not RSave(RRegPath(ARoot, 'Template', 'rtx'), rtx) then
  begin
    Msg := 'write Template.rtx failed';
    Exit;
  end;
  Msg := Format('template member %d deleted (tombstone)', [Member]);
  Result := True;
end;

{ 重命名：rtx 那条记录原地拼接换名字 + mem 里所有 rtxOffset/rtxLength 对齐。 }
function OpRenameTemplate(const ARoot: string; Member: Integer;
  const NewName: string; out Msg: string): Boolean;
var
  mem, rtx, newRec, head, tail: TBytes;
  rec, n, oldOff, oldLen, i, delta, ro: Integer;
  nb: TBytes;
begin
  Result := False;
  Msg := '';
  if Trim(NewName) = '' then
  begin
    Msg := 'new name is empty';
    Exit;
  end;
  if not RLoad(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'Template.mem not found';
    Exit;
  end;
  if not RLoad(RRegPath(ARoot, 'Template', 'rtx'), rtx) then
  begin
    Msg := 'Template.rtx not found';
    Exit;
  end;
  n := Length(mem) div SM_MEM_REC_SIZE;
  if (Member < 1) or (Member > n) then
  begin
    Msg := Format('member %d out of range (1..%d)', [Member, n]);
    Exit;
  end;
  rec := (Member - 1) * SM_MEM_REC_SIZE;
  oldOff := RGetI32(mem, rec + 10);   { 一基 }
  oldLen := RGetI32(mem, rec + 14);
  if (oldOff < 1) or (oldLen < 6) or (oldOff - 1 + oldLen > Length(rtx)) then
  begin
    Msg := Format('member %d has bad rtx record (off=%d len=%d)', [Member, oldOff, oldLen]);
    Exit;
  end;

  { 新记录 = newName + #0 + i32 Member + byte(保留旧 B) }
  nb := RStrBytes(NewName);
  SetLength(newRec, Length(nb) + 6);
  if Length(newRec) > 0 then
    FillChar(newRec[0], Length(newRec), 0);
  if Length(nb) > 0 then
    Move(nb[0], newRec[0], Length(nb));
  RPutI32(newRec, Length(nb) + 1, Member);
  newRec[Length(nb) + 5] := rtx[oldOff - 1 + oldLen - 1];

  { 拼接 rtx = head + newRec + tail }
  SetLength(head, oldOff - 1);
  if oldOff - 1 > 0 then
    Move(rtx[0], head[0], oldOff - 1);
  SetLength(tail, Length(rtx) - (oldOff - 1 + oldLen));
  if Length(tail) > 0 then
    Move(rtx[oldOff - 1 + oldLen], tail[0], Length(tail));
  SetLength(rtx, Length(head) + Length(newRec) + Length(tail));
  if Length(head) > 0 then
    Move(head[0], rtx[0], Length(head));
  Move(newRec[0], rtx[Length(head)], Length(newRec));
  if Length(tail) > 0 then
    Move(tail[0], rtx[Length(head) + Length(newRec)], Length(tail));

  delta := Length(newRec) - oldLen;
  { 本成员：rtxOffset 不变，rtxLength 更新 }
  RPutI32(mem, rec + 14, Length(newRec));
  { 之后的成员：rtxOffset 平移 }
  if delta <> 0 then
    for i := 0 to n - 1 do
      if i <> (Member - 1) then
      begin
        ro := RGetI32(mem, i * SM_MEM_REC_SIZE + 10);
        if ro > oldOff then
          RPutI32(mem, i * SM_MEM_REC_SIZE + 10, ro + delta);
      end;

  if not RSave(RRegPath(ARoot, 'Template', 'rtx'), rtx) then
  begin
    Msg := 'write Template.rtx failed';
    Exit;
  end;
  if not RSave(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'write Template.mem failed';
    Exit;
  end;
  Msg := Format('template member %d renamed to "%s"', [Member, NewName]);
  Result := True;
end;

{ 复制模板：把 src 的组件组抄到 compon.dat 末尾 + 追加 mem/rtx + ptr 插入。
  格式完全照 smtemplate.SaveAsTemplate（dummy 清 0、组件 registryId 清 0）。 }
function OpCopyTemplate(const ARoot: string; SrcMember: Integer;
  const NewName: string; out NewMember: Integer; out Msg: string): Boolean;
var
  mem, rtx, ptr, compon, group, rec, nb: TBytes;
  n, srcRec, srcCpos, newCpos, cur, k, hdr, sz, i, insertAt, oldM: Integer;
  g: TSMComponentGroup;
  newRtxOff, newRecLen: Integer;
  ptrVals, newPtr: array of Integer;
  newMemRec: TBytes;
  ptrPath, componPath: string;
  oldName: string;
begin
  Result := False;
  NewMember := 0;
  Msg := '';
  if Trim(NewName) = '' then
  begin
    Msg := 'new name is empty';
    Exit;
  end;
  if not RLoad(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'Template.mem not found';
    Exit;
  end;
  if Length(mem) mod SM_MEM_REC_SIZE <> 0 then
  begin
    Msg := 'Template.mem size invalid';
    Exit;
  end;
  n := Length(mem) div SM_MEM_REC_SIZE;
  if (SrcMember < 1) or (SrcMember > n) then
  begin
    Msg := Format('source member %d out of range', [SrcMember]);
    Exit;
  end;
  srcRec := (SrcMember - 1) * SM_MEM_REC_SIZE;
  srcCpos := RGetI32(mem, srcRec + 22);

  RLoad(RRegPath(ARoot, 'Template', 'rtx'), rtx);
  ptrPath := RRegPath(ARoot, 'Template', 'ptr');
  componPath := RInfoPath(ARoot, 'compon.dat');
  RLoad(ptrPath, ptr);
  if not RLoad(componPath, compon) then
  begin
    Msg := 'info\compon.dat not found';
    Exit;
  end;

  { 组件组副本：dummy 清 0、组件 registryId 清 0 }
  SetLength(group, 0);
  newCpos := -1;
  if srcCpos >= 0 then
  begin
    if not ParseGroup(compon, srcCpos, g) then
    begin
      Msg := Format('source componPos %d is not a valid group', [srcCpos]);
      Exit;
    end;
    if (g.Span <= 0) or (srcCpos + g.Span > Length(compon)) then
    begin
      Msg := Format('source group span %d bad', [g.Span]);
      Exit;
    end;
    SetLength(group, g.Span);
    Move(compon[srcCpos], group[0], g.Span);
    RPutI32(group, 4, 0);   { dummy = 0 }
    cur := 11 + g.Skip;
    for k := 0 to g.Count - 1 do
    begin
      if cur + 2 > Length(group) then
        Break;
      hdr := Word(group[cur]) or (Word(group[cur + 1]) shl 8);
      sz := ComponentSize(hdr);
      if (sz < 3) or (cur + sz > Length(group)) then
        Break;
      if sz >= 22 then
        RPutI32(group, cur + 20, 0);   { registryId = 0 }
      Inc(cur, sz);
    end;
    newCpos := Length(compon);
  end;

  newMember := n + 1;

  { RTX 记录 }
  nb := RStrBytes(NewName);
  newRecLen := Length(nb) + 6;
  newRtxOff := Length(rtx) + 1;
  SetLength(rec, newRecLen);
  FillChar(rec[0], newRecLen, 0);
  if Length(nb) > 0 then
    Move(nb[0], rec[0], Length(nb));
  RPutI32(rec, Length(nb) + 1, newMember);
  rec[Length(nb) + 5] := 1;

  { mem 记录 }
  SetLength(newMemRec, SM_MEM_REC_SIZE);
  FillChar(newMemRec[0], SM_MEM_REC_SIZE, 0);
  newMemRec[4] := SM_TPL_LINKTYPE;
  RPutI32(newMemRec, 10, newRtxOff);
  RPutI32(newMemRec, 14, newRecLen);
  RPutI32(newMemRec, 18, 0);
  RPutI32(newMemRec, 22, newCpos);
  RPutI32(newMemRec, 26, 0);

  { ptr：按名字字节序插入 }
  SetLength(ptrVals, Length(ptr) div 4);
  for i := 0 to High(ptrVals) do
    ptrVals[i] := RGetI32(ptr, i * 4);
  insertAt := Length(ptrVals);
  for i := 0 to High(ptrVals) do
  begin
    oldM := ptrVals[i];
    oldName := RNameAt(rtx, RGetI32(mem, (oldM - 1) * SM_MEM_REC_SIZE + 10));
    if CompareStr(NewName, oldName) < 0 then
    begin
      insertAt := i;
      Break;
    end;
  end;
  SetLength(newPtr, Length(ptrVals) + 1);
  for i := 0 to insertAt - 1 do
    newPtr[i] := ptrVals[i];
  newPtr[insertAt] := newMember;
  for i := insertAt to High(ptrVals) do
    newPtr[i + 1] := ptrVals[i];
  SetLength(ptr, Length(newPtr) * 4);
  for i := 0 to High(newPtr) do
    RPutI32(ptr, i * 4, newPtr[i]);

  { 追加落盘 }
  if newCpos >= 0 then
  begin
    SetLength(compon, Length(compon) + Length(group));
    Move(group[0], compon[newCpos], Length(group));
    if not RSave(componPath, compon) then
    begin
      Msg := 'write compon.dat failed';
      Exit;
    end;
  end;
  SetLength(rtx, Length(rtx) + Length(rec));
  Move(rec[0], rtx[Length(rtx) - Length(rec)], Length(rec));
  SetLength(mem, Length(mem) + SM_MEM_REC_SIZE);
  Move(newMemRec[0], mem[Length(mem) - SM_MEM_REC_SIZE], SM_MEM_REC_SIZE);
  if not RSave(RRegPath(ARoot, 'Template', 'rtx'), rtx) then
  begin
    Msg := 'write Template.rtx failed';
    Exit;
  end;
  if not RSave(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'write Template.mem failed';
    Exit;
  end;
  if not RSave(ptrPath, ptr) then
  begin
    Msg := 'write Template.ptr failed';
    Exit;
  end;
  Msg := Format('copied template %d -> "%s" (member %d, componPos=%d)',
    [SrcMember, NewName, newMember, newCpos]);
  Result := True;
end;

{ 就地改模板组件组里某组件的几何（compon.dat 定长小端字段，不挪字节）。 }
function OpTemplateGeometry(const ARoot: string; Member, CompIndex: Integer;
  AL, AT, AW, AH: Integer; out Msg: string): Boolean;
var
  mem, compon: TBytes;
  g: TSMComponentGroup;
  srcCpos, cur, k: Integer;
  componPath: string;
begin
  Result := False;
  Msg := '';
  if not RLoad(RRegPath(ARoot, 'Template', 'mem'), mem) then
  begin
    Msg := 'Template.mem not found';
    Exit;
  end;
  if (Member < 1) or (Member > Length(mem) div SM_MEM_REC_SIZE) then
  begin
    Msg := Format('member %d out of range', [Member]);
    Exit;
  end;
  srcCpos := RGetI32(mem, (Member - 1) * SM_MEM_REC_SIZE + 22);
  componPath := RInfoPath(ARoot, 'compon.dat');
  if not RLoad(componPath, compon) then
  begin
    Msg := 'info\compon.dat not found';
    Exit;
  end;
  if (srcCpos < 0) or (not ParseGroup(compon, srcCpos, g)) then
  begin
    Msg := 'template has no valid component group';
    Exit;
  end;
  if (CompIndex < 1) or (CompIndex > g.Count) then
  begin
    Msg := Format('component %d out of range (1..%d)', [CompIndex, g.Count]);
    Exit;
  end;
  cur := srcCpos + 11 + g.Skip;
  for k := 0 to CompIndex - 2 do
    Inc(cur, g.Components[k].Size);
  if cur + 11 > Length(compon) then
  begin
    Msg := 'component offset out of compon.dat';
    Exit;
  end;
  RPutI16(compon, cur + 3, AL);
  RPutI16(compon, cur + 5, AT);
  RPutI16(compon, cur + 7, AW);
  RPutI16(compon, cur + 9, AH);
  if not RSave(componPath, compon) then
  begin
    Msg := 'write compon.dat failed';
    Exit;
  end;
  Msg := Format('template %d component %d geometry -> %d,%d %dx%d',
    [Member, CompIndex, AL, AT, AW, AH]);
  Result := True;
end;

{ ================================================================== 窗体方法 }

function TRegistryForm.SelRow: Integer;
begin
  Result := MemberListBox.ItemIndex - 1;   { 第 0 行是表头 }
end;

procedure TRegistryForm.ShowInfo(const ATitle, AText: string; AKind: TMsgDlgType);
begin
  { R11-B：任何提示都先进日志（自测能核对），静默模式下不弹框。 }
  RegNote(Format('[info] %s: %s', [ATitle, StringReplace(AText, LineEnding, ' | ',
    [rfReplaceAll, rfIgnoreCase])]));
  if RegSilent then
    Exit;
  MessageDlg(ATitle, AText, AKind, [mbOK], 0);
end;

function TRegistryForm.AskElementSlot: Integer;
var
  v: Integer;
begin
  v := 1;
  if AskInt('Element slot', 'Apply to which element slot (1-based):', 1, v) then
    Result := v
  else
    Result := 0;
end;

procedure TRegistryForm.BuildTemplateRows(coll: TSMCollection);
var
  ts: TSMTemplates;
  i, n: Integer;
  types: string;
begin
  ts := ReadTemplates(coll);
  n := 0;
  for i := 0 to High(ts) do
  begin
    if ts[i].Name = '' then
      Continue;                            { 跳过墓碑 }
    types := CompactTypes(ts[i].Components);
    if types = '' then
      types := '-';
    SetLength(FRows, n + 1);
    FRows[n].Member := ts[i].Member;
    FRows[n].Name := ts[i].Name;
    FRows[n].ColType := types;
    FRows[n].ComponPos := ts[i].ComponPos;
    FRows[n].UseCount := ts[i].UseCount;
    FRows[n].LstRelated := ts[i].LstRelated;
    FRows[n].LinkType := SM_TPL_LINKTYPE;
    FRows[n].RtxOffset := ts[i].RtxOffset;
    FRows[n].RtxLength := ts[i].RtxLength;
    FRows[n].FileSlot := ts[i].ComponPos;
    Inc(n);
  end;
end;

{ Text / Image / Sound / Video 四族用同一套 mem+rtx 解析（记录布局相同）；
  媒体族的「大小」用文件字节数（ListMedia 已经算好），所以排序/大小筛选
  对图片/声音/视频也是真的按文件大小。 }
procedure TRegistryForm.BuildFamilyRows(const AFamily: string);
var
  coll: TSMCollection;
  items: TSMMediaItems;
  mem, rtx: TBytes;
  recs: TSMTextMem;
  kind: TSMMediaKind;
  i, j, n, sz: Integer;
  isMedia: Boolean;
begin
  n := 0;
  SetLength(FRows, 0);
  SetLength(items, 0);
  isMedia := (AFamily = 'Image') or (AFamily = 'Sound') or (AFamily = 'Video');
  if isMedia then
  begin
    if AFamily = 'Image' then kind := mkImage
    else if AFamily = 'Sound' then kind := mkSound
    else kind := mkVideo;
    coll := TSMCollection.Create(FRoot);
    try
      if coll.Load then
        ListMedia(coll, kind, items);
    finally
      coll.Free;
    end;
  end;

  if not (RLoad(RRegPath(FRoot, AFamily, 'mem'), mem) and
          RLoad(RRegPath(FRoot, AFamily, 'rtx'), rtx)) then
    Exit;
  recs := ParseMem(mem);
  for i := 0 to High(recs) do
  begin
    if recs[i].LinkType = 0 then
      Continue;                            { 墓碑 }
    SetLength(FRows, n + 1);
    FRows[n].Member := recs[i].Member;
    FRows[n].Name := RBytesStr(MemberTextById(mem, rtx, recs[i].Member));
    FRows[n].UseCount := recs[i].UseCount;
    FRows[n].LstRelated := recs[i].LstRelated;
    FRows[n].LinkType := recs[i].LinkType;
    FRows[n].RtxOffset := recs[i].RtxOffset;
    FRows[n].RtxLength := recs[i].RtxLength;
    FRows[n].ComponPos := RGetI32(mem, i * 30 + 22);
    FRows[n].FileSlot := FRows[n].ComponPos;
    if isMedia then
    begin
      FRows[n].ColType := LowerCase(AFamily);
      sz := 0;
      for j := 0 to High(items) do
        if items[j].Member = recs[i].Member then
        begin
          sz := items[j].Size;
          Break;
        end;
      FRows[n].RtxLength := sz;          { 媒体族的大小 = 文件字节数 }
      FRows[n].ComponPos := sz;          { 保持老列口径：ComponPos 列显示大小 }
    end
    else
      FRows[n].ColType := 'link' + IntToStr(recs[i].LinkType);
    Inc(n);
  end;
end;

procedure TRegistryForm.Rebuild;
var
  coll: TSMCollection;
  i: Integer;
  synthetic: TComponent;
  extra: string;
begin
  FBusy := True;
  try
    FRoot := CollectionRootFor(Self);

    { PopulateForm 可能塞了个 SMSyntheticViewer（TMemo）盖住窗体，去掉它 }
    synthetic := FindComponent('SMSyntheticViewer');
    if synthetic <> nil then
      synthetic.Free;

    MemberListBox.Items.BeginUpdate;
    try
      MemberListBox.Items.Clear;
      ComboBox1.Items.Clear;
      SetLength(FRows, 0);
      if FReg = 'Template' then
      begin
        if FRoot = '' then
          MemberListBox.Items.Add('(no collection open)')
        else
        begin
          coll := TSMCollection.Create(FRoot);
          try
            if coll.Load then
              BuildTemplateRows(coll)
            else
              MemberListBox.Items.Add('(collection not loaded: ' + FRoot + ')');
          finally
            coll.Free;
          end;
        end;
      end
      else
        BuildFamilyRows(FReg);

      ApplyViewAndSort;                    { R11-B：视图过滤 + 排序 }

      MemberListBox.Items.Insert(0, HeaderText);
      for i := 0 to High(FRows) do
      begin
        MemberListBox.Items.Add(RowText(FRows[i]));
        ComboBox1.Items.Add(FRows[i].Name);
      end;
      SyncChecks;                          { 选中的成员号回填复选框 }
    finally
      MemberListBox.Items.EndUpdate;
    end;

    extra := '';
    if FView = rvElement then
      extra := extra + Format('  [view: users of slot %d]', [FViewSlot])
    else if FView = rvSelected then
      extra := extra + '  [view: selected only]';
    if FSort <> rsDefault then
      extra := extra + '  [sort: ' + SortKindName(FSort) + ']';
    Caption := FReg + ' Registry  -  ' + IntToStr(Length(FRows)) + ' members'
      + extra + Format('  (%d checked)', [SelCount]);
    { .lfm 里 MIPlay 默认 Enabled=False（原版只在声音注册表里才亮）。
      族切到 Sound 且有成员时把它放开，播放 handler 才有真实入口。 }
    MIPlay.Enabled := (FReg = 'Sound') and (Length(FRows) > 0);
    FSelected := -1;
    if MemberListBox.Items.Count > 1 then
    begin
      MemberListBox.ItemIndex := 1;
      FSelected := 1;
    end
    else
      MemberListBox.ItemIndex := -1;
    UpdateStatus;
  finally
    FBusy := False;
  end;
end;

procedure TRegistryForm.UpdateStatus;
var
  row: Integer;
  r: TRegRow;
begin
  row := SelRow;
  if (row >= 0) and (row <= High(FRows)) then
  begin
    r := FRows[row];
    IndexLabel.Caption := IntToStr(row + 1);
    UserLabel.Caption := IntToStr(r.UseCount);
    PositLabel.Caption := IntToStr(r.ComponPos);
    SlotLabel.Caption := r.ColType;
    PathLabel.Caption := Format('%s   [%s member %d]   root: %s',
      [r.Name, FReg, r.Member, FRoot]);
  end
  else
  begin
    IndexLabel.Caption := '0';
    UserLabel.Caption := '0';
    PositLabel.Caption := '0';
    SlotLabel.Caption := '0';
    PathLabel.Caption := FReg + ' registry   root: ' + FRoot;
  end;
end;

procedure TRegistryForm.SelectCurrent;
begin
  FSelected := MemberListBox.ItemIndex;
  UpdateStatus;
end;

{ ================================================================== 编辑动作 }

procedure TRegistryForm.DoRename;
var
  row, member: Integer;
  sName, msg: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Rename', 'Select a template first.', mtInformation);
    Exit;
  end;
  if FReg <> 'Template' then
  begin
    ShowInfo('Rename', 'Rename is wired for the Template registry.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;
  sName := FRows[row].Name;
  if not InputQuery('Rename template', 'New name:', sName) then
    Exit;
  if OpRenameTemplate(FRoot, member, sName, msg) then
  begin
    ShowInfo('Rename', msg, mtInformation);
    Rebuild;
  end
  else
    ShowInfo('Rename', msg, mtError);
end;

procedure TRegistryForm.DoDelete;
var
  row, member: Integer;
  msg: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Delete', 'Select a template first.', mtInformation);
    Exit;
  end;
  if FReg <> 'Template' then
  begin
    ShowInfo('Delete', 'Delete is wired for the Template registry.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;
  if MessageDlg('Delete template',
       Format('Delete template "%s" (member %d)?', [FRows[row].Name, member]),
       mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if OpDeleteTemplate(FRoot, member, msg) then
  begin
    ShowInfo('Delete', msg, mtInformation);
    Rebuild;
  end
  else
    ShowInfo('Delete', msg, mtError);
end;

procedure TRegistryForm.DoCopy;
var
  row, member, newMember: Integer;
  sName, msg: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Copy', 'Select a template first.', mtInformation);
    Exit;
  end;
  if FReg <> 'Template' then
  begin
    ShowInfo('Copy', 'Copy is wired for the Template registry.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;
  sName := FRows[row].Name + ' copy';
  if not InputQuery('Copy template', 'New template name:', sName) then
    Exit;
  if OpCopyTemplate(FRoot, member, sName, newMember, msg) then
  begin
    ShowInfo('Copy', msg, mtInformation);
    Rebuild;
  end
  else
    ShowInfo('Copy', msg, mtError);
end;

procedure TRegistryForm.DoGeometry;
var
  row, member, compIdx: Integer;
  s: string;
  L, T, W, H: Integer;
  p: Integer;
  msg: string;
  coll: TSMCollection;
  ts: TSMTemplates;
  g: TSMComponentGroup;
  compDesc: string;
  k: Integer;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Geometry', 'Select a template first.', mtInformation);
    Exit;
  end;
  if FReg <> 'Template' then
  begin
    ShowInfo('Geometry', 'Geometry edit is wired for the Template registry.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;

  { 先看组件几何，列出来给用户挑 }
  compDesc := '';
  coll := TSMCollection.Create(FRoot);
  try
    if coll.Load then
    begin
      ts := ReadTemplates(coll);
      if (member - 1 >= 0) and (member - 1 <= High(ts)) and
         (ts[member - 1].ComponPos >= 0) and
         ParseGroup(coll.ComponData, ts[member - 1].ComponPos, g) then
        for k := 0 to High(g.Components) do
          compDesc := compDesc + Format('#%d %s  %d,%d %dx%d'#13#10,
            [k + 1, ComponentTypeName(g.Components[k].TypeHeader),
             g.Components[k].Left, g.Components[k].Top,
             g.Components[k].Width, g.Components[k].Height]);
    end;
  finally
    coll.Free;
  end;
  if compDesc = '' then
  begin
    ShowInfo('Geometry', 'Template has no component group to edit.', mtInformation);
    Exit;
  end;

  s := '1';
  if not InputQuery('Geometry', 'Component # to edit:'#13#10 + compDesc, s) then
    Exit;
  compIdx := StrToIntDef(Trim(s), 0);

  s := '0,0,100,100';
  if not InputQuery('Geometry', 'Left,Top,Width,Height:', s) then
    Exit;
  p := Pos(',', s); L := StrToIntDef(Trim(Copy(s, 1, p - 1)), 0); s := Copy(s, p + 1, MaxInt);
  p := Pos(',', s); T := StrToIntDef(Trim(Copy(s, 1, p - 1)), 0); s := Copy(s, p + 1, MaxInt);
  p := Pos(',', s); W := StrToIntDef(Trim(Copy(s, 1, p - 1)), 0); s := Copy(s, p + 1, MaxInt);
  H := StrToIntDef(Trim(s), 0);

  if OpTemplateGeometry(FRoot, member, compIdx, L, T, W, H, msg) then
    ShowInfo('Geometry', msg, mtInformation)
  else
    ShowInfo('Geometry', msg, mtError);
end;

procedure TRegistryForm.DoApply;
var
  row, slot: Integer;
  coll: TSMCollection;
  msg: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Apply template', 'Select a template first.', mtInformation);
    Exit;
  end;
  if FReg <> 'Template' then
  begin
    ShowInfo('Apply template', 'Apply is wired for the Template registry.', mtInformation);
    Exit;
  end;
  slot := AskElementSlot;
  if slot < 1 then
    Exit;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      ShowInfo('Apply template', 'Cannot load collection: ' + FRoot, mtError);
      Exit;
    end;
    if ApplyTemplate(coll, slot, FRows[row].Member - 1, msg) then
    begin
      ShowInfo('Apply template', msg, mtInformation);
      Rebuild;
    end
    else
      ShowInfo('Apply template', msg, mtError);
  finally
    coll.Free;
  end;
end;

procedure TRegistryForm.DoSaveAs;
var
  slot, member: Integer;
  coll: TSMCollection;
  sName, msg: string;
begin
  if FReg <> 'Template' then
  begin
    ShowInfo('Save as template', 'Switch to the Template registry first.', mtInformation);
    Exit;
  end;
  slot := AskElementSlot;
  if slot < 1 then
    Exit;
  sName := 'New template';
  if not InputQuery('Save as template', 'Template name:', sName) then
    Exit;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      ShowInfo('Save as template', 'Cannot load collection: ' + FRoot, mtError);
      Exit;
    end;
    if SaveAsTemplate(coll, slot, sName, member, msg) then
    begin
      ShowInfo('Save as template', msg, mtInformation);
      Rebuild;
    end
    else
      ShowInfo('Save as template', msg, mtError);
  finally
    coll.Free;
  end;
end;

procedure TRegistryForm.DoListUsers;
var
  row: Integer;
  lst: TBytes;
  slots: TSMIntArray;
  i: Integer;
begin
  row := SelRow;
  UserListBox.Items.Clear;
  if (row < 0) or (row > High(FRows)) then
    Exit;
  if FReg = 'Template' then
  begin
    RLoad(RRegPath(FRoot, 'Template', 'lst'), lst);
    slots := ChainSlots(lst, FRows[row].LstRelated);
    for i := 0 to High(slots) do
      UserListBox.Items.Add(Format('element slot %d', [slots[i]]));
    UserLabel.Caption := IntToStr(Length(slots));
  end;
end;

{ ==================================================================
  R11-B：选择 / 排序 / 浏览 / 删除 / 导入导出
  ------------------------------------------------------------------
  四件套的字节层全在 smregistryops（格式见那个单元的头注释）；
  Template 族的模板编辑仍走上面的 Op*Template。
  ================================================================== }

function RegFileSize(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
end;

function ByteCountOf(const D: TBytes; AB: Byte): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(D) do
    if D[i] = AB then
      Inc(Result);
end;

function SortKindName(AKind: TRegSortKind): string;
begin
  case AKind of
    rsSize: Result := 'size';
    rsUse: Result := 'useCount';
  else
    Result := 'default(member)';
  end;
end;

{ ---------------------------------------------------------------- 选中集合 }

function TRegistryForm.IsSel(Member: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(FChecked) do
    if FChecked[i] = Member then
      Exit(True);
end;

procedure TRegistryForm.SelSet(Member: Integer; AValue: Boolean);
var
  i, n: Integer;
  found: Boolean;
begin
  if Member < 1 then
    Exit;
  found := False;
  for i := 0 to High(FChecked) do
    if FChecked[i] = Member then
    begin
      found := True;
      Break;
    end;
  if AValue then
  begin
    if not found then
    begin
      n := Length(FChecked);
      SetLength(FChecked, n + 1);
      FChecked[n] := Member;
    end;
  end
  else if found then
  begin
    n := 0;
    for i := 0 to High(FChecked) do
      if FChecked[i] <> Member then
      begin
        FChecked[n] := FChecked[i];
        Inc(n);
      end;
    SetLength(FChecked, n);
  end;
end;

procedure TRegistryForm.SelClear;
begin
  SetLength(FChecked, 0);
end;

function TRegistryForm.SelCount: Integer;
begin
  Result := Length(FChecked);
end;

function TRegistryForm.SelectedMembers: TSMIntArray;
begin
  Result := Copy(FChecked, 0, Length(FChecked));
end;

{ 把 FChecked 回填到复选框。第 0 行是表头，永远不选。 }
procedure TRegistryForm.SyncChecks;
var
  i: Integer;
begin
  if MemberListBox.Items.Count = 0 then
    Exit;
  MemberListBox.Checked[0] := False;
  for i := 0 to High(FRows) do
    if i + 1 < MemberListBox.Items.Count then
      MemberListBox.Checked[i + 1] := IsSel(FRows[i].Member);
end;

function TRegistryForm.RowOfMember(Member: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FRows) do
    if FRows[i].Member = Member then
      Exit(i);
end;

procedure TRegistryForm.JumpToRow(ARow: Integer);
begin
  if (ARow < 0) or (ARow > High(FRows)) then
    Exit;
  FBusy := True;
  try
    MemberListBox.ItemIndex := ARow + 1;
    FSelected := ARow + 1;
  finally
    FBusy := False;
  end;
  UpdateStatus;
end;

function TRegistryForm.GetRowCount: Integer;
begin
  Result := Length(FRows);
end;

function TRegistryForm.RowMember(AIndex: Integer): Integer;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Result := 0
  else
    Result := FRows[AIndex].Member;
end;

function TRegistryForm.RowSize(AIndex: Integer): Integer;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Result := 0
  else
    Result := FRows[AIndex].RtxLength;
end;

function TRegistryForm.RowUseCount(AIndex: Integer): Integer;
begin
  if (AIndex < 0) or (AIndex > High(FRows)) then
    Result := 0
  else
    Result := FRows[AIndex].UseCount;
end;

procedure TRegistryForm.SetRegistryFamily(const AFamily: string);
begin
  if (AFamily = 'Template') or (AFamily = 'Text') or (AFamily = 'Image')
    or (AFamily = 'Sound') or (AFamily = 'Video') then
  begin
    SelClear;
    FView := rvAll;
    FViewSlot := 0;
    FSort := rsDefault;
    FFindText := '';
    FReg := AFamily;
    Rebuild;
  end;
end;

{ ---------------------------------------------------------------- 视图/排序 }

function TRegistryForm.RegRowBefore(const A, B: TRegRow): Boolean;
begin
  case FSort of
    rsSize:
      begin
        if A.RtxLength <> B.RtxLength then
          Exit(A.RtxLength > B.RtxLength);
        Result := A.Member < B.Member;
      end;
    rsUse:
      begin
        if A.UseCount <> B.UseCount then
          Exit(A.UseCount > B.UseCount);
        Result := A.Member < B.Member;
      end;
  else
    Result := A.Member < B.Member;
  end;
end;

{ 插入排序：成员数只有几百，稳定且不用拉泛型容器进来。 }
procedure TRegistryForm.SortRows;
var
  i, j: Integer;
  cur: TRegRow;
begin
  if Length(FRows) < 2 then
    Exit;
  for i := 1 to High(FRows) do
  begin
    cur := FRows[i];
    j := i - 1;
    while (j >= 0) and RegRowBefore(cur, FRows[j]) do
    begin
      FRows[j + 1] := FRows[j];
      Dec(j);
    end;
    FRows[j + 1] := cur;
  end;
end;

{ 过滤（rvElement 时按元素槽位的引用链）+ 排序。重建列表后调用。 }
procedure TRegistryForm.ApplyViewAndSort;
var
  tmp: TRegRows;
  lst: TBytes;
  slots: TSMIntArray;
  i, j, n: Integer;
  keepRow: Boolean;
begin
  if FView <> rvAll then
  begin
    SetLength(lst, 0);
    if FView = rvElement then
      RLoad(RRegPath(FRoot, FReg, 'lst'), lst);
    SetLength(tmp, 0);
    n := 0;
    for i := 0 to High(FRows) do
    begin
      if FView = rvSelected then
        keepRow := IsSel(FRows[i].Member)
      else
      begin
        keepRow := False;
        if FRows[i].LstRelated <> 0 then
        begin
          slots := ChainSlots(lst, FRows[i].LstRelated);
          for j := 0 to High(slots) do
            if slots[j] = FViewSlot then
            begin
              keepRow := True;
              Break;
            end;
        end;
      end;
      if keepRow then
      begin
        SetLength(tmp, n + 1);
        tmp[n] := FRows[i];
        Inc(n);
      end;
    end;
    FRows := tmp;
  end;
  SortRows;
end;

{ ---------------------------------------------------------------- 对话框 }

function TRegistryForm.RegSilent: Boolean;
begin
  Result := RegAutoSilent;
end;

procedure TRegistryForm.RegNote(const S: string);
begin
  RegLogLine(S);
  LogLine('registry: ' + S);
end;

procedure TRegistryForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TRegistryForm.ConfirmOp(const ATitle, AMsg: string): Boolean;
begin
  if RegSilent then
  begin
    Result := RegAutoYes;
    if Result then
      RegNote(Format('[confirm] %s: YES (auto)  %s', [ATitle, AMsg]))
    else
      RegNote(Format('[confirm] %s: NO (silent, no --auto-regyes)  %s', [ATitle, AMsg]));
    Exit;
  end;
  Result := MessageDlg(ATitle, AMsg, mtConfirmation, [mbYes, mbNo], 0) = mrYes;
  if Result then
    RegNote(Format('[confirm] %s: YES  %s', [ATitle, AMsg]))
  else
    RegNote(Format('[confirm] %s: NO  %s', [ATitle, AMsg]));
end;

function TRegistryForm.AskInt(const ATitle, APrompt: string; ADefault: Integer;
  out AValue: Integer): Boolean;
var
  s: string;
begin
  AValue := ADefault;
  if RegSilent then
  begin
    AValue := RegNextNumber(ADefault);
    RegNote(Format('[ask] %s -> %d (auto)', [ATitle, AValue]));
    Result := True;
    Exit;
  end;
  s := IntToStr(ADefault);
  Result := InputQuery(ATitle, APrompt, s);
  if Result then
    AValue := StrToIntDef(Trim(s), ADefault);
end;

function TRegistryForm.AskText(const ATitle, APrompt, ADefault: string;
  out AValue: string): Boolean;
var
  s: string;
begin
  AValue := ADefault;
  if RegSilent then
  begin
    AValue := RegNextText(ADefault);
    RegNote(Format('[ask] %s -> "%s" (auto)', [ATitle, AValue]));
    Result := True;
    Exit;
  end;
  s := ADefault;
  Result := InputQuery(ATitle, APrompt, s);
  if Result then
    AValue := s;
end;

function TRegistryForm.AskSavePath(const ATitle, ADefaultName: string;
  out APath: string): Boolean;
begin
  APath := '';
  if RegSilent then
  begin
    APath := RegAutoFile;
    Result := APath <> '';
    if not Result then
      RegNote('[save] ' + ATitle + ': no --auto-regfile, skipped');
    Exit;
  end;
  SaveDialog1.Title := ATitle;
  SaveDialog1.FileName := ADefaultName;
  Result := SaveDialog1.Execute;
  if Result then
    APath := SaveDialog1.FileName;
end;

function TRegistryForm.AskOpenPath(const ATitle: string; out APath: string): Boolean;
var
  dlg: TOpenDialog;
begin
  APath := '';
  if RegSilent then
  begin
    APath := RegAutoFile;
    Result := APath <> '';
    if not Result then
      RegNote('[open] ' + ATitle + ': no --auto-regfile, skipped');
    Exit;
  end;
  dlg := TOpenDialog.Create(Self);
  try
    dlg.Title := ATitle;
    dlg.Options := dlg.Options + [ofFileMustExist];
    Result := dlg.Execute;
    if Result then
      APath := dlg.FileName;
  finally
    dlg.Free;
  end;
end;

{ 成员在注册表里的物理位置（路径 / mem 记录偏移 / rtx 偏移与长度 / 文件槽位）。 }
function TRegistryForm.PathLineOf(ARow: Integer): string;
var
  mem, rtx, lst, ptr: TBytes;
  member, base, off, len, rel, slotv: Integer;
  P: TSMRegPaths;
  coll: TSMCollection;
  kind: TSMMediaKind;
  fpath: string;
  ok: Boolean;
begin
  Result := '';
  if (ARow < 0) or (ARow > High(FRows)) then
    Exit;
  member := FRows[ARow].Member;
  P := RegPathsOf(FRoot, FReg);
  RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr);
  base := (member - 1) * SM_REG_MEMREC;
  off := 0;
  len := 0;
  rel := 0;
  slotv := 0;
  if base + SM_REG_MEMREC <= Length(mem) then
  begin
    off := RegGetI32(mem, base + 10);
    len := RegGetI32(mem, base + 14);
    rel := RegGetI32(mem, base + 18);
    slotv := RegGetI32(mem, base + 22);
  end;
  Result := Format('%s member %d: %s (mem record at byte %d, %d B); ' +
    'rtxOffset=%d rtxLength=%d lstRelated=%d slot=%d',
    [FReg, member, P.Mem, base, SM_REG_MEMREC, off, len, rel, slotv]);
  if (off >= 1) and (len > 0) then
    Result := Result + Format('; rtx record %d..%d in %s',
      [off, off + len - 1, P.Rtx]);
  if (FReg = 'Image') or (FReg = 'Sound') or (FReg = 'Video') then
  begin
    if FReg = 'Image' then kind := mkImage
    else if FReg = 'Sound' then kind := mkSound
    else kind := mkVideo;
    coll := TSMCollection.Create(FRoot);
    try
      ok := coll.Load and MediaFilePath(coll, kind, member, fpath);
    finally
      coll.Free;
    end;
    if ok then
      Result := Result + '; file ' + fpath + Format(' (%d B)', [RegFileSize(fpath)])
    else
      Result := Result + '; file (missing)';
  end;
end;

{ ---------------------------------------------------------------- 选择动作 }

procedure TRegistryForm.DoSelectByExts(const AExts: array of string;
  const ATitle: string);
var
  i, j, n: Integer;
  s: string;
  hit: Boolean;
  exts: string;
begin
  n := 0;
  exts := '';
  for j := 0 to High(AExts) do
  begin
    if exts <> '' then
      exts := exts + '/';
    exts := exts + AExts[j];
  end;
  for i := 0 to High(FRows) do
  begin
    { 成员文本可能是整段正文（Text 族），末尾常有空白，先 Trim 再比后缀 }
    s := UpperCase(Trim(FRows[i].Name));
    hit := False;
    for j := 0 to High(AExts) do
      if (AExts[j] <> '') and (Length(s) >= Length(AExts[j]))
        and (Copy(s, Length(s) - Length(AExts[j]) + 1, MaxInt)
          = UpperCase(AExts[j])) then
      begin
        hit := True;
        Break;
      end;
    if hit then
    begin
      SelSet(FRows[i].Member, True);
      Inc(n);
    end;
  end;
  SyncChecks;
  RegNote(Format('[%s] family=%s exts=%s matched=%d checked=%d of %d',
    [ATitle, FReg, exts, n, SelCount, Length(FRows)]));
end;

procedure TRegistryForm.DoSelectRange(const ATitle, APrompt: string;
  AByMember: Boolean);
var
  a, b, i, n, maxv: Integer;
  hit: Boolean;
begin
  if Length(FRows) = 0 then
  begin
    ShowInfo(ATitle, 'The registry view is empty.', mtInformation);
    Exit;
  end;
  if AByMember then
    maxv := FRows[High(FRows)].Member
  else
    maxv := Length(FRows);
  { 默认取整个范围：位置区间 = 第一个..最后一个成员号 }
  if AByMember then
    a := FRows[0].Member
  else
    a := 1;
  b := maxv;
  if not AskInt(ATitle, APrompt + ' (first):', a, a) then
    Exit;
  if not AskInt(ATitle, APrompt + ' (last):', b, b) then
    Exit;
  if a > b then
  begin
    i := a;
    a := b;
    b := i;
  end;
  n := 0;
  for i := 0 to High(FRows) do
  begin
    if AByMember then
      hit := (FRows[i].Member >= a) and (FRows[i].Member <= b)
    else
      hit := (i + 1 >= a) and (i + 1 <= b);
    if hit then
    begin
      SelSet(FRows[i].Member, True);
      Inc(n);
    end;
  end;
  SyncChecks;
  RegNote(Format('[%s] family=%s range=%d..%d matched=%d checked=%d of %d',
    [ATitle, FReg, a, b, n, SelCount, Length(FRows)]));
end;

procedure TRegistryForm.DoSortTo(AKind: TRegSortKind);
var
  i, lim: Integer;
  order: string;
begin
  FSort := AKind;
  Rebuild;
  order := '';
  lim := High(FRows);
  if lim > 9 then
    lim := 9;
  for i := 0 to lim do
  begin
    if order <> '' then
      order := order + ' | ';
    order := order + FRows[i].Name;
  end;
  RegNote(Format('[sort] family=%s kind=%s rows=%d order=%s',
    [FReg, SortKindName(AKind), Length(FRows), order]));
end;

function TRegistryForm.DoBrowseTo(AKind: TRegViewKind): Boolean;
var
  slot: Integer;
begin
  Result := False;
  slot := 0;
  if AKind = rvElement then
  begin
    slot := 1;
    if not AskInt('Browse current', 'Element slot (1-based):', slot, slot) then
      Exit;
    if slot < 1 then
      Exit;
    FViewSlot := slot;
  end;
  FView := AKind;
  Rebuild;
  RegNote(Format('[browse] family=%s view=%s slot=%d rows=%d',
    [FReg, IntToStr(Ord(AKind)), FViewSlot, Length(FRows)]));
  Result := True;
end;

procedure TRegistryForm.DoFind(ANextOnly: Boolean);
var
  i, start: Integer;
  needle: string;
  found: Boolean;
begin
  if ANextOnly then
    needle := FFindText
  else
  begin
    needle := FFindText;
    if not AskText('Find texts', 'Find members containing:', needle, needle) then
      Exit;
    FFindText := needle;
  end;
  if Trim(needle) = '' then
  begin
    ShowInfo('Find', 'Type a substring to look for first.', mtInformation);
    Exit;
  end;
  start := 0;
  if ANextOnly and (SelRow >= 0) then
    start := SelRow + 1;
  found := False;
  for i := start to High(FRows) do
    if Pos(UpperCase(needle), UpperCase(FRows[i].Name)) > 0 then
    begin
      SelSet(FRows[i].Member, True);
      SyncChecks;
      JumpToRow(i);
      RegNote(Format('[find] "%s" -> member %d (view index %d)',
        [needle, FRows[i].Member, i + 1]));
      found := True;
      Break;
    end;
  if not found then
    ShowInfo('Find', Format('No member contains "%s" after the current position.',
      [needle]), mtInformation);
end;

{ ---------------------------------------------------------------- 删除 }

procedure TRegistryForm.DoDeleteMembers(const AMembers: TSMIntArray;
  const ATitle: string; AConfirmed: Boolean);
var
  useRtxOff: Boolean;
  mem, rtx, lst, ptr: TBytes;
  i, n, slotv, done, failed: Integer;
  fchanged, err, mmsg: string;
  coll: TSMCollection;
  kind: TSMMediaKind;
  nameonly: Boolean;
begin
  n := Length(AMembers);
  if n = 0 then
  begin
    ShowInfo(ATitle, 'Nothing to delete.', mtInformation);
    Exit;
  end;
  if not AConfirmed then
    if not ConfirmOp(ATitle, Format('Delete %d of %d member(s) from the %s registry? '
      + 'This cannot be undone.', [n, Length(FRows), FReg])) then
      Exit;

  if (FReg = 'Image') or (FReg = 'Sound') or (FReg = 'Video') then
  begin
    if FReg = 'Image' then kind := mkImage
    else if FReg = 'Sound' then kind := mkSound
    else kind := mkVideo;
    done := 0;
    failed := 0;
    coll := TSMCollection.Create(FRoot);
    try
      if not coll.Load then
      begin
        ShowInfo(ATitle, 'Cannot load collection: ' + FRoot, mtError);
        Exit;
      end;
      for i := 0 to n - 1 do
        if DeleteMedia(coll, kind, AMembers[i], mmsg) then
          Inc(done)
        else
        begin
          Inc(failed);
          RegNote(Format('[delete] media member %d: %s', [AMembers[i], mmsg]));
        end;
    finally
      coll.Free;
    end;
    for i := 0 to n - 1 do
      SelSet(AMembers[i], False);
    RegNote(Format('[%s] family=%s deleted=%d failed=%d', [ATitle, FReg, done, failed]));
    Rebuild;
    Exit;
  end;

  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo(ATitle, 'Cannot read the ' + FReg + ' registry (registry\' + FReg + '.mem).',
      mtError);
    Exit;
  end;
  if FReg = 'Template' then
    slotv := -1                       { Template.mem +22 = componPos，墓碑写 -1 }
  else
    slotv := 0;
  nameonly := FReg = 'Template';      { Template.rtx 顺序解析，只能填名字字节 }
  { 2026-12-02：判活要按族选判据。
    Link / Reference / Concept 三个族的活记录 linkType 就是 0，
    墓碑标志是 rtxOffset = 0；用 linkType 判会一个都找不到（"already deleted" 误报）。 }
  useRtxOff := (FReg = 'Link') or (FReg = 'Reference') or (FReg = 'Concept');
  done := 0;
  for i := 0 to n - 1 do
    if RegIsLiveMember(mem, AMembers[i], useRtxOff) then
    begin
      RegTombstone(mem, rtx, ptr, AMembers[i], slotv, nameonly);
      Inc(done);
    end;
  if done = 0 then
  begin
    ShowInfo(ATitle, 'Those members are already deleted.', mtInformation);
    Exit;
  end;
  if not RegWriteFamily(FRoot, FReg, mem, rtx, lst, ptr, fchanged, err) then
  begin
    ShowInfo(ATitle, 'Cannot write the ' + FReg + ' registry: ' + err, mtError);
    Exit;
  end;
  for i := 0 to n - 1 do
    SelSet(AMembers[i], False);
  RegNote(Format('[%s] family=%s tombstoned=%d files=%s (use=0 off=0 len kept, '
    + 'rtx 0x02, ptr removed)', [ATitle, FReg, done, fchanged]));
  Rebuild;
end;

procedure TRegistryForm.DoDeleteUnused;
var
  ids: TSMIntArray;
  i, n: Integer;
begin
  ids := nil;
  n := 0;
  for i := 0 to High(FRows) do
    if FRows[i].UseCount = 0 then
    begin
      SetLength(ids, n + 1);
      ids[n] := FRows[i].Member;
      Inc(n);
    end;
  RegNote(Format('[delete-unused] family=%s unused=%d of %d', [FReg, n, Length(FRows)]));
  if n = 0 then
  begin
    ShowInfo('Delete unused', 'Every member in this registry view has useCount > 0.',
      mtInformation);
    Exit;
  end;
  DoDeleteMembers(ids, 'Delete unused', False);
end;

procedure TRegistryForm.DoDeleteSubset;
var
  ids, sel: TSMIntArray;
  i, n: Integer;
begin
  sel := SelectedMembers;
  { 只删当前视图里还看得见的选中成员（视图外的成员号不该被顺手删掉） }
  SetLength(ids, 0);
  n := 0;
  for i := 0 to High(sel) do
    if RowOfMember(sel[i]) >= 0 then
    begin
      SetLength(ids, n + 1);
      ids[n] := sel[i];
      Inc(n);
    end;
  if n = 0 then
  begin
    ShowInfo('Delete subset', 'Select (check) at least one member first.', mtInformation);
    Exit;
  end;
  RegNote(Format('[delete-subset] family=%s checked=%d in-view=%d of %d',
    [FReg, SelCount, n, Length(FRows)]));
  DoDeleteMembers(ids, 'Delete subset', False);
end;

procedure TRegistryForm.DoDeleteAll;
var
  ids: TSMIntArray;
  i: Integer;
begin
  if Length(FRows) = 0 then
  begin
    ShowInfo('Delete all members', 'The registry view is empty.', mtInformation);
    Exit;
  end;
  if not ConfirmOp('Delete all members',
    Format('Delete ALL %d members of the %s registry?', [Length(FRows), FReg])) then
    Exit;
  if not ConfirmOp('Delete all members',
    'Second confirmation: every member becomes a tombstone and the operation '
    + 'cannot be undone. Really delete all of them?') then
    Exit;
  SetLength(ids, Length(FRows));
  for i := 0 to High(FRows) do
    ids[i] := FRows[i].Member;
  DoDeleteMembers(ids, 'Delete all members', True);
end;

{ ---------------------------------------------------------------- 导出/导入 }

procedure TRegistryForm.DoExportText(const ATitle: string);
var
  ids: TSMIntArray;
  mem, rtx, lst, ptr: TBytes;
  i, n: Integer;
  path, body, msg: string;
begin
  ids := SelectedMembers;
  if Length(ids) = 0 then
  begin
    { 没有勾选就导出当前视图的全部成员 }
    SetLength(ids, Length(FRows));
    for i := 0 to High(FRows) do
      ids[i] := FRows[i].Member;
  end;
  n := Length(ids);
  if n = 0 then
  begin
    ShowInfo(ATitle, 'Nothing to export.', mtInformation);
    Exit;
  end;
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo(ATitle, 'Cannot read the ' + FReg + ' registry.', mtError);
    Exit;
  end;
  body := '; SuperMemo 19 registry export' + LineEnding
    + '; family: ' + FReg + LineEnding
    + '; members: ' + IntToStr(n) + LineEnding + LineEnding;
  for i := 0 to n - 1 do
    body := body + '[' + IntToStr(ids[i]) + '] ' + RegMemberName(mem, rtx, ids[i])
      + LineEnding;
  if not AskSavePath(ATitle, FReg + '_export.txt', path) then
    Exit;
  if not RegWriteFile(path, RStrBytes(body), msg) then
  begin
    ShowInfo(ATitle, 'Cannot write ' + path + ': ' + msg, mtError);
    Exit;
  end;
  RegNote(Format('[%s] family=%s members=%d bytes=%d file=%s',
    [ATitle, FReg, n, Length(body), path]));
end;

procedure TRegistryForm.DoExportMember;
var
  row, member, kindv: Integer;
  mem, rtx, lst, ptr, data: TBytes;
  coll: TSMCollection;
  kind: TSMMediaKind;
  path, msg, fpath, s: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Export member', 'Select a member first.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;
  if not AskSavePath('Export member', FReg + IntToStr(member) + '.dat', path) then
    Exit;
  if (FReg = 'Image') or (FReg = 'Sound') or (FReg = 'Video') then
  begin
    if FReg = 'Image' then kind := mkImage
    else if FReg = 'Sound' then kind := mkSound
    else kind := mkVideo;
    fpath := '';
    coll := TSMCollection.Create(FRoot);
    try
      if not coll.Load then
      begin
        ShowInfo('Export member', 'Cannot load collection: ' + FRoot, mtError);
        Exit;
      end;
      if not MediaFilePath(coll, kind, member, fpath) then
      begin
        ShowInfo('Export member', Format('Member %d has no file in elements\.', [member]),
          mtInformation);
        Exit;
      end;
    finally
      coll.Free;
    end;
    if not RegReadFile(fpath, data) then
    begin
      ShowInfo('Export member', 'Cannot read ' + fpath, mtError);
      Exit;
    end;
    if not RegWriteFile(path, data, msg) then
    begin
      ShowInfo('Export member', 'Cannot write ' + path + ': ' + msg, mtError);
      Exit;
    end;
    RegNote(Format('[export-member] family=%s member=%d src=%s dst=%s bytes=%d',
      [FReg, member, fpath, path, Length(data)]));
    Exit;
  end;

  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo('Export member', 'Cannot read the ' + FReg + ' registry.', mtError);
    Exit;
  end;
  s := RegMemberName(mem, rtx, member);
  if not RegWriteFile(path, RStrBytes(s), msg) then
  begin
    ShowInfo('Export member', 'Cannot write ' + path + ': ' + msg, mtError);
    Exit;
  end;
  RegNote(Format('[export-member] family=%s member=%d dst=%s bytes=%d',
    [FReg, member, path, Length(s)]));
end;

procedure TRegistryForm.DoImportText;
var
  txt, err, fchanged: string;
  mem, rtx, lst, ptr: TBytes;
  member, row: Integer;
begin
  if FReg <> 'Text' then
  begin
    ShowInfo('Import text', 'Importing text is wired for the Text registry; this is the '
      + FReg + ' registry.', mtInformation);
    Exit;
  end;
  txt := Clipboard.AsText;
  if not AskText('Import text', 'Text to register as a new member:', txt, txt) then
    Exit;
  if txt = '' then
  begin
    ShowInfo('Import text', 'The text is empty.', mtInformation);
    Exit;
  end;
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo('Import text', 'Cannot read the Text registry.', mtError);
    Exit;
  end;
  if not RegAddTextMember(mem, rtx, lst, ptr, RStrBytes(txt), SM_TEXT_LINK_INLINE,
    member, err) then
  begin
    ShowInfo('Import text', err, mtError);
    Exit;
  end;
  if not RegWriteFamily(FRoot, FReg, mem, rtx, lst, ptr, fchanged, err) then
  begin
    ShowInfo('Import text', 'Cannot write the Text registry: ' + err, mtError);
    Exit;
  end;
  RegNote(Format('[import-text] family=Text new member=%d bytes=%d files=%s',
    [member, Length(txt), fchanged]));
  Rebuild;
  row := RowOfMember(member);
  if row >= 0 then
    JumpToRow(row);
end;

procedure TRegistryForm.DoImportFile;
var
  path, ext, err, fchanged, mmsg: string;
  mem, rtx, lst, ptr, data: TBytes;
  coll: TSMCollection;
  kind: TSMMediaKind;
  member, row: Integer;
  txt: string;
begin
  if RegAutoFile = '' then
    RegNote('[import-file] waiting for the file dialog');
  if not AskOpenPath('Import files', path) then
    Exit;
  ext := UpperCase(ExtractFileExt(path));
  if (FReg = 'Image') or (FReg = 'Sound') or (FReg = 'Video') then
  begin
    if FReg = 'Image' then kind := mkImage
    else if FReg = 'Sound' then kind := mkSound
    else kind := mkVideo;
    member := 0;
    coll := TSMCollection.Create(FRoot);
    try
      if not coll.Load then
      begin
        ShowInfo('Import files', 'Cannot load collection: ' + FRoot, mtError);
        Exit;
      end;
      if not AddMedia(coll, kind, path, member, mmsg) then
      begin
        ShowInfo('Import files', mmsg, mtError);
        Exit;
      end;
    finally
      coll.Free;
    end;
    RegNote(Format('[import-file] family=%s src=%s new member=%d',
      [FReg, path, member]));
    Rebuild;
    row := RowOfMember(member);
    if row >= 0 then
      JumpToRow(row);
    Exit;
  end;

  if FReg = 'Template' then
  begin
    ShowInfo('Import files', 'Importing a file as a template is not reconstructed: '
      + 'a template also needs a component group in info\compon.dat.', mtInformation);
    Exit;
  end;

  { Text 族：把文件内容登记成一个新成员（useCount=0） }
  if not RegReadFile(path, data) then
  begin
    ShowInfo('Import files', 'Cannot read ' + path, mtError);
    Exit;
  end;
  SetLength(txt, Length(data));
  if Length(data) > 0 then
    Move(data[0], txt[1], Length(data));
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo('Import files', 'Cannot read the ' + FReg + ' registry.', mtError);
    Exit;
  end;
  if not RegAddTextMember(mem, rtx, lst, ptr, data, SM_TEXT_LINK_INLINE, member, err) then
  begin
    ShowInfo('Import files', err + ' (' + path + ')', mtError);
    Exit;
  end;
  if not RegWriteFamily(FRoot, FReg, mem, rtx, lst, ptr, fchanged, err) then
  begin
    ShowInfo('Import files', 'Cannot write the ' + FReg + ' registry: ' + err, mtError);
    Exit;
  end;
  RegNote(Format('[import-file] family=%s src=%s ext=%s new member=%d bytes=%d files=%s',
    [FReg, path, ext, member, Length(data), fchanged]));
  Rebuild;
  row := RowOfMember(member);
  if row >= 0 then
    JumpToRow(row);
end;

{ ---------------------------------------------------------------- 统计/路径 }

procedure TRegistryForm.DoComputeSize;
var
  RP: TSMRegPaths;
  mem, rtx, lst, ptr: TBytes;
  m, r, l, psz, dead, holes, i: Integer;
  s: string;
begin
  RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr);
  RP := RegPathsOf(FRoot, FReg);
  m := RegFileSize(RP.Mem);
  r := RegFileSize(RP.Rtx);
  l := RegFileSize(RP.Lst);
  psz := RegFileSize(RP.Ptr);
  dead := ByteCountOf(rtx, SM_REG_FILL);
  holes := 0;
  { 数 0x02 游程：原版删除成员留下的是连续 0x02 的空洞 }
  for i := 0 to High(rtx) do
    if (rtx[i] = SM_REG_FILL) and ((i = 0) or (rtx[i - 1] <> SM_REG_FILL)) then
      Inc(holes);
  s := Format('%s registry: mem %d B (%d records) + rtx %d B (%d B dead / %d 0x02 runs)'
    + ' + lst %d B (%d nodes) + ptr %d B (%d ids) = %d B',
    [FReg, m, Length(mem) div SM_REG_MEMREC, r, dead, holes, l,
     Length(lst) div SM_REG_LSTREC, psz, Length(ptr) div SM_REG_PTRREC, m + r + l + psz]);
  RegNote('[compute-size] ' + s);
  ShowInfo('Size statistics', s, mtInformation);
end;

procedure TRegistryForm.DoShowPath;
var
  row: Integer;
  s: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Path', 'Select a member first.', mtInformation);
    Exit;
  end;
  s := PathLineOf(row);
  RegNote('[show-path] ' + s);
  ShowInfo('Path', s, mtInformation);
end;

procedure TRegistryForm.DoUseStatistics;
var
  body, path, msg: string;
  i, maxuse, n: Integer;
  counts: array of Integer;

  procedure Bump(AUse: Integer);
  begin
    if AUse >= Length(counts) then
      SetLength(counts, AUse + 1);
    Inc(counts[AUse]);
  end;

begin
  if Length(FRows) = 0 then
  begin
    ShowInfo('Use statistics', 'The registry view is empty.', mtInformation);
    Exit;
  end;
  maxuse := 0;
  for i := 0 to High(FRows) do
    if FRows[i].UseCount > maxuse then
      maxuse := FRows[i].UseCount;
  SetLength(counts, maxuse + 1);
  for i := 0 to maxuse do
    counts[i] := 0;
  for i := 0 to High(FRows) do
    Bump(FRows[i].UseCount);
  body := '; SuperMemo 19 registry use statistics' + LineEnding
    + '; family: ' + FReg + LineEnding
    + '; members: ' + IntToStr(Length(FRows)) + LineEnding
    + '; member'#9'useCount'#9'name' + LineEnding;
  for i := 0 to High(FRows) do
    body := body + IntToStr(FRows[i].Member) + #9 + IntToStr(FRows[i].UseCount)
      + #9 + FRows[i].Name + LineEnding;
  body := body + LineEnding + '; distribution (useCount: members)' + LineEnding;
  n := 0;
  for i := 0 to maxuse do
    if counts[i] > 0 then
    begin
      body := body + Format('%d: %d', [i, counts[i]]) + LineEnding;
      Inc(n);
    end;
  if not AskSavePath('Use statistics', FReg + '_use.txt', path) then
  begin
    RegNote(Format('[use-statistics] family=%s members=%d buckets=%d (no file: cancelled)',
      [FReg, Length(FRows), n]));
    Exit;
  end;
  if not RegWriteFile(path, RStrBytes(body), msg) then
  begin
    ShowInfo('Use statistics', 'Cannot write ' + path + ': ' + msg, mtError);
    Exit;
  end;
  RegNote(Format('[use-statistics] family=%s members=%d buckets=%d file=%s',
    [FReg, Length(FRows), n, path]));
end;

{ ================================================================== 事件：窗体 }

procedure TRegistryForm.FormCreate(Sender: TObject);
begin
  FReg := 'Template';
  FRoot := '';
  FSelected := -1;
  FBusy := False;
  SetLength(FRows, 0);
  { R11-B：视图/排序/选择的初始状态，并把 --auto-reg* 读进来 }
  SetLength(FChecked, 0);
  FView := rvAll;
  FViewSlot := 0;
  FSort := rsDefault;
  FFindText := '';
  RegInitFromCommandLine;
  Randomize;
  Caption := 'Template Registry';
  MemberListBox.Style := lbStandard;
  MemberListBox.Font.Name := 'Consolas';
  MemberListBox.Font.Size := 10;
  UserListBox.Style := lbStandard;
end;

procedure TRegistryForm.FormShow(Sender: TObject);
begin
  { 列表放大到能放下列：从窄面板里拎出来铺满中区 }
  MemberListBox.Parent := Self;
  MemberListBox.Left := 8;
  MemberListBox.Top := 52;
  MemberListBox.Width := ClientWidth - 16;
  MemberListBox.Height := ClientHeight - 52 - 110;
  MemberListBox.Anchors := [akLeft, akTop, akRight, akBottom];
  MemberListBox.BringToFront;
  Rebuild;
end;

procedure TRegistryForm.FormDestroy(Sender: TObject);
begin
  SetLength(FRows, 0);
end;

procedure TRegistryForm.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
end;

procedure TRegistryForm.FormActivate(Sender: TObject);
begin
end;

procedure TRegistryForm.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TRegistryForm.FormDeactivate(Sender: TObject);
begin
end;

procedure TRegistryForm.FormMouseWheel(Sender: TObject; AShift: TShiftState; AWheelDelta: Integer; AMousePos: TPoint; var AHandled: Boolean);
begin
end;

procedure TRegistryForm.FormPaint(Sender: TObject);
begin
end;

procedure TRegistryForm.FormResize(Sender: TObject);
begin
  if MemberListBox.Parent = Self then
  begin
    MemberListBox.Width := ClientWidth - 16;
    MemberListBox.Height := ClientHeight - 52 - 110;
  end;
end;

{ ================================================================== 事件：列表 }

procedure TRegistryForm.MemberListBoxDrawItem(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  cv: TCanvas;
begin
  { lbStandard 下不会触发；真触发就按列画，保证有字。 }
  cv := MemberListBox.Canvas;
  if odSelected in State then
  begin
    cv.Brush.Color := clHighlight;
    cv.Font.Color := clHighlightText;
  end
  else
  begin
    cv.Brush.Color := clWindow;
    cv.Font.Color := clWindowText;
  end;
  cv.FillRect(ARect);
  if (Index >= 0) and (Index < MemberListBox.Items.Count) then
    cv.TextOut(ARect.Left + 2, ARect.Top + 2, MemberListBox.Items[Index]);
end;

procedure TRegistryForm.MemberListBoxClickCheck(Sender: TObject);
var
  i: Integer;
begin
  { R11-B：复选框就是「选中」的唯一表示；表头（第 0 行）永远不选。 }
  i := MemberListBox.ItemIndex;
  if i = 0 then
  begin
    MemberListBox.Checked[0] := False;
    Exit;
  end;
  if (i >= 1) and (i <= High(FRows) + 1) then
    SelSet(FRows[i - 1].Member, MemberListBox.Checked[i]);
  SelectCurrent;
end;

procedure TRegistryForm.MemberListBoxDblClick(Sender: TObject);
begin
  SelectCurrent;
  DoListUsers;
end;

procedure TRegistryForm.MemberListBoxKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    SelectCurrent;
    AKey := #0;
  end;
end;

procedure TRegistryForm.MemberListBoxKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  SelectCurrent;
end;

procedure TRegistryForm.MemberListBoxMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  SelectCurrent;
end;

procedure TRegistryForm.MemberListBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TRegistryForm.MemberListBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  SelectCurrent;
end;

procedure TRegistryForm.ScrollBar1Scroll(Sender: TObject; ScrollCode: TScrollCode; var ScrollPos: Integer);
begin
end;

procedure TRegistryForm.ScrollPanelResize(Sender: TObject);
begin
end;

{ ================================================================== 事件：编辑 }

procedure TRegistryForm.RenameClick(Sender: TObject);
begin
  DoRename;
end;

procedure TRegistryForm.MIEditTextClick(Sender: TObject);
begin
  DoRename;
end;

procedure TRegistryForm.InvEdit1Click(Sender: TObject);
begin
  DoRename;
end;

procedure TRegistryForm.DeleteClick(Sender: TObject);
begin
  DoDelete;
end;

procedure TRegistryForm.MIPasteClick(Sender: TObject);
begin
  DoCopy;
end;

procedure TRegistryForm.MIOverwriteClick(Sender: TObject);
begin
  DoGeometry;
end;

{ ================================================================== 事件：应用 }

procedure TRegistryForm.AcceptClick(Sender: TObject);
begin
  DoApply;
end;

procedure TRegistryForm.InsertClick(Sender: TObject);
begin
  DoApply;
end;

procedure TRegistryForm.AddClick(Sender: TObject);
begin
  DoSaveAs;
end;

{ ================================================================== 事件：切换/查找 }

procedure TRegistryForm.SwitchRegistryClick(Sender: TObject);
begin
  if FReg = 'Template' then FReg := 'Text'
  else if FReg = 'Text' then FReg := 'Image'
  else if FReg = 'Image' then FReg := 'Sound'
  else if FReg = 'Sound' then FReg := 'Video'
  else FReg := 'Template';
  { R11-B：成员号只在「本族」里有意义，换族必须把选中/视图/排序一起复位，
    否则旧族的选中成员号会按同一个数字落在新族上（看起来像选错了人）。 }
  SelClear;
  FView := rvAll;
  FViewSlot := 0;
  FSort := rsDefault;
  FFindText := '';
  Rebuild;
end;

procedure TRegistryForm.ComboBox1Change(Sender: TObject);
var
  i: Integer;
  want: string;
begin
  if FBusy then
    Exit;
  want := Trim(ComboBox1.Text);
  if want = '' then
    Exit;
  for i := 0 to High(FRows) do
    if Trim(FRows[i].Name) = want then
    begin
      FBusy := True;
      try
        MemberListBox.ItemIndex := i + 1;   { +1 跳过表头 }
        FSelected := i + 1;
      finally
        FBusy := False;
      end;
      UpdateStatus;
      Exit;
    end;
end;

procedure TRegistryForm.ComboBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if AKey = VK_RETURN then
  begin
    ComboBox1Change(Sender);
    AKey := 0;
  end;
end;

procedure TRegistryForm.ListClick(Sender: TObject);
begin
  DoListUsers;
end;

procedure TRegistryForm.UserListBoxDblClick(Sender: TObject);
begin
  UpdateStatus;
end;

procedure TRegistryForm.UserListBoxKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
end;

procedure TRegistryForm.UserListBoxKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  UpdateStatus;
end;

procedure TRegistryForm.UserListBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  UpdateStatus;
end;

{ ================================================================== 事件：其余（保持 DispatchAction） }

procedure TRegistryForm.BrowseBtnClick(Sender: TObject);
begin
  { BrowseBtn —— Hint: "Browse all elements using the currently selected
    registry subset"。把选中成员链上的元素并起来，写成
    subsets\reg-<族>-users.sub，再打开浏览器。子集文件是 int32 元素槽位
    （和 uBrowser 认的格式一致）；浏览器实例没法在创建时接收过滤条件
    （uBrowser 依赖本单元，反向引用会成环），所以这里只把子集落盘并开窗口。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BrowseBtnClick');
    Exit;
  end;
  DoBrowseUsers;
  WiredAction(Sender, 'BrowseBtnClick');
end;

procedure TRegistryForm.Button1Click(Sender: TObject);
begin
  { &Neural —— 本工程没有 neural 引擎（和主窗口 MIGoNeural 的处理一致）。
    保留 DispatchAction。 }
  DispatchAction(Sender, 'Button1Click');
end;

procedure TRegistryForm.CheckBtnClick(Sender: TObject);
begin
  { CheckBtn —— Hint: "Create a new registry subset from the selected
    members"。写成 subsets\registry\<族>-sel-N.sub（int32 **成员号**，
    本版格式：原版的 registry 子集文件位置/编号规则没有证据）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CheckBtnClick');
    Exit;
  end;
  DoWriteRegistrySubset(True);
  WiredAction(Sender, 'CheckBtnClick');
end;

procedure TRegistryForm.ClearClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ClearClick');
    Exit;
  end;
  if Trim(ComboBox1.Text) <> '' then
  begin
    ComboBox1.Text := '';
    RegNote('[ClearClick] combo box cleared');
  end
  else
  begin
    SelClear;
    SyncChecks;
    RegNote(Format('[ClearClick] selection cleared (%d rows in view)', [Length(FRows)]));
  end;
  WiredAction(Sender, 'ClearClick');
end;

procedure TRegistryForm.ExportButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExportButtonClick');
    Exit;
  end;
  DoExportMember;
  WiredAction(Sender, 'ExportButtonClick');
end;

procedure TRegistryForm.FontButtonClick(Sender: TObject);
var
  dlg: TFontDialog;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontButtonClick');
    Exit;
  end;
  if RegSilent then
  begin
    RegNote('[FontButtonClick] silent: font dialog skipped');
  WiredAction(Sender, 'FontButtonClick');
    Exit;
  end;
  dlg := TFontDialog.Create(Self);
  try
    dlg.Font := MemberListBox.Font;
    if dlg.Execute then
    begin
      MemberListBox.Font.Assign(dlg.Font);
      RegNote(Format('[FontButtonClick] list font -> %s %d',
        [MemberListBox.Font.Name, MemberListBox.Font.Size]));
    end;
  finally
    dlg.Free;
  end;
  WiredAction(Sender, 'FontButtonClick');
end;

procedure TRegistryForm.GoClick(Sender: TObject);
var
  v, row: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GoClick');
    Exit;
  end;
  v := 1;
  if SelRow >= 0 then
    v := FRows[SelRow].Member;
  if AskInt('Go to', 'Member number:', v, v) then
  begin
    row := RowOfMember(v);
    if row >= 0 then
    begin
      JumpToRow(row);
      RegNote(Format('[GoClick] member %d -> view index %d', [v, row + 1]));
    end
    else
      ShowInfo('Go to', Format('Member %d is not in the current %s view.',
        [v, FReg]), mtInformation);
  end;
  WiredAction(Sender, 'GoClick');
end;

procedure TRegistryForm.GoNeuralBtnClick(Sender: TObject);
begin
  { Go neural —— 同上，没有 neural 引擎。保留 DispatchAction。 }
  DispatchAction(Sender, 'GoNeuralBtnClick');
end;

procedure TRegistryForm.InvPopup1Click(Sender: TObject);
begin
  { InvPopup1 —— 子菜单/弹出占位项：原版点父项没有动作，这里只留调用点。 }
  RegNote('[InvPopup1Click] popup container expanded (no action)');
end;

procedure TRegistryForm.MIAddPredefinedClick(Sender: TObject);
begin
  { Add predefined templates —— **保留 DispatchAction**：原版的预定义模板库
    （每个模板的组件几何/类型）没有逆向出来，凭空造一套会污染 Template
    注册表，不做。 }
  DispatchAction(Sender, 'MIAddPredefinedClick');
end;

procedure TRegistryForm.MIApplyFilterClick(Sender: TObject);
begin
  { Apply filter —— Hint: "Replace texts in the registry by using a filter
    file (FLT)"。**保留 DispatchAction**：.FLT 文件格式未解。 }
  DispatchAction(Sender, 'MIApplyFilterClick');
end;

procedure TRegistryForm.MIBrowseAllClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseAllClick');
    Exit;
  end;
  DoBrowseTo(rvAll);
  WiredAction(Sender, 'MIBrowseAllClick');
end;

procedure TRegistryForm.MIBrowseCurrentClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseCurrentClick');
    Exit;
  end;
  DoBrowseTo(rvElement);
  WiredAction(Sender, 'MIBrowseCurrentClick');
end;

procedure TRegistryForm.MIBrowseSelectedClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseSelectedClick');
    Exit;
  end;
  DoBrowseTo(rvSelected);
  WiredAction(Sender, 'MIBrowseSelectedClick');
end;

procedure TRegistryForm.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseClick');
    Exit;
  end;
  RegNote('[MICloseClick] close the registry window');
  WiredAction(Sender, 'MICloseClick');
  Close;
end;

procedure TRegistryForm.MIComputeSizeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIComputeSizeClick');
    Exit;
  end;
  DoComputeSize;
  WiredAction(Sender, 'MIComputeSizeClick');
end;

procedure TRegistryForm.MICopyPathClick(Sender: TObject);
var
  row: Integer;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICopyPathClick');
    Exit;
  end;
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
    ShowInfo('Copy path', 'Select a member first.', mtInformation)
  else
  begin
    s := PathLineOf(row);
    Clipboard.AsText := s;
    RegNote('[MICopyPathClick] clipboard <- ' + s);
  end;
  WiredAction(Sender, 'MICopyPathClick');
end;

procedure TRegistryForm.MIDeleteAllMembersClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteAllMembersClick');
    Exit;
  end;
  DoDeleteAll;
  WiredAction(Sender, 'MIDeleteAllMembersClick');
end;

procedure TRegistryForm.MIDeleteSubsetClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteSubsetClick');
    Exit;
  end;
  DoDeleteSubset;
  WiredAction(Sender, 'MIDeleteSubsetClick');
end;

procedure TRegistryForm.MIDeleteUnusedClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteUnusedClick');
    Exit;
  end;
  DoDeleteUnused;
  WiredAction(Sender, 'MIDeleteUnusedClick');
end;

procedure TRegistryForm.MIEditMenuClick(Sender: TObject);
begin
  { Edit 菜单头（容器项）：原版点它只展开子菜单，没有动作。 }
  RegNote('[MIEditMenuClick] Edit menu expanded (container, no action)');
end;

procedure TRegistryForm.MIEditTranslationClick(Sender: TObject);
begin
  { Edit translation —— Hint 说 "if translation registry exists"。
    **保留 DispatchAction**：本版没有解出翻译存到哪里（registry\Translation
    在样本集合里不存在，映射关系未知）。 }
  DispatchAction(Sender, 'MIEditTranslationClick');
end;

procedure TRegistryForm.MIExportTextClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportTextClick');
    Exit;
  end;
  DoExportText('Export as text');
  WiredAction(Sender, 'MIExportTextClick');
end;

procedure TRegistryForm.MIExternalizeClick(Sender: TObject);
begin
  { Externalize files —— 把注册表文件导出到 secondary \ELEMENTS 存储。
    **保留 DispatchAction**：filespace/二级存储策略未解（原版的 secondary
    目录结构与文件命名没有证据）。 }
  DispatchAction(Sender, 'MIExternalizeClick');
end;

procedure TRegistryForm.MIFindAllClick(Sender: TObject);
var
  i, n, first: Integer;
  needle: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFindAllClick');
    Exit;
  end;
  needle := FFindText;
  if not AskText('Find texts', 'Select every member containing:', needle, needle) then
  begin
  WiredAction(Sender, 'MIFindAllClick');
    Exit;
  end;
  FFindText := needle;
  n := 0;
  first := -1;
  for i := 0 to High(FRows) do
    if (Trim(needle) <> '') and
       (Pos(UpperCase(needle), UpperCase(FRows[i].Name)) > 0) then
    begin
      SelSet(FRows[i].Member, True);
      Inc(n);
      if first < 0 then
        first := i;
    end;
  SyncChecks;
  if first >= 0 then
    JumpToRow(first);
  RegNote(Format('[MIFindAllClick] family=%s needle="%s" matched=%d checked=%d of %d',
    [FReg, needle, n, SelCount, Length(FRows)]));
  if n = 0 then
    ShowInfo('Find texts', Format('No member contains "%s".', [needle]), mtInformation);
  WiredAction(Sender, 'MIFindAllClick');
end;

procedure TRegistryForm.MIFindFirstClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFindFirstClick');
    Exit;
  end;
  DoFind(False);
  WiredAction(Sender, 'MIFindFirstClick');
end;

procedure TRegistryForm.MIFindNextClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFindNextClick');
    Exit;
  end;
  DoFind(True);
  WiredAction(Sender, 'MIFindNextClick');
end;

procedure TRegistryForm.MIGenerateCollectionClick(Sender: TObject);
begin
  { Generate elements —— Hint: "Insert all registry members into newly
    created elements"。**保留 DispatchAction**：元素生成管线（新建元素记录 +
    contents 行 + 组件组）没重建，硬写会破坏 contents 树。 }
  DispatchAction(Sender, 'MIGenerateCollectionClick');
end;

procedure TRegistryForm.MIGenerateImageReferencesClick(Sender: TObject);
begin
  { Generate references —— 从成员名字里解析引用数据。**保留 DispatchAction**：
    引用映射/名字里的引用字段格式未解。 }
  DispatchAction(Sender, 'MIGenerateImageReferencesClick');
end;

procedure TRegistryForm.MIGoNeuralClick(Sender: TObject);
begin
  { Go neural —— 没有 neural 引擎。保留 DispatchAction。 }
  DispatchAction(Sender, 'MIGoNeuralClick');
end;

procedure TRegistryForm.MIImportFileClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportFileClick');
    Exit;
  end;
  DoImportFile;
  WiredAction(Sender, 'MIImportFileClick');
end;

procedure TRegistryForm.MIImportTextClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIImportTextClick');
    Exit;
  end;
  DoImportText;
  WiredAction(Sender, 'MIImportTextClick');
end;

procedure TRegistryForm.MIInternalizeClick(Sender: TObject);
begin
  { Internalize files —— 同上，filespace 策略未解。保留 DispatchAction。 }
  DispatchAction(Sender, 'MIInternalizeClick');
end;

procedure TRegistryForm.MIMatchToSubsetClick(Sender: TObject);
begin
  { Match to subset —— Hint: "Find registry members whose users belong to an
    element subset"。读 subsets\<name>.sub（int32 元素槽位），成员链里有
    任意一个命中就把该成员勾选，然后切到「只显示选中成员」的视图。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIMatchToSubsetClick');
    Exit;
  end;
  DoMatchToSubset;
  WiredAction(Sender, 'MIMatchToSubsetClick');
end;

procedure TRegistryForm.MINormalizeURLsClick(Sender: TObject);
begin
  { Normalize URLs —— Hint: "Convert all URLs to a normalized form for
    reliable detection of duplicates"。只处理文本以 http(s):// 开头的成员：
    小写 scheme+host、去首尾空白、去掉结尾标点，真的写回注册表。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINormalizeURLsClick');
    Exit;
  end;
  DoNormalizeURLs;
  WiredAction(Sender, 'MINormalizeURLsClick');
end;

procedure TRegistryForm.MIPasteOverClick(Sender: TObject);
begin
  { Paste over —— 把剪贴板文本覆盖到所有勾选成员上（先确认）。自动化时
    用 RegAutoText 的下一项代替剪贴板。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPasteOverClick');
    Exit;
  end;
  DoPasteOver;
  WiredAction(Sender, 'MIPasteOverClick');
end;

procedure TRegistryForm.MIPlayClick(Sender: TObject);
var
  row, member: Integer;
  coll: TSMCollection;
  fpath: string;
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPlayClick');
    Exit;
  end;
  if FReg <> 'Sound' then
  begin
    ShowInfo('Play', 'Play is wired for the Sound registry; this is the '
      + FReg + ' registry.', mtInformation);
  WiredAction(Sender, 'MIPlayClick');
    Exit;
  end;
  row := SelRow;
  member := 0;
  if (row >= 0) and (row <= High(FRows)) then
    member := FRows[row].Member;
  ok := False;
  fpath := '';
  if member > 0 then
  begin
    coll := TSMCollection.Create(FRoot);
    try
      ok := coll.Load and MediaFilePath(coll, mkSound, member, fpath);
    finally
      coll.Free;
    end;
  end;
  if not ok then
    ShowInfo('Play', 'No sound file is associated with the selected member.',
      mtInformation)
  else
  begin
    RegNote(Format('[MIPlayClick] member %d file=%s', [member, fpath]));
    if not RegSilent then
      OpenDocument(fpath);
  end;
  WiredAction(Sender, 'MIPlayClick');
end;

procedure TRegistryForm.MIRecoverClick(Sender: TObject);
begin
  { Repair —— Hint: "Reindex registry or recover linked registries"。
    本版做「重建 .ptr 索引」：从 mem 的活成员 + rtx 的文本按字节重排 ptr
    （.ptr = int32 成员号数组）。改的只有 .ptr，mem/rtx/lst 原样。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRecoverClick');
    Exit;
  end;
  DoReindexPtr;
  WiredAction(Sender, 'MIRecoverClick');
end;

procedure TRegistryForm.MIReplaceClick(Sender: TObject);
begin
  { Search and replace —— 先问查找/替换串，确认后真的重写本族所有活成员
    的文本（rtx 追加新记录 + mem 的 offset/length 指过去 + ptr 重排）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIReplaceClick');
    Exit;
  end;
  DoReplaceEverywhere;
  WiredAction(Sender, 'MIReplaceClick');
end;

procedure TRegistryForm.MISelectAllMembersClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectAllMembersClick');
    Exit;
  end;
  for i := 0 to High(FRows) do
    SelSet(FRows[i].Member, True);
  SyncChecks;
  RegNote(Format('[MISelectAllMembersClick] family=%s selected=%d of %d',
    [FReg, SelCount, Length(FRows)]));
  WiredAction(Sender, 'MISelectAllMembersClick');
end;

procedure TRegistryForm.MISelectBMPClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectBMPClick');
    Exit;
  end;
  DoSelectByExts(['.BMP'], 'MISelectBMPClick');
  WiredAction(Sender, 'MISelectBMPClick');
end;

procedure TRegistryForm.MISelectBySizeRangeClick(Sender: TObject);
var
  a, b, i, n, maxsz: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectBySizeRangeClick');
    Exit;
  end;
  maxsz := 0;
  for i := 0 to High(FRows) do
    if FRows[i].RtxLength > maxsz then
      maxsz := FRows[i].RtxLength;
  a := 0;
  b := maxsz;
  if not AskInt('Select by size range', 'Minimum size (bytes):', a, a) then
  begin
  WiredAction(Sender, 'MISelectBySizeRangeClick');
    Exit;
  end;
  if not AskInt('Select by size range', 'Maximum size (bytes):', b, b) then
  begin
  WiredAction(Sender, 'MISelectBySizeRangeClick');
    Exit;
  end;
  if a > b then
  begin
    i := a;
    a := b;
    b := i;
  end;
  n := 0;
  for i := 0 to High(FRows) do
    if (FRows[i].RtxLength >= a) and (FRows[i].RtxLength <= b) then
    begin
      SelSet(FRows[i].Member, True);
      Inc(n);
    end;
  SyncChecks;
  RegNote(Format('[MISelectBySizeRangeClick] family=%s size=%d..%d matched=%d of %d',
    [FReg, a, b, n, Length(FRows)]));
  WiredAction(Sender, 'MISelectBySizeRangeClick');
end;

procedure TRegistryForm.MISelectEMLClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectEMLClick');
    Exit;
  end;
  DoSelectByExts(['.EML'], 'MISelectEMLClick');
  WiredAction(Sender, 'MISelectEMLClick');
end;

procedure TRegistryForm.MISelectGIFClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectGIFClick');
    Exit;
  end;
  DoSelectByExts(['.GIF'], 'MISelectGIFClick');
  WiredAction(Sender, 'MISelectGIFClick');
end;

procedure TRegistryForm.MISelectHTMLClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectHTMLClick');
    Exit;
  end;
  DoSelectByExts(['.HTM', '.HTML'], 'MISelectHTMLClick');
  WiredAction(Sender, 'MISelectHTMLClick');
end;

procedure TRegistryForm.MISelectIndexRangeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectIndexRangeClick');
    Exit;
  end;
  DoSelectRange('Select index range', 'View index (1-based)', False);
  WiredAction(Sender, 'MISelectIndexRangeClick');
end;

procedure TRegistryForm.MISelectJPGClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectJPGClick');
    Exit;
  end;
  DoSelectByExts(['.JPG', '.JPEG'], 'MISelectJPGClick');
  WiredAction(Sender, 'MISelectJPGClick');
end;

procedure TRegistryForm.MISelectPositionClick(Sender: TObject);
var
  v, row: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectPositionClick');
    Exit;
  end;
  v := 1;
  if SelRow >= 0 then
    v := FRows[SelRow].Member;
  if AskInt('Select position', 'Registry position (member number):', v, v) then
  begin
    row := RowOfMember(v);
    if row < 0 then
      ShowInfo('Select position', Format('Member %d is not in the current %s view.',
        [v, FReg]), mtInformation)
    else
    begin
      SelSet(v, True);
      SyncChecks;
      JumpToRow(row);
      RegNote(Format('[MISelectPositionClick] member %d -> view index %d; selected=%d',
        [v, row + 1, SelCount]));
    end;
  end;
  WiredAction(Sender, 'MISelectPositionClick');
end;

procedure TRegistryForm.MISelectPositionRangeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectPositionRangeClick');
    Exit;
  end;
  DoSelectRange('Select position range', 'Member number', True);
  WiredAction(Sender, 'MISelectPositionRangeClick');
end;

procedure TRegistryForm.MISelectRTFClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectRTFClick');
    Exit;
  end;
  DoSelectByExts(['.RTF'], 'MISelectRTFClick');
  WiredAction(Sender, 'MISelectRTFClick');
end;

procedure TRegistryForm.MISelectTXTClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectTXTClick');
    Exit;
  end;
  DoSelectByExts(['.TXT'], 'MISelectTXTClick');
  WiredAction(Sender, 'MISelectTXTClick');
end;

procedure TRegistryForm.MISelectUntranslatedClick(Sender: TObject);
begin
  { Select untranslated —— 需要翻译注册表。**保留 DispatchAction**：翻译存储
    未解（见 MIEditTranslationClick）。 }
  DispatchAction(Sender, 'MISelectUntranslatedClick');
end;

procedure TRegistryForm.MISelectedSubsetClick(Sender: TObject);
begin
  { Extract to subset —— Hint: "Display selected registry members in a
    separate subset"。本版看成「只显示勾选的成员」：切到 rvSelected 视图。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectedSubsetClick');
    Exit;
  end;
  DoBrowseTo(rvSelected);
  RegNote(Format('[MISelectedSubsetClick] family=%s selected=%d view rows=%d',
    [FReg, SelCount, Length(FRows)]));
  WiredAction(Sender, 'MISelectedSubsetClick');
end;

procedure TRegistryForm.MIShowPathClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIShowPathClick');
    Exit;
  end;
  DoShowPath;
  WiredAction(Sender, 'MIShowPathClick');
end;

procedure TRegistryForm.MISortClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortClick');
    Exit;
  end;
  DoSortTo(rsDefault);
  WiredAction(Sender, 'MISortClick');
end;

procedure TRegistryForm.MISortPriorityClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortPriorityClick');
    Exit;
  end;
  DoSortTo(rsUse);
  WiredAction(Sender, 'MISortPriorityClick');
end;

procedure TRegistryForm.MISortSizeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISortSizeClick');
    Exit;
  end;
  DoSortTo(rsSize);
  WiredAction(Sender, 'MISortSizeClick');
end;

procedure TRegistryForm.MISwapSelectionClick(Sender: TObject);
var
  i, n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISwapSelectionClick');
    Exit;
  end;
  n := 0;
  for i := 0 to High(FRows) do
  begin
    if IsSel(FRows[i].Member) then
    begin
      SelSet(FRows[i].Member, False);
      Inc(n);
    end
    else
      SelSet(FRows[i].Member, True);
  end;
  SyncChecks;
  RegNote(Format('[MISwapSelectionClick] family=%s unselected=%d selected=%d of %d',
    [FReg, n, SelCount, Length(FRows)]));
  WiredAction(Sender, 'MISwapSelectionClick');
end;

procedure TRegistryForm.MIUTF8codesClick(Sender: TObject);
begin
  { Encoding —— Hint: "Display UTF-8 codes of the registry member name"。
    只读：把当前成员名字的每个字节和码点列出来。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUTF8codesClick');
    Exit;
  end;
  ShowMemberUtf8;
  WiredAction(Sender, 'MIUTF8codesClick');
end;

procedure TRegistryForm.MIUnslectAllClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUnslectAllClick');
    Exit;
  end;
  SelClear;
  SyncChecks;
  RegNote(Format('[MIUnslectAllClick] family=%s all %d members unselected',
    [FReg, Length(FRows)]));
  WiredAction(Sender, 'MIUnslectAllClick');
end;

procedure TRegistryForm.MIUseStatisticsClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUseStatisticsClick');
    Exit;
  end;
  DoUseStatistics;
  WiredAction(Sender, 'MIUseStatisticsClick');
end;

procedure TRegistryForm.MIViewReferenceClick(Sender: TObject);
begin
  { Reference —— Hint: "View the reference associated with the image"。
    真的读 registry\Reference.*：找引用链和当前成员链相交的 Reference 成员，
    把它的文本显示出来（没有就明说没有）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewReferenceClick');
    Exit;
  end;
  ShowMemberReference;
  WiredAction(Sender, 'MIViewReferenceClick');
end;

procedure TRegistryForm.ModeButtonClick(Sender: TObject);
begin
  { ModeButton —— .lfm 里**没有**这个控件（运行时也没建），原版语义未解。
    留调用点、不弹占位框。 }
  RegNote('[ModeButtonClick] no such control in the .lfm; nothing to do');
end;

procedure TRegistryForm.PNG1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PNG1Click');
    Exit;
  end;
  DoSelectByExts(['.PNG'], 'PNG1Click');
  WiredAction(Sender, 'PNG1Click');
end;

procedure TRegistryForm.PopUpButtonClick(Sender: TObject);
var
  p: TPoint;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PopUpButtonClick');
    Exit;
  end;
  if RegSilent then
  begin
    RegNote('[PopUpButtonClick] silent: context menu not shown');
  WiredAction(Sender, 'PopUpButtonClick');
    Exit;
  end;
  p := MenuBtn.ClientToScreen(Point(0, MenuBtn.Height));
  PopupMenu1.PopUp(p.X, p.Y);
  WiredAction(Sender, 'PopUpButtonClick');
end;

procedure TRegistryForm.PopupMenu1Popup(Sender: TObject);
begin
  { 右键菜单弹出：按当前族/选择状态启用或灰掉菜单项（真的改 Enabled）。 }
  if (FReg <> 'Sound') and (MIPlay <> nil) then
    MIPlay.Enabled := False
  else if MIPlay <> nil then
    MIPlay.Enabled := True;
  if MIViewReference <> nil then
    MIViewReference.Enabled := (FReg = 'Image') or (FReg = 'Text') or
      (FReg = 'Video');
  if MIUTF8codes <> nil then
    MIUTF8codes.Enabled := SelRow >= 0;
  if MIEditTranslation <> nil then
    MIEditTranslation.Enabled := False;   { 翻译注册表没解出来 }
  RegNote(Format('[PopupMenu1Popup] family=%s rows=%d selected=%d',
    [FReg, Length(FRows), SelCount]));
  WiredAction(Sender, 'PopupMenu1Popup');
end;

procedure TRegistryForm.RandomButtonClick(Sender: TObject);
var
  row: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RandomButtonClick');
    Exit;
  end;
  if Length(FRows) = 0 then
    ShowInfo('Random pick', 'The registry view is empty.', mtInformation)
  else
  begin
    row := Random(Length(FRows));
    JumpToRow(row);
    SelSet(FRows[row].Member, True);
    SyncChecks;
    RegNote(Format('[RandomButtonClick] family=%s random member %d (view index %d of %d)',
      [FReg, FRows[row].Member, row + 1, Length(FRows)]));
  end;
  WiredAction(Sender, 'RandomButtonClick');
end;

procedure TRegistryForm.RightPanelClick(Sender: TObject);
begin
  { RightPanel 空白处点击：原版只是把焦点从列表移开，没有动作。 }
end;

procedure TRegistryForm.SubSetClick(Sender: TObject);
begin
  { SubSet —— Hint: "View the subsequent subset in registry subset
    hierarchy"。本版的 registry 子集 = subsets\registry\<族>*.sub，
    按名字顺序循环切到下一个，并按里面的成员号过滤视图。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SubSetClick');
    Exit;
  end;
  DoRegistrySubsetStep(1);
  WiredAction(Sender, 'SubSetClick');
end;

procedure TRegistryForm.SuperSetClick(Sender: TObject);
begin
  { SuperSet —— Hint: "View the superset of the current registry subset"。
    本版的「超集」= 回到整族（rvAll 视图）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SuperSetClick');
    Exit;
  end;
  FSubsetMembers := nil;
  DoBrowseTo(rvAll);
  RegNote(Format('[SuperSetClick] family=%s -> whole registry (%d rows)',
    [FReg, Length(FRows)]));
  WiredAction(Sender, 'SuperSetClick');
end;

procedure TRegistryForm.UnCheckBtnClick(Sender: TObject);
begin
  { UnCheckBtn —— 同上，用「没勾选」的成员。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UnCheckBtnClick');
    Exit;
  end;
  DoWriteRegistrySubset(False);
  WiredAction(Sender, 'UnCheckBtnClick');
end;

procedure TRegistryForm.ViewButtonClick(Sender: TObject);
begin
  { ViewButton —— Hint: "View the currently selected element using the
    selected registry member (or first element on the list if none
    selected)"。取选中成员链上的第一个元素，写成单元素子集并开浏览器
    （浏览器实例不能提前接收过滤条件：uBrowser 依赖本单元，反向会成环）。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewButtonClick');
    Exit;
  end;
  DoViewMemberElement;
  WiredAction(Sender, 'ViewButtonClick');
end;


{ ==================================================================== }
{ R16：子集 / 索引 / 文本改写 / 只读信息 的真实现                          }
{ ==================================================================== }

function TRegistryForm.LiveMemberIds: TSMIntArray;
var
  mem, rtx, lst, ptr: TBytes;
  i, n, k: Integer;
begin
  SetLength(Result, 0);
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
    Exit;
  n := RegMemberCount(mem);
  k := 0;
  for i := 1 to n do
  begin
    { 判活统一用 rtxOffset > 0（Link/Reference 族也适用） }
    if RegGetI32(mem, (i - 1) * SM_REG_MEMREC + 10) <= 0 then
      Continue;
    SetLength(Result, k + 1);
    Result[k] := i;
    Inc(k);
  end;
end;

function TRegistryForm.MemberTextStr(AMember: Integer): string;
var
  mem, rtx, lst, ptr: TBytes;
begin
  Result := '';
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
    Exit;
  Result := RBytesStr(RegMemberText(mem, rtx, AMember));
end;

function TRegistryForm.ChainOfMember(AMember: Integer): TSMIntArray;
var
  mem, rtx, lst, ptr: TBytes;
begin
  SetLength(Result, 0);
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
    Exit;
  if (AMember < 1) or (AMember * SM_REG_MEMREC > Length(mem)) then
    Exit;
  Result := ChainSlots(lst, RegGetI32(mem, (AMember - 1) * SM_REG_MEMREC + 18));
end;

function TRegistryForm.UnionElementsOfMembers(const AMembers: TSMIntArray): TSMIntArray;
var
  i, j, n: Integer;
  chain: TSMIntArray;
  seen: string;
  s: string;
  dup: Boolean;
begin
  SetLength(Result, 0);
  n := 0;
  seen := '|';
  for i := 0 to High(AMembers) do
  begin
    chain := ChainOfMember(AMembers[i]);
    for j := 0 to High(chain) do
    begin
      s := '|' + IntToStr(chain[j]) + '|';
      dup := Pos(s, seen) > 0;
      if dup then
        Continue;
      seen := seen + IntToStr(chain[j]) + '|';
      SetLength(Result, n + 1);
      Result[n] := chain[j];
      Inc(n);
    end;
  end;
end;

function TRegistryForm.SubsetFilePath(const AName: string): string;
var
  fn: string;
begin
  fn := Trim(AName);
  if fn = '' then
    fn := 'learn';
  if not SameText(ExtractFileExt(fn), '.sub') then
    fn := fn + '.sub';
  Result := IncludeTrailingPathDelimiter(FRoot) + 'subsets' + PathDelim + fn;
end;

function TRegistryForm.RegistrySubsetDir: string;
var
  d: string;
begin
  d := IncludeTrailingPathDelimiter(FRoot) + 'subsets' + PathDelim + 'registry';
  if not DirectoryExists(d) then
    ForceDirectories(d);
  Result := IncludeTrailingPathDelimiter(d);
end;

function TRegistryForm.ReadElementSubset(const AName: string;
  out AIds: TSMIntArray): Boolean;
var
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  SetLength(AIds, 0);
  if not RLoad(SubsetFilePath(AName), data) then
    Exit;
  n := Length(data) div 4;
  SetLength(AIds, n);
  for i := 0 to n - 1 do
    AIds[i] := RGetI32(data, i * 4);
  Result := True;
end;

function TRegistryForm.WriteInt32File(const APath: string;
  const AIds: TSMIntArray): Boolean;
var
  data: TBytes;
  i: Integer;
begin
  SetLength(data, Length(AIds) * 4);
  for i := 0 to High(AIds) do
    RPutI32(data, i * 4, AIds[i]);
  Result := RSave(APath, data);
end;

function TRegistryForm.OpenBrowserNow: Boolean;
begin
  Result := False;
  if RegSilent then
  begin
    RegNote('[browser] silent: browser window not opened');
    Exit;
  end;
  try
    Result := OpenRebuiltForm('TBrowser');
  except
    on E: Exception do
      RegNote('[browser] open failed: ' + E.Message);
  end;
end;

{ BrowseBtn：把勾选成员链上的元素写成子集，再开浏览器。 }
procedure TRegistryForm.DoBrowseUsers;
var
  ids: TSMIntArray;
  path: string;
begin
  ids := UnionElementsOfMembers(SelectedMembers);
  if Length(ids) = 0 then
  begin
    ShowInfo('Browse', 'No element is linked to the selected member(s).',
      mtInformation);
    Exit;
  end;
  path := SubsetFilePath('reg-' + FReg + '-users');
  if not WriteInt32File(path, ids) then
  begin
    ShowInfo('Browse', 'Cannot write ' + path, mtError);
    Exit;
  end;
  RegNote(Format('[BrowseBtnClick] family=%s members=%d elements=%d subset=%s',
    [FReg, Length(SelectedMembers), Length(ids), path]));
  ShowInfo('Browse',
    Format('%d element(s) used by %d member(s) written to:' + LineEnding + '%s',
      [Length(ids), Length(SelectedMembers), path]) + LineEnding + LineEnding +
    'Open the browser and load this subset (Child > Subset / tools > Load ' +
    'subset). The browser unit depends on this unit, so the filter cannot be ' +
    'passed in at creation time.', mtInformation);
  OpenBrowserNow;
end;

{ ViewButton：显示选中成员链上的第一个元素。 }
procedure TRegistryForm.DoViewMemberElement;
var
  row, member, slot: Integer;
  chain: TSMIntArray;
  path: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('View', 'Select a registry member first.', mtInformation);
    Exit;
  end;
  member := FRows[row].Member;
  chain := ChainOfMember(member);
  if Length(chain) = 0 then
  begin
    ShowInfo('View', Format('Member %d has no element in its chain.', [member]),
      mtInformation);
    Exit;
  end;
  slot := chain[0];
  path := SubsetFilePath('reg-' + FReg + '-member-' + IntToStr(member));
  if WriteInt32File(path, chain) then
    RegNote(Format('[ViewButtonClick] member %d -> element %d, subset %s',
      [member, slot, path]))
  else
    RegNote(Format('[ViewButtonClick] member %d -> element %d (subset write failed)',
      [member, slot]));
  ShowInfo('View',
    Format('Member %d is used by %d element(s).' + LineEnding +
      'First element: %d' + LineEnding + LineEnding +
      'Subset written to:' + LineEnding + '%s',
      [member, Length(chain), slot, path]), mtInformation);
  OpenBrowserNow;
end;

{ CheckBtn / UnCheckBtn：把勾选（或未勾选）的成员号写成 registry 子集。 }
procedure TRegistryForm.DoWriteRegistrySubset(ASelected: Boolean);
var
  ids: TSMIntArray;
  i, n, step: Integer;
  dir, path: string;
begin
  SetLength(ids, 0);
  n := 0;
  for i := 0 to High(FRows) do
    if IsSel(FRows[i].Member) = ASelected then
    begin
      SetLength(ids, n + 1);
      ids[n] := FRows[i].Member;
      Inc(n);
    end;
  if n = 0 then
  begin
    if ASelected then
      ShowInfo('Registry subset', 'No member is selected.', mtInformation)
    else
      ShowInfo('Registry subset', 'Every member is selected.', mtInformation);
    Exit;
  end;
  dir := RegistrySubsetDir;
  step := 1;
  repeat
    path := dir + FReg + '-sel-' + IntToStr(step) + '.sub';
    Inc(step);
  until (not FileExists(path)) or (step > 999);
  if not WriteInt32File(path, ids) then
  begin
    ShowInfo('Registry subset', 'Cannot write ' + path, mtError);
    Exit;
  end;
  RegNote(Format('[%s] family=%s members=%d file=%s',
    [IIf(ASelected, 'CheckBtnClick', 'UnCheckBtnClick'), FReg, n, path]));
  ShowInfo('Registry subset',
    Format('%d member number(s) written to:' + LineEnding + '%s' + LineEnding +
      LineEnding + 'This build stores registry subsets as int32 member numbers ' +
      'under subsets\\registry\\.', [n, path]), mtInformation);
end;

{ Match to subset：成员链与元素子集相交 -> 勾选 + 切到 selected 视图。 }
procedure TRegistryForm.DoMatchToSubset;
var
  subName: string;
  elIds, chain: TSMIntArray;
  i, j, n: Integer;
  hit: Boolean;
begin
  if not AskText('Match to subset', 'Element subset name (in subsets\\):',
    'learn', subName) then
    Exit;
  if not ReadElementSubset(subName, elIds) then
  begin
    ShowInfo('Match to subset', 'Cannot read element subset: ' + subName, mtError);
    Exit;
  end;
  SelClear;
  n := 0;
  for i := 0 to High(FRows) do
  begin
    chain := ChainOfMember(FRows[i].Member);
    hit := False;
    for j := 0 to High(chain) do
      if IntArrayHas(elIds, chain[j]) then
      begin
        hit := True;
        Break;
      end;
    if hit then
    begin
      SelSet(FRows[i].Member, True);
      Inc(n);
    end;
  end;
  SyncChecks;
  RegNote(Format('[MIMatchToSubsetClick] family=%s subset=%s elements=%d members=%d',
    [FReg, subName, Length(elIds), n]));
  if n = 0 then
    ShowInfo('Match to subset', Format('No member of %s is used by the %d '
      + 'element(s) in subset "%s".', [FReg, Length(elIds), subName]), mtInformation)
  else
    DoBrowseTo(rvSelected);
end;

{ SubSet：在本族已有的 registry 子集之间循环。 }
procedure TRegistryForm.DoRegistrySubsetStep(ADelta: Integer);
var
  sr: TSearchRec;
  names: TStringList;
  i, nextIdx: Integer;
  data: TBytes;
  ids: TSMIntArray;
  n: Integer;
  want: string;
begin
  names := TStringList.Create;
  try
    if FindFirst(RegistrySubsetDir + FReg + '*.sub', faAnyFile, sr) = 0 then
    begin
      repeat
        if (sr.Attr and faDirectory) = 0 then
          names.Add(sr.Name);
      until FindNext(sr) <> 0;
      FindClose(sr);
    end;
    if names.Count = 0 then
    begin
      ShowInfo('Subset', Format('No registry subset for the %s family yet. '
        + 'Create one with CheckBtn / UnCheckBtn.', [FReg]), mtInformation);
      Exit;
    end;
    names.Sort;
    nextIdx := FSubsetStep + ADelta;
    if nextIdx < 0 then
      nextIdx := names.Count - 1;
    if nextIdx >= names.Count then
      nextIdx := 0;
    FSubsetStep := nextIdx;
    want := RegistrySubsetDir + names[nextIdx];
    if not RLoad(want, data) then
    begin
      ShowInfo('Subset', 'Cannot read ' + want, mtError);
      Exit;
    end;
    n := Length(data) div 4;
    SetLength(ids, n);
    for i := 0 to n - 1 do
      ids[i] := RGetI32(data, i * 4);
    FSubsetMembers := ids;
    { 只显示这些成员：勾选它们并切到 selected 视图 }
    SelClear;
    for i := 0 to High(ids) do
      SelSet(ids[i], True);
    SyncChecks;
    DoBrowseTo(rvSelected);
    RegNote(Format('[SubSetClick] family=%s subset=%s members=%d',
      [FReg, names[nextIdx], n]));
  finally
    names.Free;
  end;
end;

{ 把一条新文本写进当前族：rtx 尾部追加 <text>#0<i32 member>#1，
  mem 的 rtxOffset/rtxLength 指过去，再重建 ptr。逐条写，失败就中断。 }
function TRegistryForm.ReplaceMemberText(AMember: Integer;
  const ANewText: string; out AMsg: string): Boolean;
var
  mem, rtx, lst, ptr, blob, all: TBytes;
  base, oldOff, newOff, txtLen, blobLen, i: Integer;
  changedFiles: string;
begin
  Result := False;
  AMsg := '';
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    AMsg := 'cannot read registry\' + FReg + '.*';
    Exit;
  end;
  base := (AMember - 1) * SM_REG_MEMREC;
  if (AMember < 1) or (base + SM_REG_MEMREC > Length(mem)) then
  begin
    AMsg := 'member out of range';
    Exit;
  end;
  oldOff := RegGetI32(mem, base + 10);
  if oldOff <= 0 then
  begin
    AMsg := 'member is a tombstone';
    Exit;
  end;
  txtLen := Length(ANewText);
  blobLen := txtLen + SM_REG_TRAIL;
  SetLength(blob, blobLen);
  for i := 0 to txtLen - 1 do
    blob[i] := Ord(ANewText[i + 1]);
  blob[txtLen] := 0;
  RegPutI32(blob, txtLen + 1, AMember);
  blob[txtLen + 5] := 1;
  newOff := Length(rtx) + 1;
  SetLength(all, Length(rtx) + blobLen);
  if Length(rtx) > 0 then
    Move(rtx[0], all[0], Length(rtx));
  Move(blob[0], all[Length(rtx)], blobLen);
  rtx := all;
  RegPutI32(mem, base + 10, newOff);
  RegPutI32(mem, base + 14, blobLen);
  ptr := BuildPtrIndex;
  if not RegWriteFamily(FRoot, FReg, mem, rtx, lst, ptr, changedFiles, AMsg) then
    Exit;
  AMsg := Format('member %d rewritten (wrote %s)', [AMember, changedFiles]);
  Result := True;
end;

{ ptr = 活成员的成员号，按文本的字节序升序（TStringList.CaseSensitive）。 }
function TRegistryForm.BuildPtrIndex: TBytes;
var
  mem, rtx, lst, ptr: TBytes;
  i, n, k: Integer;
  sl: TStringList;
  ids: TSMIntArray;
  txt: string;
begin
  Result := nil;
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
    Exit;
  sl := TStringList.Create;
  try
    sl.CaseSensitive := True;
    sl.Sorted := True;
    sl.Duplicates := dupAccept;
    n := RegMemberCount(mem);
    for i := 1 to n do
      if RegGetI32(mem, (i - 1) * SM_REG_MEMREC + 10) > 0 then
      begin
        txt := RBytesStr(RegMemberText(mem, rtx, i));
        sl.AddObject(txt, TObject(PtrUInt(i)));
      end;
    SetLength(Result, sl.Count * SM_REG_PTRREC);
    for k := 0 to sl.Count - 1 do
      RPutI32(Result, k * SM_REG_PTRREC, Integer(PtrUInt(sl.Objects[k])));
  finally
    sl.Free;
  end;
end;

procedure TRegistryForm.DoReindexPtr;
var
  mem, rtx, lst, ptr, newPtr: TBytes;
  changedFiles, err: string;
  i, n: Integer;
  ids: TSMIntArray;
begin
  if not ConfirmOp('Repair',
    'Reindex registry\' + FReg + '.ptr from the member texts?' + LineEnding +
    LineEnding + 'Only .ptr is rewritten; .mem / .rtx / .lst stay byte-identical.') then
    Exit;
  if not RegReadFamily(FRoot, FReg, mem, rtx, lst, ptr) then
  begin
    ShowInfo('Repair', 'Cannot read registry\' + FReg + '.*', mtError);
    Exit;
  end;
  newPtr := BuildPtrIndex;
  if newPtr = nil then
  begin
    ShowInfo('Repair', 'Cannot build the index.', mtError);
    Exit;
  end;
  if not RegWriteFamily(FRoot, FReg, mem, rtx, lst, newPtr, changedFiles, err) then
  begin
    ShowInfo('Repair', 'Write failed: ' + err, mtError);
    Exit;
  end;
  SetLength(ids, Length(newPtr) div 4);
  n := 0;
  for i := 0 to High(ids) do
    if RegGetI32(newPtr, i * 4) > 0 then
      Inc(n);
  RegNote(Format('[MIRecoverClick] family=%s reindexed %d member(s), wrote=%s',
    [FReg, n, changedFiles]));
  ShowInfo('Repair', Format('registry\%s.ptr reindexed: %d member(s).',
    [FReg, n]), mtInformation);
end;

procedure TRegistryForm.DoReplaceEverywhere;
var
  find, repl, oldTxt, newTxt, msg: string;
  ids: TSMIntArray;
  i, replaced: Integer;
begin
  if not AskText('Search and replace', 'Find text:', '', find) then
    Exit;
  if Trim(find) = '' then
  begin
    ShowInfo('Search and replace', 'The search text is empty.', mtWarning);
    Exit;
  end;
  if not AskText('Search and replace', 'Replace with:', '', repl) then
    Exit;
  if not ConfirmOp('Search and replace',
    Format('Replace "%s" with "%s" in every live member of the %s registry?' +
      LineEnding + LineEnding + 'This rewrites registry\%s.rtx / .mem / .ptr.',
      [find, repl, FReg, FReg])) then
    Exit;
  ids := LiveMemberIds;
  replaced := 0;
  for i := 0 to High(ids) do
  begin
    oldTxt := MemberTextStr(ids[i]);
    if Pos(UpperCase(find), UpperCase(oldTxt)) = 0 then
      Continue;
    newTxt := StringReplace(oldTxt, find, repl, [rfReplaceAll, rfIgnoreCase]);
    if newTxt = oldTxt then
      Continue;
    if ReplaceMemberText(ids[i], newTxt, msg) then
    begin
      Inc(replaced);
      RegNote(Format('[MIReplaceClick] member %d: "%s" -> "%s"',
        [ids[i], Copy(oldTxt, 1, 40), Copy(newTxt, 1, 40)]));
    end
    else
      RegNote(Format('[MIReplaceClick] member %d failed: %s', [ids[i], msg]));
  end;
  Rebuild;
  RegNote(Format('[MIReplaceClick] family=%s members=%d replaced=%d',
    [FReg, Length(ids), replaced]));
  ShowInfo('Search and replace',
    Format('"%s" -> "%s": %d member(s) rewritten in the %s registry.',
      [find, repl, replaced, FReg]), mtInformation);
end;

{ URL 规范化：scheme/host 小写、去首尾空白、去结尾标点。 }
function TRegistryForm.NormalizeUrl(const S: string): string;
var
  u, scheme, rest, host, path: string;
  p, q: Integer;
begin
  u := Trim(S);
  p := Pos('://', u);
  if p = 0 then
    Exit(u);
  scheme := LowerCase(Copy(u, 1, p - 1));
  rest := Copy(u, p + 3, MaxInt);
  q := Pos('/', rest);
  if q = 0 then
  begin
    host := rest;
    path := '';
  end
  else
  begin
    host := Copy(rest, 1, q - 1);
    path := Copy(rest, q, MaxInt);
  end;
  host := LowerCase(host);
  if host = '' then
    Exit(u);
  Result := scheme + '://' + host + path;
  while (Length(Result) > 0) and (Result[Length(Result)] in ['.', ',', ';',
    ')', ']', '"', '''', '>']) do
    Result := Copy(Result, 1, Length(Result) - 1);
end;

procedure TRegistryForm.DoNormalizeURLs;
var
  ids: TSMIntArray;
  i, normalized: Integer;
  oldTxt, newTxt, msg: string;
begin
  ids := LiveMemberIds;
  normalized := 0;
  for i := 0 to High(ids) do
  begin
    oldTxt := MemberTextStr(ids[i]);
    if not (Pos('http://', LowerCase(oldTxt)) = 1) and
       not (Pos('https://', LowerCase(oldTxt)) = 1) then
      Continue;
    newTxt := NormalizeUrl(oldTxt);
    if newTxt = oldTxt then
      Continue;
    if ReplaceMemberText(ids[i], newTxt, msg) then
    begin
      Inc(normalized);
      RegNote(Format('[MINormalizeURLsClick] member %d: "%s" -> "%s"',
        [ids[i], Copy(oldTxt, 1, 50), Copy(newTxt, 1, 50)]));
    end;
  end;
  Rebuild;
  RegNote(Format('[MINormalizeURLsClick] family=%s scanned=%d normalized=%d',
    [FReg, Length(ids), normalized]));
  ShowInfo('Normalize URLs', Format('%d URL member(s) normalized out of %d.',
    [normalized, Length(ids)]), mtInformation);
end;

procedure TRegistryForm.DoPasteOver;
var
  txt, msg: string;
  ids: TSMIntArray;
  i, ok: Integer;
begin
  if SelCount = 0 then
  begin
    ShowInfo('Paste over', 'Check the members to overwrite first.', mtInformation);
    Exit;
  end;
  txt := '';
  if RegSilent then
    txt := RegNextText('')
  else
    txt := Clipboard.AsText;
  if txt = '' then
  begin
    ShowInfo('Paste over', 'The clipboard is empty.', mtInformation);
    Exit;
  end;
  if not ConfirmOp('Paste over',
    Format('Overwrite the text of %d checked member(s) with:' + LineEnding +
      LineEnding + '%s', [SelCount, Copy(txt, 1, 200)])) then
    Exit;
  ids := SelectedMembers;
  ok := 0;
  for i := 0 to High(ids) do
    if ReplaceMemberText(ids[i], txt, msg) then
      Inc(ok)
    else
      RegNote(Format('[MIPasteOverClick] member %d failed: %s', [ids[i], msg]));
  Rebuild;
  RegNote(Format('[MIPasteOverClick] family=%s overwritten=%d of %d',
    [FReg, ok, Length(ids)]));
  ShowInfo('Paste over', Format('%d member(s) overwritten.', [ok]), mtInformation);
end;

{ Encoding：名字的 UTF-8 字节与码点。 }
procedure TRegistryForm.ShowMemberUtf8;
var
  row, i, cp: Integer;
  nm2, s: string;
  b, b2, b3, b4: Byte;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Encoding', 'Select a registry member first.', mtInformation);
    Exit;
  end;
  nm2 := FRows[row].Name;
  s := Format('Member %d name (UTF-8):', [FRows[row].Member]) + LineEnding;
  i := 1;
  while i <= Length(nm2) do
  begin
    b := Ord(nm2[i]);
    if b < $80 then
    begin
      cp := b;
      s := s + Format('  U+%04X  1 byte  %02X   %s', [cp, b, nm2[i]]) + LineEnding;
      Inc(i);
    end
    else if (b and $E0) = $C0 then
    begin
      b2 := Ord(nm2[i + 1]);
      cp := ((b and $1F) shl 6) or (b2 and $3F);
      s := s + Format('  U+%04X  2 bytes %02X %02X', [cp, b, b2]) + LineEnding;
      Inc(i, 2);
    end
    else if (b and $F0) = $E0 then
    begin
      b2 := Ord(nm2[i + 1]);
      b3 := Ord(nm2[i + 2]);
      cp := ((b and $0F) shl 12) or ((b2 and $3F) shl 6) or (b3 and $3F);
      s := s + Format('  U+%04X  3 bytes %02X %02X %02X', [cp, b, b2, b3]) + LineEnding;
      Inc(i, 3);
    end
    else
    begin
      b2 := Ord(nm2[i + 1]);
      b3 := Ord(nm2[i + 2]);
      b4 := Ord(nm2[i + 3]);
      cp := ((b and $07) shl 18) or ((b2 and $3F) shl 12) or
            ((b3 and $3F) shl 6) or (b4 and $3F);
      s := s + Format('  U+%05X  4 bytes %02X %02X %02X %02X',
        [cp, b, b2, b3, b4]) + LineEnding;
      Inc(i, 4);
    end;
  end;
  RegNote(Format('[MIUTF8codesClick] family=%s member=%d bytes=%d',
    [FReg, FRows[row].Member, Length(nm2)]));
  ShowInfo('Encoding', s, mtInformation);
end;

{ Reference：找引用链和本成员链相交的 Reference 成员。 }
procedure TRegistryForm.ShowMemberReference;
var
  row: Integer;
  mem, rtx, lst, ptr, rmem, rrtx, rlst, rptr: TBytes;
  base, i, n, j, k: Integer;
  mine, theirs: TSMIntArray;
  found: Boolean;
  s, nm: string;
begin
  row := SelRow;
  if (row < 0) or (row > High(FRows)) then
  begin
    ShowInfo('Reference', 'Select a registry member first.', mtInformation);
    Exit;
  end;
  mine := ChainOfMember(FRows[row].Member);
  if Length(mine) = 0 then
  begin
    ShowInfo('Reference', 'This member is not linked to any element.',
      mtInformation);
    Exit;
  end;
  if not RegReadFamily(FRoot, 'Reference', rmem, rrtx, rlst, rptr) then
  begin
    ShowInfo('Reference', 'This collection has no registry\Reference.*',
      mtInformation);
    Exit;
  end;
  s := '';
  n := RegMemberCount(rmem);
  for i := 1 to n do
  begin
    if RegGetI32(rmem, (i - 1) * SM_REG_MEMREC + 10) <= 0 then
      Continue;
    theirs := ChainSlots(rlst, RegGetI32(rmem, (i - 1) * SM_REG_MEMREC + 18));
    found := False;
    for j := 0 to High(theirs) do
      for k := 0 to High(mine) do
        if theirs[j] = mine[k] then
        begin
          found := True;
          Break;
        end;
    if found then
    begin
      nm := RegMemberName(rmem, rrtx, i);
      s := s + Format('Reference member %d: %s', [i, Copy(nm, 1, 300)]) +
        LineEnding;
    end;
  end;
  if s = '' then
    s := 'No Reference member points at the same element(s).';
  RegNote(Format('[MIViewReferenceClick] family=%s member=%d refs=%d',
    [FReg, FRows[row].Member, Length(s)]));
  ShowInfo('Reference', s, mtInformation);
end;

initialization
  if GetClass('TRegistryForm') = nil then
    RegisterClass(TRegistryForm);

end.

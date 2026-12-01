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
    事件（FormPaint/FormResize/…）保持静默空实现（不能弹窗，会疯狂刷屏）。 }
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smcollection, smcompon, smtemplate, smtextreg, smmedia, smsettings;

type
  { MemberListBox 一行的结构化数据（FRows[SelRow]）。 }
  TRegRow = record
    Member: Integer;      { 成员号（1 基） }
    Name: string;
    ColType: string;      { 组件类型串 / linkType }
    ComponPos: Integer;   { componPos 或文件槽位 }
    UseCount: Integer;
    LstRelated: Integer;  { 引用链头（Template 用） }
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
    function  SelRow: Integer;
    function  AskElementSlot: Integer;
    procedure Rebuild;
    procedure BuildTemplateRows(coll: TSMCollection);
    procedure BuildFamilyRows(const AFamily: string);
    procedure UpdateStatus;
    procedure SelectCurrent;
    procedure ShowInfo(const ATitle, AText: string; AKind: TMsgDlgType);
    { 模板编辑（字节级，见文件头） }
    procedure DoRename;
    procedure DoDelete;
    procedure DoCopy;
    procedure DoGeometry;
    procedure DoApply;
    procedure DoSaveAs;
    procedure DoListUsers;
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
  MessageDlg(ATitle, AText, AKind, [mbOK], 0);
end;

function TRegistryForm.AskElementSlot: Integer;
var
  s: string;
begin
  Result := 0;
  s := '1';
  if InputQuery('Element slot', 'Apply to which element slot (1-based):', s) then
    Result := StrToIntDef(Trim(s), 0)
  else
    Result := 0;
end;

procedure TRegistryForm.BuildTemplateRows(coll: TSMCollection);
var
  ts: TSMTemplates;
  i, n, k: Integer;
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
    Inc(n);
  end;
end;

procedure TRegistryForm.BuildFamilyRows(const AFamily: string);
var
  coll: TSMCollection;
  items: TSMMediaItems;
  mem, rtx: TBytes;
  recs: TSMTextMem;
  kind: TSMMediaKind;
  i, n: Integer;
begin
  n := 0;
  SetLength(FRows, 0);
  if AFamily = 'Text' then
  begin
    if RLoad(RRegPath(FRoot, 'Text', 'mem'), mem) and
       RLoad(RRegPath(FRoot, 'Text', 'rtx'), rtx) then
    begin
      recs := ParseMem(mem);
      for i := 0 to High(recs) do
      begin
        if recs[i].LinkType = 0 then
          Continue;
        SetLength(FRows, n + 1);
        FRows[n].Member := recs[i].Member;
        FRows[n].Name := RBytesStr(MemberTextById(mem, rtx, recs[i].Member));
        FRows[n].ColType := 'link' + IntToStr(recs[i].LinkType);
        FRows[n].ComponPos := recs[i].RtxOffset;
        FRows[n].UseCount := recs[i].UseCount;
        FRows[n].LstRelated := recs[i].LstRelated;
        Inc(n);
      end;
    end;
    Exit;
  end;

  if (AFamily = 'Image') or (AFamily = 'Sound') or (AFamily = 'Video') then
  begin
    if AFamily = 'Image' then kind := mkImage
    else if AFamily = 'Sound' then kind := mkSound
    else kind := mkVideo;
    coll := TSMCollection.Create(FRoot);
    try
      if coll.Load and ListMedia(coll, kind, items) then
        for i := 0 to High(items) do
        begin
          SetLength(FRows, n + 1);
          FRows[n].Member := items[i].Member;
          FRows[n].Name := items[i].Name;
          FRows[n].ColType := LowerCase(AFamily);
          FRows[n].ComponPos := items[i].Size;
          FRows[n].UseCount := 0;
          FRows[n].LstRelated := 0;
          Inc(n);
        end;
    finally
      coll.Free;
    end;
  end;
end;

procedure TRegistryForm.Rebuild;
var
  coll: TSMCollection;
  i: Integer;
  synthetic: TComponent;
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

      MemberListBox.Items.Insert(0, HeaderText);
      for i := 0 to High(FRows) do
      begin
        MemberListBox.Items.Add(RowText(FRows[i]));
        ComboBox1.Items.Add(FRows[i].Name);
      end;
    finally
      MemberListBox.Items.EndUpdate;
    end;

    Caption := FReg + ' Registry  -  ' + IntToStr(Length(FRows)) + ' members';
    FSelected := -1;
    if MemberListBox.Items.Count > 1 then
    begin
      MemberListBox.ItemIndex := 1;
      FSelected := 1;
    end;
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

{ ================================================================== 事件：窗体 }

procedure TRegistryForm.FormCreate(Sender: TObject);
begin
  FReg := 'Template';
  FRoot := '';
  FSelected := -1;
  FBusy := False;
  SetLength(FRows, 0);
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
begin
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
  DispatchAction(Sender, 'BrowseBtnClick');
end;

procedure TRegistryForm.Button1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'Button1Click');
end;

procedure TRegistryForm.CheckBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'CheckBtnClick');
end;

procedure TRegistryForm.ClearClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ClearClick');
end;

procedure TRegistryForm.ExportButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ExportButtonClick');
end;

procedure TRegistryForm.FontButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'FontButtonClick');
end;

procedure TRegistryForm.GoClick(Sender: TObject);
begin
  DispatchAction(Sender, 'GoClick');
end;

procedure TRegistryForm.GoNeuralBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'GoNeuralBtnClick');
end;

procedure TRegistryForm.InvPopup1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'InvPopup1Click');
end;

procedure TRegistryForm.MIAddPredefinedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIAddPredefinedClick');
end;

procedure TRegistryForm.MIApplyFilterClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIApplyFilterClick');
end;

procedure TRegistryForm.MIBrowseAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBrowseAllClick');
end;

procedure TRegistryForm.MIBrowseCurrentClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBrowseCurrentClick');
end;

procedure TRegistryForm.MIBrowseSelectedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIBrowseSelectedClick');
end;

procedure TRegistryForm.MICloseClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICloseClick');
end;

procedure TRegistryForm.MIComputeSizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIComputeSizeClick');
end;

procedure TRegistryForm.MICopyPathClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MICopyPathClick');
end;

procedure TRegistryForm.MIDeleteAllMembersClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteAllMembersClick');
end;

procedure TRegistryForm.MIDeleteSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteSubsetClick');
end;

procedure TRegistryForm.MIDeleteUnusedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIDeleteUnusedClick');
end;

procedure TRegistryForm.MIEditMenuClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditMenuClick');
end;

procedure TRegistryForm.MIEditTranslationClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIEditTranslationClick');
end;

procedure TRegistryForm.MIExportTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExportTextClick');
end;

procedure TRegistryForm.MIExternalizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIExternalizeClick');
end;

procedure TRegistryForm.MIFindAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFindAllClick');
end;

procedure TRegistryForm.MIFindFirstClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFindFirstClick');
end;

procedure TRegistryForm.MIFindNextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIFindNextClick');
end;

procedure TRegistryForm.MIGenerateCollectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGenerateCollectionClick');
end;

procedure TRegistryForm.MIGenerateImageReferencesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGenerateImageReferencesClick');
end;

procedure TRegistryForm.MIGoNeuralClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIGoNeuralClick');
end;

procedure TRegistryForm.MIImportFileClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportFileClick');
end;

procedure TRegistryForm.MIImportTextClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIImportTextClick');
end;

procedure TRegistryForm.MIInternalizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIInternalizeClick');
end;

procedure TRegistryForm.MIMatchToSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIMatchToSubsetClick');
end;

procedure TRegistryForm.MINormalizeURLsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MINormalizeURLsClick');
end;

procedure TRegistryForm.MIPasteOverClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPasteOverClick');
end;

procedure TRegistryForm.MIPlayClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIPlayClick');
end;

procedure TRegistryForm.MIRecoverClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIRecoverClick');
end;

procedure TRegistryForm.MIReplaceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIReplaceClick');
end;

procedure TRegistryForm.MISelectAllMembersClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectAllMembersClick');
end;

procedure TRegistryForm.MISelectBMPClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectBMPClick');
end;

procedure TRegistryForm.MISelectBySizeRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectBySizeRangeClick');
end;

procedure TRegistryForm.MISelectEMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectEMLClick');
end;

procedure TRegistryForm.MISelectGIFClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectGIFClick');
end;

procedure TRegistryForm.MISelectHTMLClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectHTMLClick');
end;

procedure TRegistryForm.MISelectIndexRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectIndexRangeClick');
end;

procedure TRegistryForm.MISelectJPGClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectJPGClick');
end;

procedure TRegistryForm.MISelectPositionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectPositionClick');
end;

procedure TRegistryForm.MISelectPositionRangeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectPositionRangeClick');
end;

procedure TRegistryForm.MISelectRTFClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectRTFClick');
end;

procedure TRegistryForm.MISelectTXTClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectTXTClick');
end;

procedure TRegistryForm.MISelectUntranslatedClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectUntranslatedClick');
end;

procedure TRegistryForm.MISelectedSubsetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISelectedSubsetClick');
end;

procedure TRegistryForm.MIShowPathClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIShowPathClick');
end;

procedure TRegistryForm.MISortClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortClick');
end;

procedure TRegistryForm.MISortPriorityClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortPriorityClick');
end;

procedure TRegistryForm.MISortSizeClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISortSizeClick');
end;

procedure TRegistryForm.MISwapSelectionClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MISwapSelectionClick');
end;

procedure TRegistryForm.MIUTF8codesClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUTF8codesClick');
end;

procedure TRegistryForm.MIUnslectAllClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUnslectAllClick');
end;

procedure TRegistryForm.MIUseStatisticsClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIUseStatisticsClick');
end;

procedure TRegistryForm.MIViewReferenceClick(Sender: TObject);
begin
  DispatchAction(Sender, 'MIViewReferenceClick');
end;

procedure TRegistryForm.ModeButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ModeButtonClick');
end;

procedure TRegistryForm.PNG1Click(Sender: TObject);
begin
  DispatchAction(Sender, 'PNG1Click');
end;

procedure TRegistryForm.PopUpButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'PopUpButtonClick');
end;

procedure TRegistryForm.PopupMenu1Popup(Sender: TObject);
begin
  DispatchAction(Sender, 'PopupMenu1Popup');
end;

procedure TRegistryForm.RandomButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RandomButtonClick');
end;

procedure TRegistryForm.RightPanelClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RightPanelClick');
end;

procedure TRegistryForm.SubSetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SubSetClick');
end;

procedure TRegistryForm.SuperSetClick(Sender: TObject);
begin
  DispatchAction(Sender, 'SuperSetClick');
end;

procedure TRegistryForm.UnCheckBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'UnCheckBtnClick');
end;

procedure TRegistryForm.ViewButtonClick(Sender: TObject);
begin
  DispatchAction(Sender, 'ViewButtonClick');
end;

initialization
  if GetClass('TRegistryForm') = nil then
    RegisterClass(TRegistryForm);

end.

unit uElParamDlg;
{$mode objfpc}{$H+}

{ 元素参数对话框（对应原版 Ctrl+Shift+P 的 TElParamDlg）。

  ── 这个单元同时是另外三个对话框（优先级 / 推迟 / 优先级分散）的共用层 ──
  共用层放在这里，是因为边界只允许改这四个 .pas：读写 118 字节元素记录、
  读写 info\priority.sub、改标题记录，都由本单元导出，其他三个 unit 直接 uses。

  ── 原版界面实测（在 F:\Projects\逆向\run3 的隔离副本上抓的） ──────────
  原版 Ctrl+Shift+P 打开 TElParamDlg，字段与顺序：
      Title / Interval / Next repetition / Priority / Ordinal /
      Forgetting index / A-Factor / Group / Template / Comment
      右侧 Element type: Item / Topic / Concept / Task
      底部按钮: History / Difficulty / OK / Cancel / Help
  本单元的 .lfm 就是按这个形状重建的（不能改 .lfm，只能把数据往上填）。

  ── 只写「改动过的字段」 ─────────────────────────────────────────────
  118 字节记录整条读进来，只把用户真正改过的那些字节换掉，其余字节一律原样，
  然后整文件走 smextract.CommitFiles 两阶段落盘（先写 .smextract.tmp，全部成功
  才改名替换，失败按备份还原）。所以「其他字节逐字节不变」是构造出来的，不是
  靠事后检查。

  ── 元素类型只读 ──────────────────────────────────────────────────────
  原版把 Topic 改成 Item 会连带改组件块（compon.dat）和学习行为，本复刻只显示、
  不允许在这里改。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources, TypInfo,
  compat, smactions, smsettings, smcollection, smsched, smnumcodec, smtextreg, smextract,
  uElWind;   { 只为了读 ElWind.CurrentSlot（uElWind 不引用本单元，无循环依赖） }

const
  { 118 字节元素记录里的字段偏移（与 smsched / smnumcodec 一致） }
  EP_TYPE      = 0;     { Byte 0=Topic 1=Item 4=Concept }
  EP_TITLEID   = 2;     { int32，-1 = 空槽 }
  EP_COMPONPOS = 6;     { int32 }
  EP_REPSLONG  = 14;    { int32，reps << 16 }
  EP_CREATED   = 20;    { Double TDateTime }
  EP_AF        = 28;    { 6 字节 A-Factor }
  EP_INTERVAL  = 34;    { 6 字节 interval（天） }
  EP_TEMPLATE  = 61;    { int32 }
  EP_CONCEPT   = 65;    { int32 }
  EP_ORDINAL   = 103;   { 6 字节 ordinal }

  { priority.sub = int32 数组（元素 id = 槽位 = 记录下标 + 1） }
  EP_PRIORITY_ENTRY = 4;

  { Text.mem / Text.ptr 记录长度（smtextreg 里有同名常量，这里给局部起个短名） }
  EP_MEMREC = 30;
  EP_RTX_TAIL = 6;      { <text> 0x00 <int32 member> 0x01 }

type
  TElParamDlg = class(TForm)
    PageControl1: TPageControl;
    ElementTab: TTabSheet;
    Bevel1: TBevel;
    Title: TLabel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    Label7: TLabel;
    Label8: TLabel;
    IntervalBtn: TSpeedButton;
    ChooseDate: TSpeedButton;
    Label13: TLabel;
    IntervalEdit: TEdit;
    NextRepetition: TEdit;
    AFactor: TEdit;
    FI: TEdit;
    Ordinal: TEdit;
    TargetConceptCombo: TComboBox;
    Comment: TMemo;
    ETypeGroup: TRadioGroup;
    TitleEdit: TEdit;
    TemplateCombo: TComboBox;
    PriorityEdit: TEdit;
    TaskTab: TTabSheet;
    Bevel3: TBevel;
    DescriptionLabel: TLabel;
    Label9: TLabel;
    Label10: TLabel;
    ValueLabel: TLabel;
    TimeLabel: TLabel;
    Tasklist: TLabel;
    Label11: TLabel;
    Label12: TLabel;
    Description: TMemo;
    RadioGroup1: TRadioGroup;
    Value: TEdit;
    Time: TEdit;
    TaskPriority: TEdit;
    Introduced: TEdit;
    DeadlineEdit: TEdit;
    Halftime: TEdit;
    TaskCombo: TComboBox;
    DeadlineBtn: TButton;
    HalfTimeBtn: TButton;
    MaxPriority: TEdit;
    Position_Ctl: TEdit;
    ToolBar1: TToolBar;
    ToolButton2: TToolButton;
    HistoryButton: TToolButton;
    ToolButton7: TToolButton;
    FutureButton: TToolButton;
    ToolButton6: TToolButton;
    Difficulty: TToolButton;
    ToolButton8: TToolButton;
    ToolButton1: TToolButton;
    ToolButton4: TToolButton;
    CancelBtn: TToolButton;
    ToolButton3: TToolButton;
    HelpButton: TToolButton;
    ToolButton5: TToolButton;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure CancelClick(Sender: TObject);
    procedure DeadlineBtnClick(Sender: TObject);
    procedure DescriptionKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure DifficultyClick(Sender: TObject);
    procedure ETypeGroupClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure HalfTimeBtnClick(Sender: TObject);
    procedure HelpButtonClick(Sender: TObject);
    procedure HistoryClick(Sender: TObject);
    procedure IntervalBtnClick(Sender: TObject);
    procedure IntervalEditEnter(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
    procedure ParamsKeyPress(Sender: TObject; var AKey: Char);
    procedure RadioGroup1Click(Sender: TObject);
    procedure TargetConceptComboChange(Sender: TObject);
    procedure TargetConceptComboClick(Sender: TObject);
    procedure TargetConceptComboDropDown(Sender: TObject);
    procedure TargetConceptComboEnter(Sender: TObject);
    procedure TargetConceptComboKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure TargetConceptComboKeyPress(Sender: TObject; var AKey: Char);
    procedure TaskComboChange(Sender: TObject);
    procedure TaskComboClick(Sender: TObject);
    procedure TaskComboDropDown(Sender: TObject);
    procedure TaskComboEnter(Sender: TObject);
    procedure TaskComboKeyPress(Sender: TObject; var AKey: Char);
    procedure TemplateComboChange(Sender: TObject);
    procedure TemplateComboEnter(Sender: TObject);
    procedure TemplateComboKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure TemplateComboKeyPress(Sender: TObject; var AKey: Char);
    procedure TitleClick(Sender: TObject);
    procedure TitleEditKeyPress(Sender: TObject; var AKey: Char);
  private
    FRec: TBytes;               { 读进来的 118 字节原记录 }
    FRecId: Integer;            { 元素 id（= 1 基槽位） }
    FRoot: string;
    FLoadTitle: string;
    FLoadAF: Double;
    FLoadInterval: Double;
    FLoadOrdinal: Double;
    FLoadOK: Boolean;
    procedure LoadElement;
    function SaveElement: Boolean;
    procedure SetStatus(const S: string);
  public
    property ElementId: Integer read FRecId;
    property Root: string read FRoot;
  end;

var
  ElParamDlg: TElParamDlg;

{ ═══════════════════════════════════════════════════════════════════════════
  共用层：四个对话框都用这些
  ═══════════════════════════════════════════════════════════════════════════ }

var
  { 显式指定的目标（谁来打开对话框谁写；空 = 走下面的解析链） }
  SMDlgRoot: string = '';
  SMDlgElementId: Integer = 0;

{ 指定目标集合与元素（1 基元素 id）。 }
procedure SetParamTarget(const ARoot: string; AElementId: Integer);

{ 批处理/自测开关：为 True 时这四个对话框不弹模态框，消息改走 sm19runtime.log。
  测试程序 testparamdlg 会把它置 True，否则无人值守时会卡在消息框上。 }
procedure DlgNote(const ATitle, AMsg: string);

{ smactions.OpenRebuiltForm 在 ShowModal 之前会调 smsettings.PopulateForm，
  而 PopulateForm 在「窗体上找不到 treeview/grid/listbox」时会自己造一个
  alClient 的只读 TMemo（Name = SMSyntheticViewer）盖住整个窗口，把真正的
  控件全部遮住。真正的数据我们自己会填，所以把这个占位控件拆掉。 }
procedure StripSyntheticViewer(AForm: TForm);

var
  SMDlgSilent: Boolean = False;

{ 解析目标集合：SMDlgRoot -> smsettings.CollectionRootFor -> --open= ->
  --param-root= -> 当前目录下一个有 info\ElementInfo.dat 的子目录。 }
function DlgRoot: string;

{ 解析目标元素 id：SMDlgElementId -> ElWind.CurrentSlot（运行期按名字取，
  不引入 uElWind 的编译期依赖）-> --slot= -> 2。 }
function DlgElementId: Integer;

function PathElementInfo(const ARoot: string): string;
function PathPrioritySub(const ARoot: string): string;
function PathTextRtx(const ARoot: string): string;
function PathTextMem(const ARoot: string): string;
function PathTextPtr(const ARoot: string): string;

function ReadWholeFile(const APath: string; out Data: TBytes): Boolean;
{ 单文件两阶段落盘（内部就是 smextract.CommitFiles，一个文件的特例） }
function CommitOneFile(const APath: string; const Data: TBytes; out Err: string): Boolean;

{ 记录字段的小工具（四个对话框共用） }
function GetI32(const D: TBytes; Off: Integer): LongInt;
procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt);
function BytesOf(const D: TBytes; Off, Len: Integer): TBytes;
procedure Put6(var Rec: TBytes; Off: Integer; const Six: TBytes);

{ 活元素 id 列表（1 基），按记录顺序 }
function LiveElementIds(const ARoot: string): TIntArray;

{ 读一条元素记录。AElementId 是 1 基（= 记录下标 + 1，= titleTextId 身份空间） }
function ReadElementRec(const ARoot: string; AElementId: Integer; out Rec: TBytes;
  out Err: string): Boolean;

{ 提交一条元素记录：只把这一条 118 字节替换掉，其余记录逐字节不动 }
function CommitElementRec(const ARoot: string; AElementId: Integer;
  const NewRec: TBytes; out Err: string): Boolean;

{ ── priority.sub（实测语义见报告） ──────────────────────────────────────
  4 字节小端元素 id 数组，下标 0 = 队首 = 最高优先级；覆盖全部活元素；
  Position = 下标 + 1；Percent = 100 * 下标 / (总数 - 1)。 }
function ReadQueue(const ARoot: string; out Ids: TIntArray): Boolean;
function WriteQueue(const ARoot: string; const Ids: TIntArray; out Err: string): Boolean;
function QueuePositionOf(const Ids: TIntArray; AElementId: Integer): Integer;
function QueuePercentOfPosition(APosition, ATotal: Integer): Double;
function QueuePositionOfPercent(APercent: Double; ATotal: Integer): Integer;
{ 把 AElementId 挪到 APosition（1 基），其余顺移；元素不在队列里返回 False }
function QueueMove(const Ids: TIntArray; AElementId, APosition: Integer;
  out NewIds: TIntArray): Boolean;
{ 队列校验：成员集合必须恰好等于活元素集合（写盘前的护栏） }
function QueueIsConsistent(const ARoot: string; const Ids: TIntArray; out Why: string): Boolean;

{ ── 文本记录（标题） ──────────────────────────────────────────────────── }
function ElementTitleText(const ARoot: string; AMember: Integer): string;
function ElementTitleTextById(const ARoot: string; AElementId: Integer): string;
{ 把成员 AMember 的文本换成 NewTitle（内存里重建 rtx 并平移后续 mem 偏移，
  再按排序键重排 ptr；四个文件一次性提交） }
function SetTextMember(const ARoot: string; AMember: Integer; const NewTitle: string;
  out Err: string): Boolean;
function SetElementTitle(const ARoot: string; AElementId: Integer; const NewTitle: string;
  out Err: string): Boolean;

{ 元素最后一次复习时间（来自 info\RepetitionHistory.dat；没有就返回 False） }
function LastReviewOf(const ARoot: string; AElementId: Integer; out When: TDateTime): Boolean;

{ 小工具 }
function TypeNameOf(AType: Byte): string;
function FormatDays(V: Double): string;
function FormatDots(V: Double): string;

implementation

{$R *.lfm}

uses DateUtils;

{ 批处理模式的记录口：静默时消息只进 sm19runtime.log }
procedure DlgNote(const ATitle, AMsg: string);
begin
  try
    LogLine('[' + ATitle + '] ' + StringReplace(AMsg, LineEnding, ' | ', [rfReplaceAll]));
  except
    { 日志绝不能挡住功能 }
  end;
end;

{ 本单元内所有 MessageDlg(标题, 正文, 类型, 按钮, 帮助) 都走这里：
  静默模式下直接返回 mrOk，不创建任何窗口。 }
function MessageDlg(const aCaption, aMsg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;
begin
  DlgNote(aCaption, aMsg);
  if SMDlgSilent then
    Result := mrOk
  else
    Result := Dialogs.MessageDlg(aCaption, aMsg, DlgType, Buttons, HelpCtx);
end;

{ ═════════════════════════════════════════════════════════════════ 小工具 }

function ParamValue(const AName: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := '';
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

procedure SetParamTarget(const ARoot: string; AElementId: Integer);
begin
  SMDlgRoot := ExcludeTrailingPathDelimiter(ARoot);
  SMDlgElementId := AElementId;
end;

procedure StripSyntheticViewer(AForm: TForm);
var
  c: TComponent;
begin
  if AForm = nil then
    Exit;
  c := AForm.FindComponent('SMSyntheticViewer');
  if c <> nil then
  begin
    if c is TControl then
      TControl(c).Visible := False;
    c.Free;
  end;
end;

function PathElementInfo(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat';
end;

function PathPrioritySub(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'priority.sub';
end;

function PathTextRtx(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.rtx';
end;

function PathTextMem(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.mem';
end;

function PathTextPtr(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.ptr';
end;

function DlgRoot: string;
var
  r: string;
  sr: TSearchRec;
begin
  if SMDlgRoot <> '' then
    Exit(SMDlgRoot);
  r := Trim(CollectionRootFor(nil));
  if (r <> '') and DirectoryExists(r) and FileExists(PathElementInfo(r)) then
    Exit(ExcludeTrailingPathDelimiter(r));
  r := Trim(ParamValue('open'));
  if (r <> '') and DirectoryExists(r) and FileExists(PathElementInfo(r)) then
    Exit(ExcludeTrailingPathDelimiter(r));
  r := Trim(ParamValue('param-root'));
  if (r <> '') and DirectoryExists(r) and FileExists(PathElementInfo(r)) then
    Exit(ExcludeTrailingPathDelimiter(r));
  { 兜底：当前目录下的第一个像集合的一级子目录 }
  if FindFirst(IncludeTrailingPathDelimiter(GetCurrentDir) + '*', faDirectory, sr) = 0 then
  try
    repeat
      if ((sr.Attr and faDirectory) <> 0) and (sr.Name <> '.') and (sr.Name <> '..') then
        if FileExists(PathElementInfo(IncludeTrailingPathDelimiter(GetCurrentDir) + sr.Name)) then
          Exit(IncludeTrailingPathDelimiter(GetCurrentDir) + sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  Result := '';
end;

function DlgElementId: Integer;
var
  v: Integer;
begin
  if SMDlgElementId > 0 then
    Exit(SMDlgElementId);
  { 运行里的元素窗口给的是 1 基槽位 = 元素 id }
  if Assigned(ElWind) then
    if ElWind.CurrentSlot > 0 then
      Exit(ElWind.CurrentSlot);
  v := StrToIntDef(Trim(ParamValue('slot')), 0);
  if v > 0 then
    Exit(v);
  Result := 2;
end;

function ReadWholeFile(const APath: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Data[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function CommitOneFile(const APath: string; const Data: TBytes; out Err: string): Boolean;
var
  Files: TSMFileWrites;
begin
  SetLength(Files, 1);
  Files[0].Path := APath;
  Files[0].Data := Data;
  Result := CommitFiles(Files, Err);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt);
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function BytesOf(const D: TBytes; Off, Len: Integer): TBytes;
begin
  SetLength(Result, Len);
  if Len > 0 then
    Move(D[Off], Result[0], Len);
end;

function CatBytes(const A, B: TBytes): TBytes;
begin
  SetLength(Result, Length(A) + Length(B));
  if Length(A) > 0 then
    Move(A[0], Result[0], Length(A));
  if Length(B) > 0 then
    Move(B[0], Result[Length(A)], Length(B));
end;

function InsertBytesAt(const Src, Insert: TBytes; At: Integer): TBytes;
begin
  if At < 0 then
    At := 0;
  if At > Length(Src) then
    At := Length(Src);
  SetLength(Result, Length(Src) + Length(Insert));
  if At > 0 then
    Move(Src[0], Result[0], At);
  if Length(Insert) > 0 then
    Move(Insert[0], Result[At], Length(Insert));
  if Length(Src) - At > 0 then
    Move(Src[At], Result[At + Length(Insert)], Length(Src) - At);
end;

procedure Put6(var Rec: TBytes; Off: Integer; const Six: TBytes);
begin
  if Length(Six) >= SM_NUM_SIZE then
    Move(Six[0], Rec[Off], SM_NUM_SIZE);
end;

function TypeNameOf(AType: Byte): string;
begin
  case AType of
    SM_TYPE_TOPIC:   Result := 'Topic';
    SM_TYPE_ITEM:    Result := 'Item';
    SM_TYPE_CONCEPT: Result := 'Concept';
  else
    Result := 'Type ' + IntToStr(AType);
  end;
end;

function FormatDays(V: Double): string;
begin
  if V <= 0.0 then
    Result := 'None'
  else if Abs(V - Round(V)) < 1e-9 then
    Result := IntToStr(Round(V))
  else
    Result := FormatFloat('0.###', V);
end;

function FormatDots(V: Double): string;
begin
  Result := FormatFloat('0.000', V);
end;

{ ═════════════════════════════════════════════════════════════ 元素记录 }

function LiveElementIds(const ARoot: string): TIntArray;
var
  data: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  if not ReadWholeFile(PathElementInfo(ARoot), data) then
    Exit;
  n := Length(data) div SM_ELEMENT_SIZE;
  for i := 0 to n - 1 do
    if GetI32(data, i * SM_ELEMENT_SIZE + EP_TITLEID) <> -1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i + 1;
    end;
end;

function ReadElementRec(const ARoot: string; AElementId: Integer; out Rec: TBytes;
  out Err: string): Boolean;
var
  data: TBytes;
  n: Integer;
begin
  Result := False;
  SetLength(Rec, 0);
  Err := '';
  if not ReadWholeFile(PathElementInfo(ARoot), data) then
  begin
    Err := 'cannot read ' + PathElementInfo(ARoot);
    Exit;
  end;
  n := Length(data) div SM_ELEMENT_SIZE;
  if (AElementId < 1) or (AElementId > n) then
  begin
    Err := Format('element id %d out of range 1..%d', [AElementId, n]);
    Exit;
  end;
  Rec := BytesOf(data, (AElementId - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  if GetI32(Rec, EP_TITLEID) = -1 then
  begin
    Err := Format('slot %d is an empty slot', [AElementId]);
    Exit;
  end;
  Result := True;
end;

function CommitElementRec(const ARoot: string; AElementId: Integer;
  const NewRec: TBytes; out Err: string): Boolean;
var
  data: TBytes;
  n, off: Integer;
begin
  Result := False;
  Err := '';
  if Length(NewRec) <> SM_ELEMENT_SIZE then
  begin
    Err := Format('record must be %d bytes, got %d', [SM_ELEMENT_SIZE, Length(NewRec)]);
    Exit;
  end;
  if not ReadWholeFile(PathElementInfo(ARoot), data) then
  begin
    Err := 'cannot read ElementInfo.dat';
    Exit;
  end;
  n := Length(data) div SM_ELEMENT_SIZE;
  if (AElementId < 1) or (AElementId > n) then
  begin
    Err := Format('element id %d out of range 1..%d', [AElementId, n]);
    Exit;
  end;
  off := (AElementId - 1) * SM_ELEMENT_SIZE;
  { 只替换这一条，文件里其他字节一个都不碰 }
  Move(NewRec[0], data[off], SM_ELEMENT_SIZE);
  Result := CommitOneFile(PathElementInfo(ARoot), data, Err);
end;

{ ══════════════════════════════════════════════════════════ priority.sub }

function ReadQueue(const ARoot: string; out Ids: TIntArray): Boolean;
var
  data: TBytes;
  n, i: Integer;
begin
  Result := False;
  SetLength(Ids, 0);
  if not ReadWholeFile(PathPrioritySub(ARoot), data) then
    Exit;
  if (Length(data) mod EP_PRIORITY_ENTRY) <> 0 then
    Exit;
  n := Length(data) div EP_PRIORITY_ENTRY;
  SetLength(Ids, n);
  for i := 0 to n - 1 do
    Ids[i] := GetI32(data, i * EP_PRIORITY_ENTRY);
  Result := True;
end;

function QueueIsConsistent(const ARoot: string; const Ids: TIntArray; out Why: string): Boolean;
var
  live: TIntArray;
  i, j: Integer;
  found: Boolean;
begin
  Result := False;
  Why := '';
  live := LiveElementIds(ARoot);
  if Length(Ids) <> Length(live) then
  begin
    Why := Format('queue has %d entries, collection has %d live elements',
      [Length(Ids), Length(live)]);
    Exit;
  end;
  for i := 0 to High(Ids) do
  begin
    found := False;
    for j := 0 to High(live) do
      if live[j] = Ids[i] then
      begin
        found := True;
        Break;
      end;
    if not found then
    begin
      Why := Format('id %d in queue is not a live element', [Ids[i]]);
      Exit;
    end;
    for j := 0 to i - 1 do
      if Ids[j] = Ids[i] then
      begin
        Why := Format('id %d appears twice in the queue', [Ids[i]]);
        Exit;
      end;
  end;
  Result := True;
end;

function WriteQueue(const ARoot: string; const Ids: TIntArray; out Err: string): Boolean;
var
  data, old: TBytes;
  i, n: Integer;
  why: string;
begin
  Result := False;
  Err := '';
  n := Length(Ids);
  if n = 0 then
  begin
    Err := 'refusing to write an empty priority queue';
    Exit;
  end;
  { 护栏：成员集合必须与活元素集合完全一致，否则原版会看到坏队列 }
  if not QueueIsConsistent(ARoot, Ids, why) then
  begin
    Err := 'queue rejected: ' + why;
    Exit;
  end;
  SetLength(data, n * EP_PRIORITY_ENTRY);
  for i := 0 to n - 1 do
    PutI32(data, i * EP_PRIORITY_ENTRY, Ids[i]);
  { 内容没变就不碰文件 }
  if ReadWholeFile(PathPrioritySub(ARoot), old) and (Length(old) = Length(data)) then
    if CompareMem(@old[0], @data[0], Length(data)) then
      Exit(True);
  Result := CommitOneFile(PathPrioritySub(ARoot), data, Err);
end;

function QueuePositionOf(const Ids: TIntArray; AElementId: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Ids) do
    if Ids[i] = AElementId then
      Exit(i + 1);
  Result := 0;
end;

function QueuePercentOfPosition(APosition, ATotal: Integer): Double;
begin
  { 原版实测：Position 1 -> 0%，Position Total -> 100%（Total=1 时为 0） }
  if ATotal <= 1 then
    Exit(0.0);
  if APosition < 1 then
    APosition := 1;
  if APosition > ATotal then
    APosition := ATotal;
  Result := 100.0 * (APosition - 1) / (ATotal - 1);
end;

function QueuePositionOfPercent(APercent: Double; ATotal: Integer): Integer;
begin
  if ATotal <= 1 then
    Exit(1);
  if APercent < 0.0 then
    APercent := 0.0;
  if APercent > 100.0 then
    APercent := 100.0;
  Result := Round(APercent / 100.0 * (ATotal - 1)) + 1;
  if Result < 1 then
    Result := 1;
  if Result > ATotal then
    Result := ATotal;
end;

function QueueMove(const Ids: TIntArray; AElementId, APosition: Integer;
  out NewIds: TIntArray): Boolean;
var
  i, cur, n: Integer;
begin
  Result := False;
  SetLength(NewIds, 0);
  n := Length(Ids);
  if n = 0 then
    Exit;
  cur := QueuePositionOf(Ids, AElementId);
  if cur = 0 then
    Exit;
  if APosition < 1 then
    APosition := 1;
  if APosition > n then
    APosition := n;
  SetLength(NewIds, n);
  if APosition = cur then
  begin
    for i := 0 to n - 1 do
      NewIds[i] := Ids[i];
    Exit(True);
  end;
  if APosition < cur then
  begin
    { 往前插：区间 [APosition-1 .. cur-2] 顺移一位 }
    for i := 0 to APosition - 2 do
      NewIds[i] := Ids[i];
    NewIds[APosition - 1] := AElementId;
    for i := APosition - 1 to cur - 2 do
      NewIds[i + 1] := Ids[i];
    for i := cur to n - 1 do
      NewIds[i] := Ids[i];
  end
  else
  begin
    { 往后插：区间 [cur .. APosition-1] 顺移一位 }
    for i := 0 to cur - 2 do
      NewIds[i] := Ids[i];
    for i := cur to APosition - 1 do
      NewIds[i - 1] := Ids[i];
    NewIds[APosition - 1] := AElementId;
    for i := APosition to n - 1 do
      NewIds[i] := Ids[i];
  end;
  Result := True;
end;

{ ═══════════════════════════════════════════════════════════ 文本记录 }

function ElementTitleText(const ARoot: string; AMember: Integer): string;
var
  mem, rtx: TBytes;
  recs: TSMTextMem;
  i: Integer;
  b: TBytes;
begin
  Result := '';
  if AMember <= 0 then
    Exit;
  if not ReadWholeFile(PathTextMem(ARoot), mem) then
    Exit;
  if not ReadWholeFile(PathTextRtx(ARoot), rtx) then
    Exit;
  recs := ParseMem(mem);
  for i := 0 to High(recs) do
    if recs[i].Member = AMember then
    begin
      b := MemberText(rtx, recs[i]);
      SetLength(Result, Length(b));
      if Length(b) > 0 then
        Move(b[0], Result[1], Length(b));
      Exit;
    end;
end;

function ElementTitleTextById(const ARoot: string; AElementId: Integer): string;
var
  rec: TBytes;
  Err: string;
begin
  Result := '';
  if not ReadElementRec(ARoot, AElementId, rec, Err) then
    Exit;
  Result := ElementTitleText(ARoot, GetI32(rec, EP_TITLEID));
end;

function SetTextMember(const ARoot: string; AMember: Integer; const NewTitle: string;
  out Err: string): Boolean;
var
  rtx, mem, lst, ptr: TBytes;
  recs: TSMTextMem;
  i, idx, oldLen, newLen, delta, off1, insertAt, pidx, k: Integer;
  blob, newRtx, newMem, newPtr, trimmedPtr: TBytes;
  s: RawByteString;
  found: Boolean;
  Files: TSMFileWrites;
begin
  Result := False;
  Err := '';
  if not ReadWholeFile(PathTextRtx(ARoot), rtx) then
  begin
    Err := 'cannot read Text.rtx';
    Exit;
  end;
  if not ReadWholeFile(PathTextMem(ARoot), mem) then
  begin
    Err := 'cannot read Text.mem';
    Exit;
  end;
  if not ReadWholeFile(PathTextPtr(ARoot), ptr) then
  begin
    Err := 'cannot read Text.ptr';
    Exit;
  end;
  ReadWholeFile(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.lst', lst);

  recs := ParseMem(mem);
  found := False;
  idx := -1;
  for i := 0 to High(recs) do
    if recs[i].Member = AMember then
    begin
      idx := i;
      found := True;
      Break;
    end;
  if not found then
  begin
    Err := Format('text member %d not found', [AMember]);
    Exit;
  end;

  s := NewTitle;
  if Pos(#0, s) > 0 then
  begin
    Err := 'title must not contain #0';
    Exit;
  end;
  oldLen := recs[idx].RtxLength - EP_RTX_TAIL;
  newLen := Length(s);
  if (oldLen < 0) or (recs[idx].RtxOffset < 1) or
     (recs[idx].RtxOffset - 1 + recs[idx].RtxLength > Length(rtx)) then
  begin
    Err := Format('member %d has a broken rtx span', [AMember]);
    Exit;
  end;

  { 新 rtx 记录：<text> 0x00 <int32 member> 0x01 }
  SetLength(blob, newLen + EP_RTX_TAIL);
  if newLen > 0 then
    Move(s[1], blob[0], newLen);
  blob[newLen] := $00;
  PutI32(blob, newLen + 1, AMember);
  blob[newLen + 1 + 4] := $01;

  if (newLen = oldLen) and CompareMem(@rtx[recs[idx].RtxOffset - 1], @blob[0], Length(blob)) then
    Exit(True);                        { 一模一样，什么都不用写 }

  off1 := recs[idx].RtxOffset;         { 1 基 }
  delta := Length(blob) - recs[idx].RtxLength;

  newRtx := BytesOf(rtx, 0, off1 - 1);
  newRtx := CatBytes(newRtx, blob);
  newRtx := CatBytes(newRtx,
    BytesOf(rtx, off1 - 1 + recs[idx].RtxLength, Length(rtx) - (off1 - 1 + recs[idx].RtxLength)));

  { 后面的记录整体平移；被改的那条只改长度 }
  newMem := Copy(mem, 0, Length(mem));
  for i := 0 to High(recs) do
    if recs[i].Member <> AMember then
      if recs[i].RtxOffset > off1 then
        PutI32(newMem, i * EP_MEMREC + SM_MEM_RTX_OFFSET, recs[i].RtxOffset + delta);
  PutI32(newMem, idx * EP_MEMREC + SM_MEM_RTX_LENGTH, Length(blob));

  recs := ParseMem(newMem);

  { ptr：先摘掉这个成员，再按排序键重新插回去 }
  pidx := -1;
  for k := 0 to (Length(ptr) div 4) - 1 do
    if GetI32(ptr, k * 4) = AMember then
    begin
      pidx := k;
      Break;
    end;
  if pidx >= 0 then
  begin
    trimmedPtr := BytesOf(ptr, 0, pidx * 4);
    trimmedPtr := CatBytes(trimmedPtr,
      BytesOf(ptr, (pidx + 1) * 4, Length(ptr) - (pidx + 1) * 4));
  end
  else
    trimmedPtr := Copy(ptr, 0, Length(ptr));

  insertAt := PtrInsertPosition(trimmedPtr, recs, newRtx, blob, AMember);
  SetLength(newPtr, 4);
  PutI32(newPtr, 0, AMember);
  newPtr := InsertBytesAt(trimmedPtr, newPtr, insertAt);

  { 四个文件（lst 不变，只写改到的三个） }
  SetLength(Files, 3);
  Files[0].Path := PathTextRtx(ARoot);
  Files[0].Data := newRtx;
  Files[1].Path := PathTextMem(ARoot);
  Files[1].Data := newMem;
  Files[2].Path := PathTextPtr(ARoot);
  Files[2].Data := newPtr;
  Result := CommitFiles(Files, Err);
end;

function SetElementTitle(const ARoot: string; AElementId: Integer; const NewTitle: string;
  out Err: string): Boolean;
var
  rec: TBytes;
  member: Integer;
begin
  Result := False;
  if not ReadElementRec(ARoot, AElementId, rec, Err) then
    Exit;
  member := GetI32(rec, EP_TITLEID);
  if member <= 0 then
  begin
    Err := Format('element %d has no title record', [AElementId]);
    Exit;
  end;
  Result := SetTextMember(ARoot, member, NewTitle, Err);
end;

function LastReviewOf(const ARoot: string; AElementId: Integer; out When: TDateTime): Boolean;
var
  C: TSMCollection;
  reps: TSMRepetitions;
  i: Integer;
begin
  Result := False;
  When := 0;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit;
    reps := C.RepetitionHistory;
    for i := 0 to High(reps) do
      if (reps[i].ElementId = AElementId) and (reps[i].When > When) then
      begin
        When := reps[i].When;
        Result := True;
      end;
  finally
    C.Free;
  end;
end;

{ ══════════════════════════════════════════════════════════════ 对话框 }

procedure TElParamDlg.FormCreate(Sender: TObject);
begin
  FLoadOK := False;
  FRecId := 0;
  Inc(SuppressActions);
  try
    if ETypeGroup <> nil then
    begin
      ETypeGroup.Items.Clear;
      ETypeGroup.Items.Add('Item');
      ETypeGroup.Items.Add('Topic');
      ETypeGroup.Items.Add('Concept');
      ETypeGroup.Columns := 1;
    end;
    if TargetConceptCombo <> nil then
      TargetConceptCombo.Style := csDropDownList;
    if TemplateCombo <> nil then
      TemplateCombo.Style := csDropDownList;
    if TaskCombo <> nil then
      TaskCombo.Style := csDropDownList;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TElParamDlg.SetStatus(const S: string);
begin
  if Comment <> nil then
  begin
    Comment.Lines.Add(S);
    Comment.SelStart := Length(Comment.Text);
  end;
end;

procedure TElParamDlg.LoadElement;
var
  info: TSMSchedInfo;
  ids: TIntArray;
  pos, total, member, tpl, cnc: Integer;
  t: Byte;
  lr: TDateTime;
  pct: Double;
  s: string;
begin
  FRoot := DlgRoot;
  FRecId := DlgElementId;
  FLoadOK := False;
  if FRoot = '' then
  begin
    if TitleEdit <> nil then
      TitleEdit.Text := '(no collection)';
    Exit;
  end;
  if not ReadElementRec(FRoot, FRecId, FRec, s) then
  begin
    if TitleEdit <> nil then
      TitleEdit.Text := Format('(element %d: %s)', [FRecId, s]);
    Exit;
  end;

  info := ReadSchedInfo(FRec);
  member := GetI32(FRec, EP_TITLEID);
  t := FRec[EP_TYPE];
  tpl := GetI32(FRec, EP_TEMPLATE);
  cnc := GetI32(FRec, EP_CONCEPT);
  FLoadTitle := ElementTitleText(FRoot, member);
  FLoadAF := info.AF;
  FLoadInterval := info.Interval;
  FLoadOrdinal := DecodeOrdinal(BytesOf(FRec, EP_ORDINAL, SM_NUM_SIZE));
  FLoadOK := True;

  Inc(SuppressActions);
  try
    if TitleEdit <> nil then
      TitleEdit.Text := FLoadTitle;
    if IntervalEdit <> nil then
      IntervalEdit.Text := FormatDays(FLoadInterval);
    if NextRepetition <> nil then
    begin
      if LastReviewOf(FRoot, FRecId, lr) and (FLoadInterval > 0) then
        NextRepetition.Text := FormatDateTime('ddd, dd mmm yyyy', lr + FLoadInterval)
      else if FLoadInterval > 0 then
        NextRepetition.Text := FormatDateTime('ddd, dd mmm yyyy', info.Created + FLoadInterval)
      else
        NextRepetition.Text := 'Not scheduled';
    end;
    if AFactor <> nil then
      AFactor.Text := FormatDots(FLoadAF);
    if FI <> nil then
      FI.Text := '10';                       { 记录里没有 FI 字段，原版默认 10 }
    if Ordinal <> nil then
      Ordinal.Text := FormatFloat('0.###', FLoadOrdinal);

    if ReadQueue(FRoot, ids) then
    begin
      total := Length(ids);
      pos := QueuePositionOf(ids, FRecId);
      pct := 0.0;
      if pos > 0 then
        pct := QueuePercentOfPosition(pos, total);
      if PriorityEdit <> nil then
        PriorityEdit.Text := FormatFloat('0.00', pct);
      if Position_Ctl <> nil then
        if pos > 0 then
          Position_Ctl.Text := Format('%d / %d', [pos, total])
        else
          Position_Ctl.Text := '- / ' + IntToStr(total);
    end
    else
    begin
      if PriorityEdit <> nil then
        PriorityEdit.Text := '-';
      if Position_Ctl <> nil then
        Position_Ctl.Text := '-';
    end;

    if ETypeGroup <> nil then
    begin
      case t of
        SM_TYPE_ITEM:    ETypeGroup.ItemIndex := 0;
        SM_TYPE_TOPIC:   ETypeGroup.ItemIndex := 1;
        SM_TYPE_CONCEPT: ETypeGroup.ItemIndex := 2;
      else
        ETypeGroup.ItemIndex := -1;
      end;
      { 类型只读：原版改类型要连带改组件块和调度语义 }
      ETypeGroup.Enabled := False;
    end;
    if TargetConceptCombo <> nil then
    begin
      TargetConceptCombo.Items.Clear;
      TargetConceptCombo.Items.Add('None');
      TargetConceptCombo.Items.Add('#' + IntToStr(cnc));
      TargetConceptCombo.ItemIndex := 1;
      TargetConceptCombo.Enabled := False;
    end;
    if TemplateCombo <> nil then
    begin
      TemplateCombo.Items.Clear;
      TemplateCombo.Items.Add('None');
      if tpl > 0 then
        TemplateCombo.Items.Add('#' + IntToStr(tpl));
      TemplateCombo.ItemIndex := 0;
      if tpl > 0 then
        TemplateCombo.ItemIndex := 1;
      TemplateCombo.Enabled := False;
    end;

    if Comment <> nil then
    begin
      Comment.Lines.BeginUpdate;
      try
        Comment.Lines.Clear;
        Comment.Lines.Add(Format('collection: %s', [FRoot]));
        Comment.Lines.Add(Format('element id %d   type %s   reps %d   created %s',
          [FRecId, TypeNameOf(t), info.Reps,
           FormatDateTime('yyyy-mm-dd hh:nn:ss', info.Created)]));
        Comment.Lines.Add(Format('title member %d   componPos %d   template %d   concept %d',
          [member, GetI32(FRec, EP_COMPONPOS), tpl, cnc]));
        Comment.Lines.Add(Format('AF %s   interval %s d   ordinal %s',
          [FormatDots(FLoadAF), FormatDays(FLoadInterval),
           FormatFloat('0.000', FLoadOrdinal)]));
        Comment.Lines.Add('--- raw bytes (118) in info\ElementInfo.dat ---');
        s := '';
        for pos := 0 to Length(FRec) - 1 do
        begin
          s := s + IntToHex(FRec[pos], 2) + ' ';
          if (pos mod 16 = 15) then
          begin
            Comment.Lines.Add(s);
            s := '';
          end;
        end;
        if s <> '' then
          Comment.Lines.Add(s);
      finally
        Comment.Lines.EndUpdate;
      end;
    end;

    { Task 页：这套复刻没有任务模型，填占位而不是留空让人以为坏了 }
    if Description <> nil then
    begin
      Description.Lines.Clear;
      Description.Lines.Add('Task parameters are not part of the element record');
      Description.Lines.Add('(info\ElementInfo.dat is 118 bytes and has no task fields).');
      Description.Lines.Add('The Task tab is shown for layout fidelity only.');
    end;
    if Value <> nil then Value.Text := '-';
    if Time <> nil then Time.Text := '-';
    if TaskPriority <> nil then TaskPriority.Text := '-';
    if Introduced <> nil then
      Introduced.Text := FormatDateTime('yyyy-mm-dd', info.Created);
    if DeadlineEdit <> nil then DeadlineEdit.Text := '-';
    if Halftime <> nil then Halftime.Text := '-';
    if MaxPriority <> nil then MaxPriority.Text := '-';
    if TaskCombo <> nil then
    begin
      TaskCombo.Items.Clear;
      TaskCombo.Items.Add('None');
      TaskCombo.ItemIndex := 0;
      TaskCombo.Enabled := False;
    end;
    if RadioGroup1 <> nil then RadioGroup1.Enabled := False;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TElParamDlg.FormShow(Sender: TObject);
begin
  LoadElement;
end;

procedure TElParamDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TElParamDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
end;

function TElParamDlg.SaveElement: Boolean;
var
  newRec, six: TBytes;
  af, iv, od: Double;
  didChange: Boolean;
  Err, newTitleStr: string;
  code: Integer;
begin
  Result := False;
  if not FLoadOK then
  begin
    MessageDlg('Element parameters',
      'Nothing to save: no element is loaded.' + LineEnding +
      'Collection root resolved to: ' + FRoot, mtWarning, [mbOK], 0);
    Exit;
  end;

  newRec := Copy(FRec, 0, SM_ELEMENT_SIZE);
  didChange := False;

  { ---- A-Factor ---- }
  if (AFactor <> nil) then
  begin
    Val(Trim(AFactor.Text), af, code);
    if (code <> 0) or (af <> af) then
    begin
      MessageDlg('Element parameters', 'A-Factor must be a number.', mtError, [mbOK], 0);
      Exit;
    end;
    if Abs(af - FLoadAF) > 1e-9 then
    begin
      if af < AF_MIN then
        af := AF_MIN;
      if af > AF_MAX then
        af := AF_MAX;
      six := EncodeAF(af);
      Put6(newRec, EP_AF, six);
      didChange := True;
    end;
  end;

  { ---- Interval ---- }
  if (IntervalEdit <> nil) then
  begin
    if LowerCase(Trim(IntervalEdit.Text)) = 'none' then
      iv := 0.0
    else
    begin
      Val(Trim(IntervalEdit.Text), iv, code);
      if code <> 0 then
      begin
        MessageDlg('Element parameters', 'Interval must be a number of days (or "None").',
          mtError, [mbOK], 0);
        Exit;
      end;
    end;
    if iv < 0 then
      iv := 0;
    if iv > 36500 then
      iv := 36500;
    if Abs(iv - FLoadInterval) > 1e-9 then
    begin
      six := EncodeAF(iv);
      Put6(newRec, EP_INTERVAL, six);
      didChange := True;
    end;
  end;

  { ---- Ordinal ---- }
  if (Ordinal <> nil) then
  begin
    Val(Trim(Ordinal.Text), od, code);
    if (code <> 0) or (od < 0) then
    begin
      MessageDlg('Element parameters', 'Ordinal must be a non-negative number.',
        mtError, [mbOK], 0);
      Exit;
    end;
    if Abs(od - FLoadOrdinal) > 1e-9 then
    begin
      six := EncodeOrdinal(od);
      Put6(newRec, EP_ORDINAL, six);
      didChange := True;
    end;
  end;

  { ---- 记录本身 ---- }
  if didChange then
  begin
    if not CommitElementRec(FRoot, FRecId, newRec, Err) then
    begin
      MessageDlg('Element parameters', 'Write failed: ' + Err, mtError, [mbOK], 0);
      Exit;
    end;
    FRec := newRec;
  end;

  { ---- 标题（走文本池，单独一次提交） ---- }
  if (TitleEdit <> nil) and (Trim(TitleEdit.Text) <> Trim(FLoadTitle)) then
  begin
    newTitleStr := TitleEdit.Text;
    if not SetElementTitle(FRoot, FRecId, newTitleStr, Err) then
    begin
      MessageDlg('Element parameters',
        'A-Factor/interval/ordinal were written, but the title failed: ' + Err,
        mtError, [mbOK], 0);
      Exit;
    end;
    FLoadTitle := newTitleStr;
  end;

  Result := True;
end;

procedure TElParamDlg.OKBtnClick(Sender: TObject);
begin
  if SaveElement then
    LoadElement;
  ModalResult := mrOk;
end;

procedure TElParamDlg.CancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TElParamDlg.IntervalBtnClick(Sender: TObject);
var
  iv: Double;
  code: Integer;
begin
  { 原版这个按钮给的是「间隔 +1 天」的快捷调整 }
  if (IntervalEdit = nil) or (not FLoadOK) then
    Exit;
  if LowerCase(Trim(IntervalEdit.Text)) = 'none' then
    iv := 0.0
  else
  begin
    Val(Trim(IntervalEdit.Text), iv, code);
    if code <> 0 then
      iv := 0.0;
  end;
  IntervalEdit.Text := FormatDays(iv + 1);
end;

procedure TElParamDlg.IntervalEditEnter(Sender: TObject);
begin
  if (IntervalEdit <> nil) and (IntervalEdit.Text = 'None') then
    IntervalEdit.SelectAll;
end;

procedure TElParamDlg.HistoryClick(Sender: TObject);
var
  C: TSMCollection;
  reps: TSMRepetitions;
  i, n: Integer;
begin
  { 原版 History 按钮：显示这个元素的重复历史 }
  if (not FLoadOK) or (Comment = nil) then
    Exit;
  Inc(SuppressActions);
  try
    Comment.Lines.BeginUpdate;
    try
      Comment.Lines.Clear;
      Comment.Lines.Add('--- repetition history of element #' + IntToStr(FRecId) + ' ---');
      C := TSMCollection.Create(FRoot);
      try
        if not C.Load then
        begin
          Comment.Lines.Add('(collection failed to load)');
          Exit;
        end;
        reps := C.RepetitionHistory;
        n := 0;
        for i := 0 to High(reps) do
          if reps[i].ElementId = FRecId then
          begin
            Inc(n);
            Comment.Lines.Add(Format('rep %3d   %s   grade %d',
              [reps[i].Rep, FormatDateTime('yyyy-mm-dd hh:nn', reps[i].When),
               reps[i].Grade]));
          end;
        if n = 0 then
          Comment.Lines.Add('(no repetition recorded for this element)');
      finally
        C.Free;
      end;
    finally
      Comment.Lines.EndUpdate;
    end;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TElParamDlg.DifficultyClick(Sender: TObject);
var
  d: Double;
begin
  { AF <-> FSRS difficulty：点一下把当前 AF 对应的 D 显示出来 }
  if not FLoadOK then
    Exit;
  d := AFToDifficulty(FLoadAF);
  MessageDlg('Element parameters',
    Format('A-Factor %s  <->  FSRS difficulty %.3f', [FormatDots(FLoadAF), d]) + LineEnding +
    Format('Mapping: AF = 1.2 + (D-1)/9*4.8,  D in [1,10]', []),
    mtInformation, [mbOK], 0);
end;

procedure TElParamDlg.HelpButtonClick(Sender: TObject);
begin
  MessageDlg('Element parameters',
    'Only AF / Interval / Ordinal / Title are writable here.' + LineEnding +
    LineEnding +
    'The element type is read-only: changing Topic to Item also rewrites the' + LineEnding +
    'component block (info\compon.dat) and the scheduling semantics.' + LineEnding +
    LineEnding +
    'Writes touch only the fields you actually changed; the other bytes of the 118-byte' + LineEnding +
    'record and every other record stay byte-identical (two-phase commit).',
    mtInformation, [mbOK], 0);
end;

procedure TElParamDlg.ETypeGroupClick(Sender: TObject);
begin
  { 类型只读：把用户的点击退回去 }
  if not FLoadOK then
    Exit;
  Inc(SuppressActions);
  try
    case FRec[EP_TYPE] of
      SM_TYPE_ITEM:    ETypeGroup.ItemIndex := 0;
      SM_TYPE_TOPIC:   ETypeGroup.ItemIndex := 1;
      SM_TYPE_CONCEPT: ETypeGroup.ItemIndex := 2;
    end;
  finally
    Dec(SuppressActions);
  end;
  MessageDlg('Element parameters',
    'Element type is read-only in this build.' + LineEnding +
    'Changing it would also have to rewrite info\compon.dat.',
    mtInformation, [mbOK], 0);
end;

procedure TElParamDlg.ParamsKeyPress(Sender: TObject; var AKey: Char);
begin
  { 数值字段只收数字 / 小数点 / 负号 / 退格，避免 Validation 在保存时才炸 }
  if AKey in ['0'..'9', '.', ',', '-', #8, #13] then
    Exit
  else
    AKey := #0;
end;

procedure TElParamDlg.TitleEditKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    OKBtnClick(Sender);
  end;
end;

procedure TElParamDlg.TitleClick(Sender: TObject);
begin
  if TitleEdit <> nil then
    TitleEdit.SetFocus;
end;

procedure TElParamDlg.DescriptionKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  { Task 页只读 }
  if AKey in [VK_RETURN] then
    AKey := 0;
end;

procedure TElParamDlg.RadioGroup1Click(Sender: TObject);
begin
  { Task 页只读 }
end;

procedure TElParamDlg.DeadlineBtnClick(Sender: TObject);
begin
  MessageDlg('Element parameters', 'No deadline model in this build.', mtInformation, [mbOK], 0);
end;

procedure TElParamDlg.HalfTimeBtnClick(Sender: TObject);
begin
  MessageDlg('Element parameters', 'No task half-time model in this build.',
    mtInformation, [mbOK], 0);
end;

procedure TElParamDlg.TargetConceptComboChange(Sender: TObject);
begin
end;

procedure TElParamDlg.TargetConceptComboClick(Sender: TObject);
begin
end;

procedure TElParamDlg.TargetConceptComboDropDown(Sender: TObject);
begin
end;

procedure TElParamDlg.TargetConceptComboEnter(Sender: TObject);
begin
end;

procedure TElParamDlg.TargetConceptComboKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  AKey := 0;
end;

procedure TElParamDlg.TargetConceptComboKeyPress(Sender: TObject; var AKey: Char);
begin
  AKey := #0;
end;

procedure TElParamDlg.TaskComboChange(Sender: TObject);
begin
end;

procedure TElParamDlg.TaskComboClick(Sender: TObject);
begin
end;

procedure TElParamDlg.TaskComboDropDown(Sender: TObject);
begin
end;

procedure TElParamDlg.TaskComboEnter(Sender: TObject);
begin
end;

procedure TElParamDlg.TaskComboKeyPress(Sender: TObject; var AKey: Char);
begin
  AKey := #0;
end;

procedure TElParamDlg.TemplateComboChange(Sender: TObject);
begin
end;

procedure TElParamDlg.TemplateComboEnter(Sender: TObject);
begin
end;

procedure TElParamDlg.TemplateComboKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  AKey := 0;
end;

procedure TElParamDlg.TemplateComboKeyPress(Sender: TObject; var AKey: Char);
begin
  AKey := #0;
end;

initialization
  if GetClass('TElParamDlg') = nil then
    RegisterClass(TElParamDlg);

end.

unit smelwindcomp;
{ 元素窗口「组件菜单」的实现（P0）。

  ── 为什么单独建单元 ────────────────────────────────────────────────
  units/uElWind.pas 已经 123 KB。组件菜单的读写逻辑（约 80 个入口）如果继续
  堆在里面会失控，所以约定：
    * uElWind.pas 只保留「事件转发」：handler 里调本单元的一个函数，
      然后保留原来的 DispatchAction 调用点；
    * 业务、数据层、运行时组件条都在本单元。
  以后 P2~P5 再往本单元加，不必动 uElWind.pas 的结构。

  ── 不 uses uElWind ────────────────────────────────────────────────
  本单元的接口只用 TForm（TElWind 是 TForm 的后代），这样
  uElWind(interface 不用本单元) + smelwindcomp(interface 用 TForm) 不构成
  接口循环；uElWind 的 implementation 段 uses 本单元即可。

  ── 数据层约定 ────────────────────────────────────────────────────
  组件的唯一真相是 info\compon.dat 里的「组件组」：
    +0   Word  0xD431
    +2   Word  length = 11 + skip + Σsize - 4
    +4   LongInt dummy，低字节 = 元素槽位号（模板库组是 0）
    +8   Byte  组件数 n
    +9   Word  skip（标准 43）
    +11  skip 字节 参数块（含阅读位置）
    +11+skip  n 个组件，size = (type_header shr 8) + 3
  元素记录 info\ElementInfo.dat 的 +6 是指向该组的偏移（-1 = 无组件）。

  写盘策略：
    * 组件数/尺寸总和不变（改几何、改 displayAt、改 isFullHtml、重排）时，
      新块长度与旧块 span 相同 → 原地覆盖，不产生垃圾、不动元素记录；
    * 增删组件（长度变了）→ 用 smcomponwr.AppendBlock 追加到 compon.dat
      末尾，把元素记录 +6 指到新块（和 smextract 建新元素组完全同一条路径）；
    * 删到 0 个 → 元素记录 +6 := -1（旧块留在文件里成为孤儿，不破坏
      ScanGroups 的全覆盖；原版 repair 会回收）。
    * 两阶段落盘走 smextract.CommitFiles，不自己发明写文件流程。

  ── 运行时组件条 ──────────────────────────────────────────────────
  复刻版的元素窗口目前只渲染「第一个 HTML 组件的正文」。为了让组件菜单有
  可看见的作用对象，本单元在 ScrollBox1 左侧建一个 TCheckListBox：
    * 列表 = 当前元素组件组的全部组件，序号即组件下标（0-based + 1）；
    * 选中项 = 「当前组件」，组件菜单的所有操作都作用在它身上；
    * 复选框 = 临时显示/隐藏（只影响本次显示，不落盘——「临时隐藏」）；
    * 标题右侧显示当前模式（presentation/editing/dragging）。
  组件条用 Name='ElCompBar' 挂在 TElWind 上，uElWind 不需要为新字段改
  .lfm，也不需要加类字段。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, CheckLst, ExtCtrls, Graphics,
  Dialogs, Menus,
  smcollection, smcompon, smcomponwr, smtextreg, smwrite, smextract,
  uChangeCompSize;

const
  { 组件类型头（与 smcompon.ComponentTypeName 的映射一致） }
  SM_COMP_HTML  = $1C0D;
  SM_COMP_TEXT  = $2200;
  SM_COMP_RTF   = $1D0C;
  SM_COMP_IMAGE = $1902;
  SM_COMP_SOUND = $3003;
  SM_COMP_VIDEO = $1F04;
  SM_COMP_SHAPE = $1B07;

  { displayAt：255 = 问题面，223 = 答案面 }
  SM_DISPLAY_Q = 255;
  SM_DISPLAY_A = 223;

type
  { 一个组件的可写描述。TypeHeader / Geo / RegistryId 三个字段就是写入
    组件块需要的全部信息。 }
  TSMCompSpec = record
    TypeHeader: Word;
    Geo: TSMComponentGeometry;
    RegistryId: LongInt;
  end;
  TSMCompSpecs = array of TSMCompSpec;

{ 运行时组件条。仅供本单元内部使用；uElWind 通过 ElWindRefreshCompBar /
  ElWindSelectedComponent / ElWindSetCompStatus 访问。 }
type
  TElCompBar = class(TPanel)
  private
    FForm: TForm;
    FTitle: TLabel;
    FList: TCheckListBox;
    FStatus: TLabel;
    FSpecs: TSMCompSpecs;
    FSlot: Integer;
    FMode: string;
    FLastMsg: string;
    FTemplateId: Integer;
    procedure ListClick(Sender: TObject);
    function BodyPanel: TControl;
    procedure UpdateStatus;
    procedure UpdateTitle;
    procedure UpdateBodyVisibility;
  public
    constructor CreateBar(AOwner: TComponent; AForm: TForm);
    procedure SetTarget(AColl: TSMCollection; Slot: Integer);
    procedure SetSpecs(const AValue: TSMCompSpecs);
    procedure SetMode(const AMode: string);
    procedure SetLastMessage(const S: string);
    function SelIndex: Integer;
    procedure SelIndexSet(Value: Integer);
  end;

{ ---- 自动化开关（默认空 = 弹真实对话框） --------------------------
  --auto-geometry=L,T,W,H  跳过 uChangeCompSize 对话框，直接用这四个值
  --auto-order=up|down|toend|tofront|first|last  跳过组件顺序对话框
  这两个开关只为自动化验收存在；正常点菜单仍然走 UI。 }
var
  ElWindAutoGeometry: string = '';
  ElWindAutoOrder: string = '';

{ 读当前元素的组件组。没有组件组时返回 True 且 Specs 为空、ComponPos=-1。 }
function ElWindReadComponents(AColl: TSMCollection; Slot: Integer;
  out Specs: TSMCompSpecs; out ComponPos: Integer): Boolean;

{ 把 Specs 写回元素的组件组。NewBody/WriteBody 只在正文一起换掉时用
  （模板文件加载），此时同步 elements\<slot>.HTM。
  SetTemplateId=True 时把元素记录 +61 写成 TemplateId（0 = 解除模板关联）。 }
function ElWindWriteComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const Specs: TSMCompSpecs; const NewBody: string; WriteBody: Boolean;
  SetTemplateId: Boolean; TemplateId: Integer; out Msg: string): Boolean;

{ 同上，但把 ExtraFiles（比如刚改过的 Text 注册表）并进同一次两阶段落盘：
  要么全成、要么全不动。模板文件加载必须用这个重载。 }
function ElWindWriteComponentsEx(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const Specs: TSMCompSpecs; const NewBody: string; WriteBody: Boolean;
  SetTemplateId: Boolean; TemplateId: Integer;
  const ExtraFiles: TSMFileWrites; out Msg: string): Boolean;

{ ---- 组件菜单动作：每个函数对应一个菜单项，返回 True = 数据/界面有变化 ---- }
function ElWindAddComponentOfType(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; TypeHeader: Word): Boolean;
function ElWindAddHtmlComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindAddTextComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindAddImageComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindAddSoundComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindAddVideoComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;

function ElWindDeleteComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindDeleteAllComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;

function ElWindToggleDisplayAt(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindToggleFullHtml(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindFullScreen(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindChangeGeometry(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindReorderComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindSendToBack(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindSelectNextComponent(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; Forward: Boolean): Boolean;
function ElWindTileComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindFitComponentSizes(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;

{ 模式切换只是界面状态（和原版一样不影响数据），返回 True 让 handler 刷新。 }
function ElWindSetMode(AForm: TForm; const AMode: string): Boolean;
function ElWindCycleMode(AForm: TForm): Boolean;

{ ---- 组件条 / 选中项 ---- }
function ElWindRefreshCompBar(AForm: TForm; AColl: TSMCollection; Slot: Integer): Integer;
function ElWindSelectedComponent(AForm: TForm): Integer;
procedure ElWindSetCompStatus(AForm: TForm; const S: string);

{ 元素记录 +61 的 TemplateId（0 = 没有关联模板）。组件条标题显示 tpl#N。 }
function ElWindElementTemplateId(AColl: TSMCollection; Slot: Integer): Integer;

{ 通用「从列表里选一项」对话框（模板选择 / 组件顺序共用）。 }
function ElWindPickFromList(const ACaption, APrompt: string;
  const AItems: TStrings; out AIndex: Integer): Boolean;

{ ---- 小工具 ---- }
function ElWindCompTypeName(TypeHeader: Word): string;
function ElWindCompTypeHeaderOfName(const AName: string): Word;
procedure ElWindLogComp(const S: string);
function ElWindSplitNumbers(const S: string; Sep: Char; var Values: array of Integer): Integer;

implementation

const
  LOG_NAME = 'sm19comp.log';

{ ================================================================== 字节工具 }

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function CopyBytes(const B: TBytes): TBytes;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[0], Length(B));
end;

{ string 的原始字节（不做任何编码转换）。文件读写只用它：正文/模板名里的
  UTF-8 字节必须原样进出，过一遍 TStringList 会被 CP936 改写。 }
function StrToBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function BytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function LoadFileBytes(const Path: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(Path) then
    Exit;
  try
    fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(Data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Data[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

{ ================================================================== 日志 }

procedure ElWindLogComp(const S: string);
var
  fn: string;
  fs: TFileStream;
  line: RawByteString;
begin
  fn := ExtractFilePath(ParamStr(0)) + LOG_NAME;
  line := RawByteString(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + S + LineEnding);
  try
    if FileExists(fn) then
      fs := TFileStream.Create(fn, fmOpenWrite or fmShareDenyNone)
    else
      fs := TFileStream.Create(fn, fmCreate);
    try
      fs.Seek(0, soEnd);
      if Length(line) > 0 then
        fs.WriteBuffer(line[1], Length(line));
    finally
      fs.Free;
    end;
  except
    { 日志绝不能打断菜单动作 }
  end;
end;

{ ================================================================== 类型名 }

function ElWindCompTypeName(TypeHeader: Word): string;
begin
  Result := ComponentTypeName(TypeHeader);
  if Result = 'unknown' then
    Result := Format('type$%.4x', [TypeHeader]);
end;

function ElWindCompTypeHeaderOfName(const AName: string): Word;
var
  n: string;
begin
  n := LowerCase(Trim(AName));
  if n = 'html' then Result := SM_COMP_HTML
  else if n = 'text' then Result := SM_COMP_TEXT
  else if n = 'rtf' then Result := SM_COMP_RTF
  else if n = 'image' then Result := SM_COMP_IMAGE
  else if n = 'sound' then Result := SM_COMP_SOUND
  else if n = 'video' then Result := SM_COMP_VIDEO
  else if n = 'shape' then Result := SM_COMP_SHAPE
  else Result := 0;
end;

{ ================================================================== 基本读写 }

type
  TCompPaths = record
    Root: string;
    ElementInfo: string;
    Compon: string;
    ElementsDir: string;
    TemplateRtx: string;
    TemplateMem: string;
    TemplateLst: string;
    TemplatePtr: string;
    TextRtx: string;
    TextMem: string;
    TextLst: string;
    TextPtr: string;
  end;

function PathsOf(const ARoot: string): TCompPaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(ARoot);
  Result.Root := b;
  Result.ElementInfo := b + 'info' + PathDelim + 'ElementInfo.dat';
  Result.Compon := b + 'info' + PathDelim + 'compon.dat';
  Result.ElementsDir := b + 'elements';
  Result.TemplateRtx := b + 'registry' + PathDelim + 'Template.rtx';
  Result.TemplateMem := b + 'registry' + PathDelim + 'Template.mem';
  Result.TemplateLst := b + 'registry' + PathDelim + 'Template.lst';
  Result.TemplatePtr := b + 'registry' + PathDelim + 'Template.ptr';
  Result.TextRtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.TextMem := b + 'registry' + PathDelim + 'Text.mem';
  Result.TextLst := b + 'registry' + PathDelim + 'Text.lst';
  Result.TextPtr := b + 'registry' + PathDelim + 'Text.ptr';
end;

function ElementRecOf(const Info: TBytes; Slot: Integer; out Rec: TBytes): Boolean;
begin
  Result := False;
  SetLength(Rec, 0);
  if (Slot < 1) or (Length(Info) < Slot * SM_ELEMENT_SIZE) then
    Exit;
  SetLength(Rec, SM_ELEMENT_SIZE);
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE], Rec[0], SM_ELEMENT_SIZE);
  { 空槽（titleTextId = -1）不能挂组件 }
  if GetI32(Rec, EI_TITLE_ID) = SM_FREE_TITLE_ID then
    Exit;
  Result := True;
end;

function ElWindElementTemplateId(AColl: TSMCollection; Slot: Integer): Integer;
var
  P: TCompPaths;
  Info, Rec: TBytes;
begin
  Result := 0;
  if (AColl = nil) or (Slot < 1) then
    Exit;
  P := PathsOf(AColl.Root);
  if not LoadFileBytes(P.ElementInfo, Info) then
    Exit;
  if not ElementRecOf(Info, Slot, Rec) then
    Exit;
  Result := GetI32(Rec, EI_TEMPLATE);
end;

function GroupToSpecs(const G: TSMComponentGroup; out Specs: TSMCompSpecs): Boolean;
var
  k: Integer;
begin
  SetLength(Specs, Length(G.Components));
  for k := 0 to High(G.Components) do
  begin
    Specs[k].TypeHeader := G.Components[k].TypeHeader;
    Specs[k].RegistryId := G.Components[k].RegistryId;
    Specs[k].Geo.Left := G.Components[k].Left;
    Specs[k].Geo.Top := G.Components[k].Top;
    Specs[k].Geo.Width := G.Components[k].Width;
    Specs[k].Geo.Height := G.Components[k].Height;
    Specs[k].Geo.DisplayAt := G.Components[k].DisplayAt;
    Specs[k].Geo.IsFullHtml := G.Components[k].IsFullHtml;
  end;
  Result := True;
end;

function SpecsToParts(const Specs: TSMCompSpecs; out Headers: TSMWordArray;
  out Geos: TSMGeometryArray; out Rids: TSMLongIntArray): Boolean;
var
  k: Integer;
begin
  SetLength(Headers, Length(Specs));
  SetLength(Geos, Length(Specs));
  SetLength(Rids, Length(Specs));
  for k := 0 to High(Specs) do
  begin
    Headers[k] := Specs[k].TypeHeader;
    Geos[k] := Specs[k].Geo;
    Rids[k] := Specs[k].RegistryId;
  end;
  Result := True;
end;

function ElWindReadComponents(AColl: TSMCollection; Slot: Integer;
  out Specs: TSMCompSpecs; out ComponPos: Integer): Boolean;
var
  P: TCompPaths;
  Info, Compon: TBytes;
  Rec: TBytes;
  G: TSMComponentGroup;
begin
  Result := False;
  SetLength(Specs, 0);
  ComponPos := SM_NO_COMPON;
  if (AColl = nil) or (Slot < 1) then
    Exit;
  P := PathsOf(AColl.Root);
  if not LoadFileBytes(P.ElementInfo, Info) then
    Exit;
  if not ElementRecOf(Info, Slot, Rec) then
    Exit;
  ComponPos := GetI32(Rec, EI_COMPON_POS);
  if ComponPos < 0 then
  begin
    Result := True;             { 合法状态：元素没有组件 }
    Exit;
  end;
  if not LoadFileBytes(P.Compon, Compon) then
    Exit;
  if not ParseGroup(Compon, ComponPos, G) then
    Exit;
  GroupToSpecs(G, Specs);
  Result := True;
end;

function ElWindWriteComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const Specs: TSMCompSpecs; const NewBody: string; WriteBody: Boolean;
  SetTemplateId: Boolean; TemplateId: Integer; out Msg: string): Boolean;
var
  none: TSMFileWrites;
begin
  SetLength(none, 0);
  Result := ElWindWriteComponentsEx(AForm, AColl, Slot, Specs, NewBody, WriteBody,
    SetTemplateId, TemplateId, none, Msg);
end;

function ElWindWriteComponentsEx(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const Specs: TSMCompSpecs; const NewBody: string; WriteBody: Boolean;
  SetTemplateId: Boolean; TemplateId: Integer;
  const ExtraFiles: TSMFileWrites; out Msg: string): Boolean;
var
  P: TCompPaths;
  Info, Compon, Rec, Block: TBytes;
  G: TSMComponentGroup;
  HaveOldGroup: Boolean;
  OldPos, OldSpan, SlotNo, NewPos, i: Integer;
  Reserved: TBytes;
  Headers: TSMWordArray;
  Geos: TSMGeometryArray;
  Rids: TSMLongIntArray;
  Writes: TSMFileWrites;
  Detail: TStringList;
  HtmPath: string;
  HtmData: TBytes;

  procedure AddWrite(const APath: string; const AData: TBytes);
  var
    k: Integer;
  begin
    k := Length(Writes);
    SetLength(Writes, k + 1);
    Writes[k].Path := APath;
    Writes[k].Data := AData;
  end;

begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := 'no collection / invalid slot';
    Exit;
  end;
  P := PathsOf(AColl.Root);
  if not LoadFileBytes(P.ElementInfo, Info) then
  begin
    Msg := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  if (Length(Info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    Msg := 'ElementInfo.dat is not a whole number of 118-byte records';
    Exit;
  end;
  if not ElementRecOf(Info, Slot, Rec) then
  begin
    Msg := Format('slot %d is out of range or a free slot', [Slot]);
    Exit;
  end;
  if not LoadFileBytes(P.Compon, Compon) then
  begin
    Msg := 'cannot read info\compon.dat';
    Exit;
  end;

  { 旧组：读取 span / 参数块 / 槽位号 }
  OldPos := GetI32(Rec, EI_COMPON_POS);
  HaveOldGroup := False;
  SetLength(Reserved, 0);
  SlotNo := Slot;
  OldSpan := 0;
  if OldPos >= 0 then
  begin
    if (OldPos + 4 > Length(Compon)) or (not ParseGroup(Compon, OldPos, G)) then
    begin
      Msg := Format('slot %d: component group at %d is not parseable', [Slot, OldPos]);
      Exit;
    end;
    HaveOldGroup := True;
    OldSpan := G.Span;
    if G.Slot <> 0 then
      SlotNo := G.Slot;
    if Length(G.Reserved) >= 11 then
      Reserved := CopyBytes(G.Reserved);
  end;
  if Length(Reserved) = 0 then
    Reserved := StandardReserved;

  { 组块：0 个组件 = 元素没有组件（cpos := -1），否则构造新块 }
  SetLength(Block, 0);
  NewPos := SM_NO_COMPON;
  if Length(Specs) > 0 then
  begin
    SpecsToParts(Specs, Headers, Geos, Rids);
    try
      Block := BuildBlockEx(SlotNo, Headers, Geos, Rids, Reserved);
    except
      on E: Exception do
      begin
        Msg := 'component block build failed: ' + E.Message;
        Exit;
      end;
    end;
    if HaveOldGroup and (Length(Block) = OldSpan) then
    begin
      { 同长：原地覆盖，元素记录不用动 }
      Move(Block[0], Compon[OldPos], Length(Block));
      NewPos := OldPos;
    end
    else
    begin
      try
        NewPos := AppendBlock(Compon, Block);
      except
        on E: Exception do
        begin
          Msg := 'component block append failed: ' + E.Message;
          Exit;
        end;
      end;
    end;
  end;

  { 元素记录：+6 指向新组（或 -1） }
  PutI32(Rec, EI_COMPON_POS, NewPos);
  if SetTemplateId then
    PutI32(Rec, EI_TEMPLATE, TemplateId);
  try
    PutElementRecord(Info, Slot, Rec);
  except
    on E: Exception do
    begin
      Msg := 'element record write failed: ' + E.Message;
      Exit;
    end;
  end;

  { 落盘前自检：compon.dat 必须仍能被 ScanGroups 整段铺满 }
  Detail := TStringList.Create;
  try
    if not VerifyTiling(Compon, Detail) then
    begin
      Msg := 'compon.dat self-check failed: ' + Detail.Text;
      Exit;
    end;
  finally
    Detail.Free;
  end;

  SetLength(Writes, 0);
  AddWrite(P.ElementInfo, Info);
  AddWrite(P.Compon, Compon);
  if WriteBody then
  begin
    HtmPath := IncludeTrailingPathDelimiter(P.ElementsDir) + IntToStr(Slot) + '.HTM';
    if Pos('<html', LowerCase(NewBody)) > 0 then
      HtmData := StrToBytes(NewBody)              { 文件本身就是完整 HTML，原样落盘 }
    else
      HtmData := StrToBytes(BodyToElementHtml(NewBody));
    AddWrite(HtmPath, HtmData);
  end;
  for i := 0 to High(ExtraFiles) do
    AddWrite(ExtraFiles[i].Path, ExtraFiles[i].Data);
  if not CommitFiles(Writes, Msg) then
  begin
    Msg := 'commit failed: ' + Msg;
    Exit;
  end;

  ElWindLogComp(Format(
    'write slot=%d comps=%d oldPos=%d newPos=%d inplace=%s templateId=%s%d',
    [Slot, Length(Specs), OldPos, NewPos,
     BoolToStr(HaveOldGroup and (NewPos = OldPos) and (Length(Block) > 0), True),
     BoolToStr(SetTemplateId, True), TemplateId]));
  Result := True;
end;

{ ================================================================== 几何工具 }

function ClampSmall(AValue: Integer): SmallInt;
begin
  if AValue < -32768 then
    Result := -32768
  else if AValue > 32767 then
    Result := 32767
  else
    Result := SmallInt(AValue);
end;

function NewComponentGeo(TypeHeader: Word; Count: Integer): TSMComponentGeometry;
var
  off: Integer;
begin
  Result := GEO_SINGLE;
  Result.IsFullHtml := TypeHeader = SM_COMP_HTML;
  { 已有组件时向右下错开，避免新组件完全盖住旧组件 }
  if Count > 0 then
  begin
    off := Count * 120;
    Result.Left := ClampSmall(GEO_SINGLE.Left + off);
    Result.Top := ClampSmall(GEO_SINGLE.Top + off);
    Result.Width := ClampSmall(GEO_SINGLE.Width - off * 2);
    Result.Height := ClampSmall(GEO_SINGLE.Height - off * 2);
    if Result.Width < 500 then
      Result.Width := 500;
    if Result.Height < 500 then
      Result.Height := 500;
  end;
end;

function ElWindSplitNumbers(const S: string; Sep: Char;
  var Values: array of Integer): Integer;
var
  i, n, start: Integer;
  part: string;
begin
  n := 0;
  start := 1;
  for i := 1 to Length(S) + 1 do
    if (i > Length(S)) or (S[i] = Sep) then
    begin
      part := Trim(Copy(S, start, i - start));
      if n <= High(Values) then
        Values[n] := StrToIntDef(part, 0);
      Inc(n);
      start := i + 1;
    end;
  Result := n;
end;

function ParseGeometryArg(const S: string; out Geo: TSMComponentGeometry): Boolean;
var
  v: array[0..3] of Integer;
  n: Integer;
begin
  Result := False;
  n := ElWindSplitNumbers(S, ',', v);
  if n < 4 then
    Exit;
  Geo.Left := ClampSmall(v[0]);
  Geo.Top := ClampSmall(v[1]);
  Geo.Width := ClampSmall(v[2]);
  Geo.Height := ClampSmall(v[3]);
  Result := True;
end;

{ ================================================================== 组件条 }

function ElWindCompBarOf(AForm: TForm): TElCompBar;
var
  c: TComponent;
  host: TWinControl;
begin
  Result := nil;
  if AForm = nil then
    Exit;
  c := AForm.FindComponent('ElCompBar');
  if c is TElCompBar then
    Exit(TElCompBar(c));
  host := nil;
  c := AForm.FindComponent('ScrollBox1');
  if c is TWinControl then
    host := TWinControl(c);
  Result := TElCompBar.CreateBar(AForm, AForm);
  Result.Name := 'ElCompBar';
  if host <> nil then
    Result.Parent := host
  else
    Result.Parent := AForm;
  ElWindLogComp('comp bar created');
end;

constructor TElCompBar.CreateBar(AOwner: TComponent; AForm: TForm);
begin
  inherited Create(AOwner);
  FForm := AForm;
  FMode := 'editing';
  FLastMsg := '';
  SetLength(FSpecs, 0);
  FSlot := 0;
  Caption := '';
  BevelOuter := bvNone;
  Color := clBtnFace;
  ParentColor := False;
  Width := 238;
  Align := alLeft;
  FTitle := TLabel.Create(Self);
  FTitle.Parent := Self;
  FTitle.Align := alTop;
  FTitle.Height := 22;
  FTitle.Layout := tlCenter;
  FTitle.Caption := 'Components';
  FTitle.Font.Style := [fsBold];
  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := 54;
  FStatus.Layout := tlTop;
  FStatus.WordWrap := True;
  FStatus.Caption := 'no collection loaded';
  FList := TCheckListBox.Create(Self);
  FList.Parent := Self;
  FList.Align := alClient;
  FList.BorderStyle := bsSingle;
  FList.OnClick := @ListClick;
  FList.ItemHeight := 18;
end;

procedure TElCompBar.ListClick(Sender: TObject);
begin
  FLastMsg := '';
  UpdateStatus;
  UpdateBodyVisibility;
  ElWindLogComp(Format('bar click slot=%d sel=%d', [FSlot, SelIndex]));
end;

function TElCompBar.BodyPanel: TControl;
var
  c: TComponent;
begin
  Result := nil;
  if FForm = nil then
    Exit;
  c := FForm.FindComponent('BodyHtml');
  if c is TControl then
    Result := TControl(c);
end;

procedure TElCompBar.UpdateBodyVisibility;
var
  i, htmlIdx: Integer;
  p: TControl;
begin
  p := BodyPanel;
  if p = nil then
    Exit;
  htmlIdx := -1;
  for i := 0 to High(FSpecs) do
    if FSpecs[i].TypeHeader = SM_COMP_HTML then
    begin
      htmlIdx := i;
      Break;
    end;
  if (htmlIdx >= 0) and (htmlIdx < FList.Count) then
    p.Visible := FList.Checked[htmlIdx]
  else
    p.Visible := True;
end;

procedure TElCompBar.UpdateStatus;
var
  k: Integer;
  s: TSMCompSpec;
  face: string;
begin
  if FLastMsg <> '' then
  begin
    FStatus.Caption := FLastMsg;
    Exit;
  end;
  k := SelIndex;
  if (k < 0) or (k > High(FSpecs)) then
  begin
    FStatus.Caption := Format('slot %d: %d component(s)', [FSlot, Length(FSpecs)]);
    Exit;
  end;
  s := FSpecs[k];
  if s.Geo.DisplayAt = SM_DISPLAY_Q then
    face := 'Q(255)'
  else if s.Geo.DisplayAt = SM_DISPLAY_A then
    face := 'A(223)'
  else
    face := IntToStr(s.Geo.DisplayAt);
  FStatus.Caption := Format('#%d %s %d,%d %dx%d face=%s rid=%d full=%s',
    [k + 1, ElWindCompTypeName(s.TypeHeader),
     s.Geo.Left, s.Geo.Top, s.Geo.Width, s.Geo.Height,
     face, s.RegistryId, BoolToStr(s.Geo.IsFullHtml, True)]);
end;

procedure TElCompBar.UpdateTitle;
begin
  if FTemplateId > 0 then
    FTitle.Caption := Format('Components [%s] tpl#%d', [FMode, FTemplateId])
  else
    FTitle.Caption := 'Components [' + FMode + ']';
end;

procedure TElCompBar.SetSpecs(const AValue: TSMCompSpecs);
var
  i: Integer;
  t: string;
  faceCh: Char;
begin
  FSpecs := AValue;
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for i := 0 to High(FSpecs) do
    begin
      if FSpecs[i].Geo.DisplayAt = SM_DISPLAY_Q then
        faceCh := 'Q'
      else if FSpecs[i].Geo.DisplayAt = SM_DISPLAY_A then
        faceCh := 'A'
      else
        faceCh := '?';
      t := Format('%d.%s %s %dx%d', [i + 1,
        UpperCase(ElWindCompTypeName(FSpecs[i].TypeHeader)),
        faceCh, FSpecs[i].Geo.Width, FSpecs[i].Geo.Height]);
      FList.Items.Add(t);
      FList.Checked[i] := True;
    end;
  finally
    FList.Items.EndUpdate;
  end;
  if (FList.Count > 0) then
  begin
    if (FList.ItemIndex < 0) or (FList.ItemIndex > FList.Count - 1) then
      FList.ItemIndex := 0;
  end;
  UpdateStatus;
  UpdateBodyVisibility;
end;

procedure TElCompBar.SetTarget(AColl: TSMCollection; Slot: Integer);
var
  Specs: TSMCompSpecs;
  cpos, keep: Integer;
begin
  FSlot := Slot;
  SetLength(Specs, 0);
  FTemplateId := 0;
  if (AColl <> nil) and (Slot >= 1) then
  begin
    ElWindReadComponents(AColl, Slot, Specs, cpos);
    FTemplateId := ElWindElementTemplateId(AColl, Slot);
  end;
  { 刷新后保留选中项：加完组件要停在新增的那个上，而不是跳回 #1 }
  keep := FList.ItemIndex;
  FList.ItemIndex := -1;
  SetSpecs(Specs);
  if (FList.Count > 0) and (keep >= 0) then
  begin
    if keep > FList.Count - 1 then
      keep := FList.Count - 1;
    FList.ItemIndex := keep;
  end;
  UpdateStatus;
  UpdateBodyVisibility;
  UpdateTitle;
end;

procedure TElCompBar.SetMode(const AMode: string);
begin
  FMode := AMode;
  UpdateTitle;
end;

procedure TElCompBar.SetLastMessage(const S: string);
begin
  FLastMsg := S;
  UpdateStatus;
end;

function TElCompBar.SelIndex: Integer;
begin
  Result := FList.ItemIndex;
end;

procedure TElCompBar.SelIndexSet(Value: Integer);
begin
  if FList.Count = 0 then
    Exit;
  if Value < 0 then
    Value := 0;
  if Value > FList.Count - 1 then
    Value := FList.Count - 1;
  FList.ItemIndex := Value;
  UpdateStatus;
  UpdateBodyVisibility;
end;

function ElWindRefreshCompBar(AForm: TForm; AColl: TSMCollection; Slot: Integer): Integer;
var
  bar: TElCompBar;
  Specs: TSMCompSpecs;
  cpos: Integer;
begin
  Result := 0;
  if AForm = nil then
    Exit;
  bar := ElWindCompBarOf(AForm);
  if bar = nil then
    Exit;
  bar.SetTarget(AColl, Slot);
  if (AColl <> nil) and (Slot >= 1) then
  begin
    ElWindReadComponents(AColl, Slot, Specs, cpos);
    Result := Length(Specs);
  end;
end;

function ElWindSelectedComponent(AForm: TForm): Integer;
var
  bar: TElCompBar;
begin
  Result := -1;
  bar := ElWindCompBarOf(AForm);
  if bar <> nil then
    Result := bar.SelIndex;
end;

procedure ElWindSetCompStatus(AForm: TForm; const S: string);
var
  bar: TElCompBar;
begin
  bar := ElWindCompBarOf(AForm);
  if bar <> nil then
    bar.SetLastMessage(S);
  ElWindLogComp('status: ' + S);
end;

function ElWindSetMode(AForm: TForm; const AMode: string): Boolean;
var
  bar: TElCompBar;
begin
  bar := ElWindCompBarOf(AForm);
  if bar <> nil then
    bar.SetMode(AMode);
  ElWindLogComp('mode -> ' + AMode);
  Result := True;
end;

function ElWindCycleMode(AForm: TForm): Boolean;
var
  m: string;
  bar: TElCompBar;
begin
  m := 'editing';
  bar := ElWindCompBarOf(AForm);
  if bar <> nil then
    m := bar.FMode;
  if m = 'presentation' then
    Result := ElWindSetMode(AForm, 'editing')
  else if m = 'editing' then
    Result := ElWindSetMode(AForm, 'dragging')
  else
    Result := ElWindSetMode(AForm, 'presentation');
end;

{ ================================================================== 公共动作 }

function ElWindAddComponentOfType(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; TypeHeader: Word): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, n: Integer;
  sp: TSMCompSpec;
  msg: string;
  bar: TElCompBar;
begin
  Result := False;
  if (AForm = nil) or (AColl = nil) or (Slot < 1) then
  begin
    ElWindLogComp('add component ignored: no collection/slot');
    Exit;
  end;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    ElWindLogComp(Format('add component: slot %d unreadable', [Slot]));
    Exit;
  end;
  n := Length(Specs);
  sp.TypeHeader := TypeHeader;
  sp.Geo := NewComponentGeo(TypeHeader, n);
  sp.RegistryId := 0;
  SetLength(Specs, n + 1);
  Specs[n] := sp;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('add component FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Add component failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  bar := ElWindCompBarOf(AForm);
  if bar <> nil then
    bar.SelIndexSet(n);
  ElWindSetCompStatus(AForm, Format('Added %s component -> %d total',
    [ElWindCompTypeName(TypeHeader), n + 1]));
  Result := True;
end;

function ElWindAddHtmlComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindAddComponentOfType(AForm, AColl, Slot, SM_COMP_HTML);
end;

function ElWindAddTextComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindAddComponentOfType(AForm, AColl, Slot, SM_COMP_TEXT);
end;

function ElWindAddImageComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindAddComponentOfType(AForm, AColl, Slot, SM_COMP_IMAGE);
end;

function ElWindAddSoundComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindAddComponentOfType(AForm, AColl, Slot, SM_COMP_SOUND);
end;

function ElWindAddVideoComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindAddComponentOfType(AForm, AColl, Slot, SM_COMP_VIDEO);
end;

function ElWindDeleteComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx, i: Integer;
  msg: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  if Length(Specs) = 0 then
  begin
    ElWindSetCompStatus(AForm, 'No components to delete');
    Exit;
  end;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
    idx := High(Specs);
  for i := idx to High(Specs) - 1 do
    Specs[i] := Specs[i + 1];
  SetLength(Specs, Length(Specs) - 1);
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('delete component FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Delete component failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Deleted component #%d -> %d left',
    [idx + 1, Length(Specs)]));
  Result := True;
end;

function ElWindDeleteAllComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, n: Integer;
  msg: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  n := Length(Specs);
  if n = 0 then
  begin
    ElWindSetCompStatus(AForm, 'No components to delete');
    Exit;
  end;
  SetLength(Specs, 0);
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('delete all components FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Delete components failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Deleted all %d components (componPos = -1)', [n]));
  Result := True;
end;

function ElWindToggleDisplayAt(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx: Integer;
  msg: string;
  newFace: Byte;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
  begin
    ElWindSetCompStatus(AForm, 'No component selected');
    Exit;
  end;
  if Specs[idx].Geo.DisplayAt = SM_DISPLAY_A then
  begin
    Specs[idx].Geo.DisplayAt := SM_DISPLAY_Q;
    newFace := SM_DISPLAY_Q;
  end
  else
  begin
    Specs[idx].Geo.DisplayAt := SM_DISPLAY_A;
    newFace := SM_DISPLAY_A;
  end;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('displayAt FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Change displayAt failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Component #%d displayAt -> %d', [idx + 1, newFace]));
  Result := True;
end;

function ElWindToggleFullHtml(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx: Integer;
  msg: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
  begin
    ElWindSetCompStatus(AForm, 'No component selected');
    Exit;
  end;
  if Specs[idx].TypeHeader <> SM_COMP_HTML then
  begin
    ElWindSetCompStatus(AForm, 'Full HTML only applies to HTML components');
    Exit;
  end;
  Specs[idx].Geo.IsFullHtml := not Specs[idx].Geo.IsFullHtml;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('full HTML FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Toggle full HTML failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Component #%d isFullHtml -> %s',
    [idx + 1, BoolToStr(Specs[idx].Geo.IsFullHtml, True)]));
  Result := True;
end;

function ElWindFullScreen(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx: Integer;
  msg: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  if Length(Specs) <> 1 then
  begin
    ElWindSetCompStatus(AForm, Format('Full screen needs exactly 1 component (have %d)',
      [Length(Specs)]));
    Exit;
  end;
  idx := 0;
  Specs[idx].Geo.Left := GEO_SINGLE.Left;
  Specs[idx].Geo.Top := GEO_SINGLE.Top;
  Specs[idx].Geo.Width := GEO_SINGLE.Width;
  Specs[idx].Geo.Height := GEO_SINGLE.Height;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('full screen FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Full screen failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Component #1 -> full screen %dx%d',
    [GEO_SINGLE.Width, GEO_SINGLE.Height]));
  Result := True;
end;

function ElWindChangeGeometry(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx: Integer;
  msg: string;
  v: array[0..3] of Integer;
  dlg: TChangeCompSize;
  geo: TSMComponentGeometry;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
  begin
    ElWindSetCompStatus(AForm, 'No component selected');
    Exit;
  end;
  geo := Specs[idx].Geo;
  if ElWindAutoGeometry <> '' then
  begin
    if not ParseGeometryArg(ElWindAutoGeometry, geo) then
    begin
      ElWindSetCompStatus(AForm, 'Bad --auto-geometry value: ' + ElWindAutoGeometry);
      Exit;
    end;
  end
  else
  begin
    { 用现成的 uChangeCompSize 对话框。它自己的 OKBtnClick 还是
      DispatchAction 占位（会弹 Not implemented）——这里把实例上的 OnClick
      摘掉，靠 TBitBtn.Kind=bkOK 自己把 ModalResult 置成 mrOk。
      .pas 文件一个字节不用改。 }
    dlg := TChangeCompSize.Create(Application);
    try
      dlg.Caption := Format('Change component size - #%d %s',
        [idx + 1, ElWindCompTypeName(Specs[idx].TypeHeader)]);
      dlg.ComboBox1.Text := ElWindCompTypeName(Specs[idx].TypeHeader);
      dlg.XEdit.Text := IntToStr(geo.Left);
      dlg.YEdit.Text := IntToStr(geo.Top);
      dlg.WEdit.Text := IntToStr(geo.Width);
      dlg.HEdit.Text := IntToStr(geo.Height);
      dlg.OKBtn.OnClick := nil;
      if dlg.ShowModal <> mrOk then
      begin
        ElWindSetCompStatus(AForm, 'Change size cancelled');
        Exit;
      end;
      v[0] := StrToIntDef(dlg.XEdit.Text, geo.Left);
      v[1] := StrToIntDef(dlg.YEdit.Text, geo.Top);
      v[2] := StrToIntDef(dlg.WEdit.Text, geo.Width);
      v[3] := StrToIntDef(dlg.HEdit.Text, geo.Height);
      geo.Left := ClampSmall(v[0]);
      geo.Top := ClampSmall(v[1]);
      geo.Width := ClampSmall(v[2]);
      geo.Height := ClampSmall(v[3]);
    finally
      dlg.Free;
    end;
  end;
  Specs[idx].Geo := geo;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('geometry FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Change component size failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('#%d geometry -> %d,%d %dx%d',
    [idx + 1, geo.Left, geo.Top, geo.Width, geo.Height]));
  Result := True;
end;

function ElWindMoveSelectedTo(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  ANewIndex: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx: Integer;
  msg: string;
  sp: TSMCompSpec;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
  begin
    ElWindSetCompStatus(AForm, 'No component selected');
    Exit;
  end;
  if ANewIndex < 0 then
    ANewIndex := 0;
  if ANewIndex > High(Specs) then
    ANewIndex := High(Specs);
  if ANewIndex = idx then
    Exit;
  sp := Specs[idx];
  if ANewIndex > idx then
  begin
    Move(Specs[idx + 1], Specs[idx], (ANewIndex - idx) * SizeOf(TSMCompSpec));
  end
  else
  begin
    Move(Specs[ANewIndex], Specs[ANewIndex + 1], (idx - ANewIndex) * SizeOf(TSMCompSpec));
  end;
  Specs[ANewIndex] := sp;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('reorder FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Reorder components failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindCompBarOf(AForm).SelIndexSet(ANewIndex);
  ElWindSetCompStatus(AForm, Format('Component moved #%d -> #%d', [idx + 1, ANewIndex + 1]));
  Result := True;
end;

function ElWindPickFromList(const ACaption, APrompt: string;
  const AItems: TStrings; out AIndex: Integer): Boolean;
var
  F: TForm;
  L: TLabel;
  LB: TListBox;
  B1, B2: TButton;
begin
  Result := False;
  AIndex := -1;
  if AItems.Count = 0 then
    Exit;
  F := TForm.CreateNew(nil);
  try
    F.Caption := ACaption;
    F.BorderStyle := bsDialog;
    F.Position := poScreenCenter;
    F.Width := 430;
    F.Height := 380;
    F.Font.Name := 'Segoe UI';
    F.Font.Size := 9;
    L := TLabel.Create(F);
    L.Parent := F;
    L.Left := 12;
    L.Top := 10;
    L.Caption := APrompt;
    L.AutoSize := True;
    LB := TListBox.Create(F);
    LB.Parent := F;
    LB.Left := 12;
    LB.Top := 34;
    LB.Width := F.ClientWidth - 24;
    LB.Height := F.ClientHeight - 90;
    LB.Anchors := [akLeft, akTop, akRight, akBottom];
    LB.Items.Assign(AItems);
    LB.ItemIndex := 0;
    B1 := TButton.Create(F);
    B1.Parent := F;
    B1.Caption := 'OK';
    B1.ModalResult := mrOk;
    B1.Default := True;
    B1.Width := 84;
    B1.Left := F.ClientWidth - 196;
    B1.Top := F.ClientHeight - 42;
    B1.Anchors := [akRight, akBottom];
    B2 := TButton.Create(F);
    B2.Parent := F;
    B2.Caption := 'Cancel';
    B2.ModalResult := mrCancel;
    B2.Cancel := True;
    B2.Width := 84;
    B2.Left := F.ClientWidth - 104;
    B2.Top := F.ClientHeight - 42;
    B2.Anchors := [akRight, akBottom];
    Result := F.ShowModal = mrOk;
    AIndex := LB.ItemIndex;
  finally
    F.Free;
  end;
end;

function ElWindReorderComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx, i, target: Integer;
  names: TStringList;
  auto: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  if Length(Specs) = 0 then
  begin
    ElWindSetCompStatus(AForm, 'No components');
    Exit;
  end;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
    idx := 0;
  auto := LowerCase(Trim(ElWindAutoOrder));
  if auto <> '' then
  begin
    target := idx;
    if auto = 'up' then
      target := idx - 1
    else if auto = 'down' then
      target := idx + 1
    else if (auto = 'toend') or (auto = 'last') then
      target := High(Specs)
    else if (auto = 'tofront') or (auto = 'first') then
      target := 0;
    if target < 0 then target := 0;
    if target > High(Specs) then target := High(Specs);
    Exit(ElWindMoveSelectedTo(AForm, AColl, Slot, target));
  end;
  names := TStringList.Create;
  try
    for i := 0 to High(Specs) do
      names.Add(Format('%d: %s %dx%d', [i + 1,
        ElWindCompTypeName(Specs[i].TypeHeader),
        Specs[i].Geo.Width, Specs[i].Geo.Height]));
    if not ElWindPickFromList('Component order',
      Format('Move component #%d to position:', [idx + 1]), names, target) then
    begin
      ElWindSetCompStatus(AForm, 'Component order cancelled');
      Exit;
    end;
  finally
    names.Free;
  end;
  Result := ElWindMoveSelectedTo(AForm, AColl, Slot, target);
end;

function ElWindSendToBack(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
begin
  Result := ElWindMoveSelectedTo(AForm, AColl, Slot, 0);
end;

function ElWindSelectNextComponent(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; Forward: Boolean): Boolean;
var
  bar: TElCompBar;
  idx, n: Integer;
begin
  Result := False;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  bar := ElWindCompBarOf(AForm);
  if (bar = nil) or (bar.FList.Count = 0) then
  begin
    ElWindSetCompStatus(AForm, 'No components');
    Exit;
  end;
  idx := bar.SelIndex;
  n := bar.FList.Count;
  if Forward then
    idx := (idx + 1) mod n
  else
    idx := (idx - 1 + n) mod n;
  bar.SelIndexSet(idx);
  ElWindSetCompStatus(AForm, Format('Selected component #%d of %d', [idx + 1, n]));
  Result := True;
end;

function ElWindTileComponents(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, n, i, cols, rows, cw, ch, col, row: Integer;
  msg: string;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  n := Length(Specs);
  if n < 2 then
  begin
    ElWindSetCompStatus(AForm, 'Tile needs at least 2 components');
    Exit;
  end;
  cols := 1;
  while cols * cols < n do
    Inc(cols);
  rows := (n + cols - 1) div cols;
  cw := (9700 - 100) div cols;
  ch := (9300 - 200) div rows;
  for i := 0 to n - 1 do
  begin
    col := i mod cols;
    row := i div cols;
    Specs[i].Geo.Left := ClampSmall(100 + col * cw + 50);
    Specs[i].Geo.Top := ClampSmall(200 + row * ch + 50);
    Specs[i].Geo.Width := ClampSmall(cw - 100);
    Specs[i].Geo.Height := ClampSmall(ch - 100);
  end;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('tile FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Tile components failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Tiled %d components (%dx%d grid)', [n, cols, rows]));
  Result := True;
end;

function ElWindFitComponentSizes(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos, idx, i: Integer;
  msg: string;
  geo: TSMComponentGeometry;
begin
  Result := False;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
    Exit;
  idx := ElWindSelectedComponent(AForm);
  if (idx < 0) or (idx > High(Specs)) then
  begin
    ElWindSetCompStatus(AForm, 'No component selected');
    Exit;
  end;
  geo := Specs[idx].Geo;
  for i := 0 to High(Specs) do
  begin
    Specs[i].Geo.Left := geo.Left;
    Specs[i].Geo.Top := geo.Top;
    Specs[i].Geo.Width := geo.Width;
    Specs[i].Geo.Height := geo.Height;
  end;
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False, False, 0, msg) then
  begin
    ElWindLogComp('fit sizes FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Fit sizes failed', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('All %d components -> #%d size %dx%d',
    [Length(Specs), idx + 1, geo.Width, geo.Height]));
  Result := True;
end;

end.

unit uScriptEditor;
{ R13：Script Editor 菜单接线。

  这个窗口编辑的是「脚本」——原版把脚本作为注册表族 registry\Script.*
  里的一个文本成员（四件套 .mem/.rtx/.lst/.ptr，30/随机访问 rtx/8/4 字节，
  与 Text 族同构，见 smtextreg + smregistryops）。本版：

    · 打开：从 registry\Script.* 里挑当前脚本
        - 优先挑「引用链里有当前元素槽位」的成员（场景：元素窗口里
          Create script 打开；槽位来自 smactivectx.ActiveSlot）；
        - 否则挑第一个活成员；
        - 一个都没有 → 空白草稿，第一次保存时创建新成员。
    · 保存 / OK：真写 registry\Script.* 四件套（两阶段落盘）：
        - 已有成员 → 追加一条新 rtx 记录并把 .mem 的 +10/+14 指过去，
          旧 rtx 段留作垃圾（随机访问族合法，与删除时保留 rtxLength
          的实测行为一致），.ptr 按文本排序键重新定位；
        - 草稿 → smregistryops.RegAddTextMember 建成员；如果当前有元素
          槽位，再补一个 .lst 节点并把 useCount/lstRelated 指向它，
          这样它真的算「挂在当前元素上的脚本」。
    · Clone：真建一个内容相同的新成员（不是复制一份内存文本），随后
      编辑器切到新成员，符合「Clone the script to avoid globalizing its
      change」。
    · 右键菜单的 30 多个命令：按 .lfm 的 Hint 插入脚本命令模板到光标处
      （`Element`/`Goto`/`Message`/`Wait`/`Font`…）。需要参数的命令会弹
      InputQuery 真问一个值；自动化时用本单元的 ScriptAutoText 供给。
      Comment 插 "; 注释"。
    · 字体/字号/换行：FormCreate 真改 TMemo 的 Font（Courier New 10、
      WordWrap=False）。TMemo 没有语法高亮控件，所以「语法高亮」这一项
      本版不做，F1 帮助里写清楚。
    · 脚本**执行**本版不支持（没有 Pascal 片段解释器/执行器），这一点
      在标题栏和 F1 帮助里都明说，不假装能 Run。

  保持 DispatchAction 的入口：本文件里一个都没有 —— 上面的每一条都能
  落成「磁盘真的变了」或「控件状态真的变了」。脚本执行本身不是任何
  点击入口，所以没有留占位。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smsettings, smactivectx, smcollection, smtextreg, smregistryops;

type
  TScriptEditor = class(TForm)
    Panel1: TPanel;
    OK: TBitBtn;
    Cancel: TBitBtn;
    SaveBtn: TBitBtn;
    Clone: TBitBtn;
    Memo1: TMemo;
    PopupMenu1: TPopupMenu;
    Links1: TMenuItem;
    MIElement: TMenuItem;
    MIGoto: TMenuItem;
    MILabel: TMenuItem;
    MIMessage: TMenuItem;
    Internet1: TMenuItem;
    MIMailto: TMenuItem;
    MIURL: TMenuItem;
    Learning1: TMenuItem;
    MIDismiss: TMenuItem;
    MILearn: TMenuItem;
    Playing1: TMenuItem;
    MIFrame: TMenuItem;
    MIPlay: TMenuItem;
    MIStart: TMenuItem;
    MIStop: TMenuItem;
    MIUPlay: TMenuItem;
    MIWait: TMenuItem;
    MIWaitFrame: TMenuItem;
    Showing1: TMenuItem;
    MIDisplay: TMenuItem;
    MIFont: TMenuItem;
    MIHide: TMenuItem;
    MIMove: TMenuItem;
    MIShow: TMenuItem;
    MITextOut: TMenuItem;
    MIToggle: TMenuItem;
    MITranslate: TMenuItem;
    SuperMemo1: TMenuItem;
    MILevel: TMenuItem;
    MIMode: TMenuItem;
    MIStatus: TMenuItem;
    MITips: TMenuItem;
    Tests1: TMenuItem;
    MIDragMatchM: TMenuItem;
    MIDragMatchS: TMenuItem;
    MIDragTextMode: TMenuItem;
    MIHitTest: TMenuItem;
    WaitGrade1: TMenuItem;
    Comment1: TMenuItem;
    procedure CancelKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure CloneClick(Sender: TObject);
    procedure Comment1Click(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MIDismissClick(Sender: TObject);
    procedure MIDisplayClick(Sender: TObject);
    procedure MIDragMatchMClick(Sender: TObject);
    procedure MIDragMatchSClick(Sender: TObject);
    procedure MIDragTextModeClick(Sender: TObject);
    procedure MIElementClick(Sender: TObject);
    procedure MIFontClick(Sender: TObject);
    procedure MIFrameClick(Sender: TObject);
    procedure MIGotoClick(Sender: TObject);
    procedure MIHideClick(Sender: TObject);
    procedure MIHitTestClick(Sender: TObject);
    procedure MILabelClick(Sender: TObject);
    procedure MILearnClick(Sender: TObject);
    procedure MILevelClick(Sender: TObject);
    procedure MIMailtoClick(Sender: TObject);
    procedure MIMessageClick(Sender: TObject);
    procedure MIModeClick(Sender: TObject);
    procedure MIMoveClick(Sender: TObject);
    procedure MIPlayClick(Sender: TObject);
    procedure MIShowClick(Sender: TObject);
    procedure MIStartClick(Sender: TObject);
    procedure MIStatusClick(Sender: TObject);
    procedure MIStopClick(Sender: TObject);
    procedure MITextOutClick(Sender: TObject);
    procedure MITipsClick(Sender: TObject);
    procedure MIToggleClick(Sender: TObject);
    procedure MITranslateClick(Sender: TObject);
    procedure MIUPlayClick(Sender: TObject);
    procedure MIURLClick(Sender: TObject);
    procedure MIWaitClick(Sender: TObject);
    procedure MIWaitFrameClick(Sender: TObject);
    procedure Memo1Change(Sender: TObject);
    procedure Memo1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure OKClick(Sender: TObject);
    procedure SaveBtnClick(Sender: TObject);
    procedure WaitGrade1Click(Sender: TObject);
  private
    FMember: Integer;      { 当前 registry\Script 成员号；0 = 还没落盘的草稿 }
    FDirty: Boolean;
    FRoot: string;
    FLoading: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function  ResolveRoot: string;
    function  FamilyPath(const AExt: string): string;
    function  ReadFamily(out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
    procedure LoadScript;
    function  SaveScript(out AErr: string): Boolean;
    function  CloneScript(out AErr: string): Boolean;
    function  TargetSlot: Integer;
    procedure UpdateCaption;
    procedure InsertAtCaret(const AText: RawByteString);
    function  NextAutoArg(const ADefault: string): string;
    procedure InsertCommand(const ACommand, AArgHint, AArgDefault: string;
      ANeedArg: Boolean);
    procedure CommandNoArg(Sender: TObject; const AHandler,
      ACommand: string);
    procedure UpdateInstructionsStatus;
    procedure ShowEditorHelp;
  public
    { 自动化/自测钩子：不弹模态框时由外部设置。 }
    property CurrentMember: Integer read FMember;
    property Dirty: Boolean read FDirty;
    function LoadMemberById(AMember: Integer): Boolean;
    function ScriptText: string;
    procedure SetScriptText(const AText: string);
    function SaveNow: Boolean;
    function CloneNow: Boolean;
    function InsertCommandLine(const ACommand: string): Boolean;
  end;

var
  ScriptEditor: TScriptEditor;
  { 自动化：要编辑的成员号（0 = 自动挑）；要挂到哪个元素槽位（0 = 用活动元素） }
  ScriptTargetMember: Integer = 0;
  ScriptTargetSlot: Integer = 0;
  { 自动化：需要参数的命令按 '|' 依次取值；空 = 弹 InputQuery }
  ScriptAutoText: string = '';

implementation

{$R *.lfm}

const
  CR = #13;
  LF = #10;
  REG_MEMREC = 30;
  REG_LSTREC = 8;
  REG_TRAIL = 6;
  { registry\Script.mem 字段偏移（与 smregistryops 的约定一致） }
  RM_USE_COUNT = 0;
  RM_LINK_TYPE = 4;
  RM_RTX_OFFSET = 10;
  RM_RTX_LENGTH = 14;
  RM_LST_RELATED = 18;

{ ------------------------------------------------------------------ 字节工具 }

function StrToRawBytes(const S: string): TBytes;
var
  u: RawByteString;
begin
  u := RawByteString(S);
  SetLength(Result, Length(u));
  if Length(u) > 0 then
    Move(u[1], Result[0], Length(u));
end;

function RawBytesToRaw(const B: TBytes): RawByteString;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

procedure AppendBytes(var A: TBytes; const B: TBytes);
var
  na, nb: Integer;
begin
  na := Length(A);
  nb := Length(B);
  if nb = 0 then
    Exit;
  SetLength(A, na + nb);
  Move(B[0], A[na], nb);
end;

function ConcatBytes(const A, B: TBytes): TBytes;
var
  na, nb: Integer;
begin
  na := Length(A);
  nb := Length(B);
  SetLength(Result, na + nb);
  if na > 0 then
    Move(A[0], Result[0], na);
  if nb > 0 then
    Move(B[0], Result[na], nb);
end;

function InsertBytesAt(const Src, Ins: TBytes; At: Integer): TBytes;
var
  n, m: Integer;
begin
  n := Length(Src);
  m := Length(Ins);
  if (At < 0) or (At > n) then
    At := n;
  SetLength(Result, n + m);
  if At > 0 then
    Move(Src[0], Result[0], At);
  if m > 0 then
    Move(Ins[0], Result[At], m);
  if n - At > 0 then
    Move(Src[At], Result[At + m], n - At);
end;

{ 把一个 30 字节成员的正文换成 Text：追加新 rtx 记录 + 改 +10/+14，
  再按排序键把 .ptr 里的成员号搬到新位置。旧 rtx 段留作垃圾。 }
function UpdateMemberText(var Mem, Rtx, Ptr: TBytes; Member: Integer;
  const Text: TBytes; out AErr: string): Boolean;
var
  base, i, off, newOff, newLen, insertAt: Integer;
  blob, ptrEntry, ptrWithout, newPtr: TBytes;
  memParsed: TSMTextMem;
  n, k: Integer;
begin
  Result := False;
  AErr := '';
  base := (Member - 1) * REG_MEMREC;
  if (Member < 1) or (base + REG_MEMREC > Length(Mem)) then
  begin
    AErr := Format('member %d is out of range', [Member]);
    Exit;
  end;
  if Mem[base + RM_LINK_TYPE] = 0 then
  begin
    AErr := Format('member %d is a tombstone', [Member]);
    Exit;
  end;
  for i := 0 to High(Text) do
    if Text[i] = 0 then
    begin
      AErr := 'script text must not contain #0';
      Exit;
    end;

  newOff := Length(Rtx) + 1;
  newLen := Length(Text) + REG_TRAIL;
  SetLength(blob, newLen);
  if Length(Text) > 0 then
    Move(Text[0], blob[0], Length(Text));
  blob[Length(Text)] := $00;
  smregistryops.RegPutI32(blob, Length(Text) + 1, Member);
  blob[Length(Text) + 5] := $01;

  Rtx := ConcatBytes(Rtx, blob);
  smregistryops.RegPutI32(Mem, base + RM_RTX_OFFSET, newOff);
  smregistryops.RegPutI32(Mem, base + RM_RTX_LENGTH, newLen);

  { .ptr 去掉这个成员号，再按新文本的排序键插回去 }
  n := Length(Ptr) div 4;
  SetLength(ptrWithout, 0);
  k := 0;
  for i := 0 to n - 1 do
  begin
    off := smregistryops.RegGetI32(Ptr, i * 4);
    if off = Member then
      Continue;
    SetLength(ptrWithout, (k + 1) * 4);
    smregistryops.RegPutI32(ptrWithout, k * 4, off);
    Inc(k);
  end;
  memParsed := smtextreg.ParseMem(Mem);
  insertAt := smtextreg.PtrInsertPosition(ptrWithout, memParsed, Rtx, Text);
  SetLength(ptrEntry, 4);
  smregistryops.RegPutI32(ptrEntry, 0, Member);
  newPtr := InsertBytesAt(ptrWithout, ptrEntry, insertAt);
  Ptr := newPtr;
  Result := True;
end;

{ 给成员补一个引用链节点（真正「挂在元素上」）：.lst 追加 (slot,0)，
  useCount +1，lstRelated 指向新节点。只对没有链的新成员用。 }
function LinkMemberToSlot(var Mem, Lst: TBytes; Member, Slot: Integer;
  out AErr: string): Boolean;
var
  base, newNode: Integer;
  node: TBytes;
begin
  Result := False;
  AErr := '';
  base := (Member - 1) * REG_MEMREC;
  if (Slot < 1) or (base + REG_MEMREC > Length(Mem)) then
  begin
    AErr := 'invalid slot or member';
    Exit;
  end;
  if smregistryops.RegGetI32(Mem, base + RM_LST_RELATED) <> 0 then
  begin
    AErr := 'member already has a reference chain';
    Exit;
  end;
  newNode := Length(Lst) div REG_LSTREC + 1;
  SetLength(node, REG_LSTREC);
  smregistryops.RegPutI32(node, 0, Slot);
  smregistryops.RegPutI32(node, 4, 0);
  AppendBytes(Lst, node);
  smregistryops.RegPutI32(Mem, base + RM_USE_COUNT,
    smregistryops.RegGetI32(Mem, base + RM_USE_COUNT) + 1);
  smregistryops.RegPutI32(Mem, base + RM_LST_RELATED, newNode);
  Result := True;
end;

{ ------------------------------------------------------------------ 基础 }

procedure TScriptEditor.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TScriptEditor.ResolveRoot: string;
var
  c: TSMCollection;
begin
  Result := '';
  c := ActiveColl;
  if c <> nil then
    Result := c.Root;
  if Result = '' then
    Result := CollectionRootFor(Self);
  Result := ExcludeTrailingPathDelimiter(Trim(Result));
  if not FileExists(Result + PathDelim + 'registry' + PathDelim + 'Script.mem') then
    Result := '';
end;

function TScriptEditor.FamilyPath(const AExt: string): string;
begin
  Result := FRoot + PathDelim + 'registry' + PathDelim + 'Script.' + AExt;
end;

function TScriptEditor.ReadFamily(out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
var
  fs: TFileStream;

  function LoadOne(const APath: string; out Data: TBytes): Boolean;
  begin
    Result := False;
    SetLength(Data, 0);
    if not FileExists(APath) then
      Exit;
    try
      fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
      try
        SetLength(Data, fs.Size);
        if fs.Size > 0 then
          fs.ReadBuffer(Data[0], fs.Size);
        Result := True;
      finally
        fs.Free;
      end;
    except
      SetLength(Data, 0);
      Result := False;
    end;
  end;

begin
  Result := LoadOne(FamilyPath('mem'), Mem);
  LoadOne(FamilyPath('rtx'), Rtx);
  LoadOne(FamilyPath('lst'), Lst);
  LoadOne(FamilyPath('ptr'), Ptr);
end;

function TScriptEditor.TargetSlot: Integer;
begin
  if ScriptTargetSlot > 0 then
    Result := ScriptTargetSlot
  else
    Result := ActiveSlot;
end;

procedure TScriptEditor.UpdateCaption;
var
  who: string;
begin
  if FMember > 0 then
    who := Format('member #%d', [FMember])
  else
    who := 'new script (draft)';
  if FDirty then
    who := who + ', modified';
  if FRoot <> '' then
    Caption := 'Script Editor - ' + who + ' - not executed by this build'
  else
    Caption := 'Script Editor - no collection open';
end;

function TScriptEditor.LoadMemberById(AMember: Integer): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  n: Integer;
begin
  Result := False;
  FRoot := ResolveRoot;
  if FRoot = '' then
    Exit;
  if not ReadFamily(mem, rtx, lst, ptr) then
    Exit;
  n := Length(mem) div REG_MEMREC;
  if (AMember < 1) or (AMember > n) then
    Exit;
  if mem[(AMember - 1) * REG_MEMREC + RM_LINK_TYPE] = 0 then
    Exit;
  FLoading := True;
  try
    Memo1.Lines.Text := string(RawBytesToRaw(smregistryops.RegMemberText(mem, rtx, AMember)));
  finally
    FLoading := False;
  end;
  FMember := AMember;
  FDirty := False;
  UpdateCaption;
  Result := True;
end;

procedure TScriptEditor.LoadScript;
var
  mem, rtx, lst, ptr: TBytes;
  n, m, start: Integer;
  slot: Integer;
  found: Boolean;
  chain: TSMIntArray;
  i: Integer;
begin
  FRoot := ResolveRoot;
  FMember := 0;
  FDirty := False;
  if FRoot = '' then
  begin
    FLoading := True;
    try
      Memo1.Lines.Text := '';
    finally
      FLoading := False;
    end;
    UpdateCaption;
    Exit;
  end;
  if ScriptTargetMember > 0 then
  begin
    if LoadMemberById(ScriptTargetMember) then
      Exit;
  end;
  if not ReadFamily(mem, rtx, lst, ptr) then
  begin
    UpdateCaption;
    Exit;
  end;
  n := Length(mem) div REG_MEMREC;
  slot := TargetSlot;
  found := False;
  if slot > 0 then
  begin
    { 找「引用链里有当前槽位」的成员 —— 就是当前元素的脚本 }
    for m := 1 to n do
    begin
      if (m - 1) * REG_MEMREC + REG_MEMREC > Length(mem) then
        Break;
      if mem[(m - 1) * REG_MEMREC + RM_LINK_TYPE] = 0 then
        Continue;
      start := smregistryops.RegGetI32(mem, (m - 1) * REG_MEMREC + RM_LST_RELATED);
      chain := smtextreg.ChainSlots(lst, start);
      for i := 0 to High(chain) do
        if chain[i] = slot then
        begin
          found := True;
          Break;
        end;
      if found then
      begin
        FMember := m;
        Break;
      end;
    end;
  end;
  if FMember = 0 then
  begin
    { 否则第一个活成员 }
    for m := 1 to n do
      if (m - 1) * REG_MEMREC + REG_MEMREC <= Length(mem) then
        if mem[(m - 1) * REG_MEMREC + RM_LINK_TYPE] <> 0 then
        begin
          FMember := m;
          Break;
        end;
  end;
  if FMember > 0 then
  begin
    FLoading := True;
    try
      Memo1.Lines.Text :=
        string(RawBytesToRaw(smregistryops.RegMemberText(mem, rtx, FMember)));
    finally
      FLoading := False;
    end;
  end
  else
  begin
    FLoading := True;
    try
      Memo1.Lines.Text := '';
    finally
      FLoading := False;
    end;
  end;
  UpdateCaption;
end;

function TScriptEditor.SaveScript(out AErr: string): Boolean;
var
  mem, rtx, lst, ptr, textBytes: TBytes;
  changedFiles: string;
  m: Integer;
begin
  Result := False;
  AErr := '';
  FRoot := ResolveRoot;
  if FRoot = '' then
  begin
    AErr := 'No collection is open; the script cannot be saved.';
    Exit;
  end;
  if not ReadFamily(mem, rtx, lst, ptr) then
  begin
    AErr := 'cannot read registry\Script.*';
    Exit;
  end;
  textBytes := StrToRawBytes(Memo1.Lines.Text);

  if FMember > 0 then
  begin
    if not UpdateMemberText(mem, rtx, ptr, FMember, textBytes, AErr) then
      Exit;
  end
  else
  begin
    { 草稿 -> 新成员；有当前元素时把它挂上去 }
    if not smregistryops.RegAddTextMember(mem, rtx, lst, ptr, textBytes,
      SM_TEXT_LINK_INLINE, m, AErr) then
      Exit;
    if TargetSlot > 0 then
    begin
      if not LinkMemberToSlot(mem, lst, m, TargetSlot, AErr) then
      begin
        { 链接失败不算致命：成员已经建好，只是没挂到元素上 }
        AErr := '';
      end;
    end;
    FMember := m;
  end;

  if not smregistryops.RegWriteFamily(FRoot, 'Script', mem, rtx, lst, ptr,
    changedFiles, AErr) then
    Exit;
  FDirty := False;
  UpdateCaption;
  Result := True;
end;

function TScriptEditor.CloneScript(out AErr: string): Boolean;
var
  mem, rtx, lst, ptr, textBytes: TBytes;
  changedFiles: string;
  m: Integer;
begin
  Result := False;
  AErr := '';
  FRoot := ResolveRoot;
  if FRoot = '' then
  begin
    AErr := 'No collection is open; the clone cannot be saved.';
    Exit;
  end;
  if not ReadFamily(mem, rtx, lst, ptr) then
  begin
    AErr := 'cannot read registry\Script.*';
    Exit;
  end;
  textBytes := StrToRawBytes(Memo1.Lines.Text);
  if not smregistryops.RegAddTextMember(mem, rtx, lst, ptr, textBytes,
    SM_TEXT_LINK_INLINE, m, AErr) then
    Exit;
  if TargetSlot > 0 then
  begin
    if not LinkMemberToSlot(mem, lst, m, TargetSlot, AErr) then
      AErr := '';
  end;
  if not smregistryops.RegWriteFamily(FRoot, 'Script', mem, rtx, lst, ptr,
    changedFiles, AErr) then
    Exit;
  FMember := m;
  FDirty := False;
  UpdateCaption;
  Result := True;
end;

function TScriptEditor.ScriptText: string;
begin
  Result := Memo1.Lines.Text;
end;

procedure TScriptEditor.SetScriptText(const AText: string);
begin
  FLoading := True;
  try
    Memo1.Lines.Text := AText;
  finally
    FLoading := False;
  end;
  FDirty := True;
  UpdateCaption;
end;

function TScriptEditor.SaveNow: Boolean;
var
  e: string;
begin
  Result := SaveScript(e);
  if not Result then
    MessageDlg('Script Editor', 'Save failed:' + CR + LF + e, mtError, [mbOK], 0);
end;

function TScriptEditor.CloneNow: Boolean;
var
  e: string;
begin
  Result := CloneScript(e);
  if not Result then
    MessageDlg('Script Editor', 'Clone failed:' + CR + LF + e, mtError, [mbOK], 0);
end;

{ ------------------------------------------------------------------ 插入命令 }

function TScriptEditor.NextAutoArg(const ADefault: string): string;
var
  p: Integer;
begin
  Result := ADefault;
  if ScriptAutoText = '' then
    Exit;
  p := Pos('|', ScriptAutoText);
  if p = 0 then
  begin
    Result := ScriptAutoText;
    ScriptAutoText := '';
  end
  else
  begin
    Result := Copy(ScriptAutoText, 1, p - 1);
    ScriptAutoText := Copy(ScriptAutoText, p + 1, MaxInt);
  end;
end;

procedure TScriptEditor.InsertAtCaret(const AText: RawByteString);
var
  s, line: string;
  p, q: Integer;
  needsLeadingBreak, needsTrailingBreak: Boolean;
  insText: string;
begin
  s := Memo1.Lines.Text;
  p := Memo1.SelStart;
  if p > Length(s) then
    p := Length(s);
  line := string(AText);
  { 光标不在行首就先把命令断到下一行 }
  q := p;
  while (q > 0) and (s[q] <> CR) and (s[q] <> LF) do
    Dec(q);
  needsLeadingBreak := (q <> p) and (p > 0);
  needsTrailingBreak := True;
  { 选中了文本就替换选区 }
  if Memo1.SelLength > 0 then
  begin
    Memo1.SelText := line;
  end
  else
  begin
    if needsLeadingBreak then
      insText := CR + LF + line
    else
      insText := line;
    if needsTrailingBreak then
      insText := insText + CR + LF;
    Memo1.SelText := insText;
  end;
  FDirty := True;
  UpdateCaption;
  if Memo1.CanFocus then
    if Self.Visible and Memo1.CanFocus then
    Memo1.SetFocus;
end;

procedure TScriptEditor.InsertCommand(const ACommand, AArgHint,
  AArgDefault: string; ANeedArg: Boolean);
var
  arg: string;
  line: string;
begin
  arg := '';
  if ANeedArg then
  begin
    if ScriptAutoText <> '' then
      arg := NextAutoArg(AArgDefault)
    else
    begin
      arg := AArgDefault;
      if not InputQuery(ACommand, AArgHint, arg) then
        Exit;
    end;
    arg := Trim(arg);
    if arg = '' then
      Exit;
    line := ACommand + ' ' + arg;
  end
  else
    line := ACommand;
  InsertAtCaret(RawByteString(line));
end;

procedure TScriptEditor.CommandNoArg(Sender: TObject; const AHandler,
  ACommand: string);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, AHandler);
    Exit;
  end;
  InsertCommand(ACommand, '', '', False);
  WiredAction(Sender, AHandler);
end;

{ ------------------------------------------------------------------ 生命周期 }

procedure TScriptEditor.FormCreate(Sender: TObject);
begin
  { 真正改编辑器控件属性：等宽字体、10 号、不自动换行 }
  Memo1.Font.Name := 'Courier New';
  Memo1.Font.Size := 10;
  Memo1.Font.Style := [];
  Memo1.WordWrap := False;
  Memo1.ScrollBars := ssBoth;
  Memo1.Color := clWhite;
  FMember := 0;
  FDirty := False;
  FRoot := ResolveRoot;
  LoadScript;
  UpdateCaption;
  WiredAction(Sender, 'FormCreate');
end;

procedure TScriptEditor.FormShow(Sender: TObject);
begin
  { 菜单路径会先经过 smactions.PopulateForm，它会往第一个 TMemo 里填
    集合树。脚本编辑器里那是不对的，所以显示时（未修改过）重新从
    registry\Script.* 读一遍，把填充内容顶掉。 }
  if not FDirty then
    LoadScript
  else
    UpdateCaption;
  if Self.Visible and Memo1.CanFocus then
    Memo1.SetFocus;
  WiredAction(Sender, 'FormShow');
end;

procedure TScriptEditor.CancelKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelKeyDown');
    Exit;
  end;
  if AKey = VK_ESCAPE then
  begin
    if FDirty then
      if MessageDlg('Discard changes?',
        'The script has unsaved changes. Discard them?',
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      begin
        AKey := 0;
        WiredAction(Sender, 'CancelKeyDown');
        Exit;
      end;
    ModalResult := mrCancel;
    Close;
    AKey := 0;
  end;
  WiredAction(Sender, 'CancelKeyDown');
end;

procedure TScriptEditor.Memo1Change(Sender: TObject);
begin
  if FLoading then
    Exit;
  { PopulateForm 填 memo 时 SuppressActions > 0，那不是用户修改 }
  if SuppressActions > 0 then
    Exit;
  FDirty := True;
  UpdateCaption;
  WiredAction(Sender, 'Memo1Change');
end;

procedure TScriptEditor.Memo1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  e: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Memo1KeyDown');
    Exit;
  end;
  if (AKey = Ord('S')) and (ssCtrl in AShift) then
  begin
    if SaveScript(e) then
      UpdateInstructionsStatus
    else
      MessageDlg('Script Editor', 'Save failed:' + CR + LF + e, mtError, [mbOK], 0);
    AKey := 0;
  end
  else if (AKey = VK_RETURN) and (ssCtrl in AShift) then
  begin
    OKClick(Sender);
    AKey := 0;
  end
  else if AKey = VK_TAB then
  begin
    Memo1.SelText := '  ';
    AKey := 0;
  end
  else if AKey = VK_F1 then
  begin
    ShowEditorHelp;
    AKey := 0;
  end;
  WiredAction(Sender, 'Memo1KeyDown');
end;

procedure TScriptEditor.OKClick(Sender: TObject);
var
  e: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if FDirty or (FMember = 0) then
    if not SaveScript(e) then
    begin
      MessageDlg('Script Editor', 'Save failed:' + CR + LF + e, mtError, [mbOK], 0);
      WiredAction(Sender, 'OKClick');
      Exit;
    end;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TScriptEditor.SaveBtnClick(Sender: TObject);
var
  e: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SaveBtnClick');
    Exit;
  end;
  if SaveScript(e) then
    UpdateInstructionsStatus
  else
    MessageDlg('Script Editor', 'Save failed:' + CR + LF + e, mtError, [mbOK], 0);
  WiredAction(Sender, 'SaveBtnClick');
end;

procedure TScriptEditor.CloneClick(Sender: TObject);
var
  e: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloneClick');
    Exit;
  end;
  if CloneScript(e) then
    UpdateInstructionsStatus
  else
    MessageDlg('Script Editor', 'Clone failed:' + CR + LF + e, mtError, [mbOK], 0);
  WiredAction(Sender, 'CloneClick');
end;

{ ------------------------------------------------------------------ 状态 / 帮助 }

procedure TScriptEditor.UpdateInstructionsStatus;
begin
  UpdateCaption;
  Hint := Format('Saved to registry\Script.* as member #%d', [FMember]);
end;

procedure TScriptEditor.ShowEditorHelp;
begin
  MessageDlg('Script Editor',
    'Scripts are stored as members of the registry family registry\Script.* ' +
    '(.mem/.rtx/.lst/.ptr), the same 30-byte record layout as the Text family.' + CR + LF +
    CR + LF +
    'Save / OK  writes the current text into the registry (two-phase commit).' + CR + LF +
    'Clone     creates a NEW member and switches the editor to it.' + CR + LF +
    'Right-click inserts a script command template at the cursor; commands that ' +
    'need a value ask for it first.' + CR + LF +
    'Ctrl+S saves, Ctrl+Enter = OK, Tab inserts two spaces.' + CR + LF +
    CR + LF +
    'Limitations of this reconstruction:' + CR + LF +
    '  - scripts are edited and stored, but NOT executed (no script interpreter);' + CR + LF +
    '  - TMemo has no syntax highlighting, so only the font is set.',
    mtInformation, [mbOK], 0);
end;

{ ------------------------------------------------------------------ 命令菜单 }

procedure TScriptEditor.MIElementClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIElementClick'); Exit; end;
  InsertCommand('Element', 'Element slot to jump to (1-based):', '1', True);
  WiredAction(Sender, 'MIElementClick');
end;

procedure TScriptEditor.MIGotoClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIGotoClick'); Exit; end;
  InsertCommand('Goto', 'Label to jump to:', 'label1', True);
  WiredAction(Sender, 'MIGotoClick');
end;

procedure TScriptEditor.MILabelClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MILabelClick'); Exit; end;
  InsertCommand('Label', 'Label name:', 'label1', True);
  WiredAction(Sender, 'MILabelClick');
end;

procedure TScriptEditor.MIMessageClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIMessageClick'); Exit; end;
  InsertCommand('Message', 'Message text:', 'hello', True);
  WiredAction(Sender, 'MIMessageClick');
end;

procedure TScriptEditor.MIMailtoClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIMailtoClick'); Exit; end;
  InsertCommand('Mailto', 'E-mail address:', 'user@example.com', True);
  WiredAction(Sender, 'MIMailtoClick');
end;

procedure TScriptEditor.MIURLClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIURLClick'); Exit; end;
  InsertCommand('URL', 'Web address:', 'https://', True);
  WiredAction(Sender, 'MIURLClick');
end;

procedure TScriptEditor.MIDismissClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIDismissClick', 'Dismiss');
end;

procedure TScriptEditor.MILearnClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MILearnClick', 'Learn');
end;

procedure TScriptEditor.MIFrameClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIFrameClick'); Exit; end;
  InsertCommand('Frame', 'Animation frame number:', '1', True);
  WiredAction(Sender, 'MIFrameClick');
end;

procedure TScriptEditor.MIPlayClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIPlayClick'); Exit; end;
  InsertCommand('Play', 'Component number to play:', '1', True);
  WiredAction(Sender, 'MIPlayClick');
end;

procedure TScriptEditor.MIStartClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIStartClick'); Exit; end;
  InsertCommand('Start', 'Component number to start:', '1', True);
  WiredAction(Sender, 'MIStartClick');
end;

procedure TScriptEditor.MIStopClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIStopClick', 'Stop');
end;

procedure TScriptEditor.MIUPlayClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIUPlayClick'); Exit; end;
  InsertCommand('UPlay', 'Component number for the user recording:', '1', True);
  WiredAction(Sender, 'MIUPlayClick');
end;

procedure TScriptEditor.MIWaitClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIWaitClick'); Exit; end;
  InsertCommand('Wait', 'Milliseconds to wait:', '1000', True);
  WiredAction(Sender, 'MIWaitClick');
end;

procedure TScriptEditor.MIWaitFrameClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIWaitFrameClick'); Exit; end;
  InsertCommand('WaitFrame', 'Frame/sample to wait for:', '1', True);
  WiredAction(Sender, 'MIWaitFrameClick');
end;

procedure TScriptEditor.MIDisplayClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIDisplayClick'); Exit; end;
  InsertCommand('Display', 'Component and image file (e.g. "1 pic.jpg"):',
    '1', True);
  WiredAction(Sender, 'MIDisplayClick');
end;

procedure TScriptEditor.MIFontClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIFontClick'); Exit; end;
  InsertCommand('Font', 'Registry font member number:', '1', True);
  WiredAction(Sender, 'MIFontClick');
end;

procedure TScriptEditor.MIHideClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIHideClick'); Exit; end;
  InsertCommand('Hide', 'Component number to hide:', '1', True);
  WiredAction(Sender, 'MIHideClick');
end;

procedure TScriptEditor.MIMoveClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIMoveClick'); Exit; end;
  InsertCommand('Move', 'Component and geometry (comp left top width height):',
    '1 0 0 100 100', True);
  WiredAction(Sender, 'MIMoveClick');
end;

procedure TScriptEditor.MIShowClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIShowClick'); Exit; end;
  InsertCommand('Show', 'Component number to show:', '1', True);
  WiredAction(Sender, 'MIShowClick');
end;

procedure TScriptEditor.MITextOutClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MITextOutClick'); Exit; end;
  InsertCommand('TextOut', 'Component and text (comp text):', '1 text', True);
  WiredAction(Sender, 'MITextOutClick');
end;

procedure TScriptEditor.MIToggleClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIToggleClick'); Exit; end;
  InsertCommand('Toggle', 'Component number to toggle:', '1', True);
  WiredAction(Sender, 'MIToggleClick');
end;

procedure TScriptEditor.MITranslateClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MITranslateClick'); Exit; end;
  InsertCommand('Translate', 'Text component number:', '1', True);
  WiredAction(Sender, 'MITranslateClick');
end;

procedure TScriptEditor.MILevelClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MILevelClick'); Exit; end;
  InsertCommand('Level', 'Program level (beginner/basic/middle/professional):',
    'middle', True);
  WiredAction(Sender, 'MILevelClick');
end;

procedure TScriptEditor.MIModeClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIModeClick'); Exit; end;
  InsertCommand('Mode', 'Access mode (read-only/learn/full access):',
    'full access', True);
  WiredAction(Sender, 'MIModeClick');
end;

procedure TScriptEditor.MIStatusClick(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'MIStatusClick'); Exit; end;
  InsertCommand('Status', 'Show status bar? (0/1):', '1', True);
  WiredAction(Sender, 'MIStatusClick');
end;

procedure TScriptEditor.MITipsClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MITipsClick', 'Tips');
end;

procedure TScriptEditor.MIDragMatchMClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIDragMatchMClick', 'DragMatchM');
end;

procedure TScriptEditor.MIDragMatchSClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIDragMatchSClick', 'DragMatchS');
end;

procedure TScriptEditor.MIDragTextModeClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIDragTextModeClick', 'DragTextMode');
end;

procedure TScriptEditor.MIHitTestClick(Sender: TObject);
begin
  CommandNoArg(Sender, 'MIHitTestClick', 'HitTest');
end;

procedure TScriptEditor.WaitGrade1Click(Sender: TObject);
begin
  CommandNoArg(Sender, 'WaitGrade1Click', 'WaitGrade');
end;

procedure TScriptEditor.Comment1Click(Sender: TObject);
begin
  if SuppressActions > 0 then begin WiredAction(Sender, 'Comment1Click'); Exit; end;
  InsertCommand(';', 'Comment text:', 'comment', True);
  WiredAction(Sender, 'Comment1Click');
end;

function TScriptEditor.InsertCommandLine(const ACommand: string): Boolean;
begin
  InsertAtCaret(RawByteString(ACommand));
  Result := True;
end;

initialization
  if GetClass('TScriptEditor') = nil then
    RegisterClass(TScriptEditor);

end.

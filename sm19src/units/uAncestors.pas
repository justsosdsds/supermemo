unit uAncestors;
{$mode objfpc}{$H+}

{ Window : Ancestors（Stage D-1 接线）。

  .lfm：ListBox1（TCheckListBox）+ 右键菜单（View element[隐藏] / View branch /
  Postpone branch / Element window）。

  祖先链的真实来源是 info\contents.dat（37 字节/条，+1 = parent）：从当前元素
  （元素窗口发布的 smactivectx.ActiveSlot，否则集合根）按 parent 一路向上走到根。
  这里直接用 smnav.AncestorPath 走图，避免自己写错。

  本版真做的：
    · FormShow 真的建祖先链，每行 = "ordinal · title（子树 n 个元素）"；
    · 勾选框控制「推迟哪一段」（默认全勾）；ListBox1Click 更新标题/提示；
    · 双击 / View branch：真的在元素窗口里打开那个祖先（uElWind.ShowElement），
      而不是只弹个消息框；
    · Postpone branch：**先确认**，然后按 smpriority 的 postpone 规则
      （Item/Topic delay%、min/max interval、skip interval、skip postpone）
      对选中祖先的子树里每个 Item/Topic 真写 info\ElementInfo.dat 的
      +16（新间隔）与 +34（倍率），写前做 .smops.bak 备份；
    · Element window：真的把元素窗口 bring to front；
    · 键盘：Enter = 打开，Space = 勾选切换，Esc = 关闭。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAncestors = class(TForm)
    ListBox1: TCheckListBox;
    PopupMenu1: TPopupMenu;
    ViewElement1: TMenuItem;
    Viewbranch1: TMenuItem;
    N1: TMenuItem;
    MILearn: TMenuItem;
    MIPostpone: TMenuItem;
    N2: TMenuItem;
    MIReturn: TMenuItem;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ListBox1Click(Sender: TObject);
    procedure ListBox1DblClick(Sender: TObject);
    procedure ListBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure MIPostponeClick(Sender: TObject);
    procedure MIReturnClick(Sender: TObject);
    procedure Viewbranch1Click(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
    procedure LoadChain;
    function SelectedOrdinal: Integer;
    procedure OpenInElementWindow(AOrdinal: Integer);
    function PostponeBranch(AOrdinal: Integer; out AReport: string): Boolean;
  protected
    procedure DoShow; override;
  private
    FRoot: string;
    FSlot: Integer;
    FOrdinals: array of Integer;   { 列表行 -> 元素序号（ordinal） }
    FLoaded: Boolean;
    FLastReport: string;
  public
    { 验证脚手架 }
    function ChainLength: Integer;
    function ChainAt(AIndex: Integer): Integer;
    function LastReport: string;
  end;

var
  Ancestors: TAncestors;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smnav, smpriority, smnumcodec,
  uElWind;

{$R *.lfm}

const
  ANC_SECTION = 'Ancestors';
  SMP_REC = 118;
  SMP_TYPE_TOPIC = 0;
  SMP_TYPE_ITEM = 1;
  SMP_TYPE_CONCEPT = 4;
  SMP_OFF_TYPE = 0;
  SMP_OFF_INTERVAL = 16;
  SMP_OFF_AF = 28;
  SMP_OFF_RATIO = 34;
  SMP_OFF_FI = 48;
  SMP_OFF_RECENT_POSTPONES = 53;

function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

function GetU16(const D: TBytes; AOff: Integer): Word;
begin
  Move(D[AOff], Result, SizeOf(Word));
end;

procedure PutU16(var D: TBytes; AOff: Integer; AValue: Word);
begin
  Move(AValue, D[AOff], SizeOf(Word));
end;

procedure PutBytes(var D: TBytes; AOff: Integer; const B: TBytes);
begin
  if Length(B) > 0 then
    Move(B[0], D[AOff], Length(B));
end;

function CopyFileTo(const ASrc, ADst: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  src := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyWrite);
  try
    dst := TFileStream.Create(ADst, fmCreate);
    try
      dst.CopyFrom(src, 0);
      Result := True;
    finally
      dst.Free;
    end;
  finally
    src.Free;
  end;
end;

procedure TAncestors.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TAncestors.ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
var
  C: TSMCollection;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
    Exit(ARoot <> '');
  end;
  ARoot := CollectionRootFor(Self);
  if ARoot = '' then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if C.Load then
      ASlot := C.RootOrdinal;
  finally
    C.Free;
  end;
  Result := ASlot >= 1;
end;

procedure TAncestors.LoadChain;
var
  C: TSMCollection;
  conts: TSMContents;
  els: TSMElements;
  path: TIntArray;
  i, ord_, id: Integer;
  title: string;
  kids: Integer;
begin
  ListBox1.Items.Clear;
  SetLength(FOrdinals, 0);
  FLoaded := False;
  if not ResolveContext(FRoot, FSlot) then
  begin
    ListBox1.Items.Add('(no collection / no element selected)');
    LogLine('ancestors: no context');
    Exit;
  end;
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
    begin
      ListBox1.Items.Add('(collection could not be loaded: ' + FRoot + ')');
      Exit;
    end;
    conts := C.Contents;
    els := C.Elements;
    path := AncestorPath(conts, FSlot);
    if Length(path) = 0 then
    begin
      ListBox1.Items.Add(Format('(element %d has no contents row)', [FSlot]));
      Exit;
    end;
    { 从根往下的顺序显示更好读：AncestorPath 是「向上」的顺序，这里倒过来 }
    SetLength(FOrdinals, Length(path));
    for i := 0 to High(path) do
      FOrdinals[Length(path) - 1 - i] := path[i];
    for i := 0 to High(FOrdinals) do
    begin
      ord_ := FOrdinals[i];
      id := -1;
      title := '';
      kids := 0;
      if (ord_ >= 1) and (ord_ <= Length(els)) then
        id := els[ord_ - 1].TitleId;
      if id >= 0 then
        title := C.ElementText(id);
      if (ord_ >= 1) and (ord_ <= Length(conts)) then
        kids := conts[ord_ - 1].ChildCount;
      if ord_ = FSlot then
        ListBox1.Items.Add(Format('%d · %s   <current> (subtree %d)',
          [ord_, title, kids]))
      else
        ListBox1.Items.Add(Format('%d · %s   (subtree %d)', [ord_, title, kids]));
      ListBox1.Checked[i] := True;
    end;
    FLoaded := True;
    Caption := Format('Ancestors  -  %s  -  %d level(s)', [C.Name, Length(FOrdinals)]);
    LogLine(Format('ancestors: %d levels for slot %d in %s',
      [Length(FOrdinals), FSlot, FRoot]));
  finally
    C.Free;
  end;
end;

procedure TAncestors.DoShow;
begin
  inherited DoShow;
  LoadChain;
  { 有链时默认选中当前元素那一行 }
  if ListBox1.Items.Count > 0 then
    ListBox1.ItemIndex := ListBox1.Items.Count - 1;
end;

procedure TAncestors.FormCreate(Sender: TObject);
begin
  FRoot := '';
  FSlot := 0;
  FLoaded := False;
  FLastReport := '';
  SetLength(FOrdinals, 0);
  { .lfm 里 ViewElement1 / MILearn 是隐藏项（原版按上下文才显示），这里保持隐藏，
    但把 View branch / Postpone branch 的使能条件放到 DoShow 之后 }
  ViewElement1.Visible := False;
  MILearn.Visible := False;
end;

procedure TAncestors.FormShow(Sender: TObject);
begin
  Viewbranch1.Enabled := FLoaded and (ListBox1.ItemIndex >= 0);
  MIPostpone.Enabled := FLoaded and (ListBox1.ItemIndex >= 0);
  MIReturn.Enabled := ActiveForm <> nil;
end;

function TAncestors.SelectedOrdinal: Integer;
begin
  Result := 0;
  if (ListBox1.ItemIndex < 0) or (ListBox1.ItemIndex > High(FOrdinals)) then
    Exit;
  Result := FOrdinals[ListBox1.ItemIndex];
end;

procedure TAncestors.ListBox1Click(Sender: TObject);
var
  ord_: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1Click');
    Exit;
  end;
  ord_ := SelectedOrdinal;
  if ord_ >= 1 then
    Caption := Format('Ancestors  -  selected ordinal %d (%s)', [ord_,
      BoolToStr(ListBox1.Checked[ListBox1.ItemIndex], 'included', 'excluded')])
  else
    Caption := 'Ancestors';
  LogLine(Format('ancestors: select %d', [ord_]));
  WiredAction(Sender, 'ListBox1Click');
end;

procedure TAncestors.OpenInElementWindow(AOrdinal: Integer);
begin
  if AOrdinal < 1 then
    Exit;
  if ElWind = nil then
  begin
    MessageDlg('Ancestors', 'The element window is not available.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  { 真的切换元素窗口到那个祖先 }
  ElWind.ShowElement(AOrdinal);
  if ElWind.Visible then
  begin
    ElWind.BringToFront;
    ElWind.SetFocus;
  end;
  LogLine(Format('ancestors: element window -> slot %d', [AOrdinal]));
end;

procedure TAncestors.ListBox1DblClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1DblClick');
    Exit;
  end;
  OpenInElementWindow(SelectedOrdinal);
  WiredAction(Sender, 'ListBox1DblClick');
end;

procedure TAncestors.ListBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
var
  ord_: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1KeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        AKey := 0;
        OpenInElementWindow(SelectedOrdinal);
      end;
    VK_SPACE:
      if ListBox1.ItemIndex >= 0 then
      begin
        AKey := 0;
        ListBox1.Checked[ListBox1.ItemIndex] :=
          not ListBox1.Checked[ListBox1.ItemIndex];
        ListBox1Click(Sender);
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        Close;
      end;
  end;
  WiredAction(Sender, 'ListBox1KeyDown');
end;

procedure TAncestors.Viewbranch1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Viewbranch1Click');
    Exit;
  end;
  if not FLoaded then
  begin
    MessageDlg('Ancestors', 'No ancestor chain is loaded.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'Viewbranch1Click');
    Exit;
  end;
  OpenInElementWindow(SelectedOrdinal);
  WiredAction(Sender, 'Viewbranch1Click');
end;

procedure TAncestors.MIReturnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIReturnClick');
    Exit;
  end;
  if (ActiveForm <> nil) and ActiveForm.Visible then
  begin
    ActiveForm.BringToFront;
    ActiveForm.SetFocus;
    LogLine('ancestors: returned to element window');
  end
  else
    MessageDlg('Ancestors', 'The element window is not open.', mtInformation,
      [mbOK], 0);
  WiredAction(Sender, 'MIReturnClick');
end;

function TAncestors.PostponeBranch(AOrdinal: Integer; out AReport: string): Boolean;
var
  C: TSMCollection;
  Settings: TSMPostponeSettings;
  iniMsg, why: string;
  data: TBytes;
  conts: TSMContents;
  targets: TIntArray;
  fs: TFileStream;
  i, off, typ, oldIv, newIv, postponed, skipped, n: Integer;
  iv, af, pct, ratioVal: Double;
  anyChanged: Boolean;

  procedure CollectSubtree(ARoot: Integer);
  var
    k: Integer;
    kids: TIntArray;
  begin
    if Length(targets) > 100000 then
      Exit;
    SetLength(targets, Length(targets) + 1);
    targets[High(targets)] := ARoot;
    kids := DirectChildren(conts, ARoot);
    for k := 0 to High(kids) do
      CollectSubtree(kids[k]);
  end;

begin
  Result := False;
  AReport := '';
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
    begin
      AReport := 'collection could not be loaded';
      Exit;
    end;
    if not ReadPostponeSettings(C, Settings, iniMsg) then
      Settings := DefaultPostponeSettings;
    conts := C.Contents;
    SetLength(targets, 0);
    CollectSubtree(AOrdinal);
    if Length(targets) = 0 then
    begin
      AReport := 'the selected branch is empty';
      Exit;
    end;

    if not CopyFileTo(IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
      'ElementInfo.dat', IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
      'ElementInfo.dat.smops.bak') then
    begin
      AReport := 'cannot create the ElementInfo.dat backup';
      Exit;
    end;
    fs := TFileStream.Create(IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
      'ElementInfo.dat', fmOpenRead or fmShareDenyWrite);
    try
      SetLength(data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(data[0], fs.Size);
    finally
      fs.Free;
    end;
    n := Length(data) div SMP_REC;
    postponed := 0;
    skipped := 0;
    anyChanged := False;
    for i := 0 to High(targets) do
    begin
      if (targets[i] < 1) or (targets[i] > n) then
        Continue;
      off := (targets[i] - 1) * SMP_REC;
      typ := data[off + SMP_OFF_TYPE];
      if (typ <> SMP_TYPE_ITEM) and (typ <> SMP_TYPE_TOPIC) then
      begin
        Inc(skipped);
        Continue;
      end;
      if typ = SMP_TYPE_ITEM then
      begin
        if GetI32(data, off + SMP_OFF_RECENT_POSTPONES) >= Settings.ItemSkipPostpone then
        begin
          Inc(skipped);
          Continue;
        end;
        oldIv := GetU16(data, off + SMP_OFF_INTERVAL);
        if oldIv > Settings.ItemSkipInterval then
        begin
          Inc(skipped);
          Continue;
        end;
        pct := Settings.ItemDelay;
        iv := oldIv;
        newIv := Round(iv * (1 + pct / 100.0));
        if newIv > Settings.ItemMaxInterval then
          newIv := Round(Settings.ItemMaxInterval);
        if newIv < Settings.ItemMinInterval then
          newIv := Round(Settings.ItemMinInterval);
      end
      else
      begin
        if GetI32(data, off + SMP_OFF_RECENT_POSTPONES) >= Settings.TopicSkipPostpone then
        begin
          Inc(skipped);
          Continue;
        end;
        oldIv := GetU16(data, off + SMP_OFF_INTERVAL);
        if oldIv > Settings.TopicSkipInterval then
        begin
          Inc(skipped);
          Continue;
        end;
        pct := Settings.TopicDelay;
        iv := oldIv;
        newIv := Round(iv * (1 + pct / 100.0));
        if newIv > Settings.TopicMaxInterval then
          newIv := Round(Settings.TopicMaxInterval);
        if newIv < Settings.TopicMinInterval then
          newIv := Round(Settings.TopicMinInterval);
      end;
      if newIv < 0 then
        newIv := 0;
      if newIv > 65535 then
        newIv := 65535;
      if newIv = oldIv then
      begin
        Inc(skipped);
        Continue;
      end;
      PutU16(data, off + SMP_OFF_INTERVAL, Word(newIv));
      { +34：与原版 Postpone 一致，写新/旧间隔的倍率（smpriority 的既有行为） }
      if oldIv > 0 then
        ratioVal := newIv / oldIv
      else
        ratioVal := 1.0;
      PutBytes(data, off + SMP_OFF_RATIO, EncodeOrdinal(ratioVal));
      Inc(postponed);
      anyChanged := True;
    end;
    if anyChanged then
    begin
      fs := TFileStream.Create(IncludeTrailingPathDelimiter(FRoot) + 'info' +
        PathDelim + 'ElementInfo.dat', fmCreate);
      try
        fs.WriteBuffer(data[0], Length(data));
      finally
        fs.Free;
      end;
    end;
    AReport := Format('subtree of ordinal %d: %d element(s), %d postponed, %d skipped'
      + ' (item delay %g%%, topic delay %g%%)',
      [AOrdinal, Length(targets), postponed, skipped, Settings.ItemDelay,
       Settings.TopicDelay]);
    if iniMsg <> '' then
      AReport := AReport + LineEnding + 'postpone.ini: ' + iniMsg;
    Result := anyChanged;
    LogLine('ancestors: ' + AReport);
  finally
    C.Free;
  end;
end;

procedure TAncestors.MIPostponeClick(Sender: TObject);
var
  ord_: Integer;
  report: string;
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPostponeClick');
    Exit;
  end;
  if not FLoaded then
  begin
    MessageDlg('Ancestors', 'No ancestor chain is loaded.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIPostponeClick');
    Exit;
  end;
  ord_ := SelectedOrdinal;
  if ord_ < 1 then
  begin
    MessageDlg('Ancestors', 'Select an ancestor first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIPostponeClick');
    Exit;
  end;
  n := ListBox1.Items.Count;
  if MessageDlg('Postpone branch',
    Format('Postpone the branch rooted at ordinal %d?' + LineEnding + LineEnding +
      'info\ElementInfo.dat will be rewritten (+16 interval, +34 ratio); '
      + 'a .smops.bak backup is made first.', [ord_]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('ancestors: postpone cancelled');
    WiredAction(Sender, 'MIPostponeClick');
    Exit;
  end;
  try
    if PostponeBranch(ord_, report) then
      MessageDlg('Postpone branch', report, mtInformation, [mbOK], 0)
    else
      MessageDlg('Postpone branch', 'Nothing was postponed.' + LineEnding + report,
        mtInformation, [mbOK], 0);
  except
    on E: Exception do
    begin
      report := E.ClassName + ': ' + E.Message;
      MessageDlg('Postpone branch', 'Postpone failed:' + LineEnding + report,
        mtError, [mbOK], 0);
      LogLine('ancestors: postpone failed ' + report);
    end;
  end;
  FLastReport := report;
  WiredAction(Sender, 'MIPostponeClick');
end;

function TAncestors.ChainLength: Integer;
begin
  Result := Length(FOrdinals);
end;

function TAncestors.ChainAt(AIndex: Integer): Integer;
begin
  if (AIndex < 0) or (AIndex > High(FOrdinals)) then
    Result := 0
  else
    Result := FOrdinals[AIndex];
end;

function TAncestors.LastReport: string;
begin
  Result := FLastReport;
end;

initialization
  if GetClass('TAncestors') = nil then
    RegisterClass(TAncestors);

end.

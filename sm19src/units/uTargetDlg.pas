unit uTargetDlg;
{$mode objfpc}{$H+}

{ 「Choose / 目标元素选择」对话框 —— R16 接线。

  ── 它选什么 ─────────────────────────────────────────────────────
    这窗体在 .lfm 里只叫 Choose：左边一个窄列表、中间一个宽列表、右边
    RichEdit 预览、底部 OK/Cancel/Add/Delete + 搜索框。整个工程里没有
    别的单元引用 TTargetDlg（smactions 的 'target' 键 + sm19.lpr 的
    uses 之外），所以原版语义只能从控件形状推。本版按「选一个元素作为
    target」实现，与任务里给的线索一致：

      ListBox2  集合里的活元素（contents.dat 的树序，标题 / 类型 / 槽位）
      ListBox1  已保存的 target 列表（可 Add / Delete）
      RichEdit1 预览：标题 + 类型 + Reps/Interval/A-Factor + 正文开头
      搜索      SearchEdit 里回车 = 按标题筛 ListBox2；Ctrl+S 同；
                Inv: Search O = 在「已记忆元素」的正文里全文检索
      OK        返回选中的 target 槽位（ModalResult = mrOk）

  ── 本版格式（原版未解的部分，不要当成原版语义）──────────────────
    target 列表持久化到 <root>\info\targets.ini：
      [targets]
      Target1=<元素槽位>
      Target2=...
    原版把 target 存哪儿没有证据；这个文件是本版自己的，删掉只会丢
    target 列表，不影响集合数据。

  ── 真实现 ──────────────────────────────────────────────────────
    列表/预览/搜索/Add/Delete 全部操作真实数据：元素来自
    smcollection.Elements + contents.dat + registry\Text.rtx；
    保存列表真的写 info\targets.ini；OK 真的返回槽位。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, IniFiles, compat, smactions, smsettings, smcollection, smnav, smsched;

type
  TTargetDlg = class(TForm)
    Splitter1: TSplitter;
    Splitter2: TSplitter;
    ListBox1: TListBox;
    ListBox2: TListBox;
    Panel1: TPanel;
    OK: TBitBtn;
    Cancel: TBitBtn;
    Add: TBitBtn;
    DelBtn: TBitBtn;
    SearchEdit: TEdit;
    RichEdit1: TRichEdit;
    PopupMenu1: TPopupMenu;
    MISearch: TMenuItem;
    Close1: TMenuItem;
    InvSearchO1: TMenuItem;
    procedure ChooseAnotherClick(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure DeleteTargetClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormKeyPress(Sender: TObject; var AKey: Char);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure InvSearchO1Click(Sender: TObject);
    procedure ListBox1Click(Sender: TObject);
    procedure ListBox1DblClick(Sender: TObject);
    procedure ListBox2Click(Sender: TObject);
    procedure MISearchClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure SearchEditEnter(Sender: TObject);
    procedure SearchEditKeyPress(Sender: TObject; var AKey: Char);
  private
    FRoot: string;
    FCollection: TSMCollection;
    FElems: TSMElements;
    FFlat: TIntArray;          { ListBox2 第 i 项 -> 元素槽位 }
    FTargets: TIntArray;       { 已保存的 target 槽位 }
    FFilter: string;
    FBodyHits: TIntArray;      { 「Inv: Search O」的命中槽位 }
    FTargetSlot: Integer;
    procedure LoadCollection;
    procedure LoadTargets;
    procedure SaveTargets;
    procedure RefreshList2;
    procedure RefreshTargets;
    procedure ShowPreview(ASlot: Integer);
    procedure AddCurrentAsTarget;
    procedure DoSearch(const ATerm: string; AInBodies: Boolean);
    function SelectedSlot: Integer;
    function KindNameOf(AType: Byte): string;
    function CleanText(const S: string): string;
    function AsciiOnlyText(const S: string): string;
    function ElemRec(const AElem: TSMElement): TBytes;
    procedure UpdateCaption;
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    property TargetSlot: Integer read FTargetSlot;
    property CollectionRoot: string read FRoot;
    procedure SetCollectionRoot(const ARoot: string);
  end;

var
  TargetDlg: TTargetDlg;

implementation

{$R *.lfm}

const
  TARGET_INI = 'targets.ini';

function TTargetDlg.KindNameOf(AType: Byte): string;
begin
  case AType of
    0: Result := 'Topic';
    1: Result := 'Item';
    2: Result := 'Task';
    3: Result := 'Topic';
    4: Result := 'Concept';
  else
    Result := 'T' + IntToStr(AType);
  end;
end;

function TTargetDlg.CleanText(const S: string): string;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if (Result[i] < ' ') or (Result[i] = #$02) then
      Result[i] := ' ';
  Result := Trim(Result);
end;

function TTargetDlg.AsciiOnlyText(const S: string): string;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if Result[i] > #127 then
      Result[i] := '?';
end;

function TTargetDlg.ElemRec(const AElem: TSMElement): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(AElem.Raw[0], Result[0], SM_ELEMENT_SIZE);
end;

procedure TTargetDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TTargetDlg.SetCollectionRoot(const ARoot: string);
begin
  FRoot := ARoot;
end;

procedure TTargetDlg.LoadCollection;
var
  i: Integer;
begin
  FreeAndNil(FCollection);
  FElems := nil;
  SetLength(FFlat, 0);
  if FRoot = '' then
    FRoot := CollectionRootFor(Self);
  if (FRoot = '') or not FileExists(IncludeTrailingPathDelimiter(FRoot) +
    'info' + PathDelim + 'ElementInfo.dat') then
  begin
    LogLine('targetdlg: no collection at "' + FRoot + '"');
    Exit;
  end;
  FCollection := TSMCollection.Create(FRoot);
  if not FCollection.Load then
    FreeAndNil(FCollection);
  if FCollection = nil then
    Exit;
  FElems := FCollection.Elements;
  FFlat := FlattenTree(FCollection.Contents);
  LogLine(Format('targetdlg: collection=%s elements=%d tree=%d',
    [FRoot, Length(FElems), Length(FFlat)]));
  i := 0;
  LoadTargets;
  i := Length(FTargets);
  if i > 0 then
    LogLine(Format('targetdlg: %d saved target(s)', [i]));
end;

function TTargetDlg.SelectedSlot: Integer;
var
  n: Integer;
begin
  Result := 0;
  { 优先 ListBox1（已保存的 target），否则 ListBox2 的当前元素 }
  if (ListBox1 <> nil) and (ListBox1.ItemIndex >= 0) and
     (ListBox1.ItemIndex <= High(FTargets)) then
    Exit(FTargets[ListBox1.ItemIndex]);
  if (ListBox2 <> nil) and (ListBox2.ItemIndex >= 0) then
  begin
    n := ListBox2.ItemIndex;
    if (n <= High(FFlat)) or (n <= High(FBodyHits)) then
    begin
      if Length(FBodyHits) > 0 then
        Exit(FBodyHits[n]);
      Exit(FFlat[n]);
    end;
  end;
end;

procedure TTargetDlg.RefreshList2;
var
  i, slot: Integer;
  t, kind: string;
  needle: string;
  hit: Boolean;
begin
  if ListBox2 = nil then
    Exit;
  needle := UpperCase(Trim(FFilter));
  ListBox2.Items.BeginUpdate;
  try
    ListBox2.Items.Clear;
    if (FCollection = nil) or (FElems = nil) then
      Exit;
    if Length(FBodyHits) > 0 then
    begin
      for i := 0 to High(FBodyHits) do
      begin
        slot := FBodyHits[i];
        if (slot < 1) or (slot > Length(FElems)) then
          Continue;
        t := CleanText(FCollection.ElementText(FElems[slot - 1].TitleId));
        ListBox2.Items.Add(Format('%6d  %-7s %s',
          [slot, KindNameOf(FElems[slot - 1].ElementType), Copy(t, 1, 60)]));
      end;
      Exit;
    end;
    for i := 0 to High(FFlat) do
    begin
      slot := FFlat[i];
      if (slot < 1) or (slot > Length(FElems)) then
        Continue;
      if FElems[slot - 1].TitleId = -1 then
        Continue;
      t := CleanText(FCollection.ElementText(FElems[slot - 1].TitleId));
      hit := (needle = '') or (Pos(needle, UpperCase(t)) > 0);
      if not hit then
        Continue;
      kind := KindNameOf(FElems[slot - 1].ElementType);
      ListBox2.Items.Add(Format('%6d  %-7s %s', [slot, kind, Copy(t, 1, 60)]));
    end;
  finally
    ListBox2.Items.EndUpdate;
  end;
  LogLine(Format('targetdlg: list2 rows=%d filter="%s"',
    [ListBox2.Items.Count, FFilter]));
end;

procedure TTargetDlg.RefreshTargets;
var
  i, slot: Integer;
  t: string;
begin
  if ListBox1 = nil then
    Exit;
  ListBox1.Items.BeginUpdate;
  try
    ListBox1.Items.Clear;
    for i := 0 to High(FTargets) do
    begin
      slot := FTargets[i];
      t := '';
      if (FCollection <> nil) and (FElems <> nil) and
         (slot >= 1) and (slot <= Length(FElems)) then
        t := CleanText(FCollection.ElementText(FElems[slot - 1].TitleId));
      ListBox1.Items.Add(Format('%6d %s', [slot, Copy(t, 1, 24)]));
    end;
  finally
    ListBox1.Items.EndUpdate;
  end;
end;

procedure TTargetDlg.LoadTargets;
var
  ini: TIniFile;
  i: Integer;
  v: Integer;
begin
  SetLength(FTargets, 0);
  if FRoot = '' then
    Exit;
  if not FileExists(IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
    TARGET_INI) then
    Exit;
  ini := TIniFile.Create(IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
    TARGET_INI);
  try
    for i := 1 to 64 do
    begin
      v := ini.ReadInteger('targets', 'Target' + IntToStr(i), 0);
      if v > 0 then
      begin
        SetLength(FTargets, Length(FTargets) + 1);
        FTargets[High(FTargets)] := v;
      end;
    end;
  finally
    ini.Free;
  end;
end;

procedure TTargetDlg.SaveTargets;
var
  ini: TIniFile;
  i: Integer;
begin
  if FRoot = '' then
    Exit;
  ini := TIniFile.Create(IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
    TARGET_INI);
  try
    ini.EraseSection('targets');
    for i := 0 to High(FTargets) do
      ini.WriteInteger('targets', 'Target' + IntToStr(i + 1), FTargets[i]);
  finally
    ini.Free;
  end;
  LogLine(Format('targetdlg: targets.ini written, %d entr(ies)', [Length(FTargets)]));
end;

procedure TTargetDlg.ShowPreview(ASlot: Integer);
var
  e: TSMElement;
  info: TSMSchedInfo;
  body: string;
begin
  if RichEdit1 = nil then
    Exit;
  RichEdit1.Lines.BeginUpdate;
  try
    RichEdit1.Lines.Clear;
    if (FCollection = nil) or (FElems = nil) or (ASlot < 1) or
       (ASlot > Length(FElems)) then
    begin
      RichEdit1.Lines.Add('(no element selected)');
      Exit;
    end;
    e := FElems[ASlot - 1];
    RichEdit1.Lines.Add('slot ' + IntToStr(ASlot) + '   type ' +
      KindNameOf(e.ElementType));
    RichEdit1.Lines.Add('title: ' + CleanText(FCollection.ElementText(e.TitleId)));
    info := ReadSchedInfo(ElemRec(e));
    RichEdit1.Lines.Add(Format('reps=%d  interval=%.1f  AF=%.3f',
      [info.Reps, info.Interval, info.AF]));
    RichEdit1.Lines.Add('');
    body := FCollection.ElementBodyBySlot(ASlot);
    if Trim(body) = '' then
      RichEdit1.Lines.Add('(no HTML body)')
    else
      RichEdit1.Lines.Add(CleanText(Copy(body, 1, 2000)));
  finally
    RichEdit1.Lines.EndUpdate;
  end;
  LogLine(Format('targetdlg: preview slot=%d', [ASlot]));
end;

procedure TTargetDlg.AddCurrentAsTarget;
var
  slot, i: Integer;
begin
  slot := 0;
  if (ListBox2 <> nil) and (ListBox2.ItemIndex >= 0) then
  begin
    i := ListBox2.ItemIndex;
    if Length(FBodyHits) > 0 then
    begin
      if i <= High(FBodyHits) then
        slot := FBodyHits[i];
    end
    else if i <= High(FFlat) then
      slot := FFlat[i];
  end;
  if slot <= 0 then
  begin
    LogLine('targetdlg: add ignored (nothing selected in the element list)');
    Exit;
  end;
  for i := 0 to High(FTargets) do
    if FTargets[i] = slot then
    begin
      ListBox1.ItemIndex := i;
      LogLine(Format('targetdlg: slot %d is already a target', [slot]));
      Exit;
    end;
  SetLength(FTargets, Length(FTargets) + 1);
  FTargets[High(FTargets)] := slot;
  SaveTargets;
  RefreshTargets;
  ListBox1.ItemIndex := High(FTargets);
  LogLine(Format('targetdlg: slot %d added as target (%d total)',
    [slot, Length(FTargets)]));
end;

procedure TTargetDlg.DoSearch(const ATerm: string; AInBodies: Boolean);
var
  i, slot: Integer;
  t, needle: string;
begin
  needle := UpperCase(Trim(ATerm));
  FFilter := ATerm;
  SetLength(FBodyHits, 0);
  if AInBodies then
  begin
    if (FCollection <> nil) and (FElems <> nil) then
      for i := 0 to High(FFlat) do
      begin
        slot := FFlat[i];
        if (slot < 1) or (slot > Length(FElems)) or (FElems[slot - 1].TitleId = -1) then
          Continue;
        if ReadSchedInfo(ElemRec(FElems[slot - 1])).Reps <= 0 then
          Continue;                        { Inv: Search O = 只看已记忆元素 }
        t := FCollection.ElementBodyBySlot(slot);
        if (needle <> '') and (Pos(needle, UpperCase(t)) > 0) then
        begin
          SetLength(FBodyHits, Length(FBodyHits) + 1);
          FBodyHits[High(FBodyHits)] := slot;
        end;
      end;
    LogLine(Format('targetdlg: body search "%s" -> %d hit(s)',
      [AsciiOnlyText(ATerm), Length(FBodyHits)]));
  end
  else
    LogLine(Format('targetdlg: title search "%s"', [AsciiOnlyText(ATerm)]));
  RefreshList2;
  if ListBox2.Items.Count > 0 then
    ListBox2.ItemIndex := 0;
  if ListBox2.Items.Count = 1 then
    ShowPreview(SelectedSlot);
end;

procedure TTargetDlg.FormActivate(Sender: TObject);
begin
  if (ListBox2 <> nil) and (ListBox2.Items.Count > 0) and
     (ListBox2.ItemIndex < 0) then
    ListBox2.ItemIndex := 0;
end;

procedure TTargetDlg.FormCreate(Sender: TObject);
begin
  KeyPreview := True;
  FTargetSlot := 0;
  FFilter := '';
  LoadCollection;
  RefreshTargets;
  RefreshList2;
  if ListBox2.Items.Count > 0 then
    ListBox2.ItemIndex := 0;
  if ListBox1.Items.Count > 0 then
    ListBox1.ItemIndex := 0;
  UpdateCaption;
end;

procedure TTargetDlg.UpdateCaption;
begin
  if (FCollection <> nil) and (ListBox2 <> nil) then
    Caption := Format('Choose a target - %d of %d element(s)',
      [ListBox2.Items.Count, Length(FFlat)])
  else
    Caption := 'Choose a target - no collection';
end;

procedure TTargetDlg.FormDeactivate(Sender: TObject);
begin
end;

procedure TTargetDlg.FormKeyPress(Sender: TObject; var AKey: Char);
begin
  { Esc / Enter / Ctrl+S。真的响应并且吞掉键。 }
  case AKey of
    #27:
      begin
        AKey := #0;
        ModalResult := mrCancel;
        LogLine('targetdlg: Esc -> cancel');
      end;
    #13:
      begin
        AKey := #0;
        OKClick(OK);
      end;
    #19:                 { Ctrl+S }
      begin
        AKey := #0;
        if SearchEdit <> nil then
        begin
          SearchEdit.SetFocus;
          SearchEdit.SelectAll;
        end;
      end;
  end;
end;

procedure TTargetDlg.FormResize(Sender: TObject);
begin
end;

procedure TTargetDlg.FormShow(Sender: TObject);
begin
  if FCollection = nil then
    LoadCollection;
  RefreshList2;
  RefreshTargets;
  UpdateCaption;
end;

procedure TTargetDlg.ChooseAnotherClick(Sender: TObject);
begin
  { .lfm 把 Add 接到这里：把中间列表当前元素加进 target 列表。 }
  AddCurrentAsTarget;
  WiredAction(Sender, 'ChooseAnotherClick');
end;

procedure TTargetDlg.Close1Click(Sender: TObject);
begin
  ModalResult := mrCancel;
  LogLine('targetdlg: close -> cancel');
  WiredAction(Sender, 'Close1Click');
end;

procedure TTargetDlg.DeleteTargetClick(Sender: TObject);
var
  i, n: Integer;
begin
  n := ListBox1.ItemIndex;
  if (n < 0) or (n > High(FTargets)) then
  begin
    LogLine('targetdlg: delete ignored (no target selected)');
    WiredAction(Sender, 'DeleteTargetClick');
    Exit;
  end;
  { 删除先确认（和别处的 ConfirmOp 一样：没有交互环境就直说 No） }
  if MessageDlg('Delete target',
    Format('Remove element %d from the target list?', [FTargets[n]]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine(Format('targetdlg: delete of slot %d cancelled', [FTargets[n]]));
    WiredAction(Sender, 'DeleteTargetClick');
    Exit;
  end;
  for i := n to High(FTargets) - 1 do
    FTargets[i] := FTargets[i + 1];
  SetLength(FTargets, Length(FTargets) - 1);
  SaveTargets;
  RefreshTargets;
  LogLine(Format('targetdlg: target removed, %d left', [Length(FTargets)]));
  WiredAction(Sender, 'DeleteTargetClick');
end;

procedure TTargetDlg.InvSearchO1Click(Sender: TObject);
begin
  if SearchEdit <> nil then
    SearchEdit.SetFocus;
  DoSearch(SearchEdit.Text, True);
  WiredAction(Sender, 'InvSearchO1Click');
end;

procedure TTargetDlg.ListBox1Click(Sender: TObject);
begin
  ShowPreview(SelectedSlot);
  WiredAction(Sender, 'ListBox1Click');
end;

procedure TTargetDlg.ListBox1DblClick(Sender: TObject);
begin
  ShowPreview(SelectedSlot);
  if SelectedSlot > 0 then
  begin
    FTargetSlot := SelectedSlot;
    ModalResult := mrOk;
    LogLine(Format('targetdlg: double-click -> target %d chosen', [FTargetSlot]));
  end;
  WiredAction(Sender, 'ListBox1DblClick');
end;

procedure TTargetDlg.ListBox2Click(Sender: TObject);
begin
  ShowPreview(SelectedSlot);
  WiredAction(Sender, 'ListBox2Click');
end;

procedure TTargetDlg.MISearchClick(Sender: TObject);
begin
  DoSearch(SearchEdit.Text, False);
  WiredAction(Sender, 'MISearchClick');
end;

procedure TTargetDlg.OKClick(Sender: TObject);
begin
  FTargetSlot := SelectedSlot;
  if FTargetSlot > 0 then
  begin
    LogLine(Format('targetdlg: target %d chosen -> mrOk', [FTargetSlot]));
    ModalResult := mrOk;
  end
  else
  begin
    LogLine('targetdlg: OK with no element selected');
    MessageDlg('Choose a target', 'Select an element in the list first.',
      mtInformation, [mbOK], 0);
  end;
  WiredAction(Sender, 'OKClick');
end;

procedure TTargetDlg.SearchEditEnter(Sender: TObject);
begin
  if SearchEdit <> nil then
    SearchEdit.SelectAll;
end;

procedure TTargetDlg.SearchEditKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    DoSearch(SearchEdit.Text, False);
    WiredAction(Sender, 'SearchEditKeyPress');
  end
  else if AKey = #27 then
  begin
    AKey := #0;
    ModalResult := mrCancel;
  end;
end;

initialization
  if GetClass('TTargetDlg') = nil then
    RegisterClass(TTargetDlg);

end.

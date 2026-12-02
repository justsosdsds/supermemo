unit uConceptSelectBox;
{$mode objfpc}{$H+}

{ concept 选择框（TConceptSelectBox）—— R16 接线。

  ── 它显示什么 ───────────────────────────────────────────────────
    registry\Concept.* 与 Text 族同构（.mem 30B/条、.rtx、.lst 8B/节点、
    .ptr 排序）。本单元直接读这四件套：
      · 活成员判据用 RegIsLiveMember(..., True)（rtxOffset > 0）。
        **实测纠正**：Concept 族的活记录 linkType 同样是 0（不是 Text 族的 3），
        用 linkType 判活会一个成员都看不到（LINK10 就是这样）。
      · 名字用 RegMemberName（rtx 里 NUL 结尾那段）
      · 成员的 .lst 链 = 该 concept 关联的元素槽位（int32 值 + int32 next）

    .lfm 里没有列表控件：只有一个 PaintBox1 + 顶部 Edit1（过滤）+ 右侧
    工具条。所以本版把 PaintBox1 当自绘列表用（FormCreate 里挂 OnPaint），
    行 = concept 名字 + 成员号，当前选中行高亮。

  ── 各按钮的真实现 ──────────────────────────────────────────────
    Edit1Change        真的过滤成员（大小写无关子串）并重绘
    Edit1KeyDown       上/下移动选择，Enter 确定，Esc 取消
    Edit1KeyPress      Enter / Esc 同上（原 .lfm 同时接了 KeyDown 和 KeyPress）
    FormKeyDown        Esc = 取消，Enter = 确定，F5 = 重读注册表
    PaintBox1MouseDown 命中测试选行
    PaintBox1DblClick  选行 + ModalResult = mrOk（返回成员号）
    ViewBtn            打开该 concept 对应元素（元素窗口，ElWind）
    ReviewConceptGroupBtn
                       把该 concept 元素整棵分支写成 subsets\<名字>.sub
                       （int32 元素槽位数组，格式与 uBrowser 的子集一致）
    TransferBtn        把当前元素真的移到该 concept 元素下面
                       （smelementops.MoveElement，重写 contents + 父链计数）
    LinkConcept        真的写 Concept 注册表：往该成员的 .lst 链尾追加
                       当前元素槽位，同时 useCount(+0)+1、lstRelated(+18)
                       指向链头；RegWriteFamily 只写真的变了的文件
    HookBtn            打开该 concept 链上最后一个元素（hook 的末尾）
    CloseBtn           关闭并返回 mrCancel
    AnchorBtn          **保留 DispatchAction**：原版「把 concept 设为集合
                       默认 concept」存哪儿没有证据（info\ 下没有对应文件，
                       sm19.ini 里也没找到），不猜。

  ── 本版语义（原版未确认的部分）────────────────────────────────
    「concept 成员 -> 元素」的映射：按名字匹配 ElementType = 4 的元素的
    标题。原版可能用别的 id 关联；这里只用名字，找不到就明确说找不到。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smsettings, smcollection, smnav, smsched, smtextreg, smregistryops, smelementops, uElWind;

type
  TConceptEntry = record
    Member: Integer;      { registry\Concept.mem 的成员号（1 基） }
    Name: string;
  end;
  TConceptEntries = array of TConceptEntry;

  TConceptSelectBox = class(TForm)
    PaintBox1: TPaintBox;
    Edit1: TEdit;
    ToolBar1: TToolBar;
    ViewBtn: TToolButton;
    ReviewConceptGroupBtn: TToolButton;
    TransferBtn: TToolButton;
    LinkConcept: TToolButton;
    AnchorBtn: TToolButton;
    HookBtn: TToolButton;
    CloseBtn: TToolButton;
    procedure AnchorBtnClick(Sender: TObject);
    procedure CloseBtnClick(Sender: TObject);
    procedure Edit1Change(Sender: TObject);
    procedure Edit1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure Edit1KeyPress(Sender: TObject; var AKey: Char);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure HookBtnClick(Sender: TObject);
    procedure LinkConceptClick(Sender: TObject);
    procedure PaintBox1DblClick(Sender: TObject);
    procedure PaintBox1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ReviewConceptGroupBtnClick(Sender: TObject);
    procedure TransferBtnClick(Sender: TObject);
    procedure ViewBtnClick(Sender: TObject);
  private
    FRoot: string;
    FMem, FRtx, FLst, FPtr: TBytes;
    FAll: TConceptEntries;
    FView: TIntArray;        { FView[i] = FAll 的下标 }
    FSel: Integer;           { FView 里的下标；-1 = 没选 }
    FFilter: string;
    FSelMember: Integer;     { 选中的注册表成员号 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CleanText(const S: string): string;
    function AsciiOnlyText(const S: string): string;
    function LoadConcepts: Boolean;
    procedure RebuildView;
    procedure PaintList(Sender: TObject);
    procedure MoveSelection(ADelta: Integer);
    function RowAt(AY: Integer): Integer;
    function SelectedName: string;
    function ConceptElementSlot: Integer;
    function ChainOfSelected: TIntArray;
    function AppendChainLink(ASlot: Integer; out AMsg: string): Boolean;
    procedure ConfirmSelection;
    function OpenSlot(ASlot: Integer): Boolean;
    function CurrentElementSlot: Integer;
    function WriteSubset(const AName: string; const AIds: TIntArray;
      out APathRole: string): Boolean;
    procedure TellUser(const ATitle, AMsg: string);
  public
    property SelectedMember: Integer read FSelMember;
    property CollectionRoot: string read FRoot;
    procedure SetCollectionRoot(const ARoot: string);
    procedure RefreshConcepts;
  end;

var
  ConceptSelectBox: TConceptSelectBox;

  { 探针/自测：不弹模态框 }
  ConceptBoxQuiet: Boolean = False;

implementation

{$R *.lfm}

const
  CONCEPT_ROW_H = 18;

{ 链里是否已经有这个元素槽位（用于「已经链接过就别重复追加」）。 }
function ChainHas(const A: TIntArray; V: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(A) do
    if A[i] = V then
      Exit(True);
end;

{ concept 元素的全部子孙（先序），用 smnav.DirectChildren 在 contents 树上走。 }
function DescendantsOfContents(const AConts: TSMContents;
  ASlot: Integer): TIntArray;
var
  stack: TIntArray;
  n, cur, i: Integer;
  kids: TIntArray;
begin
  SetLength(Result, 0);
  SetLength(stack, 0);
  n := 0;
  kids := DirectChildren(AConts, ASlot);
  for i := High(kids) downto 0 do
  begin
    SetLength(stack, n + 1);
    stack[n] := kids[i];
    Inc(n);
  end;
  while n > 0 do
  begin
    cur := stack[n - 1];
    Dec(n);
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := cur;
    kids := DirectChildren(AConts, cur);
    for i := High(kids) downto 0 do
    begin
      SetLength(stack, n + 1);
      stack[n] := kids[i];
      Inc(n);
    end;
  end;
end;

function TConceptSelectBox.CleanText(const S: string): string;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if (Result[i] < ' ') or (Result[i] = #$02) then
      Result[i] := ' ';
  Result := Trim(Result);
end;

function TConceptSelectBox.AsciiOnlyText(const S: string): string;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if Result[i] > #127 then
      Result[i] := '?';
end;

procedure TConceptSelectBox.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 真实动作已经跑完；保留 .lfm 的 DispatchAction 调用点但静音。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TConceptSelectBox.TellUser(const ATitle, AMsg: string);
begin
  LogLine('conceptbox: [' + ATitle + '] ' +
    StringReplace(AMsg, LineEnding, ' | ', [rfReplaceAll]));
  if ConceptBoxQuiet then
    Exit;
  MessageDlg(ATitle, AMsg, mtInformation, [mbOK], 0);
end;

procedure TConceptSelectBox.SetCollectionRoot(const ARoot: string);
begin
  FRoot := ARoot;
end;

function TConceptSelectBox.LoadConcepts: Boolean;
var
  i, n: Integer;
begin
  Result := False;
  SetLength(FAll, 0);
  if FRoot = '' then
    FRoot := CollectionRootFor(Self);
  if FRoot = '' then
  begin
    LogLine('conceptbox: no collection root');
    Exit;
  end;
  FMem := nil; FRtx := nil; FLst := nil; FPtr := nil;
  if not RegReadFamily(FRoot, 'Concept', FMem, FRtx, FLst, FPtr) then
  begin
    LogLine('conceptbox: registry\Concept.mem not readable under ' + FRoot);
    Exit;
  end;
  n := RegMemberCount(FMem);
  for i := 1 to n do
    { 2026-12-02 实测：Concept 族的活记录 linkType(+4) **也是 0**
      （LINK10 的 registry\Concept.mem 第一条：use=1, linkType=0,
      rtxOff=1, rtxLen=18, lstRelated=1），所以判活要像 Link/Reference
      族一样看 rtxOffset(+10) > 0，不能用 linkType。 }
    if RegIsLiveMember(FMem, i, True) then
    begin
      SetLength(FAll, Length(FAll) + 1);
      FAll[High(FAll)].Member := i;
      FAll[High(FAll)].Name := CleanText(RegMemberName(FMem, FRtx, i));
    end;
  LogLine(Format('conceptbox: root=%s members=%d live=%d lstNodes=%d',
    [FRoot, n, Length(FAll), Length(FLst) div SM_REG_LSTREC]));
  Result := True;
end;

procedure TConceptSelectBox.RebuildView;
var
  i: Integer;
  needle: string;
begin
  needle := UpperCase(Trim(FFilter));
  SetLength(FView, 0);
  for i := 0 to High(FAll) do
    if (needle = '') or (Pos(needle, UpperCase(FAll[i].Name)) > 0) then
    begin
      SetLength(FView, Length(FView) + 1);
      FView[High(FView)] := i;
    end;
  if FSel > High(FView) then
    FSel := High(FView);
  if (FSel < 0) and (Length(FView) > 0) then
    FSel := 0;
  FSelMember := 0;
  if (FSel >= 0) and (FSel <= High(FView)) then
    FSelMember := FAll[FView[FSel]].Member;
  Caption := Format('Concepts %d/%d', [Length(FView), Length(FAll)]);
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
  LogLine(Format('conceptbox: filter="%s" view=%d selectedMember=%d',
    [AsciiOnlyText(FFilter), Length(FView), FSelMember]));
end;

procedure TConceptSelectBox.PaintList(Sender: TObject);
var
  i, y, h: Integer;
  e: TConceptEntry;
  bmp: TBitmap;
  c: TCanvas;
begin
  if PaintBox1 = nil then
    Exit;
  { 双缓冲，避免拖动滚动条时闪 }
  bmp := TBitmap.Create;
  try
    bmp.SetSize(PaintBox1.Width, PaintBox1.Height);
    c := bmp.Canvas;
    c.Brush.Color := clWhite;
    c.FillRect(0, 0, bmp.Width, bmp.Height);
    c.Font.Assign(PaintBox1.Font);
    h := bmp.Height;
    for i := 0 to High(FView) do
    begin
      y := i * CONCEPT_ROW_H;
      if y + CONCEPT_ROW_H > h then
        Break;
      e := FAll[FView[i]];
      if i = FSel then
      begin
        c.Brush.Color := clHighlight;
        c.FillRect(0, y, bmp.Width, y + CONCEPT_ROW_H);
        c.Font.Color := clHighlightText;
      end
      else
      begin
        c.Brush.Color := clWhite;
        c.Font.Color := clWindowText;
      end;
      c.TextOut(4, y + 1, Format('%3d  %s', [e.Member, e.Name]));
    end;
    if Length(FView) = 0 then
    begin
      c.Brush.Color := clWhite;
      c.Font.Color := clGrayText;
      c.TextOut(4, 2, '(no concept member)');
    end;
    PaintBox1.Canvas.Draw(0, 0, bmp);
  finally
    bmp.Free;
  end;
end;

function TConceptSelectBox.RowAt(AY: Integer): Integer;
begin
  Result := -1;
  if (AY < 0) or (AY >= PaintBox1.Height) then
    Exit;
  Result := AY div CONCEPT_ROW_H;
  if Result > High(FView) then
    Result := -1;
end;

procedure TConceptSelectBox.MoveSelection(ADelta: Integer);
begin
  if Length(FView) = 0 then
    Exit;
  FSel := FSel + ADelta;
  if FSel < 0 then
    FSel := 0;
  if FSel > High(FView) then
    FSel := High(FView);
  FSelMember := FAll[FView[FSel]].Member;
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
  LogLine(Format('conceptbox: selection -> member %d "%s"',
    [FSelMember, AsciiOnlyText(SelectedName)]));
end;

function TConceptSelectBox.SelectedName: string;
begin
  Result := '';
  if (FSel >= 0) and (FSel <= High(FView)) then
    Result := FAll[FView[FSel]].Name;
end;

function TConceptSelectBox.ConceptElementSlot: Integer;
var
  els: TSMElements;
  coll: TSMCollection;
  i: Integer;
  title: string;
begin
  Result := 0;
  if (FRoot = '') or (SelectedName = '') then
    Exit;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    for i := 0 to High(els) do
      if (els[i].ElementType = 4) and (els[i].TitleId <> -1) then
      begin
        title := CleanText(coll.ElementText(els[i].TitleId));
        if SameText(title, SelectedName) then
        begin
          Result := i + 1;
          Break;
        end;
      end;
  finally
    coll.Free;
  end;
  LogLine(Format('conceptbox: concept "%s" -> element slot %d',
    [AsciiOnlyText(SelectedName), Result]));
end;

function TConceptSelectBox.CurrentElementSlot: Integer;
begin
  Result := 0;
  if (ElWind <> nil) and (ElWind.CurrentSlot > 0) then
    Result := ElWind.CurrentSlot;
end;

function TConceptSelectBox.ChainOfSelected: TIntArray;
var
  base: Integer;
begin
  SetLength(Result, 0);
  if (FSelMember < 1) or (Length(FMem) < SM_REG_MEMREC) then
    Exit;
  base := (FSelMember - 1) * SM_REG_MEMREC;
  Result := ChainSlots(FLst, RegGetI32(FMem, base + 18));
end;

function TConceptSelectBox.AppendChainLink(ASlot: Integer; out AMsg: string): Boolean;
var
  base, node, nextNode, newNode, off: Integer;
  changedExt, err: string;
begin
  Result := False;
  AMsg := '';
  if (FSelMember < 1) or (FSelMember * SM_REG_MEMREC > Length(FMem)) then
  begin
    AMsg := 'no concept member selected';
    Exit;
  end;
  if ASlot < 1 then
  begin
    AMsg := 'no element to link';
    Exit;
  end;
  base := (FSelMember - 1) * SM_REG_MEMREC;
  { 已经链过就不重复追加（useCount == 链长，链里已有该槽位） }
  if ChainHas(ChainOfSelected, ASlot) then
  begin
    AMsg := Format('element %d is already linked to "%s"', [ASlot, SelectedName]);
    Exit;
  end;
  newNode := Length(FLst) div SM_REG_LSTREC + 1;
  SetLength(FLst, Length(FLst) + SM_REG_LSTREC);
  off := (newNode - 1) * SM_REG_LSTREC;
  RegPutI32(FLst, off, ASlot);       { +0 = 元素槽位 }
  RegPutI32(FLst, off + 4, 0);       { +4 = next，0 = 链尾 }
  node := RegGetI32(FMem, base + 18); { lstRelated，1 基节点号 }
  if node = 0 then
    RegPutI32(FMem, base + 18, newNode)
  else
  begin
    while True do
    begin
      if (node < 1) or (node > newNode - 1) then
      begin
        AMsg := 'broken lst chain at node ' + IntToStr(node);
        Exit;
      end;
      nextNode := RegGetI32(FLst, (node - 1) * SM_REG_LSTREC + 4);
      if nextNode = 0 then
        Break;
      node := nextNode;
    end;
    RegPutI32(FLst, (node - 1) * SM_REG_LSTREC + 4, newNode);
  end;
  RegPutI32(FMem, base, RegGetI32(FMem, base) + 1);   { useCount + 1 }
  if not RegWriteFamily(FRoot, 'Concept', FMem, FRtx, FLst, FPtr, changedExt, err) then
  begin
    AMsg := 'write Concept registry failed: ' + err;
    Exit;
  end;
  AMsg := Format('element %d appended to concept "%s" (chain node %d, wrote %s)',
    [ASlot, SelectedName, newNode, changedExt]);
  Result := True;
  { 重新读一遍，保证内存状态和磁盘一致 }
  LoadConcepts;
end;

function TConceptSelectBox.OpenSlot(ASlot: Integer): Boolean;
begin
  Result := False;
  if ASlot <= 0 then
    Exit;
  if ElWind = nil then
  begin
    TellUser('Concept', Format('Element %d is the concept root, but the element '
      + 'window is not open in this session.', [ASlot]));
    Exit;
  end;
  try
    if ElWind.CurrentSlot <= 0 then
      ElWind.LoadCollection(FRoot);
    ElWind.ShowElement(ASlot);
    ElWind.Show;
    ElWind.BringToFront;
    Result := True;
    LogLine(Format('conceptbox: element window -> slot %d', [ASlot]));
  except
    on E: Exception do
      LogLine('conceptbox: element window failed: ' + E.Message);
  end;
end;

function TConceptSelectBox.WriteSubset(const AName: string; const AIds: TIntArray;
  out APathRole: string): Boolean;
var
  dir, subName, path: string;
  fs: TFileStream;
  i: Integer;
begin
  Result := False;
  APathRole := '';
  dir := IncludeTrailingPathDelimiter(FRoot) + 'subsets';
  if not DirectoryExists(dir) then
    ForceDirectories(dir);
  subName := AName;
  for i := 1 to Length(name) do
    if not (subName[i] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', ' ']) then
      subName[i] := '_';
  subName := Trim(subName);
  if subName = '' then
    subName := 'concept';
  path := IncludeTrailingPathDelimiter(dir) + subName + '.sub';
  try
    fs := TFileStream.Create(path, fmCreate);
    try
      for i := 0 to High(AIds) do
        fs.WriteBuffer(AIds[i], SizeOf(Integer));
    finally
      fs.Free;
    end;
    Result := True;
    APathRole := path;
    LogLine(Format('conceptbox: subset written %s (%d ids)', [path, Length(AIds)]));
  except
    on E: Exception do
      LogLine('conceptbox: subset write failed: ' + E.Message);
  end;
end;

procedure TConceptSelectBox.ConfirmSelection;
begin
  if (FSel >= 0) and (FSel <= High(FView)) then
  begin
    FSelMember := FAll[FView[FSel]].Member;
    ModalResult := mrOk;
    LogLine(Format('conceptbox: confirmed member %d "%s" -> mrOk',
      [FSelMember, AsciiOnlyText(SelectedName)]));
  end
  else
  begin
    LogLine('conceptbox: Enter with no concept selected');
    ModalResult := mrCancel;
  end;
end;

procedure TConceptSelectBox.AnchorBtnClick(Sender: TObject);
begin
  { 原版 Hint: "Set the concept as the default concept in the collection"。
    存储位置没有证据（info\ 下没有 anchor/concept 相关文件，sm19.ini 里也没
    有），所以这里保留 DispatchAction，不臆造写盘位置。 }
  DispatchAction(Sender, 'AnchorBtnClick');
end;

procedure TConceptSelectBox.CloseBtnClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  LogLine('conceptbox: close -> mrCancel');
  WiredAction(Sender, 'CloseBtnClick');
end;

procedure TConceptSelectBox.Edit1Change(Sender: TObject);
begin
  FFilter := Edit1.Text;
  RebuildView;
  WiredAction(Sender, 'Edit1Change');
end;

procedure TConceptSelectBox.Edit1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  case AKey of
    VK_UP:
      begin
        MoveSelection(-1);
        AKey := 0;
      end;
    VK_DOWN:
      begin
        MoveSelection(1);
        AKey := 0;
      end;
    VK_RETURN:
      begin
        AKey := 0;
        ConfirmSelection;
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        ModalResult := mrCancel;
        LogLine('conceptbox: Esc -> mrCancel');
      end;
  else
    Exit;
  end;
  WiredAction(Sender, 'Edit1KeyDown');
end;

procedure TConceptSelectBox.Edit1KeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    ConfirmSelection;
    WiredAction(Sender, 'Edit1KeyPress');
  end
  else if AKey = #27 then
  begin
    AKey := #0;
    ModalResult := mrCancel;
    LogLine('conceptbox: Esc (keypress) -> mrCancel');
    WiredAction(Sender, 'Edit1KeyPress');
  end;
end;

procedure TConceptSelectBox.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  if ModalResult = 0 then
    ModalResult := mrCancel;
end;

procedure TConceptSelectBox.FormCreate(Sender: TObject);
begin
  KeyPreview := True;
  FSel := -1;
  FSelMember := 0;
  if PaintBox1 <> nil then
  begin
    PaintBox1.OnPaint := @PaintList;      { .lfm 里没接 OnPaint，运行期挂上 }
    PaintBox1.Color := clWhite;
  end;
  LoadConcepts;
  RebuildView;
end;

procedure TConceptSelectBox.FormKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  case AKey of
    VK_ESCAPE:
      begin
        AKey := 0;
        ModalResult := mrCancel;
        LogLine('conceptbox: Esc -> mrCancel');
      end;
    VK_RETURN:
      begin
        AKey := 0;
        ConfirmSelection;
      end;
    VK_UP:
      begin
        MoveSelection(-1);
        AKey := 0;
      end;
    VK_DOWN:
      begin
        MoveSelection(1);
        AKey := 0;
      end;
    VK_F5:
      begin
        AKey := 0;
        RefreshConcepts;
      end;
  else
    Exit;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TConceptSelectBox.FormShow(Sender: TObject);
begin
  if Length(FAll) = 0 then
    RefreshConcepts;
  RebuildView;
end;

procedure TConceptSelectBox.RefreshConcepts;
begin
  LoadConcepts;
  RebuildView;
  LogLine(Format('conceptbox: refreshed, %d concept(s)', [Length(FAll)]));
end;

procedure TConceptSelectBox.HookBtnClick(Sender: TObject);
var
  chain: TIntArray;
  last: Integer;
begin
  chain := ChainOfSelected;
  if Length(chain) = 0 then
  begin
    TellUser('Hook', Format('Concept "%s" has no hook (empty .lst chain).',
      [SelectedName]));
    WiredAction(Sender, 'HookBtnClick');
    Exit;
  end;
  last := chain[High(chain)];
  LogLine(Format('conceptbox: hook of "%s" has %d element(s), last=%d',
    [AsciiOnlyText(SelectedName), Length(chain), last]));
  OpenSlot(last);
  WiredAction(Sender, 'HookBtnClick');
end;

procedure TConceptSelectBox.LinkConceptClick(Sender: TObject);
var
  slot: Integer;
  msg: string;
begin
  slot := CurrentElementSlot;
  if slot <= 0 then
  begin
    TellUser('Link concept', 'No current element in the element window.');
    WiredAction(Sender, 'LinkConceptClick');
    Exit;
  end;
  if FSelMember <= 0 then
  begin
    TellUser('Link concept', 'Select a concept first.');
    WiredAction(Sender, 'LinkConceptClick');
    Exit;
  end;
  if AppendChainLink(slot, msg) then
    TellUser('Link concept', msg)
  else
    TellUser('Link concept', 'Not linked: ' + msg);
  WiredAction(Sender, 'LinkConceptClick');
end;

procedure TConceptSelectBox.PaintBox1DblClick(Sender: TObject);
begin
  { 双击 = 选中并确定（返回成员号）。 }
  if FSel >= 0 then
    ConfirmSelection
  else
    LogLine('conceptbox: double-click with no row under the cursor');
  WiredAction(Sender, 'PaintBox1DblClick');
end;

procedure TConceptSelectBox.PaintBox1MouseDown(Sender: TObject;
  AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
var
  r: Integer;
begin
  r := RowAt(AY);
  if (AButton = mbLeft) and (r >= 0) then
  begin
    FSel := r;
    FSelMember := FAll[FView[FSel]].Member;
    PaintBox1.Invalidate;
    LogLine(Format('conceptbox: click row=%d member=%d "%s"',
      [r, FSelMember, AsciiOnlyText(SelectedName)]));
  end;
end;

procedure TConceptSelectBox.ReviewConceptGroupBtnClick(Sender: TObject);
var
  slot, i, n: Integer;
  ids: TIntArray;
  coll: TSMCollection;
  conts: TSMContents;
  kids: TIntArray;
  msg, path: string;
begin
  { Hint: "Learn the elements in the concept group"。
    本版做成：concept 元素 + 它的全部子孙 -> subsets\<concept>.sub。
    这个子集文件与 uBrowser 的 fmSubset / Learn 的候选集合是同一个格式
    （int32 元素槽位），所以真的能用。 }
  slot := ConceptElementSlot;
  if slot <= 0 then
  begin
    TellUser('Review concept group',
      Format('No element of type Concept is titled "%s".', [SelectedName]));
    WiredAction(Sender, 'ReviewConceptGroupBtnClick');
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      TellUser('Review concept group', 'Cannot load ' + FRoot);
      WiredAction(Sender, 'ReviewConceptGroupBtnClick');
      Exit;
    end;
    conts := coll.Contents;
    SetLength(ids, 1);
    ids[0] := slot;
    n := 1;
    kids := DescendantsOfContents(conts, slot);
    for i := 0 to High(kids) do
    begin
      SetLength(ids, n + 1);
      ids[n] := kids[i];
      Inc(n);
    end;
  finally
    coll.Free;
  end;
  if WriteSubset('concept-' + SelectedName, ids, path) then
  begin
    msg := Format('Concept group "%s": %d element(s) written to' + LineEnding +
      '%s' + LineEnding + 'Open it in the browser with Child > Subset.',
      [SelectedName, Length(ids), path]);
    TellUser('Review concept group', msg);
  end
  else
    TellUser('Review concept group', 'Subset write failed (see log).');
  WiredAction(Sender, 'ReviewConceptGroupBtnClick');
end;

procedure TConceptSelectBox.TransferBtnClick(Sender: TObject);
var
  slot, target: Integer;
  coll: TSMCollection;
  msg: string;
begin
  { Hint: "Move current element to the selected concept group"。
    真的改 contents.dat：把当前元素挂到 concept 元素下面（MoveElement 会
    校验「不能移进自己的子树」，并写撤销日志）。 }
  slot := CurrentElementSlot;
  if slot <= 0 then
  begin
    TellUser('Transfer', 'No current element in the element window.');
    WiredAction(Sender, 'TransferBtnClick');
    Exit;
  end;
  target := ConceptElementSlot;
  if target <= 0 then
  begin
    TellUser('Transfer', Format('No Concept element titled "%s".', [SelectedName]));
    WiredAction(Sender, 'TransferBtnClick');
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      TellUser('Transfer', 'Cannot load ' + FRoot);
      WiredAction(Sender, 'TransferBtnClick');
      Exit;
    end;
    if MoveElement(coll, slot, target, 0, msg) then
    begin
      LogLine(Format('conceptbox: element %d moved under concept element %d',
        [slot, target]));
      TellUser('Transfer', Format('Element %d moved under "%s" (element %d).',
        [slot, SelectedName, target]));
    end
    else
      TellUser('Transfer', 'Move failed: ' + msg);
  finally
    coll.Free;
  end;
  WiredAction(Sender, 'TransferBtnClick');
end;

procedure TConceptSelectBox.ViewBtnClick(Sender: TObject);
var
  slot: Integer;
begin
  slot := ConceptElementSlot;
  if slot <= 0 then
    TellUser('View concept', Format('No Concept element titled "%s".',
      [SelectedName]))
  else
    OpenSlot(slot);
  WiredAction(Sender, 'ViewBtnClick');
end;

initialization
  if GetClass('TConceptSelectBox') = nil then
    RegisterClass(TConceptSelectBox);

end.

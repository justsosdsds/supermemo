unit uConceptMapForm;
{$mode objfpc}{$H+}

{ 概念图窗口（原版 TConceptMapForm，"Concept map"）。

  .lfm：一个铺满的 TImage（TheMap）、一个工具栏（ViewBtn）和一个 Close 菜单项。

  本复刻接上的真实行为（数据全部来自真实集合文件）：
    * 根 = 当前元素（DlgElementId）；父子关系来自 info\contents.dat
      （37 字节/条：+1 parent、+5 first、+9 last、+13 prev、+17 next），
      节点标题来自 registry\Text.*（ElementTitleTextById）；
    * FormShow / FormResize：做一次 BFS 分层布局，真的用 TCanvas 画到
      TheMap.Picture.Bitmap 上：先画父->子的连线，再画节点和标题，
      当前选中节点高亮；
    * TheMapMouseDown：命中测试，点中节点就选中它（Caption 里显示元素号
      与标题）；
    * ViewBtn：以选中节点为根重新布局（原版 Hint：View the center element
      of the map）—— 真的换根重画；
    * Close1：关闭窗口。

  说明：概念图里 conceptId(+65) / ConceptNo(+69) 的语义还没完全定死
  （见 UNKNOWN_FIELDS_REPORT.md），所以这张图按 contents.dat 的父子关系画，
  不按概念编号聚类；这两种关系在 EXTEST 里恰好一致。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TConceptNode = record
    Slot: Integer;
    Parent: Integer;      { 父节点在 FNodes 里的下标，-1 = 根 }
    Depth: Integer;
    X, Y: Integer;
  end;
  TConceptNodes = array of TConceptNode;
  TChildLists = array of TIntArray;

  TConceptMapForm = class(TForm)
    TheMap: TImage;
    ToolBar1: TToolBar;
    ViewBtn: TToolButton;
    ToolButton1: TToolButton;
    CaptionsBtn: TToolButton;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure Close1Click(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure TheMapMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ViewBtnClick(Sender: TObject);
  private
    FRoot: string;
    FRootSlot: Integer;
    FNodes: TConceptNodes;
    FSelected: Integer;
    FLoaded: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function ChildrenLinks: TChildLists;
    function BuildMap(ARootSlot: Integer): Boolean;
    procedure DrawMap;
    function HitTest(X, Y: Integer): Integer;
  end;

var
  ConceptMapForm: TConceptMapForm;

implementation

uses
  smsettings, uElParamDlg;

{$R *.lfm}

const
  CM_MAX_NODES = 160;
  CM_NODE_R = 7;

procedure TConceptMapForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ 每个槽位的直接子元素列表（来自 contents.dat 的 parent 字段） }
function TConceptMapForm.ChildrenLinks: TChildLists;
var
  conts: TSMContents;
  coll: TSMCollection;
  i, par, n: Integer;
begin
  SetLength(Result, 0);
  coll := TSMCollection.Create(FRoot);
  try
    conts := coll.Contents;
    n := Length(coll.Elements);
  finally
    coll.Free;
  end;
  if n < 1 then
    Exit;
  SetLength(Result, n + 1);
  for i := 0 to High(conts) do
    if (conts[i].Ordinal >= 1) and (conts[i].Ordinal <= n) then
    begin
      par := conts[i].Parent;
      if (par < 1) or (par > n) then
        Continue;
      SetLength(Result[par], Length(Result[par]) + 1);
      Result[par][High(Result[par])] := conts[i].Ordinal;
    end;
end;

function TConceptMapForm.BuildMap(ARootSlot: Integer): Boolean;
var
  links: TChildLists;
  queue: array of Integer;
  depthOf: array of Integer;
  parentOf: array of Integer;
  qHead, qTail, n, i, k, cur, child, cnt, perLevel: Integer;
  nodes: array of Integer;
  levelStart, levelCount, j: Integer;
  cx, cy, radius: Integer;
  angle: Double;
begin
  Result := False;
  SetLength(FNodes, 0);
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  links := ChildrenLinks;
  n := Length(links) - 1;
  if (ARootSlot < 1) or (ARootSlot > n) or (n = 0) then
  begin
    FNote := 'no element tree to draw';
    Exit;
  end;
  SetLength(depthOf, n + 1);
  SetLength(parentOf, n + 1);
  for i := 0 to n do
  begin
    depthOf[i] := -1;
    parentOf[i] := -1;
  end;
  SetLength(queue, CM_MAX_NODES + 1);
  qHead := 0;
  qTail := 0;
  queue[qTail] := ARootSlot;
  Inc(qTail);
  depthOf[ARootSlot] := 0;
  cnt := 0;
  while (qHead < qTail) and (cnt < CM_MAX_NODES) do
  begin
    cur := queue[qHead];
    Inc(qHead);
    Inc(cnt);
    if cur > n then
      Continue;
    for k := 0 to High(links[cur]) do
    begin
      child := links[cur][k];
      if (child < 1) or (child > n) or (depthOf[child] >= 0) then
        Continue;
      depthOf[child] := depthOf[cur] + 1;
      parentOf[child] := cur;
      queue[qTail] := child;
      Inc(qTail);
      if qTail > CM_MAX_NODES then
        Break;
    end;
  end;
  { 按 BFS 顺序建节点表（下标 = 节点号），位置按层分配到圆环上 }
  SetLength(FNodes, qTail);
  for i := 0 to qTail - 1 do
  begin
    FNodes[i].Slot := queue[i];
    FNodes[i].Depth := depthOf[queue[i]];
    FNodes[i].Parent := -1;
    FNodes[i].X := 0;
    FNodes[i].Y := 0;
  end;
  { parentOf 里存的是槽位号，换算成节点下标 }
  for i := 0 to High(FNodes) do
    if parentOf[FNodes[i].Slot] > 0 then
      for j := 0 to High(FNodes) do
        if FNodes[j].Slot = parentOf[FNodes[i].Slot] then
        begin
          FNodes[i].Parent := j;
          Break;
        end;
  cx := Max(200, TheMap.Width div 2);
  cy := Max(150, TheMap.Height div 2);
  { 每层一个圆环；根放中心 }
  i := 0;
  while i < Length(FNodes) do
  begin
    levelStart := i;
    while (i < Length(FNodes)) and (FNodes[i].Depth = FNodes[levelStart].Depth) do
      Inc(i);
    levelCount := i - levelStart;
    radius := 0;
    if FNodes[levelStart].Depth > 0 then
      radius := 80 + 70 * (FNodes[levelStart].Depth - 1);
    if radius > Min(cx, cy) - 40 then
      radius := Max(80, Min(cx, cy) - 40);
    for j := 0 to levelCount - 1 do
    begin
      if radius = 0 then
      begin
        FNodes[levelStart + j].X := cx;
        FNodes[levelStart + j].Y := cy;
      end
      else
      begin
        angle := 2 * Pi * j / levelCount - Pi / 2;
        FNodes[levelStart + j].X := cx + Round(radius * Cos(angle));
        FNodes[levelStart + j].Y := cy + Round(radius * Sin(angle));
      end;
    end;
  end;
  FNote := Format('concept map: root %d, %d node(s) from info\contents.dat',
    [ARootSlot, Length(FNodes)]);
  Result := True;
end;

procedure TConceptMapForm.DrawMap;
var
  i: Integer;
  bmp: TBitmap;
  title: string;
begin
  if TheMap = nil then
    Exit;
  bmp := TBitmap.Create;
  try
    bmp.SetSize(Max(320, TheMap.ClientWidth), Max(240, TheMap.ClientHeight));
    bmp.Canvas.Brush.Color := clWhite;
    bmp.Canvas.FillRect(0, 0, bmp.Width, bmp.Height);
    bmp.Canvas.Font.Name := 'Tahoma';
    bmp.Canvas.Font.Size := 8;
    { 连线 }
    bmp.Canvas.Pen.Color := clSilver;
    for i := 0 to High(FNodes) do
      if FNodes[i].Parent >= 0 then
      begin
        bmp.Canvas.MoveTo(FNodes[FNodes[i].Parent].X, FNodes[FNodes[i].Parent].Y);
        bmp.Canvas.LineTo(FNodes[i].X, FNodes[i].Y);
      end;
    { 节点 + 标题 }
    for i := 0 to High(FNodes) do
    begin
      if i = FSelected then
      begin
        bmp.Canvas.Brush.Color := clYellow;
        bmp.Canvas.Pen.Color := clRed;
        bmp.Canvas.Pen.Width := 2;
      end
      else
      begin
        bmp.Canvas.Brush.Color := clWhite;
        bmp.Canvas.Pen.Color := clNavy;
        bmp.Canvas.Pen.Width := 1;
      end;
      bmp.Canvas.Ellipse(FNodes[i].X - CM_NODE_R, FNodes[i].Y - CM_NODE_R,
        FNodes[i].X + CM_NODE_R, FNodes[i].Y + CM_NODE_R);
      title := ElementTitleTextById(FRoot, FNodes[i].Slot);
      if title = '' then
        title := '#' + IntToStr(FNodes[i].Slot);
      if Length(title) > 18 then
        title := Copy(title, 1, 17) + '...';
      bmp.Canvas.Font.Color := clBlack;
      bmp.Canvas.TextOut(FNodes[i].X + CM_NODE_R + 2, FNodes[i].Y - 6, title);
    end;
    bmp.Canvas.Pen.Width := 1;
    bmp.Canvas.Font.Color := clGray;
    bmp.Canvas.TextOut(6, 4, Format('Concept map - root %d (%d nodes)', [FRootSlot, Length(FNodes)]));
    bmp.Canvas.TextOut(6, bmp.Height - 16, FNote);
    TheMap.Picture.Assign(bmp);
    TheMap.Visible := True;
  finally
    bmp.Free;
  end;
  if FSelected >= 0 then
    TheMap.Hint := Format('selected: element %d', [FNodes[FSelected].Slot]);
end;

function TConceptMapForm.HitTest(X, Y: Integer): Integer;
var
  i, best, d2, bestD2: Integer;
begin
  Result := -1;
  best := -1;
  bestD2 := MaxInt;
  for i := 0 to High(FNodes) do
  begin
    d2 := Sqr(FNodes[i].X - X) + Sqr(FNodes[i].Y - Y);
    if (d2 <= Sqr(CM_NODE_R + 6)) and (d2 < bestD2) then
    begin
      bestD2 := d2;
      best := i;
    end;
  end;
  Result := best;
end;

procedure TConceptMapForm.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FSelected := -1;
  FRoot := '';
  FNote := '';
end;

procedure TConceptMapForm.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  FRoot := DlgRoot;
  FRootSlot := DlgElementId;
  FSelected := -1;
  if BuildMap(FRootSlot) then
  begin
    FLoaded := True;
    DrawMap;
    Caption := Format('Concept map - element %d', [FRootSlot]);
  end
  else
  begin
    FLoaded := False;
    DrawMap;
    Caption := 'Concept map';
  end;
end;

procedure TConceptMapForm.FormActivate(Sender: TObject);
begin
  if FLoaded then
    DrawMap;
end;

procedure TConceptMapForm.TheMapMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  hit: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if not FLoaded then
    Exit;
  hit := HitTest(X, AY);
  FSelected := hit;
  if hit >= 0 then
  begin
    Caption := Format('Concept map - selected element %d (%s)',
      [FNodes[hit].Slot, ElementTitleTextById(FRoot, FNodes[hit].Slot)]);
    FNote := Format('selected node %d (element %d)', [hit, FNodes[hit].Slot]);
  end
  else
    FNote := 'no node under the cursor';
  DrawMap;
  WiredAction(Sender, 'TheMapMouseDown');
end;

procedure TConceptMapForm.ViewBtnClick(Sender: TObject);
var
  newRoot: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if (not FLoaded) or (FSelected < 0) then
  begin
    if not SMDlgSilent then
      MessageDlg('Concept map',
        'Click a node first, then ViewBtn re-centres the map on it.',
        mtInformation, [mbOK], 0);
    WiredAction(Sender, 'ViewBtnClick');
    Exit;
  end;
  newRoot := FNodes[FSelected].Slot;
  if BuildMap(newRoot) then
  begin
    FRootSlot := newRoot;
    FSelected := 0;    { 新根 = 节点 0 }
    DrawMap;
    Caption := Format('Concept map - element %d', [FRootSlot]);
  end;
  WiredAction(Sender, 'ViewBtnClick');
end;

procedure TConceptMapForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Close;
  WiredAction(Sender, 'Close1Click');
end;

initialization
  if GetClass('TConceptMapForm') = nil then
    RegisterClass(TConceptMapForm);

end.

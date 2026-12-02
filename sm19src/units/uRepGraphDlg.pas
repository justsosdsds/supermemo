unit uRepGraphDlg;
{$mode objfpc}{$H+}

{ D-3：RepGraphDlg（"Repetitions graph"）—— 用真实数据画。

  原版把元素的复习次数/间隔画成一张图。本版不做假图：

    · FormCreate 读 <集合>\info\ElementInfo.dat 的**元素记录本身**：
        +0 类型（0=Topic 1=Item 4=Concept）、+12 reps（u16）、+16 interval（u16 天）
      （字段偏移见 smcollection.pas 的 TSMElement 注释与 smelwindlearn.pas 的
       "Interval (+16)" 记录），外加 RepetitionHistory.dat 的真实历史条数；
    · PaintBox1Paint 画散点图：x = interval 天数（log2 刻度），y = reps，
      Item 蓝 / Topic 绿，并在顶部写统计（元素数、历史条数、最大 interval）；
    · CloseBtn = mrCancel 关窗。

  这只是「读真实数据 + 画真实坐标」，不写任何文件。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TRepGraphDlg = class(TForm)
    PaintBox1: TPaintBox;
    CloseBtn: TButton;
    Resume: TButton;
    Stop: TButton;
    Start: TButton;
    procedure CloseBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
  private
    FSlot: array of Integer;
    FType: array of Byte;
    FReps: array of Integer;
    FInt: array of Integer;
    FHistCount: Integer;
    FLoaded: Boolean;
    FRoot: string;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function LoadData: Boolean;
  public
    function GraphSummary: string;
    function PointCount: Integer;
  end;

var
  RepGraphDlg: TRepGraphDlg;

implementation

uses
  smsettings, smcollection;

{$R *.lfm}

procedure TRepGraphDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TRepGraphDlg.LoadData: Boolean;
var
  coll: TSMCollection;
  els: TSMElements;
  reps: TSMRepetitions;
  i, k, n: Integer;
  cnt: Integer;
begin
  Result := False;
  FLoaded := False;
  FRoot := CollectionRootFor(Self);
  SetLength(FSlot, 0);
  SetLength(FType, 0);
  SetLength(FReps, 0);
  SetLength(FInt, 0);
  FHistCount := 0;
  if (FRoot = '') or (not DirectoryExists(FRoot)) then
  begin
    LogLine('repgraph: no collection');
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      LogLine('repgraph: cannot load ' + FRoot);
      Exit;
    end;
    els := coll.Elements;
    n := 0;
    SetLength(FSlot, Length(els));
    SetLength(FType, Length(els));
    SetLength(FReps, Length(els));
    SetLength(FInt, Length(els));
    for i := 0 to High(els) do
    begin
      if els[i].TitleId < 0 then
        Continue;
      FSlot[n] := els[i].Slot + 1;
      FType[n] := els[i].ElementType;
      FReps[n] := PWord(@els[i].Raw[12])^;      { +12 reps（u16） }
      FInt[n] := PWord(@els[i].Raw[16])^;       { +16 interval 天（u16） }
      Inc(n);
    end;
    SetLength(FSlot, n);
    SetLength(FType, n);
    SetLength(FReps, n);
    SetLength(FInt, n);
    reps := coll.RepetitionHistory;
    cnt := 0;
    for k := 0 to High(reps) do
      if reps[k].ElementId <> 0 then
        Inc(cnt);
    FHistCount := cnt;
    FLoaded := n > 0;
    Result := FLoaded;
    LogLine(Format('repgraph: %d element(s), %d history row(s), root=%s',
      [n, FHistCount, FRoot]));
  finally
    coll.Free;
  end;
end;

procedure TRepGraphDlg.FormCreate(Sender: TObject);
begin
  LoadData;
  FLoaded := Length(FSlot) > 0;
  if FLoaded then
    Caption := Format('Repetitions graph - %d elements', [Length(FSlot)])
  else
    Caption := 'Repetitions graph - no collection data';
end;

procedure TRepGraphDlg.PaintBox1Paint(Sender: TObject);
var
  c: TCanvas;
  w, h, i, n, x, y, px, py, maxInt, maxReps, steps: Integer;
  r: TRect;
  items, topics, other: Integer;

  function LogX(v: Integer): Double;
  begin
    if v <= 1 then
      Result := 0
    else
      Result := Ln(v) / Ln(2);      { log2 刻度：1,2,4,...,1024 }
  end;

begin
  c := PaintBox1.Canvas;
  w := PaintBox1.Width;
  h := PaintBox1.Height;
  c.Brush.Color := clWhite;
  c.FillRect(Rect(0, 0, w, h));
  n := Length(FSlot);
  if n = 0 then
  begin
    c.TextOut(8, 8, 'No collection data (open a collection first).');
    Exit;
  end;
  maxInt := 1;
  maxReps := 1;
  items := 0;
  topics := 0;
  other := 0;
  for i := 0 to n - 1 do
  begin
    if FInt[i] > maxInt then
      maxInt := FInt[i];
    if FReps[i] > maxReps then
      maxReps := FReps[i];
    case FType[i] of
      1: Inc(items);
      0: Inc(topics);
    else
      Inc(other);
    end;
  end;
  steps := Max(1, Ceil(LogX(maxInt)));
  r := Rect(60, 34, w - 20, h - 44);
  c.Brush.Style := bsClear;
  c.Pen.Color := clBlack;
  c.Rectangle(r);
  c.Pen.Color := clSilver;
  for i := 1 to 4 do
  begin
    y := r.Top + (r.Bottom - r.Top) * i div 5;
    c.MoveTo(r.Left, y);
    c.LineTo(r.Right, y);
  end;
  for i := 0 to steps do
  begin
    x := r.Left + (r.Right - r.Left) * i div Max(1, steps);
    c.MoveTo(x, r.Bottom);
    c.LineTo(x, r.Bottom + 4);
    c.TextOut(x - 6, r.Bottom + 6, IntToStr(1 shl i));
  end;
  { 散点：x = log2(interval)，y = reps }
  for i := 0 to n - 1 do
  begin
    px := r.Left + Round((r.Right - r.Left) * LogX(FInt[i]) / Max(1, steps));
    py := r.Bottom - Round((r.Bottom - r.Top) * FReps[i] / Max(1, maxReps));
    case FType[i] of
      1: c.Brush.Color := clBlue;
      0: c.Brush.Color := clGreen;
    else
      c.Brush.Color := clGray;
    end;
    c.Pen.Color := c.Brush.Color;
    c.Ellipse(px - 3, py - 3, px + 4, py + 4);
  end;
  c.Brush.Style := bsSolid;
  c.Font.Color := clBlack;
  c.TextOut(8, 6, Format(
    'Repetitions graph: %d elements (items %d / topics %d / other %d)  history rows %d  max interval %d d  max reps %d',
    [n, items, topics, other, FHistCount, maxInt, maxReps]));
  c.TextOut(8, h - 22, 'x = interval in days (log2 ticks)   y = reps (+12)');
  c.TextOut(r.Left - 54, r.Top - 2, IntToStr(maxReps));
end;

procedure TRepGraphDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  LogLine('repgraph: closed: ' + GraphSummary);
end;

procedure TRepGraphDlg.CloseBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseBtnClick');
    Exit;
  end;
  LogLine('repgraph: Close: closing the repetitions graph');
  ModalResult := mrCancel;
  WiredAction(Sender, 'CloseBtnClick');
  Close;
end;

function TRepGraphDlg.PointCount: Integer;
begin
  Result := Length(FSlot);
end;

function TRepGraphDlg.GraphSummary: string;
var
  i, maxInt, maxReps, sumReps: Integer;
begin
  if Length(FSlot) = 0 then
  begin
    Result := 'elements=0';
    Exit;
  end;
  maxInt := 0;
  maxReps := 0;
  sumReps := 0;
  for i := 0 to High(FSlot) do
  begin
    if FInt[i] > maxInt then
      maxInt := FInt[i];
    if FReps[i] > maxReps then
      maxReps := FReps[i];
    Inc(sumReps, FReps[i]);
  end;
  Result := Format('elements=%d history=%d maxInterval=%d maxReps=%d sumReps=%d root=%s',
    [Length(FSlot), FHistCount, maxInt, maxReps, sumReps, FRoot]);
end;

initialization
  if GetClass('TRepGraphDlg') = nil then
    RegisterClass(TRepGraphDlg);

end.

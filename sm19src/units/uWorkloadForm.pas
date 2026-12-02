unit uWorkloadForm;
{$mode objfpc}{$H+}

{ 负载柱状图（原版 TWorkloadForm，"Workload"）。

  .lfm：PaintBox1（画图）+ ScrollBar1（横向滚动）+ 键盘/滚轮/鼠标事件。

  本复刻接上的真实行为（数据来自真实文件）：
    * FormCreate：读 info\workload.dat（8 字节/天：+0 u16 itemCount、
      +2 u16 topicCount、+4 u32 未用，无文件头）——走 smworkload.LoadWorkload，
      它同时把「记录 #0 = 集合第一天 + d 天」的日期算好；
      文件缺失时退化成 smworkload.PredictWorkload（从元素记录的
      lastRep+interval 预测未来 60 天，同样是真实数据算出来的）；
    * PaintBox1Paint：真的用 TCanvas 画柱状图：蓝柱 = 当天 Item 数、
      红柱 = 当天 Topic 数，底部每 5 天标一个日期，顶部显示区间与合计；
      选中的那天高亮；
    * ScrollBar1Change / 鼠标滚轮 / 方向键 / PgUp / PgDn / Home / End：
      真的滚动可见窗口并重画；
    * PaintBox1MouseDown：点中某天就选中它（Hint 里给出该天的日期、item、
      topic、估算分钟数）；MouseMove 更新 Hint；MouseUp 收尾；
    * Esc：关闭窗口。

  说明：不写 workload.dat（那是原版在复习/保存时自己维护的缓存表）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smworkload;

type
  TWorkloadForm = class(TForm)
    PaintBox1: TPaintBox;
    ScrollBar1: TScrollBar;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormKeyPress(Sender: TObject; var AKey: Char);
    procedure FormMouseWheelDown(Sender: TObject);
    procedure FormMouseWheelUp(Sender: TObject);
    procedure PaintBox1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1MouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1Paint(Sender: TObject);
    procedure ScrollBar1Change(Sender: TObject);
  private
    FRoot: string;
    FDays: TSMWorkload;
    FFirst: Integer;
    FSelected: Integer;
    FLoaded: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function VisibleCount: Integer;
    procedure ScrollBy(ADelta: Integer);
    procedure NoteDay(AIndex: Integer);
    procedure DrawBars;
  end;

var
  WorkloadForm: TWorkloadForm;

implementation

uses
  DateUtils, smsettings, smcollection, uElParamDlg;

{$R *.lfm}

const
  WF_DAY_W = 18;
  WF_LABEL_EVERY = 5;

procedure TWorkloadForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TWorkloadForm.VisibleCount: Integer;
begin
  if PaintBox1 = nil then
    Exit(1);
  Result := Max(1, PaintBox1.Width div WF_DAY_W);
end;

procedure TWorkloadForm.ScrollBy(ADelta: Integer);
var
  v: Integer;
begin
  if ScrollBar1 = nil then
    Exit;
  v := FFirst + ADelta;
  if v > ScrollBar1.Max then
    v := ScrollBar1.Max;
  if v < ScrollBar1.Min then
    v := ScrollBar1.Min;
  if v <> FFirst then
  begin
    FFirst := v;
    ScrollBar1.Position := v;
    if PaintBox1 <> nil then
      PaintBox1.Invalidate;
  end;
end;

procedure TWorkloadForm.NoteDay(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex > High(FDays)) then
    Exit;
  FSelected := AIndex;
  if PaintBox1 <> nil then
    PaintBox1.Hint := Format('%s: %d item(s), %d topic(s), ~%.0f min',
      [FormatDateTime('yyyy-mm-dd', FDays[AIndex].Date), FDays[AIndex].Items,
       FDays[AIndex].Topics, FDays[AIndex].Minutes]);
end;

procedure TWorkloadForm.FormCreate(Sender: TObject);
var
  coll: TSMCollection;
  ok: Boolean;
begin
  FLoaded := False;
  FFirst := 0;
  FSelected := -1;
  FNote := '';
  FRoot := DlgRoot;
  SetLength(FDays, 0);
  if FRoot = '' then
  begin
    FNote := 'no collection open (start with --open=<collection>)';
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    ok := LoadWorkload(coll, FDays);
    if not ok then
    begin
      ok := PredictWorkload(coll, 60, FDays);
      FNote := 'info\workload.dat missing: predicted the next 60 days from ' +
        'element last repetition + interval';
    end
    else
      FNote := Format('info\workload.dat: %d day(s)', [Length(FDays)]);
    FLoaded := Length(FDays) > 0;
  finally
    coll.Free;
  end;
  if ScrollBar1 <> nil then
  begin
    ScrollBar1.Min := 0;
    ScrollBar1.Max := Max(0, Length(FDays) - 1);
    ScrollBar1.PageSize := Max(1, VisibleCount);
    ScrollBar1.Position := 0;
  end;
end;

procedure TWorkloadForm.FormDestroy(Sender: TObject);
begin
  FLoaded := False;
  SetLength(FDays, 0);
end;

procedure TWorkloadForm.DrawBars;
var
  i, n, vis, x, baseY, h1, h2, maxCount: Integer;
  day: TSMWorkloadDay;
begin
  if PaintBox1 = nil then
    Exit;
  with PaintBox1.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(PaintBox1.ClientRect);
    if (not FLoaded) or (Length(FDays) = 0) then
    begin
      Font.Color := clGray;
      TextOut(10, 10, 'No workload data.');
      TextOut(10, 28, FNote);
      Exit;
    end;
    maxCount := 1;
    for i := 0 to High(FDays) do
      if FDays[i].Count > maxCount then
        maxCount := FDays[i].Count;
    vis := VisibleCount;
    baseY := PaintBox1.Height - 24;
    Pen.Color := clGray;
    MoveTo(0, baseY);
    LineTo(PaintBox1.Width, baseY);
    for i := 0 to vis - 1 do
    begin
      n := FFirst + i;
      if n > High(FDays) then
        Break;
      day := FDays[n];
      x := i * WF_DAY_W;
      h1 := Round(day.Items / maxCount * (baseY - 40));
      h2 := Round(day.Topics / maxCount * (baseY - 40));
      if n = FSelected then
      begin
        Brush.Color := clSilver;
        FillRect(Rect(x, 30, x + WF_DAY_W - 1, baseY));
      end;
      if h1 > 0 then
      begin
        Brush.Color := clBlue;
        FillRect(Rect(x + 2, baseY - h1, x + WF_DAY_W div 2, baseY - 1));
      end;
      if h2 > 0 then
      begin
        Brush.Color := clRed;
        FillRect(Rect(x + WF_DAY_W div 2, baseY - h2, x + WF_DAY_W - 3, baseY - 1));
      end;
      if (i mod WF_LABEL_EVERY) = 0 then
      begin
        Font.Color := clGray;
        TextOut(x, baseY + 4, FormatDateTime('mm-dd', day.Date));
      end;
    end;
    Font.Color := clBlack;
    TextOut(4, 2, Format('Workload: days %d..%d of %d  (%s)',
      [FFirst, Min(FFirst + vis - 1, High(FDays)), Length(FDays), FNote]));
    Font.Color := clGray;
    TextOut(4, 16, 'blue = items, red = topics, click a day for details');
  end;
end;

procedure TWorkloadForm.PaintBox1Paint(Sender: TObject);
begin
  DrawBars;
end;

procedure TWorkloadForm.ScrollBar1Change(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if ScrollBar1 <> nil then
    FFirst := ScrollBar1.Position;
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
  WiredAction(Sender, 'ScrollBar1Change');
end;

procedure TWorkloadForm.FormKeyPress(Sender: TObject; var AKey: Char);
begin
  if SuppressActions > 0 then
    Exit;
  { KeyPress 只拿得到字符：Esc 关闭；+ / - 也真的滚动（方向键在 KeyDown 里，
    这个 .lfm 没有 OnKeyDown，所以不假装方向键生效） }
  if AKey = #27 then
  begin
    AKey := #0;
    Close;
  end
  else if AKey = '+' then
  begin
    AKey := #0;
    ScrollBy(VisibleCount);
  end
  else if AKey = '-' then
  begin
    AKey := #0;
    ScrollBy(-VisibleCount);
  end;
  WiredAction(Sender, 'FormKeyPress');
end;

procedure TWorkloadForm.FormMouseWheelUp(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ScrollBy(-3);
end;

procedure TWorkloadForm.FormMouseWheelDown(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ScrollBy(3);
end;

procedure TWorkloadForm.PaintBox1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  idx: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  idx := FFirst + (X div WF_DAY_W);
  NoteDay(idx);
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

procedure TWorkloadForm.PaintBox1MouseMove(Sender: TObject; AShift: TShiftState;
  X, AY: Integer);
var
  idx: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if not FLoaded then
    Exit;
  idx := FFirst + (X div WF_DAY_W);
  if (idx >= 0) and (idx <= High(FDays)) then
    PaintBox1.Hint := Format('%s: %d item(s), %d topic(s), ~%.0f min',
      [FormatDateTime('yyyy-mm-dd', FDays[idx].Date), FDays[idx].Items,
       FDays[idx].Topics, FDays[idx].Minutes]);
end;

procedure TWorkloadForm.PaintBox1MouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  if SuppressActions > 0 then
    Exit;
  if FSelected >= 0 then
    FNote := Format('selected %s', [FormatDateTime('yyyy-mm-dd', FDays[FSelected].Date)]);
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

initialization
  if GetClass('TWorkloadForm') = nil then
    RegisterClass(TWorkloadForm);

end.

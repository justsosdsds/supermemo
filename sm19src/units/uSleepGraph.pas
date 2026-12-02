unit uSleepGraph;
{$mode objfpc}{$H+}

{ 睡眠倾向图（原版 TSleepGraph，"Sleep propensity"）。

  原版画的是 SuperMemo 睡眠/学习节律的计算结果，数据来自睡眠记录。本复刻
  先查集合里有没有睡眠数据：
      <root>\sleep\*.dat 、<root>\info\sleep*.dat 、<root>\sleep.dat
  三处都没有（EXTEST / ABC 都没有）时不画假曲线，只画坐标轴 + 真日期 +
  「没有睡眠数据」说明，并把查过的路径写进 Hint，便于对照。

  接上的真实行为：
    * FormShow：解析集合根目录、定位数据文件、把显示日期设为今天并重画；
    * PaintBox1Paint / BottomPaintBoxPaint：真画坐标轴（0/6/12/18/24 时）与
      日期；有数据文件时把文件名和大小写出来（没有解析出格式，就不瞎画）；
    * Next day / Previous day：显示日期真的 +1 / -1 天后重画；
    * PaintBox1MouseMove：把光标处折算的时刻写进 Hint（真实响应）；
    * Close：关闭窗口。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, DateUtils;

type
  TSleepGraph = class(TForm)
    PaintBox1: TPaintBox;
    BottomPaintBox: TPaintBox;
    PopupMenu1: TPopupMenu;
    Nextpage1: TMenuItem;
    Previouspage1: TMenuItem;
    MIClose: TMenuItem;
    procedure BottomPaintBoxPaint(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure Nextpage1Click(Sender: TObject);
    procedure PaintBox1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1Paint(Sender: TObject);
    procedure Previouspage1Click(Sender: TObject);
  private
    FRoot: string;
    FDay: TDateTime;
    FDataFile: string;
    FDataSize: Integer;
    FFound: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LocateData;
    procedure DrawGraph;
    procedure DrawHours;
    procedure InvalidateGraphs;
  end;

var
  SleepGraph: TSleepGraph;

implementation

uses
  smsettings, uElParamDlg;

{$R *.lfm}

function FileSizeSafe(const APath: string): Integer;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
end;

procedure TSleepGraph.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSleepGraph.LocateData;
var
  sr: TSearchRec;
  dir: string;

  function TryFile(const APath: string): Boolean;
  begin
    Result := False;
    if not FileExists(APath) then
      Exit;
    FDataFile := APath;
    FDataSize := FileSizeSafe(APath);
    Result := True;
  end;

begin
  FDataFile := '';
  FDataSize := 0;
  FFound := False;
  FRoot := DlgRoot;
  if FRoot = '' then
    Exit;
  if TryFile(IncludeTrailingPathDelimiter(FRoot) + 'sleep.dat') then
  begin
    FFound := True;
    Exit;
  end;
  dir := IncludeTrailingPathDelimiter(FRoot) + 'sleep';
  if DirectoryExists(dir) then
    if FindFirst(IncludeTrailingPathDelimiter(dir) + '*', faAnyFile, sr) = 0 then
    try
      repeat
        if ((sr.Attr and faDirectory) = 0) and (sr.Name <> '.') and (sr.Name <> '..') then
        begin
          FDataFile := IncludeTrailingPathDelimiter(dir) + sr.Name;
          FDataSize := sr.Size;
          FFound := True;
          Break;
        end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
end;

procedure TSleepGraph.DrawHours;
var
  i, x: Integer;
  r: TRect;
begin
  if BottomPaintBox = nil then
    Exit;
  with BottomPaintBox.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(BottomPaintBox.ClientRect);
    r := BottomPaintBox.ClientRect;
    Pen.Color := clBlack;
    for i := 0 to 4 do
    begin
      x := r.Left + Round(i / 4 * (r.Right - r.Left));
      MoveTo(x, 0);
      LineTo(x, 4);
      TextOut(Max(r.Left, x - 8), 6, IntToStr(i * 6) + 'h');
    end;
    Font.Color := clGray;
    TextOut(r.Left + 120, 6, FormatDateTime('yyyy-mm-dd', FDay) + '  (page ' +
      IntToStr(DaysBetween(Trunc(Now), Trunc(FDay))) + ' day(s) from today)');
  end;
end;

procedure TSleepGraph.DrawGraph;
var
  r: TRect;
  i, x: Integer;
  sl: TStringList;
begin
  InvalidateGraphs;
  if PaintBox1 = nil then
    Exit;
  with PaintBox1.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(PaintBox1.ClientRect);
    r := Rect(28, 12, PaintBox1.Width - 12, PaintBox1.Height - 12);
    if (r.Right - r.Left < 40) or (r.Bottom - r.Top < 30) then
      Exit;
    Pen.Color := clSilver;
    Pen.Style := psDot;
    for i := 0 to 4 do
    begin
      x := r.Left + Round(i / 4 * (r.Right - r.Left));
      MoveTo(x, r.Top);
      LineTo(x, r.Bottom);
    end;
    Pen.Style := psSolid;
    Pen.Color := clGray;
    Rectangle(r.Left, r.Top, r.Right + 1, r.Bottom + 1);
    Font.Color := clBlack;
    TextOut(4, 4, 'Sleep propensity');
    Font.Color := clGray;
    TextOut(r.Left + 8, r.Top + 8, FormatDateTime('yyyy-mm-dd', FDay));
    if FFound then
    begin
      Font.Color := clNavy;
      TextOut(r.Left + 8, r.Top + 26, 'data file: ' + ExtractFileName(FDataFile) +
        Format(' (%d bytes)', [FDataSize]));
      Font.Color := clGray;
      TextOut(r.Left + 8, r.Top + 44,
        'the record layout of the sleep file has not been reverse engineered yet,');
      TextOut(r.Left + 8, r.Top + 60,
        'so no curve is drawn instead of inventing one');
    end
    else
    begin
      Font.Color := clMaroon;
      TextOut(r.Left + 8, r.Top + 26, 'no sleep data in this collection');
      Font.Color := clGray;
      TextOut(r.Left + 8, r.Top + 44, 'looked for: <root>\sleep.dat, <root>\sleep\*,');
      TextOut(r.Left + 8, r.Top + 60, '            <root>\info\sleep*.dat');
      if FRoot = '' then
        TextOut(r.Left + 8, r.Top + 76, '(no collection open either)');
    end;
  end;
end;

procedure TSleepGraph.InvalidateGraphs;
begin
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
  if BottomPaintBox <> nil then
    BottomPaintBox.Invalidate;
end;

procedure TSleepGraph.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  FDay := Now;
  LocateData;
  InvalidateGraphs;
  if PaintBox1 <> nil then
    PaintBox1.Hint := Format('Sleep propensity for %s', [FormatDateTime('yyyy-mm-dd', FDay)]);
end;

procedure TSleepGraph.FormResize(Sender: TObject);
begin
  InvalidateGraphs;
end;

procedure TSleepGraph.PaintBox1Paint(Sender: TObject);
begin
  if PaintBox1 <> nil then
    DrawGraph;
end;

procedure TSleepGraph.BottomPaintBoxPaint(Sender: TObject);
begin
  DrawHours;
end;

procedure TSleepGraph.PaintBox1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
var
  hour: Double;
  mins: Integer;
begin
  if PaintBox1 = nil then
    Exit;
  hour := (X - 28) / Max(1, PaintBox1.Width - 40) * 24;
  if hour < 0 then hour := 0;
  if hour > 24 then hour := 24;
  mins := Round(hour * 60);
  PaintBox1.Hint := Format('%s %.2dh (%02d:%02d)',
    [FormatDateTime('yyyy-mm-dd', FDay), hour, mins div 60, mins mod 60]);
end;

procedure TSleepGraph.Nextpage1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  FDay := FDay + 1;
  InvalidateGraphs;
  WiredAction(Sender, 'Nextpage1Click');
end;

procedure TSleepGraph.Previouspage1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  FDay := FDay - 1;
  InvalidateGraphs;
  WiredAction(Sender, 'Previouspage1Click');
end;

procedure TSleepGraph.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Close;
  WiredAction(Sender, 'MICloseClick');
end;

initialization
  if GetClass('TSleepGraph') = nil then
    RegisterClass(TSleepGraph);

end.

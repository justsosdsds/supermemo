unit uMemForm;
{$mode objfpc}{$H+}

{ D-3：MemForm（"Memory status timeline"）—— 真实现。

  .lfm 里只有一个 TPaintBox + 隐藏的 ToolBar + Close 弹出菜单项。原版这张图
  画的是「内存状态时间线」。本版不伪造曲线：

    · 每次 FormShow 采样一次真实数据：
        - 本进程堆用量（GetFPCHeapStatus.CurrHeapUsed）
        - 集合的真实磁盘占用（info\ + registry\ 递归统计 + <集合>.Kno）
      样本存在 FHeap / FDisk / FSampleAt 里，PaintBox 把两条曲线画出来；
    · 顶部标出样本数、堆当前/峰值、集合占用；
    · Close1 = 关窗。

  原版的采样不落盘，没有历史文件可以回放，所以窗口只画本次会话的样本。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TMemForm = class(TForm)
    PaintBox1: TPaintBox;
    ToolBar1: TToolBar;
    ToolButton1: TToolButton;
    ToolButton2: TToolButton;
    ToolButton3: TToolButton;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure Close1Click(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
  private
    FHeap: array of Int64;      { 每个样本的堆用量（字节） }
    FDisk: array of Int64;      { 每个样本的集合磁盘占用（字节） }
    FSampleAt: array of TDateTime;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure AddSample;
    function DirBytes(const ADir: string; ADepth: Integer): Int64;
    function CollectionBytes(const ARoot: string): Int64;
  public
    function TimelineSummary: string;
  end;

var
  MemForm: TMemForm;

implementation

uses
  smsettings, smcollection;

{$R *.lfm}

procedure TMemForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TMemForm.DirBytes(const ADir: string; ADepth: Integer): Int64;
var
  sr: TSearchRec;
  sub: string;
begin
  Result := 0;
  if (ADir = '') or (ADepth > 2) or (not DirectoryExists(ADir)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
      begin
        sub := IncludeTrailingPathDelimiter(ADir) + sr.Name;
        Inc(Result, DirBytes(sub, ADepth + 1));
      end
      else
        Inc(Result, sr.Size);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function TMemForm.CollectionBytes(const ARoot: string): Int64;
var
  kno: string;
  sr: TSearchRec;
begin
  Result := 0;
  if (ARoot = '') or (not DirectoryExists(ARoot)) then
    Exit;
  Result := DirBytes(IncludeTrailingPathDelimiter(ARoot) + 'info', 0) +
    DirBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry', 0);
  { <集合名>.Kno 在集合目录外面（与目录同级） }
  kno := IncludeTrailingPathDelimiter(ExtractFileDir(ExcludeTrailingPathDelimiter(ARoot))) +
    ExtractFileName(ExcludeTrailingPathDelimiter(ARoot)) + '.Kno';
  if FileExists(kno) then
  begin
    if FindFirst(kno, faAnyFile, sr) = 0 then
    try
      Inc(Result, sr.Size);
    finally
      FindClose(sr);
    end;
  end;
end;

procedure TMemForm.AddSample;
var
  heap: TFPCHeapStatus;
  n: Integer;
begin
  heap := GetFPCHeapStatus;
  n := Length(FHeap);
  SetLength(FHeap, n + 1);
  SetLength(FDisk, n + 1);
  SetLength(FSampleAt, n + 1);
  FHeap[n] := Int64(heap.CurrHeapUsed);
  FDisk[n] := CollectionBytes(CollectionRootFor(Self));
  FSampleAt[n] := Now;
  if n >= 240 then
  begin
    { 只留最近 240 个样本，别让曲线无限长 }
    Move(FHeap[1], FHeap[0], (n - 1) * SizeOf(Int64));
    Move(FDisk[1], FDisk[0], (n - 1) * SizeOf(Int64));
    Move(FSampleAt[1], FSampleAt[0], (n - 1) * SizeOf(TDateTime));
    SetLength(FHeap, n);
    SetLength(FDisk, n);
    SetLength(FSampleAt, n);
  end;
  LogLine(Format('memform: sample %d heap=%d bytes collection=%d bytes',
    [Length(FHeap), FHeap[High(FHeap)], FDisk[High(FDisk)]]));
end;

procedure TMemForm.FormShow(Sender: TObject);
begin
  AddSample;
  Caption := Format('Memory status timeline - %d sample(s), heap %.1f MB, collection %.1f MB',
    [Length(FHeap), FHeap[High(FHeap)] / (1024 * 1024),
     FDisk[High(FDisk)] / (1024 * 1024)]);
  PaintBox1.Invalidate;
end;

procedure TMemForm.PaintBox1Paint(Sender: TObject);
var
  c: TCanvas;
  w, h, i, n, x, y: Integer;
  maxHeap, maxDisk: Int64;
  r: TRect;
begin
  c := PaintBox1.Canvas;
  w := PaintBox1.Width;
  h := PaintBox1.Height;
  c.Brush.Color := clWhite;
  c.FillRect(Rect(0, 0, w, h));
  n := Length(FHeap);
  if n = 0 then
  begin
    c.TextOut(8, 8, 'No samples yet');
    Exit;
  end;
  maxHeap := 1;
  maxDisk := 1;
  for i := 0 to n - 1 do
  begin
    if FHeap[i] > maxHeap then
      maxHeap := FHeap[i];
    if FDisk[i] > maxDisk then
      maxDisk := FDisk[i];
  end;
  r := Rect(60, 30, w - 20, h - 40);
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
  { 堆用量曲线（蓝） }
  c.Pen.Color := clBlue;
  for i := 0 to n - 1 do
  begin
    if n = 1 then
      x := (r.Left + r.Right) div 2
    else
      x := r.Left + (r.Right - r.Left) * i div (n - 1);
    y := r.Bottom - Round((r.Bottom - r.Top) * (FHeap[i] / maxHeap));
    if i = 0 then
      c.MoveTo(x, y)
    else
      c.LineTo(x, y);
  end;
  { 集合占用曲线（红，单独归一） }
  c.Pen.Color := clRed;
  for i := 0 to n - 1 do
  begin
    if n = 1 then
      x := (r.Left + r.Right) div 2
    else
      x := r.Left + (r.Right - r.Left) * i div (n - 1);
    y := r.Bottom - Round((r.Bottom - r.Top) * (FDisk[i] / maxDisk));
    if i = 0 then
      c.MoveTo(x, y)
    else
      c.LineTo(x, y);
  end;
  c.Brush.Style := bsSolid;
  c.Font.Color := clBlack;
  c.TextOut(8, 6, Format('heap now %.1f MB / peak %.1f MB   collection %.1f MB   samples %d',
    [FHeap[High(FHeap)] / (1024 * 1024), maxHeap / (1024 * 1024),
     FDisk[High(FDisk)] / (1024 * 1024), n]));
  c.TextOut(8, h - 24, 'blue = process heap   red = collection on disk   x = FormShow samples');
end;

procedure TMemForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close1Click');
    Exit;
  end;
  LogLine('memform: closing: ' + TimelineSummary);
  WiredAction(Sender, 'Close1Click');
  ModalResult := mrCancel;
  Close;
end;

function TMemForm.TimelineSummary: string;
var
  i: Integer;
  maxHeap, maxDisk: Int64;
begin
  if Length(FHeap) = 0 then
  begin
    Result := 'samples=0';
    Exit;
  end;
  maxHeap := FHeap[0];
  maxDisk := FDisk[0];
  for i := 1 to High(FHeap) do
  begin
    if FHeap[i] > maxHeap then
      maxHeap := FHeap[i];
    if FDisk[i] > maxDisk then
      maxDisk := FDisk[i];
  end;
  Result := Format('samples=%d heapCur=%d heapMax=%d diskCur=%d diskMax=%d',
    [Length(FHeap), FHeap[High(FHeap)], maxHeap, FDisk[High(FDisk)], maxDisk]);
end;

initialization
  if GetClass('TMemForm') = nil then
    RegisterClass(TMemForm);

end.

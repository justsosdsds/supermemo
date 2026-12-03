# -*- coding: utf-8 -*-
"""D-3 第一批（C）：uMemForm + uPasswordDlg + uRepGraphDlg + uContributions + uStatBar。"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"


def write_crlf(name, text):
    path = os.path.join(BASE, name)
    old = os.path.getsize(path)
    text = text.replace("\r\n", "\n").replace("\n", "\r\n")
    data = text.encode("utf-8")
    with open(path, "wb") as f:
        f.write(data)
    print("%-24s %6d -> %6d bytes" % (name, old, len(data)))


U_MEMFORM = r"""unit uMemForm;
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
"""

U_PASSWORD = r"""unit uPasswordDlg;
{$mode objfpc}{$H+}

{ D-3：PasswordDlg（"Unlock password"）—— 真校验。

  原版这个窗口在打开被密码保护的集合时出现：输入 collection.ini [Access] Password
  里保存的解锁口令。本版按同一条规则做：

    · FormShow 从 <集合>\collection.ini 的 [Access] Password 读出期望口令；
      没有配置口令时窗口照常给出提示（"no password is configured"），
      OK 直接放行 —— 与「没设密码的集合不需要解锁」一致；
    · FormCloseQuery 真的校验：ModalResult = mrOk 时口令不匹配就
      ACanClose := False，弹错误提示、选中输入框、保持窗口；
    · Cancel = mrCancel 关闭；
    · 校验结果写 LogLine，供日志/脚手架复核。

  口令比较是精确比较（大小写敏感），和原版 INI 存的是明文口令一致。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TPasswordDlg = class(TForm)
    PasswordCommand: TLabel;
    PasswordEdit: TEdit;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    procedure CancelBtnClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormShow(Sender: TObject);
  private
    FExpected: string;
    FStatus: string;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadExpected;
  public
    function VerifyPassword(const AText: string): Boolean;
    function StatusText: string;
    property ExpectedPassword: string read FExpected;
  end;

var
  PasswordDlg: TPasswordDlg;

implementation

uses
  smsettings, IniFiles;

{$R *.lfm}

procedure TPasswordDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPasswordDlg.LoadExpected;
var
  root, iniPath: string;
  ini: TIniFile;
begin
  FExpected := '';
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
    Exit;
  iniPath := IncludeTrailingPathDelimiter(root) + 'collection.ini';
  if not FileExists(iniPath) then
    Exit;
  ini := TIniFile.Create(iniPath);
  try
    FExpected := ini.ReadString('Access', 'Password', '');
  finally
    ini.Free;
  end;
end;

function TPasswordDlg.VerifyPassword(const AText: string): Boolean;
begin
  { 没有配置口令：任何输入都算通过（原版根本不会弹这个窗口） }
  Result := (FExpected = '') or (AText = FExpected);
end;

procedure TPasswordDlg.FormShow(Sender: TObject);
begin
  LoadExpected;
  if FExpected = '' then
    PasswordCommand.Caption := 'No password is configured for this collection:'
  else
    PasswordCommand.Caption := 'Enter the unlock password:';
  if PasswordEdit.CanFocus then
    PasswordEdit.SetFocus;
  FStatus := Format('FormShow: expected=%s', [BoolToStr(FExpected <> '', 'set', 'empty')]);
  LogLine('passworddlg: ' + FStatus);
end;

procedure TPasswordDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  if SuppressActions > 0 then
  begin
    ACanClose := True;
    Exit;
  end;
  if ModalResult <> mrOk then
  begin
    ACanClose := True;
    FStatus := 'cancelled';
    Exit;
  end;
  if VerifyPassword(PasswordEdit.Text) then
  begin
    ACanClose := True;
    FStatus := 'unlocked';
    LogLine('passworddlg: unlocked');
  end
  else
  begin
    ACanClose := False;
    FStatus := 'wrong password';
    LogLine('passworddlg: wrong password');
    MessageDlg('Unlock password', 'Wrong password.', mtError, [mbOK], 0);
    PasswordEdit.SelectAll;
    if PasswordEdit.CanFocus then
      PasswordEdit.SetFocus;
  end;
end;

procedure TPasswordDlg.CancelBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelBtnClick');
    Exit;
  end;
  FStatus := 'Cancel: cancelled by the user';
  LogLine('passworddlg: ' + FStatus);
  ModalResult := mrCancel;
  WiredAction(Sender, 'CancelBtnClick');
  Close;
end;

function TPasswordDlg.StatusText: string;
begin
  Result := FStatus;
end;

initialization
  if GetClass('TPasswordDlg') = nil then
    RegisterClass(TPasswordDlg);

end.
"""

U_REPGRAPH = r"""unit uRepGraphDlg;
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
"""

U_CONTRIB = r"""unit uContributions;
{$mode objfpc}{$H+}

{ D-3：Contributions（关于框里的贡献者名单）—— 真实现。

  .lfm 里是一大段只读贡献者文本（Memo1）、标题和底部一个手型链接
  "SuperMemo learning material contributors"（Label2，OnClick）。

  链接目标不是编的：原版二进制里的字符串紧挨着这张窗口的控件名
  （TCONTRIBUTIONS / ContributionsButton / Label2）就是
      http://super-memory.com/sml/pantheon.htm
  ——"Pantheon" 正是 SuperMemo 的贡献者纪念页。所以 Label2Click 用
  LCLIntf.OpenURL 真去打开这个地址；打不开（没有默认浏览器）时给出明确提示，
  不假装打开了。

  FormCreate 记录名单行数，便于日志核对。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TContributions = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Cancel: TBitBtn;
    Memo1: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure Label2Click(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    function StatusText: string;
  end;

var
  Contributions: TContributions;

implementation

uses
  smsettings;

{$R *.lfm}

const
  PANTHEON_URL = 'http://super-memory.com/sml/pantheon.htm';

var
  ContribStatus: string = '';

procedure TContributions.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TContributions.FormCreate(Sender: TObject);
begin
  ContribStatus := Format('FormCreate: %d contributor line(s)', [Memo1.Lines.Count]);
  LogLine('contributions: ' + ContribStatus);
end;

procedure TContributions.Label2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Label2Click');
    Exit;
  end;
  ContribStatus := 'opening ' + PANTHEON_URL;
  LogLine('contributions: ' + ContribStatus);
  if not OpenURL(PANTHEON_URL) then
  begin
    ContribStatus := 'could not open ' + PANTHEON_URL;
    LogLine('contributions: ' + ContribStatus);
    MessageDlg('Contributions', 'No default browser could be launched for' + LineEnding +
      PANTHEON_URL, mtWarning, [mbOK], 0);
  end;
  WiredAction(Sender, 'Label2Click');
end;

function TContributions.StatusText: string;
begin
  Result := ContribStatus;
end;

initialization
  if GetClass('TContributions') = nil then
    RegisterClass(TContributions);

end.
"""

U_STATBAR = r"""unit uStatBar;
{$mode objfpc}{$H+}

{ D-3：StatBar（主窗口底部状态栏）—— 真更新文本。

  .lfm 里是四个面板：MemorizedLabel / OutstandingLabel / OutstandingBar（PaintBox）/
  Hinter（黄色提示区，OnDblClick）。原版从 stats\*.dat 与元素表里取数显示。

  本版真的算：
    · RefreshStatus 读 <集合>\stats\ 的 itemtotal / itemmemorized / itemoutstanding
      （两 int32：今天的值 / 全集合的值，见 smcollection.StatsPair），并用
      ElementInfo.dat 统计活元素（TitleId >= 0）、Item / Topic 个数；
    · 两个面板写真实计数；OutstandingBar 按 outstanding / memorized 画比例条；
    · Hinter 双击 = 重新算一遍并把详细一行写进提示区（这就是「状态栏更新」）。
  没有集合时显示 "No collection" 而不是假数字。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TStatBar = class(TForm)
    StatusPanel: TPanel;
    OutstandingBar: TPaintBox;
    MemorizedLabel: TPanel;
    OutstandingLabel: TPanel;
    Hinter: TPanel;
    procedure FormCreate(Sender: TObject);
    procedure HinterDblClick(Sender: TObject);
    procedure OutstandingBarPaint(Sender: TObject);
  private
    FMemorized: Integer;
    FOutstanding: Integer;
    FItems: Integer;
    FTopics: Integer;
    FLive: Integer;
    FRoot: string;
    FDetail: Boolean;
    FStatus: string;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    procedure RefreshStatus;
    function StatusText: string;
  end;

var
  StatBar: TStatBar;

implementation

uses
  smsettings, smcollection;

{$R *.lfm}

procedure TStatBar.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TStatBar.RefreshStatus;
var
  coll: TSMCollection;
  els: TSMElements;
  i, today_, total_, st, so: Integer;
begin
  FMemorized := 0;
  FOutstanding := 0;
  FItems := 0;
  FTopics := 0;
  FLive := 0;
  FRoot := CollectionRootFor(Self);
  if (FRoot = '') or (not DirectoryExists(FRoot)) then
  begin
    MemorizedLabel.Caption := 'No collection';
    OutstandingLabel.Caption := 'No collection';
    FStatus := 'RefreshStatus: no collection';
    LogLine('statbar: ' + FStatus);
    OutstandingBar.Invalidate;
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      MemorizedLabel.Caption := 'No collection';
      OutstandingLabel.Caption := 'No collection';
      FStatus := 'RefreshStatus: cannot load ' + FRoot;
      LogLine('statbar: ' + FStatus);
      Exit;
    end;
    if coll.StatsPair('itemmemorized', today_, total_) then
      FMemorized := total_;
    if coll.StatsPair('itemoutstanding', st, so) then
      FOutstanding := so;
    els := coll.Elements;
    for i := 0 to High(els) do
      if els[i].TitleId >= 0 then
      begin
        Inc(FLive);
        case els[i].ElementType of
          1: Inc(FItems);
          0: Inc(FTopics);
        end;
      end;
    FStatus := Format('collection %s: %d live element(s), %d item(s), %d topic(s), ' +
      'memorized %d, outstanding %d', [coll.Name, FLive, FItems, FTopics,
      FMemorized, FOutstanding]);
    MemorizedLabel.Caption := Format('Memorized: %d', [FMemorized]);
    OutstandingLabel.Caption := Format('Outstanding: %d', [FOutstanding]);
    Hinter.Caption := FStatus;
    LogLine('statbar: ' + FStatus);
  finally
    coll.Free;
  end;
  OutstandingBar.Invalidate;
end;

procedure TStatBar.FormCreate(Sender: TObject);
begin
  FDetail := True;
  RefreshStatus;
end;

procedure TStatBar.OutstandingBarPaint(Sender: TObject);
var
  c: TCanvas;
  w, h, greenW: Integer;
  r: TRect;
begin
  c := OutstandingBar.Canvas;
  w := OutstandingBar.Width;
  h := OutstandingBar.Height;
  c.Brush.Color := clBtnFace;
  c.FillRect(Rect(0, 0, w, h));
  r := Rect(0, 0, w, h);
  c.Brush.Style := bsClear;
  c.Pen.Color := clGray;
  c.Rectangle(r);
  if FMemorized > 0 then
  begin
    greenW := Round(w * EnsureRange((FMemorized - FOutstanding) / FMemorized, 0, 1));
    c.Brush.Style := bsSolid;
    c.Brush.Color := clGreen;
    c.FillRect(Rect(0, 1, greenW, h - 1));
    c.Brush.Color := clRed;
    c.FillRect(Rect(greenW, 1, w, h - 1));
  end
  else
  begin
    c.Brush.Style := bsSolid;
    c.Brush.Color := clSilver;
    c.FillRect(Rect(0, 1, w, h - 1));
  end;
  c.Brush.Style := bsClear;
  if FMemorized > 0 then
    c.TextOut(2, 2, Format('%d / %d', [FOutstanding, FMemorized]))
  else
    c.TextOut(2, 2, 'no stats');
end;

procedure TStatBar.HinterDblClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HinterDblClick');
    Exit;
  end;
  { 双击 = 重新从磁盘算一遍，并把详细行放进提示区 }
  RefreshStatus;
  FDetail := not FDetail;
  if FDetail then
    Hinter.Caption := FStatus
  else
    Hinter.Caption := Format('memorized %d | outstanding %d | elements %d ' +
      '(items %d / topics %d)', [FMemorized, FOutstanding, FLive, FItems, FTopics]);
  LogLine('statbar: HinterDblClick -> ' + Hinter.Caption);
  WiredAction(Sender, 'HinterDblClick');
end;

function TStatBar.StatusText: string;
begin
  Result := FStatus;
end;

initialization
  if GetClass('TStatBar') = nil then
    RegisterClass(TStatBar);

end.
"""

write_crlf("uMemForm.pas", U_MEMFORM)
write_crlf("uPasswordDlg.pas", U_PASSWORD)
write_crlf("uRepGraphDlg.pas", U_REPGRAPH)
write_crlf("uContributions.pas", U_CONTRIB)
write_crlf("uStatBar.pas", U_STATBAR)

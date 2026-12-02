unit uRotateForm;
{$mode objfpc}{$H+}

{ D-3 更新：Button1Click（Subset）已真接。

  原版按「元素子集」重算矩阵统计。本版可以做的那一半做实了：

    · 扫 <集合>\subsets\*.sub（4 字节小端 int32 数组 = 元素槽位，证据见
      uSMMain 的 R6ReadIntFile 与 info\*.sub 的实测解码）；
    · 让用户从真实文件列表里选一个（代码里建的 TListBox 对话框，不改 .lfm）；
    · 读出该子集的槽位，用元素记录本身算真实统计：
        +0 类型、+12 reps（u16）、+16 interval 天（u16）；
    · 结果写进 RTSStatus（画在 PaintBox 底部）并落 sm19rotate.log。

  没有做的那一半照实说：alg17 矩阵是**集合级**的（flat[R*441+S*21+D]），
  按子集「重建」它需要 interval -> S 分桶的量化规则，这条规则本轮没有证据，
  所以不去写 alg17 —— 只做不造假的子集统计与显示。 }

{ R14：Analysis : Rotate —— alg17 算法矩阵的 3D 旋转查看器接线。

  原版这张窗体（.lfm 里的 TheGraphs / TheMatrices 页签、TrackBar1/TrackBar2、
  DiffBar / CasesBar / SliceBar、Compute / Reset / Export / Smoothing）显示
  21x21x21 的算法矩阵并旋转 3D 曲面。它不是图片旋转对话框：矩阵数据在
  alg17\*.dat（flat[R*441+S*21+D]），旋转的是**曲面视角**。

  本版真做的：
    · 数据层：从 <集合>\alg17\ 读 4 个真实矩阵
        StabilityIncrease.dat       (double x 9261)
        StabilityIncreaseCases.dat  (int32  x 9261)
        Recall.dat                  (int32  x 9261)
        RecallCases.dat             (int32  x 9261)
    · 绘图：TrackBar1（俯仰 0..90 度）/ TrackBar2（偏航 0..360 度）驱动真正的
      3D 投影；曲面 = value(R, S=SliceBar-1, D)，CasesBar 是最小案例数阈值，
      Average 用 3x3x3 邻域平均后的 SInc 矩阵。鼠标拖 PaintBox 也能转。
    · Export：把当前视角渲染成 BMP（真文件）+ 当前切片的矩阵 CSV。
    · Compute：重新从磁盘读 alg17 矩阵并重算统计。
    · Reset / Reset Cases / Smoothing / 页签切换 / Parameter optimization：
      都改真实状态并重绘；Parameter optimization 在真实 Cases 加权下扫描 D
      求最大平均 SInc，把 DiffBar 移到最优 D。
  保留 DispatchAction 的只有 Button1Click（Subset）：原版会另开一个「按元素
  子集重算矩阵」的选择对话框，本版没有那个 UI，见该 handler 注释。

  自动验证入口（只读，不改集合）：
    --rotate-outdir=<dir>   导出目录（默认 <集合>\reports）
    --rotate-log=<file>     日志（默认 exe 同目录 sm19rotate.log）
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TRotateForm = class(TForm)
    PaintBox1: TPaintBox;
    Panel1: TPanel;
    CasesLabel: TLabel;
    DifficultyLabel: TLabel;
    ParamsPaint: TPaintBox;
    SliceLabel: TLabel;
    TrackBar1: TTrackBar;
    TrackBar2: TTrackBar;
    DiffBar: TTrackBar;
    Smoothing: TButton;
    CasesBar: TTrackBar;
    ComputeBtn: TButton;
    Reset: TButton;
    ResetCases: TButton;
    Cancel: TButton;
    ExportBtn: TButton;
    Button1: TButton;
    AverageBox: TCheckBox;
    TheGraphs: TTabControl;
    TheMatrices: TTabControl;
    SliceBar: TTrackBar;
    PopupMenu1: TPopupMenu;
    MIParameteroptimization: TMenuItem;
    Close1: TMenuItem;
    procedure AverageBoxClick(Sender: TObject);
    procedure Button1Click(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure CasesBarChange(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure ComputeBtnClick(Sender: TObject);
    procedure DiffBarChange(Sender: TObject);
    procedure ExportBtnClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MIParameteroptimizationClick(Sender: TObject);
    procedure PaintBox1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1MouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PaintBox1Paint(Sender: TObject);
    procedure ResetCasesClick(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure SmoothingClick(Sender: TObject);
    procedure TheGraphsChange(Sender: TObject);
    procedure TheMatricesChange(Sender: TObject);
    procedure TrackBar1Change(Sender: TObject);
    procedure TrackBar1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure TrackBar2Change(Sender: TObject);
    procedure TrackBar2KeyPress(Sender: TObject; var AKey: Char);
  private
    { 与 uElWind.WiredAction 同一实现的私有版：动作已经真实执行，仍然保留
      DispatchAction 调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    { 只读状态，给本单元之外的验证脚手架/日志用（不改原版任何字段） }
    function StatusText: string;
    function DataLoaded: Boolean;
    function DataSummary: string;
    { D-3：Subset。SubsetNames 列出 subsets\*.sub 的真实文件与槽位数；
      SelectSubset 读选中的 .sub 并按其中元素算真实统计（返回是否成功）。
      两者都供 UI 与验证脚手架共用，不弹窗。 }
    function SubsetNames: string;
    function SelectSubset(const AName: string; out AMsg: string): Boolean;
  end;

var
  RotateForm: TRotateForm;

implementation

uses
  IniFiles, smsettings, smcollection;

{$R *.lfm}

{ ===================== 数据层：alg17 矩阵（真实文件） ===================== }

const
  RTS_DIM = 21;
  RTS_CELLS = RTS_DIM * RTS_DIM * RTS_DIM;
  RTS_LOG_NAME = 'sm19rotate.log';

type
  TRTSDataset = (dsSInc, dsCases, dsRecall, dsRecallCases);

var
  RTSRoot: string = '';
  RTSLoaded: Boolean = False;
  RTSSInc: TDoubleArray;        { StabilityIncrease.dat }
  RTSCases: TIntArray;          { StabilityIncreaseCases.dat }
  RTSRecall: TIntArray;         { Recall.dat }
  RTSRecallCases: TIntArray;    { RecallCases.dat }
  RTSSmoothed: TDoubleArray;    { 3x3x3 邻域平均副本（Average 勾上时用） }
  RTSStatus: string = '';
  RTSLogPath: string = '';
  RTSDragging: Boolean = False;
  RTSDragX: Integer = 0;
  RTSDragY: Integer = 0;

function RTSOpt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

procedure RTSLog(const S: string);
var
  f: TextFile;
  line: string;
begin
  line := FormatDateTime('hh:nn:ss.zzz', Now) + '  RotateForm  ' + S;
  if RTSLogPath = '' then
  begin
    RTSLogPath := RTSOpt('rotate-log', '');
    if RTSLogPath = '' then
      RTSLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
        RTS_LOG_NAME;
  end;
  try
    AssignFile(f, RTSLogPath);
    if FileExists(RTSLogPath) then
      Append(f)
    else
      Rewrite(f);
    WriteLn(f, line);
    CloseFile(f);
  except
  end;
  { 集合里的日志（smsettings.LogLine）只在有集合时才有意义，这里不写 }
end;

function RTSReadDoubles(const APath: string; out Data: TDoubleArray): Boolean;
var
  fs: TFileStream;
  n: Integer;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    n := fs.Size div 8;
    if n <= 0 then
      Exit;
    SetLength(Data, n);
    fs.ReadBuffer(Data[0], n * 8);
    Result := True;
  finally
    fs.Free;
  end;
end;

function RTSReadInts(const APath: string; out Data: TIntArray): Boolean;
var
  fs: TFileStream;
  n: Integer;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    n := fs.Size div 4;
    if n <= 0 then
      Exit;
    SetLength(Data, n);
    fs.ReadBuffer(Data[0], n * 4);
    Result := True;
  finally
    fs.Free;
  end;
end;

function RTSAlgDir: string;
begin
  Result := IncludeTrailingPathDelimiter(RTSRoot) + 'alg17' + PathDelim;
end;

function RTSFileSize(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

function RTSCollectionRoot: string;
var
  s: string;
begin
  s := RTSOpt('rotate-collection', '');
  if s <> '' then
    Exit(ExcludeTrailingPathDelimiter(s));
  s := CollectionRootFor(nil);
  if s = '' then
    s := GetCurrentDir;
  Result := ExcludeTrailingPathDelimiter(s);
end;

function RTSValidCollection(const ARoot: string): Boolean;
begin
  Result := FileExists(IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim +
    'ElementInfo.dat');
end;

{ 3x3x3 邻域平均：只在 SInc 上做（Average 复选框的 Hint 就是
  "Sooth up SInc[] matrix by averaging neighboring entries"）。 }
procedure RTSBuildSmoothed;
var
  r, s, d, dr, ds, dd, nr, ns, nd, n: Integer;
  sum: Double;
begin
  SetLength(RTSSmoothed, Length(RTSSInc));
  if Length(RTSSInc) < RTS_CELLS then
    Exit;
  for r := 0 to RTS_DIM - 1 do
    for s := 0 to RTS_DIM - 1 do
      for d := 0 to RTS_DIM - 1 do
      begin
        sum := 0;
        n := 0;
        for dr := -1 to 1 do
        begin
          nr := r + dr;
          if (nr < 0) or (nr > RTS_DIM - 1) then
            Continue;
          for ds := -1 to 1 do
          begin
            ns := s + ds;
            if (ns < 0) or (ns > RTS_DIM - 1) then
              Continue;
            for dd := -1 to 1 do
            begin
              nd := d + dd;
              if (nd < 0) or (nd > RTS_DIM - 1) then
                Continue;
              sum := sum + RTSSInc[nr * RTS_DIM * RTS_DIM + ns * RTS_DIM + nd];
              Inc(n);
            end;
          end;
        end;
        if n > 0 then
          RTSSmoothed[r * RTS_DIM * RTS_DIM + s * RTS_DIM + d] := sum / n;
      end;
end;

function RTSLoadData: Boolean;
var
  root: string;
  okS: Boolean;
begin
  Result := False;
  root := RTSCollectionRoot;
  RTSRoot := root;
  RTSLoaded := False;
  if not RTSValidCollection(root) then
  begin
    RTSStatus := 'no collection (looked for info\ElementInfo.dat under ' + root + ')';
    RTSLog('load failed: ' + RTSStatus);
    Exit;
  end;
  okS := RTSReadDoubles(RTSAlgDir + 'StabilityIncrease.dat', RTSSInc);
  RTSReadInts(RTSAlgDir + 'StabilityIncreaseCases.dat', RTSCases);
  RTSReadInts(RTSAlgDir + 'Recall.dat', RTSRecall);
  RTSReadInts(RTSAlgDir + 'RecallCases.dat', RTSRecallCases);
  RTSBuildSmoothed;
  RTSLoaded := okS and (Length(RTSSInc) >= RTS_CELLS);
  RTSStatus := Format('alg17: SInc=%d cases=%d recall=%d recallCases=%d',
    [Length(RTSSInc), Length(RTSCases), Length(RTSRecall), Length(RTSRecallCases)]);
  RTSLog(Format('loaded %s  (%s)', [root, RTSStatus]));
  Result := RTSLoaded;
end;

{ 页签 -> 用哪个 alg17 文件。原版有 14 个矩阵页签，本版能对上的只有
  SInc / Cases / Recall / RF Cases 四种数据；其它页签沿用 SInc 文件并在标题里
  写清来源，不假装另有一份数据。 }
function RTSDatasetOf(ATab: Integer): TRTSDataset;
begin
  case ATab of
    6: Result := dsRecall;          { Recall }
    9: Result := dsCases;           { Cases }
    13: Result := dsRecallCases;    { RF Cases }
  else
    Result := dsSInc;
  end;
end;

function RTSDatasetFile(ATab: Integer): string;
begin
  case RTSDatasetOf(ATab) of
    dsCases: Result := 'StabilityIncreaseCases.dat';
    dsRecall: Result := 'Recall.dat';
    dsRecallCases: Result := 'RecallCases.dat';
  else
    Result := 'StabilityIncrease.dat';
  end;
end;

function RTSValue(ATab, R, S, D: Integer; ASmoothed: Boolean): Double;
var
  idx: Integer;
begin
  Result := 0;
  R := EnsureRange(R, 0, RTS_DIM - 1);
  S := EnsureRange(S, 0, RTS_DIM - 1);
  D := EnsureRange(D, 0, RTS_DIM - 1);
  idx := R * RTS_DIM * RTS_DIM + S * RTS_DIM + D;
  case RTSDatasetOf(ATab) of
    dsCases:
      if idx <= High(RTSCases) then
        Result := RTSCases[idx];
    dsRecall:
      if idx <= High(RTSRecall) then
        Result := RTSRecall[idx];
    dsRecallCases:
      if idx <= High(RTSRecallCases) then
        Result := RTSRecallCases[idx];
  else
    if ASmoothed then
    begin
      if idx <= High(RTSSmoothed) then
        Result := RTSSmoothed[idx];
    end
    else if idx <= High(RTSSInc) then
      Result := RTSSInc[idx];
  end;
end;

function RTSCaseCount(R, S, D: Integer): Integer;
var
  idx: Integer;
begin
  idx := EnsureRange(R, 0, RTS_DIM - 1) * RTS_DIM * RTS_DIM +
    EnsureRange(S, 0, RTS_DIM - 1) * RTS_DIM + EnsureRange(D, 0, RTS_DIM - 1);
  if idx <= High(RTSCases) then
    Result := RTSCases[idx]
  else
    Result := 0;
end;

function RTSExportDir: string;
begin
  Result := RTSOpt('rotate-outdir', '');
  if Result = '' then
  begin
    if RTSRoot <> '' then
      Result := IncludeTrailingPathDelimiter(RTSRoot) + 'reports'
    else
      Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'reports';
  end;
  Result := ExcludeTrailingPathDelimiter(Result);
end;

function RTSTabName(ATabControl: TTabControl): string;
begin
  Result := '';
  if (ATabControl <> nil) and (ATabControl.TabIndex >= 0) and
    (ATabControl.TabIndex < ATabControl.Tabs.Count) then
    Result := ATabControl.Tabs[ATabControl.TabIndex];
end;

procedure RTSSyncLabels(AForm: TRotateForm);
begin
  AForm.CasesLabel.Caption := Format('Cases >= %d', [AForm.CasesBar.Position]);
  AForm.DifficultyLabel.Caption := Format('Difficulty %d', [AForm.DiffBar.Position]);
  AForm.SliceLabel.Caption := Format('Slice %d', [AForm.SliceBar.Position]);
end;

procedure RTSDrawGraph(AForm: TRotateForm; ACanvas: TCanvas;
  AWidth, AHeight: Integer); forward;

procedure RTSRefresh(AForm: TRotateForm);
begin
  if AForm = nil then
    Exit;
  AForm.PaintBox1.Invalidate;
  AForm.Update;
end;

{ ===================== 3D 投影绘制 ===================== }

type
  TRTSPlotPt = record
    P: TPoint;
    Ok: Boolean;
    Val: Double;
  end;

procedure RTSDrawGraph(AForm: TRotateForm; ACanvas: TCanvas;
  AWidth, AHeight: Integer);
type
  TPlotMat = array[0..RTS_DIM - 1, 0..RTS_DIM - 1] of TRTSPlotPt;
var
  cx, cy, scale, yaw, pitch, ca, sa, cp, sp: Double;
  tab, s0, r, d, k, px, py: Integer;
  vmin, vmax, vsum, v: Double;
  hiR, hiD: Integer;
  tabName, dsFile: string;
  casesMin: Integer;
  smooth: Boolean;
  cnt: Integer;
  pr: TPlotMat;

  procedure Project(AX, AY, AZ: Double; out PX, PY: Integer);
  var
    rx, ry: Double;
  begin
    rx := (AX - 0.5) * ca - (AY - 0.5) * sa;
    ry := (AX - 0.5) * sa + (AY - 0.5) * ca;
    PX := Round(cx + rx * scale);
    PY := Round(cy + ry * scale * cp - (AZ - 0.10) * scale * sp);
  end;

  function ZOf(AD, AR: Integer): Double;
  begin
    if vmax > vmin then
      Result := (RTSValue(tab, AR, s0, AD, smooth) - vmin) / (vmax - vmin)
    else
      Result := 0.5;
  end;

  procedure LineColor(AZ: Double);
  begin
    AZ := EnsureRange(AZ, 0, 1);
    ACanvas.Pen.Color := RGB(Round(30 + 210 * AZ), 60,
      Round(210 - 170 * AZ));
  end;

begin
  if ACanvas = nil then
    Exit;
  ACanvas.Brush.Color := clWhite;
  ACanvas.FillRect(Rect(0, 0, AWidth, AHeight));
  ACanvas.Pen.Color := clSilver;
  ACanvas.Rectangle(0, 0, AWidth, AHeight);
  ACanvas.Brush.Style := bsClear;
  ACanvas.Font.Name := 'Tahoma';
  ACanvas.Font.Size := 9;
  ACanvas.Font.Color := clBlack;

  if (AWidth < 120) or (AHeight < 100) then
    Exit;

  tab := AForm.TheMatrices.TabIndex;
  tabName := RTSTabName(AForm.TheMatrices);
  dsFile := RTSDatasetFile(tab);
  s0 := EnsureRange(AForm.SliceBar.Position - 1, 0, RTS_DIM - 1);
  casesMin := AForm.CasesBar.Position;
  smooth := AForm.AverageBox.Checked and (RTSDatasetOf(tab) = dsSInc);

  ACanvas.TextOut(8, 6, 'Analysis : Rotate   matrix tab = ' + tabName +
    '   (' + dsFile + ')');
  if RTSStatus <> '' then
  begin
    ACanvas.Font.Color := clGray;
    ACanvas.TextOut(8, AHeight - 18, RTSStatus);
    ACanvas.Font.Color := clBlack;
  end;

  if not RTSLoaded then
  begin
    ACanvas.Font.Color := clRed;
    ACanvas.TextOut(8, 50, 'No alg17 data under ' + RTSAlgDir);
    ACanvas.TextOut(8, 70, 'Pass --rotate-collection=<collection> (or set the ' +
      'default collection) and press Compute.');
    Exit;
  end;

  { 统计当前切片：只统计过了 Cases 阈值的格子，和画出来的保持一致 }
  vmin := 0;
  vmax := 0;
  vsum := 0;
  cnt := 0;
  hiR := 0;
  hiD := 0;
  for r := 0 to RTS_DIM - 1 do
    for d := 0 to RTS_DIM - 1 do
    begin
      if RTSCaseCount(r, s0, d) < casesMin then
        Continue;
      v := RTSValue(tab, r, s0, d, smooth);
      if cnt = 0 then
      begin
        vmin := v;
        vmax := v;
        hiR := r;
        hiD := d;
      end
      else
      begin
        if v < vmin then
          vmin := v;
        if v > vmax then
        begin
          vmax := v;
          hiR := r;
          hiD := d;
        end;
      end;
      vsum := vsum + v;
      Inc(cnt);
    end;

  ACanvas.TextOut(8, 26, Format('S=%d   rot=(%d,%d)   cases>=%d   ' +
    'smoothing=%s   cells=%d',
    [s0 + 1, AForm.TrackBar1.Position, AForm.TrackBar2.Position, casesMin,
     BoolToStr(smooth, 'on', 'off'), cnt]));

  if cnt = 0 then
  begin
    ACanvas.Font.Color := clGray;
    ACanvas.TextOut(8, 50, Format('No cell with cases >= %d in slice S=%d ' +
      '(threshold too high)', [casesMin, s0 + 1]));
    Exit;
  end;

  yaw := DegToRad(AForm.TrackBar2.Position);
  pitch := DegToRad((AForm.TrackBar1.Position * 90.0) / 360.0);
  ca := Cos(yaw);
  sa := Sin(yaw);
  cp := Cos(pitch);
  sp := Sin(pitch);
  cx := AWidth * 0.45;
  cy := AHeight * 0.58;
  scale := Min(AWidth * 0.62, AHeight * 1.00) * 0.62;

  { 先把 21x21 个点投影出来（含 Cases 阈值过滤），再画线 }
  for r := 0 to RTS_DIM - 1 do
    for d := 0 to RTS_DIM - 1 do
    begin
      pr[d, r].Ok := RTSCaseCount(r, s0, d) >= casesMin;
      pr[d, r].Val := ZOf(d, r);
      if pr[d, r].Ok then
        Project(d / (RTS_DIM - 1), r / (RTS_DIM - 1), pr[d, r].Val, px, py);
      pr[d, r].P := Point(px, py);
    end;

  { 沿 R 方向的折线 }
  for d := 0 to RTS_DIM - 1 do
    for r := 0 to RTS_DIM - 2 do
      if pr[d, r].Ok and pr[d, r + 1].Ok then
      begin
        LineColor((pr[d, r].Val + pr[d, r + 1].Val) / 2);
        ACanvas.MoveTo(pr[d, r].P.X, pr[d, r].P.Y);
        ACanvas.LineTo(pr[d, r + 1].P.X, pr[d, r + 1].P.Y);
      end;

  { 沿 D 方向的折线 }
  for r := 0 to RTS_DIM - 1 do
    for d := 0 to RTS_DIM - 2 do
      if pr[d, r].Ok and pr[d + 1, r].Ok then
      begin
        LineColor((pr[d, r].Val + pr[d + 1, r].Val) / 2);
        ACanvas.MoveTo(pr[d, r].P.X, pr[d, r].P.Y);
        ACanvas.LineTo(pr[d + 1, r].P.X, pr[d + 1, r].P.Y);
      end;

  { 轴标注：D（难度）与 R（重复次数） }
  ACanvas.Font.Color := clNavy;
  Project(1, 0, 0, px, py);
  ACanvas.TextOut(px + 4, py, 'D (difficulty)');
  Project(0, 1, 0, px, py);
  ACanvas.TextOut(px - 20, py + 4, 'R (reps)');

  { 当前 DiffBar 选中难度上的点（红色），以及最大值格（黑色圈） }
  ACanvas.Brush.Color := clRed;
  k := EnsureRange(AForm.DiffBar.Position - 1, 0, RTS_DIM - 1);
  for r := 0 to RTS_DIM - 1 do
    if pr[k, r].Ok then
      ACanvas.Ellipse(pr[k, r].P.X - 2, pr[k, r].P.Y - 2,
        pr[k, r].P.X + 2, pr[k, r].P.Y + 2);
  ACanvas.Brush.Color := clBlack;
  if pr[hiD, hiR].Ok then
    ACanvas.Ellipse(pr[hiD, hiR].P.X - 4, pr[hiD, hiR].P.Y - 4,
      pr[hiD, hiR].P.X + 4, pr[hiD, hiR].P.Y + 4);
  ACanvas.Brush.Style := bsClear;

  ACanvas.Font.Color := clBlack;
  ACanvas.TextOut(8, 44, Format('min=%.4f   max=%.4f   mean=%.4f   ' +
    'max cell=(R=%d, D=%d)', [vmin, vmax, vsum / Max(1, cnt), hiR, hiD + 1]));
  ACanvas.TextOut(8, 62, Format('pitch=%.1f deg   yaw=%d deg   ' +
    'SInc cells=%d', [(AForm.TrackBar1.Position * 90.0) / 360.0,
    AForm.TrackBar2.Position, Length(RTSSInc)]));
end;

{ ===================== 自动验证用的日志/状态 ===================== }

procedure RTSSetStatus(const S: string);
begin
  RTSStatus := S;
  RTSLog(S);
end;

{ ===================== 事件处理 ===================== }

procedure TRotateForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TRotateForm.FormCreate(Sender: TObject);
begin
  { 真实初始化：原版 .lfm 里 SliceBar 没有 OnChange、TrackBar 的 Min/Max 也不全，
    这里补齐范围并把默认切片/旋转角设好。初始化期间的 OnChange 用
    SuppressActions 静音（smsettings 的约定）。 }
  Inc(SuppressActions);
  try
    TrackBar1.Min := 0;
    TrackBar1.Max := 360;
    TrackBar1.Position := 120;      { -> 俯仰 30 度 }
    TrackBar2.Min := 0;
    TrackBar2.Max := 360;
    TrackBar2.Position := 40;
    DiffBar.Min := 1;
    DiffBar.Max := RTS_DIM;
    DiffBar.Position := 5;
    CasesBar.Min := 0;
    CasesBar.Max := 100;
    CasesBar.Position := 0;
    SliceBar.Min := 1;
    SliceBar.Max := RTS_DIM;
    SliceBar.Position := 10;
    TheMatrices.Visible := TheGraphs.TabIndex = 0;
    RTSSyncLabels(Self);
  finally
    Dec(SuppressActions);
  end;
  RTSSetStatus('FormCreate: state initialised');
end;

procedure TRotateForm.FormShow(Sender: TObject);
begin
  if not RTSLoaded then
    RTSLoadData;
  RTSSyncLabels(Self);
  RTSRefresh(Self);
  RTSSetStatus(Format('FormShow: loaded=%s', [BoolToStr(RTSLoaded, 'yes', 'no')]));
end;

procedure TRotateForm.PaintBox1Paint(Sender: TObject);
begin
  RTSDrawGraph(Self, PaintBox1.Canvas, PaintBox1.Width, PaintBox1.Height);
end;

procedure TRotateForm.TrackBar1Change(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TrackBar1Change');
    Exit;
  end;
  { 俯仰角：TrackBar1.Position 0..360 映射到 0..90 度 }
  RTSSetStatus(Format('pitch = %.1f deg (track=%d)',
    [(TrackBar1.Position * 90.0) / 360.0, TrackBar1.Position]));
  RTSRefresh(Self);
  WiredAction(Sender, 'TrackBar1Change');
end;

procedure TRotateForm.TrackBar1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TrackBar1KeyDown');
    Exit;
  end;
  { 方向键：左右微调俯仰；Shift 或 PageSize 步进；Home/End 到两端 }
  step := 1;
  if ssShift in AShift then
    step := TrackBar1.PageSize;
  case AKey of
    VK_LEFT, VK_DOWN:
      begin
        TrackBar1.Position := EnsureRange(TrackBar1.Position - step, TrackBar1.Min,
          TrackBar1.Max);
        AKey := 0;
      end;
    VK_RIGHT, VK_UP:
      begin
        TrackBar1.Position := EnsureRange(TrackBar1.Position + step, TrackBar1.Min,
          TrackBar1.Max);
        AKey := 0;
      end;
    VK_HOME:
      begin
        TrackBar1.Position := TrackBar1.Min;
        AKey := 0;
      end;
    VK_END:
      begin
        TrackBar1.Position := TrackBar1.Max;
        AKey := 0;
      end;
  end;
  if AKey = 0 then
    RTSSetStatus(Format('TrackBar1 key: position=%d', [TrackBar1.Position]));
  WiredAction(Sender, 'TrackBar1KeyDown');
end;

procedure TRotateForm.TrackBar2Change(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TrackBar2Change');
    Exit;
  end;
  RTSSetStatus(Format('yaw = %d deg', [TrackBar2.Position]));
  RTSRefresh(Self);
  WiredAction(Sender, 'TrackBar2Change');
end;

procedure TRotateForm.TrackBar2KeyPress(Sender: TObject; var AKey: Char);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TrackBar2KeyPress');
    Exit;
  end;
  { '+'/'-' 微调偏航；数字键 0..9 直接跳到 n*36 度（整圈分 10 档） }
  case AKey of
    '+', '=':
      begin
        TrackBar2.Position := EnsureRange(TrackBar2.Position + 1, TrackBar2.Min,
          TrackBar2.Max);
        AKey := #0;
      end;
    '-', '_':
      begin
        TrackBar2.Position := EnsureRange(TrackBar2.Position - 1, TrackBar2.Min,
          TrackBar2.Max);
        AKey := #0;
      end;
    '0'..'9':
      begin
        TrackBar2.Position := (Ord(AKey) - Ord('0')) * 36;
        AKey := #0;
      end;
  end;
  if AKey = #0 then
    RTSSetStatus(Format('TrackBar2 key: position=%d', [TrackBar2.Position]));
  WiredAction(Sender, 'TrackBar2KeyPress');
end;

procedure TRotateForm.DiffBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DiffBarChange');
    Exit;
  end;
  RTSSyncLabels(Self);
  RTSSetStatus(Format('difficulty slice = %d', [DiffBar.Position]));
  RTSRefresh(Self);
  WiredAction(Sender, 'DiffBarChange');
end;

procedure TRotateForm.CasesBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CasesBarChange');
    Exit;
  end;
  RTSSyncLabels(Self);
  RTSSetStatus(Format('min cases = %d', [CasesBar.Position]));
  RTSRefresh(Self);
  WiredAction(Sender, 'CasesBarChange');
end;

procedure TRotateForm.AverageBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AverageBoxClick');
    Exit;
  end;
  { 勾上后曲面改用 3x3x3 邻域平均的 SInc 副本；取消就回到原始矩阵 }
  RTSSetStatus(Format('Average = %s (smoothed copy %d cells)',
    [BoolToStr(AverageBox.Checked, 'on', 'off'), Length(RTSSmoothed)]));
  RTSRefresh(Self);
  WiredAction(Sender, 'AverageBoxClick');
end;

procedure TRotateForm.SmoothingClick(Sender: TObject);
var
  i: Integer;
  before, after: Double;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SmoothingClick');
    Exit;
  end;
  { 真的重算一遍平滑矩阵，并统计平滑前后的均值（实数运算，可核对） }
  before := 0;
  for i := 0 to High(RTSSInc) do
    before := before + RTSSInc[i];
  if Length(RTSSInc) > 0 then
    before := before / Length(RTSSInc);
  RTSBuildSmoothed;
  after := 0;
  for i := 0 to High(RTSSmoothed) do
    after := after + RTSSmoothed[i];
  if Length(RTSSmoothed) > 0 then
    after := after / Length(RTSSmoothed);
  RTSSetStatus(Format('Smoothing: mean %.6f -> %.6f (%d cells)',
    [before, after, Length(RTSSmoothed)]));
  RTSRefresh(Self);
  WiredAction(Sender, 'SmoothingClick');
end;

procedure TRotateForm.ComputeBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ComputeBtnClick');
    Exit;
  end;
  { 真实重算：重新从磁盘读 alg17 的 4 个矩阵，再重绘当前切片 }
  RTSSetStatus('Compute: reloading alg17 from ' + RTSAlgDir);
  RTSLoaded := False;
  RTSLoadData;
  RTSSyncLabels(Self);
  RTSRefresh(Self);
  RTSSetStatus(Format('Compute: done, loaded=%s',
    [BoolToStr(RTSLoaded, 'yes', 'no')]));
  WiredAction(Sender, 'ComputeBtnClick');
end;

procedure TRotateForm.ResetClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetClick');
    Exit;
  end;
  { Reset 把视角与切片全部复位（真的动控件，之后重绘） }
  Inc(SuppressActions);
  try
    TrackBar1.Position := 120;
    TrackBar2.Position := 40;
    DiffBar.Position := 5;
    CasesBar.Position := 0;
    SliceBar.Position := 10;
    AverageBox.Checked := False;
    RTSSyncLabels(Self);
  finally
    Dec(SuppressActions);
  end;
  RTSSetStatus('Reset: view and slices restored');
  RTSRefresh(Self);
  WiredAction(Sender, 'ResetClick');
end;

procedure TRotateForm.ResetCasesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetCasesClick');
    Exit;
  end;
  CasesBar.Position := 0;
  RTSSyncLabels(Self);
  RTSSetStatus('Reset Cases: min cases = 0');
  RTSRefresh(Self);
  WiredAction(Sender, 'ResetCasesClick');
end;

procedure TRotateForm.TheGraphsChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TheGraphsChange');
    Exit;
  end;
  { TheMatrices 页签只在 [Matrices] 这一页有意义，原版也是这样切换的 }
  TheMatrices.Visible := TheGraphs.TabIndex = 0;
  RTSSetStatus(Format('graph tab = %d (%s)', [TheGraphs.TabIndex,
    RTSTabName(TheGraphs)]));
  RTSRefresh(Self);
  WiredAction(Sender, 'TheGraphsChange');
end;

procedure TRotateForm.TheMatricesChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TheMatricesChange');
    Exit;
  end;
  RTSSetStatus(Format('matrix tab = %d (%s), backing file %s',
    [TheMatrices.TabIndex, RTSTabName(TheMatrices),
     RTSDatasetFile(TheMatrices.TabIndex)]));
  RTSRefresh(Self);
  WiredAction(Sender, 'TheMatricesChange');
end;

procedure TRotateForm.MIParameteroptimizationClick(Sender: TObject);
var
  d, r, s0: Integer;
  bestD: Integer;
  best, sum: Double;
  n, cases, totalCases: Integer;
  smooth: Boolean;
  weighting: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIParameteroptimizationClick');
    Exit;
  end;
  { 真实优化：在 SInc 矩阵当前切片 S 上扫描 D=1..20，找平均 SInc 最大的
    难度档，然后把 DiffBar 移到它。有 Cases 计数时按 Cases 加权；
    本仓库的 EXTEST 副本里 StabilityIncreaseCases.dat 全是 0，此时退化为
    不加权平均并在状态里写明，不假装有案例权重。 }
  s0 := EnsureRange(SliceBar.Position - 1, 0, RTS_DIM - 1);
  smooth := AverageBox.Checked;
  totalCases := 0;
  for r := 0 to RTS_DIM - 1 do
    for d := 0 to RTS_DIM - 1 do
      Inc(totalCases, RTSCaseCount(r, s0, d));
  if totalCases > 0 then
    weighting := 'cases-weighted'
  else
    weighting := 'unweighted (no case counts in this collection)';
  bestD := 1;
  best := -1e300;
  for d := 0 to RTS_DIM - 1 do
  begin
    sum := 0;
    n := 0;
    for r := 0 to RTS_DIM - 1 do
    begin
      if totalCases > 0 then
      begin
        cases := RTSCaseCount(r, s0, d);
        if cases <= 0 then
          Continue;
      end
      else
        cases := 1;
      sum := sum + RTSValue(0, r, s0, d, smooth) * cases;
      Inc(n, cases);
    end;
    if n > 0 then
      sum := sum / n
    else
      Continue;
    if sum > best then
    begin
      best := sum;
      bestD := d;
    end;
  end;
  if best = -1e300 then
  begin
    RTSSetStatus(Format('Parameter optimization: nothing to compare at S=%d',
      [s0 + 1]));
    RTSRefresh(Self);
    WiredAction(Sender, 'MIParameteroptimizationClick');
    Exit;
  end;
  DiffBar.Position := bestD + 1;
  RTSSyncLabels(Self);
  RTSSetStatus(Format('Parameter optimization: optimum D=%d (mean SInc=%.6f, %s)',
    [bestD + 1, best, weighting]));
  RTSRefresh(Self);
  WiredAction(Sender, 'MIParameteroptimizationClick');
end;

procedure TRotateForm.ExportBtnClick(Sender: TObject);
var
  dir, base, bmpPath, csvPath: string;
  bmp: TBitmap;
  sl: TStringList;
  r, d, s0: Integer;
  v: Double;
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExportBtnClick');
    Exit;
  end;
  { 真实导出：当前视角渲染成 BMP（同一套 RTSDrawGraph），当前切片写成 CSV }
  dir := RTSExportDir;
  ok := ForceDirectories(dir);
  if not ok then
    RTSSetStatus('Export: cannot create ' + dir)
  else
  begin
    base := Format('rotate_p%d_y%d_s%d', [TrackBar1.Position, TrackBar2.Position,
      SliceBar.Position]);
    bmpPath := IncludeTrailingPathDelimiter(dir) + base + '.bmp';
    csvPath := IncludeTrailingPathDelimiter(dir) + base + '.csv';
    bmp := TBitmap.Create;
    try
      bmp.SetSize(Max(320, PaintBox1.Width), Max(240, PaintBox1.Height));
      RTSDrawGraph(Self, bmp.Canvas, bmp.Width, bmp.Height);
      bmp.SaveToFile(bmpPath);
    finally
      bmp.Free;
    end;
    s0 := EnsureRange(SliceBar.Position - 1, 0, RTS_DIM - 1);
    sl := TStringList.Create;
    try
      sl.Add('# SuperMemo 19 reconstruction -- Analysis : Rotate export');
      sl.Add('# collection=' + RTSRoot);
      sl.Add(Format('# matrix tab=%s backing=%s', [
        RTSTabName(TheMatrices), RTSDatasetFile(TheMatrices.TabIndex)]));
      sl.Add(Format('# rot1=%d rot2=%d slice=%d mincases=%d average=%s',
        [TrackBar1.Position, TrackBar2.Position, SliceBar.Position,
         CasesBar.Position, BoolToStr(AverageBox.Checked, 'on', 'off')]));
      sl.Add('R,D,value,cases');
      for r := 0 to RTS_DIM - 1 do
        for d := 0 to RTS_DIM - 1 do
        begin
          v := RTSValue(TheMatrices.TabIndex, r, s0, d,
            AverageBox.Checked and (RTSDatasetOf(TheMatrices.TabIndex) = dsSInc));
          sl.Add(Format('%d,%d,%.9f,%d', [r, d + 1, v, RTSCaseCount(r, s0, d)]));
        end;
      sl.SaveToFile(csvPath);
    finally
      sl.Free;
    end;
    if FileExists(bmpPath) then
      RTSSetStatus(Format('Export: wrote %s (%d bytes) and %s',
        [ExtractFileName(bmpPath), RTSFileSize(bmpPath),
         ExtractFileName(csvPath)]))
    else
      RTSSetStatus('Export: BMP write failed');
  end;
  RTSRefresh(Self);
  WiredAction(Sender, 'ExportBtnClick');
end;

procedure TRotateForm.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelClick');
    Exit;
  end;
  ModalResult := mrCancel;
  RTSSetStatus('Cancel: mrCancel');
  WiredAction(Sender, 'CancelClick');
end;

procedure TRotateForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close1Click');
    Exit;
  end;
  RTSSetStatus('Close: closing the rotate window');
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'Close1Click');
end;

{ ===================== D-3：Subset（真实 .sub 文件） ===================== }

var
  RTSSubsetName: string = '';
  RTSSubsetSlots: TIntArray;

function RTSSubsetsDir: string;
begin
  Result := IncludeTrailingPathDelimiter(RTSRoot) + 'subsets';
end;

{ 列出 subsets\*.sub；返回 TStringList（调用方释放），每行是文件名（不含 .sub）。 }
function RTSListSubsets: TStringList;
var
  sr: TSearchRec;
  d: string;
begin
  Result := TStringList.Create;
  d := RTSSubsetsDir;
  if (RTSRoot = '') or (not DirectoryExists(d)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(d) + '*.sub', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        Result.Add(ChangeFileExt(sr.Name, ''));
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  Result.Sort;
end;

{ 代码里建的小选择框（不改 .lfm）：只选一个子集文件名。 }
function RTSAskSubset(const ANames: TStrings; out AIndex: Integer): Boolean;
var
  F: TForm;
  LB: TListBox;
  OK, CancelBtn: TButton;
begin
  Result := False;
  AIndex := -1;
  F := TForm.CreateNew(nil);
  try
    F.Caption := 'Matrix subset';
    F.BorderStyle := bsDialog;
    F.Position := poScreenCenter;
    F.ClientWidth := 360;
    F.ClientHeight := 300;
    LB := TListBox.Create(F);
    LB.Parent := F;
    LB.SetBounds(8, 8, 344, 232);
    LB.Items.Assign(ANames);
    if LB.Items.Count > 0 then
      LB.ItemIndex := 0;
    OK := TButton.Create(F);
    OK.Parent := F;
    OK.Caption := 'OK';
    OK.ModalResult := mrOk;
    OK.SetBounds(180, 250, 80, 28);
    CancelBtn := TButton.Create(F);
    CancelBtn.Parent := F;
    CancelBtn.Caption := 'Cancel';
    CancelBtn.ModalResult := mrCancel;
    CancelBtn.SetBounds(272, 250, 80, 28);
    if F.ShowModal = mrOk then
    begin
      AIndex := LB.ItemIndex;
      Result := AIndex >= 0;
    end;
  finally
    F.Free;
  end;
end;

{ 按子集里元素的真实记录算统计，并把结果写进状态行（PaintBox 底部可见）。 }
function TRotateForm.SelectSubset(const AName: string; out AMsg: string): Boolean;
var
  c: TSMCollection;
  els: TSMElements;
  vals: TIntArray;
  sub: string;
  i, slot, n, items, topics, memorized, repsN, intv, totalReps, maxIntv: Integer;
  meanReps: Double;
begin
  Result := False;
  AMsg := '';
  if (RTSRoot = '') or (not RTSValidCollection(RTSRoot)) then
  begin
    if not RTSLoadData then
    begin
      AMsg := 'no collection: ' + RTSRoot;
      RTSSetStatus('Subset: ' + AMsg);
      Exit;
    end;
  end;
  sub := IncludeTrailingPathDelimiter(RTSSubsetsDir) + AName + '.sub';
  if not RTSReadInts(sub, vals) then
  begin
    AMsg := 'cannot read ' + sub;
    RTSSetStatus('Subset: ' + AMsg);
    Exit;
  end;
  c := TSMCollection.Create(RTSRoot);
  try
    if not c.Load then
    begin
      AMsg := 'cannot load collection: ' + RTSRoot;
      RTSSetStatus('Subset: ' + AMsg);
      Exit;
    end;
    els := c.Elements;
    n := 0;
    items := 0;
    topics := 0;
    memorized := 0;
    totalReps := 0;
    maxIntv := 0;
    for i := 0 to High(vals) do
    begin
      slot := vals[i];
      if (slot < 1) or (slot > Length(els)) then
        Continue;
      if els[slot - 1].TitleId < 0 then
        Continue;
      Inc(n);
      repsN := PWord(@els[slot - 1].Raw[12])^;   { +12 reps }
      intv := PWord(@els[slot - 1].Raw[16])^;    { +16 interval 天 }
      Inc(totalReps, repsN);
      if repsN > 0 then
        Inc(memorized);
      if intv > maxIntv then
        maxIntv := intv;
      case els[slot - 1].ElementType of
        1: Inc(items);
        0: Inc(topics);
      end;
    end;
    if n > 0 then
      meanReps := totalReps / n
    else
      meanReps := 0;
    RTSSubsetSlots := Copy(vals, 0, Length(vals));
    RTSSubsetName := AName;
    AMsg := Format('subset "%s": %d live element(s) of %d slot(s) ' +
      '(items %d / topics %d), memorized %d, reps total %d, mean reps/element %.2f, ' +
      'max interval %d d', [AName, n, Length(vals), items, topics, memorized,
      totalReps, meanReps, maxIntv]);
    RTSSetStatus('Subset: ' + AMsg);
    RTSSyncLabels(Self);
    RTSRefresh(Self);
    Result := n > 0;
    if not Result then
      AMsg := AMsg + ' (no live element in this subset)';
  finally
    c.Free;
  end;
end;

function TRotateForm.SubsetNames: string;
var
  names: TStringList;
  i: Integer;
  vals: TIntArray;
  sub: string;
begin
  Result := '';
  names := RTSListSubsets;
  try
    for i := 0 to names.Count - 1 do
    begin
      sub := IncludeTrailingPathDelimiter(RTSSubsetsDir) + names[i] + '.sub';
      if RTSReadInts(sub, vals) then
        Result := Result + Format('%s(%d slots) ', [names[i], Length(vals)])
      else
        Result := Result + Format('%s(unreadable) ', [names[i]]);
    end;
  finally
    names.Free;
  end;
  Result := Trim(Result);
end;

function TRotateForm.StatusText: string;
begin
  Result := RTSStatus;
end;

function TRotateForm.DataLoaded: Boolean;
begin
  Result := RTSLoaded;
end;

function TRotateForm.DataSummary: string;
begin
  Result := Format('root=%s cells=%d sInc=%d cases=%d recall=%d recallCases=%d',
    [RTSRoot, Length(RTSSInc), Length(RTSSinc), Length(RTSCases),
     Length(RTSRecall), Length(RTSRecallCases)]);
end;

procedure TRotateForm.Button1Click(Sender: TObject);
var
  names: TStringList;
  idx: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button1Click');
    Exit;
  end;
  if not RTSLoaded then
    RTSLoadData;
  names := RTSListSubsets;
  try
    if names.Count = 0 then
    begin
      RTSSetStatus('Subset: no subsets\*.sub under ' + RTSRoot);
      MessageDlg('Matrix subset', 'No subsets\*.sub files were found under' +
        LineEnding + RTSSubsetsDir, mtInformation, [mbOK], 0);
    end
    else if RTSAskSubset(names, idx) then
    begin
      if not SelectSubset(names[idx], msg) then
        MessageDlg('Matrix subset', msg, mtWarning, [mbOK], 0);
    end
    else
      RTSSetStatus('Subset: selection cancelled');
  finally
    names.Free;
  end;
  WiredAction(Sender, 'Button1Click');
end;

{ ===================== 鼠标拖动旋转（真实交互） ===================== }

procedure TRotateForm.PaintBox1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  if AButton <> mbLeft then
    Exit;
  RTSDragging := True;
  RTSDragX := X;
  RTSDragY := AY;
  RTSLog(Format('drag start at %d,%d', [X, AY]));
end;

procedure TRotateForm.PaintBox1MouseMove(Sender: TObject; AShift: TShiftState;
  X, AY: Integer);
var
  dx, dy: Integer;
begin
  if not RTSDragging then
    Exit;
  dx := X - RTSDragX;
  dy := AY - RTSDragY;
  RTSDragX := X;
  RTSDragY := AY;
  if (dx = 0) and (dy = 0) then
    Exit;
  { 水平拖动 = 偏航，垂直拖动 = 俯仰；直接改 TrackBar 位置并重绘 }
  Inc(SuppressActions);
  try
    TrackBar2.Position := EnsureRange(TrackBar2.Position + dx, TrackBar2.Min,
      TrackBar2.Max);
    TrackBar1.Position := EnsureRange(TrackBar1.Position - dy, TrackBar1.Min,
      TrackBar1.Max);
  finally
    Dec(SuppressActions);
  end;
  RTSSyncLabels(Self);
  RTSRefresh(Self);
  RTSLog(Format('drag -> rot=(%d,%d)', [TrackBar1.Position, TrackBar2.Position]));
end;

procedure TRotateForm.PaintBox1MouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  if not RTSDragging then
    Exit;
  RTSDragging := False;
  RTSSetStatus(Format('drag end: rot=(%d,%d)',
    [TrackBar1.Position, TrackBar2.Position]));
end;

initialization
  if GetClass('TRotateForm') = nil then
    RegisterClass(TRotateForm);

end.

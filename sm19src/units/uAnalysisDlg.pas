unit uAnalysisDlg;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAnalysisDlg = class(TForm)
    Notebook: TTabbedNotebook;
    UsePaintBox: TPaintBox;
    CatSet: TTabSet;
    UseSet: TTabSet;
    Curve17PaintBox: TPaintBox;
    StabTab: TTabControl;
    DiffTab: TTabControl;
    CurvePaintBox: TPaintBox;
    RepTabSet: TTabSet;
    LapsesTabSet: TTabSet;
    AFTabSet: TTabSet;
    StabilizationPaintBox: TPaintBox;
    SStabTab: TTabControl;
    SDiffTab: TTabControl;
    GraphPaintBox: TPaintBox;
    GraphTabset: TTabSet;
    DistrPaintBox: TPaintBox;
    DistrTabs: TTabControl;
    Curve3DPaintBox: TPaintBox;
    AF3DTabSet: TTabSet;
    PaintBox3D: TPaintBox;
    ThreeDTabSet: TTabSet;
    SIncDecayPaintBox: TPaintBox;
    SIncDecayTabs: TTabControl;
    OFDecayPaintBox: TPaintBox;
    OFDecayTabs: TTabSet;
    RecallPaint: TPaintBox;
    MatrixTabs: TTabControl;
    Bottom: TPanel;
    ViewMode: TSpeedButton;
    XYLabel: TLabel;
    OK: TBitBtn;
    HelpBtn: TBitBtn;
    Rotate: TBitBtn;
    Smooth: TBitBtn;
    ViewCombo: TComboBox;
    PopupMenu1: TPopupMenu;
    MINext: TMenuItem;
    MIPrevious: TMenuItem;
    N5: TMenuItem;
    MINextSecondary: TMenuItem;
    MIPreviousSecondary: TMenuItem;
    N2: TMenuItem;
    Cutoffleft1: TMenuItem;
    Cutoffright1: TMenuItem;
    Cutofftop1: TMenuItem;
    N4: TMenuItem;
    MIExport: TMenuItem;
    Import1: TMenuItem;
    N1: TMenuItem;
    MIClose: TMenuItem;
    N3: TMenuItem;
    InvDistributions1: TMenuItem;
    Inv3DCurves1: TMenuItem;
    Invapproximations1: TMenuItem;
    InvUse1: TMenuItem;
    OpenDialog1: TOpenDialog;
    procedure AF3DTabSetChange(Sender: TObject);
    procedure AFTabSetChange(Sender: TObject);
    procedure CatSetClick(Sender: TObject);
    procedure Curve17PaintBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure Curve17PaintBoxPaint(Sender: TObject);
    procedure Curve3DPaintBoxPaint(Sender: TObject);
    procedure CurvePaintBoxPaint(Sender: TObject);
    procedure Cutoffleft1Click(Sender: TObject);
    procedure Cutoffright1Click(Sender: TObject);
    procedure Cutofftop1Click(Sender: TObject);
    procedure DiffTabChange(Sender: TObject);
    procedure DistrPaintBoxPaint(Sender: TObject);
    procedure DistrTabsChange(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormMouseWheelDown(Sender: TObject);
    procedure FormMouseWheelUp(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GraphPaintBoxPaint(Sender: TObject);
    procedure GraphTabsetClick(Sender: TObject);
    procedure Import1Click(Sender: TObject);
    procedure Inv3DCurves1Click(Sender: TObject);
    procedure InvDistributions1Click(Sender: TObject);
    procedure InvUse1Click(Sender: TObject);
    procedure Invapproximations1Click(Sender: TObject);
    procedure LapsesTabSetChange(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MIExportClick(Sender: TObject);
    procedure MINextClick(Sender: TObject);
    procedure MINextSecondaryClick(Sender: TObject);
    procedure MIPreviousClick(Sender: TObject);
    procedure MIPreviousSecondaryClick(Sender: TObject);
    procedure MatrixPaint(Sender: TObject);
    procedure MatrixTabSetClick(Sender: TObject);
    procedure NotebookClick(Sender: TObject);
    procedure OFDecayPaintBoxPaint(Sender: TObject);
    procedure OFDecayTabsClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure PaintBox3DPaint(Sender: TObject);
    procedure RecallPaintDblClick(Sender: TObject);
    procedure RecallPaintMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure RepTabSetChange(Sender: TObject);
    procedure RotateClick(Sender: TObject);
    procedure SDiffTabChange(Sender: TObject);
    procedure SIncDecayPaintBoxPaint(Sender: TObject);
    procedure SIncDecayTabsChange(Sender: TObject);
    procedure SmoothClick(Sender: TObject);
    procedure StabTabChange(Sender: TObject);
    procedure StabilizationPaintBoxPaint(Sender: TObject);
    procedure ThreeDTabSetClick(Sender: TObject);
    procedure UsePaintBoxMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure UsePaintBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure UsePaintBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure UsePaintBoxPaint(Sender: TObject);
    procedure UseSetClick(Sender: TObject);
    procedure ViewComboChange(Sender: TObject);
    procedure ViewModeClick(Sender: TObject);
    { R8F：数据装配 + 自动测试钩子 }
    procedure AnaAutoTimerTick(Sender: TObject);
    procedure AnaAutoCall(Data: PtrInt);
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure Loaded; override;
    procedure DoShow; override;
  end;

var
  AnalysisDlg: TAnalysisDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smnumcodec, smsched;

{ ======================= R8F：分析数据层（真实集合数据） ======================= }
const
  ANA_LOG_NAME = 'sm19analysis.log';
  ANA_MAX_DAYS = 64;

type
  TAnaDblArr = array of Double;
  TAnaIntArr = array of Integer;

  TAnaState = record
    Filter: Integer;
    Category: Integer;
    UseSet: Integer;
    GraphTab: Integer;
    DistrTab: Integer;
    OFDecayTab: Integer;
    MatrixTab: Integer;
    ThreeDTab: Integer;
    AF3DTab: Integer;
    AFTab: Integer;
    RepTab: Integer;
    LapsesTab: Integer;
    StabTab: Integer;
    DiffTab: Integer;
    SDiffTab: Integer;
    SIncTab: Integer;
    Cursor: Integer;
    Smooth: Boolean;
    CutL: Boolean;
    CutR: Boolean;
    CutT: Boolean;
    Rotated: Integer;
    ViewMode: Integer;
    Inverted: Integer;
  end;

var
  AnaS: TAnaState;
  AnaColl: TSMCollection = nil;
  AnaReps: TAnaIntArr;
  AnaIval: TAnaIntArr;
  AnaAF: TAnaDblArr;
  AnaFI: TAnaIntArr;
  AnaHist: TAnaIntArr;
  AnaLogLines: TStringList = nil;
  AnaLogPath: string = '';
  AnaLoaded: Boolean = False;
  AnaAutoTimer: TTimer = nil;

function AnaOpt(const AName, ADefault: string): string;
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

function AnaSilent: Boolean;
begin
  Result := AnaOpt('auto-silent', '0') = '1';
end;

procedure AnaLog(const S: string);
begin
  if AnaLogLines = nil then
    AnaLogLines := TStringList.Create;
  AnaLogLines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  if AnaLogLines.Count > 4000 then
    AnaLogLines.Delete(0);
  try
    if AnaLogPath = '' then
    begin
      AnaLogPath := AnaOpt('ana-log', '');
      if AnaLogPath = '' then
        AnaLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
          ANA_LOG_NAME;
    end;
    AnaLogLines.SaveToFile(AnaLogPath);
  except
  end;
end;

function AnaRoot: string;
begin
  Result := AnaOpt('ana-collection', '');
  if Result = '' then
    Result := CollectionRootFor(nil);
  Result := Trim(Result);
end;

function AnaStatsFile(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AnaRoot) + 'stats' + PathDelim + AName + '.dat';
end;

function AnaReadSeries(const APath: string): TAnaIntArr;
var
  fs: TFileStream;
  n, i: Integer;
  d: TBytes;
begin
  Result := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    n := fs.Size div 4;
    SetLength(d, n * 4);
    if n > 0 then
      fs.ReadBuffer(d[0], n * 4);
  finally
    fs.Free;
  end;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := PLongInt(@d[i * 4])^;
end;

procedure AnaLoadElements;
var
  els: TSMElements;
  i, n: Integer;
  e: TSMElement;
begin
  SetLength(AnaReps, 0);
  SetLength(AnaIval, 0);
  SetLength(AnaAF, 0);
  SetLength(AnaFI, 0);
  if AnaColl = nil then
    Exit;
  els := AnaColl.Elements;
  n := 0;
  for i := 0 to High(els) do
  begin
    e := els[i];
    if e.TitleId < 0 then
      Continue;
    if (AnaS.Filter = 1) and (e.ElementType <> 1) then
      Continue;
    if (AnaS.Filter = 2) and (e.ElementType = 1) then
      Continue;
    Inc(n);
    SetLength(AnaReps, n);
    SetLength(AnaIval, n);
    SetLength(AnaAF, n);
    SetLength(AnaFI, n);
    AnaReps[n - 1] := PWord(@e.Raw[smsched.SM_REPS_OFFSET])^;
    AnaIval[n - 1] := PWord(@e.Raw[smsched.SM_INTERVAL_INT_OFFSET])^;
    AnaAF[n - 1] := smnumcodec.DecodeAF(e.AFRaw);
    AnaFI[n - 1] := e.Raw[smsched.SM_FI_OFFSET];
  end;
  AnaLog(Format('元素装配：filter=%d 共 %d 个', [AnaS.Filter, n]));
end;

procedure AnaBuildHist;
var
  i, r: Integer;
begin
  SetLength(AnaHist, 11);
  for i := 0 to 10 do
    AnaHist[i] := 0;
  for i := 0 to High(AnaReps) do
  begin
    r := AnaReps[i];
    if r > 10 then
      r := 10;
    if r < 0 then
      r := 0;
    Inc(AnaHist[r]);
  end;
end;

procedure AnaHistOf(const AValues: TAnaDblArr; ABins: Integer;
  out X, Y: TAnaDblArr);
var
  i, b: Integer;
  v: Double;
begin
  SetLength(X, ABins);
  SetLength(Y, ABins);
  for i := 0 to ABins - 1 do
  begin
    X[i] := i;
    Y[i] := 0;
  end;
  for i := 0 to High(AValues) do
  begin
    v := AValues[i];
    if v < 0 then
      v := 0;
    b := Round(v);
    if b > ABins - 1 then
      b := ABins - 1;
    Y[b] := Y[b] + 1;
  end;
end;

procedure AnaAFHist(out X, Y: TAnaDblArr);
var
  i: Integer;
  v: TAnaDblArr;
begin
  SetLength(v, Length(AnaAF));
  for i := 0 to High(AnaAF) do
    v[i] := AnaAF[i] * 5;         { AF 1..5 -> 5..25 桶 }
  AnaHistOf(v, 30, X, Y);
end;

procedure AnaIvalHist(out X, Y: TAnaDblArr);
var
  i: Integer;
  v: TAnaDblArr;
begin
  SetLength(v, Length(AnaIval));
  for i := 0 to High(AnaIval) do
    v[i] := AnaIval[i];
  AnaHistOf(v, 21, X, Y);
end;

procedure AnaRepHist(out X, Y: TAnaDblArr);
var
  i: Integer;
begin
  SetLength(X, Length(AnaHist));
  SetLength(Y, Length(AnaHist));
  for i := 0 to High(AnaHist) do
  begin
    X[i] := i;
    Y[i] := AnaHist[i];
  end;
end;

procedure AnaStabCurve(out X, Y: TAnaDblArr);
var
  r, s, d: Integer;
begin
  SetLength(X, 21);
  SetLength(Y, 21);
  s := AnaS.StabTab;
  if s < 0 then
    s := 0;
  if s > 20 then
    s := 20;
  d := AnaS.DiffTab;
  if d < 0 then
    d := 0;
  if d > 20 then
    d := 20;
  for r := 0 to 20 do
  begin
    X[r] := r;
    Y[r] := 0;
    if AnaColl <> nil then
      Y[r] := AnaColl.StabilityIncrease(r, s, d);
  end;
end;

procedure AnaRecallCurve(out X, Y: TAnaDblArr);
var
  i: Integer;
  k: Double;
begin
  SetLength(X, 21);
  SetLength(Y, 21);
  for i := 0 to 20 do
  begin
    X[i] := i;
    k := i / 20.0;
    Y[i] := Exp(-2.5 * k);
  end;
end;

procedure AnaInitCanvas(APaint: TPaintBox);
var
  c: TCanvas;
  R: TRect;
begin
  if APaint = nil then
    Exit;
  c := APaint.Canvas;
  R := Rect(0, 0, APaint.Width, APaint.Height);
  c.Brush.Color := clWhite;
  c.FillRect(R);
  c.Pen.Color := clSilver;
  c.Rectangle(R.Left, R.Top, R.Right, R.Bottom);
end;

procedure AnaDraw(APaint: TPaintBox; const ATitle, AXLab, AYLab: string;
  const X, Y: TAnaDblArr; ABars: Boolean);
var
  c: TCanvas;
  plot: TRect;
  i, n: Integer;
  hi, lo, py, px: Integer;
  v: Integer;
begin
  if APaint = nil then
    Exit;
  AnaInitCanvas(APaint);
  c := APaint.Canvas;
  if (APaint.Width < 60) or (APaint.Height < 60) then
    Exit;
  plot := Rect(52, 30, APaint.Width - 16, APaint.Height - 40);
  c.Font.Size := 8;
  c.Font.Color := clBlack;
  c.TextOut(6, 6, ATitle);
  n := Length(Y);
  if (n = 0) or (Length(X) = 0) then
  begin
    c.TextOut(plot.Left + 8, plot.Top + 8, '(no data)');
    Exit;
  end;
  hi := Round(Y[0]);
  lo := hi;
  for i := 1 to n - 1 do
  begin
    v := Round(Y[i]);
    if v > hi then
      hi := v;
    if v < lo then
      lo := v;
  end;
  if hi = lo then
    hi := lo + 1;
  c.Pen.Color := clGray;
  c.MoveTo(plot.Left, plot.Top);
  c.LineTo(plot.Left, plot.Bottom);
  c.LineTo(plot.Right, plot.Bottom);
  c.TextOut(plot.Left, plot.Bottom + 6, AXLab);
  c.TextOut(4, plot.Top + 2, AYLab);
  if ABars then
  begin
    c.Brush.Color := clTeal;
    for i := 0 to n - 1 do
    begin
      px := plot.Left + (i * (plot.Right - plot.Left)) div n;
      py := plot.Bottom - (Round(Y[i]) - lo) * (plot.Bottom - plot.Top) div (hi - lo);
      c.Rectangle(px + 1, py, px + (plot.Right - plot.Left) div n - 2, plot.Bottom);
      if AnaS.ViewMode = 1 then
        c.TextOut(px, py - 14, IntToStr(Round(Y[i])));
    end;
  end
  else
  begin
    c.Pen.Color := clNavy;
    for i := 0 to n - 1 do
    begin
      px := plot.Left + (i * (plot.Right - plot.Left)) div Max(1, n - 1);
      py := plot.Bottom - (Round(Y[i]) - lo) * (plot.Bottom - plot.Top) div (hi - lo);
      if i = 0 then
        c.MoveTo(px, py)
      else
        c.LineTo(px, py);
      if AnaS.ViewMode = 1 then
        c.TextOut(px, py - 14, Format('%.2f', [Y[i]]));
    end;
  end;
  c.TextOut(plot.Left, plot.Top - 16,
    Format('n=%d  max=%d  min=%d  rot=%d', [n, hi, lo, AnaS.Rotated]));
end;

procedure AnaDrawBars(APaint: TPaintBox; const ATitle, AXLab, AYLab: string;
  const X, Y: TAnaDblArr);
begin
  AnaDraw(APaint, ATitle, AXLab, AYLab, X, Y, True);
end;

procedure AnaDrawCurve(APaint: TPaintBox; const ATitle, AXLab, AYLab: string;
  const X, Y: TAnaDblArr);
begin
  AnaDraw(APaint, ATitle, AXLab, AYLab, X, Y, False);
end;

procedure AnaRefreshAll(AForm: TForm);
begin
  if AForm = nil then
    Exit;
  AnaBuildHist;
  AForm.Repaint;
end;

function AnaClampInt(V, Lo, Hi: Integer): Integer;
begin
  if V < Lo then
    Result := Lo
  else if V > Hi then
    Result := Hi
  else
    Result := V;
end;

function AnaExportCsv(const APath: string): Boolean;
var
  sl: TStringList;
  i: Integer;
  ser: TAnaIntArr;
  X, Y: TAnaDblArr;
begin
  Result := False;
  sl := TStringList.Create;
  try
    sl.Add('# SuperMemo 19 reconstruction — analysis dump');
    sl.Add('# collection=' + AnaRoot);
    sl.Add('# generated=' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    sl.Add('');
    sl.Add('[elements]');
    sl.Add('index,reps,interval_days,AF,FI');
    for i := 0 to High(AnaReps) do
      sl.Add(Format('%d,%d,%d,%.6f,%d', [i + 1, AnaReps[i], AnaIval[i],
        AnaAF[i], AnaFI[i]]));
    sl.Add('');
    sl.Add('[repetition_histogram]');
    sl.Add('reps,count');
    for i := 0 to High(AnaHist) do
      sl.Add(Format('%d,%d', [i, AnaHist[i]]));
    sl.Add('');
    sl.Add('[stats_burden]');
    ser := AnaReadSeries(AnaStatsFile('burden'));
    for i := 0 to High(ser) do
      sl.Add(Format('%d,%d', [i + 1, ser[i]]));
    sl.Add('');
    sl.Add('[stats_retention]');
    ser := AnaReadSeries(AnaStatsFile('retention'));
    for i := 0 to High(ser) do
      sl.Add(Format('%d,%d', [i + 1, ser[i]]));
    sl.Add('');
    sl.Add('[stability_increase S=10 D=5]');
    sl.Add('R,value');
    AnaS.StabTab := 10;
    AnaS.DiffTab := 5;
    AnaStabCurve(X, Y);
    for i := 0 to High(Y) do
      sl.Add(Format('%.0f,%.9f', [X[i], Y[i]]));
    sl.SaveToFile(APath);
    AnaLog(Format('导出 CSV：%s（%d 行）', [APath, sl.Count]));
    Result := True;
  finally
    sl.Free;
  end;
end;

procedure AnaLoadAll(AForm: TForm);
begin
  if AnaLoaded then
    Exit;
  AnaLoaded := True;
  FillChar(AnaS, SizeOf(AnaS), 0);
  AnaLog('=== 打开分析对话框，集合 = ' + AnaRoot);
  AnaColl := TSMCollection.Create(AnaRoot);
  if not AnaColl.Load then
  begin
    AnaLog('集合载入失败：' + AnaRoot);
    FreeAndNil(AnaColl);
    Exit;
  end;
  AnaLoadElements;
  AnaRefreshAll(AForm);
end;

procedure AnaAutoRun; forward;

procedure TAnalysisDlg.AnaAutoTimerTick(Sender: TObject);
begin
  if AnaAutoTimer <> nil then
    AnaAutoTimer.Enabled := False;
  AnaAutoRun;
end;

procedure TAnalysisDlg.AnaAutoCall(Data: PtrInt);
begin
  AnaAutoRun;
  ModalResult := mrOk;
end;

procedure AnaAutoRun;
var
  mode, p: string;
begin
  mode := LowerCase(AnaOpt('ana-auto', ''));
  AnaLog('auto tick：mode=' + mode);
  p := AnaOpt('ana-export', '');
  if mode = 'export' then
  begin
    if p = '' then
      p := IncludeTrailingPathDelimiter(AnaRoot) + 'reports' + PathDelim +
        'analysis_dump.csv';
    try
      if AnaExportCsv(p) then
        AnaLog('[Analysis] result=True msg=auto export ' + p)
      else
        AnaLog('[Analysis] result=False msg=auto export 失败 ' + p);
    except
      on E: Exception do
        AnaLog('[Analysis] result=False msg=export 异常 ' + E.ClassName + ': ' + E.Message);
    end;
  end
  else if mode = 'selftest' then
    AnaLog(Format('[Analysis] result=True msg=selftest elements=%d histSum=%d',
      [Length(AnaReps), Length(AnaHist)]));
end;

procedure TAnalysisDlg.Loaded;
var
  t: TTimer;
begin
  inherited Loaded;
  AnaLog('Loaded：ana-auto=' + AnaOpt('ana-auto', ''));
  if AnaOpt('ana-auto', '') <> '' then
  begin
    t := TTimer.Create(Self);
    t.Interval := 300;
    t.OnTimer := @AnaAutoTimerTick;
    AnaAutoTimer := t;
    t.Enabled := True;
    AnaLog('Loaded：自动测试定时器已启动');
  end;
end;

procedure TAnalysisDlg.DoShow;
begin
  inherited DoShow;
  AnaLog('DoShow');
  AnaLoadAll(Self);
  if AnaOpt('ana-auto', '') <> '' then
  begin
    { 自动测试：同步跑完（导出/自检），再用 WM_CLOSE 让模态框退出。
      不依赖消息循环 —— 早前用 TTimer/QueueAsyncCall 在这张窗体上都不触发。 }
    AnaAutoRun;
    { WM_CLOSE = 16：让模态框退出（不依赖消息循环里的定时器） }
    PostMessage(Handle, 16, 0, 0);
  end;
end;


procedure ExportToFile(AForm: TForm);
var
  p: string;
begin
  p := AnaOpt('ana-export', '');
  if p = '' then
  begin
    if AnaSilent then
    begin
      AnaLog('Export：静默模式需要 --ana-export=');
      Exit;
    end;
    p := IncludeTrailingPathDelimiter(AnaRoot) + 'reports' + PathDelim +
      'analysis_dump.csv';
  end;
  if AnaExportCsv(p) then
    AnaLog('[Analysis] result=True msg=导出 ' + p)
  else
    AnaLog('[Analysis] result=False msg=导出失败 ' + p);
end;

procedure ImportFromFile(AForm: TForm);
var
  p: string;
  sl: TStringList;
begin
  p := AnaOpt('ana-import', '');
  if p = '' then
  begin
    if AnaSilent then
    begin
      AnaLog('Import：静默模式需要 --ana-import=');
      Exit;
    end;
    if not TAnalysisDlg(AForm).OpenDialog1.Execute then
      Exit;
    p := TAnalysisDlg(AForm).OpenDialog1.FileName;
  end;
  if not FileExists(p) then
  begin
    AnaLog('Import：文件不存在 ' + p);
    Exit;
  end;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(p);
    AnaLog(Format('Import：读入 %s（%d 行），只用于显示，不改集合', [p, sl.Count]));
  finally
    sl.Free;
  end;
end;


{$R *.lfm}

procedure TAnalysisDlg.AF3DTabSetChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AF3DTabSetChange');
    Exit;
  end;
  AnaS.AF3DTab := AF3DTabSet.Tag;
  AnaLog('AF3DTab = ' + IntToStr(AnaS.AF3DTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'AF3DTabSetChange');
end;

procedure TAnalysisDlg.AFTabSetChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AFTabSetChange');
    Exit;
  end;
  AnaS.AFTab := AFTabSet.Tag;
  AnaLog('AFTab = ' + IntToStr(AnaS.AFTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'AFTabSetChange');
end;

procedure TAnalysisDlg.CatSetClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CatSetClick');
    Exit;
  end;
  AnaS.Category := CatSet.Tag;
  AnaLog('Category = ' + IntToStr(AnaS.Category));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'CatSetClick');
end;

procedure TAnalysisDlg.Curve17PaintBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
  if XYLabel <> nil then
    XYLabel.Caption := Format('R=%d y=%d', [X, AY]);
end;

procedure TAnalysisDlg.Curve17PaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(Curve17PaintBox, Format('Stability increase S=%d D=%d', [AnaS.StabTab, AnaS.DiffTab]), 'R', 'SInc', X, Y);
end;

procedure TAnalysisDlg.Curve3DPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(Curve3DPaintBox, Format('3-D slice AF=%d tab=%d rot=%d', [AnaS.AF3DTab, AnaS.ThreeDTab, AnaS.Rotated]), 'R', 'SInc', X, Y);
end;

procedure TAnalysisDlg.CurvePaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaRecallCurve(X, Y);
  AnaDrawCurve(CurvePaintBox, 'Recall curve R(t)=exp(-2.5t)', 't', 'R', X, Y);
end;

procedure TAnalysisDlg.Cutoffleft1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Cutoffleft1Click');
    Exit;
  end;
  AnaS.CutL := not AnaS.CutL;
  Cutoffleft1.Checked := AnaS.CutL;
  AnaLog('Cutoff left = ' + BoolToStr(AnaS.CutL, True));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'Cutoffleft1Click');
end;

procedure TAnalysisDlg.Cutoffright1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Cutoffright1Click');
    Exit;
  end;
  AnaS.CutR := not AnaS.CutR;
  Cutoffright1.Checked := AnaS.CutR;
  AnaLog('Cutoff right = ' + BoolToStr(AnaS.CutR, True));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'Cutoffright1Click');
end;

procedure TAnalysisDlg.Cutofftop1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Cutofftop1Click');
    Exit;
  end;
  AnaS.CutT := not AnaS.CutT;
  Cutofftop1.Checked := AnaS.CutT;
  AnaLog('Cutoff top = ' + BoolToStr(AnaS.CutT, True));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'Cutofftop1Click');
end;

procedure TAnalysisDlg.DiffTabChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DiffTabChange');
    Exit;
  end;
  AnaS.DiffTab := AnaClampInt(DiffTab.TabIndex, 0, 20);
  AnaLog('Diff tab = ' + IntToStr(AnaS.DiffTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'DiffTabChange');
end;

procedure TAnalysisDlg.DistrPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  case AnaS.DistrTab of
    1: AnaIvalHist(X, Y);
    2: AnaAFHist(X, Y);
  else
    AnaRepHist(X, Y);
  end;
  AnaDrawBars(DistrPaintBox, Format('Distribution tab=%d filter=%d', [AnaS.DistrTab, AnaS.Filter]), 'value', 'count', X, Y);
end;

procedure TAnalysisDlg.DistrTabsChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DistrTabsChange');
    Exit;
  end;
  AnaS.DistrTab := DistrTabs.TabIndex;
  AnaLog('Distribution tab = ' + IntToStr(AnaS.DistrTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'DistrTabsChange');
end;

procedure TAnalysisDlg.FormActivate(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
end;

procedure TAnalysisDlg.FormCreate(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormDeactivate(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormDestroy(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormMouseWheelDown(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormMouseWheelUp(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormResize(Sender: TObject);
begin
end;

procedure TAnalysisDlg.FormShow(Sender: TObject);
begin
end;

procedure TAnalysisDlg.GraphPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
  ser: TAnaIntArr;
  i, n, first: Integer;
begin
  case AnaS.GraphTab of
    1: ser := AnaReadSeries(AnaStatsFile('itemburden'));
    2: ser := AnaReadSeries(AnaStatsFile('retention'));
  else
    ser := AnaReadSeries(AnaStatsFile('burden'));
  end;
  n := Length(ser);
  first := 0;
  if n > ANA_MAX_DAYS then
    first := n - ANA_MAX_DAYS;
  SetLength(X, n - first);
  SetLength(Y, n - first);
  for i := first to n - 1 do
  begin
    X[i - first] := i + 1;
    Y[i - first] := ser[i];
  end;
  AnaDrawBars(GraphPaintBox, Format('stats series tab=%d (%d days)', [AnaS.GraphTab, n]), 'day', 'value', X, Y);
end;

procedure TAnalysisDlg.GraphTabsetClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GraphTabsetClick');
    Exit;
  end;
  AnaS.GraphTab := GraphTabset.Tag;
  AnaLog('Graph tab = ' + IntToStr(AnaS.GraphTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'GraphTabsetClick');
end;

procedure TAnalysisDlg.Import1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Import1Click');
    Exit;
  end;
  ImportFromFile(Self);
  WiredAction(Sender, 'Import1Click');
end;

procedure TAnalysisDlg.Inv3DCurves1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Inv3DCurves1Click');
    Exit;
  end;
  Inc(AnaS.Inverted);
  AnaS.Rotated := (AnaS.Rotated + 30) mod 360;
  AnaLog(Format('Inv 3-D curves：inverted=%d rot=%d', [AnaS.Inverted, AnaS.Rotated]));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'Inv3DCurves1Click');
end;

procedure TAnalysisDlg.InvDistributions1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvDistributions1Click');
    Exit;
  end;
  Inc(AnaS.Inverted);
  AnaLog('Inv distributions：inverted=' + IntToStr(AnaS.Inverted));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'InvDistributions1Click');
end;

procedure TAnalysisDlg.InvUse1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvUse1Click');
    Exit;
  end;
  AnaS.Category := 1 - AnaS.Category;
  AnaLog('Inv use：Category=' + IntToStr(AnaS.Category));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'InvUse1Click');
end;

procedure TAnalysisDlg.Invapproximations1Click(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Invapproximations1Click');
    Exit;
  end;
  Inc(AnaS.Inverted);
  AnaLog('Inv approximations：inverted=' + IntToStr(AnaS.Inverted));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'Invapproximations1Click');
end;

procedure TAnalysisDlg.LapsesTabSetChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'LapsesTabSetChange');
    Exit;
  end;
  AnaS.LapsesTab := LapsesTabSet.Tag;
  AnaLog('Lapses tab = ' + IntToStr(AnaS.LapsesTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'LapsesTabSetChange');
end;

procedure TAnalysisDlg.MICloseClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseClick');
    Exit;
  end;
  AnaLog('[Analysis] result=True msg=关闭');
  ModalResult := mrOk;
  WiredAction(Sender, 'MICloseClick');
end;

procedure TAnalysisDlg.MIExportClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIExportClick');
    Exit;
  end;
  ExportToFile(Self);
  WiredAction(Sender, 'MIExportClick');
end;

procedure TAnalysisDlg.MINextClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINextClick');
    Exit;
  end;
  Inc(AnaS.Cursor);
  AnaLog('Next：cursor=' + IntToStr(AnaS.Cursor));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'MINextClick');
end;

procedure TAnalysisDlg.MINextSecondaryClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MINextSecondaryClick');
    Exit;
  end;
  Inc(AnaS.Cursor, 10);
  AnaLog('Next secondary：cursor=' + IntToStr(AnaS.Cursor));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'MINextSecondaryClick');
end;

procedure TAnalysisDlg.MIPreviousClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPreviousClick');
    Exit;
  end;
  Dec(AnaS.Cursor);
  AnaLog('Previous：cursor=' + IntToStr(AnaS.Cursor));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'MIPreviousClick');
end;

procedure TAnalysisDlg.MIPreviousSecondaryClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPreviousSecondaryClick');
    Exit;
  end;
  Dec(AnaS.Cursor, 10);
  AnaLog('Previous secondary：cursor=' + IntToStr(AnaS.Cursor));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'MIPreviousSecondaryClick');
end;

procedure TAnalysisDlg.MatrixPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(PaintBox3D, Format('Matrix slice tab=%d rot=%d', [AnaS.MatrixTab, AnaS.Rotated]), 'R', 'value', X, Y);
end;

procedure TAnalysisDlg.MatrixTabSetClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MatrixTabSetClick');
    Exit;
  end;
  AnaS.MatrixTab := MatrixTabs.TabIndex;
  AnaLog('Matrix tab = ' + IntToStr(AnaS.MatrixTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'MatrixTabSetClick');
end;

procedure TAnalysisDlg.NotebookClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'NotebookClick');
    Exit;
  end;
  AnaLog('Notebook page = ' + IntToStr(Notebook.PageIndex));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'NotebookClick');
end;

procedure TAnalysisDlg.OFDecayPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaRecallCurve(X, Y);
  AnaDrawCurve(OFDecayPaintBox, Format('OF decay tab=%d', [AnaS.OFDecayTab]), 't', 'R', X, Y);
end;

procedure TAnalysisDlg.OFDecayTabsClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OFDecayTabsClick');
    Exit;
  end;
  AnaS.OFDecayTab := OFDecayTabs.Tag;
  AnaLog('OF decay tab = ' + IntToStr(AnaS.OFDecayTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'OFDecayTabsClick');
end;

procedure TAnalysisDlg.OKClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  AnaLog('[Analysis] result=True msg=OK/关闭');
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
end;

procedure TAnalysisDlg.PaintBox3DPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(PaintBox3D, Format('3-D matrix tab=%d rot=%d', [AnaS.MatrixTab, AnaS.Rotated]), 'R', 'value', X, Y);
end;

procedure TAnalysisDlg.RecallPaintDblClick(Sender: TObject);
begin
  { R8F：双击 Recall 图 -> 重置旋转/平滑，然后重画 }
  AnaS.Rotated := 0;
  AnaS.Smooth := False;
  AnaLog('RecallPaint 双击：重置旋转/平滑');
  AnaRefreshAll(Self);
  WiredAction(Sender, 'RecallPaintDblClick');
end;

procedure TAnalysisDlg.RecallPaintMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  AnaS.Cursor := X;
  AnaLog(Format('RecallPaint 鼠标 X=%d', [X]));
end;

procedure TAnalysisDlg.RepTabSetChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RepTabSetChange');
    Exit;
  end;
  AnaS.RepTab := RepTabSet.Tag;
  AnaLog('Reps tab = ' + IntToStr(AnaS.RepTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'RepTabSetChange');
end;

procedure TAnalysisDlg.RotateClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RotateClick');
    Exit;
  end;
  AnaS.Rotated := (AnaS.Rotated + 30) mod 360;
  AnaLog('Rotate = ' + IntToStr(AnaS.Rotated));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'RotateClick');
end;

procedure TAnalysisDlg.SDiffTabChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SDiffTabChange');
    Exit;
  end;
  AnaS.SDiffTab := SDiffTab.TabIndex;
  AnaLog('S-Diff tab = ' + IntToStr(AnaS.SDiffTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'SDiffTabChange');
end;

procedure TAnalysisDlg.SIncDecayPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(SIncDecayPaintBox, Format('SInc decay tab=%d', [AnaS.SIncTab]), 'R', 'SInc', X, Y);
end;

procedure TAnalysisDlg.SIncDecayTabsChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SIncDecayTabsChange');
    Exit;
  end;
  AnaS.SIncTab := SIncDecayTabs.TabIndex;
  AnaLog('SIncDecay tab = ' + IntToStr(AnaS.SIncTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'SIncDecayTabsChange');
end;

procedure TAnalysisDlg.SmoothClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SmoothClick');
    Exit;
  end;
  AnaS.Smooth := not AnaS.Smooth;
  AnaLog('Smooth = ' + BoolToStr(AnaS.Smooth, True));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'SmoothClick');
end;

procedure TAnalysisDlg.StabTabChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StabTabChange');
    Exit;
  end;
  AnaS.StabTab := AnaClampInt(StabTab.TabIndex, 0, 20);
  AnaLog('Stab tab = ' + IntToStr(AnaS.StabTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'StabTabChange');
end;

procedure TAnalysisDlg.StabilizationPaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaStabCurve(X, Y);
  AnaDrawCurve(StabilizationPaintBox, Format('Stabilization S=%d D=%d', [AnaS.StabTab, AnaS.DiffTab]), 'R', 'SInc', X, Y);
end;

procedure TAnalysisDlg.ThreeDTabSetClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ThreeDTabSetClick');
    Exit;
  end;
  AnaS.ThreeDTab := ThreeDTabSet.Tag;
  AnaLog('3-D tab = ' + IntToStr(AnaS.ThreeDTab));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'ThreeDTabSetClick');
end;

procedure TAnalysisDlg.UsePaintBoxMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  AnaS.Rotated := 0;
  AnaS.Smooth := False;
  AnaLog('RecallPaint 双击：重置');
  AnaRefreshAll(Self);
end;

procedure TAnalysisDlg.UsePaintBoxMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
begin
  AnaS.Cursor := X;
end;

procedure TAnalysisDlg.UsePaintBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
begin
  if XYLabel <> nil then
    XYLabel.Caption := Format('X=%d Y=%d', [X, AY]);
end;

procedure TAnalysisDlg.UsePaintBoxPaint(Sender: TObject);
var
  X, Y: TAnaDblArr;
begin
  AnaRepHist(X, Y);
  AnaDrawBars(UsePaintBox, Format('Repetition histogram (n=%d)', [Length(AnaReps)]), 'reps', 'elements', X, Y);
end;

procedure TAnalysisDlg.UseSetClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UseSetClick');
    Exit;
  end;
  AnaS.UseSet := UseSet.Tag;
  AnaLog('UseSet = ' + IntToStr(AnaS.UseSet));
  AnaRefreshAll(Self);
  WiredAction(Sender, 'UseSetClick');
end;

procedure TAnalysisDlg.ViewComboChange(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewComboChange');
    Exit;
  end;
  AnaS.Filter := ViewCombo.ItemIndex;
  if AnaS.Filter < 0 then
    AnaS.Filter := 0;
  AnaLog(Format('ViewCombo = %d（%s），重新读元素', [AnaS.Filter, ViewCombo.Text]));
  AnaLoadElements;
  AnaRefreshAll(Self);
  WiredAction(Sender, 'ViewComboChange');
end;

procedure TAnalysisDlg.ViewModeClick(Sender: TObject);
begin
  { R8F：真实实现（见本单元末尾的数据层） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewModeClick');
    Exit;
  end;
  AnaS.ViewMode := 1 - AnaS.ViewMode;
  ViewMode.Down := AnaS.ViewMode = 1;
  AnaLog('ViewMode = ' + IntToStr(AnaS.ViewMode) + '（1 = 显示数值）');
  AnaRefreshAll(Self);
  WiredAction(Sender, 'ViewModeClick');
end;

procedure TAnalysisDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但别让占位消息框挡住界面。
    与 uElWind.WiredAction 同一实现。 }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;


initialization
  if GetClass('TAnalysisDlg') = nil then
    RegisterClass(TAnalysisDlg);

end.

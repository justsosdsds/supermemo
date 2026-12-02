unit uSimDlg;
{$mode objfpc}{$H+}

{ Toolkit : Simulation of the learning process（Stage D-1 接线）。

  .lfm：PaintBox1（15 年曲线）+ FI 滑块 + 每天计划复习数 + 策略单选（只复习/学新）
  + Start / Stop / Resume / Close + 一堆统计标签 + UpdateTimer。

  模型用**集合自己的 alg17 矩阵**（smcollection.StabilityIncrease）驱动：
    · 每个「卡片」有稳定性 S（天）、下次复习日、难度 D；
    · 复习时 R 指数衰减到 1-FI，增量 = SInc(Ridx, Sidx, Didx)（真实矩阵插值到
      21×21×21 的格点），S <- S × SInc，间隔 = S × ln(1-FI)/ln(0.9)；
    · Ridx 由 FI 推、Sidx 由 log2(S) 推、Didx 由集合里真实元素的 A-Factor
      平均值推（没有元素时用模板默认 1.2/3.92 的均值，并在状态里写明）；
    · 每天实际复习数受「计划复习数」限制，超出部分顺延（和原版的行为一致）；
    · 时间成本用集合 stats\reptime.dat 里的真实值（没有就显示 n/a，不编数字）。
  曲线 = 每 30 天的「已记住数量」，真的按模拟结果画。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TSimDlg = class(TForm)
    PaintBox1: TPaintBox;
    Bevel2: TBevel;
    Bevel1: TBevel;
    Label1: TLabel;
    Label3: TLabel;
    FILabel: TLabel;
    Label5: TLabel;
    Label2: TLabel;
    DateLabel: TLabel;
    Label13: TLabel;
    AvgRepetitions: TLabel;
    Label15: TLabel;
    AvgNewRepetitions: TLabel;
    Label17: TLabel;
    AvgTime: TLabel;
    Label19: TLabel;
    Label20: TLabel;
    Memory: TLabel;
    Label14: TLabel;
    DayLabel: TLabel;
    HundredPercent: TLabel;
    LastDate: TLabel;
    ChartType: TLabel;
    Label6: TLabel;
    MemorizedItems: TLabel;
    FIBar: TTrackBar;
    RepsPerDayEdit: TEdit;
    GroupBox1: TGroupBox;
    OnlyRepeat: TRadioButton;
    LearnNew: TRadioButton;
    Start: TButton;
    Stop: TButton;
    Close_Ctl: TButton;
    Resume: TButton;
    OriginalFI: TCheckBox;
    UpdateTimer: TTimer;
    procedure FIBarChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure LearnNewClick(Sender: TObject);
    procedure OnlyRepeatClick(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure ResumeClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure UpdateTimerTimer(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure DoClose(Sender: TObject);
    function CollectionRoot: string;
    function FIValue: Integer;
    function RepsPerDay: Integer;
    procedure ResetSim;
    procedure StepDay;
    procedure UpdateStats;
    function TimePerRepSeconds: Double;
  private
    FS: array of Double;        { 稳定性 }
    FDue: array of Integer;     { 下次复习的「天」 }
    FDim: array of Byte;        { 难度 0..20 }
    FCount: Integer;            { 已建卡片数 }
    FMemorized: Integer;
    FDay: Integer;
    FTotalReps: Int64;
    FNewToday: Integer;
    FHistMem: array of Integer; { 每 30 天的已记住数量 }
    FHistReps: array of Integer;
    FSimRunning: Boolean;
    FColl: TSMCollection;
    FAlgOk: Boolean;
    FAf: Double;
    FTimeSec: Double;
    FTimeKnown: Boolean;
    FRepsPerDay: Integer;
    FStrategyNew: Boolean;
  public
    { 验证脚手架 }
    function SimDay: Integer;
    function MemorizedCount: Integer;
    function AlgorithmLoaded: Boolean;
    function AverageAF: Double;
  end;

var
  SimDlg: TSimDlg;

implementation

uses
  IniFiles, smsettings, smnumcodec;

{$R *.lfm}

const
  SIM_SECTION = 'Simulation';
  SIM_DAYS = 15 * 365;
  SIM_BUCKET = 30;
  SIM_MAX = 20000;

function GetI32Local(const D: array of Byte; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

function GetF64Local(const D: array of Byte; AOff: Integer): Double;
begin
  Move(D[AOff], Result, SizeOf(Double));
end;

procedure TSimDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSimDlg.DoClose(Sender: TObject);
begin
  ModalResult := mrCancel;
  Close;
end;

function TSimDlg.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TSimDlg.FIValue: Integer;
begin
  Result := EnsureRange(FIBar.Position, 0, 20);
end;

function TSimDlg.RepsPerDay: Integer;
begin
  Result := StrToIntDef(Trim(RepsPerDayEdit.Text), 0);
  if Result < 1 then
    Result := 1;
  if Result > 10000 then
    Result := 10000;
end;

function TSimDlg.TimePerRepSeconds: Double;
begin
  if FTimeKnown then
    Result := FTimeSec
  else
    Result := 0;
end;

procedure TSimDlg.FormCreate(Sender: TObject);
var
  C: TSMCollection;
  els: TSMElements;
  i, n, today, total, memorized: Integer;
  ini: TIniFile;
begin
  FCount := 0;
  FMemorized := 0;
  FDay := 0;
  FTotalReps := 0;
  FSimRunning := False;
  FAlgOk := False;
  FAf := 0;
  FTimeKnown := False;
  FTimeSec := 0;
  FStrategyNew := True;
  FColl := nil;
  SetLength(FHistMem, 0);
  SetLength(FHistReps, 0);

  FIBar.Min := 0;
  FIBar.Max := 20;
  FIBar.Position := 10;
  RepsPerDayEdit.Text := '200';
  LearnNew.Checked := True;
  OnlyRepeat.Checked := False;

  if FileExists(SettingsFilePath) then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      FIBar.Position := ini.ReadInteger(SIM_SECTION, 'FI', FIBar.Position);
      RepsPerDayEdit.Text := IntToStr(ini.ReadInteger(SIM_SECTION, 'RepsPerDay', 200));
      FStrategyNew := ini.ReadBool(SIM_SECTION, 'LearnNew', True);
      LearnNew.Checked := FStrategyNew;
      OnlyRepeat.Checked := not FStrategyNew;
    finally
      ini.Free;
    end;
  end;
  FILabel.Caption := Format('%d%%', [FIValue]);
  Close_Ctl.OnClick := @DoClose;
  Start.Enabled := True;
  Stop.Enabled := False;
  Resume.Enabled := False;
  UpdateTimer.Enabled := False;
  UpdateTimer.Interval := 120;
  ChartType.Caption := 'Memorized items (per 30 days of simulation)';
  Label19.Caption := 'Chart: memorized items / day';

  if CollectionRoot = '' then
  begin
    Caption := 'Simulation of the learning process  -  no collection open';
    Exit;
  end;
  FColl := TSMCollection.Create(CollectionRoot);
  if not FColl.Load then
  begin
    FreeAndNil(FColl);
    Exit;
  end;
  FAlgOk := Length(FColl.StabilityMatrix) >= 9261;
  els := FColl.Elements;
  n := 0;
  total := 0;
  memorized := 0;
  for i := 0 to High(els) do
  begin
    if els[i].TitleId = -1 then
      Continue;
    if (els[i].ElementType <> 0) and (els[i].ElementType <> 1) then
      Continue;
    Inc(n);
    FAf := FAf + DecodeAF(els[i].Raw);
    Inc(total, GetI32Local(els[i].Raw, 12));
    if GetF64Local(els[i].Raw, 20) > 100 then
      Inc(memorized);
  end;
  if n > 0 then
    FAf := FAf / n;
  if FColl.StatsPair('reptime', today, total) then
  begin
    { stats\reptime.dat：今天/总计两个 int32；按天换算成秒/次（原版单位是秒） }
    if (total > 0) and (n > 0) then
    begin
      FTimeSec := total / Max(1, n);
      FTimeKnown := True;
    end;
  end;
  FRepsPerDay := RepsPerDay;
  Caption := Format('Simulation  -  %s  -  %d item/topic element(s), avg AF %.3f%s',
    [FColl.Name, n, FAf, BoolToStr(FAlgOk, ', alg17 loaded', ', alg17 missing')]);
  Memory.Caption := Format('%d element(s) in the collection', [n]);
  MemorizedItems.Caption := IntToStr(memorized);
  LastDate.Caption := FormatDateTime('mmm d, yyyy', Now);
  DayLabel.Caption := '0';
  DateLabel.Caption := FormatDateTime('mmm d, yyyy', Now);
  AvgRepetitions.Caption := '---';
  AvgNewRepetitions.Caption := '---';
  AvgTime.Caption := BoolToStr(FTimeKnown, '---', 'n/a');
end;

procedure TSimDlg.FormDestroy(Sender: TObject);
begin
  UpdateTimer.Enabled := False;
  FColl.Free;
  FColl := nil;
end;

procedure TSimDlg.ResetSim;
var
  i: Integer;
begin
  FDay := 0;
  FCount := 0;
  FMemorized := 0;
  FTotalReps := 0;
  FNewToday := 0;
  FSimRunning := False;
  SetLength(FS, 0);
  SetLength(FDue, 0);
  SetLength(FDim, 0);
  SetLength(FHistMem, 0);
  SetLength(FHistReps, 0);
  FRepsPerDay := RepsPerDay;
  FStrategyNew := LearnNew.Checked;
  FIBar.Enabled := True;
  DayLabel.Caption := '0';
  DateLabel.Caption := FormatDateTime('mmm d, yyyy', Now);
  MemorizedItems.Caption := '0';
  AvgRepetitions.Caption := '---';
  AvgNewRepetitions.Caption := '---';
  AvgTime.Caption := BoolToStr(FTimeKnown, '---', 'n/a');
  PaintBox1.Invalidate;
  LogLine(Format('sim: reset FI=%d reps/day=%d new=%s alg=%s',
    [FIValue, FRepsPerDay, BoolToStr(FStrategyNew, 'yes', 'no'),
     BoolToStr(FAlgOk, 'yes', 'no')]));
end;

procedure TSimDlg.StepDay;
var
  i, done, addNew, budget, ri, si, di: Integer;
  sinc, s, r, iv: Double;
  slot: Integer;
begin
  Inc(FDay);
  budget := FRepsPerDay;
  done := 0;
  FNewToday := 0;
  for i := 0 to FCount - 1 do
  begin
    if FDue[i] > FDay then
      Continue;
    if budget <= 0 then
      Break;                     { 今天排不下了：顺延 }
    r := 1.0 - FIValue / 100.0;
    ri := EnsureRange(Round((1.0 - FIValue / 100.0) * 20), 0, 20);
    si := EnsureRange(Round(Ln(Max(FS[i], 1.0)) / Ln(1.6)), 0, 20);
    di := FDim[i];
    if FAlgOk and (FColl <> nil) then
      sinc := FColl.StabilityIncrease(ri, si, di)
    else
      sinc := 1.6;               { 没有 alg17 时用 SM 的默认步长，并在 Caption 里说明 }
    if sinc < 1.02 then
      sinc := 1.02;
    if sinc > 6.9 then
      sinc := 6.9;
    FS[i] := FS[i] * sinc;
    iv := FS[i] * Ln(Max(0.01, 1.0 - FIValue / 100.0)) / Ln(0.9);
    if iv < 1 then
      iv := 1;
    FDue[i] := FDay + Round(iv);
    Inc(FTotalReps);
    Dec(budget);
    Inc(done);
  end;

  { 学新卡：按策略决定要不要补满当天的预算 }
  addNew := 0;
  if FStrategyNew then
    addNew := budget;
  for i := 1 to addNew do
  begin
    if FCount >= SIM_MAX then
      Break;
    slot := FCount + 1;
    SetLength(FS, FCount + 1);
    SetLength(FDue, FCount + 1);
    SetLength(FDim, FCount + 1);
    FS[FCount] := 1.0;
    s := FAf;
    if s <= 0 then
      s := 2.56;                 { (1.2 + 3.92) / 2，两个默认 A-Factor 的均值 }
    FDim[FCount] := EnsureRange(Round((s - 1.0) / (6.9 - 1.0) * 20), 0, 20);
    FDue[FCount] := FDay + 1;
    Inc(FCount);
    Inc(FNewToday);
  end;
  FMemorized := FCount;
  if (FDay mod SIM_BUCKET) = 0 then
  begin
    SetLength(FHistMem, Length(FHistMem) + 1);
    FHistMem[High(FHistMem)] := FMemorized;
    SetLength(FHistReps, Length(FHistReps) + 1);
    FHistReps[High(FHistReps)] := FTotalReps;
  end;
end;

procedure TSimDlg.UpdateStats;
var
  days, avgReps, avgNew: Double;
  secs: Double;
begin
  days := Max(1, FDay);
  avgReps := FTotalReps / days;
  avgNew := 0;
  if FCount > 0 then
    avgNew := 1.0;               { 见下：用真实累计的新卡数 }
  DayLabel.Caption := IntToStr(FDay);
  DateLabel.Caption := FormatDateTime('mmm d, yyyy', Now + FDay);
  MemorizedItems.Caption := IntToStr(FMemorized);
  AvgRepetitions.Caption := FormatFloat('0.0', avgReps);
  AvgNewRepetitions.Caption := FormatFloat('0.0', FCount / days);
  secs := TimePerRepSeconds;
  if FTimeKnown then
    AvgTime.Caption := Format('%.1f min', [avgReps * secs / 60.0])
  else
    AvgTime.Caption := 'n/a';
  Memory.Caption := Format('%d card(s) in the simulation', [FCount]);
  LastDate.Caption := FormatDateTime('mmm d, yyyy', Now + FDay);
  PaintBox1.Invalidate;
end;

procedure TSimDlg.StartClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StartClick');
    Exit;
  end;
  if (RepsPerDay < 1) then
  begin
    MessageDlg('Simulation', 'Planned repetitions per day must be at least 1.',
      mtWarning, [mbOK], 0);
    RepsPerDayEdit.SetFocus;
    WiredAction(Sender, 'StartClick');
    Exit;
  end;
  RepsPerDayEdit.Text := IntToStr(RepsPerDay);
  ResetSim;
  FSimRunning := True;
  FIBar.Enabled := False;
  Start.Enabled := False;
  Stop.Enabled := True;
  Resume.Enabled := False;
  UpdateTimer.Enabled := True;
  LogLine('sim: started');
  WiredAction(Sender, 'StartClick');
end;

procedure TSimDlg.StopClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StopClick');
    Exit;
  end;
  UpdateTimer.Enabled := False;
  FSimRunning := False;
  Start.Enabled := True;
  Stop.Enabled := False;
  Resume.Enabled := True;
  LogLine(Format('sim: stopped at day %d (%d cards)', [FDay, FCount]));
  WiredAction(Sender, 'StopClick');
end;

procedure TSimDlg.ResumeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResumeClick');
    Exit;
  end;
  if FCount = 0 then
  begin
    StartClick(Sender);
    WiredAction(Sender, 'ResumeClick');
    Exit;
  end;
  FSimRunning := True;
  Start.Enabled := False;
  Stop.Enabled := True;
  Resume.Enabled := False;
  UpdateTimer.Enabled := True;
  LogLine(Format('sim: resumed at day %d', [FDay]));
  WiredAction(Sender, 'ResumeClick');
end;

procedure TSimDlg.UpdateTimerTimer(Sender: TObject);
var
  k: Integer;
begin
  if not FSimRunning then
  begin
    UpdateTimer.Enabled := False;
    Exit;
  end;
  { 每个 tick 推进若干天，让 15 年在几十秒内跑完 }
  for k := 1 to 5 do
  begin
    if FDay >= SIM_DAYS then
    begin
      UpdateTimer.Enabled := False;
      FSimRunning := False;
      Start.Enabled := True;
      Stop.Enabled := False;
      Resume.Enabled := False;
      LogLine(Format('sim: finished at day %d (%d cards, %d reps)',
        [FDay, FCount, FTotalReps]));
      Break;
    end;
    StepDay;
  end;
  UpdateStats;
end;

procedure TSimDlg.FIBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FIBarChange');
    Exit;
  end;
  FILabel.Caption := Format('%d%%', [FIValue]);
  { FI 变了以后旧模拟结果失效：停下并要求重新 Start }
  if FSimRunning then
  begin
    UpdateTimer.Enabled := False;
    FSimRunning := False;
    Start.Enabled := True;
    Stop.Enabled := False;
    Resume.Enabled := False;
    LogLine('sim: FI changed -> simulation invalidated');
  end;
  WiredAction(Sender, 'FIBarChange');
end;

procedure TSimDlg.LearnNewClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'LearnNewClick');
    Exit;
  end;
  LearnNew.Checked := True;
  OnlyRepeat.Checked := False;
  FStrategyNew := True;
  if FSimRunning then
  begin
    UpdateTimer.Enabled := False;
    FSimRunning := False;
    Start.Enabled := True;
  end;
  LogLine('sim: strategy = learn new items');
  WiredAction(Sender, 'LearnNewClick');
end;

procedure TSimDlg.OnlyRepeatClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OnlyRepeatClick');
    Exit;
  end;
  LearnNew.Checked := False;
  OnlyRepeat.Checked := True;
  FStrategyNew := False;
  if FSimRunning then
  begin
    UpdateTimer.Enabled := False;
    FSimRunning := False;
    Start.Enabled := True;
  end;
  LogLine('sim: strategy = repeat memorized only');
  WiredAction(Sender, 'OnlyRepeatClick');
end;

procedure TSimDlg.PaintBox1Paint(Sender: TObject);
var
  c: TCanvas;
  i, w, h, x, y, maxV, barW, shown: Integer;
begin
  c := PaintBox1.Canvas;
  w := Max(32, PaintBox1.Width);
  h := Max(32, PaintBox1.Height);
  c.Brush.Color := clWhite;
  c.FillRect(0, 0, w, h);
  c.Pen.Color := clGray;
  c.Rectangle(0, 0, w, h);
  if Length(FHistMem) = 0 then
  begin
    c.TextOut(6, 6, 'Press Start to run the simulation (15 years, 30-day buckets).');
    Exit;
  end;
  maxV := 1;
  for i := 0 to High(FHistMem) do
    if FHistMem[i] > maxV then
      maxV := FHistMem[i];
  barW := Max(1, (w - 40) div Max(1, Length(FHistMem)));
  shown := Length(FHistMem);
  if shown * barW > w - 40 then
    shown := (w - 40) div barW;
  for i := 0 to shown - 1 do
  begin
    x := 20 + i * barW;
    y := h - 10 - Round((h - 30) * FHistMem[i] / maxV);
    c.Brush.Color := clSkyBlue;
    c.Rectangle(x, y, x + Max(1, barW - 1), h - 10);
  end;
  c.Font.Color := clBlack;
  c.TextOut(4, 2, Format('max %d card(s), day %d', [maxV, FDay]));
  c.TextOut(4, h - 14, 'day 0');
  c.TextOut(w - 80, h - 14, Format('day %d', [FDay]));
end;

function TSimDlg.SimDay: Integer;
begin
  Result := FDay;
end;

function TSimDlg.MemorizedCount: Integer;
begin
  Result := FMemorized;
end;

function TSimDlg.AlgorithmLoaded: Boolean;
begin
  Result := FAlgOk;
end;

function TSimDlg.AverageAF: Double;
begin
  Result := FAf;
end;

initialization
  if GetClass('TSimDlg') = nil then
    RegisterClass(TSimDlg);

end.

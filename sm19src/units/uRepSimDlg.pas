unit uRepSimDlg;
{$mode objfpc}{$H+}

{ 复习模拟器（原版 TRepSimDlg，"Repetition simulator"）。

  原版的用途：按给定周期（年）和最大遗忘指数（%），模拟未来复习，估计
  能达到的最大 stability（间隔天数）以及覆盖整段周期所需的最少重复次数。

  本复刻接上的真实行为：
    * 样本来自真实集合的 info\ElementInfo.dat：只取活着的 Item/Topic，
      并且只取 **+48 的遗忘指数 <= Max forgetting index** 的元素（+48 是
      单字节 FI，smsched.SM_FI_OFFSET）；
    * 每个样本按自己的 interval(+16) 和 AF(+28) 做增长模拟：
          stability := interval;  每次复习 stability := stability * AF
      直到累计天数超过 Period 年为止；
    * Best stability  = 所有样本里「整段周期内能达到的最大间隔」的最大值；
    * Minimum repetitions = 覆盖整段周期所需的最少复习次数；
    * Samples tested  = 参与样本数；
    * Stop 真的中断循环（FStop），Close / Esc 关闭。

  说明：原版可能用 alg17 的 StabilityIncrease 矩阵逐格推进；本复刻用元素记录
  自带的 interval/AF 做同样的指数投影（单元注释里写清楚，不假装用了矩阵）。
  本对话框不写任何集合文件。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TRepSimDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    BestStabilityL: TLabel;
    Label4: TLabel;
    MinimumRepsL: TLabel;
    Label6: TLabel;
    SamplesL: TLabel;
    Edit1: TEdit;
    Edit2: TEdit;
    Button1: TButton;
    Button2: TButton;
    Button3: TButton;
    PopupMenu1: TPopupMenu;
    MIClose: TMenuItem;
    procedure Button1Click(Sender: TObject);
    procedure Button2Click(Sender: TObject);
    procedure Button3Click(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
  private
    FRoot: string;
    FStop: Boolean;
    FSamples: Integer;
    FBestStability: Double;
    FMinReps: Integer;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function ParseParams(out APeriodDays, AMaxFI: Integer; out AMsg: string): Boolean;
    function RunSimulation(APeriodDays, AMaxFI: Integer): Boolean;
    procedure ShowResults;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  public
    function SimulateOnce(out Msg: string): Boolean;
  end;

var
  RepSimDlg: TRepSimDlg;

implementation

uses
  IniFiles, smsettings, smsched, smnumcodec, uElParamDlg;

{$R *.lfm}

procedure TRepSimDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TRepSimDlg.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function TRepSimDlg.ParseParams(out APeriodDays, AMaxFI: Integer;
  out AMsg: string): Boolean;
var
  years: Double;
  code: Integer;
  fi: Integer;
  t: string;
begin
  Result := False;
  APeriodDays := 0;
  AMaxFI := 0;
  AMsg := '';
  t := Trim(Edit1.Text);
  Val(t, years, code);
  if (code <> 0) or (years < 0.1) or (years > 100) then
  begin
    AMsg := 'Period [years] must be a number between 0.1 and 100.';
    if Edit1.CanFocus then Edit1.SetFocus;
    Exit;
  end;
  t := Trim(Edit2.Text);
  Val(t, fi, code);
  if (code <> 0) or (fi < 1) or (fi > 50) then
  begin
    AMsg := 'Max forgetting index [%] must be an integer between 1 and 50.';
    if Edit2.CanFocus then Edit2.SetFocus;
    Exit;
  end;
  APeriodDays := Max(1, Round(years * 365));
  AMaxFI := fi;
  Result := True;
end;

{ 真模拟：用 ElementInfo 的 interval(+16) / AF(+28) 做指数投影。
  FI(+48) 只用来筛样本（<= Max FI）。 }
function TRepSimDlg.RunSimulation(APeriodDays, AMaxFI: Integer): Boolean;
var
  coll: TSMCollection;
  els: TSMElements;
  i: Integer;
  info: TSMSchedInfo;
  rec: TBytes;
  fi: Integer;
  stability, day, best: Double;
  reps, minReps: Integer;
begin
  Result := False;
  FStop := False;
  FSamples := 0;
  FBestStability := 0;
  FMinReps := 0;
  FNote := '';
  if FRoot = '' then
  begin
    FNote := 'no collection: start with --open=<collection>';
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    els := coll.Elements;
    for i := 0 to High(els) do
    begin
      if FStop then
        Break;
      if els[i].TitleId < 0 then
        Continue;
      if (els[i].ElementType <> SM_TYPE_TOPIC) and (els[i].ElementType <> SM_TYPE_ITEM) then
        Continue;
      rec := els[i].Raw;
      if Length(rec) < SM_ELEMENT_SIZE then
        Continue;
      fi := rec[SM_FI_OFFSET];
      if fi <= 0 then
        fi := 10;
      if fi > AMaxFI then
        Continue;
      try
        info := ReadSchedInfo(rec);
      except
        Continue;
      end;
      if (info.Interval <= 0) or (info.AF <= 0) then
        Continue;

      { 从一个 interval 开始，每次复习乘 AF，直到覆盖 APeriodDays 天 }
      stability := info.Interval;
      day := 0;
      reps := 0;
      best := stability;
      while (day + stability <= APeriodDays) and (reps < 10000) do
      begin
        if FStop then
          Break;
        day := day + stability;
        stability := stability * info.AF;
        if stability > 36500 then
          stability := 36500;
        if stability > best then
          best := stability;
        Inc(reps);
      end;
      Inc(FSamples);
      if best > FBestStability then
        FBestStability := best;
      if (FMinReps = 0) or (reps < FMinReps) then
        FMinReps := reps;
      SamplesL.Caption := IntToStr(FSamples);
      BestStabilityL.Caption := FormatFloat('#,##0', FBestStability) + ' days';
      Application.ProcessMessages;
    end;
  finally
    coll.Free;
  end;
  if FSamples = 0 then
  begin
    FNote := Format('no sample: no live item/topic with FI <= %d%% and interval > 0', [AMaxFI]);
    Exit;
  end;
  if FMinReps = 0 then
    FMinReps := 1;
  FNote := Format('%d sample(s) over %d days (FI <= %d%%): best stability %s d, ' +
    'minimum repetitions to cover the whole period %d',
    [FSamples, APeriodDays, AMaxFI, FormatFloat('#,##0', FBestStability), FMinReps]);
  if FStop then
    FNote := FNote + ' [stopped by user]';
  Result := True;
end;

procedure TRepSimDlg.ShowResults;
begin
  if SamplesL <> nil then
    SamplesL.Caption := IntToStr(FSamples);
  if BestStabilityL <> nil then
    BestStabilityL.Caption := FormatFloat('#,##0', FBestStability) + ' days';
  if MinimumRepsL <> nil then
    MinimumRepsL.Caption := IntToStr(FMinReps);
end;

function TRepSimDlg.SimulateOnce(out Msg: string): Boolean;
var
  periodDays, maxFI: Integer;
  err: string;
begin
  Result := False;
  Msg := '';
  FRoot := DlgRoot;
  if not ParseParams(periodDays, maxFI, err) then
  begin
    Msg := err;
    Exit;
  end;
  Result := RunSimulation(periodDays, maxFI);
  Msg := FNote;
  ShowResults;
end;

procedure TRepSimDlg.FormCreate(Sender: TObject);
begin
  FRoot := '';
  FStop := False;
  FSamples := 0;
  FBestStability := 0;
  FMinReps := 1;
  if BestStabilityL <> nil then BestStabilityL.Caption := '0 days';
  if MinimumRepsL <> nil then MinimumRepsL.Caption := '1';
  if SamplesL <> nil then SamplesL.Caption := '0';
end;

procedure TRepSimDlg.Button1Click(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
    Exit;
  if not SimulateOnce(msg) then
    MessageNote('Repetition simulator', msg, mtWarning)
  else
    MessageNote('Repetition simulator', msg, mtInformation);
  WiredAction(Sender, 'Button1Click');
end;

procedure TRepSimDlg.Button2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  FStop := True;
  Close;
  WiredAction(Sender, 'Button2Click');
end;

procedure TRepSimDlg.Button3Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Stop：只置标志，正在跑的循环下一轮退出 }
  FStop := True;
  DlgNote('Repetition simulator', 'stop requested');
  ShowResults;
  WiredAction(Sender, 'Button3Click');
end;

procedure TRepSimDlg.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  FStop := True;
  Close;
  WiredAction(Sender, 'MICloseClick');
end;

initialization
  if GetClass('TRepSimDlg') = nil then
    RegisterClass(TRepSimDlg);

end.

unit uGetIntervalDlg;
{$mode objfpc}{$H+}

{ 原版的「Interval」对话框（Remember / Reschedule 都用它）。

  实测（REMEMBER_SCHEDULE_QUEUE.md §3.4 / §4.1）：
    Remember      Interval [1..1825]
    Reschedule    Interval [1..43800]
    控件：Interval 编辑框 + Date 编辑框 + 月历
    Hint 原文：Selected date (determined by the length of the interval)
               Interval in days (from now till the selected date)
    两个框联动：改天数 -> 日期跟着动；选日期 -> 天数跟着算。

  2026-12-02：从空壳（OKClick 只调 DispatchAction）改成可用对话框。
  对外只需 AskIntervalDays 一个函数。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus,
  StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl,
  CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf,
  LResources, compat, smactions;

type
  TGetIntervalDlg = class(TForm)
    Bevel1: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    IntervalEdit: TEdit;
    OK: TBitBtn;
    CancelBtn: TBitBtn;
    DateEdit: TEdit;
    Panel1: TPanel;
    Calendar: TMonthCalendar;
    procedure CalendarClick(Sender: TObject);
    procedure DateEditKeyPress(Sender: TObject; var AKey: Char);
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure IntervalEditKeyPress(Sender: TObject; var AKey: Char);
    procedure OKClick(Sender: TObject);
  public
    { 允许的天数范围。调用方按命令设置：
        Remember   -> 1..1825
        Reschedule -> 1..43800 }
    MinDays: Integer;
    MaxDays: Integer;
    { 初始值（FormShow 时填进编辑框） }
    InitialDays: Integer;
    { OK 之后的有效值 }
    ResultDays: Integer;
  end;

var
  GetIntervalDlg: TGetIntervalDlg;

{ 问用户一个间隔天数。
  AMin/AMax 是原版对话框的范围；ADefault 是初值。
  返回 False = 用户取消（ADays 不动）。 }
function AskIntervalDays(AOwner: TForm; const ACaption: string;
  AMin, AMax, ADefault: Integer; out ADays: Integer): Boolean;

implementation

{$R *.lfm}

const
  SECS_PER_DAY = 86400.0;

function TodayDate: TDateTime;
begin
  Result := Int(Now);
end;

{ 编辑框里的天数 -> 夹到 [MinDays..MaxDays] }
function ClampDays(ADlg: TGetIntervalDlg; AValue: Integer): Integer;
begin
  if ADlg.MinDays < 1 then
    ADlg.MinDays := 1;
  if ADlg.MaxDays < ADlg.MinDays then
    ADlg.MaxDays := ADlg.MinDays;
  Result := AValue;
  if Result < ADlg.MinDays then
    Result := ADlg.MinDays;
  if Result > ADlg.MaxDays then
    Result := ADlg.MaxDays;
end;

procedure SyncDateFromInterval(ADlg: TGetIntervalDlg);
var
  d: Integer;
begin
  d := ClampDays(ADlg, StrToIntDef(Trim(ADlg.IntervalEdit.Text), ADlg.InitialDays));
  ADlg.DateEdit.Text := FormatDateTime('yyyy-mm-dd', TodayDate + d);
  try
    ADlg.Calendar.DateTime := TodayDate + d;   { LCL 的 Calendar.Date 是 String，DateTime 才是 TDateTime }
  except
    { 月历在某些主题下设置失败不影响主流程 }
  end;
end;

procedure SyncIntervalFromDate(ADlg: TGetIntervalDlg);
var
  when: TDateTime;
  d: Integer;
begin
  if not TryStrToDate(Trim(ADlg.DateEdit.Text), when) then
    Exit;
  when := Int(when);
  d := Round(when - TodayDate);
  d := ClampDays(ADlg, d);
  ADlg.IntervalEdit.Text := IntToStr(d);
end;

procedure TGetIntervalDlg.CalendarClick(Sender: TObject);
begin
  { 月历选日期 -> 回算天数。
    注意：这个 LCL 版本的 TMonthCalendar.Date 是 String，DateTime 才是 TDateTime。 }
  DateEdit.Text := FormatDateTime('yyyy-mm-dd', Calendar.DateTime);
  SyncIntervalFromDate(Self);
end;

procedure TGetIntervalDlg.DateEditKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    SyncIntervalFromDate(Self);
    OKClick(Self);
  end;
end;

procedure TGetIntervalDlg.FormCreate(Sender: TObject);
begin
  MinDays := 1;
  MaxDays := 1825;
  InitialDays := 1;
  ResultDays := 1;
end;

procedure TGetIntervalDlg.FormResize(Sender: TObject);
begin
  { 原版窗口固定布局，不跟着拉伸 }
end;

procedure TGetIntervalDlg.FormShow(Sender: TObject);
var
  d: Integer;
begin
  d := InitialDays;
  d := ClampDays(Self, d);
  IntervalEdit.Text := IntToStr(d);
  SyncDateFromInterval(Self);
  IntervalEdit.SetFocus;
  IntervalEdit.SelectAll;
end;

procedure TGetIntervalDlg.IntervalEditKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    SyncDateFromInterval(Self);
    OKClick(Self);
    Exit;
  end;
  { 只允许数字 }
  if (AKey < '0') or (AKey > '9') then
    if AKey > ' ' then
      AKey := #0;
end;

procedure TGetIntervalDlg.OKClick(Sender: TObject);
var
  raw, d: Integer;
begin
  raw := StrToIntDef(Trim(IntervalEdit.Text), -1);
  if raw < 0 then
  begin
    MessageDlg('Interval',
      Format('请输入 %d..%d 之间的整数天数。', [MinDays, MaxDays]),
      mtWarning, [mbOK], 0);
    IntervalEdit.SetFocus;
    Exit;
  end;
  d := ClampDays(Self, raw);
  ResultDays := d;
  IntervalEdit.Text := IntToStr(d);
  ModalResult := mrOk;
end;

function AskIntervalDays(AOwner: TForm; const ACaption: string;
  AMin, AMax, ADefault: Integer; out ADays: Integer): Boolean;
var
  dlg: TGetIntervalDlg;
begin
  Result := False;
  dlg := TGetIntervalDlg.CreateNew(AOwner);
  try
    dlg.MinDays := AMin;
    dlg.MaxDays := AMax;
    dlg.InitialDays := ADefault;
    dlg.ResultDays := ADefault;
    if ACaption <> '' then
      dlg.Caption := ACaption;
    if dlg.ShowModal = mrOk then
    begin
      ADays := dlg.ResultDays;
      Result := True;
    end;
  finally
    dlg.Free;
  end;
end;

initialization
  if GetClass('TGetIntervalDlg') = nil then
    RegisterClass(TGetIntervalDlg);

end.

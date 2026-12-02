unit uProgressBox;
{$mode objfpc}{$H+}

{ D-3：ProgressBox（长操作进度框）—— 真实现。

  原版这是一个模型化的进度框：长操作（导入、备份、重建等）在工作线程里调
  Update 刷新计数/时间，用户按 Cancel 只是置「取消」标志，工作代码在下一个
  检查点退出并自己关闭窗口。

  本版照这个语义做，不假装有后台线程：
    · StartProgress / UpdateProgress / FinishProgress 是给调用方的真实 API；
    · CancelClick 置 FCancelled、禁用按钮、改提示文字；只有在没有正在进行的
      操作（FTotal = 0）时才直接关闭窗口；
    · PaintBox1Paint 按 FPassed/FTotal 画真实进度条（取消时画红叉）；
    · 时间/内存数字都是本进程真实值（GetFPCHeapStatus）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TProgressBox = class(TForm)
    Passed_: TLabel;
    ToDo_: TLabel;
    Total_: TLabel;
    Passed: TLabel;
    ToDo: TLabel;
    Total: TLabel;
    PaintBox1: TPaintBox;
    MemoryLabel: TLabel;
    Memory: TLabel;
    CountLabel: TLabel;
    CountValue: TLabel;
    Panel2: TPanel;
    TimePassed_: TLabel;
    TimeLeft_: TLabel;
    TimePassed: TLabel;
    TimeLeft: TLabel;
    TimeExpected_: TLabel;
    TimeExpected: TLabel;
    Cancel: TBitBtn;
    ReportLabel: TPanel;
    procedure CancelClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
  private
    FCancelled: Boolean;
    FPassed: Integer;
    FTotal: Integer;
    FErrors: Integer;
    FNote: string;
    FTitle: string;
    FStarted: TDateTime;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure SyncLabels;
    function ElapsedText: string;
  public
    { 长操作真正会调用的入口 }
    procedure StartProgress(const ATitle: string; ATotal: Integer);
    procedure UpdateProgress(APassed: Integer; const ANote: string);
    procedure FinishProgress;
    procedure AddError;
    property Cancelled: Boolean read FCancelled;
    { 只读状态，给验证脚手架 / 日志用 }
    function ProgressText: string;
  end;

var
  ProgressBox: TProgressBox;

implementation

uses
  smsettings;

{$R *.lfm}

procedure TProgressBox.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TProgressBox.ElapsedText: string;
var
  secs: Int64;
begin
  if FStarted = 0 then
    secs := 0
  else
    secs := Round((Now - FStarted) * 86400);
  Result := Format('%.2d:%.2d:%.2d', [secs div 3600, (secs div 60) mod 60, secs mod 60]);
end;

procedure TProgressBox.SyncLabels;
var
  heap: TFPCHeapStatus;
  todoCount: Integer;
  elapsed, leftSecs: Double;

  function SecsToText(ASecs: Double): string;
  var
    t: Int64;
  begin
    t := Round(ASecs);
    Result := Format('%.2d:%.2d:%.2d', [t div 3600, (t div 60) mod 60, t mod 60]);
  end;

begin
  todoCount := Max(0, FTotal - FPassed);
  Passed.Caption := IntToStr(FPassed);
  ToDo.Caption := IntToStr(todoCount);
  if FTotal > 0 then
    Total.Caption := IntToStr(FTotal)
  else
    Total.Caption := 'Searching';
  CountValue.Caption := IntToStr(FErrors);
  heap := GetFPCHeapStatus;
  Memory.Caption := Format('%.1f MB', [heap.CurrHeapUsed / (1024 * 1024)]);
  TimePassed.Caption := ElapsedText;
  { 剩下的时间真的按到目前为止的速率外推；没有样本就写 000 }
  if (FPassed > 0) and (FTotal > FPassed) and (FStarted <> 0) then
  begin
    elapsed := (Now - FStarted) * 86400;
    leftSecs := elapsed * (todoCount / FPassed);
    TimeLeft.Caption := SecsToText(leftSecs);
    TimeExpected.Caption := SecsToText(elapsed + leftSecs);
  end
  else
  begin
    TimeLeft.Caption := '000';
    TimeExpected.Caption := '000';
  end;
  if FNote <> '' then
    ReportLabel.Caption := FNote;
  if FTotal > 0 then
    Caption := Format('Progress - %s (%d/%d)', [FTitle, FPassed, FTotal])
  else if FTitle <> '' then
    Caption := 'Progress - ' + FTitle;
end;

procedure TProgressBox.StartProgress(const ATitle: string; ATotal: Integer);
begin
  FCancelled := False;
  FPassed := 0;
  FTotal := Max(0, ATotal);
  FErrors := 0;
  FStarted := Now;
  FTitle := ATitle;
  FNote := 'Please wait ...';
  Cancel.Enabled := True;
  SyncLabels;
  PaintBox1.Invalidate;
  LogLine(Format('progress: start "%s" total=%d', [ATitle, FTotal]));
end;

procedure TProgressBox.UpdateProgress(APassed: Integer; const ANote: string);
begin
  if FCancelled then
    Exit;
  FPassed := EnsureRange(APassed, 0, Max(FTotal, APassed));
  if ANote <> '' then
    FNote := ANote;
  SyncLabels;
  PaintBox1.Invalidate;
  Application.ProcessMessages;
end;

procedure TProgressBox.AddError;
begin
  Inc(FErrors);
  SyncLabels;
end;

procedure TProgressBox.FinishProgress;
begin
  FTotal := Max(FTotal, FPassed);
  FNote := 'Done: ' + ElapsedText;
  SyncLabels;
  PaintBox1.Invalidate;
  LogLine(Format('progress: finish passed=%d%s', [FPassed,
    BoolToStr(FCancelled, ' (cancelled)', '')]));
end;

procedure TProgressBox.FormCreate(Sender: TObject);
begin
  FCancelled := False;
  FPassed := 0;
  FTotal := 0;
  FErrors := 0;
  FNote := '';
  FTitle := '';
  FStarted := 0;
  Cancel.Enabled := True;
  SyncLabels;
end;

procedure TProgressBox.FormShow(Sender: TObject);
begin
  if FStarted = 0 then
    FStarted := Now;
  SyncLabels;
  PaintBox1.Invalidate;
end;

procedure TProgressBox.FormActivate(Sender: TObject);
begin
  if Cancel.CanFocus then
    Cancel.SetFocus;
  PaintBox1.Invalidate;
end;

procedure TProgressBox.FormDestroy(Sender: TObject);
begin
  LogLine('progress: destroyed');
end;

procedure TProgressBox.PaintBox1Paint(Sender: TObject);
var
  r: TRect;
  filled: Integer;
begin
  r := Rect(0, 0, PaintBox1.Width, PaintBox1.Height);
  PaintBox1.Canvas.Brush.Color := clBtnShadow;
  PaintBox1.Canvas.FillRect(r);
  if FTotal > 0 then
    filled := Round(PaintBox1.Width * EnsureRange(FPassed / FTotal, 0, 1))
  else
    filled := 0;
  if filled > 0 then
  begin
    PaintBox1.Canvas.Brush.Color := clHighlight;
    PaintBox1.Canvas.FillRect(Rect(0, 0, filled, PaintBox1.Height));
  end;
  PaintBox1.Canvas.Brush.Style := bsClear;
  PaintBox1.Canvas.Pen.Color := clWindowText;
  PaintBox1.Canvas.Rectangle(r);
  if FTotal > 0 then
    PaintBox1.Canvas.TextOut(4, 4, Format('%d / %d (%d%%)',
      [FPassed, FTotal, Round(100 * FPassed / FTotal)]))
  else
    PaintBox1.Canvas.TextOut(4, 4, 'working ...');
  if FCancelled then
  begin
    PaintBox1.Canvas.Pen.Color := clRed;
    PaintBox1.Canvas.MoveTo(0, 0);
    PaintBox1.Canvas.LineTo(PaintBox1.Width, PaintBox1.Height);
  end;
end;

procedure TProgressBox.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelClick');
    Exit;
  end;
  { 原版语义：置取消标志，由工作代码在下一个检查点退出并自己关窗 }
  FCancelled := True;
  Cancel.Enabled := False;
  FNote := 'Cancelling - finishing the current step ...';
  ReportLabel.Caption := FNote;
  LogLine('progress: cancel requested');
  WiredAction(Sender, 'CancelClick');
  if FTotal <= 0 then
  begin
    { 没有正在进行的操作：这个框只是被单独打开，直接关掉 }
    ModalResult := mrCancel;
    Close;
  end;
end;

function TProgressBox.ProgressText: string;
begin
  Result := Format('cancelled=%d passed=%d total=%d errors=%d note=%s',
    [Ord(FCancelled), FPassed, FTotal, FErrors, FNote]);
end;

initialization
  if GetClass('TProgressBox') = nil then
    RegisterClass(TProgressBox);

end.

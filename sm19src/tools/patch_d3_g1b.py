# -*- coding: utf-8 -*-
"""D-3 第一批（B）：uProgressBox + uVBrowser + uAddressDlg。CRLF、无 BOM。"""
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


U_PROGRESS = r"""unit uProgressBox;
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
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    FCancelled: Boolean;
    FPassed: Integer;
    FTotal: Integer;
    FErrors: Integer;
    FNote: string;
    FTitle: string;
    FStarted: TDateTime;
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
  todo: Integer;
  elapsed, leftSecs: Double;

  function SecsToText(ASecs: Double): string;
  var
    t: Int64;
  begin
    t := Round(ASecs);
    Result := Format('%.2d:%.2d:%.2d', [t div 3600, (t div 60) mod 60, t mod 60]);
  end;

begin
  todo := Max(0, FTotal - FPassed);
  Passed.Caption := IntToStr(FPassed);
  ToDo.Caption := IntToStr(todo);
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
    leftSecs := elapsed * (todo / FPassed);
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
"""

U_VBROWSER = r"""unit uVBrowser;
{$mode objfpc}{$H+}

{ D-3：VBrowser（原版 Internet 频道的 "Visual Browser" 窗口壳）。

  .lfm 里这张窗体只有两个 TImage（浏览界面截图的两态）和一个 Close 弹出菜单项，
  没有导航、没有内容区 —— 它本身就是原版那个图形化浏览器的外壳。本版没有浏览器
  进程通道，所以这里把「外壳」该有的语义做实：

    · MIcloseClick = 关这个窗口（ModalResult := mrCancel + Close）；
    · FormClose 记录关闭并把窗口真正释放（caFree）；它不参与主窗体的自动释放；
    · 不伪造图像：.lfm 里的空 TImage 保持原样。

  与 .lfm 一起构成完整行为，没有遗留的占位入口。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TVBrowser = class(TForm)
    Image1: TImage;
    Image2: TImage;
    PopupMenu1: TPopupMenu;
    MIclose: TMenuItem;
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure MIcloseClick(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    function StatusText: string;
  end;

var
  VBrowser: TVBrowser;

implementation

uses
  smsettings;

{$R *.lfm}

var
  VStatus: string = '';

procedure TVBrowser.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caFree;
  VStatus := 'closed';
  LogLine('vbrowser: closed');
end;

procedure TVBrowser.MIcloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIcloseClick');
    Exit;
  end;
  VStatus := 'Close menu item: closing the visual browser window';
  LogLine('vbrowser: ' + VStatus);
  ModalResult := mrCancel;
  WiredAction(Sender, 'MIcloseClick');
  Close;
end;

procedure TVBrowser.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TVBrowser.StatusText: string;
begin
  Result := VStatus;
end;

initialization
  if GetClass('TVBrowser') = nil then
    RegisterClass(TVBrowser);

end.
"""

U_ADDRESS = r"""unit uAddressDlg;
{$mode objfpc}{$H+}

{ D-3：AddressDlg（"Company" 联系信息窗）—— 真实现。

  .lfm 里只有两块只读 TMemo（Support / Company）和一个 KeyPreview 的 OnKeyDown，
  原版这个窗口就是拿来「看一眼联系信息」的。真实的键盘语义：

    · Esc   = 取消关闭（ModalResult := mrCancel）
    · Enter = 确认关闭（ModalResult := mrOk）
    · 其它键不吞，留给控件（只读 Memo 里的 Ctrl+C 复制照常工作）。

  没有可以「校验」的业务字段，所以不编造地址校验。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAddressDlg = class(TForm)
    Panel1: TPanel;
    ResellerLabel: TLabel;
    Label2: TLabel;
    Reseller: TMemo;
    Company: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    function StatusText: string;
  end;

var
  AddressDlg: TAddressDlg;

implementation

uses
  smsettings;

{$R *.lfm}

var
  AddrStatus: string = '';

procedure TAddressDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TAddressDlg.FormCreate(Sender: TObject);
begin
  AddrStatus := Format('FormCreate: %d support line(s), %d company line(s)',
    [Reseller.Lines.Count, Company.Lines.Count]);
  LogLine('addressdlg: ' + AddrStatus);
end;

procedure TAddressDlg.FormKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  case AKey of
    VK_ESCAPE:
      begin
        AKey := 0;
        AddrStatus := 'Esc: cancelled';
        LogLine('addressdlg: ' + AddrStatus);
        ModalResult := mrCancel;
        WiredAction(Sender, 'FormKeyDown');
        Close;
      end;
    VK_RETURN:
      begin
        AKey := 0;
        AddrStatus := 'Enter: confirmed';
        LogLine('addressdlg: ' + AddrStatus);
        ModalResult := mrOk;
        WiredAction(Sender, 'FormKeyDown');
        Close;
      end;
  else
    WiredAction(Sender, 'FormKeyDown');
  end;
end;

function TAddressDlg.StatusText: string;
begin
  Result := AddrStatus;
end;

initialization
  if GetClass('TAddressDlg') = nil then
    RegisterClass(TAddressDlg);

end.
"""

write_crlf("uProgressBox.pas", U_PROGRESS)
write_crlf("uVBrowser.pas", U_VBROWSER)
write_crlf("uAddressDlg.pas", U_ADDRESS)

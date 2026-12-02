unit uAddressDlg;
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

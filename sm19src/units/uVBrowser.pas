unit uVBrowser;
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

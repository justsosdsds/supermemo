unit uContributions;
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

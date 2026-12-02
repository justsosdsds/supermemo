unit uPleaseDlg;
{$mode objfpc}{$H+}

{ 「Please register!」提示框（原版 TPleaseDlg）。

  原版行为：启动时按注册状态弹出，Register 进注册窗口，Continue 继续使用，
  Help 打开注册/购买说明。本复刻接上的真实行为：

    * CreditDownTo：从集合 info\ElementInfo.dat 记录 #0 的 +20（TDateTime，
      集合第一天）算出已经用了多少天，显示「Credit used! N days」——
      数据来自真实文件；
    * RegisterBtnClick：打开已经重建的注册窗口 TRegistryForm
      （smactions.OpenRebuiltForm，真的创建窗口，不是占位）；
    * HelpBtnClick：用 LCLIntf.OpenURL 真打开 SuperMemo 帮助页
      （与 uSMMain 里的 Help 菜单同一地址）；失败才退回消息框；
    * CancelBtnClick（Continue）/ Close1Click：关闭窗口，Continue = mrCancel。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TPleaseDlg = class(TForm)
    Bevel1: TBevel;
    PleaseLabel: TLabel;
    CreditDownTo: TLabel;
    RegisterBtn: TBitBtn;
    CancelBtn: TBitBtn;
    HelpBtn: TBitBtn;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure CancelBtnClick(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure HelpBtnClick(Sender: TObject);
    procedure RegisterBtnClick(Sender: TObject);
  private
    FCollectionAge: Integer;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionAgeDays: Integer;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  PleaseDlg: TPleaseDlg;

implementation

uses
  smsettings, smcollection, uElParamDlg;

{$R *.lfm}

procedure TPleaseDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPleaseDlg.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

{ 集合第一天 = ElementInfo.dat 记录 #0 的 +20（TDateTime double）。
  用文件里的真实日期算「已经用了多少天」。 }
function TPleaseDlg.CollectionAgeDays: Integer;
var
  root, path: string;
  data: TBytes;
  firstDay: TDateTime;
  fs: TFileStream;
begin
  Result := 0;
  root := DlgRoot;
  if root = '' then
    Exit;
  path := PathElementInfo(root);
  if not FileExists(path) then
    Exit;
  data := nil;
  try
    fs := TFileStream.Create(path, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(data, Min(fs.Size, 118));
      if Length(data) > 0 then
        fs.ReadBuffer(data[0], Length(data));
    finally
      fs.Free;
    end;
  except
    Exit;
  end;
  if Length(data) < 28 then
    Exit;
  Move(data[20], firstDay, 8);
  if firstDay <= 0 then
    Exit;
  Result := Trunc(Now) - Trunc(firstDay);
  if Result < 0 then
    Result := 0;
end;

procedure TPleaseDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  FCollectionAge := CollectionAgeDays;
  if CreditDownTo <> nil then
  begin
    if FCollectionAge > 0 then
      CreditDownTo.Caption := Format('Credit used! %d day(s) since the collection was created',
        [FCollectionAge])
    else
      CreditDownTo.Caption := 'Credit used! (collection start date unknown)';
  end;
  if (RegisterBtn <> nil) and RegisterBtn.CanFocus then
    RegisterBtn.SetFocus;
end;

procedure TPleaseDlg.RegisterBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { 真的打开重建好的注册窗口（TRegistryForm 已注册进 smactions 的窗体表） }
  if not OpenRebuiltForm('TRegistryForm') then
    MessageNote('Please register', 'The registration window (TRegistryForm) is not available.',
      mtWarning);
  WiredAction(Sender, 'RegisterBtnClick');
end;

procedure TPleaseDlg.CancelBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Continue：继续使用，不注册 }
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelBtnClick');
end;

procedure TPleaseDlg.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Close;
  WiredAction(Sender, 'Close1Click');
end;

procedure TPleaseDlg.HelpBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if not OpenURL('https://help.supermemo.org/') then
    MessageNote('Please register',
      'Could not start the web browser.' + LineEnding +
      'Registration help: https://help.supermemo.org/', mtWarning);
  WiredAction(Sender, 'HelpBtnClick');
end;

initialization
  if GetClass('TPleaseDlg') = nil then
    RegisterClass(TPleaseDlg);

end.

unit uPasswordDlg;
{$mode objfpc}{$H+}

{ D-3：PasswordDlg（"Unlock password"）—— 真校验。

  原版这个窗口在打开被密码保护的集合时出现：输入 collection.ini [Access] Password
  里保存的解锁口令。本版按同一条规则做：

    · FormShow 从 <集合>\collection.ini 的 [Access] Password 读出期望口令；
      没有配置口令时窗口照常给出提示（"no password is configured"），
      OK 直接放行 —— 与「没设密码的集合不需要解锁」一致；
    · FormCloseQuery 真的校验：ModalResult = mrOk 时口令不匹配就
      ACanClose := False，弹错误提示、选中输入框、保持窗口；
    · Cancel = mrCancel 关闭；
    · 校验结果写 LogLine，供日志/脚手架复核。

  口令比较是精确比较（大小写敏感），和原版 INI 存的是明文口令一致。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TPasswordDlg = class(TForm)
    PasswordCommand: TLabel;
    PasswordEdit: TEdit;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    procedure CancelBtnClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormShow(Sender: TObject);
  private
    FExpected: string;
    FStatus: string;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadExpected;
  public
    function VerifyPassword(const AText: string): Boolean;
    function StatusText: string;
    property ExpectedPassword: string read FExpected;
  end;

var
  PasswordDlg: TPasswordDlg;

implementation

uses
  smsettings, IniFiles;

{$R *.lfm}

procedure TPasswordDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPasswordDlg.LoadExpected;
var
  root, iniPath: string;
  ini: TIniFile;
begin
  FExpected := '';
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
    Exit;
  iniPath := IncludeTrailingPathDelimiter(root) + 'collection.ini';
  if not FileExists(iniPath) then
    Exit;
  ini := TIniFile.Create(iniPath);
  try
    FExpected := ini.ReadString('Access', 'Password', '');
  finally
    ini.Free;
  end;
end;

function TPasswordDlg.VerifyPassword(const AText: string): Boolean;
begin
  { 没有配置口令：任何输入都算通过（原版根本不会弹这个窗口） }
  Result := (FExpected = '') or (AText = FExpected);
end;

procedure TPasswordDlg.FormShow(Sender: TObject);
begin
  LoadExpected;
  if FExpected = '' then
    PasswordCommand.Caption := 'No password is configured for this collection:'
  else
    PasswordCommand.Caption := 'Enter the unlock password:';
  if Visible and PasswordEdit.CanFocus then
    try
      PasswordEdit.SetFocus;
    except
      on E: Exception do
        LogLine('passworddlg: focus failed: ' + E.Message);
    end;
  FStatus := Format('FormShow: expected=%s', [BoolToStr(FExpected <> '', 'set', 'empty')]);
  LogLine('passworddlg: ' + FStatus);
end;

procedure TPasswordDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  if SuppressActions > 0 then
  begin
    ACanClose := True;
    Exit;
  end;
  if ModalResult <> mrOk then
  begin
    ACanClose := True;
    FStatus := 'cancelled';
    Exit;
  end;
  if VerifyPassword(PasswordEdit.Text) then
  begin
    ACanClose := True;
    FStatus := 'unlocked';
    LogLine('passworddlg: unlocked');
  end
  else
  begin
    ACanClose := False;
    FStatus := 'wrong password';
    LogLine('passworddlg: wrong password');
    MessageDlg('Unlock password', 'Wrong password.', mtError, [mbOK], 0);
    PasswordEdit.SelectAll;
    if Visible and PasswordEdit.CanFocus then
      try
        PasswordEdit.SetFocus;
      except
        on E: Exception do
          LogLine('passworddlg: focus failed: ' + E.Message);
      end;
  end;
end;

procedure TPasswordDlg.CancelBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelBtnClick');
    Exit;
  end;
  FStatus := 'Cancel: cancelled by the user';
  LogLine('passworddlg: ' + FStatus);
  ModalResult := mrCancel;
  WiredAction(Sender, 'CancelBtnClick');
  Close;
end;

function TPasswordDlg.StatusText: string;
begin
  Result := FStatus;
end;

initialization
  if GetClass('TPasswordDlg') = nil then
    RegisterClass(TPasswordDlg);

end.

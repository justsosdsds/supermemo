unit uPasswordDialog;
{$mode objfpc}{$H+}

{ 口令对话框（Stage D-1 接线）。

  .lfm 里是单行 Edit + Add / Remove / Remove all 三个按钮 + OK。
  这是 SuperMemo 的「集合口令」管理/校验窗：口令存在设置文件
  sm19settings.ini 的 [Access] 段（Options : Access 的 PasswordEdit 也写这里）。

  本版真做的：
    · 打开时真的从 ini 读口令表（Password1..N，并兼容 Options 写的单值 Password）；
    · OK：校验输入 —— 表里没有口令时第一条输入即成为口令（明说），
      有口令时必须完全匹配，否则提示并全选重输；
    · Add：校验（长度 >= 4、不能重复）后真的写盘；
    · Remove / Remove all：**先确认**再真的删；
    · Edit 真按 '*' 回显，并按内容启用/禁用三个按钮（.lfm 默认全灰）。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TPasswordDialog = class(TForm)
    OKButton: TButton;
    CancelButton: TButton;
    GroupBox1: TGroupBox;
    Edit: TEdit;
    AddButton: TButton;
    RemoveButton: TButton;
    RemoveAllButton: TButton;
    procedure AddButtonClick(Sender: TObject);
    procedure EditChange(Sender: TObject);
    procedure OKButtonClick(Sender: TObject);
    procedure RemoveAllButtonClick(Sender: TObject);
    procedure RemoveButtonClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadPasswords;
    procedure SavePasswords;
    procedure SyncButtons;
    function MatchesPassword(const AValue: string): Boolean;
  protected
    { .lfm 里没有 OnShow/OnCreate —— 用 DoShow 在窗体真正显示前补初始化，
      这样 smsettings.LoadFormFromIni 恢复的文本也能被算进去。 }
    procedure DoShow; override;
  private
    FPasswords: TStringList;
    FLastVerdict: string;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { 验证脚手架：口令表规模与最近一次 OK 的判定 }
    function PasswordCount: Integer;
    function LastVerdict: string;
  end;

var
  PasswordDialog: TPasswordDialog;

implementation

uses
  IniFiles, smsettings;

{$R *.lfm}

const
  PW_SECTION = 'Access';
  PW_SINGLE = 'Password';
  PW_PREFIX = 'Password';
  PW_COUNT = 'PasswordCount';
  PW_MIN_LEN = 4;

procedure TPasswordDialog.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

constructor TPasswordDialog.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPasswords := TStringList.Create;
  FPasswords.CaseSensitive := True;
  FLastVerdict := '';
end;

destructor TPasswordDialog.Destroy;
begin
  FPasswords.Free;
  FPasswords := nil;
  inherited Destroy;
end;

procedure TPasswordDialog.LoadPasswords;
var
  ini: TIniFile;
  i, n: Integer;
  v: string;
begin
  FPasswords.Clear;
  if not FileExists(SettingsFilePath) then
    Exit;
  ini := TIniFile.Create(SettingsFilePath);
  try
    n := ini.ReadInteger(PW_SECTION, PW_COUNT, 0);
    for i := 1 to n do
    begin
      v := ini.ReadString(PW_SECTION, PW_PREFIX + IntToStr(i), '');
      if v <> '' then
        FPasswords.Add(v);
    end;
    { Options : Access 的 PasswordEdit 存的是单值；表为空时把它当第一条 }
    if FPasswords.Count = 0 then
    begin
      v := ini.ReadString(PW_SECTION, PW_SINGLE, '');
      if v <> '' then
        FPasswords.Add(v);
    end;
  finally
    ini.Free;
  end;
  LogLine(Format('password: loaded %d entries from %s', [FPasswords.Count, SettingsFilePath]));
end;

procedure TPasswordDialog.SavePasswords;
var
  ini: TIniFile;
  i: Integer;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteInteger(PW_SECTION, PW_COUNT, FPasswords.Count);
    for i := 1 to FPasswords.Count do
      ini.WriteString(PW_SECTION, PW_PREFIX + IntToStr(i), FPasswords[i - 1]);
    { 清掉可能残留的多余键 }
    for i := FPasswords.Count + 1 to FPasswords.Count + 32 do
      if ini.ValueExists(PW_SECTION, PW_PREFIX + IntToStr(i)) then
        ini.DeleteKey(PW_SECTION, PW_PREFIX + IntToStr(i));
    if FPasswords.Count = 0 then
      ini.WriteString(PW_SECTION, PW_SINGLE, '');
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  LogLine(Format('password: saved %d entries', [FPasswords.Count]));
end;

procedure TPasswordDialog.SyncButtons;
var
  has: Boolean;
begin
  has := Edit.Text <> '';
  OKButton.Enabled := has;
  AddButton.Enabled := has;
  RemoveButton.Enabled := has and (FPasswords.Count > 0);
  RemoveAllButton.Enabled := FPasswords.Count > 0;
end;

function TPasswordDialog.MatchesPassword(const AValue: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to FPasswords.Count - 1 do
    if FPasswords[i] = AValue then
      Exit(True);
end;

procedure TPasswordDialog.DoShow;
begin
  inherited DoShow;
  Inc(SuppressActions);
  try
    Edit.PasswordChar := '*';
    LoadPasswords;
    Edit.Text := '';
    FLastVerdict := '';
  finally
    Dec(SuppressActions);
  end;
  SyncButtons;
  if FPasswords.Count = 0 then
    GroupBox1.Caption := 'Password (no password set yet: the first one you enter becomes it)'
  else
    GroupBox1.Caption := Format('Password (%d stored)', [FPasswords.Count]);
  Edit.SetFocus;
end;

procedure TPasswordDialog.EditChange(Sender: TObject);
begin
  { 使能状态属于「.lfm 默认 Enabled=False 的补全」，必须无条件发生；
    真正的动作在守卫之后。 }
  SyncButtons;
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'EditChange');
    Exit;
  end;
  WiredAction(Sender, 'EditChange');
end;

procedure TPasswordDialog.OKButtonClick(Sender: TObject);
var
  typed: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKButtonClick');
    Exit;
  end;
  typed := Edit.Text;
  FLastVerdict := '';
  if typed = '' then
  begin
    FLastVerdict := 'empty';
    MessageDlg('Password', 'Enter the password first.', mtWarning, [mbOK], 0);
    Edit.SetFocus;
    WiredAction(Sender, 'OKButtonClick');
    Exit;
  end;
  if FPasswords.Count = 0 then
  begin
    { 表空：第一条输入就是口令，真的落盘，并明确告知 }
    if Length(typed) < PW_MIN_LEN then
    begin
      FLastVerdict := 'too-short';
      MessageDlg('Password', Format('A password must be at least %d characters long.',
        [PW_MIN_LEN]), mtWarning, [mbOK], 0);
      Edit.SetFocus;
      WiredAction(Sender, 'OKButtonClick');
      Exit;
    end;
    FPasswords.Add(typed);
    SavePasswords;
    FLastVerdict := 'bootstrap';
    LogLine('password: first password stored (bootstrap)');
    ModalResult := mrOk;
    WiredAction(Sender, 'OKButtonClick');
    Exit;
  end;
  if MatchesPassword(typed) then
  begin
    FLastVerdict := 'match';
    LogLine('password: match');
    ModalResult := mrOk;
  end
  else
  begin
    FLastVerdict := 'mismatch';
    LogLine('password: mismatch');
    MessageDlg('Password', 'The password is not correct.', mtError, [mbOK], 0);
    Edit.SelectAll;
    Edit.SetFocus;
  end;
  WiredAction(Sender, 'OKButtonClick');
end;

procedure TPasswordDialog.AddButtonClick(Sender: TObject);
var
  pw: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AddButtonClick');
    Exit;
  end;
  pw := Edit.Text;
  if Length(pw) < PW_MIN_LEN then
  begin
    MessageDlg('Password', Format('A password must be at least %d characters long.',
      [PW_MIN_LEN]), mtWarning, [mbOK], 0);
    Edit.SetFocus;
    WiredAction(Sender, 'AddButtonClick');
    Exit;
  end;
  if MatchesPassword(pw) then
  begin
    MessageDlg('Password', 'That password is already in the list.', mtInformation,
      [mbOK], 0);
    Edit.SetFocus;
    WiredAction(Sender, 'AddButtonClick');
    Exit;
  end;
  FPasswords.Add(pw);
  SavePasswords;
  Edit.Text := '';
  SyncButtons;
  GroupBox1.Caption := Format('Password (%d stored)', [FPasswords.Count]);
  Edit.SetFocus;
  LogLine('password: added entry');
  WiredAction(Sender, 'AddButtonClick');
end;

procedure TPasswordDialog.RemoveButtonClick(Sender: TObject);
var
  pw: string;
  i: Integer;
  removed: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RemoveButtonClick');
    Exit;
  end;
  pw := Edit.Text;
  removed := False;
  { Remove 有两种用法：输入框里有内容就删那一条，否则删最后一条（原版按钮总是
    作用于「当前选中/输入的口令」；没有列表控件，所以用输入内容定位）。 }
  if pw = '' then
  begin
    MessageDlg('Password', 'Type the password you want to remove.', mtInformation,
      [mbOK], 0);
    Edit.SetFocus;
    WiredAction(Sender, 'RemoveButtonClick');
    Exit;
  end;
  if MessageDlg('Password', 'Remove this password from the list?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('password: remove cancelled');
    WiredAction(Sender, 'RemoveButtonClick');
    Exit;
  end;
  for i := FPasswords.Count - 1 downto 0 do
    if FPasswords[i] = pw then
    begin
      FPasswords.Delete(i);
      removed := True;
      Break;
    end;
  if removed then
  begin
    SavePasswords;
    Edit.Text := '';
    SyncButtons;
    GroupBox1.Caption := Format('Password (%d stored)', [FPasswords.Count]);
    LogLine('password: removed entry');
  end
  else
  begin
    MessageDlg('Password', 'That password is not in the list.', mtWarning, [mbOK], 0);
    Edit.SetFocus;
  end;
  WiredAction(Sender, 'RemoveButtonClick');
end;

procedure TPasswordDialog.RemoveAllButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RemoveAllButtonClick');
    Exit;
  end;
  if FPasswords.Count = 0 then
  begin
    LogLine('password: remove-all skipped (empty)');
    WiredAction(Sender, 'RemoveAllButtonClick');
    Exit;
  end;
  if MessageDlg('Password', Format('Remove all %d passwords? SuperMemo will no longer '
    + 'ask for a password to open the collection.', [FPasswords.Count]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('password: remove-all cancelled');
    WiredAction(Sender, 'RemoveAllButtonClick');
    Exit;
  end;
  FPasswords.Clear;
  SavePasswords;
  SyncButtons;
  GroupBox1.Caption := 'Password (no password set)';
  LogLine('password: removed all entries');
  WiredAction(Sender, 'RemoveAllButtonClick');
end;

function TPasswordDialog.PasswordCount: Integer;
begin
  Result := FPasswords.Count;
end;

function TPasswordDialog.LastVerdict: string;
begin
  Result := FLastVerdict;
end;

initialization
  if GetClass('TPasswordDialog') = nil then
    RegisterClass(TPasswordDialog);

end.

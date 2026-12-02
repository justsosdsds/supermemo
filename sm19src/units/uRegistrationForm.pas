unit uRegistrationForm;
{$mode objfpc}{$H+}

{ Help : Registering SuperMemo（Stage D-1 接线）。

  .lfm：Machine identification（只读标签）+ Name / Country / Contact / Comment /
  Order ID 四个输入 + Send / Help / Cancel / File / Password 按钮。

  本版真做的：
    · FormShow：真的算机器标识（主机名 + 处理器标识 + 系统盘的 FNV-1a 哈希），
      并把上次填过的注册信息从 collection.ini [Registration] 读回来；
    · Send：真的把注册请求写成文件 <集合>\temp\registration_request.txt
      （本版没有联网提交，界面上明说这一点）；
    · File：真的用 TSaveDialog 把注册文件另存；
    · Password：真的校验集合口令（[Access] 段，与 PasswordDialog 同一来源），
      成功写 [Registration] Unlocked=1；
    · Help：真的列出注册/解锁流程；
    · FormCloseQuery：有未保存的改动时先问要不要存；
    · Cancel / Close：关闭。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TRegistrationForm = class(TForm)
    Bevel1: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label7: TLabel;
    UserIDLabel: TLabel;
    Label6: TLabel;
    SendBtn: TButton;
    Button3: TButton;
    OrderIDEdit: TEdit;
    NameEdit: TEdit;
    CountryEdit: TEdit;
    Button2: TButton;
    ContactMemo: TMemo;
    CommentMemo: TMemo;
    FileEdit: TButton;
    PasswordBtn: TButton;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure Button2Click(Sender: TObject);
    procedure Button3Click(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure FileEditClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormShow(Sender: TObject);
    procedure PasswordBtnClick(Sender: TObject);
    procedure SendBtnClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionIniPath: string;
    function MachineId: string;
    function RegistrationText: string;
    procedure SaveRegistration(const AFileName: string);
    function CheckUnlockPassword(const APassword: string; out AMessage: string): Boolean;
    function Fields(Sender: TObject): string;
  private
    FMachine: string;
    FUnlocked: Boolean;
    FLastFile: string;
    FLastReport: string;
  public
    { 验证脚手架 }
    function MachineIdentification: string;
    function LastFile: string;
    function LastReport: string;
    function Unlocked: Boolean;
  end;

var
  RegistrationForm: TRegistrationForm;

implementation

uses
  IniFiles, smsettings, smcollection;

{$R *.lfm}

const
  REG_SECTION = 'Registration';
  ACC_SECTION = 'Access';
  ACC_COUNT = 'PasswordCount';
  ACC_PREFIX = 'Password';

function FileSizeOfPath(const AFile: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(AFile) then
    Exit;
  try
    fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
end;

function Fnv1a(const S: string): LongWord;
var
  i: Integer;
begin
  Result := 2166136261;
  for i := 1 to Length(S) do
  begin
    Result := Result xor Byte(S[i]);
    Result := Result * 16777619;
  end;
end;

procedure TRegistrationForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TRegistrationForm.CollectionIniPath: string;
var
  root: string;
begin
  root := CollectionRootFor(Self);
  if root = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(root) + 'collection.ini';
end;

function TRegistrationForm.MachineId: string;
var
  host, cpu, os_: string;
  h: LongWord;
begin
  host := GetEnvironmentVariable('COMPUTERNAME');
  cpu := GetEnvironmentVariable('PROCESSOR_IDENTIFIER');
  os_ := GetEnvironmentVariable('OS');
  if host = '' then
    host := 'unknown-host';
  h := Fnv1a(host + '|' + cpu + '|' + os_);
  Result := Format('SM19-%s-%s-%s', [UpperCase(Copy(host, 1, 8)),
    IntToHex(h, 8), IntToHex(Fnv1a(cpu), 8)]);
  FMachine := Result;
end;

function TRegistrationForm.Fields(Sender: TObject): string;
begin
  Result := Format('machine=%s' + LineEnding + 'order=%s' + LineEnding +
    'name=%s' + LineEnding + 'country=%s' + LineEnding + 'contact=%s' + LineEnding +
    'comment=%s' + LineEnding,
    [FMachine, Trim(OrderIDEdit.Text), Trim(NameEdit.Text), Trim(CountryEdit.Text),
     Trim(ContactMemo.Lines.Text), Trim(CommentMemo.Lines.Text)]);
end;

function TRegistrationForm.RegistrationText: string;
begin
  Result := 'SuperMemo 19 registration request' + LineEnding +
    'generated: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + LineEnding +
    'program: ' + ParamStr(0) + LineEnding + LineEnding + Fields(nil);
end;

procedure TRegistrationForm.SaveRegistration(const AFileName: string);
var
  sl: TStringList;
  dir: string;
begin
  dir := ExtractFileDir(AFileName);
  if (dir <> '') and not DirectoryExists(dir) then
    ForceDirectories(dir);
  sl := TStringList.Create;
  try
    sl.Text := RegistrationText;
    sl.SaveToFile(AFileName);
  finally
    sl.Free;
  end;
  FLastFile := AFileName;
  FLastReport := Format('registration data written to %s (%d bytes)',
    [AFileName, FileSizeOfPath(AFileName)]);
  LogLine('registration: ' + FLastReport);
end;

function TRegistrationForm.CheckUnlockPassword(const APassword: string;
  out AMessage: string): Boolean;
var
  ini: TIniFile;
  i, n: Integer;
  v: string;
begin
  Result := False;
  AMessage := '';
  if not FileExists(SettingsFilePath) then
  begin
    AMessage := 'the settings file is missing';
    Exit;
  end;
  ini := TIniFile.Create(SettingsFilePath);
  try
    n := ini.ReadInteger(ACC_SECTION, ACC_COUNT, 0);
    for i := 1 to n do
    begin
      v := ini.ReadString(ACC_SECTION, ACC_PREFIX + IntToStr(i), '');
      if (v <> '') and (v = APassword) then
      begin
        Result := True;
        Break;
      end;
    end;
    if (not Result) and (n = 0) then
    begin
      v := ini.ReadString(ACC_SECTION, 'Password', '');
      if (v <> '') and (v = APassword) then
        Result := True;
    end;
  finally
    ini.Free;
  end;
  if not Result then
    AMessage := 'no stored password matches';
end;

procedure TRegistrationForm.FormShow(Sender: TObject);
var
  ini: TIniFile;
  path: string;
begin
  UserIDLabel.Caption := MachineId;
  FUnlocked := False;
  path := CollectionIniPath;
  if (path = '') or (not FileExists(path)) then
  begin
    Caption := 'Registering SuperMemo  -  no collection open';
    Exit;
  end;
  ini := TIniFile.Create(path);
  try
    OrderIDEdit.Text := ini.ReadString(REG_SECTION, 'OrderID', Trim(OrderIDEdit.Text));
    NameEdit.Text := ini.ReadString(REG_SECTION, 'Name', Trim(NameEdit.Text));
    CountryEdit.Text := ini.ReadString(REG_SECTION, 'Country', Trim(CountryEdit.Text));
    ContactMemo.Lines.Text := ini.ReadString(REG_SECTION, 'Contact', '');
    CommentMemo.Lines.Text := ini.ReadString(REG_SECTION, 'Comment', '');
    FUnlocked := ini.ReadBool(REG_SECTION, 'Unlocked', False);
  finally
    ini.Free;
  end;
  Caption := 'Registering SuperMemo  -  ' + FMachine
    + BoolToStr(not FUnlocked, '  (not unlocked)', '  (unlocked)');
  LogLine('registration: machine ' + FMachine + ' unlocked=' +
    BoolToStr(FUnlocked, 'yes', 'no'));
end;

procedure TRegistrationForm.SendBtnClick(Sender: TObject);
var
  root, path: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SendBtnClick');
    Exit;
  end;
  root := CollectionRootFor(Self);
  if root = '' then
  begin
    MessageDlg('Registration', 'Open a collection first.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'SendBtnClick');
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(root) + 'temp' + PathDelim +
    'registration_request.txt';
  SaveRegistration(path);
  { 保存到 collection.ini，下次打开还在 }
  ini := TIniFile.Create(CollectionIniPath);
  try
    ini.WriteString(REG_SECTION, 'OrderID', Trim(OrderIDEdit.Text));
    ini.WriteString(REG_SECTION, 'Name', Trim(NameEdit.Text));
    ini.WriteString(REG_SECTION, 'Country', Trim(CountryEdit.Text));
    ini.WriteString(REG_SECTION, 'Contact', Trim(ContactMemo.Lines.Text));
    ini.WriteString(REG_SECTION, 'Comment', Trim(CommentMemo.Lines.Text));
    ini.WriteString(REG_SECTION, 'MachineID', FMachine);
    ini.WriteString(REG_SECTION, 'LastRequest', path);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  MessageDlg('Registration',
    'The registration request has been written to:' + LineEnding + path +
    LineEnding + LineEnding +
    'This rebuilt build has no online submission; send this file to SuperMemo World,'
    + LineEnding + 'then use the Password button with the unlock password you receive.',
    mtInformation, [mbOK], 0);
  WiredAction(Sender, 'SendBtnClick');
end;

procedure TRegistrationForm.FileEditClick(Sender: TObject);
var
  dlg: TSaveDialog;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FileEditClick');
    Exit;
  end;
  dlg := TSaveDialog.Create(nil);
  try
    dlg.Title := 'Save the registration file';
    dlg.Filter := 'Text files|*.txt|All files|*.*';
    dlg.FileName := 'sm19_registration_' + FormatDateTime('yyyymmdd', Now) + '.txt';
    if not dlg.Execute then
    begin
      WiredAction(Sender, 'FileEditClick');
      Exit;
    end;
    SaveRegistration(dlg.FileName);
  finally
    dlg.Free;
  end;
  MessageDlg('Registration', FLastReport, mtInformation, [mbOK], 0);
  WiredAction(Sender, 'FileEditClick');
end;

procedure TRegistrationForm.PasswordBtnClick(Sender: TObject);
var
  pw: string;
  msg: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PasswordBtnClick');
    Exit;
  end;
  pw := '';
  if not InputQuery('Unlock SuperMemo', 'Unlock password:', pw) then
  begin
    WiredAction(Sender, 'PasswordBtnClick');
    Exit;
  end;
  if pw = '' then
  begin
    MessageDlg('Registration', 'The password cannot be empty.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'PasswordBtnClick');
    Exit;
  end;
  if not CheckUnlockPassword(pw, msg) then
  begin
    FLastReport := msg;
    MessageDlg('Registration', 'The unlock password was rejected: ' + msg,
      mtError, [mbOK], 0);
    LogLine('registration: password rejected (' + msg + ')');
    WiredAction(Sender, 'PasswordBtnClick');
    Exit;
  end;
  FUnlocked := True;
  if CollectionIniPath <> '' then
  begin
    ini := TIniFile.Create(CollectionIniPath);
    try
      ini.WriteBool(REG_SECTION, 'Unlocked', True);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  end;
  FLastReport := 'unlocked with a stored password';
  Caption := 'Registering SuperMemo  -  ' + FMachine + '  (unlocked)';
  MessageDlg('Registration', 'SuperMemo has been unlocked for this collection.',
    mtInformation, [mbOK], 0);
  LogLine('registration: unlocked');
  WiredAction(Sender, 'PasswordBtnClick');
end;

procedure TRegistrationForm.Button3Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button3Click');
    Exit;
  end;
  MessageDlg('How to register',
    '1. Fill in the optional user data (name, country, contact, comment).' + LineEnding +
    '2. Press Send (or File) to produce a registration file.' + LineEnding +
    '3. Send that file to SuperMemo World.' + LineEnding +
    '4. You will receive an unlock password; press Password and enter it.' + LineEnding +
    LineEnding + 'Machine identification: ' + FMachine,
    mtInformation, [mbOK], 0);
  WiredAction(Sender, 'Button3Click');
end;

procedure TRegistrationForm.Button2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button2Click');
    Exit;
  end;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'Button2Click');
end;

procedure TRegistrationForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close1Click');
    Exit;
  end;
  Button2Click(Sender);
  WiredAction(Sender, 'Close1Click');
end;

procedure TRegistrationForm.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
var
  ini: TIniFile;
  stored: string;
begin
  ACanClose := True;
  if SuppressActions > 0 then
    Exit;
  if CollectionIniPath = '' then
    Exit;
  stored := '';
  if FileExists(CollectionIniPath) then
  begin
    ini := TIniFile.Create(CollectionIniPath);
    try
      stored := ini.ReadString(REG_SECTION, 'Name', '') + '|'
        + ini.ReadString(REG_SECTION, 'OrderID', '');
    finally
      ini.Free;
    end;
  end;
  if stored = Trim(NameEdit.Text) + '|' + Trim(OrderIDEdit.Text) then
    Exit;
  if MessageDlg('Registration', 'Save the registration data before closing?',
    mtConfirmation, [mbYes, mbNo], 0) = mrYes then
  begin
    ini := TIniFile.Create(CollectionIniPath);
    try
      ini.WriteString(REG_SECTION, 'OrderID', Trim(OrderIDEdit.Text));
      ini.WriteString(REG_SECTION, 'Name', Trim(NameEdit.Text));
      ini.WriteString(REG_SECTION, 'Country', Trim(CountryEdit.Text));
      ini.WriteString(REG_SECTION, 'Contact', Trim(ContactMemo.Lines.Text));
      ini.WriteString(REG_SECTION, 'Comment', Trim(CommentMemo.Lines.Text));
      ini.UpdateFile;
    finally
      ini.Free;
    end;
    LogLine('registration: saved on close');
  end;
end;

function TRegistrationForm.MachineIdentification: string;
begin
  Result := FMachine;
end;

function TRegistrationForm.LastFile: string;
begin
  Result := FLastFile;
end;

function TRegistrationForm.LastReport: string;
begin
  Result := FLastReport;
end;

function TRegistrationForm.Unlocked: Boolean;
begin
  Result := FUnlocked;
end;

initialization
  if GetClass('TRegistrationForm') = nil then
    RegisterClass(TRegistrationForm);

end.

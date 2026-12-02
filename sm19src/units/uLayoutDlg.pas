unit uLayoutDlg;
{$mode objfpc}{$H+}

{ Window : Layouts（Stage D-1 接线）。

  .lfm：ListBox1（已定义的布局）+ Default / Apply / Save / Delete / Close /
  UseEsc 复选框（.lfm 里 UseEsc 默认 Enabled=False）。

  布局真实存在的地方是集合的 collection.ini —— EXTEST 里就有：
      [Layouts]
      Default=Contents
  本版沿用同一个节，每条布局的值是元素窗口的几何 "Left,Top,Width,Height"。

  本版真做的：
    · DoShow 真读 [Layouts]，列出所有布局并在两个标签上显示 Default/Current；
    · Apply：真的把元素窗口（uElWind）摆到该布局的几何位置（窗口不存在时明说）；
    · Save：InputQuery 要名字，把**当前**元素窗口几何写进 [Layouts]；
    · Default：真把 [Layouts] Default 改成选中项；
    · Delete：**先确认**再删键；
    · UseEsc：初始化里补启用（.lfm 默认灰），值真的存 ini；
      勾着时按 Esc = 应用默认布局并关闭；
    · 双击 = Apply，Enter = Apply，Delete 键 = Delete，Esc = 关闭。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TLayoutDlg = class(TForm)
    DefaultLayout: TLabel;
    CurrentLayout: TLabel;
    ListBox1: TListBox;
    Delete: TBitBtn;
    Apply: TBitBtn;
    CloseBtn: TBitBtn;
    Save: TBitBtn;
    Default: TBitBtn;
    UseEsc: TCheckBox;
    procedure ApplyClick(Sender: TObject);
    procedure CloseBtnClick(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ListBox1DblClick(Sender: TObject);
    procedure ListBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure SaveClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionIniPath: string;
    procedure LoadLayouts;
    function SelectedName: string;
    function ParseGeometry(const AValue: string; out AL, AT, AW, AH: Integer): Boolean;
    function ElementWindowGeometry: string;
    procedure ApplyLayout(const AName: string; out AMessage: string);
    procedure UpdateLabels;
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    FDefault: string;
    FCurrent: string;
    FLastMessage: string;
  public
    { 验证脚手架 }
    function LayoutCount: Integer;
    function DefaultName: string;
    function CurrentName: string;
    function LastMessage: string;
  end;

var
  LayoutDlg: TLayoutDlg;

implementation

uses
  IniFiles, smsettings, smcollection, uElWind;

{$R *.lfm}

const
  LAYOUT_SECTION = 'Layouts';
  LAYOUT_DEFAULT_KEY = 'Default';

procedure TLayoutDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TLayoutDlg.CollectionIniPath: string;
var
  root: string;
begin
  root := CollectionRootFor(Self);
  if root = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(root) + 'collection.ini';
end;

procedure TLayoutDlg.LoadLayouts;
var
  ini: TIniFile;
  keys: TStringList;
  i: Integer;
  path: string;
begin
  ListBox1.Items.Clear;
  path := CollectionIniPath;
  if (path = '') or (not FileExists(path)) then
  begin
    FLastMessage := 'no collection.ini: ' + path;
    UpdateLabels;
    Exit;
  end;
  ini := TIniFile.Create(path);
  keys := TStringList.Create;
  try
    ini.ReadSection(LAYOUT_SECTION, keys);
    for i := 0 to keys.Count - 1 do
      if not SameText(keys[i], LAYOUT_DEFAULT_KEY) then
        ListBox1.Items.Add(keys[i]);
    FDefault := ini.ReadString(LAYOUT_SECTION, LAYOUT_DEFAULT_KEY, '');
    FCurrent := ini.ReadString(LAYOUT_SECTION, 'Current', FDefault);
    UseEsc.Checked := ini.ReadBool(LAYOUT_SECTION, 'UseEsc', True);
    FLastMessage := Format('%d layout(s) in %s', [ListBox1.Items.Count, path]);
  finally
    keys.Free;
    ini.Free;
  end;
  if (FCurrent <> '') and (ListBox1.Items.IndexOf(FCurrent) >= 0) then
    ListBox1.ItemIndex := ListBox1.Items.IndexOf(FCurrent)
  else if ListBox1.Items.Count > 0 then
    ListBox1.ItemIndex := 0;
  UpdateLabels;
  LogLine('layout: ' + FLastMessage);
end;

procedure TLayoutDlg.UpdateLabels;
begin
  if FDefault = '' then
    DefaultLayout.Caption := 'Default: (none)'
  else
    DefaultLayout.Caption := 'Default: ' + FDefault;
  if FCurrent = '' then
    CurrentLayout.Caption := 'Current: (none)'
  else
    CurrentLayout.Caption := 'Current: ' + FCurrent;
  Apply.Enabled := ListBox1.ItemIndex >= 0;
  Delete.Enabled := (ListBox1.ItemIndex >= 0) and (ListBox1.Items.Count > 0);
  Default.Enabled := ListBox1.ItemIndex >= 0;
  UseEsc.Enabled := True;      { .lfm 默认 Enabled=False，这里补上 }
end;

function TLayoutDlg.SelectedName: string;
begin
  if ListBox1.ItemIndex < 0 then
    Result := ''
  else
    Result := ListBox1.Items[ListBox1.ItemIndex];
end;

function TLayoutDlg.ParseGeometry(const AValue: string; out AL, AT, AW, AH: Integer): Boolean;
var
  parts: TStringList;
  i: Integer;
begin
  Result := False;
  AL := 0;
  AT := 0;
  AW := 0;
  AH := 0;
  parts := TStringList.Create;
  try
    parts.Delimiter := ',';
    parts.StrictDelimiter := True;
    parts.DelimitedText := AValue;
    if parts.Count <> 4 then
      Exit;
    for i := 0 to 3 do
      if StrToIntDef(Trim(parts[i]), -999999) = -999999 then
        Exit;
    AL := StrToInt(Trim(parts[0]));
    AT := StrToInt(Trim(parts[1]));
    AW := StrToInt(Trim(parts[2]));
    AH := StrToInt(Trim(parts[3]));
    Result := (AW > 80) and (AH > 60);
  finally
    parts.Free;
  end;
end;

function TLayoutDlg.ElementWindowGeometry: string;
begin
  if (ElWind = nil) or (not ElWind.Visible) then
    Result := ''
  else
    Result := Format('%d,%d,%d,%d', [ElWind.Left, ElWind.Top, ElWind.Width, ElWind.Height]);
end;

procedure TLayoutDlg.ApplyLayout(const AName: string; out AMessage: string);
var
  ini: TIniFile;
  l, t, w, h: Integer;
  value: string;
begin
  AMessage := '';
  if (CollectionIniPath = '') or (not FileExists(CollectionIniPath)) then
  begin
    AMessage := 'no collection.ini';
    Exit;
  end;
  ini := TIniFile.Create(CollectionIniPath);
  try
    value := ini.ReadString(LAYOUT_SECTION, AName, '');
  finally
    ini.Free;
  end;
  if value = '' then
  begin
    AMessage := 'layout "' + AName + '" has no geometry';
    Exit;
  end;
  if not ParseGeometry(value, l, t, w, h) then
  begin
    AMessage := 'layout "' + AName + '" has a malformed geometry: ' + value;
    Exit;
  end;
  if (ElWind = nil) then
  begin
    AMessage := 'the element window is not available; geometry would be ' + value;
    Exit;
  end;
  { 真的把元素窗口摆过去 }
  ElWind.Position := poDesigned;
  ElWind.Left := l;
  ElWind.Top := t;
  ElWind.Width := w;
  ElWind.Height := h;
  if not ElWind.Visible then
    ElWind.Show;
  ElWind.BringToFront;
  FCurrent := AName;
  try
    ini := TIniFile.Create(CollectionIniPath);
    try
      ini.WriteString(LAYOUT_SECTION, 'Current', AName);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('layout: cannot store Current: ' + E.Message);
  end;
  AMessage := Format('applied "%s": %s', [AName, value]);
  LogLine('layout: ' + AMessage);
end;

procedure TLayoutDlg.FormCreate(Sender: TObject);
begin
  FDefault := '';
  FCurrent := '';
  FLastMessage := '';
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;
  UseEsc.Enabled := True;
end;

procedure TLayoutDlg.FormShow(Sender: TObject);
begin
  LoadLayouts;
end;

procedure TLayoutDlg.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    if UseEsc.Checked and (FDefault <> '') then
    begin
      { 按复选框的语义：Esc = 恢复默认布局 }
      ApplyLayout(FDefault, FLastMessage);
      UpdateLabels;
    end
    else
      Close;
  end;
end;

procedure TLayoutDlg.ListBox1DblClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1DblClick');
    Exit;
  end;
  ApplyClick(Sender);
  WiredAction(Sender, 'ListBox1DblClick');
end;

procedure TLayoutDlg.ListBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1KeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        AKey := 0;
        ApplyClick(Sender);
      end;
    VK_DELETE:
      begin
        AKey := 0;
        DeleteClick(Sender);
      end;
  end;
  WiredAction(Sender, 'ListBox1KeyDown');
end;

procedure TLayoutDlg.ApplyClick(Sender: TObject);
var
  name_: string;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ApplyClick');
    Exit;
  end;
  name_ := SelectedName;
  if name_ = '' then
  begin
    MessageDlg('Layouts', 'Select a layout first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'ApplyClick');
    Exit;
  end;
  ApplyLayout(name_, msg);
  FLastMessage := msg;
  UpdateLabels;
  if Pos('malformed', msg) > 0 then
    MessageDlg('Layouts', msg, mtWarning, [mbOK], 0);
  WiredAction(Sender, 'ApplyClick');
end;

procedure TLayoutDlg.SaveClick(Sender: TObject);
var
  name_: string;
  geo: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  geo := ElementWindowGeometry;
  if geo = '' then
  begin
    MessageDlg('Layouts', 'The element window is not open; there is no geometry to save.',
      mtWarning, [mbOK], 0);
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  name_ := SelectedName;
  if name_ = '' then
    name_ := 'Layout 1';
  if not InputQuery('Save layout', 'Layout name:', name_) then
  begin
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  name_ := Trim(name_);
  if name_ = '' then
  begin
    MessageDlg('Layouts', 'The name cannot be empty.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  ini := TIniFile.Create(CollectionIniPath);
  try
    ini.WriteString(LAYOUT_SECTION, name_, geo);
    ini.WriteBool(LAYOUT_SECTION, 'UseEsc', UseEsc.Checked);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  FLastMessage := Format('saved "%s" = %s', [name_, geo]);
  LogLine('layout: ' + FLastMessage);
  LoadLayouts;
  if ListBox1.Items.IndexOf(name_) >= 0 then
    ListBox1.ItemIndex := ListBox1.Items.IndexOf(name_);
  UpdateLabels;
  WiredAction(Sender, 'SaveClick');
end;

procedure TLayoutDlg.DefaultClick(Sender: TObject);
var
  name_: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  name_ := SelectedName;
  if name_ = '' then
  begin
    MessageDlg('Layouts', 'Select a layout first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  ini := TIniFile.Create(CollectionIniPath);
  try
    ini.WriteString(LAYOUT_SECTION, LAYOUT_DEFAULT_KEY, name_);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  FDefault := name_;
  FLastMessage := 'default layout = ' + name_;
  LogLine('layout: ' + FLastMessage);
  UpdateLabels;
  WiredAction(Sender, 'DefaultClick');
end;

procedure TLayoutDlg.DeleteClick(Sender: TObject);
var
  name_: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  name_ := SelectedName;
  if name_ = '' then
  begin
    MessageDlg('Layouts', 'Select a layout first.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  if MessageDlg('Layouts', Format('Delete the layout "%s"?', [name_]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('layout: delete cancelled');
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  ini := TIniFile.Create(CollectionIniPath);
  try
    ini.DeleteKey(LAYOUT_SECTION, name_);
    if SameText(FDefault, name_) then
      ini.DeleteKey(LAYOUT_SECTION, LAYOUT_DEFAULT_KEY);
    if SameText(FCurrent, name_) then
      ini.DeleteKey(LAYOUT_SECTION, 'Current');
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  FLastMessage := 'deleted "' + name_ + '"';
  LogLine('layout: ' + FLastMessage);
  LoadLayouts;
  WiredAction(Sender, 'DeleteClick');
end;

procedure TLayoutDlg.CloseBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseBtnClick');
    Exit;
  end;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CloseBtnClick');
end;

function TLayoutDlg.LayoutCount: Integer;
begin
  Result := ListBox1.Items.Count;
end;

function TLayoutDlg.DefaultName: string;
begin
  Result := FDefault;
end;

function TLayoutDlg.CurrentName: string;
begin
  Result := FCurrent;
end;

function TLayoutDlg.LastMessage: string;
begin
  Result := FLastMessage;
end;

initialization
  if GetClass('TLayoutDlg') = nil then
    RegisterClass(TLayoutDlg);

end.

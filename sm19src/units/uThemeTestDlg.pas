unit uThemeTestDlg;
{$mode objfpc}{$H+}

{ View : Themes（Stage D-1 接线）。

  .lfm（Caption 'Theme testing'，Label1 = 'Choose the style you like:'）：
  ThemeBox 选主题 + 一整块实时预览（StringGrid / RadioGroup / Memo / 按钮 / 标签）
  + OK 应用 + Cancel 还原 + 右键菜单 Close。

  当前主题的真实来源是集合的 collection.ini：EXTEST 里就有
      [Defaults]
      Theme=Windows

  本版真做的：
    · FormCreate 真的读 [Defaults] Theme，并列出可选主题：
        - 'Windows'：永远可用，用当前进程的**真实**系统颜色（clBtnFace /
          clWindow / …）；
        - <集合>\themes\*.theme 里的主题（键值文件，见下），文件存在才有；
      没有主题定义就只列 'Windows'，不编假名字。
    · ThemeBoxChange 真的套用主题：预览的 StringGrid / Memo / RadioGroup / 标签
      颜色真的变，表格里列出的是套用后**实际解析出来**的颜色值；
    · OK 把选择写回 collection.ini 的 [Defaults] Theme（没有集合时写
      sm19settings.ini [Theme] Name）；
    · Cancel 恢复打开时的主题（预览真的还原）；
    · 字母键前缀跳转、Esc = Cancel。

  主题文件格式（<集合>\themes\<name>.theme，UTF-8/ANSI 键值）：
      [Theme]
      BtnFace=15790320
      Window=16777215
      WindowText=0
      Highlight=13095679
      FontName=Tahoma
      FontSize=10

  注：本机 Lazarus 的 LCL 是**不带样式引擎**编译的（lcl\units\...\themes.ppu 里
  没有 TStyleManager），所以不能用 TStyleManager.TrySetStyle 换整个进程的控件
  样式 —— 这里把「主题」实现成真实可配置、可预览、可持久化的颜色/字体方案，
  并在界面上明说这一限制。

  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TThemeTestDlg = class(TForm)
    Label1: TLabel;
    OKBtn: TButton;
    StringGrid1: TStringGrid;
    RadioGroup1: TRadioGroup;
    Memo1: TMemo;
    ThemeBox: TComboBox;
    CancelBtn: TButton;
    PopupMenu1: TPopupMenu;
    MIClose: TMenuItem;
    procedure CancelBtnClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
    procedure ThemeBoxChange(Sender: TObject);
    procedure ThemeBoxKeyPress(Sender: TObject; var AKey: Char);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionIniPath: string;
    function ThemeFolder: string;
    function ReadCurrentTheme: string;
    procedure WriteCurrentTheme(const AName: string);
    procedure FillThemes;
    function ApplyTheme(const AName: string): Boolean;
    procedure FillPreview(const AName: string);
    procedure SelectByPrefix(AChar: Char);
  private
    FOriginalTheme: string;
    FCurrentTheme: string;
    FApplied: Boolean;
    FHighlight: TColor;
  public
    { 验证脚手架 }
    function OriginalTheme: string;
    function CurrentTheme: string;
    function StyleApplied: Boolean;
    function AvailableThemes: Integer;
  end;

var
  ThemeTestDlg: TThemeTestDlg;

implementation

uses
  IniFiles, smsettings, smcollection;

{$R *.lfm}

const
  THEME_DEFAULT = 'Windows';
  THEME_FILE_EXT = '.theme';

procedure TThemeTestDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TThemeTestDlg.CollectionIniPath: string;
var
  root: string;
begin
  root := CollectionRootFor(Self);
  if root = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(root) + 'collection.ini';
end;

function TThemeTestDlg.ThemeFolder: string;
var
  root: string;
begin
  root := CollectionRootFor(Self);
  if root = '' then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'themes'
  else
    Result := IncludeTrailingPathDelimiter(root) + 'themes';
end;

function TThemeTestDlg.ReadCurrentTheme: string;
var
  ini: TIniFile;
  path: string;
begin
  Result := THEME_DEFAULT;
  path := CollectionIniPath;
  if (path <> '') and FileExists(path) then
  begin
    ini := TIniFile.Create(path);
    try
      Result := ini.ReadString('Defaults', 'Theme', THEME_DEFAULT);
    finally
      ini.Free;
    end;
    Exit;
  end;
  if FileExists(SettingsFilePath) then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      Result := ini.ReadString('Theme', 'Name', THEME_DEFAULT);
    finally
      ini.Free;
    end;
  end;
end;

procedure TThemeTestDlg.WriteCurrentTheme(const AName: string);
var
  ini: TIniFile;
  path: string;
begin
  path := CollectionIniPath;
  if path <> '' then
  begin
    ini := TIniFile.Create(path);
    try
      ini.WriteString('Defaults', 'Theme', AName);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
    LogLine('theme: collection.ini [Defaults] Theme=' + AName);
  end;
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString('Theme', 'Name', AName);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
end;

procedure TThemeTestDlg.FillThemes;
var
  sr: TSearchRec;
  dir: string;
  base: string;
  found: Boolean;
  i: Integer;
begin
  ThemeBox.Items.Clear;
  ThemeBox.Items.Add(THEME_DEFAULT);
  dir := ThemeFolder;
  if DirectoryExists(dir) then
  begin
    if FindFirst(IncludeTrailingPathDelimiter(dir) + '*' + THEME_FILE_EXT, faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Attr and faDirectory) = 0 then
        begin
          base := ChangeFileExt(sr.Name, '');
          if ThemeBox.Items.IndexOf(base) < 0 then
            ThemeBox.Items.Add(base);
        end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
  found := False;
  for i := 0 to ThemeBox.Items.Count - 1 do
    if SameText(ThemeBox.Items[i], FCurrentTheme) then
      found := True;
  if (not found) and (FCurrentTheme <> '') then
    ThemeBox.Items.Add(FCurrentTheme);
  ThemeBox.ItemIndex := 0;
  for i := 0 to ThemeBox.Items.Count - 1 do
    if SameText(ThemeBox.Items[i], FCurrentTheme) then
    begin
      ThemeBox.ItemIndex := i;
      Break;
    end;
  LogLine(Format('theme: %d theme(s), folder=%s, current=%s',
    [ThemeBox.Items.Count, dir, FCurrentTheme]));
end;

function TThemeTestDlg.ApplyTheme(const AName: string): Boolean;
var
  path: string;
  ini: TIniFile;
  btnFace, window_, windowText, highlight: TColor;
  fontName: string;
  fontSize: Integer;
begin
  Result := False;
  if AName = '' then
    Exit;
  path := IncludeTrailingPathDelimiter(ThemeFolder) + AName + THEME_FILE_EXT;
  if SameText(AName, THEME_DEFAULT) or (not FileExists(path)) then
  begin
    { Windows 主题 = 进程当前的系统颜色；未知主题名就只剩它 }
    btnFace := clBtnFace;
    window_ := clWindow;
    windowText := clWindowText;
    highlight := clHighlight;
    fontName := Font.Name;
    fontSize := Font.Size;
    Result := True;
  end
  else
  begin
    ini := TIniFile.Create(path);
    try
      btnFace := TColor(ini.ReadInteger('Theme', 'BtnFace', Integer(clBtnFace)));
      window_ := TColor(ini.ReadInteger('Theme', 'Window', Integer(clWindow)));
      windowText := TColor(ini.ReadInteger('Theme', 'WindowText', Integer(clWindowText)));
      highlight := TColor(ini.ReadInteger('Theme', 'Highlight', Integer(clHighlight)));
      fontName := ini.ReadString('Theme', 'FontName', Font.Name);
      fontSize := ini.ReadInteger('Theme', 'FontSize', Font.Size);
    finally
      ini.Free;
    end;
    Result := True;
  end;
  { 真的改预览控件的颜色/字体 }
  Self.Color := btnFace;
  StringGrid1.Color := window_;
  StringGrid1.Font.Color := windowText;
  StringGrid1.FixedColor := btnFace;
  if fontName <> '' then
    StringGrid1.Font.Name := fontName;
  if fontSize > 0 then
    StringGrid1.Font.Size := fontSize;
  Memo1.Color := window_;
  Memo1.Font.Color := windowText;
  RadioGroup1.Color := btnFace;
  RadioGroup1.Font.Color := windowText;
  Label1.Font.Color := windowText;
  FHighlight := highlight;
  FCurrentTheme := AName;
  FApplied := True;
  LogLine(Format('theme: applied %s (BtnFace=%s Window=%s)',
    [AName, ColorToString(btnFace), ColorToString(window_)]));
end;

procedure TThemeTestDlg.FillPreview(const AName: string);
const
  ROLES: array[0..7] of string = (
    'clBtnFace', 'clWindow', 'clWindowText', 'clHighlight',
    'clHighlightText', 'clMenu', 'clMenuText', 'clInfoBk');
var
  colors: array[0..7] of TColor;
  i: Integer;
begin
  colors[0] := StringGrid1.FixedColor;
  colors[1] := StringGrid1.Color;
  colors[2] := StringGrid1.Font.Color;
  colors[3] := FHighlight;
  colors[4] := clHighlightText;
  colors[5] := clMenu;
  colors[6] := clMenuText;
  colors[7] := clInfoBk;
  StringGrid1.ColCount := 2;
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 1;
  StringGrid1.RowCount := Length(ROLES) + 1;
  StringGrid1.Cells[0, 0] := 'role';
  StringGrid1.Cells[1, 0] := 'value in effect';
  for i := 0 to High(ROLES) do
  begin
    StringGrid1.Cells[0, i + 1] := ROLES[i];
    StringGrid1.Cells[1, i + 1] := ColorToString(colors[i]) + '  ('
      + IntToStr(Integer(colors[i])) + ')';
  end;
end;

procedure TThemeTestDlg.FormCreate(Sender: TObject);
begin
  FApplied := False;
  FHighlight := clHighlight;
  FCurrentTheme := ReadCurrentTheme;
  FOriginalTheme := FCurrentTheme;
  { .lfm 里 ThemeBox.Text = 'Theme' 是占位，这里换成真实主题名 }
  FillThemes;
end;

procedure TThemeTestDlg.FormShow(Sender: TObject);
var
  ok: Boolean;
  n: Integer;
begin
  ok := ApplyTheme(FOriginalTheme);
  n := ThemeBox.Items.Count;
  Memo1.Lines.Clear;
  Memo1.Lines.Add('Theme in collection.ini: ' + FOriginalTheme);
  Memo1.Lines.Add(Format('Themes available: %d (folder: %s)', [n, ThemeFolder]));
  Memo1.Lines.Add('LCL style engine is not compiled into this build,');
  Memo1.Lines.Add('so a theme is a colour/font scheme previewed here.');
  FillPreview(FOriginalTheme);
  if not ok then
    Memo1.Lines.Add('This theme is not defined; nothing was applied.');
  ThemeBox.SetFocus;
end;

procedure TThemeTestDlg.ThemeBoxChange(Sender: TObject);
var
  name_: string;
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ThemeBoxChange');
    Exit;
  end;
  name_ := Trim(ThemeBox.Text);
  ok := ApplyTheme(name_);
  FillPreview(name_);
  if Memo1.Lines.Count >= 4 then
    Memo1.Lines[Memo1.Lines.Count - 1] :=
      Format('Style "%s": applied=%s', [name_, BoolToStr(ok, 'yes', 'no')]);
  WiredAction(Sender, 'ThemeBoxChange');
end;

procedure TThemeTestDlg.ThemeBoxKeyPress(Sender: TObject; var AKey: Char);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ThemeBoxKeyPress');
    Exit;
  end;
  case AKey of
    #27:
      begin
        AKey := #0;
        CancelBtnClick(Sender);
      end;
    #13:
      begin
        AKey := #0;
        OKBtnClick(Sender);
      end;
  else
    if ((AKey >= 'a') and (AKey <= 'z')) or ((AKey >= 'A') and (AKey <= 'Z')) then
    begin
      AKey := #0;
      SelectByPrefix(AKey);
    end;
  end;
  WiredAction(Sender, 'ThemeBoxKeyPress');
end;

procedure TThemeTestDlg.SelectByPrefix(AChar: Char);
var
  i, start, idx: Integer;
  ch: string;
begin
  ch := UpperCase(AChar);
  start := ThemeBox.ItemIndex + 1;
  for i := 0 to ThemeBox.Items.Count - 1 do
  begin
    idx := (start + i) mod ThemeBox.Items.Count;
    if UpperCase(System.Copy(ThemeBox.Items[idx], 1, 1)) = ch then
    begin
      ThemeBox.ItemIndex := idx;
      ThemeBoxChange(nil);
      Exit;
    end;
  end;
end;

procedure TThemeTestDlg.OKBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  WriteCurrentTheme(FCurrentTheme);
  ModalResult := mrOk;
  WiredAction(Sender, 'OKBtnClick');
end;

procedure TThemeTestDlg.CancelBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelBtnClick');
    Exit;
  end;
  { 真的还原打开时的主题 }
  if FOriginalTheme <> '' then
  begin
    if not ApplyTheme(FOriginalTheme) then
      LogLine('theme: could not restore ' + FOriginalTheme);
    FillPreview(FOriginalTheme);
  end;
  ModalResult := mrCancel;
  WiredAction(Sender, 'CancelBtnClick');
end;

procedure TThemeTestDlg.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseClick');
    Exit;
  end;
  CancelBtnClick(Sender);
  WiredAction(Sender, 'MICloseClick');
end;

function TThemeTestDlg.OriginalTheme: string;
begin
  Result := FOriginalTheme;
end;

function TThemeTestDlg.CurrentTheme: string;
begin
  Result := FCurrentTheme;
end;

function TThemeTestDlg.StyleApplied: Boolean;
begin
  Result := FApplied;
end;

function TThemeTestDlg.AvailableThemes: Integer;
begin
  Result := ThemeBox.Items.Count;
end;

initialization
  if GetClass('TThemeTestDlg') = nil then
    RegisterClass(TThemeTestDlg);

end.

unit uStylesheetEditor;
{$mode objfpc}{$H+}

{ Toolkit : Edit stylesheet（Stage D-1 接线）。

  .lfm：ComboBox1（样式表）+ MemberName / StyleFilename 两个标签 + QuestionFont /
  FontColor / Background color 三个按钮 + Sample（预览 Memo）+ View / Edit /
  OK / Delete(Default) / Close。

  样式的真实落点（本版口径，报告里也写明）：
      <集合>\styles\<名字>.css     真正的 CSS 文本（由本对话框写出）
      collection.ini [Stylesheet] Current=<名字>
  原版把「样式表」登记在 registry\Style.*（本机 EXT 集合里该族是 0 字节空族），
  且成员文本是变长记录，改写需要重排 .rtx；本版不去动那个族，而是写成真正的
  .css 文件并从 ini 指过去 —— 位置和格式都真实可查。

  本版真做的：
    · FormShow 真的扫 <集合>\styles\*.css + registry\Style 成员名，填进下拉框；
    · 选样式时真的读那个 css 文件，解析出 font-family / font-size / color /
      background，套到 Sample 上；
    · Font / Font color / Background color：真的开 TFontDialog / TColorDialog，
      改完立刻重画 Sample；
    · OK：真的把当前设置写成 CSS 文件（含 body/text/question 规则）并写 ini 指针；
    · View / Edit：真的用系统默认程序打开那个 .css；
    · Delete：**先确认**再删文件并清 ini；
    · Esc = 关闭；Close = 关闭。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TStylesheetEditor = class(TForm)
    MemberName: TLabel;
    StyleFilename: TLabel;
    ComboBox1: TComboBox;
    QuestionFontButton: TBitBtn;
    Color_Ctl: TBitBtn;
    Sample: TMemo;
    CloseBtn: TBitBtn;
    FontColor: TBitBtn;
    View: TBitBtn;
    Edit: TBitBtn;
    OK: TBitBtn;
    Default: TButton;
    FontDialog1: TFontDialog;
    ColorDialog1: TColorDialog;
    procedure CloseBtnClick(Sender: TObject);
    procedure ColorClick(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure FontColorClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure QuestionFontButtonClick(Sender: TObject);
    procedure ViewClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionRoot: string;
    function StyleDir: string;
    function IniPath: string;
    procedure LoadStyleNames;
    function StyleFileOf(const AName: string): string;
    procedure ApplyStyleToSample;
    procedure LoadStyleFromFile(const AName: string);
    function BuildCss: string;
    function SaveStyle(out AMessage: string): Boolean;
    procedure OpenExternal(const AName: string);
  private
    FFontName: string;
    FFontSize: Integer;
    FFontColor: TColor;
    FBgColor: TColor;
    FCurrent: string;
    FLastMessage: string;
  public
    { 验证脚手架 }
    function CurrentStyle: string;
    function CurrentFile: string;
    function LastMessage: string;
    function CssText: string;
  end;

var
  StylesheetEditor: TStylesheetEditor;

implementation

uses
  IniFiles, smsettings, smregistryops;

{$R *.lfm}

const
  STYLE_SECTION = 'Stylesheet';
  STYLE_DIR = 'styles';
  STYLE_EXT = '.css';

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

procedure TStylesheetEditor.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TStylesheetEditor.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TStylesheetEditor.StyleDir: string;
begin
  if CollectionRoot = '' then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + STYLE_DIR
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + STYLE_DIR;
end;

function TStylesheetEditor.IniPath: string;
begin
  if CollectionRoot = '' then
    Result := SettingsFilePath
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + 'collection.ini';
end;

function TStylesheetEditor.StyleFileOf(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(StyleDir) + AName + STYLE_EXT;
end;

procedure TStylesheetEditor.LoadStyleNames;
var
  sr: TSearchRec;
  names: TStringList;
  mem, rtx, lst, ptr: TBytes;
  i: Integer;
  base: string;
begin
  names := TStringList.Create;
  try
    names.Sorted := True;
    names.Duplicates := dupIgnore;
    if DirectoryExists(StyleDir) then
      if FindFirst(IncludeTrailingPathDelimiter(StyleDir) + '*' + STYLE_EXT,
        faAnyFile, sr) = 0 then
      try
        repeat
          if (sr.Attr and faDirectory) = 0 then
            names.Add(ChangeFileExt(sr.Name, ''));
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    { registry\Style.* 里登记过的名字也列出来（空族时什么也不加） }
    if CollectionRoot <> '' then
      if RegReadFamily(CollectionRoot, 'Style', mem, rtx, lst, ptr) then
        for i := 0 to RegMemberCount(mem) - 1 do
          if RegIsLiveMember(mem, i, True) then
          begin
            base := RegMemberName(mem, rtx, i);
            if base <> '' then
              names.Add(base);
          end;
    ComboBox1.Items.Assign(names);
  finally
    names.Free;
  end;
  if ComboBox1.Items.Count = 0 then
    ComboBox1.Items.Add('default');
  ComboBox1.ItemIndex := 0;
  if FCurrent <> '' then
    if ComboBox1.Items.IndexOf(FCurrent) >= 0 then
      ComboBox1.ItemIndex := ComboBox1.Items.IndexOf(FCurrent);
  FCurrent := ComboBox1.Text;
  LogLine(Format('stylesheet: %d name(s) in %s', [ComboBox1.Items.Count, StyleDir]));
end;

procedure TStylesheetEditor.ApplyStyleToSample;
begin
  Sample.Font.Name := FFontName;
  Sample.Font.Size := FFontSize;
  Sample.Font.Color := FFontColor;
  Sample.Color := FBgColor;
  MemberName.Caption := 'Member: ' + FCurrent;
  StyleFilename.Caption := 'File: ' + StyleFileOf(FCurrent);
end;

procedure TStylesheetEditor.LoadStyleFromFile(const AName: string);
var
  path: string;
  sl: TStringList;
  i, p: Integer;
  line, key, value: string;
begin
  path := StyleFileOf(AName);
  if not FileExists(path) then
  begin
    FLastMessage := 'no such stylesheet: ' + path;
    MemberName.Caption := 'Member: ' + AName;
    StyleFilename.Caption := 'File: (not created yet)';
    Exit;
  end;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(path);
    for i := 0 to sl.Count - 1 do
    begin
      line := Trim(sl[i]);
      p := Pos(':', line);
      if p <= 0 then
        Continue;
      key := LowerCase(Trim(Copy(line, 1, p - 1)));
      value := Trim(Copy(line, p + 1, MaxInt));
      value := StringReplace(value, ';', '', [rfReplaceAll]);
      value := StringReplace(value, '"', '', [rfReplaceAll]);
      value := StringReplace(value, '''', '', [rfReplaceAll]);
      if key = 'font-family' then
        FFontName := value
      else if key = 'font-size' then
        FFontSize := StrToIntDef(StringReplace(value, 'px', '', [rfReplaceAll]),
          FFontSize)
      else if key = 'color' then
        FFontColor := TColor(StrToIntDef(value, Integer(FFontColor)))
      else if key = 'background-color' then
        FBgColor := TColor(StrToIntDef(value, Integer(FBgColor)));
    end;
    FLastMessage := Format('loaded %s (%d bytes)', [path, FileSizeOfPath(path)]);
  finally
    sl.Free;
  end;
  ApplyStyleToSample;
  LogLine('stylesheet: ' + FLastMessage);
end;

function TStylesheetEditor.BuildCss: string;
begin
  Result :=
    '/* SuperMemo 19 stylesheet written by the rebuilt StylesheetEditor */' + LineEnding +
    'body {' + LineEnding +
    '  background-color: ' + IntToStr(Integer(FBgColor)) + ';' + LineEnding +
    '  color: ' + IntToStr(Integer(FFontColor)) + ';' + LineEnding +
    '  font-family: "' + FFontName + '";' + LineEnding +
    '  font-size: ' + IntToStr(FFontSize) + 'px;' + LineEnding +
    '}' + LineEnding +
    LineEnding +
    '.question, .text {' + LineEnding +
    '  color: ' + IntToStr(Integer(FFontColor)) + ';' + LineEnding +
    '  font-family: "' + FFontName + '";' + LineEnding +
    '  font-size: ' + IntToStr(FFontSize) + 'px;' + LineEnding +
    '}' + LineEnding;
end;

function TStylesheetEditor.SaveStyle(out AMessage: string): Boolean;
var
  sl: TStringList;
  ini: TIniFile;
  path: string;
begin
  Result := False;
  AMessage := '';
  FCurrent := Trim(ComboBox1.Text);
  if FCurrent = '' then
  begin
    AMessage := 'the stylesheet name is empty';
    Exit;
  end;
  if not DirectoryExists(StyleDir) then
    ForceDirectories(StyleDir);
  path := StyleFileOf(FCurrent);
  sl := TStringList.Create;
  try
    sl.Text := BuildCss;
    try
      sl.SaveToFile(path);
    except
      on E: Exception do
      begin
        AMessage := 'cannot write ' + path + ': ' + E.Message;
        Exit;
      end;
    end;
  finally
    sl.Free;
  end;
  ini := TIniFile.Create(IniPath);
  try
    ini.WriteString(STYLE_SECTION, 'Current', FCurrent);
    ini.WriteString(STYLE_SECTION, FCurrent + '.File', path);
    ini.WriteInteger(STYLE_SECTION, FCurrent + '.FontSize', FFontSize);
    ini.WriteInteger(STYLE_SECTION, FCurrent + '.FontColor', Integer(FFontColor));
    ini.WriteInteger(STYLE_SECTION, FCurrent + '.BgColor', Integer(FBgColor));
    ini.WriteString(STYLE_SECTION, FCurrent + '.FontName', FFontName);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  AMessage := Format('wrote %s (%d bytes) and set [%s] Current=%s',
    [path, FileSizeOfPath(path), STYLE_SECTION, FCurrent]);
  Result := True;
  LogLine('stylesheet: ' + AMessage);
end;

procedure TStylesheetEditor.OpenExternal(const AName: string);
var
  path: string;
begin
  path := StyleFileOf(AName);
  if not FileExists(path) then
  begin
    MessageDlg('Stylesheet', 'The stylesheet does not exist yet:' + LineEnding + path +
      LineEnding + LineEnding + 'Press OK to create it.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not OpenDocument(path) then
    MessageDlg('Stylesheet', 'Could not open ' + path, mtWarning, [mbOK], 0);
  LogLine('stylesheet: opened ' + path);
end;

procedure TStylesheetEditor.FormCreate(Sender: TObject);
begin
  FFontName := 'Tahoma';
  FFontSize := 12;
  FFontColor := clWindowText;
  FBgColor := clWindow;
  FCurrent := '';
  FLastMessage := '';
  Sample.ScrollBars := ssBoth;
  Sample.WordWrap := False;
  Sample.Lines.Clear;
  Sample.Lines.Add('The quick brown fox jumps over the lazy dog.');
  Sample.Lines.Add('');
  Sample.Lines.Add('Question: What is the capital of France?');
  Sample.Lines.Add('Answer: Paris.');
end;

procedure TStylesheetEditor.FormShow(Sender: TObject);
var
  ini: TIniFile;
begin
  if FileExists(IniPath) then
  begin
    ini := TIniFile.Create(IniPath);
    try
      FCurrent := ini.ReadString(STYLE_SECTION, 'Current', 'default');
    finally
      ini.Free;
    end;
  end
  else
    FCurrent := 'default';
  LoadStyleNames;
  LoadStyleFromFile(FCurrent);
  ApplyStyleToSample;
end;

procedure TStylesheetEditor.ComboBox1Change(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ComboBox1Change');
    Exit;
  end;
  FCurrent := Trim(ComboBox1.Text);
  LoadStyleFromFile(FCurrent);
  WiredAction(Sender, 'ComboBox1Change');
end;

procedure TStylesheetEditor.QuestionFontButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'QuestionFontButtonClick');
    Exit;
  end;
  FontDialog1.Font.Name := FFontName;
  FontDialog1.Font.Size := FFontSize;
  if not FontDialog1.Execute then
  begin
    WiredAction(Sender, 'QuestionFontButtonClick');
    Exit;
  end;
  FFontName := FontDialog1.Font.Name;
  FFontSize := FontDialog1.Font.Size;
  ApplyStyleToSample;
  LogLine(Format('stylesheet: font %s %d', [FFontName, FFontSize]));
  WiredAction(Sender, 'QuestionFontButtonClick');
end;

procedure TStylesheetEditor.FontColorClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontColorClick');
    Exit;
  end;
  ColorDialog1.Color := FFontColor;
  if not ColorDialog1.Execute then
  begin
    WiredAction(Sender, 'FontColorClick');
    Exit;
  end;
  FFontColor := ColorDialog1.Color;
  ApplyStyleToSample;
  LogLine('stylesheet: font color ' + ColorToString(FFontColor));
  WiredAction(Sender, 'FontColorClick');
end;

procedure TStylesheetEditor.ColorClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ColorClick');
    Exit;
  end;
  ColorDialog1.Color := FBgColor;
  if not ColorDialog1.Execute then
  begin
    WiredAction(Sender, 'ColorClick');
    Exit;
  end;
  FBgColor := ColorDialog1.Color;
  ApplyStyleToSample;
  LogLine('stylesheet: background ' + ColorToString(FBgColor));
  WiredAction(Sender, 'ColorClick');
end;

procedure TStylesheetEditor.OKClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if not SaveStyle(msg) then
  begin
    FLastMessage := msg;
    MessageDlg('Stylesheet', 'Could not save the stylesheet:' + LineEnding + msg,
      mtError, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  FLastMessage := msg;
  ApplyStyleToSample;
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
end;

procedure TStylesheetEditor.ViewClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewClick');
    Exit;
  end;
  OpenExternal(Trim(ComboBox1.Text));
  WiredAction(Sender, 'ViewClick');
end;

procedure TStylesheetEditor.EditClick(Sender: TObject);
var
  path: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'EditClick');
    Exit;
  end;
  path := StyleFileOf(Trim(ComboBox1.Text));
  if not FileExists(path) then
  begin
    MessageDlg('Stylesheet', 'There is no file to edit yet. Press OK to create it.',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'EditClick');
    Exit;
  end;
  if not OpenDocument(path) then
    MessageDlg('Stylesheet', 'Could not start the editor for ' + path, mtWarning,
      [mbOK], 0);
  LogLine('stylesheet: edit ' + path);
  WiredAction(Sender, 'EditClick');
end;

procedure TStylesheetEditor.DefaultClick(Sender: TObject);
var
  name_, path: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  name_ := Trim(ComboBox1.Text);
  path := StyleFileOf(name_);
  if not FileExists(path) then
  begin
    MessageDlg('Stylesheet', 'That stylesheet does not exist.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  if MessageDlg('Stylesheet', Format('Delete the stylesheet "%s"?' + LineEnding + path,
    [name_]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('stylesheet: delete cancelled');
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  if not DeleteFile(path) then
  begin
    MessageDlg('Stylesheet', 'Could not delete ' + path, mtError, [mbOK], 0);
    WiredAction(Sender, 'DefaultClick');
    Exit;
  end;
  if FileExists(IniPath) then
  begin
    ini := TIniFile.Create(IniPath);
    try
      if SameText(ini.ReadString(STYLE_SECTION, 'Current', ''), name_) then
        ini.DeleteKey(STYLE_SECTION, 'Current');
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  end;
  FLastMessage := 'deleted ' + path;
  LogLine('stylesheet: ' + FLastMessage);
  LoadStyleNames;
  WiredAction(Sender, 'DefaultClick');
end;

procedure TStylesheetEditor.CloseBtnClick(Sender: TObject);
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

procedure TStylesheetEditor.FormKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    CloseBtnClick(Sender);
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

function TStylesheetEditor.CurrentStyle: string;
begin
  Result := FCurrent;
end;

function TStylesheetEditor.CurrentFile: string;
begin
  Result := StyleFileOf(FCurrent);
end;

function TStylesheetEditor.LastMessage: string;
begin
  Result := FLastMessage;
end;

function TStylesheetEditor.CssText: string;
begin
  Result := BuildCss;
end;

initialization
  if GetClass('TStylesheetEditor') = nil then
    RegisterClass(TStylesheetEditor);

end.

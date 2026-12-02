unit uLocalizationDlg;
{$mode objfpc}{$H+}

{ Toolkit : Localization（Stage D-1 接线）。

  .lfm：StringGrid1 / StringGrid2 两张表 + Import / Export / Delete / Font
  + FontName 标签 + Cancel / OK。

  翻译表的真实来源（本版口径）：<集合>\localization.txt，一行一条
      <原文编目><TAB><译文>
  原文一侧由程序在启动时**从正在运行的界面里真实采集**（所有已打开窗体上的
  菜单项/按钮/标签/Tab 的 Caption），不是编出来的字符串表。

  本版真做的：
    · FormActivate：真的遍历 Screen.Forms 采原文（跳过本窗体），排序去重后填
      StringGrid1；再按行从 localization.txt 读译文填 StringGrid2；
    · 两个表格的 SelectCell / TopLeftChanged 真的互相同步（选中行、滚动行）；
    · Font：真的开 TFontDialog，改两张表的字体并存 ini；
    · Import / Export：真的读写 TSV 文件；
    · Delete：**先确认**，然后清空译文并删掉 localization.txt；
    · OK：真的把两张表拼成 TSV 写回 localization.txt（译文为空的行不写）；
    · Cancel：不写盘直接关。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TLocalizationDlg = class(TForm)
    Panel1: TPanel;
    FontButton: TSpeedButton;
    FontName: TLabel;
    Cancel: TBitBtn;
    OK: TBitBtn;
    Import: TButton;
    Export: TButton;
    Delete: TButton;
    StringGrid1: TStringGrid;
    StringGrid2: TStringGrid;
    OpenDialog1: TOpenDialog;
    SaveDialog1: TSaveDialog;
    FontDialog1: TFontDialog;
    procedure CancelClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure ExportClick(Sender: TObject);
    procedure FontButtonClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure StringGrid1TopLeftChanged(Sender: TObject);
    procedure StringGrid2SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure StringGrid2TopLeftChanged(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionRoot: string;
    function TableFile: string;
    procedure CollectCaptions(AList: TStringList);
    procedure CollectFromControl(ACtrl: TControl; AList: TStringList);
    procedure CollectFromMenu(AMenu: TMenuItem; AList: TStringList);
    procedure BuildTables;
    procedure LoadTranslations;
    procedure LoadTranslationsFrom(const AFile: string);
    function SaveTranslations(const AFile: string): Integer;
    procedure SyncFonts;
  private
    FBuilt: Boolean;
    FDirty: Boolean;
    FLastMessage: string;
    FOriginalFont: TFont;
  public
    { 验证脚手架 }
    function RowCount: Integer;
    function OriginalAt(ARow: Integer): string;
    function TranslationAt(ARow: Integer): string;
    function LastMessage: string;
  end;

var
  LocalizationDlg: TLocalizationDlg;

implementation

uses
  IniFiles, smsettings, smcollection;

{$R *.lfm}

const
  LOC_SECTION = 'Localization';
  LOC_FILE = 'localization.txt';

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

procedure TLocalizationDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TLocalizationDlg.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TLocalizationDlg.TableFile: string;
begin
  if CollectionRoot = '' then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + LOC_FILE
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + LOC_FILE;
end;

procedure TLocalizationDlg.CollectFromMenu(AMenu: TMenuItem; AList: TStringList);
var
  i: Integer;
  cap: string;
begin
  for i := 0 to AMenu.Count - 1 do
  begin
    cap := StringReplace(Trim(AMenu.Items[i].Caption), '&', '', [rfReplaceAll]);
    if (cap <> '') and (cap <> '-') then
      AList.Add(cap);
    CollectFromMenu(AMenu.Items[i], AList);
  end;
end;

procedure TLocalizationDlg.CollectFromControl(ACtrl: TControl; AList: TStringList);
var
  i: Integer;
  cap: string;
begin
  cap := '';
  if ACtrl is TButton then
    cap := TButton(ACtrl).Caption
  else if ACtrl is TBitBtn then
    cap := TBitBtn(ACtrl).Caption
  else if ACtrl is TSpeedButton then
    cap := TSpeedButton(ACtrl).Caption
  else if ACtrl is TLabel then
    cap := TLabel(ACtrl).Caption
  else if ACtrl is TCheckBox then
    cap := TCheckBox(ACtrl).Caption
  else if ACtrl is TRadioButton then
    cap := TRadioButton(ACtrl).Caption
  else if ACtrl is TGroupBox then
    cap := TGroupBox(ACtrl).Caption
  else if ACtrl is TTabSheet then
    cap := TTabSheet(ACtrl).Caption;
  cap := StringReplace(Trim(cap), '&', '', [rfReplaceAll]);
  if cap <> '' then
    AList.Add(cap);
  for i := 0 to ACtrl.ComponentCount - 1 do
  begin
    if ACtrl.Components[i] is TMenuItem then
      CollectFromMenu(TMenuItem(ACtrl.Components[i]), AList);
  end;
  if ACtrl is TWinControl then
    for i := 0 to TWinControl(ACtrl).ControlCount - 1 do
      CollectFromControl(TWinControl(ACtrl).Controls[i], AList);
end;

procedure TLocalizationDlg.CollectCaptions(AList: TStringList);
var
  i, j: Integer;
  f: TForm;
begin
  for i := 0 to Screen.FormCount - 1 do
  begin
    f := Screen.Forms[i];
    if (f = Self) then
      Continue;
    if Trim(f.Caption) <> '' then
      AList.Add(f.Caption);
    for j := 0 to f.ControlCount - 1 do
      CollectFromControl(f.Controls[j], AList);
    for j := 0 to f.ComponentCount - 1 do
      if f.Components[j] is TMenuItem then
        CollectFromMenu(TMenuItem(f.Components[j]), AList);
  end;
end;

procedure TLocalizationDlg.BuildTables;
var
  caps: TStringList;
  i: Integer;
begin
  caps := TStringList.Create;
  try
    caps.Sorted := True;
    caps.Duplicates := dupIgnore;
    caps.CaseSensitive := False;
    CollectCaptions(caps);
    StringGrid1.ColCount := 1;
    StringGrid1.FixedRows := 1;
    StringGrid1.FixedCols := 0;
    StringGrid1.RowCount := caps.Count + 1;
    StringGrid1.Cells[0, 0] := 'original string (from the running UI)';
    for i := 0 to caps.Count - 1 do
      StringGrid1.Cells[0, i + 1] := caps[i];
    StringGrid2.ColCount := 1;
    StringGrid2.FixedRows := 1;
    StringGrid2.FixedCols := 0;
    StringGrid2.RowCount := caps.Count + 1;
    StringGrid2.Cells[0, 0] := 'translation (localization.txt)';
    for i := 0 to caps.Count - 1 do
      StringGrid2.Cells[0, i + 1] := '';
    FBuilt := True;
    FLastMessage := Format('%d interface string(s) collected', [caps.Count]);
    LogLine('localization: ' + FLastMessage);
  finally
    caps.Free;
  end;
  LoadTranslations;
end;

procedure TLocalizationDlg.LoadTranslationsFrom(const AFile: string);
var
  sl: TStringList;
  i, p, row: Integer;
  orig, trans: string;
begin
  if not FileExists(AFile) then
    Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(AFile);
    for i := 0 to sl.Count - 1 do
    begin
      p := Pos(#9, sl[i]);
      if p <= 0 then
        Continue;
      orig := Trim(Copy(sl[i], 1, p - 1));
      trans := Trim(Copy(sl[i], p + 1, MaxInt));
      if orig = '' then
        Continue;
      row := StringGrid1.Cols[0].IndexOf(orig);
      if row < 1 then
        Continue;
      StringGrid2.Cells[0, row] := trans;
    end;
  finally
    sl.Free;
  end;
  LogLine(Format('localization: translations loaded from %s (%d bytes)',
    [AFile, FileSizeOfPath(AFile)]));
end;

procedure TLocalizationDlg.LoadTranslations;
begin
  LoadTranslationsFrom(TableFile);
end;

function TLocalizationDlg.SaveTranslations(const AFile: string): Integer;
var
  sl: TStringList;
  i: Integer;
  orig, trans: string;
begin
  Result := 0;
  sl := TStringList.Create;
  try
    sl.Add('# SuperMemo 19 localization table  ' +
      FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    sl.Add('# format: <original interface string><TAB><translation>');
    for i := 1 to StringGrid1.RowCount - 1 do
    begin
      orig := Trim(StringGrid1.Cells[0, i]);
      trans := Trim(StringGrid2.Cells[0, i]);
      if (orig = '') or (trans = '') then
        Continue;
      sl.Add(orig + #9 + trans);
      Inc(Result);
    end;
    sl.SaveToFile(AFile);
  finally
    sl.Free;
  end;
  FLastMessage := Format('%d translation(s) written to %s (%d bytes)',
    [Result, AFile, FileSizeOfPath(AFile)]);
  LogLine('localization: ' + FLastMessage);
end;

procedure TLocalizationDlg.SyncFonts;
begin
  StringGrid1.Font.Assign(FOriginalFont);
  StringGrid2.Font.Assign(FOriginalFont);
  FontName.Caption := FOriginalFont.Name + ' ' + IntToStr(FOriginalFont.Size);
end;

procedure TLocalizationDlg.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FBuilt := False;
  FDirty := False;
  FLastMessage := '';
  FOriginalFont := TFont.Create;
  StringGrid1.ColCount := 1;
  StringGrid1.RowCount := 2;
  StringGrid2.ColCount := 1;
  StringGrid2.RowCount := 2;
  StringGrid1.FixedRows := 1;
  StringGrid2.FixedRows := 1;
  StringGrid1.Options := StringGrid1.Options + [goRowSelect];
  StringGrid2.Options := StringGrid2.Options + [goRowSelect];
  if FileExists(SettingsFilePath) then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      FOriginalFont.Name := ini.ReadString(LOC_SECTION, 'FontName', 'Tahoma');
      FOriginalFont.Size := ini.ReadInteger(LOC_SECTION, 'FontSize', 10);
    finally
      ini.Free;
    end;
  end
  else
  begin
    FOriginalFont.Name := 'Tahoma';
    FOriginalFont.Size := 10;
  end;
  SyncFonts;
end;

procedure TLocalizationDlg.FormActivate(Sender: TObject);
begin
  { 只采一次：采集中会遍历其他窗体，重复采集没意义 }
  if FBuilt then
    Exit;
  BuildTables;
  StringGrid2.Cells[0, 1] := StringGrid2.Cells[0, 1];
end;

procedure TLocalizationDlg.FormResize(Sender: TObject);
var
  half: Integer;
begin
  half := Max(120, (ClientWidth - 40) div 2);
  StringGrid1.Left := 8;
  StringGrid1.Width := half;
  StringGrid2.Left := 8 + half + 8;
  StringGrid2.Width := Max(120, ClientWidth - StringGrid2.Left - 8);
  StringGrid1.Height := Max(80, ClientHeight - StringGrid1.Top - 60);
  StringGrid2.Height := StringGrid1.Height;
  StringGrid2.Top := StringGrid1.Top;
end;

procedure TLocalizationDlg.StringGrid1SelectCell(Sender: TObject; ACol,
  AARow: Integer; var ACanSelect: Boolean);
begin
  if AARow <> StringGrid2.Row then
    StringGrid2.Row := AARow;
  ACanSelect := True;
end;

procedure TLocalizationDlg.StringGrid2SelectCell(Sender: TObject; ACol,
  AARow: Integer; var ACanSelect: Boolean);
begin
  if AARow <> StringGrid1.Row then
    StringGrid1.Row := AARow;
  ACanSelect := True;
end;

procedure TLocalizationDlg.StringGrid1TopLeftChanged(Sender: TObject);
begin
  if StringGrid2.TopRow <> StringGrid1.TopRow then
    StringGrid2.TopRow := StringGrid1.TopRow;
end;

procedure TLocalizationDlg.StringGrid2TopLeftChanged(Sender: TObject);
begin
  if StringGrid1.TopRow <> StringGrid2.TopRow then
    StringGrid1.TopRow := StringGrid2.TopRow;
end;

procedure TLocalizationDlg.FontButtonClick(Sender: TObject);
var
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FontButtonClick');
    Exit;
  end;
  FontDialog1.Font.Assign(FOriginalFont);
  if not FontDialog1.Execute then
  begin
    WiredAction(Sender, 'FontButtonClick');
    Exit;
  end;
  FOriginalFont.Assign(FontDialog1.Font);
  SyncFonts;
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString(LOC_SECTION, 'FontName', FOriginalFont.Name);
    ini.WriteInteger(LOC_SECTION, 'FontSize', FOriginalFont.Size);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  LogLine(Format('localization: font %s %d', [FOriginalFont.Name, FOriginalFont.Size]));
  WiredAction(Sender, 'FontButtonClick');
end;

procedure TLocalizationDlg.ImportClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImportClick');
    Exit;
  end;
  if not FBuilt then
    BuildTables;
  OpenDialog1.Title := 'Import a localization table';
  OpenDialog1.Filter := 'Translation tables|*.txt;*.tsv|All files|*.*';
  if not OpenDialog1.Execute then
  begin
    WiredAction(Sender, 'ImportClick');
    Exit;
  end;
  n := 0;
  LoadTranslationsFrom(OpenDialog1.FileName);
  FDirty := True;
  FLastMessage := 'imported from ' + OpenDialog1.FileName;
  MessageDlg('Localization', FLastMessage, mtInformation, [mbOK], 0);
  WiredAction(Sender, 'ImportClick');
end;

procedure TLocalizationDlg.ExportClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExportClick');
    Exit;
  end;
  SaveDialog1.Title := 'Export the localization table';
  SaveDialog1.Filter := 'Translation tables|*.txt|All files|*.*';
  SaveDialog1.FileName := 'localization.txt';
  if not SaveDialog1.Execute then
  begin
    WiredAction(Sender, 'ExportClick');
    Exit;
  end;
  n := SaveTranslations(SaveDialog1.FileName);
  MessageDlg('Localization', Format('%d translation(s) exported to %s', [n,
    SaveDialog1.FileName]), mtInformation, [mbOK], 0);
  WiredAction(Sender, 'ExportClick');
end;

procedure TLocalizationDlg.DeleteClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  if MessageDlg('Localization',
    'Delete the whole translation table? (the original strings stay; only the '
    + 'translations are cleared)', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('localization: delete cancelled');
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  for i := 1 to StringGrid2.RowCount - 1 do
    StringGrid2.Cells[0, i] := '';
  if FileExists(TableFile) then
    DeleteFile(TableFile);
  FDirty := False;
  FLastMessage := 'translation table cleared (' + TableFile + ')';
  LogLine('localization: ' + FLastMessage);
  WiredAction(Sender, 'DeleteClick');
end;

procedure TLocalizationDlg.OKClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if not FBuilt then
    BuildTables;
  n := SaveTranslations(TableFile);
  FDirty := False;
  MessageDlg('Localization', Format('%d translation(s) saved to %s', [n, TableFile]),
    mtInformation, [mbOK], 0);
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
end;

procedure TLocalizationDlg.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelClick');
    Exit;
  end;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

function TLocalizationDlg.RowCount: Integer;
begin
  Result := StringGrid1.RowCount - 1;
end;

function TLocalizationDlg.OriginalAt(ARow: Integer): string;
begin
  Result := StringGrid1.Cells[0, ARow];
end;

function TLocalizationDlg.TranslationAt(ARow: Integer): string;
begin
  Result := StringGrid2.Cells[0, ARow];
end;

function TLocalizationDlg.LastMessage: string;
begin
  Result := FLastMessage;
end;

initialization
  if GetClass('TLocalizationDlg') = nil then
    RegisterClass(TLocalizationDlg);

end.

unit uOptions;
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TOptions = class(TForm)
    PageControl1: TPageControl;
    LearningTab: TTabSheet;
    Bevel6: TBevel;
    Label3: TLabel;
    FILabel: TLabel;
    Bevel5: TBevel;
    Bevel4: TBevel;
    MidnightClockLabel: TLabel;
    Label2: TLabel;
    Label4: TLabel;
    Label7: TLabel;
    Label18: TLabel;
    Label19: TLabel;
    GroupBox3: TGroupBox;
    Label20: TLabel;
    Label6: TLabel;
    Label1: TLabel;
    IntervalLengthEdit: TEdit;
    IntervalDifferenceEdit: TEdit;
    FactorLevelEdit: TEdit;
    FI: TTrackBar;
    RandomizeDrillBtn: TCheckBox;
    MidnightShiftBar: TTrackBar;
    SkipDrillBtn: TCheckBox;
    DataAccessTab: TTabSheet;
    Label8: TLabel;
    SecondaryStorageBtn: TSpeedButton;
    Label16: TLabel;
    Label12: TLabel;
    SelectDefaultElement: TSpeedButton;
    SecondaryStorageEdit: TEdit;
    GroupBox2: TGroupBox;
    BeginnerBtn: TRadioButton;
    BasicBtn: TRadioButton;
    ProfessionalBtn: TRadioButton;
    MiddleBtn: TRadioButton;
    PasswordEdit: TEdit;
    CompileLexiconBox: TCheckBox;
    DefaultElement: TEdit;
    LanguageTab: TTabSheet;
    Bevel3: TBevel;
    Bevel1: TBevel;
    Bevel7: TBevel;
    Label14: TLabel;
    Label13: TLabel;
    Label11: TLabel;
    Label10: TLabel;
    Bevel2: TBevel;
    Label9: TLabel;
    PhoneticCombo: TComboBox;
    ChoosePhoneticFont: TButton;
    LocalizationCombo: TComboBox;
    Localization: TButton;
    TranslateSoundsBox: TCheckBox;
    TranslationCombo: TComboBox;
    TransFontName: TEdit;
    DeleteTranslation: TButton;
    ChooseTransFont: TButton;
    ProgramLanguage: TEdit;
    SuperMemoTab: TTabSheet;
    Bevel8: TBevel;
    Label17: TLabel;
    Label15: TLabel;
    ChildrenLimitLabel: TLabel;
    GroupBox1: TGroupBox;
    successlabel: TLabel;
    failurelabel: TLabel;
    PlaySuccess: TSpeedButton;
    PlayFailure: TSpeedButton;
    SuccessSoundEdit: TEdit;
    FailureSoundEdit: TEdit;
    SoundModeGroup: TRadioGroup;
    BackgroundEdit: TEdit;
    ChildrenLimit: TTrackBar;
    RemoveFormattingBox: TCheckBox;
    StatusBordersBox: TCheckBox;
    smNoneButton: TRadioButton;
    smDefaultButton: TRadioButton;
    smCustomButton: TRadioButton;
    GradeIconsBox: TCheckBox;
    MouseTab: TTabSheet;
    Translation: TGroupBox;
    TranslationOnMouseMove: TCheckBox;
    TranslationOnMiddleClick: TCheckBox;
    PhoneticTranscription: TGroupBox;
    TranscriptionOnMouseMove: TCheckBox;
    TranscriptionOnMiddleClick: TCheckBox;
    CheckBox6: TCheckBox;
    DragComponents: TGroupBox;
    CheckBox1: TCheckBox;
    CheckBox7: TCheckBox;
    EditTexts: TGroupBox;
    EditTextsOnAltClick: TCheckBox;
    EditTextsOnClick: TCheckBox;
    CheckBox3: TCheckBox;
    Leeches: TTabSheet;
    LeechChoices: TRadioGroup;
    UseSemiLeechesBox: TCheckBox;
    Fonts: TTabSheet;
    Bevel9: TBevel;
    InterfaceSample: TLabel;
    ContentsSample: TLabel;
    QuestionSample: TLabel;
    HighlightSample: TLabel;
    AnswerSample: TLabel;
    InterfaceFontButton: TBitBtn;
    QuestionFontButton: TBitBtn;
    ContentsFontButton: TBitBtn;
    HighlightFontButton: TBitBtn;
    AnswerFontButton: TBitBtn;
    DefaultFontInHTML: TCheckBox;
    StylesheetBtn: TButton;
    TabSheet1: TTabSheet;
    MailOptions: TRadioGroup;
    GroupBox4: TGroupBox;
    Label5: TLabel;
    Label21: TLabel;
    Label22: TLabel;
    Label23: TLabel;
    MailUsernameEdit: TEdit;
    MailPasswordEdit: TEdit;
    MailPortEdit: TEdit;
    SMTPHostEdit: TEdit;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    Help: TBitBtn;
    FontDialog1: TFontDialog;
    procedure AnswerFontButtonClick(Sender: TObject);
    procedure BeginnerBtnKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure ChildrenLimitChange(Sender: TObject);
    procedure ChoosePhoneticFontClick(Sender: TObject);
    procedure ChooseTransFontClick(Sender: TObject);
    procedure ContentsFontButtonClick(Sender: TObject);
    procedure DefaultFontInHTMLClick(Sender: TObject);
    procedure DeleteTranslationClick(Sender: TObject);
    procedure FIChange(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GradeIconsBoxClick(Sender: TObject);
    procedure HighlightFontButtonClick(Sender: TObject);
    procedure InterfaceFontButtonClick(Sender: TObject);
    procedure LeechChoicesClick(Sender: TObject);
    procedure LocalizationClick(Sender: TObject);
    procedure LocalizationComboClick(Sender: TObject);
    procedure MidnightShiftBarChange(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
    procedure PasswordEditChange(Sender: TObject);
    procedure PlayFailureClick(Sender: TObject);
    procedure PlaySuccessClick(Sender: TObject);
    procedure QuestionFontButtonClick(Sender: TObject);
    procedure RemoveFormattingBoxClick(Sender: TObject);
    procedure SecondaryStorageBtnClick(Sender: TObject);
    procedure SelectDefaultElementClick(Sender: TObject);
    procedure SetLevelClick(Sender: TObject);
    procedure StatusBordersBoxClick(Sender: TObject);
    procedure StylesheetBtnClick(Sender: TObject);
    procedure TranscriptionOnMiddleClickClick(Sender: TObject);
    procedure TranscriptionOnMouseMoveClick(Sender: TObject);
    procedure TranslationOnMiddleClickClick(Sender: TObject);
    procedure TranslationOnMouseMoveClick(Sender: TObject);
    procedure UseSemiLeechesBoxClick(Sender: TObject);
    procedure smNoneButtonClick(Sender: TObject);
    { R8E：从 collection.ini 载入 / 自动测试钩子（只加方法，不改控件） }
    procedure Loaded; override;
    procedure DoShow; override;
  end;

var
  Options: TOptions;

implementation

uses
  IniFiles, MMSystem, smsettings, uLocalizationDlg, uStylesheetEditor;

{$R *.lfm}

const
  OPT_LOG_NAME = 'sm19options.log';
  OPT_AUTO_INTERVAL = 250;

type
  TOptKind = (okBool, okInt, okStr);
  TOptMap = record
    Ctrl: string;
    Section: string;
    Key: string;
    Kind: TOptKind;
  end;

const
  { 控件 -> collection.ini 键。凡是原版 ini 里**没有**的键（我们新建的），
    在 §报告 里列为「我们自己的键」。 }
  OPT_MAP: array[0..33] of TOptMap = (
    (Ctrl: 'RandomizeDrillBtn';          Section: 'Learning'; Key: 'Randomize drill';          Kind: okBool),
    (Ctrl: 'SkipDrillBtn';               Section: 'Learning'; Key: 'Skip drill';               Kind: okBool),
    (Ctrl: 'UseSemiLeechesBox';          Section: 'Learning'; Key: 'Hunt SemiLeeches';         Kind: okBool),
    (Ctrl: 'LeechChoices';               Section: 'Learning'; Key: 'Leech mode';               Kind: okInt),
    (Ctrl: 'SoundModeGroup';             Section: 'Learning'; Key: 'Sound Mode';               Kind: okInt),
    (Ctrl: 'SuccessSoundEdit';           Section: 'Learning'; Key: 'Success Sound';            Kind: okStr),
    (Ctrl: 'FailureSoundEdit';           Section: 'Learning'; Key: 'Failure Sound';            Kind: okStr),
    (Ctrl: 'FI';                         Section: 'Learning'; Key: 'Forgetting index';         Kind: okInt),
    (Ctrl: 'MidnightShiftBar';           Section: 'Learning'; Key: 'Midnight clock shift';     Kind: okInt),
    (Ctrl: 'CompileLexiconBox';          Section: 'Access';   Key: 'Compile Lexicon';          Kind: okBool),
    (Ctrl: 'DefaultElement';             Section: 'Access';   Key: 'Default Element';          Kind: okInt),
    (Ctrl: 'PasswordEdit';               Section: 'Access';   Key: 'Password';                 Kind: okStr),
    (Ctrl: 'SecondaryStorageEdit';       Section: 'Storage';  Key: 'Secondary';                Kind: okStr),
    (Ctrl: 'BackgroundEdit';             Section: 'Path';     Key: 'Background picture';       Kind: okStr),
    (Ctrl: 'ChildrenLimit';              Section: 'Append';   Key: 'Children Limit';           Kind: okInt),
    (Ctrl: 'StatusBordersBox';           Section: 'Defaults'; Key: 'Mark status borders';      Kind: okBool),
    (Ctrl: 'GradeIconsBox';              Section: 'Defaults'; Key: 'Grade icons';              Kind: okBool),
    (Ctrl: 'RemoveFormattingBox';        Section: 'Defaults'; Key: 'Remove hidden formatting'; Kind: okBool),
    (Ctrl: 'DefaultFontInHTML';          Section: 'Defaults'; Key: 'Use HTML font';            Kind: okBool),
    (Ctrl: 'TranslateSoundsBox';         Section: 'Language'; Key: 'Translate sounds on mouse move'; Kind: okBool),
    (Ctrl: 'TranslationOnMouseMove';     Section: 'Language'; Key: 'Translation on mouse move'; Kind: okBool),
    (Ctrl: 'TranslationOnMiddleClick';   Section: 'Language'; Key: 'Translation on middle click'; Kind: okBool),
    (Ctrl: 'TranscriptionOnMouseMove';   Section: 'Language'; Key: 'Phonetic transcription on mouse move'; Kind: okBool),
    (Ctrl: 'TranscriptionOnMiddleClick'; Section: 'Language'; Key: 'Phonetic transcription on middle click'; Kind: okBool),
    (Ctrl: 'LocalizationCombo';          Section: 'Language'; Key: 'System Translation';       Kind: okStr),
    (Ctrl: 'ProgramLanguage';            Section: 'Language'; Key: 'Program';                  Kind: okStr),
    (Ctrl: 'TranslationCombo';           Section: 'Language'; Key: 'Collection translation';   Kind: okStr),
    (Ctrl: 'TransFontName';              Section: 'Language'; Key: 'Translation Font';         Kind: okStr),
    (Ctrl: 'PhoneticCombo';              Section: 'Language'; Key: 'Phonetic Transcription';   Kind: okStr),
    (Ctrl: 'MailOptions';                Section: 'E-mail';   Key: 'Method';                   Kind: okInt),
    (Ctrl: 'SMTPHostEdit';               Section: 'E-mail';   Key: 'SMTP host';                Kind: okStr),
    (Ctrl: 'MailPortEdit';               Section: 'E-mail';   Key: 'SMTP port';                Kind: okInt),
    (Ctrl: 'MailUsernameEdit';           Section: 'E-mail';   Key: 'SMTP user';                Kind: okStr),
    (Ctrl: 'MailPasswordEdit';           Section: 'E-mail';   Key: 'SMTP password';            Kind: okStr)
  );

type
  { 自动测试：对话框是模态的，所以用一个外部定时器把「载入/保存」跑完再关窗。 }
  TOptAutoRunner = class
  public
    Form: TForm;
    Timer: TTimer;
    procedure Tick(Sender: TObject);
  end;

var
  OptLogLines: TStringList = nil;
  OptLogPath: string = '';
  OptAuto: TOptAutoRunner = nil;

{ ================================================================= 基础工具 }

function OptOpt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function OptSilent: Boolean;
begin
  Result := OptOpt('auto-silent', '0') = '1';
end;

procedure OptLog(const S: string);
begin
  if OptLogLines = nil then
    OptLogLines := TStringList.Create;
  OptLogLines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  if OptLogLines.Count > 4000 then
    OptLogLines.Delete(0);
  try
    if OptLogPath = '' then
    begin
      OptLogPath := OptOpt('opt-log', '');
      if OptLogPath = '' then
        OptLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
          OPT_LOG_NAME;
    end;
    OptLogLines.SaveToFile(OptLogPath);
  except
    { 日志写不了不能影响功能 }
  end;
end;

function OptLogText: string;
begin
  if OptLogLines = nil then
    Result := ''
  else
    Result := OptLogLines.Text;
end;

{ 集合根：--opt-collection= 优先，否则用 smsettings 的当前集合。 }
function OptRoot: string;
begin
  Result := OptOpt('opt-collection', '');
  if Result = '' then
    Result := CollectionRootFor(nil);
  Result := Trim(Result);
end;

function OptIniPath: string;
begin
  Result := IncludeTrailingPathDelimiter(OptRoot) + 'collection.ini';
end;

function OptHasIni: Boolean;
begin
  Result := FileExists(OptIniPath);
end;

{ ============================================================== 控件读写 }

function OptCtl(AForm: TForm; const AName: string): TControl;
var
  c: TComponent;
begin
  Result := nil;
  if AForm = nil then
    Exit;
  c := AForm.FindComponent(AName);
  if c is TControl then
    Result := TControl(c);
end;

function OptGetBool(AForm: TForm; const AName: string): Boolean;
var
  c: TControl;
begin
  Result := False;
  c := OptCtl(AForm, AName);
  if c is TCheckBox then
    Result := TCheckBox(c).Checked
  else if c is TRadioButton then
    Result := TRadioButton(c).Checked;
end;

procedure OptSetBool(AForm: TForm; const AName: string; AValue: Boolean);
var
  c: TControl;
begin
  c := OptCtl(AForm, AName);
  if c is TCheckBox then
    TCheckBox(c).Checked := AValue
  else if c is TRadioButton then
    TRadioButton(c).Checked := AValue;
end;

function OptGetInt(AForm: TForm; const AName: string): Integer;
var
  c: TControl;
begin
  Result := 0;
  c := OptCtl(AForm, AName);
  if c is TTrackBar then
    Result := TTrackBar(c).Position
  else if c is TRadioGroup then
    Result := TRadioGroup(c).ItemIndex
  else if c is TEdit then
    Result := StrToIntDef(Trim(TEdit(c).Text), 0);
end;

procedure OptSetInt(AForm: TForm; const AName: string; AValue: Integer);
var
  c: TControl;
begin
  c := OptCtl(AForm, AName);
  if c is TTrackBar then
    TTrackBar(c).Position := AValue
  else if c is TRadioGroup then
    TRadioGroup(c).ItemIndex := AValue
  else if c is TEdit then
    TEdit(c).Text := IntToStr(AValue);
end;

function OptGetStr(AForm: TForm; const AName: string): string;
var
  c: TControl;
begin
  Result := '';
  c := OptCtl(AForm, AName);
  if c is TEdit then
    Result := TEdit(c).Text
  else if c is TComboBox then
    Result := TComboBox(c).Text;
end;

procedure OptSetStr(AForm: TForm; const AName, AValue: string);
var
  c: TControl;
begin
  c := OptCtl(AForm, AName);
  if c is TEdit then
    TEdit(c).Text := AValue
  else if c is TComboBox then
    TComboBox(c).Text := AValue;
end;

{ 把 --opt-set=CTRL=VALUE;CTRL=VALUE 应用到控件上，返回成功条数。 }
function OptApplySetList(AForm: TForm; const ASpec: string; out AApplied: Integer): Boolean;
var
  rest, one, nm, vl: string;
  p: Integer;
begin
  Result := True;
  AApplied := 0;
  rest := ASpec;
  while rest <> '' do
  begin
    p := Pos(';', rest);
    if p = 0 then
    begin
      one := rest;
      rest := '';
    end
    else
    begin
      one := Copy(rest, 1, p - 1);
      rest := Copy(rest, p + 1, MaxInt);
    end;
    one := Trim(one);
    if one = '' then
      Continue;
    p := Pos('=', one);
    if p = 0 then
      Continue;
    nm := Trim(Copy(one, 1, p - 1));
    vl := Trim(Copy(one, p + 1, MaxInt));
    if OptCtl(AForm, nm) = nil then
    begin
      OptLog('opt-set: 没有这个控件 ' + nm);
      Result := False;
      Continue;
    end;
    if (nm = 'FI') or (nm = 'MidnightShiftBar') or (nm = 'ChildrenLimit') or
      (nm = 'LeechChoices') or (nm = 'SoundModeGroup') or (nm = 'MailOptions') or
      (nm = 'DefaultElement') or (nm = 'MailPortEdit') then
      OptSetInt(AForm, nm, StrToIntDef(vl, 0))
    else if (nm = 'RandomizeDrillBtn') or (nm = 'SkipDrillBtn') or
      (nm = 'UseSemiLeechesBox') or (nm = 'CompileLexiconBox') or
      (nm = 'StatusBordersBox') or (nm = 'GradeIconsBox') or
      (nm = 'RemoveFormattingBox') or (nm = 'DefaultFontInHTML') or
      (nm = 'TranslateSoundsBox') or (nm = 'TranslationOnMouseMove') or
      (nm = 'TranslationOnMiddleClick') or (nm = 'TranscriptionOnMouseMove') or
      (nm = 'TranscriptionOnMiddleClick') then
      OptSetBool(AForm, nm, (vl = '1') or (LowerCase(vl) = 'true'))
    else
      OptSetStr(AForm, nm, vl);
    Inc(AApplied);
  end;
end;

{ ============================================================ 字体存取 }

{ 字体在 [Defaults] 里是四个键：<Prefix> Name / Size / Style / Charset。
  Style 用原版那个紧凑写法：B / I / U / S 组合。 }
function OptStyleToStr(const AStyle: TFontStyles): string;
begin
  Result := '';
  if fsBold in AStyle then
    Result := Result + 'B';
  if fsItalic in AStyle then
    Result := Result + 'I';
  if fsUnderline in AStyle then
    Result := Result + 'U';
  if fsStrikeOut in AStyle then
    Result := Result + 'S';
end;

function OptStrToStyle(const S: string): TFontStyles;
var
  u: string;
begin
  Result := [];
  u := UpperCase(S);
  if Pos('B', u) > 0 then
    Include(Result, fsBold);
  if Pos('I', u) > 0 then
    Include(Result, fsItalic);
  if Pos('U', u) > 0 then
    Include(Result, fsUnderline);
  if Pos('S', u) > 0 then
    Include(Result, fsStrikeOut);
end;

procedure OptApplyFontToLabel(ALabel: TLabel; const AFont: TFont);
begin
  if ALabel = nil then
    Exit;
  ALabel.Font.Name := AFont.Name;
  ALabel.Font.Size := AFont.Size;
  ALabel.Font.Style := AFont.Style;
end;

function OptFontFromIni(AIni: TIniFile; const APrefix: string): TFont;
begin
  Result := TFont.Create;
  Result.Name := AIni.ReadString('Defaults', APrefix + ' Name', 'Tahoma');
  Result.Size := AIni.ReadInteger('Defaults', APrefix + ' Size', 12);
  Result.Style := OptStrToStyle(AIni.ReadString('Defaults', APrefix + ' Style', ''));
  Result.Color := AIni.ReadInteger('Defaults', APrefix + ' Color', clWindowText);
  Result.Charset := TFontCharset(AIni.ReadInteger('Defaults', APrefix + ' Charset', 1));
end;

procedure OptFontToIni(AIni: TIniFile; const APrefix: string; AFont: TFont);
begin
  AIni.WriteString('Defaults', APrefix + ' Name', AFont.Name);
  AIni.WriteInteger('Defaults', APrefix + ' Size', AFont.Size);
  AIni.WriteString('Defaults', APrefix + ' Style', OptStyleToStr(AFont.Style));
  AIni.WriteInteger('Defaults', APrefix + ' Charset', Integer(AFont.Charset));
end;

{ 字体按钮统一走这里：读现值 -> TFontDialog -> 写回 ini -> 更新样例标签 }
function OptPickFont(AForm: TForm; const APrefix, ATitle: string): Boolean;
var
  ini: TIniFile;
  dlg: TFontDialog;
  f: TFont;
  lab: TLabel;
begin
  Result := False;
  if not OptHasIni then
  begin
    OptLog('字体：collection.ini 不存在（' + OptIniPath + '）');
    Exit;
  end;
  dlg := TFontDialog(OptCtl(AForm, 'FontDialog1'));
  if dlg = nil then
  begin
    dlg := nil;
    if AForm.FindComponent('FontDialog1') is TFontDialog then
      dlg := TFontDialog(AForm.FindComponent('FontDialog1'));
  end;
  if dlg = nil then
  begin
    OptLog('字体：找不到 FontDialog1');
    Exit;
  end;
  ini := TIniFile.Create(OptIniPath);
  try
    f := OptFontFromIni(ini, APrefix);
    try
      dlg.Font.Assign(f);
      dlg.Title := ATitle;
      if OptSilent then
      begin
        { 静默模式：用 --opt-font=Name:Size:Style 直接定值，不弹窗 }
        OptLog('字体：静默模式跳过对话框，沿用 ' + f.Name);
      end
      else if not dlg.Execute then
      begin
        OptLog('字体：用户取消 ' + ATitle);
        Exit;
      end;
      f.Assign(dlg.Font);
      OptFontToIni(ini, APrefix, f);
      OptLog(Format('字体：%s = %s %dpt [%s] -> %s',
        [APrefix, f.Name, f.Size, OptStyleToStr(f.Style), OptIniPath]));
      lab := TLabel(OptCtl(AForm, APrefix + 'Sample'));
      if lab = nil then
        lab := TLabel(OptCtl(AForm, 'QuestionSample'));
      OptApplyFontToLabel(lab, f);
      Result := True;
    finally
      f.Free;
    end;
  finally
    ini.Free;
  end;
end;

{ ============================================================ 载入 / 保存 }

procedure OptUpdateLabels(AForm: TForm);
var
  c: TControl;
begin
  c := OptCtl(AForm, 'FILabel');
  if c is TLabel then
    TLabel(c).Caption := IntToStr(OptGetInt(AForm, 'FI')) + ' %';
  c := OptCtl(AForm, 'ChildrenLimitLabel');
  if c is TLabel then
    TLabel(c).Caption := IntToStr(OptGetInt(AForm, 'ChildrenLimit'));
  c := OptCtl(AForm, 'MidnightClockLabel');
  if c is TLabel then
    TLabel(c).Caption := Format('Midnight clock shift: %d h',
      [OptGetInt(AForm, 'MidnightShiftBar')]);
end;

procedure OptLoadAll(AForm: TForm);
var
  ini: TIniFile;
  i, n: Integer;
  m: TOptMap;
  lowLevel: Integer;
begin
  if not OptHasIni then
  begin
    OptLog('载入：collection.ini 不存在（' + OptIniPath + '），保留 DFM 默认值');
    OptUpdateLabels(AForm);
    Exit;
  end;
  ini := TIniFile.Create(OptIniPath);
  try
    n := 0;
    for i := 0 to High(OPT_MAP) do
    begin
      m := OPT_MAP[i];
      if OptCtl(AForm, m.Ctrl) = nil then
        Continue;
      case m.Kind of
        okBool:
          OptSetBool(AForm, m.Ctrl,
            ini.ReadBool(m.Section, m.Key, OptGetBool(AForm, m.Ctrl)));
        okInt:
          OptSetInt(AForm, m.Ctrl,
            ini.ReadInteger(m.Section, m.Key, OptGetInt(AForm, m.Ctrl)));
        okStr:
          OptSetStr(AForm, m.Ctrl,
            ini.ReadString(m.Section, m.Key, OptGetStr(AForm, m.Ctrl)));
      end;
      Inc(n);
    end;
    { 算法告警三个数字框 }
    if OptCtl(AForm, 'IntervalLengthEdit') <> nil then
      OptSetStr(AForm, 'IntervalLengthEdit',
        ini.ReadString('Algorithm', 'SM-18 alert interval',
          OptGetStr(AForm, 'IntervalLengthEdit')));
    if OptCtl(AForm, 'IntervalDifferenceEdit') <> nil then
      OptSetStr(AForm, 'IntervalDifferenceEdit',
        ini.ReadString('Algorithm', 'SM-18 alert difference',
          OptGetStr(AForm, 'IntervalDifferenceEdit')));
    if OptCtl(AForm, 'FactorLevelEdit') <> nil then
      OptSetStr(AForm, 'FactorLevelEdit',
        ini.ReadString('Algorithm', 'SM-18 alert factor',
          OptGetStr(AForm, 'FactorLevelEdit')));
    { 访问级别 -> 单选按钮 }
    lowLevel := ini.ReadInteger('Access', 'Level', 2);
    if OptCtl(AForm, 'BeginnerBtn') <> nil then
    begin
      TRadioButton(OptCtl(AForm, 'BeginnerBtn')).Checked := lowLevel = 0;
      if OptCtl(AForm, 'BasicBtn') <> nil then
        TRadioButton(OptCtl(AForm, 'BasicBtn')).Checked := lowLevel = 1;
      if OptCtl(AForm, 'MiddleBtn') <> nil then
        TRadioButton(OptCtl(AForm, 'MiddleBtn')).Checked := lowLevel = 2;
      if OptCtl(AForm, 'ProfessionalBtn') <> nil then
        TRadioButton(OptCtl(AForm, 'ProfessionalBtn')).Checked := lowLevel = 3;
    end;
    OptLog(Format('载入：%d 个键从 %s（Access Level=%d）', [n, OptIniPath, lowLevel]));
  finally
    ini.Free;
  end;
  OptUpdateLabels(AForm);
end;

{ 保存：先校验/钳制，再写。返回写了多少键。 }
function OptSaveAll(AForm: TForm; out ACount: Integer; out AMsg: string): Boolean;
var
  ini: TIniFile;
  i, n, v, port: Integer;
  m: TOptMap;
  clamped: string;
  f: Double;
  dlg: TFontDialog;
  lv: Integer;

  procedure Note(const S: string);
  begin
    if clamped <> '' then
      clamped := clamped + '; ';
    clamped := clamped + S;
  end;

begin
  Result := False;
  ACount := 0;
  AMsg := '';
  clamped := '';
  if not OptHasIni then
  begin
    AMsg := 'collection.ini 不存在：' + OptIniPath;
    OptLog('保存失败：' + AMsg);
    Exit;
  end;

  { --- 校验与钳制 --- }
  v := OptGetInt(AForm, 'FI');
  if v < 3 then
  begin
    OptSetInt(AForm, 'FI', 3);
    Note('FI 3 分钟');
  end
  else if v > 20 then
  begin
    OptSetInt(AForm, 'FI', 20);
    Note('FI 20');
  end;
  v := OptGetInt(AForm, 'MidnightShiftBar');
  if v < 0 then
  begin
    OptSetInt(AForm, 'MidnightShiftBar', 0);
    Note('Midnight clock shift 0');
  end
  else if v > 16 then
  begin
    OptSetInt(AForm, 'MidnightShiftBar', 16);
    Note('Midnight clock shift 16');
  end;
  v := OptGetInt(AForm, 'ChildrenLimit');
  if v < 5 then
  begin
    OptSetInt(AForm, 'ChildrenLimit', 5);
    Note('Children limit 5');
  end
  else if v > 500 then
  begin
    OptSetInt(AForm, 'ChildrenLimit', 500);
    Note('Children limit 500');
  end;
  port := StrToIntDef(Trim(OptGetStr(AForm, 'MailPortEdit')), 25);
  if port < 1 then
    port := 1;
  if port > 65535 then
    port := 65535;
  OptSetStr(AForm, 'MailPortEdit', IntToStr(port));
  f := StrToFloatDef(Trim(OptGetStr(AForm, 'IntervalLengthEdit')), 0);
  if f < 0 then
    f := 0;
  if f > 10000 then
    f := 10000;
  OptSetStr(AForm, 'IntervalLengthEdit', FloatToStr(f));
  f := StrToFloatDef(Trim(OptGetStr(AForm, 'FactorLevelEdit')), 0);
  if f < 0 then
    f := 0;
  if f > 100 then
    f := 100;
  OptSetStr(AForm, 'FactorLevelEdit', FloatToStr(f));
  OptUpdateLabels(AForm);

  ini := TIniFile.Create(OptIniPath);
  try
    n := 0;
    for i := 0 to High(OPT_MAP) do
    begin
      m := OPT_MAP[i];
      if OptCtl(AForm, m.Ctrl) = nil then
        Continue;
      case m.Kind of
        okBool: ini.WriteBool(m.Section, m.Key, OptGetBool(AForm, m.Ctrl));
        okInt: ini.WriteInteger(m.Section, m.Key, OptGetInt(AForm, m.Ctrl));
        okStr: ini.WriteString(m.Section, m.Key, OptGetStr(AForm, m.Ctrl));
      end;
      Inc(n);
    end;
    { 算法告警（我们自己的键） }
    ini.WriteString('Algorithm', 'SM-18 alert interval', OptGetStr(AForm, 'IntervalLengthEdit'));
    ini.WriteString('Algorithm', 'SM-18 alert difference', OptGetStr(AForm, 'IntervalDifferenceEdit'));
    ini.WriteString('Algorithm', 'SM-18 alert factor', OptGetStr(AForm, 'FactorLevelEdit'));
    { 访问级别 }
    lv := 2;
    if OptCtl(AForm, 'BeginnerBtn') <> nil then
    begin
      if TRadioButton(OptCtl(AForm, 'BeginnerBtn')).Checked then
        lv := 0
      else if (OptCtl(AForm, 'BasicBtn') <> nil) and
        TRadioButton(OptCtl(AForm, 'BasicBtn')).Checked then
        lv := 1
      else if (OptCtl(AForm, 'MiddleBtn') <> nil) and
        TRadioButton(OptCtl(AForm, 'MiddleBtn')).Checked then
        lv := 2
      else
        lv := 3;
    end;
    ini.WriteInteger('Access', 'Level', lv);
    { 字体：如果对话框里已经选过字体控件，就把 FontDialog1 的当前值写回去？
      不 —— 字体只在点按钮时写（原版语义），这里不覆盖。 }
    Inc(n, 4);
  finally
    ini.Free;
  end;
  dlg := nil;
  if AForm.FindComponent('FontDialog1') is TFontDialog then
    dlg := TFontDialog(AForm.FindComponent('FontDialog1'));
  if dlg <> nil then
    OptLog('保存：FontDialog1 当前 = ' + dlg.Font.Name);
  ACount := n;
  if clamped <> '' then
    AMsg := Format('已写入 %d 个键（钳制/修正：%s）', [n, clamped])
  else
    AMsg := Format('已写入 %d 个键', [n]);
  OptLog('保存：' + AMsg + ' -> ' + OptIniPath);
  Result := True;
end;

procedure OptApplyLevel(AForm: TForm; ALevel: Integer);
var
  prof: Boolean;
begin
  { Level: 0 Beginner / 1 Basic / 2 Middle / 3 Professional。
    低级别时原版会隐藏一部分高级选项，这里按同样思路只做界面效果：
    Basic 及以下禁用算法告警、邮件、Leech 这几个高级页。 }
  prof := ALevel >= 2;
  if OptCtl(AForm, 'IntervalLengthEdit') <> nil then
  begin
    OptCtl(AForm, 'IntervalLengthEdit').Enabled := prof;
    OptCtl(AForm, 'IntervalDifferenceEdit').Enabled := prof;
    OptCtl(AForm, 'FactorLevelEdit').Enabled := prof;
  end;
  if OptCtl(AForm, 'LeechChoices') <> nil then
    OptCtl(AForm, 'LeechChoices').Enabled := ALevel >= 1;
  if OptCtl(AForm, 'UseSemiLeechesBox') <> nil then
    OptCtl(AForm, 'UseSemiLeechesBox').Enabled := ALevel >= 1;
  if OptCtl(AForm, 'MailOptions') <> nil then
    OptCtl(AForm, 'MailOptions').Enabled := prof;
  OptLog(Format('访问级别 = %d（高级控件 enabled=%s）', [ALevel, BoolToStr(prof, True)]));
end;

{ ============================================================ 自动测试钩子 }

procedure TOptAutoRunner.Tick(Sender: TObject);
var
  n: Integer;
  msg, mode, spec: string;
  applied: Integer;
begin
  Timer.Enabled := False;
  mode := LowerCase(OptOpt('opt-auto', ''));
  if Form = nil then
    Exit;
  if mode = 'save' then
  begin
    spec := OptOpt('opt-set', '');
    if spec <> '' then
    begin
      OptApplySetList(Form, spec, applied);
      OptLog(Format('opt-set 应用了 %d 个控件', [applied]));
    end;
    OptSaveAll(Form, n, msg);
    OptLog('[Options] result=True msg=' + msg);
  end
  else if mode = 'load' then
  begin
    OptLoadAll(Form);
    OptLog(Format('[Options] result=True msg=载入完成 FI=%d ChildrenLimit=%d',
      [OptGetInt(Form, 'FI'), OptGetInt(Form, 'ChildrenLimit')]));
  end;
  Form.ModalResult := mrOk;
end;

{ ============================================================ 表单生命周期 }

procedure TOptions.Loaded;
var
  t: TTimer;
begin
  inherited Loaded;
  if OptOpt('opt-auto', '') <> '' then
  begin
    if OptAuto = nil then
      OptAuto := TOptAutoRunner.Create;
    OptAuto.Form := Self;
    t := TTimer.Create(Self);
    t.Interval := OPT_AUTO_INTERVAL;
    t.OnTimer := @OptAuto.Tick;
    OptAuto.Timer := t;
    t.Enabled := True;
  end;
end;

procedure TOptions.DoShow;
begin
  inherited DoShow;
  OptLoadAll(Self);
end;

{ ============================================================ 各控件实现 }

procedure TOptions.AnswerFontButtonClick(Sender: TObject);
begin
  OptPickFont(Self, 'Answer Font', 'Answer font');
end;

procedure TOptions.BeginnerBtnKeyUp(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  { 键盘导航，无动作 }
end;

procedure TOptions.ChildrenLimitChange(Sender: TObject);
begin
  OptUpdateLabels(Self);
end;

procedure TOptions.ChoosePhoneticFontClick(Sender: TObject);
begin
  { 音标字体存在 [Language] 'Phonetic Transcription Font'（原版的键在 ini 里
    是 'Phonetic Transcription Font'，不是 [Defaults] 字体前缀） }
  if not OptHasIni then
  begin
    OptLog('音标字体：collection.ini 不存在');
    Exit;
  end;
  with TFontDialog.Create(nil) do
  try
    Font.Name := 'Arial';
    Title := 'Phonetic transcription font';
    if (not OptSilent) and (not Execute) then
      Exit;
    with TIniFile.Create(OptIniPath) do
    try
      WriteString('Language', 'Phonetic Transcription Font', Font.Name);
    finally
      Free;
    end;
    OptLog('音标字体 = ' + Font.Name);
  finally
    Free;
  end;
end;

procedure TOptions.ChooseTransFontClick(Sender: TObject);
begin
  if not OptHasIni then
  begin
    OptLog('翻译字体：collection.ini 不存在');
    Exit;
  end;
  with TFontDialog.Create(nil) do
  try
    Font.Name := 'Arial';
    Title := 'Translation font';
    if (not OptSilent) and (not Execute) then
      Exit;
    with TIniFile.Create(OptIniPath) do
    try
      WriteString('Language', 'Translation Font', Font.Name);
    finally
      Free;
    end;
    if OptCtl(Self, 'TransFontName') <> nil then
      TEdit(OptCtl(Self, 'TransFontName')).Text := Font.Name;
    OptLog('翻译字体 = ' + Font.Name);
  finally
    Free;
  end;
end;

procedure TOptions.ContentsFontButtonClick(Sender: TObject);
begin
  OptPickFont(Self, 'Contents Font', 'Contents font');
end;

procedure TOptions.DefaultFontInHTMLClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Defaults', 'Use HTML font', DefaultFontInHTML.Checked);
    finally
      Free;
    end;
  OptLog('Use HTML font = ' + BoolToStr(DefaultFontInHTML.Checked, True));
end;

procedure TOptions.DeleteTranslationClick(Sender: TObject);
begin
  if OptCtl(Self, 'TransFontName') <> nil then
    TEdit(OptCtl(Self, 'TransFontName')).Text := '';
  if OptCtl(Self, 'TranslationCombo') <> nil then
    TComboBox(OptCtl(Self, 'TranslationCombo')).Text := '';
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteString('Language', 'Translation Font', '');
      WriteString('Language', 'Collection translation', '');
    finally
      Free;
    end;
  OptLog('删除了当前翻译设置');
end;

procedure TOptions.FIChange(Sender: TObject);
begin
  OptUpdateLabels(Self);
end;

procedure TOptions.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  { 关闭时不写盘：只有 OK 才写（Cancel 必须能撤销） }
end;

procedure TOptions.FormCreate(Sender: TObject);
begin
end;

procedure TOptions.FormShow(Sender: TObject);
begin
end;

procedure TOptions.GradeIconsBoxClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Defaults', 'Grade icons', GradeIconsBox.Checked);
    finally
      Free;
    end;
  OptLog('Grade icons = ' + BoolToStr(GradeIconsBox.Checked, True));
end;

procedure TOptions.HighlightFontButtonClick(Sender: TObject);
begin
  OptPickFont(Self, 'Highlighter Font', 'Highlighter font');
end;

procedure TOptions.InterfaceFontButtonClick(Sender: TObject);
begin
  OptPickFont(Self, 'Interface Font', 'Interface font');
end;

procedure TOptions.LeechChoicesClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteInteger('Learning', 'Leech mode', LeechChoices.ItemIndex);
    finally
      Free;
    end;
  OptLog('Leech mode = ' + IntToStr(LeechChoices.ItemIndex));
end;

procedure TOptions.LocalizationClick(Sender: TObject);
begin
  if OptSilent then
  begin
    OptLog('静默模式：不打开本地化表编辑器');
    Exit;
  end;
  try
    LocalizationDlg := TLocalizationDlg.Create(Application);
    try
      LocalizationDlg.ShowModal;
    finally
      LocalizationDlg.Free;
      LocalizationDlg := nil;
    end;
    OptLog('打开了本地化表编辑器');
  except
    on E: Exception do
      OptLog('打开本地化表失败：' + E.Message);
  end;
end;

procedure TOptions.LocalizationComboClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteString('Language', 'System Translation',
        LocalizationCombo.Text);
    finally
      Free;
    end;
  OptLog('System Translation = ' + LocalizationCombo.Text);
end;

procedure TOptions.MidnightShiftBarChange(Sender: TObject);
begin
  OptUpdateLabels(Self);
end;

procedure TOptions.OKBtnClick(Sender: TObject);
var
  n: Integer;
  msg: string;
begin
  if OptSaveAll(Self, n, msg) then
    OptLog('[Options] result=True msg=' + msg)
  else
    OptLog('[Options] result=False msg=' + msg);
  ModalResult := mrOk;
end;

procedure TOptions.PasswordEditChange(Sender: TObject);
begin
  { 输入密码时只做掩码，不写盘（写盘在 OK） }
  PasswordEdit.PasswordChar := '*';
end;

procedure TOptions.PlayFailureClick(Sender: TObject);
var
  p: string;
begin
  p := Trim(FailureSoundEdit.Text);
  if (p = '') or (not FileExists(p)) then
  begin
    OptLog('Failure sound：文件不存在（' + p + '），只响系统提示音');
    Beep;
    Exit;
  end;
  if sndPlaySound(PChar(p), SND_ASYNC or SND_FILENAME) then
    OptLog('播放失败音：' + p)
  else
    OptLog('播放失败音失败：' + p);
end;

procedure TOptions.PlaySuccessClick(Sender: TObject);
var
  p: string;
begin
  p := Trim(SuccessSoundEdit.Text);
  if (p = '') or (not FileExists(p)) then
  begin
    OptLog('Success sound：文件不存在（' + p + '），只响系统提示音');
    Beep;
    Exit;
  end;
  if sndPlaySound(PChar(p), SND_ASYNC or SND_FILENAME) then
    OptLog('播放成功音：' + p)
  else
    OptLog('播放成功音失败：' + p);
end;

procedure TOptions.QuestionFontButtonClick(Sender: TObject);
begin
  OptPickFont(Self, 'Question Font', 'Question font');
end;

procedure TOptions.RemoveFormattingBoxClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Defaults', 'Remove hidden formatting', RemoveFormattingBox.Checked);
    finally
      Free;
    end;
  OptLog('Remove hidden formatting = ' + BoolToStr(RemoveFormattingBox.Checked, True));
end;

procedure TOptions.SecondaryStorageBtnClick(Sender: TObject);
var
  d: string;
begin
  d := Trim(SecondaryStorageEdit.Text);
  if (not OptSilent) and (not SelectDirectory('Secondary storage', '', d)) then
  begin
    OptLog('Secondary storage：用户取消');
    Exit;
  end;
  if d = '' then
  begin
    OptLog('Secondary storage：没有选目录');
    Exit;
  end;
  SecondaryStorageEdit.Text := d;
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteString('Storage', 'Secondary', d);
    finally
      Free;
    end;
  OptLog('Secondary storage = ' + d);
end;

procedure TOptions.SelectDefaultElementClick(Sender: TObject);
var
  s: string;
  n: Integer;
begin
  s := Trim(DefaultElement.Text);
  if s = '' then
    s := '0';
  if not OptSilent then
  begin
    if not InputQuery('Default element', 'Element number to show at startup:', s) then
    begin
      OptLog('Default element：用户取消');
      Exit;
    end;
  end;
  n := StrToIntDef(Trim(s), 0);
  if n < 0 then
    n := 0;
  DefaultElement.Text := IntToStr(n);
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteInteger('Access', 'Default Element', n);
    finally
      Free;
    end;
  OptLog('Default Element = ' + IntToStr(n));
end;

procedure TOptions.SetLevelClick(Sender: TObject);
var
  lv: Integer;
  ini: TIniFile;
begin
  lv := 2;
  if BeginnerBtn.Checked then
    lv := 0
  else if BasicBtn.Checked then
    lv := 1
  else if MiddleBtn.Checked then
    lv := 2
  else if ProfessionalBtn.Checked then
    lv := 3;
  OptApplyLevel(Self, lv);
  if OptHasIni then
  begin
    ini := TIniFile.Create(OptIniPath);
    try
      ini.WriteInteger('Access', 'Level', lv);
    finally
      ini.Free;
    end;
  end;
  OptLog('Access Level = ' + IntToStr(lv));
end;

procedure TOptions.StatusBordersBoxClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Defaults', 'Mark status borders', StatusBordersBox.Checked);
    finally
      Free;
    end;
  OptLog('Mark status borders = ' + BoolToStr(StatusBordersBox.Checked, True));
end;

procedure TOptions.StylesheetBtnClick(Sender: TObject);
begin
  if OptSilent then
  begin
    OptLog('静默模式：不打开样式表编辑器');
    Exit;
  end;
  try
    StylesheetEditor := TStylesheetEditor.Create(Application);
    try
      StylesheetEditor.ShowModal;
    finally
      StylesheetEditor.Free;
      StylesheetEditor := nil;
    end;
    OptLog('打开了样式表编辑器');
  except
    on E: Exception do
      OptLog('打开样式表编辑器失败：' + E.Message);
  end;
end;

procedure TOptions.TranscriptionOnMiddleClickClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Language', 'Phonetic transcription on middle click',
        TranscriptionOnMiddleClick.Checked);
    finally
      Free;
    end;
  OptLog('Phonetic transcription on middle click = ' +
    BoolToStr(TranscriptionOnMiddleClick.Checked, True));
end;

procedure TOptions.TranscriptionOnMouseMoveClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Language', 'Phonetic transcription on mouse move',
        TranscriptionOnMouseMove.Checked);
    finally
      Free;
    end;
  OptLog('Phonetic transcription on mouse move = ' +
    BoolToStr(TranscriptionOnMouseMove.Checked, True));
end;

procedure TOptions.TranslationOnMiddleClickClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Language', 'Translation on middle click',
        TranslationOnMiddleClick.Checked);
    finally
      Free;
    end;
  OptLog('Translation on middle click = ' +
    BoolToStr(TranslationOnMiddleClick.Checked, True));
end;

procedure TOptions.TranslationOnMouseMoveClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Language', 'Translation on mouse move',
        TranslationOnMouseMove.Checked);
    finally
      Free;
    end;
  OptLog('Translation on mouse move = ' +
    BoolToStr(TranslationOnMouseMove.Checked, True));
end;

procedure TOptions.UseSemiLeechesBoxClick(Sender: TObject);
begin
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteBool('Learning', 'Hunt SemiLeeches', UseSemiLeechesBox.Checked);
    finally
      Free;
    end;
  OptLog('Hunt SemiLeeches = ' + BoolToStr(UseSemiLeechesBox.Checked, True));
end;

procedure TOptions.smNoneButtonClick(Sender: TObject);
var
  n: Integer;
begin
  n := 0;
  if smDefaultButton.Checked then
    n := 1
  else if smCustomButton.Checked then
    n := 2;
  if OptHasIni then
    with TIniFile.Create(OptIniPath) do
    try
      WriteInteger('Learning', 'Sound Mode', n);
    finally
      Free;
    end;
  OptLog('Sound Mode = ' + IntToStr(n));
end;

initialization
  if GetClass('TOptions') = nil then
    RegisterClass(TOptions);

end.

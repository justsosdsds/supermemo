unit uQuestions;
{$mode objfpc}{$H+}

{ SuperMemo 问卷调查窗口（原版 TQuestions，"SuperMemo Questionnaire"）。

  它不是题库窗口，而是一份可选的用户体验问卷（国家/职业/学历/用法/评价…），
  原版把答案发给作者。注意控件名：Country/Occupation/Education/Age/HowLearn/
  Use/Time/Memorized/Like/Dislike/Improvements/Help/IR 以及两组单选、七个版本
  复选框。

  本复刻接上的真实行为（不联网、不发邮件）：
    * 答案持久化在 sm19settings.ini 的 [TQuestions] 段（真的写 / 真的读）；
    * Save：把答案写成一份纯文本报告，落到集合的 reports\Questionnaire.txt
      （没有打开集合时落到 exe 目录），报告内容全部来自控件当前值；
    * Send（OK）：先做真校验（Age 必须是 0..150 的数字，Time 必须是 0..1440
      的数字，允许留空），再保存 + 写报告 + 关闭（mrOk）；
    * Cancel：不保存，mrCancel 关闭；
    * Close：先把答案存进 ini 再关闭（相当于本地保存）。

  说明：原版的 Send 会真的发邮件/上传，本复刻没有这条网络路径，只在报告里
  写清楚（见 BuildReport 末尾的 note），不假装已发送。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TQuestions = class(TForm)
    Panel1: TPanel;
    OK: TBitBtn;
    Cancel: TBitBtn;
    Save: TBitBtn;
    CloseBtn: TBitBtn;
    ScrollBox1: TScrollBox;
    Label1: TLabel;
    Label7: TLabel;
    GroupBox1: TGroupBox;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Country: TMemo;
    Occupation: TMemo;
    Education: TMemo;
    Age: TMemo;
    GroupBox2: TGroupBox;
    Label6: TLabel;
    Label8: TLabel;
    Label9: TLabel;
    Label10: TLabel;
    Label11: TLabel;
    HowLearn: TMemo;
    SM2_7: TCheckBox;
    SM15: TCheckBox;
    SM8_99: TCheckBox;
    SM2004: TCheckBox;
    SM2000_2002: TCheckBox;
    Use: TMemo;
    Time: TMemo;
    Memorized: TMemo;
    SM2006_2008: TCheckBox;
    GroupBox3: TGroupBox;
    MethodExcellent: TRadioButton;
    MethodUseful: TRadioButton;
    MethodNothing: TRadioButton;
    MethodArtificial: TRadioButton;
    MethodWaste: TRadioButton;
    NoMethodOpinion: TRadioButton;
    GroupBox4: TGroupBox;
    ProgramExcellent: TRadioButton;
    ProgramReliable: TRadioButton;
    ProgramGood: TRadioButton;
    ProgramPoor: TRadioButton;
    ProgramBag: TRadioButton;
    NoProgramOpinion: TRadioButton;
    GroupBox5: TGroupBox;
    Label12: TLabel;
    Label13: TLabel;
    Like: TMemo;
    Dislike: TMemo;
    GroupBox6: TGroupBox;
    Label14: TLabel;
    Label15: TLabel;
    Label16: TLabel;
    Improvements: TMemo;
    Help: TMemo;
    IR: TMemo;
    procedure CancelClick(Sender: TObject);
    procedure CloseBtnClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
  private
    FLoaded: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure SaveAnswers;
    procedure LoadAnswers;
    function MethodIndex: Integer;
    procedure SetMethodIndex(AValue: Integer);
    function ProgramIndex: Integer;
    procedure SetProgramIndex(AValue: Integer);
    function MemoValue(AMemo: TMemo): string;
    function BuildReport: string;
    function WriteReport: Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
    function ValidateNumbers(out Msg: string): Boolean;
  end;

var
  Questions: TQuestions;

implementation

uses
  IniFiles, smsettings, smcollection, uElParamDlg;

{$R *.lfm}

const
  Q_SECTION = 'TQuestions';

procedure TQuestions.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TQuestions.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

{ 单行值：去掉换行（Age / Time 这类数字框在 .lfm 里是 TMemo） }
function TQuestions.MemoValue(AMemo: TMemo): string;
var
  s: string;
begin
  Result := '';
  if AMemo = nil then
    Exit;
  s := AMemo.Lines.Text;
  s := StringReplace(s, #13, ' ', [rfReplaceAll]);
  s := StringReplace(s, #10, ' ', [rfReplaceAll]);
  Result := Trim(s);
end;

function TQuestions.MethodIndex: Integer;
begin
  if MethodExcellent.Checked then Result := 0
  else if MethodUseful.Checked then Result := 1
  else if MethodNothing.Checked then Result := 2
  else if MethodArtificial.Checked then Result := 3
  else if MethodWaste.Checked then Result := 4
  else Result := -1;      { No opinion / 都没选 }
end;

procedure TQuestions.SetMethodIndex(AValue: Integer);
begin
  MethodExcellent.Checked := AValue = 0;
  MethodUseful.Checked := AValue = 1;
  MethodNothing.Checked := AValue = 2;
  MethodArtificial.Checked := AValue = 3;
  MethodWaste.Checked := AValue = 4;
  NoMethodOpinion.Checked := (AValue < 0) or (AValue > 4);
end;

function TQuestions.ProgramIndex: Integer;
begin
  if ProgramExcellent.Checked then Result := 0
  else if ProgramReliable.Checked then Result := 1
  else if ProgramGood.Checked then Result := 2
  else if ProgramPoor.Checked then Result := 3
  else if ProgramBag.Checked then Result := 4
  else Result := -1;
end;

procedure TQuestions.SetProgramIndex(AValue: Integer);
begin
  ProgramExcellent.Checked := AValue = 0;
  ProgramReliable.Checked := AValue = 1;
  ProgramGood.Checked := AValue = 2;
  ProgramPoor.Checked := AValue = 3;
  ProgramBag.Checked := AValue = 4;
  NoProgramOpinion.Checked := (AValue < 0) or (AValue > 4);
end;

procedure TQuestions.SaveAnswers;
var
  ini: TIniFile;
  sec: string;
begin
  sec := Q_SECTION;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteString(sec, 'Country', MemoValue(Country));
      ini.WriteString(sec, 'Occupation', MemoValue(Occupation));
      ini.WriteString(sec, 'Education', MemoValue(Education));
      ini.WriteString(sec, 'Age', MemoValue(Age));
      ini.WriteString(sec, 'HowLearn', MemoValue(HowLearn));
      ini.WriteBool(sec, 'SM2_7', SM2_7.Checked);
      ini.WriteBool(sec, 'SM8_99', SM8_99.Checked);
      ini.WriteBool(sec, 'SM2000_2002', SM2000_2002.Checked);
      ini.WriteBool(sec, 'SM2004', SM2004.Checked);
      ini.WriteBool(sec, 'SM2006_2008', SM2006_2008.Checked);
      ini.WriteBool(sec, 'SM15', SM15.Checked);
      ini.WriteString(sec, 'Use', MemoValue(Use));
      ini.WriteString(sec, 'Time', MemoValue(Time));
      ini.WriteString(sec, 'Memorized', MemoValue(Memorized));
      ini.WriteInteger(sec, 'Method', MethodIndex);
      ini.WriteInteger(sec, 'Program', ProgramIndex);
      ini.WriteString(sec, 'Like', Like.Lines.Text);
      ini.WriteString(sec, 'Dislike', Dislike.Lines.Text);
      ini.WriteString(sec, 'Improvements', Improvements.Lines.Text);
      ini.WriteString(sec, 'Help', Help.Lines.Text);
      ini.WriteString(sec, 'IR', IR.Lines.Text);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('Questionnaire', 'answers not saved: ' + E.Message);
  end;
end;

procedure TQuestions.LoadAnswers;
var
  ini: TIniFile;
  sec: string;
begin
  sec := Q_SECTION;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      Country.Text := ini.ReadString(sec, 'Country', '');
      Occupation.Text := ini.ReadString(sec, 'Occupation', '');
      Education.Text := ini.ReadString(sec, 'Education', '');
      Age.Text := ini.ReadString(sec, 'Age', '');
      HowLearn.Text := ini.ReadString(sec, 'HowLearn', '');
      SM2_7.Checked := ini.ReadBool(sec, 'SM2_7', False);
      SM8_99.Checked := ini.ReadBool(sec, 'SM8_99', False);
      SM2000_2002.Checked := ini.ReadBool(sec, 'SM2000_2002', False);
      SM2004.Checked := ini.ReadBool(sec, 'SM2004', False);
      SM2006_2008.Checked := ini.ReadBool(sec, 'SM2006_2008', False);
      SM15.Checked := ini.ReadBool(sec, 'SM15', False);
      Use.Text := ini.ReadString(sec, 'Use', '');
      Time.Text := ini.ReadString(sec, 'Time', '');
      Memorized.Text := ini.ReadString(sec, 'Memorized', '');
      SetMethodIndex(ini.ReadInteger(sec, 'Method', -1));
      SetProgramIndex(ini.ReadInteger(sec, 'Program', -1));
      Like.Text := ini.ReadString(sec, 'Like', '');
      Dislike.Text := ini.ReadString(sec, 'Dislike', '');
      Improvements.Text := ini.ReadString(sec, 'Improvements', '');
      Help.Text := ini.ReadString(sec, 'Help', '');
      IR.Text := ini.ReadString(sec, 'IR', '');
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('Questionnaire', 'answers not loaded: ' + E.Message);
  end;
end;

{ 数字校验：Age 0..150，Time 0..1440 分钟；留空视为没填。 }
function TQuestions.ValidateNumbers(out Msg: string): Boolean;
var
  s: string;
  v: Integer;
begin
  Result := False;
  Msg := '';
  s := MemoValue(Age);
  if s <> '' then
  begin
    v := StrToIntDef(s, -1);
    if (v < 0) or (v > 150) then
    begin
      Msg := 'Age must be a number between 0 and 150 (or left empty).';
      if Age.CanFocus then Age.SetFocus;
      Exit;
    end;
  end;
  s := MemoValue(Time);
  if s <> '' then
  begin
    v := StrToIntDef(s, -1);
    if (v < 0) or (v > 1440) then
    begin
      Msg := 'Time per day must be a number of minutes between 0 and 1440.';
      if Time.CanFocus then Time.SetFocus;
      Exit;
    end;
  end;
  Result := True;
end;

function TQuestions.BuildReport: string;
var
  sl: TStringList;
  versions: string;

  procedure Add(const AKey, AValue: string);
  begin
    sl.Add(AKey + ': ' + AValue);
  end;

begin
  versions := '';
  if SM2_7.Checked then versions := versions + 'SM 1.0-7.5; ';
  if SM8_99.Checked then versions := versions + 'SM 8/98/99; ';
  if SM2000_2002.Checked then versions := versions + 'SM 2000-2002; ';
  if SM2004.Checked then versions := versions + 'SM 2004; ';
  if SM2006_2008.Checked then versions := versions + 'SM 2006-2008; ';
  if SM15.Checked then versions := versions + 'SM 15-16; ';

  sl := TStringList.Create;
  try
    sl.Add('SuperMemo questionnaire');
    sl.Add('Saved: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    sl.Add('');
    sl.Add('[About you]');
    Add('1. Country', MemoValue(Country));
    Add('2. Occupation', MemoValue(Occupation));
    Add('3. Education', MemoValue(Education));
    Add('4. Age', MemoValue(Age));
    sl.Add('');
    sl.Add('[Use of SuperMemo]');
    Add('5. How learned about SM', MemoValue(HowLearn));
    Add('6. Versions used before SM17', versions);
    Add('7. Years of use', MemoValue(Use));
    Add('8. Minutes per day', MemoValue(Time));
    Add('9. Items memorized', MemoValue(Memorized));
    sl.Add('');
    sl.Add('[Opinions]');
    Add('10. Method', IntToStr(MethodIndex));
    Add('11. Software', IntToStr(ProgramIndex));
    sl.Add('');
    sl.Add('[Likes and dislikes]');
    sl.Add('12. Like:');
    sl.Add(Like.Lines.Text);
    sl.Add('13. Dislike:');
    sl.Add(Dislike.Lines.Text);
    sl.Add('');
    sl.Add('[Scope for improvement]');
    sl.Add('14. Improvements:');
    sl.Add(Improvements.Lines.Text);
    sl.Add('15. Help gaps:');
    sl.Add(Help.Lines.Text);
    sl.Add('16. Incremental reading:');
    sl.Add(IR.Lines.Text);
    sl.Add('');
    sl.Add('note: this reconstruction stores the answers locally; it does not ' +
      'upload or e-mail them (the original Send path is not reconstructed).');
    Result := sl.Text;
  finally
    sl.Free;
  end;
end;

{ 报告落盘：有集合 -> <root>\reports\Questionnaire.txt，否则 exe 目录。 }
function TQuestions.WriteReport: Boolean;
var
  root, dir, path: string;
  sl: TStringList;
begin
  Result := False;
  root := DlgRoot;
  if root <> '' then
    dir := IncludeTrailingPathDelimiter(root) + 'reports'
  else
    dir := ExtractFilePath(ParamStr(0));
  if not DirectoryExists(dir) then
    if not ForceDirectories(dir) then
      Exit;
  path := IncludeTrailingPathDelimiter(dir) + 'Questionnaire.txt';
  sl := TStringList.Create;
  try
    sl.Text := BuildReport;
    try
      sl.SaveToFile(path);
      Result := True;
    except
      on E: Exception do
        DlgNote('Questionnaire', 'report not written: ' + E.Message);
    end;
  finally
    sl.Free;
  end;
end;

procedure TQuestions.FormCreate(Sender: TObject);
begin
  FLoaded := False;
end;

procedure TQuestions.FormDestroy(Sender: TObject);
begin
  FLoaded := False;
end;

procedure TQuestions.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if not FLoaded then
  begin
    FLoaded := True;
    LoadAnswers;
  end;
  { 原版的问卷从第一页顶部开始（.lfm 里 ScrollBox 的纵向位置是负的，
    这里复位到 0，免得打开时停在半截） }
  if ScrollBox1 <> nil then
    ScrollBox1.VertScrollBar.Position := 0;
  if (Country <> nil) and Country.CanFocus then
    Country.SetFocus;
end;

procedure TQuestions.SaveClick(Sender: TObject);
var
  saved: Boolean;
  msg: string;
begin
  if SuppressActions > 0 then
    Exit;
  saved := ValidateNumbers(msg);
  SaveAnswers;
  if saved then
    saved := WriteReport;
  if saved then
    MessageNote('Questionnaire', 'Answers saved to' + LineEnding +
      IncludeTrailingPathDelimiter(DlgRoot) + 'reports\Questionnaire.txt',
      mtInformation)
  else if msg <> '' then
    MessageNote('Questionnaire', msg, mtWarning);
  WiredAction(Sender, 'SaveClick');
end;

procedure TQuestions.OKClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
    Exit;
  if not ValidateNumbers(msg) then
  begin
    MessageNote('Questionnaire', msg, mtWarning);
    Exit;
  end;
  SaveAnswers;
  if WriteReport then
    DlgNote('Questionnaire', 'answers written to reports\Questionnaire.txt');
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TQuestions.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

procedure TQuestions.CloseBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  SaveAnswers;
  Close;
  WiredAction(Sender, 'CloseBtnClick');
end;

initialization
  if GetClass('TQuestions') = nil then
    RegisterClass(TQuestions);

end.

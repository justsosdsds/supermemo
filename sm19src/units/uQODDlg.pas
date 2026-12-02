unit uQODDlg;
{$mode objfpc}{$H+}

{ Tools : Question of the Day（Stage D-1 接线）。

  .lfm：Question / Answer 两个 Memo，Remember（加入标准重复）/ Next question /
  Delete（从题库删掉）/ Close / ShowTipsBox（启动时是否显示）。

  题库来源（原版是内置的一组 SuperMemo 技巧，本版改成可编辑的纯文本题库）：
      <集合>\qod.txt      优先
      <exe 目录>\qod.txt  没有集合时
  格式：每行一条 `问题|答案`（行首 # 是注释，没有 | 的行视为只有问题）。

  本版真做的：
    · FormCreate 真读题库文件，给出「第 n/N 条」；
    · Next question：真的换下一条（首尾循环）；
    · Delete：**先确认**，然后真的从 qod.txt 里删掉这一条并重写文件；
    · Remember：把当前 Q/A 写成临时 HTML，走 smbatchimp.ImportDocuments
      真的在集合里建一个 Topic 元素（日志里有新槽位）；
    · ShowTipsBox：真的写 sm19settings.ini [QuestionOfTheDay] ShowOnStart；
    · 没有题库文件时明说、并禁用三个按钮，不编假问题。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TQODDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Question: TMemo;
    Answer: TMemo;
    Remember: TButton;
    NextQuestion: TButton;
    DeleteBtn: TButton;
    CloseBtn: TButton;
    ShowTipsBox: TCheckBox;
    procedure CloseBtnClick(Sender: TObject);
    procedure DeleteBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure NextQuestionClick(Sender: TObject);
    procedure RememberClick(Sender: TObject);
    procedure ShowTipsBoxClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function SetFileName: string;
    procedure LoadSet;
    procedure SaveSet;
    procedure ShowEntry(AIndex: Integer);
    procedure SyncButtons;
    function RememberAsElement(out AMessage: string): Boolean;
  protected
    procedure DoShow; override;
  private
    FEntries: TStringList;   { 成对：偶数 = 问题，奇数 = 答案 }
    FIndex: Integer;
    FFile: string;
    FLoaded: Boolean;
    FLastRememberSlot: Integer;
  public
    { 验证脚手架 }
    function EntryCount: Integer;
    function CurrentEntryIndex: Integer;
    function LastRememberSlot: Integer;
  end;

var
  QODDlg: TQODDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smbatchimp;

{$R *.lfm}

const
  QOD_SECTION = 'QuestionOfTheDay';
  QOD_FILE = 'qod.txt';

procedure TQODDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TQODDlg.SetFileName: string;
var
  root: string;
begin
  { 1. 集合里的题库 2. exe 目录的题库 }
  root := CollectionRootFor(Self);
  if root <> '' then
    Result := IncludeTrailingPathDelimiter(root) + QOD_FILE;
  if (root = '') or (not FileExists(Result)) then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + QOD_FILE;
end;

procedure TQODDlg.LoadSet;
var
  sl: TStringList;
  i, p: Integer;
  line, q, a: string;
begin
  FEntries.Clear;
  FFile := SetFileName;
  FLoaded := False;
  if not FileExists(FFile) then
  begin
    LogLine('qod: no question set at ' + FFile);
    Exit;
  end;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(FFile);
    for i := 0 to sl.Count - 1 do
    begin
      line := Trim(sl[i]);
      if (line = '') or (line[1] = '#') then
        Continue;
      p := Pos('|', line);
      if p > 0 then
      begin
        q := Trim(Copy(line, 1, p - 1));
        a := Trim(Copy(line, p + 1, MaxInt));
      end
      else
      begin
        q := line;
        a := '';
      end;
      if q = '' then
        Continue;
      FEntries.Add(q);
      FEntries.Add(a);
    end;
  finally
    sl.Free;
  end;
  FLoaded := True;
  LogLine(Format('qod: loaded %d questions from %s', [FEntries.Count div 2, FFile]));
end;

procedure TQODDlg.SaveSet;
var
  sl: TStringList;
  i: Integer;
begin
  sl := TStringList.Create;
  try
    sl.Add('# Question of the Day -- one question per line: question|answer');
    i := 0;
    while i + 1 < FEntries.Count do
    begin
      sl.Add(FEntries[i] + '|' + FEntries[i + 1]);
      Inc(i, 2);
    end;
    sl.SaveToFile(FFile);
  finally
    sl.Free;
  end;
  LogLine(Format('qod: wrote %d questions to %s', [FEntries.Count div 2, FFile]));
end;

procedure TQODDlg.SyncButtons;
var
  has, hasColl: Boolean;
begin
  has := FEntries.Count >= 2;
  hasColl := CollectionRootFor(Self) <> '';
  NextQuestion.Enabled := has and (FEntries.Count > 2);
  DeleteBtn.Enabled := has;
  { Remember 要往集合里建元素，没有集合时不能摆出可用的样子 }
  Remember.Enabled := has and hasColl;
  CloseBtn.Enabled := True;
end;

procedure TQODDlg.ShowEntry(AIndex: Integer);
var
  n: Integer;
begin
  n := FEntries.Count div 2;
  if n = 0 then
  begin
    FIndex := -1;
    Question.Text := '';

    Answer.Text := '';
    Caption := 'Question of the Day  -  no question set (' + FFile + ')';
    Answer.Text := 'Create ' + FFile + ' with one line per question:' + LineEnding +
      'question|answer';
    SyncButtons;
    Exit;
  end;
  if AIndex < 0 then
    AIndex := 0;
  if AIndex >= n then
    AIndex := 0;
  FIndex := AIndex;
  Question.Text := FEntries[FIndex * 2];
  Answer.Text := FEntries[FIndex * 2 + 1];
  Caption := Format('Question of the Day  -  %d/%d', [FIndex + 1, n]);
  SyncButtons;
  LogLine(Format('qod: show %d/%d', [FIndex + 1, n]));
end;

procedure TQODDlg.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FEntries := TStringList.Create;
  FIndex := -1;
  FLastRememberSlot := 0;
  LoadSet;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ShowTipsBox.Checked := ini.ReadBool(QOD_SECTION, 'ShowOnStart', True);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('qod: ini read failed: ' + E.Message);
  end;
end;

procedure TQODDlg.DoShow;
begin
  inherited DoShow;
  if FEntries.Count > 0 then
    ShowEntry(0)
  else
    ShowEntry(-1);
end;

procedure TQODDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TQODDlg.NextQuestionClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'NextQuestionClick');
    Exit;
  end;
  n := FEntries.Count div 2;
  if n <= 1 then
  begin
    LogLine('qod: next skipped (single question)');
    WiredAction(Sender, 'NextQuestionClick');
    Exit;
  end;
  ShowEntry((FIndex + 1) mod n);
  WiredAction(Sender, 'NextQuestionClick');
end;

procedure TQODDlg.DeleteBtnClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DeleteBtnClick');
    Exit;
  end;
  n := FEntries.Count div 2;
  if (n = 0) or (FIndex < 0) then
  begin
    LogLine('qod: delete skipped (no entry)');
    WiredAction(Sender, 'DeleteBtnClick');
    Exit;
  end;
  { 删除必须确认 }
  if MessageDlg('Question of the Day',
    'Delete this question from the question set?' + LineEnding + LineEnding +
    Copy(FEntries[FIndex * 2], 1, 200), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('qod: delete cancelled');
    WiredAction(Sender, 'DeleteBtnClick');
    Exit;
  end;
  FEntries.Delete(FIndex * 2 + 1);
  FEntries.Delete(FIndex * 2);
  SaveSet;
  ShowEntry(FIndex);
  WiredAction(Sender, 'DeleteBtnClick');
end;

function TQODDlg.RememberAsElement(out AMessage: string): Boolean;
var
  root, tmpHtml, html: string;
  sl: TStringList;
  opts: TSMImportOptions;
  docs: TSMImportDocs;
  rep: TSMImportReport;
begin
  Result := False;
  AMessage := '';
  FLastRememberSlot := 0;
  root := CollectionRootFor(Self);
  if root = '' then
  begin
    AMessage := 'No collection is open.';
    Exit;
  end;
  if FIndex < 0 then
  begin
    AMessage := 'There is no question to remember.';
    Exit;
  end;
  html := '<html><head><title>' + FEntries[FIndex * 2] + '</title></head><body>' +
    '<h2>' + FEntries[FIndex * 2] + '</h2>' + LineEnding +
    '<p>' + StringReplace(FEntries[FIndex * 2 + 1], LineEnding, '<br>',
      [rfReplaceAll]) + '</p></body></html>';
  tmpHtml := IncludeTrailingPathDelimiter(root) + 'temp' + PathDelim +
    'qod_remember.html';
  if not DirectoryExists(ExtractFileDir(tmpHtml)) then
    ForceDirectories(ExtractFileDir(tmpHtml));
  sl := TStringList.Create;
  try
    sl.Text := html;
    sl.SaveToFile(tmpHtml);
  finally
    sl.Free;
  end;

  opts.NodeTitle := '';
  opts.ParentSlot := 0;
  opts.CreateNode := False;
  opts.MakeConcept := False;
  opts.ConceptName := '';
  opts.MinPriority := '';
  opts.MaxPriority := '';
  SetLength(docs, 1);
  docs[0].Source := tmpHtml;
  docs[0].Mode := 'text';
  docs[0].Title := FEntries[FIndex * 2];
  docs[0].Flag := '';
  docs[0].Selected := True;
  Result := ImportDocuments(root, opts, docs, rep);
  if Result and (rep.Created > 0) and (Length(rep.DocSlots) > 0) then
  begin
    FLastRememberSlot := rep.DocSlots[0];
    AMessage := Format('Added as element %d (%d created, %d failed).',
      [FLastRememberSlot, rep.Created, rep.Failed]);
  end
  else
  begin
    Result := False;
    FLastRememberSlot := 0;
    AMessage := 'Import failed: ' + rep.Message;
  end;
  DeleteFile(tmpHtml);
  LogLine(Format('qod: remember -> slot=%d ok=%s %s',
    [FLastRememberSlot, BoolToStr(Result, 'yes', 'no'), AMessage]));
end;

procedure TQODDlg.RememberClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RememberClick');
    Exit;
  end;
  if not RememberAsElement(msg) then
  begin
    MessageDlg('Question of the Day', 'Could not add the question:' + LineEnding + msg,
      mtError, [mbOK], 0);
    WiredAction(Sender, 'RememberClick');
    Exit;
  end;
  { 真的建了元素：说清楚在哪儿，用户才能找到它 }
  MessageDlg('Question of the Day', msg + LineEnding + LineEnding +
    'The element has been added to the collection (as a Topic).',
    mtInformation, [mbOK], 0);
  WiredAction(Sender, 'RememberClick');
end;

procedure TQODDlg.ShowTipsBoxClick(Sender: TObject);
var
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ShowTipsBoxClick');
    Exit;
  end;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteBool(QOD_SECTION, 'ShowOnStart', ShowTipsBox.Checked);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
    LogLine(Format('qod: ShowOnStart=%s', [BoolToStr(ShowTipsBox.Checked, 'yes', 'no')]));
  except
    on E: Exception do
      LogLine('qod: ini write failed: ' + E.Message);
  end;
  WiredAction(Sender, 'ShowTipsBoxClick');
end;

procedure TQODDlg.CloseBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseBtnClick');
    Exit;
  end;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'CloseBtnClick');
end;

function TQODDlg.EntryCount: Integer;
begin
  Result := FEntries.Count div 2;
end;

function TQODDlg.CurrentEntryIndex: Integer;
begin
  Result := FIndex;
end;

function TQODDlg.LastRememberSlot: Integer;
begin
  Result := FLastRememberSlot;
end;

initialization
  if GetClass('TQODDlg') = nil then
    RegisterClass(TQODDlg);

end.

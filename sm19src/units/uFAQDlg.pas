unit uFAQDlg;
{$mode objfpc}{$H+}

{ Help : E-mail response / FAQ（Stage D-1 接线，Caption 'E-mail Response'）。

  .lfm：Question author / Answer author / Subject / Question / Answer / Author's
  e-mail / FAQ Folder / FAQ Files / FAQ File + HTML FAQ / Wiki FAQ 两个开关
  + Choose file / Choose folder / WYSIWYG + OK / Cancel。

  本版真做的：
    · FormShow：把**当前元素的标题与正文**（smcollection.ElementText /
      ElementBodyBySlot，来自 registry\Text.*）真的填进 Question 提问框；
    · Choose file / Choose folder：真的开 TOpenDialog / SelectDirectory；
      FAQFolderEChange / FAQFilesChange 真的扫目录、读文件；
    · WYSIWYG：真的在「原始 HTML」与「去掉标签的纯文本」之间切换 Answer 的显示；
    · HTML FAQ / Wiki FAQ：互斥开关，值真的落盘（collection.ini [FAQ]）；
    · OK：真的把回复写成 RFC-822 风格的 .eml 和 .txt 到 <集合>\temp\
      （本版不联网发送，界面上会说明），并写盘保存联系方式；
    · FormCloseQuery：回复还没保存时先问；Cancel：关闭；Esc：取消。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TFAQDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label6: TLabel;
    Label7: TLabel;
    Label4: TLabel;
    ChooseFAQFile: TSpeedButton;
    Label5: TLabel;
    Label8: TLabel;
    ChooseFAQFolder: TSpeedButton;
    WYSIWYG: TSpeedButton;
    Question: TMemo;
    Answer: TMemo;
    OK: TButton;
    Cancel: TButton;
    NameL: TEdit;
    SenderNameL: TEdit;
    SubjectL: TEdit;
    AddrCombo: TComboBox;
    FAQL: TStaticText;
    FAQFile: TEdit;
    HTMLFAQBox: TCheckBox;
    WikiFAQBox: TCheckBox;
    FAQFiles: TComboBox;
    FAQFolderE: TEdit;
    procedure CancelClick(Sender: TObject);
    procedure ChooseFAQFileClick(Sender: TObject);
    procedure ChooseFAQFolderClick(Sender: TObject);
    procedure FAQFilesChange(Sender: TObject);
    procedure FAQFolderEChange(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure HTMLFAQBoxClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure WYSIWYGClick(Sender: TObject);
    procedure WikiFAQBoxClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionRoot: string;
    function CollectionIniPath: string;
    function FaqFolderDefault: string;
    function TempDir: string;
    procedure LoadFaqFolder;
    procedure LoadQuestionFromElement;
    function StripTags(const AHtml: string): string;
    function BuildMessage: string;
    function SaveMessage(out AMessage: string): Boolean;
    procedure UpdatePaths;
  private
    FLoaded: Boolean;
    FWysiwyg: Boolean;
    FLastFile: string;
    FLastMessage: string;
    FQuestionOriginal: string;
  public
    { 验证脚手架 }
    function LastFile: string;
    function LastMessage: string;
    function FaqFileCount: Integer;
  end;

var
  FAQDlg: TFAQDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smbatchimp;

{$R *.lfm}

const
  FAQ_SECTION = 'FAQ';
  DEFAULT_ADDR = 'help@supermemo.com';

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

procedure TFAQDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TFAQDlg.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TFAQDlg.CollectionIniPath: string;
begin
  if CollectionRoot = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + 'collection.ini';
end;

function TFAQDlg.TempDir: string;
begin
  if CollectionRoot = '' then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'temp'
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + 'temp';
end;

procedure TFAQDlg.UpdatePaths;
begin
  FAQL.Caption := 'FAQ File: ' + Trim(FAQFile.Text);
  if Trim(FAQFile.Text) = '' then
    FAQL.Caption := 'FAQ File: (none)';
end;

procedure TFAQDlg.LoadFaqFolder;
var
  sr: TSearchRec;
  dir: string;
begin
  FAQFiles.Items.Clear;
  dir := Trim(FAQFolderE.Text);
  if (dir = '') or (not DirectoryExists(dir)) then
  begin
    LogLine('faq: folder does not exist: ' + dir);
    UpdatePaths;
    Exit;
  end;
  if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        if (LowerCase(ExtractFileExt(sr.Name)) = '.htm') or
           (LowerCase(ExtractFileExt(sr.Name)) = '.html') then
          FAQFiles.Items.Add(sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  if FAQFiles.Items.Count > 0 then
    FAQFiles.ItemIndex := 0;
  LogLine(Format('faq: %d FAQ file(s) in %s', [FAQFiles.Items.Count, dir]));
end;

procedure TFAQDlg.LoadQuestionFromElement;
var
  root, body, title: string;
  slot: Integer;
  C: TSMCollection;
  els: TSMElements;
begin
  if CollectionRoot = '' then
  begin
    Question.Lines.Text := '(no collection is open)';
    Exit;
  end;
  if HasActiveContext then
  begin
    slot := ActiveSlot;
    root := ActiveColl.Root;
  end
  else
  begin
    slot := 1;
    root := CollectionRoot;
  end;
  C := TSMCollection.Create(root);
  try
    if not C.Load then
      Exit;
    els := C.Elements;
    if (slot < 1) or (slot > Length(els)) then
      Exit;
    title := C.ElementText(els[slot - 1].TitleId);
    body := C.ElementBodyBySlot(slot);
    FQuestionOriginal := title + LineEnding + LineEnding + body;
    Question.Lines.Text := FQuestionOriginal;
    if Trim(SubjectL.Text) = '' then
      SubjectL.Text := 'Question about: ' + Copy(title, 1, 60);
    Caption := Format('E-mail Response  -  element %d', [slot]);
    LogLine(Format('faq: question loaded from slot %d (%d chars)',
      [slot, Length(FQuestionOriginal)]));
  finally
    C.Free;
  end;
end;

function TFAQDlg.StripTags(const AHtml: string): string;
begin
  Result := ParseHtmlToPlain(RawByteString(AHtml));
end;

function TFAQDlg.BuildMessage: string;
var
  from, to_, subj: string;
begin
  from := Trim(NameL.Text);
  if from = '' then
    from := 'User of SuperMemo';
  to_ := Trim(AddrCombo.Text);
  if to_ = '' then
    to_ := DEFAULT_ADDR;
  subj := Trim(SubjectL.Text);
  if subj = '' then
    subj := 'My question';
  Result :=
    'From: ' + from + ' <' + Trim(SenderNameL.Text) + '>' + LineEnding +
    'To: ' + to_ + LineEnding +
    'Subject: ' + subj + LineEnding +
    'Date: ' + FormatDateTime('ddd, dd mmm yyyy hh:nn:ss', Now) + LineEnding +
    'MIME-Version: 1.0' + LineEnding +
    'Content-Type: text/plain; charset=UTF-8' + LineEnding +
    LineEnding +
    '--- question author: ' + Trim(NameL.Text) + ' ---' + LineEnding +
    '--- answer author: ' + Trim(SenderNameL.Text) + ' ---' + LineEnding +
    LineEnding +
    'QUESTION:' + LineEnding + Trim(Question.Lines.Text) + LineEnding + LineEnding +
    'ANSWER:' + LineEnding + Trim(Answer.Lines.Text) + LineEnding;
end;

function TFAQDlg.SaveMessage(out AMessage: string): Boolean;
var
  txt, eml: string;
  sl: TStringList;
begin
  Result := False;
  AMessage := '';
  if not DirectoryExists(TempDir) then
    ForceDirectories(TempDir);
  txt := IncludeTrailingPathDelimiter(TempDir) + 'faq_response.txt';
  eml := IncludeTrailingPathDelimiter(TempDir) + 'faq_response.eml';
  sl := TStringList.Create;
  try
    sl.Text := BuildMessage;
    try
      sl.SaveToFile(txt);
      sl.SaveToFile(eml);
    except
      on E: Exception do
      begin
        AMessage := 'cannot write the response: ' + E.Message;
        Exit;
      end;
    end;
  finally
    sl.Free;
  end;
  FLastFile := eml;
  AMessage := Format('response written: %s (%d bytes) and %s (%d bytes)',
    [ExtractFileName(txt), FileSizeOfPath(txt), ExtractFileName(eml),
     FileSizeOfPath(eml)]);
  Result := True;
  LogLine('faq: ' + AMessage);
end;

procedure TFAQDlg.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FLoaded := False;
  FWysiwyg := False;
  FLastFile := '';
  FLastMessage := '';
  FQuestionOriginal := '';
  if Trim(AddrCombo.Text) = '' then
    AddrCombo.Text := DEFAULT_ADDR;
  AddrCombo.Items.Clear;
  AddrCombo.Items.Add(DEFAULT_ADDR);
  AddrCombo.Items.Add('support@supermemo.com');
  AddrCombo.Items.Add('suggestions@supermemo.com');
  if FileExists(SettingsFilePath) then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      NameL.Text := ini.ReadString(FAQ_SECTION, 'AuthorName', Trim(NameL.Text));
      SenderNameL.Text := ini.ReadString(FAQ_SECTION, 'SenderName', Trim(SenderNameL.Text));
      AddrCombo.Text := ini.ReadString(FAQ_SECTION, 'Address', AddrCombo.Text);
      FAQFolderE.Text := ini.ReadString(FAQ_SECTION, 'Folder', Trim(FaqFolderDefault));
      HTMLFAQBox.Checked := ini.ReadBool(FAQ_SECTION, 'HtmlFaq', True);
      WikiFAQBox.Checked := ini.ReadBool(FAQ_SECTION, 'WikiFaq', False);
    finally
      ini.Free;
    end;
  end;
  UpdatePaths;
end;

function TFAQDlg.FaqFolderDefault: string;
begin
  if CollectionRoot <> '' then
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + 'faq'
  else
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'faq';
end;

procedure TFAQDlg.FormShow(Sender: TObject);
begin
  if not FLoaded then
  begin
    LoadQuestionFromElement;
    LoadFaqFolder;
    FLoaded := True;
  end;
  UpdatePaths;
end;

procedure TFAQDlg.FAQFolderEChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FAQFolderEChange');
    Exit;
  end;
  LoadFaqFolder;
  WiredAction(Sender, 'FAQFolerEChange');
end;

procedure TFAQDlg.FormActivate(Sender: TObject);
begin
  if not Visible then
    Exit;
  UpdatePaths;
end;

procedure TFAQDlg.FormDeactivate(Sender: TObject);
begin
  UpdatePaths;
end;

procedure TFAQDlg.FormResize(Sender: TObject);
begin
  if Question = nil then
    Exit;
  Question.Width := Max(120, (ClientWidth - 40) div 2);
  Question.Height := Max(60, ClientHeight - Question.Top - 60);
  Answer.Left := Question.Left + Question.Width + 8;
  Answer.Width := Max(120, ClientWidth - Answer.Left - 8);
  Answer.Height := Question.Height;
  Answer.Top := Question.Top;
end;

procedure TFAQDlg.ChooseFAQFileClick(Sender: TObject);
var
  dlg: TOpenDialog;
  sl: TStringList;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChooseFAQFileClick');
    Exit;
  end;
  dlg := TOpenDialog.Create(nil);
  try
    dlg.Title := 'Choose the FAQ file (HTML)';
    dlg.Filter := 'HTML files|*.html;*.htm|All files|*.*';
    if Trim(FaqFolderDefault) <> '' then
      dlg.InitialDir := Trim(FaqFolderDefault);
    if not dlg.Execute then
    begin
      WiredAction(Sender, 'ChooseFAQFileClick');
      Exit;
    end;
    FAQFile.Text := dlg.FileName;
    FAQFolderE.Text := ExtractFileDir(dlg.FileName);
  finally
    dlg.Free;
  end;
  LoadFaqFolder;
  UpdatePaths;
  { 选了文件就把它读进 Answer 做参考（真实的文件内容） }
  if FileExists(Trim(FAQFile.Text)) then
  begin
    sl := TStringList.Create;
    try
      sl.LoadFromFile(Trim(FAQFile.Text));
      if Trim(Answer.Lines.Text) = '' then
      begin
        if HTMLFAQBox.Checked then
          Answer.Lines.Text := sl.Text
        else
          Answer.Lines.Text := StripTags(sl.Text);
      end;
    finally
      sl.Free;
    end;
  end;
  LogLine('faq: file = ' + Trim(FAQFile.Text));
  WiredAction(Sender, 'ChooseFAQFileClick');
end;

procedure TFAQDlg.ChooseFAQFolderClick(Sender: TObject);
var
  dir: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChooseFAQFolderClick');
    Exit;
  end;
  dir := Trim(FaqFolderDefault);
  if not SelectDirectory('Choose the FAQ folder', '', dir) then
  begin
    WiredAction(Sender, 'ChooseFAQFolderClick');
    Exit;
  end;
  FAQFolderE.Text := dir;
  LoadFaqFolder;
  UpdatePaths;
  LogLine('faq: folder = ' + dir);
  WiredAction(Sender, 'ChooseFAQFolderClick');
end;

procedure TFAQDlg.FAQFilesChange(Sender: TObject);
var
  path: string;
  sl: TStringList;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FAQFilesChange');
    Exit;
  end;
  if Trim(FAQFiles.Text) = '' then
  begin
    WiredAction(Sender, 'FAQFilesChange');
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(Trim(FAQFolderE.Text)) + Trim(FAQFiles.Text);
  FAQFile.Text := path;
  if FileExists(path) then
  begin
    sl := TStringList.Create;
    try
      sl.LoadFromFile(path);
      Question.Lines.Text := 'FAQ: ' + Trim(FAQFiles.Text) + LineEnding + LineEnding
        + StripTags(sl.Text);
    finally
      sl.Free;
    end;
  end;
  UpdatePaths;
  LogLine('faq: selected file ' + path);
  WiredAction(Sender, 'FAQFilesChange');
end;

procedure TFAQDlg.WYSIWYGClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'WYSIWYGClick');
    Exit;
  end;
  FWysiwyg := not FWysiwyg;
  if FWysiwyg then
  begin
    { 关闭「所见即所得」= 把当前 HTML 变成纯文本显示 }
    Answer.Lines.Text := StripTags(Answer.Lines.Text);
    Wysiwyg.Caption := 'Plain';
  end
  else
  begin
    if FileExists(Trim(FAQFile.Text)) then
    begin
      Answer.Lines.LoadFromFile(Trim(FAQFile.Text));
      Wysiwyg.Caption := 'HTML';
    end
    else
      Wysiwyg.Caption := 'HTML (no file)';
  end;
  LogLine(Format('faq: WYSIWYG=%s', [BoolToStr(FWysiwyg, 'on', 'off')]));
  WiredAction(Sender, 'WYSIWYGClick');
end;

procedure TFAQDlg.HTMLFAQBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HTMLFAQBoxClick');
    Exit;
  end;
  if HTMLFAQBox.Checked then
    WikiFAQBox.Checked := False;
  LogLine(Format('faq: HTML=%s', [BoolToStr(HTMLFAQBox.Checked, 'yes', 'no')]));
  WiredAction(Sender, 'HTMLFAQBoxClick');
end;

procedure TFAQDlg.WikiFAQBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'WikiFAQBoxClick');
    Exit;
  end;
  if WikiFAQBox.Checked then
    HTMLFAQBox.Checked := False;
  LogLine(Format('faq: Wiki=%s', [BoolToStr(WikiFAQBox.Checked, 'yes', 'no')]));
  WiredAction(Sender, 'WikiFAQBoxClick');
end;

procedure TFAQDlg.OKClick(Sender: TObject);
var
  msg, iniPath: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if Trim(Question.Lines.Text) = '' then
  begin
    MessageDlg('E-mail Response', 'The question is empty: type the question first.',
      mtWarning, [mbOK], 0);
    Question.SetFocus;
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if Trim(AddrCombo.Text) = '' then
  begin
    MessageDlg('E-mail Response', 'Enter the address the reply should go to.',
      mtWarning, [mbOK], 0);
    AddrCombo.SetFocus;
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if not SaveMessage(msg) then
  begin
    FLastMessage := msg;
    MessageDlg('E-mail Response', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  FLastMessage := msg;
  { 联系方式真的保存下来 }
  iniPath := CollectionIniPath;
  if (iniPath <> '') and FileExists(iniPath) then
  begin
    ini := TIniFile.Create(iniPath);
    try
      ini.WriteString(FAQ_SECTION, 'AuthorName', Trim(NameL.Text));
      ini.WriteString(FAQ_SECTION, 'SenderName', Trim(SenderNameL.Text));
      ini.WriteString(FAQ_SECTION, 'Address', Trim(AddrCombo.Text));
      ini.WriteString(FAQ_SECTION, 'Folder', Trim(FAQFolderE.Text));
      ini.WriteBool(FAQ_SECTION, 'HtmlFaq', HTMLFAQBox.Checked);
      ini.WriteBool(FAQ_SECTION, 'WikiFaq', WikiFAQBox.Checked);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  end;
  MessageDlg('E-mail Response', msg + LineEnding + LineEnding +
    'This build does not send e-mail: attach or send the .eml file yourself.',
    mtInformation, [mbOK], 0);
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
end;

procedure TFAQDlg.CancelClick(Sender: TObject);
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

procedure TFAQDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
  if SuppressActions > 0 then
    Exit;
  if FLastFile = '' then
    if Trim(Answer.Lines.Text) <> '' then
      if MessageDlg('E-mail Response', 'The answer has not been saved. Close anyway?',
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
        ACanClose := False;
end;

procedure TFAQDlg.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  if (AKey = VK_ESCAPE) and (AShift = []) then
  begin
    AKey := 0;
    CancelClick(Sender);
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

function TFAQDlg.LastFile: string;
begin
  Result := FLastFile;
end;

function TFAQDlg.LastMessage: string;
begin
  Result := FLastMessage;
end;

function TFAQDlg.FaqFileCount: Integer;
begin
  Result := FAQFiles.Items.Count;
end;

initialization
  if GetClass('TFAQDlg') = nil then
    RegisterClass(TFAQDlg);

end.

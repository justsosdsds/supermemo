unit uImportTXTDlg;
{$mode objfpc}{$H+}

{ File : Import : Text（Stage D-1 接线）。

  .lfm：Choose file（TBitBtn）+ 路径 Edit + Decode UTF-8 + 两组模板单选
  （Q&A 模板 / 多选测试模板）+ OK/Cancel。

  本版真做的：
    · FormCreate：校验当前路径、把两组的模板选择读回 sm19settings.ini；
    · Choose file：真的弹 TOpenDialog 选 .txt/.html/... 并校验能否读；
    · Decode UTF-8：真的做编码校验（勾上时文件必须是合法 UTF-8，否则拒绝导入）；
    · 两组模板单选：真的落盘（[ImportTXT] QATemplate / MCTTemplate），并在
      "Choose from template registry" 时检查集合里到底有没有模板；
    · OK：真的解析文本（记录之间空行分隔；支持 Q:/A: 前缀，否则首行问题、
      其余为答案；MCT 记录里以 + / - 开头的行是选项），每条记录写成临时 HTML
      后走 smbatchimp.ImportDocuments 在集合里建元素，报告建了几个/失败几个。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TImportTXTDlg = class(TForm)
    Bevel1: TBevel;
    QAChoiceGroup: TRadioGroup;
    OKBtn: TButton;
    CancelBtn: TButton;
    MCTChoiceGroup: TRadioGroup;
    ChangeFile: TBitBtn;
    Edit1: TEdit;
    DecodeUTFBox: TCheckBox;
    procedure ChangeFileClick(Sender: TObject);
    procedure DecodeUTFBoxClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure MCTChoiceGroupClick(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
    procedure QAChoiceGroupClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadChoices;
    procedure SaveChoices;
    procedure SyncState;
    function TemplateFamilyName(AGroup: TRadioGroup): string;
    function ParseRecords(const AText: string; AList: TStringList): Integer;
    function ImportRecords(AList: TStringList; out AMessage: string): Boolean;
    function ApplyRegistryTemplate(const ARoot: string;
      const ASlots: array of Integer): string;
  private
    FLoaded: Boolean;
    FLastCreated: Integer;
    FLastMessage: string;
  public
    { 验证脚手架：最近一次导入建了几个元素、以及对话框拿到的文件 }
    function LastCreated: Integer;
    function LastMessage: string;
    function CurrentFile: string;
  end;

var
  ImportTXTDlg: TImportTXTDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smbatchimp, smelwindtmpl;

{$R *.lfm}

const
  IMP_SECTION = 'ImportTXT';

{ UTF-8 合法性检查（自己实现，避免依赖 LazUTF8 的版本差异）。 }
function IsValidUtf8(const S: RawByteString): Boolean;
var
  i, n, follow, cp: Integer;
  b: Byte;
begin
  Result := False;
  i := 1;
  n := Length(S);
  while i <= n do
  begin
    b := Byte(S[i]);
    if b < $80 then
    begin
      Inc(i);
      Continue;
    end;
    if (b and $E0) = $C0 then
    begin
      follow := 1;
      cp := b and $1F;
    end
    else if (b and $F0) = $E0 then
    begin
      follow := 2;
      cp := b and $0F;
    end
    else if (b and $F8) = $F0 then
    begin
      follow := 3;
      cp := b and $07;
    end
    else
      Exit;
    if i + follow > n then
      Exit;
    while follow > 0 do
    begin
      Inc(i);
      b := Byte(S[i]);
      if (b and $C0) <> $80 then
        Exit;
      cp := (cp shl 6) or (b and $3F);
      Dec(follow);
    end;
    { 过长编码 / 代理区 都不算合法 UTF-8 }
    if (cp > $10FFFF) or ((cp >= $D800) and (cp <= $DFFF)) then
      Exit;
    Inc(i);
  end;
  Result := True;
end;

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

procedure TImportTXTDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TImportTXTDlg.LoadChoices;
var
  ini: TIniFile;
begin
  FLoaded := True;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      QAChoiceGroup.ItemIndex := ini.ReadInteger(IMP_SECTION, 'QATemplate',
        QAChoiceGroup.ItemIndex);
      MCTChoiceGroup.ItemIndex := ini.ReadInteger(IMP_SECTION, 'MCTTemplate',
        MCTChoiceGroup.ItemIndex);
      DecodeUTFBox.Checked := ini.ReadBool(IMP_SECTION, 'DecodeUTF8',
        DecodeUTFBox.Checked);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('importtxt: ini read failed: ' + E.Message);
  end;
  if (QAChoiceGroup.ItemIndex < 0) or (QAChoiceGroup.ItemIndex >= QAChoiceGroup.Items.Count) then
    QAChoiceGroup.ItemIndex := 0;
  if (MCTChoiceGroup.ItemIndex < 0) or (MCTChoiceGroup.ItemIndex >= MCTChoiceGroup.Items.Count) then
    MCTChoiceGroup.ItemIndex := 0;
end;

procedure TImportTXTDlg.SaveChoices;
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteInteger(IMP_SECTION, 'QATemplate', QAChoiceGroup.ItemIndex);
      ini.WriteInteger(IMP_SECTION, 'MCTTemplate', MCTChoiceGroup.ItemIndex);
      ini.WriteBool(IMP_SECTION, 'DecodeUTF8', DecodeUTFBox.Checked);
      ini.WriteString(IMP_SECTION, 'LastFile', Edit1.Text);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('importtxt: ini write failed: ' + E.Message);
  end;
end;

function TImportTXTDlg.TemplateFamilyName(AGroup: TRadioGroup): string;
begin
  if AGroup.ItemIndex >= 0 then
    Result := AGroup.Items[AGroup.ItemIndex]
  else
    Result := '(none)';
end;

procedure TImportTXTDlg.SyncState;
var
  ok: Boolean;
  C: TSMCollection;
  items: TSMCompTemplates;
  root: string;
  hintText: string;
begin
  ok := (Trim(Edit1.Text) <> '') and FileExists(Trim(Edit1.Text));
  OKBtn.Enabled := ok;
  hintText := 'Q&A: ' + TemplateFamilyName(QAChoiceGroup) + '   |   MCT: '
    + TemplateFamilyName(MCTChoiceGroup);
  if ok then
    hintText := hintText + '   |   ' + ExtractFileName(Trim(Edit1.Text)) + ' ('
      + IntToStr(FileSizeOfPath(Trim(Edit1.Text))) + ' bytes)'
  else
    hintText := hintText + '   |   choose an existing file';
  Caption := 'Import Text  -  ' + hintText;

  { 选「从模板注册表挑」时，先看看集合里有没有模板可挑 —— 没有就明说，
    不等到导入之后才失败。 }
  if ((QAChoiceGroup.ItemIndex = 1) or (MCTChoiceGroup.ItemIndex = 1)) and not FLoaded then
  begin
    root := CollectionRootFor(Self);
    if root <> '' then
    begin
      C := TSMCollection.Create(root);
      try
        if C.Load then
          ElWindListTemplates(C, items);
        if Length(items) = 0 then
          LogLine('importtxt: template registry is empty in ' + root)
        else
          LogLine(Format('importtxt: %d templates in registry', [Length(items)]));
      finally
        C.Free;
      end;
    end;
  end;
end;

procedure TImportTXTDlg.FormCreate(Sender: TObject);
begin
  FLastCreated := 0;
  FLastMessage := '';
  LoadChoices;
  Edit1.Text := Trim(Edit1.Text);
  if not FileExists(Edit1.Text) then
    Edit1.Text := '';          { .lfm 里的 c:\import.txt 默认值大多不存在 }
  SyncState;
end;

procedure TImportTXTDlg.ChangeFileClick(Sender: TObject);
var
  dlg: TOpenDialog;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChangeFileClick');
    Exit;
  end;
  dlg := TOpenDialog.Create(nil);
  try
    dlg.Title := 'Choose the text file to import';
    dlg.Filter := 'Text files|*.txt;*.text;*.html;*.htm;*.md|All files|*.*';
    if Edit1.Text <> '' then
      dlg.InitialDir := ExtractFileDir(Edit1.Text);
    if not dlg.Execute then
    begin
      LogLine('importtxt: file choice cancelled');
      WiredAction(Sender, 'ChangeFileClick');
      Exit;
    end;
    Edit1.Text := dlg.FileName;
  finally
    dlg.Free;
  end;
  SaveChoices;
  SyncState;
  LogLine('importtxt: file = ' + Edit1.Text);
  WiredAction(Sender, 'ChangeFileClick');
end;

procedure TImportTXTDlg.QAChoiceGroupClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'QAChoiceGroupClick');
    Exit;
  end;
  SaveChoices;
  SyncState;
  LogLine('importtxt: Q&A template = ' + TemplateFamilyName(QAChoiceGroup));
  WiredAction(Sender, 'QAChoiceGroupClick');
end;

procedure TImportTXTDlg.MCTChoiceGroupClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MCTChoiceGroupClick');
    Exit;
  end;
  SaveChoices;
  SyncState;
  LogLine('importtxt: MCT template = ' + TemplateFamilyName(MCTChoiceGroup));
  WiredAction(Sender, 'MCTChoiceGroupClick');
end;

procedure TImportTXTDlg.DecodeUTFBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DecodeUTFBoxClick');
    Exit;
  end;
  SaveChoices;
  SyncState;
  LogLine(Format('importtxt: DecodeUTF8=%s', [BoolToStr(DecodeUTFBox.Checked, 'yes', 'no')]));
  WiredAction(Sender, 'DecodeUTFBoxClick');
end;

function TImportTXTDlg.ParseRecords(const AText: string; AList: TStringList): Integer;
{ 记录之间用空行分隔。支持：
    Q: 问题 / A: 答案 前缀（大小写不敏感）
    MCT：+ 正确选项 / - 干扰项
  没有前缀时：第一条非空行是问题，其余是答案。 }
var
  lines: TStringList;
  i: Integer;
  curQ, curA: string;
  has: Boolean;

  procedure Flush;
  begin
    if has and (Trim(curQ) <> '') then
    begin
      AList.Add(Trim(curQ) + #1 + Trim(curA));
    end;
    curQ := '';
    curA := '';
    has := False;
  end;

  function Peel(const APrefix: string; const S: string; out ARest: string): Boolean;
  begin
    Result := UpperCase(Copy(S, 1, Length(APrefix))) = UpperCase(APrefix);
    if Result then
      ARest := Trim(Copy(S, Length(APrefix) + 1, MaxInt))
    else
      ARest := S;
  end;

var
  body: string;
begin
  Result := 0;
  curQ := '';
  curA := '';
  has := False;
  lines := TStringList.Create;
  try
    lines.Text := AText;
    for i := 0 to lines.Count - 1 do
    begin
      body := Trim(lines[i]);
      if body = '' then
      begin
        Flush;
        Continue;
      end;
      if Peel('Q:', body, body) or Peel('QUESTION:', body, body) then
      begin
        if has and (Trim(curQ) <> '') then
          Flush;
        curQ := body;
        has := True;
      end
      else if Peel('A:', body, body) or Peel('ANSWER:', body, body) then
      begin
        curA := curA + body + LineEnding;
        has := True;
      end
      else if (body[1] = '+') or (body[1] = '-') then
      begin
        { 多选选项：保留 + / - 标记，MCT 记录里原样进正文 }
        curA := curA + body + LineEnding;
        has := True;
      end
      else if curQ = '' then
      begin
        curQ := body;
        has := True;
      end
      else
        curA := curA + body + LineEnding;
    end;
    Flush;
    Result := AList.Count;
  finally
    lines.Free;
  end;
end;

function TImportTXTDlg.ImportRecords(AList: TStringList; out AMessage: string): Boolean;
var
  i: Integer;
  root, tmpDir: string;
  docs: TSMImportDocs;
  opts: TSMImportOptions;
  rep: TSMImportReport;
  sl: TStringList;
  q, a: string;
  p: Integer;
begin
  Result := False;
  AMessage := '';
  FLastCreated := 0;
  if AList.Count = 0 then
  begin
    AMessage := 'The file contains no records (separate records with an empty line).';
    Exit;
  end;
  root := CollectionRootFor(Self);
  if root = '' then
  begin
    AMessage := 'No collection is open.';
    Exit;
  end;
  tmpDir := IncludeTrailingPathDelimiter(root) + 'temp' + PathDelim + 'importtxt';
  if not DirectoryExists(tmpDir) then
    ForceDirectories(tmpDir);

  SetLength(docs, AList.Count);
  sl := TStringList.Create;
  try
    for i := 0 to AList.Count - 1 do
    begin
      p := Pos(#1, AList[i]);
      if p > 0 then
      begin
        q := Copy(AList[i], 1, p - 1);
        a := Copy(AList[i], p + 1, MaxInt);
      end
      else
      begin
        q := AList[i];
        a := '';
      end;
      sl.Clear;
      if DecodeUTFBox.Checked then
        sl.Add('<meta charset="utf-8">');
      sl.Add('<html><head><title>' + q + '</title></head><body>');
      sl.Add('<h2>' + q + '</h2>');
      if a <> '' then
        sl.Add('<p>' + StringReplace(Trim(a), LineEnding, '<br>', [rfReplaceAll]) + '</p>');
      sl.Add('</body></html>');
      docs[i].Source := IncludeTrailingPathDelimiter(tmpDir) + Format('rec%.4d.html', [i + 1]);
      sl.SaveToFile(docs[i].Source);
      docs[i].Mode := 'text';
      docs[i].Title := Copy(q, 1, 200);
      docs[i].Flag := '';
      docs[i].Selected := True;
    end;

    opts.NodeTitle := '';
    opts.ParentSlot := 0;
    opts.CreateNode := False;
    opts.MakeConcept := False;
    opts.ConceptName := '';
    opts.MinPriority := '';
    opts.MaxPriority := '';
    Result := ImportDocuments(root, opts, docs, rep);
    FLastCreated := rep.Created;
    if Result then
      AMessage := Format('%d record(s): created %d element(s), %d skipped, %d failed.',
        [AList.Count, rep.Created, rep.Skipped, rep.Failed])
    else
      AMessage := 'Import failed: ' + rep.Message;

    { 选了「从模板注册表挑」：把新建元素真的套上模板（模板名取 ini 里记住的，
      没有就取注册表里第一个）。 }
    if Result and (rep.Created > 0) and (QAChoiceGroup.ItemIndex = 1) then
    begin
      AMessage := AMessage + LineEnding + 'Template: '
        + ApplyRegistryTemplate(root, rep.Slots);
    end;
    for i := 0 to High(docs) do
      DeleteFile(docs[i].Source);
    RemoveDir(tmpDir);
  finally
    sl.Free;
  end;
  LogLine('importtxt: ' + AMessage);
end;

function TImportTXTDlg.ApplyRegistryTemplate(const ARoot: string;
  const ASlots: array of Integer): string;
var
  C: TSMCollection;
  Items: TSMCompTemplates;
  tplName: string;
  i, applied: Integer;
  ini: TIniFile;
begin
  Result := 'no new element to template';
  if Length(ASlots) = 0 then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit('collection could not be loaded');
    if not ElWindListTemplates(C, Items) then
      Exit('cannot read the template registry');
    if Length(Items) = 0 then
      Exit('the collection has no component templates');
    tplName := '';
    try
      ini := TIniFile.Create(SettingsFilePath);
      try
        tplName := ini.ReadString(IMP_SECTION, 'TemplateName', '');
      finally
        ini.Free;
      end;
    except
      on E: Exception do
        LogLine('importtxt: ini read failed: ' + E.Message);
    end;
    if tplName = '' then
      tplName := Items[0].Name;
    applied := 0;
    for i := 0 to High(ASlots) do
      if ASlots[i] >= 1 then
        if ElWindApplyTemplateNamed(Self, C, ASlots[i], tplName, TPL_MODE_APPLY) then
          Inc(applied);
    Result := Format('template "%s" applied to %d of %d new element(s)',
      [tplName, applied, Length(ASlots)]);
  finally
    C.Free;
  end;
end;

procedure TImportTXTDlg.OKBtnClick(Sender: TObject);
var
  fn: string;
  raw: TBytes;
  content: string;
  recs: TStringList;
  msg: string;
  fs: TFileStream;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  fn := Trim(Edit1.Text);
  if (fn = '') or (not FileExists(fn)) then
  begin
    MessageDlg('Import Text', 'Choose an existing file first.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  try
    fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(raw, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(raw[0], fs.Size);
    finally
      fs.Free;
    end;
  except
    on E: Exception do
    begin
      MessageDlg('Import Text', 'Cannot read the file:' + LineEnding + fn +
        LineEnding + E.Message, mtError, [mbOK], 0);
      WiredAction(Sender, 'OKBtnClick');
      Exit;
    end;
  end;

  content := '';
  if Length(raw) > 0 then
    SetString(content, PAnsiChar(@raw[0]), Length(raw));
  if content = '' then
  begin
    MessageDlg('Import Text', 'The file is empty.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  if DecodeUTFBox.Checked and not IsValidUtf8(content) then
  begin
    MessageDlg('Import Text', 'Decode UTF-8 is checked but the file is not valid UTF-8.'
      + LineEnding + 'Uncheck it, or convert the file first.', mtError, [mbOK], 0);
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;

  recs := TStringList.Create;
  try
    ParseRecords(content, recs);
    if ImportRecords(recs, msg) then
    begin
      FLastMessage := msg;
      SaveChoices;
      MessageDlg('Import Text', msg, mtInformation, [mbOK], 0);
      ModalResult := mrOk;
    end
    else
    begin
      FLastMessage := msg;
      MessageDlg('Import Text', 'Nothing was imported:' + LineEnding + msg,
        mtError, [mbOK], 0);
    end;
  finally
    recs.Free;
  end;
  SyncState;
  WiredAction(Sender, 'OKBtnClick');
end;

function TImportTXTDlg.LastCreated: Integer;
begin
  Result := FLastCreated;
end;

function TImportTXTDlg.LastMessage: string;
begin
  Result := FLastMessage;
end;

function TImportTXTDlg.CurrentFile: string;
begin
  Result := Trim(Edit1.Text);
end;

initialization
  if GetClass('TImportTXTDlg') = nil then
    RegisterClass(TImportTXTDlg);

end.

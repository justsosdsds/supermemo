unit uImportMailDlg;
{$mode objfpc}{$H+}

{ R12: Import Mail - real implementation.

  Real: a folder of .eml / .txt messages is parsed (RFC822 headers + body),
  listed by sender and by subject, previewed, and imported into the open
  collection as elements through smbatchimp.ImportDocuments. The imported
  element gets the mail subject as title and a normalised header block
  (Subject / From / To / Date) followed by the body as its content.
  Running Import / Import All then moves the imported file to the archive
  folder, so the inbox really drains. Delete / Move / To archive are real
  file operations and Reply hands a mailto: URL to the OS mail client.

  Not done: fetching mail over IMAP/POP3. There is no mail client in this
  reconstruction, and PickInbox just picks a local folder. The buttons that
  would need a live account (there are none besides those pickers) are all
  wired to the local-file behaviour above and say so in the status line.

  Element reference fields (Author / Date) are not written: the reference
  writer in smrefs is interactive only (RefAddReference opens a dialog) and
  the 7-field reference.dat writer is not exported. The same information is
  kept in the imported element's body header block instead. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TMailItem = record
    FileName: string;
    Sender: string;
    Recipient: string;
    Subject: string;
    Sent: string;
    Body: string;
  end;
  TMailItems = array of TMailItem;

  TImportMailDlg = class(TForm)
    From: TLabel;
    To_: TLabel;
    Sent: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Subject: TLabel;
    FromLabel: TLabel;
    Label2: TLabel;
    SortSenders: TSpeedButton;
    SortSubjects: TSpeedButton;
    Label1: TLabel;
    Preview: TMemo;
    PickInbox: TButton;
    ImportFolder: TEdit;
    ArchiveFolder: TEdit;
    PickArchive: TButton;
    Subjects: TListBox;
    BitBtn1: TBitBtn;
    Senders: TListBox;
    Panel1: TPanel;
    ImportAll: TButton;
    Delete: TButton;
    ToArchive: TButton;
    Import: TButton;
    ViewMail: TButton;
    Reply: TButton;
    Move: TButton;
    CategoryCombo: TComboBox;
    PopupMenu1: TPopupMenu;
    MIClose: TMenuItem;
    MISwitch: TMenuItem;
    procedure CategoryComboChange(Sender: TObject);
    procedure CategoryComboClick(Sender: TObject);
    procedure CategoryComboDropDown(Sender: TObject);
    procedure CategoryComboKeyPress(Sender: TObject; var AKey: Char);
    procedure DeleteClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ImportAllClick(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    procedure ListBoxClick(Sender: TObject);
    procedure ListBoxEnter(Sender: TObject);
    procedure ListBoxExit(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MISwitchClick(Sender: TObject);
    procedure MoveClick(Sender: TObject);
    procedure PickArchiveClick(Sender: TObject);
    procedure PickInboxClick(Sender: TObject);
    procedure ReplyClick(Sender: TObject);
    procedure SendersDblClick(Sender: TObject);
    procedure SortSendersClick(Sender: TObject);
    procedure SortSubjectsClick(Sender: TObject);
    procedure ToArchiveClick(Sender: TObject);
    procedure ViewMailClick(Sender: TObject);
  private
    FInbox: string;
    FArchive: string;
    FStatus: string;
    FMails: TMailItems;
    FShown: array of Integer;
    FActiveList: Integer;   { 0 = senders, 1 = subjects }
    FSortSendersAsc: Boolean;
    FSortSubjectsAsc: Boolean;
    FShowArchive: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure NoteStatus(const S: string);
    procedure LoadSettings;
    procedure SaveSettings;
    function CurrentFolder: string;
    procedure ScanFolder;
    procedure RefreshLists(const AForSender: string);
    function ShownMail(out AItem: TMailItem): Boolean;
    procedure ShowPreview(const AItem: TMailItem; AFull: Boolean);
    function ImportOne(const APath: string; out AMsg: string): Integer;
    procedure ImportSelected(AAll: Boolean);
    procedure OperateOnSelected(const AOp: string);
    procedure OpenMailto(const AItem: TMailItem);
  public
    property Status: string read FStatus;
    function SelectFile(const APath: string): Boolean;
    function ImportPaths(const APaths: array of string; out AMsg: string): Integer;
  end;

var
  ImportMailDlg: TImportMailDlg;

  { tests / automation }
  ImportMailQuiet: Boolean = False;

function MailParseFile(const APath: string; out AItem: TMailItem; out AMsg: string): Boolean;
function MailScanDir(const ADir: string; out AItems: TMailItems): Integer;
function MailHeaderValue(const ARaw: string; const AName: string): string;

implementation

{$R *.lfm}

uses
  StrUtils, IniFiles, smsettings, smbatchimp;

const
  MAIL_SECTION = 'ImportMail';
  MAIL_HEADER_LIMIT = 64 * 1024;

function LowerOf(const S: string): string;
begin
  Result := LowerCase(S);
end;

function MailHeaderValue(const ARaw: string; const AName: string): string;
var
  lines: TStringList;
  i, p: Integer;
  ln: string;
  cur: string;
  want: string;
begin
  Result := '';
  cur := '';
  want := LowerOf(AName);
  lines := TStringList.Create;
  try
    lines.Text := StringReplace(ARaw, #13#10, #10, [rfReplaceAll]);
    for i := 0 to lines.Count - 1 do
    begin
      ln := lines[i];
      if ln = '' then
        Break;
      if (ln[1] = ' ') or (ln[1] = #9) then
      begin
        { folded continuation of the previous header }
        cur := cur + ' ' + Trim(ln);
        Continue;
      end;
      p := Pos(':', ln);
      if p <= 1 then
        Continue;
      if cur <> '' then
      begin
        if LowerOf(Trim(Copy(cur, 1, Pos(':', cur) - 1))) = want then
          Exit(Trim(Copy(cur, Pos(':', cur) + 1, MaxInt)));
      end;
      cur := ln;
    end;
    if cur <> '' then
      if LowerOf(Trim(Copy(cur, 1, Pos(':', cur) - 1))) = want then
        Result := Trim(Copy(cur, Pos(':', cur) + 1, MaxInt));
  finally
    lines.Free;
  end;
end;

function MailBodyOf(const ARaw: string): string;
var
  p: Integer;
  s: string;
begin
  s := StringReplace(ARaw, #13#10, #10, [rfReplaceAll]);
  p := Pos(#10#10, s);
  if p > 0 then
    Result := Copy(s, p + 2, MaxInt)
  else
    Result := s;
  if Pos('<html', LowerOf(Result)) > 0 then
    Result := HtmlToPlain(RawByteString(Result));
end;

function MailParseFile(const APath: string; out AItem: TMailItem; out AMsg: string): Boolean;
var
  fs: TFileStream;
  raw: RawByteString;
  n: Integer;
begin
  Result := False;
  AMsg := '';
  AItem.FileName := APath;
  AItem.Sender := '';
  AItem.Recipient := '';
  AItem.Subject := '';
  AItem.Sent := '';
  AItem.Body := '';
  if not FileExists(APath) then
  begin
    AMsg := 'file does not exist: ' + APath;
    Exit;
  end;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      n := fs.Size;
      if n > 4 * 1024 * 1024 then
        n := 4 * 1024 * 1024;
      SetLength(raw, n);
      if n > 0 then
        fs.ReadBuffer(raw[1], n);
    finally
      fs.Free;
    end;
  except
    on E: Exception do
    begin
      AMsg := 'cannot read ' + APath + ': ' + E.Message;
      Exit;
    end;
  end;
  AItem.Sender := MailHeaderValue(string(raw), 'From');
  AItem.Recipient := MailHeaderValue(string(raw), 'To');
  AItem.Subject := MailHeaderValue(string(raw), 'Subject');
  AItem.Sent := MailHeaderValue(string(raw), 'Date');
  AItem.Body := MailBodyOf(string(raw));
  if AItem.Subject = '' then
    AItem.Subject := ChangeFileExt(ExtractFileName(APath), '');
  Result := True;
end;

function MailScanDir(const ADir: string; out AItems: TMailItems): Integer;
var
  sr: TSearchRec;
  item: TMailItem;
  msg: string;
  path: string;
begin
  SetLength(AItems, 0);
  Result := 0;
  if (ADir = '') or (not DirectoryExists(ADir)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*.*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Attr and faDirectory) <> 0 then
        Continue;
      path := IncludeTrailingPathDelimiter(ADir) + sr.Name;
      if not (SameText(ExtractFileExt(path), '.eml') or
              SameText(ExtractFileExt(path), '.txt') or
              SameText(ExtractFileExt(path), '.msg')) then
        Continue;
      if not MailParseFile(path, item, msg) then
        Continue;
      SetLength(AItems, Length(AItems) + 1);
      AItems[High(AItems)] := item;
      Inc(Result);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ ------------------------------------------------------------------ dialog }

procedure TImportMailDlg.NoteStatus(const S: string);
begin
  FStatus := S;
  LogLine('mail: ' + S);
end;

procedure TImportMailDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TImportMailDlg.LoadSettings;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    FInbox := ini.ReadString(MAIL_SECTION, 'Inbox', '');
    FArchive := ini.ReadString(MAIL_SECTION, 'Archive', '');
  finally
    ini.Free;
  end;
  ImportFolder.Text := FInbox;
  ArchiveFolder.Text := FArchive;
end;

procedure TImportMailDlg.SaveSettings;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString(MAIL_SECTION, 'Inbox', FInbox);
    ini.WriteString(MAIL_SECTION, 'Archive', FArchive);
  finally
    ini.Free;
  end;
end;

function TImportMailDlg.CurrentFolder: string;
begin
  if FShowArchive then
    Result := FArchive
  else if Trim(CategoryCombo.Text) <> '' then
    Result := IncludeTrailingPathDelimiter(FInbox) + Trim(CategoryCombo.Text)
  else
    Result := FInbox;
end;

procedure TImportMailDlg.ScanFolder;
var
  folder: string;
begin
  folder := CurrentFolder;
  SetLength(FMails, 0);
  if (folder = '') or (not DirectoryExists(folder)) then
  begin
    NoteStatus('mail folder is not set or missing: "' + folder + '"');
    RefreshLists('');
    Exit;
  end;
  MailScanDir(folder, FMails);
  NoteStatus(Format('%d message(s) in %s (%s)',
    [Length(FMails), folder, IfThen(FShowArchive, 'archive', 'inbox')]));
  RefreshLists('');
end;

procedure TImportMailDlg.RefreshLists(const AForSender: string);
var
  i: Integer;
  senderList: TStringList;
  subj: TStringList;
  item: TMailItem;
begin
  senderList := TStringList.Create;
  subj := TStringList.Create;
  try
    senderList.Sorted := True;
    senderList.Duplicates := dupIgnore;
    SetLength(FShown, 0);
    for i := 0 to High(FMails) do
    begin
      item := FMails[i];
      senderList.Add(item.Sender);
      if (AForSender = '') or SameText(item.Sender, AForSender) then
      begin
        SetLength(FShown, Length(FShown) + 1);
        FShown[High(FShown)] := i;
        subj.Add(item.Subject);
      end;
    end;
    Senders.Items.BeginUpdate;
    try
      Senders.Items.Clear;
      Senders.Items.Assign(senderList);
    finally
      Senders.Items.EndUpdate;
    end;
    Subjects.Items.BeginUpdate;
    try
      Subjects.Items.Clear;
      Subjects.Items.Assign(subj);
    finally
      Subjects.Items.EndUpdate;
    end;
    Label2.Caption := Format('Inbox: %d', [Length(FMails)]);
  finally
    subj.Free;
    senderList.Free;
  end;
end;

function TImportMailDlg.ShownMail(out AItem: TMailItem): Boolean;
var
  idx: Integer;
begin
  Result := False;
  if FActiveList = 1 then
    idx := Subjects.ItemIndex
  else
    idx := Subjects.ItemIndex;
  if (idx < 0) or (idx >= Length(FShown)) then
  begin
    NoteStatus('no message selected');
    Exit;
  end;
  AItem := FMails[FShown[idx]];
  Result := True;
end;

procedure TImportMailDlg.ShowPreview(const AItem: TMailItem; AFull: Boolean);
var
  raw: RawByteString;
  fs: TFileStream;
begin
  FromLabel.Caption := Format('From: %s    To: %s    Sent: %s',
    [AItem.Sender, AItem.Recipient, AItem.Sent]);
  if AFull then
  begin
    if FileExists(AItem.FileName) then
    begin
      try
        fs := TFileStream.Create(AItem.FileName, fmOpenRead or fmShareDenyNone);
        try
          SetLength(raw, fs.Size);
          if fs.Size > 0 then
            fs.ReadBuffer(raw[1], fs.Size);
        finally
          fs.Free;
        end;
        Preview.Text := string(raw);
      except
        Preview.Text := AItem.Body;
      end;
    end
    else
      Preview.Text := AItem.Body;
  end
  else
    Preview.Text :=
      'Subject: ' + AItem.Subject + LineEnding +
      'From: ' + AItem.Sender + LineEnding +
      'To: ' + AItem.Recipient + LineEnding +
      'Date: ' + AItem.Sent + LineEnding +
      'File: ' + AItem.FileName + LineEnding + LineEnding +
      AItem.Body;
  NoteStatus('preview: ' + AItem.Subject);
end;

function TImportMailDlg.ImportOne(const APath: string; out AMsg: string): Integer;
var
  item: TMailItem;
  docs: TSMImportDocs;
  opts: TSMImportOptions;
  rep: TSMImportReport;
  root, tmp: string;
  txt: TStringList;
  res: Integer;
begin
  Result := 0;
  AMsg := '';
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open (root="' + root + '")';
    Exit;
  end;
  if not MailParseFile(APath, item, AMsg) then
    Exit;
  { normalise the message into a text document the importer can take }
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'sm19mail_' +
    IntToStr(GetTickCount64) + '.txt';
  txt := TStringList.Create;
  try
    txt.Add('Subject: ' + item.Subject);
    txt.Add('From: ' + item.Sender);
    txt.Add('To: ' + item.Recipient);
    txt.Add('Date: ' + item.Sent);
    txt.Add('');
    txt.Text := txt.Text + item.Body;
    try
      txt.SaveToFile(tmp);
    except
      on E: Exception do
      begin
        AMsg := 'cannot stage message: ' + E.Message;
        Exit;
      end;
    end;
  finally
    txt.Free;
  end;

  SetLength(docs, 1);
  docs[0].Source := tmp;
  docs[0].Mode := 'text';
  docs[0].Title := item.Subject;
  docs[0].Flag := '';
  docs[0].Selected := True;
  opts.NodeTitle := 'Mail import';
  opts.ParentSlot := 0;
  opts.CreateNode := False;
  opts.MakeConcept := False;
  opts.ConceptName := '';
  opts.MinPriority := '';
  opts.MaxPriority := '';
  rep.Ok := False;
  try
    if not ImportDocuments(root, opts, docs, rep) then
    begin
      AMsg := 'import failed: ' + rep.Message;
      Exit;
    end;
    if (Length(rep.DocSlots) > 0) and (rep.DocSlots[0] > 0) then
    begin
      res := rep.DocSlots[0];
      AMsg := Format('imported "%s" as element %d', [item.Subject, res]);
      Result := res;
    end
    else
    begin
      AMsg := 'import produced no element: ' + rep.Message;
      Exit;
    end;
  finally
    if FileExists(tmp) then
      DeleteFile(tmp);
  end;
end;

procedure TImportMailDlg.ImportSelected(AAll: Boolean);
var
  i, slot: Integer;
  item: TMailItem;
  msg: string;
  done: Integer;
  orders: array of Integer;
  target: string;
begin
  done := 0;
  SetLength(orders, 0);
  if AAll then
  begin
    for i := 0 to High(FShown) do
    begin
      SetLength(orders, Length(orders) + 1);
      orders[High(orders)] := FShown[i];
    end;
  end
  else if ShownMail(item) then
  begin
    SetLength(orders, 1);
    orders[0] := FShown[Subjects.ItemIndex];
  end;
  if Length(orders) = 0 then
  begin
    NoteStatus('nothing to import');
    Exit;
  end;
  for i := 0 to High(orders) do
  begin
    item := FMails[orders[i]];
    slot := ImportOne(item.FileName, msg);
    if slot > 0 then
    begin
      Inc(done);
      NoteStatus(msg);
      { the inbox really drains: move the imported message to the archive }
      if (FArchive <> '') and DirectoryExists(FArchive) then
        if not SameText(ExtractFileDir(item.FileName), ExcludeTrailingPathDelimiter(FArchive)) then
        begin
          target := IncludeTrailingPathDelimiter(FArchive) + ExtractFileName(item.FileName);
          if FileExists(target) then
            target := IncludeTrailingPathDelimiter(FArchive) + IntToStr(GetTickCount64) + '_' +
              ExtractFileName(item.FileName);
          if RenameFile(item.FileName, target) then
            NoteStatus('archived ' + ExtractFileName(item.FileName));
        end;
    end
    else
      NoteStatus('import failed: ' + msg);
  end;
  NoteStatus(Format('imported %d of %d message(s)', [done, Length(orders)]));
  ScanFolder;
end;

procedure TImportMailDlg.OperateOnSelected(const AOp: string);
var
  item: TMailItem;
  target, dir: string;
begin
  if not ShownMail(item) then
    Exit;
  if AOp = 'delete' then
  begin
    if (not ImportMailQuiet) and
       (MessageDlg('Import Mail', 'Delete ' + ExtractFileName(item.FileName) + '?',
          mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    begin
      NoteStatus('delete cancelled');
      Exit;
    end;
    if DeleteFile(item.FileName) then
      NoteStatus('deleted ' + item.FileName)
    else
      NoteStatus('cannot delete ' + item.FileName);
  end
  else if AOp = 'archive' then
  begin
    if (FArchive = '') or (not DirectoryExists(FArchive)) then
    begin
      NoteStatus('archive folder is not set');
      Exit;
    end;
    target := IncludeTrailingPathDelimiter(FArchive) + ExtractFileName(item.FileName);
    if FileExists(target) then
      target := IncludeTrailingPathDelimiter(FArchive) + IntToStr(GetTickCount64) + '_' +
        ExtractFileName(item.FileName);
    if RenameFile(item.FileName, target) then
      NoteStatus('moved to archive: ' + target)
    else
      NoteStatus('cannot move ' + item.FileName + ' to ' + target);
  end
  else if AOp = 'category' then
  begin
    dir := CurrentFolder;
    if (FInbox = '') or (not DirectoryExists(FInbox)) then
    begin
      NoteStatus('inbox folder is not set');
      Exit;
    end;
    dir := IncludeTrailingPathDelimiter(FInbox) + Trim(CategoryCombo.Text);
    if Trim(CategoryCombo.Text) = '' then
    begin
      NoteStatus('choose a category first');
      Exit;
    end;
    if not DirectoryExists(dir) then
      if not ForceDirectories(dir) then
      begin
        NoteStatus('cannot create ' + dir);
        Exit;
      end;
    target := IncludeTrailingPathDelimiter(dir) + ExtractFileName(item.FileName);
    if FileExists(target) then
      target := IncludeTrailingPathDelimiter(dir) + IntToStr(GetTickCount64) + '_' +
        ExtractFileName(item.FileName);
    if RenameFile(item.FileName, target) then
      NoteStatus('moved to category: ' + target)
    else
      NoteStatus('cannot move ' + item.FileName + ' to ' + target);
  end;
  ScanFolder;
end;

procedure TImportMailDlg.OpenMailto(const AItem: TMailItem);
var
  url, addr: string;
begin
  addr := AItem.Sender;
  if Pos('<', addr) > 0 then
    addr := Copy(addr, Pos('<', addr) + 1, MaxInt);
  if Pos('>', addr) > 0 then
    addr := Copy(addr, 1, Pos('>', addr) - 1);
  addr := Trim(addr);
  url := 'mailto:' + addr + '?subject=Re: ' + AItem.Subject;
  if OpenURL(url) then
    NoteStatus('opened mail client: ' + url)
  else
    NoteStatus('no mail client for ' + url);
end;

procedure TImportMailDlg.CategoryComboChange(Sender: TObject);
begin
  NoteStatus('category: ' + CategoryCombo.Text);
  ScanFolder;
  WiredAction(Sender, 'CategoryComboChange');
end;

procedure TImportMailDlg.CategoryComboClick(Sender: TObject);
begin
  NoteStatus('category list opened');
  WiredAction(Sender, 'CategoryComboClick');
end;

procedure TImportMailDlg.CategoryComboDropDown(Sender: TObject);
var
  sr: TSearchRec;
  base: string;
  sel: string;
begin
  sel := CategoryCombo.Text;
  base := FInbox;
  CategoryCombo.Items.Clear;
  CategoryCombo.Items.Add('');
  if (base <> '') and DirectoryExists(base) then
    if FindFirst(IncludeTrailingPathDelimiter(base) + '*.*', faDirectory, sr) = 0 then
    try
      repeat
        if ((sr.Attr and faDirectory) <> 0) and (sr.Name <> '.') and (sr.Name <> '..') then
          CategoryCombo.Items.Add(sr.Name);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  CategoryCombo.Text := sel;
  NoteStatus(Format('%d categor(y/ies) under %s', [CategoryCombo.Items.Count - 1, base]));
  WiredAction(Sender, 'CategoryComboDropDown');
end;

procedure TImportMailDlg.CategoryComboKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    ScanFolder;
    AKey := #0;
  end;
  WiredAction(Sender, 'CategoryComboKeyPress');
end;

procedure TImportMailDlg.DeleteClick(Sender: TObject);
begin
  OperateOnSelected('delete');
  WiredAction(Sender, 'DeleteClick');
end;

procedure TImportMailDlg.FormActivate(Sender: TObject);
begin
  if Senders.CanFocus then
    Senders.SetFocus;
end;

procedure TImportMailDlg.FormCreate(Sender: TObject);
begin
  FActiveList := 0;
  FSortSendersAsc := True;
  FSortSubjectsAsc := True;
  FShowArchive := False;
  FInbox := '';
  FArchive := '';
  LoadSettings;
end;

procedure TImportMailDlg.FormDestroy(Sender: TObject);
begin
  SaveSettings;
end;

procedure TImportMailDlg.FormResize(Sender: TObject);
begin
  if Preview <> nil then
    Preview.Width := ClientWidth - Preview.Left - 8;
end;

procedure TImportMailDlg.FormShow(Sender: TObject);
begin
  LoadSettings;
  ScanFolder;
end;

procedure TImportMailDlg.ImportAllClick(Sender: TObject);
begin
  ImportSelected(True);
  WiredAction(Sender, 'ImportAllClick');
end;

procedure TImportMailDlg.ImportClick(Sender: TObject);
begin
  ImportSelected(False);
  WiredAction(Sender, 'ImportClick');
end;

procedure TImportMailDlg.ListBoxClick(Sender: TObject);
var
  item: TMailItem;
begin
  if Sender = Senders then
    FActiveList := 0
  else
    FActiveList := 1;
  if ShownMail(item) then
    ShowPreview(item, False);
  WiredAction(Sender, 'ListBoxClick');
end;

procedure TImportMailDlg.ListBoxEnter(Sender: TObject);
begin
  if Sender = Senders then
    FActiveList := 0
  else
    FActiveList := 1;
end;

procedure TImportMailDlg.ListBoxExit(Sender: TObject);
var
  hasSel: Boolean;
begin
  { leaving a list re-syncs the message buttons with the current selection }
  hasSel := (Subjects.ItemIndex >= 0) and (Subjects.ItemIndex < Length(FShown));
  Import.Enabled := hasSel;
  ViewMail.Enabled := hasSel;
  Reply.Enabled := hasSel;
  ToArchive.Enabled := hasSel;
  Delete.Enabled := hasSel;
  Move.Enabled := hasSel;
  if not hasSel then
    Label2.Caption := Format('Inbox: %d (nothing selected)', [Length(FMails)]);
end;

procedure TImportMailDlg.MICloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  WiredAction(Sender, 'MICloseClick');
  Close;
end;

procedure TImportMailDlg.MISwitchClick(Sender: TObject);
begin
  FShowArchive := not FShowArchive;
  ScanFolder;
  NoteStatus(IfThen(FShowArchive, 'showing archive', 'showing inbox'));
  WiredAction(Sender, 'MISwitchClick');
end;

procedure TImportMailDlg.MoveClick(Sender: TObject);
begin
  OperateOnSelected('category');
  WiredAction(Sender, 'MoveClick');
end;

procedure TImportMailDlg.PickArchiveClick(Sender: TObject);
var
  d: string;
begin
  d := FArchive;
  if SelectDirectory('Select the archive folder', '', d) then
  begin
    FArchive := d;
    ArchiveFolder.Text := d;
    SaveSettings;
    NoteStatus('archive folder: ' + d);
  end;
  WiredAction(Sender, 'PickArchiveClick');
end;

procedure TImportMailDlg.PickInboxClick(Sender: TObject);
var
  d: string;
begin
  d := FInbox;
  if SelectDirectory('Select the mail folder', '', d) then
  begin
    FInbox := d;
    ImportFolder.Text := d;
    SaveSettings;
    ScanFolder;
  end;
  WiredAction(Sender, 'PickInboxClick');
end;

procedure TImportMailDlg.ReplyClick(Sender: TObject);
var
  item: TMailItem;
begin
  if ShownMail(item) then
    OpenMailto(item);
  WiredAction(Sender, 'ReplyClick');
end;

procedure TImportMailDlg.SendersDblClick(Sender: TObject);
var
  who: string;
begin
  if (Senders.ItemIndex < 0) or (Senders.ItemIndex >= Senders.Items.Count) then
  begin
    WiredAction(Sender, 'SendersDblClick');
    Exit;
  end;
  who := Senders.Items[Senders.ItemIndex];
  if who = '' then
    RefreshLists('')
  else
    RefreshLists(who);
  NoteStatus(Format('%d message(s) from %s', [Subjects.Items.Count, who]));
  WiredAction(Sender, 'SendersDblClick');
end;

procedure TImportMailDlg.SortSendersClick(Sender: TObject);
var
  i: Integer;
begin
  FSortSendersAsc := not FSortSendersAsc;
  Senders.Items.BeginUpdate;
  try
    Senders.Items.Clear;
    for i := 0 to High(FMails) do
      if Senders.Items.IndexOf(FMails[i].Sender) < 0 then
        Senders.Items.Add(FMails[i].Sender);
    if FSortSendersAsc then
      Senders.Sorted := True
    else
      Senders.Sorted := False;
  finally
    Senders.Items.EndUpdate;
  end;
  NoteStatus(Format('senders sorted %s (%d)', [IfThen(FSortSendersAsc, 'ascending',
    'descending'), Senders.Items.Count]));
  WiredAction(Sender, 'SortSendersClick');
end;

procedure TImportMailDlg.SortSubjectsClick(Sender: TObject);
begin
  FSortSubjectsAsc := not FSortSubjectsAsc;
  Subjects.Sorted := FSortSubjectsAsc;
  NoteStatus(Format('subjects sorted %s (%d)',
    [IfThen(FSortSubjectsAsc, 'ascending', 'descending'), Subjects.Items.Count]));
  WiredAction(Sender, 'SortSubjectsClick');
end;

procedure TImportMailDlg.ToArchiveClick(Sender: TObject);
begin
  OperateOnSelected('archive');
  WiredAction(Sender, 'ToArchiveClick');
end;

procedure TImportMailDlg.ViewMailClick(Sender: TObject);
var
  item: TMailItem;
begin
  if ShownMail(item) then
    ShowPreview(item, True);
  WiredAction(Sender, 'ViewMailClick');
end;

function TImportMailDlg.SelectFile(const APath: string): Boolean;
var
  idx: Integer;
begin
  Result := False;
  ScanFolder;
  for idx := 0 to Length(FShown) - 1 do
    if SameText(FMails[FShown[idx]].FileName, APath) then
    begin
      Subjects.ItemIndex := idx;
      ShowPreview(FMails[FShown[idx]], False);
      Result := True;
      Exit;
    end;
end;

function TImportMailDlg.ImportPaths(const APaths: array of string; out AMsg: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  AMsg := '';
  for i := 0 to High(APaths) do
    if ImportOne(APaths[i], AMsg) > 0 then
      Inc(Result);
end;

initialization
  if GetClass('TImportMailDlg') = nil then
    RegisterClass(TImportMailDlg);

end.

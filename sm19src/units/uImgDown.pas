unit uImgDown;
{$mode objfpc}{$H+}

{ R12: Download images - real implementation.

  Real:
    * FormShow collects the <img src="..."> references of the element that the
      element window is showing (collection.ElementBody) and lists them.
    * Insert adds local image files to the list (multi-select open dialog).
    * Localize stores every checked entry in the collection: remote URLs are
      really downloaded with the Windows URL moniker (urlmon!URLDownloadToFileW
      - no extra package, so sm19.lpi does not have to change), local files are
      copied; both go through smmedia.AddMedia(mkImage), which copies the file
      into <root>\elements and registers it in the Image registry.
    * Delete removes the selected entry from the list and, when it is already
      a collection media member, calls smmedia.DeleteMedia (real registry +
      file delete).
    * View / OK / Select all / Close are wired; renaming edits the file name
      that will be used on disk (renames the local file for local entries).

  Not done: there is no HTTP client elsewhere in this reconstruction, so a
  download is attempted only through urlmon and a failure is reported with the
  HRESULT - it never pretends to have downloaded something it did not. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TImgItem = record
    URL: string;        { http(s) url or local path }
    Name: string;       { display / target file name }
    Status: string;     { 'pending' / 'in collection' / downloaded / error }
    Member: Integer;    { smmedia member id, 0 = not in the collection yet }
    IsLocal: Boolean;
    Checked: Boolean;
  end;
  TImgItems = array of TImgItem;

  TImgDown = class(TForm)
    Splitter1: TSplitter;
    ListBox1: TCheckListBox;
    Panel1: TPanel;
    InsertBtn: TButton;
    LocalizeBtn: TButton;
    SelectAll: TButton;
    OKBtn: TButton;
    DeleteBtn: TButton;
    ViewBtn: TButton;
    Panel2: TPanel;
    Image1: TImage;
    DataPanel: TPanel;
    LabelX: TLabel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    NameLabel: TLabel;
    Size: TLabel;
    URLLabel: TLabel;
    NewName: TEdit;
    PopupMenu1: TPopupMenu;
    MIEditName: TMenuItem;
    MIDelete: TMenuItem;
    MISelectAll: TMenuItem;
    N1: TMenuItem;
    MIClose: TMenuItem;
    MIRename: TMenuItem;
    procedure DeleteBtnClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure InsertBtnClick(Sender: TObject);
    procedure ListBox1Click(Sender: TObject);
    procedure ListBox1ClickCheck(Sender: TObject);
    procedure ListBox1KeyPress(Sender: TObject; var AKey: Char);
    procedure LocalizeBtnClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIEditNameClick(Sender: TObject);
    procedure MIRenameClick(Sender: TObject);
    procedure NewNameExit(Sender: TObject);
    procedure NewNameKeyPress(Sender: TObject; var AKey: Char);
    procedure OKBtnClick(Sender: TObject);
    procedure SelectAllClick(Sender: TObject);
    procedure ViewBtnClick(Sender: TObject);
  private
    FRoot: string;
    FStatus: string;
    FItems: TImgItems;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure NoteStatus(const S: string);
    function ResolveRoot: string;
    procedure SetRoot(const ARoot: string);
    function LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
    procedure SyncList;
    procedure AddItem(const AURL, AName: string; AIsLocal: Boolean);
    function SelectedIndex: Integer;
    procedure ShowItem(AIndex: Integer);
    function CollectBodyImages(out AMsg: string): Integer;
    function StoreItem(AIndex: Integer; out AMsg: string): Boolean;
    function DownloadURL(const AURL, ATarget: string; out AErr: string): Boolean;
  public
    property Root: string read FRoot write SetRoot;
    property Status: string read FStatus;
    function AddLocalFile(const APath: string): Integer;
    function ItemCount: Integer;
    function LocalizeAll(out AMsg: string): Integer;
  end;

var
  ImgDown: TImgDown;

  { tests / automation }
  ImgDownQuiet: Boolean = False;

function ImgFileSize(const APath: string): Integer;

function ImgDownloadToFile(const AURL, ATarget: string; out AErr: string): Boolean;
function ImgExtractSrcs(const AHtml: string): TStringList;

implementation

{$R *.lfm}

uses
  StrUtils, IniFiles, smsettings, smmedia, uElWind;

const
  IMG_SECTION = 'ImgDown';

type
  THRESULT = LongInt;

function URLDownloadToFileW(pCaller: Pointer; szURL, szFileName: PWideChar;
  dwReserved: LongWord; lpfnCB: Pointer): THRESULT; stdcall;
  external 'urlmon.dll' name 'URLDownloadToFileW';

function ImgFileSize(const APath: string): Integer;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
end;

function ImgDownloadToFile(const AURL, ATarget: string; out AErr: string): Boolean;
var
  hr: THRESULT;
  wurl, wfile: WideString;
begin
  Result := False;
  AErr := '';
  if not (Pos('http://', LowerCase(AURL)) = 1) and
     not (Pos('https://', LowerCase(AURL)) = 1) then
  begin
    AErr := 'not an http(s) url';
    Exit;
  end;
  wurl := AURL;
  wfile := ATarget;
  try
    hr := URLDownloadToFileW(nil, PWideChar(wurl), PWideChar(wfile), 0, nil);
  except
    on E: Exception do
    begin
      AErr := 'urlmon call failed: ' + E.Message;
      Exit;
    end;
  end;
  if hr = 0 then
    Result := FileExists(ATarget)
  else
    AErr := Format('urlmon HRESULT 0x%.8x', [LongWord(hr)]);
  if Result and (not FileExists(ATarget)) then
  begin
    Result := False;
    AErr := 'download reported success but no file was written';
  end;
end;

function ImgExtractSrcs(const AHtml: string): TStringList;
var
  low, src: string;
  p, q: Integer;
  quote: Char;
begin
  Result := TStringList.Create;
  low := AHtml;
  p := 1;
  while True do
  begin
    p := PosEx('src=', LowerCase(low), p);
    if p = 0 then
      Break;
    q := p + 4;
    while (q <= Length(low)) and ((low[q] = ' ') or (low[q] = #9)) do
      Inc(q);
    if q > Length(low) then
      Break;
    if (low[q] = '"') or (low[q] = '''') then
    begin
      quote := low[q];
      Inc(q);
      p := Pos(quote, Copy(low, q, MaxInt));
      if p = 0 then
        Break;
      src := Copy(low, q, p - 1);
      p := q + p;
    end
    else
    begin
      p := q;
      while (p <= Length(low)) and (low[p] > ' ') do
        Inc(p);
      src := Copy(low, q, p - q);
    end;
    src := Trim(src);
    if src <> '' then
      if Result.IndexOf(src) < 0 then
        Result.Add(src);
    Inc(p);
  end;
end;

{ ------------------------------------------------------------------ dialog }

procedure TImgDown.NoteStatus(const S: string);
begin
  FStatus := S;
  LogLine('imgdown: ' + S);
end;

procedure TImgDown.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TImgDown.ResolveRoot: string;
begin
  if FRoot <> '' then
    Result := FRoot
  else
    Result := CollectionRootFor(Self);
end;

procedure TImgDown.SetRoot(const ARoot: string);
begin
  FRoot := ExcludeTrailingPathDelimiter(ARoot);
end;

function TImgDown.LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
var
  cr: string;
begin
  Result := False;
  AColl := nil;
  AMsg := '';
  cr := ResolveRoot;
  if (cr = '') or (not DirectoryExists(cr)) then
  begin
    AMsg := 'no collection is open (root="' + cr + '")';
    Exit;
  end;
  AColl := TSMCollection.Create(cr);
  if not AColl.Load then
  begin
    AMsg := 'cannot load collection: ' + cr;
    AColl.Free;
    AColl := nil;
    Exit;
  end;
  Result := True;
end;

function TImgDown.ItemCount: Integer;
begin
  Result := Length(FItems);
end;

procedure TImgDown.AddItem(const AURL, AName: string; AIsLocal: Boolean);
var
  i: Integer;
begin
  for i := 0 to High(FItems) do
    if SameText(FItems[i].URL, AURL) then
      Exit;
  SetLength(FItems, Length(FItems) + 1);
  i := High(FItems);
  FItems[i].URL := AURL;
  FItems[i].Name := AName;
  FItems[i].Status := 'pending';
  FItems[i].Member := 0;
  FItems[i].IsLocal := AIsLocal;
  FItems[i].Checked := False;
  SyncList;
end;

function TImgDown.AddLocalFile(const APath: string): Integer;
begin
  AddItem(APath, ExtractFileName(APath), True);
  Result := Length(FItems);
end;

procedure TImgDown.SyncList;
var
  i: Integer;
begin
  ListBox1.Items.BeginUpdate;
  try
    ListBox1.Items.Clear;
    for i := 0 to High(FItems) do
      ListBox1.Items.Add(Format('%s  [%s]', [FItems[i].Name, FItems[i].Status]));
  finally
    ListBox1.Items.EndUpdate;
  end;
  for i := 0 to High(FItems) do
    if i < ListBox1.Items.Count then
      ListBox1.Checked[i] := FItems[i].Checked;
  Label2.Caption := Format('Images: %d', [Length(FItems)]);
end;

function TImgDown.SelectedIndex: Integer;
begin
  if (ListBox1.ItemIndex >= 0) and (ListBox1.ItemIndex < Length(FItems)) then
    Result := ListBox1.ItemIndex
  else
    Result := -1;
end;

procedure TImgDown.ShowItem(AIndex: Integer);
var
  coll: TSMCollection;
  msg, path: string;
  fsize: Integer;
begin
  if (AIndex < 0) or (AIndex >= Length(FItems)) then
    Exit;
  NameLabel.Caption := FItems[AIndex].Name;
  URLLabel.Caption := FItems[AIndex].URL;
  if FItems[AIndex].IsLocal then
  begin
    if FileExists(FItems[AIndex].URL) then
      try
        Image1.Picture.LoadFromFile(FItems[AIndex].URL);
        Size.Caption := IntToStr(Image1.Picture.Width) + 'x' +
          IntToStr(Image1.Picture.Height);
      except
        Size.Caption := 'cannot decode image';
      end;
  end
  else if FItems[AIndex].Member > 0 then
  begin
    if LoadColl(coll, msg) then
      try
        if MediaFilePath(coll, mkImage, FItems[AIndex].Member, path) then
        begin
          if FileExists(path) then
            try
              Image1.Picture.LoadFromFile(path);
              Size.Caption := IntToStr(Image1.Picture.Width) + 'x' +
                IntToStr(Image1.Picture.Height);
            except
              Size.Caption := 'cannot decode image';
            end;
        end;
      finally
        coll.Free;
      end;
  end
  else
  begin
    fsize := 0;
    Image1.Picture.Clear;
    Size.Caption := 'not stored yet';
    if FileExists(FItems[AIndex].URL) then
      fsize := ImgFileSize(FItems[AIndex].URL);
    if fsize > 0 then
      Size.Caption := IntToStr(fsize) + ' bytes';
  end;
end;

function TImgDown.CollectBodyImages(out AMsg: string): Integer;
var
  coll: TSMCollection;
  body, src: string;
  srcs: TStringList;
  i, slot: Integer;
begin
  Result := 0;
  AMsg := '';
  if ElWind = nil then
  begin
    AMsg := 'no element window is open';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  if slot <= 0 then
  begin
    AMsg := 'no element is shown';
    Exit;
  end;
  if not LoadColl(coll, AMsg) then
    Exit;
  try
    body := coll.ElementBodyBySlot(slot);
  finally
    coll.Free;
  end;
  srcs := ImgExtractSrcs(body);
  try
    for i := 0 to srcs.Count - 1 do
    begin
      src := srcs[i];
      if (Pos('http://', LowerCase(src)) = 1) or (Pos('https://', LowerCase(src)) = 1) then
        AddItem(src, ExtractFileName(Src), False)
      else
      begin
        { relative image: keep the reference for the report, but only local
          absolute paths can be stored right away }
        AddItem(src, ExtractFileName(src), FileExists(src));
      end;
      Inc(Result);
    end;
  finally
    srcs.Free;
  end;
  AMsg := Format('element %d references %d image(s)', [slot, Result]);
end;

function TImgDown.DownloadURL(const AURL, ATarget: string; out AErr: string): Boolean;
begin
  Result := ImgDownloadToFile(AURL, ATarget, AErr);
end;

function TImgDown.StoreItem(AIndex: Integer; out AMsg: string): Boolean;
var
  coll: TSMCollection;
  member: Integer;
  tmp: string;
  ok: Boolean;
begin
  Result := False;
  AMsg := '';
  if (AIndex < 0) or (AIndex >= Length(FItems)) then
  begin
    AMsg := 'no image selected';
    Exit;
  end;
  if FItems[AIndex].Member > 0 then
  begin
    AMsg := FItems[AIndex].Name + ' is already in the collection (member ' +
      IntToStr(FItems[AIndex].Member) + ')';
    Result := True;
    Exit;
  end;
  if not LoadColl(coll, AMsg) then
    Exit;
  try
    if FItems[AIndex].IsLocal then
    begin
      if not FileExists(FItems[AIndex].URL) then
      begin
        AMsg := 'local file is missing: ' + FItems[AIndex].URL;
        FItems[AIndex].Status := 'missing';
        Exit;
      end;
      member := 0;
      if AddMedia(coll, mkImage, FItems[AIndex].URL, member, AMsg) then
      begin
        FItems[AIndex].Member := member;
        FItems[AIndex].Status := 'in collection';
        AMsg := Format('%s -> image member %d', [FItems[AIndex].Name, member]);
        Result := True;
      end
      else
        FItems[AIndex].Status := 'error';
      Exit;
    end;

    { remote url: download to a temp file first, then register it }
    tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'sm19img_' +
      IntToStr(GetTickCount) + '_' + FItems[AIndex].Name;
    ok := ImgDownloadToFile(FItems[AIndex].URL, tmp, AMsg);
    if not ok then
    begin
      FItems[AIndex].Status := 'download failed';
      if FileExists(tmp) then
        DeleteFile(tmp);
      Exit;
    end;
    member := 0;
    try
      if AddMedia(coll, mkImage, tmp, member, AMsg) then
      begin
        FItems[AIndex].Member := member;
        FItems[AIndex].Status := 'downloaded';
        AMsg := Format('%s -> image member %d', [FItems[AIndex].Name, member]);
        Result := True;
      end
      else
        FItems[AIndex].Status := 'store failed';
    finally
      if FileExists(tmp) then
        DeleteFile(tmp);
    end;
  finally
    coll.Free;
  end;
end;

function TImgDown.LocalizeAll(out AMsg: string): Integer;
var
  i, done: Integer;
  m: string;
begin
  Result := 0;
  AMsg := '';
  done := 0;
  for i := 0 to High(FItems) do
    if FItems[i].Checked then
      if StoreItem(i, m) then
      begin
        Inc(done);
        AMsg := AMsg + m + LineEnding;
        NoteStatus(m);
      end
      else
      begin
        AMsg := AMsg + 'FAILED ' + FItems[i].URL + ': ' + m + LineEnding;
        NoteStatus('failed: ' + m);
      end;
  SyncList;
  Result := done;
end;

procedure TImgDown.FormCreate(Sender: TObject);
begin
  SetLength(FItems, 0);
  NewName.Text := '';
  SyncList;
end;

procedure TImgDown.FormShow(Sender: TObject);
var
  msg: string;
  n: Integer;
begin
  n := CollectBodyImages(msg);
  NoteStatus(msg);
  if n = 0 then
    Label1.Caption := 'No images referenced by the current element - use Insert.';
  LabelX.Caption := msg;
  SyncList;
end;

procedure TImgDown.FormActivate(Sender: TObject);
begin
  if ListBox1.CanFocus then
    ListBox1.SetFocus;
end;

procedure TImgDown.FormClose(Sender: TObject; var AAction: TCloseAction);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteInteger(IMG_SECTION, 'Width', Width);
    ini.WriteInteger(IMG_SECTION, 'Height', Height);
  finally
    ini.Free;
  end;
end;

procedure TImgDown.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
end;

procedure TImgDown.FormDestroy(Sender: TObject);
begin
  SetLength(FItems, 0);
end;

procedure TImgDown.FormResize(Sender: TObject);
begin
  if Image1 <> nil then
    Image1.Width := Max(32, Panel2.ClientWidth - 16);
end;

procedure TImgDown.DeleteBtnClick(Sender: TObject);
begin
  MIDeleteClick(Sender);
end;

procedure TImgDown.InsertBtnClick(Sender: TObject);
var
  dlg: TOpenDialog;
  i: Integer;
begin
  dlg := TOpenDialog.Create(Self);
  try
    dlg.Title := 'Add image files';
    dlg.Filter := 'Images|*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.webp|All files|*.*';
    dlg.Options := [ofAllowMultiSelect, ofFileMustExist];
    if dlg.Execute then
      for i := 0 to dlg.Files.Count - 1 do
      begin
        AddLocalFile(dlg.Files[i]);
        NoteStatus('inserted ' + ExtractFileName(dlg.Files[i]));
      end;
  finally
    dlg.Free;
  end;
  SyncList;
  WiredAction(Sender, 'InsertBtnClick');
end;

procedure TImgDown.ListBox1Click(Sender: TObject);
begin
  ShowItem(SelectedIndex);
  if SelectedIndex >= 0 then
  begin
    NewName.Text := FItems[SelectedIndex].Name;
    NoteStatus('selected ' + FItems[SelectedIndex].Name);
  end;
  WiredAction(Sender, 'ListBox1Click');
end;

procedure TImgDown.ListBox1ClickCheck(Sender: TObject);
var
  i, n: Integer;
begin
  for i := 0 to High(FItems) do
    if i < ListBox1.Items.Count then
      FItems[i].Checked := ListBox1.Checked[i];
  n := 0;
  for i := 0 to High(FItems) do
    if FItems[i].Checked then
      Inc(n);
  Label1.Caption := Format('%d checked', [n]);
  WiredAction(Sender, 'ListBox1ClickCheck');
end;

procedure TImgDown.ListBox1KeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #8 then
  begin
    MIDeleteClick(Sender);
    AKey := #0;
  end;
  WiredAction(Sender, 'ListBox1KeyPress');
end;

procedure TImgDown.LocalizeBtnClick(Sender: TObject);
var
  msgs: string;
  n: Integer;
begin
  n := LocalizeAll(msgs);
  NoteStatus(Format('localized %d image(s)', [n]));
  if not ImgDownQuiet then
    MessageDlg('Download images',
      Format('%d image(s) stored in the collection.' + LineEnding + LineEnding + '%s',
        [n, msgs]), mtInformation, [mbOK], 0);
  SyncList;
  WiredAction(Sender, 'LocalizeBtnClick');
end;

procedure TImgDown.MICloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  WiredAction(Sender, 'MICloseClick');
  Close;
end;

procedure TImgDown.MIDeleteClick(Sender: TObject);
var
  idx: Integer;
  coll: TSMCollection;
  msg: string;
  i: Integer;
  answer: Boolean;
begin
  idx := SelectedIndex;
  if idx < 0 then
  begin
    NoteStatus('delete: no image selected');
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  answer := ImgDownQuiet;
  if not ImgDownQuiet then
    answer := MessageDlg('Download images',
      'Remove ' + FItems[idx].Name + ' from the list?', mtConfirmation,
      [mbYes, mbNo], 0) = mrYes;
  if answer then
  begin
    if FItems[idx].Member > 0 then
      if LoadColl(coll, msg) then
        try
          if DeleteMedia(coll, mkImage, FItems[idx].Member, msg) then
            NoteStatus('deleted media member ' + IntToStr(FItems[idx].Member))
          else
            NoteStatus('delete media failed: ' + msg);
        finally
          coll.Free;
        end;
    for i := idx to High(FItems) - 1 do
      FItems[i] := FItems[i + 1];
    SetLength(FItems, Length(FItems) - 1);
    SyncList;
    NoteStatus(Format('list now has %d item(s)', [Length(FItems)]));
  end;
  WiredAction(Sender, 'MIDeleteClick');
end;

procedure TImgDown.MIEditNameClick(Sender: TObject);
begin
  if NewName.CanFocus then
  begin
    NewName.SetFocus;
    NewName.SelectAll;
  end;
  NoteStatus('edit the name in the box, then press Enter');
  WiredAction(Sender, 'MIEditNameClick');
end;

procedure TImgDown.MIRenameClick(Sender: TObject);
begin
  NewNameExit(Sender);
  WiredAction(Sender, 'MIRenameClick');
end;

procedure TImgDown.NewNameExit(Sender: TObject);
var
  idx: Integer;
  old, nn, target: string;
begin
  idx := SelectedIndex;
  if (idx < 0) or (Trim(NewName.Text) = '') then
    Exit;
  nn := Trim(NewName.Text);
  if SameText(nn, FItems[idx].Name) then
    Exit;
  old := FItems[idx].Name;
  if FItems[idx].IsLocal and FileExists(FItems[idx].URL) then
  begin
    target := IncludeTrailingPathDelimiter(ExtractFileDir(FItems[idx].URL)) + nn;
    if SameText(ExtractFileName(FItems[idx].URL), nn) then
    begin
      FItems[idx].Name := nn;
      SyncList;
      Exit;
    end;
    if FileExists(target) then
    begin
      NoteStatus('cannot rename: ' + target + ' exists');
      Exit;
    end;
    if RenameFile(FItems[idx].URL, target) then
    begin
      FItems[idx].URL := target;
      FItems[idx].Name := nn;
      NoteStatus('renamed ' + old + ' -> ' + nn);
    end
    else
      NoteStatus('rename failed: ' + FItems[idx].URL);
  end
  else
  begin
    FItems[idx].Name := nn;
    NoteStatus('name set to ' + nn + ' (used when the image is stored)');
  end;
  SyncList;
end;

procedure TImgDown.NewNameKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    NewNameExit(Sender);
    AKey := #0;
  end;
  WiredAction(Sender, 'NewNameKeyPress');
end;

procedure TImgDown.OKBtnClick(Sender: TObject);
begin
  ModalResult := mrOk;
  WiredAction(Sender, 'OKBtnClick');
  Close;
end;

procedure TImgDown.SelectAllClick(Sender: TObject);
var
  i: Integer;
begin
  for i := 0 to High(FItems) do
    FItems[i].Checked := True;
  SyncList;
  for i := 0 to ListBox1.Items.Count - 1 do
    ListBox1.Checked[i] := True;
  Label1.Caption := Format('%d checked', [Length(FItems)]);
  NoteStatus('selected all');
  WiredAction(Sender, 'SelectAllClick');
end;

procedure TImgDown.ViewBtnClick(Sender: TObject);
begin
  ShowItem(SelectedIndex);
  if SelectedIndex >= 0 then
    NoteStatus('viewing ' + FItems[SelectedIndex].Name);
  WiredAction(Sender, 'ViewBtnClick');
end;

initialization
  if GetClass('TImgDown') = nil then
    RegisterClass(TImgDown);

end.

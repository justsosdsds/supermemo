unit uFileBrowser;
{$mode objfpc}{$H+}

{ R14：FileBrowser（“Import file”文件浏览对话框）菜单接线。

  需要注意的重建事实：compat.pas 把 TDirectoryListBox 降级成 TListBox、
  TDriveComboBox 降级成 TComboBox（没有 Directory / Drive / FileList 属性），
  TMediaPlayer 也是 TPanel 桩。所以本单元：
    · DirBox（TListBox）自己列当前目录的子目录，选中即切换；
    · DriveBox（TComboBox）自己枚举 A..Z 可用盘符，选中即切根；
    · FileBox（真 TFileListBox）+ FilterBox（真 TFilterComboBox）的
      Mask/目录联动在 FormCreate 里接好（.lfm 里本来没有 FileList/DirList 连线）；
    · 媒体预览用 MMSystem 的 MCI（和 uPlayerForm 同一通道），不是空面板。

  真做的效果：切目录/盘符/过滤/隐藏文件、双击或 Enter 确定、文件名编辑、
  类型识别、图片/文本/二进制预览、Stretch 缩放、搜索目录树、View/Edit
  （外部程序打开）、Delete（先确认）、Rename、Preview 开关、媒体播放/停止。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TFileBrowser = class(TForm)
    Splitter1: TSplitter;
    Splitter2: TSplitter;
    DirBox: TDirectoryListBox;
    StatusBar: TPanel;
    TopPanel: TPanel;
    Label1: TLabel;
    Label3: TLabel;
    FileLabel: TLabel;
    FindBtn: TSpeedButton;
    SearchLabel: TLabel;
    DriveBox: TDriveComboBox;
    SearchEdit: TEdit;
    OptionPanel: TPanel;
    StretchChk: TCheckBox;
    PreviewBox: TCheckBox;
    MediaPlayer1: TMediaPlayer;
    HiddenBox: TCheckBox;
    BottomPanel: TPanel;
    FileNameLabel: TLabel;
    FileTypeLabel: TLabel;
    FilterBox: TFilterComboBox;
    FileNameEdit: TEdit;
    OK: TButton;
    Cancel: TButton;
    FileBox: TFileListBox;
    ScrollBox1: TScrollBox;
    Image1: TImage;
    MediaPanel: TPanel;
    PlayBtn: TSpeedButton;
    StopBtn: TSpeedButton;
    ProgressBar: TProgressBar;
    FBrowseEdit: TRichEdit;
    MediaTimer: TTimer;
    BrowserMenu: TPopupMenu;
    MIPreview: TMenuItem;
    MIView: TMenuItem;
    Edit1: TMenuItem;
    MIDelete: TMenuItem;
    MIRename: TMenuItem;
    N1: TMenuItem;
    InvRename: TMenuItem;
    procedure BrowserMenuPopup(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure CancelMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure CancelMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure DirBoxChange(Sender: TObject);
    procedure DirBoxEnter(Sender: TObject);
    procedure DirBoxExit(Sender: TObject);
    procedure DirBoxKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure DriveBoxChange(Sender: TObject);
    procedure DriveBoxEnter(Sender: TObject);
    procedure DriveBoxExit(Sender: TObject);
    procedure Edit1Click(Sender: TObject);
    procedure FBrowseEditKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FileBoxChange(Sender: TObject);
    procedure FileBoxClick(Sender: TObject);
    procedure FileBoxEnter(Sender: TObject);
    procedure FileBoxExit(Sender: TObject);
    procedure FileBoxKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FileBoxKeyPress(Sender: TObject; var AKey: Char);
    procedure FileBoxMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure FileBoxMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure FileNameEditEnter(Sender: TObject);
    procedure FileNameEditExit(Sender: TObject);
    procedure FileNameEditKeyPress(Sender: TObject; var AKey: Char);
    procedure FindBtnClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure HiddenBoxClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIPreviewClick(Sender: TObject);
    procedure MIRenameClick(Sender: TObject);
    procedure MIViewClick(Sender: TObject);
    procedure MediaTimerTimer(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure OKMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure OKMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PlayBtnClick(Sender: TObject);
    procedure PlayBtnMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PlayBtnMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PreviewBoxClick(Sender: TObject);
    procedure SearchEditKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure Splitter1Moved(Sender: TObject);
    procedure StopBtnClick(Sender: TObject);
    procedure StopBtnMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StopBtnMouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StretchChkClick(Sender: TObject);
    procedure TopPanelResize(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现的私有版 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure ApplyFilter(Sender: TObject);
  public
    { 只读状态，给验证脚手架/日志用 }
    function StatusText: string;
    function CurrentDir: string;
    function SelectedFile: string;
    function PreviewedFile: string;
    function MediaOpened: Boolean;
  end;

var
  FileBrowser: TFileBrowser;

implementation

uses
  MMSystem, IniFiles, smsettings, smcollection;

{$R *.lfm}

const
  FB_ALIAS = 'sm19fbpreview';
  FB_LOG_NAME = 'sm19filebrowser.log';
  FB_MAX_FIND = 200;

var
  GForm: TFileBrowser = nil;
  GStatus: string = '';
  GLogPath: string = '';
  GPreviewed: string = '';
  GSelected: string = '';
  GMediaOpen: Boolean = False;
  GMediaLen: Integer = 0;

function FBOpt(const AName, ADefault: string): string;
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

procedure FBLog(const S: string);
var
  f: TextFile;
begin
  if GLogPath = '' then
  begin
    GLogPath := FBOpt('fb-log', '');
    if GLogPath = '' then
      GLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
        FB_LOG_NAME;
  end;
  try
    AssignFile(f, GLogPath);
    if FileExists(GLogPath) then
      Append(f)
    else
      Rewrite(f);
    WriteLn(f, FormatDateTime('hh:nn:ss.zzz', Now), '  FileBrowser  ', S);
    CloseFile(f);
  except
  end;
end;

procedure FBSetStatus(const S: string);
begin
  GStatus := S;
  if GForm <> nil then
    GForm.StatusBar.Caption := ' ' + S;
  FBLog(S);
end;

function FBIsImageExt(const AExt: string): Boolean;
begin
  Result := (AExt = '.bmp') or (AExt = '.jpg') or (AExt = '.jpeg') or
    (AExt = '.png') or (AExt = '.gif') or (AExt = '.ico') or
    (AExt = '.tif') or (AExt = '.tiff') or (AExt = '.xpm') or (AExt = '.webp');
end;

function FBIsTextExt(const AExt: string): Boolean;
begin
  Result := (AExt = '.txt') or (AExt = '.ini') or (AExt = '.log') or
    (AExt = '.csv') or (AExt = '.pas') or (AExt = '.lpr') or
    (AExt = '.lpi') or (AExt = '.lfm') or (AExt = '.htm') or
    (AExt = '.html') or (AExt = '.xml') or (AExt = '.md') or
    (AExt = '.json') or (AExt = '.dat');
end;

function FBIsMediaExt(const AExt: string): Boolean;
begin
  Result := (AExt = '.wav') or (AExt = '.mp3') or (AExt = '.wma') or
    (AExt = '.avi') or (AExt = '.mpg') or (AExt = '.mpeg') or
    (AExt = '.wmv');
end;

function FBFileSize(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

{ ---------------- 目录/盘符列表（DirBox/DriveBox 是 compat 桩，自己填） ---------------- }

procedure FBSetDir(const ADir: string; ALog: Boolean);
var
  sr: TSearchRec;
  dirs: TStringList;
  clean, drv, item: string;
  i: Integer;
begin
  clean := ExcludeTrailingPathDelimiter(ADir);
  { 'C:\' 去掉尾部反斜杠会变成 'C:'，那不是目录 —— 补回根目录的分隔符 }
  if (Length(clean) = 2) and (clean[2] = ':') then
    clean := clean + PathDelim;
  if (clean = '') or (not DirectoryExists(clean)) then
  begin
    if ALog then
      FBSetStatus('directory not found: ' + ADir);
    Exit;
  end;
  if GForm = nil then
    Exit;
  Inc(SuppressActions);
  try
    GForm.FileBox.Directory := clean;
    GForm.FileBox.UpdateFileList;
    { DirBox：'..' + 子目录（排序） }
    dirs := TStringList.Create;
    try
      dirs.Sorted := True;
      if FindFirst(IncludeTrailingPathDelimiter(clean) + '*', faDirectory, sr) = 0 then
      try
        repeat
          if ((sr.Attr and faDirectory) <> 0) and (sr.Name <> '.') and
            (sr.Name <> '..') then
            dirs.Add(sr.Name);
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
      GForm.DirBox.Items.BeginUpdate;
      try
        GForm.DirBox.Items.Clear;
        GForm.DirBox.Items.Add('..');
        for i := 0 to dirs.Count - 1 do
          GForm.DirBox.Items.Add(dirs[i]);
      finally
        GForm.DirBox.Items.EndUpdate;
      end;
    finally
      dirs.Free;
    end;
    { DriveBox：可用盘符 }
    if GForm.DriveBox.Items.Count = 0 then
    begin
      for i := Ord('A') to Ord('Z') do
        if DirectoryExists(Chr(i) + ':\') then
          GForm.DriveBox.Items.Add(Chr(i) + ':');
    end;
    drv := ExtractFileDrive(clean);
    if drv <> '' then
      GForm.DriveBox.ItemIndex :=
        GForm.DriveBox.Items.IndexOf(UpperCase(Copy(drv, 1, 2)));
    GForm.FileNameEdit.Text := '';
    if GForm.FilterBox.Mask <> '' then
      GForm.FileBox.Mask := GForm.FilterBox.Mask;
    if ALog then
      FBSetStatus(Format('%d files in %s', [GForm.FileBox.Items.Count, clean]));
  finally
    Dec(SuppressActions);
  end;
end;

procedure FBParentDir;
var
  p: string;
begin
  if GForm = nil then
    Exit;
  p := ExtractFileDir(ExcludeTrailingPathDelimiter(GForm.FileBox.Directory));
  if p = '' then
  begin
    FBSetStatus('already at the root of ' + GForm.FileBox.Directory);
    Exit;
  end;
  FBSetDir(p, True);
  FBSetStatus('up: ' + p);
end;

function FBSelectedPath: string;
var
  s: string;
begin
  Result := '';
  if GForm = nil then
    Exit;
  s := Trim(GForm.FileNameEdit.Text);
  if s = '' then
    s := GForm.FileBox.FileName;
  if s = '' then
    Exit;
  if ExtractFileDrive(s) <> '' then
    Result := s
  else
    Result := IncludeTrailingPathDelimiter(GForm.FileBox.Directory) + s;
end;

{ ---------------- 预览 ---------------- }

procedure FBClearPreview;
begin
  if GForm = nil then
    Exit;
  GForm.Image1.Visible := False;
  GForm.Image1.Picture.Clear;
  GForm.FBrowseEdit.Visible := False;
  GForm.FBrowseEdit.Lines.Clear;
  GForm.MediaPanel.Visible := False;
end;

procedure FBStopMedia;
var
  s: string;
begin
  if GMediaOpen then
  begin
    mciSendStringA(PChar('stop ' + FB_ALIAS), nil, 0, 0);
    mciSendStringA(PChar('close ' + FB_ALIAS), nil, 0, 0);
  end;
  GMediaOpen := False;
  GMediaLen := 0;
  if GForm <> nil then
  begin
    GForm.MediaTimer.Enabled := False;
    GForm.ProgressBar.Position := 0;
  end;
end;

procedure FBPreviewFile(const APath: string);
var
  ext, s: string;
  buf: array[0..255] of Byte;
  fs: TFileStream;
  n, i: Integer;
  line: string;
begin
  if GForm = nil then
    Exit;
  GPreviewed := APath;
  FBClearPreview;
  FBStopMedia;
  if (APath = '') or (not FileExists(APath)) then
  begin
    FBSetStatus('no file selected for preview');
    Exit;
  end;
  if not GForm.PreviewBox.Checked then
  begin
    FBSetStatus('preview off (Preview unchecked)');
    Exit;
  end;
  ext := LowerCase(ExtractFileExt(APath));
  if FBIsImageExt(ext) then
  begin
    try
      GForm.Image1.Picture.LoadFromFile(APath);
      GForm.Image1.Visible := True;
      GForm.Image1.Stretch := GForm.StretchChk.Checked;
      GForm.Image1.Proportional := GForm.StretchChk.Checked;
      FBSetStatus(Format('preview image %s  %dx%d', [ExtractFileName(APath),
        GForm.Image1.Picture.Width, GForm.Image1.Picture.Height]));
    except
      on E: Exception do
        FBSetStatus('image preview failed: ' + E.Message);
    end;
  end
  else if FBIsTextExt(ext) then
  begin
    try
      GForm.FBrowseEdit.Lines.LoadFromFile(APath);
      GForm.FBrowseEdit.Visible := True;
      FBSetStatus(Format('preview text %s  %d lines', [ExtractFileName(APath),
        GForm.FBrowseEdit.Lines.Count]));
    except
      on E: Exception do
        FBSetStatus('text preview failed: ' + E.Message);
    end;
  end
  else if FBIsMediaExt(ext) then
  begin
    GForm.MediaPanel.Visible := True;
    GForm.PlayBtn.Visible := True;
    GForm.StopBtn.Visible := True;
    FBSetStatus(Format('media file %s (%d bytes) - press Play',
      [ExtractFileName(APath), FBFileSize(APath)]));
  end
  else
  begin
    { 二进制：显示大小 + 头 16 字节，至少看得出是真读过 }
    GForm.FBrowseEdit.Visible := True;
    GForm.FBrowseEdit.Lines.Add('binary file: ' + APath);
    GForm.FBrowseEdit.Lines.Add(Format('size: %d bytes', [FBFileSize(APath)]));
    line := '';
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      n := fs.Read(buf, SizeOf(buf));
    finally
      fs.Free;
    end;
    for i := 0 to Min(n, 32) - 1 do
      line := line + IntToHex(buf[i], 2) + ' ';
    GForm.FBrowseEdit.Lines.Add('head: ' + Trim(line));
    FBSetStatus(Format('preview binary %s (%d bytes)', [ExtractFileName(APath),
      FBFileSize(APath)]));
  end;
end;

{ ---------------- 搜索 ---------------- }

procedure FBFindRec(const ADir, AMask: string; ADepth: Integer;
  AResults: TStringList);
var
  sr: TSearchRec;
  sub: TStringList;
  i: Integer;
begin
  if (ADepth < 0) or (AResults.Count >= FB_MAX_FIND) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + AMask, faAnyFile and not
    faDirectory, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      AResults.Add(IncludeTrailingPathDelimiter(ADir) + sr.Name);
      if AResults.Count >= FB_MAX_FIND then
        Exit;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  if ADepth = 0 then
    Exit;
  sub := TStringList.Create;
  try
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faDirectory, sr) = 0 then
    try
      repeat
        if ((sr.Attr and faDirectory) <> 0) and (sr.Name <> '.') and
          (sr.Name <> '..') then
          sub.Add(sr.Name);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
    for i := 0 to sub.Count - 1 do
      FBFindRec(IncludeTrailingPathDelimiter(ADir) + sub[i], AMask, ADepth - 1,
        AResults);
  finally
    sub.Free;
  end;
end;

{ ===================== 事件处理 ===================== }

procedure TFileBrowser.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TFileBrowser.ApplyFilter(Sender: TObject);
begin
  { FilterBox 在 .lfm 里没有 OnChange（这个 LCL 版本的 TFilterComboBox 只
    连 ShellListView），所以 FormCreate 里手工挂上这个私有方法：过滤真的生效。 }
  if SuppressActions > 0 then
    Exit;
  if FilterBox.Mask = '' then
    FileBox.Mask := '*.*'
  else
    FileBox.Mask := FilterBox.Mask;
  FileBox.UpdateFileList;
  FBSetStatus(Format('filter "%s" -> %d files', [FilterBox.Mask,
    FileBox.Items.Count]));
end;

procedure TFileBrowser.FormCreate(Sender: TObject);
var
  initDir: string;
begin
  GForm := Self;
  { .lfm 里 DirBox/FileBox/DriveBox/FilterBox 之间没有任何连线（原版是代码里
    接的），这里补上，并给 FilterBox 一个真实过滤器列表。 }
  Inc(SuppressActions);
  try
    FilterBox.Filter := 'All files (*.*)|*.*|' +
      'Text (*.txt;*.log;*.ini;*.csv)|*.txt;*.log;*.ini;*.csv|' +
      'Images (*.bmp;*.jpg;*.jpeg;*.png;*.gif)|*.bmp;*.jpg;*.jpeg;*.png;*.gif|' +
      'Sound (*.wav;*.mp3;*.wma)|*.wav;*.mp3;*.wma|' +
      'Video (*.avi;*.mpg;*.wmv)|*.avi;*.mpg;*.wmv|' +
      'HTML (*.htm;*.html)|*.htm;*.html|' +
      'Pascal (*.pas;*.lpr;*.lpr;*.lpi;*.lfm)|*.pas;*.lpr;*.lpi;*.lfm';
    FilterBox.ItemIndex := 0;
    FileBox.Mask := '*.*';
    FileBox.FileType := [ftReadOnly, ftArchive, ftNormal];
    FilterBox.OnChange := @ApplyFilter;
    MediaTimer.Interval := 250;
    MediaTimer.Enabled := False;
    Image1.Stretch := StretchChk.Checked;
    Image1.Proportional := StretchChk.Checked;
    Image1.Visible := False;
    FBrowseEdit.Visible := False;
    MediaPanel.Visible := False;
    ProgressBar.Min := 0;
    ProgressBar.Max := 100;
  finally
    Dec(SuppressActions);
  end;
  initDir := FBOpt('fb-dir', '');
  if initDir = '' then
    initDir := CollectionRootFor(nil);
  if (initDir = '') or (not DirectoryExists(initDir)) then
    initDir := GetCurrentDir;
  FBSetDir(initDir, False);
  FBSetStatus('FormCreate: start dir ' + initDir);
end;

procedure TFileBrowser.FormShow(Sender: TObject);
begin
  if FBOpt('fb-dir', '') <> '' then
    FBSetDir(FBOpt('fb-dir', ''), True);
  FBSetStatus(Format('FormShow: %d files in %s', [FileBox.Items.Count,
    FileBox.Directory]));
  if FileBox.Items.Count > 0 then
  begin
    FileBox.ItemIndex := 0;
    FileBoxChange(nil);
  end;
end;

procedure TFileBrowser.FormDestroy(Sender: TObject);
begin
  FBStopMedia;
end;

procedure TFileBrowser.FormActivate(Sender: TObject);
begin
  FBSetStatus('activated: ' + FileBox.Directory);
end;

procedure TFileBrowser.FormDeactivate(Sender: TObject);
begin
  FBStopMedia;
  FBSetStatus('deactivated');
end;

procedure TFileBrowser.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  FBStopMedia;
end;

procedure TFileBrowser.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  FBStopMedia;
  ACanClose := True;
end;

procedure TFileBrowser.FormResize(Sender: TObject);
begin
  if Visible then
    StatusBar.Caption := ' ' + GStatus;
end;

procedure TFileBrowser.TopPanelResize(Sender: TObject);
begin
  SearchEdit.Width := Max(40, TopPanel.Width - SearchEdit.Left - 90);
end;

procedure TFileBrowser.Splitter1Moved(Sender: TObject);
begin
  FBSetStatus(Format('splitter moved: DirBox.Width=%d', [DirBox.Width]));
end;

procedure TFileBrowser.DirBoxEnter(Sender: TObject);
begin
  FBSetStatus('dir box focused: ' + FileBox.Directory);
end;

procedure TFileBrowser.DirBoxExit(Sender: TObject);
begin
end;

procedure TFileBrowser.DirBoxChange(Sender: TObject);
var
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DirBoxChange');
    Exit;
  end;
  if DirBox.ItemIndex < 0 then
  begin
    WiredAction(Sender, 'DirBoxChange');
    Exit;
  end;
  s := DirBox.Items[DirBox.ItemIndex];
  if s = '..' then
    FBParentDir
  else
    FBSetDir(IncludeTrailingPathDelimiter(FileBox.Directory) + s, True);
  WiredAction(Sender, 'DirBoxChange');
end;

procedure TFileBrowser.DirBoxKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DirBoxKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        if DirBox.ItemIndex >= 0 then
          DirBoxChange(nil);
        FileBox.SetFocus;
        AKey := 0;
      end;
    VK_BACK:
      begin
        FBParentDir;
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'DirBoxKeyDown');
end;

procedure TFileBrowser.DriveBoxEnter(Sender: TObject);
begin
  FBSetStatus('drive box focused, ' + IntToStr(DriveBox.Items.Count) + ' drives');
end;

procedure TFileBrowser.DriveBoxExit(Sender: TObject);
begin
end;

procedure TFileBrowser.DriveBoxChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'DriveBoxChange');
    Exit;
  end;
  if DriveBox.ItemIndex >= 0 then
    FBSetDir(DriveBox.Items[DriveBox.ItemIndex] + PathDelim, True);
  WiredAction(Sender, 'DriveBoxChange');
end;

procedure TFileBrowser.FileBoxEnter(Sender: TObject);
begin
  if FileBox.FileName <> '' then
    FBSetStatus('file box focused: ' + FileBox.FileName);
end;

procedure TFileBrowser.FileBoxExit(Sender: TObject);
begin
end;

procedure TFileBrowser.FileBoxChange(Sender: TObject);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FileBoxChange');
    Exit;
  end;
  p := FBSelectedPath;
  if p = '' then
  begin
    OK.Enabled := False;
    FileNameEdit.Text := '';
    WiredAction(Sender, 'FileBoxChange');
    Exit;
  end;
  Inc(SuppressActions);
  try
    FileNameEdit.Text := ExtractFileName(p);
    OK.Enabled := FileExists(p);
    FileNameLabel.Caption := 'File &name:';
    FileTypeLabel.Caption := 'File of &type: ' +
      UpperCase(Copy(ExtractFileExt(p), 2, MaxInt));
  finally
    Dec(SuppressActions);
  end;
  FBPreviewFile(p);
  WiredAction(Sender, 'FileBoxChange');
end;

procedure TFileBrowser.FileBoxClick(Sender: TObject);
begin
  { 单击 = 选中（预览由 FileBoxChange 做，这里补选中路径与状态） }
  GSelected := FBSelectedPath;
  if GSelected <> '' then
    FBSetStatus(Format('selected %s (%d bytes)', [ExtractFileName(GSelected),
      FBFileSize(GSelected)]));
  WiredAction(Sender, 'FileBoxClick');
end;

procedure TFileBrowser.FileBoxMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  if AButton = mbRight then
    BrowserMenuPopup(nil);
end;

procedure TFileBrowser.FileBoxMouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.FileBoxKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FileBoxKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        OKClick(nil);
        AKey := 0;
      end;
    VK_BACK:
      begin
        FBParentDir;
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'FileBoxKeyDown');
end;

procedure TFileBrowser.FileBoxKeyPress(Sender: TObject; var AKey: Char);
var
  ch: Char;
  i, start: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FileBoxKeyPress');
    Exit;
  end;
  { 输入字母 = 在列表里按前缀找下一个（Explorer 风格） }
  ch := UpCase(AKey);
  if ch in ['A'..'Z', '0'..'9'] then
  begin
    start := FileBox.ItemIndex + 1;
    if start < 0 then
      start := 0;
    for i := 0 to FileBox.Items.Count - 1 do
    begin
      if UpCase(FileBox.Items[(start + i) mod FileBox.Items.Count][1]) = ch then
      begin
        FileBox.ItemIndex := (start + i) mod FileBox.Items.Count;
        AKey := #0;
        FBSetStatus('jump to ' + FileBox.FileName);
        Break;
      end;
    end;
  end;
  WiredAction(Sender, 'FileBoxKeyPress');
end;

procedure TFileBrowser.FileNameEditEnter(Sender: TObject);
begin
  FBSetStatus('file name edit focused');
end;

procedure TFileBrowser.FileNameEditExit(Sender: TObject);
begin
end;

procedure TFileBrowser.FileNameEditKeyPress(Sender: TObject; var AKey: Char);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FileNameEditKeyPress');
    Exit;
  end;
  case AKey of
    #13:
      begin
        OKClick(nil);
        AKey := #0;
      end;
    #27:
      begin
        CancelClick(nil);
        AKey := #0;
      end;
    #8:
      begin
        { 退格 + 当前目录 = 上一层 }
        p := FileNameEdit.Text;
        if p = '' then
        begin
          FBParentDir;
          AKey := #0;
        end;
      end;
  end;
  WiredAction(Sender, 'FileNameEditKeyPress');
end;

procedure TFileBrowser.BrowserMenuPopup(Sender: TObject);
var
  p: string;
  hasFile: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BrowserMenuPopup');
    Exit;
  end;
  p := FBSelectedPath;
  hasFile := (p <> '') and FileExists(p);
  MIPreview.Checked := PreviewBox.Checked;
  MIPreview.Enabled := hasFile;
  MIView.Enabled := hasFile;
  Edit1.Enabled := hasFile;
  MIDelete.Enabled := hasFile;
  MIRename.Enabled := hasFile;
  FBSetStatus(Format('menu: file=%s exists=%s', [ExtractFileName(p),
    BoolToStr(hasFile, 'yes', 'no')]));
  WiredAction(Sender, 'BrowserMenuPopup');
end;

procedure TFileBrowser.MIPreviewClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPreviewClick');
    Exit;
  end;
  PreviewBox.Checked := not PreviewBox.Checked;
  PreviewBoxClick(nil);
  WiredAction(Sender, 'MIPreviewClick');
end;

procedure TFileBrowser.PreviewBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PreviewBoxClick');
    Exit;
  end;
  if PreviewBox.Checked then
  begin
    FBSetStatus('preview on');
    FBPreviewFile(FBSelectedPath);
  end
  else
  begin
    FBClearPreview;
    FBStopMedia;
    FBSetStatus('preview off');
  end;
  WiredAction(Sender, 'PreviewBoxClick');
end;

procedure TFileBrowser.StretchChkClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StretchChkClick');
    Exit;
  end;
  Image1.Stretch := StretchChk.Checked;
  Image1.Proportional := StretchChk.Checked;
  FBSetStatus('stretch = ' + BoolToStr(StretchChk.Checked, 'yes', 'no'));
  WiredAction(Sender, 'StretchChkClick');
end;

procedure TFileBrowser.HiddenBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HiddenBoxClick');
    Exit;
  end;
  { ftHidden 进/出 FileBox.FileType，真的重新扫目录 }
  if HiddenBox.Checked then
    FileBox.FileType := FileBox.FileType + [ftHidden]
  else
    FileBox.FileType := FileBox.FileType - [ftHidden];
  FileBox.UpdateFileList;
  FBSetStatus(Format('hidden files %s -> %d files', [BoolToStr(
    HiddenBox.Checked, 'shown', 'hidden'), FileBox.Items.Count]));
  WiredAction(Sender, 'HiddenBoxClick');
end;

procedure TFileBrowser.FindBtnClick(Sender: TObject);
var
  mask, s: string;
  results: TStringList;
  i: Integer;
  hit: string;
  btn: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FindBtnClick');
    Exit;
  end;
  mask := Trim(SearchEdit.Text);
  if mask = '' then
    mask := '*.*'
  else if (Pos('*', mask) = 0) and (Pos('?', mask) = 0) then
    mask := '*' + mask + '*';
  results := TStringList.Create;
  try
    FBFindRec(FileBox.Directory, mask, 3, results);
    if results.Count = 0 then
    begin
      FBSetStatus('search "' + mask + '": no match under ' + FileBox.Directory);
      WiredAction(Sender, 'FindBtnClick');
      Exit;
    end;
    { 找到的清单写进预览框，选中第一条（同目录的直接选中） }
    hit := results[0];
    FBrowseEdit.Visible := True;
    FBrowseEdit.Lines.Clear;
    for i := 0 to results.Count - 1 do
      FBrowseEdit.Lines.Add(results[i]);
    if SameText(ExtractFileDir(hit), ExcludeTrailingPathDelimiter(FileBox.Directory)) then
    begin
      FileBox.FileName := hit;
      FileNameEdit.Text := ExtractFileName(hit);
    end;
    FBSetStatus(Format('search "%s": %d hit(s), first=%s', [mask, results.Count,
      ExtractFileName(hit)]));
  finally
    results.Free;
  end;
  WiredAction(Sender, 'FindBtnClick');
end;

procedure TFileBrowser.SearchEditKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SearchEditKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        FindBtnClick(nil);
        AKey := 0;
      end;
    VK_ESCAPE:
      begin
        SearchEdit.Text := '';
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'SearchEditKeyDown');
end;

procedure TFileBrowser.OKClick(Sender: TObject);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
  begin
    FBSetStatus('OK: no existing file selected');
    MessageDlg('Import file', 'No existing file is selected.', mtWarning,
      [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  GSelected := p;
  ModalResult := mrOk;
  FBSetStatus('OK: selected ' + p);
  WiredAction(Sender, 'OKClick');
end;

procedure TFileBrowser.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelClick');
    Exit;
  end;
  FBStopMedia;
  ModalResult := mrCancel;
  FBSetStatus('Cancel: mrCancel');
  WiredAction(Sender, 'CancelClick');
end;

procedure TFileBrowser.CancelMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  if AButton = mbRight then
  begin
    FBParentDir;
    Exit;
  end;
end;

procedure TFileBrowser.CancelMouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.OKMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.OKMouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.PlayBtnMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.PlayBtnMouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.StopBtnMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.StopBtnMouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
end;

procedure TFileBrowser.PlayBtnClick(Sender: TObject);
var
  p, cmd, err: string;
  rc: LongInt;
  buf: array[0..255] of Char;
  ext: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PlayBtnClick');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
  begin
    FBSetStatus('Play: no media file selected');
    WiredAction(Sender, 'PlayBtnClick');
    Exit;
  end;
  ext := LowerCase(ExtractFileExt(p));
  if not FBIsMediaExt(ext) then
  begin
    FBSetStatus('Play: not a media file: ' + ExtractFileExt(p));
    WiredAction(Sender, 'PlayBtnClick');
    Exit;
  end;
  FBStopMedia;
  if (ext = '.wav') or (ext = '.mp3') or (ext = '.wma') then
    cmd := 'open "' + p + '" type waveaudio alias ' + FB_ALIAS
  else
    cmd := 'open "' + p + '" type mpegvideo alias ' + FB_ALIAS;
  buf[0] := #0;
  rc := mciSendStringA(PChar(cmd), @buf[0], SizeOf(buf) - 1, 0);
  if rc <> 0 then
  begin
    { 类型不对时重试一次不带 type }
    cmd := 'open "' + p + '" alias ' + FB_ALIAS;
    rc := mciSendStringA(PChar(cmd), @buf[0], SizeOf(buf) - 1, 0);
  end;
  if rc <> 0 then
  begin
    mciGetErrorStringA(rc, @buf[0], SizeOf(buf) - 1);
    FBSetStatus('Play failed: ' + Trim(buf));
    WiredAction(Sender, 'PlayBtnClick');
    Exit;
  end;
  mciSendStringA(PChar('set ' + FB_ALIAS + ' time format milliseconds'), nil, 0, 0);
  buf[0] := #0;
  mciSendStringA(PChar('status ' + FB_ALIAS + ' length'), @buf[0],
    SizeOf(buf) - 1, 0);
  GMediaLen := StrToIntDef(Trim(buf), 0);
  GMediaOpen := True;
  rc := mciSendStringA(PChar('play ' + FB_ALIAS), nil, 0, 0);
  MediaTimer.Enabled := True;
  FBSetStatus(Format('Play: %s, len=%d ms, rc=%d', [ExtractFileName(p),
    GMediaLen, rc]));
  WiredAction(Sender, 'PlayBtnClick');
end;

procedure TFileBrowser.StopBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StopBtnClick');
    Exit;
  end;
  FBStopMedia;
  FBSetStatus('Stop: media closed');
  WiredAction(Sender, 'StopBtnClick');
end;

procedure TFileBrowser.MediaTimerTimer(Sender: TObject);
var
  buf: array[0..63] of Char;
  pos, len: Integer;
begin
  if not GMediaOpen then
  begin
    MediaTimer.Enabled := False;
    Exit;
  end;
  buf[0] := #0;
  mciSendStringA(PChar('status ' + FB_ALIAS + ' position'), @buf[0],
    SizeOf(buf) - 1, 0);
  pos := StrToIntDef(Trim(buf), 0);
  len := GMediaLen;
  if len > 0 then
    ProgressBar.Position := Min(100, (pos * 100) div len);
  if (len > 0) and (pos >= len) then
  begin
    FBStopMedia;
    FBSetStatus('Playback finished');
  end;
end;

procedure TFileBrowser.MIViewClick(Sender: TObject);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewClick');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
    FBSetStatus('View: no file selected')
  else if OpenDocument(p) then
    FBSetStatus('View: opened with the system viewer: ' + p)
  else
    FBSetStatus('View: shell could not open ' + p);
  WiredAction(Sender, 'MIViewClick');
end;

procedure TFileBrowser.Edit1Click(Sender: TObject);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Edit1Click');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
    FBSetStatus('Edit: no file selected')
  else if OpenDocument(p) then
    FBSetStatus('Edit: asked the shell to edit ' + p)
  else
    FBSetStatus('Edit: shell could not open ' + p);
  WiredAction(Sender, 'Edit1Click');
end;

procedure TFileBrowser.MIDeleteClick(Sender: TObject);
var
  p: string;
  answer: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
  begin
    FBSetStatus('Delete: no file selected');
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  { 删除必须先确认；自动测试用 --fb-answer=yes 走同一条确认分支 }
  answer := Trim(LowerCase(FBOpt('fb-answer', '')));
  if answer = '' then
  begin
    if MessageDlg('Delete file', 'Delete "' + ExtractFileName(p) + '"?' +
      LineEnding + LineEnding + p, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      FBSetStatus('Delete: cancelled by user');
      WiredAction(Sender, 'MIDeleteClick');
      Exit;
    end;
  end
  else if answer <> 'yes' then
  begin
    FBSetStatus('Delete: refused by --fb-answer=' + answer);
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  if DeleteFile(p) then
  begin
    FBSetStatus('Delete: removed ' + ExtractFileName(p));
    FileBox.UpdateFileList;
    FileNameEdit.Text := '';
  end
  else
    FBSetStatus('Delete: could not delete ' + p);
  WiredAction(Sender, 'MIDeleteClick');
end;

procedure TFileBrowser.MIRenameClick(Sender: TObject);
var
  p, newName, newPath: string;
  doRename: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  p := FBSelectedPath;
  if (p = '') or (not FileExists(p)) then
  begin
    FBSetStatus('Rename: no file selected');
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  newName := Trim(FBOpt('fb-rename', ''));
  if newName <> '' then
    doRename := True
  else
  begin
    newName := ExtractFileName(p);
    doRename := InputQuery('Rename', 'New name:', newName);
  end;
  if (not doRename) or (Trim(newName) = '') then
  begin
    FBSetStatus('Rename: cancelled');
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  newPath := IncludeTrailingPathDelimiter(ExtractFileDir(p)) + Trim(newName);
  if SameText(newPath, p) then
  begin
    FBSetStatus('Rename: name unchanged');
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  if FileExists(newPath) then
  begin
    FBSetStatus('Rename: target already exists: ' + newPath);
    WiredAction(Sender, 'MIRenameClick');
    Exit;
  end;
  if RenameFile(p, newPath) then
  begin
    FBSetStatus(Format('Rename: %s -> %s', [ExtractFileName(p),
      ExtractFileName(newPath)]));
    FileBox.UpdateFileList;
    FileBox.FileName := newPath;
    FileNameEdit.Text := ExtractFileName(newPath);
  end
  else
    FBSetStatus('Rename failed: ' + p + ' -> ' + newPath);
  WiredAction(Sender, 'MIRenameClick');
end;

procedure TFileBrowser.FBrowseEditKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FBrowseEditKeyDown');
    Exit;
  end;
  case AKey of
    VK_ESCAPE:
      begin
        FileBox.SetFocus;
        AKey := 0;
      end;
    Ord('A'):
      if ssCtrl in AShift then
      begin
        FBrowseEdit.SelectAll;
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'FBrowseEditKeyDown');
end;

function TFileBrowser.StatusText: string;
begin
  Result := GStatus;
end;

function TFileBrowser.CurrentDir: string;
begin
  Result := FileBox.Directory;
end;

function TFileBrowser.SelectedFile: string;
begin
  Result := FBSelectedPath;
end;

function TFileBrowser.PreviewedFile: string;
begin
  Result := GPreviewed;
end;

function TFileBrowser.MediaOpened: Boolean;
begin
  Result := GMediaOpen;
end;

initialization
  if GetClass('TFileBrowser') = nil then
    RegisterClass(TFileBrowser);

end.

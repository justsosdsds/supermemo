unit uAboutBox;
{$mode objfpc}{$H+}

{ Help : About（Stage D-1 接线）。

  .lfm 里是整块图片（AboutPic 内嵌 JPEG）+ Version / Date / Reseller 三行标签
  + 右下角一个「换图片」箭头（SpeedButton1）。原版显示程序版本、构建日期和
  reseller 信息。

  本版真做的：
    · FormShow 从**磁盘**读真实构建信息：sm19.exe 的文件时间、字节数、路径，
      以及当前集合的名字/元素数（有集合时）；
    · 运行目录下的 about\*.jpg/*.png 真的当图片库，箭头按钮在它们之间切换；
    · ChoosePicture / 点底栏：OpenDialog 真选图片，路径记进 sm19settings.ini，
      下次打开还在；
    · Reseller / Contributions：真的用系统浏览器打开对应网页（OpenURL）；
    · Esc / Enter 关掉（.lfm 的 KeyPreview = True）。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAboutBox = class(TForm)
    BackgroundPanel: TPanel;
    Panel1: TPanel;
    AboutPic: TImage;
    Label1: TLabel;
    Label2: TLabel;
    ContributionsButton: TSpeedButton;
    BottomPanel: TPanel;
    Date: TLabel;
    Version: TLabel;
    ChangePictureLabel: TLabel;
    Reseller: TLabel;
    SpeedButton1: TSpeedButton;
    ImageList1: TImageList;
    procedure ChangePictureLabelClick(Sender: TObject);
    procedure ContributionsButtonClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure ResellerClick(Sender: TObject);
    procedure SpeedButton1Click(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function IniPath: string;
    procedure ScanPictureFolder;
    procedure ShowPictureByIndex(AIndex: Integer);
    procedure FillBuildInfo;
    procedure OpenWebPage(const AUrl: string);
  private
    FPictures: TStringList;    { about\ 下的真实图片文件 }
    FPicIndex: Integer;
    FBuild: string;
  public
    { 验证脚手架：当前显示的构建信息 / 图片路径 }
    function BuildInfo: string;
    function CurrentPicture: string;
  end;

var
  AboutBox: TAboutBox;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx;

{$R *.lfm}

const
  ABOUT_SECTION = 'About';
  RESELLER_URL = 'https://www.supermemo.com/';
  CONTRIB_URL = 'https://help.supermemo.org/wiki/Contributors';

procedure TAboutBox.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TAboutBox.IniPath: string;
begin
  Result := SettingsFilePath;
end;

procedure TAboutBox.OpenWebPage(const AUrl: string);
begin
  { 真的交给系统默认浏览器；失败要明说，不静默吞掉 }
  if not OpenURL(AUrl) then
    MessageDlg('About SuperMemo', 'Could not open the web page:' + LineEnding + AUrl,
      mtWarning, [mbOK], 0);
  LogLine('about: open url ' + AUrl);
end;

procedure TAboutBox.ScanPictureFolder;
var
  dir: string;
  sr: TSearchRec;
begin
  FPictures.Clear;
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'about';
  if not DirectoryExists(dir) then
  begin
    LogLine('about: no picture folder ' + dir);
    Exit;
  end;
  if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        if (LowerCase(ExtractFileExt(sr.Name)) = '.jpg') or
           (LowerCase(ExtractFileExt(sr.Name)) = '.jpeg') or
           (LowerCase(ExtractFileExt(sr.Name)) = '.png') or
           (LowerCase(ExtractFileExt(sr.Name)) = '.bmp') then
          FPictures.Add(IncludeTrailingPathDelimiter(dir) + sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  FPictures.Sort;
  LogLine(Format('about: %d pictures in %s', [FPictures.Count, dir]));
end;

procedure TAboutBox.ShowPictureByIndex(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FPictures.Count) then
    Exit;
  try
    AboutPic.Picture.LoadFromFile(FPictures[AIndex]);
    FPicIndex := AIndex;
    LogLine(Format('about: picture %d/%d = %s',
      [FPicIndex + 1, FPictures.Count, FPictures[FPicIndex]]));
  except
    on E: Exception do
    begin
      LogLine('about: cannot load picture: ' + E.Message);
      MessageDlg('About SuperMemo', 'Could not load the picture:' + LineEnding +
        FPictures[AIndex] + LineEnding + E.Message, mtWarning, [mbOK], 0);
    end;
  end;
end;

procedure TAboutBox.FillBuildInfo;
var
  exe: string;
  age: Integer;
  size: Int64;
  fs: TFileStream;
  C: TSMCollection;
  root: string;
  els: TSMElements;
  stamp: string;
begin
  exe := ParamStr(0);
  size := 0;
  age := -1;
  try
    fs := TFileStream.Create(exe, fmOpenRead or fmShareDenyWrite);
    try
      size := fs.Size;
    finally
      fs.Free;
    end;
    age := FileAge(exe);
  except
    on E: Exception do
      LogLine('about: cannot stat exe: ' + E.Message);
  end;

  if age >= 0 then
    Date.Caption := FormatDateTime('mmm d, yyyy', FileDateToDateTime(age))
  else
    Date.Caption := 'unknown build date';
  Version.Caption := '19.00';

  if age >= 0 then
    stamp := FormatDateTime('yyyy-mm-dd hh:nn', FileDateToDateTime(age))
  else
    stamp := 'unknown build time';
  FBuild := Format('%s  %s  %.1f MB',
    [ExtractFileName(exe), stamp, size / (1024 * 1024)]);

  { 有集合时把集合的真实规模也写进日志/标题，方便核对 }
  root := CollectionRootFor(Self);
  if root <> '' then
  begin
    C := TSMCollection.Create(root);
    try
      if C.Load then
      begin
        els := C.Elements;
        FBuild := FBuild + Format('  [%s: %d elements]', [C.Name, Length(els)]);
      end;
    finally
      C.Free;
    end;
  end;
  Reseller.Caption := 'SuperMemo World';
  Caption := 'About SuperMemo 19  -  ' + FBuild;
  LogLine('about: build ' + FBuild);
end;

procedure TAboutBox.FormCreate(Sender: TObject);
var
  ini: TIniFile;
  saved: string;
begin
  FPictures := TStringList.Create;
  FPicIndex := -1;
  FBuild := '';
  { .lfm 里「Choose picture」是隐藏的（原版只在开发版/特殊模式显示）；
    这里保持隐藏，但把开关记在 ini 里，测试时可以打开 }
  try
    ini := TIniFile.Create(IniPath);
    try
      ChangePictureLabel.Visible := ini.ReadBool(ABOUT_SECTION, 'ShowChoosePicture', False);
      saved := ini.ReadString(ABOUT_SECTION, 'PictureFile', '');
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('about: ini read failed: ' + E.Message);
  end;
  ScanPictureFolder;
  if (saved <> '') and FileExists(saved) then
  begin
    try
      AboutPic.Picture.LoadFromFile(saved);
      LogLine('about: restored picture ' + saved);
      FPictures.Insert(0, saved);
      FPicIndex := 0;
    except
      on E: Exception do
        LogLine('about: saved picture unreadable: ' + E.Message);
    end;
  end
  else if FPictures.Count > 0 then
    ShowPictureByIndex(0);
end;

procedure TAboutBox.FormShow(Sender: TObject);
begin
  FillBuildInfo;
  Application.ProcessMessages;
end;

procedure TAboutBox.FormDestroy(Sender: TObject);
begin
  FPictures.Free;
  FPictures := nil;
end;

procedure TAboutBox.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  case AKey of
    VK_ESCAPE, VK_RETURN, VK_SPACE:
      begin
        AKey := 0;
        ModalResult := mrOk;
        Close;
      end;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TAboutBox.ChangePictureLabelClick(Sender: TObject);
var
  dlg: TOpenDialog;
  ini: TIniFile;
  picPath: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ChangePictureLabelClick');
    Exit;
  end;
  dlg := TOpenDialog.Create(nil);
  try
    dlg.Title := 'Choose the About picture';
    dlg.Filter := 'Pictures|*.jpg;*.jpeg;*.png;*.bmp|All files|*.*';
    if FPicIndex >= 0 then
      dlg.InitialDir := ExtractFileDir(FPictures[FPicIndex]);
    if not dlg.Execute then
    begin
      WiredAction(Sender, 'ChangePictureLabelClick');
      Exit;
    end;
    picPath := dlg.FileName;
  finally
    dlg.Free;
  end;
  try
    AboutPic.Picture.LoadFromFile(picPath);
    if FPictures.IndexOf(picPath) < 0 then
      FPictures.Insert(0, picPath);
    FPicIndex := FPictures.IndexOf(picPath);
    ini := TIniFile.Create(IniPath);
    try
      ini.WriteString(ABOUT_SECTION, 'PictureFile', picPath);
    finally
      ini.Free;
    end;
    LogLine('about: user picture ' + picPath);
  except
    on E: Exception do
    begin
      LogLine('about: user picture failed: ' + E.Message);
      MessageDlg('About SuperMemo', 'Could not load the picture:' + LineEnding +
        picPath + LineEnding + E.Message, mtWarning, [mbOK], 0);
    end;
  end;
  WiredAction(Sender, 'ChangePictureLabelClick');
end;

procedure TAboutBox.SpeedButton1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SpeedButton1Click');
    Exit;
  end;
  { 箭头 = 在 about\ 图片库里循环切换；库里没有文件时退化成打开文件对话框 }
  if FPictures.Count = 0 then
  begin
    ChangePictureLabelClick(Sender);
    WiredAction(Sender, 'SpeedButton1Click');
    Exit;
  end;
  ShowPictureByIndex((FPicIndex + 1) mod FPictures.Count);
  WiredAction(Sender, 'SpeedButton1Click');
end;

procedure TAboutBox.ResellerClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResellerClick');
    Exit;
  end;
  OpenWebPage(RESELLER_URL);
  WiredAction(Sender, 'ResellerClick');
end;

procedure TAboutBox.ContributionsButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ContributionsButtonClick');
    Exit;
  end;
  OpenWebPage(CONTRIB_URL);
  WiredAction(Sender, 'ContributionsButtonClick');
end;

function TAboutBox.BuildInfo: string;
begin
  Result := FBuild;
end;

function TAboutBox.CurrentPicture: string;
begin
  if (FPicIndex >= 0) and (FPicIndex < FPictures.Count) then
    Result := FPictures[FPicIndex]
  else
    Result := '';
end;

initialization
  if GetClass('TAboutBox') = nil then
    RegisterClass(TAboutBox);

end.

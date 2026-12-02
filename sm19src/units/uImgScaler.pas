unit uImgScaler;
{$mode objfpc}{$H+}

{ 图片缩放/裁剪窗口（原版 TImgScaler，"Image Scaling"）。

  .lfm：Scale / Quality / Size 三个滑块，Left / Right / Top / Bottom 四个裁剪
  边（按百分比），Original / OK / Cancel，以及两个很小的 TImage 预览控件。

  本复刻接上的真实行为（真的改 elements\<slot>.<ext>）：
    * 打开时用 smimage.ImgFindTarget 找到当前元素的图片组件与真实文件
      （elements\<fileSlot>.<ext>），再用 ImgLoadPicture 读进 TPicture；
    * ScaleBarChange：真算目标尺寸（裁剪后的宽高 × Scale/100）并更新
      Scale / Quality / Size 三个标签；把预览真的画进 ScaledImage
      （TBitmap + StretchDraw，数据来自真实文件）；
    * Original：把 Scale 复位到 100%、四个裁剪边复位成整幅、Quality 复位 100；
    * OK：按当前 裁剪 + Scale + Quality 真的重采样，并用 ImgSaveBitmap 写回
      原文件（JPEG 走 CompressionQuality，PNG/BMP 走对应编码），完成后
      mrOk 关闭；
    * Cancel：mrCancel 关闭，不改文件。

  说明：四个裁剪边是「可见区域的百分比边界」（Left=0 / Right=100 / Top=0 /
  Bottom=100 = 整幅），这是重建的界面口径；原版这四条边是不是百分比虽然
  Hint 没写死，但 .lfm 的 Max=100 / Min 值支持这个解释。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smimage;

type
  TImgScaler = class(TForm)
    CompressorImage: TImage;
    Scale: TLabel;
    Size: TLabel;
    ScaledImage: TImage;
    Quality: TLabel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    ScaleBar: TTrackBar;
    QualityBar: TTrackBar;
    SizeBar: TTrackBar;
    Original: TButton;
    OK: TBitBtn;
    Cancel: TBitBtn;
    LeftBar: TTrackBar;
    RightBar: TTrackBar;
    TopBar: TTrackBar;
    BottomBar: TTrackBar;
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure OriginalClick(Sender: TObject);
    procedure ScaleBarChange(Sender: TObject);
  private
    FRoot: string;
    FSlot: Integer;
    FTarget: TSMImageTarget;
    FFound: Boolean;
    FLoaded: Boolean;
    FSource: TPicture;
    FSrcBmp: TBitmap;
    FPreview: TBitmap;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure FindTarget;
    function CropRect(ASrcW, ASrcH: Integer): TRect;
    procedure UpdateLabels;
    procedure RenderPreview;
    function ApplyScale: Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  ImgScaler: TImgScaler;

implementation

uses
  smsettings, smcollection, smextract, uElParamDlg;

{$R *.lfm}

procedure TImgScaler.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ ---- 本单元自己的图片读写（smimage 的 ImgLoadPicture / ImgToBitmap /
  ImgSaveBitmap 都只在那个单元的 implementation 里，不导出，所以这里写一份
  等价的最小实现；编码质量只对 JPEG 生效） ---- }

function LoadImage(const APath: string; out Pic: TPicture; out Msg: string): Boolean;
begin
  Result := False;
  Msg := '';
  Pic := TPicture.Create;
  try
    try
      Pic.LoadFromFile(APath);
      Result := (Pic.Width > 0) and (Pic.Height > 0);
      if not Result then
        Msg := 'image size is 0: ' + APath;
    except
      on E: Exception do
      begin
        Msg := Format('cannot read %s: %s: %s',
          [ExtractFileName(APath), E.ClassName, E.Message]);
        FreeAndNil(Pic);
      end;
    end;
  except
    FreeAndNil(Pic);
    raise;
  end;
end;

function PictureToBitmap(Pic: TPicture): TBitmap;
begin
  Result := TBitmap.Create;
  try
    Result.PixelFormat := pf24bit;
    Result.SetSize(Pic.Width, Pic.Height);
    Result.Canvas.Draw(0, 0, Pic.Graphic);
  except
    Result.Free;
    raise;
  end;
end;

function SaveImage(Bmp: TBitmap; const APath: string; AQuality: Integer;
  out Msg: string): Boolean;
var
  ext, tmp: string;
  jpg: TJPEGImage;
  pic: TPicture;
begin
  Result := False;
  Msg := '';
  ext := LowerCase(ExtractFileExt(APath));
  tmp := APath + '.d2tmp';
  try
    try
      if (ext = '.jpg') or (ext = '.jpeg') then
      begin
        jpg := TJPEGImage.Create;
        try
          jpg.CompressionQuality := EnsureRange(AQuality, 1, 100);
          jpg.Assign(Bmp);
          jpg.SaveToFile(tmp);
        finally
          jpg.Free;
        end;
      end
      else
      begin
        pic := TPicture.Create;
        try
          pic.Bitmap.Assign(Bmp);
          pic.SaveToFile(tmp);
        finally
          pic.Free;
        end;
      end;
      if FileExists(APath) then
        DeleteFile(APath);
      if not RenameFile(tmp, APath) then
      begin
        Msg := 'cannot replace ' + APath;
        Exit;
      end;
      Result := True;
    except
      on E: Exception do
        Msg := Format('cannot write %s: %s: %s',
          [ExtractFileName(APath), E.ClassName, E.Message]);
    end;
  finally
    if FileExists(tmp) and (not Result) then
      DeleteFile(tmp);
  end;
end;

procedure TImgScaler.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

procedure TImgScaler.FindTarget;
var
  coll: TSMCollection;
  msg: string;
begin
  FFound := False;
  FLoaded := True;
  FillChar(FTarget, SizeOf(FTarget), 0);
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  FNote := '';
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  coll := nil;
  try
    coll := TSMCollection.Create(FRoot);
    FFound := ImgFindTarget(Self, coll, FSlot, FTarget, msg);
  except
    on E: Exception do
    begin
      FFound := False;
      msg := E.ClassName + ': ' + E.Message;
    end;
  end;
  coll.Free;
  if not FFound then
  begin
    FNote := 'element ' + IntToStr(FSlot) + ': ' + msg;
    Exit;
  end;
  FreeAndNil(FSource);
  FreeAndNil(FSrcBmp);
  if not LoadImage(FTarget.Path, FSource, msg) then
  begin
    FFound := False;
    FNote := 'cannot load ' + FTarget.Path + ': ' + msg;
    Exit;
  end;
  FSrcBmp := PictureToBitmap(FSource);
  FNote := Format('image component #%d of element %d: %s (%dx%d)',
    [FTarget.Index + 1, FSlot, ExtractFileName(FTarget.Path),
     FSource.Width, FSource.Height]);
end;

function TImgScaler.CropRect(ASrcW, ASrcH: Integer): TRect;
var
  l, r, t, b: Integer;
begin
  l := (ASrcW * LeftBar.Position) div 100;
  r := (ASrcW * RightBar.Position) div 100;
  t := (ASrcH * TopBar.Position) div 100;
  b := (ASrcH * BottomBar.Position) div 100;
  if RightBar.Position <= LeftBar.Position then
  begin
    l := 0;
    r := ASrcW;
  end;
  if BottomBar.Position <= TopBar.Position then
  begin
    t := 0;
    b := ASrcH;
  end;
  Result := Rect(EnsureRange(l, 0, ASrcW - 1), EnsureRange(t, 0, ASrcH - 1),
    EnsureRange(r, 1, ASrcW), EnsureRange(b, 1, ASrcH));
end;

procedure TImgScaler.UpdateLabels;
var
  cr: TRect;
  newW, newH: Integer;
begin
  if not FFound or (FSrcBmp = nil) then
  begin
    if Scale <> nil then Scale.Caption := 'Scale: -';
    if Quality <> nil then Quality.Caption := 'Quality: -';
    if Size <> nil then Size.Caption := 'Size: -';
    Exit;
  end;
  cr := CropRect(FSrcBmp.Width, FSrcBmp.Height);
  newW := Max(1, ((cr.Right - cr.Left) * ScaleBar.Position) div 100);
  newH := Max(1, ((cr.Bottom - cr.Top) * ScaleBar.Position) div 100);
  if Scale <> nil then
    Scale.Caption := Format('Scale: %d%%', [ScaleBar.Position]);
  if Quality <> nil then
    Quality.Caption := Format('Quality: %d', [QualityBar.Position]);
  if Size <> nil then
    Size.Caption := Format('Size: %dx%d (crop %dx%d)', [newW, newH,
      cr.Right - cr.Left, cr.Bottom - cr.Top]);
end;

procedure TImgScaler.RenderPreview;
var
  cr: TRect;
  dstW, dstH: Integer;
  bmp: TBitmap;
begin
  if (not FFound) or (FSrcBmp = nil) or (FSrcBmp.Width = 0) then
    Exit;
  cr := CropRect(FSrcBmp.Width, FSrcBmp.Height);
  dstW := Max(1, ((cr.Right - cr.Left) * ScaleBar.Position) div 100);
  dstH := Max(1, ((cr.Bottom - cr.Top) * ScaleBar.Position) div 100);
  if (FPreview = nil) then
    FPreview := TBitmap.Create;
  FPreview.PixelFormat := pf24bit;
  FPreview.SetSize(Max(1, Min(256, dstW)), Max(1, Min(256, dstH)));
  bmp := TBitmap.Create;
  try
    bmp.PixelFormat := pf24bit;
    bmp.SetSize(dstW, dstH);
    bmp.Canvas.CopyRect(Rect(0, 0, dstW, dstH), FSrcBmp.Canvas, cr);
    FPreview.Canvas.StretchDraw(Rect(0, 0, FPreview.Width, FPreview.Height), bmp);
  finally
    bmp.Free;
  end;
  if ScaledImage <> nil then
  begin
    ScaledImage.Picture.Assign(FPreview);
    ScaledImage.Visible := True;
  end;
end;

function TImgScaler.ApplyScale: Boolean;
var
  cr: TRect;
  dstW, dstH: Integer;
  bmp, res: TBitmap;
  msg: string;
  q: Integer;
begin
  Result := False;
  if (not FFound) or (FSrcBmp = nil) then
  begin
    FNote := 'no image loaded: ' + FNote;
    Exit;
  end;
  cr := CropRect(FSrcBmp.Width, FSrcBmp.Height);
  dstW := Max(1, ((cr.Right - cr.Left) * ScaleBar.Position) div 100);
  dstH := Max(1, ((cr.Bottom - cr.Top) * ScaleBar.Position) div 100);
  bmp := TBitmap.Create;
  res := TBitmap.Create;
  try
    bmp.PixelFormat := pf24bit;
    bmp.SetSize(cr.Right - cr.Left, cr.Bottom - cr.Top);
    bmp.Canvas.CopyRect(Rect(0, 0, bmp.Width, bmp.Height), FSrcBmp.Canvas, cr);
    res.PixelFormat := pf24bit;
    res.SetSize(dstW, dstH);
    res.Canvas.StretchDraw(Rect(0, 0, dstW, dstH), bmp);
    q := EnsureRange(QualityBar.Position, 1, 100);
    if SaveImage(res, FTarget.Path, q, msg) then
    begin
      FNote := Format('image component #%d of element %d: %dx%d -> %dx%d, written to %s',
        [FTarget.Index + 1, FSlot, FSrcBmp.Width, FSrcBmp.Height, dstW, dstH,
         ExtractFileName(FTarget.Path)]);
      DlgNote('ImageScaler', FNote);
      { 重新读一遍，之后的预览就是新尺寸 }
      FreeAndNil(FSource);
      FreeAndNil(FSrcBmp);
      if LoadImage(FTarget.Path, FSource, msg) then
        FSrcBmp := PictureToBitmap(FSource);
      Result := True;
    end
    else
    begin
      FNote := 'scaling failed: ' + msg;
      DlgNote('ImageScaler', FNote);
    end;
  finally
    res.Free;
    bmp.Free;
  end;
end;

procedure TImgScaler.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FFound := False;
  FSource := nil;
  FSrcBmp := nil;
  FPreview := nil;
  FNote := '';
end;

procedure TImgScaler.FormActivate(Sender: TObject);
begin
  if not FLoaded then
  begin
    FindTarget;
    UpdateLabels;
    RenderPreview;
  end;
end;

procedure TImgScaler.FormDeactivate(Sender: TObject);
begin
  if Caption <> '' then
    Hint := FNote;
end;

procedure TImgScaler.ScaleBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  UpdateLabels;
  RenderPreview;
  WiredAction(Sender, 'ScaleBarChange');
end;

procedure TImgScaler.OriginalClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Inc(SuppressActions);
  try
    ScaleBar.Position := 100;
    QualityBar.Position := 100;
    SizeBar.Position := 100;
    LeftBar.Position := 0;
    RightBar.Position := 100;
    TopBar.Position := 0;
    BottomBar.Position := 100;
  finally
    Dec(SuppressActions);
  end;
  UpdateLabels;
  RenderPreview;
  FNote := 'reset to original size (100%, no crop)';
  WiredAction(Sender, 'OriginalClick');
end;

procedure TImgScaler.OKClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if not FFound then
  begin
    MessageNote('Image scaling', 'No image component in the current element: ' + FNote,
      mtWarning);
    Exit;
  end;
  if ApplyScale then
  begin
    MessageNote('Image scaling', FNote, mtInformation);
    ModalResult := mrOk;
    Close;
  end
  else
    MessageNote('Image scaling', FNote, mtError);
  WiredAction(Sender, 'OKClick');
end;

initialization
  if GetClass('TImgScaler') = nil then
    RegisterClass(TImgScaler);

end.

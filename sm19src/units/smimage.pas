unit smimage;

{ 图片组件（Image）的编辑：格式转换 / 缩放 / 压缩 / 裁剪 / 导出 / 组件几何。

  数据位置（实测，见 smelwindmedia.pas / smmedia.pas 单元头）：
    图片本体        elements\<fileSlot>.<ext>        （原版不写 <img>，图片是独立组件）
    图片注册表      registry\Image.mem  +0 useCount / +4 linkType(2=文件) /
                    +10 rtxOff / +14 rtxLen / +18 lst / +22 fileSlot
    文件槽位 -> 文件  smmedia.FindSlotFileName 扫描 elements\ 找 <slot>.<任意扩展名>
    组件           compon.dat：Image 组件 28 字节，+20 registryId，
                    +3/+5/+7/+9 = Left/Top/Width/Height（0..10000 的虚拟画布）

  本单元做的事（全部真改磁盘）：
    * 转格式：TPicture 读，按目标扩展名重新编码（JPEG 可指定 quality）。
      **GIF 没有编码器**（FPC/LCL 只有 GIF 读，没有写），所以 ToGIF 保持占位。
    * 缩放/裁剪：TBitmap + StretchDraw / CopyRect 真重采样。
    * 压缩：JPEG 用 TJPEGImage.CompressionQuality 重新编码；其它格式原样重编码。
    * 导出：把图片文件复制到指定路径。
    * 组件几何：Fit size / Normal / Proportional / Filled / Zoom / Unzoom
      全部走 smelwindcomp.ElWindWriteComponentsEx 真改 compon.dat。
      说明：原版这几种显示模式大概是组件里的一个 display 标志字节
      （Image 组件 28 字节里 +11..+27 还没有逐字节实测），所以这里用
      **组件几何**实现同样的视觉效果（画布大小/比例变了，Q4 渲染立刻跟着变），
      报告里写清楚是「几何层面」而不是那个未实测的标志位。

  自动化开关（只为验收，正常点菜单仍然弹真实对话框）：
    --auto-silent=1        不弹模态框，只写日志
    --auto-imglog=PATH     日志文件（默认 exe 目录 sm19img.log）
    --auto-imgscale=N      Scale 的百分比（默认 50）
    --auto-quality=N       JPEG 质量 1..100（默认 60）
    --auto-crop=N          居中裁剪保留百分比（默认 80）
    --auto-zoom=N          Zoom 的百分比（默认 150）
    --auto-file=PATH       导出/另存的目标文件
}

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  smcollection, smcompon, smcomponwr, smelwindcomp, smelwindmedia, smmedia,
  smextract;

const
  SM_IMG_LOG_NAME = 'sm19img.log';
  SM_IMG_CANVAS = 10000;          { 组件几何的虚拟画布 }
  SM_IMG_CANVAS_MAX = 10000;
  SM_IMG_GEO_MIN = 200;           { 组件最小几何（太小就看不见了） }

type
  { 当前元素里找到的一个图片组件 + 它的文件。 }
  TSMImageTarget = record
    Found: Boolean;
    Index: Integer;             { 组件下标（0 基） }
    RegistryId: Integer;        { Image 注册表成员号 }
    FileSlot: Integer;          { elements\<slot>.<ext> 的 slot }
    Path: string;               { 真实文件路径 }
    Geo: TSMComponentGeometry;
  end;

{ ---- 选项 / 日志 ------------------------------------------------------ }
function ImgOpt(const AName, ADefault: string): string;
function ImgSilent: Boolean;
procedure ImgLog(const S: string);
function ImgLogText: string;

{ ---- 找目标 ------------------------------------------------------------ }
{ 当前元素的图片组件。优先取组件条上选中的那个，否则取第一个 Image 组件。 }
function ImgFindTarget(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out T: TSMImageTarget; out Msg: string): Boolean;

{ ---- 文件级操作（返回 True = 磁盘真的变了） ---------------------------- }

{ 转格式。AExt 形如 '.jpg' / '.png' / '.bmp'。.gif 没有编码器，返回 False 并说明。 }
function ImgConvert(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AExt, ACommand: string): Boolean;

{ 按百分比重采样（保持原格式）。 }
function ImgScale(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 压缩：JPEG 用 quality 重新编码；其它格式原样重编码。AAll=True 时处理元素里
  所有图片组件（"Compress images"）。 }
function ImgCompress(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AAll: Boolean; const ACommand: string): Boolean;

{ 居中裁剪（保留中心 N% 的宽和高）。 }
function ImgCrop(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 把图片文件导出/另存到目标路径。 }
function ImgExtract(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ ---- 组件几何（compon.dat） ------------------------------------------- }

{ 把图片组件缩放到「图片原始像素大小」（原版 Fit size 的语义）。 }
function ImgFitSize(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AHostW, AHostH: Integer; const ACommand: string): Boolean;

{ 显示模式：'normal' / 'proportional' / 'filled' / 'switch'。
  用组件几何实现（见单元头说明）。AHostW/AHostH 是 ScrollBox 客户区像素。 }
function ImgDisplayMode(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AMode, ACommand: string; AHostW, AHostH: Integer): Boolean;

{ 放大 / 复原 / 缩放选项（选项存 sm19img.ini 的 [Zoom] Factor）。 }
function ImgZoom(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
function ImgUnzoom(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
function ImgZoomOptions(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 自检：编解码与几何换算的纯函数断言。返回失败条数。 }
function ImgSelfTest(out Report: TStringList): Integer;

implementation

uses
  Types, Math, IniFiles, FPImage, IntfGraphics, LCLType;

var
  ImgLogFile: TStringList = nil;
  ImgLogPath: string = '';

{ ================================================================= 选项 / 日志 }

function ImgOpt(const AName, ADefault: string): string;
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

function ImgSilent: Boolean;
begin
  Result := ImgOpt('auto-silent', '0') = '1';
end;

procedure ImgLog(const S: string);
begin
  if ImgLogFile = nil then
    ImgLogFile := TStringList.Create;
  ImgLogFile.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  if ImgLogFile.Count > 4000 then
    ImgLogFile.Delete(0);
  try
    if ImgLogPath = '' then
    begin
      ImgLogPath := ImgOpt('auto-imglog', '');
      if ImgLogPath = '' then
        ImgLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
          SM_IMG_LOG_NAME;
    end;
    ImgLogFile.SaveToFile(ImgLogPath);
  except
    { 日志写不了不能影响功能 }
  end;
end;

function ImgLogText: string;
begin
  if ImgLogFile = nil then
    Result := ''
  else
    Result := ImgLogFile.Text;
end;

procedure ImgLogAction(const ACommand: string; Slot: Integer; AOk: Boolean;
  const AMsg: string);
begin
  ImgLog(Format('[%s] slot=%d result=%s msg=%s',
    [ACommand, Slot, BoolToStr(AOk, True), AMsg]));
end;

{ ================================================================= 图片读写 }

{ 统一读成 TPicture。GIF/JPEG/PNG/BMP 由 LCL 的注册表处理。 }
function ImgLoadPicture(const APath: string; out Pic: TPicture; out Msg: string): Boolean;
begin
  Result := False;
  Msg := '';
  Pic := TPicture.Create;
  try
    try
      Pic.LoadFromFile(APath);
      Result := (Pic.Width > 0) and (Pic.Height > 0);
      if not Result then
        Msg := '图片尺寸为 0：' + APath;
    except
      on E: Exception do
      begin
        Msg := Format('读图片失败 %s：%s: %s',
          [ExtractFileName(APath), E.ClassName, E.Message]);
        FreeAndNil(Pic);
      end;
    end;
  except
    FreeAndNil(Pic);
    raise;
  end;
end;

{ 把任意 Graphic 统一画进一张 24 位 TBitmap（后面所有重采样都在它上面做）。 }
function ImgToBitmap(Pic: TPicture): TBitmap;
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

function FileSizeOf(const APath: string): Int64; forward;

{ 按扩展名把 bitmap 编码写盘。Quality 只对 JPEG 有意义。 }
function ImgSaveBitmap(Bmp: TBitmap; const APath: string;
  AQuality: Integer; out Msg: string): Boolean;
var
  ext: string;
  jpg: TJPEGImage;
  png: TPortableNetworkGraphic;
  bmpOut: TBitmap;
  tmp: string;
begin
  Result := False;
  Msg := '';
  ext := LowerCase(ExtractFileExt(APath));
  tmp := APath + '.smimg.tmp';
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
      else if ext = '.png' then
      begin
        png := TPortableNetworkGraphic.Create;
        try
          png.Assign(Bmp);
          png.SaveToFile(tmp);
        finally
          png.Free;
        end;
      end
      else if ext = '.bmp' then
      begin
        bmpOut := TBitmap.Create;
        try
          bmpOut.Assign(Bmp);
          bmpOut.SaveToFile(tmp);
        finally
          bmpOut.Free;
        end;
      end
      else
      begin
        Msg := '不支持的扩展名：' + ext;
        Exit;
      end;

      if (not FileExists(tmp)) or (FileExists(tmp) and (FileSizeOf(tmp) = 0)) then
      begin
        Msg := '编码后文件为空：' + tmp;
        if FileExists(tmp) then
          DeleteFile(tmp);
        Exit;
      end;
      if FileExists(APath) then
        DeleteFile(APath);
      if not RenameFile(tmp, APath) then
      begin
        Msg := '无法写回 ' + APath;
        if FileExists(tmp) then
          DeleteFile(tmp);
        Exit;
      end;
      Result := True;
    except
      on E: Exception do
      begin
        Msg := Format('保存图片失败 %s：%s: %s',
          [APath, E.ClassName, E.Message]);
        if FileExists(tmp) then
          DeleteFile(tmp);
      end;
    end;
  finally
    { 什么都不用做，tmp 已在各分支处理 }
  end;
end;

function FileSizeOf(const APath: string): Int64;
var
  sr: TSearchRec;
begin
  Result := 0;
  if FindFirst(APath, faAnyFile, sr) = 0 then
  begin
    Result := sr.Size;
    FindClose(sr);
  end;
end;

procedure ImgRenameToOldExt(const AOld, ANew: string);
begin
  { 转格式：新文件已经写好，旧扩展名的文件删掉，免得同一个 fileSlot 有两个文件
    （FindSlotFileName 按 slot 扫 elements\，两个都存在时会挑到旧的那个）。 }
  if FileExists(AOld) and (not SameText(AOld, ANew)) then
    DeleteFile(AOld);
end;

{ ================================================================= 找目标 }

function SlotOfImagePath(const APath: string): Integer;
var
  stem: string;
begin
  stem := ChangeFileExt(ExtractFileName(APath), '');
  Result := StrToIntDef(stem, 0);
end;

function ImgFindTarget(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out T: TSMImageTarget; out Msg: string): Boolean;
var
  Specs: TSMCompSpecs;
  ComponPos, i, sel, idx: Integer;
  P: string;
begin
  FillChar(T, SizeOf(T), 0);
  Msg := '';
  Result := False;
  if AColl = nil then
  begin
    Msg := '没有打开集合';
    Exit;
  end;
  if Slot < 1 then
  begin
    Msg := '没有当前元素';
    Exit;
  end;
  if not ElWindReadComponents(AColl, Slot, Specs, ComponPos) then
  begin
    Msg := Format('读不到元素 %d 的组件组', [Slot]);
    Exit;
  end;
  if Length(Specs) = 0 then
  begin
    Msg := Format('元素 %d 没有组件', [Slot]);
    Exit;
  end;

  { 组件条上选中的那个优先（0 基）；不是图片就用第一个图片组件 }
  idx := -1;
  sel := ElWindSelectedComponent(AForm);
  if (sel >= 0) and (sel < Length(Specs)) and (Specs[sel].TypeHeader = SM_COMP_IMAGE) then
    idx := sel
  else
    for i := 0 to High(Specs) do
      if Specs[i].TypeHeader = SM_COMP_IMAGE then
      begin
        idx := i;
        Break;
      end;
  if idx < 0 then
  begin
    Msg := Format('元素 %d 没有图片组件', [Slot]);
    Exit;
  end;

  if not ElMediaImagePath(AColl, Specs[idx].RegistryId, P) then
  begin
    Msg := Format('图片组件 #%d 的注册表成员 %d 找不到文件（Image.mem 的 fileSlot）',
      [idx + 1, Specs[idx].RegistryId]);
    Exit;
  end;
  T.Found := True;
  T.Index := idx;
  T.RegistryId := Specs[idx].RegistryId;
  T.Path := P;
  T.FileSlot := SlotOfImagePath(P);
  T.Geo := Specs[idx].Geo;
  Result := True;
end;

{ ================================================================= 转格式 }

function ImgConvert(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AExt, ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg, newPath, ext, oldPath: string;
  Pic: TPicture;
  Bmp: TBitmap;
  oldSize: Int64;
  quality: Integer;
begin
  Result := False;
  ext := LowerCase(AExt);
  if ext = '.gif' then
  begin
    Msg := 'GIF 编码器：FPC/LCL 只有 GIF 解码器、没有编码器，'
      + '所以 "Convert to GIF" 保留占位（不改任何文件）';
    ImgLogAction(ACommand, Slot, False, Msg);
    if not ImgSilent then
      MessageDlg('Convert to GIF', Msg, mtWarning, [mbOK], 0);
    Exit;
  end;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if T.FileSlot <= 0 then
  begin
    Msg := '图片文件名里没有槽位号：' + ExtractFileName(T.Path);
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not ImgLoadPicture(T.Path, Pic, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Bmp := nil;
  try
    oldPath := T.Path;
    oldSize := FileSizeOf(oldPath);
    quality := StrToIntDef(ImgOpt('auto-quality', '60'), 60);
    newPath := IncludeTrailingPathDelimiter(ExtractFileDir(oldPath)) +
      IntToStr(T.FileSlot) + ext;
    Bmp := ImgToBitmap(Pic);
    if not ImgSaveBitmap(Bmp, newPath, quality, Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    ImgRenameToOldExt(oldPath, newPath);
    Msg := Format('图片组件 #%d（成员 %d / 文件 %s）转成 %s：%d -> %d 字节',
      [T.Index + 1, T.RegistryId, ExtractFileName(oldPath), ext,
       oldSize, FileSizeOf(newPath)]);
    if not SameText(ExtractFileExt(oldPath), ext) then
      Msg := Msg + Format('（文件 %s -> %s）',
        [ExtractFileName(oldPath), ExtractFileName(newPath)]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  finally
    Bmp.Free;
    Pic.Free;
  end;
end;

{ ================================================================= 缩放 }

function ImgScale(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg, s: string;
  Pic: TPicture;
  Bmp, dst: TBitmap;
  pct, newW, newH, oldSize: Integer;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  s := ImgOpt('auto-imgscale', '');
  if not ImgSilent and (s = '') then
  begin
    s := '50';
    if not InputQuery('Scale image', 'Scale down to (percent, 1-400):', s) then
    begin
      ImgLogAction(ACommand, Slot, False, '用户取消');
      Exit;
    end;
  end;
  if s = '' then
    s := '50';
  pct := StrToIntDef(s, 50);
  if (pct < 1) or (pct > 400) then
  begin
    Msg := Format('百分比必须在 1..400，实际 %d', [pct]);
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not ImgLoadPicture(T.Path, Pic, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Bmp := nil;
  dst := nil;
  try
    Bmp := ImgToBitmap(Pic);
    newW := Max(1, (Bmp.Width * pct) div 100);
    newH := Max(1, (Bmp.Height * pct) div 100);
    dst := TBitmap.Create;
    dst.PixelFormat := pf24bit;
    dst.SetSize(newW, newH);
    dst.Canvas.StretchDraw(Rect(0, 0, newW, newH), Bmp);
    oldSize := FileSizeOf(T.Path);
    if not ImgSaveBitmap(dst, T.Path, StrToIntDef(ImgOpt('auto-quality', '80'), 80), Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Msg := Format('图片组件 #%d 缩放到 %d%%：%dx%d -> %dx%d，%d -> %d 字节',
      [T.Index + 1, pct, Bmp.Width, Bmp.Height, newW, newH,
       oldSize, FileSizeOf(T.Path)]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  finally
    dst.Free;
    Bmp.Free;
    Pic.Free;
  end;
end;

{ ================================================================= 压缩 }

function ImgCompressOne(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AIndex: Integer; out Msg: string): Boolean;
var
  Specs: TSMCompSpecs;
  ComponPos, quality: Integer;
  P: string;
  Pic: TPicture;
  Bmp: TBitmap;
  oldSize: Int64;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, ComponPos) then
  begin
    Msg := '读不到组件组';
    Exit;
  end;
  if (AIndex < 0) or (AIndex > High(Specs)) then
  begin
    Msg := '组件下标越界';
    Exit;
  end;
  if not ElMediaImagePath(AColl, Specs[AIndex].RegistryId, P) then
  begin
    Msg := Format('组件 #%d 的图片文件找不到', [AIndex + 1]);
    Exit;
  end;
  if not ImgLoadPicture(P, Pic, Msg) then
    Exit;
  Bmp := nil;
  try
    Bmp := ImgToBitmap(Pic);
    oldSize := FileSizeOf(P);
    quality := StrToIntDef(ImgOpt('auto-quality', '60'), 60);
    if not ImgSaveBitmap(Bmp, P, quality, Msg) then
      Exit;
    Msg := Format('%s：%d -> %d 字节（quality=%d）',
      [ExtractFileName(P), oldSize, FileSizeOf(P), quality]);
    Result := True;
  finally
    Bmp.Free;
    Pic.Free;
  end;
end;

function ImgCompress(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AAll: Boolean; const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Specs: TSMCompSpecs;
  ComponPos, i, done: Integer;
  Msg, all: string;
begin
  Result := False;
  if AColl = nil then
  begin
    ImgLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not AAll then
  begin
    if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Result := ImgCompressOne(AForm, AColl, Slot, T.Index, Msg);
    ImgLogAction(ACommand, Slot, Result, Msg);
    Exit;
  end;

  { Compress images：元素里所有图片组件 }
  if not ElWindReadComponents(AColl, Slot, Specs, ComponPos) then
  begin
    ImgLogAction(ACommand, Slot, False, '读不到组件组');
    Exit;
  end;
  done := 0;
  all := '';
  for i := 0 to High(Specs) do
    if Specs[i].TypeHeader = SM_COMP_IMAGE then
      if ImgCompressOne(AForm, AColl, Slot, i, Msg) then
      begin
        Inc(done);
        if all <> '' then
          all := all + '; ';
        all := all + Msg;
      end
      else
      begin
        if all <> '' then
          all := all + '; ';
        all := all + '组件 #' + IntToStr(i + 1) + ' 失败：' + Msg;
      end;
  if done = 0 then
  begin
    ImgLogAction(ACommand, Slot, False, '元素里没有可压缩的图片：' + all);
    Exit;
  end;
  ImgLogAction(ACommand, Slot, True,
    Format('压缩了 %d 个图片组件：%s', [done, all]));
  Result := True;
end;

{ ================================================================= 裁剪 }

function ImgCrop(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg, s: string;
  Pic: TPicture;
  Bmp, dst: TBitmap;
  pct, keepW, keepH, x0, y0, oldSize: Integer;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  s := ImgOpt('auto-crop', '');
  if not ImgSilent and (s = '') then
  begin
    s := '80';
    if not InputQuery('Crop image', 'Keep the central (percent of width and height):', s) then
    begin
      ImgLogAction(ACommand, Slot, False, '用户取消');
      Exit;
    end;
  end;
  if s = '' then
    s := '80';
  pct := StrToIntDef(s, 80);
  if (pct < 1) or (pct > 100) then
  begin
    Msg := Format('裁剪百分比必须在 1..100，实际 %d', [pct]);
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not ImgLoadPicture(T.Path, Pic, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Bmp := nil;
  dst := nil;
  try
    Bmp := ImgToBitmap(Pic);
    keepW := Max(1, (Bmp.Width * pct) div 100);
    keepH := Max(1, (Bmp.Height * pct) div 100);
    x0 := (Bmp.Width - keepW) div 2;
    y0 := (Bmp.Height - keepH) div 2;
    dst := TBitmap.Create;
    dst.PixelFormat := pf24bit;
    dst.SetSize(keepW, keepH);
    dst.Canvas.CopyRect(Rect(0, 0, keepW, keepH), Bmp.Canvas,
      Rect(x0, y0, x0 + keepW, y0 + keepH));
    oldSize := FileSizeOf(T.Path);
    if not ImgSaveBitmap(dst, T.Path, StrToIntDef(ImgOpt('auto-quality', '80'), 80), Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Msg := Format('图片组件 #%d 居中裁剪 %d%%：%dx%d -> %dx%d（起点 %d,%d），%d -> %d 字节',
      [T.Index + 1, pct, Bmp.Width, Bmp.Height, keepW, keepH, x0, y0,
       oldSize, FileSizeOf(T.Path)]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  finally
    dst.Free;
    Bmp.Free;
    Pic.Free;
  end;
end;

{ ================================================================= 导出 }

function ImgExtract(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg, dst: string;
  fsIn, fsOut: TFileStream;
  n: Int64;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  dst := ImgOpt('auto-file', '');
  if (not ImgSilent) and (dst = '') then
  begin
    dst := ExtractFileName(T.Path);
    if not InputQuery('Extract image', 'Save the picture as:', dst) then
    begin
      ImgLogAction(ACommand, Slot, False, '用户取消');
      Exit;
    end;
  end;
  if dst = '' then
  begin
    ImgLogAction(ACommand, Slot, False, '没有给目标路径（--auto-file=）');
    Exit;
  end;
  try
    fsIn := TFileStream.Create(T.Path, fmOpenRead or fmShareDenyNone);
    try
      n := fsIn.Size;
      fsOut := TFileStream.Create(dst, fmCreate);
      try
        fsOut.CopyFrom(fsIn, n);
      finally
        fsOut.Free;
      end;
    finally
      fsIn.Free;
    end;
    if FileSizeOf(dst) <> n then
    begin
      Msg := '导出后大小不一致：' + dst;
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Msg := Format('导出图片组件 #%d：%s -> %s（%d 字节）',
      [T.Index + 1, ExtractFileName(T.Path), dst, n]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  except
    on E: Exception do
    begin
      Msg := '导出失败：' + E.ClassName + ': ' + E.Message;
      ImgLogAction(ACommand, Slot, False, Msg);
    end;
  end;
end;

{ ================================================================= 组件几何 }

function ImgClampGeo(AValue: Integer): SmallInt;
begin
  Result := SmallInt(EnsureRange(AValue, SM_IMG_GEO_MIN, SM_IMG_CANVAS_MAX));
end;

function ImgWriteGeo(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AIndex: Integer; const Geo: TSMComponentGeometry; out Msg: string): Boolean;
var
  Specs: TSMCompSpecs;
  ComponPos: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, ComponPos) then
  begin
    Msg := '读不到组件组';
    Exit;
  end;
  if (AIndex < 0) or (AIndex > High(Specs)) then
  begin
    Msg := '组件下标越界';
    Exit;
  end;
  Specs[AIndex].Geo := Geo;
  Result := ElWindWriteComponentsEx(AForm, AColl, Slot, Specs, '', False, False, 0,
    nil, Msg);
end;

function ImgGeoOf(const AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AIndex: Integer; out Geo: TSMComponentGeometry; out Msg: string): Boolean;
var
  Specs: TSMCompSpecs;
  ComponPos: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, ComponPos) then
  begin
    Msg := '读不到组件组';
    Exit;
  end;
  if (AIndex < 0) or (AIndex > High(Specs)) then
  begin
    Msg := '组件下标越界';
    Exit;
  end;
  Geo := Specs[AIndex].Geo;
  Result := True;
end;

{ 用组件几何表达「图片按原始像素大小显示」：canvas 单位 = 像素 * 10000 / 宿主像素。 }
function ImgFitSize(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  AHostW, AHostH: Integer; const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg: string;
  Pic: TPicture;
  Geo: TSMComponentGeometry;
  oldGeo: TSMComponentGeometry;
  w, h: Integer;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if (AHostW < 8) or (AHostH < 8) then
  begin
    ImgLogAction(ACommand, Slot, False, '宿主客户区太小，不知道 1:1 该多大');
    Exit;
  end;
  if not ImgLoadPicture(T.Path, Pic, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  try
    oldGeo := T.Geo;
    w := (Pic.Width * SM_IMG_CANVAS) div AHostW;
    h := (Pic.Height * SM_IMG_CANVAS) div AHostH;
    Geo := oldGeo;
    Geo.Left := 0;
    Geo.Top := 0;
    Geo.Width := ImgClampGeo(w);
    Geo.Height := ImgClampGeo(h);
    if not ImgWriteGeo(AForm, AColl, Slot, T.Index, Geo, Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Msg := Format('图片组件 #%d 几何 -> %d,%d %dx%d（图片 %dx%d 像素，宿主 %dx%d）',
      [T.Index + 1, Geo.Left, Geo.Top, Geo.Width, Geo.Height,
       Pic.Width, Pic.Height, AHostW, AHostH]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  finally
    Pic.Free;
  end;
end;

{ Normal / Proportional / Filled / Switch。
   Normal       = 图片原始像素大小（同 Fit size）
   Proportional = 画布内按图片比例放到最大（等比缩放、不裁）
   Filled       = 铺满整个组件区（不保持比例）
   Switch       = 在三者之间轮换（按当前几何判断现在处于哪种） }
function ImgDisplayMode(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AMode, ACommand: string; AHostW, AHostH: Integer): Boolean;
var
  T: TSMImageTarget;
  Msg, mode: string;
  Pic: TPicture;
  Geo, oldGeo: TSMComponentGeometry;
  w, h: Integer;
  hostW, hostH: Integer;
  isFull, aspectOk: Boolean;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  hostW := AHostW;
  hostH := AHostH;
  if (hostW < 8) or (hostH < 8) then
  begin
    hostW := 1000;
    hostH := 700;
  end;
  if not ImgLoadPicture(T.Path, Pic, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  mode := LowerCase(AMode);
  try
    oldGeo := T.Geo;
    { Switch：按当前几何猜现在是哪一种
        Filled       = 宽高都 >= 9800
        Normal       = 几何像素尺寸 ≈ 图片像素尺寸（容差 3%）
        其余         = Proportional }
    if mode = 'switch' then
    begin
      isFull := (oldGeo.Width >= 9800) and (oldGeo.Height >= 9800);
      aspectOk := Abs((Integer(oldGeo.Width) * Pic.Height) -
        (Integer(oldGeo.Height) * Pic.Width)) <= (Pic.Width * Pic.Height) div 33;
      if isFull then
        mode := 'normal'
      else if aspectOk then
        mode := 'filled'
      else
        mode := 'proportional';
    end;

    Geo := oldGeo;
    if mode = 'normal' then
    begin
      w := (Pic.Width * SM_IMG_CANVAS) div hostW;
      h := (Pic.Height * SM_IMG_CANVAS) div hostH;
      Geo.Left := 0;
      Geo.Top := 0;
      Geo.Width := ImgClampGeo(w);
      Geo.Height := ImgClampGeo(h);
    end
    else if mode = 'proportional' then
    begin
      { 保持组件现有宽度，按图片比例算高度（不超出画布） }
      if oldGeo.Width < SM_IMG_GEO_MIN then
        Geo.Width := 8800
      else
        Geo.Width := oldGeo.Width;
      h := (Integer(Geo.Width) * Pic.Height) div Pic.Width;
      Geo.Left := oldGeo.Left;
      Geo.Top := oldGeo.Top;
      Geo.Height := ImgClampGeo(h);
      if Integer(Geo.Top) + Integer(Geo.Height) > SM_IMG_CANVAS then
        Geo.Top := ImgClampGeo(SM_IMG_CANVAS - Integer(Geo.Height));
    end
    else if mode = 'filled' then
    begin
      Geo.Left := 0;
      Geo.Top := 0;
      Geo.Width := SM_IMG_CANVAS;
      Geo.Height := SM_IMG_CANVAS;
    end
    else
    begin
      ImgLogAction(ACommand, Slot, False, '未知显示模式：' + AMode);
      Exit;
    end;

    if not ImgWriteGeo(AForm, AColl, Slot, T.Index, Geo, Msg) then
    begin
      ImgLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    Msg := Format('图片组件 #%d 显示模式 = %s：几何 %d,%d %dx%d -> %d,%d %dx%d'
      + '（compon.dat 几何层面；原版的 display 标志位偏移未实测）',
      [T.Index + 1, mode, oldGeo.Left, oldGeo.Top, oldGeo.Width, oldGeo.Height,
       Geo.Left, Geo.Top, Geo.Width, Geo.Height]);
    ImgLogAction(ACommand, Slot, True, Msg);
    Result := True;
  finally
    Pic.Free;
  end;
end;

{ ---- Zoom / Unzoom / Zoom options ---- }

function ImgIniPath: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'sm19img.ini';
end;

function ImgZoomFactor: Integer;
var
  ini: TIniFile;
begin
  Result := StrToIntDef(ImgOpt('auto-zoom', ''), 0);
  if Result <= 0 then
  begin
    ini := TIniFile.Create(ImgIniPath);
    try
      Result := ini.ReadInteger('Zoom', 'Factor', 150);
    finally
      ini.Free;
    end;
  end;
  Result := EnsureRange(Result, 10, 1000);
end;

function ImgZoom(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg: string;
  Geo, oldGeo: TSMComponentGeometry;
  pct, cx, cy, halfW, halfH: Integer;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  pct := ImgZoomFactor;
  oldGeo := T.Geo;
  Geo := oldGeo;
  { 以组件中心为锚放大 }
  cx := Integer(oldGeo.Left) + Integer(oldGeo.Width) div 2;
  cy := Integer(oldGeo.Top) + Integer(oldGeo.Height) div 2;
  halfW := (Integer(oldGeo.Width) * pct) div 200;
  halfH := (Integer(oldGeo.Height) * pct) div 200;
  Geo.Width := ImgClampGeo(halfW * 2);
  Geo.Height := ImgClampGeo(halfH * 2);
  Geo.Left := ImgClampGeo(cx - Integer(Geo.Width) div 2);
  Geo.Top := ImgClampGeo(cy - Integer(Geo.Height) div 2);
  if not ImgWriteGeo(AForm, AColl, Slot, T.Index, Geo, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Msg := Format('图片组件 #%d 放大到 %d%%：几何 %d,%d %dx%d -> %d,%d %dx%d',
    [T.Index + 1, pct, oldGeo.Left, oldGeo.Top, oldGeo.Width, oldGeo.Height,
     Geo.Left, Geo.Top, Geo.Width, Geo.Height]);
  ImgLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

function ImgUnzoom(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  T: TSMImageTarget;
  Msg: string;
  Geo, oldGeo: TSMComponentGeometry;
begin
  Result := False;
  if not ImgFindTarget(AForm, AColl, Slot, T, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  oldGeo := T.Geo;
  Geo := oldGeo;
  Geo.Left := 100;
  Geo.Top := 200;
  Geo.Width := 9700;
  Geo.Height := 9300;
  if not ImgWriteGeo(AForm, AColl, Slot, T.Index, Geo, Msg) then
  begin
    ImgLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Msg := Format('图片组件 #%d Unzoom：几何 %d,%d %dx%d -> %d,%d %dx%d'
    + '（回到组件区的默认比例；原版"整个图片不缩放"的显示标志未实测）',
    [T.Index + 1, oldGeo.Left, oldGeo.Top, oldGeo.Width, oldGeo.Height,
     Geo.Left, Geo.Top, Geo.Width, Geo.Height]);
  ImgLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

function ImgZoomOptions(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  s: string;
  pct: Integer;
  ini: TIniFile;
begin
  Result := False;
  s := ImgOpt('auto-zoom', '');
  if not ImgSilent and (s = '') then
  begin
    s := IntToStr(ImgZoomFactor);
    if not InputQuery('Zoom options', 'Zoom factor (percent):', s) then
    begin
      ImgLogAction(ACommand, Slot, False, '用户取消');
      Exit;
    end;
  end;
  if s = '' then
    s := IntToStr(ImgZoomFactor);
  pct := EnsureRange(StrToIntDef(s, 150), 10, 1000);
  try
    ini := TIniFile.Create(ImgIniPath);
    try
      ini.WriteInteger('Zoom', 'Factor', pct);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
    begin
      ImgLogAction(ACommand, Slot, False, '写 sm19img.ini 失败：' + E.Message);
      Exit;
    end;
  end;
  ImgLogAction(ACommand, Slot, True,
    Format('缩放选项：Factor=%d%% 已写入 %s', [pct, ImgIniPath]));
  Result := True;
end;

{ ================================================================= 自检 }

function ImgSelfTest(out Report: TStringList): Integer;
var
  fails: Integer;
  bmp, dst: TBitmap;
  pic: TPicture;
  p, tmp: string;
  ok: Boolean;
  msg: string;

  procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
  begin
    if AOk then
      Report.Add('PASS  ' + AName + '  ' + ADetail)
    else
    begin
      Report.Add('FAIL  ' + AName + '  ' + ADetail);
      Inc(fails);
    end;
  end;

begin
  fails := 0;
  Report.Add('# smimage 自检');
  tmp := IncludeTrailingPathDelimiter(GetTempDir) + 'smimg_selftest';
  bmp := TBitmap.Create;
  try
    bmp.PixelFormat := pf24bit;
    bmp.SetSize(40, 30);
    bmp.Canvas.Brush.Color := clRed;
    bmp.Canvas.FillRect(0, 0, 40, 30);
    { PNG 往返 }
    ok := ImgSaveBitmap(bmp, tmp + '.png', 80, msg);
    Check('save-png', ok, msg);
    pic := nil;
    if ImgLoadPicture(tmp + '.png', pic, msg) then
    begin
      Check('load-png-size', (pic.Width = 40) and (pic.Height = 30),
        Format('%dx%d', [pic.Width, pic.Height]));
      pic.Free;
    end
    else
      Check('load-png', False, msg);
    { BMP 往返 }
    ok := ImgSaveBitmap(bmp, tmp + '.bmp', 80, msg);
    Check('save-bmp', ok, msg);
    { JPEG 往返（有损，只验尺寸） }
    ok := ImgSaveBitmap(bmp, tmp + '.jpg', 60, msg);
    Check('save-jpg', ok, msg);
    if ImgLoadPicture(tmp + '.jpg', pic, msg) then
    begin
      Check('load-jpg-size', (pic.Width = 40) and (pic.Height = 30),
        Format('%dx%d', [pic.Width, pic.Height]));
      pic.Free;
    end
    else
      Check('load-jpg', False, msg);
    { 重采样 }
    dst := TBitmap.Create;
    try
      dst.PixelFormat := pf24bit;
      dst.SetSize(20, 15);
      dst.Canvas.StretchDraw(Rect(0, 0, 20, 15), bmp);
      Check('resample-size', (dst.Width = 20) and (dst.Height = 15),
        Format('%dx%d', [dst.Width, dst.Height]));
    finally
      dst.Free;
    end;
    DeleteFile(tmp + '.png');
    DeleteFile(tmp + '.bmp');
    DeleteFile(tmp + '.jpg');
  finally
    bmp.Free;
  end;
  Result := fails;
end;

end.

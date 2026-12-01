unit smelwindmedia;

{ 元素窗口的媒体组件支持（Q4）。

  实测结论（C:\sm19media\SAMPLE，原版 SM19 用 D1 造出来的样本）：

    elements\7.jpg     图片本体
    registry\Image.mem 成员 1：useCount=1 linkType=2 rtxOff=1 rtxLen=35
                       lst=1 fileSlot=7
    元素 slot1 的组件组：1 个 type=0x1902（image）组件，registryId=1

  也就是说**原版根本不写 <img> 标签**：图片是独立的 image 组件，正文里没有
  任何 HTML 引用。所以真正的渲染路径是遍历组件组，按 TypeHeader 建控件；
  这里只放纯数据/查找逻辑，控件由 uElWind 按组件几何创建。

  <img src="..."> 的兜底：导入的 HTML（比如从浏览器粘贴）可能带 <img>，
  IPRO 会走 DataProvider.OnGetImage / GetImage。TElHtmlMediaProvider 把
  src 解析成 elements\ 下的真实文件。原版 src 格式在样本里查不到（0 个
  <img>），所以这里按三种可能都试：文件槽位号（7.jpg / 7）、注册表成员号、
  注册表成员名。 }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms,
  ipfilebroker, iphtml, smcollection, smmedia, smcomponwr, smelwindcomp;

const
  { 组件几何的画布大小：原版 Left/Top/Width/Height 都是 0..10000 的比例值。
    例：GEO_SINGLE = (100, 200, 9700, 9300) → 1% 边距、97%x93% 的正文区。 }
  EL_MEDIA_CANVAS = 10000;

type
  { IPRO 的图片数据提供者。挂到 TIpHtmlPanel.DataProvider 上以后，
    <img src> 就会回调到 GetImage（TIpHtmlDataProvider.OnGetImage 的
    底层实现；IPRO 里的事件/方法名实际是 OnGetImage，不是 OnImageRequest）。 }
  TElHtmlMediaProvider = class(TIpCustomHtmlDataProvider)
  private
    FCollection: TSMCollection;
  public
    { Sender 是 IPRO 的 <img> 节点，URL 是已经过 BuildPath 的 src。 }
    procedure GetImage(Sender: TIpHtmlNode; const URL: string;
      var Picture: TPicture); override;
    { TIpAbstractHtmlDataProvider 的抽象方法：这里不需要二级流（正文是
      SetHtmlFromStr 直接给的），所以返回 nil。原版 TIpCustomHtmlDataProvider
      没有实现它，不 override 的话类就是 abstract。 }
    function DoGetStream(const URL: string): TStream; override;
    property Collection: TSMCollection read FCollection write FCollection;
  end;

{ 把 <img src> 解析成集合里的真实文件路径。
  支持：
    - 绝对路径 / file:// URL（存在就直接用）
    - elements 下的文件名：7.jpg、7.JPG
    - 裸槽位号：7（先当文件槽位，再当注册表成员）
    - Image 注册表成员名（例如 'Concept: EXTEST (Component 1)'） }
function ElMediaResolveSrc(ACollection: TSMCollection; const ASrc: string;
  out APath: string): Boolean;

{ 组件 registryId -> 图片文件。走 smmedia.MediaFilePath（+22 文件槽位）。 }
function ElMediaImagePath(ACollection: TSMCollection; ARegistryId: Integer;
  out APath: string): Boolean;

function ElMediaIsImageExt(const AExt: string): Boolean;

{ 组件几何（0..10000）换算成宿主像素矩形。 }
function ElMediaComponentRect(const AGeo: TSMComponentGeometry;
  AHostW, AHostH: Integer): TRect;

{ 255 = 问题面（也用于 Topic 的常显组件）；223 = 答案面。元素窗口当前
  只显示问题面，所以 223 的组件不画。 }
function ElMediaDisplayAtWanted(ADisplayAt: Byte): Boolean;

function ElMediaComponentKind(ATypeHeader: Word): string;

implementation

function ElMediaIsImageExt(const AExt: string): Boolean;
var
  e: string;
begin
  e := LowerCase(AExt);
  Result := (e = '.jpg') or (e = '.jpeg') or (e = '.bmp') or (e = '.png') or
    (e = '.gif') or (e = '.ico') or (e = '.emf') or (e = '.wmf') or
    (e = '.tif') or (e = '.tiff') or (e = '.webp');
end;

function ElMediaComponentKind(ATypeHeader: Word): string;
begin
  case ATypeHeader of
    SM_COMP_HTML: Result := 'html';
    SM_COMP_TEXT: Result := 'text';
    SM_COMP_RTF: Result := 'rtf';
    SM_COMP_IMAGE: Result := 'image';
    SM_COMP_SOUND: Result := 'sound';
    SM_COMP_VIDEO: Result := 'video';
    SM_COMP_SHAPE: Result := 'shape';
  else
    Result := 'type$' + IntToHex(ATypeHeader, 4);
  end;
end;

function ElMediaDisplayAtWanted(ADisplayAt: Byte): Boolean;
begin
  { 255 = 问题面；其余（223 答案面）当前视图不显示。0 属于缺省/常显，
    也放过去，免得手工写坏一个字节就整组消失。 }
  Result := (ADisplayAt = SM_DISPLAY_Q) or (ADisplayAt = 0);
end;

function ElMediaComponentRect(const AGeo: TSMComponentGeometry;
  AHostW, AHostH: Integer): TRect;
begin
  Result.Left := (AGeo.Left * AHostW) div EL_MEDIA_CANVAS;
  Result.Top := (AGeo.Top * AHostH) div EL_MEDIA_CANVAS;
  Result.Right := Result.Left + (Integer(AGeo.Width) * AHostW) div EL_MEDIA_CANVAS;
  Result.Bottom := Result.Top + (Integer(AGeo.Height) * AHostH) div EL_MEDIA_CANVAS;
  if Result.Left < 0 then
    Result.Left := 0;
  if Result.Top < 0 then
    Result.Top := 0;
  if Result.Right <= Result.Left then
    Result.Right := Result.Left + 1;
  if Result.Bottom <= Result.Top then
    Result.Bottom := Result.Top + 1;
end;

function ElMediaImagePath(ACollection: TSMCollection; ARegistryId: Integer;
  out APath: string): Boolean;
begin
  APath := '';
  if (ACollection = nil) or (ARegistryId <= 0) then
    Exit(False);
  Result := MediaFilePath(ACollection, mkImage, ARegistryId, APath);
end;

{ 在 elements 目录（含两层子目录）里按文件名找。FindSlotFileName 只返回
  文件名，大集合的 ELEMENTS 会分子目录，所以这里再兜一次底。 }
function FindFileIn(const ADir, AName: string; ADepth: Integer): string;
var
  sr: TSearchRec;
  rc: Integer;
  full: string;
begin
  Result := '';
  if (ADepth < 0) or (ADir = '') then
    Exit;
  rc := FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr);
  if rc <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      full := IncludeTrailingPathDelimiter(ADir) + sr.Name;
      if (sr.Attr and faDirectory) = 0 then
      begin
        if SameText(sr.Name, AName) then
          Exit(full);
      end
      else
      begin
        Result := FindFileIn(full, AName, ADepth - 1);
        if Result <> '' then
          Exit;
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function ElMediaResolveSrc(ACollection: TSMCollection; const ASrc: string;
  out APath: string): Boolean;
var
  s, base, ext, stem, fname, elemDir: string;
  slot, i: Integer;
  items: TSMMediaItems;
begin
  Result := False;
  APath := '';
  if ACollection = nil then
    Exit;
  s := Trim(ASrc);
  if s = '' then
    Exit;
  { IPRO 可能把属性值连引号一起给过来 }
  if (Length(s) >= 2) and ((s[1] = '"') or (s[1] = '''')) and
    (s[Length(s)] = s[1]) then
    s := Copy(s, 2, Length(s) - 2);
  s := StringReplace(s, '%20', ' ', [rfReplaceAll]);
  { file:// URL -> 本地路径 }
  if Pos('file://', LowerCase(s)) = 1 then
  begin
    s := Copy(s, 8, MaxInt);
    { file:///C:/... 会剩 '/C:/...' }
    if (Length(s) >= 3) and (s[1] = '/') and (s[3] = ':') then
      s := Copy(s, 2, MaxInt);
    s := StringReplace(s, '/', PathDelim, [rfReplaceAll]);
  end;
  if FileExists(s) then
  begin
    APath := s;
    Exit(True);
  end;

  { HTML 里的相对路径先当集合根目录处理 }
  if not (s[1] in ['\', '/']) and (Pos(':', s) = 0) then
    if FileExists(IncludeTrailingPathDelimiter(ACollection.Root) + s) then
    begin
      APath := IncludeTrailingPathDelimiter(ACollection.Root) + s;
      Exit(True);
    end;

  base := ExtractFileName(s);
  if base = '' then
    Exit;
  ext := ExtractFileExt(base);
  stem := ChangeFileExt(base, '');
  elemDir := IncludeTrailingPathDelimiter(ACollection.Root) + 'elements' + PathDelim;

  { 1) 文件槽位号：src="7.jpg" 或 src="7"（原版的文件名就是槽位号） }
  if TryStrToInt(stem, slot) and (slot > 0) and
    (ElMediaIsImageExt(ext) or (ext = '')) then
  begin
    fname := FindSlotFileName(ACollection, slot);
    if fname <> '' then
    begin
      if FileExists(elemDir + fname) then
      begin
        APath := elemDir + fname;
        Exit(True);
      end;
      fname := FindFileIn(elemDir, fname, 2);
      if fname <> '' then
      begin
        APath := fname;
        Exit(True);
      end;
    end;
    { 裸数字也可能是注册表成员号 }
    if ext = '' then
      if MediaFilePath(ACollection, mkImage, slot, APath) then
        Exit(True);
  end;

  { 2) 注册表成员名 }
  if ListMedia(ACollection, mkImage, items) then
    for i := 0 to High(items) do
    begin
      { ExtractFileName 会把 'Concept: XXX' 当成盘符形式，只留冒号后半截，
        所以原始 s 也要一起比。 }
      if (items[i].FilePath <> '') and
        (SameText(items[i].Name, base) or SameText(items[i].Name, stem) or
         SameText(items[i].Name, Trim(s))) then
      begin
        APath := items[i].FilePath;
        Exit(True);
      end;
    end;

  { 3) 相对 elements 的文件名 }
  if FileExists(elemDir + base) then
  begin
    APath := elemDir + base;
    Exit(True);
  end;
  fname := FindFileIn(elemDir, base, 2);
  if fname <> '' then
  begin
    APath := fname;
    Exit(True);
  end;
end;

function TElHtmlMediaProvider.DoGetStream(const URL: string): TStream;
begin
  Result := nil;
end;

procedure TElHtmlMediaProvider.GetImage(Sender: TIpHtmlNode;
  const URL: string; var Picture: TPicture);
var
  p: string;
begin
  Picture := nil;
  if not ElMediaResolveSrc(FCollection, URL, p) then
    Exit;
  try
    Picture := TPicture.Create;
    Picture.LoadFromFile(p);
  except
    FreeAndNil(Picture);
  end;
end;

end.

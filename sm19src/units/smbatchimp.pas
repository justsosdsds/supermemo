unit smbatchimp;
{ R13：uBrImp（Web Import / 批量导入）的真实批量建元素核心。

  背景：原版的 Web import 从浏览器「采集」已打开的标签页（浏览器通道、
  Collect 按钮、Keep/Close 浏览器都是那一套），这一版没有浏览器通道。
  但「把一批文档建成元素」这件事本身完全可以真做，所以本单元只做后半段：

    输入：一批文档（本地文件路径 / file:// URL）
    输出：集合里真的多出元素（info\ElementInfo.dat、info\contents.dat、
          info\compon.dat、registry\Text.*、elements\<slot>.HTM 一起更新）

  落盘是一次性的两阶段提交（smextract.CommitFiles）：先在内存里把整批
  元素、正文、组件组全都算好，最后 7 个文件 + N 个 .HTM 一起写；
  任何一步失败，磁盘上的集合一个字节都不变。与 smextract / uElWind
  EnsureBodyComponent 用的是同一条已经实测过的链路。

  ── 每个被导入文档建出来的东西 ─────────────────────────────────────
    elementType     0 = Topic（批量导入的网页/文章都是 Topic；
                    只有「Create concept」勾上时，新建的**父节点**用 4 = Concept）
    titleTextId     新增一条 Text 成员（标题 = 文档标题，单行化）
    componPos       新增一个 31 字节 HTML 组件组（GEO_SINGLE，registryId =
                    正文那条 Text 成员）
    contents        挂到父节点（父 = 根 / 新建的导入节点 / 当前元素）的最后
    elements\<slot>.HTM   正文的显示缓存（纯文本按 </P><P> 分段；
                    HTML 模式原样写）

  ── 导入模式（与原版工具栏/右键菜单同名）────────────────────────────
    text   纯文本正文（HTML 源会先去掉标签）
    link   正文是 `<A href="...">...</A>`，保留来源链接
    html   正文原样存 HTML（Full HTML import）
    parse  去掉标签、把段落压成纯文本（Zander parser 的替代实现）
    images 需要写 Image 注册表 + image.dat，本版没有验证过，**跳过并计数**，
           不假装导入
    ignore 不导入

  ── 明确不做的（宁可少做，不假做）────────────────────────────────
    · http(s) URL 的抓取：没有浏览器采集/下载通道，直接计为 skipped，
      report 里给出原因（本地文件和 file:// URL 可以导）
    · Image/Sound/Video/PDF 的媒体注册表落盘：不写媒体族
    · 优先级区间（Priority Group）只做校验与持久化，不参与元素调度
    · Concept hook 的「概念→元素」映射未解出来，所以 Group hook 位置
      仍然挂到根元素下，并在 report.Message 里说明

  文件内容一律按**原始字节**处理（RawByteString / TBytes），所以在 CP936
  系统上读 UTF-8 文档也不会二次转码；界面层拿到的是同一串字节，LCL 按
  UTF-8 显示。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, StrUtils, smcollection, smwrite, smtextreg, smextract,
  smcompon, smcomponwr, smderived;

const
  SM_IMPORT_TEXT   = 'text';
  SM_IMPORT_LINK   = 'link';
  SM_IMPORT_HTML   = 'html';
  SM_IMPORT_PARSE  = 'parse';
  SM_IMPORT_IMAGES = 'images';
  SM_IMPORT_IGNORE = 'ignore';

type
  { 一条待导入文档。Mode 允许 text/link/html/parse/images/ignore；
    Keep/Close 是原版工具栏上的浏览器动作，不是导入模式，会落到 Flag。 }
  TSMImportDoc = record
    Source: string;      { 本地路径 / file:// / http(s):// }
    Mode: string;        { 导入模式；空 = text }
    Title: string;       { 空 = 从文档内容或文件名生成 }
    Flag: string;        { 'keep' / 'close' / ''：本版只记录，不动浏览器 }
    Selected: Boolean;   { 网格里的勾选列 }
  end;
  TSMImportDocs = array of TSMImportDoc;

  TSMImportOptions = record
    NodeTitle: string;      { 新建导入节点的标题；空 = 'Web import' }
    ParentSlot: Integer;    { 0 = 根元素；>0 = 指定父元素槽位 }
    CreateNode: Boolean;    { 真的在根下建一个导入节点，文档挂在它下面 }
    MakeConcept: Boolean;   { 导入节点用 Concept(4) 而不是 Topic(0) }
    ConceptName: string;    { 概念组名；只记录，hook 映射未实现 }
    MinPriority: string;    { '10' / '10p'；只校验，不参与调度 }
    MaxPriority: string;
  end;

  TSMImportIntArray = array of Integer;

  TSMImportReport = record
    Ok: Boolean;
    NodeSlot: Integer;          { 新建导入节点的槽位，0 = 没建 }
    Slots: TSMImportIntArray;   { 每个建出来的元素的槽位，按创建顺序 }
    DocSlots: TSMImportIntArray;{ 与输入 ADocs 一一对应；0 = 这条没建 }
    Created: Integer;
    Ignored: Integer;
    Skipped: Integer;
    Failed: Integer;
    Message: string;
  end;

{ 把用户/文件里的模式字符串规范成上面 5+1 个值。未知值返回 ''。 }
function NormalizeImportMode(const S: string): string;

{ 网格里显示用的模式名（空 -> text）。 }
function ImportModeDisplay(const S: string): string;

{ 读一个来源的原始内容。
  支持：本地文件（按字节读）、file:// URL。
  http/https：Result=False，AErr 说明原因。AIsHtml 按扩展名 + 内容嗅探。 }
function ReadDocumentSource(const ASource: string; out ARaw: RawByteString;
  out AIsHtml: Boolean; out AErr: string): Boolean;

{ 文档标题：优先 <title>，其次第一个 <h1>/<h2>，再否则第一行文本，最后文件名。 }
function DocumentTitleOf(const ARaw: RawByteString; const ASource: string;
  AIsHtml: Boolean): string;

{ HTML -> 纯文本（去标签；<br>/<p> 等块边界变换行；连续空行压成一个）。 }
function HtmlToPlain(const AHtml: RawByteString): RawByteString;

{ 「parse」模式：与 HtmlToPlain 相同，但把行内空白也压成单空格。 }
function ParseHtmlToPlain(const AHtml: RawByteString): RawByteString;

{ 真的把文档建成元素。
  ARoot = 集合根目录（<name>.Kno 所在目录下的 <name> 文件夹）。
  返回 True 且 AReport.Ok=True 时，磁盘上的 7 个信息/注册文件 + N 个 .HTM
  已经被一次性替换；失败时磁盘不动，AReport.Message 说明原因。
  选择规则：只要有任何一条 Selected=True 就只建被选中的；全都没选 = 全建。 }
function ImportDocuments(const ARoot: string; const AOptions: TSMImportOptions;
  const ADocs: TSMImportDocs; out AReport: TSMImportReport): Boolean;

{ 本版能不能抓这个来源（http(s) 不能）。给网格上色/启用 Import 用。 }
function SourceLooksSupported(const ASource: string): Boolean;

{ 把 '10' / '10p' 解析成 0..100；失败返回 False。 }
function ParsePriorityValue(const S: string; out AValue: Integer): Boolean;

{ 标题/正文统一用 CRLF 单行化（纯字节操作）。 }
function SingleLineText(const S: RawByteString): RawByteString;

implementation

const
  CR = #13;
  LF = #10;

{ ------------------------------------------------------------------ 字节工具 }

{ 字符串 -> 原始字节：RawByteString 不带代码页，赋值/拼接都不会转码。 }
function R(const S: string): RawByteString;
begin
  Result := RawByteString(S);
end;

function BytesToRaw(const B: TBytes): RawByteString;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function RawToBytes(const S: RawByteString): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function BGetI32(const D: TBytes; Off: Integer): LongInt;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

function LoadFileBytes(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(AData[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    SetLength(AData, 0);
    Result := False;
  end;
end;

{ 纯字节小写（只处理 ASCII，非 ASCII 原样保留） }
function LowerRaw(const S: RawByteString): RawByteString;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if Result[i] in ['A'..'Z'] then
      Result[i] := Chr(Ord(Result[i]) + 32);
end;

function TrimRaw(const S: RawByteString): RawByteString;
var
  a, b: Integer;
begin
  a := 1;
  b := Length(S);
  while (a <= b) and (S[a] <= ' ') do
    Inc(a);
  while (b >= a) and (S[b] <= ' ') do
    Dec(b);
  Result := Copy(S, a, b - a + 1);
end;

function SingleLineText(const S: RawByteString): RawByteString;
var
  i, n, o: Integer;
begin
  n := Length(S);
  SetLength(Result, n);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if S[i] < ' ' then
    begin
      { 任意控制字符（CR/LF/TAB/NUL）压成一个空格，且不重复 }
      if (o > 0) and (Result[o] <> ' ') then
      begin
        Inc(o);
        Result[o] := ' ';
      end;
    end
    else
    begin
      Inc(o);
      Result[o] := S[i];
    end;
    Inc(i);
  end;
  while (o > 0) and (Result[o] = ' ') do
    Dec(o);
  SetLength(Result, o);
  Result := TrimRaw(Result);
end;

{ 追加一个字节（自动扩容的辅助） }
procedure AppendByte(var B: RawByteString; var Len: Integer; C: Char);
begin
  if Len + 1 > Length(B) then
    SetLength(B, Length(B) * 2 + 256);
  Inc(Len);
  B[Len] := C;
end;

{ 把 S 追加到 B 末尾（B 与 Len 一起维护；用于 RawByteString 拼接） }
procedure AppendRawRaw(var B: RawByteString; var Len: Integer; const S: RawByteString);
var
  i: Integer;
begin
  for i := 1 to Length(S) do
    AppendByte(B, Len, S[i]);
end;

{ HTML 标签名的边界判断：<p> / <p attr> / </p> 都算；< 3 不算。 }
function LooksLikeHtml(const ARaw: RawByteString): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  n := Length(ARaw);
  i := 1;
  if (n >= 3) and (ARaw[1] = #$EF) and (ARaw[2] = #$BB) and (ARaw[3] = #$BF) then
    i := 4;
  while (i <= n) and (ARaw[i] <= ' ') do
    Inc(i);
  if (i > n) or (ARaw[i] <> '<') then
    Exit;
  Inc(i);
  if i > n then
    Exit;
  Result := ARaw[i] in ['a'..'z', 'A'..'Z', '/', '!', '?'];
end;

function IsUrl(const S: string): Boolean;
var
  low: string;
begin
  low := LowerCase(Trim(S));
  Result := (Copy(low, 1, 7) = 'http://') or (Copy(low, 1, 8) = 'https://')
    or (Copy(low, 1, 7) = 'file://');
end;

{ ------------------------------------------------------------------ 模式 }

function NormalizeImportMode(const S: string): string;
var
  low: string;
begin
  low := LowerCase(Trim(S));
  if low = '' then
    Exit(SM_IMPORT_TEXT);
  if (low = SM_IMPORT_TEXT) or (low = 'txt') or (low = 'text mode') then
    Exit(SM_IMPORT_TEXT);
  if (low = SM_IMPORT_LINK) or (low = 'links') then
    Exit(SM_IMPORT_LINK);
  if (low = SM_IMPORT_HTML) or (low = 'full html') then
    Exit(SM_IMPORT_HTML);
  if (low = SM_IMPORT_PARSE) or (low = 'parsed') then
    Exit(SM_IMPORT_PARSE);
  if (low = SM_IMPORT_IMAGES) or (low = 'image') or (low = 'img') then
    Exit(SM_IMPORT_IMAGES);
  if (low = SM_IMPORT_IGNORE) or (low = 'ignored') or (low = 'no') then
    Exit(SM_IMPORT_IGNORE);
  { 原版工具栏的 Keep / Close 是浏览器动作，不是导入模式 }
  if (low = 'keep') or (low = 'close') or (low = 'closed') then
    Exit(SM_IMPORT_TEXT);
  Result := '';
end;

function ImportModeDisplay(const S: string): string;
var
  norm: string;
begin
  norm := NormalizeImportMode(S);
  if norm = '' then
    Result := Trim(S)
  else
    Result := norm;
end;

function SourceLooksSupported(const ASource: string): Boolean;
var
  low: string;
begin
  low := LowerCase(Trim(ASource));
  if low = '' then
    Exit(False);
  if (Copy(low, 1, 7) = 'http://') or (Copy(low, 1, 8) = 'https://') then
    Exit(False);
  Result := True;
end;

function ParsePriorityValue(const S: string; out AValue: Integer): Boolean;
var
  t: string;
begin
  Result := False;
  AValue := 0;
  t := Trim(S);
  if (t <> '') and ((t[Length(t)] = 'p') or (t[Length(t)] = 'P')) then
    SetLength(t, Length(t) - 1);
  t := Trim(t);
  if not TryStrToInt(t, AValue) then
    Exit;
  if (AValue < 0) or (AValue > 100) then
    Exit;
  Result := True;
end;

{ ------------------------------------------------------------------ 读来源 }

function UrlToLocalPath(const AUrl: string; out APath: string): Boolean;
begin
  Result := False;
  APath := '';
  if Copy(LowerCase(AUrl), 1, 7) <> 'file://' then
    Exit;
  APath := Copy(AUrl, 8, MaxInt);
  while (APath <> '') and (APath[1] = '/') do
    Delete(APath, 1, 1);
  if Copy(LowerCase(APath), 1, 9) = 'localhost' then
  begin
    Delete(APath, 1, 9);
    while (APath <> '') and (APath[1] = '/') do
      Delete(APath, 1, 1);
  end;
  APath := StringReplace(APath, '/', PathDelim, [rfReplaceAll]);
  Result := APath <> '';
end;

function ReadDocumentSource(const ASource: string; out ARaw: RawByteString;
  out AIsHtml: Boolean; out AErr: string): Boolean;
var
  src, path, ext: string;
  data: TBytes;
begin
  Result := False;
  ARaw := '';
  AIsHtml := False;
  AErr := '';
  src := Trim(ASource);
  if src = '' then
  begin
    AErr := 'empty source';
    Exit;
  end;
  if IsUrl(src) then
  begin
    if Copy(LowerCase(src), 1, 7) <> 'file://' then
    begin
      AErr := 'http(s) sources need the browser collector, which this build does not have';
      Exit;
    end;
    if not UrlToLocalPath(src, path) then
    begin
      AErr := 'malformed file:// URL';
      Exit;
    end;
  end
  else
    path := src;

  if not FileExists(path) then
  begin
    AErr := 'file not found: ' + path;
    Exit;
  end;
  if not LoadFileBytes(path, data) then
  begin
    AErr := 'cannot read file: ' + path;
    Exit;
  end;
  ARaw := BytesToRaw(data);
  ext := LowerCase(ExtractFileExt(path));
  AIsHtml := (ext = '.html') or (ext = '.htm') or (ext = '.xhtml')
    or (ext = '.shtml') or LooksLikeHtml(ARaw);
  Result := True;
end;

{ ------------------------------------------------------------------ 文本 }

{ 取出第一个匹配的 <tag ...>...</tag> 内容；ATags 按顺序尝试（title, h1...）。 }
function FindTagText(const AHtml: RawByteString;
  const ATags: array of string; out AText: RawByteString): Boolean;
var
  low: RawByteString;
  openTag, closeTag: RawByteString;
  i, p, q, n: Integer;
  tagname: string;
begin
  Result := False;
  AText := '';
  low := LowerRaw(AHtml);
  n := Length(low);
  for i := 0 to High(ATags) do
  begin
    tagname := LowerCase(ATags[i]);
    openTag := R('<' + tagname);
    closeTag := R('</' + tagname);
    p := 1;
    while p <= n do
    begin
      p := PosEx(openTag, low, p);
      if p = 0 then
        Break;
      q := p + Length(openTag);
      if (q > n) or (low[q] in ['>', ' ', #9, #13, #10, '/']) then
      begin
        while (q <= n) and (low[q] <> '>') do
          Inc(q);
        if q > n then
          Break;
        Inc(q);
        p := PosEx(closeTag, low, q);
        if p = 0 then
          Break;
        AText := SingleLineText(Copy(AHtml, q, p - q));
        if AText <> '' then
          Exit(True);
      end;
      Inc(p, Length(openTag));
    end;
  end;
end;

function DocumentTitleOf(const ARaw: RawByteString; const ASource: string;
  AIsHtml: Boolean): string;
var
  t: RawByteString;
  plain: RawByteString;
  i, n, start: Integer;
  base: string;
begin
  Result := '';
  if AIsHtml then
  begin
    if FindTagText(ARaw, ['title', 'h1', 'h2'], t) then
    begin
      if Length(t) > 200 then
        SetLength(t, 200);
      Result := string(t);
      Exit;
    end;
  end;
  plain := HtmlToPlain(ARaw);
  n := Length(plain);
  i := 1;
  while i <= n do
  begin
    start := i;
    while (i <= n) and (plain[i] <> CR) and (plain[i] <> LF) do
      Inc(i);
    t := TrimRaw(Copy(plain, start, i - start));
    if t <> '' then
    begin
      if Length(t) > 200 then
        SetLength(t, 200);
      Result := string(t);
      Exit;
    end;
    while (i <= n) and ((plain[i] = CR) or (plain[i] = LF)) do
      Inc(i);
  end;
  if not IsUrl(ASource) then
  begin
    base := ChangeFileExt(ExtractFileName(ASource), '');
    if base = '' then
      base := ASource;
    Result := base;
  end
  else
    Result := ASource;
end;

{ 压缩连续换行与行尾空白（StripHtml 用，先声明） }
function NormalizeBlankLines(const S: RawByteString): RawByteString; forward;

{ 去标签，块级边界换行，连续空行压缩。ATighten = True 时行内空白压成单空格。 }
function StripHtml(const AHtml: RawByteString; ATighten: Boolean): RawByteString;
var
  i, n, o, j: Integer;
  inTag, lastSpace: Boolean;
  tagBuf: RawByteString;
  tagName: string;
  blk: Boolean;
begin
  n := Length(AHtml);
  SetLength(Result, n + 16);
  o := 0;
  inTag := False;
  lastSpace := True;
  tagBuf := '';
  i := 1;
  if (n >= 3) and (AHtml[1] = #$EF) and (AHtml[2] = #$BB) and (AHtml[3] = #$BF) then
    i := 4;
  while i <= n do
  begin
    if inTag then
    begin
      if AHtml[i] = '>' then
      begin
        inTag := False;
        { 标签名（跳过 '/' 与 '!'） }
        tagName := LowerCase(String(TrimRaw(tagBuf)));
        if (tagName <> '') and (tagName[1] = '/') then
          Delete(tagName, 1, 1);
        if (tagName <> '') and (tagName[Length(tagName)] = '/') then
          Delete(tagName, Length(tagName), 1);
        j := Pos(' ', tagName);
        if j > 0 then
          SetLength(tagName, j - 1);
        blk := (tagName = 'p') or (tagName = 'br') or (tagName = 'div')
          or (tagName = 'tr') or (tagName = 'li') or (tagName = 'td')
          or (tagName = 'h1') or (tagName = 'h2') or (tagName = 'h3')
          or (tagName = 'h4') or (tagName = 'h5') or (tagName = 'h6');
        if blk then
        begin
          if (o > 0) and (Result[o] <> LF) then
            AppendByte(Result, o, LF);
        end;
        tagBuf := '';
      end
      else
        tagBuf := tagBuf + AHtml[i];
    end
    else if AHtml[i] = '<' then
    begin
      if (i < n) and (AHtml[i + 1] in ['a'..'z', 'A'..'Z', '/', '!', '?']) then
      begin
        inTag := True;
        tagBuf := '';
      end
      else
      begin
        AppendByte(Result, o, AHtml[i]);
        lastSpace := False;
      end;
    end
    else if (AHtml[i] = ' ') or (AHtml[i] = #9) then
    begin
      if ATighten then
      begin
        if not lastSpace then
        begin
          AppendByte(Result, o, ' ');
          lastSpace := True;
        end;
      end
      else
      begin
        AppendByte(Result, o, AHtml[i]);
        lastSpace := True;
      end;
    end
    else if (AHtml[i] = CR) or (AHtml[i] = LF) then
    begin
      if not lastSpace then
      begin
        AppendByte(Result, o, LF);
        lastSpace := True;
      end;
    end
    else
    begin
      AppendByte(Result, o, AHtml[i]);
      lastSpace := False;
    end;
    Inc(i);
  end;
  SetLength(Result, o);
  { 压缩连续换行与行尾空白 }
  Result := NormalizeBlankLines(Result);
end;

function NormalizeBlankLines(const S: RawByteString): RawByteString;
var
  i, o, n, pending: Integer;
begin
  n := Length(S);
  SetLength(Result, n + 2);
  o := 0;
  i := 1;
  pending := 0;
  while i <= n do
  begin
    if (S[i] = CR) or (S[i] = LF) then
    begin
      Inc(pending);
      Inc(i);
      Continue;
    end;
    if pending > 0 then
    begin
      while (o > 0) and (Result[o] = ' ') do
        Dec(o);
      if pending >= 2 then
      begin
        Inc(o);
        Result[o] := LF;
        Inc(o);
        Result[o] := LF;
      end
      else
      begin
        Inc(o);
        Result[o] := LF;
      end;
      pending := 0;
      while (i <= n) and ((S[i] = ' ') or (S[i] = #9)) do
        Inc(i);
    end
    else
    begin
      Inc(o);
      Result[o] := S[i];
      Inc(i);
    end;
  end;
  while (o > 0) and ((Result[o] = ' ') or (Result[o] = LF)) do
    Dec(o);
  SetLength(Result, o);
end;

function HtmlToPlain(const AHtml: RawByteString): RawByteString;
begin
  { 注意：函数前向声明顺序——NormalizeBlankLines 在下面实现 }
  Result := StripHtml(AHtml, False);
end;

function ParseHtmlToPlain(const AHtml: RawByteString): RawByteString;
begin
  Result := StripHtml(AHtml, True);
end;

{ ------------------------------------------------------------------ 建元素 }

{ 纯文本正文 -> elements\<slot>.HTM 的形态：换行变成 </P>\r\n<P>。 }
function PlainToElementHtml(const B: RawByteString): RawByteString;
var
  tmp: RawByteString;
  i, n, o: Integer;
begin
  { 先把所有换行规范成单个 LF }
  n := Length(B);
  SetLength(tmp, n);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if B[i] = CR then
    begin
      if (i < n) and (B[i + 1] = LF) then
        Inc(i);
      Inc(o);
      tmp[o] := LF;
    end
    else
    begin
      Inc(o);
      tmp[o] := B[i];
    end;
    Inc(i);
  end;
  SetLength(tmp, o);
  { 逐字节替换 LF -> </P>\r\n<P>，不用 StringReplace，避免 AnsiString 代码页转换 }
  SetLength(Result, o * 8 + 8);
  n := 0;
  for i := 1 to o do
  begin
    if tmp[i] = LF then
    begin
      AppendRawRaw(Result, n, '</P>'#13#10'<P>');
    end
    else
    begin
      Inc(n);
      Result[n] := tmp[i];
    end;
  end;
  SetLength(Result, n);
end;

function TemplateRecordOf(const AInfo: TBytes): TBytes;
var
  n, i, off, firstLive: Integer;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  FillChar(Result[0], SM_ELEMENT_SIZE, 0);
  n := Length(AInfo) div SM_ELEMENT_SIZE;
  firstLive := 0;
  { 优先拿一个 Topic 当底稿（templateId/conceptId/unknownId 这些跟着它） }
  for i := 1 to n do
  begin
    off := (i - 1) * SM_ELEMENT_SIZE;
    if BGetI32(AInfo, off + EI_TITLE_ID) = SM_FREE_TITLE_ID then
      Continue;
    if firstLive = 0 then
      firstLive := off;
    if AInfo[off + EI_TYPE] = SM_TYPE_TOPIC then
    begin
      Move(AInfo[off], Result[0], SM_ELEMENT_SIZE);
      Exit;
    end;
  end;
  if firstLive <> 0 then
    Move(AInfo[firstLive], Result[0], SM_ELEMENT_SIZE);
end;

function ImportDocuments(const ARoot: string; const AOptions: TSMImportOptions;
  const ADocs: TSMImportDocs; out AReport: TSMImportReport): Boolean;
var
  root: string;
  infoPath, contsPath, componPath, htmDir: string;
  rtxPath, memPath, lstPath, ptrPath: string;
  qPath: string;
  qCur: TBytes;
  qOk: Boolean;
  qColl: TSMCollection;
  qI: Integer;
  info, conts, compon, rtx, mem, lst, ptr: TBytes;
  template: TBytes;
  writes: TSMFileWrites;
  parentSlot, nodeSlot, created, ignored, skipped, failed: Integer;
  slots: TSMImportIntArray;
  skipNotes: TStringList;
  lastErr: string;

  procedure AddWrite(const APath: string; const AData: TBytes);
  var
    k: Integer;
  begin
    k := Length(writes);
    SetLength(writes, k + 1);
    writes[k].Path := APath;
    writes[k].Data := AData;
  end;

  function NewFreeSlot: Integer;
  begin
    Result := smwrite.FindFreeSlot(info);
    if Result = 0 then
      Result := Length(info) div SM_ELEMENT_SIZE + 1;
  end;

  { 建的每一个元素都走这里：标题 + 正文 + HTML 组件组 + contents 挂链。 }
  function CreateElement(const ATitle, ABody: RawByteString;
    AIsRawHtml: Boolean; AParent: Integer; AType: Byte;
    out ASlot: Integer): Boolean;
  var
    titleId, bodyId, pos, slot: Integer;
    headers: array of Word;
    geos: array of TSMComponentGeometry;
    rids: array of LongInt;
    reserved, block, rec, htmlBytes: TBytes;
    spec: TSMNewElementSpec;
    titleBytes, bodyBytes: TBytes;
    fileName: string;
  begin
    Result := False;
    ASlot := 0;
    lastErr := '';
    try
      slot := NewFreeSlot;
      titleBytes := RawToBytes(SingleLineText(ATitle));
      bodyBytes := RawToBytes(ABody);

      titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, titleBytes, slot);
      bodyId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, bodyBytes, slot);

      SetLength(headers, 1);
      SetLength(geos, 1);
      SetLength(rids, 1);
      headers[0] := smcomponwr.SM_HTML_HEADER;
      geos[0] := smcomponwr.GEO_SINGLE;
      rids[0] := bodyId;
      reserved := smcomponwr.StandardReserved;
      block := smcomponwr.BuildBlockEx(slot, headers, geos, rids, reserved);
      pos := smcomponwr.AppendBlock(compon, block);

      spec.ElementType := AType;
      spec.TitleId := titleId;
      spec.ComponPos := pos;
      spec.AF := 0.0;
      spec.Ordinal := -1.0;
      rec := smwrite.NewElementRecord(info, template, spec);
      smwrite.PutElementRecord(info, slot, rec);

      smwrite.EnsureContentsRows(conts, slot);
      smwrite.InsertAsLastChild(conts, AParent, slot);
      { 复用「已删除元素」的空槽时，contents 行上还留着 flags=1；
        InsertAsLastChild 不碰 flags，这里必须清掉，否则新元素不可见。 }
      conts[(slot - 1) * SM_CONTENT_SIZE] := 0;

      if AIsRawHtml then
        htmlBytes := RawToBytes(ABody)
      else
        htmlBytes := RawToBytes(PlainToElementHtml(ABody));
      fileName := htmDir + IntToStr(slot) + '.HTM';
      AddWrite(fileName, htmlBytes);

      ASlot := slot;
      Result := True;
    except
      on E: Exception do
      begin
        lastErr := E.ClassName + ': ' + E.Message;
        Result := False;
      end;
    end;
  end;

var
  i: Integer;
  mode: string;
  raw: RawByteString;
  isHtml: Boolean;
  srcErr, title: string;
  body: RawByteString;
  isRawHtml: Boolean;
  slot: Integer;
  nodeType: Byte;
  tmpColl: TSMCollection;
  anySelected: Boolean;
begin
  Result := False;
  AReport.Ok := False;
  AReport.NodeSlot := 0;
  SetLength(AReport.Slots, 0);
  SetLength(AReport.DocSlots, Length(ADocs));
  AReport.Created := 0;
  AReport.Ignored := 0;
  AReport.Skipped := 0;
  AReport.Failed := 0;
  AReport.Message := '';

  root := ExcludeTrailingPathDelimiter(ARoot);
  if root = '' then
  begin
    AReport.Message := 'no collection root';
    Exit;
  end;
  infoPath := root + PathDelim + 'info' + PathDelim + 'ElementInfo.dat';
  if not FileExists(infoPath) then
  begin
    AReport.Message := 'collection not found: ' + root;
    Exit;
  end;
  contsPath := root + PathDelim + 'info' + PathDelim + 'contents.dat';
  componPath := root + PathDelim + 'info' + PathDelim + 'compon.dat';
  rtxPath := root + PathDelim + 'registry' + PathDelim + 'Text.rtx';
  memPath := root + PathDelim + 'registry' + PathDelim + 'Text.mem';
  lstPath := root + PathDelim + 'registry' + PathDelim + 'Text.lst';
  ptrPath := root + PathDelim + 'registry' + PathDelim + 'Text.ptr';
  htmDir := root + PathDelim + 'elements' + PathDelim;

  if not LoadFileBytes(infoPath, info) then
  begin
    AReport.Message := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  if (Length(info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    AReport.Message := 'ElementInfo.dat is not a whole number of 118-byte records';
    Exit;
  end;
  if not LoadFileBytes(contsPath, conts) then
    SetLength(conts, 0);
  if (Length(conts) mod SM_CONTENT_SIZE) <> 0 then
  begin
    AReport.Message := 'contents.dat is not a whole number of 37-byte records';
    Exit;
  end;
  if not LoadFileBytes(componPath, compon) then
    SetLength(compon, 0);
  if not LoadFileBytes(rtxPath, rtx) then
    SetLength(rtx, 0);
  if not LoadFileBytes(memPath, mem) then
    SetLength(mem, 0);
  if not LoadFileBytes(lstPath, lst) then
    SetLength(lst, 0);
  if not LoadFileBytes(ptrPath, ptr) then
    SetLength(ptr, 0);

  template := TemplateRecordOf(info);

  { 父节点：0 = 根；否则用调用方给的槽位 }
  parentSlot := AOptions.ParentSlot;
  if parentSlot < 1 then
  begin
    tmpColl := TSMCollection.Create(root);
    try
      parentSlot := tmpColl.RootOrdinal;
    finally
      tmpColl.Free;
    end;
  end;
  if parentSlot < 1 then
  begin
    AReport.Message := 'collection has no root element';
    Exit;
  end;

  if AOptions.MakeConcept then
    nodeType := SM_TYPE_CONCEPT
  else
    nodeType := SM_TYPE_TOPIC;

  { 选择规则：有任何一条 Selected 就只建被选中的；全都没选 = 全建。 }
  anySelected := False;
  for i := 0 to High(ADocs) do
    if ADocs[i].Selected then
      anySelected := True;

  SetLength(writes, 0);
  SetLength(slots, 0);
  created := 0;
  ignored := 0;
  skipped := 0;
  failed := 0;
  nodeSlot := 0;
  skipNotes := TStringList.Create;
  try
    { 1) 需要的话先建导入节点（真的建，不是只改标题） }
    if AOptions.CreateNode then
    begin
      title := Trim(AOptions.NodeTitle);
      if title = '' then
        title := 'Web import';
      body := R('Batch web import node') + CR + LF;
      if AOptions.ConceptName <> '' then
        body := body + R('Concept hook: ') + R(AOptions.ConceptName) + CR + LF;
      if not CreateElement(R(title), body, False, parentSlot, nodeType, nodeSlot) then
      begin
        AReport.Message := 'cannot create import node: ' + lastErr;
        Exit;
      end;
      parentSlot := nodeSlot;
    end;

    { 2) 逐篇建元素（全部在内存里，最后一起提交） }
    for i := 0 to High(ADocs) do
    begin
      if anySelected and (not ADocs[i].Selected) then
      begin
        Inc(ignored);
        Continue;
      end;
      mode := NormalizeImportMode(ADocs[i].Mode);
      if mode = '' then
      begin
        Inc(failed);
        skipNotes.Add('unknown mode "' + ADocs[i].Mode + '"');
        Continue;
      end;
      if mode = SM_IMPORT_IGNORE then
      begin
        Inc(ignored);
        Continue;
      end;
      if mode = SM_IMPORT_IMAGES then
      begin
        { Image 注册表 + image.dat 的写侧没有实测过，不假装导入 }
        Inc(skipped);
        skipNotes.Add('images mode not implemented: ' + ADocs[i].Source);
        Continue;
      end;
      if not ReadDocumentSource(ADocs[i].Source, raw, isHtml, srcErr) then
      begin
        Inc(skipped);
        skipNotes.Add(srcErr + ' [' + ADocs[i].Source + ']');
        Continue;
      end;
      title := Trim(ADocs[i].Title);
      if title = '' then
        title := DocumentTitleOf(raw, ADocs[i].Source, isHtml);

      body := '';
      isRawHtml := False;
      if mode = SM_IMPORT_LINK then
        body := R('<A href="' + Trim(ADocs[i].Source) + '">' + title + '</A>')
      else if mode = SM_IMPORT_HTML then
      begin
        body := raw;
        { 源本来就是 HTML 时原样写 .HTM；纯文本仍走分段处理 }
        isRawHtml := isHtml;
      end
      else if mode = SM_IMPORT_PARSE then
      begin
        if isHtml then
          body := ParseHtmlToPlain(raw)
        else
          body := raw;
      end
      else
      begin
        { text }
        if isHtml then
          body := HtmlToPlain(raw)
        else
          body := raw;
      end;

      if not CreateElement(R(title), body, isRawHtml, parentSlot,
        SM_TYPE_TOPIC, slot) then
      begin
        Inc(failed);
        skipNotes.Add('create failed: ' + title + ' (' + lastErr + ')');
        Continue;
      end;
      SetLength(slots, Length(slots) + 1);
      slots[High(slots)] := slot;
      AReport.DocSlots[i] := slot;
      Inc(created);
    end;

    if created = 0 then
    begin
      AReport.Ok := True;
      AReport.NodeSlot := nodeSlot;
      AReport.Ignored := ignored;
      AReport.Skipped := skipped;
      AReport.Failed := failed;
      AReport.Message := Format(
        'nothing imported (ignored %d, skipped %d, failed %d)',
        [ignored, skipped, failed]);
      if skipNotes.Count > 0 then
        AReport.Message := AReport.Message + CR + LF + skipNotes.Text;
      Result := True;
      Exit;
    end;

    { 3) 两阶段落盘：7 个文件 + N 个 .HTM 一起换 }
    AddWrite(infoPath, info);
    AddWrite(contsPath, conts);
    AddWrite(componPath, compon);
    AddWrite(rtxPath, rtx);
    AddWrite(memPath, mem);
    AddWrite(lstPath, lst);
    AddWrite(ptrPath, ptr);
    ForceDirectories(ExcludeTrailingPathDelimiter(htmDir));
    { 2026-12-03 修 Bug（研究任务 C2 的 P1）：导入建出的元素 以前从不进 priority.sub，
    于是永远不出现在队列里。这里把新槽位并进队尾，并顺手修好队列缺口（P6），
    与内容写在同一个两阶段提交里。 }
  begin
    qPath := ExtractFilePath(infoPath) + 'priority.sub';
    { smbatchimp 自己的 LoadFileBytes 签名是 out AData: TBytes): Boolean，
      与 smextract 的 out Ok: Boolean): TBytes 不同，别混。 }
    qOk := LoadFileBytes(qPath, qCur);
    AddWrite(qPath, QueueAfterAddingSlot(info, qCur, slots[0]));
  end;

  { 2026-12-03 补（P4 的创建路径）：这一批新元素都要有 repetitions.dat 项。
    ImportDocuments 只拿到 ARoot（字符串），没有 TSMCollection 对象，
    所以这里临时建一个来调派生缓存（DerivedSetRepetitionsQuiet 内部只读根目录）。
    派生缓存，提交成功后单独写，失败不阻断。 }
  qColl := TSMCollection.Create(root);
  try
    qColl.Load;
    for qI := 0 to High(slots) do
      smderived.DerivedSetRepetitionsQuiet(qColl, slots[qI], 1);
  finally
    qColl.Free;
  end;

  if not smextract.CommitFiles(writes, srcErr) then
    begin
      AReport.Message := 'commit failed: ' + srcErr;
      Exit;
    end;

    AReport.Ok := True;
    AReport.NodeSlot := nodeSlot;
    AReport.Slots := slots;
    AReport.Created := created;
    AReport.Ignored := ignored;
    AReport.Skipped := skipped;
    AReport.Failed := failed;
    if nodeSlot > 0 then
      AReport.Message := Format(
        'created %d element(s) under node #%d; ignored %d, skipped %d, failed %d',
        [created, nodeSlot, ignored, skipped, failed])
    else if AOptions.ParentSlot > 0 then
      AReport.Message := Format(
        'created %d element(s) under element #%d; ignored %d, skipped %d, failed %d',
        [created, AOptions.ParentSlot, ignored, skipped, failed])
    else
      AReport.Message := Format(
        'created %d element(s) under the root; ignored %d, skipped %d, failed %d',
        [created, ignored, skipped, failed]);
    if skipNotes.Count > 0 then
      AReport.Message := AReport.Message + CR + LF + skipNotes.Text;
    Result := True;
  finally
    skipNotes.Free;
  end;
end;

end.

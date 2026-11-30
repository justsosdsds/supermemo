unit smcomponwr;
{ compon.dat 组件块写入。

  这是 units\smcompon.pas 的写侧对应物：smcompon 只读，本单元负责把新的
  组件组（component group）构建成字节，并追加到 compon.dat 缓冲区末尾。
  smcompon.pas 一个字节都不改，只 uses 它取 ComponentSize / 参数块偏移常量 /
  COMPONENT_MAGIC，保证读写两侧共用同一张偏移表。

  ── 组结构（写） ──────────────────────────────────────────────────
    +0   Word    0xD431                      COMPONENT_MAGIC
    +2   Word    length = 11 + skip + Σsize - 4
    +4   LongInt dummy                       低字节 = 槽位号，高位实测为 0
    +8   Byte    组件数 n
    +9   Word    skip                        实测恒 43
    +11  43 字节 参数块（含阅读位置）
    +54  n 个组件，尺寸由类型头决定：size = (type_header shr 8) + 3

  ── 组件尺寸 ──────────────────────────────────────────────────────
    HTML   0x1C0D -> 31    Text 0x2200 -> 37    Image 0x1902 -> 28
    Sound  0x3003 -> 51    Video 0x1F04 -> 34    Shape 0x1B0x -> 30
    Rtf    0x1D0C -> 32    Spell 0x2201 -> 37
    尺寸一律走 smcompon.ComponentSize，不在本单元硬编码，避免两处漂移。

  ── 组件字段偏移（8 种类型共用同一张表，已用 21 组 / 1020 组件往返验证）──
    +0  Word     类型头
    +2  Byte     unknown1        原版恒 0
    +3  SmallInt left
    +5  SmallInt top
    +7  SmallInt width
    +9  SmallInt height
    +11 Byte     displayAt
    +17 Byte     isFullHtml      仅 HTML 有语义；其他类型原版也是 0
    +20 LongInt  registryId      指向 registry\Text.mem 的成员号（2 字节头 + 18）

  ── 43 字节参数块的标准形态（逐字节对照 EXTEST_base slot2 @0x9bd）────
    +0  05 00 00 FF 01    前 5 字节固定（本单元的 RES_HEAD）
    +5  18 个 0
    +23 01                Scaled；写 0 时原版不认这一组参数
    +24 19 个 0           ReadPointStart/Length/Component/ScrollTop 全 0

    验证方式（见 tools\testcomponwr.pas 第 3 节）：
      把 C:\supermemo\systems\EXTEST_base 复制到临时目录，读 info\compon.dat，
      smcompon.ParseGroup(Data, $9BD) 取出 Group.Reserved（43 字节），
      与 StandardReserved 做逐字节比较，43/43 相同、偏移 23 处为 0x01。
      另外 21 个组里的 13 个也是这一形态（其余 8 个的差异只在 +0..+4 那 5 字节，
      见 ReportReservedVariants 的实测记录），+23 一律为 1。

  ── 阅读位置（参数块内偏移，直接复用 smcompon 的 RP_* 常量）──────────
    +23  Byte     Scaled
    +24  LongInt  ReadPointStart      正文纯文本字符偏移
    +28  Word     ReadPointLength     选择长度
    +30  Byte     ReadPointComponent  组件号，0 = 没有阅读点
    +35  LongInt  ReadPointScrollTop

  ── 追加约定 ──────────────────────────────────────────────────────
    AppendBlock 只把新块接在缓冲区末尾，对已有字节不做任何读写以外的事情；
    实测原版 compon.dat 里组是首尾相接、不做 4 字节对齐的。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, smcompon;

type
  ESMComponWriteError = class(Exception);

  TSMComponentGeometry = record
    Left, Top, Width, Height: SmallInt;
    DisplayAt: Byte;
    IsFullHtml: Boolean;
  end;

  TSMGeometryArray = array of TSMComponentGeometry;
  TSMWordArray = array of Word;
  TSMLongIntArray = array of LongInt;

  TSMReadPoint = record
    Scaled: Byte;         { 通常 1 }
    Start: LongInt;
    Length: Word;
    Component: Byte;      { 0 = 没有阅读点 }
    ScrollTop: LongInt;
  end;

const
  { 参数块长度：与 smcompon.ParseGroup 的 Skip 一致 }
  SM_RESERVED_SIZE = 43;

  { 常用类型头；其余类型直接用数值即可 }
  SM_HTML_HEADER  = $1C0D;
  SM_IMAGE_HEADER = $1902;

  { 组件内字段偏移 }
  CO_TYPE_HEADER   = 0;
  CO_UNKNOWN1      = 2;
  CO_LEFT          = 3;
  CO_TOP           = 5;
  CO_WIDTH         = 7;
  CO_HEIGHT        = 9;
  CO_DISPLAY_AT    = 11;
  CO_IS_FULL_HTML  = 17;
  CO_REGISTRY_ID   = 20;      { = 2 + 18 }

  { 参数块前 5 字节的固定形态（EXTEST_base slot2 @0x9bd 实测） }
  RES_HEAD: array[0..4] of Byte = ($05, $00, $00, $FF, $01);
  RES_SCALED_BYTE = $01;

  { 标准几何：实测 8/11 元素一致 }
  GEO_SINGLE: TSMComponentGeometry =
    (Left: 100; Top: 200; Width: 9700; Height: 9300; DisplayAt: 255; IsFullHtml: True);
  GEO_CLOZE_Q: TSMComponentGeometry =
    (Left: 100; Top: 57; Width: 9701; Height: 7848; DisplayAt: 255; IsFullHtml: True);
  GEO_CLOZE_A: TSMComponentGeometry =
    (Left: 100; Top: 7961; Width: 4989; Height: 1495; DisplayAt: 223; IsFullHtml: True);

{ 43 字节标准参数块：05 00 00 FF 01 + 18 个 0 + 01 + 19 个 0 }
function StandardReserved: TBytes;

{ 一个 31 字节 HTML 组件：2 字节类型头 + 29 字节 HTML17 负载。
  registryId 落在组件内 +20。 }
function BuildHtmlComponent(const Geo: TSMComponentGeometry;
  RegistryId: LongInt): TBytes;

{ 任意类型组件：尺寸由 ComponentSize(TypeHeader) 决定，字段偏移同上表。
  isFullHtml 只在 TypeHeader = $1C0D 时写入 +17（其他类型原版该字节也是 0）。 }
function BuildComponent(const Geo: TSMComponentGeometry; RegistryId: LongInt;
  TypeHeader: Word): TBytes;

{ 返回改了阅读位置的副本；入参 Reserved 不被修改。
  要求 Reserved 长度 >= RP_SCROLL + 4（= 39，标准 43 字节满足）。 }
function SetReadPointInReserved(const Reserved: TBytes;
  const RP: TSMReadPoint): TBytes;

{ 从参数块里按偏移读出阅读位置（与 smcompon.ParseGroup 等价，供写侧自检用）。 }
function ReadPointOfReserved(const Reserved: TBytes; out RP: TSMReadPoint): Boolean;

{ 不带阅读点（全 0）的阅读位置 }
function NoReadPoint: TSMReadPoint;

{ 构建完整组件块。SlotNo 写进 dummy，必须是 0..255。
  Geos 与 RegistryIds 一一对应，长度必须相同且不为 0。
  返回长度恒等于 4 + length，构造完会校验，不满足就抛 ESMComponWriteError。 }
function BuildBlock(SlotNo: Integer; const Geos: array of TSMComponentGeometry;
  const RegistryIds: array of LongInt; const Reserved: TBytes): TBytes;

{ 同上，但每个组件的类型头可以不同（≥ 2 字节头的任意类型，如 HTML + Image）。
  TypeHeaders / Geos / RegistryIds 三者长度必须相同。 }
function BuildBlockEx(SlotNo: Integer; const TypeHeaders: array of Word;
  const Geos: array of TSMComponentGeometry;
  const RegistryIds: array of LongInt; const Reserved: TBytes): TBytes;

{ 把块追加到 compon.dat 缓冲区末尾，返回该块的起始偏移（写进元素记录 +6）。
  不做 4 字节对齐；已有字节一个都不动，只在末尾增长。 }
function AppendBlock(var ComponData: TBytes; const Block: TBytes): Integer;

{ 校验：buf 是否能被 smcompon.ScanGroups 完整铺满——
  组一个接一个、末组恰好结束在缓冲区末尾（无残留）、没有 inconsistent / truncated。
  Detail 由调用方创建，本函数只往里面 Add 行。 }
function VerifyTiling(const Data: TBytes; out Detail: TStringList): Boolean;

{ ---- 小工具（测试与调用方都会用到） ---- }

function SliceBytes(const Data: TBytes; Pos, Count: Integer): TBytes;
function BytesEqual(const A, B: TBytes): Boolean;
function BytesToHex(const B: TBytes): string;
function BlockLengthOf(const Block: TBytes): Word;      { 块 +2 的 length 字段 }
function BlockSpanOf(const Block: TBytes): Integer;     { 4 + length }
function ReadPointToStr(const RP: TSMReadPoint): string;

implementation

const
  { 参数块里 +5 .. +22 的 18 个 0 }
  RES_ZEROS_A = 18;
  { 参数块里 +24 .. +42 的 19 个 0 }
  RES_ZEROS_B = 19;

{ ------------------------------------------------------------------ 字节工具 }

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function SliceBytes(const Data: TBytes; Pos, Count: Integer): TBytes;
begin
  SetLength(Result, 0);
  if (Pos < 0) or (Count <= 0) or (Pos + Count > Length(Data)) then
    Exit;
  SetLength(Result, Count);
  Move(Data[Pos], Result[0], Count);
end;

function BytesEqual(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
            ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function BytesToHex(const B: TBytes): string;
const
  HEX = '0123456789ABCDEF';
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(B) do
    Result := Result + HEX[(B[i] shr 4) + 1] + HEX[(B[i] and $0F) + 1];
end;

function BlockLengthOf(const Block: TBytes): Word;
begin
  if Length(Block) < 4 then
    raise ESMComponWriteError.Create('block shorter than 4 bytes');
  Result := GetU16(Block, 2);
end;

function BlockSpanOf(const Block: TBytes): Integer;
begin
  Result := 4 + BlockLengthOf(Block);
end;

function NoReadPoint: TSMReadPoint;
begin
  Result.Scaled := RES_SCALED_BYTE;
  Result.Start := 0;
  Result.Length := 0;
  Result.Component := 0;
  Result.ScrollTop := 0;
end;

function ReadPointToStr(const RP: TSMReadPoint): string;
begin
  Result := Format('scaled=%d start=%d length=%d component=%d scrollTop=%d',
    [RP.Scaled, RP.Start, RP.Length, RP.Component, RP.ScrollTop]);
end;

{ ------------------------------------------------------------------ 参数块 }

function StandardReserved: TBytes;
var
  i: Integer;
begin
  SetLength(Result, SM_RESERVED_SIZE);
  FillChar(Result[0], SM_RESERVED_SIZE, 0);
  for i := 0 to High(RES_HEAD) do
    Result[i] := RES_HEAD[i];
  { +5 起 18 个 0 已经在 FillChar 里了，这里只把 +23 的 Scaled 写成 1 }
  Result[RP_SCALED] := RES_SCALED_BYTE;
  { 自检：布局常量必须落在约定位置，否则后面全部偏移都错。
    +5..+22 = 18 个 0，+23 = Scaled，+24..+42 = 19 个 0（含 ReadPoint 四个字段
    与 +39 之后 4 个未知 0）。 }
  if (RP_SCALED <> 5 + RES_ZEROS_A) or
     (RP_START <> RP_SCALED + 1) or
     (RP_START + RES_ZEROS_B <> SM_RESERVED_SIZE) or
     (RP_LENGTH <> RP_START + 4) or
     (RP_COMPONENT <> RP_LENGTH + 2) or
     (RP_SCROLL <> RP_COMPONENT + 5) or
     (RP_SCROLL + 4 > SM_RESERVED_SIZE) then
    raise ESMComponWriteError.Create('reserved-area offset constants drifted');
end;

function SetReadPointInReserved(const Reserved: TBytes;
  const RP: TSMReadPoint): TBytes;
begin
  if Length(Reserved) < RP_SCROLL + 4 then
    raise ESMComponWriteError.CreateFmt(
      'reserved block too short: %d bytes, need at least %d',
      [Length(Reserved), RP_SCROLL + 4]);
  { 显式复制：TBytes 是引用计数的动态数组，直接 Result := Reserved 会让
    两个变量共享同一块内存，改副本就改了调用方的数组。 }
  SetLength(Result, Length(Reserved));
  Move(Reserved[0], Result[0], Length(Reserved));
  Result[RP_SCALED] := RP.Scaled;
  PutI32(Result, RP_START, RP.Start);
  PutU16(Result, RP_LENGTH, RP.Length);
  Result[RP_COMPONENT] := RP.Component;
  PutI32(Result, RP_SCROLL, RP.ScrollTop);
end;

function ReadPointOfReserved(const Reserved: TBytes; out RP: TSMReadPoint): Boolean;
begin
  Result := False;
  RP := NoReadPoint;
  RP.Scaled := 0;
  if Length(Reserved) < RP_SCROLL + 4 then
    Exit;
  RP.Scaled := Reserved[RP_SCALED];
  RP.Start := GetI32(Reserved, RP_START);
  RP.Length := GetU16(Reserved, RP_LENGTH);
  RP.Component := Reserved[RP_COMPONENT];
  RP.ScrollTop := GetI32(Reserved, RP_SCROLL);
  Result := True;
end;

{ ------------------------------------------------------------------ 组件 }

function BuildComponent(const Geo: TSMComponentGeometry; RegistryId: LongInt;
  TypeHeader: Word): TBytes;
var
  size: Integer;
begin
  size := ComponentSize(TypeHeader);
  if size < CO_DISPLAY_AT + 1 then
    raise ESMComponWriteError.CreateFmt(
      'type header $%.4x gives %d-byte component, too small to hold geometry',
      [TypeHeader, size]);
  SetLength(Result, size);
  FillChar(Result[0], size, 0);
  PutU16(Result, CO_TYPE_HEADER, TypeHeader);
  Result[CO_UNKNOWN1] := 0;
  PutU16(Result, CO_LEFT, Word(Geo.Left));
  PutU16(Result, CO_TOP, Word(Geo.Top));
  PutU16(Result, CO_WIDTH, Word(Geo.Width));
  PutU16(Result, CO_HEIGHT, Word(Geo.Height));
  Result[CO_DISPLAY_AT] := Geo.DisplayAt;
  { isFullHtml 只有 HTML 组件有这个语义；其他类型原版该字节也是 0，
    所以只在 HTML 上写，避免给 image/sound 之类塞进无意义的值。 }
  if (TypeHeader = SM_HTML_HEADER) and (size > CO_IS_FULL_HTML) then
    if Geo.IsFullHtml then
      Result[CO_IS_FULL_HTML] := 1
    else
      Result[CO_IS_FULL_HTML] := 0;
  if size >= CO_REGISTRY_ID + 4 then
    PutI32(Result, CO_REGISTRY_ID, RegistryId);
end;

function BuildHtmlComponent(const Geo: TSMComponentGeometry;
  RegistryId: LongInt): TBytes;
begin
  Result := BuildComponent(Geo, RegistryId, SM_HTML_HEADER);
  { 31 = 2 字节类型头 + 29 字节 HTML17；不符说明类型头写错了 }
  if Length(Result) <> (SM_HTML_HEADER shr 8) + 3 then
    raise ESMComponWriteError.CreateFmt(
      'html component should be 31 bytes, got %d', [Length(Result)]);
end;

{ ------------------------------------------------------------------ 组 }

function BuildBlockEx(SlotNo: Integer; const TypeHeaders: array of Word;
  const Geos: array of TSMComponentGeometry;
  const RegistryIds: array of LongInt; const Reserved: TBytes): TBytes;
var
  n, k, skipLen, compTotal, lengthField, total, cursor: Integer;
  parts: array of TBytes;
begin
  n := Length(Geos);
  if n <= 0 then
    raise ESMComponWriteError.Create('a component group needs at least 1 component');
  if Length(RegistryIds) <> n then
    raise ESMComponWriteError.CreateFmt(
      'RegistryIds has %d entries but Geos has %d', [Length(RegistryIds), n]);
  if Length(TypeHeaders) <> n then
    raise ESMComponWriteError.CreateFmt(
      'TypeHeaders has %d entries but Geos has %d', [Length(TypeHeaders), n]);
  if (SlotNo < 0) or (SlotNo > $FF) then
    raise ESMComponWriteError.CreateFmt(
      'SlotNo must be 0..255 (it lands in the low byte of dummy), got %d', [SlotNo]);
  skipLen := Length(Reserved);
  if skipLen > High(Word) then
    raise ESMComponWriteError.CreateFmt('reserved block too long: %d', [skipLen]);

  { 1. 先把每个组件造好，顺便累加 Σsize }
  SetLength(parts, n);
  compTotal := 0;
  for k := 0 to n - 1 do
  begin
    parts[k] := BuildComponent(Geos[k], RegistryIds[k], TypeHeaders[k]);
    Inc(compTotal, Length(parts[k]));
  end;

  { 2. length = 11 + skip + Σsize - 4 }
  lengthField := 11 + skipLen + compTotal - 4;
  if lengthField > High(Word) then
    raise ESMComponWriteError.CreateFmt(
      'group length %d exceeds the 16-bit length field', [lengthField]);
  total := 4 + lengthField;

  { 3. 拼接 }
  SetLength(Result, total);
  FillChar(Result[0], total, 0);
  PutU16(Result, 0, COMPONENT_MAGIC);
  PutU16(Result, 2, Word(lengthField));
  PutI32(Result, 4, SlotNo);            { dummy：低字节是槽位号，高位 0 }
  Result[8] := Byte(n);
  PutU16(Result, 9, Word(skipLen));
  if skipLen > 0 then
    Move(Reserved[0], Result[11], skipLen);

  cursor := 11 + skipLen;
  for k := 0 to n - 1 do
  begin
    Move(parts[k][0], Result[cursor], Length(parts[k]));
    Inc(cursor, Length(parts[k]));
  end;

  { 4. 断言：最终长度 = 4 + length，且拼完刚好用尽缓冲区。不满足就抛异常。 }
  if Length(Result) <> 4 + lengthField then
    raise ESMComponWriteError.CreateFmt(
      'assembled %d bytes but 4 + length says %d', [Length(Result), 4 + lengthField]);
  if cursor <> Length(Result) then
    raise ESMComponWriteError.CreateFmt(
      'component payload filled %d bytes, group holds %d', [cursor, Length(Result)]);
end;

function BuildBlock(SlotNo: Integer; const Geos: array of TSMComponentGeometry;
  const RegistryIds: array of LongInt; const Reserved: TBytes): TBytes;
var
  headers: TSMWordArray;
  k: Integer;
begin
  SetLength(headers, Length(Geos));
  for k := 0 to High(headers) do
    headers[k] := SM_HTML_HEADER;
  Result := BuildBlockEx(SlotNo, headers, Geos, RegistryIds, Reserved);
end;

{ ------------------------------------------------------------------ 追加 }

function AppendBlock(var ComponData: TBytes; const Block: TBytes): Integer;
var
  oldLen, blockLen, declared: Integer;
begin
  blockLen := Length(Block);
  if blockLen < 11 then
    raise ESMComponWriteError.CreateFmt('block too short: %d bytes', [blockLen]);
  if GetU16(Block, 0) <> COMPONENT_MAGIC then
    raise ESMComponWriteError.CreateFmt(
      'block does not start with $%.4x magic', [COMPONENT_MAGIC]);
  declared := 4 + GetU16(Block, 2);
  if blockLen <> declared then
    raise ESMComponWriteError.CreateFmt(
      'block is %d bytes but its length field says %d', [blockLen, declared]);

  oldLen := Length(ComponData);
  SetLength(ComponData, oldLen + blockLen);   { SetLength 保留原有字节 }
  Move(Block[0], ComponData[oldLen], blockLen);
  Result := oldLen;
end;

{ ------------------------------------------------------------------ 校验 }

function VerifyTiling(const Data: TBytes; out Detail: TStringList): Boolean;
var
  groups: TSMComponentGroups;
  pos, i: Integer;
begin
  Result := True;
  groups := ScanGroups(Data);
  pos := 0;
  if Length(Data) = 0 then
  begin
    Detail.Add('empty buffer');
    Exit(False);
  end;
  if Length(groups) = 0 then
  begin
    Detail.Add('no component group recognised at offset 0');
    Exit(False);
  end;
  for i := 0 to High(groups) do
  begin
    Detail.Add(Format('group %2d pos=%-6d length=%-4d span=%-4d slot=%d n=%d skip=%d layout=%s',
      [i, groups[i].Pos, groups[i].LengthField, groups[i].Span, groups[i].Slot,
       groups[i].Count, groups[i].Skip, groups[i].Layout]));
    if groups[i].Layout = 'inconsistent' then
    begin
      Detail.Add(Format('  ! group %d: declared length %d disagrees with real component sizes',
        [i, groups[i].LengthField]));
      Result := False;
    end
    else if groups[i].Layout = 'truncated' then
    begin
      Detail.Add(Format('  ! group %d: truncated (ran past end of buffer)', [i]));
      Result := False;
    end;
    Inc(pos, groups[i].Span);
  end;
  if pos <> Length(Data) then
  begin
    Detail.Add(Format('  ! scan stopped at %d of %d bytes, %d bytes left over',
      [pos, Length(Data), Length(Data) - pos]));
    Result := False;
  end
  else
    Detail.Add(Format('tiled exactly: %d groups cover all %d bytes, 0 residue',
      [Length(groups), Length(Data)]));
end;

end.

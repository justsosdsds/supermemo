unit smcompon;
{ compon.dat 读取：组件组与组件。

结构（已用 23 个集合、1020 个组件实证）

  组件组：
    +0   Word   0xD431
    +2   Word   length        数据长度；整组占 4 + length
    +4   LongInt dummy        低字节是历史槽位号（0 表示模板库组）
    +8   Byte   组件数 n
    +9   Word   skip          实测恒 43
    +11  skip 字节 参数块      含阅读位置
    +11+skip   n 个组件，每个尺寸由类型头决定

  组件尺寸
    size = (type_header >> 8) + 3

    HTML   0x1C0D -> 31      Text  0x2200 -> 37      Image 0x1902 -> 28
    Sound  0x3003 -> 51      Video 0x1F04 -> 34      Shape 0x1B0x -> 30
    Rtf    0x1D0C -> 32      Spell 0x2201 -> 37

  组件头（31 字节的 HTML 为例）
    +0  Word 类型头
    +2  Byte unknown1
    +3  SmallInt left
    +5  SmallInt top
    +7  SmallInt width
    +9  SmallInt height
    +11 Byte displayAt
    +17 Byte isFullHtml
    +20 LongInt registryId      指向 registry\Text.mem 的成员号

  组头长度字段
    length = 11 + skip + Σsize - 4

早期版本假设「组件固定 31 字节、length == 50 + n*31」，
那只对纯 HTML 组成立，会把含非 HTML 组件的组整组丢弃。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TSMComponent = record
    TypeHeader: Word;
    TypeName: string;
    Size: Integer;
    RegistryId: LongInt;
    Left, Top, Width, Height: SmallInt;
    DisplayAt: Byte;
    TypeByte: Byte;
    IsFullHtml: Boolean;
  end;
  TSMComponents = array of TSMComponent;

  TSMComponentGroup = record
    Pos: Integer;
    LengthField: Word;
    Span: Integer;
    Slot: Byte;
    Count: Byte;
    Skip: Word;
    Reserved: TBytes;
    Components: TSMComponents;
    Layout: string;          { per-type / agree / empty / truncated / inconsistent }
    { 阅读位置，来自参数块 }
    ReadPointScaled: Byte;
    ReadPointStart: LongInt;
    ReadPointLength: Word;
    ReadPointComponent: Byte;
    ReadPointScrollTop: LongInt;
  end;
  TSMComponentGroups = array of TSMComponentGroup;

const
  COMPONENT_MAGIC = $D431;
  RP_SCALED = 23;      { 参数块内偏移 }
  RP_START = 24;
  RP_LENGTH = 28;
  RP_COMPONENT = 30;
  RP_SCROLL = 35;

function ComponentSize(TypeHeader: Word): Integer;
function ComponentTypeName(TypeHeader: Word): string;
function RegistryOffsetOf(TypeHeader: Word): Integer;
function ParseGroup(const Data: TBytes; Pos: Integer; out Group: TSMComponentGroup): Boolean;
function ScanGroups(const Data: TBytes): TSMComponentGroups;
function LoadComponFile(const Path: string; out Data: TBytes): Boolean;

{ 从 compon.dat 里按元素记录的 componPos 找到该元素的第一个 HTML 组件，
  返回其 registryId；找不到返回 0。 }
function FirstHtmlRegistryId(const Data: TBytes; ComponPos: Integer): LongInt;

implementation

function ComponentSize(TypeHeader: Word): Integer;
begin
  { 高字节 + 3：高字节是 payload 长度减 2，加上 2 字节类型头 }
  Result := (TypeHeader shr 8) + 3;
end;

function ComponentTypeName(TypeHeader: Word): string;
begin
  case TypeHeader of
    $1C0D: Result := 'html';
    $2200: Result := 'text';
    $1D0C: Result := 'rtf';
    $2201: Result := 'spelling';
    $1902: Result := 'image';
    $3003: Result := 'sound';
    $1F04: Result := 'video';
    $1B05, $1B06, $1B07: Result := 'shape';
  else
    Result := 'unknown';
  end;
end;

function RegistryOffsetOf(TypeHeader: Word): Integer;
begin
  { 各类型的 registryId 都在自己的 +18；组件内绝对偏移 = 2 + 18 = 20 }
  if ComponentSize(TypeHeader) >= 22 then
    Result := 2 + 18
  else
    Result := -1;
end;

function LoadComponFile(const Path: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(Path) then
    Exit;
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Data[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function ParseGroup(const Data: TBytes; Pos: Integer; out Group: TSMComponentGroup): Boolean;
var
  magic: Word;
  compStart, cursor, k, size, needed, used: Integer;
  header: Word;
  allHtml: Boolean;
begin
  Result := False;
  FillChar(Group, SizeOf(Group), 0);
  if (Pos < 0) or (Pos + 11 > Length(Data)) then
    Exit;

  Move(Data[Pos], magic, 2);
  if magic <> COMPONENT_MAGIC then
    Exit;

  Move(Data[Pos + 2], Group.LengthField, 2);
  Move(Data[Pos + 4], Group.Slot, 1);
  { dummy 的低字节就是槽位号；先取字节再覆盖 }
  Group.Slot := Data[Pos + 4];
  Group.Count := Data[Pos + 8];
  Move(Data[Pos + 9], Group.Skip, 2);
  Group.Pos := Pos;
  Group.Span := 4 + Group.LengthField;

  if Pos + 11 + Group.Skip > Length(Data) then
  begin
    Group.Layout := 'truncated';
    Exit;
  end;
  SetLength(Group.Reserved, Group.Skip);
  if Group.Skip > 0 then
    Move(Data[Pos + 11], Group.Reserved[0], Group.Skip);

  { 阅读位置 }
  if Group.Skip >= RP_SCROLL + 4 then
  begin
    Group.ReadPointScaled := Group.Reserved[RP_SCALED];
    Move(Group.Reserved[RP_START], Group.ReadPointStart, 4);
    Move(Group.Reserved[RP_LENGTH], Group.ReadPointLength, 2);
    Group.ReadPointComponent := Group.Reserved[RP_COMPONENT];
    Move(Group.Reserved[RP_SCROLL], Group.ReadPointScrollTop, 4);
  end;

  SetLength(Group.Components, 0);
  if Group.Count = 0 then
  begin
    Group.Layout := 'empty';
    Result := True;
    Exit;
  end;

  compStart := Pos + 11 + Group.Skip;
  cursor := compStart;
  SetLength(Group.Components, Group.Count);
  allHtml := True;
  for k := 0 to Group.Count - 1 do
  begin
    if cursor + 2 > Length(Data) then
    begin
      SetLength(Group.Components, k);
      Group.Layout := 'truncated';
      Result := True;
      Exit;
    end;
    Move(Data[cursor], header, 2);
    size := ComponentSize(header);
    if (cursor + size > Length(Data)) or (size < 3) then
    begin
      SetLength(Group.Components, k);
      Group.Layout := 'truncated';
      Result := True;
      Exit;
    end;

    Group.Components[k].TypeHeader := header;
    Group.Components[k].TypeName := ComponentTypeName(header);
    Group.Components[k].Size := size;
    Group.Components[k].TypeByte := Data[cursor + 2];
    Move(Data[cursor + 3], Group.Components[k].Left, 2);
    Move(Data[cursor + 5], Group.Components[k].Top, 2);
    Move(Data[cursor + 7], Group.Components[k].Width, 2);
    Move(Data[cursor + 9], Group.Components[k].Height, 2);
    Group.Components[k].DisplayAt := Data[cursor + 11];
    if size >= 22 then
      Move(Data[cursor + 20], Group.Components[k].RegistryId, 4)
    else
      Group.Components[k].RegistryId := 0;
    if size >= 18 then
      Group.Components[k].IsFullHtml := Data[cursor + 17] <> 0
    else
      Group.Components[k].IsFullHtml := False;
    if header <> $1C0D then
      allHtml := False;

    Inc(cursor, size);
  end;

  { 校验：实际消耗是否与 length 声明一致 }
  used := cursor - (Pos + 11);
  needed := Group.LengthField - 7;
  if used = needed then
  begin
    if allHtml then
      Group.Layout := 'agree'      { 全 HTML 时两种模型等价 }
    else
      Group.Layout := 'per-type';
  end
  else
    Group.Layout := 'inconsistent';

  Result := True;
end;

function ScanGroups(const Data: TBytes): TSMComponentGroups;
var
  pos: Integer;
  g: TSMComponentGroup;
  n: Integer;
begin
  SetLength(Result, 0);
  pos := 0;
  n := 0;
  while pos + 4 <= Length(Data) do
  begin
    if not ParseGroup(Data, pos, g) then
      Break;
    if g.Span <= 0 then
      Break;
    SetLength(Result, n + 1);
    Result[n] := g;
    Inc(n);
    Inc(pos, g.Span);
  end;
end;

function FirstHtmlRegistryId(const Data: TBytes; ComponPos: Integer): LongInt;
var
  g: TSMComponentGroup;
  k: Integer;
begin
  Result := 0;
  if ComponPos < 0 then
    Exit;
  if not ParseGroup(Data, ComponPos, g) then
    Exit;
  for k := 0 to High(g.Components) do
    if g.Components[k].TypeHeader = $1C0D then
    begin
      Result := g.Components[k].RegistryId;
      Exit;
    end;
end;

end.

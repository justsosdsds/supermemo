unit smmedia;

{ 媒体注册表（registry\Image.* / Sound.* / Video.*）的读取与写入。

  全部结构来自对原版 SuperMemo 19 的实验，不是推测：
  用 C:\supermemo\sm19.exe 打开 EXTEST 的 ASCII 副本，把一张 PNG 从剪贴板
  粘进元素窗口（Ctrl+V → "Do you want to create an image component?" → Yes →
  "Image registry / New name" → OK），再对比插入前后的文件。原版自己写出的
  记录（样本备份在 C:\sm19media\GT1_afterpaste）如下：

    Image.mem   30 字节/条，与 Text.mem 完全同布局
      +0   int32 useCount      引用次数
      +4   byte  linkType      2 = 内容存 elements\<slot>.<ext>；0 = 墓碑
      +10  int32 rtxOffset     Image.rtx 里的一基偏移
      +14  int32 rtxLength     名字字节 + 1(NUL) + 4(成员号) + 1(0x01)
      +18  int32 lstRelated    Image.lst 引用链起始节点号（一基），0 = 无
      +22  int32 fileSlot      ELEMENTS 子目录里的文件槽位号
      +26  int32 extra         实测恒 0（Text / Image 都是 0，语义未解）
    成员号 = mem 里的一基行号；删除成员只把记录改成墓碑（use/link/off/lst/slot
    清零、rtxLength 保留），后面的成员号不会前移。

    Image.rtx   记录 = <名字字节> 0x00 <int32 成员号> 0x01，没有文件头，
                第一条从偏移 1 开始（一基）。
                原版删除成员时把整段名字字节填成 0x02（Text.rtx 里那些
                成片的 0x02 就是历次删除留下的空洞）。

    Image.lst   8 字节/节点：+0 int32 使用它的元素槽位（一基），+4 int32 下一节点。
                节点只追加、原版删除时不回收（会留下孤儿节点）。

    Image.ptr   4 字节/成员，只存成员号，顺序 = 成员名字节的无符号排序。
                墓碑成员会从 ptr 里移除（Text 里 useCount=0 但还活着、link<>0
                的成员仍留在 ptr）。

    elements\<slot>.<ext>   文件本体。原版按槽位号找文件（扩展名从目录里扫），
                所以扩展名不写在 mem 记录里。实测：
                  registry\Image.mem  +22 = 7  ->  elements\7.jpg
                  registry\Image.mem  +22 = 9  ->  elements\9.bmp
                （help 说 ELEMENTS 会按每层 40 个文件分目录，大集合里可能是
                 elements\<a>\<b>\<c>\<slot>.<ext>；本单元查找时递归兜底。）

    info\emptyslots.dat   空闲文件槽位表，int32 数组。实测 EXTEST = [9, 7]，
                原版粘图时取走 7；把那张图删掉后它又变成 [9]（槽位 9 被回收）。
                新建媒体优先从这里取槽位。

    <name>.Kno  头 12 字节 = int32 Total, int32 Memorized,
                int32 AllocatedFileSpaceSlots（官方文档字段顺序，实测 EXTEST
                11/10/9，元素 1..13 里 11 个活元素、文件槽位用到 8、空闲 7/9）。
                新槽位超出这个数时把它抬到新槽位，免得原版下次分配撞车。

  与 smtextreg 的关系：那边只处理 linkType=3 的内联文本，本单元只处理
  linkType=2 的文件型成员；两边共用 30 字节记录的头 22 字节语义。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, smcollection;

type
  TSMMediaKind = (mkImage, mkSound, mkVideo);

  TSMMediaItem = record
    Member: Integer;   { 1-based registry member id }
    Name: string;      { 成员文本（通常是文件名） }
    FilePath: string;  { 实际文件路径（集合内 elements\ 下） }
    Size: Integer;     { 文件字节数；文件缺失时 0 }
  end;
  TSMMediaItems = array of TSMMediaItem;

const
  MEDIA_FAMILY: array[TSMMediaKind] of string =
    ('Image', 'Sound', 'Video');

  { mem 记录布局 }
  SM_MEDIA_MEMREC = 30;
  SM_MEDIA_LSTREC = 8;
  SM_MEDIA_PTRREC = 4;
  SM_MEDIA_RTX_TRAIL = 6;       { NUL + int32 成员号 + 0x01 }
  SM_MEDIA_LINK_FILE = 2;       { 内容在 elements\ 里（粘贴图片用这个） }
  SM_MEDIA_LINK_IMPORT = 5;     { 从磁盘导入的文件：成员文本是完整源路径 }
  SM_MEDIA_LINK_DEAD = 0;       { 墓碑 }

  SM_MM_USE_COUNT   = 0;
  SM_MM_LINK_TYPE   = 4;
  SM_MM_RTX_OFFSET  = 10;
  SM_MM_RTX_LENGTH  = 14;
  SM_MM_LST_RELATED = 18;
  SM_MM_FILE_SLOT   = 22;
  SM_MM_EXTRA       = 26;

  SM_RTX_HOLE = $02;            { 原版删除成员后填的字节 }

{ 列出集合里所有某类媒体成员（跳过墓碑）。
  返回 False 表示该族注册表不存在或长度为 0（集合里没有这种媒体）。
  文件缺失的成员仍会列出，Size=0、FilePath=''。 }
function ListMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Items: TSMMediaItems): Boolean;

{ 取某个媒体成员的实际文件路径。
  成员非法 / 是墓碑 / 文件找不到时返回 False，Path=''。 }
function MediaFilePath(ACollection: TSMCollection; Kind: TSMMediaKind;
  Member: Integer; out Path: string): Boolean;

{ 添加一个媒体文件：复制进集合 + 注册成员，返回 member id。
  成功时 Member = 新成员号（= 旧 mem 记录数 + 1）。
  失败时不改动集合里的任何文件（先在内存里算完再落盘）。 }
function AddMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  const SourceFile: string; out Member: Integer; out Message: string): Boolean;

{ 删除一个媒体成员。行为对齐原版实测：
  mem 记录变墓碑（use/link/off/lst/slot 清零，rtxLength 保留）、
  rtx 里对应的名字字节填 0x02、ptr 去掉成员号、elements 里的文件删掉、
  槽位写回 emptyslots.dat。lst 节点保持原样（原版也不回收）。 }
function DeleteMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  Member: Integer; out Message: string): Boolean;

{ ---- 给测试和上层单元复用的辅助函数 ---- }

{ 该族的四个注册表文件名（不含路径），如 'Image' }
function FamilyName(Kind: TSMMediaKind): string;

{ 读 / 写一个注册表族。Data 为 nil 表示文件不存在。 }
function ReadMediaRegistry(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
function WriteMediaRegistry(ACollection: TSMCollection; Kind: TSMMediaKind;
  const Mem, Rtx, Lst, Ptr: TBytes): Boolean;

{ mem 记录数（含墓碑）。 }
function MediaRecordCount(const Mem: TBytes): Integer;

{ 解析一条 mem 记录（Member 是一基，越界返回 False）。 }
function ParseMediaRecord(const Mem, Rtx: TBytes; Member: Integer;
  out UseCount, LinkType, RtxOffset, RtxLength, LstRelated, FileSlot,
  Extra: Integer; out Name: string): Boolean;

{ 某槽位在 elements\ 下的文件名（'7.jpg'），找不到返回 ''。递归兜底。 }
function FindSlotFileName(ACollection: TSMCollection; Slot: Integer): string;

{ 扫描 elements\（含子目录）得到已用的最大槽位号；空目录返回 0。 }
function MaxUsedFileSlot(ACollection: TSMCollection): Integer;

{ info\emptyslots.dat 的 int32 列表。文件不存在返回空数组。 }
function ReadEmptySlots(ACollection: TSMCollection): TIntArray;
procedure WriteEmptySlots(ACollection: TSMCollection; const Slots: TIntArray);

implementation

type
  TMediaRec = record
    UseCount, LinkType, RtxOffset, RtxLength, LstRelated, FileSlot, Extra: Integer;
  end;

{ ------------------------------------------------------------------ 小工具 }

function GetI32(const D: TBytes; Off: Integer): Integer; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: Integer); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function ConcatBytes(const A, B: TBytes): TBytes;
var
  na, nb: Integer;
begin
  na := Length(A);
  nb := Length(B);
  SetLength(Result, na + nb);
  if na > 0 then
    Move(A[0], Result[0], na);
  if nb > 0 then
    Move(B[0], Result[na], nb);
end;

function BytesOf(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function StringOfBytes(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

{ 无符号字节序比较，和 Text.ptr 的排序一致。 }
function CompareBytes(const A, B: TBytes): Integer;
var
  i, n: Integer;
begin
  n := Length(A);
  if Length(B) < n then
    n := Length(B);
  for i := 0 to n - 1 do
    if A[i] <> B[i] then
    begin
      if A[i] < B[i] then
        Exit(-1)
      else
        Exit(1);
    end;
  if Length(A) = Length(B) then
    Result := 0
  else if Length(A) < Length(B) then
    Result := -1
  else
    Result := 1;
end;

function ReadAll(const Path: string; out Data: TBytes): Boolean;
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

{ 先写临时文件再改名：中途失败不会留下半个注册表。 }
function WriteAll(const Path: string; const Data: TBytes): Boolean;
var
  fs: TFileStream;
  tmp: string;
begin
  Result := False;
  tmp := Path + '.smnew';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(Data) > 0 then
        fs.WriteBuffer(Data[0], Length(Data));
    finally
      fs.Free;
    end;
    if FileExists(Path) then
      DeleteFile(Path);
    Result := RenameFile(tmp, Path);
    if not Result then
      DeleteFile(tmp);
  except
    on E: Exception do
    begin
      if FileExists(tmp) then
        DeleteFile(tmp);
    end;
  end;
end;

function SizeOfFile(const Path: string): Integer;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(Path) then
    Exit;
  try
    fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
end;

function RegPath(ACollection: TSMCollection; Kind: TSMMediaKind;
  const Ext: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'registry' +
    PathDelim + FamilyName(Kind) + Ext;
end;

function ElementsPath(ACollection: TSMCollection): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'elements' + PathDelim;
end;

function InfoPath(ACollection: TSMCollection; const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' + PathDelim + AName;
end;

function FamilyName(Kind: TSMMediaKind): string;
begin
  Result := MEDIA_FAMILY[Kind];
end;

{ ------------------------------------------------------------------ 解析 }

function MediaRecordCount(const Mem: TBytes): Integer;
begin
  Result := Length(Mem) div SM_MEDIA_MEMREC;
end;

procedure DecodeRec(const Mem: TBytes; Rec: Integer; out R: TMediaRec);
var
  off: Integer;
begin
  off := Rec * SM_MEDIA_MEMREC;
  R.UseCount := GetI32(Mem, off + SM_MM_USE_COUNT);
  R.LinkType := Mem[off + SM_MM_LINK_TYPE];
  R.RtxOffset := GetI32(Mem, off + SM_MM_RTX_OFFSET);
  R.RtxLength := GetI32(Mem, off + SM_MM_RTX_LENGTH);
  R.LstRelated := GetI32(Mem, off + SM_MM_LST_RELATED);
  R.FileSlot := GetI32(Mem, off + SM_MM_FILE_SLOT);
  R.Extra := GetI32(Mem, off + SM_MM_EXTRA);
end;

procedure EncodeRec(var Mem: TBytes; Rec: Integer; const R: TMediaRec);
var
  off: Integer;
begin
  off := Rec * SM_MEDIA_MEMREC;
  FillChar(Mem[off], SM_MEDIA_MEMREC, 0);
  PutI32(Mem, off + SM_MM_USE_COUNT, R.UseCount);
  Mem[off + SM_MM_LINK_TYPE] := Byte(R.LinkType);
  PutI32(Mem, off + SM_MM_RTX_OFFSET, R.RtxOffset);
  PutI32(Mem, off + SM_MM_RTX_LENGTH, R.RtxLength);
  PutI32(Mem, off + SM_MM_LST_RELATED, R.LstRelated);
  PutI32(Mem, off + SM_MM_FILE_SLOT, R.FileSlot);
  PutI32(Mem, off + SM_MM_EXTRA, R.Extra);
end;

function MemberName(const Rtx: TBytes; const R: TMediaRec): string;
var
  start, n: Integer;
begin
  Result := '';
  if (R.RtxOffset < 1) or (R.RtxLength < SM_MEDIA_RTX_TRAIL) then
    Exit;
  start := R.RtxOffset - 1;
  n := R.RtxLength - SM_MEDIA_RTX_TRAIL;
  if (n <= 0) or (start >= Length(Rtx)) then
    Exit;
  if start + n > Length(Rtx) then
    n := Length(Rtx) - start;
  SetLength(Result, n);
  Move(Rtx[start], Result[1], n);
end;

function ParseMediaRecord(const Mem, Rtx: TBytes; Member: Integer;
  out UseCount, LinkType, RtxOffset, RtxLength, LstRelated, FileSlot,
  Extra: Integer; out Name: string): Boolean;
var
  R: TMediaRec;
begin
  Result := False;
  UseCount := 0; LinkType := 0; RtxOffset := 0; RtxLength := 0;
  LstRelated := 0; FileSlot := 0; Extra := 0; Name := '';
  if (Member < 1) or (Member > MediaRecordCount(Mem)) then
    Exit;
  DecodeRec(Mem, Member - 1, R);
  UseCount := R.UseCount;
  LinkType := R.LinkType;
  RtxOffset := R.RtxOffset;
  RtxLength := R.RtxLength;
  LstRelated := R.LstRelated;
  FileSlot := R.FileSlot;
  Extra := R.Extra;
  Name := MemberName(Rtx, R);
  Result := True;
end;

function IsLive(const R: TMediaRec): Boolean;
begin
  { 墓碑：link=0 且 slot=0。原版删除后 use/off/lst 也清零，只保留 rtxLength。 }
  Result := (R.LinkType <> SM_MEDIA_LINK_DEAD) and (R.FileSlot > 0);
end;

{ ------------------------------------------------------------------ elements\ }

function SlotFromFileName(const AName: string; out Slot: Integer): Boolean;
var
  i: Integer;
  s: string;
begin
  Result := False;
  Slot := 0;
  i := 1;
  while (i <= Length(AName)) and (AName[i] in ['0'..'9']) do
    Inc(i);
  if (i = 1) or (i > Length(AName)) or (AName[i] <> '.') then
    Exit;
  s := Copy(AName, 1, i - 1);
  if not TryStrToInt(s, Slot) then
    Exit;
  Result := Slot > 0;
end;

function FindSlotFileInDir(const Dir: string; Slot: Integer; Depth: Integer): string;
var
  sr: TSearchRec;
  rc, n: Integer;
  sub, full, want: string;
begin
  Result := '';
  if Depth < 0 then
    Exit;
  want := IntToStr(Slot);
  rc := FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr);
  if rc <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) = 0 then
      begin
        if SlotFromFileName(sr.Name, n) and (n = Slot) then
        begin
          Result := IncludeTrailingPathDelimiter(Dir) + sr.Name;
          Exit;
        end;
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  { 没找到就递归下一层：大集合的 ELEMENTS 会分子目录 }
  if Depth = 0 then
    Exit;
  rc := FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr);
  if rc <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) = 0 then
        Continue;
      full := IncludeTrailingPathDelimiter(Dir) + sr.Name;
      Result := FindSlotFileInDir(full, Slot, Depth - 1);
      if Result <> '' then
        Exit;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function FindSlotFileName(ACollection: TSMCollection; Slot: Integer): string;
var
  p: string;
begin
  Result := '';
  if Slot <= 0 then
    Exit;
  p := FindSlotFileInDir(ElementsPath(ACollection), Slot, 2);
  if p <> '' then
    Result := ExtractFileName(p);
end;

function MaxUsedFileSlot(ACollection: TSMCollection): Integer;

  procedure ScanDir(const Dir: string; Depth: Integer; var MaxSlot: Integer);
  var
    sr: TSearchRec;
    rc, n: Integer;
    full: string;
  begin
    if Depth < 0 then
      Exit;
    rc := FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr);
    if rc <> 0 then
      Exit;
    try
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
          Continue;
        if (sr.Attr and faDirectory) <> 0 then
        begin
          if Depth > 0 then
          begin
            full := IncludeTrailingPathDelimiter(Dir) + sr.Name;
            ScanDir(full, Depth - 1, MaxSlot);
          end;
        end
        else if SlotFromFileName(sr.Name, n) and (n > MaxSlot) then
          MaxSlot := n;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;

var
  m: Integer;
begin
  m := 0;
  ScanDir(ElementsPath(ACollection), 2, m);
  Result := m;
end;

{ ------------------------------------------------------------------ emptyslots }

function ReadEmptySlots(ACollection: TSMCollection): TIntArray;
var
  data: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  if not ReadAll(InfoPath(ACollection, 'emptyslots.dat'), data) then
    Exit;
  n := Length(data) div 4;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32(data, i * 4);
end;

procedure WriteEmptySlots(ACollection: TSMCollection; const Slots: TIntArray);
var
  data: TBytes;
  i: Integer;
begin
  SetLength(data, Length(Slots) * 4);
  for i := 0 to High(Slots) do
    PutI32(data, i * 4, Slots[i]);
  WriteAll(InfoPath(ACollection, 'emptyslots.dat'), data);
end;

{ ------------------------------------------------------------------ Kno }

function KnoPath(ACollection: TSMCollection): string;
begin
  Result := ExcludeTrailingPathDelimiter(ACollection.Root) + '.Kno';
  { TSMCollection.Root 是集合目录；Kno 与目录同级、同名 }
end;

{ 新槽位超出 AllocatedFileSpaceSlots 时把它抬上去。
  只改 +8 的 int32，其余字节原样保留；Kno 太短或数值离谱就不碰。 }
procedure BumpAllocatedSlots(ACollection: TSMCollection; NewSlot: Integer);
var
  data: TBytes;
  alloc: Integer;
begin
  if NewSlot <= 0 then
    Exit;
  if not ReadAll(KnoPath(ACollection), data) then
    Exit;
  if Length(data) < 12 then
    Exit;
  alloc := GetI32(data, 8);
  if (alloc < 0) or (alloc > 100000000) then
    Exit;
  { 实测 EXTEST：文件槽位用到 8，Kno 里是 9，emptyslots = [9, 7]。
    也就是说这个字段是“下一个可分配槽位”。占用了 slot 之后必须让它
    严格大于 slot，否则原版认为该槽位还没分配，加载媒体时会当成空文件
    （实测：slot 9 / alloc 9 时原版能找到文件却渲染成空白）。 }
  if NewSlot >= alloc then
  begin
    PutI32(data, 8, NewSlot + 1);
    WriteAll(KnoPath(ACollection), data);
  end;
end;

{ ------------------------------------------------------------------ 读写注册表 }

function ReadMediaRegistry(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
var
  ok: Boolean;
begin
  ok := True;
  if not ReadAll(RegPath(ACollection, Kind, '.mem'), Mem) then
  begin
    SetLength(Mem, 0);
    ok := False;
  end;
  if not ReadAll(RegPath(ACollection, Kind, '.rtx'), Rtx) then
    SetLength(Rtx, 0);
  if not ReadAll(RegPath(ACollection, Kind, '.lst'), Lst) then
    SetLength(Lst, 0);
  if not ReadAll(RegPath(ACollection, Kind, '.ptr'), Ptr) then
    SetLength(Ptr, 0);
  Result := ok;
end;

function WriteMediaRegistry(ACollection: TSMCollection; Kind: TSMMediaKind;
  const Mem, Rtx, Lst, Ptr: TBytes): Boolean;
begin
  Result := WriteAll(RegPath(ACollection, Kind, '.mem'), Mem)
    and WriteAll(RegPath(ACollection, Kind, '.rtx'), Rtx)
    and WriteAll(RegPath(ACollection, Kind, '.lst'), Lst)
    and WriteAll(RegPath(ACollection, Kind, '.ptr'), Ptr);
end;

{ ------------------------------------------------------------------ ptr 排序 }

function PtrIds(const Ptr: TBytes): TIntArray;
var
  i, n: Integer;
begin
  n := Length(Ptr) div SM_MEDIA_PTRREC;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32(Ptr, i * SM_MEDIA_PTRREC);
end;

function PtrIndexOf(const Ptr: TBytes; Member: Integer): Integer;
var
  ids: TIntArray;
  i: Integer;
begin
  ids := PtrIds(Ptr);
  for i := 0 to High(ids) do
    if ids[i] = Member then
      Exit(i);
  Result := -1;
end;

function PtrInsertPosition(const Ptr, Mem, Rtx: TBytes;
  const NewName: TBytes; ExcludeMember: Integer): Integer;
var
  ids: TIntArray;
  i, other: Integer;
  R: TMediaRec;
  otherName: TBytes;
begin
  ids := PtrIds(Ptr);
  for i := 0 to High(ids) do
  begin
    other := ids[i];
    if (ExcludeMember <> 0) and (other = ExcludeMember) then
      Continue;
    if (other < 1) or (other > MediaRecordCount(Mem)) then
      Continue;
    DecodeRec(Mem, other - 1, R);
    otherName := BytesOf(MemberName(Rtx, R));
    if CompareBytes(NewName, otherName) < 0 then
      Exit(i * SM_MEDIA_PTRREC);
  end;
  Result := Length(Ptr);
end;

function RemovePtrEntry(const Ptr: TBytes; Member: Integer): TBytes;
var
  ids: TIntArray;
  i, n: Integer;
begin
  ids := PtrIds(Ptr);
  SetLength(Result, 0);
  n := 0;
  for i := 0 to High(ids) do
    if ids[i] <> Member then
    begin
      SetLength(Result, (n + 1) * SM_MEDIA_PTRREC);
      PutI32(Result, n * SM_MEDIA_PTRREC, ids[i]);
      Inc(n);
    end;
end;

{ ------------------------------------------------------------------ 引用链 }

function FirstElementSlot(ACollection: TSMCollection): Integer;
var
  conts: TSMContents;
  i: Integer;
begin
  Result := 0;
  conts := ACollection.Contents;
  for i := 0 to High(conts) do
    if (conts[i].Parent = 0) and (conts[i].Flags = 0) then
      Exit(conts[i].Ordinal);
  if Length(conts) > 0 then
    Result := conts[0].Ordinal;
end;

{ ------------------------------------------------------------------ 槽位选择 }

function SlotIsUsed(ACollection: TSMCollection; Kind: TSMMediaKind;
  Slot: Integer): Boolean;
const
  FAM: array[0..4] of string = ('Text', 'Image', 'Sound', 'Video', 'Binary');
var
  mem: TBytes;
  i: Integer;
  R: TMediaRec;
  f: Integer;
begin
  Result := FindSlotFileName(ACollection, Slot) <> '';
  if Result then
    Exit;
  { 文件可能丢了，但 mem 里还记着这个槽位 }
  for f := 0 to High(FAM) do
  begin
    if FAM[f] = FamilyName(Kind) then
      Continue;
    if not ReadAll(IncludeTrailingPathDelimiter(ACollection.Root) + 'registry' +
      PathDelim + FAM[f] + '.mem', mem) then
      Continue;
    for i := 0 to MediaRecordCount(mem) - 1 do
    begin
      DecodeRec(mem, i, R);
      if R.FileSlot = Slot then
        Exit(True);
    end;
  end;
end;

function PickSlot(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Slot: Integer; out FromFreeList: Integer): Boolean;
var
  free: TIntArray;
  i, m: Integer;
begin
  Slot := 0;
  FromFreeList := -1;
  free := ReadEmptySlots(ACollection);
  for i := 0 to High(free) do
    if (free[i] > 0) and (not SlotIsUsed(ACollection, Kind, free[i])) then
    begin
      Slot := free[i];
      FromFreeList := i;
      Exit(True);
    end;
  m := MaxUsedFileSlot(ACollection);
  Slot := m + 1;
  Result := Slot > 0;
end;

{ ------------------------------------------------------------------ 对外接口 }

function ListMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Items: TSMMediaItems): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  i: Integer;
  R: TMediaRec;
  fname: string;
  n: Integer;
begin
  SetLength(Items, 0);
  Result := False;
  if not ReadMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr) then
    Exit;
  if Length(mem) = 0 then
    Exit;
  Result := True;
  n := 0;
  for i := 0 to MediaRecordCount(mem) - 1 do
  begin
    DecodeRec(mem, i, R);
    if not IsLive(R) then
      Continue;
    SetLength(Items, n + 1);
    Items[n].Member := i + 1;
    Items[n].Name := MemberName(rtx, R);
    fname := FindSlotFileName(ACollection, R.FileSlot);
    if fname <> '' then
    begin
      Items[n].FilePath := ElementsPath(ACollection) + fname;
      Items[n].Size := SizeOfFile(Items[n].FilePath);
    end
    else
    begin
      Items[n].FilePath := '';
      Items[n].Size := 0;
    end;
    Inc(n);
  end;
end;

function MediaFilePath(ACollection: TSMCollection; Kind: TSMMediaKind;
  Member: Integer; out Path: string): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  R: TMediaRec;
  fname: string;
begin
  Path := '';
  Result := False;
  if not ReadMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr) then
    Exit;
  if (Member < 1) or (Member > MediaRecordCount(mem)) then
    Exit;
  DecodeRec(mem, Member - 1, R);
  if not IsLive(R) then
    Exit;
  fname := FindSlotFileName(ACollection, R.FileSlot);
  if fname = '' then
    Exit;
  Path := ElementsPath(ACollection) + fname;
  Result := True;
end;

function AddMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  const SourceFile: string; out Member: Integer; out Message: string): Boolean;
var
  mem, rtx, lst, ptr, empties: TBytes;
  src: TBytes;
  ext, fname, dstPath: string;
  newId, newNode, slot, freeIdx, off, blobLen, insertAt, refSlot: Integer;
  nameBytes, blob, rec: TBytes;
  R: TMediaRec;
  free: TIntArray;
  i, n: Integer;
  hasElements: Boolean;
begin
  Member := 0;
  Message := '';
  Result := False;

  { ---- 1. 先把所有输入校验完，一个字节都不动 ---- }
  if not FileExists(SourceFile) then
  begin
    Message := '源文件不存在：' + SourceFile;
    Exit;
  end;
  if not ReadAll(SourceFile, src) then
  begin
    Message := '读不了源文件：' + SourceFile;
    Exit;
  end;
  if Length(src) = 0 then
  begin
    Message := '源文件是空的：' + SourceFile;
    Exit;
  end;
  ext := ExtractFileExt(SourceFile);
  if Length(ext) < 2 then
  begin
    Message := '源文件没有扩展名（注册表靠扩展名找文件）：' + SourceFile;
    Exit;
  end;
  ext := LowerCase(Copy(ext, 2, MaxInt));
  { AddMedia 把文件复制进 elements\<slot>.<ext>，所以按「粘贴图片」的语义写：
    成员文本是短文件名、linkType=2（内容在 elements/ 里）。
    原版「导入文件」是另一种语义：linkType=5，成员文本是完整源路径，
    文件留在原位置不复制。本函数不做那种事。 }
  fname := ExtractFileName(SourceFile);

  ReadMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr);
  if (Length(mem) mod SM_MEDIA_MEMREC <> 0) or
     (Length(lst) mod SM_MEDIA_LSTREC <> 0) or
     (Length(ptr) mod SM_MEDIA_PTRREC <> 0) then
  begin
    Message := Format('%s 注册表长度不是记录长度的整数倍（文件被截断）',
      [FamilyName(Kind)]);
    Exit;
  end;

  if not PickSlot(ACollection, Kind, slot, freeIdx) then
  begin
    Message := '找不到可用的文件槽位';
    Exit;
  end;
  if slot <= 0 then
  begin
    Message := '槽位号溢出';
    Exit;
  end;

  newId := MediaRecordCount(mem) + 1;
  off := Length(rtx) + 1;
  nameBytes := BytesOf(fname);
  blobLen := Length(nameBytes) + SM_MEDIA_RTX_TRAIL;

  { 有元素就把新成员挂到根元素槽位上，useCount=1（原版粘图就是这个形态）；
    空集合里没有元素可挂，就留 useCount=0 的“纯注册表成员”。 }
  refSlot := FirstElementSlot(ACollection);
  hasElements := refSlot > 0;
  if hasElements then
  begin
    newNode := Length(lst) div SM_MEDIA_LSTREC + 1;
    R.UseCount := 1;
    R.LstRelated := newNode;
  end
  else
  begin
    newNode := 0;
    R.UseCount := 0;
    R.LstRelated := 0;
  end;
  R.LinkType := SM_MEDIA_LINK_FILE;   { 文件已复制进 elements/，用 linkType=2 }
  R.RtxOffset := off;
  R.RtxLength := blobLen;
  R.FileSlot := slot;
  R.Extra := 0;

  { ---- 2. 在局部变量里拼好新内容 ---- }
  SetLength(blob, blobLen);
  if Length(nameBytes) > 0 then
    Move(nameBytes[0], blob[0], Length(nameBytes));
  blob[Length(nameBytes)] := $00;
  PutI32(blob, Length(nameBytes) + 1, newId);
  blob[blobLen - 1] := $01;

  SetLength(rec, SM_MEDIA_MEMREC);
  { 直接在本单元里编码，避免 var 参数顺序问题 }
  PutI32(rec, SM_MM_USE_COUNT, R.UseCount);
  rec[SM_MM_LINK_TYPE] := Byte(R.LinkType);
  PutI32(rec, SM_MM_RTX_OFFSET, R.RtxOffset);
  PutI32(rec, SM_MM_RTX_LENGTH, R.RtxLength);
  PutI32(rec, SM_MM_LST_RELATED, R.LstRelated);
  PutI32(rec, SM_MM_FILE_SLOT, R.FileSlot);
  PutI32(rec, SM_MM_EXTRA, R.Extra);

  insertAt := PtrInsertPosition(ptr, mem, rtx, nameBytes, 0);

  { ---- 3. 落盘：文件本体 → 四个注册表 → emptyslots → Kno ---- }
  dstPath := ElementsPath(ACollection) + IntToStr(slot) + '.' + ext;
  if not DirectoryExists(ElementsPath(ACollection)) then
  begin
    Message := '集合缺少 elements 目录：' + ElementsPath(ACollection);
    Exit;
  end;
  if not WriteAll(dstPath, src) then
  begin
    Message := '写不进媒体文件：' + dstPath;
    Exit;
  end;

  mem := ConcatBytes(mem, rec);
  rtx := ConcatBytes(rtx, blob);
  if hasElements then
  begin
    SetLength(empties, SM_MEDIA_LSTREC);
    PutI32(empties, 0, refSlot);
    PutI32(empties, 4, 0);
    lst := ConcatBytes(lst, empties);
  end;
  SetLength(empties, SM_MEDIA_PTRREC);
  PutI32(empties, 0, newId);
  n := Length(ptr) + SM_MEDIA_PTRREC;
  SetLength(ptr, n);
  if insertAt < n - SM_MEDIA_PTRREC then
    Move(ptr[insertAt], ptr[insertAt + SM_MEDIA_PTRREC],
      n - SM_MEDIA_PTRREC - insertAt);
  PutI32(ptr, insertAt, newId);

  if not WriteMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr) then
  begin
    DeleteFile(dstPath);
    Message := '写不进注册表（registry\' + FamilyName(Kind) + '.*）';
    Exit;
  end;

  { 从空闲表里拿走的槽位要删掉 }
  free := ReadEmptySlots(ACollection);
  if (freeIdx >= 0) and (freeIdx <= High(free)) then
  begin
    for i := freeIdx to High(free) - 1 do
      free[i] := free[i + 1];
    SetLength(free, Length(free) - 1);
    WriteEmptySlots(ACollection, free);
  end;
  BumpAllocatedSlots(ACollection, slot);

  Member := newId;
  Message := Format('%s 成员 %d：%s -> elements\%d.%s',
    [FamilyName(Kind), newId, fname, slot, ext]);
  Result := True;
end;

function DeleteMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  Member: Integer; out Message: string): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  R: TMediaRec;
  fname: string;
  slot, i, oldOffset, oldLen, start, n: Integer;
  free: TIntArray;
begin
  Message := '';
  Result := False;
  if not ReadMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr) then
  begin
    Message := '集合里没有 ' + FamilyName(Kind) + ' 注册表';
    Exit;
  end;
  if (Member < 1) or (Member > MediaRecordCount(mem)) then
  begin
    Message := Format('成员号越界：%d（共 %d 条）', [Member, MediaRecordCount(mem)]);
    Exit;
  end;
  DecodeRec(mem, Member - 1, R);
  if not IsLive(R) then
  begin
    Message := Format('成员 %d 已经是墓碑（已删除）', [Member]);
    Exit;
  end;
  slot := R.FileSlot;
  oldOffset := R.RtxOffset;
  oldLen := R.RtxLength;

  { ---- 1. 文件本体 ---- }
  fname := FindSlotFileName(ACollection, slot);
  if fname <> '' then
    if not DeleteFile(ElementsPath(ACollection) + fname) then
    begin
      Message := '删不掉媒体文件：' + ElementsPath(ACollection) + fname;
      Exit;
    end;

  { ---- 2. mem：墓碑（rtxLength 保留，其余清零；与原版实测一致） ---- }
  R.UseCount := 0;
  R.LinkType := SM_MEDIA_LINK_DEAD;
  R.RtxOffset := 0;
  R.LstRelated := 0;
  R.FileSlot := 0;
  EncodeRec(mem, Member - 1, R);

  { ---- 3. rtx：把本成员原来的名字字节填成 0x02（原版的做法） ---- }
  if (oldOffset >= 1) and (oldLen >= SM_MEDIA_RTX_TRAIL) then
  begin
    start := oldOffset - 1;
    n := oldLen;
    if start >= Length(rtx) then
      n := 0
    else if start + n > Length(rtx) then
      n := Length(rtx) - start;
    if n > 0 then
      FillChar(rtx[start], n, SM_RTX_HOLE);
  end;

  ptr := RemovePtrEntry(ptr, Member);

  if not WriteMediaRegistry(ACollection, Kind, mem, rtx, lst, ptr) then
  begin
    Message := '写不进注册表';
    Exit;
  end;

  { ---- 4. 槽位回收 ---- }
  free := ReadEmptySlots(ACollection);
  n := Length(free);
  SetLength(free, n + 1);
  free[n] := slot;
  WriteEmptySlots(ACollection, free);

  Message := Format('%s 成员 %d 已删除（槽位 %d 回收）',
    [FamilyName(Kind), Member, slot]);
  Result := True;
end;

end.

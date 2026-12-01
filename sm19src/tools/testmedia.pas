program testmedia;

{ 媒体注册表（units\smmedia.pas）的自测。

  用法：
    testmedia.exe <集合目录>

  <集合目录> 必须是**副本**：程序拒绝在 C:\supermemo\systems\ 下直接跑，
  因为它会往里加/删媒体文件。

  测试分五段：
    1. 读：用原版自己写入过图片的样本（C:\sm19media\GT1_afterpaste）验证
       ListMedia / MediaFilePath 能列出那张原版图，路径存在、尺寸对得上。
    2. 加：现场生成一张合法 BMP，AddMedia 进集合，逐字节核对
       Image.mem / Image.rtx / Image.lst / Image.ptr / elements\<slot>.<ext>
       / info\emptyslots.dat / <name>.Kno 的改动。
    3. 删：DeleteMedia 后核对墓碑记录、rtx 填 0x02、ptr 去条目、
       文件删除、槽位回收——全部对齐原版实测行为。
    4. 再加：确认回收的槽位会被重新用上，并把这张图留在集合里，
       供“用原版打开、Search : Images 能看到”的端到端验证。
    5. 反向用例：缺文件、越界成员号、没有该族注册表。

  编译：
    cd tools
    fpc.exe -Mobjfpc -Fu"..\units" testmedia.pas
}

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, StrUtils, smcollection, smmedia;

var
  GPass, GFail: Integer;
  GLog: TStringList;

function FileSizeOf(const APath: string): Integer; forward;
function PtrIndexOf(const Ptr: TBytes; Member: Integer): Integer; forward;
function HasMember(const AItems: TSMMediaItems; AMember: Integer): Boolean; forward;
function SlotInEmptySlots(AColl: TSMCollection; ASlot: Integer): Boolean; forward;
function SlotInEmptySlotsBefore(const A: TIntArray; ASlot: Integer): Boolean; forward;
function JoinInts(const A: TIntArray): string; forward;
function NameOfMember(const Mem, Rtx: TBytes; AMember: Integer): string; forward;

procedure Check(const AName: string; ACond: Boolean; const ADetail: string = '');
begin
  if ACond then
  begin
    Inc(GPass);
    GLog.Add('PASS  ' + AName + IfThen(ADetail <> '', '   [' + ADetail + ']', ''));
  end
  else
  begin
    Inc(GFail);
    GLog.Add('FAIL  ' + AName + IfThen(ADetail <> '', '   [' + ADetail + ']', ''));
  end;
end;

function ReadFileBytes(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(AData, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(AData[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function FileSizeOf(const APath: string): Integer;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

function BytesEqual(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function GetI32(const D: TBytes; Off: Integer): Integer;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

function NameOfMember(const Mem, Rtx: TBytes; AMember: Integer): string;
var
  off, o, n: Integer;
begin
  Result := '';
  off := (AMember - 1) * 30;
  if (AMember < 1) or (off + 30 > Length(Mem)) then
    Exit;
  o := GetI32(Mem, off + 10);
  n := GetI32(Mem, off + 14);
  if (o < 1) or (n < 6) or (o - 1 + n - 6 > Length(Rtx)) then
    Exit;
  SetLength(Result, n - 6);
  if n > 6 then
    Move(Rtx[o - 1], Result[1], n - 6);
end;

function PtrIndexOf(const Ptr: TBytes; Member: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to (Length(Ptr) div 4) - 1 do
    if GetI32(Ptr, i * 4) = Member then
      Exit(i);
end;

function HasMember(const AItems: TSMMediaItems; AMember: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(AItems) do
    if AItems[i].Member = AMember then
      Exit(True);
end;

function SlotInEmptySlots(AColl: TSMCollection; ASlot: Integer): Boolean;
var
  e: TIntArray;
  i: Integer;
begin
  Result := False;
  e := ReadEmptySlots(AColl);
  for i := 0 to High(e) do
    if e[i] = ASlot then
      Exit(True);
end;

function SlotInEmptySlotsBefore(const A: TIntArray; ASlot: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(A) do
    if A[i] = ASlot then
      Exit(True);
end;

function JoinInts(const A: TIntArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(A) do
  begin
    if i > 0 then
      Result := Result + ',';
    Result := Result + IntToStr(A[i]);
  end;
end;

function RootSlotOf(AColl: TSMCollection): Integer;
var
  c: TSMContents;
  i: Integer;
begin
  Result := 1;
  c := AColl.Contents;
  for i := 0 to High(c) do
    if (c[i].Parent = 0) and (c[i].Flags = 0) then
      Exit(c[i].Ordinal);
end;

function ElementsDir(AColl: TSMCollection): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl.Root) + 'elements' + PathDelim;
end;

function RegistryFile(AColl: TSMCollection; const AExt: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl.Root) + 'registry' +
    PathDelim + 'Image' + AExt;
end;

{ 现场造一张 24 位 BMP：左上红块、右下蓝块。纯手写，不依赖图像库。 }
procedure MakeTestBmp(const APath: string);
const
  W = 64;
  H = 48;
var
  fs: TFileStream;
  hdr: array[0..53] of Byte;
  row: array[0..W * 3 - 1] of Byte;
  x, y, rowSize, pad, imgSize, fileSize: Integer;

  procedure Put32(Off: Integer; V: LongWord);
  begin
    hdr[Off] := Byte(V and $FF);
    hdr[Off + 1] := Byte((V shr 8) and $FF);
    hdr[Off + 2] := Byte((V shr 16) and $FF);
    hdr[Off + 3] := Byte((V shr 24) and $FF);
  end;

  procedure Put16(Off: Integer; V: Word);
  begin
    hdr[Off] := Byte(V and $FF);
    hdr[Off + 1] := Byte((V shr 8) and $FF);
  end;

begin
  rowSize := ((W * 24 + 31) div 32) * 4;
  pad := rowSize - W * 3;
  imgSize := rowSize * H;
  fileSize := 54 + imgSize;
  FillChar(hdr, SizeOf(hdr), 0);
  hdr[0] := Ord('B');
  hdr[1] := Ord('M');
  Put32(2, fileSize);
  Put32(10, 54);
  Put32(14, 40);
  Put32(18, W);
  Put32(22, H);
  Put16(26, 1);
  Put16(28, 24);
  Put32(34, imgSize);
  Put32(38, 2835);
  Put32(42, 2835);

  fs := TFileStream.Create(APath, fmCreate);
  try
    fs.WriteBuffer(hdr[0], 54);
    for y := H - 1 downto 0 do      { BMP 行序自下而上 }
    begin
      FillChar(row, SizeOf(row), 0);
      for x := 0 to W - 1 do
      begin
        if (y < H div 2) and (x < W div 2) then
        begin
          row[x * 3 + 0] := 0;      { B }
          row[x * 3 + 1] := 0;      { G }
          row[x * 3 + 2] := 200;    { R }
        end
        else if (y >= H div 2) and (x >= W div 2) then
        begin
          row[x * 3 + 0] := 220;
          row[x * 3 + 1] := 60;
          row[x * 3 + 2] := 0;
        end;
      end;
      fs.WriteBuffer(row[0], W * 3);
      if pad > 0 then
      begin
        FillChar(row, pad, 0);
        fs.WriteBuffer(row[0], pad);
      end;
    end;
  finally
    fs.Free;
  end;
end;

procedure DumpMemRecord(const ATag: string; const Mem: TBytes; AMember: Integer);
var
  off, i: Integer;
  s: string;
begin
  off := (AMember - 1) * 30;
  if (AMember < 1) or (off + 30 > Length(Mem)) then
  begin
    GLog.Add(Format('  %s: member %d out of range', [ATag, AMember]));
    Exit;
  end;
  s := '';
  for i := 0 to 29 do
    s := s + IntToHex(Mem[off + i], 2);
  GLog.Add(Format('  %s member %d: use=%d link=%d off=%d len=%d lst=%d slot=%d extra=%d',
    [ATag, AMember, GetI32(Mem, off + 0), Mem[off + 4], GetI32(Mem, off + 10),
     GetI32(Mem, off + 14), GetI32(Mem, off + 18), GetI32(Mem, off + 22),
     GetI32(Mem, off + 26)]));
  GLog.Add('    raw=' + s);
end;

procedure RunReadTest(AColl: TSMCollection);
var
  items: TSMMediaItems;
  path: string;
  data: TBytes;
  ok: Boolean;
  i: Integer;
begin
  ok := ListMedia(AColl, mkImage, items);
  GLog.Add(Format('--- 1. read test: ListMedia(mkImage) -> %s, %d live member(s)',
    [BoolToStr(ok, True), Length(items)]));
  for i := 0 to High(items) do
    GLog.Add(Format('  member %d name="%s" path="%s" size=%d',
      [items[i].Member, items[i].Name, items[i].FilePath, items[i].Size]));
  if Length(items) = 0 then
  begin
    GLog.Add('  (no image member in this collection; read test skipped -' +
      ' run against C:\sm19media\GT1_afterpaste to read an original-made image)');
    Exit;
  end;
  for i := 0 to High(items) do
  begin
    Check(Format('member %d has a name', [items[i].Member]), items[i].Name <> '');
    Check(Format('member %d has a file path', [items[i].Member]), items[i].FilePath <> '');
    Check(Format('member %d file exists', [items[i].Member]),
      FileExists(items[i].FilePath));
    Check(Format('member %d size > 0', [items[i].Member]), items[i].Size > 0);
    Check(Format('MediaFilePath(member %d) matches ListMedia', [items[i].Member]),
      MediaFilePath(AColl, mkImage, items[i].Member, path) and (path = items[i].FilePath));
    { 图片文件头：JPEG FFD8 / PNG 8950 / GIF 'GI' / BMP 'BM' }
    if ReadFileBytes(items[i].FilePath, data) and (Length(data) >= 4) then
      Check(Format('member %d looks like a real image (magic bytes)', [items[i].Member]),
        ((data[0] = $FF) and (data[1] = $D8)) or
        ((data[0] = $89) and (data[1] = $50)) or
        ((data[0] = Ord('G')) and (data[1] = Ord('I'))) or
        ((data[0] = Ord('B')) and (data[1] = Ord('M'))),
        IntToHex(data[0], 2) + IntToHex(data[1], 2))
    else
      Check(Format('member %d file readable', [items[i].Member]), False);
  end;
end;

procedure RunAddTest(AColl: TSMCollection; const ABmpPath: string;
  out AddedMember: Integer);
var
  memBefore, mem, rtx, lst, ptr, ptrBefore, src, dst: TBytes;
  emptyBefore, emptyAfter: TIntArray;
  items: TSMMediaItems;
  ok, found, sorted: Boolean;
  msg, nameInRtx, fname, prevName, curName: string;
  member, rec, oldCount, slot, off, n, i, freeIdx: Integer;
  path: string;
  kno: TBytes;
  takenFromFree: Boolean;
begin
  AddedMember := 0;
  ReadFileBytes(RegistryFile(AColl, '.mem'), memBefore);
  ReadFileBytes(RegistryFile(AColl, '.ptr'), ptrBefore);
  oldCount := Length(memBefore) div 30;
  emptyBefore := ReadEmptySlots(AColl);
  GLog.Add(Format('--- 2. AddMedia test: Image.mem has %d record(s), emptyslots has %d entry(ies)',
    [oldCount, Length(emptyBefore)]));

  ok := AddMedia(AColl, mkImage, ABmpPath, member, msg);
  Check('AddMedia returns True', ok, msg);
  if not ok then
    Exit;
  AddedMember := member;
  GLog.Add('  AddMedia message: ' + msg);
  Check('new member id = old record count + 1', member = oldCount + 1,
    Format('%d vs %d', [member, oldCount + 1]));

  ReadFileBytes(RegistryFile(AColl, '.mem'), mem);
  ReadFileBytes(RegistryFile(AColl, '.rtx'), rtx);
  ReadFileBytes(RegistryFile(AColl, '.lst'), lst);
  ReadFileBytes(RegistryFile(AColl, '.ptr'), ptr);

  Check('Image.mem grew by exactly 30 bytes', Length(mem) = Length(memBefore) + 30,
    Format('%d -> %d', [Length(memBefore), Length(mem)]));
  DumpMemRecord('Image.mem', mem, member);

  rec := (member - 1) * 30;
  off := GetI32(mem, rec + 10);
  n := GetI32(mem, rec + 14);
  slot := GetI32(mem, rec + 22);
  nameInRtx := '';
  Check('linkType = 2 (file-backed)', mem[rec + 4] = 2, IntToStr(mem[rec + 4]));
  Check('rtxOffset within Image.rtx', (off >= 1) and (off <= Length(rtx)),
    IntToStr(off));
  Check('rtxLength >= 6', n >= 6, IntToStr(n));
  Check('file slot > 0', slot > 0, IntToStr(slot));
  Check('extra (+26) = 0', GetI32(mem, rec + 26) = 0);

  if (off >= 1) and (n >= 6) and (off - 1 + n <= Length(rtx)) then
  begin
    SetLength(nameInRtx, n - 6);
    if n > 6 then
      Move(rtx[off - 1], nameInRtx[1], n - 6);
    Check('rtx record name = source file name',
      nameInRtx = ExtractFileName(ABmpPath), nameInRtx);
    Check('rtx trailer byte[0] = 0x00', rtx[off - 1 + n - 6] = $00);
    Check('rtx trailer member id matches', GetI32(rtx, off - 1 + n - 5) = member,
      IntToStr(GetI32(rtx, off - 1 + n - 5)));
    Check('rtx trailer last byte = 0x01', rtx[off - 1 + n - 1] = $01);
  end
  else
    Check('rtx record layout', False, 'offset/length out of range');

  fname := FindSlotFileName(AColl, slot);
  Check('elements\<slot>.<ext> exists', fname <> '', IntToStr(slot));
  if fname <> '' then
  begin
    Check('extension preserved (.bmp)', LowerCase(ExtractFileExt(fname)) = '.bmp', fname);
    ReadFileBytes(ElementsDir(AColl) + fname, dst);
    ReadFileBytes(ABmpPath, src);
    Check('stored bytes = source bytes', BytesEqual(src, dst),
      Format('%d vs %d', [Length(src), Length(dst)]));
  end;

  Check('Image.ptr grew by 4 bytes', Length(ptr) = Length(ptrBefore) + 4,
    Format('%d -> %d', [Length(ptrBefore), Length(ptr)]));
  Check('Image.ptr contains the new member', PtrIndexOf(ptr, member) >= 0);

  { ptr 顺序 = 成员名字节的无符号排序 }
  sorted := True;
  prevName := '';
  for i := 0 to (Length(ptr) div 4) - 1 do
  begin
    curName := NameOfMember(mem, rtx, GetI32(ptr, i * 4));
    if (i > 0) and (CompareStr(prevName, curName) > 0) then
      sorted := False;
    prevName := curName;
  end;
  Check('Image.ptr is sorted by member name', sorted);

  emptyAfter := ReadEmptySlots(AColl);
  takenFromFree := False;
  for freeIdx := 0 to High(emptyBefore) do
    if emptyBefore[freeIdx] = slot then
      takenFromFree := True;
  if takenFromFree then
    Check('taken slot removed from emptyslots',
      not SlotInEmptySlots(AColl, slot), Format('slot %d', [slot]))
  else
    Check('taken slot is a brand new one (not from free list)',
      slot = MaxUsedFileSlot(AColl), IntToStr(slot));
  GLog.Add(Format('  emptyslots entries: %d -> %d', [Length(emptyBefore), Length(emptyAfter)]));

  ok := ListMedia(AColl, mkImage, items);
  Check('ListMedia still works after AddMedia', ok);
  Check('ListMedia count grew by 1', Length(items) = oldCount + 1,
    Format('%d vs %d', [Length(items), oldCount + 1]));
  found := False;
  for i := 0 to High(items) do
    if items[i].Member = member then
    begin
      found := True;
      Check('ListMedia name matches', items[i].Name = ExtractFileName(ABmpPath),
        items[i].Name);
      Check('ListMedia size matches source', items[i].Size = FileSizeOf(ABmpPath),
        Format('%d vs %d', [items[i].Size, FileSizeOf(ABmpPath)]));
    end;
  Check('ListMedia lists the new member', found);

  Check('MediaFilePath finds the new member',
    MediaFilePath(AColl, mkImage, member, path), path);
  Check('MediaFilePath path exists', FileExists(path), path);

  ReadFileBytes(ExcludeTrailingPathDelimiter(AColl.Root) + '.Kno', kno);
  if Length(kno) >= 12 then
    Check('Kno AllocatedFileSpaceSlots > new slot (next-slot semantics)', GetI32(kno, 8) > slot,
      Format('alloc=%d slot=%d', [GetI32(kno, 8), slot]))
  else
    Check('Kno readable', False);
end;

procedure RunDeleteTest(AColl: TSMCollection; AMember: Integer;
  out FreedSlot: Integer);
var
  mem, rtx, lst, ptr: TBytes;
  items: TSMMediaItems;
  slot, off, n, i: Integer;
  msg: string;
  ok: Boolean;
  allHole: Boolean;
  fname: string;
begin
  FreedSlot := 0;
  if AMember <= 0 then
  begin
    GLog.Add('--- 3. DeleteMedia test skipped (AddMedia failed)');
    Check('DeleteMedia test ran', False);
    Exit;
  end;
  ReadFileBytes(RegistryFile(AColl, '.mem'), mem);
  ReadFileBytes(RegistryFile(AColl, '.rtx'), rtx);
  slot := GetI32(mem, (AMember - 1) * 30 + 22);
  off := GetI32(mem, (AMember - 1) * 30 + 10);
  n := GetI32(mem, (AMember - 1) * 30 + 14);
  FreedSlot := slot;
  GLog.Add(Format('--- 3. DeleteMedia test: member %d (slot %d, rtx off %d len %d)',
    [AMember, slot, off, n]));

  ok := DeleteMedia(AColl, mkImage, AMember, msg);
  Check('DeleteMedia returns True', ok, msg);
  if not ok then
    Exit;
  GLog.Add('  DeleteMedia message: ' + msg);

  ReadFileBytes(RegistryFile(AColl, '.mem'), mem);
  ReadFileBytes(RegistryFile(AColl, '.rtx'), rtx);
  ReadFileBytes(RegistryFile(AColl, '.ptr'), ptr);
  DumpMemRecord('tombstone', mem, AMember);

  Check('record kept (no renumbering): mem size unchanged',
    Length(mem) = AMember * 30, Format('%d vs %d', [Length(mem), AMember * 30]));
  Check('tombstone useCount = 0', GetI32(mem, (AMember - 1) * 30 + 0) = 0);
  Check('tombstone linkType = 0', mem[(AMember - 1) * 30 + 4] = 0);
  Check('tombstone rtxOffset = 0', GetI32(mem, (AMember - 1) * 30 + 10) = 0);
  Check('tombstone lstRelated = 0', GetI32(mem, (AMember - 1) * 30 + 18) = 0);
  Check('tombstone fileSlot = 0', GetI32(mem, (AMember - 1) * 30 + 22) = 0);
  Check('tombstone keeps rtxLength', GetI32(mem, (AMember - 1) * 30 + 14) = n,
    IntToStr(GetI32(mem, (AMember - 1) * 30 + 14)));

  allHole := (off >= 1) and (n > 0) and (off - 1 + n <= Length(rtx));
  if allHole then
    for i := 0 to n - 1 do
      if rtx[off - 1 + i] <> $02 then
        allHole := False;
  Check('rtx hole filled with 0x02', allHole);

  Check('Image.ptr no longer contains the member', PtrIndexOf(ptr, AMember) < 0);
  fname := FindSlotFileName(AColl, slot);
  Check('media file deleted', fname = '');
  Check('elements\<slot>.bmp gone',
    not FileExists(ElementsDir(AColl) + IntToStr(slot) + '.bmp'));

  ok := ListMedia(AColl, mkImage, items);
  Check('ListMedia skips tombstone', (not ok) or (not HasMember(items, AMember)));

  Check('DeleteMedia twice fails cleanly',
    (not DeleteMedia(AColl, mkImage, AMember, msg)) and (msg <> ''), msg);
  Check('emptyslots got the slot back', SlotInEmptySlots(AColl, slot),
    IntToStr(slot));
end;

procedure RunReAddTest(AColl: TSMCollection; const ABmpPath: string;
  AFreedSlot: Integer; out ReAddedMember: Integer);
var
  ok: Boolean;
  msg, path: string;
  member, n, slot: Integer;
  mem: TBytes;
  freeBefore: TIntArray;
  wasFree: Boolean;
begin
  ReAddedMember := 0;
  GLog.Add('--- 4. re-add test (should take a slot from the free list)');
  freeBefore := ReadEmptySlots(AColl);
  ok := AddMedia(AColl, mkImage, ABmpPath, member, msg);
  Check('AddMedia after delete returns True', ok, msg);
  if not ok then
    Exit;
  ReAddedMember := member;
  GLog.Add('  AddMedia message: ' + msg);
  ReadFileBytes(RegistryFile(AColl, '.mem'), mem);
  n := (member - 1) * 30;
  wasFree := False;
  if n + 30 <= Length(mem) then
  begin
    slot := GetI32(mem, n + 22);
    { 回收的槽位会进 emptyslots；再次 AddMedia 时优先取空闲表里的第一个。
      EXTEST 的空闲表是 [9, 7]，删掉 9 后变 [7, 9]，所以重加会拿到 7
      而不是刚删的 9——两者都算“复用回收槽位”。 }
    wasFree := (slot = AFreedSlot) or SlotInEmptySlotsBefore(freeBefore, slot);
    Check('re-added member took a recycled slot', wasFree,
      Format('slot=%d freed=%d freeBefore=[%s]', [slot, AFreedSlot,
        JoinInts(freeBefore)]));
  end
  else
    Check('re-added member took a recycled slot', False, 'record missing');
  Check('MediaFilePath works for re-added member',
    MediaFilePath(AColl, mkImage, member, path), path);
  Check('re-added file exists', FileExists(path), path);
  GLog.Add(Format('  final state: member %d at "%s"', [member, path]));
end;

var
  coll: TSMCollection;
  collPath, bmpPath: string;
  added, readded, freed: Integer;
  soundItems: TSMMediaItems;
  member, i: Integer;
  msg: string;
begin
  GPass := 0;
  GFail := 0;
  GLog := TStringList.Create;
  try
    if ParamCount < 1 then
    begin
      WriteLn('usage: testmedia.exe <collection folder>');
      WriteLn('  (use a COPY of a collection; the test adds and deletes media)');
      Halt(2);
    end;
    collPath := ExcludeTrailingPathDelimiter(ParamStr(1));
    if Pos('supermemo\systems', LowerCase(collPath)) > 0 then
    begin
      WriteLn('refusing to touch the original systems folder: ', collPath);
      Halt(3);
    end;
    if not DirectoryExists(collPath) then
    begin
      WriteLn('no such collection folder: ', collPath);
      Halt(3);
    end;

    GLog.Add('collection: ' + collPath);
    bmpPath := IncludeTrailingPathDelimiter(GetTempDir) + 'smmedia_test.bmp';
    MakeTestBmp(bmpPath);
    GLog.Add(Format('made test BMP: %s (%d bytes)', [bmpPath, FileSizeOf(bmpPath)]));

    coll := TSMCollection.Create(collPath);
    try
      GLog.Add('root element slot = ' + IntToStr(RootSlotOf(coll)));

      RunReadTest(coll);
      RunAddTest(coll, bmpPath, added);
      RunDeleteTest(coll, added, freed);
      RunReAddTest(coll, bmpPath, freed, readded);

      GLog.Add('--- 5. negative tests');
      Check('AddMedia(missing file) fails',
        (not AddMedia(coll, mkImage, collPath + '\no_such_file.bmp', member, msg))
        and (member = 0) and (msg <> ''), msg);
      Check('MediaFilePath(bogus member) fails',
        not MediaFilePath(coll, mkImage, 9999, msg));
      Check('ListMedia(mkSound) on an empty/missing family returns False',
        not ListMedia(coll, mkSound, soundItems));

      { 可选第二步参数：把一张真实图片（png/jpg）也 AddMedia 进去并留着，
        供“用原版打开、看元素窗口渲染”的端到端验证用。 }
      if ParamCount >= 2 then
      begin
        GLog.Add('--- 6. leave a real image in the collection for the original');
        if AddMedia(coll, mkImage, ParamStr(2), member, msg) then
        begin
          GLog.Add(Format('  added member %d from "%s"', [member, ParamStr(2)]));
          GLog.Add('  (point a component at this member, then open the collection' +
            ' with the original to see it rendered)');
        end
        else
          Check('AddMedia(extra image for display test)', False, msg);
      end;
    finally
      coll.Free;
    end;

    GLog.Add('');
    GLog.Add(Format('RESULT: %d passed, %d failed', [GPass, GFail]));
    for i := 0 to GLog.Count - 1 do
      WriteLn(GLog[i]);
    if GFail > 0 then
      Halt(1);
  finally
    GLog.Free;
  end;
end.

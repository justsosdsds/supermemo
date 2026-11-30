program testcomponwr;
{ units\smcomponwr.pas 的回归测试。

  流程
    1. 把 C:\supermemo\systems\EXTEST_base 整棵复制到 %TEMP%\smcomponwr_<时间戳>
       —— 全程只碰副本，原始集合一个字节都不写。
    2. StandardReserved 与副本里 slot2 @0x9bd 的 43 字节参数块逐字节比对。
    3. 用基线里已有的 43 字节参数块反推：读出的阅读位置写回去必须还原原字节。
    4. 用基线 slot2 组的几何 + registryId 重建整组，必须与原始 85 字节逐字节相同。
    5. 构建三种块并核对尺寸：单 HTML 81/85、双 HTML 112/116、HTML+Image 109/113。
    6. 每个块都用 smcompon.ScanGroups / ParseGroup 反解析，核对类型、几何、registryId。
    7. SetReadPointInReserved 写入 Start=40/Len=1/Comp=1，ParseGroup 读回一致；
       同时确认入参参数块没有被改动。
    8. 三个块追加到副本的 compon.dat 末尾，核对前缀字节未变、偏移正确、副内铺满。
    9. 追加后的副本交给 python F:\Projects\逆向\tools\sm_component.py 验证铺满。

  输出
    所有诊断写进本程序同目录的 testcomponwr_out.txt。程序内部产生的文本一律
    ASCII（非 ASCII 字节用 \xNN 转义），python 的输出按 UTF-8 原样写入，
    所以整个文件是合法 UTF-8，不依赖控制台代码页。
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, process, smcompon, smcomponwr;

const
  BASE_COLL = 'C:\supermemo\systems\EXTEST_base';
  SLOT2_POS = $9BD;    { 单 HTML 组：length=81，参数块为 43 字节标准形态 }
  CLOZE_POS = $8D5;    { 双 HTML 组：参数块带阅读点 Start=114 / Len=1 / Comp=1 }

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;

{ ------------------------------------------------------------------ 输出 }

procedure LogRaw(const S: string);
begin
  if S = '' then
    Exit;
  LogStream.WriteBuffer(S[1], Length(S));
end;

{ 非可打印 ASCII 一律转义，保证本程序写出的字节永远是 ASCII。 }
procedure LogLine(const S: string);
var
  i: Integer;
  c: Byte;
begin
  for i := 1 to Length(S) do
  begin
    c := Ord(S[i]);
    if (c >= 32) and (c < 127) then
      LogRaw(Chr(c))
    else
      LogRaw(Format('\x%.2x', [c]));
  end;
  LogRaw(#13#10);
end;

procedure Out(const S: string);
begin
  WriteLn(S);
  LogLine(S);
end;

function Suffix(const S: string): string;
begin
  if S = '' then
    Result := ''
  else
    Result := ' -- ' + S;
end;

procedure Check(const Name: string; Cond: Boolean; const Extra: string = '');
begin
  Inc(CheckCount);
  if Cond then
    Out('  [PASS] ' + Name + Suffix(Extra))
  else
  begin
    Inc(FailCount);
    Out('  [FAIL] ' + Name + Suffix(Extra));
  end;
end;

procedure Head(const S: string);
begin
  Out('');
  Out('---- ' + S + ' ----');
end;

{ ------------------------------------------------------------------ 文件 }

procedure CopyOneFile(const Src, Dst: string);
var
  fs, fd: TFileStream;
begin
  fs := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    fd := TFileStream.Create(Dst, fmCreate);
    try
      if fs.Size > 0 then
        fd.CopyFrom(fs, fs.Size);
    finally
      fd.Free;
    end;
  finally
    fs.Free;
  end;
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  r: Integer;
begin
  if not DirectoryExists(Dst) then
    if not ForceDirectories(Dst) then
      raise Exception.CreateFmt('cannot create directory %s', [Dst]);
  r := FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr);
  if r <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(IncludeTrailingPathDelimiter(Src) + sr.Name,
          IncludeTrailingPathDelimiter(Dst) + sr.Name)
      else
        CopyOneFile(IncludeTrailingPathDelimiter(Src) + sr.Name,
          IncludeTrailingPathDelimiter(Dst) + sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

procedure SaveCompon(const Path: string; const Data: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(Path, fmCreate);
  try
    if Length(Data) > 0 then
      fs.WriteBuffer(Data[0], Length(Data));
  finally
    fs.Free;
  end;
end;

{ ------------------------------------------------------------------ 小工具 }

function GeoOf(const C: TSMComponent): TSMComponentGeometry;
begin
  Result.Left := C.Left;
  Result.Top := C.Top;
  Result.Width := C.Width;
  Result.Height := C.Height;
  Result.DisplayAt := C.DisplayAt;
  Result.IsFullHtml := C.IsFullHtml;
end;

function GeoMatches(const G: TSMComponentGeometry; const C: TSMComponent): Boolean;
begin
  Result := (C.Left = G.Left) and (C.Top = G.Top) and (C.Width = G.Width) and
    (C.Height = G.Height) and (C.DisplayAt = G.DisplayAt);
end;

function GeoSpan(const G: TSMComponentGeometry): string;
begin
  Result := Format('l=%d t=%d w=%d h=%d at=%d fullHtml=%s',
    [G.Left, G.Top, G.Width, G.Height, G.DisplayAt, BoolToStr(G.IsFullHtml, True)]);
end;

function CompSpan(const C: TSMComponent): string;
begin
  Result := Format('hdr=$%.4x %s size=%d regid=%d l=%d t=%d w=%d h=%d at=%d fullHtml=%s',
    [C.TypeHeader, C.TypeName, C.Size, C.RegistryId,
     C.Left, C.Top, C.Width, C.Height, C.DisplayAt, BoolToStr(C.IsFullHtml, True)]);
end;

{ 逐字节差异计数，附带第一个差异的位置说明。 }
function DiffBytes(const A, B: TBytes; out FirstDiff: Integer): Integer;
var
  i, n: Integer;
begin
  Result := 0;
  FirstDiff := -1;
  n := Length(A);
  if Length(B) < n then
    n := Length(B);
  for i := 0 to n - 1 do
    if A[i] <> B[i] then
    begin
      Inc(Result);
      if FirstDiff < 0 then
        FirstDiff := i;
    end;
  if Length(A) <> Length(B) then
  begin
    Inc(Result);
    if FirstDiff < 0 then
      FirstDiff := n;
  end;
end;

function OffsetHex(const Data: TBytes; Pos, Count: Integer): string;
begin
  Result := BytesToHex(SliceBytes(Data, Pos, Count));
end;

{ 跑外部命令并抓回 stdout+stderr 的原始字节。
  python 用 -X utf8 启动，所以抓到的就是 UTF-8，可以直接写进日志。 }
function RunCapture(const Exe: string; const Args: array of string;
  out Output: string): Integer;
var
  proc: TProcess;
  ms: TMemoryStream;
  buf: array[0..8191] of Byte;
  n: LongInt;
  i: Integer;
begin
  Output := '';
  Result := -1;
  ms := TMemoryStream.Create;
  proc := TProcess.Create(nil);
  try
    proc.Executable := Exe;
    for i := 0 to High(Args) do
      proc.Parameters.Add(Args[i]);
    proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    proc.Execute;
    repeat
      while proc.Output.NumBytesAvailable > 0 do
      begin
        n := proc.Output.Read(buf[0], SizeOf(buf));
        if n <= 0 then
          Break;
        ms.WriteBuffer(buf[0], n);
      end;
      Sleep(10);
    until not proc.Running;
    while proc.Output.NumBytesAvailable > 0 do
    begin
      n := proc.Output.Read(buf[0], SizeOf(buf));
      if n <= 0 then
        Break;
      ms.WriteBuffer(buf[0], n);
    end;
    Result := proc.ExitStatus;
    SetLength(Output, ms.Size);
    if ms.Size > 0 then
    begin
      ms.Position := 0;
      ms.ReadBuffer(Output[1], ms.Size);
    end;
  finally
    ms.Free;
    proc.Free;
  end;
end;

{ ================================================================== main }

var
  BaseColl, TempRoot, TempCompon, PyScript, PyArg: string;
  LogPath: string;
  BaseData, WorkData: TBytes;
  detail: TStringList;
  g, g2: TSMComponentGroup;
  stdRes, baseRes, rebuilt, slice, res2: TBytes;
  geos1, geos2, geos3: TSMGeometryArray;
  ids1, ids2, ids3: TSMLongIntArray;
  hdr3: TSMWordArray;
  blkSingle, blkCloze, blkImage, blkRP: TBytes;
  off1, off2, off3: Integer;
  rp: TSMReadPoint;
  pyOut: string;
  pyCode: Integer;
  diffCount, firstDiff, i: Integer;
  ok: Boolean;
begin
  CheckCount := 0;
  FailCount := 0;

  LogPath := ExtractFilePath(ParamStr(0)) + 'testcomponwr_out.txt';
  LogStream := TFileStream.Create(LogPath, fmCreate);
  try
    Out('=== smcomponwr regression test ===');
    Out('log: ' + LogPath);

    BaseColl := BASE_COLL;
    if ParamCount >= 1 then
      BaseColl := ParamStr(1);
    PyArg := '';
    if ParamCount >= 2 then
      PyArg := ParamStr(2);

    Out('baseline collection: ' + BaseColl);

    { ---------------------------------------------------------- 1. 复制副本 }
    Head('1. copy baseline to a temp dir (originals untouched)');
    TempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'smcomponwr_' +
      FormatDateTime('yyyymmdd_hhnnss', Now);
    Out('  TEMP_COLL=' + TempRoot);
    if not FileExists(IncludeTrailingPathDelimiter(BaseColl) + 'info\compon.dat') then
      raise Exception.CreateFmt('baseline compon.dat not found under %s', [BaseColl]);
    CopyTree(IncludeTrailingPathDelimiter(BaseColl),
      IncludeTrailingPathDelimiter(TempRoot));
    TempCompon := IncludeTrailingPathDelimiter(TempRoot) + 'info\compon.dat';
    Check('temp copy has info\compon.dat', FileExists(TempCompon), TempCompon);
    Out('  COMPON_DAT=' + TempCompon);

    if not LoadComponFile(TempCompon, BaseData) then
      raise Exception.Create('cannot read temp compon.dat');
    Out(Format('  baseline compon.dat = %d bytes', [Length(BaseData)]));

    { ------------------------------------------------- 2. 基线能否铺满 }
    Head('2. baseline tiling (smcompon.ScanGroups)');
    detail := TStringList.Create;
    try
      ok := VerifyTiling(BaseData, detail);
      for i := 0 to detail.Count - 1 do
        Out('  | ' + detail[i]);
      Check('baseline tiles exactly', ok);
    finally
      detail.Free;
    end;

    { ------------------------------- 3. StandardReserved vs 基线参数块 }
    Head('3. StandardReserved vs EXTEST_base slot2 @0x9bd');
    stdRes := StandardReserved;
    Check('StandardReserved is 43 bytes', Length(stdRes) = 43,
      Format('%d bytes', [Length(stdRes)]));
    Check('StandardReserved[23] = 0x01 (Scaled)', stdRes[RP_SCALED] = $01);
    Out('  StandardReserved = ' + BytesToHex(stdRes));

    if not ParseGroup(BaseData, SLOT2_POS, g) then
      raise Exception.CreateFmt('ParseGroup failed at 0x%x', [SLOT2_POS]);
    Out(Format('  baseline group @0x%x: length=%d span=%d slot=%d n=%d skip=%d layout=%s',
      [g.Pos, g.LengthField, g.Span, g.Slot, g.Count, g.Skip, g.Layout]));
    baseRes := g.Reserved;
    Out('  baseline Reserved = ' + BytesToHex(baseRes));
    diffCount := DiffBytes(baseRes, stdRes, firstDiff);
    Check('baseline reserved and StandardReserved are byte-identical',
      (Length(baseRes) = 43) and (diffCount = 0),
      Format('%d/%d bytes, diffs=%d, firstDiff=%d',
        [Length(baseRes), Length(stdRes), diffCount, firstDiff]));
    { 逐字节列表，便于人工复核 }
    for i := 0 to Length(stdRes) - 1 do
      if stdRes[i] <> baseRes[i] then
        Out(Format('  ! byte +%d differs: std=$%.2x base=$%.2x',
          [i, stdRes[i], baseRes[i]]));
    Out('  byte map: +0..+4 fixed head, +5..+22 zeros(18), +23 Scaled=01, +24..+42 zeros(19)');

    { ---------------------- 4. 基线已有的阅读点：读 -> 写 必须还原原字节 }
    Head('4. read-point round trip against the baseline group @0x8d5');
    if not ParseGroup(BaseData, CLOZE_POS, g2) then
      raise Exception.CreateFmt('ParseGroup failed at 0x%x', [CLOZE_POS]);
    Out(Format('  baseline group @0x%x: length=%d slot=%d n=%d types=%s,%s',
      [g2.Pos, g2.LengthField, g2.Slot, g2.Count,
       g2.Components[0].TypeName, g2.Components[1].TypeName]));
    rp := NoReadPoint;
    rp.Scaled := g2.ReadPointScaled;
    rp.Start := g2.ReadPointStart;
    rp.Length := g2.ReadPointLength;
    rp.Component := g2.ReadPointComponent;
    rp.ScrollTop := g2.ReadPointScrollTop;
    Out('  parsed read point: ' + ReadPointToStr(rp));
    Check('baseline read point is Start=114 Len=1 Comp=1 Scaled=1',
      (rp.Start = 114) and (rp.Length = 1) and (rp.Component = 1) and (rp.Scaled = 1),
      ReadPointToStr(rp));
    res2 := SetReadPointInReserved(stdRes, rp);
    diffCount := DiffBytes(res2, g2.Reserved, firstDiff);
    Check('writing that read point back reproduces the baseline 43 bytes',
      diffCount = 0, Format('diffs=%d', [diffCount]));
    Out('  baseline Reserved = ' + BytesToHex(g2.Reserved));
    Out('  rebuilt  Reserved = ' + BytesToHex(res2));
    Check('SetReadPointInReserved left its input untouched',
      BytesEqual(stdRes, StandardReserved));

    { ------------------- 5. 用基线 slot2 的几何重建整组（写 == 读的逆） }
    Head('5. rebuild baseline group @0x9bd from its parsed fields');
    if g.Count <> 1 then
      raise Exception.Create('slot2 @0x9bd should hold exactly 1 component');
    Out('  parsed component: ' + CompSpan(g.Components[0]));
    SetLength(geos1, 1);
    geos1[0] := GeoOf(g.Components[0]);
    SetLength(ids1, 1);
    ids1[0] := g.Components[0].RegistryId;
    Out('  geometry from baseline: ' + GeoSpan(geos1[0]));
    rebuilt := BuildBlock(g.Slot, geos1, ids1, g.Reserved);
    slice := SliceBytes(BaseData, SLOT2_POS, g.Span);
    diffCount := DiffBytes(rebuilt, slice, firstDiff);
    Check('rebuilt group equals the original 85 bytes',
      (Length(rebuilt) = 85) and (diffCount = 0),
      Format('built=%d original=%d diffs=%d', [Length(rebuilt), Length(slice), diffCount]));
    if diffCount <> 0 then
    begin
      Out('  built   = ' + BytesToHex(rebuilt));
      Out('  original= ' + BytesToHex(slice));
    end;

    { ------------------------------------------- 6. 构建三种块并核对尺寸 }
    Head('6. build three blocks and check their sizes');
    { 6a 单组件 Topic：length = 11 + 43 + 31 - 4 = 81，占 85 字节 }
    blkSingle := BuildBlock(2, geos1, ids1, stdRes);
    Out(Format('  single html: bytes=%d length field=%d  (11+43+31-4=%d)',
      [Length(blkSingle), BlockLengthOf(blkSingle), 11 + 43 + 31 - 4]));
    Check('single topic block: length=81, total=85',
      (BlockLengthOf(blkSingle) = 81) and (Length(blkSingle) = 85) and
      (Length(blkSingle) = 4 + BlockLengthOf(blkSingle)));

    { 6b 双组件 Cloze：length = 11 + 43 + 62 - 4 = 112，占 116 字节 }
    SetLength(geos2, 2);
    geos2[0] := GEO_CLOZE_Q;
    geos2[1] := GEO_CLOZE_A;
    SetLength(ids2, 2);
    ids2[0] := 1;
    ids2[1] := 2;
    blkCloze := BuildBlock(2, geos2, ids2, stdRes);
    Out(Format('  cloze html x2: bytes=%d length field=%d  (11+43+62-4=%d)',
      [Length(blkCloze), BlockLengthOf(blkCloze), 11 + 43 + 62 - 4]));
    Check('cloze block: length=112, total=116',
      (BlockLengthOf(blkCloze) = 112) and (Length(blkCloze) = 116) and
      (Length(blkCloze) = 4 + BlockLengthOf(blkCloze)));

    { 6c 含 Image 的组：length = 11 + 43 + 31 + 28 - 4 = 109，占 113 字节 }
    SetLength(hdr3, 2);
    hdr3[0] := SM_HTML_HEADER;
    hdr3[1] := SM_IMAGE_HEADER;
    SetLength(geos3, 2);
    geos3[0] := GEO_SINGLE;
    geos3[1] := GEO_SINGLE;
    geos3[1].IsFullHtml := False;   { 非 HTML 组件这个字节原版也是 0 }
    SetLength(ids3, 2);
    ids3[0] := 3;
    ids3[1] := 7;
    blkImage := BuildBlockEx(1, hdr3, geos3, ids3, stdRes);
    Out(Format('  html+image: bytes=%d length field=%d  (11+43+31+28-4=%d)',
      [Length(blkImage), BlockLengthOf(blkImage), 11 + 43 + 31 + 28 - 4]));
    Check('html+image block: length=109, total=113',
      (BlockLengthOf(blkImage) = 109) and (Length(blkImage) = 113) and
      (Length(blkImage) = 4 + BlockLengthOf(blkImage)));

    { 6d 错误输入必须抛异常，而不是产出坏块 }
    begin
      ok := False;
      try
        ids3[0] := 0;
        BuildBlock(1, geos2, ids1, stdRes);   { 2 个几何 + 1 个 id }
      except
        on ESMComponWriteError do
          ok := True;
      end;
      Check('mismatched array lengths raise ESMComponWriteError', ok);
      ok := False;
      try
        BuildBlock(300, geos1, ids1, stdRes); { 槽位号超出 1 字节 }
      except
        on ESMComponWriteError do
          ok := True;
      end;
      Check('SlotNo > 255 raises ESMComponWriteError', ok);
      ok := False;
      try
        AppendBlock(WorkData, SliceBytes(blkSingle, 0, 40));  { 长度字段不符 }
      except
        on ESMComponWriteError do
          ok := True;
      end;
      Check('AppendBlock rejects a block whose length field lies', ok);
    end;
    ids3[0] := 3;

    { ------------------------------------- 7. 反解析三个块（类型/几何/id） }
    Head('7. re-parse the three blocks with smcompon.ParseGroup');
    if not ParseGroup(blkSingle, 0, g) then
      raise Exception.Create('cannot parse built single block');
    Out('  single : ' + CompSpan(g.Components[0]));
    Check('single parses as slot=2, one $1C0D component, size 31',
      (g.Pos = 0) and (g.Slot = 2) and (g.Count = 1) and
      (g.Components[0].TypeHeader = SM_HTML_HEADER) and
      (g.Components[0].Size = 31) and (g.Layout = 'agree') and (g.Skip = 43));
    Check('single geometry matches GEO_SINGLE', GeoMatches(GEO_SINGLE, g.Components[0]),
      GeoSpan(GEO_SINGLE));
    Check('single registryId = 2', g.Components[0].RegistryId = 2);
    Check('single isFullHtml = true', g.Components[0].IsFullHtml);

    if not ParseGroup(blkCloze, 0, g) then
      raise Exception.Create('cannot parse built cloze block');
    Out('  cloze  : ' + CompSpan(g.Components[0]));
    Out('  cloze  : ' + CompSpan(g.Components[1]));
    Check('cloze parses as slot=2, two $1C0D components',
      (g.Slot = 2) and (g.Count = 2) and
      (g.Components[0].TypeHeader = SM_HTML_HEADER) and
      (g.Components[1].TypeHeader = SM_HTML_HEADER) and (g.Layout = 'agree'));
    Check('cloze question geometry matches GEO_CLOZE_Q',
      GeoMatches(GEO_CLOZE_Q, g.Components[0]), GeoSpan(GEO_CLOZE_Q));
    Check('cloze answer geometry matches GEO_CLOZE_A',
      GeoMatches(GEO_CLOZE_A, g.Components[1]), GeoSpan(GEO_CLOZE_A));
    Check('cloze displayAt 255 / 223',
      (g.Components[0].DisplayAt = 255) and (g.Components[1].DisplayAt = 223));
    Check('cloze registryIds 1 / 2',
      (g.Components[0].RegistryId = 1) and (g.Components[1].RegistryId = 2));

    if not ParseGroup(blkImage, 0, g) then
      raise Exception.Create('cannot parse built html+image block');
    Out('  mixed  : ' + CompSpan(g.Components[0]));
    Out('  mixed  : ' + CompSpan(g.Components[1]));
    Check('mixed parses as slot=1, $1C0D(31) + $1902(28)',
      (g.Slot = 1) and (g.Count = 2) and
      (g.Components[0].TypeHeader = SM_HTML_HEADER) and
      (g.Components[0].Size = 31) and
      (g.Components[1].TypeHeader = SM_IMAGE_HEADER) and
      (g.Components[1].Size = 28) and (g.Layout = 'per-type'));
    Check('mixed html geometry matches GEO_SINGLE',
      GeoMatches(GEO_SINGLE, g.Components[0]));
    Check('mixed image geometry matches GEO_SINGLE',
      GeoMatches(GEO_SINGLE, g.Components[1]));
    Check('mixed registryIds 3 / 7',
      (g.Components[0].RegistryId = 3) and (g.Components[1].RegistryId = 7));
    Check('image component keeps isFullHtml byte at 0',
      not g.Components[1].IsFullHtml);

    { --------------------------------- 8. 阅读位置写入后读回 }
    Head('8. SetReadPointInReserved then read back with ParseGroup');
    rp := NoReadPoint;
    rp.Scaled := 1;
    rp.Start := 40;
    rp.Length := 1;
    rp.Component := 1;
    rp.ScrollTop := 0;
    res2 := SetReadPointInReserved(stdRes, rp);
    Out('  reserved with read point = ' + BytesToHex(res2));
    blkRP := BuildBlock(2, geos1, ids1, res2);
    Check('block with read point is still 85 bytes', Length(blkRP) = 85);
    if not ParseGroup(blkRP, 0, g) then
      raise Exception.Create('cannot parse block with read point');
    rp := NoReadPoint;
    rp.Scaled := g.ReadPointScaled;
    rp.Start := g.ReadPointStart;
    rp.Length := g.ReadPointLength;
    rp.Component := g.ReadPointComponent;
    rp.ScrollTop := g.ReadPointScrollTop;
    Out('  parsed back: ' + ReadPointToStr(rp));
    Check('read point read back as Start=40 Len=1 Comp=1 Scaled=1',
      (g.ReadPointStart = 40) and (g.ReadPointLength = 1) and
      (g.ReadPointComponent = 1) and (g.ReadPointScaled = 1) and
      (g.ReadPointScrollTop = 0),
      format('start=%d len=%d comp=%d scaled=%d scroll=%d',
        [g.ReadPointStart, g.ReadPointLength, g.ReadPointComponent,
         g.ReadPointScaled, g.ReadPointScrollTop]));
    Check('StandardReserved is still pristine after the copy was edited',
      BytesEqual(stdRes, StandardReserved));

    { --------------------------- 9. 追加到副本 compon.dat 并核对前缀 }
    Head('9. append the three blocks to the temp compon.dat');
    WorkData := SliceBytes(BaseData, 0, Length(BaseData));
    off1 := AppendBlock(WorkData, blkSingle);
    off2 := AppendBlock(WorkData, blkCloze);
    off3 := AppendBlock(WorkData, blkImage);
    Out(Format('  offsets: single=%d cloze=%d image=%d', [off1, off2, off3]));
    Check('first append offset == old file size',
      off1 = Length(BaseData), Format('%d vs %d', [off1, Length(BaseData)]));
    Check('appends are contiguous',
      (off2 = off1 + 85) and (off3 = off2 + 116),
      Format('%d, %d, %d', [off1, off2, off3]));
    Check('new size is old size + 85+116+113',
      Length(WorkData) = Length(BaseData) + 85 + 116 + 113,
      Format('%d', [Length(WorkData)]));
    Check('prefix bytes untouched',
      BytesEqual(SliceBytes(WorkData, 0, Length(BaseData)), BaseData));
    Check('appended single block sits at its offset',
      BytesEqual(SliceBytes(WorkData, off1, Length(blkSingle)), blkSingle));
    SaveCompon(TempCompon, WorkData);
    Out(Format('  wrote %d bytes to the temp compon.dat', [Length(WorkData)]));

    detail := TStringList.Create;
    try
      ok := VerifyTiling(WorkData, detail);
      for i := 0 to detail.Count - 1 do
        if i >= detail.Count - 4 then
          Out('  | ' + detail[i]);
      if detail.Count > 0 then
        Check('appended buffer tiles exactly (0 residue, no inconsistent)',
          ok, detail[detail.Count - 1])
      else
        Check('appended buffer tiles exactly (0 residue, no inconsistent)', ok);
    finally
      detail.Free;
    end;

    { ---------------------------------------- 10. python sm_component.py }
    Head('10. python sm_component.py on the temp copy');
    if PyArg <> '' then
      PyScript := PyArg
    else
      PyScript := ExpandFileName(IncludeTrailingPathDelimiter(
        ExtractFilePath(ParamStr(0))) + '..\..\tools\sm_component.py');
    Out('  PY_SCRIPT=' + PyScript);
    Check('python reference script found', FileExists(PyScript), PyScript);
    pyOut := '';
    pyCode := -1;
    ok := False;
    try
      pyCode := RunCapture('python', ['-X', 'utf8', PyScript, TempRoot], pyOut);
      ok := True;
    except
      on E: Exception do
        Out('  RunCapture raised: ' + E.ClassName + ': ' + E.Message);
    end;
    LogRaw('  --- python output (utf-8, stdout+stderr merged, verbatim) ---'#13#10);
    if pyOut <> '' then
      LogRaw(pyOut);
    LogRaw('  --- end python output ---'#13#10);
    Check('python exited with status 0', ok and (pyCode = 0),
      Format('code=%d', [pyCode]));
    Check('python reports no leftover tail (residue=False)',
      Pos('False', pyOut) > 0, 'looking for the residue=False line in the python output');

    { ------------------------------------------------------- 11. 结论 }
    Head('11. verdict');
    Out(Format('  checks=%d failed=%d', [CheckCount, FailCount]));
    if FailCount = 0 then
      Out('  RESULT: PASS')
    else
      Out(Format('  RESULT: FAIL (%d)', [FailCount]));
    Out('  temp collection kept for inspection: ' + TempRoot);
  finally
    LogStream.Free;
  end;
end.
